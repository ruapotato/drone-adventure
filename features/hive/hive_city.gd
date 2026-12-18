extends RefCounted
## The alien city's architecture: scene geometry built on top of the carved
## voxel volume so the caverns read as a city, not a cave. One district is
## built the first time its chamber streams in (hive.gd calls build()):
##   - one batched MeshInstance3D (hive_kit.gd: one material, vertex colour
##     alpha = glow) with a visibility range,
##   - one StaticBody3D with simple shapes (tower shafts, bridge decks...),
##   - a few short OmniLights for the big rooms only,
##   - billboard signposts at every tunnel mouth naming where it goes.
## build() returns "prop spots" ({kind, pos, n, ...}) where hive_props.gd puts
## the destructible pods / panels / crystals / egg sacs and the breakable
## street furniture (lamps, crates, market stalls, lanterns, garden mushrooms).
## Everything solid-looking that stays put has a simple shape in the body:
## tower shafts and foundations, bridge decks and rails, streets, arches,
## chains, pools, signs' frames. Glow-only bits (neon rings, window slits,
## floor arrows, billboard signs) and the hair-thin sprouts stay non-solid.
##
## All positions are absolute (chamber roots sit at the origin). Everything
## stands on foundations that reach 2-3 m below the layout floor, because
## the real floor is the layout floor give or take the honeycomb carving.

const Layout = preload("res://features/hive/hive_layout.gd")
const Kit = preload("res://features/hive/hive_kit.gd")
const Fx = preload("res://features/hive/hive_fx.gd")

const NEON := [Kit.TEAL, Kit.VIOLET, Kit.PINK, Kit.AMBER, Kit.LIME]

var hive = null


func _init(owner_hive) -> void:
	hive = owner_hive


## Height of the chamber's ceiling above (x, z), from the layout ellipsoid.
static func ceil_y(ch: Dictionary, x: float, z: float) -> float:
	var qx = (x - ch.c.x) / ch.r.x
	var qz = (z - ch.c.z) / ch.r.z
	return ch.c.y + ch.r.y * sqrt(maxf(0.0, 1.0 - qx * qx - qz * qz))


## Horizontal "fraction" of the floor ellipse at (x, z): < 1 is on the floor.
static func floor_frac(ch: Dictionary, x: float, z: float) -> float:
	var qy = (ch.floor - ch.c.y) / ch.r.y
	var k = sqrt(maxf(0.01, 1.0 - qy * qy))
	var qx = (x - ch.c.x) / (ch.r.x * k)
	var qz = (z - ch.c.z) / (ch.r.z * k)
	return sqrt(qx * qx + qz * qz)


## Floor ellipse radii (x, z) of a chamber.
static func floor_radii(ch: Dictionary) -> Vector2:
	var qy = (ch.floor - ch.c.y) / ch.r.y
	var k = sqrt(maxf(0.01, 1.0 - qy * qy))
	return Vector2(ch.r.x * k, ch.r.z * k)


func build(id: String, root: Node3D) -> Array:
	var ch = Layout.CHAMBERS[id]
	var k = Kit.new()
	var spots = []
	var rng = RandomNumberGenerator.new()
	rng.seed = hash("city_" + id)
	match id:
		"city":
			_city(ch, k, spots, rng, root)
		"market":
			_market(ch, k, spots, rng, root)
		"spires":
			_spires(ch, k, spots, rng, root)
		"garden":
			_garden(ch, k, spots, rng)
		"museum":
			_museum(ch, k, spots, rng, root)
		"halls":
			_halls(ch, k, spots, rng)
		"prison":
			_prison(ch, k, spots, rng)
		"antechamber":
			_antechamber(ch, k, spots, rng)
		"east_outpost", "west_outpost", "mouth_outpost":
			_outpost(ch, k, spots, rng)
		"crossroads":
			_crossroads(ch, k, spots, rng)
		"vault":
			_vault(ch, k, spots, rng)
	_signposts(id, root)
	if not k.is_empty():
		var vr = 260.0 if id == "city" else 150.0
		var mi = k.instance(vr)
		mi.name = "architecture"
		root.add_child(mi)
	var b = k.body("hive_city_" + id)
	if b:
		root.add_child(b)
	return spots


# --- Pieces ------------------------------------------------------------------------------

## An alien tower: foundation, bulging tapered shaft with glowing window
## rings, a bulb on top with a neon band and an antenna. Returns the bulb centre.
func _tower(k, base: Vector3, h: float, r: float, col: Color, rng: RandomNumberGenerator) -> Vector3:
	k.add(Kit.cyl(r * 1.4, r * 1.7, 3.5, 10), Kit.at(base + Vector3(0, -1.2, 0)), Kit.CHITIN)
	var segs = 3
	var y = base.y + 0.5
	var shaft_h = h * 0.78
	for s in segs:
		var sh = shaft_h / segs
		var r0 = r * lerp(1.0, 0.6, float(s) / segs)
		var r1 = r * lerp(1.0, 0.6, float(s + 1) / segs)
		k.add(Kit.cyl(r1, r0, sh, 10), Kit.at(Vector3(base.x, y + sh * 0.5, base.z)), Kit.CHITIN_LT if s % 2 == 0 else Kit.CHITIN)
		# bulge + window ring at each joint
		k.add(Kit.sphere(r1 * 1.18, 10, 5, r1 * 1.0), Kit.at(Vector3(base.x, y + sh, base.z)), Kit.CHITIN)
		k.add(Kit.torus(r1 * 1.12, r1 * 1.3, 14), Kit.at(Vector3(base.x, y + sh - 0.15, base.z)), col)
		# window slits
		for w in 4:
			var a = TAU * w / 4.0 + s * 0.6
			var p = Vector3(base.x + cos(a) * r0 * 0.93, y + sh * 0.5, base.z + sin(a) * r0 * 0.93)
			k.add(Kit.box(Vector3(0.25, sh * 0.45, 0.25)), Kit.at(p), Color(col.r, col.g, col.b, 0.8))
		y += sh
	k.cyl_shape(r * 1.05, shaft_h + 1.0, Kit.at(Vector3(base.x, base.y + shaft_h * 0.5, base.z)))
	k.cyl_shape(r * 1.55, 1.2, Kit.at(base + Vector3(0, -0.05, 0)))   # the foundation lip
	var br = maxf(r * 1.6, 1.6) * rng.randf_range(0.9, 1.3)
	var bulb = Vector3(base.x, y + br * 0.6, base.z)
	k.add(Kit.sphere(br, 14, 7, br * 1.5), Kit.at(bulb), Kit.CHITIN_LT)
	k.add(Kit.torus(br * 0.98, br * 1.12, 20), Kit.at(bulb), col)
	k.sphere_shape(br * 0.9, Kit.at(bulb))
	# glowing "eyes" around the bulb
	for w in 6:
		var a = TAU * w / 6.0
		k.add(Kit.sphere(br * 0.16, 6, 3), Kit.at(bulb + Vector3(cos(a) * br * 0.86, br * 0.3, sin(a) * br * 0.86)), Kit.AMBER)
	var tip = bulb + Vector3(0, br * 0.75 + 2.0, 0)
	k.strut(bulb + Vector3(0, br * 0.6, 0), tip, 0.12, Kit.CHITIN, 0.04, 5)
	k.add(Kit.sphere(0.3, 6, 3), Kit.at(tip), col)
	k.strut_shape(bulb + Vector3(0, br * 0.6, 0), tip, 0.1)
	k.sphere_shape(0.3, Kit.at(tip))
	return bulb


## A bridge deck with glowing rails between two points.
func _bridge(k, a: Vector3, b: Vector3, col: Color, width := 1.6) -> void:
	var d = b - a
	var L = d.length()
	if L < 2.0:
		return
	var flat = Vector3(d.x, 0, d.z).normalized()
	var yaw = atan2(flat.x, flat.z)
	var pitch = -asin(clampf(d.y / L, -1.0, 1.0))
	var basis = Basis.from_euler(Vector3(pitch, yaw, 0))
	var mid = (a + b) * 0.5
	k.add(Kit.box(Vector3(width, 0.3, L)), Transform3D(basis, mid), Kit.CHITIN_LT)
	k.box_shape(Vector3(width, 0.3, L), Transform3D(basis, mid))
	for side in [-1.0, 1.0]:
		var off = basis.x * (width * 0.5 - 0.06) * side + basis.y * 0.55
		k.add(Kit.box(Vector3(0.08, 0.08, L)), Transform3D(basis, mid + off), col)
		k.box_shape(Vector3(0.12, 0.62, L), Transform3D(basis, mid + basis.x * (width * 0.5 - 0.06) * side + basis.y * 0.3))
		var posts = int(L / 3.0)
		for i in posts + 1:
			var p = a.lerp(b, float(i) / max(posts, 1)) + basis.x * (width * 0.5 - 0.06) * side
			k.add(Kit.box(Vector3(0.07, 0.55, 0.07)), Transform3D(basis, p + basis.y * 0.28), Kit.CHITIN)


## A glowing street strip on the floor from a to b (flat).
func _street(k, a: Vector3, b: Vector3, col: Color, width := 2.4) -> void:
	var d = b - a
	var L = Vector2(d.x, d.z).length()
	if L < 1.0:
		return
	var yaw = atan2(d.x, d.z)
	var mid = (a + b) * 0.5
	var basis = Basis(Vector3.UP, yaw)
	k.add(Kit.box(Vector3(width, 2.6, L)), Transform3D(basis, mid + Vector3(0, -1.0, 0)), Kit.CHITIN_LT)
	k.box_shape(Vector3(width, 2.6, L), Transform3D(basis, mid + Vector3(0, -1.0, 0)))
	k.add(Kit.box(Vector3(0.22, 0.06, L)), Transform3D(basis, mid + Vector3(0, 0.32, 0)), col)
	for side in [-1.0, 1.0]:
		k.add(Kit.box(Vector3(0.1, 0.05, L)), Transform3D(basis, mid + basis.x * (width * 0.5 - 0.15) * side + Vector3(0, 0.31, 0)), Color(col.r, col.g, col.b, 0.5))


## A street lamp: a curved stalk with a glowing bulb (a breakable prop,
## hive_props.gd "lamp"; its arm points +X like they always have).
func _lamp(spots: Array, p: Vector3, col: Color) -> void:
	spots.append({"kind": "lamp", "pos": p, "n": Vector3.BACK, "color": col})


## A dome hut (alien outpost building) with a glowing door.
func _hut(k, p: Vector3, r: float, facing: float, col: Color) -> void:
	k.add(Kit.cyl(r * 1.05, r * 1.1, 2.5, 12), Kit.at(p + Vector3(0, -1.0, 0)), Kit.CHITIN)
	k.add(Kit.sphere(r, 14, 7, r * 1.6), Kit.at(p + Vector3(0, 0.2, 0)), Kit.CHITIN_LT)
	k.add(Kit.torus(r * 0.97, r * 1.05, 18), Kit.at(p + Vector3(0, 0.25, 0)), col)
	var d = Vector3(sin(facing), 0, cos(facing))
	k.add(Kit.box(Vector3(0.9, 1.5, 0.3)), Transform3D(Basis(Vector3.UP, facing), p + d * (r * 0.92) + Vector3(0, 0.75, 0)), col)
	# The dome is half an ellipsoid (r wide, 0.8 r high): a wall cylinder up
	# to a third of its height and a ball for the roof, so nothing invisible
	# stands above it.
	var wall_top = 0.2 + r * 0.35
	k.cyl_shape(r * 1.02, wall_top + 1.5, Kit.at(p + Vector3(0, (wall_top - 1.5) * 0.5, 0)))
	k.sphere_shape(r * 0.8, Kit.at(p + Vector3(0, 0.2, 0)))
	k.box_shape(Vector3(0.9, 1.5, 0.3), Transform3D(Basis(Vector3.UP, facing), p + d * (r * 0.92) + Vector3(0, 0.75, 0)))
	k.strut(p + Vector3(0, r * 0.75, 0), p + Vector3(0, r * 0.8 + 2.2, 0), 0.06, Kit.CHITIN, 0.03, 4)
	k.add(Kit.sphere(0.18, 6, 3), Kit.at(p + Vector3(0, r * 0.8 + 2.3, 0)), col)
	k.strut_shape(p + Vector3(0, r * 0.75, 0), p + Vector3(0, r * 0.8 + 2.2, 0), 0.07)
	k.sphere_shape(0.2, Kit.at(p + Vector3(0, r * 0.8 + 2.3, 0)))


## A heap of breakable cargo crates (hive_props.gd "crate").
func _crates(spots: Array, p: Vector3, rng: RandomNumberGenerator, n := 3) -> void:
	for i in n:
		var s = rng.randf_range(0.5, 0.9)
		var q = p + Vector3(rng.randf_range(-1.2, 1.2), s * 0.5 + (s if i == n - 1 and n > 2 else 0.0), rng.randf_range(-1.2, 1.2))
		var yaw = deg_to_rad(rng.randf_range(0, 90))
		rng.randf_range(0, 90)   # (the band used to turn on its own; keeps the layout)
		spots.append({"kind": "crate", "pos": q, "n": Vector3(sin(yaw), 0, cos(yaw)), "scale": s})


## Hanging chain from the ceiling down to y_end; returns the end point.
func _chain(k, x: float, z: float, top: float, y_end: float) -> Vector3:
	var a = Vector3(x, top + 2.0, z)
	var b = Vector3(x, y_end, z)
	k.strut(a, b, 0.07, Kit.CHITIN, 0.05, 4)
	k.strut_shape(a, b, 0.08)
	return b


# --- Districts ----------------------------------------------------------------------------

func _city(ch, k, spots, rng, root) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	var fr = floor_radii(ch)
	var centre = Vector3(c.x, fy, c.z)
	# Plaza: a raised disc with neon rings.
	k.add(Kit.cyl(12.0, 12.6, 3.0, 28), Kit.at(centre + Vector3(0, -1.2, 0)), Kit.CHITIN_LT)
	k.cyl_shape(12.6, 3.0, Kit.at(centre + Vector3(0, -1.2, 0)))
	k.add(Kit.torus(10.8, 11.4, 36), Kit.at(centre + Vector3(0, 0.32, 0)), Kit.TEAL)
	k.add(Kit.torus(6.2, 6.6, 28), Kit.at(centre + Vector3(0, 0.32, 0)), Kit.VIOLET)
	# Streets out to the tunnel mouths (E market, W spires, N museum) and three more.
	var streets = [0.0, PI, -PI * 0.5, PI * 0.5, PI * 0.2, PI * 0.8]
	for i in streets.size():
		var a = streets[i]
		var d = Vector3(cos(a), 0, sin(a))
		var reach = 1.0 / sqrt(pow(d.x / fr.x, 2) + pow(d.z / fr.y, 2)) * 0.97
		var col = NEON[i % 3]
		_street(k, centre + d * 12.0, centre + d * reach, col)
		var dist = 16.0
		while dist < reach - 3.0:
			var side = d.cross(Vector3.UP).normalized()
			_lamp(spots, centre + d * dist + side * 2.2, col)
			_lamp(spots, centre + d * dist - side * 2.2, col)
			dist += 9.0
	# Towers between the streets, two rings, sized to the ceiling.
	var towers = []
	for ring in 2:
		var n = 6 if ring == 0 else 9
		for i in n:
			var a = TAU * (i + 0.5) / n + (0.0 if ring == 0 else 0.17)
			var near_street = false
			for s in streets:
				if absf(wrapf(a - s, -PI, PI)) < (0.22 if ring == 0 else 0.13):
					near_street = true
			if near_street:
				a += 0.25
			var f = rng.randf_range(0.36, 0.46) if ring == 0 else rng.randf_range(0.66, 0.8)
			var p = centre + Vector3(cos(a) * fr.x * f, 0, sin(a) * fr.y * f)
			var room = ceil_y(ch, p.x, p.z) - fy
			var h = minf(rng.randf_range(16.0, 32.0) if ring == 0 else rng.randf_range(9.0, 20.0), room - 8.0)
			if h < 6.0:
				continue
			var r = rng.randf_range(1.3, 2.0) if ring == 0 else rng.randf_range(1.0, 1.5)
			var col = NEON[rng.randi() % NEON.size()]
			var bulb = _tower(k, p, h, r, col, rng)
			towers.append({"p": p, "h": h, "r": r, "bulb": bulb, "col": col, "ring": ring, "a": a})
			# Panels and crystals at the tower foot for the props.
			spots.append({"kind": "panel", "pos": p + Vector3(cos(a), 0, sin(a)) * -(r + 0.15) + Vector3(0, 1.3, 0), "n": -Vector3(cos(a), 0, sin(a))})
	# Bridges: neighbours in the inner ring at mid height, and inner to outer.
	var inner = towers.filter(func(t): return t.ring == 0)
	var outer = towers.filter(func(t): return t.ring == 1)
	for i in inner.size():
		var t0 = inner[i]
		var t1 = inner[(i + 1) % inner.size()]
		var y = minf(t0.h, t1.h) * 0.55
		var a = t0.p + Vector3(0, y, 0)
		var b = t1.p + Vector3(0, y, 0)
		var dir = (b - a).normalized()
		_bridge(k, a + dir * t0.r, b - dir * t1.r, t0.col)
	for t0 in outer:
		var best = null
		var bd = INF
		for t1 in inner:
			var d = t0.p.distance_to(t1.p)
			if d < bd:
				bd = d
				best = t1
		if best and bd < 32.0:
			var y = minf(t0.h, best.h) * 0.7
			var a = t0.p + Vector3(0, y, 0)
			var b = best.p + Vector3(0, y * 0.9, 0)
			var dir = (b - a).normalized()
			_bridge(k, a + dir * t0.r, b - dir * best.r, t0.col, 1.3)
	# Hanging pods from the ceiling (the pods themselves are destructible props).
	for i in 14:
		var a = rng.randf() * TAU
		var f = rng.randf_range(0.15, 0.6)
		var x = c.x + cos(a) * ch.r.x * f
		var z = c.z + sin(a) * ch.r.z * f
		var top = ceil_y(ch, x, z)
		var y_end = top - rng.randf_range(5.0, 12.0)
		var clear = true
		for t in towers:
			if Vector2(x - t.p.x, z - t.p.z).length() < t.r * 2.5 + 3.0:
				clear = false
		if not clear or y_end < fy + 8.0:
			continue
		var e = _chain(k, x, z, top, y_end)
		spots.append({"kind": "pod", "pos": e + Vector3(0, -0.6, 0), "n": Vector3.DOWN})
	# Crystal growths around the plaza rim.
	for i in 5:
		var a = TAU * i / 5.0 + 0.3
		spots.append({"kind": "crystal", "pos": centre + Vector3(cos(a) * 9.0, 0.3, sin(a) * 9.0), "n": Vector3.UP})
	# A few lights only: the plaza and two over the streets.
	var l = Fx.light(Color(0.3, 0.95, 0.85), 2.4, 38.0, 200.0)
	l.position = centre + Vector3(0, 14.0, 0)
	root.add_child(l)
	for a in [PI * 0.35, PI * 1.35]:
		var l2 = Fx.light(Color(0.75, 0.4, 1.0), 1.8, 26.0, 160.0)
		l2.position = centre + Vector3(cos(a) * fr.x * 0.6, 7.0, sin(a) * fr.y * 0.6)
		root.add_child(l2)


func _market(ch, k, spots, rng, root) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	var fr = floor_radii(ch)
	# The Glowstreet runs west -> east through the market and bends south-west.
	var a0 = Vector3(c.x - fr.x * 0.95, fy, c.z - 2.0)
	var a1 = Vector3(c.x + fr.x * 0.8, fy, c.z + 3.0)
	_street(k, a0, a1, Kit.PINK, 3.0)
	_street(k, Vector3(c.x - 3, fy, c.z - fr.y * 0.95), Vector3(c.x - 3, fy, c.z + fr.y * 0.9), Kit.TEAL, 2.4)
	# Stalls along both sides: posts, a striped canopy, a counter and wares.
	var cols = [Kit.PINK, Kit.TEAL, Kit.AMBER, Kit.VIOLET, Kit.LIME]
	var n = 0
	for side in [-1.0, 1.0]:
		for i in 5:
			var t = (i + 0.5) / 5.0
			var p = a0.lerp(a1, t) + Vector3(0, 0, side * 5.0)
			if absf(p.x - (c.x - 3)) < 3.0:
				continue
			if floor_frac(ch, p.x, p.z) > 0.85:
				continue
			var col = cols[n % cols.size()]
			n += 1
			var face = 0.0 if side < 0 else PI
			var bs = Basis(Vector3.UP, face)
			# The stall (posts, canopy, counter, wares) is one breakable prop;
			# the tech panel on its counter goes down with it.
			var panel = {"kind": "panel", "pos": p + bs * Vector3(0, 0.55, -0.15), "n": bs * Vector3(0, 0, 1)}
			spots.append({"kind": "stall", "pos": p, "n": bs * Vector3(0, 0, 1), "color": col, "variant": (n - 1) % cols.size(), "children": [panel]})
	# Lanterns strung across the street.
	for i in 6:
		var p = a0.lerp(a1, (i + 0.5) / 6.0)
		var top = ceil_y(ch, p.x, p.z)
		var e = _chain(k, p.x, p.z, top, fy + 6.0)
		spots.append({"kind": "lantern", "pos": e, "n": Vector3.BACK, "color": cols[i % cols.size()]})
	for i in 4:
		var a = rng.randf() * TAU
		var p = c + Vector3(cos(a) * fr.x * 0.5, 0, sin(a) * fr.y * 0.5)
		spots.append({"kind": "pod", "pos": Vector3(p.x, ceil_y(ch, p.x, p.z) - 4.0, p.z), "n": Vector3.DOWN})
	var l = Fx.light(Color(1.0, 0.45, 0.8), 1.8, 26.0, 150.0)
	l.position = Vector3(c.x, fy + 8.0, c.z)
	root.add_child(l)


func _spires(ch, k, spots, rng, root) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	var fr = floor_radii(ch)
	for i in 8:
		var a = TAU * i / 8.0 + rng.randf_range(-0.2, 0.2)
		var f = rng.randf_range(0.35, 0.75)
		var p = Vector3(c.x + cos(a) * fr.x * f, fy, c.z + sin(a) * fr.y * f)
		if absf(p.z - c.z) < 3.5 and p.x > c.x:
			continue   # keep the street to the city clear
		var top = ceil_y(ch, p.x, p.z) - 2.0
		var h = top - fy
		var r = rng.randf_range(0.9, 1.5)
		var col = NEON[i % NEON.size()]
		k.add(Kit.cyl(r * 1.5, r * 1.8, 3.0, 8), Kit.at(p + Vector3(0, -1.0, 0)), Kit.CHITIN)
		k.add(Kit.cyl(0.05, r, h, 8), Kit.at(p + Vector3(0, h * 0.5, 0)), Kit.CHITIN_LT)
		k.cyl_shape(r * 0.7, h * 0.7, Kit.at(p + Vector3(0, h * 0.35, 0)))
		var y = 3.0
		while y < h - 3.0:
			var rr = r * (1.0 - y / h)
			k.add(Kit.torus(rr * 1.05, rr * 1.35 + 0.1, 12), Kit.at(p + Vector3(0, y, 0)), col)
			y += rng.randf_range(2.5, 4.0)
		# a pod clinging halfway up
		spots.append({"kind": "egg", "pos": p + Vector3(cos(a + 1.0) * (r * 0.6 + 0.4), h * 0.25, sin(a + 1.0) * (r * 0.6 + 0.4)), "n": Vector3(cos(a + 1.0), 0, sin(a + 1.0))})
	# A spiral walkway around the central spire, up to a lookout.
	var centre = Vector3(c.x - 4.0, fy, c.z + 3.0)
	var ch_top = ceil_y(ch, centre.x, centre.z)
	k.add(Kit.cyl(1.4, 2.0, ch_top - fy + 3.0, 10), Kit.at(centre + Vector3(0, (ch_top - fy) * 0.5 - 1.5, 0)), Kit.CHITIN)
	k.cyl_shape(1.6, ch_top - fy, Kit.at(centre + Vector3(0, (ch_top - fy) * 0.5, 0)))
	var steps = 16
	var rise = (ch_top - fy - 6.0) / steps
	for s in steps:
		var a = s * 0.55
		var p = centre + Vector3(cos(a) * 3.0, 1.0 + s * rise, sin(a) * 3.0)
		var bs = Basis(Vector3.UP, -a)
		k.add(Kit.box(Vector3(2.2, 0.25, 1.4)), Transform3D(bs, p), Kit.CHITIN_LT)
		k.box_shape(Vector3(2.2, 0.25, 1.4), Transform3D(bs, p))
		k.add(Kit.box(Vector3(0.12, 0.06, 1.4)), Transform3D(bs, p + bs * Vector3(1.05, 0.15, 0)), Kit.VIOLET)
	var l = Fx.light(Color(0.6, 0.45, 1.0), 1.8, 28.0, 150.0)
	l.position = Vector3(c.x, fy + 10.0, c.z)
	root.add_child(l)


func _garden(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	var fr = floor_radii(ch)
	var cols = [Kit.LIME, Kit.TEAL, Kit.PINK, Kit.VIOLET]
	for i in 14:
		var a = rng.randf() * TAU
		var f = sqrt(rng.randf()) * 0.85
		var p = Vector3(c.x + cos(a) * fr.x * f, fy, c.z + sin(a) * fr.y * f)
		var room = ceil_y(ch, p.x, p.z) - fy - 2.0
		var h = minf(rng.randf_range(2.0, 7.5), room)
		if h < 1.5:
			continue
		rng.randf_range(0.35, 0.55)   # (the cap used to vary; keeps the layout)
		var col = cols[i % cols.size()]
		# a breakable mushroom (hive_props.gd "shroom", 4 m tall at scale 1)
		spots.append({"kind": "shroom", "pos": p, "n": Vector3.BACK, "color": col, "scale": h / 4.0})
	# Little glowing sprout beds.
	for i in 30:
		var a = rng.randf() * TAU
		var f = sqrt(rng.randf()) * 0.9
		var p = Vector3(c.x + cos(a) * fr.x * f, fy + 0.1, c.z + sin(a) * fr.y * f)
		k.strut(p + Vector3(0, -1.0, 0), p + Vector3(0, rng.randf_range(0.4, 1.2), 0), 0.04, Kit.BONE, 0.02, 4)
		k.add(Kit.sphere(0.12, 6, 3), Kit.at(p + Vector3(0, 1.2, 0)), cols[i % cols.size()])
	for i in 4:
		var a = TAU * i / 4.0 + 0.4
		spots.append({"kind": "crystal", "pos": Vector3(c.x + cos(a) * fr.x * 0.55, fy + 0.2, c.z + sin(a) * fr.y * 0.55), "n": Vector3.UP})


func _museum(ch, k, spots, rng, root) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	# Entrance arch from the city side (south, +z).
	var gate = Vector3(c.x, fy, c.z + 9.0)
	for sx in [-2.6, 2.6]:
		k.add(Kit.box(Vector3(0.7, 6.5, 0.7)), Kit.at(gate + Vector3(sx, 2.0, 0)), Kit.CHITIN_LT)
		k.box_shape(Vector3(0.7, 6.5, 0.7), Kit.at(gate + Vector3(sx, 2.0, 0)))
	k.add(Kit.box(Vector3(6.0, 0.7, 0.8)), Kit.at(gate + Vector3(0, 5.3, 0)), Kit.CHITIN)
	k.box_shape(Vector3(6.0, 0.8, 0.85), Kit.at(gate + Vector3(0, 5.2, 0)))
	k.add(Kit.box(Vector3(5.6, 0.12, 0.85)), Kit.at(gate + Vector3(0, 4.9, 0)), Kit.AMBER)
	var sign = Label3D.new()
	sign.text = "MUSEUM OF EARTH\nadmission: 1 crystal (honour system)"
	sign.font_size = 48
	sign.pixel_size = 0.006
	sign.outline_size = 10
	sign.modulate = Color(1.0, 0.85, 0.5)
	sign.position = gate + Vector3(0, 6.1, 0.45)
	sign.visibility_range_end = 45.0
	root.add_child(sign)
	# Velvet ropes between brass posts around the exhibits.
	for i in 10:
		var a = TAU * i / 10.0
		var p = Vector3(c.x + cos(a) * 6.5, fy, c.z + sin(a) * 5.5)
		k.add(Kit.cyl(0.06, 0.08, 2.2, 6), Kit.at(p + Vector3(0, 0.1, 0)), Kit.GOLD)
		k.cyl_shape(0.09, 1.2, Kit.at(p + Vector3(0, 0.6, 0)))
		var a2 = TAU * (i + 1) / 10.0
		var q = Vector3(c.x + cos(a2) * 6.5, fy, c.z + sin(a2) * 5.5)
		if i != 2:
			k.strut(p + Vector3(0, 0.95, 0), q + Vector3(0, 0.95, 0), 0.035, Color(0.7, 0.05, 0.1, 0.15), -1.0, 4)
	var l = Fx.light(Color(1.0, 0.85, 0.6), 1.6, 18.0, 120.0)
	l.position = Vector3(c.x, fy + 6.0, c.z)
	root.add_child(l)
	for i in 3:
		spots.append({"kind": "panel", "pos": Vector3(c.x - 10.0 + i * 10.0, fy + 1.4, c.z - 9.5), "n": Vector3.BACK})


func _halls(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	var fr = floor_radii(ch)
	# Ribbed arches across the hall.
	for i in 6:
		var x = c.x - fr.x * 0.8 + i * fr.x * 1.6 / 5.0
		var half = fr.y * sqrt(maxf(0.0, 1.0 - pow((x - c.x) / fr.x, 2))) * 0.95
		var top = ceil_y(ch, x, c.z) - 1.0
		var prev = Vector3(x, fy - 1.5, c.z - half)
		for s in 8:
			var t = float(s + 1) / 8.0
			var ang = PI * t
			var p = Vector3(x, fy + sin(ang) * (top - fy), c.z - cos(ang) * half)
			k.strut(prev, p, 0.45, Kit.CHITIN, 0.35, 6)
			k.strut_shape(prev, p, 0.42)
			if s % 2 == 1:
				k.add(Kit.sphere(0.25, 6, 3), Kit.at(p), Kit.LIME)
			prev = p
	# Nursery pools: glowing discs on the floor.
	for i in 4:
		var a = TAU * i / 4.0 + 0.5
		var p = Vector3(c.x + cos(a) * fr.x * 0.45, fy + 0.15, c.z + sin(a) * fr.y * 0.4)
		k.add(Kit.cyl(2.6, 2.8, 1.6, 16), Kit.at(p + Vector3(0, -0.7, 0)), Kit.CHITIN_LT)
		k.cyl_shape(2.75, 1.6, Kit.at(p + Vector3(0, -0.7, 0)))
		k.add(Kit.cyl(2.3, 2.3, 0.1, 16), Kit.at(p + Vector3(0, 0.12, 0)), Color(0.4, 1.0, 0.4, 0.7))
		for j in 3:
			var b = a + TAU * j / 3.0
			spots.append({"kind": "egg", "pos": p + Vector3(cos(b) * 3.6, 0.2, sin(b) * 3.6), "n": Vector3.UP})
	for i in 6:
		var a = rng.randf() * TAU
		var p = c + Vector3(cos(a) * fr.x * 0.7, 0, sin(a) * fr.y * 0.7)
		spots.append({"kind": "egg", "pos": Vector3(p.x, fy + 0.2, p.z), "n": Vector3.UP})


func _prison(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	# A guard tower in the middle with a searchlight eye.
	var p = Vector3(c.x, fy, c.z + 2.0)
	k.add(Kit.cyl(1.0, 1.6, 9.0, 8), Kit.at(p + Vector3(0, 3.0, 0)), Kit.CHITIN)
	k.cyl_shape(1.3, 8.0, Kit.at(p + Vector3(0, 4.0, 0)))
	k.add(Kit.cyl(2.2, 1.6, 1.4, 10), Kit.at(p + Vector3(0, 8.0, 0)), Kit.CHITIN_LT)
	k.cyl_shape(2.2, 1.6, Kit.at(p + Vector3(0, 8.1, 0)))
	k.add(Kit.sphere(0.7, 10, 5), Kit.at(p + Vector3(0, 8.4, 1.8)), Kit.RED + Color(0, 0, 0, 1.0))
	k.add(Kit.torus(2.1, 2.35, 16), Kit.at(p + Vector3(0, 8.7, 0)), Kit.PINK)
	for i in 3:
		var a = TAU * i / 3.0 + 0.4
		spots.append({"kind": "panel", "pos": p + Vector3(cos(a) * 1.75, 1.6, sin(a) * 1.75), "n": Vector3(cos(a), 0, sin(a))})


func _antechamber(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	# A royal carpet from the halls/prison side to the throne tunnel (north).
	k.add(Kit.box(Vector3(3.0, 1.0, 20.0)), Kit.at(Vector3(c.x, fy - 0.38, c.z - 2.0)), Color(0.6, 0.05, 0.15, 0.1))
	# The gold edging wraps the carpet's edge (it used to end flush with it:
	# two faces in one plane down both sides and across both ends, flickering),
	# and the whole strip is solid, like the floor it lies on.
	k.add(Kit.box(Vector3(0.26, 1.0, 20.1)), Kit.at(Vector3(c.x - 1.42, fy - 0.36, c.z - 2.0)), Kit.GOLD)
	k.add(Kit.box(Vector3(0.26, 1.0, 20.1)), Kit.at(Vector3(c.x + 1.42, fy - 0.36, c.z - 2.0)), Kit.GOLD)
	k.box_shape(Vector3(3.1, 1.0, 20.1), Kit.at(Vector3(c.x, fy - 0.37, c.z - 2.0)))
	for side in [-1.0, 1.0]:
		for i in 3:
			var p = Vector3(c.x + side * 5.5, fy, c.z - 8.0 + i * 6.0)
			var h = ceil_y(ch, p.x, p.z) - fy + 1.0
			k.add(Kit.cyl(0.7, 0.9, h + 2.0, 8), Kit.at(p + Vector3(0, h * 0.5 - 1.0, 0)), Kit.CHITIN_LT)
			k.cyl_shape(0.8, h, Kit.at(p + Vector3(0, h * 0.5, 0)))
			k.add(Kit.torus(0.75, 0.95, 12), Kit.at(p + Vector3(0, 2.5, 0)), Kit.GOLD + Color(0, 0, 0, 0.5))
	spots.append({"kind": "crystal", "pos": Vector3(c.x - 3.0, fy + 0.2, c.z - 11.0), "n": Vector3.UP})
	spots.append({"kind": "crystal", "pos": Vector3(c.x + 3.0, fy + 0.2, c.z - 11.0), "n": Vector3.UP})


func _outpost(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	var fr = floor_radii(ch)
	var col = NEON[rng.randi() % NEON.size()]
	_hut(k, Vector3(c.x + fr.x * 0.35, fy, c.z - fr.y * 0.3), 2.6, rng.randf() * TAU, col)
	_hut(k, Vector3(c.x - fr.x * 0.4, fy, c.z - fr.y * 0.25), 1.9, rng.randf() * TAU, col)
	_crates(spots, Vector3(c.x + 1.0, fy, c.z + fr.y * 0.35), rng, 4)
	# A scanner mast with a dish.
	var m = Vector3(c.x - 1.5, fy, c.z + 1.0)
	k.strut(m + Vector3(0, -1.0, 0), m + Vector3(0, 5.0, 0), 0.15, Kit.CHITIN, 0.08, 6)
	k.add(Kit.sphere(1.0, 10, 4, 0.6), Kit.at(m + Vector3(0, 5.2, 0), Vector3(30, 0, 0)), Kit.CHITIN_LT)
	k.add(Kit.sphere(0.2, 6, 3), Kit.at(m + Vector3(0, 5.5, 0.5)), col)
	k.cyl_shape(0.2, 6.0, Kit.at(m + Vector3(0, 2.0, 0)))
	k.cyl_shape(1.0, 0.6, Kit.at(m + Vector3(0, 5.2, 0), Vector3(30, 0, 0)))
	spots.append({"kind": "panel", "pos": m + Vector3(0, 1.4, 0.2), "n": Vector3.BACK})
	spots.append({"kind": "crystal", "pos": Vector3(c.x + fr.x * 0.6, fy + 0.2, c.z + fr.y * 0.3), "n": Vector3.UP})


func _crossroads(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	# A roundabout with a glowing totem in the middle.
	k.add(Kit.cyl(3.0, 3.3, 2.0, 16), Kit.at(Vector3(c.x, fy - 0.6, c.z)), Kit.CHITIN_LT)
	k.cyl_shape(3.3, 2.0, Kit.at(Vector3(c.x, fy - 0.6, c.z)))
	k.add(Kit.torus(2.9, 3.2, 20), Kit.at(Vector3(c.x, fy + 0.4, c.z)), Kit.TEAL)
	for i in 4:
		k.add(Kit.sphere(0.8 - i * 0.12, 10, 5), Kit.at(Vector3(c.x, fy + 1.2 + i * 1.3, c.z)), [Kit.CHITIN, Kit.VIOLET, Kit.CHITIN, Kit.TEAL][i])
	k.cyl_shape(0.8, 6.0, Kit.at(Vector3(c.x, fy + 3.0, c.z)))
	_crates(spots, Vector3(c.x + 7.0, fy, c.z + 5.0), rng, 3)
	spots.append({"kind": "crystal", "pos": Vector3(c.x - 8.0, fy + 0.2, c.z + 4.0), "n": Vector3.UP})


func _vault(ch, k, spots, rng) -> void:
	var c: Vector3 = ch.c
	var fy: float = ch.floor
	# Shelves of crystal (props) behind a round vault door frame.
	for i in 3:
		var a = PI * 0.6 + i * 0.5
		var p = Vector3(c.x + cos(a) * 6.0, fy, c.z + sin(a) * 6.0)
		var bs = Basis(Vector3.UP, -a + PI * 0.5)
		for s in 3:
			k.add(Kit.box(Vector3(2.4, 0.15, 0.8)), Transform3D(bs, p + Vector3(0, 0.6 + s * 1.1, 0)), Kit.CHITIN_LT)
		for sx in [-1.15, 1.15]:
			k.add(Kit.box(Vector3(0.12, 3.6, 0.8)), Transform3D(bs, p + bs * Vector3(sx, 1.2, 0)), Kit.CHITIN)
		k.box_shape(Vector3(2.4, 3.4, 0.8), Transform3D(bs, p + Vector3(0, 1.4, 0)))
		spots.append({"kind": "crystal", "pos": p + Vector3(0, 1.8, 0), "n": Vector3.UP, "small": true})
	var ring_c = Vector3(c.x + 7.0, fy + 3.0, c.z)
	k.add(Kit.torus(3.0, 3.6, 24), Kit.at(ring_c, Vector3(0, 0, 90)), Kit.GOLD)
	for i in 12:     # the ring as twelve short bars: you can fly through it, not into it
		var a0 = TAU * i / 12.0
		var a1 = TAU * (i + 1) / 12.0
		k.strut_shape(ring_c + Vector3(0, sin(a0), cos(a0)) * 3.3, ring_c + Vector3(0, sin(a1), cos(a1)) * 3.3, 0.3)


## Billboard signposts at each tunnel mouth: where the tunnel goes, its lock
## if it has one, and - in gold - which one is the WAY DOWN toward the Queen,
## or - in white - the way back TO THE SURFACE. Big enough to read from the
## far side of a hall. The halls under a shaft get an exit sign as well.
func _signposts(id: String, root: Node3D) -> void:
	var ch = Layout.CHAMBERS[id]
	for tk in Layout.TUNNELS:
		var t = Layout.TUNNELS[tk]
		var end = -1
		if t.from == id:
			end = 0
		elif t.to == id:
			end = t.pts.size() - 1
		if end < 0 or t.get("squeeze", false):
			continue   # the secret vents stay secret
		var other = t.to if end == 0 else t.from
		var p: Vector3 = t.pts[end]
		var inward = (Vector3(ch.c.x, p.y, ch.c.z) - p)
		if inward.length() > 0.1:
			p += inward.normalized() * 2.0
		var txt = "> " + Layout.CHAMBERS[other].name
		var col = Color(0.75, 1.0, 0.9)
		if Layout.is_way(id, tk, ["heart"]):
			txt = "WAY DOWN\n" + txt
			col = Color(1.0, 0.82, 0.3)
		elif Layout.is_way(id, tk, Layout.EXITS):
			txt = "TO THE SURFACE\n" + txt
			col = Color(1.0, 1.0, 1.0)
		for g in Layout.GATES:
			if Layout.GATES[g].tunnel == tk:
				var lay = Layout.GATES[g].layer
				txt += "\n(signal lock, layer %d)" % lay
		_sign(root, txt, Vector3(p.x, maxf(p.y + 1.6, ch.floor + 2.4), p.z), col)
	if id in Layout.EXITS:
		_sign(root, "EXIT\nstraight up the shaft", Vector3(ch.c.x, ch.floor + 4.5, ch.c.z), Color(1.0, 1.0, 1.0))


func _sign(root: Node3D, txt: String, at: Vector3, col: Color) -> void:
	var lbl = Label3D.new()
	lbl.text = txt
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.font_size = 56
	lbl.pixel_size = 0.0075
	lbl.outline_size = 14
	lbl.modulate = col
	lbl.position = at
	lbl.visibility_range_end = 70.0
	lbl.no_depth_test = false
	root.add_child(lbl)


## Every tunnel gets glowing gold arrows along its floor that point the way
## DOWN (toward the Queen's Throne Room by the shortest open route): follow
## them to go deeper, fly against them to get out. The secret vents get none.
func build_arrows(tk: String, t: Dictionary, root: Node3D) -> void:
	if t.get("squeeze", false):
		return
	var dist = Layout.route_dist(["heart"])
	var pts: Array = t.pts.duplicate()
	if dist[t.from] < dist[t.to]:
		pts.reverse()          # the arrows run from the far end to the near one
	var k = Kit.new()
	var r: float = t.r
	var gold = Color(1.0, 0.8, 0.25, 1.0)
	var arm = Kit.box(Vector3(0.16, 0.05, 0.95))
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var d = b - a
		var L = d.length()
		if L < 4.0:
			continue
		var fwd = d / L
		var side = fwd.cross(Vector3.UP).normalized()
		var up = side.cross(fwd).normalized()
		var n = maxi(int(L / 11.0), 1)
		for j in n:
			var c = a.lerp(b, (j + 0.5) / n) - up * (r - 0.55)
			for m in 2:        # two chevrons, one behind the other: >>
				var tip = c + fwd * (0.45 - m * 0.75)
				for s in [-1.0, 1.0]:
					var along = (fwd * 0.72 + side * s * 0.69).normalized()
					k.add(arm, Transform3D(Basis.looking_at(along, up), tip - along * 0.45), gold)
	if k.is_empty():
		return
	var mi = k.instance(70.0)
	mi.name = "way_arrows"
	root.add_child(mi)


## A glowing street down a city tunnel (tunnels with "street": true), with
## lamps every ~10 m. Returns prop spots (the lamp posts are breakable).
func build_tunnel(t: Dictionary, root: Node3D) -> Array:
	var spots = []
	var k = Kit.new()
	var r: float = t.r
	for i in t.pts.size() - 1:
		var a: Vector3 = t.pts[i]
		var b: Vector3 = t.pts[i + 1]
		var fa = a - Vector3(0, r - 0.35, 0)
		var fb = b - Vector3(0, r - 0.35, 0)
		var d = fb - fa
		var L = d.length()
		var basis = Basis.looking_at(d.normalized(), Vector3.UP)
		var mid = (fa + fb) * 0.5
		k.add(Kit.box(Vector3(2.0, 2.4, L + 0.6)), Transform3D(basis, mid - basis.y * 1.1), Kit.CHITIN_LT)
		k.box_shape(Vector3(2.0, 2.4, L + 0.6), Transform3D(basis, mid - basis.y * 1.1))
		k.add(Kit.box(Vector3(0.2, 0.05, L + 0.6)), Transform3D(basis, mid + basis.y * 0.12), Kit.PINK)
		var n = int(L / 10.0)
		for j in n:
			var p = fa.lerp(fb, (j + 0.5) / max(n, 1))
			var side = basis.x * (1.3 if j % 2 == 0 else -1.3)
			spots.append({"kind": "post", "pos": p + side, "n": Vector3.BACK, "color": Kit.TEAL})
	var mi = k.instance(90.0)
	mi.name = "street"
	root.add_child(mi)
	var b = k.body("hive_street_" + str(t.get("from", "")) + "_" + str(t.get("to", "")))
	if b:
		root.add_child(b)
	return spots
