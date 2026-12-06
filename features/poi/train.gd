extends Node3D
## The Cow Creek log train: a locomotive, four log cars and a caboose that
## cross the trestle between the two tunnel portals every minute or so,
## alternating direction. Built once with features/indoor/builder.gd (one
## mesh, no collision) and moved along the track (local x of the POI).
##
## Telegraphed: the horn (long, long, short, long) sounds while the train is
## still deep in the tunnel, ~5 s before it rolls out, and the rumble grows.
## A drone the train touches is knocked aside and up with a small battery
## cost: never a crash, never a kill (the velocity change is applied after
## the drone's crash check so it doesn't count as an impact).
##
## Only animates while the drone is within ACTIVE_RANGE (poi.gd calls
## poi_tick every 0.25 s); otherwise it is hidden and costs nothing.

const Builder = preload("res://features/indoor/builder.gd")
const Kit = preload("res://features/poi/poi_kit.gd")

const SPEED := 8.5
const ACTIVE_RANGE := 450.0
const FIRST_WAIT := 5.0
const WAIT := 24.0
const LEAD := 40.0           # metres of hidden run-up before the darkness
const KNOCK_COST := 8.0
const KNOCK_COOLDOWN := 1.5
const HALF_W := 1.65
const HEIGHT := 5.0

const BODY := Color("#c8512f")
const FRAME := Color("#2a2a2a")
const STRIPE := Color("#e6c02e")
const GLASS := Color("#20262b")
const LIGHT := Color("#fff4c9")
const TRUCK := Color("#2f2f30")
const CAR := Color("#4a3f37")
const STEEL := Color("#5f6468")
const BARK := Color("#5c4330")
const BARK_2 := Color("#6e5238")
const SAWN := Color("#d9b77f")
const CABOOSE := Color("#a8322a")
const ROOF := Color("#3a3a3a")

var manager = null
var x_min := -100.0          # darkness (hidden beyond) on either end
var x_max := 100.0
var length := 0.0
var state := "idle"
var wait := FIRST_WAIT
var dir := 1.0
var head := 0.0
var active := false
var runs := 0                # for tests
var knocks := 0
var _knock_cool := 0.0
var _warned := false
var horn: AudioStreamPlayer3D
var rumble: AudioStreamPlayer3D

static var _horn_stream: AudioStreamWAV = null
static var _rumble_stream: AudioStreamWAV = null


func setup_track(a: float, b: float) -> void:
	x_min = a
	x_max = b


func setup_poi(mgr, _state: Dictionary) -> void:
	manager = mgr


## Called from the trestle build (a worker thread, off-tree): the meshes
## and the generated sounds.
func build_geometry() -> void:
	var b = Builder.new(self, null, 1916)
	b.visibility_end = 600.0
	b.kinds = {
		BODY: b.K_PAINTED_METAL, FRAME: b.K_METAL, STRIPE: b.K_PAINTED_METAL, GLASS: b.K_PLAIN, TRUCK: b.K_METAL,
		CAR: b.K_RUST, STEEL: b.K_METAL, BARK: b.K_WOOD, BARK_2: b.K_WOOD, SAWN: b.K_PLANKS,
		CABOOSE: b.K_PAINTED_WOOD, ROOF: b.K_CORRUGATED,
	}
	var x = _loco(b, 0.0)
	for k in 4:
		x = _log_car(b, x - 1.0, k)
	x = _caboose(b, x - 1.0)
	length = -x
	b.finish()
	for c in get_children():
		if c is GeometryInstance3D:
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_horn()
	_rumble()


func _ready() -> void:
	if length <= 0.0:
		build_geometry()
	horn = AudioStreamPlayer3D.new()
	horn.name = "horn"
	horn.stream = _horn()
	horn.position = Vector3(-4.0, 4.6, 0)
	horn.unit_size = 40.0
	horn.max_distance = 700.0
	horn.volume_db = 2.0
	add_child(horn)
	rumble = AudioStreamPlayer3D.new()
	rumble.name = "rumble"
	rumble.stream = _rumble()
	rumble.position = Vector3(-length * 0.3, 1.0, 0)
	rumble.unit_size = 14.0
	rumble.max_distance = 260.0
	rumble.volume_db = -2.0
	add_child(rumble)
	visible = false
	set_physics_process(false)


## poi.gd, every 0.25 s while the POI is streamed in.
func poi_tick(_drone_pos: Vector3, dist: float) -> void:
	var on = dist < ACTIVE_RANGE
	if on == active:
		return
	active = on
	if not active:
		_stop()
	else:
		wait = FIRST_WAIT
		state = "idle"
		set_physics_process(true)


func _stop() -> void:
	state = "idle"
	visible = false
	if rumble:
		rumble.stop()
	set_physics_process(false)


func start_run() -> void:
	state = "run"
	runs += 1
	_warned = false
	head = (x_min - LEAD) if dir > 0.0 else (x_max + LEAD)
	rotation.y = 0.0 if dir > 0.0 else PI
	position = Vector3(head, 0.0, 0.0)
	visible = true
	horn.play()
	rumble.play()


func _physics_process(delta: float) -> void:
	if not active:
		return
	if state == "idle":
		wait -= delta
		if wait <= 0.0:
			start_run()
		return
	head += dir * SPEED * delta
	position.x = head
	var tail = head - dir * length
	if (dir > 0.0 and tail > x_max + 2.0) or (dir < 0.0 and tail < x_min - 2.0):
		state = "idle"
		wait = WAIT
		dir = -dir
		visible = false
		rumble.stop()
		return
	_check_drone(delta)


func _check_drone(delta: float) -> void:
	if _knock_cool > 0.0:
		_knock_cool -= delta
	var drone = manager.drone if manager else null
	if drone == null or not is_instance_valid(drone) or drone.get("dead"):
		return
	var lp = to_local(drone.global_position)
	if not _warned and lp.length() < 200.0:
		_warned = true
		manager.toast("A train horn echoes from the tunnel!", 2.5)
	if _knock_cool > 0.0:
		return
	var m = 0.3
	if lp.x > 0.6 + m or lp.x < -length - m or absf(lp.z) > HALF_W + m or lp.y < -0.5 or lp.y > HEIGHT + m:
		return
	_knock_cool = KNOCK_COOLDOWN
	knocks += 1
	var bs = global_transform.basis
	var side = bs.z * (1.0 if lp.z >= 0.0 else -1.0)
	var v = side * 6.5 + Vector3.UP * 3.5 + bs.x * SPEED * 0.6
	drone.linear_velocity = v
	if "last_velocity" in drone:
		drone.last_velocity = v      # not an impact: no crash damage on top
	drone.global_position += side * 0.35
	if "power_cell" in drone:
		drone.power_cell = maxf(minf(drone.power_cell, 5.0), drone.power_cell - KNOCK_COST)
	if "shake" in drone:
		drone.shake = 0.35
	var shield = drone.get_node_or_null("shield_sound")
	if shield:
		shield.play()
	manager.toast("Knocked aside by the train! -%d battery" % int(KNOCK_COST), 2.5)


# --- Geometry (the train faces +x, head at x = 0) ------------------------------------------

static func _trucks(b, x0: float, x1: float):
	for tx in [x0 + 2.2, x1 - 2.2]:
		b.cube(tx - 1.4, tx + 1.4, 0.25, 0.95, -1.1, 1.1, TRUCK, false)
		for wx in [-0.85, 0.85]:
			for sz in [-1.0, 1.0]:
				b.box(Vector3(0.62, 0.62, 0.1), Vector3(tx + wx, 0.48, sz * 0.78), STEEL, Vector3(0, 0, 45), false)


func _loco(b, x: float) -> float:
	var x0 = x - 17.0
	_trucks(b, x0, x)
	b.cube(x0, x, 0.95, 1.45, -1.5, 1.5, FRAME, false)
	b.cube(x0, x, 1.25, 1.4, -1.52, 1.52, STRIPE, false)
	b.cube(x0 + 0.8, x - 5.5, 1.45, 3.9, -1.05, 1.05, BODY, false)
	for k in 4:
		var fx = x0 + 2.0 + k * 2.6
		b.cube(fx - 0.5, fx + 0.5, 3.9, 4.0, -0.5, 0.5, FRAME, false)
	b.cube(x - 12.0, x - 11.4, 3.9, 4.25, -0.25, 0.25, FRAME, false)
	b.cube(x - 5.5, x - 2.2, 1.45, 4.3, -1.45, 1.45, BODY, false)
	b.cube(x - 5.6, x - 2.1, 4.3, 4.45, -1.5, 1.5, FRAME, false)
	for sz in [-1.0, 1.0]:
		b.cube(x - 5.0, x - 2.7, 2.9, 3.9, sz * 1.45 - 0.02, sz * 1.45 + 0.02, GLASS, false)
	b.cube(x - 2.22, x - 2.18, 2.9, 3.95, -1.25, -0.15, GLASS, false)
	b.cube(x - 2.22, x - 2.18, 2.9, 3.95, 0.15, 1.25, GLASS, false)
	b.cube(x - 2.2, x - 0.3, 1.45, 2.9, -1.0, 1.0, BODY, false)
	b.cube(x - 0.32, x - 0.28, 2.0, 2.6, -0.8, 0.8, STRIPE, false)
	b.glow(x - 0.3, x - 0.22, 2.45, 2.75, -0.15, 0.15, LIGHT)
	b.glow(x - 2.15, x - 2.1, 4.0, 4.25, -0.2, 0.2, LIGHT)
	b.glow(x - 0.3, x - 0.24, 1.2, 1.35, -1.2, -0.95, LIGHT)
	b.glow(x - 0.3, x - 0.24, 1.2, 1.35, 0.95, 1.2, LIGHT)
	b.box(Vector3(0.5, 0.9, 2.8), Vector3(x + 0.05, 0.7, 0.0), STRIPE, Vector3(0, 0, -20), false)
	for sz in [-1.0, 1.0]:
		b.cube(x0 + 0.5, x - 0.5, 2.35, 2.4, sz * 1.42 - 0.025, sz * 1.42 + 0.025, STRIPE, false)
	var l = b.label("1916", Vector3(x - 3.85, 3.4, 1.47), 0.0, 0.006, Color(1, 0.95, 0.8))
	l.visibility_range_end = 60.0
	var l2 = b.label("UMPQUA VALLEY", Vector3(x - 10.5, 2.8, 1.07), 0.0, 0.007, Color(1, 0.9, 0.5))
	l2.visibility_range_end = 70.0
	return x0


func _log_car(b, x: float, k: int) -> float:
	var x0 = x - 14.0
	_trucks(b, x0, x)
	b.cube(x0, x, 0.95, 1.35, -1.4, 1.4, CAR, false)
	for bx in [x0 + 0.25, x - 0.25]:
		b.cube(bx - 0.15, bx + 0.15, 1.35, 4.0, -1.4, 1.4, CAR, false)
	for sx in range(5):
		var px = x0 + 1.5 + sx * 2.75
		for sz in [-1.0, 1.0]:
			b.cube(px - 0.07, px + 0.07, 1.35, 3.3, sz * 1.38 - 0.07, sz * 1.38 + 0.07, STEEL, false)
	var logs = [[-0.8, 0.0], [0.0, 0.0], [0.8, 0.0], [-0.4, 0.75], [0.4, 0.75]]
	if k % 2 == 1:
		logs.append([0.0, 1.45])
	for i in logs.size():
		var lg = logs[i]
		var r = 0.4 + 0.05 * ((i + k) % 3)
		Kit.log_xy(b, Vector3(x0 + 0.7, 1.35 + r + lg[1], lg[0]), Vector3(x - 0.7, 1.35 + r + lg[1], lg[0]), r,
			BARK if (i + k) % 2 == 0 else BARK_2, false, SAWN)
	return x0


func _caboose(b, x: float) -> float:
	var x0 = x - 10.0
	_trucks(b, x0, x)
	b.cube(x0, x, 0.95, 1.4, -1.45, 1.45, FRAME, false)
	b.cube(x0 + 1.2, x - 1.2, 1.4, 4.0, -1.4, 1.4, CABOOSE, false)
	b.cube(x0 + 1.0, x - 1.0, 4.0, 4.15, -1.5, 1.5, ROOF, false)
	b.cube(x0 + 3.6, x - 3.6, 4.15, 5.1, -1.2, 1.2, CABOOSE, false)
	b.cube(x0 + 3.5, x - 3.5, 5.1, 5.2, -1.3, 1.3, ROOF, false)
	for sz in [-1.0, 1.0]:
		for wx in [x0 + 2.2, x - 2.2]:
			b.glow(wx - 0.35, wx + 0.35, 2.5, 3.2, sz * 1.4 - 0.02, sz * 1.4 + 0.02, Color("#ffd98a"))
		b.cube(x0 + 3.8, x - 3.8, 4.4, 4.9, sz * 1.2 - 0.02, sz * 1.2 + 0.02, GLASS, false)
	for ex in [x0 + 0.1, x - 0.1]:
		for sz in [-1.0, 1.0]:
			b.cube(ex - 0.04, ex + 0.04, 1.4, 2.5, sz * 1.35 - 0.04, sz * 1.35 + 0.04, STRIPE, false)
	b.glow(x0 + 0.02, x0 + 0.08, 3.4, 3.6, -0.15, 0.15, Color("#ff3a2a"))
	return x0


# --- Sounds ----------------------------------------------------------------------------------

static func _horn() -> AudioStreamWAV:
	if _horn_stream:
		return _horn_stream
	var rate = 22050
	var pattern = [[1.2, true], [0.25, false], [1.2, true], [0.25, false], [0.45, true], [0.25, false], [1.7, true]]
	var total = 0.0
	for p in pattern:
		total += p[0]
	var n = int(total * rate)
	var bytes = PackedByteArray()
	bytes.resize(n * 2)
	var freqs = [311.1, 370.0, 415.3, 493.9]
	var i = 0
	for p in pattern:
		var m = int(p[0] * rate)
		for j in m:
			var t = float(j) / rate
			var s = 0.0
			if p[1]:
				var env = minf(1.0, t / 0.06) * minf(1.0, (p[0] - t) / 0.12)
				for f in freqs:
					var ph = fmod(f * t * (1.0 + 0.003 * sin(TAU * 5.0 * t)), 1.0)
					s += (ph * 2.0 - 1.0) * 0.5 + sin(TAU * f * t) * 0.5
				s *= env * 0.16
			bytes.encode_s16(i * 2, int(clampf(s, -1.0, 1.0) * 30000.0))
			i += 1
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = bytes
	_horn_stream = w
	return w


static func _rumble() -> AudioStreamWAV:
	if _rumble_stream:
		return _rumble_stream
	var rate = 22050
	var secs = 2.2
	var n = int(secs * rate)
	var bytes = PackedByteArray()
	bytes.resize(n * 2)
	var rng = RandomNumberGenerator.new()
	rng.seed = 77
	var brown = 0.0
	for i in n:
		var t = float(i) / rate
		brown = clampf(brown * 0.995 + rng.randf_range(-1.0, 1.0) * 0.05, -1.0, 1.0)
		var s = brown * 0.9
		# Wheel clacks over rail joints: a pair every 1.1 s.
		for c in [0.0, 0.16, 1.1, 1.26]:
			var dt = t - c
			if dt >= 0.0 and dt < 0.08:
				s += sin(TAU * 95.0 * dt) * exp(-dt * 50.0) * 0.8
		bytes.encode_s16(i * 2, int(clampf(s * 0.7, -1.0, 1.0) * 30000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = bytes
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	_rumble_stream = w
	return w
