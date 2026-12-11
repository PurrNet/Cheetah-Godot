class_name PurrAnimator
extends Node

## Deterministic match animator (`packages/animator`, `Animator.Animated`).
## Place as a child of a simulated node and bind via `@onready var anim: PurrAnimator = $PurrAnimator`
## (or pass `anim: PurrAnimator` to a `SimulatedSystem` static function).

@export var apply_root_motion := false
@export var speed := 1.0


static func string_to_hash(name: String) -> int:
	var crc: int = 0xFFFFFFFF
	for b in name.to_utf8_buffer():
		crc ^= b
		for _k in 8:
			crc = ((crc >> 1) ^ 0xEDB88320) if (crc & 1) != 0 else (crc >> 1)
	var u: int = (~crc) & 0xFFFFFFFF
	return u - 0x100000000 if u >= 0x80000000 else u


func set_float(_param: Variant, _value: float, _damp_time := 0.0, _delta_time := 0.0) -> void:
	pass


func set_bool(_param: Variant, _value: bool) -> void:
	pass


func set_integer(_param: Variant, _value: int) -> void:
	pass


func set_trigger(_param: Variant) -> void:
	pass


func reset_trigger(_param: Variant) -> void:
	pass


func get_float(_param: Variant) -> float:
	return 0.0


func get_bool(_param: Variant) -> bool:
	return false


func get_integer(_param: Variant) -> int:
	return 0


func get_layer_weight(_layer: int) -> float:
	return 0.0


func set_layer_weight(_layer: int, _weight: float) -> void:
	pass


func get_layer_index(_name: String) -> int:
	return -1


func get_layer_name(_layer: int) -> String:
	return ""


func get_current_state_info(_layer := 0) -> Dictionary:
	return {}


func get_next_state_info(_layer := 0) -> Dictionary:
	return {}


func get_transition_info(_layer := 0) -> Dictionary:
	return {}


func is_in_transition(_layer := 0) -> bool:
	return false


func has_state(_layer: int, _state: Variant) -> bool:
	return false


func play(_state: Variant, _layer := -1, _normalized_time := NAN) -> void:
	pass


func cross_fade(_state: Variant, _duration: float, _layer := -1, _normalized_offset := NAN) -> void:
	pass


func cross_fade_in_fixed_time(_state: Variant, _duration: float, _layer := -1, _normalized_offset := NAN) -> void:
	pass


func rebind() -> void:
	pass
