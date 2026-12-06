// Additive light shafts: the lighthouse beam (spins around local Y) and the
// cave-mouth light pillar (fades along local Y). Ignores fog so it reads at
// night and through the morning haze. GPU-only animation.
shader_type spatial;
render_mode unshaded, blend_add, fog_disabled, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.95, 0.7, 1.0);
uniform float energy = 0.6;
// Radians per second around local Y (0 = still).
uniform float spin_speed = 0.0;
// 0: fade with distance from the local Y axis (beams pointing outwards).
// 1: fade from y_min (bright) to y_max (gone).
uniform int fade_mode = 0;
uniform float fade_length = 120.0;
uniform float y_min = 0.0;
uniform float y_max = 150.0;

varying float fade;

void vertex() {
	if (fade_mode == 0) {
		fade = 1.0 - clamp(length(VERTEX.xz) / fade_length, 0.0, 1.0);
	} else {
		fade = 1.0 - clamp((VERTEX.y - y_min) / max(y_max - y_min, 0.001), 0.0, 1.0);
	}
	if (spin_speed != 0.0) {
		float a = TIME * spin_speed;
		float c = cos(a);
		float s = sin(a);
		VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz;
		NORMAL.xz = mat2(vec2(c, s), vec2(-s, c)) * NORMAL.xz;
	}
}

void fragment() {
	// Soft edges: faces seen edge-on fade out, so the cone looks volumetric.
	float facing = abs(dot(NORMAL, VIEW));
	ALBEDO = color.rgb * energy * fade * fade * facing;
}
