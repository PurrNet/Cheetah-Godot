# Getting Started with Godot C# (.NET)

## 1. Project setup

1. Copy `addons/purr` into your Godot 4 .NET project and enable **Project Settings > Plugins > Purr**.
2. Import `addons/purr/csharp/PurrNet.Simulation.Godot.props` in your `.csproj`:
   ```xml
   <Project Sdk="Godot.NET.Sdk/4.7.2">
     <PropertyGroup>
       <TargetFramework>net8.0</TargetFramework>
       <EnableDynamicLoading>true</EnableDynamicLoading>
       <GodotSharpVersion>4.7.2</GodotSharpVersion>
     </PropertyGroup>
     <Import Project="addons/purr/csharp/PurrNet.Simulation.Godot.props" />
   </Project>
   ```
3. Build your C# project (`dotnet build`) so `GodotSharp.dll` and `PurrNet.Simulation.Godot.Api.dll` are up to date, then run Purr's build (Play in the editor or `PurrBuild.new().run(true)`).
   - Set **Editor Settings > Purr > Purr CS Path** or the `PURR_CS` environment variable if `purr-cs` is not beside `purr` or on `PATH`.

## 2. Two ways to structure a Godot C# game

### Option A: Scene-authored `SimulatedIdentity` / `SimulatedRigidBody3D` (recommended)

Attach C# scripts inheriting `SimulatedIdentity`, `SimulatedRigidBody3D`, `SimulatedStaticBody3D`, `SimulatedAnimatableBody3D`, `SimulatedCharacterBody3D`, `SimulatedArea3D`, `SimulatedIdentity2D`, `SimulatedRigidBody2D`, `SimulatedStaticBody2D`, etc. directly to nodes in your main `.tscn` and spawned `PackedScene`s. `PurrBuild` automatically bakes scene nodes, `StaticBody3D`/`StaticBody2D` colliders, `RigidBody` shapes & axis locks, and `[Export] PackedScene` references into the simulation, and `PurrRunner` automatically spawns/despawns nodes, syncs transforms and fields, and dispatches `[View]`, `[On<T>, Local]`, and `View(() => ...)` hooks on them.

```csharp
using Godot;
using PurrNet.Simulation;

public struct HitEvent : IEvent
{
    public int Damage;
}

public partial class Arena : SimulatedIdentity
{
    [Export] public PackedScene PlayerScene;
    public int Joined;

    [On<Events.PlayerJoined>]
    void OnPlayerJoined(Events.PlayerJoined e)
    {
        var p = PlayerScene.Instantiate<Player>();
        p.Position = new Vector3(-4f + Joined * 4f, 1f, 0f);
        p.GiveOwnership(e.Player);
        AddChild(p);
        Joined += 1;
    }
}

public partial class Player : SimulatedRigidBody3D
{
    [Export] public float Speed = 8f;
    public int Health = 3;
    [Local] public Label3D HpLabel;

    [Simulate, With<Owner>]
    void Step()
    {
        var move = Input.GetVector("move_left", "move_right", "move_forward", "move_back");
        LinearVelocity = new Vector3(move.X, 0f, move.Y) * Speed;
        if (Input.IsActionJustPressed("fire"))
            Send(new HitEvent { Damage = 1 });
    }

    [On<HitEvent>]
    void OnHit(HitEvent e)
    {
        Health -= e.Damage;
        int remaining = Health;
        View(() => { GD.Print($"Health is now {remaining}"); });
    }

    [View]
    void UpdateHud()
    {
        if (HpLabel != null) HpLabel.Text = $"{Health}";
    }
}
```

### Option B: Pure Purr ECS + `/root/Purr` `frame_shown`

If you prefer data-only ECS structs and driving Godot nodes yourself from `/root/Purr`'s `frame_shown` signal, omit simulated nodes from your main `.tscn` and bootstrap with `[assembly: Settings(startScene = typeof(MainScene))]` + `IScene`:

```csharp
using Godot;
using PurrNet.Simulation;
using SimMath = PurrNet.Simulation.Math;

[assembly: Settings(startScene = typeof(MainScene), title = "MyArena", tickRate = 60, maxPlayers = 4)]

public struct MainScene : IScene { }

public struct PlayerState : IComponent
{
    public Vector3 Position;
    public Vector3 Facing;
    public int Health;
    public int Score;
}

public struct PlayerHit : IEvent
{
    public Entity Attacker;
    public Vector3 At;
}

public struct PlayerRow : IRow
{
    public Entity entity; // IRow entity field must be named `entity`
    public PlayerState Player;
    public Owner Owner;
}

public static class ArenaSystems
{
    [On<Events.PlayerJoined>]
    public static void OnJoined(Events.PlayerJoined e)
    {
        Match.Spawn(
            new PlayerState { Position = Vector3.Zero, Facing = Vector3.Forward, Health = 3, Score = 0 },
            new Owner { player = e.Player }
        );
    }

    [On<Events.PlayerLeft>]
    public static void OnLeft(Events.PlayerLeft e, Query<PlayerRow> players)
    {
        foreach (var row in players)
        {
            if (row.Owner.player == e.Player)
                row.entity.Destroy();
        }
    }

    [Simulate]
    public static void Move(ref PlayerState p, in Owner owner, Devices devices)
    {
        float x = (Godot.Input.IsKeyPressed(Key.D) || Godot.Input.IsKeyPressed(Key.Right) ? 1f : 0f)
                - (Godot.Input.IsKeyPressed(Key.A) || Godot.Input.IsKeyPressed(Key.Left) ? 1f : 0f);
        float z = (Godot.Input.IsKeyPressed(Key.S) || Godot.Input.IsKeyPressed(Key.Down) ? 1f : 0f)
                - (Godot.Input.IsKeyPressed(Key.W) || Godot.Input.IsKeyPressed(Key.Up) ? 1f : 0f);
        float lenSq = x * x + z * z;
        if (lenSq > 0.001f)
        {
            float inv = 1f / SimMath.Sqrt(lenSq);
            p.Facing = new Vector3(x * inv, 0f, z * inv);
            p.Position += p.Facing * 8f * Match.DeltaTime;
        }
        if (devices.keyboard.space.down)
        {
            // fire projectile...
        }
    }

    [On<PlayerHit>]
    public static void OnHit(PlayerHit e, Entity self, ref PlayerState p)
    {
        p.Health -= 1;
        if (p.Health <= 0)
        {
            p.Health = 3;
            p.Position = new Vector3(6f, 0f, 6f);
            self.Snap(); // teleport immediately without frame interpolation slide
        }
    }
}
```

To read pure-ECS snapshots and events from a plain Godot C# node, connect to `/root/Purr`'s `frame_shown` signal:

```csharp
public partial class ArenaView : Node3D
{
    public override void _Ready()
    {
        var purr = GetNode("/root/Purr");
        purr.Connect("frame_shown", Callable.From<GodotObject>(OnFrameShown));
    }

    void OnFrameShown(GodotObject packet)
    {
        var entities = packet.Get("entities").AsGodotArray();
        foreach (var item in entities)
        {
            var e = item.AsGodotDictionary();
            var comps = e["components"].AsGodotDictionary();
            if (!comps.ContainsKey("PlayerState")) continue;
            var ps = comps["PlayerState"].AsGodotDictionary();
            var pos = ps["Position"].AsVector3();
            int hp = ps["Health"].AsInt32();
            // update visual node / HUD...
        }

        // Event flags: bit 0 (flags & 1) = predicted/shown (use for immediate VFX/SFX),
        // bit 1 (flags & 2) = verified by server.
        var events = packet.Get("events").AsGodotArray();
        foreach (var item in events)
        {
            var ev = item.AsGodotDictionary();
            if (ev["name"].AsString() == "PlayerHit" && (ev["flags"].AsInt32() & 1) != 0)
            {
                var at = ev["fields"].AsGodotDictionary()["At"].AsVector3();
                // spawn hit VFX at `at`...
            }
        }
    }
}
```

## 3. Key rules & gotchas

- **`Devices` buttons**: use `.pressed` (held), `.down` (just pressed this tick), and `.up` (just released this tick). Arrow keys are `devices.keyboard.upArrow`, `downArrow`, `leftArrow`, `rightArrow` (or `Godot.Input.IsKeyPressed(Key.*)` / `Input.GetVector(...)`).
- **`[With<Owner>]` vs `in Owner owner`**: simulation runs identically on every machine, so do not put `[WithOwnership]` on `[Simulate]`; use `[Simulate, With<Owner>]` on a `SimulatedIdentity` or take `in Owner owner` alongside `Devices devices` in a static `[Simulate]` system.
- **Event & clock casing in C#**: `Events.PlayerJoined` / `Events.PlayerLeft` expose `e.Player`; `Owner` exposes `.player`; `Match` exposes `Match.DeltaTime`, `Match.FixedDeltaTime`, `Match.Time`, `Match.TimeScale`, `Match.Tick`.
- **Instantiating `PackedScene`s**: use standard Godot `var p = Scene.Instantiate<MyNode>();`, set `Position` / simulated fields, `p.GiveOwnership(e.Player)`, and `Chunks.Attach(p, chunk)` before (or after) calling `AddChild(p)` / `AddSibling(p)`.
- **2D Physics**: extend `SimulatedRigidBody2D`, `SimulatedStaticBody2D`, `SimulatedCharacterBody2D`, `SimulatedAnimatableBody2D`, `SimulatedArea2D`, or `SimulatedIdentity2D`. `PurrBuild` automatically configures Box2D in Godot 2D pixel coordinates (`100 px = 1 m`, default gravity `980 px/s²` downward `+Y`) and bakes `StaticBody2D`, `CollisionShape2D`, and `TileMapLayer` physics polygons (greedy-merged) from `.tscn` scenes.
- **Commands (`[Command]`)**: mark methods `[Command, WithOwnership]` or `[Command]` with `[Sender] PlayerID sender = default`, and call them directly from plain Godot C# (HUD / buttons / tests). `PurrNet.Simulation.Godot.props` intercepts plain-C# calls automatically and submits them to `/root/Purr`. Call `GiveOwnership(sender)` / `RemoveOwnership()` inside a command to transfer ownership at runtime.
- **3D/2D Raycasts (`IntersectRay`) & Trigger Touches (`Events.Touched` / `Events.Parted`)**:
  ```csharp
  var query = PhysicsRayQueryParameters3D.Create(origin, target);
  var hit = GetWorld3D().DirectSpaceState.IntersectRay(query);
  if (hit.Count > 0)
  {
      Vector3 pos = hit["position"].AsVector3();
      Vector3 normal = hit["normal"].AsVector3();
      var col = hit["collider"].AsGodotObject(); // or .As<Node3D>()
      if (col is PhysicsCrate) { /* hit a crate */ }
  }
  ```
  On `SimulatedArea3D` / `SimulatedArea2D` triggers, handle `[On<Events.Touched>] void OnEnter(Events.Touched e)` and `[On<Events.Parted>] void OnExit(Events.Parted e)` (or `Events.Touched2D` / `Events.Parted2D` in 2D) and match `if (e.Other is Player)` or `foreach (var p in FindAll<Player>()) if (e.Other == p)`.
- **Async Coroutines (`async PurrTask`)**: mark `[On<Events.Spawned>] async PurrTask Fuse()` (or helper methods) and `await Wait.Seconds(0.4f)` / `await Wait.Ticks(1)` in deterministic match time.
- **Stage Ordering**: decorate `[Simulate]` / `[On<T>]` methods with `[Before<OtherClass>]`, `[After<OtherClass>]`, `[Before(Stages.Physics)]`, or `[After(Stages.Physics)]`.
- **Behavior Trees (`BehaviorTree<T>`)**: declare `static readonly BehaviorTree<Guard> Brain = BehaviorTree<Guard>.Selector(g => g.HandleStunned(), g => g.Chase(), g => g.Patrol());` and call `Brain.Run(this)` in `[Simulate]`. `Selector`/`Sequence` resume a `BehaviorStatus.Running` leaf directly on the next tick without re-checking earlier siblings. Return `BehaviorStatus.Success` from per-tick priority leaves or call `Brain.Reset(this)` on interrupts.
- **3D & 2D Character Controllers and Joints**: extend `SimulatedCharacterBody3D` / `SimulatedCharacterBody2D` (`Velocity`, `MoveAndSlide()`, `IsOnFloor()`, `GetFloorNormal()`). Author `HingeJoint3D`, `PinJoint3D`, `SliderJoint3D`, `ConeTwistJoint3D` (3D) or `PinJoint2D`, `DampedSpringJoint2D`, `GrooveJoint2D` (2D) in `.tscn` scenes to bake deterministic Box3D/Box2D joints. To make any 3D joint breakable (or rigid/weld), add a `PurrJoint3D` child node with `break_force` / `break_torque` / `fixed` (or set `purr_break_force` / `purr_break_torque` metadata on the `Joint3D`) and handle `[On<Events.JointBroke>] void OnJointBroke(Events.JointBroke e)` (`e.Other`, `e.Force`, `e.Torque`) on the joined `SimulatedRigidBody3D`.
- **Direct State Hiding (`Visibility`, `Audience`, `VisibilityGroup`)**: use `Audience.All`, `Audience.None`, `Audience.Only(OwnerId)`, `Audience.From(players)` (`Add`/`Remove`/`Contains`), shared groups via `Visibility.CreateGroup(aud)` / `Visibility.Set(group, aud)` / `Visibility.DestroyGroup(group)`, and entity/component hiding via `var vis = new Visibility { Group = group }; vis.Set<SecretVault>(Audience.Only(OwnerId)); AddComponent(vis);` (or `if (TryGetComponent(out Visibility vis)) vis.Set<SecretVault>(...);` / `vis.Reset<SecretVault>();`). Listen-server hosts see the full authoritative world locally; remote clients (and all clients on a dedicated server) receive wire-filtered streams and fire `[On<Events.Shown>, Local]` / `[On<Events.Hidden>, Local]`.
- **Deterministic Navigation (`Navigation.NavMesh`)**: build walkable triangle surfaces (`var nav = new Navigation.NavMesh();` or `Navigation.NavMesh.FromMesh(geoMesh)`, populate `Vertices`/`Indices`/`Areas`/`Costs` and call `nav.Build()`. Note `FromMesh` calls `Build()` immediately, so if you modify `Areas` or `Costs` afterwards call `nav.Build()` again), then query deterministic paths (`nav.FindPath(from, to, corners)` / `nav.FindPath(from, to, mask, corners)` -> `Navigation.PathStatus.Complete` / `Partial` / `Invalid`), surface raycasts (`nav.Raycast(from, to, out Vector3 hit)` returns `true` when **blocked**, setting `hit` to the stop point), and nearest walkable points (`nav.Nearest(pos, out Vector3 point)` returns the triangle index or `-1` when none found). Area masks use `1 << area` (default `-1` allows all areas). Note: `FindPath` snaps `to` via `Nearest(to, mask)` before A*, so `Partial` occurs when `to` lies in an allowed area separated from `from` by an excluded barrier (e.g. a locked gate strip).
- **2D/3D Queries (`IntersectRay` / `IntersectShape`), Runtime Layer Toggling & Lag Compensation**: use `PhysicsRayQueryParameters2D`/`3D` and `PhysicsShapeQueryParameters2D`/`3D` with `CollisionMask` on `GetWorld2D().DirectSpaceState` / `GetWorld3D().DirectSpaceState` (`var hits = space.IntersectShape(query);`, `int n = space.IntersectShape(query).Count;`, or `MyField = space.IntersectShape(query).Count;`). Toggle layers/masks at runtime on `this` or another simulated body via `CollisionLayer`, `CollisionMask`, `SetCollisionLayerValue(bit, bool)`, and `SetCollisionMaskValue(bit, bool)`. For lag-compensated queries, set `purr/max_rewind = 1.0` in `project.godot`, set `Rewind = true` on moving bodies, and query `Simulated.Rewind2D()` / `Simulated.Rewind3D()`.
- **Deterministic Animation (`PurrAnimator`)**: attach the shared scene node script `res://addons/purr/runtime/purr_animator.gd` (with `blend_parameters = { "Move": "speed" }`, or a C# subclass exporting `string[] BlendParameters` formatted as `"State=param"` / `"State=paramX,paramY"`. Note `addons/purr/csharp/Api/PurrAnimator.cs` is compiled into the separate `PurrNet.Simulation.Godot.Api.dll` assembly so attach `purr_animator.gd` directly to scene nodes), plus `AnimationTree` (`AnimationNodeStateMachine` / `AnimationNodeBlendSpace1D`; add a node named `"Any"` for Any-State transitions, use `advance_expression`, `advance_condition`, and `SWITCH_MODE_AT_END`), `AnimationPlayer`, and an optional `Skeleton3D` as direct children of a simulated node. Method-call tracks on `Animation` clips dispatch matching `public struct MyEvent : IEvent` structs to `[On<MyEvent>]`; drive parameters via `[Simulate] void Tick(PurrAnimator anim)` (`anim.SetFloat`, `anim.SetTrigger`, `anim.GetCurrentAnimatorStateInfo(0)`). `PurrRunner` disables local playback and syncs `Skeleton3D` bone poses live.
- **Reactive field handlers (`[OnChanged]`)**: mark a method `[OnChanged(nameof(Heat))]` (match-side) or `[OnChanged(nameof(Heat)), Local]` / `[OnChanged(nameof(Heat)), Local, Verified]` (this machine) taking `()`, `(T newValue)`, or `(T oldValue, T newValue)`. Watching a `static` field requires a `static` handler method. The C# analyzer checks the field name and exact parameter signature at compile time.
- **Custom input structs (`IInput`)**: declare `public struct Controls : IInput { public Vector2 Move; public bool Fire; public void Sample(Devices devices) { Move = Input.GetVector("left", "right", "up", "down"); Fire = Input.IsActionPressed("fire"); } }` and take `Controls input` in `[Simulate]`.
- **Checkpoints & Runtime Desync Check**: call `Session.SetDesyncCheck(true)` for continuous runtime desync verification, `byte[] cp = Session.SaveCheckpoint()` to snapshot the match, and `Session.LoadCheckpoint(cp)` to restore it.
- **Procedural Geometry & Mesh Colliders**: build deterministic meshes with `var mesh = new Geometry.Mesh(); mesh.AddBox(...); mesh.AddGrid(center, size, cells, heights); mesh.Weld(0.001f); mesh.RecalculateNormals();` and apply to a `SimulatedStaticBody3D` (or `StaticBody3D` `PackedScene`) via `GetComponent<PurrMeshCollider>().Set(mesh)` or `Entity.GetComponent<PurrMeshCollider>().Set(mesh)` (note: Box3D `MeshCollider` requires a static body, so kinematic `SimulatedAnimatableBody3D` bodies ignore mesh colliders, and `AddComponent<PurrMeshCollider>()` is deferred until tick end, so add it in `[On<Events.EarlySpawned>]` and call `.Set(mesh)` on the next tick or in `[Simulate]`).
- **Endless Worlds (`Chunks`)**: set `Chunks.Size` / `Chunks.Linger`, attach `new PurrChunkViewer { Player = e.Player, Radius = new Vector3I(1, 0, 1) }` via `AddComponent(...)` (works on both `SimulatedIdentity` and physics bodies; always assign `Player`), handle `[On<Chunks.Loading>] void OnLoading(Chunk chunk)` / `[On<Chunks.Unloading>] void OnUnloading(Chunk chunk)`, and attach chunk-scoped entities with `Chunks.Attach(instance, chunk)` (before or after `AddChild`) or `Spawn(..., chunk)` (which scopes wire visibility only. Destroy entities explicitly in `[On<Chunks.Unloading>]` if they should despawn).
- **Native views & parallel `[Local]` loops**: mark a static view `[View, Native]` taking `Query<TRow>` to mutate `[Local]` fields across threads via `foreach (ref var r in rows.Parallel())` or `Parallel.ForEach(rows, (ref MyRow r) => ...)`. In `[Simulate]`, query rows are read-only. Per-entity `[Simulate]` methods already run in parallel automatically.
- **Targeted vs. global events**: `targetEntity.Send(new PlayerHit { ... })` routes to `[On<PlayerHit>]` (simulated) and `[On<PlayerHit>, Local]` / `node.Subscribe<PlayerHit>(...)` (local) handlers on that node; `Match.Send(new RoundOver { ... })` routes to static `[On<RoundOver>]` handlers and global `PurrEvents.Subscribe<RoundOver>(...)` listeners. Use distinct `IEvent` structs for targeted vs. global sends (an event struct with an instance `[On<T>]` handler cannot also be sent via `Match.Send(...)`).
- **Dynamic Runtime Parenting (`Reparent` / `GetParent` / `GetChildCount` / `GetChild`)**: call `Reparent(newParent)` (preserves global transform), `Reparent(newParent, false)` (keeps/sets local coordinates immediately), or `Reparent(null)` (detach) on `SimulatedIdentity` / `SimulatedIdentity2D` nodes; `PurrRunner` mirrors hierarchy changes in Godot's live scene tree and applies local transforms under the new parent (and restores authored scene nodes on detach/stop). Hierarchy changes apply at end of tick, so pass `keepGlobalTransform: false` when setting local `Position`/`Quaternion`/`Scale` in the same method.
- **Teleporting / respawning**: Purr smoothly interpolates `Vector3` / `float3` positions across frames. Call `self.Snap()` (`PurrNet.Simulation.SnapOperations`) when teleporting or respawning an entity so it does not slide across the level for one tick.
- **Session status**: read `GetNode("/root/Purr").Get("status").AsGodotDictionary()` for `player`, `server`, `open`, and `room`.

## 4. Networking & headless testing

- **PurrLay rooms (default)**: `Session.Open()` / `Session.Join(code)` / `Session.Leave()`. `Session.Open()` populates `Session.Room` asynchronously on the next frame once the request is pumped.
- **Direct UDP (LAN / local tests)**: set `godot_network = true` (and optionally `bind_address = "127.0.0.1"`) on `/root/Purr`, then call `Session.Open(7777)` on the host (read `Session.Room` on the next frame) and `Session.Join("127.0.0.1:7777")` on clients.
- **Dedicated servers**: build with `PurrBuild.new().run(true, false, serverPath)` (or `purr build .godot/purr/src --server --embedded-clients -o <exe>`. `--embedded-clients` is required so Godot clients share the same simulation identity). Launch with `--port 19487 --udp-only --anonymous` (`--anonymous` lets anyone join. Leave it out if the project has an authenticator, see `who-joins.md`. Add `--frames <n>` when `PURR_HIDDEN=1`; note `--frames` counts server loop iterations rather than simulation ticks. Pass `--help` for all flags). Connect clients over Purr's native transport (`godot_network = false`): client 1 calls `Session.ConnectTo("127.0.0.1/0", 19487)` to create a match and reads the assigned `room` (`"127.0.0.1/<matchId>"`) from `/root/Purr`'s `status`; client 2 calls `Session.ConnectTo(room, 19487)` to join it. (`godot_network = true` is peer-to-peer only and cannot connect to a dedicated server.)
- **Host migration (`purr/host_migration = true`)**: requires a room/signaling transport (PurrLay) to elect and announce a new host. Direct UDP (`godot_network = true` or `Session.ConnectTo`) does not perform host migration. Host migration is also mutually exclusive with state hiding (`Chunks` / `Visibility`); use a dedicated server for matches that hide state.
- **Live hot reload**: while a game is running, edit simulated C# and rebuild (`dotnet build` + `PurrBuild.new().run(true)`); the running process detects the updated library, migrates state in place across both logic changes and compatible field additions, and keeps ticking.
- On a fresh headless project without the editor, add `Purr="*res://addons/purr/runtime/purr_runner.gd"` under `[autoload]` in `project.godot`, then run `godot --headless --path . --import` before running the Purr build script so Godot's global script class cache knows `PurrBuild`.
- In headless `SceneTree` test scripts (`godot --headless --script ...`), defer your test body with `_run.call_deferred()` (so autoload `Purr._ready()` completes first) and inject synthetic key or mouse events directly via `purr._input(ev)` (set both `keycode` and `physical_keycode` for keys; pass `InputEventMouseMotion` with `.relative` / `.position` for mouse look). Because headless `process_frame` runs much faster than 60 Hz, wait for `Match.Tick` advances (rather than a fixed number of frames) to make headless tests deterministic.
