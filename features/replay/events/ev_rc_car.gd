extends "res://features/replay/event_base.gd"
## Time trial pop-up: a kid with an RC car reckons it is faster than your
## drone. Fly through the start ring, then race the car through the low
## rings to the finish.

const GATES := 5
const GAP := 22.0
const RING_R := 1.7
const CAR_SPEED := 4.8          # a whoop cruising at 5 to 6 m/s through the rings wins, just

var points: Array = []       # ring centres; [0] is the start
var meshes: Array = []
var path: Array = []         # the car's ground points
var car: Node3D
var next := 1
var car_d := 0.0
var car_len := 0.0
var race_t := 0.0


func _init() -> void:
	title = "RC car challenge"
	announce = "Valley event: a kid with an RC car says it can beat your drone. The kid is nine. The car is fast."
	detail = "Fly through the start ring, then beat the RC car through %d low rings." % GATES
	label = "Start ring"
	win_text = "The kid demands a rematch. The car needs new batteries."
	duration = 75.0
	base_pay = 60
	engage_radius = RING_R


func setup() -> bool:
	var s = find_spot(40.0, 90.0)
	if s == null:
		return false
	var fps = TQ.building_footprints(world)
	var heading = rng.randf() * TAU
	var p: Vector3 = s
	path = [p]
	for i in GATES:
		var ok = false
		for attempt in 6:
			var h = heading + rng.randf_range(-0.6, 0.6)
			var q = Vector3(p.x + cos(h) * GAP, 0, p.z + sin(h) * GAP)
			q.y = ground(q.x, q.z)
			if (TQ.available() and TQ.near_water(q.x, q.z, 5.0)) or TQ.segment_hits_building(p + Vector3(0, 1.8, 0), q + Vector3(0, 1.8, 0), fps, RING_R + 1.0) or absf(q.y - p.y) > 6.0 \
					or not has_video(q + Vector3(0, 1.9, 0)):
				continue
			heading = h
			p = q
			ok = true
			break
		if not ok:
			return false
		path.append(p)
	for i in path.size():
		points.append(path[i] + Vector3(0, 1.9, 0))
		car_len += (path[i] as Vector3).distance_to(path[i - 1]) if i > 0 else 0.0
	for i in points.size():
		var face: Vector3 = (points[i + 1] - points[i]) if i < points.size() - 1 else (points[i] - points[i - 1])
		meshes.append(hoop(self, points[i], face, RING_R, Color(0.35, 1.0, 0.5) if i == 0 else Color(1.0, 0.6, 0.2, 0.5)))
	car = Node3D.new()
	add_child(car)
	part(car, box(Vector3(0.2, 0.08, 0.36)), Vector3(0, 0.1, 0), mat(Color(0.9, 0.15, 0.15), 0.3))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			part(car, cyl(0.06, 0.06, 0.05), Vector3(sx * 0.12, 0.06, sz * 0.13), mat(Color(0.1, 0.1, 0.1)), Vector3(0, 0, 90))
	part(car, cyl(0.004, 0.004, 0.4), Vector3(0.06, 0.32, -0.12), mat(Color(0.8, 0.8, 0.8)))
	car.global_position = path[0] + Vector3(1.2, 0, 0)
	var side = Vector3(-sin(heading), 0, cos(heading)) * 2.5
	var kid = person(self, path[0] + side, "townsfolk", 1 + rng.randi() % 40, 0.72)
	tag(kid, "Bet you can't beat Turbo Gerald!", Vector3(0, 2.6, 0))
	marker = points[0]
	return true


func begin() -> void:
	meshes[0].visible = false
	_look()
	replay.toast("GO! The car is off!", 2.0)


func _look() -> void:
	for i in range(1, meshes.size()):
		meshes[i].visible = i >= next
		meshes[i].material_override = mat(Color(1.0, 0.9, 0.3) if i == next else Color(1.0, 0.6, 0.2, 0.4), 2.0, true)
	marker = points[mini(next, points.size() - 1)]
	label = "Ring %d" % next


func tick(delta: float) -> void:
	race_t += delta
	car_d += CAR_SPEED * clampf(0.3 + race_t * 0.45, 0.3, 1.0) * delta
	# The car along its path.
	var left = car_d
	for i in range(1, path.size()):
		var a: Vector3 = path[i - 1]
		var b: Vector3 = path[i]
		var seg = a.distance_to(b)
		if left <= seg or i == path.size() - 1:
			var p = a.lerp(b, clampf(left / maxf(seg, 0.01), 0.0, 1.0))
			p.y = ground(p.x, p.z)
			car.global_position = p
			car.rotation.y = atan2(b.x - a.x, b.z - a.z)
			break
		left -= seg
	if dist_to(points[next]) < RING_R + 0.15:
		next += 1
		if next >= points.size():
			succeed("You beat Turbo Gerald by %d m. " % int(maxf(car_len - car_d, 0.0)) + win_text)
			return
		_look()
	progress = "Ring %d / %d   ·   car %d m from the finish" % [next, GATES, int(maxf(car_len - car_d, 0.0))]
	if car_d >= car_len:
		fail("Beaten by a toy car called Turbo Gerald. It happens to the best of us.")
