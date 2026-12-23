extends CanvasLayer
## The dogfight HUD, drawn over the game's own: arena hit points and shield,
## gun heat (where the gun overheats), pickups in effect, name tags and health bars over the other whoops, an
## arrow to the nearest one off screen, the standings, the countdown, pickup
## names, who-knocked-out-whom, hit direction, and what a pilot "says".
## (The clock and the score line are on the game's own activity card.)

const Data = preload("res://features/dogfight/arena_data.gd")
const UiTheme = preload("res://features/frontend/ui_theme.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

var arena = null
var view: Control
var font: Font
var bold: Font
var _hit_t := 0.0
var _hit_dir := Vector3.ZERO
var _hp_shown := 100.0
var _lock_t := 0.0            # seconds left of the word by the crosshair when the gun has just locked
var _was_locked := false


func _ready() -> void:
	layer = 12
	view = Control.new()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.draw.connect(_draw_hud)
	add_child(view)
	font = ThemeDB.fallback_font
	bold = UiTheme.bold_font()
	if bold == null:
		bold = font


func hit_from(world_pos: Vector3) -> void:
	_hit_t = 0.5
	_hit_dir = world_pos


func _process(delta: float) -> void:
	_hit_t = maxf(0.0, _hit_t - delta)
	var show = arena != null and arena.state in ["countdown", "fight", "round_end", "over"] and arena.seat != null
	if show and arena.drone != null and arena.drone.has_method("is_paused") and arena.drone.is_paused():
		show = false
	if view.visible != show:
		view.visible = show
	if show:
		var locked: bool = arena.seat.overheated and arena.seat.alive
		if locked and not _was_locked:
			_lock_t = 1.2
		_was_locked = locked
		_lock_t = maxf(0.0, _lock_t - delta) if locked else 0.0
		view.queue_redraw()


func _text(pos: Vector2, text: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, f: Font = null, trim := false) -> void:
	var ft = f if f != null else bold
	var p = pos
	if align == HORIZONTAL_ALIGNMENT_CENTER and width < 0.0:
		width = 1200.0
		p.x -= 600.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT and width < 0.0:
		width = 600.0
		p.x -= 600.0
	if trim and width > 0.0:
		# Cut to fit, with an ellipsis (draw_string would clip mid-letter).
		var t = text
		while t.length() > 1 and ft.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
			t = t.left(t.length() - 1)
		if t != text:
			text = t.strip_edges() + "…"
	view.draw_string_outline(ft, p, text, align, width, size, maxi(4, size / 5), Color(0, 0, 0, 0.75 * col.a))
	view.draw_string(ft, p, text, align, width, size, col)


func _bar(r: Rect2, frac: float, col: Color, back := Color(0, 0, 0, 0.55)) -> void:
	view.draw_rect(r.grow(2.0), back)
	if frac > 0.0:
		view.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(frac, 0.0, 1.0), r.size.y)), col)


func _draw_hud() -> void:
	var a = arena
	if a == null or a.seat == null:
		return
	var size = view.get_viewport_rect().size
	var k = size.y / 1080.0
	var seat = a.seat
	var cam: Camera3D = view.get_viewport().get_camera_3d()
	# --- Tags over the other whoops, and an arrow to the nearest one off screen.
	var nearest = null
	var nearest_d = INF
	if cam != null:
		for f in a.fighters:
			if f == seat:
				continue
			var wp: Vector3 = f.pos() + Vector3(0, 0.55, 0)
			var d = cam.global_position.distance_to(wp)
			var on_screen = false
			if not cam.is_position_behind(wp):
				var sp = cam.unproject_position(wp)
				if sp.x > 40 and sp.x < size.x - 40 and sp.y > 40 and sp.y < size.y - 40:
					on_screen = true
					var al = clampf(1.4 - d / 40.0, 0.45, 1.0)
					var w = 84.0 * k
					_text(sp + Vector2(0, -14.0 * k), f.display if f.alive else f.display + "  (down)", int(17 * k), Color(f.color.r, f.color.g, f.color.b, al), HORIZONTAL_ALIGNMENT_CENTER)
					if f.alive:
						_bar(Rect2(sp.x - w * 0.5, sp.y - 8.0 * k, w, 6.0 * k), f.hp / f.max_hp, Color(f.color.r, f.color.g, f.color.b, al))
						if f.shield > 0:
							for i in f.shield:
								view.draw_circle(Vector2(sp.x - w * 0.5 + 6.0 * k + i * 12.0 * k, sp.y + 6.0 * k), 4.0 * k, Color(0.3, 0.9, 1.0, al))
						if a.shuttle_holder == f:
							_text(sp + Vector2(0, -36.0 * k), "SHUTTLE", int(16 * k), Color(1.0, 0.85, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
			if f.alive and seat.enemy_of(f) and not on_screen and d < nearest_d:
				nearest_d = d
				nearest = f
		if nearest != null and seat.alive:
			var local = cam.global_transform.affine_inverse() * nearest.pos()
			var dir = Vector2(local.x, -local.y)
			if dir.length() < 0.001:
				dir = Vector2(0, 1)
			dir = dir.normalized()
			var c = size * 0.5 + dir * minf(size.y * 0.42, 440.0 * k)
			var side = Vector2(-dir.y, dir.x)
			var pts = PackedVector2Array([c + dir * 22.0 * k, c - dir * 10.0 * k + side * 15.0 * k, c - dir * 10.0 * k - side * 15.0 * k])
			view.draw_colored_polygon(pts, Color(0, 0, 0, 0.6))
			var inner = PackedVector2Array([c + dir * 17.0 * k, c - dir * 7.0 * k + side * 11.0 * k, c - dir * 7.0 * k - side * 11.0 * k])
			view.draw_colored_polygon(inner, nearest.color)
			# (Its name goes behind the arrow, or under it when the arrow points sideways and the name would run into it.)
			var name_at = c - dir * 34.0 * k + Vector2(0, 6.0 * k) if absf(dir.x) < 0.6 else c + Vector2(0, 40.0 * k)
			_text(name_at, "%s  %d m" % [nearest.display, int(nearest_d)], int(15 * k), nearest.color, HORIZONTAL_ALIGNMENT_CENTER)
		# The hoop / the shuttle, as an on-screen marker.
		var mark = null
		var mark_text = ""
		if a.format == "king":
			mark = a.global_position + a.zone_centre
			mark_text = "HOOP"
			if a.zone_contested:
				mark_text = "HOOP: contested"
			elif a.zone_owner != null:
				mark_text = "HOOP: " + ("yours" if a.zone_owner == seat else a.zone_owner.display)
		elif a.format == "tag" and a.shuttle_holder == null:
			mark = a.shuttle_pos
			mark_text = "SHUTTLE"
		if mark != null and not cam.is_position_behind(mark):
			var sp = cam.unproject_position(mark)
			var col = Color(1.0, 0.85, 0.3)
			var r = 9.0 * k
			view.draw_colored_polygon(PackedVector2Array([sp + Vector2(0, -r), sp + Vector2(r, 0), sp + Vector2(0, r), sp + Vector2(-r, 0)]), col)
			_text(sp + Vector2(0, -16.0 * k), "%s  %d m" % [mark_text, int(cam.global_position.distance_to(mark))], int(16 * k), col, HORIZONTAL_ALIGNMENT_CENTER)
	# --- Hit points, bottom left.
	_hp_shown = lerpf(_hp_shown, seat.hp, 0.25)
	var frac = _hp_shown / seat.max_hp
	var hp_col = Color(0.4, 0.95, 0.55).lerp(Color(1.0, 0.35, 0.28), clampf(1.0 - frac * 1.4 + 0.2, 0.0, 1.0))
	var x0 = 60.0 * k
	var y0 = size.y - 168.0 * k
	_text(Vector2(x0, y0 - 10.0 * k), "ARENA HP", int(18 * k), Color(0.8, 0.84, 0.88))
	_text(Vector2(x0 + 360.0 * k, y0 - 10.0 * k), str(int(ceil(seat.hp))), int(26 * k), hp_col, HORIZONTAL_ALIGNMENT_RIGHT)
	_bar(Rect2(x0, y0, 360.0 * k, 16.0 * k), frac, hp_col)
	for i in seat.shield:
		view.draw_circle(Vector2(x0 + 10.0 * k + i * 24.0 * k, y0 + 34.0 * k), 8.0 * k, Color(0.3, 0.9, 1.0))
		view.draw_arc(Vector2(x0 + 10.0 * k + i * 24.0 * k, y0 + 34.0 * k), 8.0 * k, 0.0, TAU, 16, Color(1, 1, 1, 0.8), 1.5 * k)
	if seat.protect > 0.0 and seat.alive:
		_text(Vector2(x0 + 380.0 * k, y0 + 14.0 * k), "JUST LAUNCHED", int(16 * k), Color(1.0, 0.85, 0.35))
	# --- Gun heat (venues whose gun overheats): a row with the hit points, out of the middle of the view.
	var py = y0 - 52.0 * k
	var heat_max = float(a.rules.heat_max)
	var heat_on = heat_max > 0.0 and seat.alive and a.format != "free"
	var hf = clampf(seat.heat / heat_max, 0.0, 1.0) if heat_on else 0.0
	var free_fire = heat_on and bool(a.rules.rapid_cools) and seat.fx.has("rapid")
	var hcol = Color(0.45, 0.9, 1.0) if free_fire else Color(0.5, 0.95, 0.55).lerp(Color(1.0, 0.8, 0.2), clampf(hf * 2.0, 0.0, 1.0)).lerp(Color(1.0, 0.3, 0.2), clampf(hf * 3.0 - 2.0, 0.0, 1.0))
	var locked = heat_on and seat.overheated
	var blink = 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.02)
	if locked:
		hcol = Color(1.0, 0.25, 0.17)
	if heat_on:
		var hr = Rect2(x0, py, 360.0 * k, 9.0 * k)
		var state = "%d / %d" % [int(round(seat.heat)), int(heat_max)]
		if locked:
			state = "LOCKED  %.1f s" % seat.heat_wait()
		elif free_fire:
			state = "no heat"
		elif hf > 0.7:
			state = "HOT: ease off"
		_text(Vector2(x0, py - 7.0 * k), "GUN HEAT", int(18 * k), Color(0.8, 0.84, 0.88))
		_text(Vector2(x0 + 360.0 * k, py - 7.0 * k), state, int(18 * k), Color(hcol.r, hcol.g, hcol.b, blink if locked else 1.0), HORIZONTAL_ALIGNMENT_RIGHT)
		_bar(hr, 1.0 if free_fire else hf, hcol)
		# Where a locked gun comes back, and one tick per round.
		for i in range(1, int(heat_max)):
			view.draw_rect(Rect2(hr.position.x + hr.size.x * i / heat_max - 0.5, hr.position.y, 1.0, hr.size.y), Color(0, 0, 0, 0.35))
		var rx = hr.position.x + hr.size.x * float(a.rules.heat_resume) / heat_max
		view.draw_rect(Rect2(rx - 1.0 * k, hr.position.y - 3.0 * k, 2.0 * k, hr.size.y + 6.0 * k), Color(1, 1, 1, 0.75))
		py -= 44.0 * k
		# ... and by the crosshair, only as much as matters: its ring takes the heat's colour as the gun
		# gets hot, and turns red (with a word, briefly) while the gun is locked.
		var c = a.drone.gun.hit_marker.centre() if is_instance_valid(a.drone) and a.drone.gun != null else size * 0.5
		if locked:
			view.draw_arc(c, 13.0 * k, 0.0, TAU, 32, Color(1.0, 0.25, 0.17, blink), maxf(2.0, 2.5 * k), true)
			# The ring closes again as the gun cools toward the mark where it comes back.
			var span = maxf(heat_max - float(a.rules.heat_resume), 0.001)
			var left = clampf((seat.heat - float(a.rules.heat_resume)) / span, 0.0, 1.0)
			view.draw_arc(c, 19.0 * k, -PI * 0.5, -PI * 0.5 + TAU * left, 32, Color(1.0, 0.25, 0.17, 0.7), maxf(1.5, 2.0 * k), true)
			if _lock_t > 0.0:
				_text(c + Vector2(0, 46.0 * k), "OVERHEATED", int(16 * k), Color(1.0, 0.3, 0.2, clampf(_lock_t * 3.0, 0.0, 1.0)), HORIZONTAL_ALIGNMENT_CENTER)
		elif hf > 0.4 and not free_fire:
			var al = clampf((hf - 0.4) / 0.4, 0.0, 1.0)
			view.draw_arc(c, 13.0 * k, 0.0, TAU, 32, Color(hcol.r, hcol.g, hcol.b, 0.85 * al), maxf(1.5, 2.0 * k), true)
			view.draw_arc(c, 19.0 * k, -PI * 0.5, -PI * 0.5 + TAU * hf, 32, Color(hcol.r, hcol.g, hcol.b, 0.6 * al), maxf(1.5, 2.0 * k), true)
	# --- Pickups in effect, stacked above that. A row shows what is left of it in whatever it is counted
	# in: seconds, or (a POWERUPS row with `shots`) trigger pulls.
	var rows = []
	for id in seat.fx:
		var info: Dictionary = Data.POWERUPS.get(id, {})
		if info.is_empty():
			continue
		var left = float(seat.fx[id])
		var full = float(info.get("shots", info.get("time", 0.0)))
		var left_text = "x%d" % int(ceil(left)) if info.has("shots") else "%d s" % int(ceil(left))
		if id == "shield":
			left_text = "%d hits  %s" % [seat.shield, left_text]
		rows.append([str(info.name), left / maxf(full, 0.1), info.color, left_text, a.pickup_desc(id)])
	if seat.seekers > 0:
		rows.append(["SEEKERS", float(seat.seekers) / Data.SEEKER_AMMO, Data.POWERUPS.seeker.color, "x%d" % seat.seekers, "Your next rounds hunt"])
	for r in rows:
		var name_w = bold.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, int(18 * k)).x
		var left_w = bold.get_string_size(r[3], HORIZONTAL_ALIGNMENT_LEFT, -1, int(16 * k)).x
		_text(Vector2(x0, py - 6.0 * k), r[0], int(18 * k), r[2])
		# (What it does, in the room between its name and what is left of it.)
		var room = 360.0 * k - name_w - left_w - 24.0 * k
		if room > 60.0 * k:
			_text(Vector2(x0 + 12.0 * k + name_w, py - 6.0 * k), r[4], int(14 * k), Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_LEFT, room, font, true)
		_text(Vector2(x0 + 360.0 * k, py - 6.0 * k), r[3], int(16 * k), Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_RIGHT)
		_bar(Rect2(x0, py, 360.0 * k, 7.0 * k), r[1], r[2])
		py -= 40.0 * k
	var stack_top = py + 10.0 * k        # the left column above this is free
	# --- Standings, left.
	var sy_end = 0.0
	if a.format in ["ffa", "king", "tag", "exhibition", "survival", "team"]:
		var list = a.fighters.duplicate()
		var by_score = a.format in ["king", "tag"]
		list.sort_custom(func(p, q): return (p.score > q.score) if by_score else (p.kos > q.kos))
		var sy = 330.0 * k
		var shown = 0
		for f in list:
			if shown >= 5:
				break
			if a.format in ["survival", "team"] and f != seat:
				continue
			shown += 1
			view.draw_rect(Rect2(x0, sy - 15.0 * k, 12.0 * k, 16.0 * k), f.color)
			var val = str(int(f.score)) if by_score else str(f.kos)
			_text(Vector2(x0 + 22.0 * k, sy), f.display, int(18 * k), Color(1, 1, 1) if f == seat else Color(0.85, 0.88, 0.92))
			_text(Vector2(x0 + 260.0 * k, sy), val, int(20 * k), Color(1.0, 0.82, 0.3), HORIZONTAL_ALIGNMENT_RIGHT)
			if a.format == "exhibition" and f != seat:
				# their launches, as small pips after the score
				var nl = a.launches_of(f)
				for i in maxi(nl, 0):
					view.draw_circle(Vector2(x0 + 276.0 * k + i * 13.0 * k, sy - 7.0 * k), 4.0 * k, f.color)
				if nl <= 0:
					_text(Vector2(x0 + 270.0 * k, sy), "out", int(14 * k), Color(1.0, 0.5, 0.4))
				elif not f.alive:
					_text(Vector2(x0 + 320.0 * k, sy), "down", int(14 * k), Color(1.0, 0.5, 0.4))
			elif not f.alive:
				_text(Vector2(x0 + 270.0 * k, sy), "down", int(14 * k), Color(1.0, 0.5, 0.4))
			sy += 28.0 * k
		if a.format in ["survival", "team", "exhibition"]:
			_text(Vector2(x0, sy + 6.0 * k), "Launches left", int(16 * k), Color(0.8, 0.84, 0.88))
			for i in maxi(a.lives_left, 0):
				view.draw_circle(Vector2(x0 + 150.0 * k + i * 22.0 * k, sy), 7.0 * k, Color(1.0, 0.85, 0.35))
			sy += 28.0 * k
		sy_end = sy
	elif a.format == "duel":
		var sy = 330.0 * k
		for row in [[seat, a.seat_rounds], [a.fighters[1] if a.fighters.size() > 1 else seat, a.foe_rounds]]:
			var f = row[0]
			view.draw_rect(Rect2(x0, sy - 15.0 * k, 12.0 * k, 16.0 * k), f.color)
			_text(Vector2(x0 + 22.0 * k, sy), f.display, int(18 * k), Color(1, 1, 1))
			for i in int(a.level.get("target", 2)):
				var c = Vector2(x0 + 190.0 * k + i * 22.0 * k, sy - 7.0 * k)
				if i < int(row[1]):
					view.draw_circle(c, 7.0 * k, Color(1.0, 0.82, 0.3))
				else:
					view.draw_arc(c, 7.0 * k, 0.0, TAU, 16, Color(1, 1, 1, 0.6), 1.5 * k)
			sy += 28.0 * k
		sy_end = sy
	# --- Who knocked out whom: under the standings, and never down into the pickup rows.
	var fy = maxf(470.0 * k, sy_end + 34.0 * k)
	for e in a.feed:
		if fy > stack_top - 8.0 * k:
			break
		_text(Vector2(x0, fy), e[0], int(16 * k), Color(e[1].r, e[1].g, e[1].b, clampf(e[2], 0.0, 1.0)))
		fy += 24.0 * k
	# --- What a pilot says.
	if not a.speech.is_empty():
		var al = clampf(a.speech[3], 0.0, 1.0)
		var w = 900.0 * k
		var box = Rect2(size.x * 0.5 - w * 0.5, size.y - 250.0 * k, w, 64.0 * k)
		view.draw_rect(box, Color(0.02, 0.04, 0.07, 0.6 * al))
		view.draw_rect(Rect2(box.position, Vector2(5.0 * k, box.size.y)), Color(a.speech[2].r, a.speech[2].g, a.speech[2].b, al))
		_text(box.position + Vector2(18.0 * k, 24.0 * k), a.speech[0], int(16 * k), Color(a.speech[2].r, a.speech[2].g, a.speech[2].b, al))
		_text(box.position + Vector2(18.0 * k, 50.0 * k), a.speech[1], int(19 * k), Color(1, 1, 1, al), HORIZONTAL_ALIGNMENT_LEFT, w - 30.0 * k, font)
	# --- Pickup name.
	if not a.toast.is_empty():
		var al = clampf(a.toast[3] * 2.0, 0.0, 1.0)
		var c: Color = a.toast[2]
		_text(Vector2(size.x * 0.5, size.y * 0.68), a.toast[0], int(40 * k), Color(c.r, c.g, c.b, al), HORIZONTAL_ALIGNMENT_CENTER)
		_text(Vector2(size.x * 0.5, size.y * 0.68 + 30.0 * k), a.toast[1], int(20 * k), Color(1, 1, 1, al), HORIZONTAL_ALIGNMENT_CENTER)
	# --- Countdown and the other big words.
	if a.big_t > 0.0 and a.big_text != "":
		var al = clampf(a.big_t * 3.0, 0.0, 1.0)
		var big = a.big_text.length() <= 1
		_text(Vector2(size.x * 0.5, size.y * 0.36), a.big_text, int((150 if big else 84) * k), Color(1.0, 0.85, 0.35, al), HORIZONTAL_ALIGNMENT_CENTER)
	if a.state == "countdown" and a.format != "free":
		_text(Vector2(size.x * 0.5, size.y * 0.44), Prompts.fmt("[fire] shoots.  Fly through the glowing shapes to pick them up." if heat_max <= 0.0 else "[fire] shoots, and the gun heats up: short bursts.  The glowing shapes are worth the trip."), int(20 * k), Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_CENTER, -1.0, font)
	if a.format == "free" and a.state == "fight":
		_text(Vector2(size.x * 0.5, size.y - 290.0 * k), "Free flight: fly into the green EXIT when you are done.", int(20 * k), Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, -1.0, font)
	if not seat.alive and a.state == "fight" and a.format != "duel":
		_text(Vector2(size.x * 0.5, size.y * 0.5), "Relaunching in %d" % int(ceil(seat.down_t)), int(28 * k), Color(1, 1, 1, 0.9), HORIZONTAL_ALIGNMENT_CENTER)
	if seat.stun > 0.0 and seat.alive:
		_text(Vector2(size.x * 0.5, size.y * 0.58), "SCRAMBLED", int(30 * k), Color(0.7, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	if a.dark > 0.5:
		_text(Vector2(size.x * 0.5, 262.0 * k), "LIGHTS OUT", int(20 * k), Color(0.3, 1.0, 1.0, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	# --- Being hit: red edges and a wedge toward whoever did it.
	if _hit_t > 0.0:
		var al = _hit_t / 0.5
		var e = 46.0 * k
		var red = Color(1.0, 0.15, 0.1, 0.35 * al)
		view.draw_rect(Rect2(0, 0, size.x, e), red)
		view.draw_rect(Rect2(0, size.y - e, size.x, e), red)
		view.draw_rect(Rect2(0, e, e, size.y - 2 * e), red)
		view.draw_rect(Rect2(size.x - e, e, e, size.y - 2 * e), red)
		if cam != null:
			var local = cam.global_transform.affine_inverse() * _hit_dir
			var dir = Vector2(local.x, local.z)
			if dir.length() > 0.001:
				dir = dir.normalized()
				var c = size * 0.5 + dir * 150.0 * k
				var side = Vector2(-dir.y, dir.x)
				view.draw_colored_polygon(PackedVector2Array([c + dir * 26.0 * k, c + side * 34.0 * k, c - side * 34.0 * k]), Color(1.0, 0.25, 0.2, 0.8 * al))
