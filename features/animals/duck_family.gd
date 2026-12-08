extends Node3D
## Friendly interaction: a mother duck has lost her ducklings.
## Ducklings are scattered nearby, peeping, with a "?" over them. Fly close to
## one (or press interact near it) and it follows you in a little line. Lead
## each one back to the mother: +10 power per duckling, and when the family is
## complete she gives you a crystal and +20 power.
## A duckling that loses sight of you (>30 m) stops and waits to be picked up.
##
## The mother is a mallard hen, ~0.55 m long (MOTHER_SCALE).
##
## Gunfire nearby: the lost ducklings scatter for a moment. Hit the mother or
## a duckling with an airsoft round (gun-only hitboxes, reactions.gd) and any
## followers lose their trust in you, and the drake arrives, once per family:
## he circles overhead quacking under a red "QUACK!" for DRAKE_TELL seconds
## (the tell), then dive-bombs where you are heading. Move and he misses; a
## hit is a DRAKE_KNOCK m/s bonk (about that much power). Then he leaves.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Rewards = preload("res://features/animals/rewards.gd")
const React = preload("res://features/animals/reactions.gd")
const Grapple = preload("res://features/animals/grapple.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const MOTHER_SCALE := 1.15
const DRAKE_TELL := 1.3
const DRAKE_SPEED := 13.0
const DRAKE_KNOCK := 5.0
const DRAKE_REACH := 0.55

const LOSE_DIST := 30.0
const PICKUP_DIST := 1.8
const INTERACT_DIST := 5.0
const HOME_DIST := 3.5
const SPACING := 0.45

var manager = null
var want := 3
var tries := 0
var ducklings: Array = []   # Array of Dictionary
var followers: Array = []   # Dictionaries, in chain order
var done := false
var mother: Node3D
var mother_mark: Label3D
var quack: AudioStreamPlayer3D
var _quack_t := 2.0
var _sleep_t := 0.0
var _half := false
var _thanks_t := 0.0
var _t := 0.0
var hits := 0
var scatters := 0              # for tests
var drake: Node3D = null
var drake_used := false
var drake_state := ""           # "tell", "dive", "leave"
var drake_hit := false
var _drake_t := 0.0
var _drake_vel := Vector3.ZERO
var _drake_mark: Label3D
var _scatter_t := 0.0
var _scatter_from := Vector3.ZERO
var _shapes: Array = []


var claw := Grapple.new()       # the grabber claw: 0 = the mother, i + 1 = duckling i (grapple.gd)
var _claw_home := Vector3.ZERO  # where the mother was when grabbed: put back there if a drop goes wrong


func keep_alive() -> bool:
	return not followers.is_empty() or drake != null or claw.active()


# --- The grabber claw (features/combat/claw.gd, grapple.gd) ---------------------
# The hitboxes carry meta "claw_owner" / "claw_index" (the ducklings' hitboxes
# hang off their own nodes). Carrying a duckling home in the claw counts; the
# mother can be carried too, and her family comes with her.

func claw_info(index: int) -> Dictionary:
	if index <= 0:
		return {"name": "Mother duck", "mass": 0.12, "hang": 0.4}
	if index > ducklings.size() or ducklings[index - 1]["state"] == "home":
		return {}        # safe at home: leave it be
	return {"name": "Duckling", "mass": 0.03, "hang": 0.3}


func claw_pos(index: int) -> Vector3:
	if index <= 0 or index > ducklings.size():
		return global_position + Vector3(0, 0.2, 0)
	return (ducklings[index - 1]["node"] as Node3D).global_position + Vector3(0, 0.06, 0)


func claw_grabbed(index: int, _drone, lifted: bool) -> void:
	if index <= 0:
		if not claw.owns(0):
			_claw_home = global_position
		claw.grab(0, lifted, global_position)
		quack.pitch_scale = 1.3
		quack.play()
		_quack_t = 0.6
		manager.toast("QUACK. The mother duck would like a word with your manager.")
		return
	var d: Dictionary = ducklings[index - 1]
	claw.grab(index, lifted, (d["node"] as Node3D).global_position)
	followers.erase(d)
	(d["mark"] as Label3D).visible = false
	(d["peep"] as AudioStreamPlayer3D).play()
	manager.toast("Duckling aboard, peeping all the way. Set it down by its mother.")


func claw_hold(_index: int, p: Vector3, pull: float) -> void:
	claw.hold(p, pull)


func claw_released(index: int, velocity: Vector3) -> void:
	claw.release(velocity)
	if index <= 0:
		quack.play()
		return
	var d: Dictionary = ducklings[index - 1]
	d["state"] = "follow"       # near its mother this turns into "home" at once
	if not followers.has(d):
		followers.append(d)
	(d["peep"] as AudioStreamPlayer3D).play()


func _ready() -> void:
	want = randi_range(2, 4)
	mother = Node3D.new()
	add_child(mother)
	mother.rotation.y = randf() * TAU
	mother.scale = Vector3.ONE * MOTHER_SCALE
	_shapes = React.hitbox(self, 0.24, Vector3(0, 0.17, 0), _on_hit)[1]
	var brown := Color(0.5, 0.38, 0.25)
	mother.add_child(Kit.instance("duck_mother", func():
		return [
			[Kit.sphere(0.12), Kit.xf(Vector3(0, 0.12, 0.02), Vector3.ZERO, Vector3(0.85, 0.75, 1.5)), brown],
			[Kit.box(Vector3(0.05, 0.03, 0.08)), Kit.xf(Vector3(0, 0.15, 0.2), Vector3(-25, 0, 0)), Color(0.3, 0.22, 0.15)],
			[Kit.cyl(0.03, 0.04, 0.12), Kit.xf(Vector3(0, 0.24, -0.1)), brown],
			[Kit.sphere(0.055), Kit.xf(Vector3(0, 0.32, -0.12)), Color(0.4, 0.3, 0.2)],
			[Kit.box(Vector3(0.04, 0.015, 0.06)), Kit.xf(Vector3(0, 0.31, -0.19)), Color(0.95, 0.55, 0.1)],
			[Kit.box(Vector3(0.025, 0.01, 0.04)), Kit.xf(Vector3(0.05, 0.12, 0.05)), Color(0.2, 0.3, 0.8)],
			[Kit.box(Vector3(0.025, 0.01, 0.04)), Kit.xf(Vector3(-0.05, 0.12, 0.05)), Color(0.2, 0.3, 0.8)],
		]))
	mother_mark = Kit.marker("Quack?", Color(1, 0.9, 0.3))
	mother_mark.position = Vector3(0, 0.7, 0)
	add_child(mother_mark)
	quack = Kit.player(Kit.chirp("quack", 650, 420, 0.18, 0.45, 40.0), -3.0, 45.0)
	quack.position = Vector3(0, 0.3, 0)
	add_child(quack)


func _make_duckling(p: Vector3) -> void:
	var n := Node3D.new()
	n.top_level = true
	add_child(n)
	n.global_position = p
	n.rotation.y = randf() * TAU
	var body := Kit.instance("duckling", func():
		var y := Color(1.0, 0.85, 0.25)
		return [
			[Kit.sphere(0.045), Kit.xf(Vector3(0, 0.045, 0), Vector3.ZERO, Vector3(0.9, 0.85, 1.2)), y],
			[Kit.sphere(0.03), Kit.xf(Vector3(0, 0.1, -0.03)), y],
			[Kit.box(Vector3(0.02, 0.008, 0.025)), Kit.xf(Vector3(0, 0.097, -0.065)), Color(0.95, 0.5, 0.1)],
			[Kit.sphere(0.006), Kit.xf(Vector3(0.018, 0.11, -0.05)), Color(0.05, 0.05, 0.05)],
			[Kit.sphere(0.006), Kit.xf(Vector3(-0.018, 0.11, -0.05)), Color(0.05, 0.05, 0.05)],
		])
	n.add_child(body)
	var mark := Kit.marker("?", Color(1, 0.95, 0.4))
	mark.position = Vector3(0, 0.35, 0)
	n.add_child(mark)
	var peep := Kit.player(Kit.chirp("peep", 2600, 3400, 0.12), -6.0, 35.0)
	n.add_child(peep)
	var hb := React.hitbox(n, 0.12, Vector3(0, 0.06, 0), _on_hit)
	(hb[0] as Node).set_meta("claw_owner", self)
	(hb[0] as Node).set_meta("claw_index", ducklings.size() + 1)
	_shapes.append(hb[1][0])
	ducklings.append({"node": n, "body": body, "mark": mark, "peep": peep, "state": "lost",
			"ty": p.y, "probe": 0.0, "peep_t": randf_range(0.5, 3.0), "dir": Vector3.FORWARD,
			"wander_t": 0.0, "phase": randf() * TAU, "slot": ducklings.size()})


## Gunfire: the ducklings that are not following you dash about.
func hear_noise(from: Vector3) -> void:
	if _scatter_t <= 0.0:
		scatters += 1
		quack.pitch_scale = 1.3
		quack.play()
	_scatter_t = 2.5
	_scatter_from = from


## An airsoft round landed on the mother or a duckling.
func _on_hit(_point: Vector3, from: Vector3, _shape := 0) -> void:
	hits += 1
	hear_noise(from)
	if not followers.is_empty():
		for d in followers:
			d["state"] = "lost"
		followers.clear()
		manager.say("The ducklings don't trust you any more. You'll have to win them back.", true)
	if drake_used:
		return
	drake_used = true
	_spawn_drake()
	manager.toast("An outraged QUACK from above. The drake has seen everything.")


func _spawn_drake() -> void:
	drake = Node3D.new()
	drake.top_level = true
	add_child(drake)
	var a := randf() * TAU
	drake.global_position = global_position + Vector3(cos(a) * 9.0, 7.0, sin(a) * 9.0)
	drake.scale = Vector3.ONE * MOTHER_SCALE
	drake.add_child(Kit.instance("duck_drake", func():
		var grey := Color(0.72, 0.7, 0.68)
		var green := Color(0.05, 0.35, 0.2)
		return [
			[Kit.sphere(0.12), Kit.xf(Vector3(0, 0, 0.02), Vector3.ZERO, Vector3(0.85, 0.75, 1.5)), grey],
			[Kit.sphere(0.09), Kit.xf(Vector3(0, -0.01, -0.09)), Color(0.4, 0.22, 0.16)],
			[Kit.box(Vector3(0.05, 0.03, 0.08)), Kit.xf(Vector3(0, 0.03, 0.2), Vector3(-25, 0, 0)), Color(0.08, 0.08, 0.08)],
			[Kit.cyl(0.03, 0.04, 0.12), Kit.xf(Vector3(0, 0.04, -0.19), Vector3(-70, 0, 0)), Color(0.95, 0.95, 0.92)],
			[Kit.sphere(0.055), Kit.xf(Vector3(0, 0.07, -0.26)), green],
			[Kit.box(Vector3(0.04, 0.015, 0.07)), Kit.xf(Vector3(0, 0.06, -0.33)), Color(0.9, 0.8, 0.15)],
			[Kit.box(Vector3(0.3, 0.012, 0.13)), Kit.xf(Vector3(0.2, 0.05, 0.0), Vector3(0, 0, 14)), Color(0.5, 0.48, 0.47)],
			[Kit.box(Vector3(0.3, 0.012, 0.13)), Kit.xf(Vector3(-0.2, 0.05, 0.0), Vector3(0, 0, -14)), Color(0.5, 0.48, 0.47)],
			[Kit.box(Vector3(0.1, 0.014, 0.05)), Kit.xf(Vector3(0.18, 0.055, 0.03)), Color(0.2, 0.3, 0.8)],
			[Kit.box(Vector3(0.1, 0.014, 0.05)), Kit.xf(Vector3(-0.18, 0.055, 0.03)), Color(0.2, 0.3, 0.8)],
		]))
	_drake_mark = Kit.marker("QUACK!", Color(1, 0.2, 0.15))
	_drake_mark.position = Vector3(0, 0.5, 0)
	_drake_mark.visible = true
	drake.add_child(_drake_mark)
	drake_state = "tell"
	drake_hit = false
	_drake_t = DRAKE_TELL
	quack.pitch_scale = 0.7
	quack.play()


func _drake_update(delta: float, dp: Vector3) -> void:
	_drake_t -= delta
	var p := drake.global_position
	match drake_state:
		"tell":
			# Circling overhead, quacking: the warning.
			var to := Vector3(dp.x - p.x, 0, dp.z - p.z)
			var want := dp + Vector3(0, 6.0, 0) - to.normalized() * 7.0
			_drake_vel = _drake_vel.lerp((want - p).limit_length(8.0) + to.normalized().cross(Vector3.UP) * 3.0, minf(delta * 3.0, 1.0))
			_drake_mark.scale = Vector3.ONE * (1.0 + 0.25 * sin(_t * 22.0))
			if not quack.playing:
				quack.pitch_scale = randf_range(0.65, 0.8)
				quack.play()
			if _drake_t <= 0.0:
				var aim: Vector3 = dp + manager.drone_velocity() * 0.3
				_drake_vel = (aim - p).normalized() * DRAKE_SPEED
				drake_state = "dive"
				_drake_t = p.distance_to(aim) / DRAKE_SPEED + 0.5
				_drake_mark.visible = false
		"dive":
			if not drake_hit and p.distance_to(dp) < DRAKE_REACH:
				drake_hit = true
				React.knock(manager.drone, Vector3(_drake_vel.x, 0, _drake_vel.z).normalized() + Vector3(0, 0.5, 0), DRAKE_KNOCK)
				manager.toast("BONK. Dive-bombed by a furious drake.")
				_drake_t = 0.0
			if _drake_t <= 0.0 or p.y < TQ.WATER_Y + 0.3:
				if not drake_hit:
					manager.toast("The drake missed. He will be telling everyone he didn't.")
				drake_state = "leave"
				_drake_t = 4.0
				_drake_vel = Vector3(_drake_vel.x, 0, _drake_vel.z).normalized() * 7.0 + Vector3(0, 3.5, 0)
		"leave":
			if _drake_t <= 0.0:
				drake.queue_free()
				drake = null
				drake_state = ""
				return
	p += _drake_vel * delta
	drake.global_position = p
	var f := _drake_vel.normalized()
	if absf(f.y) < 0.98 and f.length() > 0.5:
		drake.global_transform.basis = Basis.looking_at(f, Vector3.UP).scaled(Vector3.ONE * MOTHER_SCALE) \
				* Basis(Vector3.FORWARD, sin(_t * 30.0) * 0.25)


func _place_ducklings() -> void:
	# One terrain ray per frame until all ducklings have a spot.
	tries += 1
	if tries > 300:
		want = ducklings.size()
		return
	var a := randf() * TAU
	var d := randf_range(10.0, 28.0)
	var p := global_position + Vector3(cos(a) * d, 0, sin(a) * d)
	var hit: Dictionary = manager.ray(p + Vector3(0, 30, 0), p - Vector3(0, 30, 0))
	if hit.is_empty() or hit["normal"].y < 0.7:
		return
	_make_duckling(hit["position"])


func _physics_process(delta: float) -> void:
	if manager == null or not manager.drone_ok():
		return
	if ducklings.size() < want:
		_place_ducklings()
	var dp: Vector3 = manager.drone.global_position
	var mdist := global_position.distance_to(dp)
	if drake != null:
		_drake_update(delta, dp)
	_scatter_t -= delta
	if claw.perch >= 0:
		claw.perch = -1      # a duck set down on a roof, a road or a dock stays there: nothing to hop off
	if claw.owns(0):
		# The mother in the claw: the whole family's home goes where she goes.
		global_position = claw.step(self, 0, global_position, delta, 1.0, _claw_home)
		_quack_t = minf(_quack_t, 0.7)
	if mdist > 120.0 and followers.is_empty() and not claw.active():
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 1.0
		return
	if mdist > 30.0 and followers.is_empty() and not claw.active():
		_half = not _half
		if _half:
			return
		delta *= 2.0
	_t += delta
	if mdist < 40.0:
		React.clear_of_drone(_shapes, manager.drone)

	# Mother: quack now and then, marker while she is missing someone.
	mother_mark.visible = (not done and mdist < 70.0 and not ducklings.is_empty()) or _thanks_t > 0.0
	_thanks_t -= delta
	_quack_t -= delta
	if _quack_t <= 0.0 and not done and mdist < 45.0:
		_quack_t = randf_range(2.5, 5.0)
		quack.pitch_scale = randf_range(0.9, 1.1)
		quack.play()
	if mdist < 20.0 and not done and not ducklings.is_empty():
		manager.intro("ducks", "A mother duck lost her ducklings! Fly close to one (or press interact) and lead it back to her.")
	var dv: Vector3 = Vector3(dp.x - global_position.x, 0, dp.z - global_position.z)
	if dv.length() > 0.5 and mdist < 15.0:
		mother.rotation.y = lerp_angle(mother.rotation.y, atan2(-dv.x, -dv.z), minf(delta * 2.0, 1.0))

	var interact := InputMap.has_action("interact") and Input.is_action_just_pressed("interact")
	for d in ducklings:
		_update_duckling(d, delta, dp, interact)

	if not done and ducklings.size() == want and want > 0:
		var all_home := true
		for d in ducklings:
			if d["state"] != "home":
				all_home = false
		if all_home:
			done = true
			mother_mark.text = "Thanks!"
			_thanks_t = 6.0
			manager.say("The duck family is back together! She gave you a crystal (+%d power)." % int(Rewards.DUCK_FAMILY_POWER), true)
			manager.reward(Rewards.DUCK_FAMILY_POWER, randi_range(Rewards.DUCK_FAMILY_CRYSTALS_MIN, Rewards.DUCK_FAMILY_CRYSTALS_MAX), global_position + Vector3(0, 1.0, 0))
			if manager.get("guide") != null:
				manager.guide.note("duck_family")
			manager.finished("ducks", 150.0)


func _update_duckling(d: Dictionary, delta: float, dp: Vector3, interact: bool) -> void:
	var n: Node3D = d["node"]
	var p := n.global_position
	var dist := p.distance_to(dp)
	var speed := 0.0
	var goal := p
	if claw.owns(int(d["slot"]) + 1):
		p = claw.step(self, int(d["slot"]) + 1, p, delta, 1.0, global_position + Vector3(0.4, 0, 0))
		n.global_position = p
		d["ty"] = p.y
		d["phase"] += delta * 18.0
		(d["body"] as Node3D).position.y = 0.0
		n.rotation.y += delta * 2.0 * sin(d["phase"] * 0.3)
		return
	match d["state"]:
		"lost":
			(d["mark"] as Label3D).visible = dist < 45.0
			d["peep_t"] -= delta
			if d["peep_t"] <= 0.0 and dist < 35.0:
				d["peep_t"] = randf_range(1.5, 3.5)
				(d["peep"] as AudioStreamPlayer3D).play()
			d["wander_t"] -= delta
			if d["wander_t"] <= 0.0:
				d["wander_t"] = randf_range(1.0, 3.0)
				d["dir"] = Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
			goal = p + d["dir"]
			speed = 0.25
			if _scatter_t > 0.0:
				var away := Vector3(p.x - _scatter_from.x, 0, p.z - _scatter_from.z)
				goal = p + (away.normalized() if away.length() > 0.1 else d["dir"]).rotated(Vector3.UP, sin(_t * 9.0 + d["phase"]) * 0.8)
				speed = 2.2
			elif dist < PICKUP_DIST or (interact and dist < INTERACT_DIST):
				d["state"] = "follow"
				(d["mark"] as Label3D).visible = false
				(d["peep"] as AudioStreamPlayer3D).play()
				followers.append(d)
				manager.say("A duckling is following you! Lead it back to its mother. (%d/%d)" % [followers.size() + _home_count(), want], true)
		"follow":
			var idx := followers.find(d)
			var leader: Vector3 = dp if idx <= 0 else (followers[idx - 1]["node"] as Node3D).global_position
			var ld := Vector3(leader.x - p.x, 0, leader.z - p.z)
			var gap := ld.length()
			var spacing := SPACING if idx > 0 else 0.8
			if gap > spacing:
				goal = p + ld.normalized() * (gap - spacing)
				speed = clampf((gap - spacing) * 3.0, 0.0, 7.0)
			d["peep_t"] -= delta
			if d["peep_t"] <= 0.0:
				d["peep_t"] = randf_range(2.0, 5.0)
				(d["peep"] as AudioStreamPlayer3D).play()
			if p.distance_to(global_position) < HOME_DIST:
				d["state"] = "home"
				followers.erase(d)
				manager.reward(Rewards.DUCKLING_HOME_POWER, 0, p)
				var hc := _home_count()
				if hc < want:
					manager.say("Duckling home! %d/%d (+%d power)" % [hc, want, int(Rewards.DUCKLING_HOME_POWER)], true)
			elif Vector2(dp.x - p.x, dp.z - p.z).length() > LOSE_DIST:
				d["state"] = "lost"
				followers.erase(d)
				manager.say("A duckling lost sight of you - go back for it!", true)
		"home":
			var slot: int = d["slot"]
			var a: float = mother.rotation.y + PI + (slot - (want - 1) * 0.5) * 0.5
			var spot := global_position + Vector3(sin(a), 0, cos(a)) * 0.6
			var to := Vector3(spot.x - p.x, 0, spot.z - p.z)
			if to.length() > 0.08:
				goal = spot
				speed = minf(to.length() * 2.0, 1.5)

	var mv := Vector3(goal.x - p.x, 0, goal.z - p.z)
	if speed > 0.01 and mv.length() > 0.01:
		var dirv := mv.normalized()
		d["probe"] -= delta
		if d["probe"] <= 0.0:
			d["probe"] = 0.08
			var gy: float = manager.ground_y(p + dirv * 0.3, 1.5, 3.0)
			if is_nan(gy):
				d["dir"] = -dirv
				return
			d["ty"] = gy
		var step := minf(speed * delta, mv.length())
		p += dirv * step
		n.rotation.y = lerp_angle(n.rotation.y, atan2(-dirv.x, -dirv.z), minf(delta * 10.0, 1.0))
		d["phase"] += delta * (6.0 + speed * 6.0)
	p.y = move_toward(p.y, d["ty"], delta * maxf(2.0, speed * 2.0))
	n.global_position = p
	(d["body"] as Node3D).position.y = absf(sin(d["phase"])) * (0.03 if speed > 0.5 else 0.01)


func _home_count() -> int:
	var c := 0
	for d in ducklings:
		if d["state"] == "home":
			c += 1
	return c
