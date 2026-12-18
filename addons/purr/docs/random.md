<!-- Written by the framework's docs tool from its shared page random.md: edit that page and write it again, not this file. -->

# Random numbers

In simulated code, the engine's own random calls give the match's numbers: every machine rolls the same ones, and a
rollback replays the same values. Write them as you always do. The server seeds each match as it starts, so two
matches roll differently.

```gdscript
class_name Wanderer
extends SimulatedIdentity

@export var arena_half_size := 8.0
var target := Vector3.ZERO
var kind := 0
var bonus := false


func _ready() -> void:
	Simulated.on(tick, _pick)


func _pick(_delta: float) -> void:
	target = Vector3(randf_range(-arena_half_size, arena_half_size), 0.0, randf_range(-arena_half_size, arena_half_size))
	kind = randi_range(0, 2)          # 0, 1 or 2: both ends in, as Godot's
	bonus = randf() < 0.05
```

`randf()`, `randi()`, `randf_range(from, to)` and `randi_range(from, to)` roll the match's numbers. `randomize()`,
`seed()`, `randfn()`, `rand_from_seed()` and `RandomNumberGenerator` are refused in simulated code (PGD0020): the
match seeds itself.

## What only this machine shows

In this machine's code, a `_process`, a function connected with `Simulated.local(<signal>, fn)` in `_ready` or a View, the same calls are the engine's own: each
machine rolls its own numbers. Use them for what only shows, such as a particle's jitter or which of three hit
sounds plays.
