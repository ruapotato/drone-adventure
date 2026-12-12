extends "res://features/bosses/boss_base.gd"
## HAROLD: the Bigfoot of the West Hollow woods. The hive's hum gives him a
## headache, so he throws pinecones at anything that buzzes. You do not beat
## him by shooting him (airsoft only annoys him). You calm him down:
##   1 LURE     He lumbers after the whoop. Stay low and just out of reach
##              and lead him to the four salmonberry bushes; he stops to eat.
##              Too far or too high and he throws pinecones (he roars first).
##   2 TAG      Fed, he wants to play. He crouches, then lunges in a straight
##              line: cut sideways. Six lunges dodged and he is winded.
##   3 THE THORN  He sits down, and you can see what has been bothering him:
##              a shard of hive crystal stuck in his back, humming. Grab it
##              with the claw and pull (a gun round shatters it too).
## It ends with a friend, and the Squatch Whistle.

const Harold = preload("res://features/bosses/bigfoot/harold.gd")

const BUSHES := 4
const LUNGES := 6
const THORN_HP := 8.0
## Playtest (a sloppy pilot at 5 m/s, 0.4 s late on every tell): he out-walked
## the whoop, swatted it on the way to every lunge, and the lunge followed
## the pilot until the instant it left, so side-stepping did nothing. Seven
## whoops lost without once getting past the tag game. Now he is slower than
## a whoop at a cruise, he commits to his line before he goes, and a tag
## stings instead of taking a quarter of the cell.
const WALK := 4.6
const RUN := 5.5
const REACH := 2.7
const SWAT_COST := 12.0
const TAG_COST := 14.0
const CONE_COST := 9.0
const TELL := 1.2              # crouch before a lunge
const TELL_LOCK := 1.0         # ...and from here on he no longer turns with you
const LUNGE_SPEED := 22.0
const LUNGE_TIME := 0.6
const LUNGE_HIT := 2.0
const LOW := 8.0               # metres above the ground: "low enough to chase"

const BARKS := {
	"start": "Harold: HROOOOOOAAAR!   (Marv: That's him! That's HAROLD! Don't shoot, he bruises like a peach!)",
	"shot": "Harold: Hrmph!   (Shooting only annoys him. Lead him to the berry bushes.)",
	"swat": "Harold: HRAH!   (Swatted! Stay just out of arm's reach.)",
	"eat": "Harold: Mmmrrrm. Nom.",
	"play": "Harold: Hoo! Hoo hoo!   (He wants to play tag. He's 'it'.)",
	"miss": "Harold: Hrf... hrf...",
	"sit": "Harold: Hrrrrnnn.   (He sits down, rubbing his back. Something is stuck in his fur.)",
	"thorn": "Harold: ...hoo?   (The hum in his head just stopped.)",
}

var harold: Node3D
var hitbox: StaticBody3D
var thorn: StaticBody3D
var bushes: Array = []          # {pos, node, done}
var fed := 0
var dodged := 0
var state := "chase"            # chase / eat / tell / lunge / pant / sit
var st := 0.0
var cone_t := 4.0
var cone_tell := 0.0
var annoyed := 0.0
var pelted := 0                 # rounds that hit Harold himself (features/achievements)
var lunge_dir := Vector3.ZERO
var lunge_hit := false
var swat_cd := 0.0
var outro := 9.0
var _gy := 0.0
var _gt := 0.0
var _said := {}
var _shot_cd := 0.0
var _dg_t := 0.0
var _dgy := 0.0
var lane: MeshInstance3D        # where the next lunge will go
var _lane_mat: StandardMaterial3D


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
	# Playtest: "I don't really know what got him through stage 2": the
	# lunge was a crouch and a line of text. Now the lane he will jump down
	# is painted on the ground while he crouches (amber while he still turns
	# with you, red once he has committed), and the count stays on screen.
	lane = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = Vector3(LUNGE_HIT * 2.0, 0.12, LUNGE_SPEED * LUNGE_TIME + LUNGE_HIT)
	lane.mesh = bm
	_lane_mat = StandardMaterial3D.new()
	_lane_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lane_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lane_mat.no_depth_test = true
	_lane_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	lane.material_override = _lane_mat
	lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lane.visible = false
	add_child(lane)
	lane.top_level = true
	hint = "Don't shoot him. Stay low, just out of his reach, and lead him to a salmonberry bush."
	mgr.toast(BARKS.start, 4.5)


func _show_lane(hp: Vector3, locked: bool) -> void:
	if lunge_dir == Vector3.ZERO:
		lane.visible = false
		return
	var half = (LUNGE_SPEED * LUNGE_TIME + LUNGE_HIT) * 0.5
	var mid = hp + lunge_dir * half
	var far = hp + lunge_dir * half * 2.0
	# Lies along the slope between his feet and the far end.
	var y1 = ground_y(far.x, far.z, hp.y)
	var along = Vector3(far.x - hp.x, y1 - hp.y, far.z - hp.z).normalized()
	var side = along.cross(Vector3.UP).normalized()
	var up = side.cross(along).normalized()
	lane.global_transform = Transform3D(Basis(side, up, -along), Vector3(mid.x, (hp.y + y1) * 0.5 + 0.25, mid.z))
	var pulse = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.03)
	_lane_mat.albedo_color = Color(1.0, 0.15, 0.1, 0.45 + 0.2 * pulse) if locked else Color(1.0, 0.7, 0.15, 0.3)
	lane.visible = true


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
	if state != "tell" and state != "lunge":
		lane.visible = false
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
				elif phase == 2:
					call = "Tag: dodged %d of %d. Stay low and near him; when he crouches, leave the red lane." % [dodged, LUNGES]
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
			elif phase == 2 and low and flat < 11.0 and st > 1.0:
				state = "tell"
				st = 0.0
				harold.speed = 0.0
				Sfx.play3d(self, "beep", hp, 0.0, 0.5, 100.0)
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
					set_phase(2, "Fed and frisky: now he wants to play tag. When he crouches, a red lane shows his jump. Get out of it! %d dodges tire him out." % LUNGES)
					hint = "Stay low and near him. When he crouches, a lane on the ground shows where he will jump: fly sideways out of it. Dodge %d jumps to tire him out." % LUNGES
				else:
					mgr.toast("Bushes: %d/%d. Lead him to the next one." % [fed, BUSHES], 3.0)
		"tell":
			harold.crouch = 1.0
			harold.arm_l = 40.0
			harold.arm_r = 40.0
			call = "He is crouching: get out of the lane!" if st < TELL_LOCK else "JUMP! Out of the red lane, sideways!"
			if st < TELL_LOCK or lunge_dir == Vector3.ZERO:
				# He lines up on you, then commits: the last moment of the
				# crouch is yours to get off the line.
				harold.rotation.y = lerp_angle(harold.rotation.y, atan2(-(dp.x - hp.x), -(dp.z - hp.z)), 1.0 - exp(-delta * 6.0))
				var to_d = Vector3(dp.x - hp.x, 0, dp.z - hp.z)
				lunge_dir = to_d.normalized() if to_d.length() > 0.3 else Vector3(-sin(harold.rotation.y), 0, -cos(harold.rotation.y))
			_show_lane(hp, st >= TELL_LOCK)
			if st > TELL:
				lunge_hit = false
				state = "lunge"
				st = 0.0
		"lunge":
			harold.crouch = 0.3
			harold.arm_l = 100.0
			harold.arm_r = 100.0
			harold.speed = 12.0
			hp += lunge_dir * LUNGE_SPEED * delta
			hp.y = ground_y(hp.x, hp.z, hp.y)
			harold.global_position = hp
			if not lunge_hit and Vector2(dp.x - hp.x, dp.z - hp.z).length() < LUNGE_HIT and height < 6.0:
				lunge_hit = true
				hurt_drone(TAG_COST, lunge_dir * 8.0 + Vector3(0, 5.0, 0), "Tagged! That one does not count. Leave the red lane before he jumps.")
			if st > LUNGE_TIME:
				harold.crouch = 0.0
				harold.speed = 0.0
				lunge_dir = Vector3.ZERO
				state = "pant"
				st = 0.0
				if not lunge_hit:
					dodged += 1
					_bark("miss", false)
					mgr.toast("Dodged! %d of %d." % [dodged, LUNGES], 2.5)
		"pant":
			harold.arm_l = 0.0
			harold.arm_r = 0.0
			harold.crouch = 0.4 + sin(st * 9.0) * 0.1
			call = "He is catching his breath."
			if st > 2.2:
				harold.crouch = 0.0
				state = "chase"
				st = 0.0
				if dodged >= LUNGES:
					_sit_down()
		"sit":
			harold.speed = 0.0
			harold.arm_r = 150.0 if fmod(st, 5.0) < 1.2 else 0.0      # scratching at it
			thorn.global_position = harold.back() if not thorn.held else thorn.global_position
			if thorn.held and thorn.global_position.distance_to(harold.back()) > 3.2:
				_thorn_out("pulled")
	progress = 1.0 - (0.3 * fed / BUSHES + 0.4 * dodged / LUNGES)
	if phase == 3:
		progress = 0.3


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
	if state == "chase" or state == "tell":
		state = "pant"
		st = 0.0
		mgr.toast("Harold: Hoo hoo hoo!   (His fur is standing straight out. He is too busy laughing to chase you.)", 3.5)
