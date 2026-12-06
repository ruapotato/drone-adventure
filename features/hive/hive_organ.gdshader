// Pulsing alien organ: hive nodes, the Heart, pods. Wet dark skin with a
// glowing core showing through (fresnel + pulse). GPU-only animation.
shader_type spatial;
render_mode cull_back;

uniform vec4 skin : source_color = vec4(0.18, 0.05, 0.16, 1.0);
uniform vec4 glow : source_color = vec4(1.0, 0.25, 0.8, 1.0);
uniform float energy = 2.0;
uniform float pulse_speed = 2.2;
// 0..1: hurt flash (set from script).
uniform float hurt = 0.0;
// 0 = dead husk.
uniform float alive = 1.0;
uniform float wobble = 0.06;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
	float p = sin(TIME * pulse_speed + VERTEX.y * 3.0) * 0.5 + 0.5;
	VERTEX += NORMAL * p * wobble * alive;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float pulse = 0.55 + 0.45 * sin(TIME * pulse_speed + lp.y * 3.0);
	float veins = smoothstep(0.75, 1.0, sin(lp.x * 9.0 + sin(lp.y * 7.0) * 2.0) * sin(lp.z * 8.0 + lp.y * 4.0) * 0.5 + 0.5);
	ALBEDO = skin.rgb;
	ROUGHNESS = 0.25;
	SPECULAR = 0.7;
	vec3 e = glow.rgb * energy * (0.35 * pulse + 0.9 * fres * pulse + veins * 0.8) * alive;
	e += vec3(1.0, 0.9, 0.8) * hurt * 4.0;
	EMISSION = e;
}
