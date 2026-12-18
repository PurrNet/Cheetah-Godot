<!-- Written by the framework's docs tool from its shared page saved.md: edit that page and write it again, not this file. -->

# What this machine saved

What a machine saved (a best score, a volume, the last name typed) is that machine's: each player's machine has its
own, and the match is the same on every machine, so the match can't read it. Keep such a value in a `[Local]` field,
which is this machine's: the match doesn't keep it, send it or check it. Read and write it in this machine's code,
which reads the match's values too.

```csharp
public partial class GameManager : SimulatedIdentity
{
    const string Saved = "user://saved.cfg";

    public int Score;
    [Local] int highScore;

    public override void _Ready()                       // no mark: plain C#, on each machine
    {
        var saved = new ConfigFile();
        if (saved.Load(Saved) == Error.Ok) highScore = (int)saved.GetValue("best", "high_score", 0);
    }

    public override void _Process(double delta)         // no mark: plain C#, every frame
    {
        if (Score > highScore)
        {
            highScore = Score;
            var saved = new ConfigFile();
            saved.SetValue("best", "high_score", highScore);
            saved.Save(Saved);
        }
    }
}
```

- This machine's code reads the match's values (the score) and writes this machine's fields. A line that only shows,
  such as a label reading "Best: " and the best score, may read the field too.
- The match's own code never reads or writes it: comparing the score with the best score there would make each machine
  decide differently, and is refused at that line with where to write it. Put that test in this machine's code, as
  above; or, to compare as the match sends an event, in a method marked `[On<T>, Local]`, which hears it on this machine and carries
  what it needs on the event.
- Where every machine should have the value (a choice the player saved that changes the game), send it as a command
  from this machine's code: the server takes it into the match, and every machine has it from then on
  ([Commands](commands.md)).

A `ConfigFile` in `user://` holds what this machine saved. `_Ready` and `_Process` with no mark are plain C#, run on
each machine. The simulation's own methods (`[Simulate]`, `[On<T>]`, `[Command]`) never read or write a `[Local]`
field: such a line is refused, with where to write it. A line of a simulated method that sets only this machine's
fields can be wrapped where it stands: `View(() => shown = Score);` runs on each machine once the tick has run there.
