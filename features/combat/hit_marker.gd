extends CanvasLayer
## Crosshair and hit marker. The crosshair is a small centred dot with a gap
## ring (rounds fly straight down the FPV camera's centre). The hit marker is
## four short diagonal ticks when a round hits something shootable, red and
## bigger on a kill, plus a confirm tick sound.

const SND_HIT = preload("res://import/Audio/impactMetal_002.ogg")
const SND_KILL = preload("res://import/Audio/laserRetro_004.ogg")
const SHOW_TIME := 0.22

var t := 0.0
var kill := false
var at := Vector2.ZERO
var draw_node: Control
var snd: AudioStreamPlayer
var drone
var _was := Vector2.INF        # where the crosshair was last drawn
## Set by the gun each tick (gun or land gun selected, alive, not paused).
var crosshair := false:
	set(v):
		if v != crosshair:
			crosshair = v
			if draw_node:
				draw_node.queue_redraw()

func _ready():
	layer = 20
	draw_node = Control.new()
	draw_node.set_anchors_preset(Control.PRESET_FULL_RECT)
	draw_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	draw_node.draw.connect(_draw_marker)
	add_child(draw_node)
	snd = AudioStreamPlayer.new()
	snd.volume_db = -8.0
	snd.bus = &"SFX"
	add_child(snd)

## screen_pos: where the hit landed on screen (null = screen centre).
func show_hit(was_kill: bool, screen_pos = null):
	kill = was_kill
	t = SHOW_TIME * (1.6 if kill else 1.0)
	var size = draw_node.get_viewport_rect().size
	at = screen_pos if screen_pos is Vector2 else size * 0.5
	snd.stream = SND_KILL if kill else SND_HIT
	snd.pitch_scale = 1.0 if kill else 2.2
	snd.play()
	draw_node.queue_redraw()

## Where the shot goes on this screen: the middle in FPV, the drone's own line
## of fire in third person.
func centre() -> Vector2:
	var c = draw_node.get_viewport_rect().size * 0.5
	return drone.view.aim_point(c) if is_instance_valid(drone) and drone.view != null else c

func _process(delta):
	if crosshair and centre().distance_squared_to(_was) > 0.25:
		draw_node.queue_redraw()
	if t > 0.0:
		t -= delta
		draw_node.queue_redraw()

func _draw_marker():
	if crosshair:
		var c = centre()
		_was = c
		var k = draw_node.get_viewport_rect().size.y / 1080.0
		draw_node.draw_circle(c, 2.5 * k + 1.0, Color(0, 0, 0, 0.45))
		draw_node.draw_circle(c, 2.0 * k, Color(1, 1, 1, 0.85))
		draw_node.draw_arc(c, 13.0 * k, 0.0, TAU, 32, Color(1, 1, 1, 0.35), max(1.0, 1.5 * k), true)
	if t <= 0.0:
		return
	var a = clamp(t / SHOW_TIME, 0.0, 1.0)
	var col = Color(1.0, 0.2, 0.15, a) if kill else Color(1.0, 1.0, 1.0, a)
	var scale = draw_node.get_viewport_rect().size.y / 1080.0
	var inner = (14.0 if kill else 10.0) * scale * (1.0 + (1.0 - a) * 0.4)
	var outer = inner + (14.0 if kill else 10.0) * scale
	var w = max(2.0, 3.0 * scale)
	for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var n = d.normalized()
		draw_node.draw_line(at + n * inner + Vector2(1, 1), at + n * outer + Vector2(1, 1), Color(0, 0, 0, a * 0.5), w + 1.0, true)
		draw_node.draw_line(at + n * inner, at + n * outer, col, w, true)
