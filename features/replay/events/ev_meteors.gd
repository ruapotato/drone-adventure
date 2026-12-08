extends "res://features/replay/event_base.gd"
## Crystal meteor shower: glowing crystals streak down for a minute. Each one
## that lands lies there, still glowing, for HOT_TIME seconds: fly to it to
## collect it. After that it cools into an ordinary small crystal
## (world.add_crystal_to_world). Catching one in the air counts too.

const TOTAL := 14
const NEED := 5
const EVERY := 4.2
const FALL_SPEED := 16.0
const HOT_TIME := 15.0
const GRAB := 2.2
const SPREAD := 26.0
const LANDED_MAX := 6

var centre := Vector3.ZERO
var falling: Array = []      # MeshInstance3D
var hot: Array = []          # landed, still collectible: [mesh, seconds left]
var launched := 0
var caught := 0
var landed := 0
var _next := 1.5


func _init() -> void:
	title = "Crystal meteor shower"
	announce = "Valley event: a crystal meteor shower is about to come down close by."
	detail = "Collect %d fallen meteors. Each one glows where it landed for %d seconds before it cools." % [NEED, int(HOT_TIME)]
	label = "Meteors"
	win_text = "Fresh from orbit. Still warm."
	duration = TOTAL * EVERY + HOT_TIME + 14.0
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
	var best = null
	var best_d := INF
	for m in falling.duplicate():
		m.global_position.y -= FALL_SPEED * delta
		if m.global_position.distance_to(dp) < GRAB:
			_collect(m)
			falling.erase(m)
		elif m.global_position.y <= float(m.get_meta("floor")) + 0.3:
			# Landed: it lies there glowing, with a thin beam to find it by.
			falling.erase(m)
			m.global_position.y = float(m.get_meta("floor")) + 0.35
			var b = part(m, cyl(0.05, 0.05, 14.0), Vector3(0, 7.0, 0), mat(Color(0.8, 0.55, 1.0, 0.35), 2.0, true))
			b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			hot.append([m, HOT_TIME])
	for h in hot.duplicate():
		var m: MeshInstance3D = h[0]
		h[1] -= delta
		var d = m.global_position.distance_to(dp)
		if d < GRAB:
			_collect(m)
			hot.erase(h)
			continue
		if h[1] <= 0.0:
			# Cooled off: an ordinary crystal now.
			world.add_crystal_to_world(rng.randi_range(2, 5), m.global_position + Vector3(0, 0.3, 0))
			m.queue_free()
			hot.erase(h)
			continue
		# Pulses, faster and smaller as it cools.
		var left = h[1] / HOT_TIME
		var pulse = 1.0 + 0.25 * sin(time_left * (6.0 + 10.0 * (1.0 - left)))
		m.scale = Vector3.ONE * (0.6 + 0.9 * left) * pulse
		if d < best_d:
			best_d = d
			best = m
	if best == null:
		for m in falling:
			if best == null or m.global_position.y < best.global_position.y:
				best = m
	marker = best.global_position if best != null else centre + Vector3(0, 6, 0)
	progress = "Collected %d / %d" % [caught, NEED]
	if caught >= NEED:
		succeed()
	elif launched >= TOTAL and falling.is_empty() and hot.is_empty():
		fail("The shower has passed. You collected %d." % caught)


func _collect(m: MeshInstance3D) -> void:
	caught += 1
	m.queue_free()
	if world.has_method("message"):
		world.message("Meteor collected  %d / %d" % [caught, NEED])
