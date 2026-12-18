extends Node
## Journal provider (group "journal_provider", see journal.gd) for the Glonk
## research jobs in the Sky City (features/candy_city/candy_folk.gd). Listed
## once the pilot has met the Glonk (or done a job). Tracked, a job points at
## a log-cabin portal while the drone is below the city, then at the
## researcher who gives it, then (while it runs) at the job's own marker.
## A job is done once it has paid (candy_city's saved "jobs").

const D = preload("res://features/candy_city/candy_data.gd")

const CITY_OFFSET := Vector3(0, 450, 0)   # candy_data.gd: world = city + this
const CITY_FLOOR := 300.0                 # above this the drone is up at the city


func _ready() -> void:
	add_to_group("journal_provider")


func journal_source() -> String:
	return "candy"


func _drone():
	var j = get_parent()
	return j._drone() if j != null and j.has_method("_drone") else null


func _done() -> Dictionary:
	var d = _drone()
	var c = d.inventory.get("candy_city") if d != null else null
	var jobs = c.get("jobs") if c is Dictionary else null
	return jobs if jobs is Dictionary else {}


func _folk():
	var city = get_tree().get_first_node_in_group("candy_city")
	var f = city.get("folk") if city != null else null
	return f if f != null and is_instance_valid(f) else null


func _running() -> String:
	var f = _folk()
	return str(f.job.get("id", "")) if f != null and f.get("job") is Dictionary else ""


func _met() -> bool:
	if not _done().is_empty() or _running() != "":
		return true
	var s = get_tree().get_first_node_in_group("story")
	return s != null and s.has_method("step_passed") and s.step_passed("meet_glonk")


func _giver(id: String) -> Dictionary:
	for f in D.FOLK:
		if str(f.job) == id:
			return f
	return {}


func journal_title(id: String) -> String:
	return str(D.JOBS[id].title) if D.JOBS.has(id) else ""


func journal_entries() -> Array:
	var out = []
	if _drone() == null or not _met():
		return out
	var done = _done()
	var run = _running()
	for id in D.JOBS:
		if done.has(id):
			continue
		var jd: Dictionary = D.JOBS[id]
		var g = _giver(id)
		var who = str(g.get("name", "a Glonk"))
		var state = "active" if id == run else "available"
		var step = "Under way" if state == "active" else "Talk to " + who
		var L = ["[b]%s[/b]" % jd.title,
			"[color=#889999]A Glonk research job from %s, in the city in the sky. Pays %d crystals, once.[/color]" % [who, int(jd.pay)], ""]
		if state == "active":
			L.append("[color=#ffd24d]  >  %s[/color]" % _busy())
		else:
			L.append("[color=#5fe0ff]  !  Talk to %s to start it.[/color]" % who)
			L.append("[color=#c8d0d8]      \"%s\"[/color]" % str(jd.ask))
		L.append("[color=#889999]Only one research job runs at a time: talking to another researcher switches job.[/color]")
		out.append({"id": id, "title": str(jd.title), "state": state, "step": step, "detail": "\n".join(L), "trackable": true})
	return out


func _busy() -> String:
	var f = _folk()
	if f != null and f.has_method("_busy_text") and not f.job.is_empty():
		return str(f._busy_text())
	return "Under way."


func _cabin():
	var w = get_parent().ui.world if get_parent() != null and get_parent().get("ui") != null else null
	var cabins = w.get_node_or_null("cabins") if w != null else null
	var d = _drone()
	if cabins == null or d == null or not cabins.has_method("get_site_positions"):
		return null
	var best = null
	var bd = INF
	for p in cabins.get_site_positions():
		var dd = d.global_position.distance_to(p)
		if dd < bd:
			bd = dd
			best = p
	return best + Vector3(0, 2, 0) if best != null else null


func journal_goal(id: String) -> Dictionary:
	var d = _drone()
	if d == null or not D.JOBS.has(id):
		return {"state": "gone"}
	if _done().has(id):
		return {"state": "done"}
	var jd: Dictionary = D.JOBS[id]
	var g = _giver(id)
	var who = str(g.get("name", "a Glonk"))
	var out = {"state": "available", "head": "RESEARCH JOB  ·  " + str(jd.title).to_upper(), "title": "Talk to " + who,
		"detail": "%s has a research job for you (%d crystals)." % [who, int(jd.pay)], "target": null, "label": who, "replaces": []}
	if d.global_position.y < CITY_FLOOR:
		out.title = "Go up to the city in the sky"
		out.detail = "Fly into a log cabin's portal, then find %s." % who
		var c = _cabin()
		if c != null:
			out.target = c
			out.label = "Portal cabin"
		return out
	if _running() == id:
		out.state = "active"
		out.title = str(jd.title)
		out.detail = _busy()
		var f = _folk()
		if f != null and f.get("marker_at") is Vector3:
			out.target = f.city.to_world(f.marker_at) if f.get("city") != null else f.marker_at + CITY_OFFSET
			out.label = str(f.marker_text) if str(f.marker_text) != "" else str(jd.title)
		return out
	if not g.is_empty():
		out.target = g.pos + CITY_OFFSET + Vector3(0, 1.5, 0)
	return out
