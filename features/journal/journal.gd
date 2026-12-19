extends Node
## The journal's tracking: which quest the HUD headline follows.
##
## By default the headline is the main story (features/story's card, see
## features/ui/goals.gd). The pause menu's Journal page (journal_page.gd) can
## "track" a side quest instead: that quest's card then takes the headline,
## with its pointer and distance, and the main story drops to the second
## line. Activities the pilot is inside (fights, races, carries, the wanted
## chase, training) still take the card while they run, then hand it back.
## Only one quest is tracked at a time.
##
## When the tracked quest is finished (or stops being on offer) tracking goes
## back to the main story by itself, with a toast. A quest that is offered or
## moves on while it is not tracked gets ONE hint per quest: how to track it.
##
## Quests come from providers: nodes in group "journal_provider" with
##   journal_source() -> String        "quests"
##   journal_entries() -> Array        [{id, title, state, step, detail, trackable}]
##   journal_goal(id) -> Dictionary    {"state": active / available / done /
##                                      gone / elsewhere / wait, card keys...}
##   journal_title(id) -> String
##   journal_track(id)                 optional: called when it is tracked
##   journal_ready() -> bool           optional: false while still loading
## features/quests (side stories, odd jobs) is one; the Glonk research jobs
## (journal_candy.gd, a child of this node) are the other.
##
## Created by features/ui/ui.gd (ui.journal); group "journal".
## Saved in drone.inventory["journal"]:
##   tracked  "<source>:<id>", "" = the main story (old saves: "")
##   hinted   keys that already had their "how to track this" hint

const Prompts = preload("res://features/frontend/prompts.gd")
const Candy = preload("res://features/journal/journal_candy.gd")

const KEY := "journal"
const TICK := 0.25
const HINT_DELAY := 6.0     # after the change, so it does not talk over "New side story"
const HINT_TEXT := "Want arrows to %s? [pause] > Journal > Track it."
const OFFER_TEXT := "New quest: %s.  Press [track_quest] to track it, or pick it in your Journal ([pause])."
const OFFER_TIME := 15.0    # seconds [track_quest] tracks a quest just accepted

var ui = null
var _t := 0.0
var _snap = null            # key -> "state|step" for the hint, null until the first look
var _hint_key := ""
var _hint_t := 0.0
var _offer_key := ""        # a quest just accepted: [track_quest] tracks it
var _offer_t := 0.0
var stat_toasts: Array = [] # (tests) every toast this node sent


func _ready() -> void:
	add_to_group("journal")
	var c = Candy.new()
	c.name = "candy_jobs"
	add_child(c)


func _drone():
	return ui.drone if ui != null and is_instance_valid(ui.drone) else null


func ready_now() -> bool:
	var d = _drone()
	return d != null and d.get("inventory") is Dictionary and not bool(d.get("tutorial_mode"))


## The saved state (made on first use, so old saves get the defaults).
func S() -> Dictionary:
	var d = _drone()
	if d == null or not (d.get("inventory") is Dictionary):
		return {"tracked": "", "hinted": []}
	var inv: Dictionary = d.inventory
	if not (inv.get(KEY) is Dictionary):
		inv[KEY] = {}
	var s: Dictionary = inv[KEY]
	s["tracked"] = str(s.get("tracked", ""))
	if not (s.get("hinted") is Array):
		s["hinted"] = []
	return s


func _save() -> void:
	var d = _drone()
	if d != null and d.has_method("save_game"):
		d.save_game()


# --- Providers -------------------------------------------------------------------

func providers() -> Array:
	var out = []
	for n in get_tree().get_nodes_in_group("journal_provider"):
		if n.has_method("journal_source") and n.has_method("journal_entries") and n.has_method("journal_goal"):
			out.append(n)
	return out


func _provider(source: String):
	for p in providers():
		if str(p.journal_source()) == source:
			return p
	return null


static func split(key: String) -> Array:
	var i = key.find(":")
	return [key.substr(0, i), key.substr(i + 1)] if i > 0 else ["", key]


## Every quest row: [{key, source, id, title, state, step, detail, trackable}],
## the ones under way first, side stories before research jobs.
func entries() -> Array:
	var all = _entries_raw()
	var out = []
	for want in ["active", "available"]:
		for src_first in [true, false]:
			for e in all:
				if str(e.get("state", "")) == want and (e.source == "quests") == src_first:
					out.append(e)
	for e in all:
		if not (e in out):
			out.append(e)
	return out


func _entries_raw() -> Array:
	var out = []
	for p in providers():
		var src = str(p.journal_source())
		for e in p.journal_entries():
			if e is Dictionary:
				var r = e.duplicate()
				r["source"] = src
				r["key"] = src + ":" + str(e.get("id", ""))
				out.append(r)
	return out


func tracked() -> String:
	return str(S().tracked) if ready_now() else ""


func title_of(key: String) -> String:
	var k = split(key)
	var p = _provider(k[0])
	if p != null and p.has_method("journal_title"):
		var t = str(p.journal_title(k[1]))
		if t != "":
			return t
	return k[1].capitalize()


func goal_of(key: String) -> Dictionary:
	var k = split(key)
	var p = _provider(k[0])
	if p == null:
		return {"state": "wait"}
	var g = p.journal_goal(k[1])
	return g if g is Dictionary else {"state": "gone"}


# --- Track / untrack ------------------------------------------------------------------

## Make `key` ("<source>:<id>") the HUD headline. "" = the main story.
func track(key: String) -> void:
	if not ready_now():
		return
	if key == "":
		untrack()
		return
	var k = split(key)
	var p = _provider(k[0])
	if p == null:
		return
	S().tracked = key
	if key == _hint_key:
		_hint_key = ""
	if not (key in S().hinted):
		S().hinted.append(key)   # found the journal by itself: no hint needed
	if p.has_method("journal_track"):
		p.journal_track(k[1])
	_save()
	print("[journal] tracking ", key)


func untrack() -> void:
	if not ready_now() or tracked() == "":
		return
	S().tracked = ""
	_save()
	print("[journal] tracking the main story")


## The current main story step's title (for "back to the main story").
func main_title() -> String:
	var s = get_tree().get_first_node_in_group("story")
	if s != null and s.has_method("current_title"):
		var t = str(s.current_title())
		if t != "":
			return t
	var camp = ui.world.get_node_or_null("campaign") if ui != null and ui.world != null else null
	if camp != null and camp.get("started") and camp.has_method("step"):
		var i = int(camp.step())
		if i >= 0 and i < camp.OBJECTIVES.size():
			return str(camp.OBJECTIVES[i].title)
	return "free flight"


func _story_chain() -> String:
	var s = get_tree().get_first_node_in_group("story")
	return str(s.current_chain()) if s != null and s.has_method("current_chain") else ""


func _toast(text: String, secs := 0.0) -> void:
	stat_toasts.append(text)
	if ui != null:
		ui.toast(Prompts.fmt(text), secs)


# --- The HUD card ---------------------------------------------------------------------

## The tracked quest's card for goals.gd, or {} (none tracked, or nothing to
## show right now). Same keys as a goal candidate, plus "replaces".
func tracked_goal() -> Dictionary:
	var key = tracked()
	if key == "":
		return {}
	var g = goal_of(key)
	if not (str(g.get("state", "")) in ["active", "available"]) or not g.has("title"):
		return {}
	return g


# --- Auto-return and hints ---------------------------------------------------------------

## [track_quest] while an offer is open: track it. An input event, not a
## per-frame poll, so a quick tap is never missed.
func _input(event: InputEvent) -> void:
	if _offer_key == "" or get_tree().paused or not event.is_action_pressed("track_quest", false):
		return
	for m in get_tree().get_nodes_in_group("modal_ui"):
		if m.get("is_open"):
			return     # a computer screen has the D-pad
	var k = _offer_key
	_offer_key = ""
	track(k)
	_toast("Tracking %s. The arrow leads there now; it goes back to the main story when it is done." % title_of(k), 4.0)

func _process(delta: float) -> void:
	if ui == null or not ready_now():
		return
	if _offer_key != "":
		_offer_t -= delta
		if _offer_t <= 0.0 or _offer_key == tracked():
			_offer_key = ""
	_t -= delta
	if _t > 0.0:
		return
	_t = TICK
	_check_tracked()
	_check_hints(TICK)


func _check_tracked() -> void:
	var key = tracked()
	if key == "":
		return
	var g = goal_of(key)
	var state = str(g.get("state", ""))
	match state:
		"done":
			S().tracked = ""
			_save()
			_toast("Side quest done. Back to the main story: %s." % main_title(), 5.0)
			print("[journal] tracked quest done: ", key)
		"gone":
			S().tracked = ""
			_save()
			_toast("%s is no longer on offer. Back to the main story: %s." % [title_of(key), main_title()], 5.0)
			print("[journal] tracked quest gone: ", key)
		"elsewhere":
			# The pilot picked up another story by talking to someone (or
			# stopped tracking with [K]): the arrows follow what they chose.
			var now = str(g.get("now", ""))
			if now != "":
				var nk = split(key)[0] + ":" + now
				S().tracked = nk
				var p = _provider(split(key)[0])
				if p != null and p.has_method("journal_track"):
					p.journal_track(now)
				_save()
				_toast("Now tracking: %s." % title_of(nk), 3.0)
			else:
				S().tracked = ""
				_save()
				_toast("Back to the main story: %s." % main_title(), 3.5)


## One hint per quest, the first time it is offered or moves on while it is
## not the tracked one. The first look after loading only takes a snapshot.
func _check_hints(dt: float) -> void:
	for p in providers():
		if p.has_method("journal_ready") and not p.journal_ready():
			return   # still loading: its stories would all look "just offered"
	var touring = ui.get("tour_active") == true or (ui.goals != null and ui.goals.training() != null)
	var now = {}
	var chain = _story_chain()
	for e in entries():
		now[e.key] = "%s|%s" % [str(e.get("state", "")), str(e.get("step", ""))]
		if _snap == null or touring or not e.get("trackable", true):
			continue
		if _snap.get(e.key, "") == now[e.key] or e.key == tracked() or e.key in S().hinted:
			continue
		if e.source == "quests" and str(e.id) == chain:
			continue   # the main story is about this one: it has the arrows already
		if str(e.get("state", "")) == "active" and not _snap.get(e.key, "").begins_with("active"):
			# Just accepted (talked to the giver): offer the one-button track.
			_offer_key = e.key
			_offer_t = OFFER_TIME
			_hint_key = ""
			S().hinted.append(e.key)
			_save()
			_toast(OFFER_TEXT % title_of(e.key), 7.0)
			print("[journal] offered: ", e.key)
			continue
		if _hint_key == "":
			_hint_key = e.key
			_hint_t = HINT_DELAY
	_snap = now
	if _hint_key == "":
		return
	_hint_t -= dt
	if _hint_t > 0.0:
		return
	var key = _hint_key
	_hint_key = ""
	if key == tracked() or key in S().hinted or not now.has(key):
		return
	S().hinted.append(key)
	_save()
	_toast(HINT_TEXT % title_of(key), 6.0)
	print("[journal] hint shown: ", key)
