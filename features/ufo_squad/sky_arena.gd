extends Node3D
## The open world, dressed up as a dogfight arena, so that the arena's learned
## pilot (features/dogfight/net_pilot.gd, the general net) can fly the mini
## UFOs anywhere: over the valley, in the caves, in the hive.
##
## net_pilot.gd and whoop.gd ask their arena for a clock, the rules, the other
## fighters, rays and lines of sight, and somewhere to send their shots. This
## node answers all of that for the open world and nothing more: there are no
## rounds, pads, pickups or scores. Its fighters are
##   - the SEAT (sky_seat.gd): the player's real drone, which the pilots hunt;
##   - one UfoPilot (ufo_pilot.gd) per living mini UFO, all on one team, each
##     flying a real airframe (airframe.gd: the stock drone's flight model,
##     the same as the arena's whoops) that mini_ufo.gd's saucer rides on.
## Their gun is the arena gun with the Glow Pit's ballistics (the net knows
## them), drawn as slow green bolts; a bolt on the player costs a sliver of
## power (BOLT_POWER) instead of arena hit points.
##
## One per world, made on demand: SkyArena.obtain(world, drone).

const Data = preload("res://features/dogfight/arena_data.gd")
const NetPilot = preload("res://features/dogfight/net_pilot.gd")
const UfoPilot = preload("res://features/ufo_squad/ufo_pilot.gd")
const Seat = preload("res://features/ufo_squad/sky_seat.gd")

const NET := "res://features/dogfight/nets/general_net.json"
const BOLT_POWER := 1.6            # of the drone's 100-unit cell, per bolt that lands
const RATE_OF_FIRE := 2.2          # bolts a second while a UFO has a shot (the arena gun does 6)
const HANDICAP := 0.7              # net_pilot.set_handicap: slower to react and less exact than an arena pilot
const MAX_BOLTS := 48

## What the pilots read off "the arena".
var fighters: Array = []
var clock := 0.0
var rules: Dictionary = {}
var level := {}
var time_left := 0.0
var pickups = null
var nav = null
var geo = null
var format := "ffa"
var venue := "sky"
var shuttle_holder = null
var shuttle_pos := Vector3.ZERO
var zone_centre := Vector3.ZERO
var half := Vector3(60, 60, 60)
var dark := false
var online := ""
var net = null
var hazard_a := 0.0
var stat_think_max := 0
var telemetry := Quiet.new()
var pellets = self               # whoop.gd fires through arena.pellets.fire()
var rng := RandomNumberGenerator.new()

var drone: RigidBody3D = null
var seat = null
var bolts: Array = []            # {node, p, v, life, owner}
var stat_fired := 0
var stat_hit := 0
var _ray := PhysicsRayQueryParameters3D.new()
var _bolt_ray := PhysicsRayQueryParameters3D.new()
var _bolt_mesh: Mesh = null
var _bolt_mat: StandardMaterial3D = null
var _pool: Array = []
var _zap: AudioStreamWAV = null
var _players: Array = []
var _player_i := 0


class Quiet:
	func hit(_a = null, _b = null, _c = null) -> void:
		pass
	func knockout(_a = null, _b = null) -> void:
		pass


static func obtain(world: Node, p_drone: RigidBody3D):
	var a = world.get_node_or_null("sky_arena")
	if a == null:
		a = load("res://features/ufo_squad/sky_arena.gd").new()
		a.name = "sky_arena"
		a.drone = p_drone
		world.add_child(a)
	return a


func _ready() -> void:
	add_to_group("sky_arena")
	rng.randomize()
	rules = Data.rules("neon").duplicate()
	rules["paint"] = false
	_ray.collision_mask = 1
	_ray.collide_with_areas = false
	_ray.hit_from_inside = false
	_bolt_ray.collision_mask = 1
	_bolt_ray.collide_with_areas = false
	global_position = drone.global_position
	seat = Seat.new()
	add_child(seat)
	seat.setup(self, drone)
	seat.fid = 0
	seat.team = 0
	fighters.append(seat)
	for i in 4:
		var p = AudioStreamPlayer3D.new()
		p.stream = _zap_stream()
		p.max_distance = 70.0
		p.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
		add_child(p)
		_players.append(p)
	_refresh_exclude()


## A new net-flown UFO at `at`. `host` is the mini_ufo.gd node it carries.
func add_ufo(host: Node, at: Vector3):
	NetPilot.default_path = NET
	var f = UfoPilot.new()
	f.net_path = NET
	f.host = host
	add_child(f)
	f.setup(self, "ufo", rng)
	f.fid = fighters.size()
	f.team = 1
	fighters.append(f)
	var to = drone.global_position - at
	f.relaunch(at, atan2(-to.x, -to.z))
	f.protect = 0.0
	_refresh_exclude()
	return f


func remove_ufo(f) -> void:
	fighters.erase(f)
	if is_instance_valid(f):
		f.queue_free()
	_refresh_exclude()


## Rays see the world, never the drone or another UFO.
func _refresh_exclude() -> void:
	var ex = []
	if drone != null and is_instance_valid(drone):
		ex.append(drone.get_rid())
	for f in fighters:
		if is_instance_valid(f) and f.get("body") != null and is_instance_valid(f.body):
			ex.append(f.body.get_rid())
		if is_instance_valid(f) and f.get("host") != null and is_instance_valid(f.host) and f.host.get("body") != null:
			ex.append(f.host.body.get_rid())
	_ray.exclude = ex
	_bolt_ray.exclude = ex


## At most this many UFOs look at the world (42 rays each) in one physics frame.
const LOOKS_PER_FRAME := 2
var _looks := 0

func take_turn() -> bool:
	if _looks >= LOOKS_PER_FRAME:
		return false
	_looks += 1
	return true


func _physics_process(delta: float) -> void:
	clock += delta
	_looks = 0
	if drone == null or not is_instance_valid(drone):
		return
	for f in fighters:
		if is_instance_valid(f):
			f.tick(delta)
	_tick_bolts(delta)


# --- What net_pilot.gd / whoop.gd / fighter.gd call -------------------------------

func ray(from: Vector3, to: Vector3) -> Dictionary:
	_ray.from = from
	_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_ray)


func sight(a: Vector3, b: Vector3) -> bool:
	return ray(a, b).is_empty()


func fighting() -> bool:
	return true


func difficulty() -> int:
	return 1


## A wedged pilot is lifted clear, a little above where it is stuck.
func marshal(f) -> void:
	if f.get("body") != null and is_instance_valid(f.body):
		f.body.place(f.body.global_position + Vector3(0, 2.5, 0), f.yaw)


func on_hit(_victim, _from, _point: Vector3) -> void:
	pass


func on_knockout(_victim, _by) -> void:
	pass


func on_player_round(_f, _point: Vector3) -> void:
	pass          # (the saucer's own body takes the player's rounds: mini_ufo.gd)


func emp(_by) -> void:
	pass


func puff(_at: Vector3, _col: Color) -> void:
	pass


func spark(_at: Vector3, _col: Color, _bounce: bool, _size := 0.3) -> void:
	pass


func pellet_landed(_b, _victim, _at: Vector3) -> void:
	pass


func net_shot(_a = null, _b = null, _c = null, _d = null, _e = null, _f = null, _g = null, _h = null) -> void:
	pass


func sound(kind: String, at: Vector3, _db := 0.0, _pitch := 1.0) -> void:
	if kind != "pew":
		return
	var p: AudioStreamPlayer3D = _players[_player_i]
	_player_i = (_player_i + 1) % _players.size()
	p.global_position = at
	p.volume_db = -10.0
	p.pitch_scale = rng.randf_range(0.92, 1.1)
	p.play()


# --- Bolts (the arena's pellets, as slow green laser bolts) -------------------------

func fire(owner_f, from: Vector3, dir: Vector3, opts := {}) -> void:
	if bolts.size() >= MAX_BOLTS:
		return
	var speed = float(opts.get("speed", 45.0))
	var n: MeshInstance3D = _pool.pop_back() if not _pool.is_empty() else _new_bolt()
	n.visible = true
	bolts.append({"node": n, "p": from, "v": dir.normalized() * speed, "life": float(rules.pellet_life), "owner": owner_f})
	_place(n, from, dir)
	stat_fired += 1


func _new_bolt() -> MeshInstance3D:
	if _bolt_mesh == null:
		var cm = CapsuleMesh.new()
		cm.radius = 0.04
		cm.height = 0.9
		cm.radial_segments = 6
		cm.rings = 2
		_bolt_mesh = cm
		_bolt_mat = StandardMaterial3D.new()
		_bolt_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bolt_mat.albedo_color = Color(0.45, 1.0, 0.5)
		_bolt_mat.emission_enabled = true
		_bolt_mat.emission = Color(0.3, 1.0, 0.4)
		_bolt_mat.emission_energy_multiplier = 4.0
	var n = MeshInstance3D.new()
	n.mesh = _bolt_mesh
	n.material_override = _bolt_mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.top_level = true
	add_child(n)
	return n


func _place(n: MeshInstance3D, at: Vector3, dir: Vector3) -> void:
	var y = dir.normalized()
	var x = y.cross(Vector3.UP)
	x = x.normalized() if x.length() > 0.01 else Vector3.RIGHT
	n.global_transform = Transform3D(Basis(x, y, x.cross(y)), at)


func _tick_bolts(delta: float) -> void:
	if bolts.is_empty():
		return
	var space = get_world_3d().direct_space_state
	var g = float(rules.pellet_gravity)
	var keep = []
	var dp: Vector3 = drone.global_position
	var reach = Data.SEAT_RADIUS + Data.PELLET_HIT_PAD * 0.5
	for b in bolts:
		b.v.y -= g * delta
		var p0: Vector3 = b.p
		var p1: Vector3 = p0 + b.v * delta
		b.life -= delta
		var gone = b.life <= 0.0
		if not gone and seat.alive:
			var seg = p1 - p0
			var k = clampf((dp - p0).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
			if (p0 + seg * k).distance_to(dp) < reach:
				seat.take_hit(0.0, b.owner if is_instance_valid(b.owner) else null, p0 + seg * k)
				stat_hit += 1
				gone = true
		if not gone:
			_bolt_ray.from = p0
			_bolt_ray.to = p1
			gone = not space.intersect_ray(_bolt_ray).is_empty()
		if gone:
			b.node.visible = false
			_pool.append(b.node)
		else:
			b.p = p1
			_place(b.node, p1, b.v)
			keep.append(b)
	bolts = keep


func _zap_stream() -> AudioStreamWAV:
	if _zap != null:
		return _zap
	var rate = 22050
	var n = int(rate * 0.16)
	var data = PackedByteArray()
	data.resize(n * 2)
	var phase = 0.0
	for i in n:
		var k = float(i) / n
		phase += TAU * lerpf(1900.0, 520.0, k) / rate        # a falling chirp
		var v = sin(phase) * (1.0 - k) * (1.0 - k) * 0.55
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32767.0))
	_zap = AudioStreamWAV.new()
	_zap.format = AudioStreamWAV.FORMAT_16_BITS
	_zap.mix_rate = rate
	_zap.data = data
	return _zap
