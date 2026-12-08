extends StaticBody3D
## Something in the Candy City that answers the drone's tools:
##   paintball launcher  -> paint_hit(point, normal, color)   (any body)
##   shock pulse         -> shock_hit(drone, strength)        (group "shockable")
## candy_finds.gd react() makes these; the callbacks do the rest. With a
## shape it is solid (world layer and the airsoft layer); without one it is
## only a listener.

var on_paint := Callable()
var on_shock := Callable()


func _ready() -> void:
	if on_shock.is_valid():
		add_to_group("shockable")


func paint_hit(point: Vector3, normal: Vector3, color: Color) -> void:
	if on_paint.is_valid():
		on_paint.call(point, normal, color)


func shock_hit(drone, strength: float) -> void:
	if on_shock.is_valid():
		on_shock.call(drone, strength)
