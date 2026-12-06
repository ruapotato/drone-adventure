extends Node3D
## A job-giver NPC standing on the spawn pad: a Person (features/people) in
## the outfit of the job (courier, doctor, race coach). It watches the drone,
## waves when you come close, gestures while it talks to you and cheers when
## a job goes well. It offers work when you hover close and press interact.
## All the job logic lives in missions.gd.

const TALK_RANGE = 4.5
const FACE_RANGE = 20.0
const GREET_RANGE = 7.0
# Who stands at which job (fixed seeds, so they look the same every game).
const LOOKS = {"parcel": ["courier", 3], "fragile": ["doctor", 2], "race": ["coach", 1]}

var missions
var npc_name = ""
var role = ""          # parcel / fragile / race
var subtitle = ""
var est_pos = Vector3.ZERO
var cycle = 0          # race coach: which course was suggested last
var cancel_armed = 0.0 # seconds left to confirm a cancel by talking again

var model: Node3D
var name_label: Label3D
var bang: Label3D
var check_timer = 0.0
var dist = 999.0
var in_range = false
var animating = true
var race_runs = -1     # coach: finished races seen so far (cheers on a new one)

func setup(owner_missions, giver_name, giver_role, giver_subtitle, position_estimate):
	missions = owner_missions
	npc_name = giver_name
	role = giver_role
	subtitle = giver_subtitle
	est_pos = position_estimate
	name = "giver_" + giver_role

func _ready():
	var lk = LOOKS.get(role, ["townsfolk", 7])
	model = missions.make_person(lk[0], lk[1])
	model.name = "person"
	model.look_range = FACE_RANGE
	model.greet_range = GREET_RANGE
	add_child(model)

	var body = StaticBody3D.new()
	var shape = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 2.0
	shape.shape = capsule
	shape.position.y = 1.0
	body.add_child(shape)
	add_child(body)

	name_label = Label3D.new()
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Names only up close; they were the loudest thing on screen at spawn.
	name_label.pixel_size = 0.0035
	name_label.font_size = 40
	name_label.outline_size = 8
	name_label.text = npc_name + "\n" + subtitle
	name_label.position.y = 2.55
	name_label.visibility_range_end = 9.0
	name_label.visibility_range_end_margin = 2.0
	name_label.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(name_label)

	bang = Label3D.new()
	bang.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bang.pixel_size = 0.006
	bang.font_size = 72
	bang.outline_size = 10
	bang.modulate = Color(1.0, 0.85, 0.1)
	bang.text = "!"
	bang.position.y = 3.3
	bang.visibility_range_end = 120.0
	add_child(bang)

	global_position = est_pos
	missions.add_placer(place_on_ground)

## Stands on whatever is under the spot (the spawn pad, or terrain if the pad
## moved), never on its own collision capsule. Checked again once the drone
## is close enough for the terrain collision to be real.
func place_on_ground() -> bool:
	if not is_instance_valid(self):
		return true
	var hit = missions.ray_ground(Vector3(est_pos.x, est_pos.y, est_pos.z), 6.0, 12.0, missions.rids_of(self))
	if hit == null:
		return false
	global_position = hit
	return missions.near_drone(hit, 60.0)

func _process(delta):
	if cancel_armed > 0.0:
		cancel_armed -= delta
	check_timer -= delta
	if check_timer <= 0.0:
		var drone = missions.drone
		if drone == null:
			return
		dist = global_position.distance_to(drone.global_position)
		# Far away: check rarely. Close: often enough for a snappy prompt.
		check_timer = 0.1 if dist < FACE_RANGE else 1.0
		# Only animate when someone could see it.
		var animate = dist < 90.0
		if animate != animating:
			animating = animate
			missions.animate_person(model, 0.6, animate)
		model.look_at_target(drone)
		if role == "race":
			watch_races()
		var now_in_range = dist < TALK_RANGE
		if now_in_range != in_range:
			in_range = now_in_range
			missions.giver_range_changed(self, in_range)
		# Stay quiet while the getting-started steps are running.
		var touring = false
		var ui = get_tree().get_first_node_in_group("ui_hud")
		if ui and "tour_active" in ui:
			touring = ui.tour_active
		bang.visible = missions.giver_has_work(self) and not touring
	# Facing the drone (head first, then the body with small steps) is done
	# by the Person itself.

## Talking: missions.gd shows the text; the person gestures along with it.
func _unhandled_input(event):
	if in_range and event.is_action_pressed("interact"):
		model.talk_for(4.0)

## The coach cheers whenever a race is finished (a new run on any course).
func watch_races():
	var runs = 0
	for c in missions.courses:
		runs += int(c.results().get("runs", 0))
	if race_runs >= 0 and runs > race_runs:
		model.cheer()
	race_runs = runs
