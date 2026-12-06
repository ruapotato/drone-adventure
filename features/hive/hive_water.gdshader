// River water for the global water plane (y = -48), Umpqua-style: clear,
// green-brown in the shallows, dark teal in the channel, sky reflections at
// grazing angles, two layers of ripples, and a soft broken foam line where
// it meets the bank. Holes are cut where the hive's shafts cross the plane.
//
// It reads the screen and depth buffers, so the bed shows through the
// shallows (refracted) and light fades with depth per colour channel
// (red goes first), instead of the old flat metallic sheet.
shader_type spatial;
render_mode cull_disabled, depth_draw_always, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.30, 0.38, 0.22);
uniform vec3 deep_color : source_color = vec3(0.04, 0.11, 0.08);
// Per-channel extinction (1/m): red is absorbed fastest.
uniform vec3 absorption = vec3(1.6, 0.75, 0.6);
uniform float murk : hint_range(0.0, 1.0) = 0.5;     // suspended silt
uniform float refraction : hint_range(0.0, 0.1) = 0.025;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.09;

uniform sampler2D ripple_a : hint_normal;
uniform sampler2D ripple_b : hint_normal;
uniform float ripple_scale_a = 0.18;   // tiles per metre
uniform float ripple_scale_b = 0.55;
uniform vec2 flow_a = vec2(0.035, 0.012);
uniform vec2 flow_b = vec2(-0.02, 0.05);
uniform float ripple_strength : hint_range(0.0, 1.0) = 0.55;
uniform float ripple_fade_distance = 120.0;

uniform vec3 foam_color : source_color = vec3(0.86, 0.9, 0.88);
uniform float foam_width = 0.45;       // metres of water depth that foam
uniform sampler2D foam_noise;

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;

// Hive entrance shafts: xz = centre, z = radius (features/hive sets these).
uniform vec3 holes[6];
uniform int hole_count = 0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float linear_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(DEPTH_TEXTURE, uv).r;
	vec4 ndc = vec4(uv * 2.0 - 1.0, d, 1.0);
	vec4 view = inv_proj * ndc;
	return -view.z / view.w;
}

void fragment() {
	for (int i = 0; i < hole_count; i++) {
		if (distance(world_pos.xz, holes[i].xy) < holes[i].z) {
			discard;
		}
	}

	float view_dist = length(VERTEX);
	float ripple_k = ripple_strength * (1.0 - smoothstep(ripple_fade_distance * 0.4, ripple_fade_distance, view_dist));

	// Two ripple layers drifting at different speeds and scales.
	vec3 na = texture(ripple_a, world_pos.xz * ripple_scale_a + TIME * flow_a).rgb;
	vec3 nb = texture(ripple_b, world_pos.xz * ripple_scale_b + TIME * flow_b).rgb;
	vec3 n = normalize(mix(vec3(0.5, 0.5, 1.0), (na + nb) * 0.5, ripple_k));
	NORMAL_MAP = n;
	vec2 bend = (n.xy - 0.5) * 2.0;

	// Water depth under this pixel (along the view ray), with refraction.
	float surface_depth = -VERTEX.z;
	vec2 ruv = SCREEN_UV + bend * refraction * (1.0 - smoothstep(20.0, 80.0, view_dist));
	float bed_depth = linear_depth(ruv, INV_PROJECTION_MATRIX);
	if (bed_depth < surface_depth) {
		// Refracted sample landed on something in front of the water: undo it.
		ruv = SCREEN_UV;
		bed_depth = linear_depth(ruv, INV_PROJECTION_MATRIX);
	}
	float thickness = max(bed_depth - surface_depth, 0.0);
	// Rough vertical depth: the view ray travels further than straight down.
	float vertical = thickness * clamp(abs(normalize(VIEW).y) + 0.15, 0.15, 1.0);

	vec3 bed = textureLod(SCREEN_TEXTURE, ruv, clamp(vertical * 1.5, 0.0, 4.0)).rgb;
	vec3 transmit = exp(-absorption * vertical);
	vec3 through = bed * transmit;
	float murk_k = 1.0 - exp(-vertical * (0.6 + murk * 2.0));
	vec3 body = mix(shallow_color, deep_color, smoothstep(0.0, 2.5, vertical));
	vec3 water = mix(through, body, clamp(murk_k * (0.35 + murk), 0.0, 1.0));

	// Soft, broken foam where the water is thin (banks, rocks, the drone's
	// splash zone).
	float fn = texture(foam_noise, world_pos.xz * 0.35 + TIME * vec2(0.02, 0.015)).r;
	float foam = (1.0 - smoothstep(0.0, foam_width, vertical)) * smoothstep(0.35, 0.75, fn + 0.25);
	foam *= 1.0 - smoothstep(60.0, 140.0, view_dist);

	ALBEDO = mix(water, foam_color, foam * 0.85);
	METALLIC = 0.0;
	SPECULAR = 0.28;  // river water under a bright blue sky read as paint-blue at 0.5
	ROUGHNESS = mix(roughness_base, 0.6, foam);
}
