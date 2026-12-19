<!-- Written by the framework's docs tool from its shared page commands.md: edit that page and write it again, not this file. -->

# Commands and ownership

A button, a menu, a chat box or a test is this machine's code: it can't change the match by itself. It sends a
**command**. The server chooses the tick and supplies the player who sent it. In a full-world match the clients
run the same command on that tick. With [visibility](visibility.md), only the server runs it. Each client receives
the results it may see.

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

Call the command from plain code as a method of the object. Leave out the sender. The call queues a request.
Read the result when the match applies it. Even a successful send can reach a handler whose game rules refuse it.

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
simulated class (its entity). You can send a struct with fields and auto-properties, or an ordered list or array
of plain values such as `List<int>` or `List<BuildOrder>`. Keep text and collections out of list elements.
A map or set can't be sent.

Held input (moving, a trigger held down) isn't a command: it is [input](input.md), sent every tick.

## Acting on a predicted turn

A client can show tick 90, when the stone stops, while the server is still on tick 87. A launch sent now can
run on tick 88 and fail the server's “still moving” check. The request carries no instruction to wait for tick 90.
It can also run later if delivery takes time or an earlier ordered command is missing.

For a one-shot action, enable the button on a [verified event](events.md) announcing the turn. Still check the
sender, turn and phase in the handler. Two players can act on the same confirmed state.

For example, give a shared machine each job's round, ticket and step. Send all three with a request. Reject a
stale ticket or step, report a busy arm separately, and advance the step on success. A second request for the
same step then can't operate the arm twice. Retry a busy request only while that same step is current, with a
deadline. A fixed delay alone can't tell you whether the first request succeeded.

To diagnose a refusal, record the requested step and the client's predicted and verified ticks at send time.
Compare them with the server's execution tick, sender, current step and reason for refusal. A rejection count
alone can't distinguish a busy arm from a step another player already took.

A command may also change who sees what: a hand of cards shown to everyone when its player folds, the table's cards
for the players who sat down. [Hiding state from players](visibility.md#audiences-of-several-players) has a
turn-based card table built of commands and audiences.

## Refused

- A `[Command]` with neither `[Sender]` nor `[WithOwnership]` (PCS0036). The quick fix adds
  `[Sender] PlayerID sender = default`.

- Godot's `[Rpc]` on a simulated class (PGC0005): write a `[Command]`.
- `SetMultiplayerAuthority(...)` in simulated code (PGC0004): use `GiveOwnership(player)` and `RemoveOwnership()`.
