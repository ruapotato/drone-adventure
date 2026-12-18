// The "glow" surface of an interior with broken furniture (features/wanted/
// furniture.gd): what builder.gd's unshaded vertex-colour material draws,
// with the broken pieces' boxes collapsed (see indoor_surface.gdshader).
shader_type spatial;
render_mode unshaded;

uniform float furn_state[256];

void vertex() {
	if (UV2.y > 1.5) {
		int pc = clamp(int(floor((UV2.y - 1.0) * 0.5) + 0.5), 0, 255);
		if (furn_state[pc] > 0.75) {
			VERTEX = vec3(0.0);
		}
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
