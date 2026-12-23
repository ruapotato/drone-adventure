extends "res://features/bosses/boss_base.gd"
## HAROLD: the Bigfoot of the West Hollow woods. The hive's hum gives him a
## headache, so he throws pinecones at anything that buzzes. You do not beat
## him by shooting him (airsoft only annoys him). You calm him down:
##   1 LURE     He lumbers after the whoop. Stay low and just out of reach
##              and lead him to the four salmonberry bushes; he stops to eat.
##              Too far or too high and he throws pinecones (he roars first).
##   2 FETCH    Fed, he wants to play. He throws a big glowing stick; fly to
##              it (touching it picks it up) and bring it back to him. Three
##              fetches and he is happily worn out. Nothing hurts you here.
##   3 THE THORN  He sits down, and you can see what has been bothering him:
##              a shard of hive crystal stuck in his back, humming. Grab it
##              with the claw and pull (a gun round shatters it too).
## It ends with a friend, and the Squatch Whistle.

const Harold = preload("res://features/bosses/bigfoot/harold.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const BUSHES := 4
const FETCHES := 3
const FETCH_FIRST := 26.0        # metres he throws the first stick
const FETCH_MORE := 9.0          # ...and further each time
const PICK := 3.0                # how near the stick the whoop picks it up
const GIVE := 6.5                # how near Harold counts as bringing it back
const THORN_HP := 8.0
## Playtest: he out-walked the whoop and swatted it constantly. He is slower
## than a whoop at a cruise, and a swat stings instead of taking a quarter
## of the cell.
const WALK := 4.6
const RUN := 5.5
const REACH := 2.7
const SWAT_COST := 12.0
const CONE_COST := 9.0
const LOW := 8.0               # metres above the ground: "low enough to chase"

const BARKS := {
	"start": "Harold: HROOOOOOAAAR!   (Marv: That's him! That's HAROLD! Don't shoot, he bruises like a peach!)",
	"shot": "Harold: Hrmph!   (Shooting only annoys him. Lead him to the berry bushes.)",
	"swat": "Harold: HRAH!   (Swatted! Stay just out of arm's reach.)",
	"eat": "Harold: Mmmrrrm. Nom.",
	"play": "Harold: Hoo! Hoo hoo!   (He wants to play fetch.)",
	"fetch": "Harold: HOO!   (He claps. It sounds like two sofas.)",
	"sit": "Harold: Hrrrrnnn.   (He sits down, rubbing his back. Something is stuck in his fur.)",
	"thorn": "Harold: ...hoo?   (The hum in his head just stopped.)",
}

var harold: Node3D
var hitbox: StaticBody3D
var thorn: StaticBody3D
var bushes: Array = []          # {pos, node, done}
var fed := 0
var fetched := 0
var state := "chase"            # chase / eat / wind / fly / fetch / carry / cheer / pant / sit
var st := 0.0
var cone_t := 4.0
var cone_tell := 0.0
var annoyed := 0.0
var pelted := 0                 # rounds that hit Harold himself (features/achievements)
var stick: Node3D                # the fetch stick
var _beam: MeshInstance3D
var _stick_label: Node3D
var _rope: MeshInstance3D       # the tether the stick hangs on while carried
var _swing := Vector3.ZERO      # the stick's velocity on the tether
const TETHER := 3.2             # metres below the whoop: out of the camera
var _s_from := Vector3.ZERO
var _s_to := Vector3.ZERO
var swat_cd := 0.0
var outro := 9.0
var _gy := 0.0
var _gt := 0.0
var _said := {}
var _shot_cd := 0.0
var _dg_t := 0.0
var _dgy := 0.0


func begin() -> void:
	phases = 3
	leash = 150.0
	bar_label = "HAROLD'S GRUMPINESS"
	var g = ground_y(origin.x, origin.z, origin.y - 6.0)
	harold = Node3D.new()
	harold.set_script(Harold)
	add_child(harold)
	harold.top_level = true
	harold.global_position = Vector3(origin.x + 12.0, g, origin.z - 8.0)
	hitbox = Hit.make(self, self, box_shape(Vector3(1.9, 4.4, 1.3)), Transform3D.IDENTITY, "harold")
	hitbox.top_level = true
	hitbox.shockable()
	for i in BUSHES:
		var a = TAU * i / BUSHES + 0.4
		var p = Vector3(origin.x + cos(a) * 36.0, 0, origin.z + sin(a) * 36.0)
		p.y = ground_y(p.x, p.z, g)
		var n = Node3D.new()
		add_child(n)
		n.top_level = true
		n.global_position = p
		ball(n, 1.3, Vector3(0, 0.9, 0), mat(Color(0.2, 0.5, 0.22)), Vector3(1.2, 0.8, 1.2), 10)
		for k in 9:
			# On the bush's surface (it is 1.56 m wide, 1.04 m tall: at 1.2 m they were inside it).
			var by = sin(k * 1.9) * 0.5
			var br = 1.56 * sqrt(1.0 - pow(by / 1.04, 2.0)) + 0.04
			ball(n, 0.16, Vector3(cos(k * 0.7) * br, 0.9 + by, sin(k * 0.7) * br), mat(Color(1.0, 0.45, 0.25), 1.2), Vector3.ONE, 6)
		var l = sign3d(n, "SALMONBERRIES", Vector3(0, 3.2, 0), 0.012, Color(1.0, 0.6, 0.35), true)
		l.no_depth_test = true
		cyl(n, 0.12, 0.12, 30.0, Vector3(0, 17.0, 0), mat(Color(1.0, 0.6, 0.35), 2.0, 0.0, 0.35), Vector3.ZERO, 6)
		bushes.append({"pos": p, "node": n, "done": false})
	hint = "Don't shoot him. Stay low, just out of his reach, and lead him to a salmonberry bush."
	mgr.toast(BARKS.start, 4.5)


func _bark(k: String, once := true) -> void:
	if once and _said.has(k):
		return
	_said[k] = true
	mgr.toast(BARKS[k], 3.5)


func target() -> Vector3:
	if phase == 1:
		var best = origin
		var best_d = INF
		for b in bushes:
			if not b.done and b.pos.distance_to(dpos()) < best_d:
				best_d = b.pos.distance_to(dpos())
				best = b.pos + Vector3(0, 2.5, 0)
		return best
	if phase == 3 and is_instance_valid(thorn):
		return thorn.global_position
	if phase == 2 and is_instance_valid(stick) and (state == "fly" or state == "fetch"):
		return stick.global_position + Vector3(0, 1.0, 0)
	return harold.global_position + Vector3(0, 3.0, 0) if is_instance_valid(harold) else origin


func _walk(to: Vector3, v: float, delta: float) -> float:
	var hp = harold.global_position
	var d = Vector3(to.x - hp.x, 0, to.z - hp.z)
	var dist = d.length()
	if dist > 0.3:
		var step = d.normalized() * minf(v * delta, dist)
		hp += step
		harold.rotation.y = lerp_angle(harold.rotation.y, atan2(-d.x, -d.z), 1.0 - exp(-delta * 5.0))
		harold.speed = v
	else:
		harold.speed = 0.0
	_gt -= delta
	if _gt <= 0.0:
		_gt = 0.1
		_gy = ground_y(hp.x, hp.z, hp.y)
	hp.y = lerpf(hp.y, _gy, 1.0 - exp(-delta * 10.0))
	harold.global_position = hp
	return dist


func tick(delta: float) -> void:
	call = ""
	st += delta
	swat_cd = maxf(swat_cd - delta, 0.0)
	annoyed = maxf(annoyed - delta, 0.0)
	_shot_cd = maxf(_shot_cd - delta, 0.0)
	var dp = dpos()
	var hp = harold.global_position
	var flat = Vector2(dp.x - hp.x, dp.z - hp.z).length()
	var height = dp.y - hp.y
	hitbox.global_transform = Transform3D(Basis(Vector3.UP, harold.rotation.y), hp + Vector3(0, 2.2 if state != "sit" else 1.2, 0))
	match state:
		"chase":
			# "Low" is low over the ground you are flying over, too: the
			# hollow slopes, and skimming the grass uphill of him is not
			# "too high to follow".
			_dg_t -= delta
			if _dg_t <= 0.0:
				_dg_t = 0.2
				_dgy = ground_y(dp.x, dp.z, hp.y)
			var low = (height < LOW or dp.y - _dgy < LOW) and flat < 40.0
			var v = (WALK if phase == 1 else RUN) * (1.2 if annoyed > 0.0 else 1.0)
			if low:
				_walk(dp, v, delta)
				harold.arm_r = 70.0 if flat < 7.0 else 0.0
				harold.arm_l = harold.arm_r
				if flat < 7.0:
					call = "He is reaching for you: stay ahead of him!"
				cone_tell = 0.0
			else:
				harold.speed = 0.0
				_cones(delta, dp)
				if cone_tell <= 0.0:
					call = "Too far or too high for him to follow. Fly low and close to lead him."
			# Caught.
			if phase == 1 and flat < REACH and height < 5.6 and height > -1.0 and swat_cd <= 0.0:
				swat_cd = 2.5
				var away = Vector3(dp.x - hp.x, 0, dp.z - hp.z).normalized()
				hurt_drone(SWAT_COST, away * 9.0 + Vector3(0, 5.0, 0), "")
				_bark("swat", false)
			if phase == 1:
				for b in bushes:
					if not b.done and Vector2(b.pos.x - hp.x, b.pos.z - hp.z).length() < 5.0:
						b.done = true
						state = "eat"
						st = 0.0
						harold.speed = 0.0
						harold.chew = true
						harold.arm_r = 95.0
						harold.arm_l = 0.0
						_bark("eat", false)
						Sfx.play3d(self, "pop", b.pos, 0.0, 0.5, 80.0)
						break
		"eat":
			call = "He is eating. Breathe."
			if st > 3.5:
				harold.chew = false
				harold.arm_r = 0.0
				fed += 1
				for b in bushes:
					if b.done:
						b.node.visible = false
				drop_cell(dp + Vector3(0, 1.5, 0), 20.0)
				state = "chase"
				st = 0.0
				if fed >= BUSHES:
					_bark("play")
					set_phase(2, "Fed and frisky: now he wants to play fetch. He throws a glowing stick. Fly to it and bring it back, %d times." % FETCHES)
					hint = "Harold throws a big glowing stick. Fly into it to pick it up, then fly it back to him. %d fetches and he is worn out. Nothing here hurts you." % FETCHES
					state = "wind"
				else:
					mgr.toast("Bushes: %d/%d. Lead him to the next one." % [fed, BUSHES], 3.0)
		"wind":
			# Playtest: the old stage 2 was a game of tag whose lunges were
			# "just about impossible to dodge". It is fetch now: no dodging,
			# no damage, a thing to fly to and a thing to bring back.
			call = "He is winding up to throw the stick. Watch where it goes."
			harold.speed = 0.0
			harold.arm_r = 175.0
			harold.arm_l = 0.0
			harold.crouch = 0.5
			if not is_instance_valid(stick):
				_make_stick()
			stick.visible = true
			_beam.visible = false
			stick.global_position = harold.hand()
			if st > 1.2:
				_throw_stick(hp, dp)
		"fly":
			call = "Fetch! Follow the stick."
			harold.arm_r = 60.0
			harold.crouch = 0.0
			var k = clampf(st / 1.6, 0.0, 1.0)
			var p = _s_from.lerp(_s_to, k)
			p.y += sin(k * PI) * 11.0
			stick.global_position = p
			stick.rotation.x = st * 9.0
			if k >= 1.0:
				stick.rotation = Vector3(0, st, 0)
				_beam.visible = true
				state = "fetch"
				st = 0.0
				Sfx.play3d(self, "tonk", _s_to, 0.0, 0.7, 120.0)
		"fetch":
			call = "Fetch %d of %d: fly into the glowing stick to pick it up." % [fetched + 1, FETCHES]
			harold.speed = 0.0
			# He bounces on the spot, pointing at it.
			harold.crouch = 0.25 + sin(st * 6.0) * 0.25
			harold.arm_r = 95.0
			var to_s = stick.global_position - hp
			harold.rotation.y = lerp_angle(harold.rotation.y, atan2(-to_s.x, -to_s.z), 1.0 - exp(-delta * 4.0))
			var sp = stick.global_position
			if Vector2(dp.x - sp.x, dp.z - sp.z).length() < PICK and absf(dp.y - sp.y) < 7.0:
				state = "carry"
				st = 0.0
				_beam.visible = false
				_stick_label.visible = false
				_swing = Vector3.ZERO
				Sfx.play2d(self, "pop", -4.0, 1.3)
				mgr.toast("Got the stick! Fly it back to Harold.", 2.5)
		"carry":
			call = "You have the stick: fly it back to Harold. He is waiting where he threw it."
			_carry_stick(dp, delta)
			# He stays put, arms out, bouncing: the pilot brings it to him.
			# (Playtest: he walked over and took it, which felt like being
			# attacked and robbed.)
			harold.speed = 0.0
			harold.crouch = 0.15 + absf(sin(st * 5.0)) * 0.15
			harold.arm_r = 120.0
			harold.arm_l = 120.0
			var to_d = dp - hp
			harold.rotation.y = lerp_angle(harold.rotation.y, atan2(-to_d.x, -to_d.z), 1.0 - exp(-delta * 4.0))
			if flat < GIVE and height < 9.0:
				_rope.visible = false
				_stick_label.visible = true
				fetched += 1
				state = "cheer"
				st = 0.0
				harold.speed = 0.0
				_bark("fetch", false)
				drop_cell(dp + Vector3(0, 1.5, 0), 15.0)
				mgr.toast("Fetched %d of %d." % [fetched, FETCHES], 2.5)
		"cheer":
			call = "He is delighted."
			stick.global_position = harold.hand()
			harold.arm_r = 170.0
			harold.arm_l = 150.0 + sin(st * 14.0) * 25.0
			harold.crouch = 0.2 + absf(sin(st * 7.0)) * 0.3
			if st > 1.8:
				harold.crouch = 0.0
				harold.arm_l = 0.0
				st = 0.0
				if fetched >= FETCHES:
					stick.visible = false
					state = "pant"
				else:
					state = "wind"
		"pant":
			harold.arm_l = 0.0
			harold.arm_r = 0.0
			harold.speed = 0.0
			harold.crouch = 0.4 + sin(st * 9.0) * 0.1
			call = "He is catching his breath."
			if st > 2.2:
				harold.crouch = 0.0
				st = 0.0
				if phase == 1:
					state = "chase"
				elif fetched >= FETCHES:
					_sit_down()
				else:
					state = "wind"
		"sit":
			harold.speed = 0.0
			harold.arm_r = 205.0 if fmod(st, 5.0) < 1.2 else 0.0      # over the shoulder, scratching at it
			thorn.global_position = harold.back() if not thorn.held else thorn.global_position
			if thorn.held and thorn.global_position.distance_to(harold.back()) > 3.2:
				_thorn_out("pulled")
	progress = 1.0 - (0.3 * fed / BUSHES + 0.4 * fetched / FETCHES)
	if phase == 3:
		progress = 0.3


func _make_stick() -> void:
	stick = Node3D.new()
	add_child(stick)
	stick.top_level = true
	var wood = mat(Color(0.5, 0.33, 0.16), 0.6)
	cyl(stick, 0.11, 0.14, 2.2, Vector3.ZERO, wood, Vector3(0, 0, 90), 8)
	cyl(stick, 0.06, 0.08, 0.6, Vector3(0.5, 0.25, 0), wood, Vector3(0, 0, 35), 6)
	ball(stick, 0.22, Vector3(-1.1, 0, 0), mat(Color(1.0, 0.85, 0.3), 3.0), Vector3.ONE, 8)
	ball(stick, 0.22, Vector3(1.1, 0, 0), mat(Color(1.0, 0.85, 0.3), 3.0), Vector3.ONE, 8)
	_beam = cyl(stick, 0.14, 0.14, 34.0, Vector3(0, 17.0, 0), mat(Color(1.0, 0.85, 0.3), 2.5, 0.0, 0.4), Vector3.ZERO, 6)
	var l = sign3d(stick, "THE STICK\nfly into it", Vector3(0, 2.6, 0), 0.012, Color(1.0, 0.9, 0.5), true)
	l.no_depth_test = true
	_stick_label = l
	_beam.visible = false
	_rope = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.025
	cm.height = 1.0
	cm.radial_segments = 5
	_rope.mesh = cm
	_rope.material_override = mat(Color(0.85, 0.8, 0.6), 0.4)
	_rope.top_level = true
	_rope.visible = false
	add_child(_rope)


## Carried: the stick swings on a tether well below the whoop (the camera is
## on the whoop, and a 2 m log right under it filled the view), held level
## and crosswise, with a little pendulum lag.
func _carry_stick(dp: Vector3, delta: float) -> void:
	var anchor = dp + Vector3(0, -0.15, 0)
	var want = anchor + Vector3(0, -TETHER, 0)
	var p = stick.global_position
	_swing += (want - p) * 30.0 * delta
	_swing *= exp(-delta * 5.0)
	p += _swing * delta
	var off = p - anchor
	if off.length() > TETHER:
		p = anchor + off.normalized() * TETHER
	stick.global_position = p
	stick.rotation = Vector3(0, drone.rotation.y + PI * 0.5, 0)
	var top = anchor
	var bot = p + Vector3(0, 0.15, 0)
	var len = top.distance_to(bot)
	_rope.visible = len > 0.2
	if _rope.visible:
		var up = (top - bot) / len
		var side = up.cross(Vector3.RIGHT)
		if side.length() < 0.1:
			side = up.cross(Vector3.FORWARD)
		side = side.normalized()
		var b = Basis(side.cross(up).normalized(), up * len, side)
		_rope.global_transform = Transform3D(b, (top + bot) * 0.5)


## Thrown past the pilot, a bit further each time, never out of the arena.
func _throw_stick(hp: Vector3, dp: Vector3) -> void:
	var dir = Vector3(dp.x - hp.x, 0, dp.z - hp.z)
	dir = dir.normalized() if dir.length() > 1.0 else Vector3(-sin(harold.rotation.y), 0, -cos(harold.rotation.y))
	dir = dir.rotated(Vector3.UP, sin(fetched * 2.4 + 0.7) * 0.9)
	var to = hp
	for i in 8:
		to = hp + dir * (FETCH_FIRST + FETCH_MORE * fetched)
		var off = Vector3(to.x - origin.x, 0, to.z - origin.z)
		if off.length() > 70.0:
			off = off.normalized() * 70.0
			to = Vector3(origin.x + off.x, 0, origin.z + off.z)
		# Never into the creek: fetching it must not drown the whoop.
		if not TQ.near_water(to.x, to.z, 4.0):
			break
		dir = dir.rotated(Vector3.UP, TAU / 8.0)
	to.y = ground_y(to.x, to.z, hp.y) + 0.5
	_s_from = harold.hand()
	_s_to = to
	harold.rotation.y = atan2(-dir.x, -dir.z)
	state = "fly"
	st = 0.0
	Sfx.play3d(self, "honk", hp, 0.0, 0.8, 160.0)


func _cones(delta: float, dp: Vector3) -> void:
	if cone_tell > 0.0:
		cone_tell -= delta
		harold.arm_r = 170.0
		call = "He roars: PINECONE! Jink!"
		if cone_tell <= 0.0:
			harold.arm_r = 0.0
			var from = harold.hand()
			var aim = dp + drone.linear_velocity * 0.5
			var t = clampf(from.distance_to(aim) / 22.0, 0.6, 2.4)
			var v = (aim - from) / t + Vector3(0, 0.5 * 9.0 * t, 0)
			var n = Node3D.new()
			cyl(n, 0.12, 0.3, 0.7, Vector3.ZERO, mat(Color(0.4, 0.28, 0.16)), Vector3(90, 0, 0), 8)
			throw(n, from, v, 9.0, 1.2, t + 1.0, func(_at):
				hurt_drone(CONE_COST, Vector3.ZERO, "Bonk. Pinecone."))
		return
	cone_t -= delta
	if cone_t <= 0.0:
		cone_t = 3.6
		cone_tell = 1.0
		Sfx.play3d(self, "honk", harold.global_position, 0.0, 0.4, 160.0)


func _sit_down() -> void:
	state = "sit"
	st = 0.0
	harold.sit = true
	# Nothing of him is in the way of the claw now: the shard can be grabbed
	# from any side, not only from exactly behind.
	hitbox.set_on(false)
	_bark("sit")
	thorn = Hit.make(self, self, sphere_shape(0.6), Transform3D.IDENTITY, "thorn", THORN_HP)
	thorn.top_level = true
	thorn.grabbable(0.05)
	var m = mat(Color(0.75, 0.3, 1.0), 4.0)
	var pm = PrismMesh.new()
	pm.size = Vector3(0.3, 0.9, 0.3)
	add(thorn, pm, Vector3.ZERO, m, Vector3(-60, 0, 0))
	var l = OmniLight3D.new()
	l.light_color = Color(0.75, 0.3, 1.0)
	l.light_energy = 2.0
	l.omni_range = 5.0
	l.shadow_enabled = false
	thorn.add_child(l)
	var tag = sign3d(thorn, "HIVE SHARD\ngrab it (claw) and pull", Vector3(0, 0.9, 0), 0.0032, Color(0.85, 0.6, 1.0), true)
	tag.no_depth_test = true
	thorn.global_position = harold.back()
	set_phase(3, "He is worn out. There is a humming hive shard stuck in his back: grab it with the claw and pull it out.")
	hint = "Select the claw, grab the glowing shard in his back and fly away with it. (A gun round shatters it too.)"


func _thorn_out(how: String) -> void:
	if over:
		return
	burst(harold.back(), Color(0.75, 0.3, 1.0), 40, 8.0)
	if how == "shot":
		thorn.queue_free()
	harold.sit = false
	harold.arm_l = 170.0
	harold.arm_r = 170.0
	_bark("thorn")
	burst(harold.global_position + Vector3(0, 5, 0), Color(1.0, 0.4, 0.5), 20, 3.0)
	progress = 0.0
	win()


## After the win he waves both arms; the pulled shard is dropped.
func _process(_delta: float) -> void:
	if over and is_instance_valid(harold):
		harold.arm_l = 150.0 + sin(Time.get_ticks_msec() * 0.008) * 25.0
		harold.arm_r = 150.0 - sin(Time.get_ticks_msec() * 0.008) * 25.0
		if is_instance_valid(thorn) and not thorn.held:
			thorn.visible = false
			thorn.set_on(false)


func on_part_hit(part, amount: float) -> void:
	if over:
		return
	if part.part_kind == "thorn":
		part.hp -= amount
		if part.hp <= 0.0:
			_thorn_out("shot")
		return
	pelted += 1
	annoyed = 5.0
	if _shot_cd <= 0.0:
		_shot_cd = 6.0
		_bark("shot", false)


func on_part_shock(_part, _strength: float) -> void:
	# Static makes his fur stand on end. He finds it hilarious; it buys a breather.
	if state == "chase":
		state = "pant"
		st = 0.0
		mgr.toast("Harold: Hoo hoo hoo!   (His fur is standing straight out. He is too busy laughing to chase you.)", 3.5)
