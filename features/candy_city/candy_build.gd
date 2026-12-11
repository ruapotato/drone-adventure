extends RefCounted
## Builds the Candy City, one island per step (candy_city.gd runs one step a
## frame so the world never hitches). Everything static goes through
## candy_kit.gd (MultiMesh primitives); everything else is a breakable
## (candy_breakables.gd). Island content is placed in island space: origin
## at the centre of the deck top, +Y up. Basis(UP, a) turns +Z to the
## heading (sin a, 0, cos a).
##
## Houses are hollow (their rooms are furnished one a frame, furnish_step): _cake() builds each tier as a ring of wall slabs and
## _shop() builds four walls, both from pieces round real door and window
## openings (the door and the panes are solid breakables: break one and fly
## in). candy_homes.gd furnishes them, a different theme each. The toys
## (candy_toys.gd) are placed here too. Anything put on a deck goes through
## _free(): nothing lands on a Glonk, a toy or a house (isl.claims).

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const Breakables = preload("res://features/candy_city/candy_breakables.gd")
const Homes = preload("res://features/candy_city/candy_homes.gd")
const Finds = preload("res://features/candy_city/candy_finds.gd")
const Person = preload("res://features/people/person.tscn")

const PINK := Color(1.0, 0.5, 0.72)
const MINT := Color(0.45, 0.9, 0.7)
const LEMON := Color(1.0, 0.87, 0.35)
const SKY := Color(0.42, 0.72, 1.0)
const LILAC := Color(0.72, 0.52, 1.0)
const PEACH := Color(1.0, 0.64, 0.42)
const FROST := Color(1.0, 0.98, 0.95)
const COOKIE := Color(0.82, 0.62, 0.38)
const GINGER := Color(0.6, 0.36, 0.19)
const CHOC := Color(0.36, 0.2, 0.12)
const DCHOC := Color(0.17, 0.09, 0.06)
const WAFER := Color(0.93, 0.76, 0.48)
const LICORICE := Color(0.1, 0.08, 0.1)
const RED := Color(0.93, 0.13, 0.2)
const JAM := Color(0.85, 0.2, 0.4)
const PASTELS := [PINK, MINT, LEMON, SKY, LILAC, PEACH]
const BRIGHTS := [Color(1, 0.25, 0.4), Color(1, 0.55, 0.1), Color(1, 0.85, 0.15), Color(0.3, 0.85, 0.4), Color(0.25, 0.65, 1), Color(0.7, 0.4, 1), Color(1, 0.45, 0.8)]

var city
var rng := RandomNumberGenerator.new()
var prize_n := 0
var homes
var toys
var finds
var phase := ""        # what the running step is doing (candy_city.gd stat_steps)


func _init(p_city) -> void:
	city = p_city
	toys = city.toys
	homes = Homes.new(self, toys)
	finds = Finds.new(self, toys)
	rng.seed = 0xCA9D1


func steps() -> Array:
	var out = []
	for island in [_plaza, _river, _market, _mast, _heights, _lab, _speedway, _graveyard, _small_islands, _sky]:
		out.append_array([island, furnish_step, finds_queue_step, finds_step, finish_step])
	return out


## The one-off finds (candy_finds.gd) go on once an island's own content and
## rooms are done, so they never disturb the city seed (prize ids), and
## before its MultiMeshes are made, so they cost no extra draw calls.
func finds_queue_step() -> void:
	for isl in _pending:
		if not isl.get("finds_queued", false):
			isl["finds_queued"] = true
			_find_jobs.append_array(finds.jobs(isl))


var _find_jobs: Array = []

## One find a frame; true while there are more.
func finds_step() -> bool:
	if _find_jobs.is_empty():
		return false
	phase = finds.building
	_find_jobs.pop_front().call()
	return not _find_jobs.is_empty()


# =====================================================================================
# Helpers
# =====================================================================================

func _begin(id: String) -> Dictionary:
	var d: Array = D.ISLANDS[id]
	var root = Node3D.new()
	root.name = id
	root.position = d[0]
	city.add_child(root)
	var isl = {"id": id, "c": d[0], "r": float(d[1]), "col": d[2], "root": root, "kit": Kit.new(root), "brk": Breakables.make(root, city), "gaps": [],
		"claims": [], "houses": 0}
	for b in D.BRIDGES:
		if id in b:
			var other: Vector3 = D.ISLANDS[b[1] if b[0] == id else b[0]][0]
			isl.gaps.append(atan2(other.x - d[0].x, other.z - d[0].z))
	# Nothing gets planted on a Glonk.
	for f in D.FOLK:
		var fp: Vector3 = f.pos - d[0]
		if Vector2(fp.x, fp.z).length() < float(d[1]) + 1.0 and absf(fp.y) < 3.0:
			_claim(isl, fp, 1.0)
	city.islands[id] = isl
	return isl


## Reserve a circle of deck (island space): _free() is false inside it.
func _claim(isl: Dictionary, p: Vector3, r: float) -> void:
	isl.claims.append([Vector3(p.x, 0, p.z), r])


func _free(isl: Dictionary, p: Vector3, r := 0.3) -> bool:
	for c in isl.claims:
		if Vector2(p.x - c[0].x, p.z - c[0].z).length() < c[1] + r:
			return false
	return true


## Queue the island's finishing work (the MultiMeshes, then the breakables a
## chunk a frame) instead of doing it all in the content step.
var _pending: Array = []

func _end(isl: Dictionary) -> void:
	_pending.append(isl)


## The rooms the island's houses queued, one a frame; true while there are more.
var _rooms: Array = []

func furnish_step() -> bool:
	if _rooms.is_empty():
		return false
	_rooms.pop_front().call()
	return not _rooms.is_empty()


## One slice of finishing work; true while there is more.
func finish_step() -> bool:
	if _pending.is_empty():
		return false
	var isl: Dictionary = _pending[0]
	if not isl.get("committed", false):
		phase = "kit " + isl.id
		if not isl.kit.commit_step():
			isl["committed"] = true
		return true
	phase = "brk " + isl.id
	if isl.brk.build_step(150):
		return true
	_pending.pop_front()
	return not _pending.is_empty()


func _pick(arr: Array):
	return arr[rng.randi() % arr.size()]


func _prize(chance: float) -> int:
	if rng.randf() < chance:
		prize_n += 1
		return prize_n
	return -1


static func _dir(a: float) -> Vector3:
	return Vector3(sin(a), 0, cos(a))


## True if heading `a` runs into a bridge head (within `w` radians).
func _gap(isl: Dictionary, a: float, w := 0.2) -> bool:
	for g in isl.gaps:
		if absf(angle_difference(a, g)) < w:
			return true
	return false


func _label(isl: Dictionary, text: String, p: Vector3, yaw: float, px := 0.012, col := Color.WHITE, see := 60.0, billboard := false) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.font_size = 64
	l.outline_size = 14
	l.pixel_size = px
	l.modulate = col
	l.outline_modulate = Color(0.25, 0.08, 0.15)
	l.position = p
	l.rotation.y = yaw
	l.visibility_range_end = see
	l.double_sided = billboard
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	isl.root.add_child(l)
	return l


## The island itself: a frosted cookie on a stack of wafer slices.
func _base(isl: Dictionary, depth_k := 0.45) -> void:
	var k: Kit = isl.kit
	var r: float = isl.r
	k.disc(Vector3(0, -0.25, 0), r, 0.25, isl.col, false, "frost")
	k.disc(Vector3(0, -1.8, 0), r * 1.015, 1.55, COOKIE, false, "matte")
	k.col_cyl(Vector3(0, -1.8, 0), r, 1.8)
	var n = 5
	var step = r * depth_k / n
	for i in n:
		var rr = r * (1.0 - (i + 1.0) / (n + 1.0))
		var y = -1.8 - (i + 1) * step
		k.disc(Vector3(0, y, 0), rr, step, WAFER if i % 2 == 0 else COOKIE.darkened(0.1), false, "matte")
		k.col_cyl(Vector3(0, y, 0), rr, step)
	# Frosting dripping over the rim.
	var drips = int(r * 1.3)
	for i in drips:
		var a = TAU * i / drips + rng.randf() * 0.1
		var l = rng.randf_range(0.7, 2.2)
		k.sph(_dir(a) * (r + 0.05) + Vector3(0, -0.2 - l * 0.4, 0), Vector3(1.3, l, 0.9), isl.col, true, "candy", Kit.yaw(a))
	# Rock-candy crystals hanging under the slices.
	for i in int(r * 0.5):
		var a = rng.randf() * TAU
		var rr = rng.randf_range(0.3, 0.8) * r
		var y = -1.8 - step * floorf((1.0 - rr / r) * (n + 1.0))
		var cr = rng.randf_range(0.3, 0.7)
		var ch = rng.randf_range(1.2, 3.0)
		k.cone(Vector3(_dir(a).x * rr, y, _dir(a).z * rr), cr, ch, _pick(PASTELS), true, "glass", Basis(Vector3.RIGHT, PI))
		k.col_based("cone", Vector3(_dir(a).x * rr, y, _dir(a).z * rr), cr, ch, Basis(Vector3.RIGHT, PI))


## Candy-cane fence along the rim, with gaps at the bridge heads.
func _rim_fence(isl: Dictionary, cover := 1.0, inset := 0.6) -> void:
	var r: float = isl.r - inset
	var n = int(TAU * r)
	for i in n:
		var a = TAU * (i + 0.5) / n
		if _gap(isl, a, 2.2 / r) or rng.randf() > cover or not _free(isl, _dir(a) * r, 0.5):
			continue
		isl.brk.put("fence", Transform3D(Kit.yaw(a + PI * 0.5), _dir(a) * r), _pick(BRIGHTS), {"prize": _prize(0.012)})


func _lolli(isl: Dictionary, p: Vector3, big := true) -> void:
	var a = rng.randf() * TAU
	if not _free(isl, p, 0.75):
		return
	if big:
		isl.brk.put("lolli", Transform3D(Kit.yaw(a), p), _pick(BRIGHTS), {"s": rng.randf_range(0.9, 1.5), "prize": _prize(0.07), "tag": "lolli"})
	else:
		isl.brk.put("lolli_ball", Transform3D(Kit.yaw(a), p), _pick(BRIGHTS), {"s": rng.randf_range(0.8, 1.3), "prize": _prize(0.05), "tag": "lolli"})


func _lamp(isl: Dictionary, p: Vector3, yaw: float) -> void:
	if not _free(isl, p, 0.45):
		return
	isl.brk.put("canepost", Transform3D(Kit.yaw(yaw), p), _pick([Color(1, 0.9, 0.4), Color(1, 0.6, 0.8), Color(0.6, 1, 0.8)]))


## Trees, lamp posts and gumball piles sprinkled on a ring.
func _garden(isl: Dictionary, ring: float, trees: int, lamps := 0, spread := 2.0) -> void:
	for i in trees:
		var a = TAU * (i + rng.randf() * 0.6) / trees
		if _gap(isl, a, 0.16):
			continue
		_lolli(isl, _dir(a) * (ring + rng.randf_range(-spread, spread)), rng.randf() < 0.6)
	for i in lamps:
		var a = TAU * (i + 0.5) / lamps
		if not _gap(isl, a, 0.12):
			_lamp(isl, _dir(a) * (ring + spread + 0.5), a + PI * 0.5)


func _gumballs(isl: Dictionary, p: Vector3, n: int) -> void:
	for i in n:
		var o = Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)) * sqrt(n) * 0.35
		if not _free(isl, p + o, 0.15):
			continue
		isl.brk.put("gumball", Transform3D(Basis(), p + o), _pick(BRIGHTS), {"s": rng.randf_range(0.8, 1.4), "prize": _prize(0.01)})


## A cookie table on a candy stalk with things on it.
func _table(isl: Dictionary, p: Vector3, what := "mix") -> void:
	var k: Kit = isl.kit
	if not _free(isl, p, 0.9):
		return
	_claim(isl, p, 0.9)
	k.cyl(p, 0.12, 0.9, FROST, true)
	k.cyl(p + Vector3(0, 0.9, 0), 0.8, 0.1, COOKIE, true, "matte")
	k.col_cyl(p + Vector3(0, 0.85, 0), 0.8, 0.15)
	var n = 3 + rng.randi() % 3
	for i in n:
		var a = TAU * i / n + rng.randf()
		var q = p + Vector3(0, 1.0, 0) + _dir(a) * 0.45
		var kind = what
		if what == "mix":
			kind = _pick(["jar", "cupcake", "jar", "cupcake", "gumdrop"])
		isl.brk.put(kind, Transform3D(Kit.yaw(a), q), _pick(BRIGHTS), {"prize": _prize(0.06)})


## A layer-cake house: stacked sponge tiers with jam, frosting, drips,
## sugar-glass windows, a wafer door, dollops on every ledge and a cherry.
## Every tier is a hollow room behind real openings: the ground floor gets a
## theme (candy_homes.gd), the tiers above are attics. `grand`: the Grand
## Gateau, whose ground tier has no door at all (one panel round the back
## is sugar glass) and whose upper floors are themed too. Returns the
## height of its top.
func _cake(isl: Dictionary, p: Vector3, r: float, tiers: int, face: float, tier_h := 2.8, grand := false, cherry_tag := "") -> float:
	var k: Kit = isl.kit
	var brk = isl.brk
	var cols = [_pick(PASTELS), _pick(PASTELS), _pick(PASTELS)]
	var frost = FROST if rng.randf() < 0.6 else _pick(PASTELS).lightened(0.4)
	var key = "%s_cake_%d" % [isl.id, isl.houses]
	isl.houses += 1
	var theme = "" if grand else homes.pick(key)
	var house = {"key": key, "theme": "disco" if grand else theme, "isl": isl.id, "rooms": [], "kind": "cake", "p": isl.c + p, "r": r, "tiers": tiers, "tier_h": tier_h}
	_claim(isl, p, r + 0.9)
	var y = p.y
	for t in tiers:
		var rt = r * (1.0 - 0.24 * t)
		var rn = r * (1.0 - 0.24 * (t + 1)) if t < tiers - 1 else 0.0
		var sponge: Color = cols[t % 3]
		var base = Vector3(p.x, y, p.z)
		var seg = 16 if (grand and t == 0) else clampi(roundi(TAU * rt / 1.25), 8, 24)
		var opens := {}
		if grand and t == 0:
			opens[seg / 2] = "secret"
		else:
			var n = maxi(3, int(rt * 1.15))
			for i in n:
				var si = roundi(float(i) * seg / n) % seg
				# The house with the hidden room keeps its back wall blank.
				if theme == "wafer_wall" and t == 0 and absf(angle_difference(0.0, TAU * si / seg)) > 1.2:
					continue
				opens[si] = "door" if (t == 0 and i == 0) else "window"
		var room = {"key": key if t == 0 else "%s_%d" % [key, t], "openings": []}
		var info = _ring_wall(isl, base, rt, tier_h, sponge, face, seg, opens, 0.6 if (grand and t == 0) else 0.28, JAM if t % 2 == 0 else CHOC, room.openings)
		room["c"] = isl.c + base + Vector3(0, tier_h * 0.5, 0)
		house.rooms.append(room)
		k.disc(base + Vector3(0, tier_h, 0), rt + 0.2, 0.3, frost)
		k.col_cyl(base + Vector3(0, tier_h, 0), rt + 0.2, 0.3)
		for i in int(rt * 2.4):
			var a = TAU * i / int(rt * 2.4) + rng.randf() * 0.15
			var l = rng.randf_range(0.4, 1.3)
			k.sph(base + _dir(a) * (rt + 0.1) + Vector3(0, tier_h + 0.05 - l * 0.45, 0), Vector3(0.5, l, 0.5), frost, true)
		# Dollops round the ledge.
		var ledge = (rt + rn) * 0.5 if rn > 0.0 else rt * 0.62
		var nd = maxi(5, int(ledge * 2.0))
		for i in nd:
			var a = TAU * (i + 0.5) / nd
			brk.put("dollop", Transform3D(Kit.yaw(a), base + _dir(a) * ledge + Vector3(0, tier_h + 0.3, 0)), frost.lerp(_pick(PASTELS), 0.35), {"s": 1.1, "prize": _prize(0.02), "tag": "dollop"})
		# Inside.
		if grand and t == 0:
			_disco(isl, base, rt, tier_h)
		elif grand:
			_rooms.append(homes.furnish.bind(isl, room.key, homes.pick("gateau%d" % t), info))
		elif t == 0:
			_rooms.append(homes.furnish.bind(isl, key, theme, info))
		else:
			_rooms.append(homes.attic.bind(isl, room.key, info))
		y += tier_h + 0.3
	brk.put("cherry", Transform3D(Basis(), Vector3(p.x, y, p.z)), Color.WHITE, {"s": maxf(1.0, r * 0.32), "prize": _prize(0.15), "tag": cherry_tag})
	city.stat_houses.append(house)
	return y


func _slab(k: Kit, c: Vector3, bs: Basis, w: float, th: float, y0: float, y1: float, col: Color, surf := "candy") -> void:
	if y1 - y0 < 0.02:
		return
	k.box(c + Vector3(0, (y0 + y1) * 0.5, 0), Vector3(w, y1 - y0, th), col, false, surf, bs)
	k.col_box(c + Vector3(0, (y0 + y1) * 0.5, 0), Vector3(w, y1 - y0, th), bs)


## A hollow round room: `seg` wall slabs round `base`, outer faces at `rt`.
## opens: {slab index: "door" | "window" | "secret"} leaves a real opening
## in that slab, closed by a solid breakable (door, pane). Returns the room
## for candy_homes.gd: {c, face, R, h, walls}; appends to `openings`
## {p (city space, the middle of the opening), out, brk, i, kind}.
func _ring_wall(isl: Dictionary, base: Vector3, rt: float, h: float, col: Color, face: float, seg: int, opens: Dictionary, th: float, band: Color, openings: Array) -> Dictionary:
	var k: Kit = isl.kit
	var brk = isl.brk
	var w = 2.0 * rt * tan(PI / seg) + 0.05
	var s0 = minf(0.36 * h, 1.05)
	var s1 = s0 + minf(1.15, h - s0 - 0.45)
	var dh = minf(2.0, h - 0.2)
	var walls = []
	for i in seg:
		var a = face + TAU * i / seg
		var bs = Kit.yaw(a)
		var out = _dir(a)
		var c = base + out * (rt - th * 0.5)
		var kind: String = opens.get(i, "")
		var item = -1
		var mid = 0.0
		match kind:
			"door":
				_slab(k, c, bs, w, th, dh, h, col)
				mid = dh * 0.5
				item = brk.put("wafer", Transform3D(bs, c + Vector3(0, mid, 0)), WAFER, {"half": Vector3(w * 0.5 - 0.02, dh * 0.5, 0.05), "solid": true, "bump": 1.4, "prize": _prize(0.05), "tag": "door"})
				for s in [-1.0, 1.0]:
					k.box(c + bs.x * (s * (w * 0.5 - 0.03)) + out * 0.03 + Vector3(0, mid, 0), Vector3(0.09, dh, th + 0.1), DCHOC, true, "matte", bs)
				k.box(c + out * 0.03 + Vector3(0, dh + 0.04, 0), Vector3(w, 0.09, th + 0.1), DCHOC, true, "matte", bs)
			"window":
				_slab(k, c, bs, w, th, 0.0, s0, col)
				_slab(k, c, bs, w, th, s1, h, col)
				mid = (s0 + s1) * 0.5
				item = brk.put("pane", Transform3D(bs, c + Vector3(0, mid, 0)), _pick(PASTELS), {"half": Vector3(w * 0.5 - 0.02, (s1 - s0) * 0.5, 0.05), "solid": true, "bump": 1.4, "prize": _prize(0.04), "tag": "window"})
				k.box(c + out * (th * 0.5 + 0.08) + Vector3(0, s0 - 0.04, 0), Vector3(w, 0.08, 0.26), WAFER, true, "matte", bs)
				k.box(c + out * 0.03 + Vector3(0, s1 + 0.04, 0), Vector3(w, 0.08, th + 0.1), WAFER, true, "matte", bs)
			"secret":
				# Wall below and above, and between them sugar glass that only looks like wall.
				_slab(k, c, bs, w, th, 0.0, 0.8, col)
				_slab(k, c, bs, w, th, h - 1.0, h, col)
				mid = 0.8 + (h - 1.8) * 0.5
				item = brk.put("pane", Transform3D(bs, c + Vector3(0, mid, 0) + out * 0.2), col.lightened(0.15), {"half": Vector3(w * 0.5, (h - 1.8) * 0.5, 0.05), "solid": true, "bump": 1.4, "tag": "secret"})
			_:
				_slab(k, c, bs, w, th, 0.0, h, col)
				var la = TAU * i / seg
				walls.append({"x": sin(la) * (rt - th), "z": cos(la) * (rt - th), "a": la + PI, "w": 2.0 * (rt - th) * tan(PI / seg)})
		if kind in ["", "window"]:
			k.box(c + Vector3(0, s0 * 0.5, 0), Vector3(w + 0.02, 0.24, th + 0.07), band, true, "candy", bs)
		if item >= 0:
			openings.append({"p": isl.c + c + Vector3(0, mid, 0), "out": out, "brk": brk, "i": item, "kind": kind})
	return {"c": base, "face": face, "R": rt - th - 0.05, "h": h, "walls": walls}


## The disco inside the Grand Gateau's ground tier.
func _disco(isl: Dictionary, base: Vector3, rt: float, h: float) -> void:
	var k: Kit = isl.kit
	k.disc(base, rt - 0.65, 0.06, LICORICE, true)
	for i in 10:
		var a = TAU * i / 10
		k.box(base + _dir(a) * (rt * 0.5) + Vector3(0, 0.08, 0), Vector3(1.2, 0.04, 1.2), BRIGHTS[i % BRIGHTS.size()], true, "glow", Kit.yaw(a))
		isl.brk.put("gumdrop", Transform3D(Basis(), base + _dir(a + 0.3) * (rt - 1.4)), BRIGHTS[i % BRIGHTS.size()], {"s": 1.6, "prize": _prize(0.3)})
	k.sph(base + Vector3(0, h - 0.9, 0), 0.5, Color(0.9, 0.95, 1.0), true)
	k.tube(base + Vector3(0, h - 0.4, 0), base + Vector3(0, h, 0), 0.03, LICORICE, true)
	k.cyl(base, 0.9, 0.5, RED, true)
	k.col_cyl(base, 0.9, 0.5)
	isl.brk.put("cherry", Transform3D(Basis(), base + Vector3(0, 0.5, 0)), Color.WHITE, {"s": 1.6, "prize": 9000, "tag": "throne"})
	var light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.8)
	light.omni_range = rt + 1.0
	light.light_energy = 1.5
	light.shadow_enabled = false
	light.distance_fade_enabled = true
	light.distance_fade_begin = 30.0
	light.distance_fade_length = 10.0
	light.position = base + Vector3(0, h - 1.2, 0)
	isl.root.add_child(light)


## A straight wall centred on `o` (at floor level), `length` along bs.x and
## facing bs.z, built from boxes round the holes: [x, width, y0, y1] in
## wall space. Visual and collision are the same pieces.
func _wall(isl: Dictionary, o: Vector3, bs: Basis, length: float, h: float, th: float, col: Color, surf: String, holes: Array) -> void:
	var k: Kit = isl.kit
	var hs = holes.duplicate()
	hs.sort_custom(func(a, b): return a[0] < b[0])
	var x = -length * 0.5
	for hole in hs:
		var x0: float = hole[0] - hole[1] * 0.5
		var x1: float = hole[0] + hole[1] * 0.5
		_wall_piece(k, o, bs, x, x0, 0.0, h, th, col, surf)
		_wall_piece(k, o, bs, x0, x1, 0.0, hole[2], th, col, surf)
		_wall_piece(k, o, bs, x0, x1, hole[3], h, th, col, surf)
		x = x1
	_wall_piece(k, o, bs, x, length * 0.5, 0.0, h, th, col, surf)


func _wall_piece(k: Kit, o: Vector3, bs: Basis, x0: float, x1: float, y0: float, y1: float, th: float, col: Color, surf: String) -> void:
	if x1 - x0 < 0.02 or y1 - y0 < 0.02:
		return
	var c = o + bs.x * ((x0 + x1) * 0.5) + Vector3(0, (y0 + y1) * 0.5, 0)
	k.box(c, Vector3(x1 - x0, y1 - y0, th), col, false, surf, bs)
	k.col_box(c, Vector3(x1 - x0, y1 - y0, th), bs)


## Four walls round a size.x by size.z footprint at p (front = +Z after
## yaw). holes: {"front" | "back": [[x, width, y0, y1]...], "left" |
## "right": [[z, width, y0, y1]...]} in the building's own space.
func _box_walls(isl: Dictionary, p: Vector3, yaw: float, size: Vector3, th: float, col: Color, surf: String, holes: Dictionary) -> void:
	var bs = Kit.yaw(yaw)
	var hw = size.x * 0.5
	var hd = size.z * 0.5
	var flip = func(list: Array) -> Array:
		var out = []
		for hole in list:
			out.append([-hole[0], hole[1], hole[2], hole[3]])
		return out
	_wall(isl, p + bs.z * (hd - th * 0.5), bs, size.x, size.y, th, col, surf, holes.get("front", []))
	_wall(isl, p - bs.z * (hd - th * 0.5), bs * Kit.yaw(PI), size.x, size.y, th, col, surf, flip.call(holes.get("back", [])))
	_wall(isl, p + bs.x * (hw - th * 0.5), bs * Kit.yaw(PI * 0.5), size.z - th * 2.0, size.y, th, col, surf, flip.call(holes.get("right", [])))
	_wall(isl, p - bs.x * (hw - th * 0.5), bs * Kit.yaw(-PI * 0.5), size.z - th * 2.0, size.y, th, col, surf, holes.get("left", []))


## A gingerbread shop: gable to the front (+Z after yaw), iced edges, a
## gumdrop ridge, a wafer door, a sugar-glass window with a striped awning
## and a counter of jars. Hollow: the door, the shop window and both side
## windows are real openings, and candy_homes.gd furnishes the room.
func _shop(isl: Dictionary, p: Vector3, yaw: float, size: Vector3, sign_text := "", counter := true) -> void:
	var k: Kit = isl.kit
	var brk = isl.brk
	var bs = Kit.yaw(yaw)
	var w = size.x
	var h = size.y
	var d = size.z
	var rh = w * 0.45
	var X = bs.x
	var Z = bs.z
	var th = 0.22
	var hw = w * 0.5
	var hd = d * 0.5
	var theme: String = homes.pick(sign_text)
	var house = {"key": sign_text, "theme": theme, "isl": isl.id, "rooms": [], "kind": "shop", "p": isl.c + p, "yaw": yaw, "size": size}
	var room = {"key": sign_text, "openings": [], "c": isl.c + p + Vector3(0, h * 0.5, 0)}
	house.rooms.append(room)
	_claim(isl, p, maxf(hw, hd) + 1.3)
	var dx = -w * 0.26
	var wx = w * 0.2
	var ww = minf(w * 0.42, 2.2)
	var sy = h * 0.55
	var holes = {"front": [[dx, 1.0, 0.0, 1.9], [wx, ww, 1.15, 2.35]], "left": [[0.0, 0.95, sy - 0.5, sy + 0.5]], "right": [[0.0, 0.95, sy - 0.5, sy + 0.5]]}
	var extra = {}
	if theme == "library":
		# The passage to the reading nook: a hole in the back wall and a
		# windowless lean-to behind it (the bookcase in front is candy_homes.gd's).
		var hx = w * 0.22
		extra["hole_x"] = hx
		holes["back"] = [[hx, 0.9, 0.0, 1.7]]
		var nc = p + X * hx - Z * (hd + 1.0)
		_wall(isl, nc - Z * 0.9, bs * Kit.yaw(PI), 2.2, 2.1, 0.2, GINGER.darkened(0.1), "matte", [])
		for s in [-1.0, 1.0]:
			_wall(isl, nc + X * (s * 1.0), bs * Kit.yaw(s * PI * 0.5), 2.0, 2.1, 0.2, GINGER.darkened(0.1), "matte", [])
		k.box(nc + Vector3(0, 2.2, 0), Vector3(2.5, 0.22, 2.3), FROST, false, "candy", bs)
		k.col_box(nc + Vector3(0, 2.2, 0), Vector3(2.5, 0.22, 2.3), bs)
		_claim(isl, nc, 1.9)
	_box_walls(isl, p, yaw, size, th, GINGER, "matte", holes)
	k.prism(p + Vector3(0, h + rh * 0.5, 0), Vector3(w + 0.7, rh, d + 0.7), FROST, false, "candy", bs)
	k.col_prism(p + Vector3(0, h + rh * 0.5, 0), Vector3(w + 0.7, rh, d + 0.7), bs)
	var front = p + Z * hd
	# Icing along the gable and scallops under the eaves.
	for s in [-1.0, 1.0]:
		k.tube(front + Z * 0.38 + X * (s * (hw + 0.35)) + Vector3(0, h, 0), front + Z * 0.38 + Vector3(0, h + rh, 0), 0.09, FROST, true)
		for i in int(d / 0.6) + 1:
			k.sph(p + X * (s * (hw + 0.02)) + Z * (-hd + i * 0.6) + Vector3(0, h - 0.1, 0), 0.16, FROST, true)
	for i in int(w / 0.5):
		k.sph(front + X * (-hw + 0.25 + i * 0.5) + Z * 0.02 + Vector3(0, h - 0.08, 0), 0.14, FROST, true)
	for i in int(d / 0.9) + 1:
		brk.put("gumdrop", Transform3D(bs, p + Z * (-hd + 0.2 + i * 0.9) + Vector3(0, h + rh - 0.05, 0)), _pick(BRIGHTS), {"s": 1.5, "prize": _prize(0.03)})
	# Candy buttons on the front wall.
	for i in 6:
		k.sph(front + X * rng.randf_range(-w * 0.45, w * 0.45) + Z * 0.02 + Vector3(0, rng.randf_range(maxf(h * 0.75, 2.45), h * 0.95), 0), 0.11, _pick(BRIGHTS), true)
	# Door.
	var wall_z = front - Z * (th * 0.5)
	var dp = wall_z + X * dx + Vector3(0, 0.95, 0)
	var di = brk.put("wafer", Transform3D(bs, dp), WAFER, {"half": Vector3(0.49, 0.94, 0.05), "solid": true, "bump": 1.4, "prize": _prize(0.05), "tag": "door"})
	room.openings.append({"p": isl.c + dp, "out": Z, "brk": brk, "i": di, "kind": "door"})
	for s in [-1.0, 1.0]:
		k.box(dp + X * (s * 0.52), Vector3(0.08, 1.9, th + 0.08), DCHOC, true, "matte", bs)
	# Shop window, awning, counter.
	var wp = wall_z + X * wx + Vector3(0, 1.75, 0)
	var wi = brk.put("pane", Transform3D(bs, wp), _pick(PASTELS), {"half": Vector3(ww * 0.5 - 0.01, 0.59, 0.05), "solid": true, "bump": 1.4, "prize": _prize(0.05), "tag": "window"})
	room.openings.append({"p": isl.c + wp, "out": Z, "brk": brk, "i": wi, "kind": "window"})
	k.box(wp + Vector3(0, 0.64, 0), Vector3(ww + 0.1, 0.08, th + 0.08), DCHOC, true, "matte", bs)
	var stripes = 6
	var tilt = bs * Basis(Vector3.RIGHT, 0.35)
	for i in stripes:
		var ax = wx - ww * 0.5 - 0.1 + (i + 0.5) * (ww + 0.2) / stripes
		k.box(front + X * ax + Z * 0.5 + Vector3(0, 2.75, 0), Vector3((ww + 0.2) / stripes, 0.06, 1.0), RED if i % 2 == 0 else FROST, true, "candy", tilt)
	k.col_box(front + X * wx + Z * 0.5 + Vector3(0, 2.75, 0), Vector3(ww + 0.2, 0.08, 1.0), tilt)
	if counter:
		k.box(front + X * wx + Z * 0.35 + Vector3(0, 1.0, 0), Vector3(ww + 0.3, 0.1, 0.7), WAFER, true, "matte", bs)
		k.col_box(front + X * wx + Z * 0.35 + Vector3(0, 0.95, 0), Vector3(ww + 0.3, 0.2, 0.7), bs)
		for i in 3:
			var q = front + X * (wx - ww * 0.35 + i * ww * 0.35) + Z * 0.4 + Vector3(0, 1.05, 0)
			brk.put("jar" if i != 1 or rng.randf() < 0.5 else "cupcake", Transform3D(bs, q), _pick(BRIGHTS), {"prize": _prize(0.08), "tag": "jar"})
	# Side windows.
	for s in [-1.0, 1.0]:
		var sp = p + X * (s * (hw - th * 0.5)) + Vector3(0, sy, 0)
		var sb = bs * Kit.yaw(s * PI * 0.5)
		var si = brk.put("pane", Transform3D(sb, sp), _pick(PASTELS), {"half": Vector3(0.465, 0.49, 0.05), "solid": true, "bump": 1.4, "prize": _prize(0.03), "tag": "window"})
		room.openings.append({"p": isl.c + sp, "out": X * s, "brk": brk, "i": si, "kind": "window"})
		k.box(sp + X * (s * 0.16) + Vector3(0, -0.54, 0), Vector3(1.1, 0.08, 0.22), WAFER, true, "matte", sb)
	if sign_text != "":
		var sw = minf(w * 0.8, 0.5 + sign_text.length() * 0.21)
		k.box(front + Z * 0.42 + Vector3(0, h + rh * 0.32, 0), Vector3(sw, 0.6, 0.08), WAFER, true, "matte", bs)
		k.col_box(front + Z * 0.42 + Vector3(0, h + rh * 0.32, 0), Vector3(sw, 0.6, 0.08), bs)
		_label(isl, sign_text, front + Z * 0.48 + Vector3(0, h + rh * 0.32, 0), yaw, 0.0055, Color(1, 0.95, 0.9), 45.0)
	# Inside.
	var fz = (d - th * 2.0 - 0.95) * 0.5
	var walls = [{"x": -w * 0.25, "z": -(hd - th), "a": 0.0, "w": hw - 0.4}]
	if theme != "library":
		walls.append({"x": w * 0.25, "z": -(hd - th), "a": 0.0, "w": hw - 0.4})
	for s in [-1.0, 1.0]:
		for e in [-1.0, 1.0]:
			if fz > 0.7:
				walls.append({"x": s * (hw - th), "z": e * (0.475 + fz * 0.5), "a": -s * PI * 0.5, "w": fz - 0.1})
	_rooms.append(homes.furnish.bind(isl, sign_text, theme, {"c": p, "face": yaw, "R": minf(hw, hd) - th - 0.05, "h": h, "walls": walls,
		"rect": Vector2(hw - th - 0.05, hd - th - 0.05), "door_x": dx, "extra": extra}))
	city.stat_houses.append(house)


func _person(isl: Dictionary, p: Vector3, seed_v: int, yaw: float, see := 120.0) -> Node3D:
	var per = Node3D.new()
	per.set_script(preload("res://features/candy_city/gumdrop.gd"))
	per.seed = seed_v
	per.see = see
	per.position = p
	per.rotation.y = yaw
	isl.root.add_child(per)
	return per


# =====================================================================================
# Islands
# =====================================================================================

func _plaza() -> void:
	var isl = _begin("plaza")
	var k: Kit = isl.kit
	_base(isl)
	# Toys first, so that nothing else is planted on them.
	toys.dance(isl, self, Vector3(-4.5, 0, -6.5))
	_claim(isl, D.ZIP_PICNIC[0] - isl.c, 0.9)
	_rim_fence(isl)
	# The way back down: a candy-cane arch round the cabin portal (the city
	# itself watches the arch: candy_city.gd _check_portal).
	var pp: Vector3 = D.PORTAL_POS - isl.c
	for s in [-1.0, 1.0]:
		k.cane(Vector3(s * 1.7, 0, pp.z), Vector3(s * 1.7, pp.y + 1.2, pp.z), 0.2, 0.6)
		k.col_cyl(Vector3(s * 1.7, 0, pp.z), 0.2, pp.y + 1.2)
	var prev = Vector3(-1.7, pp.y + 1.2, pp.z)
	for i in range(1, 9):
		var a = PI * i / 8.0
		var q = Vector3(-cos(a) * 1.7, pp.y + 1.2 + sin(a) * 1.5, pp.z)
		k.tube(prev, q, 0.2, RED if i % 2 == 0 else FROST)
		k.col_tube(prev, q, 0.2)
		prev = q
	k.box(Vector3(0, (pp.y + 1.2) * 0.5, pp.z), Vector3(3.0, pp.y + 1.2, 0.04), Color(0.55, 0.2, 0.9, 0.45), false, "glass")
	k.add("dome", Transform3D(Basis().scaled(Vector3(2.9, 2.9, 0.03)), Vector3(0, pp.y + 1.2, pp.z)), Color(0.55, 0.2, 0.9, 0.3), false, "glass")
	_label(isl, "CABIN PORTAL\nthe way back down", pp + Vector3(0, 3.6, 0.3), 0.0, 0.01, Color(1, 0.9, 1), 80.0).add_to_group("plaza_labels")      # hidden while Gumbert perches here
	_label(isl, "CABIN PORTAL\nthe way back down", pp + Vector3(0, 3.6, -0.3), PI, 0.01, Color(1, 0.9, 1), 80.0).add_to_group("plaza_labels")      # hidden while Gumbert perches here
	# The uplink: a lollipop dish on a tall cane.
	k.cane(Vector3(10, 0, -6), Vector3(10, 11, -6), 0.25, 0.8)
	k.col_cyl(Vector3(10, 0, -6), 0.25, 11.0)
	k.sph(Vector3(10, 11.6, -6), Vector3(2.6, 2.6, 0.5), PINK)
	k.col_sph3(Vector3(10, 11.6, -6), Vector3(2.6, 2.6, 0.5))
	k.torus(Vector3(10, 11.6, -5.72), 0.8, FROST, false, "candy", Basis(Vector3.RIGHT, PI * 0.5))
	k.sph(Vector3(10, 11.6, -5.5), 0.2, Color(1, 0.3, 0.3), false, "glow")
	_label(isl, "SPRINKLE SQUARE\nResearch Station Sucrose", Vector3(0, 9.6, -1.2), 0.0, 0.012, Color(1, 1, 0.8), 120.0).add_to_group("plaza_labels")      # hidden while Gumbert perches here
	# Cake houses round the square.
	var slots = 7
	for i in slots:
		var a = TAU * (i + 0.5) / slots + 0.35
		if _gap(isl, a, 0.3):
			a += 0.36
		if _gap(isl, a, 0.26):
			continue
		_cake(isl, _dir(a) * 19.0, rng.randf_range(3.0, 3.9), 2 + rng.randi() % 2, a + PI)
	_garden(isl, 23.5, 14, 8, 1.2)
	# Cookie paving, tables, gumball piles.
	for i in 9:
		var a = TAU * i / 9
		var cp: Vector3 = _dir(a) * 11.5
		if not _free(isl, cp, 0.85):      # nobody stands in a cookie
			continue
		isl.brk.put("cookie", Transform3D(Kit.yaw(a), cp), Color.WHITE, {"s": 1.6, "prize": _prize(0.05)})
	for q in [Vector3(-9, 0, -11), Vector3(11, 0, 9), Vector3(-12, 0, 2)]:
		_table(isl, q)
	_gumballs(isl, Vector3(6, 0, -13), 12)
	_gumballs(isl, Vector3(-6, 0, 13), 9)
	# DO NOT PRESS (candy_eggs.gd watches it).
	_claim(isl, Vector3(-9, 0, 9), 0.9)
	k.cyl(Vector3(-9, 0, 9), 0.5, 0.9, FROST)
	k.col_cyl(Vector3(-9, 0, 9), 0.5, 0.9)
	k.box(Vector3(-9, 0.6, 9.52), Vector3(0.8, 0.3, 0.04), LEMON, true)
	_label(isl, "DO NOT PRESS", Vector3(-9, 0.6, 9.56), 0.0, 0.0022, Color(0.9, 0.1, 0.1), 14.0)
	isl.brk.put("gumdrop", Transform3D(Basis(), Vector3(-9, 0.9, 9)), RED, {"s": 1.9, "tag": "button"})
	# Chewed gum under the table (the island's lowest slice).
	var bottom = -1.8 - isl.r * 0.45
	for i in 7:
		var a = i * 1.9
		k.sph(Vector3(cos(a) * (1.0 + i * 0.4), bottom - 0.1, sin(a) * (1.0 + i * 0.4)), Vector3(0.9, 0.4, 0.7), Color(1.0, 0.5, 0.75) if i % 2 == 0 else Color(0.6, 0.9, 0.8), true)
	_label(isl, "Blip woz ere", Vector3(0, bottom - 0.45, 0), 0.0, 0.006, Color(1, 1, 1), 16.0).rotation.x = PI * 0.5
	_end(isl)


func _river() -> void:
	var isl = _begin("river")
	var k: Kit = isl.kit
	_base(isl)
	toys.seesaw(isl, self, Vector3(0, 0, 9), 0.4)
	toys.trampoline(isl, self, Vector3(-18, 0, 16))
	_rim_fence(isl, 0.75)
	var src = Vector3(-14, 0, -12)                    # the fountain
	_claim(isl, src, 5.2)
	var lip = (Vector3(24.4, 0, -20.7)).normalized() * (isl.r + 0.3)
	# The chocolate fountain: three bowls, a curtain you can fly behind.
	k.cyl(src, 1.1, 5.2, CHOC)
	k.col_cyl(src, 1.1, 5.2)
	k.disc(src, 4.6, 0.5, FROST)
	k.col_cyl(src, 4.6, 0.5)
	k.disc(src + Vector3(0, 3.3, 0), 3.5, 0.3, FROST)
	k.col_cyl(src + Vector3(0, 3.3, 0), 3.5, 0.3)
	k.disc(src + Vector3(0, 5.2, 0), 1.9, 0.3, FROST)
	k.col_cyl(src + Vector3(0, 5.2, 0), 1.9, 0.3)
	k.sph(src + Vector3(0, 5.9, 0), Vector3(1.6, 1.4, 1.6), CHOC)
	k.col_sph3(src + Vector3(0, 5.9, 0), Vector3(1.6, 1.4, 1.6))
	city.flow_cylinder(isl.root, src + Vector3(0, 0.45, 0), 3.4, 2.9)
	city.flow_cylinder(isl.root, src + Vector3(0, 3.6, 0), 1.8, 1.7)
	city.flow_disc(isl.root, src + Vector3(0, 0.52, 0), 4.4)
	isl.brk.put("rock", Transform3D(Basis(), src + Vector3(-2.1, 0.5, 0)), LEMON, {"s": 1.4, "prize": 9001})
	# The river and the falls.
	var pts = [src + Vector3(4.2, 0.06, 0), Vector3(-2, 0.06, -8), Vector3(8, 0.06, -17), lip + Vector3(0, 0.06, 0)]
	city.flow_ribbon(isl.root, pts, 3.2, false)
	var out = Vector3(lip.x, 0, lip.z).normalized()
	var fall = []
	for i in 9:
		var t = i / 8.0
		fall.append(lip + out * (0.4 + 5.5 * sqrt(t)) + Vector3(0, 0.06 - 46.0 * t * t, 0))
	city.flow_ribbon(isl.root, fall, 3.2, true)
	_choc_hazard(isl, pts, fall, 3.2)
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var side = (b - a).cross(Vector3.UP).normalized()
		var n = int(a.distance_to(b) / 1.1)
		for j in n:
			for s in [-1.0, 1.0]:
				k.sph(a.lerp(b, (j + 0.5) / n) + side * (s * 1.85) + Vector3(0, 0.05, 0), Vector3(1.1, 0.5, 1.1), CHOC if (j + int(s)) % 2 == 0 else DCHOC, true)
	# Wafer footbridges over the river.
	for q in [[pts[1].lerp(pts[2], 0.5), (pts[2] - pts[1])]]:
		var bsb = Kit.yaw(atan2(q[1].x, q[1].z))
		for j in 6:
			isl.brk.put("wafer", Transform3D(bsb, q[0] + bsb.x * (j - 2.5) * 0.9 + Vector3(0, 0.55 - absf(j - 2.5) * 0.12, 0)), WAFER, {"half": Vector3(0.44, 0.06, 0.9), "prize": _prize(0.05)})
	# Foot of the falls: mist, and a message in a bottle.
	var foot: Vector3 = fall[8]
	for i in 7:
		k.sph(foot + Vector3(rng.randf_range(-5, 5), rng.randf_range(-2, 1), rng.randf_range(-5, 5)), rng.randf_range(2.0, 3.5), Color(0.75, 0.6, 0.5), false)
	var bot: Vector3 = D.EGGS.bottle.pos - isl.c
	k.cyl(bot, 0.45, 1.3, Color(0.5, 0.9, 0.7, 0.6), false, "glass", Basis(Vector3.FORWARD, 1.1))
	k.col_cyl(bot, 0.45, 1.3, Basis(Vector3.FORWARD, 1.1))
	k.cyl(bot + Vector3(-0.2, 0.3, 0), 0.2, 0.7, WAFER, true, "matte", Basis(Vector3.FORWARD, 1.1))
	k.sph(bot + Vector3(-1.4, 0.75, 0), 0.24, COOKIE, false, "matte")
	# Houses on the dry side, a lollipop wood on the other.
	for q in [[Vector3(6, 0, 16), 3.6, 3], [Vector3(-10, 0, 14), 3.2, 2], [Vector3(20, 0, 4), 3.0, 2], [Vector3(-24, 0, 6), 3.4, 2], [Vector3(-2, 0, 23), 2.9, 2]]:
		_cake(isl, q[0], q[1], q[2], atan2(-q[0].x, -q[0].z))
	for i in 16:
		var a = rng.randf_range(2.6, 4.3)
		var q = _dir(a) * rng.randf_range(12.0, 29.0)
		if q.distance_to(src) > 6.5:
			_lolli(isl, q, rng.randf() < 0.7)
	for i in 6:
		var q = Vector3(rng.randf_range(-6, 14), 0, rng.randf_range(-10, -2))
		var br = rng.randf_range(0.5, 0.9)
		var bh = rng.randf_range(0.5, 0.9)
		if not _free(isl, q, br):
			continue
		_claim(isl, q, br)
		k.cyl(q, br, bh, FROST, true)       # marshmallow boulders
		k.col_cyl(q, br, bh)
	_garden(isl, 28.0, 6, 7, 1.0)
	_table(isl, Vector3(12, 0, 10))
	_gumballs(isl, Vector3(-4, 0, 4), 10)
	_label(isl, "COCOA FALLS\nno swimming (interns)", Vector3(16, 2.2, -14), 0.6, 0.008, Color(1, 0.9, 0.75), 60.0, true)
	_end(isl)


## Chocolate drowns a whoop like the river does: sitting down in the stream,
## or flying through the sheet of the falls. (The fountain's curtains are
## thin enough to fly behind.)
func _choc_hazard(isl: Dictionary, river: Array, fall: Array, width: float) -> void:
	var o: Vector3 = isl.c
	var half = width * 0.5 - 0.15
	var mid: Vector3 = o + (river[0] + fall[fall.size() - 1]) * 0.5
	toys.phys(mid, 70.0, func(_p0: Vector3, p1: Vector3, _delta: float):
		var p = p1 - o
		for i in river.size() - 1:
			var q = Geometry3D.get_closest_point_to_segment(p, river[i], river[i + 1])
			if p.y < q.y + 0.14 and p.y > q.y - 0.5 and Vector2(p.x - q.x, p.z - q.z).length() < half:
				city.drone.drown("Glorp. Your whoop drowned in the chocolate.")
				return
		var side = Vector3(fall[fall.size() - 1].x - fall[0].x, 0, fall[fall.size() - 1].z - fall[0].z).normalized().cross(Vector3.UP)
		for i in fall.size() - 1:
			var q = Geometry3D.get_closest_point_to_segment(p, fall[i], fall[i + 1])
			var d: Vector3 = p - q
			var across = d.dot(side)
			if absf(across) < half and (d - side * across).length() < 0.45:
				city.drone.drown("Glorp. Your whoop went over Cocoa Falls the wrong way.")
				return)


func _market() -> void:
	var isl = _begin("market")
	var k: Kit = isl.kit
	_base(isl)
	toys.chute(isl, self, Vector3(4, 0, -11))
	toys.grotto(isl, self)
	_rim_fence(isl, 0.8)
	var pad: Vector3 = D.SHOP_POS - isl.c
	pad.y = 0.0
	_claim(isl, pad, 3.8)
	# The Sweet Spot: the big shop behind the landing pad.
	var sp = pad + Vector3(-7.5, 0, 7.0)
	var syaw = atan2(pad.x - sp.x, pad.z - sp.z)
	_shop(isl, sp, syaw, Vector3(8.0, 4.2, 6.0), "THE SWEET SPOT", true)
	k.cane(sp + Vector3(0, 7.8, 0), sp + Vector3(0, 12.5, 0), 0.22, 0.6)
	k.col_cyl(sp + Vector3(0, 7.8, 0), 0.22, 4.7)
	k.sph(sp + Vector3(0, 13.6, 0), Vector3(3.2, 3.2, 0.7), PINK, false, "candy", Kit.yaw(syaw))
	k.col_sph3(sp + Vector3(0, 13.6, 0), Vector3(3.2, 3.2, 0.7), Kit.yaw(syaw))
	k.torus(sp + Vector3(0, 13.6, 0) + _dir(syaw) * 0.36, 1.0, FROST, false, "candy", Kit.yaw(syaw) * Basis(Vector3.RIGHT, PI * 0.5))
	k.disc(pad, 3.6, 0.08, FROST)
	k.torus(pad + Vector3(0, 0.1, 0), 3.4, Color(1, 0.4, 0.7), false, "glow", Basis(), false, 0.15)
	_label(isl, "CANDY SHOP\nparts, upgrades, cloak", pad + Vector3(0, 4.4, 0), 0.0, 0.009, Color(1, 0.95, 0.6), 110.0, true)
	# The bank (bank_ui.gd): a strongbox of chocolate coins.
	var bank = Vector3(13, 0, -14)
	_claim(isl, bank, 3.2)
	_claim(isl, bank + Vector3(0, 0, -4.5), 3.2)
	k.box(bank + Vector3(0, 1.4, -4.5), Vector3(5.0, 2.8, 3.0), Color(0.95, 0.8, 0.3), false, "candy")
	k.col_box(bank + Vector3(0, 1.4, -4.5), Vector3(5.0, 2.8, 3.0))
	k.cyl(bank + Vector3(0, 1.4, -2.95), 0.9, 0.12, Color(1.0, 0.85, 0.3), false, "candy", Basis(Vector3.RIGHT, PI * 0.5))
	k.disc(bank, 3.0, 0.08, LEMON)
	_label(isl, "BANK\nchocolate-coin vault", bank + Vector3(0, 3.6, -3), 0.0, 0.009, Color(1, 0.95, 0.6), 80.0, true)
	# Gingerbread Row.
	var names = ["JELLY & SONS", "LIQUORICE ALLSORTS", "THE GOBSTOPPER", "TAFFY PULL", "FUDGE PACKERS", "BON BON VOYAGE", "MINT CONDITION", "SHERBET LEMON"]
	var slots = 12
	var ni = 0
	var mt: Vector3 = D.EGGS.model.pos - isl.c       # the city in miniature (below)
	mt.y = 0.0
	for i in slots:
		var a = TAU * i / slots + 0.2
		var q = _dir(a) * 21.5
		if _gap(isl, a, 0.24) or q.distance_to(sp) < 10.5 or q.distance_to(bank + Vector3(0, 0, -4.5)) < 8.0 or q.distance_to(pad) < 8.0 or q.distance_to(mt) < 6.0:
			continue
		if ni >= names.size():
			continue
		_shop(isl, q, a + PI, Vector3(rng.randf_range(4.6, 6.0), rng.randf_range(2.8, 3.5), rng.randf_range(4.0, 5.0)), names[ni])
		ni += 1
	# Stalls in the middle; one gumball machine is special.
	for q in [Vector3(2, 0, 6), Vector3(6, 0, 12), Vector3(-2, 0, -8), Vector3(-10, 0, -6), Vector3(14, 0, 2)]:
		_table(isl, q, "mix")
	for q in [Vector3(0, 0, -1), Vector3(9, 0, 6), Vector3(-6, 0, 14), Vector3(-14, 0, -12)]:
		if _free(isl, q, 0.5):
			isl.brk.put("machine", Transform3D(Basis(), q), Color.WHITE, {"s": 1.5, "prize": _prize(0.3)})
	isl.brk.put("machine", Transform3D(Basis(), Vector3(4, 0, -3)), Color.WHITE, {"s": 1.5, "tag": "golden"})
	k.sph(Vector3(4, 1.35, -3), 0.13, Color(1.0, 0.82, 0.2), true, "glow")
	_gumballs(isl, Vector3(8, 0, -4), 14)
	# The city in miniature.
	_claim(isl, mt, 1.3)
	k.cyl(mt, 0.15, 0.9, FROST, true)
	k.cyl(mt + Vector3(0, 0.9, 0), 1.1, 0.1, COOKIE, true, "matte")
	k.col_cyl(mt + Vector3(0, 0.85, 0), 1.1, 0.15)
	for id in D.ISLANDS:
		var d: Array = D.ISLANDS[id]
		var m = mt + Vector3(0, 1.12, 0) + Vector3(d[0].x + 70.0, d[0].y * 1.5, d[0].z + 25.0) * 0.0075
		k.cyl(m, float(d[1]) * 0.0075, 0.03, d[2], true)
		k.cone(m, float(d[1]) * 0.007, 0.07, WAFER, true, "matte", Basis(Vector3.RIGHT, PI))
	_garden(isl, 26.5, 7, 9, 0.8)
	_end(isl)


func _mast() -> void:
	var isl = _begin("mast")
	var k: Kit = isl.kit
	_base(isl)
	toys.gong(isl, self, Vector3(-5, 0, 9.5), 2.66)
	_claim(isl, Vector3.ZERO, 2.5)      # the relay pad
	_rim_fence(isl)
	# The candy-cane radio mast. (The relay pad itself is the campaign's
	# tower, set down on the deck centre: keep the sky above it clear.)
	var m = Vector3(-8, 0, -4)
	k.cane(m, m + Vector3(0, 24, 0), 0.55, 1.5)
	k.col_cyl(m, 0.55, 24.0)
	var prev = m + Vector3(0, 24, 0)
	for i in range(1, 9):
		var a = PI * i / 8.0
		var q = m + Vector3(-(1.0 - cos(a)) * 2.2, 24.0 + sin(a) * 2.2, 0)
		k.tube(prev, q, 0.55, RED if i % 2 == 0 else FROST)
		k.col_tube(prev, q, 0.55)
		prev = q
	k.sph(prev + Vector3(0, -0.9, 0), 0.7, Color(1.0, 0.3, 0.4), false, "glow")
	k.col_sph(prev + Vector3(0, -0.9, 0), 0.7)
	_claim(isl, m, 1.0)
	for i in 3:
		var y = 9.0 + i * 5.0
		var a = i * 2.1
		k.tube(m + Vector3(0, y, 0), m + _dir(a) * 2.2 + Vector3(0, y + 0.6, 0), 0.08, FROST)
		k.sph(m + _dir(a) * 2.4 + Vector3(0, y + 0.7, 0), Vector3(1.9, 1.9, 0.4), _pick(BRIGHTS), false, "candy", Kit.yaw(a))
		k.col_sph3(m + _dir(a) * 2.4 + Vector3(0, y + 0.7, 0), Vector3(1.9, 1.9, 0.4), Kit.yaw(a))
		k.col_tube(m + Vector3(0, y, 0), m + _dir(a) * 2.2 + Vector3(0, y + 0.6, 0), 0.08)
	for a in [0.4, 2.5, 4.6]:
		k.tube(m + Vector3(0, 16, 0), m + _dir(a) * 7.0, 0.05, LICORICE)
	k.cane(m + Vector3(0.6, 1.2, 0.3), Vector3(-1.6, 1.2, -0.6), 0.07, 0.4, true)        # the cable to the relay
	_shop(isl, Vector3(8, 0, 7), -2.3, Vector3(4.0, 2.6, 3.6), "RELAY HUT", false)
	_cake(isl, Vector3(7.5, 0, -7.5), 2.6, 2, atan2(-7.5, 7.5), 2.6)        # the relay keeper's house
	_garden(isl, 12.5, 5, 4, 0.6)
	_table(isl, Vector3(5, 0, -8))
	_label(isl, "PEPPERMINT POINT\nSky City relay", Vector3(0, 6.5, 6), 0.0, 0.009, Color(1, 0.9, 0.9), 90.0, true)
	_end(isl)


func _heights() -> void:
	var isl = _begin("heights")
	var k: Kit = isl.kit
	_base(isl)
	_rim_fence(isl, 0.85)
	# The tallest cake, with a room inside (round the back).
	_cake(isl, Vector3.ZERO, 6.2, 3, 0.0, 4.0, true, "top_cherry")
	_label(isl, "THE GRAND GATEAU\n(definitely solid)", Vector3(0, 2.6, 6.3), 0.0, 0.007, Color(1, 0.95, 0.9), 40.0)
	var slots = 8
	for i in slots:
		var a = TAU * (i + 0.5) / slots
		if _gap(isl, a, 0.22):
			continue
		_cake(isl, _dir(a) * 18.0, rng.randf_range(2.7, 3.3), 2, a + PI, 2.6)
	_garden(isl, 11.5, 9, 0, 1.0)
	_garden(isl, 23.0, 9, 8, 0.8)
	_table(isl, Vector3(9, 0, -9))
	_table(isl, Vector3(-9, 0, 10))
	_gumballs(isl, Vector3(-10, 0, -8), 10)
	_end(isl)


func _lab() -> void:
	var isl = _begin("lab")
	var k: Kit = isl.kit
	_base(isl)
	_rim_fence(isl, 0.8)
	toys.pinwheels(isl, self, Vector3(-1.2, 0, -12.2))
	# The observatory: a gumdrop dome on a drum wall, full of filing. A door
	# and two windows; candy_homes.gd puts the valley model under the dome.
	var dc = Vector3(-4, 0, -2)
	var dyaw = 0.9
	_claim(isl, dc, 6.0)
	var dhouse = {"key": "dome", "theme": "valley", "isl": isl.id, "kind": "dome", "p": isl.c + dc, "rooms": [{"key": "dome", "openings": [], "c": isl.c + dc + Vector3(0, 1.2, 0)}]}
	var dinfo = _ring_wall(isl, dc, 5.0, 2.2, MINT.darkened(0.1), dyaw, 20, {0: "door", 7: "window", 13: "window"}, 0.3, FROST, dhouse.rooms[0].openings)
	var dxf = Transform3D(Basis().scaled(Vector3(10.2, 6.4, 10.2)), dc + Vector3(0, 2.2, 0))
	k.add("dome", dxf, MINT.darkened(0.1), false, "candy")
	k.add("dome_in", Transform3D(Basis().scaled(Vector3(9.9, 6.2, 9.9)), dc + Vector3(0, 2.2, 0)), MINT.lightened(0.35), true, "candy")
	k.col_shell("dome", dxf)
	k.sph(dc + Vector3(0, 5.5, 0), Vector3(2.0, 0.9, 2.0), FROST)
	k.col_sph3(dc + Vector3(0, 5.5, 0), Vector3(2.0, 0.9, 2.0))
	for i in 8:
		var a = TAU * i / 8 + 0.2
		k.sph(dc + _dir(a) * 5.15 + Vector3(0, 2.25, 0), 0.3, FROST, true)
	_label(isl, "DEPT. OF OTHER PEOPLE'S INVASIONS", dc + _dir(dyaw) * 5.25 + Vector3(0, 2.75, 0), dyaw, 0.0045, Color(1, 1, 0.85), 40.0)
	dinfo.h = 4.2
	_rooms.append(homes.furnish.bind(isl, "dome", homes.pick("dome"), dinfo))
	city.stat_houses.append(dhouse)
	# The hive telescope, pointing over the edge and down.
	var t: Vector3 = D.TELESCOPE_POS - isl.c
	t.y = 0.0
	_claim(isl, t, 2.6)
	_claim(isl, D.ZIP_DECK[1] - isl.c, 0.9)
	k.cyl(t, 0.9, 0.4, FROST)
	k.col_cyl(t, 0.9, 0.4)
	k.cane(t, t + Vector3(0, 3.6, 0), 0.22, 0.6)
	k.col_cyl(t, 0.3, 3.6)
	var eye = t + Vector3(-1.5, 3.4, -2.0)
	var far = t + Vector3(2.6, 3.9, 3.4) + Vector3(0, -2.2, 0)
	k.tube(eye, far, 0.55, LILAC)
	k.col_tube(eye.lerp(far, 0.15), far, 0.5)
	k.tube(far, far + (far - eye).normalized() * 0.3, 0.7, PINK)
	k.col_tube(far, far + (far - eye).normalized() * 0.3, 0.7)
	k.tube(eye + (eye - far).normalized() * 0.5, eye, 0.3, FROST)
	k.sph(eye + (eye - far).normalized() * 0.5, 0.18, Color(0.5, 1, 0.9), true, "glow")
	# Desks: the diary, the specimen shelf, the scoreboard.
	var dp: Vector3 = D.EGGS.diary.pos - isl.c
	_claim(isl, dp, 1.1)
	k.cyl(Vector3(dp.x, 0, dp.z), 0.12, 0.9, FROST, true)
	k.cyl(Vector3(dp.x, 0.9, dp.z), 0.9, 0.1, COOKIE, true, "matte")
	k.col_cyl(Vector3(dp.x, 0.85, dp.z), 0.9, 0.15)
	k.box(Vector3(dp.x, 1.06, dp.z), Vector3(0.6, 0.1, 0.42), Color(0.8, 0.15, 0.3), true, "candy", Kit.yaw(0.4))
	k.box(Vector3(dp.x, 1.12, dp.z), Vector3(0.52, 0.03, 0.36), FROST, true, "matte", Kit.yaw(0.4))
	isl.brk.put("cupcake", Transform3D(Basis(), Vector3(dp.x + 0.5, 1.0, dp.z - 0.3)), PINK)
	_label(isl, "FIELD DIARY\n(private!!)", Vector3(dp.x, 1.5, dp.z), 0.0, 0.003, Color(1, 0.9, 0.9), 12.0, true)
	var cp: Vector3 = D.EGGS.cow.pos - isl.c
	_claim(isl, cp, 1.5)
	k.box(Vector3(cp.x, 0.5, cp.z), Vector3(2.4, 1.0, 0.8), WAFER, true, "matte")
	k.col_box(Vector3(cp.x, 0.5, cp.z), Vector3(2.4, 1.0, 0.8))
	k.cyl(Vector3(cp.x, 1.0, cp.z), 0.42, 0.9, Color(0.8, 0.95, 1.0, 0.4), true, "glass")
	k.sph(Vector3(cp.x, 1.3, cp.z), Vector3(0.5, 0.42, 0.34), FROST, true, "matte")          # the cow
	k.sph(Vector3(cp.x + 0.12, 1.36, cp.z + 0.1), 0.09, LICORICE, true, "matte")
	k.sph(Vector3(cp.x - 0.22, 1.52, cp.z), 0.13, FROST, true, "matte")
	k.sph(Vector3(cp.x - 0.3, 1.5, cp.z), 0.07, PINK, true, "matte")
	for s in [-0.8, 0.8]:
		isl.brk.put("jar", Transform3D(Basis(), Vector3(cp.x + s, 1.0, cp.z)), _pick(BRIGHTS), {"s": 1.3, "prize": _prize(0.3)})
	var board = Vector3(4, 0, 10)
	_claim(isl, board, 2.3)
	k.box(board + Vector3(0, 1.6, 0), Vector3(4.4, 2.4, 0.12), Color(0.15, 0.3, 0.22), true, "matte", Kit.yaw(PI))
	k.col_box(board + Vector3(0, 1.6, 0), Vector3(4.4, 2.4, 0.12))
	for s in [-2.0, 2.0]:
		k.cane(board + Vector3(s, 0, 0), board + Vector3(s, 3.0, 0), 0.07, 0.4, true)
	_label(isl, "INVASION SCORECARD\nHive species ....... 3/10\n  parking: none   snacks: none\nMothership ......... 5/10\n  'big, but have you seen its turning circle'\nChihuahuas ......... 9/10\n  'terrifying. no notes.'", board + Vector3(0, 1.6, -0.08), PI, 0.0035, Color(0.95, 1, 0.9), 28.0)
	# Dishes and clutter.
	for q in [Vector3(-12, 0, -8), Vector3(8, 0, -12)]:
		_claim(isl, q, 0.6)
		k.cane(q, q + Vector3(0, 4, 0), 0.12, 0.5)
		k.col_cyl(q, 0.12, 4.0)
		k.dome(q + Vector3(0, 4.3, 0), 1.3, 0.7, _pick(PASTELS), false, "candy", Basis(Vector3.RIGHT, 2.4))
		k.col_hull("dome", Transform3D(Basis(Vector3.RIGHT, 2.4).scaled_local(Vector3(2.6, 1.4, 2.6)), q + Vector3(0, 4.3, 0)))
	_table(isl, Vector3(0, 0, 9), "jar")
	_table(isl, Vector3(12, 0, -4))
	_garden(isl, 16.5, 6, 6, 0.6)
	_end(isl)


func _speedway() -> void:
	var isl = _begin("speedway")
	var k: Kit = isl.kit
	_base(isl)
	toys.floss(isl, self, Vector3(0.5, 0, 2.5))
	_rim_fence(isl, 0.7)
	# Start arch with a chequered wafer flag.
	for s in [-1.0, 1.0]:
		k.cane(Vector3(-11, 0, s * 3.2), Vector3(-11, 6.5, s * 3.2), 0.2, 0.6)
		k.col_cyl(Vector3(-11, 0, s * 3.2), 0.2, 6.5)
		_claim(isl, Vector3(-11, 0, s * 3.2), 0.4)
	k.cane(Vector3(-11, 6.5, -3.2), Vector3(-11, 6.5, 3.2), 0.2, 0.6)
	k.col_tube(Vector3(-11, 6.5, -3.2), Vector3(-11, 6.5, 3.2), 0.2)
	for i in 8:
		for j in 2:
			isl.brk.put("wafer", Transform3D(Kit.yaw(PI * 0.5), Vector3(-11, 5.9 - j * 0.6, -2.4 + i * 0.686)), LICORICE if (i + j) % 2 == 0 else FROST, {"half": Vector3(0.34, 0.3, 0.04)})
	_label(isl, "GUMDROP SPEEDWAY", Vector3(-11, 7.3, 0), -PI * 0.5, 0.012, Color(1, 0.9, 0.4), 110.0)
	# Pads for the racers (candy_races.gd parks them here).
	var i = 0
	for q in city.rival_pads():
		_claim(isl, q - isl.c, 1.5)
		k.disc(q - isl.c, 1.3, 0.12, BRIGHTS[(i * 2) % BRIGHTS.size()])
		k.torus(q - isl.c + Vector3(0, 0.14, 0), 1.25, FROST, true, "candy", Basis(), false, 0.3)
		i += 1
	# Fan art: a marzipan statue of a certain loud insect.
	var f: Vector3 = D.EGGS.fanart.pos - isl.c
	f.y = 0.0
	_claim(isl, f, 1.5)
	k.cyl(f, 0.9, 0.7, FROST)
	k.col_cyl(f, 0.9, 0.7)
	var b = f + Vector3(0, 1.3, 0)
	k.box(b, Vector3(0.7, 0.3, 0.9), PEACH, false, "matte")
	k.box(b + Vector3(0, 0.22, 0.1), Vector3(0.4, 0.2, 0.4), PEACH.darkened(0.15), false, "matte")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			k.torus(b + Vector3(sx * 0.55, 0, sz * 0.55), 0.4, PEACH, false, "matte", Basis(), false, 1.5)
			k.cyl(b + Vector3(sx * 0.55, -0.1, sz * 0.55), 0.08, 0.25, PEACH.darkened(0.2), false, "matte")
	k.col_box(b, Vector3(1.9, 0.5, 1.9))
	_label(isl, "INSECT, LOUD\n(life size x 20)", f + Vector3(0, 0.4, 0.92), 0.0, 0.0025, Color(0.4, 0.2, 0.25), 12.0)
	_table(isl, Vector3(4, 0, 8))
	_garden(isl, 11.0, 5, 5, 0.5)
	_end(isl)


func _graveyard() -> void:
	var isl = _begin("graveyard")
	var k: Kit = isl.kit
	_base(isl)
	toys.crypt(isl, self, Vector3.ZERO, 0.0, Vector3(0.3, 0, -9.1))
	_rim_fence(isl, 0.55)
	var n = D.EPITAPHS.size()
	for i in n:
		var ring = 4.0 if i < 4 else 7.6
		var a = TAU * (i if i < 4 else i - 4) / (4.0 if i < 4 else n - 4.0) + (0.4 if i < 4 else 0.0)
		var q = _dir(a) * ring
		var yaw = a + PI + rng.randf_range(-0.25, 0.25)
		var bs = Kit.yaw(yaw) * Basis(Vector3.FORWARD, rng.randf_range(-0.12, 0.12))
		_claim(isl, q, 0.6)
		isl.brk.put("tomb", Transform3D(bs, q), _pick([PINK, MINT, LILAC]), {"s": 1.5, "prize": _prize(0.25), "tag": "tomb"})
		_label(isl, D.EPITAPHS[i], q + Vector3(0, 0.8, 0) + _dir(yaw) * 0.2, yaw, 0.0016, Color(1, 0.95, 0.85), 11.0)
		k.sph(q + _dir(yaw) * 0.9 + Vector3(0, 0.05, 0), Vector3(1.0, 0.3, 1.6), CHOC, true, "matte", Kit.yaw(yaw))
	for j in 5:
		var a = rng.randf() * TAU
		var lq = _dir(a) * rng.randf_range(5.5, 9.5)
		if _free(isl, lq, 0.7):
			isl.brk.put("lolli", Transform3D(Kit.yaw(a) * Basis(Vector3.FORWARD, rng.randf_range(-0.3, 0.3)), lq), Color(0.55, 0.55, 0.6), {"s": 0.9})
	k.cane(Vector3(-1.4, 0, 9.8), Vector3(-1.4, 3, 9.8), 0.12, 0.5, false, Color(0.4, 0.4, 0.45), Color(0.8, 0.8, 0.85))
	k.cane(Vector3(1.4, 0, 9.8), Vector3(1.4, 3, 9.8), 0.12, 0.5, false, Color(0.4, 0.4, 0.45), Color(0.8, 0.8, 0.85))
	for s in [-1.4, 1.4]:
		k.col_cyl(Vector3(s, 0, 9.8), 0.12, 3.0)
	_label(isl, "RECIPE REST\nhere lie the flavours that failed", Vector3(0, 3.6, 9.8), 0.0, 0.006, Color(0.9, 0.9, 1), 50.0, true)
	_end(isl)


func _small_islands() -> void:
	# Fizz Rock: the soda geyser.
	var isl = _begin("fizz")
	var k: Kit = isl.kit
	_base(isl, 0.7)
	_rim_fence(isl, 0.6)
	k.cyl(Vector3.ZERO, 1.7, 4.2, Color(0.35, 0.8, 0.45, 0.55), false, "glass")
	k.taper(Vector3(0, 4.2, 0), 1.7, 1.6, Color(0.35, 0.8, 0.45, 0.55), false, "glass")
	k.cyl(Vector3(0, 5.8, 0), 0.75, 1.0, Color(0.35, 0.8, 0.45, 0.55), false, "glass")
	k.cyl(Vector3(0, 1.2, 0), 1.74, 1.8, FROST)
	k.cyl(Vector3(0, 0.1, 0), 1.5, 3.9, Color(0.5, 0.25, 0.1), true)
	k.col_cyl(Vector3.ZERO, 1.7, 4.2)
	k.col_based("taper", Vector3(0, 4.2, 0), 1.7, 1.6)
	k.col_cyl(Vector3(0, 5.8, 0), 0.75, 1.0)
	_claim(isl, Vector3.ZERO, 2.0)
	_label(isl, "FIZZ GEYSER\nhop in. going up!", Vector3(0, 2.1, 1.8), 0.0, 0.005, Color(0.9, 0.2, 0.3), 40.0)
	for i in 5:
		var a = TAU * i / 5 + 0.5
		isl.brk.put("rock", Transform3D(Basis(), _dir(a) * 5.5), _pick(PASTELS), {"s": rng.randf_range(1.2, 2.0), "prize": _prize(0.3)})
	_end(isl)
	# Picnic Crumb: the gummy bears' day out.
	isl = _begin("picnic")
	k = isl.kit
	_base(isl, 0.7)
	toys.jelly(isl, self, Vector3(3.3, 0, -2.4))
	_claim(isl, D.ZIP_PICNIC[1] - isl.c, 0.9)
	for x in 4:
		for z in 4:
			k.box(Vector3(-1.5 + x, 0.02, -1.5 + z), Vector3(1, 0.03, 1), RED if (x + z) % 2 == 0 else FROST, true, "matte")
	for i in 5:
		var a = TAU * i / 5
		isl.brk.put("bear", Transform3D(Kit.yaw(a + PI), _dir(a) * 2.6), BRIGHTS[i], {"s": 1.4, "prize": _prize(0.4), "tag": "bear"})
	isl.brk.put("cupcake", Transform3D(Basis(), Vector3(0.4, 0.04, 0.3)), PINK, {"s": 1.4})
	isl.brk.put("jar", Transform3D(Basis(), Vector3(-0.6, 0.04, -0.2)), LEMON, {"s": 1.2})
	isl.brk.put("cookie", Transform3D(Basis(), Vector3(0.2, 0.04, -0.9)), Color.WHITE, {"s": 0.8})
	k.box(Vector3(-1.2, 0.3, 1.0), Vector3(0.8, 0.5, 0.6), WAFER, true, "matte")
	k.col_box(Vector3(-1.2, 0.3, 1.0), Vector3(0.8, 0.5, 0.6))
	_lolli(isl, Vector3(-4, 0, -2.5), true)
	_end(isl)
	# Jawbreaker Rock (candy_eggs.gd owns the jawbreaker itself).
	isl = _begin("jaw")
	k = isl.kit
	_base(isl, 0.7)
	toys.bubbles(isl, self, Vector3(-4.3, 0, -2.6))
	_rim_fence(isl, 0.6)
	k.torus(Vector3(0, 0.25, 0), 1.5, FROST, false, "candy", Basis(), true)
	k.col_cyl(Vector3.ZERO, 1.5, 0.6)
	k.col_box(Vector3(0, 0.9, 4.1), Vector3(3.4, 1.1, 0.1))
	_label(isl, "THE GREAT JAWBREAKER\nunbroken since records began\n(we began records on Tuesday)", Vector3(0, 0.9, 4.2), 0.0, 0.004, Color(1, 0.95, 0.8), 30.0)
	k.box(Vector3(0, 0.9, 4.1), Vector3(3.4, 1.1, 0.1), CHOC, true, "matte")
	_end(isl)
	# Cloud Nine: where the geyser throws you.
	isl = _begin("nap")
	k = isl.kit
	for q in [[0, -0.9, 0, 5.0], [3.2, -1.2, 1.0, 3.2], [-3.4, -1.1, -0.6, 3.4], [0.6, -1.3, 3.3, 3.0], [-0.8, -1.2, -3.4, 3.1]]:
		k.sph(Vector3(q[0], q[1], q[2]), Vector3(q[3] * 2.0, q[3] * 0.9, q[3] * 2.0), PINK.lightened(0.35))
	k.col_cyl(Vector3(0, -1.5, 0), 4.6, 1.5)
	var sleeper = _person(isl, Vector3(-1.0, 0.25, 0.4), 11, 0.0)
	sleeper.rotation = Vector3(-PI * 0.5, 0.6, 0)  # a gumdrop tipped onto its back
	sleeper.auto_greet = false
	sleeper.look_at_camera = false
	sleeper.set_animating.call_deferred(false)
	_label(isl, "z z z", Vector3(-1.0, 1.6, 0.4), 0.0, 0.01, Color(0.8, 0.9, 1), 40.0, true)
	k.box(Vector3(1.6, 0.25, -0.8), Vector3(0.6, 0.08, 0.45), FROST, true, "matte", Kit.yaw(0.5))
	_label(isl, "FIELD WORK\n(do not wake)", Vector3(1.6, 0.8, -0.8), 0.0, 0.003, Color(1, 1, 1), 14.0, true)
	isl.brk.put("cupcake", Transform3D(Basis(), Vector3(2.4, 0.0, 0.8)), LILAC, {"s": 1.3, "prize": 9002})
	_end(isl)


## Everything between the islands: bridges, hoops, clouds, probes, the
## donut and the cookie moon. One kit and one breakable set at the city
## origin.
func _sky() -> void:
	var root = Node3D.new()
	root.name = "sky"
	city.add_child(root)
	var isl = {"id": "sky", "c": Vector3.ZERO, "r": 0.0, "col": FROST, "root": root, "kit": Kit.new(root), "brk": Breakables.make(root, city), "gaps": [], "claims": [], "houses": 0}
	city.islands["sky"] = isl
	var k: Kit = isl.kit
	var brk = isl.brk
	# Licorice-rope bridges with wafer planks.
	for b in D.BRIDGES:
		var ia: Array = D.ISLANDS[b[0]]
		var ib: Array = D.ISLANDS[b[1]]
		var flat = Vector3(ib[0].x - ia[0].x, 0, ib[0].z - ia[0].z).normalized()
		var a: Vector3 = ia[0] + flat * (float(ia[1]) - 0.3)
		var e: Vector3 = ib[0] - flat * (float(ib[1]) - 0.3)
		var len = a.distance_to(e)
		var sag = len * 0.07
		var n = maxi(3, int(len / 0.95))
		var side = Vector3.UP.cross(flat).normalized()
		var pts = []
		for i in n + 1:
			var t = float(i) / n
			pts.append(a.lerp(e, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0))
		for i in n:
			var p0: Vector3 = pts[i]
			var p1: Vector3 = pts[i + 1]
			var z = (p1 - p0).normalized()
			var bs = Basis(side, z.cross(side), z)
			brk.put("wafer", Transform3D(bs, (p0 + p1) * 0.5), WAFER.darkened(0.08 * (i % 3)), {"half": Vector3(0.95, 0.05, 0.4), "prize": _prize(0.01), "tag": "plank"})
			if i % 3 == 0:
				for s in [-1.0, 1.0]:
					var q0: Vector3 = pts[i] + side * (s * 1.05)
					var q1: Vector3 = pts[mini(i + 3, n)] + side * (s * 1.05)
					k.tube(q0 + Vector3(0, 1.0, 0), q1 + Vector3(0, 1.0, 0), 0.07, LICORICE if (i / 3) % 2 == 0 else Color(0.75, 0.1, 0.15))
					k.tube(q0 - Vector3(0, 0.08, 0), q1 - Vector3(0, 0.08, 0), 0.06, LICORICE)
					k.tube(q0 - Vector3(0, 0.08, 0), q0 + Vector3(0, 1.0, 0), 0.03, LICORICE, true)
		for end in [a, e]:
			for s in [-1.0, 1.0]:
				k.cane(end + side * (s * 1.05) - Vector3(0, 0.2, 0), end + side * (s * 1.05) + Vector3(0, 1.5, 0), 0.12, 0.35)
	# Gumdrop hoops.
	var main = 18
	for i in D.HOOPS.size():
		var c: Vector3 = D.HOOPS[i]
		var nrm: Vector3
		if i < main:
			nrm = D.HOOPS[(i + 1) % main] - D.HOOPS[(i + main - 1) % main]
		else:
			nrm = [Vector3(-18, 0, 56), Vector3(120, 0, 18), Vector3(-26, 0, -24), Vector3(26, 0, 14)][i - main]
		nrm.y = 0.0
		var bs = Kit.up_basis(nrm.normalized())
		k.torus(c, D.HOOP_RADIUS + 0.25, LICORICE, false, "candy", bs, false, 0.5)
		for j in 12:
			var a = TAU * j / 12
			var out = bs.x * cos(a) + bs.z * sin(a)
			brk.put("gumdrop", Transform3D(Kit.up_basis(out), c + out * (D.HOOP_RADIUS + 0.3)), BRIGHTS[(j + i) % BRIGHTS.size()], {"s": 2.2, "prize": _prize(0.008), "tag": "hoop"})
	# Cotton-candy clouds: fly through one.
	for i in 46:
		var p = Vector3(rng.randf_range(-190, 90), rng.randf_range(-30, 34), rng.randf_range(-125, 70))
		var clear = true
		for id in D.ISLANDS:
			var d: Array = D.ISLANDS[id]
			if Vector2(p.x - d[0].x, p.z - d[0].z).length() < float(d[1]) + 5.0 and p.y > d[0].y - float(d[1]) * 0.6 and p.y < d[0].y + 16.0:
				clear = false
		if p.distance_to(Vector3(0, 0, 0)) < 14.0:
			clear = false
		if clear:
			brk.put("cloud", Transform3D(Kit.yaw(rng.randf() * TAU), p), _pick([PINK, SKY, LILAC, FROST]).lightened(0.2), {"s": rng.randf_range(1.5, 4.0), "prize": _prize(0.08), "tag": "cloud"})
	# Big cloud banks far below and around (not breakable: scenery).
	for i in 9:
		var c = Vector3(rng.randf_range(-210, 110), rng.randf_range(-70, -42), rng.randf_range(-150, 90))
		for j in 5:
			var s = rng.randf_range(9, 18)
			k.sph(c + Vector3(rng.randf_range(-16, 16), rng.randf_range(-3, 3), rng.randf_range(-12, 12)), Vector3(s * 1.6, s * 0.7, s * 1.3), _pick([PINK, SKY, LILAC]).lightened(0.45), false, "matte")
	# Sprinkle-weather probes (the census job reads them).
	for p in D.JOBS.census.probes:
		k.sph(p, 0.45, _pick(BRIGHTS))
		k.col_sph(p, 0.45)
		k.torus(p, 0.62, FROST, false, "candy", Basis(Vector3.RIGHT, 0.4), false, 1.0)
		k.tube(p - Vector3(0, 1.5, 0), p, 0.03, FROST, true)
		k.tube(p, p + Vector3(0, 0.9, 0), 0.02, LICORICE, true)
		k.sph(p + Vector3(0, 0.95, 0), 0.07, Color(1, 0.3, 0.3), true, "glow")
	# The giant donut.
	var dn: Vector3 = D.EGGS.donut.pos
	var dbs = Kit.up_basis(Vector3(1, 0, 0.6).normalized())
	k.torus(dn, 2.6, COOKIE, false, "matte", dbs, true)
	k.torus(dn + dbs.y * 0.12, 2.55, PINK, false, "candy", dbs, true, 0.9)
	for j in 12:      # the ring is solid, the hole is not
		var da = TAU * j / 12
		k.col_sph(dn + (dbs.x * cos(da) + dbs.z * sin(da)) * 1.82, 0.78)
	for j in 30:
		var a = rng.randf() * TAU
		var rr = rng.randf_range(1.5, 2.3)
		var out = dbs.x * cos(a) + dbs.z * sin(a)
		k.box(dn + out * rr + dbs.y * (0.62 - absf(rr - 1.9) * 0.5), Vector3(0.08, 0.08, 0.3), _pick(BRIGHTS), true, "candy", Kit.up_basis(out).rotated(out, rng.randf() * 3.0))
	# The cookie moon.
	var mo: Vector3 = D.EGGS.moon.pos + Vector3(0, 7, -4)
	k.cyl(mo, 5.0, 0.8, COOKIE, false, "matte", Basis(Vector3.RIGHT, PI * 0.5))
	k.col_cyl(mo, 5.0, 0.8, Basis(Vector3.RIGHT, PI * 0.5))
	for q in [Vector3(-1.6, 1.4, 0.45), Vector3(1.6, 1.4, 0.45), Vector3(0, -0.4, 0.45), Vector3(-1.5, -2.0, 0.45), Vector3(0, -2.6, 0.45), Vector3(1.5, -2.0, 0.45), Vector3(3.2, 2.9, 0.45)]:
		k.sph(mo + Vector3(q.x, q.y, 0.75), Vector3(0.9, 0.9, 0.4), CHOC, false, "matte")
	# Toys between the islands.
	var fz: Vector3 = D.ISLANDS.fizz[0]
	toys.organ(isl, self, fz, 12.5, 0.58)
	toys.zipline(isl, self, D.ZIP_PICNIC[0] + Vector3(0, 4.5, 0), D.ZIP_PICNIC[1] + Vector3(0, 2.6, 0), 4.5, 2.6, "PICNIC EXPRESS\ngrab the red handle")
	toys.zipline(isl, self, D.ZIP_DECK[0] + Vector3(0, 1.9, 0), D.ZIP_DECK[1] + Vector3(0, 4.2, 0), 1.9, 4.2, "THE RED-EYE\nCloud Nine to the Observation Deck")
	_end(isl)
