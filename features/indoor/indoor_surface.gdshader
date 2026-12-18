shader_type spatial;
// One shared, fully procedural material for every indoor structure (barn,
// house, silo). builder.gd bakes each building into one mesh and tells this
// shader what each box is made of:
//   COLOR  base colour (palette colour with a little per-box jitter)
//   UV     face coordinates in metres, u along the grain / the horizontal
//   UV2.x  material kind (see K_* below and builder.gd), UV2.y a per-box seed
//   TANGENT the u direction (used for corrugation bumps)
// The building root is at floor level, so model-space y is height above the
// floor: used for dirt and grime near the ground.

const int K_PLAIN = 0;
const int K_SIDING = 1;       // painted vertical barn boards
const int K_WOOD = 2;         // raw wood: beams, posts, furniture
const int K_PLANKS = 3;       // floor / deck / pallet boards
const int K_CONCRETE = 4;
const int K_STONE = 5;        // foundation blocks
const int K_METAL = 6;        // bare steel, galvanised duct
const int K_CORRUGATED = 7;   // ribbed sheet metal (roofs, silo)
const int K_HAY = 8;
const int K_CARDBOARD = 9;
const int K_RUST = 10;
const int K_PAINTED_METAL = 11;
const int K_BRICK = 12;
const int K_SHINGLE = 13;
const int K_PLASTER = 14;
const int K_CLAPBOARD = 15;   // horizontal lap siding
const int K_TILE = 16;
const int K_FABRIC = 17;
const int K_PAINTED_WOOD = 18; // trim, doors: painted, no board grooves

uniform float grime = 1.0;
// Breakable furniture (features/wanted/furniture.gd). A box drawn as part of
// piece p has UV2.y = p * 2 + 1 + seed * 0.98 (plain boxes: just the seed,
// 0..1). An interior with something broken draws with a copy of this
// material, furn_on set: furn_state[p] 0 whole, 0.5 battered, 1 gone.
uniform bool furn_on = false;
uniform float furn_state[256];

varying vec3 lp;
varying vec3 ln;
varying vec2 ks;
varying float dmg;

void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	float sd = UV2.y;
	dmg = 0.0;
	if (sd > 1.5) {
		float pc = floor((sd - 1.0) * 0.5);
		sd = clamp((sd - 1.0 - pc * 2.0) / 0.98, 0.0, 1.0);
		if (furn_on) {
			dmg = furn_state[clamp(int(pc + 0.5), 0, 255)];
			if (dmg > 0.75) {
				VERTEX = vec3(0.0);     // collapsed: the triangles vanish
			}
		}
	}
	ks = vec2(UV2.x, sd);
}

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s;
}

// Wood grain running along x: long streaks plus wavy growth rings.
float grain(vec2 p, float seed) {
	p += vec2(seed * 17.0, seed * 31.0);
	float warp = fbm(vec2(p.x * 0.35, p.y * 2.0)) * 2.2;
	float rings = fract(p.y * 9.0 + warp * 3.0);
	rings = smoothstep(0.0, 0.25, rings) * smoothstep(1.0, 0.55, rings);
	float streak = vnoise(vec2(p.x * 1.2, p.y * 70.0));
	float knot = smoothstep(0.82, 0.92, vnoise(p * vec2(1.4, 6.0)));
	return 0.80 + 0.12 * rings + 0.10 * streak - 0.25 * knot;
}

// Running-bond blocks: returns (mortar mask 0..1, block id).
vec2 bond(vec2 p, vec2 size, float joint) {
	float row = floor(p.y / size.y);
	float x = p.x / size.x + 0.5 * mod(row, 2.0);
	float col = floor(x);
	vec2 f = vec2(fract(x) * size.x, fract(p.y / size.y) * size.y);
	float m = smoothstep(0.0, joint, f.x) * smoothstep(size.x, size.x - joint, f.x)
		* smoothstep(0.0, joint, f.y) * smoothstep(size.y, size.y - joint, f.y);
	return vec2(m, hash12(vec2(col, row)));
}

void fragment() {
	int kind = int(ks.x + 0.5);
	float seed = ks.y;
	vec3 base = COLOR.rgb;
	vec3 n = normalize(ln);
	bool horiz = abs(n.y) > 0.6;
	// Horizontal coordinate within a vertical face, in model space.
	float hc = abs(n.x) > abs(n.z) ? lp.z : lp.x;
	vec2 uv = UV;
	float rough = 0.85;
	float metal = 0.0;
	float bump = 0.0;       // along TANGENT, for ribs
	float exterior_grime = 1.0;

	if (kind == K_SIDING) {
		float bw = 0.30;
		float bi = floor(hc / bw);
		float bf = fract(hc / bw);
		float board = hash11(bi * 1.37 + 11.0);
		float g = grain(vec2(lp.y * 0.9, hc * 0.12 + bi * 0.37), board);
		float groove = smoothstep(0.0, 0.05, bf) * smoothstep(1.0, 0.95, bf);
		// Paint worn off in patches, more of it low down and at board edges.
		float wear = fbm(vec2(hc * 1.3, lp.y * 0.7) + seed * 3.0);
		float peel = smoothstep(0.70, 0.76, wear + (1.0 - groove) * 0.08 + (1.0 - smoothstep(0.0, 1.5, lp.y)) * 0.08);
		vec3 paint = base * (0.84 + 0.22 * board) * mix(0.90, 1.05, g);
		vec3 bare = vec3(0.42, 0.30, 0.20) * g;
		base = mix(paint, bare, peel * 0.75);
		// Rain streaks running down from the top.
		float streak = vnoise(vec2(hc * 9.0, lp.y * 0.25 + seed));
		base *= 1.0 - 0.10 * smoothstep(0.55, 0.9, streak);
		base *= mix(0.45, 1.0, groove);
		rough = mix(0.75, 0.95, peel);
	} else if (kind == K_PAINTED_WOOD) {
		float g = grain(uv * vec2(1.0, 1.0), seed);
		float chip = smoothstep(0.66, 0.72, fbm(uv * 3.0 + seed * 9.0));
		base = mix(base * mix(0.95, 1.03, g), vec3(0.48, 0.42, 0.34) * g, chip * 0.8);
		rough = 0.7;
	} else if (kind == K_WOOD) {
		float g = grain(uv, seed);
		base *= g * (0.9 + 0.2 * seed);
		rough = 0.8;
	} else if (kind == K_PLANKS) {
		// Boards run along model x on horizontal faces, along u elsewhere.
		vec2 p = horiz ? lp.xz : uv;
		float w = 0.19;
		float pi = floor(p.y / w);
		float pf = fract(p.y / w);
		float off = hash11(pi * 3.1) * 3.0;
		float len = 2.4;
		float ji = floor((p.x + off) / len);
		float jf = fract((p.x + off) / len) * len;
		float board = hash12(vec2(pi, ji));
		float g = grain(vec2(p.x + off, pf * w + pi * 0.21), board);
		float gap = smoothstep(0.0, 0.035, pf) * smoothstep(1.0, 0.965, pf)
			* smoothstep(0.0, 0.012, jf) * smoothstep(len, len - 0.012, jf);
		base *= g * (0.80 + 0.32 * board) * mix(0.35, 1.0, gap);
		// Scuffed and darker where feet (and drones) go.
		base *= 1.0 - 0.12 * fbm(p * 0.7);
		rough = 0.75 + 0.15 * board;
	} else if (kind == K_CONCRETE) {
		vec2 p = horiz ? lp.xz : vec2(hc, lp.y);
		float speck = vnoise(p * 40.0 + seed * 50.0);
		float stain = fbm(p * 0.35 + seed * 4.0);
		float oil = smoothstep(0.62, 0.75, fbm(p * 0.6 + 21.0));
		base *= 0.9 + 0.12 * speck;
		base *= 1.0 - 0.22 * smoothstep(0.45, 0.8, stain);
		base = mix(base, base * vec3(0.35, 0.33, 0.30), oil * 0.55 * float(horiz));
		if (horiz) {
			// Saw-cut joints every 4 m, and loose straw.
			vec2 j = abs(fract(p / 4.0 + 0.5) - 0.5) * 4.0;
			base *= mix(0.55, 1.0, smoothstep(0.0, 0.02, min(j.x, j.y)));
			vec2 sp = p * 6.0;
			float straw = smoothstep(0.93, 0.97, vnoise(vec2(sp.x * 0.35 + sp.y * 0.9, sp.y * 4.0 - sp.x)))
				* smoothstep(0.5, 0.7, fbm(p * 0.5 + 5.0));
			base = mix(base, vec3(0.80, 0.68, 0.36), straw * 0.8);
		}
		rough = 0.9;
	} else if (kind == K_STONE) {
		vec2 p = horiz ? lp.xz : vec2(hc, lp.y);
		vec2 b = bond(p, vec2(0.62, 0.32), 0.025);
		float rock = fbm(p * 5.0 + b.y * 9.0);
		base *= (0.78 + 0.3 * b.y) * (0.8 + 0.35 * rock);
		base = mix(base * 0.45, base, b.x);
		// Moss / damp near the ground line.
		float damp = 1.0 - smoothstep(-0.6, 0.0, lp.y);
		base = mix(base, base * vec3(0.55, 0.65, 0.45), damp * 0.4 * fbm(p * 2.0));
		rough = 0.95;
	} else if (kind == K_METAL) {
		float brush = vnoise(vec2(uv.x * 3.0, uv.y * 90.0) + seed * 40.0);
		float smudge = fbm(uv * 1.5 + seed * 7.0);
		base *= 0.88 + 0.12 * brush - 0.15 * smoothstep(0.5, 0.8, smudge);
		metal = 0.35;
		rough = 0.5 + 0.2 * smudge;
		exterior_grime = 0.5;
	} else if (kind == K_CORRUGATED) {
		float ph = uv.x * 6.2831853 / 0.152;
		// Fade the ribs out where they get smaller than a pixel (no shimmer).
		float aa = clamp(1.5 - fwidth(ph) * 0.6, 0.0, 1.0);
		bump = cos(ph) * 0.14 * aa;
		float rib = 0.5 + 0.5 * sin(ph) * aa;
		float streak = vnoise(vec2(uv.x * 2.5, uv.y * 0.35 + seed * 5.0));
		float rust = smoothstep(0.62, 0.8, fbm(uv * vec2(0.8, 0.5) + seed * 3.0));
		base *= 0.86 + 0.16 * rib;
		base *= 1.0 - 0.14 * smoothstep(0.5, 0.9, streak);
		base = mix(base, vec3(0.45, 0.25, 0.13), rust * 0.6);
		metal = mix(0.25, 0.05, rust);
		rough = mix(0.6, 0.9, rust);
		exterior_grime = 0.6;
	} else if (kind == K_HAY) {
		vec2 p = uv * 1.0 + seed * 13.0;
		float s1 = vnoise(vec2(p.x * 3.0 + p.y * 0.6, p.y * 45.0));
		float s2 = vnoise(vec2(p.x * 40.0, p.y * 3.0 - p.x * 0.8) + 7.0);
		float clump = fbm(p * 4.0);
		base *= 0.70 + 0.28 * s1 + 0.18 * s2;
		base = mix(base, base * vec3(0.85, 0.95, 0.6), smoothstep(0.55, 0.75, clump) * 0.5);
		// Baling twine.
		float tw = abs(fract(uv.x / 0.42 + 0.25) - 0.5) * 0.42;
		base = mix(base, vec3(0.62, 0.33, 0.18), (1.0 - smoothstep(0.006, 0.012, tw)) * 0.7);
		rough = 1.0;
	} else if (kind == K_CARDBOARD) {
		float flute = 0.5 + 0.5 * sin(uv.y * 6.2831853 / 0.008);
		float stain = fbm(uv * 2.5 + seed * 6.0);
		float tape = 1.0 - smoothstep(0.03, 0.035, abs(fract(uv.x * 0.9 + seed) - 0.5) * 1.111);
		base *= 0.92 + 0.04 * flute - 0.18 * smoothstep(0.55, 0.85, stain);
		base = mix(base, base * vec3(1.12, 1.08, 0.95), tape * 0.6 * float(!horiz));
		rough = 0.9;
	} else if (kind == K_RUST) {
		float f = fbm(uv * 3.0 + seed * 5.0);
		float pit = vnoise(uv * 35.0);
		base *= 0.7 + 0.5 * f;
		base = mix(base, vec3(0.30, 0.14, 0.07), smoothstep(0.6, 0.85, pit) * 0.5);
		rough = 0.95;
		metal = 0.15;
	} else if (kind == K_PAINTED_METAL) {
		float chip = smoothstep(0.72, 0.76, fbm(uv * 4.0 + seed * 9.0));
		float scuff = vnoise(vec2(uv.x * 2.0, uv.y * 25.0));
		base *= 0.93 + 0.08 * scuff;
		base = mix(base, vec3(0.42, 0.43, 0.44), chip * 0.8);
		rough = mix(0.5, 0.4, chip);
		metal = chip * 0.6;
	} else if (kind == K_BRICK) {
		vec2 p = horiz ? lp.xz : vec2(hc, lp.y);
		vec2 b = bond(p, vec2(0.215, 0.075), 0.012);
		base *= (0.75 + 0.4 * b.y) * (0.9 + 0.2 * vnoise(p * 30.0));
		base = mix(vec3(0.62, 0.6, 0.55), base, b.x);
		rough = 0.95;
	} else if (kind == K_SHINGLE) {
		float row_h = 0.24;
		float r = floor(uv.y / row_h);
		float rf = fract(uv.y / row_h);
		float x = uv.x / 0.34 + hash11(r) * 0.5;
		float tab = hash12(vec2(floor(x), r));
		float edge = smoothstep(0.0, 0.03, fract(x)) * smoothstep(1.0, 0.97, fract(x));
		base *= (0.78 + 0.3 * tab) * mix(0.55, 1.0, smoothstep(0.0, 0.25, rf)) * mix(0.6, 1.0, edge);
		base *= 0.9 + 0.15 * vnoise(uv * 50.0);
		rough = 0.95;
		exterior_grime = 0.5;
	} else if (kind == K_PLASTER) {
		base *= 0.95 + 0.06 * fbm(vec2(hc, lp.y) * 3.0 + seed);
		rough = 0.9;
		exterior_grime = 0.35;
	} else if (kind == K_CLAPBOARD) {
		float lap = 0.2;
		float li = floor(lp.y / lap);
		float lf = fract(lp.y / lap);
		float board = hash11(li * 2.3);
		float g = grain(vec2(hc * 0.5, lf * 0.05 + li * 0.3), board);
		base *= (0.92 + 0.1 * board) * mix(0.97, 1.02, g);
		base *= mix(0.62, 1.0, smoothstep(0.0, 0.18, lf));  // shadow under each lap
		float peel = smoothstep(0.68, 0.74, fbm(vec2(hc, lp.y) * 1.2 + 4.0));
		base = mix(base, vec3(0.55, 0.5, 0.43) * g, peel * 0.6);
		rough = 0.8;
	} else if (kind == K_TILE) {
		vec2 p = horiz ? lp.xz : vec2(hc, lp.y);
		vec2 f = abs(fract(p / 0.3 + 0.5) - 0.5) * 0.3;
		float grout = smoothstep(0.0, 0.006, min(f.x, f.y));
		float t = hash12(floor(p / 0.3));
		base = mix(vec3(0.55, 0.53, 0.5), base * (0.93 + 0.1 * t), grout);
		rough = mix(0.9, 0.25, grout);
		exterior_grime = 0.3;
	} else if (kind == K_FABRIC) {
		float weave = 0.5 + 0.25 * (sin(uv.x * 900.0) + sin(uv.y * 900.0));
		base *= 0.88 + 0.12 * weave + 0.1 * (fbm(uv * 3.0 + seed) - 0.5);
		rough = 1.0;
		exterior_grime = 0.3;
	} else {
		base *= 0.95 + 0.08 * (fbm(uv * 2.0 + seed * 5.0) - 0.5);
	}

	// Dirt and grime creeping up from the ground / floor.
	float low = 1.0 - smoothstep(0.0, 1.1, lp.y);
	if (!horiz || n.y < 0.0) {
		float d = low * (0.55 + 0.45 * fbm(vec2(hc * 1.7, lp.y * 3.0) + 2.0)) * grime * exterior_grime;
		base = mix(base, base * vec3(0.52, 0.45, 0.36), d * 0.75);
	}

	if (dmg > 0.25) {
		// Battered furniture: darker, dusty, gouged and splintered in places.
		vec2 sp = horiz ? lp.xz : vec2(hc, lp.y);
		float gouge = smoothstep(0.8, 0.86, vnoise(sp * vec2(48.0, 10.0) + seed * 9.0));
		float holes = smoothstep(0.88, 0.92, vnoise(sp * 20.0 + 3.0 + seed * 5.0));
		base *= 0.8 - 0.12 * fbm(sp * 3.0 + seed);
		base = mix(base, vec3(0.8, 0.72, 0.58), gouge * 0.6);
		base = mix(base, vec3(0.08, 0.07, 0.06), holes * 0.85);
		rough = 1.0;
	}

	ALBEDO = base;
	ROUGHNESS = rough;
	METALLIC = metal;
	if (bump != 0.0) {
		NORMAL = normalize(NORMAL + TANGENT * bump);
	}
}
