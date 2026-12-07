extends Node3D
## A small moving part of a one-off secret (features/town/town_finds.gd):
## the model train, a mirror ball, a hamster wheel, the mechanical heifer.
## Built off-tree by the interior worker; town.gd starts and stops it.

var mode := "spin"          # spin | orbit | buck | pulse
var params := {}
var active := false
var _t := 0.0
var _home := Transform3D.IDENTITY


func _ready() -> void:
	_home = transform
	if params.get("basis") is Basis:
		_home.basis = params.basis
		transform = _home
	if mode == "orbit":
		_process(0.0)          # (parked on the track, not at its middle)
	set_process(active)


func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	set_process(on)
	if not on and mode in ["buck", "pulse"]:
		transform = _home


func _process(delta: float) -> void:
	_t += delta
	var speed = float(params.get("speed", 1.5))
	match mode:
		"spin":
			var axis: Vector3 = params.get("axis", Vector3.UP)
			transform = Transform3D(_home.basis * Basis(axis, _t * speed), _home.origin)
		"orbit":
			var a = _t * speed
			var rx = float(params.get("rx", 1.0))
			var rz = float(params.get("rz", 0.5))
			var p = Vector3(cos(a) * rx, 0.0, sin(a) * rz)
			var dir = Vector3(-sin(a) * rx, 0.0, cos(a) * rz).normalized()
			transform = Transform3D(_home.basis * Basis(Vector3.UP, atan2(dir.x, dir.z)), _home.origin + _home.basis * p)
		"buck":
			var b = Basis(Vector3.RIGHT, sin(_t * 5.3) * 0.3) * Basis(Vector3.FORWARD, sin(_t * 3.1) * 0.14) * Basis(Vector3.UP, sin(_t * 1.3) * 0.5)
			transform = Transform3D(_home.basis * b, _home.origin + Vector3(0, absf(sin(_t * 5.3)) * 0.07, 0))
		"pulse":
			transform = Transform3D(_home.basis.scaled(Vector3.ONE * (1.0 + 0.14 * sin(_t * speed * 2.0))), _home.origin)
