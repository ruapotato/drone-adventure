extends "res://features/dogfight/net_pilot.gd"
## A mini UFO's pilot: the arena's general net (net_pilot.gd), flying a real
## airframe in the open world (sky_arena.gd). It differs from an arena pilot
## only where the open world does:
##   - it has no whoop to show (the saucer in mini_ufo.gd rides on its
##     airframe) and no hit box of its own (the saucer takes the rounds);
##   - a slower gun (SkyArena.RATE_OF_FIRE) and a handicap, so one UFO is a
##     nuisance and several are a problem;
##   - a leash: the net learned indoors, so if it loses the drone in open sky
##     (too far, too high) a plain fly-to brings it back into the fight.

const LEASH := 38.0             # m from the drone before it is flown back
const LEASH_IN := 16.0          # ...and how close it is brought
const CEILING := 16.0           # m above the drone

var host: Node = null           # the mini_ufo.gd node
var _leashed := false
var _task := -1                 # the worker task running the network, or -1
var _task_out: Array = []       # what it wrote: [Array[Vector4]]
var _task_was := PackedFloat32Array()


func setup(p_arena, pilot_id: String, p_rng: RandomNumberGenerator) -> void:
	random_heading = false
	route_hints = false
	super.setup(p_arena, pilot_id, p_rng)
	display = "UFO"
	pilot_name = "UFO"
	set_handicap(float(p_arena.HANDICAP), 0.6, 1.0)
	body.gun_rate_of_fire = float(p_arena.RATE_OF_FIRE)
	_base["gun_rate_of_fire"] = body.gun_rate_of_fire
	(model.get_child(0) as MeshInstance3D).visible = false      # no whoop: the saucer is the craft
	hitbox.collision_layer = 0


## (whoop.gd's: the blink, the bubble and the hit box. None of it applies.)
func _show() -> void:
	pass


func _on_round(_point: Vector3, _from: Vector3, _shape: int) -> void:
	pass


## The fallback navigator, here as a leash (the open world has no route graph).
func _assist(_step: float) -> bool:
	var t = target
	if t == null or not is_instance_valid(t):
		_leashed = false
		return false
	var tp: Vector3 = t.pos()
	var d = global_position.distance_to(tp)
	var high = global_position.y - tp.y
	if not _leashed and (d > LEASH or high > CEILING):
		_leashed = true
	elif _leashed and d < LEASH_IN and high < CEILING * 0.6:
		_leashed = false
		_nav_blend = 4
	if not _leashed:
		return false
	_fly_to(tp + Vector3(0, 3.0, 0) - origin, 9.0)
	return true


# --- Deciding, off the main thread and never all at once ---------------------------
## An arena pilot looks and thinks in one go on the main thread. Out here
## there can be seven of them on a Steam Deck, so a UFO splits it:
##   - LOOKING (rays, lines of sight: needs the physics world) stays on the
##     main thread, but the sky arena lets only so many UFOs look in one
##     physics frame (SkyArena.take_turn); the rest look a frame later;
##   - THINKING (the network) runs on a worker thread, and its sticks are
##     taken up on the first tick after it has finished (a frame or so later,
##     well inside the reaction time the net was trained with).

func tick(delta: float) -> void:
	_collect()
	super.tick(delta)


func _decide(_step: float) -> void:
	if _task >= 0 or not arena.take_turn():
		_tick_n -= 1              # not this frame: ask again on the next
		return
	# (the real time since the last look, turns and waits included)
	var step = arena.clock - _looked_at if _looked_at >= 0.0 else _step
	_looked_at = arena.clock
	var x: Array[Vector4] = _sense(step)
	if x.is_empty():
		return
	_task_was = act.duplicate()
	_task_out = [null]
	var store = _task_out
	var layers: Array = net.l
	_task = WorkerThreadPool.add_task(func(): store[0] = forward(layers, x), false, "UFO pilot")


var _looked_at := -1.0


func _collect() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _task_out[0] != null and alive:
		var x: Array[Vector4] = _task_out[0]
		_act_on(x, _task_was)


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	super._exit_tree()
