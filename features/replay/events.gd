extends Node
## Random valley events: a light director that now and then starts ONE short,
## optional event near the pilot, so familiar places change.
##
## Flow. Every THINK seconds (a Timer; nothing per frame while idle) the
## director checks the cooldown and the blockers, picks an event that suits
## where the drone is (surface / town / Candy City / hive) and offers it: a
## toast, and a marker on the HUD's NEARBY tier (features/ui/goals.gd asks
## goal_candidates() of every node in group "goal_source"). Fly to it and it
## becomes the HUD's activity (ui.set_activity) with its own timer. Ignore
## it and it goes away after OFFER_TIME.
##
## Never during: flight training, a wanted level, the Mothership fight, the
## story's ending sequence, another activity (race, delivery, hoop trail,
## side-story step), the first two campaign steps, or between the surface
## and the hive. Underground only the hive's own event runs; in the Sky City
## only the Candy City's.
##
## Economy (docs/ECONOMY.md anti-farm rules): an event pays base_pay the
## first time, PAY_REPEAT[1] of it the second time and PAY_REPEAT[2] from
## then on; only a success pays. After any event nothing starts for
## COOLDOWN seconds of real time (saved as a unix time, so reloading does
## not skip it), the same event never runs twice in a row, nor within
## SAME_EVENT_GAP. At about one event per eight minutes that is under
## 10 crystals a minute.
##
## Saved in drone.inventory["replay"]: events {id: {"done", "last"}},
## next_event, last_event.

const EVENTS := [
	{"id": "lost_dog", "where": ["surface"], "script": "res://features/replay/events/ev_lost_dog.gd"},
	{"id": "balloons", "where": ["surface", "town"], "script": "res://features/replay/events/ev_balloons.gd"},
	{"id": "storm_chase", "where": ["surface"], "script": "res://features/replay/events/ev_storm_chase.gd"},
	{"id": "ufo_raid", "where": ["surface"], "script": "res://features/replay/events/ev_ufo_raid.gd"},
	{"id": "meteors", "where": ["surface", "town"], "script": "res://features/replay/events/ev_meteors.gd"},
	{"id": "turkeys", "where": ["town"], "script": "res://features/replay/events/ev_turkeys.gd"},
	{"id": "kite", "where": ["surface", "town"], "script": "res://features/replay/events/ev_kite.gd"},
	{"id": "photo", "where": ["surface"], "script": "res://features/replay/events/ev_photo.gd"},
	{"id": "rc_car", "where": ["surface", "town"], "script": "res://features/replay/events/ev_rc_car.gd"},
	{"id": "sprinkle_rush", "where": ["candy"], "script": "res://features/replay/events/ev_sprinkle_rush.gd"},
	{"id": "hive_tremor", "where": ["hive"], "script": "res://features/replay/events/ev_hive_tremor.gd"},
]

const THINK := 2.0
const FIRST_DELAY := 120.0          # seconds after loading before the first event
const OFFER_TIME := 75.0
const COOLDOWN := {"success": [360.0, 560.0], "fail": [300.0, 480.0], "timeout": [300.0, 480.0],
	"expired": [200.0, 320.0], "cancel": [120.0, 200.0]}
const SAME_EVENT_GAP := 1500.0
const PAY_REPEAT := [1.0, 0.6, 0.4]
const LEAVE_DIST := 650.0
const TOWN_CENTRE := Vector2(31, 520)
const TOWN_RADIUS := 380.0

signal event_started(id: String)
signal event_finished(id: String, result: String, crystals: int)

var replay: Node = null
var current: Node3D = null         # the event on offer or running
var offer_left := 0.0
var stat_log: Array = []           # [id, result, crystals] this session (tests)
var _uptime := 0.0
var _timer: Timer
var _hud_t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("goal_source")
	add_to_group("valley_events")
	_rng.randomize()
	set_process(false)
	_timer = Timer.new()
	_timer.wait_time = THINK
	_timer.timeout.connect(_think)
	add_child(_timer)
	_timer.start()


func now() -> float:
	return Time.get_unix_time_from_system()


# --- Blockers ----------------------------------------------------------------------

## Things no event may run alongside ("" = clear). These also cancel a
## running event.
func hard_block() -> String:
	var w = replay.world
	var d = replay.drone
	if d == null or not is_instance_valid(d):
		return "no drone"
	if w.has_meta("training_active") and bool(w.get_meta("training_active")):
		return "training"
	var tr = get_tree().get_first_node_in_group("training")
	if tr != null and tr.has_method("is_active") and tr.is_active():
		return "training"
	var wanted = get_tree().get_first_node_in_group("wanted")
	if wanted != null and wanted.has_method("get_status") and int(wanted.get_status().get("stars", 0)) > 0:
		return "wanted"
	if w.get("boss_max_life") != null:
		return "boss"
	var ufos = w.get("ufos")
	if ufos != null and ufos.get_child_count() > 0:
		return "boss"
	var story = get_tree().get_first_node_in_group("story")
	if story != null and str(story.get("_end")) != "" and story.get("_end") != null:
		return "ending"
	return ""


## Everything that stops a NEW event ("" = clear).
func blocked() -> String:
	var hb = hard_block()
	if hb != "":
		return hb
	var d = replay.drone
	if bool(d.get("dead")):
		return "dead"
	if int(float(replay.inv().get("campaign_step", 0))) < 2:
		return "early game"
	if replay.ghosts != null and replay.ghosts.run_id != "":
		return "timed run"
	var u = replay.ui()
	if u != null and u.get("activities") is Dictionary and not u.activities.is_empty():
		return "activity"
	var missions = replay.world.get_node_or_null("missions")
	if missions != null and missions.get("activity") != null:
		return "mission"
	var q = get_tree().get_first_node_in_group("quests")
	if q != null and q.has_method("is_talking") and q.is_talking():
		return "dialogue"
	if where() == "":
		return "nowhere"
	return ""


## The kind of place the drone is in: surface / town / candy / hive, or ""
## (the shafts between the surface and the hive, the open sky).
func where() -> String:
	var p: Vector3 = replay.drone.global_position
	if p.y < -100.0:
		return "hive"
	if p.y < -55.0:
		return ""
	if p.y > 300.0:
		return "candy" if city() != null else ""
	if p.y > 200.0:
		return ""
	if Vector2(p.x, p.z).distance_to(TOWN_CENTRE) < TOWN_RADIUS:
		return "town"
	return "surface"


## The Candy City (features/candy_city), when it is built and awake.
func city() -> Node3D:
	var loader = replay.world.get_node_or_null("city_loader")
	if loader == null:
		return null
	for c in loader.get_children():
		if c.has_method("sprinkle_storm") and bool(c.get("built")) and bool(c.get("active")):
			return c
	return null


# --- Picking and starting -----------------------------------------------------------

func _think() -> void:
	_uptime += THINK
	if current != null or replay == null or not replay.started:
		return
	if _uptime < FIRST_DELAY or now() < float(replay.state().get("next_event", 0.0)):
		return
	if blocked() != "":
		return
	var def = pick(where())
	if def.is_empty():
		return
	if not start(str(def.id)):
		# No good spot this time: look again in a little while.
		replay.state()["next_event"] = now() + 45.0


func rec(id: String) -> Dictionary:
	var ev: Dictionary = replay.state().events
	if not (ev.get(id) is Dictionary):
		ev[id] = {"done": 0, "last": 0}
	return ev[id]


func candidates(place: String) -> Array:
	var out = []
	var last = str(replay.state().get("last_event", ""))
	for def in EVENTS:
		if not (place in def.where) or def.id == last:
			continue
		if now() - float(rec(def.id).last) < SAME_EVENT_GAP:
			continue
		# No UFO raids before the story has introduced them (features/story).
		if def.id == "ufo_raid":
			var story = get_tree().get_first_node_in_group("story")
			if story != null and story.has_method("raid_chance") and story.raid_chance() <= 0.0:
				continue
		out.append(def)
	return out


func pick(place: String) -> Dictionary:
	var c = candidates(place)
	if c.is_empty():
		return {}
	# Events not done yet come up first.
	var fresh = c.filter(func(d): return int(rec(d.id).done) == 0)
	var pool = fresh if not fresh.is_empty() and _rng.randf() < 0.7 else c
	return pool[_rng.randi() % pool.size()]


func def_of(id: String) -> Dictionary:
	for def in EVENTS:
		if def.id == id:
			return def
	return {}


## Offer event `id` now (the director's own checks are the caller's job).
## False if it found no place to happen.
func start(id: String) -> bool:
	var def = def_of(id)
	if def.is_empty() or current != null:
		return false
	var ev: Node3D = load(def.script).new()
	ev.id = id
	ev.name = "event_" + id
	ev.director = self
	ev.replay = replay
	ev.world = replay.world
	ev.drone = replay.drone
	ev.rng.seed = _rng.randi()
	replay.holder.add_child(ev)
	if not ev.setup():
		ev.cleanup()
		ev.queue_free()
		return false
	current = ev
	offer_left = OFFER_TIME
	ev.state = "offered"
	set_process(true)
	replay.toast(ev.announce, 6.0)
	print("[replay] event offered: ", id)
	event_started.emit(id)
	return true


## What event `id` pays now, given its base pay: full the first time, less on repeats.
func pay_for(id: String, base: int) -> int:
	var n = int(rec(id).done)
	return int(round(base * float(PAY_REPEAT[mini(n, PAY_REPEAT.size() - 1)])))


# --- Running -------------------------------------------------------------------------

func _process(delta: float) -> void:
	var ev = current
	if ev == null:
		set_process(false)
		return
	var hb = hard_block()
	if hb != "":
		finish("cancel", "")
		return
	if ev.dist_to(ev.marker_pos()) > LEAVE_DIST:
		finish("expired" if ev.state == "offered" else "fail", "" if ev.state == "offered" else "You left the %s behind." % ev.title.to_lower())
		return
	if ev.state == "offered":
		offer_left -= delta
		if ev.engaged():
			ev.state = "active"
			ev.time_left = ev.duration
			ev.begin()
			_hud(true)
		elif offer_left <= 0.0:
			finish("expired", "")
		return
	ev.time_left -= delta
	ev.tick(delta)
	if current != ev:
		return
	if ev.time_left <= 0.0:
		ev.timeout()
		return
	_hud_t -= delta
	if _hud_t <= 0.0:
		_hud(false)


func _hud(first: bool) -> void:
	_hud_t = 0.25
	var u = replay.ui()
	var ev = current
	if u == null or ev == null or not u.has_method("set_activity"):
		return
	u.set_activity("valley_event", {"head": "VALLEY EVENT", "title": ev.title,
		"detail": ev.detail,
		"target": ev.marker_pos(), "label": ev.label if ev.label != "" else ev.title,
		"timer": ev.fmt_time(ev.time_left), "timer_sub": ev.progress, "urgent": ev.time_left < 15.0})
	if first:
		replay.toast(ev.title + ": " + ev.detail, 5.0)


## The HUD's nearby marker while the event is on offer (group "goal_source").
func goal_candidates() -> Array:
	var ev = current
	if ev == null or ev.state != "offered":
		return []
	return [{"tier": 21, "key": "valley_event", "head": "VALLEY EVENT  ·  %s" % ev.fmt_time(offer_left),
		"title": ev.title, "detail": ev.detail, "target": ev.marker_pos(), "label": ev.label if ev.label != "" else ev.title}]


## End the current event. Only "success" pays.
func finish(result: String, text := "") -> void:
	var ev = current
	if ev == null:
		return
	current = null
	set_process(false)
	var was_active = ev.state == "active"
	ev.state = "done"
	ev.result = result
	var st = replay.state()
	var r = rec(ev.id)
	var crystals = 0
	if result == "success":
		crystals = pay_for(ev.id, int(ev.base_pay))
		r.done = int(r.done) + 1
		replay.pay(crystals)
	r.last = int(now())
	st["last_event"] = ev.id
	var cd: Array = COOLDOWN.get(result, COOLDOWN.fail)
	st["next_event"] = int(now() + _rng.randf_range(cd[0], cd[1]))
	replay.save()
	var u = replay.ui()
	if u != null and u.has_method("clear_activity"):
		u.clear_activity("valley_event")
	if result == "success":
		replay.banner(ev.title.to_upper() + "  ·  DONE", "%s  +%d crystals" % [text, crystals])
	elif text != "" and (was_active or result == "fail"):
		replay.toast("%s: %s" % [ev.title, text], 4.5)
	stat_log.append([ev.id, result, crystals])
	print("[replay] event ", ev.id, " -> ", result, " +", crystals)
	ev.cleanup()
	# The props stay (a cheering kid, the tree the kite was in) until the pilot
	# has flown off, or for two minutes: a tree that vanishes the moment the
	# job is done looks like a bug. A failed event clears away at once.
	var keep = 120 if result == "success" else 2
	var at: Vector3 = ev.marker_pos()
	var age = [0]
	var tm = Timer.new()
	tm.wait_time = 1.0
	ev.add_child(tm)
	tm.timeout.connect(func():
		age[0] += 1
		var d = replay.drone
		var far = d != null and is_instance_valid(d) and d.global_position.distance_to(at) > 90.0
		if age[0] >= keep or (far and age[0] >= 5):
			ev.queue_free())
	tm.start()
	event_finished.emit(ev.id, result, crystals)


func _exit_tree() -> void:
	if current != null and is_instance_valid(current):
		current.cleanup()
