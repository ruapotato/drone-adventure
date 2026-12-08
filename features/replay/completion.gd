extends Node
## Valley Completion tracker. The numbers are completion_data.gd (static
## functions of the save); this node only looks at them on a timer:
##   - every TICK seconds: recount, pay a 100 % reward (once per area, saved
##     in replay.rewarded), raise trophies near the drone, notice the area
##     the drone is in;
##   - entering an area shows "Sutherlin: 62% (3 things left nearby)", at
##     most once per AREA_TOAST_EVERY seconds per area and TOAST_GAP overall;
##   - journal_bbcode() (group "journal_section") is the journal block;
##     completion_page.gd is the pause-menu page.
## Nothing runs per frame.

const Data = preload("res://features/replay/completion_data.gd")
const HiveLayout = preload("res://features/hive/hive_layout.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")

signal area_completed(area_id: String, reward: int)

const TICK := 4.0
const AREA_TOAST_EVERY := 300.0
const TOAST_GAP := 40.0
const TROPHY_RANGE := 320.0
const RIVER_BAND := 45.0
const BRIDGE_XZ := Vector2(46, -158)

var replay: Node = null
var summary := {}
var area := ""                 # the area the drone is in
var trophies := {}             # area id -> Node3D
var stat_toasts: Array = []    # area toasts shown (tests)
var stat_rewards: Array = []   # [area, crystals] paid this session (tests)
var _pending_area := ""
var _area_toast_at := {}       # area id -> seconds (ticks) when last shown
var _last_toast := -INF
var _clock := 0.0
var _timer: Timer


func _ready() -> void:
	add_to_group("journal_section")
	add_to_group("valley_completion")
	_timer = Timer.new()
	_timer.wait_time = TICK
	_timer.timeout.connect(tick)
	add_child(_timer)
	_timer.start()
	recount()


func totals() -> Dictionary:
	return replay.state().totals


## Recount from the save. Cheap (a few hundred dictionary lookups).
func recount() -> Dictionary:
	summary = Data.summarize(replay.inv(), totals())
	replay.state()["pct"] = int(summary.pct)
	return summary


func tick() -> void:
	if replay == null or replay.drone == null or not is_instance_valid(replay.drone):
		return
	_clock += TICK
	_read_town_totals()
	recount()
	_rewards()
	_trophies()
	_watch_area()


## The built town knows how many gaps and secrets it has.
func _read_town_totals() -> void:
	var town = get_tree().get_first_node_in_group("town")
	if town == null or not town.has_method("get_status"):
		return
	var s = town.get_status()
	if not (s is Dictionary) or not bool(s.get("ready", false)):
		return
	var t = totals()
	for pair in [["gaps", "gaps_total"], ["secrets", "secrets_total"]]:
		var n = int(s.get(pair[1], 0))
		if n > 0 and int(t.get(pair[0], 0)) != n:
			t[pair[0]] = n


func _rewards() -> void:
	var st = replay.state()
	for a in Data.AREAS:
		var s: Dictionary = summary.areas[a.id]
		if int(s.total) <= 0 or int(s.done) < int(s.total) or a.id in st.rewarded:
			continue
		st.rewarded.append(a.id)
		replay.pay(int(a.reward))
		replay.save()
		stat_rewards.append([a.id, int(a.reward)])
		replay.banner("%s  100%%" % str(a.name).to_upper(), "Everything found. +%d crystals, and a flag flies there now." % int(a.reward))
		print("[replay] area complete: ", a.id, " +", a.reward)
		area_completed.emit(a.id, int(a.reward))


# --- Which area is the drone in -------------------------------------------------

func area_at(p: Vector3) -> String:
	if p.y < HiveLayout.HIVE_TOP:
		return "hive_%d" % clampi(HiveLayout.layer_of(p), 1, 4)
	if p.y > 300.0:
		# The dogfight gym is built high in the sky too: it is not the Candy City.
		var df = get_tree().get_first_node_in_group("dogfight") if is_inside_tree() else null
		if df != null and df.has_method("is_inside") and df.is_inside():
			return area if area != "" else "meadow"      # wherever we came in from: no "entering" toast
		return "candy"
	var a = Data.surface_area(p.x, p.z)
	if a == "meadow":
		if Vector2(p.x, p.z).distance_to(BRIDGE_XZ) < 120.0:
			return "river"
		if TQ.available() and TQ.water_distance(p.x, p.z) < RIVER_BAND:
			return "river"
	return a


func left_in(area_id: String) -> int:
	if not summary.has("areas") or not summary.areas.has(area_id):
		return 0
	return int(summary.areas[area_id].total) - int(summary.areas[area_id].done)


func _quiet() -> bool:
	var w = replay.world
	if w.has_meta("training_active") and bool(w.get_meta("training_active")):
		return true
	if replay.events != null and replay.events.current != null:
		return true
	return bool(replay.drone.get("dead"))


func _watch_area() -> void:
	var now = area_at(replay.drone.global_position)
	if now == area:
		_pending_area = ""
		return
	# Two ticks in the new area: no flicker along a border.
	if now != _pending_area:
		_pending_area = now
		return
	_pending_area = ""
	var first = area == ""
	area = now
	if first or _quiet():
		return
	if _clock - _last_toast < TOAST_GAP or _clock - float(_area_toast_at.get(now, -INF)) < AREA_TOAST_EVERY:
		return
	_last_toast = _clock
	_area_toast_at[now] = _clock
	var text = area_line(now)
	stat_toasts.append(text)
	replay.toast(text, 3.5)


func area_line(area_id: String) -> String:
	var s: Dictionary = summary.areas[area_id]
	var left = int(s.total) - int(s.done)
	if left <= 0:
		return "%s: 100%% complete" % Data.area_name(area_id)
	return "%s: %d%% (%d thing%s left nearby)" % [Data.area_name(area_id), int(s.pct), left, "" if left == 1 else "s"]


# --- Trophies: a flag at the area's landmark once it is 100 % --------------------

## Where an area's flag stands: [position, snap to the ground with a ray].
func landmark(area_id: String) -> Array:
	var spawn: Vector3 = replay.world.spawn.global_position if replay.world.get("spawn") != null else Vector3.ZERO
	match area_id:
		"meadow":
			return [spawn + Vector3(-9, 0, -7), true]
		"valley":
			return [spawn + Vector3(9, 0, -7), true]
		"town":
			return [Vector3(Data.TOWN_CENTRE.x + 9.0, spawn.y, Data.TOWN_CENTRE.y + 7.0), true]
		"river":
			return [Vector3(BRIDGE_XZ.x + 12.0, spawn.y, BRIDGE_XZ.y + 9.0), true]
		"wilds":
			return [Vector3(-3210, 300, 18), true]
		"candy":
			return [Vector3(5, 452, 5), true]
		"hive_1":
			return [HiveLayout.floor_point("mouth", Vector3(5, 0, 5)), false]
		"hive_2":
			return [HiveLayout.floor_point("city", Vector3(7, 0, 7)), false]
		"hive_3":
			return [HiveLayout.floor_point("halls", Vector3(5, 0, 5)), false]
		"hive_4":
			return [HiveLayout.floor_point("heart", Vector3(10, 0, 10)), false]
	return [spawn, true]


func _trophies() -> void:
	var dp: Vector3 = replay.drone.global_position
	for id in replay.state().rewarded:
		if trophies.has(id):
			continue
		var lm = landmark(str(id))
		var p: Vector3 = lm[0]
		if Vector2(p.x - dp.x, p.z - dp.z).length() > TROPHY_RANGE or absf(p.y - dp.y) > 400.0:
			continue
		if lm[1]:
			var space = replay.holder.get_world_3d().direct_space_state
			var q = PhysicsRayQueryParameters3D.create(Vector3(p.x, p.y + 120.0, p.z), Vector3(p.x, p.y - 200.0, p.z), 1)
			var hit = space.intersect_ray(q)
			if hit.is_empty():
				continue   # the ground there has not streamed in yet
			p = hit.position
		var t = build_trophy(Data.area_name(str(id)))
		replay.holder.add_child(t)
		t.global_position = p
		trophies[id] = t


static func build_trophy(title: String) -> Node3D:
	var root = Node3D.new()
	root.name = "completion_flag"
	var gold = StandardMaterial3D.new()
	gold.albedo_color = Color(1.0, 0.8, 0.25)
	gold.metallic = 0.8
	gold.roughness = 0.3
	gold.emission_enabled = true
	gold.emission = Color(1.0, 0.7, 0.2)
	gold.emission_energy_multiplier = 0.5
	var pole = CylinderMesh.new()
	pole.top_radius = 0.035
	pole.bottom_radius = 0.05
	pole.height = 3.0
	pole.radial_segments = 8
	_part(root, pole, Vector3(0, 1.5, 0), gold)
	var base = CylinderMesh.new()
	base.top_radius = 0.28
	base.bottom_radius = 0.36
	base.height = 0.16
	base.radial_segments = 12
	_part(root, base, Vector3(0, 0.08, 0), gold)
	var star = SphereMesh.new()
	star.radius = 0.11
	star.height = 0.22
	star.radial_segments = 8
	star.rings = 4
	_part(root, star, Vector3(0, 3.08, 0), gold)
	var cloth = StandardMaterial3D.new()
	cloth.albedo_color = Color(0.9, 0.2, 0.25)
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.emission_enabled = true
	cloth.emission = Color(0.9, 0.2, 0.25)
	cloth.emission_energy_multiplier = 0.25
	var flag = PrismMesh.new()
	flag.size = Vector3(0.6, 0.9, 0.02)
	var f = _part(root, flag, Vector3(0.47, 2.65, 0), cloth)
	f.rotation_degrees = Vector3(0, 0, -90)
	var l = Label3D.new()
	l.text = title + "\n100%"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.004
	l.font_size = 40
	l.outline_size = 8
	l.modulate = Color(1.0, 0.9, 0.55)
	l.position = Vector3(0, 3.6, 0)
	l.visibility_range_end = 35.0
	root.add_child(l)
	return root


static func _part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	mi.visibility_range_end = 400.0
	parent.add_child(mi)
	return mi


# --- Text ------------------------------------------------------------------------

func _bar(p: int) -> String:
	var n = clampi(int(round(p / 10.0)), 0, 10)
	return "[color=#ffd24d]%s[/color][color=#445055]%s[/color]" % ["■".repeat(n), "■".repeat(10 - n)]


## The journal block: one line per area.
func journal_bbcode() -> String:
	recount()
	var lines = ["[b]Valley Completion[/b]  [color=#ffd24d]%d%%[/color]  [color=#889999](%d / %d)[/color]" % [int(summary.pct), int(summary.done), int(summary.total)]]
	for a in Data.AREAS:
		var s: Dictionary = summary.areas[a.id]
		var col = "#66ff88" if int(s.pct) >= 100 else "#c8d0d8"
		lines.append("  %s  [color=%s]%s  %d%%[/color]  [color=#889999](%d / %d)[/color]" % [_bar(int(s.pct)), col, a.name, int(s.pct), int(s.done), int(s.total)])
	lines.append("  [color=#889999]The full list is under Valley Completion in the pause menu.[/color]")
	return "\n".join(lines)


## The pause page: every area with its kinds.
func page_bbcode() -> String:
	recount()
	var lines = []
	for a in Data.AREAS:
		var s: Dictionary = summary.areas[a.id]
		var col = "#66ff88" if int(s.pct) >= 100 else "#ffd24d"
		lines.append("[b]%s[/b]   [color=%s]%d%%[/color]  [color=#889999](%d / %d)%s[/color]" % [a.name, col, int(s.pct), int(s.done), int(s.total),
			"   flag raised" if a.id in replay.state().rewarded else "   100%% pays %d crystals" % int(a.reward)])
		var bits = []
		for k in s.kinds:
			var c: Array = s.kinds[k]
			var kc = "#66ff88" if c[0] >= c[1] else "#c8d0d8"
			bits.append("[color=%s]%s %d/%d[/color]" % [kc, Data.KIND_NAMES.get(k, k), c[0], c[1]])
		lines.append("    " + "   ·   ".join(bits))
		lines.append("")
	return "\n".join(lines)
