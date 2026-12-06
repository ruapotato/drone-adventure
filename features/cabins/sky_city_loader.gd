extends Node3D
## Drop-in replacement for res://city_loader.gd (the "city_loader" node in
## world.tscn). Same node, same position, same fields (city_loaded,
## running_city), so tp_city.gd's TP4 portals keep working.
##
## The old loader instantiated city.tscn in one frame when the drone came
## within 350 m of the city centre and freed it again beyond: a 0.5 s freeze
## every time (all_static_import.gd builds 1250 trimesh colliders in _ready),
## a visible pop-in (the city is ~500 m wide, so its edge popped in right in
## front of you), and 1260 draw calls while loaded.
##
## This one loads the city once, at startup, without a hitch:
##   1. city.tscn is instantiated on a thread.
##   2. all_static_import.gd is stripped before the city enters the tree;
##      the same trimesh colliders are created a few per frame instead.
##   3. The static meshes (city + 3 houses) are merged per material into a
##      few MeshInstance3Ds (draw calls ~1260 -> ~40), also a few per frame,
##      and fade in. The originals stay in the tree, hidden.
## The city then stays loaded (cars still only run within 250 m, see city.gd).

const CityScene = preload("res://city.tscn")
const StaticImportScript = preload("res://all_static_import.gd")

## Main-thread time per frame for steps 2 and 3, in microseconds.
@export var budget_usec := 1200
@export var visibility_end := 3200.0
@export var fade_in_time := 1.5

var drone
var range = 350             # kept for compatibility, unused
var city_loaded = false
var running_city = null

var _thread: Thread
var _state := "instancing"
var _meshes: Array = []       # MeshInstance3D under the stripped static imports
var _merge_i := 0
var _coll_i := 0
var _tools := {}              # key -> {st, material}
var _commit_keys: Array = []
var _merged: Array = []       # new MeshInstance3Ds
var _fade := 0.0

## Stats for tests.
var stat_max_frame_usec := 0
var stat_merge_usec := 0
var stat_coll_usec := 0
var stat_draw_surfaces_before := 0
var stat_state_max := {}


func _ready():
	drone = _get_drone()
	_thread = Thread.new()
	_thread.start(_instantiate_city, Thread.PRIORITY_LOW)


func _get_drone():
	var n = get_parent()
	while n != null and n.name != "world":
		n = n.get_parent()
	return n.find_child("drone") if n else null


func _instantiate_city():
	return CityScene.instantiate()


func _exit_tree():
	if _thread != null and _thread.is_started():
		var c = _thread.wait_to_finish()
		if c != null and running_city == null:
			c.free()
	_thread = null


func _process(_delta):
	var t0 = Time.get_ticks_usec()
	match _state:
		"instancing":
			if _thread.is_alive():
				return
			running_city = _thread.wait_to_finish()
			_thread = null
			_strip_static_imports(running_city)
			running_city.visible = false
			add_child(running_city)
			_hold_bodies()
			city_loaded = true
			_state = "merging"
		"merging":
			while _merge_i < _meshes.size() and Time.get_ticks_usec() - t0 < budget_usec:
				_merge_one(_meshes[_merge_i])
				_merge_i += 1
			if _merge_i >= _meshes.size():
				_commit_keys = _tools.keys()
				_state = "committing"
			stat_merge_usec += Time.get_ticks_usec() - t0
		"committing":
			# One merged surface per frame (some are ~20k triangles).
			if not _commit_keys.is_empty():
				_commit_one(_commit_keys.pop_back())
			if _commit_keys.is_empty():
				_tools.clear()
				running_city.visible = true
				_state = "fading"
			stat_merge_usec += Time.get_ticks_usec() - t0
		"fading", "collision":
			if _state == "fading":
				_fade = minf(1.0, _fade + _delta / fade_in_time)
				for mi in _merged:
					mi.transparency = 1.0 - _fade
				if _fade >= 1.0:
					for mi in _merged:
						mi.transparency = 0.0
					_state = "collision"
			var tc = Time.get_ticks_usec()
			while _coll_i < _meshes.size() and Time.get_ticks_usec() - t0 < budget_usec:
				_meshes[_coll_i].create_trimesh_collision()
				_coll_i += 1
			stat_coll_usec += Time.get_ticks_usec() - tc
			if _coll_i >= _meshes.size() and _state == "collision":
				_state = "done"
				_release_bodies()
				set_process(false)
	var us = Time.get_ticks_usec() - t0
	stat_max_frame_usec = maxi(stat_max_frame_usec, us)
	if us > stat_state_max.get(_state, 0):
		stat_state_max[_state] = us


## The city's rigid bodies (city.gd's NPCs, spawned in its _ready) exist
## before the deck has any collision - the trimesh colliders are built a few
## per frame over the next seconds - so they fell straight through the city
## and out of the sky. Hold them frozen in place until the colliders exist.
var _held: Array = []

func _hold_bodies() -> void:
	for b in running_city.find_children("*", "RigidBody3D", true, false):
		if not b.freeze:
			b.freeze = true
			_held.append(b)


func _release_bodies() -> void:
	for b in _held:
		if is_instance_valid(b):
			b.freeze = false
	_held.clear()


func _strip_static_imports(n: Node) -> void:
	if n.get_script() == StaticImportScript:
		n.set_script(null)
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			if _visible_in(n, mi) and mi.mesh != null:
				_meshes.append(mi)
		return
	for c in n.get_children():
		_strip_static_imports(c)


static func _visible_in(root: Node, n: Node) -> bool:
	var cur = n
	while cur != null and cur != root.get_parent():
		if cur is Node3D and not cur.visible:
			return false
		cur = cur.get_parent()
	return true


func _rel_xform(n: Node) -> Transform3D:
	var t = Transform3D()
	var cur = n
	while cur != null and cur != running_city:
		if cur is Node3D:
			t = cur.transform * t
		cur = cur.get_parent()
	return t


func _merge_one(mi: MeshInstance3D) -> void:
	var xf = _rel_xform(mi)
	var mesh: Mesh = mi.mesh
	for s in mesh.get_surface_count():
		stat_draw_surfaces_before += 1
		var mat = mi.get_active_material(s)
		var fmt = mesh.surface_get_format(s) & (Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV | Mesh.ARRAY_FORMAT_TEX_UV2)
		var key = str(mat.get_instance_id() if mat else 0) + ":" + str(fmt)
		var entry = _tools.get(key)
		if entry == null:
			var st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			entry = {"st": st, "mat": mat}
			_tools[key] = entry
		entry.st.append_from(mesh, s, xf)
	mi.visible = false


func _commit_one(key) -> void:
	var e = _tools[key]
	var am: ArrayMesh = e.st.commit()
	if am.get_surface_count() > 0:
		am.surface_set_material(0, e.mat)
		var mi = MeshInstance3D.new()
		mi.name = "merged_" + str(_merged.size())
		mi.mesh = am
		mi.visibility_range_end = visibility_end
		mi.visibility_range_end_margin = visibility_end * 0.05
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.transparency = 1.0
		running_city.add_child(mi)
		_merged.append(mi)
