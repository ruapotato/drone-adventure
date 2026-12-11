// Douglas fir (features/vegetation). Meshes come from vegetation_builder.gd;
// see that file for the vertex layout. Opaque pipeline: needle cards use
// alpha scissor (no sorting, no depth pre-pass), both faces lit alike.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_enable;
// Colours are remapped from the atlas luminance, so the stylised pine atlas
// reads as a dark blue-green Douglas fir with reddish-brown furrowed bark.
uniform vec4 needle_color : source_color = vec4(0.20, 0.35, 0.25, 1.0);
uniform vec4 needle_tip_color : source_color = vec4(0.34, 0.50, 0.30, 1.0);
uniform vec4 bark_color : source_color = vec4(0.40, 0.22, 0.15, 1.0);
uniform float color_variation : hint_range(0.0, 0.5) = 0.18;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.45;
uniform float translucency : hint_range(0.0, 1.0) = 0.5;
// Gentle sway (metres at the top of a 32 m tree).
uniform float sway = 0.18;
uniform float sway_speed = 0.6;
// Directional shadow passes only draw this fraction of the needle cards
// (the shadow still reads as a full crown; saves ~half the shadow cost).
uniform float shadow_card_fraction : hint_range(0.0, 1.0) = 0.45;

varying float v_part;      // 1 bark, 0.5 core, 0 needles
varying float v_tip;       // 0 trunk .. 1 branch tip
varying float v_rand;
varying float v_hfrac;

const float NEEDLE_LUM_AVG = 0.20;
const float BARK_LUM_AVG = 0.52;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	v_part = COLOR.a;
	v_tip = COLOR.r;
	v_hfrac = COLOR.b;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float inst = hash12(origin.xz);
	v_rand = fract(COLOR.g + inst);
	// Sway grows with height^2 so the base stays put.
	float hy = max(VERTEX.y, 0.0) / 32.0;
	// The sway stops with distance (gone by 110 m). Far off it moves a crown
	// by less than a pixel, and all that did was change, frame after frame,
	// which pixels along the edges of the needle cards were tree and which
	// were the bright fog behind: the far woods sparkled, paused or not.
	float sway_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float s = sin(TIME * sway_speed + inst * 6.28 + origin.x * 0.05) * sway * hy * hy * (1.0 - smoothstep(50.0, 110.0, sway_dist));
	VERTEX.x += s;
	VERTEX.z += s * 0.4;
	// Needle normals: point outwards and up from the trunk (already baked);
	// branch tips flutter slightly.
	if (v_part < 0.25) {
		// Only near the camera: far away the flutter is smaller than a pixel,
		// and all it did was change which needles passed the alpha cut from
		// one frame to the next (distant trees twinkled against anything
		// bright behind them, most of all at night).
		float cam_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		float flutter = 1.0 - smoothstep(18.0, 45.0, cam_dist);
		VERTEX.y += sin(TIME * 2.3 + v_rand * 30.0) * 0.04 * v_tip * flutter;
		// Directional shadow maps are rendered with an orthographic
		// projection (the game camera is always perspective).
		bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
		if (shadow_pass && COLOR.g > shadow_card_fraction) {
			VERTEX = vec3(0.0, -2.0, 0.0);   // degenerate: culled before raster
		}
	}
}

void fragment() {
	vec4 tex = texture(atlas, UV);
	// Clamped: at the very edge of a card the interpolated values run past
	// their ends, and a needle there came out far brighter than any needle
	// should (single white, yellow or blue pixels on the leaf edges).
	float tip = clamp(v_tip, 0.0, 1.0);
	float rnd = clamp(v_rand, 0.0, 1.0);
	float hf = clamp(v_hfrac, 0.0, 1.0);
	float lum = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
	vec3 col;
	if (v_part > 0.75) {
		col = bark_color.rgb * (lum / BARK_LUM_AVG);
		// Darker towards the base and in the furrows.
		col *= 0.75 + 0.25 * smoothstep(0.0, 0.3, hf);
		ALPHA = 1.0;
	} else {
		vec3 base = mix(needle_color.rgb, needle_tip_color.rgb, tip * tip);
		col = base * clamp(lum / NEEDLE_LUM_AVG, 0.4, 1.8);
		col *= 1.0 + (rnd - 0.5) * color_variation * 2.0;
		// Self-shadowing: inner needles and the core are darker.
		float ao = v_part > 0.25 ? 0.55 : mix(0.6, 1.0, tip);
		col *= ao;
		if (v_part > 0.25) {
			ALPHA = 1.0;
		} else {
			// Alpha scissor loses coverage in low mips (cards thin out and
			// vanish at distance); boost alpha with the mip level.
			vec2 px = UV * vec2(textureSize(atlas, 0));
			vec2 dx = dFdx(px);
			vec2 dy = dFdy(px);
			float mip = max(0.0, 0.5 * log2(max(dot(dx, dx), dot(dy, dy))));
			ALPHA = tex.a * (1.0 + mip * 0.35);
			// Both faces use the baked outward normal (looks like a volume).
			if (!FRONT_FACING) {
				NORMAL = -NORMAL;
			}
		}
		BACKLIGHT = col * translucency;
	}
	col = clamp(col, vec3(0.0), vec3(0.75));
	ALBEDO = col;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	// Needles have no highlight at all: on cards smaller than a pixel a
	// highlight is a glint that comes and goes with every frame.
	ROUGHNESS = v_part > 0.75 ? 0.85 : 1.0;
	SPECULAR = v_part > 0.75 ? 0.2 : 0.0;
}
