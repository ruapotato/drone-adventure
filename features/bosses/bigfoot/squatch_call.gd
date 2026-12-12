extends Node
## The Squatch Whistle: Harold's present. Land outdoors on the surface, hold
## Interact, and Harold strides out of the trees, picks the whoop up, winds
## up and throws it sky-high in the direction it is facing. Not a weapon;
## a way to get somewhere tall in a hurry, and the opening move against the
## harvester. Owned = bosses.gd TOOLS.whistle's key in the inventory.
##
## Playtest: it "only works on the ground, not up in the cloud city" and "does
## not throw you remotely enough to get up to the mothership" (a throw was
## about 100 m; the harvester flies above 750 m). Now it works wherever the
## whoop has landed in the open air, the cloud city included, and a throw
## carries RISE metres: the ground to cloud-city height, the cloud city to
## above 750 m. It never carries the whoop out of its video link.
##
## Story gate "toss_gate" is done the first time he throws you.

const Harold = preload("res://features/bosses/bigfoot/harold.gd")
const Sfx = preload("res://features/wanted/sfx.gd")

const HOLD := 1.0
const THROW_UP := 62.0            # m/s
const THROW_FWD := 7.0
const RISE := 340.0               # metres a throw carries the whoop up
const SKY_FROM := 300.0           # thrown from above this (the cloud city)...
const SKY_TOP := 800.0            # ...the throw reaches at least this: over the harvester's 750 m
const EASE := 70.0                # the carry eases off over the last metres
const BOOST_TIME := 12.0          # never carries longer than this
const MIN_CARRY := 1.6            # seconds of carry whatever the video link says
const WEAK_LINK := 0.5            # (features/campaign signal_value) stop carrying below this
const COOLDOWN := 12.0

var mgr: Node = null
var harold: Node3D = null
var state := ""                  # "", come, lift, wind, away
var st := 0.0
var held := 0.0
var cooldown := 0.0
var boost := 0.0
var top := 0.0                   # altitude this throw is carrying to
var _stuck := 0.0
var _last_y := 0.0
var throws := 0
var _from := Vector3.ZERO


func usable() -> bool:
	var d = mgr.drone
	if d == null or not is_instance_valid(d) or not mgr.owns("whistle") or mgr.fight != null or state != "" or cooldown > 0.0:
		return false
	if d.dead or d.global_position.y < -55.0:
		return false
	# The same "landed" the battery uses to recharge at rest: if the cell is
	# charging, the whistle works. One rule for the pilot to learn.
	return bool(d.get("landed")) and d.linear_velocity.length() < 1.0


func _physics_process(delta: float) -> void:
	var d = mgr.drone
	if not mgr.started or d == null or not is_instance_valid(d) or not mgr.owns("whistle"):
		return          # (nothing at all until Harold has handed it over)
	cooldown = maxf(cooldown - delta, 0.0)
	if boost > 0.0:
		# The throw carries: hold the climb against drag until the whoop is
		# RISE metres up, easing off at the top.
		boost -= delta
		var y = d.global_position.y
		var left = top - y
		var rate = (y - _last_y) / maxf(delta, 0.001)
		_last_y = y
		var hold = THROW_UP * clampf(left / EASE, 0.25, 1.0)
		# Something overhead (the underside of a cloud island): let go.
		_stuck = _stuck + delta if rate < hold * 0.3 and BOOST_TIME - boost > 0.3 else 0.0
		var camp = mgr.world.get_node_or_null("campaign") if mgr.get("world") != null else null
		var weak = camp != null and BOOST_TIME - boost > MIN_CARRY and float(camp.get("signal_value")) < WEAK_LINK
		if left <= 0.0 or d.dead or _stuck > 0.2 or weak:
			boost = 0.0
			if weak and left > 40.0:
				mgr.toast("The throw ran out of video link. Whistle again nearer a relay, or from the cloud city.", 4.0)
		elif d.linear_velocity.y < hold:
			# (drone.figure_damage reads the drag we are cancelling as a crash)
			d.set("spawn_grace", maxf(float(d.get("spawn_grace")), 0.3))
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
				hp.y = _floor_y(hp.x, hp.z, d)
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
	p.y = _floor_y(p.x, p.z, d)
	harold = Node3D.new()
	harold.set_script(Harold)
	mgr.add_child(harold)
	harold.global_position = p
	state = "come"
	st = 0.0
	if d.global_position.y > SKY_FROM:
		mgr.toast("FWEEEEET!   ...   (Something large is coming across the clouds.)", 3.0)
	else:
		mgr.toast("FWEEEEET!   ...   (Something large is coming through the trees.)", 3.0)


## Where Harold's feet go at (x, z): whatever is solid near the whoop's own
## level. On the surface that is the ground; in the cloud city it is the
## island the whoop is on, and past its edge he simply walks on the cloud.
func _floor_y(x: float, z: float, d: Node3D) -> float:
	var y = d.global_position.y
	var q = PhysicsRayQueryParameters3D.create(Vector3(x, y + 7.0, z), Vector3(x, y - 9.0, z), 1)
	q.exclude = [d.get_rid()]
	var hit = d.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		return hit.position.y
	if y > SKY_FROM:
		return y - 0.1
	return mgr.ground_y(x, z, y - 0.1)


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
	top = d.global_position.y + RISE
	if d.global_position.y > SKY_FROM:
		top = maxf(top, SKY_TOP)
	_last_y = d.global_position.y
	_stuck = 0.0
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
