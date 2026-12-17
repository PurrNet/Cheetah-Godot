# Events

Signals are the match's events. A simulated function emits one, and simulated functions hear it on every machine.

```gdscript
class_name Player
extends SimulatedRigidBody3D

signal hit_taken(amount: int, attacker: Player, hit_pos: Vector3)

var health: int = 3
var score: int = 0
var _flash: float = 0.0


func _ready() -> void:
	Simulated.on(hit_taken, _on_hit_taken)
	Simulated.local(hit_taken, _on_hit_local)


# In the match: everyone agrees on the health and the score
func _on_hit_taken(amount: int, attacker: Player, _hit_pos: Vector3) -> void:
	health -= amount
	if health <= 0:
		health = 3
		position = Vector3(0.0, 1.0, 0.0)
		if attacker != null:
			attacker.score += 1


# On this machine: a flash
func _on_hit_local(_amount: int, _attacker: Player, _hit_pos: Vector3) -> void:
	_flash = 0.2
```

A bullet sends it with `target.hit_taken.emit(1, shooter, position)`.

| Register with | Runs | For |
|---|---|---|
| `Simulated.on` | In the match, on every machine | Rules: health, score, spawning |
| `Simulated.local` | On this machine, at once | Effects that should feel instant |
| `Simulated.verified` | On this machine, once the server has confirmed it | What must never be wrong: a "you won" screen, an achievement |

Two unrelated scripts can't both have a signal of one name with different parameters. Give them different names.

## Built-in events

`Simulated.player_joined` and `Simulated.player_left` give the player. `tick` runs every tick. `spawned` runs when the
node enters the match. Areas have `body_entered` and `body_exited`.

## Signals for the whole match

Put them in a script that extends `SimulatedEvents`, add it as an autoload (say `Events`), and emit them from any
simulated code: `Events.round_over.emit(winner)`.

## When a field changes

```gdscript
func _ready() -> void:
	Simulated.changed(heat, _on_heat_changed)                 # In the match
	Simulated.changed_local("heat", _on_heat_local)           # On this machine, at once
	Simulated.changed_verified("heat", _on_heat_verified)     # On this machine, once confirmed
```

The function takes nothing, the new value, or the old and the new value. For a `static var` watched in the match, the
function can change other `static var`s or emit a signal, but not touch the node's own fields.
