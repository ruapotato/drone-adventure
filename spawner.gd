extends Node3D

@onready var mini_ufo = preload("res://mini_ufo.tscn")
@onready var ufo = preload("res://ufo.tscn")
@onready var balloon = preload("res://balloon.tscn")
@onready var lava_blob = preload("res://lava_blob.tscn")
@onready var piv = $piv
@onready var spawn_point = $piv/spawn_point
@onready var world = get_parent()

var spawn_every = 10
var spawn_counter = spawn_every
var spawn_index = 0
var drone
#var running = true
var day_spawn = true
var night_spawn = false


# Called when the node enters the scene tree for the first time.
func _ready():
	drone = get_drone()

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

# How many mini UFOs may be alive at once. It used to be unlimited, and
# deep underground they spawned every second or faster and swarmed.
func mini_ufo_cap():
	if global_position.y < -99:
		return clamp(3 + int(abs(global_position.y) / 400.0), 3, 7)
	return 3

func too_many_minis():
	return get_tree().get_nodes_in_group("mini_ufos").size() >= mini_ufo_cap()

func spawn_something():
	# features/candy_city: UFOs do not come looking for a cloaked drone.
	var cloaked = bool(drone.get_meta("ufo_cloak", false))
	# On ground
	if global_position.y > -99:
		if drone.inventory["crystals"] > 10 and night_spawn and not too_many_minis() and not cloaked:
			spawn_counter = spawn_every
			# features/hive: every destroyed hive node makes the nights calmer.
			var hive = get_tree().get_first_node_in_group("hive")
			if hive and hive.has_method("night_spawn_chance") and randf() > hive.night_spawn_chance():
				return
			# features/story: raids are rare once the Queen is gone (none during the party).
			var story = get_tree().get_first_node_in_group("story")
			if story and story.has_method("raid_chance") and randf() > story.raid_chance():
				return
			var new_mini_ufo = mini_ufo.instantiate()
			new_mini_ufo.name = "mini_ufo_" + str(spawn_index)
			spawn_index += 1
			new_mini_ufo.set_deferred("global_position", spawn_point.global_position)
			get_parent().add_child(new_mini_ufo)
			return
	# sky things
	if global_position.y > 750:
		spawn_counter = spawn_every * 4
		# The boss sets a cooldown when it dies or gives up, so a win isn't
		# followed by another mothership 40 s later.
		# Night only + cooldown (see world.mothership_allowed()).
		var boss_ready = world.has_method("mothership_allowed") and world.mothership_allowed()
		var story_gate = get_tree().get_first_node_in_group("story")
		if story_gate and story_gate.has_method("mothership_ok") and not story_gate.mothership_ok():
			boss_ready = false
		if len(world.ufos.get_children()) == 0 and boss_ready and not drone.dead and not cloaked:
			print("INIT UFO")
			var new_ufo = ufo.instantiate()
			world.ufos.add_child(new_ufo)
			return

	elif global_position.y > 200 and day_spawn:
		spawn_counter = spawn_every
		spawn_balloon()
		return
	
	# Under ground
	if global_position.y < -99:
		# Faster the deeper you go, but never more often than every 3 s.
		spawn_counter = max(spawn_every / max(abs(drone.global_position.y) / 300.0, 1.0), 3.0)
		if too_many_minis() or cloaked:
			return
		# features/hive: minis come out of the hive's nodes. None spawn in a
		# region whose node is destroyed (or in the Heart's chamber, which
		# breeds its own); near a living node they emerge from it.
		var at = spawn_point.global_position
		var hive = get_tree().get_first_node_in_group("hive")
		if hive and hive.has_method("underground_spawn_point"):
			var p = hive.underground_spawn_point(drone.global_position)
			if p == null:
				return
			if p != Vector3.INF:
				at = p
		var new_thing = mini_ufo.instantiate()
		new_thing.name = "mini_ufo_" + str(spawn_index)
		spawn_index += 1
		new_thing.set_deferred("global_position", at)
		get_parent().add_child(new_thing)
		return


## Hot-air balloons (balloon.gd) drift through the sky by day. Capped, kept
## out of the Sky City, and placed upwind so the wind carries them past you.
## The transform is set BEFORE add_child: the old set_deferred position left
## the rigid body at the world origin for its first tick (and its _ready).
const MAX_BALLOONS = 5
const BALLOON_DIST = 90.0
const CITY_KEEP_OUT = 330.0

func spawn_balloon():
	if get_tree().get_nodes_in_group("balloons").size() >= MAX_BALLOONS:
		return null
	var city = world.get_node_or_null("city_loader")
	if city and Vector2(drone.global_position.x - city.global_position.x, drone.global_position.z - city.global_position.z).length() < CITY_KEEP_OUT and absf(drone.global_position.y - city.global_position.y) < 120.0:
		return null
	var dir = (spawn_point.global_position - global_position).normalized()
	var wx = get_tree().get_first_node_in_group("weather")
	if wx and wx.has_method("world_wind"):
		var w = wx.world_wind()
		if w.length() > 0.5:
			dir = (-w.normalized()).rotated(Vector3.UP, randf_range(-0.6, 0.6))
	var at = drone.global_position + dir * BALLOON_DIST + Vector3(0, randf_range(-10.0, 15.0), 0)
	var new_thing = balloon.instantiate()
	spawn_index += 1
	new_thing.transform = Transform3D(Basis(Vector3.UP, randf() * TAU), get_parent().to_local(at))
	get_parent().add_child(new_thing)
	return new_thing


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	global_position = drone.global_position
	if true:#running:
		spawn_counter -= delta
		if spawn_counter < 0:
			spawn_something()
		rotation.y = drone.rotation.y
		#piv.rotate_y(delta*10)
