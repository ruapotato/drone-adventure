extends StaticBody3D
## A hitbox on the airsoft collision layer (LAYER below). The drone and every
## mask-1 ray ignore it; only gun rounds (bullet.gd: mask 1 | LAYER) hit it.
## bullet.gd treats any body with airsoft_hit() as a target and calls it.
##
##   var hb = AirsoftBody.make(owner_node, shape, xf, on_hit)
## on_hit: Callable(point: Vector3, from_pos: Vector3, shape_index: int)
## `owner_ref` is what the wanted system classifies the hit by (a Person, a
## traffic vehicle, a responder...); `kind` is a short tag for it.

const LAYER := 1 << 10        # collision layer 11: airsoft targets only

var owner_ref: Object = null
var kind := ""
var on_hit: Callable
## Paintball (features/combat/paintball.gd): Callable(point, normal, color,
## shape_index). Unset: the owner's own paint_hit(point, normal, color) if it
## has one, else a blob of paint stuck to the owner.
var on_paint: Callable

static var _blob_mesh: SphereMesh
static var _blob_mats := {}


static func make(owner_node: Node3D, shape: Shape3D, xf: Transform3D, hit: Callable, tag := "") -> StaticBody3D:
	var b = StaticBody3D.new()
	b.set_script(load("res://features/wanted/airsoft_body.gd"))
	b.name = "airsoft_hitbox"
	b.collision_layer = LAYER
	b.collision_mask = 0
	b.owner_ref = owner_node
	b.kind = tag
	b.on_hit = hit
	var cs = CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	b.add_child(cs)
	owner_node.add_child(b)
	return b


func airsoft_hit(point: Vector3, from_pos: Vector3, shape_index := 0) -> void:
	if on_hit.is_valid():
		on_hit.call(point, from_pos, shape_index)


## A paintball landed on this hitbox. Returns true (the splat is dealt with).
func paint_hit(point: Vector3, normal: Vector3, color: Color, shape_index := 0) -> bool:
	if on_paint.is_valid():
		on_paint.call(point, normal, color, shape_index)
	elif owner_ref != null and is_instance_valid(owner_ref) and owner_ref.has_method("paint_hit"):
		owner_ref.paint_hit(point, normal, color)
	elif owner_ref is Node3D and is_instance_valid(owner_ref):
		add_blob(owner_ref, point, color)
	else:
		add_blob(self, point, color)
	return true


## Sticks a small blob of paint to `parent` at a world point: it rides along
## with whatever was hit for as long as that stays loaded. At most `cap`
## blobs per parent (the oldest goes). Shared mesh, one material per colour.
static func add_blob(parent: Node3D, point: Vector3, color: Color, cap := 6, size := 0.3) -> void:
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	if _blob_mesh == null:
		_blob_mesh = SphereMesh.new()
		_blob_mesh.radius = 0.5
		_blob_mesh.height = 1.0
		_blob_mesh.radial_segments = 8
		_blob_mesh.rings = 4
	var key = color.to_html(false)
	if not _blob_mats.has(key):
		var m = StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.3
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 0.25
		_blob_mats[key] = m
	var have = []
	for c in parent.get_children():
		if c is MeshInstance3D and c.has_meta("paint_blob"):
			have.append(c)
	while have.size() >= cap:
		have.pop_front().queue_free()
	var mi = MeshInstance3D.new()
	mi.mesh = _blob_mesh
	mi.material_override = _blob_mats[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("paint_blob", true)
	parent.add_child(mi)
	var inv = parent.global_transform.affine_inverse()
	var sc = parent.global_transform.basis.get_scale()
	mi.position = inv * point
	mi.scale = Vector3(size / maxf(sc.x, 0.01), size * 0.6 / maxf(sc.y, 0.01), size / maxf(sc.z, 0.01)) * randf_range(0.8, 1.2)
