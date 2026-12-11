## An external static ECS system lowered to Purr without attaching a node to the scene.
## Extend SimulatedSystem to write standalone deterministic systems that query components, react to signals, and
## declare execution order in `static func _ready()`:
##
##   class_name CrateSystems
##   extends SimulatedSystem
##
##   static func _ready() -> void:
##       Simulated.on(Simulated.tick, hop).before(Stages.PHYSICS)
##       Simulated.on(Crate.body_entered, _hit)
##
##   static func hop(crate: Crate, delta: float) -> void:
##       crate.height += delta
##
##   static func _hit(other: Node3D, crate: Crate) -> void:
##       ...
##
## A static function runs only when connected in `static func _ready()` with `Simulated.on(...)` (and optional
## `.before(...)` / `.after(...)` against other system functions, classes, `Stages.TICK`, or `Stages.PHYSICS`).
## Unconnected static functions are plain helpers.
class_name SimulatedSystem
extends Object
