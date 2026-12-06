shader_type spatial;
// A falling sheet of water (features/regions/waterfall.gd): UV.y runs from the
// lip (0) to the foot (1). Streaks scroll down and speed up as the water
// falls; the edges fray and the sheet turns to white spray near the foot.
render_mode blend_mix, cull_disabled, depth_draw_never, shadows_disabled, specular_schlick_ggx;

uniform sampler2D streaks : repeat_enable, filter_linear_mipmap;
uniform sampler2D detail : repeat_enable, filter_linear_mipmap;
uniform vec4 deep : source_color = vec4(0.55, 0.68, 0.70, 1.0);
uniform vec4 white : source_color = vec4(0.95, 0.97, 1.0, 1.0);
uniform float speed = 0.55;
uniform float length_m = 40.0;

void fragment() {
	float y = UV.y;
	// water accelerates: distance fallen ~ t^2, so scroll by sqrt
	float v = sqrt(y) * length_m * 0.04;
	vec2 uv = vec2(UV.x * 1.4, v - TIME * speed);
	float s = texture(streaks, uv * vec2(1.0, 0.25)).r;
	float d = texture(detail, uv * vec2(2.0, 0.6) + vec2(0.0, -TIME * speed * 0.6)).r;
	float foam = smoothstep(0.35, 0.75, s * 0.7 + d * 0.5);
	float edge = smoothstep(0.0, 0.12 + 0.1 * d, UV.x) * smoothstep(1.0, 0.88 - 0.1 * d, UV.x);
	float lip = smoothstep(0.0, 0.03, y);
	float spray = smoothstep(0.75, 1.0, y);
	vec3 col = mix(deep.rgb, white.rgb, clamp(foam + spray * 0.8, 0.0, 1.0));
	ALBEDO = col;
	EMISSION = col * 0.18;
	ROUGHNESS = 0.25;
	ALPHA = clamp((0.55 + 0.4 * foam) * edge * lip * (1.0 - spray * 0.55), 0.0, 1.0);
}
