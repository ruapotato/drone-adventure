extends Node3D
## Base for every exploration spot (landmarks and stand-alone secret caches).
##
## The node sits at its anchor X/Z in exploration.tscn. At runtime the
## exploration root works out a height for it (from the terrain generator, so
## far landmarks appear immediately without waiting for terrain collision),
## then _build() makes the geometry. When the player comes close, a physics ray
## confirms the ground height once (the terrain may have been blasted), and
## per-landmark extras (like carving the cave shaft) run from tick_near().

const MeshKit = preload("res://features/exploration/mesh_kit.gd")
const CacheScript = preload("res://features/exploration/cache.gd")
const PartScript = preload("res://features/exploration/drone_part.gd")
const BeaconShader = preload("res://features/exploration/beacon.gdshader")
const GlowShader = preload("res://features/exploration/glow.gdshader")

@export var landmark_id := ""
@export var display_name := ""
@export_multiline var hint := ""
## Landmarks count towards discovery and get the compass. Secret spots don't.
@export var is_landmark := true
@export var discover_radius := 45.0
## surface: on top of the ground. cavern_floor: on the floor of the first
## cavern below the surface. fixed: at fallback_y. raycast: at fallback_y until
## a ray from ray_from_y down hits something (used on the sky city roof).
@export_enum("surface", "cavern_floor", "fixed", "raycast") var placement := "surface"
## Used if the terrain generator can't be read, and by "fixed"/"raycast".
@export var fallback_y := 0.0
## Bury the origin this far below the found ground so foundations sit in it.
@export var sink := 0.6
@export var ray_from_y := 0.0
@export var ray_to_y := 0.0
## Where the compass marker points, relative to the origin.
@export var marker_offset := Vector3(0, 10, 0)
## Distance at which tick_near() runs and the ground ray is tried.
@export var active_range := 220.0
## Remove generated grass/trees (VoxelInstancer) within this radius, so they
## don't grow through the structure. 0 = leave them.
@export var clear_radius := 0.0

var explorer = null          # exploration.gd root
var column := {}             # {top, gap, floor} from the generator, may be empty
var placed := false
var refined := false
var built := false
var body: StaticBody3D = null
var caches := []
var parts := []
var _ray_tries := 0
var _clear_countdown := 0


func get_marker_position() -> Vector3:
	return global_position + marker_offset


## Called by the root with the generator column (or {}).
func place(col: Dictionary) -> void:
	column = col
	var y = fallback_y
	match placement:
		"surface":
			if col.has("top"):
				y = col.top - sink
		"cavern_floor":
			if col.has("floor"):
				y = col.floor - sink
	global_position.y = y
	placed = true
	if not built:
		built = true
		body = StaticBody3D.new()
		body.name = "body"
		add_child(body)
		_build()
	visible = placement != "raycast"


## Virtual: make meshes, colliders, caches and parts in local space.
func _build() -> void:
	pass


## Called by the root every tick (0.25 s) while the drone is within
## active_range.
func near_tick(drone_pos: Vector3, space: PhysicsDirectSpaceState3D) -> void:
	if not refined:
		try_refine(space)
	if clear_radius > 0.0 and refined:
		_clear_countdown -= 1
		if _clear_countdown <= 0:
			# Instances respawn when their voxel blocks reload, so repeat
			# every couple of seconds while the player is around.
			_clear_countdown = 8
			_clear_vegetation()
	tick_near(drone_pos)


## Virtual: per-landmark extras while the drone is near.
func tick_near(_drone_pos: Vector3) -> void:
	pass


func _clear_vegetation() -> void:
	var w = explorer.world if explorer else null
	if w == null:
		return
	for path in ["VoxelLodTerrain/VoxelInstancer", "VoxelLodTerrain2/VoxelInstancer"]:
		var inst = w.get_node_or_null(path)
		if inst != null and inst.has_method("remove_instances_in_sphere"):
			inst.remove_instances_in_sphere(global_position, clear_radius)


## One physics ray straight down to confirm the ground. Returns true when done.
func try_refine(space: PhysicsDirectSpaceState3D) -> bool:
	if refined:
		return true
	var from: Vector3
	var to: Vector3
	match placement:
		"raycast":
			from = Vector3(global_position.x, ray_from_y, global_position.z)
			to = Vector3(global_position.x, ray_to_y, global_position.z)
		"cavern_floor":
			var y0 = global_position.y + sink
			from = Vector3(global_position.x, y0 + 8.0, global_position.z)
			to = Vector3(global_position.x, y0 - 25.0, global_position.z)
		"fixed":
			refined = true
			return true
		_:
			var y0 = global_position.y + sink
			from = Vector3(global_position.x, y0 + 40.0, global_position.z)
			to = Vector3(global_position.x, y0 - 40.0, global_position.z)
	var q = PhysicsRayQueryParameters3D.create(from, to)
	q.collide_with_areas = false
	q.exclude = _own_rids()
	var hit = space.intersect_ray(q)
	if hit.is_empty():
		return false
	var c = hit.collider
	var ok = c != null and (c.is_class("VoxelLodTerrain") or placement == "raycast")
	if placement == "raycast" and c is RigidBody3D:
		ok = false
	if not ok:
		_ray_tries += 1
		if _ray_tries > 40:
			refined = true   # keep the generator height
		return refined
	var new_y = hit.position.y - (0.0 if placement == "raycast" else sink)
	var diff = new_y - global_position.y
	if placement == "raycast" or (abs(diff) > 0.75 and abs(diff) < 20.0):
		global_position.y = new_y
	visible = true
	refined = true
	return true


func _own_rids() -> Array[RID]:
	var out: Array[RID] = []
	_collect_rids(self, out)
	if explorer and explorer.drone:
		out.append(explorer.drone.get_rid())
	return out


func _collect_rids(n: Node, out: Array[RID]) -> void:
	if n is CollisionObject3D:
		out.append(n.get_rid())
	for c in n.get_children():
		_collect_rids(c, out)


# --- Helpers for subclasses ---------------------------------------------------

func new_kit() -> MeshKit:
	var k = MeshKit.new()
	k.body = body
	return k


## Adds the merged landmark mesh. Big things stay visible to the horizon.
func add_mesh(kit: MeshKit, node_name := "mesh", vis_end := 3500.0, shadows := true) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = kit.commit()
	mi.visibility_range_end = vis_end
	mi.visibility_range_end_margin = vis_end * 0.05
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func add_beacon(pos: Vector3, color: Color, radius := 0.6, blink := 0.0, energy := 2.5, max_scale := 25.0, ref_distance := 45.0) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.name = "beacon"
	var s = SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 10
	s.rings = 5
	mi.mesh = s
	var m = ShaderMaterial.new()
	m.shader = BeaconShader
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("blink_speed", blink)
	m.set_shader_parameter("max_scale", max_scale)
	m.set_shader_parameter("ref_distance", ref_distance)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader grows the orb with distance, so give culling room.
	mi.extra_cull_margin = radius * max_scale
	mi.position = pos
	add_child(mi)
	return mi


func glow_material(color: Color, energy: float, spin := 0.0, fade_mode := 0, fade_length := 120.0, y_min := 0.0, y_max := 150.0) -> ShaderMaterial:
	var m = ShaderMaterial.new()
	m.shader = GlowShader
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("energy", energy)
	m.set_shader_parameter("spin_speed", spin)
	m.set_shader_parameter("fade_mode", fade_mode)
	m.set_shader_parameter("fade_length", fade_length)
	m.set_shader_parameter("y_min", y_min)
	m.set_shader_parameter("y_max", y_max)
	return m


## A short-range light that switches itself off with distance (no far cost).
func add_light(pos: Vector3, color: Color, energy := 2.0, light_range := 12.0, fade_at := 120.0) -> OmniLight3D:
	var l = OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = light_range
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = fade_at
	l.distance_fade_length = 30.0
	add_child(l)
	return l


func add_cache(cache_id: String, local_pos: Vector3, crystal_count: int, crystal_value: int, label := "") -> Node3D:
	var c = Area3D.new()
	c.set_script(CacheScript)
	c.cache_id = cache_id
	c.crystal_count = crystal_count
	c.crystal_value = crystal_value
	c.label_text = label
	c.explorer = explorer
	c.position = local_pos
	add_child(c)
	caches.append(c)
	return c


func add_part(part_id: String, local_pos: Vector3) -> Node3D:
	var p = Area3D.new()
	p.set_script(PartScript)
	p.part_id = part_id
	p.explorer = explorer
	p.position = local_pos
	add_child(p)
	parts.append(p)
	return p
