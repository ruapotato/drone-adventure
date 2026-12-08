extends Node3D
## Things to play with in the Candy City: the machinery behind every toy
## and secret that reacts to the drone, and the outdoor toys themselves.
## (candy_homes.gd uses the same machinery for the one-offs inside houses.)
##
## Machinery (all positions in city space):
##   zone(p, r, fn, hold)      fn() when the drone comes within r (after `hold` s)
##   button(p, r, fn)          fn(point) when the drone bumps it or a round hits it
##   anim(p, range, fn)        fn(delta) every frame while the drone is in range
##   phys(p, range, fn)        fn(p0, p1, delta) every physics tick in range
##   on_tag(tag, fn)           fn(item, world_pos) when a breakable with that tag breaks
##   dyn(mesh, p, size, col)   one moving piece (a MeshInstance3D of a kit primitive)
##   gate(...) / open_gate(g)  a solid slab that slides away
##   egg(id) / count(key, n, id)   candy_eggs.gd finds (they count and save)
## The toys: gong (Peppermint Point), gumball run and the Sugar Geode under
## it (Gingerbread Row), see-saw and marshmallow trampoline (Cocoa Falls),
## wind farm (Observation Deck), Floss-O-Matic (Speedway), the crypt and its
## lever (Recipe Rest), soda-bottle organ (Fizz Rock), bubblegum blower
## (Jawbreaker Rock), dance floor (Sprinkle Square), wobbling jelly (Picnic
## Crumb), and two licorice zip lines.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const C = preload("res://features/candy_city/candy_palette.gd")
const Breakables = preload("res://features/candy_city/candy_breakables.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const Graphics = preload("res://graphics.gd")

const NEAR := 30.0
const SCALE := [1.0, 1.122, 1.26, 1.335, 1.498, 1.682, 1.888, 2.0]   # a major scale

static var _dmats := {}
static var _blob: ArrayMesh = null
static var _rotor: ArrayMesh = null

var city
var counts := {}
var _zones: Array = []
var _buttons: Array = []
var _anims: Array = []
var _phys: Array = []
var _tags := {}
var _nz: Array = []
var _nb: Array = []
var _na: Array = []
var _np: Array = []
var _scan := 0.0
var _listeners := {}

## Stats (tests).
var stat_toys: Array = []      # [name, city-space position, footprint radius]


static func dir(a: float) -> Vector3:
	return Vector3(sin(a), 0, cos(a))


# =====================================================================================
# Machinery
# =====================================================================================

func zone(p: Vector3, r: float, fn: Callable, hold := 0.0) -> Dictionary:
	var z = {"p": p, "r": r, "fn": fn, "hold": hold, "t": 0.0, "done": false}
	_zones.append(z)
	return z


func egg_zone(id: String, p: Vector3, r: float, hold := 0.0) -> void:
	zone(p, r, func(): egg(id), hold)


## fn(point) when the drone flies into the ball (p, r) faster than `speed`,
## or (shootable) when a gun round hits it.
func button(p: Vector3, r: float, fn: Callable, shootable := true, speed := 0.5) -> Dictionary:
	var b = {"p": p, "r": r, "fn": fn, "cd": 0.0, "speed": speed, "on": true}
	_buttons.append(b)
	if shootable:
		var s = SphereShape3D.new()
		s.radius = r
		AirsoftBody.make(self, s, Transform3D(Basis(), p), func(point: Vector3, _from: Vector3, _shape: int): press(b, point - city.global_position), "candy_toy")
	return b


func press(b: Dictionary, point: Vector3) -> void:
	if b.cd > 0.0 or not b.on:
		return
	b.cd = 0.5
	b.fn.call(point)


func anim(p: Vector3, rng: float, fn: Callable) -> void:
	_anims.append({"p": p, "r": rng, "fn": fn})


func phys(p: Vector3, rng: float, fn: Callable) -> void:
	_phys.append({"p": p, "r": rng, "fn": fn})


func on_tag(tag: String, fn: Callable) -> void:
	_tags[tag] = fn


func egg(id: String) -> void:
	if city.eggs != null:
		city.eggs.find(id)


## Counts towards an egg: true once `key` has been counted `n` times.
func count(key: String, n: int, id := "") -> bool:
	counts[key] = int(counts.get(key, 0)) + 1
	if int(counts[key]) >= n:
		if id != "":
			egg(id)
		return true
	return false


func say(text: String) -> void:
	city.toast(text)


func snd(kind: String, p: Vector3, vol := 0.0, pitch := 1.0, far := 50.0) -> void:
	Sfx.play3d(self, kind, city.to_world(p), vol, pitch, far)


func burst(p: Vector3, col: Color, n := 14, size := 0.07, speed := 2.4) -> void:
	var sky = city.islands.get("sky")
	if sky != null:
		sky.brk._burst(city.to_world(p), Vector3.UP, col, n, size, speed, Vector3.ZERO, false, true)


static func dmat(col: Color, surf := "candy") -> StandardMaterial3D:
	var key = "%s|%s" % [col.to_html(), surf]
	if not _dmats.has(key):
		var m = StandardMaterial3D.new()
		m.albedo_color = col
		match surf:
			"glow":
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			"glass":
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.roughness = 0.05
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
			"matte":
				m.roughness = 0.9
			_:
				m.roughness = 0.28
				m.metallic_specular = 0.7
		_dmats[key] = m
	return _dmats[key]


## One moving piece: a kit primitive ("box", "sph", "cyl", "cone", "dome",
## "torus"...) scaled to `size`. Parented to `parent` (default: the city).
func dyn(mesh_key, p: Vector3, size: Vector3, col: Color, surf := "candy", see := 70.0, parent: Node3D = null) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = Kit.mesh(mesh_key) if mesh_key is String else mesh_key
	mi.material_override = dmat(col, surf)
	mi.position = p
	mi.scale = size
	mi.visibility_range_end = see * Graphics.detail()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(mi)
	return mi


## One moving thing made of many pieces, drawn in one call: build(bits)
## adds coloured primitives to a candy_breakables.gd MeshBits.
func bits_node(build: Callable, p: Vector3, see := 70.0, parent: Node3D = null) -> MeshInstance3D:
	var bits = Breakables.MeshBits.new()
	build.call(bits)
	var mi = MeshInstance3D.new()
	mi.mesh = bits.commit()
	mi.material_override = vmat()
	mi.position = p
	mi.visibility_range_end = see * Graphics.detail()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(mi)
	return mi


static func vmat() -> StandardMaterial3D:
	if not _dmats.has("vertex"):
		var m = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.3
		m.metallic_specular = 0.6
		_dmats["vertex"] = m
	return _dmats["vertex"]


## Many copies of one kit primitive that move or vanish on their own (one
## draw call): set_instance_transform() them as you like.
func multi(mesh_key: String, xfs: Array, cols: Array, see := 70.0, surf := "candy") -> MultiMesh:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = Kit.mesh(mesh_key)
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_color(i, cols[i % cols.size()])
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = Kit.material(surf)
	mmi.visibility_range_end = see * Graphics.detail()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mm


## Throw the drone: a new velocity that does not count as a crash (drone.gd
## reads a sudden change of speed as an impact).
func fling(v: Vector3) -> void:
	var d = city.drone
	if d == null or d.dead:
		return
	d.linear_velocity = v
	if d.get("last_velocity") is Vector3:
		d.set("last_velocity", v)


## Seconds on a clock that never stops (timers that outlive a visit).
static func clock() -> float:
	return Time.get_ticks_msec() / 1000.0


## Toys tell each other things ("bell", "stamped", "cannon"...).
func listen(what: String, fn: Callable) -> void:
	if not _listeners.has(what):
		_listeners[what] = []
	_listeners[what].append(fn)


func emit(what: String, arg = null) -> void:
	for fn in _listeners.get(what, []):
		fn.call(arg)


func found(id: String) -> bool:
	return city.eggs != null and city.eggs.found(id)


func pivot(p: Vector3, yaw := 0.0, parent: Node3D = null) -> Node3D:
	var n = Node3D.new()
	n.position = p
	n.rotation.y = yaw
	(parent if parent != null else self).add_child(n)
	return n


## A solid slab (door, bookcase, vault door) that open_gate() slides away.
func gate(p: Vector3, size: Vector3, bs: Basis, col: Color, slide: Vector3, surf := "matte") -> Dictionary:
	var body = StaticBody3D.new()
	body.transform = Transform3D(bs, p)
	var cs = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	body.add_child(cs)
	add_child(body)
	dyn("box", Vector3.ZERO, size, col, surf, 90.0, body)
	return {"body": body, "p": p, "slide": slide, "open": false}


func open_gate(g: Dictionary, seconds := 1.4) -> void:
	if g.open:
		return
	g.open = true
	var tw = create_tween()
	tw.tween_property(g.body, "position", g.p + g.slide, seconds).set_trans(Tween.TRANS_SINE)


func _note(name: String, p: Vector3, r: float) -> void:
	stat_toys.append([name, p, r])


# --- Frame --------------------------------------------------------------------------

func tick(delta: float) -> void:
	var dp: Vector3 = city.dpos()
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.4
		_nz = _zones.filter(func(z): return dp.distance_to(z.p) < z.r + NEAR)
		_nb = _buttons.filter(func(b): return dp.distance_to(b.p) < b.r + NEAR)
		_na = _anims.filter(func(a): return dp.distance_to(a.p) < a.r)
		_np = _phys.filter(func(a): return dp.distance_to(a.p) < a.r)
	for z in _nz:
		if dp.distance_to(z.p) < z.r:
			z.t += delta
			if not z.done and z.t >= z.hold:
				z.done = true
				z.fn.call()
		else:
			z.t = 0.0
			z.done = false
	for a in _na:
		a.fn.call(delta)


func physics_tick(p0: Vector3, p1: Vector3, delta: float) -> void:
	var step = p0.distance_to(p1)
	if step > 6.0:
		return     # a portal, not a flight
	var speed = step / maxf(delta, 0.001)
	for b in _nb:
		b.cd = maxf(0.0, b.cd - delta)
		if b.cd > 0.0 or not b.on or speed < b.speed:
			continue
		var q = Geometry3D.get_closest_point_to_segment(b.p, p0, p1)
		if q.distance_to(b.p) < b.r + 0.07:
			press(b, q)
	for f in _np:
		f.fn.call(p0, p1, delta)


## candy_city.gd: a prop broke.
func on_break(it: Dictionary, wpos: Vector3) -> void:
	if it.tag != "" and _tags.has(it.tag):
		_tags[it.tag].call(it, wpos)


# =====================================================================================
# The toys. `isl` is the builder's island record, `b` the builder, `at` a
# point on the deck in island space.
# =====================================================================================

## Peppermint Point: the dinner gong. Bump it or shoot it.
func gong(isl: Dictionary, b, at: Vector3, yaw: float) -> void:
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	for s in [-1.0, 1.0]:
		k.cane(at + bs.x * (s * 1.45), at + bs.x * (s * 1.45) + Vector3(0, 3.1, 0), 0.1, 0.4)
		k.col_cyl(at + bs.x * (s * 1.45), 0.1, 3.1)
	k.cane(at - bs.x * 1.55 + Vector3(0, 3.1, 0), at + bs.x * 1.55 + Vector3(0, 3.1, 0), 0.1, 0.4)
	k.col_tube(at - bs.x * 1.55 + Vector3(0, 3.1, 0), at + bs.x * 1.55 + Vector3(0, 3.1, 0), 0.1)
	var top: Vector3 = isl.c + at + Vector3(0, 3.1, 0)
	var pv = pivot(top, yaw)
	var disc = dyn("cyl", Vector3(0, -1.6, 0), Vector3(2.1, 0.07, 2.1), C.GOLD, "candy", 160.0, pv)
	disc.rotation.x = PI * 0.5
	var boss = dyn("cyl", Vector3(0, -1.6, 0), Vector3(0.6, 0.13, 0.6), C.GOLD.darkened(0.25), "candy", 80.0, pv)
	boss.rotation.x = PI * 0.5
	for s in [-1.0, 1.0]:
		dyn("cyl", Vector3(s * 0.55, -0.35, 0), Vector3(0.03, 0.7, 0.03), C.LICORICE, "matte", 60.0, pv)
	var centre = top + Vector3(0, -1.6, 0)
	var st = {"amp": 0.0, "t": 0.0}
	button(centre, 1.0, func(_pt):
		st.amp = 0.45
		st.t = 0.0
		snd("tonk", centre, 6.0, 0.3, 170.0)
		snd("tonk", centre, 3.0, 0.2, 170.0)
		if city.folk != null:
			for n in city.folk.npcs:
				n.person.duck()
		emit("bell", "gong")
		egg("gong"))
	anim(centre, 70.0, func(delta: float):
		if st.amp < 0.004:
			return
		st.t += delta
		st.amp *= exp(-delta * 0.7)
		pv.rotation.x = sin(st.t * 5.0) * st.amp)
	b._label(isl, "DINNER GONG\nring for service (there is no service)", at + Vector3(0, 3.6, 0), yaw, 0.004, Color(1, 0.95, 0.8), 30.0, true)
	b._claim(isl, at, 2.0)
	_note("gong", isl.c + at, 1.7)


## Cocoa Falls: a marshmallow that throws you back up. Three bounces in a
## row is the trick.
func trampoline(isl: Dictionary, b, at: Vector3) -> void:
	var k: Kit = isl.kit
	k.cyl(at, 1.95, 0.4, C.PINK.lightened(0.2))
	k.col_cyl(at, 1.95, 0.4)
	k.col_cyl(at + Vector3(0, 0.4, 0), 1.8, 0.45)
	var top = dyn("cyl", isl.c + at + Vector3(0, 0.625, 0), Vector3(3.6, 0.45, 3.6), C.FROST, "candy", 160.0)
	var c0: Vector3 = isl.c + at + Vector3(0, 0.85, 0)
	var st = {"sq": 0.0, "n": 0, "last": -99.0, "time": 0.0, "fall": 0.0}
	phys(c0, 14.0, func(p0: Vector3, p1: Vector3, delta: float):
		st.time += delta
		st.fall = minf(st.fall * 0.85, (p1.y - p0.y) / maxf(delta, 0.001))
		var rel = p1 - c0
		if Vector2(rel.x, rel.z).length() > 1.8 or rel.y > 0.2 or rel.y < -0.3 or st.time - st.last < 0.3:
			return
		var d = city.drone
		if d.dead or d.linear_velocity.y > 1.0:
			return
		var v: Vector3 = d.linear_velocity
		v.y = clampf(5.5 - st.fall * 0.9, 6.0, 14.0)
		d.linear_velocity = v
		st.n = st.n + 1 if st.time - st.last < 5.0 else 1
		st.last = st.time
		st.sq = 1.0
		st.fall = 0.0
		snd("pop", c0, 2.0, 0.45, 60.0)
		if st.n >= 3:
			egg("trampoline"))
	anim(c0, 60.0, func(delta: float):
		if st.sq <= 0.0:
			return
		st.sq = maxf(0.0, st.sq - delta * 2.5)
		var s = 1.0 - 0.45 * st.sq * absf(cos(st.sq * 7.0))
		top.scale = Vector3(3.6 * (2.0 - s), 0.45 * s, 3.6 * (2.0 - s)).lerp(Vector3(3.6, 0.45, 3.6), 1.0 - st.sq)
		top.position.y = c0.y - 0.225 - 0.225 * (1.0 - s))
	b._label(isl, "MARSHMALLOW\n(bouncy. three in a row?)", at + Vector3(0, 1.9, 0), 0.0, 0.004, Color(1, 0.9, 0.95), 24.0, true)
	b._claim(isl, at, 2.5)
	_note("trampoline", isl.c + at, 2.0)


## Cocoa Falls: land on the high end of the see-saw and the gummy bear on
## the low end goes into orbit.
func seesaw(isl: Dictionary, b, at: Vector3, yaw: float) -> void:
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	k.dome(at, 0.42, 0.5, C.RED)
	k.col_cyl(at, 0.36, 0.45)
	var pv = pivot(isl.c + at + Vector3(0, 0.55, 0), yaw)
	dyn("box", Vector3.ZERO, Vector3(3.8, 0.08, 0.7), C.WAFER, "matte", 150.0, pv)
	for s in [-1.0, 1.0]:
		dyn("torus", Vector3(s * 1.5, 0.12, 0), Vector3(0.5, 0.5, 0.5), C.BRIGHTS[2] if s > 0 else C.BRIGHTS[4], "candy", 60.0, pv)
	pv.rotation.z = 0.2
	var bear_i: int = isl.brk.put("bear", Transform3D(bs * Kit.yaw(PI * 0.5), at - bs.x * 1.5 + Vector3(0, 0.24, 0)), C.BRIGHTS[3], {"s": 1.2})
	var high: Vector3 = isl.c + at + bs.x * 1.5 + Vector3(0, 1.0, 0)
	var st = {"busy": 0.0}
	button(high, 0.6, func(_pt):
		if st.busy > 0.0:
			return
		st.busy = 3.0
		var tw = create_tween()
		tw.tween_property(pv, "rotation:z", -0.2, 0.12)
		tw.tween_interval(2.2)
		tw.tween_property(pv, "rotation:z", 0.2, 0.6)
		snd("clatter", high, 0.0, 0.8, 60.0)
		var it: Dictionary = isl.brk.items[bear_i]
		if not it.broken:
			isl.brk.hit_item(bear_i, isl.brk.item_pos(bear_i), Vector3(0, 1, 0), false)
			say("The gummy bear achieves low orbit.")
			egg("seesaw"))
	anim(high, 40.0, func(delta: float): st.busy = maxf(0.0, st.busy - delta))
	b._claim(isl, at, 2.4)
	_note("seesaw", isl.c + at, 0.6)


static func rotor_mesh() -> ArrayMesh:
	if _rotor == null:
		var bits = Breakables.MeshBits.new()
		for i in 4:
			var a = TAU * i / 4.0
			var out = Vector3(cos(a), sin(a), 0)
			bits.p("cone", Transform3D(Basis(out.cross(Vector3.BACK), out, Vector3.BACK).scaled_local(Vector3(0.24, 0.42, 0.04)), out * 0.21), C.BRIGHTS[i * 2 % 7])
		bits.sph(Vector3(0, 0, 0.03), Vector3.ONE * 0.09, C.FROST)
		_rotor = bits.commit()
		var m = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.3
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_rotor.surface_set_material(0, m)
	return _rotor


## The Observation Deck: Nib's wind farm. Pinwheels spin up as you pass.
func pinwheels(isl: Dictionary, b, at: Vector3, cols := 4, rows := 3) -> void:
	var k: Kit = isl.kit
	var n = cols * rows
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = rotor_mesh()
	mm.instance_count = n
	var hubs: Array = []
	var yaws: Array = []
	var w: Array = []
	var ang: Array = []
	for i in n:
		var q = at + Vector3((i % cols - (cols - 1) * 0.5) * 1.6, 0, (i / cols - (rows - 1) * 0.5) * 1.5)
		var hgt = 1.0 + 0.25 * ((i * 7) % 3)
		k.cyl(q, 0.03, hgt, C.FROST, true)
		k.col_cyl(q, 0.04, hgt)
		hubs.append(isl.c + q + Vector3(0, hgt, 0.06))
		yaws.append(0.5 * sin(i * 2.1))
		w.append(0.0)
		ang.append(i * 0.7)
		mm.set_instance_transform(i, Transform3D(Kit.yaw(yaws[i]), hubs[i]))
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.visibility_range_end = 150.0 * Graphics.detail()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	var c0: Vector3 = isl.c + at + Vector3(0, 1.2, 0)
	anim(c0, 45.0, func(delta: float):
		var dp: Vector3 = city.dpos()
		var speed: float = city.drone.linear_velocity.length()
		var spinning = 0
		for i in n:
			var d = dp.distance_to(hubs[i])
			if d < 2.4:
				w[i] = minf(w[i] + (14.0 + speed * 5.0) * (1.0 - d / 2.4) * delta * 3.0, 30.0)
			w[i] *= exp(-0.22 * delta)
			if w[i] > 2.5:
				spinning += 1
			if w[i] > 0.05:
				ang[i] += w[i] * delta
				mm.set_instance_transform(i, Transform3D(Kit.yaw(yaws[i]) * Basis(Vector3.BACK, ang[i]), hubs[i]))
		if spinning >= n - 2:
			egg("pinwheels"))
	b._label(isl, "WIND FARM\nsprinkle-powered. please blow.", at + Vector3(0, 2.3, -(rows * 0.75 + 0.6)), 0.0, 0.004, Color(0.9, 1, 1), 26.0, true)
	b._claim(isl, at, maxf(cols * 0.8, rows * 0.75) + 0.9)
	_note("pinwheels", isl.c + at, 0.5)


static func blob_mesh() -> ArrayMesh:
	if _blob == null:
		var bits = Breakables.MeshBits.new()
		for q in [[0, 0.0, 0, 1.3], [0.7, -0.1, 0.1, 1.0], [-0.7, -0.1, -0.1, 1.05], [0.25, 0.35, 0.2, 0.9], [-0.3, 0.3, -0.25, 0.85], [0.1, -0.15, 0.5, 0.8]]:
			bits.sph(Vector3(q[0], q[1], q[2]), Vector3.ONE * q[3], Color.WHITE)
		_blob = bits.commit()
	return _blob


## Gumdrop Speedway: the Floss-O-Matic spins sugar into clouds.
func floss(isl: Dictionary, b, at: Vector3) -> void:
	var k: Kit = isl.kit
	k.cyl(at, 1.0, 0.85, C.PINK)
	k.col_cyl(at, 1.0, 0.85)
	k.torus(at + Vector3(0, 0.85, 0), 1.0, C.FROST, false, "candy", Basis(), true, 0.5)
	k.cyl(at + Vector3(0, 0.85, 0), 0.3, 0.12, C.LICORICE, true)
	var spinner = dyn("cone", isl.c + at + Vector3(0, 1.3, 0), Vector3(0.55, 0.75, 0.55), C.LEMON, "candy", 120.0)
	var bp = at + Vector3(1.35, 0, 0.5)
	k.cyl(bp, 0.16, 0.75, C.FROST)
	k.col_cyl(bp, 0.16, 0.75)
	k.sph(bp + Vector3(0, 0.82, 0), 0.2, C.RED, false, "glow")
	var c0: Vector3 = isl.c + at + Vector3(0, 1.4, 0)
	var st = {"making": 0.0, "w": 0.0}
	var clouds: Array = []
	button(isl.c + bp + Vector3(0, 0.82, 0), 0.32, func(_pt):
		if st.making > 0.0:
			return
		st.making = 2.2
		snd("beep", c0, 0.0, 1.2, 60.0))
	anim(c0, 70.0, func(delta: float):
		st.w = move_toward(st.w, 26.0 if st.making > 0.0 else 0.0, delta * 18.0)
		spinner.rotate_y(st.w * delta)
		if st.making > 0.0:
			st.making -= delta
			if st.making <= 0.0:
				if clouds.size() >= 4:
					clouds.pop_front().node.queue_free()
				var mi = MeshInstance3D.new()
				mi.mesh = blob_mesh()
				mi.material_override = dmat(C.PASTELS[randi() % 6].lightened(0.3), "matte")
				mi.position = c0
				mi.scale = Vector3.ONE * 0.2
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = 200.0
				add_child(mi)
				clouds.append({"node": mi, "age": 0.0, "drift": Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))})
				snd("pop", c0, 0.0, 0.7, 60.0)
				egg("floss")
		var dp: Vector3 = city.dpos()
		for c in clouds.duplicate():
			c.age += delta
			var n: MeshInstance3D = c.node
			n.scale = Vector3.ONE * minf(1.2, 0.2 + c.age * 0.5)
			n.position += (Vector3(0, 0.9 if n.position.y < c0.y + 7.0 else 0.0, 0) + c.drift) * delta
			if (c.age > 1.5 and dp.distance_to(n.position) < 1.3) or c.age > 60.0:
				burst(n.position, C.PINK.lightened(0.4), 20, 0.25, 1.6)
				n.queue_free()
				clouds.erase(c))
	b._label(isl, "FLOSS-O-MATIC\nbump the red button", at + Vector3(0, 2.3, 0), 0.0, 0.004, Color(1, 0.9, 0.95), 26.0, true)
	b._claim(isl, at + Vector3(0.5, 0, 0.2), 2.2)
	_note("floss", isl.c + at, 1.2)


## Gingerbread Row: the Great Gumball Run. Bump the hopper on top.
func chute(isl: Dictionary, b, at: Vector3) -> void:
	var k: Kit = isl.kit
	var H := 5.0
	var turns := 2.75
	var rad := 1.15
	k.cane(at, at + Vector3(0, H + 0.3, 0), 0.13, 0.5)
	k.col_cyl(at, 0.13, H + 0.3)
	var top = at + Vector3(0, H + 0.95, 0)
	k.sph(top, 0.7, Color(0.85, 0.95, 1.0, 0.4), false, "glass")
	k.col_sph(top, 0.7)
	for i in 9:
		k.sph(top + Vector3(cos(i * 2.4) * 0.3, -0.35 + 0.07 * (i % 4), sin(i * 2.4) * 0.3), 0.13, C.BRIGHTS[i % 7], true)
	k.cyl(top + Vector3(0, 0.66, 0), 0.25, 0.12, C.RED)
	# The spiral track: real pieces, real collision.
	var n = int(turns * 16)
	var path: Array = []
	for i in n + 1:
		var s = float(i) / n
		path.append(at + dir(s * turns * TAU) * rad + Vector3(0, H - s * (H - 0.5), 0))
	for i in n:
		var p0: Vector3 = path[i]
		var p1: Vector3 = path[i + 1]
		var z = (p1 - p0).normalized()
		var x = Vector3.UP.cross(z).normalized()
		var bs = Basis(x, z.cross(x), z)
		var c = (p0 + p1) * 0.5
		k.box(c, Vector3(0.38, 0.05, p0.distance_to(p1) + 0.04), C.BRIGHTS[i % 7] if i % 2 == 0 else C.FROST, false, "candy", bs)
		k.col_box(c, Vector3(0.38, 0.05, p0.distance_to(p1) + 0.04), bs)
		if i % 4 == 0:
			k.tube(at + Vector3(0, c.y - 0.02, 0), c, 0.025, C.FROST, true)
	var bowl = path[n] + Vector3(0, -0.45, 0)
	k.torus(bowl, 0.5, C.LEMON, false, "candy", Basis(), true)
	k.col_cyl(bowl - Vector3(0, 0.1, 0), 0.5, 0.2)
	var o: Vector3 = isl.c
	var balls: Array = []
	button(o + top, 0.78, func(_pt):
		if not balls.is_empty():
			return
		snd("glass", o + top, -4.0, 1.5, 60.0)
		for i in 6:
			balls.append({"node": dyn("sph", o + top, Vector3.ONE * 0.2, C.BRIGHTS[(i * 3) % 7], "candy", 120.0), "t": -0.4 * i, "tick": 0}))
	anim(o + at + Vector3(0, 2.5, 0), 70.0, func(delta: float):
		for bl in balls.duplicate():
			bl.t += delta
			var s = clampf(bl.t / 5.0, 0.0, 1.0)
			s = s * s * 0.4 + s * 0.6
			var f = s * n
			var i = mini(int(f), n - 1)
			(bl.node as MeshInstance3D).position = o + (path[i] as Vector3).lerp(path[i + 1], f - i) + Vector3(0, 0.13, 0)
			if int(f / 4.0) > bl.tick:
				bl.tick = int(f / 4.0)
				snd("tonk", bl.node.position, -14.0, 2.0 + 0.1 * bl.tick, 40.0)
			if bl.t >= 5.0:
				snd("pop", bl.node.position, -2.0, randf_range(0.9, 1.4), 50.0)
				burst(bl.node.position, C.BRIGHTS[randi() % 7], 8, 0.05)
				bl.node.queue_free()
				balls.erase(bl)
				egg("chute"))
	b._label(isl, "THE GREAT GUMBALL RUN\nbump the hopper", at + Vector3(0, H + 2.1, 0), 0.0, 0.005, Color(1, 0.95, 0.7), 40.0, true)
	b._claim(isl, at, 2.1)
	_note("chute", isl.c + at, 0.3)


## Under an island: the Sugar Geode, a hanging bowl of rock candy with a
## hermit in it. Fly under the island and over the bowl's rim.
func grotto(isl: Dictionary, b, depth_k := 0.45) -> void:
	var k: Kit = isl.kit
	var r: float = isl.r
	var step = r * depth_k / 5.0
	var under = -1.8 - 4.0 * step          # underside of the second-lowest slice
	var rim = Vector3(0, -1.8 - 5.0 * step + 0.5, 0)
	var br = r / 6.0 + 2.2                 # bowl radius: a 2.2 m moat round the lowest slice
	var bd = 4.2
	var flip = Basis(Vector3.RIGHT, PI)
	var xf = Transform3D(flip.scaled_local(Vector3(br * 2.0, bd * 2.0, br * 2.0)), rim)
	k.add("dome", xf, C.COOKIE.darkened(0.3), false, "matte")
	k.add("dome_in", Transform3D(flip.scaled_local(Vector3(br * 2.0 - 0.3, bd * 2.0 - 0.3, br * 2.0 - 0.3)), rim), C.LILAC.darkened(0.45), false, "candy")
	k.col_shell("dome", xf)
	for i in 4:
		var a = TAU * i / 4.0 + 0.4
		k.tube(rim + dir(a) * br, Vector3(0, under, 0) + dir(a) * (br + 1.0), 0.09, C.LICORICE)
	k.inside = true
	var rng = RandomNumberGenerator.new()
	rng.seed = 0x6E0DE
	for i in 26:
		var a = rng.randf() * TAU
		var ph = rng.randf_range(0.25, 1.35)
		var q = rim + Vector3(sin(ph) * cos(a) * (br - 0.2), -cos(ph) * (bd - 0.2), sin(ph) * sin(a) * (br - 0.2))
		var inward = (rim + Vector3(0, -0.8, 0) - q).normalized()
		k.cone(q, rng.randf_range(0.2, 0.45), rng.randf_range(0.6, 1.7), C.PASTELS[i % 6], false, "glass" if i % 3 > 0 else "glow", Kit.up_basis(inward))
	var floor_y = rim.y - bd
	k.cyl(Vector3(0, floor_y + 0.12, 0), 2.0, 0.1, Color(1.0, 0.75, 0.2), false, "glow")
	k.inside = false
	for i in 3:
		var a = 2.0 + i * 0.7
		isl.brk.put("rock", Transform3D(Kit.yaw(a), Vector3(0, floor_y + 0.45, 0) + dir(a) * 3.0), C.PASTELS[i * 2], {"s": 1.8, "prize": b._prize(1.0)})
	b._person(isl, Vector3(-2.6, floor_y + 0.35, 1.2), 31, 2.0, 45.0)
	b._label(isl, "Gloop\nHermit (do not disturb) (hello)", Vector3(-2.6, floor_y + 2.1, 1.2), 0.0, 0.0035, Color(1, 1, 1), 12.0, true)
	var light = OmniLight3D.new()
	light.light_color = Color(0.8, 0.6, 1.0)
	light.omni_range = br + 2.0
	light.light_energy = 1.6
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 40.0
	light.distance_fade_length = 10.0
	light.position = rim + Vector3(0, -1.5, 0)
	isl.root.add_child(light)
	var c0: Vector3 = isl.c + rim + Vector3(0, -2.6, 0)
	egg_zone("grotto", c0, 2.4)
	var lines = ["Gloop: 'I came down here for the quiet. Then the island started renting out a gumball run.'",
		"Gloop: 'The crystals hum in B flat. So does your craft. You may stay.'",
		"Gloop: 'Tell nobody about the honey.'"]
	var st = {"i": 0}
	zone(isl.c + Vector3(-2.6, floor_y + 1.0, 1.2), 2.2, func():
		say(lines[st.i % lines.size()])
		st.i += 1)
	_note("grotto", c0, 0.0)


## Recipe Rest: the crypt in the middle opens with a lever hidden behind
## the far tombstone.
func crypt(isl: Dictionary, b, at: Vector3, yaw: float, lever: Vector3) -> void:
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	var size = Vector3(2.5, 2.1, 2.5)
	b._box_walls(isl, at, yaw, size, 0.2, C.DCHOC.lightened(0.08), "matte", {"front": [[0.0, 1.0, 0.0, 1.5]]})
	k.box(at + Vector3(0, 2.2, 0), Vector3(2.9, 0.2, 2.9), C.CHOC, false, "matte", bs)
	k.col_box(at + Vector3(0, 2.2, 0), Vector3(2.9, 0.2, 2.9), bs)
	k.prism(at + Vector3(0, 2.65, 0), Vector3(2.7, 0.7, 2.7), C.LILAC.darkened(0.3), false, "candy", bs)
	k.col_prism(at + Vector3(0, 2.65, 0), Vector3(2.7, 0.7, 2.7), bs)
	b._label(isl, "CRYPT\nof the Original Recipe", at + bs.z * 1.3 + Vector3(0, 1.8, 0), yaw, 0.003, Color(0.9, 0.85, 1), 20.0)
	var g = gate(isl.c + at + bs.z * 1.15 + Vector3(0, 0.75, 0), Vector3(1.0, 1.5, 0.14), bs, C.CHOC.lightened(0.1), Vector3(0, -1.55, 0))
	# Inside.
	k.inside = true
	k.cyl(at, 0.3, 0.7, C.FROST)
	k.box(at + Vector3(0, 0.74, 0), Vector3(0.42, 0.03, 0.3), C.GOLD, false, "glow", bs)
	k.inside = false
	k.col_cyl(at, 0.3, 0.7)
	b._label(isl, "THE ORIGINAL RECIPE\n1. Sugar.\n2. More sugar.\n3. See step 1.", at + Vector3(0, 1.15, 0), yaw, 0.0022, Color(1, 0.95, 0.7), 6.0, true)
	isl.brk.put("cherry", Transform3D(Basis(), at - bs.z * 0.75), Color.WHITE, {"s": 0.9, "prize": 9003})
	egg_zone("crypt", isl.c + at + Vector3(0, 1.1, 0), 0.75)
	# The lever.
	k.cyl(lever, 0.28, 0.14, C.LICORICE)
	var pv = pivot(isl.c + lever + Vector3(0, 0.14, 0), yaw)
	dyn("cyl", Vector3(0, 0.4, 0), Vector3(0.07, 0.8, 0.07), C.FROST, "candy", 60.0, pv)
	dyn("sph", Vector3(0, 0.85, 0), Vector3.ONE * 0.24, C.RED, "candy", 60.0, pv)
	pv.rotation.z = 0.5
	var knob: Vector3 = isl.c + lever + Vector3(-0.38, 0.85, 0).rotated(Vector3.UP, yaw)
	button(isl.c + lever + Vector3(0, 0.7, 0), 0.5, func(_pt):
		if g.open:
			return
		create_tween().tween_property(pv, "rotation:z", -0.5, 0.25)
		open_gate(g, 2.2)
		snd("clatter", knob, 2.0, 0.6, 60.0)
		snd("tonk", isl.c + at, 0.0, 0.35, 80.0)
		say("Clunk. Somewhere close, something heavy slides open."))
	b._claim(isl, at, 2.3)
	b._claim(isl, lever, 0.7)
	_note("crypt", isl.c + at + bs.z * 2.2, 0.4)
	_note("crypt lever", isl.c + lever, 0.3)


## Jawbreaker Rock: the bubblegum blower. Pop ten bubbles.
func bubbles(isl: Dictionary, b, at: Vector3) -> void:
	var k: Kit = isl.kit
	k.cyl(at, 0.5, 1.2, C.PINK)
	k.col_cyl(at, 0.5, 1.2)
	k.taper(at + Vector3(0, 1.2, 0), 0.5, 0.5, C.FROST)
	k.col_based("taper", at + Vector3(0, 1.2, 0), 0.5, 0.5)
	k.torus(at + Vector3(0, 2.05, 0), 0.4, C.LEMON, false, "candy", Basis(Vector3.RIGHT, PI * 0.5), true)
	var mouth: Vector3 = isl.c + at + Vector3(0, 2.05, 0)
	var bubs: Array = []
	for i in 7:
		var n = dyn("sph", mouth, Vector3.ONE * 0.1, Color(1.0, 0.6, 0.8, 0.45), "glass", 120.0)
		bubs.append({"node": n, "wait": i * 1.3, "age": 0.0, "s": 0.5, "ph": i * 1.7})
	anim(mouth, 50.0, func(delta: float):
		var dp: Vector3 = city.dpos()
		for bb in bubs:
			var n: MeshInstance3D = bb.node
			if bb.wait > 0.0:
				bb.wait -= delta
				n.visible = false
				if bb.wait <= 0.0:
					bb.age = 0.0
					bb.s = randf_range(0.5, 1.1)
					n.position = mouth
					n.visible = true
				continue
			bb.age += delta
			n.scale = Vector3.ONE * minf(bb.s, 0.1 + bb.age * 0.6)
			n.position += Vector3(sin(bb.age * 0.9 + bb.ph) * 0.5, 0.55, cos(bb.age * 0.7 + bb.ph) * 0.5) * delta
			var popped = dp.distance_to(n.position) < n.scale.x * 0.5 + 0.12
			if popped or bb.age > 22.0:
				bb.wait = randf_range(0.6, 2.5)
				if popped:
					snd("pop", n.position, 0.0, randf_range(1.0, 1.6), 40.0)
					burst(n.position, Color(1.0, 0.6, 0.8), 8, 0.05, 1.5)
					count("bubbles", 10, "bubbles"))
	b._label(isl, "BUBBLEGUM BLOWER\n(popping encouraged)", at + Vector3(0, 2.9, 0), 0.0, 0.004, Color(1, 0.9, 0.95), 26.0, true)
	b._claim(isl, at, 1.2)
	_note("bubbles", isl.c + at, 0.7)


## Sprinkle Square: nine tiles that light when you skim over them. Light
## them all before the first one goes out.
func dance(isl: Dictionary, b, at: Vector3) -> void:
	var k: Kit = isl.kit
	k.box(at + Vector3(0, 0.03, 0), Vector3(3.7, 0.06, 3.7), C.LICORICE, false, "matte")
	var tiles: Array = []
	for i in 9:
		var q = at + Vector3((i % 3 - 1) * 1.2, 0.08, (i / 3 - 1) * 1.2)
		var n = dyn("box", isl.c + q, Vector3(1.1, 0.05, 1.1), C.BRIGHTS[i % 7].darkened(0.65), "matte", 120.0)
		tiles.append({"node": n, "p": isl.c + q, "lit": 0.0, "col": C.BRIGHTS[i % 7]})
	var c0: Vector3 = isl.c + at
	var st = {"flash": 0.0}
	phys(c0, 12.0, func(_p0: Vector3, p1: Vector3, _delta: float):
		for i in 9:
			var t: Dictionary = tiles[i]
			var rel: Vector3 = p1 - t.p
			if t.lit <= 0.0 and absf(rel.x) < 0.55 and absf(rel.z) < 0.55 and rel.y > -0.1 and rel.y < 0.9:
				t.lit = 14.0
				(t.node as MeshInstance3D).material_override = dmat(t.col, "glow")
				snd("tonk", t.p, -4.0, SCALE[i % 8] * 0.9, 40.0)
				var all = true
				for o in tiles:
					if o.lit <= 0.0:
						all = false
				if all:
					st.flash = 4.0
					city.sprinkle_storm(20.0)
					say("Nine out of nine. The square is now a disco.")
					egg("dance"))
	anim(c0, 40.0, func(delta: float):
		st.flash = maxf(0.0, st.flash - delta)
		for t in tiles:
			if t.lit > 0.0:
				t.lit -= delta
				if st.flash > 0.0:
					(t.node as MeshInstance3D).material_override = dmat(C.BRIGHTS[(int(st.flash * 8.0) + tiles.find(t)) % 7], "glow")
				if t.lit <= 0.0:
					(t.node as MeshInstance3D).material_override = dmat((t.col as Color).darkened(0.65), "matte"))
	b._label(isl, "DANCE FLOOR\n(fly low)", at + Vector3(0, 1.6, -2.1), 0.0, 0.004, Color(1, 0.9, 1), 22.0, true)
	b._claim(isl, at, 2.7)
	_note("dance", isl.c + at, 0.1)


## Picnic Crumb: the jelly. It wobbles.
func jelly(isl: Dictionary, b, at: Vector3) -> void:
	var k: Kit = isl.kit
	k.cyl(at, 1.0, 0.06, C.FROST)
	k.col_cyl(at, 0.7, 0.75)
	var n = dyn("dome", isl.c + at + Vector3(0, 0.06, 0), Vector3(1.7, 1.9, 1.7), Color(0.9, 0.15, 0.3, 0.8), "glass", 150.0)
	var c0: Vector3 = isl.c + at + Vector3(0, 0.5, 0)
	var st = {"amp": 0.0, "t": 0.0}
	button(c0, 0.95, func(_pt):
		st.amp = 1.0
		st.t = 0.0
		snd("pop", c0, 0.0, 0.5, 50.0)
		egg("jelly"))
	anim(c0, 50.0, func(delta: float):
		if st.amp < 0.01:
			return
		st.t += delta
		st.amp *= exp(-delta * 0.5)
		var s = sin(st.t * 13.0) * 0.14 * st.amp
		n.scale = Vector3(1.7 * (1.0 + s), 1.9 * (1.0 - s), 1.7 * (1.0 + s)))
	b._claim(isl, at, 1.3)
	_note("jelly", isl.c + at, 1.0)


## Soda-bottle organ: eight glass pipes on balloons round a rim. Fly
## through each one for its note; all eight in one go is the tune.
## (City space: built with the sky kit.)
func organ(isl: Dictionary, b, centre: Vector3, radius: float, a0: float) -> void:
	var k: Kit = isl.kit
	var pipes: Array = []
	for i in 8:
		var a = a0 + (i - 3.5) * 0.27
		var c = centre + dir(a) * radius + Vector3(0, 1.2 + i * 0.5, 0)
		var t = dir(a + PI * 0.5)
		var bs = Kit.up_basis(t)
		var l = 2.0 - i * 0.13
		var col: Color = C.BRIGHTS[i % 7]
		k.cyl(c - t * (l * 0.5), 0.85, l, Color(col.r, col.g, col.b, 0.28), false, "glass", bs)
		for s in [-0.5, 0.5]:
			k.torus(c + t * (l * s), 0.88, col, false, "candy", bs, false, 0.7)
		k.tube(c + Vector3(0, 0.85, 0), c + Vector3(0, 2.1, 0), 0.02, C.LICORICE, true)
		k.sph(c + Vector3(0, 2.6, 0), 0.55, col.lightened(0.3))
		pipes.append({"c": c, "n": t, "t": -99.0})
	var mid = centre + dir(a0) * radius + Vector3(0, 3.0, 0)
	var st = {"time": 0.0}
	phys(mid, 26.0, func(p0: Vector3, p1: Vector3, delta: float):
		st.time += delta
		for i in 8:
			var pp: Dictionary = pipes[i]
			var s0 = (p0 - pp.c).dot(pp.n)
			var s1 = (p1 - pp.c).dot(pp.n)
			if s0 * s1 > 0.0 or s0 == s1:
				continue
			var hit = p0.lerp(p1, s0 / (s0 - s1))
			if hit.distance_to(pp.c) > 0.85 or st.time - pp.t < 0.6:
				continue
			pp.t = st.time
			snd("tonk", pp.c, 2.0, SCALE[i] * 0.55, 90.0)
			burst(pp.c, C.BRIGHTS[i % 7], 8, 0.06, 1.5)
			var all = true
			for o in pipes:
				if st.time - o.t > 25.0:
					all = false
			if all:
				say("All eight notes. That was nearly a tune.")
				egg("organ"))
	b._label(isl, "SODA ORGAN\nfly through the bottles", mid + Vector3(0, 3.6, 0), 0.0, 0.007, Color(0.85, 1, 0.9), 60.0, true)
	_note("organ", mid, 0.0)


## A licorice zip line from a to e (city space; sky kit). Touch the handle
## at the top and it carries you down.
func zipline(isl: Dictionary, b, a: Vector3, e: Vector3, post_a: float, post_e: float, title: String) -> void:
	var k: Kit = isl.kit
	k.tube(a, e, 0.045, C.LICORICE)
	for q in [[a, post_a], [e, post_e]]:
		if q[1] > 0.0:
			k.cane(q[0] - Vector3(0, q[1], 0), q[0] + Vector3(0, 0.25, 0), 0.12, 0.4)
			k.col_cyl(q[0] - Vector3(0, q[1], 0), 0.12, q[1] + 0.25)
		k.sph(q[0] + Vector3(0, 0.35, 0), 0.2, C.RED)
	var d = (e - a).normalized()
	var l = a.distance_to(e)
	var hang = Vector3(0, -0.5, 0)
	var grip: Vector3 = a + d * 1.2 + hang
	var handle = pivot(grip)
	dyn("dome", Vector3(0, -0.1, 0), Vector3(0.5, 0.6, 0.5), C.RED, "candy", 220.0, handle)
	dyn("cyl", Vector3(0, 0.3, 0), Vector3(0.03, 0.5, 0.03), C.LICORICE, "matte", 80.0, handle)
	b._label(isl, title, a + Vector3(0, 1.1, 0), 0.0, 0.005, Color(1, 0.9, 0.9), 40.0, true)
	var st = {"on": false, "s": 0.0, "v": 0.0, "cd": 0.0}
	phys((a + e) * 0.5, l * 0.5 + 14.0, func(_p0: Vector3, p1: Vector3, delta: float):
		st.cd = maxf(0.0, st.cd - delta)
		var dr = city.drone
		if not st.on:
			if st.cd <= 0.0 and p1.distance_to(grip) < 0.85 and not dr.dead and city.races.racing == null:
				st.on = true
				st.s = 1.2
				st.v = 4.0
				say("Zip line! Hold on.")
				snd("clatter", grip, 0.0, 1.6, 50.0)
			return
		st.v = minf(st.v + 5.0 * delta, 13.0)
		st.s += st.v * delta
		var tgt: Vector3 = a + d * st.s + hang
		handle.position = tgt
		var done = st.s >= l - 1.5
		if done or dr.dead or p1.distance_to(tgt) > 3.5:
			st.on = false
			st.cd = 4.0
			if done:
				dr.linear_velocity = d * st.v * 0.35
				say("Thank you for riding the licorice line. Mind the gap.")
				egg("zipline")
			create_tween().tween_property(handle, "position", grip, 3.0)
			return
		dr.linear_velocity = d * st.v + ((tgt + Vector3(0, -0.25, 0) - p1) * 6.0).limit_length(5.0))
	_note("zip top", grip, 0.0)
	_note("zip end", e, 0.0)
