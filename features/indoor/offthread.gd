extends RefCounted
## Renderer-backed objects for code that builds off the main thread.
##
## With a real renderer (Forward+, Mobile, Compatibility) a mesh, a
## MultiMesh, a material or a Label3D may be created on any thread: the
## renderer hands out their ids under a lock. The headless renderer
## (`--headless`: every test run) does not lock: two threads creating
## meshes at the same moment corrupt its id table ("Initializing already
## initialized RID", "Parameter "m" is null", a mesh that silently stays
## empty, now and then a segfault). Everything else a worker does with
## such an object (surfaces, transforms, materials) is queued to the main
## thread by the engine and is safe; only the creation is not.
##
## So a worker asks here instead of calling X.new():
##   Offthread.array_mesh()   Offthread.multimesh()   Offthread.label()
##   Offthread.make(&"PlaneMesh")   (any class whose constructor makes a mesh)
##   Offthread.warm(material)       (before the first use of a material the
##                                   worker made itself)
## With a real renderer, and on the main thread, these are plain X.new()
## (warm() does nothing). Headless, the object comes out of a stock that
## the main thread keeps filled (a deferred call, a frame behind the
## demand), and warm() waits for the main thread to create the material's
## id. The main thread must not block on such a worker without serving it:
## wait_task() instead of WorkerThreadPool.wait_for_task_completion() (in
## _exit_tree). If the main thread does not answer within WAIT_USEC all the
## same, the object is made in place (the old risk, instead of a hang).

const BATCH_MIN := 256            # (a mesh costs the main thread a few microseconds)
const BATCH_MIN_NODES := 48
const BATCH_MAX := 4096
const BATCH_MAX_NODES := 384      # Label3D: dearer, and stock left over is freed by hand
const WAIT_USEC := 20000000       # (the main thread has frames of several seconds while the world loads)
const POLL_USEC := 200
const REFILL_BUDGET_USEC := 2000  # main-thread time a refill may take in one frame

static var _mode := -1            # -1 not known yet, 0 plain X.new(), 1 stock (headless)
static var _mutex := Mutex.new()
static var _stock := {}           # class name -> Array of ready objects
static var _taken := {}           # class name -> asked for since the last refill
static var _batch := {}           # class name -> size of the last refill
static var _warm: Array = []      # resources waiting for the main thread to create their ids
static var _warm_done := 0        # refills finished (warm() waits for the next one)
static var _pending := false      # a refill is queued
static var _stalled := false      # the main thread did not answer: make things in place until it does
static var _hooked := false
static var stat_stocked := 0      # objects handed out of the stock
static var stat_in_place := 0     # ... made on the worker after all (the main thread was blocked)
static var stat_refill_max_usec := 0
static var _owed := {}            # class name -> still to make (a refill that ran out of its budget)
static var _serving := false      # wait_task() is refilling in a loop (nothing to defer)


## True when objects must come from the main thread (the headless renderer).
static func stocked() -> bool:
	if _mode < 0:
		# (OFFTHREAD_STOCK=0 / 1 in the environment forces it off / on: for tests.)
		var force = OS.get_environment("OFFTHREAD_STOCK")
		_mode = int(force) if force in ["0", "1"] else (1 if DisplayServer.get_name() == "headless" else 0)
	return _mode == 1


static func on_main() -> bool:
	return OS.get_thread_caller_id() == OS.get_main_thread_id()


static func array_mesh() -> ArrayMesh:
	if not stocked() or on_main():
		return ArrayMesh.new()
	return _take(&"ArrayMesh")


static func multimesh() -> MultiMesh:
	if not stocked() or on_main():
		return MultiMesh.new()
	return _take(&"MultiMesh")


static func label() -> Label3D:
	if not stocked() or on_main():
		return Label3D.new()
	return _take(&"Label3D")


## Any other class (PlaneMesh, SphereMesh, ShaderMaterial...).
static func make(type: StringName) -> Object:
	if not stocked() or on_main():
		return ClassDB.instantiate(type)
	return _take(type)


## A material (or mesh) this thread made and is about to use for the first
## time: headless, its renderer id is created by the main thread first.
static func warm(res: Resource) -> void:
	if res == null or not stocked():
		return
	if on_main():
		res.get_rid()
		return
	_mutex.lock()
	if _stalled:
		_mutex.unlock()
		return
	_warm.append(res)
	var seen = _warm_done
	var ask = not _pending
	_pending = true
	_mutex.unlock()
	if ask:
		_refill.call_deferred()
	var waited = 0
	while waited < WAIT_USEC:
		OS.delay_usec(POLL_USEC)
		waited += POLL_USEC
		_mutex.lock()
		# (A refill that was already running when we asked may have missed
		# ours: wait for the one after it.)
		var done = _warm_done > seen and not _warm.has(res)
		_mutex.unlock()
		if done:
			return
	_mutex.lock()
	_stalled = true
	_warm.erase(res)
	_mutex.unlock()


static func _take(type: StringName) -> Object:
	var waited = 0
	while true:
		_mutex.lock()
		var list = _stock.get(type)
		var o = null
		if list != null and not list.is_empty():
			o = list.pop_back()
		if waited == 0:
			_taken[type] = int(_taken.get(type, 0)) + 1
		var left = 0 if list == null else (list as Array).size()
		var ask = left <= int(_batch.get(type, 0)) / 2 and not _pending
		if ask:
			_pending = true
		var give_up = o == null and (_stalled or waited >= WAIT_USEC)
		if give_up:
			_stalled = true
			stat_in_place += 1
		elif o != null:
			stat_stocked += 1
		_mutex.unlock()
		if ask:
			_refill.call_deferred()
		if o != null:
			return o
		if give_up:
			return _create(type)
		OS.delay_usec(POLL_USEC)
		waited += POLL_USEC
	return null


static func _create(type: StringName) -> Object:
	var o = ClassDB.instantiate(type)
	# An ArrayMesh or a material makes its renderer id at its first use: now.
	if o is ArrayMesh or o is Material:
		(o as Resource).get_rid()
	return o


## Main thread (deferred): top the stock up to four times what was asked
## for since the last time, and create the ids of the materials waiting.
static func _refill() -> void:
	if not _hooked:
		var tree = Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			tree.root.tree_exiting.connect(_drop)
			_hooked = true
	var t0 = Time.get_ticks_usec()
	_mutex.lock()
	_pending = false
	_stalled = false
	var plan = _owed
	_owed = {}
	for type in _taken:
		var is_node = ClassDB.is_parent_class(type, &"Node")
		# (Four times the demand, so that a worker gets through a long
		# main-thread frame; shrinking slowly, so that the next burst of a
		# bursty builder finds stock.)
		var n = clampi(maxi(int(_taken[type]) * 4, int(_batch.get(type, 0)) * 9 / 10),
			BATCH_MIN_NODES if is_node else BATCH_MIN, BATCH_MAX_NODES if is_node else BATCH_MAX)
		var have = (_stock[type] as Array).size() if _stock.has(type) else 0
		if have < n:
			plan[type] = maxi(n - have, int(plan.get(type, 0)))
		_batch[type] = n
		_taken[type] = 0
	var warm_now = _warm.duplicate()
	_mutex.unlock()
	for r in warm_now:
		(r as Resource).get_rid()
	# A few of each kind in turn (a worker waiting for one kind is not kept
	# behind a long run of another), until the frame's budget is spent; the
	# rest next frame.
	var left = true
	var late = false
	while left and not late:
		left = false
		for type in plan:
			var want = int(plan[type])
			if want <= 0:
				continue
			var fresh = []
			for i in mini(want, 24):
				fresh.append(_create(type))
			plan[type] = want - fresh.size()
			if int(plan[type]) > 0:
				left = true
			_mutex.lock()
			if not _stock.has(type):
				_stock[type] = []
			(_stock[type] as Array).append_array(fresh)
			_mutex.unlock()
			if Time.get_ticks_usec() - t0 > REFILL_BUDGET_USEC:
				late = true
				break
	_mutex.lock()
	for r in warm_now:
		_warm.erase(r)
	_warm_done += 1
	var again = false
	for type in plan:
		if int(plan[type]) > 0:
			_owed[type] = plan[type]
			again = true
	if again and not _pending and not _serving:
		_pending = true
	else:
		again = false
	_mutex.unlock()
	if again:
		_refill.call_deferred()
	stat_refill_max_usec = maxi(stat_refill_max_usec, Time.get_ticks_usec() - t0)


## Main thread: WorkerThreadPool.wait_for_task_completion() for a task that
## may be asking for stock (it would wait for a main thread that waits for it).
static func wait_task(task: int) -> void:
	if _mode == 1:
		_serving = true
		while not WorkerThreadPool.is_task_completed(task):
			_refill()
			OS.delay_usec(POLL_USEC)
		_serving = false
	WorkerThreadPool.wait_for_task_completion(task)


## The tree is going: free the stocked nodes, drop the rest.
static func _drop() -> void:
	_mutex.lock()
	_stalled = true
	for type in _stock:
		for o in _stock[type]:
			if o is Node:
				(o as Node).free()
	_stock.clear()
	_taken.clear()
	_batch.clear()
	_owed.clear()
	_warm.clear()
	_hooked = false
	_mutex.unlock()
