extends Node3D
## A regional hive outpost: three hive nodes (features/hive/hive_node.gd,
## reused as-is: this node plays the "hive" it reports to) grown around a
## small nest, and a warden (region_warden.gd) that stays shielded until all
## three nodes are dead. Each node drops NODE_REWARD crystals; the warden
## drops WARDEN_REWARD and installs the region's perk.

const RD = preload("res://features/regions/region_data.gd")
const HiveNode = preload("res://features/hive/hive_node.gd")
const HiveFx = preload("res://features/hive/hive_fx.gd")
const Warden = preload("res://features/regions/region_warden.gd")
const MiniUfo = preload("res://mini_ufo.tscn")
const TQ = preload("res://features/terrain/terrain_query.gd")

const ACTIVE_RANGE := 160.0
const MAX_MINIS := 3

var regions = null
var outpost_id := ""
var info := {}
var nodes := []
var warden = null
var _refined := false
var _active := false
var _minis := 0


func setup(owner_regions, id: String, data: Dictionary) -> void:
	regions = owner_regions
	outpost_id = id
	info = data
	name = id


func _ready() -> void:
	var color: Color = info.color
	var i = 0
	for nd in info.nodes:
		var p: Vector3 = nd.pos
		if is_nan(p.y):
			p.y = TQ.surface_height(p.x, p.z) + 2.0
		var nid = "%s_%d" % [outpost_id, i]
		var n = HiveNode.new()
		n.setup(self, nid, outpost_id, nd.dir, color, regions.node_dead(nid))
		add_child(n)
		n.global_position = p
		nodes.append({"node": n, "centre": p})
		i += 1
	var wp: Vector3 = info.warden
	if is_nan(wp.y):
		wp.y = TQ.surface_height(wp.x, wp.z) + 7.0
	warden = Warden.new()
	warden.setup(self, wp, color, regions.warden_dead(outpost_id))
	add_child(warden)
	_build_nest(color)
	set_active(false)


## Chitin blisters and glowing pods around the nest, plus a nest light.
func _build_nest(color: Color) -> void:
	var kit = SurfaceTool.new()
	kit.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow = SurfaceTool.new()
	glow.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(outpost_id)
	var centre = warden.home
	for nd in nodes:
		var c: Vector3 = nd.centre
		for k in 8:
			var off = Vector3(rng.randf_range(-3, 3), rng.randf_range(-2.5, 2.5), rng.randf_range(-3, 3))
			kit.append_from(HiveFx.blister_mesh(), 0, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(1.0, 2.2)), c + off - centre))
		for k in 4:
			var s = SphereMesh.new()
			s.radius = rng.randf_range(0.2, 0.4)
			s.height = s.radius * 2.6
			s.radial_segments = 8
			s.rings = 4
			glow.append_from(s, 0, Transform3D(Basis(), c - centre + Vector3(rng.randf_range(-3, 3), rng.randf_range(-2, 2), rng.randf_range(-3, 3))))
	var m = MeshInstance3D.new()
	m.mesh = kit.commit()
	m.material_override = HiveFx.chitin_mat()
	m.visibility_range_end = 220.0
	add_child(m)
	m.global_position = centre
	var g = MeshInstance3D.new()
	g.mesh = glow.commit()
	g.material_override = HiveFx.glow_mat(color, 3.0)
	g.visibility_range_end = 260.0
	add_child(g)
	g.global_position = centre
	var l = HiveFx.light(color, 1.8, 24.0, 160.0)
	add_child(l)
	l.global_position = centre


func set_active(on: bool) -> void:
	_active = on
	for nd in nodes:
		nd.node.set_active(on)
	warden.set_active(on)


func tick(dp: Vector3, space: PhysicsDirectSpaceState3D, drone) -> void:
	var near = dp.distance_to(warden.home) < ACTIVE_RANGE
	if near != _active:
		set_active(near)
	if not near:
		return
	warden.set_drone(drone)
	if not _refined:
		var done = true
		for nd in nodes:
			# Settle each node against its wall (the terrain collision must
			# exist first, so this runs while the drone is near).
			if not nd.node.refine(space, nd.centre, 14.0, [drone.get_rid()]):
				done = false
		_refined = done


func alive_nodes() -> int:
	var n = 0
	for nd in nodes:
		if not nd.node.dead:
			n += 1
	return n


# --- The "hive" interface hive_node.gd / the warden call ---------------------------

func on_node_hit(_n) -> void:
	pass


func on_node_destroyed(n) -> void:
	var out = -n.dir
	for i in RD.NODE_REWARD:
		var a = TAU * i / RD.NODE_REWARD
		var side = HiveFx.basis_up(out)
		regions.drop_crystal(RD.NODE_VALUE, n.global_position + out * 2.5 + (side.x * cos(a) + side.z * sin(a)) * 1.0)
	regions.node_destroyed(self, n.node_id, alive_nodes())
	if alive_nodes() == 0:
		warden.drop_shield_for_good()


func spawn_defender(pos: Vector3) -> void:
	if get_tree().get_nodes_in_group("mini_ufos").size() >= MAX_MINIS:
		return
	var m = MiniUfo.instantiate()
	m.name = "mini_ufo_%s_%d" % [outpost_id, _minis]
	_minis += 1
	m.set_deferred("global_position", pos)
	regions.world.add_child(m)


func banner(title: String, sub := "", _time := 5.0) -> void:
	regions.banner(title, sub)


func on_heart_state(_s: String) -> void:
	pass


func on_drone_hit() -> void:
	pass


func on_warden_defeated(w) -> void:
	for p in w.reward_positions():
		regions.drop_crystal(RD.WARDEN_VALUE, p)
	regions.warden_defeated(self)
