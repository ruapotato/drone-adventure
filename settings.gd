extends Node2D
const Graphics = preload("res://graphics.gd")
const AudioLevels = preload("res://features/ui/audio_levels.gd")

@onready var fullscreen_checkbox = $fullscreen
@onready var throttle_zero_checkbox = $throttle_zero_at_center
@onready var acro_checkbox = $acro_mode
@onready var graphics_button = $graphics_quality
@onready var sensitivity_slider = $ControlSensitivity
@onready var sensitivity_label = $lable2
@onready var back_button = $Button
@onready var music_slider = $MusicVolume
@onready var sfx_slider = $SfxVolume
## Slider -> its label (highlighted when the slider is selected) and the
## step left/right moves it by.
@onready var slider_info = {
	sensitivity_slider: [sensitivity_label, 0.5],
	music_slider: [$music_label, 0.05],
	sfx_slider: [$sfx_label, 0.05],
}
#@onready var settings_button = $settings

@onready var button_order = [graphics_button, acro_checkbox, fullscreen_checkbox, throttle_zero_checkbox, back_button, music_slider, sfx_slider, sensitivity_slider]
var button_index = 0

var drone
var world
var startup_screen
var loaded = false


func _ready():
	drone = get_drone()
	world = drone.world
	startup_screen = world.get_parent()

func _unhandled_input(event):
	if visible:
		if event.is_action_pressed("menu_select"):
			if button_order[button_index] is CheckBox:
				button_order[button_index].button_pressed = !button_order[button_index].button_pressed
			elif button_order[button_index] is Slider:
				pass
			else:
				print("Button")
				#button_order[button_index].emit_signal("button_down")
				button_order[button_index].emit_signal("pressed")
			#button_order[button_index].emit_signal("toggled")
		
		if Input.is_action_just_pressed("menu_down"):
			button_index += 1
		if Input.is_action_just_pressed("menu_up"):
			button_index -= 1
		# Left/right moves the selected slider
		var sel = button_order[clamp(button_index, 0, len(button_order) - 1)]
		if sel is Slider:
			var step = slider_info[sel][1] if slider_info.has(sel) else 0.5
			if event.is_action_pressed("menu_next"):
				sel.value += step
			if event.is_action_pressed("menu_back"):
				sel.value -= step
		
		
		if button_index > len(button_order) - 1:
			button_index =  len(button_order) -1
		if button_index < 0:
			button_index = 0



func _on_graphics_quality_pressed():
	# Cycles Low -> Medium -> High -> Ultra -> Low.
	var level = (Graphics.get_level(drone) + 1) % Graphics.LEVELS.size()
	drone.inventory["graphics_quality"] = level
	drone.save_game()
	Graphics.apply(world, level)
	graphics_button.text = "Graphics: " + Graphics.level_name(level)

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))


func show_selected():
	var selected = button_order[button_index]
	for sl in slider_info:
		slider_info[sl][0].add_theme_color_override("font_color", Color(1,0,0) if selected == sl else Color(1,1,1))
	selected.add_theme_color_override("font_color", Color(1,0,0))
	selected.add_theme_color_override("font_pressed_color", Color(1,0,0))
	
	for i in range(0, len(button_order)):
		if i != button_index:
			var not_selected = button_order[i]
			not_selected.add_theme_color_override("font_color", Color(1,1,1))
			not_selected.add_theme_color_override("font_pressed_color", Color(1,1,1))

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	if not get_parent().visible and visible:
		visible = false
	if not visible:
		loaded = false
	if visible:
		show_selected()
		if not loaded:
			loaded = true
			if "throttle_zero_centered" in drone.inventory:
				if drone.inventory["throttle_zero_centered"]:
					$throttle_zero_at_center.button_pressed = true
				else:
					$throttle_zero_at_center.button_pressed = false
			else:
				
				$throttle_zero_at_center.button_pressed = true
			acro_checkbox.button_pressed = drone.inventory.get("acro_mode", false)
			graphics_button.text = "Graphics: " + Graphics.level_name(Graphics.get_level(drone))
			sensitivity_slider.value = world.control_sensitivity_effector
			music_slider.set_value_no_signal(AudioLevels.get_slider(drone.inventory, "Music"))
			sfx_slider.set_value_no_signal(AudioLevels.get_slider(drone.inventory, "SFX"))



func _on_button_pressed():
	#print("Hmmm")
	visible = false
	world.pause()
	#get_parent().visible = false
	


func _on_fullscreen_toggled(toggled_on):
	if toggled_on:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


func _on_throttle_zero_at_center_toggled(toggled_on):
	#print(drone.inventory)
	if toggled_on:
		drone.inventory["throttle_zero_centered"] = true
	else:
		drone.inventory["throttle_zero_centered"] = false
	drone.save_game()
	loaded = false
	#print(drone.inventory)


func _on_acro_mode_toggled(toggled_on):
	if drone.inventory.get("acro_mode", false) == toggled_on:
		return
	drone.inventory["acro_mode"] = toggled_on
	drone.save_game()


# Connected to the slider's value_changed signal. (It used to be on "changed",
# which only fires when the slider's min/max/step change, so it never ran.)
func _on_control_sensitivity_changed(value):
	if world.control_sensitivity_effector == value:
		return
	world.control_sensitivity_effector = value
	drone.inventory["control_sensitivity"] = value
	drone.save_game()


func _on_music_volume_changed(value):
	AudioLevels.set_slider(drone.inventory, "Music", value)
	drone.save_game()


func _on_sfx_volume_changed(value):
	AudioLevels.set_slider(drone.inventory, "SFX", value)
	drone.save_game()
