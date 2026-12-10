## A RigidBody3D the match simulates (Box3D's dynamic body, the same on every machine): SimulatedIdentity's rules,
## with `linear_velocity`, `angular_velocity` and `apply_central_impulse` in simulated code, and the node's
## CollisionShape3D children as the body's shapes. Godot's own physics never moves it: the runner does.
class_name SimulatedRigidBody3D
extends RigidBody3D

## Keep this body's collider history for lag-compensated Simulated.rewind_3d() queries (requires purr/max_rewind > 0)
@export var rewind := false
var entity: Dictionary = {}
var alive := false
## Whether this machine's player owns the entity (its multiplayer authority, in the match)
var mine := false
## The match made the entity, or destroyed it; this machine has it, or no longer (SimulatedIdentity says more)
signal spawned
signal destroyed
signal shown
signal hidden


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
