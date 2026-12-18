extends Node3D
## Gumdrop Speedway: rival candy drones and probes that race you through
## the gumdrop hoops (candy_data.gd RIVALS / HOOPS). Built on the
## features/hoops tech: the hoop HUD (hoop_hud.gd: run panel, next-hoop
## marker, sounds) and the glowing "next" and "after" rings (hoop_look.gd); hoops
## count when the drone's path passes through them, in order.
##
## Fly up to a racer on its pad and press Interact. Beat it to the last
## hoop to win. Pay (docs/ECONOMY.md anti-farm rule): the first win pays the
## reward in full; after that only seconds beaten off your own best pay
## (3 crystals a second, capped at a third of the reward). Losing pays
## nothing, and neither does a win that is not a new best.

const HoopLook = preload("res://features/hoops/hoop_look.gd")
const D = preload("res://features/candy_city/candy_data.gd")
const Kit = preload("res://features/candy_city/candy_kit.gd")
const Trail = preload("res://features/hoops/trail.gd")
const HoopHud = preload("res://features/hoops/hoop_hud.gd")

const TALK_RANGE := 4.5
const HUD_TOP := 124.0        # the run panel sits under the HUD's toast line
const COUNTDOWN := 3.0
const ABORT_RANGE := 140.0
const REPEAT_PER_SECOND := 3.0

var city
var rivals: Array = []       # {d, node, label, home, phase}
var racing = null            # {r, pts, cum, next, time, dist, count, taunt}
var ring: MeshInstance3D
var ring_after: MeshInstance3D     # the hoop after the next one (hoop_look.gd "after")
var _near = null
var _t := 0.0

## Stats (tests).
var stat_last_result := ""
var stat_last_pay := 0


func _ready() -> void:
	var pads: Array = city.rival_pads()
	for i in D.RIVALS.size():
		var d: Dictionary = D.RIVALS[i]
		var node = Node3D.new()
		node.name = "rival_" + d.id
		var home: Vector3 = pads[i] + Vector3(0, 1.5, 0)
		node.position = home
		add_child(node)
		_build_rival(node, d)
		var label = Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.004
		label.font_size = 44
		label.outline_size = 10
		label.position.y = 1.0
		label.visibility_range_end = 45.0
		node.add_child(label)
		var r = {"d": d, "node": node, "label": label, "home": home, "phase": i * 1.7}
		rivals.append(r)
		_relabel(r)
	ring = MeshInstance3D.new()
	ring.mesh = Trail.torus(D.HOOP_RADIUS)
	ring.material_override = HoopLook.mat("next")
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)
	ring_after = MeshInstance3D.new()
	ring_after.mesh = Trail.torus(D.HOOP_RADIUS)
	ring_after.material_override = HoopLook.mat("after")
	ring_after.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring_after.visible = false
	add_child(ring_after)


func _build_rival(node: Node3D, d: Dictionary) -> void:
	var k = Kit.new(node)
	var c: Color = d.color
	if d.kind == "gummy":
		# A gummy bear with four rotors where its paws should be.
		k.sph(Vector3(0, 0, 0), Vector3(0.5, 0.42, 0.6), c)
		k.sph(Vector3(0, 0.12, 0.34), 0.19, c)
		for s in [-1.0, 1.0]:
			k.sph(Vector3(0.13 * s, 0.3, 0.34), 0.07, c)
			k.sph(Vector3(0.07 * s, 0.16, 0.5), 0.03, Color(0.08, 0.06, 0.06))
			for z in [-1.0, 1.0]:
				k.tube(Vector3(0.15 * s, 0, 0.15 * z), Vector3(0.42 * s, 0.05, 0.36 * z), 0.04, c.darkened(0.2))
				k.cyl(Vector3(0.42 * s, 0.07, 0.36 * z), 0.22, 0.02, Color(1, 1, 1, 0.35), false, "glass")
	else:
		# A lollipop probe: flies candy-first, stick trailing.
		k.sph(Vector3(0, 0, 0.1), 0.34, c)
		k.torus(Vector3(0, 0, 0.1), 0.36, Color(1, 1, 1), false, "candy", Basis(Vector3(1, 0, 0.4).normalized(), 0.6), false, 0.8)
		k.tube(Vector3(0, 0, -0.2), Vector3(0, 0, -0.95), 0.035, Color(1, 1, 1))
		k.sph(Vector3(0, 0, 0.42), 0.07, Color(0.3, 1, 0.9), false, "glow")
		k.tube(Vector3(0, 0.3, 0.1), Vector3(0, 0.6, 0.0), 0.012, Color(0.1, 0.1, 0.1))
		k.sph(Vector3(0, 0.62, 0.0), 0.04, Color(1, 0.3, 0.3), false, "glow")
		for s in [-1.0, 1.0]:
			k.cyl(Vector3(0.36 * s, 0.02, 0.05), 0.2, 0.02, Color(1, 1, 1, 0.35), false, "glass")
	k.commit()
	for c2 in node.get_children():
		if c2 is GeometryInstance3D:
			c2.visibility_range_end = 400.0


func best(id: String) -> float:
	return float(city.st().races.get(id, 0.0))


func _relabel(r: Dictionary) -> void:
	var b = best(r.d.id)
	r.label.text = "%s\n%s  ·  %s" % [r.d.name, r.d.title, ("best " + HoopHud.format_time(b)) if b > 0.0 else ("win %d crystals" % int(r.d.reward))]
	r.label.modulate = Color(0.75, 1.0, 0.6) if b > 0.0 else Color(1.0, 0.9, 0.5)


func sleep() -> void:
	if racing != null:
		_end("abort", "Race abandoned.")
	city.prompt("candy_race", "")


# --- Frame --------------------------------------------------------------------------

func tick(delta: float) -> void:
	_t += delta
	var dp: Vector3 = city.dpos()
	# Idle racers bob on their pads and watch you.
	for r in rivals:
		if racing != null and racing.r == r:
			continue
		var n: Node3D = r.node
		n.position = r.home + Vector3(0, sin(_t * 1.7 + r.phase) * 0.12, 0)
		var to = dp - n.position
		if to.length() < 30.0 and Vector2(to.x, to.z).length() > 0.5:
			n.rotation.y = lerp_angle(n.rotation.y, atan2(to.x, to.z), delta * 3.0)
	if racing != null:
		_run(delta, dp)
		return
	# Challenge prompt.
	_near = null
	var bd = TALK_RANGE
	for r in rivals:
		var dd = dp.distance_to(r.home)
		if dd < bd:
			bd = dd
			_near = r
	if _near == null:
		city.prompt("candy_race", "")
		return
	var d: Dictionary = _near.d
	var b = best(d.id)
	if b > 0.0:
		city.prompt("candy_race", "Press [interact] to race %s again: %s. Your best %s (only a new best pays)" % [d.name, d.title, HoopHud.format_time(b)])
	else:
		city.prompt("candy_race", "Press [interact] to race %s: %s, %d hoops. Win %d crystals" % [d.name, d.title, d.course.size(), int(d.reward)])
	if city.interact_pressed():
		start(_near)


func start(r: Dictionary) -> void:
	if racing != null:
		return
	var d: Dictionary = r.d
	var pts = [r.home]
	for i in d.course:
		pts.append(D.HOOPS[i])
	var cum = [0.0]
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + (pts[i] as Vector3).distance_to(pts[i - 1]))
	racing = {"r": r, "pts": pts, "cum": cum, "next": 1, "time": -COUNTDOWN, "dist": 0.0, "count": 3, "taunt": 0, "seg": 1}
	get_tree().call_group("run_ghosts", "run_begin", "candy_" + str(d.id), str(d.title))  # features/replay ghost
	city.prompt("candy_race", "")
	city.toast("%s: \"%s\"" % [d.name, d.hello])
	city.hud.play("start")
	_show_next()


func _show_next() -> void:
	var pts: Array = racing.pts
	var i: int = racing.next
	var c: Vector3 = pts[i]
	var from: Vector3 = pts[i - 1]
	ring.visible = true
	ring.position = c
	# And the one after it, as on every hoop course.
	ring_after.visible = i + 1 < pts.size()
	if ring_after.visible:
		var c2: Vector3 = pts[i + 1]
		ring_after.position = c2
		var n2 = c2 - c
		n2.y = 0.0
		ring_after.basis = Kit.up_basis(n2.normalized()) if n2.length() > 0.1 else Basis()
	var nrm = (c - from)
	nrm.y = 0.0
	ring.basis = Kit.up_basis(nrm.normalized()) if nrm.length() > 0.1 else Basis()
	city.hud.set_marker(city.to_world(c), "HOOP %d/%d" % [i, pts.size() - 1])


func _run(delta: float, dp: Vector3) -> void:
	var r: Dictionary = racing.r
	var d: Dictionary = r.d
	racing.time += delta
	var pts: Array = racing.pts
	var cum: Array = racing.cum
	var total: float = cum[cum.size() - 1]
	var title = "vs %s  ·  %s" % [d.name, d.title]
	if racing.time < 0.0:
		var c = int(ceil(-racing.time))
		if c != racing.count:
			racing.count = c
			city.hud.play("tick")
		city.hud.show_run(title, str(c), "Through the gumdrop hoops, in order. First to the last hoop wins.", true, HUD_TOP)
		return
	if racing.count != 0:
		racing.count = 0
		city.hud.play("start")
	# The rival flies the course at its pace (a soft launch off the line).
	racing.dist += float(d.pace) * clampf(0.35 + racing.time * 0.4, 0.35, 1.0) * delta
	var seg: int = racing.seg
	while seg < pts.size() - 1 and racing.dist > cum[seg]:
		seg += 1
		racing.taunt += 1
		if racing.taunt % 4 == 2 and seg > racing.next:
			city.toast("%s: \"%s\"" % [d.name, d.taunts[(racing.taunt / 4) % d.taunts.size()]])
	racing.seg = seg
	var a: Vector3 = pts[seg - 1]
	var b: Vector3 = pts[seg]
	var t = clampf((racing.dist - cum[seg - 1]) / maxf(cum[seg] - cum[seg - 1], 0.01), 0.0, 1.0)
	var n: Node3D = r.node
	var pos = a.lerp(b, t) + Vector3(0, sin(_t * 5.0) * 0.15, 0)
	var to = b - a
	n.position = pos
	if Vector2(to.x, to.z).length() > 0.2:
		n.rotation.y = lerp_angle(n.rotation.y, atan2(to.x, to.z), delta * 6.0)
	if racing.dist >= total:
		_end("lose", "%s: \"%s\"" % [d.name, d.lose])
		return
	# You.
	var next: int = racing.next
	var mine = cum[next - 1] + maxf(0.0, (cum[next] - cum[next - 1]) - dp.distance_to(pts[next]))
	var gap = mine - racing.dist
	var info = "Hoop %d of %d   ·   %s" % [next, pts.size() - 1, ("%d m ahead" % int(gap)) if gap >= 0.0 else ("%d m behind" % int(-gap))]
	city.hud.show_run(title, HoopHud.format_time(racing.time), info, gap < 0.0, HUD_TOP)
	if dp.distance_to(pts[next]) > ABORT_RANGE or city.drone.dead:
		_end("abort", "Race abandoned. %s goes back to the pad." % d.name)


## p0 -> p1: the drone's path this physics tick, city space.
func physics_tick(p0: Vector3, p1: Vector3) -> void:
	if racing == null or racing.time < 0.0:
		return
	var c: Vector3 = racing.pts[racing.next]
	if Geometry3D.get_closest_point_to_segment(c, p0, p1).distance_to(c) > D.HOOP_RADIUS + 0.15:
		return
	get_tree().call_group("run_ghosts", "run_gate", "candy_" + str(racing.r.d.id), racing.next - 1)
	racing.next += 1
	if racing.next >= racing.pts.size():
		_win()
		return
	city.hud.play("hoop")
	_show_next()


func _win() -> void:
	var r: Dictionary = racing.r
	var d: Dictionary = r.d
	var time: float = racing.time
	get_tree().call_group("run_ghosts", "run_finish", "candy_" + str(d.id), time)
	var old = best(d.id)
	var paid = 0
	var text: String
	if old <= 0.0:
		paid = int(d.reward)
		text = "You beat %s in %s! +%d crystals." % [d.name, HoopHud.format_time(time), paid]
	elif time < old:
		paid = mini(int(ceil((old - time) * REPEAT_PER_SECOND)), int(d.reward) / 3)
		text = "New best against %s: %s (was %s). +%d crystals." % [d.name, HoopHud.format_time(time), HoopHud.format_time(old), paid]
	else:
		text = "You beat %s again in %s. Best is still %s: no pay this time." % [d.name, HoopHud.format_time(time), HoopHud.format_time(old)]
	if old <= 0.0 or time < old:
		city.st().races[d.id] = snappedf(time, 0.01)
	city.pay(paid)
	city.save_soon()
	stat_last_pay = paid
	city.toast("%s: \"%s\"" % [d.name, d.win])
	_end("win", text)


func _end(result: String, text: String) -> void:
	var r: Dictionary = racing.r
	stat_last_result = result
	get_tree().call_group("run_ghosts", "run_cancel", "candy_" + str(r.d.id))
	racing = null
	ring.visible = false
	ring_after.visible = false
	city.hud.hide_run()
	city.hud.clear_marker()
	city.hud.play("finish" if result == "win" else "fail")
	city.hud.toast(text, 6.0)
	city.toast(text)
	r.node.position = r.home
	_relabel(r)
