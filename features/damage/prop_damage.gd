extends Node3D
## Prop damage: four props (FL, FR, RL, RR), each with health 0..1.
##
## Impacts. Every physics tick the drone's velocity change and its contact
## points (contact monitoring is switched on here at runtime) are read. A
## hit harder than impact_threshold damages the prop(s) nearest the contact:
## a side or corner hit mostly the props on that corner, a flat belly
## landing a little on all four (ducts protect them), landing upside down a
## lot on all four. Sliding along a wall faster than scrape_speed wears the
## props on that side a little. Gentle landings do nothing.
##
## Flight. A damaged prop gives (1 - health) * thrust_loss_at_zero less
## thrust. The asymmetry is applied as a small roll/pitch push toward the
## weak corner plus a slight yaw drift (props-in mixer: a weak CW prop yaws
## the nose right), both scaled with motor_thrust. Angle mode fights it like
## a real flight controller, leaving a steady tilt of about pull_deg toward
## one dead prop at hover: a pull to one side that the pilot trims against.
## A fully wrecked set still flies (thrust/weight 1.5 -> 1.2).
##
## Repairs. A repair bench on the spawn pad (land on it, hold Interact) or the
## "prop_repair" item at the Sky City shop. price_per_prop per fully
## damaged prop, scaled by damage, never more than price_replace_all. At the
## bench, if you can't afford it all, your crystals fix the worst props first.
##
## Saved in drone.inventory["prop_health"] = [FL, FR, RL, RR].
##
## Instance features/damage/damage.tscn once under the "world" node.
## Status for the HUD: get_tree().get_first_node_in_group("prop_damage")
## (also in group "drone_damage", which features/ui/ui.gd polls)
## .get_status() - see get_status() below for the contract.

signal props_changed(status: Dictionary)

const PROPS := ["FL", "FR", "RL", "RR"]
## Body-frame direction of each prop from the centre (x = right, y = z back).
const PROP_DIR := [Vector2(-0.70710678, -0.70710678), Vector2(0.70710678, -0.70710678),
		Vector2(-0.70710678, 0.70710678), Vector2(0.70710678, 0.70710678)]
## Yaw a weak prop causes (+1 = nose left). Betaflight props-in: FL and RR
## spin clockwise, so losing one of them yaws the nose right.
const PROP_YAW := [-1.0, 1.0, 1.0, -1.0]
const SAVE_KEY := "prop_health"

@export_group("Impacts")
## Velocity change (m/s) below which a contact does nothing. A gentle
## landing is < 2; figure_damage() starts draining the shield at 4.
@export var impact_threshold := 3.5
## Velocity change at which the nearest prop takes impact_max.
@export var impact_full := 14.0
@export var impact_exponent := 1.5
## Most health one crash can take off one prop.
@export_range(0.0, 1.0) var impact_max := 0.85
## Flat on the belly: each prop takes this share of the hit (ducted props).
@export_range(0.0, 1.0) var belly_share := 0.25
## Upside down onto the props: each prop takes this share.
@export_range(0.0, 1.0) var top_share := 0.8
## Sliding along something faster than this (m/s) wears the props there...
@export var scrape_speed := 3.0
## ...by this much health per second per m/s over scrape_speed.
@export var scrape_rate := 0.03

@export_group("Flight effect")
## Thrust lost by a prop at 0% health (fraction of its share). 0.2 keeps a
## fully wrecked set at thrust/weight 1.2 on a full battery.
@export_range(0.0, 0.5) var thrust_loss_at_zero := 0.2
## Steady tilt (degrees) toward one fully damaged prop at hover in angle
## mode. The horizontal drift that results is ~1.7 m/s if not trimmed.
@export var pull_deg := 4.0
## Cap on the tilt from several damaged props together.
@export var pull_max_deg := 6.0
## In acro the same push gives a slow roll instead (deg/s = pull * level gain * this).
@export var acro_pull_scale := 0.3
## Steady yaw drift (deg/s) from one fully damaged prop at hover.
@export var yaw_drift_deg := 8.0
## Faint vibration (deg/s kick per tick at 0% health).
@export var wobble_deg := 14.0

@export_group("Repairs")
## Crystals to fully repair one prop (scaled by its damage, at least 1).
@export var price_per_prop := 20
## "Replace all props": the most a repair ever costs.
@export var price_replace_all := 60
@export var repair_hold_time := 0.8
## Bench position relative to world.spawn (the pad top is 0.88 m below
## spawn; the job givers stand at z -4 .. -5).
@export var bench_offset := Vector3(0.0, -0.88, 4.0)
@export var bench_radius := 1.7

var world: Node = null
var drone: RigidBody3D = null
var health := [1.0, 1.0, 1.0, 1.0]

var bench_position := Vector3.ZERO
var at_bench := false
var repair_hold := 0.0

var _started := false
var _prev_v := Vector3.ZERO
var _contacts_work := false
var _event_ticks := -1
var _event_dv := Vector3.ZERO
var _event_peak := 0.0
var _event_point := Vector3.ZERO
var _event_point_w := 0.0
var _event_normal := Vector3.ZERO
var _cooldown := 0.0
var _scrape_dirty := false
var _scrape_quiet := 0.0
var _t := 0.0
var _toast_cooldown := 0.0
var _bench_note := 0.0
var _rattle: AudioStreamPlayer = null
var _bench_label: Label3D = null
var _last_impact := {}


func _ready() -> void:
	add_to_group("prop_damage")
	add_to_group("drone_damage") # the name features/ui/ui.gd polls
	# Run before drone.gd so the velocity read is the one the physics step
	# produced, and the yaw/roll push lands before its rate loop (see _apply_flight).
	process_physics_priority = -10


func _try_start() -> bool:
	if _started:
		return true
	world = get_parent()
	while world and world.name != "world" and world.get_parent():
		world = world.get_parent()
	if world == null:
		return false
	drone = world.get_node_or_null("drone")
	if drone == null or drone.get("inventory") == null:
		return false
	if drone.tutorial_mode:
		set_physics_process(false)
		set_process(false)
		return false
	var saved = drone.inventory.get(SAVE_KEY)
	if saved is Array and saved.size() == 4:
		for i in 4:
			health[i] = clampf(float(saved[i]), 0.0, 1.0)
	drone.contact_monitor = true
	drone.max_contacts_reported = maxi(drone.max_contacts_reported, 8)
	_prev_v = drone.linear_velocity
	_build_bench()
	_build_rattle()
	_started = true
	return true


# --- Physics -----------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not _try_start():
		return
	_t += delta
	_cooldown = maxf(_cooldown - delta, 0.0)
	if drone.dead or drone.is_paused() or drone.freeze or drone.has_meta("ui_hold"):
		# (frozen at a town computer, features/pc: no physics space to push)
		_prev_v = drone.linear_velocity
		_event_ticks = -1
		return
	var ball = drone.mass != drone.flight_mass
	_detect(delta, ball)
	if not ball:
		_apply_flight(delta)


func _detect(delta: float, ball: bool) -> void:
	var v = drone.linear_velocity
	var dv = v - _prev_v
	_prev_v = v
	var st = PhysicsServer3D.body_get_direct_state(drone.get_rid())
	var n = st.get_contact_count() if st else 0
	if n > 0:
		_contacts_work = true
	var point = Vector3.ZERO
	var normal = Vector3.ZERO
	var wsum = 0.0
	for i in n:
		var w = st.get_contact_impulse(i).length() + 1e-4
		point += st.get_contact_local_position(i) * w
		normal += st.get_contact_local_normal(i) * w
		wsum += w
	if wsum > 0.0:
		point /= wsum
	if ball:
		return
	# Without contact reports (another physics engine) fall back to the
	# velocity change alone, like figure_damage() does.
	var touching = n > 0 or not _contacts_work

	# --- Impacts: gather a hit over 3 ticks (bounce + depenetration spread it).
	if _event_ticks < 0 and _cooldown <= 0.0 and touching and dv.length() > impact_threshold * 0.6:
		_event_ticks = 0
		_event_dv = Vector3.ZERO
		_event_peak = 0.0
		_event_point = Vector3.ZERO
		_event_point_w = 0.0
		_event_normal = Vector3.ZERO
	if _event_ticks >= 0:
		_event_dv += dv
		_event_peak = maxf(_event_peak, dv.length())
		if wsum > 0.0:
			_event_point += point * wsum
			_event_point_w += wsum
			_event_normal += normal
		_event_ticks += 1
		if _event_ticks >= 3:
			_event_ticks = -1
			var strength = maxf(_event_dv.length(), _event_peak)
			if strength > impact_threshold:
				_cooldown = 0.15
				var dir = _event_dv.normalized() if _event_dv.length() > 0.01 else dv.normalized()
				var nrm = _event_normal.normalized() if _event_normal.length() > 0.01 else dir
				if nrm.dot(dir) < 0.0:
					nrm = -nrm
				var p = _event_point / _event_point_w if _event_point_w > 0.0 else drone.global_position - nrm * 0.04
				_impact(strength, nrm, p)
			return

	# --- Scrapes: sliding along something with the props.
	if n > 0 and not drone.landed and normal.length() > 0.01:
		var nn = normal.normalized()
		var slide = (v - nn * v.dot(nn)).length()
		if slide > scrape_speed and _cooldown <= 0.0:
			var amount = scrape_rate * (slide - scrape_speed) * delta
			_damage(_spread(nn, point), amount)
			_scrape_dirty = true
			_scrape_quiet = 0.0
	if _scrape_dirty:
		_scrape_quiet += delta
		if _scrape_quiet > 0.5:
			_scrape_dirty = false
			_changed(true)


## How much each prop takes of a hit. normal: from the surface into the
## drone (world). point: contact point (world) or Vector3.INF.
func _spread(normal: Vector3, point: Vector3) -> Array:
	var b = drone.global_transform.basis.orthonormalized()
	var nl = b.inverse() * normal
	var side = Vector2(-nl.x, -nl.z) # the side of the drone that hit
	var side_amount = clampf(side.length(), 0.0, 1.0)
	if point.is_finite():
		var off = b.inverse() * (point - drone.global_position)
		var o2 = Vector2(off.x, off.z)
		if o2.length() > 0.012:
			side = o2
	var w = [1.0, 1.0, 1.0, 1.0]
	if side.length() > 0.001:
		var sn = side.normalized()
		var mx = 0.0
		for i in 4:
			w[i] = pow(maxf(sn.dot(PROP_DIR[i]), 0.0), 2.0)
			mx = maxf(mx, w[i])
		for i in 4:
			w[i] = w[i] / mx if mx > 0.0 else 1.0
	var vert = belly_share if nl.y >= 0.0 else top_share
	var out = []
	for i in 4:
		out.append(side_amount * w[i] + (1.0 - side_amount) * vert)
	return out


func _impact(strength: float, normal: Vector3, point: Vector3) -> void:
	var x = clampf((strength - impact_threshold) / (impact_full - impact_threshold), 0.0, 1.0)
	var amount = pow(x, impact_exponent) * impact_max
	var shares = _spread(normal, point)
	var before = health.duplicate()
	_damage(shares, amount)
	_last_impact = {"dv": strength, "amount": amount, "shares": shares, "time": _t}
	var worst = -1
	var worst_drop = 0.0
	for i in 4:
		if before[i] - health[i] > worst_drop:
			worst_drop = before[i] - health[i]
			worst = i
	if worst >= 0 and worst_drop >= 0.04:
		_toast_damage(worst)
	_changed(true)


func _damage(shares: Array, amount: float) -> void:
	for i in 4:
		health[i] = clampf(health[i] - amount * float(shares[i]), 0.0, 1.0)


func _toast_damage(i: int) -> void:
	if _toast_cooldown > 0.0:
		return
	_toast_cooldown = 4.0
	var text = "Prop %s damaged: %d%%. It pulls %s now." % [PROPS[i], int(round(health[i] * 100.0)), _pull_text()]
	if worst_health() < 0.75:
		text += " Repair it at the pad bench or the shop."
	_message(text)
	_first_break_tip()


## The first chipped prop on a save: where repairs are, and how to get there.
func _first_break_tip() -> void:
	if drone == null or not (drone.get("inventory") is Dictionary):
		return
	var tips = drone.inventory.get("tips")
	if not (tips is Dictionary):
		tips = {}
		drone.inventory["tips"] = tips
	if tips.has("prop_break"):
		return
	tips["prop_break"] = true
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui == null or not ui.has_method("toast"):
		return
	await get_tree().create_timer(4.5).timeout
	if not is_instance_valid(ui):
		return
	ui.toast("A chipped prop makes the drone pull to one side. Umpqua Hobby & Drone, the shop beside your starting pad, repairs props.", 8.0)
	await get_tree().create_timer(8.5).timeout
	if not is_instance_valid(ui):
		return
	ui.toast("Long way back? Pause and choose 'Fast travel (map)': it flies you home, or to any relay tower you have restored.", 9.0)


## Push the drone toward the weak corner. drone.gd's rate loop pulls
## angular_velocity toward the commanded rate by k = 1 - exp(-dt / rate_response_time)
## each tick, after this runs. A push of d per tick added before that loop
## leaves a steady rate offset of d * (1 - k) / k; in angle mode the leveling
## loop (angle_level_gain deg/s per deg) holds that with a tilt error of
## d * (1 - k) / (k * gain). So d is solved from the tilt we want.
func _apply_flight(delta: float) -> void:
	var losses = [0.0, 0.0, 0.0, 0.0]
	var total = 0.0
	var worst = 0.0
	for i in 4:
		losses[i] = 1.0 - health[i]
		total += losses[i]
		worst = maxf(worst, losses[i])
	var thrust = clampf(absf(drone.motor_thrust) * drone.thrust_to_weight, 0.0, 1.5)
	var flying = drone.motors_powered and thrust > 0.02 and not (drone.landed and drone.touching_ground())
	_update_rattle(worst, thrust if flying else 0.0)
	if total < 0.001 or not flying:
		return
	var b = drone.global_transform.basis.orthonormalized()
	# Lost thrust, along the body's up axis, same factors as run_motors().
	var wash = 1.0 - drone.propwash_thrust_loss * drone.propwash_amount()
	drone.apply_central_force(-b.y * drone.motor_thrust * drone.get_max_throttle() * wash * thrust_loss_at_zero * total / 4.0)

	var k = 1.0 - exp(-delta / maxf(drone.rate_response_time, 0.001))
	var hold = (1.0 - k) / k
	var axis = Vector3.ZERO # body frame: x pitch, z roll
	var yaw = 0.0
	for i in 4:
		axis += Vector3(PROP_DIR[i].y, 0.0, -PROP_DIR[i].x) * losses[i]
		yaw += PROP_YAW[i] * losses[i]
	var tilt = minf(axis.length() * pull_deg, pull_max_deg)
	var push = Vector3.ZERO
	if axis.length() > 0.0001:
		var gain = drone.angle_level_gain
		if drone.is_acro() and not Input.is_action_pressed("aim"):
			gain *= acro_pull_scale
		push = axis.normalized() * deg_to_rad(tilt) * gain / hold
	push.y = deg_to_rad(yaw_drift_deg) * yaw / hold
	# Faint vibration from the chipped props.
	var wob = deg_to_rad(wobble_deg) * worst
	push.x += wob * (sin(_t * 53.0) + 0.6 * sin(_t * 87.0 + 1.1))
	push.z += wob * (sin(_t * 47.0 + 2.0) + 0.6 * sin(_t * 79.0))
	drone.angular_velocity += b * (push * thrust)


# --- Status ------------------------------------------------------------------------

func worst_health() -> float:
	return minf(minf(health[0], health[1]), minf(health[2], health[3]))


func is_damaged() -> bool:
	return worst_health() < 0.995


## Horizontal direction (body frame, x right, y back) the props pull toward
## and how hard (1.0 = one prop fully gone).
func pull_vector() -> Vector2:
	var p = Vector2.ZERO
	for i in 4:
		p += PROP_DIR[i] * (1.0 - health[i])
	return p


func _pull_text() -> String:
	var p = pull_vector()
	if p.length() < 0.05:
		return "evenly" if is_damaged() else ""
	var a = rad_to_deg(atan2(p.x, -p.y)) # 0 = forward, 90 = right
	var names = ["forward", "forward-right", "right", "back-right", "back", "back-left", "left", "forward-left"]
	return names[int(round(wrapf(a, 0.0, 360.0) / 45.0)) % 8]


func _yaw_text() -> String:
	var y = 0.0
	for i in 4:
		y += PROP_YAW[i] * (1.0 - health[i])
	if absf(y) < 0.05:
		return ""
	return "left" if y > 0.0 else "right"


func repair_price() -> int:
	var sum = 0
	for i in 4:
		sum += _prop_price(i)
	return mini(sum, price_replace_all)


func _prop_price(i: int) -> int:
	var loss = 1.0 - health[i]
	if loss < 0.005:
		return 0
	return maxi(1, int(ceil(loss * price_per_prop)))


## Contract for the unified HUD (top-right objective box) and anything else.
##   props          {"FL": 0..1, "FR": .., "RL": .., "RR": ..}  health per prop
##   health         [FL, FR, RL, RR] same numbers as an Array
##   damaged        bool, any prop below 99.5 %
##   worst          "FR"   weakest prop      worst_health  0..1
##   severity       "ok" | "worn" (>= 75 %) | "damaged" (>= 40 %) | "critical"
##   pull           "" | "right" | "forward-left" ... direction it drifts toward
##   pull_strength  0..1 (1 = one prop fully gone; tilt = pull_deg * this)
##   pull_tilt_deg  steady angle-mode tilt at hover, degrees
##   yaw_drift      "" | "left" | "right"
##   thrust_loss    0..thrust_loss_at_zero, fraction of total thrust lost
##   repair_cost    crystals to fix everything (0 = nothing to fix)
##   at_bench       bool, landed on the repair bench   repair_hold 0..1
##   bench_position Vector3 (world) of the pad repair bench
##   summary        "Props: FL 100% · FR 60% · RL 100% · RR 85%, pulling right"
##   short          "Props 60% · pulling right"  ("Props OK" when undamaged)
##   hint           what to do about it ("" when undamaged)
func get_status() -> Dictionary:
	var props = {}
	var parts = []
	var worst_i = 0
	for i in 4:
		props[PROPS[i]] = health[i]
		parts.append("%s %d%%" % [PROPS[i], int(round(health[i] * 100.0))])
		if health[i] < health[worst_i]:
			worst_i = i
	var wh = worst_health()
	var pull = _pull_text()
	var summary = "Props: " + " · ".join(parts)
	var short = "Props OK"
	if is_damaged():
		short = "Props %d%%" % int(round(wh * 100.0))
		if pull != "" and pull != "evenly":
			summary += ", pulling " + pull
			short += " · pulling " + pull
	var total = 0.0
	for i in 4:
		total += 1.0 - health[i]
	var severity = "ok"
	if is_damaged():
		severity = "worn" if wh >= 0.75 else ("damaged" if wh >= 0.4 else "critical")
	var cost = repair_price()
	return {
		"props": props,
		"health": health.duplicate(),
		"damaged": is_damaged(),
		"worst": PROPS[worst_i],
		"worst_health": wh,
		"severity": severity,
		"pull": pull if pull != "evenly" else "",
		"pull_strength": pull_vector().length(),
		"pull_tilt_deg": minf(pull_vector().length() * pull_deg, pull_max_deg),
		"yaw_drift": _yaw_text(),
		"thrust_loss": thrust_loss_at_zero * total / 4.0,
		"repair_cost": cost,
		"at_bench": at_bench,
		"repair_hold": clampf(repair_hold / repair_hold_time, 0.0, 1.0),
		"bench_position": bench_position,
		"summary": summary,
		"short": short,
		"hint": ("Repair: %d crystals at the pad bench (hold Interact) or the shop" % cost) if cost > 0 else "",
	}


# --- Repairs -----------------------------------------------------------------------

## Fit a spare to the worst prop (pause menu "Replace a prop"). False if
## nothing is damaged.
func replace_worst_prop() -> bool:
	var worst = 0
	for i in 4:
		if health[i] < health[worst]:
			worst = i
	if health[worst] >= 0.999:
		return false
	health[worst] = 1.0
	_changed(true)
	_message("Fitted a spare prop.")
	return true

func repair_all() -> void:
	health = [1.0, 1.0, 1.0, 1.0]
	_changed(true)


## Spend up to budget crystals, worst props first. Returns crystals spent.
func repair_with_budget(budget: int) -> int:
	if budget >= repair_price():
		var p = repair_price()
		repair_all()
		return p
	var order = [0, 1, 2, 3]
	order.sort_custom(func(a, b): return health[a] < health[b])
	var spent = 0
	for i in order:
		var full = _prop_price(i)
		if full <= 0:
			continue
		if budget - spent >= full:
			health[i] = 1.0
			spent += full
		else:
			var left = budget - spent
			if left > 0:
				health[i] = minf(1.0, health[i] + float(left) / float(price_per_prop))
				spent += left
			break
	_changed(true)
	return spent


## Shop hooks (shop_ui.gd, item "prop_repair for 0"). The shop charges.
func shop_price() -> int:
	return repair_price()


func shop_label() -> String:
	var parts = []
	for i in 4:
		if health[i] < 0.995:
			parts.append("%s %d%%" % [PROPS[i], int(round(health[i] * 100.0))])
	return "Repair props (" + ", ".join(parts) + ")"


func shop_buy() -> void:
	repair_all()
	_message("Props repaired. Flying straight again.")


func _crystals_have() -> int:
	return int(drone.inventory.get("crystals", 0)) + int(drone.inventory.get("bank", 0))


func _charge(n: int) -> void:
	var carried = int(drone.inventory.get("crystals", 0))
	if n <= carried:
		drone.inventory["crystals"] = carried - n
		return
	drone.inventory["crystals"] = 0
	drone.inventory["bank"] = int(drone.inventory.get("bank", 0)) - (n - carried)


func _process(delta: float) -> void:
	if not _started:
		return
	_toast_cooldown = maxf(_toast_cooldown - delta, 0.0)
	_bench_note = maxf(_bench_note - delta, 0.0)
	var ui = get_tree().get_first_node_in_group("ui_hud")
	var p = drone.global_position
	var flat = Vector2(p.x - bench_position.x, p.z - bench_position.z).length()
	var was = at_bench
	at_bench = not drone.dead and flat < bench_radius and absf(p.y - bench_position.y) < 1.2 and drone.landed
	var text = ""
	var progress = -1.0
	if at_bench:
		if not is_damaged():
			text = "Props are all at 100%. Nothing to repair."
			repair_hold = 0.0
		else:
			var cost = repair_price()
			var have = _crystals_have()
			if have <= 0:
				text = "Prop repair costs %d crystals and you have none. They still fly: collect a few crystals and come back." % cost
				repair_hold = 0.0
			else:
				if have >= cost:
					text = "Hold Interact to repair props: %d crystals" % cost
				else:
					text = "Hold Interact: spend your %d crystals fixing the worst props (full repair %d)" % [have, cost]
				if Input.is_action_pressed("interact") and not drone.is_paused():
					repair_hold += delta
				else:
					repair_hold = maxf(repair_hold - delta * 2.0, 0.0)
				progress = clampf(repair_hold / repair_hold_time, 0.0, 1.0)
				if repair_hold >= repair_hold_time:
					repair_hold = 0.0
					var spent = repair_with_budget(have)
					_charge(spent)
					drone.save_game()
					if is_damaged():
						_message("Spent %d crystals: %s. Bring %d more to finish." % [spent, get_status().summary, repair_price()])
					else:
						_message("Props repaired for %d crystals. Flying straight again." % spent)
					text = ""
	else:
		repair_hold = 0.0
	if ui:
		ui.set_prompt("prop_repair", text, progress)
	elif text != "" and (not was or _bench_note <= 0.0):
		_bench_note = 8.0
		world.message(text)
	if _bench_label:
		_bench_label.text = "PROP REPAIR\n" + ("hold Interact · %d crystals" % repair_price() if is_damaged() else "props OK")


func _changed(save: bool) -> void:
	var arr = []
	for h in health:
		arr.append(snappedf(h, 0.001))
	drone.inventory[SAVE_KEY] = arr
	if save:
		drone.save_game()
	props_changed.emit(get_status())


func _message(text: String) -> void:
	if world and world.has_method("message"):
		world.message(text)


# --- Debug / test API ----------------------------------------------------------------

func damage_prop(index: int, amount: float) -> void:
	health[index] = clampf(health[index] - amount, 0.0, 1.0)
	_changed(false)


func set_health(values: Array) -> void:
	for i in 4:
		health[i] = clampf(float(values[i]), 0.0, 1.0)
	_changed(false)


func last_impact() -> Dictionary:
	return _last_impact


# --- Bench and sound ---------------------------------------------------------------------

func _build_bench() -> void:
	var spawn = world.get_node_or_null("spawn")
	if spawn == null:
		return
	bench_position = spawn.global_position + bench_offset
	var bench = Node3D.new()
	bench.name = "repair_bench"
	add_child(bench)
	bench.global_position = bench_position
	var plate = MeshInstance3D.new()
	var pm = PlaneMesh.new()
	pm.size = Vector2(bench_radius * 2.0, bench_radius * 2.0) * 0.8
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.55, 0.12)
	mat.emission_enabled = true
	mat.emission = Color(0.9, 0.45, 0.08)
	mat.emission_energy_multiplier = 0.6
	mat.albedo_texture = _stripes()
	pm.material = mat
	plate.mesh = pm
	plate.position = Vector3(0, 0.03, 0)
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bench.add_child(plate)
	_bench_label = Label3D.new()
	_bench_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bench_label.position = Vector3(0, 1.3, 0)
	_bench_label.font_size = 64
	_bench_label.pixel_size = 0.004
	_bench_label.outline_size = 14
	_bench_label.modulate = Color(1.0, 0.8, 0.45)
	_bench_label.text = "PROP REPAIR"
	bench.add_child(_bench_label)


## Hazard-striped border so the bench reads as a service spot.
func _stripes() -> ImageTexture:
	var img = Image.create(64, 64, false, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			var edge = x < 8 or y < 8 or x >= 56 or y >= 56
			var c = Color(0.95, 0.6, 0.15)
			if edge:
				c = Color(0.08, 0.08, 0.08) if int((x + y) / 6) % 2 == 0 else Color(1.0, 0.8, 0.1)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## A chipped-prop buzz under the motor sound: rises with damage and throttle.
func _build_rattle() -> void:
	var rate = 22050
	var n = rate / 2 # 0.5 s loop; 180 Hz and 30 Hz divide it exactly
	var data = PackedByteArray()
	data.resize(n * 2)
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var t = float(i) / rate
		var saw = fmod(t * 180.0, 1.0) * 2.0 - 1.0
		var tick = pow(maxf(sin(TAU * 30.0 * t), 0.0), 6.0)
		var s = (0.45 * saw + 0.25 * sin(TAU * 360.0 * t)) * (0.35 + 0.65 * tick) + 0.08 * (rng.randf() * 2.0 - 1.0) * tick
		data.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 20000.0))
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	_rattle = AudioStreamPlayer.new()
	_rattle.stream = wav
	_rattle.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	_rattle.volume_db = -60.0
	add_child(_rattle)


func _update_rattle(worst: float, thrust: float) -> void:
	if _rattle == null:
		return
	var level = smoothstep(0.1, 1.0, worst) * clampf(thrust, 0.0, 1.0)
	if level < 0.02:
		if _rattle.playing:
			_rattle.stop()
		return
	if not _rattle.playing:
		_rattle.play()
	_rattle.volume_db = linear_to_db(level * 0.35)
	_rattle.pitch_scale = absf(drone.get_throttle() / 8.0) + 0.5
