class_name PurrAnimator
extends Node

## Deterministic match animator (`packages/animator`, `Animator.Animated`).
## Place as a child of a simulated node and bind via `@onready var anim: PurrAnimator = $PurrAnimator`
## (or pass `anim: PurrAnimator` to a `SimulatedSystem` static function).

## Optional path to the `AnimationTree` whose `AnimationNodeStateMachine` is baked into this animator.
## Leave empty to auto-discover a child or sibling `AnimationTree` on the same simulated entity.
@export var animation_tree: NodePath
@export var apply_root_motion := false
@export var speed := 1.0
## Optional parameter names treated as one-shot triggers (auto-consumed when a transition fires).
## Any parameter passed to `set_trigger("...")` in simulated code is also promoted to a trigger automatically.
@export var triggers: PackedStringArray = []
## Optional map of BlendSpace1D/2D state names to parameter names (e.g. `{"Move": "Speed"}`).
@export var blend_parameters: Dictionary = {}

var layer_count: int = 0
var parameter_count: int = 0
var is_initialized: bool = true


class StateInfo extends RefCounted:
	var short_name_hash: int = 0
	var full_path_hash: int = 0
	var normalized_time: float = 0.0
	var length: float = 0.0
	var speed: float = 1.0
	var speed_multiplier: float = 1.0
	var tag_hash: int = 0
	var loop: bool = false

	func is_name(state_name: String) -> bool:
		var h := PurrAnimator.string_to_hash(state_name)
		return short_name_hash == h or full_path_hash == h

	func is_tag(tag: String) -> bool:
		return tag_hash == PurrAnimator.string_to_hash(tag)


class TransitionInfo extends RefCounted:
	var name_hash: int = 0
	var user_name_hash: int = 0
	var normalized_time: float = 0.0
	var duration: float = 0.0
	var any_state: bool = false

	func is_user_name(tr_name: String) -> bool:
		var h := PurrAnimator.string_to_hash(tr_name)
		return name_hash == h or user_name_hash == h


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


func get_current_state_info(_layer := 0) -> StateInfo:
	return StateInfo.new()


func get_next_state_info(_layer := 0) -> StateInfo:
	return StateInfo.new()


func get_transition_info(_layer := 0) -> TransitionInfo:
	return TransitionInfo.new()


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
