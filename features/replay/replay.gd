extends Node
## Reasons to come back to a place (group "replay"). Three parts, each its
## own child node, all off in the tutorial world:
##   completion  completion.gd   the Valley Completion tracker (journal
##               section + pause page, area toasts, 100 % rewards, trophies)
##   ghosts      ghosts.gd       best-run ghosts and live splits for timed
##               runs (group "run_ghosts")
##   events      events.gd       the random valley event director (group
##               "goal_source" for the HUD's nearby marker)
##
## Added by pause_screen.gd (_ready) as its child "replay", the way the
## achievements manager is, so world.tscn does not change. Things that must
## stand in the 3D world (trophies, the ghost drone, event props) go under
## `holder`, a Node3D this script adds to the world node.
##
## Saved in drone.inventory["replay"]:
##   ghosts      bool   show the ghost of your best run
##   rewarded    [area ids] whose 100 % reward was paid
##   totals      {"gaps", "secrets"} Sutherlin totals seen in the built town
##   pct         overall completion per cent (for a save-slot summary)
##   events      {event id: {"done": n, "last": unix time}}
##   next_event  unix time before which no valley event starts
##   last_event  id of the last event (never the same one twice in a row)
## Ghost samples are NOT in the save: see ghosts.gd (user://savegame_N.json.ghosts).

const KEY := "replay"
const Completion = preload("res://features/replay/completion.gd")
const Ghosts = preload("res://features/replay/ghosts.gd")
const Events = preload("res://features/replay/events.gd")

var world: Node = null
var drone: Node3D = null
var holder: Node3D = null
var completion: Node = null
var ghosts: Node = null
var events: Node = null
var started := false
var disabled := false
var _timer: Timer


func _ready() -> void:
	add_to_group("replay")
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_timer = Timer.new()
	_timer.wait_time = 0.5
	_timer.timeout.connect(_try_start)
	add_child(_timer)
	_timer.start()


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
	_timer.stop()
	drone = d
	if d.get("tutorial_mode"):
		disabled = true
		return
	state()
	holder = Node3D.new()
	holder.name = "replay_world"
	world.add_child(holder)
	completion = Completion.new()
	completion.name = "completion"
	completion.replay = self
	add_child(completion)
	ghosts = Ghosts.new()
	ghosts.name = "ghosts"
	ghosts.replay = self
	add_child(ghosts)
	events = Events.new()
	events.name = "events"
	events.replay = self
	add_child(events)
	started = true
	print("[replay] started")


func _exit_tree() -> void:
	if holder != null and is_instance_valid(holder):
		holder.queue_free()


func inv() -> Dictionary:
	return drone.inventory


func state() -> Dictionary:
	var i: Dictionary = drone.inventory
	if not (i.get(KEY) is Dictionary):
		i[KEY] = {}
	var s: Dictionary = i[KEY]
	if not s.has("ghosts"):
		s["ghosts"] = true
	if not (s.get("rewarded") is Array):
		s["rewarded"] = []
	for k in ["totals", "events"]:
		if not (s.get(k) is Dictionary):
			s[k] = {}
	return s


func save() -> void:
	if drone != null and is_instance_valid(drone) and drone.has_method("save_game"):
		drone.save_game()


func ui() -> Node:
	return get_tree().get_first_node_in_group("ui_hud") if is_inside_tree() else null


func toast(text: String, seconds := 0.0) -> void:
	var u = ui()
	if u != null and u.has_method("toast"):
		u.toast(text, seconds)
	elif world != null and world.has_method("message"):
		world.message(text)


func banner(title: String, sub := "") -> void:
	var u = ui()
	if u != null and u.has_method("banner"):
		u.banner(title, sub)
	elif world != null and world.has_method("message"):
		world.message(title + "\n" + sub)


func pay(n: int) -> void:
	if n > 0:
		drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + n


## Ground height at x/z: the terrain collision when it exists near the
## drone, else the terrain function, else `fallback`.
func ground_y(x: float, z: float, fallback: float) -> float:
	var top = fallback + 60.0
	var space = holder.get_world_3d().direct_space_state if holder != null and holder.is_inside_tree() else null
	if space != null:
		var q = PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, fallback - 60.0, z), 1)
		if drone != null:
			q.exclude = [drone.get_rid()]
		var hit = space.intersect_ray(q)
		if not hit.is_empty():
			return hit.position.y
	var TQ = load("res://features/terrain/terrain_query.gd")
	if TQ.available():
		var h = TQ.surface_height(x, z)
		if not is_nan(h):
			return maxf(h, TQ.WATER_Y)
	return fallback
