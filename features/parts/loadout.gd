extends Node
## Applies the equipped parts (parts_data.gd) to the drone and computes the
## flight stats the shop shows.
##
## Saved in drone.inventory:
##   "parts_owned"  Array of part ids bought (stock parts are always owned)
##   "loadout"      {slot: part id}
##
## Composing with perks. Exploration's lost parts, the hive's Heart Cell and
## anything else multiply drone fields in place, once. So the loadout never
## writes absolute values: it remembers the multiplier it last applied to
## each field (drone meta "loadout_mults") and, on every change, divides the
## old one out and multiplies the new one in:
##     field = field / old_mult * new_mult
## A perk applied before or after a loadout change is kept either way, and
## the stock loadout (every multiplier 1.0) leaves the drone untouched.
##
## mass: the RigidBody mass is written first and flight_mass read back from
## it, so `mass == flight_mass` stays exactly true (mass is a 32-bit float;
## comparing it with a 64-bit product would switch drone.gd's drag off).
##
## Instanced by features/shop/hobby_shop.gd (or on its own under "world").

signal loadout_changed

const Parts = preload("res://features/parts/parts_data.gd")
const Look = preload("res://features/parts/drone_look.gd")

## Drone fields the loadout scales (see Parts.field_mults).
## crash_damage_scale only once drone.gd has that hook (fields the drone
## lacks are skipped).
const FIELDS := ["thrust_to_weight", "flight_mass", "power_cost", "motor_spool_up_time", "motor_spool_down_time",
	"power_sag_at_empty", "max_power_cell", "quadratic_drag", "linear_drag", "angle_max_tilt_deg",
	"rate_response_time", "angle_level_gain", "crash_damage_scale"]
const META := "loadout_mults"
const DAMAGE_META := "loadout_damage_mult"

var world: Node = null
var drone: Node = null
var started := false
var _damage_check := 0.0


func _ready() -> void:
	add_to_group("drone_loadout")


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _process(delta: float) -> void:
	if not started:
		_try_start()
		return
	# features/damage may start after us (or be re-instanced): keep its
	# crash-damage multiplier in step.
	_damage_check -= delta
	if _damage_check <= 0.0:
		_damage_check = 1.0
		_apply_damage(Parts.combine(get_loadout()).damage)
		_ufo_drive_gift()


## The UFO Drive is the Hive Queen's parting gift (also for a save that beat
## her before the part existed).
func _ufo_drive_gift() -> void:
	if owns("drive_ufo") or not bool(drone.inventory.get("hive_heart_defeated", false)):
		return
	add_owned("drive_ufo")
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui != null and ui.has_method("toast"):
		ui.toast("Salvaged from the Queen: the UFO DRIVE. Fit it at the shop (Loadout, Drive) to fly on green thrust rings instead of props.", 9.0)


func _try_start() -> void:
	if world == null:
		world = _find_world()
		if world == null:
			return
	if drone == null:
		drone = world.get("drone")
		if drone == null:
			drone = world.find_child("drone", false, false)
		if drone == null:
			return
	if not (drone.get("inventory") is Dictionary):
		return
	if drone.get("tutorial_mode"):
		set_process(false)
		return
	_ensure_keys()
	started = true
	apply()


func _ensure_keys() -> void:
	var inv: Dictionary = drone.inventory
	if not (inv.get("parts_owned") is Array):
		inv["parts_owned"] = []
	if not (inv.get("loadout") is Dictionary):
		inv["loadout"] = {}
	_migrate_extra_power(inv)
	_migrate_lander_skin(inv)
	var lo: Dictionary = inv["loadout"]
	for slot in Parts.SLOTS:
		var id = str(lo.get(slot, ""))
		if Parts.get_part(id).is_empty() or Parts.get_part(id).slot != slot or not owns(id):
			lo[slot] = Parts.STOCK[slot]


## The levelled "Extra Power Cell" upgrade is gone: capacity is batteries
## now. Old saves get every crystal they paid back in the bank (level n cost
## EXTRA_POWER_BASE * n), and the same amount as garage credit so no part
## tier they had unlocked locks again. Removing the key also retires
## drone.gd's reserve-cell code path (it only runs with "extra_power" set).
const EXTRA_POWER_BASE := 300

func _migrate_extra_power(inv: Dictionary) -> void:
	if not inv.has("extra_power"):
		return
	var levels = maxi(int(inv["extra_power"]), 0)
	var refund = 0
	for l in levels:
		refund += EXTRA_POWER_BASE * (l + 1)
	inv.erase("extra_power")
	inv["bank"] = int(inv.get("bank", 0)) + refund
	inv["garage_credit"] = int(inv.get("garage_credit", 0)) + refund
	if "extra_power_cell" in drone:
		drone.extra_power_cell = 0
	if refund > 0:
		var msg = "Extra Power Cell retired: %d crystals refunded to your bank. Bigger batteries are in the shop's PARTS." % refund
		print(msg)
		if world and world.has_method("message"):
			world.message(msg)
	drone.save_game()


## The Lander Skin (Mars-helicopter body) left the shops. Same refund as
## the Extra Power Cell: its price back in the bank, plus garage credit.
## Erasing the key also turns the skin off (drone.gd only shows it while
## inventory["lander_skin"] is true).
const LANDER_SKIN_PRICE := 150

func _migrate_lander_skin(inv: Dictionary) -> void:
	if not inv.has("lander_skin"):
		return
	var refund = LANDER_SKIN_PRICE if inv["lander_skin"] else 0
	inv.erase("lander_skin")
	inv["bank"] = int(inv.get("bank", 0)) + refund
	inv["garage_credit"] = int(inv.get("garage_credit", 0)) + refund
	if refund > 0:
		var msg = "Lander Skin retired: %d crystals refunded to your bank. Parts now change how your whoop looks." % refund
		print(msg)
		if world and world.has_method("message"):
			world.message(msg)
	drone.save_game()


# --- Inventory ------------------------------------------------------------------

func owns(id: String) -> bool:
	if Parts.is_stock(id):
		return true
	if drone == null or not (drone.get("inventory") is Dictionary):
		return false
	var owned = drone.inventory.get("parts_owned", [])
	return owned is Array and id in owned


func get_loadout() -> Dictionary:
	var out = Parts.STOCK.duplicate()
	if drone != null and drone.get("inventory") is Dictionary and drone.inventory.get("loadout") is Dictionary:
		for slot in Parts.SLOTS:
			var id = str(drone.inventory["loadout"].get(slot, Parts.STOCK[slot]))
			if not Parts.get_part(id).is_empty():
				out[slot] = id
	return out


func equipped(id: String) -> bool:
	var p = Parts.get_part(id)
	return not p.is_empty() and get_loadout()[p.slot] == id


## The loadout with `id` swapped into its slot.
func with_part(id: String) -> Dictionary:
	var lo = get_loadout()
	var p = Parts.get_part(id)
	if not p.is_empty():
		lo[p.slot] = id
	return lo


## Crystals' worth of the parts you own (for the shop's tier unlocks).
func parts_value() -> int:
	var total = 0
	if drone == null or not (drone.get("inventory") is Dictionary):
		return 0
	for id in drone.inventory.get("parts_owned", []):
		total += int(Parts.get_part(str(id)).get("price", 0))
	return total


## Marks a part as owned (the caller charges for it). Saves.
func add_owned(id: String) -> void:
	if owns(id):
		return
	_ensure_keys()
	drone.inventory["parts_owned"].append(id)
	drone.save_game()


## "" if `id` can be equipped, else why not.
func equip_problem(id: String) -> String:
	var p = Parts.get_part(id)
	if p.is_empty():
		return "Unknown part"
	if not owns(id):
		return "Not owned yet"
	var s = stats_for(with_part(id))
	if s.twr < Parts.MIN_TWR:
		return "Too heavy: thrust/weight %.2f. Fit stronger props or motors, or a lighter pack." % s.twr
	return ""


## Equips an owned part, applies and saves. Returns "" or the problem.
func equip(id: String) -> String:
	var why = equip_problem(id)
	if why != "":
		return why
	_ensure_keys()
	drone.inventory["loadout"][Parts.get_part(id).slot] = id
	apply()
	drone.save_game()
	return ""


# --- Applying -------------------------------------------------------------------

func apply() -> void:
	if drone == null:
		return
	var want = Parts.field_mults(get_loadout())
	var applied: Dictionary = drone.get_meta(META, {})
	for f in FIELDS:
		if not (f in drone):
			continue
		var old = float(applied.get(f, 1.0))
		var new = float(want[f])
		if is_equal_approx(old, new) or old == 0.0:
			continue
		var value = float(drone.get(f)) / old * new
		if f == "flight_mass":
			# Keep mass == flight_mass bit-exact (unless the wrecking ball
			# has the mass right now; it restores mass = flight_mass itself).
			if drone.mass == drone.flight_mass:
				drone.mass = value
				drone.flight_mass = drone.mass
			else:
				drone.flight_mass = value
		elif f == "max_power_cell":
			# Same state of charge in the new pack.
			var frac = float(drone.power_cell) / maxf(float(drone.max_power_cell), 0.001)
			drone.max_power_cell = value
			if drone.power_cell > 0:
				drone.power_cell = frac * value
		else:
			drone.set(f, value)
		applied[f] = new
	drone.set_meta(META, applied)
	_apply_damage(Parts.combine(get_loadout()).damage)
	if drone is Node3D:
		Look.attach(drone).refresh(get_loadout())  # parts show on the model
		# features/candy_city: the anti-UFO cloak (mini_ufo.gd, ufo.gd and
		# spawner.gd read drone meta "ufo_cloak").
		load("res://features/candy_city/cloak_fx.gd").sync(drone, bool(Parts.get_part(str(get_loadout().get("cloak", ""))).get("cloak", false)))
		# features/ufo_squad: the UFO Drive (green thrust rings and a hum instead of props).
		load("res://features/ufo_squad/ufo_drive.gd").sync(drone, bool(Parts.get_part(str(get_loadout().get("drive", ""))).get("ufo", false)))
	loadout_changed.emit()


## features/damage: a tougher frame raises the crash threshold and slows
## scrape wear (props take `mult` x the damage, roughly).
func _apply_damage(mult: float) -> void:
	var props = get_tree().get_first_node_in_group("prop_damage")
	if props == null:
		return
	var old = float(props.get_meta(DAMAGE_META, 1.0))
	if is_equal_approx(old, mult):
		return
	if "impact_threshold" in props:
		props.impact_threshold = props.impact_threshold * old / mult
	if "scrape_rate" in props:
		props.scrape_rate = props.scrape_rate / old * mult
	props.set_meta(DAMAGE_META, mult)


# --- Stats ------------------------------------------------------------------------

## Drone fields as they would be with `loadout` equipped (perks included).
func effective_fields(loadout: Dictionary) -> Dictionary:
	var applied: Dictionary = drone.get_meta(META, {}) if drone else {}
	var want = Parts.field_mults(loadout)
	var e = {}
	for f in FIELDS:
		var cur = float(drone.get(f)) if drone and f in drone else 1.0
		e[f] = cur / float(applied.get(f, 1.0)) * float(want[f])
	e["thrust_curve_expo"] = float(drone.thrust_curve_expo) if drone else 0.45
	e["max_throttle"] = float(drone.max_throttle) if drone else 3.9
	e["power_gain"] = float(drone.power_gain) if drone else 1.0
	e["gravity"] = float(drone.gravity) if drone else 9.8
	if not (drone and "angle_max_tilt_deg" in drone):
		e["angle_max_tilt_deg"] = Parts.STOCK_TILT * float(want.angle_max_tilt_deg)
	e["crash"] = e.crash_damage_scale
	e["damage"] = Parts.combine(loadout).damage
	e["stock_mass"] = e.flight_mass / float(want.flight_mass)
	return e


func stats_for(loadout: Dictionary) -> Dictionary:
	return compute_stats(effective_fields(loadout))


func current_stats() -> Dictionary:
	return stats_for(get_loadout())


## Same formulas as drone.gd's flight model:
##   hover_throttle()   thrust_curve inverse at 1 / thrust_to_weight
##   get_max_throttle() thrust sags by power_sag_at_empty as the cell empties
##   run_motors()       draw/s = sqrt(motor_thrust) * max_throttle * power_cost
##   drone_physics()    in-flight recharge power_gain/s
##   add_wind_push()    drag accel = (linear + quadratic * v) * v
## Flight time: hovering from full until the motors cut.
## Climb: full throttle, straight up. Top speed: level flight in angle mode
## on a full pack. Holding height at tilt a takes thrust g / cos(a), and
## then the horizontal push is g * tan(a): the tilt limit (or acos(1/twr)
## if the thrust runs out first) sets the speed, not the thrust.
static func compute_stats(e: Dictionary) -> Dictionary:
	var twr: float = e.thrust_to_weight
	var expo: float = e.thrust_curve_expo
	var g: float = e.gravity
	var out = {"twr": twr}
	# Hover throttle (drone.hover_throttle()).
	var needed = 1.0 / maxf(twr, 0.001)
	var hover = 1.0
	if needed < 1.0:
		if expo < 0.001:
			hover = needed
		else:
			var lin = 1.0 - expo
			hover = (-lin + sqrt(lin * lin + 4.0 * expo * needed)) / (2.0 * expo)
	out["hover_throttle"] = hover
	out["can_hover"] = needed < 1.0
	out["hover_draw"] = sqrt(minf(needed, 1.0)) * e.max_throttle * e.power_cost
	out["full_draw"] = e.max_throttle * e.power_cost
	out["capacity"] = e.max_power_cell
	# Flight time at hover.
	var cap: float = e.max_power_cell
	var main = cap
	var t = 0.0
	var dt = 0.1
	var limit = 1800.0
	if needed >= 1.0:
		t = 0.0
	else:
		while t < limit:
			var effect = 1.0 - clampf(main / cap, 0.0, 1.0)
			var avail = twr * (1.0 - effect * e.power_sag_at_empty)
			if avail <= 1.0:
				break
			var drain = sqrt(1.0 / avail) * e.max_throttle * e.power_cost - e.power_gain
			if drain <= 0.0:
				t = limit
				break
			main -= drain * dt
			if main <= 1.0:
				break
			t += dt
	out["flight_time"] = t
	out["endless"] = t >= limit
	# Climb rate and top speed: solve (lin + quad v) v = a.
	var solve = func(a: float) -> float:
		if a <= 0.0:
			return 0.0
		var A: float = e.quadratic_drag
		var B: float = e.linear_drag
		if A < 1e-6:
			return a / maxf(B, 1e-6)
		return (-B + sqrt(B * B + 4.0 * A * a)) / (2.0 * A)
	out["climb"] = solve.call((twr - 1.0) * g)
	var level_tilt = minf(deg_to_rad(e.angle_max_tilt_deg), acos(clampf(1.0 / maxf(twr, 0.001), 0.0, 1.0)))
	out["level_tilt"] = rad_to_deg(level_tilt)
	out["top_speed"] = solve.call(g * tan(level_tilt))
	out["crash_protect"] = 1.0 - float(e.get("crash", 1.0))
	out["prop_wear"] = float(e.get("damage", 1.0))
	out["twr_empty"] = twr * (1.0 - e.power_sag_at_empty)
	out["spool_ms"] = e.motor_spool_up_time * 1000.0
	out["weight_pct"] = e.flight_mass / maxf(e.stock_mass, 0.0001) * 100.0
	return out
