extends Node
## The Squatch Whistle: Harold's present. Land outdoors on the surface, hold
## Interact, and Harold strides out of the trees, picks the whoop up, winds
## up and throws it sky-high in the direction it is facing. Not a weapon;
## a way to get somewhere tall in a hurry, and the opening move against the
## harvester. Owned = bosses.gd TOOLS.whistle's key in the inventory.
##
## Story gate "toss_gate" is done the first time he throws you.

const Harold = preload("res://features/bosses/bigfoot/harold.gd")
const Sfx = preload("res://features/wanted/sfx.gd")

const HOLD := 1.0
const THROW_UP := 46.0            # m/s
const THROW_FWD := 7.0
const BOOST_TIME := 2.6           # seconds the throw "carries" (drag is cancelled)
const COOLDOWN := 12.0

var mgr: Node = null
var harold: Node3D = null
var state := ""                  # "", come, lift, wind, away
var st := 0.0
var held := 0.0
var cooldown := 0.0
var boost := 0.0
var throws := 0
var _from := Vector3.ZERO


func usable() -> bool:
	var d = mgr.drone
	if d == null or not is_instance_valid(d) or not mgr.owns("whistle") or mgr.fight != null or state != "" or cooldown > 0.0:
		return false
	if d.dead or d.global_position.y > 300.0 or d.global_position.y < -55.0:
		return false
	return d.touching_ground() and d.linear_velocity.length() < 0.5


func _physics_process(delta: float) -> void:
	var d = mgr.drone
	if not mgr.started or d == null or not is_instance_valid(d) or not mgr.owns("whistle"):
		return          # (nothing at all until Harold has handed it over)
	cooldown = maxf(cooldown - delta, 0.0)
	if boost > 0.0:
		# The throw carries: hold the climb against drag for a moment.
		boost -= delta
		var hold = THROW_UP * lerpf(0.55, 1.0, clampf(boost / BOOST_TIME, 0.0, 1.0))
		if d.linear_velocity.y < hold and not d.dead:
			var v = d.linear_velocity
			v.y = hold
			d.linear_velocity = v
			d.set("last_velocity", v)
	var ui = mgr._ui()
	if state == "":
		var ok = usable()
		if ok and ui != null:
			for k in ui.prompts:
				if k != "squatch":
					ok = false      # something else wants Interact here
		if not ok:
			if held > 0.0 or (ui != null and ui.prompts.has("squatch")):
				held = 0.0
				if ui:
					ui.set_prompt("squatch", "")
			return
		held = held + delta if Input.is_action_pressed("interact") else 0.0
		if ui:
			ui.set_prompt("squatch", "Hold [interact] to whistle for Harold", held / HOLD if held > 0.0 else -1.0)
		if held >= HOLD:
			whistle()
		return
	st += delta
	var dp = d.global_position
	match state:
		"come":
			var hp = harold.global_position
			var to = Vector3(dp.x - hp.x, 0, dp.z - hp.z)
			harold.speed = 9.0
			harold.rotation.y = atan2(-to.x, -to.z)
			if to.length() > 2.2 and st < 8.0:
				hp += to.normalized() * 9.0 * delta
				hp.y = mgr.ground_y(hp.x, hp.z, dp.y)
				harold.global_position = hp
			else:
				harold.speed = 0.0
				harold.arm_r = 175.0
				state = "lift"
				st = 0.0
				_from = dp
				d.freeze = true
		"lift":
			d.global_position = _from.lerp(harold.hand(), clampf(st / 0.8, 0.0, 1.0))
			d.reset_physics_interpolation()
			if st > 0.8:
				state = "wind"
				st = 0.0
				harold.crouch = 1.0
		"wind":
			d.global_position = harold.hand() + Vector3(0, -0.5 * harold.crouch, 0)
			if st > 0.7:
				_throw(d)
		"away":
			harold.arm_r = 150.0 + sin(st * 8.0) * 25.0       # waving
			if st > 5.0:
				harold.queue_free()
				harold = null
				state = ""


func whistle() -> void:
	var d = mgr.drone
	held = 0.0
	var ui = mgr._ui()
	if ui:
		ui.set_prompt("squatch", "")
	Sfx.play2d(self, "beep", -4.0, 2.2)
	var back = d.global_transform.basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.1 else Vector3(0, 0, 1)
	var p = d.global_position + back * 20.0
	p.y = mgr.ground_y(p.x, p.z, d.global_position.y)
	harold = Node3D.new()
	harold.set_script(Harold)
	mgr.add_child(harold)
	harold.global_position = p
	state = "come"
	st = 0.0
	mgr.toast("FWEEEEET!   ...   (Something large is coming through the trees.)", 3.0)


func _throw(d: RigidBody3D) -> void:
	var fwd = -d.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.ZERO
	var v = Vector3.UP * THROW_UP + fwd * THROW_FWD
	d.freeze = false
	d.linear_velocity = v
	d.set("last_velocity", v)        # a throw, not a crash
	d.set("spawn_grace", 1.5)
	d.reset_physics_interpolation()
	boost = BOOST_TIME
	cooldown = COOLDOWN
	harold.crouch = 0.0
	throws += 1
	state = "away"
	st = 0.0
	Sfx.play2d(self, "tonk", -2.0, 0.5)
	mgr.toast("Harold: HRAAAH!   (Yeet.)", 2.5)
	print("[bosses] Harold threw the drone")
	if mgr.story.current() != null and str(mgr.story.current().id) == "toss_gate":
		mgr.finish_gate("toss_gate")
