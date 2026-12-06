extends VehicleBody3D

var start_time = 1
var init_angle = null
var crashed = false
var beeing_helped = false
var tp_cooldown = 0
# Called when the node enters the scene tree for the first time.
func _ready():
	pass


## city.gd spawns cars with set_deferred() position/rotation, so until the
## deferred calls run a car sits at the world origin (y = 0 would read as
## "fell off the map"). Its first _process happens to come after that today,
## but don't rely on it: the checks below only start once the car has had a
## physics tick, by which time it is where city.gd put it.
var placed = false

func _physics_process(_delta):
	if not placed:
		placed = true
		init_angle = global_basis.get_rotation_quaternion()

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	if not placed:
		return
	if crashed and not $expload_effect.emitting:
		$eng_sounds.stream = load("res://import/Audio/spaceEngineLarge_000.ogg")
		$eng_sounds.play()
		$expload_effect.emitting = true
	
	if tp_cooldown < 0:
		tp_cooldown -= delta
	# Remove is falls off map
	if global_position.y < 30:
		crashed = true
	
	#Remove is stops unexpectedly 
	start_time -= delta
	if start_time < 0 and linear_velocity.length() < .1:
		crashed = true
	#steering = 1.0
	if not crashed:
		engine_force = 100.0
	if crashed:
		engine_force = 0
	# Turned or tipped more than ~30 degrees from how it was placed. (This was
	# a difference of Euler angles, which reads ~2 pi for a car facing south
	# that wobbles across the +-180 degree wrap.)
	if init_angle.angle_to(global_basis.get_rotation_quaternion()) > .5 and not crashed:
		crashed = true

		#print("CRASH!!!")
	#print((init_angle - global_rotation).length())


func _on_eng_sounds_finished():
	$eng_sounds.play()
