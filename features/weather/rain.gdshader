shader_type spatial;
// Rain streaks: each particle is a camera-facing quad stretched along
// streak_dir (the drops' velocity relative to the camera, set per frame).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 streak_dir = vec3(0.0, -1.0, 0.0);
uniform float streak_len = 0.45;
uniform float width = 0.012;
uniform vec4 color : source_color = vec4(0.72, 0.78, 0.86, 0.32);
uniform float fade_near = 0.6;

varying float v_alpha;

void vertex() {
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 to_cam = normalize(cam - center);
	vec3 side = cross(streak_dir, to_cam);
	float sl = length(side);
	side = sl > 0.0001 ? side / sl : vec3(1.0, 0.0, 0.0);
	vec3 wpos = center + side * VERTEX.x * width * 2.0 + streak_dir * VERTEX.y * streak_len;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wpos, 1.0);
	float d = distance(cam, center);
	v_alpha = smoothstep(0.15, fade_near, d) * (1.0 - smoothstep(14.0, 20.0, d));
}

void fragment() {
	float along = 1.0 - abs(UV.y * 2.0 - 1.0);
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = color.rgb;
	ALPHA = color.a * v_alpha * along * across * COLOR.a;
}
