extends "res://features/bosses/boss_base.gd"
## JINX: the valley's other FPV pilot (seventeen, hot-pink whoop called
## Mosquito, lives in the house with the living-room gate track). She turns
## up three times, as one script with three stages:
##   race    act 1: two laps of six gates round the Meadow Ridge relay.
##   duel    act 2: a dogfight round the Cloud Mast. Orbit, tail-chase, joust.
##   final   act 4: one fast lap where she shoots back, then the fight. Win
##           the lap and she starts the fight already rattled.
## Drone against drone: she never stops moving, flashes white before every
## burst, and can be beaten by shooting her whoop (airsoft: it just trips her
## failsafe) or by flying better: every burst you dodge completely overheats
## her video transmitter a little.

const HoopLook = preload("res://features/hoops/hoop_look.gd")
const GATE_R := 3.2
const CLEAR := 30.0                # gates at least this far above the ground: clear of the tallest firs
const PELLET_SPEED := 30.0
const PELLET_COST := 5.0
const CELL_EVERY := 16.0           # a power cell drifts in this often while she is shooting: the Cloud Mast has nowhere near to land
const BURST := 3
const DODGE_HEAT := 5.0            # "damage" for a burst that misses completely

const STAGES := {
	"race": {"modes": ["race", "race"], "gates": 6, "radius": 30.0, "pace": 5.0, "hp": 0.0, "shoots": false},
	"duel": {"modes": ["orbit", "tail", "joust"], "gates": 0, "radius": 0.0, "pace": 5.6, "hp": 60.0, "shoots": true},
	"final": {"modes": ["race", "orbit", "joust"], "gates": 8, "radius": 42.0, "pace": 6.6, "hp": 70.0, "shoots": true},
}

const BARKS := {
	"go": "Jinx: Three, two, one, GO! Try to keep up, rookie!",
	"ahead": "Jinx: Bye-eee!",
	"behind": "Jinx: Hey! No fair being good at this!",
	"lap": "Jinx: Last lap! My grandma laps faster and she flies a kite!",
	"burst": "Jinx: Hold still, it only stings a little!",
	"dodge": "Jinx: You DODGED that? Ugh, my VTX is cooking.",
	"hit": "Jinx: Ow! Okay, that one counted.",
	"tail": "Jinx: Check your six, rookie. Oh wait. You don't have mirrors.",
	"joust": "Jinx: Chicken! Straight at each other! First to flinch buys the props!",
	"race_lost": "Jinx took that one. Fly back through the start gate when you want another go: she is slowing down for you.",
	"final_won_lap": "Jinx: You won the lap?! Fine. FINE. Guns it is.",
	"final_lost_lap": "Jinx: Lap's mine! Now let's see if you can shoot.",
}

var cfg: Dictionary
var mode := ""
var jinx: Node3D
var body: StaticBody3D
var led: MeshInstance3D
var led_mat: StandardMaterial3D
var hp := 0.0
var hp_max := 1.0
var gates: Array = []            # gate centres (world)
var gate_nodes: Array = []
var laps := 1
var my_gate := 0                 # the pilot's next gate (counts through laps)
var her_gate := 0
var total := 0
var countdown := 3.5
var racing := false
var pace := 5.0
var vel := Vector3.ZERO
var side := 1.0
var jink_t := 0.0
var burst_t := 4.0
var tell := 0.0
var shots_left := 0
var shot_t := 0.0
var burst_hits := 0
var burst_live := 0
var stun := 0.0
var joust_state := 0             # 0 backing off, 1 charging
var joust_t := 0.0
var joust_dir := Vector3.ZERO
var outro := 7.0
var race_won := false
var _said := {}
var _cell_t := 10.0


func begin() -> void:
	cfg = STAGES[stage]
	calm_weather = true
	_calm(true)
	phases = cfg.modes.size()
	bar_label = "JINX"
	hp_max = maxf(float(cfg.hp), 1.0)
	hp = float(cfg.hp)
	pace = float(cfg.pace)
	if stage == "race":
		# She eases off a little after every race she wins.
		pace *= maxf(1.0 - 0.06 * int(mgr.record(id).get("losses", 0)), 0.7)
	_build_jinx()
	jinx.global_position = origin + Vector3(3, 1.5, -3)
	if int(cfg.gates) > 0:
		_build_gates(int(cfg.gates), float(cfg.radius))
		laps = 2 if stage == "race" else 1
		total = gates.size() * laps
		jinx.global_position = gates[0] + Vector3(2.0, 0.5, 0) - _gate_dir(0) * 6.0
	_enter(0)
	match stage:
		"race":
			mgr.say([["jinx", "(radio) Two laps, six gates, round the relay. Winner keeps the valley. Loser buys props."]], "rival_race_start")
		"duel":
			mgr.say([["jinx", "(radio) Airsoft only, first whoop to failsafe loses. I flash before I shoot. I'm nice like that."]], "rival_duel_start")
		"final":
			mgr.say([["jinx", "(radio) One lap, eight gates, and this time I shoot back. Then we settle it properly."]], "rival_final_start")


func _build_jinx() -> void:
	jinx = Node3D.new()
	jinx.name = "jinx"
	add_child(jinx)
	jinx.top_level = true
	var pink = mat(Color(1.0, 0.2, 0.6), 0.5)
	var dark = mat(Color(0.1, 0.1, 0.12))
	box(jinx, Vector3(0.16, 0.06, 0.22), Vector3.ZERO, pink)
	ball(jinx, 0.08, Vector3(0, 0.05, -0.02), pink)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			torus(jinx, 0.085, 0.11, Vector3(sx * 0.13, 0, sz * 0.13), pink)
			cyl(jinx, 0.085, 0.085, 0.005, Vector3(sx * 0.13, 0.01, sz * 0.13), mat(Color(0.2, 0.2, 0.22), 0.0, 0.0, 0.3), Vector3.ZERO, 10)
	box(jinx, Vector3(0.02, 0.02, 0.1), Vector3(0, -0.04, -0.12), dark)         # her gun
	led_mat = mat(Color(1.0, 0.2, 0.6), 4.0)
	led = ball(jinx, 0.035, Vector3(0, 0.03, 0.12), led_mat, Vector3.ONE, 8)
	var l = OmniLight3D.new()
	l.light_color = Color(1.0, 0.3, 0.7)
	l.light_energy = 1.2
	l.omni_range = 4.0
	l.shadow_enabled = false
	jinx.add_child(l)
	var tag = sign3d(jinx, "JINX", Vector3(0, 0.45, 0), 0.0035, Color(1.0, 0.45, 0.8), true)
	tag.no_depth_test = true
	jinx.scale = Vector3.ONE * 2.2     # a 9 cm whoop is a dot at 20 m: hers reads
	body = Hit.make(self, self, sphere_shape(0.85), Transform3D.IDENTITY, "jinx")       # generous: one round in ten landed on 0.65 for a sloppy aim
	body.top_level = true          # (not under the scaled model: physics bodies dislike scale)
	body.shockable()


func _build_gates(n: int, radius: float) -> void:
	for i in n:
		var a = TAU * i / n
		var r = radius + 7.0 * sin(i * 2.3)
		var p = origin + Vector3(cos(a) * r, 3.0 * sin(i * 1.7), sin(a) * r)
		# Above the treetops: the Meadow Ridge relay stands in tall firs.
		p.y = maxf(p.y, ground_y(p.x, p.z, origin.y - 8.0) + CLEAR)
		gates.append(p)
	for i in n:
		var g = Node3D.new()
		add_child(g)
		g.top_level = true
		g.global_position = gates[i]
		var d = _gate_dir(i)
		g.global_basis = Basis.looking_at(d, Vector3.UP)
		var m = mat(Color(1.0, 0.3, 0.65), 1.0)
		torus(g, GATE_R - 0.25, GATE_R, Vector3.ZERO, m, Vector3(90, 0, 0))
		sign3d(g, str(i + 1), Vector3(0, GATE_R + 0.7, 0), 0.012, Color(1, 1, 1), true)
		gate_nodes.append({"node": g, "mat": m})


## Trees under the course are taken out (a few a tick, again every so often
## as the forest streams in), so no gate or the line between two gates has a
## fir through it.
var _clear_q: Array = []
var _clear_t := 0.0
func _clear_trees(delta: float) -> void:
	var w = _inst
	if w == null and world != null:
		w = world.get_node_or_null("VoxelLodTerrain/VoxelInstancer")
	if w == null or not w.has_method("remove_instances_in_sphere"):
		return
	_inst = w
	_clear_t -= delta
	if _clear_t <= 0.0 and _clear_q.is_empty():
		_clear_t = 12.0
		var n = gates.size()
		# A sphere every 8 m along the course (three per leg left gaps on
		# the long legs, and tall firs just outside leaned their tips into
		# the gates), and a wider one round each gate.
		for i in n:
			var a: Vector3 = gates[i]
			var b: Vector3 = gates[(i + 1) % n]
			var steps = maxi(int(ceil(a.distance_to(b) / 8.0)), 1)
			for j in steps:
				var p: Vector3 = a.lerp(b, float(j) / steps)
				_clear_q.append(Vector4(p.x, ground_y(p.x, p.z, p.y - CLEAR), p.z, 18.0 if j == 0 else 12.0))
	for k in 3:
		if _clear_q.is_empty():
			break
		var c: Vector4 = _clear_q.pop_front()
		# Tall enough to catch a fir rooted on a slope above or below.
		for dy in [0.0, 10.0, -10.0]:
			_inst.remove_instances_in_sphere(Vector3(c.x, c.y + dy, c.z), c.w)
var _inst = null


func _gate_dir(i: int) -> Vector3:
	var n = gates.size()
	var d = gates[(i + 1) % n] - gates[(i - 1 + n) % n]
	d.y = 0.0
	return d.normalized() if d.length() > 0.1 else Vector3.FORWARD


func _enter(i: int) -> void:
	mode = cfg.modes[i]
	if i > 0:
		drop_cell(dpos() + Vector3(0, 1.5, 0), 30.0)
	match mode:
		"race":
			if i == 0:
				racing = false
				countdown = 3.5
				hint = "Line up at gate 1. Fly the gates in order. Beat Jinx to the last one."
		"orbit":
			hint = "She circles and jinks. Track her and shoot. She flashes white before a burst: dodge sideways."
			burst_t = 3.0
		"tail":
			hint = "She is on your tail! Turn hard to face her, then shoot. Dodging her bursts overheats her too."
			_bark("tail")
			burst_t = 2.5
		"joust":
			hint = "Head-on passes. Shoot as she comes, then step aside at the last moment."
			_bark("joust")
			joust_state = 0
			joust_t = 0.0
	if i > 0:
		set_phase(i + 1, hint)
	else:
		phase = 1


func _bark(k: String, once := true) -> void:
	if once and _said.has(k):
		return
	_said[k] = true
	mgr.toast(BARKS[k], 3.0)


func target() -> Vector3:
	if mode == "race" and not gates.is_empty():
		return gates[my_gate % gates.size()]
	return jinx.global_position if is_instance_valid(jinx) else origin


func tick(delta: float) -> void:
	call = ""
	stun = maxf(stun - delta, 0.0)
	match mode:
		"race":
			_race(delta)
		"orbit":
			_orbit(delta)
		"tail":
			_tail(delta)
		"joust":
			_joust(delta)
	if mode != "race" or (bool(cfg.shoots) and racing):
		_shooting(delta)
	if mode != "race":
		_cell_t -= delta
		if _cell_t <= 0.0:
			_cell_t = CELL_EVERY
			drop_cell(dpos() + Vector3(randf_range(-4.0, 4.0), 2.5, randf_range(-4.0, 4.0)))
	_face(delta)
	body.global_position = jinx.global_position
	if mode == "race":
		progress = 1.0 - float(my_gate) / maxf(total, 1.0)
		if stage == "final":
			progress = 1.0 - 0.3 * float(my_gate) / maxf(total, 1.0)
	else:
		var k = hp / hp_max
		progress = k * 0.7 if stage == "final" else k
		var want = 1
		var n = cfg.modes.size() - (1 if stage == "final" else 0)
		if k <= 1.0 / n:
			want = n
		elif n == 3 and k <= 2.0 / 3.0:
			want = 2
		var idx = want - 1 + (1 if stage == "final" else 0)
		if idx > phase - 1:
			_enter(idx)


func _fly_to(p: Vector3, speed: float, delta: float, accel := 14.0) -> void:
	if stun > 0.0:
		speed *= 0.25
	vel = vel.move_toward((p - jinx.global_position).limit_length(speed), accel * delta)
	jinx.global_position += vel * delta


func _face(delta: float) -> void:
	var f = (dpos() - jinx.global_position) if mode != "race" else vel
	f.y = 0.0
	if f.length() > 0.3:
		var b = Basis.looking_at(f.normalized(), Vector3.UP).rotated(Vector3.UP, 0.0)
		jinx.global_basis = jinx.global_basis.orthonormalized().slerp(b, 1.0 - exp(-delta * 8.0)).scaled(Vector3.ONE * 2.2)


# --- The race -----------------------------------------------------------------------

func _race(delta: float) -> void:
	var n = gates.size()
	# The same look as every hoop course (features/hoops/hoop_look.gd): the
	# next gate gold, the one after it orange, the rest pale and dim.
	for i in n:
		var ahead = (i - my_gate % n + n) % n
		HoopLook.paint_std(gate_nodes[i].mat, HoopLook.kind(ahead, 0))
	_clear_trees(delta)
	if not racing:
		# The countdown runs once the pilot is on the line.
		var d = dpos().distance_to(gates[0])
		if d > 14.0:
			call = "Fly to gate 1 to start."
			countdown = 3.5
			time = 0.0
			return
		countdown -= delta
		call = "GO!" if countdown <= 0.0 else str(int(ceil(countdown)))
		time = 0.0
		# Flying through gate 1 is a start too, and that pass counts: nobody
		# should have to turn round and take the first gate a second time.
		var through = d < GATE_R
		if countdown <= 0.0 or through:
			racing = true
			my_gate = 1 if through else 0
			her_gate = 0
			call = "GO!"
			_bark("go")
			Sfx.play2d(self, "beep", -4.0, 1.5)
		return
	clock = mgr.fmt_time(time)
	if stage == "race":
		clock = "LAP %d/%d   %s" % [mini(my_gate / n + 1, laps), laps, clock]
	# The pilot.
	if dpos().distance_to(gates[my_gate % n]) < GATE_R:
		my_gate += 1
		Sfx.play2d(self, "beep", -8.0, 1.2 + 0.05 * (my_gate % n))
		if my_gate == n and laps > 1:
			_bark("lap")
		if my_gate >= total:
			_race_over(true)
			return
	# Jinx: gate to gate at her pace, easing off when far ahead, pushing when behind.
	var lead = her_gate - my_gate
	var v = pace * (0.82 if lead >= 2 else (1.12 if lead <= -2 else 1.0))
	var tgt: Vector3 = gates[her_gate % n]
	_fly_to(tgt, v, delta, 9.0)
	if jinx.global_position.distance_to(tgt) < 1.6:
		her_gate += 1
		if her_gate >= total:
			_race_over(false)
			return
	if lead >= 2:
		_bark("ahead")
	elif lead <= -2:
		_bark("behind")


func _race_over(won: bool) -> void:
	race_won = won
	if stage == "race":
		if won:
			win()
		else:
			var r = mgr.record(id)
			r["losses"] = int(r.get("losses", 0)) + 1
			fail(BARKS.race_lost)
		return
	# The finale: the lap decides how the fight starts.
	racing = false
	clock = ""
	for g in gate_nodes:
		g.node.visible = false
	if won:
		hp = hp_max * 0.6
		mgr.toast(BARKS.final_won_lap, 3.5)
	else:
		mgr.toast(BARKS.final_lost_lap, 3.5)
	_enter(1)


# --- The fight ----------------------------------------------------------------------

func _orbit(delta: float) -> void:
	jink_t -= delta
	if jink_t <= 0.0:
		jink_t = randf_range(1.3, 2.3)
		side = -side if randf() < 0.6 else side
	var dp = dpos()
	var rel = jinx.global_position - dp
	rel.y = 0.0
	if rel.length() < 0.5:
		rel = Vector3(1, 0, 0)
	var a = atan2(rel.z, rel.x) + side * 0.5
	var p = dp + Vector3(cos(a), 0, sin(a)) * 12.0 + Vector3(0, 1.5 + sin(time * 1.7) * 2.0, 0)
	_fly_to(p, pace, delta)


func _tail(delta: float) -> void:
	var back = drone.global_transform.basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.1 else Vector3(0, 0, 1)
	var p = dpos() + back * 8.0 + Vector3(sin(time * 2.3) * 2.0, 1.2, 0)
	_fly_to(p, pace * 1.15, delta)


func _joust(delta: float) -> void:
	joust_t += delta
	var dp = dpos()
	if joust_state == 0:
		# Backing off to a run-up 34 m out.
		var away = jinx.global_position - dp
		away.y = 0.0
		away = away.normalized() if away.length() > 0.5 else Vector3(1, 0, 0)
		_fly_to(dp + away * 34.0 + Vector3(0, 1.0, 0), pace * 1.6, delta)
		if joust_t > 3.2:
			joust_state = 1
			joust_t = 0.0
			joust_dir = (dp - jinx.global_position).normalized()
			Sfx.play3d(self, "beep", jinx.global_position, 0.0, 1.8, 120.0)
	else:
		call = "JOUST! She is coming straight at you!"
		vel = joust_dir * 15.0 * (0.25 if stun > 0.0 else 1.0)
		jinx.global_position += vel * delta
		# One clonk per charge: she was inside 0.9 m for several frames of a
		# pass and hit on every one (seven or more x 14 = dead whatever the
		# charge). After the hit she peels off and backs away for the next run.
		if jinx.global_position.distance_to(dp) < 0.9:
			hurt_drone(14.0, joust_dir * 5.0 + Vector3(0, 2, 0), "Clonk! Jinx: Ha! You flinched LATE!")
			jinx.global_position += Vector3(0, 1.6, 0)
			joust_state = 0
			joust_t = 0.0
			return
		if joust_t > 4.2 or (jinx.global_position - dp).dot(joust_dir) > 12.0:
			joust_state = 0
			joust_t = 0.0


func _shooting(delta: float) -> void:
	led_mat.albedo_color = Color(1, 1, 1) if tell > 0.0 else Color(1.0, 0.2, 0.6)
	led_mat.emission = led_mat.albedo_color
	led_mat.emission_energy_multiplier = 9.0 if tell > 0.0 else 4.0
	if shots_left > 0:
		shot_t -= delta
		if shot_t <= 0.0:
			shot_t = 0.13
			shots_left -= 1
			_pellet()
		return
	if tell > 0.0:
		tell -= delta
		call = "White flash: burst incoming! Jink sideways!"
		if tell <= 0.0:
			shots_left = BURST
			shot_t = 0.0
			burst_hits = 0
			burst_live = BURST
		return
	if mode == "joust" and joust_state == 0:
		return
	burst_t -= delta
	if burst_t <= 0.0 and stun <= 0.0:
		burst_t = 3.6 if mode == "orbit" else (3.4 if mode == "tail" else 3.0)
		if mode == "race":
			burst_t = 5.0
			if her_gate > my_gate:
				return          # she only shoots the leader
		tell = 0.65
		_bark("burst")
		Sfx.play3d(self, "beep", jinx.global_position, -4.0, 2.0, 80.0)


func _pellet() -> void:
	var from = jinx.global_position
	var dp = dpos()
	var tof = from.distance_to(dp) / PELLET_SPEED
	var aim = dp + drone.linear_velocity * tof * 0.55 + Vector3(randf_range(-0.25, 0.25), randf_range(-0.25, 0.25), randf_range(-0.25, 0.25))
	var n = Node3D.new()
	ball(n, 0.06, Vector3.ZERO, mat(Color(1.0, 0.5, 0.8), 6.0), Vector3.ONE, 6)
	Sfx.play3d(self, "pop", from, -8.0, 1.8, 60.0)
	throw(n, from, (aim - from).normalized() * PELLET_SPEED, 0.0, 0.42, 2.2, func(_at):
		burst_hits += 1
		hurt_drone(PELLET_COST, Vector3.ZERO, "")
		_pellet_done(), func(_at): _pellet_done())


func _pellet_done() -> void:
	burst_live -= 1
	if burst_live > 0 or burst_hits > 0 or mode == "race" or over:
		return
	# A clean dodge: her transmitter runs hotter.
	_bark("dodge")
	_damage(DODGE_HEAT)


func _damage(amount: float) -> void:
	if mode == "race":
		stun = 0.5         # in a race a hit only makes her wobble
		return
	hp = maxf(hp - amount, 0.0)
	if hp <= 0.0:
		_beaten()


func _beaten() -> void:
	burst(jinx.global_position, Color(1.0, 0.4, 0.8), 30, 5.0)
	led_mat.albedo_color = Color(0.2, 0.2, 0.2)
	led_mat.emission_energy_multiplier = 0.0
	win()


## After the win: her whoop failsafes and settles to the ground.
func _process(delta: float) -> void:
	if not over or not is_instance_valid(jinx) or stage == "race":
		return
	var g = ground_y(jinx.global_position.x, jinx.global_position.z, origin.y - 9.0)
	jinx.global_position.y = move_toward(jinx.global_position.y, maxf(g + 0.3, origin.y - 12.0), 3.0 * delta)


func on_part_hit(_part, amount: float) -> void:
	if over:
		return
	burst(jinx.global_position, Color(1.0, 0.5, 0.8), 6, 3.0)
	Sfx.play3d(self, "tonk", jinx.global_position, -6.0, 2.2, 80.0)
	_bark("hit")
	_damage(amount)


func on_part_shock(_part, _strength: float) -> void:
	stun = 3.0
	tell = 0.0
	shots_left = 0
	mgr.toast("Jinx: BZZT. Rude! I can't feel my sticks!", 2.5)


func on_part_paint(_part, _point: Vector3, _color: Color) -> void:
	stun = maxf(stun, 1.5)
	burst_t += 2.0
	mgr.toast("Jinx: My LENS! That's my own paint gun, you thief!", 2.5)
