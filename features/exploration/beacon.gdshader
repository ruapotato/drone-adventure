// Far-visible glow orb for landmark beacons. Unshaded, additive and ignores
// fog, and it grows with camera distance so it stays a few pixels wide from
// kilometres away. All the work is on the GPU: no per-frame script cost.
shader_type spatial;
render_mode unshaded, blend_add, fog_disabled, cull_back, depth_draw_never, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.15, 0.1, 1.0);
uniform float energy = 2.0;
// 0 = steady. Otherwise flashes on/off this many radians per second.
uniform float blink_speed = 0.0;
// Beyond this distance the orb scales up linearly...
uniform float ref_distance = 80.0;
// ...up to this many times its modelled size.
uniform float max_scale = 25.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float d = distance(CAMERA_POSITION_WORLD, origin);
	VERTEX *= clamp(d / ref_distance, 1.0, max_scale);
}

void fragment() {
	float pulse = 1.0;
	if (blink_speed > 0.0) {
		pulse = 0.12 + 0.88 * step(0.0, sin(TIME * blink_speed));
	}
	float rim = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = color.rgb * energy * pulse * rim;
}
