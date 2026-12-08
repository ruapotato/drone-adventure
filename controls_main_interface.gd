extends Sprite2D
## The gamepad picture's weapon legend (old tutorial scene). The face buttons
## no longer pick weapons: D-pad left / right (or Q / R, the mouse wheel,
## number keys 1-8) steps through the ones you own, and the HUD's weapon
## indicator (features/combat/weapon_hud.gd) shows which is selected. The
## four old per-button labels are hidden and one line says so instead.

const Weapons = preload("res://features/combat/weapons.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

var drone
var legend: Label
var _shown := ""

func _ready():
	drone = get_drone()
	for n in ["Gun", "Build", "Laser", "Ball"]:
		var old = get_node_or_null(n)
		if old:
			old.visible = false
	legend = Label.new()
	legend.position = Vector2(-330, 150)
	legend.size = Vector2(660, 60)
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend.add_theme_font_size_override("font_size", 26)
	legend.add_theme_color_override("font_color", Color(1, 1, 1))
	legend.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	legend.add_theme_constant_override("outline_size", 8)
	add_child(legend)

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

func _process(_delta):
	if not visible or drone == null or drone.inventory == null:
		return
	var text = "Weapon: %s\nChange: %s / %s" % [Weapons.name_of(Weapons.current(drone)),
		Prompts.label("weapon_prev"), Prompts.label("weapon_next")]
	if text != _shown:
		_shown = text
		legend.text = text
