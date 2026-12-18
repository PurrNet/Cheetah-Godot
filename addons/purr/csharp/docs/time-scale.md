<!-- Written by the framework's docs tool from its shared page time-scale.md: edit that page and write it again, not this file. -->

# The match clock, pausing and slow motion

Simulated code reads the **match's own clock** on `Match`: every machine sees the same tick, the same tick length,
and the same match time. Setting the match's time scale to `0` pauses the match on every machine, `1` resumes it,
and a value between `0` and `1` slows it down. Like any simulated field, the match's scale is rolled back and
replayed with the match, kept in snapshots, and checked every tick.

**Godot's `Godot.Time` is this machine's wall clock.** Using `Godot.Time.*` in simulated code is refused (`PCS0588`):
read `Match.*` instead.

## Pausing, slow motion and reading the clock

A pause or slow-motion button sends a command so every machine changes the scale on the same tick. Once any simulated
code in the game writes the scale, the match tracks scaled time, scaled delta, fixed-step time and unscaled clocks; a
game that never writes the scale pays nothing for it.

```csharp
public partial class MatchClock : SimulatedIdentity
{
    public float Step, FixedStep, Now, FixedNow, UnscaledStep, UnscaledNow, RawDt, RawT;
    public float Scale = 1f;
    public int Ticks;

    [Command]
    public void Pause([Sender] PlayerID sender = default) => Match.TimeScale = 0f;

    [Command]
    public void Slow([Sender] PlayerID sender = default) => Match.TimeScale = 0.5f;

    [Command]
    public void Resume([Sender] PlayerID sender = default) => Match.TimeScale = 1f;

    [Simulate]
    void Sample()
    {
        Step = Match.DeltaTime;
        FixedStep = Match.FixedDeltaTime;
        Now = Match.Time;
        FixedNow = Match.FixedTime;
        UnscaledStep = Match.UnscaledDeltaTime;
        UnscaledNow = Match.UnscaledTime;
        Scale = Match.TimeScale;
        Ticks = Match.Tick;
        RawDt = Match.Dt;
        RawT = Match.T;
    }
}
```

## Clock members

Every engine has the same ten members on `Match`, in its own casing.

`Match.TimeSinceLevelLoad`, the match's time since its scene last changed, is in [Scene loads](scene-loads.md).

| Member | Type | Meaning |
|---|---|---|
| `Match.DeltaTime` | `float` | Tick length times `Match.TimeScale` (0 while paused; whole step length in physics touch handlers and `FixedUpdate`) |
| `Match.FixedDeltaTime` | `float` | Length of a tick (and fixed step) in seconds, whatever `Match.TimeScale` is |
| `Match.Time` | `float` | Match time in seconds, scaled by `Match.TimeScale` (`FixedTime` on the fixed side) |
| `Match.FixedTime` | `float` | Match time at the last fixed step in seconds |
| `Match.UnscaledDeltaTime` | `float` | Unscaled tick length in seconds (only in a match that sets `Match.TimeScale`) |
| `Match.UnscaledTime` | `float` | Unscaled match time in seconds (only in a match that sets `Match.TimeScale`) |
| `Match.TimeScale` | `float` | The match's time scale (get/set; `0` pauses, `1` is full speed, `0..1` slows; `1` when never set) |
| `Match.Tick` | `int` | Current tick number, counting from `0` |
| `Match.Dt` | `float` | Raw length of a tick in seconds (unscaled) |
| `Match.T` | `float` | Raw seconds since the match started (unscaled) |

## Finishing a match

When the game reaches its win condition, store the outcome in simulated fields and call
`Match.Finish()`. This marks the current tick as the last one.

```csharp
public partial class Race : SimulatedIdentity
{
    public PlayerID LastPlayer, Winner;
    public int Remaining, Score;

    [Simulate]
    void OnTick()
    {
        if (Remaining != 1) return;
        Winner = LastPlayer;
        Match.Finish();
        Score++;
    }
}
```

The score still increases and later systems still run. Calling `Finish()` again in that tick
has no further effect. Your game decides ties and can still change the winner during the tick.

A correction can undo a predicted finish. Keep the finish rule in the simulation, show the
result from [view code](views.md) and validate a competitive result before granting rewards.
Games split across shards cannot use `Match.Finish()`.

## Rules and limits

- **Zero cost when unused**: a game whose simulated code never sets the time scale allocates no clock state and runs no
  fixed-step check. Reading the unscaled clocks in such a game is refused with an error telling you to use the regular
  `deltaTime`/`time` (`delta_time`/`time`, `DeltaTime`/`Time`), since there is nothing they would differ from.
- **Range `0` to `1`**: negative values, `NaN`, and values above `1` written as constants are refused at build time;
  runtime values below `0`, `NaN`, or above `100` keep the previous scale, and values above `1` are clamped to `1` for
  now (faster than `1` would run more than one fixed physics step per tick).
- **Physics and waits**: while paused (`0`), per-tick methods still run with a `0` scaled delta, commands and events
  still arrive (so a command can resume the match), the physics step is held, and timed waits pause until resumed.
- **Real seconds while slowed**: to time something in seconds the scale doesn't stretch (slow motion that lasts three
  seconds), add up the unscaled delta (`unscaledDeltaTime`, `unscaled_delta_time`, `UnscaledDeltaTime`) or compare the
  unscaled time.
