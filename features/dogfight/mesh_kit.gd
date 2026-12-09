extends RefCounted
## A tiny mesh builder: boxes, tubes, rings and balls with a colour per
## vertex, collected into a few surfaces ("matte", "glow", "clear") so a
## whole gym is three draw calls. build() returns one ArrayMesh.

const LAYER := 1 << 11            # render layer 12: only the arena's own lights reach it

var kind := 0.0                # the surface kind given to what is added next (K_*)
var param := 0.0               # a number for that kind's shader (K_PAPER, K_BOOKS: the height of the floor the wall stands on)
var _v := {}
var _n := {}
var _c := {}
var _u := {}

static var _mats := {}
static var _pool_tex: Texture3D = null     # a venue's baked light pools (set_pools)
static var _pool_org := Vector3.ZERO
static var _pool_inv := Vector3.ONE
static var _blacklight := 0.0              # a venue under UV tubes (set_blacklight)


## Shared materials. matte: lit, colour from the vertices. glow: unshaded and
## emissive (neon, lamps, LEDs). clear: see-through (bubbles, nets).
## Surface kinds for the "matte" material (set kit.kind before adding
## geometry): one shared shader paints each kind procedurally from the
## mesh-space position, so the whole gym is still one surface.
const K_PAINT := 0.0        # plain painted surface
const K_FLOOR := 1.0        # varnished maple strips (and the lamps mirrored in the varnish)
const K_BLOCK := 2.0        # painted cinder block
const K_WOOD := 3.0         # plank wood (bleacher seats, the vaulting horse)
const K_VINYL := 4.0        # gym mats, wall pads: sheen and stitched seams
const K_CARD := 5.0         # cardboard
const K_FOAM := 6.0         # foam blocks, pool noodles
const K_FABRIC := 7.0       # banners, the parachute, bunting
const K_STEEL := 8.0        # brushed steel
const K_TILE := 9.0         # acoustic ceiling tiles
const K_BRICK := 10.0       # brick (the doors in the world)
const K_RIBBED := 11.0      # corrugated roller door
const K_LED := 12.0         # the scoreboard's dot matrix
const K_CHECK := 13.0       # chequered hazard tape
const K_GLOSS := 14.0       # paint on the varnished floor (court lines, the logo)
const K_NET := 15.0         # netting ("net" material only: alpha-tested)
const K_PAPER := 16.0       # wallpaper over dark wood panelling (param: the floor's height)
const K_TILES := 17.0       # polished chequered floor tiles
const K_BOOKS := 18.0       # shelves full of book spines (param: the floor's height)
const K_STONE := 19.0       # rough stone blocks (cellars, chimneys)
const K_RUG := 20.0         # a patterned carpet
const K_BOARDS := 21.0      # old, wide, dark floorboards
const K_NEON := 23.0        # matte black with splatters and drips of UV paint that glow (param: how much paint, 0..1)
const K_NEONFLOOR := 24.0   # black rubber floor with a faintly glowing 2 m grid and the odd splat
const K_COFFER := 22.0      # a coffered ceiling: dark beams on a 2 m grid, stained plaster panels between

const SHADER := """
shader_type spatial;
render_mode CULLMODE;
uniform float lamp = 1.0;
uniform float blacklight = 0.0;
uniform float fleck = 1.0;
uniform float pool_on = 0.0;
uniform vec3 pool_org = vec3(0.0);
uniform vec3 pool_inv = vec3(1.0);
uniform sampler3D pool_tex : filter_linear, repeat_disable;
varying vec3 wp;
varying vec3 wn;
varying vec3 lp;
varying vec3 ln;
varying float kind;
varying float prm;
void vertex() {
	lp = VERTEX;
	ln = NORMAL;
	kind = UV.x;
	prm = UV.y;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// A blob of fluorescent paint (rgb, and how much of it) somewhere in each 1.3 m cell, with a drip on walls.
vec4 splat(vec2 uv, float amount, float wall) {
	vec2 g = uv / 1.3;
	vec2 id = floor(g);
	vec2 f = fract(g);
	float h1 = hash(id);
	if (h1 > amount) {
		return vec4(0.0);
	}
	vec2 c = vec2(hash(id + 3.1), hash(id + 7.7)) * 0.5 + 0.25;
	float r = 0.07 + 0.17 * hash(id + 1.3);
	vec2 dd = f - c;
	r *= 0.72 + 0.4 * vnoise(vec2(atan(dd.y, dd.x) * 2.6, h1 * 40.0));
	float m = 1.0 - smoothstep(r * 0.86, r, length(dd));
	float len = 0.45 * hash(id + 9.0);
	float drip = (1.0 - smoothstep(0.008, 0.016, abs(dd.x - 0.04))) * step(dd.y, 0.0) * step(-len, dd.y) * wall;
	m = max(m, drip);
	float dots = 1.0 - smoothstep(0.012, 0.02, length(fract(g * 5.0 + h1) - 0.5) + 0.42 * step(0.12, vnoise(g * 5.0 + 3.0)) + step(r * 2.4, length(dd)));
	m = max(m, dots);
	vec3 pc = 0.5 + 0.5 * cos(6.2831 * (hash(id + 5.5) + vec3(0.0, 0.33, 0.67)));
	return vec4(pc * pc * 1.5, m);
}
// Years of overspray on a floor: one size of fleck (cells of `s` metres, `density` of them holding a fleck, some drawn out into drips).
vec3 fleck1(vec2 uv, float s, float density) {
	vec2 g = uv / s;
	vec2 id = floor(g);
	if (hash(id + s * 91.0) > density) {
		return vec3(0.0);
	}
	vec2 dd = fract(g) - 0.5 - (vec2(hash(id + 1.7), hash(id + 5.3)) - 0.5) * 0.6;
	float st = hash(id + 4.4);
	dd = mix(dd, vec2(dd.x * 3.0, dd.y * 0.8), step(0.7, st));
	float r = 0.1 + 0.3 * hash(id + 9.1);
	vec3 pc = 0.5 + 0.5 * cos(6.2831 * (hash(id + 2.2) + vec3(0.0, 0.33, 0.67)));
	return pc * pc * (1.0 - smoothstep(r * 0.65, r, length(dd)));
}
// Three sizes, mostly tiny; the tiny ones are only drawn close to (they would shimmer far off).
vec3 flecks(vec2 uv, float dist) {
	float close = 1.0 - smoothstep(5.0, 14.0, dist);
	float mid = 1.0 - smoothstep(14.0, 34.0, dist);
	return fleck1(uv, 0.055, 0.3) * close + fleck1(uv + 3.3, 0.14, 0.16) * mid + fleck1(uv + 7.7, 0.4, 0.07) * 0.8;
}
float edge(float x, float w) {
	float e = min(fract(x), 1.0 - fract(x));
	return 1.0 - smoothstep(0.0, w, e);
}
void fragment() {
	vec3 col = pow(COLOR.rgb, vec3(2.2));
	vec3 an = abs(ln);
	vec2 uv = an.y > 0.6 ? lp.xz : (an.x > an.z ? lp.zy : lp.xy);
	float rough = 0.85;
	float spec = 0.3;
	float metal = 0.0;
	vec3 glow = vec3(0.0);
	float dist = length(VERTEX);
	float fine = 1.0 - smoothstep(10.0, 28.0, dist);      // fine detail fades with distance (no shimmer)
	int k = int(kind + 0.5);
	if (k == 1 || k == 14) {
		if (k == 1) {
			float pz = uv.y / 0.11;
			float id = floor(pz);
			float px = uv.x / 1.7 + hash(vec2(id, 3.0));
			float tone = 0.9 + 0.2 * hash(vec2(id, floor(px)));
			float grain = vnoise(vec2(uv.x * 2.5, uv.y * 55.0));
			col *= mix(1.0, tone - 0.07 * grain, 0.35 + 0.65 * fine);
			float seam = max(edge(pz, 0.06), edge(px, 0.004));
			col *= 1.0 - 0.3 * seam * fine;
		}
		rough = 0.2;
		spec = 0.6;
		// The ceiling lamps, mirrored in the varnish.
		vec3 vw = (INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz;
		vec3 r = reflect(-vw, vec3(0.0, 1.0, 0.0));
		if (r.y > 0.02) {
			vec3 hit = lp + r * ((10.5 - lp.y) / r.y);
			float dx = abs(mod(hit.x + 17.5, 5.0) - 2.5);
			float dz = min(abs(hit.z), min(abs(hit.z - 7.0), abs(hit.z + 7.0)));
			float m = (1.0 - smoothstep(0.3, 0.75, dx)) * (1.0 - smoothstep(0.7, 1.3, dz)) * step(abs(hit.x), 18.0);
			float fres = 0.12 + 0.5 * pow(1.0 - clamp(vw.y, 0.0, 1.0), 3.0);
			glow = vec3(1.0, 0.96, 0.86) * m * fres * 0.55 * lamp;
		}
	} else if (k == 2) {
		float row = floor(uv.y / 0.2);
		float x = uv.x / 0.4 + 0.5 * mod(row, 2.0);
		float mortar = max(edge(x, 0.03), edge(uv.y / 0.2, 0.05));
		col *= 0.95 + 0.08 * hash(vec2(floor(x), row));
		col *= 1.0 - 0.16 * mortar * fine;
		col *= 0.96 + 0.06 * vnoise(uv * 38.0) * fine;
		float scuff = smoothstep(0.62, 0.8, vnoise(uv * vec2(1.3, 5.0) + 7.0)) * (1.0 - smoothstep(0.2, 1.6, lp.y));
		col *= 1.0 - 0.18 * scuff;
		rough = 0.8;
	} else if (k == 3) {
		float g = vnoise(vec2(uv.x * 1.8, uv.y * 38.0));
		col *= 0.88 + 0.18 * g;
		col *= 1.0 - 0.3 * edge(uv.y / 0.28, 0.03) * fine;
		rough = 0.55;
		spec = 0.4;
	} else if (k == 4) {
		col *= 0.95 + 0.06 * vnoise(uv * 9.0);
		float st = edge(uv.x / 0.61, 0.012);
		float dash = step(0.5, fract(uv.y * 28.0));
		col *= 1.0 - 0.35 * st * fine * (0.4 + 0.6 * dash);
		rough = 0.38;
		spec = 0.55;
	} else if (k == 5) {
		col *= 0.9 + 0.14 * vnoise(uv * vec2(3.0, 26.0));
		col *= 1.0 - 0.07 * (0.5 + 0.5 * sin(uv.y * 190.0)) * fine * step(an.y, 0.6);
		col *= 1.0 - 0.3 * edge(uv.y, 0.012) * fine * step(an.y, 0.6);
		rough = 0.95;
	} else if (k == 6) {
		col *= 0.88 + 0.16 * vnoise(uv * 60.0) * fine + 0.06 * vnoise(uv * 7.0);
		rough = 0.97;
		spec = 0.1;
	} else if (k == 7) {
		col *= 0.93 + 0.07 * sin(uv.x * 260.0) * sin(uv.y * 260.0) * fine;
		col *= 0.95 + 0.07 * vnoise(uv * 3.0);
		rough = 0.9;
	} else if (k == 8) {
		col *= 0.88 + 0.16 * vnoise(vec2(uv.x * 60.0, uv.y * 4.0));
		rough = 0.42;
		metal = 0.55;
		spec = 0.6;
	} else if (k == 9) {
		vec2 t = uv / 1.2;
		float grid = max(edge(t.x, 0.015), edge(t.y, 0.015));
		col *= 0.9 + 0.12 * hash(floor(t));
		col *= 1.0 - 0.45 * grid;
		vec2 dots = fract(uv * 16.0) - 0.5;
		col *= 1.0 - 0.3 * (1.0 - smoothstep(0.12, 0.2, length(dots))) * fine;
		rough = 0.95;
	} else if (k == 10) {
		float row = floor(uv.y / 0.075);
		float x = uv.x / 0.22 + 0.5 * mod(row, 2.0);
		float mortar = max(edge(x, 0.045), edge(uv.y / 0.075, 0.13));
		col *= 0.82 + 0.3 * hash(vec2(floor(x), row));
		col = mix(col, vec3(0.55, 0.53, 0.5), mortar * 0.75);
		col *= 0.93 + 0.1 * vnoise(uv * 50.0);
		rough = 0.9;
	} else if (k == 11) {
		float rib = 0.5 + 0.5 * sin(uv.y * 105.0);
		col *= 0.7 + 0.38 * rib;
		rough = 0.4;
		metal = 0.5;
		spec = 0.6;
	} else if (k == 12) {
		vec2 dd = fract(uv * 14.0) - 0.5;
		float dot_ = 1.0 - smoothstep(0.18, 0.3, length(dd));
		col = vec3(0.012);
		glow = vec3(0.55, 0.16, 0.05) * dot_ * 0.16 * fine;
		rough = 0.5;
	} else if (k == 13) {
		float c = mod(floor(uv.x / 0.12) + floor(uv.y / 0.12), 2.0);
		col = mix(vec3(0.02), col, c);
		rough = 0.5;
	} else if (k == 16) {
		float hgt = lp.y - prm;
		if (hgt < 1.1 && an.y < 0.6) {
			col = mix(col * 0.3, vec3(0.1, 0.05, 0.025), 0.6);
			vec2 f = vec2(fract(uv.x / 0.9), hgt / 1.1);
			float inset = smoothstep(0.06, 0.1, f.x) * smoothstep(0.06, 0.1, 1.0 - f.x) * smoothstep(0.1, 0.16, f.y) * smoothstep(0.1, 0.16, 1.0 - f.y);
			col *= 0.75 + 0.4 * mix(1.0, inset, fine);
			col *= 0.88 + 0.2 * vnoise(vec2(uv.x * 3.0, uv.y * 30.0));
			col *= 1.0 + 0.7 * step(1.03, hgt);
			rough = 0.5;
			spec = 0.45;
		} else {
			float sx = uv.x / 0.5;
			col *= 0.9 + 0.14 * step(0.5, fract(sx));
			vec2 d = vec2(fract(sx * 2.0) - 0.5, fract(uv.y / 0.5 + 0.5 * floor(sx * 2.0)) - 0.5);
			float motif = 1.0 - smoothstep(0.14, 0.22, abs(d.x) + abs(d.y));
			col *= 1.0 + 0.3 * motif * fine;
			col *= 0.74 + 0.32 * vnoise(uv * 0.9);
			col *= 1.0 - 0.3 * smoothstep(0.5, 0.85, vnoise(vec2(uv.x * 3.0, uv.y * 0.4) + 11.0));
			rough = 0.92;
		}
	} else if (k == 17) {
		vec2 t = uv / 1.0;
		float c = mod(floor(t.x) + floor(t.y), 2.0);
		col = mix(col * 0.16, col, c);
		col *= 0.9 + 0.12 * vnoise(uv * 3.0);
		col *= 1.0 - 0.45 * max(edge(t.x, 0.015), edge(t.y, 0.015)) * fine;
		rough = 0.45;
		spec = 0.4;
	} else if (k == 18) {
		if (an.y > 0.6) {
			col *= 0.85 + 0.15 * vnoise(vec2(uv.x * 2.0, uv.y * 30.0));
		} else {
			float sh = (lp.y - prm) / 0.5;
			float row = floor(sh);
			float fy = fract(sh);
			float bx = uv.x / 0.085 + hash(vec2(row, 1.0)) * 7.0;
			float id = floor(bx);
			float w = hash(vec2(id, row));
			vec3 spine = 0.5 + 0.5 * cos(6.2831 * (w + vec3(0.0, 0.33, 0.67)));
			spine = mix(spine * spine, vec3(0.2, 0.08, 0.03), 0.72) * (0.4 + 0.6 * hash(vec2(id, row + 9.0)));
			float top = 0.12 + (0.62 + 0.24 * hash(vec2(id + 3.0, row)));
			float band = step(0.72, fract(fy * 5.0 + w)) * step(0.5, hash(vec2(id, 5.0)));
			spine = mix(spine, vec3(0.75, 0.6, 0.25), band * 0.5 * fine);
			vec3 c2 = fy < 0.12 ? col : (fy < top ? spine : vec3(0.012));
			c2 *= 1.0 - 0.6 * edge(bx, 0.07) * fine * step(0.12, fy);
			col = mix(mix(col * 0.5, spine, 0.5), c2, 0.25 + 0.75 * fine);
			rough = 0.7;
		}
	} else if (k == 19) {
		float row = floor(uv.y / 0.45);
		float x = uv.x / 0.9 + 0.5 * mod(row, 2.0);
		float mortar = max(edge(x, 0.02), edge(uv.y / 0.45, 0.04));
		col *= 0.8 + 0.32 * hash(vec2(floor(x), row));
		col *= 0.88 + 0.2 * vnoise(uv * 9.0);
		col *= 1.0 - 0.4 * mortar * fine;
		rough = 0.96;
		spec = 0.15;
	} else if (k == 20) {
		col *= 0.92 + 0.08 * sin(uv.x * 210.0) * sin(uv.y * 210.0) * fine;
		vec2 d = abs(fract(uv / 0.9) - 0.5);
		float diamond = smoothstep(0.36, 0.4, d.x + d.y);
		col = mix(col, col * 0.5 + vec3(0.1, 0.07, 0.01), diamond * 0.65);
		float pip = 1.0 - smoothstep(0.05, 0.08, d.x + d.y);
		col = mix(col, vec3(0.5, 0.38, 0.1), pip * 0.7 * fine);
		rough = 0.98;
		spec = 0.05;
	} else if (k == 21) {
		float pz = uv.y / 0.32;
		float id = floor(pz);
		float px = uv.x / 3.1 + hash(vec2(id, 3.0));
		col *= 0.72 + 0.45 * hash(vec2(id, floor(px)));
		float grain = vnoise(vec2(uv.x * 2.2, uv.y * 44.0));
		col *= 0.86 + 0.22 * grain;
		float knot = 1.0 - smoothstep(0.0, 0.05, abs(vnoise(uv * vec2(1.1, 5.0) + 3.0) - 0.82));
		col *= 1.0 - 0.3 * knot * fine;
		col *= 1.0 - 0.5 * max(edge(pz, 0.035), edge(px, 0.003)) * fine;
		rough = 0.6;
		spec = 0.35;
	} else if (k == 23) {
		vec4 sp = splat(uv, prm, step(an.y, 0.6));
		col *= 0.75 + 0.3 * vnoise(uv * 3.0);
		glow += sp.rgb * sp.a * mix(0.3, 1.0, lamp);
		col *= 1.0 - sp.a;
		if (an.y > 0.6 && ln.y > 0.0) {
			glow += flecks(uv, dist) * 0.34 * fleck * (1.0 - sp.a) * mix(0.3, 1.0, lamp);       // the tops of steps, crates and walls
		}
		// Close to, the black is not featureless: faint UV brickwork and flecks of paint fade in over the
		// last few metres (so a wall filling the view can be judged), and are gone again from across the room.
		float near = 1.0 - smoothstep(2.0, 8.0, dist);
		if (near > 0.0 && an.y < 0.6) {
			float brow = floor(uv.y / 0.5);
			float bx = uv.x + 0.5 * mod(brow, 2.0);
			float bline = max(edge(bx, 0.012), edge(uv.y / 0.5, 0.024));
			vec2 fc = uv / 0.11;
			vec2 fid = floor(fc);
			float fk = step(0.9, hash(fid + 31.0)) * (1.0 - smoothstep(0.12, 0.3, length(fract(fc) - 0.5 - (vec2(hash(fid + 2.0), hash(fid + 4.0)) - 0.5) * 0.5)));
			vec3 fcol = 0.5 + 0.5 * cos(6.2831 * (hash(fid + 8.0) + vec3(0.0, 0.33, 0.67)));
			glow += (vec3(0.17, 0.08, 0.44) * bline + fcol * fcol * fk * 0.55) * near * (1.0 - sp.a) * mix(0.3, 1.0, lamp);
		}
		rough = 0.95;
		spec = 0.1;
	} else if (k == 24) {
		vec2 t = uv / 2.0;
		float line = max(edge(t.x, 0.012), edge(t.y, 0.012));
		vec4 sp = splat(uv + 17.0, 0.22, 0.0);
		col *= 0.8 + 0.25 * vnoise(uv * 4.0);
		glow += (COLOR.rgb * 6.0 + vec3(0.1, 0.03, 0.2)) * line * 0.5 * mix(0.3, 1.0, lamp) + sp.rgb * sp.a * 0.8 * mix(0.3, 1.0, lamp);
		glow += flecks(uv, dist) * 0.34 * fleck * (1.0 - sp.a) * mix(0.3, 1.0, lamp);
		rough = 0.7;
		spec = 0.25;
	} else if (k == 22) {
		vec2 t = uv / 2.0;
		vec2 f = abs(fract(t + 0.5) - 0.5);
		float m = min(f.x, f.y);
		if (m < 0.07) {
			col = vec3(0.05, 0.028, 0.016) * (0.8 + 0.5 * vnoise(vec2(uv.x * 2.0 + uv.y * 31.0, uv.y * 2.0 + uv.x * 31.0)));
			rough = 0.6;
		} else {
			float lip = 1.0 - smoothstep(0.07, 0.14, m);
			col *= 0.62 + 0.3 * vnoise(uv * 1.3) - 0.3 * lip;
			col *= 1.0 - 0.35 * smoothstep(0.6, 0.9, vnoise(uv * 0.55 + 5.0));
			vec2 c = fract(t) - 0.5;
			col *= 1.0 - 0.3 * (1.0 - smoothstep(0.08, 0.1, length(c))) * fine;
			rough = 0.95;
		}
	} else {
		col *= 0.96 + 0.06 * vnoise(uv * 5.0);
	}
	if (blacklight > 0.0) {
		// Under UV tubes anything brightly coloured fluoresces (the whoops, paint), and greys and blacks do not.
		float sat = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
		glow += col * sat * blacklight * mix(0.3, 1.0, lamp);
	}
	if (pool_on > 0.5) {
		// A venue's candle and moonlight pools, baked into a small 3D texture (looked up a step off the surface, so light does not come through walls).
		vec3 q = (wp - pool_org + wn * 0.45) * pool_inv;
		if (all(greaterThanEqual(q, vec3(0.0))) && all(lessThanEqual(q, vec3(1.0)))) {
			float fl = 1.0 + 0.05 * sin(TIME * 9.0 + wp.x * 0.8 + wp.z * 0.6) + 0.03 * sin(TIME * 13.7 + wp.y * 1.3);
			glow += col * texture(pool_tex, q).rgb * fl * mix(0.1, 1.0, lamp);
		}
	}
	NETCODE
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = metal;
	EMISSION = glow;
}
"""


## Shared materials. matte: lit, colour from the vertices, texture from the
## surface kind. matte2: the same, two-sided. net: the same, alpha-tested.
## glow / glow_dim / lamp: unshaded and emissive (neon, lamps, LEDs).
## clear: see-through (bubbles, prop discs).
static func material(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	if key == "glow" or key == "glow_dim" or key == "lamp":
		var sh = Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded, fog_disabled;\nuniform float energy = 2.2;\nvoid fragment() {\n\tALBEDO = pow(COLOR.rgb, vec3(2.2)) * energy;\n}\n"
		var sm = ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter("energy", 2.2 if key == "glow" else (1.6 if key == "lamp" else 1.0))
		_mats[key] = sm
		return sm
	if key == "flame":
		# Candle flames and embers: as glow, but they gutter, and they go down with the lights.
		var shf = Shader.new()
		shf.code = "shader_type spatial;\nrender_mode unshaded, fog_disabled;\nuniform float lamp = 1.0;\nvarying vec3 wp;\nvoid vertex() {\n\twp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;\n}\nvoid fragment() {\n\tfloat f = 0.82 + 0.22 * sin(TIME * 17.0 + wp.x * 37.0 + wp.z * 29.0) * sin(TIME * 7.3 + wp.x * 11.0 + wp.y * 5.0);\n\tALBEDO = pow(COLOR.rgb, vec3(2.2)) * 2.6 * f * mix(0.15, 1.0, lamp);\n}\n"
		var smf = ShaderMaterial.new()
		smf.shader = shf
		_mats[key] = smf
		return smf
	if key == "tape":
		# Glow-in-the-dark tape and UV paint: as glow_dim, but it is the tubes that light it, so it sinks (not out) when they go off.
		var sht = Shader.new()
		sht.code = "shader_type spatial;\nrender_mode unshaded, fog_disabled;\nuniform float lamp = 1.0;\nvoid fragment() {\n\tALBEDO = pow(COLOR.rgb, vec3(2.2)) * mix(0.22, 1.0, lamp);\n}\n"
		var smt = ShaderMaterial.new()
		smt.shader = sht
		_mats[key] = smt
		return smt
	if key == "shaft":
		# Moonlight in dusty air: faint, additive, fading along its length (alpha from the vertices).
		var shs = Shader.new()
		shs.code = "shader_type spatial;\nrender_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;\nvoid fragment() {\n\tALBEDO = COLOR.rgb;\n\tALPHA = COLOR.a;\n}\n"
		var sms = ShaderMaterial.new()
		sms.shader = shs
		_mats[key] = sms
		return sms
	if key == "clear":
		var m = StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.disable_fog = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[key] = m
		return m
	var surf = Shader.new()
	var net = "vec2 g = abs(fract(uv * 16.0) - 0.5);\n\tALPHA = step(0.38, max(g.x, g.y));\n\tALPHA_SCISSOR_THRESHOLD = 0.5;" if key == "net" else ""
	surf.code = SHADER.replace("CULLMODE", "cull_back" if key == "matte" else "cull_disabled").replace("NETCODE", net)
	var mat = ShaderMaterial.new()
	mat.shader = surf
	if _blacklight > 0.0:
		mat.set_shader_parameter("blacklight", _blacklight)
	if _pool_tex != null:
		mat.set_shader_parameter("pool_tex", _pool_tex)
		mat.set_shader_parameter("pool_org", _pool_org)
		mat.set_shader_parameter("pool_inv", _pool_inv)
		mat.set_shader_parameter("pool_on", 1.0)
	_mats[key] = mat
	return mat


## How strongly coloured things fluoresce (0: not at all, as in the gym and the manor).
static func set_blacklight(v: float) -> void:
	_blacklight = v
	for key in ["matte", "matte2", "net"]:
		if _mats.has(key):
			_mats[key].set_shader_parameter("blacklight", v)


## A venue's baked light pools for everything drawn with the matte materials
## (its scenery and the whoops in it): a 3D texture of light colour over the
## box that starts at `origin` (world) and is `size` across. null: none (the gym).
static func set_pools(tex: Texture3D, origin := Vector3.ZERO, size := Vector3.ONE) -> void:
	_pool_tex = tex
	_pool_org = origin
	_pool_inv = Vector3(1.0 / maxf(size.x, 0.001), 1.0 / maxf(size.y, 0.001), 1.0 / maxf(size.z, 0.001))
	for key in ["matte", "matte2", "net"]:
		if _mats.has(key):
			_mats[key].set_shader_parameter("pool_tex", tex)
			_mats[key].set_shader_parameter("pool_org", _pool_org)
			_mats[key].set_shader_parameter("pool_inv", _pool_inv)
			_mats[key].set_shader_parameter("pool_on", 1.0 if tex != null else 0.0)


## The floor's mirrored lamps follow the real ones (lights-out matches).
static func set_lamp(v: float) -> void:
	for key in ["matte", "matte2", "net", "flame", "tape"]:
		if _mats.has(key):
			_mats[key].set_shader_parameter("lamp", v)


func _tri(key: String, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	if not _v.has(key):
		_v[key] = PackedVector3Array()
		_n[key] = PackedVector3Array()
		_c[key] = PackedColorArray()
		_u[key] = PackedVector2Array()
	var uvk = Vector2(kind, param)
	_u[key].append(uvk); _u[key].append(uvk); _u[key].append(uvk)
	# Godot's front face winds clockwise: flip if this one does not.
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		_v[key].append(a); _v[key].append(c); _v[key].append(b)
		_n[key].append(na); _n[key].append(nc); _n[key].append(nb)
		_c[key].append(ca); _c[key].append(cc); _c[key].append(cb)
	else:
		_v[key].append(a); _v[key].append(b); _v[key].append(c)
		_n[key].append(na); _n[key].append(nb); _n[key].append(nc)
		_c[key].append(ca); _c[key].append(cb); _c[key].append(cc)


## A flat four-cornered face (corners in order round the edge).
func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ca: Color, cb = null, cc = null, cd = null) -> void:
	var c2: Color = ca if cb == null else cb
	var c3: Color = ca if cc == null else cc
	var c4: Color = ca if cd == null else cd
	_tri(key, a, b, c, n, n, n, ca, c2, c3)
	_tri(key, a, c, d, n, n, n, ca, c3, c4)


## A box. `shade` darkens the bottom edge a little (a cheap grounded look).
## inside = true: faces point inward (a room).
func box(key: String, centre: Vector3, size: Vector3, col: Color, basis := Basis.IDENTITY, shade := 0.8, inside := false) -> void:
	var h = size * 0.5
	var lo = Color(col.r * shade, col.g * shade, col.b * shade, col.a)
	for axis in 3:
		for s in [-1.0, 1.0]:
			var n = Vector3.ZERO
			n[axis] = s
			var u = Vector3.ZERO
			var w = Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			w[(axis + 2) % 3] = 1.0
			var pts = []
			var cols = []
			for k in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
				var p = n * h + u * h * k[0] + w * h * k[1]
				pts.append(centre + basis * p)
				cols.append(lo if p.y < 0.0 else col)
			var wn = (basis * n) * (-1.0 if inside else 1.0)
			if axis == 1:
				cols = [col, col, col, col] if s > 0.0 else [lo, lo, lo, lo]
			quad(key, pts[0], pts[1], pts[2], pts[3], wn, cols[0], cols[1], cols[2], cols[3])


## A tube from a to b (r2 < 0: same radius at both ends).
func cyl(key: String, a: Vector3, b: Vector3, r: float, col: Color, segs := 10, caps := true, r2 := -1.0, col2 = null) -> void:
	if r2 < 0.0:
		r2 = r
	var cb: Color = col if col2 == null else col2
	var axis = (b - a)
	if axis.length() < 0.0001:
		return
	axis = axis.normalized()
	var side = axis.cross(Vector3.UP)
	if side.length() < 0.01:
		side = axis.cross(Vector3.RIGHT)
	side = side.normalized()
	var fwd = side.cross(axis).normalized()
	for i in segs:
		var a0 = i * TAU / segs
		var a1 = (i + 1) * TAU / segs
		var d0 = side * cos(a0) + fwd * sin(a0)
		var d1 = side * cos(a1) + fwd * sin(a1)
		_tri(key, a + d0 * r, a + d1 * r, b + d1 * r2, d0, d1, d1, col, col, cb)
		_tri(key, a + d0 * r, b + d1 * r2, b + d0 * r2, d0, d1, d0, col, cb, cb)
		if caps:
			_tri(key, a, a + d0 * r, a + d1 * r, -axis, -axis, -axis, col, col, col)
			_tri(key, b, b + d0 * r2, b + d1 * r2, axis, axis, axis, cb, cb, cb)


## A ring of radius R (tube radius r) in the basis' XY plane (its axis is
## basis.z). arc < TAU from angle a0: an arch.
func torus(key: String, centre: Vector3, basis: Basis, R: float, r: float, col: Color, segs := 20, tube := 6, a0 := 0.0, arc := TAU, col2 = null) -> void:
	var cb: Color = col if col2 == null else col2
	for i in segs:
		var t0 = a0 + arc * i / segs
		var t1 = a0 + arc * (i + 1) / segs
		var c0 = basis * Vector3(cos(t0), sin(t0), 0.0)
		var c1 = basis * Vector3(cos(t1), sin(t1), 0.0)
		var cc: Color = col if i % 2 == 0 else cb
		for j in tube:
			var p0 = j * TAU / tube
			var p1 = (j + 1) * TAU / tube
			var n00 = c0 * cos(p0) + basis.z * sin(p0)
			var n01 = c0 * cos(p1) + basis.z * sin(p1)
			var n10 = c1 * cos(p0) + basis.z * sin(p0)
			var n11 = c1 * cos(p1) + basis.z * sin(p1)
			var v00 = centre + c0 * R + n00 * r
			var v01 = centre + c0 * R + n01 * r
			var v10 = centre + c1 * R + n10 * r
			var v11 = centre + c1 * R + n11 * r
			_tri(key, v00, v10, v11, n00, n10, n11, cc, cc, cc)
			_tri(key, v00, v11, v01, n00, n11, n01, cc, cc, cc)


## A ball (or, with `scale`, an egg). top_only: a dome.
func sphere(key: String, centre: Vector3, r: float, col: Color, segs := 10, rings := 6, scale := Vector3.ONE, top_only := false, col2 = null, inside := false) -> void:
	var cb: Color = col if col2 == null else col2
	var lat0 = 0.0 if top_only else -PI * 0.5
	for i in rings:
		var la0 = lerpf(lat0, PI * 0.5, float(i) / rings)
		var la1 = lerpf(lat0, PI * 0.5, float(i + 1) / rings)
		for j in segs:
			var lo0 = j * TAU / segs
			var lo1 = (j + 1) * TAU / segs
			var n00 = Vector3(cos(la0) * cos(lo0), sin(la0), cos(la0) * sin(lo0))
			var n01 = Vector3(cos(la0) * cos(lo1), sin(la0), cos(la0) * sin(lo1))
			var n10 = Vector3(cos(la1) * cos(lo0), sin(la1), cos(la1) * sin(lo0))
			var n11 = Vector3(cos(la1) * cos(lo1), sin(la1), cos(la1) * sin(lo1))
			var cc: Color = col if j % 2 == 0 else cb
			var k = -1.0 if inside else 1.0
			_tri(key, centre + n00 * r * scale, centre + n10 * r * scale, centre + n11 * r * scale, n00 * k, n10 * k, n11 * k, cc, cc, cc)
			if i > 0 or top_only:
				_tri(key, centre + n00 * r * scale, centre + n11 * r * scale, centre + n01 * r * scale, n00 * k, n11 * k, n01 * k, cc, cc, cc)


func build() -> ArrayMesh:
	var mesh = ArrayMesh.new()
	for key in _v:
		if _v[key].is_empty():
			continue
		var arr = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = _v[key]
		arr[Mesh.ARRAY_NORMAL] = _n[key]
		arr[Mesh.ARRAY_COLOR] = _c[key]
		arr[Mesh.ARRAY_TEX_UV] = _u[key]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, material(key))
	return mesh


## Drops the shared materials (when the arena is torn down).
static func clear_cache() -> void:
	_mats.clear()
	_pool_tex = null
	_blacklight = 0.0


## The mesh as a node on the arena's render layer, no shadows.
func instance(node_name := "mesh") -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = build()
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mi
