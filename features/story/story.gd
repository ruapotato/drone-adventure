extends Node3D
## The main storyline's director. Content is in story_data.gd.
##
## It owns no gameplay: it watches the progress other features already save
## (relays, quest chains, hive rescues / nodes / finds, link score, Glonk
## research jobs, the Mothership, the Queen) and turns it into one thread:
##   - radio calls when a story step is completed (played through
##     features/quests' dialogue queue, so they look and sound like every
##     other call),
##   - the "next main thing to do" on the HUD card (features/ui/goals.gd
##     calls shape_goals()),
##   - a "Story so far" block in the journal (group "journal_section"),
##   - the ending when the Queen is defeated (a beam home, a party at the
##     fairground, a short credits roll), and the post-game after it (a
##     statue, new lines, rare raids, a few challenges).
##
## The boss fights and tool gates on the spine live in features/bosses; the
## manager (bosses.gd) is created here as a child node, and the story only
## asks it "is this boss beaten / this gate done / where is it".
##
## Saved in drone.inventory["story"]:
##   step    index of the current STEPS entry (== STEPS.size(): all done)
##   step_id the same step by id ("" = all done). The id wins on load, so
##           steps can be added or reordered without moving a save.
##   beats   side beats already heard
##   ending  0 not yet, 1 the Queen is down but the party has not happened,
##           2 seen (post-game)
##   gifts   step ids whose gift was handed over
##   post    post-game challenge ids completed
##
## A save from before the story existed has no "story" entry: it is slotted
## in at the first unfinished step with ONE short recap call (CATCHUP), not
## twenty old ones; a save that already beat the Queen goes straight to the
## post-game.
##
## Other features ask (all through group "story"):
##   shape_goals(candidates)   features/ui/goals.gd
##   lock_bonus(layer) -> int  features/hive/hive_gates.gd (the thesis key)
##   raid_chance() -> float    spawner.gd (surface night raids)
##   idle_lines(npc_id) -> Array   features/quests (post-game small talk)
##   get_status() -> Dictionary

const Data = preload("res://features/story/story_data.gd")
const HiveLayout = preload("res://features/hive/hive_layout.gd")
const CandyData = preload("res://features/candy_city/candy_data.gd")
const QuestNPC = preload("res://features/quests/quest_npc.gd")
const PersonScene = preload("res://features/people/person.tscn")
const Bosses = preload("res://features/bosses/bosses.gd")
const Parts = preload("res://features/parts/parts_data.gd")

const KEY := "story"
const TIER_MAIN := 30
const CITY_OFFSET := Vector3(0, 450, 0)   # candy_data.gd: world = city + this
const BEAT_GAP := 3.0
const LINK_PRICE := 250                   # features/shop/hobby_shop.tscn: the cheapest link upgrade
const BEAM_STILL := 2.5
const PARTY_RANGE := 45.0
const CREDITS_TIME := 42.0
## The hum snow (features/campaign hum_snow): how strong, and how fast it
## fades in and out (per second).
const HUM_SNOW := 0.24
const HUM_SNOW_RATE := 0.12
## A call held back by its step's "hold" (story_data.gd) plays anyway after
## this long, so nothing can wait for ever.
const HOLD_MAX := 600.0

var world: Node = null
var drone: Node = null
var started := false
var disabled := false

var _tick_t := 0.0
var _start_wait := 0.0
var _queue: Array = []        # pending calls: {"lines": Array, "then": Callable or null, "hold": Dictionary, "held": seconds}
var _hum_target := 0.0
var _hum_was_on := false
var _gap := 2.0
var _end := ""                # ending phase: "", quiet, await, beam_out, beam_in, party, credits
var _end_t := 0.0
var _still := 0.0
var _teleported := false
var _level_t := 0.0
var _net_t := 0.0
var _net_at := Vector3.ZERO
var _party_lines_done := false
var _gathered := false
var _canvas: CanvasLayer
var _flash: ColorRect
var _credits: Label
var _fireworks: Node3D = null
var _fw_t := 0.0
var _cheer_t := 0.0
var _post_built := false
var _returnees := {}          # captive id -> QuestNPC / Node3D
var _names_done := false
var stat_calls: Array = []    # ids of the calls queued this session (tests)
var bosses: Node = null       # features/bosses/bosses.gd


func _ready() -> void:
	add_to_group("story")
	add_to_group("journal_section")
	add_to_group("relay_locks")       # features/campaign asks relay_lock_reason()
	bosses = Node3D.new()
	bosses.set_script(Bosses)
	bosses.name = "bosses"
	add_child(bosses)
	_canvas = CanvasLayer.new()
	_canvas.layer = 6
	add_child(_canvas)
	_flash = ColorRect.new()
	_flash.color = Color(0.85, 1.0, 0.95, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.add_child(_flash)
	_credits = Label.new()
	_credits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_credits.add_theme_font_size_override("font_size", 34)
	_credits.add_theme_color_override("font_color", Color(1.0, 0.97, 0.85))
	_credits.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.1))
	_credits.add_theme_constant_override("outline_size", 10)
	_credits.add_theme_constant_override("line_spacing", 10)
	_credits.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_credits.visible = false
	_canvas.add_child(_credits)


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _try_start(delta: float) -> void:
	if world == null:
		world = _find_world()
		if world == null:
			return
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary):
		return
	if d.get("tutorial_mode"):
		disabled = true
		return
	# Let the campaign and the side stories set their own save fields up first.
	_start_wait += delta
	if _start_wait < 4.0:
		for n in [world.get_node_or_null("campaign"), get_tree().get_first_node_in_group("quests")]:
			if n != null and not n.get("started") and not n.get("disabled"):
				return
	drone = d
	bosses.start(world, drone)
	_init_state()
	started = true
	print("[story] started at step %d/%d (act %d), ending %d" % [int(S().step), Data.STEPS.size(), act(), int(S().ending)])


func _init_state() -> void:
	var inv: Dictionary = drone.inventory
	var fresh = not (inv.get(KEY) is Dictionary)
	if fresh:
		inv[KEY] = {}
	var s: Dictionary = inv[KEY]
	s["step"] = clampi(int(s.get("step", 0)), 0, Data.STEPS.size())
	# The step's id is what counts: the index is only where it was last time.
	if s.has("step_id") and str(s.step_id) != _id_at(int(s.step)):
		var at = _step_index(str(s.step_id))
		if at >= 0:
			s["step"] = at
		elif str(s.step_id) == "":
			s["step"] = Data.STEPS.size()
	s["step_id"] = _id_at(int(s.step))
	s["ending"] = clampi(int(s.get("ending", 0)), 0, 2)
	for k in ["beats", "gifts", "post"]:
		if not (s.get(k) is Array):
			s[k] = []
	if fresh:
		_catch_up()
	if int(s.ending) == 2 and not s.has("boss_base"):
		# A save from before "No Parking" wanted a kill after the ending: it
		# was ticked off (unpaid) the moment the story ended. Open it again.
		s["boss_base"] = mothership_kills()
		s.post.erase("harvester")
	if int(s.ending) == 1:
		# Saved between the Queen's fall and the party: the beam is waiting.
		_end = "await"
		_say("ending_reminder", Data.ENDING.reminder)


func S() -> Dictionary:
	return drone.inventory[KEY]


func _save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


# --- Reading progress ---------------------------------------------------------------

func _inv() -> Dictionary:
	# Between worlds (quit to title, then load) other nodes can still ask the
	# story questions after its drone is gone: answer from an empty inventory.
	if drone == null or not is_instance_valid(drone):
		return {}
	return drone.inventory


static func _count(v) -> int:
	if v is Array or v is Dictionary:
		return v.size()
	if v is int or v is float:
		return int(v)
	return 0


func link_score() -> int:
	return int(_inv().get("vtx_tier", 0)) + int(_inv().get("antenna_tier", 0))


func heart_down() -> bool:
	return bool(_inv().get("hive_heart_defeated", false))


func rescued() -> Array:
	var out = []
	var r = _inv().get("hive_rescued")
	if r is Array:
		for id in HiveLayout.CAPTIVES:
			if id in r:
				out.append(id)
	return out


## Motherships brought down, ever (ufo.gd _payout counts each one).
func mothership_kills() -> int:
	return int(_inv().get("mothership_kills", 0))


func jobs_done() -> int:
	var c = _inv().get("candy_city")
	return _count(c.get("jobs")) if c is Dictionary else 0


func _chain(id: String) -> Dictionary:
	var q = _inv().get("quests")
	var c = q.get("chains") if q is Dictionary else null
	var st = c.get(id) if c is Dictionary else null
	return st if st is Dictionary else {}


func _relays() -> Array:
	var r = _inv().get("relays_restored")
	return r if r is Array else []


func throne_need() -> int:
	return maxi(int(HiveLayout.LAYERS[3].need) - lock_bonus(4), 0)


func _cond(c: Dictionary) -> bool:
	var inv = _inv()
	for k in c:
		var v = c[k]
		var ok = true
		match k:
			"any":
				ok = false
				for sub in v:
					if _cond(sub):
						ok = true
						break
			"campaign":
				ok = int(inv.get("campaign_step", 0)) >= int(v)
			"relay":
				ok = str(v) in _relays()
			"relays":
				ok = _relays().size() >= int(v)
			"all_relays":
				var camp = world.get_node_or_null("campaign")
				var towers = camp.get_script().get_script_constant_map().get("TOWERS") if camp and camp.get_script() else null
				ok = towers is Array and not towers.is_empty()
				if ok:
					for t in towers:
						if not (t.id in _relays()):
							ok = false
			"chain_started":
				ok = bool(_chain(str(v)).get("started", false))
			"chain_done":
				ok = bool(_chain(str(v)).get("done", false))
			"link":
				ok = link_score() >= int(v)
			"nodes":
				ok = _count(inv.get("hive_nodes_destroyed")) >= int(v)
			"rescued":
				ok = rescued().size() >= int(v)
			"rescued_id":
				ok = str(v) in rescued()
			"finds":
				ok = _count(inv.get("hive_finds")) >= int(v)
			"all_finds":
				ok = _count(inv.get("hive_finds")) >= HiveLayout.FINDS.size()
			"jobs":
				ok = jobs_done() >= int(v)
			"boss":
				ok = bool(inv.get("campaign_boss_defeated", false))
			"boss_again":
				# Brought down again after the ending (the story's own kill
				# does not count): "boss_base" is the tally when it ended.
				var s = S() if drone != null and is_instance_valid(drone) else {}
				ok = s.has("boss_base") and mothership_kills() > int(s.boss_base)
			"heart":
				ok = heart_down()
			"beaten":
				ok = bosses.is_beaten(str(v))
			"gate":
				ok = bosses.gate_done(str(v))
			"near_glonk":
				ok = drone.global_position.distance_to(_glonk_pos("blip")) < 14.0
			"layer":
				ok = HiveLayout.layer_of(drone.global_position) >= int(v)
			"throne":
				ok = link_score() >= throne_need()
			"ufo":
				# (On the surface: the call is about a scout in the sky, and the
				# hive's own minis come out of the walls long before that.)
				ok = false
				for u in get_tree().get_nodes_in_group("mini_ufos") if drone.global_position.y > HiveLayout.CRUST_TOP else []:
					if u is Node3D and u.global_position.distance_to(drone.global_position) < 90.0:
						ok = true
						break
			_:
				ok = false
		if not ok:
			return false
	return true


func _id_at(i: int) -> String:
	return str(Data.STEPS[i].id) if i >= 0 and i < Data.STEPS.size() else ""


## features/bosses: the story has moved past this step.
func step_passed(id: String) -> bool:
	if not started:
		return false
	var i = _step_index(id)
	return i >= 0 and int(S().step) > i


## features/quests ("story" unlock condition): the story has got as far as
## this step (it is the current one, or done). No story running (disabled, a
## world without one) or an id that is not a step: no gate.
func step_reached(id: String) -> bool:
	if disabled:
		return true
	if not started or drone == null or not is_instance_valid(drone):
		return false
	var i = _step_index(id)
	return i < 0 or int(S().step) >= i or int(S().get("ending", 0)) > 0 or heart_down()


## features/campaign (group "relay_locks"): may this relay be repaired yet?
## "" = yes; otherwise the text for the pad's prompt. Jinx holds the Cloud
## Mast until she has lost the duel for it (her lines say so): until then the
## pad refuses. Open again the moment the duel is won, and for any save whose
## story is already past the duel (or over).
func relay_lock_reason(id: String) -> String:
	if id != "cloud_mast" or not started or disabled or drone == null:
		return ""
	var duel = _step_index("rival_duel")
	var at = int(S().step)
	if duel < 0 or at > duel or int(S().get("ending", 0)) > 0 or heart_down() or bosses.is_beaten("rival_duel"):
		return ""
	if at < duel:
		return "Somebody has zip-tied a pink tag to the pad: \"RESERVED: JINX\". No repairs today. She will be along."
	return "A pink whoop has zip-tied a tag to the pad: \"RESERVED: JINX\". You will have to duel her for it."


func _step_index(id: String) -> int:
	for i in Data.STEPS.size():
		if Data.STEPS[i].id == id:
			return i
	return -1


## Every step counts as done once the Queen is: nothing can block the ending.
func step_done(i: int) -> bool:
	return heart_down() or _cond(Data.STEPS[i].cond)


func current():
	var i = int(S().step)
	return Data.STEPS[i] if i < Data.STEPS.size() else null


func act() -> int:
	var st = current()
	return int(st.act) if st != null else Data.ACTS.size()


# --- Old saves ----------------------------------------------------------------------

func _catch_up() -> void:
	var s = S()
	var i = 0
	while i < Data.STEPS.size() and step_done(i):
		i += 1
	if i == 0:
		return   # a new game: the intro call opens the story
	s.step = i
	s.step_id = _id_at(i)
	for b in Data.SIDE_BEATS:
		if b.id == "intro" or _cond(b.cond) or (b.id == "first_ufo" and i > _step_index("first_contact")):
			s.beats.append(b.id)
	for k in i:
		if Data.STEPS[k].has("gift") or Data.STEPS[k].has("gift_upto"):
			s.gifts.append(Data.STEPS[k].id)   # an old save does not need the hand-outs
	var lines = Data.CATCHUP.get(act(), [])
	if i >= Data.STEPS.size():
		s.ending = 2
		s["boss_base"] = mothership_kills()
		lines = Data.CATCHUP.post
		for p in Data.POST:
			if _cond(p.cond):
				s.post.append(p.id)
	print("[story] old save: caught up to step %d (act %d)" % [i, act()])
	_say("catchup", lines, func():
		var st = current()
		_banner("STORY  ·  " + _act_head(), st.title if st != null else "The valley is quiet. New challenges are in your journal."))
	_save()


# --- Calls --------------------------------------------------------------------------

func _quests() -> Node:
	var q = get_tree().get_first_node_in_group("quests")
	return q if q != null and q.get("started") else null


func _ui() -> Node:
	return get_tree().get_first_node_in_group("ui_hud")


func _banner(title: String, sub := "") -> void:
	var ui = _ui()
	if ui:
		ui.banner(title, sub)
	else:
		print("[story] banner: ", title, " / ", sub)


func _toast(text: String, secs := 0.0) -> void:
	var ui = _ui()
	if ui:
		ui.toast(text, secs)
	elif world and world.has_method("message"):
		world.message(text)


func _say(id: String, lines: Array, then = null, hold := {}) -> void:
	if lines.is_empty() and not (then is Callable):
		return
	stat_calls.append(id)
	_queue.append({"id": id, "lines": lines, "then": then, "hold": hold, "held": 0.0})


## A step's "hold" (story_data.gd): true while its call must wait.
##   {"chain_at": {chain id: [step indices]}}  that side story is running and
##   on one of those steps (a task in progress: do not talk over it).
func _held(hold: Dictionary) -> bool:
	var at = hold.get("chain_at", {})
	for cid in at:
		var c = _chain(str(cid))
		if bool(c.get("started", false)) and not bool(c.get("done", false)) and int(c.get("step", 0)) in at[cid]:
			return true
	return false


## features/bosses: a radio call is playing or waiting to.
func calls_pending() -> bool:
	return not _queue.is_empty() or _busy_talking()


func _training_active() -> bool:
	var tr = get_tree().get_first_node_in_group("training")
	if tr == null:
		return false
	# "pending": a new save's welcome ("lessons, the test, or skip?") is still
	# up or about to be; the story's first call waits for that too.
	if tr.has_method("state") and str(tr.state()) in ["pending", "active", "exam"]:
		return true
	return tr.has_method("is_active") and tr.is_active()


func _busy_talking() -> bool:
	var q = _quests()
	return q != null and q.is_talking()


func _register_names(q: Node) -> void:
	if _names_done or not ("extra_names" in q):
		return
	_names_done = true
	for id in Data.CAST:
		q.extra_names[id] = Data.CAST[id]
	if "idle_provider" in q:
		q.idle_provider = Callable(self, "idle_lines")


func _pump_calls(delta: float) -> void:
	if _queue.is_empty():
		return
	if _training_active() or _busy_talking():
		_gap = BEAT_GAP
		return
	# Never start a call across a voice that is still speaking (the coach's
	# last words, a spoken banner): let it finish, then a short pause.
	var v = get_node_or_null("/root/Voice")
	if v != null and v.has_method("is_speaking") and v.is_speaking():
		_gap = maxf(_gap, 0.6)
		return
	_gap -= delta
	if _gap > 0.0:
		return
	# The first call that is not held back (a held one keeps its place).
	var pick = -1
	for i in _queue.size():
		var c = _queue[i]
		var hold = c.get("hold", {})
		if hold is Dictionary and not hold.is_empty() and float(c.get("held", 0.0)) < HOLD_MAX and _held(hold):
			c["held"] = float(c.get("held", 0.0)) + BEAT_GAP
			continue
		pick = i
		break
	_gap = BEAT_GAP
	if pick < 0:
		return
	var call = _queue.pop_at(pick)
	var q = _quests()
	print("[story] call: ", call.id)
	if q != null:
		_register_names(q)
		q._play(call.lines, call.then)
		return
	# No side-story system in this world: plain messages.
	for l in call.lines:
		var who = str(Data.CAST.get(l[0], str(l[0]).capitalize()))
		_toast(("%s: %s" % [who, str(l[1]).replace("(radio) ", "")]) if str(l[0]) != "" else str(l[1]))
	if call.then is Callable:
		call.then.call()


# --- The spine ----------------------------------------------------------------------

# --- The hum snow ------------------------------------------------------------------

## From the end of training until the relay's booster is back on its pad the
## whoop's picture is lightly snowy: the hum filter has no clean carrier to
## lock onto (story_data.gd). Visual only (features/campaign hum_snow).
func _hum_snow_target() -> void:
	var on = not _training_active() and not heart_down() and int(S().ending) == 0 \
		and not step_passed("claw_fuse") and not bosses.gate_done("claw_fuse") \
		and int(_inv().get("campaign_step", 0)) >= 1
	_hum_target = HUM_SNOW if on else 0.0
	if on:
		_hum_was_on = true
	elif _hum_was_on and bosses.gate_done("claw_fuse"):
		_hum_was_on = false
		_toast("Booster online: the hum filter locks on. Your picture is clean.", 4.0)


func _hum_snow(delta: float) -> void:
	var camp = world.get_node_or_null("campaign") if world != null else null
	if camp == null or not ("hum_snow" in camp):
		return
	camp.hum_snow = move_toward(float(camp.hum_snow), _hum_target, HUM_SNOW_RATE * delta)


func _act_head() -> String:
	var a = act()
	if a >= Data.ACTS.size():
		return "EPILOGUE"
	return "ACT %d: %s" % [a, Data.ACTS[a].to_upper()]


func _advance() -> void:
	var s = S()
	var n = Data.STEPS.size()
	if int(s.step) >= n:
		return
	var before_act = act()
	var done_now = []
	while int(s.step) < n and step_done(int(s.step)):
		done_now.append(int(s.step))
		s.step = int(s.step) + 1
	if done_now.is_empty():
		return
	s.step_id = _id_at(int(s.step))
	var hand_on = false     # the step before had its "lead" cut: this one speaks instead
	for k in done_now.size():
		var st = Data.STEPS[done_now[k]]
		print("[story] step done: ", st.id)
		if st.has("gift") and not (st.id in s.gifts) and not heart_down():
			s.gifts.append(st.id)
			for item in st.gift:
				_inv()[item] = int(_inv().get(item, 0)) + int(st.gift[item])
				_toast("%s gave you %d x %s." % [str(st.get("gift_from", "The Glonk")), int(st.gift[item]), str(item).replace("_", " ")], 4.0)
		# "gift_upto": tops a stock up to a number instead of adding to it.
		if st.has("gift_upto") and not (st.id in s.gifts) and not heart_down():
			s.gifts.append(st.id)
			for item in st.gift_upto:
				var want = int(st.gift_upto[item])
				var have = int(_inv().get(item, 0))
				if have < want:
					_inv()[item] = want
					_toast("%s topped you up to %d x %s." % [str(st.get("gift_from", "The Glonk")), want, str(item).replace("_", " ")], 4.0)
		# Steps that were already done when the story got to them stay quiet,
		# except the ones the plot hangs on.
		var speaks = k == 0 or st.get("key", false) or hand_on
		hand_on = false
		if speaks and not heart_down():
			var beat: Array = st.get("beat", [])
			# "lead": the last lines set up the next step. When that step is
			# already done too (it passed in this same batch), they would send
			# the pilot to do it again: they are cut, and the next step's own
			# call is played instead (it says it is done, and what comes next).
			var lead = int(st.get("lead", 0))
			if lead > 0 and k + 1 < done_now.size():
				beat = beat.slice(0, maxi(beat.size() - lead, 0))
				hand_on = true
			_say(st.id, beat, null, st.get("hold", {}))
	# features/parts: a new tier of shop parts opens with this step.
	for t in range(Parts.TIER_STEP.size() - 1, 0, -1):
		var ti = _step_index(Parts.TIER_STEP[t])
		if ti > int(done_now[0]) and ti <= int(s.step) and not heart_down():
			get_tree().create_timer(9.0).timeout.connect(_toast.bind("New parts in stock at Gus's shop: tier %d is open." % t, 5.0))
			break
	if int(s.step) >= n:
		_begin_ending()
	elif act() != before_act:
		var st = current()
		_say("act_%d" % act(), [], func(): _banner("STORY  ·  " + _act_head(), st.title))
	elif not heart_down():
		_step_done_card(Data.STEPS[done_now[-1]])
	_save()


## A step just finished (and the act did not change, which has its own
## banner): say plainly that it is done and what the card says now, so a new
## headline never looks like the old task being swapped out.
func _step_done_card(done: Dictionary) -> void:
	var nx = current()
	if nx == null:
		return
	if done.id == "rescues":
		var n = rescued().size()
		var left = HiveLayout.CAPTIVES.size() - n
		var more = "  The other %d are a bonus." % left if left > 0 else ""
		var way = "Head back up. " if drone.global_position.y < HiveLayout.CRUST_TOP else ""
		_banner("ALL %d CAPTIVES FREED" % Data.RESCUES_NEEDED, "%sNext: %s.%s" % [way, str(nx.title), more])
		return
	_toast("Story: %s - done. Next: %s." % [str(done.title), str(nx.title)], 5.0)


func _side_beats() -> void:
	var s = S()
	for b in Data.SIDE_BEATS:
		if b.id in s.beats:
			continue
		if b.has("after") and int(s.step) <= _step_index(b.after):
			continue
		if not _cond(b.cond):
			continue
		s.beats.append(b.id)
		if int(s.ending) == 2 and _post_ids().has(b.id):
			# After the ending the post-game challenge of the same name makes
			# this call (with its reward): one announcement, not two.
			_save()
			return
		_say(b.id, b.lines)
		_save()
		return


func _post_ids() -> Array:
	var out = []
	for p in Data.POST:
		out.append(p.id)
	return out


func _process(delta: float) -> void:
	if disabled:
		return
	if not started:
		_try_start(delta)
		return
	if drone == null or not is_instance_valid(drone):
		return
	_pump_calls(delta)
	_hum_snow(delta)
	if _end != "":
		_run_ending(delta)
	_update_fireworks(delta)
	_tick_t -= delta
	if _tick_t > 0.0:
		return
	_tick_t = 0.5
	var q = _quests()
	if q != null:
		_register_names(q)
	_advance()
	_side_beats()
	_hum_snow_target()
	_returnees_tick()
	if int(S().ending) == 2:
		_post_tick()


# --- HUD ----------------------------------------------------------------------------

func _cand(tier: int, head: String, title: String, detail: String, target, label := "") -> Dictionary:
	return {"tier": tier, "key": "story", "head": head, "title": title, "detail": detail, "target": target,
		"label": label if label != "" else title, "progress": -1.0, "timer": "", "timer_sub": "", "urgent": false, "calm": false}


func _campaign() -> Node:
	var camp = world.get_node_or_null("campaign")
	if camp == null or not camp.get("started") or camp.get("disabled"):
		return null
	return camp


func _campaign_objective() -> String:
	var camp = _campaign()
	if camp == null:
		return ""
	var i = int(camp.step())
	return str(camp.OBJECTIVES[i].id) if i < camp.OBJECTIVES.size() else ""


## True while the campaign's current objective belongs to a later story step.
func _campaign_ahead() -> bool:
	var obj = _campaign_objective()
	if obj == "" or heart_down():
		return false
	var st = current()
	if st != null and str(st.get("campaign", "")) == obj:
		return false
	# Any LATER step that is this objective: two steps can share one ("Restore
	# the Sky City relay" is the Cloud Mast step and the Sky City step). On
	# the step between them (paint the markers) the campaign card said "fly
	# into a log cabin's portal" under the story's "paint the markers".
	for i in Data.STEPS.size():
		if str(Data.STEPS[i].get("campaign", "")) == obj and int(S().step) < i:
			return true
	return false


## The story's goal right now: a goals.gd candidate, or {} for none. With
## "merge": "campaign" the campaign's own card is the same task.
func goal() -> Dictionary:
	if not started:
		return {}
	var s = S()
	if int(s.ending) == 1:
		if _end == "party" or _end == "credits":
			var pg = _cand(TIER_MAIN, "EPILOGUE", "Pilot Day at the fairground", "The whole valley came. Fly around, show off, enjoy it.", _fair_pos(), "Fairground")
			pg["lock"] = true
			return pg
		var bg = _cand(TIER_MAIN, "EPILOGUE", "Ride the beam home", "Collect your crystals, then land and hold still: the Glonk beam you to the fairground. (Or fly home yourself.)", null)
		bg["lock"] = true
		return bg
	if int(s.ending) == 2:
		# The Queen fell before the rest of the story was played (the order is
		# a suggestion): the fights that were skipped are still out there, each
		# with its tool, and somebody has to say so.
		var left = _unfinished()
		if not left.is_empty():
			var id = str(left[0])
			var info = bosses.BOSSES[id]
			var tool = bosses.TOOLS.get(str(info.gift), [])
			var prize = "  Winning earns the %s." % str(tool[1]) if tool.size() > 1 and not bosses.owns(str(info.gift)) else ""
			var ug = _cand(13, "UNFINISHED BUSINESS  ·  %d LEFT" % left.size(), str(info.name),
				"You settled with the Queen before meeting everyone. This one is still waiting: fly into the ring to start.%s" % prize, null)
			var ut = _target(id)
			if ut is Array:
				ug.target = ut[0]
				ug.label = ut[1]
			return ug
		var k = 0
		for p in Data.POST:
			k += 1
			if not (p.id in s.post):
				var g = _cand(13, "POST-GAME  ·  CHALLENGE %d/%d" % [k, Data.POST.size()], p.title, p.detail, null)
				# The harvester flies above 750 m: the way up starts at a
				# portal cabin (the cloud city, then Harold's throw).
				if p.id == "harvester" and drone.global_position.y < 300.0 and drone.global_position.y > HiveLayout.CRUST_TOP:
					var t = _cabin()
					if t is Array:
						g.target = t[0]
						g.label = t[1]
				return g
		return {}
	var st = current()
	if st == null:
		return {}
	var g = _cand(TIER_MAIN, "STORY  ·  " + _act_head(), st.title, _detail(st), null)
	# The headline: goals.gd keeps it on top until the step is done.
	g["lock"] = true
	if st.id == "rescues":
		var n = rescued().size()
		g.title = "Free %d captives  ·  %d/%d freed" % [Data.RESCUES_NEEDED, mini(n, Data.RESCUES_NEEDED), Data.RESCUES_NEEDED]
		g.progress = clampf(float(n) / float(Data.RESCUES_NEEDED), 0.0, 1.0)
	var t = _target(st.id)
	var tw = _town_tower_first(t)
	if tw != null:
		t = tw
		g.detail = tw[2]
	if t is Array:
		g.target = t[0]
		g.label = t[1]
		if str(t[1]) == "Way up":
			g.detail = _way_up_detail(st) + g.detail
	if st.has("campaign") and st.campaign == _campaign_objective():
		g["merge"] = "campaign"
	return g


## Down in the hive while the step is up top: say plainly that the job down
## here is done (or was never here) and that the pointer leads out.
func _way_up_detail(st: Dictionary) -> String:
	var ri = _step_index("rescues")
	var n = rescued().size()
	var head = "Head back up: the pointer shows the nearest shaft.  "
	if ri >= 0 and _step_index(str(st.id)) > ri and n < HiveLayout.CAPTIVES.size():
		head = "The story's %d captives are free (%d/%d home): the rest are a bonus. Head back up: the pointer shows the nearest shaft.  " % [Data.RESCUES_NEEDED, n, HiveLayout.CAPTIVES.size()]
	return head


## The quest chain a step is about (its cond asks for it), or "".
func _step_chain(c: Dictionary) -> String:
	for k in c:
		if k == "chain_started" or k == "chain_done":
			return str(c[k])
		if k == "any":
			for sub in c[k]:
				var id = _step_chain(sub)
				if id != "":
					return id
	return ""


## features/journal: the side-story chain the current step is about ("" if
## none): tracking it there is the same as following the main story.
func current_chain() -> String:
	if not started or disabled or int(S().ending) != 0:
		return ""
	var st = current()
	return _step_chain(st.cond) if st != null else ""


## The current step's title for "back to the main story" ("" if none).
func current_title() -> String:
	if not started or disabled:
		return ""
	var g = goal()
	return str(g.get("title", ""))


## Boss fights the story never got to (the Queen was beaten first), in order.
func _unfinished() -> Array:
	var out = []
	if bosses == null or not bosses.get("started"):
		return out
	for st in Data.STEPS:
		if bosses.BOSSES.has(st.id) and not bosses.is_beaten(st.id):
			out.append(st.id)
	return out


## A story marker inside Sutherlin while the town's radio tower (campaign
## relay "sutherlin_tower") is still off the air: the valley's video does not
## reach in there, so the card points at the tower first and says why.
## [position, label, detail], or null when the marker can stay as it is.
func _town_tower_first(t):
	if not (t is Array) or not (t[0] is Vector3) or drone.global_position.y < HiveLayout.CRUST_TOP:
		return null
	if bosses != null and str(bosses.get("fight_id")) != "":
		return null   # a fight is on: its arena carries its own repeater
	var camp = world.get_node_or_null("campaign")
	var towers = camp.get("towers") if camp else null
	if not (towers is Dictionary) or not towers.has("sutherlin_tower"):
		return null
	var r = towers["sutherlin_tower"]
	if r.active or not r.placed or not is_instance_valid(r.get("node")):
		return null
	var town = get_tree().get_first_node_in_group("town")
	if town == null or not town.has_method("in_town") or not town.in_town(Vector2(t[0].x, t[0].z)):
		return null
	var have = int(_inv().get("crystals", 0)) + int(_inv().get("bank", 0))
	var cost = int(r.cost)
	var pay = "it costs %d crystals" % cost if have >= cost else "it costs %d crystals and you have %d" % [cost, have]
	return [r.node.global_position + Vector3(0, 1.5, 0), "Radio tower",
		"Your video does not reach into Sutherlin yet. First restore the Sutherlin Radio Tower at the north edge of town: hover over its pad and hold [interact] (%s). Then on to %s." % [pay, str(t[1])]]


## features/ui/goals.gd: put the story's goal in the candidate list. When the
## campaign's current objective is the same task its card is kept (it knows
## the details) under the story's heading; otherwise the story goes in ahead
## of it and the campaign objective drops to the second line.
func shape_goals(c: Array) -> void:
	if not started or disabled:
		return
	var ci = -1
	for i in c.size():
		if c[i].key == "tour":
			return
		if c[i].key == "campaign":
			ci = i
	if ci >= 0 and c[ci].calm:
		return   # "learn to fly": one calm card, nothing else
	# A campaign objective the story has not got to yet stays off the card
	# (it is still in the journal): "restore the Sky City relay" while Jinx
	# still holds the Cloud Mast, or "climb to 750 m" before the harvester
	# comes, sends the pilot ahead of the plot and of the tools for it.
	if ci >= 0 and _campaign_ahead():
		c.remove_at(ci)
		ci = -1
	var g = goal()
	if g.is_empty():
		return
	_shape_hive(c, g)
	# The step is a side-story chain (Marv's) and that chain is the one being
	# tracked: its own card knows the step, so it carries the story heading
	# and the headline lock instead of showing the same task twice.
	var st = current() if int(S().ending) == 0 else null
	var chain = _step_chain(st.cond) if st != null else ""
	var q = _quests()
	if chain != "" and q != null and str(q.S().get("tracked", "")) == chain:
		for k in c:
			if k.key == "sug_quests" or k.key == "act_quests":
				k.head = g.head
				k["lock"] = true
				return
	if g.get("merge", "") == "campaign" and ci >= 0:
		c[ci].head = g.head
		c[ci]["lock"] = true
		if c[ci].target == null and g.target != null:
			c[ci].target = g.target   # ("Light up the caves" has no marker of its own)
			c[ci].label = g.label
		if float(g.progress) >= 0.0:
			c[ci].progress = g.progress
		return
	g.erase("merge")
	if ci >= 0:
		c.insert(ci, g)
	else:
		c.append(g)


## The hive's own hints (features/hive goal_candidates) under the story:
##  - on the rescues step the story's card already points at the nearest
##    cage, so the hive's captive card would be the same task twice, and its
##    "Descend to the Queen's Throne" leads past the cages;
##  - once the story's count is reached the cages left are a bonus, and say so;
##  - while the step is up top (the card says "Way up") the hive's "descend"
##    hints would point the other way: off the card.
func _shape_hive(c: Array, g: Dictionary) -> void:
	if int(S().ending) != 0 or heart_down():
		return
	var st = current()
	if st == null:
		return
	var at = int(S().step)
	var ri = _step_index("rescues")
	var up = str(g.get("label", "")) == "Way up"
	var deep = HiveLayout.layer_of(drone.global_position) >= 3
	var n = rescued().size()
	var i = c.size() - 1
	while i >= 0:
		var k = c[i]
		var key = str(k.key)
		if key == "hive_captive":
			if st.id == "rescues":
				c.remove_at(i)
			elif ri >= 0 and at > ri:
				k.head = "BONUS  ·  NOT NEEDED FOR THE STORY"
				k.title = "Free %s  (%d/%d home)" % [str(k.label), n, HiveLayout.CAPTIVES.size()]
				k.detail = "Optional: the story only needed %d. Shoot the glowing red lock on the cage." % Data.RESCUES_NEEDED
		elif key == "hive_down" or key == "hive_lock":
			if up or (st.id == "rescues" and deep):
				c.remove_at(i)
		i -= 1


func _detail(st: Dictionary) -> String:
	var dp = drone.global_position
	match st.id:
		"first_contact":
			var cst = _chain("marge_truth")
			var q = _quests()
			if q != null and cst.get("started", false) and q.chains.has("marge_truth"):
				var step = q.current_step("marge_truth")
				if step != null:
					return "Marv I: Rings in the Alfalfa - %s." % step.title
		"link_up":
			# The cheapest upgrade is not pocket money this early: say so,
			# and where the crystals are.
			var have = int(_inv().get("crystals", 0)) + int(_inv().get("bank", 0))
			if have < LINK_PRICE:
				return "%s  The Video Transmitter is the cheapest: %d crystals (you have %d). Side jobs around town pay, and you can hear crystals hum when you are close." % [st.detail, LINK_PRICE, have]
		"first_node":
			if dp.y < HiveLayout.CRUST_TOP:
				var n = int(_inv().get("relay_beacon", 0))
				var tail = "You carry %d." % n if n > 0 else "You have none left: Gus sells them at the shop by the home pad."
				return "%s  Down here your video only reaches about 60 m from a beacon: whenever the picture turns to snow, pause and select Drop relay beacon. %s" % [st.detail, tail]
		"deep_link":
			return "%s  Link score now: %d." % [st.detail, link_score()]
		"rescues":
			var beacons = "  Relay beacons carried: %d." % int(_inv().get("relay_beacon", 0)) if dp.y < HiveLayout.CRUST_TOP else "  It is a long way down: take plenty of relay beacons (Gus sells them)."
			var n = rescued().size()
			var where = "The pointer shows the nearest cage." if HiveLayout.layer_of(dp) >= 3 else "They are in the third layer, down through the signal locks: the pointer leads there."
			return "Free %d of the townsfolk and cows caged in the hive (freed %d/%d). Shoot the glowing lock on each cage. %s%s" % [Data.RESCUES_NEEDED, mini(n, Data.RESCUES_NEEDED), Data.RESCUES_NEEDED, where, beacons]
		"sky_relay":
			if dp.y < 300.0:
				return "Fly into the glowing fireplace portal of a log cabin, then restore the Sky City relay up there."
		"meet_glonk":
			if dp.y < 300.0:
				return "Take a log-cabin portal up to the Candy City and find Dr. Blip in Sprinkle Square."
		"research":
			return "%s  Jobs done: %d/%d." % [st.detail, jobs_done(), Data.THESIS_JOBS]
		"bigfoot":
			if not ("west_hollow" in _relays()):
				return "Harold lives west of the West Hollow relay, and your video will not reach that far without it. Restore the relay first, then follow the pointer into the woods."
		"throne_lock":
			var need = throne_need()
			var key = "  (The Glonk thesis key took one off.)" if lock_bonus(4) > 0 else "  Three Glonk research jobs would lower it by one."
			return "The Queen's throne lock wants a link score of %d (you have %d), or 2 relay beacons dropped beside it.%s" % [need, link_score(), key]
	return str(st.detail)


func _hive() -> Node:
	return get_tree().get_first_node_in_group("hive")


## A pilot down in the hive while the story's next step is on the surface
## (they dived early, or stayed to explore): the card names a place they
## cannot fly straight to, so the pointer shows the nearest shaft up instead.
func _way_up():
	var e = _hive_entrance()
	return [e[0], "Way up"] if e is Array else null


func _hive_entrance():
	var h = _hive()
	var marks = h.get("shaft_markers") if h else null
	if not (marks is Array):
		return null
	var best = null
	var best_d = INF
	for m in marks:
		var p = Vector3(m.x, m.top, m.z)
		var d = p.distance_to(drone.global_position)
		if d < best_d:
			best_d = d
			best = p
	return [best + Vector3(0, 2, 0), "Hive entrance"] if best != null else null


## Underground the hive's own goals know the way (the next signal lock down,
## the nearest captive): the story's marker takes the first of the kinds
## asked for, so the main pointer leads there and not only a small dot.
func _hive_lead(kinds: Array):
	var h = _hive()
	if h == null or not h.has_method("goal_candidates"):
		return null
	var cands = h.goal_candidates()
	for k in kinds:
		for c in cands:
			if c is Dictionary and str(c.get("key", "")) == k and c.get("target") is Vector3:
				return [c.target, str(c.get("label", "Hive"))]
	return null


## The nearest hive node still alive, for "Destroy a hive node": one on the
## pilot's own layer (or above) if there is one, so the pointer never leads
## through a signal lock that is still shut.
func _hive_node():
	var h = _hive()
	var nodes = h.get("nodes") if h else null
	if not (nodes is Dictionary):
		return null
	var dp = drone.global_position
	var layer = maxi(HiveLayout.layer_of(dp), 1)
	var best = null
	var best_d = INF
	for id in nodes:
		var n = nodes[id]
		if not is_instance_valid(n) or (h.has_method("is_node_destroyed") and h.is_node_destroyed(str(id))):
			continue
		var d = dp.distance_to(n.global_position)
		if HiveLayout.layer_of(n.global_position) > layer:
			d += 10000.0
		if d < best_d:
			best_d = d
			best = n.global_position
	return [best, "Hive node"] if best != null else null


func _tower(id: String, label: String):
	var camp = _campaign()
	var towers = camp.get("towers") if camp else null
	if towers is Dictionary and towers.has(id) and is_instance_valid(towers[id].get("node")):
		return [towers[id].node.global_position + Vector3(0, 1.5, 0), label]
	return null


func _shop():
	var shop = get_tree().get_first_node_in_group("hobby_shop")
	var at = shop.counter_position() if shop and shop.has_method("counter_position") else Vector3.ZERO
	if at == Vector3.ZERO and world.get("spawn") != null:
		at = world.spawn.global_position
	return [at, "Shop"]


func _cabin():
	var cabins = world.get_node_or_null("cabins")
	if cabins == null or not cabins.has_method("get_site_positions"):
		return null
	var best = null
	var best_d = INF
	for p in cabins.get_site_positions():
		var d = drone.global_position.distance_to(p)
		if d < best_d:
			best_d = d
			best = p
	return [best + Vector3(0, 2, 0), "Portal cabin"] if best != null else null


func _glonk_pos(id: String) -> Vector3:
	for f in CandyData.FOLK:
		if f.id == id:
			return f.pos + CITY_OFFSET + Vector3(0, 1.5, 0)
	return CITY_OFFSET


func _npc_target(id: String):
	var q = _quests()
	var npc = q.npcs.get(id) if q else null
	if npc != null and npc.ready_to_talk():
		return [npc.pos() + Vector3(0, 2, 0), q._name(id)]
	return null


## [position, label] for a step's marker, or null.
func _target(id: String):
	var dp = drone.global_position
	var under = dp.y < HiveLayout.CRUST_TOP
	match id:
		"meadow":
			return _tower("meadow_ridge", "Relay")
		"meet_marge", "first_contact":
			return _npc_target("marge")
		"link_up":
			return _way_up() if under else _shop()
		"deep_link":
			return _hive_lead(["hive_lock", "hive_down"]) if under else _shop()
		"first_node":
			return _hive_node() if under else _hive_entrance()
		"rescues":
			return _hive_lead(["hive_captive", "hive_lock", "hive_down"]) if under else _hive_entrance()
		"go_under":
			return null if under else _hive_entrance()
		"cloud_mast":
			return _tower("cloud_mast", "Cloud Mast")
		"claw_fuse", "rival_race", "chopper", "shock_gate", "darts_gate", "rival_final", "rival_duel", "paint_mast":
			return _way_up() if under else bosses.story_target(id)
		"confection", "grapple_gate":
			return bosses.story_target(id) if dp.y > 300.0 else _cabin()
		"bigfoot":
			if under:
				return _way_up()
			if not ("west_hollow" in _relays()):
				return _tower("west_hollow", "West Hollow relay")
			return bosses.story_target(id)
		"sky_relay":
			return _tower("sky_city", "Relay") if dp.y > 300.0 else _cabin()
		"meet_glonk":
			return [_glonk_pos("blip"), "Dr. Blip"] if dp.y > 300.0 else _cabin()
		"research":
			if dp.y < 300.0:
				return _cabin()
			var c = _inv().get("candy_city")
			var done = c.get("jobs") if c is Dictionary else null
			var best = null
			var best_d = INF
			for f in CandyData.FOLK:
				if f.job == "" or (done is Dictionary and done.has(f.job)):
					continue
				var p = f.pos + CITY_OFFSET + Vector3(0, 1.5, 0)
				if p.distance_to(dp) < best_d:
					best_d = p.distance_to(dp)
					best = [p, f.name]
			return best
		"throne_lock":
			if link_score() < throne_need() and not under:
				return _shop()
			return _hive_lead(["hive_lock", "hive_down"]) if under else _hive_entrance()
		"queen":
			var h = _hive()
			var heart = h.get("heart") if h else null
			if under and heart is Node3D and is_instance_valid(heart):
				return [heart.global_position, "The Queen"]
			return null if under else _hive_entrance()
	return null


# --- Hooks for other features ---------------------------------------------------------

## features/hive/hive_gates.gd: link score taken off a layer's locks. The
## Glonk thesis key (THESIS_JOBS research jobs) softens the throne lock.
func lock_bonus(layer: int) -> int:
	if drone == null or layer != 4:
		return 0
	return Data.THESIS_LOCK_BONUS if jobs_done() >= Data.THESIS_JOBS else 0


## spawner.gd: chance (0..1) that a surface night raid goes ahead.
func raid_chance() -> float:
	if not started:
		return 1.0
	if _end == "party" or _end == "credits" or _end == "beam_in":
		return 0.0
	if heart_down():
		return Data.POST_RAID_CHANCE
	# Nothing hunts a pilot who has only just taken off: night raids begin
	# once the story has shown what is landing in Marv's field, and build up
	# over the acts.
	var first = _step_index("first_contact")
	var now = int(S().step)
	if first >= 0 and now <= first:
		return 0.0
	var act = int(Data.STEPS[mini(now, Data.STEPS.size() - 1)].get("act", 4))
	return [0.3, 0.3, 0.6, 0.85, 1.0][clampi(act, 0, 4)]


## The harvester (the Mothership) keeps away until the story sends the pilot
## up after it; free to turn up again once that step has been reached.
func mothership_ok() -> bool:
	if not started:
		return true
	var at = _step_index("harvester")
	return at < 0 or int(S().step) >= at


## True while grounding the harvester is the step the pilot is on. The
## Mothership is a night-time thing, but a pilot who arrives by day, having
## followed the pointer all the way up, must not find an empty sky: for this
## one step it flies whatever the hour (world.mothership_allowed).
func mothership_now() -> bool:
	if not started or heart_down():
		return false
	var st = current()
	return st != null and str(st.id) == "harvester"



## features/quests: small talk that replaces a character's idle lines.
func idle_lines(npc_id: String) -> Array:
	if not started:
		return []
	if npc_id.begins_with("ret_"):
		return Data.RETURNEES.get(npc_id.substr(4), {}).get("lines", [])
	if int(S().ending) >= 1 or npc_id == "zeep":
		return Data.POST_IDLE.get(npc_id, [])
	return []


func get_status() -> Dictionary:
	if not started:
		return {"started": false}
	var st = current()
	return {"started": true, "step": int(S().step), "steps": Data.STEPS.size(), "act": act(),
		"step_id": st.id if st != null else "", "title": st.title if st != null else "",
		"ending": int(S().ending), "phase": _end, "post_done": S().post.size(), "post_total": Data.POST.size()}


# --- Journal ------------------------------------------------------------------------

func journal_bbcode() -> String:
	if not started:
		return ""
	var s = S()
	var cur = int(s.step)
	var L = ["[b]Story so far[/b]"]
	var cur_act = act()
	for a in range(1, Data.ACTS.size()):
		if a > cur_act:
			L.append("[color=#667077]  Act %d: ???[/color]" % a)
			continue
		L.append("[color=#ffd24d]  Act %d: %s[/color]" % [a, Data.ACTS[a]])
		var told = []
		for i in Data.STEPS.size():
			var st = Data.STEPS[i]
			if int(st.act) != a:
				continue
			if i < cur:
				told.append(str(st.past))
			elif i == cur:
				if not told.is_empty():
					L.append("[color=#c8d0d8]      %s[/color]" % " ".join(told))
					told = []
				L.append("[color=#5fe0ff]      >  Next: %s[/color]  [color=#889999]%s[/color]" % [st.title, _detail(st)])
		if not told.is_empty():
			L.append("[color=#c8d0d8]      %s[/color]" % " ".join(told))
	if int(s.ending) == 1:
		L.append("[color=#5fe0ff]  Epilogue  >  Land and hold still to ride the Glonk beam home. The fairground is waiting.[/color]")
	elif int(s.ending) == 2:
		L.append("[color=#66ff88]  Epilogue: Pilot Day.[/color] [color=#c8d0d8]The swarm apologised (wrong valley), the Glonk stayed for the county fair, and there is a statue of you at the fairground. Home from the hive so far: %d/%d.[/color]" % [rescued().size(), HiveLayout.CAPTIVES.size()])
		L.append("  [b]Post-game challenges[/b]")
		for p in Data.POST:
			if p.id in s.post:
				L.append("[color=#66ff88]  [x] %s[/color]" % p.title)
			else:
				L.append("[color=#ffd24d]  [ ] %s[/color]  [color=#889999]%s  (+%d crystals)[/color]" % [p.title, p.detail, int(p.reward)])
	L.append_array(bosses.journal_lines())
	if lock_bonus(4) > 0 and not heart_down():
		L.append("  [color=#c8d0d8]Glonk thesis key: the Queen's throne lock opens at link score %d.[/color]" % throne_need())
	return "\n".join(L)


# --- The ending ---------------------------------------------------------------------

func _begin_ending() -> void:
	var s = S()
	if int(s.ending) != 0:
		return
	s.ending = 1
	_end = "quiet"
	_end_t = 7.0   # let the hive's own "Queen is defeated" banner have its moment
	print("[story] ENDING begins")


func _fair_pos():
	var q = _quests()
	var f = q.props.get("fair") if q else null
	if f is Dictionary and f.get("placed", false) and is_instance_valid(f.get("node")):
		return f.node.global_position
	return null


func _fair_node():
	var q = _quests()
	var f = q.props.get("fair") if q else null
	if f is Dictionary and f.get("placed", false) and is_instance_valid(f.get("node")):
		return f.node
	return null


func _run_ending(delta: float) -> void:
	_end_t -= delta
	_fair_net(delta)
	match _end:
		"quiet":
			if _end_t <= 0.0:
				_say("ending_quiet", Data.ENDING.quiet)
				_end = "await"
				_still = 0.0
		"await":
			var fp = _fair_pos()
			var dp = drone.global_position
			if fp != null and Vector2(fp.x - dp.x, fp.z - dp.z).length() < PARTY_RANGE and absf(dp.y - fp.y) < 40.0:
				_start_party()
				return
			var landed = drone.has_method("touching_ground") and drone.touching_ground() and drone.linear_velocity.length() < 0.4
			if landed and _queue.is_empty() and not _busy_talking() and not drone.get("dead"):
				_still += delta
			else:
				_still = 0.0
			var ui = _ui()
			if ui:
				ui.set_prompt("story", "Glonk beam locking on. Hold still..." if _still > 0.2 else "", _still / BEAM_STILL if _still > 0.2 else -1.0)
			if _still >= BEAM_STILL:
				if ui:
					ui.set_prompt("story", "")
				_end = "beam_out"
				_end_t = 1.0
				_teleported = false
		"beam_out":
			_flash.color.a = clampf(1.0 - _end_t, 0.0, 1.0)
			if _end_t <= 0.0:
				_beam_home()
				_end = "beam_in"
				_end_t = 0.0
		"beam_in":
			# Held in the white until the ground under the fair has streamed in
			# (_end_t counts down from 0 while waiting), then a fade.
			if drone.freeze:
				# The fairground levels its ground the first time the pilot is
				# near it in a session, and the terrain's collision follows a
				# moment later: wait until the floor under the drone IS the
				# levelled one, or the drone is set down on ground that then
				# rises over it, falls through and dies at its own party.
				_level_t = _level_t + delta if _floor_ready() else 0.0
				if _end_t < -0.6 and (_level_t > 0.5 or _end_t < -10.0):
					_set_down()
					_end_t = 1.3
				return
			_flash.color.a = clampf(_end_t / 1.3, 0.0, 1.0)
			if _end_t <= 0.0:
				_flash.color.a = 0.0
				_start_party()
		"party":
			_cheer_t -= delta
			if _cheer_t <= 0.0:
				_cheer_t = 4.0
				_build_post()   # (again, if the fairground was not placed yet)
				_gather()
				var q = _quests()
				if q != null:
					for id in q.npcs:
						q.npcs[id].cheer()
			if _party_lines_done:
				_end = "credits"
				_end_t = CREDITS_TIME
				_credits.text = "\n".join(Data.CREDITS)
				_credits.visible = true
		"credits":
			var vp = get_viewport().get_visible_rect().size
			_credits.size = Vector2(vp.x * 0.5, 0)
			var h = _credits.get_minimum_size().y
			var k = 1.0 - clampf(_end_t / CREDITS_TIME, 0.0, 1.0)
			_credits.position = Vector2(vp.x * 0.25, lerpf(vp.y, -h, k))
			if _end_t <= 0.0:
				_finish_ending()


## The hive's beam, borrowed: put the drone down at the fairground (the home
## pad if the fairground is not in this world).
func _beam_home() -> void:
	var at = _fair_pos()
	if at != null:
		at += Vector3(0, 1.5, 4.0)
	elif world.get("spawn") != null:
		at = world.spawn.global_position + Vector3(0, 1.0, 0)
	else:
		return
	print("[story] beam home to ", at)
	drone.global_position = at
	drone.rotation = Vector3(0.0, PI, 0.0)   # facing the grandstand
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.set("motor_thrust", 0.0)
	drone.set("last_velocity", Vector3.ZERO)
	drone.reset_physics_interpolation()
	drone.freeze = true   # a moment for the terrain to stream in
	_teleported = true
	_level_t = 0.0


func _ray_down() -> Dictionary:
	var p = drone.global_position
	var qp = PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p + Vector3(0, -40, 0), 1)
	qp.exclude = [drone.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(qp)


func _ground_below() -> bool:
	return not _ray_down().is_empty()


## The fairground the drone was beamed to (null: the home pad instead).
func _beam_fair():
	var fp = _fair_pos()
	if fp != null and Vector2(fp.x - drone.global_position.x, fp.z - drone.global_position.z).length() < 12.0:
		return fp
	return null


## Beamed in and held: is the floor under the drone the one it will stand on?
func _floor_ready() -> bool:
	var fp = _beam_fair()
	if fp == null:
		return _ground_below()
	var q = _quests()
	var f = q.props.get("fair") if q else null
	if not (f is Dictionary) or not bool(f.get("snapped", false)):
		return false     # not levelled yet
	drone.global_position = fp + Vector3(0, 1.5, 4.0)   # (the levelling moved the fairground's height)
	var hit = _ray_down()
	return not hit.is_empty() and absf(hit.position.y - fp.y) < 0.3


func _set_down() -> void:
	var fp = _beam_fair()
	if fp != null:
		drone.global_position = fp + Vector3(0, 1.5, 4.0)
		_net_t = 15.0
		_net_at = drone.global_position
	var p = drone.global_position
	var hit = _ray_down()
	if not hit.is_empty() and p.y - hit.position.y > 0.8:
		drone.global_position = hit.position + Vector3(0, 0.3, 0)
		drone.reset_physics_interpolation()
	drone.freeze = false
	drone.set("last_velocity", drone.linear_velocity)


## A safety net for the first seconds on the fairground: if the terrain's
## collision was still changing and the drone has sunk under the levelled
## floor, put it back on top (it would fall into the hill and be lost).
func _fair_net(delta: float) -> void:
	if _net_t <= 0.0:
		return
	_net_t -= delta
	var fp = _fair_pos()
	if fp == null or drone.freeze or drone.get("dead"):
		return
	var dp = drone.global_position
	if dp.y < fp.y - 0.8 and Vector2(dp.x - _net_at.x, dp.z - _net_at.z).length() < 8.0:
		drone.global_position = Vector3(dp.x, fp.y + 0.5, dp.z)
		drone.linear_velocity = Vector3.ZERO
		drone.set("last_velocity", Vector3.ZERO)
		drone.reset_physics_interpolation()


func _start_party() -> void:
	_end = "party"
	_party_lines_done = false
	_cheer_t = 1.0
	var ui = _ui()
	if ui:
		ui.set_prompt("story", "")
	print("[story] the party starts")
	_build_post()
	_gather()
	_start_fireworks()
	_banner("PILOT DAY", "The Umpqua Valley is quiet, and everybody is home.")
	_say("ending_party", Data.ENDING.party, func(): _party_lines_done = true)


## Everybody who can walk comes to the fairground (for this session: after a
## reload they are back at their own places).
func _gather() -> void:
	var q = _quests()
	var fp = _fair_pos()
	if q == null or fp == null or _gathered:
		return
	_gathered = true
	var i = 0
	for id in ["marge", "hank", "milo", "june", "gus"]:
		var npc = q.npcs.get(id)
		if npc == null or npc.attached or not npc.placed:
			continue
		var p = fp + Vector3(-5.0 + i * 2.5, 0, -11.0 - absf(i - 2.0) * 0.6)
		npc.home = p
		npc.global_position = p
		npc.snapped = false
		i += 1


func _finish_ending() -> void:
	var s = S()
	s.ending = 2
	s["boss_base"] = mothership_kills()
	_end = ""
	_credits.visible = false
	for p in Data.POST:
		if _cond(p.cond) and not (p.id in s.post):
			s.post.append(p.id)   # done on the way here: no fuss
	_save()
	_fw_t = 20.0   # a last few rockets
	_banner("THE END", "...of the story. The valley is still yours: post-game challenges are in your journal [J].")
	print("[story] ENDING complete: post-game")


# --- Fireworks ----------------------------------------------------------------------

func _start_fireworks() -> void:
	if _fireworks == null:
		_fireworks = Node3D.new()
		_fireworks.name = "fireworks"
		add_child(_fireworks)
	_fw_t = 600.0


func _update_fireworks(delta: float) -> void:
	if _fireworks == null or _fw_t <= 0.0:
		return
	if _end == "":
		_fw_t -= delta
	if randf() > delta * 1.6:
		return
	var fp = _fair_pos()
	if fp == null:
		return
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 60
	p.lifetime = 1.6
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 5.0
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0, -4.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var mesh = SphereMesh.new()
	mesh.radius = 0.12
	mesh.height = 0.24
	mesh.radial_segments = 6
	mesh.rings = 3
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color.from_hsv(randf(), 0.75, 1.0)
	m.emission_enabled = true
	m.emission = m.albedo_color
	m.emission_energy_multiplier = 3.0
	mesh.material = m
	p.mesh = mesh
	_fireworks.add_child(p)
	p.global_position = fp + Vector3(randf_range(-26, 26), randf_range(14, 24), randf_range(-24, 20))
	get_tree().create_timer(2.5).timeout.connect(p.queue_free)


# --- People who came home -------------------------------------------------------------

## Freed captives turn up at the fairground (cows in Hank's pasture) as soon
## as they are rescued, and thank the pilot when spoken to.
func _returnees_tick() -> void:
	var q = _quests()
	if q == null or not ("extra_names" in q):
		return
	var fp = _fair_pos()
	for id in rescued():
		if _returnees.has(id):
			continue
		var cap = HiveLayout.CAPTIVES[id]
		if Data.RETURNEES.has(id) and fp != null:
			var r = Data.RETURNEES[id]
			_returnees[id] = _add_npc(q, "ret_" + id, {"name": cap.name, "sub": r.sub, "preset": cap.get("preset", "townsfolk"),
				"seed": cap.get("seed", 1), "scale": r.get("scale", 1.0)}, fp + Vector3(r.off[0], 0, r.off[1]))
		elif Data.COWS.has(id):
			_add_cow(q, id)
	if int(S().ending) == 2 and not _post_built:
		_build_post()


func _add_npc(q: Node, id: String, info: Dictionary, at: Vector3) -> Node:
	q.extra_names[id] = info.name
	var npc = QuestNPC.new()
	npc.setup(q, id, info)
	npc.home = at
	q.add_child(npc)
	q.npcs[id] = npc
	return npc


func _add_cow(q: Node, id: String) -> void:
	var h = _hive()
	var caps = h.get("captives") if h else null
	var hank = q.npcs.get("hank")
	if caps == null or not caps.has_method("_cow") or hank == null or not hank.placed:
		return
	var c = Data.COWS[id]
	var x = hank.home.x + float(c.off[0])
	var z = hank.home.z + float(c.off[1])
	var y = q.ground_y(x, z, hank.home.y)
	if is_nan(y):
		return
	var cow: Node3D = caps._cow()
	cow.name = "home_" + id
	add_child(cow)
	cow.global_position = Vector3(x, y, z)
	cow.rotation.y = 0.9 + float(c.off[0])
	var l = Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.0035
	l.font_size = 40
	l.outline_size = 8
	l.text = c.tag
	l.position.y = 2.1
	l.visibility_range_end = 14.0
	cow.add_child(l)
	_returnees[id] = cow


# --- Post-game ----------------------------------------------------------------------

func _mat(c: Color, metal := 0.0, emit := 0.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.metallic = metal
	m.roughness = 0.35 if metal > 0.0 else 0.85
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m


func _mesh(parent: Node3D, mesh: Mesh, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot
	mi.material_override = m
	parent.add_child(mi)
	return mi


func _box(parent: Node3D, size: Vector3, pos: Vector3, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b = BoxMesh.new()
	b.size = size
	return _mesh(parent, b, pos, m, rot)


func _sign(parent: Node3D, text: String, pos: Vector3, px: float, col: Color, yaw := 0.0) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.pixel_size = px
	l.font_size = 64
	l.outline_size = 14
	l.modulate = col
	l.position = pos
	l.rotation_degrees.y = yaw
	parent.add_child(l)
	return l


## The statue of the pilot, the THANK YOU banner and the Glonk embassy, on
## the fairground (children of the fairground prop, so they sit on its
## levelled ground).
func _build_post() -> void:
	if _post_built:
		return
	var fair = _fair_node()
	var q = _quests()
	if fair == null or q == null:
		return
	_post_built = true
	var root = Node3D.new()
	root.name = "pilot_day"
	fair.add_child(root)
	# --- The statue: a Tiny Whoop, twenty times life size, in bronze.
	var st = Node3D.new()
	st.name = "pilot_statue"
	st.position = Vector3(Data.STATUE_OFF[0], 0, Data.STATUE_OFF[1])
	st.rotation_degrees.y = 35.0
	root.add_child(st)
	var stone = _mat(Color(0.62, 0.6, 0.56))
	var bronze = _mat(Color(0.85, 0.62, 0.25), 0.9)
	_box(st, Vector3(2.6, 0.5, 2.6), Vector3(0, 0.25, 0), stone)
	_box(st, Vector3(1.6, 1.5, 1.6), Vector3(0, 1.25, 0), stone)
	var body = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = Vector3(1.8, 2.0, 1.8)
	shape.shape = bs
	shape.position.y = 1.0
	body.add_child(shape)
	st.add_child(body)
	var whoop = Node3D.new()
	whoop.position = Vector3(0, 2.75, 0)
	whoop.rotation_degrees = Vector3(-14, 0, 8)   # banking, mid-turn
	st.add_child(whoop)
	var post = CylinderMesh.new()
	post.top_radius = 0.05
	post.bottom_radius = 0.09
	post.height = 0.8
	_mesh(st, post, Vector3(0, 2.35, 0), bronze)
	_box(whoop, Vector3(0.5, 0.16, 0.7), Vector3.ZERO, bronze)
	var canopy = SphereMesh.new()
	canopy.radius = 0.26
	canopy.height = 0.4
	_mesh(whoop, canopy, Vector3(0, 0.14, 0.05), bronze)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var duct = TorusMesh.new()
			duct.inner_radius = 0.34
			duct.outer_radius = 0.42
			duct.rings = 16
			duct.ring_segments = 6
			_mesh(whoop, duct, Vector3(sx * 0.48, 0.0, sz * 0.48), bronze)
			_box(whoop, Vector3(0.66, 0.02, 0.07), Vector3(sx * 0.48, 0.04, sz * 0.48), bronze, Vector3(0, 45.0 * sx * sz, 0))
	var title = ""
	var qs = _inv().get("quests")
	if qs is Dictionary:
		title = str(qs.get("title", ""))
	var plaque = "THE PILOT\n%s\n\"Small. Loud. Ours.\"\nfrom the people of Sutherlin\n(and two cows)" % (title if title != "" else "Defender of the Umpqua")
	for yaw in [0.0, 180.0]:
		var l = _sign(st, plaque, Vector3(0, 1.3, 0.81 if yaw == 0.0 else -0.81), 0.0032, Color(1.0, 0.9, 0.6), yaw)
		l.font_size = 44
		l.outline_size = 8
	var glow = OmniLight3D.new()
	glow.position = Vector3(0, 3.6, 1.2)
	glow.light_color = Color(1.0, 0.85, 0.55)
	glow.light_energy = 1.2
	glow.omni_range = 7.0
	glow.shadow_enabled = false
	st.add_child(glow)
	# --- The banner.
	var bn = Node3D.new()
	bn.position = Vector3(Data.BANNER_OFF[0], 0, Data.BANNER_OFF[1])
	root.add_child(bn)
	var pole = CylinderMesh.new()
	pole.top_radius = 0.1
	pole.bottom_radius = 0.1
	pole.height = 6.0
	_mesh(bn, pole, Vector3(-6, 3, 0), _mat(Color(0.9, 0.9, 0.9)))
	_mesh(bn, pole, Vector3(6, 3, 0), _mat(Color(0.9, 0.9, 0.9)))
	_box(bn, Vector3(12.0, 1.4, 0.06), Vector3(0, 5.2, 0), _mat(Color(0.85, 0.2, 0.25)))
	_sign(bn, "THANK YOU, PILOT!", Vector3(0, 5.2, 0.05), 0.011, Color(1, 0.95, 0.7))
	_sign(bn, "PILOT DAY  ·  EVERY YEAR  ·  COWS WELCOME", Vector3(0, 5.2, -0.05), 0.0062, Color(1, 0.95, 0.7), 180.0)
	# --- The Glonk embassy: a folding table, a flag, an attaché.
	var z = Data.ZEEP
	var em = Node3D.new()
	em.position = Vector3(z.off[0], 0, z.off[1] + 1.4)
	root.add_child(em)
	_box(em, Vector3(1.8, 0.06, 0.8), Vector3(0, 0.75, 0), _mat(Color(0.95, 0.75, 0.85)))
	for lx in [-0.8, 0.8]:
		_box(em, Vector3(0.05, 0.75, 0.6), Vector3(lx, 0.375, 0), _mat(Color(0.7, 0.7, 0.75)))
	_mesh(em, pole, Vector3(1.3, 1.5, 0), _mat(Color(0.9, 0.9, 0.9))).scale = Vector3(0.4, 0.5, 0.4)
	_box(em, Vector3(0.9, 0.6, 0.03), Vector3(1.78, 2.6, 0), _mat(Color(0.45, 1.0, 0.75), 0.0, 0.6))
	_sign(em, "GLONK EMBASSY\nplease do not lick the diplomats", Vector3(0, 1.25, 0.1), 0.0035, Color(0.6, 1.0, 0.85))
	if not q.npcs.has("zeep"):
		_gumdropify(_add_npc(q, "zeep", {"name": z.name, "sub": z.sub, "preset": "alien", "seed": 14}, fair.global_position + Vector3(z.off[0], 0, z.off[1])), 14)
	print("[story] Pilot Day built at the fairground")


## The Glonk are gumdrops (features/candy_city/gumdrop.gd), not humanoids:
## swap a quest NPC's Person for one. The Gumdrop has the same small API
## (talk_for, wave, cheer), so the NPC's bubble and marker work unchanged.
func _gumdropify(npc: Node, gseed: int) -> void:
	var old = npc.get("person")
	if old == null or not is_instance_valid(old):
		return
	var g = Node3D.new()
	g.set_script(load("res://features/candy_city/gumdrop.gd"))
	g.name = "gumdrop"
	g.seed = gseed
	g.look_range = 16.0
	g.greet_range = 7.0
	npc.add_child(g)
	npc.person = g
	old.queue_free()
	npc.height = 1.25
	if npc.name_label:
		npc.name_label.position.y = npc.height + 0.55


func _post_tick() -> void:
	var s = S()
	for p in Data.POST:
		if p.id in s.post or not _cond(p.cond):
			continue
		s.post.append(p.id)
		_inv()["crystals"] = int(_inv().get("crystals", 0)) + int(p.reward)
		_save()
		print("[story] post-game challenge done: ", p.id)
		_say("post_" + p.id, p.lines, func(): _banner("POST-GAME CHALLENGE COMPLETE", "%s   +%d crystals" % [p.title, int(p.reward)]))
		return
