<!-- Written by the framework's docs tool from its shared page coroutines.md: edit that page and write it again, not this file. -->

# Waiting in the match's time

Simulated code can wait: a mine that arms itself after a moment, a reload, a door that closes three seconds after it
opened. A wait runs in the match's time, the same on every machine. It is rolled back and replayed with the match,
and what the code changes after it is checked every tick like the rest. A wait in seconds counts whole ticks; it holds
while the match is paused and slows with it ([The match clock](time-scale.md)).

```gdscript
class_name TimedMine
extends SimulatedIdentity

var armed := false


func _ready() -> void:
	Simulated.on(spawned, _on_spawned)


func _on_spawned() -> void:
	arm_and_detonate()


func arm_and_detonate() -> void:
	await get_tree().create_timer(0.4).timeout
	armed = true
	await get_tree().create_timer(0.4).timeout
	queue_free()
```

A simulated function waits with Godot's own `await`:

- `await get_tree().create_timer(seconds).timeout` waits in the match's time;
- `await get_tree().physics_frame` waits one tick;
- `await` on a function of this script that waits runs it and goes on when it ends.

A function that waits, called without `await`, runs on by itself while the caller goes on, as `arm_and_detonate()`
does above. Any other `await` is refused (PGD0062).
