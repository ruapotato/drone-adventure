extends Node3D
## Weather visuals and sound, driven by weather.gd's live state:
##  - rain streaks (GPUParticles3D around the camera; a follow-camera
##    heightfield stops them on roofs and terrain) and snow flakes
##  - distant rain curtains (one open cylinder around the camera)
##  - overcast: darker sky and sun, greyer and thicker fog, greyer sky colours
##  - rain and wind ambience loops, synthesised at startup
##
## world.gd sets the fog colour, sky energy and (via sun.gd) the sun energy
## every frame, and lerps fog density from its current value. To change
## them without fighting it, an EnvPre node (process_priority -1000, runs
## first) puts world's own values back, world.gd runs on them as if we
## weren't here, then this node (process_priority 1000, runs last) remembers
## them and applies the weather on top for rendering.

const RainShader = preload("res://features/weather/rain.gdshader")
const CurtainShader = preload("res://features/weather/curtain.gdshader")

const RAIN_AMOUNT := 5000
const SNOW_AMOUNT := 3000
const OVERCAST_FOG := Color(0.5, 0.53, 0.57)
const OVERCAST_SKY := Color(0.36, 0.39, 0.43)

var weather: Node = null
var world: Node = null
var drone: Node3D = null
var env: Environment = null
var sky_mat: ProceduralSkyMaterial = null
var sun: DirectionalLight3D = null

var rain: GPUParticles3D
var snow: GPUParticles3D
var rain_pm: ParticleProcessMaterial
var snow_pm: ParticleProcessMaterial
var rain_mat: ShaderMaterial
var heightfield: GPUParticlesCollisionHeightField3D
var curtain: MeshInstance3D
var curtain_mat: ShaderMaterial
var rain_player: AudioStreamPlayer
var wind_player: AudioStreamPlayer

## Debug: hide the particles and curtains (keeps sky / fog / sound), for A/B timing.
var force_hidden := false

var _applied := false
var _base_fog := 0.0
var _base_fog_color := Color.WHITE
var _base_sky := 1.0
var _base_sun := 1.0
var _orig_sky_top := Color.WHITE
var _orig_sky_horizon := Color.WHITE
var _orig_ground_horizon := Color.WHITE
var _cam_prev := Vector3.ZERO
var _cam_vel := Vector3.ZERO


class EnvPre extends Node:
	var fx
	func _process(_delta: float) -> void:
		fx.restore_env()


func setup(w: Node) -> void:
	weather = w
	world = w.world
	drone = w.drone
	var we = world.get_node_or_null("WorldEnvironment")
	if we and we.environment:
		env = we.environment
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			sky_mat = env.sky.sky_material
			_orig_sky_top = sky_mat.sky_top_color
			_orig_sky_horizon = sky_mat.sky_horizon_color
			_orig_ground_horizon = sky_mat.ground_horizon_color
	sun = world.get_node_or_null("sun")
	process_priority = 1000
	var pre = EnvPre.new()
	pre.name = "env_pre"
	pre.fx = self
	pre.process_priority = -1000
	add_child(pre)
	_build_rain()
	_build_snow()
	_build_curtain()
	_build_audio()


# --- Build ---------------------------------------------------------------------------

func _build_rain() -> void:
	rain = GPUParticles3D.new()
	rain.name = "rain"
	rain.amount = RAIN_AMOUNT
	rain.lifetime = 1.4
	rain.local_coords = false
	rain.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rain.collision_base_size = 0.05
	rain.amount_ratio = 0.0
	rain.emitting = false
	rain_pm = ParticleProcessMaterial.new()
	rain_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rain_pm.emission_box_extents = Vector3(15, 1.5, 15)
	rain_pm.direction = Vector3(0, -1, 0)
	rain_pm.spread = 2.0
	rain_pm.initial_velocity_min = 9.0
	rain_pm.initial_velocity_max = 10.5
	rain_pm.gravity = Vector3(0, -2.0, 0)
	rain_pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	rain.process_material = rain_pm
	var quad = QuadMesh.new()
	quad.size = Vector2(1, 1)
	rain_mat = ShaderMaterial.new()
	rain_mat.shader = RainShader
	quad.material = rain_mat
	rain.draw_pass_1 = quad
	add_child(rain)
	# Stops drops on roofs, trees and terrain near the camera.
	heightfield = GPUParticlesCollisionHeightField3D.new()
	heightfield.name = "rain_heightfield"
	heightfield.size = Vector3(34, 60, 34)
	heightfield.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_256
	heightfield.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	heightfield.follow_camera_enabled = true
	heightfield.visible = false
	add_child(heightfield)


func _build_snow() -> void:
	snow = GPUParticles3D.new()
	snow.name = "snow"
	snow.amount = SNOW_AMOUNT
	snow.lifetime = 8.0
	snow.local_coords = false
	snow.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))
	snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	snow.collision_base_size = 0.05
	snow.amount_ratio = 0.0
	snow.emitting = false
	snow_pm = ParticleProcessMaterial.new()
	snow_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	snow_pm.emission_box_extents = Vector3(16, 6, 16)
	snow_pm.direction = Vector3(0, -1, 0)
	snow_pm.spread = 25.0
	snow_pm.initial_velocity_min = 0.8
	snow_pm.initial_velocity_max = 1.5
	snow_pm.gravity = Vector3(0, -0.3, 0)
	snow_pm.damping_min = 0.3
	snow_pm.damping_max = 0.6
	snow_pm.turbulence_enabled = true
	snow_pm.turbulence_noise_strength = 0.6
	snow_pm.turbulence_noise_scale = 4.0
	snow_pm.turbulence_influence_min = 0.05
	snow_pm.turbulence_influence_max = 0.12
	snow_pm.scale_min = 0.6
	snow_pm.scale_max = 1.3
	snow_pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	snow.process_material = snow_pm
	var quad = QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, 0.9)
	var g = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt = GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(0.5, 0.0)
	gt.width = 16
	gt.height = 16
	m.albedo_texture = gt
	quad.material = m
	snow.draw_pass_1 = quad
	add_child(snow)


func _build_curtain() -> void:
	curtain = MeshInstance3D.new()
	curtain.name = "rain_curtain"
	var cyl = CylinderMesh.new()
	cyl.top_radius = 150.0
	cyl.bottom_radius = 150.0
	cyl.height = 220.0
	cyl.radial_segments = 40
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	curtain_mat = ShaderMaterial.new()
	curtain_mat.shader = CurtainShader
	cyl.material = curtain_mat
	curtain.mesh = cyl
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	curtain.custom_aabb = AABB(Vector3(-200, -150, -200), Vector3(400, 300, 400))
	curtain.visible = false
	add_child(curtain)


func _build_audio() -> void:
	var bus = "Ambience" if AudioServer.get_bus_index("Ambience") >= 0 else "Master"
	rain_player = AudioStreamPlayer.new()
	rain_player.name = "rain_sound"
	rain_player.stream = _make_loop("rain")
	rain_player.bus = bus
	rain_player.volume_db = -80.0
	add_child(rain_player)
	wind_player = AudioStreamPlayer.new()
	wind_player.name = "wind_sound"
	wind_player.stream = _make_loop("wind")
	wind_player.bus = bus
	wind_player.volume_db = -80.0
	add_child(wind_player)


## 3 s seamless noise loops. Rain: hiss plus droplet ticks. Wind: low
## rumbling brown noise (gusts come from the player's volume).
func _make_loop(kind: String) -> AudioStreamWAV:
	var rate = 22050
	var n = rate * 3
	var fade = rate / 4
	var rng = RandomNumberGenerator.new()
	rng.seed = 99 if kind == "rain" else 17
	var s = PackedFloat32Array()
	s.resize(n + fade)
	var lp = 0.0
	var lp2 = 0.0
	var drop = 0.0
	var peak = 0.0001
	for i in n + fade:
		var w = rng.randf() * 2.0 - 1.0
		var v = 0.0
		if kind == "rain":
			lp += (w - lp) * 0.25
			var hiss = w - lp # high-passed
			if rng.randf() < 0.012:
				drop = rng.randf_range(0.4, 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			drop *= 0.93
			lp2 += (hiss * 0.5 + drop * w - lp2) * 0.6
			v = lp2
		else:
			lp += (w - lp) * 0.02
			lp2 += (lp - lp2) * 0.05
			v = lp2
		s[i] = v
		peak = maxf(peak, absf(v))
	var data = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var v = s[i]
		if i < fade:
			var a = float(i) / fade
			v = s[i] * a + s[n + i] * (1.0 - a)
		data.encode_s16(i * 2, int(clampf(v / peak * 0.8, -1.0, 1.0) * 32000.0))
	var wav = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


# --- Environment ----------------------------------------------------------------------

func restore_env() -> void:
	if not _applied or env == null:
		return
	_applied = false
	world.set_fog(_base_fog)
	world.set_fog_color(_base_fog_color)
	if sky_mat:
		sky_mat.sky_energy_multiplier = _base_sky
	if sun:
		sun.light_energy = _base_sun


func _apply_env() -> void:
	if env == null:
		return
	var c = weather.cloud_cover
	var p = weather.precip_world
	if sky_mat:
		var g = c * 0.85
		sky_mat.sky_top_color = _orig_sky_top.lerp(OVERCAST_SKY, g)
		sky_mat.sky_horizon_color = _orig_sky_horizon.lerp(OVERCAST_SKY * 1.25, g)
		sky_mat.ground_horizon_color = _orig_ground_horizon.lerp(OVERCAST_SKY, g)
	if weather.underground or c < 0.01 and p < 0.01:
		return
	_base_fog = world.get_fog()
	_base_fog_color = env.fog_light_color
	_base_sky = sky_mat.sky_energy_multiplier if sky_mat else 1.0
	_base_sun = sun.light_energy if sun else 1.0
	world.set_fog(_base_fog + c * 0.004 + p * 0.014)
	# Overcast grey, dimmer at night (sky energy is ~1 by day, ~0 at night).
	var daylight = lerpf(0.3, 1.0, clampf(_base_sky, 0.0, 1.0))
	world.set_fog_color(_base_fog_color.lerp(OVERCAST_FOG * daylight, c * 0.75))
	if sky_mat:
		sky_mat.sky_energy_multiplier = _base_sky * (1.0 - 0.5 * c)
	if sun:
		sun.light_energy = _base_sun * (1.0 - 0.6 * c)
	_applied = true


# --- Per frame ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if weather == null or not weather._started:
		return
	_apply_env()
	var cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp = cam.global_position
	if delta > 0.0:
		_cam_vel = _cam_vel.lerp((cp - _cam_prev) / delta, 1.0 - exp(-delta * 8.0))
		if _cam_vel.length() > 80.0: # teleported
			_cam_vel = Vector3.ZERO
	_cam_prev = cp
	# Indoors / under a roof (at the drone or the camera): fade the
	# camera-following rain, snow and curtains out.
	var outside = clampf(1.0 - weather.indoor * 1.25, 0.0, 1.0)
	var p = weather.precip * outside
	var w = weather.wind
	var raining = p > 0.02 and not weather.is_snow
	var snowing = p > 0.02 and weather.is_snow

	# Rain: emit upwind and ahead of where the camera is going.
	if raining:
		var drop_v = Vector3(w.x * 0.8, -10.0, w.z * 0.8)
		rain_pm.direction = drop_v.normalized()
		rain_pm.initial_velocity_min = drop_v.length() * 0.92
		rain_pm.initial_velocity_max = drop_v.length() * 1.05
		rain.global_position = cp + Vector3(0, 7.0, 0) - Vector3(drop_v.x, 0, drop_v.z) * 0.7 + _cam_vel * 0.6
		rain.amount_ratio = clampf(p, 0.0, 1.0)
		var rel = drop_v - _cam_vel
		rain_mat.set_shader_parameter("streak_dir", rel.normalized())
		rain_mat.set_shader_parameter("streak_len", clampf(rel.length() * 0.045, 0.3, 1.0))
	if rain.emitting != raining:
		rain.emitting = raining
	rain.visible = true
	if snowing:
		snow_pm.direction = Vector3(w.x * 0.3, -1.0, w.z * 0.3).normalized()
		snow_pm.gravity = Vector3(w.x * 0.15, -0.3, w.z * 0.15)
		snow.global_position = cp + Vector3(0, 3.0, 0) - Vector3(w.x, 0, w.z) * 2.0 + _cam_vel * 1.5
		snow.amount_ratio = clampf(p * 1.2, 0.0, 1.0)
	if snow.emitting != snowing:
		snow.emitting = snowing
	snow.visible = true
	heightfield.visible = raining or snowing

	# Curtains far out in the murk.
	var curtain_amount = 0.0 if weather.underground else clampf(weather.precip_world * 1.3, 0.0, 1.0) * outside
	curtain.visible = curtain_amount > 0.02
	if curtain.visible:
		curtain.global_position = Vector3(cp.x, cp.y + 20.0, cp.z)
		curtain_mat.set_shader_parameter("intensity", curtain_amount)
		curtain_mat.set_shader_parameter("snow", 1.0 if weather.is_snow else 0.0)

	if force_hidden:
		rain.visible = false
		snow.visible = false
		curtain.visible = false
		heightfield.visible = false

	# Sound.
	var rain_level = 0.0
	# Rain on the roof: muffled, not silent.
	var p_audio = weather.precip
	if p_audio > 0.02 and not weather.is_snow:
		rain_level = p_audio * (0.45 if weather.covered else 1.0) * lerpf(1.0, 0.3, weather.indoor)
	_set_loop(rain_player, rain_level * 0.7, 1.0 - 0.15 * weather.indoor)
	# weather.wind is already ~0 at an indoor drone; muffle for an indoor camera too.
	var wl = clampf(weather.wind_speed / 9.0, 0.0, 1.0) * lerpf(1.0, 0.2, weather.indoor)
	_set_loop(wind_player, pow(wl, 1.3) * 0.6, 0.75 + 0.5 * wl)


func _set_loop(pl: AudioStreamPlayer, level: float, pitch: float) -> void:
	if level < 0.01:
		if pl.playing:
			pl.stop()
		return
	if not pl.playing:
		pl.play()
	pl.volume_db = linear_to_db(level)
	pl.pitch_scale = pitch
