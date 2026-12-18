extends Node
## Achievements manager (group "achievements"). Table: achievements_data.gd.
## Steam: steam_bridge.gd (optional at runtime). Page: achievements_page.gd.
##
## Added by pause_screen.gd (_ready) as its child "achievements", so
## world.tscn does not change (the pause screen runs while paused; this node
## is set back to pausable). Off in the tutorial world.
##
## Saved per save in drone.inventory["achievements"]:
##   {"stats": {NAME: number}, "unlocked": {ID: unix time}}
## and account-wide in user://achievements.cfg (achievements_global.gd): an
## achievement toasts (and goes to Steam) the first time it is earned on any
## save. A save that has already earned things when it is first loaded with
## this feature is caught up quietly, with one summary toast.
##
## API (get_tree().get_first_node_in_group("achievements"), or call_group):
##   add_stat(name, amount = 1)   set_stat(name, value)   get_stat(name)
##   event(name)                  unlock(id)              is_unlocked(id)
##
## Where the progress comes from:
##   HOOKS (one line each, in the owning file):
##     features/combat/gun.gd       on_round_hit(body, point, killed)
##     features/wanted/breakable.gd on_mischief(category)   (windows)
##     features/candy_city/candy_city.gd  add_stat("CANDY_BROKEN", 1)
##     crystal.gd                   event("crystal_tongue")
##     features/animals/turkey_flock.gd   event("turkey_mob")
##     features/animals/bear.gd     event("bear_swat")
##     features/bosses/bosses.gd    on_boss_won(id, fight, first), on_boss_failed(id)
##     features/bosses/confection   event("gumbert_bubble")
##     features/combat/paintball.gd on_paint(body)
##     features/combat/shock_pulse.gd, homing_darts.gd   event("shock_pulse" /
##                                  "shock_triple" / "dart_hit")
##     features/roads/road_traffic.gd     on_vehicle_ride(kind)
##     features/wilds/wilds.gd      event("balloon_ride" / "balloons_popped"),
##                                  and "wilds_*" on a find (asks for a poll)
##     features/town/town.gd        on_town_find(kind, id, summary) (the same)
##   WATCHED every physics tick (the drone only): distance, top speed, acro
##     time, the landing, drowning, the aim button, flying through a house or
##     the covered bridge, and what the grabber claw is doing (gun.claw:
##     grabs, a long carry, a long lead, hanging from the hook).
##   POLLED every POLL seconds: the save flags other features already keep
##     (story, relays, hive, candy city, wildlife, parts, training, hoops,
##     deliveries, the showdowns, the three sets of finds, the radio tower's
##     top deck, the meteor shower) and a few group nodes (wanted, townlife, mini_ufos, the
##     Mothership's deck).

const Data = preload("res://features/achievements/achievements_data.gd")
const Global = preload("res://features/achievements/achievements_global.gd")
const SteamBridge = preload("res://features/achievements/steam_bridge.gd")
const StoryData = preload("res://features/story/story_data.gd")
const HiveLayout = preload("res://features/hive/hive_layout.gd")
const Parts = preload("res://features/parts/parts_data.gd")

signal unlocked(id: String)

const KEY := "achievements"
const POLL := 1.5
const FAST_POLL := 0.25
const LONG_SHOT_M := 40.0
const AIM_GRACE := 0.4            # a round fired in aim mode may land just after the button is let go
const UFO_STREAK_N := 3
const UFO_STREAK_WINDOW := 20.0
const LANDING_AIR_TIME := 4.0     # "a proper flight" before the touchdown
const LANDING_MAX_SPEED := 1.0
const TELEPORT_STEP := 3.0        # more than this in one tick is a respawn / fast travel, not flying
const BRIDGE_HALF_WIDTH := 2.5    # covered_bridge.gd WI
const BRIDGE_HEIGHT := 6.7        # covered_bridge.gd RY
const HOUSE_MIN_GAP := 3.0        # entry and exit points at least this far apart = two openings
const CLAW_CARRY_M := 300.0       # "Airmail": one carry, never let go
const CLAW_LEAD_M := 150.0        # "Walkies": an animal on the line
const CLAW_HANG_S := 10.0         # "Hanging Around": on the hook, recharging
const BOSS_IDS := ["rival_race", "chopper", "rival_duel", "confection", "bigfoot", "rival_final"]

var world: Node = null
var drone: Node = null
var steam: Node = null
var started := false
var disabled := false
var toasts_shown := 0             # for tests
var toast_log: Array = []

var _silent := false
var _silent_count := 0
var _pending: Array = []          # ids waiting for their toast
var _toast_gap := 0.0
var _save_t := -1.0
var _poll_t := 0.3
var _fast_t := 0.0
var _jingle: AudioStreamPlayer

# flight
var _last_pos = null
var _was_dead := false
var _dist_acc := 0.0
var _acro_acc := 0.0
var _aim_t := 0.0
var _air_t := 0.0
var _was_touching := true
var _was_grounded := true
var _prev_speed := 0.0
var _td_valid := false
var _td_speed := 0.0
var _td_t := 0.0

# passages (houses, the covered bridge)
var _passages: Array = []         # near ones: {"kind", "inv": Transform3D, "box": AABB, "half": float}
var _pass = null
var _scan_t := 0.0

# the claw (features/combat/claw.gd, watched)
var _claw = null
var _claw_grabs := -1
var _carry_m := 0.0
var _carry_what = null
var _lead_m := 0.0
var _hang_t := 0.0
var _hang_gap := 0.0
var _painted := {}                # instance ids painted this session

# polled
var _ufo_counted := {}
var _ufo_times: Array = []
var _mothership = null
var _wanted_peak := 0
var _wanted_escapes := -1
var _act_last := {}


func _ready() -> void:
	add_to_group("achievements")
	process_mode = Node.PROCESS_MODE_PAUSABLE
	world = _find_world()
	_jingle = AudioStreamPlayer.new()
	_jingle.stream = _jingle_stream()
	_jingle.volume_db = -9.0
	_jingle.bus = &"UI" if AudioServer.get_bus_index("UI") >= 0 else &"Master"
	add_child(_jingle)
	for i in StoryData.STEPS.size():
		_act_last[int(StoryData.STEPS[i].act)] = i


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
	drone = d
	if d.get("tutorial_mode"):
		disabled = true
		return
	_state()
	started = true
	# Anything this save already holds that the account file lacks (a save
	# copied from another machine, a deleted cfg).
	for id in _state().unlocked.keys():
		if Data.get_ach(str(id)).is_empty():
			continue
		Global.add(str(id), int(_state().unlocked[id]))
	steam = SteamBridge.new()
	steam.name = "steam_bridge"
	add_child(steam)
	steam.setup(self)
	# Catch up quietly on what the save has already done.
	_silent = true
	for s in _state().stats.keys():
		_check_stat(str(s))
	_poll()
	_silent = false
	if _silent_count > 0:
		_pending.append("#%d" % _silent_count)
	_silent_count = 0


func _state() -> Dictionary:
	var inv: Dictionary = drone.inventory
	if not (inv.get(KEY) is Dictionary):
		inv[KEY] = {}
	var s: Dictionary = inv[KEY]
	for k in ["stats", "unlocked"]:
		if not (s.get(k) is Dictionary):
			s[k] = {}
	return s


# --- Public API ----------------------------------------------------------------------

func get_stat(stat: String) -> float:
	if not started:
		return 0.0
	return float(_state().stats.get(stat, 0))


func add_stat(stat: String, amount = 1) -> void:
	if not started or not Data.STATS.has(stat):
		return
	set_stat(stat, get_stat(stat) + float(amount))


func set_stat(stat: String, value) -> void:
	if not started or not Data.STATS.has(stat):
		return
	var v = float(value)
	if Data.STATS[stat].get("max", false):
		v = maxf(v, get_stat(stat))
	if is_equal_approx(v, get_stat(stat)) and _state().stats.has(stat):
		return
	_state().stats[stat] = v
	if steam != null:
		steam.on_stat(stat, v)
	_check_stat(stat)


func event(event_name: String) -> void:
	if event_name.begins_with("wilds_"):
		_poll_t = 0.0             # a back-country find: count it now, not in a second
	for id in Data.for_event(event_name):
		if not _have(id):
			unlock(id)


## True if it is unlocked on this account (any save).
func is_unlocked(id: String) -> bool:
	return Global.is_unlocked(id)


## Returns true if it was new for the account (that is when it toasts).
func unlock(id: String) -> bool:
	var a = Data.get_ach(id)
	if a.is_empty():
		push_warning("achievements: unknown id " + id)
		return false
	if started and not _state().unlocked.has(id):
		_state().unlocked[id] = int(Time.get_unix_time_from_system())
		_save_t = 2.0
	if not Global.add(id):
		return false
	if _silent:
		_silent_count += 1
	else:
		_pending.append(id)
	if steam != null:
		steam.on_unlock(id)
	unlocked.emit(id)
	return true


## steam_bridge.gd: Steam already has it (earned on another machine).
func unlock_from_steam(id: String) -> void:
	if Data.get_ach(id).is_empty():
		return
	Global.add(id)


## {"value", "goal"} for a stat achievement in the loaded save, else {}.
func progress(id: String) -> Dictionary:
	var a = Data.get_ach(id)
	if not a.has("stat"):
		return {}
	return {"value": minf(get_stat(a.stat), float(a.goal)), "goal": float(a.goal)}


func get_status() -> Dictionary:
	return {"started": started, "disabled": disabled, "unlocked": Global.count(), "total": Data.LIST.size(),
		"save_unlocked": _state().unlocked.size() if started else 0, "pending_toasts": _pending.size(),
		"steam": steam != null and steam.active()}


func _have(id: String) -> bool:
	if started:
		return _state().unlocked.has(id)
	return Global.is_unlocked(id)


func _check_stat(stat: String) -> void:
	var v = get_stat(stat)
	for id in Data.for_stat(stat):
		if v >= float(Data.get_ach(id).goal) and not _have(id):
			unlock(id)


# --- Hooks ---------------------------------------------------------------------------

## features/combat/gun.gd: a round hit something shootable.
func on_round_hit(_body, point: Vector3, _killed := false) -> void:
	if not started:
		return
	add_stat("AIM_HITS" if _aim_t > 0.0 else "HIP_HITS", 1)
	if is_instance_valid(drone) and drone.global_position.distance_to(point) > LONG_SHOT_M:
		event("long_shot")


## features/wanted/breakable.gd: something breakable broke.
func on_mischief(category: String) -> void:
	if category == "window":
		add_stat("WINDOWS_BROKEN", 1)


## features/bosses/bosses.gd: a showdown was won. `fight` is the boss_base.gd
## node (still alive here); `first` is true for the first win on this save.
func on_boss_won(id: String, fight = null, first := false) -> void:
	if not started:
		return
	event("boss_" + id)
	# First try: no loss since the last win. A win wipes the slate, so a
	# rematch at her ring is a fresh first try (no new game needed).
	if id == "rival_race":
		if get_stat("JINX_RACE_LOSSES") <= 0.0:
			event("jinx_first_try")
		set_stat("JINX_RACE_LOSSES", 0)
	if fight == null or not is_instance_valid(fight):
		return
	# A fight, not a race: nothing of the boss's ever landed (boss_base.hurts).
	if str(fight.get("stage")) != "race" and fight.get("hurts") is int and int(fight.hurts) == 0:
		event("boss_flawless")
	if id == "bigfoot" and fight.get("pelted") is int and int(fight.pelted) == 0:
		event("harold_gentle")


## features/bosses/bosses.gd: a showdown was lost (shot down, left, out-raced).
func on_boss_failed(id: String) -> void:
	if id == "rival_race":
		add_stat("JINX_RACE_LOSSES", 1)


## features/combat/paintball.gd: a paintball landed on `body` (null: nothing).
func on_paint(body) -> void:
	if not started or body == null or not is_instance_valid(body) or not (body is Node):
		return
	if String(body.name).begins_with("VoxelLodTerrain"):
		return                    # the ground is not a "thing"
	# A piece of a boss in a fight (boss_hit.gd; the story gates use it too,
	# but only a boss_base.gd has phases).
	var boss = body.get("boss")
	if boss != null and is_instance_valid(boss) and boss.get("phases") != null and boss.get("over") == false:
		event("paint_boss")
	# Different things: a herd, a car or a person is one thing however many
	# balls it takes (the hitbox's owner), once per session.
	var what = body.get("owner_ref")
	if what == null or not is_instance_valid(what):
		what = boss if boss != null and is_instance_valid(boss) else body
	var key = what.get_instance_id()
	if _painted.has(key):
		return
	if _painted.size() > 400:
		_painted.clear()
	_painted[key] = true
	add_stat("PAINTED", 1)


## features/roads/road_traffic.gd: settled on the roof of a moving vehicle.
func on_vehicle_ride(_kind = "") -> void:
	event("vehicle_ride")


## features/town/town.gd: a stash, an oddity or a set (the poll counts them).
func on_town_find(_kind = "", _id = "", _summary = null) -> void:
	_poll_t = 0.0


## The grabber claw, watched (no hook in claw.gd): `step` is how far the
## drone moved this tick.
func _watch_claw(delta: float, step: float, teleported: bool) -> void:
	if _claw == null or not is_instance_valid(_claw):
		var gun = drone.get("gun")
		_claw = gun.get("claw") if gun != null and is_instance_valid(gun) else null
		_claw_grabs = -1
		if _claw == null:
			return
	var grabs = int(_claw.grabs)
	if _claw_grabs >= 0 and grabs > _claw_grabs:
		event("claw_grab")
	_claw_grabs = grabs
	var state = str(_claw.state)
	var held: Dictionary = _claw.held
	if state == "hold" and not teleported:
		var what = held.get("node")
		if what != _carry_what:
			_carry_what = what
			_carry_m = 0.0
		_carry_m += step
		if _carry_m >= CLAW_CARRY_M:
			event("claw_carry_far")
		# Really in the air under the drone, in the anti-grav bubble.
		if str(held.get("kind", "")) == "animal" and bool(held.get("bubble", false)) \
				and str(held.get("name", "")) in ["Cow", "Duchess"]:
			event("claw_cow")
	elif state != "hold":
		_carry_what = null
		_carry_m = 0.0
	if state == "leash" and not teleported:
		_lead_m += step
		if _lead_m >= CLAW_LEAD_M:
			event("claw_lead")
	elif state != "leash":
		_lead_m = 0.0
	# (At the end of the line the claw flips between "hanging" and a tick of
	# reeling in as the drone sways: only letting go ends the hang.)
	if bool(_claw.hook_hanging):
		_hang_t += delta
		_hang_gap = 0.0
		if _hang_t >= CLAW_HANG_S:
			event("claw_hang")
	else:
		_hang_gap += delta
		if state != "hook" or _hang_gap > 0.5:
			_hang_t = 0.0
		elif _hang_t > 0.0:
			_hang_t += delta


# --- Per tick: the drone -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if disabled:
		return
	if not started:
		_try_start()
		return
	if not is_instance_valid(drone):
		started = false
		return
	var dp: Vector3 = drone.global_position
	var dead = bool(drone.dead)
	if dead and not _was_dead:
		_on_death(dp)
	_was_dead = dead
	if dead:
		_last_pos = null
		_air_t = 0.0
		_td_valid = false
		_pass = null
		return
	_aim_t = AIM_GRACE if Input.is_action_pressed("aim") else _aim_t - delta
	var step = dp.distance_to(_last_pos) if _last_pos != null else 0.0
	_last_pos = dp
	var teleported = step > TELEPORT_STEP
	var speed: float = drone.linear_velocity.length()
	var touching = bool(drone.touching_ground())
	var grounded = bool(drone.on_ground())
	if not grounded and not teleported:
		_dist_acc += step
		if _dist_acc >= 10.0:
			add_stat("DISTANCE_M", floorf(_dist_acc))
			_dist_acc -= floorf(_dist_acc)
		if drone.is_acro():
			_acro_acc += delta
			if _acro_acc >= 5.0:
				add_stat("ACRO_SECONDS", 5)
				_acro_acc -= 5.0
		var kmh = floorf(speed * 3.6)
		if kmh > get_stat("TOP_SPEED_KMH") and speed < 60.0:
			set_stat("TOP_SPEED_KMH", kmh)
	# The landing: a touchdown after a real flight, slow and upright, that
	# comes to rest without a bounce.
	if teleported:
		_air_t = 0.0
		_td_valid = false
	elif touching:
		if not _was_touching:
			_td_valid = _air_t >= LANDING_AIR_TIME
			_td_speed = _prev_speed
			_td_t = 0.0
		_air_t = 0.0
	else:
		_air_t += delta
		if _air_t > 0.3:
			_td_valid = false
	if _td_valid:
		_td_t += delta
		if grounded and not _was_grounded or (grounded and _td_t > 0.2):
			if _td_speed <= LANDING_MAX_SPEED and drone.global_transform.basis.y.y > 0.985:
				event("perfect_landing")
			_td_valid = false
		elif _td_t > 2.5:
			_td_valid = false
	_was_touching = touching
	_was_grounded = grounded
	_prev_speed = speed
	_track_passage(dp, delta, teleported)
	_watch_claw(delta, step, teleported)
	_fast_t -= delta
	if _fast_t <= 0.0:
		_fast_t = FAST_POLL
		_fast_poll(grounded)
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL
		_poll()


func _on_death(dp: Vector3) -> void:
	var water = get_tree().get_first_node_in_group("river_water")
	if water != null and dp.y < water.WATER_Y + 0.3 and dp.y > water.WATER_Y - 6.0 \
			and water.has_method("in_hole") and not water.in_hole(dp.x, dp.z):
		add_stat("DROWNINGS", 1)


# --- Passages: in one opening, out another ---------------------------------------------

func _track_passage(dp: Vector3, delta: float, teleported: bool) -> void:
	if _pass != null:
		if teleported:
			_pass = null
			return
		var lp: Vector3 = _pass.inv * dp
		if (_pass.box as AABB).has_point(lp):
			_pass.last = lp
			_pass.t += delta
			return
		_finish_passage(_pass)
		_pass = null
		return
	_scan_t -= delta
	if _scan_t > 0.0:
		return
	_scan_t = 0.1
	for c in _passages:
		var lp: Vector3 = c.inv * dp
		if (c.box as AABB).has_point(lp):
			_pass = c
			c["entry"] = lp
			c["last"] = lp
			c["t"] = 0.0
			return


func _finish_passage(c: Dictionary) -> void:
	var a: Vector3 = c.entry
	var b: Vector3 = c.last
	if c.kind == "bridge":
		var edge = float(c.half) - 3.0
		if absf(a.x) > edge and absf(b.x) > edge and a.x * b.x < 0.0 and float(c.t) < 30.0:
			event("covered_bridge")
	elif a.distance_to(b) >= HOUSE_MIN_GAP and float(c.t) < 30.0:
		event("house_flythrough")


## The houses and the bridge within reach (rebuilt every POLL seconds).
func _collect_passages(dp: Vector3) -> void:
	var out: Array = []
	var indoor = world.get_node_or_null("indoor")
	if indoor != null and indoor.get("structures") is Dictionary:
		for id in indoor.structures:
			var st = indoor.structures[id]
			var node = st.get("node")
			if node is Node3D and is_instance_valid(node) and st.spec.get("interior") is AABB \
					and node.global_position.distance_to(dp) < 80.0:
				out.append({"kind": "house", "inv": node.global_transform.affine_inverse(), "box": st.spec.interior})
	var town = get_tree().get_first_node_in_group("town")
	if town != null and town.get("houses_info") is Array:
		var tinv: Transform3D = town.global_transform.affine_inverse()
		var lp = tinv * dp
		for hi in town.houses_info:
			var xf = hi.get("xf")
			if not (xf is Transform3D) or (xf.origin as Vector3).distance_squared_to(lp) > 60.0 * 60.0:
				continue
			var dy = float(town._block_dy_for_house(hi)) if town.has_method("_block_dy_for_house") else 0.0
			out.append({"kind": "house", "inv": (hi.inv as Transform3D) * Transform3D(Basis(), Vector3(0, -dy, 0)) * tinv,
				"box": (hi.interior as AABB).grow(-0.1)})
	var poi = get_tree().get_first_node_in_group("poi")
	if poi != null and poi.get("states") is Array:
		for s in poi.states:
			if str(s.get("id", "")) != "covered_bridge" or not s.get("resolved", false):
				continue
			var xf: Transform3D = s.xform
			var half = float(s.site.get("length", 0.0)) * 0.5
			if half > 3.0 and xf.origin.distance_to(dp) < half + 80.0:
				out.append({"kind": "bridge", "inv": xf.affine_inverse(), "half": half,
					"box": AABB(Vector3(-half, 0.05, -BRIDGE_HALF_WIDTH), Vector3(half * 2.0, BRIDGE_HEIGHT, BRIDGE_HALF_WIDTH * 2.0))})
	# Keep the one being flown right now.
	if _pass != null:
		out.append(_pass)
	_passages = out


# --- Polls ---------------------------------------------------------------------------

func _fast_poll(grounded: bool) -> void:
	# UFOs shot down (mini_ufo.gd sets dead when its life runs out).
	for u in get_tree().get_nodes_in_group("mini_ufos"):
		if u.get("dead") == true and not _ufo_counted.has(u.get_instance_id()):
			_ufo_counted[u.get_instance_id()] = true
			add_stat("UFO_KILLS", 1)
			var now = Time.get_ticks_msec() / 1000.0
			_ufo_times.append(now)
			while _ufo_times.size() > UFO_STREAK_N:
				_ufo_times.pop_front()
			if _ufo_times.size() == UFO_STREAK_N and now - float(_ufo_times[0]) <= UFO_STREAK_WINDOW:
				event("ufo_streak")
	if _ufo_counted.size() > 200:
		_ufo_counted.clear()
	# Sitting on the Mothership's landing deck.
	if _mothership != null and is_instance_valid(_mothership):
		if grounded and _mothership.on_deck():
			event("land_mothership")
	# The toast queue.
	if _save_t >= 0.0:
		_save_t -= FAST_POLL
		if _save_t < 0.0 and is_instance_valid(drone) and drone.has_method("save_game"):
			drone.save_game()
	_toast_gap -= FAST_POLL
	if not _pending.is_empty() and _toast_gap <= 0.0:
		_show_toast()


static func _count(v) -> int:
	if v is Array or v is Dictionary:
		return v.size()
	if v is int or v is float:
		return int(v)
	return 0


func _poll() -> void:
	var inv: Dictionary = drone.inventory
	var dp: Vector3 = drone.global_position
	# --- Story and campaign.
	_poll_arena()
	var relays = inv.get("relays_restored")
	set_stat("RELAYS", _count(relays))
	if relays is Array and "cloud_mast" in relays:
		event("cloud_mast")
	if relays is Array and "sutherlin_tower" in relays:
		event("radio_tower")
	if bool(inv.get("sutherlin_tower_top", false)):      # campaign.gd TOWER_TOP_KEY
		event("tower_top")
	# --- Showdowns (features/bosses: one record per boss, Jinx's three in one).
	var rival = inv.get("boss_rival")
	for id in BOSS_IDS:
		var rec = inv.get("boss_" + id)
		if id.begins_with("rival_"):
			rec = rival.get(id.trim_prefix("rival_")) if rival is Dictionary else null
		if rec is Dictionary and bool(rec.get("beaten", false)):
			event("boss_" + id)
	# --- Finds: the back country, Sutherlin's oddities; the meteor shower.
	var wilds = inv.get("wilds")
	if wilds is Dictionary:
		set_stat("WILDS_FINDS", _count(wilds.get("found")))
	var tfinds = inv.get("town_finds")
	if tfinds is Dictionary:
		set_stat("TOWN_ODDITIES", _count(tfinds.get("one")))
	var replay = inv.get("replay")
	var revents = replay.get("events") if replay is Dictionary else null
	var met = revents.get("meteors") if revents is Dictionary else null
	if met is Dictionary and int(met.get("done", 0)) > 0:
		event("meteors")
	if bool(inv.get("campaign_boss_defeated", false)):
		event("mothership_down")
	if bool(inv.get("hive_heart_defeated", false)):
		event("queen_down")
	var story = inv.get("story")
	if story is Dictionary:
		var ending = int(story.get("ending", 0))
		var step = int(story.get("step", 0))
		for act in [1, 2, 3]:
			if ending > 0 or step > int(_act_last.get(act, 9999)):
				event("act_%d" % act)
		if ending >= 2:
			event("the_end")
		set_stat("POST_DONE", _count(story.get("post")))
	# --- The hive.
	set_stat("RESCUED", _count(inv.get("hive_rescued")))
	set_stat("HIVE_FINDS", _count(inv.get("hive_finds")))
	var layer = HiveLayout.layer_of(dp)
	if layer >= 2:
		var hive = get_tree().get_first_node_in_group("hive")
		var gates = hive.get("gates") if hive != null else null
		if gates != null and gates.has_method("layer_open"):
			var passed = 0
			for l in range(2, layer + 1):
				if gates.layer_open(l):
					passed += 1
			set_stat("SIGNAL_LOCKS", passed)
	# --- The Candy City.
	var candy = inv.get("candy_city")
	if candy is Dictionary:
		var races = candy.get("races")
		if races is Dictionary:
			for id in races:
				if float(races[id]) > 0.0:
					event("rival_" + str(id))
		var eggs = candy.get("eggs")
		if eggs is Dictionary and eggs.has("jawbreaker"):
			event("jawbreaker")
		set_stat("CANDY_FINDS", _count(eggs))
		set_stat("GLONK_JOBS", _count(candy.get("jobs")))
	# --- Parts.
	var owned = inv.get("parts_owned")
	if owned is Array:
		if "cloak_sugar" in owned:
			event("cloak")
		for id in owned:
			if int(Parts.get_part(str(id)).get("tier", 0)) >= 4:
				event("tier4_part")
				break
	var loadout = inv.get("loadout")
	if loadout is Dictionary:
		var all4 = true
		for slot in ["props", "motors", "battery", "frame", "shield"]:
			if int(Parts.get_part(str(loadout.get(slot, ""))).get("tier", 0)) < 4:
				all4 = false
		if all4:
			event("tier4_build")
	# --- Training, hoops, missions.
	var training = inv.get("training")
	if training is Dictionary and str(training.get("state", "")) == "done":
		event("training_done")
	var trails = inv.get("hoop_trails")
	if trails is Dictionary:
		var done = 0
		for id in trails:
			if trails[id] is Dictionary and (int(trails[id].get("runs", 0)) > 0 or trails[id].get("best") != null):
				done += 1
		set_stat("HOOP_TRAILS", done)
	set_stat("DELIVERIES", _count(inv.get("missions_deliveries")))
	# --- Wildlife secrets (field_guide.gd).
	var wild = inv.get("wildlife")
	var wdone = wild.get("done") if wild is Dictionary else null
	if wdone is Dictionary:
		for id in ["white_stag", "duchess_lick", "turkey_friend"]:
			if int(wdone.get(id, 0)) > 0:
				event(id)
	if _silent:
		return
	# --- Live nodes (not part of the quiet catch-up).
	var wanted = get_tree().get_first_node_in_group("wanted")
	if wanted != null and wanted.has_method("get_status"):
		var ws: Dictionary = wanted.get_status()
		var stars = int(ws.get("stars", 0))
		set_stat("WANTED_STARS", stars)
		var esc = int(ws.get("escapes", 0))
		if _wanted_escapes < 0:
			_wanted_escapes = esc
		if esc > _wanted_escapes:
			if _wanted_peak >= 1:
				event("escape_sheriff")
			_wanted_escapes = esc
			_wanted_peak = 0
		if str(ws.get("state", "")) == "captured":
			_wanted_peak = 0
		else:
			_wanted_peak = maxi(_wanted_peak, stars)
	var life = get_tree().get_first_node_in_group("townlife")
	if life != null and life.get("shown") is Array:
		var lp: Vector3 = life.to_local(dp)
		for a in life.shown:
			var v = a.get("v")
			if not (v is Dictionary):
				continue
			var d = (v.pos as Vector3).distance_to(lp)
			match str(a.get("kind", "")):
				"cadet":
					if d < 11.0 and str(v.e.get("act", "")) == "salute" and str(v.get("state", "")) != "walk":
						event("met_salute_kid")
				"sleepwalker":
					if d < 10.0:
						event("met_sleepwalker")
				"hatman":
					if d < 30.0 and v.get("hat") is Dictionary and not bool(v.hat.on):
						event("met_hat_man")
	if _mothership == null or not is_instance_valid(_mothership):
		_mothership = null
		for n in world.get_children():
			if n.has_method("on_deck"):
				_mothership = n
				break
	_collect_passages(dp)


# --- The toast -----------------------------------------------------------------------

func _ui() -> Node:
	return get_tree().get_first_node_in_group("ui_hud")


func _show_toast() -> void:
	var ui = _ui()
	if ui != null:
		# ui.gd drops everybody else's messages while flight training talks.
		var goals = ui.get("goals")
		if goals != null and goals.has_method("training") and goals.training() != null:
			return
	var id = str(_pending.pop_front())
	var title = "ACHIEVEMENT UNLOCKED"
	var sub = ""
	if id.begins_with("#"):
		var n = int(id.substr(1))
		title = "ACHIEVEMENTS"
		sub = "%d achievement%s earned on your adventures so far. See them in the pause menu." % [n, "" if n == 1 else "s"]
	else:
		var a = Data.get_ach(id)
		sub = "%s   ·   %s" % [a.title, a.desc]
	toasts_shown += 1
	toast_log.append(id)
	_toast_gap = 1.5
	if ui != null and ui.has_method("banner"):
		ui.banner(title, sub)
	else:
		print("[achievements] ", title, ": ", sub)
	_jingle.play()


## A short rising arpeggio (A major, under the HUD chime's E - A - E).
func _jingle_stream() -> AudioStreamWAV:
	var rate = 22050
	var notes = [440.0, 554.37, 659.25, 880.0, 1108.73]
	var n = int(0.085 * rate)
	var tail = int(0.35 * rate)
	var bytes = PackedByteArray()
	bytes.resize((notes.size() * n + tail) * 2)
	var k = 0
	for j in notes.size():
		var samples = n + (tail if j == notes.size() - 1 else 0)
		for i in samples:
			var t = float(i) / rate
			var env = minf(1.0, t * 300.0) * exp(-t * (5.0 if j == notes.size() - 1 else 14.0))
			var s = sin(TAU * notes[j] * t) * 0.7 + sin(TAU * notes[j] * 2.0 * t) * 0.2
			bytes.encode_s16(k * 2, int(s * env * 0.4 * 32000.0))
			k += 1
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = bytes
	return w


# --- Dogfight arena -----------------------------------------------------------------

## features/dogfight (dogfight.gd on_result -> call_group): one finished match.
## res: won, level (>= 0 on the ladder), stars, falls, kos, acc, shots, champion,
## venue, difficulty (0 Club .. 3 Unfair), online, humans.
func on_dogfight_result(res: Dictionary) -> void:
	if not started:
		return
	add_stat("ARENA_KOS", int(res.get("kos", 0)))
	var online = bool(res.get("online", false))
	var humans = int(res.get("humans", 1))
	if online and humans >= 2:
		event("arena_online")
		if bool(res.get("won", false)):
			event("arena_online_win")
	# (A ladder win below the level its reward needs counts for nothing here: arena.gd "gated".)
	if bool(res.get("won", false)) and not bool(res.get("gated", false)):
		event("arena_win")
		if int(res.get("shots", 0)) >= 20 and float(res.get("acc", 0.0)) >= 40.0:
			event("arena_sharp")
		var s = _state()
		if not (s.get("arena_venues") is Array):
			s["arena_venues"] = []
		var v = str(res.get("venue", ""))
		if v != "" and not (v in s["arena_venues"]):
			s["arena_venues"].append(v)
		set_stat("ARENA_VENUES", (s["arena_venues"] as Array).size())
		if int(res.get("level", -1)) >= 0:
			if int(res.get("falls", 1)) == 0:
				event("arena_flawless")
			if int(res.get("stars", 0)) >= 3:
				event("arena_3star")
			if int(res.get("difficulty", 1)) >= 3:
				event("arena_unfair")
	_poll_arena()


## The ladder's saved progress (also for a save that was champion before
## these achievements existed).
func _poll_arena() -> void:
	var df = drone.inventory.get("dogfight")
	if not (df is Dictionary):
		return
	if bool(df.get("trophy", false)):
		event("arena_champion")
	var levels = df.get("levels")
	if levels is Dictionary:
		var stars = 0
		for k in levels:
			if levels[k] is Dictionary:
				stars += int(levels[k].get("stars", 0))
		set_stat("ARENA_STARS", stars)
