shader_type spatial;
// Distant rain curtains: the inside of a big open cylinder around the
// camera, streaked and patchy, fading in at the bottom and out at the top.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform float intensity = 0.0;
uniform float time_offset = 0.0;
uniform vec4 color : source_color = vec4(0.55, 0.58, 0.62, 1.0);
uniform float snow = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	// UV.x runs around the cylinder (wraps at 1), UV.y top (0) to bottom (1).
	float ang = UV.x * 48.0;
	float t = TIME + time_offset;
	// Big patches: where the showers are. Wrapped so the seam matches.
	float patch = vnoise(vec2(fract(UV.x) * 8.0, t * 0.02)) * 0.6 + vnoise(vec2(fract(UV.x) * 19.0, 3.0 + t * 0.03)) * 0.4;
	patch = smoothstep(0.35, 0.75, patch);
	// Fine falling streaks.
	float fall = mix(1.2, 0.15, snow);
	float streak = vnoise(vec2(ang * 7.0, UV.y * mix(6.0, 30.0, snow) - t * fall));
	streak = mix(0.55, 1.0, streak);
	float vfade = smoothstep(0.0, 0.35, UV.y) * (1.0 - smoothstep(0.85, 1.0, UV.y));
	ALBEDO = color.rgb;
	ALPHA = clamp(intensity * patch * streak * vfade * 0.55, 0.0, 0.8);
}
