## Deterministic AI behavior trees in simulated code (`packages/behaviortrees`).
##   static var tree: BehaviorTree = BehaviorTree.selector([
##       BehaviorTree.sequence([func(g): return g.see(), func(g): return g.attack()]),
##       func(g): return g.patrol(),
##   ])
##   func _step(_delta: float) -> void:
##       tree.run(self)
## Note: `selector` and `sequence` are stateful — a leaf returning `BehaviorStatus.RUNNING`
## resumes directly on the next tick without re-evaluating higher-priority siblings.
## For per-tick priority trees (e.g. Stunned > Chase > Patrol), return `BehaviorStatus.SUCCESS`
## from movement leaves or call `tree.reset(self)` on interrupts.
class_name BehaviorTree
extends RefCounted

enum Status { RUNNING, SUCCESS, FAILURE }


static func selector(_children: Array) -> BehaviorTree:
	return BehaviorTree.new()


static func sequence(_children: Array) -> BehaviorTree:
	return BehaviorTree.new()


static func inverter(_child) -> BehaviorTree:
	return BehaviorTree.new()


static func succeeder(_child) -> BehaviorTree:
	return BehaviorTree.new()


static func repeat(_times: int, _child) -> BehaviorTree:
	return BehaviorTree.new()


static func cooldown(_ticks: int, _child) -> BehaviorTree:
	return BehaviorTree.new()


static func wait(_ticks: int) -> BehaviorTree:
	return BehaviorTree.new()


static func leaf(_fn: Callable) -> BehaviorTree:
	return BehaviorTree.new()


func run(_agent: Object = null) -> Status:
	push_error("Purr: BehaviorTree.run is for simulated code, not this machine's code.")
	return Status.FAILURE


func reset(_agent: Object = null) -> void:
	push_error("Purr: BehaviorTree.reset is for simulated code, not this machine's code.")
