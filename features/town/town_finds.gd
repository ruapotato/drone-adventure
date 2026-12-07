extends RefCounted
## Treasure and secrets that exist only inside Sutherlin's houses and shops.
##
## Stashes: about a third of the houses and most shops hold one small
## treasure in a believable spot (a crystal jar on a shelf, a coin tin under
## the bed or the stairs, a wall safe behind a picture you have to break, a
## box in the attic, the till). Which house has what is decided by its lot
## id alone (house_stash / shop_stash). One-time, modest (4 to 20 crystals:
## docs/ECONOMY.md's anti-farm rule), saved as two bitsets.
##
## One-offs: ONEOFFS, hand-authored secrets each built into ONE house or
## shop (by lot id or by the shop's sign). Found by flying up to them, or
## by what the entry says (fly the loop, hover, thread the gates...);
## toasted, paid once (ONEOFF_REWARD) and saved by id.
##
## Saved in drone.inventory["town_finds"]: {"v": 1, "h": hex bitset over
## town_layout LOTS (stash taken), "s": hex bitset over the shop units,
## "one": [one-off ids]}.
##
## Static, worker-thread safe: town.gd's interior worker calls build_oneoff
## and draws the stash spots; the manager half lives in town.gd.

const RK = preload("res://features/town/room_kit.gd")
const XB = preload("res://features/town/xb.gd")
const Builder = preload("res://features/indoor/builder.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const ANIM_PATH := "res://features/town/find_anim.gd"

const SAVE_KEY := "town_finds"
const HOUSE_PCT := 36              # houses with a stash
const SHOP_PCT := 62               # shop units with a stash
const STASH_VALUES := [4, 5, 6, 8, 10, 12, 15]
const ONEOFF_REWARD := 30

const STASH_TEXT := {"jar": "a crystal jar up on the shelf", "bed": "a coin tin under the bed", "stairs": "a coin tin under the stairs",
	"safe": "a wall safe behind the picture", "attic": "a dusty box in the attic", "corner": "a coin tin in the corner",
	"till": "the lucky crystal in the till", "backroom": "a forgotten box on the top shelf"}

## at: a lot id (town_layout LOTS) or "shop:<sign>". name: the toast's
## title. text: what the pilot sees. hint: shown once on coming near, for
## the ones that want something done.
const ONEOFFS := [
	{"id": "train_set", "at": "h593", "name": "The Sutherlin & Umpqua Line", "text": "All aboard! The 4:15 to the sofa is running again.",
		"hint": "A model railway. Fly a lap round the track and see what happens."},
	{"id": "conspiracy_wall", "at": "h913", "name": "The Wall", "text": "Red string, cow photos and one word: GLONK. Somebody has been paying attention."},
	{"id": "bookcase_room", "at": "h204", "name": "The Room Behind the Bookcase", "text": "One book is missing, and there is a room behind the gap.",
		"hint": "That bookcase is deeper than the wall. One book is missing..."},
	{"id": "jackalope", "at": "h145", "name": "The Jackalope", "text": "Lepus cornutus, shot (it says) in 1962. The plaque spells 'genuine' wrong."},
	{"id": "tomato_closet", "at": "h494", "name": "The 'Tomato' Closet", "text": "Grow lights, foil, a fan. They really are tomatoes. Prize-winning ones."},
	{"id": "wrong_clocks", "at": "h820", "name": "The Wall of Clocks", "text": "Twenty-three clocks, twenty-three opinions. One is running backwards."},
	{"id": "glonk_radio", "at": "h352", "name": "Forty Metres, After Dark", "text": "kzzt... 'glonk. glonk? GLONK.' The Glonk are on the ham bands tonight.",
		"hint": "The radio is on. Hover by the speaker and listen."},
	{"id": "blanket_fort", "at": "a3", "name": "Fort NO DRONES", "text": "You are in direct violation of the sign. Worth it: there are snacks."},
	{"id": "fridge_cat", "at": "h101", "name": "Chairman Meow", "text": "SWAT! The cat on the fridge has been waiting all day for exactly this.",
		"hint": "There is a cat on the fridge. It is watching you very closely."},
	{"id": "bowling_shrine", "at": "h402", "name": "The Shrine of the Perfect Game", "text": "300, on 14 March 1987. The ball has not been touched since."},
	{"id": "gnome_council", "at": "h155", "name": "The Gnome Council", "text": "The council is in session. The motion to ban drones passes 7 to 0."},
	{"id": "disco_den", "at": "h882", "name": "Studio 541", "text": "A mirror ball, a light-up floor and nobody home. The party never left."},
	{"id": "bigfoot_casts", "at": "h226", "name": "The Evidence Room", "text": "Plaster casts, blurry photos and a size 22 costume. 'Research purposes.'"},
	{"id": "rubber_ducks", "at": "h79", "name": "The Duck Bath", "text": "One bathtub. Four hundred rubber ducks. They are all facing you."},
	{"id": "tiny_town", "at": "h479", "name": "Sutherlin, 1:87", "text": "The whole of Main Street on a table, with a tiny drone on a wire. It is you."},
	{"id": "whoop_track", "at": "h322", "name": "The Rival's Living-Room Track", "text": "Three gates, clean. Somebody in this house flies, and now they know you do.",
		"hint": "Three whoop gates set up indoors. Thread all three."},
	{"id": "velvet_king", "at": "h568", "name": "The King, on Velvet", "text": "A black velvet painting, two candles and a pair of blue suede shoes."},
	{"id": "pickle_wall", "at": "h666", "name": "The Pickle Archive", "text": "Dill, 1987 to today, in order. Do NOT break the 1987."},
	{"id": "sock_museum", "at": "h366", "name": "The Museum of Lost Socks", "text": "Every sock the dryer ever gave back, framed. Admission by donation (one sock)."},
	{"id": "upside_down", "at": "h478", "name": "The Upside-Down Room", "text": "The furniture is on the ceiling. Nobody will say why."},
	{"id": "hamster_castle", "at": "h243", "name": "Castle Nibbles", "text": "Four towers, a drawbridge and a wheel. His Majesty is doing his laps."},
	{"id": "glonk_egg", "at": "h804", "name": "The Egg in the Shoebox", "text": "It glows, it hums and somebody knitted it a hat."},
	{"id": "pizza_tower", "at": "h90", "name": "The Leaning Tower of Pizza", "text": "Sixty-one boxes and a flag. An architectural wonder of Sutherlin."},
	{"id": "squirrel_poker", "at": "h646", "name": "Squirrels Playing Poker", "text": "Taxidermy. The one on the left is clearly bluffing."},
	{"id": "ukulele_wall", "at": "h423", "name": "Ninety-Nine Ukuleles", "text": "And not one of them in tune."},
	{"id": "doll_audience", "at": "h365", "name": "The Audience", "text": "Forty porcelain dolls. They were all facing the window a second ago."},
	{"id": "aquarium_wall", "at": "h483", "name": "The Living Room Reef", "text": "A wall of glowing water, one tiny diver, one very smug goldfish."},
	{"id": "time_capsule", "at": "h799", "name": "DO NOT OPEN UNTIL 2046", "text": "A time capsule, taped shut, with a crayon drawing of a drone on the lid."},
	{"id": "moon_room", "at": "h240", "name": "Tranquility Base", "text": "Craters on the floor, stars on the walls and a lander made of kitchen foil."},
	{"id": "the_still", "at": "h273", "name": "Grandpa's Science Project", "text": "Copper, coils and jars marked XXX. 'It is for the lawnmower.'"},
	{"id": "brick_city", "at": "h348", "name": "Brickopolis", "text": "A city of ten thousand bricks, and one dinosaur with plans for it."},
	{"id": "sourdough", "at": "h193", "name": "Gerald", "text": "The sourdough starter got out of its jar in 2019. It has a name and, now, eyes."},
	# --- shops
	{"id": "bank_vault", "at": "shop:Banner Bank", "name": "The Vault Was Open", "text": "Deposit boxes floor to ceiling, and somebody left the big door ajar.",
		"hint": "The vault door is ajar..."},
	{"id": "pen_chain", "at": "shop:Umpqua Bank", "name": "The Pen on the Chain", "text": "Forty metres of chain, so that nobody steals the pen. The pen is gone."},
	{"id": "toy_robot", "at": "shop:Tim's Treehouse", "name": "Sir Clanksalot", "text": "A two-metre tin robot. His head follows you round the shop."},
	{"id": "champion_poodle", "at": "shop:Sutherlin Pets Grooming", "name": "Best in Show", "text": "Six pompoms, four rosettes, zero dignity. Her name is Duchess Fluffington."},
	{"id": "navigator_burger", "at": "shop:GPS Grill", "name": "The Navigator", "text": "Nine patties tall. Finish it and your photo goes on the wall. The wall is empty."},
	{"id": "tire_throne", "at": "shop:Les Schwab Tire Center", "name": "The Tire Throne", "text": "All-season radials and a hubcap crown. Long may you roll."},
	{"id": "chick_brooder", "at": "shop:Central Feed & Supply", "name": "Peep Show", "text": "A dozen chicks under a red lamp, all peeping at once at the big loud bird."},
	{"id": "ship_bottle", "at": "shop:Pirate Glass", "name": "The Ship in the Bottle", "text": "A bottle the size of a canoe, a galleon inside it, and a chest that glows."},
	{"id": "mech_heifer", "at": "shop:The Salty Heifer", "name": "The Mechanical Heifer", "text": "Eight seconds is the record. She bucks whenever something small flies past.",
		"hint": "Is that a rodeo machine?"},
	{"id": "eternal_hotdog", "at": "shop:Shell", "name": "The Eternal Hot Dog", "text": "It has been turning on that roller since 1997. It is load-bearing now."},
	{"id": "domino_run", "at": "shop:Domino's", "name": "The Other Dominoes", "text": "Somebody set up three hundred real ones behind the counter. Do. Not. Sneeze."},
	{"id": "almost_fixed", "at": "shop:NAPA Auto Parts", "name": "Almost Fixed", "text": "An engine on a stand since 1998, and a tray of the bolts that were left over."},
	{"id": "two_dollar", "at": "shop:Dollar General", "name": "The Two-Dollar Item", "text": "Under a spotlight, behind a rope: the one thing in the shop that costs two dollars."},
	{"id": "lost_found", "at": "shop:Sutherlin School District 130", "name": "Lost and Found Mountain", "text": "Forty years of single mittens, and on the summit a confiscated drone."},
	{"id": "lamp_unit", "at": "shop:Busy B Mini Storage", "name": "Unit 7", "text": "The door is up. Inside: nothing but lamps, all of them on."},
	{"id": "claims_wall", "at": "shop:Farmers Insurance", "name": "The Wall of Claims", "text": "Claim 4471: 'tiny helicopter versus wedding cake'. You know nothing about that."},
	{"id": "big_ear", "at": "shop:Hearing Aid Center", "name": "The Big Ear", "text": "A two-metre ear. Fly close and whisper something nice."},
	{"id": "backpack_king", "at": "shop:Backpack King", "name": "His Majesty", "text": "The King himself: one mannequin, a crown and fourteen backpacks."},
	{"id": "sombrero_lobster", "at": "shop:Cancun Mexican & Seafood", "name": "Don Pinza", "text": "The lobster in the tank wears a tiny sombrero and answers to nobody."},
]


static func oneoff_def(id: String) -> Dictionary:
	for o in ONEOFFS:
		if o.id == id:
			return o
	return {}


## The one-off built into the house / shop `at` ({} = none).
static func oneoff_at(at: String) -> Dictionary:
	for o in ONEOFFS:
		if o.at == at:
			return o
	return {}


# =====================================================================================
# Stash rules
# =====================================================================================

## A well-mixed number from a string (String.hash() of "h101", "h102"...
## comes out nearly consecutive: no good for "one house in three").
static func mix(key: String) -> int:
	return key.md5_text().substr(0, 7).hex_to_int()


## {} or {"type": "jar" | "tin" | "safe" | "attic", "value"} for a house.
static func house_stash(lot_id: String, kit: String, enter := "") -> Dictionary:
	if enter != "":
		return {}       # the four hand-made houses have their own secrets
	var h = mix("stash:" + lot_id)
	if h % 100 >= HOUSE_PCT:
		return {}
	var type: String = ["jar", "tin", "safe", "attic", "jar", "tin"][(h / 100) % 6]
	if type == "attic" and not (kit in ["cape", "farm"]):
		type = "safe"
	var v = int(STASH_VALUES[(h / 600) % STASH_VALUES.size()]) + (5 if type in ["safe", "attic"] else 0)
	return {"type": type, "value": v}


## {} or {"type": "till" | "backroom" | "safe", "value"} for a shop unit
## (key: "<box id>/<unit index>").
static func shop_stash(key: String) -> Dictionary:
	var h = mix("stash:" + key)
	if h % 100 >= SHOP_PCT:
		return {}
	var type: String = ["till", "backroom", "till", "safe"][(h / 100) % 4]
	return {"type": type, "value": int(STASH_VALUES[(h / 400) % STASH_VALUES.size()]) + (5 if type == "safe" else 0)}


# =====================================================================================
# Bitsets (hex strings: 4 flags a character)
# =====================================================================================

static func bit_get(hex: String, i: int) -> bool:
	var c = i >> 2
	if i < 0 or c >= hex.length():
		return false
	return ((hex.substr(c, 1).hex_to_int() >> (i & 3)) & 1) == 1


static func bit_set(hex: String, i: int) -> String:
	if i < 0:
		return hex
	var c = i >> 2
	if hex.length() <= c:
		hex += "0".repeat(c + 1 - hex.length())
	var v = hex.substr(c, 1).hex_to_int() | (1 << (i & 3))
	return hex.substr(0, c) + ("%x" % v) + hex.substr(c + 1)


static func bit_count(hex: String) -> int:
	var n = 0
	for k in hex.length():
		var v = hex.substr(k, 1).hex_to_int()
		n += (v & 1) + ((v >> 1) & 1) + ((v >> 2) & 1) + ((v >> 3) & 1)
	return n


## drone.inventory["town_finds"], made valid.
static func save_of(inv: Dictionary) -> Dictionary:
	var t = inv.get(SAVE_KEY)
	if not (t is Dictionary):
		t = {"v": 1}
		inv[SAVE_KEY] = t
	for k in ["h", "s"]:
		if not (t.get(k) is String):
			t[k] = ""
	if not (t.get("one") is Array):
		t["one"] = []
	return t


# =====================================================================================
# One-offs (worker thread)
# =====================================================================================

## A place for something w x d x h in the feature room: against a wall,
## else free on the floor, else (a room too full or too small) its middle.
static func _spot(c: Dictionary, w: float, d: float, h: float, opts := {}) -> Dictionary:
	var room = c.room
	var res: Dictionary = room.put("any", w, d, minf(h, room.h), opts)
	if res.is_empty() and c.get("pub") != null and c.pub != room:
		res = c.pub.put("any", w, d, minf(h, c.pub.h), opts)
		if not res.is_empty():
			room = c.pub
	if res.is_empty():
		res = room.put_floor(w, d, h, {"gap": 0.05, "wall": 0.1, "tries": 40})
	if res.is_empty():
		var ctr: Vector3 = room.center()
		var xf = Transform3D(Basis(), ctr - Vector3(0, 0, d * 0.5))
		res = {"x": room.x.at(xf), "xf": xf, "rect": Rect2(ctr.x - w * 0.5, ctr.z - d * 0.5, w, d)}
		room.reserve(res.rect, h)
	res["room"] = room
	return res


## A separate little mesh that moves (find_anim.gd): returns [node, XB to
## draw it with (pivot at the origin), its builder (call finish())].
static func _anim(c: Dictionary, name: String, pivot: Vector3, mode: String, params := {}) -> Array:
	var n = Node3D.new()
	n.set_script(load(ANIM_PATH))
	n.name = "anim_" + name
	n.position = pivot
	n.mode = mode
	n.params = params
	c.x.b.target.add_child(n)
	var b = Builder.new(n, null, 5)
	b.jitter = 0.0
	b.visibility_end = 45.0
	return [n, XB.new(b, Transform3D.IDENTITY), b]


static func _label(px, text: String, pos: Vector3, size := 0.004, col := Color(0.12, 0.1, 0.1)) -> void:
	var l: Label3D = px.label(text, pos, 0.0, size, col)
	l.outline_size = 0
	l.font_size = 48
	l.visibility_range_end = 14.0


static func _table(px, w: float, d: float, h: float, col: Color) -> void:
	px.cube(-w * 0.5, w * 0.5, h - 0.05, h, 0.0, d, col)
	for lx in [-w * 0.5 + 0.04, w * 0.5 - 0.1]:
		for lz in [0.04, d - 0.1]:
			px.cube(lx, lx + 0.06, 0.0, h - 0.05, lz, lz + 0.06, col)
	RK.solid(px, w, h, d)


## Builds one-off `id` into the room c.room. c: {"x": XB (draws only),
## "xs": XB (collides), "room", "pub", "bed", "rng", "pal", "w", "d",
## "attic_y" (-1: no attic), "info"}. Returns the trigger: {"id", "pos"
## (building frame), "r", "type": near | hover | loop | gates | swat,
## "pts", "hold", "anim" (node name), "anim_when": near | found}.
static func build_oneoff(id: String, c: Dictionary) -> Dictionary:
	var r: RandomNumberGenerator = c.rng
	var pal: Dictionary = c.pal
	var t = {"id": id, "type": "near", "r": 1.3, "pos": Vector3.ZERO}
	match id:
		"train_set":
			var s = _spot(c, 2.3, 1.5, 1.0)
			var px = s.x
			_table(px, 2.3, 1.5, 0.8, pal.wood)
			px.cube(-1.1, 1.1, 0.8, 0.81, 0.05, 1.45, Color("#5f8a4a"))
			for k in 28:
				var a = k * TAU / 28.0
				px.box(Vector3(0.05, 0.012, 0.16), Vector3(cos(a) * 0.9, 0.816, 0.75 + sin(a) * 0.52), pal.wood_d, Vector3(0, -rad_to_deg(atan2(cos(a) * 0.52, -sin(a) * 0.9)) + 90.0, 0))
			px.cube(-0.25, 0.1, 0.81, 0.95, 0.6, 0.85, Color("#c0392b"))
			px.cube(-0.28, 0.13, 0.95, 1.0, 0.57, 0.88, pal.dark)
			for k in 4:
				px.cube(0.3 + k * 0.12, 0.34 + k * 0.12, 0.81, 0.93 + (k % 2) * 0.05, 0.9, 0.94, pal.green_d)
			var an = _anim(c, "train", (s.xf as Transform3D) * Vector3(0, 0.83, 0.75), "orbit", {"rx": 0.9, "rz": 0.52, "speed": 1.6,
				"basis": (s.xf as Transform3D).basis})
			var ax = an[1]
			ax.cube(-0.05, 0.05, 0.0, 0.09, -0.12, 0.1, Color("#1c1c1c"))
			ax.cube(-0.045, 0.045, 0.09, 0.14, -0.12, -0.04, Color("#c0392b"))
			ax.cube(-0.02, 0.02, 0.09, 0.15, 0.03, 0.07, Color("#1c1c1c"))
			ax.cube(-0.045, 0.045, 0.0, 0.08, -0.34, -0.15, Color("#1f618d"))
			ax.cube(-0.045, 0.045, 0.0, 0.08, -0.56, -0.37, Color("#d4ac0d"))
			an[2].finish()
			t.type = "loop"
			t["pts"] = []
			for k in 4:
				var a = k * TAU / 4.0
				t.pts.append((s.xf as Transform3D) * Vector3(cos(a) * 0.9, 1.05, 0.75 + sin(a) * 0.52))
			t["pr"] = 0.45
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.75)
			t.r = 2.2
			t["anim"] = an[0].name
			t["anim_when"] = "found"
		"conspiracy_wall":
			var s = _spot(c, 2.4, 0.1, 2.2, {"flat": true, "from": 0.6})
			var px = s.x
			px.cube(-1.2, 1.2, 0.7, 2.15, 0.0, 0.03, Color("#b98a5a"))
			var pins = []
			for k in 14:
				var q = Vector3(r.randf_range(-1.05, 1.05), r.randf_range(0.85, 2.0), 0.03)
				pins.append(q)
				px.box(Vector3(0.2, 0.16, 0.006), q, [Color("#f4f6f7"), Color("#f9e79f"), Color("#d5dbdb")][k % 3], Vector3(0, 0, r.randf_range(-12, 12)))
				if k % 4 == 0:
					px.cube(q.x - 0.06, q.x + 0.06, q.y - 0.012, q.y + 0.012, 0.036, 0.04, Color("#566573"))
					px.cube(q.x - 0.03, q.x + 0.03, q.y + 0.012, q.y + 0.035, 0.036, 0.04, Color("#566573"))
			for k in 13:
				var a: Vector3 = pins[k]
				var b: Vector3 = pins[(k * 5 + 3) % 14]
				px.box(Vector3(a.distance_to(b), 0.008, 0.004), (a + b) * 0.5 + Vector3(0, 0, 0.012), Color("#c0392b"),
					Vector3(0, 0, rad_to_deg(atan2(b.y - a.y, b.x - a.x))))
			_label(px, "THEY TAKE THE COWS", Vector3(0, 2.05, 0.045), 0.0035, Color(0.7, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.6)
			t.r = 1.4
		"bookcase_room":
			var s = _spot(c, 2.4, 1.7, 2.6)
			var px = s.x
			var H = float(s.room.h)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			# The gap where one book is missing: 40 x 26 cm, right through.
			pc.wall_x(1.42, -1.2, 1.2, 0.0, H, 0.16, [[0.25, 0.65, 1.22, 1.48]], pal.wood_d, true)
			for q in Builder.subtract_rects(-1.2, 1.2, 0.0, H, [[0.25, 0.65, 1.22, 1.48]]):
				RK.solid(px, q[1] - q[0], q[3] - q[2], 0.24, q[2], 1.5, (q[0] + q[1]) * 0.5)
			pc.wall_z(-1.14, 0.0, 1.34, 0.0, H, 0.12, [], pal.paint2, true)
			pc.wall_z(1.14, 0.0, 1.34, 0.0, H, 0.12, [], pal.paint2, true)
			for k in 6:
				var sy = 0.1 + k * 0.38
				px.cube(-1.2, 0.25, sy - 0.03, sy, 1.5, 1.74, pal.wood)
				px.cube(0.65, 1.2, sy - 0.03, sy, 1.5, 1.74, pal.wood)
				var fx = px.at(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, 1.72)))
				if k == 3:
					RK.fill_shelf(fx, -1.15, -0.67, sy, -0.05, 0.22, "books", r)
					RK.fill_shelf(fx, -0.23, 1.15, sy, -0.05, 0.22, "books", r)
				else:
					RK.fill_shelf(fx, -1.15, 1.15, sy, -0.05, 0.22, "books", r)
			for sx in [-1.2, 1.16]:
				px.cube(sx, sx + 0.04, 0.0, H, 1.5, 1.74, pal.wood)
			# Inside: a chest, a candle, crystals.
			px.cube(-0.5, 0.1, 0.0, 0.4, 0.2, 0.6, pal.wood_d)
			px.cube(-0.5, 0.1, 0.4, 0.45, 0.2, 0.6, pal.gold)
			px.glow(-0.42, 0.02, 0.45, 0.52, 0.26, 0.54, Color("#ffd86b"))
			px.glow(0.5, 0.56, 0.0, 0.3, 0.3, 0.36, Color("#ffb347"))
			for k in 5:
				px.glow(0.2 + k * 0.12, 0.26 + k * 0.12, 0.0, 0.1 + (k % 3) * 0.06, 0.8, 0.86, Color("#9be7ff"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.65)
			t.r = 0.62
			t["hint_r"] = 2.6
		"jackalope":
			var s = _spot(c, 1.6, 0.5, 2.3)
			var px = s.x
			px.cube(-0.8, 0.8, 0.0, 1.2, 0.0, 0.45, pal.brick)
			px.cube(-0.45, 0.45, 0.1, 0.85, 0.44, 0.46, pal.dark)
			px.glow(-0.25, 0.25, 0.12, 0.3, 0.46, 0.465, Color("#ff7a2a"))
			px.cube(-0.9, 0.9, 1.2, 1.27, 0.0, 0.52, pal.wood_d)
			RK.solid(px, 1.6, 1.27, 0.5)
			px.cube(-0.2, 0.2, 1.55, 2.05, 0.0, 0.04, pal.wood_d)
			var fur = Color("#b08d6a")
			px.cube(-0.09, 0.09, 1.68, 1.86, 0.04, 0.26, fur)
			px.cube(-0.06, 0.06, 1.68, 1.78, 0.26, 0.36, fur)
			for sx in [-1.0, 1.0]:
				px.box(Vector3(0.05, 0.26, 0.03), Vector3(sx * 0.07, 1.98, 0.1), fur, Vector3(-15, 0, -sx * 12))
				px.box(Vector3(0.025, 0.24, 0.025), Vector3(sx * 0.16, 2.0, 0.16), Color("#e8dcc0"), Vector3(10, 0, -sx * 35))
				px.box(Vector3(0.02, 0.1, 0.02), Vector3(sx * 0.22, 2.05, 0.18), Color("#e8dcc0"), Vector3(10, 0, sx * 20))
				px.cube(sx * 0.05 - 0.012, sx * 0.05 + 0.012, 1.8, 1.824, 0.26, 0.265, pal.dark)
			px.cube(-0.12, 0.12, 1.42, 1.5, 0.0, 0.015, pal.gold)
			Breakable.add(px, "vase", Transform3D(Basis(), Vector3(-0.6, 1.27, 0.26)), {})
			Breakable.add(px, "lamp", Transform3D(Basis(), Vector3(0.6, 1.27, 0.26)), {})
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.7, 0.8)
			t.r = 1.2
		"tomato_closet":
			var s = _spot(c, 1.9, 1.3, 2.6)
			var px = s.x
			var H = float(s.room.h)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_x(1.24, -0.95, 0.95, 0.0, H, 0.12, [[-0.35, 0.35, 0.0, 2.0]], pal.paint2, true)
			pc.wall_z(-0.89, 0.0, 1.18, 0.0, H, 0.12, [], pal.paint2, true)
			pc.wall_z(0.89, 0.0, 1.18, 0.0, H, 0.12, [], pal.paint2, true)
			px.cube(-0.83, 0.83, 0.0, 2.2, 0.0, 0.012, pal.steel)
			px.glow(-0.6, 0.6, 2.05, 2.1, 0.3, 0.8, Color("#e06bff"))
			for k in 4:
				var cx = -0.6 + k * 0.4
				px.cube(cx - 0.13, cx + 0.13, 0.0, 0.3, 0.2, 0.46, pal.dark)
				px.cube(cx - 0.015, cx + 0.015, 0.3, 1.5, 0.32, 0.35, Color("#c9a877"))
				for i in 6:
					var ly = 0.45 + i * 0.18
					px.cube(cx - 0.16, cx + 0.16, ly, ly + 0.1, 0.22, 0.46, pal.green if i % 2 else pal.green_d)
					if i % 2 == 0:
						px.cube(cx + 0.06, cx + 0.14, ly - 0.07, ly + 0.01, 0.42, 0.5, Color("#e74c3c"))
			px.cube(0.55, 0.8, 0.0, 0.5, 0.75, 1.0, pal.white)
			_label(px, "'TOMATOES'", Vector3(0, 2.2, 1.31), 0.004, Color(0.15, 0.4, 0.15))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.7)
			t.r = 0.75
		"wrong_clocks":
			var s = _spot(c, 2.6, 0.12, 2.3, {"flat": true, "from": 0.6})
			var px = s.x
			for k in 23:
				var cx = -1.15 + (k % 6) * 0.46 + ((k / 6) % 2) * 0.2
				var cy = 0.8 + (k / 6) * 0.42
				var s2 = r.randf_range(0.1, 0.17)
				px.box(Vector3(s2 * 2.0, s2 * 2.0, 0.04), Vector3(cx, cy, 0.02), [pal.wood_d, pal.gold, pal.dark, pal.red, pal.white][k % 5], Vector3(0, 0, 45 if k % 4 == 0 else 0))
				px.cube(cx - s2 * 0.8, cx + s2 * 0.8, cy - s2 * 0.8, cy + s2 * 0.8, 0.04, 0.045, Color("#f7f2e2"))
				px.box(Vector3(0.014, s2 * 0.7, 0.006), Vector3(cx, cy, 0.05), pal.dark, Vector3(0, 0, r.randf_range(0, 360)))
				px.box(Vector3(0.014, s2 * 0.45, 0.006), Vector3(cx, cy, 0.052), pal.dark, Vector3(0, 0, r.randf_range(0, 360)))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.4
		"glonk_radio":
			var s = _spot(c, 1.7, 1.3, 1.5)
			RK.prop("radio_desk", s.x, r, pal)
			var px = s.x
			px.cube(0.45, 0.8, 0.76, 1.2, 0.05, 0.3, pal.wood_d)
			for k in 5:
				px.glow(0.5 + k * 0.055, 0.53 + k * 0.055, 0.85, 0.9 + ((k * 3) % 4) * 0.06, 0.3, 0.304, Color("#7dff5a"))
			px.glow(-0.75, -0.39, 0.89, 1.01, 0.4, 0.406, Color("#9dff6a"))
			_label(px, "GLONK?", Vector3(-0.57, 1.25, 0.1), 0.003, Color(0.2, 0.6, 0.2))
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0.4, 1.15, 0.7)
			t.r = 0.8
			t["hint_r"] = 2.5
		"blanket_fort":
			var s = _spot(c, 2.0, 1.8, 1.3)
			var px = s.x
			for sx in [-0.85, 0.85]:
				RK.chair(px, sx, 0.3, PI * 0.5 * signf(sx), pal.wood_d)
				RK.chair(px, sx, 1.4, PI * 0.5 * signf(sx), pal.wood_d)
			px.box(Vector3(1.1, 0.02, 1.7), Vector3(-0.45, 1.05, 0.85), Color("#5a7fb0"), Vector3(0, 0, 22))
			px.box(Vector3(1.1, 0.02, 1.7), Vector3(0.45, 1.05, 0.85), Color("#c0453a"), Vector3(0, 0, -22))
			px.cube(-0.95, 0.95, 0.0, 0.9, 0.0, 0.02, Color("#e9d98f"))
			px.cube(-0.6, 0.6, 0.0, 0.08, 0.3, 1.3, Color("#9c8f7a"))
			px.glow(-0.05, 0.05, 0.08, 0.16, 0.5, 0.7, Color("#fff2a8"))
			px.cube(0.2, 0.5, 0.08, 0.2, 0.4, 0.6, Color("#e67e22"))
			RK.duck(px, Vector3(-0.3, 0.08, 0.9), 0.4, 1.5, Color("#d7a86e"))
			px.cube(-0.3, 0.3, 1.25, 1.55, 1.74, 1.76, pal.card)
			px.cube(-0.02, 0.02, 0.9, 1.25, 1.74, 1.76, pal.wood)
			_label(px.at(Transform3D(Basis(), Vector3.ZERO)), "NO DRONES", Vector3(0, 1.4, 1.775), 0.0042, Color(0.75, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.45, 0.8)
			t.r = 0.55
		"fridge_cat":
			var top: Vector3
			if c.info.has("fridge_top"):
				top = c.info.fridge_top
			else:
				var s = _spot(c, 0.75, 0.72, 1.85)
				RK.prop("fridge", s.x, r, pal)
				top = (s.xf as Transform3D) * Vector3(0, 1.85, 0.36)
			c.info.erase("fridge_top")       # (no jar up there: the cat's)
			RK.cat(c.x, top, r.randf() * TAU, Color("#e08a3c"), true)
			t.type = "swat"
			t.pos = top + Vector3(0, 0.2, 0)
			t.r = 0.75
			t["hint_r"] = 2.4
		"bowling_shrine":
			var s = _spot(c, 1.8, 0.6, 2.2)
			var px = s.x
			RK.shelving(px, 1.8, 0.4, 1.2, 3, "trophies", r, pal.wood_d)
			RK.solid(px, 1.8, 1.2, 0.5)
			px.cube(-0.2, 0.2, 1.2, 1.3, 0.05, 0.35, K_velvet(px))
			px.box(Vector3(0.24, 0.24, 0.24), Vector3(0, 1.42, 0.2), Color("#1a237e"), Vector3(20, 30, 0))
			px.glow(-0.03, 0.0, 1.47, 1.5, 0.3, 0.33, Color("#fdfefe"))
			for k in 6:
				var cx = -0.75 + k * 0.1 + (0.5 if k > 2 else 0.0) + (0.4 if k > 2 else 0.0)
				px.cube(cx - 0.04, cx + 0.04, 1.2, 1.42, 0.12, 0.2, pal.white)
				px.cube(cx - 0.042, cx + 0.042, 1.35, 1.38, 0.118, 0.202, pal.red)
			px.cube(-0.4, 0.4, 1.7, 2.15, 0.0, 0.02, pal.gold)
			_label(px, "300", Vector3(0, 1.93, 0.03), 0.009, Color(0.1, 0.1, 0.3))
			px.glow(-0.1, 0.1, 2.16, 2.2, 0.05, 0.25, pal.glow, "lamp")
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.8)
		"gnome_council":
			var s = _spot(c, 1.6, 1.6, 0.9)
			var px = s.x
			px.cube(-0.5, 0.5, 0.3, 0.36, 0.3, 1.3, pal.wood_d)
			px.cube(-0.06, 0.06, 0.0, 0.3, 0.74, 0.86, pal.wood_d)
			for k in 7:
				var a = k * TAU / 7.0
				RK.gnome(px, Vector3(cos(a) * 0.68, 0.0, 0.8 + sin(a) * 0.68), -a - PI * 0.5 + PI, Color(RK.FILLS.gnomes.cols[k % 4]), 1.5)
			RK.gnome(px, Vector3(0, 0.36, 0.8), 0.0, Color("#6c3483"), 1.3)
			px.cube(0.1, 0.14, 0.36, 0.42, 0.9, 1.0, pal.wood)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.7, 0.8)
			t.r = 1.2
		"disco_den":
			var room = c.room
			var ctr: Vector3 = room.center()
			var H = float(room.h)
			var n = 5
			var cs = minf(minf(room.r.size.x, room.r.size.y) - 0.4, 3.0) / n
			for k in n * n:
				var cx = ctr.x + ((k % n) - n * 0.5) * cs
				var cz = ctr.z + ((k / n) - n * 0.5) * cs
				c.x.glow(cx + 0.02, cx + cs - 0.02, 0.046, 0.05, cz + 0.02, cz + cs - 0.02,
					[Color("#ff3b7f"), Color("#34c7ff"), Color("#ffd60a"), Color("#7dff5a"), Color("#b36bff")][(k * 3 + k / n) % 5].darkened(0.25))
			var an = _anim(c, "ball", Vector3(ctr.x, H - 0.42, ctr.z), "spin", {"speed": 1.2})
			an[1].box(Vector3(0.36, 0.36, 0.36), Vector3.ZERO, Color("#dfe6ea"), Vector3(0, 0, 0))
			an[1].box(Vector3(0.36, 0.36, 0.36), Vector3.ZERO, Color("#c9d3da"), Vector3(45, 45, 0))
			for k in 8:
				var a = k * TAU / 8.0
				an[1].glow(cos(a) * 0.2 - 0.02, cos(a) * 0.2 + 0.02, -0.02 + (k % 3) * 0.06 - 0.06, 0.02 + (k % 3) * 0.06 - 0.06, sin(a) * 0.2 - 0.02, sin(a) * 0.2 + 0.02, Color("#fdfefe"))
			an[2].finish()
			c.x.cube(ctr.x - 0.01, ctr.x + 0.01, H - 0.24, H, ctr.z - 0.01, ctr.z + 0.01, pal.metal, false)
			t.pos = Vector3(ctr.x, 1.2, ctr.z)
			t.r = 1.5
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"bigfoot_casts":
			var s = _spot(c, 2.0, 0.7, 2.1)
			var px = s.x
			_table(px, 2.0, 0.7, 0.8, pal.wood)
			for k in 3:
				var cx = -0.65 + k * 0.65
				px.cube(cx - 0.14, cx + 0.14, 0.8, 0.86, 0.12, 0.6, pal.white)
				for i in 5:
					px.cube(cx - 0.13 + i * 0.055, cx - 0.09 + i * 0.055, 0.8, 0.86, 0.6, 0.66 - absf(i - 1.5) * 0.012, pal.white)
			for k in 5:
				var cx = -0.8 + k * 0.4
				px.cube(cx - 0.15, cx + 0.15, 1.3 + (k % 2) * 0.3, 1.52 + (k % 2) * 0.3, 0.0, 0.012, Color("#3f4a3a"))
				px.cube(cx - 0.03, cx + 0.03, 1.34 + (k % 2) * 0.3, 1.46 + (k % 2) * 0.3, 0.012, 0.016, Color("#1c1c1c"))
			var hook = _spot(c, 0.8, 0.4, 2.0)
			var hx = hook.x
			hx.cube(-0.3, 0.3, 0.5, 1.5, 0.05, 0.3, Color("#5a3d28"))
			hx.cube(-0.18, 0.18, 1.5, 1.85, 0.05, 0.3, Color("#5a3d28"))
			hx.cube(-0.42, -0.3, 0.7, 1.45, 0.08, 0.26, Color("#5a3d28"))
			hx.cube(0.3, 0.42, 0.7, 1.45, 0.08, 0.26, Color("#5a3d28"))
			hx.cube(-0.25, 0.25, 0.0, 0.5, 0.05, 0.4, Color("#5a3d28"))
			hx.cube(-0.01, 0.01, 1.85, 2.0, 0.1, 0.12, pal.metal)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.9)
		"rubber_ducks":
			var s = _spot(c, 1.9, 0.9, 0.7)
			var px = s.x
			px.cube(-0.9, 0.9, 0.0, 0.6, 0.0, 0.06, pal.white)
			px.cube(-0.9, 0.9, 0.0, 0.6, 0.79, 0.85, pal.white)
			px.cube(-0.9, -0.84, 0.0, 0.6, 0.06, 0.79, pal.white)
			px.cube(0.84, 0.9, 0.0, 0.6, 0.06, 0.79, pal.white)
			px.cube(-0.84, 0.84, 0.0, 0.45, 0.06, 0.79, Color("#8fd3f4"))
			RK.solid(px, 1.8, 0.6, 0.85)
			for k in 36:
				RK.duck(px, Vector3(r.randf_range(-0.75, 0.75), 0.45 + r.randf() * 0.1, r.randf_range(0.14, 0.7)), 0.0, r.randf_range(0.9, 1.5))
			for k in 9:
				RK.duck(px, Vector3(-0.8 + k * 0.2, 0.0, 1.1 + sin(k * 0.9) * 0.08), 0.0, 1.2)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.5)
			t.r = 1.1
		"tiny_town":
			var s = _spot(c, 2.2, 1.2, 1.5)
			var px = s.x
			_table(px, 2.2, 1.2, 0.8, pal.wood_d)
			px.cube(-1.05, 1.05, 0.8, 0.81, 0.05, 1.15, Color("#6f9a56"))
			px.cube(-1.05, 1.05, 0.81, 0.814, 0.52, 0.68, Color("#3a3d42"))
			for k in 16:
				var cx = -0.95 + (k % 8) * 0.27
				var cz = 0.3 if k < 8 else 0.9
				var hh = r.randf_range(0.05, 0.12)
				px.cube(cx - 0.09, cx + 0.09, 0.81, 0.81 + hh, cz - 0.1, cz + 0.1, Color(["#c9b99a", "#b5654a", "#9fb8cc", "#e9d98f", "#a9bfa3", "#d8d0bf"][k % 6]))
				px.cube(cx - 0.1, cx + 0.1, 0.81 + hh, 0.83 + hh, cz - 0.11, cz + 0.11, Color("#4a4a4a"))
			px.cube(0.3, 0.305, 0.81, 1.25, 0.6, 0.605, pal.metal)
			px.cube(0.26, 0.345, 1.25, 1.262, 0.56, 0.645, pal.dark)
			px.glow(0.295, 0.31, 1.262, 1.27, 0.595, 0.61, Color("#39ff88"))
			t.pos = (s.xf as Transform3D) * Vector3(0.3, 1.25, 0.6)
			t.r = 1.0
		"whoop_track":
			t.type = "gates"
			t["pts"] = []
			var cols = [Color("#ff5e00"), Color("#39ff88"), Color("#34c7ff")]
			for k in 3:
				var room = c.room if k < 2 or c.pub == null else c.pub
				var res: Dictionary = room.put_floor(0.9, 0.3, 1.5, {"gap": 0.25, "wall": 0.5, "tries": 40})
				if res.is_empty():
					var ctr: Vector3 = room.center() + Vector3((k - 1) * 0.9, 0, 0)
					var xf = Transform3D(Basis(Vector3.UP, k * 1.0), ctr)
					res = {"x": room.x.at(xf), "xf": xf}
				var px = res.x
				var y0 = 0.5 + k * 0.25
				for sx in [-0.3, 0.27]:
					px.glow(sx, sx + 0.03, y0, y0 + 0.6, 0.13, 0.16, cols[k])
					px.cube(sx, sx + 0.03, 0.0, y0, 0.13, 0.16, pal.dark)
				px.glow(-0.3, 0.3, y0 + 0.57, y0 + 0.6, 0.13, 0.16, cols[k])
				px.glow(-0.3, 0.3, y0, y0 + 0.03, 0.13, 0.16, cols[k])
				px.cube(-0.35, 0.35, 0.0, 0.03, 0.0, 0.3, pal.dark)
				t.pts.append((res.xf as Transform3D) * Vector3(0, y0 + 0.3, 0.145))
			t["pr"] = 0.3
			t.pos = t.pts[0]
			t.r = 3.0
		"velvet_king":
			var s = _spot(c, 1.6, 0.6, 2.2)
			var px = s.x
			px.cube(-0.7, 0.7, 1.0, 2.1, 0.0, 0.04, pal.gold)
			px.cube(-0.62, 0.62, 1.08, 2.02, 0.04, 0.045, Color("#12080f"))
			px.cube(-0.18, 0.18, 1.1, 1.6, 0.045, 0.05, pal.white)
			px.cube(-0.1, 0.1, 1.6, 1.82, 0.045, 0.05, Color("#e8c9a0"))
			px.cube(-0.13, 0.13, 1.8, 1.92, 0.045, 0.052, Color("#1c1c1c"))
			px.cube(-0.3, -0.18, 1.3, 1.55, 0.045, 0.05, pal.white)
			px.cube(0.18, 0.34, 1.45, 1.6, 0.045, 0.05, pal.white)
			px.cube(-0.5, 0.5, 0.0, 0.7, 0.05, 0.5, K_velvet(px))
			RK.solid(px, 1.0, 0.7, 0.5)
			for sx in [-0.4, 0.4]:
				px.cube(sx - 0.025, sx + 0.025, 0.7, 0.9, 0.2, 0.25, pal.white)
				px.glow(sx - 0.012, sx + 0.012, 0.9, 0.95, 0.213, 0.237, Color("#ffb347"))
			for sx in [-0.14, 0.04]:
				px.cube(sx, sx + 0.1, 0.7, 0.76, 0.18, 0.44, Color("#2a4d9c"))
				px.cube(sx, sx + 0.1, 0.76, 0.82, 0.18, 0.3, Color("#2a4d9c"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.8)
		"pickle_wall":
			var s = _spot(c, 2.4, 0.4, 2.0)
			var px = s.x
			RK.solid(px, 2.4, 2.0, 0.4)
			for sx in [-1.2, 1.16]:
				px.cube(sx, sx + 0.04, 0.0, 2.0, 0.0, 0.4, pal.wood)
			for k in 5:
				var sy = 0.1 + k * 0.38
				px.cube(-1.16, 1.16, sy - 0.03, sy, 0.0, 0.4, pal.wood)
				for i in 9:
					var cx = -1.02 + i * 0.255
					if (k == 2 and i % 2 == 0) or (k == 3 and i % 3 == 0):
						Breakable.add(px, "bottle", Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(1.6, 1.0, 1.6)), Vector3(cx, sy, 0.24)), {})
					else:
						px.cube(cx - 0.07, cx + 0.07, sy, sy + 0.2, 0.14, 0.3, Color("#6f8f3a") if (i + k) % 3 else Color("#8aa34a"))
						px.cube(cx - 0.072, cx + 0.072, sy + 0.2, sy + 0.23, 0.138, 0.302, pal.gold)
						px.cube(cx - 0.05, cx + 0.05, sy + 0.06, sy + 0.14, 0.3, 0.304, pal.white)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.9)
			t.r = 1.3
		"sock_museum":
			var s = _spot(c, 2.4, 0.9, 2.1)
			var px = s.x
			for k in 10:
				var cx = -1.0 + (k % 5) * 0.5
				var cy = 1.05 + (k / 5) * 0.6
				px.cube(cx - 0.2, cx + 0.2, cy - 0.24, cy + 0.24, 0.0, 0.03, pal.gold if k % 2 else pal.wood_d)
				px.cube(cx - 0.16, cx + 0.16, cy - 0.2, cy + 0.2, 0.03, 0.034, pal.white)
				var sc = Color.from_hsv(r.randf(), 0.6, 0.85)
				px.cube(cx - 0.05, cx + 0.03, cy - 0.08, cy + 0.15, 0.034, 0.04, sc)
				px.cube(cx - 0.05, cx + 0.1, cy - 0.14, cy - 0.06, 0.034, 0.04, sc)
				px.cube(cx - 0.05, cx + 0.03, cy + 0.11, cy + 0.15, 0.04, 0.042, sc.darkened(0.3))
			for sx in [-1.0, 0.0, 1.0]:
				px.cube(sx - 0.03, sx + 0.03, 0.0, 0.9, 0.82, 0.88, pal.gold)
				px.cube(sx - 0.08, sx + 0.08, 0.0, 0.03, 0.77, 0.93, pal.gold)
			px.cube(-1.0, 1.0, 0.72, 0.76, 0.84, 0.86, pal.red)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 1.0)
			t.r = 1.3
		"upside_down":
			var room = c.room
			var ctr: Vector3 = room.center()
			var H = float(room.h) - 0.03
			var flip = Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
			var names = ["armchair", "sofa", "bookcase", "floor_lamp", "bed"]
			for k in 4:
				var a = k * PI * 0.5
				var bs = Basis(Vector3.UP, a) * flip
				var off = Basis(Vector3.UP, a) * Vector3(0, 0, minf(room.r.size.x, room.r.size.y) * 0.5 - 0.15)
				var fx = room.x.at(Transform3D(bs, Vector3(ctr.x, H, ctr.z) + off))
				RK.prop(names[k], fx, r, pal)
			c.x.cube(ctr.x - 0.8, ctr.x + 0.8, H - 0.012, H, ctr.z - 0.5, ctr.z + 0.5, pal.rug, false)
			t.pos = Vector3(ctr.x, H - 0.9, ctr.z)
			t.r = 1.3
		"hamster_castle":
			var s = _spot(c, 1.8, 1.2, 1.3)
			var px = s.x
			_table(px, 1.8, 1.2, 0.5, pal.wood)
			for tw in [[-0.7, 0.2], [0.7, 0.2], [-0.7, 1.0], [0.7, 1.0]]:
				px.cube(tw[0] - 0.14, tw[0] + 0.14, 0.5, 1.05, tw[1] - 0.14, tw[1] + 0.14, pal.card)
				for i in 4:
					var a = i * PI * 0.5
					px.cube(tw[0] + cos(a) * 0.1 - 0.04, tw[0] + cos(a) * 0.1 + 0.04, 1.05, 1.12, tw[1] + sin(a) * 0.1 - 0.04, tw[1] + sin(a) * 0.1 + 0.04, pal.card)
				px.cube(tw[0] - 0.01, tw[0] + 0.01, 1.05, 1.3, tw[1] - 0.01, tw[1] + 0.01, pal.wood)
				px.cube(tw[0] + 0.01, tw[0] + 0.12, 1.22, 1.3, tw[1] - 0.004, tw[1] + 0.004, pal.red)
			px.cube(-0.56, 0.56, 0.5, 0.85, 0.16, 0.24, pal.card)
			px.cube(-0.56, 0.56, 0.5, 0.85, 0.96, 1.04, pal.card)
			px.cube(-0.15, 0.15, 0.5, 0.52, 1.04, 1.2, pal.wood_d)
			px.cube(-0.5, 0.3, 0.6, 0.68, 0.5, 0.58, Color("#3498db"))
			var an = _anim(c, "wheel", (s.xf as Transform3D) * Vector3(0.35, 0.72, 0.6), "spin", {"speed": 5.0, "axis": Vector3(0, 0, 1),
				"basis": (s.xf as Transform3D).basis})
			for k in 8:
				var a = k * TAU / 8.0
				an[1].box(Vector3(0.16, 0.02, 0.12), Vector3(cos(a) * 0.19, sin(a) * 0.19, 0), Color("#e67e22"), Vector3(0, 0, rad_to_deg(a) + 90.0))
			an[2].finish()
			px.cube(0.29, 0.41, 0.54, 0.62, 0.55, 0.66, Color("#d7a86e"))
			px.cube(0.38, 0.44, 0.58, 0.64, 0.57, 0.64, Color("#d7a86e"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.9, 0.6)
			t.r = 1.1
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"glonk_egg":
			var p: Vector3
			var px
			if float(c.attic_y) > 0.0:
				p = Vector3(float(c.w) * 0.5 - 2.2 if str(c.get("kit", "")) != "cape" else -float(c.w) * 0.5 + 2.6, float(c.attic_y), -0.6)
				px = c.x.at(Transform3D(Basis(), p))
			else:
				var s = _spot(c, 0.8, 0.6, 1.0)
				px = s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.3)))
				p = (s.xf as Transform3D) * Vector3(0, 0, 0.3)
			px.cube(-0.22, 0.22, 0.0, 0.14, -0.14, 0.14, pal.card)
			px.cube(-0.19, 0.19, 0.1, 0.15, -0.11, 0.11, Color("#e9d98f"))
			var an = _anim(c, "egg", p + Vector3(0, 0.25, 0), "pulse", {"speed": 3.0})
			an[1].glow(-0.07, 0.07, -0.1, 0.1, -0.07, 0.07, Color("#7dff8a"))
			an[1].glow(-0.05, 0.05, 0.1, 0.14, -0.05, 0.05, Color("#7dff8a"))
			an[1].cube(-0.06, 0.06, 0.12, 0.17, -0.06, 0.06, Color("#c0392b"))
			an[1].cube(-0.015, 0.015, 0.17, 0.2, -0.015, 0.015, Color("#f4f6f7"))
			an[2].finish()
			px.cube(0.3, 0.32, 0.0, 0.5, -0.01, 0.01, pal.metal)
			px.glow(0.18, 0.34, 0.5, 0.56, -0.08, 0.08, Color("#ff7a5a"))
			t.pos = p + Vector3(0, 0.3, 0)
			t.r = 0.9
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"pizza_tower":
			var s = _spot(c, 0.7, 0.7, 2.4)
			var px = s.x
			var top = minf(float(s.room.h) - 0.25, 2.9)
			var n = int(top / 0.047)
			for k in n:
				var lean = k * 0.0045
				px.box(Vector3(0.4, 0.045, 0.4), Vector3(lean + r.randf_range(-0.01, 0.01), 0.025 + k * 0.047, 0.35 + lean * 0.5),
					pal.card if k % 4 else pal.white, Vector3(0, r.randf_range(-10, 10), 0))
			var ty = n * 0.047
			px.cube(n * 0.0045 - 0.005, n * 0.0045 + 0.005, ty, ty + 0.16, 0.35, 0.36, pal.wood)
			px.cube(n * 0.0045, n * 0.0045 + 0.1, ty + 0.09, ty + 0.16, 0.353, 0.357, pal.red)
			RK.solid(px, 0.5, ty, 0.5, 0.0, 0.1)
			t.pos = (s.xf as Transform3D) * Vector3(0.1, 1.3, 0.35)
			t.r = 1.2
		"squirrel_poker":
			var s = _spot(c, 1.4, 1.4, 1.2)
			var px = s.x
			px.cube(-0.35, 0.35, 0.5, 0.54, 0.35, 1.05, Color("#1e7a46"))
			px.cube(-0.04, 0.04, 0.0, 0.5, 0.66, 0.74, pal.wood_d)
			px.cube(-0.2, 0.2, 0.0, 0.03, 0.5, 0.9, pal.wood_d)
			RK.solid(px, 0.7, 0.54, 0.7, 0.0, 0.35)
			for k in 4:
				var a = k * PI * 0.5 + 0.3
				var q = px.at(Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(cos(a) * 0.52, 0.0, 0.7 + sin(a) * 0.52)))
				var fur = [Color("#8a5a36"), Color("#a06a40"), Color("#6e6e6e"), Color("#b0703a")][k]
				q.cube(-0.06, 0.06, 0.0, 0.34, -0.05, 0.05, pal.wood)
				q.cube(-0.06, 0.06, 0.34, 0.56, -0.05, 0.06, fur)
				q.cube(-0.045, 0.045, 0.56, 0.66, -0.02, 0.09, fur)
				q.cube(-0.04, 0.04, 0.36, 0.72, -0.14, -0.06, fur.lightened(0.15))
				q.cube(-0.05, 0.05, 0.5, 0.57, 0.1, 0.105, pal.white)
			for k in 9:
				var qx = r.randf_range(-0.2, 0.2)
				var qz = r.randf_range(0.5, 0.9)
				px.cube(qx, qx + 0.03, 0.54, 0.555, qz, qz + 0.03, [pal.red, Color("#1f618d"), pal.white][k % 3])
			px.glow(-0.12, 0.12, 1.05, 1.15, 0.58, 0.82, Color("#b8e986"))
			px.cube(-0.005, 0.005, 1.15, float(s.room.h), 0.695, 0.705, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.7)
			t.r = 1.1
		"ukulele_wall":
			var s = _spot(c, 2.6, 0.12, 2.3, {"flat": true, "from": 0.5})
			var px = s.x
			for k in 33:
				var cx = -1.2 + (k % 11) * 0.24
				var cy = 0.75 + (k / 11) * 0.52
				var cc = Color.from_hsv(r.randf(), r.randf_range(0.3, 0.8), r.randf_range(0.6, 0.95))
				px.cube(cx - 0.07, cx + 0.07, cy, cy + 0.14, 0.0, 0.035, cc)
				px.cube(cx - 0.055, cx + 0.055, cy + 0.13, cy + 0.22, 0.0, 0.035, cc)
				px.cube(cx - 0.015, cx + 0.015, cy + 0.22, cy + 0.4, 0.01, 0.03, pal.wood_d)
				px.cube(cx - 0.025, cx + 0.025, cy + 0.4, cy + 0.45, 0.01, 0.03, pal.wood_d)
				px.cube(cx - 0.02, cx + 0.02, cy + 0.08, cy + 0.12, 0.035, 0.037, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.4
		"doll_audience":
			var s = _spot(c, 2.2, 0.9, 1.4)
			var px = s.x
			for row in 3:
				px.cube(-1.1, 1.1, 0.0, 0.25 + row * 0.25, 0.6 - row * 0.3, 0.9 - row * 0.3, pal.wood_d)
				for k in 9:
					var cx = -0.96 + k * 0.24
					var y0 = 0.25 + row * 0.25
					var z0 = 0.75 - row * 0.3
					var dress = Color.from_hsv(r.randf(), 0.35, 0.9)
					px.cube(cx - 0.07, cx + 0.07, y0, y0 + 0.2, z0 - 0.06, z0 + 0.06, dress)
					px.cube(cx - 0.05, cx + 0.05, y0 + 0.2, y0 + 0.31, z0 - 0.045, z0 + 0.05, Color("#f6e6da"))
					px.cube(cx - 0.055, cx + 0.055, y0 + 0.29, y0 + 0.34, z0 - 0.055, z0 + 0.03, [Color("#3a2a1a"), Color("#d4ac0d"), Color("#7b241c")][k % 3])
					for ex in [-0.03, 0.012]:
						px.cube(cx + ex, cx + ex + 0.018, y0 + 0.25, y0 + 0.27, z0 + 0.05, z0 + 0.053, Color("#101010"))
			RK.solid(px, 2.2, 0.75, 0.9)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.9, 1.4)
			t.r = 1.3
		"aquarium_wall":
			var s = _spot(c, 2.4, 0.6, 2.0)
			var px = s.x
			px.cube(-1.2, 1.2, 0.0, 0.7, 0.0, 0.6, pal.wood_d)
			px.cube(-1.2, 1.2, 1.85, 2.0, 0.0, 0.6, pal.wood_d)
			px.glow(-1.16, 1.16, 0.7, 1.85, 0.02, 0.5, Color("#3fa9d6"))
			px.cube(-1.2, -1.16, 0.7, 1.85, 0.0, 0.6, pal.dark)
			px.cube(1.16, 1.2, 0.7, 1.85, 0.0, 0.6, pal.dark)
			RK.solid(px, 2.4, 2.0, 0.6)
			for k in 12:
				var qx = r.randf_range(-1.0, 1.0)
				var qy = r.randf_range(0.85, 1.7)
				var fc = [Color("#ff8c1a"), Color("#ffd60a"), Color("#ff5e7a"), Color("#f4f6f7")][k % 4]
				px.glow(qx, qx + 0.1, qy, qy + 0.05, 0.5, 0.51, fc)
				px.glow(qx - 0.04, qx, qy - 0.01, qy + 0.06, 0.5, 0.51, fc)
			px.glow(0.5, 0.58, 0.72, 0.9, 0.5, 0.51, Color("#d4ac0d"))
			px.glow(0.51, 0.57, 0.9, 0.97, 0.5, 0.51, Color("#c0392b"))
			for k in 6:
				px.glow(0.53, 0.55, 1.0 + k * 0.13, 1.02 + k * 0.13, 0.5, 0.51, Color("#eaf6ff"))
			for k in 5:
				px.glow(-1.0 + k * 0.3, -0.97 + k * 0.3, 0.7, 0.95 + (k % 2) * 0.15, 0.5, 0.51, Color("#2ecc71"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 1.0)
			t.r = 1.3
		"time_capsule":
			var p: Vector3
			var px
			if float(c.attic_y) > 0.0:
				p = Vector3(-float(c.w) * 0.5 + 2.4, float(c.attic_y), -0.5)
				px = c.x.at(Transform3D(Basis(Vector3.UP, PI * 0.5), p))
			else:
				var s = _spot(c, 0.8, 0.7, 0.6)
				px = s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.35)))
				p = (s.xf as Transform3D) * Vector3(0, 0, 0.35)
			px.cube(-0.28, 0.28, 0.0, 0.34, -0.2, 0.2, Color("#7d8790"))
			px.cube(-0.29, 0.29, 0.14, 0.2, -0.21, 0.21, Color("#c9a24a"))
			px.cube(-0.04, 0.04, 0.0, 0.345, -0.21, 0.21, Color("#c9a24a"))
			px.cube(-0.16, 0.16, 0.34, 0.344, -0.12, 0.12, Color("#f4f6f7"))
			px.cube(-0.05, 0.05, 0.344, 0.347, -0.012, 0.012, Color("#34495e"))
			px.cube(-0.012, 0.012, 0.344, 0.347, -0.05, 0.05, Color("#34495e"))
			_label(px, "DO NOT OPEN\nUNTIL 2046", Vector3(0, 0.22, 0.215), 0.0022, Color(0.1, 0.1, 0.1))
			t.pos = p + Vector3(0, 0.4, 0)
			t.r = 0.9
		"moon_room":
			var room = c.room
			var ctr: Vector3 = room.center()
			var rr: Rect2 = room.r.grow(-0.15)
			c.x.cube(rr.position.x, rr.end.x, 0.033, 0.05, rr.position.y, rr.end.y, Color("#8f9296"), false)
			for k in 9:
				var qx = r.randf_range(rr.position.x + 0.4, rr.end.x - 0.4)
				var qz = r.randf_range(rr.position.y + 0.4, rr.end.y - 0.4)
				var s2 = r.randf_range(0.12, 0.3)
				c.x.cube(qx - s2, qx + s2, 0.05, 0.065, qz - s2, qz + s2, Color("#a5a8ac"), false)
				c.x.cube(qx - s2 * 0.7, qx + s2 * 0.7, 0.065, 0.068, qz - s2 * 0.7, qz + s2 * 0.7, Color("#6f7276"), false)
			var s = _spot(c, 0.9, 0.9, 1.3)
			var px = s.x
			px.cube(-0.2, 0.2, 0.3, 0.6, 0.25, 0.65, pal.gold)
			px.cube(-0.14, 0.14, 0.6, 0.85, 0.31, 0.59, pal.steel)
			for lx in [-0.3, 0.3]:
				for lz in [0.15, 0.75]:
					px.box(Vector3(0.025, 0.42, 0.025), Vector3(lx * 0.85, 0.2, 0.45 + (lz - 0.45) * 0.85), pal.metal, Vector3((lz - 0.45) * 60.0, 0, -lx * 60.0))
					px.cube(lx - 0.05, lx + 0.05, 0.0, 0.02, lz - 0.05, lz + 0.05, pal.gold)
			px.cube(0.38, 0.39, 0.0, 0.9, 0.2, 0.21, pal.metal)
			px.cube(0.39, 0.62, 0.72, 0.9, 0.203, 0.207, pal.white)
			px.cube(0.39, 0.5, 0.82, 0.9, 0.207, 0.209, Color("#1f3a93"))
			RK.place(room, "star_wall", "any", pal)
			RK.place(room, "star_wall", "any", pal)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.45)
			t.r = 1.2
		"the_still":
			var s = _spot(c, 2.0, 0.8, 2.0)
			var px = s.x
			var cu = RK.K(px, "#b87333", RK.K_METAL)
			px.cube(-0.9, -0.2, 0.0, 0.25, 0.1, 0.7, pal.brick)
			px.glow(-0.7, -0.4, 0.05, 0.2, 0.7, 0.705, Color("#ff7a2a"))
			px.cube(-0.85, -0.25, 0.25, 0.95, 0.12, 0.68, cu)
			px.cube(-0.7, -0.4, 0.95, 1.25, 0.25, 0.55, cu)
			px.cube(-0.6, -0.5, 1.25, 1.7, 0.35, 0.45, cu)
			px.cube(-0.6, 0.45, 1.65, 1.72, 0.37, 0.43, cu)
			px.cube(0.38, 0.45, 0.9, 1.7, 0.37, 0.43, cu)
			px.cube(0.15, 0.7, 0.0, 0.9, 0.12, 0.68, pal.wood_d)
			for k in 4:
				px.cube(0.13, 0.72, 0.15 + k * 0.2, 0.19 + k * 0.2, 0.1, 0.7, pal.metal)
			px.cube(0.68, 0.72, 0.2, 0.26, 0.4, 0.75, cu)
			RK.solid(px, 1.7, 1.25, 0.6, 0.0, 0.1, -0.1)
			for k in 3:
				Breakable.add(px, "bottle", Transform3D(Basis(Vector3.UP, k * 1.3).scaled(Vector3(1.5, 1.2, 1.5)), Vector3(0.75 + k * 0.1 - (0.1 if k == 2 else 0.0), 0.0, 0.85 - k * 0.3 + (0.6 if k == 2 else 0.0))), {})
			_label(px, "XXX", Vector3(0.42, 0.55, 0.69), 0.005, Color(0.9, 0.9, 0.85))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.9)
		"brick_city":
			var s = _spot(c, 2.0, 1.6, 0.8)
			var px = s.x
			px.cube(-1.0, 1.0, 0.0, 0.015, 0.0, 1.6, Color("#4caf50"))
			for k in 30:
				var cx = -0.88 + (k % 6) * 0.35 + r.randf_range(-0.04, 0.04)
				var cz = 0.15 + (k / 6) * 0.3 + r.randf_range(-0.03, 0.03)
				if k in [14, 15, 20, 21]:
					continue
				var hh = r.randf_range(0.08, 0.5)
				var cc = Color.from_hsv(r.randf(), 0.8, 0.95)
				px.cube(cx - 0.08, cx + 0.08, 0.015, hh, cz - 0.08, cz + 0.08, cc)
				px.cube(cx - 0.05, cx + 0.05, hh, hh + 0.03, cz - 0.05, cz + 0.05, cc.lightened(0.2))
			var dino = px.at(Transform3D(Basis(Vector3.UP, 0.6), Vector3(0.0, 0.015, 0.85)))
			var gc = Color("#3d9b4a")
			dino.cube(-0.08, 0.08, 0.12, 0.3, -0.16, 0.14, gc)
			dino.cube(-0.06, 0.06, 0.28, 0.45, 0.08, 0.2, gc)
			dino.cube(-0.06, 0.06, 0.4, 0.5, 0.14, 0.32, gc)
			dino.cube(-0.035, 0.035, 0.14, 0.22, -0.36, -0.16, gc)
			for sx in [-0.08, 0.03]:
				dino.cube(sx, sx + 0.05, 0.0, 0.14, -0.06, 0.04, gc)
			dino.cube(-0.05, 0.05, 0.4, 0.42, 0.26, 0.325, Color("#f4f6f7"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.6, 0.8)
			t.r = 1.2
		"sourdough":
			var s = _spot(c, 1.4, 0.6, 1.3)
			var px = s.x
			px.cube(-0.7, 0.7, 0.0, 0.88, 0.0, 0.6, pal.white)
			px.cube(-0.72, 0.72, 0.88, 0.92, 0.0, 0.63, pal.tile)
			RK.solid(px, 1.4, 0.92, 0.6)
			var dough = Color("#e8d9b5")
			px.cube(-0.5, -0.3, 0.92, 1.12, 0.2, 0.4, Color(0.8, 0.9, 0.95))
			px.cube(-0.56, -0.2, 1.1, 1.25, 0.14, 0.46, dough)
			px.cube(-0.3, 0.2, 0.92, 1.02, 0.1, 0.5, dough)
			px.cube(0.1, 0.5, 0.92, 0.98, 0.2, 0.62, dough)
			px.cube(0.3, 0.46, 0.5, 0.92, 0.6, 0.66, dough)
			px.cube(0.2, 0.6, 0.0, 0.05, 0.55, 0.95, dough)
			for sx in [-0.46, -0.34]:
				px.cube(sx, sx + 0.07, 1.25, 1.32, 0.3, 0.37, pal.white)
				px.cube(sx + 0.02, sx + 0.05, 1.27, 1.3, 0.37, 0.373, pal.dark)
			_label(px, "GERALD", Vector3(-0.4, 1.0, 0.405), 0.002, Color(0.2, 0.2, 0.2))
			t.pos = (s.xf as Transform3D) * Vector3(-0.2, 1.25, 0.6)
			t.r = 1.1
		# ---------------------------------------------------------------- shops
		"bank_vault":
			var s = _spot(c, 2.2, 1.6, 2.6, {"corner": true})
			var px = s.x
			var H = minf(float(s.room.h), 2.7)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_x(1.5, -1.1, 1.1, 0.0, H, 0.2, [[-0.45, 0.45, 0.0, 2.0]], pal.steel, true)
			pc.wall_z(-1.04, 0.0, 1.4, 0.0, H, 0.12, [], pal.steel, true)
			pc.wall_z(1.04, 0.0, 1.4, 0.0, H, 0.12, [], pal.steel, true)
			pc.cube(-1.1, 1.1, H, H + 0.06, 0.0, 1.6, pal.steel, true)
			# The round door, swung open.
			pc.box(Vector3(0.95, 2.0, 0.14), Vector3(0.9, 1.0, 2.0), pal.metal, Vector3(0, 70, 0), true)
			px.box(Vector3(0.5, 0.06, 0.04), Vector3(0.97, 1.1, 2.03), pal.gold, Vector3(0, 70, 0))
			px.box(Vector3(0.06, 0.5, 0.04), Vector3(0.97, 1.1, 2.03), pal.gold, Vector3(0, 70, 0))
			for k in 40:
				var cy = 0.3 + (k / 8) * 0.34
				var cx = -0.9 + (k % 8) * 0.257
				px.cube(cx - 0.11, cx + 0.11, cy, cy + 0.28, 0.0, 0.03, pal.metal)
				px.cube(cx - 0.02, cx + 0.02, cy + 0.12, cy + 0.16, 0.03, 0.04, pal.gold)
			px.cube(-0.3, 0.3, 0.0, 0.3, 0.5, 0.9, pal.steel)
			for k in 6:
				px.glow(-0.24 + (k % 3) * 0.17, -0.1 + (k % 3) * 0.17, 0.3 + (k / 3) * 0.06, 0.355 + (k / 3) * 0.06, 0.58, 0.82, Color("#ffd24a"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.7)
			t.r = 0.7
			t["hint_r"] = 3.0
		"pen_chain":
			var s = _spot(c, 0.9, 0.5, 1.2)
			var px = s.x
			px.cube(-0.4, 0.4, 0.0, 1.05, 0.05, 0.45, pal.wood_d)
			px.cube(-0.45, 0.45, 1.05, 1.1, 0.0, 0.5, RK.K(px, "#3a5f4a", RK.K_PLAIN))
			RK.solid(px, 0.9, 1.1, 0.5)
			px.cube(-0.05, 0.05, 1.1, 1.16, 0.2, 0.3, pal.dark)
			var ctr: Vector3 = (s.xf as Transform3D).affine_inverse() * (c.room.center() as Vector3)
			var prev = Vector3(0, 1.13, 0.3)
			for k in 60:
				var a = k * 0.55
				var rad = 0.3 + k * 0.035
				var q = Vector3(ctr.x * minf(k / 12.0, 1.0) + cos(a) * rad, 0.012 if k > 4 else 1.13 - k * 0.27, ctr.z * minf(k / 12.0, 1.0) + sin(a) * rad)
				var wq: Vector3 = (s.xf as Transform3D) * q
				if c.room.r.grow(-0.15).has_point(Vector2(wq.x, wq.z)):
					px.beam(prev, q, 0.014, pal.metal)
					prev = q
			px.cube(prev.x - 0.03, prev.x + 0.03, 0.0, 0.03, prev.z - 0.03, prev.z + 0.03, pal.gold)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.5)
			t.r = 1.1
		"toy_robot":
			var s = _spot(c, 1.2, 0.9, 2.2)
			var px = s.x
			var tin = RK.K(px, "#c0392b", RK.K_PAINTED_METAL)
			var tin2 = RK.K(px, "#2e86c1", RK.K_PAINTED_METAL)
			for sx in [-0.3, 0.1]:
				px.cube(sx, sx + 0.2, 0.0, 0.7, 0.3, 0.55, tin2)
				px.cube(sx - 0.03, sx + 0.23, 0.0, 0.1, 0.25, 0.65, pal.dark)
			px.cube(-0.38, 0.38, 0.7, 1.5, 0.2, 0.65, tin)
			px.glow(-0.2, 0.2, 1.0, 1.3, 0.65, 0.655, Color("#ffd60a"))
			for k in 3:
				px.glow(-0.16 + k * 0.13, -0.08 + k * 0.13, 0.82, 0.9, 0.65, 0.655, [Color("#39ff88"), Color("#ff3b30"), Color("#34c7ff")][k])
			for sx in [-0.56, 0.38]:
				px.cube(sx, sx + 0.18, 0.75, 1.45, 0.32, 0.52, tin2)
				px.cube(sx + 0.02, sx + 0.16, 0.6, 0.75, 0.34, 0.5, pal.metal)
			px.cube(-0.08, 0.08, 1.5, 1.58, 0.35, 0.5, pal.metal)
			RK.solid(px, 1.1, 1.58, 0.5, 0.0, 0.2)
			var an = _anim(c, "head", (s.xf as Transform3D) * Vector3(0, 1.58, 0.42), "spin", {"speed": 1.1, "basis": (s.xf as Transform3D).basis})
			an[1].cube(-0.25, 0.25, 0.0, 0.42, -0.2, 0.2, Color("#d4d7da"))
			an[1].glow(-0.17, -0.06, 0.22, 0.32, 0.2, 0.205, Color("#ffec6b"))
			an[1].glow(0.06, 0.17, 0.22, 0.32, 0.2, 0.205, Color("#ffec6b"))
			an[1].cube(-0.12, 0.12, 0.08, 0.12, 0.2, 0.205, Color("#1c1c1c"))
			an[1].cube(-0.015, 0.015, 0.42, 0.6, -0.015, 0.015, Color("#7d8790"))
			an[1].glow(-0.04, 0.04, 0.6, 0.68, -0.04, 0.04, Color("#ff3b30"))
			an[2].finish()
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.5, 0.9)
			t.r = 1.4
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"champion_poodle":
			var s = _spot(c, 1.3, 1.0, 1.9)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 0.45, 0.1, 0.9, K_velvet(px))
			px.cube(-0.55, 0.55, 0.45, 0.5, 0.05, 0.95, pal.gold)
			RK.solid(px, 1.1, 0.5, 0.9, 0.0, 0.05)
			var fl = pal.white
			for lg in [[-0.22, 0.3], [0.14, 0.3], [-0.22, 0.7], [0.14, 0.7]]:
				px.cube(lg[0], lg[0] + 0.05, 0.5, 0.85, lg[1], lg[1] + 0.05, fl)
				px.cube(lg[0] - 0.05, lg[0] + 0.1, 0.5, 0.64, lg[1] - 0.05, lg[1] + 0.1, fl)
			px.cube(-0.2, 0.2, 0.85, 1.1, 0.25, 0.6, fl)
			px.cube(-0.1, 0.1, 0.9, 1.0, 0.6, 0.8, fl)
			px.cube(-0.035, 0.035, 0.95, 1.2, 0.2, 0.26, fl)
			px.cube(-0.1, 0.1, 1.2, 1.4, 0.12, 0.32, fl)
			px.cube(-0.05, 0.05, 1.0, 1.3, 0.76, 0.84, fl)
			px.cube(-0.13, 0.13, 1.3, 1.52, 0.68, 0.94, fl)
			px.cube(-0.16, 0.16, 1.5, 1.7, 0.66, 0.9, fl)
			px.cube(-0.05, 0.05, 1.34, 1.42, 0.94, 1.06, fl)
			px.cube(-0.025, 0.025, 1.38, 1.42, 1.06, 1.08, pal.dark)
			for sx in [-0.16, 0.11]:
				px.cube(sx, sx + 0.05, 1.2, 1.5, 0.7, 0.8, fl)
			for k in 4:
				var cx = -0.45 + k * 0.3
				px.cube(cx - 0.06, cx + 0.06, 0.32, 0.44, 0.9, 0.905, Color("#1f3a93") if k % 2 else pal.red)
				px.cube(cx - 0.02, cx + 0.02, 0.18, 0.32, 0.9, 0.905, Color("#1f3a93") if k % 2 else pal.red)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 1.1)
		"navigator_burger":
			var s = _spot(c, 1.2, 1.0, 2.2)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 0.74, 0.1, 0.9, pal.wood)
			px.cube(-0.4, 0.4, 0.74, 0.77, 0.2, 0.8, pal.white)
			RK.solid(px, 1.0, 0.77, 0.8, 0.0, 0.1)
			var y = 0.77
			px.cube(-0.3, 0.3, y, y + 0.1, 0.2, 0.8, Color("#d99a4e"))
			y += 0.1
			for k in 9:
				px.cube(-0.32, 0.32, y, y + 0.06, 0.18, 0.82, Color("#5a3320"))
				y += 0.06
				if k % 2 == 0:
					px.box(Vector3(0.66, 0.012, 0.66), Vector3(0, y + 0.006, 0.5), Color("#f5c518"), Vector3(0, 45, 0))
					y += 0.012
				if k % 3 == 1:
					px.cube(-0.34, 0.34, y, y + 0.02, 0.16, 0.84, Color("#58a83a"))
					y += 0.02
				if k % 3 == 2:
					px.cube(-0.28, 0.28, y, y + 0.025, 0.22, 0.78, Color("#d63b2a"))
					y += 0.025
			px.cube(-0.3, 0.3, y, y + 0.16, 0.2, 0.8, Color("#d99a4e"))
			px.cube(-0.22, 0.22, y + 0.16, y + 0.22, 0.28, 0.72, Color("#d99a4e"))
			RK.solid(px, 0.6, y + 0.2 - 0.77, 0.6, 0.77, 0.2)
			px.cube(-0.005, 0.005, y + 0.22, y + 0.45, 0.495, 0.505, pal.wood)
			px.cube(0.005, 0.14, y + 0.36, y + 0.45, 0.498, 0.502, pal.red)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 1.1)
		"tire_throne":
			var s = _spot(c, 1.6, 1.1, 2.1)
			var px = s.x
			for k in 2:
				px.box(Vector3(0.75, 0.24, 0.75), Vector3(0, 0.12 + k * 0.25, 0.6), pal.dark, Vector3(0, k * 20.0, 0))
			for sx in [-0.6, 0.6]:
				for k in 4:
					px.box(Vector3(0.6, 0.22, 0.6), Vector3(sx, 0.11 + k * 0.23, 0.5), pal.dark, Vector3(0, k * 15.0, 0))
			for k in 3:
				px.box(Vector3(0.24, 0.72, 0.72), Vector3(0, 0.9 + k * 0.4, 0.14), pal.dark, Vector3(k * 8.0, 0, 0))
				px.box(Vector3(0.25, 0.38, 0.38), Vector3(0, 0.9 + k * 0.4, 0.14), pal.metal, Vector3(k * 8.0, 0, 0))
			RK.solid(px, 1.6, 0.9, 1.0)
			RK.solid(px, 0.4, 1.2, 0.5, 0.9)
			px.cube(-0.14, 0.14, 0.5, 0.58, 0.46, 0.74, pal.gold)
			for k in 5:
				px.cube(-0.14 + k * 0.06, -0.1 + k * 0.06, 0.58, 0.66, 0.46, 0.5, pal.gold)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 1.2)
		"chick_brooder":
			var s = _spot(c, 1.5, 0.9, 1.3)
			var px = s.x
			px.cube(-0.7, 0.7, 0.0, 0.5, 0.05, 0.85, pal.wood)
			px.cube(-0.66, 0.66, 0.42, 0.51, 0.09, 0.81, Color("#d8b450"))
			RK.solid(px, 1.4, 0.5, 0.85)
			for sx in [-0.7, 0.66]:
				px.cube(sx, sx + 0.04, 0.5, 0.75, 0.05, 0.85, pal.wood)
			px.cube(-0.7, 0.7, 0.5, 0.75, 0.05, 0.09, pal.wood)
			for k in 12:
				var q = Vector3(r.randf_range(-0.55, 0.55), 0.51, r.randf_range(0.18, 0.72))
				px.cube(q.x - 0.035, q.x + 0.035, q.y, q.y + 0.06, q.z - 0.035, q.z + 0.035, Color("#f7dc6f"))
				px.cube(q.x - 0.025, q.x + 0.025, q.y + 0.05, q.y + 0.1, q.z + 0.01, q.z + 0.06, Color("#f7dc6f"))
				px.cube(q.x - 0.008, q.x + 0.008, q.y + 0.065, q.y + 0.08, q.z + 0.06, q.z + 0.075, Color("#f39c12"))
			px.cube(-0.01, 0.01, 0.9, 1.3, 0.44, 0.46, pal.dark)
			px.cube(-0.12, 0.12, 0.84, 0.9, 0.33, 0.57, pal.metal)
			px.glow(-0.09, 0.09, 0.82, 0.84, 0.36, 0.54, Color("#ff4a2a"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.95, 0.5)
			t.r = 1.0
		"ship_bottle":
			var s = _spot(c, 2.4, 0.9, 1.7)
			var px = s.x
			px.cube(-1.1, 1.1, 0.0, 0.6, 0.1, 0.8, pal.wood_d)
			RK.solid(px, 2.2, 0.6, 0.7, 0.0, 0.1)
			var gl = Color(0.72, 0.9, 0.92)
			for sy in [0.6, 1.28]:
				px.cube(-0.9, 0.7, sy, sy + 0.02, 0.15, 0.75, gl)
			px.cube(-0.92, -0.9, 0.6, 1.3, 0.15, 0.75, gl)
			px.cube(0.7, 0.72, 0.6, 1.3, 0.15, 0.75, gl)
			px.cube(-0.9, 0.7, 0.6, 1.3, 0.15, 0.17, gl)
			px.cube(0.72, 1.05, 0.85, 1.05, 0.35, 0.55, gl)
			px.cube(1.05, 1.12, 0.87, 1.03, 0.37, 0.53, pal.wood)
			px.cube(-0.5, 0.3, 0.68, 0.82, 0.36, 0.54, pal.wood_d)
			px.cube(-0.6, -0.5, 0.74, 0.88, 0.4, 0.5, pal.wood_d)
			px.cube(0.3, 0.42, 0.74, 0.9, 0.4, 0.5, pal.wood_d)
			for mx in [-0.3, 0.05]:
				px.cube(mx - 0.01, mx + 0.01, 0.82, 1.24, 0.44, 0.46, pal.wood)
				px.cube(mx - 0.14, mx + 0.14, 0.9, 1.18, 0.455, 0.46, pal.white)
			px.cube(-0.31, -0.2, 1.2, 1.25, 0.447, 0.453, pal.dark)
			var ch = _spot(c, 0.7, 0.5, 0.6)
			ch.x.cube(-0.3, 0.3, 0.0, 0.32, 0.05, 0.45, pal.wood_d)
			ch.x.box(Vector3(0.6, 0.05, 0.4), Vector3(0, 0.44, 0.1), pal.wood_d, Vector3(-60, 0, 0))
			ch.x.glow(-0.26, 0.26, 0.32, 0.4, 0.09, 0.41, Color("#ffd24a"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 1.1)
			t.r = 1.4
		"mech_heifer":
			var s = _spot(c, 2.2, 2.2, 1.6)
			var px = s.x
			px.cube(-1.1, 1.1, 0.0, 0.25, 0.0, 2.2, pal.red)
			px.cube(-1.0, 1.0, 0.25, 0.3, 0.1, 2.1, Color("#f1c40f"))
			px.cube(-0.1, 0.1, 0.3, 0.75, 1.0, 1.2, pal.metal)
			RK.solid(px, 2.2, 0.3, 2.2)
			var an = _anim(c, "heifer", (s.xf as Transform3D) * Vector3(0, 0.75, 1.1), "buck", {"basis": (s.xf as Transform3D).basis})
			var hx = an[1]
			var hide = Color("#f4f1ea")
			hx.cube(-0.22, 0.22, 0.0, 0.42, -0.55, 0.45, hide)
			hx.cube(-0.225, 0.05, 0.1, 0.43, -0.3, 0.1, Color("#2b2b2b"))
			hx.cube(-0.15, 0.15, 0.25, 0.55, 0.45, 0.8, hide)
			hx.cube(-0.1, 0.1, 0.25, 0.4, 0.8, 0.92, Color("#f0b7b0"))
			for sx in [-0.22, 0.16]:
				hx.cube(sx, sx + 0.06, 0.55, 0.65, 0.5, 0.56, Color("#e8dcc0"))
			hx.cube(-0.12, 0.12, 0.42, 0.5, -0.2, 0.15, Color("#7b4a2a"))
			hx.cube(-0.02, 0.02, 0.2, 0.42, -0.62, -0.55, hide)
			an[2].finish()
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 1.1)
			t.r = 1.5
			t["hint_r"] = 3.0
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"eternal_hotdog":
			var s = _spot(c, 1.0, 0.6, 1.9)
			RK.prop("hotdog", s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.05))), r, pal, {"ctx": "shop"})
			var px = s.x
			px.cube(-0.15, 0.15, 1.02, 1.03, 0.6, 0.62, pal.gold)
			px.glow(-0.1, 0.1, 1.75, 1.8, 0.2, 0.4, Color("#fff2c8"))
			px.cube(-0.01, 0.01, 1.8, float(s.room.h), 0.29, 0.31, pal.dark)
			_label(px, "SINCE 1997", Vector3(0, 0.75, 0.57), 0.0025, Color(0.95, 0.9, 0.7))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.8)
			t.r = 1.0
		"domino_run":
			var room = c.room
			var rr: Rect2 = room.r.grow(-0.5)
			var n = 70
			for k in n:
				var u = float(k) / (n - 1)
				var q = Vector2(lerpf(rr.position.x, rr.end.x, u), rr.get_center().y + sin(u * TAU * 1.5) * minf(rr.size.y * 0.35, 1.6))
				if not room.is_free(Rect2(q.x - 0.03, q.y - 0.03, 0.06, 0.06), 0.02):
					continue
				var ang = atan2(cos(u * TAU * 1.5), 1.0)
				c.x.box(Vector3(0.012, 0.09, 0.045), Vector3(q.x, room.y + 0.045, q.y), Color("#1c1c1c") if k % 5 else Color("#f4f6f7"), Vector3(0, rad_to_deg(ang), 0), false)
			var mid = rr.get_center()
			t.pos = Vector3(mid.x, room.y + 0.5, mid.y)
			t.r = 1.4
		"almost_fixed":
			var s = _spot(c, 1.6, 0.9, 1.4)
			RK.prop("engine", s.x.at(Transform3D(Basis(), Vector3(-0.35, 0, 0.1))), r, pal)
			var px = s.x
			px.cube(0.2, 0.75, 0.0, 0.5, 0.2, 0.7, pal.steel)
			px.cube(0.22, 0.73, 0.5, 0.53, 0.22, 0.68, pal.dark)
			for k in 30:
				var qx = r.randf_range(0.25, 0.7)
				var qz = r.randf_range(0.25, 0.65)
				px.cube(qx, qx + 0.02, 0.53, 0.55, qz, qz + 0.02, pal.metal)
			_label(px, "ALMOST FIXED\nsince 1998", Vector3(0.47, 0.3, 0.705), 0.0025, Color(0.1, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.9)
		"two_dollar":
			var s = _spot(c, 1.4, 1.4, 1.6)
			var px = s.x
			px.cube(-0.2, 0.2, 0.0, 1.0, 0.5, 0.9, pal.white)
			RK.solid(px, 0.4, 1.0, 0.4, 0.0, 0.5)
			px.cube(-0.05, 0.05, 1.0, 1.14, 0.65, 0.75, pal.gold)
			px.glow(-0.052, 0.052, 1.04, 1.1, 0.648, 0.752, Color("#ffe066"))
			for cn in [[-0.6, 0.15], [0.6, 0.15], [-0.6, 1.25], [0.6, 1.25]]:
				px.cube(cn[0] - 0.03, cn[0] + 0.03, 0.0, 0.9, cn[1] - 0.03, cn[1] + 0.03, pal.gold)
			px.cube(-0.6, 0.6, 0.7, 0.74, 1.24, 1.26, pal.red)
			px.cube(-0.6, 0.6, 0.7, 0.74, 0.14, 0.16, pal.red)
			px.cube(-0.61, -0.59, 0.7, 0.74, 0.15, 1.25, pal.red)
			px.cube(0.59, 0.61, 0.7, 0.74, 0.15, 1.25, pal.red)
			_label(px, "$2", Vector3(0, 0.6, 0.905), 0.008, Color(0.1, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.7)
			t.r = 1.0
		"lost_found":
			var s = _spot(c, 1.8, 1.4, 1.7)
			var px = s.x
			for k in 45:
				var u = r.randf()
				var a = r.randf() * TAU
				var rad = (1.0 - u) * 0.75
				px.box(Vector3(r.randf_range(0.2, 0.42), r.randf_range(0.08, 0.16), r.randf_range(0.18, 0.34)), Vector3(cos(a) * rad, 0.06 + u * 1.15, 0.7 + sin(a) * rad * 0.8),
					Color.from_hsv(r.randf(), r.randf_range(0.3, 0.8), r.randf_range(0.5, 0.95)), Vector3(r.randf_range(-20, 20), r.randf_range(0, 180), r.randf_range(-20, 20)))
			RK.solid(px, 1.2, 0.9, 1.0, 0.0, 0.2)
			px.cube(-0.07, 0.07, 1.3, 1.33, 0.63, 0.77, pal.dark)
			for sx in [-0.1, 0.1]:
				for sz in [0.6, 0.8]:
					px.cube(sx - 0.05, sx + 0.05, 1.3, 1.34, sz - 0.05, sz + 0.05, Color("#34495e"))
			px.glow(-0.01, 0.01, 1.33, 1.35, 0.69, 0.71, Color("#ff3b30"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.5, 0.7)
			t.r = 1.2
		"lamp_unit":
			var s = _spot(c, 2.2, 1.6, 2.2)
			var px = s.x
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_z(-1.04, 0.0, 1.5, 0.0, 2.3, 0.1, [], pal.steel, true)
			pc.wall_z(1.04, 0.0, 1.5, 0.0, 2.3, 0.1, [], pal.steel, true)
			pc.cube(-1.1, 1.1, 2.3, 2.38, 0.0, 1.6, pal.steel, true)
			px.cube(-1.0, 1.0, 2.1, 2.3, 1.45, 1.55, Color("#e67e22"))
			for k in 12:
				var cx = -0.8 + (k % 4) * 0.53
				var cz = 0.25 + (k / 4) * 0.42
				var base_h = [0.0, 0.45, 0.8][k % 3]
				if base_h > 0.0:
					px.cube(cx - 0.18, cx + 0.18, 0.0, base_h, cz - 0.16, cz + 0.16, pal.card)
				Breakable.add(px, "lamp", Transform3D(Basis(), Vector3(cx, base_h, cz)), {"ctx": "shop", "color": Color(Breakable.CERAMIC[k % 7])})
				px.glow(cx - 0.06, cx + 0.06, base_h + 0.27, base_h + 0.37, cz - 0.06, cz + 0.06, Color("#ffe6a8"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.8)
			t.r = 1.0
		"claims_wall":
			var s = _spot(c, 2.4, 0.1, 2.2, {"flat": true, "from": 0.7})
			var px = s.x
			for k in 10:
				var cx = -0.96 + (k % 5) * 0.48
				var cy = 1.15 + (k / 5) * 0.55
				px.cube(cx - 0.2, cx + 0.2, cy - 0.22, cy + 0.22, 0.0, 0.025, pal.dark)
				px.cube(cx - 0.17, cx + 0.17, cy - 0.12, cy + 0.19, 0.025, 0.03, Color.from_hsv(r.randf(), 0.25, 0.85))
				px.cube(cx - 0.17, cx + 0.17, cy - 0.19, cy - 0.13, 0.025, 0.03, pal.white)
				px.cube(cx - 0.035, cx + 0.035, cy + 0.02, cy + 0.035, 0.03, 0.034, pal.dark)
				px.cube(cx - 0.012, cx + 0.012, cy - 0.005, cy + 0.06, 0.03, 0.034, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.4
		"big_ear":
			var s = _spot(c, 1.2, 0.8, 2.1)
			var px = s.x
			var skin = Color("#f0b7a0")
			px.cube(-0.3, 0.3, 0.0, 0.3, 0.15, 0.65, pal.white)
			px.cube(-0.5, 0.5, 0.3, 2.0, 0.3, 0.5, skin)
			px.cube(-0.4, 0.4, 0.5, 1.8, 0.5, 0.56, skin.darkened(0.12))
			px.cube(-0.5, -0.35, 0.3, 2.0, 0.5, 0.62, skin)
			px.cube(-0.5, 0.5, 1.85, 2.0, 0.5, 0.62, skin)
			px.cube(0.3, 0.5, 0.9, 2.0, 0.5, 0.6, skin)
			px.cube(-0.2, 0.3, 0.3, 0.75, 0.5, 0.66, skin)
			px.cube(-0.1, 0.12, 1.0, 1.3, 0.56, 0.565, Color("#3a2020"))
			px.cube(-0.06, 0.06, 0.78, 0.98, 0.56, 0.58, Color("#7b4a2a"))
			RK.solid(px, 1.0, 2.0, 0.5, 0.0, 0.15)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.15, 0.85)
			t.r = 0.8
		"backpack_king":
			var s = _spot(c, 1.2, 0.9, 2.1)
			var px = s.x
			px.cube(-0.4, 0.4, 0.0, 0.2, 0.1, 0.8, K_velvet(px))
			px.cube(-0.14, 0.14, 0.2, 1.0, 0.36, 0.54, pal.white)
			px.cube(-0.2, 0.2, 1.0, 1.55, 0.34, 0.56, pal.white)
			px.cube(-0.1, 0.1, 1.55, 1.8, 0.36, 0.54, pal.white)
			px.cube(-0.12, 0.12, 1.8, 1.86, 0.34, 0.56, pal.gold)
			for k in 5:
				px.cube(-0.12 + k * 0.05, -0.09 + k * 0.05, 1.86, 1.94, 0.34, 0.37, pal.gold)
			for k in 14:
				var a = k * TAU / 7.0
				var yy = 0.75 + (k / 7) * 0.5 + (k % 2) * 0.1
				px.box(Vector3(0.26, 0.34, 0.16), Vector3(cos(a) * 0.3, yy, 0.45 + sin(a) * 0.24), Color.from_hsv(k * 0.071, 0.7, 0.85), Vector3(0, -rad_to_deg(a) + 90.0, 0))
			RK.solid(px, 0.9, 1.9, 0.8, 0.0, 0.05)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 1.0)
		"sombrero_lobster":
			var s = _spot(c, 1.8, 0.6, 1.7)
			var px = s.x
			px.cube(-0.9, 0.9, 0.0, 0.8, 0.0, 0.6, pal.wood_d)
			px.glow(-0.86, 0.86, 0.8, 1.5, 0.03, 0.52, Color("#2f9ec4"))
			px.cube(-0.9, 0.9, 1.5, 1.6, 0.0, 0.6, pal.wood_d)
			RK.solid(px, 1.8, 1.6, 0.6)
			var lob = Color("#e0452a")
			px.glow(-0.2, 0.15, 0.86, 0.96, 0.52, 0.53, lob)
			px.glow(0.15, 0.3, 0.88, 0.94, 0.52, 0.53, lob)
			px.glow(-0.34, -0.2, 0.92, 1.04, 0.52, 0.53, lob)
			px.glow(-0.4, -0.3, 1.02, 1.12, 0.52, 0.53, lob)
			px.glow(-0.24, -0.14, 0.96, 1.08, 0.52, 0.53, lob)
			px.glow(-0.27, 0.03, 0.96, 0.985, 0.53, 0.54, Color("#e8c36a"))
			px.glow(-0.19, -0.05, 0.985, 1.08, 0.53, 0.54, Color("#e8c36a"))
			px.glow(-0.19, -0.05, 1.0, 1.02, 0.54, 0.545, Color("#c0392b"))
			for k in 5:
				px.glow(0.5 + k * 0.05, 0.52 + k * 0.05, 0.9 + k * 0.1, 0.92 + k * 0.1, 0.52, 0.53, Color("#eaf6ff"))
			t.pos = (s.xf as Transform3D) * Vector3(-0.1, 1.1, 0.95)
			t.r = 1.0
		_:
			# Unknown id: a pedestal with a question mark, so it can still be found.
			var s = _spot(c, 0.6, 0.6, 1.2)
			s.x.cube(-0.2, 0.2, 0.0, 0.9, 0.1, 0.5, pal.white)
			s.x.glow(-0.06, 0.06, 0.9, 1.05, 0.24, 0.36, Color("#ffd86b"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.3)
	return t


static func K_velvet(px) -> Color:
	return RK.K(px, "#6b1f2a", RK.K_FABRIC)
