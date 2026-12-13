# Getting Started with GDScript

A script participates in the deterministic match when it extends one of Purr's simulated base classes instead of a plain Godot node. All other scripts (HUDs, particle effects, cameras, audio) stay plain GDScript on this machine only.

## 1. Simulated base classes

| Base class | Godot node | What it simulates |
|---|---|---|
| `SimulatedIdentity` | `Node3D` | 3D entity with simulated `Transform` |
| `SimulatedIdentity2D` | `Node2D` | 2D entity with simulated 2D `Transform` (no physics body) |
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

Plain `StaticBody3D` / `StaticBody2D` / `TileMapLayer` nodes in your main scene are baked automatically into Box3D / Box2D scenery. They do not need a simulated script.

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
- **Signals & ownership**: `owner_id` and `is_owner` (`bool`) are available on every simulated node. In plain GDScript (HUD / `_process`), `owner_id` is an `int` (`0` when unowned); inside simulated code it lowers to an opaque `PlayerID` (compare with `==` / `!=`, don't do integer arithmetic on `owner_id`. Store a separate `var slot: int` if you need a numeric index). `Simulated.find_all(Player)` works both in simulated code and in plain HUD `_process` scripts.

## 5. Input & Raycasts

- **Input**: define actions in `Project Settings > Input Map` (`project.godot` `[input]`); `PurrBuild` automatically lowers `Input.get_vector(...)`, `Input.is_action_pressed(...)`, `Input.is_action_just_pressed(...)`, `Input.is_action_just_released(...)`, and `Input.get_axis(...)` for the owning player's devices.
- **3D Physics baking**: `SimulatedRigidBody3D` automatically bakes `mass`, `gravity_scale`, `linear_damp`, `angular_damp`, `lock_rotation`, `axis_lock_linear_*`, `axis_lock_angular_*`, `collision_layer`/`collision_mask`, and child `CollisionShape3D` shapes (`BoxShape3D`, `SphereShape3D`, `CapsuleShape3D`, `ConvexPolygonShape3D`, `CylinderShape3D`, `ConcavePolygonShape3D`, `HeightMapShape3D`) into Box3D.
- **3D Raycasts**:
  ```gdscript
  var query := PhysicsRayQueryParameters3D.create(from, to)
  var hit := get_world_3d().direct_space_state.intersect_ray(query)
  if not hit.is_empty():
  	var collider = hit.collider
  	if collider is Player and collider != shooter:
  		(collider as Player).hit_taken.emit(1, shooter, hit.position)
  ```
- **2D Physics**: Godot's 2D units are pixels (`100 px = 1 m` in Box2D, default gravity `980 px/s²` downward `+Y`). Extend `SimulatedCharacterBody2D` (uses `velocity`, `move_and_slide()`, `is_on_floor()`), `SimulatedRigidBody2D`, `SimulatedAnimatableBody2D`, or `SimulatedArea2D` (`body_entered` / `body_exited`), and use `SimulatedIdentity2D` for non-body 2D managers/spawners. Plain `StaticBody2D` and `TileMapLayer` nodes bake automatically.

## 6. Commands, Deterministic Random, Inheritance & Collections

- **Commands (`Simulated.command` / `Simulated.send_command`)**: declare commands at the top of `_ready()` on a simulated node script, choosing `.with_ownership()` (only the entity's owner) or `.with_sender()` (first parameter receives the sending player):
  ```gdscript
  func _ready() -> void:
  	Simulated.command(rename).with_ownership()
  	Simulated.command(toggle_slow_mo).with_sender()

  func rename(new_name: String) -> void:
  	display_name = new_name

  func toggle_slow_mo(_sender: int) -> void:
  	Match.time_scale = 0.5 if Match.time_scale > 0.75 else 1.0
  ```
  Send from plain GDScript (HUD / tests) with `Simulated.send_command(player.rename, ["Ace"])` or `Simulated.send_command(arena.toggle_slow_mo, [])`.
- **Deterministic Random**: `randf()`, `randi()`, `randf_range(from, to)`, and `randi_range(from, to)` are lowered automatically to Purr's deterministic, rollback-safe PRNG (do not call `randomize()` or `seed()`).
- **Simulated Inheritance**: simulated classes can extend other simulated classes (`class_name Coin extends Pickup`), override helper methods (non-`_` names), and be queried polymorphically with `Simulated.find_all(Pickup)` (`if item is Coin`).
- **Strings, Enums & Typed Collections**: declare GDScript enums (`enum ZoneKind { SAFE, REPAIR = 2, HAZARD }`) inside simulated scripts, use them as field/parameter types, `Dictionary[ZoneKind, int]` keys, `match` arms, and `Simulated.changed` targets. Use typed arrays (`Array[String]`, `Array[int]`, `Array[Player]`) and dictionaries (`Dictionary[String, int]`, `Dictionary[int, bool]`). Common methods (`append`, `remove_at`, `clear`, `size`, `has`, `find`, `str(...)`, `strip_edges()`, `contains`) lower cleanly and sync live to GDScript view/HUD code.
- **Quaternion math**: `Quaternion.IDENTITY`, `Quaternion(axis, angle)`, `Quaternion(x, y, z, w)`, `Quaternion(Basis.looking_at(...))`, `Quaternion.from_euler(v)`, `q.slerp(to, t)`, `q.dot(other)`, `q.get_euler()`, `q.normalized()`, `q.inverse()`, `q * q`, and `q * v` are all lowered deterministically in simulated code.
- **Signals (`PGD0051`)**: every signal of a given name across the match is one Purr event type, so give signals with different parameter lists distinct names across unrelated scripts (or declare match-wide signals on a `SimulatedEvents` autoload).
- **Async Coroutines (`await`)**: simulated event handlers (`Simulated.on(spawned, _fuse)`) and simulated helper functions can `await get_tree().create_timer(0.4).timeout`, `await get_tree().physics_frame`, or `await my_async_helper()`. All run in deterministic match time (rolled back and paused when `Match.time_scale == 0`).
- **Runtime Ownership Transfer**: call `give_ownership(sender)` / `remove_ownership()` inside a `.with_sender()` command (or simulated handler) to transfer entity ownership dynamically; `.with_ownership()` commands automatically enforce the current owner.
- **`SimulatedComponent`, `SimulatedSystem` & Stage Ordering**:
  - Attach child nodes extending `SimulatedComponent` to compose pure data components onto a parent simulated entity. Simulated code queries parent + child components together via a `SimulatedSystem` (`static func _ready(): Simulated.on(Simulated.tick, decay).before(Stages.PHYSICS)` taking `(guard: SentinelGuard, stunnable: Stunnable, delta: float)`), rather than `get_node(...)`.
  - Chain `.before(Stages.PHYSICS)`, `.after(Stages.PHYSICS)`, `.before(OtherClass)`, or `.after(OtherClass)` on `Simulated.on(...)` to control execution order. (`SimulatedSystem` holds static systems only. Keep simulated state on a `SimulatedIdentity` or `SimulatedComponent`.)
- **Behavior Trees (`BehaviorTree`)**: declare `static var tree: BehaviorTree = BehaviorTree.selector([...])` and call `tree.run(self)` in a tick handler. Note that `selector` and `sequence` resume a `BehaviorStatus.RUNNING` child directly on the next tick without re-checking higher-priority branches. For per-tick priority selectors (e.g. Stunned > Chase > Patrol), return `BehaviorStatus.SUCCESS` from per-tick leaves or call `tree.reset(self)` on interrupts.
- **3D & 2D Character Controllers and Joints**: extend `SimulatedCharacterBody3D` or `SimulatedCharacterBody2D` (`velocity`, `move_and_slide()`, `is_on_floor()`, `get_floor_normal()`). Author `HingeJoint3D`, `PinJoint3D`, `SliderJoint3D`, `ConeTwistJoint3D`, `Generic6DOFJoint3D` (3D) or `PinJoint2D`, `DampedSpringJoint2D`, `GrooveJoint2D` (2D) in your `.tscn` scene. They bake to deterministic Box3D/Box2D joints automatically. To make any 3D joint breakable (or weld/fixed), add a `PurrJoint3D` child node with `@export var break_force` / `break_torque` / `fixed` (or set `purr_break_force` / `purr_break_torque` metadata on the `Joint3D`), and connect `Simulated.on(joint_broke, _on_joint_broke)` (taking `(other: Node3D, force: Vector3, torque: Vector3)` or 0/1 args) on the joined `SimulatedRigidBody3D`.
- **Direct State Hiding (`Visibility`, `Audience`, `VisibilityGroup`)**: hide individual simulated scripts or entire entities from players outside an audience: create `Audience.all`, `Audience.none`, `Audience.only(owner_id)`, or `Audience.from(players)` (`aud.add(p)`, `aud.remove(p)`, `aud.contains(p)`), manage shared groups with `Visibility.create_group(aud)` / `Visibility.update_group(group, aud)` / `Visibility.destroy_group(group)`, attach entity visibility with `Visibility.set_group(self, group)` (also supported on spawned scenes before `add_child`), or hide a specific simulated class with `Visibility.set_component(self, SecretVault, Audience.only(owner_id))` / `Visibility.reset_component(self, SecretVault)`. Note that a listen-server host runs the authoritative world and sees all entities locally; remote clients (and all clients on a dedicated server) receive wire-filtered streams and fire `Simulated.local(shown, ...)` / `Simulated.local(hidden, ...)`.
- **Deterministic Navigation (`Navigation.NavMesh`)**: construct walkable triangle meshes (`var nav := Navigation.NavMesh.new()` or `Navigation.NavMesh.from_mesh(geo_mesh)`, populate `vertices`/`indices`/`areas`/`costs` and call `nav.build()`. Note `from_mesh` calls `build()` immediately, so if you edit `areas` or `costs` afterwards call `nav.build()` again), then query deterministic A* + funnel paths (`var status := nav.find_path(from, to, corners[, mask])` returning `Navigation.PathStatus.COMPLETE` / `PARTIAL` / `INVALID`), surface raycasts (`var hit := nav.raycast(from, to[, mask])` -> `hit.hit` is `true` when **blocked**, `hit.point` is the stop point), and nearest walkable points (`var near := nav.nearest(pos[, mask])` -> `near.found`, `near.triangle` is `-1` when none found, `near.point`). Area bitmasks use `1 << area` (default `-1` allows all areas). Note: `find_path` snaps `to` via `nearest(to, mask)` before A*, so `PARTIAL` is returned when `to` is in an allowed area separated from `from` by an excluded barrier (e.g. a locked doorway strip).
- **2D/3D Physics Queries, Runtime Layer Toggling & Lag Compensation (`Simulated.rewind_2d` / `rewind_3d`)**: use `PhysicsRayQueryParameters2D`/`3D` (`intersect_ray`) and `PhysicsShapeQueryParameters2D`/`3D` (`intersect_shape`, `cast_motion`, with `Transform2D(angle, pos)` inline on `sq.transform`) with `collision_mask`. Simulated 2D/3D bodies also support toggling `collision_layer`, `collision_mask`, `set_collision_layer_value(bit, bool)`, and `set_collision_mask_value(bit, bool)` at runtime inside simulated code. For lag-compensated hitscan, set `purr/max_rewind = 1.0` in `project.godot`, enable `@export var rewind := true` on moving target bodies, and query `Simulated.rewind_2d()` / `Simulated.rewind_3d()` from an owned entity.
- **Deterministic Animation (`PurrAnimator`)**: attach `PurrAnimator`, `AnimationTree` (`AnimationNodeStateMachine` / `AnimationNodeBlendSpace1D`; add an `"Any"` node for Any-State transitions, use `advance_expression`, `advance_condition`, and `SWITCH_MODE_AT_END`), `AnimationPlayer`, and an optional `Skeleton3D` as direct children of a simulated node. Method-call tracks on `Animation` clips dispatch matching GDScript `signal`s as simulated events; `PurrRunner` disables local playback and syncs sampled `Skeleton3D` bone poses automatically. Drive parameters in simulated code with `anim.set_float(...)`, `anim.set_trigger(...)`, and `anim.get_current_state_info()`.
- **Checkpoints & Runtime Desync Check**: call `Purr.set_desync_check(true)` to re-verify every tick at runtime, `var cp := Purr.save_checkpoint()` to capture a deterministic `PackedByteArray` snapshot, and `Purr.load_checkpoint(cp)` to restore the match back to that exact tick and state.
- **Dynamic Runtime Parenting (`reparent`, `get_parent`, `get_child_count`, `get_child`)**: call `reparent(new_parent)` (preserves world position/rotation) or `reparent(new_parent, false)` (keeps/sets local coordinates immediately) on any `SimulatedIdentity` / `SimulatedIdentity2D` (or another entity reference), and `reparent(null)` to detach back to its home parent. Query hierarchy links with `get_parent()`, `get_child_count()`, and `get_child(i)`. Hierarchy changes apply at the end of the tick, so pass `reparent(parent, false)` if you assign `position`/`quaternion`/`scale` in the same function (`PGD0105`). Physics bodies (`SimulatedRigidBody3D`, `SimulatedCharacterBody3D`, etc.) move in physics space and cannot be reparented or targeted by `reparent()` (`PGD0104`). `PurrRunner` mirrors runtime reparenting in Godot's scene tree automatically.
- **Frame Interpolation & Teleporting (`Simulated.snap`)**: continuous `float`/`Vector2`/`Vector3` fields on simulated nodes are interpolated between ticks when read from `_process` or tests; call `Simulated.snap(self)` (or `Simulated.snap(other)` / `Simulated.snap(field)`) when teleporting so views jump immediately without an interpolated mid-jump frame, and use `int`/`bool` flags, signals, or `Simulated.view` for discrete one-shot values.
- **Reactive field handlers (`Simulated.changed`)**: at the top of `_ready()`, register `Simulated.changed(heat, _on_heat_changed)` (match-side) or `Simulated.changed_local("heat", _on_heat_local)` / `Simulated.changed_verified("heat", _on_heat_verified)` (this machine) with `()`, `(new_val: T)`, or `(old_val: T, new_val: T)` matching the watched field's type (primitives, vectors, enums, and node references). A match-side `Simulated.changed` handler on a `static var` cannot read or write instance fields on `self` (mutate `static var`s or emit a signal instead).
- **Procedural Geometry & Runtime Mesh Colliders**: build meshes in simulated code with `var mesh := Geometry.MeshData.new()` (`add_box`, `add_grid(center, size, cells, heights)`, `add_sphere`, `add_cylinder`, `weld`, `recalculate_normals`, `get_bounds()`), then apply to a `StaticBody3D` (for spawned chunk islands, use a 3-node `.tscn`: `SimulatedIdentity` root -> `StaticBody3D` child -> `SimulatedComponent` child, driven from a `SimulatedSystem` `.before(Stages.PHYSICS)`) with `PurrMeshCollider.set_mesh(target, mesh)` or `PurrMeshCollider.set_triangles(target, verts, indices)`. Note: Box3D `MeshCollider` requires a `StaticBody3D` (kinematic/dynamic bodies ignore mesh colliders).
- **Endless Worlds (`Chunks`)**: configure `Chunks.size` and `Chunks.linger`, register viewers with `Chunks.set_viewer(node, player, radius, dimension)` (works on both `Transform` nodes and physics bodies, before or after `add_child`), subscribe via `Simulated.on(Chunks.loading, _on_chunk_loading)` / `Simulated.on(Chunks.unloading, _on_chunk_unloading)`, and attach spawned scene instances to a chunk with `Chunks.attach(instance, chunk)` (which scopes network visibility; destroy entities explicitly in `_on_chunk_unloading` if they should despawn). Inside `Chunks.loading`/`unloading`, keep chunk counters on `static var` or send a signal rather than mutating instance fields on `self` alongside spawns (`PGD0054`). When spawning a derived subclass via `instantiate()`, set ancestor-declared fields in the `.tscn` Inspector or `early_spawned` rather than before `add_child()` (`PGD0066`).
- **Time Travel & Replay**: call `Purr.set_time_travel(seconds)` before starting, then `Purr.pause()`, `Purr.step()`, `Purr.show_tick(t)`, `Purr.continue_from_here()`, `Purr.recording()`, `Purr.replay(bytes)`, and `Purr.end_replay()` (note: `end_replay()` leaves the match paused. Call `Purr.resume()` to continue live ticks).

## 7. Networking & Sessions

- Pressing **Play** starts a local host match automatically through the `Purr` autoload (`PurrRunner`).
- **PurrLay rooms (default)**: `Session.open()` hosts a room; `Session.join(code)` joins it; `Session.leave()` leaves. `Session.open()` populates `Session.room` asynchronously on the next frame once the request is pumped (wait a frame before reading `Session.room`).
- **Direct UDP (LAN / local tests)**: set `Purr.godot_network = true` (and optionally `Purr.bind_address = "127.0.0.1"`), then call `Session.open(7777)` on the host (read `Session.room` on the next `process_frame`) and `Session.join("127.0.0.1:7777")` on clients.
- **Dedicated servers**: build with `PurrBuild.new().run(true, false, server_exe_path)` (or `purr build .godot/purr/src --server --embedded-clients -o <exe>`. `--embedded-clients` is required so Godot clients share the same simulation identity). Launch with `--port 19485 --udp-only --anonymous` (`--anonymous` lets anyone join. Leave it out if the project has an authenticator, see `who-joins.md`. Add `--frames <n>` when `PURR_HIDDEN=1`; note `--frames` counts server loop iterations rather than simulation ticks. Pass `--help` for all flags). Connect clients over Purr's native transport (`Purr.godot_network = false`): client 1 calls `Session.connect_to("127.0.0.1/0", 19485)` to create a match and reads the assigned `Session.room` (`"127.0.0.1/<matchId>"`) once ready; client 2 calls `Session.connect_to(room, 19485)` to join it. (`Purr.godot_network = true` / `PurrUdpNetwork` is peer-to-peer only and cannot connect to a dedicated server.)
- **Host migration (`purr/host_migration = true`)**: requires a room/signaling transport (PurrLay) to elect and announce a new host. Direct UDP (`Purr.godot_network = true` or `Session.connect_to`) does not perform host migration. Host migration is also mutually exclusive with state hiding (`Chunks` / `Visibility`); use a dedicated server for matches that hide state.
- **Live hot reload**: while a game is running, edit simulated GDScript and rebuild (`PurrBuild.new().run(true)` in the editor or a second process); the running process detects the new library, migrates state in place across logic edits and compatible field additions, and keeps ticking (note: GDScript's own live script class caches static property bindings until reload, so read newly-added fields through the packet or after a script reload).
- **Networking Telemetry (`Purr.status`) & Late-Join Events**: `Purr.status` exposes `server`, `player`, `room`, `ping_ms`, `verified_tick`, `predicted_tick`, `resyncs`, `repairs`, `world_resends`, `sent_bytes`, and `received_bytes`. When a late-joining client catches up from a host snapshot, simulated state reflects all prior ticks immediately while `Simulated.local` / `Simulated.verified` callbacks fire for events at or after the snapshot tick.

## 8. Headless testing

- Build from CLI: `PurrBuild.new().run(true)` in a `SceneTree` script.
- Run your main scene with debugger warnings checked: `godot --headless --path . -d --quit-after 60` (annotate cross-script / `SimulatedEvents` signals with `@warning_ignore("unused_signal")` to keep `-d` runs warning-free).
- In a custom `SceneTree` test script (`--script`), `Purr._ready()` runs *after* `_initialize()`, so defer your test body (`_run.call_deferred()`), load and add your main scene, then `await process_frame` until `Match.tick > 0`. In headless mode `process_frame` runs much faster than 60 Hz, so always wait for `Match.tick` advances (e.g., `while Match.tick < target_tick: await process_frame`) rather than a fixed number of `process_frame`s.
- If your game uses a `SimulatedEvents` autoload (such as `Events`), avoid static `class_name` references to game scripts at the top level of a `--script` test file (Godot parses `--script` before registering `[autoload]`s); load scripts dynamically via `load("res://scripts/player.gd")` inside `_run()`.
- Inject keyboard or mouse input in headless tests by constructing an `InputEventKey` (setting `physical_keycode`, `keycode`, `pressed`) or `InputEventMouseMotion` / `InputEventMouseButton` and calling `Input.parse_input_event(ev)` or `Purr._input(ev)` on the `/root/Purr` autoload.
