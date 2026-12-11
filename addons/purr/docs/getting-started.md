# Getting Started with GDScript

A script participates in the deterministic match when it extends one of Purr's simulated base classes instead of a plain Godot node. All other scripts (HUDs, particle effects, cameras, audio) stay plain GDScript on this machine only.

## 1. Simulated base classes

| Base class | Godot node | What it simulates |
|---|---|---|
| `SimulatedIdentity` | `Node3D` | 3D entity with simulated `Transform` |
| `SimulatedRigidBody3D` | `RigidBody3D` | Dynamic 3D body (Box3D) with `CollisionShape3D` children |
| `SimulatedAnimatableBody3D` | `AnimatableBody3D` | Kinematic 3D body (Box3D) |
| `SimulatedArea3D` | `Area3D` | 3D sensor/trigger (`body_entered` / `body_exited`) |
| `SimulatedRigidBody2D` | `RigidBody2D` | Dynamic 2D body (Box2D) |
| `SimulatedAnimatableBody2D` | `AnimatableBody2D` | Kinematic 2D body (Box2D) |
| `SimulatedCharacterBody2D` | `CharacterBody2D` | 2D character with `move_and_slide()` (Box2D) |
| `SimulatedArea2D` | `Area2D` | 2D sensor/trigger |
| `SimulatedComponent` | `Node` | Pure data/logic child attached to a simulated entity |
| `SimulatedSystem` | `RefCounted` | Static match-wide system (no scene node) |
| `SimulatedEvents` | `Node` (Autoload) | Match-wide signals (`Events.round_over.emit(...)`) |

Plain `StaticBody3D` / `StaticBody2D` / `TileMapLayer` nodes in your main scene are baked automatically into Box3D / Box2D scenery — they do not need a simulated script.

## 2. Simulated vs. local fields & functions

Inside a simulated script, **the leading underscore `_` separates local-only state from match state**:

- **Simulated fields**: typed `var` without a leading `_` (e.g., `var health: int = 3`, `@export var speed: float = 8.0`, `var facing: Vector3 = Vector3.FORWARD`, `static var total_score: int = 0`). Synced, rolled back, and hashed every tick.
- **Local-only fields**: any `var` / `static var` starting with `_` (e.g., `@onready var _visual: Node3D = $Visual`, `var _flash: float = 0.0`). Never part of the match; read/written only in `_process`, `Simulated.view(...)`, `Simulated.local(...)`, or `Simulated.verified(...)`.
- **Simulated functions**: handlers registered via `Simulated.on(...)` / `Simulated.command(...)`, plus non-`_` helper functions they call.
- **Local functions**: `_process(delta)` and `_`-prefixed helpers not registered with `Simulated.on`/`Simulated.command` (or registered with `Simulated.local` / `Simulated.verified`).

## 3. Registering handlers in `_ready()`

Place all `Simulated.on`, `Simulated.local`, `Simulated.verified`, and `Simulated.command` calls **consecutively at the very top of `_ready()`**, before any other statements:

```gdscript
class_name Player
extends SimulatedRigidBody3D

@export var projectile_scene: PackedScene
var health: int = 3
var score: int = 0
var facing: Vector3 = Vector3(0.0, 0.0, -1.0)

signal hit_taken(amount: int, attacker: Player, hit_pos: Vector3)

@onready var _visual: Node3D = $Visual
var _flash: float = 0.0


func _ready() -> void:
	Simulated.on(tick, _sim_tick)
	Simulated.on(hit_taken, _on_hit_taken)
	Simulated.on(Simulated.player_left, _on_player_left)
	Simulated.local(hit_taken, _on_hit_local)


func _sim_tick(_delta: float) -> void:
	var move := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var dir := Vector3(move.x, 0.0, move.y)
	if dir.length_squared() > 0.001:
		facing = dir.normalized()
		linear_velocity = facing * 8.0
	else:
		linear_velocity = Vector3.ZERO
	if Input.is_action_just_pressed("fire"):
		var proj := projectile_scene.instantiate() as Projectile
		proj.position = position + facing * 0.9
		proj.direction = facing
		proj.shooter = self
		add_sibling(proj)


func _on_hit_taken(amount: int, attacker: Player, hit_pos: Vector3) -> void:
	health -= amount
	Simulated.view(func(): _spawn_hit_fx(hit_pos))
	if health <= 0:
		health = 3
		position = Vector3(0.0, 1.0, 0.0)
		linear_velocity = Vector3.ZERO
		if attacker != null:
			attacker.score += 1


func _on_player_left(player: int) -> void:
	if owner_id == player:
		queue_free()


func _on_hit_local(_amount: int, _attacker: Player, _hit_pos: Vector3) -> void:
	_flash = 0.2


func _spawn_hit_fx(at: Vector3) -> void:
	# Visual-only node spawned on this machine
	pass


func _process(delta: float) -> void:
	_flash = maxf(0.0, _flash - delta)
```

## 4. Spawning players and `PackedScene`s

- Listen to `Simulated.player_joined` in a scene node (such as an `Arena` script):
  ```gdscript
  class_name Arena
  extends SimulatedIdentity

  @export var player_scene: PackedScene
  var next_spawn: int = 0

  func _ready() -> void:
  	Simulated.on(Simulated.player_joined, _on_player_joined)

  func _on_player_joined(player: int) -> void:
  	var p := player_scene.instantiate() as Player
  	p.position = Vector3(next_spawn * 4.0, 1.0, 0.0)
  	p.give_ownership(player)
  	add_child(p)
  	next_spawn += 1
  ```
- **Instantiation rules**: always type the spawned root (`var p := scene.instantiate() as ClassName`), set `position` / `global_position` / `quaternion`, its simulated fields, and `give_ownership(player)` **before** calling `add_child(p)` or `add_sibling(p)`, and do not read/write `p` afterwards.
- **Signals & ownership**: `owner_id` (`int`, `0` when unowned) and `is_owner` (`bool`) are available on every simulated node. `Simulated.find_all(Player)` works both in simulated code and in plain HUD `_process` scripts.

## 5. Input & Raycasts

- **Input**: define actions in `Project Settings > Input Map` (`project.godot` `[input]`); `PurrBuild` automatically lowers `Input.get_vector(...)`, `Input.is_action_pressed(...)`, `Input.is_action_just_pressed(...)`, `Input.is_action_just_released(...)`, and `Input.get_axis(...)` for the owning player's devices.
- **3D Raycasts**:
  ```gdscript
  var query := PhysicsRayQueryParameters3D.create(from, to)
  var hit := get_world_3d().direct_space_state.intersect_ray(query)
  if not hit.is_empty():
  	var collider = hit.collider
  	if collider is Player and collider != shooter:
  		(collider as Player).hit_taken.emit(1, shooter, hit.position)
  ```

## 6. Networking & Sessions

- Pressing **Play** starts a local host match automatically through the `Purr` autoload (`PurrRunner`).
- **PurrLay rooms (default)**: `Session.open()` hosts a room (read the room code from `Session.room`); `Session.join(code)` joins it; `Session.leave()` leaves.
- **Direct UDP (LAN / local tests)**: set `Purr.godot_network = true` (and optionally `Purr.bind_address = "127.0.0.1"`), then call `Session.open(7777)` on the host and `Session.join("127.0.0.1:7777")` on clients.

## 7. Headless testing

- Build from CLI: `PurrBuild.new().run(true)` in a `SceneTree` script.
- Run your main scene with debugger warnings checked: `godot --headless --path . -d --quit-after 60`.
- Inject keyboard input in headless tests by constructing an `InputEventKey` (setting `physical_keycode`, `keycode`, `pressed`) and calling `Purr._input(ev)` on the `/root/Purr` autoload.
