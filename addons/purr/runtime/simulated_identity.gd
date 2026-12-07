## A node the match simulates: a script that extends it (or SimulatedRigidBody3D, SimulatedAnimatableBody3D,
## SimulatedArea3D for a physics body) is lowered to the Purr language when the game is built. Its typed fields are the
## entity's state, and its simulated code (`_tick(delta)` once a tick, `_spawned()`, `_on_<signal>(...)` for the
## signals it declares, its helpers and @rpc commands) runs the same on every machine. The main scene's nodes that carry
## one are the match's entities as the scene places them; `scene.instantiate()` and `add_child` in simulated code spawn
## more. While the game runs, the PurrRunner sets each node's place and fields from the match every frame: Godot's own
## callbacks (_process, _ready) read them and show the game, and are this machine's code, never lowered.
## notes/godot/gdscript.md says what simulated code can write.
class_name SimulatedIdentity
extends Node3D

## The entity this node shows: {birth, lineage}, empty before the match has it
var entity: Dictionary = {}
## Whether the match still has the entity: a destroyed one's node is hidden, since a rollback can bring it back
var alive := false
## Whether this machine's player owns the entity (its multiplayer authority, in the match)
var mine := false

## The match made the entity, or destroyed it, as this machine ran the tick (this machine's code connects to them;
## Simulated.verified(destroyed) is the copy heard once the server confirmed it). A destroyed node is hidden or freed
## after `destroyed` is emitted.
signal spawned
signal destroyed
## This machine has the entity to show, or no longer: `shown` as it's made, and for one already in the match as this
## machine joins (which hears no `spawned` of it); `hidden` as it goes without being destroyed (a spawn a correction
## took back), where `destroyed` isn't heard. Set up what shows it here on `shown`, take it down on either.
signal shown
signal hidden
