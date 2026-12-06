shader_type spatial;
// White water on a rapid (features/regions): a flat patch just above the
// river plane, foam streaks flowing along UV.y, soft round edges.
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, unshaded;

uniform sampler2D noise_a : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_b : repeat_enable, filter_linear_mipmap;
uniform float flow = 0.35;

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float edge = 1.0 - smoothstep(0.55, 1.0, length(c * vec2(1.0, 0.9)));
	float a = texture(noise_a, UV * vec2(2.0, 4.0) + vec2(0.0, -TIME * flow)).r;
	float b = texture(noise_b, UV * vec2(4.0, 8.0) + vec2(0.3, -TIME * flow * 1.7)).r;
	float foam = smoothstep(0.42, 0.7, a * 0.65 + b * 0.55);
	ALBEDO = vec3(0.93, 0.96, 0.97);
	ALPHA = foam * edge * 0.85;
}
