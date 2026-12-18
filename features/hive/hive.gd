extends Node3D
## The alien hive under the crust: where the mini UFOs come from. It is a
## layered ALIEN CITY (hive_layout.gd): L1 the Entrance Warren, L2 Hive City
## and its districts, L3 the Breeding Halls & Prisons, L4 the Queen's Throne.
## Signal locks between the layers (hive_gates.gd) want a better video link.
##
## The cave SHAPE comes from the terrain generator (hive_terrain_builder.gd,
## from the table in hive_layout.gd). This node adds everything that lives in
## it, streamed around the drone:
##   - 6 hive nodes (glowing organs in cavern walls). Destroying one pays big
##     crystals, stops underground minis in its region for good and makes the
##     surface nights calmer (spawner.gd asks us).
##   - the Hive Queen (hive_heart.gd), the guarded boss on her throne, which
##     drops the rarest crystals and the Heart Cell perk.
##   - 3 tunnel hoop runs (pay = difficulty x seconds under par).
##   - bioluminescence: fungus clusters and guide blisters (emissive
##     multimeshes, found by raycasting the real walls when near), a few
##     short shadowless lights, spore particles, the hum of nodes.
##   - glowing markers on the entrance shafts, and deep geodes.
##   - relay beacons (features/campaign) placed underground make the veins
##     around them blaze and brighten their chamber.
##   - the city's architecture (hive_city.gd), destructible pods / egg sacs /
##     tech panels / crystal growths and breakable street furniture (lamps,
##     crates, market stalls, lanterns, mushrooms: hive_props.gd), Easter eggs
##     (hive_finds.gd), captives to free (hive_captives.gd) and the signal
##     locks (hive_gates.gd), all built when their chamber first streams in.
##   - the global river water plane (y = -48) for the Umpqua surface, with
##     holes where the entrance shafts cross it (add_water).
##
## Entrances: the Sinkhole (75, 20; 90 m east of spawn, valley floor), the
## West Rift (-300, -80; creek draw on the western hill flank) - both shafts
## are part of the terrain generator - and the Glowing Cave Mouth landmark at
## (-500, 250), whose shaft features/exploration carves into the Mouth Hall.
##
## Instance features/hive/hive.tscn once under the "world" node.
##
## Saved in drone.inventory:
##   hive_nodes_destroyed  Array of node ids
##   hive_heart_defeated   bool
##   hive_runs             {run_id: {"best": seconds|null, "runs": int}}
##   hive_geodes           {geode_id: unix time last spawned}
##   hive_finds            Array of find ids (Easter eggs found)
##   hive_rescued          Array of captive ids freed
##
## HUD contract (group "hive"): get_status() -> Dictionary
##   objective        String   current hive objective, one line
##   nodes_destroyed  int
##   nodes_total      int
##   nearest_node     null or {id, chamber, name, position: Vector3, distance: float}
##                    (the nearest node still alive)
##   heart            {state: "dormant"|"fight"|"dying"|"dead", core_hp, core_max,
##                     shield: bool, guards: int, phase: int, defeated: bool,
##                     position: Vector3}
##   underground      bool     drone below the crust (y < -60)
##   chamber          String   display name of the chamber the drone is in, or ""
##   run              null or {id, name, time, par, gate, gates, difficulty, next_gate_pos}
##   entrances        Array of {name, position: Vector3}
##   perk             bool     Heart Cell installed
##   layer            int      0 on the surface, 1..4 underground
##   layer_name       String
##   finds            {found, total}
##   rescued          {freed, total}
## goal_candidates() feeds features/ui/goals.gd (next lock, captives, finds).
## signal_jam(p) is asked by features/campaign for relay beacon range.
## show_hud = false hides this feature's own small HUD (run timer, banners,
## Heart bar) once the unified HUD draws get_status().

const Layout = preload("res://features/hive/hive_layout.gd")
const Fx = preload("res://features/hive/hive_fx.gd")
const NodeScript = preload("res://features/hive/hive_node.gd")
const HeartScript = preload("res://features/hive/hive_heart.gd")
const RunScript = preload("res://features/hive/hive_run.gd")
const HudScript = preload("res://features/hive/hive_hud.gd")
const MiniUfo = preload("res://mini_ufo.tscn")
const WaterScript = preload("res://features/hive/hive_water.gd")
const CityScript = preload("res://features/hive/hive_city.gd")
const PropsScript = preload("res://features/hive/hive_props.gd")
const FindsScript = preload("res://features/hive/hive_finds.gd")
const CaptivesScript = preload("res://features/hive/hive_captives.gd")
const GatesScript = preload("res://features/hive/hive_gates.gd")
const GENERATOR_PATH := "res://features/hive/hive_terrain_generator.tres"

const TICK := 0.25
const CHAMBER_ACTIVE := 70.0       # metres beyond a chamber's radius
const RAYS_PER_TICK := 10
const NODE_CRYSTALS := 3
const GEODE_RESPAWN := 1200.0      # seconds (real time)
const DEFENDER_MAX_MINIS := 4
const BEACON_GLOW_RADIUS := 38.0

## Tier palettes: entrances cool cyan/green, galleries teal/violet, deep
## magenta, the Heart red - colour tells you which way is down.
const TIER_COLORS := [Color(0.15, 0.9, 0.7), Color(0.45, 0.4, 1.0), Color(0.95, 0.2, 0.8), Color(1.0, 0.15, 0.3)]
const NODE_COLORS := {"mouth": Color(0.3, 1.0, 0.7), "brood": Color(0.6, 0.5, 1.0), "garden": Color(0.45, 1.0, 0.4),
	"veinhall": Color(0.3, 0.8, 1.0), "nursery": Color(1.0, 0.4, 0.9), "sentinel": Color(1.0, 0.45, 0.3)}

var world: Node = null
var drone: Node3D = null
var hud
var show_hud := true
## The global river water plane (y = -48) for the Umpqua surface, with holes
## at the hive shafts. Turn off if the world gets its own.
@export var add_water := true
var water: MeshInstance3D = null
var nodes := {}            # id -> hive_node
var heart: Node3D = null
var runs := {}             # id -> hive_run
var current_run = null
var chambers := {}         # id -> runtime dict
var tunnels := {}          # id -> runtime dict
var shaft_markers := []
var spores: GPUParticles3D
var beacon_lights := []
var terrain_mat: ShaderMaterial = null
var _setup_done := false
var _timer := 0.0
var _beacon_timer := 0.0
var _space: PhysicsDirectSpaceState3D
var _gen: VoxelGenerator = null
var _defender_index := 0
var _was_in_chamber := ""
var city = null
var props = null
var finds = null
var captives = null
var gates = null
var _populate := []        # chamber / tunnel dicts waiting for their furniture


func _ready() -> void:
	add_to_group("hive")
	add_to_group("respawn_point")


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _process(delta: float) -> void:
	if not _setup_done:
		_try_setup()
		return
	if drone == null or not is_instance_valid(drone):
		return
	var dp = drone.global_position
	if not drone.get("dead"):
		_last_alive = dp
	if spores:
		spores.global_position = dp
		var under = dp.y < Layout.HIVE_TOP
		if spores.emitting != under:
			spores.emitting = under
	_timer -= delta
	if _timer <= 0.0:
		_timer = TICK
		_tick(dp)
	_beacon_timer -= delta
	if _beacon_timer <= 0.0:
		_beacon_timer = 1.0
		_update_beacons(dp)


func _try_setup() -> void:
	if world == null:
		world = _find_world()
		if world == null:
			return
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary):
		return
	drone = d
	var inv = drone.inventory
	if not (inv.get("hive_nodes_destroyed") is Array):
		inv["hive_nodes_destroyed"] = []
	if not inv.has("hive_heart_defeated"):
		inv["hive_heart_defeated"] = false
	if not (inv.get("hive_runs") is Dictionary):
		inv["hive_runs"] = {}
	if not (inv.get("hive_geodes") is Dictionary):
		inv["hive_geodes"] = {}
	var terrain = world.get_node_or_null("VoxelLodTerrain")
	if terrain:
		if terrain.material is ShaderMaterial and terrain.material.shader and terrain.material.shader.resource_path.begins_with("res://features/hive/"):
			terrain_mat = terrain.material
		_gen = terrain.generator
	_space = get_world_3d().direct_space_state
	hud = HudScript.new()
	hud.name = "hive_hud"
	hud.hive = self
	add_child(hud)
	_build_all()
	_apply_perk()
	_setup_done = true
	if drone.get("tutorial_mode"):
		set_process(false)


# --- Build -----------------------------------------------------------------------

func _build_all() -> void:
	city = CityScript.new(self)
	props = PropsScript.new(self)
	add_child(props)
	finds = FindsScript.new(self)
	add_child(finds)
	captives = CaptivesScript.new(self)
	add_child(captives)
	gates = GatesScript.new(self)
	add_child(gates)
	gates.build()
	for k in Layout.CHAMBERS:
		var ch = Layout.CHAMBERS[k]
		var jobs = []
		for dir in _fib_dirs(44):
			jobs.append({"from": ch.c, "to": ch.c + dir * ((dir * ch.r).length() * 1.9 + 3.0), "tries": 0})
		var c = {"id": k, "data": ch, "active": false, "jobs": jobs, "hits": [], "populated": false,
			"dressed": false, "root": null, "light": null, "geodes": [], "rng": RandomNumberGenerator.new()}
		c.rng.seed = hash(k)
		var root = Node3D.new()
		root.name = "chamber_" + k
		add_child(root)
		c.root = root
		root.visible = false
		var l = Fx.light(TIER_COLORS[ch.tier], 2.2, max(ch.r.x, ch.r.z) * 1.4, 140.0)
		l.position = ch.c + Vector3(0, ch.r.y * 0.25, 0)
		root.add_child(l)
		c.light = l
		chambers[k] = c
	for k in Layout.TUNNELS:
		var t = Layout.TUNNELS[k]
		var tjobs = []
		for smp in _tunnel_samples(t):
			tjobs.append({"from": smp.p, "to": smp.p + smp.dir * (t.r * 3.0 + 2.0), "tries": 0})
		tunnels[k] = {"id": k, "data": t, "jobs": tjobs, "hits": [], "dressed": false, "populated": false,
			"root": null, "active": false, "tier": max(Layout.CHAMBERS[t.from].tier, Layout.CHAMBERS[t.to].tier)}
		var root = Node3D.new()
		root.name = "tunnel_" + k
		root.visible = false
		add_child(root)
		tunnels[k].root = root
	var destroyed: Array = drone.inventory["hive_nodes_destroyed"]
	for id in Layout.NODES:
		var nd = Layout.NODES[id]
		var ch = Layout.CHAMBERS[nd.chamber]
		var n = Node3D.new()
		n.set_script(NodeScript)
		n.setup(self, id, nd.chamber, nd.dir, NODE_COLORS.get(nd.chamber, Color(1, 0.3, 0.8)), id in destroyed)
		add_child(n)
		# First guess from the layout; refined against the real wall when near.
		var dirn = nd.dir.normalized()
		var reach = (dirn * ch.r).length()
		n.global_position = ch.c + dirn * (reach - 1.5)
		n.global_basis = Fx.basis_up(-dirn)
		n.set_active(false)
		nodes[id] = n
	var hc = Layout.CHAMBERS["heart"]
	heart = Node3D.new()
	heart.set_script(HeartScript)
	heart.setup(self, hc.c, hc.floor, bool(drone.inventory["hive_heart_defeated"]))
	add_child(heart)
	heart.set_drone(drone)
	heart.set_active(false)
	for id in Layout.RUNS:
		var r = Node3D.new()
		r.set_script(RunScript)
		r.setup(self, id, Layout.RUNS[id])
		add_child(r)
		runs[id] = r
	_build_shaft_markers()
	_build_spores()
	if add_water:
		water = MeshInstance3D.new()
		water.set_script(WaterScript)
		water.name = "river_water"
		var holes = []
		for k in Layout.SHAFTS:
			var sh = Layout.SHAFTS[k]
			holes.append(Vector3(sh.x, sh.z, sh.r + 0.4))
		holes.append(Vector3(Layout.CAVE_MOUTH.x, Layout.CAVE_MOUTH.z, 4.2))
		water.holes = holes
		add_child(water)


static func _fib_dirs(n: int) -> Array:
	var out = []
	var ga = PI * (3.0 - sqrt(5.0))
	for i in n:
		var y = 1.0 - (i + 0.5) / n * 2.0
		var r = sqrt(1.0 - y * y)
		out.append(Vector3(cos(ga * i) * r, y, sin(ga * i) * r))
	return out


static func _tunnel_samples(t: Dictionary) -> Array:
	var out = []
	var flip = false
	for i in t.pts.size() - 1:
		var a: Vector3 = t.pts[i]
		var b: Vector3 = t.pts[i + 1]
		var n = maxi(1, int(a.distance_to(b) / 5.0))
		for j in n:
			var p = a.lerp(b, (j + 0.5) / n)
			var along = (b - a).normalized()
			var side = along.cross(Vector3.UP).normalized()
			if side.length() < 0.1:
				side = Vector3.RIGHT
			flip = not flip
			out.append({"p": p, "dir": (Vector3.UP * 0.8 + side * (0.7 if flip else -0.7)).normalized()})
	return out


func _build_shaft_markers() -> void:
	var list = []
	for k in Layout.SHAFTS:
		var s = Layout.SHAFTS[k]
		list.append({"name": s.name, "x": s.x, "z": s.z, "r": s.r, "hall": s.hall, "rim": true})
	# The cave mouth landmark has its own rim and light pillar.
	var cm = Layout.CAVE_MOUTH
	list.append({"name": cm.name, "x": cm.x, "z": cm.z, "r": 3.6, "hall": cm.hall, "rim": false})
	for s in list:
		var root = Node3D.new()
		root.name = "entrance_" + String(s.name).to_snake_case()
		add_child(root)
		var top = _surface_height(s.x + s.r + 1.5, s.z)
		var hall = Layout.CHAMBERS[s.hall]
		root.global_position = Vector3(s.x, top, s.z)
		var m = {"root": root, "x": s.x, "z": s.z, "r": s.r, "top": top, "refined": not s.rim, "name": s.name, "hall_floor": hall.floor}
		if s.rim:
			var kit = SurfaceTool.new()
			kit.begin(Mesh.PRIMITIVE_TRIANGLES)
			var rim_body = StaticBody3D.new()     # the spikes are solid
			rim_body.name = "rim_spikes"
			var rng = RandomNumberGenerator.new()
			rng.seed = hash(s.name)
			for i in 9:
				var a = TAU * i / 9.0 + rng.randf_range(-0.15, 0.15)
				var rr = s.r + 1.8 + rng.randf_range(0.0, 1.6)
				var h = rng.randf_range(2.5, 6.0)
				var cyl = CylinderMesh.new()
				cyl.top_radius = 0.0
				cyl.bottom_radius = rng.randf_range(0.3, 0.6)
				cyl.height = h
				cyl.radial_segments = 5
				cyl.rings = 1
				var out = Vector3(cos(a), 0, sin(a))
				var b = Fx.basis_up((Vector3.UP + out * 0.45).normalized())
				kit.append_from(cyl, 0, Transform3D(b, out * rr + Vector3(0, h * 0.4 - 0.8, 0)))
				var cs = CollisionShape3D.new()      # a cone: a thinner cylinder, a bit shorter
				var csh = CylinderShape3D.new()
				csh.radius = cyl.bottom_radius * 0.6
				csh.height = h * 0.85
				cs.shape = csh
				cs.transform = Transform3D(b, out * rr + Vector3(0, h * 0.4 - 0.8, 0) - b.y * h * 0.075)
				rim_body.add_child(cs)
			var rim = MeshInstance3D.new()
			rim.mesh = kit.commit()
			rim.material_override = Fx.glow_mat(Color(1.0, 0.35, 0.85), 2.4)
			rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			rim.visibility_range_end = 1500.0
			root.add_child(rim)
			root.add_child(rim_body)
			# Light pillar: visible from far away, day and night.
			var pillar = MeshInstance3D.new()
			var cm2 = CylinderMesh.new()
			cm2.top_radius = s.r * 1.3
			cm2.bottom_radius = s.r * 0.8
			cm2.height = 90.0
			cm2.radial_segments = 12
			cm2.rings = 1
			cm2.cap_top = false
			cm2.cap_bottom = false
			pillar.mesh = cm2
			pillar.position = Vector3(0, 45.0, 0)
			pillar.material_override = Fx.add_mat(Color(1.0, 0.3, 0.8, 0.22), 1.0)
			pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			pillar.visibility_range_end = 1800.0
			root.add_child(pillar)
			var l = Fx.light(Color(1.0, 0.4, 0.85), 2.0, 14.0, 160.0)
			l.position = Vector3(0, 2.0, 0)
			root.add_child(l)
			var lbl = Label3D.new()
			lbl.text = s.name
			lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			lbl.pixel_size = 0.01
			lbl.font_size = 64
			lbl.outline_size = 12
			lbl.modulate = Color(1.0, 0.7, 0.95)
			lbl.position = Vector3(0, 8.0, 0)
			lbl.visibility_range_end = 120.0
			root.add_child(lbl)
		if s.rim:
			# Guide blisters spiralling down the shaft wall (no noise above
			# the hive: the wall is exactly s.r from the axis).
			var mm = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = Fx.blister_mesh()
			var xf = []
			var yy = top - 4.0
			var k = 0
			while yy > hall.c.y + hall.r.y - 2.0:
				for j in 3:
					var a = TAU * j / 3.0 + k * 0.7
					var n = -Vector3(cos(a), 0, sin(a))
					xf.append(Transform3D(Fx.basis_up(n), Vector3(cos(a) * s.r, yy - top, sin(a) * s.r) - n * 0.05))
				yy -= 6.0
				k += 1
			mm.instance_count = xf.size()
			for i in xf.size():
				mm.set_instance_transform(i, xf[i])
			var mmi = MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = Fx.glow_mat(Color(1.0, 0.35, 0.85), 3.0)
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = 200.0
			root.add_child(mmi)
			m["blisters"] = mmi
		# A glow at the bottom of the drop, so you can see where you land.
		var bl = Fx.light(TIER_COLORS[0], 1.6, 12.0, 120.0)
		root.add_child(bl)
		bl.global_position = Vector3(s.x, hall.floor + 3.0, s.z)
		m["bottom_light"] = bl
		shaft_markers.append(m)


## Ground height at (x, z) straight from the terrain generator (it can be
## sampled before the terrain streams in). Same idea as features/exploration.
func _surface_height(x: float, z: float) -> float:
	if _gen == null:
		return -40.0
	var b = VoxelBuffer.new()
	b.create(1, 480, 1)
	b.set_channel_depth(VoxelBuffer.CHANNEL_INDICES, VoxelBuffer.DEPTH_8_BIT)
	_gen.generate_block(b, Vector3i(roundi(x), -100, roundi(z)), 0)
	for i in range(479, -1, -1):
		if b.get_voxel_f(0, i, 0, VoxelBuffer.CHANNEL_SDF) < 0.0:
			return -100.0 + i
	return -40.0


func _build_spores() -> void:
	spores = GPUParticles3D.new()
	spores.name = "spores"
	spores.amount = 140
	spores.lifetime = 7.0
	spores.preprocess = 4.0
	spores.local_coords = false
	spores.visibility_aabb = AABB(Vector3(-16, -10, -16), Vector3(32, 20, 32))
	var pm = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12, 6, 12)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.3
	pm.gravity = Vector3(0, 0.05, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 4.0
	pm.scale_min = 0.4
	pm.scale_max = 1.0
	var grad = Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0))
	grad.add_point(0.2, Color(1, 1, 1, 1))
	grad.add_point(0.8, Color(1, 1, 1, 1))
	grad.set_color(grad.get_point_count() - 1, Color(1, 1, 1, 0))
	var gt = GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	spores.process_material = pm
	var q = QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var m = Fx.add_mat(Color(0.6, 1.0, 0.8, 1.0), 2.0).duplicate()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	q.material = m
	spores.draw_pass_1 = q
	spores.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spores.emitting = false
	add_child(spores)


# --- Streaming -------------------------------------------------------------------------

func _tick(dp: Vector3) -> void:
	var in_chamber = ""
	var dressing = []    # [distance, item, is_chamber]
	for k in chambers:
		var c = chambers[k]
		var ch = c.data
		var d = dp.distance_to(ch.c) - max(ch.r.x, ch.r.z)
		var on = d < CHAMBER_ACTIVE
		if on != c.active:
			c.active = on
			c.root.visible = on
		if Layout.chamber_sdf(ch, dp) < 1.0:
			in_chamber = k
		if on and not c.dressed:
			dressing.append([max(d, 0.0), c, true])
		if on and not c.populated and not (c in _populate):
			_populate.append(c)
		if on and c.dressed:
			_tick_geodes(c, dp)
	if in_chamber != _was_in_chamber:
		_was_in_chamber = in_chamber
	for k in tunnels:
		var t = tunnels[k]
		var near = _near_polyline(dp, t.data.pts, 45.0)
		if near != t.active:
			t.active = near
			t.root.visible = near
		if near and not t.dressed:
			dressing.append([_polyline_distance(dp, t.data.pts), t, false])
		if near and not t.populated and not (t in _populate):
			_populate.append(t)
	# Furniture: one chamber (or street tunnel) per tick, nearest first.
	if not _populate.is_empty():
		_populate.sort_custom(func(a, b): return _item_dist(a, dp) < _item_dist(b, dp))
		_populate_one(_populate.pop_front())
	finds.tick(dp, _space, [drone.get_rid()])
	captives.tick(dp, _space, [drone.get_rid()])
	# Raycast the nearest undressed places first (their collision is there).
	dressing.sort_custom(func(a, b): return a[0] < b[0])
	var budget = RAYS_PER_TICK
	for e in dressing:
		if budget <= 0:
			break
		budget = _dress(e[1], e[2], budget)
	for id in nodes:
		var n = nodes[id]
		var ch = Layout.CHAMBERS[n.chamber_id]
		var d = dp.distance_to(n.global_position)
		var on = d < 110.0
		if on != n.visible:
			n.set_active(on)
		if on and not n.refined and d < 80.0:
			var reach = (n.dir * ch.r).length() * 1.8
			n.refine(_space, ch.c, reach, [drone.get_rid()])
	var hd = dp.distance_to(heart.global_position)
	var hon = hd < 120.0
	if hon != heart.visible:
		heart.set_active(hon)
	for id in runs:
		var r = runs[id]
		var on = r == current_run or dp.distance_to(r.centers[0]) < 90.0 or _near_polyline(dp, r.centers, 40.0)
		if on != r.active:
			r.set_active(on)
	for m in shaft_markers:
		if not m.refined and Vector2(dp.x - m.x, dp.z - m.z).length() < 120.0:
			var from = Vector3(m.x + m.r + 1.5, m.top + 30.0, m.z)
			var q = PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -60, 0), 1)
			q.exclude = [drone.get_rid()]
			var hit = _space.intersect_ray(q)
			if not hit.is_empty():
				m.top = hit.position.y
				m.root.global_position = Vector3(m.x, m.top, m.z)
				m.bottom_light.global_position = Vector3(m.x, m.hall_floor + 3.0, m.z)
				m.refined = true


func _item_dist(item: Dictionary, dp: Vector3) -> float:
	if item.data.has("pts"):
		return _polyline_distance(dp, item.data.pts)
	return dp.distance_to(item.data.c)


func _populate_one(item: Dictionary) -> void:
	item.populated = true
	if item.data.has("pts"):
		if item.data.get("street", false):
			props.add_spots(item.root, city.build_tunnel(item.data, item.root))
		city.build_arrows(str(item.get("id", "")), item.data, item.root)
		return
	var spots = city.build(item.id, item.root)
	props.add_spots(item.root, spots)
	finds.build_chamber(item.id, item.root)
	captives.build_chamber(item.id, item.root)


static func _polyline_distance(p: Vector3, pts: Array) -> float:
	var best = INF
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var ab: Vector3 = pts[i + 1] - a
		var t = clamp((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = min(best, (a + ab * t).distance_to(p))
	return best


static func _near_polyline(p: Vector3, pts: Array, r: float) -> bool:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var ab = b - a
		var t = clamp((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		if (a + ab * t).distance_to(p) < r:
			return true
	return false


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q = PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [drone.get_rid()]
	var hit = _space.intersect_ray(q)
	if hit.is_empty() or not String(hit.collider.name).begins_with("VoxelLodTerrain"):
		return {}
	return hit


## Rays from a chamber centre out to its walls (or from a tunnel's centre
## line up to its ceiling), a few per tick. A miss (collision not streamed in
## yet) goes to the back of the queue; once all are back, the place is
## dressed: fungus and geodes for chambers, guide blisters for tunnels.
func _dress(item: Dictionary, is_chamber: bool, budget: int) -> int:
	var tried = 0
	var n = item.jobs.size()
	while budget > 0 and not item.jobs.is_empty() and tried < n:
		var j = item.jobs.pop_front()
		tried += 1
		if drone.global_position.distance_to(j.from) > 75.0:
			item.jobs.push_back(j)    # too far for collision; later
			continue
		budget -= 1
		var hit = _ray(j.from, j.to)
		if hit.is_empty():
			j.tries += 1
			if j.tries < 12:
				item.jobs.push_back(j)
			continue
		item.hits.append([hit.position, hit.normal])
	if item.jobs.is_empty():
		if is_chamber:
			_grow_chamber(item)
		else:
			_grow_tunnel(item)
		item.dressed = true
	return budget


func _grow_chamber(c: Dictionary) -> void:
	var ch = c.data
	var rng: RandomNumberGenerator = c.rng
	var color: Color = TIER_COLORS[ch.tier]
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Fx.fungus_mesh()
	var xforms = []
	var floors = []
	for h in c.hits:
		var p: Vector3 = h[0]
		var n: Vector3 = h[1]
		if n.y > 0.75:
			floors.append(h)
		if rng.randf() < 0.55:
			var count = rng.randi_range(4, 9)
			for i in count:
				var b = Fx.basis_up(n, rng.randf() * TAU)
				var off = b.x * rng.randf_range(-1.2, 1.2) + b.z * rng.randf_range(-1.2, 1.2)
				var s = rng.randf_range(0.6, 2.2)
				xforms.append(Transform3D(b.scaled(Vector3.ONE * s), p + off - n * 0.15))
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = Fx.glow_mat(color, 1.4)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 130.0
	c.root.add_child(mmi)
	# Geodes: crystal clusters on the floor of the deeper chambers.
	if ch.tier >= 1:
		var n_geo = 2 if ch.tier < 3 else 3
		floors.shuffle()
		for i in min(n_geo, floors.size()):
			_make_geode(c, "%s_%d" % [c.id, i], floors[i][0])
	props.dress_from_hits(c)


func _make_geode(c: Dictionary, id: String, pos: Vector3) -> void:
	var kit = SurfaceTool.new()
	kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(id)
	for i in 7:
		var a = rng.randf() * TAU
		var tilt = rng.randf_range(0.0, 0.6)
		var dir = Vector3(cos(a) * tilt, 1.0, sin(a) * tilt).normalized()
		var h = rng.randf_range(0.6, 1.6)
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.0
		cyl.bottom_radius = rng.randf_range(0.12, 0.25)
		cyl.height = h
		cyl.radial_segments = 5
		cyl.rings = 1
		kit.append_from(cyl, 0, Transform3D(Fx.basis_up(dir), dir * h * 0.5))
	var mi = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = Fx.glow_mat(Color(1.0, 1.0, 0.9), 1.6)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 100.0
	c.root.add_child(mi)
	mi.global_position = pos
	# Solid, but not breakable: the geode is the crystal source that refills
	# every GEODE_RESPAWN seconds (_tick_geodes).
	var body = StaticBody3D.new()
	body.name = "hive_geode"
	var cs = CollisionShape3D.new()
	var sh = CylinderShape3D.new()
	sh.radius = 0.45
	sh.height = 1.3
	cs.shape = sh
	cs.position = Vector3(0, 0.6, 0)
	body.add_child(cs)
	mi.add_child(body)
	c.geodes.append({"id": id, "pos": pos, "mesh": mi, "spawned_session": false})


func geode_value(pos: Vector3) -> int:
	# The rarest (white, 200+) only down in the Heart chamber.
	var depth = Layout.depth_of(pos)
	if pos.y < Layout.CHAMBERS["heart"].c.y + 25.0:
		return 200
	return roundi(depth * 0.5)


func _tick_geodes(c: Dictionary, dp: Vector3) -> void:
	var now = Time.get_unix_time_from_system()
	var saved: Dictionary = drone.inventory["hive_geodes"]
	for g in c.geodes:
		if g.spawned_session or dp.distance_to(g.pos) > 30.0:
			continue
		var last = float(saved.get(g.id, 0.0))
		if now - last < GEODE_RESPAWN:
			continue
		g.spawned_session = true
		saved[g.id] = now
		var v = geode_value(g.pos)
		for i in 3:
			var a = TAU * i / 3.0
			world.add_crystal_to_world(v, g.pos + Vector3(cos(a) * 0.8, 0.8, sin(a) * 0.8))


func _grow_tunnel(t: Dictionary) -> void:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Fx.blister_mesh()
	var xforms = []
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(t.id)
	for h in t.hits:
		var n: Vector3 = h[1]
		var b = Fx.basis_up(n, rng.randf() * TAU)
		for i in rng.randi_range(1, 3):
			var off = b.x * rng.randf_range(-0.5, 0.5) + b.z * rng.randf_range(-0.5, 0.5)
			xforms.append(Transform3D(b.scaled(Vector3.ONE * rng.randf_range(0.7, 1.6)), h[0] + off - n * 0.08))
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var col = TIER_COLORS[t.tier].lerp(TIER_COLORS[min(t.tier + 1, 3)], 0.3)
	mmi.material_override = Fx.glow_mat(col, 3.0)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 90.0
	t.root.add_child(mmi)
	# A dim light every ~28 m so the walls read; they only exist while the
	# drone is within 45 m of this tunnel and fade out at 45 m.
	var last = null
	for h in t.hits:
		if last == null or h[0].distance_to(last) > (24.0 if t.data.r >= 2.0 else 16.0):
			last = h[0]
			var l = Fx.light(col, 4.0, 14.0, 40.0)
			l.position = h[0] + h[1] * 0.9
			t.root.add_child(l)


# --- Relay beacons (features/campaign) -------------------------------------------------

func underground_beacons() -> Array:
	var out = []
	var placed = drone.inventory.get("relay_beacons_placed", [])
	if placed is Array:
		for p in placed:
			if p is Array and p.size() == 3 and float(p[1]) < Layout.HIVE_TOP:
				out.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	return out


## Relay beacon range multiplier at p (features/campaign asks): the deeper
## layers jam cheap video links (hive_gates.gd).
func signal_jam(p: Vector3) -> float:
	if gates == null:
		return 1.0
	return gates.signal_jam(p)


## features/hive/hive_dig.gd asks before carving: the rock around a closed
## signal lock is armoured, so a lock cannot simply be dug around. Says so
## once in a while, or the pilot only sees their shots doing nothing.
var _dig_said := -10.0
func dig_blocked(p: Vector3) -> bool:
	if gates == null or not gates.blocks_dig(p):
		return false
	var now = Time.get_ticks_msec() / 1000.0
	# (Only for the pilot's own digging: a gnat's stray shot into the shell
	# while the pilot is somewhere else is nobody's business.)
	var mine = drone != null and is_instance_valid(drone) and drone.global_position.distance_to(p) < 45.0
	if mine and now - _dig_said > 6.0:
		_dig_said = now
		toast("The shell around the signal lock is armoured. Open the lock itself: a better video link, or two relay beacons in this tunnel.")
	return true


## features/campaign asks after dropping a beacon down here: what it did for
## the nearest closed signal lock.
func beacon_lock_report(p: Vector3) -> String:
	if gates == null:
		return ""
	return gates.beacon_lock_report(p)


func _update_beacons(dp: Vector3) -> void:
	if gates:
		gates.refresh(dp)
	var list = underground_beacons()
	list.sort_custom(func(a, b): return a.distance_squared_to(dp) < b.distance_squared_to(dp))
	if terrain_mat:
		var arr = []
		for i in 8:
			if i < list.size():
				arr.append(Vector4(list[i].x, list[i].y, list[i].z, BEACON_GLOW_RADIUS))
			else:
				arr.append(Vector4(0, 0, 0, 0))
		terrain_mat.set_shader_parameter("beacons", arr)
		terrain_mat.set_shader_parameter("beacon_count", min(list.size(), 8))
	# A soft light at the two nearest beacons close by.
	while beacon_lights.size() < 2:
		var l = Fx.light(Color(0.75, 0.95, 1.0), 1.4, 18.0, 70.0)
		l.visible = false
		add_child(l)
		beacon_lights.append(l)
	for i in beacon_lights.size():
		var l = beacon_lights[i]
		l.visible = i < list.size() and list[i].distance_to(dp) < 80.0
		if l.visible:
			l.global_position = list[i] + Vector3(0, 2.5, 0)
	# Chambers with a beacon in them light up properly.
	for k in chambers:
		var c = chambers[k]
		var lit = false
		for b in list:
			if Layout.chamber_sdf(c.data, b) < 12.0:
				lit = true
				break
		c.light.light_energy = 4.0 if lit else 2.2


# --- Gameplay hooks ---------------------------------------------------------------------

func is_node_destroyed(id: String) -> bool:
	return id in drone.inventory.get("hive_nodes_destroyed", [])


func destroyed_count() -> int:
	var n = 0
	for id in Layout.NODES:
		if is_node_destroyed(id):
			n += 1
	return n


func on_node_hit(_n) -> void:
	pass


func on_node_destroyed(n) -> void:
	var inv = drone.inventory
	if not (n.node_id in inv["hive_nodes_destroyed"]):
		inv["hive_nodes_destroyed"].append(n.node_id)
	var depth = Layout.depth_of(n.global_position)
	var value = roundi(40.0 + 0.6 * depth)
	var out = -n.dir
	for i in NODE_CRYSTALS:
		var a = TAU * i / NODE_CRYSTALS
		var side = Fx.basis_up(out)
		var p = n.global_position + out * 2.5 + (side.x * cos(a) + side.z * sin(a)) * 1.0
		world.add_crystal_to_world(value, p)
	_save()
	var left = Layout.NODES.size() - destroyed_count()
	var sub = "No more minis from the %s. %d crystals of %d each spilled out." % [Layout.CHAMBERS[n.chamber_id].name, NODE_CRYSTALS, value]
	if left > 0:
		banner("Hive node destroyed  (%d/%d)" % [destroyed_count(), Layout.NODES.size()], sub)
	else:
		banner("Every hive node is dead!", "The hive is weakened. Descend to the Queen's throne.")
	toast("Hive node destroyed: the surface nights will be calmer.")


func on_heart_state(_s: String) -> void:
	pass


func on_heart_defeated(h) -> void:
	drone.inventory["hive_heart_defeated"] = true
	for p in h.reward_positions():
		world.add_crystal_to_world(h.REWARD_VALUE, p)
	_apply_perk()
	_save()
	banner("THE HIVE QUEEN IS DEFEATED", "Her heart is still. Installed %s: %s" % [h.PERK.name, h.PERK.desc], 8.0)
	toast("Installed %s: %s" % [h.PERK.name, h.PERK.desc])


func on_drone_hit() -> void:
	pass


## Heart Cell perk: applied once per drone instance on top of everything else.
func _apply_perk() -> void:
	if not bool(drone.inventory.get("hive_heart_defeated", false)):
		return
	if drone.get_meta("hive_perk_applied", false):
		return
	drone.set_meta("hive_perk_applied", true)
	if "max_power_cell" in drone:
		drone.max_power_cell = drone.max_power_cell * 1.2
	if "power_gain_at_rest" in drone:
		drone.power_gain_at_rest = drone.power_gain_at_rest * 1.25


## Crashed or shot down inside the hive, the pilot comes back at the nearest
## relay beacon they dropped down there (drone.gd asks group "respawn_point"):
## the same place a lost video link already recovers them (campaign failsafe),
## not the home pad hundreds of metres of tunnel above. Only when a beacon is
## within RESPAWN_BEACON_RANGE of where they went down; the crystals still
## spill where they fell. The Queen's own throne-door recovery comes first.
const RESPAWN_BEACON_RANGE := 300.0
var _last_alive := Vector3.ZERO
func respawn_point():
	if not _setup_done:
		return null
	if heart != null and is_instance_valid(heart) and heart.has_method("respawn_point"):
		var hp = heart.respawn_point()
		if hp is Vector3:
			return hp
	if _last_alive.y > Layout.HIVE_TOP:
		return null
	var best = null
	var bd = RESPAWN_BEACON_RANGE
	for b in underground_beacons():
		var dist = (b as Vector3).distance_to(_last_alive)
		if dist < bd:
			bd = dist
			best = b
	if best == null:
		return null
	banner("WHOOP DOWN", "Recovered at your nearest relay beacon. Your crystals are where you fell.")
	return (best as Vector3) + Vector3(0, 0.7, 0)


## A node or the Heart calls for help: one mini UFO, within the caps.
func spawn_defender(pos: Vector3) -> void:
	if get_tree().get_nodes_in_group("mini_ufos").size() >= DEFENDER_MAX_MINIS:
		return
	var m = MiniUfo.instantiate()
	m.name = "mini_ufo_hive_%d" % _defender_index
	_defender_index += 1
	# Placed before it enters the tree: with a deferred position the defender
	# spent its first frame (and its _ready) at the world origin.
	m.position = (world as Node3D).to_local(pos) if world is Node3D else pos
	world.add_child(m)


# --- Spawn gating (spawner.gd) -----------------------------------------------------------

## The node that owns the region around p ("" for the Heart's own chamber).
func region_owner(p: Vector3) -> String:
	var ch = Layout.nearest_chamber(p)
	for id in Layout.NODES:
		if ch in Layout.NODES[id].region:
			return id
	return ""


## Where an underground mini may spawn for a drone at p: null = nowhere
## (its region's node is dead, or it is the Heart's chamber). Otherwise a
## position: out of the region's living node when it is close, else
## Vector3.INF (= the spawner's own spawn point).
func underground_spawn_point(p: Vector3):
	var ch = Layout.nearest_chamber(p)
	if ch == "heart" and Layout.chamber_sdf(Layout.CHAMBERS["heart"], p) < 25.0:
		return null
	var owner_id = region_owner(p)
	if owner_id == "":
		return null if destroyed_count() >= Layout.NODES.size() else Vector3.INF
	if is_node_destroyed(owner_id):
		return null
	var n = nodes.get(owner_id)
	if n and n.global_position.distance_to(p) < 70.0:
		return n.global_position - n.dir * 3.0
	return Vector3.INF


## Chance (0..1) that a surface night spawn goes ahead: fewer minis while
## more nodes are destroyed (and fewer still once the Heart is dead).
func night_spawn_chance() -> float:
	var frac = float(destroyed_count()) / float(Layout.NODES.size())
	var c = 1.0 - 0.75 * frac
	if bool(drone.inventory.get("hive_heart_defeated", false)):
		c *= 0.6
	return c


# --- Helpers ------------------------------------------------------------------------------

func pay(amount: int) -> void:
	if amount <= 0:
		return
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + amount
	_save()


func toast(text: String) -> void:
	if world and world.has_method("message"):
		world.message(text)


func banner(title: String, sub := "", time := 5.0) -> void:
	if hud:
		hud.banner(title, sub, time)


func run_sound(what: String) -> void:
	if hud:
		hud.play(what)


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


# --- Status ---------------------------------------------------------------------------------

func get_status() -> Dictionary:
	if not _setup_done:
		return {"objective": "", "nodes_destroyed": 0, "nodes_total": Layout.NODES.size(), "nearest_node": null,
			"heart": {}, "underground": false, "chamber": "", "run": null, "entrances": [], "perk": false}
	var dp = drone.global_position
	var nearest = null
	var best = INF
	for id in nodes:
		var n = nodes[id]
		if n.dead:
			continue
		var d = dp.distance_to(n.global_position)
		if d < best:
			best = d
			nearest = {"id": id, "chamber": n.chamber_id, "name": Layout.CHAMBERS[n.chamber_id].name,
				"position": n.global_position, "distance": d}
	var hs = heart.status()
	hs["defeated"] = bool(drone.inventory.get("hive_heart_defeated", false))
	hs["position"] = heart.global_position
	var done = destroyed_count()
	var total = Layout.NODES.size()
	var underground = dp.y < Layout.CRUST_TOP
	var objective = ""
	var layer = Layout.layer_of(dp)
	var lock = _next_lock(dp, layer)
	if hs.defeated:
		objective = "The hive is quiet. Free the captives, find its curiosities, beat par in the tunnel runs."
	elif hs.state == "fight":
		objective = "Defeat the Hive Queen: guards first, then the jewel in her chest. Side-step her lunges."
	elif underground and lock != null and not lock.open:
		objective = "Signal lock to layer %d: needs %s, or %d relay beacons beside it." % [lock.layer, GatesScript.need_text(gates.need_of(lock.layer)), Layout.BEACONS_TO_OPEN]
	elif done < total:
		if underground and nearest:
			objective = "Destroy the hive nodes (%d/%d) - nearest in the %s, %d m" % [done, total, nearest.name, int(nearest.distance)]
		else:
			objective = "Find a way into the hive (the Sinkhole east of spawn, the West Rift, the Glowing Cave Mouth) and destroy its nodes (%d/%d)" % [done, total]
	else:
		objective = "Descend through the alien city to the Queen's throne and defeat her."
	var entrances = []
	for m in shaft_markers:
		entrances.append({"name": m.name, "position": Vector3(m.x, m.top, m.z)})
	return {
		"objective": objective,
		"nodes_destroyed": done,
		"nodes_total": total,
		"nearest_node": nearest,
		"heart": hs,
		"underground": underground,
		"chamber": Layout.CHAMBERS[_was_in_chamber].name if _was_in_chamber != "" else "",
		"run": current_run.status() if current_run != null else null,
		"entrances": entrances,
		"perk": bool(drone.get_meta("hive_perk_applied", false)),
		"layer": layer,
		"layer_name": Layout.LAYERS[layer - 1].name if layer > 0 else "",
		"finds": {"found": finds.found_count(), "total": Layout.FINDS.size()},
		"rescued": {"freed": captives.rescued_count(), "total": Layout.CAPTIVES.size()},
	}


## The signal lock that leads below the drone's layer (nearest), or null.
func _next_lock(dp: Vector3, layer: int):
	if gates == null or layer <= 0 or layer >= Layout.LAYERS.size():
		return null
	return gates.nearest_lock(dp, layer + 1)


## HUD goals (features/ui/goals.gd): only underground. Dicts of
## {tier, key, head, title, detail, target, label}.
func goal_candidates() -> Array:
	var out = []
	if not _setup_done or drone == null:
		return out
	var dp = drone.global_position
	var layer = Layout.layer_of(dp)
	if layer <= 0:
		return out
	var head = "HIVE  ·  LAYER %d: %s" % [layer, Layout.LAYERS[layer - 1].name.to_upper()]
	var lock = _next_lock(dp, layer)
	if lock != null and not bool(drone.inventory.get("hive_heart_defeated", false)):
		var need = gates.need_of(lock.layer)
		var nm = Layout.LAYERS[lock.layer - 1].name
		if lock.open:
			out.append({"tier": 24, "key": "hive_down", "head": head, "title": "Descend to %s" % nm,
				"detail": "The signal lock to layer %d is open. Gold arrows on the tunnel floors point the way down." % lock.layer, "target": lock.position, "label": "Way down"})
		else:
			var score = gates.link_score()
			out.append({"tier": 24, "key": "hive_lock", "head": head, "title": "Signal lock to %s" % nm,
				"detail": "Link score %d/%d (VTX tier + antenna tier, at the shop) - or drop %d relay beacons beside the lock (%d there)." % [score, need, Layout.BEACONS_TO_OPEN, gates.beacons_near(lock.position)],
				"target": lock.position, "label": "Signal lock"})
	if layer >= 3:
		var cap = captives.nearest_captive(dp)
		if cap != null:
			out.append({"tier": 23, "key": "hive_captive", "head": head, "title": "Free %s (%d/%d freed)" % [cap.name, captives.rescued_count(), Layout.CAPTIVES.size()],
				"detail": "Shoot the glowing red lock on the cage.", "target": cap.position, "label": cap.name})
	var f = finds.nearest_unfound(dp)
	if f != null and dp.distance_to(f.node.global_position) < 45.0:
		out.append({"tier": 21, "key": "hive_find", "head": "CURIOSITY", "title": "Something odd nearby...",
			"detail": "Curiosities found: %d/%d" % [finds.found_count(), Layout.FINDS.size()], "target": f.node.global_position + Vector3(0, 1.0, 0), "label": "?"})
	return out
