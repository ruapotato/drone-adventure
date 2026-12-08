extends Node
## Calls host._phys() every physics tick (SceneTree scripts get no
## _physics_process of their own).
var host

func _physics_process(_delta: float) -> void:
	host._phys()
