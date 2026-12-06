extends Node3D
## One spawned hoop trail: the hoop meshes, the idle beacon (glowing first
## hoop + light pillar + label), the next-hoop highlighting during a run,
## the analytic crossing test and the raycast clearance check.
##
## Built a step at a time by hoops.gd (build_step() adds one hoop), so
## spawning never hitches. All trails share the same few materials and one
## TorusMesh per hoop size.

const R = preload("res://features/hoops/hoop_rules.gd")
const HoopShader = preload("res://features/hoops/hoop.gdshader")
const PillarShader = preload("res://features/hoops/pillar.gdshader")

const HOOP_VIS_RANGE := 320.0
const PILLAR_HEIGHT := 70.0
const PILLAR_VIS_RANGE := 520.0
const LABEL_RANGE := 45.0

# Shared between every trail (built on first use).
static var _mats := {}
static var _tori := {}
static var _pillar_mesh: Mesh = null

var data := {}           # from trail_gen.generate()
var id := ""
var d := 0.0
var radius := 2.0
var centers := []        # Vector3
var normals := []        # Vector3
var meshes := []         # MeshInstance3D
var built := 0           # hoops built so far
var pillar: MeshInstance3D
var label: Label3D
var verified := []       # bool per hoop: raycast-checked against real collision
var cleared := []        # per hoop: 0 / 1 / 2 tree clear-outs done (hoops.gd)
var lifted := 0.0        # total metres hoops were raised by the raycast check

func setup(trail_data: Dictionary):
	data = trail_data
	id = data.id
	d = data.d
	radius = data.radius
	name = "trail_" + id
	centers = data.points.duplicate()
	compute_normals()
	for i in centers.size():
		verified.append(false)
		cleared.append(0)

func is_built() -> bool:
	return built >= centers.size() and label != null

static func mat(kind: String) -> ShaderMaterial:
	if _mats.is_empty():
		_mats["start"] = _make_mat(Color(0.25, 1.0, 0.55), 1.0, 2.6, 0.35)
		_mats["idle"] = _make_mat(Color(0.75, 0.9, 1.0), 0.32, 0.6, 0.0)
		_mats["next"] = _make_mat(Color(1.0, 0.85, 0.1), 1.0, 3.0, 0.25)
		_mats["after"] = _make_mat(Color(1.0, 0.45, 0.1), 0.6, 1.1, 0.0)
		var p = ShaderMaterial.new()
		p.shader = PillarShader
		_mats["pillar"] = p
	return _mats[kind]

static func _make_mat(color: Color, alpha: float, energy: float, pulse: float) -> ShaderMaterial:
	var m = ShaderMaterial.new()
	m.shader = HoopShader
	m.set_shader_parameter("color", Color(color.r, color.g, color.b, alpha))
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("pulse", pulse)
	return m

static func torus(r: float) -> TorusMesh:
	var key = snappedf(r, 0.05)
	if not _tori.has(key):
		var t = TorusMesh.new()
		t.inner_radius = key
		t.outer_radius = key + 0.09 + 0.05 * key
		t.rings = 40
		t.ring_segments = 8
		_tori[key] = t
	return _tori[key]

static func pillar_mesh() -> Mesh:
	if _pillar_mesh == null:
		var c = CylinderMesh.new()
		c.top_radius = 0.35
		c.bottom_radius = 0.9
		c.height = PILLAR_HEIGHT
		c.radial_segments = 10
		c.rings = 1
		c.cap_top = false
		c.cap_bottom = false
		_pillar_mesh = c
	return _pillar_mesh

func compute_normals():
	normals.clear()
	var n = centers.size()
	for i in n:
		var out_dir = (centers[i + 1] - centers[i]).normalized() if i + 1 < n else Vector3.ZERO
		var in_dir = (centers[i] - centers[i - 1]).normalized() if i > 0 else Vector3.ZERO
		var dir = out_dir + in_dir
		dir.y *= 0.5
		if dir.length() < 0.01:
			dir = in_dir if in_dir != Vector3.ZERO else Vector3.FORWARD
		normals.append(dir.normalized())

## One build step: a hoop, then the beacon. Returns true when done.
func build_step() -> bool:
	if built < centers.size():
		var m = MeshInstance3D.new()
		m.name = "hoop_%d" % built
		m.mesh = torus(radius)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		m.visibility_range_end = HOOP_VIS_RANGE if built > 0 else PILLAR_VIS_RANGE
		add_child(m)
		meshes.append(m)
		place_hoop(built)
		built += 1
		return false
	if label == null:
		pillar = MeshInstance3D.new()
		pillar.name = "pillar"
		pillar.mesh = pillar_mesh()
		pillar.material_override = mat("pillar")
		pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pillar.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		pillar.visibility_range_end = PILLAR_VIS_RANGE
		add_child(pillar)
		label = Label3D.new()
		label.name = "label"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.006
		label.font_size = 56
		label.outline_size = 12
		label.outline_modulate = Color(0, 0, 0)
		label.visibility_range_end = LABEL_RANGE
		add_child(label)
		place_beacon()
		set_idle_look()
	return true

func place_hoop(i: int):
	if i >= meshes.size():
		return
	var up = Vector3.UP
	if abs(normals[i].y) > 0.95:
		up = Vector3.FORWARD
	var b = Basis.looking_at(normals[i], up) * Basis(Vector3.RIGHT, PI / 2.0)  # torus axis Y -> travel
	meshes[i].global_transform = Transform3D(b, centers[i])

func place_beacon():
	if pillar:
		pillar.global_position = centers[0] + Vector3(0, radius + 0.4 + PILLAR_HEIGHT * 0.5, 0)
	if label:
		label.global_position = centers[0] + Vector3(0, radius + 1.2, 0)

func set_label_text(text: String):
	if label and label.text != text:
		label.text = text

# --- Looks ---------------------------------------------------------------------

func set_idle_look():
	for i in meshes.size():
		meshes[i].visible = true
		meshes[i].material_override = mat("start") if i == 0 else mat("idle")
	if pillar:
		pillar.visible = true
	if label:
		label.visible = true

func set_suppressed_look():
	# A missions race is on: just the dim hoops, no beacon.
	for i in meshes.size():
		meshes[i].material_override = mat("idle")
	if pillar:
		pillar.visible = false
	if label:
		label.visible = false

## next: index of the hoop to fly through now.
func set_run_look(next: int):
	if pillar:
		pillar.visible = false
	if label:
		label.visible = false
	for i in meshes.size():
		if i < next:
			meshes[i].visible = false
		else:
			meshes[i].visible = true
			if i == next:
				meshes[i].material_override = mat("next")
			elif i == next + 1:
				meshes[i].material_override = mat("after")
			else:
				meshes[i].material_override = mat("idle")

# --- Logic ---------------------------------------------------------------------

## True if the segment p0 -> p1 goes through hoop i (either way).
func crossed(i: int, p0: Vector3, p1: Vector3) -> bool:
	var c = centers[i]
	var n = normals[i]
	var d0 = (p0 - c).dot(n)
	var d1 = (p1 - c).dot(n)
	if (d0 < 0.0) == (d1 < 0.0):
		return false
	var t = d0 / (d0 - d1)
	var x = p0.lerp(p1, t)
	return x.distance_to(c) <= radius + 0.08

## Check hoop i against real collision (terrain + static props, layer 1):
## lift it out of the ground and make sure the line from the previous hoop
## isn't blocked by terrain. Returns true when checked (false = no collision
## there yet, try again later).
func verify_hoop(i: int, space: PhysicsDirectSpaceState3D, exclude: Array) -> bool:
	var c = centers[i]
	var lowest_ok = -INF
	var any_hit = false
	for off in [Vector3.ZERO, Vector3(radius + 0.4, 0, 0), Vector3(-radius - 0.4, 0, 0), Vector3(0, 0, radius + 0.4), Vector3(0, 0, -radius - 0.4)]:
		var q = PhysicsRayQueryParameters3D.create(c + off + Vector3(0, 30, 0), c + off - Vector3(0, 40, 0), 1)
		q.exclude = exclude
		var r = space.intersect_ray(q)
		if not r.is_empty():
			any_hit = true
			if blocks(r.collider):
				lowest_ok = maxf(lowest_ok, r.position.y + radius + 0.7)
	if not any_hit:
		return false
	var lift = maxf(lowest_ok - c.y, 0.0)
	# Terrain between the previous hoop and this one: raise until clear (max 6 m).
	if i > 0:
		for k in 7:
			var a = centers[i - 1]
			var b = c + Vector3(0, lift, 0)
			var q2 = PhysicsRayQueryParameters3D.create(a, b, 1)
			q2.exclude = exclude
			var r2 = space.intersect_ray(q2)
			if r2.is_empty() or not blocks(r2.collider):
				break
			lift += 1.0
	if lift > 0.05:
		centers[i].y += lift
		lifted += lift
		compute_normals()
		for j in range(maxi(i - 1, 0), mini(i + 2, meshes.size())):
			place_hoop(j)
		if i == 0:
			place_beacon()
	verified[i] = true
	return true

## Terrain and buildings block a hoop; trees don't (hoops.gd clears the
## vegetation around each hoop, and a tree beside the line is part of the fun).
static func blocks(collider) -> bool:
	if collider == null or not (collider is Node):
		return collider != null
	var n: Node = collider
	for k in 3:
		if n == null:
			break
		if "tree" in String(n.name).to_lower():
			return false
		n = n.get_parent()
	return true
