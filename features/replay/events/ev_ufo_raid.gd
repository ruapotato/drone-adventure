extends "res://features/replay/event_base.gd"
## UFO raid on a farm: three mini UFOs (the game's own mini_ufo.tscn) come
## for the cows. Shoot them all down before the beam has lifted a cow away.

const MiniUfo = preload("res://mini_ufo.tscn")
const RAIDERS := 3
const LIFT_TIME := 170.0     # seconds for ONE raider to finish the job

var cows: Array = []
var raiders: Array = []
var beam: MeshInstance3D
var centre := Vector3.ZERO
var lift := 0.0
var cow_y := 0.0
var spawned := false


func _init() -> void:
	title = "UFO raid"
	announce = "Valley event: mini UFOs are after the cows in the next field. Again."
	detail = "Shoot down all %d raiders before their beam lifts a cow away." % RAIDERS
	label = "Cows"
	win_text = "The herd is safe. Buttercup did not even look up."
	duration = 150.0
	base_pay = 70
	engage_radius = 35.0


func setup() -> bool:
	var c = find_spot(55.0, 110.0)
	if c == null:
		return false
	centre = c
	for i in 3:
		var cow = critter(self, [Color(0.95, 0.93, 0.9), Color(0.5, 0.3, 0.2), Color(0.2, 0.2, 0.22)][i], Vector3(0.6, 0.6, 1.5), 0.35)
		var p = c + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5))
		p.y = ground(p.x, p.z)
		cow.global_position = p
		cow.rotation.y = rng.randf() * TAU
		cows.append(cow)
	cow_y = cows[0].global_position.y
	beam = part(self, cyl(0.6, 1.6, 14.0), cows[0].global_position + Vector3(0, 7.0, 0), mat(Color(0.4, 1.0, 0.5, 0.22), 1.5, true))
	beam.visible = false
	tag(cows[0], "Buttercup", Vector3(0, 1.9, 0))
	marker = centre + Vector3(0, 2, 0)
	return true


func begin() -> void:
	spawned = true
	for i in RAIDERS:
		var u = MiniUfo.instantiate()
		u.name = "mini_ufo_event_%d" % i
		add_child(u)
		var a = i * TAU / RAIDERS
		u.global_position = centre + Vector3(cos(a) * 9.0, 11.0, sin(a) * 9.0)
		raiders.append(u)
	beam.visible = true


func alive() -> int:
	var n = 0
	for u in raiders:
		if is_instance_valid(u) and not u.dead and u.life > 0:
			n += 1
	return n


func tick(delta: float) -> void:
	var n = alive()
	var cow: Node3D = cows[0]
	if n == 0:
		beam.visible = false
		cow.global_position.y = cow_y
		succeed()
		return
	lift += n * delta / LIFT_TIME
	cow.global_position.y = cow_y + lift * 12.0
	cow.rotation.y += delta * 0.8
	progress = "Raiders left: %d   ·   Buttercup is %d%% abducted" % [n, int(lift * 100.0)]
	if lift >= 1.0:
		cow.visible = false
		beam.visible = false
		fail("They got Buttercup. She'll be back by Tuesday, smelling of ozone.")


func timeout() -> void:
	director.finish("timeout", "The raiders got bored and left. So did one cow.")


func cleanup() -> void:
	for u in raiders:
		if is_instance_valid(u) and not u.dead:
			u.queue_free()
