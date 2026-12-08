extends SceneTree
## Flies the real airframe (airframe.gd + flight_model.gd, in Jolt) through a
## scripted stick sequence in empty space and logs its state every physics
## tick, for validating the fast simulator's free flight:
##   OUT=/abs/traj.json godot --headless --fixed-fps 60 --script /abs/export_traj.gd
## Each row is the state at the START of a tick and the sticks held during it.
const Airframe = preload("res://features/dogfight/airframe.gd")
const Flight = preload("res://features/flight/flight_model.gd")

var body
var rows := []
var seq := []      # [ticks, throttle, yaw, pitch, roll, aim]
var seq_i := 0
var left := 0
var probe


func _initialize():
	Engine.physics_ticks_per_second = 60
	body = Airframe.new()
	root.add_child(body)
	body.setup()
	body.place(Vector3(0, 200, 0), 0.4)
	var h = -Flight.stick_for(body, Flight.throttle_for(body, 1.0 / body.thrust_to_weight))
	var s = func(sec, t, y, p, r, a = 0): seq.append([int(round(sec * 60.0)), t, y, p, r, a])
	s.call(1.0, h, 0, 0, 0)
	s.call(1.0, -1, 0, 0, 0)          # punch out
	s.call(0.5, h, 0, 0, 0)
	s.call(2.5, h, 0, -1, 0)          # full forward
	s.call(0.9, h, 0, 1, 0)           # hard stop
	s.call(0.6, h, 0, 0, 0)
	s.call(1.0, h, 0, 0, -1)          # roll one way, then flip
	s.call(1.0, h, 0, 0, 1)
	s.call(0.5, h, 0, 0, 0)
	s.call(1.5, h, 1, -0.5, 0)        # yaw spin while flying forward
	s.call(1.0, h, -0.6, 0.3, 0.4)
	s.call(1.2, 0, 0, 0, 0)           # motors off: dive
	s.call(1.0, -1, 0, 0, 0)          # recover
	s.call(1.0, h, 0, 0, 0)
	s.call(1.0, 0.8, 0, 0, 0, 1)      # aim mode: strafe, strafe, turn, gimbal
	s.call(1.0, 0, 0.8, 0, 0, 1)
	s.call(1.0, 0, 0, 0, 1, 1)
	s.call(1.0, 0.3, -0.5, 0.5, -0.4, 1)
	s.call(0.5, 0, 0, -1, 0, 1)
	s.call(0.5, h, 0, 0, 0)
	# Then 20 s of random sticks (held 0.1 to 0.5 s), with spells of aim mode.
	var rng = RandomNumberGenerator.new()
	rng.seed = 12345
	var t = 0.0
	while t < 20.0:
		var d = rng.randf_range(0.1, 0.5)
		t += d
		var aim = 1 if rng.randf() < 0.25 else 0
		var thr = -rng.randf() if rng.randf() < 0.85 else 0.0
		s.call(d, thr, rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1), aim)
	left = 0
	seq_i = -1
	probe = Node.new()
	probe.set_script(load((get_script() as Script).resource_path.get_base_dir() + "/tick_probe.gd"))
	probe.host = self
	probe.process_physics_priority = -100
	root.add_child(probe)


func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


## Called at the start of every physics tick, before the airframe's own step.
func _phys():
	if left <= 0:
		seq_i += 1
		if seq_i >= seq.size():
			var f = FileAccess.open(OS.get_environment("OUT"), FileAccess.WRITE)
			f.store_string(JSON.stringify({"rows": rows}))
			f.close()
			print("TRAJ rows=", rows.size())
			quit()
			return
		left = seq[seq_i][0]
	var a = seq[seq_i]
	left -= 1
	body.axis_throttle = a[1]
	body.axis_yaw = a[2]
	body.axis_pitch = a[3]
	body.axis_roll = a[4]
	body.aim_held = a[5] == 1
	var b: Basis = body.global_transform.basis
	var g: Vector3 = body.gun_basis() * Vector3(0, 0, -1)
	rows.append({"p": _v(body.global_position), "v": _v(body.linear_velocity), "w": _v(body.angular_velocity),
		"bx": _v(b.x), "by": _v(b.y), "bz": _v(b.z), "mt": body.motor_thrust, "cam": body.cam_pitch_add, "gun": _v(g),
		"ax": [a[1], a[2], a[3], a[4], a[5]]})
