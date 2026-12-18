extends Control
## Snake, on the house computers (features/pc). Adapted from Tux Rocket
## Science (scripts/os/gsnake.gd, same author): a fixed grid, a two-deep turn
## buffer (up-then-right inside one tick is two turns, not one dropped key),
## and the reversal check made against the direction the snake will be facing
## when the turn lands. Repaints only on a tick.
##
## Best score lives in the pretend filesystem (~/.snake) through the shell.
## App contract: see pc_terminal.gd.

var mono: Font
var machine = null
var on_action: Callable = func(_a: String) -> void: pass

const COLS := 26
const ROWS := 18
const TOP := 34.0
const START := 0.145
const STEP_OFF := 0.0045
const FASTEST := 0.055
const GOAL := 25                   # "you win" (and a find-free pat on the back)

const BG := Color("#f2f0ea")
const BOARD := Color("#e3e0d6")
const GRID := Color("#d6d2c6")
const INK := Color("#2f2a24")
const FAINT := Color("#7d7468")
const BODY := Color("#4f7a3a")
const HEAD := Color("#3c6129")
const FOOD := Color("#3aa8d8")      # a crystal, not an apple
const DEAD := Color("#8a5a4a")

var snake: Array = []
var dir := Vector2i(1, 0)
var turns: Array = []
var food := Vector2i(0, 0)
var grow := 0
var score := 0
var best := 0
var over := false
var paused := false
var acc := 0.0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	if mono == null:
		mono = preload("res://features/pc/pc_font.gd").mono()
	rng.randomize()
	if machine:
		var t: String = machine.sh_on(0, "cat ~/.snake").strip_edges()
		if t.is_valid_int():
			best = int(t)
	_new_game()


func hint(pad := false) -> String:
	return "D-pad steer   A pause   X restart   B close" if pad else "Arrows / WASD steer   Space pause   R restart   Esc close"


func _new_game() -> void:
	snake = []
	for i in 5:
		snake.append(Vector2i(6 - i, ROWS / 2))
	dir = Vector2i(1, 0)
	turns = []
	grow = 0
	score = 0
	over = false
	paused = false
	acc = 0.0
	_place_food()
	queue_redraw()


func _place_food() -> void:
	var free: Array = []
	for y in ROWS:
		for x in COLS:
			var c := Vector2i(x, y)
			if not (c in snake):
				free.append(c)
	if not free.is_empty():
		food = free[rng.randi_range(0, free.size() - 1)]


func _interval() -> float:
	return maxf(FASTEST, START - STEP_OFF * float(score))


func _process(dt: float) -> void:
	if over or paused:
		return
	acc += minf(dt, 0.1)
	while acc >= _interval():
		acc -= _interval()
		_step()
		if over:
			return


func _step() -> void:
	if not turns.is_empty():
		dir = turns.pop_front()
	var head: Vector2i = snake[0] + dir
	if head.x < 0 or head.y < 0 or head.x >= COLS or head.y >= ROWS:
		_die()
		return
	var body_end: int = snake.size() if grow > 0 else snake.size() - 1
	for i in body_end:
		if snake[i] == head:
			_die()
			return
	snake.push_front(head)
	if head == food:
		score += 1
		grow += 3
		_place_food()
		if score == GOAL:
			on_action.call("won:snake")
	if grow > 0:
		grow -= 1
	else:
		snake.pop_back()
	queue_redraw()


func _die() -> void:
	over = true
	if score > best:
		best = score
		if machine:
			machine.sh_on(0, "echo \"%d\" > ~/.snake" % best)
	queue_redraw()


func _pending_dir() -> Vector2i:
	return dir if turns.is_empty() else turns[turns.size() - 1]


func os_mouse(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and over:
		_new_game()


func os_key(k: InputEventKey) -> void:
	if k.keycode == KEY_R:
		_new_game()
		return
	if k.keycode in [KEY_P, KEY_SPACE, KEY_ENTER]:
		if over:
			_new_game()
		else:
			paused = not paused
			queue_redraw()
		return
	if over:
		return
	var d := Vector2i.ZERO
	match k.keycode:
		KEY_LEFT, KEY_A:
			d = Vector2i(-1, 0)
		KEY_RIGHT, KEY_D:
			d = Vector2i(1, 0)
		KEY_UP, KEY_W:
			d = Vector2i(0, -1)
		KEY_DOWN, KEY_S:
			d = Vector2i(0, 1)
	if d == Vector2i.ZERO:
		return
	paused = false
	var prev := _pending_dir()
	if d == prev or d == -prev:
		return
	if turns.size() < 2:
		turns.append(d)


func _geom() -> Array:
	var cell: float = minf((size.x - 16.0) / float(COLS), (size.y - TOP - 10.0) / float(ROWS))
	if cell < 2.0:
		return []
	return [Vector2((size.x - cell * COLS) * 0.5, TOP + (size.y - TOP - 10.0 - cell * ROWS) * 0.5), cell]


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	draw_string(mono, Vector2(10, 20), "snake", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, INK)
	draw_string(mono, Vector2(size.x - 180, 20), "score %d    best %d" % [score, best], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, INK)
	var gm := _geom()
	if gm.is_empty():
		return
	var org: Vector2 = gm[0]
	var cell: float = gm[1]
	draw_rect(Rect2(org, Vector2(cell * COLS, cell * ROWS)), BOARD)
	if cell >= 9.0:
		for x in range(1, COLS):
			draw_line(org + Vector2(x * cell, 0), org + Vector2(x * cell, cell * ROWS), GRID, 1.0)
		for y in range(1, ROWS):
			draw_line(org + Vector2(0, y * cell), org + Vector2(cell * COLS, y * cell), GRID, 1.0)
	var inset: float = clampf(cell * 0.12, 0.5, 2.0)
	var fc = org + Vector2(food.x + 0.5, food.y + 0.5) * cell
	var fr = cell * 0.42
	draw_colored_polygon(PackedVector2Array([fc + Vector2(0, -fr), fc + Vector2(fr * 0.7, 0), fc + Vector2(0, fr), fc + Vector2(-fr * 0.7, 0)]), FOOD)
	for i in snake.size():
		var c: Vector2i = snake[i]
		var col := HEAD if i == 0 else BODY
		if over:
			col = DEAD if i == 0 else col.lerp(BG, 0.45)
		draw_rect(Rect2(org + Vector2(c.x * cell + inset, c.y * cell + inset), Vector2(cell - inset * 2.0, cell - inset * 2.0)), col)
	draw_rect(Rect2(org, Vector2(cell * COLS, cell * ROWS)), FAINT, false, 1.0)
	if over or paused:
		var box := Rect2(org.x, org.y + cell * ROWS * 0.5 - 18.0, cell * COLS, 36.0)
		draw_rect(box, Color(0.95, 0.94, 0.91, 0.9))
		var msg := "you ate yourself -- A to try again" if over else "paused -- A to resume"
		if over and score == best and best > 0:
			msg = "best yet: %d -- A to try again" % best
		draw_string(mono, Vector2(box.position.x, box.position.y + 23.0), msg, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 13, INK)
