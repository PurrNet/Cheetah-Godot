@icon("res://addons/purr/icons/PurrAnimator.svg")
class_name PurrAnimator
extends Node

## The match's animator, the same on every machine.
## Add it as a child of a simulated node and read it with `@onready var anim: PurrAnimator = $PurrAnimator`,
## or take an `anim: PurrAnimator` parameter in a `SimulatedSystem` function.

## The `AnimationTree` to use. It needs an `AnimationNodeStateMachine`.
## Leave it empty to use a child or sibling `AnimationTree`.
@export var animation_tree: NodePath
@export var apply_root_motion := false
@export var speed := 1.0
## Parameters to treat as triggers, which reset when a transition uses them.
## Parameters passed to `set_trigger("...")` in simulated code are added automatically.
@export var triggers: PackedStringArray = []
## Maps BlendSpace1D/2D state names to parameter names, e.g. `{"Move": "Speed"}`.
@export var blend_parameters: Dictionary = {}

var layer_count: int = 0
var parameter_count: int = 0
var is_initialized: bool = true


const StateInfo = _StateInfo
# (the class itself is _StateInfo: Godot refuses an inner class named like a game's own class_name)
class _StateInfo extends RefCounted:
	var short_name_hash: int = 0
	var full_path_hash: int = 0
	var normalized_time: float = 0.0
	var length: float = 0.0
	var speed: float = 1.0
	var speed_multiplier: float = 1.0
	var tag_hash: int = 0
	var loop: bool = false

	# string_to_hash's work, here as the info classes can't name PurrAnimator: a class named inside its own script (an
	# inner class naming its outer one too) ties the script to itself, and leaks it at exit
	static func _hash(name: String) -> int:
		var crc: int = 0xFFFFFFFF
		for b in name.to_utf8_buffer():
			crc ^= b
			for _k in 8:
				crc = ((crc >> 1) ^ 0xEDB88320) if (crc & 1) != 0 else (crc >> 1)
		var u: int = (~crc) & 0xFFFFFFFF
		return u - 0x100000000 if u >= 0x80000000 else u

	func is_name(state_name: String) -> bool:
		var h := _hash(state_name)
		return short_name_hash == h or full_path_hash == h

	func is_tag(tag: String) -> bool:
		return tag_hash == _hash(tag)


const TransitionInfo = _TransitionInfo
# (the class itself is _TransitionInfo: Godot refuses an inner class named like a game's own class_name)
class _TransitionInfo extends RefCounted:
	var name_hash: int = 0
	var user_name_hash: int = 0
	var normalized_time: float = 0.0
	var duration: float = 0.0
	var any_state: bool = false

	func is_user_name(tr_name: String) -> bool:
		var h := _StateInfo._hash(tr_name)
		return name_hash == h or user_name_hash == h


static func string_to_hash(name: String) -> int:
	return _StateInfo._hash(name)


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


func get_current_state_info(_layer := 0) -> _StateInfo:
	return _StateInfo.new()


func get_next_state_info(_layer := 0) -> _StateInfo:
	return _StateInfo.new()


func get_transition_info(_layer := 0) -> _TransitionInfo:
	return _TransitionInfo.new()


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
