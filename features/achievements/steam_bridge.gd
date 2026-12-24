extends Node
## Optional Steam layer for the achievements (GodotSteam GDExtension).
##
## There is NO hard dependency: the word "Steam" never appears as an
## identifier here. If the engine has a "Steam" singleton at runtime
## (Engine.has_singleton) it is used through call(); otherwise every
## function is a no-op and nothing is printed. See docs/STEAM_ACHIEVEMENTS.md.
##
## With Steam:
##   - init (steamInitEx / steamInit, whichever the installed GodotSteam has),
##     callbacks pumped from _process;
##   - reconcile once the user's stats are in: anything Steam has that the
##     local set lacks is unlocked locally (quietly), anything local that
##     Steam lacks is pushed (setAchievement), stats are raised with
##     setStatInt, then storeStats();
##   - on_unlock(id): setAchievement + storeStats (debounced 0.5 s);
##   - on_stat(name, value): setStatInt for the STATS marked "steam",
##     stored every STAT_FLUSH seconds and when the node leaves the tree.
## Steam stats are per account and the game's are per save, so a stat is only
## ever raised on Steam, never lowered.
##
## Tests hand setup() a fake object with the same method names.

const Data = preload("res://features/achievements/achievements_data.gd")
const Invites = preload("res://features/dogfight/netplay/invites.gd")
const STAT_FLUSH := 20.0

var manager: Node = null
var steam: Object = null
var online := false            # initialised and logged in
var reconciled := false
var stat_calls := 0           # counters for tests / the debug print
var ach_calls := 0
var store_calls := 0

var _steam_stats := {}        # name -> last value known to be on Steam
var _dirty := {}              # name -> value waiting for setStatInt
var _store_t := -1.0
var _flush_t := STAT_FLUSH
var _reconcile_t := -1.0


static func find_steam() -> Object:
	if Engine.has_singleton("Steam"):
		return Engine.get_singleton("Steam")
	return null


func active() -> bool:
	return steam != null and online


func setup(mgr: Node, fake: Object = null) -> void:
	manager = mgr
	steam = fake if fake != null else find_steam()
	if steam == null:
		set_process(false)
		return
	online = _init_steam()
	if not online:
		set_process(false)
		return
	set_process(true)
	if steam.has_signal("current_stats_received"):
		# GodotSteam before SDK 1.61: stats arrive by callback.
		steam.connect("current_stats_received", _on_stats_received)
		if steam.has_method("requestCurrentStats"):
			steam.call("requestCurrentStats")
		_reconcile_t = 5.0      # ...and if the callback never comes, try anyway
	else:
		_reconcile_t = 0.5      # newer: stats are online right after init


## steamInitEx() returns {"status": 0 = OK, "verbal"}; the old steamInit()
## {"status": 1 = OK}; some builds return a plain bool.
func _init_steam() -> bool:
	if steam == find_steam():
		return Invites.start_steam()     # (once for the whole run, at startup)
	if steam.has_method("isSteamRunning") and not steam.call("isSteamRunning"):
		return false
	var ok = true
	if steam.has_method("steamInitEx"):
		var r = steam.call("steamInitEx")
		ok = (r is Dictionary and int(r.get("status", 1)) == 0) or (r is bool and r)
		if not ok:
			print("[steam] init failed: ", r)
	elif steam.has_method("steamInit"):
		var r = steam.call("steamInit")
		ok = (r is Dictionary and int(r.get("status", 0)) == 1) or (r is bool and r)
		if not ok:
			print("[steam] init failed: ", r)
	return ok


func _on_stats_received(_game = 0, _result = 1, _user = 0) -> void:
	if not reconciled:
		reconcile()


func _process(delta: float) -> void:
	if steam == null or not online:
		return
	if steam.has_method("run_callbacks"):
		steam.call("run_callbacks")
	if _reconcile_t >= 0.0 and not reconciled:
		_reconcile_t -= delta
		if _reconcile_t < 0.0:
			reconcile()
	if _store_t >= 0.0:
		_store_t -= delta
		if _store_t < 0.0:
			_store()
	_flush_t -= delta
	if _flush_t <= 0.0:
		_flush_t = STAT_FLUSH
		flush_stats()


## Two-way sync of the unlocked set, one-way (upwards) for the stats.
func reconcile() -> void:
	if not active() or manager == null:
		return
	reconciled = true
	var push = false
	for a in Data.LIST:
		var r = steam.call("getAchievement", a.id)
		if not (r is Dictionary) or not bool(r.get("ret", false)):
			continue        # not defined in Steamworks (yet), or stats not loaded
		var on_steam = bool(r.get("achieved", false))
		var local = manager.is_unlocked(a.id)
		if on_steam and not local:
			manager.unlock_from_steam(a.id)
		elif local and not on_steam:
			steam.call("setAchievement", a.id)
			ach_calls += 1
			push = true
	for s in Data.steam_stats():
		var have = int(steam.call("getStatInt", s)) if steam.has_method("getStatInt") else 0
		_steam_stats[s] = have
		var mine = int(manager.get_stat(s))
		if mine > have:
			_dirty[s] = mine
	if not _dirty.is_empty():
		flush_stats()
	elif push:
		_store()


func on_unlock(id: String) -> void:
	if not active():
		return
	steam.call("setAchievement", id)
	ach_calls += 1
	_push_dirty()
	_store_t = 0.5


func on_stat(stat: String, value) -> void:
	if not active() or not Data.STATS.get(stat, {}).get("steam", false):
		return
	if int(value) > int(_steam_stats.get(stat, 0)):
		_dirty[stat] = int(value)


func _push_dirty() -> bool:
	if _dirty.is_empty():
		return false
	for s in _dirty:
		steam.call("setStatInt", s, int(_dirty[s]))
		_steam_stats[s] = int(_dirty[s])
		stat_calls += 1
	_dirty.clear()
	return true


func flush_stats() -> void:
	if active() and _push_dirty():
		_store()


func _store() -> void:
	_store_t = -1.0
	if active():
		steam.call("storeStats")
		store_calls += 1


func _exit_tree() -> void:
	flush_stats()
	if _store_t >= 0.0:
		_store()
