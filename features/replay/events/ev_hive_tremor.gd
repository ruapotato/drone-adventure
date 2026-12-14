extends "res://features/replay/event_base.gd"
## Hive tremor: the hive shudders and a rift cracks open in the chamber you
## are in, a temporary shortcut to another chamber you could already reach
## (never past a signal lock that is still shut). Both ends work until the
## rift seals. Riding it once is what pays.

const HiveLayout = preload("res://features/hive/hive_layout.gd")
const RIFT_R := 1.5
const SKIP := ["heart", "balcony", "stash", "campsite"]

var ends: Array = []          # [Vector3, Vector3]
var names: Array = []
var used := 0
var _cool := 0.0
var _spin: Array = []


func _init() -> void:
	title = "Hive tremor"
	announce = "Valley event: the hive shudders. A rift has cracked open close by. It will not last."
	detail = "Fly into the glowing rift: a shortcut across the hive until it seals. Mind your video signal on the far side."
	label = "Tremor rift"
	win_text = "The rift sealed behind you. Fastest commute in the hive."
	duration = 170.0
	base_pay = 40
	engage_radius = 40.0


func _open_tier() -> int:
	var hive = get_tree().get_first_node_in_group("hive")
	var gates = hive.get("gates") if hive != null else null
	var t = 0
	if gates != null and gates.has_method("layer_open"):
		for l in [2, 3]:
			if gates.layer_open(l):
				t = l - 1
			else:
				break
	return t


func _mouth(ch: String) -> Vector3:
	var c: Dictionary = HiveLayout.CHAMBERS[ch]
	return Vector3(c.c.x + c.r.x * 0.4, float(c.floor) + minf(3.0, c.r.y * 0.5), c.c.z + c.r.z * 0.2)


func setup() -> bool:
	var dp = dpos()
	# Only for a pilot who is actually down there. The mouth chamber's centre
	# is within 70 m of the town above it, so this used to crack open while the
	# pilot was on the surface, with a timer nobody could make.
	if dp.y > HiveLayout.HIVE_TOP:
		return false
	var here = ""
	var best = 70.0
	for ch in HiveLayout.CHAMBERS:
		var d = (HiveLayout.CHAMBERS[ch].c as Vector3).distance_to(dp)
		if d < best and not (ch in SKIP):
			best = d
			here = ch
	if here == "":
		return false
	var max_tier = mini(_open_tier(), int(HiveLayout.CHAMBERS[here].tier))
	var options = []
	for ch in HiveLayout.CHAMBERS:
		var c: Dictionary = HiveLayout.CHAMBERS[ch]
		if ch == here or ch in SKIP or int(c.tier) > max_tier:
			continue
		if (c.c as Vector3).distance_to(HiveLayout.CHAMBERS[here].c) > 90.0:
			options.append(ch)
	if options.is_empty():
		return false
	var there: String = options[rng.randi() % options.size()]
	ends = [_mouth(here), _mouth(there)]
	names = [str(HiveLayout.CHAMBERS[here].name), str(HiveLayout.CHAMBERS[there].name)]
	for i in 2:
		var n = Node3D.new()
		add_child(n)
		n.global_position = ends[i]
		var r = part(n, ring(RIFT_R, 0.1), Vector3.ZERO, mat(Color(0.7, 0.4, 1.0), 3.0, true), Vector3(90, 0, 0))
		_spin.append(r)
		part(n, cyl(RIFT_R, RIFT_R, 0.04), Vector3.ZERO, mat(Color(0.6, 0.3, 1.0, 0.3), 2.0, true), Vector3(90, 0, 0))
		var l = OmniLight3D.new()
		l.light_color = Color(0.7, 0.4, 1.0)
		l.omni_range = 12.0
		l.light_energy = 2.0
		l.shadow_enabled = false
		n.add_child(l)
		tag(n, "TREMOR RIFT\nto %s" % names[1 - i], Vector3(0, RIFT_R + 0.7, 0), Color(0.85, 0.7, 1.0), 40.0)
	marker = ends[0]
	return true


func tick(delta: float) -> void:
	for r in _spin:
		r.rotation.z += delta * 1.5
	_cool -= delta
	if used > 0:
		progress = "Ridden! Your reward comes when the rift seals. Both ends stay open until then."
	else:
		progress = "Rift to %s   ·   seals in %s" % [names[1], fmt_time(time_left)]
	if _cool > 0.0:
		return
	for i in 2:
		if dist_to(ends[i]) < RIFT_R * 0.85:
			var out: Vector3 = ends[1 - i]
			drone.global_position = out + Vector3(0, 0, 2.6)
			drone.linear_velocity = Vector3.ZERO
			drone.angular_velocity = Vector3.ZERO
			_cool = 2.5
			used += 1
			marker = ends[i]
			replay.toast("Through the rift: %s.%s" % [names[1 - i], " That counts: the reward comes when the rift seals." if used == 1 else ""], 4.0)
			break


## The rift sealing is the end of it either way; it only pays if you rode it.
func timeout() -> void:
	if used > 0:
		succeed()
	else:
		director.finish("timeout", "The rift has sealed.")
