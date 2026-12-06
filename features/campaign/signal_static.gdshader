shader_type canvas_item;
// Analog FPV video breakup. One screen read + a handful of hashes per pixel.
// The ColorRect using this is hidden whenever intensity is ~0, so a clean
// link costs nothing.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float intensity : hint_range(0.0, 1.0) = 0.0; // 0 = clean feed, 1 = total loss

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float k = intensity;
	float frame = floor(TIME * 30.0);

	// Tearing: every scanline band slips sideways a little, now and then a
	// whole block jumps (sync loss).
	float line = floor(uv.y * 270.0);
	float slip = (hash(vec2(line, frame)) - 0.5) * 0.012 * k * k;
	float block = floor(uv.y * 18.0);
	float jump = step(1.0 - 0.12 * k * k, hash(vec2(block, floor(TIME * 9.0))));
	slip += jump * (hash(vec2(block, frame)) - 0.5) * 0.09 * k;

	// Chroma smear: red and blue drift apart as the carrier weakens.
	float chroma = 0.004 * k;
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(slip + chroma, 0.0)).r;
	col.g = texture(screen_tex, uv + vec2(slip, 0.0)).g;
	col.b = texture(screen_tex, uv + vec2(slip - chroma, 0.0)).b;

	// Colour loss: the colour burst goes first, then contrast.
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(lum), smoothstep(0.25, 0.75, k));
	col = mix(col, vec3(0.5), 0.2 * smoothstep(0.6, 1.0, k));

	// Rolling bar (vertical hold drifting) and fine scanlines.
	float roll = fract(uv.y - TIME * 0.27);
	float bar = smoothstep(0.0, 0.08, roll) * smoothstep(0.22, 0.12, roll);
	col *= 1.0 - bar * 0.45 * k;
	col *= 1.0 - 0.12 * k * step(0.5, fract(uv.y * 270.0));

	// Snow. Breakup flicker: near total loss, whole frames drop to snow.
	float snow = hash(floor(uv * vec2(480.0, 270.0)) + vec2(frame * 1.37, frame * 3.11));
	float flicker = step(1.0 - clamp((k - 0.55) * 1.6, 0.0, 0.85), hash(vec2(frame, 7.7)));
	float amount = clamp(k * k * 0.72 + flicker * 0.3 * k, 0.0, 0.96);
	col = mix(col, vec3(snow), amount);

	COLOR = vec4(col, 1.0);
}
