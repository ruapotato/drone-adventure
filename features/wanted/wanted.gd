extends Node3D
## Drone-law "wanted" system: 1-5 sheriff's stars for drone mischief, cozy
## and comedic. Nobody is ever hurt and nothing shoots real guns at you: the
## worst that happens is a net, a fine in crystals and a ride home.
##
## Instance features/wanted/wanted.tscn once as a child of the "world" node.
##
## HEAT (HEAT_TABLE: points, and the most stars that source can reach alone)
##   Stars light at STAR_HEAT = 10 / 25 / 45 / 65 / 85 heat.
##   Airsoft hits on people, buzzing people (< 1.5 m at speed), reckless low
##   fast flying in town near people, balloons and animals are low-level
##   (max 1-2 stars). Windows, cars and smashing things inside someone's
##   house or a shop reach 3. The hobby shop 4. Shooting the sheriff's own
##   (deputies, the patrol car, the jammer, the interceptor, the chopper) 5.
## RESPONDERS (escalate with stars; vehicles drive in on the road network,
##   air units arrive from behind the camera):
##   1  patrol car (light bar, siren); two deputies get out and point
##   2  the deputies fire net launchers: 0.8 s red aim laser + beep, slow net
##   3  signal-jammer truck: heavy FPV static near it (campaign.extra_static,
##      never a failsafe); shoot its dish to knock it out
##   4  interceptor drone: chases, strobes + beeps (0.8 s), then a dash bump
##      or a net; shoot it down for a crystal reward (the heat stays)
##   5  sheriff's helicopter: sweeping searchlight (nets after 1.5 s in the
##      beam), rotor downwash (never into water or the ground), loud rotor
## NETS: a hit captures you, unless you are above 70 % power: then the net
##   tangles you (2 s sluggish) and adds heat.
## ESCAPE: heat only cools once no responder has had line of sight for
##   SEARCH_BASE + SEARCH_PER_STAR * stars seconds (stars blink while they
##   search). Roofs, barns, houses, the covered bridge, the trestle and forest
##   canopy all break line of sight. Then the heat drains (COOL_RATE/s).
## CAPTURE: "Drone impounded!": CONFISCATE[stars] of your crystals (10 % at
##   2 stars .. 25 % at 5, at most CONFISCATE_CAP), home to world.spawn, heat
##   cleared. Never kills the drone.
## SAFETY: no heat in the tutorial, during the getting-started tour, in the
##   hive (y < HIVE_Y), in a region's wilderness (features/regions) or far
##   from any road; the cops don't follow you there either.
##
## Status (group "wanted"): get_status() -> Dictionary
##   "stars": int 0..5            "heat": float 0..100
##   "state": "clear" / "chase" (seen) / "searching" (lost sight, stars
##            blink) / "cooling" (heat draining) / "captured"
##   "unseen": float              seconds since a responder last saw you
##   "search_time": float         unseen seconds before the heat cools
##   "suppressed": String         "" or tutorial / tour / hive / wilderness
##   "responders": Array of {"kind", "state", "position", ...}
##   "last_mischief": String      last heat category reported
##   "captures", "escapes": int   this session
##   "tangled": float             seconds of net tangle left
##   "jam": float                 0..1 jammer static applied
##   "usec_avg", "usec_max": int  this node's script cost per physics tick
## Other features report mischief with
##   get_tree().call_group("wanted", "report_mischief", category, position, info)
## and bullet.gd reports every round impact (on_round_impact).

const Sfx = preload("res://features/wanted/sfx.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const RoadUnit = preload("res://features/wanted/road_unit.gd")
const Interceptor = preload("res://features/wanted/interceptor.gd")
const Helicopter = preload("res://features/wanted/helicopter.gd")
const NetScript = preload("res://features/wanted/net.gd")
const StarsWidget = preload("res://features/wanted/stars_widget.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const PersonScene = preload("res://features/people/person.tscn")
const Office = preload("res://features/wanted/office.gd")

const STAR_HEAT := [10.0, 25.0, 45.0, 65.0, 85.0]
const MAX_HEAT := 100.0
## category: [heat, max stars this source can push you to on its own]
const HEAT_TABLE := {
	"person_hit": [9.0, 2],       # airsoft hit on a townsperson
	"person_buzz": [4.0, 2],      # within 1.5 m at speed
	"reckless": [0.4, 1],         # per 0.25 s: fast and low in town near people
	"balloon": [3.0, 1],
	"animal": [4.0, 2],           # the dogs, the crows (what world.hurt knows)
	"clutter": [2.0, 2],          # an outdoor flower pot
	"window": [8.0, 3],
	"car": [10.0, 3],             # traffic: it stops, honks, the driver complains
	"parked_car": [6.0, 3],       # dent, sparks, car alarm
	"property_home": [5.0, 3],    # cups, plates, pictures inside a home / the barn
	"property_shop": [4.0, 3],
	"hobby_shop": [18.0, 4],
	"sheriff_office": [25.0, 5],
	"deputy_hit": [10.0, 5],
	"police_car": [8.0, 5],
	"jammer_hit": [5.0, 5],
	"interceptor_hit": [2.0, 5],
	"helicopter_hit": [3.0, 5],
	"net_escape": [8.0, 5],       # shook off a net (tangle)
	"paint_person": [4.0, 1],     # the 3rd paintball on the same townsperson (and every 3rd after)
	"paint_police": [6.0, 3],     # every 2nd paintball on a deputy or a sheriff's vehicle
}
const PAINT_MEMORY := 40.0         # seconds before somebody's paint count starts over
const SEARCH_BASE := 6.0
const SEARCH_PER_STAR := 3.0
const COOL_RATE := 7.0
const WITNESS := 2.5               # a reported mischief counts as "seen" this long
const CONFISCATE := [0.0, 0.08, 0.10, 0.15, 0.20, 0.25]   # by stars (nets start at 2)
const CONFISCATE_CAP := 250
const CAPTURE_TIME := 2.6
const TANGLE_TIME := 2.0
const TANGLE_POWER := 0.7
const BUZZ_RADIUS := 1.5
const BUZZ_SPEED := 4.5
const RECKLESS_SPEED := 8.5
const NO_ROAD_RANGE := 350.0
const HIVE_Y := -60.0
const INTERCEPTOR_RESPAWN := 30.0
const SPAWN_GAP := 2.5

var world: Node = null
var drone: RigidBody3D = null
var ui: Node = null
var campaign: Node = null

var heat := 0.0
var stars := 0
var state := "clear"
var unseen := 0.0
var witness := 0.0
var last_known := Vector3.ZERO
var suppressed := ""
var last_mischief := ""
var captures := 0
var escapes := 0
var tangle_t := 0.0
var jam := 0.0

var patrol: Node3D = null
var jammer: Node3D = null
var interceptor: Node3D = null
var helicopter: Node3D = null
var leaving: Array = []

var _star_peak := 0
var _seen := false
var _los_t := 0.0
var _tick := 0.0
var _slow_t := 0.0
var _resp_t := 0.0
var _spawn_gap := 0.0
var _no_road_cd := {}
var _interceptor_cd := 0.0
var _capture_t := 0.0
var _capture_amount := 0
var _buzz_cd := {}
var _complainers: Array = []
var _forest := false
var _forest_t := 0.0
var _hud_t := 0.0
var _warn_net_t := 0.0
var _radio_cd := 0.0
var _traffic_hooked = null
var _jam_set := false
var _overlay: MeshInstance3D = null
var _own_hud: CanvasLayer = null
var _own_widget: Control = null
var _now := 0.0
var _respond_t := 0.0
var _wild := false
var _wild_t := -100.0
var _wild_xz := Vector2(INF, INF)
## Debug / tests: false keeps every tell (lasers, strobes, red beam) but
## never launches the net.
var nets_enabled := true

var office: Node3D = null

var stat_usec_max := 0
var stat_usec_total := 0
var stat_frames := 0


func _ready() -> void:
	add_to_group("wanted")
	world = _find_world()


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n if n != null else get_parent()


func _resolve() -> bool:
	if not is_instance_valid(drone):
		drone = world.get_node_or_null("drone") if world else null
		if drone == null:
			return false
	if ui == null or not is_instance_valid(ui):
		ui = get_tree().get_first_node_in_group("ui_hud")
	if campaign == null or not is_instance_valid(campaign):
		campaign = world.get_node_or_null("campaign") if world else null
	return true


# =====================================================================================
# Main loop
# =====================================================================================

func _physics_process(delta: float) -> void:
	if not _resolve():
		return
	var t0 = Time.get_ticks_usec()
	_now += delta
	_step(delta)
	var us = Time.get_ticks_usec() - t0
	stat_usec_max = maxi(stat_usec_max, us)
	stat_usec_total += us
	stat_frames += 1


func _step(delta: float) -> void:
	if drone.dead or drone.is_paused():
		return
	var dp = drone.global_position
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 0.5
		suppressed = _suppressed_reason(dp)
		if (suppressed == "tutorial" or suppressed == "tour") and heat > 0.0:
			clear_heat("")
		_hook_traffic()
		if office == null:
			_try_office()
	if suppressed != "tutorial":
		Breakable.bump_check(get_tree(), dp, drone.linear_velocity)
	_tick -= delta
	if _tick <= 0.0:
		_tick = 0.1
		if suppressed == "":
			_check_buzz(dp)
	_update_complainers(delta)
	if _capture_t > 0.0:
		_capture_step(delta)
		_update_hud(delta)
		return
	if tangle_t > 0.0:
		tangle_t -= delta
		drone.apply_central_force((-drone.linear_velocity * 2.5 + Vector3.DOWN * 2.0) * drone.mass)
	_update_overlay()
	if heat > 0.0:
		_update_chase(delta, dp)
	_resp_t -= delta
	if _resp_t <= 0.0:
		_resp_t = 0.5
		_manage_responders(dp)
	_interceptor_cd = maxf(0.0, _interceptor_cd - delta)
	_spawn_gap = maxf(0.0, _spawn_gap - delta)
	_radio_cd = maxf(0.0, _radio_cd - delta)
	_update_jam(dp)
	if is_instance_valid(helicopter):
		var a = helicopter.wash_accel(dp)
		if a != Vector3.ZERO:
			drone.apply_central_force(a * drone.mass)
	_update_hud(delta)


func _suppressed_reason(dp: Vector3) -> String:
	if drone.tutorial_mode:
		return "tutorial"
	if ui and ui.get("tour_active"):
		return "tour"
	if dp.y < HIVE_Y:
		return "hive"
	var regions = get_tree().get_first_node_in_group("regions")
	if regions and regions.has_method("current_region") and str(regions.current_region()) != "":
		return "wilderness"
	# Far from every road = wilderness. A 64 m lookup first (cheap); the wide
	# 350 m one only when that finds nothing, and at most every 2 s.
	var roads = _roads()
	if roads != null and roads.index != null:
		var xz = Vector2(dp.x, dp.z)
		if roads.index.nearest(xz, 64.0).road < 0:
			if _now - _wild_t > 2.0 or xz.distance_to(_wild_xz) > 40.0:
				_wild_t = _now
				_wild_xz = xz
				_wild = roads.index.nearest(xz, NO_ROAD_RANGE).road < 0
			if _wild:
				return "wilderness"
	return ""


func _roads():
	var r = get_tree().get_first_node_in_group("roads")
	return r if r != null and "index" in r else null


# =====================================================================================
# Heat
# =====================================================================================

static func stars_for(h: float) -> int:
	var s = 0
	for i in STAR_HEAT.size():
		if h >= STAR_HEAT[i]:
			s = i + 1
	return s


func search_time() -> float:
	return SEARCH_BASE + SEARCH_PER_STAR * stars


## Add heat for a mischief category (HEAT_TABLE) at a world position.
func report_mischief(category: String, pos: Vector3, info := {}) -> void:
	if not _resolve() or suppressed != "" or _capture_t > 0.0 or drone.dead:
		return
	var e = HEAT_TABLE.get(category)
	if e == null:
		return
	var cap_stars: int = e[1]
	var cap = MAX_HEAT if cap_stars >= 5 else STAR_HEAT[cap_stars] - 0.01
	if heat < cap:
		heat = minf(heat + float(e[0]), cap)
	witness = WITNESS
	last_known = drone.global_position
	last_mischief = category
	if state == "clear" or state == "searching" or state == "cooling":
		state = "chase"
		unseen = 0.0
	_set_stars(stars_for(heat))


func _set_stars(s: int) -> void:
	if s == stars:
		return
	var up = s > stars
	stars = s
	if up and s > _star_peak:
		_star_peak = s
		var lines = ["", "Reports of a drone nuisance. Deputies, take a look.",
			"Authorise the net launchers. Gently, folks.",
			"Rolling out the signal-jammer truck. Expect fuzz.",
			"Launching the interceptor. Yes, the big one.",
			"Sheriff's chopper is up. Somebody call the Sutherlin Sun."]
		radio(lines[s], true)


## Debug / tests: set the heat directly (stars follow).
func set_heat(h: float) -> void:
	heat = clampf(h, 0.0, MAX_HEAT)
	witness = WITNESS
	if is_instance_valid(drone):
		last_known = drone.global_position
	if heat > 0.0:
		state = "chase"
		unseen = 0.0
	_set_stars(stars_for(heat))
	if heat <= 0.0:
		clear_heat("")


func _update_chase(delta: float, dp: Vector3) -> void:
	witness -= delta
	_los_t -= delta
	if _los_t <= 0.0:
		_los_t = 0.25
		_seen = _any_sees(dp)
	var seen = (witness > 0.0 or _seen) and suppressed == ""
	# Deputies still driving in: the search hasn't started yet (max 30 s).
	var responding = false
	for r in [patrol, jammer]:
		if is_instance_valid(r) and r.state == "drive":
			responding = true
	if not seen and responding and suppressed == "" and _respond_t < 30.0:
		_respond_t += delta
		state = "chase"
		return
	if seen:
		unseen = 0.0
		last_known = dp
		state = "chase"
	else:
		unseen += delta
		if unseen < search_time():
			state = "searching"
		else:
			state = "cooling"
			heat = maxf(0.0, heat - COOL_RATE * delta)
			_set_stars(stars_for(heat))
	if heat <= 0.01:
		escapes += 1
		clear_heat("You lost them! The heat is off.")


func _any_sees(dp: Vector3) -> bool:
	_forest_t -= 0.25
	if _forest_t <= 0.0:
		_forest_t = 0.5
		var f = TQ.sample("forest", dp.x, dp.z)
		var g = TQ.surface_height(dp.x, dp.z)
		_forest = not is_nan(f) and f > 0.55 and not is_nan(g) and dp.y - g < 9.0
	for r in [patrol, jammer, interceptor, helicopter]:
		if not is_instance_valid(r):
			continue
		if _forest and r.eye().distance_to(dp) > 12.0:
			continue
		if r.can_see(dp):
			return true
	return false


## Line of sight from a responder's eye to the drone (mask 1, ignores the drone).
func los(from: Vector3, to: Vector3) -> bool:
	var q = PhysicsRayQueryParameters3D.create(from, to, 1)
	if is_instance_valid(drone):
		q.exclude = [drone.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func clear_heat(message := "") -> void:
	_respond_t = 0.0
	heat = 0.0
	stars = 0
	_star_peak = 0
	state = "clear"
	unseen = 0.0
	witness = 0.0
	tangle_t = 0.0
	for r in [patrol, jammer, interceptor, helicopter]:
		if is_instance_valid(r) and r.has_method("leave"):
			r.leave()
			leaving.append(r)
	patrol = null
	jammer = null
	interceptor = null
	helicopter = null
	if message != "" and ui:
		ui.toast(message, 3.0)
	if ui:
		ui.set_warning("wanted", "")
		ui.set_warning("wanted_net", "")
	_update_hud(1.0)


## The sheriff's substation on Main Street (office.gd), once the town knows
## where Main Street is.
func _try_office() -> void:
	var town = get_tree().get_first_node_in_group("town")
	if town == null or not town.has_method("is_layout_ready") or not town.is_layout_ready():
		return
	var xf: Transform3D = town.xform * Transform3D(Basis(), Vector3(Office.LOT_X, 0.0, Office.LOT_Z))
	office = Office.build(xf)
	add_child(office)


# =====================================================================================
# Mischief sources
# =====================================================================================

## Every gun round's impact (bullet.gd). Classifies what was hit.
func on_round_impact(body, point: Vector3, _shooter) -> void:
	if body == null or not is_instance_valid(body):
		return
	if "owner_ref" in body:
		if body.kind == "person" and is_instance_valid(body.owner_ref):
			var p = body.owner_ref
			report_mischief("deputy_hit" if str(p.preset) == "deputy" else "person_hit", point)
		return     # vehicles and responders report through their own callbacks
	if body.has_method("hit_item"):
		return     # breakables report themselves
	var n = String(body.name)
	if n == "top_balloon":
		report_mischief("balloon", point)
		return
	if n == "dog" or "crow" in n:
		report_mischief("animal", point)
		return
	var shop = get_tree().get_first_node_in_group("hobby_shop")
	if shop and shop is Node and shop.is_ancestor_of(body):
		report_mischief("hobby_shop", point)
		return
	var office = get_tree().get_first_node_in_group("sheriff_office")
	if office and office.is_ancestor_of(body):
		report_mischief("sheriff_office", point)


## Every paintball impact (features/combat/paintball.gd). Paint is not a
## crime: the world, animals and traffic can be painted freely (a car just
## honks). People put up with two; the third on the same person is a
## complaint (one star at most). Deputies and the sheriff's vehicles take it
## worse: every second one counts, up to three stars.
var _paint := {}       # instance id -> [count, time of the last one]
func on_paint_impact(body, point: Vector3, _shooter, _color := Color.WHITE) -> void:
	if body == null or not is_instance_valid(body) or not ("owner_ref" in body):
		return
	var who = body.owner_ref
	if who == null or not is_instance_valid(who):
		return
	var kind := str(body.kind)
	if kind == "vehicle":
		Sfx.play3d(self, "honk", point + Vector3(0, 0.5, 0), 0.0, randf_range(1.05, 1.2), 90.0)
		return
	var police := kind in ["responder", "jammer_dish", "interceptor", "helicopter"]
	if kind == "person":
		police = str(who.get("preset")) == "deputy"
	elif not police:
		return
	var id: int = who.get_instance_id()
	var e = _paint.get(id, [0, -1000.0])
	if _now - float(e[1]) > PAINT_MEMORY:
		e = [0, _now]
	e = [int(e[0]) + 1, _now]
	_paint[id] = e
	if _paint.size() > 64:
		_paint.clear()
		_paint[id] = e
	var n := int(e[0])
	if police and n % 2 == 0:
		report_mischief("paint_police", point)
		radio("Suspect is... painting us. Repeat, we are being PAINTED.")
	elif not police and n % 3 == 0:
		report_mischief("paint_person", point)
		if ui and ui.has_method("toast"):
			ui.toast("That is three coats on the same person. They have complained.", 3.0)


func _hook_traffic() -> void:
	var roads = _roads()
	if roads == null or roads.traffic == null or _traffic_hooked == roads.traffic:
		return
	_traffic_hooked = roads.traffic
	roads.traffic.on_vehicle_hit = _on_vehicle_hit


func _on_vehicle_hit(v: Dictionary, point: Vector3) -> void:
	var roads = _roads()
	if roads and roads.traffic:
		roads.traffic.hold_vehicle(v, 7.0)
	var node: Node3D = v.node
	Sfx.play3d(self, "tonk", point, -2.0, randf_range(0.9, 1.1), 60.0)
	Sfx.play3d(self, "honk", node.global_position + Vector3(0, 1, 0), 2.0, randf_range(0.95, 1.05), 120.0)
	spark(point)
	# The driver gets out and complains.
	var have = false
	for c in _complainers:
		if c.v == v:
			c.t = 7.0
			have = true
	if not have and is_instance_valid(node) and node.visible:
		var p = PersonScene.instantiate()
		p.preset = ["townsfolk", "farmer", "townsfolk", "courier"][randi() % 4]
		p.seed = randi() % 40
		p.stay_put = true
		p.auto_greet = false
		p.look_range = 40.0
		add_child(p)
		var half: Vector3 = v.half
		p.global_position = node.global_transform * Vector3(0.6, 0.0, half.z + 0.8)
		p.look_at_target(drone)
		p.talk_for(5.0)
		p.shake_fist()
		Sfx.play3d(p, "hey", p.global_position + Vector3(0, 1.6, 0), 0.0, randf_range(0.8, 1.2), 40.0)
		_complainers.append({"p": p, "v": v, "t": 7.0, "fist": 2.5})
	report_mischief("car", point)


func _update_complainers(delta: float) -> void:
	for c in _complainers.duplicate():
		c.t -= delta
		c.fist -= delta
		if is_instance_valid(c.p) and c.fist <= 0.0:
			c.fist = 2.5
			c.p.shake_fist()
			c.p.talk_for(1.5)
		if c.t <= 0.0:
			if is_instance_valid(c.p):
				c.p.queue_free()
			_complainers.erase(c)


func _check_buzz(dp: Vector3) -> void:
	var v = drone.linear_velocity
	var speed = v.length()
	var check_reckless = speed > RECKLESS_SPEED
	var near_person = false
	if speed < BUZZ_SPEED and not check_reckless:
		return
	for p in get_tree().get_nodes_in_group("people"):
		if not p.is_visible_in_tree():
			continue
		var base: Vector3 = p.global_position
		if absf(base.x - dp.x) > 20.0 or absf(base.z - dp.z) > 20.0:
			continue
		near_person = true
		if speed < BUZZ_SPEED:
			continue
		var y = clampf(dp.y, base.y + 0.3, base.y + 1.7 * p.scale.y)
		if dp.distance_to(Vector3(base.x, y, base.z)) < BUZZ_RADIUS:
			var id = p.get_instance_id()
			if _now - float(_buzz_cd.get(id, -10.0)) > 3.0:
				_buzz_cd[id] = _now
				if p.has_method("startle"):
					p.startle(dp)
				report_mischief("person_buzz", dp)
	if check_reckless and near_person and fmod(_now, 0.25) < 0.1:
		var town = get_tree().get_first_node_in_group("town")
		if town and town.has_method("in_town") and town.in_town(Vector2(dp.x, dp.z)):
			var q = PhysicsRayQueryParameters3D.create(dp, dp - Vector3(0, 4.0, 0), 1)
			q.exclude = [drone.get_rid()]
			if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
				report_mischief("reckless", dp)


# =====================================================================================
# Responders
# =====================================================================================

func _manage_responders(dp: Vector3) -> void:
	leaving = leaving.filter(func(r): return is_instance_valid(r))
	if heat <= 0.0 or suppressed != "":
		return
	var cam = get_viewport().get_camera_3d()
	if stars >= 1 and not is_instance_valid(patrol) and _spawn_gap <= 0.0 and _no_road_cd.get("patrol", 0.0) <= _now:
		patrol = _spawn_road_unit("patrol", 110.0, 9.0)
		_spawn_gap = SPAWN_GAP
	elif stars >= 3 and not is_instance_valid(jammer) and _spawn_gap <= 0.0 and _no_road_cd.get("jammer", 0.0) <= _now:
		jammer = _spawn_road_unit("jammer", 90.0, 24.0)
		_spawn_gap = SPAWN_GAP
	elif stars >= 4 and not is_instance_valid(interceptor) and _spawn_gap <= 0.0 and _interceptor_cd <= 0.0:
		interceptor = Interceptor.new()
		interceptor.mgr = self
		add_child(interceptor)
		interceptor.global_position = _air_spawn(dp, cam, 45.0, 10.0)
		_spawn_gap = SPAWN_GAP
	elif stars >= 5 and not is_instance_valid(helicopter) and _spawn_gap <= 0.0:
		helicopter = Helicopter.new()
		helicopter.mgr = self
		add_child(helicopter)
		helicopter.global_position = _air_spawn(dp, cam, 130.0, 40.0)
		_spawn_gap = SPAWN_GAP
	# The patrol car follows if you've moved on.
	if is_instance_valid(patrol) and patrol.state == "parked" and patrol.parked_t > 6.0 and last_known.distance_to(patrol.global_position) > 70.0:
		var lane = _lane_to(last_known, 110.0, 9.0, patrol.global_position)
		if lane.size() >= 2:
			patrol.reroute(lane)
			patrol.parked_t = 0.0


func _spawn_road_unit(kind: String, approach: float, stop_back: float) -> Node3D:
	var lane = _lane_to(last_known, approach, stop_back)
	if lane.size() < 2:
		_no_road_cd[kind] = _now + 8.0
		return null
	var u = RoadUnit.new()
	u.kind = kind
	u.mgr = self
	add_child(u)
	u.set_path(lane)
	return u


func _air_spawn(dp: Vector3, cam: Camera3D, dist: float, up: float) -> Vector3:
	var back = Vector3(0, 0, 1)
	if cam:
		back = cam.global_basis.z
		back.y = 0.0
		back = back.normalized() if back.length() > 0.1 else Vector3(0, 0, 1)
	var p = dp + back * dist
	var g = TQ.surface_height(p.x, p.z)
	p.y = maxf(dp.y, (g if not is_nan(g) else dp.y)) + up
	return p


## A lane path (driving order) along the nearest road to `target`: starts
## `approach` m back along the road (off screen if it can), ends `stop_back`
## m short of the point nearest the target, on the right-hand lane.
func _lane_to(target: Vector3, approach: float, stop_back: float, from_hint = null) -> PackedVector3Array:
	var out = PackedVector3Array()
	var roads = _roads()
	if roads == null or roads.index == null:
		return out
	var idx = roads.index
	var n = idx.nearest(Vector2(target.x, target.z), 200.0)
	if n.road < 0:
		return out
	var rd = idx.roads[n.road]
	var sarr: PackedFloat32Array = rd.s
	var total = sarr[sarr.size() - 1]
	var s_hit = lerpf(sarr[n.i], sarr[n.i + 1], n.t)
	var cam = get_viewport().get_camera_3d()
	var best = []
	var best_score = -INF
	for dir in [1.0, -1.0]:
		var s0 = clampf(s_hit - dir * approach, 0.0, total)
		var s1 = clampf(s_hit - dir * stop_back, 0.0, total)
		var length = (s1 - s0) * dir
		if length < 12.0:
			continue
		var start = _road_point(rd, s0)
		var score = length
		if cam and cam.is_position_in_frustum(start + Vector3(0, 1, 0)) and start.distance_to(cam.global_position) < 160.0:
			score -= 80.0
		if from_hint != null:
			score -= (from_hint as Vector3).distance_to(start) * 0.5
		if score > best_score:
			best_score = score
			best = [s0, s1, dir]
	if best.is_empty():
		return out
	var s0f: float = best[0]
	var s1f: float = best[1]
	var dirf: float = best[2]
	var steps = maxi(2, int(absf(s1f - s0f) / 5.0))
	var narrow = float(rd.w[n.i]) < 5.0
	for k in steps + 1:
		var sv = lerpf(s0f, s1f, float(k) / steps)
		var p = _road_point(rd, sv)
		var p2 = _road_point(rd, clampf(sv + dirf * 1.0, 0.0, total))
		var f = Vector2(p2.x - p.x, p2.z - p.z)
		if f.length() > 0.01:
			f = f.normalized()
			var right = Vector2(-f.y, f.x)
			var off = 0.8 if narrow else 1.6
			p += Vector3(right.x, 0, right.y) * off
		out.append(p + Vector3(0, 0.05, 0))
	return out


func _road_point(rd: Dictionary, sv: float) -> Vector3:
	var sarr: PackedFloat32Array = rd.s
	var i = clampi(sarr.bsearch(sv) - 1, 0, sarr.size() - 2)
	var f = clampf((sv - sarr[i]) / maxf(sarr[i + 1] - sarr[i], 0.001), 0.0, 1.0)
	var a: Vector2 = rd.pts[i]
	var b: Vector2 = rd.pts[i + 1]
	var q = a.lerp(b, f)
	return Vector3(q.x, lerpf(rd.y[i], rd.y[i + 1], f), q.y)


## A net from `from` toward `at` (with a little lead). Called by deputies,
## the interceptor and the helicopter after their tell.
func fire_net(from: Vector3, at: Vector3, _shooter = null) -> void:
	if not can_capture() or not nets_enabled:
		return
	var n = NetScript.new()
	n.mgr = self
	n.drone = drone
	var dist = from.distance_to(at)
	var tflight = dist / NetScript.SPEED
	var aim = at + drone.linear_velocity * tflight * 0.25
	var dir = (aim - from).normalized()
	n.velocity = dir * NetScript.SPEED + Vector3(0, NetScript.DROP * tflight * 0.5, 0)
	add_child(n)
	n.global_position = from
	Sfx.play3d(self, "net", from, 0.0, randf_range(0.9, 1.1), 80.0)


func warn_net(_from: Vector3, text := "NET INCOMING! Dodge!") -> void:
	if ui:
		ui.set_warning("wanted_net", text)
	_warn_net_t = 1.4


func can_capture() -> bool:
	return _capture_t <= 0.0 and is_instance_valid(drone) and not drone.dead and suppressed == "" and heat > 0.0


## A net reached the drone.
func net_hit(_net) -> void:
	if not can_capture():
		return
	var frac = float(drone.power_cell) / maxf(float(drone.max_power_cell), 1.0)
	if frac > TANGLE_POWER:
		tangle_t = TANGLE_TIME
		Sfx.play2d(self, "tangle", -2.0)
		if "shake" in drone:
			drone.shake = 0.25
		if ui:
			ui.toast("Tangled! Your props chew through the net...", 2.5)
		report_mischief("net_escape", drone.global_position)
	else:
		capture()


func bump_drone(dir: Vector3, cost: float, text: String) -> void:
	var side = Vector3(dir.x, 0, dir.z).normalized()
	var dp = drone.global_position
	var q = dp + side * 7.0
	if side.length() < 0.5 or TQ.water_distance(q.x, q.z) < 6.0:
		side = Vector3.ZERO
	var v = side * 5.0 + Vector3.UP * 3.0
	drone.linear_velocity = v
	drone.last_velocity = v          # a shove, not a crash: no impact damage
	drone.power_cell = maxf(minf(drone.power_cell, 5.0), drone.power_cell - cost)
	drone.shake = 0.3
	Sfx.play2d(self, "tonk", -4.0, 0.8)
	if ui:
		ui.toast(text, 2.0)
	witness = WITNESS


func on_interceptor_down(_who) -> void:
	_interceptor_cd = INTERCEPTOR_RESPAWN
	if ui:
		ui.banner("Interceptor down!", "It drops a crystal. The sheriff is NOT amused.")


func on_jammer_down(_who) -> void:
	if ui:
		ui.toast("Jammer dish knocked out! Picture's back.", 3.0)


func radio(text: String, force := false) -> void:
	if not force and _radio_cd > 0.0:
		return
	_radio_cd = 4.0
	Sfx.play2d(self, "radio%d" % (randi() % 3), -14.0, randf_range(0.95, 1.05))
	if ui:
		ui.toast("Dispatch: " + text, 3.5)


# =====================================================================================
# Capture
# =====================================================================================

func capture() -> void:
	if _capture_t > 0.0:
		return
	captures += 1
	_capture_t = CAPTURE_TIME
	var c = int(drone.inventory.get("crystals", 0)) if drone.inventory else 0
	_capture_amount = mini(int(floor(c * CONFISCATE[clampi(stars, 0, 5)])), CONFISCATE_CAP)
	state = "captured"
	drone.spawn_grace = CAPTURE_TIME + 2.0    # no "crash" damage from the sudden stop
	drone.linear_velocity = Vector3.ZERO
	drone.freeze = true
	Sfx.play2d(self, "impound", -2.0)
	if ui:
		ui.banner("DRONE IMPOUNDED!", "Caught in a sheriff's net. Off to the impound lot...")
		ui.set_warning("wanted_net", "")


func _capture_step(delta: float) -> void:
	_capture_t -= delta
	_update_overlay()
	if _capture_t > 0.0:
		return
	if drone.inventory:
		drone.inventory["crystals"] = maxi(0, int(drone.inventory.get("crystals", 0)) - _capture_amount)
	var home: Vector3 = world.spawn.global_position if world and world.get("spawn") else drone.global_position
	drone.freeze = false
	drone.global_position = home
	drone.rotation = Vector3(0.0, drone.rotation.y, 0.0)
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.last_velocity = Vector3.ZERO
	drone.motor_thrust = 0.0
	drone.spawn_grace = 2.0
	drone.reset_physics_interpolation()
	if drone.has_method("save_game"):
		drone.save_game()
	# Responders are done: gone at once (you're home).
	for r in [patrol, jammer, interceptor, helicopter] + leaving:
		if is_instance_valid(r):
			r.queue_free()
	leaving.clear()
	var amount = _capture_amount
	clear_heat("")
	tangle_t = 0.0
	if ui:
		ui.toast("Released with a warning. The sheriff kept %d crystals as a fine. Fly nice!" % amount if amount > 0 else "Released with a warning. Fly nice!", 4.0)


# =====================================================================================
# Jammer, overlay, HUD
# =====================================================================================

func _update_jam(dp: Vector3) -> void:
	var j = 0.0
	if is_instance_valid(jammer):
		j = jammer.jam_amount(dp)
	jam = clampf(j * 1.15, 0.0, 0.85)
	if campaign and "extra_static" in campaign:
		if jam > 0.0 or _jam_set:
			campaign.extra_static = jam
			_jam_set = jam > 0.0
	if ui:
		ui.set_warning("wanted_jam", "SIGNAL JAMMED - shoot the truck's dish!" if jam > 0.25 else "")


func _update_overlay() -> void:
	var want = tangle_t > 0.0 or _capture_t > 0.0
	if not want:
		if _overlay:
			_overlay.visible = false
		return
	if _overlay == null or not is_instance_valid(_overlay):
		var cam = drone.get("camera")
		if cam == null:
			return
		_overlay = MeshInstance3D.new()
		_overlay.mesh = NetScript.web_mesh()
		_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_overlay.position = Vector3(0, 0, -0.14)
		_overlay.scale = Vector3.ONE * 0.16
		cam.add_child(_overlay)
	_overlay.visible = true
	_overlay.rotation.z = _now * (0.5 if _capture_t > 0.0 else 2.0)


func _update_hud(delta: float) -> void:
	_warn_net_t -= delta
	if _warn_net_t <= 0.0 and _warn_net_t > -1.0 and ui:
		ui.set_warning("wanted_net", "")
		_warn_net_t = -2.0
	_hud_t -= delta
	if _hud_t > 0.0:
		return
	_hud_t = 0.1
	var blink = state == "searching" or state == "cooling"
	var caption = ""
	match state:
		"chase":
			caption = "WANTED"
		"searching":
			caption = "SEARCHING - stay out of sight (%d s)" % int(ceil(search_time() - unseen))
		"cooling":
			caption = "LOSING THEM..."
		"captured":
			caption = "IMPOUNDED"
	var s = stars if state != "captured" else maxi(stars, 1)
	if ui and ui.has_method("set_wanted"):
		ui.set_wanted(s, blink, caption)
		if state == "searching":
			ui.set_warning("wanted", "")
	else:
		if _own_hud == null:
			_own_hud = CanvasLayer.new()
			_own_hud.layer = 5
			add_child(_own_hud)
			_own_widget = StarsWidget.new()
			_own_widget.anchor_left = 0.5
			_own_widget.anchor_right = 0.5
			_own_widget.offset_left = -125
			_own_widget.offset_right = 125
			_own_widget.offset_top = 14
			_own_hud.add_child(_own_widget)
		_own_widget.set_state(s, blink, caption)


# =====================================================================================
# Status
# =====================================================================================

func get_status() -> Dictionary:
	var rs = []
	for r in [patrol, jammer, interceptor, helicopter]:
		if is_instance_valid(r):
			rs.append(r.status())
	return {"stars": stars, "heat": heat, "state": state, "unseen": unseen, "search_time": search_time(),
		"suppressed": suppressed, "responders": rs, "last_mischief": last_mischief, "captures": captures,
		"escapes": escapes, "tangled": maxf(tangle_t, 0.0), "jam": jam,
		"usec_avg": stat_usec_total / maxi(stat_frames, 1), "usec_max": stat_usec_max}


func spark(pos: Vector3) -> void:
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 10
	p.lifetime = 0.5
	var m = BoxMesh.new()
	m.size = Vector3(0.02, 0.02, 0.08)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.8, 0.3)
	m.material = mat
	p.mesh = m
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -9.8, 0)
	add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
