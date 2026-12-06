// A soft pool of light on the ground under a streetlight (features/town):
// additive, unshaded, faded in only at night (`night`, set by town.gd).
// Cheap stand-in for real lights: no light sources, no shadows.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform float night = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 0.82, 0.55, 1.0);
uniform float strength = 0.9;

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float f = pow(clamp(1.0 - r, 0.0, 1.0), 1.6);
	ALBEDO = tint.rgb * f * strength * night;
}
