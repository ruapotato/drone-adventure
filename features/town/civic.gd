extends RefCounted
## Sutherlin's civic buildings, each built into an xb.gd frame (floor or
## ground at y = 0, front toward +z):
##   school()  Sutherlin Elementary: a brick classroom wing with a flagpole
##   gym()     the gym (enterable: double doors at both ends and a side door,
##             maple floor, two hoops, bleachers, scoreboard, steel rafters)
##   playground()  jungle gym, slide, monkey bars, swings
##   church()  a white clapboard church; the front doors open into the bell
##             tower, which is hollow all the way up into the belfry (open
##             arches, a bell), and on into the nave (pews, altar)
##   ballpark()  a Little League field: backstop, dugouts, bleachers, foul
##             poles, outfield fence, light towers, scoreboard
##   shelter()  a picnic shelter with tables and a grill
##   fire_station()  one open bay with an engine, a hose tower
## Each returns {"gaps", "crystals", "openings", "probe", "lights", "people"}
## in the parent (town-frame) coordinates of the xb passed in. Painted ground
## (infield dirt, mulch, lines) goes through `paint` (town_paint.gd).

const XB = preload("res://features/town/xb.gd")
const Kit = preload("res://features/poi/poi_kit.gd")

const BRICK := Color("#8c4b3b")
const BRICK_D := Color("#6e3a2e")
const CONCRETE := Color("#a8a59d")
const BLOCK := Color("#b9b4a8")
const TRIM := Color("#f4f1ea")
const CHURCH_W := Color("#f3f1ea")
const ROOF_D := Color("#3a3c3f")
const ROOF_G := Color("#56616a")
const METAL_R := Color("#8e9aa3")
const GLASS := Color("#24303a")
const GLASS_LIT := Color("#ffd28a")
const STAINED := [Color("#c0392b"), Color("#2e5fa8"), Color("#d4a017"), Color("#2e8b57")]
const MAPLE := Color("#d6b07a")
const LINE_W := Color("#f2f2f2")
const LINE_R := Color("#b8322b")
const STEEL := Color("#7a848c")
const STEEL_D := Color("#4a5056")
const WOOD := Color("#9a6a43")
const WOOD_D := Color("#5b3a29")
const BLEACH := Color("#c9ced2")
const NET := Color("#e8e8e8")
const ORANGE := Color("#e06a1a")
const RED := Color("#b02a22")
const YELLOW := Color("#e8c22a")
const GREEN_B := Color("#2f6b3f")
const BLUE := Color("#2f5d9a")
const BRASS := Color("#b88a2a")
const LAMP := Color("#fff2c8")
const PEW := Color("#7a5236")
const CARPET := Color("#8a2b2b")
const FENCE := Color("#8f979c")
const WIND := Color("#24563a")
const NIGHT := "night"


static func kinds(b) -> void:
	var k = {
		BRICK: b.K_BRICK, BRICK_D: b.K_BRICK, CONCRETE: b.K_CONCRETE, BLOCK: b.K_CONCRETE, TRIM: b.K_PAINTED_WOOD,
		CHURCH_W: b.K_CLAPBOARD, ROOF_D: b.K_SHINGLE, ROOF_G: b.K_CORRUGATED, METAL_R: b.K_CORRUGATED,
		GLASS: b.K_PLAIN, GLASS_LIT: b.K_PLAIN, MAPLE: b.K_PLANKS, LINE_W: b.K_PLAIN, LINE_R: b.K_PLAIN,
		STEEL: b.K_METAL, STEEL_D: b.K_METAL, WOOD: b.K_PLANKS, WOOD_D: b.K_WOOD, BLEACH: b.K_METAL,
		NET: b.K_FABRIC, ORANGE: b.K_PAINTED_METAL, RED: b.K_PAINTED_METAL, YELLOW: b.K_PAINTED_METAL,
		GREEN_B: b.K_PAINTED_METAL, BLUE: b.K_PAINTED_METAL, BRASS: b.K_METAL, PEW: b.K_WOOD, CARPET: b.K_FABRIC,
		FENCE: b.K_METAL, WIND: b.K_FABRIC,
	}
	for c in STAINED:
		k[c] = b.K_PLAIN
	for kk in k:
		b.kinds[kk] = k[kk]


static func _spec() -> Dictionary:
	return {"gaps": [], "crystals": [], "openings": [], "probe": [], "lights": [], "people": []}


static func _gap(x, out: Dictionary, id: String, name: String, xf: Transform3D, hw: float, hh: float, reward: int) -> void:
	var g = {"id": id, "name": name, "xf": x.base * xf, "hw": hw, "hh": hh, "reward": reward}
	out.gaps.append(g)
	Kit.gap_marker(x.b, g.xf, hw, hh)


# =====================================================================================
# School
# =====================================================================================

## Classroom wing: 38 x 11 m, brick, flat roof with a parapet. Front +z.
static func school(x, found: float) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	var w = 38.0
	var d = 11.0
	var h = 4.4
	x.collide_default = false
	x.cube(-w * 0.5 - 0.1, w * 0.5 + 0.1, -found, 0.1, -d * 0.5 - 0.1, d * 0.5 + 0.1, CONCRETE, true)
	x.cube(-w * 0.5, w * 0.5, 0.1, h, -d * 0.5, d * 0.5, BRICK, true)
	x.cube(-w * 0.5 - 0.15, w * 0.5 + 0.15, h, h + 0.15, -d * 0.5 - 0.15, d * 0.5 + 0.15, CONCRETE, true)
	x.cube(-w * 0.5 - 0.15, w * 0.5 + 0.15, h + 0.15, h + 0.75, d * 0.5 - 0.1, d * 0.5 + 0.15, BRICK_D, false)
	x.cube(-w * 0.5 - 0.15, w * 0.5 + 0.15, h + 0.15, h + 0.75, -d * 0.5 - 0.15, -d * 0.5 + 0.1, BRICK_D, false)
	x.cube(-w * 0.5 - 0.15, -w * 0.5 + 0.1, h + 0.15, h + 0.75, -d * 0.5, d * 0.5, BRICK_D, false)
	x.cube(w * 0.5 - 0.1, w * 0.5 + 0.15, h + 0.15, h + 0.75, -d * 0.5, d * 0.5, BRICK_D, false)
	# Rooftop units.
	for ux in [-10.0, 6.0]:
		x.cube(ux - 1.0, ux + 1.0, h + 0.15, h + 1.25, -1.0, 1.0, STEEL, true)
	# Window bands (front and back), lit at night here and there.
	for sz in [1.0, -1.0]:
		var zw = sz * (d * 0.5 + 0.03)
		var k = 0
		var wx = -w * 0.5 + 1.6
		while wx < w * 0.5 - 1.5:
			if absf(wx) > 2.6:
				var lit = (k % 3 == 0) and sz > 0.0
				x.cube(wx - 1.1, wx + 1.1, 1.0, 2.9, zw - 0.03, zw + 0.03, GLASS_LIT if lit else GLASS, false, NIGHT if lit else "solid")
				x.cube(wx - 1.15, wx + 1.15, 0.92, 1.0, zw - 0.08, zw + 0.08, CONCRETE, false)
				x.cube(wx - 0.03, wx + 0.03, 1.0, 2.9, zw - 0.05, zw + 0.05, STEEL, false)
			wx += 3.2
			k += 1
	# Entrance: glass doors under a canopy on two columns, the name above.
	var zf = d * 0.5
	x.cube(-1.8, 1.8, 0.1, 2.6, zf, zf + 0.05, GLASS, false)
	x.cube(-0.02, 0.02, 0.1, 2.6, zf + 0.05, zf + 0.08, STEEL, false)
	x.cube(-2.8, 2.8, 3.0, 3.25, zf, zf + 3.2, CONCRETE, true)
	for px in [-2.5, 2.5]:
		x.cube(px - 0.15, px + 0.15, 0.1, 3.0, zf + 2.85, zf + 3.15, CONCRETE, true)
	x.cube(-2.9, 2.9, -found, 0.1, zf, zf + 3.4, CONCRETE, true)
	x.glow(-0.3, 0.3, 2.95, 3.0, zf + 1.3, zf + 1.9, LAMP, "lamp")
	var lab = x.label("SUTHERLIN ELEMENTARY", Vector3(0, 3.75, zf + 0.06), 0.0, 0.009, Color(0.95, 0.93, 0.85))
	lab.visibility_range_end = 120.0
	lab.outline_size = 6
	var lab2 = x.label("HOME OF THE BULLDOGS", Vector3(9.0, 3.75, zf + 0.06), 0.0, 0.006, Color(0.95, 0.85, 0.3))
	lab2.visibility_range_end = 60.0
	# Flagpole with a flag.
	x.cube(9.0 - 0.06, 9.0 + 0.06, 0.0, 9.0, zf + 4.5, zf + 4.62, STEEL, true)
	x.cube(9.0 - 0.6, 9.0 + 0.6, -0.2, 0.15, zf + 3.96, zf + 5.16, CONCRETE, true)
	x.cube(9.06, 10.6, 7.9, 8.85, zf + 4.54, zf + 4.58, RED, false)
	for k in 3:
		x.cube(9.06, 10.6, 8.05 + k * 0.28, 8.15 + k * 0.28, zf + 4.535, zf + 4.585, TRIM, false)
	x.cube(9.06, 9.75, 8.35, 8.85, zf + 4.53, zf + 4.59, BLUE, false)
	# Bike rack and a bench out front.
	for k in 6:
		var bx = -12.0 + k * 0.6
		x.box(Vector3(0.05, 0.8, 0.7), Vector3(bx, 0.4, zf + 2.0), STEEL, Vector3.ZERO, false)
	x.cube(-12.2, -8.8, 0.7, 0.76, zf + 1.6, zf + 2.4, STEEL, false)
	out.crystals.append(["school_roof", x.to_parent(Vector3(-10.0, h + 1.6, 0.0)), 20, 0.4, "On the school's air conditioner!"])
	out.people.append({"pos": x.to_parent(Vector3(-4.0, 0.1, zf + 3.0)), "preset": "coach", "seed": 4})
	return out


# =====================================================================================
# Gym
# =====================================================================================

## 23 x 30 m, long axis along z, doors at both ends (z = +-15) and on the
## -x side. Eaves at 7.5 m.
static func gym(x, found: float) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	var w = 23.0
	var d = 30.0
	var eave = 7.5
	var ridge = 9.3
	x.collide_default = true
	x.cube(-w * 0.5 - 0.1, w * 0.5 + 0.1, -found, 0.0, -d * 0.5 - 0.1, d * 0.5 + 0.1, CONCRETE, true)
	x.cube(-w * 0.5 + 0.2, w * 0.5 - 0.2, 0.0, 0.08, -d * 0.5 + 0.2, d * 0.5 - 0.2, MAPLE, true)
	var door_end = [-1.4, 1.4, 0.08, 2.6]
	var high = []
	for k in 5:
		var wx = -8.0 + k * 4.0
		high.append([wx - 1.2, wx + 1.2, 5.6, 6.8])
	x.wall_x(d * 0.5 - 0.15, -w * 0.5, w * 0.5, 0.0, eave, 0.3, [door_end], BRICK)
	x.wall_x(-d * 0.5 + 0.15, -w * 0.5, w * 0.5, 0.0, eave, 0.3, [door_end], BRICK)
	var side_holes = [[3.0, 4.6, 0.08, 2.4]]
	var hz = []
	for k in 6:
		var wz = -12.5 + k * 5.0
		hz.append([wz - 1.5, wz + 1.5, 5.6, 6.8])
	x.wall_z(-w * 0.5 + 0.15, -d * 0.5 + 0.3, d * 0.5 - 0.3, 0.0, eave, 0.3, side_holes + hz, BRICK)
	x.wall_z(w * 0.5 - 0.15, -d * 0.5 + 0.3, d * 0.5 - 0.3, 0.0, eave, 0.3, hz, BRICK)
	# Clerestory glass (closed) in the high windows.
	for wz in [-12.5, -7.5, -2.5, 2.5, 7.5, 12.5]:
		for sx in [-1.0, 1.0]:
			x.cube(sx * (w * 0.5 - 0.15) - 0.03, sx * (w * 0.5 - 0.15) + 0.03, 5.6, 6.8, wz - 1.5, wz + 1.5, GLASS_LIT, true, NIGHT)
	# Gable ends above the walls, roof.
	x.gable_end_z(d * 0.5 - 0.15, 0.0, w * 0.5, eave, ridge, 0.3, BRICK, true)
	x.gable_end_z(-d * 0.5 + 0.15, 0.0, w * 0.5, eave, ridge, 0.3, BRICK, true)
	x.gable_z(-d * 0.5, d * 0.5, 0.0, w * 0.5, eave, ridge, 0.4, 0.5, 0.15, ROOF_G, true)
	# Door frames and open leaves.
	for sz in [1.0, -1.0]:
		var zw = sz * (d * 0.5)
		x.cube(-1.55, 1.55, 2.6, 2.8, zw - 0.2, zw + 0.2, CONCRETE, false)
		x.box(Vector3(1.4, 2.5, 0.06), Vector3(-1.4 - 0.05, 1.33, zw - sz * 0.75), STEEL, Vector3(0, 90, 0), true)
		x.box(Vector3(1.4, 2.5, 0.06), Vector3(1.4 + 0.05, 1.33, zw - sz * 0.75), STEEL, Vector3(0, 90, 0), true)
	var gl = x.label("SUTHERLIN BULLDOGS", Vector3(0, 4.0, d * 0.5 + 0.02), 0.0, 0.012, Color(0.95, 0.85, 0.3))
	gl.visibility_range_end = 120.0
	# Court: lines, centre circle, keys.
	var cw = 14.0
	var cl = 26.0
	var y = 0.085
	for sx in [-1.0, 1.0]:
		x.cube(sx * cw * 0.5 - 0.05, sx * cw * 0.5 + 0.05, y, y + 0.005, -cl * 0.5, cl * 0.5, LINE_W, false)
	for sz in [-1.0, 0.0, 1.0]:
		x.cube(-cw * 0.5, cw * 0.5, y, y + 0.005, sz * cl * 0.5 - 0.05, sz * cl * 0.5 + 0.05, LINE_W, false)
	for k in 16:
		var a = k * TAU / 16.0
		x.box(Vector3(0.7, 0.005, 0.08), Vector3(sin(a) * 1.8, y + 0.0025, cos(a) * 1.8), LINE_W, Vector3(0, rad_to_deg(a) + 90.0, 0), false)
	for sz in [-1.0, 1.0]:
		x.cube(-2.45, 2.45, y - 0.002, y + 0.003, sz * cl * 0.5 - sz * 5.8, sz * cl * 0.5, LINE_R, false)
	# Hoops on brackets from the end walls.
	for sz in [-1.0, 1.0]:
		var zb = sz * (cl * 0.5 - 1.2)
		x.cube(-0.06, 0.06, 3.9, eave - 0.2, sz * (d * 0.5 - 0.3) - 0.06, sz * (d * 0.5 - 0.3) + 0.06, STEEL_D, true)
		x.member(Vector3(0, 4.0, sz * (d * 0.5 - 0.3)), Vector3(0, 3.6, zb + sz * 0.1), 0.08, 0.08, STEEL_D, true)
		x.cube(-0.9, 0.9, 2.9, 3.95, zb - 0.03, zb + 0.03, TRIM, true)
		x.cube(-0.3, 0.3, 3.05, 3.5, zb - sz * 0.035, zb - sz * 0.04, LINE_R, false)
		var rim = Vector3(0, 3.05, zb - sz * 0.38)
		Kit.ring(x, rim, 0.23, -0.02, 0.02, 10, 0.02, ORANGE, false)
		for k in 10:
			var a = (k + 0.5) * TAU / 10.0
			x.member(rim + Vector3(sin(a) * 0.23, -0.02, cos(a) * 0.23), rim + Vector3(sin(a) * 0.15, -0.42, cos(a) * 0.15), 0.012, 0.012, NET, false)
	_gap(x, out, "gym_swish", "Swish!", Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 3.05, cl * 0.5 - 1.2 - 0.38)), 0.19, 0.19, 35)
	# Bleachers along the +x wall (pull-out, 5 rows).
	for k in 5:
		var bx0 = w * 0.5 - 0.3 - (5 - k) * 0.75
		x.cube(bx0, w * 0.5 - 0.3, 0.08, 0.08 + (k + 1) * 0.42, -10.0, 10.0, BLEACH if k % 2 == 0 else WOOD, true)
	# Scoreboard high on the -z end wall.
	var sbz = -d * 0.5 + 0.35
	x.cube(-2.6, 2.6, 4.7, 6.3, sbz - 0.1, sbz + 0.2, Color("#151515"), true)
	x.glow(-2.3, -0.6, 5.2, 5.9, sbz + 0.2, sbz + 0.22, Color("#ff4a2a"), "glow")
	x.glow(0.6, 2.3, 5.2, 5.9, sbz + 0.2, sbz + 0.22, Color("#ff4a2a"), "glow")
	var sl = x.label("HOME          GUEST\n 42               38", Vector3(0, 5.55, sbz + 0.23), 0.0, 0.006, Color(1.0, 0.95, 0.75))
	sl.outline_size = 0
	sl.visibility_range_end = 45.0
	out.crystals.append(["scoreboard", x.to_parent(Vector3(0.0, 6.6, sbz + 0.05)), 30, 0.35, "Up on the gym scoreboard!"])
	# Steel rafters: a truss every 5 m (bottom chord at the eaves, top chord
	# under the roof, web diagonals). Fly over, under or between them.
	for k in 7:
		var tz = -15.0 + 2.5 + k * 4.2
		x.member(Vector3(-w * 0.5 + 0.3, eave - 0.3, tz), Vector3(w * 0.5 - 0.3, eave - 0.3, tz), 0.12, 0.16, STEEL_D, true)
		for sx in [-1.0, 1.0]:
			x.member(Vector3(sx * (w * 0.5 - 0.3), eave - 0.1, tz), Vector3(0, ridge - 0.35, tz), 0.12, 0.14, STEEL_D, true)
			for j in 3:
				var fx = sx * (w * 0.5 - 0.3) * (1.0 - (j + 0.5) / 3.0)
				var top_y = eave - 0.1 + (ridge - 0.35 - eave + 0.1) * ((j + 0.5) / 3.0)
				x.member(Vector3(fx, eave - 0.3, tz), Vector3(fx, top_y, tz), 0.05, 0.05, STEEL_D, false)
		x.glow(-0.4, 0.4, eave - 0.75, eave - 0.6, tz - 0.4, tz + 0.4, LAMP, "glow")
		x.cube(-0.02, 0.02, eave - 0.6, eave - 0.3, tz - 0.02, tz + 0.02, STEEL, false)
	_gap(x, out, "gym_doors", "Gym Doors", Transform3D(Basis(), Vector3(0, 1.34, d * 0.5)), 1.35, 1.24, 10)
	out.openings.append([x.to_parent(Vector3(0, 1.3, d * 0.5)), x.base.basis * Vector3(0, 0, 1), 1.3, 1.2, "gym south doors"])
	out.openings.append([x.to_parent(Vector3(0, 1.3, -d * 0.5)), x.base.basis * Vector3(0, 0, -1), 1.3, 1.2, "gym north doors"])
	out.openings.append([x.to_parent(Vector3(-w * 0.5, 1.2, 3.8)), x.base.basis * Vector3(-1, 0, 0), 0.7, 1.1, "gym side door"])
	out.probe.append(AABB(x.to_parent(Vector3(-w * 0.5, 0, -d * 0.5)), Vector3.ZERO).expand(x.to_parent(Vector3(w * 0.5, ridge, d * 0.5))))
	out.lights.append([x.to_parent(Vector3(0, eave - 1.2, 0)), Color(1.0, 0.95, 0.85), 16.0, 0.9])
	return out


# =====================================================================================
# Playground
# =====================================================================================

## Fits in about 16 x 28 m centred on the frame.
static func playground(x, paint) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	x.collide_default = true
	# Jungle gym: a 3 x 3 x 2 m pipe frame with platforms and a slide.
	var jg = Vector3(0, 0, 6.0)
	for gx in [-1.5, 0.0, 1.5]:
		for gz in [-1.5, 0.0, 1.5]:
			x.cube(jg.x + gx - 0.04, jg.x + gx + 0.04, 0.0, 2.1, jg.z + gz - 0.04, jg.z + gz + 0.04, YELLOW, true)
	for yy in [1.0, 2.05]:
		for gz in [-1.5, 0.0, 1.5]:
			x.cube(jg.x - 1.5, jg.x + 1.5, yy - 0.03, yy + 0.03, jg.z + gz - 0.03, jg.z + gz + 0.03, BLUE, true)
		for gx in [-1.5, 0.0, 1.5]:
			x.cube(jg.x + gx - 0.03, jg.x + gx + 0.03, yy - 0.03, yy + 0.03, jg.z - 1.5, jg.z + 1.5, BLUE, true)
	x.cube(jg.x - 1.5, jg.x, 1.0, 1.06, jg.z - 1.5, jg.z, RED, true)
	# Slide off the high platform.
	x.cube(jg.x, jg.x + 1.5, 2.05, 2.11, jg.z, jg.z + 1.5, RED, true)
	var s0 = Vector3(jg.x + 0.75, 2.1, jg.z + 1.5)
	var s1 = Vector3(jg.x + 0.75, 0.3, jg.z + 4.6)
	x.member(s0, s1, 0.6, 0.04, YELLOW, true)
	for sx in [-0.32, 0.32]:
		x.member(s0 + Vector3(sx, 0.15, 0), s1 + Vector3(sx, 0.15, 0), 0.04, 0.3, YELLOW, false)
	# Monkey bars: 4 m ladder 2.2 m up.
	var mb = Vector3(0, 0, -2.5)
	for sz in [-2.0, 2.0]:
		for sx in [-0.3, 0.3]:
			x.cube(mb.x + sx - 0.04, mb.x + sx + 0.04, 0.0, 2.2, mb.z + sz - 0.04, mb.z + sz + 0.04, GREEN_B, true)
	for sx in [-0.3, 0.3]:
		x.cube(mb.x + sx - 0.03, mb.x + sx + 0.03, 2.17, 2.23, mb.z - 2.0, mb.z + 2.0, GREEN_B, true)
	for k in 9:
		var rz = mb.z - 1.8 + k * 0.45
		x.cube(mb.x - 0.3, mb.x + 0.3, 2.18, 2.22, rz - 0.02, rz + 0.02, STEEL, true)
	_gap(x, out, "monkey_bars", "Under the Monkey Bars", Transform3D(Basis(), Vector3(mb.x, 1.08, mb.z + 2.0)), 0.24, 1.05, 10)
	# Swing set (4 swings), A-frames at each end.
	var sw = Vector3(0, 0, -9.5)
	var top = 2.5
	x.member(Vector3(sw.x, top, sw.z - 3.0), Vector3(sw.x, top, sw.z + 3.0), 0.09, 0.09, RED, true)
	for sz in [-3.0, 3.0]:
		for sx in [-1.0, 1.0]:
			x.member(Vector3(sw.x + sx * 1.2, 0.0, sw.z + sz), Vector3(sw.x, top, sw.z + sz), 0.07, 0.07, RED, true)
	for k in 4:
		var cz = sw.z - 2.2 + k * 1.45
		for c in [-0.22, 0.22]:
			x.member(Vector3(sw.x, top, cz + c), Vector3(sw.x, 0.5, cz + c), 0.015, 0.015, STEEL, false)
		x.cube(sw.x - 0.12, sw.x + 0.12, 0.44, 0.5, cz - 0.24, cz + 0.24, Color("#222222"), false)
	out.crystals.append(["slide", x.to_parent(s1 + Vector3(0, 0.3, 0.3)), 15, 0.32, "At the bottom of the slide."])
	if paint:
		paint.rect(x.base * Transform3D(Basis(), Vector3(0, 0, -1.0)), Vector2(7.5, 13.5), Color("#7a5a3a"), 0.05)
	out.people.append({"pos": x.to_parent(Vector3(1.6, 0.0, -9.5)), "preset": "townsfolk", "seed": 17, "scale": 0.62})
	out.people.append({"pos": x.to_parent(Vector3(-1.2, 0.0, 6.0 - 2.4)), "preset": "townsfolk", "seed": 29, "scale": 0.58})
	return out


# =====================================================================================
# Church
# =====================================================================================

## Nave 10 x 18 m (eaves 5 m) behind a 4.4 m square tower at the front (+z):
## tower walls to 12.6 m, open belfry 12.6 - 16.2 m, spire to 23 m.
static func church(x, found: float) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	var nw = 10.0
	var nd = 18.0
	var eave = 5.0
	var ridge = 9.6
	var tz0 = nd * 0.5          # tower back face
	var ts = 4.4
	var tz1 = tz0 + ts
	var tc = (tz0 + tz1) * 0.5
	var belfry0 = 12.6
	var belfry1 = 16.2
	x.collide_default = true
	x.cube(-nw * 0.5 - 0.15, nw * 0.5 + 0.15, -found, 0.1, -nd * 0.5 - 0.15, tz1 + 0.15, CONCRETE, true)
	x.cube(-nw * 0.5 + 0.2, nw * 0.5 - 0.2, 0.1, 0.14, -nd * 0.5 + 0.2, nd * 0.5 - 0.2, WOOD, true)
	# Nave walls with tall windows (stained glass, lit at night).
	var wins = []
	for k in 4:
		var wz = -nd * 0.5 + 2.6 + k * 4.2
		wins.append([wz - 0.6, wz + 0.6, 1.4, 4.0])
	x.wall_z(-nw * 0.5 + 0.1, -nd * 0.5 + 0.2, nd * 0.5 - 0.2, 0.1, eave, 0.2, wins, CHURCH_W)
	x.wall_z(nw * 0.5 - 0.1, -nd * 0.5 + 0.2, nd * 0.5 - 0.2, 0.1, eave, 0.2, wins, CHURCH_W)
	for k in 4:
		var wz = -nd * 0.5 + 2.6 + k * 4.2
		for sx in [-1.0, 1.0]:
			for j in 4:
				var col = STAINED[(k + j) % 4]
				x.cube(sx * (nw * 0.5 - 0.1) - 0.03, sx * (nw * 0.5 - 0.1) + 0.03, 1.4 + j * 0.65, 1.4 + (j + 1) * 0.65, wz - 0.6, wz + 0.6, col, true, NIGHT)
			x.cube(sx * (nw * 0.5) - 0.05, sx * (nw * 0.5) + 0.05, 4.0, 4.4, wz - 0.75, wz + 0.75, TRIM, false)
	# Back wall (apse window) and front wall (door into the tower base).
	x.wall_x(-nd * 0.5 + 0.1, -nw * 0.5, nw * 0.5, 0.1, eave, 0.2, [], CHURCH_W)
	x.gable_end_z(-nd * 0.5 + 0.1, 0.0, nw * 0.5, eave, ridge, 0.2, CHURCH_W, true)
	x.wall_x(nd * 0.5 - 0.1, -nw * 0.5, nw * 0.5, 0.1, eave, 0.2, [[-0.9, 0.9, 0.1, 2.7]], CHURCH_W)
	x.gable_end_z(nd * 0.5 - 0.1, 0.0, nw * 0.5, eave, ridge, 0.2, CHURCH_W, true)
	x.gable_z(-nd * 0.5, nd * 0.5, 0.0, nw * 0.5, eave, ridge, 0.4, 0.45, 0.16, ROOF_D, true)
	x.cube(-0.12, 0.12, ridge + 0.03, ridge + 0.16, -nd * 0.5 - 0.4, nd * 0.5, ROOF_D, false)
	for cx in [-nw * 0.5 - 0.05, nw * 0.5 + 0.05]:
		for cz in [-nd * 0.5 - 0.05, nd * 0.5 + 0.05]:
			x.cube(cx - 0.08, cx + 0.08, 0.1, eave, cz - 0.08, cz + 0.08, TRIM, false)
	# Interior: pews, aisle carpet, altar, pulpit, lamps.
	x.cube(-0.8, 0.8, 0.14, 0.15, -nd * 0.5 + 2.5, nd * 0.5 - 0.3, CARPET, false)
	for k in 7:
		var pz = -nd * 0.5 + 5.0 + k * 1.5
		for sx in [-1.0, 1.0]:
			var x0 = sx * 1.0
			var x1 = sx * (nw * 0.5 - 0.6)
			x.cube(minf(x0, x1), maxf(x0, x1), 0.42, 0.48, pz - 0.25, pz + 0.2, PEW, true)
			x.cube(minf(x0, x1), maxf(x0, x1), 0.48, 0.95, pz + 0.16, pz + 0.22, PEW, true)
			for ex in [x0, x1]:
				x.cube(ex - 0.04, ex + 0.04, 0.14, 0.95, pz - 0.25, pz + 0.22, PEW, false)
	x.cube(-3.0, 3.0, 0.14, 0.45, -nd * 0.5 + 0.2, -nd * 0.5 + 2.6, WOOD, true)
	x.cube(-1.0, 1.0, 0.45, 1.4, -nd * 0.5 + 0.9, -nd * 0.5 + 1.6, TRIM, true)
	x.cube(2.2, 2.9, 0.45, 1.6, -nd * 0.5 + 2.0, -nd * 0.5 + 2.6, WOOD_D, true)
	x.cube(-0.06, 0.06, 2.0, 3.6, -nd * 0.5 + 0.35, -nd * 0.5 + 0.45, BRASS, false)
	x.cube(-0.5, 0.5, 3.0, 3.12, -nd * 0.5 + 0.35, -nd * 0.5 + 0.45, BRASS, false)
	for k in 3:
		var lz = -nd * 0.5 + 4.0 + k * 5.0
		x.glow(-0.25, 0.25, 4.0, 4.3, lz - 0.25, lz + 0.25, LAMP, "lamp")
		x.cube(-0.015, 0.015, 4.3, 7.6, lz - 0.015, lz + 0.015, STEEL_D, false)
	# --- Tower: hollow from the ground to the belfry ----------------------------------
	var tw = ts * 0.5
	x.wall_x(tz1 - 0.1, -tw, tw, 0.1, belfry0, 0.2, [[-0.9, 0.9, 0.1, 2.7], [-0.45, 0.45, 7.0, 8.6]], CHURCH_W)
	x.wall_x(tz0 + 0.1, -tw, tw, eave + 0.2, belfry0, 0.2, [], CHURCH_W)     # above the nave roof
	x.wall_z(-tw + 0.1, tz0 + 0.2, tz1 - 0.2, 0.1, belfry0, 0.2, [[tc - 0.35, tc + 0.35, 7.2, 8.4]], CHURCH_W)
	x.wall_z(tw - 0.1, tz0 + 0.2, tz1 - 0.2, 0.1, belfry0, 0.2, [[tc - 0.35, tc + 0.35, 7.2, 8.4]], CHURCH_W)
	# The tower's base also opens into the nave (the nave front door above).
	for cx in [-tw - 0.05, tw + 0.05]:
		for cz in [tz0 - 0.05, tz1 + 0.05]:
			x.cube(cx - 0.08, cx + 0.08, 0.1, belfry0, cz - 0.08, cz + 0.08, TRIM, false)
	x.cube(-tw - 0.12, tw + 0.12, belfry0 - 0.2, belfry0, tz0 - 0.12, tz1 + 0.12, TRIM, true)
	# Belfry: corner posts, open arches with louvres only in the top band.
	for cx in [-tw + 0.2, tw - 0.2]:
		for cz in [tz0 + 0.2, tz1 - 0.2]:
			x.cube(cx - 0.2, cx + 0.2, belfry0, belfry1, cz - 0.2, cz + 0.2, CHURCH_W, true)
	for sz in [tz0 + 0.05, tz1 - 0.05]:
		x.cube(-tw, tw, belfry0, belfry0 + 0.9, sz - 0.05, sz + 0.05, CHURCH_W, true)
		x.cube(-tw, tw, belfry1 - 0.45, belfry1, sz - 0.05, sz + 0.05, CHURCH_W, true)
	for sx in [-tw + 0.05, tw - 0.05]:
		x.cube(sx - 0.05, sx + 0.05, belfry0, belfry0 + 0.9, tz0, tz1, CHURCH_W, true)
		x.cube(sx - 0.05, sx + 0.05, belfry1 - 0.45, belfry1, tz0, tz1, CHURCH_W, true)
	x.cube(-tw - 0.15, tw + 0.15, belfry1, belfry1 + 0.25, tz0 - 0.15, tz1 + 0.15, TRIM, true)
	# The bell on a yoke beam.
	x.cube(-tw + 0.3, tw - 0.3, belfry1 - 0.75, belfry1 - 0.6, tc - 0.08, tc + 0.08, WOOD_D, true)
	Kit.cone(x, Vector3(0, 0, tc), 0.62, 0.3, belfry1 - 2.0, belfry1 - 0.75, 10, 2, 0.06, BRASS, true)
	x.cube(-0.06, 0.06, belfry1 - 2.15, belfry1 - 1.7, tc - 0.06, tc + 0.06, BRASS, false)
	# Spire: a four-sided pyramid with a cross.
	Kit.cone(x, Vector3(0, 0, tc), tw + 0.12, 0.08, belfry1 + 0.25, 22.6, 4, 3, 0.12, ROOF_D, true, [], PI * 0.25)
	x.cube(-0.05, 0.05, 22.5, 24.0, tc - 0.05, tc + 0.05, BRASS, false)
	x.cube(-0.4, 0.4, 23.3, 23.4, tc - 0.05, tc + 0.05, BRASS, false)
	# Front steps and doors swung open.
	x.cube(-1.6, 1.6, -found, 0.1, tz1, tz1 + 1.2, CONCRETE, true)
	x.cube(-1.4, 1.4, -found, -0.08, tz1 + 1.2, tz1 + 1.6, CONCRETE, true)
	for sx in [-1.0, 1.0]:
		x.box(Vector3(0.9, 2.55, 0.06), Vector3(sx * 0.95, 1.38, tz1 - 0.6), Color("#7a2a22"), Vector3(0, 90, 0), true)
	var nl = x.label("SUTHERLIN COMMUNITY CHURCH", Vector3(0, 3.2, tz1 + 0.02), 0.0, 0.0055, Color(0.2, 0.18, 0.15))
	nl.outline_size = 0
	nl.visibility_range_end = 50.0
	_gap(x, out, "bell_tower", "Bell Tower", Transform3D(Basis(), Vector3(0, (belfry0 + 0.9 + belfry1 - 0.45) * 0.5, tz1 - 0.05)), tw - 0.42, (belfry1 - 0.45 - belfry0 - 0.9) * 0.5 - 0.02, 30)
	out.crystals.append(["bell", x.to_parent(Vector3(0, belfry1 - 0.3, tc + 0.45)), 30, 0.35, "Up in the belfry with the bell!"])
	out.openings.append([x.to_parent(Vector3(0, 1.3, tz1)), x.base.basis * Vector3(0, 0, 1), 0.85, 1.25, "church doors"])
	out.openings.append([x.to_parent(Vector3(0, 1.3, nd * 0.5)), x.base.basis * Vector3(0, 0, 1), 0.85, 1.25, "nave door"])
	out.openings.append([x.to_parent(Vector3(0, (belfry0 + belfry1) * 0.5, tc)), x.base.basis * Vector3(0, 1, 0), tw - 0.35, tw - 0.35, "tower shaft"])
	out.probe.append(AABB(x.to_parent(Vector3(-nw * 0.5, 0, -nd * 0.5)), Vector3.ZERO).expand(x.to_parent(Vector3(nw * 0.5, ridge, nd * 0.5))))
	out.probe.append(AABB(x.to_parent(Vector3(-tw, 0, tz0)), Vector3.ZERO).expand(x.to_parent(Vector3(tw, belfry0, tz1))))
	out.people.append({"pos": x.to_parent(Vector3(2.2, 0.1, tz1 + 2.0)), "preset": "townsfolk", "seed": 41})
	return out


# =====================================================================================
# Ballpark
# =====================================================================================

## Frame at home plate, +z toward centre field, foul lines at +-45 degrees.
static func ballpark(x, paint, fence_r: float, ground: Callable) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	x.collide_default = true
	var base = 18.29        # 60 ft base paths
	var mound = 14.02       # 46 ft
	var d45 = Vector3(sin(PI * 0.25), 0, cos(PI * 0.25))
	var first = Vector3(-d45.x, 0, d45.z) * base       # right side looking out = -x
	var third = Vector3(d45.x, 0, d45.z) * base
	var second = Vector3(0, 0, base * 1.414)
	# Painted ground: dirt skin (arc around the mound), grass diamond, lines.
	if paint:
		paint.sector(x.base, Vector3(0, 0, mound), 0.0, PI * 0.5 + 0.3, 15.5, Color("#9a6b42"), 0.05, 24)
		paint.diamond(x.base, base - 1.6, Color("#4f7a2e"), 0.07)
		paint.disc(x.base, Vector3.ZERO, 3.2, Color("#9a6b42"), 0.06)
		paint.disc(x.base, Vector3(0, 0, mound), 2.7, Color("#a5734a"), 0.075)
		for f in [first, third]:
			paint.line(x.base, Vector3.ZERO, f.normalized() * fence_r, 0.08, LINE_W, 0.09)
			paint.disc(x.base, f, 1.6, Color("#9a6b42"), 0.06)
		paint.disc(x.base, second, 1.6, Color("#9a6b42"), 0.06)
		for sx in [-1.0, 1.0]:
			paint.box_outline(x.base, Vector3(sx * 0.75, 0, -0.1), Vector2(0.55, 0.9), 0.06, LINE_W, 0.095)
	# Bases, home plate, pitcher's rubber and a low mound.
	for p in [first, second, third]:
		x.box(Vector3(0.38, 0.08, 0.38), p + Vector3(0, ground.call(p) + 0.04, 0), LINE_W, Vector3(0, 45, 0), true)
	x.box(Vector3(0.43, 0.03, 0.43), Vector3(0, ground.call(Vector3.ZERO) + 0.015, 0), LINE_W, Vector3(0, 45, 0), false)
	var mp = Vector3(0, ground.call(Vector3(0, 0, mound)), mound)
	x.cube(mp.x - 1.4, mp.x + 1.4, mp.y - 0.3, mp.y + 0.12, mp.z - 1.4, mp.z + 1.4, Color("#a5734a"), true)
	x.cube(mp.x - 0.3, mp.x + 0.3, mp.y + 0.12, mp.y + 0.15, mp.z - 0.08, mp.z + 0.08, LINE_W, false)
	# Backstop: tall chain-link arc behind home (posts, rails, wire mesh bands).
	var r_bs = 7.0
	var n = 9
	var prev = null
	for k in n:
		var a = PI + (k - (n - 1) * 0.5) * (PI * 0.8 / (n - 1))
		var p = Vector3(sin(a) * r_bs, 0, cos(a) * r_bs)
		var g = ground.call(p)
		x.cube(p.x - 0.05, p.x + 0.05, g - 0.3, g + 5.0, p.z - 0.05, p.z + 0.05, FENCE, true)
		if prev != null:
			for yy in [0.1, 1.2, 2.4, 3.6, 4.95]:
				x.member(prev + Vector3(0, yy, 0), Vector3(p.x, g + yy, p.z), 0.04, 0.04, FENCE, true)
			for yy in [0.6, 1.8, 3.0, 4.3]:
				x.member(prev + Vector3(0, yy, 0), Vector3(p.x, g + yy, p.z), 0.012, 0.012, FENCE, false)
		prev = Vector3(p.x, g, p.z)
	# Dugouts along each foul line (open front and ends, roofed), with benches.
	var dug = {}
	for side in [-1.0, 1.0]:
		var fl = Vector3(side * d45.x, 0, d45.z)
		# Local +z runs along the foul line, local +x * side points away from the field.
		var c = fl * 11.0 + Vector3(fl.z, 0, -fl.x) * side * 4.2
		var yaw = atan2(fl.x, fl.z)
		var dx = x.at(Transform3D(Basis(Vector3.UP, yaw), c + Vector3(0, ground.call(c), 0)))
		dx.collide_default = true
		dx.cube(-1.1, 1.1, -0.4, 0.05, -3.5, 3.5, CONCRETE, true)
		dx.cube(1.1 * side - 0.1, 1.1 * side + 0.1, 0.05, 2.3, -3.5, 3.5, BLOCK, true)     # back wall (away from the field)
		dx.cube(-1.1 * side - 0.1, -1.1 * side + 0.1, 0.05, 0.9, -3.5, 3.5, BLOCK, true)   # low front wall
		dx.cube(-1.3, 1.3, 2.3, 2.42, -3.7, 3.7, GREEN_B, true)
		for pz in [-3.4, 0.0, 3.4]:
			dx.cube(-1.1 * side - 0.06, -1.1 * side + 0.06, 0.9, 2.3, pz - 0.06, pz + 0.06, STEEL, true)
		dx.cube(0.75 * side - 0.25, 0.75 * side + 0.25, 0.42, 0.48, -3.2, 3.2, WOOD, true)
		dug[side] = dx
	out.crystals.append(["dugout", dug[-1.0].to_parent(Vector3(-0.75, 0.62, 2.6)), 20, 0.32, "Left on the dugout bench."])
	_gap(dug[1.0], out, "dugout", "Dugout Dash", Transform3D(Basis(), Vector3(0, 1.2, 3.55)), 0.9, 1.05, 15)
	# Bleachers behind each dugout end.
	for side in [-1.0, 1.0]:
		var fl = Vector3(side * d45.x, 0, d45.z)
		var c = fl * 3.0 + Vector3(fl.z, 0, -fl.x) * side * 6.0
		var yaw = atan2(fl.x, fl.z)
		var bx = x.at(Transform3D(Basis(Vector3.UP, yaw), c + Vector3(0, ground.call(c), 0)))
		for k in 4:
			var off = side * (0.6 + k * 0.6)
			bx.cube(off - 0.3, off + 0.3, 0.35 + k * 0.38, 0.42 + k * 0.38, -2.6, 2.6, BLEACH, true)
			for pz in [-2.4, 0.0, 2.4]:
				bx.cube(off - 0.03, off + 0.03, 0.0, 0.35 + k * 0.38, pz - 0.03, pz + 0.03, STEEL, false)
	# Outfield fence: posts, a top rail, green windscreen panels, foul poles.
	var segs = 26
	var prev_p = null
	for k in segs + 1:
		var a = -PI * 0.25 + PI * 0.5 * k / segs
		var p = Vector3(sin(a) * fence_r, 0, cos(a) * fence_r)
		var g = ground.call(p)
		x.cube(p.x - 0.05, p.x + 0.05, g - 0.3, g + 1.25, p.z - 0.05, p.z + 0.05, FENCE, true)
		if prev_p != null:
			x.member(prev_p + Vector3(0, 1.22, 0), Vector3(p.x, g + 1.22, p.z), 0.05, 0.05, FENCE, true)
			var m = (prev_p + Vector3(p.x, g, p.z)) * 0.5
			var l = prev_p.distance_to(Vector3(p.x, g, p.z))
			var dir = (Vector3(p.x, g, p.z) - prev_p)
			var yaw2 = atan2(dir.x, dir.z)
			x.box(Vector3(0.03, 1.1, l), m + Vector3(0, 0.62, 0), WIND, Vector3(0, rad_to_deg(yaw2), 0), true)
		prev_p = Vector3(p.x, g, p.z)
	for side in [-1.0, 1.0]:
		var p = Vector3(side * d45.x, 0, d45.z) * fence_r
		var g = ground.call(p)
		x.cube(p.x - 0.07, p.x + 0.07, g, g + 7.0, p.z - 0.07, p.z + 0.07, YELLOW, true)
	# Scoreboard beyond centre field.
	var sbp = Vector3(0, 0, fence_r + 4.0)
	var sg = ground.call(sbp)
	for sx in [-2.2, 2.2]:
		x.cube(sbp.x + sx - 0.1, sbp.x + sx + 0.1, sg - 0.3, sg + 3.0, sbp.z - 0.1, sbp.z + 0.1, STEEL, true)
	x.cube(sbp.x - 3.0, sbp.x + 3.0, sg + 3.0, sg + 5.2, sbp.z - 0.15, sbp.z + 0.15, GREEN_B, true)
	var sl = x.label("SUTHERLIN\nLITTLE LEAGUE", sbp + Vector3(0, sg + 4.4, -0.17), 180.0, 0.009, Color(1, 1, 0.9))
	sl.visibility_range_end = 140.0
	x.glow(sbp.x - 2.6, sbp.x - 0.4, sg + 3.25, sg + 3.8, sbp.z - 0.17, sbp.z - 0.16, Color("#ffcc33"), "lamp")
	x.glow(sbp.x + 0.4, sbp.x + 2.6, sg + 3.25, sg + 3.8, sbp.z - 0.17, sbp.z - 0.16, Color("#ffcc33"), "lamp")
	# Light towers (lamp banks glow at night): two by the infield in foul
	# ground, two beyond the outfield fence.
	var towers = []
	for side in [-1.0, 1.0]:
		var fl = Vector3(side * d45.x, 0, d45.z)
		towers.append(fl * 17.0 + Vector3(fl.z, 0, -fl.x) * side * 8.5)
		var a = side * (PI * 0.25 - 0.22)
		towers.append(Vector3(sin(a), 0, cos(a)) * (fence_r + 3.5))
	for i in towers.size():
		var p: Vector3 = towers[i]
		var g = ground.call(p)
		x.cube(p.x - 0.18, p.x + 0.18, g - 0.5, g + 18.0, p.z - 0.18, p.z + 0.18, STEEL, true)
		var face = (Vector3(0, 0, 26.0) - Vector3(p.x, 0, p.z)).normalized()
		var lx = x.at(Transform3D(Basis(Vector3.UP, atan2(face.x, face.z)), Vector3(p.x, g + 18.0, p.z)))
		lx.collide_default = false
		lx.cube(-1.6, 1.6, -0.1, 0.0, -0.1, 0.1, STEEL, false)
		lx.cube(-1.6, 1.6, 1.2, 1.3, -0.1, 0.1, STEEL, false)
		for k in 4:
			for j in 2:
				var fx = -1.2 + k * 0.8
				var fy = 0.25 + j * 0.6
				lx.cube(fx - 0.3, fx + 0.3, fy - 0.25, fy + 0.25, 0.0, 0.25, STEEL_D, false)
				lx.glow(fx - 0.24, fx + 0.24, fy - 0.2, fy + 0.2, 0.25, 0.28, LAMP, "lamp")
		if i == 3:
			out.crystals.append(["light_tower", x.to_parent(Vector3(p.x, g + 19.8, p.z)), 30, 0.4, "Top of the ballpark lights!"])
	out.people.append({"pos": x.to_parent(Vector3(-1.5, ground.call(Vector3(-1.5, 0, 4.5)), 4.5)), "preset": "coach", "seed": 2, "name": "coach"})
	out.people.append({"pos": x.to_parent(mp + Vector3(0, 0.12, 0)), "preset": "townsfolk", "seed": 9, "scale": 0.7})
	return out


# =====================================================================================
# Picnic shelter
# =====================================================================================

static func shelter(x) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	x.collide_default = true
	x.cube(-4.6, 4.6, -0.4, 0.08, -3.6, 3.6, CONCRETE, true)
	for px in [-4.2, 0.0, 4.2]:
		for pz in [-3.2, 3.2]:
			x.cube(px - 0.12, px + 0.12, 0.08, 2.6, pz - 0.12, pz + 0.12, WOOD_D, true)
	for pz in [-3.2, 3.2]:
		x.cube(-4.5, 4.5, 2.45, 2.7, pz - 0.1, pz + 0.1, WOOD_D, true)
	for px in [-4.2, 0.0, 4.2]:
		x.member(Vector3(px, 2.7, -3.3), Vector3(px, 3.9, 0.0), 0.12, 0.18, WOOD_D, true)
		x.member(Vector3(px, 2.7, 3.3), Vector3(px, 3.9, 0.0), 0.12, 0.18, WOOD_D, true)
	x.gable_x(-4.4, 4.4, 0.0, 3.4, 2.7, 3.9, 0.35, 0.5, 0.12, METAL_R, true)
	for k in 3:
		var tx = -3.0 + k * 3.0
		x.cube(tx - 0.95, tx + 0.95, 0.74, 0.8, -0.4, 0.4, WOOD, true)
		for sz in [-0.75, 0.75]:
			x.cube(tx - 0.95, tx + 0.95, 0.42, 0.47, sz - 0.15, sz + 0.15, WOOD, true)
		for lx in [-0.8, 0.8]:
			x.cube(tx + lx - 0.04, tx + lx + 0.04, 0.08, 0.74, -0.6, 0.6, WOOD_D, false)
	x.cube(5.6, 6.0, 0.0, 0.9, -0.2, 0.2, STEEL_D, true)
	x.cube(5.4, 6.2, 0.9, 1.05, -0.4, 0.4, Color("#222222"), true)
	out.crystals.append(["shelter_rafter", x.to_parent(Vector3(0.0, 3.55, 0.0)), 20, 0.32, "Up in the picnic shelter rafters."])
	out.people.append({"pos": x.to_parent(Vector3(-3.0, 0.08, 1.4)), "preset": "townsfolk", "seed": 37})
	return out


# =====================================================================================
# Fire station
# =====================================================================================

## 12 x 10 m, one open bay facing +z, hose tower at the back corner.
static func fire_station(x, found: float) -> Dictionary:
	kinds(x.b)
	var out = _spec()
	var w = 12.0
	var d = 10.0
	var eave = 5.0
	x.collide_default = true
	x.cube(-w * 0.5 - 0.1, w * 0.5 + 0.1, -found, 0.08, -d * 0.5 - 0.1, d * 0.5 + 0.1, CONCRETE, true)
	var bay = [-3.2, 3.2, 0.08, 4.0]
	x.wall_x(d * 0.5 - 0.12, -w * 0.5, w * 0.5, 0.0, eave, 0.25, [bay, [4.2, 5.4, 1.2, 2.6]], BRICK)
	x.wall_x(-d * 0.5 + 0.12, -w * 0.5, w * 0.5, 0.0, eave, 0.25, [[-0.6, 0.6, 0.08, 2.2]], BRICK)
	x.wall_z(-w * 0.5 + 0.12, -d * 0.5 + 0.25, d * 0.5 - 0.25, 0.0, eave, 0.25, [], BRICK)
	x.wall_z(w * 0.5 - 0.12, -d * 0.5 + 0.25, d * 0.5 - 0.25, 0.0, eave, 0.25, [[-1.0, 1.0, 1.4, 2.6]], BRICK)
	var hx = -w * 0.5 + 1.6
	var hz = -d * 0.5 + 1.6
	x.slab(eave, eave + 0.3, -w * 0.5 - 0.2, w * 0.5 + 0.2, -d * 0.5 - 0.2, d * 0.5 + 0.2, [[hx - 1.3, hx + 1.3, hz - 1.3, hz + 1.3]], CONCRETE, true)
	x.cube(-w * 0.5 - 0.2, w * 0.5 + 0.2, eave + 0.3, eave + 0.9, d * 0.5, d * 0.5 + 0.2, BRICK_D, false)
	x.cube(4.2, 5.4, 1.2, 2.6, d * 0.5 - 0.05, d * 0.5, GLASS, true)
	# Bay door rolled up, lit bay, the engine.
	x.cube(-3.2, 3.2, 4.0, 4.6, d * 0.5 - 0.6, d * 0.5 - 0.1, TRIM, false)
	x.glow(-0.4, 0.4, eave - 0.1, eave - 0.05, -1.0, 1.0, LAMP, "lamp")
	var t = Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(-0.2, 0.08, -0.6))
	var e = x.at(t)
	e.collide_default = true
	e.cube(-3.6, 1.4, 0.45, 2.6, -1.2, 1.2, RED, true)
	e.cube(1.4, 3.4, 0.45, 2.9, -1.2, 1.2, RED, true)
	e.cube(2.6, 3.42, 1.7, 2.6, -1.15, 1.15, GLASS, false)
	e.cube(-3.6, 1.4, 2.6, 2.75, -1.25, 1.25, STEEL, false)
	e.cube(-3.4, 1.2, 2.75, 2.85, -0.15, 0.15, YELLOW, false)
	e.glow(2.9, 3.2, 2.9, 3.05, -0.9, 0.9, Color("#ff2a1a"), "glow")
	for wx in [-2.6, -1.4, 2.4]:
		for wz in [-1.1, 1.1]:
			e.cube(wx - 0.45, wx + 0.45, 0.0, 0.9, wz - 0.18, wz + 0.18, Color("#1c1c1c"), false)
	var fl = x.label("SUTHERLIN FIRE DEPT.", Vector3(0, 4.55, d * 0.5 + 0.03), 0.0, 0.008, Color(0.95, 0.93, 0.85))
	fl.visibility_range_end = 90.0
	# Hose tower at the back -x corner: hollow, open at the top and the bay side.
	var top = 9.5
	x.wall_x(hz + 1.4, hx - 1.4, hx + 1.4, eave + 0.3, top, 0.2, [[hx - 0.5, hx + 0.5, 7.4, 8.6]], BRICK)
	x.wall_x(hz - 1.4, hx - 1.4, hx + 1.4, 0.0, top, 0.2, [], BRICK)
	x.wall_z(hx - 1.4, hz - 1.4, hz + 1.4, 0.0, top, 0.2, [], BRICK)
	x.wall_z(hx + 1.4, hz - 1.4, hz + 1.4, eave + 0.3, top, 0.2, [], BRICK)
	x.cube(hx - 1.6, hx + 1.6, top, top + 0.2, hz - 1.6, hz - 1.0, CONCRETE, true)
	x.cube(hx - 1.6, hx + 1.6, top, top + 0.2, hz + 1.0, hz + 1.6, CONCRETE, true)
	x.cube(hx - 1.6, hx - 1.0, top, top + 0.2, hz - 1.0, hz + 1.0, CONCRETE, true)
	x.cube(hx + 1.0, hx + 1.6, top, top + 0.2, hz - 1.0, hz + 1.0, CONCRETE, true)
	# The ceiling has a hole into the tower (a pole runs down it).
	x.cube(hx - 0.04, hx + 0.04, 0.08, top - 0.3, hz - 0.04, hz + 0.04, STEEL, false)
	_gap(x, out, "fire_bay", "Fire Station Bay", Transform3D(Basis(), Vector3(0, 2.05, d * 0.5)), 3.15, 1.95, 10)
	out.crystals.append(["hose_tower", x.to_parent(Vector3(hx + 0.6, 6.2, hz + 0.6)), 25, 0.33, "Hanging in the hose tower."])
	out.openings.append([x.to_parent(Vector3(0, 2.0, d * 0.5)), x.base.basis * Vector3(0, 0, 1), 3.0, 1.9, "fire bay"])
	out.openings.append([x.to_parent(Vector3(hx, top - 0.5, hz)), x.base.basis * Vector3(0, 1, 0), 0.9, 0.9, "hose tower top"])
	out.probe.append(AABB(x.to_parent(Vector3(-w * 0.5, 0, -d * 0.5)), Vector3.ZERO).expand(x.to_parent(Vector3(w * 0.5, eave, d * 0.5))))
	out.people.append({"pos": x.to_parent(Vector3(4.5, 0.08, d * 0.5 + 1.4)), "preset": "courier", "seed": 12})
	return out
