<!-- Written by the framework's docs tool from its shared page scenes.md: edit that page and write it again, not this file. -->

# Which scenes a match plays

A scene with simulated objects in it is one of the match's scenes: every machine has the same ones loaded, and their
simulated objects are the match's, placed as the scene places them, with the values you gave them in the Inspector.

- **The match plays the project's main scene** (right-click a scene in the FileSystem dock > **Set as Main Scene**).
  Its simulated nodes, physics bodies and joints are the match's, and so are its plain `StaticBody3D`, `StaticBody2D`
  and `TileMapLayer` nodes: walls and floors need no script.
- **Play another scene** and the game says so: run the main scene, or make that scene the main scene.
- **A scene simulated code changes to** (`change_scene_to_file`, `change_scene_to_packed`, `reload_current_scene`;
  in C# `ChangeSceneToFile`, `ChangeSceneToPacked`, `ReloadCurrentScene`) is the match's: changed on every machine at
  one tick ([Restarting, the next level, and scenes beside each other](scene-loads.md)).
- **A scene your simulated code instantiates** (a `PackedScene` set in the Inspector, or preloaded) is read too: its
  root's values are the scene's, and its nodes come with it when it spawns (see [Spawning](spawning.md)).

- A `SimulatedComponent` child of a simulated node adds its fields to that node's entity, in the main scene and in a
  scene code instantiates.

## Starting over

A restart loads the level again, as the engine does: every object of the scene is made again where the scene has it,
what was spawned in it goes, and each player joins the new scene, whose spawner gives them a body. The whole of it,
and the next level: [Restarting, the next level, and scenes beside each other](scene-loads.md).

`GetTree().ReloadCurrentScene()` in a `[Command]` or any simulated method.

A round that puts only some objects back can still do it in place: an event every object hears, and each one puts
itself back.

```csharp
public struct Restarted : IEvent { }

public partial class Crate : SimulatedIdentity
{
    public Vector3 Home;

    [On<Events.EarlySpawned>] void Setup() => Home = Position;

    [On<Restarted>] void Again()
    {
        Position = Home;
        Entity.Snap(); // shown there at once
    }
}
```

Whoever ends the round sends it to each one:

```csharp
foreach (var crate in FindAll<Crate>()) crate.Send(new Restarted());
```

## Putting an object under another

Changing an object's parent works in simulated code as it does in the engine, for an object of the scene, a part of
one, or one the match spawned. The engine's hierarchy follows on every machine: the object is under its new parent,
moves with it, and is off while it is off.

```csharp
public partial class Hand : SimulatedIdentity
{
    public Crate Held;

    [Command, WithOwnership]
    public void Take(Crate crate)
    {
        if (crate == null || Held != null) return;
        Held = crate;
        crate.Reparent(this, false);              // under the hand...
        crate.Position = new Vector3(0, 1, 1);    // ...here
    }

    [Command, WithOwnership]
    public void Drop()
    {
        if (Held == null) return;
        Held.Reparent(null); // stays where it is in the world
        Held = null;
    }
}
```

- **`Reparent(parent)` keeps the node's place in the world**, and **`Reparent(parent, false)` keeps its local
  place**, as in Godot. `parent.AddChild(node)` moves a node under `parent`, and `GetParent()` reads where it is.

- **The parent changes as the tick ends.** Code later in the same tick still finds the object under its old parent.
- **To set a local place with the parent, change the parent keeping the local place first.** Otherwise the local
  place is worked out from the world's as the tick ends, which would undo a local position or rotation written after
  it.

- Writing `Position` or `Quaternion` after `Reparent(parent)` is an error (PCS0589) at the `Reparent`.

- A physics body can't be put under another node.
