extends StaticBody3D
## A shootable hive part. Bullets and the laser end in world.hurt(body, n),
## which for anything with a `life` property does `body.life -= n`. This
## turns that into target.on_hit(n, self), so the owner decides what a hit is
## worth (shields, armour, dead husks...).

var target: Node = null

const _FAKE := 1000.0
var life: float:
	get:
		return _FAKE
	set(value):
		var amount = _FAKE - value
		if amount > 0.0 and target != null and is_instance_valid(target):
			target.on_hit(amount, self)
