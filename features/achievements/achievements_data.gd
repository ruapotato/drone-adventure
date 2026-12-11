extends RefCounted
## The achievement table. No logic: achievements.gd (the manager) reads it,
## achievements_page.gd draws it, steam_bridge.gd mirrors it to Steam and
## export_steam_docs.gd turns it into docs/STEAM_ACHIEVEMENTS.md and
## docs/steam_achievements.vdf.
##
## "id" is the Steam API name: it is typed into Steamworks once and must
## NEVER change after release (rename the title or description instead).
##
## Each entry unlocks one of two ways:
##   "stat" + "goal"   when the saved stat reaches the goal (drawn with a
##                     progress bar);
##   "event"           when the manager is told event(name) (a hook in the
##                     owning feature, or a save flag the manager polls).
## "hidden": shown as "???" until unlocked (also tick "Hidden" in Steamworks).
## "icon": a hint for whoever draws the 256 x 256 Steam icons; the in-game
## page shows a coloured category badge instead.

## cat id -> [name, badge letters, colour]
const CATEGORIES := {
	"shoot": ["Shooting", "SH", Color("#ff7a59")],
	"tools": ["Tools", "TL", Color("#6fe0d0")],
	"fly": ["Flying", "FL", Color("#5ec8ff")],
	"story": ["Story", "ST", Color("#ffd24d")],
	"boss": ["Showdowns", "VS", Color("#ff5c8a")],
	"hive": ["The Hive", "HV", Color("#b47cff")],
	"candy": ["Candy City", "CC", Color("#ff8ad1")],
	"town": ["Town", "TN", Color("#7fe3a0")],
	"animals": ["Animals", "AN", Color("#c9a26b")],
	"wilds": ["Back Country", "BC", Color("#8fbf5a")],
	"jobs": ["Hoops & Missions", "HM", Color("#ffb347")],
	"arena": ["Dogfight Arena", "DF", Color("#ffcf5a")],
	"parts": ["Parts", "PT", Color("#9fd0e8")],
	"training": ["Training", "TR", Color("#e0e0e0")],
	"silly": ["Silly", ":P", Color("#f5f07a")],
}

## Saved numbers (drone.inventory["achievements"]["stats"]).
##   "steam": true   define it in Steamworks (INT) - the bridge pushes it.
##   "max": true     a best-ever value, not a running total.
## The rest are mirrors of progress other features already save (the
## manager re-reads them every poll); they only exist to draw progress bars.
const STATS := {
	"HIP_HITS": {"name": "Hits without aim mode", "steam": true},
	"AIM_HITS": {"name": "Hits in aim mode", "steam": true},
	"UFO_KILLS": {"name": "UFOs shot down", "steam": true},
	"DISTANCE_M": {"name": "Metres flown", "steam": true},
	"TOP_SPEED_KMH": {"name": "Top speed (km/h)", "steam": true, "max": true},
	"ACRO_SECONDS": {"name": "Seconds flown in acro mode", "steam": true},
	"DROWNINGS": {"name": "Times drowned in the river", "steam": true},
	"WINDOWS_BROKEN": {"name": "Windows broken", "steam": true},
	"CANDY_BROKEN": {"name": "Candy props broken", "steam": true},
	"RELAYS": {"name": "Relays restored"},
	"POST_DONE": {"name": "Post-game challenges done"},
	"RESCUED": {"name": "Captives rescued"},
	"HIVE_FINDS": {"name": "Hive finds"},
	"SIGNAL_LOCKS": {"name": "Signal locks passed", "max": true},
	"GLONK_JOBS": {"name": "Glonk research jobs done"},
	"WANTED_STARS": {"name": "Most wanted stars", "max": true},
	"HOOP_TRAILS": {"name": "Hoop trails finished"},
	"DELIVERIES": {"name": "Deliveries made"},
	"PAINTED": {"name": "Different things painted", "steam": true},
	"WILDS_FINDS": {"name": "Back-country oddities found"},
	"TOWN_ODDITIES": {"name": "Sutherlin oddities found"},
	"CANDY_FINDS": {"name": "Candy City finds"},
	"JINX_RACE_LOSSES": {"name": "Relay Dash attempts lost since the last win"},
	"ARENA_KOS": {"name": "Arena knockouts", "steam": true},
	"ARENA_STARS": {"name": "Ladder stars earned", "max": true},
	"ARENA_VENUES": {"name": "Arena venues won in", "max": true},
}

const LIST := [
	# --- Shooting --------------------------------------------------------------------
	{"id": "HIP_SHOT_1", "cat": "shoot", "title": "Hip Shot", "icon": "holster",
		"desc": "Hit 25 targets without aim mode.", "stat": "HIP_HITS", "goal": 25},
	{"id": "HIP_SHOT_2", "cat": "shoot", "title": "From the Hip", "icon": "holster_silver",
		"desc": "Hit 150 targets without aim mode.", "stat": "HIP_HITS", "goal": 150},
	{"id": "HIP_SHOT_3", "cat": "shoot", "title": "Spray and Pray, Ph.D.", "icon": "holster_gold",
		"desc": "Hit 500 targets without aim mode. Aiming is for people with time.", "stat": "HIP_HITS", "goal": 500},
	{"id": "SHARPSHOOTER_1", "cat": "shoot", "title": "Sharpshooter", "icon": "crosshair",
		"desc": "Hit 25 targets in aim mode.", "stat": "AIM_HITS", "goal": 25},
	{"id": "SHARPSHOOTER_2", "cat": "shoot", "title": "Steady Thumbs", "icon": "crosshair_silver",
		"desc": "Hit 150 targets in aim mode.", "stat": "AIM_HITS", "goal": 150},
	{"id": "SHARPSHOOTER_3", "cat": "shoot", "title": "Dead-Eye Whoop", "icon": "crosshair_gold",
		"desc": "Hit 500 targets in aim mode.", "stat": "AIM_HITS", "goal": 500},
	{"id": "LONG_SHOT", "cat": "shoot", "title": "Long Shot", "icon": "scope",
		"desc": "Hit a target from more than 40 metres away.", "event": "long_shot"},
	{"id": "UFO_KILL_1", "cat": "shoot", "title": "Close Encounter", "icon": "ufo_smoke",
		"desc": "Shoot down a UFO.", "stat": "UFO_KILLS", "goal": 1},
	{"id": "UFO_KILL_25", "cat": "shoot", "title": "Saucer Sweeper", "icon": "ufo_pile",
		"desc": "Shoot down 25 UFOs.", "stat": "UFO_KILLS", "goal": 25},
	{"id": "UFO_STREAK", "cat": "shoot", "title": "Three of a Kind", "icon": "ufo_three",
		"desc": "Shoot down three UFOs within 20 seconds.", "event": "ufo_streak"},

	# --- Tools (the claw, the paint launcher, the shock pulse, the darts) ---------------
	{"id": "CLAW_FIRST", "cat": "tools", "title": "Finders Grabbers", "icon": "claw_open",
		"desc": "Grab something with the grabber claw.", "event": "claw_grab"},
	{"id": "CLAW_CARRY", "cat": "tools", "title": "Airmail", "icon": "claw_parcel",
		"desc": "Carry something 300 metres on the claw without letting go.", "event": "claw_carry_far"},
	{"id": "CLAW_HANG", "cat": "tools", "title": "Hanging Around", "icon": "hook_battery",
		"desc": "Hang from the hook for 10 seconds and let the cell recharge.", "event": "claw_hang"},
	{"id": "CLAW_LEAD", "cat": "tools", "title": "Walkies", "icon": "leash",
		"desc": "Lead an animal 150 metres on the line.", "event": "claw_lead"},
	{"id": "CLAW_COW", "cat": "tools", "title": "Classic Abduction", "icon": "cow_bubble", "hidden": true,
		"desc": "Lift a cow with the Anti-Grav Grapple. The UFOs make it look easy.", "event": "claw_cow"},
	{"id": "PAINT_25", "cat": "tools", "title": "Abstract Expressionist", "icon": "paint_splats",
		"desc": "Paint 25 different things.", "stat": "PAINTED", "goal": 25},
	{"id": "PAINT_BOSS", "cat": "tools", "title": "Hold Still, It's Art", "icon": "paint_boss",
		"desc": "Land a paintball on a boss in the middle of a showdown.", "event": "paint_boss"},
	{"id": "SHOCK_FIRST", "cat": "tools", "title": "Static Cling", "icon": "shock_ring",
		"desc": "Fire the Shock Pulse.", "event": "shock_pulse"},
	{"id": "SHOCK_TRIPLE", "cat": "tools", "title": "Group Discount", "icon": "shock_three",
		"desc": "Stun three things with one Shock Pulse.", "event": "shock_triple"},
	{"id": "DARTS_FIRST", "cat": "tools", "title": "Fire and Forget", "icon": "dart_trail",
		"desc": "Hit something with a Homing Dart. You did not even aim.", "event": "dart_hit"},

	# --- Flying ----------------------------------------------------------------------
	{"id": "DISTANCE_1KM", "cat": "fly", "title": "The First Kilometre", "icon": "odometer",
		"desc": "Fly one kilometre. On a 9 cm drone, that is a road trip.", "stat": "DISTANCE_M", "goal": 1000},
	{"id": "DISTANCE_MARATHON", "cat": "fly", "title": "Whoop Marathon", "icon": "medal_ribbon",
		"desc": "Fly 42.195 kilometres.", "stat": "DISTANCE_M", "goal": 42195},
	{"id": "TOP_SPEED", "cat": "fly", "title": "Tiny Rocket", "icon": "speedometer",
		"desc": "Reach 54 km/h. Gravity is allowed to help.", "stat": "TOP_SPEED_KMH", "goal": 54},
	{"id": "PERFECT_LANDING", "cat": "fly", "title": "Butter", "icon": "landing_pad",
		"desc": "Touch down upright, slower than 1 m/s, after a proper flight.", "event": "perfect_landing"},
	{"id": "LAND_MOTHERSHIP", "cat": "fly", "title": "Permission to Come Aboard", "icon": "mothership_deck", "hidden": true,
		"desc": "Land on the Mothership.", "event": "land_mothership"},
	{"id": "HOUSE_FLYTHROUGH", "cat": "fly", "title": "Just Passing Through", "icon": "house_arrow",
		"desc": "Fly into a house through one opening and out through another.", "event": "house_flythrough"},
	{"id": "COVERED_BRIDGE", "cat": "fly", "title": "Thread the Needle", "icon": "covered_bridge",
		"desc": "Fly the Rochester Covered Bridge from portal to portal.", "event": "covered_bridge"},
	{"id": "ACRO_TIME", "cat": "fly", "title": "No Training Wheels", "icon": "flip",
		"desc": "Spend 10 minutes in the air in acro mode.", "stat": "ACRO_SECONDS", "goal": 600},

	# --- Campaign and story ----------------------------------------------------------
	{"id": "ACT_1", "cat": "story", "title": "Act I: Signal", "icon": "antenna",
		"desc": "Finish the first act of the story.", "event": "act_1"},
	{"id": "ACT_2", "cat": "story", "title": "Act II: Underground", "icon": "cave",
		"desc": "Finish the second act of the story.", "event": "act_2"},
	{"id": "ACT_3", "cat": "story", "title": "Act III: Sky", "icon": "cloud_city",
		"desc": "Finish the third act of the story.", "event": "act_3"},
	{"id": "FIRST_RELAY", "cat": "story", "title": "Back on the Air", "icon": "relay_tower",
		"desc": "Restore a relay tower.", "stat": "RELAYS", "goal": 1},
	{"id": "CLOUD_MAST", "cat": "story", "title": "Head in the Clouds", "icon": "floating_mast",
		"desc": "Restore the Cloud Mast relay.", "event": "cloud_mast"},
	{"id": "ALL_RELAYS", "cat": "story", "title": "Every Light in the Valley", "icon": "relay_map",
		"desc": "Restore all 15 relays.", "stat": "RELAYS", "goal": 15},
	{"id": "MOTHERSHIP_DOWN", "cat": "story", "title": "No Parking", "icon": "mothership_crash",
		"desc": "Ground the harvester Mothership.", "event": "mothership_down"},
	{"id": "QUEEN_DOWN", "cat": "story", "title": "Long Live Nobody", "icon": "crown_cracked", "hidden": true,
		"desc": "Defeat the Hive Queen.", "event": "queen_down"},
	{"id": "THE_END", "cat": "story", "title": "Pilot Day", "icon": "fireworks", "hidden": true,
		"desc": "See the ending. Everybody is home.", "event": "the_end"},
	{"id": "POSTGAME_ALL", "cat": "story", "title": "Encore", "icon": "statue",
		"desc": "Complete all 5 post-game challenges.", "stat": "POST_DONE", "goal": 5},

	# --- Showdowns (features/bosses) --------------------------------------------------
	{"id": "BOSS_RIVAL_RACE", "cat": "boss", "title": "Try to Keep Up", "icon": "pennant_pink",
		"desc": "Beat Jinx in the Relay Dash.", "event": "boss_rival_race"},
	{"id": "BOSS_CHOPPER", "cat": "boss", "title": "Slow Tuesday", "icon": "helicopter_parked",
		"desc": "Run Sky Hog One, the sheriff's helicopter, out of fuel.", "event": "boss_chopper"},
	{"id": "BOSS_RIVAL_DUEL", "cat": "boss", "title": "Mast Appeal", "icon": "whoops_crossed",
		"desc": "Win the duel with Jinx for the Cloud Mast.", "event": "boss_rival_duel"},
	{"id": "BOSS_GUMBERT", "cat": "boss", "title": "Out of Order", "icon": "gumball_machine",
		"desc": "Pop Gumbert, the self-refilling gumball machine. He says sorry.", "event": "boss_confection"},
	{"id": "BOSS_HAROLD", "cat": "boss", "title": "Thorn in His Side", "icon": "bigfoot_wave",
		"desc": "Make friends with Harold of the West Hollow woods.", "event": "boss_bigfoot"},
	{"id": "BOSS_RIVAL_FINAL", "cat": "boss", "title": "Last Lap", "icon": "checkered_flag",
		"desc": "Beat Jinx to the Sinkhole, lap and fight.", "event": "boss_rival_final"},
	{"id": "JINX_FIRST_TRY", "cat": "boss", "title": "Beginner's Luck", "icon": "pennant_one",
		"desc": "Win Jinx's Relay Dash on the first try. Missed it? Any rematch at her ring is a fresh first try.", "event": "jinx_first_try"},
	{"id": "BOSS_FLAWLESS", "cat": "boss", "title": "Not a Scratch", "icon": "whoop_sparkle",
		"desc": "Win a showdown fight without taking a single hit.", "event": "boss_flawless"},
	{"id": "HAROLD_GENTLE", "cat": "boss", "title": "He Bruises Like a Peach", "icon": "bigfoot_heart", "hidden": true,
		"desc": "Befriend Harold without hitting him with a single round.", "event": "harold_gentle"},
	{"id": "GUMBERT_BUBBLE", "cat": "boss", "title": "Return to Sender", "icon": "gum_bubble", "hidden": true,
		"desc": "Carry one of Gumbert's gum bubbles back into his glass with the claw.", "event": "gumbert_bubble"},

	# --- The hive ----------------------------------------------------------------------
	{"id": "RESCUE_1", "cat": "hive", "title": "Search and Rescue", "icon": "open_cage",
		"desc": "Free a captive from the hive.", "stat": "RESCUED", "goal": 1},
	{"id": "RESCUE_ALL", "cat": "hive", "title": "Nobody Left Behind", "icon": "family",
		"desc": "Free all 8 captives. Yes, the cows count.", "stat": "RESCUED", "goal": 8},
	{"id": "HIVE_FINDS_ALL", "cat": "hive", "title": "Curator of the Hive", "icon": "museum",
		"desc": "Discover all 20 finds in the hive.", "stat": "HIVE_FINDS", "goal": 20},
	{"id": "SIGNAL_LOCK_1", "cat": "hive", "title": "Knock Knock", "icon": "membrane",
		"desc": "Pass a signal lock into Hive City.", "stat": "SIGNAL_LOCKS", "goal": 1},
	{"id": "SIGNAL_LOCKS_ALL", "cat": "hive", "title": "Five Bars Underground", "icon": "signal_bars",
		"desc": "Pass all three signal locks, down to the Queen's Throne.", "stat": "SIGNAL_LOCKS", "goal": 3},

	# --- The Candy City ----------------------------------------------------------------
	{"id": "RIVAL_GUS", "cat": "candy", "title": "Wake Up, Gus", "icon": "gummy_green",
		"desc": "Beat Gummi Gus on the Plaza Lap.", "event": "rival_gus"},
	{"id": "RIVAL_PROBE7", "cat": "candy", "title": "31.4 Percent", "icon": "lolli_pink",
		"desc": "Beat Lolli Probe 7. It had calculated your odds.", "event": "rival_probe7"},
	{"id": "RIVAL_SOUR", "cat": "candy", "title": "Sweet Victory", "icon": "gummy_yellow",
		"desc": "Beat Sour Patch.", "event": "rival_sour"},
	{"id": "RIVAL_FIZZ", "cat": "candy", "title": "Tenure Denied", "icon": "lolli_blue",
		"desc": "Beat Professor Fizz, the fastest thing on Gumdrop Speedway.", "event": "rival_fizz"},
	{"id": "JAWBREAKER", "cat": "candy", "title": "Fifty Licks", "icon": "jawbreaker", "hidden": true,
		"desc": "Crack open the Great Jawbreaker.", "event": "jawbreaker"},
	{"id": "CANDY_SMASH", "cat": "candy", "title": "Sugar Rush", "icon": "lollipop_broken",
		"desc": "Break 100 candy props.", "stat": "CANDY_BROKEN", "goal": 100},
	{"id": "GLONK_JOBS_ALL", "cat": "candy", "title": "Honorary Glonk, First Class", "icon": "glonk_diploma",
		"desc": "Finish all 5 Glonk research jobs.", "stat": "GLONK_JOBS", "goal": 5},
	{"id": "CLOAK", "cat": "candy", "title": "Sugar-Coated", "icon": "cloak",
		"desc": "Buy the Sugar-Coat Cloak.", "event": "cloak"},
	{"id": "CANDY_FIND_1", "cat": "candy", "title": "Free Sample", "icon": "candy_one",
		"desc": "Discover a find in the Candy City.", "stat": "CANDY_FINDS", "goal": 1},
	{"id": "CANDY_FIND_90", "cat": "candy", "title": "Sweet Tooth", "icon": "candy_jar",
		"desc": "Discover 90 finds in the Candy City.", "stat": "CANDY_FINDS", "goal": 90},
	{"id": "CANDY_FIND_ALL", "cat": "candy", "title": "Kid in a Candy City", "icon": "candy_crown",
		"desc": "Discover all 184 finds in the Candy City.", "stat": "CANDY_FINDS", "goal": 184},

	# --- Town --------------------------------------------------------------------------
	{"id": "WANTED_1", "cat": "town", "title": "Public Nuisance", "icon": "star_one",
		"desc": "Earn a sheriff's star.", "stat": "WANTED_STARS", "goal": 1},
	{"id": "WANTED_5", "cat": "town", "title": "Most Wanted Whoop", "icon": "star_five",
		"desc": "Reach five stars. They sent the helicopter. For you.", "stat": "WANTED_STARS", "goal": 5},
	{"id": "ESCAPE_SHERIFF", "cat": "town", "title": "Nothing to See Here", "icon": "sheriff_hat",
		"desc": "Lose the sheriff and let the heat die down.", "event": "escape_sheriff"},
	{"id": "MET_SALUTE_KID", "cat": "town", "title": "At Ease, Cadet", "icon": "salute",
		"desc": "Get saluted by the kid who salutes drones.", "event": "met_salute_kid"},
	{"id": "MET_SLEEPWALKER", "cat": "town", "title": "Night Shift", "icon": "nightcap", "hidden": true,
		"desc": "Find the only soul out in Sutherlin after bedtime.", "event": "met_sleepwalker"},
	{"id": "MET_HAT_MAN", "cat": "town", "title": "Hold On to Your Hat", "icon": "flying_hat", "hidden": true,
		"desc": "Watch the hat man lose his hat. Again.", "event": "met_hat_man"},

	{"id": "TOWN_ODDITY_1", "cat": "town", "title": "Well, That's Odd", "icon": "magnifier",
		"desc": "Find a Sutherlin oddity.", "stat": "TOWN_ODDITIES", "goal": 1},
	{"id": "TOWN_ODDITY_100", "cat": "town", "title": "Nosy Neighbour", "icon": "binoculars",
		"desc": "Find 100 Sutherlin oddities.", "stat": "TOWN_ODDITIES", "goal": 100},
	{"id": "TOWN_ODDITY_ALL", "cat": "town", "title": "Keeping Sutherlin Weird", "icon": "town_key",
		"desc": "Find all 217 Sutherlin oddities.", "stat": "TOWN_ODDITIES", "goal": 217},
	{"id": "RADIO_TOWER", "cat": "town", "title": "Sutherlin Calling", "icon": "radio_tower",
		"desc": "Restore the Sutherlin Radio Tower.", "event": "radio_tower"},
	{"id": "TOWER_TOP", "cat": "town", "title": "Best View in Town", "icon": "tower_deck",
		"desc": "Reach the top deck of the Sutherlin Radio Tower.", "event": "tower_top"},
	{"id": "VEHICLE_RIDE", "cat": "town", "title": "Hitchhiker", "icon": "pickup_roof",
		"desc": "Land on a moving vehicle and ride along.", "event": "vehicle_ride"},

	# --- Animals -----------------------------------------------------------------------
	{"id": "TURKEY_MOB", "cat": "animals", "title": "Gobbled Up", "icon": "turkey_angry", "hidden": true,
		"desc": "Get mobbed by a flock of turkeys. You did start it.", "event": "turkey_mob"},
	{"id": "BEAR_SWAT", "cat": "animals", "title": "WHAP", "icon": "bear_paw", "hidden": true,
		"desc": "Get swatted by a black bear.", "event": "bear_swat"},
	{"id": "WHITE_STAG", "cat": "animals", "title": "The White Stag", "icon": "stag_white", "hidden": true,
		"desc": "Meet the white stag of the Umpqua.", "event": "white_stag"},
	{"id": "DUCHESS_LICK", "cat": "animals", "title": "Slightly Sticky", "icon": "cow_tongue", "hidden": true,
		"desc": "Get licked by Duchess the heifer.", "event": "duchess_lick"},
	{"id": "TURKEY_FRIEND", "cat": "animals", "title": "Birds of a Feather", "icon": "turkey_heart", "hidden": true,
		"desc": "Get adopted by a turkey hen.", "event": "turkey_friend"},

	# --- The back country (features/wilds) and the valley's events -------------------------
	{"id": "WILDS_FIND_1", "cat": "wilds", "title": "Off the Map", "icon": "trail_sign",
		"desc": "Find a back-country oddity.", "stat": "WILDS_FINDS", "goal": 1},
	{"id": "WILDS_FIND_100", "cat": "wilds", "title": "Trail Mix", "icon": "backpack",
		"desc": "Find 100 back-country oddities.", "stat": "WILDS_FINDS", "goal": 100},
	{"id": "WILDS_FIND_ALL", "cat": "wilds", "title": "Ranger Dale Would Like a Word", "icon": "ranger_hat",
		"desc": "Find all 212 back-country oddities.", "stat": "WILDS_FINDS", "goal": 212},
	{"id": "BALLOON_RIDE", "cat": "wilds", "title": "Flight Plan: Complete", "icon": "balloon_chair",
		"desc": "Take a ride on the balloon chair.", "event": "balloon_ride"},
	{"id": "BALLOONS_POPPED", "cat": "wilds", "title": "Party Pooper", "icon": "balloon_pop", "hidden": true,
		"desc": "Pop every balloon on the balloon chair. It is going nowhere.", "event": "balloons_popped"},
	{"id": "METEORS", "cat": "wilds", "title": "Still Warm", "icon": "meteor",
		"desc": "Collect five fallen meteors in a crystal meteor shower.", "event": "meteors"},

	# --- Hoops and missions --------------------------------------------------------------
	{"id": "HOOP_TRAIL_1", "cat": "jobs", "title": "Hoop Dreams", "icon": "hoop",
		"desc": "Finish a hoop trail.", "stat": "HOOP_TRAILS", "goal": 1},
	{"id": "DELIVERIES_10", "cat": "jobs", "title": "Special Delivery", "icon": "parcel",
		"desc": "Make 10 deliveries.", "stat": "DELIVERIES", "goal": 10},

	# --- Economy and parts ---------------------------------------------------------------
	{"id": "TIER4_PART", "cat": "parts", "title": "Top Shelf", "icon": "motor_gold",
		"desc": "Buy your first tier-4 part.", "event": "tier4_part"},
	{"id": "TIER4_BUILD", "cat": "parts", "title": "Endgame Build", "icon": "drone_gold",
		"desc": "Fly with tier-4 props, motors, battery, frame and shield at once.", "event": "tier4_build"},

	# --- Dogfight arena (features/dogfight; achievements.gd on_dogfight_result) -----------
	{"id": "ARENA_WIN", "cat": "arena", "title": "Gloves Off", "icon": "whoops_crossed_gold",
		"desc": "Win a dogfight in the arena.", "event": "arena_win"},
	{"id": "ARENA_FLAWLESS", "cat": "arena", "title": "Never Touched the Floor", "icon": "whoop_halo",
		"desc": "Win a ladder match without being knocked out once.", "event": "arena_flawless"},
	{"id": "ARENA_3STAR", "cat": "arena", "title": "Three-Star General", "icon": "three_stars",
		"desc": "Earn all three stars in a ladder match.", "event": "arena_3star"},
	{"id": "ARENA_SHARP", "cat": "arena", "title": "Every Pellet Counts", "icon": "pellet_bullseye",
		"desc": "Win a match with at least 40% of your rounds on target (20 rounds or more).", "event": "arena_sharp"},
	{"id": "ARENA_KOS_100", "cat": "arena", "title": "A Hundred Bedtimes", "icon": "whoop_asleep",
		"desc": "Knock out 100 whoops in the arena.", "stat": "ARENA_KOS", "goal": 100},
	{"id": "ARENA_VENUES", "cat": "arena", "title": "Away Games", "icon": "three_doors",
		"desc": "Win a match in the Gym, in Creaky Manor and in the Glow Pit.", "stat": "ARENA_VENUES", "goal": 3},
	{"id": "ARENA_CHAMPION", "cat": "arena", "title": "Name on the Trophy", "icon": "trophy",
		"desc": "Win all eight ladder matches and become club champion.", "event": "arena_champion"},
	{"id": "ARENA_ALL_STARS", "cat": "arena", "title": "Full Sky", "icon": "star_field",
		"desc": "Earn every star on the ladder.", "stat": "ARENA_STARS", "goal": 24},
	{"id": "ARENA_UNFAIR", "cat": "arena", "title": "Life Isn't", "icon": "scales_tipped",
		"desc": "Win a ladder match on Unfair.", "event": "arena_unfair"},
	{"id": "ARENA_ONLINE", "cat": "arena", "title": "Plus One", "icon": "two_whoops",
		"desc": "Finish an online dogfight with at least one other pilot.", "event": "arena_online"},
	{"id": "ARENA_ONLINE_WIN", "cat": "arena", "title": "Lobby Legend", "icon": "crown_wifi",
		"desc": "Win an online free-for-all against at least one other pilot.", "event": "arena_online_win"},

	# --- Training ------------------------------------------------------------------------
	{"id": "TRAINING_DONE", "cat": "training", "title": "Wings", "icon": "wings",
		"desc": "Complete flight training, or test out of it.", "event": "training_done"},

	# --- Silly ones ----------------------------------------------------------------------
	{"id": "CRYSTAL_TONGUE", "cat": "silly", "title": "Rude Rock", "icon": "crystal_tongue", "hidden": true,
		"desc": "Miss a crystal so often that it sticks its tongue out at you.", "event": "crystal_tongue"},
	{"id": "DROWN_10", "cat": "silly", "title": "Not Waterproof", "icon": "snorkel",
		"desc": "Drown in the river 10 times.", "stat": "DROWNINGS", "goal": 10},
	{"id": "WINDOWS_25", "cat": "silly", "title": "The Glazier's Best Customer", "icon": "broken_window",
		"desc": "Break 25 windows.", "stat": "WINDOWS_BROKEN", "goal": 25},
]

static var _by_id := {}
static var _by_event := {}
static var _by_stat := {}


static func _index() -> void:
	if not _by_id.is_empty():
		return
	for a in LIST:
		_by_id[a.id] = a
		if a.has("event"):
			if not _by_event.has(a.event):
				_by_event[a.event] = []
			_by_event[a.event].append(a.id)
		elif a.has("stat"):
			if not _by_stat.has(a.stat):
				_by_stat[a.stat] = []
			_by_stat[a.stat].append(a.id)


static func get_ach(id: String) -> Dictionary:
	_index()
	return _by_id.get(id, {})


static func for_event(name: String) -> Array:
	_index()
	return _by_event.get(name, [])


static func for_stat(name: String) -> Array:
	_index()
	return _by_stat.get(name, [])


static func steam_stats() -> Array:
	var out = []
	for s in STATS:
		if STATS[s].get("steam", false):
			out.append(s)
	return out
