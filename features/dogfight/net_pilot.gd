extends "res://features/dogfight/whoop.gd"
## "The Net": a club whoop whose pilot is a small neural network instead of
## whoop.gd's hand-written brain. It learned to fly and fight by reinforcement
## learning with self-play in a fast copy of this arena (tools/dogfight_rl/:
## the same flight model, gym and gun), and here it flies the same airframe
## (airframe.gd) through the same four stick axes, aim button and trigger as
## every other pilot. Nothing about the craft, gun or hit points is different.
##
## Each decision (20 times a second; the sticks are held in between) the pilot
## builds 116 numbers a human could know from the FPV feed and the HUD (own
## motion and attitude, 26 range rays to the gym, the opponent's position,
## motion and gun direction while it is in sight, otherwise where it was last
## seen and how long ago, where it was last hit from, which parts of the gym
## it has looked at lately), sees them 100 ms late, and runs them through a
## small tanh network (116-160-160-6; earlier ones, 72-128-128-6 and 96-160-160-6,
## still loads). The layout must match tools/dogfight_rl/env.py
## (OBS_LAYOUT) exactly: tools/dogfight_rl/parity.py checks that it does.
##
## Everything else (the airframe, mesh, hit box, knockouts, relaunches, the
## gun's spread, bloom and recoil) is whoop.gd's, unchanged.
##
## Not wired into the menus yet. To offer it as an exhibition opponent:
##   arena_data.gd, in PILOTS:  "net": {"name": "The Net", "call": "THE NET", "color": Color(0.95, 0.95, 1.0),
##                                       "say": ["", "", ""], "tag": "Nobody taught it. It learned by fighting itself."},
##   arena_data.gd, in TIERS:   ["The Net", ["net", "net", "net"]],
##   arena.gd, with the consts: const NetPilot = preload("res://features/dogfight/net_pilot.gd")
##   arena.gd, _add_whoop():    var w = NetPilot.new() if id == "net" else Whoop.new()
## (setup() ignores the sheet it is given and flies BASE_SHEET's airframe look.)
## Until then: tools/dogfight_rl/godot/duel.gd seats it headless.

const NET_PATH := "res://features/dogfight/nets/the_net.json"
const BASE_SHEET := "noodle"      # whoop.gd wants a pilot sheet for the craft's look; the brain ignores it
const SAY := ["Policy loaded. Good luck, have fun.", "Reward received.", "Unexpected. Updating."]
const N_OBS := 148                # room for the widest layout. Networks say which they read by their input count:
const N_DELAYED := 142            # 72 / 96 / 116 (the gym's three generations: a prefix of the 116 layout) or 136 (venue layout, below)
const N_SEARCH := 16
const PICKUP_KINDS := {"repair": 0, "rapid": 1, "triple": 2, "shield": 3, "turbo": 4, "mini": 5, "emp": 6}      # anything else: 6
const N_RAYS := 26
const RAY_RANGE := 10.0
## The general layout (168 inputs; tools/dogfight_rl/env.py OBS_LAYOUT): nothing tied to a venue. See _observe_general().
const N_GEN := 168
const G_DELAYED := 162
const G_RAYS := 42
const G_RANGE := 40.0
const G_RAY_LOG := 4.394449154672439      # log(1 + 40 / 0.5)
const HEAR_RANGE := 50.0
const ROUTE_DEG := 18
const ROUTE_FIELDS := 160         # distance fields kept per venue (one per goal cell asked for)

## One loaded network: {"l": [layer, ...], "act_every", "obs_delay", "sample", "logstd", ...}.
## A layer is {"w": Array[Projection], "b": Array[Vector4], "nib", "nob"}: weights
## in 4x4 blocks, so the forward pass is Projection * Vector4 (16 multiply-adds
## per GDScript operation; about five times faster than a float loop).
static var _nets := {}
static var _ray_dirs := PackedVector3Array()
static var _search_pts := {}       # venue -> PackedVector3Array
static var _ray_dirs_g := PackedVector3Array()
static var stat_usec := 0         # time spent deciding (observation + network), all net pilots
static var stat_decisions := 0
static var stat_usec_max := 0
static var stat_slow := 0         # decisions that took over 3 ms

## Handicaps, for difficulty tiers (no retraining; 0 / defaults = the pilot as trained):
var extra_delay := 0              # decisions (50 ms each) of reaction time on top of the trained 100 ms
var aim_noise_deg := 0.0          # a wandering error on where it thinks the opponent is, degrees
var temperature := -1.0           # < 0: as the weights file says; 0: always the most likely action; 1: sampled as in training
var slow_decisions := 0           # extra physics ticks between decisions (the trained rate is 20 Hz); makes it clumsier
var stick_scale := 1.0            # how far it pushes the tilt sticks (1 = all the way when it wants to)
var trigger_lag := 0.0            # seconds the enemy must have been in view before it will shoot
var random_heading := true        # half its launches start facing a random way, as in training
var hearing := true               # general net: it hears where the opponent's motors are, through walls (roughly)
var route_hints := true           # general net: it is told which way the venue's route graph says to go

static var default_path := NET_PATH      # tests point this at other weights

var net := {}
var net_path := ""
var act := PackedFloat32Array([0, 0, 0, 0, 0, 0])      # forward, right, turn, up / gimbal, aim (0/1), fire (0/1)
var obs := PackedFloat32Array()   # the latest (undelayed) observation, for the parity test
var out := PackedFloat32Array()   # the network's raw outputs for the last decision
var cool := 0.0                   # seconds until the gun can fire again
var unseen_t := 0.0
var last_seen_v := Vector3.ZERO
var hit_dir := Vector3.ZERO       # where the last hit came from (world), and how long ago
var hit_t := 99.0
var round_t := 0.0
var sector_t := PackedFloat32Array()      # search memory: seconds since each of 12 sectors was in plain view
var zlat := Vector2.ZERO          # two random numbers per launch: the network's own dice
var _t_shots := 0
var _t_shot_at := -99.0
var _aim_err := Vector3.ZERO
var _seen_for := 0.0
var _search_t := PackedFloat32Array()
var _pk_goal: Array = [null, null]
var _hear_n := Vector3.ZERO       # the wandering error on what it hears
var _hint_f: Array = [null, null, null, null]       # (the fourth is the navigator's)
var _hint_ask := [-99.0, -99.0, -99.0, -99.0]
# the distance field each route hint last used (kept while a new one is worked out)
var _hint_valid := [false, false, false]
var _hint_goal := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _ray_d := PackedFloat32Array()            # general net: the range fan, metres
var _t_aim_now := false
var _t_fired_now := false
var _rt = null                    # this venue's route tables (routes_for)
var nav_assist := true            # the fallback navigator (_assist) may take the sticks when the net is not finding its opponent
var test_hider := false           # tests: no net; fly to the far end of the venue and sit there (_hide)
var nav_n := 0                    # times the navigator stepped in, and for how long in all (seconds)
var nav_s := 0.0
var _nav_on := false
var _nav_t := 0.0
var _nav_at_last := false
var _nav_blend := 0
var _nc_t := 0.0                  # seconds out of sight without getting closer
var _nc_best := 1e9
var _handicap := 0.0
var _hide_at = null
var _routes: Array = []
var _route_n := 0
var _hist: Array = []             # the last observations (the pilot sees an old one)
var _tick_n := 0
var _fresh := true
var _hover := 0.75
var _full_hp := 100.0 * Data.HP_SCALE
var _rng := RandomNumberGenerator.new()
var _wedge_t := 0.0
var _pop_t := 0.0
var _pop := Vector2.ZERO
var trace = null                  # tests: an Array to append [clock, obs, out] rows to


static func load_net(path: String) -> Dictionary:
	if _nets.has(path):
		return _nets[path]
	var f = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("net_pilot: cannot open " + path)
		return {}
	var d = JSON.parse_string(f.get_as_text())
	f.close()
	if not (d is Dictionary) or not (int(d.get("obs_dim", 0)) in [72, 96, 116, N_OBS, N_GEN]):        # (gym nets: 72 / 96 / 116; manor net: 148; general: 168)
		push_error("net_pilot: not a network for this observation layout: " + path)
		return {}
	var layers = []
	for L in d.layers:
		var n_in = int(L.n_in)
		var n_out = int(L.n_out)
		var nib = (n_in + 3) / 4
		var nob = (n_out + 3) / 4
		var w: Array[Projection] = []
		var b: Array[Vector4] = []
		w.resize(nib * nob)
		b.resize(nob)
		var W: Array = L.w            # row-major: W[o * n_in + i]
		var Bv: Array = L.b
		for ob in nob:
			var bias = Vector4.ZERO
			for r in 4:
				if ob * 4 + r < n_out:
					bias[r] = float(Bv[ob * 4 + r])
			b[ob] = bias
			for ib in nib:
				var cols = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
				for c in 4:
					var i = ib * 4 + c
					if i >= n_in:
						continue
					var col = Vector4.ZERO
					for r in 4:
						var o = ob * 4 + r
						if o < n_out:
							col[r] = float(W[o * n_in + i])
					cols[c] = col
				w[ob * nib + ib] = Projection(cols[0], cols[1], cols[2], cols[3])
		layers.append({"w": w, "b": b, "nib": nib, "nob": nob})
	var out_net = {"l": layers, "act_every": int(d.get("act_every", 3)), "obs_delay": int(d.get("obs_delay", 2)),
		"sample": bool(d.get("sample", false)), "temperature": float(d.get("temperature", 1.0)), "n_in": int(d.obs_dim), "logstd": d.get("logstd", [-1.0, -1.0, -1.0, -1.0]), "name": str(d.get("name", "THE NET"))}
	_nets[path] = out_net
	return out_net


static func clear_net_cache() -> void:
	_nets.clear()


## The 26 ray directions in the heading frame (x right, y up, -z forward), as env.py's ray_dirs().
static func ray_dirs() -> PackedVector3Array:
	if _ray_dirs.is_empty():
		for i in 12:
			var az = deg_to_rad(30.0 * i)
			_ray_dirs.append(Vector3(sin(az), 0.0, -cos(az)))
		for row in [[40.0, 0.0], [-40.0, 30.0]]:
			var el = deg_to_rad(row[0])
			for i in 6:
				var az = deg_to_rad(60.0 * i + row[1])
				_ray_dirs.append(Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)))
		_ray_dirs.append(Vector3(0, 1, 0))
		_ray_dirs.append(Vector3(0, -1, 0))
	return _ray_dirs


## How each club pilot flies the net brain. `h` is the pilot's place on the
## ladder (1 = the first match, 0 = the champion), `temp` how freely it samples
## its actions (the personality: low = clinical, high = erratic), `stick` how far
## it pushes the tilt sticks. The handicap actually applied is
##   H_BASE[setting] + h * H_SPAN[setting]
## for the board's Club / Pro / Ace / Unfair setting: the setting is the main
## dial (Unfair = the network as trained for everyone; Club = a real easy mode)
## and the ladder still climbs inside each setting. The handicap is mostly
## aim error and a slow trigger (reaction delay is capped: see set_handicap),
## so a held-back pilot still flies properly and simply shoots worse. Measured
## with each venue's net against the test pilots (tools/dogfight_rl): rounds on
## target fall from 30-60 % at 0 to 11-17 % at 1.0, 5-10 % at 2.0 and 4-9 % at
## 3.0; the "expert" sheet wins about half its matches at 1.0 and nearly all
## from 2.0; the "human" sheet only starts winning at 2.5-3.0.
const KNOBS := {
	"wobbles": {"h": 1.0, "temp": 1.1, "stick": 0.75},
	"slowroll": {"h": 0.85, "temp": 0.5, "stick": 0.7},
	"tater": {"h": 0.7, "temp": 1.2, "stick": 1.0},
	"tot": {"h": 0.7, "temp": 1.3, "stick": 1.0},
	"whistle": {"h": 0.5, "temp": 0.6, "stick": 0.9},
	"noodle": {"h": 0.4, "temp": 0.8, "stick": 0.9},
	"skeeter": {"h": 0.35, "temp": 1.0, "stick": 1.0},
	"pixel": {"h": 0.3, "temp": 0.6, "stick": 1.0},
	"fridge": {"h": 0.35, "temp": 0.5, "stick": 0.8},
	"knitpick": {"h": 0.15, "temp": 0.3, "stick": 0.9},
	"blackout": {"h": 0.0, "temp": 0.5, "stick": 1.0},
	"junior": {"h": 1.0, "temp": 1.3, "stick": 0.9},
}
const H_BASE := [2.0, 1.0, 0.4, 0.0]
const H_SPAN := [1.0, 0.8, 0.5, 0.0]


## pilot_id "net": The Net itself, unhandicapped. Any club pilot's id: that
## pilot (name, colour, lines, hit points, look) flying with the net brain,
## held back by its KNOBS row.
func setup(p_arena, pilot_id: String, p_rng: RandomNumberGenerator) -> void:
	var own = pilot_id != "net" and Data.PILOTS.has(pilot_id)
	super.setup(p_arena, pilot_id if own else BASE_SHEET, p_rng)
	net = load_net(net_path if net_path != "" else default_path)
	if own:
		var k: Dictionary = KNOBS.get(pilot_id, {"h": 0.5, "temp": 0.7, "stick": 1.0})
		var dk = arena.difficulty()
		set_handicap(float(H_BASE[dk]) + minf(float(k.h), 1.0) * float(H_SPAN[dk]), minf(float(k.temp), 1.0), maxf(float(k.stick), 0.85))      # (wilder sampling or shorter sticks than this reads as a pilot who cannot fly)
	else:
		display = str(net.get("name", "THE NET"))
		pilot_name = "The Net"
		tagline = "Nobody taught it. It flew ten thousand lifetimes against itself."
		color = Color(0.95, 0.95, 1.0)
		P["say"] = SAY
		max_hp = _full_hp
		hp = max_hp
		model.get_child(0).mesh = whoop_mesh(color, "blackout")
	_hover = Flight.hover_throttle(body)
	_rng.seed = p_rng.randi()
	obs.resize(N_GEN)
	out.resize(8)
	_ray_d.resize(G_RAYS)
	_ray_d.fill(G_RANGE)
	if not net.is_empty():
		_rt = routes_for(arena)          # (the general net's route hints, and every net's fallback navigator)
	sector_t.resize(12)
	sector_t.fill(99.0)


## One number for "how held back" (0 = as trained), spread over the knobs.
func set_handicap(h: float, temp := -1.0, stick := 1.0) -> void:
	_handicap = maxf(h, 0.0)
	# (Reaction time is capped low: the delay is on everything the pilot senses, its own attitude too, and
	# past 100 ms it can no longer fly, which reads as broken rather than as a weaker opponent.)
	extra_delay = mini(int(round(2.0 * h)), 2)    # +50 ms of reaction per step
	aim_noise_deg = minf(5.0 * h, 15.0)
	slow_decisions = 0                            # (slower decisions break its timing outright: not a graceful knob)
	trigger_lag = 0.25 * h
	temperature = temp
	stick_scale = stick


# =============================================================================
# Per tick
# =============================================================================

func tick(delta: float) -> void:
	tick_common(delta)
	var b: Basis = body.global_transform.basis
	global_position = body.global_position
	vel = body.linear_velocity
	yaw = atan2(b.z.x, b.z.z)
	lean = b.y.y
	_last_vel = vel
	if not alive:
		_tick_down(delta)
		return
	since_shot += delta
	if since_shot > 0.25:
		bloom = maxf(bloom - body.gun_bloom_recovery_deg * delta, 0.0)
	if stun > 0.0:
		# Scrambled, as everyone is: the gun jams and the gyro twitches.
		body.angular_velocity += Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.5, 0.5), rng.randf_range(-1, 1)) * 14.0 * delta
	_turtle(delta)
	if net.is_empty():
		_show()
		return
	# (Offset by the fighter's number, so six whoops never all decide in the same physics frame.)
	if (_tick_n + fid) % (int(net.act_every) + slow_decisions) == 0:
		var t0 = Time.get_ticks_usec()
		_decide(delta * float(int(net.act_every) + slow_decisions))
		var dt = Time.get_ticks_usec() - t0
		stat_usec += dt
		stat_decisions += 1
		stat_usec_max = maxi(stat_usec_max, dt)
		if dt > 3000:
			stat_slow += 1
	_tick_n += 1
	_wedged(delta)
	_sticks()
	# The trigger: the gun's own rate of fire, shooting wherever the airframe points it.
	_seen_for = _seen_for + delta if los else 0.0
	if act[5] > 0.5 and cool <= 0.0 and stun <= 0.0 and arena.fighting() and (not has_method("gun_ready") or call("gun_ready")) \
			and (trigger_lag <= 0.0 or _seen_for >= trigger_lag or not los):
		cool = 1.0 / maxf(body.gun_rate_of_fire, 0.1)
		_shoot(gun_dir())
	cool = maxf(cool - delta, 0.0)
	_show()


## The real frame can wedge where the simulator's 7 cm ball slips through (a hoop
## bracket, a cage corner): motors working, sticks pushed, going nowhere. As
## whoop.gd does for the club pilots: first back off it and drop for a moment,
## and if that fails within a few seconds a marshal carries it to a pad.
func _wedged(delta: float) -> void:
	if _pop_t > 0.0:
		_pop_t -= delta
		act[0] = _pop.x
		act[1] = _pop.y
		act[3] = -0.7
		act[4] = 0.0
		return
	var pushing = absf(act[0]) + absf(act[1]) > 0.3 or absf(act[3]) > 0.3 or lean < 0.9
	if vel.length() < 0.1 and pushing and arena.fighting():
		_wedge_t += delta
	else:
		_wedge_t = 0.0
	if _wedge_t < 1.5:
		return
	_wedge_t = 0.0
	stat_unstuck += 1
	var here = local()
	if arena.clock - _unstuck_at < 7.0 and here.distance_to(_unstuck_p) < 1.5:
		stat_resets += 1
		_unstuck_at = -99.0
		arena.marshal(self)
		return
	_unstuck_at = arena.clock
	_unstuck_p = here
	# Away from whatever the twelve level rays see closest (forward, right in the heading frame).
	var away = Vector2.ZERO
	var gen = int(net.n_in) == N_GEN
	for i in (16 if gen else 12):
		var near = clampf(1.0 - _ray_d[i] / 10.0, 0.0, 1.0) if gen else obs[34 + i]            # 1 at the surface .. 0 at 10 m or more
		if near > 0.85:
			var az = deg_to_rad((22.5 if gen else 30.0) * i)
			away -= Vector2(cos(az), sin(az)) * near
	_pop = away.normalized() * 0.8 if away.length() > 0.01 else Vector2(-0.8, 0.0)
	_pop_t = 0.6


## The six outputs onto the pad, exactly as env.py's action_to_sticks().
func _sticks() -> void:
	var held = act[4] > 0.5
	body.aim_held = held
	if held:
		# Aim mode: left stick strafes, right stick X turns, right stick Y tilts the gun.
		body.axis_throttle = Flight.stick_for(body, -act[0] * stick_scale)
		body.axis_yaw = Flight.stick_for(body, act[1] * stick_scale)
		body.axis_pitch = Flight.stick_for(body, act[3])
		body.axis_roll = -Flight.stick_for(body, act[2])
	else:
		var thr = _hover + act[3] * (1.0 - _hover) if act[3] > 0.0 else _hover * (1.0 + act[3])
		body.axis_throttle = -Flight.stick_for(body, thr)
		body.axis_yaw = -Flight.stick_for(body, act[2])
		body.axis_pitch = Flight.stick_for(body, -act[0] * stick_scale)
		body.axis_roll = Flight.stick_for(body, act[1] * stick_scale)


func _pick() -> void:
	# It was trained one against one: with several enemies it fights the nearest, leaning to the one
	# it is already on, the one in plain view, and whoever shot it in the last three seconds.
	var best = null
	var best_s = INF
	for f in arena.fighters:
		if f == self or not is_instance_valid(f) or not f.alive or not enemy_of(f):
			continue
		var sc = f.pos().distance_to(global_position)
		if f == target:
			sc -= 4.0
		if f == last_hit_by and arena.clock - last_hit_t < 3.0:
			sc -= 5.0
		if arena.sight(global_position, f.pos()):
			sc -= 6.0
		if sc < best_s:
			best_s = sc
			best = f
	if best != target:
		target = best
		_fresh = true


func _decide(step: float) -> void:
	var x: Array[Vector4] = _sense(step)
	if x.is_empty():
		return
	var was := act.duplicate()
	var row = null
	if trace != null:
		row = {"t": arena.clock, "obs": Array(obs), "inp": [], "raw": _raw_state()}
		for v in x:
			row.inp.append_array([v.x, v.y, v.z, v.w])
	x = forward(net.l, x)
	_act_on(x, was)
	if row != null:
		row["out"] = Array(out)
		row["act"] = Array(act)
		trace.append(row)


## The first half of a decision: look (pick an opponent, build the observation, push it through the
## reaction delay) and lay the network's input out in blocks of four. Empty when the fallback navigator
## has the sticks this time. Reads the physics world, so it belongs to the main thread.
func _sense(step: float) -> Array[Vector4]:
	var x: Array[Vector4] = []
	_pick()
	_observe(step)
	var n_hist = int(net.obs_delay) + extra_delay + 1
	var n_in = int(net.n_in)
	var n_del = n_in - 6
	var cur = obs.slice(0, G_DELAYED if n_in == N_GEN else N_DELAYED)
	if _fresh or _hist.size() != n_hist:
		_hist.clear()
		for i in n_hist:
			_hist.append(cur)
		_fresh = false
	else:
		_hist.pop_back()
		_hist.push_front(cur)
	if _assist(step):
		return x
	var seen: PackedFloat32Array = _hist[n_hist - 1]
	# Into blocks of four: the delayed view, then the last action (which the pilot knows exactly).
	x.resize(n_in / 4)
	var k := 0
	for i in n_in / 4:
		var v = Vector4.ZERO
		for r in 4:
			v[r] = seen[k] if k < n_del else act[k - n_del]
			k += 1
		x[i] = v
	return x


## The network itself: plain arithmetic on its own input and the (never changed) weights, so it can run
## on any thread (features/ufo_squad/ufo_pilot.gd runs it on a worker).
static func forward(layers: Array, x: Array[Vector4]) -> Array[Vector4]:
	for li in layers.size():
		var L: Dictionary = layers[li]
		var w: Array[Projection] = L.w
		var bs: Array[Vector4] = L.b
		var nib: int = L.nib
		var nob: int = L.nob
		var y: Array[Vector4] = []
		y.resize(nob)
		var last = li == layers.size() - 1
		var j := 0
		for o in nob:
			var s: Vector4 = bs[o]
			for i in nib:
				s += w[j] * x[i]
				j += 1
			if not last:
				s = Vector4(tanh(s.x), tanh(s.y), tanh(s.z), tanh(s.w))
			y[o] = s
		x = y
	return x


## The second half: the network's outputs become stick positions (sampled as in training, or the most
## likely action). `was`: the sticks before, to ease across from the navigator.
func _act_on(x: Array[Vector4], was: PackedFloat32Array) -> void:
	for i in 4:
		out[i] = x[0][i]
		out[4 + i] = x[1][i]
	var temp = temperature if temperature >= 0.0 else (float(net.temperature) if bool(net.sample) else 0.0)
	if temp > 0.0:
		# Sampled as in training (scaled by the temperature): never quite the same flight twice.
		for i in 4:
			act[i] = clampf(out[i] + _rng.randfn() * temp * exp(clampf(float(net.logstd[i]), -3.0, 0.4)), -1.0, 1.0)
		act[4] = 1.0 if _rng.randf() < 1.0 / (1.0 + exp(-out[4] / temp)) else 0.0
		act[5] = 1.0 if _rng.randf() < 1.0 / (1.0 + exp(-out[5] / temp)) else 0.0
	else:
		for i in 4:
			act[i] = clampf(out[i], -1.0, 1.0)
		act[4] = 1.0 if out[4] > 0.0 else 0.0
		act[5] = 1.0 if out[5] > 0.0 else 0.0
	if _nav_blend > 0:
		# Just back from the navigator: ease the sticks over to what the network wants.
		var ease = 1.0 - _nav_blend / 5.0
		for i in 4:
			act[i] = lerpf(was[i], act[i], ease)
		_nav_blend -= 1


## Fills obs[0..65] from the arena as it is now, and obs[66..71] with the last action.
func _observe(step: float) -> void:
	if int(net.n_in) == N_GEN:
		_observe_general(step)
		return
	var b: Basis = body.global_transform.basis
	var here: Vector3 = global_position - origin
	var hb := Basis(Vector3.UP, yaw)          # the heading frame: x right, y up, z back
	var w: Vector3 = body.angular_velocity
	obs[0] = vel.dot(hb.x) / 10.0
	obs[1] = vel.y / 10.0
	obs[2] = vel.dot(hb.z) / 10.0
	obs[3] = b.x.y
	obs[4] = b.y.y
	obs[5] = b.z.y
	obs[6] = w.dot(b.x) / 10.0
	obs[7] = w.dot(b.y) / 10.0
	obs[8] = w.dot(b.z) / 10.0
	obs[9] = here.y / 12.0
	obs[10] = hp / max_hp
	obs[12] = body.motor_thrust
	obs[13] = body.cam_pitch_add
	obs[14] = 1.0 if body.aim_held else 0.0
	obs[15] = cool * body.gun_rate_of_fire
	obs[16] = bloom / body.gun_bloom_max_deg
	obs[17] = minf(recent_damage / 50.0, 2.0)
	var t = target
	if t != null and is_instance_valid(t):
		var tp: Vector3 = t.pos()
		los = arena.sight(global_position, tp)
		sight_ok = los
		if los or _fresh:
			last_seen = tp - origin
			last_seen_v = t.vel if los else Vector3.ZERO
		unseen_t = 0.0 if (los or _fresh) else unseen_t + step
		var vis = 1.0 if los else 0.0
		var rel: Vector3 = (last_seen + origin) - global_position
		var dist = maxf(rel.length(), 0.000001)
		var dirw = rel / dist
		if aim_noise_deg > 0.0:
			_aim_err += -_aim_err * 2.5 * step + Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * deg_to_rad(aim_noise_deg) * sqrt(5.0 * step)
			dirw = (dirw + _aim_err).normalized()
		var gb: Basis = body.gun_basis()
		var og: Vector3 = t.aim_vector()
		var tv: Vector3 = t.vel
		obs[11] = t.hp / t.max_hp
		obs[18] = vis
		obs[19] = dirw.dot(hb.x)
		obs[20] = dirw.y
		obs[21] = dirw.dot(hb.z)
		obs[22] = dist / 20.0
		obs[23] = tv.dot(hb.x) / 10.0 * vis
		obs[24] = tv.y / 10.0 * vis
		obs[25] = tv.dot(hb.z) / 10.0 * vis
		obs[26] = dirw.dot(gb.x)
		obs[27] = dirw.dot(gb.y)
		obs[28] = dirw.dot(gb.z)
		obs[29] = og.dot(hb.x) * vis
		obs[30] = og.y * vis
		obs[31] = og.dot(hb.z) * vis
		obs[32] = -og.dot(dirw) * vis
		obs[33] = minf(unseen_t / 10.0, 1.0)
		if int(t.shots) != _t_shots:
			_t_shots = int(t.shots)
			_t_shot_at = arena.clock
		var t_aim = t.body.aim_held if t.get("body") != null else Input.is_action_pressed("aim")
		obs[73] = vis if t_aim else 0.0
		obs[74] = vis if arena.clock - _t_shot_at < 0.3 else 0.0
		_t_aim_now = obs[73] > 0.5
		_t_fired_now = obs[74] > 0.5
	else:
		# Nobody to fight (between relaunches in the bigger formats): "last seen straight ahead, long ago".
		los = false
		obs[11] = 1.0
		obs[18] = 0.0
		obs[19] = 0.0
		obs[20] = 0.0
		obs[21] = -1.0
		obs[22] = 0.5
		for i in range(23, 33):
			obs[i] = 0.0
		obs[28] = -1.0
		obs[33] = 1.0
		obs[73] = 0.0
		obs[74] = 0.0
	var dirs = ray_dirs()
	var from: Vector3 = global_position
	for i in N_RAYS:
		var hit: Dictionary = arena.ray(from, from + hb * dirs[i] * RAY_RANGE)
		obs[34 + i] = 0.0 if hit.is_empty() else 1.0 - from.distance_to(hit.position) / RAY_RANGE
	var timed = float(arena.level.get("time", 0.0)) > 0.0
	obs[60] = clampf(arena.time_left / 40.0, 0.0, 1.0) if timed else 1.0
	obs[61] = here.x / 20.0
	obs[62] = here.y / 12.0
	obs[63] = here.z / 12.0
	obs[64] = sin(yaw)
	obs[65] = cos(yaw)
	obs[66] = last_seen_v.dot(hb.x) / 10.0
	obs[67] = last_seen_v.y / 10.0
	obs[68] = last_seen_v.dot(hb.z) / 10.0
	obs[69] = hit_dir.dot(hb.x)
	obs[70] = hit_dir.y
	obs[71] = hit_dir.dot(hb.z)
	obs[72] = minf(hit_t / 10.0, 1.0)
	obs[75] = minf(round_t / 20.0, 1.0)
	hit_t += step
	round_t += step
	# Search memory: which of the gym's 12 sectors are in plain view from here.
	var k := 0
	for sx in [-15.0, -5.0, 5.0, 15.0]:
		for sz in [-8.0, 0.0, 8.0]:
			if arena.sight(from, origin + Vector3(sx, 3.0, sz)):
				sector_t[k] = 0.0
			else:
				sector_t[k] += step
			obs[76 + k] = minf(sector_t[k] / 20.0, 1.0)
			k += 1
	obs[88] = zlat.x
	obs[89] = zlat.y
	# Pickups: the nearest live one, what this whoop holds, what the opponent shows.
	for i in range(90, 110):
		obs[i] = 0.0
	obs[93] = 1.0
	if arena.pickups != null and is_instance_valid(arena.pickups):
		var best = null
		var best_d = INF
		for sp in arena.pickups.spots:
			if sp.live:
				var d2 = (origin + sp.pos).distance_squared_to(from)
				if d2 < best_d:
					best_d = d2
					best = sp
		if best != null:
			var pr: Vector3 = origin + best.pos - from
			var pd = maxf(pr.length(), 0.000001)
			pr /= pd
			obs[90] = pr.dot(hb.x)
			obs[91] = pr.y
			obs[92] = pr.dot(hb.z)
			obs[93] = pd / 20.0
			obs[94 + int(PICKUP_KINDS.get(str(best.kind), 6))] = 1.0
	obs[101] = float(fx.get("rapid", 0.0)) / 9.0
	obs[102] = float(fx.get("triple", 0.0)) / float(Data.POWERUPS.triple.time)
	obs[103] = float(fx.get("turbo", 0.0)) / 8.0
	obs[104] = float(fx.get("mini", 0.0)) / 10.0
	obs[105] = shield / 4.0
	if t != null and is_instance_valid(t) and los:
		obs[106] = 1.0 if t.shield > 0 else 0.0
		obs[107] = 1.0 if (t.fx.has("rapid") or t.fx.has("triple")) else 0.0
		obs[108] = 1.0 if t.fx.has("turbo") else 0.0
		obs[109] = 1.0 if t.fx.has("mini") else 0.0
	if int(net.n_in) == N_OBS:
		_observe_venue(step, hb, from, t)
	for i in 6:
		obs[N_DELAYED + i] = act[i]


## The venue layout (136 inputs; tools/dogfight_rl/env.py OBS_LAYOUT is the specification): as the gym's up to
## index 75, with positions scaled by the venue's size, then 16 search points, the dice, the two nearest
## pickups, pickups in effect, and the gun's heat and stuns.
func _observe_venue(step: float, hb: Basis, from: Vector3, t) -> void:
	var here: Vector3 = from - origin
	var geo = arena.geo
	var hx = float(geo.get("hx")) if geo.get("hx") != null else 20.0
	var hy = float(geo.get("h")) if geo.get("h") != null else 12.0
	var hz = float(geo.get("hz")) if geo.get("hz") != null else 12.0
	obs[9] = here.y / hy
	obs[61] = here.x / hx
	obs[62] = here.y / hy
	obs[63] = here.z / hz
	var pts = search_points(arena)
	if _search_t.size() != N_SEARCH:
		_search_t.resize(N_SEARCH)
		_search_t.fill(99.0)
	for k in N_SEARCH:
		if k < pts.size() and arena.sight(from, origin + pts[k]):
			_search_t[k] = 0.0
		else:
			_search_t[k] += step
		obs[76 + k] = minf(_search_t[k] / 20.0, 1.0)
	obs[92] = zlat.x
	obs[93] = zlat.y
	for i in range(94, 130):
		obs[i] = 0.0
	obs[97] = 1.0
	obs[108] = 1.0
	_pk_goal = [null, null]
	if arena.pickups != null and is_instance_valid(arena.pickups):
		# The two nearest live pickups.
		var b1 = null
		var b2 = null
		var d1 = INF
		var d2 = INF
		for sp in arena.pickups.spots:
			if not sp.live:
				continue
			var dd = (origin + sp.pos).distance_squared_to(from)
			if dd < d1:
				b2 = b1
				d2 = d1
				b1 = sp
				d1 = dd
			elif dd < d2:
				b2 = sp
				d2 = dd
		var base = 94
		_pk_goal = [origin + b1.pos if b1 != null else null, origin + b2.pos if b2 != null else null]
		for sp in [b1, b2]:
			if sp != null:
				var pr: Vector3 = origin + sp.pos - from
				var pd = maxf(pr.length(), 0.000001)
				pr /= pd
				obs[base] = pr.dot(hb.x)
				obs[base + 1] = pr.y
				obs[base + 2] = pr.dot(hb.z)
				obs[base + 3] = pd / 20.0
				obs[base + 4 + int(PICKUP_KINDS.get(str(sp.kind), 6))] = 1.0
			base += 11
	obs[116] = float(fx.get("rapid", 0.0)) / 9.0
	obs[117] = float(fx.get("triple", 0.0)) / float(Data.POWERUPS.triple.time)
	obs[118] = float(fx.get("turbo", 0.0)) / 8.0
	obs[119] = float(fx.get("mini", 0.0)) / 10.0
	var rules: Dictionary = arena.rules if arena.get("rules") != null else {}
	obs[120] = float(shield) / maxf(float(rules.get("shield_hits", 4)), 1.0)
	var seen_now = t != null and is_instance_valid(t) and los
	if seen_now:
		obs[121] = 1.0 if t.shield > 0 else 0.0
		obs[122] = 1.0 if (t.fx.has("rapid") or t.fx.has("triple")) else 0.0
		obs[123] = 1.0 if t.fx.has("turbo") else 0.0
		obs[124] = 1.0 if t.fx.has("mini") else 0.0
	var hmax = float(rules.get("heat_max", 0.0))
	if hmax > 0.0 and get("heat") != null:
		obs[125] = float(get("heat")) / hmax
		obs[126] = 1.0 if bool(get("overheated")) else 0.0
		if seen_now and t.get("overheated") != null:
			obs[127] = 1.0 if bool(t.get("overheated")) else 0.0
	obs[128] = 1.0 if stun > 0.0 else 0.0
	obs[129] = 1.0 if (seen_now and t.stun > 0.0) else 0.0
	# Which way to go, by the venue's routes (nav.gd): to the opponent's last known place and to those two pickups.
	_route_n += 1
	var fresh_routes = _route_n % 4 == 1 or _routes.size() != 3
	var goals = [last_seen + origin if (t != null and is_instance_valid(t)) else from, _pk_goal[0], _pk_goal[1]]
	if _routes.size() != 3:
		_routes = [[from, 0.0], [from, 0.0], [from, 0.0]]
	for q in 3:
		var base_i = 130 + q * 4
		if goals[q] == null:
			obs[base_i] = 0.0
			obs[base_i + 1] = 0.0
			obs[base_i + 2] = 0.0
			obs[base_i + 3] = 1.0
			continue
		var r: Array = _routes[q]
		if fresh_routes or (r[0] as Vector3).distance_to(from) < 1.2:
			r = _route(from, goals[q])
			_routes[q] = r
		var dv: Vector3 = (r[0] as Vector3) - from
		var dl = dv.length()
		dv = dv / dl if dl > 0.000001 else Vector3.ZERO
		obs[base_i] = dv.dot(hb.x)
		obs[base_i + 1] = dv.y
		obs[base_i + 2] = dv.dot(hb.z)
		obs[base_i + 3] = float(r[1]) / 40.0


## [the next point to fly to (world), the route's length]: nav.gd's shortest route from a to b. In one
## cell (or with no route) that is b itself and the straight distance. (tools/dogfight_rl/navfield.py
## does the same on the exported graph.) Recomputed every fourth decision; the direction is kept fresh.
func _route(a: Vector3, b: Vector3) -> Array:
	var nav_ = arena.nav
	var ia = nav_.nearest(a - origin)
	var ib = nav_.nearest(b - origin)
	if ia == ib:
		return [b, a.distance_to(b)]
	var ids: PackedInt64Array = nav_.astar.get_id_path(ia, ib)
	if ids.size() < 2:
		return [b, a.distance_to(b)]
	var total := 0.0
	var prev: Vector3 = nav_.astar.get_point_position(ids[0])
	for i in range(1, ids.size()):
		var q: Vector3 = nav_.astar.get_point_position(ids[i])
		total += prev.distance_to(q)
		prev = q
	return [origin + nav_.astar.get_point_position(ids[1]), total]


# =============================================================================
# The general layout (one network for any space and any gun)
# =============================================================================

## The 42 ray directions of the general layout, heading frame (as env.py's ray_dirs()).
static func ray_dirs_general() -> PackedVector3Array:
	if _ray_dirs_g.is_empty():
		for row in [[16, 0.0, 0.0], [8, 35.0, 0.0], [8, -35.0, 22.5], [4, 65.0, 45.0], [4, -65.0, 0.0]]:
			var el = deg_to_rad(row[1])
			for i in int(row[0]):
				var az = deg_to_rad(360.0 / row[0] * i + row[2])
				_ray_dirs_g.append(Vector3(sin(az) * cos(el), sin(el), -cos(az) * cos(el)))
		_ray_dirs_g.append(Vector3(0, 1, 0))
		_ray_dirs_g.append(Vector3(0, -1, 0))
	return _ray_dirs_g


static func _ld(d: float) -> float:
	return minf(log(1.0 + d / 4.0) / 3.0, 1.5)


## Fills obs[0..161] with the general layout: everything relative to the pilot (no position, no heading, no
## height), the range fan out to 40 m, what it hears of the opponent, route hints where the space has a
## route graph, and the rules of the fight (the round's speed and drop, damage, heat ...). Nothing here
## needs a dogfight venue: with no route graph the hints are simply flagged absent.
func _observe_general(step: float) -> void:
	var b: Basis = body.global_transform.basis
	var from: Vector3 = global_position
	var hb := Basis(Vector3.UP, yaw)
	var w: Vector3 = body.angular_velocity
	var rules: Dictionary = arena.rules
	var rof = float(_base.gun_rate_of_fire)
	var hmax = float(rules.heat_max)
	obs.fill(0.0)
	obs[0] = vel.dot(hb.x) / 10.0
	obs[1] = vel.y / 10.0
	obs[2] = vel.dot(hb.z) / 10.0
	obs[3] = b.x.y
	obs[4] = b.y.y
	obs[5] = b.z.y
	obs[6] = w.dot(b.x) / 10.0
	obs[7] = w.dot(b.y) / 10.0
	obs[8] = w.dot(b.z) / 10.0
	obs[9] = hp / max_hp
	obs[10] = 1.0
	obs[11] = body.motor_thrust
	obs[12] = body.cam_pitch_add
	obs[13] = 1.0 if body.aim_held else 0.0
	obs[14] = cool * rof
	obs[15] = bloom / body.gun_bloom_max_deg
	obs[16] = minf(recent_damage / 50.0, 2.0)
	obs[17] = heat / maxf(hmax, 1.0)
	obs[18] = 1.0 if overheated else 0.0
	obs[19] = 1.0 if stun > 0.0 else 0.0
	var speed = ball_speed()
	var grav = float(rules.pellet_gravity)
	var t = target
	var has_t = t != null and is_instance_valid(t)
	var t_max_hp = max_hp
	var heard := Vector3.ZERO
	var heard_ok := false
	_t_aim_now = false
	_t_fired_now = false
	_hear_n = _hear_n * (1.0 - step / 2.0) + Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * sqrt(step)
	if has_t:
		var tp: Vector3 = t.pos()
		los = arena.sight(from, tp)
		sight_ok = los
		if los or _fresh:
			last_seen = tp - origin
			last_seen_v = t.vel if los else Vector3.ZERO
		unseen_t = 0.0 if (los or _fresh) else unseen_t + step
		var vis = 1.0 if los else 0.0
		var rel: Vector3 = (last_seen + origin) - from
		var dist = maxf(rel.length(), 0.000001)
		var dirw = rel / dist
		var gb: Basis = body.gun_basis()
		var og: Vector3 = t.aim_vector()
		var tv: Vector3 = t.vel
		# The firing solution: lead by the round's time of flight, aim above by its drop.
		var tof = dist / speed
		var at: Vector3 = rel + tv * vis * tof + Vector3(0, 0.5 * grav * tof * tof, 0)
		var sol = at.normalized()
		if aim_noise_deg > 0.0:
			_aim_err += -_aim_err * 2.5 * step + Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()) * deg_to_rad(aim_noise_deg) * sqrt(5.0 * step)
			dirw = (dirw + _aim_err).normalized()
			sol = (sol + _aim_err).normalized()
		t_max_hp = t.max_hp
		obs[10] = t.hp / t.max_hp
		obs[20] = vis
		obs[21] = dirw.dot(hb.x)
		obs[22] = dirw.y
		obs[23] = dirw.dot(hb.z)
		obs[24] = _ld(dist)
		obs[25] = tv.dot(hb.x) / 10.0 * vis
		obs[26] = tv.y / 10.0 * vis
		obs[27] = tv.dot(hb.z) / 10.0 * vis
		obs[28] = dirw.dot(gb.x)
		obs[29] = dirw.dot(gb.y)
		obs[30] = dirw.dot(gb.z)
		obs[31] = sol.dot(gb.x)
		obs[32] = sol.dot(gb.y)
		obs[33] = sol.dot(gb.z)
		obs[34] = minf(tof / 2.0, 1.0)
		obs[35] = og.dot(hb.x) * vis
		obs[36] = og.y * vis
		obs[37] = og.dot(hb.z) * vis
		obs[38] = -og.dot(dirw) * vis
		obs[39] = minf(unseen_t / 10.0, 1.0)
		if int(t.shots) != _t_shots:
			_t_shots = int(t.shots)
			_t_shot_at = arena.clock
		var t_aim = t.body.aim_held if t.get("body") != null else Input.is_action_pressed("aim")
		_t_aim_now = los and t_aim
		_t_fired_now = los and arena.clock - _t_shot_at < 0.3
		obs[47] = 1.0 if _t_aim_now else 0.0
		obs[48] = 1.0 if _t_fired_now else 0.0
		if los:
			obs[49] = 1.0 if (t.get("overheated") != null and bool(t.get("overheated"))) else 0.0
			obs[50] = 1.0 if t.stun > 0.0 else 0.0
			obs[129] = 1.0 if t.shield > 0 else 0.0
			obs[130] = 1.0 if (t.fx.has("rapid") or t.fx.has("triple")) else 0.0
			obs[131] = 1.0 if t.fx.has("turbo") else 0.0
			obs[132] = 1.0 if t.fx.has("mini") else 0.0
		# Hearing: the true position with an error that wanders and grows with distance.
		var true_d = from.distance_to(tp)
		heard = tp + _hear_n * Vector3(1.0, 0.5, 1.0) * (0.5 + 0.08 * true_d)
		heard_ok = hearing and true_d < HEAR_RANGE
		if heard_ok:
			var hr: Vector3 = heard - from
			var hd = maxf(hr.length(), 0.000001)
			hr /= hd
			obs[55] = hr.dot(hb.x)
			obs[56] = hr.y
			obs[57] = hr.dot(hb.z)
			obs[58] = _ld(hd)
			obs[59] = 1.0
	else:
		# Nobody to fight (between relaunches in the bigger formats): "last seen straight ahead, long ago".
		los = false
		obs[23] = -1.0
		obs[24] = _ld(10.0)
		obs[30] = -1.0
		obs[33] = -1.0
		obs[39] = 1.0
	obs[40] = last_seen_v.dot(hb.x) / 10.0
	obs[41] = last_seen_v.y / 10.0
	obs[42] = last_seen_v.dot(hb.z) / 10.0
	obs[43] = hit_dir.dot(hb.x)
	obs[44] = hit_dir.y
	obs[45] = hit_dir.dot(hb.z)
	obs[46] = minf(hit_t / 10.0, 1.0)
	obs[51] = minf(round_t / 20.0, 1.0)
	var timed = float(arena.level.get("time", 0.0)) > 0.0
	obs[52] = clampf(arena.time_left / 40.0, 0.0, 1.0) if timed else 1.0
	obs[53] = zlat.x
	obs[54] = zlat.y
	hit_t += step
	round_t += step
	# The range fan.
	var dirs = ray_dirs_general()
	for i in G_RAYS:
		var hit: Dictionary = arena.ray(from, from + hb * dirs[i] * G_RANGE)
		if hit.is_empty():
			_ray_d[i] = G_RANGE
		else:
			var d = from.distance_to(hit.position)
			_ray_d[i] = d
			obs[60 + i] = maxf(1.0 - log(1.0 + d * 2.0) / G_RAY_LOG, 0.0)
	# Pickups: the two nearest live ones.
	obs[105] = 1.0
	obs[116] = 1.0
	_pk_goal = [null, null]
	if arena.pickups != null and is_instance_valid(arena.pickups):
		var b1 = null
		var b2 = null
		var d1 = INF
		var d2 = INF
		for sp in arena.pickups.spots:
			if not sp.live:
				continue
			var dd = (origin + sp.pos).distance_squared_to(from)
			if dd < d1:
				b2 = b1
				d2 = d1
				b1 = sp
				d1 = dd
			elif dd < d2:
				b2 = sp
				d2 = dd
		var base = 102
		_pk_goal = [origin + b1.pos if b1 != null else null, origin + b2.pos if b2 != null else null]
		for sp in [b1, b2]:
			if sp != null:
				var pr: Vector3 = origin + sp.pos - from
				var pd = maxf(pr.length(), 0.000001)
				pr /= pd
				obs[base] = pr.dot(hb.x)
				obs[base + 1] = pr.y
				obs[base + 2] = pr.dot(hb.z)
				obs[base + 3] = _ld(pd)
				obs[base + 4 + int(PICKUP_KINDS.get(str(sp.kind), 6))] = 1.0
			base += 11
	obs[124] = float(fx.get("rapid", 0.0)) / 9.0
	obs[125] = float(fx.get("triple", 0.0)) / float(Data.POWERUPS.triple.time)
	obs[126] = float(fx.get("turbo", 0.0)) / 8.0
	obs[127] = float(fx.get("mini", 0.0)) / 10.0
	obs[128] = float(shield) / maxf(float(rules.shield_hits), 1.0)
	# Route hints: to the opponent (where it is heard, else where it was last seen) and to those two pickups.
	var goals = [null, _pk_goal[0], _pk_goal[1]]
	if has_t and not los:
		goals[0] = heard if heard_ok else last_seen + origin
	for q in 3:
		_hint_valid[q] = false
		if goals[q] == null or _rt == null or not route_hints:
			_hint_f[q] = null
			continue
		_hint_goal[q] = (goals[q] as Vector3) - origin
		var r: Array = _hint(q, from - origin, _hint_goal[q])
		if r.is_empty():
			continue
		_hint_valid[q] = true
		var dv: Vector3 = (r[0] as Vector3) + origin - from
		var dl = dv.length()
		dv = dv / dl if dl > 0.000001 else Vector3.ZERO
		var bi = 133 + q * 5
		obs[bi] = dv.dot(hb.x)
		obs[bi + 1] = dv.y
		obs[bi + 2] = dv.dot(hb.z)
		obs[bi + 3] = _ld(float(r[1]))
		obs[bi + 4] = 1.0
	# The rules of this fight.
	var dmg = float(rules.pellet_damage)
	obs[148] = speed / 100.0
	obs[149] = grav / 10.0
	obs[150] = speed * float(rules.pellet_life) / 100.0
	obs[151] = dmg / max_hp
	obs[152] = dmg / t_max_hp
	obs[153] = 6.0 / rof
	obs[154] = hmax / 20.0
	obs[155] = float(rules.heat_cool) / 10.0
	obs[156] = float(rules.heat_delay)
	obs[157] = float(rules.heat_resume) / 20.0
	obs[158] = 1.0 if bool(rules.rapid_cools) else 0.0
	obs[159] = float(rules.shield_hits) / 10.0
	obs[160] = float(rules.repair_hp) / max_hp
	obs[161] = float(rules.respawn) / 30.0
	for i in 6:
		obs[G_DELAYED + i] = act[i]


## The venue's route tables for the general net's hints, built once per route graph (nav.gd): every free
## cell's links and their lengths as flat arrays, and a cache of distance fields (one per goal cell that has
## been asked for: the route length from every cell to that goal). A field is worked out on a worker
## thread (some milliseconds for the manor's 4,800 cells) and the hint is simply absent until it is there,
## so a decision never waits for a route: asking costs a table look-up and 18 additions.
static func routes_for(p_arena) -> Dictionary:
	var nav_ = p_arena.nav
	if nav_ == null or nav_.free_cells.is_empty():
		return {}
	# (Kept on the arena node, not in a static: it goes when the arena goes.)
	if p_arena.has_meta("net_routes"):
		var old: Dictionary = p_arena.get_meta("net_routes")
		if int(old.n) == nav_.free_cells.size() and old.first == nav_.astar.get_point_position(nav_.free_cells[0]) and old.last == nav_.astar.get_point_position(nav_.free_cells[-1]):
			return old
	var n = nav_.free_cells.size()
	var slot := {}
	var pos := PackedVector3Array()
	pos.resize(n)
	for k in n:
		slot[nav_.free_cells[k]] = k
		pos[k] = nav_.astar.get_point_position(nav_.free_cells[k])
	var nbr := PackedInt32Array()
	var wt := PackedFloat32Array()
	nbr.resize(n * ROUTE_DEG)
	nbr.fill(-1)
	wt.resize(n * ROUTE_DEG)
	for k in n:
		var conn: PackedInt64Array = nav_.astar.get_point_connections(nav_.free_cells[k])
		for j in mini(conn.size(), ROUTE_DEG):
			var m = int(slot[int(conn[j])])
			nbr[k * ROUTE_DEG + j] = m
			wt[k * ROUTE_DEG + j] = pos[k].distance_to(pos[m])
	var rt = {"n": n, "first": pos[0], "last": pos[n - 1], "slot": slot, "pos": pos, "nbr": nbr, "w": wt, "fields": {}, "pending": {}, "order": [], "tasks": [], "mutex": Mutex.new()}
	p_arena.set_meta("net_routes", rt)
	return rt


## Worker thread: route lengths from every cell to cell `goal` (label-correcting, first in first out).
static func _field_job(rt: Dictionary, goal: int) -> void:
	var n: int = rt.n
	var nbr: PackedInt32Array = rt.nbr
	var wt: PackedFloat32Array = rt.w
	var dist := PackedFloat32Array()
	dist.resize(n)
	dist.fill(1e9)
	var queued := PackedByteArray()
	queued.resize(n)
	var ring := PackedInt32Array()
	ring.resize(n + 1)
	var head := 0
	var tail := 1
	ring[0] = goal
	dist[goal] = 0.0
	queued[goal] = 1
	while head != tail:
		var i = ring[head]
		head = (head + 1) % (n + 1)
		queued[i] = 0
		var di = dist[i]
		var base = i * ROUTE_DEG
		for j in ROUTE_DEG:
			var m = nbr[base + j]
			if m < 0:
				break
			var nd = di + wt[base + j]
			if nd < dist[m] - 0.0001:
				dist[m] = nd
				if queued[m] == 0:
					queued[m] = 1
					ring[tail] = m
					tail = (tail + 1) % (n + 1)
	var mx: Mutex = rt.mutex
	mx.lock()
	rt.fields[goal] = dist
	rt.order.append(goal)
	rt.pending.erase(goal)
	if rt.order.size() > ROUTE_FIELDS:
		rt.fields.erase(rt.order.pop_front())
	mx.unlock()


## Route hint q from a to b (arena-local): [the next point to fly to, the route's length], or [] while the
## field for b's cell is still being worked out and there is no older one to go by. In one cell, or with no
## route, that is b itself and the straight distance (as tools/dogfight_rl/env.py Bank.route()).
func _hint(q: int, a: Vector3, b: Vector3) -> Array:
	var rt: Dictionary = _rt
	if rt.is_empty():
		return []
	var nav_ = arena.nav
	var ia = nav_.nearest(a)
	var ib = nav_.nearest(b)
	if ia == ib or not rt.slot.has(ia) or not rt.slot.has(ib):
		return [b, a.distance_to(b)]
	var sa: int = rt.slot[ia]
	var sb: int = rt.slot[ib]
	var mx: Mutex = rt.mutex
	mx.lock()
	var f = rt.fields.get(sb)
	# (A moving opponent changes cell several times a second: a new field is asked for at most every 0.4 s,
	# and the last one serves meanwhile.)
	if f == null and not rt.pending.has(sb) and rt.pending.size() < 6 and (_hint_f[q] == null or arena.clock - float(_hint_ask[q]) >= 0.4 or q == 1 or q == 2):
		_hint_ask[q] = arena.clock
		rt.pending[sb] = true
		var tasks: Array = rt.tasks
		for k in range(tasks.size() - 1, -1, -1):          # (finished jobs are handed back to the pool)
			if WorkerThreadPool.is_task_completed(tasks[k]):
				WorkerThreadPool.wait_for_task_completion(tasks[k])
				tasks.remove_at(k)
		tasks.append(WorkerThreadPool.add_task(_field_job.bind(rt, sb)))
	mx.unlock()
	if f == null:
		f = _hint_f[q]          # the field of the goal's cell a moment ago: still about the right way
		if f == null:
			return []
	else:
		_hint_f[q] = f
	var field: PackedFloat32Array = f
	if field[sa] > 1e8 or field[sa] <= 0.0:
		return [b, a.distance_to(b)]
	var nbr: PackedInt32Array = rt.nbr
	var wt: PackedFloat32Array = rt.w
	var best_c := 1e18
	var base = sa * ROUTE_DEG
	for j in ROUTE_DEG:
		var m = nbr[base + j]
		if m < 0:
			break
		best_c = minf(best_c, wt[base + j] + field[m])
	if best_c > 1e8:
		return [b, a.distance_to(b)]
	# A grid is full of equally short ways on: the hint is the middle of every next point within 5 cm of the best
	# (so it does not flip between them on rounding, here or in the simulator).
	var mid := Vector3.ZERO
	var cnt := 0
	var pos: PackedVector3Array = rt.pos
	for j in ROUTE_DEG:
		var m = nbr[base + j]
		if m < 0:
			break
		if wt[base + j] + field[m] <= best_c + 0.05:
			mid += pos[m]
			cnt += 1
	return [mid / cnt, field[sa], pos[sa]]


# =============================================================================
# The fallback navigator (every network, every venue)
# =============================================================================

## A patch over the networks, not something they learned: when a net has had no contact for a while and is
## not getting any closer (it hovers, circles a room, will not go where the opponent is), this hand-written
## navigator takes the sticks and flies the venue's route graph (the cached distance fields, no A*) to the
## opponent: first to where it was last seen, and once that place has been reached or NAV_TRUE seconds have
## passed, to where it really is, so nobody can simply hide and no room is out of an AI pilot's reach. The
## network gets the sticks back as soon as the opponent is in sight (or within arm's reach), eased in over a few
## decisions; and it is not interrupted in the first place while the opponent is within NAV_NEAR metres by the route. The network's inputs are built every decision either way, so it resumes with a current
## view and its own memory. Slower to kick in and slower in flight for handicapped pilots.
## `nav_assist = false` switches it off. Returns true if the navigator flew this decision.
const NAV_NEAR := 5.0
const NAV_WAIT := 6.0             # seconds out of sight without getting 2 m closer before it steps in
const NAV_TRUE := 10.0            # seconds it flies to the last sighting before it homes on the real position
const NAV_SPEED := 5.5

func _assist(step: float) -> bool:
	if test_hider:
		return _hide()
	if not nav_assist or _rt == null or (_rt as Dictionary).is_empty():
		return false
	var t = target
	if t == null or not is_instance_valid(t) or not arena.fighting():
		_nav_on = false
		return false
	var here: Vector3 = global_position - origin
	var tp: Vector3 = t.pos() - origin
	var d = here.distance_to(tp)
	var near = d < NAV_NEAR
	if near and not los:
		# Close as the crow flies is not close if there is a floor or a wall between: by the route, then.
		var rr: Array = _hint(3, here, tp)
		near = rr.is_empty() or float(rr[1]) < NAV_NEAR + 3.0
	if _nav_on and not los and d > 2.5:
		near = false          # once in charge it goes all the way: until the opponent is in sight, or right there
	if los or near:
		if _nav_on:
			_nav_on = false
			_nav_blend = 4
		_nc_t = 0.0 if los else minf(_nc_t, NAV_WAIT * 0.5 * (1.0 + _handicap))
		_nc_best = d
		return false
	if not _nav_on:
		_nc_t += step
		if d < _nc_best - 2.0:          # still closing in by itself: leave it be
			_nc_best = d
			_nc_t = 0.0
		if _nc_t < NAV_WAIT * (1.0 + _handicap):
			return false
		_nav_on = true
		_nav_t = 0.0
		_nav_at_last = false
		nav_n += 1
	_nav_t += step
	nav_s += step
	if here.distance_to(last_seen) < 3.0:
		_nav_at_last = true
	var goal: Vector3 = tp if (_nav_at_last or _nav_t > NAV_TRUE * (1.0 + _handicap)) else last_seen
	_fly_to(goal, NAV_SPEED / (1.0 + 0.4 * _handicap))
	return true


## Sticks for "fly the route to `goal` (arena-local) at about `speed`": towards the route's next point,
## turned to face the way it is going, off anything the range fan sees close by.
func _fly_to(goal: Vector3, speed: float) -> void:
	var here: Vector3 = global_position - origin
	var nxt: Vector3 = goal
	var r: Array = _hint(3, here, goal)
	if not r.is_empty():
		nxt = r[0]
	var to: Vector3 = nxt - here
	var hb := Basis(Vector3.UP, yaw)
	var gen = int(net.n_in) == N_GEN
	var n_lv = 16 if gen else 12
	var push := Vector3.ZERO
	var room := 10.0
	for i in n_lv:
		var dist = _ray_d[i] if gen else (1.0 - obs[34 + i]) * RAY_RANGE
		room = minf(room, dist)
		if dist < 1.3:
			var az = TAU * i / n_lv
			push -= (hb.x * sin(az) - hb.z * cos(az)) * (1.3 - dist) * 2.5
	# Slower where it is tight (a doorway, a stair well), and never faster than it can stop for the goal.
	var want: Vector3 = to / maxf(to.length(), 0.001) * minf(speed * clampf(room / 2.5, 0.4, 1.0), 0.5 + here.distance_to(goal)) + push
	if r.size() > 2:
		# Stay on the line from this cell's route point to the next (a shaft or a stair well is only as wide as
		# the line through it): pull towards the nearest point of that line, and do not climb or drop until on it.
		var a: Vector3 = r[2]
		var ab: Vector3 = nxt - a
		var q: Vector3 = a + ab * clampf((here - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var off: Vector3 = q - here
		want += off * 2.0
		if absf(ab.y) > 0.5 and Vector2(off.x, off.z).length() > 0.35:
			want.y = off.y * 2.0
	var up_d = _ray_d[40] if gen else (1.0 - obs[58]) * RAY_RANGE
	var down_d = _ray_d[41] if gen else (1.0 - obs[59]) * RAY_RANGE
	want.y += maxf(1.0 - down_d, 0.0) * 3.0 - maxf(0.7 - up_d, 0.0) * 3.0
	# Never asked to go faster than the place allows, however many corrections add up.
	var lim = maxf(speed * clampf(room / 2.5, 0.25, 1.0), 1.0)
	var flat := Vector2(want.x, want.z)
	if flat.length() > lim:
		flat = flat.normalized() * lim
	want = Vector3(flat.x, clampf(want.y, -2.5, 2.5), flat.y)
	var e: Vector3 = want - vel
	act[0] = clampf(-e.dot(hb.z) * 0.3, -1.0, 1.0)
	act[1] = clampf(e.dot(hb.x) * 0.3, -1.0, 1.0)
	act[3] = clampf(e.y * 0.6, -1.0, 1.0)
	act[2] = 0.0
	if lean < 0.75:
		# Knocked about: level out first (the angle mode does that with the sticks let go).
		act[0] = 0.0
		act[1] = 0.0
		act[3] = clampf(act[3], -0.2, 0.3)
	elif Vector2(to.x, to.z).length() > 0.6:
		act[2] = clampf(wrapf(atan2(-to.x, -to.z) - yaw, -PI, PI) * 1.5, -1.0, 1.0)
	act[4] = 0.0
	act[5] = 0.0


## Tests only (`test_hider`): no network at all. It flies to the search point furthest from the opponent's
## launch and sits there without firing: the opponent nobody finds unless they go and look.
func _hide() -> bool:
	if _hide_at == null:
		var pts = search_points(arena)
		var from: Vector3 = (target.pos() - origin) if (target != null and is_instance_valid(target)) else Vector3.ZERO
		var best := Vector3.ZERO
		for p in pts:
			if _hide_at == null or p.distance_to(from) > best.distance_to(from):
				best = p
				_hide_at = p
	_fly_to(_hide_at, NAV_SPEED)
	return true


## Sixteen points spread through the venue's free space (farthest-point sampling over the nav grid's free
## cells, the same in the game and in the simulator's export): the pilot remembers how long ago it had a
## clear line to each, which is its memory of where it has already looked.
static func search_points(p_arena) -> PackedVector3Array:
	var key = str(p_arena.get("venue")) if p_arena.get("venue") != null else "gym"
	if _search_pts.has(key):
		return _search_pts[key]
	var cells := PackedVector3Array()
	for i in p_arena.nav.free_cells:
		cells.append(p_arena.nav.centre_i(i))
	var out_pts := PackedVector3Array()
	if cells.is_empty():
		_search_pts[key] = out_pts
		return out_pts
	var mid := Vector3.ZERO
	for c in cells:
		mid += c
	mid /= cells.size()
	var far := PackedFloat32Array()
	far.resize(cells.size())
	var pick := 0
	for i in cells.size():
		far[i] = INF
		if cells[i].distance_squared_to(mid) < cells[pick].distance_squared_to(mid):
			pick = i
	for k in N_SEARCH:
		out_pts.append(cells[pick])
		var best := 0
		for i in cells.size():
			far[i] = minf(far[i], cells[i].distance_squared_to(cells[pick]))
			if far[i] > far[best]:
				best = i
		pick = best
	_search_pts[key] = out_pts
	return out_pts


## Remembers where a hit came from (a pilot sees the hit marker's direction).
func _on_hurt(amount: float, from, point: Vector3) -> void:
	super._on_hurt(amount, from, point)
	if from != null and is_instance_valid(from):
		var d: Vector3 = from.pos() - global_position
		if d.length() > 0.01:
			hit_dir = d.normalized()
			hit_t = 0.0


func _on_relaunch(at: Vector3, p_yaw: float) -> void:
	if random_heading and _rng.randf() < 0.5:
		p_yaw = _rng.randf_range(-PI, PI)
	super._on_relaunch(at, p_yaw)
	last_seen_v = Vector3.ZERO
	hit_dir = Vector3.ZERO
	hit_t = 99.0
	round_t = 0.0
	sector_t.fill(99.0)
	_search_t.fill(99.0)
	_routes = []
	_route_n = fid          # (so pilots do not all refresh their routes in the same frame)
	_hear_n = Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn())
	_hint_f = [null, null, null, null]
	_nav_on = false
	_nav_blend = 0
	_nc_t = 0.0
	_nc_best = 1e9
	_hide_at = null
	zlat = Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0))
	_aim_err = Vector3.ZERO
	_t_shot_at = -99.0
	for i in 6:
		act[i] = 0.0
	cool = 0.0
	unseen_t = 0.0
	_tick_n = 0
	_fresh = true
	if body != null:
		_sticks()


## Tests (tools/dogfight_rl/parity.py): everything the simulator needs to rebuild this observation itself.
func _raw_state() -> Dictionary:
	var v3 = func(v: Vector3): return [v.x, v.y, v.z]
	var b: Basis = body.global_transform.basis
	var d = {"p": v3.call(global_position - origin), "v": v3.call(vel), "w": v3.call(body.angular_velocity), "bx": v3.call(b.x), "by": v3.call(b.y), "bz": v3.call(b.z),
		"mt": body.motor_thrust, "cam": body.cam_pitch_add, "aim": body.aim_held, "cool": cool, "bloom": bloom, "recent": recent_damage, "hp": hp, "max_hp": max_hp,
		"last_seen": v3.call(last_seen), "last_seen_v": v3.call(last_seen_v), "hit_dir": v3.call(hit_dir), "hit_t": hit_t, "round_t": round_t,
		"sector_t": Array(sector_t), "search_t": Array(_search_t), "heat": float(get("heat")) if get("heat") != null else 0.0, "overheated": bool(get("overheated")) if get("overheated") != null else false,
		"stun": stun, "pk": _raw_pickups(), "fx": [float(fx.get("rapid", 0.0)), float(fx.get("triple", 0.0)), float(fx.get("turbo", 0.0)), float(fx.get("mini", 0.0))], "shield": shield, "zlat": [zlat.x, zlat.y], "t_aim": _t_aim_now, "t_fired": _t_fired_now, "hear_n": v3.call(_hear_n), "hear_on": hearing, "hint_valid": _hint_valid.duplicate(),
		"hint_goal": [v3.call(_hint_goal[0]), v3.call(_hint_goal[1]), v3.call(_hint_goal[2])], "rof": float(_base.gun_rate_of_fire), "unseen_t": unseen_t, "time_left": arena.time_left, "arm": arena.hazard_a, "los": los, "has_target": false}
	var t = target
	if t != null and is_instance_valid(t) and t.get("body") != null:
		var tb: Basis = t.body.global_transform.basis
		d.merge({"has_target": true, "tp": v3.call(t.pos() - origin), "tv": v3.call(t.vel), "tbx": v3.call(tb.x), "tby": v3.call(tb.y), "tbz": v3.call(tb.z),
			"tcam": t.body.cam_pitch_add, "thp": t.hp, "tmax_hp": t.max_hp, "tshield": t.shield, "tstun": t.stun, "toverheated": bool(t.get("overheated")) if t.get("overheated") != null else false,
			"tfx": [float(t.fx.get("rapid", 0.0)), float(t.fx.get("triple", 0.0)), float(t.fx.get("turbo", 0.0)), float(t.fx.get("mini", 0.0))]}, true)
	return d


func _raw_pickups() -> Array:
	var out_p = []
	if arena.pickups != null and is_instance_valid(arena.pickups):
		for sp in arena.pickups.spots:
			out_p.append([sp.pos.x, sp.pos.y, sp.pos.z, int(PICKUP_KINDS.get(str(sp.kind), 6)), 1 if sp.live else 0])
	return out_p
