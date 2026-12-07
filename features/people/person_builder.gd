extends RefCounted
## Builds the look of a Person: a small Skeleton3D rig plus ONE skinned
## ArrayMesh (one surface, vertex colours, one shared material = one draw
## call). Every body part is a low-poly primitive rigidly bound to a single
## bone, so it animates like a jointed wooden figure but renders like one mesh.
##
## Model space: feet on y = 0, facing +Z, the person's left is +X.
## A 1.0-height-scale person is ~1.73 m to the top of the head.
##
## describe(preset, seed) -> the outfit / proportions (a Dictionary)
## build(look)            -> {mesh, skin, rests, parents, rig}
## Results are cached per (preset, seed), so the job-givers share a mesh.

# --- Bones -----------------------------------------------------------------------

const ROOT := 0
const HIPS := 1
const SPINE := 2
const HEAD := 3
const EYES := 4
const UA_L := 5
const FA_L := 6
const UA_R := 7
const FA_R := 8
const TH_L := 9
const SH_L := 10
const FT_L := 11
const TH_R := 12
const SH_R := 13
const FT_R := 14
const BONE_NAMES := ["root", "hips", "spine", "head", "eyes",
	"upperarm_l", "forearm_l", "upperarm_r", "forearm_r",
	"thigh_l", "shin_l", "foot_l", "thigh_r", "shin_r", "foot_r"]
const BONE_PARENTS := [-1, ROOT, HIPS, SPINE, HEAD,
	SPINE, UA_L, SPINE, UA_R,
	HIPS, TH_L, SH_L, HIPS, TH_R, SH_R]

const PRESETS := ["townsfolk", "farmer", "courier", "doctor", "coach", "deputy", "alien"]
## features/candy_city: the Sky City researchers.
const ALIEN_SKIN := [Color(0.55, 0.85, 0.62), Color(0.62, 0.72, 0.95), Color(0.80, 0.66, 0.95), Color(0.95, 0.72, 0.55), Color(0.50, 0.86, 0.86)]
const DEPUTY_TAN := Color(0.80, 0.70, 0.50)
const DEPUTY_GREEN := Color(0.27, 0.33, 0.22)
const BADGE_GOLD := Color(0.95, 0.78, 0.25)

# --- Palette ---------------------------------------------------------------------

const SKIN := [Color(0.98, 0.80, 0.66), Color(0.94, 0.73, 0.57), Color(0.82, 0.60, 0.44),
	Color(0.66, 0.45, 0.30), Color(0.47, 0.31, 0.21), Color(0.99, 0.85, 0.73)]
const HAIR := [Color(0.10, 0.08, 0.07), Color(0.24, 0.15, 0.09), Color(0.42, 0.27, 0.14),
	Color(0.58, 0.27, 0.12), Color(0.86, 0.70, 0.40), Color(0.60, 0.58, 0.56), Color(0.88, 0.87, 0.84)]
const SHIRTS := [Color(0.70, 0.19, 0.16), Color(0.22, 0.44, 0.27), Color(0.88, 0.66, 0.22),
	Color(0.46, 0.63, 0.86), Color(0.93, 0.89, 0.79), Color(0.74, 0.38, 0.19), Color(0.16, 0.51, 0.53),
	Color(0.50, 0.27, 0.44), Color(0.20, 0.25, 0.42), Color(0.86, 0.48, 0.52)]
const PANTS := [Color(0.24, 0.34, 0.52), Color(0.16, 0.21, 0.33), Color(0.68, 0.60, 0.44),
	Color(0.37, 0.27, 0.19), Color(0.23, 0.23, 0.25), Color(0.37, 0.39, 0.23)]
const SHOES := [Color(0.34, 0.21, 0.12), Color(0.13, 0.12, 0.11), Color(0.92, 0.92, 0.90),
	Color(0.58, 0.43, 0.28)]
const HATS := [Color(0.20, 0.42, 0.20), Color(0.72, 0.20, 0.16), Color(0.18, 0.24, 0.40),
	Color(0.85, 0.75, 0.50), Color(0.45, 0.32, 0.20), Color(0.92, 0.55, 0.15), Color(0.30, 0.30, 0.32)]

const DARK := Color(0.09, 0.07, 0.07)
const SILVER := Color(0.80, 0.82, 0.86)
const HIVIS := Color(0.82, 0.96, 0.12)
const DENIM := Color(0.25, 0.37, 0.58)
const WHITE := Color(0.95, 0.95, 0.93)

static var _cache := {}
static var _material: StandardMaterial3D = null

# Build state (one build at a time, main thread).
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _b := PackedInt32Array()
var _sv := Vector3.ONE      # body scale (x: breadth, y: height, z: depth)
var _hs := 1.0              # head scale (absolute)
var _head_pivot := Vector3.ZERO
var _rests := []            # model-space rest origin of each bone
var _fz := 1.0              # torso depth factor for SPINE parts' z offset


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.85
		_material.rim_enabled = true
		_material.rim = 0.25
		_material.rim_tint = 0.6
	return _material


## The finished look for (preset, seed), cached.
static func get_built(preset: String, seed_value: int) -> Dictionary:
	var key = preset + ":" + str(seed_value)
	if not _cache.has(key):
		var b = new()
		_cache[key] = b.build(describe(preset, seed_value))
	return _cache[key]


static func clear_cache():
	_cache.clear()


# --- Looks -----------------------------------------------------------------------

static func describe(preset: String, seed_value: int) -> Dictionary:
	var r = RandomNumberGenerator.new()
	r.seed = hash(preset) ^ (seed_value * 7919 + 13)
	var look = {
		"h": r.randf_range(0.94, 1.06), "w": r.randf_range(0.94, 1.08), "belly": 0.0,
		"head": r.randf_range(1.2, 1.28),
		"skin": SKIN[r.randi() % SKIN.size()],
		"hair_col": HAIR[r.randi() % 5], "hair": ["short", "short", "long", "bun", "ponytail", "bald", "curly"][r.randi() % 7],
		"beard": r.randf() < 0.18, "glasses": r.randf() < 0.15,
		"hat": "", "hat_col": HATS[r.randi() % HATS.size()], "hat_col2": WHITE,
		"top": ["shirt", "tee", "tee", "shirt", "jacket", "shirt", "tee", "dress"][r.randi() % 8],
		"shirt_col": SHIRTS[r.randi() % SHIRTS.size()], "sleeve_col": null,
		"bottom": ["pants", "pants", "pants", "shorts", "pants", "pants", "skirt"][r.randi() % 7],
		"pants_col": PANTS[r.randi() % PANTS.size()], "shoe_col": SHOES[r.randi() % SHOES.size()],
		"props": [],
	}
	var hat_roll = r.randf()
	if hat_roll < 0.22:
		look["hat"] = "cap"
	elif hat_roll < 0.32:
		look["hat"] = "cowboy"
	elif hat_roll < 0.40:
		look["hat"] = "beanie"
	elif hat_roll < 0.48:
		look["hat"] = "sunhat"
	if r.randf() < 0.3:
		look["belly"] = r.randf_range(0.4, 1.0)
	if r.randf() < 0.2:
		look["hair_col"] = HAIR[5 + r.randi() % 2]   # grey / white
	if look["top"] == "dress":
		look["bottom"] = "skirt"
	if look["hair"] == "bald" and look["beard"] == false and r.randf() < 0.5:
		look["beard"] = true
	match preset:
		"farmer":
			look["top"] = "overalls"
			look["shirt_col"] = [Color(0.70, 0.18, 0.15), Color(0.80, 0.42, 0.18), Color(0.30, 0.45, 0.62)][r.randi() % 3]
			look["bottom"] = "pants"
			look["pants_col"] = DENIM
			look["shoe_col"] = SHOES[0]
			look["hat"] = "cap" if r.randf() < 0.6 else "sunhat"
			look["hat_col"] = Color(0.20, 0.44, 0.20) if look["hat"] == "cap" else HATS[3]
			look["hat_col2"] = Color(0.95, 0.80, 0.20)
			look["glasses"] = false
			look["w"] = maxf(look["w"], 1.02)
			if look["hair"] == "long" or look["hair"] == "curly":
				look["hair"] = "short"
		"courier":
			look["top"] = "vest"
			look["shirt_col"] = Color(0.16, 0.21, 0.38)
			look["bottom"] = "pants"
			look["pants_col"] = Color(0.18, 0.20, 0.27)
			look["shoe_col"] = SHOES[1]
			look["hat"] = "cap"
			look["hat_col"] = Color(0.16, 0.21, 0.38)
			look["hat_col2"] = HIVIS
			look["hair"] = "ponytail"
			look["beard"] = false
			look["glasses"] = false
			look["belly"] = 0.0
			look["props"] = ["messenger"]
		"doctor":
			look["top"] = "coat"
			look["shirt_col"] = Color(0.55, 0.72, 0.90)
			look["bottom"] = "pants"
			look["pants_col"] = PANTS[4]
			look["shoe_col"] = SHOES[0]
			look["hat"] = ""
			look["hair_col"] = HAIR[5]
			look["hair"] = "short"
			look["glasses"] = true
			look["props"] = ["bag", "stethoscope"]
		"alien":
			# Short, big-headed researchers in lab coats, always with
			# glasses, never with hair; two antennae (see build()).
			look["alien"] = true
			look["h"] = r.randf_range(0.62, 0.74)
			look["w"] = r.randf_range(1.0, 1.15)
			look["head"] = r.randf_range(1.55, 1.75)
			look["skin"] = ALIEN_SKIN[r.randi() % ALIEN_SKIN.size()]
			look["top"] = "coat"
			look["shirt_col"] = [Color(1.0, 0.6, 0.75), Color(0.6, 0.9, 0.8), Color(1.0, 0.9, 0.5)][r.randi() % 3]
			look["bottom"] = "pants"
			look["pants_col"] = PANTS[r.randi() % 2]
			look["shoe_col"] = SHOES[2]
			look["hat"] = ""
			look["hair"] = "bald"
			look["beard"] = false
			look["glasses"] = true
		"coach":
			look["top"] = "jacket"
			look["shirt_col"] = Color(0.80, 0.16, 0.14)
			look["bottom"] = "pants"
			look["pants_col"] = Color(0.16, 0.19, 0.33)
			look["shoe_col"] = SHOES[2]
			look["hat"] = "cap"
			look["hat_col"] = Color(0.80, 0.16, 0.14)
			look["hat_col2"] = WHITE
			look["glasses"] = false
			look["props"] = ["whistle", "stopwatch"]
		"deputy":
			# County sheriff's deputy: tan shirt, green trousers, campaign hat,
			# a gold star and an orange-tipped net launcher in the right hand.
			look["top"] = "shirt"
			look["shirt_col"] = DEPUTY_TAN
			look["bottom"] = "pants"
			look["pants_col"] = DEPUTY_GREEN
			look["shoe_col"] = SHOES[1]
			look["hat"] = "campaign"
			look["hat_col"] = Color(0.62, 0.50, 0.32)
			look["hat_col2"] = DEPUTY_GREEN
			look["glasses"] = r.randf() < 0.35
			if look["hair"] == "long" or look["hair"] == "curly":
				look["hair"] = "short"
			look["props"] = ["badge", "launcher"]
	return look


# --- Building --------------------------------------------------------------------

func build(look: Dictionary) -> Dictionary:
	var h: float = look["h"]
	var w: float = look["w"]
	_sv = Vector3(h * w, h, h * (0.5 + 0.5 * w))
	_hs = h * float(look["head"])
	_rig_rests()
	_head_pivot = _rests[HEAD]
	var skin_c: Color = look["skin"]
	var shirt: Color = look["shirt_col"]
	var pants: Color = look["pants_col"]
	var shoes: Color = look["shoe_col"]
	var hair_c: Color = look["hair_col"]
	var top: String = look["top"]
	var bottom: String = look["bottom"]
	var sleeve: Color = shirt
	var torso_c: Color = shirt
	if top == "coat":
		sleeve = WHITE
		torso_c = WHITE
	var short_sleeves = top == "tee" or top == "vest" or top == "dress"
	var belly: float = look["belly"]
	var dz = 0.64 + 0.14 * belly   # torso depth factor
	_fz = dz / 0.64                 # chest-mounted parts follow it

	# Legs ---------------------------------------------------------------------
	for s in [1, -1]:
		var th = TH_L if s == 1 else TH_R
		var sh = SH_L if s == 1 else SH_R
		var ft = FT_L if s == 1 else FT_R
		var x = 0.095 * s
		var thigh_c = skin_c if bottom == "skirt" else pants
		var shin_c = skin_c if bottom != "pants" else pants
		_body(_cyl(0.088, 0.07, 0.42), _at(x, 0.675, 0), thigh_c, th)
		_body(_sph(0.068, 6, 3), _at(x, 0.475, 0.0), shin_c, sh)
		_body(_cyl(0.068, 0.056, 0.40), _at(x, 0.28, 0), shin_c, sh)
		if bottom == "shorts":
			_body(_cyl(0.093, 0.088, 0.2), _at(x, 0.76, 0), pants, th)
		if bottom != "pants":
			_body(_cyl(0.06, 0.06, 0.06), _at(x, 0.10, 0), WHITE if shoes != WHITE else DARK, sh)
		# Shoe: a block with a rounded toe.
		_body(_box(Vector3(0.115, 0.08, 0.20)), _at(x, 0.04, 0.02), shoes, ft)
		_body(_sph(0.0585, 8, 3, true), _at(x, 0.0, 0.115, Vector3.ZERO, Vector3(1.0, 1.35, 1.0)), shoes, ft)
		if top == "jacket" and bottom == "pants":
			# Track-suit side stripe.
			_body(_box(Vector3(0.012, 0.40, 0.025)), _at(x + 0.07 * s, 0.68, 0, Vector3(0, 0, -2.0 * s)), WHITE, th)
			_body(_box(Vector3(0.012, 0.36, 0.025)), _at(x + 0.055 * s, 0.29, 0, Vector3(0, 0, -1.5 * s)), WHITE, sh)

	# Pelvis / torso -----------------------------------------------------------
	var pelvis_c = pants if bottom != "skirt" else (shirt if top == "dress" else pants)
	_body(_cyl(0.165, 0.17, 0.18, 8), _at(0, 0.92, 0, Vector3.ZERO, Vector3(1, 1, 0.72)), pelvis_c, HIPS)
	_body(_cyl(0.205, 0.17 + 0.03 * belly, 0.43, 8), _at(0, 1.215, 0, Vector3.ZERO, Vector3(1, 1, dz)), torso_c, SPINE)
	if bottom == "pants" and top != "overalls" and top != "coat":
		_body(_cyl(0.172, 0.172, 0.03, 8), _at(0, 1.0, 0, Vector3.ZERO, Vector3(1, 1, 0.74)), Color(0.25, 0.17, 0.11), HIPS)
	if bottom == "skirt" or top == "dress":
		var sk = shirt if top == "dress" else pants
		_body(_cyl(0.17, 0.26, 0.44, 10), _at(0, 0.78, 0, Vector3.ZERO, Vector3(1, 1, 0.82)), sk, HIPS)

	match top:
		"overalls":
			_body(_cyl(0.172, 0.17, 0.10, 8), _at(0, 1.03, 0, Vector3.ZERO, Vector3(1, 1, 0.70)), DENIM, SPINE)
			_body(_box(Vector3(0.24, 0.21, 0.04)), _at(0, 1.15, 0.105), DENIM, SPINE)
			for s in [1, -1]:
				_body(_box(Vector3(0.045, 0.16, 0.03)), _at(0.085 * s, 1.31, 0.098, Vector3(-6, 0, 0)), DENIM, SPINE)
				_body(_box(Vector3(0.045, 0.40, 0.03)), _at(0.085 * s, 1.20, -0.098), DENIM, SPINE)
				_body(_box(Vector3(0.05, 0.03, 0.22)), _at(0.085 * s, 1.425, 0.0), DENIM, SPINE)
				_body(_sph(0.018, 6, 3), _at(0.085 * s, 1.235, 0.13), Color(0.95, 0.8, 0.25), SPINE)
			_body(_box(Vector3(0.10, 0.07, 0.01)), _at(0, 1.16, 0.128), Color(0.20, 0.30, 0.48), SPINE)
		"vest":
			_body(_cyl(0.203, 0.176, 0.36, 8), _at(0, 1.235, 0, Vector3.ZERO, Vector3(1, 1, dz + 0.02)), HIVIS, SPINE)
			for yy in [1.13, 1.23]:
				_body(_cyl(0.199, 0.193, 0.03, 8), _at(0, yy, 0, Vector3.ZERO, Vector3(1.03, 1, dz + 0.06)), SILVER, SPINE)
		"coat":
			_body(_cyl(0.178, 0.215, 0.44, 10), _at(0, 0.79, 0, Vector3.ZERO, Vector3(1, 1, 0.74)), WHITE, HIPS)
			_body(_box(Vector3(0.10, 0.15, 0.02)), _at(0, 1.335, 0.118, Vector3(-8, 0, 0)), shirt, SPINE)
			_body(_box(Vector3(0.026, 0.13, 0.012)), _at(0, 1.30, 0.13, Vector3(-8, 0, 0)), Color(0.72, 0.15, 0.20), SPINE)
			_body(_box(Vector3(0.012, 0.42, 0.012)), _at(0, 1.10, 0.122), Color(0.82, 0.82, 0.80), SPINE)
			_body(_box(Vector3(0.012, 0.06, 0.012)), _at(0.09, 1.30, 0.118), Color(0.2, 0.3, 0.7), SPINE)
		"jacket":
			_body(_box(Vector3(0.014, 0.42, 0.012)), _at(0, 1.21, 0.112), WHITE, SPINE)
			_body(_cyl(0.075, 0.085, 0.05, 8), _at(0, 1.44, -0.005), shirt, SPINE)
		"shirt":
			_body(_cyl(0.068, 0.075, 0.03, 8), _at(0, 1.44, 0.0), shirt, SPINE)

	# Arms -------------------------------------------------------------------
	for s in [1, -1]:
		var ua = UA_L if s == 1 else UA_R
		var fa = FA_L if s == 1 else FA_R
		var sx = 0.20 * s
		_body(_sph(0.07, 6, 4), _at(sx, 1.37, 0), sleeve, ua)
		if short_sleeves:
			_body(_cyl(0.07, 0.066, 0.13), _at(sx, 1.33, 0), sleeve, ua)
			_body(_cyl(0.058, 0.052, 0.18), _at(sx, 1.205, 0), skin_c, ua)
		else:
			_body(_cyl(0.066, 0.058, 0.28), _at(sx, 1.25, 0), sleeve, ua)
		var fore_c = skin_c if short_sleeves else sleeve
		_body(_sph(0.056, 6, 3), _at(sx, 1.115, 0), fore_c, fa)
		_body(_cyl(0.055, 0.046, 0.25), _at(sx, 0.99, 0), fore_c, fa)
		if not short_sleeves:
			_body(_cyl(0.051, 0.051, 0.03), _at(sx, 0.875, 0), sleeve.darkened(0.12), fa)
		_body(_sph(0.056, 6, 4), _at(sx, 0.83, 0.005, Vector3.ZERO, Vector3(0.85, 1.1, 1.0)), skin_c, fa)
		if top == "jacket":
			_body(_box(Vector3(0.012, 0.50, 0.022)), _at(sx + 0.056 * s, 1.13, 0), WHITE, ua)

	# Head -------------------------------------------------------------------
	var c = Vector3(0, 0.16, 0.01)   # head centre in head space
	_head(_cyl(0.052, 0.056, 0.10), _hat(0, 0.03, 0), skin_c)
	_head(_sph(0.13, 10, 6), _hat(c.x, c.y, c.z, Vector3.ZERO, Vector3(0.96, 1.04, 1.0)), skin_c, true)
	_head(_sph(0.028, 6, 3), _hat(0, 0.14, 0.138), skin_c.darkened(0.08))
	for s in [1, -1]:
		_head(_sph(0.036, 6, 3), _hat(0.125 * s, 0.15, 0.0, Vector3.ZERO, Vector3(0.5, 1.0, 0.8)), skin_c.darkened(0.04))
		# Eyes on the eye bone (it blinks by scaling Y).
		_part(_sph(0.021, 6, 3), _eye_xf(0.046 * s, 0.0, 0.026, Vector3(1, 1.15, 0.55)), DARK, EYES)
		_part(_sph(0.0065, 4, 2), _eye_xf(0.046 * s + 0.007, 0.008, 0.038, Vector3.ONE), WHITE, EYES)
		# Brows, cheeks.
		_head(_box(Vector3(0.042, 0.011, 0.012)), _hat(0.047 * s, 0.205, 0.124, Vector3(0, 0, -8 * s)), hair_c.darkened(0.15))
		_head(_sph(0.02, 5, 2), _hat(0.072 * s, 0.123, 0.112, Vector3.ZERO, Vector3(1, 0.7, 0.4)), Color(0.94, 0.55, 0.50).lerp(skin_c, 0.35))
	_head(_box(Vector3(0.045, 0.011, 0.012)), _hat(0, 0.095, 0.124), Color(0.45, 0.18, 0.16))
	if look["glasses"]:
		for s in [1, -1]:
			_head(_torus(0.024, 0.031), _hat(0.046 * s, 0.165, 0.142, Vector3(90, 0, 0)), Color(0.16, 0.14, 0.14))
		_head(_box(Vector3(0.03, 0.007, 0.007)), _hat(0, 0.168, 0.143), Color(0.16, 0.14, 0.14))
	if look["beard"]:
		_head(_sph(0.136, 10, 3, true), _hat(0, 0.125, 0.018, Vector3(180, 0, 0), Vector3(0.98, 0.62, 1.0)), hair_c, true)
		_head(_box(Vector3(0.085, 0.024, 0.03)), _hat(0, 0.112, 0.13), hair_c)
	if look.get("alien", false):
		for s in [1, -1]:
			_head(_cyl(0.006, 0.009, 0.13, 5), _hat(0.06 * s, 0.335, 0.0, Vector3(0, 0, -14 * s)), skin_c.darkened(0.25))
			_head(_sph(0.024, 6, 3), _hat(0.077 * s, 0.40, 0.0), Color(1.0, 0.45, 0.7))
	else:
		_hair(look, c, hair_c)
	_hat_parts(look, c)

	# Props ----------------------------------------------------------------------
	for p in look["props"]:
		match p:
			"bag":   # doctor's bag in the left hand
				_body(_box(Vector3(0.11, 0.17, 0.29)), _at(0.215, 0.69, 0.0), Color(0.30, 0.16, 0.10), FA_L)
				_body(_box(Vector3(0.115, 0.03, 0.30)), _at(0.215, 0.765, 0.0), Color(0.22, 0.11, 0.07), FA_L)
				_body(_box(Vector3(0.02, 0.05, 0.03)), _at(0.215, 0.80, 0.0), Color(0.85, 0.7, 0.3), FA_L)
				_body(_torus(0.035, 0.05), _at(0.21, 0.80, 0.0, Vector3(0, 0, 90)), Color(0.22, 0.11, 0.07), FA_L)
			"stethoscope":
				_body(_torus(0.085, 0.098), _at(0, 1.40, 0.02, Vector3(28, 0, 0)), Color(0.22, 0.22, 0.25), SPINE)
				for s in [1, -1]:
					_body(_box(Vector3(0.012, 0.14, 0.012)), _at(0.06 * s, 1.27, 0.128, Vector3(-6, 0, 0)), Color(0.22, 0.22, 0.25), SPINE)
				_body(_cyl(0.022, 0.022, 0.012), _at(0.06, 1.20, 0.133, Vector3(90, 0, 0)), SILVER, SPINE)
			"whistle":
				_body(_torus(0.088, 0.098), _at(0, 1.38, 0.025, Vector3(38, 0, 0)), Color(0.12, 0.12, 0.14), SPINE)
				_body(_box(Vector3(0.03, 0.026, 0.055)), _at(0, 1.26, 0.135), SILVER, SPINE)
			"stopwatch":   # right hand
				_body(_cyl(0.034, 0.034, 0.018, 10), _at(-0.20, 0.80, 0.05, Vector3(90, 0, 0)), SILVER, FA_R)
				_body(_cyl(0.026, 0.026, 0.004, 10), _at(-0.20, 0.80, 0.06, Vector3(90, 0, 0)), WHITE, FA_R)
				_body(_cyl(0.008, 0.008, 0.02), _at(-0.20, 0.84, 0.05), SILVER, FA_R)
			"badge":
				_body(_cyl(0.03, 0.03, 0.012, 5), _at(0.085, 1.33, 0.135, Vector3(90, 0, 0)), BADGE_GOLD, SPINE)
				_body(_box(Vector3(0.05, 0.016, 0.01)), _at(-0.085, 1.33, 0.133), Color(0.2, 0.2, 0.22), SPINE)
				_body(_box(Vector3(0.36, 0.05, 0.27)), _at(0, 0.99, 0), Color(0.12, 0.10, 0.08), HIPS)
			"launcher":   # right hand: a chunky tube pointing forward
				_body(_cyl(0.045, 0.045, 0.36, 8), _at(-0.20, 0.80, 0.13, Vector3(90, 0, 0)), Color(0.18, 0.19, 0.2), FA_R)
				_body(_cyl(0.06, 0.05, 0.08, 8), _at(-0.20, 0.80, 0.33, Vector3(90, 0, 0)), Color(1.0, 0.45, 0.1), FA_R)
				_body(_box(Vector3(0.04, 0.1, 0.05)), _at(-0.20, 0.74, 0.05), Color(0.18, 0.19, 0.2), FA_R)
			"messenger":
				_body(_box(Vector3(0.08, 0.22, 0.30)), _at(0.215, 0.93, 0.0), Color(0.20, 0.22, 0.26), HIPS)
				_body(_box(Vector3(0.085, 0.10, 0.305)), _at(0.215, 0.99, 0.0), HIVIS, HIPS)
				_body(_box(Vector3(0.05, 0.60, 0.02)), _at(0.0, 1.20, 0.13, Vector3(0, 0, 38)), Color(0.20, 0.22, 0.26), SPINE)
				_body(_box(Vector3(0.05, 0.60, 0.02)), _at(0.0, 1.20, -0.13, Vector3(0, 0, 38)), Color(0.20, 0.22, 0.26), SPINE)

	return _finish(look)


func _hair(look: Dictionary, c: Vector3, col: Color):
	var style: String = look["hair"]
	var hat: String = look["hat"]
	if style == "bald":
		_head(_sph(0.128, 8, 4), _hat(c.x, c.y - 0.025, c.z - 0.035, Vector3(-10, 0, 0), Vector3(1.03, 0.75, 0.85)), col)
		return
	if hat == "":
		if style == "curly":
			_head(_sph(0.152, 10, 5), _hat(c.x, c.y + 0.035, c.z - 0.025, Vector3(-25, 0, 0), Vector3(1.04, 0.92, 1.0)), col)
		else:
			_head(_sph(0.138, 10, 4, true), _hat(c.x, c.y + 0.012, c.z - 0.006, Vector3(-27, 0, 0), Vector3(1.0, 0.9, 1.05)), col)
	# Back of the head (shows under hats too).
	_head(_sph(0.128, 8, 4), _hat(c.x, c.y - 0.01, c.z - 0.038, Vector3(-10, 0, 0), Vector3(1.03, 0.92, 0.85)), col)
	match style:
		"long":
			_head(_box(Vector3(0.25, 0.25, 0.08)), _hat(0, c.y - 0.115, c.z - 0.085, Vector3(8, 0, 0)), col)
		"bun":
			if hat == "" or hat == "cap":
				_head(_sph(0.058, 8, 4), _hat(0, c.y + (0.07 if hat == "" else 0.0), c.z - 0.135), col)
		"ponytail":
			_head(_sph(0.032, 6, 3), _hat(0, c.y + 0.0, c.z - 0.14), col)
			_head(_cyl(0.034, 0.02, 0.17, 6), _hat(0, c.y - 0.09, c.z - 0.16, Vector3(-12, 0, 0)), col)


func _hat_parts(look: Dictionary, c: Vector3):
	var col: Color = look["hat_col"]
	var col2: Color = look["hat_col2"]
	match look["hat"]:
		"cap":
			_head(_sph(0.143, 10, 4, true), _hat(c.x, c.y + 0.022, c.z - 0.004, Vector3(-18, 0, 0), Vector3(1.0, 0.82, 1.06)), col)
			_head(_cyl(0.118, 0.118, 0.014, 10), _hat(0, c.y + 0.075, c.z + 0.105, Vector3(10, 0, 0), Vector3(0.95, 1, 1.08)), col.darkened(0.12))
			_head(_box(Vector3(0.07, 0.042, 0.012)), _hat(0, c.y + 0.072, c.z + 0.122, Vector3(-38, 0, 0)), col2)
			_head(_sph(0.016, 5, 2), _hat(0, c.y + 0.14, c.z - 0.02), col.darkened(0.2))
		"cowboy":
			_head(_cyl(0.255, 0.255, 0.016, 12), _hat(0, c.y + 0.065, c.z, Vector3.ZERO, Vector3(1, 1, 0.9)), col)
			_head(_cyl(0.10, 0.118, 0.13, 8), _hat(0, c.y + 0.135, c.z), col)
			_head(_cyl(0.12, 0.12, 0.026, 8), _hat(0, c.y + 0.085, c.z), col.darkened(0.45))
		"sunhat":
			_head(_cyl(0.24, 0.24, 0.014, 12), _hat(0, c.y + 0.07, c.z), col)
			_head(_sph(0.132, 10, 4, true), _hat(0, c.y + 0.065, c.z, Vector3.ZERO, Vector3(1, 0.85, 1)), col)
			_head(_cyl(0.134, 0.134, 0.025, 10), _hat(0, c.y + 0.085, c.z), Color(0.55, 0.25, 0.18))
		"campaign":
			# Wide flat brim, tall crown with the four "Montana" dents, a band.
			_head(_cyl(0.27, 0.27, 0.014, 14), _hat(0, c.y + 0.07, c.z), col)
			_head(_cyl(0.085, 0.125, 0.15, 8), _hat(0, c.y + 0.145, c.z), col)
			_head(_cyl(0.127, 0.127, 0.03, 8), _hat(0, c.y + 0.09, c.z), col2)
			for k in 4:
				var a = k * PI * 0.5 + PI * 0.25
				_head(_box(Vector3(0.05, 0.04, 0.02)), _hat(sin(a) * 0.07, c.y + 0.2, c.z + cos(a) * 0.07, Vector3(0, rad_to_deg(a), 0)), col.darkened(0.25))
		"beanie":
			_head(_sph(0.145, 10, 4, true), _hat(c.x, c.y + 0.02, c.z - 0.004, Vector3(-15, 0, 0), Vector3(1.0, 1.0, 1.06)), col)
			_head(_cyl(0.147, 0.147, 0.045, 10), _hat(c.x, c.y + 0.035, c.z - 0.004, Vector3(-15, 0, 0), Vector3(1, 1, 1.06)), col.darkened(0.15))
			_head(_sph(0.038, 6, 3), _hat(0, c.y + 0.17, c.z - 0.03), col2)


func _finish(look: Dictionary) -> Dictionary:
	# Flat-shade: de-index so every face has its own normal (low-poly look).
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	bones.resize(_b.size() * 4)
	weights.resize(_b.size() * 4)
	for i in _b.size():
		bones[i * 4] = _b[i]
		weights[i * 4] = 1.0
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material())

	var skin := Skin.new()
	var rest_local := []
	for i in BONE_NAMES.size():
		var p = BONE_PARENTS[i]
		var local = _rests[i] - (_rests[p] if p >= 0 else Vector3.ZERO)
		rest_local.append(Transform3D(Basis.IDENTITY, local))
		skin.add_named_bind(BONE_NAMES[i], Transform3D(Basis.IDENTITY, -_rests[i]))

	var rig = {
		"thigh": (_rests[SH_L] - _rests[TH_L]).length(),
		"shin": (_rests[FT_L] - _rests[SH_L]).length(),
		"ankle": _rests[FT_L].y,
		"foot_x": _rests[FT_L].x,
		"hips": _rests[HIPS],
		"head": _rests[HEAD],
		"eye_height": _rests[EYES].y,
		"height": (_head_pivot + Vector3(0, 0.30, 0) * _hs).y,
		"left_busy": look["props"].has("bag"),
		"tris": _v.size() / 3,
	}
	var out = {"mesh": mesh, "skin": skin, "rest_local": rest_local, "rig": rig, "look": look}
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_c = PackedColorArray()
	_b = PackedInt32Array()
	return out


func _rig_rests():
	var u = {
		ROOT: Vector3(0, 0, 0), HIPS: Vector3(0, 0.90, 0), SPINE: Vector3(0, 1.0, 0),
		HEAD: Vector3(0, 1.43, 0),
		UA_L: Vector3(0.20, 1.375, 0), FA_L: Vector3(0.20, 1.115, 0),
		UA_R: Vector3(-0.20, 1.375, 0), FA_R: Vector3(-0.20, 1.115, 0),
		TH_L: Vector3(0.095, 0.875, 0), SH_L: Vector3(0.095, 0.475, 0), FT_L: Vector3(0.095, 0.075, 0),
		TH_R: Vector3(-0.095, 0.875, 0), SH_R: Vector3(-0.095, 0.475, 0), FT_R: Vector3(-0.095, 0.075, 0),
	}
	_rests = []
	_rests.resize(BONE_NAMES.size())
	for k in u:
		_rests[k] = u[k] * _sv
	_rests[EYES] = _rests[HEAD] + Vector3(0, 0.165, 0.10) * _hs


# --- Primitive helpers -----------------------------------------------------------

func _cyl(top: float, bottom: float, height: float, seg := 6) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = height
	m.radial_segments = seg
	m.rings = 0
	return m


func _sph(r: float, seg := 8, rings := 4, hemi := false) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * (1.0 if hemi else 2.0)
	m.radial_segments = seg
	m.rings = rings
	m.is_hemisphere = hemi
	return m


func _box(size: Vector3) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	return m


func _torus(inner: float, outer: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 8
	m.ring_segments = 3
	return m


## Body-space transform: unit-person position, scaled by the body scale.
func _at(x: float, y: float, z: float, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	var b = Basis.from_euler(rot_deg * (PI / 180.0)).scaled(scl)
	return Transform3D(Basis.from_scale(_sv) * b, Vector3(x, y, z) * _sv)


## Head-space transform (relative to the neck pivot), scaled by the head scale.
func _hat(x: float, y: float, z: float, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	var b = Basis.from_euler(rot_deg * (PI / 180.0)).scaled(scl)
	return Transform3D(b.scaled(Vector3.ONE * _hs), _head_pivot + Vector3(x, y, z) * _hs)


func _eye_xf(x: float, y: float, z: float, scl: Vector3) -> Transform3D:
	return Transform3D(Basis.from_scale(scl * _hs), _rests[EYES] + Vector3(x, y, z) * _hs)


func _body(prim: PrimitiveMesh, xf: Transform3D, col: Color, bone: int):
	if bone == SPINE:
		xf.origin.z *= _fz
	_part(prim, xf, col, bone)


func _head(prim: PrimitiveMesh, xf: Transform3D, col: Color, smooth := false):
	_part(prim, xf, col, HEAD, smooth)


func _part(prim: PrimitiveMesh, xf: Transform3D, col: Color, bone: int, smooth := false):
	var arr: Array = prim.get_mesh_arrays()
	var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var pi: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var nb: Basis = xf.basis.inverse().transposed()
	var flip = xf.basis.determinant() < 0.0
	var i = 0
	while i + 2 < pi.size():
		var ia = pi[i]
		var ib = pi[i + 1]
		var ic = pi[i + 2]
		if flip:
			var t = ib
			ib = ic
			ic = t
		var a = xf * pv[ia]
		var b = xf * pv[ib]
		var cc = xf * pv[ic]
		var face = (b - a).cross(cc - a)
		if face.length_squared() < 1e-14:
			i += 3
			continue
		face = face.normalized()
		var avg = nb * (pn[ia] + pn[ib] + pn[ic])
		if face.dot(avg) < 0.0:
			face = -face
		_v.append(a)
		_v.append(b)
		_v.append(cc)
		if smooth:
			_n.append((nb * pn[ia]).normalized())
			_n.append((nb * pn[ib]).normalized())
			_n.append((nb * pn[ic]).normalized())
		else:
			_n.append(face)
			_n.append(face)
			_n.append(face)
		for k in 3:
			_c.append(col)
			_b.append(bone)
		i += 3
