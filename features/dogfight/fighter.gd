extends Node3D
## One whoop in a dogfight: the shared book-keeping (hit points, pickups in
## effect, score) for the club pilots (whoop.gd) and for the player's seat
## (player_fighter.gd). Positions are world positions; `arena` is arena.gd.

const Data = preload("res://features/dogfight/arena_data.gd")

var arena = null
var fid := 0
var display := ""
var pilot_name := ""
var tagline := ""
var color := Color.WHITE
var team := 0                 # 0: on nobody's side. Same non-zero number: allies.
var is_seat := false          # the player's place in the match
var max_hp := 100.0
var hp := 100.0
var shield := 0               # hits the bubble still soaks up
var fx := {}                  # pickup id -> seconds left (or trigger pulls left, for a pickup whose POWERUPS row has `shots`)
var triple_volley := false    # the pull gun_fired() just counted throws three pellets
var seekers := 0
var alive := true
var down_t := 0.0             # seconds until relaunch (while knocked out)
var protect := 0.0            # just launched: cannot be hit
var stun := 0.0
var vel := Vector3.ZERO
var pad := 0                  # which launch pad is home
# Score sheet.
var kos := 0
var falls := 0
var score := 0.0
var shots := 0
var hits := 0
var last_hit_by = null
var last_hit_t := -99.0
var recent_damage := 0.0      # decays: "I am being shot at right now"
var stat_damage := 0.0         # hit points lost over the whole match
var carried_hits := 0         # hits taken while carrying the shuttle
# Gun heat (venues whose rules have heat_max > 0; see arena_data.gd VENUES).
var heat := 0.0               # one per trigger pull, cooling when the trigger rests
var overheated := false       # locked out until the heat is back down to heat_resume
var _heat_idle := 0.0         # seconds since the last shot


func pos() -> Vector3:
	return global_position


func hit_radius() -> float:
	var r = Data.SEAT_RADIUS if is_seat else Data.WHOOP_RADIUS
	return r * (0.5 if fx.has("mini") else 1.0)


func has_fx(id: String) -> bool:
	return fx.has(id)


func enemy_of(o) -> bool:
	return o != self and (team == 0 or o.team != team)


## A pellet or round landed. Returns true if that knocked this whoop out.
func take_hit(amount: float, from, point: Vector3) -> bool:
	if not alive or protect > 0.0 or arena == null or not arena.fighting():
		return false
	if from != null and from != self:
		last_hit_by = from
		last_hit_t = arena.clock
		from.hits += 1
		if from.has_method("note_hit"):
			from.note_hit(from.pos().distance_to(pos()))
	arena.on_hit(self, from, point)
	if shield > 0:
		shield -= 1
		if shield <= 0:
			fx.erase("shield")
		_on_shield_hit(point)
		return false
	hp -= amount
	stat_damage += amount
	arena.telemetry.hit(self, from, amount)
	recent_damage += amount
	_on_hurt(amount, from, point)
	if hp <= 0.0:
		hp = 0.0
		knock_out(from)
		return true
	return false


func knock_out(by) -> void:
	if not alive:
		return
	alive = false
	falls += 1
	fx.clear()
	shield = 0
	seekers = 0
	stun = 0.0
	down_t = Data.RELAUNCH_TIME
	_fx_changed()
	_on_knocked_out()
	arena.on_knockout(self, by)


## Back on the pad, full hit points, briefly untouchable.
func relaunch(at: Vector3, yaw: float) -> void:
	alive = true
	hp = max_hp
	shield = 0
	fx.clear()
	seekers = 0
	stun = 0.0
	recent_damage = 0.0
	carried_hits = 0
	protect = Data.PROTECT_TIME
	vel = Vector3.ZERO
	heat = 0.0
	overheated = false
	_heat_idle = 0.0
	_fx_changed()
	_on_relaunch(at, yaw)
	if arena != null and arena.online == "host":
		arena.net.send_event("place", [fid, at - arena.global_position, yaw])


func give(id: String) -> void:
	var info = Data.POWERUPS[id]
	var r: Dictionary = _rules()
	match id:
		"repair":
			hp = minf(max_hp, hp + float(r.repair_hp) * Data.HP_SCALE)
		"shield":
			shield = int(r.shield_hits)
			fx[id] = float(info.time)
		"seeker":
			seekers = Data.SEEKER_AMMO
		"emp":
			arena.emp(self)
		_:
			fx[id] = float(info.time)
	_fx_changed()


func tick_common(delta: float) -> void:
	protect = maxf(0.0, protect - delta)
	stun = maxf(0.0, stun - delta)
	recent_damage = maxf(0.0, recent_damage - delta * 18.0)
	if heat > 0.0:
		var r: Dictionary = _rules()
		_heat_idle += delta
		if _heat_idle >= float(r.heat_delay):
			heat = maxf(0.0, heat - float(r.heat_cool) * delta)
		if overheated and heat <= float(r.heat_resume):
			overheated = false
			_heat_changed()
	if not fx.is_empty():
		var gone = []
		for k in fx:
			if Data.POWERUPS[k].has("shots"):
				continue          # counted in trigger pulls (gun_fired)
			fx[k] -= delta
			if fx[k] <= 0.0:
				gone.append(k)
		for k in gone:
			fx.erase(k)
			if k == "shield":
				shield = 0
		if not gone.is_empty():
			_fx_changed()


func _rules() -> Dictionary:
	return arena.rules if arena != null else Data.rules("gym")


## False while the gun is locked out by heat.
func gun_ready() -> bool:
	return not overheated


## One trigger pull (however many pellets it throws).
func gun_fired() -> void:
	var r: Dictionary = _rules()
	# TRIPLE SHOT lasts a number of pulls, not seconds.
	triple_volley = fx.has("triple")
	if triple_volley:
		fx["triple"] -= 1.0
		if fx["triple"] <= 0.0:
			fx.erase("triple")
		_fx_changed()
	_heat_idle = 0.0
	if float(r.heat_max) <= 0.0 or (bool(r.rapid_cools) and fx.has("rapid")):
		return
	heat += 1.0
	if heat >= float(r.heat_max):
		heat = float(r.heat_max)
		if not overheated:
			overheated = true
			_heat_changed()


## Seconds until an overheated gun fires again (0 when it is ready).
func heat_wait() -> float:
	if not overheated:
		return 0.0
	var r: Dictionary = _rules()
	return maxf(float(r.heat_delay) - _heat_idle, 0.0) + maxf(heat - float(r.heat_resume), 0.0) / maxf(float(r.heat_cool), 0.001)


func fire_rate_mult() -> float:
	return 2.0 if fx.has("rapid") else 1.0


func accuracy() -> float:
	return 100.0 * hits / maxf(1.0, float(shots))


# --- For the two kinds of whoop to fill in ------------------------------------------
func _on_hurt(_amount: float, _from, _point: Vector3) -> void:
	pass

func _on_shield_hit(_point: Vector3) -> void:
	pass

func _on_knocked_out() -> void:
	pass

func _on_relaunch(_at: Vector3, _yaw: float) -> void:
	pass

func _fx_changed() -> void:
	pass

## A paintball has marked this whoop (venues whose rules say `paint`).
func show_paint(_col: Color) -> void:
	pass

## The gun has just locked out, or come back.
func _heat_changed() -> void:
	pass

## Where this fighter's gun is pointing (others watch it to know when to duck).
func aim_vector() -> Vector3:
	return Vector3.ZERO

func set_frozen(_on: bool) -> void:
	pass

func set_stunned(seconds: float) -> void:
	stun = maxf(stun, seconds)
