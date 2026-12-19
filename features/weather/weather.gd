extends Node3D
## Weather: a forecast per in-game day, wind you fly against, and rain/snow
## that drains the shield of a drone flying in the open.
##
## Days. world.gd's day is 240 s of real time (sun at day_speed). At dawn
## (5 AM, when world's day_workflow starts the day) the next day is rolled
## with an RNG seeded from the save slot and the day number: mostly calm or
## breezy, some windy, some showery or rainy, rare storms, very rare snow.
## The forecast is announced. Rain comes in windows of in-game hours: clouds
## build for CLOUD_LEAD hours first, then the rain ramps in.
##
## Wind. A world wind vector (day base speed and direction, slow gusts and
## direction wander from noise), scaled at the drone by height above ground
## (log profile: ~30 % near the ground, 100 % at 40 m, a little more far up)
## and by shelter (rays upwind: hills, trees or buildings within LEE_DIST
## take up to 75 % off). It acts as air drag relative to moving air, with
## drone.gd's own coefficients: drone.gd already applies drag(v) against
## still air, so only drag(v - wind) - drag(v) is added here.
##
## Rain. Airborne, in the open (nothing within COVER_DIST overhead) and
## not underground: drone.draw_power(rain_drain * intensity) per second.
## Landed or under cover: no drain and normal recharge. If the shield runs
## out in the air the drone dies through drone.gd's own power_cell < 0 path.
## Above SNOW_LINE (or on a snow day) it snows instead: drains snow_scale as much.
##
## Instance features/weather/weather.tscn once under the "world" node.
## Status: get_tree().get_first_node_in_group("weather").get_status().

const WeatherFx = preload("res://features/weather/weather_fx.gd")
const WindIndicator = preload("res://features/weather/wind_indicator.gd")

signal day_rolled(day: int, plan: Dictionary)

const SURFACE_Y := -55.0     # below this the drone is underground (campaign.gd uses the same)
const SNOW_LINE := 300.0     # precipitation above this height falls as snow
const COVER_DIST := 80.0     # anything solid this close overhead keeps the rain off
const LEE_DIST := 25.0
const ROOF_DIST := 16.0      # indoor test: a roof this close straight overhead...
const SIDE_DIST := 18.0      # ...and walls/eaves this close up-and-out to the sides
const INDOOR_TIME := 0.35    # smoothing (s) so doorways don't flicker
const DAWN_HOUR := 5.0
const CLOUD_LEAD := 1.5      # in-game hours the clouds build before rain starts
const RAIN_RAMP := 0.6       # in-game hours for the rain to reach full strength

## Day types: weight, wind range (m/s at 40 m up), gust strength, cloud
## cover, peak precipitation (0..1), number of rain windows and their length
## in hours. Roseburg, Oregon: mostly mild, rain is common, snow is rare.
const DAY_TYPES := {
	# Playtest: "it rains too much and it's too windy too often": the hoop
	# courses and errands could not be finished before the shield ran out. Three
	# days in four are now fair flying weather, about one in six is wet, and the
	# rain comes in shorter spells.
	"calm":    {"weight": 40, "wind": [0.3, 1.5], "gust": 0.25, "cover": 0.1,  "precip": 0.0},
	"breezy":  {"weight": 35, "wind": [1.5, 3.2], "gust": 0.3,  "cover": 0.3,  "precip": 0.0},
	"windy":   {"weight": 7,  "wind": [4.0, 5.5], "gust": 0.4,  "cover": 0.45, "precip": 0.0},
	"showers": {"weight": 8,  "wind": [1.0, 3.0], "gust": 0.3,  "cover": 0.65, "precip": 0.4, "windows": [1, 2], "len": [1.0, 2.0]},
	"rainy":   {"weight": 6,  "wind": [1.5, 3.5], "gust": 0.35, "cover": 0.9,  "precip": 0.7, "windows": [1, 1], "len": [3.0, 5.0]},
	"storm":   {"weight": 2,  "wind": [5.5, 7.0], "gust": 0.5,  "cover": 1.0,  "precip": 1.0, "windows": [1, 1], "len": [2.5, 4.0]},
	"snow":    {"weight": 2,  "wind": [1.0, 3.0], "gust": 0.3,  "cover": 0.85, "precip": 0.6, "windows": [1, 1], "len": [4.0, 8.0], "snow": true},
}

@export_group("Wind")
## 1.0 = the drone's own drag coefficients (physically consistent). Lower
## to make wind push the drone less without changing its top speed.
@export_range(0.0, 2.0) var wind_coupling := 1.0
## Hard cap on the wind at the drone (m/s). The drone's top airspeed is
## ~10 m/s and holding station needs ~37 deg of tilt at 8 m/s.
@export var wind_max := 9.5
## Gust period is roughly 1 / gust_frequency seconds.
@export var gust_frequency := 0.12
@export var direction_wander_deg := 18.0
@export var ground_factor := 0.3      # wind fraction right at the ground
@export var full_wind_height := 40.0  # height above ground with full wind
@export_range(0.0, 1.0) var lee_strength := 0.75

@export_group("Rain")
## Power per second drained at full intensity (storm) while airborne in the
## open. Hovering costs ~1.6/s and recharges 1/s in the air, 25/s landed.
@export var rain_drain := 1.0
@export var snow_scale := 0.6
## Warn below this fraction of the shield while it drains.
@export var warn_fraction := 0.35

@export_group("Debug")
## Force a day type ("" = roll), for testing.
@export var force_type := ""
## Built-in wind indicator: "auto" shows it only while the unified HUD
## (features/ui, which draws wind in its card strip from get_status()) is
## absent; "always" / "never".
@export_enum("auto", "always", "never") var indicator_mode := "auto"
## Legacy switch: false is the same as indicator_mode = "never".
@export var show_indicator := true

var world: Node = null
var drone: RigidBody3D = null
var fx: Node = null
var indicator: Control = null

# Day plan
var day := 0
var plan := {}
var hour := 12.0
var _prev_hour := -1.0

# Live (smoothed) sky state
var cloud_cover := 0.0
var precip := 0.0           # 0..1 at the drone's location (0 underground)
var precip_world := 0.0     # 0..1 above ground
var is_snow := false
var base_wind_speed := 0.0
var base_wind_from := 225.0 # degrees, 0 = north (-Z), clockwise

# At the drone
var wind := Vector3.ZERO
var wind_speed := 0.0
var gust := 0.0
var height_above_ground := 10.0
var alt_factor := 1.0
var shelter := 0.0
var covered := false
## Indoors / under a roof (inside a building, the barn, the covered bridge):
## 0..1, smoothed. 1 = no wind on the drone, no rain or snow visuals, muffled
## ambience. indoor_drone is at the drone, indoor_cam at the camera, indoor
## the larger of the two (visuals follow the camera). See _cast_cover().
var indoor := 0.0
var indoor_drone := 0.0
var indoor_cam := 0.0
var _indoor_drone_target := 0.0
var _indoor_cam_target := 0.0
var _cover_tick := 0
var underground := false
var draining := false
var drain_rate := 0.0
var warning := ""

var _started := false
var _t := 0.0
var _noise := FastNoiseLite.new()
var _ray_i := 0
var _lee_hits := [0.0, 0.0, 0.0]
var _shelter_target := 0.0
var _h_target := 10.0
var _water_kill := false
var _rain_told := false
var _warn_told := false
var _forecast_pending := 3.0
var _debug_override = null
## Races hold the weather calm (hold_calm): owner, playtest: Jinx's first race
## in 7 m/s wind and a downpour could not be won. Keys of who is holding.
var _calm := {}
const CALM_WIND := 1.2      # m/s at 40 m: a breeze
const CALM_COVER := 0.25
const CALM_EASE := 1.5      # seconds: clears during a race countdown


func _ready() -> void:
	add_to_group("weather")
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 1.0
	_noise.seed = 1234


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
		set_process(false)
		set_physics_process(false)
		return false
	day = int(drone.inventory.get("weather_day", 0))
	hour = _world_hour()
	_prev_hour = hour
	_roll_day(day)
	# Start in the day's weather straight away (no transition on load).
	cloud_cover = _cover_target(_day_hour())
	precip_world = _precip_target(_day_hour())
	base_wind_speed = plan.wind
	base_wind_from = plan.from
	fx = WeatherFx.new()
	fx.name = "fx"
	add_child(fx)
	fx.setup(self)
	if show_indicator and indicator_mode != "never":
		var layer = CanvasLayer.new()
		layer.layer = 4
		layer.name = "wind_indicator_layer"
		add_child(layer)
		indicator = WindIndicator.new()
		indicator.weather = self
		indicator.anchor_left = 1.0
		indicator.anchor_right = 1.0
		indicator.offset_left = -16 - 176
		indicator.offset_right = -16
		indicator.offset_top = 380
		indicator.offset_bottom = 380 + 96
		layer.add_child(indicator)
	_started = true
	return true


# --- Days ---------------------------------------------------------------------------

func _world_hour() -> float:
	var ft = world.get("friendly_time")
	if ft == null:
		return hour
	var h = float(ft)
	if not world.get("friendly_time_am"):
		h += 12.0
	return fposmod(h, 24.0)


## Hours since this day's dawn, 0..24.
func _day_hour() -> float:
	return fposmod(hour - DAWN_HOUR, 24.0)


func _roll_day(d: int) -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = hash("weather:%s:%d" % [str(world.get("game_index")), d])
	var type = force_type
	if type == "" or not DAY_TYPES.has(type):
		var total = 0
		for k in DAY_TYPES:
			total += DAY_TYPES[k].weight
		var r = rng.randi_range(0, total - 1)
		for k in DAY_TYPES:
			r -= DAY_TYPES[k].weight
			if r < 0:
				type = k
				break
	var t = DAY_TYPES[type]
	# Prevailing winds: storms from the S/SW, fair days from the NW.
	var dirs = [225.0, 225.0, 200.0, 315.0, 315.0, 180.0, rng.randf_range(0.0, 360.0)]
	if t.precip > 0.0:
		dirs = [225.0, 200.0, 180.0, 245.0, 315.0]
	var from = fposmod(dirs[rng.randi_range(0, dirs.size() - 1)] + rng.randf_range(-25.0, 25.0), 360.0)
	var windows = []
	if t.precip > 0.0:
		var count = rng.randi_range(t.windows[0], t.windows[1])
		var start = rng.randf_range(2.0, 12.0)
		for i in count:
			var length = rng.randf_range(t.len[0], t.len[1])
			if start + length > 23.0:
				break
			windows.append([start, start + length])
			start += length + rng.randf_range(1.5, 4.0)
	plan = {"type": type, "wind": rng.randf_range(t.wind[0], t.wind[1]), "from": from,
		"gust": t.gust, "cover": t.cover, "precip": t.precip, "windows": windows,
		"snow": t.get("snow", false), "drift": rng.randf_range(-30.0, 30.0)}
	_noise.seed = rng.randi()
	day_rolled.emit(d, plan)


func _window_env(h: float, lead: float, ramp: float) -> float:
	var best = 0.0
	for w in plan.windows:
		var a = w[0]
		var b = w[1]
		var v = 0.0
		if h >= a - lead and h <= b + lead:
			v = minf(clampf((h - (a - lead)) / maxf(lead, 0.01), 0.0, 1.0), clampf(((b + lead) - h) / maxf(lead, 0.01), 0.0, 1.0))
		best = maxf(best, v)
	return best


func _cover_target(h: float) -> float:
	return clampf(maxf(plan.cover * (0.6 if plan.precip > 0.0 else 1.0), _window_env(h, CLOUD_LEAD, CLOUD_LEAD) * maxf(plan.cover, 0.85)), 0.0, 1.0)


func _precip_target(h: float) -> float:
	if plan.precip <= 0.0:
		return 0.0
	var best = 0.0
	for w in plan.windows:
		var v = minf(clampf((h - w[0]) / RAIN_RAMP, 0.0, 1.0), clampf((w[1] - h) / RAIN_RAMP, 0.0, 1.0))
		best = maxf(best, v)
	return best * plan.precip


func forecast_text() -> String:
	var dir = compass_name(plan.from)
	var w = plan.wind
	match plan.type:
		"calm":
			return "Forecast: calm and mostly clear today."
		"breezy":
			return "Forecast: breezy, %d m/s from the %s, stronger up high." % [roundi(w), dir]
		"windy":
			return "Forecast: windy, %d m/s from the %s and gusty up high. Fly low, or in the lee of hills and trees." % [roundi(w), dir]
	var when = ""
	if not plan.windows.is_empty():
		var a = plan.windows[0][0]
		var b = plan.windows[plan.windows.size() - 1][1]
		when = " from about %s to %s" % [_clock(a), _clock(b)]
	var drain = " It drains your shield while you fly in the open: land or find cover."
	match plan.type:
		"showers":
			return "Forecast: showers on and off%s, wind %d m/s from the %s.%s" % [when, roundi(w), dir, drain.replace("It", "Rain")]
		"rainy":
			return "Forecast: rain%s, wind %d m/s from the %s.%s" % [when, roundi(w), dir, drain.replace("It", "Rain")]
		"storm":
			return "Storm warning: heavy rain%s, gusts near 10 m/s up high from the %s.%s" % [when, dir, drain.replace("It", "Rain")]
		"snow":
			return "Forecast: snow%s, light wind from the %s.%s" % [when, dir, drain.replace("It", "Snow")]
	return ""


func _clock(day_h: float) -> String:
	var h = int(round(fposmod(day_h + DAWN_HOUR, 24.0)))
	if h == 0:
		return "midnight"
	if h == 12:
		return "noon"
	return "%d %s" % [h if h <= 12 else h - 12, "AM" if h < 12 else "PM"]


static func compass_name(deg: float) -> String:
	var names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	return names[int(round(fposmod(deg, 360.0) / 45.0)) % 8]


# --- Per frame ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _try_start():
		return
	hour = _world_hour()
	# Dawn: a new day.
	if _prev_hour >= 0.0 and _prev_hour < DAWN_HOUR and hour >= DAWN_HOUR and hour - _prev_hour < 2.0:
		day += 1
		drone.inventory["weather_day"] = day
		_roll_day(day)
		_forecast_pending = 0.5
	_prev_hour = hour
	if _forecast_pending > 0.0:
		_forecast_pending -= delta
		if _forecast_pending <= 0.0:
			if drone.global_position.y < -60.0:
				_forecast_pending = 5.0  # underground: hold the forecast until back on the surface
			else:
				_message(forecast_text())

	var dh = _day_hour()
	var k_cloud = 1.0 - exp(-delta / 12.0)
	var k_rain = 1.0 - exp(-delta / 6.0)
	if _debug_override != null:
		cloud_cover = lerpf(cloud_cover, _debug_override.cover, 1.0 - exp(-delta / 0.3))
		precip_world = lerpf(precip_world, _debug_override.precip, 1.0 - exp(-delta / 0.3))
		base_wind_speed = _debug_override.wind
		base_wind_from = _debug_override.from
	elif not _calm.is_empty():
		var k = 1.0 - exp(-delta / CALM_EASE)
		cloud_cover = lerpf(cloud_cover, minf(_cover_target(dh), CALM_COVER), k)
		precip_world = lerpf(precip_world, 0.0, k)
		if precip_world < 0.02:
			precip_world = 0.0
		base_wind_speed = lerpf(base_wind_speed, minf(plan.wind, CALM_WIND), k)
	else:
		cloud_cover = lerpf(cloud_cover, _cover_target(dh), k_cloud)
		precip_world = lerpf(precip_world, _precip_target(dh), k_rain)
		# Wind eases to the day's value and its direction drifts through the day.
		base_wind_speed = lerpf(base_wind_speed, plan.wind * (1.0 + 0.3 * precip_world / maxf(plan.precip, 0.01) * float(plan.precip > 0.0)), 1.0 - exp(-delta / 20.0))
		var target_from = plan.from + plan.drift * (dh / 24.0 - 0.5) * 2.0
		base_wind_from = fposmod(base_wind_from + wrapf(target_from - base_wind_from, -180.0, 180.0) * (1.0 - exp(-delta / 20.0)), 360.0)
	underground = drone.global_position.y < SURFACE_Y
	is_snow = plan.snow or drone.global_position.y > SNOW_LINE
	if _debug_override != null and _debug_override.has("snow"):
		is_snow = _debug_override.snow or drone.global_position.y > SNOW_LINE
	precip = 0.0 if underground else precip_world
	_update_warnings()


func _physics_process(delta: float) -> void:
	if not _started:
		return
	_t += delta
	_cast_ray()
	_cast_cover()
	var k_in = 1.0 - exp(-delta / INDOOR_TIME)
	indoor_drone = lerpf(indoor_drone, _indoor_drone_target, k_in)
	indoor_cam = lerpf(indoor_cam, _indoor_cam_target, k_in)
	indoor = maxf(indoor_drone, indoor_cam)
	shelter = lerpf(shelter, _shelter_target, 1.0 - exp(-delta * 2.0))
	height_above_ground = lerpf(height_above_ground, _h_target, 1.0 - exp(-delta * 4.0))
	_update_wind()
	if drone.dead or drone.is_paused():
		draining = false
		if drone.dead and _water_kill:
			_water_kill = false
			_message("Destroyed by the water! When your shield runs low in the rain, land or get under cover.")
		return
	_water_kill = false
	_apply_wind()
	_apply_rain(delta)


## World wind before the local (height / shelter) factors.
func world_wind() -> Vector3:
	var n = _noise.get_noise_1d(_t * gust_frequency * 10.0) # roughly -0.7..0.7
	gust = clampf(n * 1.5, -1.0, 1.0)
	var gusty = plan.get("gust", 0.3) * (0.3 if not _calm.is_empty() else 1.0)
	var speed = maxf(base_wind_speed * (1.0 + gusty * gust), 0.0)
	var from = deg_to_rad(base_wind_from + direction_wander_deg * _noise.get_noise_1d(500.0 + _t * gust_frequency * 2.5) * 1.4)
	# "From" north means it blows toward the south (+Z).
	return Vector3(-sin(from), 0.0, cos(from)) * speed


func _update_wind() -> void:
	var h = maxf(height_above_ground, 0.0)
	alt_factor = ground_factor + (1.0 - ground_factor) * clampf(log(1.0 + h / 1.5) / log(1.0 + full_wind_height / 1.5), 0.0, 1.0)
	alt_factor *= 1.0 + clampf((drone.global_position.y - (-30.0)) / 1500.0, 0.0, 0.3)
	var w = world_wind() * alt_factor * (1.0 - lee_strength * shelter)
	if _debug_override != null and _debug_override.get("exact", false):
		w = world_wind() # the override is the wind at the drone
	if underground:
		w = Vector3.ZERO
	w *= indoor_wind_scale()
	wind = w.limit_length(wind_max)
	wind_speed = wind.length()


## drone.gd's add_wind_push() drag for an air-relative velocity u.
func drone_drag(u: Vector3) -> Vector3:
	var speed = u.length()
	if speed < 0.001:
		return Vector3.ZERO
	var drag = (drone.linear_drag + drone.quadratic_drag * speed) * drone.flight_mass
	var down = minf(u.y, 0.0)
	var horizontal = u - Vector3(0, down, 0)
	return -horizontal * drag - Vector3(0, down, 0) * drag * drone.fall_drag_scale


## The extra force wind puts on the drone (drag(v) is already in drone.gd).
func wind_force(v: Vector3, w: Vector3) -> Vector3:
	return (drone_drag(v - w) - drone_drag(v)) * wind_coupling


func _apply_wind() -> void:
	if wind_speed < 0.01 or drone.mass != drone.flight_mass or not drone.can_process():
		return  # (held by the shop / bank window: its processing is off and it is out of the physics space)
	if drone.landed and drone.touching_ground():
		return
	drone.apply_central_force(wind_force(drone.linear_velocity, wind))


func _apply_rain(delta: float) -> void:
	# Not drone.landed: that is also true for a slow, low-throttle hover.
	var airborne = not drone.touching_ground()
	drain_rate = rain_drain * precip * (snow_scale if is_snow else 1.0)
	draining = drain_rate > 0.02 and airborne and not covered and indoor_drone < 0.5
	if not draining:
		return
	var amount = drain_rate * delta
	# drone.gd's on_ground() (slow + low throttle) gives the at-rest
	# recharge even in mid-air, e.g. the tick the motors cut out on an empty
	# shield. Out in the rain that would hold the shield just above zero
	# forever, so take that bonus back while really airborne.
	if drone.landed:
		amount += maxf(drone.power_gain_at_rest - drone.power_gain, 0.0) * delta
	drone.draw_power(amount)
	if drone.power_cell < 0.0:
		_water_kill = true


## One ray per tick, round robin: ground below, cover above, 3 upwind.
func _cast_ray() -> void:
	var space = get_world_3d().direct_space_state
	var p = drone.global_position
	var ex: Array[RID] = [drone.get_rid()]
	_ray_i = (_ray_i + 1) % 5
	match _ray_i:
		0:
			var q = PhysicsRayQueryParameters3D.create(p, p + Vector3(0, -300, 0))
			q.exclude = ex
			var r = space.intersect_ray(q)
			_h_target = p.y - r.position.y if not r.is_empty() else 150.0
		1:
			var q = PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.1, 0), p + Vector3(0, COVER_DIST, 0))
			q.exclude = ex
			q.hit_back_faces = true
			covered = not space.intersect_ray(q).is_empty()
		_:
			var j = _ray_i - 2
			var from = deg_to_rad(base_wind_from + (j - 1) * 25.0)
			var upwind = Vector3(sin(from), 0.0, -cos(from))
			var q = PhysicsRayQueryParameters3D.create(p, p + upwind * LEE_DIST)
			q.exclude = ex
			var r = space.intersect_ray(q)
			_lee_hits[j] = 0.0 if r.is_empty() else clampf(1.0 - p.distance_to(r.position) / LEE_DIST, 0.0, 1.0) * 0.5 + 0.5
			_shelter_target = (_lee_hits[0] + _lee_hits[1] + _lee_hits[2]) / 3.0


func _update_warnings() -> void:
	var ui = get_tree().get_first_node_in_group("ui_hud")
	var frac = drone.power_cell / maxf(drone.max_power_cell, 1.0)
	warning = ""
	if draining and frac < warn_fraction:
		warning = "Water is shorting your electronics, land or find cover!"
		if not _warn_told:
			_warn_told = true
			# The unified HUD already shows it on its warning line.
			if get_tree().get_first_node_in_group("ui_hud") == null:
				_message(warning)
	elif frac > warn_fraction + 0.1 or not draining:
		_warn_told = false
	var hud_adapter = ui != null and "weather_status" in ui
	# The unified HUD shows our shield_warning itself; only push it when
	# it's an older HUD without the weather adapter.
	if ui and not hud_adapter:
		ui.set_warning("weather_water", warning)
	if indicator:
		indicator.enabled = indicator_mode == "always" or not hud_adapter
	if draining and not _rain_told:
		_rain_told = true
		_message(("Snow" if is_snow else "Rain") + " is draining your shield while you fly in the open. Land or get under cover to recharge.")
	if precip_world < 0.02:
		_rain_told = false


func _message(text: String) -> void:
	if text != "" and world and world.has_method("message"):
		world.message(text)


# --- Status -------------------------------------------------------------------------------

## Indoor test, alternating the drone and the camera each tick: one short
## ray straight up plus four rays up-and-out (N/E/S/W at ~50 deg). A roof
## overhead alone (an open shed, a bridge deck) is 0.6; a roof plus walls or
## eaves on at least two sides (a building, the barn, the covered bridge) is
## 1.0. No roof: 0. Smoothed in _physics_process.
func _cast_cover() -> void:
	_cover_tick += 1
	var on_cam = _cover_tick % 2 == 1
	var p = drone.global_position
	if on_cam:
		var cam = get_viewport().get_camera_3d()
		if cam == null:
			_indoor_cam_target = _indoor_drone_target
			return
		p = cam.global_position
	var target = cover_at(p)
	if on_cam:
		_indoor_cam_target = target
	else:
		_indoor_drone_target = target


## 0 (open sky), 0.6 (roof only) or 1 (roof and walls) at a point.
func cover_at(p: Vector3) -> float:
	var space = get_world_3d().direct_space_state
	var ex: Array[RID] = [drone.get_rid()]
	var hit = func(dir: Vector3, dist: float) -> bool:
		var q = PhysicsRayQueryParameters3D.create(p + dir * 0.05, p + dir * dist)
		q.exclude = ex
		q.hit_back_faces = true
		return not space.intersect_ray(q).is_empty()
	if not hit.call(Vector3.UP, ROOF_DIST):
		return 0.0
	var sides = 0
	for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		if hit.call((d + Vector3(0, 1.2, 0)).normalized(), SIDE_DIST):
			sides += 1
	return 1.0 if sides >= 2 else 0.6


## Wind multiplier at the drone: 0 indoors, 1 in the open.
func indoor_wind_scale() -> float:
	return clampf(1.0 - indoor_drone * 1.15, 0.0, 1.0)


## Contract (all keys always present):
##   day            int, in-game day number (saved as inventory["weather_day"])
##   type           "calm" | "breezy" | "windy" | "showers" | "rainy" | "storm" | "snow"
##   forecast       today's forecast sentence
##   wind           Vector3 world wind at the drone (m/s, the way the air moves)
##   wind_speed     float m/s at the drone (what it fights)
##   wind_from_deg  compass degrees the wind comes FROM (0 = N = -Z, 90 = E)
##   wind_from      "SW" etc.
##   wind_rel_angle radians the wind blows TOWARD, relative to the camera's
##                  view (0 = straight ahead/away from you, +PI/2 = to the
##                  right): draw an arrow rotated by this, up = forward
##   wind_dir       Vector3, same as wind (features/ui adapter name)
##   gust           m/s, the gust peak to expect here now
##   gust_factor    -1..1 (gusting above / below the mean right now)
##   condition      "calm" | "breezy" | "windy" | "rain" | "snow" | "storm" (live)
##   shield_warning same as warning (features/ui adapter name)
##   shelter        0..1 (lee of hills / trees / buildings)
##   height_above_ground  m
##   precip         "none" | "rain" | "snow"    precip_intensity 0..1
##   cloud_cover    0..1
##   covered        bool, roof overhead      underground  bool
##   indoor         0..1, inside / under a roof (no wind, no rain visuals)
##   draining       bool, the shield is draining now    drain_rate  power/s
##   warning        "" or "Water is shorting your electronics, land or find cover!"
##   summary        "Wind 4.2 m/s from SW · Rain (shield draining)"
func get_status() -> Dictionary:
	if not _started:
		return {"day": 0, "type": "calm", "forecast": "", "wind": Vector3.ZERO, "wind_speed": 0.0,
			"wind_from_deg": 0.0, "wind_from": "N", "wind_rel_angle": 0.0, "gust": 0.0, "shelter": 0.0,
			"height_above_ground": 0.0, "precip": "none", "precip_intensity": 0.0, "cloud_cover": 0.0,
			"covered": false, "indoor": 0.0, "underground": false, "draining": false, "drain_rate": 0.0, "warning": "", "summary": "",
			"wind_dir": Vector3.ZERO, "gust_factor": 0.0, "condition": "calm", "shield_warning": ""}
	var from_deg = fposmod(rad_to_deg(atan2(-wind.x, wind.z)), 360.0) if wind_speed > 0.01 else base_wind_from
	var kind = "none"
	if precip > 0.03:
		kind = "snow" if is_snow else "rain"
	var parts = []
	if wind_speed >= 0.5:
		parts.append("Wind %.1f m/s from %s" % [wind_speed, compass_name(from_deg)])
	else:
		parts.append("Calm")
	if kind != "none":
		var word = ("Snow" if kind == "snow" else ("Heavy rain" if precip > 0.8 else ("Rain" if precip > 0.3 else "Drizzle")))
		if draining:
			word += " (shield draining)"
		elif covered or indoor > 0.5:
			word += " (sheltered)"
		parts.append(word)
	return {
		"day": day,
		"type": plan.type,
		"forecast": forecast_text(),
		"wind": wind,
		"wind_speed": wind_speed,
		"wind_from_deg": from_deg,
		"wind_from": compass_name(from_deg),
		"wind_rel_angle": wind_rel_angle(),
		"wind_dir": wind,
		"gust": gust_peak(),
		"gust_factor": gust,
		"condition": condition(),
		"shield_warning": warning,
		"shelter": shelter,
		"height_above_ground": height_above_ground,
		"precip": kind,
		"precip_intensity": precip,
		"cloud_cover": cloud_cover,
		"covered": covered,
		"indoor": indoor,
		"underground": underground,
		"draining": draining,
		"drain_rate": drain_rate if draining else 0.0,
		"warning": warning,
		"summary": " · ".join(parts),
	}


func gust_peak() -> float:
	var local = alt_factor * (1.0 - lee_strength * shelter) * indoor_wind_scale()
	if underground:
		return 0.0
	return minf(base_wind_speed * (1.0 + plan.get("gust", 0.3)) * local, wind_max)


func condition() -> String:
	if precip > 0.03:
		if is_snow:
			return "snow"
		return "storm" if plan.type == "storm" and precip > 0.6 else "rain"
	if wind_speed < 1.5:
		return "calm"
	return "breezy" if wind_speed < 4.5 else "windy"


## Direction the wind blows toward, relative to the view: 0 = away from the
## camera (ahead), clockwise positive.
func wind_rel_angle() -> float:
	var cam = get_viewport().get_camera_3d()
	var basis = cam.global_transform.basis if cam else drone.global_transform.basis
	var fwd = -basis.z
	if Vector2(fwd.x, fwd.z).length() < 0.05:
		fwd = basis.y if fwd.y < 0.0 else -basis.y
	var heading = atan2(fwd.x, -fwd.z)
	var toward = atan2(wind.x, -wind.z)
	return wrapf(toward - heading, -PI, PI)


# --- Calm for races ---------------------------------------------------------------------

## A race (Jinx, timed gates, hoop runs) holds the weather fair: no rain, a
## breeze at most, few clouds, eased in over a couple of seconds. Every hold
## is keyed; the day's own weather returns (at its usual pace) when the last
## one lets go.
func hold_calm(key: String, on: bool) -> void:
	if on:
		_calm[key] = true
	else:
		_calm.erase(key)


func is_calm_held() -> bool:
	return not _calm.is_empty()


# --- Debug / test API ----------------------------------------------------------------------

## Override the weather: wind m/s (at 40 m), from-degrees, precip 0..1,
## cloud cover 0..1, snow. Pass null via clear_override() to go back to the day plan.
## exact = true: wind_mps is the wind at the drone (no height / shelter factors).
func set_override(wind_mps: float, from_deg: float, precip_amount: float, cover: float, snow := false, exact := false) -> void:
	_debug_override = {"wind": wind_mps, "from": from_deg, "precip": precip_amount, "cover": cover, "snow": snow, "exact": exact}


func clear_override() -> void:
	_debug_override = null


func set_gusts_enabled(on: bool) -> void:
	plan.gust = DAY_TYPES[plan.type].gust if on else 0.0
	direction_wander_deg = 18.0 if on else 0.0
