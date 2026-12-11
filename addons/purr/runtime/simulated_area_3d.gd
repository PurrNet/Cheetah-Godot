## An Area3D the match simulates (Box3D's kinematic body with sensor shapes): connect `body_entered` and `body_exited`
## in `_ready` with `Simulated.on(body_entered, _touched)` for deterministic touches across every machine.
class_name SimulatedArea3D
extends Area3D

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


func give_ownership(_player: int) -> void:
	pass


func remove_ownership() -> void:
	pass


func _enter_tree() -> void:
	if not Engine.is_editor_hint():
		monitoring = false
		monitorable = false
