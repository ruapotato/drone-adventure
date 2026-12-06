extends RefCounted
## Shared region constants: the terrain builder
## (features/terrain/build_umpqua_surface.gd) carves the canyon's 3D rock from
## these, and the region scripts place their content against the same numbers.

# --- North Umpqua Canyon: 3D rock carved into / added onto the heightfield ---
## Rock Bridge: a natural arch over the inner gorge. Torus in the x-y plane
## (axis along z), stretched along z, cut flat below CUT_Y (the ends sink
## into the lower walls).
const ARCH_C := Vector3(-186.0, -25.0, -2250.0)
const ARCH_R := 30.0           # major radius
const ARCH_T := 5.0            # minor radius (rock thickness)
const ARCH_ZSTRETCH := 1.6     # bridge is this much wider along the canyon
const ARCH_CUT_Y := -30.0
## The Narrows roof: a slab of basalt spanning the slot, making a dark tunnel
## over the river. Box: centre and half extents.
const ROOF_C := Vector3(-276.0, 10.0, -2445.0)
const ROOF_HALF := Vector3(30.0, 30.0, 40.0)
## Grotto behind the lower Toketee fall: an ellipsoid carved into the west
## wall above FLOOR_Y (the gravel ledge stays).
const GROTTO_C := Vector3(-253.0, -38.0, -2100.0)
const GROTTO_R := Vector3(9.0, 8.0, 11.0)
const GROTTO_FLOOR_Y := -45.4

# --- Regions -------------------------------------------------------------------
## Centre and radius used for streaming (content is built inside BUILD_RANGE
## of the centre and hidden beyond HIDE_RANGE).
const REGIONS := {
	"canyon": {"name": "North Umpqua Canyon", "centre": Vector3(-200, 0, -2250), "mask": "canyon",
		"relays": ["little_river", "canyon_mouth", "rimrock", "narrows"]},
	"coast": {"name": "Coast Range", "centre": Vector3(-3100, 0, 150), "mask": "coast",
		"relays": ["calapooya", "elkhead", "coast_fork", "windy_summit"]},
}
const BUILD_RANGE := 1700.0
const HIDE_RANGE := 2300.0

## Landmarks: discovery banner + DISCOVER_REWARD once. y = NAN: on the ground.
const DISCOVER_REWARD := 50
const LANDMARKS := [
	{"id": "toketee_falls", "region": "canyon", "name": "Toketee Falls", "pos": Vector3(-250, -20, -2100), "radius": 45.0,
		"hint": "A two-tier fall over columnar basalt. Something glints in the grotto behind the lower curtain."},
	{"id": "rock_bridge", "region": "canyon", "name": "Rock Bridge", "pos": Vector3(-186, 0, -2250), "radius": 45.0,
		"hint": "A natural basalt arch over the inner gorge. Thread it low, or land on top."},
	{"id": "the_narrows", "region": "canyon", "name": "The Narrows", "pos": Vector3(-276, -30, -2445), "radius": 50.0,
		"hint": "The gorge pinches to a 15 m slot, roofed over for 80 m. Something alien glows inside."},
	{"id": "windy_summit", "region": "coast", "name": "Windy Summit", "pos": Vector3(-3216, NAN, 12), "radius": 45.0,
		"hint": "340 m above the valley floor and right in the Pacific wind. Fly low on the lee side."},
	{"id": "spar_landing", "region": "coast", "name": "Spar Tree Landing", "pos": Vector3(-2896, NAN, 180), "radius": 45.0,
		"hint": "An old logging landing: a spar pole with its guy lines still rigged. Thread the cables."},
	{"id": "fog_saddle", "region": "coast", "name": "Fog Saddle", "pos": Vector3(-3304, NAN, -300), "radius": 60.0,
		"hint": "Marine fog pours over this gap in the ridge most days. Watch your heading inside."},
]

## Collectibles: 8 per region, RELIC_VALUE each, SET_BONUS for all 8.
## "abs": y is absolute; otherwise the relic floats RELIC_AGL above the ground.
const RELIC_VALUE := 40
const SET_BONUS := 200
const RELIC_AGL := 1.2
const RELICS := {
	"canyon": {"name": "Obsidian Shard", "plural": "obsidian shards", "color": Color(0.55, 0.3, 1.0), "list": [
		{"pos": Vector3(-256, -44.0, -2100), "abs": true},     # grotto behind the lower fall
		{"pos": Vector3(-186, 11.8, -2250), "abs": true},      # on top of the Rock Bridge
		{"pos": Vector3(-283, -44.2, -2448), "abs": true},     # Narrows ledge, under the roof
		{"pos": Vector3(-142, 0, -2250)},                      # east bench by the arch
		{"pos": Vector3(-74, 0, -1560)},                       # canyon mouth gravel bar
		{"pos": Vector3(-282, 0, -2100)},                      # rim above Toketee Falls
		{"pos": Vector3(-124, 0, -1800)},                      # Watson Falls bench
		{"pos": Vector3(-246, 0, -3000)},                      # north end gravel bar
	]},
	"coast": {"name": "Survey Benchmark", "plural": "survey benchmarks", "color": Color(1.0, 0.75, 0.3), "list": [
		{"pos": Vector3(-3208, 0, 20)},      # summit
		{"pos": Vector3(-3304, 0, -300)},    # fog saddle
		{"pos": Vector3(-3308, 0, -540)},    # north peak
		{"pos": Vector3(-3064, 0, 416)},     # south crest peak
		{"pos": Vector3(-3256, 0, 1116)},    # far south peak
		{"pos": Vector3(-2636, 0, -756)},    # eastern spur peak
		{"pos": Vector3(-3172, 0, 800)},     # bottom of the Ridgeline dive
		{"pos": Vector3(-2884, 0, 196)},     # spar landing, by the log deck
	]},
}

## Hive outposts: 3 nodes (hive_node.gd) and a warden (region_warden.gd).
## Node "dir" points from the cavity into the wall the node grows on.
const NODE_REWARD := 3        # crystals dropped per node ...
const NODE_VALUE := 40        # ... worth this each (120 per node)
const WARDEN_REWARD := 6
const WARDEN_VALUE := 100     # 600 for a warden
const OUTPOSTS := {
	"narrows_nest": {"region": "canyon", "name": "Narrows Nest", "warden": Vector3(-276, -33, -2445),
		"color": Color(0.6, 0.35, 1.0), "perk": "mist_condenser",
		"nodes": [
			{"pos": Vector3(-268, -36, -2420), "dir": Vector3(1, 0, 0)},
			{"pos": Vector3(-276, -35, -2445), "dir": Vector3(-1, 0, 0)},
			{"pos": Vector3(-282, -36, -2470), "dir": Vector3(1, 0, 0)},
		]},
	"slash_nest": {"region": "coast", "name": "Slash Nest", "warden": Vector3(-3380, NAN, 344),
		"color": Color(1.0, 0.55, 0.15), "perk": "storm_vane",
		"nodes": [
			{"pos": Vector3(-3362, NAN, 356), "dir": Vector3(0, -1, 0)},
			{"pos": Vector3(-3398, NAN, 360), "dir": Vector3(0, -1, 0)},
			{"pos": Vector3(-3382, NAN, 320), "dir": Vector3(0, -1, 0)},
		]},
}

## Region perks (warden drops). Applied to public drone / weather fields.
const PERKS := {
	"mist_condenser": {"name": "Mist Condenser", "desc": "+30% in-flight recharge",
		"field": "power_gain", "op": "mul", "value": 1.3},
	"storm_vane": {"name": "Storm Vane", "desc": "Coast Range gusts push you 45% less, all wind 15% less",
		"weather_coupling": 0.85, "region_wind": 0.55},
}

## Signature hoop lines. Pay = difficulty x seconds under par (+ finish bonus)
## on the first finish; repeats pay only for beating your best (hoop_rules.gd).
const RUNS := {
	"canyon_run": {"region": "canyon", "name": "North Umpqua Canyon Run", "difficulty": 4.0, "radius": 2.0,
		"speed": 7.0, "bonus": 60, "hoops": "CANYON_HOOPS"},
	"coast_run": {"region": "coast", "name": "Ridgeline Run", "difficulty": 4.5, "radius": 2.4,
		"speed": 7.0, "bonus": 70, "hoops": "COAST_HOOPS"},
}

## Waterfalls: lip -> foot, sheet width.
const WATERFALLS := [
	{"name": "Toketee upper", "top": Vector3(-276.5, 79.0, -2100), "bottom": Vector3(-270.5, 3.5, -2100), "width": 7.0},
	{"name": "Toketee lower", "top": Vector3(-248.5, -4.0, -2100), "bottom": Vector3(-243.0, -45.6, -2100), "width": 9.0},
	{"name": "Watson Falls", "top": Vector3(-133.5, 95.0, -1800), "bottom": Vector3(-126.0, 27.0, -1800), "width": 5.0},
]
## White water: foam and boulders on the river (x, z, length along the flow).
const RAPIDS := [
	Vector3(-77, -1650, 40), Vector3(-144, -1950, 45), Vector3(-262, -2405, 30),
	Vector3(-305, -2545, 40), Vector3(-362, -2700, 40), Vector3(-263, -2950, 45),
]
## Fog banks over the coast saddles: centre (y = NAN: ridge height) and size.
const FOG_BANKS := [
	{"pos": Vector3(-3304, NAN, -300), "size": Vector3(260, 34, 220)},
	{"pos": Vector3(-3150, NAN, 680), "size": Vector3(240, 30, 200)},
	{"pos": Vector3(-3240, NAN, -620), "size": Vector3(300, 30, 200)},
]
## Coast Range wind (on top of features/weather): prevailing from the west.
const COAST_WIND_FROM := 265.0     # compass degrees the wind comes from
const COAST_WIND_BASE := 2.0       # m/s anywhere in the range ...
const COAST_WIND_RIDGE := 3.5      # ... plus this much on the crests (ground y >= +250)
const COAST_WIND_TOTAL_MAX := 8.0  # weather + region wind is capped here (the whoop tops out at ~10 m/s)

const CANYON_HOOPS := [
	Vector3(-64.7, -39.5, -1588.9),
	Vector3(-65.4, -37.9, -1621.0),
	Vector3(-80.7, -36.8, -1649.1),
	Vector3(-79.5, -36.5, -1680.8),
	Vector3(-92.4, -37.1, -1709.5),
	Vector3(-87.7, -38.4, -1740.3),
	Vector3(-97.4, -40.0, -1769.9),
	Vector3(-90.1, -41.5, -1800.1),
	Vector3(-99.8, -42.4, -1829.6),
	Vector3(-97.1, -42.4, -1861.0),
	Vector3(-114.3, -41.6, -1888.5),
	Vector3(-121.8, -40.2, -1922.0),
	Vector3(-147.7, -38.6, -1947.7),
	Vector3(-162.9, -37.2, -1982.4),
	Vector3(-191.0, -36.5, -2007.7),
	Vector3(-203.2, -36.7, -2041.9),
	Vector3(-224.1, -37.7, -2068.7),
	Vector3(-222.3, -39.3, -2100.1),
	Vector3(-225.8, -40.9, -2131.3),
	Vector3(-203.0, -42.1, -2158.0),
	Vector3(-193.1, -42.5, -2191.6),
	Vector3(-178.6, -42.1, -2219.9),
	Vector3(-191.0, -32, -2249.0),
	Vector3(-194.5, -39.2, -2281.6),
	Vector3(-215.9, -37.7, -2308.2),
	Vector3(-224.8, -36.7, -2341.9),
	Vector3(-244.4, -36.5, -2370.0),
	Vector3(-259.3, -38, -2400.0),
	Vector3(-271.3, -38, -2430.0),
	Vector3(-280.4, -38, -2460.0),
	Vector3(-288.1, -38, -2490.0),
	Vector3(-296.9, -42.4, -2520.0),
	Vector3(-309.0, -42.3, -2550.0),
	Vector3(-323.1, -41.4, -2582.1),
	Vector3(-349.6, -39.9, -2607.9),
]
const COAST_HOOPS := [
	Vector3(-3314.0, 292.3, -640.0),
	Vector3(-3313.3, 293.6, -606.7),
	Vector3(-3312.7, 296.9, -573.3),
	Vector3(-3308.0, 300.2, -540.0),
	Vector3(-3304.5, 297.7, -510.0),
	Vector3(-3309.0, 293.4, -480.0),
	Vector3(-3309.5, 295.5, -450.0),
	Vector3(-3314.0, 294.8, -420.0),
	Vector3(-3312.5, 291.4, -390.0),
	Vector3(-3311.0, 285.5, -360.0),
	Vector3(-3309.5, 277.6, -330.0),
	Vector3(-3304.0, 273.5, -300.0),
	Vector3(-3300.5, 280.3, -270.0),
	Vector3(-3301.0, 281.0, -240.0),
	Vector3(-3293.5, 290.6, -210.0),
	Vector3(-3290.0, 299.3, -180.0),
	Vector3(-3276.0, 293.4, -150.0),
	Vector3(-3274.0, 291.3, -120.0),
	Vector3(-3256.0, 292.3, -90.0),
	Vector3(-3250.0, 298.9, -60.0),
	Vector3(-3229.0, 296.7, -24.0),
	Vector3(-3216.0, 300.0, 12.0),
	Vector3(-3203.5, 295.6, 39.0),
	Vector3(-3187.0, 289.7, 66.0),
	Vector3(-3166.5, 292.3, 93.0),
	Vector3(-3146.0, 299.3, 120.0),
	Vector3(-3127.0, 294.6, 150.0),
	Vector3(-3108.0, 291.0, 180.0),
	Vector3(-3101.0, 290.7, 210.0),
	Vector3(-3090.0, 290.0, 240.0),
	Vector3(-3076.0, 292.7, 270.0),
	Vector3(-3074.0, 292.4, 300.0),
	Vector3(-3068.0, 292.8, 330.0),
	Vector3(-3066.0, 293.5, 360.0),
	Vector3(-3065.3, 298.3, 390.0),
	Vector3(-3064.7, 299.4, 420.0),
	Vector3(-3064.0, 294.0, 450.0),
	Vector3(-3069.3, 282.8, 486.7),
	Vector3(-3070.7, 268.1, 523.3),
	Vector3(-3080.0, 252.9, 560.0),
	Vector3(-3082.0, 244.2, 590.0),
	Vector3(-3100.0, 235.4, 620.0),
	Vector3(-3110.0, 223.0, 650.0),
	Vector3(-3129.0, 189.4, 685.0),
	Vector3(-3148.0, 149.3, 720.0),
	Vector3(-3159.0, 95.4, 755.0),
	Vector3(-3170, 26.0, 790),
]


static func run_hoops(list_name: String) -> Array:
	return CANYON_HOOPS if list_name == "CANYON_HOOPS" else COAST_HOOPS
