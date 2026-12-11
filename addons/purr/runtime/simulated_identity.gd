## A node the match simulates: a script that extends it (or one of the simulated body bases) is lowered to the Purr
## language when the game is built. Its typed fields are the entity's state, and its simulated handlers and commands
## declared at the top of `_ready` (`Simulated.on(tick, _move)`, `Simulated.on(damaged, _hurt)`,
## `Simulated.command(fn).with_sender()` / `.with_ownership()`) run the same on every machine. While the game runs,
## PurrRunner sets each node's place and fields from the match every frame; `_process`, `Simulated.local`,
## `Simulated.verified`, and `Simulated.view` run on this machine. See addons/purr/docs/getting-started.md.
class_name SimulatedIdentity
extends Node3D

## The entity this node shows: {birth, lineage}, empty before the match has it
var entity: Dictionary = {}
## Whether the match still has the entity: a destroyed one's node is hidden, since a rollback can bring it back
var alive := false
## Whether this machine's player owns the entity (this machine's code only)
var is_owner := false
## The player ID that owns the entity, or 0 if unowned
var owner_id := 0

## Fired every simulation tick (connect in `_ready` with `Simulated.on(tick, _move)`)
@warning_ignore("unused_signal")
signal tick(delta: float)
## Fired as the entity is made in the match, before its first tick (connect with `Simulated.on(early_spawned, _setup)`)
@warning_ignore("unused_signal")
signal early_spawned
## The match made the entity, or destroyed it (`Simulated.on` in the match; `Simulated.local` / `Simulated.verified` on this machine)
@warning_ignore("unused_signal")
signal spawned
@warning_ignore("unused_signal")
signal destroyed
## This machine has the entity to show, or no longer (`Simulated.local` / `Simulated.verified` on this machine)
@warning_ignore("unused_signal")
signal shown
@warning_ignore("unused_signal")
signal hidden


## Gives ownership of this simulated node to `player` (simulated code only).
func give_ownership(_player: int) -> void:
	pass


## Removes ownership from this simulated node (simulated code only).
func remove_ownership() -> void:
	pass
