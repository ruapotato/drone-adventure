extends "res://features/replay/event_base.gd"
## Photo request: June Okafor wants a shot of the osprey circling over the
## valley. Get within range, keep it in the middle of the frame, hold it.

const NEED := 2.5
const RANGE := Vector2(4.0, 22.0)
const SPEED := 5.0
const RADIUS := 16.0

var bird: Node3D
var wings: Array = []
var centre := Vector3.ZERO
var angle := 0.0
var framed := 0.0
var _away := 0.0


func _init() -> void:
	title = "Photo request"
	announce = "Valley event: June Okafor on the radio: \"There's an osprey circling right by you. Get me a shot of it!\""
	detail = "Fly within %d m of the osprey and hold it in the middle of your view for %.1f s." % [int(RANGE.y), NEED]
	label = "Osprey"
	win_text = "June: \"That's the cover of the Sutherlin Sun, that is.\""
	duration = 150.0
	base_pay = 60
	engage_radius = 60.0


func setup() -> bool:
	var c = find_spot(60.0, 120.0, 0.0)
	if c == null:
		return false
	centre = c + Vector3(0, 24.0, 0)
	if not has_video(centre):
		return false
	bird = Node3D.new()
	add_child(bird)
	var brown = mat(Color(0.35, 0.26, 0.18))
	var white = mat(Color(0.95, 0.94, 0.9))
	var b = part(bird, ball(0.16), Vector3.ZERO, white)
	b.scale = Vector3(1, 0.8, 2.6)
	part(bird, ball(0.1), Vector3(0, 0.05, 0.42), white)
	part(bird, box(Vector3(0.22, 0.02, 0.3)), Vector3(0, 0, -0.5), brown)
	for sx in [-1.0, 1.0]:
		var w = Node3D.new()
		bird.add_child(w)
		part(w, box(Vector3(0.85, 0.03, 0.3)), Vector3(sx * 0.45, 0, 0), brown)
		wings.append(w)
	_place(0.0)
	marker = bird
	return true


func _place(delta: float) -> void:
	angle += SPEED / RADIUS * delta
	var rad = RADIUS + _away * 6.0
	var p = centre + Vector3(cos(angle) * rad, sin(angle * 0.5) * 2.0, sin(angle) * rad)
	bird.global_position = p
	bird.rotation.y = -angle
	var flap = sin(Time.get_ticks_msec() * 0.004) * 0.25
	wings[0].rotation.z = -flap
	wings[1].rotation.z = flap


func _process(delta: float) -> void:
	# Photographed or not, it goes on being a bird: once the event is over it
	# drifts up and away instead of hanging in the air.
	if state == "done":
		_away += delta
		centre.y += 2.5 * delta
	_place(delta)


func tick(delta: float) -> void:
	var cam = get_viewport().get_camera_3d()
	var from: Vector3 = cam.global_position if cam != null else dpos()
	var fwd: Vector3 = -cam.global_transform.basis.z if cam != null else -drone.global_transform.basis.z
	var to = bird.global_position - from
	var ok = to.length() > RANGE.x and to.length() < RANGE.y and fwd.dot(to.normalized()) > 0.93
	framed = clampf(framed + (delta if ok else -delta * 0.5), 0.0, NEED)
	progress = "In frame: %d%%" % int(framed / NEED * 100.0) if ok else ("Too far: get within %d m" % int(RANGE.y) if to.length() >= RANGE.y else "Centre it in your view")
	if framed >= NEED:
		var wild = get_tree().get_first_node_in_group("wildlife")
		if wild != null and wild.has_method("shutter"):
			wild.shutter(bird.global_position)
		succeed()
