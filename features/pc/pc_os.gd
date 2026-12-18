extends Control
## WhoopOS 95: the little desktop on the town's house and office computers
## (features/pc). A wallpaper, a column of launchers, a taskbar with a clock,
## and one app window at a time: the terminal (pc_terminal.gd over the
## pretend shell pc_shell.gd) and three games (pc_snake.gd, pc_2048.gd,
## pc_flappy.gd). In the spirit of the desktops of Tux Rocket Science and
## NOMINAL (same author), cut down to what fits on a monitor in a game.
##
## Drawn at a fixed virtual size (W x H) and scaled by pc_overlay.gd, which
## also owns the input: it calls os_key / os_mouse (OS coordinates) / os_pad
## and listens for quit_requested.
##   Desktop:  Up / Down (D-pad, arrows) pick an icon, A / Enter / click opens,
##             B / Esc shuts the computer down.
##   Window:   B / Esc / the X closes it; everything else goes to the app.

signal quit_requested
## A mini game reached its goal ("snake", "2048", "flappy").
signal game_won(game: String)

const W := 640.0
const H := 400.0
const BAR_H := 24.0
const TITLE_H := 20.0
const WIN_RECT := Rect2(98, 10, 532, H - BAR_H - 20)

const WALL_TOP := Color("#3d8fc4")
const WALL_BOT := Color("#1b4f7a")
const BAR := Color("#d9dde3")
const BAR_EDGE := Color("#9aa3ad")
const INK := Color("#1b1f24")
const TITLE_ON := Color("#2d6fb8")
const WIN_EDGE := Color("#5b6672")

const APPS := [
	{"id": "terminal", "label": "Terminal"},
	{"id": "snake", "label": "Snake"},
	{"id": "2048", "label": "2048"},
	{"id": "flappy", "label": "Flappy Whoop"},
	{"id": "readme", "label": "readme.txt"},
	{"id": "power", "label": "Shut down"},
]
const SCRIPTS := {
	"terminal": "res://features/pc/pc_terminal.gd",
	"snake": "res://features/pc/pc_snake.gd",
	"2048": "res://features/pc/pc_2048.gd",
	"flappy": "res://features/pc/pc_flappy.gd",
}
const TITLES := {"terminal": "Terminal", "snake": "Snake", "2048": "2048", "flappy": "Flappy Whoop"}

var mono: Font
var shell = null                   # pc_shell.gd, shared by every computer
var sel := 0
var app: Control = null
var app_id := ""
var toast := ""
var toast_t := 0.0
var _clock_t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(W, H)
	clip_contents = true
	if mono == null:
		mono = preload("res://features/pc/pc_font.gd").mono()


func _process(delta: float) -> void:
	_clock_t += delta
	if toast_t > 0.0:
		toast_t -= delta
		if toast_t <= 0.0:
			queue_redraw()
	if _clock_t > 1.0:
		_clock_t = 0.0
		queue_redraw()


## What the hint line under the monitor says.
func hint(pad: bool) -> String:
	if app != null and app.has_method("hint"):
		return app.hint(pad)
	return "D-pad pick   A open   B shut down" if pad else "Arrows / click pick and open   Esc shuts down"


func content_rect() -> Rect2:
	return Rect2(WIN_RECT.position + Vector2(2, TITLE_H), WIN_RECT.size - Vector2(4, TITLE_H + 2))


func _close_rect() -> Rect2:
	return Rect2(WIN_RECT.end.x - 20, WIN_RECT.position.y + 2, 17, TITLE_H - 4)


func _icon_rect(i: int) -> Rect2:
	return Rect2(10, 10 + i * 60, 78, 56)


# --- Apps -----------------------------------------------------------------------------

func launch(id: String) -> void:
	match id:
		"power":
			quit_requested.emit()
			return
		"readme":
			launch("terminal")
			if app and app.has_method("os_key"):
				app.cur = "cat readme.txt"
				app._submit()
			return
	if not SCRIPTS.has(id):
		return
	close_app()
	var a: Control = load(SCRIPTS[id]).new()
	a.mono = mono
	a.machine = shell
	a.on_action = _on_app_action
	var r = content_rect()
	a.position = r.position
	a.size = r.size
	app = a
	app_id = id
	add_child(a)
	sel = maxi(0, APPS.map(func(x): return x.id).find(id))
	queue_redraw()


func close_app() -> void:
	if app != null:
		app.queue_free()
	app = null
	app_id = ""
	queue_redraw()


func _on_app_action(action: String) -> void:
	if action == "exit":
		close_app()
	elif action.begins_with("launch:"):
		launch.call_deferred(action.substr(7))
	elif action.begins_with("won:"):
		var g = action.substr(4)
		toast = {"snake": "25 crystals eaten! The snake is very full.", "2048": "2048! You are a tile wizard.",
			"flappy": "20 pipes! That whoop can really fly."}.get(g, "You win!")
		toast_t = 4.0
		game_won.emit(g)
		queue_redraw()


# --- Input (from pc_overlay.gd) -------------------------------------------------------

func os_key(e: InputEventKey) -> void:
	if app != null:
		if e.keycode == KEY_ESCAPE:
			close_app()
		elif app.has_method("os_key"):
			app.os_key(e)
		return
	match e.keycode:
		KEY_UP, KEY_W, KEY_LEFT, KEY_A:
			sel = posmod(sel - 1, APPS.size())
		KEY_DOWN, KEY_S, KEY_RIGHT, KEY_D, KEY_TAB:
			sel = posmod(sel + 1, APPS.size())
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			launch(APPS[sel].id)
		KEY_ESCAPE:
			quit_requested.emit()
	queue_redraw()


func os_mouse(e: InputEvent) -> void:
	if not (e is InputEventMouse):
		return
	var p: Vector2 = e.position
	if app != null:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _close_rect().grow(2).has_point(p):
			close_app()
			return
		var r = content_rect()
		if r.has_point(p) and app.has_method("os_mouse"):
			var le = e.duplicate()
			le.position = p - r.position
			app.os_mouse(le)
			return
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		for i in APPS.size():
			if _icon_rect(i).has_point(p):
				sel = i
				launch(APPS[i].id)
				return


func os_pad(b: int) -> void:
	if app != null:
		if b == JOY_BUTTON_B:
			close_app()
			return
		if app.has_method("os_pad") and app.os_pad(b):
			return
		var key = {JOY_BUTTON_DPAD_UP: KEY_UP, JOY_BUTTON_DPAD_DOWN: KEY_DOWN, JOY_BUTTON_DPAD_LEFT: KEY_LEFT,
			JOY_BUTTON_DPAD_RIGHT: KEY_RIGHT, JOY_BUTTON_A: KEY_SPACE, JOY_BUTTON_X: KEY_R, JOY_BUTTON_Y: KEY_ENTER}.get(b, KEY_NONE)
		if key != KEY_NONE and app.has_method("os_key"):
			var e = InputEventKey.new()
			e.keycode = key
			e.pressed = true
			app.os_key(e)
		return
	match b:
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_LEFT:
			sel = posmod(sel - 1, APPS.size())
		JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT:
			sel = posmod(sel + 1, APPS.size())
		JOY_BUTTON_A:
			launch(APPS[sel].id)
		JOY_BUTTON_B:
			quit_requested.emit()
	queue_redraw()


# --- Drawing --------------------------------------------------------------------------

func _draw() -> void:
	var bands = 12
	for i in bands:
		var t = float(i) / bands
		draw_rect(Rect2(0, t * (H - BAR_H), W, (H - BAR_H) / bands + 1.0), WALL_TOP.lerp(WALL_BOT, t))
	# The logo, faint, on the wallpaper.
	draw_logo(self, Vector2(W * 0.6, (H - BAR_H) * 0.5), 70.0, Color(1, 1, 1, 0.12))
	draw_string(mono, Vector2(W * 0.6 - 120, (H - BAR_H) * 0.5 + 100), "WhoopOS 95", HORIZONTAL_ALIGNMENT_CENTER, 240, 22, Color(1, 1, 1, 0.22))
	for i in APPS.size():
		var r = _icon_rect(i)
		if i == sel and app == null:
			draw_rect(r, Color(1, 1, 1, 0.22))
			draw_rect(r, Color(1, 1, 1, 0.8), false, 1.0)
		draw_icon(self, APPS[i].id, r.position + Vector2(r.size.x * 0.5, 20))
		draw_string(mono, Vector2(r.position.x, r.position.y + 50), APPS[i].label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 10, Color.WHITE)
	if app != null:
		var wr = WIN_RECT
		draw_rect(Rect2(wr.position + Vector2(4, 4), wr.size), Color(0, 0, 0, 0.25))
		draw_rect(wr, Color("#ededed"))
		draw_rect(Rect2(wr.position, Vector2(wr.size.x, TITLE_H)), TITLE_ON)
		draw_string(mono, wr.position + Vector2(8, 14), TITLES.get(app_id, app_id), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
		var cr = _close_rect()
		draw_rect(cr, Color("#d64541"))
		draw_string(mono, cr.position + Vector2(0, 12), "x", HORIZONTAL_ALIGNMENT_CENTER, cr.size.x, 12, Color.WHITE)
		draw_rect(wr, WIN_EDGE, false, 1.0)
	# Taskbar.
	draw_rect(Rect2(0, H - BAR_H, W, BAR_H), BAR)
	draw_line(Vector2(0, H - BAR_H), Vector2(W, H - BAR_H), BAR_EDGE, 1.0)
	draw_rect(Rect2(4, H - BAR_H + 3, 70, BAR_H - 6), Color("#c3cad2"))
	draw_logo(self, Vector2(16, H - BAR_H * 0.5), 7.0, TITLE_ON)
	draw_string(mono, Vector2(28, H - 8), "Whoop", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	if app != null:
		draw_rect(Rect2(82, H - BAR_H + 3, 140, BAR_H - 6), Color("#f4f6f8"))
		draw_string(mono, Vector2(88, H - 8), TITLES.get(app_id, app_id), HORIZONTAL_ALIGNMENT_LEFT, 130, 11, INK)
	var t = Time.get_time_dict_from_system()
	draw_string(mono, Vector2(W - 60, H - 8), "%02d:%02d" % [t.hour, t.minute], HORIZONTAL_ALIGNMENT_RIGHT, 52, 12, INK)
	if toast_t > 0.0 and toast != "":
		var tw = 300.0
		var tr = Rect2(W - tw - 8, H - BAR_H - 50, tw, 42)
		draw_rect(tr, Color("#fffbe6"))
		draw_rect(tr, Color("#c9a227"), false, 1.0)
		draw_string(mono, tr.position + Vector2(10, 17), "WhoopOS", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#8a6d00"))
		draw_string(mono, tr.position + Vector2(10, 33), toast, HORIZONTAL_ALIGNMENT_LEFT, tw - 16, 11, INK)


## The WhoopOS logo: a whoop seen from above (four ducts round a body).
static func draw_logo(c: CanvasItem, at: Vector2, r: float, col: Color) -> void:
	for k in 4:
		var a = PI * 0.25 + k * PI * 0.5
		var p = at + Vector2(cos(a), sin(a)) * r * 0.75
		c.draw_line(at, p, col, maxf(1.0, r * 0.16))
		c.draw_arc(p, r * 0.42, 0.0, TAU, 20, col, maxf(1.0, r * 0.12))
	c.draw_circle(at, r * 0.3, col)


## A desktop icon, centred at `at` (about 32 px across), primitives only.
static func draw_icon(c: CanvasItem, id: String, at: Vector2) -> void:
	var r = Rect2(at - Vector2(16, 14), Vector2(32, 28))
	match id:
		"terminal":
			c.draw_rect(r, Color("#12161c"))
			c.draw_rect(r, Color("#c8ccd2"), false, 1.0)
			c.draw_polyline(PackedVector2Array([r.position + Vector2(6, 8), r.position + Vector2(12, 13), r.position + Vector2(6, 18)]), Color("#6fdc96"), 2.0)
			c.draw_line(r.position + Vector2(14, 20), r.position + Vector2(24, 20), Color("#6fdc96"), 2.0)
		"snake":
			c.draw_rect(r, Color("#e3e0d6"))
			for k in 4:
				c.draw_rect(Rect2(r.position + Vector2(4 + k * 6, 16), Vector2(5, 5)), Color("#4f7a3a"))
			c.draw_rect(Rect2(r.position + Vector2(22, 10), Vector2(5, 5)), Color("#4f7a3a"))
			c.draw_rect(Rect2(r.position + Vector2(8, 5), Vector2(5, 5)), Color("#3aa8d8"))
		"2048":
			c.draw_rect(r, Color("#bbada0"))
			var cols = [Color("#eee4da"), Color("#f2b179"), Color("#f65e3b"), Color("#edc22e")]
			for k in 4:
				c.draw_rect(Rect2(r.position + Vector2(3 + (k % 2) * 14, 2 + (k / 2) * 13), Vector2(12, 11)), cols[k])
		"flappy":
			c.draw_rect(r, Color("#cfe6f2"))
			c.draw_rect(Rect2(r.position + Vector2(22, 0), Vector2(6, 9)), Color("#7f9c5a"))
			c.draw_rect(Rect2(r.position + Vector2(22, 19), Vector2(6, 9)), Color("#7f9c5a"))
			draw_logo(c, r.position + Vector2(11, 14), 7.0, Color("#33373d"))
		"readme":
			var pr = Rect2(at - Vector2(11, 14), Vector2(22, 28))
			c.draw_rect(pr, Color("#fbfbf7"))
			c.draw_rect(pr, Color("#9aa0a6"), false, 1.0)
			for k in 5:
				c.draw_line(pr.position + Vector2(4, 6 + k * 4), pr.position + Vector2(18 - (k % 2) * 4, 6 + k * 4), Color("#7b838e"), 1.0)
		"power":
			c.draw_arc(at, 11.0, -PI * 0.3, PI * 1.3, 18, Color("#ffd0cc"), 2.5)
			c.draw_line(at - Vector2(0, 14), at - Vector2(0, 2), Color("#ffd0cc"), 2.5)
