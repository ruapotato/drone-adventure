extends Node3D
## The Hive Queen (the "Hive Heart"): the set-piece at the bottom of the hive.
##
## The Queen sits on her throne in a ribbed cathedral chamber; her heart is
## the huge pulsing jewel in her chest, wrapped in a shield while three
## guard pods orbit it. Shoot the guards to drop the
## shield for a while, then shoot the core. It fights back with telegraphed,
## dodgeable attacks in the style of mini_ufo.gd / ufo.gd:
##   volley  (all phases)  the core glows and whines for 1 s, then spits a fan
##                         of slow spore orbs at where you ARE - side-step.
##   ring    (below 2/3)   a glowing ring builds on the core's equator for
##                         1.4 s, then a shock ring expands at that height -
##                         climb or drop out of its band.
##   brood   (below 1/3)   it births two mini UFOs (within the mini caps).
##   lunge   (all phases)  like the mini UFO's lunge: she rears back, a red
##                         lane lights up towards where you are for 1.3 s,
##                         then she lunges straight down it and can't steer -
##                         side-step out of the lane.
## Hits are controlled knocks (never downward into the floor) that
## drone.figure_damage() turns into moderate power loss.
## Beating it pays the rarest crystals and installs the Heart Cell perk.

const Fx = preload("res://features/hive/hive_fx.gd")
const Hitbox = preload("res://features/hive/hive_hitbox.gd")
const MiniUfo = preload("res://mini_ufo.tscn")

const CORE_HP := 48.0           # 40 gun rounds
const GUARD_HP := 6.0           # 5 rounds each
const GUARD_COUNT := 3
const GUARD_ORBIT := 11.0
## The guards are the way through her armour, so they have to be hittable by
## a pilot with a wobbly aim from the far side of the room: 3.4 m across
## (were 2.1) and drifting round at 2.8 m/s (were 5.5), bobbing gently.
const GUARD_RADIUS := 1.7
const GUARD_SPIN := 0.25         # rad/s (was 0.5)
const GUARD_BOB := 1.2           # metres up and down (was 2.0)
const SHIELD_DOWN_TIME := 14.0
const GUARD_REGROW_TIME := 2.5
const WAKE_RANGE := 42.0
const LEASH_RANGE := 90.0

const VOLLEY_WINDUP := 1.0
const ORB_SPEED := 9.0
const ORB_HIT_RANGE := 0.6
const ORB_KNOCK := 5.5
const RING_WINDUP := 1.4
const RING_SPEED := 11.0
const RING_MAX := 36.0
const RING_HALF_HEIGHT := 1.3
const RING_HALF_WIDTH := 0.9
const RING_KNOCK := 6.0
const BROOD_WINDUP := 1.2
const LUNGE_WINDUP := 1.3
const LUNGE_SPEED := 15.0
const LUNGE_REACH := 20.0
const LUNGE_RETURN := 1.4
const LUNGE_HIT_RANGE := 3.4
const LUNGE_KNOCK := 7.0
const ATTACK_GAP_MIN := 2.2
const ATTACK_GAP_MAX := 3.6

## Out of her reach. Every one of her attacks is a thing she does to the room
## she is in: a pilot who tunnels into the wall and shoots from 30 m back
## cannot be touched by claws, ring or orbs, and used to beat her by sitting
## still. She cannot follow - she is bolted to her throne - so what she does
## instead is fill the chamber. Spores seep into any hole you dug: they cost
## battery wherever you hide, her guards grow back three times as fast while
## you are not in the room, and she sends the brood in after you.
const REACH := 26.0            # inside this, and in sight, she fights as she always did
const HIDE_GRACE := 3.0        # seconds out of reach before the spores start
const SPORE_DRAIN := 3.0       # power per second, doubling over SPORE_RAMP
const SPORE_RAMP := 12.0
const SPORE_RANGE := 90.0      # she can only fill so much of the hive
const HIDE_REGROW := 3.0       # guards grow back this much faster while you hide

const WING_SWEEP := 26.0       # how far back the wings lie at rest

const REWARD_COUNT := 6
const REWARD_VALUE := 250        # white crystals, the rarest colour
const PERK := {"id": "heart_cell", "name": "Heart Cell",
	"desc": "+20% battery capacity, +25% recharge when landed"}

const HUM := "res://import/Audio/spaceEngineLarge_001.ogg"
const SHIELD_SFX := "res://import/Audio/forceField_001.ogg"
const FIRE_SFX := "res://import/Audio/slime_001.ogg"
const DIE_SFX := "res://import/Audio/explosionCrunch_004.ogg"

var hive = null
var centre := Vector3.ZERO
var floor_y := 0.0
var core_hp := CORE_HP
var state := "dormant"     # dormant / fight / dying / dead
var phase := 1
var shield_up := true
var shield_timer := 0.0
var regrow_timer := 0.0
var attack := ""           # "" / volley / ring / brood
var attack_t := 0.0
var next_attack := 2.0
var dying_t := 0.0
var drone: Node3D = null

var core: Node3D
var core_mesh: MeshInstance3D
var core_mat: ShaderMaterial
var core_body: StaticBody3D
var shield: MeshInstance3D
var shield_mat: StandardMaterial3D
var core_light: OmniLight3D
var ring_mesh: MeshInstance3D
var ring_mat: StandardMaterial3D
var ring_r := 0.0
var ring_y := 0.0
var ring_live := false
var ring_hit := false
var hum: AudioStreamPlayer3D
var whine: AudioStreamPlayer3D
var guards := []           # {node, mesh, mat, body, hp, angle, alive}
var orbs := []             # {node, vel, ttl}
var guard_angle := 0.0
var _hurt := 0.0
var queen: Node3D
var q_rig: Node3D                 # waist: everything above the throne turns and leans on it
var q_head: Node3D
var q_abd: Node3D
var q_arms: Array = []
var q_fore: Array = []
var q_ant: Array = []
var q_wings: Array = []            # fore and hind pair, each on its own root
var q_wing_sx: Array = []          # which side each wing is on
var q_pose := {}
var _hidden_t := 0.0               # seconds the pilot has been out of her reach
var _spore_said := false
var _spore_fx := 0.0
var _wing_t := 0.0                 # the wing beat's own clock (phase, in beats)
var _cast_t := 0.0                # the follow-through after a cast
var _flinch_side := 1.0
var queen_eyes: Array = []
var lane: MeshInstance3D
var lane_mat: StandardMaterial3D
var lunge_aim := Vector3.FORWARD
var lunge_off := Vector3.ZERO     # core offset from its rest point while lunging
var lunge_phase := ""             # "" / windup / go / back
var lunge_t := 0.0
var lunge_len := 0.0
var lunge_hit := false


func setup(owner_hive, c: Vector3, fy: float, defeated: bool) -> void:
	hive = owner_hive
	centre = c
	floor_y = fy
	if defeated:
		state = "dead"
	name = "hive_heart"


func _ready() -> void:
	add_to_group("respawn_point")
	global_position = Vector3(centre.x, floor_y + 13.0, centre.z)
	_build_chamber()
	core = Node3D.new()
	add_child(core)
	core_mat = Fx.organ_mat(Color(1.0, 0.15, 0.45), 2.6, 1.4)
	core_mat.set_shader_parameter("wobble", 0.18)
	core_mesh = MeshInstance3D.new()
	core_mesh.mesh = Fx.sphere(2.8, 24, 12)
	core_mesh.material_override = core_mat
	core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(core_mesh)
	core_body = StaticBody3D.new()
	core_body.set_script(Hitbox)
	core_body.name = "hive_heart_core"
	core_body.target = self
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = 2.9
	cs.shape = sh
	core_body.add_child(cs)
	core.add_child(core_body)

	shield_mat = Fx.add_mat(Color(0.5, 0.9, 1.0, 0.18), 1.0).duplicate()
	shield = MeshInstance3D.new()
	shield.mesh = Fx.sphere(3.8, 24, 12)
	shield.material_override = shield_mat
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.add_child(shield)

	ring_mat = Fx.add_mat(Color(1.0, 0.35, 0.6, 1.0), 1.0).duplicate()
	ring_mesh = MeshInstance3D.new()
	var tor = TorusMesh.new()
	tor.inner_radius = 0.92
	tor.outer_radius = 1.0
	tor.rings = 64
	tor.ring_segments = 6
	ring_mesh.mesh = tor
	ring_mesh.material_override = ring_mat
	ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_mesh.visible = false
	add_child(ring_mesh)

	_build_queen()
	lane_mat = Fx.add_mat(Color(1.0, 0.15, 0.15, 0.0), 1.0).duplicate()
	lane = MeshInstance3D.new()
	var lb = BoxMesh.new()
	lb.size = Vector3(3.2, 0.12, 1.0)
	lane.mesh = lb
	lane.material_override = lane_mat
	lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lane.visible = false
	add_child(lane)

	core_light = Fx.light(Color(1.0, 0.25, 0.5), 3.0, 34.0, 140.0)
	add_child(core_light)

	hum = AudioStreamPlayer3D.new()
	hum.stream = Fx.looping(HUM)
	hum.volume_db = -6.0
	hum.pitch_scale = 0.45
	hum.unit_size = 10.0
	hum.max_distance = 90.0
	add_child(hum)
	whine = AudioStreamPlayer3D.new()
	whine.stream = Fx.looping("res://import/Sci-Fi Drone.wav")
	whine.volume_db = -14.0
	whine.unit_size = 10.0
	whine.max_distance = 80.0
	add_child(whine)

	for i in GUARD_COUNT:
		guards.append(_make_guard(i))
	if state == "dead":
		_set_dead_look()
	else:
		_set_shield(true)


## The Queen herself, built around the core (her chest jewel), so she bobs
## and lunges with it: a crowned head, arms, and an abdomen trailing back to
## the throne.
## Playtest: "she was stiff". She was one rigid mesh that only slid about.
## She is jointed now (a waist, a neck, two shoulders, two elbows, the
## abdomen), and _animate() poses her: she watches the pilot, breathes,
## raises her arms to cast, spreads them for the ring, rears and strikes on
## a lunge, flinches when the jewel is hit, sags while her shield is down,
## thrashes as she dies and slumps on the throne after.
func _part(k, parent: Node3D, pivot: Vector3) -> Node3D:
	var n = Node3D.new()
	n.position = pivot
	parent.add_child(n)
	if not k.is_empty():
		var mi = MeshInstance3D.new()
		mi.mesh = k.mesh()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 170.0
		n.add_child(mi)
	return n


func _build_queen() -> void:
	var Kit = load("res://features/hive/hive_kit.gd")
	var shell = Color(0.22, 0.1, 0.24, 0.0)
	var shell_lt = Color(0.4, 0.2, 0.42, 0.0)
	var gold = Color(1.0, 0.8, 0.25, 0.45)
	var back = Vector3(0, 0, -1)
	# --- what stays on the throne: the legs gripping it
	var k = Kit.new()
	for sx in [-1.0, 1.0]:
		k.strut(Vector3(sx * 2.4, -2.0, -2.5), Vector3(sx * 5.0, -6.5, -0.5), 0.45, shell, 0.3, 6)
		k.strut(Vector3(sx * 5.0, -6.5, -0.5), Vector3(sx * 5.5, -12.0, -2.0), 0.3, shell_lt, 0.15, 6)
	queen = _part(k, core, Vector3.ZERO)
	# --- abdomen: a chain of swelling segments back and down to the throne
	var ap = Vector3(0, -1.0, -3.0)
	k = Kit.new()
	for i in 5:
		var t = float(i) / 4.0
		var p = back * (4.5 + t * 7.0) + Vector3(0, -2.0 - t * 5.0, 0) - ap
		var r = lerp(2.4, 3.8, sin(t * PI * 0.8))
		k.add(Kit.sphere(r, 14, 7, r * 1.6), Kit.at(p), shell if i % 2 == 0 else shell_lt)
		k.add(Kit.torus(r * 0.95, r * 1.08, 18), Kit.at(p, Vector3(90, 0, 0)), Color(1.0, 0.25, 0.6, 0.8))
	q_abd = _part(k, core, ap)
	# --- the waist: thorax around the jewel (open at the front so it shows)
	k = Kit.new()
	for i in 7:
		var a = PI * 0.15 + i * PI * 0.7 / 6.0
		# round her back from one side to the other (it used to sit all on one side)
		var p = Vector3(cos(a) * 3.3, 0.0, -sin(a) * 3.3 - 0.4)
		k.add(Kit.sphere(1.3, 10, 5, 3.6), Kit.at(p + Vector3(0, 0.3, 0)), shell)
	q_rig = _part(k, core, Vector3.ZERO)
	# --- neck and head
	var np = Vector3(0, 2.2, -0.8)
	var head = Vector3(0, 5.4, 0.6)
	k = Kit.new()
	k.strut(Vector3.ZERO, Vector3(0, 4.6, 0.2) - np, 1.0, shell, 0.7, 8)
	k.add(Kit.sphere(1.7, 14, 7, 2.6), Kit.at(head - np, Vector3(20, 0, 0)), shell_lt)
	k.add(Kit.sphere(1.1, 12, 5, 1.2), Kit.at(head - np + Vector3(0, -0.9, 1.0)), shell)
	k.add(Kit.torus(1.15, 1.45, 18), Kit.at(head - np + Vector3(0, 1.2, -0.1)), gold)
	for i in 7:
		var a = TAU * i / 7.0
		k.add(Kit.cyl(0.0, 0.22, 1.0 + (0.5 if i == 0 else 0.0), 5), Kit.at(head - np + Vector3(cos(a) * 1.3, 1.75, sin(a) * 1.3 - 0.1)), gold)
	q_head = _part(k, q_rig, np)
	for sx in [-1.0, 1.0]:
		# antennae, each on its own root so it can twitch
		k = Kit.new()
		var root = head - np + Vector3(sx * 0.6, 1.0, 0.6)
		k.strut(Vector3.ZERO, Vector3(sx * 1.6, 2.2, 0.8), 0.12, shell, 0.06, 5)
		k.add(Kit.sphere(0.25, 8, 4), Kit.at(Vector3(sx * 1.6, 2.2, 0.8)), Color(1.0, 0.3, 0.7, 1.0))
		q_ant.append(_part(k, q_head, root))
		var eye = MeshInstance3D.new()
		eye.mesh = Fx.sphere(0.38, 10, 5)
		eye.material_override = Fx.glow_mat(Color(1.0, 0.85, 0.2), 4.0).duplicate()
		eye.position = head - np + Vector3(sx * 0.65, 0.2, 1.35)
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q_head.add_child(eye)
		queen_eyes.append(eye)
		# arms: shoulder, elbow, claw
		var sh = Vector3(sx * 3.4, 1.4, 0.0)
		var el = Vector3(sx * 5.6, -0.6, 2.0)
		var cl = Vector3(sx * 4.2, -1.8, 4.0)
		k = Kit.new()
		k.strut(Vector3.ZERO, el - sh, 0.55, shell_lt, 0.4, 7)
		var arm = _part(k, q_rig, sh)
		k = Kit.new()
		k.strut(Vector3.ZERO, cl - el, 0.4, shell, 0.15, 7)
		k.strut(cl - el, cl - el + Vector3(sx * -0.8, 0.6, 0.8), 0.15, shell_lt, 0.02, 5)
		k.strut(cl - el, cl - el + Vector3(sx * 0.2, -0.5, 1.0), 0.15, shell_lt, 0.02, 5)
		q_arms.append(arm)
		q_fore.append(_part(k, arm, el - sh))
	# --- wings: two pairs off her upper back. Each one is a fan of vanes on
	# its own root, so it beats, folds and feathers on its own.
	var vane = Color(0.52, 0.3, 0.72, 0.3)
	var vane_lt = Color(0.85, 0.38, 0.8, 0.42)
	# Built flat in the wing's own frame - out along X, back along -Z - so the
	# membrane is a plain sheet; the dihedral and the sweep are the root's
	# rotation, which is what the beat drives.
	for pair in 2:
		for sx in [-1.0, 1.0]:
			var span = 13.0 if pair == 0 else 8.5
			var chord = 5.6 if pair == 0 else 3.8
			var root = Vector3(sx * 1.8, 2.1 - pair * 2.0, -3.2 - pair * 1.0)
			k = Kit.new()
			k.strut(Vector3.ZERO, Vector3(sx * span, 0, 0), 0.34, shell_lt, 0.1, 6)
			# the membrane: an inner panel and a narrower outer one
			k.add(Kit.box(Vector3(span * 0.55, 0.1, chord)),
				Kit.at(Vector3(sx * span * 0.28, -0.04, -chord * 0.5)), vane)
			k.add(Kit.box(Vector3(span * 0.48, 0.1, chord * 0.62)),
				Kit.at(Vector3(sx * span * 0.75, -0.04, -chord * 0.34)), vane_lt)
			# veins fanning back across it
			for i in 5:
				var f = (float(i) + 0.5) / 5.0
				var out = Vector3(sx * span * (0.1 + 0.88 * f), 0.0, 0.0)
				var back_to = out + Vector3(sx * chord * 0.1, 0.0, -chord * (1.0 - 0.42 * f))
				k.strut(out, back_to, 0.13, shell_lt, 0.05, 4)
			q_wings.append(_part(k, q_rig, root))
			q_wing_sx.append(sx)
	# Her collision (the jewel keeps its own shootable body): the head and
	# abdomen block the drone but are armour.
	var armour = StaticBody3D.new()
	armour.name = "hive_queen_armour"
	for spec in [[head, 1.7], [back * 6.0 + Vector3(0, -3.0, 0), 3.0], [back * 10.0 + Vector3(0, -6.0, 0), 3.5]]:
		var cs = CollisionShape3D.new()
		var sp = SphereShape3D.new()
		sp.radius = spec[1]
		cs.shape = sp
		cs.position = spec[0]
		armour.add_child(cs)
	core.add_child(armour)


## Her pose, every frame. `p` holds the joint angles (degrees) she is easing
## towards; `snap` puts her there at once (a save loaded after she fell).
func _animate(delta: float, snap := false) -> void:
	var t = Time.get_ticks_msec() / 1000.0
	# wing: how far the beat swings, wfold: where the wings sit when still,
	# wsw: how far back they are swept, whz: beats a second.
	var want = {"lean": 0.0, "roll": 0.0, "yaw": 0.0, "hp": 0.0, "hy": 0.0, "hr": 0.0,
		"ap": 0.0, "as": 0.0, "fore": 0.0, "abd": 1.0, "ant": 0.0,
		"wing": 8.0, "wfold": 18.0, "wsw": 6.0, "whz": 1.5}
	var rate := 7.0
	# where the pilot is, from her neck
	var look_y := 0.0
	var look_p := 0.0
	if drone != null and is_instance_valid(drone) and q_head != null:
		var to: Vector3 = drone.global_position - (core.global_position + Vector3(0, 5.0, 0))
		look_y = clampf(rad_to_deg(atan2(to.x, to.z)), -75.0, 75.0)
		look_p = clampf(-rad_to_deg(atan2(to.y, Vector2(to.x, to.z).length())), -35.0, 40.0)
	match state:
		"dormant":
			# asleep on the throne: head bowed, arms folded in, slow breath
			want.hp = 32.0 + sin(t * 0.8) * 3.0
			want.ap = 22.0
			want["as"] = -14.0
			want.fore = 25.0
			want.lean = 8.0 + sin(t * 0.8) * 1.5
			want.abd = 1.0 + sin(t * 0.8) * 0.03
			want.wing = 1.0                         # folded over her back, barely stirring
			want.wfold = 54.0
			want.wsw = 22.0
			want.whz = 0.35
		"fight":
			want.hy = look_y * 0.7
			want.yaw = look_y * 0.3
			want.hp = look_p
			want.lean = sin(t * 0.9) * 2.5
			want.roll = sin(t * 0.6) * 2.0
			want.ap = sin(t * 1.1) * 7.0
			want["as"] = 6.0 + sin(t * 0.7) * 5.0
			want.fore = sin(t * 1.3) * 8.0
			want.abd = 1.0 + sin(t * 1.6) * 0.04
			want.ant = sin(t * 3.0) * 10.0
			want.wing = 10.0                        # holding station over the throne
			want.wfold = 14.0
			want.wsw = 4.0
			want.whz = 1.8
			if not shield_up:
				# shield down: she sags and sways, dazed
				want.lean = 12.0 + sin(t * 1.4) * 4.0
				want.roll = sin(t * 1.1) * 9.0
				want.hp = 18.0 + sin(t * 2.0) * 6.0
				want.hy = sin(t * 0.9) * 25.0
				want.ap = 30.0
				want["as"] = 14.0
				want.fore = 30.0
				want.ant = sin(t * 9.0) * 25.0
				want.wing = 5.0                     # dragging, out of time
				want.wfold = 40.0
				want.wsw = 24.0
				want.whz = 0.9
			var k := 0.0
			match attack:
				"volley":
					k = clampf(attack_t / VOLLEY_WINDUP, 0.0, 1.0)
					want.ap = -75.0 * k                     # arms up over her head
					want["as"] = 22.0 * k
					want.fore = -30.0 * k
					want.lean = -9.0 * k
					want.hp = look_p - 12.0 * k
					want.wing = 10.0 + 10.0 * k
					want.wfold = 14.0 - 14.0 * k
					want.wsw = 4.0 - 14.0 * k
					want.whz = 1.8 + 1.8 * k
					rate = 10.0
				"ring":
					k = clampf(attack_t / RING_WINDUP, 0.0, 1.0)
					want.ap = -18.0 * k                     # arms swept wide
					want["as"] = 62.0 * k
					want.fore = -35.0 * k
					want.lean = -6.0 * k
					want.abd = 1.0 + 0.08 * k
					want.wing = 10.0 + 14.0 * k     # wide, beating up a storm
					want.wfold = 14.0 - 22.0 * k
					want.wsw = 4.0 - 20.0 * k
					want.whz = 1.8 + 2.6 * k
				"brood":
					k = clampf(attack_t / BROOD_WINDUP, 0.0, 1.0)
					want.ap = 38.0 * k                      # hunched over her abdomen
					want.lean = 16.0 * k
					want.hp = 30.0 * k
					want.hy = 0.0
					want.abd = 1.0 + (0.1 + 0.08 * sin(t * 16.0)) * k
					want.wing = 10.0 - 5.0 * k      # tented over the brood
					want.wfold = 14.0 + 20.0 * k
					want.wsw = 4.0 + 12.0 * k
					want.whz = 1.2
				"lunge":
					match lunge_phase:
						"windup":
							k = clampf(lunge_t / LUNGE_WINDUP, 0.0, 1.0)
							want.ap = -60.0 * k             # claws cocked back
							want["as"] = 35.0 * k
							want.fore = 40.0 * k
							want.lean = -20.0 * k
							want.ant = -30.0 * k
							want.wing = 10.0 + 12.0 * k   # winding up for the spring
							want.wfold = 14.0 - 26.0 * k
							want.wsw = 4.0 - 24.0 * k
							want.whz = 1.8 + 3.0 * k
						"go":
							want.ap = 28.0                  # the strike
							want["as"] = -12.0
							want.fore = -45.0
							want.lean = 24.0
							want.hp = look_p + 10.0
							want.wing = 6.0               # swept hard back through the strike
							want.wfold = -34.0
							want.wsw = -30.0
							want.whz = 5.0
							rate = 22.0
						"back":
							want.lean = 8.0
							want.ap = 15.0
							want.wing = 14.0
							want.wfold = 8.0
							want.whz = 2.6
			if _cast_t > 0.0:
				# the throw at the end of a volley / the ring going off
				want.ap = 30.0
				want.fore = -40.0
				want.lean = 12.0
				want.wing = 18.0
				want.whz = 3.4
				rate = 24.0
			# hit on the jewel: she recoils
			want.lean -= 16.0 * _hurt
			want.hp -= 22.0 * _hurt
			want.roll += 10.0 * _hurt * _flinch_side
			if _hurt > 0.3:
				want.ap = -35.0
				want["as"] = 40.0
				want.wing = 22.0                    # a hit on the jewel and they thrash
				want.whz = 4.2
				rate = 20.0
		"dying":
			want.lean = sin(dying_t * 13.0) * 14.0
			want.roll = sin(dying_t * 17.0) * 16.0
			want.hy = sin(dying_t * 15.0) * 50.0
			want.hp = -20.0 + sin(dying_t * 21.0) * 20.0
			want.ap = -50.0 + sin(dying_t * 19.0) * 45.0
			want["as"] = 45.0
			want.fore = sin(dying_t * 23.0) * 40.0
			want.abd = 1.0 + sin(dying_t * 30.0) * 0.1
			want.ant = sin(dying_t * 40.0) * 40.0
			want.wing = 30.0
			want.wfold = 0.0
			want.wsw = -10.0
			want.whz = 6.5
			rate = 18.0
		"dead":
			# slumped on her throne
			want.lean = 26.0
			want.roll = 9.0
			want.hp = 48.0
			want.hy = -18.0
			want.ap = 42.0
			want["as"] = -4.0
			want.fore = 20.0
			want.abd = 0.92
			want.ant = 55.0
			want.wing = 0.0                         # collapsed over her
			want.wfold = 62.0
			want.wsw = 30.0
			want.whz = 0.2
			rate = 2.5
	_cast_t = maxf(_cast_t - delta, 0.0)
	# The beat runs on its own phase so the rate can change without the wings
	# jumping mid-stroke.
	_wing_t = fmod(_wing_t + delta * maxf(float(q_pose.get("whz", 1.5)), 0.0), 1.0)
	var f = 1.0 if snap else 1.0 - exp(-delta * rate)
	for key in want:
		q_pose[key] = lerpf(float(q_pose.get(key, want[key])), float(want[key]), f)
	if q_rig == null:
		return
	q_rig.rotation_degrees = Vector3(q_pose.lean, q_pose.yaw, q_pose.roll)
	q_head.rotation_degrees = Vector3(q_pose.hp - q_pose.lean * 0.6, q_pose.hy, q_pose.hr - q_pose.roll * 0.5)
	for i in 2:
		var sx = -1.0 if i == 0 else 1.0
		# the arms are never quite in step with each other
		var off = sin(t * 1.7 + i * 2.1) * 4.0 if state == "fight" else 0.0
		q_arms[i].rotation_degrees = Vector3(q_pose.ap + off, sx * q_pose["as"], 0.0)
		q_fore[i].rotation_degrees = Vector3(q_pose.fore - off, 0.0, 0.0)
		q_ant[i].rotation_degrees = Vector3(q_pose.ant + (sin(t * 5.0 + i * 1.3) * 6.0 if state != "dead" else 0.0), 0.0, sx * q_pose.ant * 0.3)
	# The wings beat off the clock rather than off the eased pose, or the
	# easing would flatten the flap: the pose holds how big the beat is, how
	# fast, and where the wings rest.
	var beat_t = _wing_t
	for i in q_wings.size():
		var sx = float(q_wing_sx[i])
		# the hind pair follows the fore pair by a third of a beat
		var ph = beat_t - (0.33 if i >= 2 else 0.0)
		var b = sin(ph * TAU)
		q_wings[i].rotation_degrees = Vector3(
			q_pose.wsw * 0.6 + b * q_pose.wing * 0.3,       # feathering
			sx * (WING_SWEEP + q_pose.wsw),                 # swept back
			sx * (q_pose.wfold + b * q_pose.wing))          # the beat
	q_abd.scale = Vector3.ONE * q_pose.abd
	q_abd.rotation_degrees = Vector3(0.0, (sin(t * 0.6) * 4.0 if state != "dead" else 0.0) - q_pose.yaw * 0.3, q_pose.roll * 0.3)


## Ribs arching over the chamber, floor pods and glow - all one mesh + a few lights.
func _build_chamber() -> void:
	var Kit = load("res://features/hive/hive_kit.gd")
	var rib_shapes = Kit.new()      # solid ribs: one cylinder per segment
	var kit = SurfaceTool.new()
	kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow_kit = SurfaceTool.new()
	glow_kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng = RandomNumberGenerator.new()
	rng.seed = 4242
	var base_y = floor_y - global_position.y
	for i in 10:
		var a = TAU * i / 10.0 + rng.randf_range(-0.1, 0.1)
		var outward = Vector3(cos(a), 0, sin(a))
		# A rib: a chain of tapered segments from the floor, leaning in.
		var p = outward * 24.0 + Vector3(0, base_y, 0)
		var segs = 7
		for s in segs:
			var t = float(s + 1) / segs
			var q = outward * lerp(24.0, 7.0, t * t) + Vector3(0, base_y + t * 30.0, 0)
			var cyl = CylinderMesh.new()
			cyl.bottom_radius = lerp(0.9, 0.35, float(s) / segs)
			cyl.top_radius = lerp(0.9, 0.35, t)
			cyl.height = p.distance_to(q) + 0.2
			cyl.radial_segments = 7
			cyl.rings = 1
			var b = Fx.basis_up(q - p)
			kit.append_from(cyl, 0, Transform3D(b, (p + q) * 0.5))
			rib_shapes.strut_shape(p, q, (cyl.bottom_radius + cyl.top_radius) * 0.5)
			if s % 2 == 1:
				var g = SphereMesh.new()
				g.radius = 0.32
				g.height = 0.5
				g.radial_segments = 8
				g.rings = 4
				glow_kit.append_from(g, 0, Transform3D(Basis(), q))
			p = q
		# Floor pods between the ribs.
		var pa = a + PI / 10.0
		var pp = Vector3(cos(pa), 0, sin(pa)) * rng.randf_range(15.0, 20.0) + Vector3(0, base_y + 0.6, 0)
		var pod_r = rng.randf_range(0.8, 1.3)
		if hive and hive.get("props"):
			# a breakable glowing pod (hive_props.gd "bulb"): solid, shoot or ram it
			hive.props.add_prop(self, "bulb", global_transform * pp, Vector3.UP, Callable(), pod_r)
		else:
			var pod = SphereMesh.new()
			pod.radius = pod_r
			pod.height = pod.radius * 2.6
			pod.radial_segments = 10
			pod.rings = 5
			glow_kit.append_from(pod, 0, Transform3D(Basis(), pp))
	var ribs = MeshInstance3D.new()
	ribs.mesh = kit.commit()
	ribs.material_override = Fx.chitin_mat()
	ribs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ribs.visibility_range_end = 160.0
	add_child(ribs)
	var glows = MeshInstance3D.new()
	glows.mesh = glow_kit.commit()
	glows.material_override = Fx.glow_mat(Color(1.0, 0.3, 0.7), 3.0)
	glows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glows.visibility_range_end = 160.0
	add_child(glows)
	add_child(rib_shapes.body("hive_throne_ribs"))
	# The throne behind her (she faces the way in, +Z): a dais and a tall back.
	var tk = Kit.new()
	var dais_c = Vector3(0, base_y, -9.0)
	tk.add(Kit.cyl(9.0, 10.0, 3.0, 24), Kit.at(dais_c + Vector3(0, -0.5, 0)), Color(0.3, 0.14, 0.3, 0.0))
	tk.add(Kit.torus(8.9, 9.5, 28), Kit.at(dais_c + Vector3(0, 1.05, 0)), Color(1.0, 0.8, 0.25, 0.6))
	tk.add(Kit.box(Vector3(14.0, 22.0, 2.5)), Kit.at(dais_c + Vector3(0, 11.0, -7.5)), Color(0.22, 0.1, 0.24, 0.0))
	for i in 9:
		var a = PI * (0.15 + 0.7 * i / 8.0)
		tk.add(Kit.cyl(0.0, 0.9, 5.0 + (3.0 if i == 4 else 0.0), 6), Kit.at(dais_c + Vector3(cos(a) * 7.5, 22.0 + sin(a) * 3.0, -7.5)), Color(1.0, 0.8, 0.25, 0.45))
		tk.cyl_shape(0.5, (5.0 + (3.0 if i == 4 else 0.0)) * 0.85, Kit.at(dais_c + Vector3(cos(a) * 7.5, 22.0 + sin(a) * 3.0 - 0.3, -7.5)))
	tk.add(Kit.box(Vector3(12.5, 0.5, 2.6)), Kit.at(dais_c + Vector3(0, 17.0, -7.4)), Color(1.0, 0.3, 0.7, 0.9))
	tk.add(Kit.box(Vector3(12.5, 0.5, 2.6)), Kit.at(dais_c + Vector3(0, 6.0, -7.4)), Color(1.0, 0.3, 0.7, 0.9))
	tk.cyl_shape(9.5, 3.0, Kit.at(dais_c + Vector3(0, -0.5, 0)))
	tk.box_shape(Vector3(14.0, 22.0, 2.5), Kit.at(dais_c + Vector3(0, 11.0, -7.5)))
	var throne = tk.instance(170.0)
	add_child(throne)
	var tb = tk.body("hive_throne")
	add_child(tb)
	for i in 2:
		var a = PI * i + 0.6
		var l = Fx.light(Color(0.9, 0.2, 0.7), 1.6, 22.0, 120.0)
		l.position = Vector3(cos(a) * 16.0, base_y + 3.0, sin(a) * 16.0)
		add_child(l)


func _make_guard(i: int) -> Dictionary:
	var n = Node3D.new()
	add_child(n)
	var m = MeshInstance3D.new()
	m.mesh = Fx.sphere(GUARD_RADIUS - 0.1, 14, 7)
	var mat = Fx.organ_mat(Color(0.3, 1.0, 0.7), 2.4, 3.0)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(m)
	var b = StaticBody3D.new()
	b.set_script(Hitbox)
	b.name = "hive_heart_guard"
	b.target = self
	var cs = CollisionShape3D.new()
	var sh = SphereShape3D.new()
	sh.radius = GUARD_RADIUS
	cs.shape = sh
	b.add_child(cs)
	n.add_child(b)
	return {"node": n, "mesh": m, "mat": mat, "body": b, "hp": GUARD_HP, "alive": true, "angle": TAU * i / GUARD_COUNT, "grow": 1.0, "hurt": 0.0}


# --- Damage --------------------------------------------------------------------

func on_hit(amount: float, from) -> void:
	if state == "dead" or state == "dying":
		return
	if state == "dormant":
		_wake()
	if from == core_body:
		if shield_up:
			# The shield is armour: it flashes, hums and takes nothing. The
			# guard pods are the way in.
			Fx.sfx(self, SHIELD_SFX, core.global_position, -8.0, 1.6, 60.0)
			shield_mat.albedo_color.a = 0.5
			if from is Node:
				from.set_meta("armour_frame", Engine.get_physics_frames())   # gun.gd: no hit marker
			return
		core_hp -= amount
		_hurt = 1.0
		_flinch_side = -_flinch_side
		Fx.sfx(self, FIRE_SFX, core.global_position, -2.0, 0.6, 80.0)
		var old_phase = phase
		phase = 1 if core_hp > CORE_HP * 0.66 else (2 if core_hp > CORE_HP * 0.33 else 3)
		if phase != old_phase and hive:
			hive.banner("The Queen shrieks!", ["", "", "She sends out shock rings - climb or dive out of their band.", "She is birthing minis - finish her!"][phase])
		if core_hp <= 0.0:
			_start_dying()
		return
	for g in guards:
		if g.body == from and g.alive and g.grow >= 1.0:
			g.hp -= amount
			g.hurt = 1.0
			if g.hp <= 0.0:
				g.alive = false
				g.node.visible = false
				g.body.process_mode = Node.PROCESS_MODE_DISABLED
				g.body.get_child(0).disabled = true
				Fx.burst(self, g.node.global_position, Color(0.3, 1.0, 0.7), 50, 6.0)
				Fx.sfx(self, DIE_SFX, g.node.global_position, -4.0, 1.4, 80.0)
				if _guards_alive() == 0:
					_set_shield(false)
					shield_timer = SHIELD_DOWN_TIME
					if hive:
						hive.banner("Shield down!", "Hit the core now - the guards regrow in %d s." % int(SHIELD_DOWN_TIME))
			return


func _guards_alive() -> int:
	var n = 0
	for g in guards:
		if g.alive:
			n += 1
	return n


func _set_shield(on: bool) -> void:
	shield_up = on
	shield.visible = on
	if on:
		Fx.sfx(self, SHIELD_SFX, global_position, -6.0, 1.0, 80.0)


func _wake() -> void:
	if state != "dormant":
		return
	state = "fight"
	next_attack = 2.5
	if hive:
		hive.banner("THE HIVE QUEEN AWAKENS", "Her shield stops every round. Shoot the three green guard pods to drop it, then the jewel in her chest. When a red lane lights up, side-step: she lunges!")
		hive.on_heart_state(state)


func _start_dying() -> void:
	state = "dying"
	dying_t = 0.0
	attack = ""
	_end_lunge()
	ring_live = false
	ring_mesh.visible = false
	whine.stop()
	_clear_orbs()


func _finish_dying() -> void:
	state = "dead"
	Fx.burst(self, core.global_position, Color(1.0, 0.4, 0.7), 160, 12.0, 2.6)
	Fx.sfx(self, DIE_SFX, core.global_position, 6.0, 0.4, 200.0)
	_set_dead_look()
	if hive:
		hive.on_heart_defeated(self)


func _set_dead_look() -> void:
	core_mat.set_shader_parameter("alive", 0.0)
	core_mat.set_shader_parameter("hurt", 0.0)
	core.scale = Vector3.ONE * 0.7
	_animate(0.0, dying_t <= 0.0)       # slumped on her throne (eased into, unless loaded that way)
	for e in queen_eyes:
		e.visible = false
	shield.visible = false
	shield_up = false
	core_light.light_color = Color(0.2, 0.9, 0.8)
	core_light.light_energy = 1.4
	hum.stop()
	whine.stop()
	for g in guards:
		g.node.visible = false
		g.body.get_child(0).disabled = true
		g.alive = false


func reward_positions() -> Array:
	var out = []
	for i in REWARD_COUNT:
		var a = TAU * i / REWARD_COUNT
		out.append(Vector3(centre.x + cos(a) * 5.0, floor_y + 1.2, centre.z + sin(a) * 5.0))
	return out


# --- Tick ----------------------------------------------------------------------

func set_drone(d) -> void:
	drone = d


func set_active(on: bool) -> void:
	visible = on
	set_physics_process(on)
	set_process(on)
	if on and state != "dead":
		if not hum.playing:
			hum.play()
	else:
		hum.stop()
		whine.stop()


func _process(delta: float) -> void:
	_animate(delta)
	guard_angle += delta * GUARD_SPIN
	var t = Time.get_ticks_msec() / 1000.0
	core.position = Vector3(0, sin(t * 0.7) * 0.6, 0) + lunge_off
	if _hurt > 0.0:
		_hurt = max(0.0, _hurt - delta * 3.0)
		core_mat.set_shader_parameter("hurt", _hurt)
	shield_mat.albedo_color.a = move_toward(shield_mat.albedo_color.a, 0.18, delta)
	for g in guards:
		var a = g.angle + guard_angle
		g.node.position = Vector3(cos(a) * GUARD_ORBIT, sin(t * 1.0 + g.angle) * GUARD_BOB, sin(a) * GUARD_ORBIT)
		g.node.scale = Vector3.ONE * max(g.grow, 0.05)
		if g.hurt > 0.0:
			g.hurt = max(0.0, g.hurt - delta * 4.0)
			g.mat.set_shader_parameter("hurt", g.hurt)
	if state == "dying":
		dying_t += delta
		core.scale = Vector3.ONE * (1.0 + sin(dying_t * 30.0) * 0.08 * dying_t)
		core_mat.set_shader_parameter("hurt", 0.5 + 0.5 * sin(dying_t * 20.0))
		if int(dying_t * 4.0) != int((dying_t - delta) * 4.0):
			Fx.burst(self, core.global_position + Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2)), Color(1.0, 0.4, 0.7), 20, 5.0)
		if dying_t > 2.2:
			_finish_dying()


func _physics_process(delta: float) -> void:
	_update_orbs(delta)
	if state == "dormant":
		if drone and drone.global_position.distance_to(core.global_position) < WAKE_RANGE:
			_wake()
		return
	if state != "fight":
		return
	var dp = drone.global_position
	if dp.distance_to(core.global_position) > LEASH_RANGE or drone.get("dead"):
		if drone.get("dead"):
			_respawn_until = Time.get_ticks_msec() / 1000.0 + 30.0
		_reset()
		return
	# In the room, or hiding in a hole in the wall?
	if _in_reach(dp):
		_hidden_t = 0.0
		_spore_said = false
	else:
		_hidden_t += delta
		_spores(delta, dp)
	# Shield / guard cycle. A pilot who is not in the room loses the ground
	# they chipped away: the guards grow back fast.
	if not shield_up:
		shield_timer -= delta * (HIDE_REGROW if _hidden_t > HIDE_GRACE else 1.0)
		if shield_timer <= 0.0:
			_regrow_guards()
	for g in guards:
		if g.alive and g.grow < 1.0:
			g.grow = min(1.0, g.grow + delta / GUARD_REGROW_TIME)
	# Attacks.
	if attack == "":
		next_attack -= delta
		if next_attack <= 0.0:
			var pool = ["volley", "lunge"]
			if phase >= 2:
				pool.append("ring")
			if phase >= 3 and get_tree().get_nodes_in_group("mini_ufos").size() < 3:
				pool.append("brood")
			if _hidden_t > HIDE_GRACE:
				# Nothing she throws can turn a corner: she sends the brood
				# after a pilot who will not come into the room, from any
				# phase, and keeps the claws and the ring for when they do.
				pool = ["volley"]
				if get_tree().get_nodes_in_group("mini_ufos").size() < 5:
					pool = ["brood", "brood", "volley"]
			attack = pool[randi() % pool.size()]
			attack_t = 0.0
			whine.pitch_scale = 0.8
			whine.play()
		return
	attack_t += delta
	match attack:
		"volley":
			_telegraph(attack_t / VOLLEY_WINDUP, Color(1.0, 0.3, 0.5))
			if attack_t >= VOLLEY_WINDUP:
				_cast_t = 0.45
				_fire_volley(dp)
				_end_attack()
		"ring":
			_telegraph(attack_t / RING_WINDUP, Color(1.0, 0.6, 0.2))
			ring_mesh.visible = true
			ring_y = core.global_position.y
			var s = 3.4 + 0.3 * sin(attack_t * 30.0)
			ring_mesh.global_position = Vector3(global_position.x, ring_y, global_position.z)
			ring_mesh.scale = Vector3(s, 2.0, s)
			ring_mat.albedo_color = Color(1.0, 0.6, 0.2, 0.3 + 0.7 * attack_t / RING_WINDUP)
			if attack_t >= RING_WINDUP:
				ring_live = true
				ring_hit = false
				ring_r = 3.4
				_cast_t = 0.35
				_end_attack()
		"lunge":
			_update_lunge(delta, dp)
		"brood":
			_telegraph(attack_t / BROOD_WINDUP, Color(0.3, 1.0, 0.5))
			if attack_t >= BROOD_WINDUP:
				for i in 2:
					if hive:
						hive.spawn_defender(core.global_position + Vector3(randf_range(-4, 4), 3.5, randf_range(-4, 4)))
				_end_attack()
	_update_ring(delta, dp)


# --- In the room, or hiding? ---------------------------------------------------------

## Can she get at the pilot at all: close enough for the claws and the ring,
## and with something like a clear line from the jewel. A pilot who has dug
## into the chamber wall and sits back in the tunnel fails the line test even
## at ten metres, which is the whole point.
func _in_reach(dp: Vector3) -> bool:
	if drone == null or drone.get("dead"):
		return true            # nothing to punish: she goes back to idling
	var from = core.global_position
	if from.distance_to(dp) > REACH:
		return false
	# Only ROCK hides a pilot. Her own head and abdomen, a guard pod or one
	# of the brood crossing the line do not: a pilot circling behind her is
	# in the room and fighting, and must not be gassed for it.
	var skip = [core_body.get_rid(), drone.get_rid()]
	for i in 6:
		var q = PhysicsRayQueryParameters3D.create(from, dp, 1)
		q.exclude = skip
		var hit = get_world_3d().direct_space_state.intersect_ray(q)
		if hit.is_empty():
			return true
		var c = hit.collider
		if c is Node and String(c.name).begins_with("VoxelLodTerrain"):
			return false
		skip.append(hit.rid)
	return true


## The chamber fills with spores. They seep into whatever hole the pilot is
## sitting in, so hiding costs battery; the drain climbs the longer they stay
## out of the room, and stops the moment they come back in.
func _spores(delta: float, dp: Vector3) -> void:
	if _hidden_t < HIDE_GRACE or drone == null or drone.get("dead"):
		return
	if core.global_position.distance_to(dp) > SPORE_RANGE:
		return                 # they left the fight; the leash handles that
	if not _spore_said:
		_spore_said = true
		if hive:
			hive.banner("THE CHAMBER IS FILLING WITH SPORES",
				"She cannot reach you in there - but her spores can. Fight her in the room.", 5.0)
	var k = 1.0 + clampf((_hidden_t - HIDE_GRACE) / SPORE_RAMP, 0.0, 1.0)
	if drone.has_method("draw_power"):
		drone.draw_power(SPORE_DRAIN * k * delta)
	_spore_fx -= delta
	if _spore_fx <= 0.0:
		_spore_fx = 0.6
		Fx.burst(self, dp + Vector3(randf_range(-1.5, 1.5), randf_range(-1.0, 1.5), randf_range(-1.5, 1.5)),
			Color(0.6, 1.0, 0.4), 10, 1.2, 1.1)


# --- Lunge (after mini_ufo.gd: aim once, wind up, go straight, no steering) ----

func _update_lunge(delta: float, dp: Vector3) -> void:
	var home = global_position
	match lunge_phase:
		"":
			# Lock the aim now; the lane shows exactly where she will go.
			var target = dp
			target.y = maxf(target.y, floor_y + 4.0)
			var to = target - home
			lunge_aim = to.normalized() if to.length() > 0.5 else Vector3.BACK
			lunge_len = clampf(to.length() + 4.0, 6.0, LUNGE_REACH)
			lunge_phase = "windup"
			lunge_t = 0.0
			lunge_hit = false
			lane.visible = true
			var mid = home + lunge_aim * (lunge_len * 0.5 + 1.5)
			var up = Vector3.UP if absf(lunge_aim.y) < 0.95 else Vector3.RIGHT
			lane.global_transform = Transform3D(Basis.looking_at(lunge_aim, up), mid)
			lane.scale = Vector3(1.0, 1.0, lunge_len + 3.0)
		"windup":
			lunge_t += delta
			var k = clampf(lunge_t / LUNGE_WINDUP, 0.0, 1.0)
			_telegraph(k, Color(1.0, 0.1, 0.1))
			lunge_off = -lunge_aim * 2.0 * k    # rears back
			lane_mat.albedo_color = Color(1.0, 0.15, 0.15, 0.15 + 0.45 * k * (0.6 + 0.4 * sin(lunge_t * 30.0)))
			for e in queen_eyes:
				e.scale = Vector3.ONE * (1.0 + k * 0.6)
			if lunge_t >= LUNGE_WINDUP:
				lunge_phase = "go"
				lunge_t = 0.0
				Fx.sfx(self, FIRE_SFX, core.global_position, 2.0, 0.4, 90.0)
		"go":
			lunge_t += delta
			var d = minf(lunge_t * LUNGE_SPEED, lunge_len) - 2.0
			lunge_off = lunge_aim * d
			lane_mat.albedo_color.a = 0.6 * (1.0 - d / lunge_len)
			if not lunge_hit and core.global_position.distance_to(dp) < LUNGE_HIT_RANGE:
				lunge_hit = true
				_knock(lunge_aim + Vector3(0, 0.3, 0), LUNGE_KNOCK)
			if d >= lunge_len - 2.01:
				lunge_phase = "back"
				lunge_t = 0.0
				lane.visible = false
		"back":
			lunge_t += delta
			var k2 = clampf(lunge_t / LUNGE_RETURN, 0.0, 1.0)
			lunge_off = lunge_aim * (lunge_len - 2.0) * (1.0 - k2 * k2 * (3.0 - 2.0 * k2))
			for e in queen_eyes:
				e.scale = Vector3.ONE * (1.6 - 0.6 * k2)
			if k2 >= 1.0:
				_end_lunge()
				_end_attack()


func _end_lunge() -> void:
	lunge_phase = ""
	lunge_off = Vector3.ZERO
	lane.visible = false
	for e in queen_eyes:
		e.scale = Vector3.ONE


func _telegraph(k: float, c: Color) -> void:
	k = clamp(k, 0.0, 1.0)
	core_light.light_color = Color(1.0, 0.25, 0.5).lerp(c, k)
	core_light.light_energy = 3.0 + 6.0 * k * abs(sin(k * 25.0))
	core_mat.set_shader_parameter("energy", 2.6 + 4.0 * k)
	whine.pitch_scale = 0.8 + k * 1.2


func _end_attack() -> void:
	attack = ""
	next_attack = randf_range(ATTACK_GAP_MIN, ATTACK_GAP_MAX) * (1.0 if phase < 3 else 0.8)
	core_light.light_color = Color(1.0, 0.25, 0.5)
	core_light.light_energy = 3.0
	core_mat.set_shader_parameter("energy", 2.6)
	whine.stop()


## Shot down in her throne room, the pilot comes back just inside its door
## (drone.gd asks group "respawn_point"), not on the home pad 300 m of tunnel
## above. She keeps her wounds.
var _respawn_until := 0.0
func respawn_point():
	if Time.get_ticks_msec() / 1000.0 > _respawn_until:
		return null
	_respawn_until = 0.0
	if hive:
		hive.banner("WHOOP DOWN", "Recovered at the throne room door. The Queen keeps her wounds.")
	return global_position + Vector3(0, -5.0, 25.0)


func _regrow_guards() -> void:
	for g in guards:
		g.alive = true
		g.hp = GUARD_HP
		g.grow = 0.0
		g.node.visible = true
		g.body.process_mode = Node.PROCESS_MODE_INHERIT
		g.body.get_child(0).disabled = false
	_set_shield(true)


func _reset() -> void:
	# The pilot left (or died): calm down, keep the core's wounds.
	state = "dormant"
	attack = ""
	_end_lunge()
	whine.stop()
	ring_live = false
	ring_mesh.visible = false
	_clear_orbs()
	_regrow_guards()
	_hidden_t = 0.0
	_spore_said = false
	for g in guards:
		g.grow = 1.0
	if hive:
		hive.on_heart_state(state)


# --- Volley ------------------------------------------------------------------------

func _fire_volley(target: Vector3) -> void:
	var from = core.global_position
	var aim = (target - from).normalized()
	var n = 3 if phase == 1 else 5
	var side = aim.cross(Vector3.UP)
	if side.length() < 0.1:
		side = Vector3.RIGHT
	side = side.normalized()
	Fx.sfx(self, FIRE_SFX, from, 0.0, 0.5, 90.0)
	for i in n:
		var off = (float(i) - (n - 1) * 0.5) * 0.14
		var d = (aim + side * off).normalized()
		var node = MeshInstance3D.new()
		node.mesh = Fx.sphere(0.32, 10, 5)
		node.material_override = Fx.glow_mat(Color(1.0, 0.35, 0.6), 5.0, true)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		node.global_position = from + d * 3.2
		# Spat at a pilot who is not in the room, the spores drift after them:
		# they will still break on rock, but they can find a tunnel mouth.
		var seek = _hidden_t > HIDE_GRACE
		orbs.append({"node": node, "vel": d * ORB_SPEED, "ttl": 12.0 if seek else 6.0, "seek": seek})


func _update_orbs(delta: float) -> void:
	if orbs.is_empty():
		return
	var space = get_world_3d().direct_space_state
	var keep = []
	for o in orbs:
		o.ttl -= delta
		var p0 = o.node.global_position
		if o.get("seek", false) and drone != null and not drone.get("dead"):
			var to = (drone.global_position - p0).normalized()
			o.vel = (o.vel.normalized().lerp(to, clampf(delta * 1.1, 0.0, 1.0))).normalized() * ORB_SPEED
		var p1 = p0 + o.vel * delta
		var gone = o.ttl <= 0.0
		if not gone and drone and not drone.get("dead"):
			# Closest approach of this step's segment to the drone.
			var dp = drone.global_position
			var seg = p1 - p0
			var tt = clamp((dp - p0).dot(seg) / max(seg.length_squared(), 1e-6), 0.0, 1.0)
			if (p0 + seg * tt).distance_to(dp) < ORB_HIT_RANGE:
				_knock(o.vel.normalized(), ORB_KNOCK)
				Fx.burst(self, dp, Color(1.0, 0.35, 0.6), 20, 3.0, 0.8)
				gone = true
		if not gone:
			var q = PhysicsRayQueryParameters3D.create(p0, p1, 1)
			q.exclude = [core_body.get_rid()]
			var hit = space.intersect_ray(q)
			if not hit.is_empty() and hit.collider != drone:
				Fx.burst(self, hit.position, Color(1.0, 0.35, 0.6), 12, 2.0, 0.6)
				gone = true
		if gone:
			o.node.queue_free()
		else:
			o.node.global_position = p1
			keep.append(o)
	orbs = keep


func _clear_orbs() -> void:
	for o in orbs:
		o.node.queue_free()
	orbs.clear()


# --- Ring ----------------------------------------------------------------------------

func _update_ring(delta: float, dp: Vector3) -> void:
	if not ring_live:
		return
	ring_r += RING_SPEED * delta
	ring_mesh.visible = true
	ring_mesh.global_position = Vector3(global_position.x, ring_y, global_position.z)
	ring_mesh.scale = Vector3(ring_r, 2.5, ring_r)
	ring_mat.albedo_color = Color(1.0, 0.6, 0.2, clamp(1.2 - ring_r / RING_MAX, 0.0, 1.0))
	if not ring_hit:
		var h = Vector2(dp.x - global_position.x, dp.z - global_position.z)
		if abs(h.length() - ring_r) < RING_HALF_WIDTH and abs(dp.y - ring_y) < RING_HALF_HEIGHT:
			ring_hit = true
			var out = Vector3(h.x, 0, h.y).normalized()
			_knock(out, RING_KNOCK)
	if ring_r > RING_MAX:
		ring_live = false
		ring_mesh.visible = false


func _knock(dir: Vector3, speed: float) -> void:
	if drone == null:
		return
	# Away and a little up - never down into the floor.
	var min_up = 0.7 if drone.has_method("touching_ground") and drone.touching_ground() else 0.35
	dir.y = max(dir.y, min_up)
	drone.linear_velocity += dir.normalized() * speed   # figure_damage() turns this into power loss
	if hive:
		hive.on_drone_hit()


func status() -> Dictionary:
	return {"state": state, "core_hp": max(core_hp, 0.0), "core_max": CORE_HP,
		"shield": shield_up, "guards": _guards_alive(), "phase": phase}
