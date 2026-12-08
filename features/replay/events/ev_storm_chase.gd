extends "res://features/replay/event_base.gd"
## Storm chase: a squall blows in (features/weather override: wind, rain,
## cloud) and the weather service wants readings from inside it. Fly the
## probe rings up through the squall, in order. The rain eats the shield.

const RINGS := 5
const RING_R := 2.4

var points: Array = []
var meshes: Array = []
var next := 0
var weather: Node = null


func _init() -> void:
	title = "Storm chase"
	announce = "Valley event: a squall is rolling in, and the weather service wants a drone inside it."
	detail = "Fly the %d probe rings up through the squall, in order. Mind the rain on your shield." % RINGS
	label = "Squall"
	win_text = "Readings in. The forecast: wet, with a chance of show-off."
	duration = 150.0
	base_pay = 70
	engage_radius = 45.0


func setup() -> bool:
	var c = find_spot(70.0, 130.0)
	if c == null:
		return false
	var a0 = rng.randf() * TAU
	for i in RINGS:
		var a = a0 + i * 1.1
		var p = Vector3(c.x + cos(a) * 22.0, 0, c.z + sin(a) * 22.0)
		p.y = maxf(ground(p.x, p.z), c.y) + 10.0 + i * 6.0
		if not has_video(p):
			return false
		points.append(p)
	for i in RINGS:
		var face: Vector3 = points[i] - (points[i - 1] if i > 0 else c)
		meshes.append(hoop(self, points[i], face, RING_R, Color(0.5, 0.8, 1.0)))
	beacon(self, c, Color(0.5, 0.8, 1.0), 50.0)
	marker = points[0]
	weather = get_tree().get_first_node_in_group("weather")
	return true


func begin() -> void:
	if weather != null and weather.has_method("set_override"):
		weather.set_override(6.5, rng.randf_range(0.0, 360.0), 0.7, 1.0)
	_look()


func _look() -> void:
	for i in meshes.size():
		meshes[i].visible = i >= next
		meshes[i].material_override = mat(Color(1.0, 0.9, 0.3) if i == next else Color(0.5, 0.8, 1.0, 0.35), 2.0, true)
	if next < points.size():
		marker = points[next]
		label = "Probe %d" % (next + 1)


func tick(_delta: float) -> void:
	progress = "Probe ring %d / %d" % [next + 1, RINGS]
	if dist_to(points[next]) < RING_R:
		next += 1
		if next >= RINGS:
			succeed()
			return
		_look()


func cleanup() -> void:
	if weather != null and is_instance_valid(weather) and weather.has_method("clear_override") and state != "offered":
		weather.clear_override()
