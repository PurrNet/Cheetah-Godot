<!-- Written by the framework's docs tool from its shared page coroutines.md: edit that page and write it again, not this file. -->

# Waiting in the match's time

Simulated code can wait: a mine that arms itself after a moment, a reload, a door that closes three seconds after it
opened. A wait runs in the match's time, the same on every machine. It is rolled back and replayed with the match,
and what the code changes after it is checked every tick like the rest. A wait in seconds counts whole ticks; it holds
while the match is paused and slows with it ([The match clock](time-scale.md)).

```csharp
public partial class TimedMine : SimulatedIdentity
{
    public bool Armed;

    [On<Events.Spawned>]
    async PurrTask ArmAndDetonate()
    {
        await Wait.Seconds(0.4f);
        Armed = true;
        await Wait.Seconds(0.4f);
        QueueFree();
    }
}
```

An `async PurrTask` method waits with `await`: an `[On<T>]` handler, or a helper your simulated code calls.
`Wait.Seconds(seconds)` waits in the match's time, and `Wait.Ticks(ticks)` a number of ticks.

To cancel a job while it waits, keep an integer `job` on the object. Increment it on every start and
cancel. Pass the current number to the async helper as `int mine`. After each wait, check
`if (job != mine) return;` before applying the result. The old wait still wakes, but it can't finish
a replacement job. Return any reserved items when you cancel so another player can use them at once.

After a wait, a `FindAll<T>()` loop in a helper still reads stored rows. If you just increased your own
count, the loop can see its previous value even when you call the helper on another object. To total
everyone's counts, include your own directly and skip your row, or do the sum next tick.
`Wait.NextTick()` waits one tick. Godot's own waits are the match's too in simulated code:
`await ToSignal(GetTree().CreateTimer(seconds), SceneTreeTimer.SignalName.Timeout)` waits in the match's time, and
`await ToSignal(GetTree(), SceneTree.SignalName.PhysicsFrame)` waits a tick.
