extends Node3D
## Harold: a Bigfoot, a bit over four metres of fur. Boxes on pivots with a
## small procedural animation (walk swing, arm poses, sitting). Used by the
## boss (bigfoot_boss.gd) and by the Squatch Whistle (squatch_call.gd).
## The node's origin is between his feet.

const Base = preload("res://features/bosses/boss_base.gd")

var speed := 0.0              # m/s, drives the walk cycle
var arm_l := 0.0              # degrees: 0 hanging, 90 out in front, 180 straight up
var arm_r := 0.0
var sit := false
var crouch := 0.0             # 0..1
var chew := false
var _hips: Node3D
var _torso: Node3D
var _head: Node3D
var _arms: Array = []
var _legs: Array = []
var _jaw: MeshInstance3D
var _t := 0.0
var _al := 0.0
var _ar := 0.0
var _sit := 0.0


func _ready() -> void:
	var fur = Base.mat(Color(0.36, 0.24, 0.15))
	var dark = Base.mat(Color(0.22, 0.15, 0.1))
	var skin = Base.mat(Color(0.45, 0.33, 0.25))
	_hips = Node3D.new()
	_hips.position = Vector3(0, 1.9, 0)
	add_child(_hips)
	_torso = Node3D.new()
	_hips.add_child(_torso)
	Base.box(_torso, Vector3(1.5, 1.7, 0.95), Vector3(0, 0.85, 0), fur)
	Base.box(_torso, Vector3(1.75, 0.6, 1.05), Vector3(0, 1.5, 0), fur)          # shoulders
	Base.box(_torso, Vector3(1.2, 0.5, 0.9), Vector3(0, 0.15, 0.02), dark)
	_head = Node3D.new()
	_head.position = Vector3(0, 1.95, -0.05)
	_torso.add_child(_head)
	Base.box(_head, Vector3(0.75, 0.8, 0.75), Vector3(0, 0.3, 0), fur)
	Base.box(_head, Vector3(0.5, 0.25, 0.3), Vector3(0, 0.75, 0.05), fur)        # the crest
	Base.box(_head, Vector3(0.55, 0.42, 0.1), Vector3(0, 0.28, -0.39), skin)
	for sx in [-0.14, 0.14]:
		Base.ball(_head, 0.06, Vector3(sx, 0.38, -0.44), Base.mat(Color(0.05, 0.04, 0.03)), Vector3.ONE, 6)
	Base.box(_head, Vector3(0.6, 0.08, 0.12), Vector3(0, 0.5, -0.4), dark)       # brow
	_jaw = Base.box(_head, Vector3(0.36, 0.1, 0.1), Vector3(0, 0.12, -0.42), dark)
	for sx in [-1.0, 1.0]:
		var arm = Node3D.new()
		arm.position = Vector3(sx * 0.98, 1.6, 0)
		_torso.add_child(arm)
		Base.box(arm, Vector3(0.42, 1.9, 0.45), Vector3(0, -0.85, 0), fur)
		Base.box(arm, Vector3(0.5, 0.45, 0.5), Vector3(0, -1.9, 0), skin)        # hand
		_arms.append(arm)
		var leg = Node3D.new()
		leg.position = Vector3(sx * 0.42, 0, 0)
		_hips.add_child(leg)
		Base.box(leg, Vector3(0.55, 1.7, 0.6), Vector3(0, -0.85, 0), fur)
		Base.box(leg, Vector3(0.6, 0.25, 1.15), Vector3(0, -1.78, -0.25), skin)  # the big foot
		_legs.append(leg)


func _process(delta: float) -> void:
	_t += delta * (2.0 + speed * 0.9)
	var k = 1.0 - exp(-delta * 8.0)
	_al = lerpf(_al, arm_l, k)
	_ar = lerpf(_ar, arm_r, k)
	_sit = lerpf(_sit, 1.0 if sit else 0.0, k * 0.6)
	var walk = clampf(speed / 6.0, 0.0, 1.0)
	var sw = sin(_t) * 32.0 * walk
	_legs[0].rotation_degrees.x = lerpf(sw, 88.0, _sit)
	_legs[1].rotation_degrees.x = lerpf(-sw, 88.0, _sit)
	# (He faces -Z: a positive turn swings a hanging limb forward.)
	_arms[0].rotation_degrees.x = _al + (-sw * 0.8 if _al < 20.0 else 0.0)
	_arms[1].rotation_degrees.x = _ar + (sw * 0.8 if _ar < 20.0 else 0.0)
	_hips.position.y = lerpf(1.9 - crouch * 0.6 + absf(sin(_t)) * 0.08 * walk, 0.45, _sit)
	_torso.rotation_degrees.x = lerpf(-8.0 * walk - crouch * 25.0, 6.0, _sit)
	_jaw.position.y = 0.12 - (absf(sin(_t * 3.0)) * 0.06 if chew else 0.0)
	_head.rotation_degrees.x = sin(_t * 0.5) * 3.0


## World position of a raised hand (where a caught whoop sits).
func hand() -> Vector3:
	return global_transform * Vector3(0.98, 5.6, -0.2)


func back() -> Vector3:
	return global_transform * Vector3(0.2, (1.6 if sit else 3.2), 0.55)
