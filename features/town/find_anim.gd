extends Node3D
## A small moving part of a one-off secret (features/town/town_finds.gd,
## town_odd.gd): the model train, a mirror ball, the church bell, a runaway
## hamster ball, the plywood wall you burst through. Built off-tree by a
## worker; town.gd starts, stops, shows, hides and moves it.

var mode := "spin"          # spin | orbit | buck | pulse | swing | bob | shake | still
var params := {}
var active := false
var _t := 0.0
var _home := Transform3D.IDENTITY
var _kick := 0.0            # > 0: active for this long, then off again
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _move := 0.0            # > 0: gliding to _to
var _move_len := 1.0


func _ready() -> void:
	_home = transform
	if params.get("basis") is Basis:
		_home.basis = params.basis
		transform = _home
	if mode == "orbit":
		_process(0.0)          # (parked on the track, not at its middle)
	if bool(params.get("hidden", false)):
		set_shown(false)
	set_process(active)


func set_active(on: bool) -> void:
	if on == active:
		return
	active = on
	_kick = 0.0
	set_process(on or _move > 0.0)
	if not on and mode in ["buck", "pulse", "swing", "bob", "shake"]:
		transform = _home


## Runs for `seconds`, then stops by itself (a bell that was bumped).
func kick(seconds: float) -> void:
	set_active(true)
	_t = 0.0
	_kick = seconds


## Shows / hides the part; anything solid in it stops colliding when hidden.
func set_shown(on: bool) -> void:
	visible = on
	for c in get_children():
		if c is CollisionObject3D:
			for s in c.get_children():
				if s is CollisionShape3D:
					s.set_deferred("disabled", not on)


## Glides to `pos` (parent frame) in `seconds` (the thing you chase).
func move_to(pos: Vector3, seconds := 0.6) -> void:
	_from = _home.origin
	_to = pos
	_move = maxf(seconds, 0.05)
	_move_len = _move
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	if _move > 0.0:
		_move = maxf(0.0, _move - delta)
		var k = 1.0 - _move / _move_len
		_home.origin = _from.lerp(_to, k * k * (3.0 - 2.0 * k))
		transform = Transform3D(_home.basis, _home.origin + Vector3(0, sin(k * PI) * float(params.get("hop", 0.0)), 0))
		if _move <= 0.0 and not active:
			set_process(false)
			return
		if not active:
			return
	if _kick > 0.0:
		_kick -= delta
		if _kick <= 0.0:
			set_active(false)
			return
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
		"swing":
			# A pendulum about its pivot (the node's origin), dying away when kicked.
			var amp = float(params.get("amp", 0.5)) * (clampf(_kick / 2.0, 0.0, 1.0) if _kick > 0.0 else 1.0)
			var axis: Vector3 = params.get("axis", Vector3.RIGHT)
			transform = Transform3D(_home.basis * Basis(axis, sin(_t * speed * 3.0) * amp), _home.origin)
		"bob":
			transform = Transform3D(_home.basis * Basis(Vector3.UP, sin(_t * speed * 0.7) * 0.3),
				_home.origin + Vector3(0, sin(_t * speed) * float(params.get("amp", 0.08)), 0))
		"shake":
			var a = float(params.get("amp", 0.12))
			transform = Transform3D(_home.basis * Basis(Vector3.FORWARD, sin(_t * speed * 9.0) * a) * Basis(Vector3.RIGHT, sin(_t * speed * 7.0) * a * 0.6), _home.origin)
