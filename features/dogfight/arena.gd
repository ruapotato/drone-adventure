extends Node3D
## The dogfight arena itself (group "dogfight_arena"): the gym, the whoops in
## it and the match being flown. Built by features/dogfight/dogfight.gd when
## the player comes in and freed when they leave; nothing here exists
## otherwise. Also runs without a world or a drone (`auto`, `bot_seat`), which
## is how the headless bots soak it.
##
## A match: board -> intro card -> countdown -> fight (-> round_end ->
## countdown ...) -> over -> result card -> board. Formats are in
## arena_data.gd. Everything is physics-timed, so it runs the same at any
## Engine.time_scale.

const Data = preload("res://features/dogfight/arena_data.gd")
const Geo = preload("res://features/dogfight/arena_geo.gd")
const GeoMansion = preload("res://features/dogfight/arena_geo_mansion.gd")
const GeoNeon = preload("res://features/dogfight/arena_geo_neon.gd")
const Nav = preload("res://features/dogfight/nav.gd")
const Kit = preload("res://features/dogfight/mesh_kit.gd")
const Whoop = preload("res://features/dogfight/whoop.gd")
const NetPilot = preload("res://features/dogfight/net_pilot.gd")
## The one trained network every pilot flies with, in every venue: the general
## net, trained for any space and any gun (tools/dogfight_rl). How hard it is to
## beat is the difficulty setting's handicap (net_pilot.gd), never a different
## brain. (BEST_NET can name another weights file for one venue; none does. In
## the gym the older Mk II beat it 34 matches to 26: too close to be worth a
## second net.)
const GENERAL_NET := "res://features/dogfight/nets/general_net.json"
const BEST_NET := {}
const PlayerFighter = preload("res://features/dogfight/player_fighter.gd")
const Pellets = preload("res://features/dogfight/pellets.gd")
const Pickups = preload("res://features/dogfight/pickups.gd")
const Hud = preload("res://features/dogfight/arena_hud.gd")
const Menu = preload("res://features/dogfight/arena_menu.gd")
const Telemetry = preload("res://features/dogfight/telemetry.gd")
const Remote = preload("res://features/dogfight/netplay/remote_fighter.gd")
const Session = preload("res://features/dogfight/netplay/session.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const BulletScript = preload("res://bullet.gd")

const SND := {
	"hit": preload("res://import/Audio/impactMetal_002.ogg"),
	"ko": preload("res://import/Audio/explosionCrunch_000.ogg"),
	"pickup": preload("res://import/Audio/laserRetro_002.ogg"),
	"shield": preload("res://import/Audio/forceField_001.ogg"),
	"emp": preload("res://import/Audio/lowFrequency_explosion_000.ogg"),
	"go": preload("res://import/Audio/laserRetro_004.ogg"),
	"win": preload("res://import/Audio/laserRetro_000.ogg"),
	"lose": preload("res://import/Audio/computerNoise_002.ogg"),
	"bounce": preload("res://import/Audio/impactMetal_004.ogg"),
}

signal match_over(result: Dictionary)
signal leave_requested

var manager = null
var world: Node = null
var drone: RigidBody3D = null
var progress := {}            # the saved state (dogfight.gd owns it)
var venue := "gym"            # which hall is built (arena_data.gd VENUES); set_venue() changes it
var rules: Dictionary = Data.rules("gym")     # that venue's rules: every pilot, the HUD and the pickups read these
var geo
var nav
var venue_root: Node3D = null # everything the venue's builder made (freed when the venue changes)
var half := Vector3(Geo.HX, 0, Geo.HZ)
var pellets
var pickups = null
var hud = null
var menu = null
var rng := RandomNumberGenerator.new()

var fighters: Array = []
var seat = null
var state := "idle"           # idle, board, intro, countdown, fight, round_end, over, result
var state_t := 0.0
var clock := 0.0              # seconds of fighting in this match
var level := {}
var level_i := -1
var format := ""
var auto := false             # no cards, no pauses (tests)
var net_random_pads := true   # see shuffle_pads()
var bot_seat := ""            # a pilot sheet flies the player's seat (tests)
var mute := false
var time_left := 0.0
var overtime := false
var round_n := 1
var seat_rounds := 0
var foe_rounds := 0
var lives_left := 0
## Arcade (exhibition): everyone gets the same launches, not only the seat.
## fighter instance id -> launches left; a fighter at 0 stays down.
var launches := {}
var winner = null
var won := false
var end_reason := ""
var last_result := {}
var zone_centre := Vector3.ZERO
var zone_owner = null         # who is scoring in the hoop right now (null: empty or contested)
var zone_contested := false
var shuttle_holder = null
var shuttle_pos := Vector3.ZERO      # world
var shuttle_node: Node3D = null
var shuttle_free_t := 0.0
var shuttle_cd := {}                 # fighter -> seconds before it may grab again
var dark := 0.0                      # 0 lit .. 1 lights out
var dark_t := 0.0
var lights_out := false
var hazard_a := 0.0
var wave_t := 0.0
var junior_n := 0
var feed: Array = []                 # [text, colour, seconds left]
var speech := []                     # [who, text, colour, seconds left]
var big_text := ""
var big_t := 0.0
var toast := []                      # [title, sub, colour, seconds left]
var _ray := PhysicsRayQueryParameters3D.new()
var _flashes: Array = []
var _flash_i := 0
var _puffs: Array = []
var _emp_ring: MeshInstance3D
var _emp_t := 0.0
var _players: Array = []
var _player_i := 0
var _ui_t := 0.0
var _count_shown := -1
var _pellet_hit := true
var _gone: Array = []                # knocked-out juniors waiting to be swept up
var telemetry = Telemetry.new()
var stat_ticks := 0
var stat_usec := 0
var stat_usec_max := 0
var stat_think_max := 0
# Online play (see the section near the end, and netplay/session.gd).
var online := ""              # "": on this computer only; "host" or "guest": a match over the network
var net = null                # netplay/session.gd, while its lobby or a match is up
var difficulty_override := -1 # an online match flies its club pilots at the host's setting, not the save's


func setup(p_manager, p_world: Node, p_drone, p_progress: Dictionary) -> void:
	manager = p_manager
	world = p_world
	drone = p_drone
	progress = p_progress
	add_to_group("dogfight_arena")
	process_physics_priority = -5
	rng.randomize()
	_build_venue(str(progress.get("venue", "gym")))
	pellets = Pellets.new()
	pellets.arena = self
	add_child(pellets)
	_ray.collision_mask = Geo.SOLID_LAYER
	_ray.collide_with_areas = false
	_ray.hit_from_inside = false
	_build_fx()
	hud = Hud.new()
	hud.arena = self
	add_child(hud)
	menu = Menu.new()
	menu.arena = self
	add_child(menu)
	menu.picked.connect(act)
	if world != null and drone != null:
		world.child_entered_tree.connect(_on_world_child)


func _exit_tree() -> void:
	if net != null and is_instance_valid(net):
		var s = net
		net = null
		s.arena = null
		s.close()
	_end_seat()
	if world != null and is_instance_valid(world) and world.child_entered_tree.is_connected(_on_world_child):
		world.child_entered_tree.disconnect(_on_world_child)
	if get_tree() != null and menu != null and menu.visible:
		get_tree().paused = false


# =============================================================================
# The venue
# =============================================================================

## Frees the hall that is built (scenery, collision, routes) and builds another.
## Only between matches: begin_custom() and the board call it.
func set_venue(id: String) -> void:
	if not Data.VENUES.has(id):
		id = "gym"
	if id == venue and geo != null:
		return
	_clear_match()
	_build_venue(id)


func _build_venue(id: String) -> void:
	if not Data.VENUES.has(id):
		id = "gym"
	if venue_root != null and is_instance_valid(venue_root):
		remove_child(venue_root)
		venue_root.queue_free()
	venue = id
	rules = Data.rules(id)
	venue_root = Node3D.new()
	venue_root.name = "venue_" + id
	add_child(venue_root)
	move_child(venue_root, 0)
	geo = GeoMansion.new() if id == "mansion" else (GeoNeon.new() if id == "neon" else Geo.new())
	geo.build(venue_root)
	half = Vector3(geo.hx, 0, geo.hz)
	zone_centre = geo.zone_centre
	nav = Nav.new()
	if geo.nav_ys.is_empty():
		nav.build(geo.obstacles, geo.hx, geo.hz)
	else:
		nav.build(geo.obstacles, geo.hx, geo.hz, geo.nav_ys, [], geo.nav_ys)
	dark = 0.0
	Kit.set_pools(geo.pool_tex, global_position + geo.pool_org, geo.pool_size)
	Kit.set_blacklight(geo.blacklight)
	Kit.set_lamp(1.0)


## The weights the net pilots fly with here.
func net_path() -> String:
	return str(BEST_NET.get(venue, GENERAL_NET))


## Where a ladder match is flown: its own venue (arena_data.gd LEVELS).
## Anything else goes to venue_for().
func venue_of(l: Dictionary, index: int) -> String:
	if index >= 0 and l.has("venue"):
		return Data.level_venue(l)
	return venue_for(str(l.get("format", "")))


## The Challenges page's difficulty row: -1 (each match at its own level) or a
## DIFFICULTY index that every ladder match is flown at instead.
func ladder_pick() -> int:
	return clampi(int(progress.get("ladder_level", Data.LADDER_DEFAULT)), -1, Data.DIFFICULTY.size() - 1)


## The difficulty ladder match `l` would be flown at now.
func ladder_level(l: Dictionary) -> int:
	var pick = ladder_pick()
	return pick if pick >= 0 else Data.level_default(l)


## A win at this difficulty pays the match's reward and counts it as won.
func pays(l: Dictionary) -> bool:
	return ladder_level(l) >= Data.level_need(l)


## The venue an Arcade match (or anything not on the ladder) is flown in: the
## one picked on the Arcade page, except that the hoop and the shuttle only
## exist in the gym.
func venue_for(fmt: String) -> String:
	var v = str(progress.get("venue", "gym"))
	if fmt in Data.GYM_FORMATS or not Data.VENUES.has(v):
		return "gym"
	return v


## What a pickup does under this venue's rules (the HUD's words).
func pickup_desc(kind: String) -> String:
	match kind:
		"shield":
			return "Soaks up %d hits" % int(rules.shield_hits)
		"repair":
			return "+%d hit points" % int(float(rules.repair_hp) * Data.HP_SCALE)
		"rapid":
			if float(rules.heat_max) > 0.0 and bool(rules.rapid_cools):
				return "Double rate of fire, and no heat"
	return str(Data.POWERUPS[kind].desc)


# =============================================================================
# Small services for the whoops, pellets and pickups
# =============================================================================

func ray(from: Vector3, to: Vector3) -> Dictionary:
	_ray.from = from
	_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_ray)


func sight(a: Vector3, b: Vector3) -> bool:
	return ray(a, b).is_empty()


func fighting() -> bool:
	return state == "fight"


func real_seat() -> bool:
	return seat != null and seat is PlayerFighter


func sound(kind: String, at: Vector3, db := 0.0, pitch := 1.0) -> void:
	if mute or _players.is_empty():
		return
	var p: AudioStreamPlayer3D = _players[_player_i]
	_player_i = (_player_i + 1) % _players.size()
	match kind:
		"pew":
			p.stream = Sfx.stream("pop")
		"tell", "count":
			p.stream = Sfx.stream("beep")
		_:
			p.stream = SND.get(kind, SND.hit)
	p.volume_db = db
	p.pitch_scale = pitch
	p.global_position = at
	p.play()


func _build_fx() -> void:
	for i in 10:
		var p = AudioStreamPlayer3D.new()
		p.bus = &"SFX"
		p.max_distance = 70.0
		p.unit_size = 8.0
		add_child(p)
		_players.append(p)
	var k = Kit.new()
	k.sphere("glow", Vector3.ZERO, 0.5, Color(1, 1, 1), 8, 4)
	var mesh = k.build()
	for i in 14:
		var mi = MeshInstance3D.new()
		mi.mesh = mesh
		mi.layers = Kit.LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		_flashes.append([mi, 0.0, 0.2, 0.3])
	var ke = Kit.new()
	ke.torus("glow", Vector3.ZERO, Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), 1.0, 0.03, Color(0.7, 0.9, 1.0), 40, 4)
	_emp_ring = ke.instance("emp_ring")
	_emp_ring.visible = false
	add_child(_emp_ring)


## A quick flash where a pellet lands.
func spark(at: Vector3, col: Color, bounce: bool, size := 0.3) -> void:
	var f = _flashes[_flash_i]
	_flash_i = (_flash_i + 1) % _flashes.size()
	var mi: MeshInstance3D = f[0]
	mi.global_position = at
	mi.visible = true
	mi.scale = Vector3.ONE * size
	f[1] = 0.14
	f[2] = 0.14
	f[3] = size
	if bounce:
		sound("bounce", at, -16.0, 2.4)


## The puff when a knocked-out whoop reaches the floor.
func puff(at: Vector3, col: Color) -> void:
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.amount = 22
	p.lifetime = 0.9
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 2.4
	p.gravity = Vector3(0, 0.6, 0)
	p.damping_min = 2.0
	p.damping_max = 3.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.2
	var q = QuadMesh.new()
	q.size = Vector2(0.3, 0.3)
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_color = Color(0.92, 0.92, 0.92, 0.55).lerp(Color(col.r, col.g, col.b, 0.55), 0.3)
	m.disable_fog = true
	q.material = m
	p.mesh = q
	p.layers = Kit.LAYER
	add_child(p)
	p.global_position = at
	p.emitting = true
	_puffs.append([p, 1.6])
	sound("ko", at, -10.0, 1.6)


func emp(by) -> void:
	var at: Vector3 = by.pos()
	_emp_ring.global_position = at
	_emp_ring.visible = true
	_emp_t = 0.45
	sound("emp", at, -6.0, 1.5)
	if online == "host":
		net.send_event("emp", [at - global_position])
	if online == "guest":
		return
	for f in fighters:
		if f != by and f.alive and by.enemy_of(f) and f.protect <= 0.0 and f.pos().distance_to(at) < Data.EMP_RADIUS:
			f.set_stunned(Data.EMP_STUN)
			if f == seat and real_seat():
				_toast("SCRAMBLED!", "EMP: gun jammed", Color(0.7, 0.9, 1.0), 1.6)


## The noodle windmill shoves whoops that drift into its arm.
func push_from_hazard(p: Vector3, who) -> Vector3:
	if geo.hazard == null:
		return p
	var rel = p - (global_position + geo.hazard_hub)
	if absf(rel.y) > 0.6:
		return p
	var d = Vector3(cos(hazard_a), 0.0, -sin(hazard_a))
	var along = rel.dot(d)
	if absf(along) > Geo.HAZARD_REACH + 0.3:
		return p
	var perp = rel - d * along
	var dist = perp.length()
	if dist >= 0.6 or dist < 0.0001:
		return p
	var n = perp / dist
	who.vel += n * 3.0 + Vector3(0, 0.6, 0).cross(d * along)
	return p + n * (0.6 - dist)


func _say(who, slot: int) -> void:
	if who == null or not (who is Whoop) or who.is_seat:
		return
	var lines: Array = who.P.get("say", [])
	if slot >= lines.size() or str(lines[slot]) == "":
		return
	speech = [who.display, str(lines[slot]), who.color, 4.5]


func _feed(text: String, col: Color) -> void:
	feed.append([text, col, 4.5])
	while feed.size() > 4:
		feed.pop_front()


func _toast(title: String, sub: String, col: Color, secs := 1.8) -> void:
	toast = [title, sub, col, secs]


func _big(text: String, secs := 1.2) -> void:
	big_text = text
	big_t = secs


# =============================================================================
# Events from the fighters
# =============================================================================

## One of the player's real gun rounds landed on a club whoop's hitbox.
func on_player_round(whoop, point: Vector3) -> void:
	if seat == null:
		return
	_pellet_hit = false
	if online == "guest":
		_claim(whoop, point)
	else:
		whoop.take_hit(float(rules.pellet_damage), seat, point)
	_pellet_hit = true


func on_hit(victim, from, point: Vector3) -> void:
	if online == "host":
		# (Whoever fired it has already seen it land on their own screen.)
		net.send_event("hit", [victim.fid, from.fid if from != null else -1, point - global_position], from.peer if from is Remote else 0)
	spark(point, victim.color, false, 0.45)
	sound("shield" if victim.shield > 0 else "hit", point, -8.0 if victim.shield > 0 else -10.0, rng.randf_range(1.6, 2.0))
	if real_seat():
		if victim == seat and from != null:
			hud.hit_from(from.pos())
		elif from == seat and _pellet_hit and drone.gun != null:
			# (A real round's marker comes from the gun itself.)
			var cam: Camera3D = drone.camera
			drone.gun.hit_marker.show_hit(false, cam.unproject_position(point) if not cam.is_position_behind(point) else null)
	if bool(rules.paint) and from != null and from != victim:
		victim.show_paint(from.color)
	if format == "tag" and victim == shuttle_holder:
		victim.carried_hits += 1
		if victim.carried_hits >= 2:
			_drop_shuttle()


func on_pickup(f, kind: String, at: Vector3) -> void:
	telemetry.pickup(f, kind)
	if online == "host":
		net.send_event("pickup", [f.fid, kind, at - global_position])
	var info = Data.POWERUPS[kind]
	sound("pickup", at, -8.0, 1.3)
	spark(at, info.color, false, 0.9)
	if f == seat and real_seat():
		_toast(str(info.name), pickup_desc(kind), info.color)


func on_knockout(victim, by) -> void:
	telemetry.knockout(victim, by)
	if by != null and by != victim and is_instance_valid(by):
		by.kos += 1
	if online == "host":
		net.send_event("ko", [victim.fid, by.fid if by != null and is_instance_valid(by) else -1])
	_ko_show(victim, by)
	if victim == shuttle_holder:
		_drop_shuttle()
	if not fighting():
		return
	match format:
		"duel":
			if victim == seat:
				foe_rounds += 1
			else:
				seat_rounds += 1
			if seat_rounds >= int(level.target) or foe_rounds >= int(level.target):
				_finish(seat_rounds > foe_rounds, "rounds")
			else:
				state = "round_end"
				state_t = 2.6
				_big("ROUND TO YOU" if victim != seat else "ROUND TO %s" % (by.display if by != null else "THEM"), 2.0)
		"ffa":
			if by != null and by.kos >= int(level.target):
				_finish(by == seat, "target", by)
		"team":
			if victim == seat:
				lives_left -= 1
				if lives_left <= 0:
					_finish(false, "grounded")
			elif seat.kos >= int(level.target):
				_finish(true, "target")
		"survival":
			if victim == seat:
				lives_left -= 1
				if lives_left <= 0:
					_finish(false, "grounded")
			else:
				_gone.append([victim, 2.5])
		"exhibition":
			# Playtest: "three launches left ... should be true for other
			# players too or other bots". Everyone has the same three; the
			# match ends when the seat is out, or when everyone else is.
			var n = launches_of(victim) - 1
			launches[victim.get_instance_id()] = n
			if victim == seat:
				lives_left = n
				if n <= 0:
					_finish(true, "exhibition")
			elif n <= 0:
				_feed("%s  is out of launches" % victim.display, victim.color)
				var left = 0
				for f in fighters:
					if f != seat and launches_of(f) > 0:
						left += 1
				if left == 0:
					_finish(true, "last_flying")


## Launches a fighter has left in a format that counts them for everyone.
func launches_of(f) -> int:
	return int(launches.get(f.get_instance_id(), int(level.get("lives", 0))))


## What a knockout looks like on this screen (the feed, the big words, the pilots' lines).
func _ko_show(victim, by) -> void:
	if by != null and by != victim and is_instance_valid(by):
		_feed("%s  knocked out  %s" % [by.display, victim.display], by.color)
	else:
		_feed("%s  is down" % victim.display, victim.color)
	if victim == seat:
		_big("KNOCKED OUT", 1.8)
		_say(by, 1)
	elif by == seat:
		_say(victim, 2)
		if real_seat() and drone.gun != null:
			drone.gun.hit_marker.show_hit(true, null)


# =============================================================================
# The player's special ammo (the real gun's rounds, as they are spawned)
# =============================================================================

func _on_world_child(n: Node) -> void:
	if not real_seat() or n.get_script() != BulletScript or n.get("drone") != drone or n.add_mode:
		return
	if state != "fight":
		return
	seat.shots += 1
	seat.gun_fired()
	var v: Vector3 = n.velocity
	if v.length() < 1.0:
		return
	var dir = v.normalized()
	var from: Vector3 = n.position + dir * 0.35
	var opts = {}
	# A venue with its own ballistics (paintballs): every round the real gun fires becomes an arena
	# pellet flying exactly as the pilots' do.
	var own = float(rules.pellet_speed) > 0.0
	if own:
		opts["speed"] = float(rules.pellet_speed) + maxf(drone.linear_velocity.dot(dir), 0.0)
	if seat.fx.has("bouncy"):
		opts["bounces"] = 3
	if seat.triple_volley:
		var side = dir.cross(drone.camera.global_transform.basis.y).normalized()
		for s in [-1.0, 1.0]:
			pellets.fire(seat, from, (dir + side * 0.11 * s).normalized(), opts)
			seat.shots += 1
	if seat.seekers > 0 or seat.fx.has("bouncy") or own:
		# This round is a special one: fly it as an arena pellet instead.
		if seat.seekers > 0:
			seat.seekers -= 1
			opts["seek"] = true
		opts["pull"] = true
		pellets.fire(seat, from, dir, opts)
		n.done = true
		n.visible = false
		n.queue_free()
	elif online != "":
		# An ordinary round: the others see it fly as a pellet that does nothing (what it hits is decided here).
		net_shot(seat, from, dir, v.length(), 0, false, float(n.gravity), true)


# =============================================================================
# Running a match
# =============================================================================

## What the cards' buttons (and the tests) call.
func act(action: String, arg = null) -> void:
	match action:
		"play":
			begin_level(int(arg))
		"exhibition":
			begin_exhibition(int(arg[0]), int(arg[1]), int(arg[2]) if arg.size() > 2 else Data.EXHIBITION_LIVES)
		"free":
			begin_custom({"id": "free", "title": "Free flight", "format": "free", "who": [], "target": 0, "time": 0.0,
				"rule": "The place to yourself. Fly into EXIT when you are done.", "pickups": Data.ALL_PICKUPS, "reward": 0, "stars": []}, -1)
		"launch":
			_start_countdown(3.0)
		"board":
			open_board()
		"difficulty":
			# (arg: -1 steps back, for left on the board's selector; nothing: on to the next.)
			progress["difficulty"] = posmod(clampi(int(progress.get("difficulty", 1)), 0, 3) + (int(arg) if arg is int else 1), 4)
			open_board()
		"ladder_level":
			# The Challenges page's row: each match's own level, then Club .. Unfair (arg as above).
			var n = Data.DIFFICULTY.size() + 1
			progress["ladder_level"] = posmod(ladder_pick() + 1 + (int(arg) if arg is int else 1), n) - 1
			open_board()
		"venue":
			var order: Array = Data.VENUE_ORDER
			# (arg: a venue id picks that one, -1 steps back; nothing: on to the next.)
			if arg is String and Data.VENUES.has(arg):
				progress["venue"] = arg
			else:
				progress["venue"] = order[posmod(maxi(order.find(str(progress.get("venue", "gym"))), 0) + (int(arg) if arg is int else 1), order.size())]
			set_venue(str(progress["venue"]))
			open_board()
		"net_duel":
			begin_custom({"id": "net_duel", "title": "Duel: The Net", "format": "duel", "who": ["net"], "target": 2, "time": 180.0,
				"rule": "One on one with The Net, no handicap. First to two knockouts; random pads every round.",
				"pickups": ["repair", "rapid", "triple", "shield"], "reward": 0, "stars": []}, -1)
		"telemetry":
			progress["telemetry_off"] = not bool(progress.get("telemetry_off", false))
			open_board()
		"again":
			if level_i >= 0:
				begin_level(level_i)
			elif not level.is_empty():
				begin_custom(level, -1)
		"next":
			begin_level(mini(level_i + 1, Data.LEVELS.size() - 1))
		"lobby":
			# (Back from an online match's result.)
			if net != null and is_instance_valid(net):
				net.match_done()
			open_board()
		"leave":
			if net != null and is_instance_valid(net) and net.active:
				net.close()
			leave_requested.emit()


func unlocked(i: int) -> bool:
	if i <= 0:
		return true
	var rec = _rec(Data.LEVELS[i - 1].id)
	# (A win below the level the reward needs opens the next match too: it pays nothing and marks nothing as won.)
	return int(rec.get("wins", 0)) > 0 or int(rec.get("easy_wins", 0)) > 0


func ladder_done() -> bool:
	for l in Data.LEVELS:
		if int(_rec(l.id).get("wins", 0)) <= 0:
			return false
	return true


func _rec(id: String) -> Dictionary:
	var lv = progress.get("levels")
	if lv is Dictionary and lv.get(id) is Dictionary:
		return lv[id]
	return {}


func open_board() -> void:
	_clear_match()
	# The board shows the Arcade's venue, except after a ladder match: that match's
	# venue stays up behind the Challenges page (no rebuild between "Fly it again"
	# and the board; the next match builds its own).
	if level_i < 0 and venue_for("") != venue:
		_build_venue(venue_for(""))
	state = "board"
	if real_seat() or (drone != null and bot_seat == ""):
		_park_drone(geo.pads[0][0], geo.pads[0][1])
	if not auto:
		menu.show_board()


func begin_level(i: int) -> void:
	begin_custom(Data.LEVELS[i], i)


func begin_exhibition(count: int, tier: int, lives := Data.EXHIBITION_LIVES) -> void:
	lives = clampi(lives, 1, 9)
	# (tier < 0, as the Arcade page asks: anyone in the club may turn up; the difficulty setting alone says how good they are.)
	var pool: Array = Data.ARCADE_POOL.duplicate() if tier < 0 else Data.TIERS[clampi(tier, 0, Data.TIERS.size() - 1)][1].duplicate()
	var who = []
	for k in clampi(count, 1, 3):
		var j = rng.randi() % pool.size()
		who.append(pool[j])
		pool.remove_at(j)
	begin_custom({"id": "exhibition", "title": "Arcade" if tier < 0 else "Exhibition: " + str(Data.TIERS[tier][0]), "format": "exhibition", "who": who, "target": 0, "time": 0.0,
		"lives": lives, "rule": "%s each, you and them. Knock out as many as you can; it ends when you are grounded, or when they all are." % ("One launch" if lives == 1 else "%d launches" % lives),
		"pickups": Data.ALL_PICKUPS, "reward": 0, "stars": [], "tier": tier, "count": count}, -1)


func begin_custom(l: Dictionary, index: int) -> void:
	_clear_match()
	var where = venue_of(l, index)
	if where != venue:
		_build_venue(where)
	if index >= 0:
		difficulty_override = ladder_level(Data.LEVELS[index])     # (before any pilot is set up: they read difficulty())
	l = _venue_level(l)
	level = l
	level_i = index
	format = str(l.format)
	clock = 0.0
	time_left = float(l.get("time", 0.0))
	overtime = false
	round_n = 1
	seat_rounds = 0
	foe_rounds = 0
	lives_left = int(l.get("lives", 0))
	launches.clear()
	winner = null
	won = false
	end_reason = ""
	dark = 0.0
	dark_t = 9.0
	lights_out = false
	wave_t = 1.0
	junior_n = 0
	# The seat.
	if bot_seat != "" or drone == null:
		var b = Whoop.new()
		add_child(b)
		b.setup(self, bot_seat if bot_seat != "" else "human", rng)
		b.is_seat = true
		b.display = "YOU"
		seat = b
	else:
		var pf = PlayerFighter.new()
		add_child(pf)
		pf.setup(self, drone)
		seat = pf
	seat.fid = 0
	seat.pad = 0
	seat.team = 1 if format in ["team", "survival"] else 0
	fighters.append(seat)
	if format != "survival":
		var k = 1
		for id in l.who:
			_add_whoop(str(id), k, 2 if format == "team" else 0)
			k += 1
	for kind in l.get("pickups", Data.ALL_PICKUPS):
		Pickups.mesh_for(str(kind))       # built now, not at the first respawn mid-fight
	if format == "survival":
		for c in Data.JUNIOR_COLORS:
			Whoop.whoop_mesh(c, "junior")
	pickups = Pickups.new()
	add_child(pickups)
	var spots: Array = geo.pickup_spots
	var n = 4 if format in ["duel", "king"] else (spots.size() if format == "free" else 6)
	if bool(rules.all_spots):
		n = spots.size()
	pickups.setup(self, spots.slice(0, n), l.get("pickups", Data.ALL_PICKUPS), rng)
	if format == "tag":
		_make_shuttle()
	shuffle_pads()
	for f in fighters:
		_send_home(f)
	telemetry.start(self)
	state = "intro"
	if auto or format == "free":
		_start_countdown(0.6 if auto else 1.5)
	else:
		menu.show_intro()


## A level as this venue plays it (the gym: as written). Duels go to the
## venue's knockout target and clock, other clocks stretch, and the pickups are
## the venue's set.
func _venue_level(l: Dictionary) -> Dictionary:
	return _venue_level_in(l, venue)


## The same for venue `v` (the board asks before that venue is built).
func _venue_level_in(l: Dictionary, v: String) -> Dictionary:
	if l.has("_venue"):
		return l              # already this venue's ("Fly it again")
	var r: Dictionary = Data.rules(v)
	var out = l.duplicate()
	var allowed: Array = r.pickups
	var kinds = []
	for k in (allowed if bool(r.all_spots) else l.get("pickups", Data.ALL_PICKUPS)):
		if k in allowed:
			kinds.append(k)
	out["pickups"] = kinds if not kinds.is_empty() else allowed
	var scale = float(r.time_scale)
	var was = float(l.get("time", 0.0))
	if str(l.format) == "duel" and float(r.duel_time) > 0.0:
		out["target"] = int(r.duel_target)
		out["time"] = float(r.duel_time)
		var tip = "The gun runs hot: let it cool, or go and find something better." if float(r.heat_max) > 0.0 else ("Paintballs are slow and they drop: lead your shots and aim a little high." if float(r.pellet_gravity) > 0.0 else "")
		out["rule"] = ("Duel in %s. First to %d knockouts. %s %s" % [str(r.name), int(r.duel_target), str(l.get("note", "")), tip]).strip_edges().replace("  ", " ")
		scale = float(r.duel_time) / was if was > 0.0 else scale
	elif scale != 1.0 and str(l.format) != "survival" and was > 0.0:
		out["time"] = was * scale
	else:
		scale = 1.0
	if scale != 1.0:
		var stars = []
		for c in l.get("stars", []):
			stars.append([c[0], int(round(float(c[1]) * scale))] if str(c[0]) == "time" else c)
		out["stars"] = stars
		out["_venue"] = v
	return out


func _add_whoop(id: String, pad: int, team: int):
	NetPilot.default_path = net_path()
	var w = NetPilot.new() if (id == "net" or net_brains()) else Whoop.new()
	add_child(w)
	w.setup(self, id, rng)
	w.fid = fighters.size()
	w.pad = pad % geo.pads.size()
	w.team = team
	fighters.append(w)
	return w


## The club whoops always fly with the learned pilot (net_pilot.gd). (The hoop
## and the shuttle formats, which needed the hand-written pilot in whoop.gd,
## are no longer on the ladder; their code is left dormant.)
func net_brains(_fmt = null) -> bool:
	return true


## Matches with The Net in them launch everyone from a random pad each round
## (it trained that way, and nobody gets to learn its opening by heart).
func shuffle_pads() -> void:
	if not net_random_pads:
		return
	var any = false
	for f in fighters:
		if f is NetPilot:
			any = true
	if online == "guest":
		return                # (the host deals the pads)
	if (not any and online == "") or fighters.size() > geo.pads.size():
		return
	var order = range(geo.pads.size())
	for i in range(order.size() - 1, 0, -1):
		var j = rng.randi() % (i + 1)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	for i in fighters.size():
		fighters[i].pad = order[i]


func _send_home(f) -> void:
	var pd = geo.pads[f.pad]
	f.relaunch(global_position + pd[0], pd[1])
	f.protect = 0.0
	f.set_frozen(true)
	if online == "host":
		net.send_event("frozen", [f.fid, true])


func _park_drone(at: Vector3, yaw: float) -> void:
	if drone == null:
		return
	drone.set_physics_process(true)
	drone.global_position = global_position + at
	drone.rotation = Vector3(0, yaw, 0)
	drone.linear_velocity = Vector3.ZERO
	drone.angular_velocity = Vector3.ZERO
	drone.last_velocity = Vector3.ZERO
	drone.motor_thrust = 0.0
	drone.freeze = true
	drone.reset_physics_interpolation()


func _start_countdown(secs: float) -> void:
	state = "countdown"
	state_t = secs
	_count_shown = -1
	pellets.clear()
	if format == "duel" and round_n > 1:
		_big("ROUND %d" % round_n, 1.0)
	elif not fighters.is_empty() and fighters.size() > 1:
		_say(fighters[1], 0)


func _clear_match() -> void:
	_end_seat()
	for f in fighters:
		if is_instance_valid(f):
			f.queue_free()
	fighters.clear()
	seat = null
	for g in _gone:
		if is_instance_valid(g[0]):
			g[0].queue_free()
	_gone.clear()
	if pickups != null and is_instance_valid(pickups):
		pickups.queue_free()
	pickups = null
	if shuttle_node != null and is_instance_valid(shuttle_node):
		shuttle_node.queue_free()
	shuttle_node = null
	shuttle_holder = null
	shuttle_cd.clear()
	zone_owner = null
	zone_contested = false
	if pellets != null:
		pellets.clear()
	feed.clear()
	speech = []
	toast = []
	big_t = 0.0
	_set_dark(0.0)
	_clear_activity()
	online = ""
	difficulty_override = -1


func _end_seat() -> void:
	if seat != null and is_instance_valid(seat) and seat is PlayerFighter:
		seat.restore()
	if drone != null and is_instance_valid(drone):
		drone.freeze = false


func _finish(p_won: bool, reason: String, p_winner = null) -> void:
	if state == "over" or state == "result":
		return
	won = p_won
	winner = p_winner if p_winner != null else (seat if p_won else null)
	end_reason = reason
	state = "over"
	state_t = 2.2
	if online == "host":
		net.send_event("finish", [winner.fid if winner != null and is_instance_valid(winner) else -1, reason])
	if online != "" and not p_won and winner != null and is_instance_valid(winner):
		_big("%s WINS" % winner.display, 2.2)
	elif format == "exhibition":
		_big(("LAST ONE FLYING: %d KNOCKOUTS" if reason == "last_flying" else "GROUNDED: %d KNOCKOUTS") % seat.kos, 2.2)
	elif reason == "time" and not p_won:
		_big("TIME!", 2.0)
	else:
		_big("YOU WIN!" if p_won else "GROUNDED", 2.2)
	sound("win" if p_won else "lose", seat.pos(), -6.0, 1.0)


# =============================================================================
# The tick
# =============================================================================

func _physics_process(delta: float) -> void:
	var t0 = Time.get_ticks_usec()
	_tick(delta)
	var dt = Time.get_ticks_usec() - t0
	stat_ticks += 1
	stat_usec += dt
	stat_usec_max = maxi(stat_usec_max, dt)


func _tick(delta: float) -> void:
	hazard_a = fmod(hazard_a + delta * 0.62, TAU)
	if geo.hazard != null:
		geo.hazard.rotation.y = hazard_a
	_tick_fx(delta)
	if drone != null and bot_seat != "":
		# Tests: the real drone watches from the bleachers.
		drone.freeze = true
		drone.global_position = global_position + geo.perch
		drone.linear_velocity = Vector3.ZERO
	if online == "guest":
		_tick_guest(delta)
		return
	match state:
		"countdown":
			state_t -= delta
			for f in fighters:
				f.tick_common(delta)
				if f is PlayerFighter:
					f.global_position = drone.global_position
			_count_show()
			if state_t <= 0.0:
				_go()
		"fight":
			clock += delta
			telemetry.tick(delta)
			for f in fighters:
				f.tick(delta)
			pellets.tick(delta)
			if pickups != null:
				pickups.tick(delta)
			_tick_format(delta)
		"round_end":
			state_t -= delta
			for f in fighters:
				f.tick(delta)
			pellets.tick(delta)
			if state_t <= 0.0:
				round_n += 1
				shuffle_pads()
				for f in fighters:
					_send_home(f)
				_start_countdown(2.2)
		"over":
			state_t -= delta
			for f in fighters:
				f.tick(delta)
			pellets.tick(delta)
			if state_t <= 0.0:
				_conclude()
	_ui_t -= delta
	if _ui_t <= 0.0:
		_ui_t = 0.2
		_update_boards()


## The countdown's numbers, as the seconds tick over.
func _count_show() -> void:
	var n = int(ceil(state_t))
	if n != _count_shown and n > 0 and n <= 3:
		_count_shown = n
		_big(str(n), 0.9)
		if seat != null:
			sound("count", seat.pos(), -6.0, 1.0)


## The countdown is over: everyone is let go.
func _go() -> void:
	state = "fight"
	_big("FIGHT!" if format != "free" else "", 0.8)
	if seat != null:
		sound("go", seat.pos(), -6.0, 1.2)
	for f in fighters:
		f.protect = 0.0
		f.set_frozen(false)


func _tick_fx(delta: float) -> void:
	for f in _flashes:
		if f[1] > 0.0:
			f[1] -= delta
			var mi: MeshInstance3D = f[0]
			if f[1] <= 0.0:
				mi.visible = false
			else:
				mi.scale = Vector3.ONE * f[3] * (f[1] / f[2])
	if _emp_t > 0.0:
		_emp_t -= delta
		var k = 1.0 - _emp_t / 0.45
		_emp_ring.scale = Vector3.ONE * maxf(0.2, Data.EMP_RADIUS * k)
		if _emp_t <= 0.0:
			_emp_ring.visible = false
	var i = 0
	while i < _puffs.size():
		_puffs[i][1] -= delta
		if _puffs[i][1] <= 0.0:
			_puffs[i][0].queue_free()
			_puffs.remove_at(i)
		else:
			i += 1
	for a in [feed]:
		var j = 0
		while j < a.size():
			a[j][2] -= delta
			if a[j][2] <= 0.0:
				a.remove_at(j)
			else:
				j += 1
	if not speech.is_empty():
		speech[3] -= delta
		if speech[3] <= 0.0:
			speech = []
	if not toast.is_empty():
		toast[3] -= delta
		if toast[3] <= 0.0:
			toast = []
	big_t = maxf(0.0, big_t - delta)


func _tick_format(delta: float) -> void:
	# Relaunches.
	if format != "duel":
		for f in fighters:
			if f.alive or (format == "survival" and f != seat):
				continue
			if format == "exhibition" and launches_of(f) <= 0:
				continue        # out of launches: stays down
			f.down_t -= delta
			if f.down_t <= 0.0:
				var pd = _best_pad(f)
				f.relaunch(global_position + pd[0], pd[1])
	var i = 0
	while i < _gone.size():
		_gone[i][1] -= delta
		if _gone[i][1] <= 0.0:
			var w = _gone[i][0]
			fighters.erase(w)
			w.queue_free()
			_gone.remove_at(i)
		else:
			i += 1
	match format:
		"king":
			_tick_king(delta)
		"tag":
			_tick_tag(delta)
		"survival":
			_tick_survival(delta)
		"free":
			if seat != null and (seat.pos() - global_position).distance_to(geo.exit_at) < 1.1:
				open_board()
				return
	if str(level.get("twist", "")) == "blackout":
		_tick_blackout(delta)
	if state != "fight" or time_left <= 0.0 and float(level.get("time", 0.0)) <= 0.0:
		return
	time_left -= delta
	if time_left > 0.0:
		return
	# Out of time.
	match format:
		"duel":
			if seat_rounds != foe_rounds:
				_finish(seat_rounds > foe_rounds, "time")
			else:
				var foe = fighters[1]
				_finish(seat.alive and seat.hp / seat.max_hp > foe.hp / foe.max_hp, "time")
		"survival":
			_finish(true, "survived")
		"team":
			_finish(false, "time")
		_:
			var best = null
			var tie = false
			for f in fighters:
				var s = f.score if format in ["king", "tag"] else float(f.kos)
				var bs = -1.0 if best == null else (best.score if format in ["king", "tag"] else float(best.kos))
				if s > bs:
					best = f
					tie = false
				elif s == bs:
					tie = true
			if tie and not overtime:
				overtime = true
				time_left = 20.0
				_big("OVERTIME", 1.5)
			else:
				_finish(best == seat and not tie, "time", best)


## A whoop wedged somewhere it cannot fly out of: back to a pad, no penalty.
func marshal(f) -> void:
	var pd = _best_pad(f)
	var keep_hp = f.hp
	var keep_fx = f.fx.duplicate()
	var keep_shield = f.shield
	f.relaunch(global_position + pd[0], pd[1])
	f.hp = keep_hp
	f.fx = keep_fx
	f.shield = keep_shield
	f.protect = 1.0
	f._fx_changed()


func _best_pad(f) -> Array:
	var best = geo.pads[f.pad]
	var best_d = -1.0
	for pd in geo.pads:
		var at: Vector3 = global_position + pd[0]
		var d = INF
		for o in fighters:
			if o != f and o.alive:
				d = minf(d, o.pos().distance_to(at))
		if d > best_d:
			best_d = d
			best = pd
	return best


func _tick_king(delta: float) -> void:
	var inside = []
	for f in fighters:
		if f.alive and (f.pos() - global_position).distance_to(zone_centre) < Data.ZONE_RADIUS:
			inside.append(f)
	zone_contested = inside.size() > 1
	zone_owner = inside[0] if inside.size() == 1 else null
	if zone_owner != null:
		zone_owner.score += delta
		if zone_owner.score >= float(level.target):
			_finish(zone_owner == seat, "target", zone_owner)


func _make_shuttle() -> void:
	var k = Kit.new()
	k.sphere("glow", Vector3(0, -0.18, 0), 0.16, Color(1.0, 0.85, 0.3), 8, 4)
	k.cyl("glow", Vector3(0, -0.1, 0), Vector3(0, 0.3, 0), 0.1, Color(1.0, 0.95, 0.7), 8, false, 0.3)
	k.torus("glow_dim", Vector3.ZERO, Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), 0.5, 0.025, Color(1.0, 0.85, 0.3), 16, 4)
	shuttle_node = Node3D.new()
	shuttle_node.add_child(k.instance("shuttle"))
	add_child(shuttle_node)
	shuttle_pos = global_position + zone_centre
	shuttle_node.global_position = shuttle_pos


func _drop_shuttle() -> void:
	if shuttle_holder == null:
		return
	shuttle_cd[shuttle_holder] = 2.5
	var l: Vector3 = shuttle_holder.pos() - global_position
	l.y = clampf(l.y, 1.2, 9.0)
	if nav.inside_solid(l):
		l = nav.astar.get_point_position(nav.nearest(l))
	shuttle_pos = global_position + l
	_feed("%s  dropped the shuttle" % shuttle_holder.display, shuttle_holder.color)
	shuttle_holder = null
	shuttle_free_t = 0.0


func _tick_tag(delta: float) -> void:
	for f in shuttle_cd.keys():
		shuttle_cd[f] -= delta
		if shuttle_cd[f] <= 0.0:
			shuttle_cd.erase(f)
	if shuttle_holder != null:
		if not shuttle_holder.alive:
			_drop_shuttle()
		else:
			shuttle_pos = shuttle_holder.pos() + Vector3(0, 0.7, 0)
			shuttle_holder.score += delta
			if shuttle_holder.score >= float(level.target):
				_finish(shuttle_holder == seat, "target", shuttle_holder)
	if shuttle_holder == null:
		shuttle_free_t += delta
		if shuttle_free_t > 12.0:
			shuttle_free_t = 0.0
			shuttle_pos = global_position + zone_centre
		for f in fighters:
			if f.alive and f.stun <= 0.0 and not shuttle_cd.has(f) and f.pos().distance_to(shuttle_pos) < 1.15:
				shuttle_holder = f
				f.carried_hits = 0
				_feed("%s  has the shuttle" % f.display, f.color)
				sound("pickup", shuttle_pos, -6.0, 0.9)
				break
	if shuttle_node != null:
		shuttle_node.global_position = shuttle_pos + Vector3(0, sin(clock * 3.0) * 0.08, 0)
		shuttle_node.rotation.y = clock * 2.5


func _tick_survival(delta: float) -> void:
	wave_t -= delta
	var alive_n = 0
	for f in fighters:
		if f != seat and f.alive:
			alive_n += 1
	var want = mini(2 + int(clock / 30.0), 4)
	if alive_n < want and wave_t <= 0.0:
		wave_t = 2.5
		var w = _add_whoop("junior", 1 + junior_n % 3, 2)
		w.display = Data.JUNIOR_NAMES[junior_n % Data.JUNIOR_NAMES.size()]
		w.color = Data.JUNIOR_COLORS[junior_n % Data.JUNIOR_COLORS.size()]
		w.model.get_child(0).mesh = Whoop.whoop_mesh(w.color, "junior")
		junior_n += 1
		var pd = _best_pad(w)
		w.relaunch(global_position + pd[0], pd[1])
		if junior_n == 1:
			_say(w, 0)


func _tick_blackout(delta: float) -> void:
	dark_t -= delta
	if dark_t <= 0.0:
		lights_out = not lights_out
		dark_t = 8.0 if lights_out else 11.0
		if lights_out:
			_toast("LIGHTS OUT", "Watch for the LEDs", Color(0.3, 1.0, 1.0), 2.0)
		sound("lose", seat.pos(), -8.0, 0.6 if lights_out else 1.4)
	var target = 1.0 if lights_out else 0.0
	if dark != target:
		_set_dark(move_toward(dark, target, delta * 2.2))


func _set_dark(v: float) -> void:
	dark = v
	if geo == null:
		return
	for l in geo.lights:
		l[0].light_energy = l[1] * (1.0 - 0.94 * v)
	Kit.material("lamp").set_shader_parameter("energy", lerpf(1.6, 0.03, v))
	Kit.set_lamp(1.0 - v)


# =============================================================================
# Results
# =============================================================================

## People in this match: the seat, and online every other player's whoop.
func _human_count() -> int:
	var n = 1
	for f in fighters:
		if is_instance_valid(f) and f is Remote:
			n += 1
	return n


func _conclude() -> void:
	var acc = seat.accuracy()
	var res = {"id": str(level.id), "level": level_i, "format": format, "won": won, "reason": end_reason, "time": clock,
		"falls": seat.falls, "kos": seat.kos, "acc": acc, "shots": seat.shots, "hits": seat.hits, "stars": 0, "reward": 0,
		"first": false, "star_bonus": false, "checks": [], "champion": false, "best": false,
		"winner": winner.display if winner != null and is_instance_valid(winner) else "",
		"venue": venue, "difficulty": difficulty(), "online": online != "", "humans": _human_count()}
	var gated = won and level_i >= 0 and not pays(Data.LEVELS[level_i])
	res["need"] = Data.level_need(level) if level_i >= 0 else -1
	res["gated"] = gated
	if gated:
		# Won below the level the reward needs: no crystals, no stars, not marked as won (it does open the next match).
		if not (progress.get("levels") is Dictionary):
			progress["levels"] = {}
		var erec: Dictionary = _rec(str(level.id)).duplicate()
		erec["easy_wins"] = int(erec.get("easy_wins", 0)) + 1
		progress["levels"][str(level.id)] = erec
	elif won and level_i >= 0:
		var stars = 1
		for c in level.get("stars", []):
			var ok = false
			match str(c[0]):
				"falls":
					ok = seat.falls <= int(c[1])
				"time":
					ok = clock <= float(c[1])
				"acc":
					ok = acc >= float(c[1])
				"kos":
					ok = seat.kos >= int(c[1])
			res.checks.append([Data.star_text(c), ok])
			if ok:
				stars += 1
		res.stars = stars
		var was_done = ladder_done()
		if not (progress.get("levels") is Dictionary):
			progress["levels"] = {}
		var rec: Dictionary = _rec(str(level.id)).duplicate()
		res.first = int(rec.get("wins", 0)) <= 0
		res.reward = int(level.reward) if res.first else maxi(10, int(round(float(level.reward) * Data.REPEAT_REWARD)))
		if stars >= 3 and int(rec.get("stars", 0)) < 3:
			res.star_bonus = true
			res.reward += Data.STAR_BONUS
		res.best = float(rec.get("best", 0.0)) <= 0.0 or clock < float(rec.get("best", 0.0))
		rec["wins"] = int(rec.get("wins", 0)) + 1
		rec["tier"] = maxi(int(rec.get("tier", -1)), difficulty())
		rec["stars"] = maxi(int(rec.get("stars", 0)), stars)
		if res.best:
			rec["best"] = snappedf(clock, 0.1)
		progress["levels"][str(level.id)] = rec
		if not was_done and ladder_done():
			res.champion = true
			progress["trophy"] = true
	elif format == "exhibition":
		res.reward = seat.kos * Data.EXHIBITION_PER_KO
		res.best = seat.kos > int(progress.get("exhibition_best", 0))
		if res.best:
			progress["exhibition_best"] = seat.kos
	last_result = res
	telemetry.finish(res)
	if manager != null and bot_seat == "":
		manager.on_result(res)
	_end_seat()
	if online == "host":
		net.send_event("result", [])
	state = "result"
	if real_seat():
		drone.freeze = true
	match_over.emit(res)
	if not auto:
		menu.show_result(res)


# =============================================================================
# The game's own HUD card and the scoreboard on the wall
# =============================================================================

func score_line() -> String:
	if seat == null or fighters.is_empty():
		return ""
	match format:
		"duel":
			return "YOU %d : %d %s" % [seat_rounds, foe_rounds, fighters[1].display if fighters.size() > 1 else ""]
		"ffa":
			var bits = []
			for f in fighters:
				bits.append("%s %d" % [f.display, f.kos])
			return "   ".join(bits)
		"king", "tag":
			var bits = []
			for f in fighters:
				bits.append("%s %d" % [f.display, int(f.score)])
			return "   ".join(bits) + "   (to %d)" % int(level.target)
		"team":
			return "KNOCKOUTS %d / %d    LAUNCHES LEFT %d" % [seat.kos, int(level.target), lives_left]
		"survival":
			return "KNOCKOUTS %d    LAUNCHES LEFT %d" % [seat.kos, lives_left]
		"exhibition":
			return "KNOCKOUTS %d    LAUNCHES LEFT %d" % [seat.kos, lives_left]
	return ""


func _update_boards() -> void:
	var line = score_line()
	var timed = float(level.get("time", 0.0)) > 0.0
	var t = Data.fmt_time(time_left) if timed else Data.fmt_time(clock)
	if geo.score_label.text != line:
		geo.score_label.text = line
	var ct = t if state in ["fight", "round_end", "countdown", "over"] else ""
	if geo.clock_label.text != ct:
		geo.clock_label.text = ct
	if not real_seat() or not is_inside_tree():
		return
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui == null or not ui.has_method("set_activity"):
		return
	if state in ["countdown", "fight", "round_end", "over"]:
		var head = "DOGFIGHT %d/%d" % [level_i + 1, Data.LEVELS.size()] if level_i >= 0 else "DOGFIGHT"
		ui.set_activity("dogfight", {"head": head, "title": str(level.title), "detail": str(level.rule),
			"timer": t if format != "free" else "", "timer_sub": line, "urgent": timed and time_left < 15.0})
	else:
		_clear_activity()


func _clear_activity() -> void:
	if not is_inside_tree():
		return
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui != null and ui.has_method("clear_activity"):
		ui.clear_activity("dogfight")


# =============================================================================
# Online play (netplay/session.gd carries the messages; who decides what is
# written at the top of that file). Everything sent is arena-local: each
# player's arena sits somewhere different in their own world.
# =============================================================================

func difficulty() -> int:
	return clampi(difficulty_override if difficulty_override >= 0 else int(progress.get("difficulty", 1)), 0, 3)


func by_fid(fid: int):
	for f in fighters:
		if is_instance_valid(f) and f.fid == fid:
			return f
	return null


## The lobby (the multiplayer pages of the board) is opened: the session will
## talk to this arena from now on.
func online_session():
	if net == null or not is_instance_valid(net):
		net = Session.obtain(get_tree())
		net.arena = self
	return net


## An invite was accepted: straight to that Steam lobby (dogfight.gd calls this once the board is up).
func online_join_steam(lobby: int) -> void:
	var s = menu._session()
	if s.steam == null or not s.steam_ready():
		menu.show_multiplayer("Steam is not running, so that invite cannot be joined.")
		return
	s.close()
	s.status = "Joining…"
	s.steam.join(lobby)
	menu.show_lobby()


## The host picked another place while everyone waits in the lobby.
func online_lobby_venue(id: String) -> void:
	if state == "board" and Data.VENUES.has(id) and id != venue:
		set_venue(id)
		state = "board"
		_park_drone(geo.pads[0][0], geo.pads[0][1])
		if menu.visible:
			Kit.set_lamp(1.0)


## A free-for-all between everyone in the lobby (and any club pilots the host
## added to fill seats). mc: {venue, target, time, difficulty, roster: [{fid,
## peer, human, name, call, color, pilot}]}. The same call on every computer.
func begin_online(mc: Dictionary, as_host: bool, my_peer: int) -> void:
	_clear_match()
	if str(mc.venue) != venue:
		_build_venue(str(mc.venue))
	online = "host" if as_host else "guest"
	difficulty_override = int(mc.get("difficulty", 1))
	var kinds = []
	for k in rules.pickups:
		kinds.append(str(k))
	level = {"id": "online", "title": "Free-for-all", "format": "ffa", "who": [], "target": int(mc.target), "time": float(mc.time),
		"rule": "Everyone for themselves. First to %d knockouts." % int(mc.target), "pickups": kinds, "reward": 0, "stars": [], "_venue": true}
	level_i = -1
	format = "ffa"
	clock = 0.0
	time_left = float(mc.time)
	overtime = false
	round_n = 1
	seat_rounds = 0
	foe_rounds = 0
	lives_left = 0
	winner = null
	won = false
	end_reason = ""
	dark = 0.0
	lights_out = false
	for r in mc.roster:
		var f
		if bool(r.human) and int(r.peer) == my_peer:
			f = PlayerFighter.new()
			add_child(f)
			f.setup(self, drone)
			seat = f
		elif as_host and not bool(r.human):
			NetPilot.default_path = net_path()
			f = NetPilot.new()
			add_child(f)
			f.setup(self, str(r.pilot), rng)
		else:
			f = Remote.new()
			add_child(f)
			f.setup(self, r)
		f.fid = int(r.fid)
		f.pad = int(r.fid) % geo.pads.size()
		f.team = 0
		fighters.append(f)
	for kind in kinds:
		Pickups.mesh_for(kind)
	pickups = Pickups.new()
	add_child(pickups)
	var spots: Array = geo.pickup_spots
	pickups.setup(self, spots.slice(0, spots.size() if bool(rules.all_spots) else 6), kinds, rng)
	telemetry.start(self)
	menu.close()
	if as_host:
		shuffle_pads()
		for f in fighters:
			_send_home(f)
	elif seat != null:
		# (Where the host launches this drone from arrives in a moment.)
		seat.place(global_position + geo.pads[seat.pad][0], geo.pads[seat.pad][1])
		seat.set_frozen(true)
	_start_countdown(4.0)


## The session is over (the host left, the link dropped, or this player left).
func online_closed(reason: String) -> void:
	if online != "" and state in ["intro", "countdown", "fight", "round_end", "over"]:
		open_board()
		menu.show_multiplayer(reason)
	elif state == "board" and menu.visible and menu.page == "lobby":
		menu.show_multiplayer(reason)


## Host: a player's computer dropped out of the match.
func online_drop(fid: int) -> void:
	var f = by_fid(fid)
	if f == null:
		return
	net.send_event("gone", [fid])
	_drop(f)
	if online == "host" and state in ["countdown", "fight"] and fighters.size() <= 1:
		_finish(true, "left", seat)


func _drop(f) -> void:
	_feed("%s  has left" % f.display, f.color)
	fighters.erase(f)
	f.queue_free()


## Host: the twenty-a-second picture of the match.
func online_snapshot() -> Array:
	var fl = []
	for f in fighters:
		var at: Vector3 = f.pos()
		var v: Vector3 = f.vel
		var q := Quaternion.IDENTITY
		var held = false
		if f is PlayerFighter:
			q = drone.global_transform.basis.get_rotation_quaternion()
			held = Input.is_action_pressed("aim")
		elif f is Remote:
			at = f.net_p
			v = f.net_v
			q = f.net_q
			held = f.body.aim_held
		else:
			q = f.body.global_transform.basis.get_rotation_quaternion()
			held = f.body.aim_held
		fl.append([f.fid, at - global_position, q, v, f.aim_vector(), held, f.hp, f.shield, f.protect, f.stun, f.kos, f.falls, f.hits,
			f.shots, f.down_t, f.fx, f.seekers, f.heat, f.overheated])
	return [state, state_t, clock, time_left, overtime, false, fl, pickups.net_pack() if pickups != null else PackedByteArray()]


## Guest: this drone, thirty times a second.
func online_my_state() -> Array:
	if seat == null or not (seat is PlayerFighter) or drone == null:
		return []
	return [drone.global_position - global_position, drone.global_transform.basis.get_rotation_quaternion(), drone.linear_velocity,
		seat.aim_vector(), Input.is_action_pressed("aim")]


## Host: where a guest's drone is.
func online_remote_state(fid: int, d: Array) -> void:
	var f = by_fid(fid)
	if f == null or not (f is Remote) or d.size() < 5:
		return
	if not (d[0] is Vector3 and d[1] is Quaternion and d[2] is Vector3 and d[3] is Vector3):
		return
	var p: Vector3 = d[0]
	if not p.is_finite() or p.length() > 400.0 or not (d[2] as Vector3).is_finite():
		return
	f.net_state(global_position + p, d[1], d[2], d[3], bool(d[4]))


## Guest: the host's picture of the match. The clock and the score are simply
## taken; knockouts, launches and the end arrive as events (online_event), so
## nothing here can undo one of those.
func online_apply(s: Array) -> void:
	if online != "guest" or s.size() < 8:
		return
	var st = str(s[0])
	if state == "countdown" and st == "countdown":
		state_t = float(s[1])
	elif state == "countdown" and st == "fight":
		_go()
	if state in ["countdown", "fight"]:
		clock = float(s[2])
		time_left = float(s[3])
		overtime = bool(s[4])
	for r in s[6]:
		var f = by_fid(int(r[0]))
		if f == null:
			continue
		if f is Remote:
			f.net_state(global_position + r[1], r[2], r[3], r[4], bool(r[5]))
		f.hp = float(r[6])
		f.shield = int(r[7])
		f.protect = float(r[8])
		f.stun = float(r[9])
		f.kos = int(r[10])
		f.falls = int(r[11])
		f.hits = int(r[12])
		f.down_t = float(r[14])
		var nfx: Dictionary = (r[15] as Dictionary).duplicate()
		if f == seat:
			# This player's own gun is counted here (pulls of a triple shot, seekers left, heat): the
			# host is told of every pull and counts the same, a moment later.
			if f.fx.has("triple"):
				nfx["triple"] = f.fx["triple"]
			else:
				nfx.erase("triple")
		else:
			f.shots = int(r[13])
			f.seekers = int(r[16])
			f.heat = float(r[17])
			f.overheated = bool(r[18])
		var changed = nfx.size() != f.fx.size()
		if not changed:
			for k in nfx:
				if not f.fx.has(k):
					changed = true
		f.fx = nfx
		if changed:
			f._fx_changed()
	if pickups != null and s[7] is PackedByteArray:
		pickups.net_apply(s[7])


## Guest: something happened (sent in order, never lost).
func online_event(kind: String, a: Array) -> void:
	if online != "guest":
		return
	match kind:
		"place":
			var f = by_fid(int(a[0]))
			if f != null:
				f.relaunch(global_position + a[1], float(a[2]))
		"frozen":
			var f = by_fid(int(a[0]))
			if f != null:
				f.protect = 0.0
				f.set_frozen(bool(a[1]))
		"hit":
			var victim = by_fid(int(a[0]))
			if victim != null:
				var from = by_fid(int(a[1]))
				on_hit(victim, from, global_position + a[2])
				if victim == seat:
					seat._on_hurt(0.0, from, global_position + a[2])
		"pickup":
			var f = by_fid(int(a[0]))
			var k = str(a[1])
			if f != null and Data.POWERUPS.has(k):
				on_pickup(f, k, global_position + a[2])
				if f == seat:
					if k == "triple":
						seat.fx["triple"] = float(Data.POWERUPS[k].time)
						seat._fx_changed()
					elif k == "seeker":
						seat.seekers = Data.SEEKER_AMMO
		"ko":
			var victim = by_fid(int(a[0]))
			if victim != null and victim.alive:
				var by = by_fid(int(a[1]))
				victim.alive = false
				victim.falls += 1
				if by != null and by != victim:
					by.kos += 1
				victim.fx.clear()
				victim.shield = 0
				victim.seekers = 0
				victim.stun = 0.0
				victim.down_t = Data.RELAUNCH_TIME
				victim._fx_changed()
				victim._on_knocked_out()
				_ko_show(victim, by)
		"emp":
			_emp_ring.global_position = global_position + a[0]
			_emp_ring.visible = true
			_emp_t = 0.45
			sound("emp", global_position + a[0], -6.0, 1.5)
		"shot":
			var f = by_fid(int(a[0]))
			if f != null and f != seat:
				pellets.fire(f, global_position + a[1], a[2], {"speed": float(a[3]), "bounces": int(a[4]), "seek": bool(a[5]), "g": float(a[6]), "ghost": true})
		"finish":
			var w = by_fid(int(a[0]))
			_finish(w != null and w == seat, str(a[1]), w)
		"result":
			if state != "result":
				_conclude()
		"gone":
			var f = by_fid(int(a[0]))
			if f != null and f != seat:
				_drop(f)


func _tick_guest(delta: float) -> void:
	match state:
		"countdown":
			state_t -= delta
			for f in fighters:
				if f is PlayerFighter:
					f.tick_common(delta)
					f.global_position = drone.global_position
				else:
					f.tick(delta)
			_count_show()
		"fight", "over":
			if state == "fight":
				clock += delta
				time_left = maxf(0.0, time_left - delta)
			for f in fighters:
				f.tick(delta)
			pellets.tick(delta)
			if pickups != null:
				pickups.tick_show(delta)
	_ui_t -= delta
	if _ui_t <= 0.0:
		_ui_t = 0.2
		_update_boards()


## A pellet has reached somebody. Offline, that is that. Online, whoever
## fired it decides: the host for itself and its club pilots, a guest for its
## own shots (claimed to the host); everybody else's are only drawn.
func pellet_landed(b: Dictionary, victim, at: Vector3) -> void:
	if online == "":
		victim.take_hit(b.dmg, b.owner, at)
	elif bool(b.get("ghost", false)):
		pass
	elif online == "host":
		victim.take_hit(b.dmg, b.owner, at)
	elif b.owner == seat:
		_claim(victim, at)


## Guest: one of my rounds landed, here, on my screen.
func _claim(victim, at: Vector3) -> void:
	if not fighting() or not victim.alive or victim.protect > 0.0:
		return
	on_hit(victim, seat, at)
	net.send_claim(victim.fid, at - global_position)


## Host: a guest says one of their rounds landed. Believed if it could have.
func online_claim(shooter_fid: int, victim_fid: int, point: Vector3) -> void:
	var shooter = by_fid(shooter_fid)
	var victim = by_fid(victim_fid)
	if shooter == null or victim == null or shooter == victim or not (shooter is Remote) or not shooter.alive:
		return
	if not point.is_finite() or (global_position + point).distance_to(victim.pos()) > 4.0:
		return
	if shooter.hits >= shooter.shots + 4:
		return                # more hits than rounds fired
	var was = _pellet_hit
	_pellet_hit = false
	victim.take_hit(float(rules.pellet_damage), shooter, global_position + point)
	_pellet_hit = was


## A round has left a gun on this computer: tell the others so they can see it.
func net_shot(owner_f, from: Vector3, dir: Vector3, speed: float, bounces: int, seek: bool, g: float, pull: bool) -> void:
	if net == null:
		return
	var a = [from - global_position, dir, speed, bounces, seek, g, pull]
	if online == "host":
		net.send_event("shot", [owner_f.fid, a[0], dir, speed, bounces, seek, g])
	elif online == "guest" and owner_f == seat:
		net.send_shot(a)


## Host: a guest fired. Their gun is counted here as it is on their own
## computer (heat, triple-shot pulls, seekers), and everyone else is shown the round.
func online_shot_in(fid: int, a: Array) -> void:
	var f = by_fid(fid)
	if f == null or not (f is Remote) or a.size() < 7 or not (a[0] is Vector3 and a[1] is Vector3):
		return
	if not fighting() or not f.alive or not (a[0] as Vector3).is_finite() or not (a[1] as Vector3).is_finite():
		return
	f.shots += 1
	if bool(a[6]):
		f.gun_fired()
	if bool(a[4]):
		f.seekers = maxi(0, f.seekers - 1)
	var speed = clampf(float(a[2]), 1.0, 200.0)
	pellets.fire(f, global_position + a[0], a[1], {"speed": speed, "bounces": clampi(int(a[3]), 0, 3), "seek": bool(a[4]), "g": float(a[5]), "ghost": true})
	net.send_event("shot", [fid, a[0], a[1], speed, clampi(int(a[3]), 0, 3), bool(a[4]), float(a[5])], f.peer)
