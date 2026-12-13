# PurrNet Simulation for Godot 4

Write deterministic, server-authoritative, predicted, and rollback-capable multiplayer games in **Godot 4.4+** using **GDScript** or **C# (.NET)**.

## Documentation

- **GDScript** (this folder):
  - [Getting Started with GDScript](docs/getting-started.md): simulated base classes, `_ready()` registration, local `_` fields/methods, spawning `PackedScene`s, `Input`, physics & raycasts, `Simulated.view`, `Session`, and headless testing.
  - [Views and Local Code](docs/views.md): separating visual-only Godot code from simulation.
  - [Time Scale and Clock](docs/time-scale.md): `Match.delta_time`, `Match.time_scale`, and pausing.
  - [Who May Join a Match](docs/who-joins.md): `MatchAuthenticator`, your own check of a Steam account or a login, and `Session.disconnected`.
- **C# (.NET)**:
  - [Godot C# Guide](csharp/README.md) & [Getting Started with Godot C#](csharp/docs/getting-started.md).

## Quick setup

1. Copy `addons/purr` into your project's `addons/purr` folder.
2. Enable **Project Settings > Plugins > Purr**. The plugin registers the `Purr` autoload (`PurrRunner`), builds the simulation before Play, checks scripts on save, and adds the **Purr** bottom panel.
3. Press **Play (F5)**. The match starts automatically as local host; use `Session.open()` / `Session.join(code)` (or `Purr.godot_network = true` for direct UDP) to play with other machines.

## Returning players and level changes

Keep inventory and the current level in simulated state. For a level change within one match, advance the level there and let each view rebuild its scenery from that value. Changing a local scene alone cannot advance the other peers.

Treat a returning connection as a new claim on the saved inventory. Have the host verify the returning account before transferring control. A client-supplied seat number or display name alone lets someone else claim that inventory. Name an authenticator for that: one account is one player of the match ([Who may join a match](docs/who-joins.md)).
