extends RefCounted
## The one look for every hoop, gate and ring course in the game, so they all
## read the same at a glance (playtest: the motor test flight's rings were
## coloured differently from the hoop trails):
##   start  the green ring a run begins at (before it starts)
##   next   the hoop to fly through now: gold, bright, gently pulsing
##   after  the one after it: orange, half see-through
##   idle   the rest still to come: pale and faint
##   done   passed: hidden
##
## Users: hoop trails (trail.gd), region runs, missions races, hive runs,
## POI / town time trials, candy-city races, Jinx's gates, side-story gate
## steps (Gus's motor test, Coach Ray) and flight training.
##
##   HoopLook.kind(i, next)          "done" / "next" / "after" / "idle"
##   HoopLook.mat(kind)              shared unshaded ShaderMaterial for a ring mesh
##   HoopLook.paint(meshes, next)    a course flown in order: hide the passed
##                                   ones, colour the rest (a mesh may be a
##                                   MeshInstance3D or a Node3D holding one)
##   HoopLook.paint_idle(meshes)     before the run: green first ring, rest idle
##   HoopLook.color(kind)            the colour (alpha = opacity), for
##                                   vertex-coloured MultiMeshes
##   HoopLook.paint_std(m, kind)     the same look on a StandardMaterial3D

const HoopShader = preload("res://features/hoops/hoop.gdshader")

## kind -> [colour, opacity, energy, pulse]
const LOOKS := {
	"start": [Color(0.25, 1.0, 0.55), 1.0, 2.6, 0.35],
	"next": [Color(1.0, 0.85, 0.1), 1.0, 3.0, 0.25],
	"after": [Color(1.0, 0.45, 0.1), 0.6, 1.1, 0.0],
	"idle": [Color(0.75, 0.9, 1.0), 0.32, 0.6, 0.0],
}

static var _mats := {}


static func kind(i: int, next: int) -> String:
	if i < next:
		return "done"
	if i == next:
		return "next"
	if i == next + 1:
		return "after"
	return "idle"


static func mat(k: String) -> ShaderMaterial:
	if not _mats.has(k):
		var l = LOOKS.get(k, LOOKS.idle)
		var m = ShaderMaterial.new()
		m.shader = HoopShader
		var c: Color = l[0]
		m.set_shader_parameter("color", Color(c.r, c.g, c.b, l[1]))
		m.set_shader_parameter("energy", l[2])
		m.set_shader_parameter("pulse", l[3])
		_mats[k] = m
	return _mats[k]


static func color(k: String) -> Color:
	if k == "done":
		return Color(1, 1, 1, 0)
	var l = LOOKS.get(k, LOOKS.idle)
	var c: Color = l[0]
	return Color(c.r, c.g, c.b, l[1])


## One ring: its mesh gets the look (and is hidden when "done").
static func paint_one(node: Node, k: String) -> void:
	var mi = _mesh_of(node)
	if mi == null:
		return
	if node is Node3D:
		node.visible = k != "done"
	if k != "done":
		mi.material_override = mat(k)


static func paint(meshes: Array, next: int) -> void:
	for i in meshes.size():
		paint_one(meshes[i], kind(i, next))


static func paint_idle(meshes: Array) -> void:
	for i in meshes.size():
		paint_one(meshes[i], "start" if i == 0 else "idle")


## For a ring that keeps its own StandardMaterial3D (lit, emissive).
static func paint_std(m: StandardMaterial3D, k: String) -> void:
	var l = LOOKS.get(k, LOOKS.idle)
	var c: Color = l[0]
	m.albedo_color = Color(c.r, c.g, c.b, l[1])
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = float(l[2])
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if float(l[1]) < 0.999 else BaseMaterial3D.TRANSPARENCY_DISABLED


static func _mesh_of(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node
	if node == null:
		return null
	var t = node.get_node_or_null("torus")
	if t is MeshInstance3D:
		return t
	for c in node.get_children():
		if c is MeshInstance3D:
			return c
	return null
