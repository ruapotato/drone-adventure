extends StaticBody3D
## A shootable / paintable / shockable / grabbable piece of a boss or a story
## gate (features/bosses). It sits on the airsoft layer, so the drone never
## bumps into it and only rounds, darts and the claw's ray see it.
##
## Damage arrives the way it does for the Mothership's parts
## (features/boss/boss_part.gd): world.hurt() does `body.life -= amount`, and
## the setter hands the amount to the owner. The other tools call:
##   paint_hit(point, normal, color)      the paintball launcher
##   shock_hit(drone, strength)           the shock pulse (group "shockable")
##   claw_grabbed(drone) / claw_released(drone, velocity)   the grabber claw
##                                        (group "grabbable", meta "claw_mass")
## The owner implements whichever of on_part_hit(part, amount),
## on_part_paint(part, point, color), on_part_shock(part, strength),
## on_part_grabbed(part, drone), on_part_released(part, drone, velocity) it
## cares about.

const LAYER := 1 << 10        # features/wanted/airsoft_body.gd LAYER

var boss: Node = null
var part_kind := "part"
var hp := 0.0
var index := 0
var held := false

const _FAKE := 1000.0
var _slivers := 0.0
var life: float:
	get:
		return _FAKE
	set(value):
		var amount = _FAKE - value
		if amount <= 0.0:
			return
		# The laser hurts every physics tick (a sliver each time): bundle the
		# slivers into round-sized hits, or every boss would spawn a burst of
		# particles and a clonk sixty times a second under the beam.
		if amount < 0.6:
			_slivers += amount
			if _slivers < 1.0:
				return
			amount = _slivers
			_slivers = 0.0
		if boss != null and is_instance_valid(boss) and boss.has_method("on_part_hit"):
			boss.on_part_hit(self, amount)


static func make(owner_node: Node, parent: Node3D, shape: Shape3D, xf: Transform3D, kind: String, hit_points := 0.0) -> StaticBody3D:
	var b = StaticBody3D.new()
	b.set_script(load("res://features/bosses/boss_hit.gd"))
	b.name = "boss_" + kind
	b.collision_layer = LAYER
	b.collision_mask = 0
	b.boss = owner_node
	b.part_kind = kind
	b.hp = hit_points
	var cs = CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	parent.add_child(b)
	b.transform = xf
	return b


func set_on(on: bool) -> void:
	collision_layer = LAYER if on else 0


func grabbable(mass: float) -> void:
	add_to_group("grabbable")
	set_meta("claw_mass", mass)


func shockable() -> void:
	add_to_group("shockable")


func paint_hit(point: Vector3, _normal: Vector3, color: Color) -> void:
	if boss != null and is_instance_valid(boss) and boss.has_method("on_part_paint"):
		boss.on_part_paint(self, point, color)
	else:
		# Nobody has an opinion about being painted: the paint at least sticks.
		load("res://features/wanted/airsoft_body.gd").add_blob(self, point, color)


func shock_hit(_drone, strength: float) -> void:
	if boss != null and is_instance_valid(boss) and boss.has_method("on_part_shock"):
		boss.on_part_shock(self, strength)


func claw_grabbed(drone) -> void:
	held = true
	if boss != null and is_instance_valid(boss) and boss.has_method("on_part_grabbed"):
		boss.on_part_grabbed(self, drone)


func claw_released(drone, velocity: Vector3) -> void:
	held = false
	if boss != null and is_instance_valid(boss) and boss.has_method("on_part_released"):
		boss.on_part_released(self, drone, velocity)
