// Procedural candy surfaces for the Candy City's batched pieces (no textures).
// Patterns are in world space, so the same material works on every
// MultiMesh instance whatever its scale. mode: 0 glossy candy (sugar grain,
// soft swirl), 1 matte cookie / wafer / gingerbread (crumb, waffle grid),
// 2 frosting deck (piped swirls and sprinkles on top faces).
shader_type spatial;

uniform int mode = 0;
uniform float fade_distance = 90.0;  // detail fades out past this (no shimmer far away)

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1, 0)), f.x), mix(hash2(i + vec2(0, 1)), hash2(i + vec2(1, 1)), f.x), f.y);
}

// Picks the 2D plane the surface mostly faces (cheap triplanar).
vec2 plane_uv(vec3 p, vec3 n) {
	vec3 a = abs(n);
	if (a.y >= a.x && a.y >= a.z) {
		return p.xz;
	}
	return a.x > a.z ? p.zy : p.xy;
}

vec3 sprinkle_color(float h) {
	if (h < 0.2) { return vec3(1.0, 0.35, 0.5); }
	if (h < 0.4) { return vec3(0.35, 0.75, 1.0); }
	if (h < 0.6) { return vec3(1.0, 0.85, 0.3); }
	if (h < 0.8) { return vec3(0.55, 0.9, 0.55); }
	return vec3(0.75, 0.5, 1.0);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float rough = 0.28;
	float spec = 0.7;
	vec2 uv = plane_uv(wpos, wnrm);
	float k = 1.0 - smoothstep(fade_distance * 0.5, fade_distance, length(VERTEX));

	if (mode == 0) {
		// Hard candy: fine sugar grain, a soft two-tone swirl, glints.
		float grain = vnoise(uv * 38.0);
		float swirl = sin((uv.x + uv.y) * 2.6 + vnoise(uv * 0.9) * 5.0);
		col *= 1.0 + k * (0.13 * swirl + 0.10 * (grain - 0.5));
		// Piped ribs around the sides of cakes, pillars and canes.
		float side = 1.0 - smoothstep(0.5, 0.8, abs(wnrm.y));
		float rib = sin(wpos.y * 14.0 + sin(uv.x * 3.0) * 0.8);
		col *= 1.0 + k * side * 0.10 * rib;
		// Sponge pores.
		float pore = step(0.86, vnoise(uv * 22.0)) * side;
		col *= 1.0 - k * pore * 0.14;
		float glint = step(0.93, vnoise(uv * 90.0));
		rough = mix(0.28, 0.12, k * glint);
		col += k * glint * 0.10;
	} else if (mode == 1) {
		// Baked goods: crumb, darker baked patches, a faint waffle grid.
		float crumb = vnoise(uv * 14.0) * 0.6 + vnoise(uv * 42.0) * 0.4;
		float bake = vnoise(uv * 1.3);
		vec2 g = abs(fract(uv * 2.2) - 0.5);
		float grid = smoothstep(0.44, 0.5, max(g.x, g.y));
		col *= 1.0 - k * (0.40 * (crumb - 0.35) + 0.20 * bake + 0.22 * grid);
		float pit = step(0.82, vnoise(uv * 26.0));
		col *= 1.0 - k * pit * 0.30;
		rough = 0.92;
		spec = 0.2;
	} else {
		// Frosting: piped ridges, and sprinkles on the top faces.
		float top = smoothstep(0.6, 0.85, wnrm.y);
		float ang = atan(uv.y, uv.x);
		float rad = length(uv);
		float ridge = sin(rad * 2.4 + sin(ang * 6.0) * 0.6 + vnoise(uv * 0.35) * 6.0);
		col *= 1.0 + k * 0.15 * ridge;
		col *= 1.0 + k * 0.08 * (vnoise(uv * 20.0) - 0.5);
		// Sugar crystals catching the light.
		col += k * top * step(0.94, vnoise(uv * 70.0)) * 0.12;
		// One sprinkle per 0.55 m cell, most cells empty.
		vec2 cell = floor(uv / 0.55);
		float h = hash2(cell);
		if (h > 0.45 && top > 0.0) {
			vec2 c = (cell + 0.25 + 0.5 * vec2(hash2(cell + 7.1), hash2(cell + 3.7))) * 0.55;
			float a = hash2(cell + 11.3) * 6.2832;
			vec2 d = uv - c;
			vec2 r = vec2(d.x * cos(a) + d.y * sin(a), -d.x * sin(a) + d.y * cos(a));
			float cap = length(vec2(max(abs(r.x) - 0.075, 0.0), r.y));
			float m = (1.0 - smoothstep(0.022, 0.032, cap)) * top * k;
			col = mix(col, sprinkle_color(hash2(cell + 19.9)), m);
			rough = mix(0.45, 0.2, m);
		} else {
			rough = 0.45;
		}
		spec = 0.5;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	RIM = mode == 1 ? 0.0 : 0.2;
	RIM_TINT = 0.6;
}
