// Opaque, double-sided grass for the meadow (features/grass).
// Meshes come from grass_mesh_builder.gd; see that file for the vertex layout.
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

// --- colour ---------------------------------------------------------------
// ground_color should match what the terrain top actually renders as; the
// root of every blade blends into it so clumps sit in the ground.
// Palette: late-spring Umpqua Valley pasture (lush green with golden patches).
// For high summer push dry_amount towards 0.9 and dry_patch_cover towards 1.
uniform vec4 ground_color : source_color = vec4(0.20, 0.42, 0.17, 1.0);
uniform vec4 root_color : source_color = vec4(0.10, 0.26, 0.07, 1.0);
uniform vec4 tip_color : source_color = vec4(0.45, 0.70, 0.20, 1.0);
uniform vec4 dry_color : source_color = vec4(0.80, 0.68, 0.36, 1.0);
uniform float dry_amount : hint_range(0.0, 1.0) = 0.45;  // how golden the dry patches get
uniform float dry_patch_cover : hint_range(0.0, 1.0) = 0.35; // fraction of ground in dry patches
uniform float hue_variation : hint_range(0.0, 0.3) = 0.08; // per clump / blade
uniform float root_blend_height : hint_range(0.0, 1.0) = 0.3; // fraction of blade
uniform float translucency : hint_range(0.0, 2.0) = 0.6;
uniform float normal_up_bend : hint_range(0.0, 1.0) = 0.65;

// --- wind ----------------------------------------------------------------
uniform vec2 wind_direction = vec2(1.0, 0.35);
uniform float wind_strength = 0.22;   // tip offset as a fraction of height
uniform float wind_speed = 1.3;
uniform float gust_scale = 0.045;     // world-space frequency of gusts

// --- drone push ----------------------------------------------------------
// Set every frame by grass_driver.gd. Far away by default so nothing bends.
uniform vec3 player_position = vec3(0.0, -100000.0, 0.0);
uniform float push_radius = 0.5;
uniform float push_height = 0.7;      // only pushes when the drone is this low (m above ground)
uniform float push_strength = 0.8;

// --- distance fade -------------------------------------------------------
// Everything here is per-instance and uses the world-space distance from the
// camera, so the voxel instancer's square blocks never show: each clump gets
// its own random cut-off inside a band and sinks into the ground over 4 m.
// Fade out: clumps disappear between fade_start and fade_end.
uniform float fade_start = 22.0;
uniform float fade_end = 40.0;
// Fade in (used by the sparse far item so it only appears where the dense
// near item is thinning out). Disabled when fade_in_end <= 0.
uniform float fade_in_start = 0.0;
uniform float fade_in_end = 0.0;
// Thinning: beyond thin_start only a fraction of clumps survive (fewer tiny
// far triangles); survivors get wider so coverage stays the same.
uniform float thin_start = 6.0;
uniform float thin_end = 26.0;
uniform float thin_min : hint_range(0.05, 1.0) = 0.25;
// Individual blades drop out of a clump with distance (0 disables).
uniform float blade_drop_end = 12.0;
// Far blades shift towards the flat "field" colour that the terrain shader
// uses in the distance (grass_far_color there), so far grass and bare far
// terrain read as the same meadow instead of a dark band.
uniform vec4 grass_far_color : source_color = vec4(0.30, 0.50, 0.15, 1.0);
uniform float far_tint_start = 25.0;
uniform float far_tint_end = 110.0;

// --- road mask -----------------------------------------------------------
// Road-distance texture around the camera (features/grass/road_mask.gd,
// set by grass_driver.gd): R = 0.5 + (half width + 0.3 m - distance to the
// road centreline) * 32/255. Clumps rooted on a road are dropped.
// road_mask_rect: xy = world xz of the texture corner, z = size in metres,
// w = 1 when a mask is set.
uniform sampler2D road_mask : filter_linear, repeat_disable, hint_default_black;
uniform vec4 road_mask_rect = vec4(0.0, 0.0, 1.0, 0.0);

varying float v_height;       // 0 root .. 1 tip
varying vec3 v_tint;
varying float v_gust;
varying float v_patch;
varying float v_far;       // 0 near .. 1 far (colour flattening)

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

// Large golden patches. Keep in sync with dry_patch() in
// addons/terrain-shader/Terrain.gdshader so far terrain shows the same patches.
float dry_patch(vec2 xz, float cover) {
	float n = vnoise(xz * 0.06) * 0.7 + vnoise(xz * 0.23) * 0.3;
	float th = mix(0.95, 0.3, cover);
	return smoothstep(th - 0.22, th + 0.22, n);
}

vec3 hue_shift(vec3 c, float a) {
	// Rotate around the grey axis (cheap hue shift).
	const vec3 k = vec3(0.57735);
	float ca = cos(a);
	return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float inst_rand = hash12(origin.xz * 7.13);
	float dist = distance(origin, CAMERA_POSITION_WORLD);

	// Distance fade: each clump gets its own cut-off inside the fade band, so
	// the field thins out gradually instead of ending in a ring.
	float cut = mix(fade_start, fade_end, inst_rand);
	float keep = 1.0 - smoothstep(cut - 4.0, cut, dist);
	if (fade_in_end > 0.0) {
		float cut_in = mix(fade_in_start, fade_in_end, fract(inst_rand * 7.31 + 0.17));
		keep *= smoothstep(cut_in, cut_in + 4.0, dist);
	}
	// Thinning: beyond thin_start only a fraction of clumps survive (fewer
	// tiny far triangles); survivors get wider so coverage stays the same.
	float survive = mix(1.0, thin_min, smoothstep(thin_start, thin_end, dist));
	// Individual blades also drop out with distance (the clump stays, gets sparser).
	float blade_keep = blade_drop_end > 0.0 ? mix(1.0, 0.5, smoothstep(blade_drop_end * 0.25, blade_drop_end, dist)) : 1.0;
	bool dead = inst_rand > survive || keep <= 0.0 || UV2.x > blade_keep;
	if (!dead && road_mask_rect.w > 0.5) {
		vec2 muv = (origin.xz - road_mask_rect.xy) / road_mask_rect.z;
		if (muv.x > 0.0 && muv.y > 0.0 && muv.x < 1.0 && muv.y < 1.0) {
			float on_road = textureLod(road_mask, muv, 0.0).r * (255.0 / 32.0) - 4.0;
			dead = on_road > 0.0;
		}
	}

	v_height = 0.0;
	v_tint = vec3(0.0);
	v_gust = 0.0;
	v_patch = 0.0;
	v_far = smoothstep(far_tint_start, far_tint_end, dist);
	if (dead) {
		// Collapse to a point under the ground: zero-area triangles are
		// rejected before rasterisation. The branch is uniform per instance,
		// so dead clumps skip all the work below.
		VERTEX = origin - vec3(0.0, 1.0, 0.0);
	} else {
		float inst_scale = length(MODEL_MATRIX[1].xyz);
		float h_world = UV2.y * inst_scale;        // height of this vertex above root
		float h01 = UV.y;
		float widen = inversesqrt(survive);
		VERTEX.xz = origin.xz + (VERTEX.xz - origin.xz) * widen;

		// Wind: two scrolling sine waves along the wind plus value-noise gusts.
		vec2 wdir = normalize(wind_direction);
		float along = dot(origin.xz, wdir);
		float t = TIME * wind_speed;
		float gust = vnoise(origin.xz * gust_scale - wdir * t * 0.6);
		float wave = sin(along * 0.9 - t * 2.1 + inst_rand * 1.5) * 0.35
				+ sin(along * 2.3 - t * 3.7 + UV2.x * 6.28) * 0.15;
		float sway = (gust * 0.9 + 0.15) * (1.0 + wave);
		v_gust = gust;
		// Bend grows with height squared so the root stays planted.
		float bend = h01 * h01;
		float blade_h = h_world / max(h01, 0.05);   // ~total blade height
		vec3 offset = vec3(wdir.x, 0.0, wdir.y) * sway * wind_strength * blade_h * bend;
		// Small cross-wind flutter.
		offset.xz += vec2(-wdir.y, wdir.x) * sin(t * 5.0 + UV2.x * 40.0 + along) * 0.02 * bend * inst_scale;

		// Drone downwash / push: blades lean away from the drone when it is low.
		vec2 to_v = VERTEX.xz - player_position.xz;
		float pd = length(to_v);
		float low = 1.0 - smoothstep(push_height * 0.4, push_height, player_position.y - origin.y);
		float push = (1.0 - smoothstep(push_radius * 0.3, push_radius, pd)) * low * push_strength;
		offset.xz += (to_v / max(pd, 1e-3)) * push * blade_h * bend * 1.2;

		// Keep blade length roughly constant: limit the lean and drop the tip
		// as it bends over (vertex stays about h_world from the root).
		float off_len = length(offset.xz);
		float max_off = h_world * 0.92;
		if (off_len > max_off) {
			offset.xz *= max_off / off_len;
			off_len = max_off;
		}
		offset.y -= h_world - sqrt(max(h_world * h_world - off_len * off_len, 0.0));

		VERTEX += offset;
		// Shrink into the ground over the last part of the fade.
		VERTEX.y -= (1.0 - keep) * (h_world + 0.06 * inst_scale);

		v_height = h01;

		// Per-clump and per-blade colour variation + large dry patches.
		float patch = dry_patch(origin.xz, dry_patch_cover);
		v_patch = patch * dry_amount;
		vec3 tip = mix(tip_color.rgb, dry_color.rgb, v_patch + UV2.x * 0.12);
		tip = hue_shift(tip, (inst_rand - 0.5) * hue_variation * 2.0 + (UV2.x - 0.5) * hue_variation);
		tip *= 0.85 + 0.3 * UV2.x;
		v_tint = tip;
	}
}

void fragment() {
	float h = v_height;
	vec3 col = mix(root_color.rgb, v_tint, smoothstep(0.0, 0.85, h));
	// Root fades into the terrain colour so clumps do not float on the ground.
	// (The terrain shader tints its top the same way inside dry patches.)
	vec3 ground = mix(ground_color.rgb, dry_color.rgb * 0.55, v_patch);
	col = mix(ground, col, smoothstep(0.0, root_blend_height, h));
	// Wind gusts brighten the tips slightly (light catching moving blades).
	col *= 1.0 + v_gust * 0.15 * h;
	vec3 far_col = mix(grass_far_color.rgb, dry_color.rgb * 0.85, v_patch);
	col = mix(col, far_col * (0.85 + 0.3 * h), v_far * 0.8);
	ALBEDO = col;

	// Bend normals toward up so a field shades like a lawn, not like cards.
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	// (Godot already flips NORMAL for back faces with cull_disabled.)
	NORMAL = normalize(mix(NORMAL, up_view, normal_up_bend));

	ROUGHNESS = 0.55;
	SPECULAR = 0.25;
	// Self-occlusion near the root.
	AO = mix(mix(0.35, 0.8, v_far), 1.0, smoothstep(0.0, 0.7, h));
	AO_LIGHT_AFFECT = 0.6;
	// Fake translucency: light passing through thin blades, stronger at tips.
	BACKLIGHT = col * translucency * (0.3 + 0.7 * h);
}
