shader_type spatial;
// One layer of a rolling fog bank (features/regions/coast.gd stacks several).
// Drifting noise, soft edges, softened where it meets the ground, and faded
// out right around the camera so flying through never shows a hard sheet.
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, unshaded;

uniform sampler2D noise_a : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_b : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec2 drift = vec2(0.012, 0.004);
uniform float density = 0.55;
uniform float layer = 0.5;          // 0 bottom .. 1 top of the bank
uniform vec4 tint : source_color = vec4(0.86, 0.89, 0.92, 1.0);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float edge = 1.0 - smoothstep(0.35, 1.0, length(c));
	vec2 p = wpos.xz * 0.004;
	float a = texture(noise_a, p + TIME * drift + vec2(layer * 0.37)).r;
	float b = texture(noise_b, p * 2.7 - TIME * drift * 1.6).r;
	float n = smoothstep(0.3, 0.75, a * 0.75 + b * 0.4 - layer * 0.18);
	// soft where it meets terrain
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec4 world = INV_PROJECTION_MATRIX * ndc;
	float scene_z = -world.z / world.w;
	float soft = clamp((scene_z - (-VERTEX.z)) / 6.0, 0.0, 1.0);
	// fade near the camera
	float cam = smoothstep(3.0, 18.0, -VERTEX.z);
	ALBEDO = tint.rgb;
	ALPHA = clamp(n * edge * density * soft * cam, 0.0, 1.0);
}
