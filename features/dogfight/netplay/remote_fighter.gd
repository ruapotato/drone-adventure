extends "res://features/dogfight/fighter.gd"
## A whoop in an online match that is flown on another computer: another
## player's drone, or (on a guest's machine) one of the host's club pilots.
## It has no flight of its own: its place, attitude and speed arrive over the
## network (netplay/session.gd) and are smoothed here. On the host its hit
## points and pickups are kept exactly as any fighter's are; on a guest those
## are copied from the host's snapshots.

const Kit = preload("res://features/dogfight/mesh_kit.gd")
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Whoop = preload("res://features/dogfight/whoop.gd")

## Stands in for a club pilot's airframe where other pilots look at one
## (net_pilot.gd reads body.aim_held and, in tests, its transform).
class Body extends Node3D:
	var aim_held := false
	var cam_pitch_add := 0.0

const SMOOTH := 22.0          # 1/s: how fast the drawn whoop closes on where it is reckoned to be
const LEAD_MAX := 0.25        # seconds of dead reckoning at most (a stalled link holds still, it does not fly off)

var peer := 0                 # the network peer that flies it (0: a club pilot on the host)
var human := true
var body: Body = null
var model: Node3D
var bubble: MeshInstance3D
var hitbox: StaticBody3D
var hit_shape: SphereShape3D
var frozen := false
var net_p := Vector3.ZERO     # the last reported place (world), speed and attitude
var net_v := Vector3.ZERO
var net_q := Quaternion.IDENTITY
var net_aim := Vector3.FORWARD
var net_age := 0.0            # seconds since that report
var _have := false
var _blink := 0.0
var paint_mesh: MeshInstance3D = null
var paint_t := 0.0


## info: {name, call, color, human, peer, pilot (a club pilot's sheet id, for its paint job)}
func setup(p_arena, info: Dictionary) -> void:
	arena = p_arena
	peer = int(info.get("peer", 0))
	human = bool(info.get("human", true))
	display = str(info.get("call", "PILOT"))
	pilot_name = str(info.get("name", display))
	color = info.get("color", Color.WHITE)
	max_hp = Data.SEAT_HP
	hp = max_hp
	body = Body.new()
	body.name = "remote_body"
	add_child(body)
	model = Node3D.new()
	model.scale = Vector3.ONE * Whoop.MODEL_SCALE
	body.add_child(model)
	var mi = MeshInstance3D.new()
	mi.mesh = Whoop.whoop_mesh(color, str(info.get("pilot", "")))
	mi.layers = Kit.LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(mi)
	var kb = Kit.new()
	kb.sphere("clear", Vector3.ZERO, 0.5, Color(0.3, 0.9, 1.0, 0.22), 12, 6)
	bubble = kb.instance("bubble")
	bubble.visible = false
	add_child(bubble)
	hit_shape = SphereShape3D.new()
	hit_shape.radius = Data.WHOOP_RADIUS
	hitbox = AirsoftBody.make(self, hit_shape, Transform3D.IDENTITY, _on_round, "dogfight")


func _on_round(point: Vector3, _from: Vector3, _shape: int) -> void:
	arena.on_player_round(self, point)


## A report from whoever flies it. `at` is a world position.
func net_state(at: Vector3, q: Quaternion, v: Vector3, aim: Vector3, aim_held: bool) -> void:
	net_p = at
	net_q = q.normalized()
	net_v = v
	net_aim = aim
	net_age = 0.0
	body.aim_held = aim_held
	if not _have:
		_have = true
		snap_to(at, q)


func snap_to(at: Vector3, q: Quaternion) -> void:
	net_p = at
	net_q = q.normalized()
	net_v = Vector3.ZERO
	net_age = 0.0
	global_position = at
	body.quaternion = net_q
	vel = Vector3.ZERO


func tick(delta: float) -> void:
	tick_common(delta)
	net_age += delta
	var lead = 0.0 if frozen else minf(net_age, LEAD_MAX)
	var want = net_p + net_v * lead
	var k = 1.0 - exp(-delta * SMOOTH)
	if global_position.distance_squared_to(want) > 36.0:
		global_position = want          # a relaunch somewhere else: no gliding across the hall
	else:
		global_position = global_position.lerp(want, k)
	body.quaternion = body.quaternion.slerp(net_q, k)
	vel = net_v
	_show(delta)


func _show(delta: float) -> void:
	if paint_t > 0.0:
		paint_t -= delta
		if paint_t <= 0.0 and paint_mesh != null:
			paint_mesh.visible = false
	bubble.visible = shield > 0
	var s = (0.5 if fx.has("mini") else 1.0) * Whoop.MODEL_SCALE
	if model.scale.x != s:
		model.scale = Vector3.ONE * s
		hit_shape.radius = hit_radius()
	if protect > 0.0:
		_blink += delta
		model.visible = fmod(_blink, 0.2) < 0.12
	elif not model.visible:
		model.visible = true
	var on = 0 if (protect > 0.0 or not alive) else AirsoftBody.LAYER
	if hitbox.collision_layer != on:
		hitbox.collision_layer = on


func aim_vector() -> Vector3:
	return net_aim


func set_frozen(on: bool) -> void:
	frozen = on


func show_paint(col: Color) -> void:
	if paint_mesh == null:
		var k = Kit.new()
		k.sphere("glow", Vector3.ZERO, 0.075, Color(1, 1, 1), 8, 4)
		paint_mesh = k.instance("paint")
		paint_mesh.position = Vector3(0, 0.05, 0)
		model.add_child(paint_mesh)
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint_mesh.material_override = m
	(paint_mesh.material_override as StandardMaterial3D).albedo_color = col
	paint_mesh.visible = true
	paint_t = 6.0


func _on_relaunch(at: Vector3, yaw: float) -> void:
	snap_to(at, Quaternion(Vector3.UP, yaw))
