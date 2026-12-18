extends RefCounted
## Room packer and prop library for Sutherlin's streamed interiors (homes:
## home_kit.gd, shops: shop_kit.gd, one-off secrets: town_finds.gd).
##
## A Room is a floor rectangle with four walls ("n" = -z, "s" = +z, "w" = -x,
## "e" = +x). Things are placed against a wall (put) or free on the floor
## (put_floor); the room remembers what is taken, where the doors and
## windows are (nothing tall goes in front of a window: the drone flies in
## through them) and which strips must stay clear (door swings, doorways).
##
## Props draw into an XB (features/town/xb.gd) whose origin is on the floor
## at the wall, +z into the room, x along the wall: x in -w/2 .. w/2,
## z in 0 .. d. Boxes only, all baked into the interior's one merged mesh
## (features/indoor/builder.gd); a prop collides through one coarse box.
## Worker-thread safe (no scene tree, no shared state but const data).

const Breakable = preload("res://features/wanted/breakable.gd")
const Furniture = preload("res://features/wanted/furniture.gd")

# Builder material kinds (features/indoor/builder.gd).
const K_PLAIN = 0
const K_WOOD = 2
const K_PLANKS = 3
const K_METAL = 6
const K_CARDBOARD = 9
const K_PAINTED_METAL = 11
const K_BRICK = 12
const K_PLASTER = 14
const K_TILE = 16
const K_FABRIC = 17
const K_PAINTED_WOOD = 18

## name: [width, depth, height, collision height (0 none)]
const SIZES := {
	"sofa": [2.0, 0.9, 0.9, 0.6], "loveseat": [1.4, 0.85, 0.85, 0.6], "armchair": [0.85, 0.85, 0.95, 0.6],
	"recliner": [0.9, 1.25, 1.0, 0.6], "coffee": [1.0, 0.55, 0.42, 0.42], "tv": [1.3, 0.45, 1.2, 0.5],
	"console_tv": [0.95, 0.55, 0.9, 0.9], "big_tv": [2.1, 0.3, 1.75, 0.55], "bookcase": [1.0, 0.32, 1.9, 1.9],
	"shelf": [1.1, 0.4, 1.8, 1.8], "dresser": [1.1, 0.5, 0.85, 0.85], "nightstand": [0.45, 0.4, 0.55, 0.55],
	"bed": [1.6, 2.05, 0.7, -1], "single_bed": [1.0, 2.0, 0.65, -1], "bunk": [1.05, 2.05, 1.75, -1],
	"crib": [0.75, 1.3, 0.95, 0.95], "desk": [1.3, 0.65, 0.78, 0.78], "wardrobe": [1.1, 0.6, 1.95, 1.95],
	"piano": [1.5, 0.65, 1.25, 1.25], "stove": [0.8, 0.75, 2.4, 0.95], "floor_lamp": [0.36, 0.36, 1.6, 0],
	"plant": [0.5, 0.5, 1.25, 0], "fridge": [0.75, 0.72, 1.85, 1.85], "dining": [1.5, 1.0, 0.76, 0.76],
	"clock": [0.5, 0.32, 2.0, 2.0], "china": [1.1, 0.42, 1.9, 1.9], "playpen": [1.2, 1.2, 0.7, 0.7],
	"toy_chest": [0.8, 0.45, 0.5, 0.5], "high_chair": [0.5, 0.55, 1.0, 0], "easel": [0.7, 0.7, 1.75, 0],
	"canvases": [1.1, 0.3, 1.2, 0], "sculpture": [0.6, 0.6, 1.5, 1.5], "paint_table": [1.2, 0.6, 0.8, 0.8],
	"battlestation": [1.8, 0.75, 1.45, 0.76], "game_chair": [0.6, 0.65, 1.25, 0], "beanbag": [0.9, 0.9, 0.55, 0.4],
	"minifridge": [0.5, 0.5, 0.8, 0.8], "pizza_stack": [0.45, 0.45, 0.6, 0], "box_stack": [0.7, 0.6, 1.5, -2],
	"paper_stack": [0.45, 0.4, 1.1, -2], "cat_tree": [0.7, 0.6, 1.85, 1.85], "litter": [0.6, 0.45, 0.2, 0],
	"cat_bowls": [0.7, 0.2, 0.08, 0], "guitar_rack": [1.3, 0.4, 1.15, 0], "amp": [0.65, 0.35, 0.6, 0.6],
	"drums": [1.4, 1.2, 1.1, 0.8], "records": [1.2, 0.08, 2.0, 0], "plant_shelf": [1.2, 0.4, 1.7, 1.7],
	"grow_tray": [1.2, 0.5, 1.0, 0.8], "fern": [0.7, 0.7, 1.1, 0], "radio_desk": [1.7, 0.75, 1.5, 0.76],
	"map_wall": [1.4, 0.06, 2.0, 0], "card_wall": [1.3, 0.05, 2.0, 0], "antlers": [1.2, 0.3, 2.1, 0],
	"gun_cabinet": [0.9, 0.4, 1.9, 1.9], "decoys": [1.2, 0.3, 0.3, 0], "bow_wall": [0.9, 0.08, 2.0, 0],
	"island": [1.5, 0.8, 1.25, 0.9], "pie_rack": [0.7, 0.5, 1.75, 1.75], "flour": [0.7, 0.5, 0.55, 0.5],
	"rod_rack": [1.2, 0.2, 2.1, 0], "fish_mount": [0.9, 0.12, 2.0, 0], "cooler": [0.65, 0.4, 0.42, 0.42],
	"tackle": [0.45, 0.28, 0.3, 0], "waders": [0.6, 0.25, 1.7, 0], "outboard": [0.5, 0.5, 1.2, 1.2],
	"wood_pile": [1.2, 0.45, 1.0, 1.0], "chainsaw_table": [1.2, 0.6, 1.0, 0.76], "axe_wall": [0.7, 0.08, 2.0, 0],
	"read_chair": [0.9, 0.9, 1.6, 0.6], "book_pile": [0.4, 0.35, 0.6, 0], "ladder": [0.5, 0.5, 2.1, 0],
	"treadmill": [0.8, 1.7, 1.3, 0.3], "weights": [1.3, 0.45, 0.9, 0.9], "bench_press": [1.3, 1.5, 1.1, 0.5],
	"punch_bag": [0.4, 0.4, 2.2, 0], "yoga": [0.65, 1.8, 0.02, 0], "mirror": [1.6, 0.05, 2.1, 0],
	"quilt_wall": [1.4, 0.05, 2.1, 0], "sewing": [1.2, 0.55, 1.05, 0.76], "fabric_shelf": [1.1, 0.4, 1.8, 1.8],
	"dress_form": [0.45, 0.45, 1.55, 0], "workbench": [1.6, 0.65, 1.75, 0.9], "tool_chest": [0.75, 0.48, 1.05, 1.05],
	"engine": [0.8, 0.7, 1.0, 1.0], "bird_cage": [0.55, 0.55, 1.7, 1.7], "seed_sacks": [0.8, 0.5, 0.5, 0.5],
	"bird_wall": [1.2, 0.05, 2.0, 0], "telescope": [0.8, 0.8, 1.5, 0], "star_wall": [1.5, 0.05, 2.1, 0],
	"globe": [0.45, 0.45, 1.1, 0], "carboys": [1.2, 0.45, 0.65, 0], "barrels": [1.3, 0.75, 1.4, 1.4],
	"wine_rack": [1.0, 0.35, 1.7, 1.7], "crates": [0.9, 0.6, 0.9, 0.9], "can_shelf": [1.2, 0.4, 1.85, 1.85],
	"water_barrels": [1.2, 0.6, 0.95, 0.95], "cot": [0.75, 1.9, 0.4, 0.4], "jerseys": [1.5, 0.05, 2.1, 0],
	"snack_table": [1.0, 0.5, 0.7, 0.7], "mini_hoop": [0.6, 0.35, 2.2, 0], "xmas_tree": [1.1, 1.1, 2.0, -3],
	"presents": [0.9, 0.7, 0.4, 0], "nutcrackers": [1.2, 0.2, 0.5, 0], "snowman": [0.7, 0.7, 1.5, 1.5],
	"rock_shelf": [1.2, 0.4, 1.8, 1.8], "tumbler": [0.6, 0.45, 0.8, 0.8], "kayak": [3.0, 0.5, 2.1, 0],
	"bike": [1.7, 0.3, 2.0, 0], "tent": [1.6, 1.9, 1.1, 0], "packs": [1.2, 0.35, 0.6, 0],
	"zen_chair": [0.8, 0.8, 0.8, 0.5], "bonsai": [0.5, 0.4, 1.15, 0.8], "one_painting": [1.6, 0.05, 2.0, 0],
	"futon": [1.9, 1.0, 0.35, 0.35], "gnome_shelf": [1.2, 0.35, 1.7, 1.7], "gnome_row": [1.4, 0.3, 0.4, 0],
	"drone_bench": [1.6, 0.65, 1.6, 0.9], "charge_shelf": [0.8, 0.3, 1.3, 1.3], "banner": [1.6, 0.04, 2.1, 0],
	"honey_shelf": [1.1, 0.4, 1.8, 1.8], "bee_suits": [1.0, 0.25, 1.9, 0], "hive_boxes": [0.6, 0.55, 1.2, 1.2],
	"posters": [1.5, 0.03, 2.1, 0], "kid_art": [1.4, 0.03, 1.9, 0], "string_lights": [2.2, 0.05, 2.3, 0],
	"jigsaw": [0.9, 0.9, 0.72, 0.72], "skateboard": [0.8, 0.25, 0.14, 0], "laundry": [0.8, 0.7, 0.35, 0],
	"toys": [1.2, 1.0, 0.25, 0], "stroller": [0.6, 0.9, 1.0, 0], "slide": [0.6, 1.5, 0.9, 0.5],
	# shops
	"gondola": [2.2, 0.8, 1.45, 1.45], "counter": [2.0, 0.65, 1.3, 1.0], "cafe_table": [0.8, 0.8, 0.95, 0.74],
	"booth": [1.5, 1.6, 1.15, 1.0], "bar": [3.0, 0.7, 1.15, 1.1], "back_bar": [2.6, 0.4, 2.1, 2.1],
	"barber_chair": [0.75, 0.9, 1.2, 0.9], "mirror_station": [1.1, 0.4, 2.0, 0.85], "wait_bench": [1.6, 0.5, 0.85, 0.45],
	"teller": [3.0, 0.7, 1.9, 1.1], "office_desk": [1.5, 1.4, 1.2, -1], "file_cabinets": [1.4, 0.5, 1.35, 1.35],
	"pews": [2.4, 0.7, 0.95, 0.5], "pulpit": [1.6, 0.9, 1.6, 1.1], "school_desks": [1.5, 0.9, 0.78, 0.7],
	"chalkboard": [2.2, 0.08, 2.1, 0], "car_lift": [2.4, 4.2, 2.0, -4], "tire_stack": [0.75, 0.75, 1.2, 1.2],
	"tire_wall": [2.0, 0.35, 1.9, 1.9], "po_boxes": [1.8, 0.3, 1.9, 1.9], "washers": [2.1, 0.7, 1.75, 1.75],
	"pizza_oven": [1.5, 1.0, 1.9, 1.9], "display_case": [1.6, 0.6, 1.1, 1.1], "soda_fountain": [0.9, 0.6, 1.8, 1.8],
	"cooler_wall": [2.2, 0.6, 2.0, 2.0], "hotdog": [0.8, 0.5, 1.25, 0.95], "groom_table": [1.1, 0.6, 1.3, 0.85],
	"dog_tub": [1.2, 0.7, 1.0, 1.0], "kennels": [1.6, 0.7, 1.4, 1.4], "arcade": [0.75, 0.8, 1.8, 1.8],
	"clothes_rack": [1.5, 0.5, 1.5, 0], "pegboard": [1.8, 0.08, 2.1, 0], "paint_cans": [0.9, 0.6, 0.75, 0.75],
	"wheelbarrow": [0.7, 1.3, 0.6, 0.5], "sack_pile": [1.2, 0.8, 0.8, 0.8], "hay": [1.1, 0.9, 1.0, 1.0],
	"storage_doors": [3.0, 0.1, 2.3, 0], "vault": [1.6, 0.25, 2.2, 0], "atm": [0.7, 0.5, 1.6, 1.6],
	"flower_buckets": [1.4, 0.5, 0.9, 0], "piano_grand": [1.5, 1.6, 1.0, 1.0], "tv_wall": [2.0, 0.3, 1.9, 0.6],
	"coffin": [2.1, 0.75, 0.95, 0.95], "urns": [1.2, 0.3, 1.5, 1.5], "exam_chair": [0.8, 1.6, 1.1, 0.6],
	"eye_chart": [0.6, 0.04, 2.0, 0], "lease_sign": [1.2, 0.06, 1.8, 0], "ladder_paint": [1.0, 0.8, 1.6, 0],
	"menu_board": [2.0, 0.06, 2.3, 0], "jukebox": [0.8, 0.55, 1.5, 1.5], "pool_table": [2.6, 1.45, 0.85, 0.85],
	"dojo_mat": [2.6, 2.6, 0.04, 0], "sorting": [1.8, 0.6, 1.6, 1.0], "cart": [0.6, 0.95, 1.0, 0],
	"gate_set": [0.9, 0.3, 0.9, 0], "weapons_rack": [1.3, 0.25, 1.9, 0], "spinner_rack": [0.55, 0.55, 1.7, 0],
	"shoe_wall": [1.6, 0.35, 1.9, 1.9], "photo_booth": [1.1, 0.8, 2.0, 2.0], "vacuums": [1.5, 0.45, 1.2, 0],
	"clock_wall": [1.8, 0.1, 2.2, 0], "trophy_case": [1.4, 0.4, 1.9, 1.9], "mounts": [1.4, 0.4, 2.1, 0],
	"dummy": [0.5, 0.5, 1.7, 1.7],
}

## What stands on a shelf, by fill kind: item width / height ranges (m),
## colours, the chance of an empty slot.
const FILLS := {
	"boxes": {"w": [0.16, 0.34], "h": [0.12, 0.3], "cols": ["#b88b56", "#a87a48", "#c69a64", "#8f6a3e"], "skip": 0.15},
	"cans": {"w": [0.09, 0.1], "h": [0.11, 0.12], "cols": ["#c0392b", "#2e86c1", "#f1c40f", "#27ae60", "#e67e22", "#ecf0f1"], "skip": 0.06},
	"books": {"w": [0.03, 0.065], "h": [0.19, 0.29], "cols": ["#7b241c", "#1a5276", "#196f3d", "#b7950b", "#4a235a", "#784212", "#2e4053", "#a04000", "#d5d8dc"], "skip": 0.04},
	"jars": {"w": [0.1, 0.13], "h": [0.13, 0.18], "cols": ["#d68910", "#b9770e", "#a2d9ce", "#7dcea0", "#f5cba7"], "skip": 0.1},
	"toys": {"w": [0.12, 0.26], "h": [0.1, 0.28], "cols": ["#e74c3c", "#3498db", "#f1c40f", "#2ecc71", "#9b59b6", "#ff8c42", "#ff6fb5"], "skip": 0.12},
	"tools": {"w": [0.08, 0.3], "h": [0.06, 0.2], "cols": ["#7d8790", "#c0392b", "#2b2b2b", "#f39c12", "#566573"], "skip": 0.15},
	"yarn": {"w": [0.14, 0.17], "h": [0.12, 0.14], "cols": ["#f5b7b1", "#aed6f1", "#a9dfbf", "#f9e79f", "#d7bde2", "#f0b27a", "#e8daef"], "skip": 0.05},
	"rocks": {"w": [0.1, 0.22], "h": [0.06, 0.16], "cols": ["#7f8c8d", "#95a5a6", "#6e5b4b", "#566573", "#a04000", "#8e7cc3"], "skip": 0.12},
	"gnomes": {"w": [0.14, 0.16], "h": [0.14, 0.16], "cols": ["#2e86c1", "#27ae60", "#8e44ad", "#d35400"], "skip": 0.05},
	"trophies": {"w": [0.12, 0.2], "h": [0.18, 0.36], "cols": ["#d4ac0d", "#f1c40f", "#b7950b", "#c0c0c0"], "skip": 0.15},
	"tapes": {"w": [0.027, 0.03], "h": [0.19, 0.2], "cols": ["#1c1c1c", "#2c3e50", "#7b241c", "#f4f6f7", "#1a5276", "#d4ac0d"], "skip": 0.03},
	"shoes": {"w": [0.22, 0.26], "h": [0.09, 0.14], "cols": ["#5d4037", "#212121", "#b71c1c", "#eceff1", "#1565c0", "#8d6e63"], "skip": 0.08},
	"clothes": {"w": [0.26, 0.32], "h": [0.06, 0.22], "cols": ["#5d6d7e", "#a93226", "#d4ac0d", "#1e8449", "#f4f6f7", "#6c3483", "#2874a6"], "skip": 0.1},
	"groceries": {"w": [0.08, 0.2], "h": [0.1, 0.28], "cols": ["#e74c3c", "#f39c12", "#f7dc6f", "#58d68d", "#5dade2", "#fdfefe", "#af7ac5", "#dc7633"], "skip": 0.05},
	"meds": {"w": [0.05, 0.09], "h": [0.08, 0.14], "cols": ["#fdfefe", "#aed6f1", "#f5b041", "#ec7063", "#abebc6"], "skip": 0.05},
	"parts": {"w": [0.14, 0.3], "h": [0.1, 0.22], "cols": ["#1f3a93", "#f1c40f", "#fdfefe", "#c0392b", "#2b2b2b"], "skip": 0.08},
	"glass": {"w": [0.1, 0.16], "h": [0.12, 0.3], "cols": ["#76d7c4", "#85c1e9", "#f1948a", "#bb8fce", "#f7dc6f", "#82e0aa"], "skip": 0.1},
	"junk": {"w": [0.1, 0.36], "h": [0.08, 0.34], "cols": ["#8d6e63", "#b0bec5", "#c0ca33", "#6d4c41", "#ef9a9a", "#90a4ae", "#ffcc80", "#4e342e"], "skip": 0.1},
	"games": {"w": [0.05, 0.3], "h": [0.2, 0.3], "cols": ["#c0392b", "#1f618d", "#117a65", "#d68910", "#6c3483", "#212f3d"], "skip": 0.06},
	"candy": {"w": [0.12, 0.14], "h": [0.16, 0.2], "cols": ["#ff6fb5", "#7ed6f7", "#ffe066", "#b5f27c", "#ff9a5c", "#c9a0ff"], "skip": 0.03},
	"bags": {"w": [0.28, 0.36], "h": [0.3, 0.42], "cols": ["#1e8449", "#a93226", "#1f618d", "#b9770e", "#273746", "#7d3c98"], "skip": 0.1},
	"feed": {"w": [0.3, 0.42], "h": [0.12, 0.16], "cols": ["#d7c9a3", "#c8b88a", "#b03a2e", "#2e7d32"], "skip": 0.1},
	"honey": {"w": [0.09, 0.11], "h": [0.11, 0.15], "cols": ["#e59c12", "#d68910", "#f5b041", "#b9770e"], "skip": 0.05},
	"bait": {"w": [0.1, 0.22], "h": [0.06, 0.18], "cols": ["#f4f6f7", "#e74c3c", "#27ae60", "#f1c40f", "#2e86c1"], "skip": 0.1},
	"plush": {"w": [0.16, 0.24], "h": [0.16, 0.26], "cols": ["#d7a86e", "#f5cba7", "#f1948a", "#aed6f1", "#f9e79f", "#fdfefe"], "skip": 0.08},
}


# =====================================================================================
# Colours
# =====================================================================================

## A Color registered with the builder as material kind `kind` (the same
## paint in another material is a slightly different Color: see
## house_kit.wall_color).
static func K(x, hex, kind: int) -> Color:
	var c: Color = hex if hex is Color else Color(str(hex))
	c.g = clampf(c.g - kind * 0.0017, 0.0, 1.0)
	x.b.kinds[c] = kind
	return c


## The palette every prop reads: {"wood", "wood_d", "metal", "dark",
## "white", "sofa", "accent", "bed", "rug", "paint", "paint2", "fill"}.
static func palette(x, p: Dictionary) -> Dictionary:
	return {
		"wood": K(x, p.get("wood", "#9a6a43"), K_PLANKS), "wood_d": K(x, p.get("wood_d", "#5b3a29"), K_WOOD),
		"metal": K(x, "#7d8790", K_METAL), "dark": K(x, "#26282c", K_PLAIN), "white": K(x, "#f0efe9", K_PLAIN),
		"steel": K(x, "#c9ced2", K_PAINTED_METAL), "sofa": K(x, p.get("sofa", "#5b6f8f"), K_FABRIC),
		"accent": K(x, p.get("accent", "#c0453a"), K_FABRIC), "bed": K(x, p.get("bed", "#5a7fb0"), K_FABRIC),
		"rug": K(x, p.get("rug", "#a8453c"), K_FABRIC), "paint": K(x, p.get("paint", "#e8e2d4"), K_PLASTER),
		"paint2": K(x, p.get("paint2", "#d4dbe6"), K_PLASTER), "card": K(x, "#b88b56", K_CARDBOARD),
		"green": K(x, "#4f8a3a", K_PLAIN), "green_d": K(x, "#356b2a", K_PLAIN), "pot": K(x, "#b8643c", K_PLAIN),
		"red": K(x, "#c0392b", K_PAINTED_METAL), "gold": K(x, "#d4ac0d", K_METAL), "fill": str(p.get("fill", "boxes")),
		"brick": K(x, "#8a4a3a", K_BRICK), "tile": K(x, "#c9cbc4", K_TILE), "glow": Color(p.get("glow", "#ffe6a8")),
	}


# =====================================================================================
# The room
# =====================================================================================

class Room:
	var x                          # XB, the building's frame, collide_default false
	var r := Rect2()               # floor rectangle (x, z)
	var y := 0.0                   # floor height
	var h := 2.6                   # floor to ceiling
	var rng: RandomNumberGenerator
	var kind := "living"
	var occ: Array = []            # [Rect2, top height, keep-out]
	var blocks := {"n": [], "s": [], "w": [], "e": []}     # [a0, a1, clear above this height]
	var tops: Array = []           # flat tops something small can stand on: [Vector3 (building frame), name]

	func _init(xb, rect: Rect2, floor_y: float, height: float, rand: RandomNumberGenerator, room_kind := "living") -> void:
		x = xb
		r = rect
		y = floor_y
		h = height
		rng = rand
		kind = room_kind

	func block(side: String, a0: float, a1: float, above: float) -> void:
		blocks[side].append([minf(a0, a1), maxf(a0, a1), above])

	## Nothing may stand here (a door swing, the way through a doorway).
	func keep(rect: Rect2) -> void:
		occ.append([rect, 9.0, true])

	func reserve(rect: Rect2, top := 9.0) -> void:
		occ.append([rect, top, false])

	func is_free(rect: Rect2, gap := 0.04, above := 0.0, flat := false) -> bool:
		if not r.grow(0.001).encloses(rect):
			return false
		var g = rect.grow(gap)
		for o in occ:
			if flat and o[2]:
				continue
			if float(o[1]) > above and (o[0] as Rect2).intersects(g):
				return false
		return true

	func span(side: String) -> Vector2:
		if side in ["n", "s"]:
			return Vector2(r.position.x, r.end.x)
		return Vector2(r.position.y, r.end.y)

	func _rect(side: String, a: float, w: float, d: float) -> Rect2:
		match side:
			"n":
				return Rect2(a - w * 0.5, r.position.y, w, d)
			"s":
				return Rect2(a - w * 0.5, r.end.y - d, w, d)
			"w":
				return Rect2(r.position.x, a - w * 0.5, d, w)
		return Rect2(r.end.x - d, a - w * 0.5, d, w)

	## The frame of something against wall `side` at `a` along it: origin on
	## the floor at the wall, +z into the room.
	func frame(side: String, a: float) -> Transform3D:
		match side:
			"n":
				return Transform3D(Basis(), Vector3(a, y, r.position.y))
			"s":
				return Transform3D(Basis(Vector3.UP, PI), Vector3(a, y, r.end.y))
			"w":
				return Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(r.position.x, y, a))
		return Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(r.end.x, y, a))

	func wall_clear(side: String, a0: float, a1: float, top: float, bottom := 0.0) -> bool:
		for b in blocks[side]:
			if a1 > b[0] - 0.05 and a0 < b[1] + 0.05 and top > float(b[2]) + 0.001:
				return false
		return bottom >= 0.0

	## Place a w x d footprint, `hgt` tall, against one of `sides` (tried in
	## order; "any" = all four, shuffled). opts: "a" (preferred position
	## along the wall), "corner" (ends first), "flat" (hangs on the wall from
	## `from` up: only what is taller than `from` is in its way), "gap".
	## Returns {} or {"x": XB in the prop frame, "side", "a", "rect", "xf"}.
	func put(sides, w: float, d: float, hgt: float, opts := {}) -> Dictionary:
		var list: Array = []
		if sides is String:
			if sides == "any":
				list = ["n", "s", "w", "e"]
				for i in range(3, 0, -1):
					var j = rng.randi() % (i + 1)
					var tmp = list[i]
					list[i] = list[j]
					list[j] = tmp
			else:
				list = [sides]
		else:
			list = sides
		var flat = bool(opts.get("flat", false))
		var from = float(opts.get("from", 0.0))
		var gap = float(opts.get("gap", 0.04))
		for side in list:
			var sp = span(side)
			var lo = sp.x + w * 0.5 + 0.06
			var hi = sp.y - w * 0.5 - 0.06
			if hi < lo:
				continue
			var n = int((hi - lo) / 0.25) + 1
			var order: Array = []
			if opts.has("a"):
				var k0 = clampi(roundi((float(opts.a) - lo) / 0.25), 0, n - 1)
				for i in n:
					if k0 - i >= 0:
						order.append(k0 - i)
					if i > 0 and k0 + i < n:
						order.append(k0 + i)
			elif opts.get("corner", false):
				for i in n:
					order.append(i / 2 if i % 2 == 0 else n - 1 - i / 2)
			else:
				var s0 = rng.randi() % n
				for i in n:
					order.append((s0 + i * 7) % n if n % 7 != 0 else (s0 + i) % n)
			for k in order:
				var a = minf(lo + k * 0.25, hi)
				if not wall_clear(side, a - w * 0.5, a + w * 0.5, hgt):
					continue
				var rc = _rect(side, a, w, d)
				if not is_free(rc, gap, from, flat):
					continue
				occ.append([rc, hgt, false])
				if flat:
					blocks[side].append([a - w * 0.5, a + w * 0.5, from])
				var xf = frame(side, a)
				return {"x": x.at(xf), "side": side, "a": a, "rect": rc, "xf": xf}
		return {}

	## Place a free-standing w x d footprint on the floor (turned a quarter
	## at random), at least `wall` from the walls. Returns {} or {"x", "rect",
	## "xf"}: the prop frame's origin is the middle of its back edge.
	func put_floor(w: float, d: float, hgt: float, opts := {}) -> Dictionary:
		var gap = float(opts.get("gap", 0.3))
		var wall = float(opts.get("wall", 0.45))
		for t in int(opts.get("tries", 14)):
			var q = rng.randi() % 4
			var fw = w if q % 2 == 0 else d
			var fd = d if q % 2 == 0 else w
			var ax = r.size.x - fw - wall * 2.0
			var az = r.size.y - fd - wall * 2.0
			if ax < 0.0 or az < 0.0:
				continue
			var c = Vector2(r.position.x + wall + fw * 0.5 + rng.randf() * ax, r.position.y + wall + fd * 0.5 + rng.randf() * az)
			if opts.has("near"):
				var nr: Vector2 = opts.near
				c = c.lerp(Vector2(clampf(nr.x, r.position.x + wall + fw * 0.5, r.end.x - wall - fw * 0.5),
					clampf(nr.y, r.position.y + wall + fd * 0.5, r.end.y - wall - fd * 0.5)), 1.0 - float(t) / 14.0)
			var rc = Rect2(c.x - fw * 0.5, c.y - fd * 0.5, fw, fd)
			if not is_free(rc, gap):
				continue
			occ.append([rc, hgt, false])
			var bs = Basis(Vector3.UP, q * PI * 0.5)
			var xf = Transform3D(bs, Vector3(c.x, y, c.y) - bs * Vector3(0, 0, d * 0.5))
			return {"x": x.at(xf), "rect": rc, "xf": xf}
		return {}

	func center() -> Vector3:
		var c = r.get_center()
		return Vector3(c.x, y, c.y)


# =====================================================================================
# Helpers
# =====================================================================================

## One collision box in the prop frame: w x h x d from height y0, z from z0.
## (Inside a breakable piece of furniture it goes with the piece instead:
## features/wanted/furniture.gd.)
static func solid(px, w: float, h: float, d: float, y0 := 0.0, z0 := 0.0, x0 := 0.0) -> void:
	var body = px.b.body
	if body == null or w <= 0.0 or h <= 0.0 or d <= 0.0:
		return
	var xf = px.base * Transform3D(Basis(), Vector3(x0, y0 + h * 0.5, z0 + d * 0.5))
	if Furniture.add_solid(px.b, xf, Vector3(w, h, d)):
		return
	var cs = CollisionShape3D.new()
	var sh = BoxShape3D.new()
	sh.size = Vector3(w, h, d)
	cs.shape = sh
	cs.transform = xf
	body.add_child(cs)


static func fill_shelf(px, x0: float, x1: float, y: float, z0: float, z1: float, kind: String, r: RandomNumberGenerator) -> void:
	if kind == "none":
		return
	var f: Dictionary = FILLS.get(kind, FILLS.boxes)
	var cx = x0 + 0.02
	var dep = minf(z1 - z0 - 0.03, 0.24)
	while cx < x1 - 0.04:
		var iw = r.randf_range(f.w[0], f.w[1])
		if cx + iw > x1:
			break
		if r.randf() >= float(f.skip):
			var ih = r.randf_range(f.h[0], f.h[1])
			var col = Color(f.cols[r.randi() % f.cols.size()])
			px.cube(cx, cx + iw - 0.012, y, y + ih, z1 - 0.02 - dep, z1 - 0.02, col)
			if kind == "gnomes":
				px.cube(cx + iw * 0.2, cx + iw * 0.8 - 0.012, y + ih, y + ih + 0.1, z1 - 0.02 - dep * 0.7, z1 - 0.02 - dep * 0.3, Color("#c0392b"))
			elif kind == "trophies":
				px.cube(cx + iw * 0.3, cx + iw * 0.7 - 0.012, y + ih, y + ih + 0.08, z1 - 0.02 - dep * 0.65, z1 - 0.02 - dep * 0.35, Color("#f7dc6f"))
			elif kind == "rocks" and r.randf() < 0.18:
				px.glow(cx + iw * 0.3, cx + iw * 0.7, y + ih, y + ih + 0.07, z1 - 0.02 - dep * 0.6, z1 - 0.02 - dep * 0.3, Color("#9be7ff"))
		cx += iw


## An open shelving unit: w wide, d deep, h tall, `levels` shelves filled
## with `fill`; brk: breakable kinds stood on the waist-high shelf instead.
static func shelving(px, w: float, d: float, h: float, levels: int, fill: String, r: RandomNumberGenerator, frame: Color, brk := [], ctx := "home", back := true) -> void:
	var W = w * 0.5
	for sx in [-W, W - 0.04]:
		px.cube(sx, sx + 0.04, 0.0, h, 0.0, d, frame)
	if back:
		px.cube(-W, W, 0.0, h, 0.0, 0.02, frame)
	var mid = clampi(int(round(0.95 / (h / levels))), 1, levels - 1)
	for k in levels:
		var sy = 0.08 + (h - 0.12) * k / levels
		px.cube(-W + 0.04, W - 0.04, sy - 0.03, sy, 0.02, d, frame)
		if not brk.is_empty() and k == mid:
			var n = clampi(int((w - 0.2) / 0.3), 1, 5)
			for i in n:
				var bx = -W + 0.2 + (w - 0.4) * (i + 0.5) / n
				Breakable.add(px, brk[(i + r.randi() % 2) % brk.size()], Transform3D(Basis(Vector3.UP, r.randf() * TAU), Vector3(bx, sy, d * 0.55)),
					{"ctx": ctx, "color": Color(Breakable.CERAMIC[r.randi() % Breakable.CERAMIC.size()])})
		else:
			fill_shelf(px, -W + 0.05, W - 0.05, sy, 0.03, d, fill, r)
	px.cube(-W, W, h - 0.03, h, 0.0, d, frame)


## A chair (by a table or a desk: breaks on its own, not with the table).
static func chair(px, cx: float, cz: float, yaw: float, col: Color, seat := 0.45) -> void:
	var c = px.at(Transform3D(Basis(Vector3.UP, yaw), Vector3(cx, 0, cz)))
	var piece = Furniture.begin(c, "chair", "") if ("piece" in px.b and px.b.piece > 0) else 0
	c.cube(-0.2, 0.2, seat - 0.04, seat, -0.2, 0.2, col)
	c.cube(-0.2, 0.2, seat, seat + 0.42, -0.2, -0.16, col)
	for lx in [-0.18, 0.14]:
		for lz in [-0.18, 0.14]:
			c.cube(lx, lx + 0.04, 0.0, seat - 0.04, lz, lz + 0.04, col)
	Furniture.end(c, piece)


static func cat(px, pos: Vector3, yaw: float, col: Color, lying := false) -> void:
	var c = px.at(Transform3D(Basis(Vector3.UP, yaw), pos))
	if lying:
		c.cube(-0.09, 0.09, 0.0, 0.13, -0.2, 0.18, col)
		c.cube(-0.07, 0.07, 0.04, 0.17, 0.16, 0.3, col)
	else:
		c.cube(-0.08, 0.08, 0.0, 0.24, -0.12, 0.1, col)
		c.cube(-0.07, 0.07, 0.2, 0.34, 0.02, 0.16, col)
	var hy = 0.17 if lying else 0.34
	var hz = 0.2 if lying else 0.05
	for ex in [-0.06, 0.03]:
		c.cube(ex, ex + 0.03, hy, hy + 0.05, hz, hz + 0.03, col)
	c.cube(-0.015, 0.015, 0.02, 0.06, -0.38 if lying else -0.3, -0.12, col)
	c.glow(-0.05, -0.025, hy - 0.07, hy - 0.045, hz + 0.095, hz + 0.105, Color("#d7f25a"))
	c.glow(0.025, 0.05, hy - 0.07, hy - 0.045, hz + 0.095, hz + 0.105, Color("#d7f25a"))


static func gnome(px, pos: Vector3, yaw: float, coat: Color, s := 1.0) -> void:
	var c = px.at(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos))
	c.cube(-0.07, 0.07, 0.0, 0.16, -0.06, 0.06, coat)
	c.cube(-0.05, 0.05, 0.16, 0.25, -0.045, 0.045, Color("#f0c9a0"))
	c.cube(-0.05, 0.05, 0.1, 0.19, 0.045, 0.07, Color("#f4f6f7"))
	c.cube(-0.055, 0.055, 0.25, 0.31, -0.05, 0.05, Color("#c0392b"))
	c.cube(-0.035, 0.035, 0.31, 0.38, -0.03, 0.03, Color("#c0392b"))
	c.cube(-0.015, 0.015, 0.38, 0.43, -0.012, 0.012, Color("#c0392b"))


static func duck(px, pos: Vector3, yaw: float, s := 1.0, col := Color("#f7d417")) -> void:
	var c = px.at(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos))
	c.cube(-0.05, 0.05, 0.0, 0.07, -0.07, 0.06, col)
	c.cube(-0.035, 0.035, 0.06, 0.13, 0.01, 0.08, col)
	c.cube(-0.02, 0.02, 0.075, 0.095, 0.08, 0.115, Color("#f08a1c"))


static func poster(px, x0: float, x1: float, y0: float, y1: float, col: Color, r: RandomNumberGenerator, z := 0.012) -> void:
	px.cube(x0, x1, y0, y1, 0.0, z, col)
	var bands = 1 + r.randi() % 3
	for k in bands:
		var by = lerpf(y0, y1, (k + 0.6) / (bands + 0.8))
		var c2 = Color.from_hsv(r.randf(), 0.6, 0.9)
		px.cube(x0 + (x1 - x0) * 0.12, x1 - (x1 - x0) * r.randf_range(0.12, 0.45), by, by + (y1 - y0) * 0.12, z, z + 0.004, c2)


static func plant_pot(px, cx: float, cz: float, hgt: float, pal: Dictionary, r: RandomNumberGenerator) -> void:
	px.cube(cx - 0.14, cx + 0.14, 0.0, 0.26, cz - 0.14, cz + 0.14, pal.pot)
	px.cube(cx - 0.02, cx + 0.02, 0.26, hgt * 0.6, cz - 0.02, cz + 0.02, pal.wood_d)
	for k in 5:
		var a = r.randf() * TAU
		var rr = r.randf_range(0.05, 0.2)
		var ly = r.randf_range(hgt * 0.45, hgt - 0.2)
		var sz = r.randf_range(0.12, 0.22)
		px.cube(cx + cos(a) * rr - sz, cx + cos(a) * rr + sz, ly, ly + sz * 1.4, cz + sin(a) * rr - sz, cz + sin(a) * rr + sz,
			pal.green if k % 2 == 0 else pal.green_d)


## Room in front of a prop that its chair or stool needs.
const EXTRA_D := {"desk": 0.55, "radio_desk": 0.55, "sewing": 0.55, "piano": 0.65, "jigsaw": 0.45, "bar": 0.7, "battlestation": 0.2,
	"pizza_oven": 0.35, "counter": 0.0}
## Things that hang on a wall: the height their lowest part is at (lower
## furniture may stand under them).
const HUNG := {"posters": 1.1, "records": 0.8, "map_wall": 0.88, "card_wall": 0.9, "antlers": 1.35, "bow_wall": 0.75, "fish_mount": 1.28,
	"axe_wall": 1.05, "quilt_wall": 0.78, "bird_wall": 0.92, "star_wall": 0.68, "jerseys": 1.08, "kayak": 1.0, "bike": 0.98,
	"one_painting": 0.88, "banner": 1.4, "kid_art": 0.6, "string_lights": 2.05, "chalkboard": 0.85, "eye_chart": 0.98,
	"lease_sign": 0.98, "menu_board": 1.58, "clock_wall": 0.95, "mounts": 1.28, "pegboard": 0.88, "mini_hoop": 1.7}
## Furniture with a flat top a jar can stand on.
const TOPS := ["bookcase", "shelf", "fridge", "wardrobe", "china", "can_shelf", "rock_shelf", "gnome_shelf", "honey_shelf", "fabric_shelf",
	"trophy_case", "gun_cabinet", "wine_rack", "shoe_wall", "urns"]


## Find a place for prop `name` in `room` and draw it there. sides: wall
## names (Room.put) or "floor". Returns Room.put's result ({} = no room).
static func place(room, name: String, sides, pal: Dictionary, o := {}) -> Dictionary:
	var sz: Array = SIZES.get(name, [0.8, 0.5, 0.8, 0.0])
	var w = float(o.get("w", sz[0]))
	var res: Dictionary
	if sides is String and sides == "floor":
		res = room.put_floor(w, float(sz[1]), float(sz[2]), o)
	else:
		var opts: Dictionary = o.duplicate()
		if HUNG.has(name):
			opts["flat"] = true
			opts["from"] = float(HUNG[name])
		res = room.put(sides, w, float(sz[1]) + float(EXTRA_D.get(name, 0.0)), minf(float(sz[2]), room.h), opts)
	if res.is_empty():
		return res
	var oo = o
	if name in ["stove", "punch_bag"]:
		oo = o.duplicate()
		oo["ceil"] = room.h
	prop(name, res.x, room.rng, pal, oo)
	if name in TOPS:
		room.tops.append([(res.xf as Transform3D) * Vector3(0, float(sz[2]), float(sz[1]) * 0.5), name])
	return res


## Size of a prop: Vector3(w, h, d).
static func size_of(name: String) -> Vector3:
	var s: Array = SIZES.get(name, [0.8, 0.5, 0.8, 0.0])
	return Vector3(s[0], s[2], s[1])


## Draw prop `name` (and its collision) in frame px. o: per-prop options
## ("fill", "ctx", "color", "w": another width). Most furniture can be shot
## to bits (features/wanted/furniture.gd lists which).
static func prop(name: String, px, r: RandomNumberGenerator, pal: Dictionary, o := {}) -> void:
	var piece = Furniture.begin(px, name, str(o.get("ctx", "home")))
	_draw_prop(name, px, r, pal, o)
	Furniture.end(px, piece)


static func _draw_prop(name: String, px, r: RandomNumberGenerator, pal: Dictionary, o := {}) -> void:
	var ps: Array = SIZES.get(name, [0.8, 0.5, 0.8, 0.0])
	var w = float(o.get("w", ps[0]))
	var d = float(ps[1])
	var h = float(ps[2])
	var W = w * 0.5
	var ctx = str(o.get("ctx", "home"))
	var fill = str(o.get("fill", pal.fill))
	if float(ps[3]) > 0.0:
		solid(px, w, float(ps[3]), d)
	match name:
		"sofa", "loveseat":
			var c: Color = o.get("color", pal.sofa)
			px.cube(-W, W, 0.0, 0.42, 0.1, d, c)
			px.cube(-W, W, 0.42, h, 0.0, 0.24, c)
			for sx in [-W, W - 0.2]:
				px.cube(sx, sx + 0.2, 0.42, 0.62, 0.1, d, c)
			var n = 3 if w > 1.7 else 2
			for k in n:
				var x0 = -W + 0.22 + (w - 0.44) * k / n
				px.cube(x0 + 0.02, x0 + (w - 0.44) / n - 0.02, 0.42, 0.5, 0.26, d - 0.03, c.lightened(0.08))
			if r.randf() < 0.6:
				px.box(Vector3(0.36, 0.36, 0.12), Vector3(-W + 0.42, 0.66, 0.34), pal.accent, Vector3(-18, 0, 8))
		"armchair":
			var c: Color = o.get("color", pal.accent)
			px.cube(-W, W, 0.0, 0.42, 0.1, d, c)
			px.cube(-W, W, 0.42, h, 0.0, 0.22, c)
			for sx in [-W, W - 0.16]:
				px.cube(sx, sx + 0.16, 0.42, 0.62, 0.1, d, c)
		"recliner":
			var c: Color = o.get("color", pal.sofa)
			px.cube(-W, W, 0.0, 0.44, 0.15, 0.95, c)
			px.box(Vector3(w - 0.1, 0.7, 0.18), Vector3(0, 0.72, 0.16), c, Vector3(-22, 0, 0))
			px.box(Vector3(w - 0.14, 0.1, 0.5), Vector3(0, 0.36, 1.05), c, Vector3(12, 0, 0))
			for sx in [-W, W - 0.14]:
				px.cube(sx, sx + 0.14, 0.44, 0.62, 0.15, 0.95, c)
		"coffee":
			px.cube(-W, W, h - 0.05, h, 0.0, d, pal.wood_d)
			for lx in [-W + 0.04, W - 0.1]:
				for lz in [0.04, d - 0.1]:
					px.cube(lx, lx + 0.06, 0.0, h - 0.05, lz, lz + 0.06, pal.wood_d)
			if r.randf() < 0.7:
				Breakable.add(px, ["mug", "vase", "cup", "plate"][r.randi() % 4], Transform3D(Basis(), Vector3(r.randf_range(-0.3, 0.3), h, d * 0.5)),
					{"ctx": ctx, "color": Color(Breakable.CERAMIC[r.randi() % 7])})
		"tv":
			px.cube(-W, W, 0.0, 0.5, 0.03, d, pal.wood_d)
			px.cube(-W + 0.12, W - 0.12, 0.56, 1.2, 0.12, 0.17, pal.dark)
			px.cube(-0.15, 0.15, 0.5, 0.56, 0.1, 0.22, pal.dark)
			px.glow(-W + 0.16, W - 0.16, 0.6, 1.16, 0.17, 0.175, Color.from_hsv(r.randf(), 0.35, 0.55))
		"console_tv":
			px.cube(-W, W, 0.12, h, 0.0, d, pal.wood)
			for lx in [-W + 0.03, W - 0.09]:
				px.cube(lx, lx + 0.06, 0.0, 0.12, 0.05, d - 0.05, pal.wood_d)
			px.glow(-W + 0.1, W - 0.3, 0.3, h - 0.12, d, d + 0.01, Color("#8fa39a"))
			px.cube(W - 0.24, W - 0.08, 0.3, h - 0.12, d, d + 0.012, pal.wood_d)
			px.cube(-0.2, 0.2, h, h + 0.01, 0.1, d - 0.1, pal.white)
			Breakable.add(px, "vase", Transform3D(Basis(), Vector3(0, h + 0.01, d * 0.5)), {"ctx": ctx})
		"big_tv":
			px.cube(-W, W, 0.0, 0.55, 0.0, d, pal.dark)
			px.cube(-W, W, 0.62, h, 0.02, 0.08, pal.dark)
			px.glow(-W + 0.04, W - 0.04, 0.66, h - 0.04, 0.08, 0.085, Color("#3f8a4f"))
			px.glow(-W + 0.04, W - 0.04, 1.15, 1.17, 0.085, 0.09, Color("#f4f6f7"))
			px.glow(-0.02, 0.0, 0.66, h - 0.04, 0.085, 0.09, Color("#f4f6f7"))
		"bookcase":
			shelving(px, w, d, h, 5, "books", r, pal.wood_d)
		"shelf":
			shelving(px, w, d, h, 4, fill, r, pal.wood, o.get("brk", []), ctx)
		"dresser":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.wood)
			for k in 3:
				px.cube(-W + 0.05, W - 0.05, 0.08 + k * 0.26, 0.3 + k * 0.26, d, d + 0.012, pal.wood_d)
				px.cube(-0.06, 0.06, 0.18 + k * 0.26, 0.2 + k * 0.26, d + 0.012, d + 0.03, pal.gold)
			if r.randf() < 0.7:
				Breakable.add(px, ["lamp", "vase", "pot"][r.randi() % 3], Transform3D(Basis(), Vector3(r.randf_range(-0.3, 0.3), h, d * 0.5)), {"ctx": ctx})
		"nightstand":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.wood)
			px.cube(-W + 0.04, W - 0.04, 0.3, 0.48, d, d + 0.012, pal.wood_d)
			Breakable.add(px, "lamp", Transform3D(Basis(), Vector3(0, h, d * 0.5)), {"ctx": ctx})
		"bed", "single_bed":
			var c: Color = o.get("color", pal.bed)
			for lx in [-W + 0.02, W - 0.1]:
				for lz in [0.04, d - 0.12]:
					px.cube(lx, lx + 0.08, 0.0, 0.3, lz, lz + 0.08, pal.wood_d)
			px.cube(-W, W, 0.3, 0.42, 0.0, d, pal.wood)
			px.cube(-W, W, 0.3, 1.05, 0.0, 0.07, pal.wood_d)
			px.cube(-W + 0.04, W - 0.04, 0.42, 0.6, 0.08, d - 0.03, pal.white)
			px.cube(-W + 0.02, W - 0.02, 0.44, 0.64, 0.7, d - 0.01, c)
			var np = 2 if w > 1.3 else 1
			for k in np:
				var pc = -W + w * (k + 0.5) / np
				px.cube(pc - 0.3, pc + 0.3, 0.6, 0.7, 0.14, 0.52, pal.white)
			solid(px, w, 0.36, d, 0.3)
			solid(px, w, 0.75, 0.07, 0.3)
		"bunk":
			for lx in [-W, W - 0.07]:
				for lz in [0.0, d - 0.07]:
					px.cube(lx, lx + 0.07, 0.0, h, lz, lz + 0.07, pal.wood)
			for by in [0.3, 1.25]:
				px.cube(-W, W, by, by + 0.1, 0.0, d, pal.wood)
				px.cube(-W + 0.05, W - 0.05, by + 0.1, by + 0.24, 0.05, d - 0.05, pal.bed if by < 1.0 else pal.accent)
				px.cube(-W + 0.12, W - 0.12, by + 0.24, by + 0.32, 0.1, 0.45, pal.white)
			for k in 4:
				px.cube(W - 0.04, W, 0.4 + k * 0.28, 0.44 + k * 0.28, d - 0.5, d - 0.07, pal.wood_d)
			# Solid from the lower bunk up: the 30 cm under it is open, as it
			# is drawn (a tin "under the bed" there was sealed inside the box).
			solid(px, w, h - 0.3, d, 0.3)
		"crib":
			px.cube(-W, W, 0.35, 0.45, 0.0, d, pal.white)
			px.cube(-W + 0.04, W - 0.04, 0.45, 0.52, 0.04, d - 0.04, pal.bed)
			for k in 9:
				var bz = d * k / 8.0
				for sx in [-W, W - 0.03]:
					px.cube(sx, sx + 0.03, 0.0, h, clampf(bz - 0.015, 0.0, d - 0.03), clampf(bz + 0.015, 0.03, d), pal.white)
			px.cube(-W, W, h - 0.04, h, 0.0, 0.03, pal.white)
			px.cube(-W, W, h - 0.04, h, d - 0.03, d, pal.white)
		"desk":
			px.cube(-W, W, h - 0.05, h, 0.0, d, pal.wood)
			px.cube(-W, -W + 0.4, 0.0, h - 0.05, 0.05, d - 0.03, pal.wood)
			px.cube(W - 0.05, W, 0.0, h - 0.05, 0.05, d - 0.03, pal.wood)
			px.cube(-0.25, 0.25, h + 0.1, h + 0.45, 0.12, 0.15, pal.dark)
			px.glow(-0.22, 0.22, h + 0.13, h + 0.42, 0.15, 0.154, Color("#a8c8e8"))
			Breakable.add(px, "monitor", Transform3D(Basis(), Vector3(0, h + 0.275, 0.154)), {"ctx": ctx})
			px.cube(-0.04, 0.04, h, h + 0.1, 0.1, 0.18, pal.dark)
			chair(px, 0.2, d + 0.3, PI, pal.dark)
		"wardrobe":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.wood_d)
			px.cube(-0.008, 0.008, 0.08, h - 0.08, d, d + 0.01, pal.dark)
			for sx in [-0.09, 0.05]:
				px.cube(sx, sx + 0.04, 0.9, 1.1, d, d + 0.03, pal.gold)
		"piano":
			px.cube(-W, W, 0.0, h, 0.0, 0.38, pal.dark)
			px.cube(-W, W, 0.62, 0.74, 0.38, d, pal.dark)
			px.cube(-W + 0.06, W - 0.06, 0.74, 0.76, 0.42, d - 0.02, pal.white)
			for k in 20:
				var kx = -W + 0.1 + (w - 0.2) * k / 20.0
				if k % 7 not in [2, 6]:
					px.cube(kx, kx + 0.03, 0.76, 0.775, 0.42, d - 0.1, pal.dark)
			for sx in [-W, W - 0.08]:
				px.cube(sx, sx + 0.08, 0.0, 0.62, 0.38, d - 0.05, pal.dark)
			px.cube(-0.3, 0.3, 0.0, 0.48, d + 0.25, d + 0.6, pal.dark)
			px.cube(-0.25, 0.25, 0.95, 1.2, 0.38, 0.4, pal.white)
		"stove":
			px.cube(-W, W, 0.0, 0.04, 0.0, d + 0.3, pal.brick)
			px.cube(-W + 0.12, W - 0.12, 0.14, 0.95, 0.12, d - 0.05, pal.dark)
			for lx in [-W + 0.14, W - 0.2]:
				for lz in [0.14, d - 0.13]:
					px.cube(lx, lx + 0.06, 0.04, 0.14, lz, lz + 0.06, pal.dark)
			px.glow(-0.16, 0.16, 0.35, 0.6, d - 0.05, d - 0.04, Color("#ff7a2a"))
			px.cube(-0.08, 0.08, 0.95, float(o.get("ceil", h)), 0.2, 0.36, pal.dark)
		"floor_lamp":
			px.cube(-0.13, 0.13, 0.0, 0.03, 0.05, 0.31, pal.dark)
			px.cube(-0.015, 0.015, 0.03, 1.35, 0.165, 0.195, pal.dark)
			px.glow(-0.15, 0.15, 1.3, h, 0.03, 0.33, pal.glow, "lamp")
		"plant":
			plant_pot(px, 0.0, d * 0.5, h, pal, r)
		"fern":
			px.cube(-0.2, 0.2, 0.0, 0.35, d * 0.5 - 0.2, d * 0.5 + 0.2, pal.pot)
			for k in 9:
				var a = k * TAU / 9.0
				px.box(Vector3(0.12, 0.03, 0.55), Vector3(cos(a) * 0.22, 0.62 + (k % 3) * 0.12, d * 0.5 + sin(a) * 0.22), pal.green if k % 2 == 0 else pal.green_d,
					Vector3(-28, rad_to_deg(-a) + 90.0, 0))
		"fridge":
			var c: Color = K(px, o.get("color", "#e4e8ea"), K_PAINTED_METAL)
			px.cube(-W, W, 0.0, h, 0.0, d, c)
			px.cube(-W, W, 1.22, 1.235, d, d + 0.004, pal.dark)
			px.cube(W - 0.08, W - 0.05, 0.5, 1.1, d, d + 0.04, pal.metal)
			px.cube(W - 0.08, W - 0.05, 1.32, 1.7, d, d + 0.04, pal.metal)
			for k in 4:
				px.cube(-W + 0.1 + r.randf() * 0.3, -W + 0.2 + r.randf() * 0.3, 1.3 + r.randf() * 0.35, 1.42 + r.randf() * 0.35, d, d + 0.006,
					Color.from_hsv(r.randf(), 0.5, 0.95))
		"dining":
			px.cube(-W, W, h - 0.05, h, 0.0, d, pal.wood)
			for lx in [-W + 0.05, W - 0.12]:
				for lz in [0.05, d - 0.12]:
					px.cube(lx, lx + 0.07, 0.0, h - 0.05, lz, lz + 0.07, pal.wood)
			for sx in [-0.4, 0.4]:
				chair(px, sx, -0.22, 0.0, pal.wood_d)
				chair(px, sx, d + 0.22, PI, pal.wood_d)
			Breakable.table_setting(px, Vector3(0, h, d * 0.5), Vector2(w, d), r.randi(), ctx)
		"clock":
			px.cube(-0.2, 0.2, 0.0, 0.3, 0.0, d, pal.wood_d)
			px.cube(-0.16, 0.16, 0.3, 1.5, 0.02, d - 0.04, pal.wood_d)
			px.cube(-W, W, 1.5, h, 0.0, d, pal.wood_d)
			px.cube(-0.17, 0.17, 1.56, 1.9, d, d + 0.01, pal.white)
			px.box(Vector3(0.02, 0.14, 0.012), Vector3(0.02, 1.76, d + 0.014), pal.dark, Vector3(0, 0, -25))
			px.box(Vector3(0.02, 0.1, 0.012), Vector3(-0.03, 1.72, d + 0.014), pal.dark, Vector3(0, 0, 70))
			px.cube(-0.015, 0.015, 0.6, 1.3, d - 0.04, d - 0.02, pal.gold)
			px.cube(-0.07, 0.07, 0.5, 0.62, d - 0.05, d - 0.02, pal.gold)
		"china":
			px.cube(-W, W, 0.0, 0.8, 0.0, d, pal.wood_d)
			for sx in [-W, W - 0.04]:
				px.cube(sx, sx + 0.04, 0.8, h, 0.0, d - 0.1, pal.wood_d)
			px.cube(-W, W, 0.8, h, 0.0, 0.02, pal.wood_d)
			px.cube(-W, W, h - 0.04, h, 0.0, d - 0.1, pal.wood_d)
			for k in 3:
				var sy = 0.8 + k * 0.36
				px.cube(-W + 0.04, W - 0.04, sy, sy + 0.02, 0.02, d - 0.1, pal.wood)
				for i in 3:
					Breakable.add(px, ["plate", "cup", "vase", "mug", "plate"][(i + k * 2) % 5], Transform3D(Basis(Vector3.UP, r.randf() * TAU),
						Vector3(-W + 0.22 + i * (w - 0.44) * 0.5, sy + 0.02, 0.17)), {"ctx": ctx, "color": Color(Breakable.CERAMIC[r.randi() % 7])})
		"playpen":
			for k in 4:
				var a = k * PI * 0.5
				var q = px.at(Transform3D(Basis(Vector3.UP, a), Vector3(0, 0, d * 0.5)))
				q.cube(-W, W, 0.0, 0.06, W - 0.04, W, Color("#3498db"))
				q.cube(-W, W, h - 0.06, h, W - 0.04, W, Color("#3498db"))
				for i in 7:
					q.cube(-W + w * i / 6.0 - 0.012, -W + w * i / 6.0 + 0.012, 0.06, h - 0.06, W - 0.03, W - 0.01, Color("#f4f6f7"))
			for i in 5:
				var c = Color.from_hsv(r.randf(), 0.75, 0.95)
				var tx = r.randf_range(-W + 0.2, W - 0.2)
				var tz = r.randf_range(0.2, d - 0.2)
				px.cube(tx - 0.07, tx + 0.07, 0.0, 0.14, tz - 0.07, tz + 0.07, c)
		"toy_chest":
			px.cube(-W, W, 0.0, h, 0.0, d, Color("#e74c3c"))
			px.box(Vector3(w, 0.05, d), Vector3(0, h + 0.14, 0.06), Color("#f1c40f"), Vector3(-55, 0, 0))
			for i in 4:
				px.cube(-W + 0.1 + i * 0.17, -W + 0.22 + i * 0.17, h, h + 0.1 + (i % 2) * 0.08, 0.15, 0.3, Color.from_hsv(i * 0.23, 0.7, 0.95))
		"high_chair":
			for lx in [-0.2, 0.16]:
				for lz in [0.05, d - 0.09]:
					px.cube(lx, lx + 0.04, 0.0, 0.6, lz, lz + 0.04, pal.white)
			px.cube(-0.2, 0.2, 0.56, 0.62, 0.05, d - 0.05, pal.white)
			px.cube(-0.2, 0.2, 0.62, h, 0.05, 0.1, pal.white)
			px.cube(-0.24, 0.24, 0.78, 0.81, d - 0.25, d + 0.05, Color("#aed6f1"))
		"easel":
			for sx in [-0.28, 0.28]:
				px.box(Vector3(0.04, h, 0.04), Vector3(sx * 0.7, h * 0.5, 0.45), pal.wood, Vector3(-10, 0, sx * 20))
			px.box(Vector3(0.04, h, 0.04), Vector3(0, h * 0.5, 0.18), pal.wood, Vector3(14, 0, 0))
			px.box(Vector3(0.62, 0.8, 0.03), Vector3(0, 1.15, 0.5), pal.white, Vector3(-10, 0, 0))
			for k in 5:
				px.box(Vector3(r.randf_range(0.1, 0.3), r.randf_range(0.08, 0.3), 0.006), Vector3(r.randf_range(-0.18, 0.18), 1.15 + r.randf_range(-0.25, 0.25), 0.52 + k * 0.001),
					Color.from_hsv(r.randf(), 0.75, 0.95), Vector3(-10, 0, r.randf_range(-40, 40)))
		"canvases":
			for k in 4:
				var cw = r.randf_range(0.45, 0.8)
				var chh = r.randf_range(0.5, 1.1)
				var cx = -W + 0.3 + k * 0.22
				px.box(Vector3(cw, chh, 0.03), Vector3(cx, chh * 0.5, 0.06 + k * 0.06), Color.from_hsv(r.randf(), 0.5, 0.9), Vector3(-9, 0, 0))
				px.box(Vector3(cw * 0.5, chh * 0.3, 0.004), Vector3(cx + 0.05, chh * 0.55, 0.08 + k * 0.06), Color.from_hsv(r.randf(), 0.8, 0.8), Vector3(-9, 0, 0))
		"sculpture":
			px.cube(-0.25, 0.25, 0.0, 0.5, 0.05, 0.55, pal.white)
			for k in 5:
				var s2 = r.randf_range(0.12, 0.3)
				px.box(Vector3(s2, s2 * r.randf_range(0.8, 1.6), s2), Vector3(r.randf_range(-0.08, 0.08), 0.6 + k * 0.18, 0.3 + r.randf_range(-0.08, 0.08)),
					Color.from_hsv(r.randf(), 0.6, 0.85), Vector3(r.randf_range(-25, 25), r.randf_range(0, 90), r.randf_range(-25, 25)))
		"paint_table":
			px.cube(-W, W, h - 0.05, h, 0.0, d, pal.wood)
			for lx in [-W + 0.04, W - 0.1]:
				for lz in [0.04, d - 0.1]:
					px.cube(lx, lx + 0.06, 0.0, h - 0.05, lz, lz + 0.06, pal.wood)
			for k in 6:
				var cx = -W + 0.15 + k * 0.18
				px.cube(cx, cx + 0.11, h, h + 0.13, 0.15 + (k % 2) * 0.2, 0.26 + (k % 2) * 0.2, Color.from_hsv(k * 0.16, 0.8, 0.9))
			Breakable.add(px, "mug", Transform3D(Basis(), Vector3(W - 0.2, h, 0.2)), {"ctx": ctx})
			Breakable.add(px, "vase", Transform3D(Basis(), Vector3(-W + 0.12, h, d - 0.12)), {"ctx": ctx})
		"battlestation":
			px.cube(-W, W, 0.71, 0.76, 0.0, d, pal.dark)
			for sx in [-W, W - 0.05]:
				px.cube(sx, sx + 0.05, 0.0, 0.71, 0.05, d - 0.05, pal.dark)
			for k in 3:
				var a = (k - 1) * 24.0
				var mx = (k - 1) * 0.56
				px.box(Vector3(0.54, 0.34, 0.03), Vector3(mx, 1.12, 0.22 + absf(k - 1) * 0.1), pal.dark, Vector3(0, -a, 0))
				px.box(Vector3(0.5, 0.3, 0.004), Vector3(mx, 1.12, 0.238 + absf(k - 1) * 0.1), Color.from_hsv(0.55 + k * 0.12, 0.7, 0.95), Vector3(0, -a, 0), false, "glow")
				var mb = Basis.from_euler(Vector3(0, deg_to_rad(-a), 0))
				Breakable.add(px, "monitor", Transform3D(mb, Vector3(mx, 1.12, 0.238 + absf(k - 1) * 0.1) + mb * Vector3(0, 0, 0.002)), {"ctx": ctx, "half": Vector3(0.27, 0.17, 0.03)})
			px.cube(-W + 0.05, -W + 0.3, 0.76, 1.25, 0.2, 0.65, pal.dark)
			px.glow(-W + 0.3, -W + 0.305, 0.8, 1.2, 0.25, 0.6, Color("#ff2bd6"))
			px.glow(-W, W, 0.7, 0.715, d - 0.01, d, Color("#27e0ff"))
			px.glow(-0.25, 0.25, 0.76, 0.775, 0.42, 0.56, Color("#7dff5a"))
			Breakable.add(px, "bottle", Transform3D(Basis(), Vector3(W - 0.2, 0.76, 0.3)), {"ctx": ctx})
			Breakable.add(px, "mug", Transform3D(Basis(), Vector3(W - 0.4, 0.76, 0.45)), {"ctx": ctx})
		"game_chair":
			px.cube(-0.25, 0.25, 0.42, 0.5, 0.08, 0.58, pal.dark)
			px.box(Vector3(0.5, 0.78, 0.09), Vector3(0, 0.88, 0.1), pal.red, Vector3(-8, 0, 0))
			px.box(Vector3(0.2, 0.74, 0.1), Vector3(0, 0.88, 0.105), pal.dark, Vector3(-8, 0, 0))
			px.cube(-0.03, 0.03, 0.08, 0.42, 0.3, 0.36, pal.metal)
			px.cube(-0.25, 0.25, 0.04, 0.08, 0.3, 0.36, pal.dark)
			px.cube(-0.03, 0.03, 0.04, 0.08, 0.08, 0.58, pal.dark)
		"beanbag":
			var c: Color = o.get("color", pal.accent)
			px.cube(-W, W, 0.0, 0.3, 0.05, d - 0.05, c)
			px.cube(-W + 0.1, W - 0.1, 0.3, 0.42, 0.12, d - 0.2, c)
			px.cube(-W + 0.15, W - 0.15, 0.3, h, 0.08, 0.4, c)
		"minifridge":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.dark)
			px.cube(W - 0.06, W - 0.04, 0.3, 0.65, d, d + 0.03, pal.metal)
			Breakable.add(px, "bottle", Transform3D(Basis(), Vector3(-0.1, h, d * 0.5)), {"ctx": ctx})
			Breakable.add(px, "bottle", Transform3D(Basis(), Vector3(0.1, h, d * 0.4)), {"ctx": ctx})
		"pizza_stack":
			var n = int(o.get("n", 6 + r.randi() % 8))
			for k in n:
				px.box(Vector3(0.4, 0.045, 0.4), Vector3(r.randf_range(-0.02, 0.02), 0.025 + k * 0.047, d * 0.5 + r.randf_range(-0.02, 0.02)),
					pal.card if k % 3 != 0 else pal.white, Vector3(0, r.randf_range(-12, 12), 0))
		"box_stack":
			var n = 2 + r.randi() % 3
			var yy = 0.0
			for k in n:
				var bw = r.randf_range(0.42, w)
				var bh = r.randf_range(0.28, 0.5)
				px.box(Vector3(bw, bh, r.randf_range(0.38, d)), Vector3(r.randf_range(-0.05, 0.05), yy + bh * 0.5, d * 0.5), pal.card, Vector3(0, r.randf_range(-8, 8), 0))
				px.cube(-0.03, 0.03, yy + bh - 0.004, yy + bh + 0.002, d * 0.5 - 0.2, d * 0.5 + 0.2, Color("#d9c9a0"))
				yy += bh
			solid(px, w, yy, d)
		"paper_stack":
			var yy = 0.0
			var n = 5 + r.randi() % 9
			for k in n:
				px.box(Vector3(0.38, 0.09, 0.3), Vector3(r.randf_range(-0.02, 0.02), yy + 0.045, d * 0.5), Color("#d9d4c7") if k % 2 == 0 else Color("#c9c2b0"),
					Vector3(0, r.randf_range(-6, 6), 0))
				yy += 0.09
			solid(px, w, yy, d)
		"cat_tree":
			var c = K(px, "#c9b79c", K_FABRIC)
			px.cube(-W, W, 0.0, 0.06, 0.0, d, c)
			px.cube(-W + 0.05, -W + 0.17, 0.06, 1.2, 0.2, 0.32, pal.wood)
			px.cube(W - 0.2, W - 0.08, 0.06, h - 0.05, 0.25, 0.37, pal.wood)
			px.cube(-W, 0.05, 1.2, 1.26, 0.05, 0.5, c)
			px.cube(-0.05, W, h - 0.05, h, 0.1, 0.55, c)
			px.cube(-0.1, W, 0.7, 0.75, 0.1, 0.5, c)
			px.cube(-W + 0.02, -0.02, 0.06, 0.4, 0.08, 0.5, c)
			cat(px, Vector3(W - 0.3, h, 0.32), r.randf() * TAU, Color.from_hsv(0.08, r.randf_range(0.0, 0.6), r.randf_range(0.25, 0.95)), true)
			cat(px, Vector3(-W + 0.25, 1.26, 0.28), r.randf() * TAU, Color.from_hsv(0.07, r.randf_range(0.0, 0.7), r.randf_range(0.2, 0.9)))
		"litter":
			px.cube(-W, W, 0.0, 0.14, 0.0, d, Color("#5dade2"))
			px.cube(-W + 0.03, W - 0.03, 0.12, 0.15, 0.03, d - 0.03, Color("#d5d8dc"))
		"cat_bowls":
			for k in 3:
				var cx = -W + 0.12 + k * 0.23
				px.cube(cx - 0.08, cx + 0.08, 0.0, 0.05, 0.02, 0.18, pal.metal)
				px.cube(cx - 0.06, cx + 0.06, 0.05, 0.06, 0.04, 0.16, Color("#7b4f2a") if k < 2 else Color("#aed6f1"))
		"guitar_rack":
			px.cube(-W, W, 0.0, 0.08, 0.0, d, pal.dark)
			px.cube(-W, W, 0.7, 0.74, 0.02, 0.08, pal.dark)
			for sx in [-W, W - 0.04]:
				px.cube(sx, sx + 0.04, 0.0, 0.74, 0.02, 0.08, pal.dark)
			for k in 3:
				var gx = -W + 0.25 + k * (w - 0.5) * 0.5
				var c = [Color("#c0392b"), Color("#e59c12"), Color("#1f618d"), Color("#f4f6f7"), Color("#1c1c1c")][r.randi() % 5]
				px.box(Vector3(0.32, 0.4, 0.06), Vector3(gx, 0.3, 0.2), c, Vector3(-12, 0, 0))
				px.box(Vector3(0.22, 0.16, 0.06), Vector3(gx, 0.56, 0.16), c, Vector3(-12, 0, 0))
				px.box(Vector3(0.05, 0.55, 0.03), Vector3(gx, 0.9, 0.09), pal.wood_d, Vector3(-12, 0, 0))
				px.box(Vector3(0.08, 0.14, 0.03), Vector3(gx, 1.2, 0.03), pal.dark, Vector3(-12, 0, 0))
		"amp":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.dark)
			px.cube(-W + 0.04, W - 0.04, 0.04, h - 0.14, d, d + 0.008, K(px, "#6e6a5e", K_FABRIC))
			px.cube(-W + 0.04, W - 0.04, h - 0.11, h - 0.03, d, d + 0.01, pal.gold)
			px.glow(W - 0.1, W - 0.07, h - 0.085, h - 0.055, d + 0.01, d + 0.013, Color("#ff3b30"))
		"drums":
			var c = Color.from_hsv(r.randf(), 0.7, 0.8)
			px.cube(-0.28, 0.28, 0.0, 0.56, 0.3, 0.72, c)
			px.cube(-0.26, 0.26, 0.04, 0.52, 0.72, 0.725, pal.white)
			for sx in [-0.42, 0.14]:
				px.cube(sx, sx + 0.28, 0.62, 0.84, 0.36, 0.64, c)
				px.cube(sx, sx + 0.28, 0.84, 0.85, 0.36, 0.64, pal.white)
			px.cube(-W + 0.05, -W + 0.4, 0.5, 0.66, 0.75, 1.1, c)
			px.cube(W - 0.45, W - 0.05, 0.3, 0.72, 0.1, 0.5, c)
			for sx in [-W + 0.05, W - 0.4]:
				px.cube(sx + 0.16, sx + 0.19, 0.0, 1.05, 0.2, 0.23, pal.metal)
				px.cube(sx, sx + 0.35, 1.05, 1.07, 0.04, 0.39, pal.gold)
			px.cube(-0.15, 0.15, 0.0, 0.45, 0.02, 0.25, pal.dark)
		"records":
			for k in 9:
				var cx = -W + 0.2 + (k % 3) * 0.4
				var cy = 1.0 + (k / 3) * 0.4
				px.cube(cx - 0.16, cx + 0.16, cy - 0.16, cy + 0.16, 0.0, 0.012, Color.from_hsv(r.randf(), 0.5, 0.75))
				px.cube(cx - 0.1, cx + 0.1, cy - 0.1, cy + 0.1, 0.012, 0.016, pal.dark)
				px.cube(cx - 0.03, cx + 0.03, cy - 0.03, cy + 0.03, 0.016, 0.02, Color.from_hsv(r.randf(), 0.7, 0.9))
		"plant_shelf":
			shelving(px, w, d, h, 4, "none", r, pal.wood, ["pot", "pot", "vase"], ctx, false)
			for k in 4:
				var sy = 0.08 + (h - 0.12) * k / 4.0
				if k == clampi(int(round(0.95 / (h / 4.0))), 1, 3):
					continue
				for i in 3:
					var cx = -W + 0.22 + i * (w - 0.44) * 0.5
					px.cube(cx - 0.08, cx + 0.08, sy, sy + 0.12, 0.1, 0.26, pal.pot)
					px.cube(cx - 0.11, cx + 0.11, sy + 0.12, sy + 0.26 + r.randf() * 0.1, 0.06, 0.3, pal.green if (i + k) % 2 == 0 else pal.green_d)
		"grow_tray":
			px.cube(-W, W, 0.7, 0.78, 0.0, d, pal.metal)
			for sx in [-W, W - 0.04]:
				px.cube(sx, sx + 0.04, 0.0, h, 0.02, 0.06, pal.metal)
				px.cube(sx, sx + 0.04, 0.0, 0.7, d - 0.06, d - 0.02, pal.metal)
			px.cube(-W + 0.04, W - 0.04, 0.78, 0.84, 0.04, d - 0.04, pal.dark)
			for i in 10:
				var cx = -W + 0.12 + (i % 5) * (w - 0.24) / 4.0
				var cz = 0.14 + (i / 5) * 0.22
				px.cube(cx - 0.03, cx + 0.03, 0.84, 0.88 + r.randf() * 0.1, cz - 0.03, cz + 0.03, pal.green)
			px.glow(-W + 0.04, W - 0.04, h - 0.04, h, 0.02, 0.2, Color("#f5c2ff"))
		"radio_desk":
			px.cube(-W, W, 0.71, 0.76, 0.0, d, pal.wood)
			for sx in [-W, W - 0.05]:
				px.cube(sx, sx + 0.05, 0.0, 0.71, 0.05, d - 0.05, pal.wood)
			px.cube(-W + 0.1, -0.1, 0.76, 1.05, 0.08, 0.4, pal.dark)
			px.glow(-W + 0.16, -W + 0.46, 0.9, 1.0, 0.4, 0.404, Color("#ffb347"))
			for k in 4:
				px.cube(-W + 0.5 + k * 0.07, -W + 0.54 + k * 0.07, 0.82, 0.86, 0.4, 0.42, pal.metal)
			px.cube(0.0, W - 0.15, 0.76, 0.94, 0.1, 0.42, K(px, "#566573", K_PAINTED_METAL))
			px.glow(0.06, 0.3, 0.83, 0.9, 0.42, 0.424, Color("#7dff5a"))
			px.cube(0.0, W - 0.3, 0.94, 1.2, 0.1, 0.36, pal.dark)
			px.glow(0.05, 0.2, 1.02, 1.12, 0.36, 0.364, Color("#ff5a3c"))
			px.cube(-0.03, 0.03, 0.76, 0.98, 0.5, 0.56, pal.metal)
			px.cube(-0.05, 0.05, 0.98, 1.06, 0.48, 0.58, pal.dark)
			px.cube(W - 0.12, W - 0.1, 0.76, h, 0.1, 0.12, pal.metal)
			chair(px, -0.2, d + 0.3, PI, pal.dark)
			Breakable.add(px, "mug", Transform3D(Basis(), Vector3(W - 0.3, 0.76, 0.55)), {"ctx": ctx})
		"map_wall":
			px.cube(-W, W, 0.9, h, 0.0, 0.015, Color("#d6e6c3"))
			px.cube(-W + 0.1, 0.0, 1.1, 1.7, 0.015, 0.02, Color("#a9cce3"))
			px.cube(0.1, W - 0.1, 1.3, 1.9, 0.015, 0.02, Color("#e8d8a8"))
			for k in 12:
				var qx = r.randf_range(-W + 0.05, W - 0.07)
				var qy = r.randf_range(0.95, h - 0.07)
				px.cube(qx, qx + 0.025, qy, qy + 0.025, 0.02, 0.035, Color("#e74c3c") if k % 3 != 0 else Color("#f1c40f"))
		"card_wall":
			for k in 24:
				var cx = -W + 0.12 + (k % 6) * (w - 0.24) / 5.0
				var cy = 1.0 + (k / 6) * 0.26
				px.box(Vector3(0.17, 0.11, 0.004), Vector3(cx, cy, 0.006), Color.from_hsv(r.randf(), 0.35, 0.95), Vector3(0, 0, r.randf_range(-7, 7)))
		"antlers":
			for k in 3:
				var cx = -W + 0.2 + k * (w - 0.4) * 0.5
				var cy = 1.55 + (k % 2) * 0.25
				px.cube(cx - 0.12, cx + 0.12, cy - 0.15, cy + 0.15, 0.0, 0.03, pal.wood_d)
				for sx in [-1.0, 1.0]:
					px.box(Vector3(0.03, 0.3, 0.03), Vector3(cx + sx * 0.12, cy + 0.2, 0.1), Color("#e8dcc0"), Vector3(20, 0, -sx * 35))
					px.box(Vector3(0.025, 0.14, 0.025), Vector3(cx + sx * 0.2, cy + 0.26, 0.14), Color("#e8dcc0"), Vector3(20, 0, sx * 15))
		"gun_cabinet":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.wood_d)
			px.cube(-W + 0.06, W - 0.06, 0.6, h - 0.08, d, d + 0.006, Color("#1f2a30"))
			for k in 4:
				var gx = -W + 0.16 + k * (w - 0.32) / 3.0
				px.cube(gx - 0.015, gx + 0.015, 0.66, 1.7, d + 0.006, d + 0.02, pal.metal)
				px.cube(gx - 0.025, gx + 0.025, 0.66, 1.0, d + 0.006, d + 0.025, pal.wood)
		"decoys":
			for k in 4:
				duck(px, Vector3(-W + 0.18 + k * (w - 0.36) / 3.0, 0.0, 0.15), r.randf_range(-0.5, 0.5), 2.2, Color("#5d4e37") if k % 2 == 0 else Color("#2e5d3a"))
		"bow_wall":
			px.box(Vector3(0.04, 1.3, 0.03), Vector3(0, 1.4, 0.04), pal.wood_d, Vector3(0, 0, 0))
			px.cube(-0.2, -0.19, 0.8, 2.0, 0.03, 0.04, pal.white)
			for sy in [0.78, 1.98]:
				px.cube(-0.2, 0.02, sy, sy + 0.04, 0.02, 0.05, pal.wood_d)
			for k in 3:
				px.box(Vector3(0.02, 0.8, 0.02), Vector3(0.2 + k * 0.08, 1.4, 0.03), pal.wood, Vector3(0, 0, 0))
				px.cube(0.185 + k * 0.08, 0.215 + k * 0.08, 1.8, 1.88, 0.02, 0.04, pal.red)
		"island":
			px.cube(-W + 0.05, W - 0.05, 0.0, 0.86, 0.05, d - 0.05, pal.white)
			px.cube(-W, W, 0.86, 0.9, 0.0, d, pal.wood)
			for k in 2:
				var cx = -0.35 + k * 0.7
				var c = [Color("#f8c8dc"), Color("#fdfefe"), Color("#8d5524"), Color("#f9e79f")][r.randi() % 4]
				px.cube(cx - 0.18, cx + 0.18, 0.9, 0.92, d * 0.5 - 0.18, d * 0.5 + 0.18, pal.white)
				px.cube(cx - 0.14, cx + 0.14, 0.92, 1.04, d * 0.5 - 0.14, d * 0.5 + 0.14, c)
				px.cube(cx - 0.1, cx + 0.1, 1.04, 1.14, d * 0.5 - 0.1, d * 0.5 + 0.1, c.lightened(0.15))
				px.cube(cx - 0.02, cx + 0.02, 1.14, 1.19, d * 0.5 - 0.02, d * 0.5 + 0.02, Color("#e74c3c"))
			Breakable.add(px, "plate", Transform3D(Basis(), Vector3(0, 0.9, 0.18)), {"ctx": ctx})
			Breakable.add(px, "cup", Transform3D(Basis(), Vector3(W - 0.15, 0.9, d - 0.15)), {"ctx": ctx})
		"pie_rack":
			for sx in [-W, W - 0.03]:
				for sz in [0.0, d - 0.03]:
					px.cube(sx, sx + 0.03, 0.0, h, sz, sz + 0.03, pal.metal)
			for k in 6:
				var sy = 0.25 + k * 0.25
				px.cube(-W, W, sy, sy + 0.015, 0.0, d, pal.metal)
				if r.randf() < 0.8:
					px.cube(-0.18, 0.18, sy + 0.015, sy + 0.06, 0.07, d - 0.07, Color("#c98a3c"))
					px.cube(-0.14, 0.14, sy + 0.06, sy + 0.075, 0.11, d - 0.11, [Color("#8e2a2a"), Color("#e0b050"), Color("#5a2d6b")][k % 3])
		"flour":
			for k in 3:
				px.box(Vector3(0.5, 0.18, 0.38), Vector3(r.randf_range(-0.08, 0.08), 0.09 + k * 0.18, d * 0.5), Color("#efe7d2"), Vector3(0, r.randf_range(-15, 15), 0))
			px.cube(-0.12, 0.12, 0.2, 0.34, d - 0.07, d - 0.06, Color("#c0392b"))
		"rod_rack":
			px.cube(-W, W, 0.3, 0.36, 0.0, 0.12, pal.wood)
			px.cube(-W, W, 1.5, 1.56, 0.0, 0.08, pal.wood)
			for k in 5:
				var gx = -W + 0.15 + k * (w - 0.3) / 4.0
				px.cube(gx - 0.012, gx + 0.012, 0.36, h - r.randf() * 0.25, 0.05, 0.075, [pal.dark, Color("#7b241c"), Color("#1a5276")][k % 3])
				px.cube(gx - 0.035, gx + 0.035, 0.5, 0.6, 0.075, 0.13, pal.metal)
		"fish_mount":
			px.cube(-W + 0.05, W - 0.05, 1.4, 1.8, 0.0, 0.03, pal.wood_d)
			var c = [Color("#7fa3a8"), Color("#c98a5a"), Color("#8e9c5a")][r.randi() % 3]
			px.cube(-0.28, 0.22, 1.5, 1.7, 0.03, 0.1, c)
			px.cube(0.22, 0.32, 1.54, 1.66, 0.03, 0.08, c)
			px.cube(-0.38, -0.28, 1.5, 1.72, 0.03, 0.06, c.darkened(0.2))
			px.cube(-0.1, 0.05, 1.7, 1.76, 0.04, 0.06, c.darkened(0.2))
			px.cube(0.24, 0.27, 1.62, 1.65, 0.08, 0.085, pal.dark)
			px.cube(-0.2, 0.2, 1.3, 1.36, 0.0, 0.012, pal.gold)
		"cooler":
			px.cube(-W, W, 0.0, 0.32, 0.0, d, Color("#2e86c1"))
			px.cube(-W, W, 0.32, h, 0.0, d, pal.white)
			px.cube(-W - 0.02, -W, 0.2, 0.28, 0.1, d - 0.1, pal.white)
			px.cube(W, W + 0.02, 0.2, 0.28, 0.1, d - 0.1, pal.white)
		"tackle":
			px.cube(-W, W, 0.0, 0.22, 0.0, d, Color("#27ae60"))
			px.cube(-W, W, 0.22, 0.25, 0.0, d, Color("#1e8449"))
			px.cube(-0.1, 0.1, 0.25, h, d * 0.5 - 0.015, d * 0.5 + 0.015, pal.dark)
		"waders":
			px.cube(-W, W, 1.6, 1.64, 0.0, 0.1, pal.wood)
			for sx in [-0.14, 0.14]:
				px.cube(sx - 0.1, sx + 0.1, 0.3, 1.3, 0.04, 0.2, Color("#4a5d3a"))
				px.cube(sx - 0.1, sx + 0.1, 0.18, 0.3, 0.04, 0.3, pal.dark)
			px.cube(-0.24, 0.24, 1.0, 1.4, 0.04, 0.2, Color("#4a5d3a"))
			for sx in [-0.16, 0.14]:
				px.cube(sx, sx + 0.02, 1.4, 1.6, 0.05, 0.07, pal.dark)
		"outboard":
			px.cube(-0.2, 0.2, 0.0, 0.05, 0.05, 0.45, pal.wood)
			px.cube(-0.03, 0.03, 0.05, 0.9, 0.2, 0.26, pal.wood)
			px.cube(-0.14, 0.14, 0.82, h, 0.12, 0.44, K(px, "#1f3a5f", K_PAINTED_METAL))
			px.cube(-0.05, 0.05, 0.25, 0.82, 0.27, 0.36, pal.metal)
			px.cube(-0.1, 0.1, 0.18, 0.26, 0.32, 0.44, pal.metal)
		"wood_pile":
			for k in 24:
				var cx = -W + 0.1 + (k % 6) * (w - 0.2) / 5.0
				var cy = 0.09 + (k / 6) * 0.18 + r.randf_range(-0.01, 0.01)
				px.cube(cx - 0.085, cx + 0.085, cy - 0.085, cy + 0.085, 0.03, d - r.randf() * 0.06, pal.wood_d if k % 4 else pal.wood)
				px.cube(cx - 0.06, cx + 0.06, cy - 0.06, cy + 0.06, d - 0.06, d - 0.02, Color("#d9b98a"))
		"chainsaw_table":
			px.cube(-W, W, 0.71, 0.76, 0.0, d, pal.wood)
			for lx in [-W + 0.04, W - 0.1]:
				for lz in [0.04, d - 0.1]:
					px.cube(lx, lx + 0.06, 0.0, 0.71, lz, lz + 0.06, pal.wood)
			px.cube(-0.35, 0.0, 0.76, 0.96, 0.18, 0.4, Color("#e67e22"))
			px.cube(0.0, 0.5, 0.82, 0.88, 0.27, 0.31, pal.metal)
			px.cube(-0.3, -0.05, 0.96, h, 0.26, 0.32, pal.dark)
			px.cube(W - 0.3, W - 0.06, 0.76, 0.88, 0.1, 0.34, Color("#f1c40f"))
			px.cube(-W + 0.06, -W + 0.2, 0.76, 0.98, 0.08, 0.22, pal.red)
		"axe_wall":
			px.box(Vector3(0.04, 0.9, 0.03), Vector3(0, 1.5, 0.03), pal.wood, Vector3(0, 0, 35))
			px.box(Vector3(0.22, 0.16, 0.035), Vector3(-0.27, 1.86, 0.03), pal.metal, Vector3(0, 0, 35))
			px.box(Vector3(0.04, 0.9, 0.03), Vector3(0, 1.5, 0.05), pal.wood, Vector3(0, 0, -35))
			px.box(Vector3(0.22, 0.16, 0.035), Vector3(0.27, 1.86, 0.05), pal.metal, Vector3(0, 0, -35))
		"read_chair":
			px.cube(-0.42, 0.42, 0.0, 0.42, 0.1, 0.85, pal.accent)
			px.cube(-0.42, 0.42, 0.42, 1.0, 0.0, 0.22, pal.accent)
			for sx in [-0.42, 0.28]:
				px.cube(sx, sx + 0.14, 0.42, 0.62, 0.1, 0.85, pal.accent)
			px.cube(0.36, 0.39, 0.0, 1.45, 0.02, 0.05, pal.dark)
			px.glow(0.24, 0.5, 1.4, h, 0.0, 0.26, pal.glow, "lamp")
			px.cube(-0.1, 0.12, 0.5, 0.53, 0.4, 0.6, Color("#7b241c"))
		"book_pile":
			var n = 4 + r.randi() % 6
			for k in n:
				px.box(Vector3(r.randf_range(0.2, 0.3), 0.045, r.randf_range(0.16, 0.24)), Vector3(0, 0.022 + k * 0.046, d * 0.5), Color(FILLS.books.cols[r.randi() % 9]),
					Vector3(0, r.randf_range(-30, 30), 0))
		"ladder":
			for sx in [-0.2, 0.2]:
				px.box(Vector3(0.04, h, 0.05), Vector3(sx, h * 0.5 - 0.03, 0.26), pal.wood, Vector3(-13, 0, 0))
			for k in 6:
				px.cube(-0.2, 0.2, 0.25 + k * 0.3, 0.28 + k * 0.3, 0.46 - (0.25 + k * 0.3) * 0.23, 0.5 - (0.25 + k * 0.3) * 0.23, pal.wood)
		"treadmill":
			px.cube(-W + 0.08, W - 0.08, 0.1, 0.2, 0.25, d, pal.dark)
			px.cube(-W + 0.12, W - 0.12, 0.2, 0.21, 0.3, d - 0.05, K(px, "#3c3f44", K_FABRIC))
			for sx in [-W + 0.02, W - 0.08]:
				px.box(Vector3(0.06, 1.15, 0.06), Vector3(sx + 0.03, 0.7, 0.32), pal.metal, Vector3(10, 0, 0))
			px.cube(-W + 0.02, W - 0.02, 1.15, h, 0.14, 0.26, pal.dark)
			px.glow(-0.18, 0.18, 1.2, 1.27, 0.26, 0.264, Color("#ff5a3c"))
		"weights":
			for sx in [-W, W - 0.05]:
				px.cube(sx, sx + 0.05, 0.0, h, 0.05, d - 0.05, pal.dark)
			for k in 3:
				var sy = 0.2 + k * 0.3
				px.box(Vector3(w, 0.03, 0.3), Vector3(0, sy, d * 0.5), pal.metal, Vector3(18, 0, 0))
				for i in 4:
					var cx = -W + 0.2 + i * (w - 0.4) / 3.0
					var s2 = 0.07 + (2 - k) * 0.015
					px.cube(cx - 0.13, cx - 0.05, sy + 0.02, sy + 0.02 + s2 * 2.0, d * 0.5 - s2, d * 0.5 + s2, pal.dark)
					px.cube(cx + 0.05, cx + 0.13, sy + 0.02, sy + 0.02 + s2 * 2.0, d * 0.5 - s2, d * 0.5 + s2, pal.dark)
					px.cube(cx - 0.05, cx + 0.05, sy + s2, sy + s2 + 0.04, d * 0.5 - 0.02, d * 0.5 + 0.02, pal.metal)
		"bench_press":
			px.cube(-0.15, 0.15, 0.4, 0.5, 0.2, 1.4, pal.dark)
			px.cube(-0.12, 0.12, 0.0, 0.4, 0.25, 0.33, pal.metal)
			px.cube(-0.12, 0.12, 0.0, 0.4, 1.25, 1.33, pal.metal)
			for sx in [-0.5, 0.46]:
				px.cube(sx, sx + 0.04, 0.0, h, 0.3, 0.34, pal.metal)
			px.cube(-W, W, 1.02, 1.05, 0.3, 0.33, pal.metal)
			for sx in [-W, W - 0.08]:
				px.cube(sx, sx + 0.08, 0.86, 1.2, 0.15, 0.49, pal.dark)
		"punch_bag":
			var top = float(o.get("ceil", h))
			px.cube(-0.01, 0.01, 1.7, top, 0.19, 0.21, pal.metal)
			px.cube(-0.17, 0.17, 0.75, 1.7, 0.03, 0.37, pal.red)
			px.cube(-0.175, 0.175, 1.2, 1.28, 0.025, 0.375, pal.white)
		"yoga":
			px.cube(-W, W, 0.0, 0.015, 0.0, d, Color("#9b59b6"))
			px.cube(-0.1, 0.1, 0.015, 0.14, d - 0.5, d - 0.3, Color("#27ae60"))
		"mirror":
			px.cube(-W, W, 0.2, h, 0.0, 0.015, pal.metal)
			px.cube(-W + 0.04, W - 0.04, 0.24, h - 0.04, 0.015, 0.02, Color("#cfe6ee"))
		"quilt_wall":
			var n = 5
			var cs = (w - 0.1) / n
			for k in n * n:
				var cx = -W + 0.05 + (k % n) * cs
				var cy = 0.8 + (k / n) * 0.26
				px.cube(cx, cx + cs - 0.01, cy, cy + 0.25, 0.0, 0.015, Color.from_hsv(fmod(0.02 + (k * 7 % 11) * 0.09, 1.0), 0.45, 0.9))
				px.cube(cx + cs * 0.3, cx + cs * 0.7, cy + 0.08, cy + 0.17, 0.015, 0.02, Color.from_hsv(fmod((k * 5 % 9) * 0.11, 1.0), 0.6, 0.75))
		"sewing":
			px.cube(-W, W, 0.71, 0.76, 0.0, d, pal.wood)
			for sx in [-W + 0.03, W - 0.08]:
				px.cube(sx, sx + 0.05, 0.0, 0.71, 0.05, d - 0.05, pal.dark)
			px.cube(-0.25, 0.2, 0.76, 0.82, 0.15, 0.35, pal.white)
			px.cube(0.08, 0.2, 0.82, h, 0.17, 0.33, pal.white)
			px.cube(-0.25, 0.2, 0.96, h, 0.18, 0.32, pal.white)
			px.cube(-0.25, -0.17, 0.86, 0.96, 0.2, 0.3, pal.white)
			px.box(Vector3(0.5, 0.01, 0.4), Vector3(-0.35, 0.77, 0.35), Color.from_hsv(r.randf(), 0.5, 0.9), Vector3(0, 12, 0))
			chair(px, 0.0, d + 0.3, PI, pal.wood_d)
		"fabric_shelf":
			shelving(px, w, d, h, 5, "yarn", r, pal.white)
		"dress_form":
			px.cube(-0.15, 0.15, 0.0, 0.03, 0.08, 0.38, pal.dark)
			px.cube(-0.015, 0.015, 0.03, 0.85, 0.215, 0.245, pal.dark)
			px.cube(-0.16, 0.16, 0.85, 1.25, 0.14, 0.32, Color("#e8dcc8"))
			px.cube(-0.19, 0.19, 1.25, 1.45, 0.12, 0.34, Color("#e8dcc8"))
			px.cube(-0.05, 0.05, 1.45, h, 0.19, 0.27, pal.wood)
			px.cube(-0.2, 0.2, 0.75, 1.0, 0.1, 0.36, Color.from_hsv(r.randf(), 0.5, 0.85))
		"workbench", "drone_bench":
			px.cube(-W, W, 0.84, 0.9, 0.0, d, pal.wood)
			for lx in [-W + 0.03, W - 0.11]:
				for lz in [0.04, d - 0.12]:
					px.cube(lx, lx + 0.08, 0.0, 0.84, lz, lz + 0.08, pal.wood_d)
			px.cube(-W + 0.1, W - 0.1, 0.25, 0.28, 0.05, d - 0.05, pal.wood)
			px.cube(-W, W, 1.05, h, 0.0, 0.025, K(px, "#c7b48f", K_PLAIN))
			for k in 7:
				var tx = -W + 0.15 + k * (w - 0.3) / 6.0
				px.cube(tx - 0.02, tx + 0.02, 1.2, 1.2 + r.randf_range(0.15, 0.4), 0.025, 0.045, [pal.metal, pal.red, pal.dark, Color("#f39c12")][k % 4])
			if name == "workbench":
				px.cube(W - 0.35, W - 0.15, 0.9, 1.02, d - 0.25, d - 0.02, pal.metal)
				px.cube(-W + 0.1, -W + 0.4, 0.9, 0.98, 0.15, 0.4, pal.red)
			else:
				for k in 3:
					var qx = -0.4 + k * 0.4
					px.cube(qx - 0.05, qx + 0.05, 0.9, 0.92, 0.25, 0.35, pal.dark)
					for sx in [-0.06, 0.06]:
						for sz in [-0.06, 0.06]:
							px.cube(qx + sx - 0.035, qx + sx + 0.035, 0.9, 0.925, 0.3 + sz - 0.035, 0.3 + sz + 0.035, Color.from_hsv(k * 0.3, 0.7, 0.9))
				px.glow(W - 0.3, W - 0.1, 0.9, 0.96, 0.1, 0.25, Color("#39ff88"))
				px.cube(-W + 0.08, -W + 0.3, 0.9, 1.0, 0.1, 0.3, pal.dark)
		"tool_chest":
			px.cube(-W, W, 0.08, h, 0.0, d, pal.red)
			for k in 5:
				px.cube(-W + 0.03, W - 0.03, 0.14 + k * 0.17, 0.16 + k * 0.17, d, d + 0.012, pal.metal)
			for sx in [-W + 0.02, W - 0.1]:
				px.cube(sx, sx + 0.08, 0.0, 0.08, 0.05, d - 0.05, pal.dark)
		"engine":
			for sx in [-W, W - 0.05]:
				px.cube(sx, sx + 0.05, 0.0, 0.45, 0.05, d - 0.05, pal.red)
			px.cube(-W, W, 0.4, 0.45, 0.3, 0.36, pal.red)
			px.cube(-0.25, 0.25, 0.45, 0.8, 0.12, 0.6, pal.metal)
			px.cube(-0.2, 0.2, 0.8, 0.9, 0.16, 0.56, K(px, "#1f618d", K_PAINTED_METAL))
			px.cube(-0.08, 0.08, 0.9, h, 0.3, 0.42, pal.dark)
			for k in 4:
				px.cube(-0.31, -0.25, 0.6, 0.66, 0.16 + k * 0.11, 0.2 + k * 0.11, pal.dark)
		"bird_cage":
			px.cube(-0.03, 0.03, 0.0, 1.0, d * 0.5 - 0.03, d * 0.5 + 0.03, pal.metal)
			px.cube(-0.18, 0.18, 0.0, 0.03, d * 0.5 - 0.18, d * 0.5 + 0.18, pal.metal)
			px.cube(-W + 0.05, W - 0.05, 1.0, 1.04, 0.05, d - 0.05, pal.gold)
			px.cube(-W + 0.05, W - 0.05, h - 0.04, h, 0.05, d - 0.05, pal.gold)
			for k in 12:
				var a = k * TAU / 12.0
				px.cube(cos(a) * 0.22 - 0.006, cos(a) * 0.22 + 0.006, 1.04, h - 0.04, d * 0.5 + sin(a) * 0.22 - 0.006, d * 0.5 + sin(a) * 0.22 + 0.006, pal.gold)
			px.cube(-0.18, 0.18, 1.3, 1.315, d * 0.5 - 0.01, d * 0.5 + 0.01, pal.wood)
			var c = Color.from_hsv(r.randf(), 0.8, 0.95)
			px.cube(-0.04, 0.04, 1.315, 1.4, d * 0.5 - 0.05, d * 0.5 + 0.06, c)
			px.cube(-0.03, 0.03, 1.39, 1.45, d * 0.5 + 0.02, d * 0.5 + 0.08, c)
			px.cube(-0.01, 0.01, 1.41, 1.425, d * 0.5 + 0.08, d * 0.5 + 0.105, Color("#f39c12"))
		"seed_sacks", "sack_pile":
			var n = 3 if name == "seed_sacks" else 6
			for k in n:
				px.box(Vector3(0.6, 0.2, 0.42), Vector3(-W + 0.35 + (k % 2) * (w - 0.7), 0.1 + (k / 2) * 0.2, d * 0.5 + r.randf_range(-0.05, 0.05)),
					[Color("#d7c9a3"), Color("#c8b88a"), Color("#b9a779")][k % 3], Vector3(0, r.randf_range(-12, 12), 0))
		"bird_wall":
			for k in 6:
				var cx = -W + 0.22 + (k % 3) * (w - 0.44) * 0.5
				var cy = 1.15 + (k / 3) * 0.5
				px.cube(cx - 0.18, cx + 0.18, cy - 0.2, cy + 0.2, 0.0, 0.012, Color("#f3ead2"))
				var c = Color.from_hsv(r.randf(), 0.7, 0.85)
				px.cube(cx - 0.07, cx + 0.05, cy - 0.06, cy + 0.04, 0.012, 0.018, c)
				px.cube(cx + 0.02, cx + 0.09, cy + 0.02, cy + 0.1, 0.012, 0.018, c)
				px.cube(cx - 0.13, cx - 0.07, cy - 0.08, cy - 0.04, 0.012, 0.018, c.darkened(0.3))
		"telescope":
			for k in 3:
				var a = k * TAU / 3.0
				px.box(Vector3(0.035, 1.1, 0.035), Vector3(cos(a) * 0.2, 0.52, d * 0.5 + sin(a) * 0.2), pal.wood, Vector3(sin(a) * 20.0, 0, -cos(a) * 20.0))
			px.box(Vector3(0.14, 0.14, 0.95), Vector3(0, 1.2, d * 0.5), pal.white, Vector3(35, float(o.get("yaw", 0.0)), 0))
			px.box(Vector3(0.05, 0.05, 0.2), Vector3(0.0, 0.98, d * 0.5 - 0.42), pal.dark, Vector3(35, 0, 0))
		"star_wall":
			px.cube(-W, W, 0.7, h, 0.0, 0.012, Color("#141a33"))
			for k in 40:
				var qx = r.randf_range(-W + 0.05, W - 0.05)
				var qy = r.randf_range(0.75, h - 0.05)
				var s2 = r.randf_range(0.008, 0.02)
				px.glow(qx - s2, qx + s2, qy - s2, qy + s2, 0.012, 0.015, Color("#fff6c8"))
		"globe":
			px.cube(-0.12, 0.12, 0.0, 0.03, d * 0.5 - 0.12, d * 0.5 + 0.12, pal.wood_d)
			px.cube(-0.02, 0.02, 0.03, 0.7, d * 0.5 - 0.02, d * 0.5 + 0.02, pal.wood_d)
			px.box(Vector3(0.3, 0.3, 0.3), Vector3(0, 0.88, d * 0.5), Color("#3f7fbf"), Vector3(20, 30, 20))
			px.box(Vector3(0.31, 0.14, 0.2), Vector3(0.0, 0.92, d * 0.5 + 0.02), Color("#5f9a4a"), Vector3(20, 30, 20))
		"carboys":
			for k in 4:
				var cx = -W + 0.18 + k * (w - 0.36) / 3.0
				Breakable.add(px, "bottle", Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(2.4, 2.0, 2.4)), Vector3(cx, 0.0, d * 0.5)), {"ctx": ctx,
					"half": Vector3(0.1, 0.3, 0.1)})
		"barrels":
			for k in 2:
				var cx = -W + 0.33 + k * (w - 0.66)
				px.cube(cx - 0.3, cx + 0.3, 0.0, 0.9, 0.06, 0.66, pal.wood_d)
				px.cube(cx - 0.33, cx + 0.33, 0.1, 0.8, 0.03, 0.69, pal.wood)
				for by in [0.12, 0.42, 0.72]:
					px.cube(cx - 0.335, cx + 0.335, by, by + 0.04, 0.025, 0.695, pal.metal)
			px.cube(-0.3, 0.3, 0.9, h, 0.08, 0.64, pal.wood)
			px.cube(-0.305, 0.305, 1.0, 1.04, 0.075, 0.645, pal.metal)
		"wine_rack":
			for k in 6:
				var sy = 0.05 + k * 0.28
				px.cube(-W, W, sy, sy + 0.025, 0.0, d, pal.wood_d)
				for i in 5:
					var cx = -W + 0.12 + i * (w - 0.24) / 4.0
					if r.randf() < 0.8:
						px.cube(cx - 0.04, cx + 0.04, sy + 0.03, sy + 0.11, 0.03, d - 0.02, Color("#1e3d2a"))
						px.cube(cx - 0.015, cx + 0.015, sy + 0.055, sy + 0.085, d - 0.02, d + 0.04, [Color("#7b241c"), Color("#d4ac0d")][i % 2])
			for sx in [-W, W - 0.03]:
				px.cube(sx, sx + 0.03, 0.0, h, 0.0, d, pal.wood_d)
		"crates":
			for k in 3:
				var cx = (-0.22 + k * 0.22) if k < 2 else 0.0
				var cy = 0.0 if k < 2 else 0.42
				px.cube(cx - 0.21 - (0.0 if k == 2 else 0.2), cx + 0.21 - (0.0 if k == 2 else 0.2) + (0.4 if k == 1 else 0.0), cy, cy + 0.4, 0.05, d - 0.05, pal.wood)
			px.cube(-W + 0.02, W - 0.02, 0.18, 0.22, d - 0.05, d - 0.04, pal.wood_d)
			px.cube(-0.16, 0.16, 0.82, 0.9, 0.12, d - 0.12, Color("#6c3483"))
		"can_shelf":
			shelving(px, w, d, h, 5, "cans", r, pal.metal)
		"water_barrels":
			for k in 2:
				var cx = -W + 0.3 + k * (w - 0.6)
				px.cube(cx - 0.27, cx + 0.27, 0.0, h, 0.03, 0.57, Color("#2471a3"))
				px.cube(cx - 0.1, cx - 0.02, h, h + 0.04, 0.2, 0.28, pal.white)
		"cot":
			px.cube(-W, W, 0.32, 0.36, 0.0, d, Color("#4a5d3a"))
			for lz in [0.1, d - 0.14]:
				px.cube(-W, W, 0.0, 0.32, lz, lz + 0.04, pal.metal)
			px.cube(-W + 0.05, W - 0.05, 0.36, 0.44, 0.08, 0.4, Color("#6b7a4a"))
		"jerseys":
			for k in 3:
				var cx = -W + 0.28 + k * (w - 0.56) * 0.5
				var c = [Color("#1e5631"), Color("#f1c40f"), Color("#ff6f00"), Color("#1a237e")][(k + r.randi()) % 4]
				px.cube(cx - 0.24, cx + 0.24, 1.1, 1.85, 0.0, 0.02, pal.dark)
				px.cube(cx - 0.14, cx + 0.14, 1.2, 1.7, 0.02, 0.03, c)
				px.cube(cx - 0.2, cx + 0.2, 1.55, 1.7, 0.02, 0.03, c)
				px.cube(cx - 0.05, cx + 0.05, 1.35, 1.5, 0.03, 0.034, pal.white)
		"snack_table":
			px.cube(-W, W, h - 0.04, h, 0.0, d, pal.wood)
			for lx in [-W + 0.03, W - 0.08]:
				px.cube(lx, lx + 0.05, 0.0, h - 0.04, 0.05, d - 0.05, pal.metal)
			px.cube(-0.3, -0.05, h, h + 0.08, 0.1, 0.4, Color("#e74c3c"))
			px.cube(0.05, 0.3, h, h + 0.12, 0.12, 0.38, Color("#f1c40f"))
			Breakable.add(px, "bottle", Transform3D(Basis(), Vector3(W - 0.12, h, 0.15)), {"ctx": ctx})
			Breakable.add(px, "bottle", Transform3D(Basis(), Vector3(W - 0.14, h, 0.35)), {"ctx": ctx})
		"mini_hoop":
			px.cube(-0.25, 0.25, 1.75, 2.15, 0.0, 0.02, pal.white)
			px.cube(-0.1, 0.1, 1.82, 1.98, 0.02, 0.024, pal.red)
			for sx in [-0.12, 0.1]:
				px.cube(sx, sx + 0.02, 1.8, 1.82, 0.02, 0.3, Color("#e67e22"))
			px.cube(-0.12, 0.12, 1.8, 1.82, 0.28, 0.3, Color("#e67e22"))
			px.box(Vector3(0.22, 0.22, 0.22), Vector3(0.3, 0.11, 0.3), Color("#e67e22"), Vector3(0, 30, 0))
		"xmas_tree":
			px.cube(-0.06, 0.06, 0.0, 0.3, d * 0.5 - 0.06, d * 0.5 + 0.06, pal.wood_d)
			for k in 5:
				var rr = 0.52 - k * 0.1
				var yy = 0.3 + k * 0.32
				px.box(Vector3(rr * 2.0, 0.34, rr * 2.0), Vector3(0, yy + 0.17, d * 0.5), pal.green_d if k % 2 else pal.green, Vector3(0, k * 22.0, 0))
				for i in 4:
					var a = i * TAU / 4.0 + k * 0.7
					px.glow(cos(a) * rr - 0.03, cos(a) * rr + 0.03, yy + 0.1, yy + 0.16, d * 0.5 + sin(a) * rr - 0.03, d * 0.5 + sin(a) * rr + 0.03,
						[Color("#ff3b30"), Color("#ffd60a"), Color("#34c7ff"), Color("#ff6fb5")][(i + k) % 4])
			px.glow(-0.07, 0.07, 1.9, 2.04, d * 0.5 - 0.02, d * 0.5 + 0.02, Color("#ffe066"))
			solid(px, 0.7, 1.9, 0.7, 0.0, d * 0.5 - 0.35)
		"presents":
			for k in 5:
				var s2 = r.randf_range(0.16, 0.34)
				var cx = r.randf_range(-W + 0.2, W - 0.2)
				var cz = r.randf_range(0.2, d - 0.2)
				var c = Color.from_hsv(r.randf(), 0.7, 0.9)
				px.cube(cx - s2 * 0.5, cx + s2 * 0.5, 0.0, s2 * 0.8, cz - s2 * 0.5, cz + s2 * 0.5, c)
				px.cube(cx - 0.02, cx + 0.02, 0.0, s2 * 0.8 + 0.004, cz - s2 * 0.5 - 0.002, cz + s2 * 0.5 + 0.002, pal.gold)
		"nutcrackers":
			for k in 5:
				var cx = -W + 0.15 + k * (w - 0.3) / 4.0
				px.cube(cx - 0.05, cx + 0.05, 0.0, 0.14, 0.06, 0.16, Color("#1a237e"))
				px.cube(cx - 0.06, cx + 0.06, 0.14, 0.3, 0.05, 0.17, pal.red)
				px.cube(cx - 0.045, cx + 0.045, 0.3, 0.4, 0.065, 0.155, Color("#f0c9a0"))
				px.cube(cx - 0.05, cx + 0.05, 0.4, h, 0.06, 0.16, pal.dark)
		"snowman":
			px.cube(-0.3, 0.3, 0.0, 0.55, 0.05, 0.65, pal.white)
			px.cube(-0.22, 0.22, 0.55, 0.98, 0.13, 0.57, pal.white)
			px.cube(-0.15, 0.15, 0.98, 1.28, 0.2, 0.5, pal.white)
			px.cube(-0.17, 0.17, 1.28, 1.32, 0.18, 0.52, pal.dark)
			px.cube(-0.11, 0.11, 1.32, h, 0.24, 0.46, pal.dark)
			px.cube(-0.02, 0.02, 1.1, 1.14, 0.5, 0.62, Color("#f39c12"))
			px.cube(-0.16, 0.16, 0.94, 1.0, 0.19, 0.51, pal.red)
		"rock_shelf":
			shelving(px, w, d, h, 5, "rocks", r, pal.wood_d)
		"tumbler":
			px.cube(-W, W, 0.0, 0.5, 0.0, d, pal.wood)
			px.cube(-0.2, 0.2, 0.5, 0.56, 0.08, 0.38, pal.dark)
			px.cube(-0.16, 0.16, 0.56, h, 0.12, 0.34, Color("#c0392b"))
			px.cube(-W + 0.03, -0.24, 0.5, 0.58, 0.1, 0.3, Color("#7f8c8d"))
		"kayak":
			var c = Color.from_hsv(r.randf(), 0.75, 0.9)
			px.cube(-W + 0.3, W - 0.3, 1.5, 1.82, 0.05, 0.45, c)
			px.cube(-W, -W + 0.3, 1.58, 1.76, 0.12, 0.38, c)
			px.cube(W - 0.3, W, 1.58, 1.76, 0.12, 0.38, c)
			px.cube(-0.3, 0.3, 1.82, 1.84, 0.12, 0.38, pal.dark)
			for sx in [-W * 0.5, W * 0.5]:
				px.cube(sx - 0.02, sx + 0.02, 1.4, 1.5, 0.0, 0.48, pal.metal)
			px.box(Vector3(2.0, 0.03, 0.03), Vector3(0, 1.1, 0.04), pal.wood, Vector3(0, 0, 6))
			px.box(Vector3(0.3, 0.16, 0.012), Vector3(-0.98, 1.0, 0.04), pal.dark, Vector3(0, 0, 6))
			px.box(Vector3(0.3, 0.16, 0.012), Vector3(0.98, 1.2, 0.04), pal.dark, Vector3(0, 0, 6))
		"bike":
			var c = Color.from_hsv(r.randf(), 0.7, 0.85)
			for sx in [-0.52, 0.52]:
				px.cube(sx - 0.32, sx + 0.32, 1.0, 1.64, 0.1, 0.13, pal.dark)
				px.cube(sx - 0.26, sx + 0.26, 1.06, 1.58, 0.095, 0.135, pal.paint)
			px.box(Vector3(1.0, 0.04, 0.03), Vector3(0, 1.6, 0.115), c, Vector3(0, 0, 8))
			px.box(Vector3(0.7, 0.04, 0.03), Vector3(-0.2, 1.45, 0.115), c, Vector3(0, 0, -35))
			px.box(Vector3(0.6, 0.04, 0.03), Vector3(0.28, 1.5, 0.115), c, Vector3(0, 0, 50))
			px.cube(-0.38, -0.2, 1.78, 1.82, 0.08, 0.15, pal.dark)
			px.cube(0.4, 0.44, 1.7, 1.95, 0.02, 0.2, pal.metal)
		"tent":
			var c = Color.from_hsv(r.randf(), 0.6, 0.85)
			for side in [-1.0, 1.0]:
				px.box(Vector3(1.15, 0.02, d - 0.1), Vector3(side * 0.42, 0.52, d * 0.5), c, Vector3(0, 0, -side * 50))
			px.cube(-W + 0.05, W - 0.05, 0.0, 0.015, 0.05, d - 0.05, c.darkened(0.3))
			px.cube(-0.25, 0.25, 0.015, 0.1, 0.4, 1.6, Color("#7d3c98"))
		"packs":
			for k in 3:
				var cx = -W + 0.22 + k * (w - 0.44) * 0.5
				var c = Color.from_hsv(r.randf(), 0.6, 0.75)
				px.cube(cx - 0.16, cx + 0.16, 0.0, 0.5, 0.03, 0.28, c)
				px.cube(cx - 0.12, cx + 0.12, 0.08, 0.3, 0.28, 0.33, c.darkened(0.2))
				px.cube(cx - 0.12, cx + 0.12, 0.5, h, 0.05, 0.22, c.lightened(0.15))
		"zen_chair":
			px.cube(-0.3, 0.3, 0.3, 0.36, 0.1, 0.7, pal.white)
			px.cube(-0.3, 0.3, 0.36, h, 0.1, 0.15, pal.white)
			for sx in [-0.3, 0.27]:
				px.cube(sx, sx + 0.03, 0.0, 0.3, 0.1, 0.7, pal.metal)
		"bonsai":
			px.cube(-0.2, 0.2, 0.0, 0.8, 0.02, 0.38, pal.white)
			px.cube(-0.14, 0.14, 0.8, 0.86, 0.08, 0.32, pal.dark)
			px.box(Vector3(0.04, 0.2, 0.04), Vector3(0.02, 0.95, 0.2), pal.wood_d, Vector3(0, 0, -20))
			px.cube(-0.14, 0.06, 1.02, 1.1, 0.1, 0.28, pal.green_d)
			px.cube(0.0, 0.16, 0.95, 1.02, 0.14, 0.3, pal.green)
		"one_painting":
			px.cube(-W, W, 0.9, 1.9, 0.0, 0.03, pal.white)
			var c = Color.from_hsv(r.randf(), 0.85, 0.9)
			px.cube(-0.12, 0.12, 1.28, 1.52, 0.03, 0.035, c)
		"futon":
			px.cube(-W, W, 0.0, 0.12, 0.0, d, pal.wood)
			px.cube(-W + 0.03, W - 0.03, 0.12, 0.3, 0.03, d - 0.03, pal.white)
			px.cube(-W + 0.1, -W + 0.6, 0.3, 0.36, 0.1, 0.45, pal.white)
		"gnome_shelf":
			shelving(px, w, d, h, 4, "gnomes", r, pal.wood)
		"gnome_row":
			for k in 5:
				gnome(px, Vector3(-W + 0.14 + k * (w - 0.28) / 4.0, 0, 0.15), r.randf_range(-0.4, 0.4), Color(FILLS.gnomes.cols[k % 4]), r.randf_range(0.8, 1.15))
		"charge_shelf":
			shelving(px, w, d, h, 3, "none", r, pal.dark, [], ctx, false)
			for k in 3:
				var sy = 0.08 + (h - 0.12) * k / 3.0
				for i in 4:
					var cx = -W + 0.14 + i * (w - 0.28) / 3.0
					px.cube(cx - 0.06, cx + 0.06, sy, sy + 0.035, 0.08, 0.2, K(px, "#2c3e50", K_PLAIN))
					px.glow(cx - 0.015, cx + 0.015, sy + 0.035, sy + 0.045, 0.2, 0.21, Color("#39ff88") if (i + k) % 3 else Color("#ff3b30"))
		"banner":
			px.cube(-W, W, 1.45, 2.05, 0.0, 0.012, Color.from_hsv(r.randf(), 0.7, 0.75))
			px.cube(-W + 0.15, W - 0.15, 1.68, 1.82, 0.012, 0.016, pal.white)
			px.cube(-W + 0.3, W - 0.6, 1.55, 1.62, 0.012, 0.016, pal.gold)
		"honey_shelf":
			shelving(px, w, d, h, 5, "honey", r, pal.wood, ["bottle", "bottle", "vase"], ctx)
		"bee_suits":
			px.cube(-W, W, 1.75, 1.8, 0.0, 0.08, pal.wood)
			for k in 2:
				var cx = -W + 0.25 + k * (w - 0.5)
				px.cube(cx - 0.2, cx + 0.2, 0.6, 1.5, 0.03, 0.2, pal.white)
				px.cube(cx - 0.16, cx + 0.16, 1.5, 1.75, 0.03, 0.24, Color("#f3e9c9"))
				px.cube(cx - 0.12, cx + 0.12, 1.52, 1.7, 0.24, 0.245, pal.dark)
				px.cube(cx - 0.2, cx - 0.04, 0.2, 0.6, 0.04, 0.18, pal.white)
				px.cube(cx + 0.04, cx + 0.2, 0.2, 0.6, 0.04, 0.18, pal.white)
		"hive_boxes":
			for k in 3:
				px.cube(-0.26, 0.26, 0.08 + k * 0.34, 0.4 + k * 0.34, 0.03, 0.52, [pal.white, Color("#f9e79f"), Color("#aed6f1")][k])
				px.cube(-0.08, 0.08, 0.1 + k * 0.34, 0.13 + k * 0.34, 0.52, 0.53, pal.dark)
			px.cube(-0.3, 0.3, 0.0, 0.08, 0.0, 0.55, pal.wood_d)
			px.cube(-0.29, 0.29, 1.1, h, 0.0, 0.55, pal.metal)
		"posters":
			for k in 3:
				var cx = -W + 0.25 + k * (w - 0.5) * 0.5
				var ph = r.randf_range(0.5, 0.75)
				var py = r.randf_range(1.15, 1.35)
				poster(px, cx - 0.21, cx + 0.21, py, py + ph, Color.from_hsv(r.randf(), 0.55, r.randf_range(0.35, 0.9)), r)
		"kid_art":
			for k in 6:
				var cx = -W + 0.22 + (k % 3) * (w - 0.44) * 0.5
				var cy = 0.75 + (k / 3) * 0.5 + r.randf_range(-0.05, 0.05)
				px.box(Vector3(0.3, 0.22, 0.004), Vector3(cx, cy, 0.006), pal.white, Vector3(0, 0, r.randf_range(-10, 10)))
				for i in 3:
					px.box(Vector3(r.randf_range(0.05, 0.2), 0.025, 0.004), Vector3(cx + r.randf_range(-0.06, 0.06), cy + r.randf_range(-0.07, 0.07), 0.01),
						Color.from_hsv(r.randf(), 0.85, 0.95), Vector3(0, 0, r.randf_range(-60, 60)))
		"string_lights":
			for k in 14:
				var cx = -W + 0.08 + k * (w - 0.16) / 13.0
				var cy = 2.15 - sin(k / 13.0 * PI) * 0.12
				px.glow(cx - 0.02, cx + 0.02, cy - 0.03, cy + 0.03, 0.01, 0.05, [Color("#ff5e5e"), Color("#ffd86b"), Color("#6bdcff"), Color("#9dff8a"), Color("#ff9df0")][k % 5])
			px.cube(-W, W, 2.2, 2.21, 0.01, 0.02, pal.dark)
		"jigsaw":
			px.cube(-W, W, h - 0.04, h, 0.0, d, pal.wood)
			for lx in [-W + 0.04, W - 0.09]:
				for lz in [0.04, d - 0.09]:
					px.cube(lx, lx + 0.05, 0.0, h - 0.04, lz, lz + 0.05, pal.wood)
			px.cube(-0.3, 0.2, h, h + 0.004, 0.2, 0.6, Color("#5dade2"))
			px.cube(-0.3, -0.05, h + 0.004, h + 0.008, 0.2, 0.42, Color("#58d68d"))
			for k in 12:
				var qx = r.randf_range(-W + 0.05, W - 0.08)
				var qz = r.randf_range(0.62, d - 0.06)
				px.cube(qx, qx + 0.03, h, h + 0.005, qz, qz + 0.03, Color.from_hsv(r.randf(), 0.5, 0.9))
			chair(px, 0.0, d + 0.25, PI, pal.wood_d)
		"skateboard":
			px.cube(-W, W, 0.09, 0.105, 0.03, 0.22, Color.from_hsv(r.randf(), 0.8, 0.9))
			for sx in [-W + 0.14, W - 0.2]:
				px.cube(sx, sx + 0.06, 0.0, 0.09, 0.03, 0.07, pal.white)
				px.cube(sx, sx + 0.06, 0.0, 0.09, 0.18, 0.22, pal.white)
		"laundry":
			for k in 7:
				px.box(Vector3(r.randf_range(0.25, 0.45), r.randf_range(0.06, 0.14), r.randf_range(0.2, 0.4)),
					Vector3(r.randf_range(-0.2, 0.2), 0.05 + k * 0.04, d * 0.5 + r.randf_range(-0.15, 0.15)), Color.from_hsv(r.randf(), 0.45, 0.8),
					Vector3(r.randf_range(-10, 10), r.randf_range(0, 180), r.randf_range(-10, 10)))
		"toys":
			for k in 10:
				var s2 = r.randf_range(0.07, 0.14)
				var cx = r.randf_range(-W + 0.1, W - 0.1)
				var cz = r.randf_range(0.1, d - 0.1)
				px.box(Vector3(s2, s2, s2), Vector3(cx, s2 * 0.5, cz), Color.from_hsv(r.randf(), 0.8, 0.95), Vector3(0, r.randf_range(0, 90), 0))
			duck(px, Vector3(0.0, 0.0, d * 0.5), r.randf() * TAU, 1.6)
		"stroller":
			px.cube(-0.22, 0.22, 0.35, 0.6, 0.15, 0.75, Color("#34495e"))
			px.box(Vector3(0.44, 0.4, 0.04), Vector3(0, 0.8, 0.2), Color("#34495e"), Vector3(-20, 0, 0))
			px.box(Vector3(0.04, 0.7, 0.04), Vector3(-0.2, 0.75, 0.1), pal.metal, Vector3(-30, 0, 0))
			px.box(Vector3(0.04, 0.7, 0.04), Vector3(0.2, 0.75, 0.1), pal.metal, Vector3(-30, 0, 0))
			for sx in [-0.24, 0.2]:
				for sz in [0.15, 0.72]:
					px.cube(sx, sx + 0.04, 0.0, 0.18, sz, sz + 0.18, pal.dark)
		"slide":
			px.box(Vector3(0.45, 0.04, 1.2), Vector3(0, 0.42, 0.85), Color("#f1c40f"), Vector3(-35, 0, 0))
			for sx in [-0.26, 0.22]:
				px.cube(sx, sx + 0.04, 0.0, h, 0.05, 0.4, Color("#e74c3c"))
			px.cube(-0.26, 0.26, 0.74, 0.78, 0.05, 0.4, Color("#3498db"))
			for k in 3:
				px.cube(-0.22, 0.22, 0.18 + k * 0.2, 0.21 + k * 0.2, 0.05, 0.09, Color("#e74c3c"))
		# ------------------------------------------------------------------ shops
		"gondola":
			px.cube(-W, W, 0.0, 0.12, 0.05, d - 0.05, pal.steel)
			px.cube(-W, W, 0.12, h, d * 0.5 - 0.02, d * 0.5 + 0.02, pal.steel)
			for k in 4:
				var sy = 0.12 + k * 0.33
				px.cube(-W, W, sy - 0.02, sy, 0.03, d - 0.03, pal.steel)
				fill_shelf(px, -W + 0.03, W - 0.03, sy, d * 0.5 + 0.02, d - 0.02, fill, r)
				var bx = px.at(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, d)))
				fill_shelf(bx, -W + 0.03, W - 0.03, sy, d * 0.5 + 0.02, d - 0.02, fill, r)
		"counter":
			var c: Color = o.get("color", pal.wood)
			px.cube(-W, W, 0.0, 0.96, 0.05, d, c)
			px.cube(-W - 0.03, W + 0.03, 0.96, 1.0, 0.0, d + 0.03, pal.white)
			px.cube(W - 0.6, W - 0.2, 1.0, 1.16, 0.15, 0.5, pal.dark)
			px.cube(W - 0.56, W - 0.24, 1.16, 1.3, 0.15, 0.26, pal.dark)
			px.glow(W - 0.53, W - 0.27, 1.19, 1.27, 0.26, 0.264, Color("#7dff5a"))
		"cafe_table":
			px.cube(-0.04, 0.04, 0.03, 0.7, d * 0.5 - 0.04, d * 0.5 + 0.04, pal.metal)
			px.cube(-0.2, 0.2, 0.0, 0.03, d * 0.5 - 0.2, d * 0.5 + 0.2, pal.metal)
			px.cube(-0.34, 0.34, 0.7, 0.74, d * 0.5 - 0.34, d * 0.5 + 0.34, o.get("color", pal.wood))
			chair(px, -0.6, d * 0.5, PI * 0.5, pal.wood_d)
			chair(px, 0.6, d * 0.5, -PI * 0.5, pal.wood_d)
			var ks: Array = o.get("brk", ["mug", "plate"])
			Breakable.add(px, ks[0], Transform3D(Basis(), Vector3(-0.16, 0.74, d * 0.5 + 0.05)), {"ctx": ctx, "color": Color(Breakable.CERAMIC[r.randi() % 7])})
			if r.randf() < 0.7:
				Breakable.add(px, ks[ks.size() - 1], Transform3D(Basis(), Vector3(0.15, 0.74, d * 0.5 - 0.06)), {"ctx": ctx})
		"booth":
			var c: Color = o.get("color", pal.red)
			for sz in [0.0, d - 0.45]:
				px.cube(-W, W, 0.0, 0.45, sz, sz + 0.45, c)
			px.cube(-W, W, 0.45, h, 0.0, 0.1, c)
			px.cube(-W, W, 0.45, h, d - 0.1, d, c)
			px.cube(-W + 0.05, W - 0.05, 0.7, 0.74, 0.5, d - 0.5, pal.white)
			px.cube(-0.05, 0.05, 0.0, 0.7, d * 0.5 - 0.05, d * 0.5 + 0.05, pal.metal)
			Breakable.table_setting(px, Vector3(0, 0.74, d * 0.5), Vector2(w - 0.1, d - 1.0), r.randi(), ctx)
		"bar":
			px.cube(-W, W, 0.0, 1.06, 0.1, d - 0.1, pal.wood_d)
			px.cube(-W - 0.04, W + 0.04, 1.06, 1.11, 0.0, d, pal.wood)
			px.cube(-W, W, 0.2, 0.24, d, d + 0.12, pal.gold)
			var n = clampi(int(w / 0.7), 2, 6)
			for k in n:
				var cx = -W + w * (k + 0.5) / n
				px.cube(cx - 0.03, cx + 0.03, 0.0, 0.72, d + 0.42, d + 0.48, pal.metal)
				px.cube(cx - 0.17, cx + 0.17, 0.72, 0.78, d + 0.28, d + 0.62, pal.red)
				if k % 2 == 0:
					Breakable.add(px, "mug" if k % 4 == 0 else "bottle", Transform3D(Basis(), Vector3(cx + 0.1, 1.11, d * 0.6)), {"ctx": ctx})
		"back_bar":
			px.cube(-W, W, 0.0, 0.9, 0.0, d, pal.wood_d)
			px.cube(-W, W, 0.9, h, 0.0, 0.03, Color("#cfe6ee"))
			for k in 3:
				var sy = 0.9 + k * 0.38
				px.cube(-W, W, sy, sy + 0.025, 0.0, d - 0.08, pal.wood)
				if k == 2:
					fill_shelf(px, -W + 0.05, W - 0.05, sy + 0.025, 0.02, d - 0.08, "glass", r)
					continue
				var n = clampi(int(w / 0.4), 3, 7)
				for i in n:
					Breakable.add(px, "bottle", Transform3D(Basis(Vector3.UP, r.randf() * TAU), Vector3(-W + w * (i + 0.5) / n, sy + 0.025, 0.16)), {"ctx": ctx})
			px.cube(-W, W, h - 0.06, h, 0.0, d, pal.wood_d)
		"barber_chair":
			px.cube(-0.2, 0.2, 0.0, 0.05, 0.25, 0.65, pal.metal)
			px.cube(-0.05, 0.05, 0.05, 0.45, 0.4, 0.5, pal.metal)
			px.cube(-0.28, 0.28, 0.45, 0.58, 0.18, 0.72, pal.red)
			px.box(Vector3(0.52, 0.65, 0.1), Vector3(0, 0.9, 0.2), pal.red, Vector3(-10, 0, 0))
			for sx in [-0.34, 0.28]:
				px.cube(sx, sx + 0.06, 0.58, 0.72, 0.2, 0.68, pal.metal)
			px.box(Vector3(0.4, 0.05, 0.25), Vector3(0, 0.25, 0.85), pal.metal, Vector3(20, 0, 0))
		"mirror_station":
			px.cube(-W, W, 0.8, 0.85, 0.0, d, pal.white)
			px.cube(-W + 0.05, W - 0.05, 0.0, 0.8, 0.0, d - 0.05, pal.wood_d)
			px.cube(-W + 0.1, W - 0.1, 1.0, h, 0.0, 0.02, pal.wood_d)
			px.cube(-W + 0.15, W - 0.15, 1.05, h - 0.05, 0.02, 0.025, Color("#cfe6ee"))
			for k in 3:
				Breakable.add(px, "bottle", Transform3D(Basis(), Vector3(-W + 0.2 + k * 0.16, 0.85, 0.18)), {"ctx": ctx})
		"wait_bench":
			px.cube(-W, W, 0.4, 0.45, 0.05, d, pal.wood)
			px.cube(-W, W, 0.45, h, 0.0, 0.06, pal.wood)
			for sx in [-W + 0.05, W - 0.1]:
				px.cube(sx, sx + 0.05, 0.0, 0.4, 0.08, d - 0.05, pal.dark)
		"teller":
			px.cube(-W, W, 0.0, 1.05, 0.2, d, pal.wood_d)
			px.cube(-W - 0.03, W + 0.03, 1.05, 1.1, 0.15, d + 0.05, K(px, "#3a5f4a", K_PLAIN))
			var n = clampi(int(w / 1.0), 2, 4)
			for k in n + 1:
				var cx = -W + w * k / n
				px.cube(cx - 0.03, cx + 0.03, 1.1, h, 0.4, 0.46, pal.gold)
			px.cube(-W, W, h - 0.05, h, 0.38, 0.48, pal.gold)
			for k in n:
				var cx = -W + w * (k + 0.5) / n
				px.cube(cx - w / n * 0.5 + 0.04, cx + w / n * 0.5 - 0.04, 1.3, h - 0.06, 0.425, 0.435, Color(0.75, 0.88, 0.95, 1.0))
				px.cube(cx - 0.12, cx + 0.12, 1.1, 1.13, d - 0.2, d, pal.dark)
		"office_desk":
			# The clerk sits between the wall and the desk, facing the room.
			px.cube(-W, W, 0.71, 0.76, 0.65, d, pal.wood)
			px.cube(-W, -W + 0.45, 0.0, 0.71, 0.68, d - 0.03, pal.wood)
			px.cube(W - 0.45, W, 0.0, 0.71, 0.68, d - 0.03, pal.wood)
			px.cube(-W + 0.45, W - 0.45, 0.2, 0.71, d - 0.06, d - 0.03, pal.wood)
			px.cube(-0.25, 0.25, 0.86, h, 1.05, 1.08, pal.dark)
			px.glow(-0.22, 0.22, 0.89, h - 0.03, 1.044, 1.05, Color("#a8c8e8"))
			Breakable.add(px, "monitor", Transform3D(Basis(Vector3.UP, PI), Vector3(0, (0.86 + h) * 0.5, 1.044)), {"ctx": ctx, "half": Vector3(0.25, (h - 0.86) * 0.5, 0.03)})
			px.cube(-0.04, 0.04, 0.76, 0.86, 1.02, 1.1, pal.dark)
			px.cube(W - 0.4, W - 0.1, 0.76, 0.82, 0.8, 1.1, pal.white)
			chair(px, 0.0, 0.32, 0.0, pal.dark)
			solid(px, w, 0.76, 0.75, 0.0, 0.65)
			Breakable.add(px, "mug", Transform3D(Basis(), Vector3(-W + 0.2, 0.76, 1.15)), {"ctx": ctx, "color": Color(Breakable.CERAMIC[r.randi() % 7])})
		"file_cabinets":
			for k in 3:
				var cx = -W + (w / 3.0) * (k + 0.5)
				px.cube(cx - w / 6.0 + 0.01, cx + w / 6.0 - 0.01, 0.0, h, 0.0, d, pal.steel)
				for i in 4:
					px.cube(cx - 0.08, cx + 0.08, 0.2 + i * 0.32, 0.23 + i * 0.32, d, d + 0.02, pal.metal)
			Breakable.add(px, "pot", Transform3D(Basis(), Vector3(0, h, d * 0.5)), {"ctx": ctx})
		"pews":
			px.cube(-W, W, 0.4, 0.45, 0.1, 0.55, pal.wood)
			px.cube(-W, W, 0.0, h, 0.0, 0.08, pal.wood)
			for sx in [-W, W - 0.06]:
				px.cube(sx, sx + 0.06, 0.0, 0.7, 0.0, 0.6, pal.wood_d)
			px.cube(-W + 0.2, -W + 0.4, 0.45, 0.48, 0.2, 0.36, Color("#7b241c"))
		"pulpit":
			px.cube(-W, W, 0.0, 0.18, 0.0, d, pal.wood_d)
			px.cube(-0.35, 0.35, 0.18, 1.25, 0.25, 0.65, pal.wood)
			px.box(Vector3(0.6, 0.04, 0.4), Vector3(0, 1.3, 0.48), pal.wood_d, Vector3(18, 0, 0))
			px.cube(-0.02, 0.02, 0.5, 1.0, 0.65, 0.66, pal.gold)
			px.cube(-0.15, 0.15, 0.82, 0.86, 0.65, 0.66, pal.gold)
			Breakable.add(px, "vase", Transform3D(Basis(), Vector3(-W + 0.2, 0.18, 0.3)), {"ctx": ctx})
			Breakable.add(px, "vase", Transform3D(Basis(), Vector3(W - 0.2, 0.18, 0.3)), {"ctx": ctx})
		"school_desks":
			for k in 2:
				var cx = -W + 0.38 + k * (w - 0.76)
				px.cube(cx - 0.3, cx + 0.3, 0.66, 0.7, 0.35, 0.8, pal.wood)
				for lx in [cx - 0.28, cx + 0.24]:
					px.cube(lx, lx + 0.03, 0.0, 0.66, 0.4, 0.75, pal.metal)
				chair(px, cx, 0.12, 0.0, Color.from_hsv(0.58 + k * 0.4, 0.6, 0.8), 0.4)
				px.cube(cx - 0.1, cx + 0.1, 0.7, 0.72, 0.5, 0.66, Color.from_hsv(r.randf(), 0.6, 0.9))
		"chalkboard":
			px.cube(-W, W, 0.9, h, 0.0, 0.03, pal.wood)
			px.cube(-W + 0.06, W - 0.06, 0.96, h - 0.06, 0.03, 0.035, Color("#2f4f3a"))
			for k in 4:
				px.cube(-W + 0.2, W - r.randf_range(0.3, 1.0), 1.15 + k * 0.2, 1.17 + k * 0.2, 0.035, 0.037, pal.white)
			px.cube(-W, W, 0.86, 0.9, 0.0, 0.1, pal.wood)
		"car_lift":
			for sx in [-W, W - 0.2]:
				px.cube(sx, sx + 0.2, 0.0, h, d * 0.5 - 0.15, d * 0.5 + 0.15, Color("#1f618d"))
				solid(px, 0.2, h, 0.3, 0.0, d * 0.5 - 0.15, sx + 0.1)
			var c = Color.from_hsv(r.randf(), 0.7, 0.7)
			var ly = 1.25
			px.cube(-W + 0.2, W - 0.2, ly - 0.08, ly, d * 0.5 - 0.6, d * 0.5 - 0.45, pal.metal)
			px.cube(-W + 0.2, W - 0.2, ly - 0.08, ly, d * 0.5 + 0.45, d * 0.5 + 0.6, pal.metal)
			px.cube(-0.85, 0.85, ly + 0.2, ly + 0.75, 0.15, d - 0.15, c)
			px.cube(-0.75, 0.75, ly + 0.75, ly + 1.25, 1.0, d - 0.9, c)
			px.cube(-0.7, 0.7, ly + 0.8, ly + 1.2, 0.98, d - 0.88, Color("#24303a"))
			for sx in [-0.9, 0.7]:
				for sz in [0.5, d - 1.1]:
					px.cube(sx, sx + 0.2, ly, ly + 0.6, sz, sz + 0.6, pal.dark)
			solid(px, 1.8, 1.25, d - 0.3, ly, 0.15)
		"tire_stack":
			var n = int(o.get("n", 4 + r.randi() % 2))
			for k in n:
				px.box(Vector3(0.68, 0.22, 0.68), Vector3(0, 0.12 + k * 0.24, d * 0.5), pal.dark, Vector3(0, k * 17.0, 0))
				px.box(Vector3(0.36, 0.235, 0.36), Vector3(0, 0.12 + k * 0.24, d * 0.5), Color("#111111"), Vector3(0, k * 17.0, 0))
		"tire_wall":
			for sx in [-W, W - 0.05]:
				px.cube(sx, sx + 0.05, 0.0, h, 0.0, d, pal.metal)
			for k in 3:
				var sy = 0.1 + k * 0.62
				px.cube(-W, W, sy - 0.04, sy, 0.0, d, pal.metal)
				var n = int((w - 0.1) / 0.24)
				for i in n:
					var cx = -W + 0.07 + i * 0.24
					px.cube(cx, cx + 0.2, sy, sy + 0.56, 0.02, d, pal.dark)
					px.cube(cx - 0.004, cx + 0.204, sy + 0.16, sy + 0.4, 0.1, d + 0.004, Color("#111111"))
		"po_boxes":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.gold)
			for k in 60:
				var cx = -W + 0.1 + (k % 10) * (w - 0.2) / 9.0
				var cy = 0.5 + (k / 10) * 0.24
				px.cube(cx - 0.07, cx + 0.07, cy - 0.1, cy + 0.1, d, d + 0.006, pal.metal)
				px.cube(cx - 0.012, cx + 0.012, cy - 0.03, cy - 0.006, d + 0.006, d + 0.015, pal.dark)
		"washers":
			for k in 3:
				var cx = -W + (w / 3.0) * (k + 0.5)
				px.cube(cx - w / 6.0 + 0.01, cx + w / 6.0 - 0.01, 0.0, 0.9, 0.0, d, pal.white)
				px.cube(cx - 0.2, cx + 0.2, 0.25, 0.65, d, d + 0.02, pal.metal)
				px.cube(cx - 0.15, cx + 0.15, 0.3, 0.6, d + 0.02, d + 0.025, Color("#24303a") if k != 1 else Color("#5dade2"))
				px.cube(cx - w / 6.0 + 0.01, cx + w / 6.0 - 0.01, 0.92, h, 0.0, d, pal.steel)
				px.cube(cx - 0.2, cx + 0.2, 1.1, 1.5, d, d + 0.02, pal.metal)
				px.cube(cx - 0.15, cx + 0.15, 1.15, 1.45, d + 0.02, d + 0.025, Color("#24303a"))
		"pizza_oven":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.brick)
			px.cube(-0.4, 0.4, 0.9, 1.3, d, d + 0.01, pal.dark)
			px.glow(-0.34, 0.34, 0.92, 1.1, d + 0.01, d + 0.015, Color("#ff7a2a"))
			px.cube(-W, W, 0.82, 0.88, d, d + 0.3, pal.tile)
			px.cube(-0.2, 0.2, 0.88, 0.9, d + 0.04, d + 0.28, Color("#e8b860"))
			px.cube(-0.15, 0.15, 0.9, 0.91, d + 0.07, d + 0.25, Color("#c0392b"))
		"display_case":
			px.cube(-W, W, 0.0, 0.5, 0.0, d, pal.white)
			for sx in [-W, W - 0.03]:
				px.cube(sx, sx + 0.03, 0.5, h, 0.0, d, pal.metal)
			px.cube(-W, W, h - 0.03, h, 0.0, d, pal.metal)
			px.cube(-W, W, 0.78, 0.8, 0.02, d - 0.02, pal.metal)
			fill_shelf(px, -W + 0.05, W - 0.05, 0.5, 0.1, d - 0.05, fill, r)
			fill_shelf(px, -W + 0.05, W - 0.05, 0.8, 0.1, d - 0.05, fill, r)
			px.glow(-W + 0.03, W - 0.03, h - 0.05, h - 0.03, 0.05, 0.12, pal.glow, "lamp")
		"soda_fountain":
			px.cube(-W, W, 0.0, 0.9, 0.0, d, pal.steel)
			px.cube(-W, W, 0.9, h, 0.0, d - 0.25, pal.red)
			for k in 4:
				var cx = -W + 0.15 + k * (w - 0.3) / 3.0
				px.cube(cx - 0.04, cx + 0.04, 1.1, 1.2, d - 0.25, d - 0.15, pal.dark)
				px.glow(cx - 0.06, cx + 0.06, 1.35, 1.5, d - 0.25, d - 0.245, Color.from_hsv(k * 0.22, 0.7, 0.95))
			Breakable.add(px, "cup", Transform3D(Basis(), Vector3(0, 0.9, d - 0.1)), {"ctx": ctx})
		"cooler_wall":
			px.cube(-W, W, 0.0, h, 0.0, d, pal.steel)
			var n = int(w / 0.7)
			for k in n:
				var x0 = -W + 0.04 + k * (w - 0.08) / n
				var x1 = x0 + (w - 0.08) / n - 0.04
				px.cube(x0, x1, 0.15, h - 0.2, d, d + 0.006, Color("#1b2a33"))
				for i in 4:
					fill_shelf(px, x0 + 0.03, x1 - 0.03, 0.2 + i * 0.4, d - 0.2, d + 0.03, "cans" if i % 2 else "groceries", r)
				px.cube(x1 - 0.05, x1 - 0.02, 0.8, 1.2, d + 0.006, d + 0.04, pal.metal)
			px.glow(-W, W, h - 0.18, h - 0.04, d, d + 0.01, Color("#bfe8ff"), "lamp")
		"hotdog":
			px.cube(-W, W, 0.0, 0.9, 0.0, d, pal.steel)
			px.cube(-W + 0.05, W - 0.05, 0.9, 0.98, 0.05, d - 0.05, pal.metal)
			for k in 5:
				px.cube(-W + 0.1, W - 0.1, 0.98, 1.02, 0.09 + k * 0.07, 0.12 + k * 0.07, pal.metal)
				if k % 2 == 0:
					px.cube(-0.2 + k * 0.03, 0.0 + k * 0.03, 1.02, 1.055, 0.085 + k * 0.07, 0.125 + k * 0.07, Color("#a04a2a"))
			px.cube(-W + 0.05, W - 0.05, 1.2, h, 0.05, d - 0.05, Color(0.8, 0.9, 0.95))
			px.glow(-W + 0.08, W - 0.08, 1.18, 1.2, 0.08, d - 0.08, Color("#ffb347"))
		"groom_table":
			px.cube(-W, W, 0.8, 0.85, 0.0, d, K(px, "#2c3e50", K_FABRIC))
			px.cube(-0.04, 0.04, 0.0, 0.8, d * 0.5 - 0.04, d * 0.5 + 0.04, pal.metal)
			px.cube(-W + 0.1, W - 0.1, 0.0, 0.04, 0.05, d - 0.05, pal.metal)
			px.cube(-W + 0.03, -W + 0.06, 0.85, h + 0.3, 0.03, 0.06, pal.metal)
			px.cube(-W + 0.03, 0.0, h + 0.27, h + 0.3, 0.03, 0.06, pal.metal)
			var c = [pal.white, Color("#d7a86e"), Color("#3c3c3c"), Color("#f5cba7")][r.randi() % 4]
			px.cube(-0.2, 0.18, 1.0, 1.18, 0.2, 0.4, c)
			px.cube(0.14, 0.32, 1.12, 1.32, 0.22, 0.38, c)
			px.cube(0.3, 0.38, 1.14, 1.2, 0.27, 0.33, pal.dark)
			for sx in [-0.17, 0.1]:
				px.cube(sx, sx + 0.06, 0.85, 1.0, 0.22, 0.28, c)
				px.cube(sx, sx + 0.06, 0.85, 1.0, 0.32, 0.38, c)
			px.cube(-0.28, -0.2, 1.1, 1.26, 0.27, 0.33, c)
		"dog_tub":
			px.cube(-W, W, 0.0, 0.5, 0.0, d, pal.steel)
			px.cube(-W, W, 0.5, h, 0.0, 0.06, pal.steel)
			for sx in [-W, W - 0.06]:
				px.cube(sx, sx + 0.06, 0.5, 0.95, 0.0, d, pal.steel)
			px.cube(-W, W, 0.5, 0.8, d - 0.06, d, pal.steel)
			px.cube(-W + 0.06, W - 0.06, 0.5, 0.72, 0.06, d - 0.06, Color("#aee0f5"))
			for k in 6:
				var s2 = r.randf_range(0.06, 0.12)
				var qx = r.randf_range(-W + 0.15, W - 0.15)
				var qz = r.randf_range(0.15, d - 0.15)
				px.cube(qx - s2, qx + s2, 0.72, 0.72 + s2, qz - s2, qz + s2, pal.white)
			px.cube(-0.03, 0.03, 1.0, 1.25, 0.06, 0.2, pal.metal)
		"kennels":
			px.cube(-W, W, 0.0, h, 0.0, 0.03, pal.steel)
			px.cube(-W, W, h - 0.03, h, 0.0, d, pal.steel)
			for k in 3:
				px.cube(-W + k * w * 0.5 - (0.03 if k == 2 else 0.0), -W + k * w * 0.5 + (0.03 if k < 2 else 0.0), 0.0, h, 0.0, d, pal.steel)
			px.cube(-W, W, 0.68, 0.71, 0.0, d, pal.steel)
			for k in 4:
				var cx = -W + w * 0.25 + (k % 2) * w * 0.5
				var cy = 0.05 + (k / 2) * 0.7
				for i in 6:
					px.cube(cx - w * 0.22 + i * w * 0.088, cx - w * 0.22 + i * w * 0.088 + 0.012, cy, cy + 0.6, d - 0.02, d - 0.008, pal.metal)
				if k != 2:
					var c = [Color("#d7a86e"), pal.white, Color("#5d4037"), Color("#9e9e9e")][k]
					px.cube(cx - 0.18, cx + 0.12, cy, cy + 0.2, 0.2, 0.42, c)
					px.cube(cx + 0.08, cx + 0.24, cy + 0.12, cy + 0.3, 0.23, 0.39, c)
		"arcade":
			var c = Color.from_hsv(r.randf(), 0.7, 0.6)
			px.cube(-W, W, 0.0, 0.9, 0.0, d, c)
			px.cube(-W, W, 0.9, h, 0.0, 0.45, c)
			px.box(Vector3(w - 0.08, 0.5, 0.03), Vector3(0, 1.3, 0.47), pal.dark, Vector3(-15, 0, 0))
			px.box(Vector3(w - 0.16, 0.42, 0.004), Vector3(0, 1.3, 0.49), Color.from_hsv(r.randf(), 0.8, 0.95), Vector3(-15, 0, 0), false, "glow")
			px.cube(-W, W, 0.9, 0.96, 0.45, d, pal.dark)
			px.cube(-0.18, -0.14, 0.96, 1.06, 0.56, 0.6, pal.red)
			px.glow(0.05, 0.1, 0.96, 0.98, 0.55, 0.6, Color("#ffd60a"))
			px.glow(0.15, 0.2, 0.96, 0.98, 0.58, 0.63, Color("#34c7ff"))
			px.glow(-W + 0.04, W - 0.04, 1.6, 1.76, 0.45, 0.455, Color.from_hsv(r.randf(), 0.6, 1.0))
		"clothes_rack":
			for sx in [-W, W - 0.03]:
				px.cube(sx, sx + 0.03, 0.0, h, d * 0.5 - 0.015, d * 0.5 + 0.015, pal.metal)
				px.cube(sx - 0.0, sx + 0.03, 0.0, 0.03, 0.05, d - 0.05, pal.metal)
			px.cube(-W, W, h - 0.03, h, d * 0.5 - 0.015, d * 0.5 + 0.015, pal.metal)
			var n = int((w - 0.1) / 0.09)
			for k in n:
				var cx = -W + 0.08 + k * 0.09
				var len = r.randf_range(0.5, 1.0)
				px.cube(cx, cx + 0.06, h - 0.08 - len, h - 0.06, d * 0.5 - 0.2, d * 0.5 + 0.2, Color.from_hsv(r.randf(), r.randf_range(0.2, 0.7), r.randf_range(0.5, 0.95)))
		"pegboard":
			px.cube(-W, W, 0.9, h, 0.0, 0.025, K(px, "#c7b48f", K_PLAIN))
			for k in 14:
				var tx = -W + 0.12 + (k % 7) * (w - 0.24) / 6.0
				var ty = 1.1 + (k / 7) * 0.5
				px.cube(tx - 0.025, tx + 0.025, ty, ty + r.randf_range(0.15, 0.38), 0.025, 0.05, [pal.metal, pal.red, pal.dark, Color("#f39c12"), Color("#1f618d")][k % 5])
		"paint_cans":
			for k in 9:
				var cx = -W + 0.15 + (k % 3) * 0.28 + (0.14 if k >= 6 else 0.0) - (0.0 if k < 8 else 0.28)
				var lvl = 0 if k < 6 else 1
				if k >= 3 and k < 6:
					px.cube(cx - 0.11, cx + 0.11, 0.0, 0.24, 0.34, 0.56, pal.steel)
					px.cube(cx - 0.08, cx + 0.08, 0.24, 0.245, 0.37, 0.53, Color.from_hsv(r.randf(), 0.7, 0.9))
				else:
					px.cube(cx - 0.11, cx + 0.11, lvl * 0.25, lvl * 0.25 + 0.24, 0.06, 0.28, pal.steel)
					px.cube(cx - 0.11, cx + 0.11, lvl * 0.25 + 0.06, lvl * 0.25 + 0.18, 0.28, 0.284, Color.from_hsv(r.randf(), 0.7, 0.9))
		"wheelbarrow":
			px.box(Vector3(0.6, 0.3, 0.8), Vector3(0, 0.45, 0.55), Color("#27ae60"), Vector3(-8, 0, 0))
			px.cube(-0.06, 0.06, 0.0, 0.34, 0.0, 0.34, pal.dark)
			for sx in [-0.26, 0.22]:
				px.box(Vector3(0.04, 0.04, 1.2), Vector3(sx + 0.02, 0.35, 0.7), pal.wood, Vector3(8, 0, 0))
				px.cube(sx, sx + 0.04, 0.0, 0.3, 0.9, 0.94, pal.metal)
		"hay":
			for k in 3:
				var cy = 0.0 if k < 2 else 0.45
				var cx = (-0.27 + k * 0.54) if k < 2 else 0.0
				px.cube(cx - 0.26, cx + 0.26, cy, cy + 0.44, 0.05, d - 0.05, K(px, "#d8b450", 8))
				px.cube(cx - 0.265, cx + 0.265, cy, cy + 0.445, 0.25, 0.28, Color("#8a6a2a"))
				px.cube(cx - 0.265, cx + 0.265, cy, cy + 0.445, d - 0.3, d - 0.27, Color("#8a6a2a"))
		"storage_doors":
			var n = clampi(int(w / 1.4), 1, 4)
			for k in n:
				var cx = -W + w * (k + 0.5) / n
				px.cube(cx - w / n * 0.5 + 0.08, cx + w / n * 0.5 - 0.08, 0.0, 2.1, 0.0, 0.05, Color("#e67e22"))
				for i in 7:
					px.cube(cx - w / n * 0.5 + 0.08, cx + w / n * 0.5 - 0.08, 0.28 + i * 0.28, 0.295 + i * 0.28, 0.05, 0.06, Color("#b9651a"))
				px.cube(cx - 0.1, cx + 0.1, 0.06, 0.12, 0.05, 0.09, pal.metal)
				px.cube(cx - 0.14, cx + 0.14, 2.14, h, 0.0, 0.02, pal.white)
		"vault":
			px.cube(-W, W, 0.0, h, 0.0, 0.12, pal.steel)
			px.cube(-0.6, 0.6, 0.1, 2.0, 0.12, d, pal.metal)
			px.cube(-0.3, 0.3, 0.8, 1.4, d, d + 0.04, pal.steel)
			for k in 4:
				px.box(Vector3(0.5, 0.05, 0.03), Vector3(0, 1.1, d + 0.06), pal.gold, Vector3(0, 0, k * 45.0))
			for sy in [0.4, 1.7]:
				px.cube(-0.72, -0.6, sy, sy + 0.2, 0.1, d, pal.dark)
		"atm":
			px.cube(-W, W, 0.0, h, 0.0, d, K(px, "#1f4e79", K_PAINTED_METAL))
			px.glow(-0.2, 0.2, 1.05, 1.35, d, d + 0.005, Color("#8fd3ff"))
			px.cube(-0.2, 0.2, 0.85, 0.98, d, d + 0.06, pal.metal)
			px.cube(-0.15, 0.15, 0.7, 0.73, d, d + 0.01, pal.dark)
		"flower_buckets":
			for k in 4:
				var cx = -W + 0.2 + k * (w - 0.4) / 3.0
				if k % 2 == 0:
					Breakable.add(px, "vase", Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(1.6, 1.6, 1.6)), Vector3(cx, 0.4, d * 0.5)),
						{"ctx": ctx, "color": Color(Breakable.CERAMIC[r.randi() % 7]), "half": Vector3(0.12, 0.26, 0.12)})
					px.cube(cx - 0.18, cx + 0.18, 0.0, 0.4, d * 0.5 - 0.18, d * 0.5 + 0.18, pal.wood)
				else:
					px.cube(cx - 0.15, cx + 0.15, 0.0, 0.35, d * 0.5 - 0.15, d * 0.5 + 0.15, pal.steel)
					for i in 6:
						var a = i * TAU / 6.0
						px.cube(cx + cos(a) * 0.08 - 0.012, cx + cos(a) * 0.08 + 0.012, 0.35, 0.72, d * 0.5 + sin(a) * 0.08 - 0.012, d * 0.5 + sin(a) * 0.08 + 0.012, pal.green)
						px.cube(cx + cos(a) * 0.1 - 0.05, cx + cos(a) * 0.1 + 0.05, 0.72, 0.82, d * 0.5 + sin(a) * 0.1 - 0.05, d * 0.5 + sin(a) * 0.1 + 0.05,
							Color.from_hsv(r.randf(), 0.7, 0.95))
		"piano_grand":
			px.cube(-W, W, 0.7, 0.95, 0.0, 0.5, pal.dark)
			px.cube(-W, W - 0.5, 0.7, 0.95, 0.5, 1.2, pal.dark)
			px.cube(-W, W - 0.9, 0.7, 0.95, 1.2, d, pal.dark)
			px.cube(-W + 0.08, W - 0.08, 0.72, 0.76, -0.14, 0.0, pal.white)
			for lx in [[-W + 0.1, 0.1], [W - 0.2, 0.1], [-W + 0.3, d - 0.2]]:
				px.cube(lx[0], lx[0] + 0.08, 0.0, 0.7, lx[1], lx[1] + 0.08, pal.dark)
			px.box(Vector3(w - 0.1, 0.03, 1.2), Vector3(-0.1, 1.25, 0.7), pal.dark, Vector3(0, 0, 28))
		"tv_wall":
			px.cube(-W, W, 0.0, 0.6, 0.0, d, pal.dark)
			for k in 6:
				var cx = -W + 0.36 + (k % 3) * (w - 0.72) * 0.5
				var cy = 0.9 + (k / 3) * 0.5
				px.cube(cx - 0.3, cx + 0.3, cy - 0.2, cy + 0.2, 0.0, 0.08, pal.dark)
				px.glow(cx - 0.27, cx + 0.27, cy - 0.17, cy + 0.17, 0.08, 0.085, Color.from_hsv(r.randf(), 0.5, 0.8))
		"coffin":
			px.cube(-W, W, 0.0, 0.45, 0.1, d - 0.1, K(px, "#6b2d3a", K_FABRIC))
			px.cube(-W + 0.05, W - 0.05, 0.45, 0.8, 0.12, d - 0.12, pal.wood_d)
			px.cube(-W + 0.03, 0.0, 0.8, h, 0.1, d - 0.1, pal.wood_d)
			px.box(Vector3(w * 0.5, 0.06, d - 0.2), Vector3(W * 0.5, 1.0, 0.2), pal.wood_d, Vector3(60, 0, 0))
			px.cube(0.02, W - 0.07, 0.72, 0.8, 0.16, d - 0.16, pal.white)
			for sz in [0.11, d - 0.13]:
				px.cube(-W + 0.2, W - 0.2, 0.6, 0.63, sz, sz + 0.02, pal.gold)
		"urns":
			shelving(px, w, d, h, 3, "none", r, pal.wood_d, ["vase"], ctx)
			for k in 2:
				var sy = 0.08 + (h - 0.12) * (k * 2) / 3.0
				for i in 3:
					Breakable.add(px, "vase", Transform3D(Basis(), Vector3(-W + 0.25 + i * (w - 0.5) * 0.5, sy, d * 0.55)), {"ctx": ctx, "color": Color(Breakable.CERAMIC[(i + k * 2) % 7])})
		"exam_chair":
			px.cube(-0.25, 0.25, 0.0, 0.1, 0.3, 1.0, pal.steel)
			px.cube(-0.1, 0.1, 0.1, 0.5, 0.55, 0.75, pal.steel)
			px.cube(-0.3, 0.3, 0.5, 0.6, 0.3, 1.0, Color("#7fb3d5"))
			px.box(Vector3(0.6, 0.7, 0.1), Vector3(0, 0.85, 0.25), Color("#7fb3d5"), Vector3(-25, 0, 0))
			px.box(Vector3(0.5, 0.08, 0.5), Vector3(0, 0.42, 1.25), Color("#7fb3d5"), Vector3(25, 0, 0))
			px.cube(0.4, 0.44, 0.0, 1.5, 0.5, 0.54, pal.metal)
			px.glow(0.2, 0.44, 1.5, 1.56, 0.4, 0.64, pal.glow, "lamp")
		"eye_chart":
			px.cube(-W, W, 1.0, h, 0.0, 0.012, pal.white)
			for k in 6:
				var hw = 0.2 - k * 0.025
				px.cube(-hw, hw, 1.82 - k * 0.14, 1.9 - k * 0.14 - k * 0.008, 0.012, 0.015, pal.dark)
		"lease_sign":
			px.cube(-W, W, 1.0, 1.7, 0.0, 0.02, Color("#c0392b"))
			px.cube(-W + 0.1, W - 0.1, 1.38, 1.56, 0.02, 0.025, pal.white)
			px.cube(-W + 0.25, W - 0.25, 1.12, 1.22, 0.02, 0.025, pal.white)
		"ladder_paint":
			for sx in [-0.25, 0.25]:
				px.box(Vector3(0.04, h, 0.04), Vector3(sx, h * 0.5, 0.2), pal.metal, Vector3(-12, 0, 0))
				px.box(Vector3(0.04, h, 0.04), Vector3(sx, h * 0.5, 0.6), pal.metal, Vector3(12, 0, 0))
			for k in 4:
				px.cube(-0.25, 0.25, 0.3 + k * 0.33, 0.33 + k * 0.33, 0.05 + (0.3 + k * 0.33) * 0.2, 0.12 + (0.3 + k * 0.33) * 0.2, pal.metal)
			px.cube(-0.2, 0.2, h - 0.02, h, 0.3, 0.5, pal.metal)
			px.cube(0.3, 0.5, 0.0, 0.22, 0.3, 0.5, pal.white)
			px.cube(-W, W, 0.0, 0.006, 0.0, 0.8, Color("#d9d4c7"))
		"menu_board":
			px.cube(-W, W, 1.6, h, 0.0, 0.03, pal.dark)
			for k in 3:
				var x0 = -W + 0.08 + k * (w - 0.16) / 3.0
				for i in 4:
					px.cube(x0, x0 + (w - 0.3) / 3.0 * r.randf_range(0.5, 1.0), 1.7 + i * 0.13, 1.73 + i * 0.13, 0.03, 0.033, pal.white if i < 3 else Color("#f1c40f"))
		"jukebox":
			px.cube(-W, W, 0.0, 1.1, 0.0, d, pal.wood_d)
			px.cube(-W + 0.05, W - 0.05, 1.1, 1.4, 0.0, d, pal.wood_d)
			px.cube(-W + 0.15, W - 0.15, 1.4, h, 0.0, d, pal.wood_d)
			px.glow(-W + 0.06, W - 0.06, 0.2, 1.05, d, d + 0.01, Color("#ffb347"))
			px.glow(-W + 0.1, W - 0.1, 1.12, 1.38, d, d + 0.01, Color("#ff5ec4"))
			px.glow(-W, -W + 0.04, 0.1, 1.1, d - 0.02, d + 0.012, Color("#34c7ff"))
			px.glow(W - 0.04, W, 0.1, 1.1, d - 0.02, d + 0.012, Color("#34c7ff"))
		"pool_table":
			px.cube(-W, W, 0.6, 0.8, 0.0, d, pal.wood_d)
			px.cube(-W + 0.1, W - 0.1, 0.8, 0.81, 0.1, d - 0.1, Color("#1e7a46"))
			for sx in [-W, W - 0.1]:
				px.cube(sx, sx + 0.1, 0.8, h, 0.0, d, pal.wood_d)
			for sz in [0.0, d - 0.1]:
				px.cube(-W, W, 0.8, h, sz, sz + 0.1, pal.wood_d)
			for lx in [-W + 0.1, W - 0.22]:
				for lz in [0.1, d - 0.22]:
					px.cube(lx, lx + 0.12, 0.0, 0.6, lz, lz + 0.12, pal.wood_d)
			for k in 7:
				var qx = r.randf_range(-W + 0.2, W - 0.2)
				var qz = r.randf_range(0.2, d - 0.2)
				px.cube(qx - 0.028, qx + 0.028, 0.81, 0.866, qz - 0.028, qz + 0.028, Color.from_hsv(k * 0.14, 0.8, 0.95) if k else pal.white)
		"dojo_mat":
			for k in 16:
				var cx = -W + (k % 4) * w * 0.25
				var cz = (k / 4) * d * 0.25
				px.cube(cx + 0.005, cx + w * 0.25 - 0.005, 0.0, 0.035, cz + 0.005, cz + d * 0.25 - 0.005, Color("#c0392b") if (k % 4 + k / 4) % 2 else Color("#1f618d"))
		"sorting":
			px.cube(-W, W, 0.0, 0.95, 0.0, d, pal.wood)
			px.cube(-W, W, 0.95, 1.0, 0.0, d + 0.05, pal.white)
			px.cube(-W, W, 1.0, h, 0.0, 0.25, pal.wood)
			for k in 18:
				var cx = -W + 0.15 + (k % 6) * (w - 0.3) / 5.0
				var cy = 1.08 + (k / 6) * 0.18
				px.cube(cx - 0.12, cx + 0.12, cy - 0.07, cy + 0.07, 0.25, 0.254, pal.dark)
				if r.randf() < 0.6:
					px.cube(cx - 0.1, cx + 0.06, cy - 0.06, cy - 0.02, 0.2, 0.27, pal.white)
			px.cube(W - 0.5, W - 0.15, 1.0, 1.25, 0.3, 0.55, pal.card)
		"cart":
			px.cube(-0.25, 0.25, 0.5, 0.9, 0.1, 0.85, pal.metal)
			px.cube(-0.23, 0.23, 0.52, 0.9, 0.12, 0.83, pal.steel)
			for sx in [-0.25, 0.22]:
				for sz in [0.12, 0.8]:
					px.cube(sx, sx + 0.03, 0.0, 0.5, sz, sz + 0.03, pal.metal)
			px.cube(-0.25, 0.25, 0.95, 0.98, 0.0, 0.03, pal.red)
			fill_shelf(px, -0.2, 0.2, 0.55, 0.15, 0.8, fill, r)
		"gate_set":
			for k in 2:
				var cz = 0.05 + k * 0.2
				px.cube(-0.3, -0.27, 0.0, h, cz, cz + 0.03, Color("#ff5e00"))
				px.cube(0.27, 0.3, 0.0, h, cz, cz + 0.03, Color("#ff5e00"))
				px.cube(-0.3, 0.3, h - 0.03, h, cz, cz + 0.03, Color("#ff5e00"))
		"weapons_rack":
			px.cube(-W, W, 0.5, 0.55, 0.0, 0.2, pal.wood_d)
			px.cube(-W, W, 1.5, 1.55, 0.0, 0.12, pal.wood_d)
			for k in 5:
				var cx = -W + 0.15 + k * (w - 0.3) / 4.0
				px.cube(cx - 0.015, cx + 0.015, 0.55, h, 0.04, 0.07, pal.wood if k % 2 else pal.dark)
		"spinner_rack":
			px.cube(-0.2, 0.2, 0.0, 0.04, d * 0.5 - 0.2, d * 0.5 + 0.2, pal.dark)
			px.cube(-0.02, 0.02, 0.04, h, d * 0.5 - 0.02, d * 0.5 + 0.02, pal.metal)
			for k in 4:
				var q = px.at(Transform3D(Basis(Vector3.UP, k * PI * 0.5), Vector3(0, 0, d * 0.5)))
				for i in 4:
					q.cube(-0.1, 0.1, 0.5 + i * 0.3, 0.72 + i * 0.3, 0.12, 0.14, Color.from_hsv(r.randf(), 0.6, 0.9))
		"shoe_wall":
			shelving(px, w, d, h, 5, "shoes", r, pal.wood)
		"photo_booth":
			px.cube(-W, W, 0.0, h, 0.0, 0.05, pal.red)
			px.cube(-W, -W + 0.05, 0.0, h, 0.0, d, pal.red)
			px.cube(W - 0.05, W, 0.0, h, 0.0, d, pal.red)
			px.cube(-W, W, h - 0.05, h, 0.0, d, pal.red)
			px.cube(-W + 0.05, 0.1, 0.5, h - 0.05, d - 0.02, d, K(px, "#2c3e50", K_FABRIC))
			px.glow(0.15, W - 0.08, 1.2, 1.6, d - 0.01, d, Color("#fff6c8"))
		"vacuums":
			for k in 4:
				var cx = -W + 0.2 + k * (w - 0.4) / 3.0
				var c = Color.from_hsv(r.randf(), 0.7, 0.8)
				px.cube(cx - 0.14, cx + 0.14, 0.0, 0.12, 0.08, 0.42, c)
				px.cube(cx - 0.08, cx + 0.08, 0.12, 0.75, 0.1, 0.26, c)
				px.cube(cx - 0.015, cx + 0.015, 0.75, h, 0.14, 0.17, pal.metal)
				px.cube(cx - 0.06, cx + 0.06, h - 0.04, h, 0.12, 0.2, pal.dark)
		"clock_wall":
			for k in 8:
				var cx = -W + 0.25 + (k % 4) * (w - 0.5) / 3.0
				var cy = 1.2 + (k / 4) * 0.6 + r.randf_range(-0.08, 0.08)
				var s2 = r.randf_range(0.12, 0.19)
				px.box(Vector3(s2 * 2.0, s2 * 2.0, 0.04), Vector3(cx, cy, 0.02), [pal.wood_d, pal.gold, pal.dark, pal.red][k % 4], Vector3(0, 0, 45 if k % 3 == 0 else 0))
				px.cube(cx - s2 * 0.8, cx + s2 * 0.8, cy - s2 * 0.8, cy + s2 * 0.8, 0.04, 0.045, pal.white)
				px.box(Vector3(0.016, s2 * 0.7, 0.006), Vector3(cx, cy, 0.05), pal.dark, Vector3(0, 0, r.randf_range(0, 360)))
				px.box(Vector3(0.016, s2 * 0.45, 0.006), Vector3(cx, cy, 0.052), pal.dark, Vector3(0, 0, r.randf_range(0, 360)))
		"trophy_case":
			shelving(px, w, d, h, 4, "trophies", r, pal.wood_d)
		"mounts":
			for k in 3:
				var cx = -W + 0.25 + k * (w - 0.5) * 0.5
				var cy = 1.5 + (k % 2) * 0.2
				px.cube(cx - 0.15, cx + 0.15, cy - 0.18, cy + 0.18, 0.0, 0.03, pal.wood_d)
				var c = [Color("#8d6e63"), Color("#a1887f"), Color("#6d4c41")][k]
				px.cube(cx - 0.09, cx + 0.09, cy - 0.1, cy + 0.1, 0.03, 0.25, c)
				px.cube(cx - 0.06, cx + 0.06, cy - 0.1, cy + 0.0, 0.25, 0.36, c)
				for sx in [-0.1, 0.07]:
					px.cube(cx + sx, cx + sx + 0.03, cy + 0.1, cy + 0.17, 0.12, 0.16, c)
		"dummy":
			px.cube(-0.2, 0.2, 0.0, 0.06, d * 0.5 - 0.2, d * 0.5 + 0.2, pal.dark)
			px.cube(-0.04, 0.04, 0.06, 0.9, d * 0.5 - 0.04, d * 0.5 + 0.04, pal.dark)
			px.cube(-0.18, 0.18, 0.9, 1.45, d * 0.5 - 0.1, d * 0.5 + 0.1, pal.red)
			px.cube(-0.1, 0.1, 1.45, h, d * 0.5 - 0.09, d * 0.5 + 0.09, pal.red)
		_:
			px.cube(-W, W, 0.0, h, 0.0, d, pal.card)
