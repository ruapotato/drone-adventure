extends SceneTree
## Collects every spoken line in the game into tools/voice/lines.json, and
## writes features/voice/voice_index.gd (the small lookup table voice.gd needs).
##
##   ./godot.linuxbsd.editor.x86_64 --headless -s tools/voice/export_lines.gd
##
## lines.json: [{"id", "speaker", "text", "how", "src", "tier", "radio"}]
##   id       first 12 hex of md5("<speaker>|<text>") - features/voice/voice_lines.gd
##   how      the mood, inferred from the punctuation ("excited", "curious", ...)
##   tier     1 story and side stories, 2 everything else, 3 variants of a line
##            (the pilot's titles, job progress counts)
## Run it again after editing any dialogue: unchanged lines keep their ids,
## so tools/voice/generate.py only voices the new ones.

const VL = preload("res://features/voice/voice_lines.gd")
const QuestData = preload("res://features/quests/quest_data.gd")
const StoryData = preload("res://features/story/story_data.gd")
const CandyData = preload("res://features/candy_city/candy_data.gd")
const HiveLayout = preload("res://features/hive/hive_layout.gd")
const CourseData = preload("res://features/missions/course_data.gd")

const OUT := "res://tools/voice/lines.json"
const INDEX := "res://features/voice/voice_index.gd"
## Candy racers share ids with the valley folk ("gus"), so they get a prefix.
const RIVAL := "rival_"

var lines := []
var seen := {}
var names := {}          # display name -> speaker
var loose := {}          # text -> speaker, for lines found by their text alone
var titles := []
var radio_ids := {}      # lines said as a HUD message that belong on the radio


func _init() -> void:
	_names()
	_quests()
	_story()
	_candy()
	_hive()
	_missions()
	_wanted()
	_training()
	_bosses()
	_finds()
	_write()
	quit()


# --- Collecting -----------------------------------------------------------------

func add(speaker: String, raw: String, src: String, tier := 1) -> void:
	raw = str(raw)
	var radio = raw.strip_edges().begins_with("(radio)")
	var base = VL.clean(raw)
	var variants = [[base.replace("{title}", "pilot"), tier]]
	if "{title}" in base:
		for t in titles:
			variants.append([base.replace("{title}", t), 3])
	if "{subject}" in base:
		variants.clear()
		for s in QuestData.DAILY_SUBJECTS:
			variants.append([base.replace("{subject}", str(s[0])), tier])
	speaker = VL.canon(speaker)
	for v in variants:
		var text: String = v[0]
		if text.strip_edges() == "":
			continue
		var id = VL.line_id(speaker, text)
		if seen.has(id):
			continue
		seen[id] = true
		lines.append({"id": id, "speaker": speaker, "text": text, "how": mood(text),
			"src": src, "tier": int(v[1]), "radio": radio})


func add_loose(speaker: String, text: String, src: String, tier := 2) -> void:
	add(speaker, text, src, tier)
	loose[VL.clean(text)] = VL.canon(speaker)


## Every [speaker, text] pair anywhere inside a data structure.
func walk(v, src: String, tier := 1) -> void:
	if v is Array:
		if v.size() == 2 and v[0] is String and v[1] is String and (v[0] == "" or names.values().has(VL.canon(v[0]))):
			add(v[0], v[1], src, tier)
			return
		for e in v:
			walk(e, src, tier)
	elif v is Dictionary:
		for k in v:
			walk(v[k], src, tier)


static func mood(text: String) -> String:
	var caps = 0
	for w in text.split(" ", false):
		var letters = ""
		for ch in w:
			if (ch >= "A" and ch <= "Z") or (ch >= "a" and ch <= "z"):
				letters += ch
		if letters.length() >= 3 and letters == letters.to_upper():
			caps += 1
	var end = text.strip_edges().right(1)
	if text.length() > 12 and text == text.to_lower():
		return "small"           # written all in lower case: said small (Gumbert, beaten)
	if text.begins_with("..."):
		return "stunned"
	if caps >= 2 or text.count("!") >= 3:
		return "shouting"
	if text.count("!") >= 2 or (caps >= 1 and end == "!"):
		return "excited"
	if end == "!":
		return "cheerful"
	if end == "?" and text.count("?") >= 2:
		return "wondering"
	if end == "?":
		return "curious"
	if "..." in text:
		return "wondering"
	return ""


func _names() -> void:
	names["Narrator"] = VL.NARRATOR
	names["Coach"] = VL.COACH
	names["Dispatch"] = "dispatch"
	for id in QuestData.CHARACTERS:
		names[QuestData.CHARACTERS[id].name] = id
	for id in QuestData.VOICES:
		names[QuestData.VOICES[id]] = id
	for id in StoryData.CAST:
		names[StoryData.CAST[id]] = id
	names[StoryData.ZEEP.name] = "zeep"
	for n in VL.SHORT_NAMES:
		names[n] = VL.SHORT_NAMES[n]
	for n in VL.BIT_PARTS:
		names[n] = VL.BIT_PARTS[n]
	for f in CandyData.FOLK:
		names[f.name] = f.id
	for r in CandyData.RIVALS:
		names[r.name] = RIVAL + r.id
	for id in HiveLayout.CAPTIVES:
		if HiveLayout.CAPTIVES[id].kind == "person":
			names[HiveLayout.CAPTIVES[id].name] = VL.canon(id)
	for g in CourseData.GIVERS:
		names[g[0]] = VL.GIVER_SPEAKER[g[1]]
	for c in QuestData.CHAINS:
		var t = str(c.get("reward", {}).get("title", ""))
		if t != "" and not (t in titles):
			titles.append(t)


func _quests() -> void:
	for c in QuestData.CHAINS:
		walk(c, "quests/" + str(c.id))
		for st in c.steps:
			if st.type == "deliver" and st.get("from") is Dictionary and st.from.has("npc"):
				add(str(st.from.npc), QuestData.CLAW_PICKUP_LINE if st.get("claw", false) else QuestData.PICKUP_LINE, "quests/pickup", 2)
	walk(QuestData.BEATS, "quests/beats")
	for id in QuestData.IDLE:
		for l in QuestData.IDLE[id]:
			add(id, l, "quests/idle")


func _story() -> void:
	for st in StoryData.STEPS:
		walk(st.get("beat", []), "story/" + str(st.id))
	for b in StoryData.SIDE_BEATS:
		walk(b.lines, "story/" + str(b.id))
	walk(StoryData.CATCHUP, "story/catchup")
	walk(StoryData.ENDING, "story/ending")
	for p in StoryData.POST:
		walk(p.lines, "story/post_" + str(p.id))
	for id in StoryData.POST_IDLE:
		for l in StoryData.POST_IDLE[id]:
			add(id, l, "story/post_idle")
	for id in StoryData.RETURNEES:
		for l in StoryData.RETURNEES[id].lines:
			add(id, l, "story/returnees")


func _candy() -> void:
	var giver := {}
	for f in CandyData.FOLK:
		for l in f.lines:
			add(f.id, l, "candy/folk", 2)
		if f.job != "":
			giver[f.job] = f.id
	for id in CandyData.JOBS:
		var jd: Dictionary = CandyData.JOBS[id]
		var who: String = giver.get(id, "blip")
		add(who, jd.ask, "candy/job_" + id, 2)
		add(who, jd.done % int(jd.pay), "candy/job_" + id, 2)
		add(who, jd.after, "candy/job_" + id, 2)
		for w in jd.get("wrong", []):
			add(who, w, "candy/job_" + id, 2)
		var qs: Array = jd.get("questions", [])
		for i in qs.size():
			add(who, "Question %d. %s" % [i + 1, qs[i][0]], "candy/job_" + id, 2)
		# What they say when you ask again mid-job (candy_folk.gd _busy_text).
		match id:
			"survey":
				for n in jd.targets.size():
					add(who, jd.busy % [n, jd.targets.size()], "candy/busy", 3)
			"census":
				for n in jd.probes.size():
					add(who, jd.busy % [n, jd.probes.size()], "candy/busy", 3)
			"smash":
				for n in int(jd.count):
					add(who, jd.busy % [n, int(jd.count)], "candy/busy", 3)
			"samples":
				var k = jd.samples.size()
				for mask in (1 << k) - 1:
					var got = 0
					var nxt = ""
					for i in k:
						if mask & (1 << i):
							got += 1
						elif nxt == "":
							nxt = jd.samples[i][0]
					add(who, jd.busy % [got, k, nxt], "candy/busy", 3)
			_:
				add(who, jd.busy, "candy/busy", 2)
	for r in CandyData.RIVALS:
		var who = RIVAL + str(r.id)
		for l in [r.hello, r.win, r.lose] + r.taunts:
			add(who, l, "candy/races", 2)
	for id in CandyData.EGGS:
		add_loose(VL.NARRATOR, CandyData.EGGS[id].text, "candy/eggs")
	add_loose(VL.NARRATOR, "It still says DO NOT PRESS. Sprinkle storm!", "candy/eggs")
	for l in CandyData.DIARY:
		add_loose("diary", l, "candy/diary")


func _hive() -> void:
	for id in HiveLayout.FINDS:
		add_loose(VL.NARRATOR, HiveLayout.FINDS[id].text, "hive/finds")
	for id in HiveLayout.CAPTIVES:
		if HiveLayout.CAPTIVES[id].kind == "person":
			add(id, VL.CAPTIVE_THANKS, "hive/captives", 2)
			add(id, VL.CAPTIVE_HELP, "hive/captives", 2)


func _missions() -> void:
	for who in VL.GIVER_FIXED:
		for l in VL.GIVER_FIXED[who]:
			add(who, l, "missions", 2)
	for d in CourseData.DROPOFFS:
		for role in ["parcel", "fragile"]:
			var who = VL.GIVER_SPEAKER[role]
			add(who, VL.giver_job(role, d[0]), "missions/jobs", 2)
			add(who, VL.giver_waiting(d[0]), "missions/jobs", 3)
	for c in CourseData.COURSES:
		add("ray", VL.giver_course(c["name"], c["blurb"]), "missions/courses", 2)


func _wanted() -> void:
	for l in VL.DISPATCH:
		add("dispatch", l, "wanted", 2)


func _training() -> void:
	for id in VL.TRAINING:
		add(VL.COACH, VL.TRAINING[id], "training/lessons", 2)
	for l in VL.TRAINING_EXTRA:
		add_loose(VL.COACH, l, "training/messages", 3 if l.begins_with("Welcome back") else 2)
	# The fixed messages: every _toast("...") and _advance("...") in training.gd.
	var src = FileAccess.get_file_as_string("res://features/training/training.gd")
	var re = RegEx.new()
	re.compile("_(?:toast|advance)\\(\"((?:[^\"\\\\]|\\\\.)*)\"[,)]")
	for m in re.search_all(src):
		var t = m.get_string(1)
		if t != "" and not ("%" in t):
			add_loose(VL.COACH, t, "training/messages")


# --- Bosses and finds: read out of the source ----------------------------------

## Every "..." literal in a script, unescaped.
func literals(src: String) -> Array:
	var re = RegEx.new()
	re.compile("\"((?:[^\"\\\\\\n]|\\\\.)*)\"")
	var out = []
	for m in re.search_all(src):
		out.append(unescape(m.get_string(1)))
	return out


static func unescape(t: String) -> String:
	return t.replace("\\\"", "\"").replace("\\n", "\n").replace("\\'", "'").replace("\\\\", "\\")


func files_in(dir: String, out := []) -> Array:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		files_in(dir + "/" + d, out)
	return out


## "Name: line" where Name is someone with a voice -> [speaker, what is said].
func named(text: String) -> Array:
	var i = text.find(": ")
	if i < 2 or i > 32:
		return []
	var who = text.substr(0, i)
	if not names.has(who) or "%" in text:
		return []
	var rest = text.substr(i + 2).strip_edges()
	if not (rest.right(1) in [".", "!", "?", ")", "\""]):
		return []                # a title ("Jinx: the Relay Dash"), not something said
	var line = VL.bark_text(rest)
	var letters = RegEx.new()
	letters.compile("[A-Za-z]")
	if letters.search(line) == null:
		return []                # "..."
	return [str(names[who]), line]


## features/bosses: the radio calls in code (mgr.say([["jinx", "..."]])) and
## every bark and gripe shown as a "Name: line" toast (features/ui speaks
## those through Voice.say_message).
func _bosses() -> void:
	var pair = RegEx.new()
	pair.compile("\\[\"([a-z_]+)\",\\s*\"((?:[^\"\\\\]|\\\\.)*)\"\\]")
	for path in files_in("res://features/bosses"):
		var src = FileAccess.get_file_as_string(path)
		var name = path.get_file().get_basename()
		for m in pair.search_all(src):
			if names.values().has(m.get_string(1)):
				add(m.get_string(1), unescape(m.get_string(2)), "bosses/" + name, 1)
		for t in literals(src):
			var hit = named(t)
			if hit.is_empty():
				continue
			# In a fight Jinx and Skids are on the radio; beside his parked
			# helicopter Skids is just a man complaining.
			var on_air = hit[0] == "jinx" or (hit[0] == "skids" and name != "parked")
			add(hit[0], ("(radio) " if on_air else "") + hit[1], "bosses/" + name, 2)
			if on_air:
				radio_ids[VL.line_id(hit[0], hit[1])] = true


## The one-off finds: Candy City (EGGS are in _candy), Sutherlin, the outer
## valley. Their texts reach the HUD inside a longer message ("ODDITY: name\n
## text  +30 crystals"), so they are LOOSE lines for the narrator. The Candy
## City's one-off Glonk and the short remarks its toys make are read out of
## finds_*.gd.
func _finds() -> void:
	var town = load("res://features/town/town_finds.gd")
	if town != null:
		for o in town.ONEOFFS:
			if str(o.get("text", "")) != "":
				add_loose(VL.NARRATOR, str(o.text), "town/oneoffs")
		for k in town.SETS:
			if str(town.SETS[k].get("text", "")) != "":
				add_loose(VL.NARRATOR, str(town.SETS[k].text), "town/sets")
	if ResourceLoader.exists("res://features/wilds/wilds_data.gd"):
		var wilds = load("res://features/wilds/wilds_data.gd")
		if wilds != null:
			for o in wilds.FINDS:
				if str(o.get("text", "")) != "":
					add_loose(VL.NARRATOR, str(o.text), "wilds/finds")
	var chat = RegEx.new()       # f.chat(isl, g, at, "Name", ["line", "line"], ...)
	chat.compile("\\.chat\\([^\"\\n]*\"((?:[^\"\\\\]|\\\\.)*)\",\\s*\\[((?:\\s*\"(?:[^\"\\\\]|\\\\.)*\",?)+)\\]")
	var turn = RegEx.new()       # var lines = [...] ... T.say("Name: \"%s\"" % lines[...])
	turn.compile("var lines = \\[((?:\\s*\"(?:[^\"\\\\]|\\\\.)*\",?)+)\\](?:.|\\n){0,600}?T\\.say\\(\"([^:\"]+): \\\\\"%s\\\\\"\" % lines")
	var plain = RegEx.new()      # T.say("...") / city.toast("...") with nothing formatted in
	plain.compile("(?:T\\.say|city\\.toast)\\(\"((?:[^\"\\\\]|\\\\.)*)\"\\)")
	for f in DirAccess.get_files_at("res://features/candy_city"):
		if not (f.begins_with("finds_") and f.ends_with(".gd")):
			continue
		var src = FileAccess.get_file_as_string("res://features/candy_city/" + f)
		for m in chat.search_all(src):
			var who = unescape(m.get_string(1))
			if names.has(who):
				for l in literals(m.get_string(2)):
					if l != "...":
						add(str(names[who]), l, "candy/bit_parts", 2)
		for m in turn.search_all(src):
			var who = unescape(m.get_string(2))
			if names.has(who):
				for l in literals(m.get_string(1)):
					add(str(names[who]), l, "candy/bit_parts", 2)
		for m in plain.search_all(src):
			var t = unescape(m.get_string(1))
			var hit = named(t)
			if not hit.is_empty():
				add(hit[0], hit[1], "candy/bit_parts", 2)
			elif not ("%" in t) and t.length() >= 12:
				add_loose(VL.NARRATOR, t, "candy/toys")


# --- Writing --------------------------------------------------------------------

func _write() -> void:
	var f = FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(lines, " ") + "\n")
	f.close()
	var g = "extends RefCounted\n## GENERATED by tools/voice/export_lines.gd - do not edit.\n"
	g += "## NAMES: the name shown in a \"Name: line\" message -> speaker.\n"
	g += "## LOOSE: lines found by their text alone (narrator, coach, diary) -> speaker.\n\n"
	g += "const NAMES := " + JSON.stringify(names, "\t") + "\n\n"
	g += "const LOOSE := " + JSON.stringify(loose, "\t") + "\n\n"
	g += "## Lines said as a HUD message (boss barks) that belong on the radio: line id -> true.\n"
	g += "const RADIO := " + JSON.stringify(radio_ids, "\t") + "\n"
	f = FileAccess.open(INDEX, FileAccess.WRITE)
	f.store_string(g)
	f.close()
	var per := {}
	var tiers := [0, 0, 0, 0]
	var chars := 0
	for l in lines:
		per[l.speaker] = int(per.get(l.speaker, 0)) + 1
		tiers[l.tier] += 1
		chars += l.text.length()
	var keys = per.keys()
	keys.sort_custom(func(a, b): return per[a] > per[b] if per[a] != per[b] else a < b)
	print("[voice] %d lines, %d characters  (tier 1: %d, tier 2: %d, tier 3: %d)" % [lines.size(), chars, tiers[1], tiers[2], tiers[3]])
	for k in keys:
		print("  %-14s %d" % [k, per[k]])
