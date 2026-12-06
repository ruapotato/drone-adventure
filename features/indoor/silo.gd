extends RefCounted
## "The Old Silo": a 5 m wide, 15 m tall grain silo, a vertical climb for an
## underpowered whoop. Enter through the small door or a rust hole at 9 m;
## climb past cross beams and a rotten plank floor to a crate hung under the
## cone roof, which hides the secret. The roof hatch at the very top is open.

const METAL := Color("#a9b3ba")
const METAL_D := Color("#8c969d")
const RUST := Color("#9a5a36")
const CONCRETE := Color("#9a9a94")
const WOOD := Color("#8d6a45")
const WOOD_D := Color("#5b3a29")
const STEEL := Color("#6f777e")
const LAMP := Color("#fff1c9")

const FOOTPRINT := Vector2(7.0, 7.0)
const HEIGHT := 17.6  # top of the roof hatch above the floor (for hoop/gate clearance)
const R := 2.5
const T := 0.15
const H := 15.0
const N := 28


static func build(b, foundation_depth: float, front_drop := 0.0) -> Dictionary:
	var crystals = []
	b.kinds = {
		METAL: b.K_CORRUGATED, METAL_D: b.K_CORRUGATED, RUST: b.K_RUST, CONCRETE: b.K_CONCRETE,
		WOOD: b.K_PLANKS, WOOD_D: b.K_WOOD, STEEL: b.K_METAL,
		RUST.darkened(0.12): b.K_RUST,
	}
	b.cube(-3.4, 3.4, -foundation_depth, 0.0, -3.4, 3.4, CONCRETE)
	var steps = int(ceil((front_drop - 0.1) / 0.2))
	for k in steps:
		var z0 = 3.4 + k * 0.32
		b.cube(-0.8, 0.8, -foundation_depth, -0.2 * (k + 1), z0, z0 + 0.32, CONCRETE)
	var rc = R + T * 0.5
	var w = TAU * rc / N * 1.06
	for k in N:
		var theta = k * TAU / N
		var gaps = []
		if k == 7:
			gaps.append([0.0, 1.6])  # door, facing +z
		if k == 19 or k == 20:
			gaps.append([9.2, 10.8])  # rust hole
		var spans = _spans(0.0, H, gaps)
		var color = METAL if k % 2 == 0 else METAL_D
		for sp in spans:
			var center = Vector3(cos(theta) * rc, (sp[0] + sp[1]) * 0.5, sin(theta) * rc)
			b.box(Vector3(w, sp[1] - sp[0], T), center, RUST if (k == 18 or k == 21) and sp[0] > 8.0 else color,
				Vector3(0, rad_to_deg(PI * 0.5 - theta), 0))
	# Hoops
	for y in [0.1, 5.0, 10.0, 14.9]:
		for k in N:
			var theta = k * TAU / N
			if (k == 7 and y < 1.6) or ((k == 19 or k == 20) and y > 9.2 and y < 10.8):
				continue
			b.box(Vector3(w, 0.08, 0.04), Vector3(cos(theta) * (R + T + 0.02), y, sin(theta) * (R + T + 0.02)), STEEL,
				Vector3(0, rad_to_deg(PI * 0.5 - theta), 0), false)
	# Door frame and outside ladder
	b.cube(-0.36, 0.36, 1.6, 1.7, 2.45, 2.75, STEEL)
	for lz in [-0.25, 0.25]:
		b.cube(2.75, 2.8, 0.0, 15.5, lz - 0.025, lz + 0.025, STEEL)
	var y = 0.3
	while y < 15.4:
		b.cube(2.75, 2.8, y, y + 0.03, -0.25, 0.25, STEEL)
		y += 0.35

	# --- Inside: obstacles on the way up ------------------------------------------
	b.cube(-R, R, 3.9, 4.1, -0.08, 0.08, WOOD_D)
	crystals.append(["beam_low", Vector3(1.2, 4.1, 0.0), 10, 0.4])
	b.cube(-0.08, 0.08, 7.4, 7.6, -R, R, WOOD_D)
	crystals.append(["beam_mid", Vector3(0.0, 7.6, -1.1), 15, 0.4])
	for z in [-0.9, 0.9]:
		b.cube(-R, R, 10.4, 10.6, z - 0.08, z + 0.08, WOOD_D)
	crystals.append(["beam_high", Vector3(0.8, 10.6, 0.9), 20, 0.4])
	crystals.append(["rust_hole", Vector3(cos(deg_to_rad(250.0)) * rc, 9.2, sin(deg_to_rad(250.0)) * rc), 20, 0.4])
	crystals.append(["silo_floor", Vector3(0.8, 0.0, -0.6), 5, 0.6])
	# Rotten plank floor at 12.8 m; one plank is broken through
	for k in 11:
		var zc = -2.25 + k * 0.45
		var outer = minf(absf(zc) + 0.15, R - 0.02)
		var half = sqrt(maxf(R * R - outer * outer, 0.0)) - 0.03
		if half < 0.2:
			continue
		if k == 7:
			b.cube(-half, 0.3, 12.75, 12.85, zc - 0.15, zc + 0.15, WOOD)
			b.cube(1.0, half, 12.75, 12.85, zc - 0.15, zc + 0.15, WOOD)
		else:
			b.cube(-half, half, 12.75, 12.85, zc - 0.15, zc + 0.15, WOOD)
	for z in [-1.6, 1.6]:
		b.cube(-1.9, 1.9, 12.6, 12.75, z - 0.06, z + 0.06, WOOD_D)
	crystals.append(["plank_floor", Vector3(-1.2, 12.85, -1.0), 25, 0.45])

	# --- Cone roof with an open hatch, crossbar and secret crate ---------------------
	var cone = {"top_radius": 0.35, "bottom_radius": R + T + 0.02, "height": 2.4}
	for k in N:
		var a0 = k * TAU / N
		var a1 = (k + 1) * TAU / N
		var b0 = Vector3(cos(a0) * cone.bottom_radius, H, sin(a0) * cone.bottom_radius)
		var b1 = Vector3(cos(a1) * cone.bottom_radius, H, sin(a1) * cone.bottom_radius)
		var t0 = Vector3(cos(a0) * cone.top_radius, H + cone.height, sin(a0) * cone.top_radius)
		var t1 = Vector3(cos(a1) * cone.top_radius, H + cone.height, sin(a1) * cone.top_radius)
		var col = RUST if k % 2 == 0 else RUST.darkened(0.12)
		b.quad(b0, t0, t1, b1, col)  # outside
		b.quad(b0, b1, t1, t0, METAL_D)  # inside
	# Collision: one tilted box per cone facet (boxes only, so nothing concave).
	var slant = Vector2(cone.bottom_radius - cone.top_radius, cone.height)
	var tilt = atan2(slant.x, slant.y)
	for k in N:
		var theta = (k + 0.5) * TAU / N
		var mid_r = (cone.bottom_radius + cone.top_radius) * 0.5 + 0.05 * cos(tilt)
		var center = Vector3(cos(theta) * mid_r, H + cone.height * 0.5 + 0.05 * sin(tilt), sin(theta) * mid_r)
		var basis = Basis(Vector3.UP, PI * 0.5 - theta) * Basis(Vector3.RIGHT, -tilt)
		var shape = CollisionShape3D.new()
		var bs = BoxShape3D.new()
		bs.size = Vector3(TAU * cone.bottom_radius / N * 1.1, slant.length(), 0.1)
		shape.shape = bs
		shape.transform = Transform3D(basis, center)
		b.body.add_child(shape)
	b.cube(-0.45, 0.45, H + 2.4, H + 2.5, -0.45, -0.38, STEEL)  # hatch rim
	b.cube(-0.45, 0.45, H + 2.4, H + 2.5, 0.38, 0.45, STEEL)
	b.cube(-1.6, 1.6, 15.95, 16.05, -0.06, 0.06, WOOD_D)
	# Crate open on its +x face; the trophy sits inside
	b.cube(-0.35, 0.35, 16.05, 16.1, -0.35, 0.35, WOOD)
	b.cube(-0.35, 0.35, 16.7, 16.75, -0.35, 0.35, WOOD)
	b.cube(-0.35, -0.3, 16.1, 16.7, -0.35, 0.35, WOOD)
	b.cube(-0.3, 0.35, 16.1, 16.7, -0.35, -0.3, WOOD)
	b.cube(-0.3, 0.35, 16.1, 16.7, 0.3, 0.35, WOOD)
	b.cube(0.3, 0.35, 16.45, 16.7, -0.3, 0.3, WOOD)  # lip: opening is 35 cm tall

	b.glow(-0.1, 0.1, 6.0, 6.1, 2.38, 2.45, LAMP)
	b.glow(-0.1, 0.1, 13.4, 13.5, -2.45, -2.38, LAMP)
	b.light(Vector3(0, 6.0, 1.8), Color(1.0, 0.9, 0.75), 7.0, 0.9)
	b.light(Vector3(0, 13.5, -1.8), Color(1.0, 0.9, 0.75), 6.0, 0.8)
	b.cube(-0.7, 0.7, 2.0, 2.6, 2.66, 2.7, WOOD_D)
	var sign_label = b.label("OLD SILO", Vector3(0, 2.3, 2.72), 0.0, 0.0028)

	return {
		"title": "The Old Silo",
		"crystals": crystals,
		"secret": Vector3(-0.02, 16.1, 0.0),
		"secret_hint": "Look up. Way up.",
		"interior": AABB(Vector3(-R, 0.0, -R), Vector3(2 * R, H + 2.4, 2 * R)),
		"probe": AABB(Vector3(-0.72 * R, -0.6, -0.72 * R), Vector3(1.44 * R, H + 3.0, 1.44 * R)),
		"sign": sign_label,
	}


static func _spans(y0: float, y1: float, gaps: Array) -> Array:
	var out = []
	var cur = y0
	for g in gaps:
		if g[0] > cur:
			out.append([cur, g[0]])
		cur = maxf(cur, g[1])
	if cur < y1:
		out.append([cur, y1])
	return out
