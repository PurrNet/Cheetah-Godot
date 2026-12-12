## What simulated code and this machine's code ask of the match's nodes.
##   Simulated.on(tick, _move)                            # simulated tick (chain .after(...) / .before(...))
##   Simulated.on(damaged, _hurt)                         # simulated event handler
##   Simulated.local(damaged, _flash)                     # this machine's handler (predicted)
##   Simulated.verified(damaged, _score)                  # this machine's handler (once server-confirmed)
##   Simulated.command(rename).with_ownership()           # simulated command (.with_sender() / .with_ownership())
##   Simulated.send_command(arena.rename, [3])            # send a command from this machine's code
##   Simulated.view(func(): ...)                          # run once on this machine after the tick
##   Simulated.view_verified(func(): ...)                 # ...once the server confirmed the tick
##   for enemy: Enemy in Simulated.find_all(Enemy):       # every node of a simulated class
class_name Simulated
extends Object


## Chainable ordering builder returned by `Simulated.on(...)` at runtime (read at build time; no-op at runtime).
class _Order:
	extends RefCounted

	func after(_target) -> _Order:
		return self

	func before(_target) -> _Order:
		return self


## Chainable command builder returned by `Simulated.command(...)` at runtime (read at build time; no-op at runtime).
class _Command:
	extends RefCounted

	func with_sender() -> _Command:
		return self

	func with_ownership() -> _Command:
		return self


static var _order := _Order.new()
static var _cmd := _Command.new()


## The match's tick signal for static `SimulatedSystem` scripts: connect in `static func _ready()` with
## `Simulated.on(Simulated.tick, fn)`.
static var tick: Signal:
	get:
		return Signal(_World.hub(), &"tick")
## A player joined the match, or left it: connect with `Simulated.on(Simulated.player_joined, _join)` in simulated
## code, or `Simulated.local(Simulated.player_joined, _welcome)` / `Simulated.verified(Simulated.player_joined, _welcome)`
## for this machine's code.
static var player_joined: Signal:
	get:
		return Signal(_World.hub(), &"player_joined")
static var player_left: Signal:
	get:
		return Signal(_World.hub(), &"player_left")


## At the top of _ready(), mark a float or vector field to ease prediction corrections in views.
static func position(_field: Variant) -> void:
	pass


## At the top of _ready(), mark a Quaternion or float angle in radians to turn along the shortest arc.
static func rotation(_field: Variant) -> void:
	pass


## Cuts view interpolation and correction smoothing for an entity (or one non-smoothed field) on this tick.
## Simulated code only: `Simulated.snap(self)`, `Simulated.snap(other)`, or `Simulated.snap(field)`.
static func snap(_target: Variant) -> void:
	push_error("Purr: Simulated.snap(...) is for simulated code, not this machine's code.")


## Declares a simulated handler that runs whenever a simulated field changes value (written at the top of `_ready`).
## Takes `()`, `(new_value)`, or `(old_value, new_value)`. No-op at runtime: the match runs it deterministically.
static func changed(_field: Variant, _fn: Callable) -> _Order:
	return _order


## Connects a function on this machine to a simulated field's change as this machine predicts the tick.
## Pass the field's name as a String: `Simulated.changed_local("heat", _on_heat_local)`.
static func changed_local(field_name: String, fn: Callable) -> void:
	_register_changed(field_name, fn, false)


## Connects a function on this machine to a simulated field's change once the server has confirmed its tick.
## Pass the field's name as a String: `Simulated.changed_verified("heat", _on_heat_verified)`.
static func changed_verified(field_name: String, fn: Callable) -> void:
	_register_changed(field_name, fn, true)


static func _register_changed(field_name: String, fn: Callable, want_verified: bool) -> void:
	var owner := fn.get_object()
	if field_name == "" or owner == null or not fn.is_valid():
		push_error("Purr: Simulated.changed_%s takes a field name string and a method: `Simulated.changed_%s(\"heat\", _on_heat)`." % [
			"verified" if want_verified else "local", "verified" if want_verified else "local"])
		return
	var handlers: Array = owner.get_meta(&"_purr_changed") if owner.has_meta(&"_purr_changed") else []
	for h in handlers:
		if h.field == field_name and h.fn == fn and h.verified == want_verified:
			return
	handlers.append({"field": field_name, "fn": fn, "verified": want_verified})
	owner.set_meta(&"_purr_changed", handlers)


## Declares a simulated handler for a match signal (written at the top of `_ready`).
## No-op at runtime: the compiled match runs the handler deterministically on every machine.
## Static systems can select an instance signal with `func(p: Probe): return p.poked`.
static func on(_sig: Variant, _fn: Callable) -> _Order:
	return _order


## Connects a function on this machine to a match signal as this machine predicts the tick.
static func local(source: Variant, fn: Callable) -> void:
	if source is Callable:
		return # Static selectors are bound by the runner.
	if not source is Signal:
		push_error("Purr: Pass a signal to Simulated.local, e.g. `Simulated.local(damaged, _flash)`.")
		return
	var sig: Signal = source
	if sig.get_object() == null or sig.get_name() == &"":
		push_error("Purr: Simulated.local takes a signal and a function: `Simulated.local(damaged, _flash)`.")
		return
	if not sig.is_connected(fn):
		sig.connect(fn)


## Connects a function on this machine to a match signal once the server has confirmed its tick.
static func verified(source: Variant, fn: Callable) -> void:
	if source is Callable:
		return # Static selectors are bound by the runner.
	if not source is Signal:
		push_error("Purr: Pass a signal to Simulated.verified, e.g. `Simulated.verified(damaged, _flash)`.")
		return
	var sig: Signal = source
	var owner := sig.get_object()
	if owner == null or sig.get_name() == &"":
		push_error("Purr: Simulated.verified takes a signal and a function: `Simulated.verified(damaged, _score)`.")
		return
	var copy := Signal(_World.verified_of(owner, sig.get_name()), sig.get_name())
	if not copy.is_connected(fn):
		copy.connect(fn)


## Declares a simulated command (written at the top of `_ready`), chained with `.with_sender()` or `.with_ownership()`.
## No-op at runtime: the compiled match runs the command when sent with `Simulated.send_command(node.fn, [args])`.
static func command(_fn: Callable) -> _Command:
	return _cmd


## Sends a simulated command on a node, with its payload values in order:
##   Simulated.send_command(arena.rename, [3])
##   Simulated.send_command(arena.restart)
static func send_command(fn: Callable, values: Array = []) -> bool:
	if not fn.is_valid() or not (fn.get_object() is Node):
		push_error("Purr: Simulated.send_command takes a node's command method: `Simulated.send_command(arena.rename, [3])`.")
		return false
	var tree := Engine.get_main_loop() as SceneTree
	var runner := tree.root.get_node_or_null("Purr") if tree else null
	if runner == null:
		push_error("Purr: Simulated.send_command needs the Purr autoload (the plugin adds it): turn the Purr plugin on in Project Settings > Plugins.")
		return false
	return runner.command(fn.get_object() as Node, fn.get_method(), values)


## Runs a view lambda once on this machine after the tick (simulated code only).
static func view(_fn: Callable) -> void:
	push_error("Purr: Simulated.view(func(): ...) is for simulated code, not this machine's code.")


## Runs a view lambda once on this machine after the server confirms the tick (simulated code only).
static func view_verified(_fn: Callable) -> void:
	push_error("Purr: Simulated.view_verified(func(): ...) is for simulated code, not this machine's code.")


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
		@warning_ignore("unused_signal")
		signal tick(delta: float)
		@warning_ignore("unused_signal")
		signal player_joined(player: int)
		@warning_ignore("unused_signal")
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


## Lag-compensated 3D physics space rewound to the owning player's validated view time (Box3D.Physics.Rewind).
## Simulated code only: call in a simulated tick, handler, or helper (`var space := Simulated.rewind_3d()`).
## Returns null when `purr/max_rewind` is 0 or the timestamp is unavailable.
static func rewind_3d() -> PhysicsDirectSpaceState3D:
	push_error("Purr: Simulated.rewind_3d() is for simulated code, not this machine's code.")
	return null


## Lag-compensated 2D physics space rewound to the owning player's validated view time (Box2D.Physics.Rewind).
## Simulated code only: call in a simulated tick, handler, or helper (`var space := Simulated.rewind_2d()`).
## Returns null when `purr/max_rewind` is 0 or the timestamp is unavailable.
static func rewind_2d() -> PhysicsDirectSpaceState2D:
	push_error("Purr: Simulated.rewind_2d() is for simulated code, not this machine's code.")
	return null
