extends Node3D
## The Sky City: a FLYING CANDY CITY. Root script of res://city.tscn, which
## features/cabins/sky_city_loader.gd instances under world/city_loader at
## (0, 450, 0). Floating cookie islands joined by licorice-rope bridges,
## built in code (candy_build.gd, one island per frame) from MultiMesh
## primitives (candy_kit.gd); every prop is breakable (candy_breakables.gd).
##
## Kept from the old city, because the campaign depends on them:
##   - the cabin portals land the drone ~5 m around (0, 449, 0) and the way
##     back (TP4) hangs at (0, 451.3, -7.1): Sprinkle Square, the arch;
##   - the shop at campaign.HUB_POS (-142, 437.5, 5): The Sweet Spot;
##   - a deck under the "sky_city" relay ray at (-160, 435..530, -100):
##     Peppermint Point, beside the candy-cane mast.
##
## Subsystems (plain nodes, ticked from here while the drone is near):
##   candy_folk.gd   the Glonk researchers and their five research jobs
##   candy_races.gd  the rival candy drones and the gumdrop-hoop races
##   candy_eggs.gd   the Easter eggs
##   candy_toys.gd   the toys and everything that reacts in the houses
##   candy_finds.gd  the hundred-odd one-off finds (toys, hidden places,
##                   odd Glonks, hard ones, sets), built by finds_*.gd
## Save state: drone.inventory["candy_city"] (see st()).
##
## The way back down: the arch on Sprinkle Square. This script watches the
## whole opening of the arch itself (_check_portal): the old Area3D that
## rides along with a cabin (tp_city.gd TP4) is a 2 x 2.7 m window 4 m above
## the deck, 18 cm thick, and only exists while a cabin is loaded.

const D = preload("res://features/candy_city/candy_data.gd")
const Builder = preload("res://features/candy_city/candy_build.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const Folk = preload("res://features/candy_city/candy_folk.gd")
const Races = preload("res://features/candy_city/candy_races.gd")
const Eggs = preload("res://features/candy_city/candy_eggs.gd")
const Toys = preload("res://features/candy_city/candy_toys.gd")
const Shop = preload("res://features/candy_city/candy_shop.gd")
const HoopHud = preload("res://features/hoops/hoop_hud.gd")
const Sfx = preload("res://features/wanted/sfx.gd")

const CENTRE := Vector3(-60, 0, -20)
const ACTIVE_RANGE := 420.0
const GEYSER_ON := 6.0
const GEYSER_OFF := 3.5
const GEYSER_TOP := 54.0
const GEYSER_SPEED := 21.0

var drone: Node = null
var world: Node = null
var islands := {}
var built := false
var active := false
var folk = null
var races = null
var eggs = null
var toys = null
var finds = null
var hud = null

var _steps: Array = []
var _builder = null
var _fallback := {}
var _save_t := 0.0
var _active_t := 0.0
var _last_pos := Vector3.ZERO
var _last_vel := Vector3.ZERO
var _cabins: Node = null
var _flow_mat: ShaderMaterial = null
var _sprinkles: GPUParticles3D = null
var _weather_t := 20.0
var _weather := 0.0           # sprinkle intensity now
var _weather_goal := 0.35
var _geyser: GPUParticles3D = null
var _geyser_t := 0.0
var geyser_on := false

## Stats (tests).
var stat_build_usec := 0
var stat_max_step_usec := 0
var stat_max_step := ""
var stat_prizes := 0
var stat_houses: Array = []     # {key, theme, isl, rooms: [{key, c, openings: [{p, out, brk, i, kind}]}]}
var stat_returns := 0
var stat_steps: Array = []      # [step name, usec] for every build step run
## Tests: true / false overrides the clock (is_night()).
var force_night = null


func _ready() -> void:
	add_to_group("candy_city")   # features/journal: the research jobs
	drone = _find_drone()
	world = drone.get_parent() if drone else null
	toys = Toys.new()
	toys.name = "toys"
	toys.city = self
	add_child(toys)
	_builder = Builder.new(self)
	_steps = _builder.steps()


func _find_drone():
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n.find_child("drone") if n else null


# --- Save state ---------------------------------------------------------------------

## {"prizes": {id: 1}, "eggs": {id: 1}, "jobs": {id: 1}, "races": {id: best
## seconds}, "jaw": hits, "smash": count}. Lives in the save file.
func st() -> Dictionary:
	var s = _fallback
	if drone != null and drone.get("inventory") is Dictionary and not drone.get("tutorial_mode"):
		if not (drone.inventory.get("candy_city") is Dictionary):
			drone.inventory["candy_city"] = {}
		s = drone.inventory["candy_city"]
	for k in ["prizes", "eggs", "jobs", "races"]:
		if not (s.get(k) is Dictionary):
			s[k] = {}
	return s


func save_soon() -> void:
	_save_t = 2.5


func toast(text: String) -> void:
	if world and world.has_method("message"):
		world.message(text)


func pay(n: int) -> void:
	if n <= 0 or drone == null or not (drone.get("inventory") is Dictionary):
		return
	drone.inventory["crystals"] = int(drone.inventory.get("crystals", 0)) + n
	save_soon()


func prompt(source: String, text: String, progress := -1.0) -> void:
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui:
		ui.set_prompt(source, text, progress)


func interact_pressed() -> bool:
	return Input.is_action_just_pressed("interact") and drone != null and not drone.dead and not drone.is_paused()


## Night on the valley's clock (world.gd friendly_time): 8.30 pm to 5.30 am.
func is_night() -> bool:
	if force_night != null:
		return bool(force_night)
	var h = world.get("friendly_time") if world != null else null
	if h == null:
		return false
	h = float(h)
	if not world.get("friendly_time_am"):
		h += 12.0
	if h >= 24.0:
		h -= 24.0
	return h >= 20.5 or h < 5.5


## Wearing the Sugar-Coat Cloak (cloak_fx.gd)?
func cloaked() -> bool:
	return drone != null and bool(drone.get_meta("ufo_cloak", false))


## The drone in city space.
func dpos() -> Vector3:
	return drone.global_position - global_position


func to_world(p: Vector3) -> Vector3:
	return p + global_position


func rival_pads() -> Array:
	var c: Vector3 = D.ISLANDS.speedway[0]
	return [c + Vector3(-3, 0, -5), c + Vector3(2, 0, -8), c + Vector3(7, 0, -4), c + Vector3(8, 0, 3)]


# --- Breakables ---------------------------------------------------------------------

static func prize_value(id: int) -> int:
	return 25 if id >= 9000 else 4 + (id * 7) % 9


## candy_breakables.gd: a prop broke.
func on_candy_break(_set, _i: int, it: Dictionary, wpos: Vector3, _bump: bool) -> void:
	get_tree().call_group("achievements", "add_stat", "CANDY_BROKEN", 1)
	if int(it.prize) >= 0:
		var key = str(int(it.prize))
		var s = st()
		if not s.prizes.has(key):
			s.prizes[key] = 1
			stat_prizes += 1
			if world and world.has_method("add_crystal_to_world"):
				world.add_crystal_to_world(prize_value(int(it.prize)), wpos + Vector3(0, 0.35, 0))
			save_soon()
	if folk:
		folk.on_break(it)
	if eggs:
		eggs.on_break(it, wpos)
	toys.on_break(it, wpos)


func broken_total() -> int:
	var n = 0
	for id in islands:
		n += islands[id].brk.broken_count()
	return n


# --- Frame --------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _steps.is_empty():
		var t0 = Time.get_ticks_usec()
		var step_name = str(_steps[0].get_method())
		var more = _steps[0].call()
		if not (more is bool and more):
			_steps.pop_front()
		var took = Time.get_ticks_usec() - t0
		stat_build_usec += took
		if _builder.phase != "":
			step_name += ":" + _builder.phase
			_builder.phase = ""
		stat_steps.append([step_name, took])
		if took > stat_max_step_usec:
			stat_max_step_usec = took
			stat_max_step = step_name
		if _steps.is_empty():
			_finish_build()
		return
	if drone == null:
		return
	if _save_t > 0.0:
		_save_t -= delta
		if _save_t <= 0.0 and drone.has_method("save_game") and not drone.get("tutorial_mode"):
			drone.save_game()
	_active_t -= delta
	if _active_t <= 0.0:
		_active_t = 0.5
		var now = dpos().distance_to(CENTRE) < ACTIVE_RANGE
		if now != active:
			active = now
			_sprinkles.emitting = now
			_geyser.emitting = false
			if not now:
				folk.sleep()
				races.sleep()
				hud.hide_run()
				hud.clear_marker()
	if not active:
		return
	_update_weather(delta)
	_update_geyser(delta)
	races.tick(delta)
	folk.tick(delta)
	eggs.tick(delta)
	toys.tick(delta)


func _physics_process(delta: float) -> void:
	if not active or drone == null:
		return
	var p = drone.global_position
	var v: Vector3 = drone.linear_velocity
	var speed = v.length()
	if _check_portal(_last_pos - global_position, p - global_position):
		_last_pos = drone.global_position
		_last_vel = Vector3.ZERO
		return
	# What it hits, it hits at the speed it arrived with: a solid door or
	# pane has already stopped the drone by the time we look.
	var bv = v
	var bspeed = speed
	if _last_vel.length() > speed:
		bv = _last_vel
		bspeed = _last_vel.length()
	if bspeed > 0.4:
		for id in islands:
			islands[id].brk.bump(p, bv, bspeed)
			if bspeed > 9.0:
				islands[id].brk.bump((p + _last_pos) * 0.5, bv, bspeed)
	races.physics_tick(_last_pos - global_position, p - global_position)
	folk.physics_tick(_last_pos - global_position, p - global_position)
	toys.physics_tick(_last_pos - global_position, p - global_position, delta)
	_last_pos = p
	_last_vel = v
	# The soda geyser: a column of fizz that throws the drone at the clouds.
	if geyser_on and not drone.dead:
		var g = to_world(D.GEYSER_POS)
		var dy = p.y - g.y
		var flat = Vector2(p.x - g.x, p.z - g.z)
		if dy > 6.0 and dy < GEYSER_TOP and flat.length() < 2.0:
			v.y = move_toward(v.y, GEYSER_SPEED, 80.0 * delta)
			# ... and holds it in the jet against the wind.
			var k = 1.0 - exp(-8.0 * delta)
			v.x = lerpf(v.x, -flat.x * 3.0, k)
			v.z = lerpf(v.z, -flat.y * 3.0, k)
			drone.linear_velocity = v


# --- The way back down ------------------------------------------------------------------

## True (and the drone is gone) if the flight from p0 to p1 (city space)
## went through the arch on Sprinkle Square, in either direction.
func _check_portal(p0: Vector3, p1: Vector3) -> bool:
	var pz: float = D.PORTAL_POS.z
	var s0 = p0.z - pz
	var s1 = p1.z - pz
	if s0 * s1 > 0.0 or s0 == s1 or p0.distance_to(p1) > 6.0 or drone.dead or float(drone.get("tp_cooldown")) > 0.0:
		return false
	var hit = p0.lerp(p1, s0 / (s0 - s1))
	var deck: float = D.ISLANDS.plaza[0].y
	var spring: float = D.PORTAL_POS.y + 1.2      # where the arch starts to curve
	var inside = absf(hit.x) < 1.5 and hit.y > deck and hit.y <= spring
	if hit.y > spring:
		inside = Vector2(hit.x, hit.y - spring).length() < 1.3
	if not inside:
		return false
	return_home()
	return true


## Back down to the cabin the drone came up from (features/cabins: the one
## whose portal it used), else the cabin nearest the landing pad, else the
## landing pad. The same instant hop the cabin portals make.
func return_home() -> void:
	drone.set("tp_cooldown", 1)
	stat_returns += 1
	if _cabins == null and world != null:
		_cabins = world.find_child("cabins", true, false)
	if _cabins != null and _cabins.has_method("return_from_city") and _cabins.return_from_city():
		return
	var spawn = world.get("spawn") if world != null else null
	if spawn is Node3D:
		drone.global_position = spawn.global_position + Vector3(0, 1.0, 0)
		drone.linear_velocity = Vector3.ZERO
		drone.angular_velocity = Vector3.ZERO
		drone.reset_physics_interpolation()
		toast("No cabin in range: the portal sets you down at the landing pad.")


func _finish_build() -> void:
	finds = _builder.finds
	_builder = null
	built = true
	hud = HoopHud.new()
	hud.name = "candy_hud"
	add_child(hud)
	_build_shop()
	_build_weather()
	_build_geyser()
	eggs = Eggs.new()
	eggs.name = "eggs"
	eggs.city = self
	add_child(eggs)
	races = Races.new()
	races.name = "races"
	races.city = self
	add_child(races)
	folk = Folk.new()
	folk.name = "folk"
	folk.city = self
	add_child(folk)
	if drone:
		_last_pos = drone.global_position


func _build_shop() -> void:
	var shop = Node3D.new()
	shop.set_script(Shop)
	shop.name = "shop_ui"
	shop.position = D.SHOP_POS
	var items = Node3D.new()
	items.name = "items"
	shop.add_child(items)
	for n in D.SHOP_ITEMS:
		var it = Node3D.new()
		it.name = n
		items.add_child(it)
	var sell = AudioStreamPlayer.new()
	sell.name = "sell"
	sell.stream = load("res://import/CC 0 BY wobbleboxx/Rise04.wav")
	shop.add_child(sell)
	add_child(shop)
	var bank = Node3D.new()
	bank.set_script(load("res://bank_ui.gd"))
	bank.name = "bank_ui"
	bank.position = D.ISLANDS.market[0] + Vector3(13, 0.4, -14)
	var bitems = Node3D.new()
	bitems.name = "items"
	bank.add_child(bitems)
	var dep = Node3D.new()
	dep.name = "deposit"
	bitems.add_child(dep)
	var bsell = AudioStreamPlayer.new()
	bsell.name = "sell"
	bsell.stream = sell.stream
	bank.add_child(bsell)
	add_child(bank)


# --- Chocolate (river, falls, fountain) -----------------------------------------------

func flow_material() -> ShaderMaterial:
	if _flow_mat == null:
		var sh = Shader.new()
		sh.code = """shader_type spatial;
render_mode cull_disabled;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 uv = UV; uv.y -= TIME * 0.35;
	float n = noise(uv * vec2(9.0, 2.0)) * 0.6 + noise(uv * vec2(23.0, 5.0) + 7.0) * 0.4;
	ALBEDO = mix(vec3(0.20, 0.10, 0.05), vec3(0.52, 0.29, 0.15), smoothstep(0.3, 0.8, n));
	ROUGHNESS = 0.12;
	SPECULAR = 0.8;
}"""
		_flow_mat = ShaderMaterial.new()
		_flow_mat.shader = sh
	return _flow_mat


func _flow_node(parent: Node3D, mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = flow_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 900.0
	parent.add_child(mi)
	return mi


## A strip of flowing chocolate through `pts` (v runs along the flow).
func flow_ribbon(parent: Node3D, pts: Array, width: float, falling: bool) -> void:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var along = 0.0
	var fixed_side = Vector3.ZERO
	if falling:
		var o: Vector3 = pts[pts.size() - 1] - pts[0]
		fixed_side = Vector3(o.x, 0, o.z).normalized().cross(Vector3.UP)
	for i in pts.size():
		var p: Vector3 = pts[i]
		var d: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side = fixed_side if falling else d.cross(Vector3.UP).normalized()
		if i > 0:
			along += p.distance_to(pts[i - 1])
		for s in [-0.5, 0.5]:
			st.set_normal(side.cross(d).normalized())
			st.set_uv(Vector2(s + 0.5, along / 8.0))
			st.add_vertex(p + side * (s * width))
	_flow_node(parent, st.commit(), Vector3.ZERO)


## A falling curtain: an open cylinder of flowing chocolate.
func flow_cylinder(parent: Node3D, base: Vector3, r: float, h: float) -> void:
	var c = CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 24
	c.rings = 0
	c.cap_top = false
	c.cap_bottom = false
	_flow_node(parent, c, base + Vector3(0, h * 0.5, 0))


func flow_disc(parent: Node3D, at: Vector3, r: float) -> void:
	var c = CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = 0.02
	c.radial_segments = 24
	c.rings = 0
	_flow_node(parent, c, at)


# --- Sprinkle weather ---------------------------------------------------------------

func _build_weather() -> void:
	_sprinkles = GPUParticles3D.new()
	_sprinkles.name = "sprinkles"
	_sprinkles.amount = 800
	_sprinkles.lifetime = 7.0
	_sprinkles.preprocess = 5.0
	_sprinkles.local_coords = false
	_sprinkles.emitting = false
	_sprinkles.visibility_aabb = AABB(Vector3(-45, -45, -45), Vector3(90, 90, 90))
	_sprinkles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(32, 1, 32)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 14.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 5.5
	pm.gravity = Vector3(0, -0.4, 0)
	pm.particle_flag_align_y = true
	pm.scale_min = 0.7
	pm.scale_max = 1.6
	var g = Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	var offs = PackedFloat32Array()
	var cols = PackedColorArray()
	var rainbow = Builder.BRIGHTS
	for i in rainbow.size():
		offs.append(float(i) / rainbow.size())
		cols.append(rainbow[i])
	g.offsets = offs
	g.colors = cols
	var gt = GradientTexture1D.new()
	gt.gradient = g
	pm.color_initial_ramp = gt
	_sprinkles.process_material = pm
	var cap = CapsuleMesh.new()
	cap.radius = 0.03
	cap.height = 0.2
	cap.radial_segments = 5
	cap.rings = 1
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.3
	m.emission_enabled = true
	m.emission = Color(0.25, 0.25, 0.25)
	cap.material = m
	_sprinkles.draw_pass_1 = cap
	add_child(_sprinkles)


## Sprinkle showers come and go; the button on the square starts a storm.
func sprinkle_storm(seconds: float) -> void:
	_weather_goal = 1.0
	_weather_t = seconds


func _update_weather(delta: float) -> void:
	_weather_t -= delta
	if _weather_t <= 0.0:
		var roll = randf()
		_weather_goal = 0.0 if roll < 0.3 else (0.3 if roll < 0.75 else 1.0)
		_weather_t = randf_range(35.0, 80.0)
	_weather = move_toward(_weather, _weather_goal, delta * 0.25)
	_sprinkles.amount_ratio = maxf(_weather, 0.02)
	var v: Vector3 = drone.linear_velocity
	_sprinkles.global_position = drone.global_position + Vector3(v.x, 0, v.z) * 1.5 + Vector3(0, 16, 0)


func weather_name() -> String:
	return "clear" if _weather < 0.1 else ("sprinkle drizzle" if _weather < 0.6 else "heavy sprinkles")


# --- Soda geyser ---------------------------------------------------------------------

func _build_geyser() -> void:
	_geyser = GPUParticles3D.new()
	_geyser.name = "geyser"
	_geyser.amount = 260
	_geyser.lifetime = 2.6
	_geyser.local_coords = false
	_geyser.emitting = false
	_geyser.position = D.GEYSER_POS + Vector3(0, 6.9, 0)
	_geyser.visibility_aabb = AABB(Vector3(-8, -4, -8), Vector3(16, 64, 16))
	_geyser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm = ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 3.5
	pm.initial_velocity_min = 19.0
	pm.initial_velocity_max = 24.0
	pm.gravity = Vector3(0, -3.0, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	pm.color = Color(0.92, 1.0, 0.95, 0.8)
	_geyser.process_material = pm
	var s = SphereMesh.new()
	s.radius = 0.2
	s.height = 0.4
	s.radial_segments = 6
	s.rings = 3
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.9, 1.0, 0.95, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.1
	m.emission_enabled = true
	m.emission = Color(0.4, 0.5, 0.45)
	s.material = m
	_geyser.draw_pass_1 = s
	add_child(_geyser)


func _update_geyser(delta: float) -> void:
	_geyser_t -= delta
	if _geyser_t <= 0.0:
		geyser_on = not geyser_on
		_geyser_t = GEYSER_ON if geyser_on else GEYSER_OFF
		_geyser.emitting = geyser_on
		if geyser_on and dpos().distance_to(D.GEYSER_POS) < 60.0:
			Sfx.play3d(self, "pop", to_world(D.GEYSER_POS + Vector3(0, 7, 0)), 2.0, 0.5, 90.0)
