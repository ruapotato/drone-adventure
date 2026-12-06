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

## Drone fields the loadout scales (see Parts.field_mults).
const FIELDS := ["thrust_to_weight", "flight_mass", "power_cost", "motor_spool_up_time", "motor_spool_down_time",
	"power_sag_at_empty", "max_power_cell", "quadratic_drag", "linear_drag"]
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
	var lo: Dictionary = inv["loadout"]
	for slot in Parts.SLOTS:
		var id = str(lo.get(slot, ""))
		if Parts.get_part(id).is_empty() or Parts.get_part(id).slot != slot or not owns(id):
			lo[slot] = Parts.STOCK[slot]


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
		var cur = float(drone.get(f)) if drone and f in drone else 0.0
		e[f] = cur / float(applied.get(f, 1.0)) * float(want[f])
	e["thrust_curve_expo"] = float(drone.thrust_curve_expo) if drone else 0.45
	e["max_throttle"] = float(drone.max_throttle) if drone else 3.9
	e["power_gain"] = float(drone.power_gain) if drone else 1.0
	e["gravity"] = float(drone.gravity) if drone else 9.8
	e["angle_max_tilt_deg"] = float(drone.angle_max_tilt_deg) if drone else 50.0
	var extra = 0.0
	if drone and drone.get("inventory") is Dictionary and "extra_power" in drone.inventory:
		extra = float(drone.extra_power_per_upgrade) * float(drone.inventory["extra_power"])
	e["extra_capacity"] = extra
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
## Flight time: hovering from full (extra cell first) until the motors cut.
## Climb: full throttle, straight up. Top speed: full stick at the angle-mode
## tilt limit on a full pack.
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
	out["capacity"] = e.max_power_cell + e.extra_capacity
	# Flight time at hover.
	var cap: float = e.max_power_cell
	var main = cap
	var extra: float = e.extra_capacity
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
			var d = drain * dt
			if extra > 0.0:
				extra -= d
				if extra < 0.0:
					main += extra
					extra = 0.0
			else:
				main -= d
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
	out["top_speed"] = solve.call(twr * g * sin(deg_to_rad(e.angle_max_tilt_deg)))
	out["twr_empty"] = twr * (1.0 - e.power_sag_at_empty)
	out["spool_ms"] = e.motor_spool_up_time * 1000.0
	out["weight_pct"] = e.flight_mass / maxf(e.stock_mass, 0.0001) * 100.0
	return out
