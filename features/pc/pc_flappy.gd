extends Control
## Flappy Whoop, on the house computers (features/pc). Adapted from the
## flappy game of Tux Rocket Science (scripts/os/gflappy.gd, same author),
## with a tiny whoop instead of a bird. The world is WORLD_H units tall and
## as wide as the window; pipe spacing and speed are fractions of the width,
## so the rhythm is the same at every size; dt is capped after a stall.
##
## Best score lives in the pretend filesystem (~/.flappy) through the shell.
## App contract: see pc_terminal.gd.

var mono: Font
var machine = null
var on_action: Callable = func(_a: String) -> void: pass

const GOAL := 20
const WORLD_H := 240.0
const WW_MIN := 200.0        # narrowest world we will play in; below this the
                             # scale stops shrinking and the ground fills the
                             # leftover height instead of the game deforming
const TOP := 26.0            # header strip, in real pixels

const GRAVITY := 620.0       # units/s^2 -- a flap arcs over in about 0.7s
const FLAP := -215.0         # impulse: rises ~37 units, half the starting gap
const V_MAX := 380.0         # terminal velocity, so a long fall stays readable
const BIRD_R := 7.0
const PIPE_W := 26.0
const GAP_START := 78.0      # 5.5 bird-diameters. Forgiving, not free.
const GAP_MIN := 60.0        # where the squeeze stops; below this it is luck
# Fractions of the world width, not unit counts. The old absolute values --
# 90 units/s and 150 units apart -- are what these produce in the default
# 520x400 window, so the game feels the same there and stays sane everywhere.
const SPEED_F := 0.21        # world widths per second
const SPEED_MAX_F := 0.31
const SPEED_GAIN := 0.005    # per pipe passed, until SPEED_MAX_F
const SPACING_F := 0.35      # gap between pipe centres, as a share of the width
const BIRD_F := 0.28         # the bird's column, as a share of the width
const MARGIN := 26.0         # keeps a gap off the ceiling and the floor

# A calm daytime palette. This desktop is light and classic; a neon bird would
# look like it wandered in from a different operating system.
const SKY_HI := Color("#cfe6f2")
const SKY_LO := Color("#eaf3f7")
const GROUND := Color("#cbbf95")
const GRASS := Color("#8fa860")
const PIPE := Color("#7f9c5a")
const PIPE_DARK := Color("#65803f")
const BIRD := Color("#e2b23c")
const INK := Color("#3b4048")
const FAINT := Color("#7b838e")

var bird_y := WORLD_H * 0.45
var vel := 0.0
# Each: {"x", "gap_y", "gap", "scored"}. The gap HEIGHT is stored per pipe and
# not recomputed from the current score, because otherwise the pipe you were
# already lined up on narrowed around its own centre the instant you scored the
# one before it.
var pipes: Array = []
var score := 0
var best := 0
var state := 0               # 0 ready, 1 flying, 2 dead
var flap_t := 0.0            # counts down; the wing is up while it runs
var shake := 0.0             # a short jolt on death, purely for the feel
var rng := RandomNumberGenerator.new()
var last_ww := 0.0           # world width the pipe positions were written against



func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	if mono == null:
		mono = preload("res://features/pc/pc_font.gd").mono()
	rng.randomize()
	if machine:
		var t: String = machine.sh_on(0, "cat ~/.flappy").strip_edges()
		if t.is_valid_int():
			best = int(t)
	_new_game()


func hint(pad := false) -> String:
	return "A: throttle up   X restart   B close" if pad else "Space / click: throttle up   R restart   Esc close"


# ------------------------------------------------------------------- world --

# How many real pixels one virtual unit is worth. Normally the world height
# fills the window, but a window narrow enough that WORLD_H-fit would leave the
# world under WW_MIN units wide is fitted to its WIDTH instead -- the sky then
# stops short of the bottom and _draw's ground fills the rest. Fitting to the
# smaller of the two is what stops an extreme aspect ratio from producing a
# playfield the game was never tuned for.
func _scale() -> float:
	return max(0.01, min(max(1.0, size.y - TOP) / WORLD_H, max(1.0, size.x) / WW_MIN))


# Virtual units across the window. x = 0 is the left edge and x = _world_w() is
# the right edge, exactly, at every window size -- that is the invariant the
# spawner and the despawner both key off.
func _world_w() -> float:
	return max(WW_MIN, size.x / _scale())


# The bird sits at a fixed FRACTION across, not a fixed unit column. The old
# clamp(ww * 0.28, 30, 110) meant its pixel position jumped when the window
# resized, because the clamp bit at some widths and not others.
func _bird_x() -> float:
	return _world_w() * BIRD_F


func _spacing() -> float:
	# Never closer than three pipe widths, whatever the window does.
	return max(PIPE_W * 3.0, _world_w() * SPACING_F)


func _new_game() -> void:
	bird_y = WORLD_H * 0.45
	vel = 0.0
	pipes = []
	score = 0
	state = 0
	flap_t = 0.0
	shake = 0.0
	last_ww = _world_w()
	queue_redraw()


# A resize changes how many units fit across the window, so pipe positions --
# which are in units -- have to be rewritten or the field slides sideways under
# the player mid-flight. Each pipe keeps its FRACTION of the world width, which
# is the same rule the bird already follows (BIRD_F) and the same rule the
# vertical axis gets for free (the world is always WORLD_H tall, so bird_y
# needs no treatment at all). A resize is then a pure zoom: nothing enters or
# leaves the frame, the bird-to-pipe distances keep their proportions so no
# phantom collision and no lost point, and because speed is also a fraction of
# the width, the time until the next pipe arrives is unchanged too.
#
# Preserving absolute PIXEL positions instead was the tempting version, and it
# is wrong: shrinking the window then strands pipes past the new right edge.
func _resync_scale() -> void:
	var ww := _world_w()
	if last_ww <= 0.0:
		last_ww = ww
		return
	if is_equal_approx(ww, last_ww):
		return
	var f := ww / last_ww
	for p in pipes:
		p["x"] = p["x"] * f
	last_ww = ww


# Difficulty leans in over the first dozen pipes and then holds. The point is
# that pipe 30 feels different from pipe 3, not that pipe 30 is impossible.
func _gap_h() -> float:
	return max(GAP_MIN, GAP_START - float(score) * 1.5)


func _speed() -> float:
	return _world_w() * min(SPEED_MAX_F, SPEED_F + float(score) * SPEED_GAIN)


func _spawn(at_x: float) -> void:
	var g := _gap_h()
	# lo/hi keep the whole gap inside the world with MARGIN to spare, so the
	# gap is always somewhere the bird can physically be.
	var lo := MARGIN + g * 0.5
	var hi: float = max(lo, WORLD_H - MARGIN - g * 0.5)
	pipes.append({
		"x": at_x,
		"gap_y": rng.randf_range(lo, hi),
		"gap": g,
		"scored": false,
	})


func _flap() -> void:
	if state == 2:
		return
	state = 1
	vel = FLAP
	flap_t = 0.12
	queue_redraw()


func _die() -> void:
	state = 2
	shake = 0.25
	if score > best:
		best = score
		if machine:
			machine.sh_on(0, "echo \"%d\" > ~/.flappy" % best)


func _process(dt: float) -> void:
	# Godot will hand you a monstrous dt after a stall or a window drag. Cap it
	# or the bird teleports through a pipe and the player is told they lost to
	# something they never saw.
	dt = min(dt, 0.05)
	_resync_scale()
	if shake > 0.0:
		shake = max(0.0, shake - dt)
	if flap_t > 0.0:
		flap_t = max(0.0, flap_t - dt)

	var ww := _world_w()

	if state == 0:
		# Idle bob, so the thing looks alive before you touch a key.
		bird_y = WORLD_H * 0.45 + sin(Time.get_ticks_msec() / 320.0) * 4.0
		queue_redraw()
		return
	if state == 2:
		queue_redraw()
		return

	vel = min(V_MAX, vel + GRAVITY * dt)
	bird_y += vel * dt

	var spd := _speed()
	for p in pipes:
		p["x"] -= spd * dt
	# Gone the moment its right edge crosses the left edge of the world. The
	# old test held pipes until x + PIPE_W < -20, which on an unclipped control
	# meant twenty-odd units of pipe still being painted outside the window.
	while pipes.size() > 0 and pipes[0]["x"] + PIPE_W <= 0.0:
		pipes.pop_front()
	# Stock the field to the right edge and NO FURTHER: a pipe born at ww is
	# already at the boundary, so every live pipe overlaps the visible rect.
	var sp := _spacing()
	while pipes.is_empty() or pipes[pipes.size() - 1]["x"] < ww - sp:
		_spawn(ww)

	var bx := _bird_x()
	for p in pipes:
		if not p["scored"] and p["x"] + PIPE_W < bx:
			p["scored"] = true
			score += 1
			if score == GOAL:
				on_action.call("won:flappy")
		# Circle against the pillar, near enough: the bird is small and the
		# corners it can clip are the corners it deserves to clip.
		var g: float = p["gap"]
		if bx + BIRD_R > p["x"] and bx - BIRD_R < p["x"] + PIPE_W:
			if bird_y - BIRD_R < p["gap_y"] - g * 0.5 or bird_y + BIRD_R > p["gap_y"] + g * 0.5:
				_die()

	# The ceiling bumps you; the ground kills you. Being pinned to the top of
	# the screen is punishment enough without ending the run for it.
	if bird_y < BIRD_R:
		bird_y = BIRD_R
		vel = max(vel, 0.0)
	if bird_y + BIRD_R >= WORLD_H:
		bird_y = WORLD_H - BIRD_R
		_die()
	queue_redraw()


# ------------------------------------------------------------------- input --

func os_mouse(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		if state == 2:
			_new_game()
		else:
			_flap()


func os_key(k: InputEventKey) -> void:
	match k.keycode:
		KEY_R:
			_new_game()
		KEY_SPACE, KEY_UP, KEY_W, KEY_ENTER:
			if state == 2:
				_new_game()
			else:
				_flap()


# ------------------------------------------------------------------ render --

func _to_px(wx: float, wy: float, s: float, jitter: float) -> Vector2:
	return Vector2(wx * s + jitter, TOP + wy * s)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), SKY_LO)
	if size.y <= TOP + 20.0 or size.x < 60.0:
		return

	var s := _scale()
	var ww := _world_w()
	var jitter := 0.0
	if shake > 0.0:
		jitter = sin(Time.get_ticks_msec() / 18.0) * shake * 6.0

	# Sky, as a handful of bands rather than a gradient we cannot ask for.
	for i in range(6):
		var t := float(i) / 6.0
		draw_rect(
			Rect2(0, TOP + t * (size.y - TOP), size.x, (size.y - TOP) / 6.0 + 1.0),
			SKY_HI.lerp(SKY_LO, t))

	# Two lazy clouds, parked. They do not scroll, because a cloud that scrolls
	# at pipe speed reads as a wall you are allowed to fly through.
	for c in [Vector2(ww * 0.20, 42.0), Vector2(ww * 0.68, 66.0)]:
		var p := _to_px(c.x, c.y, s, jitter)
		draw_circle(p, 11.0 * s, Color(1, 1, 1, 0.62))
		draw_circle(p + Vector2(10.0 * s, 3.0 * s), 8.0 * s, Color(1, 1, 1, 0.62))
		draw_circle(p - Vector2(10.0 * s, -2.0 * s), 7.0 * s, Color(1, 1, 1, 0.62))

	for p in pipes:
		var gh: float = p["gap"]
		var x: float = p["x"] * s + jitter
		var w: float = PIPE_W * s
		var top_h: float = (p["gap_y"] - gh * 0.5) * s
		var bot_y: float = TOP + (p["gap_y"] + gh * 0.5) * s
		draw_rect(Rect2(x, TOP, w, top_h), PIPE)
		draw_rect(Rect2(x, bot_y, w, size.y - bot_y), PIPE)
		# Lips, so the gap edge is unmistakable at a glance.
		var lip: float = max(4.0, 6.0 * s)
		draw_rect(Rect2(x - 2.0 * s, TOP + top_h - lip, w + 4.0 * s, lip), PIPE_DARK)
		draw_rect(Rect2(x - 2.0 * s, bot_y, w + 4.0 * s, lip), PIPE_DARK)

	# Ground line at the bottom of the world, which is also the kill line.
	var gy := TOP + WORLD_H * s
	draw_rect(Rect2(0, gy - 3.0 * s, size.x, 3.0 * s), GRASS)
	if gy < size.y:
		draw_rect(Rect2(0, gy, size.x, size.y - gy), GROUND)

	_draw_bird(s, jitter)

	# Header: score on the left, best on the right, controls underneath in
	# grey until you are actually flying and no longer need to be told.
	draw_rect(Rect2(0, 0, size.x, TOP), Color("#f2f1ee"))
	draw_line(Vector2(0, TOP), Vector2(size.x, TOP), Color("#c9c6c0"), 1.0)
	draw_string(mono, Vector2(10, 18), "flappy whoop  %d" % score,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 15, INK)
	# max(): in a narrow window "best" was being aligned from a negative x and
	# printed off the left edge, over the score.
	draw_string(mono, Vector2(max(size.x * 0.5, size.x - 130.0), 18), "best %d" % best,
		HORIZONTAL_ALIGNMENT_RIGHT, min(120.0, size.x * 0.5 - 10.0), 12, FAINT)

	if state == 0:
		_banner("A, space or click: throttle up", "fly the whoop through the gaps")
	elif state == 2:
		_banner("down at %d %s" % [score, "pipe" if score == 1 else "pipes"],
			"A or click to go again")


## The whoop: a ducted frame, four spinning props, a camera pod. Props blur
## while throttling up.
func _draw_bird(s: float, jitter: float) -> void:
	var c := _to_px(_bird_x(), bird_y, s, jitter)
	var r := BIRD_R * s * 1.3   # drawn a bit bigger than its hit circle
	var tilt := clampf(vel / V_MAX, -0.6, 0.6)
	var ax := Vector2(cos(tilt), sin(tilt))
	var ay := Vector2(-ax.y, ax.x)
	var frame := Color("#33373d")
	draw_line(c - ax * r * 1.1, c + ax * r * 1.1, frame, maxf(1.5, r * 0.28))
	draw_circle(c, r * 0.42, Color("#2a6fd6"))
	draw_circle(c + ax * r * 0.32 - ay * r * 0.08, maxf(1.0, r * 0.16), Color("#f2c230"))
	var spin := Time.get_ticks_msec() / 30.0
	for sx in [-1.0, 1.0]:
		var hub: Vector2 = c + ax * r * 1.1 * sx - ay * r * 0.35
		var duct: Color = Color("#e04848") if sx > 0.0 else Color("#33373d")
		draw_arc(hub, r * 0.62, 0.0, TAU, 14, duct, maxf(1.0, r * 0.14))
		var blade: Color = (Color(0.85, 0.9, 1.0, 0.45) if flap_t > 0.0 else Color(0.75, 0.8, 0.85, 0.8))
		var bl: Vector2 = Vector2(cos(spin * sx), sin(spin * sx) * 0.35) * r * 0.55
		draw_line(hub - bl, hub + bl, blade, maxf(1.0, r * 0.16))


func _banner(line1: String, line2: String) -> void:
	var h := 46.0
	var y := TOP + (size.y - TOP) * 0.5 - h * 0.5
	var w: float = min(size.x - 20.0, 260.0)
	var x := (size.x - w) * 0.5
	if w < 90.0 or size.y - TOP < 70.0:
		return
	draw_rect(Rect2(x, y, w, h), Color(0.97, 0.97, 0.95, 0.88))
	draw_rect(Rect2(x, y, w, h), Color("#b9b5ad"), false, 1.0)
	draw_string(mono, Vector2(x, y + 20), line1,
		HORIZONTAL_ALIGNMENT_CENTER, w, 14, INK)
	draw_string(mono, Vector2(x, y + 36), line2,
		HORIZONTAL_ALIGNMENT_CENTER, w, 11, FAINT)
