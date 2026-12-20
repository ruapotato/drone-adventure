extends Node3D
## Side stories: characters, quest chains and a light story thread.
##
## Content (characters, chains, steps, lines, rewards) lives in
## quest_data.gd; this script runs it. Instance features/quests/quests.tscn
## once under the "world" node, AFTER missions (it hands Interact to the pad
## job givers' side stories first; see _input).
##
## How it plays
##  - Characters (quest_npc.gd) stand around the farm. A cyan "!" means a new
##    story, a green "?" means they are waiting to talk to you. Fly close and
##    press Interact. Kim, Doc Pell and Coach Ray are the job givers on the pad:
##    Interact talks side story when they have one, the normal job otherwise.
##  - A chain is a list of steps (talk, goto, deliver, photo, hold, land,
##    gates, collect, escort, defeat, cond; see quest_data.gd). The chain you
##    last talked about is "tracked": its step shows on the HUD and its props
##    (rings, pads, actors) exist. Talk steps and cond steps of other started
##    chains still work. [K] stops / resumes tracking, [L] cycles LED kits.
##  - Dialogue: one short line at a time, in a speech bubble over the speaker
##    (when close) and on the HUD prompt line. Interact skips to the next line.
##    Lines from far away come "over the radio".
##
## Saved in drone.inventory["quests"] (drone.save_game() on every change):
##   chains     {chain id: {"step": int, "started": bool, "done": bool,
##              "got": [collected token indices], "ready_at": unix time
##              (repeatable odd jobs), "pick": int (odd job subject), "runs": int}}
##   tracked    chain id shown on the HUD ("" = none)
##   cosmetics  LED kit ids owned;  led: the one fitted ("" = off)
##   titles     pilot titles earned;  title: the one shown
##   perks      perk ids earned (applied once per drone instance)
##   beats      story beats already heard;  announced: chains announced
##   earned     crystals paid out by side stories
##
## HUD: tracked steps go to ui.set_suggestion("quests", ...) while you travel
## and ui.set_activity("quests", ...) while you are doing them (carrying,
## timed rings, following, framing a shot). Dialogue and step progress use
## ui.set_prompt. features/ui/goals.gd asks goal_candidates() for "new story
## nearby" hints. The campaign journal (J) shows journal_bbcode() through
## the group "journal_section".
##
## STATUS - get_tree().get_first_node_in_group("quests").get_status():
##   started        bool   running in this world
##   tracked        String chain id, "" if none
##   chain_title    String
##   step, steps    int    current step index (0-based) and the chain's step count
##   step_type      String talk / goto / deliver / photo / hold / land / gates /
##                         collect / escort / defeat / cond
##   step_title     String
##   detail         String what to do right now
##   target         Vector3 or null  where to go
##   in_action      bool   carrying / timed / following / framing
##   timer          float  seconds left on a timed step, -1 if none
##   progress       float  0..1 hold / photo / gate / collect progress, -1 if none
##   dialogue       String "Speaker: line" being said, "" if none
##   available      Array  [{"id", "title", "npc", "position"}] stories ready to start
##   done, total    int    finished chains / chains (odd jobs not counted)
##   crystals_earned int
##   led, title     String fitted LED kit name, pilot title

signal step_completed(chain_id: String, step_index: int)
signal chain_completed(chain_id: String)

const HoopLook = preload("res://features/hoops/hoop_look.gd")
const Data = preload("res://features/quests/quest_data.gd")
const QuestNPC = preload("res://features/quests/quest_npc.gd")
const Props = preload("res://features/quests/quest_props.gd")
const Actor = preload("res://features/quests/quest_actor.gd")
const Target = preload("res://features/quests/quest_target.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Ground = preload("res://features/indoor/ground.gd")

const KEY := "quests"
const TALK_RANGE := 4.5
const PICKUP_RANGE := 1.2
const BUBBLE_RANGE := 45.0
const ESCORT_GRACE := 7.0
const PHOTO_CONE_DEG := 28.0
const PHOTO_MAX_SPEED := 1.8
const NEAR_HINT := 260.0
## Where things are if their feature isn't in this world (world x/z).
const FALLBACK_XZ := {
	"house": Vector2(28, 62), "barn": Vector2(30, -12), "silo": Vector2(2, -24),
	"radio_tower": Vector2(-215, -275), "crashed_ship": Vector2(375, -125),
	"meadow_ridge": Vector2(148, -91), "cabin": Vector2(170, -120),
}

## Area (half extents, m) kept clear of generated trees around each set piece.
const CLEAR_HALF := {"fairground": Vector2(33, 29), "trailer": Vector2(7, 7), "crop_circle": Vector2(19, 19),
	"oak": Vector2(5, 5), "hay_gap": Vector2(3, 3), "target_bale": Vector2(2, 2), "tripod": Vector2(1.5, 1.5)}
## Set pieces with a floor you fly over (Marv's trailer: floor 0.6 m up):
## the ground under this pad (half extents, local x/z) is levelled where the
## piece stands, blending back over LEVEL_MARGIN. Pad + margin stays clear
## of Marv (9 m off the trailer's side) and of the driveway's end (11 m).
const LEVEL_HALF := {"trailer": Vector2(3.0, 5.4)}
const LEVEL_MARGIN := 4.5
const LEVEL_TRIES := 240     # editable-ground misses (0.5 s apart) before the plain snap

var world: Node = null
var drone: Node = null
var started := false
var disabled := false
var npcs := {}
var props := {}
var chains := {}
var order: Array = []
var step_root: Node3D
var rt := {}
var rt_key := ""
var rt_retry := 0.0
var near_npc = null
## features/story: voices it adds to the cast (id -> display name), and a
## Callable(npc_id) -> Array of idle lines that replace Data.IDLE when not empty.
var extra_names := {}
var idle_provider = null
# Dialogue queue: [speaker, text] entries and Callables (run when reached).
var lines: Array = []
var line = null
var line_left := 0.0
var line_voiced := false   # the line has a recording playing (features/voice)
var _line_voice := ""      # ...and which one
var _cond_t := 0.0
var _beat_t := 2.0
var _hud_t := 0.0
var _pos_t := 0.0
var _place_t := 0.0
var _led: Node3D = null
var _led_light: OmniLight3D = null
var _led_mats: Array = []
var _canvas: CanvasLayer
var _flash: ColorRect
var _sfx: AudioStreamPlayer
var _sounds := {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("quests")
	add_to_group("journal_section")
	add_to_group("journal_provider")
	_rng.randomize()
	for c in Data.CHAINS:
		chains[c.id] = c
		order.append(c.id)
	step_root = Node3D.new()
	step_root.name = "step_props"
	add_child(step_root)
	_canvas = CanvasLayer.new()
	_canvas.layer = 5
	add_child(_canvas)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.add_child(_flash)
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = &"SFX"
	_sfx.volume_db = -6.0
	add_child(_sfx)
	_build_sounds()


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _try_start() -> void:
	if world == null:
		world = _find_world()
		if world == null:
			return
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or not (d.get("inventory") is Dictionary):
		return
	if world.get("spawn") == null:
		return
	drone = d
	if drone.get("tutorial_mode"):
		disabled = true
		return
	TQ.warm()
	_init_state()
	for id in Data.CHARACTERS:
		var info = Data.CHARACTERS[id]
		var npc = QuestNPC.new()
		npc.setup(self, id, info)
		if info.has("at"):
			npc.home = Vector3(info.at[0], world.spawn.global_position.y, info.at[1])
		add_child(npc)
		npcs[id] = npc
	for id in Data.PROPS:
		var pinfo = Data.PROPS[id]
		var node = Props.build(pinfo.kind)
		node.name = "prop_" + id
		node.rotation_degrees.y = float(pinfo.get("yaw", 0.0))
		node.visible = false
		add_child(node)
		props[id] = {"node": node, "info": pinfo, "placed": false, "snapped": false,
			"xz": Vector2(pinfo.at[0], pinfo.at[1])}
	var plane = Props.rc_plane()
	plane.name = "plane"
	plane.position = Data.PLANE_POS  # hanging off the long branch, outside the crown
	plane.rotation_degrees = Vector3(20, 35, -25)
	props.oak.node.add_child(plane)
	started = true
	_apply_perks()
	_apply_led()
	print("[quests] started: %d chains, %d characters" % [chains.size(), npcs.size()])


func _init_state() -> void:
	var inv = drone.inventory
	if not (inv.get(KEY) is Dictionary):
		inv[KEY] = {}
	var s: Dictionary = inv[KEY]
	for k in ["chains"]:
		if not (s.get(k) is Dictionary):
			s[k] = {}
	for k in ["cosmetics", "titles", "perks", "perks_off", "beats", "announced"]:
		if not (s.get(k) is Array):
			s[k] = []
	for k in ["tracked", "led", "title"]:
		s[k] = str(s.get(k, ""))
	s["earned"] = int(s.get("earned", 0))


func S() -> Dictionary:
	return drone.inventory[KEY]


func cs(id: String) -> Dictionary:
	var c: Dictionary = S().chains
	if not (c.get(id) is Dictionary):
		c[id] = {"step": 0, "started": false, "done": false, "got": []}
	var st: Dictionary = c[id]
	st["step"] = int(st.get("step", 0))
	if not (st.get("got") is Array):
		st["got"] = []
	return st


func save() -> void:
	if drone and drone.has_method("save_game"):
		drone.save_game()


# --- Conditions ------------------------------------------------------------------------

func campaign_step() -> int:
	var camp = world.get_node_or_null("campaign") if world else null
	if camp and camp.get("started") and camp.has_method("step"):
		return int(camp.step())
	return int(drone.inventory.get("campaign_step", 0))


static func _count(v) -> int:
	if v is Array or v is Dictionary:
		return v.size()
	if v is int or v is float:
		return int(v)
	return 0


func cond_met(c: Dictionary) -> bool:
	var inv = drone.inventory
	for k in c:
		match k:
			"campaign":
				if campaign_step() < int(c[k]):
					return false
			"chains":
				for id in c[k]:
					if not chain_done(id):
						return false
			"hive_nodes":
				if _count(inv.get("hive_nodes_destroyed")) < int(c[k]):
					return false
			"boss":
				if bool(inv.get("campaign_boss_defeated", false)) != bool(c[k]):
					return false
			"heart":
				if bool(inv.get("hive_heart_defeated", false)) != bool(c[k]):
					return false
			"not_chains":
				# none of these finished or under way
				for id in c[k]:
					if chain_done(id) or chain_active(id):
						return false
			"relay":
				var r = inv.get("relays_restored", [])
				if not (r is Array) or not (str(c[k]) in r):
					return false
			"story":
				# The main story (features/story) has reached this step: Marv's
				# chapters open when the story sends the pilot to him, so his
				# lines never point somewhere the story is not on yet.
				var story = get_tree().get_first_node_in_group("story")
				if story != null and story.has_method("step_reached") and not story.step_reached(str(c[k])):
					return false
			"pilot_day":
				# The story's ending is over (the party at the fair and the
				# credits): lines that look back on Pilot Day wait for it.
				var story = get_tree().get_first_node_in_group("story")
				var done = story == null or not story.get("started") or int(story.S().get("ending", 0)) >= 2
				if done != bool(c[k]):
					return false
	return true


func chain_done(id: String) -> bool:
	var st = cs(id)
	return bool(st.get("done", false)) or int(st.get("runs", 0)) > 0


func chain_active(id: String) -> bool:
	var st = cs(id)
	return bool(st.get("started", false)) and not (bool(st.get("done", false)) and not chains[id].has("repeat"))


func chain_available(id: String) -> bool:
	var c = chains[id]
	var st = cs(id)
	if st.get("started", false):
		return false
	if st.get("done", false):
		if not c.has("repeat"):
			return false
		if Time.get_unix_time_from_system() < float(st.get("ready_at", 0.0)):
			return false
	return cond_met(c.get("unlock", {}))


func current_step(id: String):
	var c = chains[id]
	var st = cs(id)
	if not st.get("started", false):
		return null
	var i = int(st.step)
	if i < 0 or i >= c.steps.size():
		return null
	return c.steps[i]


func _tour_active() -> bool:
	var ui = _ui()
	return ui != null and ui.get("tour_active") == true


# --- Target specs (see quest_data.gd) ------------------------------------------------------

func ground_y(x: float, z: float, hint := NAN) -> float:
	# Generator first (also the far answer), then a terrain-only ray (skips
	# our own props/bodies) once the spot is inside collision range.
	var g = TQ.surface_height(x, z) if TQ.available() else NAN
	if is_nan(g) and world:
		g = Ground.gen_height(world, x, z)
	if drone and Vector2(x - drone.global_position.x, z - drone.global_position.z).length() < Ground.NEAR_RANGE:
		var h = g if not is_nan(g) else hint
		var top = (h + 60.0) if not is_nan(h) else 400.0
		var bottom = (h - 60.0) if not is_nan(h) else -100.0
		var y = Ground.ray_terrain(get_world_3d().direct_space_state, x, z, top, bottom)
		if not is_nan(y):
			return y
	return g


func _ground_at(x: float, z: float, h: float):
	var y = ground_y(x, z)
	if is_nan(y):
		return null
	return Vector3(x, y + h, z)


func _off(spec: Dictionary) -> Vector3:
	var o = spec.get("off", [0.0, 0.0, 0.0])
	return Vector3(o[0], o[1], o[2]) + Vector3(0, float(spec.get("h", 0.0)), 0)


## base + the spec's offset, with the height re-resolved on the ground at the
## final x/z (generator when far, terrain ray near the drone): low offsets
## (collectibles, pickups, shards) ride the local ground, high ones are kept
## at least their height above it. Offsets straight above the base, and
## "rigid" specs (Milo's plane in the oak), stay relative to the thing.
func _reground(base: Vector3, spec: Dictionary) -> Vector3:
	var o = _off(spec)
	var p = base + o
	if spec.get("rigid", false) or Vector2(o.x, o.z).length() < 1.0:
		return p
	var g = ground_y(p.x, p.z, base.y)
	if is_nan(g):
		return p
	if o.y <= 3.0:
		return Vector3(p.x, g + o.y, p.z)
	return Vector3(p.x, maxf(p.y, g + o.y), p.z)


func _structure(id: String):
	var indoor = world.get_node_or_null("indoor")
	if indoor and indoor.get("structures") is Dictionary:
		var st = indoor.structures.get(id)
		if st is Dictionary and is_instance_valid(st.get("node")) and st.node.is_inside_tree():
			return st.node
	return null


func _landmark(id: String):
	var ex = world.get_node_or_null("exploration")
	if ex == null:
		return null
	for c in ex.find_children("*", "Node3D", true, false):
		if str(c.get("landmark_id")) == id:
			return c
	return null


var _cabin_cache = null

func _cabin(k: int):
	if _cabin_cache == null:
		var cab = world.get_node_or_null("cabins")
		if cab and cab.has_method("get_site_positions"):
			var list = cab.get_site_positions()
			if list.size() > k:
				var sp = world.spawn.global_position
				list.sort_custom(func(a, b): return Vector2(a.x - sp.x, a.z - sp.z).length() < Vector2(b.x - sp.x, b.z - sp.z).length())
				_cabin_cache = list
	if _cabin_cache != null and _cabin_cache.size() > k:
		return _cabin_cache[k]
	return null


var _river_cache := {}

func _river(x: float, z: float):
	var key = "%d,%d" % [x, z]
	if _river_cache.has(key):
		return _river_cache[key]
	if not TQ.available():
		return null
	var best = null
	var best_d = INF
	for r in range(0, 160, 4):
		for k in 16:
			var p = Vector2(x, z) + Vector2.from_angle(k * TAU / 16.0) * r
			if TQ.is_wet(p.x, p.y):
				var d = p.distance_to(Vector2(x, z))
				if d < best_d:
					best_d = d
					best = Vector3(p.x, TQ.WATER_Y, p.y)
		if best != null:
			break
	_river_cache[key] = best
	return best


## A target spec (quest_data.gd) -> world position, or null if not known yet.
func resolve(spec):
	if spec is Array:
		return _ground_at(spec[0], spec[1], 0.0)
	if not (spec is Dictionary):
		return null
	var h = float(spec.get("h", 0.0))
	if spec.has("xz"):
		return _ground_at(spec.xz[0], spec.xz[1], h)
	if spec.has("rel"):
		var sp = world.spawn.global_position
		return _ground_at(sp.x + spec.rel[0], sp.z + spec.rel[1], h)
	if spec.has("npc"):
		var npc = npcs.get(spec.npc)
		if npc == null or not npc.ready_to_talk():
			return null
		return _reground(npc.pos(), spec)
	if spec.has("structure"):
		var node = _structure(spec.structure)
		if node:
			return _reground(node.global_position, spec)
		var f = FALLBACK_XZ.get(spec.structure)
		if f != null and world.get_node_or_null("indoor") == null:
			var g = _ground_at(f.x, f.y, 0.0)
			return _reground(g, spec) if g != null else null
		return null
	if spec.has("prop"):
		var p = props.get(spec.prop)
		if p == null or not p.placed:
			return null
		return _reground(p.node.global_position, spec)
	if spec.has("landmark"):
		var lm = _landmark(spec.landmark)
		if lm:
			return lm.global_position + Vector3(0, h, 0)
		var f2 = FALLBACK_XZ.get(spec.landmark)
		return _ground_at(f2.x, f2.y, h) if f2 != null else null
	if spec.has("tower"):
		var camp = world.get_node_or_null("campaign")
		var towers = camp.get("towers") if camp else null
		if towers is Dictionary and towers.has(spec.tower) and towers[spec.tower].get("placed", false):
			return towers[spec.tower].node.global_position + Vector3(0, h, 0)
		if camp == null or not camp.get("started"):
			var f3 = FALLBACK_XZ.get(spec.tower)
			return _ground_at(f3.x, f3.y, h) if f3 != null else null
		return null
	if spec.has("cabin"):
		var c = _cabin(int(spec.cabin))
		if c != null:
			return c + Vector3(0, h, 0)
		var f4 = FALLBACK_XZ.cabin
		if world.get_node_or_null("cabins") == null or Engine.get_process_frames() > 600:
			return _ground_at(f4.x, f4.y, h)
		return null
	if spec.has("river"):
		var r = _river(float(spec.river[0]), float(spec.river[1]))
		return r + Vector3(0, h, 0) if r != null else null
	return null


# --- Main loop ----------------------------------------------------------------------------

func _process(delta: float) -> void:
	_draw_carried(delta)
	if disabled:
		return
	if not started:
		_try_start()
		return
	if not is_instance_valid(drone):
		return
	_place_t -= delta
	if _place_t <= 0.0:
		_place_t = 0.5
		_place_props()
	_update_near()
	_update_dialogue(delta)
	_cond_t -= delta
	if _cond_t <= 0.0:
		_cond_t = 0.5
		_check_conds()
		_update_marks()
	_beat_t -= delta
	if _beat_t <= 0.0:
		_beat_t = 2.0
		_check_beats()
		_announce()
	_update_led(delta)
	_hud_t -= delta
	if _hud_t <= 0.0:
		_hud_t = 0.15
		_update_hud()
	if _flash.color.a > 0.0:
		_flash.color.a = max(0.0, _flash.color.a - delta * 2.5)


func _physics_process(delta: float) -> void:
	if not started or not is_instance_valid(drone):
		return
	var id = str(S().tracked)
	if id == "" or not chains.has(id) or not chain_active(id):
		if rt_key != "":
			_clear_step()
		return
	var step = current_step(id)
	if step == null:
		return
	if not _ensure_rt(id, step, delta):
		return
	_pos_t -= delta
	if _pos_t <= 0.0:
		_pos_t = 1.0
		_refresh_positions()
	rt.t = float(rt.get("t", 0.0)) + delta
	match str(step.type):
		"goto": _run_goto(id, step, delta)
		"deliver": _run_deliver(id, step, delta)
		"photo": _run_photo(id, step, delta)
		"hold": _run_hold(id, step, delta)
		"land": _run_land(id, step, delta)
		"gates": _run_gates(id, step, delta)
		"collect": _run_collect(id, step, delta)
		"escort": _run_escort(id, step, delta)
		"defeat": _run_defeat(id, step, delta)
		"talk":
			if step.get("radio", false) and not rt.get("radio_done", false):
				rt.radio_done = true
				_play(step.lines, Callable(self, "complete_step").bind(id, int(cs(id).step)))


const HiveLayout = preload("res://features/hive/hive_layout.gd")
const FLAT_SITE_MAX_RELIEF := 1.5

## Best site within 260 m of `xz` for a footprint that gets levelled: dry,
## clear of roads, buildings and the hive shafts (levelling must never bury
## the Sinkhole or a road), and as flat as possible (least terrain relief
## from the generator, with a small preference for staying close), so the
## levelling is a small change. Null if nothing qualifies yet.
func _flat_clear_site(xz: Vector2, half: Vector2, self_id: String = "", max_r := 260.0):
	var space = get_world_3d().direct_space_state
	var reach = half.length()
	var fps = TQ.building_footprints(world).duplicate()
	# The other set pieces already standing: two big flat sites once picked
	# the same field and the crop circle was drawn over the fairground tent.
	for oid in props:
		var o = props[oid]
		if oid != self_id and o.placed:
			fps.append({"xz": o.xz, "half": CLEAR_HALF.get(str(o.info.kind), Vector2(4, 4))})
	var holes = HiveLayout.SHAFTS.values().map(func(h): return Vector2(h.x, h.z))
	holes.append(Vector2(HiveLayout.CAVE_MOUTH.x, HiveLayout.CAVE_MOUTH.z))
	var best = null
	var best_score = INF
	for r in range(0, int(max_r) + 1, 15):
		var n = 1 if r == 0 else 12
		for k in n:
			var a = k * TAU / n
			var c = xz + Vector2(cos(a), sin(a)) * r
			var ok = true
			for sh in holes:
				if c.distance_to(sh) < reach + 18.0:
					ok = false
			if not ok:
				continue
			if TQ.available() and (TQ.is_wet(c.x, c.y) or TQ.water_distance(c.x, c.y) < reach + 8.0):
				continue
			if TQ.road_distance(world, c.x, c.y, reach + 40.0) < reach + 12.0:  # + the flatten blend margin
				continue
			for f in fps:
				var fc: Vector2 = f.xz
				var fh: Vector2 = f.half
				if c.distance_to(fc) < reach + fh.length() + 12.0:
					ok = false
					break
			if not ok:
				continue
			var fh2 = Ground.footprint_heights(world, space, c, half, 0.0, 4, false)
			if fh2.is_empty():
				continue
			var score = float(fh2.max) - float(fh2.min) + r * 0.01
			if score < best_score:
				best_score = score
				best = c
		if best != null and best_score < FLAT_SITE_MAX_RELIEF:
			break  # flat enough and close: stop searching
	return best

## Levels the pad under a LEVEL_HALF set piece at the median ground height
## and sets it there. False if the ground isn't loaded or editable yet.
func _level_prop(p: Dictionary) -> bool:
	var half: Vector2 = LEVEL_HALF[str(p.info.kind)]
	var yaw = p.node.rotation.y
	var space = get_world_3d().direct_space_state
	var y0 = p.node.global_position.y
	var f = Ground.footprint_heights(world, space, p.xz, half, yaw, 4, true, y0)
	if f.is_empty():
		return false
	var y = float(f.median)
	if not Ground.flatten(world, Vector3(p.xz.x, y, p.xz.y), half, yaw, LEVEL_MARGIN, 0.0, 0.03):
		p.level_tries = int(p.get("level_tries", 0)) + 1
		return false
	p.node.global_position.y = y
	p.snapped = true
	return true


## Highest ground (physics rays) under a levelled set piece's pad, above its
## origin. NAN if the collision isn't there.
func _level_gap(p: Dictionary) -> float:
	var half: Vector2 = LEVEL_HALF[str(p.info.kind)]
	var xf: Transform3D = p.node.global_transform
	var space = get_world_3d().direct_space_state
	var worst = -INF
	for u in [-0.9, 0.0, 0.9]:
		for v in [-0.9, 0.0, 0.9]:
			var q = xf * Vector3(u * half.x, 0, v * half.y)
			var y = Ground.ray_terrain(space, q.x, q.z, xf.origin.y + 20.0, xf.origin.y - 20.0)
			if is_nan(y):
				return NAN
			worst = maxf(worst, absf(y - xf.origin.y))
	return worst


func _place_props() -> void:
	# Biggest set pieces choose their ground first, so the fairground keeps
	# its spot and the smaller pieces fit round it.
	var order = props.keys()
	order.sort_custom(func(a, b): return CLEAR_HALF.get(str(props[a].info.kind), Vector2.ZERO).length() > CLEAR_HALF.get(str(props[b].info.kind), Vector2.ZERO).length())
	for id in order:
		var p = props[id]
		var info = p.info
		var show = true
		if info.has("show_after"):
			var sa = info.show_after
			show = int(cs(sa[0]).step) >= int(sa[1]) or chain_done(sa[0])
		if not p.placed:
			var xz: Vector2 = p.xz
			if info.get("flatten", false):
				# Big set pieces that level their ground: pick a site that is
				# already nearly flat and clear of roads, buildings and hive
				# shafts, so levelling never buries a road or the Sinkhole.
				var roads = world.get_node_or_null("roads")
				if roads and roads.has_method("is_ready") and not roads.is_ready():
					continue  # wait for the road network before choosing
				var site = _flat_clear_site(xz, CLEAR_HALF.get(str(info.kind), Vector2(4, 4)), id, float(info.get("search_r", 260.0)))
				if site == null and info.has("search_r"):
					# Nothing clear close by: anywhere is better than no set piece
					# (a quest step waits for it to be placed).
					site = _flat_clear_site(xz, CLEAR_HALF.get(str(info.kind), Vector2(4, 4)), id)
				if site == null:
					continue
				xz = site
			elif TQ.available():
				var dry = TQ.dry_spot(xz, TQ.PROP_MARGIN + 4.0, 60.0)
				if dry != null:
					xz = dry
			var y = ground_y(xz.x, xz.y)
			if is_nan(y):
				continue
			p.xz = xz
			p.node.global_position = Vector3(xz.x, y, xz.y)
			p.placed = true
		elif not p.snapped and info.get("flatten", false) and Vector2(p.xz.x - drone.global_position.x, p.xz.y - drone.global_position.z).length() < Ground.NEAR_RANGE - 20.0:
			# Big flat set pieces (the crop circle): level the ground under
			# them once with the voxel tool, then sit on the levelled floor.
			var half_f: Vector2 = CLEAR_HALF.get(str(info.kind), Vector2(2, 2))
			var space_f = get_world_3d().direct_space_state
			var f = Ground.footprint_heights(world, space_f, p.xz, half_f, p.node.rotation.y, 5, true, p.node.global_position.y)
			if not f.is_empty():
				var c = Vector3(p.xz.x, f.median, p.xz.y)
				if Ground.flatten(world, c, half_f, p.node.rotation.y, 10.0, 0.0, 0.0, 20):
					p.node.global_position.y = f.median
					p.snapped = true
		elif not p.snapped and LEVEL_HALF.has(str(info.kind)) and int(p.get("level_tries", 0)) < LEVEL_TRIES \
				and Vector2(p.xz.x - drone.global_position.x, p.xz.y - drone.global_position.z).length() < Ground.NEAR_RANGE - 20.0:
			# Set pieces you fly into (Marv's trailer): level a pad under
			# them where they stand, so no hillside pokes up through the
			# floor, and sit on it. (If the ground is there but can't be
			# edited LEVEL_TRIES times: the plain snap below.)
			_level_prop(p)
		elif not p.snapped and Vector2(p.xz.x - drone.global_position.x, p.xz.y - drone.global_position.z).length() < Ground.NEAR_RANGE - 20.0:
			# Lowest of a few samples, so nothing floats on a slope.
			var space = get_world_3d().direct_space_state
			var y0 = p.node.global_position.y
			var lo = INF
			for o in [Vector2.ZERO, Vector2(1.5, 0), Vector2(-1.5, 0), Vector2(0, 1.5), Vector2(0, -1.5)]:
				var y = Ground.ray_terrain(space, p.xz.x + o.x, p.xz.y + o.y, y0 + 30.0, y0 - 30.0)
				if not is_nan(y):
					lo = min(lo, y)
			if lo < INF:
				p.node.global_position.y = lo
				p.snapped = true
		elif p.snapped and LEVEL_HALF.has(str(info.kind)) and int(p.get("level_checks", 0)) < 3 \
				and Vector2(p.xz.x - drone.global_position.x, p.xz.y - drone.global_position.z).length() < 60.0:
			# The terrain can stream in again at another LOD: check the pad a
			# few times while the drone is close, and level it again if not.
			p.level_t = float(p.get("level_t", 0.0)) - 0.5
			if p.level_t <= 0.0:
				p.level_t = 4.0
				var g = _level_gap(p)
				if not is_nan(g):
					if g > 0.3:
						_level_prop(p)
					else:
						p.level_checks = int(p.get("level_checks", 0)) + 1
		p.node.visible = show and p.placed
		# Clear the generated trees and grass off the set piece while the
		# drone is near. Instances come back when their voxel block reloads
		# (LOD changes), so repeat every few seconds, like features/cabins.
		if p.placed:
			var dd = Vector2(p.xz.x - drone.global_position.x, p.xz.y - drone.global_position.z).length()
			p.clear_t = float(p.get("clear_t", 0.0)) - 0.5
			if dd < 160.0 and p.clear_t <= 0.0:
				p.clear_t = 3.0
				var half: Vector2 = CLEAR_HALF.get(str(info.kind), Vector2(2, 2))
				var r = 6.0 if half.x > 10.0 else 3.0
				Ground.clear_instances_rect(world, p.node.global_position, half, p.node.rotation.y, r, 1.0)
	# Milo's plane sits in the oak until it is knocked loose.
	var plane = props.oak.node.get_node_or_null("plane")
	if plane:
		plane.visible = int(cs("milo_plane").step) < 2 and not chain_done("milo_plane")


func _update_near() -> void:
	var best = null
	var best_d = TALK_RANGE
	var p = drone.global_position
	for id in npcs:
		var npc = npcs[id]
		if not npc.ready_to_talk():
			continue
		var at = npc.pos()
		var d = Vector2(at.x - p.x, at.z - p.z).length()
		if d < best_d and absf(p.y - at.y - 1.0) < 4.0:
			best = npc
			best_d = d
	near_npc = best


func _check_conds() -> void:
	for id in order:
		if not chain_active(id):
			continue
		var step = current_step(id)
		if step == null:
			continue
		# "skip": a step whose moment has passed (Marv's "the heart is still
		# beating" once the Queen is gone) is passed over without its lines.
		if step.type == "cond" and cond_met(step.cond) or step.has("skip") and cond_met(step.skip) and not is_talking():
			complete_step(id, int(cs(id).step))


func _check_beats() -> void:
	if not lines.is_empty() or line != null:
		return
	for b in Data.BEATS:
		if b.id in S().beats:
			continue
		# Beats are a thread *between* Marv's chapters: they wait until the
		# chapter is finished, so a radio line about a relay never lands in
		# the middle of a step and sounds like the step was done.
		if not chain_done(b.after):
			continue
		if cond_met(b.cond):
			S().beats.append(b.id)
			save()
			_play(b.lines)
			return


## A chain whose "stale" condition has come true while it was under way is
## put down quietly: "record the hum" makes no sense once the Queen is gone.
## (Its "unlock" carries the opposite condition, so it is not offered again.)
func _drop_stale() -> void:
	for id in order:
		var c = chains[id]
		if not c.has("stale") or not chain_active(id) or not cond_met(c.stale):
			continue
		var st = cs(id)
		st.started = false
		st.step = 0
		st.got = []
		if S().tracked == id:
			S().tracked = ""
			_clear_step()
		save()
		print("[quests] chain dropped as stale: ", id)


## Tells the player when stories open up (one message, however many).
func _announce() -> void:
	_drop_stale()
	if _tour_active():
		return
	var fresh = []
	for id in order:
		var c = chains[id]
		if c.has("repeat") or id in S().announced:
			continue
		if chain_available(id):
			fresh.append(id)
	if fresh.is_empty():
		return
	for id in fresh:
		S().announced.append(id)
	save()
	if fresh.size() == 1:
		var c = chains[fresh[0]]
		_toast("New side story: %s. Talk to %s." % [c.title, _name(c.giver)], 5.0)
	else:
		_toast("New side stories! Look for the cyan ! over people around the farm.", 5.0)


func _update_marks() -> void:
	var touring = _tour_active()
	for id in npcs:
		var kind = ""
		if not touring:
			for cid in order:
				var c = chains[cid]
				if chain_active(cid):
					var st = current_step(cid)
					if st != null and st.type == "talk" and str(st.get("npc", "")) == id and not st.get("radio", false):
						kind = "?"
						break
				elif c.giver == id and chain_available(cid) and kind == "":
					kind = "!"
		npcs[id].set_mark(kind)


# --- Talking -----------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not started or not event.is_action_pressed("interact") or event.is_echo():
		return
	if get_tree().paused or _shop_open() or drone.get("dead"):
		return
	if line != null or not lines.is_empty():
		_next_line()
		get_viewport().set_input_as_handled()
		return
	if near_npc != null and talk_to(near_npc):
		get_viewport().set_input_as_handled()


func _shop_open() -> bool:
	for n in get_tree().get_nodes_in_group("shop_panel"):
		if n.get("is_open") == true:
			return true
	return false


## Interact near a character. Returns false to let the pad job givers'
## own talk (features/missions) handle it.
func talk_to(npc) -> bool:
	var nid: String = npc.id
	for id in order:
		if not chain_active(id):
			continue
		var step = current_step(id)
		if step != null and step.type == "talk" and str(step.get("npc", "")) == nid and not step.get("radio", false):
			_start_talk(id, step)
			return true
	# A parcel waiting at this character comes before a new story from them.
	# (Playtest: sent to Marv for Gus's magnet wire, the pilot was started on
	# one of Marv's own stories instead and the wire was never mentioned.)
	for id in order:
		if not chain_active(id):
			continue
		var step = current_step(id)
		if step != null and step.type == "deliver" and str(step.get("from", {}).get("npc", "")) == nid:
			_track(id)
			_play([[nid, Data.CLAW_PICKUP_LINE if step.get("claw", false) else Data.PICKUP_LINE]])
			return true
	for id in order:
		var c = chains[id]
		if c.giver == nid and chain_available(id):
			start_chain(id)
			return true
	if npc.attached:
		return false
	var idle = Data.IDLE.get(nid, [])
	if idle_provider is Callable and idle_provider.is_valid():
		var extra = idle_provider.call(nid)
		if extra is Array and not extra.is_empty():
			idle = extra
	if not idle.is_empty():
		_play([[nid, idle[_rng.randi_range(0, idle.size() - 1)]]])
	return true


func start_chain(id: String) -> void:
	var st = cs(id)
	st.started = true
	st.step = 0
	st.got = []
	if id == "june_daily":
		st.pick = _rng.randi_range(0, Data.DAILY_SUBJECTS.size() - 1)
	_track(id)
	save()
	print("[quests] chain started: ", id)
	var step = current_step(id)
	if step != null and step.type == "talk":
		_start_talk(id, step)
	elif step != null:
		_play(step.get("intro", []))


func _start_talk(id: String, step: Dictionary) -> void:
	_track(id)
	if step.get("party", false):
		_party()
	_play(step.lines, Callable(self, "complete_step").bind(id, int(cs(id).step)))


func _track(id: String) -> void:
	if S().tracked != id:
		S().tracked = id
		rt_key = ""
		_clear_step()


func _name(sid: String) -> String:
	if Data.CHARACTERS.has(sid):
		return Data.CHARACTERS[sid].name
	return Data.VOICES.get(sid, str(extra_names.get(sid, "")))


func _fmt(text: String) -> String:
	var t = str(S().title)
	text = text.replace("{title}", t if t != "" else "pilot")
	var st = cs("june_daily")
	var subj = Data.DAILY_SUBJECTS[clampi(int(st.get("pick", 0)), 0, Data.DAILY_SUBJECTS.size() - 1)][0]
	return text.replace("{subject}", subj)


## Queue lines ([speaker, text]) and optionally a Callable to run after them.
func _play(new_lines: Array, then = null) -> void:
	for l in new_lines:
		lines.append(l)
	if then is Callable:
		lines.append(then)


func _next_line() -> void:
	if line != null:
		var npc = npcs.get(line[0])
		if npc:
			npc.hush()
	if line != null and line_voiced:
		var v = _voice()
		if v:
			v.stop_priority(2)   # skipped: don't talk over the next line
	line = null
	line_left = 0.0
	line_voiced = false
	while not lines.is_empty():
		var e = lines.pop_front()
		if e is Callable:
			e.call()
			continue
		var speaker = str(e[0])
		var text = _fmt(str(e[1]))
		var radio = text.begins_with("(radio)")
		if radio:
			text = text.substr(7).strip_edges()
		var npc = npcs.get(speaker)
		var close = npc != null and npc.ready_to_talk() and npc.pos().distance_to(drone.global_position) < BUBBLE_RANGE
		if close and not radio:
			npc.say(text, 30.0)
		else:
			radio = speaker != ""
		line = [speaker, text, radio]
		line_left = clampf(1.8 + text.length() * 0.055, 2.8, 7.5)
		# Spoken (features/voice): the line stays up as a subtitle for as long
		# as its recording, then a short pause. No recording: the timing above.
		line_voiced = false
		var voice = _voice()
		if voice:
			var vp = voice.say(speaker, text, {"radio": radio, "cut": true, "alt": str(e[1]).replace("{title}", "pilot")})
			if vp != null:
				line_voiced = true
				_line_voice = voice.current_id
				line_left = voice.line_time(vp)
				if close and not radio and not voice.subtitles():
					npc.hush()
		var ui = _ui()
		if ui == null and world:
			world.message(_line_text(line))
		return


func _voice():
	return get_node_or_null("/root/Voice")


func _line_text(l) -> String:
	var who = _name(l[0])
	if who == "":
		return l[1]
	return ("%s (radio): %s" if l[2] else "%s: %s") % [who, l[1]]


func _update_dialogue(delta: float) -> void:
	if line == null:
		if not lines.is_empty():
			_next_line()
		return
	if line_voiced:
		# A spoken line ends when its recording does, then a short pause
		# (not by the clock: a slow frame must not cut a word off).
		var v = _voice()
		if v != null and v.is_speaking() and v.current_id == _line_voice:
			line_left = v.remaining() + v.GAP
			return
		line_left = minf(line_left, v.GAP if v != null else 0.6)
	line_left -= delta
	if line_left <= 0.0:
		_next_line()


func is_talking() -> bool:
	return line != null or not lines.is_empty()


# --- Steps ---------------------------------------------------------------------------------

func complete_step(id: String, index: int) -> void:
	var st = cs(id)
	var c = chains[id]
	if not st.get("started", false) or int(st.step) != index or index >= c.steps.size():
		return
	var step = c.steps[index]
	var reward = int(step.get("reward", 0))
	if reward > 0:
		pay(reward)
		_toast("%s  +%d crystals" % [step.title, reward], 3.0)
	st.step = index + 1
	st.got = []
	rt_key = ""
	_clear_step()
	if step.get("repair", false):
		full_repair(str(step.get("repair_note", "")))
	step_completed.emit(id, index)
	print("[quests] step done: %s %d/%d" % [id, index + 1, c.steps.size()])
	_play(step.get("done", []))
	if int(st.step) >= c.steps.size():
		_finish_chain(id)
	else:
		var nxt = c.steps[int(st.step)]
		_play(nxt.get("intro", []))
		if nxt.type == "cond" and cond_met(nxt.cond):
			_cond_t = 0.0
	save()


func _finish_chain(id: String) -> void:
	var c = chains[id]
	var st = cs(id)
	var rw = c.get("reward", {})
	var bits = []
	var n = int(rw.get("crystals", 0))
	if n > 0:
		pay(n)
		bits.append("+%d crystals" % n)
	if rw.has("led") and not (rw.led in S().cosmetics):
		S().cosmetics.append(rw.led)
		S().led = rw.led
		bits.append("LED kit: " + Data.COSMETICS[rw.led].name)
		_apply_led()
		_toast("New LED kit: %s. Press L or visit the shop to switch LEDs." % Data.COSMETICS[rw.led].name, 5.0)
	if rw.has("title") and not (rw.title in S().titles):
		S().titles.append(rw.title)
		S().title = rw.title
		bits.append("Title: " + rw.title)
	if rw.has("perk") and not (rw.perk in S().perks):
		S().perks.append(rw.perk)
		_apply_perks()
		bits.append(Data.PERKS[rw.perk].name + " (" + Data.PERKS[rw.perk].desc + ")")
	st.done = true
	st.runs = int(st.get("runs", 0)) + 1
	if c.has("repeat"):
		st.started = false
		st.step = 0
		st.ready_at = Time.get_unix_time_from_system() + float(c.repeat)
	if S().tracked == id:
		S().tracked = ""
	var ui = _ui()
	if ui:
		ui.banner("STORY COMPLETE" if not c.has("repeat") else "ODD JOB DONE", c.title + ("   " + "   ".join(bits) if not bits.is_empty() else ""))
	print("[quests] chain complete: ", id, " ", bits)
	chain_completed.emit(id)
	for npc_id in [c.giver]:
		if npcs.has(npc_id):
			npcs[npc_id].cheer()


func pay(n: int) -> void:
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + n
	S().earned = int(S().earned) + n


func _fail(msg: String) -> void:
	_toast(msg, 3.5)
	_sound("fail")


func _clear_step() -> void:
	_claw_let_go()
	_calm(false)
	for c in step_root.get_children():
		c.queue_free()
	rt = {}
	rt_key = ""
	var ui = _ui()
	if ui:
		ui.set_prompt("quests_step", "")


## Builds the tracked step's props once its positions are known.
func _ensure_rt(id: String, step: Dictionary, delta: float) -> bool:
	var key = "%s:%d" % [id, int(cs(id).step)]
	if key == rt_key:
		return true
	rt_retry -= delta
	if rt_retry > 0.0:
		return false
	rt_retry = 0.5
	_clear_step()
	var specs = {}
	match str(step.type):
		"goto", "photo", "hold", "land", "defeat":
			if step.has("at"):
				specs["at"] = step.at
			if step.get("pick", "") == "daily":
				specs["at"] = Data.DAILY_SUBJECTS[clampi(int(cs(id).get("pick", 0)), 0, Data.DAILY_SUBJECTS.size() - 1)][1]
		"deliver":
			specs["pick"] = step.from
			specs["drop"] = step.to
		"gates":
			for i in step.gates.size():
				specs["g%d" % i] = step.gates[i]
		"collect":
			for i in step.items.size():
				specs["c%d" % i] = step.items[i]
		"escort":
			for i in step.path.size():
				specs["p%d" % i] = step.path[i]
	for i in step.get("props", []).size():
		specs["prop%d" % i] = step.props[i].at
	var pos = {}
	for k in specs:
		var p = resolve(specs[k])
		if p == null:
			return false
		pos[k] = p
	rt = {"t": 0.0, "specs": specs, "pos": pos, "nodes": {}, "prog": 0.0}
	rt_key = key
	_build_step(id, step)
	return true


func _bind(k: String, node: Node3D, offset := Vector3.ZERO) -> void:
	step_root.add_child(node)
	node.global_position = rt.pos[k] + offset
	rt.nodes[k] = [node, offset]


func _refresh_positions() -> void:
	for k in rt.get("specs", {}):
		if k.begins_with("p") and not k.begins_with("prop"):
			continue  # escort paths are fixed once the actor starts
		var p = resolve(rt.specs[k])
		if p == null:
			continue
		rt.pos[k] = p
		if k == "pick" and str(rt.get("phase", "")) == "carry":
			continue
		if rt.nodes.has(k) and is_instance_valid(rt.nodes[k][0]):
			rt.nodes[k][0].global_position = p + rt.nodes[k][1]


func _build_step(id: String, step: Dictionary) -> void:
	for i in step.get("props", []).size():
		var pn = Props.build(step.props[i].kind)
		_bind("prop%d" % i, pn)
	match str(step.type):
		"goto":
			var at: Vector3 = rt.pos.at
			if step.has("search"):
				var r = float(step.search) * 0.5
				var a = float(hash(id + str(cs(id).step)) % 628) / 100.0
				rt.shown_off = Vector3(cos(a) * r, 0, sin(a) * r)
			else:
				rt.shown_off = Vector3.ZERO
			_bind("at", Props.beam(Color(1.0, 0.75, 0.3) if step.has("search") else Color(0.3, 1.0, 0.5)), rt.shown_off)
			if step.get("fx", "") == "bark":
				var p = AudioStreamPlayer3D.new()
				p.stream = _sounds.bark
				p.unit_size = 25.0
				p.max_distance = 220.0
				p.bus = &"SFX"
				step_root.add_child(p)
				p.global_position = at + Vector3(0, 1, 0)
				rt.bark = p
				rt.bark_t = 0.0
		"deliver":
			var item = Props.carried(str(step.get("kind", "parcel")))
			item.scale = Vector3.ONE * 1.4
			if step.get("claw", false):
				# Picked up with the grabber claw: a "grabbable" body round it
				# (features/combat/claw.gd; boss_hit.gd tells us when it is
				# grabbed and let go).
				var body = Hit.make(self, step_root, _claw_shape(), Transform3D(), "quest_item")
				body.grabbable(CLAW_ITEM_MASS)
				body.set_meta("claw_name", str(step.item))
				item.scale = Vector3.ONE * 2.6
				body.add_child(item)
				item.position = Vector3(0, -0.15, 0)
				var tag = Label3D.new()
				tag.text = "%s\ngrab me (claw)" % str(step.item).to_upper()
				tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				tag.pixel_size = 0.005
				tag.font_size = 48
				tag.outline_size = 10
				tag.modulate = Color(1.0, 0.85, 0.4)
				tag.no_depth_test = true
				tag.visibility_range_end = 40.0
				tag.position.y = 0.6
				body.add_child(tag)
				rt.tag = tag
				item = body
				rt.claw = true
				rt.held = false
				rt.vel = Vector3.ZERO
				rt.resting = true
				rt.away = 0.0
				rt.hint_t = 1.0
				rt.limit = 0.0             # (no clock, no bumps: the card reads these)
				rt.hits = 0
				rt.ct = 0.0
			rt.pick_off = Vector3(1.8, 0.6, 0.0) if rt.get("claw", false) else Vector3(0.9, 1.0, 0.0)
			_bind("pick", item, rt.pick_off)
			rt.item = item
			var hook = Props.ring(0.32, Color(0.3, 1.0, 0.4))
			hook.rotation_degrees = Vector3(90, 0, 0)
			item.add_child(hook)
			hook.position.y = 0.32
			rt.hook = hook
			var drop = Props.pad(float(step.get("radius", 3.0)) * 0.6, Color(0.25, 1.0, 0.45))
			drop.add_child(Props.beam(Color(0.3, 1.0, 0.5)))
			var drop_off = Vector3(1.6, 0.05, 0.6) if step.to.has("npc") else Vector3(0, 0.05, 0)
			_bind("drop", drop, drop_off)
			rt.drop_off = drop_off
			rt.phase = "pickup"
		"photo":
			if step.get("at") is Dictionary and step.at.has("actor_spawn"):
				var elk = Props.elk()
				_bind("at", elk, Vector3(0, -float(step.at.get("h", 0.0)), 0))
				elk.rotation.y = 1.4
				rt.subject = elk
		"hold":
			if step.has("at"):
				if step.get("box", false):
					_bind("at", Props.box_zone(float(step.radius), Color(0.3, 0.6, 1.0)))
				else:
					var b = Props.ring(float(step.get("radius", 1.0)), Color(0.4, 0.9, 1.0))
					_bind("at", b)
					b.rotation_degrees = Vector3(90, 0, 0)
		"land":
			var pd = Props.ring(float(step.radius) + 0.15, Color(1.0, 0.85, 0.3))
			_bind("at", pd, Vector3(0, 0.05, 0))
			pd.rotation_degrees = Vector3.ZERO
			pd.get_node("torus").rotation_degrees = Vector3.ZERO
		"gates":
			_calm(true)
			rt.i = 0
			rt.running = false
			rt.rings = []
			var r0 = float(step.get("radius", 2.0))
			for i in step.gates.size():
				var r = float(step.gates[i].get("radius", r0)) if step.gates[i] is Dictionary else r0
				var ring = Props.ring(r, Color(1, 1, 1))
				_bind("g%d" % i, ring)
				rt.rings.append([ring, r])
			_orient_rings(step)
			_color_rings()
		"collect":
			rt.tokens = []
			var kind = "motor" if id == "gus_workbench" else ("shard" if id == "marge_truth" else "part")
			for i in step.items.size():
				var tk = Props.token(kind)
				_bind("c%d" % i, tk)
				tk.visible = not (i in cs(id).got)
				rt.tokens.append(tk)
		"escort":
			var pts = []
			for i in step.path.size():
				pts.append(rt.pos["p%d" % i])
			var hh = step.get("h", [0.0, 0.0])
			var a = Actor.new()
			a.setup(self, str(step.actor), pts, float(step.speed), Vector2(hh[0], hh[1]), bool(step.get("wait", false)), float(step.leash))
			step_root.add_child(a)
			rt.actor = a
			rt.out = 0.0
		"defeat":
			var tgt = Target.new()
			tgt.setup(rt.pos.at, float(step.get("life", 6.0)), float(step.get("radius", 6.0)))
			step_root.add_child(tgt)
			rt.target = tgt


func _orient_rings(step: Dictionary) -> void:
	var n = rt.rings.size()
	for i in n:
		var ring: Node3D = rt.rings[i][0]
		var a: Vector3 = rt.pos["g%d" % i]
		var nxt: Vector3 = rt.pos["g%d" % min(i + 1, n - 1)] if i < n - 1 else a + (a - rt.pos["g%d" % max(i - 1, 0)])
		var prv: Vector3 = rt.pos["g%d" % max(i - 1, 0)] if i > 0 else a - (nxt - a)
		var dir = (nxt - prv)
		dir.y = 0.0
		if dir.length() > 0.01:
			ring.rotation.y = atan2(dir.x, dir.z)


## The look every hoop course shares (features/hoops/hoop_look.gd). (Gus's
## motor test used its own gold / white / grey and read differently.)
func _color_rings() -> void:
	var rings = []
	for r in rt.rings:
		rings.append(r[0])
	HoopLook.paint(rings, int(rt.i))


func drone_dist(p: Vector3) -> float:
	return drone.global_position.distance_to(p)


func _hdist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _drone_lost() -> bool:
	if drone.get("dead"):
		return true
	var camp = world.get_node_or_null("campaign")
	return camp != null and int(camp.get("fs_state") if camp.get("fs_state") != null else 0) != 0


func _run_goto(id: String, step: Dictionary, delta: float) -> void:
	var at: Vector3 = rt.pos.at
	if rt.has("bark"):
		rt.bark_t -= delta
		if rt.bark_t <= 0.0:
			rt.bark_t = randf_range(2.5, 4.0)
			rt.bark.pitch_scale = randf_range(0.9, 1.15)
			rt.bark.play()
	if step.get("fx", "") == "tracks" and not rt.get("tracks", false) and drone_dist(at) < 30.0:
		rt.tracks = true
		_spawn_tracks(at)
	if _hdist(drone.global_position, at) < float(step.get("radius", 6.0)) and absf(drone.global_position.y - at.y) < 25.0:
		complete_step(id, int(cs(id).step))


func _spawn_tracks(at: Vector3) -> void:
	var dir = Vector2.from_angle(randf() * TAU)
	for k in 14:
		var p2 = Vector2(at.x, at.z) + dir * (k * 0.7 - 5.0) + dir.orthogonal() * (0.12 if k % 2 == 0 else -0.12)
		var y = ground_y(p2.x, p2.y, at.y)
		if is_nan(y):
			continue
		var m = Props.pad(0.07, Color(0.2, 0.13, 0.07))
		step_root.add_child(m)
		m.global_position = Vector3(p2.x, y + 0.02, p2.y)


func _run_deliver(id: String, step: Dictionary, delta: float) -> void:
	var item: Node3D = rt.item
	var drop: Vector3 = rt.pos.drop + rt.drop_off
	if rt.get("claw", false):
		_run_claw_deliver(id, step, delta, item, drop)
		return
	match str(rt.phase):
		"pickup":
			item.global_position = rt.pos.pick + Vector3(0.9, 1.0 + sin(rt.t * 2.0) * 0.05, 0.0)
			rt.hook.visible = true
			if drone.global_position.distance_to(item.global_position + Vector3(0, 0.3, 0)) < PICKUP_RANGE and not _drone_lost():
				rt.phase = "carry"
				rt.ct = 0.0
				rt.hits = 0
				rt.cool = 0.5
				rt.last_v = drone.linear_velocity
				rt.hold = 0.0
				rt.hook.visible = false
				var tl = step.get("time", 0)
				if str(tl) == "auto":
					rt.limit = _hdist(item.global_position, drop) / 5.0 + 30.0
				else:
					rt.limit = float(tl)
				_sound("pickup")
				var msg = "Got the %s." % str(step.item).to_lower()
				if step.has("fragile"):
					msg += " Fly smooth!"
				if float(rt.limit) > 0.0:
					msg += " %d seconds!" % int(rt.limit)
				_toast(msg, 2.5)
		"carry":
			# (Drawn in _draw_carried, every frame, from the interpolated drone.)
			rt.ct += delta
			var v: Vector3 = drone.linear_velocity
			var dv = (v - rt.last_v).length()
			rt.last_v = v
			rt.cool -= delta
			if step.has("fragile") and dv > float(step.get("bump", 3.0)) and rt.cool <= 0.0:
				rt.cool = 0.5
				rt.hits += 1
				if rt.hits > int(step.fragile):
					_reset_delivery("The %s didn't survive that. Back to pickup!" % str(step.item).to_lower())
					return
				_toast("Careful! The %s took a knock (%d/%d)." % [str(step.item).to_lower(), rt.hits, int(step.fragile)], 2.5)
				_sound("bump")
			if _drone_lost():
				_reset_delivery("You lost the %s. It's back at the pickup." % str(step.item).to_lower())
				return
			if float(rt.limit) > 0.0 and rt.ct > float(rt.limit):
				_reset_delivery("Too late! Try again from the pickup.")
				return
			var dy = drone.global_position.y - drop.y
			if _hdist(drone.global_position, drop) < float(step.get("radius", 3.0)) and dy < 3.5 and dy > -1.0:
				rt.hold += delta
				if rt.hold > 0.5:
					item.visible = false
					_sound("done")
					complete_step(id, int(cs(id).step))
			else:
				rt.hold = 0.0


## A free, full service: every prop like new and the cell charged
## ("repair": true on a step; Gus does it before the new motors' test).
func full_repair(note := "") -> void:
	var pd = get_tree().get_first_node_in_group("prop_damage")
	if pd != null and pd.has_method("repair_all"):
		pd.repair_all()
	if drone != null and "power_cell" in drone and "max_power_cell" in drone:
		drone.power_cell = drone.max_power_cell
	if note != "":
		_toast(note, 4.0)


# --- Deliveries by grabber claw ("claw": true) -------------------------------------------

const Hit = preload("res://features/bosses/boss_hit.gd")
const CLAW_ITEM_MASS := 0.2      # kg: well inside the plain claw's 0.6
const CLAW_LOOSE_TIME := 60.0    # seconds dropped short of the pad before it goes home
var _claw_shape_res: SphereShape3D = null


func _claw_shape() -> SphereShape3D:
	if _claw_shape_res == null:
		_claw_shape_res = SphereShape3D.new()
		_claw_shape_res.radius = 0.45
	return _claw_shape_res


func _claw_holding(item) -> bool:
	return item != null and is_instance_valid(item) and drone != null \
		and drone.has_meta("claw_holding") and drone.get_meta("claw_holding") == item


## boss_hit.gd: the claw latched on / let go of the item.
func on_part_grabbed(part, _drone) -> void:
	if not (rt is Dictionary) or rt.get("item") != part:
		return
	rt.held = true
	if str(rt.phase) == "pickup":
		rt.phase = "carry"
		rt.ct = 0.0
		rt.hook.visible = false
		if rt.has("tag"):
			rt.tag.visible = false
		var id = str(S().tracked)
		var step = current_step(id) if chains.has(id) else null
		_sound("pickup")
		_toast(preload("res://features/frontend/prompts.gd").fmt("Got the %s. Carry it to the green pad and press [fire] to let go." % (str(step.item).to_lower() if step is Dictionary else "item")), 3.5)


func on_part_released(part, _drone, velocity: Vector3) -> void:
	if not (rt is Dictionary) or rt.get("item") != part:
		return
	rt.held = false
	rt.vel = velocity
	rt.resting = false
	rt.away = 0.0


## Let go of the step's item if the claw has it (the step is ending).
func _claw_let_go() -> void:
	if not (rt is Dictionary) or not rt.get("claw", false):
		return
	if _claw_holding(rt.get("item")):
		var g = drone.get("gun")
		if g != null and g.get("claw") != null:
			g.claw.release()


func _claw_home(msg := "") -> void:
	_claw_let_go()
	rt.phase = "pickup"
	rt.held = false
	rt.resting = true
	rt.vel = Vector3.ZERO
	rt.hook.visible = true
	if rt.has("tag"):
		rt.tag.visible = true
	if msg != "":
		_fail(msg)


func _run_claw_deliver(id: String, step: Dictionary, delta: float, item: Node3D, drop: Vector3) -> void:
	var held = _claw_holding(item)
	if str(rt.phase) == "pickup":
		item.global_position = rt.pos.pick + rt.pick_off + Vector3(0.0, sin(rt.t * 2.0) * 0.05, 0.0)
		# Nobody may have shown the pilot the claw yet: say how, with the
		# real buttons, while they are near it with another tool out.
		rt.hint_t = float(rt.hint_t) - delta
		if rt.hint_t <= 0.0 and drone.global_position.distance_to(item.global_position) < 25.0 \
				and str(drone.inventory.get("using", "gun")) != "claw":
			rt.hint_t = 8.0
			_toast(preload("res://features/frontend/prompts.gd").fmt(
				"Pick the %s up with the Grabber Claw: change tool with [weapon_next] until it says Grabber Claw, aim at it and press [fire]." % str(step.item).to_lower()), 5.0)
		return
	# Carried, or let go somewhere.
	if held:
		rt.away = 0.0
		if _drone_lost():
			_claw_home("You lost the %s. It's back at the pickup." % str(step.item).to_lower())
		return
	if not bool(rt.resting):
		rt.vel = Vector3(rt.vel) + Vector3(0, -9.8 * delta, 0)
		item.global_position += Vector3(rt.vel) * delta
		var q = PhysicsRayQueryParameters3D.create(item.global_position + Vector3(0, 0.5, 0), item.global_position + Vector3(0, -60, 0), 1)
		q.exclude = [drone.get_rid()]
		var hit = get_world_3d().direct_space_state.intersect_ray(q)
		var floor_y = hit.position.y if not hit.is_empty() else -INF
		if item.global_position.y <= floor_y + 0.2:
			item.global_position.y = floor_y + 0.2
			rt.vel = Vector3.ZERO
			rt.resting = true
		elif item.global_position.y < drop.y - 80.0:
			_claw_home("The %s fell a long way. It's back at the pickup." % str(step.item).to_lower())
			return
	var dy = item.global_position.y - drop.y
	if _hdist(item.global_position, drop) < float(step.get("radius", 3.0)) and dy < 3.5 and dy > -1.5:
		item.visible = false
		_sound("done")
		complete_step(id, int(cs(id).step))
		return
	rt.away = float(rt.away) + delta
	if float(rt.away) > CLAW_LOOSE_TIME:
		_claw_home("The %s is back at the pickup." % str(step.item).to_lower())


## The carried item is drawn here, every frame, from the drone's
## interpolated transform. Placing it on the physics tick from the drone's
## physics position made it jitter (the drone is drawn interpolated).
## A little lag gives it a hanging, swinging feel.
var _carry_vis := Vector3.ZERO
func _draw_carried(delta: float) -> void:
	if not (rt is Dictionary) or str(rt.get("phase", "")) != "carry" or rt.get("claw", false):
		return
	var item = rt.get("item")
	if not is_instance_valid(item) or not item.visible or drone == null:
		return
	var target = drone.get_global_transform_interpolated().origin + Vector3(0, -0.2, 0)
	if _carry_vis == Vector3.ZERO or _carry_vis.distance_to(target) > 3.0:
		_carry_vis = target
	_carry_vis = _carry_vis.lerp(target, 1.0 - exp(-delta * 18.0))
	item.global_position = _carry_vis
	item.rotation.y = drone.rotation.y

func _reset_delivery(msg: String) -> void:
	rt.phase = "pickup"
	rt.item.visible = true
	_fail(msg)


func _photo_light_ok(when: String) -> bool:
	var dl = float(world.get("daylight")) if world.get("daylight") != null else 1.0
	var tw = float(world.get("twilight")) if world.get("twilight") != null else 0.0
	match when:
		"golden":
			return tw > 0.3
		"night":
			return dl < 0.3
		"day":
			return dl > 0.6
	return true


func _camera() -> Camera3D:
	var cam = drone.get_node_or_null("Camera3D")
	if cam is Camera3D and cam.current:
		return cam
	var v = get_viewport().get_camera_3d()
	return v if v else cam


func _run_photo(id: String, step: Dictionary, delta: float) -> void:
	var at: Vector3 = rt.pos.at
	var p = drone.global_position
	var d = p.distance_to(at)
	var dist = step.get("dist", [8.0, 40.0])
	var why = ""
	var spook = float(step.get("spook", 0.0))
	if spook > 0.0 and d < spook and rt.has("subject") and step.get("at") is Dictionary:
		# Too close to the elk: she trots off a few metres.
		var away = Vector3(at.x - p.x, 0, at.z - p.z).normalized() * 8.0
		rt.specs.at = {"xz": [at.x + away.x, at.z + away.z], "h": float(step.at.get("h", 0.0))}
		var np = resolve(rt.specs.at)
		if np != null:
			rt.pos.at = np
			rt.subject.global_position = np - Vector3(0, float(step.at.get("h", 0.0)), 0)
			rt.subject.rotation.y = atan2(away.x, away.z)
		rt.prog = 0.0
		_toast("Too close! She's skittish. Back off a bit.", 2.5)
		return
	var cam = _camera()
	var ang = 180.0
	if cam:
		var fwd = -cam.global_transform.basis.z
		ang = rad_to_deg(fwd.angle_to((at - cam.global_position).normalized()))
	if d < float(dist[0]):
		why = "Too close (%d m). Back off to %d m." % [int(d), int(dist[0])]
	elif d > float(dist[1]):
		why = "Get closer: %d m (need %d m)." % [int(d), int(dist[1])]
	elif step.has("above") and p.y - at.y < float(step.above):
		why = "Climb higher: %d m above it, need %d m." % [int(p.y - at.y), int(step.above)]
	elif not _photo_light_ok(str(step.get("when", ""))):
		why = {"golden": "Wait for golden hour: the low sun at dawn or dusk.", "night": "Wait for nightfall.", "day": "Wait for daylight."}.get(str(step.when), "")
	elif ang > PHOTO_CONE_DEG:
		why = "Point the camera at it."
	elif drone.linear_velocity.length() > PHOTO_MAX_SPEED:
		why = "Hold steady..."
	if why == "":
		rt.prog = min(float(step.get("seconds", 3.0)), float(rt.prog) + delta)
	else:
		rt.prog = max(0.0, float(rt.prog) - delta * 0.6)
	rt.why = why
	var need = float(step.get("seconds", 3.0))
	var ui = _ui()
	if ui:
		if d < float(dist[1]) * 1.6:
			ui.set_prompt("quests_step", ("Framing: " + step.title) if why == "" else why, rt.prog / need)
		else:
			ui.set_prompt("quests_step", "")
	if rt.prog >= need:
		_flash.color.a = 0.85
		_sound("shutter")
		complete_step(id, int(cs(id).step))


func _run_hold(id: String, step: Dictionary, delta: float) -> void:
	var p = drone.global_position
	var ok = drone.linear_velocity.length() < float(step.get("max_speed", 2.0))
	var near = false
	if step.has("below_y"):
		near = p.y < float(step.below_y)
		rt.why = "" if near else "Dive below %d m deep (now %d m)." % [int(step.below_y), int(p.y)]
	else:
		var d = p.distance_to(rt.pos.at)
		near = d < float(step.get("radius", 1.0))
		rt.why = "" if near else "%d m away." % int(d)
	if near and not ok:
		rt.why = "Slow down. Hold it steady."
	if near and ok and not _drone_lost():
		rt.prog = float(rt.prog) + delta
	else:
		rt.prog = max(0.0, float(rt.prog) - delta * 0.5)
	var need = float(step.get("seconds", 3.0))
	var ui = _ui()
	if ui:
		if near or float(rt.prog) > 0.0:
			ui.set_prompt("quests_step", step.title + ("" if rt.why == "" else "  -  " + rt.why), rt.prog / need)
		else:
			ui.set_prompt("quests_step", "")
	if rt.prog >= need:
		_sound("done")
		if step.get("fx", "") == "plane":
			_drop_plane()
		complete_step(id, int(cs(id).step))


func _drop_plane() -> void:
	var plane = props.oak.node.get_node_or_null("plane")
	if plane == null:
		return
	var fall = Props.rc_plane()
	step_root.add_child(fall)
	fall.global_transform = plane.global_transform
	plane.visible = false
	var tw = create_tween()
	var land = props.oak.node.global_position + Vector3(4.0, 0.0, 1.0)
	var gy = ground_y(land.x, land.z, land.y)
	land.y = (gy if not is_nan(gy) else land.y) + 0.2
	tw.tween_property(fall, "global_position", land, 1.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(fall, "rotation", Vector3(1.2, 4.0, 2.4), 1.4)
	tw.tween_callback(fall.queue_free)


func _run_land(id: String, step: Dictionary, delta: float) -> void:
	var p = drone.global_position
	var at: Vector3 = rt.pos.at
	var on = drone.has_method("touching_ground") and drone.touching_ground()
	if on and _hdist(p, at) < float(step.get("radius", 0.5)) and absf(p.y - at.y) < 0.5 and drone.linear_velocity.length() < 0.7:
		rt.prog = float(rt.prog) + delta
	else:
		rt.prog = 0.0
	var ui = _ui()
	if ui:
		if _hdist(p, at) < 3.0:
			ui.set_prompt("quests_step", "Settle on the target..." if float(rt.prog) > 0.0 else "Touch down dead centre.", float(rt.prog))
		else:
			ui.set_prompt("quests_step", "")
	if rt.prog >= 1.0:
		_sound("done")
		complete_step(id, int(cs(id).step))


func _run_gates(id: String, step: Dictionary, delta: float) -> void:
	var i = int(rt.i)
	if i >= rt.rings.size():
		return
	var g: Vector3 = rt.pos["g%d" % i]
	var r = float(rt.rings[i][1])
	if rt.running:
		rt.gt = float(rt.gt) + delta
		if rt.gt > float(step.time) or _drone_lost():
			rt.i = 0
			rt.running = false
			_color_rings()
			_fail("Out of time! Back to the first ring." if not _drone_lost() else "Crashed out. Back to the first ring.")
			return
	if drone.global_position.distance_to(g) < r * 1.05:
		if i == 0:
			rt.running = true
			rt.gt = 0.0
		rt.i = i + 1
		_sound("ring")
		_color_rings()
		if int(rt.i) >= rt.rings.size():
			_sound("done")
			_toast("%s: %.1f s (limit %d s)" % [step.title, float(rt.gt), int(step.time)], 3.0)
			if id == "ray_academy" and step.title.begins_with("Douglas"):
				_fair_cheer()
			complete_step(id, int(cs(id).step))


func _run_collect(id: String, step: Dictionary, _delta: float) -> void:
	var got: Array = cs(id).got
	for i in rt.tokens.size():
		var tk: Node3D = rt.tokens[i]
		if i in got:
			continue
		tk.rotation.y += _delta * 2.0
		if drone.global_position.distance_to(tk.global_position) < 1.4:
			got.append(i)
			tk.visible = false
			_sound("ring")
			_toast("%d / %d" % [got.size(), rt.tokens.size()], 1.5)
			save()
	rt.prog = float(got.size()) / max(1, rt.tokens.size())
	if got.size() >= rt.tokens.size():
		complete_step(id, int(cs(id).step))


func _run_escort(id: String, step: Dictionary, delta: float) -> void:
	var a = rt.actor
	if not is_instance_valid(a):
		return
	var d = drone.global_position.distance_to(a.global_position)
	var leash = float(step.leash)
	if d > leash or _drone_lost():
		rt.out = float(rt.out) + delta
		if rt.out > ESCORT_GRACE or _drone_lost():
			_fail("You lost track of them. Back to the start.")
			var pts = a.points
			a.queue_free()
			var hh = step.get("h", [0.0, 0.0])
			var na = Actor.new()
			na.setup(self, str(step.actor), pts, float(step.speed), Vector2(hh[0], hh[1]), bool(step.get("wait", false)), leash)
			step_root.add_child(na)
			rt.actor = na
			rt.out = 0.0
			return
	else:
		rt.out = 0.0
	var mn = float(step.get("min", 0.0))
	if mn > 0.0 and d < mn and a.spook <= 0.0:
		a.spook = 1.2
		_toast("Too close! Give her some room.", 2.0)
	rt.prog = a.progress()
	if a.done:
		_sound("done")
		complete_step(id, int(cs(id).step))


func _run_defeat(id: String, _step: Dictionary, _delta: float) -> void:
	var t = rt.target
	if not is_instance_valid(t):
		return
	rt.prog = 1.0 - clampf(t.life / max(0.01, t.max_life), 0.0, 1.0)
	if t.gone:
		_sound("done")
		complete_step(id, int(cs(id).step))


# --- Party and fair -------------------------------------------------------------------------

func _party() -> void:
	var m = npcs.get("marge")
	if m == null or not m.ready_to_talk():
		return
	var base = m.pos()
	var i = 0
	for id in ["hank", "milo", "june", "gus"]:
		var npc = npcs.get(id)
		if npc == null:
			continue
		var a = 0.8 + i * 0.55
		var p = base + Vector3(cos(a) * 4.0, 0, sin(a) * 4.0)
		var y = ground_y(p.x, p.z, base.y)
		npc.home = Vector3(p.x, base.y if is_nan(y) else y, p.z)
		npc.global_position = npc.home
		npc.snapped = false
		i += 1
	var t = create_tween()
	t.tween_interval(2.0)
	t.tween_callback(func():
		for id in npcs:
			npcs[id].cheer())


func _fair_cheer() -> void:
	for id in npcs:
		if not npcs[id].attached:
			npcs[id].cheer()


# --- Cosmetics and perks ----------------------------------------------------------------------

## Perks earned and fitted are multiplied into their drone field once; one
## taken off in the shop's LOADOUT tab (S().perks_off) is divided back out.
## (features/parts/loadout.gd scales the same fields the same way, so the
## order never matters.)
func _apply_perks() -> void:
	var applied: Array = drone.get_meta("quest_perks", [])
	for id in Data.PERKS:
		var want = id in S().perks and not (id in S().perks_off)
		if want == (id in applied):
			continue
		var info = Data.PERKS[id]
		if info.field in drone:
			var v = drone.get(info.field) * (float(info.value) if want else 1.0 / float(info.value))
			drone.set(info.field, v)
			if info.field == "max_power_cell" and "power_cell" in drone:
				drone.power_cell = minf(float(drone.power_cell), float(v))
		if want:
			applied.append(id)
		else:
			applied.erase(id)
	drone.set_meta("quest_perks", applied)


## The shop's LOADOUT tab: earned perks, grouped by their "slot" (bearings,
## ...). Returns [{"slot", "name", "stock", "perks": [ids]}] for every slot
## the pilot has at least one perk for.
func perk_slots() -> Array:
	var out: Array = []
	var seen := {}
	for id in Data.PERKS:
		if not (id in S().perks):
			continue
		var info = Data.PERKS[id]
		var slot = str(info.get("slot", id))
		if not seen.has(slot):
			seen[slot] = out.size()
			out.append({"slot": slot, "name": str(info.get("slot_name", info.name)), "stock": str(info.get("stock", "None")), "perks": []})
		out[seen[slot]].perks.append(id)
	return out


func perk_fitted(id: String) -> bool:
	return id in S().perks and not (id in S().perks_off)


## Fit a perk ("" = the stock part: take every perk in `slot` off) and save.
## Only one perk per slot is fitted at a time.
func fit_perk(slot: String, id: String) -> bool:
	if id != "" and not (id in S().perks):
		return false
	for p in Data.PERKS:
		if str(Data.PERKS[p].get("slot", p)) != slot or not (p in S().perks):
			continue
		var on = p == id
		if on:
			S().perks_off.erase(p)
		elif not (p in S().perks_off):
			S().perks_off.append(p)
	_apply_perks()
	save()
	return true


func _apply_led() -> void:
	if _led != null and is_instance_valid(_led):
		_led.queue_free()
	_led = null
	var id = str(S().led)
	if id == "" or not Data.COSMETICS.has(id):
		return
	var c: Color = Data.COSMETICS[id].color
	_led = Node3D.new()
	_led.name = "quest_led"
	drone.add_child(_led)
	_led.position = Vector3(0, -0.02, 0)
	_led_light = OmniLight3D.new()
	_led_light.omni_range = 1.4
	_led_light.light_energy = 1.6
	_led_light.light_color = c
	_led_light.shadow_enabled = false
	_led_light.position = Vector3(0, -0.03, 0)
	_led.add_child(_led_light)
	_led_mats = led_bits(_led, c)


## The LEDs you can see: a thin glowing ring round the rim of each of the four
## ducts and a light bar across the tail, as on a real whoop. (They were two
## bars under the frame, which read as landing feet.) `parent` sits 2 cm
## under the drone's origin. Returns the materials, for the colour-changing kits.
static func led_bits(parent: Node3D, c: Color) -> Array:
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 3.0
	var ring = TorusMesh.new()
	ring.inner_radius = 0.0153
	ring.outer_radius = 0.0171
	ring.rings = 24
	ring.ring_segments = 6
	# On the rim of each duct wall (features/parts/drone_look.gd draws the walls).
	for hub in preload("res://features/parts/drone_look.gd").HUBS:
		var r = MeshInstance3D.new()
		r.mesh = ring
		r.material_override = m
		r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		r.position = Vector3(hub.x, 0.0208, hub.z)
		parent.add_child(r)
	var bar = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = Vector3(0.026, 0.003, 0.0025)
	bar.mesh = bm
	bar.material_override = m
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar.position = Vector3(0, 0.0195, 0.0375)
	parent.add_child(bar)
	return [m]


func _update_led(_delta: float) -> void:
	if _led == null or not is_instance_valid(_led):
		return
	var info = Data.COSMETICS.get(str(S().led), {})
	var c: Color = info.get("color", Color.WHITE)
	var t = Time.get_ticks_msec() / 1000.0
	if info.get("rainbow", false):
		c = Color.from_hsv(fmod(t * 0.25, 1.0), 0.85, 1.0)
	elif info.get("shimmer", false):
		c = c.lerp(Color(0.6, 1.0, 0.7), 0.5 + 0.5 * sin(t * 3.0))
	else:
		return
	_led_light.light_color = c
	for m in _led_mats:
		m.albedo_color = c
		m.emission = c


## Every LED choice the pilot has: "" (off), the free basics, then the kits
## side stories gave. Used by [L] and the shop's LOADOUT tab.
func led_options() -> Array:
	var opts: Array = [""]
	opts.append_array(Data.FREE_LEDS)
	for id in S().cosmetics:
		if Data.COSMETICS.has(str(id)) and not (str(id) in opts):
			opts.append(str(id))
	return opts


func led_name(id: String) -> String:
	return Data.COSMETICS[id].name if Data.COSMETICS.has(id) else "Off"


func current_led() -> String:
	return str(S().led)


## Fit an LED kit ("" = off) and save. False if it isn't one you have.
func set_led(id: String) -> bool:
	if not (id in led_options()):
		return false
	S().led = id
	_apply_led()
	save()
	return true


func cycle_led() -> void:
	var opts = led_options()
	var i = opts.find(str(S().led))
	set_led(opts[(i + 1) % opts.size()])
	_toast("LEDs: " + (led_name(str(S().led)) if S().led != "" else "off"), 1.8)


func _unhandled_input(event: InputEvent) -> void:
	if not started or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_L:
		cycle_led()
	elif event.physical_keycode == KEY_K:
		toggle_tracking()


## [K]: stop showing the tracked story, or pick the most recent started one.
func toggle_tracking() -> void:
	if str(S().tracked) != "":
		_toast("Stopped tracking " + chains[S().tracked].title + ". [K] to resume.", 2.5)
		set_meta("last_tracked", str(S().tracked))
		S().tracked = ""
		_clear_step()
	else:
		var want = str(get_meta("last_tracked", ""))
		if want == "" or not chains.has(want) or not chain_active(want):
			want = ""
			for id in order:
				if chain_active(id):
					want = id
		if want == "":
			_toast("No side story in progress. Look for a cyan ! over someone.", 2.5)
			return
		S().tracked = want
		_toast("Tracking " + chains[want].title, 2.0)
	save()


# --- HUD ------------------------------------------------------------------------------------

func _ui():
	return get_tree().get_first_node_in_group("ui_hud")


func _toast(text: String, secs := 0.0) -> void:
	var ui = _ui()
	if ui:
		ui.toast(text, secs)
	elif world:
		world.message(text)


func _update_hud() -> void:
	var ui = _ui()
	if ui == null:
		return
	# "Carrying: <item>" while a deliver step's item hangs under the drone.
	if ui.has_method("set_carrying"):
		var carried = ""
		if str(rt.get("phase", "")) == "carry" and is_instance_valid(rt.get("item")) and rt.item.visible and not rt.get("claw", false):
			var cur = current_step(str(S().tracked)) if chains.has(str(S().tracked)) else null
			if cur is Dictionary:
				carried = str(cur.get("item", "Package"))
		ui.set_carrying("quests", carried)
	# Dialogue / talk prompt
	if line != null:
		var v = _voice()
		var shown = _line_text(line)
		if line_voiced and v != null and not v.subtitles():
			shown = _name(line[0]) if _name(line[0]) != "" else "..."   # subtitles off
		ui.set_prompt("quests_talk", shown + "    [Interact ▸]")
	elif near_npc != null and _has_something(near_npc):
		ui.set_prompt("quests_talk", "Press Interact to talk to " + _name(near_npc.id))
	else:
		ui.set_prompt("quests_talk", "")
	var s = _status_core()
	if s.tracked == "":
		ui.clear_activity("quests")
		ui.clear_suggestion("quests")
		return
	var d = {"head": s.head, "title": s.step_title, "detail": s.detail, "target": s.target, "label": s.label}
	if s.timer >= 0.0:
		d["timer"] = "%.1f" % s.timer
		d["timer_sub"] = s.timer_sub
		d["urgent"] = s.timer < 8.0
	if s.in_action:
		ui.clear_suggestion("quests")
		ui.set_activity("quests", d)
	else:
		ui.clear_activity("quests")
		ui.set_suggestion("quests", d)


func _has_something(npc) -> bool:
	for id in order:
		if chain_active(id):
			var st = current_step(id)
			if st != null and st.type == "talk" and str(st.get("npc", "")) == npc.id and not st.get("radio", false):
				return true
		elif chains[id].giver == npc.id and chain_available(id):
			return true
	return not npc.attached


func _status_core() -> Dictionary:
	var out = {"tracked": "", "chain_title": "", "step": 0, "steps": 0, "step_type": "", "step_title": "",
		"detail": "", "target": null, "label": "", "in_action": false, "timer": -1.0, "timer_sub": "",
		"progress": -1.0, "head": ""}
	var id = str(S().tracked)
	if id == "" or not chains.has(id) or not chain_active(id):
		return out
	var c = chains[id]
	var step = current_step(id)
	if step == null:
		return out
	var st = cs(id)
	out.tracked = id
	out.chain_title = c.title
	out.step = int(st.step)
	out.steps = c.steps.size()
	out.step_type = str(step.type)
	out.step_title = step.title
	out.head = "SIDE STORY %d/%d  ·  %s" % [int(st.step) + 1, c.steps.size(), c.title.to_upper()]
	out.detail = str(step.get("detail", ""))
	var live = rt_key == "%s:%d" % [id, int(st.step)]
	var pos = rt.get("pos", {}) if live else {}
	match str(step.type):
		"talk":
			var npc = npcs.get(str(step.get("npc", "")))
			if npc and npc.ready_to_talk():
				out.target = npc.pos() + Vector3(0, 2.0, 0)
				out.label = _name(npc.id)
				out.detail = "%s is waiting. Fly up close and press Interact." % _name(npc.id)
		"goto":
			if pos.has("at"):
				out.target = pos.at + rt.get("shown_off", Vector3.ZERO) + Vector3(0, 1.5, 0)
				out.label = "Search area" if step.has("search") else step.title
		"deliver":
			if live:
				if rt.get("claw", false) and rt.phase == "pickup":
					out.target = rt.item.global_position
					out.label = str(step.item)
					out.detail = "Grab the %s with the Grabber Claw: change tool with [weapon_next] until it says Grabber Claw, aim and press [fire]." % str(step.item).to_lower()
				elif rt.get("claw", false) and not _claw_holding(rt.item):
					out.target = rt.item.global_position
					out.label = str(step.item)
					out.detail = "You let go of the %s short of the pad. Grab it again with the claw ([fire])." % str(step.item).to_lower()
					out.in_action = true
				elif rt.phase == "pickup":
					out.target = rt.item.global_position
					out.label = str(step.item)
					out.detail = "Pick up the %s: hover over it." % str(step.item).to_lower()
				else:
					out.target = pos.drop + rt.drop_off + Vector3(0, 1.0, 0)
					out.label = "Drop-off"
					out.in_action = true
					var bits = []
					if step.has("fragile"):
						bits.append("Bumps %d/%d" % [int(rt.hits), int(step.fragile)])
					bits.append("Over the green pad, press [fire] to let go." if rt.get("claw", false) else "Lower it onto the green pad.")
					out.detail = "  ".join(bits)
					if float(rt.limit) > 0.0:
						out.timer = max(0.0, float(rt.limit) - float(rt.ct))
						out.timer_sub = "to deliver"
		"photo", "hold", "land", "defeat":
			if pos.has("at"):
				out.target = pos.at
				out.label = step.title
			if live:
				out.progress = float(rt.prog) / max(0.01, float(step.get("seconds", 1.0))) if step.type in ["photo", "hold"] else float(rt.prog)
				if step.type in ["photo", "hold"] and float(rt.prog) > 0.0:
					out.in_action = true
				if str(rt.get("why", "")) != "" and step.type == "photo":
					out.detail = rt.why
				if step.type == "defeat" and is_instance_valid(rt.get("target")):
					out.target = rt.target.global_position
					out.in_action = drone.global_position.distance_to(rt.target.global_position) < 60.0
					out.detail = "Probe hull: %d%%" % int(100.0 * clampf(rt.target.life / rt.target.max_life, 0.0, 1.0))
		"gates":
			if live and int(rt.i) < rt.rings.size():
				out.target = pos["g%d" % int(rt.i)]
				out.label = "Ring %d" % (int(rt.i) + 1)
				out.progress = float(rt.i) / rt.rings.size()
				out.detail = "Ring %d / %d.  %s" % [int(rt.i) + 1, rt.rings.size(), out.detail if not rt.running else ""]
				if rt.running:
					out.in_action = true
					out.timer = max(0.0, float(step.time) - float(rt.gt))
					out.timer_sub = "left"
		"collect":
			if live:
				var best = null
				var bd = INF
				for i in rt.tokens.size():
					if i in st.got:
						continue
					var dd = drone_dist(rt.tokens[i].global_position)
					if dd < bd:
						bd = dd
						best = rt.tokens[i].global_position
				out.target = best
				out.label = "%d / %d" % [st.got.size(), step.items.size()]
				out.progress = float(st.got.size()) / step.items.size()
		"escort":
			if live and is_instance_valid(rt.get("actor")):
				out.target = rt.actor.global_position + Vector3(0, 1.0, 0)
				out.label = {"corgi": "Biscuit", "elk": "Elk", "glider": "Glider"}.get(str(step.actor), "Follow")
				out.in_action = true
				out.progress = rt.actor.progress()
				var d = drone_dist(rt.actor.global_position)
				if float(rt.out) > 0.0:
					out.timer = ESCORT_GRACE - float(rt.out)
					out.timer_sub = "Catch up! %d m away" % int(d)
				else:
					out.detail = "%d m away. %s" % [int(d), out.detail]
		"cond":
			out.detail = str(step.get("detail", ""))
	return out


## Extra goal candidates for features/ui/goals.gd: stories ready to start.
## Each: {tier, key, head, title, detail, target, label}.
func goal_candidates() -> Array:
	if not started or _tour_active():
		return []
	var out = []
	var best = null
	var best_d = INF
	for id in order:
		var c = chains[id]
		if not chain_available(id):
			continue
		var npc = npcs.get(c.giver)
		if npc == null or not npc.ready_to_talk():
			continue
		var p = npc.pos() + Vector3(0, 2.0, 0)
		var d = drone_dist(p)
		if d < best_d:
			best_d = d
			best = [id, c, npc, p]
	if best != null:
		var tier = 21 if best_d < NEAR_HINT else 11
		out.append({"tier": tier, "key": "quest_new", "head": "NEW SIDE STORY", "title": best[1].title,
			"detail": "%s has something for you. %s" % [_name(best[2].id), best[1].get("blurb", "")],
			"target": best[3], "label": _name(best[2].id)})
	return out


func get_status() -> Dictionary:
	if not started:
		return {"started": false, "tracked": "", "available": [], "done": 0, "total": 0}
	var s = _status_core()
	s.erase("head")
	s.erase("label")
	s.erase("timer_sub")
	s["started"] = true
	s["dialogue"] = _line_text(line) if line != null else ""
	var avail = []
	var done = 0
	var total = 0
	for id in order:
		var c = chains[id]
		if not c.has("repeat"):
			total += 1
			if chain_done(id):
				done += 1
		if chain_available(id):
			var npc = npcs.get(c.giver)
			avail.append({"id": id, "title": c.title, "npc": c.giver, "position": npc.pos() if npc and npc.ready_to_talk() else null})
	s["available"] = avail
	s["done"] = done
	s["total"] = total
	s["crystals_earned"] = int(S().earned)
	s["led"] = Data.COSMETICS[S().led].name if Data.COSMETICS.has(str(S().led)) else ""
	s["title"] = str(S().title)
	return s


## The campaign journal's "Side stories" section (group "journal_section").
func journal_bbcode() -> String:
	if not started:
		return ""
	var L = ["[b]Side stories[/b]"]
	for id in order:
		var c = chains[id]
		var st = cs(id)
		var who = _name(c.giver)
		if c.has("repeat"):
			if not cond_met(c.get("unlock", {})):
				continue
			var left = float(st.get("ready_at", 0.0)) - Time.get_unix_time_from_system()
			var state = "in progress" if st.get("started", false) else ("ready - see %s" % who if left <= 0.0 else "back in %d s" % int(left))
			L.append("[color=#9fd3ff]  ~  %s[/color]  [color=#889999](odd job, %s, done %d times)[/color]" % [c.title, state, int(st.get("runs", 0))])
			continue
		if chain_done(id):
			L.append("[color=#66ff88]  [x] %s[/color]" % c.title)
		elif st.get("started", false):
			var step = current_step(id)
			var tracked = "  [color=#ffd24d](tracked)[/color]" if S().tracked == id else ""
			L.append("[color=#ffd24d]  >  %s[/color]  [color=#889999]%d/%d[/color]%s" % [c.title, int(st.step) + 1, c.steps.size(), tracked])
			if step != null:
				L.append("[color=#c8d0d8]      %s[/color]" % step.title)
		elif chain_available(id):
			L.append("[color=#5fe0ff]  !  %s[/color]  [color=#889999]- talk to %s[/color]" % [c.title, who])
		elif _closed(c):
			continue        # can never open now (or is only a catch-up): not a "???"
		else:
			L.append("[color=#667077]  -  ??? (%s)[/color]" % _unlock_hint(c))
	var extras = []
	if not S().titles.is_empty():
		extras.append("Title: %s" % S().title)
	if not S().cosmetics.is_empty():
		extras.append("LEDs: %s ([L] or the shop to change)" % (Data.COSMETICS[S().led].name if Data.COSMETICS.has(str(S().led)) else "off"))
	for p in S().perks:
		if Data.PERKS.has(p):
			extras.append(Data.PERKS[p].name + ("" if perk_fitted(p) else " (not fitted)"))
	if not extras.is_empty():
		L.append("  [color=#c8d0d8]" + "    ".join(extras) + "[/color]")
	L.append("  [color=#889999]Track a side story in the Journal (pause menu) to put its arrow on the HUD.  Earned so far: %d crystals.[/color]" % int(S().earned))
	return "\n".join(L)


# --- Journal page (features/journal, group "journal_provider") -----------------------
# The pause menu's Journal lists the stories on offer and under way, and can
# "track" one: it then becomes the HUD headline (features/ui/goals.gd). A
# story under way that is tracked there is also this node's own S().tracked,
# so its props (rings, pads, actors) exist.

func journal_source() -> String:
	return "quests"


func journal_ready() -> bool:
	return started


## Rows for the journal: stories under way, then stories on offer.
## [{id, title, state ("active" / "available"), step, detail (BBCode)}]
func journal_entries() -> Array:
	var out = []
	if not started:
		return out
	for want in ["active", "available"]:
		for id in order:
			var state = _journal_state(id)
			if state != want:
				continue
			var c = chains[id]
			var st = cs(id)
			var e = {"id": id, "title": str(c.title), "state": state, "trackable": true}
			if state == "active":
				var step = current_step(id)
				e["step"] = "Step %d/%d: %s" % [int(st.step) + 1, c.steps.size(), str(step.title) if step != null else ""]
			else:
				e["step"] = "Talk to " + _name(c.giver)
			e["detail"] = _journal_detail(id, state)
			out.append(e)
	return out


func _journal_state(id: String) -> String:
	if not chains.has(id):
		return "gone"
	var st = cs(id)
	if st.get("started", false) and chain_active(id):
		return "active"
	if chain_available(id):
		return "available"
	if chain_done(id):
		return "done"
	return "gone"


func _journal_detail(id: String, state: String) -> String:
	var c = chains[id]
	var st = cs(id)
	var who = _name(c.giver)
	var L = ["[b]%s[/b]" % c.title]
	var tag = "An odd job" if c.has("repeat") else "A side story"
	L.append("[color=#889999]%s from %s.[/color]  %s" % [tag, who, str(c.get("blurb", ""))])
	L.append("")
	if state == "available":
		L.append("[color=#5fe0ff]  !  Talk to %s to start it.[/color]  [color=#889999](%d steps)[/color]" % [who, c.steps.size()])
		return "\n".join(L)
	var at = int(st.step)
	for i in c.steps.size():
		var step = c.steps[i]
		if i < at:
			L.append("[color=#66ff88]  [x] %s[/color]" % str(step.title))
		elif i == at:
			L.append("[color=#ffd24d]  >  %s[/color]" % str(step.title))
			var d = str(step.get("detail", ""))
			if step.type == "talk":
				d = "Talk to %s." % _name(str(step.get("npc", c.giver)))
			if d != "" and d.trim_suffix(".") != str(step.title):
				L.append("[color=#c8d0d8]      %s[/color]" % d)
		else:
			L.append("[color=#667077]  -  ???[/color]")
	return "\n".join(L)


## The HUD card for a tracked story, and its state:
##   active     under way (the card is filled in while it is this node's own
##              tracked chain; "elsewhere" when another chain, or none, is)
##   available  on offer: the card points at whoever gives it
##   done       finished (an odd job waiting for its next run counts)
##   gone       not on offer any more
## Card keys: head, title, detail, target, label, in_action, timer,
## timer_sub, urgent, progress; "replaces": goal keys the card stands in for.
func journal_goal(id: String) -> Dictionary:
	if not started:
		return {"state": "wait"}
	var state = _journal_state(id)
	if state == "gone" or state == "done":
		return {"state": state}
	var c = chains[id]
	var who = _name(c.giver)
	if state == "available":
		var d = {"state": state, "head": "SIDE STORY  ·  " + str(c.title).to_upper(), "title": "Talk to " + who,
			"detail": "%s has a story for you. %s" % [who, str(c.get("blurb", ""))], "target": null, "label": who,
			"replaces": ["quest_new"]}
		var npc = npcs.get(c.giver)
		if npc != null and npc.ready_to_talk():
			d.target = npc.pos() + Vector3(0, 2.0, 0)
		return d
	if str(S().tracked) != id:
		var now = str(S().tracked)
		return {"state": "elsewhere", "now": now if chains.has(now) and chain_active(now) else ""}
	var s = _status_core()
	if s.tracked != id:
		return {"state": "active"}
	var g = {"state": "active", "head": s.head, "title": s.step_title, "detail": s.detail, "target": s.target,
		"label": s.label, "in_action": s.in_action, "progress": s.progress, "replaces": ["sug_quests", "act_quests"]}
	if s.timer >= 0.0:
		g["timer"] = "%.1f" % s.timer
		g["timer_sub"] = s.timer_sub
		g["urgent"] = s.timer < 8.0
	return g


func journal_title(id: String) -> String:
	return str(chains[id].title) if chains.has(id) else ""


## The journal tracks a story: one under way becomes this node's tracked
## chain (its props are built); one on offer just gets the arrow.
func journal_track(id: String) -> void:
	if chains.has(id) and _journal_state(id) == "active":
		_track(id)
		if has_meta("last_tracked"):
			remove_meta("last_tracked")
		save()


## A chain that is not on offer and is not merely "later": one whose time
## has passed (the Queen is gone), or the catch-up for those.
func _closed(c: Dictionary) -> bool:
	var u = c.get("unlock", {})
	if u.has("heart"):
		return cond_met({"heart": not bool(u.heart)}) or bool(u.heart)
	return false


func _unlock_hint(c: Dictionary) -> String:
	var u = c.get("unlock", {})
	if u.has("campaign") and campaign_step() < int(u.campaign):
		var camp = world.get_node_or_null("campaign")
		var objs = camp.get("OBJECTIVES") if camp else null
		var need = int(u.campaign) - 1
		if objs is Array and need >= 0 and need < objs.size():
			return "after: " + objs[need].title
		return "later in the story"
	for id in u.get("chains", []):
		if not chain_done(id):
			return "after: " + chains[id].title
	if u.has("story") and not cond_met({"story": u.story}):
		return "later in the story"
	return "later"


# --- Sounds ----------------------------------------------------------------------------------

func _build_sounds() -> void:
	_sounds.bark = _wav(_bark())
	_sounds.shutter = _wav(_noise(0.09, 0.5, 900.0))
	_sounds.ring = _wav(_tones([880.0, 1320.0], 0.07, 0.35))
	_sounds.pickup = _wav(_tones([520.0, 780.0], 0.08, 0.35))
	_sounds.done = _wav(_tones([660.0, 880.0, 1100.0, 1320.0], 0.09, 0.35))
	_sounds.fail = _wav(_tones([440.0, 330.0, 247.0], 0.12, 0.35))
	_sounds.bump = _wav(_noise(0.06, 0.4, 200.0))


func _sound(id: String) -> void:
	if _sounds.has(id):
		_sfx.stream = _sounds[id]
		_sfx.play()


const RATE := 22050

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 30000.0))
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	return w


func _tones(freqs: Array, len_s: float, vol: float) -> PackedFloat32Array:
	var out = PackedFloat32Array()
	var n = int(len_s * RATE)
	for f in freqs:
		for i in n:
			var t = float(i) / RATE
			out.append(sin(TAU * f * t) * vol * min(1.0, t * 300.0) * exp(-t * 5.0 / len_s))
	return out


func _noise(len_s: float, vol: float, lp: float) -> PackedFloat32Array:
	var out = PackedFloat32Array()
	var n = int(len_s * RATE)
	var y = 0.0
	var k = clampf(lp / RATE * TAU, 0.0, 1.0)
	for i in n:
		y += (randf_range(-1.0, 1.0) - y) * k
		out.append(y * vol * 4.0 * (1.0 - float(i) / n))
	return out


## A small dog's "ruff-ruff": two short bursts, falling pitch plus breath noise.
func _bark() -> PackedFloat32Array:
	var out = PackedFloat32Array()
	for b in 2:
		var n = int(0.13 * RATE)
		var ph = 0.0
		for i in n:
			var t = float(i) / RATE
			var f = lerpf(720.0, 380.0, t / 0.13)
			ph += TAU * f / RATE
			var env = min(1.0, t * 120.0) * exp(-t * 22.0)
			var v = (sin(ph) + 0.5 * sin(ph * 2.0) + 0.35 * signf(sin(ph * 0.5))) * 0.4 + randf_range(-0.3, 0.3)
			out.append(v * env * 0.7)
		for i in int(0.09 * RATE):
			out.append(0.0)
	return out


## features/weather: fair weather while racing.
func _calm(on: bool) -> void:
	var wx = get_tree().get_first_node_in_group("weather") if is_inside_tree() else null
	if wx != null and wx.has_method("hold_calm"):
		wx.hold_calm("quest_gates", on)
