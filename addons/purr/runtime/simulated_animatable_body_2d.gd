## An AnimatableBody2D the match simulates (Box2D's kinematic body: it goes where simulated code puts it, and pushes
## dynamic bodies, the same on every machine). SimulatedIdentity's rules; its CollisionShape2D and CollisionPolygon2D
## children are its shapes. notes/godot/physics2d.md.
class_name SimulatedAnimatableBody2D
extends AnimatableBody2D

## Keep this body's collider history for lag-compensated Simulated.rewind_2d() queries (requires purr/max_rewind > 0)
@export var rewind := false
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
		sync_to_physics = false
