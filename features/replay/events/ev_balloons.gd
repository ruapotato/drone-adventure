extends "res://features/replay/event_base.gd"
## Runaway balloon bunch from the fair: pop every balloon (fly into it or
## shoot it) before the bunch drifts away.

const Shootable = preload("res://features/replay/events/shootable.gd")
const COUNT := 6
const COLORS := [Color(1.0, 0.25, 0.3), Color(1.0, 0.8, 0.2), Color(0.3, 0.7, 1.0), Color(0.4, 0.9, 0.45),
	Color(1.0, 0.5, 0.8), Color(0.7, 0.45, 1.0)]

var balloons: Array = []      # StaticBody3D, freed when popped
var drift := Vector3.ZERO
var popped := 0
var lead: Node3D              # the marker: follows the lowest balloon left


func _init() -> void:
	title = "Runaway balloons"
	announce = "Valley event: a balloon bunch got away from the fairground and is drifting off."
	detail = "Pop all %d balloons before they float away: fly into them or shoot them." % COUNT
	label = "Balloons"
	win_text = "Every last one. The fair thanks you; the balloon man does not."
	duration = 150.0
	base_pay = 55
	engage_radius = 28.0


func setup() -> bool:
	var c = find_spot(45.0, 95.0)
	if c == null:
		return false
	var a = rng.randf() * TAU
	drift = Vector3(cos(a) * 0.55, 0.2, sin(a) * 0.55)
	lead = Node3D.new()
	add_child(lead)
	for i in COUNT:
		var b = Shootable.new()
		b.name = "event_balloon_%d" % i
		var shape = CollisionShape3D.new()
		var s = SphereShape3D.new()
		s.radius = 0.38
		shape.shape = s
		b.add_child(shape)
		add_child(b)
		b.global_position = c + Vector3(rng.randf_range(-3, 3), rng.randf_range(4.0, 8.0), rng.randf_range(-3, 3))
		b.add_collision_exception_with(drone)
		var m = part(b, ball(0.36), Vector3.ZERO, mat(COLORS[i % COLORS.size()], 0.25))
		m.scale = Vector3(1, 1.2, 1)
		part(b, cyl(0.006, 0.006, 1.2), Vector3(0, -1.0, 0), mat(Color(0.9, 0.9, 0.9)))
		balloons.append(b)
	lead.global_position = balloons[0].global_position
	marker = lead
	return true


func _move(delta: float) -> void:
	var low = null
	for b in balloons:
		b.global_position += (drift + Vector3(0, sin(Time.get_ticks_msec() * 0.002 + b.get_index()) * 0.15, 0)) * delta
		if low == null or b.global_position.y < low.global_position.y:
			low = b
	if low != null:
		lead.global_position = low.global_position


func _process(delta: float) -> void:
	if state == "offered":
		_move(delta * 0.35)   # barely drifting until somebody shows up


func tick(delta: float) -> void:
	_move(delta)
	var dp = dpos()
	for b in balloons.duplicate():
		if b.life <= 0.0 or b.global_position.distance_to(dp) < 0.6:
			balloons.erase(b)
			b.queue_free()
			popped += 1
	progress = "Popped %d / %d" % [popped, COUNT]
	if balloons.is_empty():
		succeed()


func timeout() -> void:
	director.finish("timeout", "The last %d sailed off toward Roseburg." % balloons.size())
