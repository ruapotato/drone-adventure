extends RefCounted
## Shop logic shared by every shop front (the Hobby shop at home and the Sky
## City uplink): the classic items, priced, levelled and bought exactly as
## the old shop_ui.gd did, plus drone parts (features/parts).
##
## UPGRADES are permanent perks and gear (VTX, antenna, guns) and
## consumables (beacons, spare props, emergency batteries, repairs). PARTS
## are the swappable hardware: props, motors, batteries, frames, shield
## generators. Battery capacity is only ever a battery part: the old
## levelled "extra_power" cell and the "lander_skin" were retired (loadout.gd
## refunds old saves).
##
## Items come from node names like "vtx_tier for 250" (see city.tscn and
## hobby_shop.tscn). Kinds:
##   CAMPAIGN_LEVELLED     levelled the same way, capped per item
##   CAMPAIGN_STACKED      bought again and again (carried count)
##   prop_repair           priced by features/damage, hidden when not needed
##   chihuahua_restitution only while the dogs are angry
##   anything else         one-time unlock: inventory[key] = true

const Parts = preload("res://features/parts/parts_data.gd")

## Retired keys: ignored if an old scene still lists them.
const RETIRED := ["extra_power", "lander_skin"]
const CAMPAIGN_LEVELLED := {"vtx_tier": 3, "antenna_tier": 2}
const CAMPAIGN_STACKED := ["relay_beacon", "spare_prop", "emergency_battery"]

const INFO := {
	"land_making_gun": ["Land-Making Gun", "Lobs blobs of dirt to build ramps and walls."],
	"weckingball": ["Wrecking Ball", "Hold fire to turn into a heavy ball that smashes through terrain and anything it rolls into."],
	"laser_gun": ["Laser Gun", "Hold fire for a steady beam: dead straight, no recoil, half again the gun's damage, and it bores neat tunnels. Reaches 110 m."],
	# Not sold anywhere: the claw comes with the drone, the rest are boss
	# rewards (drone.gun.grant_weapon(key)). The texts are here for whoever
	# presents them. Weapons are changed with [weapon_prev] / [weapon_next].
	"claw": ["Grabber Claw", "Aim and fire to grab something up to 15 m away; it is reeled in and hangs under the drone, and you feel its weight. Fire again to let go. Carries up to 0.6 kg; bigger animals go on a lead instead."],
	"paintball": ["Paintball Launcher", "Hold fire for lobbed paintballs, five a second. Harmless, and the splats stay. (Three coats on the same person and they complain.)"],
	"shock_pulse": ["Shock Pulse", "One press stuns and shoves back everything within 14 m: no aiming needed. Recharges in 4 seconds and takes a good bite of power."],
	"homing_darts": ["Homing Darts", "Just fire. Each dart hunts down the nearest thing it can smash, up to five at once, and finds its own target if you had none. Each dart hits like ten gun rounds."],
	"antigrav_grapple": ["Anti-Grav Grapple", "An upgrade for the grabber claw: things too heavy to carry (up to 10 kg: cows, elk, bears) are lifted in an anti-gravity bubble, and you feel only a sliver of their weight."],
	"vtx_tier": ["Video Transmitter", "More transmit power = more DISTANCE. Your video reaches further from each relay in the open."],
	"antenna_tier": ["Antenna Upgrade", "Better antennas PUNCH THROUGH: far less static behind hills and buildings (e.g. low in town) and much deeper underground, plus a little extra range."],
	"emergency_battery": ["Emergency Battery", "A spare pack: swap it in from the pause menu for a full charge, anywhere."],
	"spare_prop": ["Spare Prop", "Carry a spare: swap out your worst prop anywhere from the pause menu."],
	"relay_beacon": ["Relay Beacon", "Carries your video link about 60 m, underground or in town. Pause and select Drop relay beacon."],
	"prop_repair": ["Prop Repair", "Fix chipped props so it flies straight again."],
	"chihuahua_restitution": ["Chihuahua Restitution", "Pay off the angry chihuahuas."],
}

var drone: Node
var world: Node
var tree: SceneTree
var items := []  # [{key, base}]
## Tags of the shop front showing this catalogue: parts with "only" set are
## sold only where that tag is listed (the Sky City candy shop: "candy").
var shop_tags := []


func _init(p_drone: Node, item_names: Array) -> void:
	drone = p_drone
	world = drone.get("world") if drone else null
	tree = drone.get_tree() if drone else null
	for n in item_names:
		var s = str(n)
		var parts = s.split(" for ")
		if parts[0] in RETIRED:
			continue
		items.append({"key": parts[0], "base": int(parts[-1]) if parts.size() > 1 else 0})


# --- Crystals (carried first, then the bank) -------------------------------------

func crystals_total() -> int:
	return int(drone.inventory.get("crystals", 0)) + int(drone.inventory.get("bank", 0))


func has_crystals(n: int) -> bool:
	return crystals_total() >= n


func charge(n: int) -> void:
	var carried = int(drone.inventory.get("crystals", 0))
	if n <= carried:
		drone.inventory["crystals"] = carried - n
		return
	drone.inventory["crystals"] = 0
	drone.inventory["bank"] = int(drone.inventory.get("bank", 0)) - (n - carried)


# --- Classic items -----------------------------------------------------------------

func _props():
	return tree.get_first_node_in_group("prop_damage") if tree else null


func _campaign():
	return world.get_node_or_null("campaign") if world else null


func _level(key: String) -> int:
	return int(drone.inventory.get(key, 0))


## Everything that should be on the shelf right now:
## {key, name, desc, price, level_text, can_buy, reason}.
func entries() -> Array:
	var out = []
	for it in items:
		var e = entry(it)
		if not e.is_empty():
			out.append(e)
	return out


func entry(it: Dictionary) -> Dictionary:
	var key: String = it.key
	var price: int = it.base
	var info = INFO.get(key, [key.capitalize(), ""])
	var e = {"key": key, "base": it.base, "name": info[0], "desc": info[1], "price": price, "level_text": ""}
	if key in CAMPAIGN_STACKED:
		e.level_text = "Carrying %d" % _level(key)
	elif key in CAMPAIGN_LEVELLED:
		var level = _level(key)
		var top = int(CAMPAIGN_LEVELLED[key])
		if level >= top:
			return {}
		e.price = price * (level + 1)
		e.level_text = "Level %d of %d" % [level + 1, top]
		var camp = _campaign()
		var table = "VTX_TIERS" if key == "vtx_tier" else "ANTENNA_TIERS"
		if camp != null and camp.get(table) is Array and level + 1 < camp.get(table).size():
			e.level_text += ": " + str(camp.get(table)[level + 1].name)
	elif key == "prop_repair":
		var props = _props()
		if props == null or props.shop_price() <= 0:
			return {}
		e.price = props.shop_price()
		e.name = props.shop_label()
	elif key == "chihuahua_restitution":
		if world == null or not world.get("dogs_pissed"):
			return {}
	elif key in drone.inventory:
		return {}
	e["can_buy"] = has_crystals(e.price)
	e["reason"] = "" if e.can_buy else "Need %d more crystals" % (e.price - crystals_total())
	return e


## Buys a classic item at its current price. Returns a message for the
## player ("" = not bought).
func buy(key: String) -> String:
	var it = null
	for i in items:
		if i.key == key:
			it = i
	if it == null:
		return ""
	var e = entry(it)
	if e.is_empty() or not has_crystals(e.price):
		return ""
	charge(e.price)
	var msg = "Bought %s for %d crystals." % [e.name, e.price]
	if key in CAMPAIGN_LEVELLED or key in CAMPAIGN_STACKED:
		drone.inventory[key] = _level(key) + 1
		if key == "relay_beacon":
			msg = "Bought a relay beacon (carrying %d)." % _level(key)
		elif key == "spare_prop":
			msg = "Bought a spare prop (carrying %d)." % _level(key)
		elif key == "emergency_battery":
			msg = "Bought an emergency battery (carrying %d)." % _level(key)
		else:
			msg = "%s upgraded to level %d." % [e.name, _level(key)]
	elif key == "chihuahua_restitution":
		world.dogs_pissed = false
		msg = "The chihuahuas are paid off. Peace at last."
	elif key == "prop_repair":
		var props = _props()
		if props:
			props.shop_buy()
		msg = "Props repaired for %d crystals." % e.price
	else:
		drone.inventory[key] = true
		msg = "Unlocked: %s. %s" % [e.name, e.desc]
	drone.save_game()
	return msg


# --- Garage value / part tiers -----------------------------------------------------

## Crystals' worth of everything owned from the shop: unlocks, upgrade
## levels and parts. Consumables (beacons, repairs, restitution) don't count.
## garage_credit: what a retired upgrade was worth (see loadout.gd).
func garage_value(loadout_node) -> int:
	var total = int(drone.inventory.get("garage_credit", 0))
	for it in items:
		var key: String = it.key
		if key in CAMPAIGN_STACKED or key == "prop_repair" or key == "chihuahua_restitution":
			continue
		if key in CAMPAIGN_LEVELLED:
			var level = _level(key)
			for l in level:
				total += int(it.base) * (l + 1)
		elif drone.inventory.get(key, false):
			total += int(it.base)
	if loadout_node:
		total += loadout_node.parts_value()
	return total


## Part tiers open with the story (Parts.TIER_STEP). No story running
## (free play, a world without one): everything is open.
func tier_unlocked(tier: int, _loadout_node = null) -> bool:
	var id: String = Parts.TIER_STEP[clampi(tier, 0, Parts.TIER_STEP.size() - 1)]
	if id == "" or drone == null or not drone.is_inside_tree():
		return true
	var story = drone.get_tree().get_first_node_in_group("story")
	if story == null or not story.has_method("step_reached"):
		return true
	return story.step_reached(id)


## "Tier 3 parts arrive once you ..." for a locked tier.
func tier_locked_text(tier: int) -> String:
	tier = clampi(tier, 0, Parts.TIER_WHEN.size() - 1)
	return "Tier %d parts arrive %s" % [tier, Parts.TIER_WHEN[tier]]


## Buys a part (unlock). Returns "" if bought, else why not.
func buy_part(id: String, loadout_node) -> String:
	var p = Parts.get_part(id)
	if p.is_empty() or loadout_node == null:
		return "Unknown part"
	if loadout_node.owns(id):
		return "Already owned"
	if not tier_unlocked(int(p.tier), loadout_node):
		return tier_locked_text(int(p.tier))
	if not has_crystals(int(p.price)):
		return "Need %d more crystals" % (int(p.price) - crystals_total())
	charge(int(p.price))
	loadout_node.add_owned(id)  # saves
	return ""
