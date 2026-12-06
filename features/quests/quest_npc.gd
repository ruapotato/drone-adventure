extends Node3D
## One side-story character: a Person (features/people) with a collision
## capsule, a name tag, a story marker ("!" new story, "?" waiting to talk)
## and a speech bubble. Characters with "attach" in quest_data.gd are the job
## givers already on the pad (features/missions): this node then follows that
## giver and only adds the marker and the bubble.

const PERSON = preload("res://features/people/person.tscn")
const Props = preload("res://features/quests/quest_props.gd")
const TQ = preload("res://features/terrain/terrain_query.gd")
const Ground = preload("res://features/indoor/ground.gd")

const BUBBLE_W := 560          # px before wrapping
const BUBBLE_PX := 0.0045      # m per px
const BUBBLE_RANGE := 45.0

var mgr = null
var id := ""
var info := {}
var person: Node3D = null
var host: Node3D = null        # the pad giver, for attached characters
var attached := false
var placed := false
var snapped := false
var home := Vector3.ZERO
var name_label: Label3D
var mark: Label3D
var bubble: Node3D
var bubble_label: Label3D
var bubble_bg: MeshInstance3D
var bubble_left := 0.0
var height := 1.75


func setup(owner_mgr, npc_id: String, d: Dictionary) -> void:
	mgr = owner_mgr
	id = npc_id
	info = d
	name = "npc_" + npc_id
	attached = d.has("attach")


func _ready() -> void:
	var s = float(info.get("scale", 1.0))
	height = 1.75 * s
	if not attached:
		person = PERSON.instantiate()
		person.preset = str(info.get("preset", "townsfolk"))
		person.seed = int(info.get("seed", -1))
		person.look_range = 16.0
		person.greet_range = 7.0
		person.scale = Vector3.ONE * s
		add_child(person)
		var body = StaticBody3D.new()
		body.name = "q_npc_body"
		var shape = CollisionShape3D.new()
		var cap = CapsuleShape3D.new()
		cap.radius = 0.35 * s
		cap.height = 1.9 * s
		shape.shape = cap
		shape.position.y = 0.95 * s
		body.add_child(shape)
		add_child(body)
		name_label = Label3D.new()
		name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_label.pixel_size = 0.0035
		name_label.font_size = 40
		name_label.outline_size = 8
		name_label.text = str(info.get("name", id)) + "\n" + str(info.get("sub", ""))
		name_label.position.y = height + 0.55
		name_label.visibility_range_end = 10.0
		add_child(name_label)
		if str(info.get("hat", "")) == "foil":
			_add_hat.call_deferred()
	mark = Label3D.new()
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.pixel_size = 0.006
	mark.font_size = 80
	mark.outline_size = 12
	mark.modulate = Color(0.35, 0.9, 1.0)
	mark.outline_modulate = Color(0.02, 0.1, 0.2)
	mark.text = "!"
	mark.position.y = (3.95 if attached else height + 1.1)
	mark.visibility_range_end = 160.0
	mark.no_depth_test = false
	mark.visible = false
	add_child(mark)
	_build_bubble()


func _add_hat() -> void:
	var sk = person.get("skeleton")
	if sk == null:
		return
	var att = BoneAttachment3D.new()
	att.bone_name = "head"
	sk.add_child(att)
	var hat = Props.foil_hat()
	hat.position = Vector3(0, 0.27, -0.01)
	att.add_child(hat)


func _build_bubble() -> void:
	bubble = Node3D.new()
	bubble.name = "bubble"
	bubble.position.y = height + 1.25
	bubble.visible = false
	add_child(bubble)
	bubble_bg = MeshInstance3D.new()
	bubble_bg.mesh = QuadMesh.new()
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 1, 0.97, 0.93)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = 10
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	bubble_bg.material_override = m
	bubble_bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bubble.add_child(bubble_bg)
	bubble_label = Label3D.new()
	bubble_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bubble_label.pixel_size = BUBBLE_PX
	bubble_label.font_size = 34
	bubble_label.outline_size = 0
	bubble_label.modulate = Color(0.08, 0.08, 0.1)
	bubble_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bubble_label.width = BUBBLE_W
	bubble_label.no_depth_test = true
	bubble_label.render_priority = 11
	bubble_label.double_sided = true
	bubble.add_child(bubble_label)


## World position of the character's feet.
func pos() -> Vector3:
	if attached and host != null and is_instance_valid(host):
		return host.global_position
	if person != null:
		return person.global_position
	return global_position


func ready_to_talk() -> bool:
	if attached:
		return host != null and is_instance_valid(host)
	return placed


func say(text: String, seconds: float) -> void:
	if bubble_label == null:
		return
	bubble_label.text = text
	var font: Font = bubble_label.font if bubble_label.font else ThemeDB.fallback_font
	var sz = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, BUBBLE_W, bubble_label.font_size)
	var w = (min(sz.x, BUBBLE_W) + 50.0) * BUBBLE_PX
	var h = (sz.y + 34.0) * BUBBLE_PX
	(bubble_bg.mesh as QuadMesh).size = Vector2(w, h)
	bubble.position.y = height + (0.95 if attached else 0.5) + h * 0.5
	bubble.visible = true
	bubble_left = seconds
	if name_label:
		name_label.visible = false
	var p = talker()
	if p and p.has_method("talk_for"):
		p.talk_for(min(seconds, 4.0))


func hush() -> void:
	bubble_left = 0.0
	bubble.visible = false
	if name_label:
		name_label.visible = true


## The Person doing the talking (ours, or the pad giver's).
func talker() -> Node:
	if attached and host != null and is_instance_valid(host):
		return host.get("model")
	return person


func cheer() -> void:
	var p = talker()
	if p and p.has_method("cheer"):
		p.cheer()


func set_mark(kind: String) -> void:
	if kind == "":
		mark.visible = false
		return
	mark.text = kind
	mark.modulate = Color(0.35, 0.9, 1.0) if kind == "!" else Color(0.75, 1.0, 0.45)
	mark.visible = true


func _process(delta: float) -> void:
	if attached:
		if host == null or not is_instance_valid(host):
			_find_host()
			return
		global_position = host.global_position
	elif not placed or not snapped:
		_place()
	if bubble_left > 0.0:
		bubble_left -= delta
		var cam = get_viewport().get_camera_3d()
		var far = cam != null and cam.global_position.distance_to(global_position) > BUBBLE_RANGE
		bubble.visible = not far
		if bubble_left <= 0.0:
			hush()
	if mark.visible:
		mark.position.y = (3.95 if attached else height + 1.1) + sin(Time.get_ticks_msec() * 0.004) * 0.12


var _shop_wait := 0.0

## Gus stands beside the hobby shop's porch (features/shop places the shop at
## runtime). Gives up after a while and uses the spot from quest_data.gd.
func _shop_spot() -> bool:
	var shop = get_tree().get_first_node_in_group("hobby_shop")
	var b = shop.get("building") if shop else null
	if b is Node3D and is_instance_valid(b) and b.is_inside_tree():
		home = b.global_transform * Vector3(3.3, 0.0, 4.8)
		return true
	_shop_wait += get_process_delta_time()
	return _shop_wait > 30.0


func _find_host() -> void:
	var missions = mgr.world.get_node_or_null("missions") if mgr.world else null
	if missions == null:
		return
	host = missions.get_node_or_null(str(info.attach))
	if host != null:
		global_position = host.global_position


## Stand on dry ground near the spot from quest_data.gd: the generator's
## height first, then the real terrain collision once the drone is near.
func _place() -> void:
	if not placed:
		if info.get("shop", false) and not _shop_spot():
			return
		var xz = Vector2(home.x, home.z)
		if TQ.available():
			var dry = TQ.dry_spot(xz, TQ.PROP_MARGIN, 60.0)
			if dry != null:
				xz = dry
		var y = TQ.surface_height(xz.x, xz.y) if TQ.available() else NAN
		if is_nan(y):
			y = Ground.gen_height(mgr.world, xz.x, xz.y)
		if is_nan(y):
			return
		home = Vector3(xz.x, y, xz.y)
		global_position = home
		placed = true
		return
	if mgr.drone == null:
		return
	var d = Vector2(home.x - mgr.drone.global_position.x, home.z - mgr.drone.global_position.z).length()
	if d > Ground.NEAR_RANGE:
		return
	var space = get_world_3d().direct_space_state
	var y = Ground.ray_terrain(space, home.x, home.z, home.y + 20.0, home.y - 20.0)
	if is_nan(y):
		return
	home.y = y
	global_position = home
	snapped = true
