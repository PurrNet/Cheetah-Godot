<!-- Written by the framework's docs tool from its shared page input.md: edit that page and write it again, not this file. -->

# Input in a simulated game

Your simulated code reads the players' input, and you write no networking for it. Each tick every player's input is
sent, and every machine runs your code with the same input, rolled back and replayed with the match.

## Whose input it is

A method that runs for an object reads the input of **the player who owns the object**, on every machine. An object
nobody owns reads **the host's**.

```gdscript
class_name Mover
extends SimulatedIdentity

@export var speed := 5.0


func _ready() -> void:
	Simulated.on(tick, _move)


func _move(delta: float) -> void:                    # reads the owner's actions
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	position += Vector3(input.x, 0.0, input.y) * speed * delta
```

In a game of one player that is the player's. In a game of several, give each player's object its owner where you
make it:

```gdscript
class_name Spawner
extends SimulatedIdentity

@export var player_scene: PackedScene


func _ready() -> void:
	Simulated.on(Simulated.player_joined, _join)


func _join(player: int) -> void:
	var body := player_scene.instantiate() as Mover
	body.give_ownership(player)                      # their input moves it
	add_sibling(body)
```

A `_process` reads **this machine's** input, this frame's: it only shows.

A menu button that changes the match sends a command instead: [Commands](commands.md).

## Actions, keys and buttons

Make your actions in **Project Settings > Input Map** and read them in a tick, as usual.

```gdscript
class_name Shooter
extends SimulatedIdentity

var shots := 0
var heading := 0.0
var sprinting := false


func _ready() -> void:
	Simulated.on(tick, _aim)


func _aim(_delta: float) -> void:
	var turn := Input.get_axis("move_left", "move_right")
	heading -= turn * 0.05
	if Input.is_action_just_pressed("fire"):
		shots += 1
	sprinting = Input.is_key_pressed(KEY_SHIFT)
```

| You write | The match reads |
|---|---|
| `Input.is_action_pressed("fire")`, `is_action_just_pressed`, `is_action_just_released` | the action held, going down this tick, going up this tick |
| `Input.get_action_strength("fire")` | how far the action is pressed, `0` to `1`, past its deadzone |
| `Input.get_axis("left", "right")`, `Input.get_vector("left", "right", "up", "down")` | as Godot's: two actions' strengths as a number; four as a vector with one round deadzone, the one given or the four actions' average |
| `Input.is_key_pressed(KEY_W)`, `Input.is_physical_key_pressed(KEY_W)` | that key held |

An action is named with a string written there, `Input.is_action_pressed("jump")`, and one the Input Map doesn't have
is refused (`PGD0027`), with where to add it. A key is a `KEY_` constant written there. Another `Input` method is
refused (`PGD0025`): read an action, an axis, a vector or a key instead.

## The camera and the pointer

```gdscript
class_name Aimer
extends SimulatedIdentity

var target := Vector3.ZERO


func _ready() -> void:
	Simulated.on(tick, _aim)


func _aim(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var mouse := get_viewport().get_mouse_position()
	var from := camera.project_ray_origin(mouse)
	var to := from + camera.project_ray_normal(mouse) * 100.0
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	if hit:
		target = hit.position
```

**In simulated code, the viewport's camera is the camera of the player who owns the node**, on that player's machine,
and the viewport's mouse position is that player's pointer. What your code asks of them (a ray through the pointer, a
place in the world under it, a fraction of the screen) is worked out on the owner's machine every frame and sent as
the owner's input. Every other machine uses what the owner's machine sent, so the node aims the same way everywhere.
A query after it is the match's own, on the match's bodies. A node nobody owns reads the host's camera.

This works for an expression made of the viewport's camera, the pointer, the screen's size, what a camera works out,
the camera's own numbers (its field of view, a 2D camera's zoom), numbers and Godot's vector math. Keep the answer in
a local and use it as you like. You add nothing to your scene for it, and it works the same in an exported game. The
same expression written twice is sent once.

Make the camera that shows the player's view current. In a scene with none the values are zero, and the Output panel
says so once.

| What you ask | Written |
|---|---|
| The camera and the pointer | `get_viewport().get_camera_3d()`, `get_viewport().get_mouse_position()` |
| The screen's size | `get_viewport().get_visible_rect().size`, `get_viewport_rect().size` |
| What a camera works out | `project_ray_origin`, `project_ray_normal`, `project_position`, `unproject_position`, `is_position_behind`, a 2D camera's `get_screen_center_position` |
| The camera's numbers | `fov`, `zoom` |
| The pointer in the 2D world | `get_global_mouse_position()`, through the owner's `Camera2D` |

**Refused, with what to write instead:**

- **A pixel place kept in a variable of the node** (`at = get_viewport().get_mouse_position()`): another player's
  screen is another size. Keep what it means: a place in the world (`camera.project_position(mouse, 10.0)`), a ray, or
  a fraction of the screen (`mouse / get_viewport().get_visible_rect().size`). A pixel place kept in a local is fine.
- **Something the match holds, asked of the camera** (`camera.unproject_position(position)`): the owner's machine
  works the camera out before the tick, so it can only be asked of numbers and of what the camera and the pointer say.
  Ask it of the world place the other way around, or show it in a view.
- **Godot's own members of the camera node** (`camera.global_position`): the camera is the player's machine's. Use
  what it works out (`project_ray_origin`), or read it in a view.
- **In a handler of the whole match** (`Simulated.player_joined`), **after an `await`**, and **in a command**: none is
  one player's tick. Ask the camera in a tick, or where you send the command, and pass the answer.

## Your own input

## Where the simulation differs

- **A tick, not a frame.** A key going down is true for one tick. A key tapped between two ticks is not lost.
- **Whose input.** In your engine, input is this machine's. In simulated code it is the owner's, on every machine.

- **One pad a machine.** A second gamepad on one machine isn't read.
