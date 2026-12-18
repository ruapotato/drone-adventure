extends Node3D
## The Glonk: a second, friendly alien species. Researchers who study other
## species' invasions (the hive below is this term's field trip) and built
## their station out of the local cuisine. Each is a Person
## (features/people, preset "alien") with a name tag, a speech bubble (the
## same look as features/quests/quest_npc.gd) and a few lines; five of them
## hand out a small research job (candy_data.gd JOBS), run here:
##   survey   photograph four landmarks (hover close, look at it, hold)
##   quiz     fly through the hoop with the right answer, four times
##   samples  fetch three melting samples, one at a time
##   smash    break thirty things
##   census   read six weather probes
## Each job pays once (city.st().jobs). One job runs at a time; talking to
## another researcher switches job.

const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const PersonScene = preload("res://features/people/person.tscn")
const Gumdrop = preload("res://features/candy_city/gumdrop.gd")
const Trail = preload("res://features/hoops/trail.gd")
const HoopHud = preload("res://features/hoops/hoop_hud.gd")

const TALK_RANGE := 4.5
const HUD_TOP := 124.0        # the run panel sits under the HUD's toast line
const CHAT_RANGE := 9.0
const BUBBLE_W := 560
const BUBBLE_PX := 0.0045
const PHOTO_RANGE := 22.0
const PHOTO_HOLD := 1.4
const SAMPLE_MELT := 75.0
const ANSWER_SPOTS := [Vector3(50, 9, 36), Vector3(60, 10, 41), Vector3(70, 9, 36)]

var city
var npcs: Array = []          # {d, node, person, bubble, bubble_bg, bubble_label, name_label, mark, left, line, chat_cd}
var job := {}                 # the running job: {"id", ...}
var _near = null
var _temp: Array = []         # nodes of the running job

## The running job's marker (city space, or null) and its text: the pause
## menu's journal points a tracked job at it (features/journal).
var marker_at = null
var marker_text := ""

## Stats (tests).
var stat_done := []


func _ready() -> void:
	for d in D.FOLK:
		npcs.append(_make(d))
	_refresh_marks()


func _make(d: Dictionary) -> Dictionary:
	var node = Node3D.new()
	node.name = "glonk_" + d.id
	node.position = d.pos
	var f: Vector3 = d.face - d.pos
	node.rotation.y = atan2(f.x, f.z)
	add_child(node)
	var person = Node3D.new()
	person.set_script(Gumdrop)
	person.seed = int(d.seed)
	person.look_range = 16.0
	person.greet_range = 8.0
	node.add_child(person)
	var body = StaticBody3D.new()
	var cs = CollisionShape3D.new()
	var cap = CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.3
	cs.shape = cap
	cs.position.y = 0.65
	body.add_child(cs)
	node.add_child(body)
	var name_label = Label3D.new()
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.pixel_size = 0.0035
	name_label.font_size = 40
	name_label.outline_size = 8
	name_label.text = "%s\n%s" % [d.name, d.sub]
	name_label.position.y = 1.75
	name_label.visibility_range_end = 14.0
	node.add_child(name_label)
	var mark = Label3D.new()
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.pixel_size = 0.006
	mark.font_size = 80
	mark.outline_size = 12
	mark.modulate = Color(0.35, 0.9, 1.0)
	mark.position.y = 2.4
	mark.visibility_range_end = 70.0
	mark.visible = false
	node.add_child(mark)
	var bubble = Node3D.new()
	bubble.visible = false
	node.add_child(bubble)
	var bg = MeshInstance3D.new()
	bg.mesh = QuadMesh.new()
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 1, 0.97, 0.93)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = 10
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	bg.material_override = m
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bubble.add_child(bg)
	var bl = Label3D.new()
	bl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bl.pixel_size = BUBBLE_PX
	bl.font_size = 34
	bl.outline_size = 0
	bl.modulate = Color(0.08, 0.08, 0.1)
	bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bl.width = BUBBLE_W
	bl.no_depth_test = true
	bl.render_priority = 11
	bubble.add_child(bl)
	return {"d": d, "node": node, "person": person, "bubble": bubble, "bubble_bg": bg, "bubble_label": bl,
		"name_label": name_label, "mark": mark, "left": 0.0, "line": 0, "chat_cd": 0.0}


func npc(id: String) -> Dictionary:
	for n in npcs:
		if n.d.id == id:
			return n
	return {}


## priority: features/voice (2 = you asked, 0 = small talk as you fly past,
## which never talks over anyone).
func say(n: Dictionary, text: String, seconds := 0.0, priority := 2) -> void:
	if seconds <= 0.0:
		seconds = clampf(2.5 + text.length() * 0.055, 3.5, 9.0)
	var voice = get_node_or_null("/root/Voice")
	if voice != null:
		var vp = voice.say(str(n.d.id), text, {"priority": priority})
		if vp != null:
			seconds = maxf(voice.line_time(vp), 2.0) if priority > 0 else maxf(seconds, voice.line_time(vp))
	var bl: Label3D = n.bubble_label
	bl.text = text
	var font: Font = bl.font if bl.font else ThemeDB.fallback_font
	var sz = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, BUBBLE_W, bl.font_size)
	var h = (sz.y + 34.0) * BUBBLE_PX
	(n.bubble_bg.mesh as QuadMesh).size = Vector2((minf(sz.x, BUBBLE_W) + 50.0) * BUBBLE_PX, h)
	n.bubble.position.y = 1.9 + h * 0.5
	n.bubble.visible = true
	n.name_label.visible = false
	n.left = seconds
	if n.person.has_method("talk_for"):
		n.person.talk_for(minf(seconds, 4.0))


func _job_done(id: String) -> bool:
	return city.st().jobs.has(id)


func _refresh_marks() -> void:
	for n in npcs:
		var j: String = n.d.job
		n.mark.visible = j != "" and not _job_done(j)
		n.mark.text = "?" if job.get("id", "") == j else "!"
		n.mark.modulate = Color(0.75, 1.0, 0.45) if job.get("id", "") == j else Color(0.35, 0.9, 1.0)


func sleep() -> void:
	city.prompt("candy_folk", "")
	city.prompt("candy_job", "")


# --- Frame --------------------------------------------------------------------------

func tick(delta: float) -> void:
	var dp: Vector3 = city.dpos()
	_near = null
	var bd = TALK_RANGE
	for n in npcs:
		if n.left > 0.0:
			n.left -= delta
			if n.left <= 0.0:
				n.bubble.visible = false
				n.name_label.visible = true
		n.chat_cd = maxf(0.0, n.chat_cd - delta)
		var dd = dp.distance_to(n.d.pos + Vector3(0, 1.0, 0))
		if dd < bd:
			bd = dd
			_near = n
		# Small talk when you fly past.
		if dd < CHAT_RANGE and dd > TALK_RANGE and n.chat_cd <= 0.0 and n.left <= 0.0:
			n.chat_cd = 45.0
			_line(n, 0)
	if _near != null and city.races.racing == null:
		city.prompt("candy_folk", "Press [interact] to talk to %s" % _near.d.name)
		if city.interact_pressed():
			talk(_near)
	else:
		city.prompt("candy_folk", "")
	if not job.is_empty():
		_run_job(delta, dp)


func _line(n: Dictionary, priority := 2) -> void:
	var lines: Array = n.d.lines
	say(n, lines[n.line % lines.size()], 0.0, priority)
	n.line += 1


func talk(n: Dictionary) -> void:
	n.chat_cd = 30.0
	var j: String = n.d.job
	if j == "":
		_line(n)
		return
	var jd: Dictionary = D.JOBS[j]
	if _job_done(j):
		if n.line % 2 == 0:
			say(n, jd.after)
			n.line += 1
		else:
			_line(n)
	elif job.get("id", "") == j:
		say(n, _busy_text())
	else:
		start_job(j)


func start_job(id: String) -> void:
	_clear_job()
	var jd: Dictionary = D.JOBS[id]
	job = {"id": id, "n": 0, "hold": 0.0, "t": 0.0}
	match id:
		"survey":
			job["done"] = [false, false, false, false]
		"quiz":
			job["q"] = 0
			job["lock"] = 0.0
			_quiz_hoops()
		"samples":
			job["carry"] = -1
			job["got"] = [false, false, false]
			for s in jd.samples:
				_temp.append(_beacon(s[1], Color(1.0, 0.75, 0.3)))
		"smash":
			job["n"] = int(city.st().get("smash", 0))
		"census":
			job["done"] = []
			for p in jd.probes:
				job.done.append(false)
	var giver = _giver(id)
	say(giver, jd.ask, 8.0)
	giver.person.wave()
	city.toast("Research job: %s" % jd.title)
	city.hud.play("start")
	_refresh_marks()


func _giver(id: String) -> Dictionary:
	for n in npcs:
		if n.d.job == id:
			return n
	return npcs[0]


func _clear_job() -> void:
	for t in _temp:
		if is_instance_valid(t):
			t.queue_free()
	_temp.clear()
	job = {}
	marker_at = null
	marker_text = ""
	city.prompt("candy_job", "")
	if city.races.racing == null:
		city.hud.hide_run()
		city.hud.clear_marker()


func _finish_job() -> void:
	var id: String = job.id
	var jd: Dictionary = D.JOBS[id]
	var giver = _giver(id)
	_clear_job()
	city.st().jobs[id] = 1
	city.pay(int(jd.pay))
	stat_done.append(id)
	say(giver, jd.done % int(jd.pay), 9.0)
	giver.person.cheer()
	city.toast("%s complete! +%d crystals.  %s: \"%s\"" % [jd.title, int(jd.pay), giver.d.name, jd.done % int(jd.pay)])
	city.hud.play("finish")
	_refresh_marks()


func _busy_text() -> String:
	var jd: Dictionary = D.JOBS[job.id]
	match job.id:
		"survey":
			return jd.busy % [job.done.count(true), job.done.size()]
		"samples":
			var nxt = "the last drop"
			for i in job.got.size():
				if not job.got[i]:
					nxt = jd.samples[i][0]
					break
			return jd.busy % [job.got.count(true), job.got.size(), nxt]
		"smash":
			return jd.busy % [int(job.n), int(jd.count)]
		"census":
			return jd.busy % [job.done.count(true), job.done.size()]
	return jd.busy


## A floating marker blob for job targets.
func _beacon(p: Vector3, col: Color) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = Kit.mesh("sph")
	mi.scale = Vector3.ONE * 0.7
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r, col.g, col.b, 0.75)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = p
	add_child(mi)
	return mi


func _marker(p, text := "") -> void:
	marker_at = p
	marker_text = text
	if city.races.racing != null:
		return
	if p == null:
		city.hud.clear_marker()
	else:
		city.hud.set_marker(city.to_world(p), text)


func _nearest(points: Array, flags: Array, dp: Vector3) -> int:
	var best = -1
	var bd = INF
	for i in points.size():
		if flags[i]:
			continue
		var p: Vector3 = points[i] if points[i] is Vector3 else points[i][1]
		var dd = dp.distance_to(p)
		if dd < bd:
			bd = dd
			best = i
	return best


func _run_job(delta: float, dp: Vector3) -> void:
	var jd: Dictionary = D.JOBS[job.id]
	job.t += delta
	var racing = city.races.racing != null
	match job.id:
		"survey":
			var i = _nearest(jd.targets, job.done, dp)
			if i < 0:
				_finish_job()
				return
			var tp: Vector3 = jd.targets[i][1]
			_marker(tp, "PHOTO: " + jd.targets[i][0])
			var to = tp - dp
			var fwd: Vector3 = -city.drone.global_transform.basis.z
			var cam = get_viewport().get_camera_3d()
			if cam:
				fwd = -cam.global_transform.basis.z
			# Say what is wrong with the shot, the way the valley photo jobs do
			# (features/quests/quests.gd _run_photo): range, aim, then hold.
			var nm = str(jd.targets[i][0])
			var dist = to.length()
			var why = ""
			if dist >= PHOTO_RANGE:
				why = "Photograph %s: get closer, %d m (need %d m)." % [nm, int(dist), int(PHOTO_RANGE)]
			elif dist <= 2.0:
				why = "Too close to %s: back off a little." % nm
			elif fwd.dot(to.normalized()) <= 0.9:
				why = "Point the camera at %s." % nm
			elif city.drone.linear_velocity.length() >= 2.5:
				why = "Slow down and hold steady to photograph %s." % nm
			if why == "":
				job.hold += delta
				city.prompt("candy_job", "Photographing %s... hold steady" % nm, job.hold / PHOTO_HOLD)
				if job.hold >= PHOTO_HOLD:
					job.hold = 0.0
					job.done[i] = true
					city.hud.play("hoop")
					city.toast("Click! %s photographed (%d/%d)." % [jd.targets[i][0], job.done.count(true), job.done.size()])
			else:
				job.hold = maxf(0.0, job.hold - delta * 2.0)
				city.prompt("candy_job", why if dist < PHOTO_RANGE * 4.0 else "", job.hold / PHOTO_HOLD)
		"quiz":
			job.lock = maxf(0.0, job.lock - delta)
			var q: Array = jd.questions[job.q]
			if not racing:
				city.hud.show_run("Pop Quiz  %d/%d" % [job.q + 1, jd.questions.size()], q[0], "A: %s     B: %s     C: %s" % [q[1][0], q[1][1], q[1][2]], false, HUD_TOP)
				_marker(ANSWER_SPOTS[1], "ANSWER HOOPS")
		"samples":
			var giver = _giver("samples")
			if job.carry >= 0:
				job.hold -= delta
				var left = maxf(0.0, job.hold)
				if not racing:
					city.hud.show_run("Sample Run", HoopHud.format_time(left), "Carrying %s. Back to Intern Moop before it melts!" % jd.samples[job.carry][0], left < 20.0, HUD_TOP)
				_marker(giver.d.pos + Vector3(0, 1.5, 0), "MOOP")
				if left <= 0.0:
					city.toast("The sample melted. Fetch another!")
					city.hud.play("fail")
					_temp[job.carry].visible = true
					job.carry = -1
				elif dp.distance_to(giver.d.pos + Vector3(0, 1.0, 0)) < 4.5:
					job.got[job.carry] = true
					job.carry = -1
					city.hud.play("hoop")
					if job.got.count(true) >= job.got.size():
						_finish_job()
						return
					say(giver, _busy_text())
			else:
				var i = _nearest(jd.samples, job.got, dp)
				if i < 0:
					_finish_job()
					return
				var sp: Vector3 = jd.samples[i][1]
				_marker(sp, "SAMPLE: " + jd.samples[i][0])
				if not racing:
					city.hud.show_run("Sample Run", "%d/%d" % [job.got.count(true), job.got.size()], "Fly through the floating sample: %s" % jd.samples[i][0], false, HUD_TOP)
				if dp.distance_to(sp) < 1.6:
					job.carry = i
					job.hold = SAMPLE_MELT
					_temp[i].visible = false
					city.hud.play("hoop")
					city.toast("Got the %s. Back to Intern Moop before it melts!" % jd.samples[i][0])
		"smash":
			if not racing:
				city.hud.show_run("Destructive Testing", "%d/%d" % [int(job.n), int(jd.count)], "Break things. Anything. For science.", false, HUD_TOP)
			if int(job.n) >= int(jd.count):
				_finish_job()
		"census":
			var i = _nearest(jd.probes, job.done, dp)
			if i < 0:
				_finish_job()
				return
			var pp: Vector3 = jd.probes[i]
			_marker(pp, "PROBE %d/%d" % [job.done.count(true) + 1, job.done.size()])
			if dp.distance_to(pp) < 2.4:
				job.hold += delta
				city.prompt("candy_job", "Reading the probe...", job.hold / 1.0)
				if job.hold >= 1.0:
					job.hold = 0.0
					job.done[i] = true
					city.hud.play("hoop")
					city.toast("Probe read: %s. (%d/%d)" % [city.weather_name(), job.done.count(true), job.done.size()])
			else:
				job.hold = 0.0
				city.prompt("candy_job", "")


## The quiz: three answer hoops over the edge of the Observation Deck.
func _quiz_hoops() -> void:
	for i in 3:
		var hoop = MeshInstance3D.new()
		hoop.mesh = Trail.torus(1.6)
		hoop.material_override = Trail.mat("start")
		hoop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hoop.position = ANSWER_SPOTS[i]
		hoop.basis = Kit.up_basis(Vector3(0, 0, 1))
		add_child(hoop)
		var l = Label3D.new()
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.pixel_size = 0.012
		l.font_size = 64
		l.outline_size = 14
		l.position = Vector3(0, 0, -2.4)       # hoop space: its axis is +Y, "up" is -Z
		l.name = "answer"
		hoop.add_child(l)
		_temp.append(hoop)
	_quiz_labels()


func _quiz_labels() -> void:
	var q: Array = D.JOBS.quiz.questions[job.q]
	for i in 3:
		_temp[i].get_node("answer").text = "%s: %s" % ["ABC"[i], q[1][i]]
	say(_giver("quiz"), "Question %d. %s" % [job.q + 1, q[0]], 10.0)


func physics_tick(p0: Vector3, p1: Vector3) -> void:
	if job.get("id", "") != "quiz" or job.lock > 0.0:
		return
	for i in 3:
		var c: Vector3 = ANSWER_SPOTS[i]
		if Geometry3D.get_closest_point_to_segment(c, p0, p1).distance_to(c) > 1.7:
			continue
		var jd: Dictionary = D.JOBS.quiz
		job.lock = 2.0
		if i == int(jd.questions[job.q][2]):
			city.hud.play("hoop")
			job.q += 1
			if job.q >= jd.questions.size():
				_finish_job()
			else:
				city.toast("Correct!")
				_quiz_labels()
		else:
			city.hud.play("fail")
			var w: String = jd.wrong[job.n % jd.wrong.size()]
			job.n += 1
			say(_giver("quiz"), w, 4.0)
			city.toast("Prof. Zibbet: \"%s\"" % w)
		return


## candy_city.gd: a prop broke.
func on_break(_it: Dictionary) -> void:
	if job.get("id", "") == "smash":
		job.n = int(job.n) + 1
		city.st()["smash"] = int(job.n)
