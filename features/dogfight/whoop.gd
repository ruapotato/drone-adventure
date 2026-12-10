extends "res://features/dogfight/fighter.gd"
## A club pilot. Three layers:
##
##   * the brain decides where to go and who to shoot (hunt, break to cover,
##     pickups, the hoop / shuttle objectives, routes on nav.gd's grid);
##   * the pilot turns that into the four stick axes a pad would send
##     (throttle, yaw, pitch, roll, plus the aim button and the gimbal stick),
##     through this pilot's reaction lag, hand smoothing, wobble and nerve;
##   * the whoop is the player's whoop: airframe.gd, a RigidBody3D flown by
##     features/flight/flight_model.gd, the code drone.gd flies the player
##     with, with the stock drone's own constants and collision shape. It
##     bumps into the gym, the other whoops and the player for real.
##
## So every pilot has the same craft, and the differences between Wobbles
## and the champion are all in the hands: how far and how fast they move the
## sticks, how late, how steadily, and how they choose to attack. The gun is
## the player's: fixed along the FPV camera (tilted up 24.8 degrees), 90 m/s,
## six rounds a second. To shoot, a pilot settles into aim mode (the
## player's aim mode: a levelled hover with the gun gimbal free), charges
## nose-down so the uptilt looks level, or orbits from below.
## Each pilot's style is its row in arena_data.gd (FLIGHT defaults + PILOTS).
##
## Hittable by the player's real gun rounds through an airsoft hitbox
## (features/wanted/airsoft_body.gd), and by pellets.gd directly.

const Kit = preload("res://features/dogfight/mesh_kit.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Airframe = preload("res://features/dogfight/airframe.gd")
const Flight = preload("res://features/flight/flight_model.gd")
const G := 9.8
const TICK := 1.0 / 60.0
const MODEL_SCALE := 0.75         # LED hoods on: the frame underneath is the player's 9 cm one

var P := {}
var rng: RandomNumberGenerator
var nav = null
var origin := Vector3.ZERO
var body: RigidBody3D = null      # airframe.gd
var model: Node3D
var tell_mesh: MeshInstance3D
var bubble: MeshInstance3D
var hitbox: StaticBody3D
var hit_shape: SphereShape3D

# What the pilot reads off the craft each tick.
var yaw := 0.0
var lean := 1.0                   # how upright (1 = level)
var aim_mode := false             # the brain wants the aim button held
var stick := [0.0, 0.0, 0.667, 0.0, 0.0]     # after lag and smoothing: pitch, roll (share of full tilt), thrust, yaw rate, gimbal
var _lag: Array = []              # the pilot's commands on their way to the sticks
var _lag_i := 0
var _tau := 0.2
var _kyaw := 1.5
var _kp := 1.0
var _kz := 1.5
var _noise := Vector3.ZERO        # hand wobble (pitch, roll) and throttle bobble
var _noise_to := Vector3.ZERO
var _last_vel := Vector3.ZERO
var _base := {}                   # airframe fields a pickup changes, as they were
var shaken := 0.0                 # just clipped something: seconds of extra wobble
var lost_t := 0.0                 # lost it after a knock: seconds with the sticks let go
var turtle_t := 0.0               # seconds spent upside down on the floor
var bloom := 0.0
var since_shot := 9.0
var manual = null                 # tests: {"want": Vector3, "yaw": float, "aim": bool} flown instead of the brain
var popup_t := 0.0
var _pop_dir := Vector3.ZERO
var _unstuck_at := -99.0
var _unstuck_p := Vector3.ZERO
var stat_resets := 0
var stat_by := {"aim": 0, "joust": 0, "under": 0}   # rounds fired, by how the attack was flown
var stat_first := [0.0, 0]      # seconds from gaining sight to the first round (sum, count)
var stat_exposed := 0.0        # seconds in the target's sight without firing
var stat_los := 0.0
var stat_aim_held := 0.0
var _los_at := -1.0
var stat_bumps := 0
var stat_tumbles := 0

# Brain.
var target = null
var mode := "wander"
var goal := Vector3.ZERO          # arena-local
var wp := Vector3.ZERO            # the waypoint being flown to (arena-local)
var has_wp := false
var path := PackedVector3Array()
var path_i := 0
var path_t := 0.0
var path_goal := Vector3(999, 999, 999)
var think_t := 0.0
var los := false
var orbit_dir := 1.0
var orbit_t := 0.0
var flip_cd := 0.0
var height_off := 0.0
var alt_pref := 3.0
var seen: Array = []              # [time, position, velocity] of the target
var aim_err := Vector2.ZERO
var aim_dir := Vector3.ZERO       # where the pilot is trying to put the crosshair
var aim_dist := 0.0
var pattern := "peek"             # how this attack is flown: peek (from cover, in aim mode), joust or under
# Cover, peek, shoot (the peek pattern).
var cps := "none"                 # none, to_cover, settle, peek, duck
var cps_t := 0.0
var cov_pos := Vector3.ZERO       # the hiding place (arena-local)
var peek_pos := Vector3.ZERO      # the spot beside it with a line of fire
var peeks_left := 0
var cov_eval_t := 0.0
var cov_used: Array = []          # the last few hiding places (not straight back to the same edge)
var peek_fired := false
var _cov_fail := 0
var anchor = null                 # tests: hold this arena-local point (the brain still looks, aims and fires)
var camp_set := false
var _wait_n := 0
var _unseen_t := 0.0
var stat_sight := 0.0           # seconds with a clear line to the target
var stat_idle := 0.0            # ...of those, not firing and not on the way to or from cover
var stat_busy := 0.0            # ...of those, firing or between bursts
var stat_rng := {}              # range band -> [rounds, hits]
var unfair := false             # the top setting: no handicaps on eyes, hands or nerve
var last_seen_vel := Vector3.ZERO
var stat_peeks := 0
var stat_peeks_fired := 0
var stat_peeks_cut := 0
var _jink_t := 0.0
var _tracked_t := 0.0
var peek_hp := 0.0
var last_seen := Vector3.ZERO     # where the target was last actually seen (arena-local)
var last_seen_t := -99.0
var sight_ok := false             # a clear line to the target, whether or not this pilot is looking that way
var joust_out := 0.0
var joust_dir := Vector3.ZERO
var burst_left := 0
var burst_end := 0.0
var shot_t := 0.0
var gap_t := 1.0
var tell_t := 0.0
var evade_t := 0.0
var evade_cd := 0.0
var pick_t := 0.0
var pick_spot = null
var mode_t := 0.0
var unstick_t := 0.0
var stuck_p := Vector3.ZERO      # where it was at the last check, and the one before
var stuck_p2 := Vector3.ZERO
var stuck_t := 0.0
var flips := 0.0
var holding := false              # a deliberate hover (king of the hoop)
var zone_a := 0.0
var _resting := false
var _down_t := 0.0
var _blink := 0.0
var stat_unstuck := 0
var paint_mesh: MeshInstance3D = null     # the last attacker's paint (show_paint)
var paint_t := 0.0
static var _blot: ArrayMesh = null

## Tests only: fly the tactics as they were before the long-range fixes (for before / after numbers).
static var legacy := false
static var _yaw_table := PackedFloat32Array()     # yaw rate (rad/s) at stick 0, 1/32 .. 1


func setup(p_arena, pilot_id: String, p_rng: RandomNumberGenerator) -> void:
	arena = p_arena
	rng = p_rng
	nav = arena.nav
	origin = arena.global_position
	P = Data.FLIGHT.duplicate()
	P.merge(Data.PILOTS[pilot_id], true)
	display = str(P["call"])
	pilot_name = str(P.name)
	tagline = str(P.tag)
	color = P.color
	max_hp = float(P.hp) * Data.HP_SCALE
	hp = max_hp
	orbit_dir = 1.0 if rng.randf() < 0.5 else -1.0
	height_off = rng.randf_range(-1.0, 1.5)
	alt_pref = rng.randf_range(1.6, 6.5)
	think_t = rng.randf() * 0.2
	gap_t = 0.8 + rng.randf()
	body = Airframe.new()
	body.name = "airframe"
	arena.add_child(body)
	body.setup()
	body.pilot = self
	_base = {"thrust_to_weight": body.thrust_to_weight, "quadratic_drag": body.quadratic_drag, "gun_rate_of_fire": body.gun_rate_of_fire}
	if _yaw_table.is_empty():
		for i in 33:
			_yaw_table.append(Flight.bf_rate(i / 32.0, body.yaw_rc_rate, body.yaw_super_rate, body.yaw_expo))
	# How hard a pilot can correct without chasing their own tail depends on
	# how late their hands are: gains follow from the lag (sharp > 0.5 overshoots).
	var tau = float(P.lag) + float(P.smooth) + 0.06
	_kyaw = float(P.sharp) / tau
	_kp = float(P.sharp) / (tau + 0.13)
	_kz = float(P.sharp) * 1.4 / (tau + 0.1)
	# The ladder's difficulty setting sharpens or dulls the pilot (never the airframe).
	var dk = clampi(int(arena.progress.get("difficulty", 1)), 0, 3) if not is_seat_sheet(pilot_id) else 1
	if legacy:
		P.err = float(P.err) * [1.6, 1.0, 0.7, 1.0][dk]
		P.react = float(P.react) * [1.5, 1.0, 0.75, 1.0][dk]
		P.lag = float(P.lag) * [1.3, 1.0, 0.8, 1.0][dk]
		P.hide = float(P.hide) * [1.5, 1.0, 0.75, 0.25][dk]
		P.expose = float(P.expose) * [1.3, 1.0, 0.85, 1.0][dk]
		P.tell = float(P.tell) * [1.3, 1.0, 0.7, 0.0][dk]
	else:
		# Club is the gentle setting; Pro (the default) is meant to be a real fight
		# from the first match; Ace is most of the way to Unfair.
		P.err = float(P.err) * [1.7, 0.55, 0.4, 1.0][dk]
		P.react = float(P.react) * [1.5, 0.65, 0.5, 1.0][dk]
		P.lag = float(P.lag) * [1.3, 0.8, 0.65, 1.0][dk]
		P.hide = float(P.hide) * [1.5, 0.7, 0.5, 0.25][dk]
		P.expose = float(P.expose) * [1.3, 0.85, 0.75, 1.0][dk]
		P.tell = float(P.tell) * [1.3, 0.6, 0.4, 0.0][dk]
		P.gap = float(P.gap) * [1.2, 0.5, 0.35, 1.0][dk]
		P.burst = int(P.burst) + [0, 2, 3, 0][dk]
	P["predict"] = [0.0, 0.3, 0.7, 1.0][dk] if legacy else [0.0, 0.6, 0.85, 1.0][dk]
	P["notice"] = 999.0 if legacy else [2.5, 1.0, 0.5, 0.15][dk]
	if dk == 2:
		P.peeks = mini(int(P.peeks), 2)
		P.duck = maxf(float(P.duck), 0.8)
		P.lead = maxf(float(P.lead), 0.95)
	unfair = dk == 3
	if unfair:
		# Same whoop, same gun, same hit points; everything else at the limit.
		P.merge({"err": 0.15, "react": 0.1, "lag": 0.034, "smooth": 0.03, "sharp": 0.55, "stick": 1.0, "comp": 1.0, "wobble": 0.2,
			"bobble": 0.005, "crash": 0.0, "expose": 0.9, "peeks": 1, "duck": 1.0, "hold": 2.0, "lead": 1.0, "vert": 1.0, "gimbal": 1.0,
			"pickup": 1.0, "burst": 6, "gap": 0.3, "margin": 0.5, "nerve": 15.0, "fov": 140.0, "speed": maxf(float(P.speed), 7.0),
			"turn": 280.0, "attack": [0.9, 0.0, 0.1]}, true)
	tau = float(P.lag) + float(P.smooth) + 0.06
	_tau = float(P.lag) + float(P.smooth)
	_kyaw = float(P.sharp) * 2.2 / tau
	_kp = float(P.sharp) / (tau + 0.13)
	_kz = float(P.sharp) * 1.4 / (tau + 0.1)
	_lag.resize(maxi(1, int(round(float(P.lag) / TICK))))
	for i in _lag.size():
		_lag[i] = [0.0, 0.0, 1.0 / body.thrust_to_weight, 0.0, 0.0, false]
	_pick_pattern()
	model = Node3D.new()
	model.scale = Vector3.ONE * MODEL_SCALE
	body.add_child(model)
	var mi = MeshInstance3D.new()
	mi.mesh = whoop_mesh(color, pilot_id)
	mi.layers = Kit.LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(mi)
	var k = Kit.new()
	k.sphere("glow", Vector3(0, 0.02, 0), 0.13, Color(1, 1, 1), 8, 4)
	tell_mesh = k.instance("tell")
	tell_mesh.visible = false
	model.add_child(tell_mesh)
	var kb = Kit.new()
	kb.sphere("clear", Vector3.ZERO, 0.5, Color(0.3, 0.9, 1.0, 0.22), 12, 6)
	bubble = kb.instance("bubble")
	bubble.visible = false
	add_child(bubble)
	hit_shape = SphereShape3D.new()
	hit_shape.radius = Data.WHOOP_RADIUS
	hitbox = AirsoftBody.make(self, hit_shape, Transform3D.IDENTITY, _on_round, "dogfight")


func _exit_tree() -> void:
	if body != null and is_instance_valid(body):
		body.queue_free()


static func is_seat_sheet(id: String) -> bool:
	return id == "human" or id == "ace" or id == "expert" or id == "camper"


func aim_vector() -> Vector3:
	return gun_dir() if body != null else Vector3.ZERO


static func _band(d: float) -> int:
	return 10 if d < 15.0 else (20 if d < 25.0 else (30 if d < 34.0 else 38))


## fighter.gd: one of this pilot's rounds landed, from this far.
func note_hit(d: float) -> void:
	var band = _band(d)
	if not stat_rng.has(band):
		stat_rng[band] = [0, 0]
	stat_rng[band][1] += 1


## Held still on the pad (the countdown).
func set_frozen(on: bool) -> void:
	body.freeze = on


## A pickup changes the airframe exactly as it changes the player's drone.
func _fx_changed() -> void:
	if body == null or not is_instance_valid(body):
		return
	body.gun_rate_of_fire = float(_base.gun_rate_of_fire) * (2.0 if fx.has("rapid") else 1.0)
	body.thrust_to_weight = float(_base.thrust_to_weight) * (Data.TURBO_THRUST if fx.has("turbo") else 1.0)
	body.quadratic_drag = float(_base.quadratic_drag) * (Data.TURBO_DRAG if fx.has("turbo") else 1.0)


static var _meshes := {}

## The whoop: four ducts, a canopy, an LED halo underneath, and one piece of
## personal flair so you can tell who is who.
static func whoop_mesh(col: Color, flair := "") -> ArrayMesh:
	var key = col.to_html() + flair
	if _meshes.has(key):
		return _meshes[key]
	var k = Kit.new()
	var dark = Color(0.12, 0.12, 0.14)
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c = Vector3(sx * 0.16, 0.0, sz * 0.16)
			k.torus("matte", c, flat, 0.11, 0.028, col, 12, 5)
			k.cyl("clear", c + Vector3(0, 0.012, 0), c + Vector3(0, 0.016, 0), 0.1, Color(0.85, 0.9, 1.0, 0.3), 10)
			k.cyl("matte", c + Vector3(0, -0.03, 0), c + Vector3(0, 0.03, 0), 0.025, dark, 6)
	k.box("matte", Vector3.ZERO, Vector3(0.46, 0.025, 0.05), dark, Basis(Vector3.UP, PI * 0.25))
	k.box("matte", Vector3.ZERO, Vector3(0.46, 0.025, 0.05), dark, Basis(Vector3.UP, -PI * 0.25))
	k.sphere("matte", Vector3(0, 0.05, 0.0), 0.11, col, 10, 5, Vector3(0.9, 0.75, 1.3))
	k.box("matte", Vector3(0, 0.035, -0.15), Vector3(0.07, 0.06, 0.05), dark)                 # camera
	k.cyl("matte", Vector3(0, -0.035, -0.06), Vector3(0, -0.035, -0.24), 0.014, dark, 6)      # gun
	k.torus("glow", Vector3(0, -0.04, 0), flat, 0.2, 0.014, col, 16, 4)                       # LED halo
	k.sphere("glow", Vector3(0, 0.05, 0.16), 0.035, col, 6, 3)                                # tail light
	k.sphere("glow", Vector3(0, 0.04, -0.18), 0.018, Color(1, 1, 1), 6, 3)
	match flair:
		"wobbles":      # an L-plate
			k.box("matte", Vector3(0, 0.16, 0.05), Vector3(0.12, 0.12, 0.01), Color(1, 1, 1))
			k.box("matte", Vector3(-0.015, 0.16, 0.057), Vector3(0.02, 0.08, 0.005), Color(0.9, 0.1, 0.1))
			k.box("matte", Vector3(0.01, 0.13, 0.057), Vector3(0.05, 0.02, 0.005), Color(0.9, 0.1, 0.1))
		"slowroll":     # reading glasses
			for sx in [-1.0, 1.0]:
				k.torus("matte", Vector3(sx * 0.04, 0.07, -0.15), Basis.IDENTITY, 0.03, 0.006, Color(0.75, 0.6, 0.2), 10, 4)
		"tater", "tot": # a lumpy spud riding on top
			k.sphere("matte", Vector3(0, 0.15, 0.0), 0.06, Color(0.72, 0.55, 0.3), 8, 4, Vector3(1.2, 0.8, 0.9))
		"whistle":      # a whistle on a cord
			k.cyl("matte", Vector3(-0.03, 0.14, 0), Vector3(0.03, 0.14, 0), 0.025, Color(0.95, 0.95, 0.95), 8)
			k.box("matte", Vector3(0.05, 0.145, 0), Vector3(0.05, 0.02, 0.025), Color(0.95, 0.95, 0.95))
		"noodle":       # a slice of pool noodle
			k.cyl("matte", Vector3(-0.2, 0.13, 0), Vector3(0.2, 0.13, 0), 0.035, Color(0.3, 1.0, 0.5), 8)
		"skeeter":      # a long whippy antenna
			k.cyl("matte", Vector3(0, 0.08, 0.1), Vector3(0, 0.32, 0.18), 0.006, dark, 4)
			k.sphere("glow", Vector3(0, 0.32, 0.18), 0.02, col, 6, 3)
		"pixel":        # a bow
			for sx in [-1.0, 1.0]:
				k.sphere("matte", Vector3(sx * 0.05, 0.15, 0.02), 0.04, Color(1.0, 0.9, 0.2), 6, 3, Vector3(1.2, 0.8, 0.5))
		"fridge":       # the lunchbox
			k.box("matte", Vector3(0, 0.16, 0.0), Vector3(0.2, 0.12, 0.14), Color(0.75, 0.8, 0.85))
			k.box("matte", Vector3(0, 0.225, 0.0), Vector3(0.08, 0.015, 0.02), Color(0.3, 0.3, 0.35))
		"knitpick":     # a ball of yarn and two needles
			k.sphere("matte", Vector3(0, 0.15, 0.02), 0.055, Color(0.85, 0.2, 0.3), 8, 4)
			k.cyl("matte", Vector3(-0.08, 0.12, 0.08), Vector3(0.05, 0.22, -0.04), 0.005, Color(0.9, 0.9, 0.9), 4)
			k.cyl("matte", Vector3(0.08, 0.12, 0.08), Vector3(-0.05, 0.22, -0.04), 0.005, Color(0.9, 0.9, 0.9), 4)
		"blackout":     # sunglasses
			k.box("matte", Vector3(0, 0.085, -0.13), Vector3(0.17, 0.035, 0.02), Color(0.02, 0.02, 0.03))
		"junior":       # a propeller beanie
			k.cyl("matte", Vector3(0, 0.12, 0), Vector3(0, 0.17, 0), 0.008, dark, 4)
			k.box("glow", Vector3(0, 0.17, 0), Vector3(0.12, 0.008, 0.025), Color(1.0, 0.3, 0.3))
	var m = k.build()
	_meshes[key] = m
	return m


static func clear_cache() -> void:
	_meshes.clear()
	_blot = null
	_yaw_table = PackedFloat32Array()
	Airframe.clear_cache()


func _on_round(point: Vector3, _from: Vector3, _shape: int) -> void:
	arena.on_player_round(self, point)


# =============================================================================
# Per-tick
# =============================================================================

func tick(delta: float) -> void:
	tick_common(delta)
	# Read the craft.
	var b: Basis = body.global_transform.basis
	global_position = body.global_position
	vel = body.linear_velocity
	yaw = atan2(b.z.x, b.z.z)
	lean = b.y.y
	var knock = (vel - _last_vel).length()
	_last_vel = vel
	if not alive:
		_tick_down(delta)
		return
	flip_cd = maxf(0.0, flip_cd - delta)
	evade_cd = maxf(0.0, evade_cd - delta)
	shaken = maxf(0.0, shaken - delta)
	since_shot += delta
	if since_shot > 0.25:
		bloom = maxf(bloom - body.gun_bloom_recovery_deg * delta, 0.0)
	if knock > 2.2 and not body.freeze:
		_bump(knock)
	if stun > 0.0:
		# Scrambled, as the player is: the gun jams and the gyro twitches.
		body.angular_velocity += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * 14.0 * delta
		burst_left = 0
		tell_t = 0.0
	_turtle(delta)
	if lost_t > 0.0:
		# Lost it: hands off the sticks until the pilot has their wits back.
		lost_t -= delta
		body.aim_held = false
		body.axis_throttle = 0.0
		body.axis_yaw = 0.0
		body.axis_pitch = 0.0
		body.axis_roll = 0.0
		if lost_t <= 0.0:
			_regain()
		_show()
		return
	var want := Vector3.ZERO
	var yaw_to := yaw
	if manual != null:
		want = manual.want
		yaw_to = float(manual.get("yaw", yaw))
		aim_mode = bool(manual.get("aim", false))
		aim_dir = Vector3.ZERO
	else:
		_perceive()
		think_t -= delta
		if think_t <= 0.0:
			think_t = 0.12 + rng.randf() * 0.05
			var t0 = Time.get_ticks_usec()
			_think()
			arena.stat_think_max = maxi(arena.stat_think_max, Time.get_ticks_usec() - t0)
		yaw_to = _aim(delta)
		if popup_t > 0.0:
			popup_t -= delta
			aim_mode = false
			want = Vector3(_pop_dir.x, 3.5 if local().y < arena.geo.fly_top - 0.7 else 0.0, _pop_dir.z)
		else:
			want = _avoid(_steer())
	_pilot(delta, want, yaw_to)
	if manual == null and stun <= 0.0:
		_fire(delta)
	if manual == null:
		if los:
			stat_los += delta
			if _los_at == -1.0:
				_los_at = arena.clock
			if burst_left <= 0:
				stat_exposed += delta
		else:
			_los_at = -1.0
		if body.aim_held:
			stat_aim_held += delta
		if sight_ok and target != null:
			stat_sight += delta
			if burst_left > 0 or gap_t > 0.0:
				stat_busy += delta
			elif cps != "to_cover" and cps != "duck":
				stat_idle += delta
	_show()


func _show() -> void:
	if paint_t > 0.0:
		paint_t -= get_physics_process_delta_time()
		if paint_t <= 0.0 and paint_mesh != null:
			paint_mesh.visible = false
	bubble.visible = shield > 0
	tell_mesh.visible = tell_t > 0.0
	var s = (0.5 if fx.has("mini") else 1.0) * MODEL_SCALE
	if model.scale.x != s:
		model.scale = Vector3.ONE * s
		hit_shape.radius = hit_radius()
	# Just launched: blink.
	if protect > 0.0:
		_blink += get_physics_process_delta_time()
		model.visible = fmod(_blink, 0.2) < 0.12
	elif not model.visible:
		model.visible = true
	var on = 0 if protect > 0.0 else AirsoftBody.LAYER
	if hitbox.collision_layer != on:
		hitbox.collision_layer = on


func local() -> Vector3:
	return global_position - origin


func _perceive() -> void:
	if target == null or not is_instance_valid(target) or not target.alive:
		seen.clear()
		return
	seen.append([arena.clock, target.pos(), target.vel])
	var cut = arena.clock - float(P.react)
	while seen.size() > 2 and seen[1][0] <= cut:
		seen.pop_front()


# =============================================================================
# Deciding
# =============================================================================

func _think() -> void:
	var here = local()
	# The pilot's hands: a slow wobble on the tilt and a bobble on the throttle.
	_noise_to = Vector3(rng.randfn() * deg_to_rad(float(P.wobble)), rng.randfn() * deg_to_rad(float(P.wobble)), rng.randfn() * float(P.bobble))
	_noise = _noise.lerp(_noise_to, 0.5)
	# Stuck? (Wedged against a mat, dithering over a pillar, nose to a wall.)
	if arena.clock - stuck_t > 1.0:
		if here.distance_to(stuck_p2) < 1.2 and not holding and unstick_t <= 0.0 and not aim_mode and burst_left <= 0 and cps != "settle" and cps != "peek":
			_unstick(here)
		stuck_p2 = stuck_p
		stuck_p = here
		stuck_t = arena.clock
		flips = maxf(0.0, flips - 1.0)
	if (flips >= 3.0 or nav.inside_solid(here)) and unstick_t <= 0.0:
		_unstick(here)
	_pick_target()
	_look(here)
	holding = false
	if bool(P.get("camper", false)) and target != null:
		_camp_think(here)
		return
	var fmt: String = arena.format
	if unstick_t > 0.0:
		unstick_t -= 0.14
		mode = "unstick"
	elif evade_t > 0.0:
		evade_t -= 0.14
		mode = "evade"
		if here.distance_to(goal) < 1.5:
			goal = here + Vector3(rng.randf_range(-2, 2), rng.randf_range(-1, 1), rng.randf_range(-2, 2))   # jink in cover
	elif _should_evade():
		_start_evade(here)
	elif fmt == "tag" and arena.shuttle_holder == self:
		mode = "carry"
		mode_t -= 0.14
		if mode_t <= 0.0 or here.distance_to(goal) < 2.0:
			mode_t = 2.5
			goal = _far_from_enemies(here)
	elif fmt == "tag" and arena.shuttle_holder == null:
		mode = "goal"
		goal = arena.shuttle_pos - origin
	elif _wants_pickup(here):
		mode = "pickup"
		goal = pick_spot.pos
	elif fmt == "king":
		mode = "zone"
		var zc: Vector3 = arena.zone_centre
		if here.distance_to(zc) < Data.ZONE_RADIUS - 0.4:
			holding = true
			zone_a += 0.14 * 1.1 * orbit_dir
			goal = zc + Vector3(cos(zone_a) * 2.3, sin(zone_a * 0.7) * 0.6, sin(zone_a) * 2.3)
		else:
			goal = zc + Vector3(cos(zone_a) * 2.3, 0.0, sin(zone_a) * 2.3)
	elif target != null:
		mode = "hunt"
		if pattern == "peek":
			_cps_think(here)
		else:
			cps = "none"
			goal = last_seen
			if not los and here.distance_to(last_seen) < 2.5:
				_search(here)
	else:
		mode = "wander"
		mode_t -= 0.14
		if mode_t <= 0.0 or here.distance_to(goal) < 1.5:
			mode_t = 4.0
			goal = nav.random_free(rng)
	orbit_t -= 0.14
	if orbit_t <= 0.0:
		orbit_t = rng.randf_range(1.8, 4.5)
		if rng.randf() < 0.6:
			orbit_dir = -orbit_dir
		height_off = rng.randf_range(-1.0, 1.5)
		alt_pref = rng.randf_range(1.6, 6.5)
	_plan(here)


## Eyes: a clear line is not enough, the pilot has to be looking that way
## (or be close enough to hear the motors, or have just been hit from there).
func _look(here: Vector3) -> void:
	sight_ok = false
	los = false
	if target == null:
		return
	var tp: Vector3 = target.pos()
	sight_ok = arena.sight(global_position, tp)
	if not sight_ok:
		_unseen_t = 0.0
		return
	var to = tp - global_position
	var d = to.length()
	var fwd = Vector3(-sin(yaw), 0.0, -cos(yaw))
	var seen_now = d < 3.5 or (target == last_hit_by and arena.clock - last_hit_t < 2.0)
	if not seen_now and d > 0.01:
		seen_now = fwd.dot(Vector3(to.x, 0.0, to.z).normalized()) > cos(deg_to_rad(float(P.fov)))
	# Nobody stares dead ahead for long: a target in plain view gets noticed on the next glance round.
	if seen_now:
		_unseen_t = 0.0
	else:
		_unseen_t += 0.14
		if _unseen_t > float(P.get("notice", 1.0)):
			seen_now = true
	if seen_now:
		los = true
		last_seen = tp - origin
		last_seen_vel = target.vel
		last_seen_t = arena.clock


## The test "camper": takes a spot with a long view, hovers there in aim
## mode and shoots whatever shows; steps behind the corner when hit, then
## comes back out and waits. Never goes looking.
func _camp_think(here: Vector3) -> void:
	mode = "hunt"
	pattern = "peek"
	holding = true
	if not camp_set:
		camp_set = true
		var best = -1
		cov_pos = here
		peek_pos = here
		for c in nav.cover:
			if (c as Vector3).distance_to(here) > 11.0 or c.y < 1.5:
				continue
			for off in [Vector3(1.2, 0, 0), Vector3(-1.2, 0, 0), Vector3(0, 0, 1.2), Vector3(0, 0, -1.2), Vector3(0, 1.3, 0)]:
				var q: Vector3 = c + off
				if q.y > arena.geo.fly_top or nav.inside_solid(q) or not arena.sight(c + origin, q + origin):
					continue
				var n = 0
				for k in 14:
					var r = nav.random_free(rng)
					if r.distance_to(q) > 14.0 and arena.sight(q + origin, r + origin):
						n += 1
				if n > best:
					best = n
					cov_pos = c
					peek_pos = q
	if arena.clock - last_hit_t < 2.5:
		cps = "duck"
		goal = cov_pos
	else:
		cps = "peek"
		goal = peek_pos
	_plan(here)


## Lost them: look round near where they were last seen.
func _search(here: Vector3) -> void:
	for k in 6:
		var c = nav.random_free(rng)
		if c.distance_to(here) < 9.0 and c.distance_to(here) > 3.0:
			last_seen = c
			return


## True if the target's gun is on this whoop right now.
func _tracked() -> bool:
	if target == null or not sight_ok:
		return false
	var av: Vector3 = target.aim_vector()
	if av == Vector3.ZERO:
		return false
	return av.dot((global_position - target.pos()).normalized()) > 0.992      # about 7 degrees


## Cover, peek, shoot: hide where the target cannot see, slide out in aim
## mode just far enough for a line of fire, put a burst in, slide back, and
## move to another edge after a peek or two.
func _cps_think(here: Vector3) -> void:
	cov_eval_t -= 0.14
	if cps == "none" or (cps == "to_cover" and cov_eval_t <= 0.0):
		cov_eval_t = 0.8
		# Keep heading for the place already chosen while it is still out of their sight.
		var keep = cps == "to_cover" and not arena.sight(cov_pos + origin, last_seen + origin)
		if not keep:
			if not _pick_cover(here):
				# Nowhere to hide from here: close in and look again (and after a
				# while of that, fight in the open).
				cps = "none"
				goal = last_seen
				_cov_fail += 1
				if _cov_fail > 5 and los:
					_cov_fail = 0
					pattern = "under" if rng.randf() < 0.5 else "joust"
				return
			_cov_fail = 0
			if cps == "none":
				cps = "to_cover"
				peeks_left = int(P.peeks)
	match cps:
		"to_cover":
			goal = cov_pos
			if here.distance_to(cov_pos) < 1.0 and vel.length() < 2.5:
				cps = "settle"
				cps_t = float(P.hide) * rng.randf_range(0.6, 1.3)
		"settle":
			holding = true
			goal = cov_pos
			cps_t -= 0.14
			if _tracked():
				_tracked_t += 0.14
			else:
				_tracked_t = maxf(0.0, _tracked_t - 0.07)
			if (sight_ok and here.distance_to(cov_pos) < 1.2 and cov_eval_t <= 0.0) or _tracked_t > 1.2:
				# The target has come round, or is sitting on this edge waiting: go somewhere else.
				_tracked_t = 0.0
				cov_used.append(cov_pos)
				if cov_used.size() > 3:
					cov_used.pop_front()
				cps = "none"
			elif cps_t <= 0.0 and not legacy and _exit_watched(peek_pos):
				# They are aiming at the way out: come out another side, or wait, or go elsewhere.
				var other = _peek_from(cov_pos, last_seen, true)
				if other != Vector3.INF:
					peek_pos = other
					cps_t = 0.15
				else:
					_wait_n += 1
					cps_t = 0.6
					if _wait_n >= 3:
						_wait_n = 0
						cov_used.append(cov_pos)
						if cov_used.size() > 3:
							cov_used.pop_front()
						cps = "none"
			elif cps_t <= 0.0 and not (_tracked() and rng.randf() < float(P.duck)):
				_wait_n = 0
				cps = "peek"
				stat_peeks += 1
				cps_t = float(P.expose)
				peek_fired = false
				peek_hp = hp
				_refresh_peek()
		"peek":
			holding = true
			goal = peek_pos
			if los:
				cps_t -= 0.14
			else:
				cps_t -= 0.05
			var hurt = peek_hp - hp >= float(P.nerve)
			var done = peek_fired and burst_left <= 0
			var seen_coming = _tracked() and (unfair or (burst_left <= 0 and rng.randf() < float(P.duck) * 0.5))
			if done or hurt or cps_t <= 0.0 or seen_coming:
				if peek_fired:
					stat_peeks_fired += 1
				if not done and (hurt or seen_coming):
					stat_peeks_cut += 1
				cps = "duck"
				evade_cd = 1.0
		"duck":
			goal = cov_pos
			if here.distance_to(cov_pos) < 1.0 or not sight_ok:
				peeks_left -= 1
				if peeks_left <= 0 or hp < max_hp * 0.35:
					cov_used.append(cov_pos)
					if cov_used.size() > 3:
						cov_used.pop_front()
					cps = "none"
					cov_eval_t = 0.0
					if legacy and arena.clock - last_seen_t > 6.0:
						goal = last_seen          # nothing seen for a while: go and look
						_end_peek_pattern()
				else:
					cps = "settle"
					cps_t = float(P.hide) * rng.randf_range(0.5, 1.2)


func _end_peek_pattern() -> void:
	pattern = "under"
	cps = "none"


## Scores hiding places near this whoop: out of the target's sight, with a
## short slide to a line of fire, not too far to fly, at a sensible range,
## not the edge just used, and (for those who know the trick) below the target.
func _pick_cover(here: Vector3) -> bool:
	var tl = last_seen
	var best_s = -INF
	var found = false
	var n = nav.cover.size()
	if n == 0:
		return false
	for k in 10:
		var c: Vector3 = nav.cover[rng.randi() % n]
		var d_me = c.distance_to(here)
		if d_me > 16.0:
			continue
		var d_t = c.distance_to(tl)
		if d_t < 3.5 or d_t > (20.0 if legacy else 36.0):
			continue
		if arena.sight(c + origin, tl + origin):
			continue                       # they could see me there
		var pk = _peek_from(c, tl)
		if pk == Vector3.INF:
			continue
		var want_r = float(P.range)
		if not legacy and arena.clock - last_seen_t > 7.0:
			want_r = 5.0                   # they are hiding: work round toward them, cover to cover
		var s = -d_me * 0.5 - absf(d_t - want_r) * 0.35
		if not legacy:
			if arena.sight((here + c) * 0.5 + origin, tl + origin):
				s -= 3.0                   # the way there crosses their view
		for u in cov_used:
			if (u as Vector3).distance_to(c) < 3.0:
				s -= 6.0
		s += clampf((tl.y - pk.y) * 0.6, -1.0, 2.0) * float(P.vert)
		# Do not line up beside a team-mate: come at the target from another side.
		for f in arena.fighters:
			if f != self and f.alive and not enemy_of(f):
				var a1 = (c - tl).normalized()
				var a2 = ((f.pos() - origin) - tl).normalized()
				s -= maxf(a1.dot(a2), 0.0) * 4.0
		if s > best_s:
			best_s = s
			cov_pos = c
			peek_pos = pk
			found = true
	return found


## A spot a short slide from a hiding place that has a line to the target.
func _exit_watched(q: Vector3) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var av: Vector3 = target.aim_vector()
	if av == Vector3.ZERO:
		return false
	var to = (q + origin) - target.pos()
	return to.length() > 0.5 and av.dot(to.normalized()) > 0.978 and arena.sight(target.pos(), q + origin)     # about 12 degrees


func _peek_from(c: Vector3, tl: Vector3, shun := false) -> Vector3:
	var to = tl - c
	var side = Vector3(to.x, 0.0, to.z).normalized().cross(Vector3.UP)
	for off in [side * 1.1, -side * 1.1, Vector3(0, 1.2, 0), side * 1.9, -side * 1.9, Vector3(0, -1.0, 0), Vector3(0, 2.0, 0)]:
		var q: Vector3 = c + off
		if q.y < 0.9 or q.y > arena.geo.fly_top + 0.1 or nav.inside_solid(q):
			continue
		if not arena.sight(c + origin, q + origin):
			continue                       # something between the hiding place and the peek
		if shun and _exit_watched(q):
			continue
		if arena.sight(q + origin, tl + origin):
			return q
	return Vector3.INF


func _refresh_peek() -> void:
	var pk = _peek_from(cov_pos, last_seen)
	if pk != Vector3.INF:
		peek_pos = pk


func _unstick(here: Vector3) -> void:
	stat_unstuck += 1
	if arena.clock - _unstuck_at < 7.0 and here.distance_to(_unstuck_p) < 1.5:
		# Still there: a marshal carries it back to a pad (as at any whoop meet).
		stat_resets += 1
		_unstuck_at = -99.0
		arena.marshal(self)
		return
	if arena.clock - _unstuck_at < 12.0 or here.y < 0.6 or lean < 0.9:
		# Boxed in or leaning on something: back off it and climb, as a person would.
		popup_t = 1.1
		_pop_dir = Vector3.ZERO
		for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
			if not arena.ray(global_position, global_position + d * 0.8).is_empty():
				_pop_dir -= d * 1.5
	_unstuck_at = arena.clock
	_unstuck_p = here
	unstick_t = 2.2
	flips = 0.0
	stuck_p2 = Vector3(999, 999, 999)
	stuck_p = Vector3(999, 999, 999)
	for k in 8:
		goal = nav.random_free(rng)
		if goal.distance_to(here) > 6.0:
			break
	path_goal = Vector3(999, 999, 999)


func _pick_target() -> void:
	var best = null
	var best_s = INF
	var forced = null
	if arena.format == "tag" and arena.shuttle_holder != null and arena.shuttle_holder != self and enemy_of(arena.shuttle_holder):
		forced = arena.shuttle_holder
	for f in arena.fighters:
		if f == self or not f.alive or not enemy_of(f):
			continue
		if forced != null and f != forced:
			continue
		var s = global_position.distance_to(f.pos())
		if f == target:
			s -= 4.0              # stick with the one I am on
		if unfair and f.is_seat:
			s -= 8.0              # everyone on the one that matters
		if f == last_hit_by and arena.clock - last_hit_t < 3.0:
			s -= 5.0              # ...unless someone else is shooting me
		if arena.format == "king":
			s = (f.pos() - origin).distance_to(arena.zone_centre) * 1.5 + s * 0.3
		if s < best_s:
			best_s = s
			best = f
	if best != target:
		target = best
		seen.clear()
		cps = "none"
		if best != null:
			# (They know roughly where the other pilot launched from.)
			last_seen = best.pos() - origin
			last_seen_t = arena.clock


func _should_evade() -> bool:
	if evade_cd > 0.0 or last_hit_by == null or arena.clock - last_hit_t > 1.0:
		return false
	if arena.format == "king" and holding:
		return false
	var hurt = recent_damage >= 25.0 or hp < max_hp * 0.35
	return hurt and rng.randf() < float(P.cover) * 0.3


func _start_evade(here: Vector3) -> void:
	mode = "evade"
	evade_t = rng.randf_range(2.0, 3.5)
	evade_cd = evade_t + rng.randf_range(3.0, 6.0)
	recent_damage = 0.0
	# A repair kit beats hiding.
	var kit_spot = arena.pickups.nearest(here, "repair") if arena.pickups != null else null
	if kit_spot != null and hp < max_hp * 0.6:
		goal = kit_spot.pos
		return
	var threat: Vector3 = (last_hit_by.pos() - origin) if is_instance_valid(last_hit_by) else here
	var best = here
	var best_d = INF
	for k in 12:
		var c = nav.random_free(rng)
		if nav.clear(c, threat):
			continue
		var d = c.distance_to(here)
		if d < best_d and d > 2.0:
			best_d = d
			best = c
	if best_d == INF:
		best = _far_from_enemies(here)
	if not legacy and best.distance_to(here) > 7.0 and arena.format != "tag":
		# Nowhere near enough to hide: turning tail across the hall loses; fight on.
		evade_t = 0.0
		evade_cd = 2.0
		mode = "hunt"
		return
	goal = best


func _far_from_enemies(here: Vector3) -> Vector3:
	var best = here
	var best_s = -INF
	for k in 10:
		var c = nav.random_free(rng)
		var s = 0.0
		var hidden = 0.0
		for f in arena.fighters:
			if f == self or not f.alive or not enemy_of(f):
				continue
			var fl: Vector3 = f.pos() - origin
			s += minf(fl.distance_to(c), 25.0)
			if not nav.clear(c, fl):
				hidden += 6.0
		s += hidden - c.distance_to(here) * 0.3
		if s > best_s:
			best_s = s
			best = c
	return best


func _wants_pickup(here: Vector3) -> bool:
	if arena.pickups == null:
		return false
	if (cps == "settle" or cps == "peek") and hp > max_hp * 0.4:
		return false                   # busy
	if mode == "pickup" and pick_spot != null and pick_spot.live and mode_t > 0.0:
		mode_t -= 0.14
		return true
	if pick_spot != null:
		pick_spot = null
		pick_t = rng.randf_range(5.0, 9.0)      # got it (or lost it): back to the fight for a while
	pick_t -= 0.14
	if pick_t > 0.0:
		return false
	pick_t = rng.randf_range(2.0, 4.0)
	var want_repair = hp < max_hp * 0.5
	var best = null
	var best_d = 9.0
	for s in arena.pickups.spots:
		if not s.live:
			continue
		var d = here.distance_to(s.pos)
		if absf(here.y - s.pos.y) > 1.5 and Vector2(here.x - s.pos.x, here.z - s.pos.z).length() < 3.0:
			continue                       # right above or below it: something is in the way
		var deny = unfair and s.kind == "repair" and target != null and is_instance_valid(target) and target.hp < target.max_hp * 0.6
		if unfair and (s.kind == "shield" or s.kind == "repair"):
			d *= 0.5
		if s.kind == "repair" and not deny:
			if hp >= max_hp - 5.0:
				continue
			if want_repair:
				d *= 0.3
		elif s.kind == "shield" and shield > 0:
			continue
		if d < best_d:
			best_d = d
			best = s
	if best == null:
		return false
	var keen = float(P.pickup) + (0.4 if want_repair and best.kind == "repair" else 0.0)
	if rng.randf() > keen:
		return false
	pick_spot = best
	mode_t = 5.0
	return true


## The next point to fly to: straight at the goal if the way is clear, else
## along the grid path, skipping ahead to the furthest corner in view.
func _plan(here: Vector3) -> void:
	if mode == "hunt" and los and pattern != "peek":
		has_wp = false          # attacking in the open: _steer flies the pattern
		return
	path_t -= 0.14
	if nav.clear(here, goal):
		wp = goal
		has_wp = true
		return
	if path_t <= 0.0 or path_goal.distance_to(goal) > 2.0 or path.is_empty():
		path = nav.path(here, goal)
		path_i = 0
		path_t = 0.6
		path_goal = goal
	if path.is_empty():
		wp = goal
		has_wp = true
		return
	while path_i < path.size() - 1 and here.distance_to(path[path_i]) < 1.3:
		path_i += 1
	# Skip ahead to the furthest corner in plain view.
	var j = mini(path_i + 3, path.size() - 1)
	while j > path_i and not nav.clear(here, path[j]):
		j -= 1
	path_i = j
	wp = path[j]
	has_wp = true



# =============================================================================
# Flying: where the brain wants to go
# =============================================================================

func _pick_pattern() -> void:
	var w: Array = P.attack           # weights: peek from cover, charge, orbit from below
	var r = rng.randf() * (float(w[0]) + float(w[1]) + float(w[2]))
	var was = pattern
	pattern = "peek" if r < float(w[0]) else ("joust" if r < float(w[0]) + float(w[1]) else "under")
	if pattern != "peek" and target != null and is_instance_valid(target) and float(w[0]) > 0.0:
		# Out in the open only when it pays: the target hurt, or looking the other way.
		var av: Vector3 = target.aim_vector()
		var busy = av != Vector3.ZERO and av.dot((global_position - target.pos()).normalized()) < 0.5
		if legacy:
			if not (busy or target.hp < target.max_hp * 0.5 or hp > target.hp + 30.0):
				pattern = "peek"
		elif not (target.hp < target.max_hp * 0.35 or (busy and global_position.distance_to(target.pos()) < 9.0)):
			pattern = "peek"
	if pattern != was and pattern != "peek":
		cps = "none"
	joust_out = 0.0


## The velocity the pilot would like to have (world).
func _steer() -> Vector3:
	var p = global_position
	var speed = float(P.speed) * (1.2 if fx.has("turbo") else 1.0)
	if arena.shuttle_holder == self and not is_seat:
		speed *= Data.CARRY_SLOW
	aim_mode = false
	if anchor != null:
		aim_mode = absf((anchor as Vector3).y + origin.y - p.y) < 0.35
		return (((anchor as Vector3) + origin - p) * 1.8).limit_length(3.0)
	# Caught in plain view on the way to cover with a way still to go: running only
	# gets a whoop shot in the back, so stop, shoot back and edge toward the cover.
	var caught = not legacy and cps == "to_cover" and los and target != null and p.y - origin.y > 0.8 \
			and Vector2(goal.x + origin.x - p.x, goal.z + origin.z - p.z).length() > 3.0
	if mode == "hunt" and pattern == "peek" and cps != "none" and not caught:
		var gl = goal + origin
		var dist = p.distance_to(gl)
		if (cps == "settle" or cps == "peek") and dist < 2.6 and p.y - origin.y > 0.8:
			if absf(gl.y - p.y) > 0.35:
				# Aim mode holds height: a peek over the top is flown first, then aimed.
				return ((gl - p) * 1.8).limit_length(3.0)
			# Hovering behind (or just out from) cover in aim mode, gun already on the edge.
			aim_mode = true
			return ((gl - p) * 2.2).limit_length(2.6)
		if cps == "duck" and dist < 2.5:
			return ((gl - p) * 3.0).limit_length(speed)
		if has_wp and wp == goal and dist < 7.0:
			# The last stretch into cover: brake in time to stop there, not fly through.
			return ((gl - p) * 1.3).limit_length(speed)
		return _to_waypoint(p, speed)
	if (mode == "hunt" or mode == "zone") and los and target != null:
		var tp: Vector3 = target.pos()
		var to = tp - p
		var flat = Vector3(to.x, 0.0, to.z)
		var d = flat.length()
		if d < 0.01:
			flat = Vector3(1, 0, 0)
		var radial = flat.normalized()
		var tangent = radial.cross(Vector3.UP) * orbit_dir
		var rng_pref = float(P.range)
		var shooting = burst_left > 0 or tell_t > 0.0
		if mode == "zone":
			# In the hoop: hover-strafe in aim mode whenever there is someone to shoot.
			if holding and (shooting or gap_t < 0.8):
				aim_mode = true
				return tangent * 1.2
			return _to_waypoint(p, speed)
		match pattern:
			"joust":
				# A pass: charge nose-down (the gun's uptilt then looks level), break away, come round.
				if joust_out > 0.0:
					joust_out -= TICK
					return joust_dir * speed
				if d < 3.2:
					joust_out = rng.randf_range(0.9, 1.6)
					joust_dir = (radial.rotated(Vector3.UP, orbit_dir * rng.randf_range(0.5, 1.1)) + Vector3(0, rng.randf_range(-0.1, 0.25), 0)).normalized()
					return joust_dir * speed
				var v = radial * speed
				v.y = clampf((tp.y - 0.2 - p.y) * 1.5, -3.0, 3.0)
				return v
			"under" when not legacy and d > 4.0 and p.y - origin.y > 0.8:
				# In the open: stop, strafe in aim mode and shoot (the gimbal does the pointing).
				aim_mode = true
				_jink_t -= TICK
				if _jink_t <= 0.0:
					_jink_t = (d / ball_speed() + 0.25) if unfair else rng.randf_range(0.6, 1.4)
					orbit_dir = -orbit_dir
				return tangent * (2.6 if unfair else 2.0)
			"under":
				# Orbit below the target so the tilted-up gun bears while moving.
				var v = tangent * speed * 0.7 + radial * clampf((d - rng_pref) * 1.3, -speed * 0.7, speed)
				var below = d * tan(body.cam_init_pitch) * float(P.vert)
				v.y = clampf((maxf(tp.y - below, origin.y + 0.9) - p.y) * 1.8, -3.0, 3.0)
				return v
			_:
				# Caught in the open with a peek planned: stop, aim, shoot (then _cps_think moves on).
				if d < (22.0 if legacy else 70.0) and p.y - origin.y > 0.8:
					# No cover in reach: strafe in aim mode while shooting, changing direction
					# (the sharpest pilots time it against the flight of the rounds coming back).
					aim_mode = true
					_jink_t -= TICK
					if _jink_t <= 0.0:
						# (How well a pilot times this comes with the difficulty setting.)
						var timed = unfair or rng.randf() < float(P.get("predict", 0.0)) * 0.8
						_jink_t = (d / ball_speed() + 0.25) if timed else rng.randf_range(0.7, 1.6)
						if timed or rng.randf() < 0.6:
							orbit_dir = -orbit_dir
					var drift = Vector3.ZERO
					if caught:
						drift = goal + origin - p
						drift.y = 0.0
						drift = drift.limit_length(1.0) * 1.3
					return tangent * (2.6 if unfair else lerpf(1.8, 2.6, float(P.get("predict", 0.0)))) + drift
				return _to_waypoint(p, speed)
	return _to_waypoint(p, speed)


func _to_waypoint(p: Vector3, speed: float) -> Vector3:
	if not has_wp:
		return Vector3.ZERO
	var to_wp = (wp + origin) - p
	var dist = to_wp.length()
	if dist < 0.05:
		return Vector3.ZERO
	var k = 1.0
	if wp == goal and mode != "hunt" and mode != "carry":
		k = clampf(dist / 3.0, 0.25, 1.0)          # arriving: ease off
	elif dist < 3.0 and vel.length() > 2.0 and vel.normalized().dot(to_wp / dist) < 0.5:
		k = float(P.carry)                          # a corner: beginners brake for it, experts carry speed
	var v = to_wp / dist * speed * k
	# Height is flown on its own (a pilot holds a height, not a slope).
	v.y = clampf(to_wp.y * 1.2, -1.5, 2.5)
	return v


## Look ahead as far as it takes this pilot to stop, and steer / brake early.
func _avoid(want: Vector3) -> Vector3:
	var p = global_position
	var here = p - origin
	var v = vel.length()
	var margin = float(P.margin)
	if v > 0.8:
		var dir = vel / v
		var reach = 0.3 + margin + v * (float(P.lag) + 0.25) + v * v / 14.0
		var hit: Dictionary = arena.ray(p, p + dir * reach)
		if not hit.is_empty():
			var n: Vector3 = hit.normal
			var close = 1.0 - p.distance_to(hit.position) / reach
			var top = float(P.speed)
			if absf(n.y) > 0.7:
				# The floor, the ceiling, the top of something: just stop heading into it.
				if want.dot(n) < 0.0:
					want = want.slide(n)
				want += n * close * 1.5
			else:
				# A wall ahead: turn along it, harder the nearer it is, and ease off.
				if want.dot(n) < 0.0:
					want = want.slide(n) * (1.0 - 0.5 * close * close)
				want += n * top * close * close
			if (mode == "hunt" or mode == "zone") and los and flip_cd <= 0.0:
				orbit_dir = -orbit_dir
				flip_cd = 0.9
				flips += 1.0
				if pattern == "joust":
					joust_out = 0.0
	var ws = want.length()
	if ws > 0.5:
		var wd = want / ws
		var hit2: Dictionary = arena.ray(p, p + wd * (0.8 + margin))
		if not hit2.is_empty():
			var n2: Vector3 = hit2.normal
			if want.dot(n2) < 0.0:
				want = want.slide(n2)
			want += n2 * 1.0
	# Keep off the floor, the rafters and the walls.
	var lo = 0.9 + margin * 0.3
	if here.y < lo:
		want.y += (lo - here.y) * 4.0
	elif here.y > arena.geo.fly_top:
		want.y -= (here.y - arena.geo.fly_top) * 4.0
	var hx = arena.half.x - 0.5 - margin * 0.3
	var hz = arena.half.z - 0.5 - margin * 0.3
	if absf(here.x) > hx:
		want.x -= signf(here.x) * (absf(here.x) - hx) * 4.0
	if absf(here.z) > hz:
		want.z -= signf(here.z) * (absf(here.z) - hz) * 4.0
	# Do not fly inside each other.
	for f in arena.fighters:
		if f == self or not f.alive:
			continue
		var away: Vector3 = p - f.pos()
		var d = away.length()
		if d < 1.4 and d > 0.001:
			want += away / d * (1.4 - d) * 4.0
	return want


# =============================================================================
# Flying: the pilot's hands on the sticks
# =============================================================================

## Where the crosshair should go: returns the yaw the pilot turns to.
func _aim(delta: float) -> float:
	tell_t = maxf(0.0, tell_t - delta)
	aim_dir = Vector3.ZERO
	if target != null and not seen.is_empty() and los and mode != "evade" and mode != "unstick":
		var s = seen[0]
		var tp: Vector3 = s[1]
		var tv: Vector3 = s[2]
		var muzzle = global_position
		aim_dist = muzzle.distance_to(tp)
		var closing = maxf(vel.dot((tp - muzzle).normalized()), 0.0)      # a round carries the shooter's forward speed
		var flight = aim_dist / (ball_speed() + closing)
		var at: Vector3 = tp + tv * (flight + float(P.react)) * float(P.lead)
		var drop = float(arena.rules.pellet_gravity)
		if drop > 0.0:
			at.y += 0.5 * drop * flight * flight      # a ball that drops is aimed that much above the mark
		# The aim wanders round the true point (it does not jump shot to shot).
		var sigma = deg_to_rad(float(P.err))
		if arena.dark > 0.5 and not bool(P.get("night", false)):
			sigma *= 1.5          # shooting at LEDs in the dark
		aim_err += -aim_err * 2.5 * delta + Vector2(rng.randfn(), rng.randfn()) * sigma * sqrt(5.0 * delta)
		var dir = (at - muzzle).normalized()
		var side = dir.cross(Vector3.UP)
		if side.length() > 0.01:
			side = side.normalized()
			var up = side.cross(dir).normalized()
			dir = (dir + side * tan(aim_err.x) + up * tan(aim_err.y)).normalized()
		aim_dir = dir
		if not (pattern == "joust" and joust_out > 0.0):
			return atan2(-dir.x, -dir.z)
	if target != null and mode == "hunt" and (cps == "settle" or cps == "peek"):
		# In cover: already pointing at where the target was last seen.
		# (The better the pilot, the more they point at where the target is going to come out.)
		var ahead = last_seen_vel * clampf(arena.clock - last_seen_t, 0.0, 1.0) * float(P.get("predict", 0.0))
		var to_last = (last_seen + ahead + origin) - global_position
		if to_last.length() > 0.5:
			aim_dir = to_last.normalized()
			aim_dist = to_last.length()
			return atan2(-aim_dir.x, -aim_dir.z)
	# Nothing to shoot: fly nose first, as anyone on an FPV camera does.
	if Vector2(vel.x, vel.z).length() > 1.0:
		return atan2(-vel.x, -vel.z)
	return yaw


## The four axes (and the aim button) from what the pilot wants, through the
## pilot's reaction time and hands, onto the airframe's sticks.
func _pilot(delta: float, want: Vector3, yaw_to: float) -> void:
	var twr: float = body.thrust_to_weight
	var full = deg_to_rad(body.aim_max_tilt_deg if aim_mode else body.angle_max_tilt_deg)
	# --- What the pilot asks for: a lean for the speed change wanted...
	var e = want - vel
	var hs = Vector2(vel.x, vel.z).length()
	var kp = _kp
	var ff = (body.linear_drag + body.quadratic_drag * hs) * 0.8      # holding a speed needs a steady lean
	var ax = e.x * kp + vel.x * ff
	var az = e.z * kp + vel.z * ff
	var sy = sin(yaw)
	var cy = cos(yaw)
	var c_pitch = -atan2(-ax * sy - az * cy, G)
	var c_roll = -atan2(ax * cy - az * sy, G)
	var firing = burst_left > 0 and tell_t <= 0.0
	if firing and not aim_mode and aim_dir != Vector3.ZERO and global_position.y - origin.y > 1.2:
		# Shooting on the move: the nose goes where the gun must point, and the flying follows.
		c_pitch = lerpf(c_pitch, asin(clampf(aim_dir.y, -1.0, 1.0)) - body.cam_init_pitch, 0.7)
	var wob = 2.5 if shaken > 0.0 else 1.0
	c_pitch += _noise.x * wob
	c_roll += _noise.y * wob
	var most = full * (1.0 if aim_mode else float(P.stick))            # how far this pilot pushes the stick
	if not aim_mode:
		# Past about 48 degrees a whoop sinks even at full throttle: a pilot eases
		# the lean to keep (or win back) height.
		var upright = clampf((1.12 + clampf(e.y * 0.12, -0.08, 0.3)) / twr, 0.3, 0.98)
		most = minf(most, acos(upright))
	var tl = sqrt(c_pitch * c_pitch + c_roll * c_roll)
	if tl > most:
		c_pitch *= most / tl
		c_roll *= most / tl
	# ...a throttle for the climb wanted (how well a bank is made up for is skill)...
	var c_thr = clampf((G + maxf(e.y, -1.6) * _kz) / (twr * G) / lerpf(1.0, clampf(lean, 0.5, 1.0), float(P.comp)) + _noise.z * wob, 0.0, 1.0)
	# ...a yaw rate, and in aim mode the gimbal.
	var ymax = deg_to_rad(body.aim_yaw_rate_deg if aim_mode else float(P.turn))
	# (A pilot knows what their own hands have already asked for: the correction is
	# worked out from where the nose will be once that has happened.)
	var c_yaw = clampf(angle_difference(yaw + stick[3] * _tau, yaw_to) * _kyaw, -ymax, ymax)
	var c_gim = 0.0
	if aim_mode and aim_dir != Vector3.ZERO:
		var now_el = asin(clampf((body.gun_basis() * Vector3(0, 0, -1)).y, -1.0, 1.0))
		c_gim = clampf((asin(clampf(aim_dir.y, -1.0, 1.0)) - now_el - stick[4] * 2.5 * _tau) * _kyaw / 2.5, -1.0, 1.0) * float(P.gimbal)
	# --- Through the pilot's reaction time and hands.
	var slot: Array = _lag[_lag_i]
	var d0: float = slot[0]
	var d1: float = slot[1]
	var d2: float = slot[2]
	var d3: float = slot[3]
	var d4: float = slot[4]
	var d_aim: bool = slot[5]
	slot[0] = c_pitch / full
	slot[1] = c_roll / full
	slot[2] = c_thr
	slot[3] = c_yaw
	slot[4] = c_gim
	slot[5] = aim_mode
	_lag_i = (_lag_i + 1) % _lag.size()
	var k = 1.0 - exp(-delta / float(P.smooth))
	stick[0] += (d0 - stick[0]) * k
	stick[1] += (d1 - stick[1]) * k
	stick[2] += (d2 - stick[2]) * k
	stick[3] += (d3 - stick[3]) * k
	stick[4] += (d4 - stick[4]) * k
	# --- Onto the pad. (The mapping is the game's: see drone.gd / flight_model.gd.)
	body.aim_held = d_aim
	if d_aim:
		# Aim mode: left stick strafes, right stick X turns, right stick Y tilts the gun.
		body.axis_throttle = Flight.stick_for(body, stick[0])
		body.axis_yaw = Flight.stick_for(body, -stick[1])
		body.axis_roll = Flight.stick_for(body, -stick[3] / deg_to_rad(body.aim_yaw_rate_deg))
		body.axis_pitch = Flight.stick_for(body, stick[4])
	else:
		body.axis_pitch = Flight.stick_for(body, stick[0])
		body.axis_roll = Flight.stick_for(body, -stick[1])
		body.axis_throttle = -Flight.stick_for(body, Flight.throttle_for(body, stick[2]))
		body.axis_yaw = -signf(stick[3]) * Flight.stick_for(body, _yaw_stick(absf(stick[3])))


## The yaw stick (0..1, after the deadzone) that gives a yaw rate (rad/s).
func _yaw_stick(rate: float) -> float:
	if rate <= 0.0:
		return 0.0
	for i in range(1, 33):
		if _yaw_table[i] >= rate:
			var lo = _yaw_table[i - 1]
			return (i - 1 + (rate - lo) / maxf(_yaw_table[i] - lo, 0.00001)) / 32.0
	return 1.0


## How fast a round leaves this gun: the venue's (paintballs), else the airframe's own.
func ball_speed() -> float:
	var s = float(arena.rules.pellet_speed)
	return s if s > 0.0 else float(body.shoot_speed)


## Paint from the last ball that hit: a blot in the shooter's colour on the canopy for a few seconds.
func show_paint(col: Color) -> void:
	if model == null:
		return
	if paint_mesh == null:
		if _blot == null:
			var k = Kit.new()
			# A big splash over the canopy, smaller ones on two ducts and runs down the sides: all on top, so the LED halo underneath still shows.
			k.sphere("glow_dim", Vector3(0.02, 0.125, 0.02), 0.17, Color.WHITE, 10, 4, Vector3(1.25, 0.38, 1.1))
			k.sphere("glow_dim", Vector3(-0.17, 0.05, 0.16), 0.11, Color.WHITE, 8, 3, Vector3(1.0, 0.4, 1.0))
			k.sphere("glow_dim", Vector3(0.18, 0.05, -0.15), 0.1, Color.WHITE, 8, 3, Vector3(1.0, 0.4, 1.0))
			k.sphere("glow_dim", Vector3(0.2, 0.06, 0.12), 0.06, Color.WHITE, 6, 3, Vector3(1.0, 0.5, 1.0))
			k.sphere("glow_dim", Vector3(-0.08, 0.1, -0.2), 0.05, Color.WHITE, 6, 3, Vector3(1.0, 0.5, 1.0))
			k.cyl("glow_dim", Vector3(0.14, 0.12, 0.08), Vector3(0.2, -0.03, 0.11), 0.03, Color.WHITE, 5, true, 0.014)
			k.cyl("glow_dim", Vector3(-0.1, 0.12, -0.1), Vector3(-0.14, 0.0, -0.14), 0.026, Color.WHITE, 5, true, 0.012)
			_blot = k.build()
		paint_mesh = MeshInstance3D.new()
		paint_mesh.mesh = _blot
		paint_mesh.layers = Kit.LAYER
		paint_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.disable_fog = true
		paint_mesh.material_override = m
		model.add_child(paint_mesh)
	(paint_mesh.material_override as StandardMaterial3D).albedo_color = col.lerp(Color.WHITE, 0.22)
	paint_mesh.rotation.y = fmod(paint_mesh.rotation.y + 2.1, TAU)
	paint_mesh.visible = true
	paint_t = 12.0


## Where the gun actually points.
func gun_dir() -> Vector3:
	return body.gun_basis() * Vector3(0, 0, -1)


## A knock (a wall, the floor, another whoop): the hands shake for a moment,
## and a hard one on a nervous pilot ends with the sticks let go.
func _bump(knock: float) -> void:
	stat_bumps += 1
	shaken = minf(0.3 + knock * 0.1, 1.2)
	if knock > 3.5 and lost_t <= 0.0 and rng.randf() < float(P.crash) * clampf(knock / 6.0, 0.5, 1.3):
		stat_tumbles += 1
		lost_t = rng.randf_range(1.2, 2.2)
		burst_left = 0
		tell_t = 0.0
		aim_mode = false
		body.angular_velocity += Vector3(rng.randf_range(-6, 6), rng.randf_range(-3, 3), rng.randf_range(-6, 6))


func _regain() -> void:
	var hover = 1.0 / body.thrust_to_weight
	stick = [0.0, 0.0, hover, 0.0, 0.0]
	for s in _lag:
		s[0] = 0.0
		s[1] = 0.0
		s[2] = hover
		s[3] = 0.0
		s[4] = 0.0
		s[5] = false
	stuck_p = Vector3(999, 999, 999)
	stuck_p2 = Vector3(999, 999, 999)
	stuck_t = arena.clock
	path_goal = Vector3(999, 999, 999)


## Upside down on the floor for a while (the throttle usually flips a whoop
## back, as it does the player's): a club mate sets it the right way up.
func _turtle(delta: float) -> void:
	if lean < 0.3 and vel.length() < 0.5:
		turtle_t += delta
		if turtle_t > 1.0:
			turtle_t = 0.0
			body.place(body.global_position + Vector3(0, 0.25, 0), yaw)
			_regain()
	else:
		turtle_t = 0.0


func _fire(delta: float) -> void:
	if burst_left > 0:
		if tell_t > 0.0:
			return
		shot_t -= delta
		if arena.clock > burst_end or not los or not arena.fighting() or lost_t > 0.0:
			_end_burst()
			return
		if not gun_ready():
			_end_burst()          # overheated: back off and let it cool
			return
		if shot_t <= 0.0 and aim_dir != Vector3.ZERO:
			# Only when the crosshair is about on: the gun shoots where the airframe points it.
			var gd = gun_dir()
			if gd.angle_to(aim_dir) < deg_to_rad(float(P.hold)) + atan2(0.3, maxf(aim_dist, 1.0)):
				shot_t = 1.0 / maxf(body.gun_rate_of_fire, 0.1)
				burst_left -= 1
				_shoot(gd)
				if burst_left <= 0:
					_end_burst()
		return
	gap_t -= delta
	if gap_t > 0.0 or not gun_ready() or aim_dir == Vector3.ZERO or aim_dist > (22.0 if legacy else 70.0) or not arena.fighting():
		return
	if absf(angle_difference(yaw, atan2(-aim_dir.x, -aim_dir.z))) > 0.5:
		return
	if not los:
		return
	if pattern == "joust" and joust_out > 0.0:
		return
	burst_left = int(P.burst) + (3 if fx.has("rapid") else 0)
	tell_t = float(P.tell)
	shot_t = 0.0
	burst_end = arena.clock + tell_t + float(burst_left) / body.gun_rate_of_fire + float(P.dwell)
	if tell_t > 0.0:
		arena.sound("tell", global_position, -12.0, 1.8)


func _end_burst() -> void:
	burst_left = 0
	gap_t = float(P.gap) * rng.randf_range(0.8, 1.25)
	_pick_pattern()


## One round, as features/combat/gun.gd fires the player's: along the gun,
## inside a spread cone that blooms, with the craft's forward speed added
## and the same small recoil.
func _shoot(dir: Vector3) -> void:
	var gb: Basis = body.gun_basis()
	var cone = deg_to_rad(body.gun_spread_deg + bloom)
	var a = rng.randf() * TAU
	var r = cone * sqrt(rng.randf())
	dir = (dir + gb.x * cos(a) * tan(r) + gb.y * sin(a) * tan(r)).normalized()
	bloom = minf(bloom + body.gun_bloom_per_shot_deg, body.gun_bloom_max_deg)
	since_shot = 0.0
	gun_fired()
	peek_fired = true
	var band = _band(aim_dist)
	if not stat_rng.has(band):
		stat_rng[band] = [0, 0]
	stat_rng[band][0] += 1
	stat_by["aim" if body.aim_held else pattern] = int(stat_by.get("aim" if body.aim_held else pattern, 0)) + 1
	if _los_at >= 0.0:
		stat_first[0] += arena.clock - _los_at
		stat_first[1] += 1
		_los_at = -2.0          # counted for this sighting
	var opts = {"speed": ball_speed() + maxf(vel.dot(dir), 0.0)}
	if fx.has("bouncy"):
		opts["bounces"] = 3
	if seekers > 0:
		seekers -= 1
		opts["seek"] = true
	var from = global_position + dir * 0.3
	var dirs = [dir]
	if triple_volley:
		var side = dir.cross(Vector3.UP).normalized()
		dirs = [dir, (dir + side * 0.11).normalized(), (dir - side * 0.11).normalized()]
	for d in dirs:
		arena.pellets.fire(self, from, d, opts)
		shots += 1
	body.apply_central_impulse(-dir * body.gun_recoil_impulse)
	body.angular_velocity += body.global_transform.basis.x * deg_to_rad(body.gun_recoil_kick_deg)
	arena.sound("pew", global_position, -14.0 if not is_seat else -18.0, rng.randf_range(1.5, 1.8) if not is_seat else 1.3)


# =============================================================================
# Knocked out
# =============================================================================

func _on_hurt(_amount: float, _from, _point: Vector3) -> void:
	shaken = maxf(shaken, 0.25)


func _on_knocked_out() -> void:
	# Motors cut (as a failsafe cuts the player's): the body just tumbles down.
	body.cut = true
	body.motor_thrust = 0.0
	body.angular_velocity += Vector3(rng.randf_range(-9, 9), rng.randf_range(-4, 4), rng.randf_range(-9, 9))
	body.linear_velocity += Vector3(0, 1.2, 0)
	_resting = false
	_down_t = 0.0
	burst_left = 0
	tell_t = 0.0
	lost_t = 0.0
	aim_mode = false
	bubble.visible = false
	tell_mesh.visible = false
	hitbox.collision_layer = 0
	model.visible = true
	paint_t = 0.0
	if paint_mesh != null:
		paint_mesh.visible = false


func _tick_down(delta: float) -> void:
	if _resting:
		return
	_down_t += delta
	if (_down_t > 0.4 and vel.length() < 0.4) or _down_t > 2.5:
		_resting = true
		arena.puff(global_position, color)


func _on_relaunch(at: Vector3, p_yaw: float) -> void:
	body.place(at, p_yaw)
	global_position = at
	vel = Vector3.ZERO
	_last_vel = Vector3.ZERO
	yaw = p_yaw
	lean = 1.0
	_regain()
	lost_t = 0.0
	turtle_t = 0.0
	shaken = 0.0
	bloom = 0.0
	model.visible = true
	_resting = false
	_blink = 0.0
	target = null
	seen.clear()
	mode = "wander"
	mode_t = 0.0
	evade_t = 0.0
	unstick_t = 0.0
	burst_left = 0
	gap_t = 0.6 + rng.randf() * 0.8
	_pick_pattern()
	cps = "none"
	camp_set = false
	cov_used.clear()
	flips = 0.0
	has_wp = false
	hitbox.collision_layer = 0
