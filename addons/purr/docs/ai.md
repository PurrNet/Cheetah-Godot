# AI and navigation

## Behavior trees

Make the tree once and run it in a tick:

```gdscript
class_name Guard
extends SimulatedIdentity

var alert: bool = false
var attacks: int = 0

static var tree: BehaviorTree = BehaviorTree.selector([
	BehaviorTree.sequence([func(g): return g.see(), func(g): return g.attack()]),
	BehaviorTree.cooldown(10, func(g): return g.patrol()),
])


func _ready() -> void:
	Simulated.on(tick, _sim_tick)


func _sim_tick(_delta: float) -> void:
	tree.run(self)


func see() -> BehaviorTree.Status:
	return BehaviorTree.Status.SUCCESS if alert else BehaviorTree.Status.FAILURE


func attack() -> BehaviorTree.Status:
	attacks += 1
	return BehaviorTree.Status.SUCCESS


func patrol() -> BehaviorTree.Status:
	return BehaviorTree.Status.RUNNING
```

A step that returns `RUNNING` is gone on with at the next tick, and the steps before it aren't asked again. Where
something more urgent has to interrupt (stunned, then chase, then patrol), return `SUCCESS` from the steps each tick
instead, or call `tree.reset(self)` when it happens.

## Paths

`Navigation.NavMesh` finds paths over triangles you give it. It isn't Godot's `NavigationRegion3D`.

```gdscript
var nav := Navigation.NavMesh.from_mesh(mesh)      # Built and ready. A mesh made by code: worlds.md
var corners: Array[Vector3] = []
var status := nav.find_path(position, goal, corners)
if status == Navigation.PathStatus.COMPLETE:
	next_corner = corners[0]
```

| Call | Gives |
|---|---|
| `nav.find_path(from, to, corners)` | `COMPLETE`; `PARTIAL`, where it gets as near as it can; or `INVALID` |
| `nav.raycast(from, to)` | `hit` is true when something is in the way, and `point` is where it stops |
| `nav.nearest(point)` | `found`, and `point`, the nearest walkable one |

To give ground a cost, or close some of it, set `areas` and `costs` and call `nav.build()` again. Each call above takes
a mask last, with `1 << area` for each area it may use.
