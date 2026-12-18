<!-- Written by the framework's docs tool from its shared page collections.md: edit that page and write it again, not this file. -->

# Lists, maps and sets in match state

Your simulated code keeps its state in the lists, maps and sets you already use. They are the match's state like any
other field: sent, rolled back, replayed and checked every tick, the same on every machine. You call the methods you
know. The few that can't mean the same thing in a match are refused on the line, with what to write instead.

```gdscript
class_name Scoreboard
extends SimulatedIdentity

var recent: Array[int] = []
var names: Array[String] = ["zeta", "Alpha", "beta"]
var scores: Dictionary[int, int] = {}
var opened: Dictionary[int, bool] = {}          # a set: the keys are what it holds
var total := 0


func _ready() -> void:
	Simulated.on(tick, _tally)
	Simulated.command(score).with_sender()


func score(sender: int) -> void:
	scores[sender] = scores.get(sender, 0) + 1
	recent.append(Match.tick)
	if recent.size() > 5:
		recent.remove_at(0)
	opened[scores[sender]] = true


func _tally(_delta: float) -> void:
	names.sort()                                # "Alpha", "beta", "zeta" on every machine
	total = 0
	for player in scores:                       # in the order the keys were added
		total += scores[player]
	if 3 in opened and not names.has("three"):
		names.append("three")
```

## What you can call

`String`, `Array[T]`, the `Packed*Array`s and `Dictionary[K, V]`. A `Dictionary[K, bool]` is a set: what it holds is
its keys. An untyped `Array` or `Dictionary` is refused (`PGD0005`, `PGD0008`): write the typed one, `Array[int]`,
`Dictionary[int, String]`.

| Collection | What works |
|---|---|
| `Array[T]`, `Packed*Array` | `size`, `is_empty`, `append`, `push_back`, `push_front`, `insert`, `remove_at`, `erase`, `clear`, `has`, `find`, `front`, `back`, `pop_back`, `resize`, `reverse`, `sort` (of `int`, `float` and `String`), `duplicate`, `[i]`, `in`, `for` |
| `Dictionary[K, V]` | `size`, `is_empty`, `has`, `get` (with a default too), `erase`, `clear`, `keys`, `values`, `duplicate`, `[key]`, `in`, `for` |

A method of an `Array` or a `Dictionary` that isn't in the table is refused (`PGD0022`), with where to move it: a view
or `_process`, where all of Godot's work.

## Where it differs

Nothing a simulated game does can stop a tick with an exception, and nothing touches memory it shouldn't. Where the
language would throw or fail, the match goes on by one rule: a read past the end of a list, or of a key that isn't
there, gives the type's zero, and a write past the end does nothing.

**Order.** A map and a set go through their keys in the order they were added, always, on every machine.

**Sorting** is stable: equal elements keep their order. Text is sorted ordinally, by each character's number in
Unicode, the same on every machine: every capital comes before every small letter, so `"Banana"` comes before
`"apple"`.

## What is refused, and what to write

| You write | Why | Write instead |
|---|---|---|
| `var items := []`, `var bag: Dictionary = {}` | the match holds a collection of one type | `var items: Array[int] = []`, `var bag: Dictionary[int, String] = {}` |
| `items.filter(...)`, `items.map(...)` and other methods not in the table above | they aren't the match's | a `for` loop, or the call in a view or `_process` |
| `sort()` of an `Array` that isn't of `int`, `float` or `String` | the match sorts numbers and text | keep what you sort by in an `Array[int]`, `Array[float]` or `Array[String]` |
| a command parameter that is an `Array[String]`, a `PackedStringArray`, a `Dictionary` or a nested `Array` (`PGD0055`) | a command carries plain values, `String`, nodes and `Array`s of plain values | send each text in a command of its own, or a number that stands for it |

Every message names the line and says what to write.
