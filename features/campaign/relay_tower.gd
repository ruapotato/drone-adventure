extends Node3D
## A video relay tower: landing pad, lattice mast, antenna, status light,
## a tall beam while it is broken (so it can be found from far away) and a
## name tag. Built from primitives in code; campaign.gd owns the logic.

const MeshKit = preload("res://features/exploration/mesh_kit.gd")

const PAD_SIZE = Vector3(4.0, 0.4, 4.0)
const MAST_HEIGHT = 8.0
## The tall variant (`tall`: Sutherlin's radio tower): a red-and-white
## lattice mast beside the pad, one merged mesh. Its legs, top deck and
## equipment hut collide; the braces do not (a whoop can fly up inside it).
const TALL_HEIGHT = 38.0
const TALL_SPIRE = 5.0
const TALL_BASE = 2.2            # half width at the foot
const TALL_TOP = 0.45            # ... and under the deck
const TALL_BAYS = 8
const TALL_OFFSET = Vector3(0.0, 0.0, -8.0)   # mast axis from the pad centre

var relay_name = "Relay"
var footing_depth = 0.0   # concrete block under the pad, down into the ground
var floating = false      # sky platform with nothing under it
var tall = false          # lattice radio tower instead of the small mast
var restored = false
var placed = false

var _mast_top: Node3D
var _light_mat: StandardMaterial3D
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _label: Label3D
var _blink = 0.0
var _footing: MeshInstance3D
var _footing_shape: CollisionShape3D
var _footing_mat: StandardMaterial3D
var _air_mat: StandardMaterial3D   # tall: the aircraft warning light on top


func _ready():
	var metal = _mat(Color(0.55, 0.57, 0.6), false)
	var dark = _mat(Color(0.18, 0.19, 0.21), false)
	var stripe = _mat(Color(0.95, 0.45, 0.1), false)

	# Pad (also the failsafe respawn point and a place to land and charge).
	var body = StaticBody3D.new()
	body.name = "relay_pad"
	var shape = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = PAD_SIZE
	shape.shape = box
	shape.position.y = PAD_SIZE.y * 0.5
	body.add_child(shape)
	add_child(body)
	_box(PAD_SIZE, Vector3(0, PAD_SIZE.y * 0.5, 0), dark)
	# Footing: reaches into the ground so a slope never shows a gap.
	_footing_mat = _mat(Color(0.48, 0.47, 0.44), false)
	_footing_mat.metallic = 0.0
	_footing_mat.roughness = 0.95
	_footing = MeshInstance3D.new()
	_footing.mesh = BoxMesh.new()
	_footing.material_override = _footing_mat
	add_child(_footing)
	_footing_shape = CollisionShape3D.new()
	_footing_shape.shape = BoxShape3D.new()
	body.add_child(_footing_shape)
	set_footing(footing_depth)
	_box(Vector3(PAD_SIZE.x * 0.7, 0.02, 0.25), Vector3(0, PAD_SIZE.y + 0.01, 0), stripe)
	_box(Vector3(0.25, 0.02, PAD_SIZE.z * 0.7), Vector3(0, PAD_SIZE.y + 0.01, 0), stripe)
	if floating:
		var under = CylinderMesh.new()
		under.top_radius = 2.6
		under.bottom_radius = 0.2
		under.height = 3.0
		var mi = MeshInstance3D.new()
		mi.mesh = under
		mi.material_override = dark
		mi.position = Vector3(0, -1.5, 0)
		add_child(mi)

	# Mast at the pad's edge so the pad stays clear for landing.
	var base = Node3D.new()
	base.position = Vector3(PAD_SIZE.x * 0.5 - 0.35, PAD_SIZE.y, PAD_SIZE.z * 0.5 - 0.35)
	add_child(base)
	if tall:
		_build_tall(base, metal, stripe)
	else:
		_build_mast(base, metal, stripe)

	# Beam: a tall faint column, visible over the hills while broken.
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.disable_receive_shadows = true
	# Fade out up close so it marks the spot from afar without filling the view.
	_beam_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_beam_mat.distance_fade_min_distance = 12.0
	_beam_mat.distance_fade_max_distance = 70.0
	_beam = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = 0.35
	cm.bottom_radius = 0.9
	cm.height = 140.0
	cm.radial_segments = 8
	cm.rings = 1
	cm.cap_top = false
	cm.cap_bottom = false
	_beam.mesh = cm
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.position = (TALL_OFFSET if tall else base.position) + Vector3(0, 70.0, 0)
	add_child(_beam)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.fixed_size = true
	_label.pixel_size = 0.0012
	_label.font_size = 28
	_label.outline_size = 8
	_label.no_depth_test = true
	# (Tall: the name stays down by the pad, where it is read.)
	_label.position = Vector3(0, (6.0 if tall else MAST_HEIGHT) + 2.0, 0)
	_label.visibility_range_end = 70.0
	add_child(_label)
	_apply_state()


## The small valley mast: two tube sections, cross arms, a clover-leaf
## antenna and the status bulb.
func _build_mast(base: Node3D, metal: Material, stripe: Material) -> void:
	var lower = _cyl(0.09, 0.14, MAST_HEIGHT * 0.6, metal)
	lower.position.y = MAST_HEIGHT * 0.3
	base.add_child(lower)
	_mast_top = Node3D.new()
	_mast_top.position.y = MAST_HEIGHT * 0.6
	base.add_child(_mast_top)
	var upper = _cyl(0.05, 0.09, MAST_HEIGHT * 0.4, metal)
	upper.position.y = MAST_HEIGHT * 0.2
	_mast_top.add_child(upper)
	for i in 3:
		var arm = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = Vector3(1.4 - i * 0.3, 0.05, 0.05)
		arm.mesh = bm
		arm.material_override = metal
		arm.position.y = 0.6 + i * 0.9
		arm.rotation.y = i * 1.05
		_mast_top.add_child(arm)
	# Little clover-leaf antenna on top, like the one on the drone.
	var ant = MeshInstance3D.new()
	var tm = TorusMesh.new()
	tm.inner_radius = 0.12
	tm.outer_radius = 0.2
	ant.mesh = tm
	ant.material_override = stripe
	ant.position.y = MAST_HEIGHT * 0.4 + 0.25
	ant.rotation.x = PI * 0.5
	_mast_top.add_child(ant)
	_light_mat = StandardMaterial3D.new()
	_light_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_light_mat.emission_enabled = true
	var bulb = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	bulb.mesh = sm
	bulb.material_override = _light_mat
	bulb.position.y = MAST_HEIGHT * 0.4 + 0.55
	_mast_top.add_child(bulb)


## Sutherlin's radio tower: a tapering four-leg lattice in red and white
## bays beside the pad (the pad stays clear), a small deck on top, a spire
## with panel antennas that hangs bent over while the relay is broken, and
## an aircraft warning light that only blinks once it is back on the air.
## The usual red / green status bulb is on a short post at the pad's corner.
func _build_tall(base: Node3D, metal: Material, stripe: Material) -> void:
	var red = MeshKit.mat(Color("#c8402c"), 0.0, 0.6, 0.3)
	var white = MeshKit.mat(Color("#ece8e0"), 0.0, 0.6, 0.3)
	var concrete = MeshKit.mat(Color("#8a8a86"))
	var roof = MeshKit.mat(Color("#4a4f55"), 0.0, 0.5, 0.5)
	var kit = MeshKit.new()
	var mast_body = StaticBody3D.new()
	mast_body.name = "relay_mast"
	mast_body.position = TALL_OFFSET
	add_child(mast_body)
	kit.body = mast_body
	# Footing slab (sunk, so a slight slope shows no gap).
	kit.box(Vector3(TALL_BASE * 2.0 + 1.6, 3.0, TALL_BASE * 2.0 + 1.6), MeshKit.at(Vector3(0, -1.3, 0)), concrete)
	var corners = [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	for b in TALL_BAYS:
		var y0 = 0.2 + (TALL_HEIGHT - 0.2) * b / TALL_BAYS
		var y1 = 0.2 + (TALL_HEIGHT - 0.2) * (b + 1) / TALL_BAYS
		var h0 = lerpf(TALL_BASE, TALL_TOP, float(b) / TALL_BAYS)
		var h1 = lerpf(TALL_BASE, TALL_TOP, float(b + 1) / TALL_BAYS)
		var m = red if b % 2 == 0 else white
		for i in 4:
			var c0: Vector2 = corners[i]
			var c1: Vector2 = corners[(i + 1) % 4]
			var a0 = Vector3(c0.x * h0, y0, c0.y * h0)
			var a1 = Vector3(c0.x * h1, y1, c0.y * h1)
			var b0 = Vector3(c1.x * h0, y0, c1.y * h0)
			var b1 = Vector3(c1.x * h1, y1, c1.y * h1)
			kit.beam(a0, a1, 0.2, m)
			kit.beam(a0, b1, 0.07, m, false)
			kit.beam(b0, a1, 0.07, m, false)
			kit.beam(a1, b1, 0.1, m, false)
	# Deck on top (something to land on) with a low rail.
	var dh = TALL_TOP + 0.9
	kit.box(Vector3(dh * 2.0, 0.14, dh * 2.0), MeshKit.at(Vector3(0, TALL_HEIGHT + 0.07, 0)), roof)
	for i in 4:
		var c0: Vector2 = corners[i]
		var c1: Vector2 = corners[(i + 1) % 4]
		kit.beam(Vector3(c0.x * dh, TALL_HEIGHT + 0.6, c0.y * dh), Vector3(c1.x * dh, TALL_HEIGHT + 0.6, c1.y * dh), 0.05, white, false)
		kit.beam(Vector3(c0.x * dh, TALL_HEIGHT, c0.y * dh), Vector3(c0.x * dh, TALL_HEIGHT + 0.6, c0.y * dh), 0.05, white, false)
	# Equipment hut at the foot, away from the pad.
	kit.box(Vector3(2.6, 2.2, 2.0), MeshKit.at(Vector3(TALL_BASE + 2.6, 1.1, -0.6)), white)
	kit.box(Vector3(2.9, 0.14, 2.3), MeshKit.at(Vector3(TALL_BASE + 2.6, 2.27, -0.6)), roof, false)
	# Status post at the pad's corner.
	var from_mast = base.position - TALL_OFFSET
	kit.cyl(0.05, 0.07, 2.4, MeshKit.at(from_mast + Vector3(0, 1.2, 0)), metal, 6, false)
	var mi = MeshInstance3D.new()
	mi.name = "mast_mesh"
	mi.mesh = kit.commit()
	mi.position = TALL_OFFSET
	add_child(mi)
	_light_mat = StandardMaterial3D.new()
	_light_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_light_mat.emission_enabled = true
	var bulb = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	bulb.mesh = sm
	bulb.material_override = _light_mat
	bulb.position = base.position + Vector3(0, 2.5, 0)
	add_child(bulb)
	# Spire: bent over while broken (see _apply_state).
	_mast_top = Node3D.new()
	_mast_top.position = TALL_OFFSET + Vector3(0, TALL_HEIGHT + 0.14, 0)
	add_child(_mast_top)
	var spire = _cyl(0.06, 0.12, TALL_SPIRE, white)
	spire.position.y = TALL_SPIRE * 0.5
	_mast_top.add_child(spire)
	for i in 3:
		var panel = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = Vector3(0.22, 1.3, 0.08)
		panel.mesh = bm
		panel.material_override = white
		var a = i * TAU / 3.0
		panel.position = Vector3(cos(a) * 0.3, 2.2, sin(a) * 0.3)
		panel.rotation.y = -a + PI * 0.5
		_mast_top.add_child(panel)
	var ant = MeshInstance3D.new()
	var tm = TorusMesh.new()
	tm.inner_radius = 0.2
	tm.outer_radius = 0.32
	ant.mesh = tm
	ant.material_override = stripe
	ant.position.y = 4.0
	_mast_top.add_child(ant)
	_air_mat = StandardMaterial3D.new()
	_air_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_air_mat.albedo_color = Color(0.25, 0.03, 0.02)
	_air_mat.emission_enabled = true
	_air_mat.emission = Color(1.0, 0.1, 0.05)
	_air_mat.emission_energy_multiplier = 0.0
	var lamp = MeshInstance3D.new()
	var lm = SphereMesh.new()
	lm.radius = 0.3
	lm.height = 0.6
	lm.radial_segments = 10
	lm.rings = 5
	lamp.mesh = lm
	lamp.material_override = _air_mat
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.position.y = TALL_SPIRE + 0.3
	_mast_top.add_child(lamp)


func _mat(c: Color, glow: bool) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.6
	m.metallic = 0.4
	if glow:
		m.emission_enabled = true
		m.emission = c
	return m


func _box(size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var bm = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	return mi


func _cyl(top: float, bottom: float, h: float, m: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = top
	cm.bottom_radius = bottom
	cm.height = h
	cm.radial_segments = 6
	mi.mesh = cm
	mi.material_override = m
	return mi


func set_footing(depth: float):
	footing_depth = depth
	if _footing == null:
		return
	_footing.visible = depth > 0.01
	_footing_shape.disabled = depth <= 0.01
	var size = Vector3(PAD_SIZE.x + 0.3, maxf(depth, 0.01), PAD_SIZE.z + 0.3)
	(_footing.mesh as BoxMesh).size = size
	(_footing_shape.shape as BoxShape3D).size = size
	_footing.position.y = -size.y * 0.5 + 0.05
	_footing_shape.position.y = _footing.position.y


## World position of the landing pad's top centre.
func pad_top() -> Vector3:
	return global_position + Vector3(0, PAD_SIZE.y, 0)


## Where the video antenna sits (the signal is measured from here).
func antenna_point() -> Vector3:
	if tall:
		return global_position + TALL_OFFSET + Vector3(0, TALL_HEIGHT + 4.0, 0)
	return global_position + Vector3(0, PAD_SIZE.y + MAST_HEIGHT, 0)


## Tall: the middle of the deck on top (a place for a reward).
func deck_point() -> Vector3:
	return global_position + TALL_OFFSET + Vector3(0, TALL_HEIGHT + 0.14, 0)


func set_restored(value: bool):
	restored = value
	if is_inside_tree():
		_apply_state()


func set_label_extra(text: String):
	if _label:
		_label.text = relay_name.to_upper() + "\n" + text


func _apply_state():
	if _mast_top == null:
		return
	# A broken tower has its top section bent over.
	_mast_top.rotation_degrees = Vector3(0, 0, 0) if restored else Vector3(0, 0, 28)
	_beam.visible = not restored
	var c = Color(0.2, 1.0, 0.35) if restored else Color(1.0, 0.18, 0.12)
	_light_mat.albedo_color = c
	_light_mat.emission = c
	_beam_mat.albedo_color = Color(c.r, c.g, c.b, 0.16)
	set_label_extra("ONLINE" if restored else "OFFLINE")


func _process(delta):
	# Slow blink: broken towers blink red, restored ones pulse green.
	_blink += delta
	var on = fmod(_blink, 1.2) < 0.25 if not restored else true
	var energy = (3.0 if on else 0.2) if not restored else 1.5 + sin(_blink * 2.0)
	_light_mat.emission_energy_multiplier = energy
	if _air_mat != null:
		# Aircraft warning light: dark while off the air, a slow red flash after.
		var flash = restored and fmod(_blink, 1.6) < 0.5
		_air_mat.emission_energy_multiplier = 4.0 if flash else 0.0
