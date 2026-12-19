<!-- Written by the framework's docs tool from its shared page visibility.md: edit that page and write it again, not this file. -->

# Hiding state from players

What a player's machine receives, a cheater can read. `Visibility` keeps an object, or one part of its data, from
being sent to the players who shouldn't have it: cards in a hand, a spy's intel, an enemy team's base. The server
leaves hidden state out before it sends anything, so it never reaches their machine.

First say who may see, with an `Audience`: everyone, nobody, one player, or a list of players. Then give it to what you
hide.

## One part of an object

```gdscript
class_name SpyAgent
extends SimulatedIdentity

var vault_code := 7331


func _ready() -> void:
	Simulated.on(spawned, _begin)


func _begin() -> void:
	Visibility.set_component(self, SpyAgent, Audience.only(owner_id))   # only the owner receives this script's data
```

The object itself is still seen by everyone: only that part is hidden. An `Audience` is `All`, `None`, `Only(player)`
or `From(players)`, and `Add`, `Remove` and `Contains` change and read one you made.

In GDScript they are `Audience.all`, `Audience.none`, `Audience.only(player)` and `Audience.from(players)`, with `add`,
`remove` and `contains`. `Visibility.reset_component(self, SpyAgent)` shows the script's data to everyone again.

## Whole objects, shared by a group

A group hides whole objects from everyone outside it. Many objects share one group, and changing who is in the group
changes it for all of them at once.

```gdscript
class_name Vault
extends SimulatedIdentity

@export var clue_scene: PackedScene
var clues: VisibilityGroup


func _ready() -> void:
	Simulated.on(spawned, _begin)
	Simulated.command(unlock).with_sender()
	Simulated.command(lock).with_sender()


func _begin() -> void:
	clues = Visibility.create_group(Audience.none)   # nobody sees the clues yet
	var clue := clue_scene.instantiate() as VaultClue
	clue.code = 7331
	Visibility.set_group(clue, clues)               # before add_child
	add_child(clue)


func unlock(sender: int) -> void:
	Visibility.update_group(clues, Audience.only(sender))


func lock(_sender: int) -> void:
	Visibility.update_group(clues, Audience.none)
```

Each clue hears it when this machine starts or stops receiving it, in a function connected with `Simulated.local(<signal>, fn)` in `_ready`:

```gdscript
class_name VaultClue
extends SimulatedIdentity

var code := 0


func _ready() -> void:
	Simulated.local(shown, _appear)                 # this machine starts receiving it
	Simulated.local(hidden, _vanish)                # ...and stops


func _appear() -> void:
	($Found as AudioStreamPlayer3D).play()


func _vanish() -> void:
	($Found as AudioStreamPlayer3D).stop()
```

A part of an object can use a group too, in place of an `Audience`. Destroying a group
(`Visibility.DestroyGroup(group)`) leaves what still uses it hidden, never shown to everyone.

`Visibility.destroy_group(group)` in GDScript.

## Changing who sees

Change who may see whenever the match needs, from any simulated code: a command, an event, a tick.

```gdscript
class_name Dossier
extends SimulatedIdentity

var code := 1234


func _ready() -> void:
	Simulated.on(spawned, _begin)
	Simulated.command(share).with_ownership()


func _begin() -> void:
	Visibility.set_component(self, Dossier, Audience.only(owner_id))


func share() -> void:
	Visibility.set_component(self, Dossier, Audience.all)   # everyone receives it from now on
```

## Audiences of several players

An audience of some players is made from a list of them. An audience is a value: one you keep grows and shrinks with
`Add` and `Remove`, and after changing it you hand it back to the group or the part it is for, and the change reaches
the players on the next tick.

A turn-based card table: each player's hand is theirs alone, the players who sat down see the table's cards, and a
player who folds shows their hand to everyone.

```gdscript
class_name Seat
extends SimulatedIdentity

var first := 0
var second := 0


func _ready() -> void:
	Simulated.on(spawned, _deal)
	Simulated.command(fold).with_ownership()


func _deal() -> void:
	first = randi_range(1, 52)
	second = randi_range(1, 52)
	Visibility.set_component(self, Seat, Audience.only(owner_id))   # the player in this seat alone


func fold() -> void:
	Visibility.set_component(self, Seat, Audience.all)              # everyone sees the folded hand
```

The table, which deals the turns and shows its cards to whoever sat down:

```gdscript
class_name Table
extends SimulatedIdentity

var seated: Array[int] = []
var turn := 0                                       # whose turn: an index into seated
var cards: VisibilityGroup


func _ready() -> void:
	Simulated.on(spawned, _open)
	Simulated.command(sit_down).with_sender()
	Simulated.command(end_turn).with_sender()


func _open() -> void:
	cards = Visibility.create_group(Audience.none)


func sit_down(sender: int) -> void:
	if seated.has(sender):
		return
	seated.append(sender)
	Visibility.update_group(cards, Audience.from(seated))   # the table's cards, for everyone seated


func end_turn(sender: int) -> void:
	if seated.is_empty() or seated[turn] != sender:
		return                                      # only the player whose turn it is
	turn = (turn + 1) % seated.size()
```

A kept audience does the same a player at a time: made from the list once, a player who stands up is taken out of it
with `Remove` and one who sits down put in with `Add`, and the audience is handed back to the group after each change.
A command that changes who sees what runs on the host alone, as every command does in a match that hides state
(below), so its sender can't learn more than the audience lets them.

## Hidden by line of sight

A node that is being spawned can be given its group before `add_child`, so nobody outside it ever receives it. Keep
the group in a field of the node, to change it later. Here each hider is its own player's alone as it spawns:

```gdscript
class_name HideArena
extends SimulatedIdentity

@export var hider_scene: PackedScene


func _ready() -> void:
	Simulated.on(Simulated.player_joined, _on_player_joined)


func _on_player_joined(player: int) -> void:
	var body := hider_scene.instantiate() as Hider
	body.give_ownership(player)
	body.group = Visibility.create_group(Audience.only(player))
	Visibility.set_group(body, body.group)
	add_child(body)
```

Each tick, a hider works out who can see it: its own player, and every seeker with nothing between them. Only those
receive it, so a seeker's machine has no position of a hider behind a wall to cheat with.

```gdscript
class_name Hider
extends SimulatedCharacterBody3D

var group: VisibilityGroup


func _ready() -> void:
	Simulated.on(tick, _sight)


func _sight(_delta: float) -> void:
	var seen_by := Audience.only(owner_id)
	var space := get_world_3d().direct_space_state
	for seeker: Seeker in Simulated.find_all(Seeker):
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(seeker.global_position, global_position))
		if not hit.is_empty() and hit.collider == self:
			seen_by.add(seeker.owner_id)
	Visibility.update_group(group, seen_by)
```

A seeker is a character of its own:

```gdscript
class_name Seeker
extends SimulatedCharacterBody3D
```

On a machine that can no longer see it, the hider is hidden, and it comes back when it's seen again: draw that with
`Simulated.local(hidden, ...)` and `Simulated.local(shown, ...)`.

## Predicting without a secret

A hidden component is absent on that client. Test for it before reading it. A missing reserve price doesn't
mean the reserve is zero. Keep the public auction clock running everywhere, calculate the sale where the
reserve exists, and announce the result on a [verified event](events.md).

Keep the presence check close to the work that needs the secret. For example, if only the hacker sees a laser
grid, skipping the whole tick when the grid is missing also skips the thief's public movement and timers.
Run those independently. Let the grid decide whether to raise the alarm and expose only the intended result.
Every public change that depends on a secret can cost a correction on a machine without it.

In the network status, **repairs** counts corrections applied to a player's projection. One repair can cover
several ticks. **Ticks run again** (`againTicks` or `again_ticks`) counts prediction work repeated after
corrections or wrong guesses. Both can grow with zero **world resends** (replacement worlds) and zero
**resyncs** (recovery from a full-world hash mismatch). If one role repeats far more ticks, look for public
work behind a check for a component that role lacks.

## Comparing hashes

Time travel hashes the world held on this machine at the shown tick. In a full-world match, compare the same
match and build after both peers have verified the chosen tick. Check that both actually show that tick.

With visibility, the server keeps private rules and each guest holds a projection. The network checks that
guest against the server's projection for that player. The host and guest can have different time travel
hashes even when everyone sees every object. Turning off hiding at runtime leaves the projection code in place.
Compare confirmed public results at the same tick and check each role's access separately. For a full-world
control, build both peers without visibility references.

## Good to know

- **The host sees everything.** A player who hosts runs the match on their machine, so it has every object (as does the
  editor's Play, playing alone). Test what is hidden with a second machine, and use a [dedicated server](network.md#dedicated-servers)
  where no player should hold the whole match. In a game where one side must not see the other (a seeker and
  hiders), the host shouldn't play on that side, or the match should run on a dedicated server, where no player is
  the host.
- **No host migration.** No player holds the whole world, so a game that hides state can't hand the match to another
  player when the host leaves ([When the host leaves](network.md#when-the-host-leaves)).
- **Commands run on the server alone** in a game that hides state. What the match shows a machine (its local events,
  its `View` lambdas) is sent to it from the server, for the objects it may see: a hidden object's events never reach a
  player who can't see it.
