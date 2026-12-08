extends Node3D
## Missions: replayable things to do that pay crystals.
##  - Three time-trial race courses near spawn (race_course.gd).
##  - Parcel / medicine deliveries with a package hanging off the drone
##    (delivery.gd).
##  - Job-giver NPCs on the spawn pad who hand them out (job_giver.gd).
##  - A self-contained HUD (mission_hud.gd on the "hud" CanvasLayer).
##
## Instanced once as a child of the "world" node. Waits until the world and
## the drone (and its loaded inventory) exist, then builds everything.
## Saved data lives in drone.inventory under "missions_race" and
## "missions_deliveries".

const CourseData = preload("res://features/missions/course_data.gd")
const RaceCourse = preload("res://features/missions/race_course.gd")
const Delivery = preload("res://features/missions/delivery.gd")
const JobGiver = preload("res://features/missions/job_giver.gd")
const Ground = preload("res://features/indoor/ground.gd")
const VoiceLines = preload("res://features/voice/voice_lines.gd")
const ORIGIN = CourseData.ORIGIN
const PERSON = preload("res://features/people/person.tscn")
const PLACER_INTERVAL = 0.5

@onready var hud = $hud

var world = null
var drone = null
var started = false
var courses = []
var givers = []
var activity = null       # the race course or delivery in progress
var delivery = null
var near_giver = null
var marked_course = null  # course the coach pointed at
var last_dropoff = {}     # role -> index of the last drop-off used
var placers = []          # Callables returning true when done
var placer_timer = 0.0
var rng = RandomNumberGenerator.new()

func _ready():
	rng.randomize()
	hud.missions = self
	world = find_world()

func find_world():
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n

func _process(delta):
	if not started:
		try_start()
		return
	placer_timer -= delta
	if placer_timer <= 0.0 and not placers.is_empty():
		placer_timer = PLACER_INTERVAL
		run_placers()
	if marked_course != null and activity == null:
		if drone.global_position.distance_to(marked_course.start_position()) < 8.0:
			marked_course = null
			hud.clear_marker()
		else:
			hud.set_marker(marked_course.start_position(), marked_course.data["name"] + " start", Color(0.3, 1.0, 0.4))

func try_start():
	if world == null:
		world = find_world()
		if world == null:
			return
	var d = world.get("drone")
	if d == null or not is_instance_valid(d) or d.get("inventory") == null:
		return
	var spawn = world.get("spawn")
	if spawn == null:
		return
	drone = d
	started = true
	for c in CourseData.COURSES:
		var course = RaceCourse.new()
		course.setup(self, c)
		add_child(course)
		courses.append(course)
	# Job givers stand on the spawn pad (its top is 0.88 m under the spawn node).
	var pad_top = spawn.global_position + Vector3(0, -0.88, 0)
	for g in CourseData.GIVERS:
		var giver = JobGiver.new()
		giver.setup(self, g[0], g[1], g[4], pad_top + Vector3(g[2], 0, g[3]))
		add_child(giver)
		givers.append(giver)

# --- Helpers used by the activity scripts ---------------------------------------

## Raycast straight down onto static geometry (collision layer 1), skipping
## the drone and `exclude` (RIDs). With terrain_only every non-terrain body
## (trees, buildings, our own props) is skipped too.
## Returns the hit position or null (nothing loaded there yet, or a hole).
func ray_ground(pos: Vector3, up := 30.0, down := 60.0, exclude: Array = [], terrain_only := false):
	if not is_inside_tree():
		return null
	var space = get_world_3d().direct_space_state
	if terrain_only:
		var y = Ground.ray_terrain(space, pos.x, pos.z, pos.y + up, pos.y - down)
		return null if is_nan(y) else Vector3(pos.x, y, pos.z)
	var ex: Array[RID] = []
	for r in exclude:
		ex.append(r)
	if drone:
		ex.append(drone.get_rid())
	var q = PhysicsRayQueryParameters3D.create(pos + Vector3(0, up, 0), pos - Vector3(0, down, 0), 1)
	q.exclude = ex
	var r = space.intersect_ray(q)
	if r.is_empty():
		return null
	return r.position

## True when terrain collision around (x, z) can be trusted (drone close).
func near_drone(p: Vector3, range_m := Ground.NEAR_RANGE) -> bool:
	if drone == null or not is_instance_valid(drone):
		return false
	return Vector2(p.x - drone.global_position.x, p.z - drone.global_position.z).length() < range_m

## Ground height from the terrain generator (works far away, before any
## collision exists). NAN if unknown or a hole.
func gen_ground(x: float, z: float, hint := NAN) -> float:
	return Ground.gen_height(world, x, z, 260.0, -99.0, hint)

## Every collision RID under a node (to keep rays from hitting our own props).
static func rids_of(n: Node) -> Array:
	var out = []
	if n is CollisionObject3D:
		out.append(n.get_rid())
	for c in n.find_children("*", "CollisionObject3D", true, false):
		out.append(c.get_rid())
	return out

## Register something that has to wait for terrain collision. The callable is
## retried every PLACER_INTERVAL seconds until it returns true.
func add_placer(c: Callable):
	placers.append(c)

func run_placers():
	for p in placers.duplicate():
		if not p.is_valid() or p.call():
			placers.erase(p)

## A Person (features/people), feet at the origin, facing +Z of the returned
## node. preset: townsfolk / farmer / courier / doctor / coach; seed picks the
## outfit (-1 = random).
func make_person(preset := "townsfolk", seed_value := -1) -> Node3D:
	var person = PERSON.instantiate()
	person.preset = preset
	person.seed = seed_value
	return person

## Turn a person's procedural animation on or off (speed is kept for callers
## of the old dancing model; the new people animate at their own pace).
func animate_person(person: Node, _speed := 0.6, active := true):
	if person.has_method("set_animating"):
		person.set_animating(active)

func pay(amount: int):
	if drone == null or drone.inventory == null:
		return
	drone.inventory["crystals"] = drone.inventory.get("crystals", 0) + amount
	drone.save_game()

# --- Activity bookkeeping (one at a time) --------------------------------------

func can_start(who) -> bool:
	return activity == null or activity == who

func begin(who):
	activity = who
	marked_course = null

func end(who):
	if activity == who:
		activity = null
		hud.hide_objective()
		hud.clear_marker()

func delivery_ended(who):
	if delivery == who:
		delivery = null
	end(who)
	if drone:
		drone.save_game()

func giver_has_work(giver) -> bool:
	if giver.role == "race":
		return activity == null
	return activity == null

# --- Talking to job givers ------------------------------------------------------

func giver_range_changed(giver, in_range):
	if in_range:
		near_giver = giver
		hud.set_prompt("Press Interact (E / Space / A) to talk to " + giver.npc_name)
	elif near_giver == giver:
		near_giver = null
		hud.set_prompt("")

func _unhandled_input(event):
	if not started or not event.is_action_pressed("interact"):
		return
	if near_giver != null:
		talk_to(near_giver)
	elif delivery != null and delivery.state == "carrying":
		delivery.release()

func talk_to(giver):
	hud.play("talk")
	if giver.role == "race":
		talk_coach(giver)
	else:
		talk_courier(giver)

## spoken: what the giver says aloud (features/voice) when the message is
## full of numbers. Messages that are the same every time are found by the
## HUD itself.
func say(giver, text, seconds = 6.0, spoken = ""):
	hud.toast(giver.npc_name + ": " + text, seconds)
	var voice = get_node_or_null("/root/Voice")
	if voice != null and spoken != "":
		voice.say(VoiceLines.GIVER_SPEAKER.get(giver.role, ""), spoken)

func talk_coach(giver):
	if activity != null and activity != delivery:
		say(giver, "Eyes on the gates!")
		return
	if activity == delivery and delivery != null:
		say(giver, "Deliver that package first, then come race.")
		return
	# Suggest the first course without gold, then cycle on each talk.
	if giver.cycle == 0:
		giver.cycle = 1
		for i in courses.size():
			if courses[i].get_medal() < 3:
				giver.cycle = i + 1
				break
	else:
		giver.cycle = giver.cycle % courses.size() + 1
	var course = courses[giver.cycle - 1]
	var data = course.data
	var text = "%s (%s). %s\n" % [data["name"], data["difficulty"], data["blurb"]]
	var best = course.get_best()
	if best != null:
		text += "Your best: %s (%s). " % [hud.format_time(best), course.medal_name(course.get_medal())]
	text += "Gold under %s pays %d, silver under %s pays %d.\nI've marked the start gate. Talk again for another course." % [
		hud.format_time(data["medals"]["gold"]), data["pay"]["gold"],
		hud.format_time(data["medals"]["silver"]), data["pay"]["silver"]]
	say(giver, text, 9.0, VoiceLines.giver_course(data["name"], data["blurb"]))
	marked_course = course

func talk_courier(giver):
	if delivery != null:
		if delivery.giver == giver:
			if giver.cancel_armed > 0.0:
				giver.cancel_armed = 0.0
				delivery.cancel()
				say(giver, "Fine, I'll find another pilot.", 4.0)
			else:
				giver.cancel_armed = 4.0
				say(giver, VoiceLines.giver_waiting(delivery.dest[0]), 5.0, VoiceLines.giver_waiting(delivery.dest[0]))
		else:
			say(giver, "One job at a time - finish that delivery first.", 4.0)
		return
	if activity != null:
		say(giver, "You're mid-race! Come back after.", 4.0)
		return
	var kind = CourseData.JOB_KINDS[giver.role]
	var index = pick_dropoff(giver.role)
	var dest = CourseData.DROPOFFS[index]
	# The package waits on a plate between the giver and the pad centre.
	var to_centre = world.spawn.global_position - giver.global_position
	to_centre.y = 0.0
	var plate_pos = giver.global_position + to_centre.normalized() * 1.4
	var hit = ray_ground(plate_pos, 2.0, 4.0)
	if hit != null:
		plate_pos = hit
	var job = Delivery.new()
	job.setup(self, giver, giver.role, dest, plate_pos)
	add_child(job)
	delivery = job
	begin(job)
	var cd = CourseData
	var est = (cd.PAY_BASE + cd.PAY_PER_METRE * job.distance) * kind["pay_mult"] * cd.ON_TIME_MULT
	var text = ""
	if giver.role == "fragile":
		text = "Urgent medicine for %s, %d m away. It's fragile and it can't be late - %s at most. Up to %d crystals." % [dest[0], int(job.distance), hud.format_time(job.par * kind["time_limit_factor"]), int(est)]
	else:
		text = "Parcel for %s, %d m away. Don't bash it about. Up to %d crystals if it's there within %s." % [dest[0], int(job.distance), int(est), hud.format_time(job.par)]
	text += "\nHover over the plate to hook it on, or fetch it with the grabber claw."
	say(giver, text, 8.0, VoiceLines.giver_job(giver.role, dest[0]))

func pick_dropoff(role) -> int:
	var count = CourseData.DROPOFFS.size()
	var index = rng.randi_range(0, count - 1)
	if count > 1 and last_dropoff.get(role, -1) == index:
		index = (index + 1 + rng.randi_range(0, count - 2)) % count
	last_dropoff[role] = index
	return index
