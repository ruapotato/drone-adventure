extends Node3D
## The Glow Pit's light show: coloured spots sweeping down through the haze
## from the roof, and thin laser lines scanning the walls.
##
## Drawn only: additive cones and lines on no physics layer, which read
## nothing from the match and change nothing in it. arena_geo_neon.gd adds this
## under the venue's root (so it goes with the venue) and not at all when the
## game runs without a display.

const Kit = preload("res://features/dogfight/mesh_kit.gd")

var geo = null
var t := 0.0
var spots: MultiMesh
var lasers: MultiMesh
var _spot_at: Array = []      # [mount position, colour, speed, phase, swing]
var _laser_at: Array = []     # [origin, colour, speed, phase]


func setup(p_geo) -> void:
	geo = p_geo
	var cols = [Color(1.0, 0.2, 0.6), Color(0.2, 0.8, 1.0), Color(0.5, 1.0, 0.3), Color(1.0, 0.8, 0.2), Color(0.7, 0.35, 1.0), Color(0.2, 1.0, 0.8)]
	# A spot: a long thin cone, apex at the mount, pointing down its own -y.
	var k = Kit.new()
	var n = 10
	for i in n:
		var a0 = i * TAU / n
		var a1 = (i + 1) * TAU / n
		var p0 = Vector3(cos(a0) * 1.5, -11.5, sin(a0) * 1.5)
		var p1 = Vector3(cos(a1) * 1.5, -11.5, sin(a1) * 1.5)
		k._tri("shaft", Vector3.ZERO, p0, p1, Vector3.UP, Vector3.UP, Vector3.UP, Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0))
	spots = MultiMesh.new()
	spots.transform_format = MultiMesh.TRANSFORM_3D
	spots.use_colors = true
	spots.mesh = k.build()
	for i in 6:
		_spot_at.append([Vector3(-20.0 + i * 8.0, geo.h - 0.3, -5.0 if i % 2 == 0 else 5.0), cols[i], 0.25 + 0.06 * i, i * 1.3, 0.5])
	spots.instance_count = _spot_at.size()
	_add(spots)
	# A laser: a hair-thin line 60 m long from a point on an end wall.
	var kl = Kit.new()
	kl.box("shaft", Vector3(0, 0, -30), Vector3(0.025, 0.025, 60.0), Color(1, 1, 1, 0.55), Basis.IDENTITY, 1.0)
	lasers = MultiMesh.new()
	lasers.transform_format = MultiMesh.TRANSFORM_3D
	lasers.use_colors = true
	lasers.mesh = kl.build()
	for i in 6:
		var sx = -1.0 if i % 2 == 0 else 1.0
		_laser_at.append([Vector3(sx * (geo.hx - 0.2), 10.6, -10.0 + (i / 2) * 10.0), cols[(i + 3) % 6], 0.17 + 0.05 * i, i * 2.1, sx])
	lasers.instance_count = _laser_at.size()
	_add(lasers)
	for i in _spot_at.size():
		spots.set_instance_color(i, _spot_at[i][1])
	for i in _laser_at.size():
		lasers.set_instance_color(i, _laser_at[i][1])
	_process(0.0)


func _add(mm: MultiMesh) -> void:
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.layers = Kit.LAYER
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-40, -2, -30), Vector3(80, 16, 60))
	add_child(mmi)


func _process(delta: float) -> void:
	if geo == null:
		return
	t += delta
	# With the lights out the rig goes off too.
	var arena = get_parent().get_parent() if get_parent() != null else null
	var on = arena == null or float(arena.get("dark")) < 0.5
	if spots.visible_instance_count != (-1 if on else 0):
		spots.visible_instance_count = -1 if on else 0
		lasers.visible_instance_count = -1 if on else 0
	for i in _spot_at.size():
		var s: Array = _spot_at[i]
		var a = t * float(s[2]) + float(s[3])
		var b = Basis(Vector3(1, 0, 0), sin(a) * float(s[4])) * Basis(Vector3(0, 0, 1), cos(a * 0.7) * float(s[4]))
		spots.set_instance_transform(i, Transform3D(b, s[0]))
	for i in _laser_at.size():
		var l: Array = _laser_at[i]
		var a = t * float(l[2]) + float(l[3])
		# Pointing down the hall (its -z turned to face the far end), nodding and swinging a little.
		var yaw = (PI * 0.5 if float(l[4]) < 0.0 else -PI * 0.5) + sin(a) * 0.45
		var b = Basis(Vector3.UP, yaw + PI) * Basis(Vector3(1, 0, 0), -0.08 + sin(a * 1.3) * 0.1)
		lasers.set_instance_transform(i, Transform3D(b, l[0]))
