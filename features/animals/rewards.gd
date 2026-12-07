extends RefCounted
## Every wildlife reward in one place (for the economy pass).
## Crystals are paid straight into drone.inventory["crystals"] (no pickup to
## chase over the river); power goes through drone.add_power().
## The older interactions (flock, ducks) still drop crystal pickups through
## world.add_crystal_to_world(), as before.

# --- First sighting of a species (field guide entry) -----------------------
const NEW_SPECIES_CRYSTALS := 5

# --- Repeats ----------------------------------------------------------------
## An interaction pays in full the first time per save; afterwards this
## fraction (rounded, min 1 crystal), and not again for the same interaction
## within REPEAT_COOLDOWN seconds.
const REPEAT_MULT := 0.4
const REPEAT_COOLDOWN := 90.0

# --- Raptors ----------------------------------------------------------------
const EAGLE_WING_CRYSTALS := 25      # stayed on a bald eagle's wing (EAGLE_WING_SECONDS)
const EAGLE_WING_POWER := 15.0
const OSPREY_WING_CRYSTALS := 20     # stayed on an osprey's wing
const OSPREY_WING_POWER := 15.0
const OSPREY_CATCH_CRYSTALS := 15    # watched an osprey catch a fish up close
const OSPREY_CATCH_POWER := 10.0

# --- Salmon -----------------------------------------------------------------
const SALMON_RUN_CRYSTALS := 10      # flew low past a leaping salmon
const SALMON_RUN_POWER := 10.0

# --- Roosevelt elk ----------------------------------------------------------
const ELK_PHOTO_CRYSTALS := 30       # hovered 3 s at 10-25 m without spooking them
const ELK_PHOTO_POWER := 10.0
const ELK_BUGLE_CRYSTALS := 0        # heard a bull bugle up close (field guide only)

# --- Wild turkeys -----------------------------------------------------------
const TURKEY_FLIGHT_CRYSTALS := 5    # buzzed a flock until one flutter-flew
const TURKEY_FLIGHT_POWER := 5.0

# --- Black bear -------------------------------------------------------------
const BEAR_RESPECT_CRYSTALS := 15    # it stood up and you backed off unswatted
const BEAR_RESPECT_POWER := 0.0

# --- Older interactions (amounts unchanged, moved here) ---------------------
const FLOCK_LEAD_POWER := 20.0
const DUCKLING_HOME_POWER := 10.0
const DUCK_FAMILY_POWER := 20.0
const DUCK_FAMILY_CRYSTALS_MIN := 30
const DUCK_FAMILY_CRYSTALS_MAX := 60

# --- Hidden one-offs (field_guide.gd SECRETS) --------------------------------
const TURKEY_FRIEND_CRYSTALS := 10   # hovered calmly by a flock until a hen adopted you
const BEAR_FISHING_CRYSTALS := 20    # watched the bear catch a salmon
const ROOF_CAT_CRYSTALS := 10        # the roof cat slow-blinked at you
const WHITE_STAG_CRYSTALS := 25      # held still near the white stag
const DUCHESS_LICK_CRYSTALS := 8     # hovered at Duchess's nose

## interaction id -> [crystals, power] for the field-guide award path.
const TABLE := {
	"eagle_wing": [EAGLE_WING_CRYSTALS, EAGLE_WING_POWER],
	"osprey_wing": [OSPREY_WING_CRYSTALS, OSPREY_WING_POWER],
	"osprey_catch": [OSPREY_CATCH_CRYSTALS, OSPREY_CATCH_POWER],
	"salmon_run": [SALMON_RUN_CRYSTALS, SALMON_RUN_POWER],
	"elk_photo": [ELK_PHOTO_CRYSTALS, ELK_PHOTO_POWER],
	"elk_bugle": [ELK_BUGLE_CRYSTALS, 0.0],
	"turkey_flight": [TURKEY_FLIGHT_CRYSTALS, TURKEY_FLIGHT_POWER],
	"bear_respect": [BEAR_RESPECT_CRYSTALS, BEAR_RESPECT_POWER],
	"turkey_friend": [TURKEY_FRIEND_CRYSTALS, 5.0],
	"bear_fishing": [BEAR_FISHING_CRYSTALS, 0.0],
	"roof_cat": [ROOF_CAT_CRYSTALS, 0.0],
	"white_stag": [WHITE_STAG_CRYSTALS, 10.0],
	"duchess_lick": [DUCHESS_LICK_CRYSTALS, 5.0],
}
