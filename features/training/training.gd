extends Node3D
## Flight training (group "training"). Every NEW save starts here: a welcome
## dialog offers "Training (recommended)", "Test out" or "Skip training", and
## the pause menu can skip or replay it at any time.
##
## State lives in drone.inventory["training"]:
##   {"state": "pending" | "active" | "exam" | "done" | "skipped",
##    "step": int (the lesson to resume at), "via": "course" | "exam",
##    "rewarded": bool}
## save_slots.gd create() writes {"state": "pending"} into a new save. A save
## without the key is an old save: nothing starts by itself (the pause menu's
## "Replay training" still works).
##
## The course is built on flat, clear ground near the home pad (nothing is
## levelled; every prop sits on the terrain as it is): a gold beacon, a
## landing pad, four hoops, an aim spot, balloons and a crystal.
##
## Lessons (each one detects the real thing; nothing can be failed):
##   hover, yaw, marker, land, hoops, aim, shoot, crystal, battery, done
## Test out: 3 hoops and 3 balloons inside EXAM_TIME seconds.
##
## While training runs (is_active()):
##   * features/ui/goals.gd shows only goal() on the objective card, and
##     ui.tour_active is true, which quiets the wanted system, side stories
##     and the job givers' markers;
##   * both spawners are held (spawn_counter), the Mothership's cooldown is
##     pushed forward, weather wind / rain drain are switched off, hoop trail
##     runs are cancelled and the campaign's own "learn to fly" step waits;
##   * the power cell never drops below POWER_FLOOR, so a crash can't kill;
##   * world meta "training_active" is true (for hooks in spawner / world).
##
## Instanced under "world" (startup_screen.gd adds it if world.tscn doesn't).

const TQ = preload("res://features/terrain/terrain_query.gd")
const Ground = preload("res://features/indoor/ground.gd")
const Trail = preload("res://features/hoops/trail.gd")
const HoopLook = preload("res://features/hoops/hoop_look.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Controls = preload("res://features/frontend/controls_map.gd")
const Menu = preload("res://features/training/training_menu.gd")
const VoiceLines = preload("res://features/voice/voice_lines.gd")
const CrystalScene = preload("res://crystal.tscn")

const KEY := "training"
const STEPS := ["hover", "yaw", "marker", "land", "hoops", "aim", "shoot", "crystal", "battery", "done"]
const TITLES := {
	"hover": "Lift off and hover", "yaw": "Turn on the spot", "marker": "Fly to the beacon",
	"land": "Land on the pad", "hoops": "Fly the hoops", "aim": "Aim mode",
	"shoot": "Pop the balloons", "crystal": "Grab the crystal", "battery": "Battery check", "done": "Done",
}
const REWARD := 25
const HOVER_TIME := 3.0
const AIM_TIME := 2.5
const EXAM_TIME := 150.0
const EXAM_HOOPS := 3
const EXAM_TARGETS := 3
const POWER_FLOOR := 30.0

const HOOP_RADIUS := 1.3
const PAD_RADIUS := 1.3
const COURSE_LEN := 48.0
const COURSE_HALF_W := 6.0
const SITE_MIN_R := 14
const SITE_MAX_R := 94
## Distances along the course from the beacon: pad, hoops, aim spot, balloons.
const PAD_T := 7.0
const HOOPS_T := [14.0, 20.0, 26.0, 32.0]
const HOOPS_SIDE := [0.0, 1.5, -1.5, 0.0]
const STATION_T := 38.0
const TARGETS_T := 47.0
const TARGETS_SIDE := [-3.3, -1.1, 1.1, 3.3]
const TARGETS_UP := [1.7, 2.6, 2.1, 3.0]
const TARGET_COLORS := [Color(1.0, 0.25, 0.25), Color(1.0, 0.8, 0.15), Color(0.3, 0.75, 1.0), Color(0.5, 1.0, 0.4)]

var world: Node = null
var drone: RigidBody3D = null
var ui: Node = null
var menu: CanvasLayer = null

var mode := ""              # "" (not running), "course" or "exam"
var step := 0
var site := {}              # layout: see _layout()
var course: Node3D = null   # the props
var hoop_meshes: Array = []
var hoop_next := 0
var hoops_needed := 4
var targets: Array = []     # live balloon nodes
var popped := 0
var targets_needed := 4
var exam_left := 0.0
var _goal := {}
var _started := false
var held := false             # in the dogfight arena: see hold()
var _wait := 0.0
var _acc := 0.0             # hover / aim seconds
var _yaw_prev := 0.0
var _yaw_total := 0.0
var _face_t := 0.0
var _land_t := 0.0
var _last_pos = null
var _crystal: Node = null
var _crystal_base := 0
var _crystal_gone_t := 0.0
var _ui_t := 0.0
var _was_dead := false
var _saved_weather := {}
var _ctl_cache := {}
var _ctl_t := 0.0
var _beacon: Node3D = null
var _station_ring: Node3D = null


func _ready() -> void:
	add_to_group("training")
	world = _find_world()
	menu = Menu.new()
	menu.name = "training_menu"
	add_child(menu)
	menu.chosen.connect(choose)


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _exit_tree() -> void:
	if mode != "":
		_suppress(false)


# =============================================================================
# Public API
# =============================================================================

## True while lessons or the test are running.
func is_active() -> bool:
	return mode != ""


## "" for an old save that never had training.
func state() -> String:
	return str(_st().get("state", ""))


## What the objective card shows (features/ui/goals.gd).
func goal() -> Dictionary:
	return _goal


## The welcome / out-of-time dialogs end here ("course", "exam" or "skip").
func choose(what: String) -> void:
	match what:
		"course":
			start_course(0)
		"exam":
			start_exam()
		_:
			skip()


## The lessons stand still while the player is in the dogfight arena.
func hold(on: bool) -> void:
	held = on
	_last_pos = null
	_ctl_t = 0.0
	if on and ui and ui.has_method("set_prompt"):
		ui.set_prompt("training", "")


func replay() -> void:
	start_course(0)


func start_course(from_step := 0) -> void:
	if not _resolve():
		return
	_stop()
	_build_course()
	mode = "course"
	hoops_needed = HOOPS_T.size()
	targets_needed = TARGETS_SIDE.size()
	step = clampi(from_step, 0, STEPS.size() - 2)
	_suppress(true)
	var hello = "Welcome to flight training. Take your time - you can't fail."
	if step > 0:
		hello = "Welcome back. Picking up at lesson %d." % (step + 1)
	_coach(hello)
	_enter_step()
	_toast(hello)
	print("[training] course from step ", step)


func start_exam() -> void:
	if not _resolve():
		return
	_stop()
	_build_course()
	mode = "exam"
	hoops_needed = EXAM_HOOPS
	targets_needed = EXAM_TARGETS
	exam_left = EXAM_TIME
	hoop_next = 0
	_last_pos = null
	_spawn_targets(EXAM_TARGETS)
	_beacon.visible = false
	_station_ring.visible = true
	_refresh_hoops()
	drone.inventory["using"] = "gun"
	_suppress(true)
	_write_state("exam", 0)
	_toast("Test out: fly the 3 hoops and pop the 3 balloons. Any order.")
	print("[training] exam started")


## Leave training now (pause menu "Skip training", or the dialog).
func skip() -> void:
	if not _resolve():
		return
	_stop()
	var st = _st_w()
	st["state"] = "skipped"
	st["step"] = 0
	_complete_learn()
	drone.save_game()
	_toast("Training skipped. Replay it any time from the pause menu.")
	print("[training] skipped")


func get_status() -> Dictionary:
	return {"mode": mode, "state": state(), "step": step, "step_id": STEPS[step] if mode == "course" else "",
		"hoop_next": hoop_next, "hoops_needed": hoops_needed, "popped": popped, "targets_needed": targets_needed,
		"exam_left": exam_left, "site": site, "menu": menu.kind if menu.visible else ""}


## "W / S" and "Left stick Y" for a flight axis; every key and every pad
## button bound to any other action. Returns [keyboard, gamepad].
static func bindings(action: String) -> Array:
	for r in Controls.REBINDABLE:
		if r.action == action and r.get("axis", false):
			return [Controls.describe_cell(r, false), Controls.describe_cell(r, true)]
	var kb: Array = []
	var pad: Array = []
	if InputMap.has_action(action):
		for e in InputMap.action_get_events(action):
			var s = Controls.describe(e)
			var into = pad if Controls.is_pad_event(e) else kb
			if not (s in into):
				into.append(s)
	return [" / ".join(kb) if not kb.is_empty() else "-", " or ".join(pad) if not pad.is_empty() else "-"]


static func control_text(label: String, action: String) -> String:
	# Only the device in use (features/frontend/prompts.gd follows the last input).
	return preload("res://features/frontend/prompts.gd").control_text(label, action)


## Cached control_text / bindings (the lessons ask every tick); refreshed
## every couple of seconds so a rebind in the pause menu shows up.
func _ctl(label: String, action: String) -> String:
	var k = label + "|" + action
	if not _ctl_cache.has(k):
		_ctl_cache[k] = control_text(label, action)
	return _ctl_cache[k]


func _keys(action: String) -> Array:
	if not _ctl_cache.has(action):
		_ctl_cache[action] = bindings(action)
	return _ctl_cache[action]


# =============================================================================
# State
# =============================================================================

func _resolve() -> bool:
	if world == null:
		world = _find_world()
	if world == null:
		return false
	if drone == null or not is_instance_valid(drone):
		var d = world.get("drone")
		if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary) or d.get("tutorial_mode"):
			return false
		drone = d
	if ui == null or not is_instance_valid(ui):
		ui = get_tree().get_first_node_in_group("ui_hud")
	return true


func _st() -> Dictionary:
	if drone == null or not (drone.get("inventory") is Dictionary):
		return {}
	var s = drone.inventory.get(KEY)
	return s if s is Dictionary else {}


func _st_w() -> Dictionary:
	if not (drone.inventory.get(KEY) is Dictionary):
		drone.inventory[KEY] = {}
	return drone.inventory[KEY]


func _write_state(s: String, at_step: int) -> void:
	var st = _st_w()
	st["state"] = s
	st["step"] = at_step
	drone.save_game()


func _toast(text: String, secs := 0.0) -> void:
	if ui and ui.has_method("toast"):
		ui.set("training_voice", true)
		ui.toast(text, secs)
		ui.set("training_voice", false)
	elif world and world.has_method("message"):
		world.message(text)


## The coach's voice (features/voice). queue: after what is being said now.
## The message itself still goes through _toast / the lesson card.
func _coach(text: String, queue := false) -> void:
	var voice = get_node_or_null("/root/Voice")
	if voice != null and text != "":
		voice.say(VoiceLines.COACH, text, {"queue": queue})


func _sfx(kind: String) -> void:
	var fe = get_node_or_null("/root/Frontend")
	if fe:
		fe.sfx(kind)


## The campaign's first objective is "Learn to fly": training covers it.
func _complete_learn() -> void:
	var inv = drone.inventory
	if world.get_node_or_null("campaign") != null and int(inv.get("campaign_step", 0)) == 0:
		inv["campaign_step"] = 1


func _finish(via: String) -> void:
	var st = _st_w()
	var first = not bool(st.get("rewarded", false))
	st["state"] = "done"
	st["via"] = via
	st["step"] = 0
	var sub = "The valley is yours."
	if first:
		st["rewarded"] = true
		drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + REWARD
		sub = "+%d crystals   ·   The valley is yours." % REWARD
	_complete_learn()
	_stop()
	drone.save_game()
	_sfx("start")
	if ui and ui.has_method("banner"):
		ui.banner("TEST PASSED" if via == "exam" else "TRAINING COMPLETE", sub)
	else:
		_toast("Training complete. " + sub)
	print("[training] finished via ", via)


func _stop() -> void:
	if mode != "":
		_suppress(false)
	mode = ""
	_goal = {}
	if ui and ui.has_method("set_prompt"):
		ui.set_prompt("training", "")
	_free_course()


# =============================================================================
# Distractions
# =============================================================================

func _suppress(on: bool) -> void:
	if world == null or not is_instance_valid(world):
		return
	world.set_meta("training_active", on)
	var wx = get_tree().get_first_node_in_group("weather") if is_inside_tree() else null
	if wx != null:
		if on and _saved_weather.is_empty():
			for k in ["rain_drain", "wind_coupling"]:
				if k in wx:
					_saved_weather[k] = wx.get(k)
					wx.set(k, 0.0)
		elif not on:
			for k in _saved_weather:
				wx.set(k, _saved_weather[k])
			_saved_weather.clear()


func _hold_distractions() -> void:
	for n in ["spawner", "Spawner"]:
		var sp = world.get_node_or_null(n)
		if sp != null and "spawn_counter" in sp:
			sp.spawn_counter = maxf(sp.spawn_counter, 5.0)
	var now = Time.get_ticks_msec() / 1000.0
	if float(world.get_meta("boss_cooldown_until", 0.0)) < now + 30.0:
		world.set_meta("boss_cooldown_until", now + 60.0)
	var camp = world.get_node_or_null("campaign")
	if camp != null and "learn_hover" in camp:
		camp.learn_hover = 0.0
	var hoops = get_tree().get_first_node_in_group("hoops")
	if hoops != null and hoops.get("run_trail") != null and hoops.has_method("cancel"):
		hoops.cancel()
	# Training wheels: a crash costs power, but never the drone.
	var floor_p = POWER_FLOOR if not (mode == "course" and STEPS[step] == "battery") else 15.0
	if drone.power_cell < floor_p:
		drone.power_cell = floor_p


# =============================================================================
# Main loop
# =============================================================================

func _physics_process(delta: float) -> void:
	if held:
		return
	if not _started:
		# A friend's invite comes first; the welcome waits (netplay/invites.gd).
		var inv = get_node_or_null("/root/Frontend/invites")
		if inv != null and inv.pending != 0:
			return
		_try_begin(delta)
		return
	if mode == "" or not is_instance_valid(drone):
		return
	_hold_distractions()
	_ctl_t -= delta
	if _ctl_t <= 0.0:
		_ctl_t = 2.0
		_ctl_cache.clear()
	if drone.dead:
		_was_dead = true
		_last_pos = null
		return
	if _was_dead:
		_was_dead = false
		_toast("No harm done - crashes happen. Back to it!")
	if mode == "exam":
		_tick_exam(delta)
	else:
		_tick_course(delta)
	_last_pos = drone.global_position
	_ui_t -= delta
	if _ui_t <= 0.0 and mode != "":
		_ui_t = 0.1
		if ui and ui.has_method("set_prompt"):
			ui.set_prompt("training", str(_goal.get("controls", "")), float(_goal.get("progress", -1.0)))


func _try_begin(delta: float) -> void:
	if not _resolve():
		return
	var host = world.get_parent()
	if host != null and host.has_method("is_ready"):
		if not host.is_ready():
			return
	else:
		_wait += delta
		if _wait < 1.0:
			return
	_started = true
	var request = str(host.get("training_request")) if host != null and host.get("training_request") != null else ""
	var s = state()
	if request == "replay":
		start_course(0)
	elif s == "pending" or s == "exam":
		_open_menu("welcome")
	elif s == "active":
		start_course(int(_st().get("step", 0)))


## The dialog pauses the game; the HUD (paused with it) would sit behind it
## showing a stale card, so hide it. ui.gd shows itself again on resume.
func _open_menu(kind: String) -> void:
	if ui != null and is_instance_valid(ui):
		ui.visible = false
	menu.open(kind, str(drone.inventory.get("name", "")))


func _set_goal(title: String, detail: String, controls: String, target = null, label := "", progress := -1.0) -> void:
	_goal = {"head": "TRAINING  %d/%d" % [step + 1, STEPS.size()], "title": title, "detail": detail,
		"controls": controls, "target": target, "label": label, "progress": progress, "timer": "", "timer_sub": "", "urgent": false}


func _enter_step() -> void:
	_acc = 0.0
	_face_t = 0.0
	_land_t = 0.0
	_yaw_total = 0.0
	_yaw_prev = drone.global_rotation.y
	_last_pos = null
	hoop_next = 0
	var id = STEPS[step]
	_beacon.visible = id in ["hover", "yaw", "marker"]
	_station_ring.visible = id in ["aim", "shoot"]
	_clear_targets()
	if id == "shoot":
		drone.inventory["using"] = "gun"
		_spawn_targets(targets_needed)
	if id == "crystal":
		_crystal_base = int(drone.inventory.get("crystals", 0))
		_spawn_crystal()
	if id == "battery":
		drone.power_cell = minf(drone.power_cell, drone.max_power_cell * 0.45)
	_refresh_hoops()
	_write_state("active", step)
	_coach(str(VoiceLines.TRAINING.get(id, "")), true)


func _advance(praise: String) -> void:
	_sfx("select")
	print("[training] step done: ", STEPS[step])
	step += 1
	if STEPS[step] == "done":
		_finish("course")
		return
	_coach(praise, true)
	_toast(praise, 3.0)
	_enter_step()


func _flat_dist(p: Vector3) -> float:
	var d = drone.global_position - p
	return Vector2(d.x, d.z).length()


func _height_above_ground() -> float:
	var from = drone.global_position
	var q = PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -15.0, 0), 1)
	q.exclude = [drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	return 99.0 if hit.is_empty() else from.y - hit.position.y


func _tick_course(delta: float) -> void:
	var id = STEPS[step]
	var title = TITLES[id]
	var grounded = drone.touching_ground()
	var dp = drone.global_position
	match id:
		"hover":
			var h = _height_above_ground()
			if not grounded and h > 0.35 and h < 12.0 and drone.linear_velocity.length() < 2.0:
				_acc += delta
			var detail = "Ease the throttle up until you float, then hold steady for %d seconds. A hover is about three-quarters throttle." % int(HOVER_TIME)
			if _acc > 0.0:
				detail = "That's it! Hold it steady: %.1f / %.0f s" % [minf(_acc, HOVER_TIME), HOVER_TIME]
			_set_goal(title, detail, _ctl("Throttle", "throttle"), null, "", _acc / HOVER_TIME)
			if _acc >= HOVER_TIME:
				_advance("Nice hover! That's the hardest part.")
		"yaw":
			var yaw = drone.global_rotation.y
			_yaw_total += absf(angle_difference(_yaw_prev, yaw))
			_yaw_prev = yaw
			var to = site.beacon - dp
			var fwd = -drone.global_transform.basis.z
			var off = Vector2(fwd.x, fwd.z).angle_to(Vector2(to.x, to.z)) if Vector2(to.x, to.z).length() > 3.0 else 0.0
			var facing = absf(off) < deg_to_rad(18.0)
			_face_t = _face_t + delta if facing else 0.0
			var turned = _yaw_total > deg_to_rad(40.0)
			var detail = "Yaw swings your nose left and right. Turn until you're looking at the gold beacon."
			if facing and not turned:
				detail = "You're already facing the beacon. Swing your nose away and back to feel the yaw."
			_set_goal(title, detail, _ctl("Yaw", "yaw"), site.beacon + Vector3(0, 2.0, 0), "Beacon",
				clampf(1.0 - absf(off) / PI, 0.0, 1.0))
			if turned and _face_t > 0.6:
				_advance("Good. Nose on target.")
		"marker":
			_set_goal(title, "Tip forward a little and fly to the gold beacon. Small stick moves - a whoop is light and quick.",
				_ctl("Forward / back", "pitch") + "\n" + _ctl("Strafe", "roll"),
				site.beacon + Vector3(0, 2.0, 0), "Beacon")
			if _flat_dist(site.beacon) < 3.0 and absf(dp.y - site.beacon.y) < 10.0:
				_advance("You made it! Now for a landing.")
		"land":
			var on_pad = grounded and _flat_dist(site.pad) < PAD_RADIUS and dp.y > site.pad.y - 0.4 and dp.y < site.pad.y + 0.7
			_land_t = _land_t + delta if on_pad and drone.linear_velocity.length() < 0.6 else 0.0
			# (The pop-up under the card is the landing instruction itself, with
			# the throttle's binding: it used to say just "Throttle: W / S".)
			_set_goal(title, "Line up over the blue pad just ahead, ease the throttle down and settle onto it. Bounced off? Just hop back on.",
				_ctl("Land on the blue pad - ease the throttle down", "throttle"), site.pad + Vector3(0, 0.3, 0), "Pad")
			if _land_t > 0.4:
				_advance("Smooth landing!")
		"hoops":
			_check_hoops()
			_set_goal(title, "Lift off and thread the hoops. The gold one is next. Missed? Circle back - there's no clock.   Hoop %d of %d" % [mini(hoop_next + 1, hoops_needed), hoops_needed],
				_ctl("Forward / back", "pitch") + "\n" + _ctl("Yaw", "yaw"),
				site.hoops[mini(hoop_next, hoops_needed - 1)], "Hoop %d" % (hoop_next + 1), float(hoop_next) / hoops_needed)
			if hoop_next >= hoops_needed:
				_advance("All %d hoops! You're flying." % hoops_needed)
		"aim":
			var aiming = Input.is_action_pressed("aim")
			if aiming and not grounded:
				_acc += delta
			var detail = "Hold aim and the drone hovers by itself so you can line up a shot. Hold it for %d seconds." % int(ceil(AIM_TIME))
			if grounded:
				detail = "Lift off first, then hold aim: the drone will hover by itself."
			elif aiming:
				detail = "Hands off the throttle - it's holding height for you.  %.1f / %.1f s" % [minf(_acc, AIM_TIME), AIM_TIME]
			_set_goal(title, detail, _ctl("Hold to aim", "aim"), site.station, "Aim spot", _acc / AIM_TIME)
			if _acc >= AIM_TIME:
				_advance("That's aim mode. Now let's shoot something.")
		"shoot":
			var turn = _keys("roll")
			var tilt = _keys("pitch")
			_set_goal(title, "Keep holding aim. Turn with %s (pad: %s), tilt the gun with %s (pad: %s), put the crosshair on a balloon and fire.   %d of %d popped" % [turn[0], turn[1], tilt[0], tilt[1], popped, targets_needed],
				_ctl("Hold to aim", "aim") + "\n" + _ctl("Fire", "fire"),
				_nearest_target(), "Balloon", float(popped) / targets_needed)
			if popped >= targets_needed:
				_advance("Sharp shooting!")
		"crystal":
			var have = int(drone.inventory.get("crystals", 0))
			if _crystal == null or not is_instance_valid(_crystal) or _crystal.get("collected") == true:
				_crystal_gone_t += delta
				if _crystal_gone_t > 5.0 and have <= _crystal_base:
					_spawn_crystal()
			_set_goal(title, "Crystals are the valley's money. Fly straight into this one to pick it up.",
				_ctl("Forward / back", "pitch"), site.crystal, "Crystal")
			if have > _crystal_base:
				_advance("Got it! Spend crystals at the hobby shop by the home pad.")
		"battery":
			var frac = clampf(drone.power_cell / drone.max_power_cell, 0.0, 1.0)
			_set_goal(title, "Flying and shooting drain the battery (bottom right), and crashes cost power too. Land anywhere and it recharges fast. Land now and watch it fill.   %d%%" % int(frac * 100.0),
				_ctl("Land anywhere - ease the throttle down", "throttle"), null, "", frac)
			if drone.landed and frac >= 0.9:
				_advance("")


func _tick_exam(delta: float) -> void:
	exam_left -= delta
	_check_hoops()
	if hoop_next >= hoops_needed and popped >= targets_needed:
		_finish("exam")
		return
	if exam_left <= 0.0:
		print("[training] exam failed (time)")
		_stop()
		_write_state("pending", 0)
		_open_menu("failed")
		return
	var target = site.hoops[hoop_next] if hoop_next < hoops_needed else _nearest_target()
	var label = "Hoop %d" % (hoop_next + 1) if hoop_next < hoops_needed else "Balloon"
	_goal = {"head": "TEST OUT", "title": "3 hoops and 3 balloons",
		"detail": "Hoops %d/%d   ·   Balloons %d/%d\nFly the gold hoop next; pop the balloons past the last hoop." % [mini(hoop_next, hoops_needed), hoops_needed, mini(popped, targets_needed), targets_needed],
		"controls": _ctl("Hold to aim", "aim") + "\n" + _ctl("Fire", "fire"),
		"target": target, "label": label,
		"progress": float(mini(hoop_next, hoops_needed) + mini(popped, targets_needed)) / (hoops_needed + targets_needed),
		"timer": "%d:%02d" % [int(exam_left) / 60, int(exam_left) % 60], "timer_sub": "to pass the test",
		"urgent": exam_left < 15.0}


func _check_hoops() -> void:
	if hoop_next >= hoops_needed or _last_pos == null:
		return
	var p0: Vector3 = _last_pos
	var p1 = drone.global_position
	if p0.distance_to(p1) > 5.0:
		return # a respawn, not a flight
	var c: Vector3 = site.hoops[hoop_next]
	var n: Vector3 = site.forward
	var d0 = (p0 - c).dot(n)
	var d1 = (p1 - c).dot(n)
	if (d0 < 0.0) == (d1 < 0.0):
		return
	var x = p0.lerp(p1, d0 / (d0 - d1))
	if x.distance_to(c) > HOOP_RADIUS + 0.08:
		return
	hoop_next += 1
	_sfx("toggle")
	_refresh_hoops()
	if hoop_next < hoops_needed:
		_toast("Hoop %d of %d" % [hoop_next, hoops_needed], 1.6)


func _nearest_target():
	var best = null
	var best_d = INF
	for t in targets:
		if is_instance_valid(t) and not t.get_meta("popped", false):
			var d = drone.global_position.distance_to(t.global_position)
			if d < best_d:
				best_d = d
				best = t.global_position
	return best


# =============================================================================
# Site
# =============================================================================

func _ground(space, x: float, z: float, hint: float) -> float:
	return Ground.height(world, space, x, z, true, hint)


## Flat, dry, clear ground for the course near the home pad: the least
## relief (plus a little for distance), away from water, roads and
## buildings, and with nothing (trees, props) in the flight line.
func _pick_site() -> Dictionary:
	var home: Vector3 = world.spawn.global_position
	var space = get_world_3d().direct_space_state
	var fps = TQ.building_footprints(world)
	var cands: Array = []
	for r in range(SITE_MIN_R, SITE_MAX_R + 1, 8):
		for k in 12:
			var ang = k * TAU / 12.0 + r * 0.13
			var dir = Vector2(cos(ang), sin(ang))
			var a = Vector2(home.x, home.z) + dir * r
			var relief = _site_relief(a, dir, home.y, fps, space)
			if relief >= 0.0:
				cands.append({"a": a, "dir": dir, "score": relief + r * 0.03})
	cands.sort_custom(func(p, q): return p.score < q.score)
	var first = {}
	for i in mini(cands.size(), 20):
		var lay = _layout(cands[i].a, cands[i].dir, home.y, space)
		if lay.is_empty():
			continue
		if first.is_empty():
			first = lay
		if lay.blocked == 0:
			print("[training] site %d of %d: %s score %.2f" % [i, cands.size(), str(cands[i].a), cands[i].score])
			return lay
	if first.is_empty():
		# No ground known anywhere: straight out from the pad at pad height.
		first = _layout(Vector2(home.x + SITE_MIN_R, home.z), Vector2(1, 0), home.y, null)
	push_warning("training: no fully clear site; using the flattest one and clearing its trees")
	var inst = world.get_node_or_null("VoxelLodTerrain/VoxelInstancer")
	if inst != null and inst.has_method("remove_instances_in_sphere"):
		for p in first.path:
			inst.remove_instances_in_sphere(p, 3.5)
	return first


## Height range over the course strip, or -1 if it is wet, on a road, in a
## building or has no ground.
func _site_relief(a: Vector2, dir: Vector2, hint: float, fps: Array, space) -> float:
	var side = Vector2(-dir.y, dir.x)
	var lo = INF
	var hi = -INF
	for i in 9:
		var t = COURSE_LEN * i / 8.0
		for s in [-COURSE_HALF_W, 0.0, COURSE_HALF_W]:
			var p = a + dir * t + side * s
			if TQ.available() and (TQ.is_wet(p.x, p.y) or TQ.water_distance(p.x, p.y) < 6.0):
				return -1.0
			var y = _ground(space, p.x, p.y, hint)
			if is_nan(y):
				return -1.0
			if TQ.point_in_building(Vector3(p.x, y, p.y), fps, 5.0):
				return -1.0
			lo = minf(lo, y)
			hi = maxf(hi, y)
		var c = a + dir * t
		if TQ.road_distance(world, c.x, c.y, 40.0) < COURSE_HALF_W + 3.0:
			return -1.0
	return hi - lo if hi - lo < 6.0 else -1.0


## Where everything goes for a beacon at `a` and a course heading `dir`.
## {beacon, pad (top centre), hoops, station, targets, crystal, forward,
##  path (the flight line), blocked (obstructed checks)}. {} without ground.
func _layout(a: Vector2, dir: Vector2, hint: float, space) -> Dictionary:
	var f = Vector3(dir.x, 0, dir.y)
	var s = Vector3(-dir.y, 0, dir.x)
	var a3 = Vector3(a.x, 0, a.y)
	var at = func(t: float, side: float, up: float):
		var p = a3 + f * t + s * side
		var y = _ground(space, p.x, p.z, hint) if space != null else hint
		if is_nan(y):
			return null
		return Vector3(p.x, y + up, p.z)
	var lay = {"forward": f, "side": s, "hoops": [], "targets": []}
	lay["beacon"] = at.call(0.0, 0.0, 0.0)
	var pad = at.call(PAD_T, 0.0, 0.0)
	if lay.beacon == null or pad == null:
		return {}
	for off in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var rim = at.call(PAD_T + off.x * PAD_RADIUS, off.y * PAD_RADIUS, 0.0)
		if rim != null:
			pad.y = maxf(pad.y, rim.y)
	pad.y += 0.2
	lay["pad"] = pad
	for i in HOOPS_T.size():
		var h = at.call(HOOPS_T[i], HOOPS_SIDE[i], 2.2)
		if h == null:
			return {}
		lay.hoops.append(h)
	lay["station"] = at.call(STATION_T, 0.0, 2.0)
	lay["crystal"] = at.call(STATION_T, -4.0, 1.3)
	if lay.station == null or lay.crystal == null:
		return {}
	for i in TARGETS_SIDE.size():
		var t = at.call(TARGETS_T, TARGETS_SIDE[i], TARGETS_UP[i])
		if t == null:
			return {}
		lay.targets.append(t)
	var path = [lay.beacon + Vector3(0, 2.0, 0), pad + Vector3(0, 1.5, 0)]
	path.append_array(lay.hoops)
	path.append(lay.station)
	lay["path"] = path
	lay["blocked"] = _blocked(lay, space) if space != null else 0
	return lay


## How many clearance checks something is in the way of.
func _blocked(lay: Dictionary, space) -> int:
	var n = 0
	var ex = [drone.get_rid()]
	var segs = []
	for i in lay.path.size() - 1:
		for side in [-1.4, 0.0, 1.4]:
			segs.append([lay.path[i] + lay.side * side, lay.path[i + 1] + lay.side * side])
	for t in lay.targets:
		segs.append([lay.station, t])
	segs.append([lay.station, lay.crystal])
	for sg in segs:
		var q = PhysicsRayQueryParameters3D.create(sg[0], sg[1], 1)
		q.exclude = ex
		if not space.intersect_ray(q).is_empty():
			n += 1
	# Nothing overhead either (a tree canopy, a roof).
	for p in lay.path:
		var q = PhysicsRayQueryParameters3D.create(p + Vector3(0, 14.0, 0), p, 1)
		q.exclude = ex
		if not space.intersect_ray(q).is_empty():
			n += 1
	return n


# =============================================================================
# Props
# =============================================================================

static func _glow(color: Color, energy := 1.5, alpha := 1.0, additive := false) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	if alpha < 1.0 or additive:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.disable_fog = true
	return m


func _mesh(parent: Node, mesh: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = at
	return mi


func _text(parent: Node, text: String, at: Vector3, color := Color(1, 1, 1)) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.006
	l.font_size = 56
	l.outline_size = 12
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0)
	l.visibility_range_end = 60.0
	parent.add_child(l)
	l.global_position = at
	return l


func _ring(parent: Node, radius: float, color: Color, at: Vector3) -> MeshInstance3D:
	var t = TorusMesh.new()
	t.inner_radius = radius - 0.07
	t.outer_radius = radius + 0.07
	t.rings = 40
	t.ring_segments = 6
	return _mesh(parent, t, _glow(color, 2.0), at)


func _build_course() -> void:
	if course != null and is_instance_valid(course):
		return
	if site.is_empty():
		site = _pick_site()
	course = Node3D.new()
	course.name = "course"
	add_child(course)
	# Beacon: a gold light pillar on a ground ring.
	_beacon = Node3D.new()
	_beacon.name = "beacon"
	course.add_child(_beacon)
	_beacon.global_position = site.beacon
	var beam = CylinderMesh.new()
	beam.top_radius = 0.2
	beam.bottom_radius = 0.55
	beam.height = 18.0
	beam.radial_segments = 10
	beam.cap_top = false
	beam.cap_bottom = false
	_mesh(_beacon, beam, _glow(Color(1.0, 0.8, 0.2), 1.0, 0.4, true), site.beacon + Vector3(0, 9.0, 0))
	_ring(_beacon, 2.6, Color(1.0, 0.8, 0.2), site.beacon + Vector3(0, 0.25, 0))
	# Landing pad: solid, so a landing is a real landing.
	var pad = StaticBody3D.new()
	pad.name = "training_pad"
	course.add_child(pad)
	pad.global_position = site.pad - Vector3(0, 0.6, 0)
	var shape = CylinderShape3D.new()
	shape.radius = PAD_RADIUS
	shape.height = 1.2
	var cs = CollisionShape3D.new()
	cs.shape = shape
	pad.add_child(cs)
	var disc = CylinderMesh.new()
	disc.top_radius = PAD_RADIUS
	disc.bottom_radius = PAD_RADIUS + 0.15
	disc.height = 1.2
	var pad_mat = StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.12, 0.3, 0.55)
	pad_mat.roughness = 0.8
	_mesh(pad, disc, pad_mat, pad.global_position)
	_ring(pad, PAD_RADIUS - 0.2, Color(0.3, 0.8, 1.0), site.pad + Vector3(0, 0.02, 0))
	_ring(pad, 0.35, Color(0.3, 0.8, 1.0), site.pad + Vector3(0, 0.02, 0))
	_text(pad, "LANDING PAD", site.pad + Vector3(0, 1.6, 0), Color(0.6, 0.9, 1.0))
	# Hoops.
	hoop_meshes.clear()
	var hb = Basis.looking_at(site.forward, Vector3.UP) * Basis(Vector3.RIGHT, PI / 2.0)
	for i in site.hoops.size():
		var m = _mesh(course, Trail.torus(HOOP_RADIUS), Trail.mat("idle"), site.hoops[i])
		m.name = "hoop_%d" % i
		m.global_transform = Transform3D(hb, site.hoops[i])
		hoop_meshes.append(m)
	# Aim spot.
	_station_ring = Node3D.new()
	_station_ring.name = "aim_spot"
	course.add_child(_station_ring)
	var sg = site.station - Vector3(0, 1.8, 0)
	_ring(_station_ring, 1.2, Color(0.4, 1.0, 0.5), sg)
	_text(_station_ring, "AIM FROM HERE", sg + Vector3(0, 0.9, 0), Color(0.6, 1.0, 0.7))
	_station_ring.visible = false
	_refresh_hoops()


func _free_course() -> void:
	_clear_targets()
	if _crystal != null and is_instance_valid(_crystal) and _crystal.get("collected") != true:
		_crystal.queue_free()
	_crystal = null
	if course != null and is_instance_valid(course):
		course.queue_free()
	course = null
	hoop_meshes.clear()
	_beacon = null
	_station_ring = null


func _refresh_hoops() -> void:
	var live = mode == "exam" or (mode == "course" and STEPS[step] == "hoops")
	# The look every hoop course shares (features/hoops/hoop_look.gd): gold
	# next, orange after it, the rest pale. (It used to paint every hoop
	# after the next one orange.)
	for i in hoop_meshes.size():
		var m: MeshInstance3D = hoop_meshes[i]
		HoopLook.paint_one(m, HoopLook.kind(i, hoop_next) if live else "idle")
		m.visible = m.visible and i < hoops_needed


func _clear_targets() -> void:
	for t in targets:
		if is_instance_valid(t):
			t.queue_free()
	targets.clear()
	popped = 0


func _spawn_targets(count: int) -> void:
	_clear_targets()
	var ball = SphereMesh.new()
	ball.radius = 0.45
	ball.height = 1.0
	var string = CylinderMesh.new()
	string.top_radius = 0.012
	string.bottom_radius = 0.012
	string.height = 1.0
	var string_mat = StandardMaterial3D.new()
	string_mat.albedo_color = Color(0.9, 0.9, 0.9)
	for i in count:
		# The middle ones first when there are fewer than four.
		var k = i if count >= TARGETS_SIDE.size() else i + 1 if i < 2 else 0
		var t = Node3D.new()
		t.name = "training_balloon_%d" % i
		course.add_child(t)
		t.global_position = site.targets[k]
		_mesh(t, ball, _glow(TARGET_COLORS[k % TARGET_COLORS.size()], 0.7), site.targets[k])
		var st = _mesh(t, string, string_mat, site.targets[k] - Vector3(0, (TARGETS_UP[k] + 0.5) * 0.5, 0))
		st.scale.y = TARGETS_UP[k] - 0.5
		var hit_shape = SphereShape3D.new()
		hit_shape.radius = 0.55
		AirsoftBody.make(t, hit_shape, Transform3D.IDENTITY, func(_p, _f, _s): _pop(t), "training_target")
		targets.append(t)


func _pop(t: Node3D) -> void:
	if not is_instance_valid(t) or t.get_meta("popped", false):
		return
	t.set_meta("popped", true)
	popped += 1
	_sfx("toggle")
	for c in t.get_children():
		if c is StaticBody3D:
			c.queue_free()
	var tw = t.create_tween()
	tw.tween_property(t, "scale", Vector3.ONE * 1.5, 0.07)
	tw.tween_property(t, "scale", Vector3.ONE * 0.01, 0.1)
	tw.tween_callback(t.queue_free)
	if popped < targets_needed:
		_toast("Pop! %d of %d" % [popped, targets_needed], 1.6)


func _spawn_crystal() -> void:
	_crystal_gone_t = 0.0
	_crystal = CrystalScene.instantiate()
	_crystal.value = 5
	_crystal.init_pos = site.crystal
	_crystal.position = site.crystal
	world.add_child(_crystal)
	_crystal.global_position = site.crystal
