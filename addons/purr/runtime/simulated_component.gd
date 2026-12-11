## A pure data component attached as a child of a simulated entity node (SimulatedIdentity, SimulatedRigidBody3D, etc.).
## Its script is lowered to a Purr ECS component on the same entity as its parent node, letting multiple components
## compose onto one entity without inheritance. While the game runs, PurrRunner syncs its typed fields and the entity
## metadata below from the match every frame so this machine's code (_process, _ready, view lambdas) can read them.
class_name SimulatedComponent
extends Node

## The entity this component belongs to: {birth, lineage}, empty before the match has it
var entity: Dictionary = {}
## Whether the match still has the entity
var alive := false
## The player ID that owns the entity (0 when unowned)
var owner_id := 0
## Whether this machine's player owns the entity (this machine's code only)
var is_owner := false
