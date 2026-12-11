extends RefCounted
## Save slots: reading summaries, creating, renaming and deleting saves, and
## crash-safe writes.
##
## The save files themselves are unchanged: user://savegame_N.json, one line
## of JSON (drone.inventory), written by drone.save_game(). Things the save
## format has no room for (play time, last played) live beside them in
## user://save_meta.cfg, keyed by slot.
##
## write_json_atomic() writes "<path>.tmp", flushes and closes it, keeps the
## previous good file as "<path>.bak", then renames the temp file over the
## real one. A crash mid-write leaves either the old file or the .bak; read()
## falls back to the .bak if the main file is missing or unparsable.

const SLOT_COUNT := 5
const META_PATH := "user://save_meta.cfg"
## Slot numbers shown on the title screen (tests point this at throwaway slots).
static var slots: Array = range(1, SLOT_COUNT + 1)

static var _meta: ConfigFile = null


static func path(slot: int) -> String:
	return "user://savegame_" + str(slot) + ".json"


static func exists(slot: int) -> bool:
	return FileAccess.file_exists(path(slot)) or FileAccess.file_exists(path(slot) + ".bak")


## Parsed save (Dictionary) or null.
static func read(slot: int):
	var data = _read_json(path(slot))
	if data == null:
		data = _read_json(path(slot) + ".bak")
	return data


static func _read_json(p: String):
	if not FileAccess.file_exists(p):
		return null
	var f = FileAccess.open(p, FileAccess.READ)
	if f == null:
		return null
	var text = f.get_line()
	f.close()
	var json = JSON.new()
	if json.parse(text) != OK:
		return null
	var d = json.get_data()
	return d if d is Dictionary else null


## Crash-safe write of one line of JSON (the drone.save_game() format).
static func write_json_atomic(p: String, data: Dictionary) -> bool:
	var tmp = p + ".tmp"
	var f = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("save: can't write %s (%s)" % [tmp, error_string(FileAccess.get_open_error())])
		return false
	f.store_line(JSON.stringify(data))
	f.flush()
	var ok = f.get_error() == OK
	f.close()
	if not ok:
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(p):
		var bak = p + ".bak"
		if _read_json(p) == null and _read_json(bak) != null:
			DirAccess.remove_absolute(p)   # the main file is corrupt: keep the good .bak
		else:
			if FileAccess.file_exists(bak):
				DirAccess.remove_absolute(bak)
			DirAccess.rename_absolute(p, bak)
	var err = DirAccess.rename_absolute(tmp, p)
	if err != OK:
		push_warning("save: rename failed for %s (%s)" % [p, error_string(err)])
		return false
	return true


## Safe replacement for drone.save_game(): same file, same contents, atomic.
## Returns false if there is nothing to save (tutorial, no save file).
static func save_drone(drone) -> bool:
	if drone == null or not is_instance_valid(drone):
		return false
	var file = drone.get("save_file")
	var inv = drone.get("inventory")
	if not (file is String) or file == "" or not (inv is Dictionary):
		return false
	var ok = write_json_atomic(file, inv)
	if ok:
		var slot = slot_from_path(file)
		if slot >= 0:
			touch(slot)
	return ok


static func slot_from_path(p: String) -> int:
	var name = p.get_file().get_basename() # savegame_N
	if not name.begins_with("savegame_"):
		return -1
	var n = name.trim_prefix("savegame_")
	return int(n) if n.is_valid_int() else -1


## A fresh save, as the old startup screen made it, plus pending training.
static func create(slot: int, player_name: String) -> bool:
	if player_name.strip_edges() == "":
		player_name = "Tiny Drone"
	# "training": features/training starts its welcome dialog on a new save.
	var ok = write_json_atomic(path(slot), {"crystals": 0, "name": player_name.strip_edges(),
		"training": {"state": "pending", "step": 0}, "save_version": 2})   # drone.gd SAVE_VERSION
	if _m().has_section(_sec(slot)):
		_m().erase_section(_sec(slot))
	touch(slot)
	return ok


static func rename(slot: int, player_name: String) -> bool:
	var d = read(slot)
	if d == null:
		return false
	d["name"] = player_name.strip_edges() if player_name.strip_edges() != "" else "Tiny Drone"
	return write_json_atomic(path(slot), d)


static func delete(slot: int) -> void:
	for suffix in ["", ".bak", ".tmp", ".ghosts", ".ghosts.tmp"]:   # .ghosts: features/replay/ghosts.gd
		if FileAccess.file_exists(path(slot) + suffix):
			DirAccess.remove_absolute(path(slot) + suffix)
	if _m().has_section(_sec(slot)):
		_m().erase_section(_sec(slot))
		_m().save(META_PATH)


# --- Metadata: play time, last played -----------------------------------------

static func _sec(slot: int) -> String:
	return "slot_" + str(slot)


static func _m() -> ConfigFile:
	if _meta == null:
		_meta = ConfigFile.new()
		_meta.load(META_PATH)
	return _meta


static func touch(slot: int) -> void:
	_m().set_value(_sec(slot), "last_played", int(Time.get_unix_time_from_system()))
	_m().save(META_PATH)


static func add_play_time(slot: int, seconds: float) -> void:
	var t = float(_m().get_value(_sec(slot), "play_time", 0.0)) + seconds
	# (Not rounded: rounding to 0.1 s every frame threw away any frame shorter
	# than 0.05 s, which is all of them, and the clock barely moved.)
	_m().set_value(_sec(slot), "play_time", t)


static func flush_meta() -> void:
	if _meta != null:
		_meta.save(META_PATH)


static func play_time(slot: int) -> float:
	return float(_m().get_value(_sec(slot), "play_time", 0.0))


static func last_played(slot: int) -> int:
	var t = int(_m().get_value(_sec(slot), "last_played", 0))
	if t == 0 and FileAccess.file_exists(path(slot)):
		t = FileAccess.get_modified_time(path(slot))
	return t


## The most recently played slot among `slots`, or -1.
static func latest_slot() -> int:
	var best = -1
	var best_t = -1
	for s in slots:
		if exists(s):
			var t = last_played(s)
			if t > best_t:
				best_t = t
				best = s
	return best


static func first_empty_slot() -> int:
	for s in slots:
		if not exists(s):
			return s
	return -1


# --- Summaries ---------------------------------------------------------------

static var _objectives = null


static func _objective_titles() -> Array:
	if _objectives == null:
		_objectives = []
		var scr = load("res://features/campaign/campaign.gd")
		if scr:
			var c = scr.get_script_constant_map()
			if c.has("OBJECTIVES"):
				for o in c["OBJECTIVES"]:
					_objectives.append(str(o.get("title", "")))
	return _objectives


## {slot, exists, name, crystals, step, step_total, step_title, landmarks,
##  play_time, last_played, corrupt}
static func summary(slot: int) -> Dictionary:
	var s = {"slot": slot, "exists": exists(slot)}
	if not s.exists:
		return s
	var d = read(slot)
	if d == null:
		s["corrupt"] = true
		s["name"] = "Unreadable save"
		return s
	s["name"] = str(d.get("name", "Tiny Drone"))
	s["crystals"] = int(float(d.get("crystals", 0)))
	var step = int(float(d.get("campaign_step", 0)))
	var titles = _objective_titles()
	s["step"] = step
	s["step_total"] = titles.size()
	if d.get("campaign_boss_defeated", false) or (titles.size() > 0 and step >= titles.size()):
		s["step_title"] = "Campaign complete"
	elif step < titles.size():
		s["step_title"] = titles[step]
	else:
		s["step_title"] = ""
	var disc = d.get("discovered", [])
	s["landmarks"] = disc.size() if disc is Array else 0
	var relays = d.get("relays_restored", [])
	s["relays"] = relays.size() if relays is Array else 0
	s["play_time"] = play_time(slot)
	s["last_played"] = last_played(slot)
	return s


static func fmt_play_time(sec: float) -> String:
	var m = int(sec / 60.0)
	if m < 1:
		return "< 1 min" if sec > 0 else "—"
	if m < 60:
		return "%d min" % m
	return "%d h %02d min" % [m / 60, m % 60]


static func fmt_date(unix: int) -> String:
	if unix <= 0:
		return "—"
	var now = int(Time.get_unix_time_from_system())
	var tz = Time.get_time_zone_from_system()
	var bias = int(tz.get("bias", 0)) * 60
	var local = Time.get_datetime_dict_from_unix_time(unix + bias)
	var today = Time.get_datetime_dict_from_unix_time(now + bias)
	var hm = "%d:%02d" % [local.hour, local.minute]
	var days = (now + bias) / 86400 - (unix + bias) / 86400
	if days == 0:
		return "Today " + hm
	if days == 1:
		return "Yesterday " + hm
	const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var s = "%s %d" % [MONTHS[local.month - 1], local.day]
	if local.year != today.year:
		s += ", %d" % local.year
	return s
