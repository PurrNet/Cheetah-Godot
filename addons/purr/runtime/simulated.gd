## What simulated code and this machine's code ask of the match's nodes.
##   for enemy: Enemy in Simulated.find_all(Enemy):     every node of a simulated class (in simulated code: a query)
##   Simulated.command(arena, &"restart")                 an @rpc function of a simulated script, sent as a command:
##   Simulated.command(probe, &"add", [5, Vector3.UP])    run on every machine at one tick (this machine's code only),
##                                                        with its parameters' values in order
class_name Simulated
extends Object


## A player joined the match, or left it, as this machine ran the tick: Simulated.player_joined.connect(_welcome),
## `func _welcome(player: int)`. Simulated.verified(Simulated.player_joined) is the copy heard once the server
## confirmed the tick.
static var player_joined: Signal:
	get:
		return Signal(_World.hub(), &"player_joined")
static var player_left: Signal:
	get:
		return Signal(_World.hub(), &"player_left")


## The copy of a match event this machine hears once the server confirmed its tick, as `signal` itself is heard as
## this machine ran it (predicted, at once, and taken back on its own if the server's tick didn't have it):
##   damaged.connect(_flash)                                  a flash at once
##   Simulated.verified(damaged).connect(_add_to_score)       the score only once it is sure
## `signal` is a simulated node's signal, or Simulated.player_joined / player_left.
static func verified(sig: Signal) -> Signal:
	var owner := sig.get_object()
	if owner == null or sig.get_name() == &"":
		push_error("Purr: Simulated.verified takes a signal of a simulated node, `Simulated.verified(damaged)`, or Simulated.player_joined / player_left, and was given none.")
		return Signal()
	return Signal(_World.verified_of(owner, sig.get_name()), sig.get_name())


# What the runner emits events of the whole match on, and each object's verified copies of its signals
class _World:
	static var _hub: Hub

	# Made when first asked for: a class's static values aren't made in an order code can lean on
	static func hub() -> Hub:
		if _hub == null:
			_hub = Hub.new()
		return _hub

	class Hub:
		extends RefCounted
		signal player_joined(player: int)
		signal player_left(player: int)

	# The object, kept in its owner's meta so it goes with it, whose user signals are the owner's verified copies
	static func verified_of(owner: Object, sig: StringName) -> Object:
		var copies: Object = owner.get_meta(&"_purr_verified") if owner.has_meta(&"_purr_verified") else null
		if copies == null:
			copies = RefCounted.new()
			owner.set_meta(&"_purr_verified", copies)
		if not copies.has_user_signal(sig):
			var args := []
			for s in owner.get_signal_list():
				if s.name == sig:
					args = s.args
			copies.add_user_signal(sig, args)
		return copies

	# The verified copies of an owner's signals, null where none was asked for
	static func verified_if_any(owner: Object) -> Object:
		return owner.get_meta(&"_purr_verified") if owner.has_meta(&"_purr_verified") else null


## Every node of the match of a simulated class, as the runner shows them now
static func find_all(type: Script) -> Array:
	var out := []
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.current_scene:
		_find(tree.current_scene, type, out)
	return out


static func _find(node: Node, type: Script, out: Array) -> void:
	if node.get("alive") and _is_a(node.get_script() as Script, type):
		out.append(node)
	for child in node.get_children():
		_find(child, type, out)


# Whether a script is `type` or extends it (a Boss is found among the Enemies, as simulated code finds it)
static func _is_a(script: Script, type: Script) -> bool:
	while script:
		if script == type:
			return true
		script = script.get_base_script()
	return false


## Sends a node's @rpc function as the match's command, with its parameters' values in order:
## Simulated.command(probe, &"add", [5, Vector3.UP]). False, with the reason pushed as an error, where it can't be.
static func command(node: Node, method: StringName, values: Array = []) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var runner := tree.root.get_node_or_null("Purr") if tree else null
	if runner == null:
		push_error("Purr: Simulated.command needs the Purr autoload (the plugin adds it): turn the Purr plugin on in Project Settings > Plugins.")
		return false
	return runner.command(node, method, values)


## Lag-compensated 3D physics space rewound to the owning player's validated view time (Box3D.Physics.Rewind).
## Simulated code only: call in `_tick` or a simulated handler/helper (`var space := Simulated.rewind_3d()`).
## Returns null when `purr/max_rewind` is 0 or the timestamp is unavailable.
static func rewind_3d() -> PhysicsDirectSpaceState3D:
	push_error("Purr: Simulated.rewind_3d() is for simulated code (_tick or a simulated handler/helper), not this machine's code.")
	return null


## Lag-compensated 2D physics space rewound to the owning player's validated view time (Box2D.Physics.Rewind).
## Simulated code only: call in `_tick` or a simulated handler/helper (`var space := Simulated.rewind_2d()`).
## Returns null when `purr/max_rewind` is 0 or the timestamp is unavailable.
static func rewind_2d() -> PhysicsDirectSpaceState2D:
	push_error("Purr: Simulated.rewind_2d() is for simulated code (_tick or a simulated handler/helper), not this machine's code.")
	return null
