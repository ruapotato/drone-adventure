extends Node3D
## The boss fights that are not the Mothership or the Queen, the tools they
## hand over, and the short "use your new tool" story gates after them.
## Created by features/story/story.gd as its child (not in world.tscn).
##
##   chopper      Sky Hog One, the sheriff's helicopter, over Sutherlin
##   rival_race   Jinx, the valley's other FPV pilot: a gate race (act 1),
##   rival_duel   a duel round the Cloud Mast (act 2),
##   rival_final  a race and a fight to the Sinkhole (act 4)
##   confection   Gumbert, a self-refilling gumball machine, Candy City
##   bigfoot      Harold, west of West Hollow. Not a shooting fight.
##
## Nothing is built until the pilot is near an arena: this node only compares
## a few distances four times a second. A fight is a boss_base.gd node, added
## when the pilot reaches the arena of the current story step, or flies
## through the challenge ring that hangs there once the story has moved on
## (rematches, and bosses an old save never met).
##
## Saved in drone.inventory, one key per boss:
##   boss_chopper / boss_confection / boss_bigfoot   {beaten, best, wins}
##   boss_rival   {race: {...}, duel: {...}, final: {...}}
##   story_gates  [gate ids done]
## and the unlocks themselves (TOOLS), exactly as a shop purchase sets them.
##
## Others ask (group "bosses"):
##   is_beaten(id), gate_done(id), story_target(id), get_status()
##   goal_candidates()          features/ui/goals.gd, group "goal_source"

const Base = preload("res://features/bosses/boss_base.gd")
const Gate = preload("res://features/bosses/gates.gd")
const Squatch = preload("res://features/bosses/bigfoot/squatch_call.gd")
const Parked = preload("res://features/bosses/chopper/parked.gd")
const CandyData = preload("res://features/candy_city/candy_data.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Sfx = preload("res://features/wanted/sfx.gd")

## Unlocks: tool id -> [inventory key, name, what it does, crystals paid out
## instead when the pilot already owns it, weapon to select ("" = none)].
## Owning one is its key being in drone.inventory (as features/shop sets it).
const TOOLS := {
	"pennant": ["rival_pennant", "Jinx's Race Pennant", "A long hot-pink ribbon that streams off your tail and ripples when you fly fast. Purely for showing off.", 40, ""],
	"shock": ["shock_pulse", "Shock Pulse", "Fire: a burst that stuns everything within 14 m. Two bursts down a mini UFO.", 250, "shock_pulse"],
	"paint": ["paintball", "Paintball Launcher", "Hold fire: lobbed paintballs. Harmless, messy.", 250, "paintball"],
	"grapple": ["antigrav_grapple", "Anti-Grav Grapple", "Your claw now lifts heavy things: cows, cars, gumball machines.", 400, "claw"],
	"whistle": ["squatch_whistle", "Squatch Whistle", "Land outdoors and hold Interact: Harold throws you 340 m up. From the cloud city that reaches the mothership.", 150, ""],
	"darts": ["homing_darts", "Homing Darts", "Just fire: each dart hunts its own target, up to five at once. Unfair on purpose.", 500, "homing_darts"],
}

## The journal's hint for the next tool not yet earned.
const TEASE := {
	"pennant": "Somebody fast and pink has a spare one of these.",
	"shock": "Bolted to something with a searchlight.",
	"paint": "A certain rival's tagging gun.",
	"grapple": "Glonk heavy-lifting tech. They only lend it to people who solve heavy problems.",
	"whistle": "Something big in the western woods might answer to this.",
	"darts": "Jinx is building something. It homes.",
}

## id -> script, stage, save key (+ sub key), names, first-win crystals, gift.
const BOSSES := {
	"rival_race": {"script": "res://features/bosses/rival/rival_boss.gd", "stage": "race", "key": "boss_rival", "sub": "race",
		"name": "Jinx: the Relay Dash", "label": "Jinx", "reward": 60, "gift": "pennant", "range": 45.0},
	"chopper": {"script": "res://features/bosses/chopper/chopper_boss.gd", "stage": "", "key": "boss_chopper", "sub": "",
		"name": "Sky Hog One", "label": "Sky Hog One", "reward": 300, "gift": "shock", "range": 70.0},
	"rival_duel": {"script": "res://features/bosses/rival/rival_boss.gd", "stage": "duel", "key": "boss_rival", "sub": "duel",
		"name": "Jinx: the Cloud Mast Duel", "label": "Jinx", "reward": 200, "gift": "paint", "range": 40.0},
	"confection": {"script": "res://features/bosses/confection/confection_boss.gd", "stage": "", "key": "boss_confection", "sub": "",
		"name": "Gumbert", "label": "Gumbert", "reward": 400, "gift": "grapple", "range": 55.0},
	"bigfoot": {"script": "res://features/bosses/bigfoot/bigfoot_boss.gd", "stage": "", "key": "boss_bigfoot", "sub": "",
		"name": "Harold", "label": "Harold's Hollow", "reward": 300, "gift": "whistle", "range": 45.0},
	"rival_final": {"script": "res://features/bosses/rival/rival_boss.gd", "stage": "final", "key": "boss_rival", "sub": "final",
		"name": "Jinx: Last Lap", "label": "Jinx", "reward": 400, "gift": "darts", "range": 14.0},
}

## Story gates: id -> the tool it needs ("" = the claw everyone has), label.
const GATES := {
	"claw_fuse": {"tool": "", "label": "Booster"},
	"shock_gate": {"tool": "shock", "label": "Dead buoy"},
	"paint_mast": {"tool": "paint", "label": "Marker panel"},
	"grapple_gate": {"tool": "grapple", "label": "Gumbert"},
	"toss_gate": {"tool": "whistle", "label": ""},
	"darts_gate": {"tool": "darts", "label": "Sentry gnats"},
}
const GATES_KEY := "story_gates"
const CITY_OFFSET := Vector3(0, 450, 0)
const BIGFOOT_XZ := Vector2(-470.0, 150.0)     # between West Hollow and the Calapooya relay
const RING_SEE := 220.0
const RING_R := 3.2
const GATE_SEE := 140.0
const ARENA_LINK := 240.0      # m (before the VTX / antenna multiplier)

var story: Node = null
var world: Node = null
var drone: RigidBody3D = null
var started := false

var fight: Node3D = null       # the boss_base.gd node of the fight in progress
var fight_id := ""
var gate: Node3D = null
var gate_id := ""
var squatch: Node = null
var parked: Node3D = null
var last_result := ""          # tests: "won:<id>" / "failed:<id>:<reason>"

var _tick_t := 0.0
var _cooldown := 0.0
var _rings := {}               # boss id -> ring node
var _ring_armed := {}
var _arena_cache := {}
var _hud: CanvasLayer
var _hud_box: VBoxContainer
var _hud_label: Label
var _hud_bar: ProgressBar
var _hud_call: Label
var _pennant: Node3D = null
var _relay = null              # our entry in campaign.relays
var stat_usec := 0             # script time spent here (tests / cost report)
var stat_ticks := 0


func _ready() -> void:
	add_to_group("bosses")
	add_to_group("respawn_point")
	add_to_group("goal_source")
	story = get_parent()
	_build_hud()


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 3
	add_child(_hud)
	_hud_box = VBoxContainer.new()
	_hud_box.anchor_left = 0.5
	_hud_box.anchor_right = 0.5
	_hud_box.offset_left = -280
	_hud_box.offset_right = 280
	_hud_box.offset_top = 118       # under the HUD's toast / banner strip
	_hud_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_box.visible = false
	_hud.add_child(_hud_box)
	_hud_label = _hud_text(24, Color(1.0, 0.82, 0.3))
	_hud_bar = ProgressBar.new()
	_hud_bar.custom_minimum_size = Vector2(560, 16)
	_hud_bar.show_percentage = false
	_hud_bar.max_value = 1.0
	_hud_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill = StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.45, 0.6)
	_hud_bar.add_theme_stylebox_override("fill", fill)
	var bg = StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	_hud_bar.add_theme_stylebox_override("background", bg)
	_hud_box.add_child(_hud_bar)
	_hud_call = _hud_text(22, Color(1.0, 0.75, 0.25))


func _hud_text(size: int, col: Color) -> Label:
	var l = Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.06))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_box.add_child(l)
	return l


## Called by story.gd once the save is loaded.
func start(w: Node, d: Node) -> void:
	world = w
	drone = d
	started = true
	var inv = _inv()
	if not (inv.get(GATES_KEY) is Array):
		inv[GATES_KEY] = []
	squatch = Squatch.new()
	squatch.mgr = self
	add_child(squatch)


func _inv() -> Dictionary:
	return drone.inventory


func _ui() -> Node:
	return get_tree().get_first_node_in_group("ui_hud")


func toast(text: String, secs := 0.0) -> void:
	var ui = _ui()
	if ui:
		ui.toast(text, secs)
	else:
		print("[bosses] toast: ", text)


func banner(title: String, sub := "") -> void:
	var ui = _ui()
	if ui:
		ui.banner(title, sub)
	else:
		print("[bosses] banner: ", title, " / ", sub)


## Radio lines, through the story's queue (features/quests dialogue).
func say(lines: Array, id := "boss") -> void:
	if story != null and story.has_method("_say"):
		story._say(id, lines)


func save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


func ground_y(x: float, z: float, fallback: float) -> float:
	var g = TQ.surface_height(x, z)
	return fallback if is_nan(g) else g


# --- Saved state --------------------------------------------------------------------

func record(id: String) -> Dictionary:
	var b = BOSSES[id]
	var inv = _inv()
	if not (inv.get(b.key) is Dictionary):
		inv[b.key] = {}
	var r: Dictionary = inv[b.key]
	if b.sub != "":
		if not (r.get(b.sub) is Dictionary):
			r[b.sub] = {}
		r = r[b.sub]
	return r


func is_beaten(id: String) -> bool:
	if not started or not BOSSES.has(id):
		return false
	var b = BOSSES[id]
	var r = _inv().get(b.key)
	if b.sub != "" and r is Dictionary:
		r = r.get(b.sub)
	return r is Dictionary and bool(r.get("beaten", false))


func gate_done(id: String) -> bool:
	if not started:
		return false
	var g = _inv().get(GATES_KEY)
	return g is Array and id in g


func finish_gate(id: String) -> void:
	if gate_done(id):
		return
	_inv()[GATES_KEY].append(id)
	Sfx.play2d(self, "beep", -6.0, 1.4)
	print("[bosses] gate done: ", id)
	save()


func owns(tool: String) -> bool:
	return TOOLS.has(tool) and _inv().has(TOOLS[tool][0])


## Hands a tool over. Already owned (bought at the shop): crystals instead.
## quiet = an old save that is already past the boss: no fanfare.
func grant(tool: String, quiet := false) -> void:
	if not TOOLS.has(tool):
		return
	var t = TOOLS[tool]
	var inv = _inv()
	if inv.has(t[0]):
		if not quiet:
			inv["crystals"] = int(inv.get("crystals", 0)) + int(t[3])
			banner("YOU ALREADY OWN THE %s" % str(t[1]).to_upper(), "So here is what it is worth instead: +%d crystals." % int(t[3]))
		return
	_give(str(t[0]), str(t[4]), not quiet)
	print("[bosses] unlocked: ", t[0])
	if quiet:
		toast("%s added to your kit." % t[1], 4.0)
		return
	banner("NEW: " + str(t[1]).to_upper(), str(t[2]))


## THE one place a tool's key is set. Weapons go through the gun's own
## grant_weapon(key, select) when it exists; otherwise the key is set as a
## shop purchase sets it and the weapon is selected so the pilot tries it.
func _give(key: String, select: String, do_select: bool) -> void:
	var gun = drone.get("gun")
	var is_weapon = select != ""
	if is_weapon and gun != null and gun.has_method("grant_weapon"):
		gun.grant_weapon(key, do_select)
		if not _inv().has(key):
			_inv()[key] = true
		return
	_inv()[key] = true
	if is_weapon and do_select:
		_inv()["using"] = select


# --- Where things are ---------------------------------------------------------------

func _tower(id: String):
	var camp = world.get_node_or_null("campaign")
	var towers = camp.get("towers") if camp else null
	if towers is Dictionary and towers.has(id) and is_instance_valid(towers[id].get("node")):
		return towers[id].node.global_position
	return null


func _town_point(local: Vector3):
	var town = get_tree().get_first_node_in_group("town")
	if town == null or not town.has_method("is_layout_ready") or not town.is_layout_ready():
		return null
	return town.xform * local


func office_pos():
	return _town_point(Vector3(55.0, 0.0, -13.5))      # features/wanted/office.gd LOT_X / LOT_Z


func sinkhole():
	var h = get_tree().get_first_node_in_group("hive")
	var marks = h.get("shaft_markers") if h else null
	var spawn = world.get("spawn")
	if not (marks is Array) or spawn == null:
		return null
	var best = null
	var best_d = INF
	for m in marks:
		var p = Vector3(m.x, m.top, m.z)
		var d = p.distance_to(spawn.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


func city(p: Vector3) -> Vector3:
	return p + CITY_OFFSET


## The arena's centre (where the pointer leads and the challenge ring hangs),
## or null while the place is not known yet (town still laying out...).
func arena(id: String):
	if _arena_cache.has(id):
		return _arena_cache[id]
	var p = null
	match id:
		"rival_race":
			var t = _tower("meadow_ridge")
			p = t + Vector3(26, 7, 12) if t != null else null
		"chopper":
			var o = office_pos()
			p = o + Vector3(0, 24, 0) if o != null else null
		"rival_duel":
			var t = _tower("cloud_mast")
			p = t + Vector3(0, 9, 14) if t != null else null
		"confection":
			p = city(CandyData.ISLANDS.plaza[0]) + Vector3(0, 16, 0)
		"bigfoot":
			var xz = BIGFOOT_XZ
			var dry = TQ.dry_spot(xz, 14.0, 200.0)
			if dry is Vector2:
				xz = dry
			var g = TQ.surface_height(xz.x, xz.y)
			p = Vector3(xz.x, g + 6.0, xz.y) if not is_nan(g) else null
		"rival_final":
			var spawn = world.get("spawn")
			p = spawn.global_position + Vector3(0, 9, -22) if spawn != null else null
	if p != null:
		_arena_cache[id] = p
	return p


func gate_pos(id: String):
	match id:
		"claw_fuse":
			var t = _tower("meadow_ridge")
			return t + Vector3(0, 2, 0) if t != null else null
		"shock_gate", "darts_gate":
			var s = sinkhole()
			return s + Vector3(7, 3, 0) if s != null else null
		"paint_mast":
			var t = _tower("cloud_mast")
			return t + Vector3(0, 4, 0) if t != null else null
		"grapple_gate":
			return city(CandyData.ISLANDS.plaza[0]) + Vector3(9, 1.2, 8)
	return null


## features/story: [position, label] for a boss or gate step's marker.
func story_target(id: String):
	if not started:
		return null
	if gate != null and is_instance_valid(gate) and gate_id == id:
		return [gate.target(), gate.label()]
	var p = arena(id) if BOSSES.has(id) else gate_pos(id)
	if p == null:
		return null
	return [p, str(BOSSES[id].label if BOSSES.has(id) else GATES[id].label)]


# --- The loop -----------------------------------------------------------------------

func _busy() -> bool:
	if drone.dead or drone.get("tutorial_mode"):
		return true
	if world.get("boss_max_life") != null:
		return true           # the Mothership has the floor
	var tr = get_tree().get_first_node_in_group("training")
	if tr != null and tr.has_method("is_active") and tr.is_active():
		return true
	return str(story.get("_end")) != ""


# --- Coming back next to the fight ---------------------------------------------------
## Shot down in a boss fight, the pilot comes back near it, not at the home
## pad half a kilometre away: at the last place the drone was landed within
## reach of the arena, else on the ground a short flight from it.
var _safe_spot = null            # Vector3
var _safe_for := ""
var _respawn = null              # Vector3 handed to the drone once
var _respawn_until := 0.0

func _track_safe_spot() -> void:
	var id = fight_id if fight_id != "" else _story_step()
	if not BOSSES.has(id) or drone.dead or not bool(drone.get("landed")):
		return
	var a = arena(id)
	if a == null:
		return
	var d = drone.global_position.distance_to(a)
	if d < 260.0 and (fight_id == "" or d > 25.0):
		_safe_spot = drone.global_position + Vector3(0, 0.4, 0)
		_safe_for = id


func _set_respawn(id: String) -> void:
	_respawn = null
	if _safe_spot != null and _safe_for == id:
		_respawn = _safe_spot
	else:
		var a = arena(id)
		if a == null or world == null or world.get("spawn") == null:
			return
		var home: Vector3 = world.spawn.global_position
		var back = Vector3(home.x - a.x, 0, home.z - a.z)
		if back.length() < 1.0:
			back = Vector3(1, 0, 0)
		var p = Vector3(a.x, 0, a.z) + back.normalized() * 55.0
		var g = TQ.surface_height(p.x, p.z)
		if is_nan(g) or a.y - g > 80.0:
			# A sky arena has no ground under it. Candy City: back in the air
			# over the edge of Sprinkle Square, not on the home pad 450 m
			# below with a cabin portal to find again.
			if id != "confection":
				return
			_respawn = a + Vector3(-17.0, -6.0, 15.0)
		else:
			_respawn = Vector3(p.x, g + 10.0, p.z)      # above any roof or tree that may be there
	_respawn_until = Time.get_ticks_msec() / 1000.0 + 40.0


## drone.gd asks every node in group "respawn_point" when it respawns.
func respawn_point():
	if _respawn == null or Time.get_ticks_msec() / 1000.0 > _respawn_until:
		return null
	var p = _respawn
	_respawn = null
	toast("Back in the air near the fight. Follow your pointer when you are ready.", 4.5)
	return p


func _story_step() -> String:
	var st = story.current() if story.get("started") else null
	return str(st.id) if st != null else ""


## A boss the pilot may challenge from its ring: beaten (a rematch), or left
## behind by the story (an old save, or the post-game).
func ring_open(id: String) -> bool:
	if _story_step() == id:
		return false
	return is_beaten(id) or story.step_passed(id)


func _physics_process(delta: float) -> void:
	if not started or drone == null or not is_instance_valid(drone):
		return
	_tick_t -= delta
	if fight != null:
		_update_hud()
	if _tick_t > 0.0:
		return
	_tick_t = 0.25
	_track_safe_spot()
	var t0 = Time.get_ticks_usec()
	_slow_tick()
	stat_usec += Time.get_ticks_usec() - t0
	stat_ticks += 1


func _slow_tick() -> void:
	_cooldown = maxf(_cooldown - 0.25, 0.0)
	var dp = drone.global_position
	var step = _story_step()
	_pennant_tick()
	_parked_tick(dp)
	_relay_tick(step)
	if fight != null:
		return
	if _busy():
		return
	# Gates: built when the pilot is near the place the step points at.
	if GATES.has(step) and not gate_done(step):
		_ensure_tool(step)
		if gate == null and step != "toss_gate":
			var gp = gate_pos(step)
			if gp != null and dp.distance_to(gp) < GATE_SEE:
				_spawn_gate(step, gp)
	if gate != null and (gate_id != step or gate_done(gate_id)) and not gate.busy():
		gate.queue_free()
		gate = null
		gate_id = ""
	# The story's boss: the fight starts when the pilot arrives.
	if BOSSES.has(step) and not is_beaten(step) and _cooldown <= 0.0:
		var a = arena(step)
		# (Once the radio call that sets it up has been heard.)
		if a != null and dp.distance_to(a) < float(BOSSES[step].range) and not story.calls_pending():
			start_fight(step, false)
			return
	# Challenge rings.
	for id in BOSSES:
		var a = arena(id) if ring_open(id) else null
		var near = a != null and dp.distance_to(a) < RING_SEE
		if near and not _rings.has(id):
			_rings[id] = _build_ring(id, a)
			_ring_armed[id] = false
		elif not near and _rings.has(id):
			_rings[id].queue_free()
			_rings.erase(id)
		if near:
			var d = dp.distance_to(a)
			# Armed once the pilot has been outside it (no instant re-start
			# after a fight ends on top of the ring).
			if d > RING_R + 4.0:
				_ring_armed[id] = true
			elif d < RING_R and _ring_armed.get(id, false) and _cooldown <= 0.0:
				start_fight(id, true)
				return


## A gate can never be reached without its tool (an old save, a cheat, a
## bug): hand it over quietly.
func _ensure_tool(step: String) -> void:
	var tool = str(GATES[step].tool)
	if tool != "" and not owns(tool):
		grant(tool, true)
		save()


func _spawn_gate(id: String, at: Vector3) -> void:
	gate = Node3D.new()
	gate.set_script(Gate)
	gate.mgr = self
	gate.kind = id
	gate.drone = drone
	add_child(gate)
	gate.global_position = at
	gate.build()
	gate_id = id
	print("[bosses] gate built: ", id, " at ", at)


func _build_ring(id: String, at: Vector3) -> Node3D:
	var n = Node3D.new()
	n.name = "ring_" + id
	add_child(n)
	n.global_position = at
	var col = Color(1.0, 0.8, 0.25) if is_beaten(id) else Color(0.4, 0.9, 1.0)
	Base.torus(n, RING_R - 0.25, RING_R, Vector3.ZERO, Base.mat(col, 2.5), Vector3(90, 0, 0))
	Base.torus(n, RING_R - 0.25, RING_R, Vector3.ZERO, Base.mat(col, 2.5), Vector3(90, 90, 0))
	var r = record(id) if is_beaten(id) else {}
	var txt = "%s\n%s" % [str(BOSSES[id].name).to_upper(), "REMATCH" if is_beaten(id) else "CHALLENGE"]
	if r.get("best") != null:
		txt += "  ·  best %s" % fmt_time(float(r.best))
	var l = Base.sign3d(n, txt, Vector3(0, RING_R + 1.0, 0), 0.012, col, true)
	l.no_depth_test = true
	return n


static func fmt_time(s: float) -> String:
	return "%d:%04.1f" % [int(s) / 60, fmod(s, 60.0)]


# --- Fights -------------------------------------------------------------------------

func start_fight(id: String, as_rematch: bool) -> bool:
	if fight != null or not BOSSES.has(id):
		return false
	var a = arena(id)
	if a == null:
		return false
	var b = BOSSES[id]
	for r in _rings.values():
		r.queue_free()
	_rings.clear()
	fight = Node3D.new()
	fight.set_script(load(b.script))
	fight.mgr = self
	fight.drone = drone
	fight.world = world
	fight.id = id
	fight.stage = str(b.stage)
	fight.rematch = as_rematch
	fight.origin = a
	fight.title = str(b.name)
	add_child(fight)
	fight.global_position = a
	fight_id = id
	last_result = ""
	fight.begin()
	_relay_tick("")
	_update_hud()
	print("[bosses] fight begins: ", id, " rematch=", as_rematch)
	return true


func boss_won(b: Node) -> void:
	var id = fight_id
	var info = BOSSES[id]
	var r = record(id)
	var first = not bool(r.get("beaten", false))
	r["beaten"] = true
	r["wins"] = int(r.get("wins", 0)) + 1
	var t = snappedf(float(b.time), 0.1)
	var best = r.get("best")
	var new_best = best == null or t < float(best)
	if new_best:
		r["best"] = t
	last_result = "won:" + id
	print("[bosses] WON: %s in %.1f s (first=%s)" % [id, t, str(first)])
	if id == "chopper":
		get_tree().call_group("wanted", "clear_heat", "")
	if first:
		_inv()["crystals"] = int(_inv().get("crystals", 0)) + int(info.reward)
		banner("%s: BEATEN!" % str(info.name).to_upper(), "%s   +%d crystals" % [fmt_time(t), int(info.reward)])
		grant(str(info.gift))
	else:
		banner("%s: BEATEN AGAIN" % str(info.name).to_upper(), "%s%s" % [fmt_time(t), "   A NEW BEST!" if new_best else "   (best %s)" % fmt_time(float(r.best))])
	get_tree().call_group("achievements", "on_boss_won", id, b, first)
	save()
	_end_fight(float(b.get("outro")) if b.get("outro") != null else 6.0)


func boss_failed(_b: Node, reason: String) -> void:
	var id = fight_id
	last_result = "failed:%s:%s" % [id, reason]
	get_tree().call_group("achievements", "on_boss_failed", id)
	print("[bosses] fight lost: ", id, " (", reason, ")")
	var name = str(BOSSES[id].name)
	if reason == "left":
		toast("You left the fight. %s will be waiting: follow your pointer back." % name, 4.5)
	elif reason == "destroyed":
		_set_respawn(id)
		toast("Whoop down! %s is waiting for a rematch: follow your pointer back." % name, 4.5)
	else:
		toast(reason, 4.5)
	# (Shot down: a few seconds more to get the sticks back before it starts again.)
	_cooldown = 12.0 if reason == "destroyed" else 6.0
	_end_fight(0.0)


func _end_fight(after: float) -> void:
	var f = fight
	fight = null
	fight_id = ""
	_hud_box.visible = false
	_cooldown = maxf(_cooldown, after + 2.0)
	if not is_instance_valid(f):
		return
	if after <= 0.0:
		f.queue_free()
	else:
		get_tree().create_timer(after).timeout.connect(func():
			if is_instance_valid(f):
				f.queue_free())


func _update_hud() -> void:
	if fight == null or not is_instance_valid(fight):
		_hud_box.visible = false
		return
	_hud_box.visible = true
	var head = str(fight.bar_label) if str(fight.bar_label) != "" else str(fight.title).to_upper()
	_hud_label.text = "%s  ·  PHASE %d/%d%s" % [head, int(fight.phase), int(fight.phases), ("    " + str(fight.clock)) if str(fight.clock) != "" else ""]
	_hud_bar.value = clampf(float(fight.progress), 0.0, 1.0)
	_hud_call.text = str(fight.call)


## features/ui/goals.gd (group "goal_source").
func goal_candidates() -> Array:
	var out = []
	if not started:
		return out
	if fight != null and is_instance_valid(fight):
		var detail = str(fight.hint)      # (the attack call-out is under the boss bar)
		out.append({"tier": 50, "key": "bossfight", "head": "BOSS  ·  PHASE %d/%d" % [int(fight.phase), int(fight.phases)],
			"title": str(fight.title), "detail": detail, "target": fight.target(), "label": str(BOSSES[fight_id].label)})
		return out
	for id in _rings:
		var a = arena(id)
		if a == null:
			continue
		var beaten = is_beaten(id)
		var detail = "Fly through the ring to start."
		var r = record(id) if beaten else {}
		if r.get("best") != null:
			detail += "  Best %s." % fmt_time(float(r.best))
		out.append({"tier": 19, "key": "boss_ring", "head": "REMATCH" if beaten else "BOSS CHALLENGE", "title": str(BOSSES[id].name),
			"detail": detail, "target": a, "label": str(BOSSES[id].label)})
		break
	return out


func get_status() -> Dictionary:
	var s = {"started": started, "fight": fight_id, "gate": gate_id, "last": last_result, "beaten": [], "gates": []}
	if not started:
		return s
	for id in BOSSES:
		if is_beaten(id):
			s.beaten.append(id)
	s.gates = _inv()[GATES_KEY].duplicate()
	if fight != null and is_instance_valid(fight):
		s["phase"] = int(fight.phase)
		s["progress"] = float(fight.progress)
		s["target"] = fight.target()
	return s


## The journal's "Story so far" block: the tools, earned or still a
## silhouette, so there is always a "what do I get next?".
func journal_lines() -> Array:
	var L = []
	if not started:
		return L
	L.append("  [b]Toolbox[/b]  [color=#889999](every boss hands one over)[/color]")
	L.append("[color=#66ff88]  [x] Grabber Claw[/color]  [color=#889999]Fire to grab what you aim at, fire again to let go.[/color]")
	var teased = false
	for tool in ["pennant", "shock", "paint", "grapple", "whistle", "darts"]:
		var t = TOOLS[tool]
		if owns(tool):
			L.append("[color=#66ff88]  [x] %s[/color]  [color=#889999]%s[/color]" % [t[1], t[2]])
		elif not teased:
			teased = true
			L.append("[color=#ffd24d]  [ ] ?????[/color]  [color=#889999]%s[/color]" % TEASE[tool])
		else:
			L.append("[color=#667077]  [ ] ?????[/color]")
	var fights = []
	for id in BOSSES:
		if is_beaten(id):
			var r = record(id)
			fights.append("%s %s" % [BOSSES[id].name, fmt_time(float(r.get("best", 0.0)))])
	if not fights.is_empty():
		L.append("  [b]Bosses beaten[/b]  [color=#c8d0d8]%s[/color]  [color=#889999](fly through the ring at each arena for a rematch)[/color]" % "  ·  ".join(fights))
	return L


# --- Video link -------------------------------------------------------------------------

## A fight must never end in a video failsafe: while one is on (and while
## the story is pointing at a surface arena) the arena carries its own short
## range repeater in features/campaign's relay list. Main Street in
## particular is at the very edge of the home pad's range on a tier 1 link.
func _relay_tick(step: String) -> void:
	var id = fight_id
	if id == "" and BOSSES.has(step) and not is_beaten(step) and step != "confection":
		id = step
	var want = arena(id) if id != "" and id != "confection" else null
	var camp = world.get_node_or_null("campaign")
	var relays = camp.get("relays") if camp else null
	if not (relays is Array):
		return
	if _relay != null and (want == null or _relay.pos != want):
		# After a fight the repeater stays up until the pilot has flown out of
		# its reach: a win over Main Street must not end in a video failsafe.
		if want == null and drone.global_position.distance_to(_relay.pos) < ARENA_LINK:
			return
		relays.erase(_relay)
		_relay = null
	if _relay == null and want != null:
		_relay = {"id": "boss_arena", "name": str(BOSSES[id].name), "kind": "boss", "pos": want, "range": ARENA_LINK,
			"up_k": 1.0, "down_k": 1.0, "depth": false, "active": true, "respawn": want, "node": null, "placed": true,
			"cost": 0, "tries": 0, "tower_kind": ""}
		relays.append(_relay)


# --- Lasting consequences -----------------------------------------------------------

## Sky Hog One, out of fuel, parked beside the sheriff's office for good.
func _parked_tick(dp: Vector3) -> void:
	# Not while the beaten helicopter is still in the air: it flies itself home
	# and lands on this very spot during the outro (chopper_boss._process), and
	# a parked copy put there first is landed on top of.
	if parked != null or not is_beaten("chopper") or fight_id == "chopper" or _cooldown > 0.0:
		return
	if is_instance_valid(fight):
		return
	var o = office_pos()
	if o == null or dp.distance_to(o) > 260.0:
		return
	parked = Node3D.new()
	parked.set_script(Parked)
	parked.mgr = self
	add_child(parked)
	parked.place(o)


## Jinx's pennant: a long hot-pink ribbon off the whoop's tail. It is a little
## chain towed through the air: each link is dragged along by the one before
## it and sinks under its own weight, so it streams out behind whatever way
## the drone is really moving, hangs at a hover and lies still on the pad.
## (It used to be a sine wave on five hinges, which flapped the same whether
## or not anything was moving.)
const RIBBON_LINK := 0.028
var _ribbon: Array = []
var _ribbon_pts: Array = []
func _pennant_tick() -> void:
	if not owns("pennant"):
		return
	if _pennant == null:
		_pennant = Node3D.new()
		_pennant.name = "pennant"
		drone.add_child(_pennant)
		_pennant.position = Vector3(0, 0.02, 0.045)
		var pink = Base.mat(Color(1.0, 0.2, 0.62), 0.8)
		pink.cull_mode = BaseMaterial3D.CULL_DISABLED
		for i in 5:
			var seg = Node3D.new()
			_pennant.add_child(seg)
			seg.top_level = true
			# Each piece a touch narrower: it tapers to a point like a pennant.
			Base.box(seg, Vector3(0.0012, 0.026 - i * 0.0045, RIBBON_LINK), Vector3(0, 0, RIBBON_LINK * 0.5), pink)
			_ribbon.append(seg)
		_ribbon_pts.clear()


func _process(delta: float) -> void:
	if _ribbon.is_empty() or drone == null or not is_instance_valid(drone) or _pennant == null:
		return
	var root: Vector3 = _pennant.global_position
	var basis: Basis = drone.global_basis
	var back: Vector3 = basis.z.normalized()
	var s: float = basis.x.length()
	var link = RIBBON_LINK * s
	if _ribbon_pts.size() != _ribbon.size() + 1 or (_ribbon_pts[0] as Vector3).distance_to(root) > 2.0:
		# (first frame, or the drone was moved: a respawn, a fast travel)
		_ribbon_pts.clear()
		for i in _ribbon.size() + 1:
			_ribbon_pts.append(root + back * link * i)
	_ribbon_pts[0] = root
	var speed = clampf(drone.linear_velocity.length() / 8.0, 0.0, 1.0)
	var landed = bool(drone.get("landed"))
	var t = Time.get_ticks_msec() * 0.001
	# What it can lie on when the drone is down: level with the skids.
	var floor_y = root.y - 0.03 * s
	var side: Vector3 = basis.x.normalized()
	for i in range(1, _ribbon_pts.size()):
		var p: Vector3 = _ribbon_pts[i]
		# Its own weight (cloth sinks slowly), and a small flutter that only
		# exists in moving air and grows toward the free end.
		p.y -= 0.22 * s * delta
		p += side * sin(t * 17.0 - i * 1.3) * 0.2 * s * speed * i * delta
		if landed:
			p.y = maxf(p.y, floor_y)
		var prev: Vector3 = _ribbon_pts[i - 1]
		var d = p - prev
		if d.length() < 0.00001:
			d = back
		# Never folding back through the drone: the first link keeps a little
		# of the tail's own direction.
		if i == 1:
			d = d.normalized() + back * 0.35
		_ribbon_pts[i] = prev + d.normalized() * link
	for i in _ribbon.size():
		var a: Vector3 = _ribbon_pts[i]
		var z: Vector3 = (_ribbon_pts[i + 1] - a).normalized()
		# The ribbon's flat face stays side-on to the drone where it can.
		var x = side - z * side.dot(z)
		if x.length() < 0.05:
			x = back - z * back.dot(z)
		x = x.normalized()
		var y = z.cross(x)
		(_ribbon[i] as Node3D).global_transform = Transform3D(Basis(x, y, z).scaled(Vector3.ONE * s), a)
