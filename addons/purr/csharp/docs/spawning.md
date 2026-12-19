<!-- Written by the framework's docs tool from its shared page spawning.md: edit that page and write it again, not this file. -->

# Spawning, owners and finding objects

The match's code makes and destroys the match's objects, the same on every machine. What it makes is in the match
from the end of the tick: every machine shows it from then on.

## An object for each player

Hear each player join, make their object, and give it to them:

```csharp
public partial class Arena : SimulatedIdentity
{
    [Export] public PackedScene PlayerScene;
    public int Joined;

    [On<Events.PlayerJoined>]
    void Join(Events.PlayerJoined e)
    {
        var player = PlayerScene.Instantiate<Player>();  // 1. give it its type
        player.Position = new Vector3(Joined * 4f, 1f, 0f);   // 2. set it up: its place, its fields, its owner
        player.Number = Joined;
        player.GiveOwnership(e.Player);
        AddChild(player);                                // 3. add it
        Joined += 1;
    }
}
```

Use the new node only between instantiating it and adding it (`add_child`/`AddChild`, or
`add_sibling`/`AddSibling`): set it up there, and don't use it after that line. The build bakes the scene's own
nodes, colliders and Inspector values, so what the editor shows is what spawns; what you set before adding it goes
over them.

Keep `Instantiate<T>()`, the assignments and `AddSibling` or `AddChild` together in one block. Decide whether to
spawn before calling `Instantiate<T>()`. If a value depends on a condition, compute it first.

## Removing it when they leave

In the player's own script, every player object hears that a player left; the one they owned destroys itself:

```csharp
public partial class Player : SimulatedIdentity
{
    public int Number;

    [On<Events.PlayerLeft>]
    void Leave(Events.PlayerLeft e)
    {
        if (OwnerId == e.Player) QueueFree();
    }
}
```

`QueueFree()` destroys it at the end of the tick, on every machine. Another object is destroyed the same way through a
reference to it, as an entity you hold is. This machine's code (a HUD, a `[View]` method (or unmarked `_Process`)) doesn't destroy what the
match has: it sends a [command](commands.md) that does. For an explosion or a sound as it goes, hear its destroyed
event in a method marked `[On<T>, Local]` ([Events](events.md)).

`QueueFree()` is the same as the entity's `Destroy()`. `other.QueueFree()` destroys another simulated node, and
`Destroy(entity)` or `entity.Destroy()` an `Entity` you hold.

## Owners

Every simulated object can have an owner, one of the match's players. Input read in an object's tick is its owner's
(see [Input](input.md)); an object with no owner reads the host's. Its owner is also who may send its owner-only
commands ([Commands](commands.md)).

A player is the same player on every machine: the one a join or a leave names, an object's owner, a command's sender.
The match's code keeps one in a field and compares two; it doesn't count with one or make one, since what the network
calls a player is this machine's. This machine's code may read a player's number, to show "Player 2" or pick a color.
Whether this machine's player owns an object, `IsOwner`, is this machine's answer: read it in a `[View]` method (or unmarked `_Process`) and
plain code, and compare the owner with a player in the match's code.

```csharp
public partial class Round : SimulatedIdentity
{
    public PlayerID Seeker;                              // the player who seeks
    public bool HasSeeker;

    [On<Events.PlayerJoined>]
    void Join(Events.PlayerJoined e)
    {
        if (HasSeeker) return;
        Seeker = e.Player;
        HasSeeker = true;
    }
}
```

- `OwnerId` is the `PlayerID` who owns it, `default` for nobody. `GiveOwnership(player)` and `RemoveOwnership()`
  change it during the match, in the match's code.
- `IsOwner` says whether this machine's player owns it: read it in a `[View]`, an `[On<T>, Local]` or `_Process`. In
  the match's code it is refused (PCS0587): compare `OwnerId` with a player there.
- In the match's code, compare players and keep them (a field, a `Dictionary` key), and test for nobody with
  `== default`; `PlayerID.Id` is refused (PCS0586). For a number to count with (a seat, a color), keep a field of your
  own.
- Plain code (a HUD, a `[View]`, an `[On<T>, Local]`, `View(() => ...)`) reads a player's number, `player.Id`: 1 for
  the first player, 0 for nobody. `Badge.Text = IsOwner ? "You" : $"Player {OwnerId.Id}";` in a `[View]`.
- `[Simulate, With<Owner>]` runs a method only for objects a player owns.

A player takes or hands back an object by sending a command: see [Commands](commands.md).

## Finding objects, and other objects' fields

`FindAll<T>()` gives every object of a class. A field of a simulated class's type names another object: read its
fields and call its methods through it, and test it first, as it may name nothing.

```csharp
public partial class Turret : SimulatedIdentity
{
    public float Reach = 8f;

    [Simulate]
    void Shoot()
    {
        Target target = null;
        float best = Reach;
        foreach (var t in FindAll<Target>())
        {
            float away = t.Position.DistanceTo(Position);
            if (away >= best) continue;
            best = away;
            target = t;
        }
        if (target != null) target.Hurt(1);             // another node's method
    }
}
```

This machine's code finds them too, to show them:

`Match.FindAll<Target>()` in `_Process` or a plain script.

Every simulated object is also an entity of the match, an `Entity`. A field of a simulated class's type
(`public Target target;`) names another object and reads better, but an `Entity` kept in a field does the same: it
stays valid after the object is gone, and tests as gone. An entity is sent events (`target.Send(...)`), destroyed
(`entity.Destroy()`) and snapped (`entity.Snap()`, below).

A node's own is its `Entity`.

## Changing the parent

An object can be put under another, and taken out again. The parent changes at the end of the tick.

```csharp
public partial class Rider : SimulatedIdentity
{
    [Export] public Seat Seat;

    [On<Events.Spawned>]
    void Mount()
    {
        if (Seat == null) return;
        Reparent(Seat, false);                           // false: keep its place under the new parent
        Position = Vector3.Up;
    }
}
```

Without `false`, it keeps its place in the world instead; set its place under the parent only with `false`, as the
other is worked out when the tick ends. Taking it out again is the same call with no parent (`null`).

`GetParent()`, `GetParent<T>()`, `GetChildCount()`, `GetChild(i)` and `GetChild<T>(i)` read the result. Physics bodies
can't be reparented, nor put a node under one (PGC0007). Writing `Position` after `Reparent(p)` in the same block is
refused (PCS0589): write `Reparent(p, false)`.

## Teleporting

An object glides between ticks on screen. After moving one far away, call `Entity.Snap()`, and it appears there instead of
sliding across the level:

```csharp
public partial class Crate : SimulatedIdentity
{
    public Vector3 Home;

    [Simulate]
    void Fall()
    {
        if (Position.Y > -10f) return;
        Position = Home;
        Entity.Snap();
    }
}
```

Call it in the same tick as the move: a respawn, a portal, wrapping round the screen's edge. Another object is snapped
through a reference to it.

`other.Entity.Snap()`.
