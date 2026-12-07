extends "res://features/replay/event_base.gd"
## Lost dog: find it by its barking, then lead it home. It follows a drone
## that stays close; fly off and it sits down to wait.

const FOLLOW_SPEED := 4.6
const LEASH := 30.0

var dog: Node3D
var owner_p: Node3D
var home := Vector3.ZERO
var _wag := 0.0


func _init() -> void:
	title = "Lost dog"
	announce = "Valley event: somebody's dog has slipped its lead. You can hear barking nearby."
	detail = "Find the dog, then lead it home. It follows a drone that flies low and slow."
	label = "Barking"
	win_text = "Home again. Good dog. Very good drone."
	duration = 210.0
	base_pay = 60
	engage_radius = 12.0


func setup() -> bool:
	var h = find_spot(40.0, 90.0)
	var d = find_spot(90.0, 170.0)
	if h == null or d == null or (h as Vector3).distance_to(d) < 50.0:
		return false
	home = h
	owner_p = person(self, home, "townsfolk", 1 + rng.randi() % 40)
	tag(owner_p, "Biscuit Junior! Here, boy!", Vector3(0, 2.3, 0))
	dog = critter(self, Color(0.85, 0.6, 0.3), Vector3(0.2, 0.18, 0.46))
	dog.global_position = d
	part(dog, ball(0.05), Vector3(0, 0.36, -0.26), mat(Color(0.95, 0.9, 0.8)))
	tag(dog, "woof!", Vector3(0, 0.9, 0), Color(1, 1, 1), 45.0)
	marker = dog
	return true


func begin() -> void:
	marker = home
	label = "Home"
	replay.toast("He likes you! Lead him home, and don't lose him.", 4.0)


func tick(delta: float) -> void:
	var dp = dpos()
	var dd = Vector2(dp.x - dog.global_position.x, dp.z - dog.global_position.z).length()
	var left = Vector2(home.x - dog.global_position.x, home.z - dog.global_position.z).length()
	if left < 5.0:
		if owner_p.has_method("cheer"):
			owner_p.cheer()
		succeed()
		return
	if dd > LEASH:
		progress = "He lost sight of you. Go back for him."
		marker = dog
		label = "Dog"
	else:
		marker = home
		label = "Home"
		progress = "Dog is %d m from home" % int(left)
		if dd > 2.5:
			walk(dog, dp, FOLLOW_SPEED, delta)
	_wag += delta * 14.0
	dog.rotation.z = sin(_wag) * 0.06
