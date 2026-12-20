extends Node3D
## The UFO mothership boss (sky, y > 750; also the 2 AM world event).
##
## Three phases, each with readable attacks sized for an underpowered whoop:
##  1 SHIELDED  - the hull is armour. Shoot the 3 glowing pods on its rim.
##                Attacks: sweeping beam, single mine.
##  2 HATCH     - pods gone. Its belly hatch opens (exposing the core) only
##                while it charges and runs its tractor beam.
##                Attacks: tractor beam, sweeping beam, mine pair. 1 mini.
##  3 OVERLOAD  - faster, wobbling, music speeds up. The hatch also vents
##                open after every sweep / mine volley. 2 minis.
## Every attack winds up with a colour on the belly ring, a light and a sound
## for at least 0.9 s. Hits on the drone are moderate scripted knocks
## (sideways/up only); nothing heavy ever touches it physically.
##
## The boss itself is a Node3D moved by script. Its shootable pieces are
## AnimatableBody3D children running features/boss/boss_part.gd, so
## world.hurt() reaches on_part_hit() through their `life` property.

const BossPart = preload("res://features/boss/boss_part.gd")
const BossMine = preload("res://features/boss/boss_mine.gd")
const EnergyCell = preload("res://features/boss/energy_cell.gd")

@onready var mini_ufo = preload("res://mini_ufo.tscn")
@onready var expload_effect = $expload_effect
@onready var flash_light = $flash_light
@onready var mesh = $ufo2
@onready var flash_sound = $flash_sound
@onready var hull = $boss_hull

# ---------------------------------------------------------------- tuning ----
## Total health and where the phases change (the life bar moves on every hit).
const BOSS_LIFE := 90.0
const PHASE2_AT := 60.0
const PHASE3_AT := 30.0
## Damage multipliers on a round's 1.2 points: a pod takes 9 hits (27 for
## phase 1), the core 25 per later phase, so one tractor can't end a phase.
const POD_DAMAGE_SCALE := 1.0
const CORE_DAMAGE_SCALE := 1.0
## The hull (and the shut hatch) is armour: hits clink and do nothing. The
## pods and the open core are the weak spots, sized so that a pilot with a
## wobbly aim lands a fair share of rounds on them from where the saucer
## lets you hover.
const HULL_DAMAGE_SCALE := 0.0
const POD_COUNT := 3
const POD_HP := 10.0 # 3 x 10 = the whole of phase 1

## Where it hangs out: belly this far above you, this far away sideways,
## slowly circling so it stays in front of the camera at a shootable angle.
const HOVER_HEIGHT := 6.0
const ORBIT_RADIUS := 19.0 # was 22: the near pod is now 11 to 19 m off
const ORBIT_RATE := 0.12 # rad/s, ~2.6 m/s along the circle
const MOVE_SPEED := 7.0 # slower than the whoop's ~10 m/s
const INTRO_HEIGHT := 60.0
const INTRO_SPEED := 14.0
const MIN_GROUND_CLEARANCE := 5.0

## Rest between attacks, per phase (s).
const ATTACK_GAP := [0.0, 3.0, 2.5, 1.8]
## Attack order per phase. Fixed patterns so players can learn them.
const PATTERN := [[], ["sweep", "sweep", "mines"],
		["tractor", "sweep", "tractor", "mines"],
		["tractor", "sweep", "mines"]]

## Sweeping beam: a red line from the belly through the height you were at
## when it started charging. It sweeps sideways across you: drop (or climb)
## a metre or two and it passes over (under) you.
const SWEEP_WINDUP := [0.0, 1.2, 1.1, 0.9]
const SWEEP_ARC_DEG := 70.0 # starts this far to one side of you, ends the same the other side
const SWEEP_SPEED_DEG := [0.0, 45.0, 55.0, 65.0]
const BEAM_HIT_RADIUS := 0.7
const BEAM_VISUAL_RADIUS := 0.45
const BEAM_DAMAGE := 6.0
const BEAM_KNOCK := 4.0

## Tractor beam: it glides overhead, charges (green ring, hum, hatch opens),
## then pulls you up and in. The pull starts weaker than gravity (cut
## throttle to sink) and ends stronger than it (get out sideways before
## then). Reach the belly and you are zapped and spat out.
const TRACTOR_HEIGHT := 9.0
const TRACTOR_APPROACH_SPEED := 7.0
const TRACTOR_MAX_APPROACH := 4.0
const TRACTOR_WINDUP := 1.0
const TRACTOR_TIME := 4.0
const TRACTOR_FOLLOW_SPEED := 2.0
const TRACTOR_TOP_RADIUS := 2.5
const TRACTOR_SPREAD := 0.35 # cone radius grows this much per metre below
const TRACTOR_DEPTH := 30.0
const TRACTOR_PULL_START := 0.5 # x gravity
const TRACTOR_PULL_END := 1.25
const TRACTOR_INWARD := 3.0 # m/s^2 toward the axis at the cone edge
const TRACTOR_ZAP_RANGE := 3.5 # metres under the belly
const TRACTOR_ZAP_DAMAGE := 8.0
const TRACTOR_SPIT := 5.0

## Mines: orange ring + beeping wind-up, then mines fly to where you were
## (and to either side in later phases), park, blink and pop.
const MINES_WINDUP := 0.9
const MINE_OFFSETS := [[], [0.0], [-5.5, 5.5], [-7.0, 0.0, 7.0]]

## Phase 3: the hatch vents open after each sweep / mine volley.
const VENT_TIME := 2.2
const PHASE_CHANGE_TIME := 2.5
## Minis summoned on entering each phase, and how many of its own may live.
const PHASE_MINIS := [0, 0, 1, 2]
const MAX_BOSS_MINIS := 2
const MAX_WORLD_MINIS := 4

## After any boss hit the drone is safe from the boss for this long (s).
const HIT_GRACE := 1.2
const CELL_POWER := 25.0
const DEATH_TIME := 3.5
const CRYSTAL_MIN := 100
const CRYSTAL_MAX := 300
const CRYSTAL_PIECES := 5
## Outrun it this far for this long and it gives up and leaves.
const LEASH := 150.0
const LEASH_TIME := 6.0
## It is a sky boss: it never comes below SKY_FLOOR (the 2 AM night event
## spawns it wherever the pilot is, and it used to settle 6 m over a drone on
## the ground). A pilot more than LOW_BAND under the floor is "below": it
## circles overhead without attacking and leaves after LOW_PATIENCE.
const SKY_FLOOR := 720.0
const LOW_BAND := 60.0
const LOW_PATIENCE := 90.0
## Seconds before the sky spawner may call another one (read by spawner.gd).
const COOLDOWN_AFTER_WIN := 1440.0   # ~3 in-game days (a day is 480 s); it used to be back 5 min after a win
const COOLDOWN_AFTER_LEAVE := 480.0  # ~1 in-game day

## The open core hangs well clear of the belly, so it can be hit from out at
## the orbit distance (a vent in phase 3) and not only from straight below.
const CORE_RADIUS := 2.0 # was 1.6
const CORE_CLOSED_Y := 1.7
const CORE_OPEN_Y := -2.0 # was -1.3
const POD_RADIUS := 2.0 # was 1.3 (7 to 11 degrees across from where it lets you hover; now 12 to 20)
const POD_RING := 13.0 # the rim is at 11.5: the bigger pods sit as far proud of it as the small ones did
const POD_Y := 3.4
const BELLY_OFFSET := Vector3(0, -0.6, 0)

const COLOR_SWEEP := Color(1.0, 0.1, 0.05)
const COLOR_TRACTOR := Color(0.2, 1.0, 0.3)
const COLOR_MINES := Color(1.0, 0.5, 0.0)
const COLOR_VENT := Color(1.0, 0.95, 0.6)
const COLOR_IDLE := Color(0.2, 0.6, 1.0)

# Kept for world.hurt(), which still sets it on anything named "ufo".
var fly_ttl = 0
# Real health. Set it directly to jump phases (tests do).
var life := BOSS_LIFE
var start_life := BOSS_LIFE

var drone
var world
var dead = false
var phase := 1
var state := "intro"
var state_time := 0.0
var attack_index := 0
var current_attack := ""
var vel := Vector3.ZERO
var orbit_angle := 0.0
var orbit_dir := 1.0
var orbit_flip_t := 8.0
var spin_rate := 0.25
var hit_grace := 0.0
var leash_t := 0.0
var clearance_t := 0.0
var ground_floor_y := -INF
var low_t := 0.0
var ping_cooldown := 0.0
var flash_decay := 10.0

# Attack state
var lock_point := Vector3.ZERO
var sweep_origin := Vector3.ZERO
var sweep_from := 0.0
var sweep_to := 0.0
var sweep_angle := 0.0
var sweep_passes := 1
var core_open := false
var core_open_amount := 0.0
var hatch_hold := 0.0
var death_t := 0.0
var death_pop_t := 0.0
var payout_done := false

# Built in _ready
var pods := []
var boss_minis := []
var core: AnimatableBody3D
var core_mat: StandardMaterial3D
var hatch_l: MeshInstance3D
var hatch_r: MeshInstance3D
var ring_mat: StandardMaterial3D
var ring_light: OmniLight3D
var overload_light: OmniLight3D
var beam: MeshInstance3D
var beam_mat: StandardMaterial3D
var cone: MeshInstance3D
var cone_mat: StandardMaterial3D
var sfx := {}
var hum: AudioStreamPlayer3D
var own_rids := []
## Landing deck on top of the hull: a solid AnimatableBody3D (synced to
## physics) that moves with the boss, so the drone's down-ray finds it
## (counts as landed, landed recharge rate) and a resting drone rides along.
var deck: AnimatableBody3D
const DECK_TOP := 8.35
const DECK_RADIUS := 3.0
var beam_spark: CPUParticles3D
var beam_spark_light: OmniLight3D
var _cone_depth := TRACTOR_DEPTH

func _ready():
	drone = get_drone()
	world = drone.world
	hull.boss = self
	hull.part_kind = "hull"
	hull.sync_to_physics = false
	_build_parts()
	_build_deck()
	_build_effects()
	_build_sounds()
	for b in [hull, core] + pods:
		own_rids.append(b.get_rid())
		b.add_collision_exception_with(drone)
		drone.add_collision_exception_with(b)
	own_rids.append(drone.get_rid())
	own_rids.append(deck.get_rid())  # boss beams pass the deck (telegraphed hits still land)
	# Come down in front of the camera, so you see it arrive.
	var fwd = -drone.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.1:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	orbit_angle = atan2(fwd.z, fwd.x)
	global_position = drone.global_position + fwd * ORBIT_RADIUS + Vector3(0, INTRO_HEIGHT, 0)
	global_position.y = maxf(global_position.y, SKY_FLOOR + INTRO_HEIGHT)
	_set_bar(life, BOSS_LIFE)
	if _low():
		_message("WARNING: mothership overhead! It is circling up at %d m: climb to fight it before it moves on." % int(SKY_FLOOR))
	else:
		_message("WARNING: mothership overhead! Its hull is armoured - shoot the 3 glowing pods.")
	_play("arrive")
	flash_light.light_color = COLOR_IDLE
	flash_light.light_energy = 20.0
	_set_state("intro")

func _build_deck():
	deck = AnimatableBody3D.new()
	deck.name = "landing_deck"
	deck.sync_to_physics = true
	deck.collision_layer = 1
	deck.collision_mask = 0
	var cs = CollisionShape3D.new()
	var sh = CylinderShape3D.new()
	sh.radius = DECK_RADIUS
	sh.height = 0.2
	cs.shape = sh
	deck.add_child(cs)
	var mi = MeshInstance3D.new()
	var cm = CylinderMesh.new()
	cm.top_radius = DECK_RADIUS
	cm.bottom_radius = DECK_RADIUS * 1.05
	cm.height = 0.2
	cm.radial_segments = 24
	mi.mesh = cm
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.22, 0.24, 0.27)
	m.metallic = 0.6
	m.roughness = 0.45
	mi.material_override = m
	deck.add_child(mi)
	# Glowing landing ring and an "H".
	var ring = MeshInstance3D.new()
	var tm = TorusMesh.new()
	tm.inner_radius = DECK_RADIUS * 0.72
	tm.outer_radius = DECK_RADIUS * 0.8
	ring.mesh = tm
	ring.scale = Vector3(1, 0.15, 1)
	ring.position.y = 0.1
	ring.material_override = _emissive(Color(0.3, 1.0, 0.5), 2.5)
	deck.add_child(ring)
	for b in [[Vector3(-0.55, 0.11, 0), Vector3(0.18, 0.02, 1.4)], [Vector3(0.55, 0.11, 0), Vector3(0.18, 0.02, 1.4)], [Vector3(0, 0.11, 0), Vector3(1.1, 0.02, 0.18)]]:
		var bar = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = b[1]
		bar.mesh = bm
		bar.position = b[0]
		bar.material_override = _emissive(Color(0.3, 1.0, 0.5), 2.5)
		deck.add_child(bar)
	# top_level, moved explicitly every physics frame (_sync_deck): with
	# sync_to_physics an AnimatableBody only follows its OWN (local)
	# transform changes, so as a plain child of the moving boss its collider
	# stayed where it was spawned.
	deck.top_level = true
	add_child(deck)
	_sync_deck()


func _sync_deck():
	if deck:
		deck.global_transform = global_transform * Transform3D(Basis(), Vector3(0, DECK_TOP - 0.1, 0))


## The drone is sitting (or hovering just above) the landing deck.
func on_deck() -> bool:
	if deck == null or not is_instance_valid(drone) or deck.collision_layer == 0:
		return false
	var rel = deck.global_transform.affine_inverse() * drone.global_position
	return Vector2(rel.x, rel.z).length() < DECK_RADIUS + 0.2 and rel.y > 0.0 and rel.y < 0.8


func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

# ------------------------------------------------------------ building ----

func _emissive(color: Color, energy: float, alpha := 1.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _make_part(kind: String, part_name: String, radius: float, mat: Material) -> AnimatableBody3D:
	var b = AnimatableBody3D.new()
	b.set_script(BossPart)
	b.name = part_name
	b.sync_to_physics = false
	b.boss = self
	b.part_kind = kind
	var cs = CollisionShape3D.new()
	var sphere = SphereShape3D.new()
	sphere.radius = radius
	cs.shape = sphere
	b.add_child(cs)
	var mi = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.material = mat
	mi.mesh = sm
	b.add_child(mi)
	add_child(b)
	return b

func _build_parts():
	for i in POD_COUNT:
		var a = TAU * i / POD_COUNT
		var pod = _make_part("pod", "boss_pod_%d" % i, POD_RADIUS, _emissive(Color(0.2, 0.9, 1.0), 6.0))
		pod.hp = POD_HP
		pod.position = Vector3(cos(a) * POD_RING, POD_Y, sin(a) * POD_RING)
		var l = OmniLight3D.new()
		l.light_color = Color(0.2, 0.9, 1.0)
		l.light_energy = 3.0
		l.omni_range = 8.0
		pod.add_child(l)
		pods.append(pod)
	core_mat = _emissive(Color(1.0, 0.85, 0.3), 2.0)
	core = _make_part("core", "boss_core", CORE_RADIUS, core_mat)
	core.position = Vector3(0, CORE_CLOSED_Y, 0)
	_set_core_shape(false)
	# Hatch: two armour plates under the core that slide apart.
	var plate_mat = StandardMaterial3D.new()
	plate_mat.albedo_color = Color(0.25, 0.27, 0.3)
	plate_mat.metallic = 0.8
	plate_mat.roughness = 0.35
	for side in [-1.0, 1.0]:
		var bm = BoxMesh.new()
		bm.size = Vector3(2.6, 0.3, 5.2)
		bm.material = plate_mat
		var mi = MeshInstance3D.new()
		mi.mesh = bm
		mi.position = Vector3(side * 1.3, -0.15, 0)
		add_child(mi)
		if side < 0:
			hatch_l = mi
		else:
			hatch_r = mi

func _build_effects():
	# Belly ring: the colour of the coming attack.
	ring_mat = _emissive(COLOR_IDLE, 2.0)
	var tm = TorusMesh.new()
	tm.inner_radius = 3.4
	tm.outer_radius = 4.0
	tm.material = ring_mat
	var ring = MeshInstance3D.new()
	ring.mesh = tm
	ring.position = Vector3(0, 0.05, 0)
	add_child(ring)
	ring_light = OmniLight3D.new()
	ring_light.position = Vector3(0, -2.0, 0)
	ring_light.omni_range = 30.0
	ring_light.light_energy = 0.0
	add_child(ring_light)
	overload_light = OmniLight3D.new()
	overload_light.position = Vector3(0, 4.0, 0)
	overload_light.light_color = Color(1.0, 0.1, 0.05)
	overload_light.omni_range = 40.0
	overload_light.light_energy = 0.0
	add_child(overload_light)
	# Beam and tractor cone live in world space.
	beam_mat = _emissive(COLOR_SWEEP, 6.0, 0.3)
	var cm = CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 1.0
	cm.radial_segments = 12
	cm.material = beam_mat
	beam = MeshInstance3D.new()
	beam.mesh = cm
	beam.top_level = true
	beam.visible = false
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	# Impact spark where the beam meets something solid.
	beam_spark = CPUParticles3D.new()
	beam_spark.top_level = true
	beam_spark.emitting = false
	beam_spark.amount = 60
	beam_spark.lifetime = 0.35
	beam_spark.explosiveness = 0.0
	beam_spark.direction = Vector3.UP
	beam_spark.spread = 75.0
	beam_spark.initial_velocity_min = 3.0
	beam_spark.initial_velocity_max = 8.0
	beam_spark.gravity = Vector3(0, -14.0, 0)
	beam_spark.scale_amount_min = 0.6
	beam_spark.scale_amount_max = 1.4
	var spark_mesh = SphereMesh.new()
	spark_mesh.radius = 0.09
	spark_mesh.height = 0.18
	spark_mesh.radial_segments = 4
	spark_mesh.rings = 2
	spark_mesh.material = _emissive(Color(1.0, 0.55, 0.2), 8.0)
	beam_spark.mesh = spark_mesh
	beam_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam_spark)
	beam_spark_light = OmniLight3D.new()
	beam_spark_light.top_level = true
	beam_spark_light.light_color = Color(1.0, 0.35, 0.1)
	beam_spark_light.omni_range = 7.0
	beam_spark_light.light_energy = 0.0
	add_child(beam_spark_light)
	cone_mat = _emissive(COLOR_TRACTOR, 1.5, 0.08)
	var cone_mesh = CylinderMesh.new()
	cone_mesh.top_radius = TRACTOR_TOP_RADIUS
	cone_mesh.bottom_radius = TRACTOR_TOP_RADIUS + TRACTOR_DEPTH * TRACTOR_SPREAD
	cone_mesh.height = TRACTOR_DEPTH
	cone_mesh.cap_top = false
	cone_mesh.cap_bottom = false
	cone_mesh.material = cone_mat
	cone = MeshInstance3D.new()
	cone.mesh = cone_mesh
	cone.top_level = true
	cone.visible = false
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cone)

## Boss audio is all positional and comes from the mothership itself.
## Levels: each file's loudest-400 ms RMS was measured (ffmpeg) and the
## volume set so it lands near its target level at the usual fight distance
## (~22 m from the boss, where unit_size 10 gives -7 dB). Big events (pops,
## phase change, death) aim at -20 dBFS, wind-ups at -24, the hum at -30, so
## the fight sits with the music (~-23) instead of 15 dB above everything.
## Before: unit_size 40 (full volume anywhere within 40 m, i.e. always) and
## 0 dB on files that are already near full scale.
const SFX_UNIT_SIZE := 10.0
const SFX_MAX_DISTANCE := 320.0
const SFX_PANNING := 2.0 # x the project's 3D panning strength (0.5 default) = full stereo

func _setup_3d(p: AudioStreamPlayer3D, db: float):
	p.volume_db = db
	p.max_db = db + 5.0 # cap the close-up boost (e.g. zapped right under the belly)
	p.unit_size = SFX_UNIT_SIZE
	p.max_distance = SFX_MAX_DISTANCE
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.panning_strength = SFX_PANNING
	p.bus = &"SFX"

func _build_sounds():
	# key: [file, pitch, volume dB]   (measured loudest-400 ms RMS in brackets)
	var defs = {
		"arrive": ["res://import/Audio/spaceEngineLarge_000.ogg", 0.6, -11.0],        # -4.9
		"charge": ["res://import/Audio/forceField_001.ogg", 0.7, -9.0],               # -7.8
		"beam": ["res://import/Audio/laserLarge_002.ogg", 0.6, -2.0],                 # -14.2
		"tractor_charge": ["res://import/Audio/forceField_000.ogg", 0.5, -9.0],       # -7.8
		"mines_charge": ["res://import/Audio/computerNoise_001.ogg", 1.0, -13.0],     # -7.9
		"launch": ["res://import/Audio/laserRetro_002.ogg", 0.6, -4.0],               # -13.7
		"ping": ["res://import/Audio/impactMetal_001.ogg", 1.2, -5.0],                # -17.5
		"core_hit": ["res://import/Audio/impactMetal_003.ogg", 0.6, 1.0],             # -18.7
		"pod_pop": ["res://import/Audio/explosionCrunch_000.ogg", 1.0, -2.0],         # -11.5
		"phase": ["res://import/Audio/lowFrequency_explosion_000.ogg", 1.0, -5.0],    # -8.6
		"vent": ["res://import/Audio/thrusterFire_001.ogg", 0.8, -3.0],               # -16.7
		"zap": ["res://import/Audio/laserLarge_000.ogg", 1.4, -4.0],                  # -15.0
		"pop": ["res://import/Audio/explosionCrunch_003.ogg", 1.0, -4.0],             # -12.1
		"die": ["res://import/Audio/lowFrequency_explosion_001.ogg", 0.9, -3.0],      # -8.6
		"mini": ["res://import/Audio/laserRetro_004.ogg", 0.8, -8.0],                 # -11.5
	}
	for key in defs:
		var p = AudioStreamPlayer3D.new()
		p.stream = load(defs[key][0])
		p.pitch_scale = defs[key][1]
		_setup_3d(p, defs[key][2])
		add_child(p)
		sfx[key] = p
	hum = AudioStreamPlayer3D.new()
	var hs = load("res://import/Audio/spaceEngineLow_000.ogg").duplicate()
	hs.loop = true
	hum.stream = hs
	_setup_3d(hum, -16.0)                                                         # -7.2
	add_child(hum)
	# The scene's own players: engine loop and the mini-summon flash.
	_setup_3d($flying, -17.0)                                                     # -8.0
	_setup_3d(flash_sound, -8.0)                                                  # -11.5

func _play(key: String, pitch := -1.0):
	if not sfx.has(key):
		return
	if pitch > 0.0:
		sfx[key].pitch_scale = pitch
	sfx[key].play()

# --------------------------------------------------------------- helpers ----

func _message(text: String):
	if world.has_method("message"):
		world.message(text)

func _set_bar(value, max_value):
	if "boss_life" in world:
		world.boss_max_life = max_value
		world.boss_life = value

func _shake(amount: float):
	if drone.shake < amount:
		drone.shake = amount

func _set_state(s: String):
	state = s
	state_time = 0.0

func _belly() -> Vector3:
	return global_position + BELLY_OFFSET

func _set_core_shape(enabled: bool):
	for c in core.get_children():
		if c is CollisionShape3D:
			c.set_deferred("disabled", not enabled)

func _set_ring(color: Color, energy: float):
	ring_mat.emission = color
	ring_mat.albedo_color = color
	ring_mat.emission_energy_multiplier = energy
	ring_light.light_color = color
	ring_light.light_energy = energy * 1.5

func _pods_alive() -> int:
	var n = 0
	for p in pods:
		if is_instance_valid(p):
			n += 1
	return n

func _log(text: String):
	print("[ufo] ", text)

## Every boss hit on the drone goes through here: moderate power cost and a
## knock that is sideways/up only (more up if it is on the ground), then a
## short grace period so one attack can't hit twice.
func hurt_drone(power: float, knock: Vector3, source := ""):
	if hit_grace > 0.0 or drone.dead:
		return
	# Safe on the landing deck, except from a telegraphed attack in progress.
	if on_deck() and not state in ["sweep", "tractor"]:
		return
	hit_grace = HIT_GRACE
	var flat = Vector3(knock.x, 0.0, knock.z)
	var min_up = 0.7 if drone.has_method("touching_ground") and drone.touching_ground() else 0.25
	knock.y = max(knock.y, flat.length() * min_up)
	drone.draw_power(power)
	drone.linear_velocity += knock # figure_damage() adds a little more for the jolt
	_shake(0.3)
	_log("drone hit by %s: -%.1f power, knock %s" % [source, power, knock])

# ---------------------------------------------------------------- damage ----

func on_part_hit(part, amount: float):
	if dead:
		return
	match part.part_kind:
		"pod":
			if not is_instance_valid(part) or part.hp <= 0.0:
				return
			var dmg = min(amount * POD_DAMAGE_SCALE, part.hp)
			part.hp -= dmg
			life -= dmg
			flash_light.light_color = Color(0.2, 0.9, 1.0)
			flash_light.light_energy = 15.0
			_play("core_hit", 1.3)
			_shake(0.08)
			if part.hp <= 0.0:
				_pop_pod(part, true)
		"core":
			if not core_open or state == "phase_change":
				part.set_meta("armour_frame", Engine.get_physics_frames())
				_hull_hit(amount)
				return
			life -= amount * CORE_DAMAGE_SCALE
			core_mat.emission_energy_multiplier = 30.0
			flash_light.light_color = COLOR_VENT
			flash_light.light_energy = 25.0
			_play("core_hit")
			_shake(0.12)
		_:
			if part is Node:
				part.set_meta("armour_frame", Engine.get_physics_frames())   # gun.gd: no hit marker
			_hull_hit(amount)

## Armour: a clink and a small white flash. Nothing comes off the bar.
func _hull_hit(amount: float):
	if HULL_DAMAGE_SCALE > 0.0 and state != "intro" and state != "phase_change":
		life -= amount * HULL_DAMAGE_SCALE
		flash_light.light_color = Color(1.0, 0.8, 0.5)
		flash_light.light_energy = max(flash_light.light_energy, 8.0)
	_ping()

func _ping():
	if ping_cooldown > 0.0:
		return
	ping_cooldown = 0.15
	_play("ping", randf_range(1.0, 1.4))
	flash_light.light_color = Color(1, 1, 1)
	flash_light.light_energy = max(flash_light.light_energy, 4.0)

func _pop_pod(pod, drop_cell: bool):
	if not is_instance_valid(pod):
		return
	var where = pod.global_position
	pods.erase(pod)
	own_rids.erase(pod.get_rid())
	pod.queue_free()
	_play("pod_pop")
	flash_light.light_color = Color(0.4, 0.9, 1.0)
	flash_light.light_energy = 40.0
	_shake(0.25)
	if drop_cell:
		_drop_cell(Vector3(where.x, drone.global_position.y + 1.0, where.z), CELL_POWER)
	_log("pod destroyed, %d left, life %.0f" % [_pods_alive(), life])

func _drop_cell(pos: Vector3, power: float):
	var cell = Node3D.new()
	cell.set_script(EnergyCell)
	cell.power = power
	cell.drone = drone
	cell.name = "boss_energy_cell"
	drone.get_parent().add_child(cell)
	cell.global_position = pos

func _spawn_mini():
	boss_minis = boss_minis.filter(func(m): return is_instance_valid(m) and not m.dead)
	if boss_minis.size() >= MAX_BOSS_MINIS:
		return
	if get_tree().get_nodes_in_group("mini_ufos").size() >= MAX_WORLD_MINIS:
		return
	var m = mini_ufo.instantiate()
	m.name = "boss_mini_ufo_%d" % randi()
	drone.get_parent().add_child(m)
	m.global_position = _belly() - Vector3(0, 1.5, 0)
	boss_minis.append(m)
	flash_sound.play()
	flash_light.light_color = Color(0, 1, 0)
	flash_light.light_energy = 30.0
	_log("mini summoned")

# ----------------------------------------------------------------- frame ----

func _physics_process(delta):
	if drone == null or not is_instance_valid(drone):
		queue_free()
		return
	state_time += delta
	hit_grace = max(0.0, hit_grace - delta)
	ping_cooldown = max(0.0, ping_cooldown - delta)
	if state != "dying" and state != "leaving":
		_check_phase()
		_check_leave(delta)
	match state:
		"intro":
			_state_intro(delta)
		"idle":
			_state_idle(delta)
		"sweep_windup", "sweep":
			_state_sweep(delta)
		"tractor_approach", "tractor_windup", "tractor":
			_state_tractor(delta)
		"mines_windup":
			_state_mines(delta)
		"vent":
			_state_vent(delta)
		"phase_change":
			_state_phase_change(delta)
		"dying":
			_state_dying(delta)
		"leaving":
			_state_leaving(delta)
	_update_core(delta)
	_update_visuals(delta)
	_sync_deck()
	_push_drone_out_of_hull(delta)
	if not dead and state != "leaving":
		_set_bar(max(life, 0.0), BOSS_LIFE)

func _check_phase():
	if life <= 0.0:
		_start_dying()
		return
	if phase == 1 and (life <= PHASE2_AT or _pods_alive() == 0):
		life = min(life, PHASE2_AT)
		for p in pods.duplicate():
			_pop_pod(p, false)
		_enter_phase(2, "Shield down! The hull is still armour: its belly hatch opens when it fires the tractor beam - shoot the glowing core!")
	elif phase == 2 and life <= PHASE3_AT:
		_enter_phase(3, "It's overloading! The core also vents after every attack - shoot it while the hatch is open.")

func _enter_phase(p: int, text: String):
	phase = p
	_log("PHASE %d (life %.0f)" % [p, life])
	_end_attack()
	_set_state("phase_change")
	_message(text)
	_play("phase")
	flash_light.light_color = Color(1, 0.4, 0.1)
	flash_light.light_energy = 50.0
	_shake(0.45)
	_drop_cell(drone.global_position + Vector3(randf_range(-3, 3), 1.5, randf_range(-3, 3)), CELL_POWER)
	for i in PHASE_MINIS[p]:
		_spawn_mini()
	attack_index = 0
	hatch_hold = 0.0
	if p == 3:
		spin_rate = 0.6
		if "music" in world and world.music:
			world.music.pitch_scale = 1.12

func _check_leave(delta):
	if drone.dead:
		_log("drone died, leaving")
		_start_leaving()
		return
	if _low():
		# Far below: it waits a while for the pilot to climb, then goes.
		low_t += delta
		var flat = Vector2(global_position.x - drone.global_position.x, global_position.z - drone.global_position.z).length()
		if low_t > LOW_PATIENCE or flat > LEASH:
			_log("drone stayed below, leaving")
			# Grounding it is the story step: back soon, not a day later.
			var story_step = world.has_method("mothership_story_step") and world.mothership_story_step()
			_start_leaving(30.0 if story_step else COOLDOWN_AFTER_LEAVE)
		return
	low_t = 0.0
	if global_position.distance_to(drone.global_position) > LEASH:
		leash_t += delta
		if leash_t > LEASH_TIME:
			_log("drone escaped, leaving")
			_start_leaving()
	else:
		leash_t = 0.0

# ---------------------------------------------------------- movement ----

func _anchor() -> Vector3:
	var p = drone.global_position + Vector3(cos(orbit_angle), 0, sin(orbit_angle)) * ORBIT_RADIUS
	p.y = maxf(drone.global_position.y + HOVER_HEIGHT, SKY_FLOOR)
	return p


func _low() -> bool:
	return drone.global_position.y < SKY_FLOOR - LOW_BAND

func _steer_to(target: Vector3, max_speed: float, delta: float, response := 1.5):
	clearance_t -= delta
	if clearance_t <= 0.0:
		clearance_t = 0.25
		_probe_ground()
	target.y = max(target.y, ground_floor_y)
	var wanted = ((target - global_position) * 1.2).limit_length(max_speed)
	vel = vel.lerp(wanted, 1.0 - exp(-delta * response))
	global_position += vel * delta

func _hold(delta):
	vel = vel.lerp(Vector3.ZERO, 1.0 - exp(-delta * 4.0))
	global_position += vel * delta

func _probe_ground():
	var from = global_position + Vector3(0, 2, 0)
	var q = PhysicsRayQueryParameters3D.create(from, from - Vector3(0, 40, 0))
	q.exclude = own_rids
	var hit = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		ground_floor_y = -INF
	else:
		ground_floor_y = hit.position.y + MIN_GROUND_CLEARANCE

func _orbit(delta):
	orbit_flip_t -= delta
	if orbit_flip_t <= 0.0:
		orbit_flip_t = randf_range(6.0, 11.0)
		orbit_dir = -orbit_dir
	var rate = ORBIT_RATE * (1.6 if phase == 3 else 1.0)
	orbit_angle += orbit_dir * rate * delta

# The hull has no physical contact with the drone; if you fly into it you
# are eased out sideways (or up, over the top) instead of rammed.
func _push_drone_out_of_hull(delta):
	if dead or on_deck():
		return
	var rel = drone.global_position - global_position
	if rel.y < -0.5 or rel.y > 8.5:
		return
	var flat = Vector3(rel.x, 0, rel.z)
	var r = flat.length()
	var hull_r = 3.4 + clamp(rel.y / 3.1, 0.0, 1.0) * 8.3
	if rel.y > 4.0:
		hull_r = lerp(11.7, 3.2, clamp((rel.y - 4.0) / 4.2, 0.0, 1.0))
	if r > hull_r + 0.4:
		return
	var out = flat.normalized() if r > 0.1 else Vector3.RIGHT
	if rel.y > 4.0:
		out = (out + Vector3.UP * 2.0).normalized()
	drone.linear_velocity += out * 20.0 * delta

# ------------------------------------------------------------- states ----

func _state_intro(delta):
	var target = _anchor()
	var to = target - global_position
	var step = INTRO_SPEED * delta
	if to.length() <= step:
		global_position = target
	else:
		global_position += to.normalized() * step
	_set_ring(COLOR_IDLE, 2.0 + 3.0 * abs(sin(state_time * 4.0)))
	if to.length() < 1.0 or state_time > 8.0:
		_set_state("idle")

func _state_idle(delta):
	_orbit(delta)
	_steer_to(_anchor(), MOVE_SPEED, delta)
	_set_ring(Color(1, 0.15, 0.05) if phase == 3 else COLOR_IDLE, 2.0)
	# features/candy_city: no lock on a cloaked drone (meta "ufo_cloak").
	if state_time > ATTACK_GAP[phase] and not bool(drone.get_meta("ufo_cloak", false)) and not _low():
		_start_attack()

func _start_attack():
	var pattern = PATTERN[phase]
	current_attack = pattern[attack_index % pattern.size()]
	attack_index += 1
	match current_attack:
		"sweep":
			lock_point = drone.global_position
			sweep_passes = 2 if phase == 3 else 1
			var side = -1.0 if randf() < 0.5 else 1.0
			var to = lock_point - _belly()
			var bearing = atan2(to.x, to.z)
			sweep_from = bearing + side * deg_to_rad(SWEEP_ARC_DEG)
			sweep_to = bearing - side * deg_to_rad(SWEEP_ARC_DEG)
			sweep_angle = sweep_from
			_play("charge", 0.6)
			_set_state("sweep_windup")
		"tractor":
			_set_state("tractor_approach")
		"mines":
			lock_point = drone.global_position
			_play("mines_charge")
			_set_state("mines_windup")
	_log("attack: %s (phase %d)" % [current_attack, phase])

func _end_attack():
	beam.visible = false
	_set_spark(false, Vector3.ZERO, Vector3.UP)
	cone.visible = false
	if hum.playing:
		hum.stop()
	current_attack = ""

func _after_attack():
	_end_attack()
	# The hatch stays open a moment after the tractor lets go.
	hatch_hold = min(hatch_hold, 1.0)
	if phase == 3 and state != "tractor":
		_play("vent")
		hatch_hold = VENT_TIME
		_set_state("vent")
	else:
		_set_state("idle")

# --------------------------------------------------------- occlusion ----

## First solid (terrain, buildings, trees, props) between two points, or {}.
## Ignores the boss itself, the drone and moving bodies (minis, mines,
## crystals, people): only real cover stops a beam or a blast.
func _solid_hit(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree():
		return {}
	var space = get_world_3d().direct_space_state
	var ex = own_rids.duplicate()
	for i in 6:
		var q = PhysicsRayQueryParameters3D.create(from, to, 1)
		q.exclude = ex
		var hit = space.intersect_ray(q)
		if hit.is_empty():
			return {}
		var c = hit.get("collider")
		if c is RigidBody3D or c is CharacterBody3D or c is AnimatableBody3D:
			ex.append(hit.rid)
			continue
		return hit
	return {}


## True when nothing solid stands between the boss's belly and the drone.
func _can_reach_drone(from: Vector3) -> bool:
	return _solid_hit(from, drone.global_position).is_empty()


func _set_spark(on: bool, at: Vector3, normal: Vector3) -> void:
	if beam_spark == null:
		return
	beam_spark.emitting = on
	if on:
		beam_spark.global_position = at + normal * 0.05
		beam_spark.direction = normal
		beam_spark_light.global_position = at + normal * 0.4
		beam_spark_light.light_energy = 5.0 + 3.0 * randf()
	else:
		beam_spark_light.light_energy = 0.0


## Clip a beam of `length` along dir at the first solid. Returns
## [length, hit Dictionary].
func _clip_beam(dir: Vector3, length: float) -> Array:
	var hit = _solid_hit(sweep_origin, sweep_origin + dir * length)
	if hit.is_empty():
		return [length, hit]
	return [sweep_origin.distance_to(hit.position), hit]


# Sweep: lock your height, show a faint line at the start angle, then sweep.
func _beam_dir(bearing: float) -> Vector3:
	var to = lock_point - sweep_origin
	var flat = Vector2(to.x, to.z).length()
	var horizontal = Vector3(sin(bearing), 0, cos(bearing)) * flat
	return (horizontal + Vector3(0, to.y, 0)).normalized()

func _beam_length() -> float:
	return clamp(lock_point.distance_to(sweep_origin) * 2.0, 20.0, 70.0)

func _place_beam(dir: Vector3, length: float, radius: float):
	var y = dir
	var x = y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z = x.cross(y).normalized()
	beam.global_transform = Transform3D(Basis(x * radius, y * length, z * radius), sweep_origin + dir * length * 0.5)
	beam.visible = true

func _state_sweep(delta):
	_hold(delta)
	sweep_origin = _belly()
	var windup = SWEEP_WINDUP[phase]
	if state == "sweep_windup":
		var k = state_time / windup
		_set_ring(COLOR_SWEEP, 2.0 + 10.0 * k * abs(sin(state_time * 16.0)))
		sfx["charge"].pitch_scale = 0.6 + 0.8 * k
		beam_mat.albedo_color.a = 0.15 + 0.15 * abs(sin(state_time * 20.0))
		var wdir = _beam_dir(sweep_angle)
		_place_beam(wdir, _clip_beam(wdir, _beam_length())[0], 0.12)
		if state_time >= windup:
			_play("beam")
			_set_state("sweep")
		return
	beam_mat.albedo_color.a = 0.75
	_set_ring(COLOR_SWEEP, 12.0)
	var step = deg_to_rad(SWEEP_SPEED_DEG[phase]) * delta
	sweep_angle = move_toward(sweep_angle, sweep_to, step)
	var dir = _beam_dir(sweep_angle)
	# The beam stops at the first solid: shorter visual, a spark there, and
	# nothing behind it gets hurt.
	var clip = _clip_beam(dir, _beam_length())
	var length: float = clip[0]
	var bhit: Dictionary = clip[1]
	_place_beam(dir, length, BEAM_VISUAL_RADIUS)
	_set_spark(not bhit.is_empty(), bhit.get("position", Vector3.ZERO), bhit.get("normal", Vector3.UP))
	# Hit test: distance from the drone to the (clipped) beam segment.
	var rel = drone.global_position - sweep_origin
	var raw_along = rel.dot(dir)
	var along = clamp(raw_along, 0.0, length)
	var miss = rel - dir * along
	if miss.length() < BEAM_HIT_RADIUS and raw_along <= length + 0.1 and _can_reach_drone(sweep_origin):
		# Shoved along with the sweep, a little up.
		var push = Vector3(cos(sweep_angle), 0, -sin(sweep_angle)) * sign(sweep_to - sweep_from)
		hurt_drone(BEAM_DAMAGE, push * BEAM_KNOCK + Vector3(0, BEAM_KNOCK * 0.35, 0), "sweep beam")
	if is_equal_approx(sweep_angle, sweep_to):
		sweep_passes -= 1
		if sweep_passes > 0:
			var t = sweep_from
			sweep_from = sweep_to
			sweep_to = t
			_play("beam")
		else:
			_after_attack()

# Tractor: glide overhead, charge (hatch opens - shoot now), then pull.
func _state_tractor(delta):
	var above = drone.global_position + Vector3(0, TRACTOR_HEIGHT, 0)
	var flat_dist = Vector2(global_position.x - drone.global_position.x, global_position.z - drone.global_position.z).length()
	match state:
		"tractor_approach":
			_steer_to(above, TRACTOR_APPROACH_SPEED, delta, 2.0)
			_set_ring(COLOR_TRACTOR, 1.5 + 1.5 * abs(sin(state_time * 3.0)))
			if flat_dist < 3.0 or state_time > TRACTOR_MAX_APPROACH:
				_play("tractor_charge")
				hatch_hold = TRACTOR_WINDUP + TRACTOR_TIME + 1.0
				_set_state("tractor_windup")
		"tractor_windup":
			_steer_to(above, TRACTOR_FOLLOW_SPEED, delta)
			var k = state_time / TRACTOR_WINDUP
			_set_ring(COLOR_TRACTOR, 3.0 + 9.0 * k * abs(sin(state_time * 14.0)))
			_place_cone(0.04 + 0.08 * k)
			if state_time >= TRACTOR_WINDUP:
				hum.play()
				_set_state("tractor")
		"tractor":
			_steer_to(above, TRACTOR_FOLLOW_SPEED, delta)
			var k = state_time / TRACTOR_TIME
			_set_ring(COLOR_TRACTOR, 10.0)
			_place_cone(0.14 + 0.08 * abs(sin(state_time * 6.0)))
			hum.pitch_scale = 0.8 + 0.6 * k
			var rel = drone.global_position - _belly()
			var below = -rel.y
			var flat = Vector3(rel.x, 0, rel.z)
			var radius = TRACTOR_TOP_RADIUS + max(below, 0.0) * TRACTOR_SPREAD
			# Under a roof / bridge / tree cover: the beam can't reach you.
			if below > 0.0 and below < _cone_depth and flat.length() < radius and _can_reach_drone(_belly()):
				if below < TRACTOR_ZAP_RANGE:
					var out = flat.normalized() if flat.length() > 0.2 else Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
					_play("zap")
					hurt_drone(TRACTOR_ZAP_DAMAGE, out * TRACTOR_SPIT, "tractor zap")
					_after_attack()
					return
				var pull = drone.gravity * lerp(TRACTOR_PULL_START, TRACTOR_PULL_END, k)
				var inward = -flat.normalized() * TRACTOR_INWARD * (flat.length() / radius) if flat.length() > 0.1 else Vector3.ZERO
				drone.linear_velocity += (Vector3(0, pull, 0) + inward) * delta
			if state_time >= TRACTOR_TIME:
				_after_attack()

func _place_cone(alpha: float):
	cone_mat.albedo_color.a = alpha
	# The cone ends on the first solid below the belly (roof, ground) instead
	# of shining through it. Rebuild the mesh only when the depth changes.
	var top = _belly()
	var hit = _solid_hit(top, top - Vector3(0, TRACTOR_DEPTH, 0))
	var depth = clampf(top.y - hit.position.y, 1.0, TRACTOR_DEPTH) if not hit.is_empty() else TRACTOR_DEPTH
	if absf(depth - _cone_depth) > 0.4:
		_cone_depth = depth
		var cm: CylinderMesh = cone.mesh
		cm.height = depth
		cm.bottom_radius = TRACTOR_TOP_RADIUS + depth * TRACTOR_SPREAD
	cone.global_transform = Transform3D(Basis(), top - Vector3(0, _cone_depth * 0.5, 0))
	cone.visible = true

func _state_mines(delta):
	_hold(delta)
	var k = state_time / MINES_WINDUP
	_set_ring(COLOR_MINES, 2.0 + 10.0 * k * (1.0 if fmod(state_time * 8.0, 1.0) < 0.5 else 0.2))
	if state_time < MINES_WINDUP:
		return
	var from = _belly()
	var to = lock_point - from
	var side = Vector3(to.z, 0, -to.x).normalized()
	for off in MINE_OFFSETS[phase]:
		var mine = AnimatableBody3D.new()
		mine.set_script(BossMine)
		mine.drone = drone
		mine.world = world
		mine.boss = self
		mine.target = lock_point + side * off
		drone.get_parent().add_child(mine)
		mine.global_position = from
	_play("launch")
	_log("launched %d mine(s)" % MINE_OFFSETS[phase].size())
	_after_attack()

func _state_vent(delta):
	_hold(delta)
	_set_ring(COLOR_VENT, 4.0 + 4.0 * abs(sin(state_time * 10.0)))
	if state_time >= VENT_TIME:
		_set_state("idle")

func _state_phase_change(delta):
	_hold(delta)
	# Shudder.
	mesh.position = Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.2), randf_range(-0.3, 0.3)) * (1.0 - state_time / PHASE_CHANGE_TIME)
	_set_ring(Color(1, 0.4, 0.1), 6.0 * abs(sin(state_time * 12.0)))
	if state_time >= PHASE_CHANGE_TIME:
		mesh.position = Vector3.ZERO
		_set_state("idle")

func _start_dying():
	if dead:
		return
	dead = true
	_log("DYING")
	_drop_deck()
	_end_attack()
	_set_state("dying")
	hatch_hold = 0.0
	for p in pods.duplicate():
		_pop_pod(p, false)
	_set_core_shape(false)
	for b in [hull]:
		for c in b.get_children():
			if c is CollisionShape3D:
				c.set_deferred("disabled", true)
	if "boss_life" in world:
		world.boss_max_life = null
		world.boss_life = null
	if "music" in world and world.music:
		world.music.pitch_scale = 1.0
	_message("The mothership is going down!")

func _state_dying(delta):
	if not payout_done:
		# Spin up, list over and sink while bits of it blow off.
		spin_rate = lerp(spin_rate, 4.0, delta)
		rotation.z = lerp(rotation.z, 0.5, delta * 0.8)
		global_position.y -= delta * 1.5
		death_pop_t -= delta
		if death_pop_t <= 0.0:
			death_pop_t = 0.3
			_play("pop", randf_range(0.8, 1.3))
			flash_light.light_color = Color(1, randf_range(0.3, 0.8), 0.1)
			flash_light.light_energy = 30.0
			_shake(0.15)
		if state_time >= DEATH_TIME:
			_payout()
		return
	mesh.scale = mesh.scale.lerp(Vector3.ONE * 0.01, delta * 6.0)
	if state_time > DEATH_TIME + 5.0:
		_log("done")
		queue_free()

func _payout():
	payout_done = true
	# Every kill, counted (features/story: the post-game "No Parking" wants
	# one after the ending; campaign_boss_defeated only records the first).
	if drone != null and is_instance_valid(drone) and "inventory" in drone:
		drone.inventory["mothership_kills"] = int(drone.inventory.get("mothership_kills", 0)) + 1
	_play("die")
	expload_effect.emitting = true
	flash_light.light_color = Color(1, 0.9, 0.6)
	flash_light.light_energy = 60.0
	_shake(0.7)
	for c in get_children():
		if c != mesh and c != expload_effect and c != flash_light and not (c is AudioStreamPlayer3D):
			if c is Node3D:
				c.visible = false
	for m in boss_minis:
		if is_instance_valid(m) and not m.dead:
			m.life = 0
	# Loot rains at your height, under where it died.
	var total = randi_range(CRYSTAL_MIN, CRYSTAL_MAX)
	var centre = Vector3(global_position.x, drone.global_position.y + 1.5, global_position.z)
	centre.y = max(centre.y, ground_floor_y - MIN_GROUND_CLEARANCE + 1.5) # not inside a hill
	var each = int(total / CRYSTAL_PIECES)
	for i in CRYSTAL_PIECES:
		var a = TAU * i / CRYSTAL_PIECES
		var value = each if i < CRYSTAL_PIECES - 1 else total - each * (CRYSTAL_PIECES - 1)
		world.add_crystal_to_world(value, centre + Vector3(cos(a), 0, sin(a)) * 3.0)
	_drop_cell(centre, 50.0)
	world.set_meta("boss_cooldown_until", Time.get_ticks_msec() / 1000.0 + COOLDOWN_AFTER_WIN)
	_message("Mothership destroyed! %d crystals below where it fell." % total)
	_log("payout %d crystals" % total)

func _drop_deck():
	if deck:
		deck.collision_layer = 0
		deck.visible = false


func _start_leaving(cooldown := COOLDOWN_AFTER_LEAVE):
	_end_attack()
	_drop_deck()
	hatch_hold = 0.0
	_set_state("leaving")
	if "boss_life" in world:
		world.boss_max_life = null
		world.boss_life = null
	world.set_meta("boss_cooldown_until", Time.get_ticks_msec() / 1000.0 + cooldown)

func _state_leaving(delta):
	global_position += Vector3(0, 25.0, 0) * delta
	if state_time > 5.0:
		queue_free()

# ------------------------------------------------------------- visuals ----

func _update_core(delta):
	hatch_hold = max(0.0, hatch_hold - delta)
	var want_open = hatch_hold > 0.0 and not dead and state != "phase_change"
	core_open_amount = move_toward(core_open_amount, 1.0 if want_open else 0.0, delta * 3.0)
	var now_open = core_open_amount > 0.6
	if now_open != core_open:
		core_open = now_open
		_set_core_shape(core_open)
		_log("core %s" % ("EXPOSED" if core_open else "closed"))
	core.position.y = lerp(CORE_CLOSED_Y, CORE_OPEN_Y, core_open_amount)
	hatch_l.position.x = lerp(-1.3, -4.2, core_open_amount)
	hatch_r.position.x = lerp(1.3, 4.2, core_open_amount)
	core_mat.emission_energy_multiplier = lerp(core_mat.emission_energy_multiplier, 2.0 + 6.0 * core_open_amount, delta * 6.0)

func _update_visuals(delta):
	rotation.y += spin_rate * delta
	if phase == 3 and not dead:
		rotation.x = sin(Time.get_ticks_msec() / 1000.0 * 1.3) * 0.06
		rotation.z = cos(Time.get_ticks_msec() / 1000.0 * 1.1) * 0.06
		overload_light.light_energy = 2.0 + 2.0 * randf()
	if flash_light.light_energy > 0:
		flash_light.light_energy = lerp(flash_light.light_energy, 0.0, delta * 6.0)

func _exit_tree():
	if world and "boss_life" in world and not dead:
		world.boss_max_life = null
		world.boss_life = null
	if world and "music" in world and world.music:
		world.music.pitch_scale = 1.0

func _on_flying_finished():
	$flying.play()
