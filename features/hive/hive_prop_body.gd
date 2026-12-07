extends StaticBody3D
## Hitbox of a destructible hive prop (pods, egg sacs, tech panels, crystal
## growths, cage locks). Gun rounds call airsoft_hit(); the laser and
## anything else ends in world.hurt(body, n), which for a `life` property
## does `body.life -= n` - both end in target.on_prop_hit(index, amount).

const ROUND_DAMAGE := 1.2
const _FAKE := 1000.0

var target: Object = null
var index := 0

var life: float:
	get:
		return _FAKE
	set(value):
		var amount = _FAKE - value
		if amount > 0.0 and target != null and is_instance_valid(target):
			target.on_prop_hit(index, amount)


func airsoft_hit(_point: Vector3, _from_pos: Vector3, _shape_index := 0) -> void:
	if target != null and is_instance_valid(target):
		target.on_prop_hit(index, ROUND_DAMAGE)
