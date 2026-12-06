// Night lights for features/town: house windows ("night" surface) and lamp
// fixtures ("lamp" surface). By day a window is dark glass and a lamp a pale
// fixture; after dusk (town.gd sets `night` from world.daylight) they glow.
// Not every window is lit: a hash of the window's position decides, so the
// town looks lived in rather than floodlit. No light sources, no shadows.
shader_type spatial;

uniform float night = 0.0;
uniform bool is_lamp = false;
uniform float lit_fraction = 0.6;
uniform float energy = 2.2;

varying vec3 v_world;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (is_lamp) {
		ALBEDO = COLOR.rgb * 0.75;
		ROUGHNESS = 0.4;
		EMISSION = COLOR.rgb * night * energy;
	} else {
		float on = step(hash12(floor(v_world.xz / 1.7) + floor(v_world.y / 2.6) * 7.0), lit_fraction);
		ALBEDO = vec3(0.09, 0.11, 0.13) + COLOR.rgb * 0.03;
		ROUGHNESS = 0.12;
		METALLIC = 0.25;
		EMISSION = COLOR.rgb * night * on * energy * 0.32;
	}
}
