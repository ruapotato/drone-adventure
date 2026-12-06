extends RefCounted
## Drone parts catalogue: props, motors, batteries and frames.
##
## Every part is a set of multipliers relative to the stock whoop (the tune
## in drone.gd). The loadout (loadout.gd) combines one part per slot:
##
##   thrust   x   total max thrust (all thrust factors multiply)
##   mass     +   all-up weight, as a fraction of the stock weight (they add)
##   draw     x   motor power draw (drone.power_cost; at full throttle)
##   spool    x   motor spool-up / spool-down time (lower = snappier)
##   sag      x   battery sag (drone.power_sag_at_empty)
##   capacity x   battery capacity (drone.max_power_cell)
##   drag     x   frame drag area (absolute drag force, not per kg)
##   damage   x   how hard crashes hit the props (features/damage)
##
## The loadout turns these into drone fields with real physics:
##   thrust_to_weight = 1.5 * thrust / mass     (heavier = less punch)
##   flight_mass      = 0.22 * mass             (mass == flight_mass kept)
##   drag per kg      = stock * drag / mass     (same air, more inertia)
## so a big battery lowers the thrust-to-weight unless props or motors make
## up for it. Missing keys mean 1.0 (or 0.0 for mass).
##
## Unlocks are tiered by "garage value": the crystals' worth of everything
## you own from the shop (upgrades, unlocks and parts). See TIER_GARAGE.

const SLOTS := ["props", "motors", "battery", "frame"]
const SLOT_NAMES := {"props": "Props", "motors": "Motors", "battery": "Battery", "frame": "Frame"}

## Garage value needed to buy parts of each tier (index = tier).
const TIER_GARAGE := [0, 0, 1500, 4500]

## Equipping is refused below this thrust-to-weight on a full battery:
## the whoop could not climb out of its own prop wash.
const MIN_TWR := 1.12

const STOCK := {"props": "props_stock", "motors": "motors_stock", "battery": "bat_stock", "frame": "frame_stock"}

const PARTS := {
	# --- Props ------------------------------------------------------------------
	"props_stock": {"slot": "props", "name": "Stock 31 mm quad-blade", "tier": 0, "price": 0,
		"blurb": "The props it came with. Balanced."},
	"props_biblade": {"slot": "props", "name": "Glider bi-blade 31 mm", "tier": 1, "price": 100,
		"thrust": 0.90, "mass": -0.01, "draw": 0.80, "spool": 0.85,
		"blurb": "Two thin blades: sips power, floaty, less punch."},
	"props_turbo": {"slot": "props", "name": "Turbo high-pitch 4-blade", "tier": 2, "price": 450,
		"thrust": 1.22, "mass": 0.03, "draw": 1.30, "spool": 1.15,
		"blurb": "Steeper pitch bites harder. Thirsty, a little lazy to spool."},
	"props_storm": {"slot": "props", "name": "Stormcutter 5-blade", "tier": 3, "price": 1100,
		"thrust": 1.38, "mass": 0.06, "draw": 1.50, "spool": 1.30,
		"blurb": "Five wide blades. Huge grip on the air, eats batteries."},
	# --- Motors -----------------------------------------------------------------
	"motors_stock": {"slot": "motors", "name": "Stock 0802 19000 KV", "tier": 0, "price": 0,
		"blurb": "The motors it came with. Balanced."},
	"motors_eco": {"slot": "motors", "name": "Cruiser 0802 15000 KV", "tier": 1, "price": 180,
		"thrust": 0.92, "mass": -0.02, "draw": 0.86, "spool": 1.15,
		"blurb": "Low KV: efficient and smooth, softer throttle response."},
	"motors_23k": {"slot": "motors", "name": "Racer 0802 23000 KV", "tier": 2, "price": 550,
		"thrust": 1.14, "mass": 0.04, "draw": 1.22, "spool": 0.80,
		"blurb": "More RPM per volt: snappy and stronger, drains faster."},
	"motors_27k": {"slot": "motors", "name": "Screamer 1002 27000 KV", "tier": 3, "price": 1400,
		"thrust": 1.28, "mass": 0.08, "draw": 1.40, "spool": 0.65,
		"blurb": "Bigger stators, crazy RPM. Instant response, heavy and hungry."},
	# --- Batteries --------------------------------------------------------------
	"bat_stock": {"slot": "battery", "name": "Stock 1S 300 mAh", "tier": 0, "price": 0,
		"blurb": "The pack it came with. Sags a bit when low."},
	"bat_micro": {"slot": "battery", "name": "Featherlite 1S 250 mAh", "tier": 1, "price": 100,
		"capacity": 0.75, "mass": -0.08, "sag": 1.15,
		"blurb": "Light pack: zippy, but short flights and more sag."},
	"bat_450": {"slot": "battery", "name": "Endurance 1S 450 mAh", "tier": 2, "price": 400,
		"capacity": 1.50, "mass": 0.18,
		"blurb": "Half again the capacity, and you feel the weight."},
	"bat_hv": {"slot": "battery", "name": "HV high-C 1S 300 mAh", "tier": 2, "price": 600,
		"capacity": 1.0, "mass": 0.03, "sag": 0.40, "thrust": 1.05, "draw": 1.06,
		"blurb": "4.35 V high-discharge cell: hardly sags, a touch more punch and draw."},
	"bat_550": {"slot": "battery", "name": "Long-haul HV 1S 550 mAh", "tier": 3, "price": 1200,
		"capacity": 1.80, "mass": 0.28, "sag": 0.60,
		"blurb": "Huge HV pack for long trips. Needs strong props or motors to lift it."},
	# --- Frames -----------------------------------------------------------------
	"frame_stock": {"slot": "frame", "name": "Stock 65 mm ducted", "tier": 0, "price": 0,
		"blurb": "The frame it came with."},
	"frame_light": {"slot": "frame", "name": "Featherweight 65 mm", "tier": 1, "price": 250,
		"mass": -0.08, "drag": 0.95, "damage": 1.35,
		"blurb": "Thin ducts, carbon canopy. Light and slippery, but props break easily."},
	"frame_tank": {"slot": "frame", "name": "Brawler 75 mm", "tier": 2, "price": 500,
		"mass": 0.10, "drag": 1.06, "damage": 0.60,
		"blurb": "Thick ducts and bumpers. Shrugs off crashes, carries more weight."},
}

## Display order inside each slot.
const ORDER := [
	"props_stock", "props_biblade", "props_turbo", "props_storm",
	"motors_stock", "motors_eco", "motors_23k", "motors_27k",
	"bat_stock", "bat_micro", "bat_450", "bat_hv", "bat_550",
	"frame_stock", "frame_light", "frame_tank",
]


static func get_part(id: String) -> Dictionary:
	return PARTS.get(id, {})


static func is_stock(id: String) -> bool:
	return id in STOCK.values()


static func parts_in_slot(slot: String) -> Array:
	var out = []
	for id in ORDER:
		if PARTS[id].slot == slot:
			out.append(id)
	return out


## Combined multipliers of a loadout ({slot: part id}).
static func combine(loadout: Dictionary) -> Dictionary:
	var c = {"thrust": 1.0, "mass": 1.0, "draw": 1.0, "spool": 1.0, "sag": 1.0, "capacity": 1.0, "drag": 1.0, "damage": 1.0}
	for slot in SLOTS:
		var p = get_part(str(loadout.get(slot, STOCK[slot])))
		if p.is_empty():
			continue
		c.mass += float(p.get("mass", 0.0))
		for k in ["thrust", "draw", "spool", "sag", "capacity", "drag", "damage"]:
			c[k] *= float(p.get(k, 1.0))
	return c


## Drone field -> multiplier relative to the stock tune, for a loadout.
static func field_mults(loadout: Dictionary) -> Dictionary:
	var c = combine(loadout)
	return {
		"thrust_to_weight": c.thrust / c.mass,
		"flight_mass": c.mass,
		"power_cost": c.draw,
		"motor_spool_up_time": c.spool,
		"motor_spool_down_time": c.spool,
		"power_sag_at_empty": c.sag,
		"max_power_cell": c.capacity,
		"quadratic_drag": c.drag / c.mass,
		"linear_drag": c.drag / c.mass,
	}


## Short "+25% thrust, +8% weight, +30% draw" line for a part.
static func tradeoff_text(id: String) -> String:
	var p = get_part(id)
	var bits = []
	var pct = func(v: float) -> String:
		var n = int(round((v - 1.0) * 100.0))
		return ("+%d%%" % n) if n > 0 else ("%d%%" % n)
	if p.has("thrust"):
		bits.append(pct.call(p.thrust) + " thrust")
	if p.has("capacity") and not is_equal_approx(p.capacity, 1.0):
		bits.append(pct.call(p.capacity) + " capacity")
	if p.has("mass"):
		bits.append(pct.call(1.0 + p.mass) + " weight")
	if p.has("draw"):
		bits.append(pct.call(p.draw) + " draw")
	if p.has("spool"):
		bits.append(("snappier" if p.spool < 1.0 else "slower") + " spool " + pct.call(p.spool))
	if p.has("sag"):
		bits.append(pct.call(p.sag) + " sag")
	if p.has("drag"):
		bits.append(pct.call(p.drag) + " drag")
	if p.has("damage"):
		bits.append(pct.call(p.damage) + " crash damage")
	if bits.is_empty():
		return "Stock part: the baseline the others are measured against"
	return ", ".join(bits)
