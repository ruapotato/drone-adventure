extends RefCounted
## Static data for the missions feature: race courses, delivery drop-offs
## and the job-giver NPCs. Everything is tuned here, not in the logic scripts.
##
## Positions: (dx, dz) are metres from ORIGIN (the spawn pad's x/z in
## world.tscn). Heights are never absolute: gates are given as metres above
## the ground, resolved at runtime from the terrain generator and re-snapped
## with physics rays once the drone is near (see race_course.gd), so a new
## terrain generator just moves them with the ground.

const ORIGIN = Vector3(-13.4749, 0.0, 43.1669)

# --- Race courses -------------------------------------------------------------
# gates: [dx, dz, height above ground, radius, (optional) height relative to
# the spawn node used only where there is no ground (a hole into the caves)].
# Gate 0 is the start gate. With loop = true the
# race finishes by flying back through gate 0, otherwise at the last gate.
# Gates face along the course automatically.
# medals: finish time (seconds) needed for silver / gold. Any finish = bronze.
# pay: base = every finish (and again for a new personal best),
#      silver / gold = one-time bonus the first time that medal is earned.
# trees: [dx, dz] - pine trees planted on the ground for the course.
const COURSES = [
	{
		"id": "meadow_loop",
		"name": "Meadow Loop",
		"difficulty": "Easy",
		"blurb": "Big gates over the south meadow. Learn the lines.",
		"loop": true,
		"medals": {"silver": 50.0, "gold": 38.0},
		"pay": {"base": 15, "silver": 60, "gold": 150},
		"gates": [
			[-30.0, 45.0, 4.0, 2.6],
			[-60.0, 75.0, 4.1, 2.6],
			[-95.0, 105.0, 4.5, 2.6],
			[-70.0, 135.0, 4.7, 2.6],
			[-30.0, 115.0, 4.4, 2.6],
			[-5.0, 80.0, 4.3, 2.6],
		],
		"trees": [],
	},
	{
		"id": "treeline_slalom",
		"name": "Treeline Slalom",
		"difficulty": "Medium",
		"blurb": "Low gates weaving up the north slope between the pines.",
		"loop": true,
		"medals": {"silver": 52.0, "gold": 40.0},
		"pay": {"base": 30, "silver": 120, "gold": 300},
		"gates": [
			[20.0, -62.0, 2.9, 1.7],
			[14.0, -75.0, 2.5, 1.6],
			[26.0, -95.0, 2.4, 1.6],
			[14.0, -115.0, 2.3, 1.6],
			[26.0, -135.0, 2.2, 1.6],
			[40.0, -150.0, 3.1, 1.6],
			[50.0, -128.0, 2.7, 1.6],
			[52.0, -104.0, 2.4, 1.6],
			[45.0, -80.0, 2.1, 1.6],
		],
		"trees": [
			[20.0, -75.0], [20.0, -95.0], [20.0, -115.0], [20.0, -135.0],
			[45.5, -128.0], [54.5, -128.0],
			[47.5, -104.0], [56.5, -104.0],
			[40.5, -80.0], [49.5, -80.0],
			[7.0, -86.0], [33.0, -106.0], [7.0, -126.0], [33.0, -146.0],
		],
	},
	{
		"id": "ravine_run",
		"name": "Ravine Run",
		"difficulty": "Hard",
		"blurb": "Small gates. Down into the ravine, out, up the tower and dive for the line.",
		"loop": false,
		"medals": {"silver": 46.0, "gold": 34.0},
		"pay": {"base": 50, "silver": 200, "gold": 500},
		"gates": [
			[-14.0, -2.0, 3.6, 1.2],
			[-14.0, -28.0, 5.3, 1.1],
			[-28.0, -45.0, 2.5, 1.1, -15.8],
			[-42.0, -47.0, 2.5, 1.1, -16.8],
			[-58.0, -38.0, 2.5, 1.1, -19.8],
			[-70.0, -29.0, 2.5, 1.1, -21.8],
			[-60.0, -12.0, 6.8, 1.1],
			[-32.0, -6.0, 23.5, 1.1],
			[-4.0, 10.0, 4.8, 1.2],
		],
		"trees": [],
	},
]

# --- Deliveries ---------------------------------------------------------------
# Drop-off points: [name, dx, dz, estimated ground y]. The ground comes from
# the terrain generator, then a raycast when the drone is near; the estimate
# is only a last-resort fallback.
const DROPOFFS = [
	["the north ridge hut", 30.0, -130.0, -31.0],
	["the south meadow", -80.0, 110.0, -27.0],
	["the east field", 120.0, 80.0, -38.0],
	["the ravine lookout", -84.0, -64.0, -45.0],
	["the west slope", -140.0, 0.0, -47.0],
	["Bramble Hill", 90.0, -110.0, -30.0],
	["the pond shore", 40.0, 62.0, -48.0],
]

# Kinds of delivery job. damage_threshold: package speed change (m/s in one
# physics step) it shrugs off; damage_per_ms: condition lost per m/s above it.
# time_limit_factor: fail when the clock passes par * this (0 = never fail).
const JOB_KINDS = {
	"parcel": {
		"title": "Parcel",
		"mass": 0.03,
		"color": Color(0.85, 0.6, 0.3),
		"size": 0.13,
		"damage_threshold": 4.5,
		"damage_per_ms": 0.08,
		"pay_mult": 1.0,
		"time_limit_factor": 0.0,
	},
	"fragile": {
		"title": "Medicine",
		"mass": 0.02,
		"color": Color(0.95, 0.95, 1.0),
		"size": 0.11,
		"damage_threshold": 3.0,
		"damage_per_ms": 0.15,
		"pay_mult": 2.0,
		"time_limit_factor": 1.6,
	},
}

# Pay = (PAY_BASE + PAY_PER_METRE * distance) * pay_mult * condition,
# times ON_TIME_MULT when delivered within par. Par = distance / PAR_SPEED + PAR_SLACK.
const PAY_BASE = 10.0
const PAY_PER_METRE = 0.3
const ON_TIME_MULT = 1.5
const PAR_SPEED = 4.5
const PAR_SLACK = 20.0

# --- Job givers ---------------------------------------------------------------
# [name, role, dx, dz (from the spawn node), greeting]. They stand on the
# spawn pad. role: "parcel" / "fragile" give delivery jobs, "race" is the
# race coach.
const GIVERS = [
	# Far enough off the pad that they don't loom over a drone sitting on it.
	["Kim", "parcel", -7.0, -7.5, "Kim's Parcels"],
	["Coach Ray", "race", 0.0, -10.0, "Race Coach"],
	["Doc Pell", "fragile", 7.0, -7.5, "Urgent Medicine"],
]
