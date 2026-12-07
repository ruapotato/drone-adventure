// Road surface for features/roads: asphalt with painted lines, or gravel,
// plus gravel shoulders and earth embankment sides. One material for every
// road chunk (near ribbons and far strips alike).
//
// Mesh contract (road_mesher.gd):
//   UV.x   lateral offset from the centreline in metres (signed)
//   UV.y   distance along the road in metres
//   COLOR.r  0 = paved, 1 = gravel
//   COLOR.g  centre line: 0 none, 0.5 dashed yellow, 1 double solid yellow,
//            0.7 a centre turn lane (solid + dashed yellow each side) with
//            white parking-lane lines (town arterials, 3+ lanes)
//   COLOR.b  1 = white edge lines; 0.2 .. 0.5 = town street (features/town):
//            no edge lines, a concrete curb and sidewalk instead of the
//            gravel shoulder (sidewalk width = (b - 0.3) / 0.04 m beyond
//            hw), then grass
//   COLOR.a  half width of the travelled way / 8 (|UV.x| beyond it is
//            shoulder, then embankment earth)
//
// Z-fighting: the ribbon is draped a few cm above the sampled terrain, and
// every vertex is also pulled toward the camera by a small fraction of its
// view distance. That changes depth only (not the screen position), so the
// road stays on top of the terrain even where far terrain LODs bulge up
// through it, without floating visibly.
shader_type spatial;
render_mode skip_vertex_transform, cull_back;

uniform vec4 asphalt : source_color = vec4(0.205, 0.205, 0.215, 1.0);
uniform vec4 asphalt_worn : source_color = vec4(0.30, 0.295, 0.29, 1.0);
uniform vec4 gravel : source_color = vec4(0.47, 0.42, 0.35, 1.0);
uniform vec4 gravel_dark : source_color = vec4(0.37, 0.33, 0.27, 1.0);
uniform vec4 earth : source_color = vec4(0.36, 0.38, 0.22, 1.0);
uniform vec4 line_yellow : source_color = vec4(0.86, 0.68, 0.16, 1.0);
uniform vec4 line_white : source_color = vec4(0.86, 0.86, 0.82, 1.0);
uniform vec4 concrete : source_color = vec4(0.60, 0.59, 0.56, 1.0);
uniform vec4 lawn : source_color = vec4(0.28, 0.36, 0.16, 1.0);
uniform float depth_pull = 0.005;    // fraction of the view distance
uniform float min_pull = 0.03;       // metres
uniform float max_pull = 6.0;
uniform float line_fade_start = 140.0;
uniform float line_fade_end = 420.0;

varying vec3 v_world;
varying float v_dist;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), u.x),
			mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), u.x), u.y);
}

// Anti-aliased band |x - c| < w, faded out when it gets thinner than a pixel.
float band(float x, float c, float w) {
	float fw = max(fwidth(x), 1e-4);
	float b = 1.0 - smoothstep(w - fw * 0.5, w + fw * 0.5, abs(x - c));
	return b * clamp(w / fw, 0.0, 1.0);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world = wp;
	vec3 vp = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	float d = length(vp);
	v_dist = d;
	float pull = min(min(min_pull + d * depth_pull, max_pull), d * 0.5);
	vp -= vp / max(d, 1e-4) * pull;
	VERTEX = vp;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float hw = COLOR.a * 8.0;
	float au = abs(u);
	bool is_gravel = COLOR.r > 0.5;
	bool is_town = COLOR.b > 0.2 && COLOR.b < 0.5;
	vec2 wxz = v_world.xz;

	// Fine aggregate speckle + broad patches (world space, so chunks match).
	float n1 = vnoise(wxz * 9.0);
	float n2 = vnoise(wxz * 0.35);
	float n3 = vnoise(wxz * 2.3);
	vec3 col;
	float rough = 0.9;
	if (!is_gravel) {
		col = mix(asphalt.rgb, asphalt_worn.rgb, smoothstep(0.45, 0.95, n2) * 0.55);
		col *= 0.88 + 0.24 * n1;
		// Wheel tracks: slightly darker and smoother.
		float tracks = band(au, hw * 0.5, 0.45);
		col *= 1.0 - 0.07 * tracks;
		rough = 0.82 - 0.08 * tracks;
		// Crack sealant ("tar snakes"): thin, dark, only in worn patches.
		float crack = band(vnoise(vec2(v * 0.11, u * 0.6)), 0.5, 0.008) * step(au, hw - 0.4);
		col = mix(col, col * 0.55, crack * smoothstep(0.55, 0.85, n2));
		// Lines: fade with distance so far strips don't shimmer.
		float lf = 1.0 - smoothstep(line_fade_start, line_fade_end, v_dist);
		if (COLOR.g > 0.85) {
			float l = max(band(u, -0.12, 0.055), band(u, 0.12, 0.055));
			col = mix(col, line_yellow.rgb * (0.9 + 0.1 * n1), l * lf);
			rough = mix(rough, 0.6, l);
		} else if (COLOR.g > 0.6) {
			// Centre two-way turn lane (3.6 m): a solid outer and a dashed
			// inner yellow line each side; white lines off the parking lanes.
			float tl = 1.8;
			float dash = step(fract(v / 9.0), 0.45);
			float l = max(band(au, tl, 0.06), band(au, tl - 0.28, 0.055) * dash);
			col = mix(col, line_yellow.rgb * (0.9 + 0.1 * n1), l * lf);
			float pk = band(au, hw - 2.3, 0.06) * step(tl + 2.6, hw - 2.3);
			col = mix(col, line_white.rgb * (0.9 + 0.1 * n1), pk * lf);
			rough = mix(rough, 0.6, max(l, pk));
		} else if (COLOR.g > 0.25) {
			float dash = step(fract(v / 12.0), 0.33);
			float l = band(u, 0.0, 0.055) * dash;
			col = mix(col, line_yellow.rgb * (0.9 + 0.1 * n1), l * lf);
			rough = mix(rough, 0.6, l);
		}
		if (COLOR.b > 0.5 && !is_town) {
			float l = band(au, hw - 0.28, 0.06);
			col = mix(col, line_white.rgb * (0.9 + 0.1 * n1), l * lf);
			rough = mix(rough, 0.6, l);
		}
	} else {
		col = mix(gravel.rgb, gravel_dark.rgb, n3 * 0.7);
		col *= 0.84 + 0.32 * n1;
		// Two wheel ruts (packed, a little darker) and a grassy crown strip.
		float ruts = smoothstep(0.55, 0.0, abs(au - max(hw - 1.05, 0.6)));
		col = mix(col, gravel_dark.rgb * 0.92, ruts * 0.35);
		float crown = band(u, 0.0, 0.22) * smoothstep(0.3, 0.7, n2);
		col = mix(col, earth.rgb * 1.1, crown * 0.35);
		rough = 0.97;
	}
	if (is_town) {
		// Curb (a lighter band), sidewalk slabs with joints, then lawn.
		float side = smoothstep(hw - 0.01, hw + 0.03, au);
		vec3 cc = concrete.rgb * (0.9 + 0.14 * n1) * (0.94 + 0.1 * n2);
		float joint = band(fract(v / 1.5), 0.5, 0.012) * step(hw + 0.2, au);
		cc *= 1.0 - 0.28 * joint;
		float curb = 1.0 - smoothstep(hw + 0.16, hw + 0.2, au);
		cc = mix(cc, cc * 1.12, curb);
		col = mix(col, cc, side);
		float walk = clamp((COLOR.b - 0.3) / 0.04, 0.5, 5.0);
		float grass = smoothstep(hw + walk - 0.03, hw + walk + 0.03, au);
		col = mix(col, lawn.rgb * (0.8 + 0.4 * n3), grass);
		rough = mix(rough, 0.92, side);
	} else {
		// Shoulder (gravel) beyond the travelled way, then embankment earth.
		float shoulder = smoothstep(hw - 0.02, hw + 0.06, au);
		vec3 sh = mix(gravel.rgb, gravel_dark.rgb, n3) * (0.85 + 0.3 * n1);
		col = mix(col, sh, shoulder);
		float bank = smoothstep(hw + 0.6, hw + 1.2, au);
		vec3 ea = mix(earth.rgb, gravel_dark.rgb, n3 * 0.4) * (0.85 + 0.3 * n1);
		col = mix(col, ea, bank);
		rough = mix(rough, 0.97, shoulder);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
}
