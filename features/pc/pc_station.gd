extends Node
## The house computers: an easter egg. Every desk computer, office desk and
## gamer battlestation in town (features/town/room_kit.gd) has a "monitor"
## breakable (features/wanted/breakable.gd): it shows the idle WhoopOS
## desktop (one shared static texture, idle_texture()), and a round breaks it
## like any other prop (black cracked screen, sparks; mischief, no crystals;
## it comes back with the other props on the usual reset).
##
## Hover close in front of a working screen (or land by it) and an Interact
## prompt appears; Interact opens the computer full screen (pc_overlay.gd)
## with the drone held in place. No story hook, no pointer.
##
## Created on demand by the first breakable set that has a monitor
## (ensure()), under the running scene. Cheap when idle: the nearest-screen
## search runs a few times a second over the sets in group "pc_monitor_sets"
## (only the streamed-in interiors near the drone), and nothing renders off
## screen: the OS only exists while it is open.

## The OS is loaded lazily, not preloaded: this script is preloaded by every
## breakable set (features/wanted/breakable.gd), and the desktop with its
## twenty-odd apps is a lot of GDScript to compile at boot for a computer
## nobody may use. The station asks for it on a worker thread as soon as the
## first computer streams in (WARM), so it is ready by the time you fly up
## to one; open() then only picks it up.
const OVERLAY_PATH := "res://features/pc/pc_overlay.gd"
const MACHINE_PATH := "res://features/pc/os/machine.gd"
const WARM := [MACHINE_PATH, OVERLAY_PATH, "res://features/pc/os/cmd_core.gd", "res://features/pc/os/cmd_files.gd",
	"res://features/pc/os/cmd_text.gd", "res://features/pc/os/cmd_sys.gd", "res://features/pc/os/cmd_net.gd",
	"res://features/pc/os/cmd_fun.gd", "res://features/pc/os/eggs.gd"]

## How close the drone must be to a screen's centre (m), and how slow.
const USE_RANGE := 1.5
const USE_SPEED := 2.5
const SCAN_EVERY := 0.15
const PROMPT := "Press Interact to use the computer"
const MAX_MACHINES := 12

static var _idle_tex: Texture2D = null
static var _pending := false

var world: Node = null
var drone: Node = null
var overlay = null
var machines := {}               # computer key -> machine.gd (most recent last)
## The usable screen nearest the drone: [set, item index] or [].
var near: Array = []
var _scan := 0.0
var _cooldown := 0.0
var _prompt := ""

# Tests
var stat_opened := 0
var stat_paid := 0


## Makes sure there is one station, under the "world" that `from` (a
## breakable set with monitors) is in.
static func ensure(from: Node) -> void:
	var tree = from.get_tree() if from != null else null
	if tree == null or _pending or tree.get_first_node_in_group("pc_station") != null:
		return
	var host = from.get_parent()
	while host != null and host.name != "world":
		host = host.get_parent()
	if host == null:
		host = tree.current_scene
	if host == null:
		return
	_pending = true
	var n = Node.new()
	n.set_script(load("res://features/pc/pc_station.gd"))
	n.name = "pc_station"
	host.add_child.call_deferred(n)


func _ready() -> void:
	_pending = false
	for path in WARM:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_request(path, "", true)
	add_to_group("pc_station")
	world = get_parent()


func _exit_tree() -> void:
	_set_prompt("")


func _find_drone() -> Node:
	if world != null and "drone" in world and is_instance_valid(world.drone):
		return world.drone
	return null


func _process(delta: float) -> void:
	if overlay != null and overlay.is_open:
		return
	if drone == null or not is_instance_valid(drone):
		drone = _find_drone()
		if drone == null:
			return
	_scan -= delta
	_cooldown -= delta
	if _scan <= 0.0:
		_scan = SCAN_EVERY
		near = find_near(drone.global_position)
	if not near.is_empty() and not is_instance_valid(near[0]):
		near = []   # its interior was streamed out between scans
	var usable = not near.is_empty() and not bool(drone.get("dead")) and not (drone.has_method("is_paused") and drone.is_paused()) \
		and (drone.linear_velocity.length() < USE_SPEED or bool(drone.get("landed")))
	if usable and not near[0].items[near[1]].broken:
		_set_prompt(PROMPT)
		if _cooldown <= 0.0 and InputMap.has_action("interact") and Input.is_action_just_pressed("interact"):
			open()
	else:
		_set_prompt("")


## The nearest unbroken screen the drone at `pos` is in front of and within
## USE_RANGE of: [set, item index], or [].
func find_near(pos: Vector3) -> Array:
	var best: Array = []
	var best_d = USE_RANGE
	for s in get_tree().get_nodes_in_group("pc_monitor_sets"):
		if not s.is_inside_tree():
			continue
		var gx: Transform3D = s.global_transform
		var lp = gx.affine_inverse() * pos
		if not s._local_aabb.grow(USE_RANGE).has_point(lp):
			continue
		for i in s.items.size():
			var it: Dictionary = s.items[i]
			if it.kind != "monitor" or it.broken:
				continue
			var xf: Transform3D = it.xf
			var d = (xf.origin - lp).length()
			if d >= best_d:
				continue
			# In front of the screen, not behind the desk or the wall.
			if (lp - xf.origin).dot(xf.basis.z.normalized()) < 0.05:
				continue
			best_d = d
			best = [s, i]
	return best


## Where a screen is (world), for tests: [centre, normal].
static func screen_pose(s: Node, i: int) -> Array:
	var xf: Transform3D = s.global_transform * s.items[i].xf
	return [xf.origin, xf.basis.z.normalized()]


func open() -> void:
	if drone == null or near.is_empty() or not is_instance_valid(near[0]):
		return
	var m = machine_for(near[0], near[1])
	if overlay == null:
		overlay = _script(OVERLAY_PATH).new()
		overlay.name = "pc_overlay"
		add_child(overlay)
		overlay.closed.connect(_on_closed)
	_set_prompt("")
	stat_opened += 1
	overlay.open(drone, m)


func _on_closed() -> void:
	_scan = 0.0
	_cooldown = 0.4   # the A / Space that shut it down is not a new Interact


## The machine of one computer (a breakable set's monitor item), made and
## installed the first time it is used. Its seed comes from where it stands,
## so the same house's computer is the same machine every session.
func machine_for(s: Node, i: int) -> Object:
	var it: Dictionary = s.items[i]
	var ctx = str(it.get("ctx", "home"))
	var at: Vector3 = (s.global_transform * it.xf).origin
	var key = "%s:%d:%d:%d" % [ctx, roundi(at.x), roundi(at.y), roundi(at.z)]
	var m = machines.get(key)
	if m == null:
		var sd = absi(hash(key)) % 100000
		m = _script(MACHINE_PATH).new(host_name(ctx, sd), "office" if ctx in ["shop", "sheriff", "hobby"] else "home")
		m.ctx = ctx
		m.world_hooks = self
		m.install(sd)
	machines.erase(key)
	machines[key] = m
	while machines.size() > MAX_MACHINES:
		machines.erase(machines.keys()[0])
	return m


## A warmed script (waits for the worker if it is still compiling it).
func _script(path: String) -> Script:
	if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		var r = ResourceLoader.load_threaded_get(path)
		if r is Script:
			return r
	return load(path)


static func host_name(ctx: String, sd: int) -> String:
	match ctx:
		"shop":
			return "shop-till"
		"sheriff":
			return "sheriff-desk"
		"hobby":
			return "hobby-bench"
	var names = ["maple", "willow", "creek", "oak", "pine", "birch", "meadow", "cedar", "aspen", "hollow"]
	return "%s-pc" % names[sd % names.size()]


func _set_prompt(text: String) -> void:
	if text == _prompt:
		return
	_prompt = text
	if not is_inside_tree():
		return
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui and ui.has_method("set_prompt"):
		ui.set_prompt("pc", text)


# --- What the computers can pay -----------------------------------------------------
# The machines are pure (nothing in them touches the game), but a few of
# their secrets pay crystals: a cracked vault, a mini game's target, root.
# They ask through these, the machine's world_hooks. Paid once per save:
# drone.inventory["pc"] = {"claimed": [reward ids], "flags": [names]}
# (absent in older saves, which simply have claimed nothing).

func _pc_save() -> Dictionary:
	if drone == null or not is_instance_valid(drone) or not (drone.get("inventory") is Dictionary):
		return {}
	var inv: Dictionary = drone.inventory
	if not (inv.get("pc") is Dictionary):
		inv["pc"] = {"claimed": [], "flags": []}
	var t: Dictionary = inv["pc"]
	if not (t.get("claimed") is Array):
		t["claimed"] = []
	if not (t.get("flags") is Array):
		t["flags"] = []
	return t


func is_claimed(id: String) -> bool:
	var t = _pc_save()
	return not t.is_empty() and id in t.claimed


## Pays `crystals` for reward `id` unless this save already had it. Returns
## whether it paid. The desktop and the HUD say so.
func claim(id: String, crystals: int, text: String) -> bool:
	var t = _pc_save()
	if t.is_empty() or id in t.claimed:
		return false
	t.claimed.append(id)
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + crystals
	if drone.has_method("save_game"):
		drone.save_game()
	stat_paid += crystals
	var msg = "%s  +%d crystals" % [text, crystals]
	if overlay != null and overlay.de != null:
		overlay.de.notify(msg)
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui and ui.has_method("toast"):
		ui.toast("COMPUTER: " + msg, 5.0)
	return true


func has_flag(f: String) -> bool:
	var t = _pc_save()
	return not t.is_empty() and f in t.flags


func set_flag(f: String) -> void:
	var t = _pc_save()
	if t.is_empty() or f in t.flags:
		return
	t.flags.append(f)
	if drone.has_method("save_game"):
		drone.save_game()


# --- The idle screen ------------------------------------------------------------------

## The WhoopOS desktop as every idle monitor shows it: drawn once into a
## small image (no viewport), shared by all monitors.
static func idle_texture() -> Texture2D:
	if _idle_tex == null:
		_idle_tex = ImageTexture.create_from_image(idle_image())
	return _idle_tex


static func idle_image() -> Image:
	const IW := 192
	const IH := 120
	var img = Image.create(IW, IH, false, Image.FORMAT_RGBA8)
	var top = Color("#3d8fc4")
	var bot = Color("#1b4f7a")
	for y in IH:
		img.fill_rect(Rect2i(0, y, IW, 1), top.lerp(bot, float(y) / IH))
	# Taskbar, start button, clock.
	img.fill_rect(Rect2i(0, IH - 8, IW, 8), Color("#d9dde3"))
	img.fill_rect(Rect2i(2, IH - 7, 22, 6), Color("#c3cad2"))
	img.fill_rect(Rect2i(4, IH - 6, 4, 4), Color("#2d6fb8"))
	img.fill_rect(Rect2i(IW - 18, IH - 6, 14, 4), Color("#5b6672"))
	# Launcher icons down the left.
	var icons = [Color("#12161c"), Color("#4f7a3a"), Color("#f2b179"), Color("#cfe6f2"), Color("#fbfbf7"), Color("#d64541")]
	for k in icons.size():
		img.fill_rect(Rect2i(7, 5 + k * 18, 12, 10), icons[k])
		img.fill_rect(Rect2i(5, 16 + k * 18, 16, 1), Color(1, 1, 1, 0.8))
	# The faint whoop logo in the middle of the wallpaper.
	var cx = 120
	var cy = 52
	var logo = Color(1, 1, 1, 1).lerp(top.lerp(bot, 0.45), 0.75)
	for k in 4:
		var a = PI * 0.25 + k * PI * 0.5
		var px = cx + int(cos(a) * 15.0)
		var py = cy + int(sin(a) * 15.0)
		for t in 16:
			var u = t / 16.0
			img.set_pixel(int(lerpf(cx, px, u)), int(lerpf(cy, py, u)), logo)
		for t in 56:
			var b = t * TAU / 56.0
			img.set_pixel(px + int(cos(b) * 8.0), py + int(sin(b) * 8.0), logo)
	img.fill_rect(Rect2i(cx - 5, cy - 5, 11, 11), logo)
	img.fill_rect(Rect2i(cx - 22, cy + 30, 44, 4), logo)
	img.generate_mipmaps()
	return img
