extends RefCounted
## Drone parts catalogue: props, motors, batteries, frames and shield
## generators. PARTS are the swappable hardware; permanent perks and gear
## (VTX, antenna, recharge boosts...) are the shop's UPGRADES (catalog.gd).
##
## Every part is a set of factors relative to the stock whoop (the tune in
## drone.gd). The loadout (loadout.gd) combines one part per slot:
##
##   thrust   x   total max thrust (all thrust factors multiply)
##   mass     +   all-up weight, as a fraction of the stock weight (they add)
##   draw     x   motor power draw (drone.power_cost; at full throttle)
##   spool    x   motor spool-up / spool-down time (lower = snappier)
##   sag      x   battery sag (drone.power_sag_at_empty)
##   capacity x   battery capacity (drone.max_power_cell)
##   drag     x   drag per kg (drone.quadratic_drag and linear_drag)
##   tilt     max angle-mode tilt limit in degrees (the highest part wins;
##                stock 50). What really caps level speed in angle mode.
##   response x   rate loop response time (lower = snappier); the self-level
##                gain goes up by the same factor so angle mode keeps up
##   crash    x   power lost in crashes and hard landings (drone.gd's
##                figure_damage, through drone.crash_damage_scale)
##   damage   x   how hard crashes and scrapes hit the props (features/damage)
##
## The loadout turns these into drone fields:
##   thrust_to_weight = 1.5 * thrust / mass     (heavier = less punch)
##   flight_mass      = 0.22 * mass             (mass == flight_mass kept)
##   drag per kg      = stock * drag            (a heavier pack is not faster)
##   angle tilt       = min(best part tilt, max(50, acos(1 / twr) + 3))
##                      (thrust permitting: no tilt it could not hold level)
## so a big battery lowers the thrust-to-weight unless props or motors make
## up for it. Missing keys mean 1.0 (or 0.0 for mass, 50 for tilt).
##
## Level top speed in angle mode: holding height at tilt a, the thrust's
## horizontal part is g * tan(a), whatever the thrust-to-weight, so extra
## thrust alone only buys climb and punch. Speed comes from tilt (props and
## motors) and drag (frames, props). See loadout.gd compute_stats().
##
## Unlocks are tiered by story progress: each tier opens when the story
## reaches the step in TIER_STEP (shop_panel shows which).

const SLOTS := ["props", "motors", "battery", "frame", "shield", "cloak", "drive"]
const SLOT_NAMES := {"props": "Props", "motors": "Motors", "battery": "Battery", "frame": "Frame", "shield": "Shield generator", "cloak": "Cloak", "drive": "Drive"}

## Story step (features/story/story_data.gd id) that opens each tier
## (index = tier; "" = always open). Tiers 0 and 1 are open from the start.
const TIER_STEP := ["", "", "chopper", "rescues", "sky_relay"]
## How the shop names those milestones to the player.
const TIER_WHEN := ["", "", "once you investigate Sky Hog One over Sutherlin", "once you go to free the captives underground", "once you head for the city in the sky"]

## Equipping is refused below this thrust-to-weight on a full battery:
## the whoop could not climb out of its own prop wash.
const MIN_TWR := 1.12

## drone.gd's angle_max_tilt_deg for the stock tune, and the margin past
## the steepest level-holding tilt a part may allow.
const STOCK_TILT := 50.0
const TILT_MARGIN := 3.0
## Prop wear never drops below this (frame x shield stacked).
const MIN_DAMAGE := 0.2

const STOCK := {"props": "props_stock", "motors": "motors_stock", "battery": "bat_stock", "frame": "frame_stock", "shield": "shield_none", "cloak": "cloak_none", "drive": "drive_props"}

const PARTS := {
	# --- Props ------------------------------------------------------------------
	"props_stock": {"slot": "props", "name": "Stock 31 mm quad-blade", "tier": 0, "price": 0,
		"blurb": "The props it came with. Balanced."},
	"props_biblade": {"slot": "props", "name": "Glider bi-blade 31 mm", "tier": 1, "price": 150,
		"thrust": 0.90, "mass": -0.01, "draw": 0.80, "spool": 0.85,
		"blurb": "Two thin blades: sips power, floaty, less punch."},
	"props_turbo": {"slot": "props", "name": "Turbo high-pitch 4-blade", "tier": 2, "price": 450,
		"thrust": 1.22, "mass": 0.03, "draw": 1.30, "spool": 1.15, "tilt": 53.0,
		"blurb": "Steeper pitch bites harder: leans further for more speed. Thirsty, a little lazy to spool."},
	"props_storm": {"slot": "props", "name": "Stormcutter 5-blade", "tier": 3, "price": 1100,
		"thrust": 1.38, "mass": 0.06, "draw": 1.50, "spool": 1.30, "tilt": 55.0, "drag": 0.97,
		"blurb": "Five wide blades. Huge grip on the air, eats batteries."},
	"props_vortex": {"slot": "props", "name": "Vortex race tri-blade 35 mm", "tier": 4, "price": 2200,
		"thrust": 1.50, "mass": 0.04, "draw": 1.62, "spool": 0.95, "tilt": 59.0, "drag": 0.94,
		"blurb": "Thin, sharp, high-pitch race props: lean hard and go. Battery time pays for it."},
	# --- Motors -----------------------------------------------------------------
	"motors_stock": {"slot": "motors", "name": "Stock 0802 19000 KV", "tier": 0, "price": 0,
		"blurb": "The motors it came with. Balanced."},
	"motors_eco": {"slot": "motors", "name": "Cruiser 0802 15000 KV", "tier": 1, "price": 180,
		"thrust": 0.92, "mass": -0.02, "draw": 0.86, "spool": 1.15,
		"blurb": "Low KV: efficient and smooth, softer throttle response."},
	"motors_23k": {"slot": "motors", "name": "Racer 0802 23000 KV", "tier": 2, "price": 550,
		"thrust": 1.14, "mass": 0.04, "draw": 1.22, "spool": 0.80, "tilt": 52.0, "response": 0.9,
		"blurb": "More RPM per volt: snappy and stronger, drains faster."},
	"motors_27k": {"slot": "motors", "name": "Screamer 1002 27000 KV", "tier": 3, "price": 1400,
		"thrust": 1.28, "mass": 0.08, "draw": 1.40, "spool": 0.65, "tilt": 54.0, "response": 0.8,
		"blurb": "Bigger stators, crazy RPM. Instant response, heavy and hungry."},
	"motors_30k": {"slot": "motors", "name": "Hyperion 1102 30000 KV", "tier": 4, "price": 2600,
		"thrust": 1.40, "mass": 0.09, "draw": 1.55, "spool": 0.55, "tilt": 58.0, "response": 0.7,
		"blurb": "Race motors: razor rates and a huge lean angle. Drinks the pack dry."},
	# --- Batteries --------------------------------------------------------------
	"bat_stock": {"slot": "battery", "name": "Stock 1S 300 mAh", "tier": 0, "price": 0,
		"blurb": "The pack it came with. Sags a bit when low."},
	"bat_micro": {"slot": "battery", "name": "Featherlite 1S 250 mAh", "tier": 1, "price": 120,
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
	"bat_race": {"slot": "battery", "name": "Pro-race HV 1S 380 mAh", "tier": 4, "price": 2000,
		"capacity": 1.30, "mass": 0.06, "sag": 0.30, "thrust": 1.08, "draw": 1.08,
		"blurb": "Graphene HV race pack: more capacity than stock, barely sags, extra punch."},
	"bat_750": {"slot": "battery", "name": "Titan HV 1S 750 mAh", "tier": 4, "price": 2400,
		"capacity": 2.60, "mass": 0.38, "sag": 0.50,
		"blurb": "The biggest pack that fits: over two and a half times the charge. Heavy: strong props or motors only."},
	# --- Frames -----------------------------------------------------------------
	"frame_stock": {"slot": "frame", "name": "Stock 65 mm ducted", "tier": 0, "price": 0,
		"blurb": "The frame it came with."},
	"frame_light": {"slot": "frame", "name": "Featherweight 65 mm", "tier": 1, "price": 250,
		"mass": -0.08, "drag": 0.95, "damage": 1.35,
		"blurb": "Thin ducts, carbon canopy. Light and slippery, but props break easily."},
	"frame_tank": {"slot": "frame", "name": "Brawler 75 mm", "tier": 2, "price": 500,
		"mass": 0.10, "drag": 1.06, "damage": 0.60, "crash": 0.85,
		"blurb": "Thick ducts and bumpers. Shrugs off crashes, carries more weight."},
	"frame_aero": {"slot": "frame", "name": "Slipstream aero 65 mm", "tier": 3, "price": 1000,
		"mass": -0.04, "drag": 0.90, "damage": 1.15,
		"blurb": "Smooth canopy and faired ducts: cuts through the air."},
	"frame_dart": {"slot": "frame", "name": "Carbon Dart 65 mm race", "tier": 4, "price": 2400,
		"mass": -0.10, "drag": 0.84, "damage": 1.25,
		"blurb": "Full carbon race shell: very light, very slippery. Props take the knocks."},
	# --- Shield generators --------------------------------------------------------
	# Push the shield out in a hard crash: less power lost and less prop
	# wear, for weight (less punch and flight time).
	"shield_none": {"slot": "shield", "name": "No shield generator", "tier": 0, "price": 0,
		"blurb": "Just the standard shield."},
	"shield_s1": {"slot": "shield", "name": "Bumper field S1", "tier": 1, "price": 200,
		"mass": 0.04, "crash": 0.80, "damage": 0.80,
		"blurb": "A small coil that stiffens the shield on impact."},
	"shield_s2": {"slot": "shield", "name": "Bumper field S2", "tier": 2, "price": 600,
		"mass": 0.08, "crash": 0.62, "damage": 0.62,
		"blurb": "Bigger coil: crashes cost far less charge and props last longer."},
	"shield_s3": {"slot": "shield", "name": "Aegis field S3", "tier": 3, "price": 1300,
		"mass": 0.13, "crash": 0.45, "damage": 0.45,
		"blurb": "Heavy shield generator: shrugs off most hard landings."},
	"shield_s4": {"slot": "shield", "name": "Aegis field S4", "tier": 4, "price": 2400,
		"mass": 0.18, "crash": 0.30, "damage": 0.30,
		"blurb": "Military-grade field: crashes barely scratch it. Needs strong motors to carry."},
	# --- Cloak (features/candy_city) ------------------------------------------------
	# "cloak": true = UFOs and the Mothership cannot target the drone while
	# it is fitted (loadout.gd sets drone meta "ufo_cloak"). "only": the shop
	# tag that sells it (catalog.shop_tags); owned parts show everywhere.
	"cloak_none": {"slot": "cloak", "name": "Cloak off", "tier": 0, "price": 0,
		"blurb": "No cloak fitted. UFOs can see you."},
	"cloak_sugar": {"slot": "cloak", "name": "Sugar-Coat Cloak", "tier": 2, "price": 3200,
		"mass": 0.02, "draw": 1.08, "cloak": true, "only": "candy",
		"blurb": "A humming shell of spun sugar that scatters alien sensors: mini UFOs and the Mothership cannot lock on to you. Sips extra battery while it is on. Firing a weapon gives you away for a few seconds."},
	# --- Drive (features/ufo_squad/ufo_drive.gd) ---------------------------------------
	# Looks and sound only: no stats. "ufo": true swaps the props for the
	# saucers' green thrust rings and the motor whine for their hum. Never
	# sold ("only": "gift"): loadout.gd hands it over when the Queen is beaten.
	"drive_props": {"slot": "drive", "name": "Propellers", "tier": 0, "price": 0,
		"blurb": "Four props, spinning. The way a whoop was meant to fly."},
	"drive_ufo": {"slot": "drive", "name": "UFO Drive", "tier": 0, "price": 0, "ufo": true, "only": "gift",
		"blurb": "Salvaged from the hive: four rings of green light where the props were, and the saucers' hum instead of the whine. It flies exactly as your whoop always has. It just looks like it shouldn't."},
}

## Display order inside each slot.
const ORDER := [
	"props_stock", "props_biblade", "props_turbo", "props_storm", "props_vortex",
	"motors_stock", "motors_eco", "motors_23k", "motors_27k", "motors_30k",
	"bat_stock", "bat_micro", "bat_450", "bat_hv", "bat_550", "bat_race", "bat_750",
	"frame_stock", "frame_light", "frame_tank", "frame_aero", "frame_dart",
	"shield_none", "shield_s1", "shield_s2", "shield_s3", "shield_s4",
	"cloak_none", "cloak_sugar",
	"drive_props", "drive_ufo",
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
	var c = {"thrust": 1.0, "mass": 1.0, "draw": 1.0, "spool": 1.0, "sag": 1.0, "capacity": 1.0, "drag": 1.0,
		"damage": 1.0, "response": 1.0, "crash": 1.0, "tilt": STOCK_TILT}
	for slot in SLOTS:
		var p = get_part(str(loadout.get(slot, STOCK[slot])))
		if p.is_empty():
			continue
		c.mass += float(p.get("mass", 0.0))
		c.tilt = maxf(c.tilt, float(p.get("tilt", STOCK_TILT)))
		for k in ["thrust", "draw", "spool", "sag", "capacity", "drag", "damage", "response", "crash"]:
			c[k] *= float(p.get(k, 1.0))
	c.damage = maxf(c.damage, MIN_DAMAGE)
	# Thrust permitting: no more lean than it can (nearly) hold level.
	var twr = 1.5 * c.thrust / c.mass
	if twr > 1.0:
		c.tilt = minf(c.tilt, maxf(STOCK_TILT, rad_to_deg(acos(1.0 / twr)) + TILT_MARGIN))
	else:
		c.tilt = STOCK_TILT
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
		"quadratic_drag": c.drag,
		"linear_drag": c.drag,
		"angle_max_tilt_deg": c.tilt / STOCK_TILT,
		"rate_response_time": c.response,
		"angle_level_gain": 1.0 / c.response,
		"crash_damage_scale": c.crash,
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
	if p.has("tilt"):
		bits.append("lean %d°" % int(p.tilt))
	if p.has("response"):
		bits.append("snappier rates " + pct.call(p.response))
	if p.has("crash"):
		bits.append(pct.call(p.crash) + " crash power loss")
	if p.has("drag"):
		bits.append(pct.call(p.drag) + " drag")
	if p.has("damage"):
		bits.append(pct.call(p.damage) + " crash damage")
	if p.get("cloak", false):
		bits.append("hidden from UFOs")
	if p.get("ufo", false):
		bits.append("looks and sound only: flies the same")
	if bits.is_empty():
		return "Stock part: the baseline the others are measured against"
	return ", ".join(bits)
