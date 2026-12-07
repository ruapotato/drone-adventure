extends Node3D
## The Sugar-Coat Cloak (part "cloak_sugar", sold by the Sky City candy shop).
##
## Public contract, read by mini_ufo.gd, ufo.gd and spawner.gd:
##     drone.get_meta("ufo_cloak", false)   -> true: UFOs cannot target it
## features/parts/loadout.gd calls CloakFx.sync(drone, fitted) on every
## apply(). This node (a child of the drone, "cloak_fx") draws a faint sugar
## shimmer round the drone while the cloak is on, and drops the flag for
## REVEAL_TIME seconds whenever a weapon is fired. The battery cost is the
## part's "draw" factor (parts_data.gd), so the shop shows it honestly.

const META := "ufo_cloak"
const REVEAL_TIME := 4.0
const SELF_PATH := "res://features/candy_city/cloak_fx.gd"

var drone: Node = null
var fitted := false
var revealed := 0.0
var shell: MeshInstance3D
var mat: ShaderMaterial


static func sync(p_drone: Node, on: bool) -> void:
	var fx = p_drone.get_node_or_null("cloak_fx")
	if fx == null:
		if not on:
			p_drone.set_meta(META, false)
			return
		fx = Node3D.new()
		fx.set_script(load(SELF_PATH))
		fx.name = "cloak_fx"
		fx.drone = p_drone
		p_drone.add_child(fx)
	fx.set_fitted(on)


## True while UFOs cannot see this drone.
static func active(p_drone: Node) -> bool:
	return p_drone != null and bool(p_drone.get_meta(META, false))


func _ready() -> void:
	shell = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.085
	s.height = 0.11
	s.radial_segments = 16
	s.rings = 8
	shell.mesh = s
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mat = ShaderMaterial.new()
	var sh = Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
uniform float strength = 1.0;
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec3 cell = floor(vec3(UV * vec2(46.0, 23.0), floor(TIME * 7.0)));
	float sparkle = step(0.93, hash(cell));
	vec3 hue = 0.5 + 0.5 * cos(6.2831 * (UV.x * 2.0 + TIME * 0.25 + vec3(0.0, 0.33, 0.67)));
	ALBEDO = (hue * rim * 0.55 + vec3(sparkle) * 0.9) * strength;
}"""
	mat.shader = sh
	shell.material_override = mat
	add_child(shell)
	_show()


func set_fitted(on: bool) -> void:
	fitted = on
	revealed = 0.0
	_show()


func _show() -> void:
	var on = fitted and revealed <= 0.0
	if drone:
		drone.set_meta(META, on)
	if shell:
		shell.visible = fitted
		mat.set_shader_parameter("strength", 1.0 if on else 0.15)
	set_process(fitted)


func _process(delta: float) -> void:
	if Input.is_action_pressed("fire") and not (drone.has_method("is_paused") and drone.is_paused()):
		if revealed <= 0.0:
			revealed = REVEAL_TIME
			_show()
		revealed = REVEAL_TIME
	elif revealed > 0.0:
		revealed -= delta
		if revealed <= 0.0:
			_show()
