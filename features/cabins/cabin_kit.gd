extends RefCounted
## Geometry for the log cabins: turns the original portal_home.tscn into a
## "near" cabin (same physics logs and sky-city portal, standing on a stone
## plinth, with a doorway) and builds the matching single-surface impostor
## mesh used for every far cabin.
##
## Cabin local frame: origin = centre of the floor (top of the plinth),
## the doorway faces local -Z.

const PortalHome = preload("res://portal_home.tscn")

## portal_home's footprint is z = 0..8.57; this puts its centre on our origin.
const PH_OFFSET := Vector3(0.0, 0.0, -4.285)

## Plinth (stone foundation) and porch, in the cabin frame.
const PLINTH_HALF := Vector2(5.3, 5.3)
const PLINTH_DEPTH := 4.2          # reaches this far below the floor
const CAP_HEIGHT := 0.22
const PORCH_HALF_X := 2.3
const PORCH_FRONT := -7.4           # z of the porch's outer edge
const DOOR_HALF := 0.6              # half width of the doorway in the front wall

## Where the floor's outer edge is, for ground sampling (radius in metres).
const FOOTPRINT_RADIUS := 7.6

## Colours (sRGB, used as vertex colours).
const C_LOG := Color(0.1875, 0.1152, 0.0626)       # Log_1 material albedo
const C_ROOF := Color(0.30, 0.29, 0.28)         # wall_texture average
const C_PORTAL := Color(0.02, 0.02, 0.025)
const C_STONE := Color(0.46, 0.44, 0.41)
const C_CAP := Color(0.33, 0.31, 0.29)

## Rest poses of portal_home's rigid bodies (relative to the portal_home
## root), measured by letting the cabin settle on a flat floor for 10 s.
## The near cabin starts with every body asleep in these poses, so nothing
## simulates, nothing jitters, and the impostor matches exactly.
const SIDE := Basis(Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0))
const POSES := {
	"segment/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 0.233, 0.0)),
	"segment4/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 0.231, 8.569)),
	"segment5/RigidBody3D": Transform3D(SIDE, Vector3(4.306, 0.716, 4.266)),
	"segment6/RigidBody3D": Transform3D(SIDE, Vector3(-4.336, 0.718, 4.264)),
	"segment2/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 1.208, -0.007)),
	"segment7/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 1.202, 8.559)),
	"segment8/RigidBody3D": Transform3D(SIDE, Vector3(4.301, 1.688, 4.263)),
	"segment9/RigidBody3D": Transform3D(SIDE, Vector3(-4.343, 1.702, 4.252)),
	"segment3/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 2.191, -0.015)),
	"segment10/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 2.190, 8.550)),
	"segment11/RigidBody3D": Transform3D(SIDE, Vector3(4.300, 2.679, 4.261)),
	"segment12/RigidBody3D": Transform3D(SIDE, Vector3(-4.354, 2.691, 4.241)),
	"simple_top/RigidBody3D": Transform3D(Basis(), Vector3(0.0, 4.668, 4.276)),
}
## The bottom front log is replaced by two short logs to leave a doorway.
const DOOR_SEGMENT := "segment"

## Crystal spots (cabin frame): one on the porch, one inside by the door.
const CRYSTAL_SPOTS := [Vector3(1.6, 0.55, -6.4), Vector3(-2.6, 0.55, -2.4)]

## The portal's animated noise only runs within this distance.
const PORTAL_ANIM_RANGE := 40.0

## Where the drone lands when it comes back from the sky city.
const RETURN_SPOT := Vector3(0.0, 1.2, -6.4)

const NEAR_VIS_END := 165.0
const NEAR_VIS_MARGIN := 20.0       # Godot fades over [end - margin, end + margin]


# --- Mesh accumulator --------------------------------------------------------

class Acc:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var i := PackedInt32Array()

	func add_mesh(mesh: Mesh, xf: Transform3D, color: Color) -> void:
		for s in mesh.get_surface_count():
			var a = mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var norms = a[Mesh.ARRAY_NORMAL]
			var idx = a[Mesh.ARRAY_INDEX]
			var base = v.size()
			var nb = xf.basis.inverse().transposed()
			for k in verts.size():
				v.append(xf * verts[k])
				n.append((nb * norms[k]).normalized() if norms != null and norms.size() > k else Vector3.UP)
				c.append(color)
			if idx != null and idx.size() > 0:
				for k in idx:
					i.append(base + k)
			else:
				for k in verts.size():
					i.append(base + k)

	func add_box(center: Vector3, size: Vector3, color: Color, xf := Transform3D()) -> void:
		var b = BoxMesh.new()
		b.size = size
		add_mesh(b, xf * Transform3D(Basis(), center), color)

	func commit(material: Material = null) -> ArrayMesh:
		var a = []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = n
		a[Mesh.ARRAY_COLOR] = c
		a[Mesh.ARRAY_INDEX] = i
		var m = ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		if material:
			m.surface_set_material(0, material)
		return m


# --- Helpers -------------------------------------------------------------------

## Transform of `n` relative to `root`, without needing the tree.
static func rel_xform(root: Node, n: Node) -> Transform3D:
	var t = Transform3D()
	var cur = n
	while cur != null and cur != root:
		if cur is Node3D:
			t = cur.transform * t
		cur = cur.get_parent()
	return t


static func _visible_chain(root: Node, n: Node) -> bool:
	var cur = n
	while cur != null and cur != root:
		if cur is Node3D and not cur.visible:
			return false
		cur = cur.get_parent()
	return true


## Puts every rigid body of a portal_home instance in its rest pose, asleep.
static func settle(ph: Node) -> void:
	for path in POSES:
		var body = ph.get_node_or_null(path)
		if body == null:
			continue
		var parent_xf = rel_xform(ph, body.get_parent())
		body.transform = parent_xf.affine_inverse() * POSES[path]
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = true


static func _log_mesh_info(ph: Node) -> Dictionary:
	# The Log_1 mesh inside the door segment, relative to its rigid body.
	var body = ph.get_node(DOOR_SEGMENT + "/RigidBody3D")
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		if _visible_chain(body, mi) and mi.mesh and mi.mesh.get_surface_count() > 0 and mi.mesh is ArrayMesh:
			return {"mesh": mi.mesh, "xf": rel_xform(body, mi)}
	return {}


## Transforms (cabin frame) of the two short door logs.
static func door_log_xforms(log_info: Dictionary) -> Array:
	var out = []
	var ab: AABB = log_info.xf * log_info.mesh.get_aabb()
	var x_end = ab.end.x
	var length = x_end - DOOR_HALF
	var k = length / ab.size.x
	var pose = Transform3D(Basis(), PH_OFFSET) * POSES[DOOR_SEGMENT + "/RigidBody3D"]
	for s in [-1.0, 1.0]:
		var centre = s * (DOOR_HALF + length * 0.5)
		var scale_xf = Transform3D(Basis.from_scale(Vector3(k, 1, 1)), Vector3(centre - k * ab.get_center().x, 0, 0))
		out.append(pose * scale_xf * log_info.xf)
	return out


static func _add_plinth(acc: Acc) -> void:
	var d = PLINTH_DEPTH
	var hx = PLINTH_HALF.x
	var hz = PLINTH_HALF.y
	# Main block, with a darker cap course on top.
	acc.add_box(Vector3(0, -CAP_HEIGHT - (d - CAP_HEIGHT) * 0.5, 0), Vector3(hx * 2, d - CAP_HEIGHT, hz * 2), C_STONE)
	acc.add_box(Vector3(0, -CAP_HEIGHT * 0.5, 0), Vector3(hx * 2 + 0.24, CAP_HEIGHT, hz * 2 + 0.24), C_CAP)
	# Porch in front of the door.
	var pz0 = -hz
	var pz1 = PORCH_FRONT
	var pc = (pz0 + pz1) * 0.5
	var pl = absf(pz0 - pz1)
	acc.add_box(Vector3(0, -CAP_HEIGHT - (d - CAP_HEIGHT) * 0.5, pc), Vector3(PORCH_HALF_X * 2, d - CAP_HEIGHT, pl), C_STONE)
	acc.add_box(Vector3(0, -CAP_HEIGHT * 0.5, pc - 0.12), Vector3(PORCH_HALF_X * 2 + 0.24, CAP_HEIGHT, pl + 0.24), C_CAP)


static func plinth_shapes() -> Array:
	# [shape, transform] pairs in the cabin frame.
	var out = []
	var d = PLINTH_DEPTH
	var b = BoxShape3D.new()
	b.size = Vector3(PLINTH_HALF.x * 2 + 0.24, d, PLINTH_HALF.y * 2 + 0.24)
	out.append([b, Transform3D(Basis(), Vector3(0, -d * 0.5, 0))])
	var pl = absf(-PLINTH_HALF.y - PORCH_FRONT) + 0.24
	var p = BoxShape3D.new()
	p.size = Vector3(PORCH_HALF_X * 2 + 0.24, d, pl)
	out.append([p, Transform3D(Basis(), Vector3(0, -d * 0.5, -PLINTH_HALF.y - pl * 0.5 + 0.12))])
	# Door logs: same layout as segment.tscn's boxes, cut at the doorway.
	var z = PH_OFFSET.z
	var y = POSES[DOOR_SEGMENT + "/RigidBody3D"].origin.y
	for s in [-1.0, 1.0]:
		var lo = BoxShape3D.new()
		lo.size = Vector3(5.0 - DOOR_HALF, 0.5, 0.5)
		out.append([lo, Transform3D(Basis(), Vector3(s * (DOOR_HALF + (5.0 - DOOR_HALF) * 0.5), y, z))])
		var hi = BoxShape3D.new()
		hi.size = Vector3(4.0 - DOOR_HALF, 0.5, 0.5)
		out.append([hi, Transform3D(Basis(), Vector3(s * (DOOR_HALF + (4.0 - DOOR_HALF) * 0.5), y + 0.46, z))])
	return out


static func set_near_fade(n: Node) -> void:
	if n is GeometryInstance3D:
		n.visibility_range_end = NEAR_VIS_END
		n.visibility_range_end_margin = NEAR_VIS_MARGIN
		n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for c in n.get_children():
		set_near_fade(c)


# --- Builders ------------------------------------------------------------------

static var _plinth_mesh: ArrayMesh
static var _door_mesh: ArrayMesh


static func release_shared() -> void:
	_plinth_mesh = null
	_door_mesh = null


## A complete near cabin, not yet in the tree. Returns {root, ph, tp3, tp4}.
static func build_near() -> Dictionary:
	var root = Node3D.new()
	root.name = "cabin"
	var ph = PortalHome.instantiate()
	ph.position = PH_OFFSET
	var log_info = _log_mesh_info(ph)
	settle(ph)
	var door_seg = ph.get_node(DOOR_SEGMENT)
	ph.remove_child(door_seg)
	door_seg.free()

	if _plinth_mesh == null:
		var acc = Acc.new()
		_add_plinth(acc)
		var m = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.roughness = 0.95
		_plinth_mesh = acc.commit(m)
		var dacc = Acc.new()
		for xf in door_log_xforms(log_info):
			dacc.add_mesh(log_info.mesh, xf, Color.WHITE)
		_door_mesh = dacc.commit(log_info.mesh.surface_get_material(0))

	var plinth = MeshInstance3D.new()
	plinth.name = "plinth"
	plinth.mesh = _plinth_mesh
	root.add_child(plinth)
	var door = MeshInstance3D.new()
	door.name = "door_logs"
	door.mesh = _door_mesh
	root.add_child(door)
	var body = StaticBody3D.new()
	body.name = "foundation"
	for pair in plinth_shapes():
		var cs = CollisionShape3D.new()
		cs.shape = pair[0]
		cs.transform = pair[1]
		body.add_child(cs)
	root.add_child(body)
	root.add_child(ph)
	set_near_fade(root)
	# TP_cube.gd scrolls a NoiseTexture2D every frame (regenerating the whole
	# texture each time); cabins.gd only lets it run when the drone is close.
	var cube = ph.get_node_or_null("Node3D/TP3/FogVolume")
	if cube:
		cube.process_mode = Node.PROCESS_MODE_DISABLED
	return {"root": root, "ph": ph, "cube": cube,
		"tp3": ph.get_node_or_null("Node3D/TP3"), "tp4": ph.get_node_or_null("Node3D/TP4")}


## Resets a pooled near cabin (logs may have been knocked about).
static func reset_near(entry: Dictionary) -> void:
	settle(entry.ph)


## Single-surface impostor of the near cabin (vertex colours), shrunk by 1 %
## towards the floor centre so that during the cross-fade the near cabin
## always wins the depth test instead of z-fighting.
static func build_impostor(material: Material) -> ArrayMesh:
	var ph = PortalHome.instantiate()
	var log_info = _log_mesh_info(ph)
	settle(ph)
	var acc = Acc.new()
	var to_cabin = Transform3D(Basis(), PH_OFFSET)
	for mi in ph.find_children("*", "MeshInstance3D", true, false):
		if not _visible_chain(ph, mi) or mi.mesh == null:
			continue
		if ph.get_path_to(mi).get_name(0) == DOOR_SEGMENT:
			continue
		var color = C_LOG
		if mi.mesh is PrismMesh:
			color = C_ROOF
		elif mi.mesh is BoxMesh:
			color = C_PORTAL
		acc.add_mesh(mi.mesh, to_cabin * rel_xform(ph, mi), color)
	for xf in door_log_xforms(log_info):
		acc.add_mesh(log_info.mesh, xf, C_LOG)
	_add_plinth(acc)
	ph.free()
	var shrink = Transform3D(Basis.from_scale(Vector3.ONE * 0.99), Vector3.ZERO)
	for k in acc.v.size():
		acc.v[k] = shrink * acc.v[k]
	return acc.commit(material)
