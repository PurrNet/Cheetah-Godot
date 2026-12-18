<!-- Written by the framework's docs tool from its shared page text.md: edit that page and write it again, not this file. -->

# Text and numbers in a simulated game

Text your simulated code keeps (a lap's time, a name, a log) is part of the match: the same characters on every
machine, checked every tick. You write it as you do in your language. This page says how numbers are written into
it, and what is refused.

```csharp
public partial class Lap : SimulatedIdentity
{
    public float Seconds;
    public int Laps, Points;
    public string Time = "", Board = "";

    [Simulate]
    void Write()
    {
        Seconds += Match.DeltaTime;
        int minutes = (int)(Seconds / 60f);
        Time = minutes.ToString("00") + ":" + (Seconds - minutes * 60).ToString("00.000");   // "01:07.250"
        Board = $"Lap {Laps:D2}, {Points * 1000:N0} points, {Seconds / 90f:P1} of par";  // "Lap 03, 12,000 points, 74.7 % of par"
    }
}
```

**The point is always `.`**, on every machine, whatever language the machine is set to, so every player's match has
the same text. **A number with no format** is written with the fewest digits that read back as the same number:
`0.1`, `2.5`, `3`.

**A half rounds away from zero** where a format cuts decimals: `0.125` with two decimals is `0.13`. What rounds to zero
has no minus sign: `-0.001` with two decimals is `0.00`.

## Number formats

You write it as in C#: `$"..."`, `string.Format`, `ToString("F2")`, `+` and a `StringBuilder`.

| Format | Writes | Example |
|---|---|---|
| `F` and decimals | fixed decimals (`F` alone is `F2`) | `3.14159f.ToString("F2")` is `3.14` |
| `N` and decimals | `,` between thousands | `1234567.ToString("N0")` is `1,234,567` |
| `P` and decimals | a percent, with a space | `0.125f.ToString("P1")` is `12.5 %` |
| `D` and digits | a whole number with zeros in front | `7.ToString("D3")` is `007` |
| `X`, `x` and digits | a whole number in hex | `255.ToString("X4")` is `00FF` |
| a pattern of `0`, `#`, `.` and `,` | `0` a digit always, `#` one where the number has it, `,` thousands | `lapTime.ToString("00.000")` is `07.250`; `"#,##0"` |

They work in `ToString`, in `$"{x:F2}"`, in `string.Format`, `StringBuilder.AppendFormat` and `Debug.LogFormat`.

Thousands are always parted by `,`. Passing `CultureInfo.InvariantCulture` is allowed and changes nothing. A bool is
written `true` and `false`, where C#'s text of one is `True` and `False`: text compared with `"True"` is never equal.
`AppendLine` adds `"\n"` on every machine.

**Rounding is the match's own**: a double's first 15 digits (a float's 7), then a half rounds away from zero.
`0.125f.ToString("F2")` is `0.13` in the match, where .NET 8 writes `0.12`. .NET writes a number in the machine's
language where none is given (`0,13` on a machine set to German); the match writes `0.13` everywhere.

## What is refused, and what to write

| You write | Why | Write instead |
|---|---|---|
| `price.ToString("C")` | money is written in the machine's country's way | `$"${price:N2}"` |
| `x.ToString("E2")`, `x.ToString("G3")` | the simulation's text has no exponents | `F2`, or a pattern such as `0.###` |
| `x.ToString("0.0 m")`, `x.ToString("0%")` | text or a percent sign inside the pattern | `$"{x:0.0} m"`, `P0` or `$"{x * 100:0}%"` |
| `x.ToString("#;(#)")` | sections for negatives | `x < 0 ? ... : ...` |
| `x.ToString("F12")` of a float | a float has 9 decimals that mean something | `F9` or fewer |
| `x.ToString("N0", new CultureInfo("de-DE"))`, `CultureInfo.CurrentCulture` | another machine would write other text | no culture, or `CultureInfo.InvariantCulture` |

Every message names the line and says what to write.

Text you only show (a label set in a `[View]` method (or unmarked `_Process`), or in a view lambda from what the text is made of) is your
engine's own, with every format it has:

```csharp
[View] void Show() => Label.Text = Speed.ToString("E2");      // fine: plain C#
```
