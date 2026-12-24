extends Node2D

@onready var crystal_label = $crystals_label
@onready var camera = $SubViewportContainer/SubViewport/Camera3D
@onready var time_label = $TimeLabel
@onready var target_label = $targetLabel
@onready var speed_label = $SpeedLabel
@onready var power_cell = $power_cell
@onready var extra_power_cell = $extra_power_cell
@onready var refuel_label = $refuel
@onready var message = $message_box/message
@onready var message_box = $message_box
@onready var bank_label = $bank_label
@onready var added_label = $added_label
@onready var chihuahuas = $chihuahuas
@onready var boss_bar = $boss_bar
@onready var system_messages = $system_messages

var drone
var world
var added_counter = 0.0
var system_messages_counter = 0.0

var _laid_out := {}

# Called when the node enters the scene tree for the first time.
var chase_cam_frame = 0

func _ready():

	drone = get_drone()
	world = drone.get_parent()
	# The corner chase-cam renders the whole world a second time. Keep it
	# cheap: short far plane, coarse mesh LODs, no interpolation warnings,
	# and redraw it at ~1/3 the frame rate (see _process).
	camera.far = 250.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var chase_vp = $SubViewportContainer/SubViewport
	chase_vp.mesh_lod_threshold = 8.0
	chase_vp.positional_shadow_atlas_size = 0
	chase_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	for n in [$stats, $overhead_message, system_messages]:           # top left
		_laid_out[n] = [n.position, Vector2(1, 1)]
	_laid_out[target_label] = [target_label.position, Vector2(0.5, 0.5)]   # the middle
	_laid_out[boss_bar] = [boss_bar.position, Vector2(0.5, 1)]       # top centre
	_laid_out[message_box] = [message_box.position, Vector2(0.5, 0)] # bottom centre
	get_viewport().size_changed.connect(_fit_screen)
	_fit_screen()



## The read-outs were laid out for the bottom right corner of a 1920x1080
## canvas; on any other screen shape the canvas is wider or taller, so they move
## with that corner (and the few that belong elsewhere stay there).
func _fit_screen() -> void:
	var extra = get_viewport_rect().size - Vector2(1920, 1080)
	position = extra
	for n in _laid_out:                # node -> [where it was laid out, how much of the move to undo]
		n.position = _laid_out[n][0] - extra * _laid_out[n][1]


func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

func format_hour(hour):
	#Spit hours an mins
	var mins = hour - float(int(hour))
	hour = int(hour)
	
	#Conver to clock terms
	mins = int(mins * 60)
	if mins < 10:
		mins = "0" + str(mins)
	else:
		mins = str(mins)
	if hour == 0:
		hour = 12

	return(str(hour) + ":" + mins)


func update_target_label():
	target_label.rotation = drone.global_rotation.z

func update_time_label():
	if world.friendly_time_am:
		time_label.text = format_hour(world.friendly_time) + " AM"
	else:
		time_label.text = format_hour(world.friendly_time) + " PM"
func update_power_cell_label():
	power_cell.value = drone.power_cell / drone.max_power_cell * 100.0
	if "extra_power" in drone.inventory:
		extra_power_cell.visible = true
		var max_extra_power = drone.extra_power_per_upgrade * drone.inventory["extra_power"]
		extra_power_cell.value = (drone.extra_power_cell / max_extra_power) * 100
	else:
		extra_power_cell.visible = false
	
func update_speed_label():
	speed_label.text = "MPH " + str(int(drone.linear_velocity.length() * 2.23693629))


## The unified HUD (features/ui, group "ui_hud"), when it is in the tree.
## Messages, warnings and the boss bar are drawn there instead of here.
func get_ui():
	return get_tree().get_first_node_in_group("ui_hud")

func update_chihuahuas():
	var ui = get_ui()
	if ui:
		chihuahuas.visible = false
		ui.set_warning("dogs", "Chihuahuas are after you! The City Shop can help." if world.dogs_pissed else "")
		return
	if world.dogs_pissed:
		chihuahuas.visible = true
	else:
		chihuahuas.visible = false

func update_refuel():
	var ui = get_ui()
	if ui:
		refuel_label.visible = false
		ui.set_warning("power", "Power low! Land to recharge." if drone.power_cell < 30 else "")
		return
	if drone.power_cell < 30:
		refuel_label.visible = true
	else:
		refuel_label.visible = false

func update_added_label(delta):
	if added_counter <= 0:
		if added_label.text != "":
			added_label.text = ""
	else:
		added_counter -= delta
func update_fps():
	if $stats.visible:
		$stats/fps.text = str(Engine.get_frames_per_second())

func update_boss_bar():
	if get_ui():
		boss_bar.visible = false
		return
	if world.boss_max_life != null:
		if not boss_bar.visible:
			boss_bar.visible = true
		boss_bar.value =  world.boss_life/world.boss_max_life * 100
	else:
		if boss_bar.visible:
			boss_bar.visible = false

func update_system_msg(delta):
	# world.message() hands messages to the unified HUD's queue when it exists.
	if system_messages.visible:
		if system_messages_counter > 0:
			system_messages_counter -= delta
		elif system_messages_counter < 0:
			system_messages_counter = 0
			system_messages.hide()

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	# Saves come back from JSON as floats: show whole numbers ("12", not "12.0").
	var crystals = int(drone.inventory["crystals"])
	if str(crystals) != crystal_label.text:
		var diff = crystals - int(crystal_label.text)
		if diff != 0 and crystal_label.text != "":
			added_label.text = ("+" if diff > 0 else "") + str(diff)
			added_counter = 3
		crystal_label.text = str(crystals)
	if "bank" in drone.inventory:
		if str(int(drone.inventory["bank"])) != bank_label.text:
			bank_label.text = str(int(drone.inventory["bank"]))
			bank_label.visible = true
	else:
		if bank_label.visible:
			bank_label.visible = false
	chase_cam_frame += 1
	if chase_cam_frame % 3 == 0:
		$SubViewportContainer/SubViewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	# The drone is physics-interpolated, so follow where it is drawn.
	camera.global_position = drone.back_cam_mount.get_global_transform_interpolated().origin
	camera.look_at(drone.get_global_transform_interpolated().origin)
	# In third person the corner shows the FPV feed instead.
	var fpv_feed = drone.view != null and drone.view.active()
	if fpv_feed:
		camera.global_transform = drone.camera.get_global_transform_interpolated()
	camera.set_cull_mask_value(20, not fpv_feed)   # drone_look.gd BODY_LAYER: not in the pilot's own view
	update_added_label(delta)
	update_speed_label()
	update_fps()
	update_system_msg(delta)
	if not drone.tutorial_mode:
		update_boss_bar()
		update_time_label()
		update_target_label()
		update_power_cell_label()
		update_refuel()
		update_chihuahuas()
