extends RefCounted
## Shared pieces for the animals' comedic comebacks (the gun is an airsoft
## toy: nothing is hurt, but the wildlife has opinions).
##
##   hitbox()  a gun-only hitbox (features/wanted/airsoft_body.gd, layer 11):
##             the drone and every other ray ignore it, rounds call on_hit.
##   knock()   a scripted shove like mini_ufo.gd's hit_drone(): never down
##             into the ground, nothing during drone.spawn_grace, and never
##             the finishing blow (drone.gd's figure_damage() turns a velocity
##             change above 4 m/s into that much power loss, so a knock that
##             would leave less than MIN_LEFT power is softened to a bump).
##   nip()     a small power-cell drain (a peck, a nip) with the same floor.

const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")

const MIN_LEFT := 12.0        # animals never take the drone below this power
const HARMLESS := 3.8         # m/s: below drone.gd's damage threshold of 4


## True if the drone must be left alone (gone, dead, or just spawned).
static func protected(drone) -> bool:
	if drone == null or not is_instance_valid(drone) or bool(drone.get("dead")):
		return true
	var g = drone.get("spawn_grace")
	return g != null and float(g) > 0.0


static func power_left(drone) -> float:
	var p = drone.get("power_cell")
	var e = drone.get("extra_power_cell")
	return (float(p) if p != null else 100.0) + (float(e) if e != null else 0.0)


## Shoves the drone by `speed` m/s along `dir`. Returns the speed applied.
static func knock(drone, dir: Vector3, speed: float) -> float:
	if protected(drone) or not (drone is RigidBody3D):
		return 0.0
	var grounded: bool = drone.has_method("touching_ground") and drone.touching_ground()
	if dir.length() < 0.01:
		dir = Vector3.UP
	dir = dir.normalized()
	dir.y = maxf(dir.y, 0.7 if grounded else 0.35)
	dir = dir.normalized()
	var scale = drone.get("crash_damage_scale")
	var cost: float = speed * (float(scale) if scale != null else 1.0)
	if speed > HARMLESS and power_left(drone) - cost < MIN_LEFT:
		speed = HARMLESS
	drone.linear_velocity += dir * speed
	if "shake" in drone:
		drone.shake = maxf(float(drone.shake), 0.4 if speed > HARMLESS else 0.2)
	return speed


## Drains `amount` power unless that would take the drone under MIN_LEFT.
static func nip(drone, amount: float) -> bool:
	if protected(drone) or not drone.has_method("draw_power"):
		return false
	if "shake" in drone:
		drone.shake = maxf(float(drone.shake), 0.15)
	if power_left(drone) - amount < MIN_LEFT:
		return false
	drone.draw_power(amount)
	return true


## One gun-only hitbox with a sphere per entry of `count`; returns
## [body, [CollisionShape3D...]]. Move the shapes (herds) or let the body
## ride its parent (single animals). on_hit(point, from_pos, shape_index).
static func hitbox(owner_node: Node3D, radius: float, at: Vector3, on_hit: Callable, count := 1) -> Array:
	var s := SphereShape3D.new()
	s.radius = radius
	var body: StaticBody3D = AirsoftBody.make(owner_node, s, Transform3D(Basis(), at), on_hit, "animal")
	var shapes := [body.get_child(0)]
	for i in range(1, count):
		var cs := CollisionShape3D.new()
		cs.shape = s
		cs.position = at
		body.add_child(cs)
		shapes.append(cs)
	# Paintballs (features/combat/paintball.gd): the animal wears the splat
	# (on its own sphere, which follows it) and takes it as a noise.
	body.set("on_paint", func(point: Vector3, _normal: Vector3, color: Color, shape: int):
		painted(owner_node, shapes, shape, point, color))
	return [body, shapes]


## A paintball landed on animal `shape` of a hitbox made by hitbox().
static func painted(owner_node: Node3D, shapes: Array, shape: int, point: Vector3, color: Color) -> void:
	if not is_instance_valid(owner_node) or shapes.is_empty():
		return
	var cs: CollisionShape3D = shapes[clampi(shape, 0, shapes.size() - 1)]
	var r: float = (cs.shape as SphereShape3D).radius
	# On the sphere's surface, towards where the ball came in.
	var out: Vector3 = point - cs.global_position
	out = out.normalized() * r * 0.9 if out.length() > 0.01 else Vector3(0, r, 0)
	AirsoftBody.add_blob(cs, cs.global_position + out, color, 4, clampf(r * 0.7, 0.08, 0.4))
	owner_node.set_meta("painted", int(owner_node.get_meta("painted", 0)) + 1)
	if owner_node.has_method("hear_noise"):
		owner_node.hear_noise(point)


## Call while the animal is awake. drone.gd's touching_ground() casts a
## default-mask ray 9 cm down, which would see a hitbox the drone is sitting
## in (a pecking turkey under it) and count as "landed": switch off any
## sphere the drone is inside or right on top of. Rounds fired from there
## would not have far to go anyway.
static func clear_of_drone(shapes: Array, drone) -> void:
	if drone == null or not is_instance_valid(drone):
		return
	var dp: Vector3 = drone.global_position
	for cs in shapes:
		var r: float = (cs.shape as SphereShape3D).radius * cs.global_transform.basis.get_scale().x + 0.15
		var off: bool = (cs as CollisionShape3D).global_position.distance_squared_to(dp) < r * r
		if cs.disabled != off:
			cs.disabled = off


## Index of the entry of `points` nearest to p.
static func nearest(points: PackedVector3Array, p: Vector3) -> int:
	var best := 0
	var bd := INF
	for i in points.size():
		var d := points[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return best
