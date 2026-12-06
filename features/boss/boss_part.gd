extends AnimatableBody3D
## A shootable piece of the UFO boss: its armoured hull, a shield pod or the
## core. Bullets end in world.hurt(), which for anything with a `life`
## property does `body.life -= amount`. This turns that into a call on the
## boss, which decides what the hit is worth (armour, open/closed core...).

var boss: Node = null
## "hull", "pod" or "core".
var part_kind := "hull"
## Hit points for pods (the boss keeps the real health).
var hp := 0.0

const _FAKE := 1000.0
var life: float:
	get:
		return _FAKE
	set(value):
		var amount = _FAKE - value
		if amount > 0.0 and boss != null and is_instance_valid(boss):
			boss.on_part_hit(self, amount)
