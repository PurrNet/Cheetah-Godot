<!-- Written by the framework's docs tool from its shared page saved.md: edit that page and write it again, not this file. -->

# What this machine saved

What a machine saved (a best score, a volume, the last name typed) is that machine's: each player's machine has its
own, and the match is the same on every machine, so the match can't read it. Keep such a value in a field whose name starts with `_`,
which is this machine's: the match doesn't keep it, send it or check it. Read and write it in this machine's code,
which reads the match's values too.

```gdscript
class_name GameManager
extends SimulatedIdentity

const SAVED := "user://saved.cfg"

var score := 0
var _high_score := 0                                    # starts with _: this machine's


func _ready() -> void:
	Simulated.on(tick, _play)
	var saved := ConfigFile.new()                       # after the bindings: this machine's code
	if saved.load(SAVED) == OK:
		_high_score = saved.get_value("best", "high_score", 0)


func _play(_delta: float) -> void:
	score += 1


func _process(_delta: float) -> void:                   # this machine's, every frame
	if score > _high_score:
		_high_score = score
		var saved := ConfigFile.new()
		saved.set_value("best", "high_score", _high_score)
		saved.save(SAVED)
```

- This machine's code reads the match's values (the score) and writes this machine's fields. A line that only shows,
  such as a label reading "Best: " and the best score, may read the field too.
- The match's own code never reads or writes it: comparing the score with the best score there would make each machine
  decide differently, and is refused at that line with where to write it. Put that test in this machine's code, as
  above; or, to compare as the match sends an event, in a function connected with `Simulated.local(<signal>, fn)` in `_ready`, which hears it on this machine and carries
  what it needs on the event.
- Where every machine should have the value (a choice the player saved that changes the game), send it as a command
  from this machine's code: the server takes it into the match, and every machine has it from then on
  ([Commands](commands.md)).

A `ConfigFile` in `user://` holds what this machine saved. A field whose name starts with `_` is this machine's.
The body of `_ready` after the `Simulated.*` bindings, `_process` and a function connected with `Simulated.local`
run on this machine, and the match never reads them. Simulated code that names a `_` field is refused (`PGD0074`):
move the line to `_process`, or drop the `_`.
