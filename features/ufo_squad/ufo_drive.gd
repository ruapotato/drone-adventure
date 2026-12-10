extends Node3D
## The UFO Drive: a late-game part for the player's drone (slot "drive" in
## features/parts/parts_data.gd; given when the Hive Queen is beaten). Fitted,
## the whoop has no props: four green thrust rings glow under the ducts and
## the motor whine is replaced by the saucers' hum. Looks and sound only; the
## flight model, mass, thrust and power use are exactly the stock drone's.
##
## features/parts/loadout.gd calls UfoDrive.sync(drone, fitted) whenever the
## loadout changes.

const UfoFx = preload("res://features/ufo_squad/ufo_fx.gd")
const HUM = preload("res://import/Sci-Fi Drone.wav")
const PROP_NODES := ["prop_1", "prop_2", "prop_3", "prop_4"]

var drone: Node3D = null
var rings: Node3D = null
var hum: AudioStreamPlayer = null
var _motor_db := 0.0
var _hide_t := 0.0


static func sync(p_drone: Node3D, on: bool) -> void:
	var n = p_drone.get_node_or_null("ufo_drive")
	if on and n == null:
		n = load("res://features/ufo_squad/ufo_drive.gd").new()
		n.name = "ufo_drive"
		p_drone.add_child(n)
	elif not on and n != null:
		n.remove()


func _ready() -> void:
	drone = get_parent()
	rings = UfoFx.thrust_rings(0.022, 0.0125, preload("res://features/parts/drone_look.gd").HUBS)
	rings.position = Vector3(0, -0.004, 0)
	add_child(rings)
	hum = AudioStreamPlayer.new()
	hum.stream = HUM
	hum.volume_db = -22.0
	hum.bus = &"SFX" if AudioServer.get_bus_index("SFX") >= 0 else &"Master"
	add_child(hum)
	hum.finished.connect(hum.play)
	hum.play()
	var motor = drone.get_node_or_null("drone_sound")
	if motor != null:
		_motor_db = motor.volume_db
		motor.volume_db = -80.0
	_hide_props(false)


func remove() -> void:
	var motor = drone.get_node_or_null("drone_sound") if drone != null else null
	if motor != null:
		motor.volume_db = _motor_db
	_hide_props(true)
	queue_free()


## The stock model's props and the ones the fitted prop part draws (drone_look.gd).
func _hide_props(show: bool) -> void:
	var look = drone.get_node_or_null("drone_look")
	if look == null:
		return
	if show:
		look.refresh(look.current)      # it knows which of the two sets belongs
		return
	for a in look._props:
		if is_instance_valid(a):
			a.visible = false
	if look.skeleton != null:
		for n in PROP_NODES:
			var m = look.skeleton.get_node_or_null(n)
			if m != null:
				m.visible = false


func _process(delta: float) -> void:
	if drone == null or not is_instance_valid(drone):
		return
	var dead = bool(drone.get("dead"))
	var thrust = 0.0 if dead else clampf(float(drone.get("motor_thrust")), 0.0, 1.0)
	rings.visible = not dead
	UfoFx.drive(rings, thrust, delta)
	hum.pitch_scale = lerpf(hum.pitch_scale, 0.7 + 0.9 * thrust, 1.0 - exp(-delta * 8.0))
	hum.volume_db = -80.0 if dead else lerpf(-30.0, -17.0, sqrt(thrust))
	# (The loadout redraws the props whenever a part changes.)
	_hide_t -= delta
	if _hide_t <= 0.0:
		_hide_t = 0.5
		_hide_props(false)
