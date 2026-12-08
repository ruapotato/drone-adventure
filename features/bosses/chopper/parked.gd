extends Node3D
## The lasting consequence of beating Sky Hog One: it sits beside the
## sheriff's office, out of fuel, with a parking ticket on its windscreen
## and Deputy "Skids" Malloy next to it, complaining. Built by bosses.gd when
## the pilot is in town and the fight has been won.

const Base = preload("res://features/bosses/boss_base.gd")
const WantedHeli = preload("res://features/wanted/helicopter.gd")
const PersonScene = preload("res://features/people/person.tscn")

const GRIPES := [
	"Skids: Three weeks for a fuel truck. THREE. I've been watering it like a plant.",
	"Skids: They gave my helicopter a parking ticket. I work here!",
	"Skids: You fly real nice, kid. Don't tell the sheriff I said so.",
	"Skids: It's not 'grounded'. It's 'resting'. Like me.",
	"Skids: The mayor wants to put a slide on it. For the children. I said no. I'm losing.",
]

var mgr: Node = null
var _gripe := 0.0
var _i := 0


func place(office: Vector3) -> void:
	var at = office + Vector3(8.0, 0.0, 10.0)
	at.y = mgr.ground_y(at.x, at.z, office.y)
	global_position = at
	rotation.y = 0.6
	var heli = Node3D.new()
	heli.set_script(WantedHeli)
	add_child(heli)
	heli.position = Vector3(0, 1.4, 0)
	heli.set_physics_process(false)
	heli.set_process(false)
	for k in ["spot", "cone", "audio"]:
		var n = heli.get(k)
		if n:
			n.queue_free()
	Base.sign3d(self, "OUT OF GAS\ndo not ask", Vector3(2.4, 1.3, 0), 0.008, Color(1.0, 0.9, 0.5), true)
	Base.box(self, Vector3(0.06, 1.0, 0.06), Vector3(2.4, 0.5, 0), Base.mat(Color(0.5, 0.4, 0.3)))
	Base.box(self, Vector3(0.3, 0.02, 0.18), Vector3(0, 2.0, -2.2), Base.mat(Color(1.0, 0.9, 0.3)), Vector3(40, 0, 0))   # the ticket
	Base.cyl(self, 0.25, 0.3, 0.45, Vector3(-2.2, 0.22, 1.5), Base.mat(Color(0.9, 0.2, 0.15)))                          # an empty jerry can
	var p = PersonScene.instantiate()
	p.preset = "deputy"
	p.seed = 31
	p.stay_put = true
	p.look_range = 30.0
	add_child(p)
	p.position = Vector3(-2.6, 0, -1.2)
	Base.sign3d(self, "Deputy \"Skids\" Malloy\npilot, Sky Hog One (resting)", Vector3(-2.6, 2.2, -1.2), 0.004, Color(0.9, 0.95, 1.0), true)
	print("[bosses] Sky Hog One is parked at ", at)


func _process(delta: float) -> void:
	_gripe -= delta
	if _gripe > 0.0 or mgr.drone == null or not is_instance_valid(mgr.drone):
		return
	_gripe = 1.0
	if mgr.drone.global_position.distance_to(global_position) < 9.0:
		_gripe = 25.0
		mgr.toast(GRIPES[_i % GRIPES.size()], 4.0)
		_i += 1
