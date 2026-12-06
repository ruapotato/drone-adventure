shader_type spatial;
// Hoop rings: unshaded glow with an optional gentle pulse (no CPU work).
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_opaque;

uniform vec4 color : source_color = vec4(1.0);
uniform float energy = 1.0;
uniform float pulse = 0.0;

void fragment() {
	float p = 1.0 + pulse * sin(TIME * 3.0);
	ALBEDO = color.rgb * energy * p;
	if (color.a < 0.999) {
		ALPHA = color.a;
	}
}
