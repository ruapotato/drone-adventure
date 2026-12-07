extends RefCounted
## The account-wide unlocked set: user://achievements.cfg, shared by every
## save slot (and read by the title menu's Achievements page, where no save
## is loaded). [unlocked] id = unix time.

static var cfg_path := "user://achievements.cfg"   # tests point this elsewhere
static var _cfg: ConfigFile = null
static var _loaded_from := ""


static func _c() -> ConfigFile:
	if _cfg == null or _loaded_from != cfg_path:
		_cfg = ConfigFile.new()
		_loaded_from = cfg_path
		if FileAccess.file_exists(cfg_path):
			_cfg.load(cfg_path)
	return _cfg


static func reload() -> void:
	_cfg = null


static func is_unlocked(id: String) -> bool:
	return _c().has_section_key("unlocked", id)


static func unlocked_at(id: String) -> int:
	return int(_c().get_value("unlocked", id, 0))


static func count() -> int:
	return _c().get_section_keys("unlocked").size() if _c().has_section("unlocked") else 0


## Returns true if it was new.
static func add(id: String, when := 0) -> bool:
	if is_unlocked(id):
		return false
	_c().set_value("unlocked", id, when if when > 0 else int(Time.get_unix_time_from_system()))
	_c().save(cfg_path)
	return true
