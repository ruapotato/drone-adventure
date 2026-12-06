// Painted ground for features/town (driveways, walks, infield dirt, lines,
// mulch): vertex colour with a little world-space variation. Like the road
// shader, each vertex is pulled toward the camera by a small fraction of its
// view distance (depth only), so the paint stays on top of the terrain where
// far terrain LODs bulge through it.
shader_type spatial;
render_mode skip_vertex_transform, cull_back;

uniform float depth_pull = 0.004;
uniform float min_pull = 0.02;
uniform float max_pull = 4.0;

varying vec3 v_world;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x),
			mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world = wp;
	vec3 vp = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	float d = length(vp);
	float pull = min(min(min_pull + d * depth_pull, max_pull), d * 0.5);
	vp -= vp / max(d, 1e-4) * pull;
	VERTEX = vp;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = v_world.xz;
	float n = vnoise(p * 7.0) * 0.6 + vnoise(p * 0.8) * 0.4;
	ALBEDO = COLOR.rgb * (0.86 + 0.26 * n);
	ROUGHNESS = 0.93;
	SPECULAR = 0.3;
}
