# Spawning

## A node for each player

Listen for players in a node of your main scene:

```gdscript
class_name Arena
extends SimulatedIdentity

@export var player_scene: PackedScene
var next_spawn: int = 0


func _ready() -> void:
	Simulated.on(Simulated.player_joined, _on_player_joined)


func _on_player_joined(player: int) -> void:
	var p := player_scene.instantiate() as Player
	p.position = Vector3(next_spawn * 4.0, 1.0, 0.0)
	p.give_ownership(player)
	add_child(p)
	next_spawn += 1
```

1. **Give the new node its type**: `var p := scene.instantiate() as Player`.
2. **Then set it up**: its position, its fields and its owner.
3. **Then add it**, with `add_child(p)` or `add_sibling(p)`. Don't use `p` after that line.

## Remove it when they leave

In the player's own script:

```gdscript
func _ready() -> void:
	Simulated.on(Simulated.player_left, _on_player_left)


func _on_player_left(player: int) -> void:
	if owner_id == player:
		queue_free()
```

## Owners

Every simulated node has `owner_id` and `is_owner`. Input read in a node's tick is its owner's.

- In simulated code, only compare `owner_id` with `==` and `!=`. For a number to count with (a seat, a color), keep a
  field of your own: `var slot: int`.
- In plain scripts `owner_id` is an `int`, and 0 means nobody.
- `give_ownership(player)` and `remove_ownership()` change the owner during the match, in simulated code.

## Finding nodes

`Simulated.find_all(Player)` gives every one, in simulated code and in a HUD's `_process`.

## Changing the parent

`reparent(new_parent)` keeps the node where it is in the world. `reparent(new_parent, false)` keeps its local position
instead, and is the one to use when you set `position` in the same function. `reparent(null)` gives it back its first
parent. It happens at the end of the tick. `get_parent()`, `get_child_count()` and `get_child(i)` read the result.

Physics bodies can't be reparented.

## Teleporting

Nodes glide between ticks on screen. After moving one far away, call `Simulated.snap(self)`, and it appears there
instead of sliding across the level.
