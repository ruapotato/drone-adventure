extends Node3D
## The Wilds: one-off back-country finds and mini-locations that fill the
## outer valley (the home valley outside Sutherlin, the road north, the North
## Umpqua Canyon, the long legs west and the Coast Range).
##
## features/regions/regions.gd adds one of these under itself. Everything is
## data (wilds_data.gd: FINDS, SITES, SETS) + builders (wilds_props.gd for
## single props, wilds_sites.gd for mini-locations) on wilds_kit.gd.
##
## Streaming: every "unit" (a mini-location with its 2-3 finds, or a single
## find) is known only as a point until the drone is within BUILD_R; then it
## is built off-tree on a worker thread (one merged mesh, one static body) and
## attached; it is freed again beyond FREE_R. Far-visible breadcrumbs (smoke,
## balloon columns, wreck beacons, circling birds, flags) are tiny one-node
## props kept out to BEACON_R. The 0.2 s tick scans the unit list; per-frame
## work is only for units within ACTIVE_R of the drone.
##
## How a find is claimed ("how"): near, hover, land, through (fly through its
## openings), shoot (or bump: bells), push (a loose body to a goal), follow
## (something leads you along a trail), seq (touch points in order), carry
## (the grabber claw: lift it and let go at its destination), paint (the
## paintball launcher), shock (the shock pulse). Conditions: "when" = night /
## rain / day, "after" = another find.
##
## Saved in drone.inventory["wilds"]: {"found": [ids], "sets": [set ids]}.
## Group "wilds"; journal section through the campaign's "journal_section" hook.

const Data = preload("res://features/wilds/wilds_data.gd")
const Kit = preload("res://features/wilds/wilds_kit.gd")
const Props = preload("res://features/wilds/wilds_props.gd")
const Sites = preload("res://features/wilds/wilds_sites.gd")
const Target = preload("res://features/wilds/wilds_target.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Fx = preload("res://features/regions/region_fx.gd")

const SAVE_KEY := "wilds"
const TICK := 0.2
const BUILD_R := 270.0
const FREE_R := 350.0
const ACTIVE_R := 48.0
const TELL_R := 25.0
const BEACON_R := 900.0
const BEACON_FREE := 1050.0
const CLEAR_R := 110.0
const CLEAR_EVERY := 20.0
const REGION_NAMES := {"valley": "Home valley oddities", "canyon": "Canyon country oddities", "coast": "Coast Range oddities"}

const GLINT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.92, 0.6, 1.0);
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}
void fragment() {
	vec2 p = UV - 0.5;
	float ph = TIME * 1.7 + NODE_POSITION_WORLD.x * 0.37;
	float tw = pow(max(sin(ph), 0.0), 6.0);
	float star = max(0.0, 1.0 - 14.0 * abs(p.x * p.y) / max(0.02, 0.25 - dot(p, p))) * smoothstep(0.5, 0.1, length(p));
	ALBEDO = tint.rgb * star * tw * 2.5;
	ALPHA = 1.0;
}
"""
const BLINK_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform vec4 tint : source_color = vec4(1.0, 0.2, 0.1, 1.0);
void fragment() {
	float on = step(0.72, fract(TIME * 0.55 + NODE_POSITION_WORLD.x * 0.013));
	ALBEDO = tint.rgb * (0.12 + 3.0 * on);
}
"""
const ORBIT_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float speed = 0.45;
void vertex() {
	float a = TIME * speed;
	float c = cos(a); float s = sin(a);
	VERTEX = vec3(VERTEX.x * c - VERTEX.z * s, VERTEX.y + 0.6 * sin(TIME * 0.7 + VERTEX.x), VERTEX.x * s + VERTEX.z * c);
}
void fragment() { ALBEDO = vec3(0.07, 0.07, 0.08); }
"""

var world: Node = null
var drone: RigidBody3D = null
var ui: Node = null
var started := false
var threaded := true
var units: Array = []            # see _make_units()
var members := {}                # find id -> member dict
var totals := {}                 # region -> count
var set_sizes := {}
var force_night = null           # tests: true / false
var force_rain = null
var test_landed = null          # tests: true = treat the drone as landed

var _props = Props.new()
var _sites = null
var _resolve_i := 0
var _tick := 0.0
var _queue: Array = []
var _attaching = null
var _job = null                  # unit being built
var _task := -1
var _active: Array = []
var _built: Array = []            # units in the tree
var _prev_dp := Vector3.ZERO
var _clear_skip := 0
var _streams := {}
var _players := {}
var _glint_mat: ShaderMaterial = null
var _glint_mesh: QuadMesh = null
var _blink_mat: ShaderMaterial = null
var _orbit_mat: ShaderMaterial = null
var _hint_t := {}
# Self-profiling.
var stat_usec := 0
var stat_frames := 0
var stat_max_usec := 0
var stat_builds := 0
var stat_frees := 0
var stat_build_max_usec := 0
var stat_attach_max_usec := 0
var stat_paid := 0
var stat_clears := 0
var stat_refined := 0
var stat_clear_usec := 0
var stat_tick_usec := 0
var stat_tick_max_usec := 0
var stat_phys_usec := 0


func _ready() -> void:
	add_to_group("wilds")
	add_to_group("journal_section")
	_sites = Sites.new()


func _exit_tree() -> void:
	if _task >= 0:
		Kit.MeshKit.Offthread.wait_task(_task)   # (not wait_for_task_completion alone: see offthread.gd)
		_task = -1


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _try_start() -> void:
	if world == null:
		world = _find_world()
		if world == null:
			return
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary):
		return
	if d.get("tutorial_mode"):
		set_process(false)
		set_physics_process(false)
		return
	drone = d
	TQ.warm()
	state()
	_make_units()
	# Cues are synthesised once, here, so the first find never hitches.
	for kind in ["found", "ping", "tell", "bell", "buzz"]:
		_streams[kind] = _make_stream(kind)
	started = true


func state() -> Dictionary:
	var inv: Dictionary = drone.inventory
	if not (inv.get(SAVE_KEY) is Dictionary):
		inv[SAVE_KEY] = {}
	var st: Dictionary = inv[SAVE_KEY]
	for k in ["found", "sets"]:
		if not (st.get(k) is Array):
			st[k] = []
	return st


func is_found(id: String) -> bool:
	return drone != null and id in state().found


## One unit per site and per stand-alone find; heights are filled in a few
## per frame (_resolve).
func _make_units() -> void:
	var by_site := {}
	for s in Data.SITES:
		var u = _unit(s.id, s, true)
		by_site[s.id] = u
		units.append(u)
	for f in Data.FINDS:
		var u
		var key = ""
		if f.has("site"):
			u = by_site[f.site]
			key = str(f.get("part", f.id))
		else:
			u = _unit(f.id, f, false)
			units.append(u)
		var m = {"def": f, "unit": u, "key": key, "found": f.id in state().found, "prog": {}, "nodes": []}
		u.members.append(m)
		members[f.id] = m
		totals[f.r] = int(totals.get(f.r, 0)) + 1
		if f.has("set"):
			set_sizes[f.set] = int(set_sizes.get(f.set, 0)) + 1


func _unit(id: String, def: Dictionary, is_site: bool) -> Dictionary:
	var at: Array = def.at
	var u = {"id": id, "def": def, "site": is_site, "xz": Vector2(at[0], at[1]), "pos": Vector3(at[0], 0, at[1]),
		"yaw": deg_to_rad(float(def.get("yaw", float(hash(id) % 360)))), "members": [], "state": 0, "node": null,
		"kit": null, "resolved": false, "dist": INF, "pts": [Vector2(at[0], at[1])], "beacon": null,
		"clear_r": 7.0, "tell_t": 0.0, "to_pos": null,
		# (Here from the start: the build worker only ever assigns keys that
		# exist. A new key would restructure the Dictionary under the main
		# thread, which reads and writes this unit every tick.)
		"kit2": null}
	if def.has("to"):
		u.pts.append(Vector2(def.to[0], def.to[1]))
	return u


func _resolve(n: int) -> void:
	for k in n:
		if _resolve_i >= units.size():
			return
		var u = units[_resolve_i]
		_resolve_i += 1
		u.pos = ground_point(u.def, u.xz)
		if u.def.has("face"):
			u.yaw = face_yaw(str(u.def.face), u.xz)
		if u.def.has("to"):
			var t: Array = u.def.to
			u.to_pos = Vector3(t[0], TQ.surface_height(t[0], t[1]), t[1])
		u.resolved = true


## Root yaw from the terrain: -z towards the water ("water"), downhill
## ("down"), or local x across the channel ("across").
static func face_yaw(face: String, xz: Vector2) -> float:
	var best = Vector2(0, -1)
	var best_v = INF
	for i in 32:
		var d = Vector2.from_angle(i * TAU / 32.0)
		var v: float
		if face == "down":
			v = TQ.surface_height(xz.x + d.x * 8.0, xz.y + d.y * 8.0)
		elif face == "across":
			v = -(TQ.surface_height(xz.x + d.x * 22.0, xz.y + d.y * 22.0) + TQ.surface_height(xz.x - d.x * 22.0, xz.y - d.y * 22.0))
		else:
			v = TQ.sample("d_river", xz.x + d.x * 6.0, xz.y + d.y * 6.0)
		if v < best_v:
			best_v = v
			best = d
	if face == "across":
		# local +x along `best`
		return atan2(-best.y, best.x)
	return atan2(-best.x, -best.y)


## Where a unit's root sits: on the ideal ground, or on the water plane for
## the ones that float ("wet": 2).
static func ground_point(def: Dictionary, xz: Vector2) -> Vector3:
	var h = TQ.surface_height(xz.x, xz.y)
	if int(def.get("wet", 0)) == 2:
		h = TQ.WATER_Y
	return Vector3(xz.x, h, xz.y)


# --- Main loops -------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not started:
		_try_start()
		return
	if not is_instance_valid(drone):
		return
	var t0 = Time.get_ticks_usec()
	if _resolve_i < units.size():
		_resolve(24)
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK
		var tt = Time.get_ticks_usec()
		_slow_tick(drone.global_position)
		tt = Time.get_ticks_usec() - tt
		stat_tick_usec += tt
		stat_tick_max_usec = maxi(stat_tick_max_usec, tt)
	_run_builds()
	var dt = Time.get_ticks_usec() - t0
	stat_usec += dt
	stat_frames += 1
	stat_max_usec = maxi(stat_max_usec, dt)


func _slow_tick(dp: Vector3) -> void:
	var dxz = Vector2(dp.x, dp.z)
	_active.clear()
	var holding = drone.get_meta("claw_holding") if drone.has_meta("claw_holding") else null
	for u in units:
		if not u.resolved:
			continue
		var d = INF
		for p in u.pts:
			d = minf(d, dxz.distance_to(p))
		u.dist = d
		match u.state:
			0:
				if d < BUILD_R:
					u.state = 1
					_queue.append(u)
			3:
				if d > FREE_R and not _holds(u, holding):
					_free_unit(u)
				elif d < ACTIVE_R:
					_active.append(u)
					_near_tick(u, dp)
		if u.def.has("bc"):
			if u.beacon == null and d < BEACON_R:
				_make_beacon(u)
			elif u.beacon != null and d > BEACON_FREE:
				u.beacon.queue_free()
				u.beacon = null
	_clear_vegetation()


func _holds(u: Dictionary, holding) -> bool:
	if holding == null or not is_instance_valid(holding):
		return false
	return u.node != null and u.node.is_ancestor_of(holding)


func _physics_process(delta: float) -> void:
	if not started or not is_instance_valid(drone):
		return
	var t0 = Time.get_ticks_usec()
	var dp = drone.global_position
	_balloon_ride(delta)
	if not _active.is_empty() and not drone.dead:
		for u in _active:
			if u.state != 3:
				continue
			for m in u.members:
				if not m.found:
					_check(m, u, dp, delta)
				elif m.def.id == "balloon_chair" and _ride_t <= 0.0 and _ride_cool <= 0.0 and drone.landed \
						and Vector2(dp.x - m.wpt.x, dp.z - m.wpt.z).length() < 0.9 and absf(dp.y - m.wpt.y) < 1.6:
					_start_ride()      # sit in it again, go up again
	_prev_dp = dp
	stat_usec += Time.get_ticks_usec() - t0
	stat_phys_usec += Time.get_ticks_usec() - t0


# --- Building ---------------------------------------------------------------------------

func _run_builds() -> void:
	if _attaching != null:
		var ta = Time.get_ticks_usec()
		var u = _attaching
		_attaching = null
		_attach(u)
		stat_attach_max_usec = maxi(stat_attach_max_usec, Time.get_ticks_usec() - ta)
		return
	if _job != null:
		if _task >= 0:
			if not WorkerThreadPool.is_task_completed(_task):
				return
			WorkerThreadPool.wait_for_task_completion(_task)
			_task = -1
		var u = _job
		_job = null
		if u.dist > FREE_R:
			# Flew away while it was being built: drop it.
			if u.kit != null:
				u.kit.root.free()
			u.kit = null
			if u.get("kit2") != null:
				u.kit2.root.free()
				u.kit2 = null
			u.state = 0
		else:
			# Two frames: the mesh and labels now, the collision and the rest next frame.
			var ta = Time.get_ticks_usec()
			var k = u.kit
			k.root.name = "u_" + u.id
			k.make_labels()
			add_child(k.root)
			u.node = k.root
			_attaching = u
			stat_attach_max_usec = maxi(stat_attach_max_usec, Time.get_ticks_usec() - ta)
		return
	if _queue.is_empty():
		return
	var best = 0
	for i in _queue.size():
		if _queue[i].dist < _queue[best].dist:
			best = i
	var u = _queue[best]
	_queue.remove_at(best)
	if u.dist > FREE_R:
		u.state = 0
		return
	u.state = 2
	u["night"] = is_night()
	_job = u
	if threaded:
		_task = WorkerThreadPool.add_task(_build.bind(u), false, "wilds build")
	else:
		_build(u)


## Worker thread: everything here is off-tree.
func _build(u: Dictionary) -> void:
	var t0 = Time.get_ticks_usec()
	var k = Kit.new()
	k.setup(u.pos, u.yaw, hash(u.id))
	k.night = bool(u.get("night", false))
	var who = _sites if u.site else _props
	var fn = ("s_" if u.site else "b_") + str(u.def.k)
	if who.has_method(fn):
		who.call(fn, k, u.def)
	else:
		k.board("?", Vector3.ZERO)
	# A carry destination elsewhere: its own small prop at "to".
	if u.to_pos != null and u.def.has("to_k"):
		var k2 = Kit.new()
		k2.setup(u.to_pos, u.yaw, hash(u.id) + 1)
		_props.call("b_" + str(u.def.to_k), k2, u.def)
		k2.finish()
		k2.root.name = "dest"
		u.kit2 = k2   # (an existing key: see _unit)
	k.finish(false)
	for mv in k.movers:
		mv["mesh"] = mv.kit.mesh_instance()
	u.kit = k
	stat_build_max_usec = maxi(stat_build_max_usec, Time.get_ticks_usec() - t0)


func _attach(u: Dictionary) -> void:
	var k = u.kit
	var root: Node3D = k.root
	root.add_child(k.body)
	u.state = 3
	_built.append(u)
	u.clear_r = k.clear_r
	stat_builds += 1
	if u.get("kit2") != null:
		var k2 = u.kit2
		k2.make_labels()
		root.add_child(k2.root)
		k2.root.global_transform = Transform3D(k2.basis, k2.origin)
		# The destination's focus is where the carried thing goes.
		u["dest_world"] = k2.world(k2.P("").pt)
		u.kit2 = null
	for f in k.fx:
		_make_fx(root, f)
	var mnodes := {}
	for mv in k.movers:
		mnodes[mv.key + "/" + mv.kind + str(mnodes.size())] = _make_mover(u, mv)
	u["movers"] = mnodes
	for m in u.members:
		m.prog = {}
		m.nodes = []
		var part: Dictionary = k.P(m.key)
		m["part"] = part
		var how = str(m.def.get("how", "near"))
		if m.found:
			if how == "carry":
				# Already delivered: it stays where it was taken.
				for mv in k.movers:
					if mv.key == m.key and mv.kind == "item":
						mv.node.global_position = u.dest_world if u.has("dest_world") else root.global_transform * (mv.get("dest", Vector3.ZERO) as Vector3)
						mv.node.remove_from_group("grabbable")
			continue
		if how in ["shoot", "paint", "shock"]:
			var kind = {"shoot": "shot", "paint": "paint", "shock": "shock"}[how]
			for i in part.targets.size():
				var t = part.targets[i]
				m.nodes.append(Target.make(root, kind, t.pos, t.r, _on_target.bind(m), i))
		if not m.def.get("hard", false):
			_add_glint(m, root)
	u.kit = null
	u["refined"] = int(u.def.get("wet", 0)) != 0
	u["refine_tries"] = 0
	_bind(u)


## World-space trigger geometry of a unit's finds (again after _refine moves the root).
func _bind(u: Dictionary) -> void:
	var X: Transform3D = u.node.global_transform
	for m in u.members:
		if not m.has("part"):
			continue
		m["wpt"] = X * (m.part.pt as Vector3)
		if str(m.def.get("how", "near")) == "through" and not m.found:
			var gx = []
			for gt in m.part.gates:
				gx.append((X * (gt.xf as Transform3D)).affine_inverse())
			m.prog["gx"] = gx
	for key in u.get("movers", {}):
		var n: Node3D = u.movers[key]
		if n is RigidBody3D and n.freeze:
			n.get_meta("mv")["home"] = n.global_position


## The root was placed on the ideal surface; the meshed terrain can sit a
## little off it on steep ground. Once the collision is there (the drone is
## close), one ray settles the whole unit onto what the player sees.
func _refine(u: Dictionary) -> void:
	u.refine_tries += 1
	if u.refine_tries > 25:
		u.refined = true
		return
	var q = PhysicsRayQueryParameters3D.create(u.pos + Vector3(0, 30, 0), u.pos - Vector3(0, 30, 0), 1)
	var ex: Array[RID] = []
	for ch in u.node.get_children():
		if ch is CollisionObject3D:
			ex.append(ch.get_rid())
	ex.append(drone.get_rid())
	q.exclude = ex
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.collider == null or hit.collider.get_class().find("Voxel") < 0:
		return
	u.refined = true
	var dy = float(hit.position.y) - u.pos.y
	if absf(dy) > 0.15 and absf(dy) < 3.0:
		u.node.position.y += dy
		stat_refined += 1
		_bind(u)


func _free_unit(u: Dictionary) -> void:
	if u.node != null and is_instance_valid(u.node):
		u.node.queue_free()
	u.node = null
	u.state = 0
	_built.erase(u)
	u.erase("movers")
	for m in u.members:
		m.nodes = []
		m.prog = {}
		m.erase("glint")
	stat_frees += 1


func _make_fx(root: Node3D, f: Dictionary) -> void:
	match str(f.kind):
		"smoke", "steam":
			var steam = f.kind == "steam"
			var p = Fx.spray(int(f.get("n", 10)), float(f.get("life", 5.0 if steam else 8.0)), Vector3(1, 0.1, 1) * float(f.get("r", 0.3)),
				Vector3(0.15, float(f.get("up", 0.6 if steam else 1.6)), 0), 12.0, 0.4, float(f.get("size", 1.6 if steam else 3.0)),
				f.get("color", Color(1, 1, 1, 0.35) if steam else Color(0.75, 0.75, 0.78, 0.45)), float(f.get("vis", 220.0)))
			root.add_child(p)
			p.position = f.pos
		"light":
			var l = OmniLight3D.new()
			l.light_color = f.color
			l.light_energy = f.energy
			l.omni_range = f.range
			l.shadow_enabled = false
			l.distance_fade_enabled = true
			l.distance_fade_begin = 50.0
			l.distance_fade_length = 20.0
			root.add_child(l)
			l.position = f.pos
		"blink":
			var mi = MeshInstance3D.new()
			var sm = SphereMesh.new()
			sm.radius = float(f.get("r", 0.15))
			sm.height = sm.radius * 2.0
			sm.radial_segments = 8
			sm.rings = 4
			mi.mesh = sm
			mi.material_override = _blink(f.get("color", Color(1, 0.2, 0.1)))
			mi.visibility_range_end = float(f.get("vis", 300.0))
			root.add_child(mi)
			mi.position = f.pos


func _blink(c: Color) -> ShaderMaterial:
	var mat = ShaderMaterial.new()
	if _blink_mat == null:
		_blink_mat = ShaderMaterial.new()
		var sh = Shader.new()
		sh.code = BLINK_SHADER
		_blink_mat.shader = sh
	mat.shader = _blink_mat.shader
	mat.set_shader_parameter("tint", c)
	return mat


## Loose pieces. "rigid": the drone pushes it. "item": the claw carries it.
## "node": animated here (follow / bells).
func _make_mover(u: Dictionary, mv: Dictionary) -> Node3D:
	var root: Node3D = u.node
	var n: Node3D
	var mesh: MeshInstance3D = mv.mesh
	match str(mv.kind):
		"rigid":
			var rb = RigidBody3D.new()
			rb.mass = float(mv.get("mass", 0.08))
			rb.collision_layer = 1
			rb.collision_mask = 1
			rb.linear_damp = float(mv.get("damp", 0.6))
			rb.angular_damp = float(mv.get("adamp", 0.8))
			rb.freeze = true
			var cs = CollisionShape3D.new()
			if mv.has("box"):
				var s = BoxShape3D.new()
				s.size = mv.box
				cs.shape = s
			else:
				var s = SphereShape3D.new()
				s.radius = float(mv.get("r", 0.4))
				cs.shape = s
			rb.add_child(cs)
			if mv.has("lock"):
				rb.axis_lock_angular_x = true
				rb.axis_lock_angular_z = true
			n = rb
		"item":
			n = Target.make(root, "grab", mv.pos, float(mv.get("r", 0.45)), _on_item.bind(u, mv), 0)
			n.set_meta("claw_mass", float(mv.get("mass", 0.05)))
			n.set_meta("claw_name", str(mv.get("name", "")))
		_:
			n = Node3D.new()
	n.add_child(mesh)
	if n.get_parent() == null:
		root.add_child(n)
	n.position = mv.pos
	mv["node"] = n
	mv["home"] = n.global_position
	n.set_meta("mv", mv)
	return n


func _add_glint(m: Dictionary, root: Node3D) -> void:
	if _glint_mat == null:
		_glint_mat = ShaderMaterial.new()
		var sh = Shader.new()
		sh.code = GLINT_SHADER
		_glint_mat.shader = sh
		_glint_mesh = QuadMesh.new()
		_glint_mesh.size = Vector2(0.7, 0.7)
	var gl = MeshInstance3D.new()
	gl.name = "glint"
	gl.mesh = _glint_mesh
	gl.material_override = _glint_mat
	gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gl.visibility_range_end = TELL_R + 3.0
	root.add_child(gl)
	gl.position = (m.part.pt as Vector3) + Vector3(0, 0.55, 0)
	m["glint"] = gl


# --- Far-visible breadcrumbs --------------------------------------------------------------

func _make_beacon(u: Dictionary) -> void:
	var kind = str(u.def.bc)
	var off: Array = u.def.get("bco", [0, 0, 0])
	var base = u.pos + Basis(Vector3.UP, u.yaw) * Vector3(off[0], off[1], off[2])
	var n: Node3D
	match kind:
		"smoke":
			n = Fx.spray(14, 11.0, Vector3(0.25, 0.1, 0.25), Vector3(0.5, 2.6, 0.2), 7.0, 0.8, 7.5, Color(0.8, 0.8, 0.82, 0.5), BEACON_R)
		_:
			var k = Kit.new()
			k.setup(base, 0.0, hash(u.id))
			var mat = null
			var balloons = []
			match kind:
				"balloons":
					var cols = [Kit.RED, Kit.YEL, Kit.BLUE, Kit.PINK, Kit.GREEN, Kit.ORANGE]
					# Each balloon is its own little node, so a gun round can pop it
					# (_pop_balloon); the strings stay in the merged mesh.
					for i in 6:
						var p = Vector3(sin(i * 2.4) * 1.2, 14.0 + i * 2.6, cos(i * 2.4) * 1.2)
						k.beam(Vector3(0, 0.3, 0), p - Vector3(0, 1.0, 0), 0.03, Kit.WHITE, false)
						balloons.append([p, cols[i]])
				"flag":
					k.post(0.09, 14.0, Vector3.ZERO, Kit.WHITE, false)
					k.box(Vector3(3.2, 1.8, 0.05), Vector3(1.7, 13.0, 0), u.def.get("bcc", Kit.RED), Vector3.ZERO, false, 0.15)
				"flash":
					k.post(0.07, 9.0, Vector3.ZERO, Kit.STEEL, false)
					k.mk.sphere(0.55, Kit.xf(Vector3(0, 9.3, 0)), Kit.m(Kit.WHITE), 8, false)
					mat = _blink(u.def.get("bcc", Color(1, 0.25, 0.1)))
				"flock":
					for i in 8:
						var a = i * TAU / 8.0 + sin(i * 1.7) * 0.3
						var r = 11.0 + 3.0 * sin(i * 2.3)
						var p = Vector3(cos(a) * r, 26.0 + 2.5 * sin(i * 1.3), sin(a) * r)
						k.mk.box(Vector3(2.4, 0.05, 0.5), Kit.xf(p, Vector3(0, -rad_to_deg(a), 14)), Kit.m(Kit.BLACK), false)
						k.mk.box(Vector3(0.4, 0.12, 1.0), Kit.xf(p, Vector3(0, -rad_to_deg(a), 0)), Kit.m(Kit.BLACK), false)
					if _orbit_mat == null:
						_orbit_mat = ShaderMaterial.new()
						var sh = Shader.new()
						sh.code = ORBIT_SHADER
						_orbit_mat.shader = sh
					mat = _orbit_mat
			var mi = k.mesh_instance(BEACON_R)
			if mat != null:
				mi.material_override = mat
				if kind == "flock":
					mi.extra_cull_margin = 20.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n = mi
			for i in balloons.size():
				_add_balloon(mi, u, balloons[i][0], balloons[i][1], i)
	n.name = "beacon_" + u.id
	add_child(n)
	n.global_position = base
	u.beacon = n


## One balloon of a balloon column: a mesh and an airsoft target. Shot, it
## pops; a new one is tied on BALLOON_BACK seconds later. While every balloon
## over the lawn chair is popped the chair gives no ride (_start_ride).
const BALLOON_BACK := 45.0
var _balloon_mesh: SphereMesh = null
var _popped := {}            # unit id -> balloons popped right now

func _add_balloon(parent: Node3D, u: Dictionary, p: Vector3, col: Color, idx: int) -> void:
	if _balloon_mesh == null:
		_balloon_mesh = SphereMesh.new()
		_balloon_mesh.radius = 0.85
		_balloon_mesh.height = 1.7
		_balloon_mesh.radial_segments = 8
		_balloon_mesh.rings = 4
	var b = MeshInstance3D.new()
	b.name = "balloon_%d" % idx
	b.mesh = _balloon_mesh
	b.material_override = Kit.m(col, 0.25)
	b.scale = Vector3(1, 1.2, 1)
	b.position = p
	b.visibility_range_end = BEACON_R
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(b)
	# Beside the mesh, not under it: a physics body must not inherit its squash.
	var body = Target.make(parent, "shot", p, 0.95, Callable(), idx)
	body.cb = _pop_balloon.bind(u, b, body)
	_popped[u.id] = 0


func _pop_balloon(kind: String, _idx: int, _value, u: Dictionary, b: MeshInstance3D, body: StaticBody3D) -> void:
	if kind != "shot" or not is_instance_valid(b) or not b.visible:
		return
	b.visible = false
	body.collision_layer = 0
	_popped[u.id] = int(_popped.get(u.id, 0)) + 1
	sound("pop", b.global_position, randf_range(0.9, 1.2))
	if u.id == "balloon_chair" and int(_popped[u.id]) >= 6:
		toast("Pop! That was the last balloon. The chair is going nowhere until somebody ties on new ones.")
		get_tree().call_group("achievements", "event", "balloons_popped")
	elif int(_popped[u.id]) == 1:
		toast("Pop! One balloon fewer. Somebody will tie on a new one in a minute.")
	get_tree().create_timer(BALLOON_BACK, false).timeout.connect(func():
		if is_instance_valid(b) and not b.visible:
			b.visible = true
			body.collision_layer = Target.AIRSOFT_LAYER
			_popped[u.id] = maxi(int(_popped.get(u.id, 0)) - 1, 0))


# --- Near work ----------------------------------------------------------------------------

## What an unfound find wants, by its "how" (plain fly-up finds need no tip;
## the hard ones have their own hint in the journal).
const TIP_AFTER := 2.5
const HOW_TIPS := {
	"land": "Something to find here: land on it.",
	"hover": "Something to find here: hover right beside it and hold still.",
	"through": "Something to find here: fly through it.",
	"shoot": "Something to find here: shoot it (every one, if there are several).",
	"touch": "Something to find here: bump into it or shoot it (every one, if there are several).",
	"push": "Something to find here: give it a push. Fly into it.",
	"follow": "Something to find here: stay close and follow where it goes.",
	"seq": "Something to find here: fly up to each one, in the right order.",
	"carry": "Something to find here: pick it up with the grabber claw and take it where it belongs.",
}

func _near_tick(u: Dictionary, dp: Vector3) -> void:
	if not u.get("refined", true):
		_refine(u)
	# Loose bodies wake up near the drone (once there is ground under them)
	# and go home if they fall out of the world.
	for key in u.get("movers", {}):
		var n = u.movers[key]
		if n is RigidBody3D:
			if n.freeze and u.dist < 28.0 and u.get("refined", true) and _ground_under(n):
				n.freeze = false
			if n.global_position.y < u.pos.y - 8.0:
				n.linear_velocity = Vector3.ZERO
				n.global_position = u.node.global_transform * Vector3(0, 1.0, 0)
	# The tell: a soft chime the first time an unfound, ordinary find is close.
	u.tell_t = maxf(u.tell_t - TICK, 0.0)
	if u.tell_t <= 0.0:
		for m in u.members:
			if not m.found and not m.def.get("hard", false) and m.has("wpt") and dp.distance_to(m.wpt) < TELL_R:
				u.tell_t = 45.0
				sound("tell", m.wpt)
				break
	# The tip: hang about an unfound find that wants something done and it
	# says what, once (flying up to it is not enough for these).
	for m in u.members:
		if m.found or not m.has("wpt") or m.get("tipped", false) or m.def.get("hard", false):
			continue
		var how = str(m.def.get("how", "near"))
		if not HOW_TIPS.has(how):
			continue
		if how == "shoot" and m.def.get("touch", false):
			how = "touch"
		if dp.distance_to(m.wpt) < maxf(float(m.def.get("rr", 2.0)) + 4.0, 7.0) and cond_block(m.def) == "":
			m["tip_t"] = float(m.get("tip_t", 0.0)) + TICK
			if float(m.tip_t) >= TIP_AFTER:
				m["tipped"] = true
				toast(str(HOW_TIPS[how]))
				break
		else:
			m["tip_t"] = 0.0


func _ground_under(n: RigidBody3D) -> bool:
	var p = n.global_position
	var q = PhysicsRayQueryParameters3D.create(p, p - Vector3(0, 4.0, 0), 1, [n.get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Trees and grass regrow whenever their voxel block reloads, so each built
## unit near the drone is cleared again every CLEAR_EVERY seconds: at most one
## instancer call per 0.4 s.
func _clear_vegetation() -> void:
	_clear_skip += 1
	if _clear_skip % 2 != 0 or units.is_empty() or world == null:
		return
	var t0 = Time.get_ticks_usec()
	var inst = world.get_node_or_null("VoxelLodTerrain/VoxelInstancer")
	if inst == null or not inst.has_method("remove_instances_in_sphere"):
		return
	var now = Time.get_ticks_msec() * 0.001
	for u in _built:
		if u.dist < CLEAR_R and u.clear_r > 0.0 and now >= float(u.get("clear_at", 0.0)):
			u["clear_at"] = now + (CLEAR_EVERY if u.dist > 60.0 else CLEAR_EVERY * 0.5)
			inst.remove_instances_in_sphere(u.pos + Vector3(0, 2.0, 0), u.clear_r)
			if u.to_pos != null:
				inst.remove_instances_in_sphere(u.to_pos + Vector3(0, 2.0, 0), 5.0)
			stat_clears += 1
			break
	stat_clear_usec += Time.get_ticks_usec() - t0


func is_night() -> bool:
	if force_night != null:
		return bool(force_night)
	var day = world.get("daylight") if world != null else null
	return day != null and float(day) < 0.3


func is_raining() -> bool:
	if force_rain != null:
		return bool(force_rain)
	var wx = get_tree().get_first_node_in_group("weather")
	return wx != null and float(wx.get("precip")) > 0.03


## "" if the find can be claimed now, else why not (shown once per approach).
func cond_block(f: Dictionary) -> String:
	match str(f.get("when", "")):
		"night":
			if not is_night():
				return "Nothing doing by day. Come back after dark."
		"day":
			if is_night():
				return "Too dark to make it out. Come back in daylight."
		"rain":
			if not is_raining():
				return "Bone dry. Come back when it rains."
	if f.has("after") and not is_found(str(f.after)):
		return str(f.get("after_msg", "Something is missing here. Look around the region first."))
	return ""


func _check(m: Dictionary, u: Dictionary, dp: Vector3, delta: float) -> void:
	if not m.has("wpt"):
		return
	var f: Dictionary = m.def
	var how = str(f.get("how", "near"))
	var d = dp.distance_to(m.wpt)
	if how in ["near", "hover", "land", "through", "seq", "follow"] or d < 6.0:
		var why = cond_block(f)
		if why != "":
			if d < float(f.get("rr", 5.0)) + 3.0:
				_hint(f, why)
			return
	var p: Dictionary = m.prog
	match how:
		"near":
			if d < float(f.get("rr", 4.5)):
				_found(m)
		"hover":
			if d < float(f.get("rr", 2.2)) and drone.linear_velocity.length() < 1.6:
				p["t"] = float(p.get("t", 0.0)) + delta
				if p.t >= float(f.get("t", 2.0)):
					_found(m)
			else:
				p["t"] = 0.0
		"land":
			var flat = Vector2(dp.x - m.wpt.x, dp.z - m.wpt.z).length()
			if (drone.landed or test_landed == true) and flat < float(f.get("rr", 1.8)) and absf(dp.y - m.wpt.y) < 1.6:
				_found(m)
		"through":
			var gx: Array = p.get("gx", [])
			for i in gx.size():
				if p.has(i):
					continue
				var a: Vector3 = gx[i] * _prev_dp
				var b: Vector3 = gx[i] * dp
				if (a.z > 0.0) != (b.z > 0.0) and absf(a.z - b.z) > 1e-5:
					var c = a.lerp(b, a.z / (a.z - b.z))
					var gt = m.part.gates[i]
					if absf(c.x) < gt.hw and absf(c.y) < gt.hh:
						p[i] = true
						p["n"] = int(p.get("n", 0)) + 1
						if p.n >= gx.size():
							_found(m)
						else:
							sound("ping", dp)
							toast("%s: %d/%d" % [f.name, p.n, gx.size()])
		"shoot":
			if f.get("touch", false):
				p["cool"] = maxf(float(p.get("cool", 0.0)) - delta, 0.0)
				if p.cool <= 0.0:
					for i in m.part.targets.size():
						var t = m.part.targets[i]
						if dp.distance_to(u.node.global_transform * (t.pos as Vector3)) < float(t.r) + 0.35:
							p.cool = 0.8
							_on_target("shot", i, null, m)
							break
		"push":
			for key in u.movers:
				if not key.begins_with(m.key + "/rigid"):
					continue
				var n: Node3D = u.movers[key]
				var mv = _mover_def(u, n)
				if mv.has("goal"):
					var goal: Vector3 = u.node.global_transform * (mv.goal as Vector3)
					if n.global_position.distance_to(goal) < float(mv.get("gr", 1.5)):
						_found(m)
				elif Vector2(n.global_position.x - mv.home.x, n.global_position.z - mv.home.z).length() > float(mv.get("dist", 2.5)):
					_found(m)
		"follow":
			_follow(m, u, dp, delta)
		"seq":
			var pts: Array = m.part.seq
			var i = int(p.get("i", 0))
			var rr = float(f.get("rr", 2.0))
			for j in pts.size():
				if dp.distance_to(u.node.global_transform * (pts[j] as Vector3)) < rr:
					if j == i:
						p["i"] = i + 1
						sound("ping", dp, 1.0 + 0.12 * i)
						if i + 1 >= pts.size():
							_found(m)
					elif j > i:
						if i > 0:
							sound("buzz", dp)
							toast("%s: out of order. Start again." % f.name)
						p["i"] = 0
					break


func _mover_def(u: Dictionary, n: Node3D) -> Dictionary:
	if not n.has_meta("mv"):
		return {"home": n.global_position}
	return n.get_meta("mv")


## Something leads the way: it moves along its path while the drone keeps up.
func _follow(m: Dictionary, u: Dictionary, dp: Vector3, delta: float) -> void:
	var n: Node3D = null
	for key in u.movers:
		if key.begins_with(m.key + "/node"):
			n = u.movers[key]
	var pts: Array = m.part.path
	if n == null or pts.size() < 2:
		return
	var p: Dictionary = m.prog
	var s = float(p.get("s", 0.0))
	var near = dp.distance_to(n.global_position) < float(m.def.get("rr", 9.0))
	if near:
		s += float(m.def.get("speed", 3.5)) * delta
	elif dp.distance_to(n.global_position) > 45.0 and s > 0.0:
		s = 0.0
	p["s"] = s
	var acc = 0.0
	var pos: Vector3 = pts[0]
	var done = true
	for i in pts.size() - 1:
		var seg = (pts[i + 1] as Vector3).distance_to(pts[i])
		if s <= acc + seg:
			pos = (pts[i] as Vector3).lerp(pts[i + 1], (s - acc) / maxf(seg, 0.001))
			done = false
			break
		acc += seg
		pos = pts[i + 1]
	# ("bob": a wisp floats up and down a quarter metre; the turtle walks.)
	n.position = pos + Vector3(0, float(m.def.get("bob", 0.25)) * sin(Time.get_ticks_msec() * 0.006), 0)
	if done:
		_found(m)


func _on_target(kind: String, idx: int, value, m: Dictionary) -> void:
	if m.found:
		return
	var f: Dictionary = m.def
	var how = str(f.get("how", "near"))
	if (how == "shoot" and kind != "shot") or (how == "paint" and kind != "paint") or (how == "shock" and kind != "shock"):
		return
	var why = cond_block(f)
	if why != "":
		_hint(f, why)
		return
	var p: Dictionary = m.prog
	var need = int(f.get("n", m.part.targets.size()))
	if f.has("n"):
		p["n"] = int(p.get("n", 0)) + 1
	else:
		if not p.has("hit"):
			p["hit"] = {}
		p.hit[idx] = true
		p["n"] = p.hit.size()
	if how == "paint" and f.get("colors", false):
		if not p.has("cols"):
			p["cols"] = {}
		p.cols[(value as Color).to_html(false) if value is Color else str(p.cols.size())] = true
		p["n"] = p.cols.size()
	sound("bell" if f.get("bell", false) else "ping", m.wpt, 1.0 + 0.1 * int(p.n))
	if int(p.n) >= need:
		_found(m)
	elif need > 1:
		toast("%s: %d/%d" % [f.name, int(p.n), need])


## The claw picked up / let go of a carried thing.
func _on_item(kind: String, _idx: int, _value, u: Dictionary, mv: Dictionary) -> void:
	var m = null
	for mm in u.members:
		if mm.key == mv.key:
			m = mm
	var n: Node3D = mv.node
	if m == null or not is_instance_valid(n):
		return
	if kind == "grab":
		if not m.found:
			toast(str(m.def.get("grab_msg", "Got it. Now where does it go?")))
		return
	if kind != "drop":
		return
	var dest: Vector3
	if u.has("dest_world"):
		dest = u.dest_world
	else:
		dest = u.node.global_transform * (mv.get("dest", Vector3.ZERO) as Vector3)
	var p = n.global_position
	var flat = Vector2(p.x - dest.x, p.z - dest.z).length()
	if not m.found and flat < float(mv.get("dr", 3.0)) and absf(p.y - dest.y) < 6.0 and cond_block(m.def) == "":
		n.global_position = dest
		n.remove_from_group("grabbable")
		_found(m)
		return
	# Anywhere else it settles on the ground where it was dropped.
	var gy = TQ.surface_height(p.x, p.z)
	if not is_nan(gy) and p.y > gy:
		n.global_position = Vector3(p.x, gy + float(mv.get("rest", 0.2)), p.z)


func _hint(f: Dictionary, why: String) -> void:
	var now = Time.get_ticks_msec() * 0.001
	if now - float(_hint_t.get(f.id, -100.0)) < 30.0:
		return
	_hint_t[f.id] = now
	toast("%s: %s" % [f.name, why])


# --- Claiming ---------------------------------------------------------------------------

## The balloon chair does what its sign says: sit in it and the balloons take
## the drone up, then let go.
var _ride_t := 0.0
var _ride_cool := 0.0
const RIDE_TIME := 6.0

func _start_ride() -> void:
	if int(_popped.get("balloon_chair", 0)) >= 6:
		_ride_cool = 4.0
		toast("No balloons, no lift. Somebody shot them all. Give it a minute.")
		return
	_ride_t = RIDE_TIME
	_ride_cool = RIDE_TIME + 4.0
	sound("ping", drone.global_position)
	toast("The balloons take the hint. Going up!")
	get_tree().call_group("achievements", "event", "balloon_ride")


func _balloon_ride(delta: float) -> void:
	_ride_cool = maxf(_ride_cool - delta, 0.0)
	if _ride_t <= 0.0:
		return
	if drone.dead:
		_ride_t = 0.0
		return
	_ride_t -= delta
	# A gentle, steady lift (about 45 m in all), easing in and out.
	var k = sin(clampf(1.0 - _ride_t / RIDE_TIME, 0.0, 1.0) * PI)
	var v: Vector3 = drone.linear_velocity
	v.y = maxf(v.y, 2.0 + 9.5 * k)
	drone.linear_velocity = v
	if "last_velocity" in drone:
		drone.last_velocity = v
	if _ride_t <= 0.0:
		toast("Pop! The balloons let go. Flight plan: complete.")


func _found(m: Dictionary) -> void:
	if m.found:
		return
	var f: Dictionary = m.def
	if f.id == "balloon_chair":
		_start_ride()
	var st = state()
	m.found = true
	if not (f.id in st.found):
		st.found.append(f.id)
	var pay = int(f.get("pay", 12))
	_pay(pay)
	if m.has("glint") and is_instance_valid(m.glint):
		m.glint.queue_free()
	m.erase("glint")
	for n in m.nodes:
		if is_instance_valid(n):
			n.queue_free()
	m.nodes = []
	var prog = "%s %d/%d" % [REGION_NAMES[f.r], found_in(f.r), int(totals[f.r])]
	if f.has("set"):
		var info: Dictionary = Data.SETS[f.set]
		var have = set_count(f.set)
		prog = "%s %d/%d   ·   %s" % [info.name, have, int(set_sizes[f.set]), prog]
		if have >= int(set_sizes[f.set]) and not (f.set in st.sets):
			st.sets.append(f.set)
			_pay(int(info.bonus))
			banner("%s: all %d found!" % [info.name, have], "%s   +%d crystals" % [info.done, int(info.bonus)])
			get_tree().call_group("achievements", "event", "wilds_set_" + str(f.set))
	banner("Found: %s   +%d" % [f.name, pay], "%s\n%s" % [f.text, prog])
	sound("found", drone.global_position)
	_save()
	get_tree().call_group("achievements", "event", "wilds_find")
	if st.found.size() >= members.size():
		get_tree().call_group("achievements", "event", "wilds_all")


func found_in(region: String) -> int:
	var n = 0
	for id in state().found:
		var m = members.get(id)
		if m != null and m.def.r == region:
			n += 1
	return n


func set_count(set_id: String) -> int:
	var n = 0
	for id in state().found:
		var m = members.get(id)
		if m != null and m.def.get("set", "") == set_id:
			n += 1
	return n


## Tests / debugging: claim a find as if its trigger had fired.
func debug_claim(id: String) -> bool:
	var m = members.get(id)
	if m == null or m.found:
		return false
	_found(m)
	return true


func _pay(n: int) -> void:
	stat_paid += n
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + n


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


# --- HUD / sound / journal ---------------------------------------------------------------

func _hud():
	if ui == null or not is_instance_valid(ui):
		ui = get_tree().get_first_node_in_group("ui_hud")
	return ui


func toast(text: String) -> void:
	var h = _hud()
	if h:
		h.toast(text)
	elif world and world.has_method("message"):
		world.message(text)


func banner(title: String, sub := "") -> void:
	var h = _hud()
	if h:
		h.banner(title, sub)
	elif world and world.has_method("message"):
		world.message(title + "  " + sub)


func sound(kind: String, at: Vector3, pitch := 1.0) -> void:
	if not _streams.has(kind):
		_streams[kind] = _make_stream(kind)
	var p: AudioStreamPlayer3D = _players.get(kind)
	if p == null:
		p = AudioStreamPlayer3D.new()
		p.stream = _streams[kind]
		p.unit_size = 12.0
		p.max_distance = 80.0
		p.volume_db = -8.0 if kind == "tell" else -3.0
		add_child(p)
		_players[kind] = p
	p.global_position = at
	p.pitch_scale = pitch
	p.play()


static func _make_stream(kind: String) -> AudioStreamWAV:
	var rate = 22050
	var notes = {"found": [[659.0, 0.09], [988.0, 0.09], [1318.0, 0.09], [1976.0, 0.3]], "ping": [[1175.0, 0.12]],
		"tell": [[2093.0, 0.1], [2637.0, 0.25]], "bell": [[523.0, 0.7]], "buzz": [[196.0, 0.25]], "pop": [[150.0, 0.05], [95.0, 0.06]]}.get(kind, [[880.0, 0.1]])
	var bytes = PackedByteArray()
	var total = 0
	for nt in notes:
		total += int(nt[1] * rate)
	bytes.resize(total * 2)
	var k = 0
	for nt in notes:
		var n = int(nt[1] * rate)
		for i in n:
			var t = float(i) / rate
			var env = minf(1.0, t * 300.0) * exp(-t * 4.0 / nt[1])
			var s = sin(TAU * nt[0] * t) * 0.7 + sin(TAU * nt[0] * 2.01 * t) * 0.2 + sin(TAU * nt[0] * 3.0 * t) * 0.1
			bytes.encode_s16(k * 2, int(s * env * 0.4 * 32000.0))
			k += 1
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = bytes
	return w


## The campaign journal's "Back country" section (group "journal_section").
func journal_bbcode() -> String:
	if not started:
		return ""
	var st = state()
	var lines = ["[b]Back country[/b]  [color=#889999](one-off finds out in the valley; an unfound one glints and chimes when you are close)[/color]"]
	var parts = []
	for r in ["valley", "canyon", "coast"]:
		parts.append("%s: %d/%d" % [REGION_NAMES[r], found_in(r), int(totals.get(r, 0))])
	lines.append("  " + "    ".join(parts))
	parts = []
	for sid in Data.SETS:
		var info: Dictionary = Data.SETS[sid]
		parts.append("%s%s %d/%d[/color]" % ["[color=#66ff88]" if sid in st.sets else "[color=#c8d0d8]", info.name, set_count(sid), int(set_sizes.get(sid, 0))])
	lines.append("  " + "    ".join(parts))
	var hints = []
	for f in Data.FINDS:
		if f.get("hard", false) and not (f.id in st.found):
			hints.append("[color=#c8d0d8]  ?  %s[/color]" % f.get("hint", ""))
	if not hints.is_empty():
		lines.append("  [color=#ffd24d]Rumours (%d hard ones left):[/color]" % hints.size())
		lines.append_array(hints.slice(0, 8))
		if hints.size() > 8:
			lines.append("[color=#889999]  ... and %d more rumours once those are run down.[/color]" % (hints.size() - 8))
	return "\n".join(lines)


func get_status() -> Dictionary:
	if not started:
		return {"started": false}
	var built = 0
	var beacons = 0
	for u in units:
		if u.state == 3:
			built += 1
		if u.beacon != null:
			beacons += 1
	var by_region = {}
	for r in totals:
		by_region[r] = [found_in(r), totals[r]]
	return {"started": true, "units": units.size(), "finds": members.size(), "built": built, "beacons": beacons,
		"queued": _queue.size(), "found": state().found.size(), "regions": by_region, "sets": state().sets.duplicate(),
		"builds": stat_builds, "frees": stat_frees, "paid": stat_paid,
		"avg_usec_per_frame": stat_usec / maxi(stat_frames, 1), "max_usec_frame": stat_max_usec,
		"build_max_usec": stat_build_max_usec, "attach_max_usec": stat_attach_max_usec,
		"tick_avg_usec": stat_tick_usec / maxi(int(stat_frames * 0.0 + 1), 1), "tick_max_usec": stat_tick_max_usec,
		"clears": stat_clears, "clear_usec": stat_clear_usec, "phys_usec": stat_phys_usec, "tick_usec": stat_tick_usec, "frames": stat_frames}
