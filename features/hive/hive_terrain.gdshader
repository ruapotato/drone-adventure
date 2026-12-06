shader_type spatial;
// The ONE terrain shader for the merged VoxelLodTerrain (hive generator).
// The look comes from the per-voxel material index the generator writes
// (VoxelMesherTransvoxel TEXTURES_SINGLE_S4: CUSTOM1.x = 4 packed 8-bit
// indices, CUSTOM1.y = 4 packed 8-bit weights) plus world height:
//   0 pasture (valley floor)  1 forest (fir duff on north-facing slopes,
//   dry grass on south-facing ones)  2 rock  3 river bank gravel  7 dry
//   oak-savanna grass with golden patches   (surface; the top/wall split by
//   slope is the same as Terrain.gdshader)
//   4 deep earth (the crust, seen in shaft walls)
//   5 hive chitin   6 crystal vein (emissive)
// Based on addons/terrain-shader/Terrain.gdshader; the transvoxel and LOD
// fade hooks below are copied from it unchanged.

// --- VoxelLodTerrain hooks (set by the voxel module, not by hand) ---------
// Transvoxel stitches LOD levels with "transition" cells whose vertices must
// be moved in the shader. Without this, every LOD boundary showed a hard
// seam that jumped as you approached (very visible around cave openings).
uniform int u_transition_mask;
// LOD fading: (progress 0..1, 1 = fading in / 0 = fading out).
uniform vec2 u_lod_fade;

vec3 get_transvoxel_position(vec3 vertex_pos, vec4 vertex_col) {
	int border_mask = int(vertex_col.a);
	int cell_border_mask = border_mask & 63; // sides the cell touches
	int vertex_border_mask = (border_mask >> 6) & 63; // sides the vertex touches
	// Near a side with a lower-resolution neighbour: use the secondary position.
	int m = u_transition_mask & cell_border_mask;
	float t = float(m != 0);
	// On a side with no low-res neighbour: don't move it.
	t *= float((vertex_border_mask & ~u_transition_mask) == 0);
	return mix(vertex_pos, vertex_col.rgb, t);
}

float lod_fade_hash(vec2 c) {
	return fract(sin(dot(c, vec2(12.9898, 78.233))) * 43758.5453);
}
// --- end of hooks -----------------------------------------------------------

// Surface (same parameters as land.tres)
uniform float WallTexScale = 1.725;
uniform sampler2D WallTex;
uniform vec4 WallColor : source_color = vec4(0.21, 0.20657, 0.1806, 1.0);
uniform float TopTexScale = -0.265;
uniform sampler2D TopTex;
uniform vec4 TopColor : source_color = vec4(0.36, 0.6, 0.2, 1.0);
uniform vec4 BlendValues = vec4(2.0, 0.0, 0.0, 1.0);
uniform vec4 ForestColor : source_color = vec4(0.15, 0.20, 0.09, 1.0);
uniform vec4 RockColor : source_color = vec4(0.42, 0.40, 0.37, 1.0);
uniform vec4 RiverColor : source_color = vec4(0.50, 0.47, 0.40, 1.0);
uniform vec4 DryColor : source_color = vec4(0.62, 0.52, 0.26, 1.0);
uniform vec4 DryColor2 : source_color = vec4(0.42, 0.50, 0.20, 1.0);

// Underground
uniform vec4 CrustColor : source_color = vec4(0.30, 0.20, 0.13, 1.0);
uniform vec4 ChitinColor : source_color = vec4(0.24, 0.10, 0.20, 1.0);
uniform vec4 ChitinColor2 : source_color = vec4(0.07, 0.18, 0.17, 1.0);
uniform vec4 VeinColor : source_color = vec4(0.85, 0.25, 1.0, 1.0);
uniform vec4 VeinColor2 : source_color = vec4(0.2, 0.95, 0.9, 1.0);
uniform float vein_energy = 1.1;
uniform float chitin_glow = 0.22;
// Relay beacons (campaign) placed underground: xyz + radius. hive.gd fills
// these; veins near a beacon blaze ("light up the caves").
uniform vec4 beacons[8];
uniform int beacon_count = 0;
uniform float beacon_boost = 3.0;
uniform float ambient_underground = 0.6;

varying vec3 power_normal;
varying float flatness;
varying vec3 triplanar_pos;
varying vec3 world_pos;
varying vec4 v_surf;   // weights of materials 0..3
varying float v_dry;   // weight of material 7
varying vec3 world_normal;
varying vec3 v_deep;   // weights of materials 4..6

// --- Grass impression on grassy surface (features/grass) -------------------
// Beyond the range of the 3D grass the grassy top shifts towards the average
// colour of a grass field and shows the same golden dry patches as the grass
// blades (g_dry_patch() must match dry_patch() in features/grass/grass.gdshader).
// features/grass/grass_driver.gd copies dry_color / dry_amount /
// dry_patch_cover / grass_far_color from the grass material at startup.
uniform vec4 grass_far_color : source_color = vec4(0.30, 0.50, 0.15, 1.0);
uniform vec4 dry_color : source_color = vec4(0.80, 0.68, 0.36, 1.0);
uniform float dry_amount : hint_range(0.0, 1.0) = 0.45;
uniform float dry_patch_cover : hint_range(0.0, 1.0) = 0.35;
uniform float grass_far_start = 20.0;
uniform float grass_far_end = 110.0;
uniform float grass_streaks : hint_range(0.0, 1.0) = 0.25;

float g_hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float g_vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(g_hash12(i), g_hash12(i + vec2(1, 0)), u.x),
			mix(g_hash12(i + vec2(0, 1)), g_hash12(i + vec2(1, 1)), u.x), u.y);
}

float g_dry_patch(vec2 xz, float cover) {
	float n = g_vnoise(xz * 0.06) * 0.7 + g_vnoise(xz * 0.23) * 0.3;
	float th = mix(0.95, 0.3, cover);
	return smoothstep(th - 0.22, th + 0.22, n);
}

vec2 hash(vec2 p) {
	return fract(sin(p * mat2(vec2(127.1, 311.7), vec2(269.5, 183.3))) * 43758.5453);
}

void vertex() {
	VERTEX = get_transvoxel_position(VERTEX, CUSTOM0);
	flatness = NORMAL.y;
	power_normal = normalize(pow(abs(NORMAL), vec3(10.0)));
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	triplanar_pos = world_pos * vec3(1.0, -1.0, 1.0);
	uint ip = floatBitsToUint(CUSTOM1.x);
	uint wp = floatBitsToUint(CUSTOM1.y);
	vec4 sw = vec4(0.0);
	vec3 dw = vec3(0.0);
	float dry = 0.0;
	for (int i = 0; i < 4; i++) {
		int idx = int((ip >> uint(i * 8)) & 255u);
		float w = float((wp >> uint(i * 8)) & 255u) / 255.0;
		if (idx < 4) {
			sw[idx] += w;
		} else if (idx < 7) {
			dw[idx - 4] += w;
		} else if (idx == 7) {
			dry += w;
		}
	}
	v_surf = sw;
	v_deep = dw;
	v_dry = dry;
	world_normal = NORMAL;
	float tot = v_surf.x + v_surf.y + v_surf.z + v_surf.w + v_dry + v_deep.x + v_deep.y + v_deep.z;
	if (tot < 0.001) {
		// No texture data (e.g. an old mesh): pick by height.
		if (world_pos.y > -58.0) { v_surf.x = 1.0; } else if (world_pos.y > -100.0) { v_deep.x = 1.0; } else { v_deep.y = 1.0; }
	} else {
		v_surf /= tot;
		v_deep /= tot;
		v_dry /= tot;
	}
}

vec4 stochastic_sample(sampler2D tex, vec2 uv) {
	vec2 skewV = mat2(vec2(1.0, 1.0), vec2(-0.57735027, 1.15470054)) * uv * 3.464;
	vec2 vxID = floor(skewV);
	vec2 fracV = fract(skewV);
	vec3 barry = vec3(fracV.x, fracV.y, 1.0 - fracV.x - fracV.y);
	mat4 bw_vx = barry.z > 0.0 ?
		mat4(vec4(vxID, 0.0, 0.0), vec4((vxID + vec2(0.0, 1.0)), 0.0, 0.0), vec4(vxID + vec2(1.0, 0.0), 0, 0), vec4(barry.zyx, 0)) :
		mat4(vec4(vxID + vec2(1.0, 1.0), 0.0, 0.0), vec4((vxID + vec2(1.0, 0.0)), 0.0, 0.0), vec4(vxID + vec2(0.0, 1.0), 0, 0), vec4(-barry.z, 1.0 - barry.y, 1.0 - barry.x, 0));
	vec2 ddx = dFdx(uv);
	vec2 ddy = dFdy(uv);
	return (textureGrad(tex, uv + hash(bw_vx[0].xy), ddx, ddy) * bw_vx[3].x) +
		(textureGrad(tex, uv + hash(bw_vx[1].xy), ddx, ddy) * bw_vx[3].y) +
		(textureGrad(tex, uv + hash(bw_vx[2].xy), ddx, ddy) * bw_vx[3].z);
}

const float TRIPLANAR_SKIP = 0.02;
vec4 triplanar_texture(sampler2D p_sampler, vec3 p_weights, vec3 p_triplanar_pos, float uv_scale) {
	vec3 w = p_weights * step(vec3(TRIPLANAR_SKIP), p_weights);
	w /= max(w.x + w.y + w.z, 0.0001);
	vec4 samp = vec4(0.0);
	if (w.z > 0.0) { samp += stochastic_sample(p_sampler, p_triplanar_pos.xy * vec2(uv_scale)) * w.z; }
	if (w.y > 0.0) { samp += stochastic_sample(p_sampler, p_triplanar_pos.xz * vec2(uv_scale)) * w.y; }
	if (w.x > 0.0) { samp += stochastic_sample(p_sampler, p_triplanar_pos.zy * vec2(-1.0, 1.0) * vec2(uv_scale)) * w.x; }
	return samp;
}

// Cheap single-read triplanar for the underground (one dominant axis).
float tri1(sampler2D tex, vec3 p, float s) {
	vec3 a = abs(power_normal);
	vec2 uv = a.y > a.x && a.y > a.z ? p.xz : (a.x > a.z ? p.zy : p.xy);
	return texture(tex, uv * s).r;
}

void fragment() {
	float fade_h = lod_fade_hash(FRAGCOORD.xy);
	if (u_lod_fade.y > 0.5) {
		if (u_lod_fade.x < fade_h) { discard; }
	} else {
		if (u_lod_fade.x > fade_h) { discard; }
	}
	float surf_w = v_surf.x + v_surf.y + v_surf.z + v_surf.w + v_dry;
	vec3 col = vec3(0.0);
	vec3 emit = vec3(0.0);
	float rough = 0.9;
	float spec = 0.5;

	if (surf_w > 0.001) {
		// Surface: the old top/wall look, tinted by the surface masks.
		float blend = clamp((flatness * BlendValues.x) + BlendValues.y, BlendValues.z, BlendValues.w);
		vec3 wall = vec3(0.0);
		vec3 top = vec3(0.0);
		if (blend < 0.999) {
			wall = triplanar_texture(WallTex, power_normal, triplanar_pos, WallTexScale).rgb * WallColor.rgb;
		}
		if (blend > 0.001) {
			float t = triplanar_texture(TopTex, power_normal, triplanar_pos, TopTexScale).r;
			vec4 sw = v_surf / surf_w;
			float dw = v_dry / surf_w;
			// Dry grass: golden with greener patches (low-frequency texture read).
			float patch = smoothstep(0.35, 0.65, texture(WallTex, world_pos.xz * 0.004).r);
			vec3 dry = mix(DryColor.rgb, DryColor2.rgb, patch);
			// Forest: fir duff on north-facing slopes (-Z is north), dry grass
			// on the sunny side.
			float fir = smoothstep(-0.1, 0.35, -normalize(world_normal).z) * 0.8 + 0.2;
			vec3 forest = mix(dry, ForestColor.rgb, fir);
			vec3 tint = TopColor.rgb * sw.x + forest * sw.y + RockColor.rgb * sw.z + RiverColor.rgb * sw.w + dry * dw;
			top = vec3(t) * tint;
			// Grass impression (pasture, dry grass and the sunny side of
			// "forest" ground are grassy; 3D grass grows there too).
			float grassy = clamp(sw.x + dw + sw.y * (1.0 - fir), 0.0, 1.0);
			if (grassy > 0.001) {
				float gp = g_dry_patch(world_pos.xz, dry_patch_cover) * dry_amount;
				vec3 g_top = mix(top, dry_color.rgb * 0.55, gp);
				float g_far = smoothstep(grass_far_start, grass_far_end, distance(world_pos, CAMERA_POSITION_WORLD));
				vec3 g_col = mix(grass_far_color.rgb, dry_color.rgb * 0.85, gp);
				float streak = g_vnoise(vec2(world_pos.x * 0.9 + world_pos.z * 0.35, world_pos.z * 0.12 - world_pos.x * 0.05));
				g_col *= 1.0 + (streak - 0.5) * grass_streaks;
				g_top = mix(g_top, g_col, g_far * 0.85);
				top = mix(top, g_top, grassy);
			}
		}
		col += mix(wall, top, blend) * surf_w;
	}
	if (v_deep.x > 0.001) {
		// Deep earth: horizontal strata.
		float strata = 0.75 + 0.25 * sin(world_pos.y * 2.1 + tri1(WallTex, world_pos, 0.05) * 4.0);
		col += CrustColor.rgb * strata * (0.7 + 0.6 * tri1(WallTex, world_pos, 0.35)) * v_deep.x;
	}
	float beacon_glow = 0.0;
	if (v_deep.y + v_deep.z > 0.001) {
		for (int i = 0; i < beacon_count; i++) {
			float d = distance(world_pos, beacons[i].xyz);
			beacon_glow = max(beacon_glow, 1.0 - smoothstep(beacons[i].w * 0.4, beacons[i].w, d));
		}
	}
	if (v_deep.y > 0.001) {
		// Chitin: dark, wet, two-tone, faintly alive in the crevices.
		float n = tri1(WallTex, world_pos, 0.12);
		float n2 = tri1(TopTex, world_pos, 0.6);
		vec3 c = mix(ChitinColor.rgb, ChitinColor2.rgb, smoothstep(0.35, 0.75, n));
		c *= 0.7 + 0.6 * n2;
		col += c * v_deep.y;
		float crevice = 1.0 - clamp(abs(flatness) * 1.4, 0.0, 1.0);
		emit += mix(VeinColor2.rgb, VeinColor.rgb, n) * (chitin_glow * (1.0 + beacon_glow * 2.0)) * crevice * v_deep.y;
		rough = mix(rough, 0.35, v_deep.y);
		spec = mix(spec, 0.8, v_deep.y);
	}
	if (v_deep.z > 0.001) {
		// Crystal vein: emissive, slow pulse travelling along the vein.
		float n = tri1(WallTex, world_pos, 0.08);
		vec3 vc = mix(VeinColor.rgb, VeinColor2.rgb, smoothstep(0.3, 0.7, n));
		float pulse = 0.7 + 0.3 * sin(TIME * 1.3 + world_pos.x * 0.15 + world_pos.z * 0.11 + world_pos.y * 0.2);
		// Only the core of the (voxel-wide) vein band glows: thin bright lines.
		float core = smoothstep(0.45, 0.95, v_deep.z);
		col += vc * 0.2 * v_deep.z;
		emit += vc * vein_energy * pulse * (1.0 + beacon_glow * beacon_boost) * core;
		rough = mix(rough, 0.15, v_deep.z);
	}
	ALBEDO = col;
	EMISSION = emit;
	ROUGHNESS = rough;
	SPECULAR = spec;
	// Underground the sky's ambient light is mostly shut out: the caves stay
	// dark-ish apart from veins, fungus and lights - and brighten near relay
	// beacons. (AO only dims ambient, not the real lights.)
	float deep = 1.0 - smoothstep(-100.0, -62.0, world_pos.y);
	AO = mix(1.0, mix(ambient_underground, 1.0, beacon_glow), deep);
	AO_LIGHT_AFFECT = 0.0;
}

// The sun has no shadow underground (world.gd turns it off below -90), so
// without this it would light every upward-facing cave floor. Directional
// light fades out through the crust; omni/spot lights work as usual.
void light() {
	float k = 1.0;
	if (LIGHT_IS_DIRECTIONAL) {
		k = smoothstep(-100.0, -62.0, world_pos.y);
	}
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI * k;
	vec3 h = normalize(VIEW + LIGHT);
	float shininess = mix(4.0, 96.0, 1.0 - ROUGHNESS);
	SPECULAR_LIGHT += pow(clamp(dot(NORMAL, h), 0.0, 1.0), shininess) * ndl * ATTENUATION * LIGHT_COLOR
		* SPECULAR_AMOUNT * (1.0 - ROUGHNESS) * 0.5 * k;
}
