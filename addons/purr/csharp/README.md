# PurrNet Simulation for Godot 4 .NET (C#)

Write deterministic, server-authoritative, predicted, and rollback-capable multiplayer games in Godot 4 .NET (C#) using the shared `addons/purr` GDExtension and `PurrRunner` autoload.

## Documentation

- [Getting Started with Godot C#](docs/getting-started.md): `.csproj` setup, scene-authored `SimulatedIdentity` and pure ECS C#, input, events, `Snap()`, reading `/root/Purr`, and networking.
- [Views and Local Code](docs/views.md): separating visual-only Godot code from simulation.
- [Time Scale and Clock](docs/time-scale.md): `Match.DeltaTime`, `Match.TimeScale`, and pausing.
- [Who May Join a Match](docs/who-joins.md): `MatchAuthenticator`, your own check of a Steam account or a login, and `Session.Disconnected`.

## `.csproj` setup

Import `PurrNet.Simulation.Godot.props` in your Godot `.csproj`:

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

The `.props` file enables generic attributes (`LangVersion=preview`), excludes `addons/purr/csharp/Api/**/*.cs` from double-compilation, references `PurrNet.Simulation.Godot.Api.csproj`, and attaches the Roslyn analyzer (`PurrNet.Simulation.CSharp.Analyzer.dll`).
