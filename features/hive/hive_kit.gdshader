shader_type spatial;
// The hive city's one material: vertex colour is the albedo, vertex ALPHA is
// how much the part glows (0 = chitin, 1 = full neon). Everything built with
// hive_kit.gd shares it, so a whole district is a couple of draw calls.
uniform float glow_energy = 2.6;
uniform float pulse = 0.35;
varying float v_phase;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_phase = w.x * 0.21 + w.z * 0.17 + w.y * 0.05;
}

void fragment() {
	float g = COLOR.a;
	ALBEDO = COLOR.rgb * (1.0 - 0.6 * g);
	float beat = 1.0 + pulse * sin(TIME * 1.7 + v_phase) * g;
	EMISSION = COLOR.rgb * g * glow_energy * beat;
	ROUGHNESS = mix(0.45, 0.25, g);
	METALLIC = 0.15;
	SPECULAR = 0.6;
}
