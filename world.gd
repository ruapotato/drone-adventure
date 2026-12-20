extends Node3D
const Graphics = preload("res://graphics.gd")

@onready var crystal = preload("res://crystal.tscn")
@onready var env = $WorldEnvironment
@onready var music = $music
@onready var drone = $drone
@onready var sun = $sun
#@onready var city = $city
@onready var ufos = $ufos
@onready var spawner = $spawner

@onready var UFO = preload("res://ufo.tscn")
#@onready var point_of_view = $pov
@onready var dirt_voxels = $VoxelLodTerrain
@onready var crystal_voxels = $VoxelLodTerrain # one merged terrain now (veins are a material)
@onready var gui = $gui
@onready var spawn = $spawn
@onready var pause_screen = $pause_screen

const day_len = 60*4  # was 60*2: a full day/night cycle is now 8 real minutes
const day_speed = PI/day_len
const fog_density = 0.0526
const day_workflow =  {5.0:"day_spawn",
					7.5: "clear_fog",
					21.0:"night_spawn",
					23.0: "get_foggy",
					2.0:  "UFO"}

const MusicDirector = preload("res://features/audio/music_director.gd")
var music_director = null
var hour_index
var dirt_vt
var crystal_vt
var time_to_init = 10
var init_done = false
var hardness
var game_index
var control_sensitivity_effector = 0.0
var time
var friendly_time
var friendly_time_am = false



var active_task
var tasks_today = day_workflow.duplicate()
var terrain_chop

var plants
var dogs_pissed = false
var boss_life = null
var boss_max_life = null

var last_mouse_move = 0

# Called when the node enters the scene tree for the first time.
func _ready():
	#terrain_chop = city.find_child("terrain_cutout").get_children()
	dirt_vt = dirt_voxels.get_voxel_tool()
	Graphics.apply(self, Graphics.get_level(drone))
	crystal_vt = crystal_voxels.get_voxel_tool()
	music_director = MusicDirector.new()
	music_director.name = "music_director"
	music_director.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(music_director)
	music.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_screen.process_mode = Node.PROCESS_MODE_ALWAYS
	music_director.setup(self)
	# The hum everyone in the valley talks about (features/audio/hum.gd).
	var hum = Node3D.new()
	hum.name = "hum"
	hum.set_script(load("res://features/audio/hum.gd"))
	hum.world = self
	add_child(hum)
	
	

## Chance the Mothership shows up on a given night (it's a rare event).
const MOTHERSHIP_NIGHT_CHANCE = 0.25

## Night only, and not while the boss cooldown runs.
func mothership_allowed() -> bool:
	# features/story: not before the story sends the pilot after it, and by
	# day only while it is the step the pilot is on.
	var story = get_tree().get_first_node_in_group("story")
	if story and story.has_method("mothership_ok") and not story.mothership_ok():
		return false
	if daylight > 0.15 and not mothership_story_step():
		return false
	return Time.get_ticks_msec() / 1000.0 >= get_meta("boss_cooldown_until", 0.0)

## Is grounding the harvester the story step the pilot is on? (features/story)
func mothership_story_step() -> bool:
	var story = get_tree().get_first_node_in_group("story")
	return story != null and story.has_method("mothership_now") and story.mothership_now()


## The Mothership is a night-time thing: send it home at dawn. Not while it is
## the story step: the pilot was sent up there and has to find it.
func update_mothership_dawn():
	if daylight < 0.35 or mothership_story_step():
		return
	for u in ufos.get_children():
		if u.has_method("_start_leaving") and u.get("state") != "leaving" and u.get("state") != "dying" and not u.get("dead"):
			# Not in the middle of a fight the pilot is winning: a wounded
			# one stays until it is beaten, outrun or has shot the pilot down.
			if u.get("life") != null and u.get("start_life") != null and float(u.life) < float(u.start_life):
				continue
			u._start_leaving()

func run_active_tasks(delta):
	if active_task == "clear_fog":
		set_fog(lerp(get_fog(), 0.002, delta / (day_len/8)))
	if active_task == "get_foggy":
		set_fog(lerp(get_fog(), fog_density, delta / (day_len/4)))
	if active_task == "day_spawn":
		spawner.day_spawn = true
		spawner.night_spawn = false
	if active_task == "night_spawn":
		spawner.day_spawn = false
		spawner.night_spawn = true
	if active_task == "UFO":
		#print(len(ufos.get_children()))
		
		# The Mothership is a rare night event: roll once per night, respect
		# the boss cooldown (it used to come back the moment you beat it).
		active_task = ""
		# Only ever in the sky: the pilot has to be up in its band (as for
		# spawner.gd's sky spawn), never over the town or the fields.
		if len(ufos.get_children()) == 0 and drone.global_position.y > 750.0 and mothership_allowed() and randf() < MOTHERSHIP_NIGHT_CHANCE:
			print("INIT UFO")
			var new_ufo = UFO.instantiate()
			ufos.add_child(new_ufo)

func update_workflow():
	var hour_index = friendly_time
	if not friendly_time_am:
		hour_index += 12
	
	if hour_index < .2:
		print("day reset")
		tasks_today = day_workflow.duplicate()
	
	for todo_item_time in tasks_today:
		if abs(todo_item_time - hour_index) < .2:
			#print("new task")
			active_task = tasks_today[todo_item_time]
			tasks_today.erase(todo_item_time)


func message(this_message):
	# The unified HUD (features/ui) queues messages so they don't overwrite
	# each other. Without it, the old single line in gui.tscn.
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui:
		ui.toast(str(this_message))
		return
	gui.system_messages.text = this_message
	gui.system_messages.show()
	gui.system_messages_counter = 10

func update_friendly_time():
	var AM_PM = "PM"
	var hour
	
	if sun.rotation_degrees.x < 0:
		hour = 180 + sun.rotation_degrees.x
		hour = (hour/180) * 12
		hour -= 6
		if hour < 0:
			hour = 12 + hour
			AM_PM = "AM"
	if sun.rotation_degrees.x > 0:
		hour = 180 + sun.rotation_degrees.x
		hour = (hour/180) * 12
		hour -= 6
		if hour > 12:
			hour = abs(12 - hour)
			AM_PM = "AM"

	friendly_time = hour
	if AM_PM == "AM":
		friendly_time_am = true
	else:
		friendly_time_am = false

func _unhandled_input(event):
	if event is InputEventMouseMotion:
		#print("mouse")
		last_mouse_move = 0.0


func pause():
	# A real pause: the scene tree stops (it used to run at 1% speed, so the
	# drone kept drifting). The pause menu and music keep processing.
	pause_screen.process_mode = Node.PROCESS_MODE_ALWAYS
	pause_screen.visible = not pause_screen.visible
	Engine.time_scale = 1.0
	get_tree().paused = pause_screen.visible

func add_crystal_to_world(value,pos):
	#randi_range(20,100)
	var new_crystal = crystal.instantiate()
	new_crystal.value = value
	new_crystal.init_pos = pos
	#new_crystal.global_position = body.global_position
	new_crystal.set_deferred("global_position", pos)
	drone.get_parent().add_child(new_crystal)

func hurt(body, how_much):
	if "weak_point" in body.name:
		body = body.get_parent()
		how_much *= 3
	
	
	if "crow" in body.name:
		if body.visible:
			body.visible = false
			add_crystal_to_world(randi_range(20,100),body.global_position)
	if "crystal" in body.name:
		body.shatter()
	elif body.name == "top_balloon":
		body.mass = .1
		body.find_child("balloon_shape").shape.radius = .1
		body.find_child("balloon_mesh").visible = false
	elif body.name == "dog":
		dogs_pissed = true
	elif body.name == "ufo":
		body.life -= how_much
		body.fly_ttl = 20
	elif body.name == "mini_ufo":
		body.get_parent().life -= how_much
	elif "life" in body:
		body.life -= how_much

func update_abs_time():
	if sun.rotation.x > 0:
		time = day_len + (-sun.rotation.x/PI) * day_len
		time = time * -1
	else:
		time =  abs((sun.rotation.x/PI) * day_len)

# --- Day / night lighting ------------------------------------------------------
# Everything follows the sun's elevation together: sky colours and energy,
# the ambient fill, fog colour, sun and moon. Before, the sky went black at
# night while the ambient fill and fog stayed at daytime brightness, so the
# ground glowed lighter than the sky ("inverted").
const SKY_DAY_TOP = Color(0.25, 0.47, 0.82)
const SKY_DAY_HORIZON = Color(0.7, 0.77, 0.86)
const SKY_DUSK_TOP = Color(0.22, 0.27, 0.5)
const SKY_DUSK_HORIZON = Color(0.98, 0.58, 0.36)
const SKY_NIGHT_TOP = Color(0.015, 0.025, 0.07)
const SKY_NIGHT_HORIZON = Color(0.05, 0.07, 0.13)
const AMBIENT_DAY = Color(0.66, 0.68, 0.7)
const AMBIENT_NIGHT = Color(0.32, 0.38, 0.6)
const FOG_DAY = Color(0.78, 0.84, 0.9)
const FOG_DUSK = Color(0.82, 0.6, 0.48)
const FOG_NIGHT = Color(0.06, 0.08, 0.14)
var moon: DirectionalLight3D
## 0 = night, 1 = full day (smooth through twilight). Read by update_env.
var daylight := 1.0
## 1 around sunrise/sunset, 0 otherwise.
var twilight := 0.0

func sun_elevation() -> float:
	# The sun shines along its -Z, so the direction *to* the sun is +Z.
	return sun.global_transform.basis.z.normalized().y

func update_sky_energy(delta):
	var e = sun_elevation()
	daylight = smoothstep(-0.12, 0.22, e)
	twilight = clampf(1.0 - absf(e - 0.02) / 0.2, 0.0, 1.0)
	var sky_mat = env.environment.sky.sky_material
	var top = SKY_NIGHT_TOP.lerp(SKY_DAY_TOP, daylight).lerp(SKY_DUSK_TOP, twilight * 0.6)
	var horizon = SKY_NIGHT_HORIZON.lerp(SKY_DAY_HORIZON, daylight).lerp(SKY_DUSK_HORIZON, twilight * 0.85)
	sky_mat.sky_top_color = top
	sky_mat.sky_horizon_color = horizon
	sky_mat.ground_horizon_color = horizon.darkened(0.25)
	sky_mat.sky_energy_multiplier = lerpf(0.35, 1.0, daylight)
	env.environment.ambient_light_color = AMBIENT_NIGHT.lerp(AMBIENT_DAY, daylight)
	env.environment.ambient_light_energy = lerpf(0.22, 1.0, daylight)
	# Sun: fades out as it sets, warm and low near the horizon.
	sun.light_energy = 0.91 * smoothstep(-0.04, 0.12, e)
	sun.light_color = Color(1.0, 0.62, 0.38).lerp(Color(1, 1, 0.85), smoothstep(0.02, 0.35, e))
	sun.visible = e > -0.06
	# Moon: a dim, cool key light so night is dark but flyable.
	if moon == null:
		moon = DirectionalLight3D.new()
		moon.name = "moon"
		moon.light_color = Color(0.6, 0.7, 1.0)
		moon.shadow_enabled = false
		moon.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
		add_child(moon)
	moon.light_energy = 0.18 * (1.0 - daylight)
	moon.visible = moon.light_energy > 0.005

func base_fog_color() -> Color:
	return FOG_NIGHT.lerp(FOG_DAY, daylight).lerp(FOG_DUSK, twilight * 0.7)

# Fog: cheap depth fog by default. Volumetric fog (the old look) cost 2-3 ms
# of GPU per frame and is now only used when the volumetric_fog quality
# setting turns it on. Densities are in the old volumetric units.
const DEPTH_FOG_SCALE = 0.45
func get_fog():
	if env.environment.volumetric_fog_enabled:
		return env.environment.volumetric_fog_density
	return env.environment.fog_density / DEPTH_FOG_SCALE

func set_fog(v):
	env.environment.volumetric_fog_density = v
	env.environment.fog_density = v * DEPTH_FOG_SCALE

func set_fog_color(c):
	env.environment.volumetric_fog_albedo = c
	env.environment.fog_light_color = c

func update_env(delta):
	# Underground the sun can't reach you anyway, and its shadow pass was
	# re-drawing millions of cave triangles every frame (~17 ms GPU).
	sun.shadow_enabled = drone.global_position.y > -90.0
	#print(drone.global_position.y)
	if drone.global_position.y > 200:
		set_fog(lerp(get_fog(), 0.0, delta / (day_len/15)))
	if drone.global_position.y < -50:
		set_fog_color(Color("#9e0174"))
	else:
		set_fog_color(base_fog_color())

## Music: features/audio/music_director.gd picks a playlist for the
## situation and crossfades between two players (this "music" node and a
## second one it adds). The boss still sets music.pitch_scale directly.
func update_music():
	if music_director:
		music_director.update(get_process_delta_time())

func update_mouse(delta):
	var fe = get_node_or_null("/root/Frontend")
	if fe != null and fe.has_method("modal_open") and fe.modal_open():
		# A town computer is open (features/pc): it takes every mouse event,
		# so the idle timer below would never see the mouse move and would
		# hide the pointer for good. Keep it on screen.
		last_mouse_move = 0.0
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return  # keyboard + mouse flying owns the pointer (features/frontend)
	last_mouse_move += delta
	if last_mouse_move > 3:
		if Input.mouse_mode != Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	else:
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	#setup_terrain(delta)
	sun.rotate_x(delta * day_speed)
	update_abs_time()
	update_friendly_time()
	update_sky_energy(delta)
	update_mothership_dawn()
	update_workflow()
	run_active_tasks(delta)
	update_env(delta)
	update_music()
	update_mouse(delta)




func _on_music_finished():
	if music_director:
		music_director.on_finished(music)
	else:
		music.play()
