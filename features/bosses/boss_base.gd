extends Node3D
## What every boss fight in features/bosses shares: the clock, the lose
## conditions (drone destroyed, pilot left the arena), the numbers the HUD
## reads, and the box-and-cylinder builders the bosses are made of.
##
## bosses.gd spawns one of these when the pilot reaches an arena, calls
## begin(), and listens for win() / fail(). A fight keeps nothing after it is
## freed: all lasting state is saved by bosses.gd.

const Hit = preload("res://features/bosses/boss_hit.gd")
const Sfx = preload("res://features/wanted/sfx.gd")
const Cell = preload("res://features/boss/energy_cell.gd")

var mgr: Node = null
var drone: RigidBody3D = null
var _own_rids: Array[RID] = []
var world: Node = null
var id := ""
var stage := ""               # the rival's three meetings: race / duel / final
var rematch := false
var origin := Vector3.ZERO    # the arena's centre
var leash := 170.0            # further from `origin` than this: the fight is off

## Read by the HUD.
var phase := 1
var phases := 3
var title := ""
var hint := ""                # what to do now
var call := ""                # the attack call-out (telegraph)
var bar_label := ""
var progress := 1.0           # the bar: 1 full .. 0 beaten
var clock := ""               # race clock

var time := 0.0
var over := false
var hurts := 0                # times hurt_drone() landed (features/achievements: a flawless win)
var _projectiles: Array = []
## Jinx's race, duel and final hold the weather fair (features/weather).
var calm_weather := false


func begin() -> void:
	pass


func tick(_delta: float) -> void:
	pass


## Where the pointer leads during the fight.
func target() -> Vector3:
	return global_position


func _calm(on: bool) -> void:
	var wx = get_tree().get_first_node_in_group("weather") if is_inside_tree() else null
	if wx != null and wx.has_method("hold_calm"):
		wx.hold_calm("boss_%d" % get_instance_id(), on)


func _exit_tree() -> void:
	if calm_weather:
		_calm(false)


func _physics_process(delta: float) -> void:
	if over or drone == null or not is_instance_valid(drone):
		return
	time += delta
	if drone.dead:
		fail("destroyed")
		return
	if drone.global_position.distance_to(origin) > leash:
		fail("left")
		return
	tick(delta)
	_tick_projectiles(delta)


func win() -> void:
	if over:
		return
	over = true
	mgr.boss_won(self)


func fail(reason: String) -> void:
	if over:
		return
	over = true
	mgr.boss_failed(self, reason)


func set_phase(p: int, banner_text := "") -> void:
	phase = p
	if banner_text != "":
		mgr.banner("%s  ·  PHASE %d/%d" % [title.to_upper(), p, phases], banner_text)
	Sfx.play2d(self, "beep", -8.0, 0.7)


# --- The drone ----------------------------------------------------------------------

func dpos() -> Vector3:
	return drone.global_position


## Nobody gets hurt in this game, the whoop included: a hit costs power and a
## shove. An empty cell is how a fight is lost.
func hurt_drone(power: float, shove := Vector3.ZERO, text := "") -> void:
	if drone.dead:
		return
	hurts += 1
	drone.draw_power(power)
	if shove != Vector3.ZERO:
		drone.linear_velocity = shove
		drone.set("last_velocity", shove)       # a shove, not a crash
	drone.set("shake", 0.3)
	Sfx.play2d(self, "tonk", -5.0, 0.8)
	if text != "":
		mgr.toast(text, 2.0)


func drop_cell(at: Vector3, power := 25.0) -> void:
	var c = Node3D.new()
	c.set_script(Cell)
	c.drone = drone
	c.power = power
	mgr.add_child(c)
	c.global_position = at


func say(lines: Array) -> void:
	mgr.say(lines)


# --- Thrown things ------------------------------------------------------------------
# One cheap kind of projectile for every boss: a mesh that flies (optionally
# under gravity) and calls back when it reaches the drone or runs out.

func throw(mesh_node: Node3D, from: Vector3, velocity: Vector3, gravity: float, radius: float, life_s: float, on_hit: Callable, on_end = null) -> Dictionary:
	add_child(mesh_node)
	mesh_node.top_level = true
	mesh_node.global_position = from
	var p = {"n": mesh_node, "v": velocity, "g": gravity, "r": radius, "t": life_s, "hit": on_hit, "end": on_end, "floor": -INF}
	_projectiles.append(p)
	return p


func _tick_projectiles(delta: float) -> void:
	var i = _projectiles.size() - 1
	while i >= 0:
		var p = _projectiles[i]
		var n: Node3D = p.n
		p.v.y -= p.g * delta
		var was: Vector3 = n.global_position
		n.global_position += p.v * delta
		p.t -= delta
		var gone = false
		# Walls, roofs and ground stop it: cover is cover.
		var wall = _solid_between(was, n.global_position)
		if not wall.is_empty():
			n.global_position = wall.position
			burst(wall.position, Color(0.9, 0.9, 0.85), 6, 2.5)
			if p.end is Callable:
				p.end.call(wall.position)
			gone = true
		elif n.global_position.distance_to(dpos()) < p.r and sees_drone(n.global_position):
			p.hit.call(n.global_position)
			gone = true
		elif p.t <= 0.0 or n.global_position.y < p.floor:
			if p.end is Callable:
				p.end.call(n.global_position)
			gone = true
		if gone:
			n.queue_free()
			_projectiles.remove_at(i)
		i -= 1


## The first solid thing (world layer: terrain, buildings, props) between two
## points, or {}. The drone itself and gun-only hitboxes do not count.
func _solid_between(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree() or from.distance_squared_to(to) < 0.0001:
		return {}
	var q = PhysicsRayQueryParameters3D.create(from, to, 1)
	q.collide_with_areas = false
	var ex: Array[RID] = _own_rids.duplicate()
	if drone != null and is_instance_valid(drone):
		ex.append(drone.get_rid())
	var space = get_world_3d().direct_space_state
	for attempt in 4:
		q.exclude = ex
		var hit = space.intersect_ray(q)
		if hit.is_empty():
			return {}
		# The boss's own body is not cover (a net must get out from under
		# the helicopter that fired it).
		var c = hit.collider
		if c is Node and (c == self or is_ancestor_of(c)):
			_own_rids.append(hit.rid)
			ex.append(hit.rid)
			continue
		return hit
	return {}


## True if nothing solid stands between `from` and the drone: an attack that
## reaches through a wall or a roof is no attack at all.
func sees_drone(from: Vector3) -> bool:
	return _solid_between(from, dpos()).is_empty()


func ground_y(x: float, z: float, fallback: float) -> float:
	return mgr.ground_y(x, z, fallback)


# --- Builders -----------------------------------------------------------------------

static func mat(c: Color, emit := 0.0, metal := 0.0, alpha := 1.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, alpha)
	m.metallic = metal
	m.roughness = 0.3 if metal > 0.0 else 0.75
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emit
	return m


static func add(parent: Node3D, m: Mesh, pos: Vector3, material: Material, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	mi.material_override = material
	parent.add_child(mi)
	return mi


static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b = BoxMesh.new()
	b.size = size
	return add(parent, b, pos, material, rot)


static func cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, material: Material, rot := Vector3.ZERO, segs := 16) -> MeshInstance3D:
	var c = CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return add(parent, c, pos, material, rot)


static func ball(parent: Node3D, r: float, pos: Vector3, material: Material, scl := Vector3.ONE, segs := 14) -> MeshInstance3D:
	var s = SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = segs
	s.rings = maxi(segs / 2, 4)
	return add(parent, s, pos, material, Vector3.ZERO, scl)


static func torus(parent: Node3D, r_in: float, r_out: float, pos: Vector3, material: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var t = TorusMesh.new()
	t.inner_radius = r_in
	t.outer_radius = r_out
	t.rings = 24
	t.ring_segments = 8
	return add(parent, t, pos, material, rot)


static func sign3d(parent: Node3D, text: String, pos: Vector3, px: float, col: Color, billboard := false) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.pixel_size = px
	l.font_size = 64
	l.outline_size = 14
	l.modulate = col
	l.position = pos
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	parent.add_child(l)
	return l


static func sphere_shape(r: float) -> SphereShape3D:
	var s = SphereShape3D.new()
	s.radius = r
	return s


static func box_shape(size: Vector3) -> BoxShape3D:
	var s = BoxShape3D.new()
	s.size = size
	return s


func burst(at: Vector3, col: Color, amount := 24, speed := 6.0) -> void:
	var p = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.9
	p.spread = 180.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -6.0, 0)
	var m = SphereMesh.new()
	m.radius = 0.09
	m.height = 0.18
	m.radial_segments = 6
	m.rings = 3
	m.material = mat(col, 2.0)
	p.mesh = m
	mgr.add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
