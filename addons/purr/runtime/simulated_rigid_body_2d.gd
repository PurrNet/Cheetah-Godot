## A RigidBody2D the match simulates (Box2D's dynamic body, the same on every machine): SimulatedIdentity's rules,
## with `linear_velocity`, `angular_velocity`, `apply_impulse`, `apply_force` and the like in simulated code, and the
## node's CollisionShape2D and CollisionPolygon2D children as the body's shapes. Godot's own physics never moves it:
## the runner does. See addons/purr/docs/getting-started.md.
class_name SimulatedRigidBody2D
extends RigidBody2D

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


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
		freeze = true
