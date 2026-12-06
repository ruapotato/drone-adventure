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
# gates: [dx, dz, height, radius]. Height is metres above the ground, or
# above the water where the gate is over the river (race_course.gd also
# keeps every gate's whole ring at least MIN_WATER_GAP above the water and
# off the terrain). Gate 0 is the start gate. With loop = true the race
# finishes by flying back through gate 0, otherwise at the last gate.
# Gates face along the course automatically. The comments give each gate's
# world (x, z).
#
# Laid out for the Umpqua surface (features/terrain): the river runs NNE-SSW
# 45-70 m west of the pad; the valley floor east of it is flat and dry, and
# the hills rise from ~120 m east. The farm buildings (features/indoor) sit
# at house (28, 62), barn (30, -12), silo (2, -24); every gate line stays
# clear of them (the Valley Run's gate 7 deliberately hops over the silo).
#
# medals: finish time (seconds) needed for silver / gold. Any finish = bronze.
#   Recomputed from each course's 3D path length (start -> gates -> finish)
#   at the same reference speeds the original courses were tuned to
#   (MEDAL_SPEEDS below: path length / medal time of the 2024 layouts), see
#   medal_times(). The numbers here are those results, rounded to 1 s.
# pay: base = every finish (and again for a new personal best),
#      silver / gold = one-time bonus the first time that medal is earned.
#      Bases are kept small (repeats ~13-15 crystals/min, docs/ECONOMY.md):
#      the medals are the real prize.
# trees: [dx, dz] - pine trees planted on the ground for the course.
const COURSES = [
	{
		"id": "meadow_loop",
		"name": "Meadow Loop",
		"difficulty": "Easy",
		"blurb": "Big gates over the south meadow, past the farmhouse. Learn the lines.",
		"loop": true,
		"medals": {"silver": 47.0, "gold": 36.0},  # 242 m
		"pay": {"base": 15, "silver": 60, "gold": 150},
		"gates": [
			[8.5, 44.8, 4.0, 2.6],   # (-5, 88)
			[5.5, 84.8, 4.2, 2.6],   # (-8, 128)
			[23.5, 118.8, 4.5, 2.6],   # (10, 162)
			[61.5, 121.8, 4.7, 2.6],   # (48, 165)
			[75.5, 84.8, 4.4, 2.6],   # (62, 128)
			[53.5, 51.8, 4.3, 2.6],   # (40, 95)
		],
		"trees": [],
	},
	{
		"id": "treeline_slalom",
		"name": "Treeline Slalom",
		"difficulty": "Medium",
		"blurb": "Low gates weaving up the east slope between the pines, and back down.",
		"loop": true,
		"medals": {"silver": 52.0, "gold": 40.0},  # 211 m
		"pay": {"base": 20, "silver": 120, "gold": 300},
		"gates": [
			[113.5, -63.2, 3.4, 1.7],   # (100, -20)
			[122.0, -74.8, 3.0, 1.6],   # (108.5, -31.6)
			[145.3, -74.0, 2.9, 1.6],   # (131.8, -30.8)
			[156.9, -94.2, 2.8, 1.6],   # (143.4, -51)
			[180.2, -93.4, 2.7, 1.6],   # (166.7, -50.2)
			[200.1, -88.5, 3.6, 1.6],   # (186.6, -45.3)
			[185.8, -69.0, 3.2, 1.6],   # (172.3, -25.8)
			[165.8, -55.6, 2.9, 1.6],   # (152.3, -12.4)
			[141.4, -50.1, 2.6, 1.6],   # (127.9, -6.9)
		],
		"trees": [
			[124.9, -69.5],   # (111.4, -26.3)
			[142.3, -79.2],   # (128.8, -36)
			[159.8, -88.9],   # (146.3, -45.7)
			[177.3, -98.7],   # (163.8, -55.5)
			[183.6, -73.0],   # (170.1, -29.8)
			[187.9, -65.1],   # (174.4, -21.9)
			[163.6, -59.6],   # (150.1, -16.4)
			[167.9, -51.7],   # (154.4, -8.5)
			[139.2, -54.0],   # (125.7, -10.8)
			[143.6, -46.2],   # (130.1, -3)
			[128.2, -86.2],   # (114.7, -43)
			[158.3, -73.2],   # (144.8, -30)
			[163.1, -105.6],   # (149.6, -62.4)
			[193.2, -92.6],   # (179.7, -49.4)
		],
	},
	{
		# id kept from the old "Ravine Run" so saved best times carry over.
		"id": "ravine_run",
		"name": "Valley Run",
		"difficulty": "Hard",
		"blurb": "Small gates. Skim the river upstream, climb out over the silo and dive for the line.",
		"loop": false,
		"medals": {"silver": 59.0, "gold": 44.0},  # 265 m
		"pay": {"base": 25, "silver": 200, "gold": 500},
		"gates": [
			[-13.5, -5.2, 3.0, 1.2],   # (-27, 38)
			[-38.5, -13.2, 2.2, 1.1],   # (-52, 30)
			[-68.5, -1.2, 3.4, 1.1],   # (-82, 42)
			[-55.5, -31.2, 3.3, 1.1],   # (-69, 12)
			[-42.5, -63.2, 3.3, 1.1],   # (-56, -20)
			[-28.5, -95.2, 3.6, 1.1],   # (-42, -52)
			[-1.5, -88.2, 6.8, 1.1],   # (-15, -45)
			[15.5, -67.2, 23.5, 1.1],   # (2, -24)
			[3.5, -28.2, 4.8, 1.2],   # (-10, 15)
		],
		"trees": [],
	},
]

## Reference speeds (m/s of 3D path) behind the medal times: the 2024
## courses' path length / medal time (meadow 258 m, 50 s / 38 s; slalom
## 209 m, 52 s / 40 s; ravine 207 m, 46 s / 34 s).
const MEDAL_SPEEDS = {
	"meadow_loop": {"silver": 5.17, "gold": 6.80},
	"treeline_slalom": {"silver": 4.02, "gold": 5.22},
	"ravine_run": {"silver": 4.50, "gold": 6.09},
}

## Medal times for a course whose 3D path is `path_len` metres long.
static func medal_times(course_id: String, path_len: float) -> Dictionary:
	var v = MEDAL_SPEEDS[course_id]
	return {"silver": roundf(path_len / v.silver), "gold": roundf(path_len / v.gold)}

## 3D length of a course through `centers` (closing the loop if it loops).
static func path_length(centers: Array, loop: bool) -> float:
	var l = 0.0
	for i in range(1, centers.size()):
		l += centers[i - 1].distance_to(centers[i])
	if loop and centers.size() > 1:
		l += centers[-1].distance_to(centers[0])
	return l

# --- Deliveries ---------------------------------------------------------------
# Drop-off points: [name, dx, dz, estimated ground y]. The ground comes from
# the terrain generator, then a raycast when the drone is near; the estimate
# is only a last-resort fallback.
const DROPOFFS = [
	# Every pad is on dry ground at least 8 m from the river (TerrainQuery);
	# the comments give world (x, z). Index order is saved, keep it.
	["the north ridge hut", 183.5, -163.2, -38.0],      # (170, -120) foot of the NE hills
	["the south meadow", 53.5, 144.8, -45.0],         # (40, 188)
	["the east field", 120.0, 80.0, -32.0],           # (106.5, 123.2)
	["the river lookout", -111.5, -68.2, -46.0],        # (-125, -25) across the river
	["the west slope", -140.0, 0.0, -46.0],           # (-153.5, 43.2) across the river
	["Bramble Hill", 228.5, -23.2, 10.0],              # (215, 20) the hill east of the pad
	["the willow bank", -36.5, 84.8, -46.0],          # (-50, 128) above the river bend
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
		"pay_mult": 1.6,
		"time_limit_factor": 1.6,
	},
}

# Pay = (PAY_BASE + PAY_PER_METRE * distance) * pay_mult * condition,
# times ON_TIME_MULT when delivered within par. Par = distance / PAR_SPEED + PAR_SLACK.
const PAY_BASE = 6.0
const PAY_PER_METRE = 0.15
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
