extends RefCounted
## Builder for one back-country find or mini-location (features/wilds): every
## solid piece goes into ONE merged mesh (features/exploration/mesh_kit.gd,
## one surface per material) plus one StaticBody3D of plain shapes, all made
## off-tree so a unit can be built on a worker thread and attached in one go.
##
## Coordinates are local to the unit's root (x right, y up, -z "front"); the
## root sits on the ideal ground at its anchor. g(x, z) is the ground height
## under a local point, so pieces of a wide site each sit on their own ground.
##
## A builder also describes what the finds on it react to, per "part" (a
## mini-location has one part per find; a single prop has the part ""):
##   pt(key, pos)                 the focus: fly near / hover / land here
##   gate(key, pos, yaw, hw, hh)  an opening to fly through (normal = local z after yaw)
##   target(key, pos, r)          a sphere a round / paintball / shock pulse must hit
##   path(key, points)            a trail something leads you along
##   seq(key, points)             points to touch in order
##   pusher / item / mover        loose bodies (see wilds.gd)

const MeshKit = preload("res://features/exploration/mesh_kit.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

const WOOD := Color("8a6a45")
const WOOD_D := Color("5d4630")
const WOOD_L := Color("b89565")
const BARK := Color("4a3a2b")
const MOSS := Color("5d7d3a")
const LEAF := Color("2f5a2c")
const ROCK := Color("7d7a74")
const ROCK_D := Color("55534f")
const RUST := Color("9a4f2a")
const TIN := Color("9aa4aa")
const STEEL := Color("5f666c")
const WHITE := Color("eeeae0")
const BLACK := Color("1c1c1e")
const RED := Color("c23b2e")
const YEL := Color("e8b92e")
const ORANGE := Color("e2762b")
const BLUE := Color("3d6fb5")
const SKY := Color("7fb8d8")
const GREEN := Color("3f8f4a")
const CANVAS := Color("b9a67c")
const CAMO := Color("5b6240")
const PINK := Color("e58aa6")
const PURPLE := Color("7a4fa8")
const WATER := Color("4f9db0")
const DIRT := Color("6b5238")
const HAY := Color("d2b55b")
const BONE := Color("ddd6c0")
const CREAM := Color("e9dfc0")
const FUR := Color("7a5a3a")

static var _mats := {}
static var _mat_mutex := Mutex.new()

var mk: MeshKit = MeshKit.new()
var root := Node3D.new()
var body := StaticBody3D.new()
var origin := Vector3.ZERO
var basis := Basis()
var parts := {}             # key -> {"pt", "gates", "targets", ...}
var labels := []            # deferred Label3D specs (see label())
var fx := []                # deferred main-thread extras: {"kind": "smoke" | "steam" | "sound", ...}
var movers := []            # extra kits (separate nodes: bells, carts, things to carry)
var clear_r := 7.0          # vegetation cleared this far around the anchor
var vis := 260.0            # visibility range of the merged mesh
var seed_ := 1
var rng := RandomNumberGenerator.new()
var night := false          # built after dark (a few props pose differently)


func setup(world_pos: Vector3, yaw: float, s := 1) -> void:
	origin = world_pos
	basis = Basis(Vector3.UP, yaw)
	seed_ = s
	rng.seed = s
	root.position = world_pos
	root.basis = basis
	body.name = "body"
	body.collision_layer = 1
	body.collision_mask = 0
	mk.body = body


static func m(c: Color, emission := 0.0, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	var key = "%s|%.2f|%.2f|%.2f" % [c.to_html(), emission, rough, metal]
	_mat_mutex.lock()
	var mat = _mats.get(key)
	_mat_mutex.unlock()
	if mat != null:
		return mat
	mat = StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = rough
	mat.metallic = metal
	if c.a < 0.99:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emission > 0.0:
		mat.emission_enabled = true
		mat.emission = Color(c.r, c.g, c.b)
		mat.emission_energy_multiplier = emission
	# Headless, the main thread makes its renderer id (offthread.gd): not
	# under the lock, the main thread may be asking for a material itself.
	MeshKit.Offthread.warm(mat)
	_mat_mutex.lock()
	if _mats.has(key):
		mat = _mats[key]   # another thread was first
	else:
		_mats[key] = mat
	_mat_mutex.unlock()
	return mat


## Ground height (local y) under a local (x, z).
func g(x: float, z: float) -> float:
	var w = origin + basis * Vector3(x, 0, z)
	var h = TQ.surface_height(w.x, w.z)
	return 0.0 if is_nan(h) else h - origin.y


func on(x: float, z: float, up := 0.0) -> Vector3:
	return Vector3(x, g(x, z) + up, z)


func world(p: Vector3) -> Vector3:
	return origin + basis * p


static func xf(pos: Vector3, rot_deg := Vector3.ZERO, scale := Vector3.ONE) -> Transform3D:
	return MeshKit.at(pos, rot_deg, scale)


# --- Primitives ---------------------------------------------------------------------

func box(size: Vector3, pos: Vector3, c: Color, rot := Vector3.ZERO, collide := true, e := 0.0) -> void:
	mk.box(size, xf(pos, rot), m(c, e), collide)


## Cylinder / cone, `pos` at its centre.
func cyl(rt: float, rb: float, h: float, pos: Vector3, c: Color, rot := Vector3.ZERO, seg := 8, collide := true, e := 0.0) -> void:
	mk.cyl(rt, rb, h, xf(pos, rot), m(c, e), seg, collide)


## Cylinder standing on `base` (its bottom centre).
func post(r: float, h: float, base: Vector3, c: Color, collide := true, seg := 6) -> void:
	mk.cyl(r, r, h, xf(base + Vector3(0, h * 0.5, 0)), m(c), seg, collide)


func ball(r: float, pos: Vector3, c: Color, collide := true, scale := Vector3.ONE, e := 0.0, seg := 8) -> void:
	mk.sphere(r, xf(pos, Vector3.ZERO, scale), m(c, e), seg, collide and scale == Vector3.ONE)
	if collide and scale != Vector3.ONE:
		var s = BoxShape3D.new()
		s.size = Vector3(r, r, r) * 1.5 * scale
		var cs = CollisionShape3D.new()
		cs.shape = s
		cs.position = pos
		body.add_child(cs)


func dome(r: float, pos: Vector3, c: Color, scale := Vector3.ONE, e := 0.0, collide := false) -> void:
	mk.sphere(r, xf(pos, Vector3.ZERO, scale), m(c, e), 8, false, true)
	if collide:
		# The spherical cap that fits the mound: base radius a, height h.
		var a = r * maxf(scale.x, scale.z)
		var h = r * scale.y
		var s = SphereShape3D.new()
		s.radius = (a * a + h * h) / (2.0 * h)
		var cs = CollisionShape3D.new()
		cs.shape = s
		cs.position = pos + Vector3(0, h - s.radius, 0)
		body.add_child(cs)


func beam(a: Vector3, b: Vector3, t: float, c: Color, collide := true, e := 0.0) -> void:
	mk.beam(a, b, t, m(c, e), collide)


## Round log / pipe from a to b.
func pipe(a: Vector3, b: Vector3, r: float, c: Color, collide := true, seg := 7) -> void:
	var d = b - a
	var l = d.length()
	if l < 0.001:
		return
	var y = d / l
	var x = y.cross(Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.9 else Vector3.UP).normalized()
	var z = x.cross(y).normalized()
	mk.cyl(r, r, l, Transform3D(Basis(x, y, z), (a + b) * 0.5), m(c), seg, collide)


func torus(inner: float, outer: float, pos: Vector3, c: Color, rot := Vector3.ZERO, e := 0.0) -> void:
	mk.torus(inner, outer, xf(pos, rot), m(c, e), 14)


## An irregular boulder (a squashed, jittered ball) sat into the ground at pos.
func rock(r: float, pos: Vector3, c := ROCK, squash := 0.7, collide := true) -> void:
	var sm: SphereMesh = MeshKit.Offthread.make(&"SphereMesh")   # (may be a worker: see offthread.gd)
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 7
	sm.rings = 4
	var sc = Vector3(rng.randf_range(0.8, 1.25), squash * rng.randf_range(0.85, 1.15), rng.randf_range(0.8, 1.25))
	mk.add(sm, xf(pos, Vector3(rng.randf_range(-12, 12), rng.randf() * 360.0, rng.randf_range(-12, 12)), sc), m(c, 0.0, 1.0))
	if collide:
		var s = SphereShape3D.new()
		s.radius = r * minf(sc.x, sc.z) * 0.9
		var cs = CollisionShape3D.new()
		cs.shape = s
		cs.position = pos + Vector3(0, -r * (1.0 - sc.y) * 0.5, 0)
		body.add_child(cs)


## A stylised conifer: trunk + three cones. Solid trunk only.
func tree(base: Vector3, h := 9.0, c := LEAF) -> void:
	post(h * 0.035 + 0.1, h * 0.45, base, BARK)
	for i in 3:
		var r = h * (0.28 - i * 0.07)
		cyl(0.02, r, h * 0.36, base + Vector3(0, h * (0.42 + i * 0.22), 0), c, Vector3.ZERO, 7, false)


## A fat old-growth trunk (solid).
func trunk(base: Vector3, r: float, h: float, c := BARK) -> void:
	cyl(r * 0.85, r, h, base + Vector3(0, h * 0.5, 0), c, Vector3.ZERO, 10)


## Text in the world. Label3D nodes are made later, on the main thread
## (make_labels()), because a unit may be built on a worker thread.
func label(text: String, pos: Vector3, yaw_deg := 0.0, pixel := 0.008, color := Color(0.1, 0.08, 0.06), both := false, far := 70.0) -> void:
	labels.append([text, pos, yaw_deg, pixel, color, both, far])


func make_labels() -> void:
	for a in labels:
		var l = Label3D.new()
		l.text = a[0]
		l.position = a[1]
		l.rotation_degrees.y = a[2]
		l.pixel_size = a[3]
		l.font_size = 64
		l.outline_size = 0
		l.modulate = a[4]
		l.double_sided = a[5]
		l.visibility_range_end = a[6]
		l.shaded = false
		root.add_child(l)
	labels.clear()


## A signboard on a post (or two for wide ones) facing local +z rotated by
## yaw_deg; `base` is the ground point. Text is word-wrapped by the caller.
func board(text: String, base: Vector3, yaw_deg := 0.0, w := 1.4, h := 0.8, bc := WOOD_L, ink := Color(0.1, 0.08, 0.06), post_h := 1.6, pixel := 0.0) -> void:
	var r = Vector3(0, yaw_deg, 0)
	var bs = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var c = base + Vector3(0, post_h + h * 0.5, 0)
	box(Vector3(w, h, 0.06), c, bc, r)
	if post_h > 0.05:
		if w > 2.0:
			for s in [-1.0, 1.0]:
				post(0.06, post_h + h * 0.6, base + bs * Vector3(s * w * 0.4, 0, -0.07), WOOD_D)
		else:
			post(0.06, post_h + h * 0.6, base + bs * Vector3(0, 0, -0.07), WOOD_D)
	var lines = text.split("\n")
	var longest = 1
	for ln in lines:
		longest = maxi(longest, ln.length())
	var px = pixel if pixel > 0.0 else minf(w / (longest * 36.0), h / (lines.size() * 80.0))
	label(text, c + bs * Vector3(0, 0, 0.04), yaw_deg, px, ink, false, clampf(px * 9000.0, 35.0, 140.0))


## A small unlit glowing bead (lantern flame, eyes, an indicator).
func glow(pos: Vector3, c: Color, r := 0.08, e := 3.0) -> void:
	mk.sphere(r, xf(pos), m(c, e), 6, false)


# --- Composite props shared by several builders -------------------------------------

func campfire(pos: Vector3, lit := false) -> void:
	for i in 7:
		var a = i * TAU / 7.0
		rock(0.16, pos + Vector3(cos(a) * 0.55, 0.05, sin(a) * 0.55), ROCK_D, 0.8, false)
	pipe(pos + Vector3(-0.3, 0.12, 0), pos + Vector3(0.3, 0.2, 0.1), 0.07, BLACK if not lit else WOOD_D, false)
	pipe(pos + Vector3(0, 0.12, -0.3), pos + Vector3(0.1, 0.22, 0.3), 0.07, BLACK if not lit else WOOD_D, false)
	if lit:
		cyl(0.0, 0.16, 0.45, pos + Vector3(0, 0.4, 0), ORANGE, Vector3.ZERO, 6, false, 3.0)
		fx.append({"kind": "light", "pos": pos + Vector3(0, 0.6, 0), "color": Color(1.0, 0.6, 0.25), "energy": 1.6, "range": 7.0})


## A ridge tent: two sloped sheets, open at both ends (not solid enough to matter).
func tent(pos: Vector3, yaw_deg: float, c := ORANGE, l := 2.2, w := 1.6, h := 1.2) -> void:
	var bs = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var slope = Vector2(w * 0.5, h).length()
	var tilt = rad_to_deg(atan2(w * 0.5, h))
	for s in [-1.0, 1.0]:
		var c0 = pos + bs * Vector3(s * w * 0.25, h * 0.5, 0)
		mk.box(Vector3(0.04, slope, l), Transform3D(bs * Basis(Vector3(0, 0, 1), deg_to_rad(s * tilt)), c0), m(c), true)


func crate(pos: Vector3, s := 0.6, c := WOOD, yaw_deg := 0.0) -> void:
	box(Vector3(s, s, s), pos + Vector3(0, s * 0.5, 0), c, Vector3(0, yaw_deg, 0))
	box(Vector3(s * 1.04, s * 0.12, s * 1.04), pos + Vector3(0, s * 0.5, 0), WOOD_D, Vector3(0, yaw_deg, 0), false)


func barrel(pos: Vector3, c := RUST, r := 0.32, h := 0.9) -> void:
	cyl(r, r, h, pos + Vector3(0, h * 0.5, 0), c, Vector3.ZERO, 10)
	cyl(r * 1.04, r * 1.04, 0.05, pos + Vector3(0, h * 0.3, 0), STEEL, Vector3.ZERO, 10, false)
	cyl(r * 1.04, r * 1.04, 0.05, pos + Vector3(0, h * 0.7, 0), STEEL, Vector3.ZERO, 10, false)


## A plank shack: four walls (a door gap in the front, -z), a tin lean-to roof.
## Returns nothing; the doorway is `door_w` wide and 1.9 high, centred on x = 0.
func shack(pos: Vector3, w: float, d: float, h: float, wall := WOOD, roof := TIN, door_w := 1.2, window := true) -> void:
	var t = 0.1
	var hw = w * 0.5
	var hd = d * 0.5
	# back, sides
	box(Vector3(w, h, t), pos + Vector3(0, h * 0.5, hd), wall)
	if window:
		box(Vector3(t, h, d * 0.3), pos + Vector3(-hw, h * 0.5, -d * 0.35), wall)
		box(Vector3(t, h, d * 0.3), pos + Vector3(-hw, h * 0.5, d * 0.35), wall)
		box(Vector3(t, h * 0.4, d * 0.4), pos + Vector3(-hw, h * 0.2, 0), wall)
		box(Vector3(t, h * 0.15, d * 0.4), pos + Vector3(-hw, h * 0.925, 0), wall)
	else:
		box(Vector3(t, h, d), pos + Vector3(-hw, h * 0.5, 0), wall)
	box(Vector3(t, h, d), pos + Vector3(hw, h * 0.5, 0), wall)
	# front with a doorway
	var side = (w - door_w) * 0.5
	box(Vector3(side, h, t), pos + Vector3(-hw + side * 0.5, h * 0.5, -hd), wall)
	box(Vector3(side, h, t), pos + Vector3(hw - side * 0.5, h * 0.5, -hd), wall)
	if h > 2.0:
		box(Vector3(door_w, h - 1.9, t), pos + Vector3(0, 1.9 + (h - 1.9) * 0.5, -hd), wall)
	# roof: one tilted sheet
	box(Vector3(w + 0.5, 0.06, d + 0.6), pos + Vector3(0, h + 0.18, 0), roof, Vector3(8, 0, 0))
	box(Vector3(w, 0.08, d), pos + Vector3(0, 0.0, 0), WOOD_D, Vector3.ZERO, false)


## A very approximate four-legged animal lying down or standing (elk, cow, dog).
func critter(pos: Vector3, yaw_deg: float, s := 1.0, c := FUR, lying := false, antlers := false) -> void:
	var bs = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var by = (0.35 if lying else 0.95) * s
	mk.box(Vector3(0.55, 0.6, 1.5) * s, Transform3D(bs, pos + Vector3(0, by, 0)), m(c), true)
	if not lying:
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				mk.box(Vector3(0.14, 0.7, 0.14) * s, Transform3D(bs, pos + bs * Vector3(sx * 0.2, 0.35, sz * 0.6) * s), m(c.darkened(0.2)), false)
	var head = pos + bs * Vector3(0, by + (0.1 if lying else 0.45) * s, -0.95 * s)
	mk.box(Vector3(0.3, 0.32, 0.5) * s, Transform3D(bs * Basis(Vector3.RIGHT, 0.3 if lying else -0.2), head), m(c.lightened(0.08)), false)
	if antlers:
		for sx in [-1.0, 1.0]:
			beam(head + bs * Vector3(sx * 0.1, 0.15, 0.1) * s, head + bs * Vector3(sx * 0.5, 0.7, 0.25) * s, 0.05 * s, BONE, false)
			beam(head + bs * Vector3(sx * 0.3, 0.42, 0.18) * s, head + bs * Vector3(sx * 0.35, 0.8, -0.1) * s, 0.04 * s, BONE, false)


## A flat disc of water / mud / gravel lying on the ground.
func pool(pos: Vector3, r: float, c := WATER, e := 0.0) -> void:
	cyl(r, r, 0.06, pos + Vector3(0, 0.03, 0), c, Vector3.ZERO, 14, false, e)


## Stairs-free ladder: two rails and rungs from a to b.
func ladder(a: Vector3, b: Vector3, w := 0.4, c := WOOD_D) -> void:
	var side = (b - a).cross(Vector3.UP).normalized() * w * 0.5
	if side.length() < 0.01:
		side = Vector3(w * 0.5, 0, 0)
	beam(a - side, b - side, 0.05, c, false)
	beam(a + side, b + side, 0.05, c, false)
	var n = int((b - a).length() / 0.35)
	for i in range(1, n):
		var p = a.lerp(b, float(i) / n)
		beam(p - side, p + side, 0.035, c, false)


## A string of pennants / fairy lights / a rope from a to b with `n` beads.
func string(a: Vector3, b: Vector3, n: int, cols: Array, sag := 0.3, bead := 0.07, e := 0.0) -> void:
	var prev = a
	for i in range(1, n + 1):
		var t = float(i) / n
		var p = a.lerp(b, t) - Vector3(0, sin(t * PI) * sag, 0)
		beam(prev, p, 0.015, BLACK, false)
		if i < n and bead > 0.0:
			mk.sphere(bead, xf(p - Vector3(0, bead, 0)), m(cols[i % cols.size()], e), 5, false)
		prev = p


# --- Parts: what the finds react to ----------------------------------------------------

func P(key := "") -> Dictionary:
	if not parts.has(key):
		parts[key] = {"pt": Vector3(0, 1.0, 0), "gates": [], "targets": [], "path": [], "seq": []}
	return parts[key]


func pt(key: String, pos: Vector3) -> void:
	P(key).pt = pos


## Opening to fly through: centre, yaw of its normal (degrees), half width / height.
func gate(key: String, pos: Vector3, yaw_deg: float, hw: float, hh: float, pitch_deg := 0.0) -> void:
	var p = P(key)
	p.gates.append({"xf": xf(pos, Vector3(pitch_deg, yaw_deg, 0)), "hw": hw, "hh": hh})
	if p.gates.size() == 1:
		p.pt = pos


func target(key: String, pos: Vector3, r := 0.5) -> void:
	var p = P(key)
	p.targets.append({"pos": pos, "r": r})
	if p.targets.size() == 1:
		p.pt = pos


func path(key: String, points: Array) -> void:
	P(key).path = points
	P(key).pt = points[0]


func seq(key: String, points: Array) -> void:
	P(key).seq = points
	P(key).pt = points[0]


## A separate kit for a loose / moving piece (its own node under the root).
## kind: "rigid" (RigidBody3D the drone pushes), "item" (carried with the
## claw), "node" (animated by wilds.gd). Local position `pos`.
func mover(key: String, kind: String, pos: Vector3, extra := {}):
	var k = get_script().new()
	k.origin = world(pos)
	k.basis = basis
	k.rng.seed = seed_ + movers.size() + 7
	if not parts.has(key):
		P(key).pt = pos
	var d = {"key": key, "kind": kind, "pos": pos, "kit": k}
	d.merge(extra)
	movers.append(d)
	return k


## Finishes the static part: mesh + body under root. Returns the root.
func finish(with_body := true) -> Node3D:
	var mi = MeshInstance3D.new()
	mi.name = "mesh"
	mi.mesh = mk.commit()
	mi.visibility_range_end = vis
	mi.visibility_range_end_margin = 20.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(mi)
	if with_body:
		root.add_child(body)
	return root


## Mesh only (for movers): a MeshInstance3D of what was added to this kit.
func mesh_instance(v := 120.0) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mk.commit()
	mi.visibility_range_end = v
	return mi


## A foundation slab whose top is at pos.y, reaching 1.8 m into the ground.
func slab(w: float, d: float, pos: Vector3, c := ROCK_D, yaw_deg := 0.0) -> void:
	box(Vector3(w, 1.9, d), pos + Vector3(0, -0.95, 0), c, Vector3(0, yaw_deg, 0))


## Open-ended box tunnel along local z (rotated yaw_deg), inner w x h, length l,
## floor at pos.y. Walls / roof `t` thick.
func tunnel(pos: Vector3, yaw_deg: float, w: float, h: float, l: float, c: Color, t := 0.2, floor_ := true) -> void:
	var bs = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var r = Vector3(0, yaw_deg, 0)
	for s in [-1.0, 1.0]:
		box(Vector3(t, h, l), pos + bs * Vector3(s * (w + t) * 0.5, h * 0.5, 0), c, r)
	box(Vector3(w + t * 2.0, t, l), pos + Vector3(0, h + t * 0.5, 0), c, r)
	if floor_:
		box(Vector3(w + t * 2.0, 0.1, l), pos + Vector3(0, -0.05, 0), c.darkened(0.25), r)


## A pile of rocks roughly filling a box (a rubble wall segment, not hollow).
func rubble(pos: Vector3, size: Vector3, n: int, c := ROCK) -> void:
	box(size * Vector3(0.8, 0.9, 0.8), pos + Vector3(0, size.y * 0.45, 0), c.darkened(0.1))
	for i in n:
		var p = pos + Vector3(rng.randf_range(-0.5, 0.5) * size.x, rng.randf_range(0.15, 0.95) * size.y, rng.randf_range(-0.5, 0.5) * size.z)
		rock(minf(size.x, size.z) * rng.randf_range(0.22, 0.4), p, c if i % 2 == 0 else c.darkened(0.15), 0.8, false)


## Hollow pipe from a to b: `n` flat panels around the axis (inner radius r).
func tube(a: Vector3, b: Vector3, r: float, t: float, c: Color, n := 8, collide := true) -> void:
	var d = b - a
	var l = d.length()
	if l < 0.001:
		return
	var y = d / l
	var x = y.cross(Vector3.FORWARD if absf(y.dot(Vector3.UP)) > 0.9 else Vector3.UP).normalized()
	var z = x.cross(y).normalized()
	var w = 2.0 * (r + t) * tan(PI / n) * 1.02
	var mid = (a + b) * 0.5
	for i in n:
		var ang = (i + 0.5) * TAU / n
		var rad = x * cos(ang) + z * sin(ang)
		var tan_ = y.cross(rad).normalized()
		mk.box(Vector3(w, l, t), Transform3D(Basis(tan_, y, rad), mid + rad * (r + t * 0.5)), m(c), collide)


## A scarecrow / dummy on a post.
func scarecrow(base: Vector3, yaw_deg: float, shirt := RED, hat := WOOD_D) -> void:
	var bs = Basis(Vector3.UP, deg_to_rad(yaw_deg))
	post(0.05, 1.9, base, WOOD_D, false)
	beam(base + bs * Vector3(-0.7, 1.4, 0), base + bs * Vector3(0.7, 1.4, 0), 0.06, WOOD_D, false)
	mk.box(Vector3(0.55, 0.7, 0.25), Transform3D(bs, base + Vector3(0, 1.15, 0)), m(shirt), true)
	ball(0.2, base + Vector3(0, 1.85, 0), HAY, false)
	cyl(0.02, 0.32, 0.25, base + Vector3(0, 2.1, 0), hat, Vector3.ZERO, 8, false)
