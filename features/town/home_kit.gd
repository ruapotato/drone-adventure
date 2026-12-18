extends RefCounted
## What is inside each Sutherlin house. Every house gets, from its lot id
## alone (deterministic, the same on every visit and in every save):
##   a household   ARCH: 30 archetypes (retirees, a young family, a
##                 fisherman, a logger, an artist, a gamer, a hoarder, a cat
##                 lady, ...), each with its own signature furniture
##   a floor plan  the bedroom wing left / right / at the back, or open
##                 plan, with or without a den; the kitchen on the back or
##                 the side wall (two-storey houses: bedrooms upstairs)
##   a palette     PALETTES: wall paint, floors, upholstery, wood
##   clutter       pictures, plants, lamps, shelves with the household's
##                 own things
## and, in some, a stash or a one-off secret (town_finds.gd).
##
## furnish() runs on town.gd's interior worker: boxes into the interior's
## one merged mesh (room_kit.gd props), a coarse collision box per piece of
## furniture, breakables through features/wanted. No scene tree access.

const RK = preload("res://features/town/room_kit.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const Finds = preload("res://features/town/town_finds.gd")
const Furniture = preload("res://features/wanted/furniture.gd")

## sig: [prop, where ("wall" / "floor"), how many]; living: what replaces
## the sofa + TV + coffee table; bed: what replaces the double bed.
const ARCH := [
	{"id": "retiree", "living": ["recliner", "recliner", "console_tv"], "fill": "junk",
		"sig": [["clock", "wall", 1], ["china", "wall", 1], ["jigsaw", "floor", 1], ["plant", "wall", 2], ["bookcase", "wall", 1]]},
	{"id": "family", "fill": "toys", "bed2": "crib",
		"sig": [["playpen", "floor", 1], ["toy_chest", "wall", 1], ["kid_art", "wall", 2], ["high_chair", "floor", 1], ["toys", "floor", 2], ["slide", "floor", 1], ["stroller", "wall", 1]]},
	{"id": "fisherman", "fill": "bait",
		"sig": [["rod_rack", "wall", 1], ["fish_mount", "wall", 2], ["cooler", "floor", 1], ["waders", "wall", 1], ["outboard", "wall", 1], ["tackle", "floor", 2], ["shelf", "wall", 1]]},
	{"id": "logger", "fill": "tools",
		"sig": [["stove", "wall", 1], ["wood_pile", "wall", 2], ["chainsaw_table", "wall", 1], ["axe_wall", "wall", 1], ["antlers", "wall", 1]]},
	{"id": "artist", "fill": "jars",
		"sig": [["easel", "floor", 2], ["canvases", "wall", 2], ["paint_table", "wall", 1], ["sculpture", "floor", 1], ["shelf", "wall", 1]]},
	{"id": "gamer", "fill": "games", "bed": "single_bed",
		"sig": [["battlestation", "wall", 1], ["string_lights", "wall", 1], ["posters", "wall", 2], ["minifridge", "wall", 1], ["beanbag", "floor", 1], ["pizza_stack", "floor", 1], ["shelf", "wall", 1], ["game_chair", "floor", 1]]},
	{"id": "hoarder", "fill": "junk", "clutter": 3,
		"sig": [["shelf", "wall", 2], ["box_stack", "floor", 9], ["paper_stack", "floor", 8], ["box_stack", "wall", 4]]},
	{"id": "cat_lady", "fill": "yarn",
		"sig": [["cat_tree", "wall", 2], ["litter", "wall", 1], ["cat_bowls", "wall", 1], ["cat", "floor", 6], ["shelf", "wall", 1]]},
	{"id": "musician", "fill": "tapes",
		"sig": [["piano", "wall", 1], ["guitar_rack", "wall", 1], ["drums", "floor", 1], ["amp", "wall", 2], ["records", "wall", 1], ["shelf", "wall", 1]]},
	{"id": "gardener", "fill": "jars",
		"sig": [["plant_shelf", "wall", 2], ["grow_tray", "wall", 1], ["fern", "floor", 3], ["plant", "wall", 3]]},
	{"id": "ham_radio", "fill": "parts",
		"sig": [["radio_desk", "wall", 1], ["map_wall", "wall", 1], ["card_wall", "wall", 1], ["shelf", "wall", 1], ["globe", "floor", 1]]},
	{"id": "hunter", "fill": "boxes",
		"sig": [["gun_cabinet", "wall", 1], ["antlers", "wall", 1], ["mounts", "wall", 1], ["bow_wall", "wall", 1], ["decoys", "wall", 1], ["stove", "wall", 1]]},
	{"id": "baker", "fill": "jars",
		"sig": [["island", "floor", 1], ["pie_rack", "wall", 2], ["flour", "wall", 2], ["shelf", "wall", 1]]},
	{"id": "teen_den", "fill": "games", "bed": "bunk",
		"sig": [["posters", "wall", 3], ["beanbag", "floor", 2], ["pizza_stack", "floor", 2], ["skateboard", "floor", 1], ["minifridge", "wall", 1], ["string_lights", "wall", 1], ["laundry", "floor", 2], ["tv", "wall", 1]]},
	{"id": "bookworm", "fill": "books", "living": ["read_chair", "coffee"],
		"sig": [["bookcase", "wall", 6], ["ladder", "wall", 1], ["book_pile", "floor", 5], ["read_chair", "wall", 1]]},
	{"id": "fitness", "fill": "boxes",
		"sig": [["treadmill", "wall", 1], ["weights", "wall", 1], ["mirror", "wall", 1], ["bench_press", "floor", 1], ["punch_bag", "floor", 1], ["yoga", "floor", 1]]},
	{"id": "quilter", "fill": "yarn",
		"sig": [["quilt_wall", "wall", 2], ["sewing", "wall", 1], ["fabric_shelf", "wall", 1], ["dress_form", "floor", 1], ["shelf", "wall", 1]]},
	{"id": "tinkerer", "fill": "tools",
		"sig": [["workbench", "wall", 1], ["tool_chest", "wall", 1], ["pegboard", "wall", 1], ["engine", "floor", 1], ["shelf", "wall", 1], ["crates", "wall", 1]]},
	{"id": "birder", "fill": "books",
		"sig": [["bird_cage", "wall", 2], ["bird_wall", "wall", 1], ["seed_sacks", "wall", 1], ["telescope", "floor", 1], ["bird_cage", "floor", 1]]},
	{"id": "astronomer", "fill": "books",
		"sig": [["telescope", "floor", 1], ["star_wall", "wall", 2], ["globe", "floor", 1], ["desk", "wall", 1], ["bookcase", "wall", 1]]},
	{"id": "winemaker", "fill": "jars",
		"sig": [["barrels", "wall", 1], ["wine_rack", "wall", 2], ["carboys", "wall", 1], ["crates", "wall", 1]]},
	{"id": "prepper", "fill": "cans",
		"sig": [["can_shelf", "wall", 3], ["water_barrels", "wall", 1], ["crates", "wall", 1], ["cot", "wall", 1], ["map_wall", "wall", 1]]},
	{"id": "sports_fan", "fill": "trophies", "living": ["sofa", "big_tv", "coffee"],
		"sig": [["jerseys", "wall", 2], ["trophy_case", "wall", 1], ["snack_table", "wall", 1], ["mini_hoop", "wall", 1], ["recliner", "wall", 1]]},
	{"id": "christmas", "fill": "toys",
		"sig": [["xmas_tree", "wall", 1], ["presents", "floor", 2], ["string_lights", "wall", 2], ["nutcrackers", "wall", 1], ["snowman", "wall", 1]]},
	{"id": "rockhound", "fill": "rocks",
		"sig": [["rock_shelf", "wall", 3], ["tumbler", "wall", 1], ["map_wall", "wall", 1], ["crates", "wall", 1]]},
	{"id": "outdoors", "fill": "bags",
		"sig": [["kayak", "wall", 1], ["bike", "wall", 1], ["tent", "floor", 1], ["packs", "wall", 1], ["cooler", "floor", 1]]},
	{"id": "minimalist", "fill": "none", "living": ["zen_chair"], "bed": "futon", "bare": true,
		"sig": [["bonsai", "wall", 1], ["one_painting", "wall", 1]]},
	{"id": "gnome_collector", "fill": "gnomes",
		"sig": [["gnome_shelf", "wall", 2], ["gnome_row", "wall", 3], ["gnome", "floor", 7]]},
	{"id": "fpv_pilot", "fill": "parts",
		"sig": [["drone_bench", "wall", 1], ["charge_shelf", "wall", 1], ["banner", "wall", 1], ["gate_set", "floor", 3], ["posters", "wall", 1], ["game_chair", "floor", 1]]},
	{"id": "beekeeper", "fill": "honey",
		"sig": [["honey_shelf", "wall", 2], ["bee_suits", "wall", 1], ["hive_boxes", "wall", 2], ["crates", "wall", 1]]},
]

## paint: the public rooms; paint2: the private ones; lino: the kitchen
## floor; carpet: the bedroom floor ("" = the bare boards).
const PALETTES := [
	{"id": "beige", "paint": "#e8e2d4", "paint2": "#d4dbe6", "sofa": "#5b6f8f", "accent": "#c0453a", "bed": "#5a7fb0", "rug": "#a8453c", "lino": "#c9cbc4", "carpet": ""},
	{"id": "sage", "paint": "#c9d6c0", "paint2": "#e6dcc8", "sofa": "#7a5a3a", "accent": "#d9a441", "bed": "#6a8f5a", "rug": "#5f7a4a", "lino": "#d8d2bf", "carpet": "#9c8f7a"},
	{"id": "seventies", "paint": "#d9a05b", "paint2": "#c98a4a", "sofa": "#6b4a2e", "accent": "#d35400", "bed": "#c0792b", "rug": "#7b3f00", "lino": "#b98a4a", "carpet": "#8a5a2b", "floor": "#6e4a2f",
		"wood": "#6e4a2f", "wood_d": "#3f2a1c"},
	{"id": "nordic", "paint": "#f4f4f0", "paint2": "#dfe7ea", "sofa": "#b0b7bd", "accent": "#2f6f8f", "bed": "#e8e8e8", "rug": "#cfd8dc", "lino": "#e6e6e2", "carpet": "", "floor": "#dcc9a3",
		"wood": "#d9c29a", "wood_d": "#b89a6a"},
	{"id": "rose", "paint": "#ecd0d0", "paint2": "#f5e6da", "sofa": "#a0566b", "accent": "#d4a5a5", "bed": "#c97b8f", "rug": "#8f4a5a", "lino": "#e9dcd2", "carpet": "#c9a9a9"},
	{"id": "navy", "paint": "#34465e", "paint2": "#c8d1dc", "sofa": "#c9b79c", "accent": "#d9a441", "bed": "#34465e", "rug": "#c9b79c", "lino": "#9aa5b1", "carpet": "#5a6a80", "floor": "#5a4636"},
	{"id": "teal", "paint": "#7fb5b0", "paint2": "#f0e6c8", "sofa": "#e07a3f", "accent": "#2a7f7a", "bed": "#e07a3f", "rug": "#2a5f6a", "lino": "#cfe0dc", "carpet": ""},
	{"id": "lilac", "paint": "#cdbfe0", "paint2": "#efe6f5", "sofa": "#6a5a8f", "accent": "#f0c05a", "bed": "#8f7ab8", "rug": "#5a4a7a", "lino": "#dcd6e6", "carpet": "#a99ac0", "floor": "#c9b79c"},
	{"id": "cabin", "paint": "#a87c50", "paint2": "#c9a877", "sofa": "#7b2d26", "accent": "#2f5a3d", "bed": "#7b2d26", "rug": "#3a2a20", "lino": "#8a6a48", "carpet": "", "floor": "#8a5a36",
		"wood": "#8a5a36", "wood_d": "#4a2f1f", "paint_kind": 3},
	{"id": "lemon", "paint": "#f3e7a0", "paint2": "#fdf6d8", "sofa": "#4f8a5a", "accent": "#e86a5a", "bed": "#f0a060", "rug": "#4f8a5a", "lino": "#f0ead0", "carpet": "#c9d6a0"},
]

const LAYOUTS := ["wing_l", "wing_r", "back", "open", "wing_l+den", "wing_r+den", "back+den", "open"]

## One line about the household, for the toast on flying in.
const WHO := {"retiree": "A retired couple, their recliners and their jigsaw.", "family": "A young family: mind the toys.",
	"fisherman": "A fisherman lives here. The big one did not get away.", "logger": "A logger's place: wood stove, wood pile, chainsaw on the table.",
	"artist": "An artist's house. Wet paint, probably.", "gamer": "A gamer's den. Do not unplug anything.",
	"hoarder": "Somebody here never throws anything away.", "cat_lady": "Cats. So many cats.",
	"musician": "A musician lives here: the neighbours know.", "gardener": "A gardener's jungle of a house.",
	"ham_radio": "A ham-radio operator's shack. CQ, CQ...", "hunter": "A hunter's house. The walls are watching.",
	"baker": "A baker's kitchen: it smells of pie.", "teen_den": "A teenager's den. Enter at your own risk.",
	"bookworm": "A bookworm's house: books on every wall.", "fitness": "A home gym with a house round it.",
	"quilter": "A quilter lives here. Everything is cosy.", "tinkerer": "A tinkerer's house: there is an engine in the living room.",
	"birder": "A bird lover's house. They are all looking at you.", "astronomer": "A stargazer's house.",
	"winemaker": "A home winemaker. Umpqua Valley's finest, by the carboy.", "prepper": "Ready for anything: mostly with canned beans.",
	"sports_fan": "A sports fan's house. It is always game day.", "christmas": "It is Christmas here all year round.",
	"rockhound": "A rockhound's house: every rock has a label.", "outdoors": "Kayak on the wall, tent in the living room.",
	"minimalist": "A minimalist's house. That is all of it.", "gnome_collector": "The gnome collector's house. They outnumber you.",
	"fpv_pilot": "A fellow pilot lives here!", "beekeeper": "A beekeeper's house: honey on every shelf."}


## Who lives here and how the house is laid out: {"arch" (ARCH index),
## "layout" (LAYOUTS index), "pal" (PALETTES index), "kitchen" (0 back
## wall, 1 side wall), "seed"}. Deterministic per lot id.
static func profile(lot_id: String) -> Dictionary:
	var r = RandomNumberGenerator.new()
	r.seed = absi(hash("home:" + lot_id)) * 2 + 1
	return {"arch": r.randi() % ARCH.size(), "layout": r.randi() % LAYOUTS.size(), "pal": r.randi() % PALETTES.size(),
		"kitchen": r.randi() % 2, "seed": r.randi()}


## The floor plan this profile gets in a w x d house: [name, rooms...] with
## rooms as {"kind", "rect", ...}. Pure geometry (also used by the tests).
static func plan_rooms(prof: Dictionary, sh: Dictionary) -> Dictionary:
	var w: float = sh.w
	var d: float = sh.d
	var xi0 = -w * 0.5 + 0.2
	var xi1 = w * 0.5 - 0.2
	var zi0 = -d * 0.5 + 0.2
	var zi1 = d * 0.5 - 0.2
	var door_x = float(sh.door[0])
	var dw = float(sh.door[1])
	var two = float(sh.upper) > 0.0
	var name: String = LAYOUTS[int(prof.layout)]
	var den = name.ends_with("+den")
	var kind = name.get_slice("+", 0)
	var out = {"name": "open", "public": Rect2(xi0, zi0, xi1 - xi0, zi1 - zi0), "private": [], "walls": []}
	if two:
		# Two storeys: bedrooms are upstairs; downstairs a den wing or open plan.
		if kind == "back" or kind == "wing_r":
			kind = "wing_l" if den else "open"
		den = kind == "wing_l"
	var px = 0.0
	if kind == "wing_l" or kind == "wing_r":
		var sgn = -1.0 if kind == "wing_l" else 1.0
		var pw = clampf(w * 0.36, 2.9, 4.8)
		px = (xi0 + pw) if sgn < 0.0 else (xi1 - pw)
		# The front door opens into the public side.
		var lim = door_x + sgn * (dw * 0.5 + 0.75)
		if (sgn < 0.0 and px > lim) or (sgn > 0.0 and px < lim):
			px = lim
		var got = (px - xi0) if sgn < 0.0 else (xi1 - px)
		if w < 7.6 or got < 2.6 or (w - 0.4 - got) < 3.2:
			# Try the other side before giving up on a wing.
			sgn = -sgn
			px = (xi0 + pw) if sgn < 0.0 else (xi1 - pw)
			lim = door_x + sgn * (dw * 0.5 + 0.75)
			if (sgn < 0.0 and px > lim) or (sgn > 0.0 and px < lim):
				px = lim
			got = (px - xi0) if sgn < 0.0 else (xi1 - px)
			if two or w < 7.6 or got < 2.6 or (w - 0.4 - got) < 3.2:
				kind = "back"
			else:
				kind = "wing_l" if sgn < 0.0 else "wing_r"
		if kind != "back":
			var priv = Rect2(xi0, zi0, px - 0.06 - xi0, zi1 - zi0) if sgn < 0.0 else Rect2(px + 0.06, zi0, xi1 - px - 0.06, zi1 - zi0)
			out.public = Rect2(px + 0.06, zi0, xi1 - px - 0.06, zi1 - zi0) if sgn < 0.0 else Rect2(xi0, zi0, px - 0.06 - xi0, zi1 - zi0)
			out.name = kind
			var side = "e" if sgn < 0.0 else "w"       # the private rooms' wall with the doorway
			if den and priv.size.y >= 6.0 and not two:
				var pz = priv.get_center().y + (0.3 if int(prof.seed) % 2 == 0 else -0.3)
				var back = Rect2(priv.position.x, priv.position.y, priv.size.x, pz - 0.06 - priv.position.y)
				var front = Rect2(priv.position.x, pz + 0.06, priv.size.x, priv.end.y - pz - 0.06)
				var bed_back = int(prof.seed) % 4 < 2
				out.private = [{"kind": "bed" if bed_back else "den", "rect": back, "door": [side, back.get_center().y]},
					{"kind": "den" if bed_back else "bed", "rect": front, "door": [side, front.get_center().y]}]
				out.walls = [["z", px, zi0, zi1, [back.get_center().y, front.get_center().y]], ["x", pz, priv.position.x, priv.end.x, []]]
				out.name = kind + "+den"
			else:
				var dz = clampf(priv.get_center().y + (0.9 if int(prof.seed) % 2 == 0 else -0.9), zi0 + 0.8, zi1 - 0.8)
				out.private = [{"kind": "den" if two else "bed", "rect": priv, "door": [side, dz]}]
				out.walls = [["z", px, zi0, zi1, [dz]]]
	if kind == "back" and not two:
		var pd = clampf(d * 0.4, 2.9, 4.2)
		if d >= 7.4 and w >= 5.0:
			var pz = zi0 + pd
			var priv = Rect2(xi0, zi0, xi1 - xi0, pz - 0.06 - zi0)
			out.public = Rect2(xi0, pz + 0.06, xi1 - xi0, zi1 - pz - 0.06)
			out.name = "back"
			if den and priv.size.x >= 6.4:
				var pxx = priv.get_center().x + (0.4 if int(prof.seed) % 2 == 0 else -0.4)
				var left = Rect2(priv.position.x, priv.position.y, pxx - 0.06 - priv.position.x, priv.size.y)
				var right = Rect2(pxx + 0.06, priv.position.y, priv.end.x - pxx - 0.06, priv.size.y)
				var bed_left = int(prof.seed) % 4 < 2
				out.private = [{"kind": "bed" if bed_left else "den", "rect": left, "door": ["s", left.get_center().x]},
					{"kind": "den" if bed_left else "bed", "rect": right, "door": ["s", right.get_center().x]}]
				out.walls = [["x", pz, xi0, xi1, [left.get_center().x, right.get_center().x]], ["z", pxx, priv.position.y, priv.end.y, []]]
				out.name = "back+den"
			else:
				var dx = clampf(priv.get_center().x + (1.2 if int(prof.seed) % 2 == 0 else -1.2), xi0 + 0.8, xi1 - 0.8)
				out.private = [{"kind": "bed", "rect": priv, "door": ["s", dx]}]
				out.walls = [["x", pz, xi0, xi1, [dx]]]
	if two:
		out.name = "2f:" + out.name
	return out


## A short name for archetype + floor plan (the uniqueness metric).
static func signature(lot_id: String, sh: Dictionary) -> String:
	var p = profile(lot_id)
	return "%s/%s" % [ARCH[int(p.arch)].id, plan_rooms(p, sh).name]


static func _exterior_blocks(room, sh: Dictionary) -> void:
	var w: float = sh.w
	var d: float = sh.d
	var holes: Dictionary = sh.holes
	var map = []
	if room.r.position.x <= -w * 0.5 + 0.21:
		map.append(["w", holes.left])
	if room.r.end.x >= w * 0.5 - 0.21:
		map.append(["e", holes.right])
	if room.r.position.y <= -d * 0.5 + 0.21:
		map.append(["n", holes.back])
	if room.r.end.y >= d * 0.5 - 0.21:
		map.append(["s", holes.front])
	for m in map:
		var sp: Vector2 = room.span(m[0])
		for hh in m[1]:
			if float(hh[3]) <= room.y + 0.05 or float(hh[2]) >= room.y + room.h:
				continue
			if float(hh[1]) > sp.x and float(hh[0]) < sp.y:
				room.block(m[0], float(hh[0]) - 0.08, float(hh[1]) + 0.08, maxf(float(hh[2]) - room.y, 0.0))


## Keep the way through a doorway clear, in the room on side `side` of it.
static func _doorway(room, side: String, a: float) -> void:
	room.block(side, a - 0.5, a + 0.5, 0.0)
	match side:
		"n":
			room.keep(Rect2(a - 0.5, room.r.position.y, 1.0, 0.9))
		"s":
			room.keep(Rect2(a - 0.5, room.r.end.y - 0.9, 1.0, 0.9))
		"w":
			room.keep(Rect2(room.r.position.x, a - 0.5, 0.9, 1.0))
		"e":
			room.keep(Rect2(room.r.end.x - 0.9, a - 0.5, 0.9, 1.0))


const OPP := {"n": "s", "s": "n", "w": "e", "e": "w"}


## Paint on the inside of the outer walls (the shell's own inner faces are
## the siding colour) and floor coverings.
static func _liner(x, sh: Dictionary, y0: float, y1: float, col: Color) -> void:
	var w: float = sh.w
	var d: float = sh.d
	var holes: Dictionary = sh.holes
	var g = func(list: Array) -> Array:
		var o = []
		for hh in list:
			o.append([float(hh[0]) - 0.02, float(hh[1]) + 0.02, float(hh[2]) - 0.02, float(hh[3]) + 0.02])
		return o
	x.wall_x(d * 0.5 - 0.207, -w * 0.5 + 0.2, w * 0.5 - 0.2, y0, y1, 0.014, g.call(holes.front), col, false)
	x.wall_x(-d * 0.5 + 0.207, -w * 0.5 + 0.2, w * 0.5 - 0.2, y0, y1, 0.014, g.call(holes.back), col, false)
	x.wall_z(-w * 0.5 + 0.207, -d * 0.5 + 0.2, d * 0.5 - 0.2, y0, y1, 0.014, g.call(holes.left), col, false)
	x.wall_z(w * 0.5 - 0.207, -d * 0.5 + 0.2, d * 0.5 - 0.2, y0, y1, 0.014, g.call(holes.right), col, false)


static func _floor(x, r: Rect2, y: float, col: Color, lift := 0.0) -> void:
	x.cube(r.position.x, r.end.x, y + 0.02, y + 0.032 + lift, r.position.y, r.end.y, col, false)


## The kitchen: a counter run with a sink and a cooker against `side`,
## wall cabinets where there is no window, a fridge, things on the counter.
static func _kitchen(room, sides: Array, pal: Dictionary, r: RandomNumberGenerator, info: Dictionary) -> bool:
	var res = {}
	var len = 0.0
	for want in [3.4, 2.8, 2.2, 1.6]:
		for s in sides:
			var sp: Vector2 = room.span(s)
			if sp.y - sp.x < want + 0.3:
				continue
			res = room.put([s], want, 0.66, 0.9, {"corner": true})
			if not res.is_empty():
				len = want
				break
		if not res.is_empty():
			break
	if res.is_empty():
		return false
	var px = res.x
	var W = len * 0.5
	info["kitchen_rect"] = res.rect
	var cab = RK.K(px, ["#f0efe9", "#dfe6d8", "#c9b99a", "#8fa3ad", "#e6d5b8", "#6e8f7a"][r.randi() % 6], RK.K_PAINTED_WOOD)
	px.cube(-W, W, 0.0, 0.88, 0.0, 0.62, cab)
	px.cube(-W, W, 0.88, 0.92, 0.0, 0.65, pal.tile)
	RK.solid(px, len, 0.92, 0.65)
	for k in int(len / 0.6):
		px.cube(-W + 0.05 + k * 0.6, -W + 0.55 + k * 0.6, 0.1, 0.8, 0.62, 0.63, cab.darkened(0.08))
		px.cube(-W + 0.27 + k * 0.6, -W + 0.33 + k * 0.6, 0.66, 0.69, 0.63, 0.65, pal.metal)
	# Cooker at one end, sink in the middle.
	var sx = W - 0.38
	px.cube(sx - 0.33, sx + 0.33, 0.0, 0.93, 0.0, 0.655, pal.steel)
	px.cube(sx - 0.3, sx + 0.3, 0.93, 0.935, 0.03, 0.6, pal.dark)
	px.cube(sx - 0.28, sx + 0.28, 0.25, 0.7, 0.655, 0.662, pal.dark)
	px.cube(-0.3, 0.25, 0.9, 0.925, 0.12, 0.5, pal.metal)
	px.cube(-0.05, 0.0, 0.92, 1.12, 0.06, 0.1, pal.metal)
	# Wall cabinets where no window is in the way.
	var a = float(res.a)
	for seg in [[-W, -W + 1.2], [W - 1.2, W]]:
		var lo = a + seg[0]
		var hi = a + seg[1]
		if res.side in ["s", "w"]:      # these frames run backwards along the wall
			lo = a - seg[1]
			hi = a - seg[0]
		if room.wall_clear(res.side, lo, hi, 2.2):
			px.cube(seg[0], seg[1], 1.45, 2.15, 0.0, 0.36, cab)
			RK.solid(px, 1.2, 0.7, 0.36, 1.45, 0.0, (seg[0] + seg[1]) * 0.5)
	Breakable.counter(px, Vector3(-W + 0.25, 0.92, 0.36), Vector3(W - 0.85, 0.92, 0.36), r.randi())
	var fr = RK.place(room, "fridge", [res.side] + sides, pal, {"a": a + len, "color": ["#e4e8ea", "#c9ced2", "#f3ead2", "#2f3136", "#9fc5c0"][r.randi() % 5]})
	if not fr.is_empty():
		info["fridge_top"] = (fr.xf as Transform3D) * Vector3(0, 1.85, 0.36)
	return true


static func _picture(room, r: RandomNumberGenerator) -> Dictionary:
	var res = room.put("any", 0.62, 0.06, 1.85, {"flat": true, "from": 1.25})
	if not res.is_empty():
		Breakable.picture(res.x, Vector3(0, 1.55, 0), 0.0, r.randi())
	return res


static func _sig_item(room, it: Array, pal: Dictionary, r: RandomNumberGenerator) -> bool:
	var name: String = it[0]
	if name == "cat":
		var res = room.put_floor(0.4, 0.5, 0.35, {"gap": 0.1, "wall": 0.2})
		if res.is_empty():
			return false
		RK.cat(res.x, Vector3(0, 0, 0.25), r.randf() * TAU, Color.from_hsv(0.07, r.randf_range(0.0, 0.7), r.randf_range(0.15, 0.95)), r.randf() < 0.4)
		return true
	if name == "gnome":
		var res = room.put_floor(0.3, 0.3, 0.45, {"gap": 0.08, "wall": 0.15})
		if res.is_empty():
			return false
		RK.gnome(res.x, Vector3(0, 0, 0.15), r.randf() * TAU, Color(RK.FILLS.gnomes.cols[r.randi() % 4]), r.randf_range(1.0, 1.6))
		return true
	var where = "floor" if it[1] == "floor" else "any"
	var o = {}
	if name in ["box_stack", "paper_stack", "book_pile", "pizza_stack", "toys", "laundry", "presents", "tackle", "gate_set", "skateboard"]:
		o = {"gap": 0.22, "wall": 0.25}
	if name == "xmas_tree":
		o = {"corner": true}
	return not RK.place(room, name, where, pal, o).is_empty()


## Furnish one house. x: XB in the house frame (collides by default). sh:
## the shell from house_kit._open_walls. Returns {"arch", "layout", "pal",
## "lights": [Vector3], "stash": {} or {"pos", "spot", "picture" (breakable
## item index or -1)}, "oneoff": {} or the trigger (town_finds.gd)}.
static func furnish(x, plan: Dictionary, sh: Dictionary, finds: Dictionary) -> Dictionary:
	var lot = str(plan.lot)
	var prof = profile(lot)
	var arch: Dictionary = ARCH[int(prof.arch)]
	var pdef: Dictionary = PALETTES[int(prof.pal)].duplicate()
	pdef["fill"] = arch.get("fill", "boxes")
	var w: float = sh.w
	var d: float = sh.d
	var eave: float = sh.eave
	var upper = float(sh.upper)
	var two = upper > 0.0
	var H = (upper - 0.02) if two else (eave - 0.14)
	var r = RandomNumberGenerator.new()
	r.seed = int(prof.seed)
	var ix = x.at(Transform3D.IDENTITY)
	ix.collide_default = false
	var pal = RK.palette(ix, pdef)
	if pdef.has("paint_kind"):
		pal.paint = RK.K(ix, pdef.paint, int(pdef.paint_kind))
	var info = {"arch": arch.id, "pal": pdef.id, "lights": [], "stash": {}, "oneoff": {}}
	var lay = plan_rooms(prof, sh)
	info["layout"] = lay.name
	# --- Paint, partitions, floors -----------------------------------------------------
	_liner(ix, sh, 0.02, H, pal.paint)
	for wl in lay.walls:
		var hs = []
		for c in wl[4]:
			hs.append([float(c) - 0.45, float(c) + 0.45, 0.0, 2.05])
		if wl[0] == "z":
			x.wall_z(wl[1], wl[2], wl[3], 0.0, H, 0.12, hs, pal.paint2, true)
		else:
			x.wall_x(wl[1], wl[2], wl[3], 0.0, H, 0.12, hs, pal.paint2, true)
	var rooms = []
	if str(pdef.get("floor", "")) != "":
		_floor(ix, lay.public, 0.0, RK.K(ix, pdef.floor, RK.K_PLANKS))
	var pub = RK.Room.new(ix, lay.public, 0.0, H, r, "living")
	_exterior_blocks(pub, sh)
	# The front door: its swing and the way in stay clear.
	var door_x = float(sh.door[0])
	var dw = float(sh.door[1])
	pub.block("s", door_x - dw * 0.5 - 0.15, door_x + dw * 0.5 + 0.15, 0.0)
	pub.keep(Rect2(door_x - dw * 0.5 - 0.25, pub.r.end.y - 1.7, dw + 0.5, 1.7))
	var den = null
	var bed = null
	for pr in lay.private:
		var rm = RK.Room.new(ix, pr.rect, 0.0, H, r, pr.kind)
		_exterior_blocks(rm, sh)
		_doorway(rm, pr.door[0], float(pr.door[1]))
		_doorway(pub, OPP[pr.door[0]], float(pr.door[1]))
		if pr.kind == "den":
			den = rm
		else:
			bed = rm
			if str(pdef.carpet) != "":
				_floor(ix, pr.rect, 0.0, RK.K(ix, pdef.carpet, RK.K_FABRIC))
		rooms.append(rm)
	var up = null
	if two:
		# Stairs along the +x wall (house_kit._stairwell): keep them and the
		# landing clear, downstairs and up.
		var st = [w * 0.5 - 1.2, w * 0.5 - 0.2, -d * 0.5 + 0.6, d * 0.5 - 1.4]
		var host = pub
		if not host.r.intersects(Rect2(st[0], st[2], 1.0, st[3] - st[2])):
			host = null
		if host != null:
			host.keep(Rect2(st[0] - 0.55, st[2] - 0.4, 1.55, st[3] - st[2] + 1.4).intersection(host.r))
			host.block("e", st[2] - 0.4, st[3] + 1.0, 0.0)
		var uy = upper + 0.15
		up = RK.Room.new(ix, Rect2(-w * 0.5 + 0.2, -d * 0.5 + 0.2, w - 0.4, d - 0.4), uy, eave - 0.14 - uy, r, "bed")
		_exterior_blocks(up, sh)
		up.keep(Rect2(st[0] - 0.7, st[2] - 0.4, 1.7, st[3] - st[2] + 1.0).intersection(up.r))
		up.block("e", st[2] - 0.4, st[3] + 0.6, 0.0)
		_liner(ix, sh, uy, eave - 0.14, pal.paint2)
		if str(pdef.carpet) != "":
			ix.slab(uy + 0.001, uy + 0.012, -w * 0.5 + 0.2, st[0], -d * 0.5 + 0.2, d * 0.5 - 0.2, [], RK.K(ix, pdef.carpet, RK.K_FABRIC), false)
		bed = up
		rooms.append(up)
	rooms.append(pub)
	# --- Kitchen (public room) ----------------------------------------------------------
	var ksides: Array = ["n", "w", "e"]
	if int(prof.kitchen) == 1:
		ksides = ["e", "w", "n"] if lay.name.begins_with("wing_l") or r.randf() < 0.5 else ["w", "e", "n"]
	if lay.name.begins_with("back") and not two:
		ksides = ["w", "e", "n"] if int(prof.kitchen) == 0 else ["e", "w", "n"]
	var has_kitchen = _kitchen(pub, ksides, pal, r, info)
	if has_kitchen and str(pdef.lino) != "":
		var kr: Rect2 = info.kitchen_rect
		if kr.size.x > 0.0:
			_floor(ix, kr.grow(1.2).intersection(pub.r), 0.0, RK.K(ix, pdef.lino, RK.K_TILE), 0.004)
	# --- A one-off secret takes its place before the furniture --------------------------
	var feature = den if den != null else pub
	if finds.get("oneoff") is Dictionary and not (finds.oneoff as Dictionary).is_empty():
		var attic_y = eave if str(sh.kit) in ["cape", "farm"] else -1.0
		ix.b.no_pieces = true        # (a secret's furniture never breaks)
		info.oneoff = Finds.build_oneoff(str(finds.oneoff.id), {"x": ix, "xs": x, "room": feature, "pub": pub, "bed": bed, "rng": r, "pal": pal,
			"w": w, "d": d, "attic_y": attic_y, "kit": str(sh.kit), "info": info})
		ix.b.no_pieces = false
		info.oneoff["room"] = feature.center()       # (the middle of its room: where to look from)
	# --- Living room -----------------------------------------------------------------------
	var living: Array = arch.get("living", ["sofa", "tv", "coffee"])
	var sofa = {}
	for name in living:
		if name == "coffee":
			continue
		if name in ["tv", "console_tv", "big_tv"] and not sofa.is_empty():
			var got = RK.place(pub, name, [OPP[sofa.side]], pal, {"a": float(sofa.a)})
			if got.is_empty():
				RK.place(pub, name, "any", pal)
			continue
		var w2 = minf(float(RK.SIZES[name][0]), maxf(pub.r.size.x, pub.r.size.y) - 1.4)
		var got = RK.place(pub, name, "any", pal, {"w": w2} if name == "sofa" and w2 < 2.0 and w2 >= 1.3 else {})
		if sofa.is_empty() and not got.is_empty():
			sofa = got
	if "coffee" in living and not sofa.is_empty():
		# In front of the sofa, on a rug.
		var c2: Vector3 = (sofa.xf as Transform3D) * Vector3(0, 0, 1.55)
		var got = pub.put_floor(1.0, 0.55, 0.42, {"near": Vector2(c2.x, c2.z), "gap": 0.2})
		if not got.is_empty():
			RK.prop("coffee", got.x, r, pal)
			var rc: Rect2 = (got.rect as Rect2).grow(0.55).intersection(pub.r.grow(-0.1))
			ix.cube(rc.position.x, rc.end.x, 0.033, 0.045, rc.position.y, rc.end.y, pal.rug, false)
	if has_kitchen and not arch.get("bare", false):
		RK.place(pub, "dining", "floor", pal, {"gap": 0.35})
	# --- Bedroom(s) -------------------------------------------------------------------------
	var bed_xf = null
	if bed != null:
		var bname: String = arch.get("bed", "bed")
		var got = RK.place(bed, bname, "any", pal, {"corner": bname != "bed"})
		if got.is_empty():
			got = RK.place(bed, "single_bed", "any", pal)
		if not got.is_empty() and bname != "futon":
			bed_xf = got.xf
		if arch.has("bed2"):
			RK.place(bed, arch.bed2, "any", pal, {"corner": true})
		if not arch.get("bare", false):
			RK.place(bed, "nightstand", "any", pal, {"a": float(got.get("a", 0.0)) + 1.1} if not got.is_empty() else {})
			RK.place(bed, "dresser", "any", pal)
			RK.place(bed, "wardrobe", "any", pal)
	elif not two:
		# Open plan: the bed stands in a corner of the one room.
		var bname: String = arch.get("bed", "bed")
		var got = RK.place(pub, bname if bname != "bunk" else "single_bed", ["n", "w", "e"], pal, {"corner": true})
		if not got.is_empty() and bname != "futon":
			bed_xf = got.xf
	# --- The household's own things ------------------------------------------------------
	var order = [feature]
	for rm in rooms:
		if rm != feature:
			order.append(rm)
	if den == null:
		order.reverse()
		order.erase(pub)
		order.push_front(pub)
	var placed = 0
	for it in arch.sig:
		for k in int(it[2]):
			for rm in order:
				if _sig_item(rm, it, pal, r):
					placed += 1
					break
	info["sig_placed"] = placed
	# --- Fillers: pictures, plants, lamps, a shelf of their things ------------------
	if not arch.get("bare", false):
		for rm in rooms:
			var area = rm.r.get_area()
			var n = clampi(int(area / 6.0), 1, 7) + int(arch.get("clutter", 0))
			var pool = ["plant", "floor_lamp", "shelf", "armchair", "bookcase", "plant", "box_stack", "dresser", "loveseat", "desk"]
			for k in n:
				RK.place(rm, pool[r.randi() % pool.size()], "any", pal)
			for k in clampi(int(area / 8.0), 1, 4):
				_picture(rm, r)
	# --- Lights ---------------------------------------------------------------------------------
	for rm in rooms:
		var c = rm.center()
		ix.glow(c.x - 0.18, c.x + 0.18, rm.y + rm.h - 0.1, rm.y + rm.h, c.z - 0.18, c.z + 0.18, pal.glow, "lamp")
		info.lights.append(Vector3(c.x, rm.y + rm.h - 0.5, c.z))
	# --- The stash ----------------------------------------------------------------------------
	if finds.get("stash") is Dictionary and not (finds.stash as Dictionary).is_empty():
		info.stash = _stash_spot(str(finds.stash.type), rooms, feature, bed_xf, sh, info, ix, pal, r)
	# Furniture a find stands on or in does not break (it stays reachable).
	Furniture.keep(ix.b, [info.stash.get("pos"), info.oneoff.get("pos")])
	return info


## Where this house's stash is: a jar on a shelf, a tin under the bed or
## the stairs, a wall safe behind a (breakable) picture, a box in the attic.
static func _stash_spot(type: String, rooms: Array, feature, bed_xf, sh: Dictionary, info: Dictionary, ix, pal: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var w: float = sh.w
	var d: float = sh.d
	var eave: float = sh.eave
	if type == "attic" and str(sh.kit) in ["cape", "farm"]:
		# Through a gable window (break the pane): the far end from the cape's chimney.
		var p = Vector3(-w * 0.5 + 1.7, eave + 0.02, 0.5)
		ix.cube(p.x - 0.3, p.x + 0.3, eave, eave + 0.3, p.z - 0.22, p.z + 0.22, pal.card, false)
		ix.cube(p.x + 0.5, p.x + 0.9, eave, eave + 0.45, p.z - 0.6, p.z - 0.2, pal.card, false)
		return {"pos": p + Vector3(0, 0.42, 0), "spot": "attic", "picture": -1}
	if type == "safe" or type == "attic":
		for rm in [feature] + rooms:
			var res = rm.put("any", 0.62, 0.06, 1.85, {"flat": true, "from": 1.25})
			if res.is_empty():
				continue
			var px = res.x
			Breakable.picture(px, Vector3(0, 1.55, 0), 0.0, r.randi())
			var set = ix.b.target.get_node_or_null("breakables")
			var idx = (set.items.size() - 1) if set != null else -1
			px.cube(-0.2, 0.2, 1.38, 1.72, 0.0, 0.022, pal.steel, false)
			px.cube(-0.04, 0.04, 1.51, 1.59, 0.022, 0.03, pal.gold, false)
			return {"pos": (res.xf as Transform3D) * Vector3(0, 1.55, 0.16), "spot": "safe", "picture": idx, "set": set}
	if type == "jar":
		var best = null
		for rm in [feature] + rooms:
			for t in rm.tops:
				if (t[0] as Vector3).y < rm.y + rm.h - 0.35:
					best = t[0]
					break
			if best != null:
				break
		if best == null and info.has("fridge_top"):
			best = info.fridge_top
		if best != null:
			return {"pos": (best as Vector3) + Vector3(0, 0.1, 0), "spot": "jar", "picture": -1}
	# A tin: under the stairs of a two-storey house, else under the bed.
	if float(sh.upper) > 0.0:
		return {"pos": Vector3(w * 0.5 - 0.7, 0.14, -d * 0.5 + 1.05), "spot": "stairs", "picture": -1}
	if bed_xf != null:
		return {"pos": (bed_xf as Transform3D) * Vector3(0, 0.14, 1.1), "spot": "bed", "picture": -1}
	# On the floor against a wall of the main room, where nothing stands.
	var spot = feature.put(["n", "w", "e", "s"], 0.5, 0.5, 0.3, {"corner": true})
	if not spot.is_empty():
		var fc: Vector2 = (spot.rect as Rect2).get_center()
		return {"pos": Vector3(fc.x, feature.y + 0.14, fc.y), "spot": "corner", "picture": -1}
	var c = (feature.center() as Vector3)
	return {"pos": Vector3(c.x, 0.14, feature.r.position.y + 0.3), "spot": "corner", "picture": -1}
