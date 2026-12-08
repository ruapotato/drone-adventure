extends "res://features/replay/event_base.gd"
## Loose turkeys on Central Ave: herd them off the road into the marked
## patch of grass. A turkey walks away from a low drone, and wanders back
## toward the road when left alone.

const COUNT := 5
const PEN_R := 5.5
const SCARE := 9.0

var road := Vector3.ZERO
var pen := Vector3.ZERO
var birds: Array = []        # {node, penned, phase}
var penned := 0


func _init() -> void:
	title = "Loose turkeys"
	announce = "Valley event: wild turkeys are holding up traffic on Central Ave. Nobody dares honk."
	detail = "Herd all %d turkeys off the road into the green circle. They walk away from a low drone: get behind one and push it in. A parked turkey stays parked." % COUNT
	label = "Turkeys"
	win_text = "Central Ave is open. The turkeys have filed a complaint."
	duration = 240.0
	base_pay = 65
	engage_radius = 22.0


func setup() -> bool:
	# The spot nearest a road out of a few tries.
	var best = null
	var best_d = INF
	for i in 6:
		var s = find_spot(40.0, 100.0)
		if s == null:
			continue
		var rd = TQ.road_distance(world, s.x, s.z, 64.0)
		if best == null or rd < best_d:
			best = s
			best_d = rd
	if best == null:
		return false
	road = best
	var fps = TQ.building_footprints(world)
	var a0 = rng.randf() * TAU
	var found = false
	for i in 12:
		var a = a0 + i * TAU / 12.0
		var p = Vector3(road.x + cos(a) * 24.0, 0, road.z + sin(a) * 24.0)
		p.y = ground(p.x, p.z)
		if TQ.point_in_building(p + Vector3(0, 0.5, 0), fps, PEN_R) or absf(p.y - road.y) > 3.0:
			continue
		if TQ.road_distance(world, p.x, p.z, 64.0) < 6.0:
			continue
		# The birds walk straight there: no house in between, and inside video range.
		if TQ.segment_hits_building(road + Vector3(0, 0.5, 0), p + Vector3(0, 0.5, 0), fps, 1.0) or not has_video(p + Vector3(0, 2.0, 0)):
			continue
		pen = p
		found = true
		break
	if not found:
		return false
	part(self, ring(PEN_R, 0.12), pen + Vector3(0, 0.15, 0), mat(Color(0.35, 1.0, 0.45), 2.0, true))
	tag(self, "TURKEY PARKING", pen + Vector3(0, 2.2, 0), Color(0.6, 1.0, 0.65))
	for i in COUNT:
		var n = critter(self, Color(0.28, 0.2, 0.14), Vector3(0.26, 0.26, 0.4), 0.3)
		part(n, ball(0.05), Vector3(0, 0.5, 0.3), mat(Color(0.9, 0.15, 0.12)))
		var p = road + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4))
		p.y = ground(p.x, p.z)
		n.global_position = p
		birds.append({"node": n, "penned": false, "phase": rng.randf() * TAU})
	marker = road + Vector3(0, 1.5, 0)
	return true


func begin() -> void:
	marker = pen + Vector3(0, 1.5, 0)
	label = "Turkey parking"


func tick(delta: float) -> void:
	var dp = dpos()
	penned = 0
	for b in birds:
		var n: Node3D = b.node
		var p = n.global_position
		if b.penned:
			penned += 1
			n.rotation.x = maxf(sin(Time.get_ticks_msec() * 0.006 + b.phase), 0.0) * 0.5   # pecking
			continue
		if Vector2(p.x - pen.x, p.z - pen.z).length() < PEN_R - 0.5:
			b.penned = true
			continue
		var away = Vector3(p.x - dp.x, 0, p.z - dp.z)
		if away.length() < SCARE and dp.y - p.y < 7.0:
			walk(n, p + away.normalized() * 4.0, 3.3, delta)
		elif Vector2(p.x - road.x, p.z - road.z).length() > 3.0:
			walk(n, road, 0.6, delta)
	progress = "Turkeys parked: %d / %d" % [penned, COUNT]
	if penned >= COUNT:
		succeed()
