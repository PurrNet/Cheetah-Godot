## A CharacterBody2D the match simulates (Box2D's kinematic body, moved by its own code): `velocity`,
## `move_and_slide()`, `is_on_floor()`, `is_on_wall()`, `is_on_ceiling()`, `get_floor_normal()` and
## `get_wall_normal()` in simulated code, as Godot's, the same on every machine. Its one CollisionShape2D (or
## CollisionPolygon2D) child is what moves and slides. SimulatedIdentity's rules. See addons/purr/docs/getting-started.md.
class_name SimulatedCharacterBody2D
extends CharacterBody2D

## Keep this body's collider history for lag-compensated Simulated.rewind_2d() queries (requires purr/max_rewind > 0)
@export var rewind := false
var entity: Dictionary = {}
var alive := false
## Whether this machine's player owns the entity
var is_owner := false
## The player ID that owns the entity, or 0 if unowned
var owner_id := 0
@warning_ignore("unused_signal")
signal tick(delta: float)
@warning_ignore("unused_signal")
signal early_spawned
@warning_ignore("unused_signal")
signal spawned
@warning_ignore("unused_signal")
signal destroyed
@warning_ignore("unused_signal")
signal shown
# `hidden` is CanvasItem's own signal, which the runner emits as the 3D bases'


func give_ownership(_player: int) -> void:
	pass


func remove_ownership() -> void:
	pass
