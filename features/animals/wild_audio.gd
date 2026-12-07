extends RefCounted
## Synthesized Umpqua wildlife calls (no audio assets): an elk bugle, cow
## barks, turkey gobbles and alarm putts, eagle chitters, osprey whistles,
## splashes, a bear's huff, jaw pop and roar, a moo, a snort, a hiss, a caw, a camera shutter, and a looping riffle.
##
## Each sound is a piecewise-linear pitch curve over a few harmonics, plus
## low-passed noise, vibrato and tremolo, under a piecewise envelope.
## prewarm() builds them all on a WorkerThreadPool task when the animals
## manager starts; stream(key) waits for that task (it is long done by the
## first spawn) and returns the cached AudioStreamWAV. Every stream carries
## the same "norm_db" meta as animal_mesh.gd chirps, so Kit.player() levels it.

const RATE := 22050

## key -> [duration, pitch points [[t 0..1, Hz]...], options]
const DEFS := {
	"bugle": [2.3, [[0.0, 170.0], [0.1, 230.0], [0.2, 650.0], [0.42, 1450.0], [0.6, 1720.0],
			[0.74, 1650.0], [0.8, 950.0], [0.87, 330.0], [1.0, 240.0]],
			{"harm": [1.0, 0.3, 0.12], "noise": 0.1, "lp": 0.3, "vib": [6.0, 0.018],
			"trem": [9.0, 0.9, 0.84], "env": [[0.0, 0.0], [0.04, 0.45], [0.16, 0.35], [0.24, 1.0],
			[0.74, 1.0], [0.8, 0.5], [0.88, 0.8], [1.0, 0.0]]}],
	"elk_bark": [0.32, [[0.0, 720.0], [0.3, 620.0], [1.0, 380.0]],
			{"harm": [1.0, 0.4, 0.2], "noise": 0.3, "lp": 0.4, "env": [[0.0, 0.0], [0.08, 1.0], [1.0, 0.0]]}],
	"calf_mew": [0.45, [[0.0, 880.0], [0.5, 1150.0], [1.0, 780.0]],
			{"harm": [1.0, 0.3], "noise": 0.05, "vib": [7.0, 0.02]}],
	"gobble": [0.85, [[0.0, 760.0], [0.25, 690.0], [1.0, 470.0]],
			{"harm": [1.0, 0.65, 0.4, 0.2], "noise": 0.12, "lp": 0.5, "vib": [17.0, 0.22],
			"trem": [15.0, 0.85, 0.0], "env": [[0.0, 0.0], [0.05, 1.0], [0.7, 0.9], [1.0, 0.0]]}],
	"putt": [0.08, [[0.0, 1250.0], [1.0, 800.0]],
			{"harm": [1.0, 0.4], "noise": 0.3, "lp": 0.6, "env": [[0.0, 0.0], [0.1, 1.0], [1.0, 0.0]]}],
	"eagle": [1.2, [[0.0, 3100.0], [0.2, 3300.0], [1.0, 2200.0]],
			{"harm": [1.0, 0.25], "noise": 0.06, "trem": [8.5, 1.0, 0.0],
			"env": [[0.0, 0.0], [0.05, 1.0], [0.7, 0.8], [1.0, 0.0]]}],
	"osprey": [0.95, [[0.0, 1500.0], [0.5, 1950.0], [1.0, 1750.0]],
			{"harm": [1.0, 0.2], "noise": 0.05, "trem": [6.0, 1.0, 0.0]}],
	"splash": [0.5, [[0.0, 300.0], [1.0, 120.0]],
			{"harm": [0.15], "noise": 1.0, "lp": 0.35, "env": [[0.0, 0.0], [0.03, 1.0], [0.25, 0.5], [1.0, 0.0]]}],
	"huff": [0.38, [[0.0, 95.0], [1.0, 70.0]],
			{"harm": [0.5, 0.3], "noise": 1.0, "lp": 0.07, "env": [[0.0, 0.0], [0.12, 1.0], [0.4, 0.6], [1.0, 0.0]]}],
	"jaw_pop": [0.07, [[0.0, 420.0], [1.0, 300.0]],
			{"harm": [1.0], "noise": 0.6, "lp": 0.5, "env": [[0.0, 0.0], [0.05, 1.0], [1.0, 0.0]]}],
	"shutter": [0.14, [[0.0, 2000.0], [1.0, 1500.0]],
			{"harm": [0.2], "noise": 0.9, "lp": 0.7, "trem": [28.0, 1.0, 0.0],
			"env": [[0.0, 1.0], [1.0, 0.0]]}],
	"riffle": [2.0, [[0.0, 0.0], [1.0, 0.0]],
			{"harm": [], "noise": 1.0, "lp": 0.12, "loop": true, "env": [[0.0, 1.0], [1.0, 1.0]]}],
	"roar": [1.25, [[0.0, 150.0], [0.2, 128.0], [0.7, 100.0], [1.0, 72.0]],
			{"harm": [1.0, 0.7, 0.5, 0.3, 0.2], "noise": 0.5, "lp": 0.16, "vib": [11.0, 0.05],
			"trem": [31.0, 0.5, 0.0], "env": [[0.0, 0.0], [0.08, 1.0], [0.7, 0.9], [1.0, 0.0]]}],
	"moo": [1.4, [[0.0, 135.0], [0.15, 185.0], [0.7, 172.0], [1.0, 118.0]],
			{"harm": [1.0, 0.75, 0.5, 0.3, 0.15], "noise": 0.05, "lp": 0.4, "vib": [5.0, 0.015],
			"env": [[0.0, 0.0], [0.12, 0.8], [0.6, 1.0], [1.0, 0.0]]}],
	"snort": [0.28, [[0.0, 210.0], [1.0, 120.0]],
			{"harm": [0.4, 0.2], "noise": 1.0, "lp": 0.3, "env": [[0.0, 0.0], [0.06, 1.0], [0.3, 0.5], [1.0, 0.0]]}],
	"hiss": [0.75, [[0.0, 3000.0], [1.0, 2600.0]],
			{"harm": [0.05], "noise": 1.0, "lp": 0.9, "env": [[0.0, 0.0], [0.08, 1.0], [0.6, 0.8], [1.0, 0.0]]}],
	"caw": [0.3, [[0.0, 640.0], [0.3, 600.0], [1.0, 470.0]],
			{"harm": [1.0, 0.8, 0.6, 0.4], "noise": 0.35, "lp": 0.6, "trem": [55.0, 0.5, 0.0],
			"env": [[0.0, 0.0], [0.06, 1.0], [0.7, 0.8], [1.0, 0.0]]}],
	"wingbeats": [0.7, [[0.0, 260.0], [1.0, 110.0]],
			{"harm": [0.2], "noise": 0.9, "lp": 0.25, "trem": [22.0, 1.0, 0.0]}],
}

static var _cache := {}
static var _mutex := Mutex.new()
static var _task := -1


## Starts building every sound on a worker thread (safe to call many times).
static func prewarm() -> void:
	if _task >= 0 or not _cache.is_empty():
		return
	_task = WorkerThreadPool.add_task(_build_all, false, "wild_audio")


static func _build_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9171
	for key in DEFS:
		var w := _synth(DEFS[key], rng)
		_mutex.lock()
		_cache[key] = w
		_mutex.unlock()


static func stream(key: String) -> AudioStreamWAV:
	_mutex.lock()
	var w = _cache.get(key)
	_mutex.unlock()
	if w != null:
		return w
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -2
		return _cache.get(key)
	# No prewarm (tests): build just this one here.
	var rng := RandomNumberGenerator.new()
	w = _synth(DEFS[key], rng)
	_cache[key] = w
	return w


static func _curve(pts: Array, t: float) -> float:
	if t <= pts[0][0]:
		return pts[0][1]
	for i in range(1, pts.size()):
		if t <= pts[i][0]:
			var a: Array = pts[i - 1]
			var b: Array = pts[i]
			return lerpf(a[1], b[1], (t - a[0]) / maxf(b[0] - a[0], 0.0001))
	return pts[pts.size() - 1][1]


static func _synth(def: Array, rng: RandomNumberGenerator) -> AudioStreamWAV:
	var dur: float = def[0]
	var pitch: Array = def[1]
	var o: Dictionary = def[2]
	var harm: Array = o.get("harm", [1.0])
	var noise: float = o.get("noise", 0.0)
	var lp: float = o.get("lp", 1.0)
	var vib: Array = o.get("vib", [0.0, 0.0])
	var trem: Array = o.get("trem", [0.0, 0.0, 0.0])   # rate, depth, from t
	var env_pts: Array = o.get("env", [[0.0, 0.0], [0.08, 1.0], [0.6, 0.8], [1.0, 0.0]])
	var loop: bool = o.get("loop", false)
	var n := int(dur * RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var nz := 0.0
	var sum := 0.0
	var hsum := 0.0
	for h in harm:
		hsum += absf(h)
	hsum = maxf(hsum, 1.0)
	for i in n:
		var t := float(i) / n
		var secs := float(i) / RATE
		var f := _curve(pitch, t)
		if vib[0] > 0.0:
			f *= 1.0 + sin(TAU * vib[0] * secs) * vib[1]
		phase += TAU * f / RATE
		var s := 0.0
		for k in harm.size():
			s += sin(phase * (k + 1)) * harm[k]
		s /= hsum
		nz += (rng.randf_range(-1.0, 1.0) - nz) * lp
		s = s * (1.0 - noise) + nz * noise * (1.0 / sqrt(maxf(lp, 0.05)) * 0.5 if lp < 1.0 else 1.0)
		var env := _curve(env_pts, t)
		if trem[0] > 0.0 and t >= trem[2]:
			s *= 1.0 - trem[1] * (0.5 + 0.5 * sin(TAU * trem[0] * secs))
		var v := clampf(s * env * 0.7, -1.0, 1.0)
		sum += v * v
		data.encode_s16(i * 2, int(v * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = n
	w.set_meta("norm_db", -20.0 - linear_to_db(sqrt(sum / maxf(n, 1))))
	return w
