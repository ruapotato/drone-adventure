extends Node3D
## One delivery job: a package waiting on a plate by the job giver, a drop-off
## pad with a beacon and a recipient, and the package itself.
##
## The package is a light RigidBody3D on a soft rope (a one-sided spring,
## slack when the drone sits on the ground). Its weight really hangs off the
## drone: thrust is unchanged (drone.flight_mass), so the whoop has less spare
## thrust while carrying and the swinging load changes the feel.

const Hud = preload("res://features/missions/mission_hud.gd")

const ROPE_LENGTH = 0.3
const ROPE_STIFFNESS = 15.0    # N/m
const ROPE_DAMPING = 1.0       # N per m/s along the rope
const ROPE_MAX_FORCE = 6.0
const GRAB_RANGE = 0.7         # drone to the hook ring above the package
const PAD_RADIUS = 1.8
const DAMAGE_TOAST_COOLDOWN = 1.0

var missions
var giver
var kind_id = "parcel"
var kind = {}
var dest = []                # entry from CourseData.DROPOFFS
var dest_pos = Vector3.ZERO  # top of the drop-off pad
var pickup_pos = Vector3.ZERO
var distance = 0.0
var par = 60.0

var package: RigidBody3D
var hook_ring: MeshInstance3D
var rope: MeshInstance3D
var dropoff: Node3D
var plate: Node3D
var state = "pickup"         # pickup / carrying / loose / done
var condition = 1.0
var elapsed = 0.0
var grace = 0.5              # no damage while things settle
var last_pkg_vel = Vector3.ZERO
var damage_toast_cooldown = 0.0
var grab_armed = true        # false right after a drop until the drone moves off

func setup(owner_missions, job_giver, job_kind, dropoff_entry, pickup_at):
	missions = owner_missions
	giver = job_giver
	kind_id = job_kind
	kind = missions.CourseData.JOB_KINDS[job_kind]
	dest = dropoff_entry
	pickup_pos = pickup_at
	name = "delivery"

func _ready():
	var origin = missions.ORIGIN
	dest_pos = Vector3(origin.x + dest[1], dest[3], origin.z + dest[2])
	var g = missions.gen_ground(dest_pos.x, dest_pos.z)
	if not is_nan(g):
		dest_pos.y = g + 0.1
	distance = Vector2(dest_pos.x - pickup_pos.x, dest_pos.z - pickup_pos.z).length()
	par = distance / missions.CourseData.PAR_SPEED + missions.CourseData.PAR_SLACK
	make_plate()
	make_package()
	make_dropoff()
	missions.add_placer(place_dropoff)

# --- Building -------------------------------------------------------------------

func unshaded(color, alpha = 1.0, energy = 1.5) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m

func make_plate():
	plate = Node3D.new()
	plate.name = "pickup_plate"
	add_child(plate)
	plate.global_position = pickup_pos
	var mesh = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(0.6, 0.06, 0.6)
	mesh.mesh = box
	mesh.material_override = unshaded(kind["color"], 1.0, 0.6)
	mesh.position.y = 0.03
	plate.add_child(mesh)
	var body = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = box.size
	shape.shape = bs
	shape.position.y = 0.03
	body.add_child(shape)
	plate.add_child(body)

func make_package():
	var s = kind["size"]
	package = RigidBody3D.new()
	# Smooth between physics ticks like the drone (it jittered above 60 fps).
	package.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	package.name = "package"
	package.mass = kind["mass"]
	package.collision_layer = 0   # nothing else needs to hit it...
	package.collision_mask = 1    # ...but it rests on terrain, pads and plates
	package.continuous_cd = true
	package.can_sleep = false
	package.linear_damp = 0.4
	package.angular_damp = 2.0
	var shape = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = Vector3(s, s * 0.8, s)
	shape.shape = bs
	package.add_child(shape)
	var mesh = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = bs.size
	mesh.mesh = box
	var mat = StandardMaterial3D.new()
	mat.albedo_color = kind["color"]
	mat.emission_enabled = true
	mat.emission = kind["color"]
	mat.emission_energy_multiplier = 0.25
	mesh.material_override = mat
	package.add_child(mesh)
	# A strap across the top so it reads as a parcel.
	var strap = MeshInstance3D.new()
	var sbox = BoxMesh.new()
	sbox.size = Vector3(s * 1.02, s * 0.82, s * 0.2)
	strap.mesh = sbox
	strap.material_override = unshaded(Color(0.9, 0.1, 0.1) if kind_id == "fragile" else Color(0.3, 0.2, 0.1), 1.0, 0.3)
	package.add_child(strap)
	add_child(package)
	package.global_position = pickup_pos + Vector3(0, 0.06 + s * 0.4 + 0.01, 0)
	# The grabber claw (features/combat/claw.gd) can fetch it from a distance:
	# it reels the package in and calls attach(), the same as flying over it.
	package.add_to_group("claw_package")
	package.set_meta("delivery", self)
	if missions.drone:
		package.add_collision_exception_with(missions.drone)
		missions.drone.add_collision_exception_with(package)

	hook_ring = MeshInstance3D.new()
	var torus = TorusMesh.new()
	torus.inner_radius = 0.32
	torus.outer_radius = 0.38
	hook_ring.mesh = torus
	hook_ring.material_override = unshaded(Color(0.3, 1.0, 0.4), 0.9, 2.0)
	hook_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hook_ring)

	rope = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = 0.006
	cyl.bottom_radius = 0.006
	cyl.height = 1.0
	cyl.radial_segments = 4
	cyl.rings = 1
	rope.mesh = cyl
	rope.material_override = unshaded(Color(0.1, 0.1, 0.1), 1.0, 0.0)
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rope.visible = false
	add_child(rope)

func make_dropoff():
	dropoff = Node3D.new()
	dropoff.name = "dropoff"
	add_child(dropoff)
	dropoff.global_position = dest_pos
	var pad = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = PAD_RADIUS
	cyl.bottom_radius = PAD_RADIUS
	cyl.height = 0.1
	pad.mesh = cyl
	pad.material_override = unshaded(Color(0.2, 1.0, 0.4), 0.85, 1.2)
	pad.position.y = -0.05
	dropoff.add_child(pad)
	var body = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	var cs = CylinderShape3D.new()
	cs.radius = PAD_RADIUS
	cs.height = 0.1
	shape.shape = cs
	shape.position.y = -0.05
	body.add_child(shape)
	dropoff.add_child(body)
	var beacon = MeshInstance3D.new()
	var bc = CylinderMesh.new()
	bc.top_radius = 0.35
	bc.bottom_radius = 0.35
	bc.height = 140.0
	bc.radial_segments = 8
	bc.rings = 1
	beacon.mesh = bc
	var bm = unshaded(Color(0.3, 1.0, 0.5), 0.3, 2.0)
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beacon.material_override = bm
	beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.position.y = 70.0 - 10.0
	dropoff.add_child(beacon)
	# The recipient: a farmer or a local, the same one every time per pad.
	var index = missions.CourseData.DROPOFFS.find(dest)
	var person = missions.make_person("farmer" if index % 2 == 0 else "townsfolk", 40 + index)
	person.name = "recipient"
	dropoff.add_child(person)
	person.position = Vector3(PAD_RADIUS + 0.8, 0, 0)
	person.rotation.y = -PI / 2.0 # face the pad
	var label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.006
	label.font_size = 56
	label.outline_size = 12
	label.text = "Drop-off: " + dest[0]
	label.position = Vector3(0, 3.0, 0)
	label.visibility_range_end = 80.0
	dropoff.add_child(label)

# Called by missions every 0.5 s until it returns true.
func place_dropoff() -> bool:
	if not is_instance_valid(self) or state == "done":
		return true
	# Terrain only (never our own pad); trusted once the drone is close.
	if not missions.near_drone(dest_pos):
		return false
	var hit = missions.ray_ground(dest_pos, 45.0, 45.0, [], true)
	if hit == null:
		return false
	dest_pos = hit + Vector3(0, 0.1, 0)
	dropoff.global_position = dest_pos
	var person = dropoff.get_node_or_null("recipient")
	if person:
		var ph = missions.ray_ground(person.global_position, 4.0, 6.0, [], true)
		if ph != null:
			person.global_position.y = ph.y - 0.05
	return true

# --- Rope ------------------------------------------------------------------------

func attach():
	var drone = missions.drone
	state = "carrying"
	hook_ring.visible = false
	rope.visible = true
	grace = 0.4
	# Start just under the drone so the rope does not snap tight.
	package.global_position = drone.global_position + Vector3(0, -ROPE_LENGTH * 0.9, 0)
	package.linear_velocity = drone.linear_velocity
	package.angular_velocity = Vector3.ZERO
	last_pkg_vel = package.linear_velocity
	missions.hud.play("gate")
	missions.hud.toast("Package hooked! Fly it to %s.\n(Interact drops it.)" % dest[0], 4.0)
	_carry_hud(str(kind.get("title", "Package")))

func release():
	if state != "carrying":
		return
	state = "loose"
	grab_armed = false
	rope.visible = false
	_carry_hud("")
	missions.hud.toast("Package dropped. Fly close to it to hook it again.", 3.0)

func apply_rope(delta):
	var drone = missions.drone
	var top = drone.global_position
	var bottom = package.global_position + Vector3(0, kind["size"] * 0.4, 0)
	var span = top - bottom
	var d = span.length()
	if d > 3.0:
		# Teleported (portal, respawn): bring the package along.
		package.global_position = top - Vector3(0, ROPE_LENGTH, 0)
		package.linear_velocity = drone.linear_velocity
		last_pkg_vel = package.linear_velocity
		grace = 0.4
		return
	if d > ROPE_LENGTH:
		var dir = span / d
		var rel = (drone.linear_velocity - package.linear_velocity).dot(dir)
		var f = ROPE_STIFFNESS * (d - ROPE_LENGTH) + ROPE_DAMPING * rel
		f = clamp(f, 0.0, ROPE_MAX_FORCE)
		package.apply_central_force(dir * f)
		drone.apply_central_force(-dir * f)

func update_rope_visual():
	if not rope.visible:
		return
	# Interpolated transforms: the drone and package are drawn smoothed
	# between physics ticks, so the rope must use the same or it jitters.
	var top = missions.drone.get_global_transform_interpolated().origin
	var bottom = package.get_global_transform_interpolated().origin + Vector3(0, kind["size"] * 0.4, 0)
	var mid = (top + bottom) / 2.0
	var span = top - bottom
	var length = max(span.length(), 0.01)
	var up = span / length
	var side = up.cross(Vector3.RIGHT)
	if side.length() < 0.1:
		side = up.cross(Vector3.FORWARD)
	side = side.normalized()
	var fwd = side.cross(up).normalized()
	rope.global_transform = Transform3D(Basis(side, up * length, fwd), mid)

# --- Per frame -------------------------------------------------------------------

func _process(delta):
	if state == "done":
		return
	if hook_ring.visible:
		hook_ring.global_position = package.global_position + Vector3(0, 0.45, 0)
		hook_ring.rotation.y += delta * 2.0
	update_rope_visual()

func _physics_process(delta):
	if state == "done":
		return
	var drone = missions.drone
	if drone == null:
		return
	elapsed += delta
	if grace > 0.0:
		grace -= delta
	if damage_toast_cooldown > 0.0:
		damage_toast_cooldown -= delta

	if drone.get("dead"):
		fail("You crashed - the %s is lost." % kind["title"].to_lower())
		return

	if state == "carrying":
		apply_rope(delta)
	else:
		var hook = package.global_position + Vector3(0, 0.45, 0)
		var to_package = drone.global_position.distance_to(package.global_position)
		if not grab_armed:
			grab_armed = to_package > 1.5
		elif drone.global_position.distance_to(hook) < GRAB_RANGE or to_package < GRAB_RANGE * 0.7:
			attach()
		if state == "loose":
			hook_ring.visible = true

	# Damage from knocks: sudden changes in the package's velocity.
	var v = package.linear_velocity
	var dv = (v - last_pkg_vel).length()
	last_pkg_vel = v
	if grace <= 0.0 and dv > kind["damage_threshold"]:
		var loss = (dv - kind["damage_threshold"]) * kind["damage_per_ms"]
		condition = max(condition - loss, 0.0)
		if condition <= 0.0:
			fail("The %s is wrecked." % kind["title"].to_lower())
			return
		if damage_toast_cooldown <= 0.0:
			missions.hud.toast("Bump! %s at %d%%" % [kind["title"], int(condition * 100)], 2.0)
			damage_toast_cooldown = DAMAGE_TOAST_COOLDOWN

	# Lost down a hole or left far behind.
	if package.global_position.y < dest_pos.y - 60.0 and package.global_position.y < pickup_pos.y - 60.0:
		fail("The %s fell where nobody can reach it." % kind["title"].to_lower())
		return

	var limit = kind["time_limit_factor"]
	if limit > 0.0 and elapsed > par * limit:
		fail("Too late - the %s is no use now." % kind["title"].to_lower())
		return

	# Delivered: the package resting on the pad.
	var p = package.global_position
	var flat = Vector2(p.x - dest_pos.x, p.z - dest_pos.z).length()
	if flat < PAD_RADIUS and p.y - dest_pos.y < 0.5 and p.y - dest_pos.y > -0.5 and v.length() < 1.5:
		deliver()
		return

	update_hud()

func update_hud():
	var title = "%s DELIVERY" % kind["title"].to_upper()
	var timer = Hud.format_time(elapsed) + "  /  par " + Hud.format_time(par)
	var where = "Grab the package"
	var target = package.global_position
	var marker = "Package"
	if state == "carrying":
		where = "Lower it onto the pad at " + dest[0]
		target = dest_pos
		marker = "Drop-off"
	elif state == "loose":
		where = "Re-hook the package"
	missions.hud.show_objective(title, timer, "%s  -  %s %d%%" % [where, kind["title"], int(condition * 100)])
	missions.hud.set_marker(target, marker, Color(0.4, 1.0, 0.5))

func deliver():
	var cd = missions.CourseData
	var on_time = elapsed <= par
	var pay = (cd.PAY_BASE + cd.PAY_PER_METRE * distance) * kind["pay_mult"] * condition
	if on_time:
		pay *= cd.ON_TIME_MULT
	var amount = max(int(round(pay)), 1)
	var inv = missions.drone.inventory
	if not inv.has("missions_deliveries"):
		inv["missions_deliveries"] = 0
	inv["missions_deliveries"] = int(inv["missions_deliveries"]) + 1
	missions.pay(amount)
	missions.hud.play("finish")
	var lines = ["Delivered to %s in %s%s" % [dest[0], Hud.format_time(elapsed), " - on time!" if on_time else ""]]
	lines.append("%s condition %d%%   +%d crystals" % [kind["title"], int(condition * 100), amount])
	missions.hud.toast("\n".join(lines), 6.0)
	# The recipient cheers; it outlives this job node for a few seconds so
	# you get to see it.
	var person = dropoff.get_node_or_null("recipient")
	if person:
		person.reparent(missions)
		person.cheer()
		get_tree().create_timer(5.0).timeout.connect(person.queue_free)
	if giver and is_instance_valid(giver) and giver.model:
		giver.model.cheer()
	finish_job()

func fail(reason):
	missions.hud.play("fail")
	missions.hud.toast(reason + " Job failed.", 4.0)
	finish_job()

func cancel():
	missions.hud.play("fail")
	missions.hud.toast("Job cancelled.", 3.0)
	finish_job()

func finish_job():
	state = "done"
	_carry_hud("")
	missions.delivery_ended(self)
	queue_free()


## "Carrying: <item>" on the unified HUD (features/ui/ui.gd).
func _carry_hud(item: String) -> void:
	if not is_inside_tree():
		return
	var ui = get_tree().get_first_node_in_group("ui_hud")
	if ui and ui.has_method("set_carrying"):
		ui.set_carrying("delivery", item)


func _exit_tree() -> void:
	_carry_hud("")
