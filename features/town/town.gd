extends Node3D
## Sutherlin: the real town (OpenStreetMap, features/town/osm) around Main
## Street. Its real streets (Central Ave, State St, Calapooia St, Umpqua St,
## 1st and 2nd Ave, Everett Ave) are part of the road network:
## features/roads plans, meshes and collides them (see town_layout.gd).
## Houses stand on the real lots, their bodies and wings from their OSM
## footprints in their real orientation, the front door on the side facing
## their street (ranch, farmhouse, bungalow, cape kits with garages,
## porches, fences, trees and cars); empty frontage is filled with lots.
## Every house has real door and window openings and can be entered: its
## interior and wall collision are built on demand when the drone is near
## (_update_interiors), and every house is somebody's: a household
## archetype, floor plan, palette and clutter from its lot id
## (home_kit.gd). Shops and offices are their real OSM outlines with a
## storefront per business along the street (OSM shop / amenity names on
## the signs, made-up Sutherlin businesses on the unnamed ones); each
## storefront with room behind it is a real shop you can fly into, themed
## by its business (shop_kit.gd). Houses and shops hide one-time stashes
## and hand-made one-off secrets (town_finds.gd, "Finds" below). The old town's special houses keep their lot ids: four of
## them have the hand-made interiors (an open garage, a doggy door, an open
## window, a farmhouse's open front door and upstairs window), others have
## the backyard toys with gaps and crystals. Sutherlin
## Elementary with an enterable gym and a playground, a church whose bell
## tower you can fly up inside, a Little League park with a picnic shelter,
## and a fire station with an open bay sit next to their real OSM spots
## (Central Park, East Sutherlin Primary, Sutherlin Fire Department...).
## Streetlights, street-name blades and stop signs at the real junctions; a
## few townsfolk; cars on the streets (features/roads traffic).
##
## Instance features/town/town.tscn once as a child of the "world" node.
##
## Pipeline (no hitch): Main Street's site (the POI's own deterministic
## find_site) and every mesh, MultiMesh, collision shape and label are made
## off-tree on a WorkerThreadPool task, in 80 m tiles (blocks: one merged
## mesh per material per floor height); the main thread attaches one block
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
##   crystals   around town + 1 hidden in each enterable house
##   secrets    a golden whoop in each enterable house (+100, battery full)
##   hoop line  "Sutherlin Loop" round the Calapooia - 1st Ave - State block:
##              first finish pays in full, repeats pay only the improvement
##              (features/hoops/hoop_rules.gd)
##   discovery  flying into town discovers the Main Street POI ("Sutherlin")
##              through features/poi (no duplicate discovery)
##   finds      stashes (a jar on a shelf, a tin under the bed, a safe
##              behind a picture, an attic box, the till) and one-off
##              secrets inside the streamed houses and shops: once each
## Saved in drone.inventory["town"]: {"found": [crystal ids], "secrets":
## [house ids], "gaps": {gap id: best km/h}, "trial": {"time", "saved"},
## "entered": [house ids]}; the finds in drone.inventory["town_finds"]
## (town_finds.gd: two bitsets and the one-off ids).
##
## Finds for other features: finds_summary() -> {"ready", "found", "total",
## "stashes_found", "stashes_total", "oneoffs_found", "oneoffs_total",
## "oneoffs": [ids found], "sets_found", "sets_total"}; every find also
## calls group "achievements" on_town_find(kind ("stash" / "oneoff" /
## "set"), id, finds_summary()).
##
## One-offs ("oddities") are indoors (built with their house or shop) and
## outdoors (town_odd.gd: built with their tile, run when within
## ODD_RANGE). Some want a tool: a gun round ("shoot"), the grabber claw
## ("grab": find_target.gd bodies in group "grabbable"), a paintball
## ("paint": paint_hit()) or the shock pulse ("shock": group "shockable").
##
## Status (group "town"): get_status() -> Dictionary
##   "ready": bool               built and attached
##   "in_town": bool             the drone is inside the town limits
##   "houses": int, "enterable": int (houses with the hand-made interiors, secrets and toasts)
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
const Offthread = preload("res://features/indoor/offthread.gd")
const Ground = preload("res://features/indoor/ground.gd")
const SecretScript = preload("res://features/indoor/secret.gd")
const TrialScript = preload("res://features/town/town_trial.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const PersonScene = preload("res://features/people/person.tscn")
const PaintShader = preload("res://features/town/town_paint.gdshader")
const NightShader = preload("res://features/town/town_night.gdshader")
const PoolShader = preload("res://features/town/light_pool.gdshader")
const AnimalKit = preload("res://features/animals/animal_mesh.gd")
const Home = preload("res://features/town/home_kit.gd")
const Shop = preload("res://features/town/shop_kit.gd")
const Finds = preload("res://features/town/town_finds.gd")
const Odd = preload("res://features/town/town_odd.gd")
const Target = preload("res://features/town/find_target.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const Graphics = preload("res://graphics.gd")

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
const BOX_DETAIL := 260.0         # shop / office boxes: full detail inside this
const STREET_DISTRICT := 3.0      # street meshes and lights: one set per 3 x 3 tiles
const INTERIOR_IN := 24.0         # a house's interior (and real wall collision) is built inside this
const INTERIOR_OUT := 40.0        # ... and dropped again beyond this
const INTERIOR_LIVE := [4, 5, 6, 6]   # interiors alive at once, by graphics level (the nearest)
const INTERIOR_DRAW := 70.0       # interior meshes drawn inside this (x graphics detail)
const BODY_CHUNK := 90            # collision shapes (boxes' worth) per body: one body enters the tree a frame
const BREAK_CHUNK := 12           # breakables per set (one set enters the tree a frame)
const ODD_DRAW := 150.0           # outdoor one-offs drawn inside this (x graphics detail)
const ODD_RANGE := 60.0           # ... and their triggers run inside this
const SPARK_RANGE := 9.0          # the faint sparkle over an unfound (not hard) one-off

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
var _abort := false               # set in _exit_tree; read by the build worker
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
var stat_interior_max_usec := 0           # main thread (attach)
var stat_interior_worker_usec := 0
var stat_interiors_built := 0
var _interiors_live: Array = []
var _interior_task := -1
var _interior_job = null
var finds_totals := {"house": 0, "shop": 0, "one": 0}
var _work_q: Array = []           # main-thread chores, a few hundred microseconds a frame: [name, Callable]
var stat_work := {}               # chore name -> [count, total usec, max usec]
var _one_live: Array = []         # one-off secrets in the live interiors: {"e", "t" (trigger), "def", "found", ...}
var _safe_live: Array = []        # stashes behind a picture: [interior entry]
var _greeted := {}                # houses greeted this session
var stat_finds_usec := 0
var _odd_all: Array = []          # outdoor one-offs (town_odd.gd), same entries as _one_live: {"t", "def", "root", "blk", ...}
var _odd_near: Array = []         # ... those within ODD_RANGE (refreshed on the tick)
var _odd_scan := 0
var _geo_civic := {}              # worker: civic id -> its frame (town)
var _spark: MeshInstance3D = null
var _spark_at = null              # town-frame point of the sparkle (null: none)
var _spark_t := 0.0
var _weather = null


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
	# (Headless: their renderer ids are made here, not by the worker's first use.)
	for m in materials.values():
		Offthread.warm(m)
	# Shared unit meshes are made here (main thread) before any worker uses them.
	for k in ["picket", "chain", "privacy", "post_white", "post_steel", "post_wood", "mailbox", "streetlight",
			"streetlight_lens", "hydrant", "tree_shade", "tree_fir", "tree_small"]:
		Yard.unit_mesh(k)
	# The breakables' shared meshes and materials too (each costs a
	# millisecond or three the first time: not while an interior streams in).
	for k in ["cup", "mug", "plate", "pot", "pot_broken", "vase", "bottle", "lamp", "pane", "broken_pane", "broken_frame", "crack",
			"picture:0", "picture:1", "picture:2"]:
		Breakable._mesh(k)
	for k in ["solid", "glass", "shard"]:
		Breakable._material(k)
	for k in ["jar", "tin", "box"]:
		_stash_mesh(k)


func _exit_tree() -> void:
	_abort = true   # the build worker stops at its next block instead of finishing the town
	_stash_meshes.clear()
	_stash_sphere = null
	_work_q.clear()
	if _task >= 0:
		Offthread.wait_task(_task)   # (not wait_for_task_completion alone: see offthread.gd)
		_task = -1
		# A build that finished while we waited was never attached: free it
		# below with the rest (off-tree nodes and bodies would outlive the tree).
		if state == "build" and _job is Dictionary and _job.get("result") is Dictionary:
			_attach.append_array(_job.result.blocks)
			_job.result = null
	if _interior_task >= 0:
		Offthread.wait_task(_interior_task)
		_interior_task = -1
		if _interior_job != null and _interior_job.node != null:
			_interior_job.node.free()
			for c in _interior_job.get("parts", []):
				c.free()
		_interior_job = null
	for e in _interiors_live:
		for c in e.get("parts", []):
			if is_instance_valid(c):
				c.free()
		if e.node != null and is_instance_valid(e.node) and not e.node.is_inside_tree():
			e.node.free()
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
			_work_some(delta)
			# An interior finished on the worker: take it now and start the
			# next (the tick below only comes round every TICK seconds).
			if _interior_task >= 0 and WorkerThreadPool.is_task_completed(_interior_task) and is_instance_valid(drone):
				_update_interiors(xform.affine_inverse() * drone.global_position)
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
			if _spark_at != null or (_spark != null and _spark.visible):
				_spark_step(delta)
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
	# No yard fence across the radio tower's pad and mast (features/campaign
	# TOWERS "sutherlin_tower": pad at world (-79, 270), mast 8 m north of it).
	Yard.keep_out = [[X.affine_inverse() * Vector3(-79.0, oy, 266.0), 15.0]]
	# Ground grid over the town's world rectangle.
	var bnd = L.bounds().grow(12.0)
	var r = Rect2(L.w2(site, bnd.position.x, bnd.position.y), Vector2.ZERO)
	for c in [[bnd.end.x, bnd.position.y], [bnd.position.x, bnd.end.y], [bnd.end.x, bnd.end.y]]:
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
	# --- Houses, shops and civic buildings, by tile --------------------------------------
	var by_block = {}
	var n_stash = 0
	var li = 0
	var lot_h = {}
	for lot in L.LOTS:
		var h = L.house_plan(lot)
		var fl = _floor_for(h, gy)
		h["floor"] = fl.floor
		h["found"] = fl.found
		h["idx"] = li
		li += 1
		lot_h[str(lot.id)] = h
		if not Finds.house_stash(str(lot.id), str(lot.kit), str(lot.enter)).is_empty():
			n_stash += 1
		if not by_block.has(h.block):
			by_block[h.block] = []
		by_block[h.block].append([h, _lot_array(lot)])
	# Every building in town (no yard fence through one) and the backyard
	# toys' spots, before any yard is built.
	Yard.plan_lots(lot_h.values())
	var boxes_by = {}
	# The rooms behind the storefronts (shop_kit.plan_box), and which of
	# them holds each shop one-off (the first storefront with that sign
	# that has a room).
	var shop_plans = {}
	var shop_one = {}
	var n_shop_stash = 0
	for bx in L.BOXES:
		var id = L.tile_id(Vector2(float(bx.u), float(bx.v)))
		if not boxes_by.has(id):
			boxes_by[id] = []
		boxes_by[id].append(bx)
		var plans = Shop.plan_box(bx)
		shop_plans[bx.id] = plans
		for u in plans:
			if float(u.depth) <= 0.0:
				continue
			if not Finds.shop_stash(str(u.key)).is_empty():
				n_shop_stash += 1
			var od = Finds.oneoff_at("shop:" + str(u.sign))
			if not od.is_empty() and not shop_one.has(od.id):
				shop_one[od.id] = true
				u["oneoff"] = od.id
	var n_one = shop_one.size()
	var lot_ids = {}
	for lot in L.LOTS:
		lot_ids[str(lot.id)] = str(lot.enter)
	for od in Finds.ONEOFFS:
		if lot_ids.get(str(od.at), "x") == "":
			n_one += 1
	res["shop_plans"] = shop_plans
	res["finds"] = {"house": n_stash, "shop": n_shop_stash, "one": n_one}
	# The outdoor one-offs (town_odd.gd), by the tile their anchor stands in.
	_geo_civic = {}
	var tfp = Time.get_ticks_usec()
	res["geo"] = {"lot": lot_h, "box": {}, "civic": _geo_civic, "fp": L.local_footprints()}
	res.stats["odd_ms"] = (Time.get_ticks_usec() - tfp) / 1000.0
	var lot_block = {}
	for k in lot_h:
		lot_block[k] = str(lot_h[k].block)
	var box_tile = {}
	for bx in L.BOXES:
		box_tile[str(bx.id)] = L.tile_id(Vector2(float(bx.u), float(bx.v)))
	var civic_tile = {}
	for k in L.CIVIC:
		var cc = L.CIVIC[k]
		civic_tile[k] = L.tile_id(Vector2(cc.home[0], cc.home[1]) if k == "park" else Vector2(float(cc.u), float(cc.v)))
	var odd_by = {}
	for od in Finds.ONEOFFS:
		if str(od.at) != "out":
			continue
		var tid = Odd.block_of(od, lot_block, box_tile, civic_tile)
		if tid == "":
			push_warning("town: one-off %s has no anchor" % str(od.id))
			continue
		if not odd_by.has(tid):
			odd_by[tid] = []
		odd_by[tid].append(od)
	var civic_by = {}
	for k in L.CIVIC:
		var c = L.CIVIC[k]
		var at = Vector2(c.home[0], c.home[1]) if k == "park" else Vector2(float(c.u), float(c.v))
		var id = L.tile_id(at)
		if not civic_by.has(id):
			civic_by[id] = []
		civic_by[id].append(k)
	var ids = []
	for t in L.OSM.TILES:
		ids.append(L.tile_id(Vector2(t[0] + 1.0, t[2] + 1.0)))
	for id in by_block.keys() + boxes_by.keys() + civic_by.keys() + odd_by.keys():
		if not id in ids:
			ids.append(id)
	var blks = {}
	for id in ids:
		var tr = L.tile_rect(id)
		blks[id] = _new_block(id, [id, tr.position.x, tr.end.x, tr.position.y, tr.end.y], site)
	# --- Streets: lights, name posts, stop signs, hydrants --------------------------------
	# Meshes and streetlights by districts of 3 x 3 tiles (hosted by one of
	# their tiles); collision, hydrants and name labels by the tile they
	# stand in. (One town-wide mesh used to be culled as a whole by its
	# visibility range, measured from the middle of town: far from it the
	# posts vanished and only their name labels floated.)
	var hosts = {}
	var street_ctx = func(uv: Vector2) -> Dictionary:
		var tid = L.tile_id(uv)
		if not blks.has(tid):
			var tr = L.tile_rect(tid)
			blks[tid] = _new_block(tid, [tid, tr.position.x, tr.end.x, tr.position.y, tr.end.y], site)
			ids.append(tid)
		var bk: Dictionary = blks[tid]
		var ck = "%d_%d" % [floori(uv.x / (L.TILE * STREET_DISTRICT)), floori(uv.y / (L.TILE * STREET_DISTRICT))]
		if not hosts.has(ck):
			hosts[ck] = bk
			bk["street_grp"] = _new_group(bk, "streets_" + ck, 0.0)
			bk.street_grp.b.visibility_end = NEAR_DETAIL * preload("res://graphics.gd").detail() + L.TILE * STREET_DISTRICT * 0.75
		var hb: Dictionary = hosts[ck]
		var xb = XB.new(hb.street_grp.b, Transform3D.IDENTITY)
		xb.collide_default = false
		return {"props": bk.props, "xb": xb, "labels": bk.labels, "ground": gy, "lights": hb.props.streetlight}
	Yard.streets({"ground": gy, "at": street_ctx})
	for id in ids:
		if _abort:
			# Quitting mid-build: drop what was made so far (job.result stays null).
			for b in blks.values():
				if is_instance_valid(b.node):
					b.node.free()
				for body in b.bodies:
					if is_instance_valid(body) and not body.is_inside_tree():
						body.free()
			return
		var blk: Dictionary = blks[id]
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
		var bxs: Array = boxes_by.get(id, [])
		if not bxs.is_empty():
			_boxes(res, blk, bxs, gy)
		for k in civic_by.get(id, []):
			_civic(res, blk, k, gy)
		if blk.has("street_grp"):
			_finish_group(blk, blk.street_grp)
			blk.erase("street_grp")
		if odd_by.has(id):
			_oddities(res, blk, odd_by[id], gy)
		_finish_block(res, blk)
		if not blk.get("empty", false):
			res.blocks.append(blk)
	# --- People: porches, a dog walker ------------------------------------------------------
	_trial(res, gy)
	res.stats["build_ms"] = (Time.get_ticks_usec() - t1) / 1000.0
	res.stats["total_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	res.stats["houses"] = L.LOTS.size()
	res.stats["boxes"] = L.BOXES.size()
	var rooms = 0
	var fronts = 0
	for k in shop_plans:
		for u in shop_plans[k]:
			fronts += 1
			if float(u.depth) > 0.0:
				rooms += 1
	res.stats["storefronts"] = fronts
	res.stats["shop_rooms"] = rooms
	res.erase("shop_plans")
	res.erase("geo")
	job.result = res


## A lot dictionary (town_layout LOTS) as the old lot array Yard.lot_yard reads:
## [id, block, u0, u1, v0, v1, facing, kit, seed, enter] (lot frame).
static func _lot_array(lot: Dictionary) -> Array:
	return [lot.id, "", float(lot.u0), float(lot.u1), float(lot.v0), float(lot.v1), "s", lot.kit, int(lot.seed), str(lot.enter)]


func _floor_for(h: Dictionary, gy: Callable) -> Dictionary:
	var hs = []
	var lx: Transform3D = h.lx
	var bs = Basis(Vector3.UP, h.a)
	for i in 4:
		for j in 4:
			var l = Vector3((i / 3.0 * 2.0 - 1.0) * h.w * 0.5, 0, (j / 3.0 * 2.0 - 1.0) * h.d * 0.5)
			hs.append(gy.call(lx * (Vector3(h.u, 0, -h.v) + bs * l)))
	var g: Dictionary = h.garage
	if g.kind != "none":
		for i in 3:
			for j in 3:
				var l = Vector3((i / 2.0 * 2.0 - 1.0) * g.w * 0.5, 0, (j / 2.0 * 2.0 - 1.0) * g.d * 0.5)
				hs.append(gy.call(lx * (Vector3(g.u, 0, -g.v) + bs * l)))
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
		"people": [], "secrets": [], "probes": [], "lights": [], "interiors": []}


func _new_group(blk: Dictionary, gid: String, floor_y: float) -> Dictionary:
	var root = Node3D.new()
	root.name = "grp_" + gid
	root.position = Vector3(0, floor_y, 0)
	var body = StaticBody3D.new()
	body.name = "body_" + gid
	body.position = root.position
	var b = Builder.new(root, body, hash(gid))
	b.visibility_end = NEAR_DETAIL * preload("res://graphics.gd").detail()   # Low preset: 0.6
	House.kinds(b)
	Civic.kinds(b)
	Yard.kinds(b)
	var g = {"root": root, "body": body, "b": b, "y": floor_y, "gid": gid, "out": {"gaps": [], "crystals": [], "people": [], "dogs": []}}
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
		_add_body(blk, g.body)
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


## A collision body for the block. A body enters the tree in one go
## (_work_some), so a big one is cut into bodies of BODY_CHUNK shapes
## (about a third of a millisecond each). The houses' coarse boxes
## ("hc_<lot>", looked up by name in the first body) stay where they are.
func _add_body(blk: Dictionary, body: StaticBody3D) -> void:
	blk.bodies.append(body)
	var extra: StaticBody3D = null
	var k = 0
	var ek = 0
	for c in body.get_children():
		if str(c.name).begins_with("hc_"):
			continue
		# (A hull or a mesh shape costs about four boxes to add.)
		var cost = 1 if (c as CollisionShape3D).shape is BoxShape3D or (c as CollisionShape3D).shape is SphereShape3D else 4
		k += cost
		if k <= BODY_CHUNK:
			continue
		if extra == null or ek >= BODY_CHUNK:
			extra = StaticBody3D.new()
			extra.name = "%s_%d" % [body.name, blk.bodies.size()]
			extra.position = body.position
			blk.bodies.append(extra)
			ek = 0
		ek += cost
		body.remove_child(c)
		extra.add_child(c)


func _house(res: Dictionary, blk: Dictionary, grp: Dictionary, h: Dictionary, lot: Array, gy: Callable) -> void:
	var fl: float = h.floor
	var lx: Transform3D = h.lx
	var hx = lx * Transform3D(Basis(Vector3.UP, h.a), Vector3(h.u, fl - grp.y, -h.v))
	var x = XB.new(grp.b, hx)
	var g: Dictionary = h.garage
	var gl = Basis(Vector3.UP, h.a).inverse() * (Vector3(g.u, 0, -g.v) - Vector3(h.u, 0, -h.v))
	var spec = House.build(x, h, h.found, gl)
	# Wings of the real (OSM) footprint: lot frame -> house frame.
	var wings_h = []
	var front_door = (spec.shell as Dictionary).get("door") if spec.has("shell") else null
	for wg in h.get("wings", []):
		var r = [float(wg[0]) - h.u, float(wg[1]) - h.u, h.v - float(wg[3]), h.v - float(wg[2])]
		r = trim_wing(r, float(h.d), front_door, spec.get("porch_rect", []))
		if r.is_empty():
			continue
		House.wing(x, h, r[0], r[1], r[2], r[3], h.found)
		wings_h.append(r)
	# Every house can be entered: its interior is built when the drone comes
	# close (_update_interiors).
	if spec.has("shell"):
		var hxf = Transform3D(hx.basis, hx.origin + Vector3(0, grp.y, 0))
		blk.interiors.append({"id": h.lot, "kind": "house", "xf": hxf, "inv": hxf.affine_inverse(), "shell": spec.shell, "group": "body_" + grp.gid,
			"plan": {"lot": h.lot, "kit": h.kit, "seed": h.seed, "rng_seed": h.rng_seed, "w": h.w, "d": h.d, "garage": h.garage,
				"idx": int(h.idx)},
			"box": AABB(Vector3(-h.w * 0.5, -0.3, -h.d * 0.5), Vector3(h.w, float(spec.shell.eave) + 4.0, h.d)), "node": null})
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
		# The interior box in the house's own frame (houses stand at any angle).
		var aabb: AABB = spec.get("interior_local", spec.interior)
		var hxf = Transform3D(hx.basis, hx.origin + up)
		res.houses.append({"id": h.lot, "title": "The %s house" % _family(h.lot), "interior": aabb, "hint": spec.secret_hint,
			"kit": h.kit, "block": blk.id, "xf": hxf, "inv": hxf.affine_inverse()})
		blk.probes.append({"aabb": aabb, "xf": hxf})
	var porch_town = hx * (spec.porch as Vector3) + up
	if h.lot in ["a3", "c1", "d4", "g2", "s2"]:
		blk.people.append({"pos": porch_town, "preset": ["farmer", "townsfolk", "townsfolk", "townsfolk", "townsfolk"][["a3", "c1", "d4", "g2", "s2"].find(h.lot)],
			"seed": 50 + h.seed % 13, "yaw": h.la + h.a})
	# Yard.
	var gxf = lx * Transform3D(Basis(Vector3.UP, h.a), Vector3(g.u, fl, -g.v))
	var ctx = {"paint": _paint(blk, gy), "props": blk.props, "ground": gy, "xb": XB.new(grp.b, Transform3D.IDENTITY), "group_y": grp.y,
		"out": grp.out, "porch_town": porch_town, "garage_xf": gxf}
	# Where the front walk meets the steps, and the porch's corners (town).
	if spec.has("steps"):
		ctx["steps_town"] = hx * (spec.steps as Vector3) + up
		var pr: Array = spec.porch_rect
		ctx["porch_corners"] = [hx * Vector3(pr[0], 0, pr[2]), hx * Vector3(pr[1], 0, pr[2]), hx * Vector3(pr[0], 0, pr[3]),
			hx * Vector3(pr[1], 0, pr[3])]
	Yard.lot_yard(ctx, h, lot)
	for dpos in grp.out.dogs:
		res.dogs.append(dpos)
	grp.out.dogs.clear()
	# Far proxy: the body, a roof wedge, the garage.
	var fb = blk.far
	var fx = XB.new(fb, lx * Transform3D(Basis(Vector3.UP, h.a), Vector3(h.u, fl, -h.v)))
	fx.collide_default = false
	var st = House.style(h)
	var eave = {"farm": 5.6, "ranch": 2.75, "bungalow": 2.9, "cape": 2.7}[h.kit]
	var rise = {"farm": 3.0, "ranch": 1.5, "bungalow": 2.1, "cape": 3.3}[h.kit]
	fx.cube(-h.w * 0.5, h.w * 0.5, -1.0, eave, -h.d * 0.5, h.d * 0.5, st.wall)
	if h.kit == "bungalow":
		fx.gable_z(-h.d * 0.5, h.d * 0.5, 0.0, h.w * 0.5, eave, eave + rise, 0.4, 0.5, 0.2, st.roof, false)
	else:
		fx.gable_x(-h.w * 0.5, h.w * 0.5, 0.0, h.d * 0.5, eave, eave + rise, 0.4, 0.5, 0.2, st.roof, false)
	if g.kind != "none":
		fx.cube(gl.x - g.w * 0.5, gl.x + g.w * 0.5, -1.0, 2.5, gl.z - g.d * 0.5, gl.z + g.d * 0.5, st.wall if g.kind != "carport" else st.roof)
	for r in wings_h:
		fx.cube(r[0], r[1], -1.0, 2.6, r[2], r[3], st.wall)
		fx.gable_x(r[0], r[1], (r[2] + r[3]) * 0.5, (r[3] - r[2]) * 0.5, 2.6, 2.6 + minf((r[3] - r[2]) * 0.3, 1.8), 0.3, 0.3, 0.2, st.roof, false)
	# Vegetation: clear the house and garage and a small yard round them.
	var ta = h.la + h.a
	_clear_rect(res, lx * Vector3(h.u, fl, -h.v), Vector2(h.w * 0.5 + 3.0, h.d * 0.5 + 4.0), ta)
	if g.kind != "none":
		_clear_rect(res, lx * Vector3(g.u, fl, -g.v), Vector2(g.w * 0.5 + 2.0, g.d * 0.5 + 2.0), ta)
	for wg in h.get("wings", []):
		_clear_rect(res, lx * Vector3((float(wg[0]) + float(wg[1])) * 0.5, fl, -(float(wg[2]) + float(wg[3])) * 0.5),
			Vector2((float(wg[1]) - float(wg[0])) * 0.5 + 2.0, (float(wg[3]) - float(wg[2])) * 0.5 + 2.0), ta)
	var yd: Array = h.yard
	var yc = Vector3((yd[0] + yd[1]) * 0.5, fl, -(yd[2] + yd[3]) * 0.5)
	_clear_rect(res, lx * yc, Vector2((yd[1] - yd[0]) * 0.5, (yd[3] - yd[2]) * 0.5), h.la)


## A wing of the real footprint (house frame [x0, x1, z0, z1]) cut clear
## of the front door and the porch, or [] to leave it out. A wing built
## across the front wall stood right over the front door and its porch (30
## houses: no way in but through a window): keep the part of it beside the
## door, or leave it out if that is a sliver. The same for the porch and
## its steps (the farmhouse and bungalow porches run the full width of the
## front: a wing's roof came down through 14 of them); a side wing that
## runs back along the house just stops at the front wall instead.
static func trim_wing(r: Array, d: float, door, pr: Array) -> Array:
	r = r.duplicate()
	var zf = d * 0.5
	var z_reach = float(pr[3]) if not pr.is_empty() else zf + 0.6
	if not (door is Array) or r[3] <= zf + 0.2 or r[2] >= z_reach:
		return r
	var lo = float(door[0]) - 1.3
	var hi = float(door[0]) + 1.3
	if r[1] <= lo or r[0] >= hi:
		# Clear of the door: only the porch can be in the way.
		if pr.is_empty() or r[1] <= float(pr[0]) + 0.45 or r[0] >= float(pr[1]) - 0.45:
			return r
		lo = float(pr[0])
		hi = float(pr[1])
		if r[2] < zf - 1.0:
			if zf - r[2] < 2.0:
				return []
			r[3] = zf
			return r
	elif not pr.is_empty():
		lo = minf(lo, float(pr[0]))
		hi = maxf(hi, float(pr[1]))
	if maxf(lo - r[0], r[1] - hi) < 2.0:
		return []
	if lo - r[0] >= r[1] - hi:
		r[1] = lo
	else:
		r[0] = hi
	return r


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
	_geo_civic[gid] = grp.town_xf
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
		var fx: Transform3D = pr[0]
		blk.probes.append({"aabb": pr[1], "xf": Transform3D(fx.basis, fx.origin + up)})
	for li in spec.lights:
		blk.lights.append([(li[0] as Vector3) + up, li[1], li[2], li[3]])


## One civic building (town_layout CIVIC: {u, v, a} in the town frame, the
## front toward its street).
func _civic(res: Dictionary, blk: Dictionary, id: String, gy: Callable) -> void:
	var c: Dictionary = L.CIVIC[id]
	var paint_col = Color("#a6a39b")
	match id:
		"school":
			var a = float(c.a)
			var g1 = _civic_group(blk, "school", c.u, c.v, a, Vector2(19.0, 5.5), gy)
			_take(res, blk, g1, Civic.school(g1.x, g1.found))
			_finish_group(blk, g1)
			_civic_trees(blk, c, gy, [[-20.0, -8.0], [20.0, -8.5], [-22.0, 4.0]], "tree_shade")
			_clear_rect(res, Vector3(c.u, 0, -c.v), Vector2(22.0, 8.5), a)
		"gym":
			var g2 = _civic_group(blk, "gym", c.u, c.v, float(c.a), Vector2(11.5, 15.0), gy, true)
			_take(res, blk, g2, Civic.gym(g2.x, g2.found))
			_finish_group(blk, g2)
			_clear_rect(res, Vector3(c.u, 0, -c.v), Vector2(14.0, 17.0), float(c.a))
		"playground":
			var g3 = _civic_group(blk, "playground", c.u, c.v, float(c.a), Vector2(6.0, 12.0), gy)
			var pg = _paint(blk, gy)
			pg.offset_y = 0.0
			_take(res, blk, g3, Civic.playground(g3.x, _shifted_paint(pg, g3)))
			_finish_group(blk, g3)
			_clear_rect(res, Vector3(c.u, 0, -c.v), Vector2(8.0, 14.0), float(c.a))
		"church":
			var a = float(c.a)
			var g = _civic_group(blk, "church", c.u, c.v, a, Vector2(5.0, 11.0), gy, true)
			_take(res, blk, g, Civic.church(g.x, g.found))
			_finish_group(blk, g)
			# Front walk from the steeple door to the sidewalk.
			var pt = _paint(blk, gy)
			var walk = Transform3D(Basis(Vector3.UP, a), Vector3(c.u, 0, -c.v)) * Vector3(0, 0, 15.6)
			pt.rect(Transform3D(Basis(Vector3.UP, a), walk), Vector2(1.2, 1.9), paint_col, 0.05)
			_civic_trees(blk, c, gy, [[-6.5, 12.0], [7.0, 11.0], [7.5, -10.0]], "tree_shade")
			_clear_rect(res, Transform3D(Basis(Vector3.UP, a), Vector3(c.u, 0, -c.v)) * Vector3(0, 0, 2.0), Vector2(8.0, 15.0), a)
		"park":
			var home = c.home
			var a = float(c.a)
			var hp = Vector3(home[0], 0, -home[1])
			var g = _new_group(blk, "park", gy.call(hp))
			g.b.visibility_end = 600.0
			var pxf = Transform3D(Basis(Vector3.UP, a), Vector3(hp.x, 0, hp.z))
			g["x"] = XB.new(g.b, pxf)
			var pg = _paint(blk, gy)
			var park_y = g.y
			_geo_civic["park"] = Transform3D(Basis(Vector3.UP, a), Vector3(hp.x, park_y, hp.z))
			var ground = func(p: Vector3) -> float: return gy.call(pxf * Vector3(p.x, 0, p.z)) - park_y
			var shifted = _shifted_paint(pg, g)
			var fr = float(c.get("fence_r", 40.0))
			_take(res, blk, g, Civic.ballpark(g.x, shifted, fr, ground))
			_finish_group(blk, g)
			# Shade trees beyond the outfield fence.
			var trng = _rng(77.0)
			for k in 5:
				var ang = -PI * 0.2 + PI * 0.4 * k / 4.0
				var q = pxf * Vector3(sin(ang) * (fr + 9.0), 0, cos(ang) * (fr + 9.0))
				var uv = Vector2(q.x, -q.z)
				if L.in_town_local(uv):
					q.y = gy.call(q) - 0.1
					Yard.tree(blk.props, "tree_shade" if trng.randf() < 0.65 else "tree_fir", q, trng)
			_clear_rect(res, pxf * Vector3(0, 0, fr * 0.55), Vector2(fr * 0.75, fr * 0.65), a)
		"shelter":
			var g2 = _civic_group(blk, "shelter", c.u, c.v, float(c.a), Vector2(4.6, 3.6), gy)
			_take(res, blk, g2, Civic.shelter(g2.x))
			_finish_group(blk, g2)
			_clear_rect(res, Vector3(c.u, 0, -c.v), Vector2(6.5, 5.5), float(c.a))
		"fire":
			var a = float(c.a)
			var g = _civic_group(blk, "fire", c.u, c.v, a, Vector2(6.0, 5.0), gy, true)
			_take(res, blk, g, Civic.fire_station(g.x, g.found))
			_finish_group(blk, g)
			var pf = _paint(blk, gy)
			var apron = Transform3D(Basis(Vector3.UP, a), Vector3(c.u, 0, -c.v)) * Vector3(0, 0, 6.4)
			pf.rect(Transform3D(Basis(Vector3.UP, a), apron), Vector2(3.6, 1.6), paint_col, 0.05)
			_clear_rect(res, Vector3(c.u, 0, -c.v), Vector2(8.0, 7.0), a)


## Trees round a civic building: offsets [x, z] in its frame (+z = front).
func _civic_trees(blk: Dictionary, c: Dictionary, gy: Callable, offs: Array, kind: String) -> void:
	var xf = Transform3D(Basis(Vector3.UP, float(c.a)), Vector3(float(c.u), 0, -float(c.v)))
	for o in offs:
		var q = xf * Vector3(o[0], 0, o[1])
		q.y = gy.call(q) - 0.1
		Yard.tree(blk.props, kind, q, _rng(o[0] * 31.0 + o[1]))


## Shops, offices and warehouses (OSM footprints): flat-roofed boxes with a
## parapet, a storefront (door, display windows, an awning on the street
## side), windows round the sides, the business's name if OSM has one.
## Shops and offices (town_layout BOXES): the real OSM outline extruded,
## with a flat roof and a parapet, and along the street side(s) separate
## storefronts (bx.units: [edge, t0, t1, name]): each its own false front
## colour and height, pilasters between them, display windows, a door, an
## awning and a sign board with the business's real name (OSM shop /
## amenity names; unnamed units get a made-up business: shop_kit.gd). A
## storefront with room behind it is a real shop: the wall has a hole for
## the door (it stands open) and for each display window (glazed with
## breakable panes), and a room behind it whose interior is streamed in
## like a house's (shop_kit.shell / furnish). One merged group per tile.
func _boxes(res: Dictionary, blk: Dictionary, bxs: Array, gy: Callable) -> void:
	var floors = []
	var lo = INF
	for bx in bxs:
		var poly: Array = bx.poly
		var hs = []
		var cu = 0.0
		var cv = 0.0
		for p in poly:
			hs.append(gy.call(Vector3(p[0], 0, -p[1])))
			cu += p[0]
			cv += p[1]
		hs.append(gy.call(Vector3(cu / poly.size(), 0, -cv / poly.size())))
		hs.sort()
		var fl = hs[hs.size() / 2] + 0.1
		floors.append([fl, fl - hs[0] + 0.6])
		lo = minf(lo, fl)
	var grp = _new_group(blk, "boxes_" + str(blk.id), lo)
	grp.b.visibility_end = BOX_DETAIL * preload("res://graphics.gd").detail()
	for i in bxs.size():
		_box_poly(res, blk, grp, bxs[i], floors[i][0], floors[i][1])
		res.geo.box[str(bxs[i].id)] = {"fl": floors[i][0], "bx": bxs[i]}
	_finish_group(blk, grp)


## Worker: this tile's outdoor one-offs (town_odd.gd) in one merged group
## of their own (short draw range), their collision with the tile's bodies,
## their triggers (town frame) in blk.odd for the manager.
func _oddities(res: Dictionary, blk: Dictionary, defs: Array, gy: Callable) -> void:
	var t0 = Time.get_ticks_usec()
	var grp = _new_group(blk, "odd_" + str(blk.id), 0.0)
	grp.b.visibility_end = ODD_DRAW * Graphics.detail()
	grp.b.jitter = 0.0
	var list = []
	for def in defs:
		var a = Odd.resolve(def, res.geo, gy, blk.props)
		if a.is_empty():
			push_warning("town: one-off %s: no place for it" % str(def.id))
			continue
		var xf: Transform3D = a.xf
		var x = XB.new(grp.b, xf)
		x.collide_default = false
		var rng = RandomNumberGenerator.new()
		rng.seed = Finds.mix("odd:" + str(def.id))
		var t: Dictionary = Odd.build(str(def.id), {"x": x, "rng": rng, "def": def, "ground": a.ground})
		t.pos = xf * (t.pos as Vector3)
		if t.has("pts"):
			var pts = []
			for q in t.pts:
				pts.append(xf * (q as Vector3))
			t.pts = pts
		t["basis"] = xf.basis
		list.append(t)
		if bool(a.ground):
			res.clear.append(Vector4(xf.origin.x, xf.origin.y, xf.origin.z, maxf(2.5, float(a.cl) + 1.5)))
		res.finds.one = int(res.finds.one) + 1
	_finish_group(blk, grp)
	blk["odd"] = list
	res.stats["odd_ms"] = float(res.stats.get("odd_ms", 0.0)) + (Time.get_ticks_usec() - t0) / 1000.0


const BOX_WALLS := ["#c9b99a", "#a7a196", "#b5654a", "#d8d0bf", "#8f9a8c", "#c4a882", "#9a8f7d", "#d2b48c", "#7f8b94"]
const BOX_AWNINGS := ["#b8463c", "#3f7a5a", "#3d5f8c", "#c99a2e", "#6b4a7a", "#2f2f33"]
const BOX_BOARDS := ["#1f3b2c", "#5a1f1f", "#1f2c4a", "#2b2b2b", "#4a3a1f"]


func _box_poly(res: Dictionary, blk: Dictionary, grp: Dictionary, bx: Dictionary, fl: float, found: float) -> void:
	var poly: Array = bx.poly
	var n = poly.size()
	var hgt = float(bx.h)
	var rng = _rng(float(bx.u) * 13.0 + float(bx.v))
	var wall = Color(BOX_WALLS[rng.randi() % BOX_WALLS.size()])
	var trim = Color("#efe8d8")
	var dark = House.GLASS
	var x0 = XB.new(grp.b, Transform3D(Basis(), Vector3(0, fl - grp.y, 0)))
	x0.collide_default = false
	var far = XB.new(blk.far, Transform3D(Basis(), Vector3(0, fl, 0)))
	far.collide_default = false
	var units_by_edge = {}
	var plans: Array = res.shop_plans.get(bx.id, [])
	var us: Array = bx.get("units", [])
	for i in us.size():
		var k = int(us[i][0])
		if not units_by_edge.has(k):
			units_by_edge[k] = []
		units_by_edge[k].append([us[i], plans[i]])
	var j = 0
	for k in n:
		var a = Vector3(poly[k][0], 0, -poly[k][1])
		var c = Vector3(poly[(k + 1) % n][0], 0, -poly[(k + 1) % n][1])
		var L = a.distance_to(c)
		if L < 0.05:
			continue
		var dir = (c - a) / L
		var nrm = Vector3(-dir.z, 0, dir.x)     # outward (the outline runs counter-clockwise)
		var ef = Transform3D(Basis(dir, Vector3.UP, nrm), (a + c) * 0.5)
		var ex = x0.at(ef)
		ex.cube(-L * 0.5, L * 0.5, -found, 0.12, -0.3, 0.02, House.FOUND)
		var holes = []
		for pr in units_by_edge.get(k, []):
			if float(pr[1].depth) > 0.0:
				holes.append_array(pr[1].holes)
		if holes.is_empty():
			ex.cube(-L * 0.5, L * 0.5, 0.12, hgt, -0.3, 0.0, wall, true)
		else:
			ex.wall_x(-0.15, -L * 0.5, L * 0.5, 0.12, hgt, 0.3, holes, wall, true)
		ex.cube(-L * 0.5, L * 0.5, hgt, hgt + 0.6, -0.3, 0.0, wall, true)            # parapet
		ex.cube(-L * 0.5 - 0.02, L * 0.5 + 0.02, hgt + 0.6, hgt + 0.72, -0.36, 0.06, trim, true)
		x0.cube(a.x - 0.18, a.x + 0.18, 0.0, hgt + 0.72, a.z - 0.18, a.z + 0.18, trim)
		far.at(ef).cube(-L * 0.5, L * 0.5, -1.0, hgt + 0.6, -0.3, 0.0, wall)
		if units_by_edge.has(k):
			for pr in units_by_edge[k]:
				_storefront(blk, grp, ex, L, pr[0], pr[1], hgt, j, rng, trim, dark, nrm, ef, fl)
				j += 1
		elif L >= 4.0:
			var nw = int(L / 5.0)
			for q in nw:
				var px = -L * 0.5 + L * (q + 0.5) / nw
				ex.cube(px - 0.6, px + 0.6, 1.2, 2.4, 0.0, 0.05, dark, false, "night" if rng.randf() < 0.4 else "solid")
	# Flat roof: the outline triangulated (and its collision).
	var p2 = PackedVector2Array()
	for p in poly:
		p2.append(Vector2(p[0], -p[1]))
	var tri = Geometry2D.triangulate_polygon(p2)
	var faces = PackedVector3Array()
	var roof = Color("#3f3d3b")
	for t in range(0, tri.size(), 3):
		var q0 = Vector3(p2[tri[t]].x, hgt, p2[tri[t]].y)
		var q1 = Vector3(p2[tri[t + 1]].x, hgt, p2[tri[t + 1]].y)
		var q2 = Vector3(p2[tri[t + 2]].x, hgt, p2[tri[t + 2]].y)
		if (q1 - q0).cross(q2 - q0).y < 0.0:
			var tmp = q1
			q1 = q2
			q2 = tmp
		grp.b.quad(x0.base * q0, x0.base * q1, x0.base * q2, x0.base * q2, roof)
		blk.far.quad(far.base * (q0 + Vector3(0, 0.6, 0)), far.base * (q1 + Vector3(0, 0.6, 0)), far.base * (q2 + Vector3(0, 0.6, 0)),
			far.base * (q2 + Vector3(0, 0.6, 0)), roof)
		faces.append_array([x0.base * q0, x0.base * q1, x0.base * q2])
	if faces.size() >= 3:
		var cs = CollisionShape3D.new()
		var shp = ConcavePolygonShape3D.new()
		shp.backface_collision = true
		shp.set_faces(faces)
		cs.shape = shp
		grp.body.add_child(cs)
	_clear_rect(res, Vector3(float(bx.u), fl, -float(bx.v)), Vector2(float(bx.w) * 0.5 + 2.0, float(bx.d) * 0.5 + 2.0), float(bx.a))


## One storefront on a street-side wall (edge frame ex: x along the wall,
## +z out of it): false front, pilasters, windows, door, awning, sign. u:
## its shop_kit.plan_box entry (depth > 0: a real shop behind it); ef: the
## edge frame in the town frame (y = 0), fl: the box's floor height.
func _storefront(blk: Dictionary, grp: Dictionary, ex, L: float, un: Array, u: Dictionary, hgt: float, j: int, rng: RandomNumberGenerator,
		trim: Color, dark: Color, nrm: Vector3, ef: Transform3D, fl: float) -> void:
	var u0 = -L * 0.5 + float(un[1]) * L
	var u1 = -L * 0.5 + float(un[2]) * L
	var lu = u1 - u0
	var cx = (u0 + u1) * 0.5
	var name = str(u.sign)
	var room = float(u.depth) > 0.0
	var col = Color(BOX_WALLS[(rng.randi() + j * 3) % BOX_WALLS.size()])
	var hu = hgt + [0.0, 0.7, 1.4, 0.35, 1.9][(j + rng.randi()) % 5]
	if room:
		ex.wall_x(0.035, u0 + 0.05, u1 - 0.05, 0.12, hu, 0.07, u.holes, col, false)
	else:
		ex.cube(u0 + 0.05, u1 - 0.05, 0.12, hu, 0.0, 0.07, col)
	if hu > hgt + 0.6:
		ex.cube(u0, u1, hgt + 0.6, hu, -0.3, 0.0, col, true)
	ex.cube(u0 + 0.02, u1 - 0.02, hu, hu + 0.16, -0.36, 0.16, trim, true)
	for px in [u0, u1]:
		ex.cube(px - 0.2, px + 0.2, 0.12, hu + 0.16, -0.05, 0.18, trim)
	var door_x = cx if lu < 5.5 else u0 + minf(1.6, lu * 0.25)
	var door_col = Color("#3a2a20")
	if room:
		# A real doorway (the leaf stands open inside: shop_kit.shell) with
		# its frame, and the shingle the OPEN / CLOSED sign hangs on
		# (features/townlife puts its label 17 cm in front of the door).
		for sx in [door_x - 0.6, door_x + 0.5]:
			ex.cube(sx, sx + 0.1, 0.12, 2.45, 0.0, 0.14, door_col)
		ex.cube(door_x - 0.6, door_x + 0.6, 2.45, 2.57, 0.0, 0.14, door_col)
		ex.cube(door_x - 0.42, door_x + 0.42, 1.2, 1.8, 0.115, 0.15, Color("#22262b"), true)
		for sx in [door_x - 0.36, door_x + 0.34]:
			ex.cube(sx, sx + 0.02, 1.8, 2.45, 0.125, 0.145, House.STEEL)
		for hi in range(1, u.holes.size()):
			var hh: Array = u.holes[hi]
			ex.cube(float(hh[0]) - 0.04, float(hh[1]) + 0.04, 0.45, 0.6, 0.07, 0.2, trim)
		var rf: Transform3D = Shop.shell(ex, u, hgt, trim)
		var txf = Transform3D(ef.basis, ef * rf.origin + Vector3(0, fl, 0))
		var W = float(u.x1) - float(u.x0)
		var H = Shop.room_h(hgt)
		var wins = []
		for hi in range(1, u.holes.size()):
			var hh: Array = u.holes[hi]
			wins.append([float(hh[0]) - rf.origin.x, float(hh[1]) - rf.origin.x, float(hh[2]) - rf.origin.y, float(hh[3]) - rf.origin.y])
		blk.interiors.append({"id": "s%d" % int(u.ord), "kind": "shop", "xf": txf, "inv": txf.affine_inverse(), "group": "",
			"shell": {"w": W, "d": float(u.depth), "h": H, "door": [door_x - rf.origin.x, 1.0, 2.33], "wins": wins},
			"plan": {"key": str(u.key), "theme": str(u.theme), "sign": name, "idx": int(u.ord), "oneoff": str(u.get("oneoff", ""))},
			"box": AABB(Vector3(-W * 0.5 - 0.05, -0.2, -float(u.depth) - 0.05), Vector3(W + 0.1, H + 0.3, float(u.depth) + 0.3)), "node": null})
	else:
		# A closed front: door and display windows painted on (dark glass, lit at night).
		ex.cube(door_x - 0.6, door_x + 0.6, 0.12, 2.45, 0.07, 0.12, door_col)
		ex.cube(door_x - 0.45, door_x + 0.45, 0.25, 2.3, 0.12, 0.13, dark, false, "night")
		for seg in [[u0 + 0.4, door_x - 0.75], [door_x + 0.75, u1 - 0.4]]:
			if seg[1] - seg[0] > 0.6:
				ex.cube(seg[0], seg[1], 0.6, 2.7, 0.07, 0.11, dark, false, "night")
				ex.cube(seg[0], seg[1], 0.45, 0.6, 0.07, 0.2, trim)
	ex.cube(u0 + 0.25, u1 - 0.25, 2.7, 2.86, 0.07, 0.16, trim)
	if hgt > 6.0:
		var nw = maxi(1, int(lu / 2.6))
		for q in nw:
			var wx = u0 + lu * (q + 0.5) / nw
			ex.cube(wx - 0.55, wx + 0.55, 4.2, 5.7, 0.07, 0.11, dark, false, "night" if rng.randf() < 0.5 else "solid")
	# The awning (solid: it used to be drawn only, the drone flew through it).
	var awn = Color(BOX_AWNINGS[(j * 2 + rng.randi()) % BOX_AWNINGS.size()])
	ex.box(Vector3(maxf(lu - 0.7, 0.8), 0.06, 1.5), Vector3(cx, 3.05, 0.82), awn, Vector3(-12, 0, 0), true)
	# Sign board with the business's name.
	if name != "":
		var wb = clampf(name.length() * 0.27 + 0.8, 1.6, lu - 0.7)
		var board = Color(BOX_BOARDS[(j + rng.randi()) % BOX_BOARDS.size()])
		ex.cube(cx - wb * 0.5, cx + wb * 0.5, 3.35, 4.15, 0.07, 0.17, board)
		ex.cube(cx - wb * 0.5 - 0.05, cx + wb * 0.5 + 0.05, 3.3, 3.35, 0.07, 0.19, trim)
		var px_size = minf(0.0115, (wb - 0.3) / (name.length() * 25.0))
		blk.labels.append({"text": name.to_upper(), "pos": grp.root.position + ex.to_parent(Vector3(cx, 3.75, 0.185)),
			"rot": atan2(nrm.x, nrm.z), "pixel": px_size, "range": 150.0})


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
			c.visibility_range_begin = FAR_BEGIN * preload("res://graphics.gd").detail()
			c.visibility_range_begin_margin = 30.0
			c.visibility_range_end = FAR_END * preload("res://graphics.gd").detail()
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
		"post_white": 140.0, "post_steel": 110.0, "post_wood": 160.0, "mailbox": 120.0, "streetlight": 600.0, "hydrant": 100.0}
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
			var quad: PlaneMesh = Offthread.make(&"PlaneMesh")   # (worker: see offthread.gd)
			quad.size = Vector2(1, 1)
			var pm = _multimesh("light_pools", quad, pools, 330.0, false)
			pm.material_override = materials.pool
			node.add_child(pm)
	# Labels (mailbox names, street names, stop signs).
	for lb in blk.labels + props.labels:
		var l = Offthread.label()
		l.text = lb.text
		l.font_size = 40
		l.pixel_size = float(lb.get("pixel", 0.0028))
		l.outline_size = 0
		l.modulate = lb.get("color", Color(0.97, 0.97, 0.95))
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
		_add_body(blk, body)
	# Interior probes (warm ambient indoors instead of the blue sky).
	for pb in blk.probes:
		var aabb: AABB = pb.aabb
		var probe = ReflectionProbe.new()
		probe.size = aabb.size + Vector3(0.2, 0.4, 0.2)
		probe.transform = (pb.xf as Transform3D) * Transform3D(Basis(), aabb.get_center())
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
	# How far an interior of this block lies outside its tile (a long shop
	# block's far storefronts): _update_interiors looks that much further.
	var pad = 0.0
	for e in blk.interiors:
		var o: Vector3 = e.xf.origin
		var uv = Vector2(o.x, -o.z)
		var reach = maxf((e.box as AABB).size.x, (e.box as AABB).size.z)
		pad = maxf(pad, Vector2(clampf(uv.x, r.position.x, r.end.x), clampf(uv.y, r.position.y, r.end.y)).distance_to(uv) + reach)
	blk["int_pad"] = pad
	# Drop the builder references (not needed on the main thread).
	blk.erase("far")
	blk.erase("paint")
	blk.erase("groups")
	blk.erase("props")


static func _multimesh(name: String, mesh: Mesh, xfs: Array, range_end: float, shadow: bool) -> MultiMeshInstance3D:
	var mm = Offthread.multimesh()   # (worker: see offthread.gd)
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


func _trial(res: Dictionary, gy: Callable) -> void:
	var gates = []
	var path = 0.0
	var prev = null
	for rg in L.OSM.RINGS:
		var p = Vector3(rg[0], 0, -rg[1])
		p.y = gy.call(p) + rg[2]
		gates.append([p, 1.6])
		if prev != null:
			path += p.distance_to(prev)
		prev = p
	res.trial = {"name": "Sutherlin Loop", "difficulty": 2, "par": snappedf(path / 4.6 + 4.0, 0.5), "gates": gates, "rule_d": 0.3}
	# A dog walker on 1st Ave's sidewalk.
	var wk = L.OSM.WALKER
	var a = Vector3(wk[0][0], 0, -wk[0][1])
	var b = Vector3(wk[1][0], 0, -wk[1][1])
	a.y = gy.call(a)
	b.y = gy.call(b)
	res.people.append({"pos": a, "preset": "townsfolk", "seed": 61, "walk": [a, b], "block": L.tile_id(Vector2(wk[0][0], wk[0][1]))})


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
	finds_totals = r.get("finds", finds_totals)
	_clear_spheres = r.clear
	# The hoop line (town frame = this node's frame).
	trial = TrialScript.new()
	trial.setup(self, "town", r.trial)
	add_child(trial)
	# Ambient townsfolk with daily routines (features/townlife).
	var life = load("res://features/townlife/townlife.gd").new()
	life.name = "townlife"
	add_child(life)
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
	var got: Array = _finds_save().one if not (bl.get("odd", []) as Array).is_empty() else []
	for tr in bl.get("odd", []):
		_odd_all.append(_one_new(tr, bl.node.get_node_or_null("grp_odd_" + str(bl.id)), bl, null, str(tr.id) in got))
	stat_attach_max_usec = maxi(stat_attach_max_usec, Time.get_ticks_usec() - t0)


## A few main-thread chores a frame: collision bodies entering the tree,
## the parts of a streamed interior. Always one; more while they fit in
## about 3% of the frame (a quarter of a millisecond at 120 fps).
func _work_some(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	var budget = clampi(int(delta * 30000.0), 250, 1500)
	while not _work_q.is_empty():
		var w: Array = _work_q.pop_front()
		var t1 = Time.get_ticks_usec()
		(w[1] as Callable).call()
		var us = Time.get_ticks_usec() - t1
		var st: Array = stat_work.get(w[0], [0, 0, 0])
		stat_work[w[0]] = [int(st[0]) + 1, int(st[1]) + us, maxi(int(st[2]), us)]
		if w[0] == "body":
			stat_body_max_usec = maxi(stat_body_max_usec, us)
		else:
			stat_interior_max_usec = maxi(stat_interior_max_usec, us)
		if Time.get_ticks_usec() - t0 > budget:
			break


func _body_in(bl: Dictionary, b: Node) -> void:
	if not bl.body_in or not is_instance_valid(b) or b.is_inside_tree():
		return
	var t0 = Time.get_ticks_usec()
	add_child(b)
	b.position.y += bl.dy
	var us = Time.get_ticks_usec() - t0
	if us > int(stats.get("body_worst_usec", 0)):
		stats["body_worst_usec"] = us
		stats["body_worst"] = "%s (%d shapes)" % [b.name, b.get_child_count()]


## True once every collision body of the block is in the tree.
func _bodies_ready(bl: Dictionary) -> bool:
	if not bl.body_in:
		return false
	for b in bl.bodies:
		if not b.is_inside_tree():
			return false
	return true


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
	var bb = L.bounds()
	var far = Vector2(clampf(luv.x, bb.position.x, bb.end.x), clampf(luv.y, bb.position.y, bb.end.y)).distance_to(luv) > 420.0
	if far and _clear_handed and not _any_body_in():
		_near_gaps.clear()
		return
	var body_next = null          # the nearest block still without collision
	var body_d = BODY_IN
	for bl in blocks:
		var r: Rect2 = bl.rect
		var cx = clampf(luv.x, r.position.x, r.end.x)
		var cy = clampf(luv.y, r.position.y, r.end.y)
		var d = Vector2(cx, cy).distance_to(luv)
		bl["dist"] = d
		# Collision near the drone only (one block attach per tick).
		if not bl.body_in and d < body_d:
			body_d = d
			body_next = bl
		elif bl.body_in and d > BODY_OUT:
			for b in bl.bodies:
				if b.is_inside_tree():
					b.position.y -= bl.dy
					remove_child(b)
			bl.body_in = false
		if not bl.snapped and d < SNAP_RANGE:
			_try_snap(bl)
		if (bl.snapped or bl.snap_tries > 6) and not bl.spawned and d < SPAWN_RANGE:
			_spawn_items(bl)
		if (bl.snapped or bl.snap_tries > 6) and not bl.people_spawned and d < PEOPLE_RANGE:
			_spawn_people(bl)
	if body_next != null:
		# One block a tick, one body a frame (_work_some): a block's
		# collision is a few hundred shapes, too much for one frame.
		for b in body_next.bodies:
			_work_q.append(["body", _body_in.bind(body_next, b)])
		body_next.body_in = true
	_people_near = not far
	_update_interiors(lp)
	if not _safe_live.is_empty():
		_finds_tick()
	_odd_tick(lp)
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
		var hp = (hi.inv as Transform3D) * (lp - Vector3(0, _block_dy_for_house(hi), 0))
		var inside = (hi.interior as AABB).grow(-0.1).has_point(hp)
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


# --- Interiors on demand ----------------------------------------------------------------

## Every house has real openings (house_kit _open_walls) but collides as one
## box until the drone comes within INTERIOR_IN: then its real walls (with
## the door and window holes), floor, ceiling and the household's rooms and
## furniture are built (one building at a time, the nearest, on a worker
## thread) and the box is switched off; beyond INTERIOR_OUT the interior is
## freed again. Shops (shop_kit.gd) collide through their real walls all
## the time: only their furniture is streamed. At most INTERIOR_LIVE
## interiors exist at once (the nearest).
func _update_interiors(lp: Vector3) -> void:
	if _interior_task >= 0 and WorkerThreadPool.is_task_completed(_interior_task):
		WorkerThreadPool.wait_for_task_completion(_interior_task)
		_interior_task = -1
		_attach_interior(_interior_job, lp)
		_interior_job = null
	var far_d = -1.0
	var far_i = -1
	for i in range(_interiors_live.size() - 1, -1, -1):
		var e = _interiors_live[i]
		var bl: Dictionary = e.blk
		var dl = _interior_dist(e, lp - Vector3(0, bl.dy, 0))
		if not bl.body_in or dl > INTERIOR_OUT:
			_free_interior(e)
			_interiors_live.remove_at(i)
			if far_i > i:
				far_i -= 1
		elif dl > far_d:
			far_d = dl
			far_i = i
	var best = null
	var bd = INTERIOR_IN
	for bl in blocks:
		if not bl.body_in or float(bl.get("dist", INF)) > INTERIOR_IN + float(bl.get("int_pad", 0.0)) or bl.interiors.is_empty() or not _bodies_ready(bl):
			continue
		var q = lp - Vector3(0, bl.dy, 0)
		for e in bl.interiors:
			if e.node != null or e.get("pending", false):
				continue
			var d = _interior_dist(e, q)
			if d < bd:
				bd = d
				best = [bl, e]
	if best != null and _interior_task < 0:
		if _interiors_live.size() >= int(Graphics.pick(INTERIOR_LIVE)):
			# Full: the farthest makes way, if it is clearly farther than this one.
			if far_i < 0 or far_d < bd + 3.0:
				return
			_free_interior(_interiors_live[far_i])
			_interiors_live.remove_at(far_i)
		best[1]["pending"] = true
		_interior_job = {"bl": best[0], "e": best[1], "node": null, "info": {}, "parts": [], "usec": 0}
		if threaded:
			_interior_task = WorkerThreadPool.add_task(_build_interior.bind(_interior_job), false, "town interior")
		else:
			_build_interior(_interior_job)
			_attach_interior(_interior_job, lp)
			_interior_job = null


## Distance from a town-frame point to an interior's box (0 inside): a
## 50 m storefront is "near" all along it, not only at its middle.
func _interior_dist(e: Dictionary, q: Vector3) -> float:
	var l: Vector3 = (e.inv as Transform3D) * q
	var b: AABB = e.box
	return l.distance_to(l.clamp(b.position, b.end))


## Worker: the interior's nodes, off-tree.
func _build_interior(job: Dictionary) -> void:
	var t0 = Time.get_ticks_usec()
	var e: Dictionary = job.e
	var node = Node3D.new()
	node.name = "interior_" + str(e.id)
	node.transform = e.xf
	var body = StaticBody3D.new()
	body.name = "walls"
	node.add_child(body)
	var b = Builder.new(node, body, hash(str(e.id)) + 11)
	b.visibility_end = INTERIOR_DRAW * Graphics.detail()
	House.kinds(b)
	var info: Dictionary
	if str(e.get("kind", "house")) == "shop":
		var od = Finds.oneoff_def(str(e.plan.oneoff)) if str(e.plan.oneoff) != "" else {}
		info = Shop.furnish(XB.new(b, Transform3D.IDENTITY), e.plan, e.shell, {"stash": Finds.shop_stash(str(e.plan.key)), "oneoff": od})
	else:
		info = House.interior(XB.new(b, Transform3D.IDENTITY), e.plan, e.shell,
			{"stash": Finds.house_stash(str(e.plan.lot), str(e.plan.kit)), "oneoff": Finds.oneoff_at(str(e.plan.lot))})
	b.finish()
	for c in node.get_children():
		if c is MeshInstance3D and c.name == "mesh_lamp":
			c.mesh.surface_set_material(0, materials.lamp)
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif c is MeshInstance3D and c.name == "mesh_solid":
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # (indoors: nothing to cast on)
	# A warm lamp or two, so that the rooms read (no shadows).
	var lights: Array = info.get("lights", [])
	for k in mini(lights.size(), int(Graphics.pick([1, 2, 3, 3]))):
		var l = OmniLight3D.new()
		l.position = lights[lights.size() - 1 - k]
		l.light_color = Color(1.0, 0.9, 0.74)
		l.omni_range = 6.5
		l.light_energy = 0.75
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 30.0
		l.distance_fade_length = 8.0
		node.add_child(l)
	# The collision body and the breakables go in on later frames
	# (_attach_interior): take them off the node again.
	node.remove_child(body)
	var parts = [body]
	parts.append_array(_split_breakables(node, info))
	job.parts = parts
	job.info = info
	job.node = node
	job.usec = Time.get_ticks_usec() - t0


## Worker: the interior's one set of breakables (features/wanted: about 30
## microseconds a prop when it enters the tree) as several sets of about
## BREAK_CHUNK, detached. Each kind of prop stays in one set where it can,
## so the split costs no draw calls (a set draws one MultiMesh per kind).
func _split_breakables(node: Node3D, info: Dictionary) -> Array:
	var set = node.get_node_or_null("breakables")
	if set == null:
		return []
	node.remove_child(set)
	var items: Array = set.items
	if items.size() <= BREAK_CHUNK + 3:
		return [set]
	var by_kind = {}
	for it in items:
		var key = "%s:%d" % [str(it.kind), int(it.variant)]
		if not by_kind.has(key):
			by_kind[key] = []
		by_kind[key].append(it)
	var groups: Array = []
	for key in by_kind:
		var list: Array = by_kind[key]
		while list.size() > BREAK_CHUNK + 4:
			groups.append(list.slice(0, BREAK_CHUNK))
			list = list.slice(BREAK_CHUNK)
		groups.append(list)
	groups.sort_custom(func(a, b): return a.size() > b.size())
	var bins: Array = []
	for i in ceili(items.size() / float(BREAK_CHUNK)):
		bins.append([])
	for g in groups:
		var best = 0
		for i in bins.size():
			if bins[i].size() < bins[best].size():
				best = i
		bins[best].append_array(g)
	var want = null
	var st: Dictionary = info.get("stash", {})
	if int(st.get("picture", -1)) >= 0 and int(st.picture) < items.size():
		want = items[int(st.picture)]
	var sets: Array = []
	for b in bins:
		if b.is_empty():
			continue
		var s2 = StaticBody3D.new()
		s2.set_script(Breakable)
		s2.name = "breakables_%d" % sets.size()
		s2.items = b
		sets.append(s2)
		if want != null:
			for i in b.size():
				if is_same(b[i], want):
					st["set"] = s2
					st["picture"] = i
	set.free()
	return sets


## Main thread: hang a finished interior in (or drop it if the drone left),
## a part a frame (_work_some): the meshes and lamps, the wall and furniture
## collision (then the house's coarse box goes off), the breakables, the
## stash and the secret.
func _attach_interior(job: Dictionary, lp: Vector3) -> void:
	var e: Dictionary = job.e
	var bl: Dictionary = job.bl
	e.pending = false
	var node: Node3D = job.node
	if node == null:
		return
	if not bl.body_in or _interior_dist(e, lp - Vector3(0, bl.dy, 0)) > INTERIOR_OUT:
		node.free()
		for c in job.parts:
			c.free()
		return
	e.node = node
	e["blk"] = bl
	e["info"] = job.info
	e["parts"] = job.parts
	_interiors_live.append(e)
	_work_q.append(["interior_mesh", _interior_part.bind(e, node, null)])
	for c in job.parts:
		_work_q.append(["interior_walls" if c == job.parts[0] else "interior_breakables", _interior_part.bind(e, node, c)])
	_work_q.append(["interior_finds", _interior_part.bind(e, node, self)])
	stat_interiors_built += 1
	stat_interior_worker_usec = maxi(stat_interior_worker_usec, int(job.usec))
	stats["interior_worker_usec"] = int(stats.get("interior_worker_usec", 0)) + int(job.usec)


## One part of a streamed interior entering the tree. part: null = the
## node itself, self = the finds, else a detached child (walls first).
func _interior_part(e: Dictionary, node, part) -> void:
	if not is_instance_valid(node) or e.node != node or (part != null and not is_instance_valid(part)):
		return          # freed again meanwhile (_free_interior frees the parts)
	if part == null:
		(e.blk as Dictionary).node.add_child(node)
	elif part is Node and part == self:
		e.erase("parts")
		_finds_attach(e)
	else:
		node.add_child(part)
		(e.parts as Array).erase(part)
		if part.name == "walls":
			var cs = _coarse_shape(e.blk, e)
			if cs != null:
				cs.disabled = true
			e["walls_in"] = true


## True when the interior is all there (walls, breakables, finds).
func interior_ready(e: Dictionary) -> bool:
	return e.get("node") != null and is_instance_valid(e.node) and e.node.is_inside_tree() and not e.has("parts")


func _free_interior(e: Dictionary) -> void:
	if e.node != null and is_instance_valid(e.node):
		if e.node.is_inside_tree():
			e.node.queue_free()
		else:
			e.node.free()
	for c in e.get("parts", []):
		if is_instance_valid(c):
			c.free()
	e.erase("parts")
	e.erase("walls_in")
	e.node = null
	e.erase("stash_node")
	_safe_live.erase(e)
	for i in range(_one_live.size() - 1, -1, -1):
		if _one_live[i].e == e:
			_one_live.remove_at(i)
	var cs = _coarse_shape(e.blk, e)
	if cs != null:
		cs.disabled = false


func _coarse_shape(bl: Dictionary, e: Dictionary) -> CollisionShape3D:
	if str(e.group) == "":
		return null
	for b in bl.bodies:
		if b.name == e.group:
			return b.get_node_or_null("hc_" + str(e.id)) as CollisionShape3D
	return null


# --- Finds: stashes and one-off secrets (town_finds.gd) ---------------------------------

func _finds_save() -> Dictionary:
	return Finds.save_of(drone.inventory)


## Counts for other features (completion, achievements).
func finds_summary() -> Dictionary:
	var out = {"ready": state == "ready", "found": 0, "total": 0, "stashes_found": 0,
		"stashes_total": int(finds_totals.house) + int(finds_totals.shop), "oneoffs_found": 0, "oneoffs_total": int(finds_totals.one),
		"oneoffs": [], "sets_found": 0, "sets_total": Finds.SETS.size()}
	out.total = out.stashes_total + out.oneoffs_total
	if not is_instance_valid(drone) or not (drone.get("inventory") is Dictionary):
		return out
	var t = _finds_save()
	out.stashes_found = Finds.bit_count(str(t.h)) + Finds.bit_count(str(t.s))
	out.oneoffs = (t.one as Array).duplicate()
	out.oneoffs_found = out.oneoffs.size()
	out.sets_found = (t.sets as Array).size()
	out.found = out.stashes_found + out.oneoffs_found
	return out


func _stash_taken(e: Dictionary) -> bool:
	var t = _finds_save()
	return Finds.bit_get(str(t.s if str(e.kind) == "shop" else t.h), int(e.plan.idx))


## A fresh interior: its stash (if still there) and its one-off secret.
func _finds_attach(e: Dictionary) -> void:
	var info: Dictionary = e.info
	var st: Dictionary = info.get("stash", {})
	if not st.is_empty() and not _stash_taken(e):
		var a = Area3D.new()
		a.name = "stash"
		a.collision_layer = 0
		a.collision_mask = 0xFFFFFFFF
		var cs = CollisionShape3D.new()
		cs.shape = _stash_shape()
		a.add_child(cs)
		var mi = MeshInstance3D.new()
		mi.mesh = _stash_mesh("jar" if str(st.spot) in ["jar", "till"] else ("box" if str(st.spot) in ["attic", "backroom"] else "tin"))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 45.0
		mi.position.y = -0.1
		a.add_child(mi)
		a.position = st.pos
		e.node.add_child(a)
		a.body_entered.connect(_on_stash_body.bind(e))
		e["stash_node"] = a
		if int(st.get("picture", -1)) >= 0:
			# In the wall safe: only once the picture in front of it is broken.
			a.monitoring = false
			_safe_live.append(e)
	var tr: Dictionary = info.get("oneoff", {})
	if not tr.is_empty():
		var o = _one_new(tr, e.node, e.blk, e, str(tr.id) in (_finds_save().one as Array))
		_one_live.append(o)
		_one_enter(o)


static var _stash_meshes := {}
static var _stash_sphere: SphereShape3D = null


static func _stash_shape() -> SphereShape3D:
	if _stash_sphere == null:
		_stash_sphere = SphereShape3D.new()
		_stash_sphere.radius = 0.24
	return _stash_sphere


## The pick-up's look: a jar of crystals, a coin tin, a taped-up box (one
## small shared mesh each, a bright unshaded material: easy to spot).
static func _stash_mesh(kind: String) -> Mesh:
	if _stash_meshes.has(kind):
		return _stash_meshes[kind]
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var T = func(x, y, z): return Transform3D(Basis(), Vector3(x, y, z))
	var gem = Color(0.55, 0.95, 1.0)
	match kind:
		"jar":
			Breakable._prim(st, Breakable._cyl(0.07, 0.07, 0.02), T.call(0, 0.01, 0), Color(0.75, 0.85, 0.9))
			for k in 5:
				var a = k * TAU / 5.0
				Breakable._prim(st, Breakable._bx(Vector3(0.035, 0.07 + (k % 3) * 0.03, 0.035)),
					Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), a), Vector3(cos(a) * 0.03, 0.07, sin(a) * 0.03)), gem if k % 2 else Color(0.75, 0.6, 1.0))
			Breakable._prim(st, Breakable._cyl(0.075, 0.075, 0.025), T.call(0, 0.165, 0), Color(0.85, 0.7, 0.3))
			for k in 6:
				var a = k * TAU / 6.0
				Breakable._prim(st, Breakable._bx(Vector3(0.006, 0.15, 0.03)), Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * 0.07, 0.09, sin(a) * 0.07)), Color(0.8, 0.92, 0.96))
		"box":
			Breakable._prim(st, Breakable._bx(Vector3(0.24, 0.16, 0.18)), T.call(0, 0.08, 0), Color(0.72, 0.55, 0.34))
			Breakable._prim(st, Breakable._bx(Vector3(0.245, 0.02, 0.05)), T.call(0, 0.155, 0), Color(0.85, 0.8, 0.6))
			Breakable._prim(st, Breakable._bx(Vector3(0.05, 0.08, 0.05)), Transform3D(Basis(Vector3(0.4, 1, 0.3).normalized(), 0.6), Vector3(0.03, 0.2, 0.0)), gem)
		_:
			Breakable._prim(st, Breakable._cyl(0.09, 0.09, 0.07), T.call(0, 0.035, 0), Color(0.75, 0.2, 0.2))
			Breakable._prim(st, Breakable._cyl(0.093, 0.093, 0.015), T.call(0, 0.07, 0), Color(0.9, 0.78, 0.3))
			Breakable._prim(st, Breakable._bx(Vector3(0.04, 0.06, 0.04)), Transform3D(Basis(Vector3(0.3, 1, 0.5).normalized(), 0.8), Vector3(0.0, 0.11, 0.0)), gem)
	var m: ArrayMesh = st.commit()
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.surface_set_material(0, mat)
	_stash_meshes[kind] = m
	return m


func _on_stash_body(body, e: Dictionary) -> void:
	if body != drone or not e.has("stash_node") or drone.get("dead"):
		return
	if _stash_taken(e):
		return
	var shop = str(e.kind) == "shop"
	var def = Finds.shop_stash(str(e.plan.key)) if shop else Finds.house_stash(str(e.plan.lot), str(e.plan.kit))
	var t = _finds_save()
	if shop:
		t.s = Finds.bit_set(str(t.s), int(e.plan.idx))
	else:
		t.h = Finds.bit_set(str(t.h), int(e.plan.idx))
	var pay = int(def.get("value", 5))
	_pay(pay)
	_save()
	sound("pickup")
	var sum = finds_summary()
	var where = str(e.plan.sign) if shop else "the %s house" % _family(str(e.plan.lot))
	if shop and where == "":
		where = "the shop"
	toast("STASH: %s in %s. +%d crystals  (%d/%d town stashes)" % [str(Finds.STASH_TEXT.get(str(e.info.stash.spot), "a little treasure")), where, pay,
		sum.stashes_found, sum.stashes_total], 3.5)
	var a = e.stash_node
	e.erase("stash_node")
	_safe_live.erase(e)
	if is_instance_valid(a):
		a.queue_free()
	get_tree().call_group("achievements", "on_town_find", "stash", str(e.id), sum)


## A one-off's run-time entry. root: the node its moving parts and targets
## hang under (its frame is the trigger's frame); e: its interior (null
## outdoors).
func _one_new(tr: Dictionary, root, bl: Dictionary, e, found: bool) -> Dictionary:
	return {"e": e, "t": tr, "def": Finds.oneoff_def(str(tr.id)), "found": found, "hinted": false, "next": 0, "seq": [], "hold": 0.0,
		"last": 0.0, "cool": 0.0, "root": root, "blk": bl, "ok": true, "live": false, "hits": 0, "seen": {}, "targets": [], "held": false}


func _one_node(o: Dictionary, nm: String) -> Node:
	if nm == "" or o.root == null or not is_instance_valid(o.root):
		return null
	return (o.root as Node).get_node_or_null(nm)


func _one_anim(o: Dictionary, on: bool) -> void:
	var n = _one_node(o, str(o.t.get("anim", "")))
	if n != null and n.has_method("set_active"):
		n.set_active(on)


func _one_show(o: Dictionary, key: String, on: bool) -> void:
	for nm in o.t.get(key, []):
		var n = _one_node(o, str(nm))
		if n != null and n.has_method("set_shown"):
			n.set_shown(on)


## Is the one-off's condition met (after dark, in the rain, after another
## find or a whole set)?
func _one_cond(o: Dictionary) -> bool:
	var def: Dictionary = o.def
	match str(def.get("when", "")):
		"night":
			if world == null or world.get("daylight") == null or float(world.get("daylight")) > 0.35:
				return false
		"rain":
			if _weather == null or not is_instance_valid(_weather):
				_weather = get_tree().get_first_node_in_group("weather")
			if _weather == null or float(_weather.get("precip_world") if _weather.get("precip_world") != null else 0.0) < 0.08:
				return false
	var pcf = str(def.get("pc", ""))
	if pcf != "":
		var pcs = drone.inventory.get("pc") if drone != null and is_instance_valid(drone) and drone.get("inventory") is Dictionary else null
		if not (pcs is Dictionary) or not (pcs.get("flags") is Array) or not (pcf in pcs.flags):
			return false
	var after = str(def.get("after", ""))
	if after != "":
		var t = _finds_save()
		if after.begins_with("set:"):
			for m in Finds.set_members(after.substr(4)):
				if not (m in t.one):
					return false
		elif not (after in t.one):
			return false
	return true


## The one-off's look for its state: what only shows when its condition is
## met, what a find switches on and off.
func _one_apply(o: Dictionary) -> void:
	var tr: Dictionary = o.t
	_one_show(o, "cond_node", bool(o.ok))
	if o.found:
		_one_show(o, "show_found", true)
		_one_show(o, "paint_nodes", true)
		_one_show(o, "hide_found", false)
		for nm in tr.get("spin_found", []):
			var n = _one_node(o, str(nm))
			if n != null:
				n.set_active(true)
		if str(tr.get("anim_when", "")) == "found":
			_one_anim(o, true)


## The one-off comes into range: its state, and the bodies its tool hits.
func _one_enter(o: Dictionary) -> void:
	o.live = true
	o.ok = _one_cond(o)
	_one_apply(o)
	if o.found or not (o.targets as Array).is_empty() or o.root == null or not is_instance_valid(o.root):
		return
	var tr: Dictionary = o.t
	var type = str(tr.type)
	var bs: Basis = tr.get("basis", Basis())
	match type:
		"shoot", "paint":
			var pts: Array = tr.pts
			for i in pts.size():
				var shape: Shape3D
				if tr.has("box"):
					shape = BoxShape3D.new()
					shape.size = tr.box
				else:
					shape = SphereShape3D.new()
					shape.radius = float(tr.get("sr", 0.4))
				o.targets.append(Target.make(o.root, "shot" if type == "shoot" else "paint", Transform3D(bs, pts[i]), shape, _one_event.bind(o), i))
		"shock":
			var sh = SphereShape3D.new()
			sh.radius = 0.3
			o.targets.append(Target.make(o.root, "shock", Transform3D(bs, tr.pos), sh, _one_event.bind(o), 0))
		"grab":
			var sh = SphereShape3D.new()
			sh.radius = 0.3
			var b = Target.make(o.root, "grab", Transform3D(Basis(), tr.pts[0]), sh, _one_event.bind(o), 0)
			b.set_meta("claw_mass", float(tr.get("mass", 0.05)))
			o.targets.append(b)


func _one_leave(o: Dictionary) -> void:
	o.live = false
	if str(o.t.get("anim_when", "")) == "near":
		_one_anim(o, false)


func _one_drop_targets(o: Dictionary) -> void:
	for b in o.targets:
		if is_instance_valid(b):
			b.queue_free()
	o.targets = []


## A round, a paintball, a shock pulse or the claw reached one of the
## one-off's targets (find_target.gd).
func _one_event(kind: String, idx: int, value, o: Dictionary) -> void:
	if o.found or not o.ok or not is_instance_valid(drone) or drone.get("dead"):
		return
	var tr: Dictionary = o.t
	match str(tr.type) + "/" + kind:
		"shoot/shot", "paint/paint":
			var pts: Array = tr.pts
			var need = int(tr.get("hits", pts.size()))
			if pts.size() > 1:
				if o.seen.has(idx):
					return
				o.seen[idx] = true
			o.hits = int(o.hits) + 1
			var nodes: Array = tr.get("paint_nodes", [])
			var k = idx if pts.size() > 1 else int(o.hits) - 1
			if k < nodes.size():
				var n = _one_node(o, str(nodes[k]))
				if n != null:
					n.set_shown(true)
			if int(o.hits) >= need:
				_one_found(o)
			else:
				sound("gate")
				toast("%d / %d" % [int(o.hits), need], 1.2)
		"shock/shock":
			if float(value) >= 0.12:
				_one_found(o)
		"grab/grab":
			o.held = true
			if str(tr.get("carry_text", "")) != "":
				toast(str(tr.carry_text), 3.0)
		"grab/drop":
			o.held = false
			o.cool = 0.4          # (checked a moment later, where it came to rest)


func _one_found(o: Dictionary) -> void:
	if o.found:
		return
	o.found = true
	var t = _finds_save()
	var id = str(o.t.id)
	var def: Dictionary = o.def
	if not (id in t.one):
		t.one.append(id)
	var pay = Finds.reward_of(def)
	_pay(pay)
	var extra = ""
	var sk = str(def.get("set", ""))
	if sk != "" and Finds.SETS.has(sk):
		var mem: Array = Finds.set_members(sk)
		var have = 0
		for m in mem:
			if m in t.one:
				have += 1
		var sd: Dictionary = Finds.SETS[sk]
		if have >= mem.size() and not (sk in t.sets):
			t.sets.append(sk)
			_pay(int(sd.reward))
			extra = "\nSET COMPLETE: %s  +%d crystals\n%s" % [str(sd.name), int(sd.reward), str(sd.text)]
		else:
			extra = "\n%s: %d/%d" % [str(sd.name), have, mem.size()]
	_save()
	sound("gap" if extra.find("SET COMPLETE") < 0 else "finish")
	var sum = finds_summary()
	toast("ODDITY: %s\n%s  +%d crystals%s\nSutherlin oddities %d/%d" % [str(def.get("name", id)), str(def.get("text", "")), pay, extra,
		sum.oneoffs_found, sum.oneoffs_total], 7.0 if extra.find("SET COMPLETE") >= 0 else 6.0)
	_one_apply(o)
	_one_drop_targets(o)
	if float(o.t.get("kick_up", 0.0)) > 0.0 and "linear_velocity" in drone:
		drone.linear_velocity += Vector3(0, float(o.t.kick_up), 0)
	_spark_at = null
	get_tree().call_group("achievements", "on_town_find", "oneoff", id, sum)
	if extra.find("SET COMPLETE") >= 0:
		get_tree().call_group("achievements", "on_town_find", "set", sk, sum)
	# What only shows after this one (the next link of a chain) may be in range.
	for o2 in _one_live + _odd_near:
		if not o2.found and str(o2.def.get("after", "")) != "":
			o2.ok = _one_cond(o2)
			_one_apply(o2)


## Outdoor one-offs near the drone (tick): which run, their conditions, and
## the faint sparkle over the nearest plain one still to find.
func _odd_tick(lp: Vector3) -> void:
	# Which are in range: once a second is plenty (60 m at whoop speed).
	_odd_scan -= 1
	if _odd_scan <= 0:
		_odd_scan = 4
		for o in _odd_all:
			var bl: Dictionary = o.blk
			var near = float(bl.get("dist", INF)) < ODD_RANGE + 20.0 and (lp - Vector3(0, bl.dy, 0)).distance_to(o.t.pos) < float(o.t.get("reach", ODD_RANGE))
			if near and not o.live:
				_odd_near.append(o)
				_one_enter(o)
			elif not near and o.live:
				_odd_near.erase(o)
				_one_leave(o)
	if _odd_near.is_empty() and _one_live.is_empty():
		_spark_at = null
		return
	var best = null
	var bd = SPARK_RANGE
	for o in _odd_near + _one_live:
		var ok = _one_cond(o) if not o.found else bool(o.ok)
		if ok != bool(o.ok):
			o.ok = ok
			_one_apply(o)
		if o.found or not ok or bool(o.def.get("hard", false)):
			continue
		var w = _one_town_pos(o)
		var d = w.distance_to(lp)
		if d < bd and d > float(o.t.r) * 0.6:
			bd = d
			best = w
	_spark_at = best


## The trigger's middle in the town frame.
func _one_town_pos(o: Dictionary) -> Vector3:
	var p: Vector3 = o.t.pos
	if o.e != null:
		p = (o.e.xf as Transform3D) * p
	return p + Vector3(0, float(o.blk.get("dy", 0.0)), 0)


## A faint twinkle a little above an unfound one-off close by (one shared
## quad for the whole town).
func _spark_step(delta: float) -> void:
	if _spark == null:
		_spark = MeshInstance3D.new()
		_spark.name = "oddity_sparkle"
		var q = QuadMesh.new()
		q.size = Vector2(0.16, 0.16)
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_color = Color(1.0, 0.92, 0.6, 0.0)
		q.material = m
		_spark.mesh = q
		_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_spark.visibility_range_end = SPARK_RANGE + 3.0
		add_child(_spark)
	_spark_t += delta
	if _spark_at == null:
		_spark.visible = false
		return
	_spark.visible = true
	_spark.position = (_spark_at as Vector3) + Vector3(0, 0.3 + sin(_spark_t * 1.7) * 0.06, 0)
	var tw = maxf(0.0, sin(_spark_t * 3.1)) * maxf(0.0, sin(_spark_t * 0.9 + 1.0))
	(_spark.mesh.material as StandardMaterial3D).albedo_color.a = 0.12 + 0.5 * tw
	_spark.rotation.z = _spark_t * 0.8
	_spark.scale = Vector3.ONE * (0.7 + 0.6 * tw)


## One physics step of one one-off. q: the drone in the trigger's frame
## (its building indoors, the town outdoors); inside: in its building.
func _one_step(o: Dictionary, q: Vector3, inside: bool, delta: float) -> void:
	var tr: Dictionary = o.t
	var d = q.distance_to(tr.pos)
	var near = inside and d < float(tr.r)
	var type = str(tr.type)
	if str(tr.get("anim_when", "")) == "near":
		_one_anim(o, inside and d < float(tr.r) + 2.5 and (bool(o.ok) or bool(o.found)))
	if o.found:
		if bool(tr.get("repeat", false)) and type == "bump":
			o.cool = maxf(0.0, float(o.cool) - delta)
			if near and float(o.cool) <= 0.0 and drone.linear_velocity.length() >= float(tr.get("speed", 1.0)):
				o.cool = 1.5
				var n = _one_node(o, str(tr.get("anim", "")))
				if n != null:
					n.kick(3.0)
				sound("gap")
		return
	if inside and not o.hinted and d < float(tr.get("hint_r", float(tr.r) + 1.5)) and str(o.def.get("hint", "")) != "":
		o.hinted = true
		toast(str(o.def.hint), 4.5 if bool(o.def.get("hard", false)) else 3.5)
	if not o.ok:
		return
	var speed: float = drone.linear_velocity.length() if "linear_velocity" in drone else 0.0
	match type:
		"near":
			if near:
				_one_found(o)
		"hover":
			var still = speed <= float(tr.get("still", 99.0))
			o.hold = (float(o.hold) + delta) if (near and still) else 0.0
			if float(o.hold) >= float(tr.get("hold", 2.0)):
				_one_found(o)
		"land":
			# Set down on it and stay put.
			o.hold = (float(o.hold) + delta) if (near and speed < 0.35) else 0.0
			if float(o.hold) >= float(tr.get("hold", 2.0)):
				_one_found(o)
		"bump", "smash":
			if near and speed >= float(tr.get("speed", 1.0)):
				if str(tr.get("anim_when", "")) == "bump":
					var n = _one_node(o, str(tr.get("anim", "")))
					if n != null:
						n.kick(3.0)
				o.cool = 1.5
				_one_found(o)
		"break":
			var it = tr.get("brk")
			if it is Dictionary and bool((it as Dictionary).get("broken", false)):
				_one_found(o)
		"swat":
			o.cool = maxf(0.0, float(o.cool) - delta)
			if near and float(o.cool) <= 0.0:
				o.cool = 1.5
				var away = (q - (tr.pos as Vector3))
				away.y = 0.0
				away = away.normalized() if away.length() > 0.01 else Vector3(0, 0, 1)
				if o.e != null:
					away = (o.e.xf as Transform3D).basis * away
				if "linear_velocity" in drone:
					drone.linear_velocity = xform.basis * (away * 3.0) + Vector3(0, 1.2, 0)
				sound("gap")
				_one_found(o)
		"gates", "seq":
			var pts: Array = tr.pts
			if float(o.last) > 0.0:
				o.last = float(o.last) - delta
				if float(o.last) <= 0.0:
					o.next = 0
					o.rev = false
			if not inside:
				return
			var pr = float(tr.get("pr", 0.3))
			var n = pts.size()
			var i = int(o.next)
			# (A two-ended thing can be flown from either end.)
			if i == 0 and n > 1 and bool(tr.get("any_order", false)):
				o["rev"] = q.distance_to(pts[n - 1]) < pr
			var want: Vector3 = pts[(n - 1 - i) if bool(o.get("rev", false)) else i]
			if q.distance_to(want) < pr:
				if speed < float(tr.get("speed", 0.0)):
					if float(o.cool) <= 0.0:
						o.cool = 2.0
						toast("Faster!", 1.2)
				else:
					o.next = i + 1
					o.last = float(tr.get("time", 12.0))
					if i + 1 >= n:
						_one_found(o)
					elif n > 1:
						sound("gate")
						toast("%d/%d" % [i + 1, n], 1.2)
			elif type == "seq" and bool(tr.get("strict", false)) and i > 0:
				for k in n:
					if k != i and k != i - 1 and q.distance_to(pts[k]) < pr:
						o.next = 0
						o.last = 0.0
						sound("fail")
						toast("Wrong one. From the start!", 1.5)
						break
			o.cool = maxf(0.0, float(o.cool) - delta)
		"all":
			var pts: Array = tr.pts
			if float(o.last) > 0.0:
				o.last = float(o.last) - delta
				if float(o.last) <= 0.0:
					o.seen = {}
			if inside:
				for i in pts.size():
					if not o.seen.has(i) and q.distance_to(pts[i]) < float(tr.get("pr", 0.3)):
						o.seen[i] = true
						o.last = float(tr.get("time", 12.0))
						if o.seen.size() >= pts.size():
							_one_found(o)
						else:
							sound("gate")
							toast("%d/%d" % [o.seen.size(), pts.size()], 1.0)
						break
		"loop":
			# All the way round the track, in either direction, from any corner.
			var pts: Array = tr.pts
			if float(o.last) > 0.0:
				o.last = float(o.last) - delta
				if float(o.last) <= 0.0:
					o.seq = []
			if inside:
				for i in pts.size():
					if q.distance_to(pts[i]) > float(tr.get("pr", 0.4)):
						continue
					var seq: Array = o.seq
					if not seq.is_empty() and int(seq[-1]) == i:
						break
					var n = pts.size()
					if seq.is_empty():
						seq.append(i)
					elif (i == (int(seq[-1]) + 1) % n or i == (int(seq[-1]) + n - 1) % n) and (not (i in seq) or (seq.size() == n and i == int(seq[0]))):
						seq.append(i)
					else:
						seq = [i]
					o.seq = seq
					o.last = 10.0
					if seq.size() > n:
						_one_found(o)
					break
		"chase":
			# It runs to its next stop each time the drone catches up.
			var pts: Array = tr.pts
			var i = int(o.next)
			if inside and q.distance_to(pts[i]) < float(tr.get("pr", 0.6)):
				if i + 1 >= pts.size():
					_one_found(o)
				else:
					o.next = i + 1
					var n = _one_node(o, str(tr.get("anim", "")))
					if n != null:
						n.move_to((pts[i + 1] as Vector3) + Vector3(0, float(tr.get("chase_y", 0.0)), 0), 0.7)
					sound("gate")
		"grab":
			# The claw carries the body (find_target.gd); its look rides along.
			if (o.targets as Array).is_empty() or not is_instance_valid(o.targets[0]):
				return
			var b: Node3D = o.targets[0]
			var pts: Array = tr.pts
			if not o.held and drone.has_meta("claw_holding") and drone.get_meta("claw_holding") == b:
				o.held = true        # (a claw that does not call claw_grabbed)
			elif o.held and drone.has_meta("claw_holding") and drone.get_meta("claw_holding") != b and float(o.cool) <= 0.0:
				o.held = false
				o.cool = 0.4
			var vis = _one_node(o, str(tr.get("grab_node", "")))
			if vis != null:
				(vis as Node3D).global_position = b.global_position + (tr.get("grab_off", Vector3.ZERO) as Vector3)
			if b.position.distance_to(pts[1]) < float(tr.get("pr", 0.6)):
				_one_found(o)
			elif not o.held and float(o.cool) > 0.0:
				o.cool = float(o.cool) - delta
				if float(o.cool) <= 0.0 and b.position.distance_to(pts[0]) > 0.05:
					b.position = pts[0]
					toast("Dropped. It is back where it was.", 2.0)


## The one-off secrets (indoors: the live interiors; outdoors: those within
## ODD_RANGE) and the house greetings, at physics rate: a handful of
## distance checks, nothing when none is near.
func _finds_physics(lp: Vector3, delta: float) -> void:
	for o in _one_live:
		var e: Dictionary = o.e
		var q: Vector3 = (e.inv as Transform3D) * (lp - Vector3(0, e.blk.dy, 0))
		_one_step(o, q, (e.box as AABB).has_point(q), delta)
	for o in _odd_near:
		_one_step(o, lp - Vector3(0, float(o.blk.dy), 0), true, delta)
	# "The Okafor house: a ham-radio operator's." (once a session per house)
	for e in _interiors_live:
		if str(e.kind) != "house" or _greeted.has(e.id) or e.has("parts"):
			continue
		var q: Vector3 = (e.inv as Transform3D) * (lp - Vector3(0, e.blk.dy, 0))
		if absf(q.x) < float(e.shell.w) * 0.5 - 0.3 and absf(q.z) < float(e.shell.d) * 0.5 - 0.3 and q.y > 0.0 and q.y < float(e.shell.eave):
			_greeted[e.id] = true
			toast("The %s house. %s" % [_family(str(e.id)), str(Home.WHO.get(str(e.info.get("arch", "")), ""))], 3.0)


## Stashes in a wall safe unlock when the picture in front is broken.
func _finds_tick() -> void:
	for i in range(_safe_live.size() - 1, -1, -1):
		var e: Dictionary = _safe_live[i]
		var a = e.get("stash_node")
		if a == null or not is_instance_valid(a) or not is_instance_valid(e.node):
			_safe_live.remove_at(i)
			continue
		var set = e.info.stash.get("set")
		var idx = int(e.info.stash.picture)
		if set == null or not is_instance_valid(set) or idx >= set.items.size() or bool(set.items[idx].get("broken", false)):
			a.monitoring = true
			_safe_live.remove_at(i)


func _any_body_in() -> bool:
	for bl in blocks:
		if bl.body_in:
			return true
	return false


func _block_dy_for_house(hi: Dictionary) -> float:
	var bl = _block(str(hi.get("block", "")))
	return float(bl.get("dy", 0.0))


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
			if b.is_inside_tree():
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
	if not _interiors_live.is_empty() or not _odd_near.is_empty():
		var tf = Time.get_ticks_usec()
		_finds_physics(p, _delta)
		stat_finds_usec = maxi(stat_finds_usec, Time.get_ticks_usec() - tf)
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
	var out = {"ready": state == "ready", "in_town": false, "houses": L.LOTS.size(), "shops": L.BOXES.size(), "enterable": houses_info.size(),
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
	out["finds"] = finds_summary()
	var best = INF
	for s in secrets:
		if s.id in t.secrets:
			continue
		var d = (xform * (s.pos as Vector3)).distance_to(dp)
		if d < best:
			best = d
			out.nearest_hint = "%s house: %s" % [_family(s.id), s.hint]
	return out
