extends Node
## Puts every audio player in the world on the right bus, including ones
## created later (bullets, mines, animals, boss). Only players still on
## "Master" are touched, so a scene that picks its own bus keeps it.
##
##   world/music                          -> Music
##   anything under a CanvasLayer (HUDs)  -> UI
##   anything under world/animals         -> Ambience
##   everything else                      -> SFX
##
## Also applies the saved Music / SFX slider values once the drone's save is
## loaded, and a small set of measured level trims (TRIMS) for stock scenes
## whose files are much quieter / louder than the rest of the mix.

const AudioLevels = preload("res://features/ui/audio_levels.gd")

## node name -> [parent name, dB added once]. Measured with ffmpeg (RMS over
## the file, loudest 400 ms window): drone_loop.wav sits at -46 dBFS RMS,
## ~20 dB under the music and the other effects, so the motor was nearly
## inaudible. +8 dB brings it up without making it tiring.
const TRIMS := {
	"drone_sound": ["drone", 8.0],
}

var world: Node = null
var _applied_saved := false


func _ready() -> void:
	AudioLevels.ensure_buses()
	world = _find_world()
	get_tree().node_added.connect(_on_node_added)
	if world:
		_sweep(world)


func _find_world() -> Node:
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n


func _process(_delta: float) -> void:
	if _applied_saved:
		set_process(false)
		return
	var drone = world.get("drone") if world else null
	if drone != null and is_instance_valid(drone) and drone.get("inventory") is Dictionary:
		AudioLevels.apply_saved(drone.inventory)
		_applied_saved = true


func _sweep(n: Node) -> void:
	_on_node_added(n)
	for c in n.get_children():
		_sweep(c)


func _on_node_added(n: Node) -> void:
	if not (n is AudioStreamPlayer or n is AudioStreamPlayer3D or n is AudioStreamPlayer2D):
		return
	if world == null or not world.is_ancestor_of(n):
		return
	if n.bus != &"Master":
		return
	n.bus = _pick_bus(n)
	if TRIMS.has(String(n.name)) and not n.has_meta("level_trim"):
		var t = TRIMS[String(n.name)]
		if n.get_parent() and String(n.get_parent().name) == t[0]:
			n.volume_db += t[1]
			n.set_meta("level_trim", t[1])


func _pick_bus(n: Node) -> StringName:
	# By path: our sweep runs before world.gd's @onready vars are set.
	if n.get_parent() == world and n.name == "music":
		return &"Music"
	var p = n.get_parent()
	while p != null and p != world:
		if p is CanvasLayer:
			return &"UI"
		if p.name == "animals" and p.get_parent() == world:
			return &"Ambience"
		p = p.get_parent()
	return &"SFX"
