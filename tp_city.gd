extends Node3D
## Cabin <-> Sky City portal pair (portal_home.tscn). TP3 is the black fog
## doorway inside a cabin and sends you up to the city; TP4 rides along with
## the "city_loader" node and sends you back down.
##
## TP3 is gated by the video-signal campaign: it only works once the relay
## chain reaches the city (campaign.city_portal_open(), i.e. the Cloud Mast or
## Sky City relay is restored). Until then the doorway is dormant - dim, with
## a weak flicker and a "NO VIDEO LINK" sign - and flying into it just shows
## a message. Outside the campaign (tutorial, other scenes) it always works.

const LOCK_CHECK_INTERVAL = 0.25
const MESSAGE_COOLDOWN = 2.5

## Dormant doorway: near-black with a faint red static flicker. One material
## shared by every cabin (they all share one lock state). Applied as the
## cube's material_override, so the original rainbow-fog material underneath
## is untouched and comes back as soon as the lock lifts.
static var dormant_mat: StandardMaterial3D = null

var TP3
var TP4
var portal_point_to_city
var drone
var world
var TP4_corridor

var locked := false
var _lock_timer := 0.0
var _msg_cooldown := 0.0
var _flicker_t := 0.0
var _cube: MeshInstance3D = null
var _sign: Label3D = null

# Called when the node enters the scene tree for the first time.
func _ready():
	TP3 = get_parent().find_child("TP3_shape")
	TP4 = get_parent().find_child("TP4_shape")
	drone = get_drone()
	world = drone.get_parent() if drone else null
	portal_point_to_city = drone.get_parent().find_child("city_loader")
	#TP4_corridor = get_parent().find_child("CorridorPortalA")
	if name == "TP3":
		_cube = get_node_or_null("FogVolume")
		_sign = Label3D.new()
		_sign.name = "link_sign"
		_sign.text = "NO VIDEO LINK\nrestore the Cloud Mast relay"
		_sign.font_size = 28
		_sign.pixel_size = 0.004
		_sign.modulate = Color(1.0, 0.35, 0.25)
		_sign.outline_size = 6
		_sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		# Just above the doorway.
		var at = _cube.position if _cube else Vector3(0, 1.1, 4.9)
		_sign.position = at + Vector3(0, 0.95, -0.6)
		_sign.visible = false
		add_child(_sign)
		_update_lock(true)

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))


func _campaign():
	if world == null:
		return null
	var c = world.get_node_or_null("campaign")
	if c != null and c.has_method("city_portal_open"):
		return c
	return null


## True when the up-portal may be used.
func portal_open() -> bool:
	var c = _campaign()
	return c == null or c.city_portal_open()


func _update_lock(force := false):
	var was = locked
	locked = not portal_open()
	if was == locked and not force:
		return
	if _sign:
		_sign.visible = locked
	if _cube:
		_cube.material_override = _dormant_material() if locked else null


static func _dormant_material() -> StandardMaterial3D:
	if dormant_mat == null:
		dormant_mat = StandardMaterial3D.new()
		dormant_mat.albedo_color = Color(0.02, 0.02, 0.025)
		dormant_mat.roughness = 1.0
		dormant_mat.emission_enabled = true
		dormant_mat.emission = Color(0.6, 0.08, 0.05)
		dormant_mat.emission_energy_multiplier = 0.1
	return dormant_mat


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	if name == "TP4":
		global_position = portal_point_to_city.global_position
		global_rotation = portal_point_to_city.global_rotation
		return
	_msg_cooldown -= delta
	_lock_timer -= delta
	if _lock_timer <= 0.0:
		_lock_timer = LOCK_CHECK_INTERVAL
		_update_lock()
	if locked:
		# Dormant: nearly dark, with an occasional weak flicker of static.
		_flicker_t -= delta
		if _flicker_t <= 0.0:
			_flicker_t = randf_range(0.04, 0.25)
			_dormant_material().emission_energy_multiplier = 0.9 if randf() < 0.18 else 0.1


func _on_body_entered(body):
	#if "velocity" in body:
	#	body.velocity.x = body.velocity.x * -1
	#	body.velocity.z = body.velocity.z * -1
	if "tp_cooldown" in body:
		if body.tp_cooldown <= 0:
			if name == "TP3":
				if not portal_open():
					_update_lock(true)
					if body == drone and _msg_cooldown <= 0.0 and world and world.has_method("message"):
						_msg_cooldown = MESSAGE_COOLDOWN
						var c = _campaign()
						world.message(c.city_portal_locked_message() if c and c.has_method("city_portal_locked_message")
							else "No video link up there. Restore the Cloud Mast relay to fly the portal.")
					return
				body.tp_cooldown = 1
				var offset = global_position - body.global_position
				body.global_position = TP4.global_position + offset
				body.reset_physics_interpolation()

			if name == "TP4":
				body.tp_cooldown = 1
				var offset = global_position - body.global_position
				body.global_position = TP3.global_position + offset
				body.reset_physics_interpolation()
