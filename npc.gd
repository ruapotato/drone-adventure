extends RigidBody3D

@onready var nav = $NavigationAgent3D
@onready var collision_shape = $CollisionShape3D
@onready var head = $head
@onready var floorArea = $FloorArea3D

const SPEED = 5.0          # fighters / chasing the drone (a run)
const WALK_SPEED = 1.4     # workers on their commute (a calm walk)
const JUMP_linear_velocity = 4.5

# Get the gravity from the project settings to be synced with RigidBody nodes.
var gravity = ProjectSettings.get_setting("physics/3d/default_gravity")
var drone
var world


var npc_type = "worker"
var damage = 10

var active_task = "leave_for_work"
var temper_base = 10
var temper_today = temper_base

var speed_today = SPEED

var npc_home_pos
var npc_work_pos
var npc_school_pos
var npc_bus_pos

var worker_workflow =   {7.0: "leave_for_work",
						17.0: "return_home"}

var todo_today = worker_workflow
var bad_core
var core
#var bed_time =

# Called when the node enters the scene tree for the first time.
func _ready():
	drone = get_drone()
	world = drone.get_parent()
	var core_dist = 0
	for core_option in world.find_children("core"):
		if core_option.global_position.distance_to(npc_home_pos) < 100:
			print("Found core")
			core = core_option
		else:
			print("Found bad core")
			print(core_option.global_position)
			print(global_position)
			bad_core = core_option
	print(core)
	print(bad_core)

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))


## Feet on something solid. This was FloorArea3D overlapping a body AND an
## area at the same time, which on the city deck (a static trimesh, no area)
## was never true, so NPCs never knew they were standing and kept adding
## their own gravity on top of the body's. A short ray from just above the
## feet doesn't depend on what else happens to be overlapping.
func is_on_floor():
	var space = get_world_3d().direct_space_state
	var q = PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.35, 0), global_position + Vector3(0, -0.2, 0))
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


## Something knee-high right in front (a kerb, a step, a low wall): hop it.
## BlockedArea's body_shape_entered handler is no longer connected in
## npc.tscn, so static obstacles never triggered a hop.
var _hop_cooldown := 0.0
func _hop_if_blocked(delta):
	_hop_cooldown -= delta
	if _hop_cooldown > 0.0 or collision_shape.disabled:
		return
	var fwd = -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.1 or Vector2(linear_velocity.x, linear_velocity.z).length() < 0.3:
		return
	fwd = fwd.normalized()
	var space = get_world_3d().direct_space_state
	var from = global_position + Vector3(0, 0.35, 0)
	var q = PhysicsRayQueryParameters3D.create(from, from + fwd * 0.9)
	q.exclude = [get_rid()]
	var hit = space.intersect_ray(q)
	if not hit.is_empty() and hit.normal.y < 0.6 and is_on_floor():
		linear_velocity.y = JUMP_linear_velocity
		_hop_cooldown = 0.8

func goto(where, delta):
	if npc_type == "fighter":
		linear_velocity = global_position.direction_to(bad_core.global_position) * SPEED
	if npc_type == "worker":
		nav.target_position = where
		
		look_at(nav.target_position)
		rotation.x = lerp(rotation.x, 0.0, delta * 5)
		rotation.z = lerp(rotation.z, 0.0, delta * 5)
		#rotation.y = lerp(rotation.y, head.rotation.y * PI, delta * 5)
		#rotation.z = 0.0
		#rotation.y = lerp_angle(rotation.y, atan2(-where.x, -where.z), delta * 18)
		#head.look_at(nav.target_position)
		linear_velocity.y = lerp(linear_velocity.y, 0.0, delta)
		
		# Walk along the path; keep the body's own vertical speed (gravity, a
		# hop) instead of flying straight at the next path point.
		var dir = global_position.direction_to(nav.get_next_path_position())
		var vy = linear_velocity.y
		linear_velocity = dir * WALK_SPEED
		if not is_on_floor() or vy > 0.5:
			linear_velocity.y = vy
		#linear_velocity = linear_velocity.move_toward(nav.get_next_path_position(),delta * SPEED)
		#var direction = nav.get_next_path_position() - global_position
		#direction = direction.normalized()
		#if direction:
		#	linear_velocity.x = direction.x * SPEED
		#	linear_velocity.z = direction.z * SPEED
		#else:
		#	linear_velocity.x = move_toward(linear_velocity.x, 0, SPEED)
		#	linear_velocity.z = move_toward(linear_velocity.z, 0, SPEED)
		
		if global_position.distance_to(where) < 1.0:
			return true
		else:
			return false
	
func be_pissed(delta):
	#Run after drone and jump on it
	nav.target_position = drone.global_position
	
	look_at(nav.target_position)
	rotation.x = 0.0
	rotation.z = 0.0
	head.look_at(nav.target_position)
	
	var direction = nav.get_next_path_position() - global_position
	direction = direction.normalized()
	if direction:
		linear_velocity.x = direction.x * SPEED
		linear_velocity.z = direction.z * SPEED
	else:
		linear_velocity.x = move_toward(linear_velocity.x, 0, SPEED)
		linear_velocity.z = move_toward(linear_velocity.z, 0, SPEED)

func think_damnit():
	var hour_index = world.friendly_time
	if not hour_index:
		return
	if not world.friendly_time_am:
		hour_index += 12
	#print(hour_index)
	
	if hour_index < .2:
		#print("DAY reset")
		if npc_type == "worker":
			todo_today = worker_workflow
	
	for todo_item_time in todo_today:
		if abs(todo_item_time - hour_index) < .2:
			#print("new task")
			active_task = todo_today[todo_item_time]
			#todo_today.erase(todo_item_time)

func hide_npc():
	collision_shape.disabled = true
	linear_velocity = Vector3(0,0,0)
	hide()

func show_npc():
	collision_shape.disabled = false
	show()

func _physics_process(delta):
	#print(active_task)
	# Gravity comes from the RigidBody itself (gravity_scale 1); the extra
	# linear_velocity.y -= gravity * delta that used to be here doubled it.
	_hop_if_blocked(delta)
	
	if npc_type == "fighter":
		if bad_core:
			goto(bad_core.global_position, delta)
			if global_position.distance_to(bad_core.global_position) < 1:
				bad_core.life -= delta * damage
				print(bad_core.life)
	
	
	if npc_type == "worker":
		think_damnit()
		
		if active_task == "pissed":
			be_pissed(delta)
		
		if active_task == "leave_for_work":
			if goto(npc_work_pos, delta):
				hide_npc()
			else:
				show_npc()
		if active_task == "return_home":
			if goto(npc_home_pos, delta):
				hide_npc()
			else:
				show_npc()
	#move_and_slide()


func _on_blocked_area_area_entered(area):
	if is_on_floor() and not collision_shape.disabled:
		linear_velocity.y = JUMP_linear_velocity


func _on_blocked_area_body_shape_entered(body_rid, body, body_shape_index, local_shape_index):
	if is_on_floor() and not collision_shape.disabled:
		linear_velocity.y = JUMP_linear_velocity


