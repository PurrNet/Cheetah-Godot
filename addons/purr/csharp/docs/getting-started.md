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
3. Build your C# project (`dotnet build`) so `GodotSharp.dll` and `PurrNet.Simulation.Godot.Api.dll` are ready, then run Purr's build (Play in the editor or `PurrBuild.new().run(true)`).
   - Set **Editor Settings > Purr > Purr CS Path** or the `PURR_CS` environment variable if `purr-cs` is not beside `purr` or on `PATH`.

## 2. Current runtime status (important)

- **Pure Purr ECS in C# + `/root/Purr` `frame_shown` works end-to-end today** (single-player and multi-machine networked matches): define `IScene`, `IComponent`, `ISingleton`, `IEvent`, `IRow`, `[Simulate]`, and `[On<T>]`, and render/drive your Godot nodes & HUD from the `/root/Purr` autoload's `frame_shown(packet)` signal.
- **`SimulatedIdentity` `.tscn` scene baking in Godot C# is in progress**: `purr-cs --host godot` lowers `SimulatedIdentity` classes cleanly, but `PurrBuildCSharp` does not yet bake `.tscn` scene nodes or `PackedScene`s into `godot.json`. Until scene baking lands, bootstrap your match with `[assembly: Settings(startScene = typeof(MainScene))]` + `IScene` and sync Godot visual nodes from `Purr.frame_shown`.

## 3. Minimal deterministic simulation in C#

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
}

public static class ArenaSystems
{
    [On<Events.PlayerJoined>]
    public static void OnJoined(Events.PlayerJoined e)
    {
        Match.Spawn(
            new PlayerState { Position = Vector3.Zero, Facing = Vector3.Forward, Health = 3, Score = 0 },
            new Owner { player = e.player }
        );
    }

    [On<Events.PlayerLeft>]
    public static void OnLeft(Events.PlayerLeft e, Query<PlayerRow> players)
    {
        foreach (var row in players)
        {
            if (row.entity.Owner == e.player)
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
            p.Position += p.Facing * 8f * Match.deltaTime;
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

## 4. Key rules & gotchas

- **`Devices` buttons**: use `.pressed` (held), `.down` (just pressed this tick), and `.up` (just released this tick). Arrow keys are `devices.keyboard.upArrow`, `downArrow`, `leftArrow`, `rightArrow` (or `Godot.Input.IsKeyPressed(Key.*)`).
- **`[With<Owner>]` vs `in Owner owner`**: simulation runs identically on every machine, so do not put `[WithOwnership]` on `[Simulate]`; take `in Owner owner` alongside `Devices devices` to read each entity's owning player's input.
- **Targeted vs. global events**: `targetEntity.Send(new PlayerHit { ... })` routes to `[On<PlayerHit>]` handlers that take `Entity self` / components; `Match.Send(new RoundOver { ... })` routes to match-wide `[On<RoundOver>]` handlers.
- **Teleporting / respawning**: Purr smoothly interpolates `Vector3` / `float3` positions across frames. Call `self.Snap()` (`PurrNet.Simulation.SnapOperations`) when teleporting or respawning an entity so it does not slide across the level for one tick.
- **Reading simulation state in plain Godot C#**: connect to `/root/Purr`'s `frame_shown` signal (passes a `PurrPacket` with `entities`, `singletons`, `events`, and `tick`), and read session state from `Purr.Get("status")` (`player`, `server`, `open`, `room`).

## 5. Networking & headless testing

- **PurrLay rooms (default)**: `Session.Open()` / `Session.Join(code)` / `Session.Leave()`.
- **Direct UDP (LAN / local tests)**: set `godot_network = true` (and optionally `bind_address = "127.0.0.1"`) on `/root/Purr`, then call `Session.Open(7777)` on the host and `Session.Join("127.0.0.1:7777")` on clients.
- On a fresh checkout, run `godot --headless --path . --import` before running the Purr build script so Godot's global script class cache knows `PurrBuild`.
