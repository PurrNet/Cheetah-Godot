## An AnimatableBody3D the match simulates (Box3D's kinematic body: it goes where simulated code puts it, and pushes
## dynamic bodies, the same on every machine). SimulatedIdentity's rules; its CollisionShape3D children are its shapes.
class_name SimulatedAnimatableBody3D
extends AnimatableBody3D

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
		sync_to_physics = false
