## An Area3D the match simulates (Box3D's kinematic body with sensor shapes): `_on_body_entered(body)` and
## `_on_body_exited(body)` are simulated code, heard as bodies come into its CollisionShape3D children and leave, the
## same on every machine. SimulatedIdentity's rules. Godot's own Area3D signals stay this machine's.
class_name SimulatedArea3D
extends Area3D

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
		monitoring = false
		monitorable = false
