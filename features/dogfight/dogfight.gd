extends Node3D
## WHOOP CLUB DOGFIGHTS (group "dogfight"): the ways in, and the keeper of
## the player's state while they are inside.
##
## The Sutherlin Whoop Club keeps a gym dressed as a whoop arena: eight matches
## against club pilots, pickups, an exhibition mode and a trophy. It is open
## all day, every day, to anyone who can fly to a door: no story step, tool,
## crystal or video-link requirement. There are two roll-up doors with a neon
## DOGFIGHT sign: one by the home pad (always inside the home relay's
## coverage, so a fresh save can use it straight after training) and one on
## the side of Sutherlin Elementary's gym (features/town). Once a door has
## been found, the pause menu has "Dogfight arena" too.
##
## At world load this node builds nothing and only looks for the town once a
## second; each door is a handful of nodes (the home one placed once the
## terrain can be queried, the gym one when the town has its gym).
## The arena itself (arena.gd) is built when the player flies in, 1400 m up
## where nothing else is, and freed when they leave.
##
## Inside, nothing counts outside: the power cell is held full, the props
## cannot be damaged, only the airsoft gun fires, the video link is perfect,
## the spawners and the weather are held off. Leaving puts all of it back
## exactly and returns the drone to where it came in.
##
## Saved in drone.inventory["dogfight"]:
##   {"found": bool, "levels": {id: {"wins", "stars", "best", "tier", "easy_wins"}},
##    "trophy": bool, "exhibition_best": int, "difficulty": Arcade's level,
##    "venue": Arcade's place, "ladder_level": the Challenges page's level
##    (-1 or missing: each match at its own)}
## (easy_wins: wins below the level a match's reward needs; they open the next
## match and nothing else. Older saves have neither key: nothing to migrate.)

const Arena = preload("res://features/dogfight/arena.gd")
const Kit = preload("res://features/dogfight/mesh_kit.gd")
const Data = preload("res://features/dogfight/arena_data.gd")
const Whoop = preload("res://features/dogfight/whoop.gd")
const Pickups = preload("res://features/dogfight/pickups.gd")
const UiTheme = preload("res://features/frontend/ui_theme.gd")
const L = preload("res://features/town/town_layout.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const ImpactFx = preload("res://features/combat/impact_fx.gd")
const BulletScript = preload("res://bullet.gd")

const KEY := "dogfight"
const ALTITUDE := 1400.0
const DOOR_Z := -6.0              # along the gym's side wall, from its centre
const GYM_HALF_W := 11.5

var world: Node = null
var drone: RigidBody3D = null
var arena: Node3D = null
var mode := "outside"             # outside, entering, inside, leaving
var doors: Array = []             # {"xf": world Transform3D (origin on the wall at floor level, +z out), "node", "trophy", "kind"}
var has_door := false             # the gym door is placed (or given up on)
var has_home_door := false
var pause_button: Button = null
var _poll := 2.0
var _waited := 0.0
var _msg_cd := 0.0
var _ret := {}
var _fade_layer: CanvasLayer = null
var _fade: ColorRect = null
var _relay = null
var _join_lobby := 0              # a Steam lobby to join (an invite accepted, "Join game" in the friends list, or the launch line)
var _join_t := 0.0


func _ready() -> void:
	add_to_group("dogfight")
	process_physics_priority = -20      # before drone.gd: the cell is topped up before it is drawn on
	set_process(false)
	world = get_parent()
	while world != null and world.name != "world":
		world = world.get_parent()
	_listen_for_invites()


## Steam (if it is there): an invite accepted while the game is running arrives
## as a signal; one accepted before it was started arrives on the launch line
## as "+connect_lobby <id>". Either way the player is taken into the arena and
## joined as soon as they are free to go (_join_pending).
func _listen_for_invites() -> void:
	if Engine.has_singleton("Steam"):
		var st = Engine.get_singleton("Steam")
		if st.has_signal("join_requested"):
			st.connect("join_requested", func(lobby, _friend = 0): _want_lobby(int(lobby)))
	var args = OS.get_cmdline_args() + OS.get_cmdline_user_args()
	for i in args.size() - 1:
		if str(args[i]) == "+connect_lobby" and str(args[i + 1]).is_valid_int():
			_want_lobby(int(args[i + 1]))


func _want_lobby(id: int) -> void:
	if id != 0:
		_join_lobby = id
		_join_t = 0.0


func _join_pending(delta: float) -> void:
	_join_t += delta
	if _join_t > 90.0:
		_join_lobby = 0           # never got free: let it go
		return
	if mode == "outside":
		if blocked_reason() == "":
			try_enter(true)
		elif _msg_cd <= 0.0:
			_msg_cd = 6.0
			_toast("Invite waiting: " + blocked_reason())
	elif mode == "inside" and arena != null and is_instance_valid(arena) and arena.state == "board":
		var id = _join_lobby
		_join_lobby = 0
		arena.online_join_steam(id)


func state() -> Dictionary:
	if drone == null or not (drone.get("inventory") is Dictionary):
		return {}
	if not (drone.inventory.get(KEY) is Dictionary):
		drone.inventory[KEY] = {"found": false, "levels": {}}
	return drone.inventory[KEY]


func is_inside() -> bool:
	return mode == "inside"


## Ladder matches won, of how many (for pages and tests).
func cleared() -> int:
	var n = 0
	var lv = state().get("levels")
	if lv is Dictionary:
		for l in Data.LEVELS:
			if lv.get(l.id) is Dictionary and int(lv[l.id].get("wins", 0)) > 0:
				n += 1
	return n


func _physics_process(delta: float) -> void:
	if drone == null:
		if world == null:
			return
		var d = world.get_node_or_null("drone")
		if d == null or not (d.get("inventory") is Dictionary):
			return
		if d.get("tutorial_mode"):
			set_physics_process(false)
			return
		drone = d
		_install_pause_button()
		return
	_msg_cd = maxf(0.0, _msg_cd - delta)
	if _join_lobby != 0:
		_join_pending(delta)
	match mode:
		"outside":
			_outside(delta)
		"inside":
			# Carried out of the hall by something else (fast travel, a respawn, a story jump): the arena is over.
			if arena != null and is_instance_valid(arena) and drone.global_position.distance_to(arena.global_position) > arena.half.length() + 60.0:
				abandon()
			else:
				_hold(delta)


# =============================================================================
# The way in
# =============================================================================

func _outside(delta: float) -> void:
	if not has_door or not has_home_door:
		_poll -= delta
		if _poll <= 0.0:
			_poll = 1.0
			_waited += 1.0
			if not has_home_door:
				_home_door()
			if not has_door:
				_find_door()
	var st = state()
	for dr in doors:
		var lp = (dr.xf as Transform3D).affine_inverse() * drone.global_position
		if absf(lp.x) > 45.0 or absf(lp.z) > 45.0:
			continue
		if not bool(st.get("found", false)) and lp.length() < 12.0 and not _training():
			st["found"] = true
			_toast("Whoop Club Dogfights: open all day, every day. Fly in through the roll-up door.", 6.0)
			if drone.has_method("save_game"):
				drone.save_game()
		if bool(st.get("trophy", false)) and dr.trophy == null:
			_build_trophy(dr)
		if absf(lp.x) < 1.25 and lp.y > 0.05 and lp.y < 2.35 and lp.z > -0.3 and lp.z < 0.8:
			if not try_enter(false, dr):
				# Not now: nudge the drone back out of the doorway.
				drone.linear_velocity = dr.xf.basis.z * 3.0 + Vector3(0, 0.5, 0)
			return


## The gym's frame from the town's door openings; the roll-up door goes on
## its plain side wall (the one opposite the side door).
func _find_door() -> void:
	var town = get_tree().get_first_node_in_group("town")
	if town != null and town.get("openings") is Array and not town.openings.is_empty() and town.get("xform") is Transform3D:
		var south = null
		var north = null
		var side = null
		for o in town.openings:
			match str(o[4]):
				"gym south doors":
					south = o
				"gym north doors":
					north = o
				"gym side door":
					side = o
		if south != null and north != null and side != null:
			var centre: Vector3 = ((south[0] as Vector3) + (north[0] as Vector3)) * 0.5 - Vector3(0, 1.3, 0)
			var z_axis: Vector3 = (south[1] as Vector3).normalized()
			var out: Vector3 = -(side[1] as Vector3).normalized()
			var at = centre + out * GYM_HALF_W + z_axis * DOOR_Z
			var xf: Transform3D = town.xform
			var n = (xf.basis * out).normalized()
			_place_door(Transform3D(Basis(Vector3.UP.cross(n).normalized(), Vector3.UP, n), xf * at))
			return
		if str(town.get("state")) == "ready" or str(town.get("state")) == "failed":
			has_door = true        # a town without a gym: the home door is the way in
		return
	if _waited > 120.0 or (town != null and str(town.get("state")) == "failed"):
		has_door = true


## The club's own door by the home pad: always inside the home relay's
## coverage, so the arena never needs a video upgrade or a restored tower.
## Offsets from the pad, best first: on its open side, away from the job
## givers, the race gate and the shop (which stand to the other side).
const HOME_SPOTS := [Vector2(-8.0, 15.0), Vector2(7.0, 16.0), Vector2(-15.0, 9.0), Vector2(0.0, 19.0), Vector2(14.0, 14.0)]

func _home_door() -> void:
	var spawn = world.get("spawn")
	if spawn == null or not TQ.available():
		return
	var sp: Vector3 = spawn.global_position
	var shop = get_tree().get_first_node_in_group("hobby_shop")
	var best = null
	var best_s = INF
	for o in HOME_SPOTS:
		var at = Vector3(sp.x + o.x, 0.0, sp.z + o.y)
		var hs = []
		for k in [Vector2(0, 0), Vector2(2, 0), Vector2(-2, 0), Vector2(0, 3), Vector2(0, -1)]:
			hs.append(TQ.surface_height(at.x + k.x, at.z + k.y))
		var lo = INF
		var hi = -INF
		var bad = false
		for h in hs:
			if is_nan(h):
				bad = true
				break
			lo = minf(lo, h)
			hi = maxf(hi, h)
		if bad:
			return                 # terrain not ready yet: try again in a second
		var score = hi - lo
		if absf(hi - sp.y) > 6.0:
			score += 10.0
		if shop is Node3D and Vector2(shop.global_position.x - at.x, shop.global_position.z - at.z).length() < 12.0:
			score += 10.0
		for pn in get_tree().get_nodes_in_group("people"):
			if pn is Node3D and Vector2(pn.global_position.x - at.x, pn.global_position.z - at.z).length() < 7.0:
				score += 10.0
				break
		score += 0.05 * HOME_SPOTS.find(o)
		if score < best_s:
			best_s = score
			best = Vector3(at.x, hi + 0.05, at.z)
	has_home_door = true
	if best == null:
		return
	var n = sp - best
	n.y = 0.0
	n = n.normalized()
	_place_door(Transform3D(Basis(Vector3.UP.cross(n).normalized(), Vector3.UP, n), best), true)


func _place_door(xf: Transform3D, standalone := false) -> void:
	if not standalone:
		has_door = true
	var entrance = Node3D.new()
	entrance.name = "dogfight_door_home" if standalone else "dogfight_door_gym"
	add_child(entrance)
	entrance.global_transform = xf
	var k = Kit.new()
	var steel = Color("#6a737c")
	var dark = Color("#22262c")
	# How far the ground outside is below the gym floor: a loading dock covers it.
	var out_pt = xf * Vector3(0, 0, 1.6)
	var g = TQ.surface_height(out_pt.x, out_pt.z) if TQ.available() else NAN
	var drop = 0.0 if is_nan(g) else clampf(xf.origin.y - g, 0.0, 3.0)
	if drop > 0.12:
		k.box("matte", Vector3(0, -drop * 0.5 - 0.02, 0.9), Vector3(4.2, drop + 0.04, 1.8), Color("#a8a59d"))
		for i in 7:
			k.box("matte", Vector3(-1.8 + i * 0.6, -0.01, 1.74), Vector3(0.3, 0.03, 0.12), Color("#e8c22a") if i % 2 == 0 else dark, Basis.IDENTITY, 1.0)
	if standalone:
		# No gym wall here: the door stands in a little brick gable of its own.
		k.kind = Kit.K_BRICK
		k.box("matte", Vector3(0, 2.3, -0.16), Vector3(4.4, 4.6 + drop * 2.0, 0.3), Color("#9a5442"))
		k.kind = Kit.K_STEEL
		k.box("matte", Vector3(0, 4.68, -0.16), Vector3(4.7, 0.16, 0.5), Color("#56616a"))
	# Frame, roller housing, the door rolled most of the way up.
	k.kind = Kit.K_STEEL
	for sx in [-1.0, 1.0]:
		k.box("matte", Vector3(sx * 1.5, 1.45, 0.14), Vector3(0.2, 2.9, 0.3), steel)
	k.box("matte", Vector3(0, 3.05, 0.2), Vector3(3.3, 0.42, 0.42), steel, Basis.IDENTITY, 0.7)
	# The corrugated roller door, rolled most of the way up, and its guide rails.
	k.kind = Kit.K_RIBBED
	k.box("matte", Vector3(0, 2.6, 0.09), Vector3(2.8, 0.52, 0.05), Color("#aab3ba"), Basis.IDENTITY, 0.8)
	k.kind = Kit.K_STEEL
	k.box("matte", Vector3(0, 2.33, 0.1), Vector3(2.8, 0.05, 0.08), Color("#3a4046"), Basis.IDENTITY, 1.0)
	for sx in [-1.0, 1.0]:
		k.box("matte", Vector3(sx * 1.38, 1.2, 0.1), Vector3(0.05, 2.35, 0.07), Color("#3a4046"), Basis.IDENTITY, 1.0)
	k.box("matte", Vector3(0, 0.02, 0.5), Vector3(2.8, 0.04, 1.0), Color("#4a5056"))
	k.kind = Kit.K_PAINT
	# The doorway itself: a glow you fly into.
	k.quad("glow_dim", Vector3(-1.4, 0.04, 0.03), Vector3(1.4, 0.04, 0.03), Vector3(1.4, 2.36, 0.03), Vector3(-1.4, 2.36, 0.03), Vector3(0, 0, 1),
		Color(0.1, 0.75, 0.9), null, Color(0.85, 0.15, 0.6), Color(0.85, 0.15, 0.6))
	for i in 5:
		k.box("glow", Vector3(0, 0.3 + i * 0.44, 0.05), Vector3(2.5 - i * 0.2, 0.02, 0.01), Color(1, 1, 1), Basis.IDENTITY, 1.0)
	# The neon sign.
	k.box("matte", Vector3(0, 3.95, 0.12), Vector3(3.9, 1.15, 0.1), dark, Basis.IDENTITY, 0.9)
	for sy in [-1.0, 1.0]:
		k.box("glow", Vector3(0, 3.95 + sy * 0.54, 0.19), Vector3(3.8, 0.04, 0.03), Color(0.2, 0.95, 1.0), Basis.IDENTITY, 1.0)
	for sx in [-1.0, 1.0]:
		k.box("glow", Vector3(sx * 1.9, 3.95, 0.19), Vector3(0.04, 1.1, 0.03), Color(0.2, 0.95, 1.0), Basis.IDENTITY, 1.0)
	# A sandwich board beside it.
	for s in [-1.0, 1.0]:
		k.box("matte", Vector3(2.6, 0.55, 0.9 + s * 0.16), Vector3(0.7, 1.1, 0.04), Color("#f4f1ea"), Basis(Vector3.RIGHT, -s * 0.28))      # an A-frame: tops lean together
	var mi = k.instance("door")
	mi.layers = 1
	mi.visibility_range_end = 400.0
	entrance.add_child(mi)
	var title = _label(entrance, "DOGFIGHT", Vector3(0, 4.08, 0.2), 0.0068, Color(1.0, 0.25, 0.65), 96)
	title.outline_size = 10
	title.outline_modulate = Color(0.45, 0.05, 0.3)
	_label(entrance, "SUTHERLIN WHOOP CLUB  ·  OPEN ALL DAY, EVERY DAY", Vector3(0, 3.56, 0.2), 0.0026, Color(0.5, 0.95, 1.0), 48)
	var sb = _label(entrance, "ALWAYS\nOPEN\nfly on in", Vector3(2.6, 0.55, 1.1), 0.0026, Color(0.15, 0.15, 0.2), 48)
	sb.rotation.x = -0.28
	var lamp = OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.4, 0.75)
	lamp.light_energy = 1.4
	lamp.omni_range = 7.0
	lamp.shadow_enabled = false
	lamp.position = Vector3(0, 3.2, 1.4)
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 60.0
	lamp.distance_fade_length = 20.0
	entrance.add_child(lamp)
	var body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	entrance.add_child(body)
	var shapes = [[Vector3(-1.5, 1.45, 0.14), Vector3(0.2, 2.9, 0.3)], [Vector3(1.5, 1.45, 0.14), Vector3(0.2, 2.9, 0.3)],
		[Vector3(0, 3.35, 0.18), Vector3(3.9, 2.3, 0.42)], [Vector3(2.6, 0.55, 0.9), Vector3(0.7, 1.1, 0.5)]]
	if drop > 0.12:
		shapes.append([Vector3(0, -drop * 0.5 - 0.02, 0.9), Vector3(4.2, drop + 0.04, 1.8)])
	if standalone:
		shapes.append([Vector3(0, 2.3, -0.16), Vector3(4.4, 4.6, 0.3)])
	for s in shapes:
		var cs = CollisionShape3D.new()
		var b = BoxShape3D.new()
		b.size = s[1]
		cs.shape = b
		cs.position = s[0]
		body.add_child(cs)
	doors.append({"xf": xf, "node": entrance, "trophy": null, "kind": "home" if standalone else "gym"})
	print("[dogfight] ", "home" if standalone else "gym", " door at ", xf.origin)


func _label(entrance: Node3D, text: String, at: Vector3, px: float, col: Color, size: int) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.modulate = col
	l.outline_size = 0
	l.position = at
	l.visibility_range_end = 160.0
	entrance.add_child(l)
	return l


## The champion's cup, on a plinth by a door.
func _build_trophy(dr: Dictionary) -> void:
	var entrance: Node3D = dr.node
	var trophy = Node3D.new()
	trophy.name = "trophy"
	trophy.position = Vector3(-2.7, 0.0, 0.9)
	entrance.add_child(trophy)
	dr.trophy = trophy
	var k = Kit.new()
	var gold = Color("#f2c230")
	k.box("matte", Vector3(0, 0.45, 0), Vector3(0.6, 0.9, 0.6), Color("#e9e4d8"))
	k.box("matte", Vector3(0, 0.93, 0), Vector3(0.7, 0.06, 0.7), Color("#3a3c3f"))
	k.cyl("matte", Vector3(0, 0.96, 0), Vector3(0, 1.02, 0), 0.16, gold, 12)
	k.cyl("matte", Vector3(0, 1.02, 0), Vector3(0, 1.2, 0), 0.035, gold, 8)
	k.cyl("matte", Vector3(0, 1.2, 0), Vector3(0, 1.5, 0), 0.07, gold, 12, true, 0.2, gold.lightened(0.3))
	for sx in [-1.0, 1.0]:
		k.torus("matte", Vector3(sx * 0.22, 1.36, 0), Basis.IDENTITY, 0.08, 0.018, gold, 10, 4)
	var flat = Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
	for sx in [-1.0, 1.0]:      # a tiny golden whoop on top
		for sz in [-1.0, 1.0]:
			k.torus("glow_dim", Vector3(sx * 0.07, 1.6, sz * 0.07), flat, 0.05, 0.012, gold, 10, 4)
	k.sphere("glow_dim", Vector3(0, 1.61, 0), 0.04, gold, 6, 3)
	var mi = k.instance("cup")
	mi.layers = 1
	mi.visibility_range_end = 200.0
	trophy.add_child(mi)
	var who = str(drone.inventory.get("name", "Tiny Drone")) if drone != null else ""
	_label(trophy, "WHOOP CLUB\nCHAMPION\n" + who, Vector3(0, 0.5, 0.31), 0.0022, Color(0.2, 0.18, 0.12), 48)


# =============================================================================
# Going in and coming out
# =============================================================================

func _training() -> bool:
	var tr = get_tree().get_first_node_in_group("training")
	return tr != null and tr.has_method("is_active") and tr.is_active()


## "" if the arena can be entered now, else why not. Only passing
## situations (a chase, a fight, a job in hand, a lesson): never the story,
## the gear, the crystals or the hour.
func blocked_reason() -> String:
	if drone == null or not is_instance_valid(drone) or mode != "outside":
		return "Not now."
	if bool(drone.get("dead")):
		return "Not right now."
	var wanted = get_tree().get_first_node_in_group("wanted")
	if wanted and wanted.has_method("get_status") and int(wanted.get_status().get("stars", 0)) > 0:
		return "The club keeps the door shut while the sheriff is after you."
	if world.get("boss_life") != null:
		return "Not during the mothership fight."
	var camp = world.get_node_or_null("campaign")
	if camp != null and int(camp.get("fs_state")) != 0:
		return "Not while the video link is down."
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui != null:
		if ui.has_method("carrying_text") and ui.carrying_text() != "":
			return "Drop what you are carrying first."
		if ui.get("activities") is Dictionary and not ui.activities.is_empty():
			return "Finish what you are doing first."
	if _training():
		return "Finish flight training first."
	var story = get_tree().get_first_node_in_group("story")
	if story != null and story.get("bosses") != null and story.bosses.get("fight") != null:
		return "Not in the middle of a showdown."
	if drone.has_meta("claw_hanging") and bool(drone.get_meta("claw_hanging")):
		return "Let go with the claw first."
	return ""


func try_enter(from_menu := false, dr = null) -> bool:
	if mode != "outside" or drone == null:
		return false
	var why = blocked_reason()
	if why != "":
		if _msg_cd <= 0.0:
			_msg_cd = 3.0
			_toast(why)
		return false
	_enter(from_menu, dr)
	return true


func _enter(from_menu: bool, dr = null) -> void:
	mode = "entering"
	var back: Transform3D = drone.global_transform
	if not from_menu and dr != null:
		var n: Vector3 = dr.xf.basis.z
		# Just above the ground outside the door, facing away from it (low,
		# so settling back down cannot chip a prop).
		var at: Vector3 = (dr.xf as Transform3D) * Vector3(0, 0.45, 3.2)
		var g = TQ.surface_height(at.x, at.z) if TQ.available() else NAN
		if not is_nan(g) and absf(g - at.y) < 4.0:
			at.y = g + 0.4
		back = Transform3D(Basis(Vector3.UP, atan2(-n.x, -n.z)), at)
	_ret = {"back": back}
	drone.freeze = true
	await _fade_to(1.0, 0.3)
	if not is_inside_tree() or drone == null or not is_instance_valid(drone):
		return
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.last_velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not is_inside_tree():
		return
	_borrow()
	var origin = Vector3(snappedf(back.origin.x, 1.0), snappedf(back.origin.y + ALTITUDE, 1.0), snappedf(back.origin.z, 1.0))
	arena = Arena.new()
	arena.name = "dogfight_arena"
	world.add_child(arena)
	arena.global_position = origin
	arena.setup(self, world, drone, state())
	arena.leave_requested.connect(leave)
	_add_relay(origin + Vector3(0, 6, 0))
	mode = "inside"
	set_process(true)
	_process(0.0)
	arena.open_board()
	_fade_to(0.0, 0.4)
	print("[dogfight] entered, arena at ", origin)


## Everything of the player's that the arena holds still or switches off,
## remembered so leave() can put it back.
func _borrow() -> void:
	_ret["power"] = drone.power_cell
	_ret["extra"] = drone.extra_power_cell
	_ret["using"] = drone.inventory.get("using", "gun")
	_ret["far"] = drone.camera.far
	drone.camera.far = 160.0
	var viewer = drone.camera.get_node_or_null("VoxelViewer")
	if viewer != null:
		# The terrain keeps streaming round where the player left it, so the
		# way back is instant (and nothing loads under the arena for nobody).
		_ret["viewer"] = [viewer, viewer.transform]
		viewer.top_level = true
	_ret["lights"] = []
	for c in world.get_children():
		if c is DirectionalLight3D:
			_ret.lights.append([c, c.light_cull_mask])
			c.light_cull_mask &= ~Kit.LAYER
	var env: Environment = world.env.environment if world.get("env") != null else null
	if env != null:
		_ret["env"] = [env.ambient_light_sky_contribution, env.fog_density, env.volumetric_fog_density]
	var wx = get_tree().get_first_node_in_group("weather")
	_ret["weather"] = {}
	if wx != null:
		for k in ["rain_drain", "wind_coupling"]:
			if k in wx:
				_ret.weather[k] = wx.get(k)
				wx.set(k, 0.0)
	var props = get_tree().get_first_node_in_group("prop_damage")
	if props != null:
		# Club props for the night: the player's own cannot be chipped in here.
		_ret["props"] = props
		props.set_physics_process(false)
		if props.has_method("_update_rattle"):
			props._update_rattle(0.0, 0.0)
	var camp = world.get_node_or_null("campaign")
	if camp != null:
		_ret["relays"] = [camp.get("last_relay"), camp.get("last_ground_relay")]


func _add_relay(at: Vector3) -> void:
	var camp = world.get_node_or_null("campaign")
	if camp == null or not (camp.get("relays") is Array):
		return
	# The club's own video relay in the rafters: a perfect picture everywhere
	# in the hall (as features/bosses does for its arenas).
	_relay = {"id": "dogfight_arena", "name": "Whoop Club VTX", "kind": "arena", "pos": at, "range": 600.0,
		"up_k": 1.0, "down_k": 1.0, "depth": false, "active": true, "respawn": at, "node": null, "placed": true, "cost": 0, "tries": 0}
	camp.relays.append(_relay)
	if "signal_value" in camp:
		camp.signal_raw = 1.0
		camp.signal_value = 1.0
		camp.lost_time = 0.0


func _hold(_delta: float) -> void:
	if arena == null or not is_instance_valid(arena):
		return
	drone.power_cell = drone.max_power_cell
	drone.extra_power_cell = _ret.get("extra", drone.extra_power_cell)
	if drone.inventory.get("using", "gun") != "gun":
		drone.inventory["using"] = "gun"
	for n in ["spawner", "Spawner"]:
		var sp = world.get_node_or_null(n)
		if sp != null and "spawn_counter" in sp:
			sp.spawn_counter = maxf(sp.spawn_counter, 5.0)
	var now = Time.get_ticks_msec() / 1000.0
	if float(world.get_meta("boss_cooldown_until", 0.0)) < now + 30.0:
		world.set_meta("boss_cooldown_until", now + 60.0)
	if drone.dead:
		drone.dead = false


## Lighting: the hall has its own lamps, whatever the hour or the weather
## outside (world.gd writes these every frame, before this runs).
func _process(_delta: float) -> void:
	if mode != "inside" or world == null or world.get("env") == null:
		return
	var env: Environment = world.env.environment
	var dark = arena.dark if arena != null and is_instance_valid(arena) else 0.0
	env.ambient_light_sky_contribution = 0.0
	var g = arena.geo if arena != null and is_instance_valid(arena) else null
	env.ambient_light_color = g.ambient_color if g != null else Color(0.74, 0.76, 0.82)
	env.ambient_light_energy = lerpf(g.ambient_energy, g.ambient_dark, dark) if g != null else lerpf(0.68, 0.06, dark)
	env.fog_density = 0.0
	env.volumetric_fog_density = 0.0
	if world.get("sun") != null:
		world.sun.shadow_enabled = false      # nothing of the valley's is in view from in here (world.gd switches it back each frame outside)
	var moon = world.get("moon")
	if moon != null and moon.light_cull_mask & Kit.LAYER:
		_ret.lights.append([moon, moon.light_cull_mask])
		moon.light_cull_mask &= ~Kit.LAYER


func leave() -> void:
	if mode != "inside":
		return
	mode = "leaving"
	if get_tree().paused:
		get_tree().paused = false
	await _fade_to(1.0, 0.3)
	if not is_inside_tree():
		return
	_teardown()
	var back: Transform3D = _ret.back
	drone.freeze = true
	drone.global_transform = back
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.last_velocity = Vector3.ZERO
	drone.motor_thrust = 0.0
	drone.spawn_grace = 2.0
	drone.reset_physics_interpolation()
	# Hold it until there is ground under it again (the town streams by distance).
	var t = 0.0
	while t < 3.0:
		await get_tree().physics_frame
		if not is_inside_tree():
			return
		t += get_physics_process_delta_time()
		var q = PhysicsRayQueryParameters3D.create(back.origin, back.origin - Vector3(0, 40.0, 0), 1, [drone.get_rid()])
		if t > 0.25 and not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			break
	drone.freeze = false
	drone.last_velocity = Vector3.ZERO
	var props = _ret.get("props")
	_ret = {}
	mode = "outside"
	if props != null and is_instance_valid(props):
		# The player's own props count again once the drone has settled.
		_props_back(props)
	if drone.has_method("save_game"):
		drone.save_game()
	_fade_to(0.0, 0.4)
	print("[dogfight] left")


## Out of the arena where the drone now is (it has been taken somewhere else,
## or is about to be): everything borrowed is given back, nothing is moved.
func abandon() -> void:
	if mode != "inside":
		return
	_teardown()
	var props = _ret.get("props")
	_ret = {}
	mode = "outside"
	if props != null and is_instance_valid(props):
		_props_back(props)
	print("[dogfight] abandoned")


func _props_back(props: Node) -> void:
	await get_tree().create_timer(1.2, false, true).timeout
	if is_instance_valid(props) and mode == "outside":
		if "_prev_v" in props and drone != null and is_instance_valid(drone):
			props._prev_v = drone.linear_velocity
		props.set_physics_process(true)


## Frees the arena and gives back everything _borrow() took.
func _teardown() -> void:
	set_process(false)
	if arena != null and is_instance_valid(arena):
		# The real gun leaves its own litter in the world (impact sparks,
		# scorch decals, rounds in flight): sweep up what is in the hall.
		var bh = Vector3(maxf(arena.half.x, 20.0) + 6.0, 0.0, maxf(arena.half.z, 12.0) + 6.0)
		var box = AABB(arena.global_position + Vector3(-bh.x, -4, -bh.z), Vector3(bh.x * 2.0, 26, bh.z * 2.0))
		for c in world.get_children():
			if c is Node3D and (c is Decal or c.get_script() == ImpactFx or c.get_script() == BulletScript) and box.has_point(c.global_position):
				c.queue_free()
		arena.queue_free()
		if arena.get_parent() != null:
			arena.get_parent().remove_child(arena)
	arena = null
	Kit.clear_cache()
	Whoop.clear_cache()
	Pickups.clear_cache()
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui != null and ui.has_method("clear_activity"):
		ui.clear_activity("dogfight")
	if drone == null or not is_instance_valid(drone):
		return
	drone.set_physics_process(true)
	drone.power_cell = _ret.get("power", drone.power_cell)
	drone.extra_power_cell = _ret.get("extra", drone.extra_power_cell)
	drone.inventory["using"] = _ret.get("using", "gun")
	drone.camera.far = _ret.get("far", drone.camera.far)
	if _ret.has("viewer") and is_instance_valid(_ret.viewer[0]):
		_ret.viewer[0].top_level = false
		_ret.viewer[0].transform = _ret.viewer[1]
	for l in _ret.get("lights", []):
		if is_instance_valid(l[0]):
			l[0].light_cull_mask = l[1]
	if _ret.has("env") and world.get("env") != null:
		var env: Environment = world.env.environment
		env.ambient_light_sky_contribution = _ret.env[0]
		env.fog_density = _ret.env[1]
		env.volumetric_fog_density = _ret.env[2]
	var wx = get_tree().get_first_node_in_group("weather")
	if wx != null:
		for k in _ret.get("weather", {}):
			wx.set(k, _ret.weather[k])
	var camp = world.get_node_or_null("campaign")
	if camp != null and _relay != null:
		camp.relays.erase(_relay)
		if _ret.has("relays"):
			camp.last_relay = _ret.relays[0]
			camp.last_ground_relay = _ret.relays[1]
		if camp.get("best_relay") == _relay:
			camp.best_relay = null
	_relay = null


func _exit_tree() -> void:
	if mode == "inside" or mode == "leaving":
		if get_tree() != null and world != null and is_instance_valid(world):
			_teardown()


func _fade_to(alpha: float, secs: float) -> void:
	if _fade_layer == null:
		_fade_layer = CanvasLayer.new()
		_fade_layer.layer = 60
		_fade_layer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_fade_layer)
		_fade = ColorRect.new()
		_fade.color = Color(0, 0, 0, 0)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fade_layer.add_child(_fade)
	var tw = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.set_ignore_time_scale(true)
	tw.tween_property(_fade, "color:a", alpha, secs)
	await tw.finished


# =============================================================================
# Results, rewards, the pause menu
# =============================================================================

## arena.gd reports every finished match here (it has already written the
## record into state()).
func on_result(res: Dictionary) -> void:
	if drone == null or not (drone.inventory is Dictionary):
		return
	var reward = int(res.get("reward", 0))
	if reward > 0:
		drone.inventory["crystals"] = int(float(drone.inventory.get("crystals", 0))) + reward
	if drone.has_method("save_game"):
		drone.save_game()
	get_tree().call_group("achievements", "on_dogfight_result", res)
	if bool(res.get("champion", false)):
		print("[dogfight] ladder complete")


func _toast(text: String, secs := 0.0) -> void:
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui != null and ui.has_method("toast"):
		ui.toast(text, secs)
	elif world != null and world.has_method("message"):
		world.message(text)


## One more row in the pause menu (added from here: pause_screen.gd is not
## touched): "Dogfight arena" once a door has been found, "Leave the
## dogfight arena" while inside.
func _install_pause_button() -> void:
	var ps = world.get_node_or_null("pause_screen")
	if ps == null or not (ps.get("menu") is VBoxContainer) or ps.get("travel_button") == null:
		return
	pause_button = UiTheme.button("Dogfight arena", 26)
	pause_button.name = "dogfight"
	pause_button.custom_minimum_size.y = 50
	pause_button.visible = false
	ps.menu.add_child(pause_button)
	ps.menu.move_child(pause_button, ps.travel_button.get_index() + 1)
	pause_button.pressed.connect(_on_pause_button.bind(ps))
	pause_button.mouse_entered.connect(func():
		if pause_button.is_visible_in_tree() and not pause_button.disabled:
			pause_button.grab_focus())
	ps.visibility_changed.connect(_on_pause_shown.bind(ps))


func _on_pause_shown(ps) -> void:
	if not ps.visible or pause_button == null:
		return
	var inside = mode == "inside"
	pause_button.visible = inside or bool(state().get("found", false))
	if not pause_button.visible:
		return
	var why = "" if inside else blocked_reason()
	pause_button.text = "Leave the dogfight arena" if inside else ("Dogfight arena" if why == "" else "Dogfight arena (not now)")
	pause_button.disabled = why != ""
	if inside:
		# Nothing from outside is usable in the hall.
		for n in ["travel_button", "beacon_button", "battery_button", "prop_button", "training_button"]:
			var b = ps.get(n)
			if b is Button:
				b.visible = false
	var vis = []
	for c in ps.menu.get_children():
		if c is Button and c.visible:
			vis.append(c)
	UiTheme.chain_focus(vis)


func _on_pause_button(ps) -> void:
	if ps.has_method("set_paused"):
		ps.set_paused(false)
	if mode == "inside":
		leave()
	else:
		try_enter(true)
