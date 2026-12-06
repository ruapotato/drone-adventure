extends Node3D
## Sutherlin: a small Oregon town around Main Street. Residential streets on
## a loose grid off Main Street's north side (they are part of the road
## network: features/roads plans, meshes and collides them; see
## town_layout.gd), 26 houses from four kits (ranch, farmhouse, bungalow,
## cape) with garages, porches, fences, trees, cars and backyard toys, four
## of them enterable (an open garage, a doggy door, an open window, a
## farmhouse's open front door and upstairs window), Sutherlin Elementary
## with an enterable gym and a playground, a church whose bell tower you can
## fly up inside, a Little League park with a picnic shelter, and a fire
## station with an open bay. Streetlights, street signs and stop signs; a
## few townsfolk; a car or two on the streets (features/roads traffic).
##
## Instance features/town/town.tscn once as a child of the "world" node.
##
## Pipeline (no hitch): Main Street's site (the POI's own deterministic
## find_site) and every mesh, MultiMesh, collision shape and label are made
## off-tree on a WorkerThreadPool task; the main thread attaches one block
## per frame. Collision bodies are only in the tree near the drone. Each
## block re-snaps to the terrain collision once (features/indoor/ground.gd
## ray) when the drone first comes near; crystals, secrets and people spawn
## near the drone only. Vegetation is cleared lazily through the roads
## feature's budgeted clearing queue (roads.add_clear).
##
## Gameplay:
##   gaps       14 marked gaps (swing set, trampoline, garage, driveway hoop,
##              doggy door, church bell tower, gym hoop...): "GAP!" toast,
##              a reward the first time, a bonus for a new best speed
##   crystals   9 around town + 1 hidden in each enterable house
##   secrets    a golden whoop in each enterable house (+100, battery full)
##   hoop line  "Sutherlin Loop": first finish pays in full, repeats pay
##              only the improvement (features/hoops/hoop_rules.gd)
##   discovery  flying into town discovers the Main Street POI ("Sutherlin")
##              through features/poi (no duplicate discovery)
## Saved in drone.inventory["town"]: {"found": [crystal ids], "secrets":
## [house ids], "gaps": {gap id: best km/h}, "trial": {"time", "saved"},
## "entered": [house ids]}.
##
## Status (group "town"): get_status() -> Dictionary
##   "ready": bool               built and attached
##   "in_town": bool             the drone is inside the town limits
##   "houses": int, "enterable": int
##   "crystals_found": int, "crystals_total": int
##   "secrets_found": int, "secrets_total": int
##   "gaps_flown": int, "gaps_total": int
##   "trial": {} or {"time", "saved"}     best hoop-line run
##   "racing": bool              the hoop line is running
##   "nearest_hint": String      hint for the nearest unfound secret
## Other features: footprints() (TerrainQuery.building_footprints() format,
## used by features/terrain/terrain_query.gd), is_layout_ready(), in_town(xz).

const L = preload("res://features/town/town_layout.gd")
const XB = preload("res://features/town/xb.gd")
const House = preload("res://features/town/house_kit.gd")
const Civic = preload("res://features/town/civic.gd")
const Yard = preload("res://features/town/yard.gd")
const Paint = preload("res://features/town/town_paint.gd")
const TownGround = preload("res://features/town/town_ground.gd")
const Builder = preload("res://features/indoor/builder.gd")
const Ground = preload("res://features/indoor/ground.gd")
const SecretScript = preload("res://features/indoor/secret.gd")
const TrialScript = preload("res://features/town/town_trial.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const PersonScene = preload("res://features/people/person.tscn")
const PaintShader = preload("res://features/town/town_paint.gdshader")
const NightShader = preload("res://features/town/town_night.gdshader")
const PoolShader = preload("res://features/town/light_pool.gdshader")
const AnimalKit = preload("res://features/animals/animal_mesh.gd")

const SAVE_KEY := "town"
const TICK := 0.25
const NEAR_DETAIL := 300.0        # house meshes drawn inside this
const FAR_BEGIN := 260.0
const FAR_END := 1500.0
const BODY_IN := 130.0            # block collision attached (distance to the block's rectangle)
const BODY_OUT := 170.0
const SNAP_RANGE := 120.0
const SPAWN_RANGE := 110.0        # crystals, secrets
const PEOPLE_RANGE := 150.0
const GAP_RANGE := 60.0
const GAP_COOLDOWN := 1.2
const GAP_BEST_BONUS := 3
const SECRET_REWARD := 100
const CLEAR_SPHERE := 5.5
const FENCE_R := 52.0             # ballfield fence radius

@export var threaded := true

var world: Node = null
var drone: Node3D = null
var ui: Node = null
var ms := {}
var xform := Transform3D.IDENTITY     # town frame -> world
var state := "wait"
var blocks: Array = []                # {"id","node","bodies","rect","body_in","snapped","snap_tries","spawned","center"}
var gaps: Array = []                  # world: {"id","name","xf","inv","hw","hh","reward","block"}
var crystals: Array = []              # [id, town pos, value, scale, note, block]
var secrets: Array = []               # {"id","pos" (town),"hint","title","node","block","interior"}
var houses_info: Array = []           # {"id","title","interior" AABB town,"hint","entered"}
var people: Array = []                # {"pos" town, "preset", "seed", "scale", "yaw", "node", "block", "walk"}
var openings: Array = []              # [town centre, normal, hw, hh, name]
var dogs: Array = []
var trial = null
var materials := {}
var stats := {}

var _task := -1
var _job := {}
var _ms_mutex := Mutex.new()
var _ms_early := {}
var _attach: Array = []
var _tick := 0.0
var _last_pos = null
var _gap_cool := {}
var _near_gaps: Array = []
var _night_t := 0.0
var _clear_spheres: Array = []
var _clear_handed := false
var _clear_q: Array = []
var _clear_t := 0.0
var _discover_t := 0.0
var _players := {}
var _streams := {}
var _walker = null
var _people_q: Array = []
var _active_dog = null

# Stats for tests / the cost report.
var stat_frame_max_usec := 0
var stat_frame_total_usec := 0
var stat_frames := 0
var stat_attach_max_usec := 0
var stat_body_max_usec := 0
var stat_tick_max_usec := 0
var stat_person_max_usec := 0
var stat_paid := 0


func _ready() -> void:
	add_to_group("town")
	Builder.material("solid")
	Builder.material("glow")
	var night = ShaderMaterial.new()
	night.shader = NightShader
	var lamp = ShaderMaterial.new()
	lamp.shader = NightShader
	lamp.set_shader_parameter("is_lamp", true)
	var paint = ShaderMaterial.new()
	paint.shader = PaintShader
	var pool = ShaderMaterial.new()
	pool.shader = PoolShader
	materials = {"night": night, "lamp": lamp, "paint": paint, "pool": pool}
	# Shared unit meshes are made here (main thread) before any worker uses them.
	for k in ["picket", "chain", "privacy", "post_white", "post_steel", "post_wood", "mailbox", "streetlight",
			"streetlight_lens", "hydrant", "tree_shade", "tree_fir", "tree_small"]:
		Yard.unit_mesh(k)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	for bl in blocks:
		for b in bl.bodies:
			if is_instance_valid(b) and not b.is_inside_tree():
				b.free()
	for bl in _attach:
		if is_instance_valid(bl.node):
			bl.node.free()
		for b in bl.bodies:
			if is_instance_valid(b):
				b.free()
	_attach.clear()


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func is_layout_ready() -> bool:
	if ms.is_empty():
		_ms_mutex.lock()
		var e = _ms_early
		_ms_mutex.unlock()
		if not e.is_empty():
			ms = e
			xform = L.xform(ms)
	return not ms.is_empty()


func is_ready() -> bool:
	return state == "ready"


## TerrainQuery.building_footprints() entries for every town building.
func footprints() -> Array:
	if not is_layout_ready():
		return []
	if not has_meta("fp"):
		set_meta("fp", L.footprints(ms))
	return get_meta("fp")


## True if the world xz is inside the town limits.
func in_town(xz: Vector2) -> bool:
	if not is_layout_ready():
		return false
	return L.in_town_local(L.l2(ms, xz))


# =====================================================================================
# Main loop
# =====================================================================================

func _process(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	match state:
		"wait":
			_try_start()
		"build":
			if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
				WorkerThreadPool.wait_for_task_completion(_task)
				_task = -1
				_finish_build()
		"attach", "ready":
			_attach_some()
			_tick -= delta
			if _tick <= 0.0:
				_tick = TICK
				var tt = Time.get_ticks_usec()
				_tick_all()
				stat_tick_max_usec = maxi(stat_tick_max_usec, Time.get_ticks_usec() - tt)
			_clear_some(delta)
			if not _people_q.is_empty():
				var pq = _people_q.pop_front()
				_spawn_person(pq[0], pq[1])
			_update_night(delta)
			_update_dog(delta)
	if state == "ready" or state == "attach":
		var us = Time.get_ticks_usec() - t0
		stat_frame_max_usec = maxi(stat_frame_max_usec, us)
		stat_frame_total_usec += us
		stat_frames += 1


func _try_start() -> void:
	if world == null:
		world = _find_world()
		if world == null:
			return
	drone = world.get("drone")
	if drone == null or not (drone.get("inventory") is Dictionary):
		return
	TQ.warm()
	var site = {}
	var poi = world.get_node_or_null("poi")
	if poi != null and poi.has_method("state_of"):
		var s = poi.state_of("main_street")
		if not s.is_empty() and s.resolved:
			site = s.site.duplicate(true)
	_job = {"ms": site, "result": null}
	state = "build"
	if threaded:
		_task = WorkerThreadPool.add_task(_worker.bind(_job), false, "town build")
	else:
		_worker(_job)
		_finish_build()


# =====================================================================================
# Worker: everything off-tree
# =====================================================================================

func _worker(job: Dictionary) -> void:
	var t0 = Time.get_ticks_usec()
	var site: Dictionary = job.ms
	if site.is_empty():
		site = L.main_site()
	if site.is_empty():
		return
	_ms_mutex.lock()
	_ms_early = site
	_ms_mutex.unlock()
	var X = L.xform(site)
	var oy = float(site.origin.y)
	# Ground grid over the town's world rectangle.
	var r = Rect2(L.w2(site, -95.0, -15.0), Vector2.ZERO)
	for c in [[105.0, -15.0], [-95.0, 260.0], [105.0, 260.0]]:
		r = r.expand(L.w2(site, c[0], c[1]))
	var tg = TownGround.new()
	tg.build(r.grow(4.0))
	var gy = func(p: Vector3) -> float:
		var w = X * Vector3(p.x, 0, p.z)
		return tg.at(w.x, w.z) - oy
	var res = {"ms": site, "blocks": [], "gaps": [], "crystals": [], "secrets": [], "houses": [], "people": [], "openings": [],
		"dogs": [], "clear": [], "trial": {}, "stats": {}}
	var t1 = Time.get_ticks_usec()
	res.stats["ground_ms"] = (t1 - t0) / 1000.0
	# --- Houses, by block ---------------------------------------------------------------
	var by_block = {}
	for lot in L.LOTS:
		var h = L.house_plan(lot)
		var fl = _floor_for(h, gy)
		h["floor"] = fl.floor
		h["found"] = fl.found
		if not by_block.has(h.block):
			by_block[h.block] = []
		by_block[h.block].append([h, lot])
	for bl in L.BLOCKS:
		var id: String = bl[0]
		var blk = _new_block(id, bl, site)
		var items: Array = by_block.get(id, [])
		# Cluster houses by floor height (grime and siding laps are measured
		# from each mesh's origin, so one origin per +-0.3 m).
		items.sort_custom(func(a, b): return a[0].floor < b[0].floor)
		var groups = []
		for it in items:
			if groups.is_empty() or it[0].floor - groups[-1][0][0].floor > 0.6:
				groups.append([])
			groups[-1].append(it)
		for gi in groups.size():
			var grp = _new_group(blk, "%s_%d" % [id, gi], groups[gi][0][0].floor)
			for it in groups[gi]:
				_house(res, blk, grp, it[0], it[1], gy)
			_finish_group(blk, grp)
		_civic(res, blk, id, gy)
		_finish_block(res, blk)
		res.blocks.append(blk)
	# --- Streets: lights, signs, hydrants -------------------------------------------------
	var sb = _new_block("streets", ["streets", -84.0, 95.0, 0.0, 250.0], site)
	var sg = _new_group(sb, "streets", 0.0)
	var ctx = {"props": sb.props, "xb": XB.new(sg.b, Transform3D.IDENTITY), "ground": gy, "labels": sb.labels}
	Yard.streets(ctx)
	_finish_group(sb, sg)
	_finish_block(res, sb)
	res.blocks.append(sb)
	# --- People: porches, a dog walker ------------------------------------------------------
	_trial(res, gy)
	res.stats["build_ms"] = (Time.get_ticks_usec() - t1) / 1000.0
	res.stats["total_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	job.result = res


func _floor_for(h: Dictionary, gy: Callable) -> Dictionary:
	var hs = []
	var bs = Basis(Vector3.UP, h.a)
	for i in 4:
		for j in 4:
			var l = Vector3((i / 3.0 * 2.0 - 1.0) * h.w * 0.5, 0, (j / 3.0 * 2.0 - 1.0) * h.d * 0.5)
			hs.append(gy.call(Vector3(h.u, 0, -h.v) + bs * l))
	var g: Dictionary = h.garage
	for i in 3:
		for j in 3:
			var l = Vector3((i / 2.0 * 2.0 - 1.0) * g.w * 0.5, 0, (j / 2.0 * 2.0 - 1.0) * g.d * 0.5)
			hs.append(gy.call(Vector3(g.u, 0, -g.v) + bs * l))
	hs.sort()
	var lo = hs[0]
	var hi = hs[-1]
	var med = hs[hs.size() / 2]
	var fl = maxf(med + 0.3, hi - 0.2)
	if str(h.enter) != "":
		fl = hi + 0.12
	return {"floor": fl, "found": fl - lo + 0.6}


func _new_block(id: String, bl: Array, site: Dictionary) -> Dictionary:
	var node = Node3D.new()
	node.name = "block_" + id
	var far = Node3D.new()
	far.name = "far"
	node.add_child(far)
	var fb = Builder.new(far, null, hash(id) + 3)
	fb.jitter = 0.0
	House.kinds(fb)
	Civic.kinds(fb)
	return {"id": id, "node": node, "bodies": [], "rect": Rect2(bl[1], bl[3], bl[2] - bl[1], bl[4] - bl[3]),
		"props": Yard.new_props(), "labels": [], "paint": null, "far": fb, "groups": [], "gaps": [], "crystals": [],
		"people": [], "secrets": [], "probes": [], "lights": []}


func _new_group(blk: Dictionary, gid: String, floor_y: float) -> Dictionary:
	var root = Node3D.new()
	root.name = "grp_" + gid
	root.position = Vector3(0, floor_y, 0)
	var body = StaticBody3D.new()
	body.name = "body_" + gid
	body.position = root.position
	var b = Builder.new(root, body, hash(gid))
	b.visibility_end = NEAR_DETAIL
	House.kinds(b)
	Civic.kinds(b)
	Yard.kinds(b)
	var g = {"root": root, "body": body, "b": b, "y": floor_y, "out": {"gaps": [], "crystals": [], "people": [], "dogs": []}}
	blk.groups.append(g)
	return g


func _finish_group(blk: Dictionary, g: Dictionary) -> void:
	g.b.finish()
	for c in g.root.get_children():
		if c is MeshInstance3D:
			if c.name == "mesh_night":
				c.mesh.surface_set_material(0, materials.night)
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif c.name == "mesh_lamp":
				c.mesh.surface_set_material(0, materials.lamp)
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			c.visibility_range_end_margin = 40.0
	blk.node.add_child(g.root)
	if g.body.get_child_count() > 0:
		blk.bodies.append(g.body)
	else:
		g.body.free()
	# Group coordinates -> town frame.
	var up = Vector3(0, g.y, 0)
	for gp in g.out.gaps:
		gp.xf = Transform3D(gp.xf.basis, gp.xf.origin + up)
		blk.gaps.append(gp)
	for c in g.out.crystals:
		c[1] = (c[1] as Vector3) + up
		blk.crystals.append(c)
	for p in g.out.people:
		blk.people.append(p)


func _house(res: Dictionary, blk: Dictionary, grp: Dictionary, h: Dictionary, lot: Array, gy: Callable) -> void:
	var fl: float = h.floor
	var hx = Transform3D(Basis(Vector3.UP, h.a), Vector3(h.u, fl - grp.y, -h.v))
	var x = XB.new(grp.b, hx)
	var g: Dictionary = h.garage
	var gl = Basis(Vector3.UP, h.a).inverse() * (Vector3(g.u, 0, -g.v) - Vector3(h.u, 0, -h.v))
	var spec = House.build(x, h, h.found, gl)
	for gp in spec.gaps:
		grp.out.gaps.append(gp)
	for c in spec.crystals:
		grp.out.crystals.append(c)
	var up = Vector3(0, grp.y, 0)
	for o in spec.openings:
		res.openings.append([(o[0] as Vector3) + up, o[1], o[2], o[3], h.lot + " " + o[4]])
	if spec.secret != null:
		blk.secrets.append({"id": h.lot, "pos": (spec.secret as Vector3) + up, "hint": spec.secret_hint})
	if spec.interior != null:
		var aabb: AABB = spec.interior
		aabb.position += up
		res.houses.append({"id": h.lot, "title": "The %s house" % _family(h.lot), "interior": aabb, "hint": spec.secret_hint, "kit": h.kit})
		blk.probes.append(aabb)
	var porch_town = hx * (spec.porch as Vector3) + up
	if h.lot in ["a3", "c1", "d4", "g2", "s2"]:
		blk.people.append({"pos": porch_town, "preset": ["farmer", "townsfolk", "townsfolk", "townsfolk", "townsfolk"][["a3", "c1", "d4", "g2", "s2"].find(h.lot)],
			"seed": 50 + h.seed % 13, "yaw": h.a})
	# Yard.
	var gxf = Transform3D(Basis(Vector3.UP, h.a), Vector3(g.u, fl, -g.v))
	var ctx = {"paint": _paint(blk, gy), "props": blk.props, "ground": gy, "xb": XB.new(grp.b, Transform3D.IDENTITY), "group_y": grp.y,
		"out": grp.out, "porch_town": porch_town, "garage_xf": gxf}
	Yard.lot_yard(ctx, h, lot)
	for dpos in grp.out.dogs:
		res.dogs.append(dpos)
	grp.out.dogs.clear()
	# Far proxy: the body, a roof wedge, the garage.
	var fb = blk.far
	var fx = XB.new(fb, Transform3D(Basis(Vector3.UP, h.a), Vector3(h.u, fl, -h.v)))
	fx.collide_default = false
	var st = House.style(h)
	var eave = {"farm": 5.6, "ranch": 2.75, "bungalow": 2.9, "cape": 2.7}[h.kit]
	var rise = {"farm": 3.0, "ranch": 1.5, "bungalow": 2.1, "cape": 3.3}[h.kit]
	fx.cube(-h.w * 0.5, h.w * 0.5, -1.0, eave, -h.d * 0.5, h.d * 0.5, st.wall)
	if h.kit == "bungalow":
		fx.gable_z(-h.d * 0.5, h.d * 0.5, 0.0, h.w * 0.5, eave, eave + rise, 0.4, 0.5, 0.2, st.roof, false)
	else:
		fx.gable_x(-h.w * 0.5, h.w * 0.5, 0.0, h.d * 0.5, eave, eave + rise, 0.4, 0.5, 0.2, st.roof, false)
	fx.cube(gl.x - g.w * 0.5, gl.x + g.w * 0.5, -1.0, 2.5, gl.z - g.d * 0.5, gl.z + g.d * 0.5, st.wall if g.kind != "carport" else st.roof)
	# Vegetation: clear the house and garage and a small yard round them.
	_clear_rect(res, Vector3(h.u, fl, -h.v), Vector2(h.w * 0.5 + 3.0, h.d * 0.5 + 4.0), h.a)
	_clear_rect(res, Vector3(g.u, fl, -g.v), Vector2(g.w * 0.5 + 2.0, g.d * 0.5 + 2.0), h.a)


func _family(lot_id: String) -> String:
	var n: String = L.NAMES[absi(hash(lot_id)) % L.NAMES.size()]
	return n.capitalize()


func _paint(blk: Dictionary, gy: Callable):
	if blk.paint == null:
		blk.paint = Paint.new(gy)
	return blk.paint


func _clear_rect(res: Dictionary, c: Vector3, half: Vector2, a: float) -> void:
	var bs = Basis(Vector3.UP, a)
	var step = CLEAR_SPHERE * 1.38
	var nx = maxi(1, int(ceil(half.x * 2.0 / step)))
	var nz = maxi(1, int(ceil(half.y * 2.0 / step)))
	for i in nx:
		for j in nz:
			var l = Vector3(-half.x + (i + 0.5) * half.x * 2.0 / nx, 0, -half.y + (j + 0.5) * half.y * 2.0 / nz)
			var p = c + bs * l
			res.clear.append(Vector4(p.x, p.y, p.z, CLEAR_SPHERE))


func _civic_group(blk: Dictionary, gid: String, u: float, v: float, a: float, half: Vector2, gy: Callable, enter := false) -> Dictionary:
	var hs = []
	var bs = Basis(Vector3.UP, a)
	for i in 4:
		for j in 4:
			hs.append(gy.call(Vector3(u, 0, -v) + bs * Vector3((i / 3.0 * 2.0 - 1.0) * half.x, 0, (j / 3.0 * 2.0 - 1.0) * half.y)))
	hs.sort()
	var fl = maxf(hs[hs.size() / 2] + 0.2, hs[-1] - 0.15)
	if enter:
		fl = hs[-1] + 0.1
	var grp = _new_group(blk, gid, fl)
	grp.b.visibility_end = 800.0     # civic buildings are landmarks: drawn from further away
	grp["found"] = fl - hs[0] + 0.6
	grp["x"] = XB.new(grp.b, Transform3D(Basis(Vector3.UP, a), Vector3(u, 0, -v)))
	grp["town_xf"] = Transform3D(Basis(Vector3.UP, a), Vector3(u, fl, -v))
	return grp


func _take(res: Dictionary, blk: Dictionary, grp: Dictionary, spec: Dictionary) -> void:
	for gp in spec.gaps:
		grp.out.gaps.append(gp)
	for c in spec.crystals:
		if c[0] == "school_roof":
			continue
		grp.out.crystals.append(c)
	var up = Vector3(0, grp.y, 0)
	for o in spec.openings:
		res.openings.append([(o[0] as Vector3) + up, o[1], o[2], o[3], o[4]])
	for p in spec.people:
		var q = p.duplicate()
		q.pos = (p.pos as Vector3) + up
		blk.people.append(q)
	for pr in spec.probe:
		var aabb: AABB = pr
		aabb.position += up
		blk.probes.append(aabb)
	for li in spec.lights:
		blk.lights.append([(li[0] as Vector3) + up, li[1], li[2], li[3]])


func _civic(res: Dictionary, blk: Dictionary, id: String, gy: Callable) -> void:
	match id:
		"F":
			var g1 = _civic_group(blk, "school", L.SCHOOL.u, L.SCHOOL.v, 0.0, Vector2(19.0, 5.5), gy)
			_take(res, blk, g1, Civic.school(g1.x, g1.found))
			_finish_group(blk, g1)
			var g2 = _civic_group(blk, "gym", L.GYM.u, L.GYM.v, 0.0, Vector2(11.5, 15.0), gy, true)
			_take(res, blk, g2, Civic.gym(g2.x, g2.found))
			_finish_group(blk, g2)
			var g3 = _civic_group(blk, "playground", L.PLAYGROUND.u, L.PLAYGROUND.v, 0.0, Vector2(6.0, 12.0), gy)
			var pg = _paint(blk, gy)
			pg.offset_y = 0.0
			_take(res, blk, g3, Civic.playground(g3.x, _shifted_paint(pg, g3)))
			_finish_group(blk, g3)
			for p in [[24.5, 116.0], [61.5, 116.5], [23.0, 163.0], [37.0, 132.5]]:
				var q = Vector3(p[0], 0, -p[1])
				q.y = gy.call(q) - 0.1
				Yard.tree(blk.props, "tree_shade", q, _rng(p[0] * 31.0 + p[1]))
			_clear_rect(res, Vector3(L.SCHOOL.u, 0, -L.SCHOOL.v), Vector2(22.0, 8.5), 0.0)
			_clear_rect(res, Vector3(L.GYM.u, 0, -L.GYM.v), Vector2(14.0, 17.0), 0.0)
			_clear_rect(res, Vector3(L.PLAYGROUND.u, 0, -L.PLAYGROUND.v), Vector2(8.0, 14.0), 0.0)
		"E":
			var g = _civic_group(blk, "church", L.CHURCH.u, L.CHURCH.v, 0.0, Vector2(5.0, 11.0), gy, true)
			_take(res, blk, g, Civic.church(g.x, g.found))
			_finish_group(blk, g)
			var pt = _paint(blk, gy)
			pt.rect(Transform3D(Basis(), Vector3(L.CHURCH.u, 0, -(L.CHURCH.v - 15.6))), Vector2(1.2, 1.9), Color("#a6a39b"), 0.05)
			for p in [[-5.5, 116.5], [8.5, 117.0], [8.0, 138.0]]:
				var q = Vector3(p[0], 0, -p[1])
				q.y = gy.call(q) - 0.1
				Yard.tree(blk.props, "tree_fir" if p[1] > 130.0 else "tree_shade", q, _rng(p[0] * 17.0 + p[1]))
			_clear_rect(res, Vector3(L.CHURCH.u, 0, -(L.CHURCH.v - 2.0)), Vector2(8.0, 15.0), 0.0)
		"H":
			var home = L.PARK.home
			var a = PI * 0.75
			var hp = Vector3(home[0], 0, -home[1])
			var g = _new_group(blk, "park", gy.call(hp))
			g.b.visibility_end = 600.0
			var pxf = Transform3D(Basis(Vector3.UP, a), Vector3(hp.x, 0, hp.z))
			g["x"] = XB.new(g.b, pxf)
			var pg = _paint(blk, gy)
			var park_y = g.y
			var ground = func(p: Vector3) -> float: return gy.call(pxf * Vector3(p.x, 0, p.z)) - park_y
			var shifted = _shifted_paint(pg, g)
			_take(res, blk, g, Civic.ballpark(g.x, shifted, FENCE_R, ground))
			_finish_group(blk, g)
			var g2 = _civic_group(blk, "shelter", L.SHELTER.u, L.SHELTER.v, 0.0, Vector2(4.6, 3.6), gy)
			_take(res, blk, g2, Civic.shelter(g2.x))
			_finish_group(blk, g2)
			# Parking at the end of Calapooya, shade trees round the park.
			pg.rect(Transform3D(Basis(), Vector3(L.CALAPOOYA_U + 9.0, 0, -238.0)), Vector2(5.5, 8.0), Color("#3b3c3e"), 0.05)
			for k in 4:
				pg.line(Transform3D.IDENTITY, Vector3(L.CALAPOOYA_U + 4.0, 0, -(232.0 + k * 3.0)), Vector3(L.CALAPOOYA_U + 9.0, 0, -(232.0 + k * 3.0)), 0.1, Color("#e9e6dc"), 0.06)
			var trng = _rng(77.0)
			for p in [[86.0, 176.0], [90.0, 196.0], [62.0, 244.0], [30.0, 244.0], [74.0, 236.0], [56.0, 247.0], [88.0, 216.0]]:
				var q = Vector3(p[0], 0, -p[1])
				q.y = gy.call(q) - 0.1
				Yard.tree(blk.props, "tree_shade" if trng.randf() < 0.65 else "tree_fir", q, trng)
			for k in 3:
				var bp = Vector3(L.SHELTER.u - 8.0 + k * 2.5, 0, -(L.SHELTER.v - 5.5))
				bp.y = gy.call(bp)
				blk.props.col.append([Transform3D(Basis(), bp + Vector3(0, 0.45, 0)), Vector3(1.6, 0.9, 0.5)])
			_clear_rect(res, Vector3(home[0] + 20.0, 0, -(home[1] + 20.0)), Vector2(24.0, 24.0), PI * 0.25)
			_clear_rect(res, Vector3(L.SHELTER.u, 0, -L.SHELTER.v), Vector2(6.5, 5.5), 0.0)
		"S2":
			var g = _civic_group(blk, "fire", L.FIRE.u, L.FIRE.v, PI, Vector2(6.0, 5.0), gy, true)
			_take(res, blk, g, Civic.fire_station(g.x, g.found))
			_finish_group(blk, g)
			var pf = _paint(blk, gy)
			pf.rect(Transform3D(Basis(), Vector3(L.FIRE.u, 0, -(L.FIRE.v + 6.4))), Vector2(3.6, 1.6), Color("#a6a39b"), 0.05)
			_clear_rect(res, Vector3(L.FIRE.u, 0, -L.FIRE.v), Vector2(8.0, 7.0), 0.0)


## Paint shapes given in a group's frame: the paint helper works in the
## town frame, the civic builders pass xb.base (group frame) transforms.
func _shifted_paint(pg, g: Dictionary):
	return PaintProxy.new(pg, Vector3(0, g.y, 0))


class PaintProxy:
	var p
	var up: Vector3

	func _init(paint, offset: Vector3) -> void:
		p = paint
		up = offset

	func _x(xf: Transform3D) -> Transform3D:
		return Transform3D(xf.basis, xf.origin + up)

	func rect(xf: Transform3D, half: Vector2, col: Color, lift := 0.05) -> void:
		p.rect(_x(xf), half, col, lift)

	func disc(xf: Transform3D, center: Vector3, r: float, col: Color, lift := 0.05, segs := 14) -> void:
		p.disc(_x(xf), center, r, col, lift, segs)

	func sector(xf: Transform3D, center: Vector3, a_mid: float, half_angle: float, r: float, col: Color, lift := 0.05, segs := 16) -> void:
		p.sector(_x(xf), center, a_mid, half_angle, r, col, lift, segs)

	func diamond(xf: Transform3D, s: float, col: Color, lift := 0.06) -> void:
		p.diamond(_x(xf), s, col, lift)

	func line(xf: Transform3D, a: Vector3, b: Vector3, width: float, col: Color, lift := 0.07) -> void:
		p.line(_x(xf), a, b, width, col, lift)

	func box_outline(xf: Transform3D, center: Vector3, half: Vector2, width: float, col: Color, lift := 0.07) -> void:
		p.box_outline(_x(xf), center, half, width, col, lift)


func _rng(s: float) -> RandomNumberGenerator:
	var r = RandomNumberGenerator.new()
	r.seed = int(absf(s) * 1000.0) + 7
	return r


func _finish_block(res: Dictionary, blk: Dictionary) -> void:
	var node: Node3D = blk.node
	# Far proxy.
	blk.far.finish()
	var far: Node3D = node.get_node("far")
	for c in far.get_children():
		if c is GeometryInstance3D:
			c.visibility_range_begin = FAR_BEGIN
			c.visibility_range_begin_margin = 30.0
			c.visibility_range_end = FAR_END
			c.visibility_range_end_margin = 60.0
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Painted ground.
	if blk.paint != null and not blk.paint.is_empty():
		var mi = MeshInstance3D.new()
		mi.name = "paint"
		mi.mesh = blk.paint.to_mesh(materials.paint)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 260.0
		mi.visibility_range_end_margin = 30.0
		node.add_child(mi)
	# MultiMesh props.
	var props: Dictionary = blk.props
	var ranges = {"tree_shade": 700.0, "tree_fir": 700.0, "tree_small": 400.0, "picket": 170.0, "chain": 120.0, "privacy": 220.0,
		"post_white": 140.0, "post_steel": 110.0, "post_wood": 160.0, "mailbox": 120.0, "streetlight": 450.0, "hydrant": 100.0}
	var shadows = ["tree_shade", "tree_fir", "tree_small", "privacy", "streetlight"]
	for k in ranges:
		var xfs: Array = props[k]
		if xfs.is_empty():
			continue
		var mm = _multimesh(k, Yard.unit_mesh(k), xfs, ranges[k], k in shadows)
		node.add_child(mm)
		if k == "streetlight":
			var lens = _multimesh("streetlight_lens", Yard.unit_mesh("streetlight_lens"), xfs, ranges[k], false)
			lens.material_override = materials.lamp
			node.add_child(lens)
			var pools = []
			for t in xfs:
				var tt: Transform3D = t
				var head = tt * Vector3(0, 0.08, 2.0)
				pools.append(Transform3D(Basis().scaled(Vector3(11.0, 1.0, 11.0)), head))
			var quad = PlaneMesh.new()
			quad.size = Vector2(1, 1)
			var pm = _multimesh("light_pools", quad, pools, 220.0, false)
			pm.material_override = materials.pool
			node.add_child(pm)
	# Labels (mailbox names, street names, stop signs).
	for lb in blk.labels + props.labels:
		var l = Label3D.new()
		l.text = lb.text
		l.font_size = 40
		l.pixel_size = float(lb.get("pixel", 0.0028))
		l.outline_size = 0
		l.modulate = Color(0.97, 0.97, 0.95)
		l.double_sided = false
		l.visibility_range_end = float(lb.get("range", 16.0))
		var rot = float(lb.rot)
		var pos: Vector3 = lb.pos
		if lb.has("side"):
			pos += Basis(Vector3.UP, rot) * Vector3(0, 0, float(lb.side) + 0.012)
		l.transform = Transform3D(Basis(Vector3.UP, rot), pos)
		node.add_child(l)
	# Props collision (fences, trees, mailboxes, streetlights, posts).
	if not props.col.is_empty() or not props.spheres.is_empty():
		var body = StaticBody3D.new()
		body.name = "props_body"
		for cb in props.col:
			var cs = CollisionShape3D.new()
			var sh = BoxShape3D.new()
			sh.size = cb[1]
			cs.shape = sh
			cs.transform = cb[0]
			body.add_child(cs)
		for sp in props.spheres:
			var cs = CollisionShape3D.new()
			var sh = SphereShape3D.new()
			sh.radius = float(sp[1]) * 0.8
			cs.shape = sh
			cs.position = sp[0]
			body.add_child(cs)
		blk.bodies.append(body)
	# Interior probes (warm ambient indoors instead of the blue sky).
	for aabb in blk.probes:
		var probe = ReflectionProbe.new()
		probe.size = aabb.size + Vector3(0.2, 0.4, 0.2)
		probe.position = aabb.get_center()
		probe.interior = true
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.ambient_mode = ReflectionProbe.AMBIENT_COLOR
		probe.ambient_color = Color(1.0, 0.9, 0.78)
		probe.ambient_color_energy = 0.6
		probe.blend_distance = 0.2
		probe.intensity = 0.5
		probe.max_distance = aabb.size.length()
		node.add_child(probe)
	for li in blk.lights:
		var l = OmniLight3D.new()
		l.position = li[0]
		l.light_color = li[1]
		l.omni_range = li[2]
		l.light_energy = li[3]
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 50.0
		l.distance_fade_length = 15.0
		node.add_child(l)
	# Gameplay items (town frame) for the manager.
	for gp in blk.gaps:
		gp["block"] = blk.id
		res.gaps.append(gp)
	for c in blk.crystals:
		res.crystals.append(c + [blk.id])
	for s in blk.secrets:
		s["block"] = blk.id
		res.secrets.append(s)
	for p in blk.people:
		p["block"] = blk.id
		res.people.append(p)
	var r: Rect2 = blk.rect
	blk["center_local"] = Vector3(r.get_center().x, 0, -r.get_center().y)
	# Drop the builder references (not needed on the main thread).
	blk.erase("far")
	blk.erase("paint")
	blk.erase("groups")
	blk.erase("props")


static func _multimesh(name: String, mesh: Mesh, xfs: Array, range_end: float, shadow: bool) -> MultiMeshInstance3D:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
	var mi = MultiMeshInstance3D.new()
	mi.name = name
	mi.multimesh = mm
	mi.visibility_range_end = range_end
	mi.visibility_range_end_margin = 30.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The hoop line through town (town frame: u, v, height above the street).
const RINGS := [
	[15.75, 12.0, 2.2], [15.75, 62.0, 3.0], [15.75, 100.0, 3.2], [6.0, 112.0, 5.0], [-31.0, 108.0, 3.0],
	[-31.0, 150.0, 3.0], [-24.0, 168.0, 3.5], [8.0, 168.0, 3.0], [15.75, 180.0, 3.5], [37.4, 187.4, 3.0],
]


func _trial(res: Dictionary, gy: Callable) -> void:
	var gates = []
	var path = 0.0
	var prev = null
	for rg in RINGS:
		var p = Vector3(rg[0], 0, -rg[1])
		p.y = gy.call(p) + rg[2]
		gates.append([p, 1.6])
		if prev != null:
			path += p.distance_to(prev)
		prev = p
	res.trial = {"name": "Sutherlin Loop", "difficulty": 2, "par": snappedf(path / 4.6 + 4.0, 0.5), "gates": gates, "rule_d": 0.3}
	# A dog walker on Oak Ave's north sidewalk.
	var a = Vector3(-70.0, 0, -(108.0 + 4.35))
	var b = Vector3(6.0, 0, -(108.0 + 4.35))
	a.y = gy.call(a)
	b.y = gy.call(b)
	res.people.append({"pos": a, "preset": "townsfolk", "seed": 61, "walk": [a, b], "block": "streets"})


# =====================================================================================
# Main thread: attach and run
# =====================================================================================

func _finish_build() -> void:
	var r = _job.get("result")
	if r == null:
		push_warning("town: build failed (no Main Street site)")
		state = "failed"
		return
	ms = r.ms
	xform = L.xform(ms)
	if has_meta("fp"):
		remove_meta("fp")
	global_transform = xform
	stats = r.stats
	_attach = r.blocks
	blocks = []
	for g in r.gaps:
		g["inv"] = g.xf.affine_inverse()
		gaps.append(g)
	crystals = r.crystals
	secrets = r.secrets
	houses_info = r.houses
	people = r.people
	openings = r.openings
	dogs = r.dogs
	_clear_spheres = r.clear
	# The hoop line (town frame = this node's frame).
	trial = TrialScript.new()
	trial.setup(self, "town", r.trial)
	add_child(trial)
	state = "attach"
	print("[town] built %d blocks, %d gaps, %d crystals, %d secrets in %.0f ms (worker)" % [r.blocks.size(), gaps.size(),
		crystals.size(), secrets.size(), float(r.stats.get("total_ms", 0.0))])


func _attach_some() -> void:
	if _attach.is_empty():
		if state == "attach":
			state = "ready"
		return
	var t0 = Time.get_ticks_usec()
	var bl = _attach.pop_front()
	add_child(bl.node)
	bl["body_in"] = false
	bl["snapped"] = false
	bl["snap_tries"] = 0
	bl["spawned"] = false
	bl["people_spawned"] = false
	bl["dy"] = 0.0
	blocks.append(bl)
	stat_attach_max_usec = maxi(stat_attach_max_usec, Time.get_ticks_usec() - t0)


func _town_pos(p: Vector3) -> Vector3:
	return xform * p


func _block(id: String) -> Dictionary:
	for bl in blocks:
		if bl.id == id:
			return bl
	return {}


func _tick_all() -> void:
	if not is_instance_valid(drone):
		return
	var dp: Vector3 = drone.global_position
	var lp = xform.affine_inverse() * dp
	var luv = Vector2(lp.x, -lp.z)
	# Far from town: nothing to do but the one-off vegetation hand-over.
	var far = Vector2(clampf(luv.x, -84.0, 95.0), clampf(luv.y, 0.0, 250.0)).distance_to(luv) > 420.0
	if far and _clear_handed and not _any_body_in():
		_near_gaps.clear()
		return
	var attached_body = false
	for bl in blocks:
		var r: Rect2 = bl.rect
		var cx = clampf(luv.x, r.position.x, r.end.x)
		var cy = clampf(luv.y, r.position.y, r.end.y)
		var d = Vector2(cx, cy).distance_to(luv)
		bl["dist"] = d
		# Collision near the drone only (one block attach per tick).
		if not bl.body_in and d < BODY_IN and not attached_body:
			var tb = Time.get_ticks_usec()
			for b in bl.bodies:
				add_child(b)
				b.position.y += bl.dy
			bl.body_in = true
			attached_body = true
			stat_body_max_usec = maxi(stat_body_max_usec, Time.get_ticks_usec() - tb)
		elif bl.body_in and d > BODY_OUT:
			for b in bl.bodies:
				b.position.y -= bl.dy
				remove_child(b)
			bl.body_in = false
		if not bl.snapped and d < SNAP_RANGE:
			_try_snap(bl)
		if (bl.snapped or bl.snap_tries > 6) and not bl.spawned and d < SPAWN_RANGE:
			_spawn_items(bl)
		if (bl.snapped or bl.snap_tries > 6) and not bl.people_spawned and d < PEOPLE_RANGE:
			_spawn_people(bl)
	_people_near = not far
	# Gaps near the drone.
	_near_gaps.clear()
	for g in gaps:
		if (g.xf.origin as Vector3).distance_to(lp) < GAP_RANGE:
			_near_gaps.append(g)
	# The hoop line.
	if trial != null and is_instance_valid(trial):
		trial.tick(dp)
	# Entering an enterable house.
	for hi in houses_info:
		var inside = (hi.interior as AABB).grow(-0.1).has_point(lp - Vector3(0, _block_dy_for_house(hi), 0))
		if inside and not hi.get("inside", false):
			_on_enter_house(hi)
		hi["inside"] = inside
	# Discovery (through features/poi's Main Street).
	_discover_t -= TICK
	if _discover_t <= 0.0:
		_discover_t = 1.0
		_check_discovery(luv, lp)
	# Vegetation: hand our spheres to the roads' clearing queue once it exists.
	if not _clear_handed:
		var roads = world.get_node_or_null("roads")
		if roads != null and roads.has_method("add_clear") and roads.has_method("is_ready") and roads.is_ready():
			var wsp = []
			for s in _clear_spheres:
				var w = xform * Vector3(s.x, s.y, s.z)
				wsp.append(Vector4(w.x, w.y + 0.5, w.z, s.w))
			roads.add_clear(wsp)
			_clear_handed = true
			_clear_q.clear()
		elif roads == null:
			_clear_fallback(dp)


func _any_body_in() -> bool:
	for bl in blocks:
		if bl.body_in:
			return true
	return false


func _block_dy_for_house(hi: Dictionary) -> float:
	var lot: String = hi.id
	for l in L.LOTS:
		if l[0] == lot:
			var bl = _block(l[1])
			return float(bl.get("dy", 0.0))
	return 0.0


## Once near: compare the terrain collision under the block's houses with
## the ground the block was built on, and move the block by the median
## difference (small, usually zero: both come from the same surface).
func _try_snap(bl: Dictionary) -> void:
	bl.snap_tries += 1
	var space = get_world_3d().direct_space_state
	var diffs = []
	var r: Rect2 = bl.rect
	for k in 9:
		var u = lerpf(r.position.x + 2.0, r.end.x - 2.0, (k % 3) / 2.0)
		var v = lerpf(r.position.y + 2.0, r.end.y - 2.0, (k / 3) / 2.0)
		var lp = Vector3(u, 0, -v)
		var w = xform * lp
		var expect = TQ.surface_height(w.x, w.z)
		if is_nan(expect):
			continue
		var y = Ground.ray_terrain(space, w.x, w.z, expect + 25.0, expect - 25.0)
		if not is_nan(y):
			diffs.append(y - expect)
	if diffs.size() < 4:
		return
	bl.snapped = true
	diffs.sort()
	var dy = diffs[diffs.size() / 2]
	stats["snap_" + bl.id] = snappedf(dy, 0.01)
	if absf(dy) < 0.1 or absf(dy) > 1.5:
		return
	bl.dy = dy
	bl.node.position.y += dy
	if bl.body_in:
		for b in bl.bodies:
			b.position.y += dy
	for g in gaps:
		if g.block == bl.id:
			g.xf = Transform3D(g.xf.basis, g.xf.origin + Vector3(0, dy, 0))
			g.inv = g.xf.affine_inverse()


# --- Crystals and secrets ----------------------------------------------------------------

func _inv() -> Dictionary:
	var inv: Dictionary = drone.inventory
	var t = inv.get(SAVE_KEY)
	if not (t is Dictionary):
		t = {}
		inv[SAVE_KEY] = t
	for k in ["found", "secrets", "entered"]:
		if not (t.get(k) is Array):
			t[k] = []
	if not (t.get("gaps") is Dictionary):
		t["gaps"] = {}
	if not (t.get("trial") is Dictionary):
		t["trial"] = {}
	return t


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


func _pay(n: int) -> void:
	if n <= 0:
		return
	stat_paid += n
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + n


func _spawn_items(bl: Dictionary) -> void:
	bl.spawned = true
	var dy = Vector3(0, bl.dy, 0)
	var found: Array = _inv().found
	if world.has_method("add_crystal_to_world"):
		for c in crystals:
			if c[5] != bl.id or str(c[0]) in found:
				continue
			world.add_crystal_to_world(int(c[2]), xform * ((c[1] as Vector3) + dy))
			var crystal = world.get_child(world.get_child_count() - 1)
			if crystal is Area3D and "value" in crystal:
				crystal.scale = Vector3.ONE * float(c[3])
				var shatter = crystal.get_node_or_null("shatter_sound")
				if shatter:
					shatter.stop()
				crystal.body_entered.connect(_on_crystal_body.bind(str(c[0]), crystal, str(c[4])))
	var got: Array = _inv().secrets
	for s in secrets:
		if s.block != bl.id or s.id in got:
			continue
		var a = Area3D.new()
		a.set_script(SecretScript)
		a.name = "secret_" + s.id
		bl.node.add_child(a)
		a.position = s.pos
		a.setup("town/" + s.id, drone)
		a.set_spinning(true)
		a.found.connect(_on_secret.bind(s, a))
		s["node"] = a


func _on_crystal_body(body, cid: String, crystal: Node, note: String) -> void:
	if body != drone:
		return
	var found: Array = _inv().found
	if cid in found:
		return
	found.append(cid)
	_save()
	var left = crystals.size() - found.size()
	toast(("%s\n" % note if note != "" else "") + ("Sutherlin: %d crystal%s left in town." % [left, "" if left == 1 else "s"] if left > 0 else "Sutherlin: every crystal in town found!"), 3.5)
	get_tree().create_timer(1.0).timeout.connect(func():
		if is_instance_valid(crystal):
			crystal.queue_free())


func _on_secret(_sid: String, s: Dictionary, node: Node) -> void:
	var got: Array = _inv().secrets
	if s.id in got:
		return
	got.append(s.id)
	_pay(SECRET_REWARD)
	if drone.has_method("add_power"):
		drone.add_power(100)
	_save()
	sound("pickup")
	toast("SECRET: a golden whoop in the %s house! +%d crystals, battery full. (%d/%d town secrets)" % [
		_family(s.id), SECRET_REWARD, got.size(), secrets.size()], 4.0)
	if is_instance_valid(node):
		node.queue_free()


func _on_enter_house(hi: Dictionary) -> void:
	var t = _inv()
	var first = not (hi.id in t.entered)
	if first:
		t.entered.append(hi.id)
		_save()
	var secret_left = not (hi.id in t.secrets)
	var text = "%s." % hi.title
	if secret_left:
		text += " " + str(hi.hint)
	elif first:
		text += " Mind the furniture."
	else:
		return
	toast(text, 3.5)


# --- People -----------------------------------------------------------------------------

## People are made one per frame (a Person's first build of an outfit costs
## up to ~17 ms), so a block full of townsfolk never hitches.
func _spawn_people(bl: Dictionary) -> void:
	bl.people_spawned = true
	var dy = Vector3(0, bl.dy, 0)
	for p in people:
		if p.block == bl.id and p.get("node") == null:
			_people_q.append([p, dy])
	# A sleeping dog by each doghouse in this block (cheap static meshes).
	for dpos in dogs:
		var lp = dpos as Vector3
		var uv = Vector2(lp.x, -lp.z)
		if bl.rect.grow(1.0).has_point(uv):
			var d = _dog_mesh()
			add_child(d)
			d.position = lp + dy
			d.rotation.y = randf() * TAU


func _spawn_person(p: Dictionary, dy: Vector3) -> void:
	if p.get("node") != null:
		return
	var t0 = Time.get_ticks_usec()
	var n = PersonScene.instantiate()
	n.preset = str(p.preset)
	n.seed = int(p.seed)
	n.anim_range = 55.0
	n.visible_range = 200.0
	add_child(n)
	n.position = (p.pos as Vector3) + dy
	n.rotation.y = float(p.get("yaw", 0.0))
	if p.has("scale"):
		n.scale = Vector3.ONE * float(p.scale)
	p["node"] = n
	if p.has("walk"):
		_walker = {"node": n, "a": (p.walk[0] as Vector3) + dy, "b": (p.walk[1] as Vector3) + dy, "to_b": true}
		n.arrived.connect(_on_walker_arrived)
		n.walk_speed = 1.1
		n.walk_to(xform * _walker.b)
		_make_dog(n)
	stat_person_max_usec = maxi(stat_person_max_usec, Time.get_ticks_usec() - t0)


func _on_walker_arrived() -> void:
	if _walker == null or not is_instance_valid(_walker.node):
		return
	_walker.to_b = not _walker.to_b
	var target: Vector3 = _walker.b if _walker.to_b else _walker.a
	var n = _walker.node
	get_tree().create_timer(2.5).timeout.connect(func():
		if is_instance_valid(n):
			n.walk_to(xform * target))


func _dog_mesh() -> MeshInstance3D:
	var col = Color("#b07a3a")
	var parts = [
		[AnimalKit.box(Vector3(0.22, 0.2, 0.5)), AnimalKit.xf(Vector3(0, 0.3, 0)), col],
		[AnimalKit.box(Vector3(0.17, 0.17, 0.2)), AnimalKit.xf(Vector3(0, 0.45, 0.32)), col],
		[AnimalKit.box(Vector3(0.09, 0.08, 0.1)), AnimalKit.xf(Vector3(0, 0.42, 0.45)), Color("#3a2a1a")],
		[AnimalKit.box(Vector3(0.05, 0.08, 0.04)), AnimalKit.xf(Vector3(0.06, 0.56, 0.3)), col],
		[AnimalKit.box(Vector3(0.05, 0.08, 0.04)), AnimalKit.xf(Vector3(-0.06, 0.56, 0.3)), col],
		[AnimalKit.box(Vector3(0.04, 0.04, 0.22)), AnimalKit.xf(Vector3(0, 0.38, -0.32), Vector3(-35, 0, 0)), col],
	]
	for lx in [-0.07, 0.07]:
		for lz in [-0.18, 0.18]:
			parts.append([AnimalKit.box(Vector3(0.06, 0.22, 0.06)), AnimalKit.xf(Vector3(lx, 0.11, lz)), col])
	var mi = AnimalKit.instance("town_dog", func(): return parts)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 70.0
	return mi


var _people_near := false


func _any_people_near() -> bool:
	return _people_near


func _make_dog(owner_person: Node3D) -> void:
	var d = _dog_mesh()
	add_child(d)
	d.position = owner_person.position
	_active_dog = {"node": d, "owner": owner_person, "t": 0.0, "last": owner_person.position}


func _update_dog(delta: float) -> void:
	if _active_dog == null or _near_gaps.is_empty() and not _any_people_near():
		return
	var d: Node3D = _active_dog.node
	var o: Node3D = _active_dog.owner
	if not is_instance_valid(d) or not is_instance_valid(o):
		return
	if not is_instance_valid(drone) or d.global_position.distance_to(drone.global_position) > 90.0:
		return
	# Trot a metre ahead and to the side of the walker, bobbing.
	var mv = o.position - _active_dog.last
	_active_dog.last = o.position
	var fwd = o.transform.basis.z.normalized()
	var side = fwd.cross(Vector3.UP).normalized()
	_active_dog.t += delta * (8.0 if mv.length() > 0.001 else 1.5)
	var target = o.position + fwd * 0.9 + side * 0.55
	d.position = d.position.lerp(target, clampf(delta * 4.0, 0.0, 1.0))
	d.position.y = o.position.y + absf(sin(_active_dog.t)) * 0.04
	d.rotation.y = lerp_angle(d.rotation.y, o.rotation.y, clampf(delta * 5.0, 0.0, 1.0))


# --- Gaps -----------------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if state != "ready" or not is_instance_valid(drone):
		_last_pos = null
		return
	var p = xform.affine_inverse() * drone.global_position
	if _last_pos != null and p.distance_to(_last_pos) < 4.0:
		var now = Time.get_ticks_msec() / 1000.0
		for g in _near_gaps:
			var a: Vector3 = g.inv * _last_pos
			var c: Vector3 = g.inv * p
			if (a.z < 0.0) == (c.z < 0.0):
				continue
			var t = a.z / (a.z - c.z)
			var q = a.lerp(c, t)
			if absf(q.x) > g.hw or absf(q.y) > g.hh:
				continue
			if now - float(_gap_cool.get(g.id, -100.0)) < GAP_COOLDOWN:
				continue
			_gap_cool[g.id] = now
			_on_gap(g, drone.linear_velocity.length() * 3.6)
	_last_pos = p


func _on_gap(g: Dictionary, kmh: float) -> void:
	if drone.get("dead"):
		return
	var t = _inv()
	var best = t.gaps.get(g.id)
	var text = "GAP!  %s   %d km/h" % [g.name, roundi(kmh)]
	var pay = 0
	if best == null:
		pay = int(g.reward)
		text += "\nFirst time: +%d crystals" % pay
	elif kmh > float(best) + 0.5:
		pay = GAP_BEST_BONUS
		text += "\nNew best (was %d km/h): +%d" % [roundi(float(best)), pay]
	else:
		text += "   (best %d)" % roundi(float(best))
	if best == null or kmh > float(best):
		t.gaps[g.id] = snappedf(kmh, 0.1)
	_pay(pay)
	if pay > 0:
		_save()
	sound("gap")
	toast(text, 2.6)
	stats["gaps_hit"] = int(stats.get("gaps_hit", 0)) + 1


# --- Discovery ------------------------------------------------------------------------------

func _check_discovery(luv: Vector2, lp: Vector3) -> void:
	if not L.in_town_local(luv, -6.0):
		return
	if lp.y > 45.0:
		return
	var poi = world.get_node_or_null("poi")
	if poi != null and poi.has_method("state_of") and poi.has_method("discover"):
		var s = poi.state_of("main_street")
		if not s.is_empty() and s.resolved and not poi.is_discovered("main_street"):
			poi.discover(s)
		return
	var t = _inv()
	if not t.get("discovered", false):
		t["discovered"] = true
		_save()
		banner("Discovered: Sutherlin", "Main Street and the little town behind it")


# --- Night ----------------------------------------------------------------------------------

func _update_night(delta: float) -> void:
	_night_t -= delta
	if _night_t > 0.0:
		return
	_night_t = 1.0
	var day = float(world.get("daylight")) if world != null and world.get("daylight") != null else 1.0
	var n = clampf(1.0 - day, 0.0, 1.0)
	n = smoothstep(0.15, 0.85, n)
	for k in ["night", "lamp", "pool"]:
		materials[k].set_shader_parameter("night", n)


# --- Vegetation fallback (no roads feature): a few spheres per tick ------------------------

func _clear_fallback(dp: Vector3) -> void:
	_clear_t -= TICK
	if _clear_t > 0.0 or not _clear_q.is_empty():
		return
	_clear_t = 30.0
	for s in _clear_spheres:
		var w = xform * Vector3(s.x, s.y, s.z)
		if Vector2(w.x - dp.x, w.z - dp.z).length() < 150.0:
			_clear_q.append(Vector4(w.x, w.y + 0.5, w.z, s.w))


func _clear_some(_delta: float) -> void:
	if _clear_q.is_empty():
		return
	var inst = world.get_node_or_null("VoxelLodTerrain/VoxelInstancer")
	if inst == null or not inst.has_method("remove_instances_in_sphere"):
		_clear_q.clear()
		return
	var s: Vector4 = _clear_q.pop_back()
	inst.remove_instances_in_sphere(Vector3(s.x, s.y, s.z), s.w)


# --- Trial manager interface (features/poi/poi_trial.gd) -----------------------------------

func trial_record() -> Dictionary:
	if drone == null:
		return {}
	var t = _inv().trial
	return t if t.has("time") else {}


func trial_best(_id: String):
	var r = trial_record()
	return float(r.time) if not r.is_empty() else null


func can_start_trial(_tr) -> bool:
	var poi = world.get_node_or_null("poi") if world else null
	if poi != null and poi.get("active_trial") != null:
		return false
	var missions = world.get_node_or_null("missions") if world else null
	if missions != null and missions.get("activity") != null:
		return false
	return true


func trial_started(_tr) -> void:
	pass


func trial_hud(tr, timer: String, info: String, target: Vector3, label: String) -> void:
	var h = _hud()
	if h and h.has_method("set_activity"):
		h.set_activity("town_trial", {"head": "HOOP LINE", "title": tr.data.name, "detail": info,
			"timer": timer, "timer_sub": info, "target": target, "label": label})


func trial_finished(_tr, t: float, pay: int, saved := 0.0) -> void:
	var rec: Dictionary = _inv().trial
	if not rec.has("time") or t < float(rec.time):
		rec["time"] = t
	if not rec.has("saved") or saved > float(rec.saved):
		rec["saved"] = saved
	_pay(pay)
	_save()


func trial_ended(_tr) -> void:
	var h = _hud()
	if h and h.has_method("clear_activity"):
		h.clear_activity("town_trial")


# --- HUD / sound ---------------------------------------------------------------------------

func _hud():
	if ui == null or not is_instance_valid(ui):
		ui = get_tree().get_first_node_in_group("ui_hud")
	return ui


func toast(text: String, seconds := 0.0) -> void:
	var h = _hud()
	if h:
		h.toast(text, seconds)
	elif world and world.has_method("message"):
		world.message(text)


func banner(title: String, sub := "") -> void:
	var h = _hud()
	if h:
		h.banner(title, sub)
	elif world and world.has_method("message"):
		world.message(title + ("  " + sub if sub != "" else ""))


func sound(kind: String) -> void:
	var poi = world.get_node_or_null("poi") if world else null
	if poi != null and poi.has_method("sound"):
		poi.sound(kind)


# --- Status ---------------------------------------------------------------------------------

func get_status() -> Dictionary:
	var out = {"ready": state == "ready", "in_town": false, "houses": L.LOTS.size(), "enterable": houses_info.size(),
		"crystals_found": 0, "crystals_total": crystals.size(), "secrets_found": 0, "secrets_total": secrets.size(),
		"gaps_flown": 0, "gaps_total": gaps.size(), "trial": {}, "racing": false, "nearest_hint": ""}
	if ms.is_empty() or not is_instance_valid(drone) or not (drone.get("inventory") is Dictionary):
		return out
	var t = _inv()
	var dp: Vector3 = drone.global_position
	out.in_town = in_town(Vector2(dp.x, dp.z))
	for c in crystals:
		if str(c[0]) in t.found:
			out.crystals_found += 1
	out.secrets_found = t.secrets.size()
	for g in gaps:
		if t.gaps.has(g.id):
			out.gaps_flown += 1
	out.trial = trial_record()
	out.racing = trial != null and is_instance_valid(trial) and trial.state == "racing"
	var best = INF
	for s in secrets:
		if s.id in t.secrets:
			continue
		var d = (xform * (s.pos as Vector3)).distance_to(dp)
		if d < best:
			best = d
			out.nearest_hint = "%s house: %s" % [_family(s.id), s.hint]
	return out
