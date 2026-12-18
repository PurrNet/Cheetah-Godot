<!-- Written by the framework's docs tool from its shared page commands.md: edit that page and write it again, not this file. -->

# Commands and ownership

A button, a menu, a chat box or a test is this machine's code: it can't change the match by itself. It sends a
**command**. The command goes to the match, and every machine runs it on the same tick, with the player who sent it.

Every command says who may send it:

- **Only the owner** of the object it is called on (see [owners](spawning.md)). Use this for what a player does to
  their own things.
- **Any player**, with the sender handed to the command. Check the sender yourself before acting: a cheater can send
  any command with any values.

A command with neither is refused.

```csharp
public partial class Racer : SimulatedIdentity
{
    public string DisplayName = "Player";
    public bool Taken;
    public int Cheers;
    public PlayerID LastCheer;

    // Only the player who owns this racer may rename it
    [Command, WithOwnership]
    public void Rename(string newName)
    {
        if (newName.Length == 0 || newName.Length > 16) return;
        DisplayName = newName;
    }

    // Any player may take a racer nobody has taken
    [Command]
    public void Claim([Sender] PlayerID sender = default)
    {
        if (Taken) return;
        Taken = true;
        GiveOwnership(sender);
    }

    // Any player may cheer, and the racer keeps who did last
    [Command]
    public void Cheer([Sender] PlayerID sender = default)
    {
        Cheers++;
        LastCheer = sender;
    }
}
```

## Sending a command from this machine's code

Call the command from plain code, as a method of the object. The call doesn't run the command's code there and then:
it sends the command, and the match runs it on every machine at a tick. A field the command changes has its new value
from that tick on, not right after the call. The sender isn't passed: the match fills it in.

```csharp
public partial class Hud : CanvasLayer
{
    [Export] public Racer Racer;

    public void OnRenameClicked(string text) => Racer.Rename(text);
    public void OnClaimClicked() => Racer.Claim();
    public void OnCheerClicked() => Racer.Cheer();
}
```

`[Sender] PlayerID sender = default` goes last, after the parameters the caller passes: with `= default` plain code
leaves it out, and C# puts a parameter with a default after the others. Whatever a caller passes there isn't sent: the
match puts in the player who sent the command.

A command that plain code calls is `public` (or `internal`), and so are its class and the types it takes: a private or
protected one is refused where it is called (PGC0008).

## What a command can carry

Numbers, bools, enums, text, `Vector2`, `Vector3`, `Quaternion`, `Color`, a `PlayerID`, an `Entity`, and a node of a
simulated class (its entity).

Held input (moving, a trigger held down) isn't a command: it is [input](input.md), sent every tick.

A command may also change who sees what: a hand of cards shown to everyone when its player folds, the table's cards
for the players who sat down. [Hiding state from players](visibility.md#audiences-of-several-players) has a
turn-based card table built of commands and audiences.

## Refused

- A `[Command]` with neither `[Sender]` nor `[WithOwnership]` (PCS0036). The quick fix adds
  `[Sender] PlayerID sender = default`.

- Godot's `[Rpc]` on a simulated class (PGC0005): write a `[Command]`.
- `SetMultiplayerAuthority(...)` in simulated code (PGC0004): use `GiveOwnership(player)` and `RemoveOwnership()`.
