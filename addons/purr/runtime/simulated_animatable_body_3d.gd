## An AnimatableBody3D the match simulates (Box3D's kinematic body: it goes where simulated code puts it, and pushes
## dynamic bodies, the same on every machine). SimulatedIdentity's rules; its CollisionShape3D children are its shapes.
class_name SimulatedAnimatableBody3D
extends AnimatableBody3D

## Keep this body's collider history for lag-compensated Simulated.rewind_3d() queries (requires purr/max_rewind > 0)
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
@warning_ignore("unused_signal")
signal hidden
@warning_ignore("unused_signal")
signal joint_broke(other: Node3D, force: Vector3, torque: Vector3)


func give_ownership(_player: int) -> void:
	pass


func remove_ownership() -> void:
	pass


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		sync_to_physics = false
