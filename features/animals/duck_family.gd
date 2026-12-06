extends Node3D
## Friendly interaction: a mother duck has lost her ducklings.
## Ducklings are scattered nearby, peeping, with a "?" over them. Fly close to
## one (or press interact near it) and it follows you in a little line. Lead
## each one back to the mother: +10 power per duckling, and when the family is
## complete she gives you a crystal and +20 power.
## A duckling that loses sight of you (>30 m) stops and waits to be picked up.

const Kit = preload("res://features/animals/animal_mesh.gd")
const Rewards = preload("res://features/animals/rewards.gd")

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


func keep_alive() -> bool:
	return not followers.is_empty()


func _ready() -> void:
	want = randi_range(2, 4)
	mother = Node3D.new()
	add_child(mother)
	mother.rotation.y = randf() * TAU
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
	ducklings.append({"node": n, "body": body, "mark": mark, "peep": peep, "state": "lost",
			"ty": p.y, "probe": 0.0, "peep_t": randf_range(0.5, 3.0), "dir": Vector3.FORWARD,
			"wander_t": 0.0, "phase": randf() * TAU, "slot": ducklings.size()})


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
	if mdist > 120.0 and followers.is_empty():
		_sleep_t -= delta
		if _sleep_t > 0.0:
			return
		_sleep_t = 1.0
		return
	if mdist > 30.0 and followers.is_empty():
		_half = not _half
		if _half:
			return
		delta *= 2.0
	_t += delta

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
			if dist < PICKUP_DIST or (interact and dist < INTERACT_DIST):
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
