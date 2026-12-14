extends Area3D

var value = null
var message_range = 3
var bob_speed = .7
var timer = 0
var drone
var world
var init_pos
var collected = false
var collected_animation = .5
var shatter_range = 1

## Random ambient crystals (no value given): see _ready().
const AMBIENT_MAX = 150  # only clips the absurd rolls (was up to 640 deep down)
const AMBIENT_DEPTH_MAX = 3.0
const FAR_HIDE = 110.0   # metres: beyond this the crystal's mesh is not drawn


static var material_cache := {}
static var convex_cache := {}

## crystal.tscn's pickup volume is a ConcavePolygonShape3D (the raw crystal
## mesh). A concave shape is only a skin of triangles: under Jolt a 9 cm
## whoop that ends up inside the cluster without touching a triangle is not
## "in" the area (tested: a 5 cm probe at the crystal's centre never
## triggers body_entered), and concave-vs-concave pairs (terrain, city
## trimeshes) are not checked at all. Swap in one shared convex hull of the
## same mesh: a solid, slightly fuller pickup volume.
func _use_convex_shape():
	var cs = get_node_or_null("CollisionShape3D")
	if cs == null or not (cs.shape is ConcavePolygonShape3D):
		return
	var key = cs.shape.get_instance_id()
	if not convex_cache.has(key):
		var seen = {}
		var pts = PackedVector3Array()
		for v in cs.shape.get_faces():
			var k = v.snapped(Vector3.ONE * 0.001)
			if not seen.has(k):
				seen[k] = true
				pts.append(v)
		var convex = ConvexPolygonShape3D.new()
		convex.points = pts
		convex_cache[key] = convex
	cs.shape = convex_cache[key]

static func get_shared_material(color: Color, glow_step: int) -> StandardMaterial3D:
	var key = color.to_html() + str(glow_step)
	if material_cache.has(key):
		return material_cache[key]
	var outline_material = StandardMaterial3D.new()
	outline_material.albedo_color = Color(0,0,0)
	outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_material.cull_mode = BaseMaterial3D.CULL_FRONT
	outline_material.grow = true
	outline_material.grow_amount = .005
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	# Mostly dielectric so the colour reads in shade (0.75 metallic made the
	# dark low-value crystals look black).
	m.metallic = .15
	m.roughness = .25
	m.emission_enabled = true
	m.emission = color
	# Every crystal glows a little so its colour is always visible; higher
	# values glow much brighter.
	m.emission_energy_multiplier = 0.55 + glow_step * 0.3
	m.cull_mode = BaseMaterial3D.CULL_FRONT
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON
	m.next_pass = outline_material
	material_cache[key] = m
	return m

func get_drone():
	var root_i_hope = get_parent()
	while root_i_hope.name != "world":
		root_i_hope = root_i_hope.get_parent()
	return(root_i_hope.find_child("drone"))

# Called when the node enters the scene tree for the first time.
func _ready():
	name += "_crystal"
	add_to_group("crystals")    # features/audio/hum.gd listens for the nearest one
	_use_convex_shape()
	_add_near_miss_zone()
	set_process(false) # only needed while the pickup animation plays
	drone = get_drone()
	world = drone.get_parent()
	#value = int(name.split("_")[0])
	if not value:
		init_pos = global_position + Vector3(0,randi_range(0,3),0)
		# Ambient value: mostly 1-10 (median 3, mean ~5), capped at
		# AMBIENT_MAX so the 1-in-100 roll can't give 200 (or 640 deep down).
		value = randi_range(1,200)
		value = mini(int(value/randi_range(1,100)) + 1, AMBIENT_MAX)
		if global_position.y < -99:
			# Deeper is richer, up to AMBIENT_DEPTH_MAX x.
			value *= clampf(abs(global_position.y)/100, 1.0, AMBIENT_DEPTH_MAX)
		if get_parent().name == "basket":
			#print("Basket crystal")
			value *= 2
	else:
		$shatter_sound.play()
	#	init_pos = global_position + Vector3(0,.2,0)
	#print(value)
	value = int(value)
	var color
	if value >= 200:
		color = Color("#ffffff")
	elif value >= 150:
		color = Color("#ffffcc")
	elif value >= 100:
		color = Color("#ff9999")
	elif value >= 50:
		color = Color("#ff66ff")
	elif value >= 20:
		color = Color("#3366ff")
	elif value >= 10:
		color = Color("#19b3e6")  # was #006699 (too dark to read)
	else:
		color = Color("#2fd655")  # was #003300 (read as black)
	
	# Shared, opaque materials (one per colour/glow step) so hundreds of
	# crystals batch instead of each costing two transparent draw calls.
	var color_material = get_shared_material(color, clamp(int(value / 25), 0, 8))
	var mesh = find_child("Upright_crystal")
	mesh.set_surface_override_material(0, color_material)
	# Not drawn from far off. Some 400 of these glow in the woods around the
	# pad; past this range each is a pixel or two, glimpsed between swaying
	# needles, and the distant trees sparkled at night (even on the pause menu).
	mesh.visibility_range_end = FAR_HIDE
	mesh.visibility_range_end_margin = 12.0
	
	#print(color)
	#Hid unneded meshes
	#for mesh in $Armature/Skeleton3D.get_children():
	#	if mesh.name != name:
	#		mesh.visible = false



# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta):
	if not collected:
		if false:#global_position.distance_to(drone.global_position) < 30:
			timer += (delta * bob_speed)
			var bob_pos
			if int(timer) % 2 == 0:
				bob_pos = (timer - int(timer)) - .5
			else:
				bob_pos = .5 - (timer - int(timer))
			#print(bob_pos)
			global_position.y = init_pos.y + (bob_pos/5)
		
	if collected:
		collected_animation -= delta
		global_position = drone.global_position
		rotate_y(-delta * 5)
		global_position.y += 1.3 + abs(collected_animation - 1)
		if collected_animation < 0:
			# Collected crystals used to stay in the tree forever, hidden
			# but still processing every frame.
			visible = false
			set_process(false)
			if not $collected_sound.playing:
				queue_free()
			else:
				$collected_sound.finished.connect(queue_free)
	
	#if global_position.distance_to(player.global_position) < message_range:
	#	if message:
	#		player.message_ui = message

func shatter():
	if value == 1:
		collected = true
		return
	var number_to_spit_into = randi_range(2,value)
	if number_to_spit_into > 3:
		number_to_spit_into = 3
	for split in range(0,number_to_spit_into):
		var offset = Vector3(0,0,0)
		offset.x = randi_range(-shatter_range,shatter_range)
		offset.z = randi_range(-shatter_range,shatter_range)
		world.add_crystal_to_world(int(value/number_to_spit_into),global_position + offset)
	collected = true
	set_process(true)
func _on_body_entered(body):
	if body == drone:
		#print("I'm colleded")
		$collected_sound.play()
		drone.inventory["crystals"] += value
		drone.save_game()
		#print(player.inventory["crystals"])
		collected = true
		set_process(true)
	#else:
	#	if body.name != "wall":
	#		shatter()




# --- Near misses: the crystal spins, and after three it sticks its tongue out.

const NEAR_MISS_RADIUS = 1.1
var near_misses := 0
var _taunting := false
static var _raspberry: AudioStreamWAV = null

func _add_near_miss_zone() -> void:
	var zone = Area3D.new()
	zone.name = "near_miss"
	zone.collision_layer = 0
	zone.monitorable = false
	var cs = CollisionShape3D.new()
	var sph = SphereShape3D.new()
	sph.radius = NEAR_MISS_RADIUS
	cs.shape = sph
	zone.add_child(cs)
	add_child(zone)
	zone.body_exited.connect(_on_near_miss_exit)

func _on_near_miss_exit(body) -> void:
	if collected or body != drone or not is_inside_tree():
		return
	near_misses += 1
	var tw = create_tween()
	tw.tween_property(self, "rotation:y", rotation.y + TAU * 2.0, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if near_misses >= 3 and not _taunting:
		near_misses = 0
		_stick_tongue_out()

func _stick_tongue_out() -> void:
	get_tree().call_group("achievements", "event", "crystal_tongue")
	_taunting = true
	# A face on the side toward the drone: two eyes with cross little brows,
	# a mouth, and a flat pink tongue that flops out and waggles. It does not
	# spin with the crystal.
	var to = drone.global_position - global_position
	to.y = 0.0
	var dir = to.normalized() if to.length() > 0.01 else Vector3.FORWARD
	var face = Node3D.new()
	face.top_level = true
	add_child(face)
	face.global_position = global_position + Vector3(0, 0.35, 0) + dir * 0.14
	face.look_at(face.global_position + dir, Vector3.UP)      # -Z points at the drone
	face.scale = Vector3.ONE * 1.5
	var flat = func(c: Color) -> StandardMaterial3D:
		var fm = StandardMaterial3D.new()
		fm.albedo_color = c
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		return fm
	var white = flat.call(Color(1, 1, 1))
	var black = flat.call(Color(0.05, 0.04, 0.06))
	var pink = StandardMaterial3D.new()
	pink.albedo_color = Color(1.0, 0.38, 0.5)
	pink.roughness = 0.3
	var dark_pink = flat.call(Color(0.8, 0.2, 0.33))
	var ball = func(parent: Node3D, r: float, at: Vector3, mat: Material, sc := Vector3.ONE) -> MeshInstance3D:
		var mi = MeshInstance3D.new()
		var sm = SphereMesh.new()
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 12
		sm.rings = 6
		mi.mesh = sm
		mi.material_override = mat
		mi.position = at
		mi.scale = sc
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		return mi
	var slab = func(parent: Node3D, size: Vector3, at: Vector3, mat: Material, rot_z := 0.0) -> MeshInstance3D:
		var mi = MeshInstance3D.new()
		var bm = BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		mi.position = at
		mi.rotation.z = rot_z
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		return mi
	for sx in [-1.0, 1.0]:
		ball.call(face, 0.042, Vector3(sx * 0.06, 0.1, 0.0), white, Vector3(1, 1.15, 0.6))
		ball.call(face, 0.02, Vector3(sx * 0.055, 0.095, -0.028), black)
		slab.call(face, Vector3(0.075, 0.016, 0.01), Vector3(sx * 0.06, 0.155, -0.02), black, sx * -0.45)
	ball.call(face, 0.05, Vector3(0, -0.005, 0.0), black, Vector3(1.3, 0.55, 0.4))
	# The tongue hinges at the mouth and hangs out and down.
	var tongue = Node3D.new()
	tongue.position = Vector3(0, -0.01, -0.01)
	tongue.rotation.x = -0.55
	face.add_child(tongue)
	slab.call(tongue, Vector3(0.085, 0.016, 0.17), Vector3(0, 0, -0.085), pink)
	ball.call(tongue, 0.0425, Vector3(0, 0, -0.17), pink, Vector3(1, 0.19, 1))
	slab.call(tongue, Vector3(0.008, 0.004, 0.15), Vector3(0, 0.009, -0.09), dark_pink)
	tongue.scale = Vector3(1, 1, 0.05)
	face.scale = Vector3.ONE * 0.01
	var tw = create_tween()
	tw.tween_property(face, "scale", Vector3.ONE * 1.5, 0.12)
	tw.tween_property(tongue, "scale", Vector3.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for k in 5:
		tw.tween_property(tongue, "rotation:y", 0.4, 0.08)
		tw.tween_property(tongue, "rotation:y", -0.4, 0.08)
	tw.tween_property(tongue, "rotation:y", 0.0, 0.05)
	tw.tween_interval(0.5)
	tw.tween_property(tongue, "scale", Vector3(1, 1, 0.05), 0.12)
	tw.tween_property(face, "scale", Vector3.ONE * 0.01, 0.12)
	tw.tween_callback(func():
		face.queue_free()
		_taunting = false)
	var p = AudioStreamPlayer3D.new()
	p.stream = _raspberry_sound()
	p.bus = &"SFX"
	p.unit_size = 3.0
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

## A short "pbbbt": a buzzy low tone with a fast flutter, made once.
static func _raspberry_sound() -> AudioStreamWAV:
	if _raspberry:
		return _raspberry
	var rate = 22050
	var n = int(rate * 0.55)
	var data = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t = float(i) / rate
		var env = clampf(t / 0.03, 0.0, 1.0) * clampf((0.55 - t) / 0.15, 0.0, 1.0)
		var f = 95.0 + 25.0 * sin(t * 9.0)
		var buzz = fmod(t * f, 1.0) * 2.0 - 1.0
		var flutter = 0.55 + 0.45 * sin(t * TAU * 38.0)
		var v = int(clampf(buzz * flutter * env * 0.5, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, v)
	var w = AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	_raspberry = w
	return w
