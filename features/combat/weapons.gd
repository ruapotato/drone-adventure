extends RefCounted
## The drone's weapons and tools: one ordered list, who owns what, and the
## next / previous selection (actions weapon_next / weapon_prev, number keys
## 1-8). The selected one is drone.inventory["using"]; owning one is its key
## being in drone.inventory (the gun and the grabber claw are always owned).
##
## weapon_hud.gd draws the list, gun.gd fires whatever is selected.

const ORDER := ["gun", "claw", "paintball", "shock_pulse", "laser_gun", "land_making_gun", "weckingball", "homing_darts"]

## id -> [name, chip colour, what it does (one line), crosshair?]
const INFO := {
	"gun": ["Gun", Color(1.0, 0.7, 0.25), "Hold fire: airsoft rounds, six a second.", true],
	"claw": ["Grabber Claw", Color(0.75, 0.8, 0.9), "Fire to grab what you aim at (15 m). Fire again to let go.", true],
	"paintball": ["Paintball", Color(1.0, 0.35, 0.75), "Hold fire: lobbed paintballs. Harmless, messy.", true],
	"shock_pulse": ["Shock Pulse", Color(0.4, 0.85, 1.0), "Fire: a burst that stuns everything within 14 m. A mini UFO is stunned by one, destroyed by two. No aiming needed.", false],
	"laser_gun": ["Laser", Color(1.0, 0.25, 0.35), "Hold fire: a steady, dead-straight beam.", true],
	"land_making_gun": ["Land Gun", Color(0.35, 1.0, 0.4), "Fire: lobs a blob that becomes terrain.", true],
	"weckingball": ["Wrecking Ball", Color(0.6, 0.6, 0.65), "Hold fire: become a heavy ball and smash through.", false],
	"homing_darts": ["Homing Darts", Color(1.0, 0.85, 0.2), "Hold fire: each dart flies out straight, then hunts down something it can smash.", true],
}


static func owned(drone, id: String) -> bool:
	if drone == null or drone.inventory == null:
		return id == "gun"
	if id == "gun":
		return bool(drone.unlocked_gun)
	if id == "claw":
		return true
	return id in drone.inventory


static func owned_list(drone) -> Array:
	var out = []
	for id in ORDER:
		if owned(drone, id):
			out.append(id)
	return out


static func current(drone) -> String:
	return str(drone.inventory.get("using", "gun")) if drone and drone.inventory else "gun"


## Selects `id` if it is owned. Returns true if the selection changed.
static func select(drone, id: String) -> bool:
	if not (id in ORDER) or not owned(drone, id):
		return false
	var changed = current(drone) != id
	drone.inventory["using"] = id
	drone.set_meta("weapon_switched", Time.get_ticks_msec())
	return changed


## step = +1 next, -1 previous; wraps, skips what is not owned.
static func cycle(drone, step: int) -> String:
	var list = owned_list(drone)
	if list.is_empty():
		return current(drone)
	var i = list.find(current(drone))
	i = 0 if i < 0 else posmod(i + step, list.size())
	select(drone, list[i])
	return list[i]


## Number key `n` (1-8): the n-th slot of ORDER, if owned.
static func select_slot(drone, n: int) -> bool:
	if n < 1 or n > ORDER.size():
		return false
	if not owned(drone, ORDER[n - 1]):
		return false
	select(drone, ORDER[n - 1])
	return true


static func name_of(id: String) -> String:
	return INFO[id][0] if INFO.has(id) else id.capitalize()
