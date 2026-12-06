extends RefCounted
## All the tuning for procedural hoop trails in one place: difficulty from
## distance, hoop size / spacing / turns, the per-segment time budget, the
## crystal multiplier, and the craft's flight envelope, computed from the
## drone's own exported tuning (drone.gd), not guessed.
##
## Static functions only, so the worker thread can use them too.

# --- Placement -----------------------------------------------------------------

const SEED := 0x4007         # same seed every run = trails always in the same places
const CELL := 300.0          # one trail candidate per CELL x CELL metres
const CELL_MARGIN := 40.0
const KEEP_CHANCE := 0.8     # chance a cell gets a trail at all
const SPAWN_CLEAR := 135.0   # no hoop closer than this (x/z) to the spawn pad
const SKY_Y := 380.0         # generator rays start here (sky city is above)
const HOLE_Y := -99.0        # below this is the cave layer: not a trail
const MAX_AGL := 32.0        # never more than this above the ground below a hoop

## Hand-placed content to keep clear of (x, z, radius), in world metres.
## Spawn pad / missions / features/indoor, the exploration landmarks, the
## campaign relay towers. Cabin sites are checked at runtime as well, and
## every hoop / hoop-to-hoop line is checked against the building footprints
## (features/indoor + cabins) and the river water (trail_gen.gd,
## features/terrain/terrain_query.gd).
const AVOID := [
	Vector3(-13, 43, 140),     # spawn pad, NPCs, meadow loop, valley run, house/barn/silo
	Vector3(143, -28, 62),     # missions: Treeline Slalom on the east slope (and its pines)
	Vector3(-215, -275, 60),     # radio tower
	Vector3(375, -125, 60),    # crashed saucer
	Vector3(-500, 250, 50),    # cave mouth
	Vector3(-750, -375, 60),   # elder tree
	Vector3(750, -875, 50),    # lighthouse
	Vector3(216, -147, 30),    # relay towers
	Vector3(-190, -470, 30),
	Vector3(-430, 330, 30),
	Vector3(560, 420, 30),
	Vector3(75, 20, 25),       # hive: Sinkhole shaft
	Vector3(-300, -80, 25),    # hive: West Rift shaft
]
const CABIN_CLEAR := 45.0    # no hoop this close to a cabin site

# --- Difficulty ----------------------------------------------------------------

const D_START := 150.0       # distance from spawn where difficulty starts rising
const D_MAX := 1300.0        # ... and where it maxes out (about the edge of fully-upgraded video signal range)

static func difficulty(dist_from_spawn: float) -> float:
	return clampf((dist_from_spawn - D_START) / (D_MAX - D_START), 0.0, 1.0)

static func stars(d: float) -> int:
	return clampi(1 + int(d * 5.0), 1, 5)

static func stars_text(d: float) -> String:
	var s = stars(d)
	return "★".repeat(s) + "☆".repeat(5 - s)

## Hoop radius: generous near spawn, tight far out. 1.15 m is the race
## course's "Hard" gate size: fine for a 9 cm whoop with a skilled pilot.
const RADIUS_EASY := 2.8
const RADIUS_HARD := 1.15
static func hoop_radius(d: float) -> float:
	return lerpf(RADIUS_EASY, RADIUS_HARD, pow(d, 0.85))

static func hoop_count(d: float, roll: float) -> int:
	return clampi(5 + roundi(4.0 * d) + int(roll * 3.99), 5, 12)

## Horizontal spacing range between hoops (m).
static func spacing_min(d: float) -> float:
	return lerpf(18.0, 24.0, d)
static func spacing_max(d: float) -> float:
	return lerpf(32.0, 48.0, d)

## Max heading change at one hoop (radians).
static func max_turn(d: float) -> float:
	return deg_to_rad(lerpf(32.0, 80.0, d))

## Sustained climbs must stay gentle (rise / horizontal run).
static func max_climb_grade(d: float) -> float:
	return lerpf(0.18, 0.34, d)
## Dives can be steep: falling is cheap for a whoop.
static func max_dive_grade(d: float) -> float:
	return lerpf(0.45, 1.0, d)

## Height of a hoop centre above the ground under it, by style.
## Returns [min, max] metres above ground (before ring / segment clearance).
static func agl_range(d: float, style: int) -> Vector2:
	match style:
		0: return Vector2(1.4, 2.4)                          # skimming / valley floor
		1: return Vector2(3.0, lerpf(7.0, 9.0, d))            # normal
		_: return Vector2(lerpf(7.0, 9.0, d), lerpf(10.0, 16.0, d))  # high: over the treetops

## Chance a hoop is low (dive) / high.
static func low_chance(d: float) -> float:
	return lerpf(0.2, 0.45, d)
static func high_chance(d: float) -> float:
	return lerpf(0.2, 0.3, d)

# --- Time budget ---------------------------------------------------------------
# budget(segment) = base + length / v_use + turn_k * turn_angle
#   v_use = min(v_ref(d), FEASIBLE_FRACTION * v_envelope(grade))
# v_envelope is the craft's max steady speed along that slope at half battery,
# so a budget never asks for more than 80% of what the drone can do there.

const BUDGET_BATTERY := 0.5  # power cell fraction the envelope assumes
const FEASIBLE_FRACTION := 0.8

static func ref_speed(d: float) -> float:
	return lerpf(4.0, 7.0, d)
static func base_allowance(d: float) -> float:
	return lerpf(2.0, 1.2, d)
static func turn_allowance_per_rad(d: float) -> float:
	return lerpf(1.0, 0.75, d)

## env: Dictionary from envelope(). Returns seconds.
static func segment_budget(d: float, a: Vector3, b: Vector3, prev, env: Dictionary) -> float:
	var delta = b - a
	var horiz = Vector2(delta.x, delta.z).length()
	var grade = delta.y / maxf(horiz, 0.5)
	var v_env = envelope_speed(env, grade)
	var v_use = minf(ref_speed(d), FEASIBLE_FRACTION * v_env)
	var turn = 0.0
	if prev != null:
		var din = (a - prev).normalized()
		var dout = delta.normalized()
		turn = acos(clampf(din.dot(dout), -1.0, 1.0))
	var t = base_allowance(d) + delta.length() / v_use + turn_allowance_per_rad(d) * turn
	return snappedf(t, 0.1)

# --- Reward --------------------------------------------------------------------

static func multiplier(d: float) -> float:
	return snappedf(lerpf(1.0, 5.0, d), 0.1)

static func completion_bonus(d: float) -> int:
	return roundi(lerpf(5.0, 30.0, d))

## Finishing a trail you have already finished pays this instead of the
## completion bonus (like the race courses' small repeat base).
static func repeat_bonus(d: float) -> int:
	return roundi(lerpf(1.0, 4.0, d))

static func payout(seconds_saved: float, d: float) -> int:
	return roundi(maxf(seconds_saved, 0.0) * multiplier(d))

## Pay for a finish. First finish: every second saved x multiplier + the
## completion bonus. After that only seconds saved beyond your best
## (best_saved) pay, plus repeat_bonus(d), so a trail pays its full value
## once and re-flying it is not a farm. best_saved < 0 = never finished.
## Returns [seconds paid for, earned, bonus].
static func run_pay(seconds_saved: float, d: float, best_saved: float) -> Array:
	if best_saved < 0.0:
		return [seconds_saved, payout(seconds_saved, d), completion_bonus(d)]
	var gain = maxf(seconds_saved - best_saved, 0.0)
	return [gain, payout(gain, d), repeat_bonus(d)]

# --- Flight envelope -----------------------------------------------------------

## Default tuning (drone.gd's exports), used when there's no drone.
const DEFAULT_TUNING := {
	"thrust_to_weight": 1.5, "quadratic_drag": 0.082, "linear_drag": 0.25,
	"angle_max_tilt_deg": 50.0, "fall_drag_scale": 0.25, "power_sag_at_empty": 0.2,
	"gravity": 9.8,
}

static func tuning_from(drone) -> Dictionary:
	var t = DEFAULT_TUNING.duplicate()
	if drone != null:
		for k in t:
			var v = drone.get(k)
			if v != null:
				t[k] = float(v)
	return t

## Max steady speed (m/s) along a straight path of the given grade
## (rise / run): thrust (limited by thrust_to_weight with battery sag and by
## the angle-mode tilt limit) must hold gravity plus drag (linear + quadratic,
## falling drag scaled by fall_drag_scale) - the same force model as drone.gd.
static func max_speed_on_grade(tuning: Dictionary, grade: float, battery := BUDGET_BATTERY) -> float:
	var g = tuning.gravity
	var tw = tuning.thrust_to_weight * (1.0 - (1.0 - battery) * tuning.power_sag_at_empty)
	var tmax = tw * g
	var tan_tilt = tan(deg_to_rad(tuning.angle_max_tilt_deg))
	var gam = atan(grade)
	var lo = 0.0
	var hi = 60.0
	for i in 40:
		var v = (lo + hi) * 0.5
		var drag = (tuning.linear_drag + tuning.quadratic_drag * v) * v
		var dx = drag * cos(gam)
		var dy = drag * sin(gam)
		if dy < 0.0:
			dy *= tuning.fall_drag_scale
		var ty = g + dy      # thrust needed upward
		var ok = ty > 0.0 and dx * dx + ty * ty <= tmax * tmax and dx / ty <= tan_tilt
		if ok:
			lo = v
		else:
			hi = v
	return lo

## Table of max speed by grade, -1.0 .. +1.0 in steps of 0.05.
static func envelope(tuning: Dictionary, battery := BUDGET_BATTERY) -> Dictionary:
	var table = PackedFloat32Array()
	for i in 41:
		table.append(max_speed_on_grade(tuning, -1.0 + i * 0.05, battery))
	var tw = tuning.thrust_to_weight * (1.0 - (1.0 - battery) * tuning.power_sag_at_empty)
	var g = tuning.gravity
	return {
		"table": table,
		"battery": battery,
		"top_speed": max_speed_on_grade(tuning, 0.0, battery),
		"max_climb_rate": max_speed_on_grade(tuning, 1000.0, battery),  # straight up
		"max_lateral_accel": minf(sqrt(maxf(tw * tw - 1.0, 0.0)) * g, g * tan(deg_to_rad(tuning.angle_max_tilt_deg))),
	}

static func envelope_speed(env: Dictionary, grade: float) -> float:
	var x = (clampf(grade, -1.0, 1.0) + 1.0) / 0.05
	var i = clampi(int(x), 0, 39)
	var f = clampf(x - i, 0.0, 1.0)
	return lerpf(env.table[i], env.table[i + 1], f)

# --- Names ---------------------------------------------------------------------

const NAME_A := ["Swallow", "Kestrel", "Comet", "Willow", "Bramble", "Ember", "Thistle",
	"Falcon", "Pixie", "Zephyr", "Hornet", "Firefly", "Magpie", "Sparrow", "Wisp", "Nettle",
	"Gale", "Snitch", "Moth", "Heron"]
const NAME_B := ["Run", "Weave", "Dash", "Loop", "Slalom", "Gauntlet", "Trail", "Sprint",
	"Chase", "Dive", "Scramble", "Line"]

static func trail_name(h: int) -> String:
	return "%s %s" % [NAME_A[h % NAME_A.size()], NAME_B[(h / NAME_A.size()) % NAME_B.size()]]
