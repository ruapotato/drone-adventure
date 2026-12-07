extends Node3D
## One time-trial course: floating ring gates, a start trigger, the gate
## sequence, the timer, best times / medals in drone.inventory and the pay.
##
## Idle cost is one distance check every 0.25 s. Gate crossing is tested
## analytically against the plane of the next gate only (no Area3D), using
## the drone's position this physics step and the last one.

const Hud = preload("res://features/missions/mission_hud.gd")
const TerrainQuery = preload("res://features/terrain/terrain_query.gd")
## A gate over the river keeps its whole ring at least this far above the water.
const MIN_WATER_GAP = 2.0
## Generated firs/oaks (VoxelInstancer) are cleared out of the gates and the
## lines between them while the drone is within CLEAR_RANGE (they come back
## whenever their voxel block reloads, so it repeats), one sphere per frame.
const CLEAR_RANGE = 170.0
const CLEAR_EVERY = 5.0
static var _clear_frame = -1   # one sphere per frame across all courses (~1 ms each)
const TREE_SINK = 0.45       # trunks go this far into the ground (hides LOD mismatch on slopes)
const TREES = [preload("res://tree_1.tscn"), preload("res://tree_2.tscn")]

const GATE_TIMEOUT = 30.0     # seconds without reaching the next gate = abort
const ABANDON_DISTANCE = 220.0
const START_CHECK_RANGE = 30.0

var missions
var data = {}
var id = ""
var gates = []      # gate root nodes
var meshes = []     # MeshInstance3D per gate
var centers = []    # Vector3
var normals = []    # Vector3, unit
var radii = []
var heights = []    # designed height above ground per gate
var water_floor = []  # lowest allowed centre y per gate (-INF unless over water)
var sequence = []   # gate indices to pass after the start gate
var label: Label3D

var state = "idle"  # idle / racing
var next_i = 0
var race_time = 0.0
var since_gate = 0.0
var last_pos = null
var idle_timer = 0.0
var near_start = false
var blocked_toast_cooldown = 0.0
var clear_spheres = []   # [centre, radius], built in _ready
var clear_i = 0
var clear_wait = 0.0

var mat_start: StandardMaterial3D
var mat_idle: StandardMaterial3D
var mat_next: StandardMaterial3D
var mat_after: StandardMaterial3D

func setup(owner_missions, course):
	missions = owner_missions
	data = course
	id = course["id"]
	name = "course_" + id

func _ready():
	mat_start = make_mat(Color(0.2, 1.0, 0.35), 1.0, 2.5)
	mat_idle = make_mat(Color(1, 1, 1), 0.28, 0.5)
	mat_next = make_mat(Color(1.0, 0.85, 0.1), 1.0, 3.0)
	mat_after = make_mat(Color(1.0, 0.45, 0.1), 0.55, 1.0)
	var origin = missions.ORIGIN
	var spawn_y = missions.world.spawn.global_position.y if missions.world and missions.world.get("spawn") else 0.0
	var hint = NAN
	for g in data["gates"]:
		var x = origin.x + g[0]
		var z = origin.z + g[1]
		var ground = missions.gen_ground(x, z, hint)
		var y
		if not is_nan(ground):
			hint = ground
			# Over the river the height counts from the water surface.
			y = maxf(ground, TerrainQuery.WATER_Y) + g[2]
		elif g.size() > 4:
			y = spawn_y + g[4]   # over a hole: keep its designed height
		else:
			y = (hint if not is_nan(hint) else spawn_y) + g[2]
		var wf = -INF
		if TerrainQuery.water_clearance(Vector3(x, 0.0, z), g[3] + 0.5) < INF:
			wf = TerrainQuery.WATER_Y + MIN_WATER_GAP + g[3]
		water_floor.append(wf)
		centers.append(Vector3(x, maxf(y, wf), z))
		radii.append(g[3])
		heights.append(g[2])
	var n = centers.size()
	for i in n:
		var out_dir = Vector3.ZERO
		var in_dir = Vector3.ZERO
		if i + 1 < n:
			out_dir = (centers[i + 1] - centers[i]).normalized()
		elif data["loop"]:
			out_dir = (centers[0] - centers[i]).normalized()
		if i > 0:
			in_dir = (centers[i] - centers[i - 1]).normalized()
		elif data["loop"]:
			in_dir = (centers[0] - centers[n - 1]).normalized()
		if i == 0:
			in_dir = Vector3.ZERO # the start gate faces down the first leg
		var dir = out_dir + in_dir
		dir.y *= 0.5
		if dir.length() < 0.01:
			dir = Vector3.FORWARD
		normals.append(dir.normalized())
		make_gate(i)
	for i in range(1, n):
		sequence.append(i)
	if data["loop"]:
		sequence.append(0)
	make_label()
	for t in data.get("trees", []):
		plant_tree(t)
	for i in n:
		clear_spheres.append([centers[i], radii[i] + 2.5])
		if i + 1 < n or data["loop"]:
			var a = centers[i]
			var b = centers[(i + 1) % n]
			var steps = int(a.distance_to(b) / 5.0)
			for k in range(1, steps):
				clear_spheres.append([a.lerp(b, float(k) / steps), 2.5])
	# Lift any gate the real terrain turns out to cut into, once it streams in.
	for i in n:
		missions.add_placer(check_gate_clearance.bind(i))
	set_idle_look()

func make_mat(color, alpha, energy) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func make_gate(i):
	var gate = Node3D.new()
	gate.name = "gate_%d" % i
	add_child(gate)
	var mesh = MeshInstance3D.new()
	var torus = TorusMesh.new()
	torus.inner_radius = radii[i]
	torus.outer_radius = radii[i] + 0.16
	torus.rings = 48
	torus.ring_segments = 8
	mesh.mesh = torus
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.visibility_range_end = 260.0
	mesh.rotation_degrees.x = 90.0 # torus axis (Y) -> gate Z = travel direction
	gate.add_child(mesh)
	gates.append(gate)
	meshes.append(mesh)
	place_gate(i)

func place_gate(i):
	var up = Vector3.UP
	if abs(normals[i].y) > 0.95:
		up = Vector3.FORWARD
	gates[i].global_transform = Transform3D(Basis.looking_at(normals[i], up), centers[i])
	if i == 0 and label:
		label.global_position = centers[0] + Vector3(0, radii[0] + 1.3, 0)

func make_label():
	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.006
	label.font_size = 64
	label.outline_size = 14
	label.modulate = Color(1, 1, 1)
	label.outline_modulate = Color(0, 0, 0)
	label.visibility_range_end = 70.0
	label.no_depth_test = false
	add_child(label)
	label.global_position = centers[0] + Vector3(0, radii[0] + 1.3, 0)
	update_label()

func update_label():
	var best = get_best()
	var text = "%s  (%s)\n" % [data["name"].to_upper(), data["difficulty"]]
	if best != null:
		text += "Best %s   %s\n" % [Hud.format_time(best), medal_name(get_medal())]
	text += "Gold %s   Silver %s\n" % [Hud.format_time(data["medals"]["gold"]), Hud.format_time(data["medals"]["silver"])]
	text += "Fly through the green gate to start"
	label.text = text

## A pine on the ground. Placed from the terrain generator straight away,
## then re-snapped onto the real terrain collision (never onto its own or
## another tree's collision) once the drone is close, and kept there.
func plant_tree(t):
	var tree = TREES[(int(abs(t[0] + t[1]))) % TREES.size()].instantiate()
	tree.name = "tree_%d" % get_child_count()
	tree.visible = false
	add_child(tree)
	var x = missions.ORIGIN.x + t[0]
	var z = missions.ORIGIN.z + t[1]
	if TerrainQuery.near_water(x, z, TerrainQuery.PROP_MARGIN):
		tree.queue_free()  # never plant a course pine in or beside the river
		return
	tree.rotation.y = t[0] * 1.7 + t[1]
	var g = missions.gen_ground(x, z)
	if not is_nan(g):
		tree.global_position = Vector3(x, g - TREE_SINK, z)
		tree.visible = true
	missions.add_placer(func():
		if not is_instance_valid(tree):
			return true
		if not missions.near_drone(Vector3(x, 0, z)):
			return false
		var y0 = tree.global_position.y + TREE_SINK if tree.visible else missions.drone.global_position.y
		var hit = missions.ray_ground(Vector3(x, y0, z), 60.0, 80.0, [], true)
		if hit == null:
			return false
		# Lowest of the trunk's footprint so it never hangs over a slope.
		var lowest = hit.y
		for o in [Vector3(0.35, 0, 0), Vector3(-0.35, 0, 0), Vector3(0, 0, 0.35), Vector3(0, 0, -0.35)]:
			var h2 = missions.ray_ground(Vector3(x, hit.y, z) + o, 3.0, 4.0, [], true)
			if h2 != null:
				lowest = min(lowest, h2.y)
		tree.global_position = Vector3(x, lowest - TREE_SINK, z)
		tree.visible = true
		return true)

# Called by missions every 0.5 s until it returns true. Once the drone is
# near, sets the gate at its designed height above the real terrain and
# makes sure no part of the ring is in the ground.
func check_gate_clearance(i) -> bool:
	if not is_instance_valid(self):
		return true
	var c = centers[i]
	if not missions.near_drone(c):
		return false # terrain there has no reliable collision yet
	if state == "racing":
		return false # don't move gates mid-race
	var centre_hit = missions.ray_ground(c, 60.0, 60.0, [], true)
	var lowest_ok = -INF
	var any_hit = false
	for off in [Vector3.ZERO, Vector3(radii[i], 0, 0), Vector3(-radii[i], 0, 0), Vector3(0, 0, radii[i]), Vector3(0, 0, -radii[i])]:
		var hit = missions.ray_ground(c + off, 60.0, 60.0, [], true)
		if hit != null:
			any_hit = true
			lowest_ok = max(lowest_ok, hit.y + radii[i] + 0.7)
	if not any_hit:
		return false
	var want = c.y
	if centre_hit != null and (data["gates"][i].size() <= 4 or centre_hit.y >= c.y - heights[i] - 2.0):
		want = maxf(centre_hit.y, TerrainQuery.WATER_Y) + heights[i]
	want = max(want, lowest_ok, water_floor[i])
	if absf(want - c.y) > 0.05:
		centers[i].y = want
		place_gate(i)
	return true

# --- Saved results --------------------------------------------------------------

func results() -> Dictionary:
	var inv = missions.drone.inventory
	if not inv.has("missions_race"):
		inv["missions_race"] = {}
	if not inv["missions_race"].has(id):
		inv["missions_race"][id] = {"best": null, "medal": 0, "runs": 0}
	return inv["missions_race"][id]

func get_best():
	if missions.drone == null or missions.drone.inventory == null:
		return null
	return results().get("best")

func get_medal() -> int:
	if missions.drone == null or missions.drone.inventory == null:
		return 0
	return int(results().get("medal", 0))

static func medal_name(m) -> String:
	return ["", "Bronze", "Silver", "Gold"][clamp(int(m), 0, 3)]

func medal_for(t) -> int:
	if t <= data["medals"]["gold"]:
		return 3
	if t <= data["medals"]["silver"]:
		return 2
	return 1

func start_position() -> Vector3:
	return centers[0]

# --- Looks ------------------------------------------------------------------------

func set_idle_look():
	for i in meshes.size():
		meshes[i].visible = true
		meshes[i].material_override = mat_start if i == 0 else mat_idle
	label.visible = true

func set_race_look():
	label.visible = false
	var next_gate = sequence[next_i] if next_i < sequence.size() else -1
	var after_gate = sequence[next_i + 1] if next_i + 1 < sequence.size() else -1
	var remaining = sequence.slice(next_i)
	for i in meshes.size():
		if i == next_gate:
			meshes[i].material_override = mat_next
			meshes[i].visible = true
		elif i == after_gate:
			meshes[i].material_override = mat_after
			meshes[i].visible = true
		elif i in remaining:
			meshes[i].material_override = mat_idle
			meshes[i].visible = true
		else:
			meshes[i].visible = false

# --- Logic ------------------------------------------------------------------------

## True if the segment p0 -> p1 goes through gate i (either way, or only
## along the course direction with forward_only).
func crossed(i, p0: Vector3, p1: Vector3, forward_only = false) -> bool:
	var c = centers[i]
	var n = normals[i]
	var d0 = (p0 - c).dot(n)
	var d1 = (p1 - c).dot(n)
	if (d0 < 0.0) == (d1 < 0.0):
		return false
	if forward_only and d0 >= 0.0:
		return false
	var t = d0 / (d0 - d1)
	var x = p0.lerp(p1, t)
	return x.distance_to(c) <= radii[i] + 0.08

func _process(delta):
	var drone = missions.drone
	if drone == null or clear_spheres.is_empty() or missions.world == null:
		return
	if clear_i == 0:
		clear_wait -= delta
		if clear_wait > 0.0:
			return
		clear_wait = CLEAR_EVERY
		var near = false
		for c in centers:
			if drone.global_position.distance_to(c) < CLEAR_RANGE:
				near = true
				break
		if not near:
			return
	if _clear_frame == Engine.get_process_frames():
		return
	_clear_frame = Engine.get_process_frames()
	var sph = clear_spheres[clear_i]
	for path in ["VoxelLodTerrain/VoxelInstancer", "VoxelLodTerrain2/VoxelInstancer"]:
		var inst = missions.world.get_node_or_null(path)
		if inst != null and inst.has_method("remove_instances_in_sphere"):
			inst.remove_instances_in_sphere(sph[0], sph[1])
	clear_i += 1
	if clear_i >= clear_spheres.size():
		clear_i = 0

func _physics_process(delta):
	var drone = missions.drone
	if drone == null:
		return
	if blocked_toast_cooldown > 0.0:
		blocked_toast_cooldown -= delta
	var p = drone.global_position
	if last_pos != null and p.distance_to(last_pos) > 4.0:
		last_pos = null # teleported (respawn, portal): no crossing this step
		idle_timer = 0.0
	if state == "idle":
		idle_timer -= delta
		if idle_timer <= 0.0:
			idle_timer = 0.25
			near_start = p.distance_to(centers[0]) < START_CHECK_RANGE
		# Either direction starts it; the highlighted next gate shows the way.
		if near_start and last_pos != null and crossed(0, last_pos, p):
			try_start()
	elif state == "racing":
		race_time += delta
		since_gate += delta
		var gi = sequence[next_i]
		if last_pos != null and crossed(gi, last_pos, p):
			pass_gate()
		elif drone.get("dead"):
			abort("You crashed out of " + data["name"] + ".")
		elif since_gate > GATE_TIMEOUT:
			abort("Too slow to the next gate - " + data["name"] + " cancelled.")
		elif p.distance_to(centers[gi]) > ABANDON_DISTANCE:
			abort(data["name"] + " abandoned.")
		if state == "racing":
			update_hud()
	last_pos = p

func try_start():
	if not missions.can_start(self):
		if blocked_toast_cooldown <= 0.0:
			missions.hud.toast("Finish your current job before racing.", 3.0)
			blocked_toast_cooldown = 4.0
		return
	state = "racing"
	next_i = 0
	race_time = 0.0
	since_gate = 0.0
	missions.begin(self)
	get_tree().call_group("run_ghosts", "run_begin", "race_" + str(id), str(data["name"]))  # features/replay ghost
	missions.hud.play("start")
	missions.hud.toast(data["name"] + " - GO!", 2.0)
	set_race_look()
	update_hud()

func pass_gate():
	since_gate = 0.0
	get_tree().call_group("run_ghosts", "run_gate", "race_" + str(id), next_i)
	next_i += 1
	if next_i >= sequence.size():
		finish()
		return
	missions.hud.play("gate")
	set_race_look()

func update_hud():
	var gi = sequence[next_i]
	var best = get_best()
	var info = "Gate %d / %d" % [next_i + 1, sequence.size()]
	if best != null:
		info += "    Best " + Hud.format_time(best)
	else:
		info += "    Gold " + Hud.format_time(data["medals"]["gold"])
	missions.hud.show_objective(data["name"].to_upper(), Hud.format_time(race_time), info)
	missions.hud.set_marker(centers[gi], "Gate %d" % (next_i + 1))

func finish():
	var t = race_time
	get_tree().call_group("run_ghosts", "run_finish", "race_" + str(id), t)
	var r = results()
	var pay_table = data["pay"]
	var old_best = r.get("best")
	var old_medal = int(r.get("medal", 0))
	var medal = medal_for(t)
	var pay = int(pay_table["base"])
	var lines = []
	lines.append("%s finished in %s  -  %s!" % [data["name"], Hud.format_time(t), medal_name(medal)])
	if old_best == null or t < old_best:
		if old_best != null:
			pay += int(pay_table["base"])
			lines.append("New best (was %s)" % Hud.format_time(old_best))
		r["best"] = snappedf(t, 0.01)
	if medal > old_medal:
		if medal >= 2 and old_medal < 2:
			pay += int(pay_table["silver"])
		if medal >= 3 and old_medal < 3:
			pay += int(pay_table["gold"])
		if medal >= 2:
			lines.append("First %s medal on this course!" % medal_name(medal))
		r["medal"] = medal
	r["runs"] = int(r.get("runs", 0)) + 1
	lines.append("+%d crystals" % pay)
	missions.pay(pay)
	missions.hud.play("finish")
	missions.hud.toast("\n".join(lines), 7.0)
	end_race()

func abort(reason):
	missions.hud.play("fail")
	missions.hud.toast(reason, 4.0)
	end_race()

func end_race():
	get_tree().call_group("run_ghosts", "run_cancel", "race_" + str(id))
	state = "idle"
	near_start = false
	set_idle_look()
	update_label()
	missions.end(self)

# For tests / the integrator: cancel without a message.
func cancel():
	if state == "racing":
		end_race()
