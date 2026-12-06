extends RefCounted
## Builds cheap low-poly animal meshes out of primitives, merged into one
## ArrayMesh per part (one draw call) with per-part vertex colours.
## Meshes are cached per name so every rabbit shares the same mesh.

static var _cache := {}
static var _material: StandardMaterial3D = null
static var _sounds := {}


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.9
	return _material


static func sphere(r: float, h: float = -1.0) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0 if h < 0.0 else h
	m.radial_segments = 8
	m.rings = 4
	return m


static func box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


static func cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 6
	m.rings = 1
	return m


static func xf(pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(rot_deg * (PI / 180.0)).scaled(scl)
	return Transform3D(b, pos)


## parts: Array of [PrimitiveMesh, Transform3D, Color]
static func merge(parts: Array) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for part in parts:
		var arr: Array = (part[0] as PrimitiveMesh).get_mesh_arrays()
		var t: Transform3D = part[1]
		var c: Color = part[2]
		var nb: Basis = t.basis.inverse().transposed()
		var base := verts.size()
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in pv.size():
			verts.append(t * pv[i])
			normals.append((nb * pn[i]).normalized())
			colors.append(c)
		var pi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in pi:
			indices.append(base + i)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material())
	return mesh


static func instance(mesh_name: String, parts_fn: Callable) -> MeshInstance3D:
	if not _cache.has(mesh_name):
		_cache[mesh_name] = merge(parts_fn.call())
	var mi := MeshInstance3D.new()
	mi.mesh = _cache[mesh_name]
	# Small parts (rabbits, ducklings, a cat's head) skip the shadow passes:
	# their shadows are a few pixels and cost a draw per cascade.
	var big: bool = (_cache[mesh_name] as ArrayMesh).get_aabb().size.length() > 0.6
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if big else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A floating, always-readable marker ("!" over a cat, "?" over a duckling).
static func marker(text: String, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0)
	# Matches the unified HUD (features/ui): smaller, so a field of ducklings
	# doesn't turn into a wall of "?" over the FPV view.
	l.outline_size = 10
	l.font_size = 48
	l.pixel_size = 0.0009
	l.fixed_size = true
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.visible = false
	return l


## Tiny synthesized sounds so we don't depend on new audio assets.
## f0 -> f1 Hz sweep, with optional noise mix (0..1) and tremolo (Hz).
static func chirp(key: String, f0: float, f1: float, dur: float, noise := 0.0, trem := 0.0) -> AudioStreamWAV:
	if _sounds.has(key):
		return _sounds[key]
	var rate := 22050
	var n := int(dur * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	var sum := 0.0
	for i in n:
		var t := float(i) / n
		var f: float = lerp(f0, f1, t)
		phase += TAU * f / rate
		var env := minf(t * 12.0, 1.0) * pow(1.0 - t, 1.5)
		var s := sin(phase) * (1.0 - noise) + randf_range(-1.0, 1.0) * noise
		if trem > 0.0:
			s *= 0.6 + 0.4 * sin(TAU * trem * t * dur)
		var v := int(clampf(s * env * 0.6, -1.0, 1.0) * 32767.0)
		sum += (v / 32767.0) * (v / 32767.0)
		data.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	# Loudness normalisation: these chirps measure -14.5 (peep) to -21.9
	# (quack) dBFS RMS. player() adds this so every chirp starts from -20 dBFS
	# and the caller's db is a relative level.
	w.set_meta("norm_db", -20.0 - linear_to_db(sqrt(sum / maxf(n, 1))))
	_sounds[key] = w
	return w


static func player(stream: AudioStream, db := -6.0, max_dist := 40.0) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.volume_db = db + float(stream.get_meta("norm_db", 0.0))
	p.max_distance = max_dist
	p.unit_size = 4.0
	p.bus = &"Ambience"
	return p


# --- Animated creatures (shared shader) ---------------------------------------
# Big Umpqua wildlife (elk, turkeys, raptors, salmon, bear) is drawn with
# MultiMeshes and animated entirely in this vertex shader. The part a vertex
# belongs to is stored in the vertex colour's alpha (merge() keeps it), the
# per-animal pose in MultiMesh custom data (colours are sRGB here, unlike
# the plain material() above which reads them as linear):
#   INSTANCE_CUSTOM.r  gait phase 0..1 (CPU advances it with speed)
#   INSTANCE_CUSTOM.g  stride amount 0..1 (legs) / wiggle amount (fish)
#   INSTANCE_CUSTOM.b  head pitch -1..1 (+ = down to graze) / wing tuck (birds)
#   INSTANCE_CUSTOM.a  > 0: wing flap (or spread for folded wings)
#                      < 0: tail fan raised (turkey tom strutting)

const P_BODY := 1.0
const P_LEG_FL := 0.1
const P_LEG_FR := 0.2
const P_LEG_RL := 0.3
const P_LEG_RR := 0.4
const P_HEAD := 0.6
const P_WING := 0.7
const P_TAIL := 0.8
const P_FLEX := 0.9

const CREATURE_SHADER := """
shader_type spatial;
uniform float leg_top = 0.8;
uniform float hip_front_z = -0.5;
uniform float hip_back_z = 0.5;
uniform float stride_angle = 0.45;
uniform vec2 neck_pivot = vec2(1.2, -0.6);
uniform float head_angle = 1.0;
uniform float wing_root = 0.1;
uniform float wing_y = 0.0;
uniform float wing_fold = 0.0;
uniform float wing_dihedral = 0.06;
uniform float flap_rate = 12.0;
uniform float spread_mode = 0.0;
uniform vec2 tail_pivot = vec2(0.5, 0.3);
uniform float fish_len = 0.8;
uniform float rough = 0.85;

vec2 rot(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(p.x * c - p.y * s, p.x * s + p.y * c);
}

void vertex() {
	float part = COLOR.a;
	vec4 cd = INSTANCE_CUSTOM;
	float phase = cd.r * 6.2831853;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (part < 0.45) {
		float leg = floor(part * 10.0 + 0.5);
		float pz = leg < 2.5 ? hip_front_z : hip_back_z;
		float off = (leg == 1.0 || leg == 4.0) ? 0.0 : 3.14159265;
		float a = sin(phase + off) * cd.g * stride_angle;
		vec2 p = rot(vec2(v.z - pz, v.y - leg_top), a);
		v.z = p.x + pz;
		v.y = p.y + leg_top;
		vec2 nn = rot(vec2(n.z, n.y), a);
		n.z = nn.x;
		n.y = nn.y;
	} else if (part < 0.65) {
		float a = cd.b * head_angle;
		vec2 p = rot(vec2(v.z - neck_pivot.y, v.y - neck_pivot.x), a);
		v.z = p.x + neck_pivot.y;
		v.y = p.y + neck_pivot.x;
		vec2 nn = rot(vec2(n.z, n.y), a);
		n.z = nn.x;
		n.y = nn.y;
	} else if (part < 0.75) {
		float sgn = v.x < 0.0 ? -1.0 : 1.0;
		float w = abs(v.x) - wing_root;
		if (w > 0.0) {
			float beat = sin(TIME * flap_rate + phase);
			float ang;
			if (spread_mode > 0.5) {
				float s = clamp(cd.a, 0.0, 1.0);
				ang = mix(wing_fold, wing_dihedral + beat * 0.85, s);
			} else {
				float tuck = clamp(cd.b, 0.0, 1.0);
				ang = wing_dihedral + beat * max(cd.a, 0.0) - tuck * 0.35;
				v.z += w * tuck * 0.9;
				w *= 1.0 - 0.6 * tuck;
			}
			float dy = v.y - wing_y;
			vec2 p = rot(vec2(w, dy), ang);
			v.x = sgn * (wing_root + p.x);
			v.y = wing_y + p.y;
			vec2 nn = rot(vec2(n.x * sgn, n.y), ang);
			n.x = nn.x * sgn;
			n.y = nn.y;
		}
	} else if (part < 0.85) {
		float fan = max(-cd.a, 0.0);
		vec2 p = rot(vec2(v.z - tail_pivot.y, v.y - tail_pivot.x), fan * 1.35);
		v.z = p.x + tail_pivot.y;
		v.y = p.y + tail_pivot.x;
		v.x *= 1.0 + fan * 0.8;
	} else if (part < 0.95) {
		float u = (v.z / fish_len) + 0.5;
		v.x += sin(u * 5.0 - TIME * 16.0 + phase) * cd.g * 0.09 * fish_len * u;
	}
	VERTEX = v;
	NORMAL = normalize(n);
}

void fragment() {
	// Vertex colours are authored as sRGB (what you'd pick in a colour picker).
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = rough;
}
"""

static var _creature_shader: Shader = null


## One ShaderMaterial per species; params override the shader's uniforms
## (leg_top, hip_front_z, hip_back_z, neck_pivot, wing_root, ...).
static func creature_material(params: Dictionary) -> ShaderMaterial:
	if _creature_shader == null:
		_creature_shader = Shader.new()
		_creature_shader.code = CREATURE_SHADER
	var m := ShaderMaterial.new()
	m.shader = _creature_shader
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


## Cached merged mesh without the default material (the MultiMesh instance
## gets a creature_material() override instead).
static func creature_mesh(mesh_name: String, parts_fn: Callable) -> ArrayMesh:
	if not _cache.has(mesh_name):
		var m := merge(parts_fn.call())
		m.surface_set_material(0, null)
		_cache[mesh_name] = m
	return _cache[mesh_name]


## Vertex colour with the part code in alpha.
static func pc(c: Color, part: float) -> Color:
	return Color(c.r, c.g, c.b, part)


## A MultiMeshInstance3D for `count` animals of one mesh (one draw call).
static func herd(mesh: Mesh, mat: Material, count: int, shadows := true) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


static var _splash_mesh: SphereMesh = null


## One-shot water splash (call restart() at the spot). CPU particles: a
## couple of dozen droplets, no textures, shared mesh and material.
static func splash(amount := 22, speed := 3.2) -> CPUParticles3D:
	if _splash_mesh == null:
		_splash_mesh = SphereMesh.new()
		_splash_mesh.radius = 0.035
		_splash_mesh.height = 0.07
		_splash_mesh.radial_segments = 4
		_splash_mesh.rings = 2
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.8, 0.86, 0.9)
		m.roughness = 0.15
		m.emission_enabled = true
		m.emission = Color(0.25, 0.28, 0.3)
		_splash_mesh.material = m
	var p := CPUParticles3D.new()
	p.mesh = _splash_mesh
	p.amount = amount
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.95
	p.lifetime = 0.9
	p.direction = Vector3.UP
	p.spread = 38.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.8, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.15
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0.2))
	p.scale_amount_curve = curve
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.local_coords = false
	return p
