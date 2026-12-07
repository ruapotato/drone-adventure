extends RefCounted
## The little things townsfolk carry and use (features/townlife): one merged,
## cached mesh each (features/animals/animal_mesh.gd), no shadows, drawn
## inside 90 m only.

const K = preload("res://features/animals/animal_mesh.gd")

const WOOD := Color("#8a6238")
const IRON := Color("#34383c")
const RED := Color("#b8362c")


static func make(kind: String) -> MeshInstance3D:
	var mi: MeshInstance3D = K.instance("townlife_" + kind, func(): return _parts(kind))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 90.0
	return mi


static func _parts(kind: String) -> Array:
	var p: Array = []
	match kind:
		"bench":     # seat top at 0.42, faces +z
			p.append([K.box(Vector3(1.6, 0.06, 0.46)), K.xf(Vector3(0, 0.39, 0.02)), WOOD])
			p.append([K.box(Vector3(1.6, 0.42, 0.06)), K.xf(Vector3(0, 0.68, -0.24), Vector3(-10, 0, 0)), WOOD])
			for x in [-0.7, 0.7]:
				p.append([K.box(Vector3(0.07, 0.38, 0.44)), K.xf(Vector3(x, 0.19, 0.0)), IRON])
				p.append([K.box(Vector3(0.07, 0.06, 0.5)), K.xf(Vector3(x, 0.6, 0.0)), IRON])
		"chair":     # a porch chair
			p.append([K.box(Vector3(0.52, 0.05, 0.5)), K.xf(Vector3(0, 0.4, 0.0)), Color("#e8e2d0")])
			p.append([K.box(Vector3(0.52, 0.55, 0.05)), K.xf(Vector3(0, 0.7, -0.25), Vector3(-8, 0, 0)), Color("#e8e2d0")])
			for x in [-0.23, 0.23]:
				for z in [-0.21, 0.21]:
					p.append([K.box(Vector3(0.05, 0.4, 0.05)), K.xf(Vector3(x, 0.2, z)), Color("#d8d0bc")])
		"broom":     # held in front, bristles on the ground
			p.append([K.cyl(0.015, 0.015, 1.35), K.xf(Vector3(0, 0.7, 0.55), Vector3(-22, 0, 0)), WOOD])
			p.append([K.box(Vector3(0.34, 0.14, 0.07)), K.xf(Vector3(0, 0.07, 0.82)), Color("#d9b04a")])
		"mower":     # pushed, handle toward -z
			p.append([K.box(Vector3(0.5, 0.2, 0.62)), K.xf(Vector3(0, 0.2, 1.25)), RED])
			p.append([K.box(Vector3(0.24, 0.14, 0.24)), K.xf(Vector3(0, 0.36, 1.25)), IRON])
			for x in [-0.27, 0.27]:
				for z in [1.02, 1.48]:
					p.append([K.cyl(0.09, 0.09, 0.05), K.xf(Vector3(x, 0.09, z), Vector3(0, 0, 90)), IRON])
				p.append([K.cyl(0.012, 0.012, 0.95), K.xf(Vector3(x * 0.8, 0.7, 0.75), Vector3(-32, 0, 0)), IRON])
			p.append([K.cyl(0.014, 0.014, 0.46), K.xf(Vector3(0, 1.1, 0.5), Vector3(0, 0, 90)), IRON])
		"umbrella":  # in the right hand
			p.append([K.cyl(0.012, 0.012, 1.0), K.xf(Vector3(-0.24, 1.55, 0.22)), IRON])
			p.append([K.cyl(0.02, 0.62, 0.2), K.xf(Vector3(-0.24, 2.08, 0.22)), Color("#2f5f9a")])
		"hat":       # a bowler; origin at the brim
			p.append([K.cyl(0.19, 0.19, 0.015), K.xf(Vector3(0, 0.01, 0)), RED])
			p.append([K.sphere(0.13, 0.2), K.xf(Vector3(0, 0.06, 0)), RED])
		"cat":
			var c = Color("#d98a2b")
			p.append([K.box(Vector3(0.1, 0.1, 0.3)), K.xf(Vector3(0, 0.17, 0)), c])
			p.append([K.box(Vector3(0.1, 0.09, 0.1)), K.xf(Vector3(0, 0.24, 0.18)), c])
			for x in [-0.035, 0.035]:
				p.append([K.box(Vector3(0.03, 0.04, 0.02)), K.xf(Vector3(x, 0.3, 0.19)), c])
				for z in [-0.1, 0.1]:
					p.append([K.box(Vector3(0.03, 0.12, 0.03)), K.xf(Vector3(x, 0.06, z)), Color("#f2efe6")])
			p.append([K.box(Vector3(0.025, 0.22, 0.025)), K.xf(Vector3(0, 0.3, -0.16), Vector3(-20, 0, 0)), c])
		"pigeon":
			var g = Color("#8d949c")
			p.append([K.sphere(0.06, 0.1), K.xf(Vector3(0, 0.09, 0), Vector3.ZERO, Vector3(1, 1, 1.6)), g])
			p.append([K.sphere(0.035), K.xf(Vector3(0, 0.16, 0.07)), Color("#5b6d7a")])
			p.append([K.box(Vector3(0.015, 0.015, 0.03)), K.xf(Vector3(0, 0.155, 0.115)), Color("#d9a441")])
		"map":       # an unfolded map held out front
			p.append([K.box(Vector3(0.5, 0.34, 0.01)), K.xf(Vector3(0, 1.12, 0.42), Vector3(-50, 0, 0)), Color("#efe9d2")])
			p.append([K.box(Vector3(0.2, 0.1, 0.012)), K.xf(Vector3(-0.08, 1.13, 0.425), Vector3(-50, 0, 0)), Color("#7fae6b")])
	return p
