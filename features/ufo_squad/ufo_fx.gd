extends RefCounted
## What a UFO has where a whoop has props: four green rings of light under
## the hull, one per "motor", that brighten, widen and spin with the throttle.
## Used by the mini UFOs (mini_ufo.gd) and by the player's drone when the UFO
## Drive is fitted (features/ufo_squad/ufo_drive.gd).

static var _mat: StandardMaterial3D = null


## Four rings in the motor positions: `spread` metres out from the centre,
## each of radius `r`. Returns the node that holds them.
static func thrust_rings(spread: float, r: float, at: Array = []) -> Node3D:
	var root = Node3D.new()
	root.name = "thrust_rings"
	var torus = TorusMesh.new()
	torus.inner_radius = r * 0.78
	torus.outer_radius = r
	torus.rings = 20
	torus.ring_segments = 5
	var disc = CylinderMesh.new()
	disc.top_radius = r * 0.55
	disc.bottom_radius = r * 0.2
	disc.height = r * 0.7
	disc.radial_segments = 14
	disc.rings = 1
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.3, 1.0, 0.45, 0.6)
	root.set_meta("mat", mat)
	# (`at`: the exact motor positions, where they are not a square.)
	var spots: Array = at
	if spots.is_empty():
		spots = [Vector3(-spread, 0, -spread), Vector3(-spread, 0, spread), Vector3(spread, 0, -spread), Vector3(spread, 0, spread)]
	for p in spots:
		var pod = Node3D.new()
		pod.position = Vector3(p.x, 0, p.z)
		root.add_child(pod)
		for m in [torus, disc]:
			var mi = MeshInstance3D.new()
			mi.mesh = m
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if m == disc:
				mi.position.y = -r * 0.4
			pod.add_child(mi)
	return root


## Each frame: `thrust` 0..1.
static func drive(root: Node3D, thrust: float, delta: float) -> void:
	if root == null or not is_instance_valid(root):
		return
	var mat: StandardMaterial3D = root.get_meta("mat")
	var k = float(root.get_meta("k", 0.0))
	k = lerpf(k, thrust, 1.0 - exp(-delta * 12.0))
	root.set_meta("k", k)
	var t = Time.get_ticks_msec() * 0.001
	mat.albedo_color = Color(0.25, 1.0, 0.4, 0.1 + 0.38 * k + 0.04 * sin(t * 31.0))
	var i = 0
	for pod in root.get_children():
		var s = 0.8 + 0.3 * k + 0.04 * sin(t * 23.0 + i * 1.7)
		(pod as Node3D).scale = Vector3(s, 0.6 + 1.2 * k, s)
		(pod as Node3D).rotation.y += delta * (4.0 + 22.0 * k) * (1.0 if i % 2 == 0 else -1.0)
		i += 1
