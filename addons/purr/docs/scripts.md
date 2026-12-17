# Simulated scripts

A script is part of the match when it extends one of the simulated classes instead of a Godot node. Every other script
(a HUD, a camera, a sound) stays plain GDScript and runs on this machine alone.

## Which class to extend

| Extend | Instead of | For |
|---|---|---|
| `SimulatedIdentity` | `Node3D` | Anything in 3D without physics |
| `SimulatedIdentity2D` | `Node2D` | Anything in 2D without physics, and 2D managers |
| `SimulatedRigidBody3D`, `SimulatedRigidBody2D` | `RigidBody3D`, `RigidBody2D` | A body that falls and collides |
| `SimulatedCharacterBody3D`, `SimulatedCharacterBody2D` | `CharacterBody3D`, `CharacterBody2D` | A character moved with `move_and_slide()` |
| `SimulatedAnimatableBody3D`, `SimulatedAnimatableBody2D` | `AnimatableBody3D`, `AnimatableBody2D` | A moving platform or door |
| `SimulatedArea3D`, `SimulatedArea2D` | `Area3D`, `Area2D` | A zone that notices who enters and leaves |
| `SimulatedComponent` | `Node` | A child that adds data to the node above it |
| `SimulatedSystem` | `RefCounted` | Code over many nodes, with no node of its own |
| `SimulatedEvents` | `Node`, as an autoload | Signals the whole match hears |

Walls and floors need no script: plain `StaticBody3D`, `StaticBody2D` and `TileMapLayer` nodes of your main scene are
in the match by themselves.

## The match's and this machine's

A leading underscore says which is which.

```gdscript
var health: int = 3                          # The match's: the same on every machine
@export var speed: float = 8.0               # The match's, set in the Inspector
static var total_score: int = 0              # The match's, one for the whole match

@onready var _visual: Node3D = $Visual       # This machine's
var _flash: float = 0.0                      # This machine's
```

- **The match's fields** have a type, and are sent, corrected and checked every tick. Change them only in simulated
  functions.
- **This machine's fields** start with `_`. Use them in `_process`, and in what `Simulated.view`, `Simulated.local` and
  `Simulated.verified` run ([Views and local code](views.md)).
- **A node dragged into a field in the Inspector** (`@export var goal: Goal`, `@export var doors: Array[Door]`) is the
  match's too. It has to be one the match has: a simulated script's, or a physics body. For any other (a camera, a
  label), start the field's name with `_`.
- **Simulated functions** are the ones you register with `Simulated.on` or `Simulated.command`, and the helpers they
  call. A helper's name doesn't start with `_`.

## Registering in _ready()

Say what the script listens to at the very top of `_ready()`, one line after another, before anything else:

```gdscript
func _ready() -> void:
	Simulated.on(tick, _sim_tick)                            # Every tick of the match
	Simulated.on(hit_taken, _on_hit_taken)                   # A signal, in the match
	Simulated.on(Simulated.player_left, _on_player_left)     # A player left
	Simulated.local(hit_taken, _on_hit_local)                # The same signal, for this machine's effects
```

To run before or after something else, add it to the line: `Simulated.on(tick, _steer).before(Stages.PHYSICS)`,
`.after(Stages.PHYSICS)`, `.before(OtherClass)` or `.after(OtherClass)`.

## What you can write

- **Types**: `int`, `float`, `bool`, `String`, vectors, `Quaternion`, enums, other simulated nodes, typed arrays
  (`Array[Player]`) and typed dictionaries (`Dictionary[String, int]`). Their usual methods work.
- **Enums**: `enum ZoneKind { SAFE, REPAIR = 2, HAZARD }`, as field types, dictionary keys and `match` arms.
- **Inheritance**: `class_name Coin extends Pickup`, where `Pickup` is simulated. Override its functions, and find both
  with `Simulated.find_all(Pickup)`.
- **Moving and turning**: `translate`, `rotate_y`, `look_at` and the others work as in Godot, with `Quaternion` math.
- **Waiting**: `await get_tree().create_timer(0.4).timeout`, `await get_tree().physics_frame`, or a function of yours
  that waits. It is the match's time, so it stops while the match is paused.

A line the match can't run is refused before Play, with what to write instead.

## Random numbers

`randf()`, `randi()`, `randf_range(from, to)` and `randi_range(from, to)` give the same numbers on every machine. Don't
call `randomize()` or `seed()`.

## Data on a child, code over many nodes

A `SimulatedComponent` child adds data to the simulated node above it. A `SimulatedSystem` then runs over every node
that has the parts its function asks for:

```gdscript
class_name StunSystem
extends SimulatedSystem


static func _ready() -> void:
	Simulated.on(Simulated.tick, decay).before(Stages.PHYSICS)


static func decay(guard: SentinelGuard, stunnable: Stunnable, delta: float) -> void:
	stunnable.seconds_left = maxf(0.0, stunnable.seconds_left - delta)
```

Use this instead of `get_node(...)` in simulated code. A system holds no state of its own.
