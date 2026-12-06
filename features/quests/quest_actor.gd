extends Node3D
## A moving side-story actor for escort steps: Biscuit the corgi, the limping
## elk, Milo's glider. Walks (or glides) along a path of resolved points,
## following the ground, and reports `finished` at the end. No physics body.
##
## The manager (quests.gd) gives it: kind, points (Vector3, ground x/z),
## speed, heights [start, end] above ground, and wait (pause while the drone
## lags behind). It reads `drone_dist` from the manager each frame.

const Props = preload("res://features/quests/quest_props.gd")

var mgr = null
var kind := "corgi"
var points: Array = []
var speed := 2.0
var heights := Vector2(0.0, 0.0)
var wait := false
var leash := 20.0

var idx := 1
var done := false
var model: Node3D
var travelled := 0.0
var total := 1.0
var sniff := 0.0
var sniff_next := 6.0
var spook := 0.0           # elk: runs a few metres when crowded
var phase := 0.0
var _ground_t := 0.0
var _gy := 0.0


func setup(owner_mgr, actor_kind: String, pts: Array, spd: float, h: Vector2, waits: bool, leash_m: float) -> void:
	mgr = owner_mgr
	kind = actor_kind
	points = pts
	speed = spd
	heights = h
	wait = waits
	leash = leash_m
	name = "q_actor_" + kind
	total = 0.0
	for i in range(1, points.size()):
		total += Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).length()
	total = max(total, 0.1)


func _ready() -> void:
	match kind:
		"elk":
			model = Props.elk()
		"glider":
			model = Props.glider()
		_:
			model = Props.corgi()
	add_child(model)
	if not points.is_empty():
		global_position = points[0]
		_gy = points[0].y
		if points.size() > 1:
			_face(points[1], 1.0)


func _face(p: Vector3, w: float) -> void:
	var d = Vector2(p.x - global_position.x, p.z - global_position.z)
	if d.length() < 0.05:
		return
	var want = atan2(d.x, d.y)
	rotation.y = lerp_angle(rotation.y, want, clampf(w, 0.0, 1.0))


func _process(delta: float) -> void:
	if done or points.size() < 2:
		return
	phase += delta
	var dd = mgr.drone_dist(global_position) if mgr else 0.0
	var moving = true
	if wait and dd > leash * 0.7:
		moving = false
	if kind == "corgi":
		# Stops to sniff now and then (squirrels permitting).
		sniff_next -= delta
		if sniff_next <= 0.0:
			sniff = randf_range(1.0, 2.2)
			sniff_next = randf_range(5.0, 9.0)
		if sniff > 0.0:
			sniff -= delta
			moving = false
	var spd = speed
	if spook > 0.0:
		spook -= delta
		spd = speed * 3.5
		moving = true
	if moving:
		var target: Vector3 = points[idx]
		var to = Vector2(target.x - global_position.x, target.z - global_position.z)
		var step = spd * delta
		if to.length() <= step:
			global_position.x = target.x
			global_position.z = target.z
			travelled += to.length()
			idx += 1
			if idx >= points.size():
				done = true
		else:
			var m = to.normalized() * step
			global_position.x += m.x
			global_position.z += m.y
			travelled += step
			_face(target, delta * 4.0)
	_follow_ground(delta)
	_animate(moving, delta)


func _follow_ground(delta: float) -> void:
	_ground_t -= delta
	if _ground_t <= 0.0:
		_ground_t = 0.15
		var y = mgr.ground_y(global_position.x, global_position.z, global_position.y) if mgr else NAN
		if not is_nan(y):
			_gy = y
	var t = clampf(travelled / total, 0.0, 1.0)
	var h = lerpf(heights.x, heights.y, t)
	var want = _gy + h
	if kind == "glider":
		global_position.y = lerpf(global_position.y, want, min(1.0, delta * 2.0))
	else:
		global_position.y = want


func _animate(moving: bool, _delta: float) -> void:
	var body = model.get_node_or_null("body")
	match kind:
		"glider":
			model.rotation.z = sin(phase * 0.9) * 0.35
			model.rotation.x = -0.08
		"elk":
			# A limp: a dip every stride on the sore leg.
			if body:
				var s = sin(phase * 3.2) if moving else 0.0
				body.position.y = -absf(s) * 0.08 if moving else 0.0
				body.rotation.z = s * 0.05
				body.rotation.x = (0.05 if sniff > 0.0 else 0.0)
			_legs(moving, 3.2, 0.35)
		_:
			if body:
				body.position.y = absf(sin(phase * 14.0)) * 0.03 if moving else 0.0
				body.rotation.x = 0.25 if sniff > 0.0 else 0.0
			_legs(moving, 14.0, 0.6)


func _legs(moving: bool, rate: float, amp: float) -> void:
	var i = 0
	for c in model.get_children():
		if c.name.begins_with("leg"):
			var s = 1.0 if i % 3 == 0 else -1.0
			c.rotation.x = sin(phase * rate) * amp * s if moving else 0.0
			i += 1


func progress() -> float:
	return clampf(travelled / total, 0.0, 1.0)
