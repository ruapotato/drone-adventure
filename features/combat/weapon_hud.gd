extends CanvasLayer
## Which weapon is selected, bottom left: a coloured chip, the name, how to
## change it on the device in use ("D-pad < >" or "Q / R"), and the weapon's
## own status line (claw: what it holds; shock pulse: charge; darts: how many are hunting).
##
## On every switch (and when a weapon is granted) the whole list of owned
## weapons is shown above it for STRIP_TIME seconds, the selected one
## highlighted, with one line saying what it does.
##
## Hidden while paused, dead or in a shop, like the crosshair. Drawn in the
## project's 1920x1080 canvas (stretch mode canvas_items scales it), clear of
## the compass / keyboard stick gauge (bottom centre) and the power and
## crystal read-outs (bottom right). Redraws only when something changed.
##
## Created by gun.gd.

const Weapons = preload("res://features/combat/weapons.gd")
const Prompts = preload("res://features/frontend/prompts.gd")

const STRIP_TIME := 3.0
const X := 24.0
const CHIP_W := 380.0
const CHIP_H := 64.0
const ROW_H := 36.0
const BG := Color(0.02, 0.04, 0.07, 0.6)

var gun
var drone
var root: Control
var _sig := ""
var _strip_a := 0.0


func setup(g, d) -> void:
	gun = g
	drone = d


func _ready() -> void:
	layer = 7
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.draw.connect(_draw_hud)
	add_child(root)


func strip_left() -> float:
	if drone == null or not drone.has_meta("weapon_switched"):
		return 0.0
	return STRIP_TIME - (Time.get_ticks_msec() - int(drone.get_meta("weapon_switched"))) / 1000.0


func _status(id: String) -> String:
	match id:
		"claw":
			return gun.claw.status()
		"shock_pulse":
			return gun.shock.status()
		"homing_darts":
			return gun.darts.status()
	return ""


func _process(_delta: float) -> void:
	if drone == null or not is_instance_valid(drone) or drone.inventory == null:
		return
	var show = not drone.dead and not drone.is_paused() and drone.process_mode != Node.PROCESS_MODE_DISABLED
	if root.visible != show:
		root.visible = show
	if not show:
		return
	var id = Weapons.current(drone)
	var left = strip_left()
	_strip_a = clampf(left / 0.4, 0.0, 1.0)
	var sig = "%s|%s|%s|%d|%d" % [id, _status(id), Prompts.using_pad(), Weapons.owned_list(drone).size(), int(_strip_a * 20.0)]
	if sig != _sig:
		_sig = sig
		root.queue_redraw()


func _text(at: Vector2, text: String, size: int, col: Color) -> void:
	var font = ThemeDB.fallback_font
	root.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(0, 0, 0, 0.75 * col.a))
	root.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _text_w(text: String, size: int) -> float:
	return ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## "D-pad" with two drawn arrows (no font needed for the glyphs), or the two
## key names. Returns the x where it ended.
func _draw_switch_prompt(at: Vector2, size: int, col: Color) -> float:
	var prev = Prompts.label("weapon_prev")
	var next = Prompts.label("weapon_next")
	if prev.begins_with("D-pad") and next.begins_with("D-pad"):
		_text(at, "D-pad", size, col)
		var x = at.x + _text_w("D-pad", size) + 8.0
		var cy = at.y - size * 0.36
		var s = size * 0.42
		var left = prev.ends_with("Left") or prev.ends_with("Up")
		for k in 2:
			var dirx = -1.0 if k == 0 else 1.0
			var cx = x + s + k * (s * 2.4)
			var pts = PackedVector2Array([Vector2(cx + dirx * s, cy), Vector2(cx - dirx * s * 0.7, cy - s), Vector2(cx - dirx * s * 0.7, cy + s)])
			if prev.ends_with("Up") or prev.ends_with("Down"):
				pts = PackedVector2Array([Vector2(cx, cy - dirx * -s), Vector2(cx - s, cy + dirx * -s * 0.7), Vector2(cx + s, cy + dirx * -s * 0.7)])
			root.draw_colored_polygon(pts, col)
		return x + s * 4.6 + (0.0 if left else 0.0)
	var t = "%s / %s" % [prev, next]
	_text(at, t, size, col)
	return at.x + _text_w(t, size)


func _draw_hud() -> void:
	var h = root.size.y
	var id = Weapons.current(drone)
	var info = Weapons.INFO.get(id, ["?", Color.WHITE, "", false])
	var col: Color = info[1]
	var top = h - 24.0 - CHIP_H
	# --- the always-on indicator (wider when a long name and a long status
	# would run into each other: "Homing Darts" + "Fire: darts hunt")
	var st = _status(id)
	var chip_w = maxf(CHIP_W, 68.0 + _text_w(str(info[0]), 26) + 18.0 + (_text_w(st, 18) + 12.0 if st != "" else 0.0))
	root.draw_rect(Rect2(X, top, chip_w, CHIP_H), BG)
	root.draw_rect(Rect2(X, top, 8.0, CHIP_H), col)
	root.draw_rect(Rect2(X + 20.0, top + 14.0, 36.0, 36.0), col)
	root.draw_rect(Rect2(X + 20.0, top + 14.0, 36.0, 36.0), Color(1, 1, 1, 0.7), false, 2.0)
	_text(Vector2(X + 68.0, top + 30.0), str(info[0]), 26, Color(1, 1, 1))
	var px = _draw_switch_prompt(Vector2(X + 68.0, top + 54.0), 16, Color(0.8, 0.86, 0.92))
	_text(Vector2(px + 6.0, top + 54.0), "change", 16, Color(0.62, 0.67, 0.72))
	if st != "":
		var sw = _text_w(st, 18)
		_text(Vector2(X + chip_w - sw - 12.0, top + 30.0), st, 18, Color(1.0, 0.9, 0.5))
	if id == "shock_pulse":
		var f: float = gun.shock.ready_fraction()
		root.draw_rect(Rect2(X + 8.0, top + CHIP_H - 5.0, (chip_w - 8.0) * f, 5.0), col if f >= 1.0 else Color(col.r, col.g, col.b, 0.55))
	# --- the list, for a few seconds after a switch
	var a = _strip_a
	if a <= 0.0:
		return
	var list = Weapons.owned_list(drone)
	var desc = str(info[2])
	var dy = top - 10.0 - 34.0
	var dw = maxf(_text_w(desc, 18) + 28.0, CHIP_W)
	root.draw_rect(Rect2(X, dy, dw, 34.0), Color(BG.r, BG.g, BG.b, BG.a * a))
	_text(Vector2(X + 14.0, dy + 24.0), desc, 18, Color(0.9, 1.0, 0.92, a))
	var y = dy - 8.0 - ROW_H * list.size()
	var pad = Prompts.using_pad()
	for wid in list:
		var wi = Weapons.INFO[wid]
		var sel = wid == id
		var c: Color = wi[1]
		root.draw_rect(Rect2(X, y, 300.0, ROW_H - 3.0), Color(c.r * 0.35, c.g * 0.35, c.b * 0.35, 0.85 * a) if sel else Color(BG.r, BG.g, BG.b, BG.a * a))
		if sel:
			root.draw_rect(Rect2(X, y, 300.0, ROW_H - 3.0), Color(1, 1, 1, 0.9 * a), false, 2.0)
		root.draw_rect(Rect2(X + 10.0, y + 7.0, 20.0, 20.0), Color(c.r, c.g, c.b, a))
		var tx = X + 42.0
		if not pad:
			_text(Vector2(tx, y + 24.0), str(Weapons.ORDER.find(wid) + 1), 16, Color(0.62, 0.67, 0.72, a))
			tx += 22.0
		_text(Vector2(tx, y + 25.0), str(wi[0]), 20, Color(1, 1, 1, a) if sel else Color(0.8, 0.84, 0.88, a))
		y += ROW_H
