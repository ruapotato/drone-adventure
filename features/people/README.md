# People

Stylised low-poly humans with procedural animation. They replace the old
`native/blue_import.tscn` "floppy guy", whose only animation was a kick-dance.

## Files

- `person.tscn` / `person.gd` (`class_name Person`): the node you place.
- `person_builder.gd`: builds the rig and the mesh for a preset and seed, and
  caches the result.

## Using it

```gdscript
const PersonScene = preload("res://features/people/person.tscn")
var p = PersonScene.instantiate()
p.preset = "farmer"   # townsfolk / farmer / courier / doctor / coach
p.seed = 3            # outfit / proportions; -1 = random (one of 64)
add_child(p)          # feet at the origin, facing +Z
```

Set `preset` and `seed` before the node enters the tree. A Person has no
collision, so ground rays (`place_on_ground`) never hit it. Give it your own
body if it needs one.

### Exported settings

| field | default | |
|---|---|---|
| `preset` | townsfolk | the outfit family |
| `seed` | -1 | variation within the preset |
| `look_range` | 12 m | watches the target inside this range |
| `greet_range` | 6 m | waves once when the target comes this close (20 s cooldown) |
| `auto_greet` | true | |
| `turn_to_target` | true | turns its body, with little steps, when the head can't reach |
| `look_at_camera` | true | with no explicit target, it watches the active camera (the drone) |
| `walk_speed` | 1.3 m/s | used by `walk_to` |
| `anim_range` | 60 m | no animation beyond this camera distance |
| `visible_range` | 220 m | not drawn beyond this distance |
| `ground_mask` | 1 | used by `walk_to` to follow the ground |

### Methods

- `wave()`: one friendly wave (about 2 s).
- `talk(on)`: talking gestures on or off. `talk_for(seconds)` plays a burst.
- `cheer()`: arms up and two hops (about 2.4 s).
- `look_at_target(node)`: watch this node instead of the camera. Pass `null`
  to go back to the camera.
- `walk_to(pos)`: walk there with a calm walk, feet planted, snapping to the
  ground. Emits `arrived` when it gets there.
- `set_idle()`: stop walking and stop any gesture.
- `set_animating(on)`: hard on/off switch, for example from your own distance
  check.
- `is_walking()` and `is_animating()`.
- `set_pose(name)`: a held pose on top of everything else: `"sit"`,
  `"sweep"`, `"push"` (a mower), `"carry"` (right forearm up: an umbrella, a
  leash), `"salute"`, `"sleepwalk"`; `""` lets go. `duck(seconds)` crouches
  with the arms over the head.
- `driven = true`: an outside mover (features/townlife) steers the node, so
  the Person never turns itself.

If something else moves the node, such as an NPC `RigidBody3D` or a path
follower, the Person reads its speed and walks, or runs above about 2 m/s,
by itself. While it is being moved it eases back to the heading it had
relative to its parent, so it walks the way the body is going.

## How it works

- **Look.** About 40 primitives per person (cylinders, low spheres, boxes and
  tori), each bound rigidly to one of 15 bones. They are merged into one
  flat-shaded `ArrayMesh` with vertex colours and a single shared material.
  The result looks like jointed wooden figures but costs one surface and one
  material per person, with 1.4k to 1.9k triangles. Heads are about 1.25x
  life size so the figures stay readable from a drone. Hats, hi-vis and
  white coats make them readable from above.
- **Animation.** All animation is code that sets bone poses each frame:
  - Idle: breathing, a held weight shift, glances and blinks.
  - Looking: the head tracks the target first, the eyes lead it, and then the
    body turns.
  - Gestures: wave, talk and cheer, blended by weight.
  - Legs: two-bone IK. When standing, the feet stay planted in world space
    and take a step only when the body has turned or moved too far from them.
    When walking, the stance foot moves backwards exactly as fast as the body
    moves forwards, so the feet don't slide (measured mean slip is about
    1 cm/s).
- **Cost.** Each person checks its camera distance every 0.25 s:
  - under 25 m: updated every frame
  - 25 to 45 m: updated at 30 Hz
  - 45 to 60 m: updated at 20 Hz
  - beyond 60 m: frozen

  A nearby person costs about 0.03 to 0.09 ms of script time per frame.
