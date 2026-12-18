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
// Broken furniture (a floor lamp's shade): see indoor_surface.gdshader.
uniform bool furn_on = false;
uniform float furn_state[256];
// (No blending: curtains are cut out with discard, so the material stays opaque.)

varying vec3 v_world;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	if (furn_on && UV2.y > 1.5) {
		int pc = clamp(int(floor((UV2.y - 1.0) * 0.5) + 0.5), 0, 255);
		if (furn_state[pc] > 0.75) {
			VERTEX = vec3(0.0);
		}
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (is_lamp) {
		ALBEDO = COLOR.rgb * 0.75;
		ROUGHNESS = 0.4;
		EMISSION = COLOR.rgb * night * energy;
	} else {
		float on = step(hash12(floor(v_world.xz / 1.7) + floor(v_world.y / 2.6) * 7.0), lit_fraction);
		// A curtain (vertex alpha 0: house_kit _open_walls) stands behind an
		// open-able window: it only exists as the glow of a lit room seen
		// from the street at night. By day, when dark, and from close by
		// (where the house's real interior is streamed in) it is not there.
		if (COLOR.a < 0.5 && (night * on < 0.3 || distance(CAMERA_POSITION_WORLD, v_world) < 22.0)) {
			discard;
		}
		ALBEDO = vec3(0.09, 0.11, 0.13) + COLOR.rgb * 0.03;
		ROUGHNESS = 0.12;
		METALLIC = 0.25;
		EMISSION = COLOR.rgb * night * on * energy * 0.32;
	}
}
