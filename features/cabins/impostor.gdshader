shader_type spatial;
// Far cabins: one MultiMesh, one surface, vertex colours. Each instance fades
// by its own distance (a MultiMeshInstance3D's visibility range would apply
// to the whole MultiMesh at once). INSTANCE_CUSTOM.xyz = the cabin's world
// position. The fade is a screen-space dither, so the impostor stays in the
// opaque pipeline (depth prepass, no sorting).
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Fades in (coming from near) between these; the near cabin fades out over
// [145, 185] with Godot's visibility-range fade, see cabin_kit.gd.
uniform float near_fade_begin = 135.0;
uniform float near_fade_end = 165.0;
// Fades out towards the terrain's view distance (512 m).
uniform float far_fade_begin = 470.0;
uniform float far_fade_end = 510.0;

varying float v_fade;

void vertex() {
	vec3 origin = INSTANCE_CUSTOM.xyz;
	float d = distance(origin, CAMERA_POSITION_WORLD);
	float fin = clamp((d - near_fade_begin) / (near_fade_end - near_fade_begin), 0.0, 1.0);
	float fout = 1.0 - clamp((d - far_fade_begin) / (far_fade_end - far_fade_begin), 0.0, 1.0);
	v_fade = fin * fout;
	if (v_fade <= 0.0) {
		// Fully faded: collapse the instance so it costs no fragments.
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (v_fade < 0.999) {
		float n = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (n >= v_fade) {
			discard;
		}
	}
	vec3 c = COLOR.rgb;
	ALBEDO = mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045)));
	ROUGHNESS = 0.92;
	SPECULAR = 0.4;
}
