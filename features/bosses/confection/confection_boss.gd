extends "res://features/bosses/boss_base.gd"
## GUMBERT: Intern Moop's Experiment 9, "A Gumball Dispenser That Refills
## Itself". It refilled itself. Then it refilled itself with ambition. Nine
## metres of gumball machine that believes everyone is hungry and hops from
## island to island handing out gumballs at speed.
##   1 CANDY SHELL  Six peppermint plates round its base. It lobs gumballs
##                  (the chute glows first) and hops between islands: climb
##                  over the sprinkle wave when it lands.
##   2 THE GLOBE    The glass only takes real damage while the lid is open
##                  (it opens to refill after every hop). It also blows gum
##                  bubbles: grab one with the claw and carry it back into
##                  the glass for a big hit.
##   3 THE CRANK    Glass gone, it spins on the spot with two sprinkle jets.
##                  The crank on its back is the weak point, and only counts
##                  from behind: fly round with it.
## Beaten, it pops, shrinks to a metre, and apologises.

const Gates = preload("res://features/bosses/gates.gd")
const CandyData = preload("res://features/candy_city/candy_data.gd")

const PLATES := 6
const PLATE_HP := 7.0
const GLOBE_HP := 30.0
const CRANK_HP := 24.0
## Playtest (a sloppy pilot who mostly hits "the machine", not the part the
## pointer is on): one round in six did anything, the glass with its lid shut
## barely moved the bar, and a gumball every three seconds left no moment to
## set down and recharge: four minutes in, still on the glass, cell mostly
## under half. Now every hit on the machine counts for something, the lobs
## come slower and sting less, and a power cell drifts in all fight long.
const CLOSED_SCALE := 0.4          # globe damage with the lid shut
const HULL_SHARE := 0.35           # a hit anywhere else on the machine, passed to the part the phase is about
const BUBBLE_DAMAGE := 14.0
const LOB_COST := 9.0
const LOB_GAP_1 := 4.5             # seconds between gumballs, phase 1
const LOB_GAP_2 := 5.0
const CELL_EVERY := 14.0
const WAVE_COST := 16.0
const JET_COST := 8.0
const JET_LEN := 26.0
const PERCHES := ["plaza", "fizz", "picnic", "lab"]

const BARKS := {
	"start": "Gumbert: HELLO, CUSTOMER! YOU LOOK HUNGRY! EVERYONE LOOKS HUNGRY!",
	"lob": "Gumbert: ONE GUMBALL! NO CHARGE! HOLD STILL!",
	"plate": "Gumbert: MY PEPPERMINT! THAT IS LOAD-BEARING PEPPERMINT!",
	"hop": "Gumbert: RELOCATING TO SERVE YOU BETTER!",
	"lid": "Gumbert: REFILLING! PLEASE DO NOT LOOK AT MY GUMBALLS!",
	"bubble": "Gumbert: THAT IS MY BUBBLE! I WAS SAVING THAT!",
	"glass": "Gumbert: I AM NOW AN OPEN-PLAN DISPENSER!",
	"crank": "Gumbert: DO NOT TURN MY CRANK! ONLY I TURN MY CRANK!",
	"paint": "Gumbert: WHO TURNED THE LIGHTS PINK?",
	"shock": "Gumbert: BZZZT. ONE MOMENT. REBOOTING GENEROSITY.",
}

var model: Node3D
var squash: Node3D
var plates: Array = []
var globe: StaticBody3D
var globe_mesh: MeshInstance3D
var lid: Node3D
var crank: StaticBody3D
var chute_mat: StandardMaterial3D
var jets: Node3D
var perch := 0
var perch_y := 0.0
var hop_t := 9.0
var hop := -1.0                 # < 0 not hopping; else progress 0..1
var hop_from := Vector3.ZERO
var hop_to := Vector3.ZERO
var crouch := 0.0
var lob_t := 3.0
var tell := 0.0
var lid_open := 0.0
var stun := 0.0
var blind := 0.0
var waves: Array = []
var bubbles: Array = []
var bubble_t := 4.0
var jet_cd := 0.0
var yaw := 0.0
var outro := 8.0
var plates_down := 0
var _said := {}
var _little: Node3D = null
var _cell_t := 12.0


func begin() -> void:
	phases = 3
	leash = 190.0
	bar_label = "GUMBERT"
	_build()
	model.global_position = _perch_pos(0)
	hint = "Shoot the six peppermint plates off its base (a hit anywhere on it helps a little). Keep moving when the chute glows."
	mgr.toast(BARKS.start, 3.5)


func _perch_pos(i: int) -> Vector3:
	var isl = CandyData.ISLANDS[PERCHES[i % PERCHES.size()]]
	return mgr.city(isl[0]) + Vector3(0, 6.0, 0)


func _build() -> void:
	model = Node3D.new()
	model.name = "gumbert"
	add_child(model)
	model.top_level = true
	squash = Node3D.new()
	model.add_child(squash)
	var red = mat(Color(0.9, 0.12, 0.18))
	var chrome = mat(Color(0.85, 0.85, 0.9), 0.0, 0.9)
	cyl(squash, 2.6, 3.1, 3.2, Vector3(0, 1.6, 0), red, Vector3.ZERO, 20)
	cyl(squash, 2.9, 2.9, 0.3, Vector3(0, 3.3, 0), chrome, Vector3.ZERO, 20)
	globe_mesh = ball(squash, 3.2, Vector3(0, 6.2, 0), mat(Color(0.8, 0.95, 1.0), 0.0, 0.3, 0.3), Vector3.ONE, 20)
	# Gumballs inside the glass (one multimesh).
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var gb = SphereMesh.new()
	gb.radius = 0.42
	gb.height = 0.84
	gb.radial_segments = 8
	gb.rings = 4
	var gm = StandardMaterial3D.new()
	gm.vertex_color_use_as_albedo = true
	gm.roughness = 0.3
	gb.material = gm
	mm.mesh = gb
	mm.instance_count = 90
	var rng = RandomNumberGenerator.new()
	rng.seed = 99
	for i in 90:
		var d = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 0.25), rng.randf_range(-1, 1)).normalized() * rng.randf_range(0.6, 2.6)
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(0, 6.2, 0) + d))
		mm.set_instance_color(i, Color.from_hsv(rng.randf(), 0.75, 1.0))
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.name = "gumballs"
	squash.add_child(mmi)
	lid = Node3D.new()
	lid.position = Vector3(0, 9.2, 0)
	squash.add_child(lid)
	cyl(lid, 1.2, 2.2, 0.9, Vector3(0, 0.45, 0), red, Vector3.ZERO, 20)
	ball(lid, 0.5, Vector3(0, 1.1, 0), chrome)
	# Face: two eyes and a coin-slot mouth on the base, and the chute.
	for sx in [-1.0, 1.0]:
		ball(squash, 0.5, Vector3(sx * 0.9, 2.3, -2.6), mat(Color(1, 1, 1)))
		ball(squash, 0.24, Vector3(sx * 0.9, 2.3, -3.0), mat(Color(0.05, 0.05, 0.05)))
	box(squash, Vector3(1.4, 0.22, 0.2), Vector3(0, 1.4, -2.95), mat(Color(0.08, 0.08, 0.08)))
	chute_mat = mat(Color(0.85, 0.85, 0.9), 0.0, 0.9)
	box(squash, Vector3(1.2, 0.8, 0.9), Vector3(0, 0.55, -3.1), chute_mat)
	sign3d(squash, "GUMBERT\n1¢  (free today!)", Vector3(0, 3.9, -2.95), 0.02, Color(1.0, 0.95, 0.6)).rotation_degrees.y = 180.0
	# Peppermint plates.
	for i in PLATES:
		var a = TAU * i / PLATES + 0.52
		var xf = Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(cos(a) * 3.3, 1.7, sin(a) * 3.3))
		var p = Hit.make(self, model, box_shape(Vector3(2.4, 2.8, 0.9)), xf, "plate", PLATE_HP)
		p.index = i
		cyl(p, 1.25, 1.25, 0.35, Vector3.ZERO, mat(Color(1, 1, 1)), Vector3(90, 0, 0), 14)
		for k in 4:
			box(p, Vector3(0.3, 2.3, 0.37), Vector3.ZERO, mat(Color(0.95, 0.15, 0.25)), Vector3(0, 0, k * 45.0))
		plates.append(p)
	globe = Hit.make(self, model, sphere_shape(3.2), Transform3D(Basis(), Vector3(0, 6.2, 0)), "globe", GLOBE_HP)
	globe.shockable()
	# The red base behind the plates: once a plate is gone, what is behind it
	# still counts.
	var base_shape = CylinderShape3D.new()
	base_shape.radius = 2.7
	base_shape.height = 3.2
	Hit.make(self, model, base_shape, Transform3D(Basis(), Vector3(0, 1.6, 0)), "hull")
	crank = Hit.make(self, model, sphere_shape(1.0), Transform3D(Basis(), Vector3(0, 2.0, 3.5)), "crank", CRANK_HP)
	crank.set_on(false)
	cyl(crank, 0.25, 0.25, 1.4, Vector3(0, 0, -0.5), chrome, Vector3(90, 0, 0))
	box(crank, Vector3(1.6, 0.3, 0.3), Vector3(0, 0, 0.2), chrome)
	ball(crank, 0.4, Vector3(0.8, 0, 0.2), mat(Color(1.0, 0.85, 0.2), 1.5))
	# Sprinkle jets (phase 3).
	jets = Node3D.new()
	jets.position = Vector3(0, 2.2, 0)
	jets.visible = false
	model.add_child(jets)
	for sx in [-1.0, 1.0]:
		cyl(jets, 0.5, 0.25, JET_LEN, Vector3(sx * (JET_LEN * 0.5 + 2.5), 0, 0), mat(Color(1.0, 0.5, 0.85), 3.0, 0.0, 0.6), Vector3(0, 0, 90.0 * sx), 8)


func target() -> Vector3:
	if not is_instance_valid(model):
		return origin
	match phase:
		1:
			for p in plates:
				if p.hp > 0.0:
					return p.global_position
		2:
			return globe.global_position
		3:
			return crank.global_position
	return model.global_position


func _bark(k: String) -> void:
	if _said.has(k):
		return
	_said[k] = true
	mgr.toast(BARKS[k], 3.0)


func tick(delta: float) -> void:
	call = ""
	_cell_t -= delta
	if _cell_t <= 0.0:
		_cell_t = CELL_EVERY
		drop_cell(dpos() + Vector3(randf_range(-5.0, 5.0), 3.0, randf_range(-5.0, 5.0)))
	stun = maxf(stun - delta, 0.0)
	blind = maxf(blind - delta, 0.0)
	var dp = dpos()
	# Facing: the chute follows the pilot (phase 3: it just spins).
	if phase == 3:
		yaw += delta * 0.75
	elif hop < 0.0:
		var to = dp - model.global_position
		yaw = lerp_angle(yaw, atan2(-to.x, -to.z), 1.0 - exp(-delta * 1.5))
	model.global_basis = Basis(Vector3.UP, yaw)
	_hopping(delta)
	_waves(delta, dp)
	if phase < 3 and stun <= 0.0 and hop < 0.0:
		_lobs(delta, dp)
	if phase == 2:
		_lid_and_bubbles(delta)
	if phase == 3:
		_jets(delta, dp)
	var done = 0.0
	match phase:
		1:
			var left = 0.0
			for p in plates:
				left += maxf(p.hp, 0.0)
			done = 0.35 * (1.0 - left / (PLATES * PLATE_HP))      # every hit moves the bar
		2:
			done = 0.35 + 0.4 * (1.0 - globe.hp / GLOBE_HP)
		3:
			done = 0.75 + 0.25 * (1.0 - crank.hp / CRANK_HP)
	progress = 1.0 - done


# --- Hops and the sprinkle wave ---------------------------------------------------------

func _hopping(delta: float) -> void:
	if phase == 3:
		squash.scale = Vector3.ONE
		return
	if hop >= 0.0:
		hop += delta / 2.2
		var k = clampf(hop, 0.0, 1.0)
		model.global_position = hop_from.lerp(hop_to, k) + Vector3(0, sin(k * PI) * 16.0, 0)
		squash.scale = Vector3(0.9, 1.15, 0.9)
		call = "HOP! Climb above the sprinkle wave when it lands!"
		if hop >= 1.0:
			hop = -1.0
			squash.scale = Vector3.ONE
			_land_wave()
			if phase == 2:
				lid_open = 5.5
				_bark("lid")
		return
	if stun > 0.0:
		return
	if crouch > 0.0:
		crouch -= delta
		squash.scale = Vector3(1.12, 0.8, 1.12)
		call = "It is crouching: a hop is coming."
		if crouch <= 0.0:
			perch += 1
			hop = 0.0
			hop_from = model.global_position
			hop_to = _perch_pos(perch)
			_bark("hop")
		return
	hop_t -= delta
	if hop_t <= 0.0:
		hop_t = 12.0 if phase == 1 else 10.0
		crouch = 1.0
		Sfx.play3d(self, "beep", model.global_position, 0.0, 0.6, 160.0)


func _land_wave() -> void:
	var n = Node3D.new()
	add_child(n)
	n.top_level = true
	n.global_position = model.global_position + Vector3(0, 0.3, 0)
	torus(n, 0.8, 1.0, Vector3.ZERO, mat(Color(1.0, 0.6, 0.85), 2.5, 0.0, 0.7))
	waves.append({"n": n, "r": 3.0, "hit": false})
	Sfx.play3d(self, "tonk", n.global_position, 4.0, 0.5, 200.0)


func _waves(delta: float, dp: Vector3) -> void:
	var i = waves.size() - 1
	while i >= 0:
		var w = waves[i]
		w.r += 13.0 * delta
		w.n.scale = Vector3(w.r, 1.5, w.r)
		var c: Vector3 = w.n.global_position
		var flat = Vector2(dp.x - c.x, dp.z - c.z).length()
		if not w.hit and absf(flat - w.r) < 1.2 and absf(dp.y - c.y) < 2.6 and sees_drone(c + Vector3(0, 1.5, 0)):
			w.hit = true
			hurt_drone(WAVE_COST, Vector3(0, 6.0, 0), "Sprinkle wave! Climb over the next one.")
		if w.r > 34.0:
			w.n.queue_free()
			waves.remove_at(i)
		i -= 1


# --- Gumballs ---------------------------------------------------------------------------

func _lobs(delta: float, dp: Vector3) -> void:
	chute_mat.emission_enabled = tell > 0.0
	chute_mat.emission = Color(1.0, 0.8, 0.2)
	chute_mat.emission_energy_multiplier = 5.0
	if tell > 0.0:
		tell -= delta
		call = "Chute glowing: gumball incoming! Keep moving!"
		if tell <= 0.0:
			_lob(dp)
		return
	lob_t -= delta
	if lob_t <= 0.0:
		lob_t = LOB_GAP_1 if phase == 1 else LOB_GAP_2
		tell = 0.9
		_bark("lob")
		Sfx.play3d(self, "beep", model.global_position, 0.0, 1.1, 160.0)


func _lob(dp: Vector3) -> void:
	var from = model.global_transform * Vector3(0, 0.6, -3.6)
	var aim = dp + drone.linear_velocity * 0.6
	if blind > 0.0:
		aim += Vector3(randf_range(-14, 14), randf_range(-4, 8), randf_range(-14, 14))
	# A lob: pick the flight time from the distance, solve for the velocity.
	var t = clampf(from.distance_to(aim) / 17.0, 0.8, 2.6)
	var g = 9.0
	var v = (aim - from) / t + Vector3(0, 0.5 * g * t, 0)
	var n = Node3D.new()
	ball(n, 0.8, Vector3.ZERO, mat(Color.from_hsv(randf(), 0.75, 1.0), 0.6), Vector3.ONE, 10)
	Sfx.play3d(self, "pop", from, 2.0, 0.6, 160.0)
	throw(n, from, v, g, 1.7, t + 1.2, func(_at):
		hurt_drone(LOB_COST, Vector3(0, -2.0, 0), "SPLAT. Bubble gum in the props."),
		func(at): burst(at, Color(1.0, 0.6, 0.85), 14, 5.0))


# --- Phase 2: the lid and the bubbles -----------------------------------------------------

func _lid_and_bubbles(delta: float) -> void:
	lid_open = maxf(lid_open - delta, 0.0)
	lid.position.y = lerpf(lid.position.y, 11.2 if lid_open > 0.0 else 9.2, 1.0 - exp(-delta * 6.0))
	if lid_open > 0.0:
		call = "Lid open: shoot the globe!  %.1f" % lid_open
	bubble_t -= delta
	if bubble_t <= 0.0 and bubbles.size() < 3 and hop < 0.0:
		bubble_t = 7.0
		var b = Hit.make(self, self, sphere_shape(0.8), Transform3D.IDENTITY, "bubble")
		b.top_level = true
		b.grabbable(0.3)
		ball(b, 0.7, Vector3.ZERO, mat(Color(1.0, 0.55, 0.8), 0.8, 0.0, 0.6))
		var a = randf() * TAU
		b.global_position = globe.global_position + Vector3(cos(a) * 9.0, randf_range(-2.0, 2.0), sin(a) * 9.0)
		bubbles.append(b)
	var i = bubbles.size() - 1
	while i >= 0:
		var b = bubbles[i]
		if not b.held:
			b.global_position.y += sin(time * 2.0 + i) * 0.4 * delta
		elif b.global_position.distance_to(globe.global_position) < 4.6:
			_bark("bubble")
			burst(b.global_position, Color(1.0, 0.55, 0.8), 30, 7.0)
			b.queue_free()
			bubbles.remove_at(i)
			_hurt_globe(BUBBLE_DAMAGE)
		i -= 1


func on_part_released(part, _drone, _velocity: Vector3) -> void:
	# Let go close enough and it still counts (a throw).
	if part in bubbles and part.global_position.distance_to(globe.global_position) < 7.0:
		burst(part.global_position, Color(1.0, 0.55, 0.8), 30, 7.0)
		bubbles.erase(part)
		part.queue_free()
		_hurt_globe(BUBBLE_DAMAGE)


func _hurt_globe(amount: float) -> void:
	if phase != 2 or over:
		return
	globe.hp -= amount
	if globe.hp > 0.0:
		return
	globe.hp = 0.0
	globe.set_on(false)
	globe_mesh.visible = false
	lid.visible = false
	var gbs = squash.get_node_or_null("gumballs")
	if gbs:
		gbs.visible = false
	for b in bubbles:
		b.queue_free()
	bubbles.clear()
	burst(globe.global_position, Color(0.8, 0.95, 1.0), 60, 12.0)
	drop_cell(dpos() + Vector3(0, 2.0, 0), 35.0)
	mgr.toast(BARKS.glass, 3.5)
	crank.set_on(true)
	jets.visible = true
	set_phase(3, "It spins with two sprinkle jets. Get behind it and shoot the crank on its back.")
	hint = "Fly over or under the pink jets and keep shooting: the crank on its back, hit from behind, takes the most."


# --- Phase 3: jets --------------------------------------------------------------------------

func _jets(delta: float, dp: Vector3) -> void:
	jet_cd = maxf(jet_cd - delta, 0.0)
	var local = model.global_transform.affine_inverse() * dp
	if absf(local.x) > 2.5 and absf(local.x) < JET_LEN + 2.5 and absf(local.z) < 1.7 and absf(local.y - 2.2) < 1.7:
		call = "In the sprinkle jet! Go over or under!"
		if jet_cd <= 0.0 and sees_drone(model.global_position + Vector3(0, 2.2, 0)):
			jet_cd = 0.7
			hurt_drone(JET_COST, Vector3.ZERO, "")
	elif local.z < 1.0:
		call = "The crank is on its BACK. Fly round behind it."


# --- Getting hit ------------------------------------------------------------------------

func on_part_hit(part, amount: float) -> void:
	if over:
		return
	var kind: String = part.part_kind
	# Anything that is not what this phase is about is just "the machine":
	# a share of the hit goes to the part that is.
	if (kind == "globe" and phase != 2) or (kind == "plate" and part.hp <= 0.0):
		kind = "hull"
	match kind:
		"hull":
			Sfx.play3d(self, "tonk", part.global_position, -6.0, 1.6, 120.0)
			match phase:
				1:
					for p in plates:
						if p.hp > 0.0:
							on_part_hit(p, amount * HULL_SHARE)
							break
				2:
					_hurt_globe(amount * HULL_SHARE)
				3:
					_hurt_crank(amount * HULL_SHARE)
		"plate":
			part.hp -= amount
			if part.hp > 0.0:
				burst(part.global_position, Color(1.0, 0.3, 0.35), 5, 3.0)
				return
			part.set_on(false)
			part.visible = false
			plates_down += 1
			burst(part.global_position, Color(1.0, 0.3, 0.35), 20, 7.0)
			_bark("plate")
			if plates_down % 2 == 0:
				drop_cell(dpos() + Vector3(0, 2.0, 0), 30.0)
			if plates_down >= PLATES:
				hop_t = 2.0
				set_phase(2, "Shell off! The glass only cracks while the lid is open: after every hop.")
				hint = "Shoot the globe: it cracks fastest while its lid is open (after each hop). Or grab a gum bubble with the claw and carry it into the glass."
		"globe":
			_hurt_globe(amount * (1.0 if lid_open > 0.0 else CLOSED_SCALE))
			if lid_open <= 0.0:
				Sfx.play3d(self, "glass", part.global_position, -8.0, 1.6, 120.0)
		"crank":
			if phase != 3:
				return
			var local = model.global_transform.affine_inverse() * dpos()
			if local.z < 1.0:
				# From the front or the side it is only a glancing hit.
				Sfx.play3d(self, "tonk", part.global_position, -4.0, 1.6, 120.0)
				amount *= HULL_SHARE
			_hurt_crank(amount)
		"bubble":
			burst(part.global_position, Color(1.0, 0.55, 0.8), 12, 4.0)
			bubbles.erase(part)
			part.queue_free()


func _hurt_crank(amount: float) -> void:
	if phase != 3 or over:
		return
	crank.hp -= amount
	_bark("crank")
	burst(crank.global_position, Color(1.0, 0.85, 0.2), 6, 4.0)
	if crank.hp <= 0.0:
		_pop()


func on_part_shock(_part, _strength: float) -> void:
	stun = 4.0
	tell = 0.0
	crouch = 0.0
	if phase == 2:
		lid_open = maxf(lid_open, 4.0)
	_bark("shock")


func on_part_paint(_part, _point: Vector3, _color: Color) -> void:
	blind = 7.0
	_bark("paint")


func _pop() -> void:
	crank.hp = 0.0
	burst(model.global_position + Vector3(0, 4, 0), Color(1.0, 0.4, 0.5), 80, 16.0)
	burst(model.global_position + Vector3(0, 6, 0), Color(0.4, 0.8, 1.0), 80, 14.0)
	var at = model.global_position
	model.visible = false
	crank.set_on(false)
	for w in waves:
		w.n.queue_free()
	waves.clear()
	_little = Node3D.new()
	add_child(_little)
	_little.top_level = true
	_little.global_position = at
	Gates.little_gumbert(_little)
	sign3d(_little, "sorry", Vector3(0, 1.7, 0), 0.008, Color(1.0, 0.8, 0.9), true)
	for i in 5:
		drop_cell(at + Vector3(randf_range(-4, 4), randf_range(1, 4), randf_range(-4, 4)), 12.0)
	win()


func _process(delta: float) -> void:
	if over and _little != null and is_instance_valid(_little):
		_little.rotate_y(delta * 2.0)
