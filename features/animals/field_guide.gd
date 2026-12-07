extends RefCounted
## Field guide: which species the pilot has seen and which wildlife
## interactions they have completed. Owned by the animals manager
## (animals.gd), which is in group "wildlife" and exposes get_status().
##
## Saved in drone.inventory["wildlife"] (written with drone.save_game() a
## couple of seconds after a change; Frontend's autosave also covers it):
##   "species": {"<species id>": first-seen unix time (int)}
##   "done":    {"<interaction id>": times completed (int)}
##
## Rewards come from rewards.gd: a first sighting pays NEW_SPECIES_CRYSTALS;
## an interaction pays its TABLE entry in full the first time, then
## REPEAT_MULT of it, at most once per REPEAT_COOLDOWN.

const Rewards = preload("res://features/animals/rewards.gd")

const SAVE_KEY := "wildlife"

## id -> [name, discover range (m), one-line field note]
const SPECIES := {
	"bald_eagle": ["Bald eagle", 80.0, "Soars on thermals over the Umpqua. Match its circles to ride its wing."],
	"osprey": ["Osprey", 80.0, "Hovers over the river, then dives feet-first for fish. Be close when it hits the water."],
	"salmon": ["Salmon", 35.0, "Leaps at the river riffles in season. Fly low past a leaping fish - carefully."],
	"roosevelt_elk": ["Roosevelt elk", 60.0, "Herds graze meadow edges by the firs. Approach slowly; hover 10-25 m away for a photo."],
	"black_tailed_deer": ["Black-tailed deer", 30.0, "Columbian black-tails browse the oak savanna. Wary - creep in slowly."],
	"wild_turkey": ["Wild turkey", 35.0, "Strutting flocks in the oaks. Buzz them and some will flutter-fly. Gobble."],
	"black_bear": ["Black bear", 40.0, "Forages along the forest edge. If it stands up and huffs, back off."],
	"brush_rabbit": ["Brush rabbit", 15.0, "Grazes in the open; hops off if you come in fast."],
	"blackbird": ["Blackbird flock", 40.0, "Fly gently alongside a flock and it follows your lead."],
	"barn_cat": ["Barn cat", 20.0, "Stalks low drones. Watch for the wiggle before the pounce."],
	"mallard": ["Mallard family", 25.0, "A mother duck who keeps losing her ducklings."],
	"cattle": ["Hereford cattle", 40.0, "Unimpressed by drones. Do not hover right behind one."],
}

## Manager kind -> species id
const KIND_SPECIES := {
	"eagle": "bald_eagle", "osprey": "osprey", "salmon": "salmon", "elk": "roosevelt_elk",
	"deer": "black_tailed_deer", "turkey": "wild_turkey", "bear": "black_bear",
	"rabbit": "brush_rabbit", "flock": "blackbird", "cat": "barn_cat", "ducks": "mallard",
	"roofcat": "barn_cat", "cow": "cattle",
}

## id -> [title, species id]
const INTERACTIONS := {
	"eagle_wing": ["Rode a bald eagle's wing", "bald_eagle"],
	"osprey_wing": ["Rode an osprey's wing", "osprey"],
	"osprey_catch": ["Watched an osprey catch a fish", "osprey"],
	"salmon_run": ["Flew the salmon run", "salmon"],
	"elk_photo": ["Photographed the elk herd", "roosevelt_elk"],
	"elk_bugle": ["Heard a bull elk bugle up close", "roosevelt_elk"],
	"turkey_flight": ["Flushed the turkeys into the air", "wild_turkey"],
	"bear_respect": ["Gave a black bear its space", "black_bear"],
	"flock_lead": ["Led a flock of blackbirds", "blackbird"],
	"duck_family": ["Reunited a duck family", "mallard"],
}

## Hidden one-offs: not listed anywhere until found. id -> journal line.
const SECRETS := {
	"turkey_friend": "Adopted by a turkey hen",
	"bear_fishing": "Watched a black bear catch a salmon",
	"roof_cat": "Slow-blinked at by a cat on a roof",
	"white_stag": "Met the white stag",
	"duchess_lick": "Licked by Duchess the heifer",
}

## Umpqua runs by month (real calendar): [name, leap intensity 0..1].
const RUNS := {
	1: ["Winter steelhead", 0.6], 2: ["Winter steelhead", 0.7], 3: ["Winter steelhead", 0.6],
	4: ["Spring chinook", 0.4], 5: ["Spring chinook", 0.7], 6: ["Spring chinook", 0.8],
	7: ["Summer steelhead", 0.6], 8: ["Summer steelhead", 0.5], 9: ["Fall chinook", 0.9],
	10: ["Fall chinook", 1.0], 11: ["Coho", 1.0], 12: ["Coho", 0.8],
}

var manager = null
var last := ""                  # last discovery / interaction text
var _cooldown := {}             # interaction id -> seconds left before it pays again
var _save_t := -1.0
var _session_species := {}      # works without a drone inventory (tests)
var _session_done := {}


func _init(m) -> void:
	manager = m


static func run_info() -> Array:
	var month := int(Time.get_date_dict_from_system().get("month", 10))
	return RUNS.get(month, ["Fall chinook", 0.8])


## Elk rut (bugling season) is September-October.
static func in_rut() -> bool:
	var month := int(Time.get_date_dict_from_system().get("month", 10))
	return month == 9 or month == 10


func _record() -> Dictionary:
	var d = manager.drone if manager else null
	if d != null and is_instance_valid(d):
		var inv = d.get("inventory")
		if inv is Dictionary:
			if not (inv.get(SAVE_KEY) is Dictionary):
				inv[SAVE_KEY] = {}
			var r: Dictionary = inv[SAVE_KEY]
			if not (r.get("species") is Dictionary):
				r["species"] = {}
			if not (r.get("done") is Dictionary):
				r["done"] = {}
			return r
	return {"species": _session_species, "done": _session_done}


func found(id: String) -> bool:
	return _record()["species"].has(id)


func count(interaction: String) -> int:
	return int(_record()["done"].get(interaction, 0))


func tick(delta: float) -> void:
	for k in _cooldown.keys():
		_cooldown[k] -= delta
		if _cooldown[k] <= 0.0:
			_cooldown.erase(k)
	if _save_t > 0.0:
		_save_t -= delta
		if _save_t <= 0.0:
			_save_t = -1.0
			var d = manager.drone if manager else null
			if d != null and is_instance_valid(d) and d.has_method("save_game") and d.get("inventory") is Dictionary:
				d.save_game()


## First sighting: field-guide banner plus a small bonus. Returns true if new.
func discover(id: String) -> bool:
	if not SPECIES.has(id) or found(id):
		return false
	var r := _record()
	r["species"][id] = int(Time.get_unix_time_from_system())
	var name := species_name(id)
	var n: int = r["species"].size()
	var sub := "Field guide %d/%d" % [n, SPECIES.size()]
	if Rewards.NEW_SPECIES_CRYSTALS > 0:
		manager.pay(Rewards.NEW_SPECIES_CRYSTALS, 0.0)
		sub += "  +%d crystals" % Rewards.NEW_SPECIES_CRYSTALS
	manager.banner("New species: " + name, sub)
	last = "Spotted: " + name
	_save_t = 2.0
	return true


## An interaction finished. Pays per rewards.gd and returns the crystals paid
## (0 if on cooldown or unpaid). `text` is the toast; banner = big message.
func complete(id: String, text: String, as_banner := false) -> int:
	var r := _record()
	var prev := int(r["done"].get(id, 0))
	r["done"][id] = prev + 1
	var sp: String = INTERACTIONS.get(id, ["", ""])[1]
	if sp != "":
		discover(sp)
	last = INTERACTIONS.get(id, [SECRETS.get(id, text)])[0]
	_save_t = 2.0
	var row: Array = Rewards.TABLE.get(id, [0, 0.0])
	var crystals := int(row[0])
	var power := float(row[1])
	var paid := 0
	if _cooldown.has(id):
		crystals = 0
		power = 0.0
	elif prev > 0:
		crystals = maxi(int(round(crystals * Rewards.REPEAT_MULT)), 1 if crystals > 0 else 0)
		power *= Rewards.REPEAT_MULT
	if crystals > 0 or power > 0.0:
		_cooldown[id] = Rewards.REPEAT_COOLDOWN
		manager.pay(crystals, power)
		paid = crystals
	var tail := ""
	if crystals > 0:
		tail = "+%d crystals" % crystals
	if power > 0.0:
		tail += ("  " if tail != "" else "") + "+%d power" % int(power)
	if as_banner:
		manager.banner(text, tail)
	else:
		manager.toast(text + ("  (" + tail + ")" if tail != "" else ""))
	return paid


## Bookkeeping only (the older interactions pay on their own).
func note(id: String) -> void:
	var r := _record()
	r["done"][id] = int(r["done"].get(id, 0)) + 1
	var sp: String = INTERACTIONS.get(id, ["", ""])[1]
	if sp != "":
		discover(sp)
	last = INTERACTIONS.get(id, [id])[0]
	_save_t = 2.0


func species_name(id: String) -> String:
	if id == "salmon":
		return run_info()[0] + " salmon" if not "steelhead" in str(run_info()[0]) else run_info()[0]
	return SPECIES.get(id, [id])[0]


func status_lists() -> Dictionary:
	var r := _record()
	var sp := []
	for id in SPECIES:
		sp.append({"id": id, "name": species_name(id), "found": r["species"].has(id), "note": SPECIES[id][2]})
	var it := []
	var done_n := 0
	for id in INTERACTIONS:
		var c := int(r["done"].get(id, 0))
		if c > 0:
			done_n += 1
		var row: Array = Rewards.TABLE.get(id, [0, 0.0])
		it.append({"id": id, "title": INTERACTIONS[id][0], "species": INTERACTIONS[id][1], "count": c,
			"crystals": int(row[0])})
	return {"species_found": r["species"].size(), "species_total": SPECIES.size(),
		"interactions_done": done_n, "interactions_total": INTERACTIONS.size(),
		"species": sp, "interactions": it}


## BBCode page for a journal.
func journal_bbcode() -> String:
	var s := status_lists()
	var out := "[b]Field guide[/b]  %d/%d species, %d/%d interactions\n" % [s.species_found, s.species_total,
		s.interactions_done, s.interactions_total]
	out += "[i]%s run on the Umpqua[/i]\n\n" % run_info()[0]
	for e in s.species:
		if e.found:
			out += "[color=#9fe870]%s[/color] - %s\n" % [e.name, e.note]
		else:
			out += "[color=#888888]??? (not yet seen)[/color]\n"
	out += "\n"
	for e in s.interactions:
		out += ("[color=#ffd24d]x%d[/color] " % e.count if e.count > 0 else "[color=#888888]-[/color] ") + e.title + "\n"
	var r := _record()
	for id in SECRETS:
		if int(r["done"].get(id, 0)) > 0:
			out += "[color=#c9a0ff]*[/color] " + SECRETS[id] + "\n"
	return out
