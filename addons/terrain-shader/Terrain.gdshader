shader_type spatial;

// Varyings
varying float flatness;
varying vec3 power_normal;
varying vec3 object_normal;
varying vec3 world_normal;
varying vec3 triplanar_pos;
varying vec3 v_world_pos;

uniform float WallTexScale;
uniform sampler2D WallTex;
uniform vec4 WallColor : source_color;
uniform float TopTexScale;
uniform sampler2D TopTex;
uniform vec4 TopColor : source_color;
uniform vec4 BlendValues = vec4(3,-2,0,1);

// --- Grass impression on the top surface (features/grass) ----------------
// Beyond the range of the 3D grass the top colour shifts towards the average
// colour of a grass field, and shows the same golden dry patches as the grass
// (dry_patch() below must match features/grass/grass.gdshader). The grass
// driver copies dry_color / dry_amount / dry_patch_cover from the grass
// material at startup, so tweak them there.
uniform vec4 grass_far_color : source_color = vec4(0.30, 0.50, 0.15, 1.0);
uniform vec4 dry_color : source_color = vec4(0.80, 0.68, 0.36, 1.0);
uniform float dry_amount : hint_range(0.0, 1.0) = 0.45;
uniform float dry_patch_cover : hint_range(0.0, 1.0) = 0.35;
uniform float grass_far_start = 20.0;
uniform float grass_far_end = 110.0;
uniform float grass_streaks : hint_range(0.0, 1.0) = 0.25;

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

float dry_patch(vec2 xz, float cover) {
	float n = g_vnoise(xz * 0.06) * 0.7 + g_vnoise(xz * 0.23) * 0.3;
	float th = mix(0.95, 0.3, cover);
	return smoothstep(th - 0.22, th + 0.22, n);
}

vec2 hash( vec2 p )
{
	return fract( sin( p * mat2( vec2( 127.1, 311.7 ), vec2( 269.5, 183.3 ) ) ) * 43758.5453 );
}

void vertex(){
	VERTEX = get_transvoxel_position(VERTEX, CUSTOM0);
	object_normal = NORMAL;
	world_normal = vec3(0.0,1.0,0.0);
	flatness = dot(object_normal,world_normal);
	power_normal = normalize(pow(abs(object_normal),vec3(10.0,10.0,10.0)));
	triplanar_pos = VERTEX*vec3(1.0,-1.0,1.0);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec4 stochastic_sample(sampler2D tex, vec2 uv){
	vec2 skewV = mat2(vec2(1.0,1.0),vec2(-0.57735027 , 1.15470054))*uv * 3.464;
	
	vec2 vxID = floor(skewV);
	vec2 fracV = fract(skewV);
	vec3 barry = vec3(fracV.x,fracV.y,1.0-fracV.x-fracV.y);
	
	mat4 bw_vx = barry.z>0.0?
		mat4(vec4(vxID,0.0,0.0),vec4((vxID+vec2(0.0,1.0)),0.0,0.0),vec4(vxID+vec2(1.0,0.0),0,0),vec4(barry.zyx,0)):
		mat4(vec4(vxID+vec2(1.0,1.0),0.0,0.0),vec4((vxID+vec2(1.0,0.0)),0.0,0.0),vec4(vxID+vec2(0.0,1.0),0,0),vec4(-barry.z,1.0-barry.y,1.0-barry.x,0));
		
	vec2 ddx = dFdx(uv);
	vec2 ddy = dFdy(uv);
	
	return (textureGrad(tex,uv+hash(bw_vx[0].xy),ddx,ddy)*bw_vx[3].x) +
	(textureGrad(tex,uv+hash(bw_vx[1].xy),ddx,ddy)*bw_vx[3].y) +
	(textureGrad(tex,uv+hash(bw_vx[2].xy),ddx,ddy)*bw_vx[3].z)
	;
	
}

// Each stochastic sample is 3 texture reads, so a full triplanar lookup was
// 9 reads per texture. The weights are normal^10, which is almost always
// dominated by one axis, so skip the projections that barely contribute
// (and renormalise) - typically 3 reads instead of 9.
const float TRIPLANAR_SKIP = 0.02;
vec4 triplanar_texture(sampler2D p_sampler, vec3 p_weights, vec3 p_triplanar_pos, float uv_scale) {
	vec3 w = p_weights * step(vec3(TRIPLANAR_SKIP), p_weights);
	w /= max(w.x + w.y + w.z, 0.0001);
	vec4 samp = vec4(0.0);
	if (w.z > 0.0) { samp += stochastic_sample(p_sampler, p_triplanar_pos.xy*vec2(uv_scale,uv_scale)) * w.z; }
	if (w.y > 0.0) { samp += stochastic_sample(p_sampler, p_triplanar_pos.xz*vec2(uv_scale,uv_scale)) * w.y; }
	if (w.x > 0.0) { samp += stochastic_sample(p_sampler, p_triplanar_pos.zy * vec2(-1.0,1.0)*vec2(uv_scale,uv_scale)) * w.x; }
	return samp;
}


void fragment() {
	// Dithered cross-fade between LOD levels instead of a hard pop.
	float fade_h = lod_fade_hash(FRAGCOORD.xy);
	if (u_lod_fade.y > 0.5) {
		if (u_lod_fade.x < fade_h) { discard; }
	} else {
		if (u_lod_fade.x > fade_h) { discard; }
	}
	// Only sample the textures this pixel actually shows.
	float blend = clamp((flatness*BlendValues.x)+BlendValues.y,BlendValues.z,BlendValues.w);
	vec3 wall = vec3(0.0);
	vec3 top = vec3(0.0);
	if (blend < 0.999) {
		wall = triplanar_texture(WallTex, power_normal, triplanar_pos, WallTexScale).rgb * WallColor.rgb;
	}
	if (blend > 0.001) {
		top = triplanar_texture(TopTex, power_normal, triplanar_pos, TopTexScale).rgb * TopColor.rgb;
		// Grass impression: golden patches everywhere (under the 3D grass the
		// blade roots blend into this), and the far field takes on the
		// average colour of the grass blades with faint mowing-like streaks.
		vec2 xz = v_world_pos.xz;
		float patch = dry_patch(xz, dry_patch_cover) * dry_amount;
		top = mix(top, dry_color.rgb * 0.55, patch);
		float dist = distance(v_world_pos, CAMERA_POSITION_WORLD);
		float far = smoothstep(grass_far_start, grass_far_end, dist);
		vec3 grass_far = mix(grass_far_color.rgb, dry_color.rgb * 0.85, patch);
		float streak = g_vnoise(vec2(xz.x * 0.9 + xz.y * 0.35, xz.y * 0.12 - xz.x * 0.05));
		grass_far *= 1.0 + (streak - 0.5) * grass_streaks;
		top = mix(top, grass_far, far * 0.85);
	}
	ALBEDO = mix(wall,top,blend);
}




