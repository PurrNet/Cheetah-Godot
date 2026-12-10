## A CharacterBody2D the match simulates (Box2D's kinematic body, moved by its own code): `velocity`,
## `move_and_slide()`, `is_on_floor()`, `is_on_wall()`, `is_on_ceiling()`, `get_floor_normal()` and
## `get_wall_normal()` in simulated code, as Godot's, the same on every machine. Its one CollisionShape2D (or
## CollisionPolygon2D) child is what moves and slides. SimulatedIdentity's rules. notes/godot/physics2d.md.
class_name SimulatedCharacterBody2D
extends CharacterBody2D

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
