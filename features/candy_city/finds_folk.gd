extends RefCounted
## Candy City finds: Glonk one-offs (each doing one odd thing, with a few
## lines), the seven runaway gummy bears and the six misfiled Earth samples.
## The first visit to a Glonk is the find; after that it just talks.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const C = preload("res://features/candy_city/candy_palette.gd")

var f
var T
var b
var city


func _init(finds) -> void:
	f = finds
	T = finds.T
	b = finds.b
	city = finds.city


static func dir(a: float) -> Vector3:
	return Vector3(sin(a), 0, cos(a))


# --- Sets ---------------------------------------------------------------------------

## A runaway gummy bear (island space; they are on roofs and ledges, so no
## spot()).
func bear(isl: Dictionary, id: String, at: Vector3, yaw: float, _what: String) -> void:
	var n = int(id.get_slice("_", 1))
	f.kit_bear(isl.kit, at, yaw, C.BRIGHTS[(n * 3) % 7], 1.3)
	isl.kit.col_sph(at + Vector3(0, 0.45, 0), 0.38)
	f.place(id, isl.c + at + Vector3(0, 0.6, 0), 1.7)
	f.recipes[id] = [["at", isl.c + at + Vector3(0.7, 0.9, 0.7), 30]]


const SAMPLES := {
	"es_1": "EARTH SAMPLE 1\n'guardian, small, bearded'\n(does nothing. suspicious.)",
	"es_2": "EARTH SAMPLE 2\n'hat, ceremonial, orange'\n(found on a road. many more.)",
	"es_3": "EARTH SAMPLE 3\n'waterfowl, yellow'\n(squeaks. refuses to fly.)",
	"es_4": "EARTH SAMPLE 4\n'foot glove, single'\n(the other one was never found.)",
	"es_5": "EARTH SAMPLE 5\n'fruit, armoured'\n(intern still recovering.)",
	"es_6": "EARTH SAMPLE 6\n'wand, many buttons'\n(controls the glowing rectangle.)",
}

## A misfiled Earth sample in a jar. On a deck (at.y == 0) it finds itself
## a free spot; anywhere else it goes exactly where it is put.
func sample(isl: Dictionary, id: String, at: Vector3) -> void:
	if at.y == 0.0 and float(isl.r) > 0.0:
		at = f.spot(isl, at, 0.6)
	var k: Kit = isl.kit
	var m = f.jar(k, at)
	match id:
		"es_1":
			k.sph(m - Vector3(0, 0.1, 0), Vector3(0.3, 0.36, 0.3), C.SKY, true, "matte")
			k.sph(m + Vector3(0, 0.12, 0.08), Vector3(0.2, 0.2, 0.16), C.FROST, true, "matte")
			k.cone(m + Vector3(0, 0.17, 0), 0.13, 0.3, C.RED, true, "matte")
		"es_2":
			k.cone(m - Vector3(0, 0.28, 0), 0.2, 0.56, Color(1.0, 0.5, 0.1), true, "matte")
			k.box(m - Vector3(0, 0.3, 0), Vector3(0.46, 0.04, 0.46), Color(1.0, 0.5, 0.1), true, "matte")
		"es_3":
			k.sph(m - Vector3(0, 0.15, 0), Vector3(0.4, 0.3, 0.3), C.LEMON, true)
			k.sph(m + Vector3(0.12, 0.08, 0), 0.11, C.LEMON, true)
			k.cone(m + Vector3(0.22, 0.06, 0), 0.04, 0.1, Color(1.0, 0.5, 0.1), true, "candy", Basis(Vector3.FORWARD, PI * 0.5))
		"es_4":
			k.box(m, Vector3(0.16, 0.44, 0.16), C.FROST, true, "matte")
			k.box(m + Vector3(0.1, -0.26, 0), Vector3(0.36, 0.14, 0.16), C.FROST, true, "matte")
			k.box(m + Vector3(0, 0.18, 0), Vector3(0.17, 0.08, 0.17), C.RED, true, "matte")
		"es_5":
			k.sph(m - Vector3(0, 0.1, 0), Vector3(0.34, 0.44, 0.34), Color(0.95, 0.75, 0.2), true, "matte")
			for i in 4:
				k.cone(m + Vector3(0, 0.1, 0), 0.07, 0.3, Color(0.3, 0.7, 0.3), true, "matte", Basis(Vector3(cos(i * 1.6), 0, sin(i * 1.6)), 0.5))
		_:
			k.box(m, Vector3(0.16, 0.5, 0.06), C.LICORICE, true, "matte")
			for i in 6:
				k.sph(m + Vector3(-0.04 + 0.08 * (i % 2), -0.15 + 0.12 * (i / 2), 0.035), 0.022, C.BRIGHTS[i], true, "glow")
	f.tag(isl, SAMPLES[id], at + Vector3(0, 2.05, 0), 8.0, 0.0019)
	f.place(id, isl.c + m + Vector3(0, 0.3, 0), 1.5)
	f.recipes[id] = [["at", isl.c + m + Vector3(0.7, 0.4, 0.7), 30]]


# --- Sprinkle Square ----------------------------------------------------------------

func queue(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.3)
	var k: Kit = isl.kit
	var fw = dir(yaw)
	k.cane(at + fw * 2.0, at + fw * 2.0 + Vector3(0, 1.6, 0), 0.05, 0.3, true)
	k.col_cyl(at + fw * 2.0, 0.05, 1.6)
	k.box(at + fw * 2.0 + Vector3(0, 1.75, 0), Vector3(0.9, 0.36, 0.04), C.FROST, true, "matte", Kit.yaw(yaw))
	f.plate(isl, "QUEUE HERE", at + fw * 1.97 + Vector3(0, 1.75, 0), yaw + PI, 9.0, 0.0022, Color(0.5, 0.1, 0.2)).outline_size = 0
	var first = null
	for i in 4:
		var g = f.glonk(isl, at + fw * (1.1 - i * 0.85), yaw, 300 + i, "", 34.0, 0.9 + 0.05 * (i % 2), true)
		if i == 1:
			first = g
	f.chat(isl, first, at, "The Queue", ["We do not know what the queue is for. It is going very well.", "No pushing in. The back is that way. So is the front, we think.", "I have been here since Tuesday. I am second. I was first."], "g_queue", 2.6)
	f.shared["queue_at"] = isl.c + at


func sweeper(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var s = Kit.yaw(yaw).x
	k.tube(at + s * 0.45 + Vector3(0, 0.05, 0.3), at + s * 0.4 + Vector3(0, 1.3, 0), 0.025, C.WAFER, true)
	k.box(at + s * 0.45 + Vector3(0, 0.07, 0.34), Vector3(0.4, 0.12, 0.1), C.LEMON, true, "matte")
	for i in 14:
		k.box(at + dir(yaw + 0.6) * 0.9 + Vector3(cos(i * 2.4) * 0.03 * i, 0.03 + 0.012 * (14 - i), sin(i * 2.4) * 0.03 * i), Vector3(0.05, 0.05, 0.14), C.BRIGHTS[i % 7], true, "candy", Kit.yaw(i * 1.1))
	var g = f.glonk(isl, at, yaw, 310, "Swish\nSprinkle Sweeper")
	f.chat(isl, g, at, "Swish", ["I sweep the sprinkles. Then it sprinkles. I have a system and the sky hates it.", "Forecast says heavy sprinkles. I have requested a bigger broom. And a smaller sky.", "Mind the pile. That pile is four years of my life."], "g_sweeper")


func cloud_measure(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.4)
	var k: Kit = isl.kit
	var q = at + dir(yaw) * 1.0 + Vector3(0, 1.7, 0)
	for e in [[0, 0, 0, 0.9], [0.4, -0.05, 0.1, 0.65], [-0.4, -0.05, -0.1, 0.7], [0.1, 0.22, 0.1, 0.6]]:
		k.sph(q + Vector3(e[0], e[1], e[2]), Vector3.ONE * e[3], C.FROST, true, "matte")
	k.tube(at + dir(yaw) * 1.0, q - Vector3(0, 0.35, 0), 0.012, C.LICORICE, true)
	k.box(q + Vector3(0, -0.5, 0), Vector3(1.2, 0.04, 0.02), C.LEMON, true, "matte", Kit.yaw(yaw + PI * 0.5))
	var g = f.glonk(isl, at, yaw, 311, "Tolly\nCloud Surveyor")
	f.chat(isl, g, at, "Tolly", ["Hold still, cloud. One point two metres. No. One point three. It keeps DOING that.", "Clouds have no edges. My whole department is about the edges.", "I measured this one yesterday. Different cloud, it turns out. Same attitude."], "g_cloud_measure")


# --- Cocoa Falls --------------------------------------------------------------------

func fisher(isl: Dictionary, a: float) -> void:
	var at = f.spot(isl, dir(a) * (float(isl.r) - 2.6), 0.9)
	var k: Kit = isl.kit
	var out = Vector3(at.x, 0, at.z).normalized()
	var tip = at + out * 3.4 + Vector3(0, 2.2, 0)
	k.tube(at + out * 0.3 + Vector3(0, 0.6, 0), tip, 0.02, C.WAFER, true)
	k.tube(tip, tip + Vector3(0, -6.5, 0), 0.008, C.FROST, true)
	for e in [[0, 0, 0, 1.2], [0.5, -0.1, 0.1, 0.8], [-0.5, -0.1, -0.1, 0.9]]:
		k.sph(tip + Vector3(e[0], e[1] - 6.9, e[2]), Vector3.ONE * e[3], C.PINK.lightened(0.5), true, "matte")
	k.cyl(at - out * 0.2 + Kit.yaw(a).x * 0.6, 0.18, 0.3, C.MINT, true)
	var g = f.glonk(isl, at, a, 320, "Bobbin\nCloud Angler")
	f.chat(isl, g, at, "Bobbin", ["Shh. I have had a nibble. It was a small cumulus. I threw it back.", "The big one got away. It was this wide. It was a weather system.", "Bait? Sprinkles. Clouds love sprinkles. That is where they come from."], "g_fisher")


func union(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var s = Kit.yaw(yaw).x
	k.cane(at + s * 0.5, at + s * 0.5 + Vector3(0, 1.9, 0), 0.03, 0.25, true)
	k.box(at + s * 0.5 + Vector3(0, 2.0, 0), Vector3(1.1, 0.7, 0.04), C.FROST, true, "matte", Kit.yaw(yaw))
	for e in [0.0, PI]:
		f.plate(isl, "INTERNS\nDEMAND\nCRYSTALS", at + s * 0.5 + Vector3(0, 2.0, 0) + dir(yaw + e) * 0.03, yaw + e, 12.0, 0.0024, Color(0.7, 0.1, 0.2)).outline_size = 0
	var g = f.glonk(isl, at, yaw, 321, "Pim\nIntern (on strike)")
	f.chat(isl, g, at, "Pim", ["What do we want? Crystals! When do we want them? After lunch, if that is convenient.", "Moop says this is a 'learning opportunity'. I have learned to hold a sign.", "Do not cross the picket line. It is that sprinkle there. And that one."], "g_union")


# --- Gingerbread Row ----------------------------------------------------------------

func complaint(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.5)
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	var desk = at + bs.z * 0.8
	k.box(desk + Vector3(0, 0.4, 0), Vector3(1.4, 0.8, 0.6), C.WAFER, false, "matte", bs)
	k.col_box(desk + Vector3(0, 0.4, 0), Vector3(1.4, 0.8, 0.6), bs)
	k.box(desk + Vector3(0, 0.81, 0), Vector3(0.4, 0.02, 0.3), C.FROST, true, "matte", bs)
	var tray = desk + bs.x * 0.5 + Vector3(0, 0.84, 0)
	k.box(tray, Vector3(0.36, 0.06, 0.3), C.LICORICE, true, "matte", bs)
	f.plate(isl, "IN", tray + bs.z * 0.31 + Vector3(0, -0.2, 0), yaw, 6.0, 0.002)
	f.plate(isl, "FORM 9-C: NOISE (INSECT)\ncomplaints so far today: 41", desk + bs.z * 0.31 + Vector3(0, 0.45, 0), yaw, 9.0, 0.0019)
	var g = f.glonk(isl, at, yaw, 330, "Grizzle\nComplaints (all of them)")
	f.chat(isl, g, at, "Grizzle", ["Name of offender: 'Insect, Loud'. Nature of offence: 'being'. Sign here. You have no hands. Typical.", "I am filing this one about the last one being ignored.", "Your propellers are in the wrong key. That is forms 12 through 15."], "g_complaint")
	f.shared["in_tray"] = isl.c + tray + Vector3(0, 0.2, 0)


func translator(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var s = Kit.yaw(yaw).x
	k.cyl(at + s * 0.7, 0.05, 0.9, C.FROST, true)
	k.box(at + s * 0.7 + Vector3(0, 0.98, 0), Vector3(0.44, 0.04, 0.34), C.JAM, true, "matte", Kit.yaw(yaw) * Basis(Vector3.RIGHT, 0.4))
	f.plate(isl, "INSECT - GLONK\nPHRASE BOOK\n(1 page)", at + s * 0.7 + Vector3(0, 1.3, 0), yaw, 7.0, 0.0017)
	var g = f.glonk(isl, at, yaw, 331, "Vex\nInterpreter (Insect)")
	f.chat(isl, g, at, "Vex", ["BZZ. BZZZT. BZ. (I am told that means 'hello, your invoice is overdue'.)", "BZZZ? No? I spent six years on that accent.", "Your dialect is 'whine, high'. Mine is textbook. One of us is wrong and it is you."], "g_translator")


# --- Peppermint Point ---------------------------------------------------------------

func painter(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var s = Kit.yaw(yaw).x
	k.cyl(at + s * 0.6, 0.16, 0.26, C.FROST, true)
	k.cyl(at + s * 0.6 + Vector3(0, 0.2, 0), 0.14, 0.07, C.RED, true)
	k.tube(at - s * 0.4 + Vector3(0, 0.5, 0.25), at - s * 0.45 + Vector3(0, 1.1, 0.5), 0.015, C.WAFER, true)
	var g = f.glonk(isl, at, yaw, 340, "Dab\nStripe Maintenance")
	f.chat(isl, g, at, "Dab", ["Red stripe, white stripe, red stripe. Twenty-four metres of mast. By the time I finish the top the bottom has been licked.", "No, it does not come in pre-striped. Who told you that. Was it Wim.", "Stand back, you will get red on you. Or white. Depends where I am up to."], "g_painter")


func spotter(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var fw = dir(yaw)
	for i in 3:
		k.tube(at + fw * 0.7 + dir(i * 2.1) * 0.3, at + fw * 0.7 + Vector3(0, 1.1, 0), 0.02, C.LICORICE, true)
	k.tube(at + fw * 0.55 + Vector3(0, 1.12, 0), at + fw * 1.0 + Vector3(0, 1.3, 0), 0.07, C.SKY, true)
	var g = f.glonk(isl, at, yaw, 341, "Peep\nDrone Spotter")
	f.chat(isl, g, at, "Peep", ["09:14. Insect, loud, heading north. 09:15. Insect, loud, looking at me. 09:15. Writing that down.", "I have spotted one drone. It is you. I have spotted you 600 times. A record.", "Could you fly past again but slower? I blinked."], "g_spotter")


# --- Layer Cake Heights ---------------------------------------------------------------

func statue(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.0)
	var k: Kit = isl.kit
	k.cyl(at, 0.55, 0.5, C.FROST, false, "matte")
	k.col_cyl(at, 0.55, 0.5)
	f.plate(isl, "STATUE\n(definitely)", at + dir(yaw) * 0.57 + Vector3(0, 0.28, 0), yaw, 7.0, 0.0018, Color(0.4, 0.2, 0.25)).outline_size = 0
	var g = f.glonk(isl, at + Vector3(0, 0.5, 0), yaw, 350, "", 42.0)
	g.look_at_camera = false
	g.auto_greet = false
	f.chat(isl, g, at + Vector3(0, 0.5, 0), "The Statue", ["...", "I am a statue. Statues do not talk. Drat.", "Please move along. I am being art."], "g_statue")
	f.shared["statue"] = {"g": g, "p": isl.c + at + Vector3(0, 1.05, 0)}


func inventor(isl: Dictionary, a: float) -> void:
	var at = f.spot(isl, dir(a) * (float(isl.r) - 3.0), 1.2)
	var k: Kit = isl.kit
	var q = at + Kit.yaw(a).x * 0.9
	k.cyl(q, 0.05, 1.3, C.FROST, true)
	k.dome(q + Vector3(0, 1.75, 0), 0.4, 0.3, C.PINK, true)
	for i in 4:
		k.tube(q + Vector3(0, 1.75, 0) + dir(i * PI * 0.5) * 0.38, q + Vector3(0, 1.38, 0), 0.006, C.LICORICE, true)
	k.sph(q + Vector3(0, 1.36, 0), 0.08, C.BRIGHTS[4], true)
	var g = f.glonk(isl, at, a + PI, 351, "Flum\nGumball Safety")
	f.chat(isl, g, at, "Flum", ["A parachute. For gumballs. Do you know how many we lose over the edge? Neither do I. That is the problem.", "Test 31: the gumball landed safely. On a cow. The cow has filed a complaint.", "Next: a helmet for sprinkles. Very small. I have a tweezers budget."], "g_inventor")


func tourist(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var fw = dir(yaw)
	for i in 3:
		k.tube(at + fw * 0.7 + dir(i * 2.1) * 0.25, at + fw * 0.7 + Vector3(0, 1.0, 0), 0.02, C.LICORICE, true)
	k.box(at + fw * 0.7 + Vector3(0, 1.1, 0), Vector3(0.3, 0.22, 0.2), C.LICORICE, true, "matte", Kit.yaw(yaw))
	k.cyl(at + fw * 0.8 + Vector3(0, 1.1, 0), 0.07, 0.12, C.SKY, true, "candy", Kit.up_basis(fw))
	var g = f.glonk(isl, at, yaw, 352, "Gawp\nOn Holiday")
	f.chat(isl, g, at, "Gawp", ["I came all this way to photograph the Grand Gateau. It is behind me? No. I think I would know.", "Forty pictures of sky. The folks at home will be thrilled. They love sky.", "Could you take one of me? You have no hands. This holiday is cursed."], "g_tourist")


# --- The Observation Deck -----------------------------------------------------------

## A very small class: "Earth: why?" The school bell rings when bumped.
func school(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 2.5)
	var k: Kit = isl.kit
	var bs = Kit.yaw(yaw)
	var board = at - bs.z * 1.6
	k.box(board + Vector3(0, 1.3, 0), Vector3(2.4, 1.4, 0.08), Color(0.15, 0.3, 0.22), false, "matte", bs)
	k.col_box(board + Vector3(0, 1.3, 0), Vector3(2.4, 1.4, 0.08), bs)
	for s in [-1.1, 1.1]:
		k.cane(board + bs.x * s, board + bs.x * s + Vector3(0, 2.0, 0), 0.04, 0.3, true)
	f.plate(isl, "EARTH: WHY?\n1. who put it there\n2. what is 'kale' for\n3. homework: avoid", board + bs.z * 0.06 + Vector3(0, 1.3, 0), yaw, 16.0, 0.003, Color(0.95, 1, 0.9))
	var all: Array = []
	var teacher = f.glonk(isl, board + bs.z * 0.6 + bs.x * 1.5, yaw, 360, "Miss Plink", 36.0)
	all.append(teacher)
	for i in 4:
		all.append(f.glonk(isl, at + bs.x * (-0.9 + (i % 2) * 1.8 - 0.3) + bs.z * (0.3 + (i / 2) * 0.9), yaw + PI, 361 + i, "", 30.0, 0.5, true))
	var bp = board - bs.x * 1.6 + bs.z * 0.5
	k.cane(bp, bp + Vector3(0, 1.5, 0), 0.04, 0.25, true)
	k.col_cyl(bp, 0.04, 1.5)
	k.dome(bp + Vector3(0, 1.5, 0), 0.2, 0.24, C.GOLD, true)
	var bell: Vector3 = isl.c + bp + Vector3(0, 1.6, 0)
	T.button(bell, 0.3, func(_pt):
		T.snd("tonk", bell, 4.0, 2.6, 90.0)
		for g in all:
			g.cheer()
		T.emit("bell", "school"))
	f.chat(isl, teacher, at, "Miss Plink", ["Class, this is an Earth insect. Do not feed it. Nib, stop feeding it.", "Today: 'Earth: why?' Tomorrow: 'Earth: still?'", "Who can tell me what a human is for? Nobody? Correct."], "g_class", 2.8)
	f.shared["school"] = {"all": all, "p": isl.c + at, "bell": bell}


# --- The rest ------------------------------------------------------------------------

func counter(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var fw = dir(yaw)
	k.sph(at + fw * 0.9 + Vector3(0, 0.1, 0), Vector3(1.0, 0.4, 1.0), C.FROST, true, "matte")
	for i in 16:
		k.box(at + fw * 0.9 + Vector3(cos(i * 2.4) * 0.025 * i, 0.22 + 0.01 * (16 - i), sin(i * 2.4) * 0.025 * i), Vector3(0.04, 0.04, 0.12), C.BRIGHTS[i % 7], true, "candy", Kit.yaw(i * 0.9))
	var g = f.glonk(isl, at, yaw, 370, "Tot\nSprinkle Auditor")
	f.chat(isl, g, at, "Tot", ["Four thousand and six, four thousand and sev... oh, WONDERFUL. One. Two.", "Do you know what your rotor wash does to a sorted pile? I do. I have a form.", "One. Two. Three. Do not. Say. Anything."], "g_counter")


func lost(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.2)
	var k: Kit = isl.kit
	var s = Kit.yaw(yaw).x
	k.cane(at + s * 0.8, at + s * 0.8 + Vector3(0, 2.0, 0), 0.04, 0.3, true, Color(0.4, 0.4, 0.45), Color(0.8, 0.8, 0.85))
	k.col_cyl(at + s * 0.8, 0.04, 2.0)
	for i in 3:
		k.box(at + s * 0.8 + Vector3(0, 1.3 + i * 0.28, 0) + dir(yaw + i * 2.2) * 0.3, Vector3(0.6, 0.18, 0.03), C.PASTELS[i], true, "matte", Kit.yaw(yaw + i * 2.2 + PI * 0.5))
	k.box(at + dir(yaw) * 0.42 + Vector3(0, 0.62, 0), Vector3(0.5, 0.36, 0.02), C.FROST, true, "matte", Kit.yaw(yaw) * Basis(Vector3.RIGHT, -0.5))
	var g = f.glonk(isl, at, yaw, 371, "Wend\nLost")
	f.chat(isl, g, at, "Wend", ["Excuse me. Is this Neptune? My map says Neptune. It is a map of Neptune, to be fair.", "I asked the groundskeeper for directions. He pointed down. Everyone here points down.", "If you see a ring system, tell it I am running late."], "g_lost")


func yoga(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.0)
	var k: Kit = isl.kit
	k.box(at + Vector3(0, 0.02, 0), Vector3(0.9, 0.04, 1.6), C.LILAC, true, "matte", Kit.yaw(yaw))
	var g = b._person(isl, at + Vector3(0, 1.12, 0), 372, yaw, 40.0)
	g.rotation = Vector3(0, yaw, PI)
	g.look_at_camera = false
	g.auto_greet = false
	k.col_cyl(at, 0.3, 1.1)
	b._label(isl, "Om\nDownward-Facing Gumdrop", at + Vector3(0, 1.8, 0), 0.0, 0.003, Color.WHITE, 11.0, true)
	f.chat(isl, g, at, "Om", ["Breathe in. Breathe out. I am one with the geyser. The geyser is one with my hat. It took my hat.", "This pose is called 'the right way up'. You are doing it wrong.", "Namaste. That is Earth for 'please hover somewhere else'."], "g_yoga")


## Tea for one, with a chair kept for the insect. Land on it.
func tea_for_one(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 1.0)
	var k: Kit = isl.kit
	var fw = dir(yaw)
	k.cyl(at, 0.06, 0.5, C.FROST, true)
	k.cyl(at + Vector3(0, 0.5, 0), 0.4, 0.05, C.COOKIE, true, "matte")
	k.col_cyl(at, 0.4, 0.55)
	isl.brk.put("teacup", Transform3D(Basis(), at + Vector3(0.12, 0.55, 0.05)), C.PINK, {"s": 1.2})
	var chair = at + fw * 0.75
	k.cyl(chair, 0.05, 0.3, C.FROST, true)
	k.cyl(chair + Vector3(0, 0.3, 0), 0.22, 0.06, C.RED, true)
	k.col_cyl(chair, 0.22, 0.36)
	f.plate(isl, "RESERVED\n(insect)", chair + Vector3(0, 0.8, 0), yaw, 6.0, 0.0017)
	var gp = at - fw * 0.75
	var g = f.glonk(isl, gp, yaw, 373, "Aunt Dolly", 40.0)
	f.chat(isl, g, gp, "Aunt Dolly", ["Sit, sit. I kept you a chair. It is the small one.", "One lump or nine? I am out of one.", "The bears never invite me. I am not bitter. This tea is, though."], "", 2.0)
	var seat: Vector3 = isl.c + chair + Vector3(0, 0.46, 0)
	f.perch(seat, 0.4, 1.0, func():
		g.cheer()
		T.egg("g_tea"))
	f.places_at["g_tea"] = seat
	f.rec("g_tea", [["at", seat, 90]])


func bubble_herd(isl: Dictionary, at: Vector3, yaw: float) -> void:
	at = f.spot(isl, at, 0.9)
	var k: Kit = isl.kit
	var s = Kit.yaw(yaw).x
	k.cane(at + s * 0.5, at + s * 0.5 + Vector3(0, 1.5, 0), 0.03, 0.25, true)
	k.torus(at + s * 0.36 + Vector3(0, 1.5, 0), 0.14, C.RED, true, "candy", Basis(Vector3.RIGHT, PI * 0.5))
	var g = f.glonk(isl, at, yaw, 374, "Ogg\nBubble Shepherd")
	f.chat(isl, g, at, "Ogg", ["Come by! Come BY! Away to me! ...They never listen. They are bubbles.", "I had forty this morning. I have had forty every morning. I end each day with none.", "I used to do sheep. Sheep do not POP when you look at them."], "g_bubble_herd")
