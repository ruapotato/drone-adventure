class_name Person
extends Node3D
## A stylised low-poly human with procedural animation. See README.md here.
##
## Instance res://features/people/person.tscn (or Person.new()), set `preset`
## and `seed` BEFORE it enters the tree, add it, done. Feet are at the node's
## origin and it faces +Z. It has no collision of its own (add your own body
## if you need one) so ground rays never hit it.
##
## Out of the box it idles (breathing, weight shifts, blinks, glances), turns
## its head and then its body to look at the camera (the drone) when it is
## within `look_range`, and waves once when it comes within `greet_range`.
##
## API
##   wave()                one friendly wave (~2 s)
##   talk(on)              talking gestures on/off; talk_for(seconds) for a burst
##   cheer()               arms up and two hops (~2.4 s)
##   look_at_target(node)  watch this node instead of the camera (null = camera)
##   walk_to(pos)          walk there on its own (calm walk, feet planted,
##                         snaps to the ground under it); emits `arrived`
##   set_idle()            stop walking and any gesture
##   set_animating(on)     hard switch (e.g. from a distance check of your own)
##   on_airsoft_hit(from)  hit by the drone's airsoft round fired from `from`:
##                         squeak ("ow!" / "hey!", pitch per person), flinch,
##                         rub the spot, maybe shake a fist; a second hit
##                         within 10 s makes them run off (flee_from) for a few
##                         seconds, then walk back and carry on. Never lasting.
##   flee_from(pos, secs)  run away from pos for secs, then return to where
##                         they stood and resume any walk they were on
##   point_at(node)        point at a node (null stops); shake_fist()
##   startle(from)         buzzed by the drone: a jump and an "eep!"
##   set_pose(name)        a held pose on top of everything else: "" (none),
##                         "sit", "sweep", "push" (a mower, a pram), "carry"
##                         (right forearm up: an umbrella, a leash), "salute",
##                         "sleepwalk"
##   duck(seconds)         crouch with the arms over the head
##   driven = true         an outside mover (features/townlife) owns the
##                         heading: the Person never turns itself
## A small hitbox on the airsoft layer (features/wanted/airsoft_body.gd) makes
## the person a gun target; it never blocks the drone or ground rays.
## Quest / job-giver characters (a parent script under features/quests or
## features/missions) and `stay_put` people react but never leave their spot.
## If something else moves the node (a RigidBody NPC, a path follower), the
## walk / run cycle is driven from the measured speed automatically.

signal arrived
## Emitted by on_airsoft_hit (after the reaction starts).
signal airsoft_hit(from_pos: Vector3)

const Builder = preload("res://features/people/person_builder.gd")
const B = Builder

const WAVE_TIME := 2.2
const CHEER_TIME := 2.4
const STEP_TIME := 0.3
## seed = -1 picks one of this many outfits (bounded so meshes stay cached).
const RANDOM_VARIANTS := 64
const AirsoftBody = preload("res://features/wanted/airsoft_body.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const HIT_MEMORY := 10.0     # a second hit within this many seconds makes them run
const FLEE_SPEED := 3.3

@export_enum("townsfolk", "farmer", "courier", "doctor", "coach", "deputy", "alien") var preset: String = "townsfolk"
## Outfit / proportion variation. -1 = random each time.
@warning_ignore("shadowed_global_identifier")
@export var seed: int = -1
@export var look_range := 12.0
@export var greet_range := 6.0
@export var auto_greet := true
## Turn the whole body (with little steps) when the look target is off to the side.
@export var turn_to_target := true
## With no explicit target, watch the active camera (the drone's FPV camera).
@export var look_at_camera := true
@export var walk_speed := 1.3
## No animation at all beyond this camera distance.
@export var anim_range := 60.0
## Not drawn beyond this distance.
@export var visible_range := 220.0
@export_flags_3d_physics var ground_mask := 1
## Airsoft hitbox (features/wanted): the gun can hit this person.
@export var airsoft_hitbox := true
## React to airsoft hits but never run away (deputies, shopkeepers...).
@export var stay_put := false
## Set automatically for quest / job-giver characters (see the header).
var quest_role := false
## Set by an outside mover that steers the node itself (features/townlife).
var driven := false
var hitbox: StaticBody3D = null

var skeleton: Skeleton3D
var body: MeshInstance3D
var rig := {}
var look := {}

var _rest := []          # rest origin (local) per bone
var _t := 0.0
var _ph := 0.0
var _ws_period := 7.0
var _target: Node3D = null
var _anim_on := true
var _anim_allowed := true
var _lod_timer := 0.0
var _skip := 0.0
var _accum := 0.0
var _last_pos := Vector3.ZERO
var _vel := Vector3.ZERO
var _moving := false
var _gait := 0.0
var _phase := 0.0
var _stride := 1.1
var _walk_target = null
var _walk_cur := 0.0
var _ground_timer := 0.0

var _feet := [Vector3.ZERO, Vector3.ZERO]      # world, idle planting
var _feet_yaw := [0.0, 0.0]
var _step := [-1.0, -1.0]
var _step_from := [Vector3.ZERO, Vector3.ZERO]
var _step_from_yaw := [0.0, 0.0]
var _step_cd := 0.0
var _foot_out := [Vector3.ZERO, Vector3.ZERO]  # model space, last output
var _yaw_out := [0.0, 0.0]
var _blend_from := [Vector3.ZERO, Vector3.ZERO]
var _blend := 1.0

var _wave_t := 0.0
var _talk_on := false
var _talk_t := 0.0
var _cheer_t := 0.0
var _w_wave := 0.0
var _w_talk := 0.0
var _w_cheer := 0.0
var _head_yaw := 0.0
var _head_pitch := 0.0
var _eye := Vector2.ZERO
var _blink_t := 0.0
var _blink_next := 3.0
var _greeted := false
var _greet_cd := 0.0
var _turning := false
var _turned_in := false
var _base_yaw := 0.0       # own heading relative to the parent at _ready
var _rng := RandomNumberGenerator.new()

# Airsoft reactions
var _hit_count := 0
var _hit_mem := 0.0
var _flinch_t := 0.0
var _rub_t := 0.0
var _fist_t := 0.0
var _w_flinch := 0.0
var _w_rub := 0.0
var _w_fist := 0.0
var _w_point := 0.0
var _point_target: Node3D = null
var _voice_pitch := 1.0
var _pose := ""             # set_pose(): the held pose and its blend weight
var _pose_cur := ""
var _w_pose := 0.0
var _duck_t := 0.0
var _w_duck := 0.0
var _flee := 0              # 0 none, 1 running away, 2 walking back
var _flee_t := 0.0
var _flee_home := Vector3.ZERO
var _flee_prev_walk = null
var _flee_prev_speed := 1.3
var _flee_prev_target: Node3D = null


func _ready():
	if seed < 0:
		seed = randi() % RANDOM_VARIANTS
	add_to_group("people")
	_base_yaw = rotation.y
	var built = Builder.get_built(preset, seed)
	rig = built["rig"]
	look = built["look"]
	skeleton = Skeleton3D.new()
	skeleton.name = "skeleton"
	for i in B.BONE_NAMES.size():
		skeleton.add_bone(B.BONE_NAMES[i])
	for i in B.BONE_NAMES.size():
		if B.BONE_PARENTS[i] >= 0:
			skeleton.set_bone_parent(i, B.BONE_PARENTS[i])
		skeleton.set_bone_rest(i, built["rest_local"][i])
		_rest.append(built["rest_local"][i].origin)
	skeleton.reset_bone_poses()
	add_child(skeleton)
	body = MeshInstance3D.new()
	body.name = "body"
	body.mesh = built["mesh"]
	body.skin = built["skin"]
	skeleton.add_child(body)
	body.skeleton = NodePath("..")
	body.custom_aabb = AABB(Vector3(-1.0, -0.3, -1.0), Vector3(2.0, 2.8, 2.0))
	body.visibility_range_end = visible_range
	body.visibility_range_end_margin = 10.0

	_rng.seed = hash(seed) + get_instance_id()
	_t = _rng.randf() * 100.0
	_ph = _rng.randf() * TAU
	_ws_period = _rng.randf_range(6.0, 10.0)
	_blink_next = _rng.randf_range(1.0, 4.0)
	_lod_timer = _rng.randf() * 0.25
	_voice_pitch = _rng.randf_range(0.85, 1.4) / sqrt(maxf(scale.x, 0.5))
	_reset_feet()
	var n: Node = get_parent()
	for i in 3:
		if n == null:
			break
		var sc = n.get_script()
		if sc != null and (sc.resource_path.contains("/quests/") or sc.resource_path.contains("/missions/")):
			quest_role = true
			break
		n = n.get_parent()
	if airsoft_hitbox:
		var cap = CapsuleShape3D.new()
		cap.radius = 0.38
		cap.height = float(rig["height"]) + 0.1
		hitbox = AirsoftBody.make(self, cap, Transform3D(Basis(), Vector3(0, cap.height * 0.5, 0)),
			func(_p, from_pos, _s): on_airsoft_hit(from_pos), "person")


# --- API -------------------------------------------------------------------------

func wave():
	_wave_t = WAVE_TIME


func talk(on: bool):
	_talk_on = on
	if not on:
		_talk_t = 0.0


func talk_for(seconds: float):
	_talk_t = maxf(_talk_t, seconds)


func cheer():
	_cheer_t = CHEER_TIME


func look_at_target(node: Node3D):
	_target = node


func walk_to(pos: Vector3):
	_walk_target = pos


func set_idle():
	_walk_target = null
	_walk_cur = 0.0
	_talk_on = false
	_talk_t = 0.0
	_wave_t = 0.0
	_cheer_t = 0.0


func set_animating(on: bool):
	_anim_allowed = on


func is_walking() -> bool:
	return _walk_target != null


func is_animating() -> bool:
	return _anim_on and _anim_allowed


## Hit by an airsoft round (see the header). Harmless and temporary.
func on_airsoft_hit(from_pos: Vector3) -> void:
	_hit_count = _hit_count + 1 if _hit_mem > 0.0 else 1
	_hit_mem = HIT_MEMORY
	_flinch_t = 0.45
	_rub_t = 1.8
	var voice = ["ow", "hey", "ow", "eep"][_rng.randi() % 4]
	if is_inside_tree():
		Sfx.play3d(self, voice, global_position + Vector3(0, 1.6 * scale.y, 0), -1.0, _voice_pitch * _rng.randf_range(0.93, 1.07), 45.0)
	var calm = quest_role or stay_put
	if _hit_count >= 2 and not calm:
		flee_from(from_pos, _rng.randf_range(3.5, 5.0))
	elif _hit_count >= 2 or _rng.randf() < 0.5:
		_fist_t = 1.6
		_rub_t = 0.9
		if calm:
			talk_for(1.2)
	airsoft_hit.emit(from_pos)


## A paintball landed (features/combat/paintball.gd): the paint stays on, and
## they jump, squeak and try to rub it off. Harmless; nobody runs from paint.
var paint_count := 0
func paint_hit(point: Vector3, _normal: Vector3, color: Color) -> void:
	paint_count += 1
	AirsoftBody.add_blob(self, point, color, 6, 0.26)
	_flinch_t = 0.4
	_rub_t = 2.2
	if is_inside_tree():
		Sfx.play3d(self, "eep" if paint_count % 2 == 1 else "hey", global_position + Vector3(0, 1.6 * scale.y, 0), -2.0, _voice_pitch * 1.1, 40.0)
	if paint_count >= 3:
		_fist_t = 1.6


## The shock pulse went off nearby (features/combat/shock_pulse.gd): a jump.
func shock_hit(_drone, strength: float) -> void:
	_flinch_t = 0.3 + 0.4 * strength
	duck(0.6 + strength)
	if is_inside_tree():
		Sfx.play3d(self, "eep", global_position + Vector3(0, 1.6 * scale.y, 0), -2.0, _voice_pitch * 1.25, 40.0)


## Buzzed by the drone (no hit): a jump, an "eep!", maybe a fist.
func startle(_from_pos: Vector3) -> void:
	_flinch_t = 0.35
	if is_inside_tree():
		Sfx.play3d(self, "eep" if _rng.randf() < 0.6 else "hey", global_position + Vector3(0, 1.6 * scale.y, 0), -3.0, _voice_pitch, 40.0)
	if _rng.randf() < 0.5:
		_fist_t = 1.4


## Run away from `pos` for `seconds`, then walk back and carry on.
func flee_from(pos: Vector3, seconds: float) -> void:
	if quest_role or stay_put or not is_inside_tree():
		_fist_t = maxf(_fist_t, 1.2)
		return
	if _flee == 0:
		_flee_home = global_position
		_flee_prev_walk = _walk_target
		_flee_prev_speed = walk_speed
		_flee_prev_target = _target
	_flee = 1
	_flee_t = seconds
	walk_speed = FLEE_SPEED
	_wave_t = 0.0
	_cheer_t = 0.0
	_walk_target = _flee_spot(pos, minf(seconds * FLEE_SPEED, 12.0))


func is_fleeing() -> bool:
	return _flee != 0


## Point at a node (the drone) with the right arm; null stops.
func point_at(node: Node3D) -> void:
	_point_target = node
	if node != null:
		_target = node


func shake_fist() -> void:
	_fist_t = 1.6


## A held pose (see the header); "" lets go of it.
func set_pose(pose_name: String) -> void:
	_pose = pose_name


func duck(seconds := 1.0) -> void:
	_duck_t = seconds


# The longest clear run (chest-height ray, dry ground) away from `from`.
func _flee_spot(from: Vector3, dist: float) -> Vector3:
	var away = global_position - from
	away.y = 0.0
	if away.length() < 0.1:
		away = global_basis.z
	away = away.normalized()
	var space = get_world_3d().direct_space_state
	var best = global_position
	var best_d = 0.0
	for ang in [0.0, 0.6, -0.6, 1.2, -1.2, 2.0, -2.0]:
		var dir = away.rotated(Vector3.UP, ang)
		var a = global_position + Vector3(0, 1.0, 0)
		var q = PhysicsRayQueryParameters3D.create(a, a + dir * dist, ground_mask)
		var hit = space.intersect_ray(q)
		var d = dist if hit.is_empty() else maxf(a.distance_to(hit.position) - 0.7, 0.0)
		var end = global_position + dir * d
		var g = space.intersect_ray(PhysicsRayQueryParameters3D.create(end + Vector3(0, 1.2, 0), end - Vector3(0, 3.0, 0), ground_mask))
		if g.is_empty() or g.position.y < -47.0 or absf(g.position.y - global_position.y) > 1.0:
			continue
		var score = d * (1.0 - absf(ang) * 0.15)
		if score > best_d:
			best_d = score
			best = Vector3(end.x, g.position.y, end.z)
		if ang == 0.0 and d >= dist * 0.95:
			break
	return best


func _update_flee(delta: float) -> void:
	if _flee == 1:
		_flee_t -= delta
		if _flee_t <= 0.0 or _walk_target == null:
			_flee = 2
			walk_speed = _flee_prev_speed
			_walk_target = _flee_home
	elif _flee == 2 and _walk_target == null:
		_flee = 0
		_target = _flee_prev_target
		if _flee_prev_walk != null:
			_walk_target = _flee_prev_walk


# --- Per frame -------------------------------------------------------------------

func _process(delta):
	if skeleton == null:
		return
	_lod_timer -= delta
	if _lod_timer <= 0.0:
		_update_lod()
	if _hit_mem > 0.0:
		_hit_mem -= delta
	if _flee != 0:
		_update_flee(delta)
	if _walk_target != null:
		_do_walk(delta)
	if _greet_cd > 0.0:
		_greet_cd -= delta
	if not (_anim_on and _anim_allowed and is_visible_in_tree()):
		_accum = 0.0
		_last_pos = global_position
		_turned_in = false
		return
	if not _turned_in:
		_turned_in = true
		_reset_feet()
	_accum += delta
	if _accum < _skip:
		return
	var dt = minf(_accum, 0.1)
	_accum = 0.0
	_animate(dt)


func _update_lod():
	_lod_timer = 0.25 + _rng.randf() * 0.1
	var cam = get_viewport().get_camera_3d() if is_inside_tree() else null
	var d = 0.0
	if cam:
		d = global_position.distance_to(cam.global_position)
	_anim_on = d < anim_range
	_skip = 0.0 if d < 25.0 else (1.0 / 30.0 if d < 45.0 else 1.0 / 20.0)


func _do_walk(delta):
	var to: Vector3 = _walk_target - global_position
	to.y = 0.0
	var d = to.length()
	if d < 0.12:
		_walk_target = null
		_walk_cur = 0.0
		if _flee == 0:
			arrived.emit()
		return
	var want = atan2(to.x, to.z)
	var yaw = global_rotation.y
	var diff = angle_difference(yaw, want)
	global_rotation.y = yaw + diff * (1.0 - exp(-delta * 4.0))
	var facing = clampf(cos(diff), 0.0, 1.0)
	var top = minf(walk_speed, d * 1.2 + 0.25) * facing
	_walk_cur = move_toward(_walk_cur, top, delta * 2.0)
	global_position += to / d * minf(_walk_cur * delta, d)
	_ground_timer -= delta
	if _ground_timer <= 0.0:
		_ground_timer = 0.15
		var space = get_world_3d().direct_space_state
		var q = PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.2, 0), global_position - Vector3(0, 3.0, 0), ground_mask)
		var hit = space.intersect_ray(q)
		if not hit.is_empty():
			global_position.y = hit.position.y


func _body_yaw() -> float:
	return global_basis.get_euler().y


func _rest_foot(side: int) -> Vector3:
	return Vector3(side * rig["foot_x"] * 1.15, 0.0, 0.0)


func _reset_feet():
	var yaw = _body_yaw()
	for i in 2:
		var s = 1 if i == 0 else -1
		var r = _rest_foot(s)
		_feet[i] = global_transform * r
		_feet_yaw[i] = yaw + s * 0.12
		_step[i] = -1.0
		_foot_out[i] = r + Vector3(0, rig["ankle"], 0)
		_yaw_out[i] = s * 0.12
	_blend = 1.0
	_vel = Vector3.ZERO
	_moving = false
	_last_pos = global_position


func _animate(dt: float):
	_t += dt
	var h: float = look["h"]
	var gt = global_transform
	var inv = gt.affine_inverse()
	var body_yaw = _body_yaw()

	# Movement (ours or someone else's) -----------------------------------------
	var p = global_position
	var mv = p - _last_pos
	_last_pos = p
	if mv.length() > 2.0:
		_reset_feet()
		mv = Vector3.ZERO
	mv.y = 0.0
	_vel = _vel.lerp(mv / dt, 1.0 - exp(-dt * 8.0))
	var speed = _vel.length()
	var was_moving = _moving
	_moving = speed > (0.15 if _moving else 0.35)
	if _moving != was_moving:
		for i in 2:
			_blend_from[i] = _foot_out[i]
		_blend = 0.0
		if not _moving:
			for i in 2:
				_feet[i] = gt * Vector3(_foot_out[i].x, 0.0, _foot_out[i].z)
				_feet_yaw[i] = body_yaw + _yaw_out[i]
				_step[i] = -1.0
			_step_cd = 0.1
	_blend = minf(1.0, _blend + dt / 0.22)
	_gait = lerpf(_gait, 1.0 if _moving else 0.0, 1.0 - exp(-dt * 6.0))
	var run = clampf((speed - 1.9) / 1.2, 0.0, 1.0)

	# Look target ---------------------------------------------------------------
	var tgt: Node3D = _target if is_instance_valid(_target) else null
	if tgt == null and look_at_camera:
		tgt = get_viewport().get_camera_3d()
	var have_look = false
	var yaw_t = 0.0
	var pitch_t = 0.0
	var tdist = INF
	if tgt:
		var lp = inv * tgt.global_position
		var dv = lp - Vector3(0, rig["eye_height"], 0)
		tdist = dv.length()
		if tdist < look_range:
			have_look = true
			yaw_t = atan2(dv.x, dv.z)
			pitch_t = -atan2(dv.y, Vector2(dv.x, dv.z).length())
	if auto_greet and tgt:
		if tdist < greet_range and not _greeted and _greet_cd <= 0.0 and not _moving:
			_greeted = true
			_greet_cd = 20.0
			if _cheer_t <= 0.0 and not _talk_on and _talk_t <= 0.0:
				wave()
		elif tdist > greet_range + 3.0:
			_greeted = false
	if turn_to_target and have_look and not _moving and _walk_target == null:
		if absf(yaw_t) > 0.8:
			_turning = true
		if _turning:
			var turn = clampf(yaw_t * (1.0 - exp(-dt * 3.0)), -2.5 * dt, 2.5 * dt)
			rotate_y(turn)
			yaw_t -= turn
			if absf(yaw_t) < 0.12:
				_turning = false
	else:
		_turning = false
		if _moving and _walk_target == null and not driven:
			# Moved by someone else (an NPC body): face where it faces.
			rotation.y = lerp_angle(rotation.y, _base_yaw, 1.0 - exp(-dt * 5.0))
	var glance = 0.18 * sin(_t * 0.31 + _ph) + 0.08 * sin(_t * 0.83 + _ph * 2.0)
	var yaw_c = clampf(yaw_t, -1.2, 1.2) if have_look else glance * (1.0 - _gait)
	var pitch_c = clampf(pitch_t, -0.65, 0.45) if have_look else 0.04 * sin(_t * 0.5 + _ph)
	var k = 1.0 - exp(-dt * 5.0)
	var prev_yaw = _head_yaw
	_head_yaw = lerpf(_head_yaw, yaw_c, k)
	_head_pitch = lerpf(_head_pitch, pitch_c, k)
	var eye_want = Vector2(clampf((yaw_c - prev_yaw) * 0.06, -0.012, 0.012), clampf(-(pitch_c - _head_pitch) * 0.05, -0.008, 0.008))
	_eye = _eye.lerp(eye_want, 1.0 - exp(-dt * 12.0))

	# Gestures ------------------------------------------------------------------
	_wave_t = maxf(0.0, _wave_t - dt)
	_talk_t = maxf(0.0, _talk_t - dt)
	_cheer_t = maxf(0.0, _cheer_t - dt)
	var cheering = _cheer_t > 0.0
	var waving = _wave_t > 0.0 and not cheering
	var talking = (_talk_on or _talk_t > 0.0) and not cheering and not waving
	var gk = 1.0 - exp(-dt * 7.0)
	_w_cheer = lerpf(_w_cheer, 1.0 if cheering else 0.0, gk)
	_w_wave = lerpf(_w_wave, 1.0 if waving else 0.0, gk)
	_w_talk = lerpf(_w_talk, 1.0 if talking else 0.0, 1.0 - exp(-dt * 4.0))
	# Airsoft reactions: flinch (fast), rub the spot, shake a fist, point.
	_flinch_t = maxf(0.0, _flinch_t - dt)
	_rub_t = maxf(0.0, _rub_t - dt)
	_fist_t = maxf(0.0, _fist_t - dt)
	_w_flinch = lerpf(_w_flinch, 1.0 if _flinch_t > 0.0 else 0.0, 1.0 - exp(-dt * (25.0 if _flinch_t > 0.0 else 6.0)))
	_w_rub = lerpf(_w_rub, 1.0 if _rub_t > 0.0 and _flinch_t <= 0.0 else 0.0, gk)
	_w_fist = lerpf(_w_fist, 1.0 if _fist_t > 0.0 and _flinch_t <= 0.0 else 0.0, gk)
	var pointing = is_instance_valid(_point_target) and have_look and _fist_t <= 0.0
	_w_point = lerpf(_w_point, 1.0 if pointing else 0.0, gk)
	var air = 0.0
	var crouch = 0.0
	if cheering:
		var e = CHEER_TIME - _cheer_t
		if e < 1.5:
			var cp = fposmod(e, 0.75) / 0.75
			if cp < 0.3:
				crouch = 0.07 * sin(cp / 0.3 * PI)
			elif cp < 0.8:
				air = 0.13 * sin((cp - 0.3) / 0.5 * PI)
			else:
				crouch = 0.05 * sin((cp - 0.8) / 0.2 * PI)
	_blink_next -= dt
	if _blink_next <= 0.0:
		_blink_t = 0.13
		_blink_next = _rng.randf_range(2.0, 5.5)
	_blink_t = maxf(0.0, _blink_t - dt)

	# Torso ---------------------------------------------------------------------
	var br = sin(_t * 1.6 + _ph)
	var ws_raw = sin(_t * TAU / _ws_period + _ph)
	var ws = tanh(ws_raw * 2.5) / tanh(2.5) * (1.0 - _gait) * (1.0 - _w_cheer)
	var cyc = _phase * TAU
	var hips_off = Vector3(ws * 0.028 * h, 0.0, 0.0)
	hips_off.x += sin(cyc) * 0.018 * _gait
	var hips_roll = ws * 0.045 + sin(cyc) * 0.03 * _gait
	var hips_yaw = sin(cyc) * 0.12 * _gait * (1.0 - run * 0.4)
	var lean = 0.05 * _gait * clampf(speed / 1.3, 0.0, 1.5) + 0.12 * run
	var spine_pitch = 0.015 * br + 0.06 * _w_talk * (0.6 + 0.4 * sin(_t * 1.1)) + lean - 0.08 * _w_cheer
	var spine_roll = -ws * 0.06 - hips_roll * 0.5 * _gait + 0.05 * _w_wave
	var spine_yaw = 0.25 * _head_yaw - hips_yaw * 0.9 + 0.06 * _w_talk * sin(_t * 0.9)
	var head_yaw = 0.75 * _head_yaw
	var head_pitch = _head_pitch - lean * 0.7 + 0.07 * _w_talk * sin(_t * 5.3) - 0.25 * _w_cheer + 0.02 * br
	var head_roll = -(spine_roll + hips_roll) * 0.7 + 0.14 * _w_wave * sin(_t * 1.7 + 0.5) + 0.06 * _w_talk * sin(_t * 1.3)

	# Held poses (set_pose) and ducking.
	if _pose != "" and _pose != _pose_cur and _w_pose < 0.05:
		_pose_cur = _pose
	_w_pose = lerpf(_w_pose, 1.0 if _pose != "" and _pose == _pose_cur else 0.0, 1.0 - exp(-dt * 5.0))
	_duck_t = maxf(0.0, _duck_t - dt)
	_w_duck = lerpf(_w_duck, 1.0 if _duck_t > 0.0 else 0.0, 1.0 - exp(-dt * (14.0 if _duck_t > 0.0 else 5.0)))
	var sit = _w_pose if _pose_cur == "sit" else 0.0
	crouch += 0.3 * h * _w_duck + float(rig["thigh"]) * 0.92 * sit
	spine_pitch += 0.45 * _w_duck - 0.06 * sit
	head_pitch += 0.3 * _w_duck
	if _pose_cur == "sweep":
		spine_yaw += 0.22 * _w_pose * sin(_t * 2.6)
		spine_pitch += 0.16 * _w_pose
	elif _pose_cur == "push":
		spine_pitch += 0.1 * _w_pose
	spine_pitch -= 0.28 * _w_flinch
	head_pitch -= 0.3 * _w_flinch
	spine_roll += 0.12 * _w_flinch * sin(_ph * 3.0)
	crouch += 0.05 * _w_flinch
	var hips_pos: Vector3 = _rest[B.HIPS] + hips_off + Vector3(0, air - crouch, 0)
	var qh = Quaternion.from_euler(Vector3(0.0, hips_yaw, hips_roll))

	# Feet targets (model space ankle positions) ---------------------------------
	var md = inv.basis * _vel
	md.y = 0.0
	md = md.normalized() if md.length() > 0.05 else Vector3(0, 0, 1)
	var targets = [Vector3.ZERO, Vector3.ZERO]
	var yaws = [0.0, 0.0]
	var pitches = [0.0, 0.0]
	var ankle: float = rig["ankle"]
	if _moving:
		_stride = clampf(0.75 + 0.3 * speed, 0.9, 2.4) * h
		var duty = lerpf(0.62, 0.38, run)
		var lift = lerpf(0.07, 0.15, run) * h
		_phase = fposmod(_phase + speed * dt / _stride, 1.0)
		for i in 2:
			var s = 1 if i == 0 else -1
			var fp = fposmod(_phase + i * 0.5, 1.0)
			var reach = duty * _stride * 0.5
			var along = 0.0
			var y = 0.0
			if fp < duty:
				along = lerpf(reach, -reach, fp / duty)
				pitches[i] = 0.0
			else:
				var u = (fp - duty) / (1.0 - duty)
				along = lerpf(-reach, reach, smoothstep(0.0, 1.0, u))
				y = lift * sin(PI * u)
				pitches[i] = -0.35 * sin(PI * u)
			targets[i] = Vector3(s * rig["foot_x"], ankle + y, 0.0) + md * along
			yaws[i] = 0.0
	else:
		_step_cd -= dt
		var stepping = _step[0] >= 0.0 or _step[1] >= 0.0
		var worst = -1
		var worst_err = 0.0
		for i in 2:
			var s = 1 if i == 0 else -1
			var want_w: Vector3 = gt * _rest_foot(s)
			var want_yaw = body_yaw + s * 0.12
			if _step[i] >= 0.0:
				continue
			var e = Vector2(_feet[i].x - want_w.x, _feet[i].z - want_w.z).length()
			var ye = absf(angle_difference(_feet_yaw[i], want_yaw))
			var err = maxf(e / (0.13 * h), ye / 0.45)
			if err > 1.0 and err > worst_err:
				worst = i
				worst_err = err
		if worst >= 0 and not stepping and _step_cd <= 0.0 and air <= 0.0:
			_step[worst] = 0.0
			_step_from[worst] = _feet[worst]
			_step_from_yaw[worst] = _feet_yaw[worst]
		for i in 2:
			var s = 1 if i == 0 else -1
			var lift = 0.0
			if _step[i] >= 0.0:
				var want_w: Vector3 = gt * _rest_foot(s)
				var want_yaw = body_yaw + s * 0.12
				_step[i] = minf(1.0, _step[i] + dt / STEP_TIME)
				var u = smoothstep(0.0, 1.0, _step[i])
				_feet[i] = _step_from[i].lerp(want_w, u)
				_feet_yaw[i] = _step_from_yaw[i] + angle_difference(_step_from_yaw[i], want_yaw) * u
				lift = 0.06 * h * sin(PI * _step[i])
				pitches[i] = -0.2 * sin(PI * _step[i])
				if _step[i] >= 1.0:
					_step[i] = -1.0
					_step_cd = 0.06
			var lp = inv * _feet[i]
			targets[i] = Vector3(lp.x, ankle + lift, lp.z)
			yaws[i] = wrapf(_feet_yaw[i] - body_yaw, -PI, PI)
	var bs = smoothstep(0.0, 1.0, _blend)
	for i in 2:
		var tpos: Vector3 = _blend_from[i].lerp(targets[i], bs) if _blend < 1.0 else targets[i]
		if sit > 0.001:
			# Seated: the feet rest a thigh's length in front of the seat.
			tpos = tpos.lerp(Vector3((1 if i == 0 else -1) * rig["foot_x"], ankle, float(rig["thigh"]) * 0.95), sit)
			yaws[i] *= 1.0 - sit
		_foot_out[i] = tpos
		_yaw_out[i] = yaws[i]
		targets[i] = tpos + Vector3(0, air, 0)

	# Leg IK ---------------------------------------------------------------------
	var a: float = rig["thigh"]
	var b: float = rig["shin"]
	var max_len = (a + b) * 0.985
	var drop = 0.0
	for i in 2:
		var th_bone = B.TH_L if i == 0 else B.TH_R
		var hj = hips_pos + qh * _rest[th_bone]
		var f: Vector3 = targets[i]
		var hd = Vector2(f.x - hj.x, f.z - hj.z).length()
		var max_dy = sqrt(maxf(max_len * max_len - hd * hd, 0.01))
		drop = maxf(drop, (hj.y - f.y) - max_dy)
	hips_pos.y -= drop
	skeleton.set_bone_pose_position(B.HIPS, hips_pos)
	skeleton.set_bone_pose_rotation(B.HIPS, qh)
	for i in 2:
		var th_bone = B.TH_L if i == 0 else B.TH_R
		var hj = hips_pos + qh * _rest[th_bone]
		var f: Vector3 = targets[i]
		var knee_dir = Vector3(sin(yaws[i]), 0.0, cos(yaws[i]))
		var d = f - hj
		var L = clampf(d.length(), absf(a - b) + 0.01, a + b - 0.0005)
		var dn = d.normalized()
		var ca = clampf((a * a + L * L - b * b) / (2.0 * a * L), -1.0, 1.0)
		var sa = sqrt(1.0 - ca * ca)
		var perp = knee_dir - dn * knee_dir.dot(dn)
		perp = perp.normalized() if perp.length() > 0.001 else Vector3(0, 0, 1)
		var knee = hj + (dn * ca + perp * sa) * a
		var foot = hj + dn * L
		var q_th = Quaternion(Vector3.DOWN, (knee - hj).normalized())
		var q_sh = Quaternion(Vector3.DOWN, (foot - knee).normalized())
		var q_ft = Quaternion(Vector3.UP, yaws[i]) * Quaternion(Vector3.RIGHT, pitches[i])
		skeleton.set_bone_pose_rotation(th_bone, qh.inverse() * q_th)
		skeleton.set_bone_pose_rotation(th_bone + 1, q_th.inverse() * q_sh)
		skeleton.set_bone_pose_rotation(th_bone + 2, q_sh.inverse() * q_ft)

	# Spine, head, eyes ----------------------------------------------------------
	skeleton.set_bone_pose_rotation(B.SPINE, Quaternion.from_euler(Vector3(spine_pitch, spine_yaw, spine_roll)))
	skeleton.set_bone_pose_rotation(B.HEAD, Quaternion.from_euler(Vector3(head_pitch, head_yaw, head_roll)))
	skeleton.set_bone_pose_position(B.EYES, _rest[B.EYES] + Vector3(_eye.x, _eye.y, 0.0) * h)
	skeleton.set_bone_pose_scale(B.EYES, Vector3(1.0, 0.12 if _blink_t > 0.0 else 1.0, 1.0))

	# Arms -----------------------------------------------------------------------
	var swing_amp = (0.32 + 0.4 * run) * _gait
	for i in 2:
		var s = 1 if i == 0 else -1
		var busy = rig["left_busy"] and s == 1
		# x: flex (forward), y: abduction (out), z: elbow bend, w: forearm out
		var idle = Vector4(0.05 * sin(_t * 0.9 + _ph + s), 0.09 + 0.015 * br, 0.16, 0.0)
		var sw = -cos(cyc + (0.0 if s == 1 else PI)) * swing_amp
		var walk = Vector4(sw, 0.1, 0.3 + 0.25 * maxf(sw, 0.0) + 0.9 * run, 0.0)
		var pose = idle.lerp(walk, _gait)
		var talk_pose = Vector4(0.5 + 0.15 * sin(_t * 2.3 + s), 0.2, 1.2 + 0.3 * sin(_t * 3.1 + s * 1.3), -0.25)
		if busy:
			talk_pose = pose.lerp(talk_pose, 0.25)
		pose = pose.lerp(talk_pose, _w_talk)
		if s == -1:
			var wave_pose = Vector4(0.25, 1.35, 0.1, 1.35 + 0.38 * sin(_t * 9.0))
			pose = pose.lerp(wave_pose, _w_wave)
		var cheer_pose = Vector4(0.2, 2.6 + 0.12 * sin(_t * 12.0 + s), 0.2, 0.15)
		if busy:
			cheer_pose = Vector4(0.1, 0.5, 0.3, 0.0)
		pose = pose.lerp(cheer_pose, _w_cheer)
		if s == 1:
			pose = pose.lerp(Vector4(0.5, 0.02, 2.05 + 0.18 * sin(_t * 15.0), -0.35), _w_rub)
		else:
			pose = pose.lerp(Vector4(clampf(1.5 - _head_pitch, 0.6, 2.7), 0.12, 0.08, 0.0), _w_point)
			pose = pose.lerp(Vector4(2.45, 0.3, 1.45 + 0.4 * sin(_t * 17.0), 0.0), _w_fist)
		if _w_pose > 0.001:
			var hp = pose
			match _pose_cur:
				"sit": hp = Vector4(0.3, 0.06, 0.9, -0.1)
				"sweep": hp = Vector4(0.75 + 0.2 * sin(_t * 2.6 + s), 0.05, 0.7, -0.3)
				"push": hp = Vector4(0.95, 0.04, 0.45, 0.0)
				"sleepwalk": hp = Vector4(1.5 + 0.04 * sin(_t * 1.3 + s), 0.03, 0.05, 0.0)
				"carry":
					if s == -1:
						hp = Vector4(0.35, 0.05, 1.55, 0.0)
				"salute":
					if s == -1:
						hp = Vector4(0.35, 1.4, 0.1, 2.8)
			pose = pose.lerp(hp, _w_pose)
		pose = pose.lerp(Vector4(1.6, 0.5, 2.3, -0.5), _w_duck)
		pose = pose.lerp(Vector4(1.0, 0.35, 2.0, -0.2), _w_flinch)
		var q_ua = Quaternion(Vector3.BACK, s * pose.y) * Quaternion(Vector3.RIGHT, -pose.x)
		var q_fa = Quaternion(Vector3.BACK, s * pose.w) * Quaternion(Vector3.RIGHT, -pose.z)
		var ua = B.UA_L if s == 1 else B.UA_R
		skeleton.set_bone_pose_position(ua, _rest[ua] + Vector3(0, 0.004 * br, 0))
		skeleton.set_bone_pose_rotation(ua, q_ua)
		skeleton.set_bone_pose_rotation(ua + 1, q_fa)
