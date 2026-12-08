extends Node3D
## Regions beyond the home valley: the North Umpqua Canyon (north, 1.5-3.4 km
## out) and the Coast Range ridges (west, 1.9-4.7 km out). Their landforms
## are terrain (features/terrain/build_umpqua_surface.gd, region masks);
## their relay chains are campaign towers (features/campaign/campaign.gd
## TOWERS, "region"); everything else lives here:
##   landmarks (discovery banner + reward), collectibles (8 per region),
##   a hive outpost (3 nodes + a warden, region perk), a signature hoop run,
##   the canyon's waterfalls and rapids, the coast's fog banks, clear-cuts,
##   logging landing, summit station and its stronger wind.
##
## Instance features/regions/regions.tscn once under the "world" node.
## Saved in drone.inventory["regions"]:
##   landmarks [ids]  relics [ids]  nodes [ids]  wardens [ids]
##   runs {run_id: {best_time, best_saved, finishes}}  perks [ids]  sets [region ids]
## Discovered landmarks are also added to inventory["discovered"] as
## "region_<id>" so the campaign's Landmarks tally counts them.

const RD = preload("res://features/regions/region_data.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Canyon = preload("res://features/regions/canyon.gd")
const Coast = preload("res://features/regions/coast.gd")
const Relic = preload("res://features/regions/relic.gd")
const Run = preload("res://features/regions/region_run.gd")
const Outpost = preload("res://features/regions/region_outpost.gd")

const TICK := 0.25
const SAVE_KEY := "regions"
const BUILD_STEPS_PER_FRAME := 3

var world: Node = null
var drone: RigidBody3D = null
var started := false
var regions := {}            # id -> {"built": bool, "building": bool, "visible": bool, "set": Node3D, "relics": [], "runs": [], "outposts": []}
var relics := []             # relic nodes (all regions)
var runs := {}               # run_id -> region_run node
var outposts := {}           # outpost_id -> node
var here := ""               # region the drone is in ("" = none)
var _seen_regions := {}
var _tick := 0.0
var _masks := {"canyon": 0.0, "coast": 0.0}
var _ground_y := 0.0
var _region_wind := Vector3.ZERO
var _gust_t := 0.0
var _noise := FastNoiseLite.new()
var hud_label: Label
var goal_label: Label
var _toast_t := 0.0
# Self-profiling (get_status): usec spent in this node per frame.
var stat_usec := 0
var stat_frames := 0
var stat_max_usec := 0
var _frame_usec := 0


func _ready() -> void:
	add_to_group("regions")
	# The Wilds (features/wilds): one-off finds and mini-locations all over
	# the outer valley. Streams itself; nothing else here depends on it.
	if ResourceLoader.exists("res://features/wilds/wilds.gd"):
		var wilds = Node3D.new()
		wilds.set_script(load("res://features/wilds/wilds.gd"))
		wilds.name = "wilds"
		add_child(wilds)
	_noise.seed = 265
	_noise.frequency = 1.0
	var layer = CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	hud_label = Label.new()
	hud_label.anchor_left = 0.5
	hud_label.anchor_right = 0.5
	hud_label.offset_left = -360
	hud_label.offset_right = 360
	hud_label.offset_top = 120
	hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_label.add_theme_font_size_override("font_size", 26)
	hud_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	hud_label.add_theme_constant_override("outline_size", 8)
	hud_label.visible = false
	layer.add_child(hud_label)
	# The next Regions-track step, while out in a region (the main tracker
	# belongs to the campaign chain).
	goal_label = Label.new()
	goal_label.anchor_left = 0.5
	goal_label.anchor_right = 0.5
	goal_label.offset_left = -420
	goal_label.offset_right = 420
	goal_label.offset_top = 164
	goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	goal_label.add_theme_font_size_override("font_size", 19)
	goal_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	goal_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	goal_label.add_theme_constant_override("outline_size", 6)
	goal_label.visible = false
	layer.add_child(goal_label)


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
	var inv = drone.inventory
	if not (inv.get(SAVE_KEY) is Dictionary):
		inv[SAVE_KEY] = {}
	var st: Dictionary = inv[SAVE_KEY]
	for k in ["landmarks", "relics", "nodes", "wardens", "perks", "sets"]:
		if not (st.get(k) is Array):
			st[k] = []
	if not (st.get("runs") is Dictionary):
		st["runs"] = {}
	if not (inv.get("discovered") is Array):
		inv["discovered"] = []
	for id in RD.REGIONS:
		regions[id] = {"built": false, "building": false, "visible": true, "set": null, "steps": []}
	_apply_perks()
	started = true


func state() -> Dictionary:
	return drone.inventory[SAVE_KEY]


# --- Streaming ------------------------------------------------------------------------

func _stream(dp: Vector3) -> void:
	for id in RD.REGIONS:
		var r = regions[id]
		var c: Vector3 = RD.REGIONS[id].centre
		var d = Vector2(dp.x - c.x, dp.z - c.z).length()
		if not r.built and not r.building and d < RD.BUILD_RANGE:
			_start_build(id)
		if r.built:
			var show = d < RD.HIDE_RANGE
			if show != r.visible:
				r.visible = show
				r.set.visible = show
				r.set.process_mode = Node.PROCESS_MODE_INHERIT if show else Node.PROCESS_MODE_DISABLED


func _start_build(id: String) -> void:
	var r = regions[id]
	r.building = true
	var root = Node3D.new()
	root.name = id
	add_child(root)
	r.set = root
	var dressing = Canyon.new() if id == "canyon" else Coast.new()
	dressing.name = "dressing"
	if id == "coast":
		dressing.world = world
	root.add_child(dressing)
	r.dressing = dressing
	r.steps.append(dressing.build_step)
	# Collectibles.
	var rel = RD.RELICS[id]
	for i in rel.list.size():
		var rid = "%s_relic_%d" % [id, i]
		if rid in state().relics:
			continue
		r.steps.append(_add_relic.bind(id, rid, rel.list[i], rel.color))
	# Hoop run(s).
	for run_id in RD.RUNS:
		if RD.RUNS[run_id].region == id:
			r.steps.append(_add_run.bind(id, run_id))
	# Outpost(s).
	for oid in RD.OUTPOSTS:
		if RD.OUTPOSTS[oid].region == id:
			r.steps.append(_add_outpost.bind(id, oid))
	print("[regions] building ", id)


func _build_steps() -> void:
	for id in regions:
		var r = regions[id]
		if not r.building:
			continue
		for k in BUILD_STEPS_PER_FRAME:
			if r.steps.is_empty():
				r.building = false
				r.built = true
				print("[regions] built ", id)
				break
			var step: Callable = r.steps[0]
			var res = step.call()
			# A step returning false wants to be called again.
			if not (res is bool and res == false):
				r.steps.pop_front()


func _add_relic(id: String, rid: String, def: Dictionary, color: Color):
	var p: Vector3 = def.pos
	if not def.get("abs", false):
		p.y = TQ.surface_height(p.x, p.z) + RD.RELIC_AGL
	var n = Relic.new()
	n.setup(rid, id, color)
	regions[id].set.add_child(n)
	n.global_position = p
	relics.append(n)
	return true


func _add_run(id: String, run_id: String):
	var data = RD.RUNS[run_id]
	var n = Run.new()
	n.setup(self, run_id, data, RD.run_hoops(data.hoops))
	regions[id].set.add_child(n)
	runs[run_id] = n
	regions[id].steps.insert(1, n.build_step)
	return true


func _add_outpost(id: String, oid: String):
	var n = Outpost.new()
	n.setup(self, oid, RD.OUTPOSTS[oid])
	regions[id].set.add_child(n)
	outposts[oid] = n
	return true


# --- Main loops -----------------------------------------------------------------------

func _process(delta: float) -> void:
	if not started:
		_try_start()
		return
	if not is_instance_valid(drone):
		return
	var t0 = Time.get_ticks_usec()
	_build_steps()
	var dp = drone.global_position
	_tick -= delta
	if _tick <= 0.0:
		_tick = TICK
		_slow_tick(dp)
	var coast = regions.get("coast", {})
	if coast.get("built", false) and coast.visible:
		coast.dressing.clear_tick(dp)
		coast.dressing.animate(delta, _region_wind + _weather_wind())
	if _toast_t > 0.0:
		_toast_t -= delta
		if _toast_t <= 0.0 and not _any_run():
			hud_label.visible = false
	for run_id in runs:
		if runs[run_id].running:
			hud_label.text = runs[run_id].status_text()
			hud_label.visible = true
	_frame_usec += Time.get_ticks_usec() - t0
	stat_usec += _frame_usec
	stat_frames += 1
	stat_max_usec = maxi(stat_max_usec, _frame_usec)
	_frame_usec = 0


func _slow_tick(dp: Vector3) -> void:
	_stream(dp)
	for id in _masks:
		_masks[id] = TQ.sample(id, dp.x, dp.z)
	var g = TQ.surface_height(dp.x, dp.z)
	if not is_nan(g):
		_ground_y = g
	var now = ""
	for id in _masks:
		if _masks[id] > 0.25:
			now = id
	if now != here:
		here = now
		if here != "" and not _seen_regions.has(here):
			_seen_regions[here] = true
			_enter_banner(here)
	_check_landmarks(dp)
	_update_goal_line()
	var space = get_world_3d().direct_space_state
	for oid in outposts:
		outposts[oid].tick(dp, space, drone)


func _physics_process(delta: float) -> void:
	if not started or not is_instance_valid(drone):
		return
	var t0 = Time.get_ticks_usec()
	_physics_body(delta)
	_frame_usec += Time.get_ticks_usec() - t0


func _physics_body(delta: float) -> void:
	var dp = drone.global_position
	# Collectibles.
	for n in relics:
		if is_instance_valid(n) and not n.collected and n.is_inside_tree() and dp.distance_to(n.global_position) < Relic.PICK_RANGE:
			_collect_relic(n)
	# Runs.
	var dead = bool(drone.get("dead"))
	for run_id in runs:
		var r = runs[run_id]
		if not r.is_inside_tree():
			continue
		if r.running or dp.distance_to(r.start_point()) < 60.0:
			r.tick(delta, dp, dead)
		if r.is_built():
			r.clear_tick(delta, dp, world)
	if dead or drone.freeze:
		return
	# Waterfall downdrafts.
	var canyon = regions.get("canyon", {})
	if canyon.get("built", false) and canyon.visible and _masks.canyon > 0.0:
		var push = canyon.dressing.downdraft_at(dp)
		if push > 0.0:
			drone.apply_central_force(Vector3(0, -push * drone.mass, 0))
	# Coast Range wind on top of the weather's.
	_update_region_wind(delta, dp)


## Prevailing westerly over the Coast Range: stronger on the crests and high
## above the ground, gusty, and blowing harder through the saddles' fog.
func _update_region_wind(delta: float, dp: Vector3) -> void:
	var m = _masks.coast
	if m <= 0.0:
		_region_wind = Vector3.ZERO
		return
	_gust_t += delta
	var from = deg_to_rad(RD.COAST_WIND_FROM + 20.0 * _noise.get_noise_1d(_gust_t * 0.05))
	var toward = Vector3(sin(from), 0.0, -cos(from)) * -1.0
	var ridge = clampf((_ground_y - 120.0) / 130.0, 0.0, 1.0)
	var agl = maxf(dp.y - _ground_y, 0.0)
	var alt = 0.3 + 0.7 * clampf(log(1.0 + agl / 1.5) / log(1.0 + 40.0 / 1.5), 0.0, 1.0)
	var gust = 1.0 + 0.45 * _noise.get_noise_1d(100.0 + _gust_t * 0.35) + 0.2 * _noise.get_noise_1d(300.0 + _gust_t * 1.7)
	var speed = (RD.COAST_WIND_BASE + RD.COAST_WIND_RIDGE * ridge) * m * alt * maxf(gust, 0.2)
	if "storm_vane" in state().perks:
		speed *= RD.PERKS.storm_vane.region_wind
	var wx = get_tree().get_first_node_in_group("weather")
	if wx != null and wx.has_method("indoor_wind_scale"):
		speed *= wx.indoor_wind_scale() # no wind indoors
	_region_wind = toward * speed
	if wx == null or not wx.has_method("wind_force") or drone.mass != drone.get("flight_mass"):
		return
	var w = wx.wind
	# Never let the sum outrun the whoop: cap weather + region wind.
	var total = (w + _region_wind).limit_length(maxf(w.length(), RD.COAST_WIND_TOTAL_MAX))
	_region_wind = total - w
	# weather.gd applies drag(v - w) - drag(v); add the rest for w + region wind.
	drone.apply_central_force(wx.wind_force(drone.linear_velocity, total) - wx.wind_force(drone.linear_velocity, w))


func _weather_wind() -> Vector3:
	var wx = get_tree().get_first_node_in_group("weather")
	return wx.wind if wx != null and "wind" in wx else Vector3.ZERO


# --- Landmarks ------------------------------------------------------------------------

func _check_landmarks(dp: Vector3) -> void:
	for l in RD.LANDMARKS:
		if l.id in state().landmarks:
			continue
		var p: Vector3 = l.pos
		var d = Vector2(dp.x - p.x, dp.z - p.z).length() if is_nan(p.y) else dp.distance_to(p)
		if d < l.radius:
			_discover(l)


func _discover(l: Dictionary) -> void:
	state().landmarks.append(l.id)
	var tag = "region_" + l.id
	if not (tag in drone.inventory["discovered"]):
		drone.inventory["discovered"].append(tag)
	_pay(RD.DISCOVER_REWARD)
	banner("Discovered: " + l.name, "%s   +%d crystals" % [l.hint, RD.DISCOVER_REWARD])
	_save()
	_notify_campaign()


func _enter_banner(id: String) -> void:
	var info = RD.REGIONS[id]
	var online = 0
	var camp = _campaign()
	for t in info.relays:
		if t in drone.inventory.get("relays_restored", []):
			online += 1
	var sub = "Relays online: %d/%d." % [online, info.relays.size()]
	if online < info.relays.size():
		sub += " Restore the chain to keep your video out here."
	banner(info.name.to_upper(), sub)
	if camp == null:
		return


# --- Collectibles ---------------------------------------------------------------------

func _collect_relic(n) -> void:
	var st = state()
	if n.relic_id in st.relics:
		return
	st.relics.append(n.relic_id)
	n.collect()
	var rel = RD.RELICS[n.kind]
	var have = relic_count(n.kind)
	_pay(RD.RELIC_VALUE)
	var msg = "%s %d/%d   +%d crystals" % [rel.name, have, rel.list.size(), RD.RELIC_VALUE]
	if have >= rel.list.size() and not (n.kind in st.sets):
		st.sets.append(n.kind)
		_pay(RD.SET_BONUS)
		banner("All %s found!" % rel.plural, "Set bonus +%d crystals" % RD.SET_BONUS)
	else:
		toast(msg)
	_save()


func relic_count(region: String) -> int:
	var n = 0
	for id in state().relics:
		if String(id).begins_with(region + "_relic_"):
			n += 1
	return n


# --- Outposts (called by region_outpost.gd) -------------------------------------------

func node_dead(nid: String) -> bool:
	return nid in state().nodes


func warden_dead(oid: String) -> bool:
	return oid in state().wardens


func node_destroyed(o, nid: String, left: int) -> void:
	if not (nid in state().nodes):
		state().nodes.append(nid)
	_save()
	if left > 0:
		banner("%s node destroyed  (%d/3)" % [o.info.name, 3 - left], "%d crystals of %d each spilled out. %d to go before the warden's shield falls." % [RD.NODE_REWARD, RD.NODE_VALUE, left])
	else:
		banner("%s: every node is dead!" % o.info.name, "The warden's shield is down.")


func warden_defeated(o) -> void:
	var st = state()
	if not (o.outpost_id in st.wardens):
		st.wardens.append(o.outpost_id)
	var perk = o.info.perk
	if not (perk in st.perks):
		st.perks.append(perk)
	_apply_perks()
	var p = RD.PERKS[perk]
	banner("%s CLEARED" % o.info.name.to_upper(), "%d crystals of %d spilled out. Installed %s: %s" % [RD.WARDEN_REWARD, RD.WARDEN_VALUE, p.name, p.desc])
	if world and world.has_method("message"):
		world.message("Installed %s: %s" % [p.name, p.desc])
	_save()
	_notify_campaign()


func drop_crystal(value: int, pos: Vector3) -> void:
	if world and world.has_method("add_crystal_to_world"):
		world.add_crystal_to_world(value, pos)


## Region perks: once per drone instance (drone / weather metadata guard).
func _apply_perks() -> void:
	for id in state().perks:
		var p = RD.PERKS.get(id)
		if p == null:
			continue
		var applied: Array = drone.get_meta("region_perks", [])
		if id in applied:
			continue
		if p.has("field") and p.field in drone:
			var v = drone.get(p.field)
			drone.set(p.field, v * p.value if p.op == "mul" else v + p.value)
		if p.has("weather_coupling"):
			var wx = get_tree().get_first_node_in_group("weather")
			if wx != null and "wind_coupling" in wx and not wx.get_meta("storm_vane", false):
				wx.wind_coupling *= p.weather_coupling
				wx.set_meta("storm_vane", true)
		applied.append(id)
		drone.set_meta("region_perks", applied)


# --- Runs (called by region_run.gd) ---------------------------------------------------

func run_result(run_id: String) -> Dictionary:
	if drone == null:
		return {}
	return state().runs.get(run_id, {})


func run_started(r) -> void:
	toast("%s: GO!  %d hoops, par %d s" % [r.info.name, r.centers.size(), int(r.par)])


func run_progress(_r) -> void:
	pass


func run_finished(r, time: float, saved: float, earned: int, bonus: int, first: bool) -> void:
	var st = state()
	var res: Dictionary = st.runs.get(r.run_id, {})
	var best_saved = float(res.get("best_saved", 0.0))
	res["finishes"] = int(res.get("finishes", 0)) + 1
	if first or time < float(res.get("best_time", INF)):
		res["best_time"] = snappedf(time, 0.01)
	res["best_saved"] = maxf(best_saved, maxf(saved, 0.0)) if not first else maxf(saved, 0.0)
	st.runs[r.run_id] = res
	_pay(earned + bonus)
	var head = ("%s complete!" if first else "%s again") % r.info.name
	var sub = "%.1f s (par %d)   +%d crystals" % [time, int(r.par), earned + bonus]
	if not first and earned == 0:
		sub = "%.1f s (par %d, best %.1f) - beat your best to earn more   +%d" % [time, int(r.par), float(res.best_time), bonus]
	banner(head, sub)
	_save()
	_notify_campaign()
	hud_label.visible = false


func run_failed(r, why: String) -> void:
	toast("%s: %s" % [r.info.name, why])


func _any_run() -> bool:
	for id in runs:
		if runs[id].running:
			return true
	return false


# --- Campaign / journal interface --------------------------------------------------------

func _campaign():
	return world.get_node_or_null("campaign") if world else null


func _notify_campaign() -> void:
	var c = _campaign()
	if c != null and c.has_method("check_region_objectives") and c.get("started"):
		c.check_region_objectives()


## Regions-track progress for campaign.gd (relay steps are checked there).
func region_progress(id: String) -> bool:
	if drone == null:
		return false
	match id:
		"canyon_run":
			return state().runs.has("canyon_run")
		"coast_run":
			return state().runs.has("coast_run")
		"canyon_nest":
			return "narrows_nest" in state().wardens
		"coast_nest":
			return "slash_nest" in state().wardens
	return false


## {"text", "target"} for the campaign tracker.
func objective_hint(id: String) -> Dictionary:
	match id:
		"canyon_run", "coast_run":
			var run = runs.get(id)
			var p = run.start_point() if run != null else RD.run_hoops(RD.RUNS[id].hoops)[0]
			return {"text": "Start hoop: green, under a light pillar", "target": p}
		"canyon_nest", "coast_nest":
			var oid = "narrows_nest" if id == "canyon_nest" else "slash_nest"
			var o = outposts.get(oid)
			var p: Vector3 = o.warden.home if o != null else RD.OUTPOSTS[oid].warden
			if is_nan(p.y):
				p.y = TQ.surface_height(p.x, p.z) + 5.0
			var left = 3
			if o != null:
				left = o.alive_nodes()
			return {"text": "Nodes left: %d  (then the warden)" % left if left > 0 else "Destroy the warden", "target": p}
	return {}


func _update_goal_line() -> void:
	var c = _campaign()
	if here == "" or _any_run() or c == null or not c.has_method("next_region_objective") or not c.get("started"):
		goal_label.visible = false
		return
	var o = c.next_region_objective(here)
	if o == null:
		goal_label.text = "%s  -  all region goals done" % RD.REGIONS[here].name
	else:
		var rd = c.region_objective_detail(o)
		goal_label.text = "%s  -  %s\n%s" % [RD.REGIONS[here].name, rd[0], rd[1]]
	goal_label.visible = true


func current_region() -> String:
	return here


func journal_lines() -> Array:
	if drone == null:
		return []
	var st = state()
	var out = []
	for id in RD.REGIONS:
		var info = RD.REGIONS[id]
		var lm = 0
		var lm_all = 0
		for l in RD.LANDMARKS:
			if l.region == id:
				lm_all += 1
				if l.id in st.landmarks:
					lm += 1
		var nodes = 0
		var oid = "narrows_nest" if id == "canyon" else "slash_nest"
		for i in 3:
			if ("%s_%d" % [oid, i]) in st.nodes:
				nodes += 1
		var run_id = "canyon_run" if id == "canyon" else "coast_run"
		var run = st.runs.get(run_id, {})
		var best = ("best %.1f s" % run.best_time) if run.has("best_time") else "not flown"
		var perk = RD.OUTPOSTS[oid].perk
		out.append("[color=#c8d0d8]  %s:  landmarks %d/%d   %s %d/8   nest %d/3%s   run %s%s[/color]" % [
			info.name, lm, lm_all, RD.RELICS[id].plural, relic_count(id), nodes,
			" + warden" if oid in st.wardens else "", best,
			("   perk: " + RD.PERKS[perk].name) if perk in st.perks else ""])
	return out


func get_status() -> Dictionary:
	if not started:
		return {"started": false}
	var built = {}
	for id in regions:
		built[id] = regions[id].built
	return {"started": true, "here": here, "built": built, "masks": _masks.duplicate(), "wind": _region_wind,
		"avg_usec_per_frame": stat_usec / maxi(stat_frames, 1), "max_usec_frame": stat_max_usec,
		"state": state().duplicate(true)}


# --- Helpers ------------------------------------------------------------------------

func banner(title: String, sub := "") -> void:
	var c = _campaign()
	if c != null and c.get("hud") != null and c.hud.has_method("banner"):
		c.hud.banner(title, sub)
	elif world and world.has_method("message"):
		world.message(title + " - " + sub)


func toast(text: String) -> void:
	hud_label.text = text
	hud_label.visible = true
	_toast_t = 3.0


func _pay(n: int) -> void:
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + n


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()
