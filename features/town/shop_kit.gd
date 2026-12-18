extends RefCounted
## Sutherlin's shops from the inside. Every storefront (town_layout BOXES
## "units") with room behind it gets a real room: a door that stands open,
## display windows glazed with breakable panes, a floor, walls and a ceiling
## (the static shell, drawn and collided with the block: shell()), and an
## interior streamed in like the houses' (furnish(), town.gd's interior
## worker), themed by what the business is:
##   real businesses    theme_of(): the OSM name decides (bank, toys, pet
##                      grooming, grill, Mexican restaurant, glass, tires,
##                      auto parts, mini storage, feed store, dollar store,
##                      pizza, insurance office, hearing clinic, gas station,
##                      funeral parlour, church, school office, bar,
##                      outfitter)
##   unnamed units      FICTION: each gets a made-up Sutherlin business, once
##                      (hardware, grocery, cafe, barber, thrift, pharmacy,
##                      library, post office, laundromat, bakery, books,
##                      antiques, florist, video rental, bait, yarn, shoe
##                      repair, ice cream, arcade, donuts, guitars, games,
##                      photo, vacuums, clocks, candy, taxidermy, dojo,
##                      travel, accountant, pets, auto shop...); when the
##                      names run out: vacant units, storerooms, offices
## Static, worker-thread safe.

const L = preload("res://features/town/town_layout.gd")
const RK = preload("res://features/town/room_kit.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const Finds = preload("res://features/town/town_finds.gd")
const Furniture = preload("res://features/wanted/furniture.gd")

const WALL_T := 0.3              # the outer wall (town.gd _box_poly)
const FLOOR_Y := 0.12            # shop floor above the box's floor level
const MIN_W := 2.6
const MIN_D := 3.0

## Made-up businesses for the unnamed storefronts: [sign, theme].
const FICTION := [
	["Nuts & Bolts Hardware", "hardware"], ["Valley Fresh Market", "grocery"], ["The Daily Grind", "cafe"], ["The Clip Joint", "barber"],
	["Second Chances Thrift", "thrift"], ["Calapooia Drug", "pharmacy"], ["Library Annex", "library"], ["Post Office", "post"],
	["Suds & Duds", "laundromat"], ["The Rolling Pin", "bakery"], ["Dog-Eared Books", "books"], ["Rusty Treasures", "antiques"],
	["Petal Pushers", "florist"], ["Be Kind Rewind", "video"], ["The Worm Hole", "bait"], ["Knit Wits", "yarn"],
	["Sole Mates Shoe Repair", "shoes"], ["The Scoop Coop", "icecream"], ["Quarter Eater Arcade", "arcade"], ["Glazed & Confused", "donuts"],
	["Fret Not Guitars", "music"], ["Critical Hit Games", "games"], ["One Hour Photo (3 Hours)", "photo"], ["Suck It Up Vacuums", "vacuum"],
	["About Time Clocks", "clocks"], ["Sweet Tooth", "candy"], ["Stuffed Shirts Taxidermy", "taxidermy"], ["Kick Start Dojo", "dojo"],
	["Elsewhere Travel", "travel"], ["Death & Taxes", "tax"], ["Fins & Whiskers", "pet"], ["Brake Time Auto", "auto"],
	["Hammer Time Hardware", "hardware"], ["Bean There Coffee", "cafe"], ["Hair Force One", "barber"], ["Deja New Thrift", "thrift"],
	["Bread Zeppelin", "bakery"], ["The Greasy Spork", "diner"], ["The Rusty Tap", "bar"], ["Wooden Nickel Toys", "toy"],
	["Umpqua Outfitters", "outfitter"], ["Pins & Needles", "yarn"], ["The Book Nook", "books"], ["Lucky Penny Antiques", "antiques"],
	["Calapooia Feed", "feed"], ["Main Street Barber", "barber"], ["Sutherlin Sweets", "candy"], ["Timber Town Title", "office"],
	["Screw Loose Hardware", "hardware"], ["The Corner Pantry", "grocery"], ["Brewed Awakening", "cafe"], ["Shear Madness", "barber"],
	["Junk in the Trunk", "thrift"], ["Pill Hill Pharmacy", "pharmacy"], ["Spin Cycle", "laundromat"], ["Flour Power", "bakery"],
	["Shelf Indulgence", "books"], ["Yesterday's News", "antiques"], ["Stem Sell Flowers", "florist"], ["Reel Deal Tackle", "bait"],
	["Darn Good Yarn", "yarn"], ["Heel Thyself", "shoes"], ["Cone Zone", "icecream"], ["Dough Re Mi", "donuts"],
	["Strings Attached", "music"], ["Dice Dice Baby", "games"], ["Sugar Rush", "candy"], ["Belt Up Karate", "dojo"],
	["Bon Voyage Travel", "travel"], ["Number Crunchers", "tax"], ["Paws & Claws", "pet"], ["Wrench Connection", "auto"],
	["Tread Lightly Tire", "tire"], ["Eggs Over Sutherlin", "diner"], ["The Hungry Logger", "diner"], ["The Tipsy Trout", "bar"],
	["The Toy Chest", "toy"], ["Trail Mix Outfitters", "outfitter"], ["Calapooia Realty", "office"], ["The Sutherlin Sun", "office"],
	["Valley Dental", "clinic"], ["Oak Tree Law", "office"], ["Coast Fork Credit Union", "bank"], ["Hay There Feed", "feed"],
	["Slice of Life Pizza", "pizza"], ["Nickel & Dime Variety", "dollar"], ["Tiny Timbers Daycare", "school"], ["Taco the Town", "cantina"],
	["Curl Up & Dye", "barber"], ["Grounds for Celebration", "cafe"], ["Knead to Know", "bakery"], ["The Barking Lot", "groom"],
	["Bloomin' Lucky", "florist"], ["Muffler Man", "auto"], ["Timber Room Tavern", "bar"], ["Central Chiropractic", "clinic"],
]

## base floor / wall colours, the shelf fill and the furniture: [prop,
## where ("wall" any wall, "n" back, "side", "s" front, "floor", "grid"),
## how many, options].
const THEMES := {
	"shop": {"floor": "#b9b2a3", "wall": "#e8e2d4", "fill": "boxes",
		"sig": [["counter", "side", 1], ["shelf", "wall", 5], ["gondola", "floor", 2], ["plant", "wall", 1]]},
	"bank": {"floor": "#4a6a5a", "fk": 17, "wall": "#ece6d6", "fill": "boxes",
		"sig": [["teller", "n", 1], ["vault", "wall", 1], ["atm", "wall", 1], ["office_desk", "wall", 1], ["wait_bench", "wall", 2], ["plant", "wall", 2]]},
	"toy": {"floor": "#d9c29a", "fk": 3, "wall": "#f9e79f", "fill": "toys",
		"sig": [["counter", "side", 1], ["shelf", "wall", 6, {"fill": "toys"}], ["shelf", "wall", 3, {"fill": "plush"}], ["gondola", "floor", 2], ["toy_chest", "wall", 2], ["slide", "floor", 1], ["toys", "floor", 2], ["bike", "wall", 1]]},
	"groom": {"floor": "#cfd8dc", "fk": 16, "wall": "#d6ecf0", "fill": "meds",
		"sig": [["counter", "side", 1], ["dog_tub", "wall", 1], ["groom_table", "floor", 2], ["kennels", "wall", 2], ["shelf", "wall", 2, {"brk": ["bottle"]}], ["wait_bench", "wall", 1]]},
	"diner": {"floor": "#c9cbc4", "fk": 16, "wall": "#f3e3c8", "fill": "groceries",
		"sig": [["counter", "n", 1, {"w": 2.8}], ["menu_board", "n", 1], ["booth", "side", 4], ["jukebox", "wall", 1], ["soda_fountain", "wall", 1], ["cafe_table", "floor", 4]]},
	"cantina": {"floor": "#b5654a", "fk": 16, "wall": "#e8b070", "fill": "groceries",
		"sig": [["counter", "n", 1, {"w": 2.6}], ["menu_board", "n", 1], ["booth", "side", 3], ["fern", "floor", 2], ["cafe_table", "floor", 6], ["plant", "wall", 2]]},
	"glass": {"floor": "#3a3d42", "wall": "#2f3136", "fill": "glass",
		"sig": [["counter", "side", 1], ["shelf", "wall", 5, {"brk": ["vase", "bottle", "vase"], "fill": "glass"}], ["display_case", "floor", 3, {"fill": "glass"}], ["shelf", "wall", 3, {"fill": "glass"}]]},
	"tire": {"floor": "#8d8a82", "fk": 4, "wall": "#d6d2c8", "fill": "parts",
		"sig": [["counter", "side", 1], ["car_lift", "floor", 2], ["tire_wall", "wall", 4], ["tire_stack", "floor", 5], ["tool_chest", "wall", 2], ["wait_bench", "wall", 1], ["workbench", "wall", 1]]},
	"parts": {"floor": "#a6a39b", "fk": 4, "wall": "#e6e2d6", "fill": "parts",
		"sig": [["counter", "n", 1, {"w": 3.0}], ["shelf", "wall", 6], ["gondola", "floor", 3], ["tire_stack", "floor", 2], ["engine", "floor", 1], ["pegboard", "wall", 1]]},
	"storage": {"floor": "#8d8a82", "fk": 4, "wall": "#c9c5ba", "fill": "boxes",
		"sig": [["storage_doors", "n", 1], ["storage_doors", "side", 2], ["counter", "side", 1], ["box_stack", "floor", 4], ["cart", "floor", 1], ["shelf", "wall", 2]]},
	"feed": {"floor": "#9a6a43", "fk": 3, "wall": "#d9c9a3", "fill": "feed",
		"sig": [["counter", "side", 1], ["sack_pile", "wall", 3], ["hay", "wall", 2], ["shelf", "wall", 4], ["wheelbarrow", "floor", 1], ["gondola", "floor", 2, {"fill": "bait"}], ["seed_sacks", "wall", 2]]},
	"dollar": {"floor": "#d8d4c8", "fk": 16, "wall": "#f3ecc0", "fill": "groceries",
		"sig": [["counter", "side", 1], ["cooler_wall", "n", 1], ["gondola", "floor", 5], ["shelf", "wall", 6], ["cart", "floor", 2]]},
	"pizza": {"floor": "#c9cbc4", "fk": 16, "wall": "#e6e2d6", "fill": "groceries",
		"sig": [["pizza_oven", "n", 1], ["counter", "side", 1, {"w": 2.4}], ["menu_board", "n", 1], ["soda_fountain", "wall", 1], ["pizza_stack", "floor", 3], ["cafe_table", "floor", 2], ["wait_bench", "wall", 1]]},
	"office": {"floor": "#7d8a94", "fk": 17, "wall": "#e8e6df", "fill": "boxes",
		"sig": [["office_desk", "wall", 3], ["file_cabinets", "wall", 3], ["wait_bench", "wall", 1], ["plant", "wall", 2], ["posters", "wall", 1]]},
	"clinic": {"floor": "#d8dcd6", "fk": 16, "wall": "#e3eef0", "fill": "meds",
		"sig": [["counter", "side", 1], ["exam_chair", "floor", 1], ["eye_chart", "wall", 1], ["shelf", "wall", 2], ["wait_bench", "wall", 2], ["file_cabinets", "wall", 1], ["plant", "wall", 1]]},
	"gas": {"floor": "#c9cbc4", "fk": 16, "wall": "#f0ecd8", "fill": "candy",
		"sig": [["counter", "side", 1], ["cooler_wall", "n", 1], ["hotdog", "wall", 1], ["soda_fountain", "wall", 1], ["gondola", "floor", 3], ["shelf", "wall", 3, {"fill": "groceries"}]]},
	"parlour": {"floor": "#6b4a4a", "fk": 17, "wall": "#d9cfc4", "fill": "boxes",
		"sig": [["coffin", "wall", 2], ["urns", "wall", 2], ["sofa", "wall", 1], ["flower_buckets", "wall", 2], ["office_desk", "wall", 1], ["plant", "wall", 2]]},
	"church": {"floor": "#8a5a3a", "fk": 3, "wall": "#f2efe6", "fill": "books",
		"sig": [["pulpit", "n", 1], ["piano", "n", 1], ["pews", "grid", 12], ["bookcase", "wall", 1], ["banner", "wall", 2], ["flower_buckets", "wall", 1]]},
	"school": {"floor": "#b9a37a", "fk": 16, "wall": "#e6ead0", "fill": "books",
		"sig": [["chalkboard", "n", 1], ["office_desk", "n", 1], ["school_desks", "grid", 8], ["bookcase", "wall", 2], ["globe", "floor", 1], ["kid_art", "wall", 2], ["file_cabinets", "wall", 1]]},
	"bar": {"floor": "#5b3a29", "fk": 3, "wall": "#4a3a34", "fill": "boxes",
		"sig": [["bar_set", "side", 1], ["pool_table", "floor", 1], ["jukebox", "wall", 1], ["booth", "side", 3], ["cafe_table", "floor", 3, {"brk": ["mug", "bottle"]}], ["mounts", "wall", 1]]},
	"outfitter": {"floor": "#9a6a43", "fk": 3, "wall": "#d6dcc8", "fill": "bags",
		"sig": [["counter", "side", 1], ["shelf", "wall", 5], ["clothes_rack", "floor", 2], ["packs", "wall", 2], ["tent", "floor", 1], ["kayak", "wall", 1], ["shoe_wall", "wall", 1]]},
	"hardware": {"floor": "#8d8a82", "fk": 4, "wall": "#e2ddd0", "fill": "tools",
		"sig": [["counter", "side", 1], ["pegboard", "wall", 2], ["shelf", "wall", 5], ["gondola", "floor", 2], ["paint_cans", "wall", 2], ["wheelbarrow", "floor", 1], ["ladder", "wall", 1], ["shelf", "wall", 1, {"brk": ["pot"]}]]},
	"grocery": {"floor": "#d8d4c8", "fk": 16, "wall": "#e6f0dc", "fill": "groceries",
		"sig": [["counter", "side", 1], ["cooler_wall", "n", 1], ["gondola", "floor", 4], ["shelf", "wall", 5], ["flower_buckets", "s", 1], ["cart", "floor", 2], ["shelf", "wall", 1, {"brk": ["bottle"]}]]},
	"cafe": {"floor": "#9a6a43", "fk": 3, "wall": "#e9dcc3", "fill": "jars",
		"sig": [["counter", "n", 1, {"w": 2.6}], ["menu_board", "n", 1], ["display_case", "wall", 1, {"fill": "candy"}], ["sofa", "wall", 1], ["bookcase", "wall", 1], ["cafe_table", "floor", 6], ["plant", "wall", 2]]},
	"barber": {"floor": "#2b2b2b", "fk": 16, "wall": "#e6e6e2", "fill": "meds",
		"sig": [["barber_set", "side", 3], ["wait_bench", "wall", 1], ["counter", "side", 1, {"w": 1.4}], ["posters", "wall", 2], ["plant", "wall", 1]]},
	"thrift": {"floor": "#9c8f7a", "fk": 17, "wall": "#eadfcf", "fill": "junk",
		"sig": [["counter", "side", 1], ["shelf", "wall", 4, {"brk": ["lamp", "mug", "vase"]}], ["clothes_rack", "floor", 4], ["bookcase", "wall", 1], ["sofa", "wall", 1], ["box_stack", "floor", 2], ["shelf", "wall", 2, {"fill": "clothes"}], ["console_tv", "wall", 1]]},
	"pharmacy": {"floor": "#d8dcd6", "fk": 16, "wall": "#e8f1ee", "fill": "meds",
		"sig": [["counter", "n", 1, {"w": 3.0}], ["shelf", "wall", 5], ["gondola", "floor", 2], ["shelf", "wall", 1, {"brk": ["bottle"]}], ["wait_bench", "wall", 1], ["spinner_rack", "floor", 1]]},
	"library": {"floor": "#7a5a4a", "fk": 17, "wall": "#e8e2d4", "fill": "books",
		"sig": [["office_desk", "s", 1], ["bookcase", "wall", 9], ["gondola", "floor", 3], ["read_chair", "wall", 2], ["globe", "floor", 1], ["book_pile", "floor", 2]]},
	"post": {"floor": "#a6a39b", "fk": 16, "wall": "#dfe4ea", "fill": "boxes",
		"sig": [["sorting", "n", 1], ["po_boxes", "side", 2], ["counter", "side", 1], ["box_stack", "floor", 3], ["cart", "floor", 1], ["posters", "wall", 1]]},
	"laundromat": {"floor": "#c9cbc4", "fk": 16, "wall": "#cfe6ee", "fill": "clothes",
		"sig": [["washers", "side", 4], ["wait_bench", "wall", 2], ["cart", "floor", 2], ["laundry", "floor", 2], ["soda_fountain", "wall", 1]]},
	"bakery": {"floor": "#c9cbc4", "fk": 16, "wall": "#f6e3c8", "fill": "candy",
		"sig": [["counter", "side", 1], ["display_case", "floor", 2], ["pie_rack", "wall", 3], ["flour", "wall", 2], ["menu_board", "n", 1], ["island", "floor", 1], ["cafe_table", "floor", 2]]},
	"books": {"floor": "#7a5a4a", "fk": 17, "wall": "#d9cdb8", "fill": "books",
		"sig": [["counter", "side", 1], ["bookcase", "wall", 9], ["gondola", "floor", 2], ["read_chair", "wall", 1], ["book_pile", "floor", 4], ["cat", "floor", 1]]},
	"antiques": {"floor": "#6e4a2f", "fk": 3, "wall": "#cbb89a", "fill": "junk",
		"sig": [["counter", "side", 1], ["china", "wall", 2], ["clock", "wall", 2], ["shelf", "wall", 3, {"brk": ["lamp", "vase", "plate"]}], ["console_tv", "wall", 1], ["piano", "wall", 1], ["dresser", "wall", 2], ["armchair", "floor", 2], ["globe", "floor", 1]]},
	"florist": {"floor": "#c9cbc4", "fk": 16, "wall": "#e3f0dc", "fill": "jars",
		"sig": [["counter", "side", 1], ["flower_buckets", "wall", 4], ["plant_shelf", "wall", 3], ["fern", "floor", 3], ["plant", "wall", 3]]},
	"video": {"floor": "#3d3f6b", "fk": 17, "wall": "#f0e060", "fill": "tapes",
		"sig": [["counter", "side", 1], ["tv_wall", "n", 1], ["shelf", "wall", 7], ["gondola", "floor", 2], ["posters", "wall", 2], ["shelf", "wall", 1, {"fill": "candy"}]]},
	"bait": {"floor": "#9a6a43", "fk": 3, "wall": "#cfdcc8", "fill": "bait",
		"sig": [["counter", "side", 1], ["rod_rack", "wall", 3], ["shelf", "wall", 3], ["cooler", "floor", 3], ["fish_mount", "wall", 2], ["outboard", "wall", 1], ["waders", "wall", 1], ["tackle", "floor", 3]]},
	"yarn": {"floor": "#b08a5a", "fk": 3, "wall": "#f1dfe4", "fill": "yarn",
		"sig": [["counter", "side", 1], ["fabric_shelf", "wall", 4], ["shelf", "wall", 2], ["quilt_wall", "wall", 1], ["sewing", "wall", 1], ["armchair", "floor", 2], ["dress_form", "floor", 1]]},
	"shoes": {"floor": "#7a5a4a", "fk": 17, "wall": "#e4d8c4", "fill": "shoes",
		"sig": [["counter", "side", 1], ["shoe_wall", "wall", 3], ["workbench", "wall", 1], ["wait_bench", "wall", 2], ["mirror", "wall", 1]]},
	"icecream": {"floor": "#f1c9d6", "fk": 16, "wall": "#d6f0ec", "fill": "candy",
		"sig": [["counter", "side", 1], ["display_case", "floor", 2], ["menu_board", "n", 1], ["soda_fountain", "wall", 1], ["booth", "side", 2, {"color": Color("#ff9ac1")}], ["cafe_table", "floor", 4]]},
	"arcade": {"floor": "#2a2540", "fk": 17, "wall": "#1f1b2e", "fill": "games",
		"sig": [["arcade", "wall", 9], ["pool_table", "floor", 1], ["counter", "side", 1, {"w": 1.4}], ["soda_fountain", "wall", 1], ["jukebox", "wall", 1], ["string_lights", "wall", 2]]},
	"donuts": {"floor": "#c9cbc4", "fk": 16, "wall": "#fbd9e6", "fill": "candy",
		"sig": [["counter", "side", 1], ["display_case", "floor", 2], ["menu_board", "n", 1], ["pie_rack", "wall", 2], ["booth", "side", 2], ["cafe_table", "floor", 3]]},
	"music": {"floor": "#5b3a29", "fk": 3, "wall": "#3a3f4a", "fill": "tapes",
		"sig": [["counter", "side", 1], ["guitar_rack", "wall", 3], ["amp", "wall", 3], ["records", "wall", 2], ["piano", "wall", 1], ["drums", "floor", 1], ["piano_grand", "floor", 1]]},
	"games": {"floor": "#4a4458", "fk": 17, "wall": "#d9d2e6", "fill": "games",
		"sig": [["counter", "side", 1], ["shelf", "wall", 5], ["gondola", "floor", 1], ["cafe_table", "floor", 3], ["posters", "wall", 2], ["arcade", "wall", 1]]},
	"photo": {"floor": "#a6a39b", "fk": 16, "wall": "#e6e6e2", "fill": "parts",
		"sig": [["counter", "side", 1], ["photo_booth", "wall", 1], ["posters", "wall", 3], ["shelf", "wall", 2], ["wait_bench", "wall", 1]]},
	"vacuum": {"floor": "#a6a39b", "fk": 17, "wall": "#e2e8ea", "fill": "parts",
		"sig": [["counter", "side", 1], ["vacuums", "wall", 3], ["shelf", "wall", 2], ["workbench", "wall", 1], ["box_stack", "floor", 2]]},
	"clocks": {"floor": "#6e4a2f", "fk": 3, "wall": "#d9cdb8", "fill": "parts",
		"sig": [["counter", "side", 1], ["clock", "wall", 4], ["clock_wall", "wall", 3], ["workbench", "wall", 1], ["china", "wall", 1]]},
	"candy": {"floor": "#f6d6e2", "fk": 16, "wall": "#fff0c8", "fill": "candy",
		"sig": [["counter", "side", 1], ["shelf", "wall", 6], ["gondola", "floor", 2], ["display_case", "floor", 1], ["soda_fountain", "wall", 1]]},
	"taxidermy": {"floor": "#6e4a2f", "fk": 3, "wall": "#b9a88a", "fill": "boxes",
		"sig": [["counter", "side", 1], ["mounts", "wall", 3], ["antlers", "wall", 2], ["fish_mount", "wall", 2], ["workbench", "wall", 1], ["decoys", "wall", 2], ["gun_cabinet", "wall", 1]]},
	"dojo": {"floor": "#b08a5a", "fk": 3, "wall": "#f2efe6", "fill": "trophies",
		"sig": [["dojo_mat", "floor", 2], ["weapons_rack", "wall", 2], ["mirror", "wall", 2], ["dummy", "wall", 2], ["trophy_case", "wall", 1], ["wait_bench", "wall", 1], ["banner", "wall", 1]]},
	"travel": {"floor": "#5a7a94", "fk": 17, "wall": "#e6eef2", "fill": "boxes",
		"sig": [["office_desk", "wall", 2], ["map_wall", "wall", 2], ["globe", "floor", 2], ["posters", "wall", 2], ["wait_bench", "wall", 1], ["plant", "wall", 2]]},
	"tax": {"floor": "#7d7a70", "fk": 17, "wall": "#dcd8cc", "fill": "boxes",
		"sig": [["office_desk", "wall", 3], ["file_cabinets", "wall", 4], ["paper_stack", "floor", 6], ["clock", "wall", 1], ["plant", "wall", 1]]},
	"pet": {"floor": "#c9cbc4", "fk": 16, "wall": "#dcefd6", "fill": "feed",
		"sig": [["counter", "side", 1], ["kennels", "wall", 2], ["bird_cage", "wall", 3], ["shelf", "wall", 3], ["gondola", "floor", 1, {"fill": "toys"}], ["cat_tree", "wall", 1], ["cat", "floor", 2]]},
	"auto": {"floor": "#8d8a82", "fk": 4, "wall": "#cfcabd", "fill": "parts",
		"sig": [["car_lift", "floor", 1], ["counter", "side", 1, {"w": 1.4}], ["tool_chest", "wall", 2], ["workbench", "wall", 1], ["tire_stack", "floor", 3], ["engine", "floor", 1], ["pegboard", "wall", 1], ["shelf", "wall", 2]]},
	"vacant": {"floor": "#8d8a82", "fk": 4, "wall": "#d9d6cc", "fill": "boxes",
		"sig": [["lease_sign", "s", 1], ["ladder_paint", "floor", 1], ["box_stack", "floor", 3], ["paper_stack", "floor", 2]]},
	"storeroom": {"floor": "#8d8a82", "fk": 4, "wall": "#c9c5ba", "fill": "boxes",
		"sig": [["shelf", "wall", 6], ["crates", "wall", 3], ["box_stack", "floor", 6], ["cart", "floor", 1], ["workbench", "wall", 1]]},
}


## The theme of a real (OSM) business name ("" = unknown).
static func theme_of(name: String) -> String:
	var n = name.to_lower()
	if n == "":
		return ""
	var table = [["bank", "bank"], ["treehouse", "toy"], ["toy", "toy"], ["groom", "groom"], ["grill", "diner"], ["mexican", "cantina"],
		["seafood", "cantina"], ["pirate glass", "glass"], ["glass", "glass"], ["tire", "tire"], ["napa", "parts"], ["auto parts", "parts"],
		["storage", "storage"], ["feed", "feed"], ["dollar", "dollar"], ["domino", "pizza"], ["pizza", "pizza"], ["insurance", "office"],
		["hearing", "clinic"], ["shell", "gas"], ["funeral", "parlour"], ["church", "church"], ["school", "school"], ["heifer", "bar"],
		["tavern", "bar"], ["backpack", "outfitter"], ["hardware", "hardware"], ["market", "grocery"], ["coffee", "cafe"], ["cafe", "cafe"],
		["barber", "barber"], ["salon", "barber"], ["thrift", "thrift"], ["pharmacy", "pharmacy"], ["drug", "pharmacy"], ["library", "library"],
		["post office", "post"], ["laundr", "laundromat"], ["bakery", "bakery"], ["book", "books"], ["antique", "antiques"], ["flor", "florist"],
		["restaurant", "diner"], ["diner", "diner"], ["bar", "bar"], ["pet", "pet"], ["auto", "auto"]]
	for t in table:
		if n.contains(t[0]):
			return t[1]
	return "shop"


static var _plans_cache = null
static var _units_mutex := Mutex.new()


## Every box's storefront plans (plan_box), made once: the geometry first,
## then the made-up businesses (FICTION) for the unnamed fronts that have a
## room, in a fixed shuffle; what is left over: vacant units, storerooms,
## offices.
static func _plans() -> Dictionary:
	_units_mutex.lock()
	var have = _plans_cache
	_units_mutex.unlock()
	if have != null:
		return have
	var out = {}
	var unnamed = []
	var n = 0
	for bx in L.BOXES:
		var plans = _plan_geometry(bx, n)
		n += plans.size()
		out[bx.id] = plans
		for u in plans:
			if str(u.name) == "" and float(u.depth) > 0.0:
				unnamed.append(u)
	unnamed.sort_custom(func(a, b): return Finds.mix("unit:" + str(a.key)) < Finds.mix("unit:" + str(b.key)))
	for i in unnamed.size():
		var u: Dictionary = unnamed[i]
		if i < FICTION.size():
			u.sign = FICTION[i][0]
			u.theme = FICTION[i][1]
		else:
			u.theme = ["vacant", "storeroom", "office", "storeroom", "office", "vacant"][Finds.mix("fill:" + str(u.key)) % 6]
	_units_mutex.lock()
	if _plans_cache == null:
		_plans_cache = out
	have = _plans_cache
	_units_mutex.unlock()
	return have


## The rooms behind a box's storefronts (see _plan_geometry), with their
## business: "sign" (the OSM name or a made-up one) and "theme".
static func plan_box(bx: Dictionary) -> Array:
	return _plans().get(bx.id, [])


## The rooms behind a box's storefronts: one entry per unit, in order:
## {"key", "ord", "name", "sign", "theme", "k" (edge), "u0", "u1", "door_x"
## (edge frame), "depth" (0: no room, the storefront stays a closed front),
## "x0", "x1" (the room along the edge), "holes": [[x0, x1, y0, y1]] in the
## edge wall (door first), "panes": [[cx, half width]]}. Pure geometry.
static func _plan_geometry(bx: Dictionary, ord0: int) -> Array:
	var poly: Array = bx.poly
	var n = poly.size()
	var p2 = PackedVector2Array()
	for p in poly:
		p2.append(Vector2(float(p[0]), -float(p[1])))
	var out = []
	var taken = []         # [origin, dir, inward, x0, x1, depth]
	var us: Array = bx.get("units", [])
	for i in us.size():
		var un: Array = us[i]
		var key = "%s/%d" % [bx.id, i]
		var name = str(un[3])
		var info = {"ord": ord0 + i, "name": name, "sign": name, "theme": theme_of(name)}
		var k = int(un[0])
		var a: Vector2 = p2[k]
		var c: Vector2 = p2[(k + 1) % n]
		var len = a.distance_to(c)
		var e = {"key": key, "ord": int(info.ord), "name": str(info.name), "sign": str(info.sign), "theme": str(info.theme), "k": k,
			"depth": 0.0, "holes": [], "panes": [], "u0": 0.0, "u1": 0.0, "door_x": 0.0, "x0": 0.0, "x1": 0.0}
		out.append(e)
		if len < 2.0:
			continue
		var dir = (c - a) / len
		var nrm = Vector2(-dir.y, dir.x)
		var mid = (a + c) * 0.5
		var u0 = -len * 0.5 + float(un[1]) * len
		var u1 = -len * 0.5 + float(un[2]) * len
		var lu = u1 - u0
		var door_x = (u0 + u1) * 0.5 if lu < 5.5 else u0 + minf(1.6, lu * 0.25)
		e.u0 = u0
		e.u1 = u1
		e.door_x = door_x
		var x0 = u0 + 0.45
		var x1 = u1 - 0.45
		if x1 - x0 < MIN_W or door_x - 0.62 < x0 or door_x + 0.62 > x1:
			continue
		if not Geometry2D.is_point_in_polygon(mid + dir * door_x - nrm * 1.0, p2):
			continue       # (an outline wound the other way: leave it closed)
		if _at_a_house(mid + dir * door_x + nrm * 1.0, false) or _at_a_house(mid + dir * door_x + nrm * 2.2, false) \
				or (name == "" and _at_a_house(mid + dir * door_x + nrm * 0.9, true)):
			continue       # the front faces somebody's house wall or garden fence, not a street: it stays a closed front
		var dmax = clampf(maxf(lu * 1.2, 5.0), 4.0, 11.0)
		var depth = 0.0
		var d = dmax
		while d >= MIN_D:
			if _fits(p2, mid, dir, -nrm, x0 - 0.42, x1 + 0.42, WALL_T + d + 0.42, taken):
				depth = d
				break
			d -= 0.5
		if depth <= 0.0:
			continue
		e.depth = depth
		e.x0 = x0
		e.x1 = x1
		taken.append([mid, dir, -nrm, x0 - 0.2, x1 + 0.2, WALL_T + depth + 0.2])
		e.holes.append([door_x - 0.5, door_x + 0.5, FLOOR_Y, 2.45])
		for seg in [[maxf(u0 + 0.4, x0 + 0.1), door_x - 0.75], [door_x + 0.75, minf(u1 - 0.4, x1 - 0.1)]]:
			var sw = float(seg[1]) - float(seg[0])
			if sw < 0.7:
				continue
			var np = maxi(1, int(ceil(sw / 2.4)))
			var pw = (sw - (np - 1) * 0.08) / np
			for q in np:
				var px0 = float(seg[0]) + q * (pw + 0.08)
				e.holes.append([px0, px0 + pw, 0.6, 2.7])
				e.panes.append([px0 + pw * 0.5, pw * 0.5])
	return out


static var _houses = null


## True if the town-frame point (x, z = -v) is within a metre of a house,
## garage or wing, or (yard) inside a house lot (OSM has a few shops whose
## "street" side is a neighbour's wall or garden: those stay closed fronts).
static func _at_a_house(p: Vector2, yard: bool) -> bool:
	_units_mutex.lock()
	if _houses == null:
		var fps = []
		for f in L.local_footprints():
			if str(f[0]).begins_with("house_") or str(f[0]).begins_with("garage_") or str(f[0]).begins_with("wing"):
				fps.append([Vector2(float(f[1]), -float(f[2])), float(f[3]) + 1.0, float(f[4]) + 1.0, float(f[6])])
		var ys = []
		for lot in L.LOTS:
			ys.append([L.lot_xform(lot).affine_inverse(), float(lot.u0), float(lot.u1), float(lot.v0) + 0.3, float(lot.v1)])
		_houses = [fps, ys]
	var fl: Array = _houses[0]
	var yl: Array = _houses[1]
	_units_mutex.unlock()
	if yard:
		# Inside a house lot (its fence runs along the edge).
		var p3 = Vector3(p.x, 0, p.y)
		for y in yl:
			var l: Vector3 = (y[0] as Transform3D) * p3
			if l.x > float(y[1]) and l.x < float(y[2]) and -l.z > float(y[3]) and -l.z < float(y[4]):
				return true
		return false
	for f in fl:
		var q = (p - (f[0] as Vector2)).rotated(float(f[3]))
		if absf(q.x) < float(f[1]) and absf(q.y) < float(f[2]):
			return true
	return false


## True if the strip x0..x1 along `dir` from `mid`, `depth` deep along
## `inward`, lies inside the outline and clear of the rooms already taken.
static func _fits(p2: PackedVector2Array, mid: Vector2, dir: Vector2, inward: Vector2, x0: float, x1: float, depth: float, taken: Array) -> bool:
	var nx = maxi(2, int(ceil((x1 - x0) / 0.5)))
	var nz = maxi(2, int(ceil(depth / 0.5)))
	for i in nx + 1:
		for j in nz + 1:
			if i > 0 and i < nx and j > 0 and j < nz and (i % 2 == 1 or j % 2 == 1):
				continue
			var x = lerpf(x0, x1, float(i) / nx)
			var z = lerpf(0.06, depth, float(j) / nz)
			var p = mid + dir * x + inward * z
			if not Geometry2D.is_point_in_polygon(p, p2):
				return false
			for t in taken:
				var q = p - (t[0] as Vector2)
				var qx = q.dot(t[1])
				var qz = q.dot(t[2])
				if qx > float(t[3]) and qx < float(t[4]) and qz > 0.0 and qz < float(t[5]):
					return false
	# No corner of the outline, and no corner of a taken room, inside the strip.
	var pts = Array(p2)
	for t in taken:
		for cx in [t[3], t[4]]:
			for cz in [0.05, t[5]]:
				pts.append((t[0] as Vector2) + (t[1] as Vector2) * float(cx) + (t[2] as Vector2) * float(cz))
	for v in pts:
		var q = (v as Vector2) - mid
		var qx = q.dot(dir)
		var qz = q.dot(inward)
		if qx > x0 + 0.02 and qx < x1 - 0.02 and qz > 0.08 and qz < depth - 0.02:
			return false
	return true


static func theme(id: String) -> Dictionary:
	return THEMES.get(id, THEMES.shop)


## Room height for a box `hgt` tall.
static func room_h(hgt: float) -> float:
	return minf(hgt - 0.3, 3.3) - FLOOR_Y


## The static part of one shop room, drawn into the block's mesh through
## `ex` (the edge frame: x along the wall, +z out of it, y = 0 the box's
## floor level): the floor, the side and back walls, the ceiling with its
## light panels, paint on the inside of the front wall, the open door leaf,
## the glazing. Collides. Returns the room's frame in the edge frame.
static func shell(ex, u: Dictionary, hgt: float, trim: Color) -> Transform3D:
	var th = theme(str(u.theme))
	var W = float(u.x1) - float(u.x0)
	var D = float(u.depth)
	var H = room_h(hgt)
	var rf = Transform3D(Basis(), Vector3((float(u.x0) + float(u.x1)) * 0.5, FLOOR_Y, -WALL_T))
	var rx = ex.at(rf)
	rx.collide_default = true
	var fcol = RK.K(rx, th.floor, int(th.get("fk", RK.K_TILE)))
	var wcol = RK.K(rx, th.wall, RK.K_PLASTER)
	var ccol = RK.K(rx, "#f2efe6", RK.K_PLASTER)
	rx.cube(-W * 0.5 - 0.12, W * 0.5 + 0.12, -0.1, 0.0, -D - 0.12, 0.0, fcol, true)
	rx.cube(-W * 0.5 - 0.12, W * 0.5 + 0.12, H, H + 0.1, -D - 0.12, 0.0, ccol, true)
	rx.cube(-W * 0.5 - 0.12, -W * 0.5, 0.0, H, -D - 0.12, 0.0, wcol, true)
	rx.cube(W * 0.5, W * 0.5 + 0.12, 0.0, H, -D - 0.12, 0.0, wcol, true)
	rx.cube(-W * 0.5, W * 0.5, 0.0, H, -D - 0.12, -D, wcol, true)
	var hs = []
	for hh in u.holes:
		hs.append([float(hh[0]) - rf.origin.x - 0.02, float(hh[1]) - rf.origin.x + 0.02, float(hh[2]) - FLOOR_Y - 0.02, float(hh[3]) - FLOOR_Y + 0.02])
	rx.wall_x(-0.009, -W * 0.5, W * 0.5, 0.0, H, 0.016, hs, wcol, false)
	# The door stands open, swung inside.
	var dx = float(u.door_x) - rf.origin.x
	var ang = deg_to_rad(80.0)
	var hinge = Vector3(dx - 0.5 + 0.03, 0.0, -0.04)
	rx.box(Vector3(0.96, 2.25, 0.05), hinge + Vector3(cos(ang), 0, -sin(ang)) * 0.48 + Vector3(0, 1.14, 0), RK.K(rx, "#3a2a20", RK.K_PAINTED_WOOD), Vector3(0, 80.0, 0), true)
	rx.box(Vector3(0.7, 1.5, 0.056), hinge + Vector3(cos(ang), 0, -sin(ang)) * 0.48 + Vector3(0, 1.3, 0), Color("#24303a"), Vector3(0, 80.0, 0), false)
	# Display windows: breakable panes (solid until broken), mullions between.
	var ps: Array = u.panes
	for i in ps.size():
		var cx = float(ps[i][0])
		var hw = float(ps[i][1])
		Breakable.add(ex, "window", Transform3D(Basis(), Vector3(cx, 1.65, 0.035)), {"ctx": "window", "half": Vector3(hw, 1.05, 0.06), "visual": true, "solid": true})
		# The lit shop seen from the street at night: a "curtain" (vertex
		# alpha 0, town_night.gdshader) that is not there by day or from close by.
		ex.cube(cx - hw, cx + hw, 0.6, 2.7, -WALL_T - 0.12, -WALL_T - 0.1, Color(1.0, 0.82, 0.54, 0.0), false, "night")
	return rf


static func _item(room, it: Array, pal: Dictionary, r: RandomNumberGenerator, budget: Array) -> bool:
	var name: String = it[0]
	var where: String = it[1]
	var o: Dictionary = (it[3] as Dictionary).duplicate() if it.size() > 3 else {}
	o["ctx"] = "shop"
	if o.has("brk") and budget[0] <= 0:
		o.erase("brk")
	var sides
	match where:
		"wall":
			sides = "any"
		"side":
			sides = ["w", "e"] if r.randf() < 0.5 else ["e", "w"]
		"floor":
			sides = "floor"
		_:
			sides = [where]
	var ok = false
	if name == "cat":
		var res = room.put_floor(0.4, 0.5, 0.35, {"gap": 0.1, "wall": 0.2})
		if not res.is_empty():
			RK.cat(res.x, Vector3(0, 0, 0.25), r.randf() * TAU, Color.from_hsv(0.07, r.randf_range(0.0, 0.7), r.randf_range(0.2, 0.95)), true)
			ok = true
	elif name == "bar_set":
		# The back bar on the wall, the bar and its stools in front of it.
		var bw = clampf(maxf(room.r.size.x, room.r.size.y) - 2.2, 2.0, 4.2)
		var res = room.put(sides, bw, 2.25, 2.1, {})
		if not res.is_empty():
			RK.prop("back_bar", res.x, r, pal, {"ctx": "shop", "w": bw})
			RK.prop("bar", res.x.at(Transform3D(Basis(), Vector3(0, 0, 1.05))), r, pal, {"ctx": "shop", "w": bw})
			ok = true
	elif name == "barber_set":
		var res = room.put(sides, 1.3, 2.0, 2.0, {})
		if not res.is_empty():
			RK.prop("mirror_station", res.x, r, pal, {"ctx": "shop"})
			RK.prop("barber_chair", res.x.at(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, 1.75))), r, pal, {"ctx": "shop"})
			ok = true
	else:
		if where == "floor":
			o["gap"] = float(o.get("gap", 0.5))
			o["wall"] = 0.9 if name in ["gondola", "display_case", "car_lift", "pool_table", "clothes_rack"] else 0.5
		ok = not RK.place(room, name, sides, pal, o).is_empty()
	if ok and o.has("brk"):
		budget[0] -= 4
	return ok


## Rows of pews / school desks facing the back wall.
static func _grid(room, name: String, count: int, pal: Dictionary, r: RandomNumberGenerator) -> int:
	var sz: Array = RK.SIZES[name]
	var w = float(sz[0])
	var d = float(sz[1]) + 0.55
	var rr: Rect2 = room.r
	var cols = clampi(int((rr.size.x - 1.6) / (w + 0.5)), 1, 3)
	var made = 0
	var z = rr.position.y + 2.3
	while z + d < rr.end.y - 1.6 and made < count:
		for c in cols:
			var cx = rr.get_center().x + (c - (cols - 1) * 0.5) * (w + 0.9)
			var rc = Rect2(cx - w * 0.5, z, w, d - 0.3)
			if not room.is_free(rc, 0.05):
				continue
			room.reserve(rc, float(sz[2]))
			# Facing the back wall: the prop's own back is toward the door.
			var xf = Transform3D(Basis(Vector3.UP, PI), Vector3(cx, room.y, z + d - 0.3))
			RK.prop(name, room.x.at(xf), r, pal, {"ctx": "shop"})
			made += 1
		z += d + 0.25
	return made


## Furnish one shop room. x: XB in the room frame (origin: the middle of the
## front wall's inner face on the floor, +z out of the door). plan: {"key",
## "theme", "sign", "seed"}; sh: {"w", "d", "h", "door": [x, width, height],
## "wins": [[x0, x1, y0, y1]]}. Returns the same kind of info as
## home_kit.furnish.
static func furnish(x, plan: Dictionary, sh: Dictionary, finds: Dictionary) -> Dictionary:
	var W: float = sh.w
	var D: float = sh.d
	var H: float = sh.h
	var th = theme(str(plan.theme))
	var r = RandomNumberGenerator.new()
	r.seed = Finds.mix("shop:" + str(plan.key)) + 5
	var ix = x.at(Transform3D.IDENTITY)
	ix.collide_default = false
	var pal = RK.palette(ix, {"fill": th.fill, "paint": th.wall, "paint2": th.wall,
		"sofa": ["#5b6f8f", "#7b2d26", "#3a5f4a", "#6a5a8f"][r.randi() % 4], "accent": ["#c0453a", "#d9a441", "#2f6f8f"][r.randi() % 3]})
	var info = {"arch": str(plan.theme), "layout": "shop", "pal": "", "lights": [], "stash": {}, "oneoff": {}}
	var room = RK.Room.new(ix, Rect2(-W * 0.5, -D, W, D), 0.0, H, r, "shop")
	var dx = float(sh.door[0])
	room.block("s", dx - 0.65, dx + 0.65, 0.0)
	room.keep(Rect2(dx - 0.8, -1.9, 1.6, 1.9))
	for wn in sh.wins:
		room.block("s", float(wn[0]) - 0.05, float(wn[1]) + 0.05, float(wn[2]))
	# A one-off first, then the theme's furniture.
	if finds.get("oneoff") is Dictionary and not (finds.oneoff as Dictionary).is_empty():
		ix.b.no_pieces = true        # (a secret's furniture never breaks)
		info.oneoff = Finds.build_oneoff(str(finds.oneoff.id), {"x": ix, "xs": x, "room": room, "pub": room, "bed": null, "rng": r, "pal": pal,
			"w": W, "d": D, "attic_y": -1.0, "kit": "shop", "info": info})
		ix.b.no_pieces = false
		info.oneoff["room"] = room.center()
	var budget = [28]
	var counter = {}
	for it in th.sig:
		var n = int(it[2])
		if it[1] == "grid":
			_grid(room, it[0], n, pal, r)
			continue
		# Bigger rooms take the full count, small ones what fits.
		for k in n:
			if it[0] == "counter" and counter.is_empty():
				var o: Dictionary = (it[3] as Dictionary).duplicate() if it.size() > 3 else {}
				o["ctx"] = "shop"
				var sides = [it[1]] if it[1] in ["n", "s"] else (["w", "e"] if dx > 0.0 else ["e", "w"])
				counter = RK.place(room, "counter", sides + ["n", "w", "e"], pal, o)
				continue
			if not _item(room, it, pal, r, budget):
				break
	# Fill what is left of the walls and the floor with the theme's shelves.
	if not str(plan.theme) in ["vacant", "church", "school", "dojo", "bank", "office", "tax", "travel", "parlour", "bar", "laundromat", "arcade"]:
		for k in clampi(int((W + D) / 2.5), 0, 6):
			if RK.place(room, "shelf", "any", pal, {"ctx": "shop"}).is_empty():
				break
		for k in clampi(int(W * D / 22.0) - 1, 0, 4):
			if RK.place(room, "gondola", "floor", pal, {"ctx": "shop", "gap": 0.6, "wall": 1.0}).is_empty():
				break
	for k in clampi(int((W + D) / 5.0), 1, 3):
		var res = room.put("any", 0.62, 0.06, 1.85, {"flat": true, "from": 1.25})
		if not res.is_empty():
			Breakable.picture(res.x, Vector3(0, 1.6, 0), 0.0, r.randi(), "shop")
	var nl = clampi(int(W * D / 30.0) + 1, 1, 2)
	for k in nl:
		var lz = -D * (k + 0.5) / nl
		info.lights.append(Vector3(0.0, H - 0.6, lz))
		ix.glow(-minf(W * 0.3, 1.2), minf(W * 0.3, 1.2), H - 0.03, H, lz - 0.2, lz + 0.2, Color("#fff4d6"), "lamp")
	# --- The stash ----------------------------------------------------------------------------
	if finds.get("stash") is Dictionary and not (finds.stash as Dictionary).is_empty():
		var type = str(finds.stash.type)
		if type == "safe":
			var res = room.put("any", 0.62, 0.06, 1.85, {"flat": true, "from": 1.25})
			if not res.is_empty():
				Breakable.picture(res.x, Vector3(0, 1.55, 0), 0.0, r.randi(), "shop")
				var set = ix.b.target.get_node_or_null("breakables")
				res.x.cube(-0.2, 0.2, 1.38, 1.72, 0.0, 0.022, pal.steel, false)
				res.x.cube(-0.04, 0.04, 1.51, 1.59, 0.022, 0.03, pal.gold, false)
				info.stash = {"pos": (res.xf as Transform3D) * Vector3(0, 1.55, 0.16), "spot": "safe", "picture": (set.items.size() - 1) if set != null else -1, "set": set}
		if info.stash.is_empty() and type != "backroom" and not counter.is_empty():
			var cw = float(RK.SIZES.counter[0])
			info.stash = {"pos": (counter.xf as Transform3D) * Vector3(cw * 0.5 - 0.95, 1.1, 0.34), "spot": "till", "picture": -1}
		if info.stash.is_empty():
			var best = null
			for t in room.tops:
				if (t[0] as Vector3).y < H - 0.35:
					best = t[0]
					break
			if best != null:
				info.stash = {"pos": (best as Vector3) + Vector3(0, 0.1, 0), "spot": "backroom", "picture": -1}
			else:
				# On the floor against a wall, where nothing stands (the back
				# corner itself is under the bar or a shelf in some rooms: a
				# stash nobody could touch).
				var spot = room.put(["n", "w", "e", "s"], 0.5, 0.5, 0.3, {"corner": true})
				if spot.is_empty():
					spot = room.put_floor(0.5, 0.5, 0.3, {"gap": 0.05, "wall": 0.1, "tries": 40})
				if spot.is_empty():
					info.stash = {"pos": Vector3(-W * 0.5 + 0.3, 0.14, -D + 0.3), "spot": "corner", "picture": -1}
				else:
					var fc: Vector2 = (spot.rect as Rect2).get_center()
					info.stash = {"pos": Vector3(fc.x, 0.14, fc.y), "spot": "corner", "picture": -1}
	# Furniture a find stands on or in does not break (it stays reachable).
	Furniture.keep(ix.b, [info.stash.get("pos"), info.oneoff.get("pos")])
	return info
