extends "res://features/replay/event_base.gd"
## Candy City sprinkle delivery rush: a sprinkle storm is on (the city's own
## weather), and three Glonk want their sprinkles while they are fresh. Pick
## the jar up in Sprinkle Square and fly it round.

const D = preload("res://features/candy_city/candy_data.gd")
const STOPS := 3

var city: Node3D
var pickup := Vector3.ZERO
var stops: Array = []        # {pos, name}
var meshes: Array = []
var jar: MeshInstance3D
var next := 0


func _init() -> void:
	title = "Sprinkle rush"
	announce = "Valley event: sprinkle storm over the Candy City! The Glonk want theirs delivered while it's fresh."
	detail = "Grab the sprinkle jar in Sprinkle Square, then deliver to %d Glonk before the storm passes." % STOPS
	label = "Sprinkle jar"
	win_text = "Fresh sprinkles all round. Peer review: delicious."
	duration = 150.0
	base_pay = 70
	engage_radius = 3.5


func setup() -> bool:
	city = director.city()
	if city == null:
		return false
	var plaza: Vector3 = D.ISLANDS.plaza[0]
	pickup = city.to_world(plaza + Vector3(4.0, 2.6, 4.0))
	var folk = D.FOLK.duplicate()
	for i in STOPS:
		var f = folk.pop_at(rng.randi() % folk.size())
		stops.append({"pos": city.to_world((f.pos as Vector3) + Vector3(0, 2.6, 0)), "name": str(f.name)})
	jar = part(self, cyl(0.25, 0.3, 0.55), pickup, mat(Color(1.0, 0.55, 0.8), 1.2))
	beacon(self, pickup - Vector3(0, 2.0, 0), Color(1.0, 0.55, 0.8), 14.0)
	for s in stops:
		var m = part(self, ring(1.6, 0.07), s.pos, mat(Color(1.0, 0.9, 0.3), 2.0, true))
		m.visible = false
		meshes.append(m)
	marker = pickup
	return true


func begin() -> void:
	jar.visible = false
	if city.has_method("sprinkle_storm"):
		city.sprinkle_storm(duration)
	var u = replay.ui()
	if u != null and u.has_method("set_carrying"):
		u.set_carrying("valley_event", "sprinkles")
	_look()


func _look() -> void:
	for i in meshes.size():
		meshes[i].visible = i == next
	marker = stops[next].pos
	label = stops[next].name


func tick(_delta: float) -> void:
	progress = "Delivered %d / %d   ·   next: %s" % [next, STOPS, stops[mini(next, STOPS - 1)].name]
	if dist_to(stops[next].pos) < 3.2:
		next += 1
		if next >= STOPS:
			succeed()
			return
		replay.toast("%s: \"Fresh! Still crunchy!\"" % stops[next - 1].name, 2.5)
		_look()


func timeout() -> void:
	director.finish("timeout", "The storm passed. The sprinkles went soft. %d Glonk went without." % (STOPS - next))


func cleanup() -> void:
	var u = replay.ui()
	if u != null and u.has_method("set_carrying"):
		u.set_carrying("valley_event", "")
