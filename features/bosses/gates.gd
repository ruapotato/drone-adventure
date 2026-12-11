extends Node3D
## The short story gates that follow each boss: one small job that needs the
## tool the boss just handed over (bosses.gd GATES). Built by bosses.gd when
## the pilot is near the place the story step points at, freed when done.
##
## What each one listens for (the tools' contracts):
##   claw_fuse     a "grabbable" body (claw_mass 0.1): carried to the relay pad
##   shock_gate    a "shockable" body: shock_hit(drone, strength) once
##   paint_mast    three bodies with paint_hit(point, normal, color)
##   grapple_gate  a "grabbable" body, claw_mass 4.0 (over the plain claw's
##                 0.6 limit: only the Anti-Grav Grapple lifts it), carried to
##                 Intern Moop
##   darts_gate    six fast bodies with `life` (world.hurt, 2 hp each): damage
##                 counts only while inventory["using"] is the Homing Darts
## (toss_gate has no object: bigfoot/squatch_call.gd completes it.)

const Base = preload("res://features/bosses/boss_base.gd")
const Hit = preload("res://features/bosses/boss_hit.gd")
const CandyData = preload("res://features/candy_city/candy_data.gd")
const Sfx = preload("res://features/wanted/sfx.gd")

const DELIVER_R := 4.5
const PANELS := 3
const GNATS := 6
const GNAT_HP := 2.0
const STALL := 40.0

var mgr: Node = null
var drone: RigidBody3D = null
var kind := ""

var _claw_hint := 2.0
var item: StaticBody3D = null      # the carried thing (claw_fuse, grapple_gate)
var dest := Vector3.ZERO
var parts: Array = []              # panels / gnats still to do
var count := 0
var _vel := Vector3.ZERO
var _resting := true
var _t := 0.0
var _nag := 0.0
var _done_t := -1.0
var _finished := false             # reported to the manager: nothing more to do
var _beacon: Node3D = null
var _sign: Label3D = null
var _tired := false                # darts_gate safety valve: any weapon counts
var _stall := 0.0


func label() -> String:
	match kind:
		"claw_fuse":
			return "Relay pad" if _held() else "Booster"
		"grapple_gate":
			return "Intern Moop" if _held() else "Gumbert"
	return str(mgr.GATES[kind].label)


func target() -> Vector3:
	if item != null and is_instance_valid(item):
		return dest if _held() else item.global_position + Vector3(0, 0.6, 0)
	for p in parts:
		if is_instance_valid(p):
			return p.global_position
	return global_position


func busy() -> bool:
	return _done_t > 0.0


func _held() -> bool:
	return item != null and is_instance_valid(item) and (item.held or (drone.has_meta("claw_holding") and drone.get_meta("claw_holding") == item))


func build() -> void:
	var at = global_position
	match kind:
		"claw_fuse":
			# The relay's signal booster, shaken loose, lying in the grass.
			dest = at
			var off = Vector3(17, 0, 13)
			var g = mgr.ground_y(at.x + off.x, at.z + off.z, at.y - 2.0)
			item = Hit.make(self, self, Base.sphere_shape(0.45), Transform3D(Basis(), Vector3.ZERO), "booster")
			item.top_level = true
			item.global_position = Vector3(at.x + off.x, g + 0.35, at.z + off.z)
			item.grabbable(0.1)
			Base.cyl(item, 0.16, 0.16, 0.5, Vector3.ZERO, Base.mat(Color(0.85, 0.85, 0.9), 0.0, 0.8), Vector3(0, 0, 90))
			Base.cyl(item, 0.2, 0.2, 0.08, Vector3(-0.2, 0, 0), Base.mat(Color(1.0, 0.3, 0.2), 1.5), Vector3(0, 0, 90))
			Base.cyl(item, 0.2, 0.2, 0.08, Vector3(0.2, 0, 0), Base.mat(Color(1.0, 0.3, 0.2), 1.5), Vector3(0, 0, 90))
			Base.sign3d(item, "SIGNAL BOOSTER\ngrab me (claw)", Vector3(0, 0.75, 0), 0.006, Color(1.0, 0.85, 0.4), true)
			_light(item, Color(1.0, 0.5, 0.3))
			_ring(dest, Color(1.0, 0.85, 0.4))
		"grapple_gate":
			# Gumbert after the fight: one metre tall, sorry, and four kilos.
			var m = CandyData.FOLK[2].pos      # Intern Moop
			dest = mgr.city(m) + Vector3(3.0, 1.0, 3.0)
			item = Hit.make(self, self, Base.sphere_shape(0.7), Transform3D(Basis(), Vector3.ZERO), "gumbert")
			item.top_level = true
			item.global_position = at
			item.grabbable(4.0)
			# His feet are his origin: he hangs wholly under the drone (he used
			# to hang by his middle, with the pilot's lens inside his globe).
			item.set_meta("claw_top", 1.4)
			item.set_meta("claw_name", "Gumbert")
			item.get_child(0).position.y = 0.65
			little_gumbert(item)
			_sign = Base.sign3d(item, "GUMBERT\n(4 kg of regret)", Vector3(0, 1.5, 0), 0.007, Color(1.0, 0.7, 0.85), true)
			_light(item, Color(1.0, 0.5, 0.7))
			_ring(dest, Color(1.0, 0.6, 0.8))
		"shock_gate":
			# Gus's relay buoy at the rim of the Sinkhole: flat battery.
			var b = Hit.make(self, self, Base.sphere_shape(0.9), Transform3D(Basis(), Vector3.ZERO), "buoy")
			b.shockable()
			parts.append(b)
			Base.cyl(b, 0.35, 0.5, 1.0, Vector3.ZERO, Base.mat(Color(0.9, 0.55, 0.15)))
			Base.cyl(b, 0.03, 0.03, 1.2, Vector3(0, 1.0, 0), Base.mat(Color(0.8, 0.8, 0.85), 0.0, 0.8))
			Base.ball(b, 0.14, Vector3(0, 1.65, 0), Base.mat(Color(0.25, 0.05, 0.05)))
			Base.cyl(b, 0.04, 0.04, 3.0, Vector3(0, -2.0, 0), Base.mat(Color(0.3, 0.3, 0.32)))
			Base.sign3d(b, "RELAY BUOY\nbattery flat. needs a jolt.", Vector3(0, 2.3, 0), 0.007, Color(0.5, 0.9, 1.0), true)
		"paint_mast":
			for i in PANELS:
				var a = TAU * i / PANELS + 0.5
				var p = Hit.make(self, self, Base.box_shape(Vector3(2.4, 2.4, 0.4)), Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(cos(a) * 9.0, 1.5 + i * 1.5, sin(a) * 9.0)), "panel")
				p.index = i
				parts.append(p)
				Base.box(p, Vector3(2.4, 2.4, 0.12), Vector3.ZERO, Base.mat(Color(0.92, 0.92, 0.95)))
				Base.torus(p, 0.7, 0.85, Vector3(0, 0, 0.08), Base.mat(Color(0.2, 0.2, 0.25)), Vector3(90, 0, 0))
				Base.sign3d(p, "PAINT ME", Vector3(0, 1.5, 0), 0.008, Color(1.0, 0.5, 0.8), true)
		"darts_gate":
			for i in GNATS:
				var gn = Hit.make(self, self, Base.sphere_shape(0.55), Transform3D(Basis(), Vector3.ZERO), "gnat", GNAT_HP)
				gn.index = i
				parts.append(gn)
				Base.ball(gn, 0.28, Vector3.ZERO, Base.mat(Color(0.75, 0.2, 0.9), 2.5))
				Base.box(gn, Vector3(0.9, 0.02, 0.2), Vector3(0, 0.1, 0), Base.mat(Color(0.9, 0.8, 1.0), 0.5, 0.0, 0.6))
			_place_gnats(0.0)


func _light(parent: Node3D, col: Color) -> void:
	var l = OmniLight3D.new()
	l.light_color = col
	l.light_energy = 1.5
	l.omni_range = 5.0
	l.shadow_enabled = false
	l.position.y = 0.6
	parent.add_child(l)


func _ring(at: Vector3, col: Color) -> void:
	_beacon = Node3D.new()
	add_child(_beacon)
	_beacon.top_level = true
	_beacon.global_position = at
	Base.torus(_beacon, DELIVER_R - 0.3, DELIVER_R - 0.1, Vector3.ZERO, Base.mat(col, 2.0))
	Base.sign3d(_beacon, "DROP IT HERE", Vector3(0, 1.6, 0), 0.008, col, true)


## The small, friendly Gumbert (also what the boss shrinks into).
static func little_gumbert(parent: Node3D) -> void:
	var red = Base.mat(Color(0.9, 0.15, 0.2))
	Base.cyl(parent, 0.34, 0.42, 0.5, Vector3(0, 0.25, 0), red)
	Base.ball(parent, 0.42, Vector3(0, 0.85, 0), Base.mat(Color(0.8, 0.95, 1.0), 0.0, 0.2, 0.35))
	Base.cyl(parent, 0.2, 0.3, 0.12, Vector3(0, 1.28, 0), red)
	var rng = RandomNumberGenerator.new()
	rng.seed = 9
	for i in 9:
		Base.ball(parent, 0.1, Vector3(rng.randf_range(-0.22, 0.22), 0.62 + rng.randf() * 0.3, rng.randf_range(-0.22, 0.22)),
			Base.mat(Color.from_hsv(rng.randf(), 0.7, 1.0)), Vector3.ONE, 8)
	for sx in [-0.12, 0.12]:
		Base.ball(parent, 0.05, Vector3(sx, 0.36, 0.38), Base.mat(Color(1, 1, 1)), Vector3.ONE, 8)
		Base.ball(parent, 0.025, Vector3(sx, 0.36, 0.42), Base.mat(Color(0.05, 0.05, 0.05)), Vector3.ONE, 6)
	Base.box(parent, Vector3(0.16, 0.03, 0.02), Vector3(0, 0.22, 0.41), Base.mat(Color(0.1, 0.1, 0.1)))


func _place_gnats(t: float) -> void:
	for gn in parts:
		if not is_instance_valid(gn):
			continue
		var i = gn.index
		var a = t * (1.5 + 0.12 * i) * (1.0 if i % 2 == 0 else -1.0) + i * 1.05
		gn.position = Vector3(cos(a) * 11.0, 4.0 + sin(t * 2.1 + i) * 2.5 + i * 0.6, sin(a) * 11.0)


func _physics_process(delta: float) -> void:
	_t += delta
	_nag = maxf(_nag - delta, 0.0)
	if _finished:
		return
	if _done_t > 0.0:
		_done_t -= delta
		if _done_t <= 0.0:
			# Once: the booster lying on its pad used to "complete" again every
			# 0.6 s, so busy() was nearly always true, the manager could not
			# free this gate, and no later gate (the buoy...) was ever built.
			_finished = true
			if kind == "darts_gate":
				get_tree().call_group("wanted", "clear_heat", "")
			mgr.finish_gate(kind)
		return
	if kind == "darts_gate":
		_place_gnats(_t * (0.4 if _tired else 1.0))
		_tire_check(delta)
	if item == null or not is_instance_valid(item):
		return
	# Nobody has been told how to change tools yet when the first of these
	# comes up: say it, with the real button, until the claw is out.
	_claw_hint -= delta
	if _claw_hint <= 0.0 and not _held() and drone != null and is_instance_valid(drone) \
			and str(drone.inventory.get("using", "gun")) != "claw" \
			and drone.global_position.distance_to(item.global_position) < 30.0:
		_claw_hint = 7.0
		mgr.toast(preload("res://features/frontend/prompts.gd").fmt(
			"Change tool with [weapon_next] until it says Grabber Claw. Then aim at it and press [fire]."), 5.0)
	# The carried thing: the claw moves it while it is held; let go, it falls.
	if _sign != null:
		_sign.visible = not _held()      # (held, it would hang right in front of the lens)
	if _held():
		_resting = false
		_vel = Vector3.ZERO
	elif not _resting:
		_vel.y -= 9.8 * delta
		item.global_position += _vel * delta
		var floor_y = _floor_under(item.global_position)
		var rest = 0.35 if kind == "claw_fuse" else 0.02       # (Gumbert's origin is his feet)
		if item.global_position.y <= floor_y + rest:
			item.global_position.y = floor_y + rest
			_vel = Vector3.ZERO
			_resting = true
		elif item.global_position.y < dest.y - 60.0:
			# Dropped off the edge of the world (or the city): back where it was.
			item.global_position = global_position
			_resting = true
			mgr.toast("It fell a long way. It is back where you found it.", 3.0)
	if item.global_position.distance_to(dest) < DELIVER_R and not _held():
		_complete()


## Safety valve: forty seconds beside the gnats with the darts out and not
## one more down (the darts cannot find them, or the cell is flat), and the
## gnats wear out: they slow down and anything hits them. Never a dead end.
func _tire_check(delta: float) -> void:
	if _tired:
		return
	if str(drone.inventory.get("using", "")) == str(mgr.TOOLS.darts[0]) and drone.global_position.distance_to(global_position) < 70.0:
		_stall += delta
	if _stall >= STALL:
		_tired = true
		mgr.toast("The gnats are wearing themselves out. They have slowed down: anything will hit them now.", 4.5)


func _floor_under(p: Vector3) -> float:
	var q = PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p + Vector3(0, -80, 0), 1)
	q.exclude = [drone.get_rid()]
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if not hit.is_empty() else -INF


func _complete() -> void:
	if _done_t > 0.0 or _finished:
		return
	_done_t = 0.6
	if kind == "darts_gate":
		# A spare dart picks its own target, and by the Sinkhole that can be a
		# crow or a passing car: clearing the gnats must not end in a chase.
		# (Again when the gate reports in: the last darts are still flying.)
		_done_t = 2.5
		get_tree().call_group("wanted", "clear_heat", "")
	Sfx.play3d(self, "beep", target(), 0.0, 1.6, 80.0)
	if _beacon:
		_beacon.visible = false


# --- The tools --------------------------------------------------------------------------

func on_part_released(_part, _drone, velocity: Vector3) -> void:
	_vel = velocity
	_resting = false


func on_part_shock(part, _strength: float) -> void:
	if kind != "shock_gate":
		return
	for c in part.get_children():
		if c is MeshInstance3D and c.mesh is SphereMesh:
			c.material_override = Base.mat(Color(0.3, 1.0, 0.4), 5.0)
	_light(part, Color(0.3, 1.0, 0.4))
	mgr.toast("ZAP! The buoy hums back to life.", 3.0)
	_complete()


func on_part_paint(part, _point: Vector3, color: Color) -> void:
	if kind != "paint_mast" or not (part in parts):
		return
	parts.erase(part)
	count += 1
	for c in part.get_children():
		if c is MeshInstance3D and c.mesh is BoxMesh:
			c.material_override = Base.mat(color, 1.5)
		elif c is Label3D:
			c.text = "VISIBLE FROM ORBIT"
	mgr.toast("Marker %d/%d painted." % [count, PANELS], 2.5)
	if count >= PANELS:
		_complete()


func on_part_hit(part, amount: float) -> void:
	if _done_t > 0.0:
		return
	# (The shock pulse also "hurts" what it reaches: that is not a pellet.)
	var using = str(drone.inventory.get("using", ""))
	if using == str(mgr.TOOLS.shock[0]) or using == str(mgr.TOOLS.paint[0]):
		if kind != "darts_gate":
			return
	match kind:
		"darts_gate":
			var key = str(mgr.TOOLS.darts[0])
			if str(drone.inventory.get("using", "")) != key and drone.inventory.has(key) and not _tired:
				if _nag <= 0.0:
					_nag = 4.0
					mgr.toast("The gnat shrugs it off. Select the Homing Darts and fire: they find their own targets.", 3.5)
				return
			part.hp -= amount
			if part.hp > 0.0:
				return
			parts.erase(part)
			count += 1
			_stall = 0.0           # (the safety valve counts from the last kill)
			Sfx.play3d(self, "pop", part.global_position, 0.0, 1.2, 80.0)
			part.queue_free()
			mgr.toast("Sentry gnat down: %d/%d." % [count, GNATS], 2.0)
			if count >= GNATS:
				_complete()
		"shock_gate":
			if _nag <= 0.0:
				_nag = 4.0
				mgr.toast("It needs a jolt, not a dent. Select the Shock Pulse and fire beside it.", 3.5)
		"paint_mast":
			if _nag <= 0.0:
				_nag = 4.0
				mgr.toast("Pellets bounce off. Paint it: select the Paintball Launcher.", 3.5)
