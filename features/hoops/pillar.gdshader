shader_type spatial;
// Light pillar over an idle trail's first hoop: additive, fades out towards
// the top, faint up close so it doesn't blind, and widened with distance so
// it stays a few pixels wide (and findable) out to ~500 m.
render_mode unshaded, cull_disabled, shadows_disabled, blend_add, depth_draw_never;

uniform vec4 color : source_color = vec4(0.3, 1.0, 0.6, 1.0);

varying float dist;

void vertex() {
	vec3 origin_view = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	dist = length(origin_view);
	VERTEX.xz *= max(1.0, dist / 90.0);
}

void fragment() {
	float up = 1.0 - UV.y;                       // 0 at the bottom, 1 at the top
	float fade = (1.0 - up) * (1.0 - up);
	float near_fade = smoothstep(8.0, 60.0, dist);
	float far_fade = 1.0 - smoothstep(440.0, 520.0, dist);
	float edge = abs(dot(normalize(NORMAL), normalize(-VERTEX)));  // softer at the silhouette
	float shimmer = 0.85 + 0.15 * sin(TIME * 2.0 + UV.y * 12.0);
	float far_boost = 1.0 + smoothstep(60.0, 300.0, dist);
	ALBEDO = color.rgb * 1.6 * far_boost * fade * near_fade * far_fade * edge * shimmer;
}
