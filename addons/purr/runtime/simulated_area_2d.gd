## An Area2D the match simulates (Box2D's kinematic body with sensor shapes): `_on_body_entered(body)` and
## `_on_body_exited(body)` are simulated code, heard as bodies come into its CollisionShape2D children and leave, the
## same on every machine. SimulatedIdentity's rules. Godot's own Area2D signals stay this machine's.
## notes/godot/physics2d.md.
class_name SimulatedArea2D
extends Area2D

var entity: Dictionary = {}
var alive := false
## Whether this machine's player owns the entity (its multiplayer authority, in the match)
var mine := false
## The match made the entity, or destroyed it; this machine has it, or no longer (SimulatedIdentity says more)
signal spawned
signal destroyed
signal shown
# `hidden` is CanvasItem's own signal, which the runner emits as the 3D bases' (Provisional: it's Godot's too, as the
# node is hidden)


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		monitoring = false
		monitorable = false
