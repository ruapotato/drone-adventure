extends Node3D
## One valley event (see events.gd, the director). A subclass sets the
## texts and numbers in _init(), builds its props in setup() and decides the
## outcome in tick() by calling succeed() / fail().
##
## Life: "offered" (announced with a toast and a NEARBY marker; the clock is
## the director's OFFER_TIME) -> "active" once engaged() (by default: the
## drone comes within engage_radius of the marker; the event's own timer
## `duration` starts) -> "done" with result success / fail / timeout /
## expired / cancel. Only success pays, once, through the director.

const TQ = preload("res://features/terrain/terrain_query.gd")
const PersonScene = preload("res://features/people/person.tscn")

var director: Node = null
var replay: Node = null
var world: Node = null
var drone: Node3D = null

var id := ""
var title := "Valley event"
var announce := ""             # the toast when it is offered
var detail := ""               # what to do (the goal card)
var label := ""                # the marker's label
var win_text := "Done!"
var duration := 180.0          # seconds once active
var base_pay := 50
var engage_radius := 30.0
var state := "offered"
var result := ""
var time_left := 0.0
var marker = null              # Vector3 or Node3D: where the HUD points
var progress := ""             # short progress text for the card
var rng := RandomNumberGenerator.new()


## Build the props. Return false if there is no good place for it right now.
func setup() -> bool:
	return true


func engaged() -> bool:
	return dist_to(marker_pos()) < engage_radius


## Called once when the event becomes active.
func begin() -> void:
	pass


## Called every frame while active.
func tick(_delta: float) -> void:
	pass


## The timer ran out. Default: a fail.
func timeout() -> void:
	director.finish("timeout", "Time's up.")


## Called once at the end, whatever the result (undo weather, free actors).
func cleanup() -> void:
	pass


func succeed(text := "") -> void:
	director.finish("success", text if text != "" else win_text)


func fail(text: String) -> void:
	director.finish("fail", text)


# --- Helpers ---------------------------------------------------------------------

func dpos() -> Vector3:
	return drone.global_position


func dist_to(p: Vector3) -> float:
	return drone.global_position.distance_to(p)


func marker_pos() -> Vector3:
	if marker is Vector3:
		return marker
	if marker is Node3D and is_instance_valid(marker):
		return marker.global_position
	return global_position


func ground(x: float, z: float) -> float:
	return replay.ground_y(x, z, drone.global_position.y)


## A dry, open spot on the ground min_d..max_d from the drone, or null.
func find_spot(min_d: float, max_d: float, water_margin := 8.0):
	var dp = dpos()
	var fps = TQ.building_footprints(world)
	for i in 14:
		var a = rng.randf() * TAU
		var r = rng.randf_range(min_d, max_d)
		var x = dp.x + cos(a) * r
		var z = dp.z + sin(a) * r
		if TQ.available() and TQ.near_water(x, z, water_margin):
			continue
		var p = Vector3(x, ground(x, z), z)
		if TQ.point_in_building(p + Vector3(0, 0.5, 0), fps, 3.0):
			continue
		if not has_video(p + Vector3(0, 3.0, 0)):
			continue
		return p
	return null


## Can the pilot's video link reach `p` with the relays and radio gear they
## have now? An event is never put where flying to it would lose the picture
## (features/campaign: the best link over every active relay).
func has_video(p: Vector3, min_quality := 0.3) -> bool:
	var camp = world.get_node_or_null("campaign") if world != null else null
	if camp == null or not camp.has_method("link_quality") or not (camp.get("relays") is Array) or camp.relays.is_empty():
		return true
	var mult = camp.tier_mult()
	var dscale = camp.depth_scale()
	# Hills in the way cost range; assume the worse case for the spot.
	var occl = camp.occluded_range() if camp.has_method("occluded_range") else 0.7
	for r in camp.relays:
		if not r.active:
			continue
		var d = p - r.pos
		var k = r.up_k if d.y > 0.0 else r.down_k
		var dist = sqrt(d.x * d.x + d.z * d.z + d.y * d.y * k * k)
		var rng_m = camp.relay_range(r, p, mult, dscale) * occl
		if 1.0 - smoothstep(rng_m * camp.FULL_SIGNAL_FRACTION, rng_m, dist) >= min_quality:
			return true
	return false


static func mat(color: Color, glow := 0.0, unshaded := false) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = Color(color.r, color.g, color.b)
		m.emission_energy_multiplier = glow
	return m


static func part(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = material
	mi.visibility_range_end = 350.0
	parent.add_child(mi)
	return mi


static func box(size: Vector3) -> BoxMesh:
	var m = BoxMesh.new()
	m.size = size
	return m


static func ball(r: float) -> SphereMesh:
	var m = SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	return m


static func cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var m = CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = 10
	m.rings = 1
	return m


static func ring(r: float, thick := 0.08) -> TorusMesh:
	var m = TorusMesh.new()
	m.inner_radius = r - thick
	m.outer_radius = r + thick
	m.rings = 24
	m.ring_segments = 6
	return m


func tag(parent: Node3D, text: String, pos: Vector3, color := Color(1, 0.95, 0.7), far := 60.0) -> Label3D:
	var l = Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.004
	l.font_size = 40
	l.outline_size = 8
	l.modulate = color
	l.position = pos
	l.visibility_range_end = far
	parent.add_child(l)
	return l


## A thin column of light, so the spot can be seen from across the valley.
func beacon(parent: Node3D, pos: Vector3, color: Color, height := 40.0) -> MeshInstance3D:
	var c = Color(color.r, color.g, color.b, 0.22)
	var mi = part(parent, cyl(0.25, 0.25, height), pos + Vector3(0, height * 0.5, 0), mat(c, 1.5, true))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A flying hoop to pass through (a vertical ring facing `face`), radius r.
func hoop(parent: Node3D, pos: Vector3, face: Vector3, r: float, color: Color) -> MeshInstance3D:
	var mi = part(parent, ring(r), pos, mat(color, 2.0, true))
	var f = Vector3(face.x, 0, face.z)
	mi.rotation = Vector3(PI / 2.0, atan2(f.x, f.z) if f.length() > 0.01 else 0.0, 0.0)
	mi.rotation_order = EULER_ORDER_YXZ
	return mi


func person(parent: Node3D, pos: Vector3, preset := "townsfolk", pseed := 3, scl := 1.0) -> Node3D:
	var p = PersonScene.instantiate()
	p.preset = preset
	p.seed = pseed
	p.look_range = 18.0
	p.greet_range = 8.0
	p.stay_put = true
	p.scale = Vector3.ONE * scl
	parent.add_child(p)
	p.position = pos
	return p


## A little four-legged animal out of boxes (dog, turkey...): body colour,
## body size; the head is at +z.
func critter(parent: Node3D, color: Color, size: Vector3, head := 0.5) -> Node3D:
	var n = Node3D.new()
	parent.add_child(n)
	var m = mat(color)
	var leg_h = size.y * 0.8
	part(n, box(size), Vector3(0, leg_h + size.y * 0.5, 0), m)
	part(n, box(Vector3.ONE * size.x * head * 1.6), Vector3(0, leg_h + size.y * 1.0, size.z * 0.55), m)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			part(n, box(Vector3(size.x * 0.22, leg_h, size.x * 0.22)), Vector3(sx * size.x * 0.33, leg_h * 0.5, sz * size.z * 0.36), m)
	return n


## Move `n` along the ground towards xz `to` at `speed`; returns true when there.
func walk(n: Node3D, to: Vector3, speed: float, delta: float) -> bool:
	var d = Vector3(to.x - n.global_position.x, 0, to.z - n.global_position.z)
	if d.length() < 0.3:
		return true
	var step = d.normalized() * minf(speed * delta, d.length())
	var p = n.global_position + step
	p.y = lerpf(n.global_position.y, ground(p.x, p.z), minf(delta * 8.0, 1.0))
	n.global_position = p
	n.rotation.y = lerp_angle(n.rotation.y, atan2(d.x, d.z), minf(delta * 6.0, 1.0))
	return false


static func fmt_time(seconds: float) -> String:
	var s = maxi(int(ceil(seconds)), 0)
	return "%d:%02d" % [s / 60, s % 60]
