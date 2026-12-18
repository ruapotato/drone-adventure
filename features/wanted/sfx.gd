extends RefCounted
## Generated sounds for the wanted system and breakable props (no assets).
## Every stream is synthesised once on first use and cached.
##
##   Sfx.stream(kind) -> AudioStreamWAV
##   Sfx.play3d(host, kind, pos, volume_db = 0, pitch = 1, max_distance = 60)
##   Sfx.play2d(host, kind, volume_db = 0, pitch = 1)
## Kinds: ow, hey, eep (people squeaks), siren (loop), radio0..2, honk,
## glass, ceramic, clatter, tonk (metal dent), net (launch thump), tangle,
## rotor (loop), whine (loop, interceptor), beep, impound (comedic jingle),
## pop (balloon-ish), spark, crunch (furniture breaking), thud (a knock).
## All players go to the SFX bus.

const RATE := 22050

static var _cache := {}


static func stream(kind: String) -> AudioStreamWAV:
	if not _cache.has(kind):
		_cache[kind] = _make(kind)
	return _cache[kind]


## A one-shot positional sound; the player frees itself when done.
static func play3d(host: Node, kind: String, pos: Vector3, volume_db := 0.0, pitch := 1.0, max_distance := 60.0) -> AudioStreamPlayer3D:
	if host == null or not host.is_inside_tree():
		return null
	var p = AudioStreamPlayer3D.new()
	p.stream = stream(kind)
	p.bus = &"SFX"
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.max_distance = max_distance
	p.unit_size = 6.0
	p.attenuation_filter_cutoff_hz = 9000.0
	host.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	return p


static func play2d(host: Node, kind: String, volume_db := 0.0, pitch := 1.0) -> AudioStreamPlayer:
	if host == null or not host.is_inside_tree():
		return null
	var p = AudioStreamPlayer.new()
	p.stream = stream(kind)
	p.bus = &"SFX"
	p.volume_db = volume_db
	p.pitch_scale = pitch
	host.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
	return p


# --- Synthesis -----------------------------------------------------------------------

static func _wav(buf: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes = PackedByteArray()
	bytes.resize(buf.size() * 2)
	var peak = 0.0001
	for v in buf:
		peak = maxf(peak, absf(v))
	var g = minf(1.0, 0.9 / peak)
	for i in buf.size():
		bytes.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w


static func _buf(seconds: float) -> PackedFloat32Array:
	var b = PackedFloat32Array()
	b.resize(int(seconds * RATE))
	return b


## Two-pole resonator (band pass) state machine over a buffer, in place, with a
## per-sample centre frequency callback f(t) and bandwidth bw.
static func _resonate(src: PackedFloat32Array, f: Callable, bw: float) -> PackedFloat32Array:
	var out = PackedFloat32Array()
	out.resize(src.size())
	var y1 = 0.0
	var y2 = 0.0
	var r = exp(-PI * bw / RATE)
	for i in src.size():
		var fc: float = f.call(float(i) / RATE)
		var c = 2.0 * r * cos(TAU * fc / RATE)
		var y = (1.0 - r) * src[i] + c * y1 - r * r * y2
		y2 = y1
		y1 = y
		out[i] = y
	return out


## A cartoon voice: a glottal saw through two formants. f0, f1, f2 are
## Callables of the normalised time u (0..1).
static func _voice(seconds: float, f0: Callable, f1: Callable, f2: Callable, breath := 0.0) -> PackedFloat32Array:
	var n = int(seconds * RATE)
	var src = PackedFloat32Array()
	src.resize(n)
	var ph = 0.0
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	for i in n:
		var u = float(i) / n
		ph = fposmod(ph + f0.call(u) / RATE, 1.0)
		var saw = 2.0 * ph - 1.0
		var h = breath * (1.0 - smoothstep(0.0, 0.18, u))
		src[i] = saw * (1.0 - h) + rng.randf_range(-1.0, 1.0) * h * 1.5
	var a = _resonate(src, func(t): return f1.call(t * RATE / n), 160.0)
	var b = _resonate(src, func(t): return f2.call(t * RATE / n), 220.0)
	var out = PackedFloat32Array()
	out.resize(n)
	for i in n:
		var u = float(i) / n
		var env = smoothstep(0.0, 0.06, u) * (1.0 - smoothstep(0.7, 1.0, u))
		out[i] = (a[i] * 1.0 + b[i] * 0.6) * env
	return out


static func _make(kind: String) -> AudioStreamWAV:
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(kind)
	match kind:
		"ow":
			return _wav(_voice(0.32, func(u): return 330.0 + 230.0 * sin(PI * minf(u * 1.4, 1.0)) - 80.0 * u,
				func(u): return lerpf(780.0, 430.0, u), func(u): return lerpf(1250.0, 820.0, u)))
		"hey":
			return _wav(_voice(0.34, func(u): return 280.0 + 160.0 * smoothstep(0.1, 0.6, u),
				func(u): return lerpf(560.0, 380.0, u), func(u): return lerpf(1850.0, 2300.0, u), 0.7))
		"eep":
			return _wav(_voice(0.22, func(u): return 520.0 + 380.0 * u,
				func(u): return 420.0, func(u): return 2300.0))
		"siren":
			# Wail: 2 cycles of a slow rise/fall in 4 s (loops seamlessly).
			var b = _buf(4.0)
			var ph = 0.0
			for i in b.size():
				var t = float(i) / RATE
				var f = 950.0 - 350.0 * cos(TAU * t / 2.0)
				ph = fposmod(ph + f / RATE, 1.0)
				b[i] = sin(TAU * ph) * 0.7 + sin(TAU * ph * 2.0) * 0.2 + (1.0 if ph < 0.5 else -1.0) * 0.08
			return _wav(b, true)
		"radio0", "radio1", "radio2":
			rng.seed = hash(kind) + 11
			var b = _buf(1.5)
			var n = b.size()
			# Squelch chirp, a garbled babble, a closing click.
			var seg_f0 = 160.0
			var ph = 0.0
			var nf = 0.0
			for i in n:
				var t = float(i) / RATE
				if i % 1800 == 0:
					seg_f0 = rng.randf_range(120.0, 210.0)
				ph = fposmod(ph + seg_f0 * (1.0 + 0.1 * sin(t * 31.0)) / RATE, 1.0)
				var syll = 0.5 + 0.5 * sin(t * TAU * rng.randf_range(4.5, 5.5) * 0.0 + t * 30.0)
				nf = nf * 0.6 + rng.randf_range(-1.0, 1.0) * 0.4
				var v = (2.0 * ph - 1.0) * syll * 0.6 + nf * 0.35
				if t < 0.06:
					v = sin(TAU * (1800.0 + 9000.0 * t) * t) * 0.6 + nf * 0.5
				elif t > 1.42:
					v = nf * 0.8
				b[i] = v
			b = _resonate(b, func(_t): return 1700.0, 1400.0)
			return _wav(b)
		"honk":
			var b = _buf(0.55)
			for i in b.size():
				var t = float(i) / RATE
				var env = smoothstep(0.0, 0.02, t) * (1.0 - smoothstep(0.45, 0.55, t))
				var v = signf(sin(TAU * 350.0 * t)) * 0.5 + signf(sin(TAU * 440.0 * t)) * 0.5
				b[i] = v * env
			return _wav(_resonate(b, func(_t): return 900.0, 1800.0))
		"glass":
			var b = _buf(0.9)
			for i in int(0.05 * RATE):
				b[i] += rng.randf_range(-1.0, 1.0) * (1.0 - float(i) / (0.05 * RATE))
			for k in 26:
				var t0 = rng.randf() * rng.randf() * 0.7
				var f = rng.randf_range(2600.0, 7200.0)
				var amp = rng.randf_range(0.15, 0.5)
				var s0 = int(t0 * RATE)
				for i in range(s0, mini(b.size(), s0 + int(0.12 * RATE))):
					var t = float(i - s0) / RATE
					b[i] += sin(TAU * f * t) * amp * exp(-t * 45.0)
			return _wav(b)
		"ceramic":
			var b = _buf(0.55)
			for k in 3:
				var t0 = k * 0.035
				var s0 = int(t0 * RATE)
				for p in [1900.0, 2870.0, 4100.0]:
					var f = p * rng.randf_range(0.9, 1.1)
					for i in range(s0, mini(b.size(), s0 + int(0.2 * RATE))):
						var t = float(i - s0) / RATE
						b[i] += sin(TAU * f * t) * exp(-t * 30.0) * 0.4
			var nf = 0.0
			for i in int(0.4 * RATE):
				var t = float(i) / RATE
				nf = nf * 0.3 + rng.randf_range(-1.0, 1.0) * 0.7
				b[i] += nf * exp(-t * 9.0) * (0.6 if rng.randf() < 0.3 else 0.2)
			return _wav(b)
		"clatter":
			var b = _buf(0.6)
			for k in 4:
				var t0 = [0.0, 0.11, 0.19, 0.3][k]
				var s0 = int(t0 * RATE)
				var f = rng.randf_range(180.0, 380.0)
				for i in range(s0, mini(b.size(), s0 + int(0.15 * RATE))):
					var t = float(i - s0) / RATE
					b[i] += (sin(TAU * f * t) + 0.5 * sin(TAU * f * 2.7 * t)) * exp(-t * 35.0) * (1.0 - k * 0.2)
					b[i] += rng.randf_range(-1.0, 1.0) * exp(-t * 90.0) * 0.5
			return _wav(b)
		"tonk":
			var b = _buf(0.45)
			for p in [820.0, 1270.0, 1930.0, 2650.0]:
				for i in b.size():
					var t = float(i) / RATE
					b[i] += sin(TAU * p * t) * exp(-t * (9.0 + p / 300.0)) * 0.3
			for i in int(0.03 * RATE):
				b[i] += rng.randf_range(-1.0, 1.0) * 0.6
			return _wav(b)
		"net":
			var b = _buf(0.35)
			var ph = 0.0
			for i in b.size():
				var t = float(i) / RATE
				ph += lerpf(170.0, 55.0, minf(t / 0.2, 1.0)) / RATE
				b[i] = sin(TAU * ph) * exp(-t * 10.0) + rng.randf_range(-1.0, 1.0) * exp(-t * 30.0) * 0.5
			return _wav(b)
		"tangle":
			var b = _buf(0.5)
			var nf = 0.0
			for i in b.size():
				var t = float(i) / RATE
				nf = nf * 0.85 + rng.randf_range(-1.0, 1.0) * 0.15
				b[i] = nf * 3.0 * (0.5 + 0.5 * sin(t * 70.0)) * exp(-t * 4.0)
			return _wav(b)
		"rotor":
			# 18 blade slaps per second in exactly 1 s (loops), turbine whine.
			var b = _buf(1.0)
			var nf = 0.0
			for i in b.size():
				var t = float(i) / RATE
				var bp = fposmod(t * 18.0, 1.0)
				var slap = exp(-bp * 14.0)
				nf = nf * 0.7 + rng.randf_range(-1.0, 1.0) * 0.3
				b[i] = nf * (0.35 + slap * 1.4) + sin(TAU * 18.0 * t) * slap * 0.9 + sin(TAU * 1100.0 * t) * 0.04
			return _wav(b, true)
		"whine":
			# Interceptor props: 0.5 s, integer cycles (loops).
			var b = _buf(0.5)
			for i in b.size():
				var t = float(i) / RATE
				var am = 0.8 + 0.2 * sin(TAU * 40.0 * t)
				var v = 0.0
				for hn in [1, 2, 3, 5]:
					v += sin(TAU * 280.0 * hn * t) / hn
				b[i] = v * am * 0.5
			return _wav(b, true)
		"beep":
			var b = _buf(0.12)
			for i in b.size():
				var t = float(i) / RATE
				b[i] = signf(sin(TAU * 1250.0 * t)) * 0.4 * (1.0 - smoothstep(0.08, 0.12, t))
			return _wav(b)
		"impound":
			# Sad trombone: wah, wah, wah, waaah.
			var notes = [[0.0, 0.3, 311.0], [0.32, 0.3, 293.0], [0.64, 0.3, 277.0], [0.98, 0.9, 261.0]]
			var b = _buf(2.0)
			for nt in notes:
				var s0 = int(nt[0] * RATE)
				var ln = int(nt[1] * RATE)
				var ph = 0.0
				for i in range(s0, mini(b.size(), s0 + ln)):
					var t = float(i - s0) / RATE
					var vib = 1.0 + (0.025 * sin(TAU * 6.0 * t) if nt[1] > 0.5 else 0.0)
					ph = fposmod(ph + nt[2] * vib / RATE, 1.0)
					var env = smoothstep(0.0, 0.04, t) * (1.0 - smoothstep(nt[1] - 0.08, nt[1], t))
					b[i] += (2.0 * ph - 1.0) * env * 0.5
			return _wav(_resonate(b, func(_t): return 700.0, 900.0))
		"pop":
			var b = _buf(0.15)
			for i in b.size():
				var t = float(i) / RATE
				b[i] = rng.randf_range(-1.0, 1.0) * exp(-t * 60.0)
			return _wav(b)
		"spark":
			var b = _buf(0.3)
			for i in b.size():
				var t = float(i) / RATE
				b[i] = rng.randf_range(-1.0, 1.0) * exp(-t * 18.0) * (1.0 if rng.randf() < 0.4 else 0.2)
			return _wav(_resonate(b, func(_t): return 4200.0, 3000.0))
		"crunch":
			# Furniture giving way: a splintering crack, a low collapse, bits.
			var b = _buf(1.1)
			var nf = 0.0
			for i in int(0.25 * RATE):
				var t = float(i) / RATE
				nf = nf * 0.55 + rng.randf_range(-1.0, 1.0) * 0.45
				b[i] += nf * exp(-t * 14.0) * (1.0 if rng.randf() < 0.35 else 0.3)
			for k in 7:
				var s0 = int((0.05 + rng.randf() * 0.7) * RATE)
				var f = rng.randf_range(140.0, 420.0)
				for i in range(s0, mini(b.size(), s0 + int(0.16 * RATE))):
					var t = float(i - s0) / RATE
					b[i] += (sin(TAU * f * t) + 0.4 * sin(TAU * f * 2.3 * t)) * exp(-t * 30.0) * 0.55
			for i in int(0.5 * RATE):
				var t = float(i) / RATE
				b[i] += sin(TAU * (75.0 - 30.0 * t) * t) * exp(-t * 7.0) * 0.8
			return _wav(b)
		"thud":
			# A round hitting solid furniture: a dull knock.
			var b = _buf(0.22)
			for i in b.size():
				var t = float(i) / RATE
				b[i] = sin(TAU * (190.0 - 120.0 * t) * t) * exp(-t * 28.0) + rng.randf_range(-1.0, 1.0) * exp(-t * 120.0) * 0.4
			return _wav(b)
	return _wav(_buf(0.05))
