extends Node3D
## How the fitted parts look on the whoop. Child of the drone ("drone_look"),
## made and refreshed by loadout.gd on every apply(). Stock parts add
## nothing, so the stock loadout looks exactly like the plain model.
##
## Built from primitives, merged to keep draw calls down:
##   props    4 meshes on BoneAttachment3Ds of the model's prop bones (so they
##            spin with the "fly" animation), replacing the 4 stock prop meshes
##   body     ONE vertex-coloured mesh: motor bells, battery pack + strap,
##            frame extras (bumpers, canopy, carbon arms), shield emitter
##   glow     ONE unshaded additive mesh: shield ring and emitter tip
##   frame    a tinted material_override on the model's frame (no new draw)
## At most 1 + 1 extra draw calls over stock (props replace, not add).
##
## Drone space: -Z forward, +Y up. The model is flat: frame plate top at
## y = -0.0021, prop discs at y ~ -0.0022, hubs below.

const Parts = preload("res://features/parts/parts_data.gd")

const PROP_BONES := ["prop_1_2", "prop_2_2", "prop_3_2", "prop_4_2"]
const STOCK_PROPS := ["prop_1", "prop_2", "prop_3", "prop_4"]
## Hub positions of the model's prop bones (drone space), for bells/bumpers.
const HUBS := [Vector3(-0.0262, -0.0023, 0.0183), Vector3(-0.0254, -0.0023, -0.0173),
	Vector3(0.0276, -0.0022, -0.0156), Vector3(0.0265, -0.0022, 0.0202)]
const PLATE_TOP := -0.0021

## blades, colour, radius (m), glow
const PROPS := {
	"props_biblade": {"blades": 2, "color": Color(0.95, 0.95, 0.95), "r": 0.0145},
	"props_turbo": {"blades": 4, "color": Color(1.0, 0.45, 0.05), "r": 0.0145},
	"props_storm": {"blades": 5, "color": Color(0.15, 0.55, 1.0), "r": 0.0145},
	"props_vortex": {"blades": 3, "color": Color(0.75, 0.2, 1.0), "r": 0.0165, "glow": true},
}
## bell colour, size multiplier
const MOTORS := {
	"motors_eco": {"color": Color(0.2, 0.7, 0.35), "size": 0.9},
	"motors_23k": {"color": Color(0.9, 0.15, 0.1), "size": 1.0},
	"motors_27k": {"color": Color(1.0, 0.75, 0.1), "size": 1.2},
	"motors_30k": {"color": Color(0.55, 0.85, 1.0), "size": 1.4},
}
## pack size (x, y, z) and wrap colour
const BATTERIES := {
	"bat_micro": {"size": Vector3(0.009, 0.0045, 0.016), "color": Color(0.85, 0.85, 0.8)},
	"bat_450": {"size": Vector3(0.012, 0.0065, 0.024), "color": Color(0.1, 0.45, 0.95)},
	"bat_hv": {"size": Vector3(0.011, 0.0055, 0.02), "color": Color(0.95, 0.8, 0.1)},
	"bat_550": {"size": Vector3(0.013, 0.0075, 0.027), "color": Color(0.1, 0.75, 0.55)},
	"bat_race": {"size": Vector3(0.011, 0.0055, 0.022), "color": Color(0.95, 0.15, 0.15)},
	"bat_750": {"size": Vector3(0.016, 0.0105, 0.033), "color": Color(0.15, 0.15, 0.17)},
}
## plate tint and extra geometry style
const FRAMES := {
	"frame_light": {"tint": Color(0.92, 0.92, 0.95), "style": "light"},
	"frame_tank": {"tint": Color(0.95, 0.5, 0.1), "style": "brawler"},
	"frame_aero": {"tint": Color(0.2, 0.45, 0.95), "style": "aero"},
	"frame_dart": {"tint": Color(0.07, 0.07, 0.08), "style": "dart"},
}
const SHIELD_TIER := {"shield_s1": 1, "shield_s2": 2, "shield_s3": 3, "shield_s4": 4}

var drone: Node3D
var skeleton: Skeleton3D
var _body: MeshInstance3D
var _glow: MeshInstance3D
var _props: Array = []        # BoneAttachment3D nodes
var _frame_mesh: MeshInstance3D
var _body_mat: StandardMaterial3D
var _glow_mat: StandardMaterial3D
var current := {}


static func attach(p_drone: Node3D) -> Node3D:
	var look = p_drone.get_node_or_null("drone_look")
	if look == null:
		look = new()
		look.name = "drone_look"
		p_drone.add_child(look)
	return look


func _ready() -> void:
	drone = get_parent()
	# The whoop model's rig (drone_gun has a skeleton of its own).
	var model = drone.get_node_or_null("mesh") if drone else null
	skeleton = model.find_child("Skeleton3D", true, false) if model else null
	if skeleton:
		_frame_mesh = skeleton.get_node_or_null("Plane")
	_body_mat = StandardMaterial3D.new()
	_body_mat.vertex_color_use_as_albedo = true
	_body_mat.roughness = 0.45
	_body_mat.metallic = 0.35
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.vertex_color_use_as_albedo = true
	_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_body = _mi("look_body", _body_mat)
	_glow = _mi("look_glow", _glow_mat)
	if not current.is_empty():
		refresh(current)


func _mi(n: String, mat: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = n
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## loadout: {slot: part id}. Rebuilds everything (cheap: a few primitives).
func refresh(loadout: Dictionary) -> void:
	current = loadout.duplicate()
	if not is_inside_tree() or _body == null:
		return
	var body := {}
	var glow := {}
	_build_props(str(loadout.get("props", "")))
	_build_motors(body, str(loadout.get("motors", "")))
	_build_battery(body, str(loadout.get("battery", "")))
	_build_frame(body, str(loadout.get("frame", "")))
	_build_shield(body, glow, str(loadout.get("shield", "")))
	_body.mesh = _commit(body)
	_glow.mesh = _commit(glow)
	_body.visible = _body.mesh != null
	_glow.visible = _glow.mesh != null


# --- Parts ------------------------------------------------------------------------

func _build_props(id: String) -> void:
	for a in _props:
		if is_instance_valid(a):
			a.get_parent().remove_child(a)  # free the name for the new one now
			a.queue_free()
	_props.clear()
	if skeleton == null:
		return
	var info = PROPS.get(id, {})
	for n in STOCK_PROPS:
		var m = skeleton.get_node_or_null(n)
		if m:
			m.visible = info.is_empty()
	if info.is_empty():
		return
	var acc := {}
	var r: float = info.r
	var nb: int = info.blades
	var col: Color = info.color
	_add(acc, _cyl(0.0018, 0.0018, 0.0016), Transform3D.IDENTITY, col.darkened(0.3))
	for i in nb:
		var b = BoxMesh.new()
		var w = 0.0042 if nb <= 3 else 0.0034
		b.size = Vector3(r - 0.001, 0.0006, w)
		var xf = Transform3D(Basis(Vector3.UP, TAU * i / nb) * Basis(Vector3.RIGHT, deg_to_rad(14.0)),
			Vector3(0, 0, 0)) * Transform3D(Basis(), Vector3((r - 0.001) * 0.5 + 0.0012, 0, 0))
		_add(acc, b, xf, col)
	var mesh = _commit(acc)
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.4
	if info.get("glow", false):
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 2.5
	# Bone space is scaled by the model (~0.085) and has Z up: undo both so
	# the mesh is built in metres with Y up, lifted above the motor bell.
	for k in PROP_BONES.size():
		var bi = skeleton.find_bone(PROP_BONES[k])
		if bi < 0:
			continue
		var att = BoneAttachment3D.new()
		att.name = "look_" + PROP_BONES[k]
		att.bone_name = PROP_BONES[k]
		skeleton.add_child(att)
		var s = skeleton.get_bone_global_pose(bi).basis.get_scale().x * skeleton.global_basis.get_scale().x
		var mi = MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var inv = 1.0 / maxf(s, 0.0001)
		mi.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2).scaled(Vector3.ONE * inv), Vector3(0, 0, 0.0012 * inv))
		att.add_child(mi)
		_props.append(att)


func _build_motors(acc: Dictionary, id: String) -> void:
	var info = MOTORS.get(id, {})
	if info.is_empty():
		return
	var s: float = info.size
	var rad = 0.0034 * s
	var h = 0.0042 * s
	for hub in HUBS:
		var top = hub.y - 0.0003
		_add(acc, _cyl(rad, rad * 1.05, h), Transform3D(Basis(), Vector3(hub.x, top - h * 0.5, hub.z)), info.color)
		# Dark cap band so the bell reads as a motor, not a peg.
		_add(acc, _cyl(rad * 0.55, rad * 0.55, 0.0006), Transform3D(Basis(), Vector3(hub.x, top + 0.0002, hub.z)), Color(0.12, 0.12, 0.13))


func _build_battery(acc: Dictionary, id: String) -> void:
	var info = BATTERIES.get(id, {})
	if info.is_empty():
		return
	var sz: Vector3 = info.size
	var c = Vector3(0, PLATE_TOP + sz.y * 0.5, 0.004)
	var b = BoxMesh.new()
	b.size = sz
	_add(acc, b, Transform3D(Basis(), c), info.color)
	# Black strap round the middle and a red lead at the back.
	var st = BoxMesh.new()
	st.size = Vector3(sz.x + 0.0008, sz.y + 0.0008, 0.0035)
	_add(acc, st, Transform3D(Basis(), c), Color(0.05, 0.05, 0.05))
	var lead = BoxMesh.new()
	lead.size = Vector3(0.0022, 0.0018, 0.004)
	_add(acc, lead, Transform3D(Basis(), Vector3(0.0, PLATE_TOP + 0.001, c.z + sz.z * 0.5 + 0.002)), Color(0.85, 0.1, 0.08))


func _build_frame(acc: Dictionary, id: String) -> void:
	var info = FRAMES.get(id, {})
	if _frame_mesh:
		if info.is_empty():
			_frame_mesh.material_override = null
		else:
			var base = _frame_mesh.get_active_material(0)
			var m: StandardMaterial3D = base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new()
			m.albedo_color = info.tint
			if info.style == "dart":
				m.metallic = 0.6
				m.roughness = 0.25
			_frame_mesh.material_override = m
	if info.is_empty():
		return
	match info.style:
		"brawler":
			# Chunky bumper rings round each duct and a thick spine.
			for hub in HUBS:
				var t = TorusMesh.new()
				t.inner_radius = 0.0145
				t.outer_radius = 0.0185
				t.rings = 20
				t.ring_segments = 6
				_add(acc, t, Transform3D(Basis(), Vector3(hub.x, PLATE_TOP - 0.0005, hub.z)), Color(0.2, 0.2, 0.22))
			var sp = BoxMesh.new()
			sp.size = Vector3(0.016, 0.004, 0.03)
			_add(acc, sp, Transform3D(Basis(), Vector3(0, PLATE_TOP - 0.0005, -0.0005)), Color(0.95, 0.5, 0.1))
		"aero":
			# Smooth canopy over the front.
			var cs = SphereMesh.new()
			cs.radius = 0.008
			cs.height = 0.008
			cs.radial_segments = 16
			cs.rings = 6
			_add(acc, cs, Transform3D(Basis().scaled(Vector3(1.0, 0.7, 1.6)), Vector3(0, PLATE_TOP, -0.012)), Color(0.75, 0.9, 1.0))
		"dart":
			# Slim carbon X with red race stripes: low and narrow.
			for hub in HUBS:
				var d = Vector3(hub.x, 0, hub.z)
				var arm = BoxMesh.new()
				arm.size = Vector3(0.0016, 0.0008, d.length())
				var yaw = atan2(d.x, d.z)
				_add(acc, arm, Transform3D(Basis(Vector3.UP, yaw), Vector3(d.x * 0.5, PLATE_TOP + 0.0004, d.z * 0.5)), Color(0.85, 0.08, 0.08))
		"light":
			# Thin white lip on each duct.
			for hub in HUBS:
				var t = TorusMesh.new()
				t.inner_radius = 0.0148
				t.outer_radius = 0.0158
				t.rings = 20
				t.ring_segments = 4
				_add(acc, t, Transform3D(Basis(), Vector3(hub.x, PLATE_TOP, hub.z)), Color(1, 1, 1))


func _build_shield(acc: Dictionary, glow: Dictionary, id: String) -> void:
	var tier = int(SHIELD_TIER.get(id, 0))
	if tier <= 0:
		return
	var r = 0.0016 + 0.0004 * tier
	var h = 0.003 + 0.0008 * tier
	var at = Vector3(0, PLATE_TOP + h * 0.5, -0.014)
	_add(acc, _cyl(r * 0.8, r, h), Transform3D(Basis(), at), Color(0.25, 0.27, 0.3))
	var tip_col = Color(0.3, 0.85, 1.0) if tier <= 2 else Color(0.55, 0.5, 1.0)
	var tip = SphereMesh.new()
	tip.radius = r * 0.9
	tip.height = r * 1.8
	tip.radial_segments = 10
	tip.rings = 5
	_add(glow, tip, Transform3D(Basis(), at + Vector3(0, h * 0.5 + r * 0.4, 0)), Color(tip_col, 0.9))
	var ring = TorusMesh.new()
	var rr = 0.006 + 0.004 * tier
	ring.inner_radius = rr
	ring.outer_radius = rr + 0.0006 + 0.0002 * tier
	ring.rings = 32
	ring.ring_segments = 4
	_add(glow, ring, Transform3D(Basis(), at + Vector3(0, h * 0.5, 0)), Color(tip_col, 0.35 + 0.08 * tier))


# --- Mesh merging -----------------------------------------------------------------

func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var c = CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 12
	c.rings = 1
	return c


## Appends a primitive's triangles, transformed and vertex-coloured, to acc.
func _add(acc: Dictionary, prim: PrimitiveMesh, xf: Transform3D, col: Color) -> void:
	if acc.is_empty():
		acc.v = PackedVector3Array()
		acc.n = PackedVector3Array()
		acc.c = PackedColorArray()
		acc.i = PackedInt32Array()
	var arr = prim.get_mesh_arrays()
	var base = acc.v.size()
	var nb = xf.basis.inverse().transposed()
	for p in arr[Mesh.ARRAY_VERTEX]:
		acc.v.append(xf * p)
		acc.c.append(col)
	for n in arr[Mesh.ARRAY_NORMAL]:
		acc.n.append((nb * n).normalized())
	for i in arr[Mesh.ARRAY_INDEX]:
		acc.i.append(base + i)


func _commit(acc: Dictionary) -> ArrayMesh:
	if acc.is_empty():
		return null
	var arr = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = acc.v
	arr[Mesh.ARRAY_NORMAL] = acc.n
	arr[Mesh.ARRAY_COLOR] = acc.c
	arr[Mesh.ARRAY_INDEX] = acc.i
	var m = ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
