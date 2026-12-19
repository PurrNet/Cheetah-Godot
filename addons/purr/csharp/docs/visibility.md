<!-- Written by the framework's docs tool from its shared page visibility.md: edit that page and write it again, not this file. -->

# Hiding state from players

What a player's machine receives, a cheater can read. `Visibility` keeps an object, or one part of its data, from
being sent to the players who shouldn't have it: cards in a hand, a spy's intel, an enemy team's base. The server
leaves hidden state out before it sends anything, so it never reaches their machine.

First say who may see, with an `Audience`: everyone, nobody, one player, or a list of players. Then give it to what you
hide.

## One part of an object

```csharp
public struct SecretIntel : IComponent
{
    public int VaultCode;
}

public partial class SpyAgent : SimulatedIdentity
{
    [On<Events.Spawned>]
    void Begin()
    {
        AddComponent(new SecretIntel { VaultCode = 7331 });
        var vis = new Visibility();
        vis.Set<SecretIntel>(Audience.Only(OwnerId));    // only the owner receives the intel
        AddComponent(vis);
    }
}
```

The object itself is still seen by everyone: only that part is hidden. An `Audience` is `All`, `None`, `Only(player)`
or `From(players)`, and `Add`, `Remove` and `Contains` change and read one you made.

## Whole objects, shared by a group

A group hides whole objects from everyone outside it. Many objects share one group, and changing who is in the group
changes it for all of them at once.

```csharp
public partial class Vault : SimulatedIdentity
{
    public VisibilityGroup Clues;

    [On<Events.Spawned>]
    void Begin()
    {
        Clues = Visibility.CreateGroup(Audience.None);            // nobody sees the clues yet
        Spawn(new VaultClue { Code = 7331 }, new Visibility { Group = Clues });
    }

    [Command]
    public void Unlock([Sender] PlayerID sender = default) => Visibility.Set(Clues, Audience.Only(sender));

    [Command]
    public void Lock([Sender] PlayerID sender = default) => Visibility.Set(Clues, Audience.None);
}
```

Each clue hears it when this machine starts or stops receiving it, in a method marked `[On<T>, Local]`:

```csharp
public partial class VaultClue : SimulatedIdentity
{
    public int Code;
    [Export] public AudioStreamPlayer3D Found;

    [On<Events.Shown>, Local] void Appear() => Found.Play();    // this machine starts receiving it
    [On<Events.Hidden>, Local] void Vanish() => Found.Stop();   // ...and stops
}
```

A part of an object can use a group too, in place of an `Audience`. Destroying a group
(`Visibility.DestroyGroup(group)`) leaves what still uses it hidden, never shown to everyone.

## Changing who sees

Change who may see whenever the match needs, from any simulated code: a command, an event, a tick.

```csharp
public partial class Dossier : SimulatedIdentity
{
    [On<Events.Spawned>]
    void Begin()
    {
        AddComponent(new SecretIntel { VaultCode = 1234 });
        AddComponent(new Visibility());
    }

    [Command, WithOwnership]
    public void Share()
    {
        if (!TryGetComponent(out Visibility vis)) return;
        vis.Set<SecretIntel>(Audience.All);                       // everyone receives the intel from now on
    }
}
```

`TryGetComponent` names the object's own `Visibility`, and a change to it is a change in the match. This works for any
struct component of the object's own. `var vis = GetComponent<Visibility>();` gives a copy instead, as a struct is in
C#: give it back with `AddComponent(vis)` once you have changed it.

## Audiences of several players

An audience of some players is made from a list of them. An audience is a value: one you keep grows and shrinks with
`Add` and `Remove`, and after changing it you hand it back to the group or the part it is for, and the change reaches
the players on the next tick.

A turn-based card table: each player's hand is theirs alone, the players who sat down see the table's cards, and a
player who folds shows their hand to everyone.

```csharp
public struct Hand : IComponent
{
    public int First, Second;
}

public partial class Seat : SimulatedIdentity
{
    [On<Events.Spawned>]
    void Deal()
    {
        AddComponent(new Hand { First = GD.RandRange(1, 52), Second = GD.RandRange(1, 52) });
        var vis = new Visibility();
        vis.Set<Hand>(Audience.Only(OwnerId));         // the player in this seat alone
        AddComponent(vis);
    }

    [Command, WithOwnership]
    public void Fold()
    {
        if (!TryGetComponent(out Visibility vis)) return;
        vis.Set<Hand>(Audience.All);                   // everyone sees the folded hand
    }
}
```

The table, which deals the turns and shows its cards to whoever sat down:

```csharp
using System.Collections.Generic;

public partial class Table : SimulatedIdentity
{
    public List<PlayerID> Seated = new List<PlayerID>();
    public int Turn;                                   // whose turn: an index into Seated
    public VisibilityGroup Cards;

    [On<Events.Spawned>]
    void Open() => Cards = Visibility.CreateGroup(Audience.None);

    [Command]
    public void SitDown([Sender] PlayerID sender = default)
    {
        if (Seated.Contains(sender)) return;
        Seated.Add(sender);
        Visibility.Set(Cards, Audience.From(Seated));  // the table's cards, for everyone seated
    }

    [Command]
    public void EndTurn([Sender] PlayerID sender = default)
    {
        if (Seated.Count == 0 || Seated[Turn] != sender) return;   // only the player whose turn it is
        Turn = (Turn + 1) % Seated.Count;
    }
}
```

A kept audience does the same a player at a time: made from the list once, a player who stands up is taken out of it
with `Remove` and one who sits down put in with `Add`, and the audience is handed back to the group after each change.
A command that changes who sees what runs on the host alone, as every command does in a match that hides state
(below), so its sender can't learn more than the audience lets them.

## Predicting without a secret

A hidden component is absent on that client. Test for it before reading it. A missing reserve price doesn't
mean the reserve is zero. Keep the public auction clock running everywhere, calculate the sale where the
reserve exists, and announce the result on a [verified event](events.md).

Keep the presence check close to the work that needs the secret. For example, if only the hacker sees a laser
grid, skipping the whole tick when the grid is missing also skips the thief's public movement and timers.
Run those independently. Let the grid decide whether to raise the alarm and expose only the intended result.
Every public change that depends on a secret can cost a correction on a machine without it.

In the network status, **repairs** counts corrections applied to a player's projection. One repair can cover
several ticks. **Ticks run again** (`againTicks` or `again_ticks`) counts prediction work repeated after
corrections or wrong guesses. Both can grow with zero **world resends** (replacement worlds) and zero
**resyncs** (recovery from a full-world hash mismatch). If one role repeats far more ticks, look for public
work behind a check for a component that role lacks.

## Comparing hashes

Time travel hashes the world held on this machine at the shown tick. In a full-world match, compare the same
match and build after both peers have verified the chosen tick. Check that both actually show that tick.

With visibility, the server keeps private rules and each guest holds a projection. The network checks that
guest against the server's projection for that player. The host and guest can have different time travel
hashes even when everyone sees every object. Turning off hiding at runtime leaves the projection code in place.
Compare confirmed public results at the same tick and check each role's access separately. For a full-world
control, build both peers without visibility references.

## Good to know

- **The host sees everything.** A player who hosts runs the match on their machine, so it has every object (as does the
  editor's Play, playing alone). Test what is hidden with a second machine, and use a [dedicated server](network.md#dedicated-servers)
  where no player should hold the whole match. In a game where one side must not see the other (a seeker and
  hiders), the host shouldn't play on that side, or the match should run on a dedicated server, where no player is
  the host.
- **No host migration.** No player holds the whole world, so a game that hides state can't hand the match to another
  player when the host leaves ([When the host leaves](network.md#when-the-host-leaves)).
- **Commands run on the server alone** in a game that hides state. What the match shows a machine (its local events,
  its `View` lambdas) is sent to it from the server, for the objects it may see: a hidden object's events never reach a
  player who can't see it.
