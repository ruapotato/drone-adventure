extends "res://features/replay/event_base.gd"
## Crystal meteor shower: glowing crystals fall for a minute. Catch them in
## the air (fly through one before it lands). The first few that land stay
## as ordinary small crystals (world.add_crystal_to_world).

const TOTAL := 14
const NEED := 5
const EVERY := 4.2
const FALL_SPEED := 6.5
const SPREAD := 26.0
const LANDED_MAX := 6

var centre := Vector3.ZERO
var falling: Array = []      # MeshInstance3D
var launched := 0
var caught := 0
var landed := 0
var _next := 1.5


func _init() -> void:
	title = "Crystal meteor shower"
	announce = "Valley event: a crystal meteor shower is about to come down close by."
	detail = "Catch %d falling crystals in the air before they hit the ground." % NEED
	label = "Meteors"
	win_text = "Caught fresh from orbit. Still warm."
	duration = TOTAL * EVERY + 14.0
	base_pay = 50
	engage_radius = 40.0


func setup() -> bool:
	var c = find_spot(30.0, 75.0)
	if c == null:
		return false
	centre = c
	beacon(self, c, Color(0.75, 0.5, 1.0), 60.0)
	marker = c + Vector3(0, 6, 0)
	return true


func tick(delta: float) -> void:
	_next -= delta
	if _next <= 0.0 and launched < TOTAL:
		_next = EVERY
		launched += 1
		var a = rng.randf() * TAU
		var r = sqrt(rng.randf()) * SPREAD
		var m = part(self, ball(0.28), Vector3.ZERO, mat(Color(0.8, 0.55, 1.0), 3.0, true))
		m.global_position = centre + Vector3(cos(a) * r, 46.0, sin(a) * r)
		m.set_meta("floor", ground(m.global_position.x, m.global_position.z))
		var l = OmniLight3D.new()
		l.light_color = Color(0.8, 0.55, 1.0)
		l.omni_range = 7.0
		l.shadow_enabled = false
		m.add_child(l)
		falling.append(m)
	var dp = dpos()
	var low = null
	for m in falling.duplicate():
		m.global_position.y -= FALL_SPEED * delta
		if m.global_position.distance_to(dp) < 1.7:
			caught += 1
			falling.erase(m)
			m.queue_free()
		elif m.global_position.y <= float(m.get_meta("floor")) + 0.3:
			landed += 1
			if landed <= LANDED_MAX:
				world.add_crystal_to_world(rng.randi_range(2, 5), m.global_position + Vector3(0, 0.3, 0))
			falling.erase(m)
			m.queue_free()
		elif low == null or m.global_position.y < low.global_position.y:
			low = m
	marker = low.global_position if low != null else centre + Vector3(0, 6, 0)
	progress = "Caught %d / %d" % [caught, NEED]
	if caught >= NEED:
		succeed()
	elif launched >= TOTAL and falling.is_empty():
		fail("The shower has passed. You caught %d." % caught)
