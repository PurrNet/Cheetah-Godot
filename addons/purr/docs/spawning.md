<!-- Written by the framework's docs tool from its shared page spawning.md: edit that page and write it again, not this file. -->

# Spawning, owners and finding objects

The match's code makes and destroys the match's objects, the same on every machine. What it makes is in the match
from the end of the tick: every machine shows it from then on.

## An object for each player

Hear each player join, make their object, and give it to them:

```gdscript
class_name Arena
extends SimulatedIdentity

@export var player_scene: PackedScene
var joined := 0


func _ready() -> void:
	Simulated.on(Simulated.player_joined, _on_player_joined)


func _on_player_joined(player: int) -> void:
	var p := player_scene.instantiate() as Player        # 1. give it its type
	p.position = Vector3(joined * 4.0, 1.0, 0.0)         # 2. set it up: its place, its fields, its owner
	p.number = joined
	p.give_ownership(player)
	add_child(p)                                         # 3. add it
	joined += 1
```

Use the new node only between instantiating it and adding it (`add_child`/`AddChild`, or
`add_sibling`/`AddSibling`): set it up there, and don't use it after that line. The build bakes the scene's own
nodes, colliders and Inspector values, so what the editor shows is what spawns; what you set before adding it goes
over them.

Where it goes is the line that adds it, as in Godot:

| Line | The new node's parent | Its `position` is from |
|---|---|---|
| `add_child(p)` | This node | This node |
| `add_sibling(p)` | This node's parent | The parent |
| `course.add_child(p)`, `course` another simulated node | `course` | `course` |

A node spawned under another moves with it. Under a physics body it doesn't: a body moves in the world, so the new node
stays at the top of the scene, where its `position` put it.

## Removing it when they leave

In the player's own script, every player object hears that a player left; the one they owned destroys itself:

```gdscript
class_name Player
extends SimulatedIdentity

var number := 0


func _ready() -> void:
	Simulated.on(Simulated.player_left, _on_player_left)


func _on_player_left(player: int) -> void:
	if owner_id == player:
		queue_free()
```

`queue_free()` destroys it at the end of the tick, on every machine. Another object is destroyed the same way through a
reference to it, as an entity you hold is. This machine's code (a HUD, a `_process`) doesn't destroy what the
match has: it sends a [command](commands.md) that does. For an explosion or a sound as it goes, hear its destroyed
event in a function connected with `Simulated.local(<signal>, fn)` in `_ready` ([Events](events.md)).

`other.queue_free()` destroys another simulated node. A `player_joined` or `player_left` handler runs once for each node
of its script, and changes that node's own state, as `queue_free()` here: one that `await`s and then changes its node
is refused (`PGD0054`, [Events](events.md#to-the-whole-match)).

## Owners

Every simulated object can have an owner, one of the match's players. Input read in an object's tick is its owner's
(see [Input](input.md)); an object with no owner reads the host's. Its owner is also who may send its owner-only
commands ([Commands](commands.md)).

A player is the same player on every machine: the one a join or a leave names, an object's owner, a command's sender.
The match's code keeps one in a field and compares two; it doesn't count with one or make one, since what the network
calls a player is this machine's. This machine's code may read a player's number, to show "Player 2" or pick a color.
Whether this machine's player owns an object, `is_owner`, is this machine's answer: read it in a `_process` and
plain code, and compare the owner with a player in the match's code.

```gdscript
class_name Round
extends SimulatedIdentity

var seeker: int                                          # the player who seeks
var has_seeker := false


func _ready() -> void:
	Simulated.on(Simulated.player_joined, _on_player_joined)


func _on_player_joined(player: int) -> void:
	if not has_seeker:
		seeker = player
		has_seeker = true
```

- `owner_id` is the player who owns it, the same on every machine. `is_owner` says whether this machine's player does:
  it is for views and `_process`.
- In the match's code, compare players (`owner_id`, a field that holds one) with `==` and `!=`. A player isn't a number
  to count with: for a seat or a color, keep a field of your own, `var slot: int`.
- In plain scripts `owner_id` is an `int`, and 0 means nobody.
- `give_ownership(player)` and `remove_ownership()` change the owner during the match, in the match's code.

A player takes or hands back an object by sending a command: see [Commands](commands.md).

## Finding objects, and other objects' fields

`Simulated.find_all(T)` gives every object of a class. A field of a simulated class's type names another object: read its
fields and call its methods through it, and test it first, as it may name nothing.

```gdscript
class_name Turret
extends SimulatedIdentity

var reach := 8.0


func _ready() -> void:
	Simulated.on(tick, _shoot)


func _shoot(_delta: float) -> void:
	var target: Target = null
	var best := reach
	for t: Target in Simulated.find_all(Target):
		var away := t.position.distance_to(position)
		if away >= best:
			continue
		best = away
		target = t
	if target != null:
		target.hurt(1)                                   # another node's function
```

This machine's code finds them too, to show them:

`Simulated.find_all(Target)` in a HUD's `_process`.

Walk it with a typed `for` (`for t: Target in Simulated.find_all(Target):`), in the match's code and in `_process`.
`size()` counts them and `is_empty()` says there are none. To keep some of them, put them in a typed array
(`var winners: Array[Target] = []`) inside the loop.

## Changing the parent

An object can be put under another, and taken out again. The parent changes at the end of the tick.

```gdscript
class_name Rider
extends SimulatedIdentity

@export var seat: Seat


func _ready() -> void:
	Simulated.on(spawned, _mount)


func _mount() -> void:
	if seat == null:
		return
	reparent(seat, false)                                # false: keep its place under the new parent
	position = Vector3.UP
```

Without `false`, it keeps its place in the world instead; set its place under the parent only with `false`, as the
other is worked out when the tick ends. Taking it out again is the same call with no parent (`null`).

`reparent(null)` takes it out from under the simulated node it is under: it goes to the top of the scene, or back under
the plain node it started under. `get_parent()`, `get_child_count()` and `get_child(i)` read the result.
Physics bodies can't be reparented.

## Teleporting

An object glides between ticks on screen. After moving one far away, call `Simulated.snap(self)`, and it appears there instead of
sliding across the level:

```gdscript
class_name Crate
extends SimulatedIdentity

var home := Vector3.ZERO


func _ready() -> void:
	Simulated.on(tick, _fall)


func _fall(_delta: float) -> void:
	if position.y > -10.0:
		return
	position = home
	Simulated.snap(self)
```

Call it in the same tick as the move: a respawn, a portal, wrapping round the screen's edge. Another object is snapped
through a reference to it.

`Simulated.snap(other)`, `other` another simulated node or a field that names one. Call it directly in a tick or node signal handler.
From a whole-match handler such as `Simulated.player_joined` or `Events.round_over`, emit a signal declared on
the node and snap in that signal's `Simulated.on` handler. Helpers cannot snap either.
