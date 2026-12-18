extends Node
## Decides what the unified HUD shows: ONE primary goal and up to two
## secondary ones. Read-only: everything comes from public fields / methods
## of the other features, or from what their HUD shims pushed into ui.gd.
##
## Priority (highest wins):
##   50 boss fight
##   40 an activity in progress (race, delivery, hoop trail run)
##   35 something the player just asked for (the coach marked a race start)
##   30 the main goal: the "getting started" tour, then the campaign chain
##   20 a nearby discovery / opportunity (landmark, building, hoop trail)
##   10 idle hints
##
## The headline is the main story's card unless a quest is tracked in the
## pause menu's journal (features/journal): then that quest's card leads and
## the main story is the second line. Either way, an activity the pilot is
## inside (tier 40 and up) takes the card while it runs.
##
## Getting started: after the campaign's "Learn to fly" step, a short tour
## points at the fun things right next to the pad (the barn, the silo, a hoop
## trail) before the campaign sends the player 270 m away to the first relay.
## Progress is saved in drone.inventory["ui_tour"] (index of the next step).

const TIER_BOSS := 50
const TIER_ACTIVITY := 40
const TIER_SUGGEST := 35
const TIER_MAIN := 30
const TIER_NEARBY := 20
const TIER_HINT := 10

const TOUR_KEY := "ui_tour"
const VISITED_KEY := "ui_visited"
const TOUR := [
	{"id": "barn", "title": "Fly into the Big Barn", "label": "Big Barn",
		"detail": "Its doors are open and crystals are hidden inside. You will want 20 of them for the relay repair.", "radius": 7.0},
	{"id": "silo", "title": "Explore the Old Silo", "label": "Old Silo",
		"detail": "Right next to the barn. Fly in and look up.", "radius": 4.5},
]
# (No hoop trail here: the trails by the pad run past the home pad's video
# range, and the first relay is not up yet. They show as nearby finds later.)
const TOUR_GIVE_UP_DIST := 450.0   # flew off on their own: skip the tour
const NEARBY_DIST := 350.0
const BUILDING_DIST := 160.0

var ui = null
var world: Node = null
var drone: Node3D = null

var primary = null
var secondary: Array = []
var _hoops_hidden := false
var _pending_banner = null   # [title, sub] shown once no activity is running


func setup(owner_ui) -> void:
	ui = owner_ui
	world = ui.world
	drone = ui.drone


func _node(n: String) -> Node:
	return world.get_node_or_null(n) if world else null


func _inv() -> Dictionary:
	return drone.inventory if drone and drone.get("inventory") is Dictionary else {}


func _dist(p) -> float:
	if p == null or drone == null:
		return INF
	return drone.global_position.distance_to(p)


func _cand(tier: int, key: String, head: String, title: String, detail := "", target = null, label := "") -> Dictionary:
	return {"tier": tier, "key": key, "head": head, "title": title, "detail": detail,
		"target": target, "label": label if label != "" else title, "progress": -1.0,
		"timer": "", "timer_sub": "", "urgent": false, "calm": false}


## Called by ui.gd a few times a second.
func update() -> void:
	if drone == null or not is_instance_valid(drone):
		return
	# Flight training (features/training) owns the card while it runs: one
	# lesson, nothing else to chase.
	var tr = training()
	if tr != null:
		_hoops_status()
		var g: Dictionary = tr.goal()
		secondary = []
		if g.is_empty():
			primary = null
			return
		primary = _cand(TIER_ACTIVITY, "training", str(g.get("head", "TRAINING")), str(g.get("title", "")),
			str(g.get("detail", "")), g.get("target"), str(g.get("label", "")))
		primary.progress = float(g.get("progress", -1.0))
		primary.timer = str(g.get("timer", ""))
		primary.timer_sub = str(g.get("timer_sub", ""))
		primary.urgent = bool(g.get("urgent", false))
		primary.calm = true
		return
	var c: Array = []
	_boss(c)
	_wanted(c)
	for src in ui.activities:
		c.append(ui.activities[src])
	var hs = _hoops_status()
	_hoops(c, hs)
	for src in ui.suggestions:
		c.append(ui.suggestions[src])
	_main(c, hs)
	_nearby(c)
	_hive(c)
	_sources(c)
	_quests(c)
	_hints(c)
	_story(c)
	_tracked(c)
	# Stable sort, highest tier first.
	for i in c.size():
		c[i]["order"] = i
	c.sort_custom(func(a, b): return a.tier > b.tier or (a.tier == b.tier and a.order < b.order))
	if not _tracked_first(c):
		_main_story_first(c)
	primary = c[0] if not c.is_empty() else null
	if _pending_banner != null and (primary == null or primary.tier < TIER_ACTIVITY):
		ui.banner(_pending_banner[0], _pending_banner[1])
		_pending_banner = null
	secondary = []
	if primary == null or primary.calm:
		return
	var seen = {primary.key: true}
	# Mid-activity: only a reminder of the main goal, nothing else to chase.
	var focus = primary.tier >= TIER_ACTIVITY
	for k in c:
		if secondary.size() >= (1 if focus else 2):
			break
		if seen.has(k.key) or k.target == null and k.tier < TIER_MAIN:
			continue
		if focus and k.tier != TIER_MAIN and not k.get("pinned", false):
			continue
		seen[k.key] = true
		secondary.append(k)


## The story's current step (a card the story marked "lock") stays the
## headline until it is done: a tracked side story, a suggested race, a
## nearby find or a hive hint can only be a second line. The one exception is
## being inside an activity (a fight, a race, a carry, the wanted chase):
## tiers from TIER_ACTIVITY up still take the card while they run.
func _main_story_first(c: Array) -> void:
	if c.is_empty() or c[0].tier >= TIER_ACTIVITY or c[0].get("lock", false):
		return
	for i in c.size():
		if c[i].get("lock", false):
			var m = c[i]
			c.remove_at(i)
			c.push_front(m)
			return


## The quest tracked in the pause menu's journal (features/journal): its
## card goes in marked "pinned", standing in for the quest's own card.
## When that is already the story's locked card (the story step is this very
## side story) it just gets the mark.
func _tracked(c: Array) -> void:
	var j = ui.get("journal")
	if j == null or not j.has_method("tracked_goal"):
		return
	var g: Dictionary = j.tracked_goal()
	if g.is_empty():
		return
	var replaces: Array = g.get("replaces", [])
	var i = c.size() - 1
	while i >= 0:
		if str(c[i].key) in replaces:
			if c[i].get("lock", false):
				c[i]["pinned"] = true
				return
			c.remove_at(i)
		i -= 1
	var in_action = bool(g.get("in_action", false))
	var cand = _cand(TIER_ACTIVITY if in_action else TIER_SUGGEST, "tracked", str(g.get("head", "TRACKED")), str(g.get("title", "")),
		str(g.get("detail", "")), g.get("target"), str(g.get("label", "")))
	cand.progress = float(g.get("progress", -1.0))
	cand.timer = str(g.get("timer", ""))
	cand.timer_sub = str(g.get("timer_sub", ""))
	cand.urgent = bool(g.get("urgent", false))
	cand["pinned"] = true
	c.append(cand)


## A tracked quest is the headline, and the main story's card the first
## second line. An activity the pilot is inside still takes the card while
## it runs; the tracked quest is then the reminder under it. False when
## nothing is tracked (the main story leads: _main_story_first).
func _tracked_first(c: Array) -> bool:
	var pi = -1
	for i in c.size():
		if c[i].get("pinned", false):
			pi = i
			break
	if pi < 0:
		return false
	var p = c[pi]
	c.remove_at(pi)
	var at = 1 if not c.is_empty() and c[0].tier >= TIER_ACTIVITY and c[0].tier > p.tier else 0
	c.insert(at, p)
	for i in range(at + 1, c.size()):
		if c[i].get("lock", false):
			var m = c[i]
			c.remove_at(i)
			c.insert(at + 1, m)
			break
	return true


## The training node (group "training") while its lessons or test are running.
func training() -> Node:
	var tr = get_tree().get_first_node_in_group("training") if is_inside_tree() else null
	if tr != null and tr.has_method("goal") and tr.has_method("is_active") and tr.is_active():
		return tr
	return null


# --- Wanted (features/wanted: node in group "wanted") ----------------------------
# A chase outranks everything but the boss fight; being an activity-tier goal
# it also puts the card in focus mode, so nearby hoop trails, landmarks and
# hints stop competing for attention until the heat is gone.

func _wanted(c: Array) -> void:
	var w = get_tree().get_first_node_in_group("wanted")
	if w == null or not w.has_method("get_status"):
		return
	var s = w.get_status()
	if not (s is Dictionary):
		return
	var stars = int(s.get("stars", 0))
	if stars <= 0:
		return
	var state = str(s.get("state", "chase"))
	var head = "WANTED  " + "★".repeat(stars)
	var title = "Lose the sheriff!"
	var detail = "Break line of sight: get under a roof, inside a barn, under the covered bridge, or low in the forest."
	if state == "searching":
		title = "They lost you - stay hidden"
		detail = "Keep out of sight until the stars stop blinking."
	elif state == "cooling":
		title = "Heat is dying down"
		detail = "Lie low a little longer."
	c.append(_cand(TIER_BOSS - 1, "wanted", head, title, detail, null, ""))


# --- Boss ----------------------------------------------------------------------

func boss_node() -> Node:
	var ufos = world.get("ufos") if world else null
	if ufos == null:
		return null
	for u in ufos.get_children():
		if "phase" in u and not u.get("dead"):
			return u
	return null


func _boss(c: Array) -> void:
	if world.get("boss_max_life") == null or world.get("boss_life") == null:
		return
	var u = boss_node()
	if u == null:
		return
	var phase = int(u.get("phase"))
	var cand = _cand(TIER_BOSS, "boss", "BOSS  ·  PHASE %d/3" % phase, "Defeat the Mothership", "", u.global_position, "Mothership")
	var target = u.global_position
	if phase == 1:
		var pods = u.get("pods")
		var n = 0
		var best = INF
		if pods is Array:
			for p in pods:
				if is_instance_valid(p):
					n += 1
					var d = _dist(p.global_position)
					if d < best:
						best = d
						target = p.global_position
		cand.detail = "Shoot the glowing pods on its rim (%d left). The hull is armour." % n
		cand.label = "Pod"
	elif u.get("core_open"):
		cand.detail = "Hatch open! Shoot the core underneath."
		cand.urgent = true
		cand.label = "Core"
	else:
		cand.detail = "Dodge until its belly hatch opens, then shoot the core."
	match str(u.get("current_attack")):
		"sweep":
			cand.timer_sub = "Red beam: climb or drop a little to let it pass"
		"tractor":
			cand.timer_sub = "Green beam: fly out sideways"
		"mines":
			cand.timer_sub = "Mines: keep moving"
	if str(u.get("state")) == "intro":
		cand.detail = "It's arriving. Get ready to dodge."
	cand.target = target
	c.append(cand)


# --- Hoops (features/hoops: node in group "hoops" with get_status()) ------------

func _hoops_node() -> Node:
	var h = get_tree().get_first_node_in_group("hoops")
	if h == null or not h.has_method("get_status"):
		return null
	return h


func _hoops_status() -> Dictionary:
	var h = _hoops_node()
	if h == null:
		return {}
	if not _hoops_hidden and "show_hud" in h:
		h.show_hud = false # we draw its panel, hint and marker
		_hoops_hidden = true
	_capture_hoop_toast(h)
	var s = h.get_status()
	return s if s is Dictionary else {}


## Stop-gap until hoop_hud.gd forwards its own toasts (see the contract in
## the report): show_hud = false hides its panel/marker but not its toast
## line, so lift any toast it shows into our queue and hide its label.
func _capture_hoop_toast(h: Node) -> void:
	var hud = h.get("hud")
	if hud == null or not is_instance_valid(hud):
		return
	var tl = hud.get("toast_label")
	if tl is Label and tl.visible and tl.text != "":
		ui.toast(tl.text, float(hud.get("toast_time")) if hud.get("toast_time") != null else 0.0)
		tl.visible = false
		if hud.get("toast_time") != null:
			hud.set("toast_time", 0.0)


func _hoops(c: Array, s: Dictionary) -> void:
	if s.is_empty():
		return
	var state = str(s.get("state", "running" if s.get("active", false) else "idle"))
	if state == "running":
		var cand = _cand(TIER_ACTIVITY, "hoops_run", "HOOP TRAIL", str(s.get("name", s.get("title", "Hoop trail"))), "", s.get("target"), "Hoop %d" % int(s.get("hoop", 0)))
		var hoops = int(s.get("hoops", 0))
		cand.detail = "Hoop %d / %d" % [int(s.get("hoop", 0)), hoops] if hoops > 0 else str(s.get("detail", ""))
		if s.has("time_left"):
			var tl = float(s.time_left)
			cand.timer = "%.1f" % tl
			cand.urgent = tl < 2.5
			cand.timer_sub = "to the next hoop"
		elif s.has("timer"):
			cand.timer = str(s.timer)
		if s.has("seconds_saved"):
			cand.detail += "    +%.1f s saved" % float(s.seconds_saved)
		c.append(cand)
		return
	var near = s.get("nearby")
	if near is Dictionary and near.get("start") is Vector3:
		var stars = int(near.get("stars", 1))
		var cand = _cand(TIER_NEARBY + 2, "hoops_near", "NEARBY", "Hoop trail: " + str(near.get("name", "")),
			"%d hoops  %s   Fly through the first hoop to start." % [int(near.get("hoops", 0)), "★".repeat(clampi(stars, 1, 5))],
			near.start, str(near.get("name", "Hoop trail")))
		if near.get("best") != null:
			cand.detail += "  Best %.1f s" % float(near.best)
		c.append(cand)


func _nearest_trail_start():
	var h = _hoops_node()
	if h == null:
		return null
	var s = _hoops_status()
	var near = s.get("nearby")
	if near is Dictionary and near.get("start") is Vector3:
		return near.start
	if not h.has_method("get_known_trails"):
		return null
	var best = null
	var best_d = INF
	for t in h.get_known_trails():
		if t is Dictionary and t.get("start") is Vector3:
			var d = _dist(t.start)
			if d < best_d:
				best_d = d
				best = t.start
	return best


func _hoops_runs_done() -> bool:
	var all = _inv().get("hoop_trails")
	if all is Dictionary:
		for k in all:
			var r = all[k]
			if r is Dictionary and (int(r.get("runs", 0)) > 0 or r.get("best") != null):
				return true
	return false


# --- Main goal: tour, then campaign ----------------------------------------------

func _campaign() -> Node:
	var camp = _node("campaign")
	if camp == null or not camp.get("started") or camp.get("disabled"):
		return null
	return camp


func campaign_step() -> int:
	var camp = _campaign()
	return int(camp.step()) if camp and camp.has_method("step") else -1


func _structure(id: String):
	var indoor = _node("indoor")
	if indoor == null or not (indoor.get("structures") is Dictionary):
		return null
	var st = indoor.structures.get(id)
	if st is Dictionary and is_instance_valid(st.get("node")):
		return st
	return null


func _tour_step_valid(step: Dictionary) -> bool:
	match step.id:
		"barn", "silo":
			return _node("indoor") != null
		"hoops":
			return _hoops_node() != null
	return false


## Saved index of the next tour step.
func saved_tour_index() -> int:
	return int(_inv().get(TOUR_KEY, 0))


## The step to show: the saved one, skipping (without saving) steps whose
## feature isn't in this world, so a feature added later still gets its turn.
func tour_index() -> int:
	var i = saved_tour_index()
	while i < TOUR.size() and not _tour_step_valid(TOUR[i]):
		i += 1
	return i


func _advance_tour(done_title: String) -> void:
	var inv = _inv()
	inv[TOUR_KEY] = tour_index() + 1
	var i = tour_index()
	if drone.has_method("save_game"):
		drone.save_game()
	if i < TOUR.size():
		ui.toast("Nice! Next: " + TOUR[i].title, 3.5)
	else:
		var camp = _campaign()
		var next = ""
		if camp and campaign_step() < camp.OBJECTIVES.size():
			next = "Next: " + camp.OBJECTIVES[campaign_step()].title
		_pending_banner = ["GOOD FLYING!", next]
	print("[ui] tour step done: ", done_title, " -> ", i)


## "Getting started" steps in this world, counting Learn to fly.
func _tour_total() -> int:
	var n = 1
	for st in TOUR:
		if _tour_step_valid(st):
			n += 1
	return n


func _tour_number(i: int) -> int:
	var n = 2
	for k in i:
		if _tour_step_valid(TOUR[k]):
			n += 1
	return n


func _tour_active() -> bool:
	var i = tour_index()
	if i >= TOUR.size():
		return false
	var s = campaign_step()
	if s == 0:
		return false # learn to fly first
	if s > 1:
		_inv()[TOUR_KEY] = TOUR.size() # an old save, already past the first relay
		return false
	var spawn = world.get("spawn")
	if spawn and _dist(spawn.global_position) > TOUR_GIVE_UP_DIST:
		_inv()[TOUR_KEY] = TOUR.size()
		return false
	return true


func _main(c: Array, hs: Dictionary) -> void:
	var camp = _campaign()
	if _tour_active():
		var i = tour_index()
		var step = TOUR[i]
		# A save that went through flight training already learned to fly:
		# these are places to see, not more lessons.
		var head = "GETTING STARTED  %d/%d" % [_tour_number(i), _tour_total()]
		if _inv().has("training"):
			head = "EXPLORE NEARBY  %d/%d" % [_tour_number(i) - 1, _tour_total() - 1]
		var cand = _cand(TIER_MAIN, "tour", head, step.title, step.detail, null, step.label)
		cand.calm = true
		match step.id:
			"barn", "silo":
				var st = _structure(step.id)
				if st:
					var node = st.node
					cand.target = node.global_position + Vector3(0, 2.0, 0)
					if st.get("inside") or _dist(node.global_position) < step.radius:
						_advance_tour(step.id)
			"hoops":
				cand.target = _nearest_trail_start()
				if cand.target == null:
					cand.detail = "Look for the glowing rings in the meadow."
				if str(hs.get("state", "")) == "running" or _hoops_runs_done():
					_advance_tour(step.id)
		c.append(cand)
		return
	if camp == null:
		return
	var s = campaign_step()
	var objs = camp.OBJECTIVES
	if s >= objs.size():
		c.append(_cand(TIER_HINT - 2, "free", "ALL OBJECTIVES COMPLETE", "Free flight", "Restore every relay and find every secret."))
		return
	var o = objs[s]
	var co = ui.campaign_obj
	var title = co.title if co.title != "" else o.title
	var head = co.head if co.head != "" else "OBJECTIVE %d/%d" % [s + 1, objs.size()]
	var cand = _cand(TIER_MAIN, "campaign", head, title, co.detail, null, title)
	var y = drone.global_position.y
	match o.id:
		"learn":
			cand.calm = true
			cand.head = "GETTING STARTED  1/%d" % _tour_total()
			var hover = float(camp.get("learn_hover"))
			var need = float(camp.get("LEARN_HOVER_TIME")) if camp.get("LEARN_HOVER_TIME") else 5.0
			var spawn = world.spawn.global_position
			if hover <= 0.0 and drone.has_method("touching_ground") and drone.touching_ground():
				cand.detail = "Push the throttle up gently to lift off."
			elif hover < need:
				cand.detail = "Hover near the pad: %.1f / %.0f s" % [hover, need]
				cand.progress = hover / need
			else:
				cand.detail = "Now land back on the pad."
				cand.target = spawn
				cand.label = "Pad"
		"meadow_relay":
			cand.target = _tower_pos(camp, "meadow_ridge")
			cand.detail = "Follow the red beam. Hover over its pad and hold [interact]."
			# The repair is not free: say so before the pilot has flown there.
			var tw = camp.get("towers")
			var cost = int(tw["meadow_ridge"].get("cost", 0)) if tw is Dictionary and tw.has("meadow_ridge") else 0
			if cost > 0 and camp.has_method("has_crystals") and not camp.has_crystals(cost):
				cand.detail = "Follow the red beam. The repair costs %d crystals and you have %d: pick some up on the way (the Big Barn by the pad is full of them). Then hover over the relay's pad and hold [interact]." % [cost, int(camp.crystals_have())]
			cand.label = "Relay"
		"antenna":
			if y > 300.0:
				cand.target = camp.HUB_POS
				cand.detail = "Buy a Video Transmitter or Antenna upgrade at the shop uplink."
				cand.label = "Shop uplink"
			else:
				# features/shop: the shop is at the home pad now.
				var shop = get_tree().get_first_node_in_group("hobby_shop")
				var at = shop.counter_position() if shop and shop.has_method("counter_position") else Vector3.ZERO
				cand.target = at if at != Vector3.ZERO else world.spawn.global_position
				cand.detail = "Buy a Video Transmitter or Antenna upgrade at Umpqua Hobby & Drone, by the pad."
				cand.label = "Shop"
		"caves":
			if y > -99.0:
				cand.detail = "Dive down a hive entrance to below -99 m (you are at %d m), then drop 2 relay beacons: pause and select Drop relay beacon." % int(y)
		"sky_relay":
			if y > 300.0:
				cand.target = _tower_pos(camp, "sky_city")
				cand.label = "Relay"
			elif camp.has_method("city_linked") and not camp.city_linked():
				# The portals stay locked until the relay chain reaches the city.
				cand.target = _tower_pos(camp, "cloud_mast")
				cand.detail = "First restore the Cloud Mast relay floating above the valley: hover on its pad and hold Interact. That opens the log-cabin portals."
				cand.label = "Cloud Mast"
			else:
				cand.target = _nearest_cabin()
				cand.detail = "Cloud Mast is up: fly into a log cabin's portal to reach the Sky City."
				cand.label = "Portal cabin"
		"mothership":
			if world.get("boss_max_life") == null:
				cand.detail = "Climb above 750 m (now %d m) and bring it down." % int(y)
				# It only flies at night (world.mothership_allowed): say so by day,
				# before the pilot has climbed 800 m to an empty sky. While it
				# is the story step it flies by day too, so no warning then.
				var by_day = world.has_method("mothership_story_step") and world.mothership_story_step()
				# A whoop does not climb 750 m by itself: with the Squatch
				# Whistle the card says how (it is the story's own advice, and
				# this card stands in for the story's while the two are merged).
				if drone.inventory.has("squatch_whistle"):
					if y < 300.0:
						cand.detail = "The Mothership circles far above the cloud city. Take a log-cabin portal up there, land and hold Interact to whistle for Harold: his throw puts you above it."
						cand.target = _nearest_cabin()
						cand.label = "Portal cabin"
					elif y < 750.0:
						cand.detail = "Land in the cloud city and hold Interact to whistle for Harold: his throw carries you above 750 m (now %d m). Then bring the Mothership down." % int(y)
				if not by_day and world.get("daylight") != null and float(world.daylight) > 0.15:
					cand.detail = "The Mothership only flies at night. Once it is dark: " + cand.detail.substr(0, 1).to_lower() + cand.detail.substr(1)
				cand.progress = clampf(y / 750.0, 0.0, 1.0)
	c.append(cand)


func _tower_pos(camp, id: String):
	var towers = camp.get("towers")
	if towers is Dictionary and towers.has(id) and is_instance_valid(towers[id].get("node")):
		return towers[id].node.global_position + Vector3(0, 1.5, 0)
	return null


func _nearest_cabin():
	var cabins = _node("cabins")
	if cabins == null or not cabins.has_method("get_site_positions"):
		return null
	var best = null
	var best_d = INF
	for p in cabins.get_site_positions():
		var d = _dist(p)
		if d < best_d:
			best_d = d
			best = p
	return best + Vector3(0, 2.0, 0) if best != null else null


# --- Nearby discoveries / opportunities -------------------------------------------

func _nearby(c: Array) -> void:
	var inv = _inv()
	# Buildings by the pad that haven't been entered yet.
	var indoor = _node("indoor")
	if indoor and indoor.get("structures") is Dictionary:
		if not (inv.get(VISITED_KEY) is Array):
			inv[VISITED_KEY] = []
		for id in indoor.structures:
			var st = indoor.structures[id]
			if not (st is Dictionary) or not is_instance_valid(st.get("node")):
				continue
			if st.get("inside") and not (id in inv[VISITED_KEY]):
				inv[VISITED_KEY].append(id)
			if id in inv[VISITED_KEY]:
				continue
			var p = st.node.global_position + Vector3(0, 2.0, 0)
			if _dist(p) > BUILDING_DIST:
				continue
			var title = str(st.spec.get("title", id)) if st.get("spec") is Dictionary else id
			var detail = "Fly inside and look for crystals."
			if indoor.has_method("_crystals_left"):
				var left = int(indoor._crystals_left(st))
				if left > 0:
					detail = "%d crystal%s hidden inside." % [left, "" if left == 1 else "s"]
			c.append(_cand(TIER_NEARBY + 1, "bld_" + id, "NEARBY", "Explore " + title, detail, p, title))
	# Nearest undiscovered landmark.
	var ex = _node("exploration")
	var t = ex.get("compass_target") if ex else null
	if t == null:
		t = ui.discovery_node
	if t != null and is_instance_valid(t) and t.has_method("get_marker_position"):
		var p = t.get_marker_position()
		var d = _dist(p)
		var lname = str(t.get("display_name"))
		var cand = _cand(TIER_NEARBY if d < NEARBY_DIST else TIER_HINT + 2, "landmark", "DISCOVER", lname + "?", "An undiscovered landmark.", p, lname + "?")
		c.append(cand)
	# Nearest undiscovered point of interest (features/poi).
	var poi = get_tree().get_first_node_in_group("poi")
	if poi and poi.has_method("get_status"):
		var ps = poi.get_status()
		if ps is Dictionary and ps.get("nearest_position") != null:
			var pp = ps.nearest_position
			var pd = _dist(pp)
			var pt = str(ps.get("nearest_title", "Point of interest"))
			c.append(_cand(TIER_NEARBY if pd < NEARBY_DIST else TIER_HINT + 1, "poi", "DISCOVER", pt + "?", "Somewhere worth flying to.", pp, pt + "?"))


# --- The main storyline (features/story: node in group "story") ---------------------
# It shapes the list itself: its goal goes in ahead of the campaign objective
# at TIER_MAIN, or just re-heads the campaign card when both are the same task.

func _story(c: Array) -> void:
	var s = get_tree().get_first_node_in_group("story")
	if s != null and s.has_method("shape_goals"):
		s.shape_goals(c)


# --- Side stories (features/quests: node in group "quests") ------------------------
# Its goal_candidates() returns dicts {tier, key, head, title, detail, target,
# label}: "a new story nearby" hints at about TIER_NEARBY. The tracked story
# itself arrives through ui.set_suggestion / set_activity like any feature.

func _quests(c: Array) -> void:
	var q = get_tree().get_first_node_in_group("quests")
	if q == null or not q.has_method("goal_candidates"):
		return
	for d in q.goal_candidates():
		if d is Dictionary:
			c.append(_cand(int(d.get("tier", TIER_NEARBY)), "quest_" + str(d.get("key", "")), str(d.get("head", "SIDE STORY")),
				str(d.get("title", "")), str(d.get("detail", "")), d.get("target"), str(d.get("label", ""))))


# --- The hive (features/hive: node in group "hive") ----------------------------------
# Underground only: the next signal lock down (and what opens it), captives
# to free in the deep layers, and a nudge towards a nearby curiosity.

func _hive(c: Array) -> void:
	var h = get_tree().get_first_node_in_group("hive")
	if h == null or not h.has_method("goal_candidates"):
		return
	for d in h.goal_candidates():
		if d is Dictionary:
			c.append(_cand(int(d.get("tier", TIER_NEARBY)), str(d.get("key", "hive")), str(d.get("head", "HIVE")),
				str(d.get("title", "")), str(d.get("detail", "")), d.get("target"), str(d.get("label", ""))))


# --- Any other feature: a node in group "goal_source" with goal_candidates() ----------
# (features/replay valley events). Same dicts as the hive's.

func _sources(c: Array) -> void:
	for n in get_tree().get_nodes_in_group("goal_source"):
		if not n.has_method("goal_candidates"):
			continue
		for d in n.goal_candidates():
			if d is Dictionary:
				c.append(_cand(int(d.get("tier", TIER_NEARBY)), str(d.get("key", "goal")), str(d.get("head", "NEARBY")),
					str(d.get("title", "")), str(d.get("detail", "")), d.get("target"), str(d.get("label", ""))))


# --- Idle hints ---------------------------------------------------------------------

func _hints(c: Array) -> void:
	var missions = _node("missions")
	if missions == null or missions.get("activity") != null:
		return
	var spawn = world.get("spawn")
	if spawn == null or _dist(spawn.global_position) > 60.0:
		return
	var races = _inv().get("missions_race")
	if races is Dictionary and not races.is_empty():
		return
	for g in missions.get("givers"):
		if is_instance_valid(g) and str(g.get("role")) == "race":
			c.append(_cand(TIER_HINT, "coach", "TIP", "Race with Coach Ray", "He's on the pad. Fly up close and press [interact].", g.global_position + Vector3(0, 1.8, 0), "Coach Ray"))
			return
