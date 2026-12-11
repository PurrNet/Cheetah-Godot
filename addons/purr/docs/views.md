<!-- Written by the framework's docs tool from its shared page views.md: edit that page and write it again, not this file. -->

# What only this machine shows

Your simulated code is the match: it runs the same on every machine, rolled back and checked. What a machine shows
(an animation, a sound, a UI panel, particles) is that machine's, and you write it apart from the match. A
script that extends `SimulatedIdentity` (or one of the simulated bodies) holds both: the match's fields and code, and beside them what this machine shows of it.

```gdscript
class_name Knight
extends SimulatedIdentity

signal damaged(amount: int)

var hp := 10

func _ready() -> void:
	Simulated.on(damaged, _hurt)                       # the match
	Simulated.local(damaged, _show_hurt)               # this machine, when it hears the event

func _hurt(amount: int) -> void:                       # the match
	hp -= amount
	Simulated.view(func(): (get_node("AnimationPlayer") as AnimationPlayer).play("hit"))   # once the tick has run here
	if hp <= 0:
		Simulated.view_verified(func(): (get_node("DeathScreen") as Control).show())       # ...once the server confirmed it

func _show_hurt(_amount: int) -> void:                 # this machine, when it hears the event
	(get_node("HitSound") as AudioStreamPlayer3D).play()

func _process(_delta: float) -> void:                  # every frame
	(get_node("GameOver") as Control).visible = hp <= 0
```

- **A function connected with `Simulated.local(<signal>, fn)` in `_ready`** hears an event of the match on this machine, as this machine predicted the tick: a rollback
  may take it back, so let it start an effect, not count. A function connected with `Simulated.verified(<signal>, fn)` in `_ready` hears it once the server confirmed
  the tick, never taken back.
- **A `_process`** runs on this machine every frame, reading the match's fields as this frame has them: a health
  bar, a panel shown while something is true, a model's wobble.
- **A field whose name starts with `_`** is this machine's: never sent, rolled back or checked. Only this machine's code reads and
  writes it.
- **`Simulated.view(func(): ...)`**, where the cause is: each machine runs the lambda once, after the tick has run
  there, as it predicts it; **`Simulated.view_verified(func(): ...)`** runs it once the server has confirmed the tick.
  What the lambda reads of the match is copied at its line, and it changes nothing of the match.
- Godot's events are signals connected at the top of `_ready`: `Simulated.on(signal, fn)` runs in the match,
  `Simulated.local(signal, fn)` runs on this machine as it predicts the tick, and `Simulated.verified(signal, fn)` runs
  once the server confirmed it.

## A line left in the match

In the match's code, a line that reaches Godot's nodes (an `AnimationPlayer`, an `AudioStreamPlayer3D`, a `Control`) is refused at its line.

```gdscript
func _hurt(amount: int) -> void:
	hp -= amount
	(get_node("AnimationPlayer") as AnimationPlayer).play("hit")   # refused: put it in Simulated.view(func(): ...),
	                                                               # a function given to Simulated.local(...), or _process
```

## What a view doesn't do

A view shows; it doesn't move, switch off or make what the match holds.

`_process`, `Simulated.view(func(): ...)`, and functions given to `Simulated.local(...)` / `Simulated.verified(...)`
are this machine's code: change the match's fields and nodes' places in simulated handlers (`Simulated.on(...)`), never
there. Move a child that only shows (a mesh with no script).
