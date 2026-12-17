## Connects match code and this machine's code to simulated nodes.
##   Simulated.on(tick, _move)                            # runs every tick (chain .after(...) / .before(...))
##   Simulated.on(damaged, _hurt)                         # handles a signal in the match
##   Simulated.local(damaged, _flash)                     # handles it on this machine, as predicted
##   Simulated.verified(damaged, _score)                  # handles it on this machine, once the server confirms it
##   Simulated.command(rename).with_ownership()           # declares a command (.with_sender() / .with_ownership())
##   Simulated.send_command(arena.rename, [3])            # sends a command from this machine
##   Simulated.view(func(): ...)                          # runs once on this machine after the tick
##   Simulated.view_verified(func(): ...)                 # runs once the server confirms the tick
##   for enemy: Enemy in Simulated.find_all(Enemy):       # every node of a simulated class
class_name Simulated
extends Object


## Orders a handler: the result of `Simulated.on(...)`.
class _Order:
	extends RefCounted

	func after(_target) -> _Order:
		return self

	func before(_target) -> _Order:
		return self


## Says who may send a command: the result of `Simulated.command(...)`.
class _Command:
	extends RefCounted

	func with_sender() -> _Command:
		return self

	func with_ownership() -> _Command:
		return self


static var _order := _Order.new()
static var _cmd := _Command.new()


## The tick signal for `SimulatedSystem` scripts. Connect it in `static func _ready()` with
## `Simulated.on(Simulated.tick, fn)`.
static var tick: Signal:
	get:
		return Signal(_World.hub(), &"tick")
## Emitted when a player joins or leaves. Connect them with `Simulated.on` in the match, or `Simulated.local` /
## `Simulated.verified` on this machine, e.g. `Simulated.on(Simulated.player_joined, _join)`.
static var player_joined: Signal:
	get:
		return Signal(_World.hub(), &"player_joined")
static var player_left: Signal:
	get:
		return Signal(_World.hub(), &"player_left")


## Smooths prediction corrections of a float or vector field in views. Call it at the top of `_ready()`.
static func position(_field: Variant) -> void:
	pass


## Smooths corrections of a Quaternion or an angle in radians along the shortest turn. Call it at the top of `_ready()`.
static func rotation(_field: Variant) -> void:
	pass


## Skips smoothing for an entity or a field on this tick, for example after a teleport. Simulated code only:
## `Simulated.snap(self)`, `Simulated.snap(other)` or `Simulated.snap(field)`.
static func snap(_target: Variant) -> void:
	push_error("Purr: Simulated.snap only works in simulated code.")


## Runs a function in the match when a simulated field changes. Call it at the top of `_ready()`.
## The function takes `()`, `(new_value)` or `(old_value, new_value)`.
static func changed(_field: Variant, _fn: Callable) -> _Order:
	return _order


## Runs a function on this machine when a simulated field changes, as predicted.
## Pass the field's name: `Simulated.changed_local("heat", _on_heat_local)`.
static func changed_local(field_name: String, fn: Callable) -> void:
	_register_changed(field_name, fn, false)


## Runs a function on this machine when a simulated field changes, once the server confirms it.
## Pass the field's name: `Simulated.changed_verified("heat", _on_heat_verified)`.
static func changed_verified(field_name: String, fn: Callable) -> void:
	_register_changed(field_name, fn, true)


static func _register_changed(field_name: String, fn: Callable, want_verified: bool) -> void:
	var owner := fn.get_object()
	if field_name == "" or owner == null or not fn.is_valid():
		push_error("Purr: Simulated.changed_%s needs a field name and a function: `Simulated.changed_%s(\"heat\", _on_heat)`." % [
			"verified" if want_verified else "local", "verified" if want_verified else "local"])
		return
	var handlers: Array = owner.get_meta(&"_purr_changed") if owner.has_meta(&"_purr_changed") else []
	for h in handlers:
		if h.field == field_name and h.fn == fn and h.verified == want_verified:
			return
	handlers.append({"field": field_name, "fn": fn, "verified": want_verified})
	owner.set_meta(&"_purr_changed", handlers)


## Runs a function in the match when a signal is emitted. Call it at the top of `_ready()`.
## Static systems select a node's signal with `func(p: Probe): return p.poked`.
static func on(_sig: Variant, _fn: Callable) -> _Order:
	if not _looked:
		_look()
	return _order


static var _looked := false


# Said once, by the first simulated script of a game whose plugin is off: nothing would run its code
static func _look() -> void:
	_looked = true
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and not Engine.is_editor_hint() and not tree.root.has_node(^"Purr"):
		push_error("Purr: this game's simulated scripts don't run, as the plugin is off. Turn on PurrNet Cheetah in Project > Project Settings > Plugins.")


## Runs a function on this machine when a match signal is emitted, as predicted.
static func local(source: Variant, fn: Callable) -> void:
	if source is Callable:
		return # Static selectors are bound by the runner.
	if not source is Signal:
		push_error("Purr: pass a signal to Simulated.local, e.g. `Simulated.local(damaged, _flash)`.")
		return
	var sig: Signal = source
	if sig.get_object() == null or sig.get_name() == &"":
		push_error("Purr: Simulated.local needs a signal and a function: `Simulated.local(damaged, _flash)`.")
		return
	if not sig.is_connected(fn):
		sig.connect(fn)


## Runs a function on this machine when a match signal is emitted, once the server confirms it.
static func verified(source: Variant, fn: Callable) -> void:
	if source is Callable:
		return # Static selectors are bound by the runner.
	if not source is Signal:
		push_error("Purr: pass a signal to Simulated.verified, e.g. `Simulated.verified(damaged, _flash)`.")
		return
	var sig: Signal = source
	var owner := sig.get_object()
	if owner == null or sig.get_name() == &"":
		push_error("Purr: Simulated.verified needs a signal and a function: `Simulated.verified(damaged, _score)`.")
		return
	var copy := Signal(_World.verified_of(owner, sig.get_name()), sig.get_name())
	if not copy.is_connected(fn):
		copy.connect(fn)


## Declares a command. Call it at the top of `_ready()` and add `.with_sender()` or `.with_ownership()`.
## Send it with `Simulated.send_command(node.fn, [args])`.
static func command(_fn: Callable) -> _Command:
	return _cmd


## Sends a command to a node, with its values in order:
##   Simulated.send_command(arena.rename, [3])
##   Simulated.send_command(arena.restart)
static func send_command(fn: Callable, values: Array = []) -> bool:
	if not fn.is_valid() or not (fn.get_object() is Node):
		push_error("Purr: Simulated.send_command needs a node's command method: `Simulated.send_command(arena.rename, [3])`.")
		return false
	var tree := Engine.get_main_loop() as SceneTree
	var runner := tree.root.get_node_or_null("Purr") if tree else null
	if runner == null:
		push_error("Purr: Simulated.send_command needs the Purr autoload. Turn the Cheetah plugin on in Project Settings > Plugins.")
		return false
	return runner.command(fn.get_object() as Node, fn.get_method(), values)


## Runs a lambda once on this machine after the tick. Simulated code only.
static func view(_fn: Callable) -> void:
	push_error("Purr: Simulated.view only works in simulated code.")


## Runs a lambda once on this machine after the server confirms the tick. Simulated code only.
static func view_verified(_fn: Callable) -> void:
	push_error("Purr: Simulated.view_verified only works in simulated code.")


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


## Every node of a simulated class in the match.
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


## The 3D physics world as the owning player saw it, for lag-compensated hits. Simulated code only:
## `var space := Simulated.rewind_3d()`. Returns null when `cheetah/max_rewind` is 0 or that time isn't kept.
static func rewind_3d() -> PhysicsDirectSpaceState3D:
	push_error("Purr: Simulated.rewind_3d only works in simulated code.")
	return null


## The 2D physics world as the owning player saw it, for lag-compensated hits. Simulated code only:
## `var space := Simulated.rewind_2d()`. Returns null when `cheetah/max_rewind` is 0 or that time isn't kept.
static func rewind_2d() -> PhysicsDirectSpaceState2D:
	push_error("Purr: Simulated.rewind_2d only works in simulated code.")
	return null
