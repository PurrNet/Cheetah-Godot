## Lowers a game's simulated GDScript to the Purr language, as the Unity package's analyzer lowers C#: a script that
## extends one of the Simulated bases (SimulatedIdentity, SimulatedRigidBody3D, SimulatedAnimatableBody3D,
## SimulatedArea3D) is a component (its typed fields) and the code that runs in the match (`_tick`, `_spawned`, the
## handlers of its signals, its helpers and `@rpc` functions); the main scene's nodes that carry one, and its static
## bodies, are the match's entities as the scene places them. What it can't lower is an error at the script's own line
## that says what to write instead. notes/godot/gdscript.md says what's taken.
@tool
class_name PurrLower
extends RefCounted

## The Simulated bases, and the physics body each node of one is: "" none (a Transform), or Box3D's (Box2D's for the
## 2D ones: FLAT_BASES)
const BASES := {"SimulatedIdentity": "", "SimulatedRigidBody3D": "Dynamic", "SimulatedAnimatableBody3D": "Kinematic",
	"SimulatedArea3D": "Area", "SimulatedRigidBody2D": "Dynamic", "SimulatedAnimatableBody2D": "Kinematic",
	"SimulatedCharacterBody2D": "Character", "SimulatedArea2D": "Area"}
const FLAT_BASES := ["SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D"]
## What Box2D is told a meter is, in Godot's 2D units (pixels): its tolerances, sleep and speeds are a meter's, and a
## Godot game's bodies are tens of pixels (Provisional: notes/godot/physics2d.md)
const PIXELS_PER_METER := 100.0

## [{file, line, col, code, message}]: what's wrong, at the scripts' lines (1-based)
var errors: Array[Dictionary] = []
## The Purr written, and where each of its lines came from: lines[i] (1-based i - 1) = {file, line}
var text := ""
var lines: Array = []
## The main scene's nodes the entities stand for: [{path, class, parent (its index here, or -1), id (GodotSource.node)}]
var nodes: Array[Dictionary] = []
## The scenes code instantiates, by GodotScene.scene: [{path, class, parts}], `parts` the nodes under its root the
## runner shows, by GodotPart.node: [{path, class, parent (its index there, -1 for the root)}]
var scenes: Array[Dictionary] = []
## Whether the game has physics bodies: its purr.packages lists box3d
var physics := false
## Reads a PackedScene for the lowering: res:// path -> the node description PurrBuild makes of its root
## ({class, fields, position, rotation, scale, body}), or {} where it can't. The build sets it.
var scene_reader: Callable
## Godot's gravity, down, in meters a second squared (Project Settings > Physics > 3D)
var gravity := 9.8
## Godot's 2D gravity, in pixels a second squared, its way (Project Settings > Physics > 2D)
var gravity_2d := Vector2(0.0, 980.0)
## Whether the game's physics is 2D (Box2D's): its bodies are Godot's 2D ones. A game is one or the other.
var flat := false
## Whether a player takes the match over when its host leaves (Project Settings > Purr > Host Migration)
var host_migration := false
## Historical collider query window in seconds (Project Settings > Purr > Max Rewind; 0 disables history)
var max_rewind := 0.0
## The events autoloads, scripts that extend SimulatedEvents: [{path, text, autoload}], `autoload` the name Project
## Settings gives it ("" where it isn't one). Their signals are events of the whole match. The build sets it.
var events_scripts: Array = []

var _out: PackedStringArray = []
var _from: Array = []
var _file := ""
var _classes := {}       # name: {name, file, line, base, fields: {name: field}, signals: {name: signal}, funcs: [...]}
var _signals := {}       # name: {params, file, line}, and `world`: the events autoload's name, for one of the match's
var _autoloads := {}     # an events autoload's name: true
var _input_used := {}    # Godot action names the code reads: their functions are written once
var _vector_used := false
var _carries := false    # a body has a simulated node nested under it
var _parted := false     # a scene code instantiates has nodes under its root that the runner shows (GodotPart)
var _ids := {}           # the main scene's nodes' numbers (_node_id) given so far
var _listed: Array = []  # the main scene's nodes the match has: [{id, lines (its Spawn, where Godot_Refill may add it)}]
var _action_map := {}    # the InputMap as lower() was handed it: {name: {deadzone, events}}
var _helpers_used := {}  # Godot.<name> helpers the code calls
var _scene_index := {}   # res:// path: its index in scenes
var _scene_info: Array = []   # scenes' root descriptions, by index
var _spawned := {}       # class: {file, line, col} of the first instantiate() of it
var _needs := {}         # "<Class>.<func>": what a helper needs from its caller (PurrLowerCtx.Needs)
var _super_targets := {} # "<Class>.<func>": an ancestor's `_tick`... a child calls with `super`, written as a helper too
var _filters := {}       # "<layer>:<mask>:<area>" of each body: its bit in Box3D's categories, in the order met
var _layer_ops := []     # what code does to a body's layer or mask: {field, op ("set", "on", "off"), value, area}
var _calls := {}         # "<Class>.<helper>": Godot.Call_<Class>_<helper>, a helper called on another node (PurrLowerCtx._call_on)
var _class_masks := {}   # a 2D class: the collision mask of the first node of it the build met (move_and_slide's)
var _characters := {}    # a 2D character's class: its shape for move_and_slide, {kind, ...}, or {} where it has none to cast


## The physics package's namespace: Box2D for a 2D game, Box3D for a 3D one
func box() -> String:
	return "Box2D" if flat else "Box3D"


# ---------------------------------------------------------------------------
# The whole game

## `scripts`: [{path, text}]; `scene`: the main scene's nodes the match has (PurrBuild's descriptions: simulated
## nodes with their class, static bodies with none); `actions`: Godot's InputMap, {name: {deadzone, events}}
func lower(scripts: Array, scene: Array, actions: Dictionary, title: String) -> bool:
	_action_map = actions
	var parsed := []
	var declared_signals := {}
	var signal_re := RegEx.create_from_string("(?m)^signal\\s+(\\w+)")
	for s in scripts + events_scripts:
		for m in signal_re.search_all(s.text):
			declared_signals[m.get_string(1)] = true
	for s in scripts:
		_file = s.path
		var c := PurrGDParser.new().parse(s.text, s.path, declared_signals)
		for e in c.errors:
			errors.append(e)
		if c.errors.is_empty():
			parsed.append(c)
	# Parents before their children (`extends Enemy`, `extends "res://enemy.gd"`), whatever the files' order
	var by_file := {}
	for c in parsed:
		by_file[c.file] = c
	for c in parsed:
		if c.get("extends_path", "") != "" and by_file.has(c.extends_path):
			c.extends = by_file[c.extends_path].name
	var waiting := parsed.duplicate()
	var declared := true
	while declared:
		declared = false
		for c in waiting.duplicate():
			if BASES.has(c.extends) or _classes.has(c.extends):
				_file = c.file
				_declare(c)
				waiting.erase(c)
				declared = true
	for c in parsed:
		_file = c.file
		_declare_signals(c)
	_declare_world_signals(declared_signals)
	for n in scene:
		if n.get("body", {}).size() > 0:
			physics = true
	for name in _classes:
		if BASES[_classes[name].base] != "":
			physics = true
	_dimensions(scene)
	_emit("// Generated from the project's simulated GDScript by Purr's Godot addon. Do not edit: edit the scripts.", "", 0)
	_emit("settings { title = \"%s\"; tickRate = %d; maxPlayers = 4;%s%s }" % [_escape(title), Engine.physics_ticks_per_second if Engine.physics_ticks_per_second > 0 else 30,
		" hostMigration = true;" if host_migration else "",
		(" maxRewind = %s;" % _float(max_rewind)) if max_rewind > 0.0 else ""], "", 0)
	_emit("scene Main { }", "", 0)
	_emit("component GodotSource { int node; } // Which node of the main scene an entity stands for", "", 0)
	_emit("component GodotScene { int scene; } // Which scene an entity code instantiated stands for", "", 0)
	_signal_events()
	_plan_copies(parsed)
	# What each helper needs of its caller, worked out until nothing more is found (a helper calls helpers)
	for round in 4:
		for c in parsed:
			if _classes.has(c.name):
				_file = c.file
				_analyse_helpers(c)
	for c in parsed:
		if _classes.has(c.name):
			_file = c.file
			_class(c)
	for key in _super_targets:
		var info: Dictionary = _classes[key.get_slice(".", 0)]
		_file = info.file
		_helper(info, _super_targets[key])
	_file = ""
	_scene(scene)
	_scenes_code()
	if _carries:
		_emit("\n// A body a simulated node is nested under: its Transform, which the node's is under, where the step left it\n[After(Box3D.PhysicsStages.Step)]\nsystem Godot_FollowBody(Box3D.Body body, mut Transform transform)\n{\n    transform.localPosition = body.position;\n    transform.localRotation = body.rotation;\n}", "", 0)
	if _parted:
		_emit("component GodotPart { Entity root; int node; } // Which node under the root of a scene code instantiated an entity stands for (-1: none shown)", "", 0)
		_emit("\n// A scene's root destroyed: what was made under it goes with it (a body is placed in the world, under no parent)\nevent(Destroyed) Godot_PartsGo(with GodotScene, query (GodotPart part) parts)\n{\n    foreach (var p in parts)\n    {\n        if (p.part.root == this) p.entity.Destroy();\n    }\n}", "", 0)
	if _helpers_used.has("Layers"):
		_emit("component GodotLayers { long layer; long mask; } // A body's collision layer and mask as Godot's, which code reads or sets", "", 0)
	if _classes.values().any(func(c): return c.base == "SimulatedCharacterBody2D"):
		_character_code()
	_heard_taps()
	_godot_helpers()
	_actions(actions)
	text = _resolve_filters("\n".join(_out) + "\n")
	lines = _from
	# Said in the order they are in the scripts, as the panel lists them
	errors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.file != b.file:
			return a.file < b.file
		return a.line < b.line or (a.line == b.line and a.col < b.col))
	return errors.is_empty()


# Whether the game's physics is 2D or 3D: its scripts' bases and the main scene's bodies and joints. Both is said
# (PGD0091): Box2D's world and Box3D's are apart, and a 2D body can't meet a 3D one, as in Godot.
func _dimensions(scene: Array) -> void:
	var flat_at := ""
	var deep_at := ""
	for name in _classes:
		var base: String = _classes[name].base
		if base in FLAT_BASES:
			flat_at = flat_at if flat_at != "" else "%s (extends %s)" % [name, base]
		elif BASES[base] != "":
			deep_at = deep_at if deep_at != "" else "%s (extends %s)" % [name, base]
	for n in scene:
		var is_flat: bool = n.get("flat", false) or n.get("joint", {}).get("flat", false)
		var has_body: bool = not n.get("body", {}).is_empty() or n.has("joint")
		if not has_body:
			continue
		if is_flat:
			flat_at = flat_at if flat_at != "" else "the main scene's %s" % n.path
		else:
			deep_at = deep_at if deep_at != "" else "the main scene's %s" % n.path
	flat = flat_at != ""
	if flat:
		for n in scene:
			if n.get("flat", false) and n.get("class", "") != "" and not _class_masks.has(n["class"]):
				_class_masks[n["class"]] = n.get("body", {}).get("mask", 1)
	if flat_at != "" and deep_at != "":
		_file = ProjectSettings.get_setting("application/run/main_scene", "")
		_error(0, 0, "PGD0091", "the game has 2D physics (%s) and 3D physics (%s): the match's 2D bodies (Box2D's) and 3D bodies (Box3D's) never meet, as Godot's 2D and 3D worlds don't, so a game has one or the other. Make its bodies all 2D or all 3D." % [flat_at, deep_at])


func _error(line: int, col: int, code: String, message: String) -> void:
	var e := {"file": _file, "line": line, "col": col, "code": code, "message": message}
	if not errors.has(e):   # an ancestor's function copied for a child is lowered twice: each problem said once
		errors.append(e)


func _emit(s: String, file: String, line: int) -> void:
	for part in s.split("\n"):
		_out.append(part)
		_from.append({"file": file, "line": line})


static func _escape(s: String) -> String:
	return s.replace("\\", "\\\\").replace("\"", "\\\"")


# ---------------------------------------------------------------------------
# A simulated class: its component, its signals

const TYPES := {"int": "int", "float": "float", "bool": "bool", "Vector2": "float2", "Vector3": "float3",
	"Vector2i": "int2", "Vector3i": "int3", "Quaternion": "quaternion", "Color": "Color"}
## A field or parameter of these types holds another node of the match: an Entity
const NODE_TYPES := ["Node", "Node3D", "SimulatedIdentity", "SimulatedRigidBody3D", "SimulatedAnimatableBody3D",
	"SimulatedArea3D", "PhysicsBody3D", "RigidBody3D", "CollisionObject3D", "Area3D", "StaticBody3D", "AnimatableBody3D",
	"Node2D", "SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D",
	"PhysicsBody2D", "RigidBody2D", "CollisionObject2D", "Area2D", "StaticBody2D", "AnimatableBody2D", "CharacterBody2D"]


func _declare(c: Dictionary) -> void:
	var parent := ""
	var base: String = c.extends
	if not BASES.has(base):
		if not _classes.has(base):
			return
		# A simulated script's child: its entity has every component of its chain, each with its class's own fields
		parent = base
		base = _classes[parent].base
	var chain: Array = (_classes[parent].chain if parent != "" else []) + [c.name]
	# A field named with `_` is this machine's, as a function is: never in the match, never read by the lowering
	var fields := {}
	var local_fields := {}
	for f in c.fields:
		if f.name.begins_with("_"):
			local_fields[f.name] = f
		else:
			fields[f.name] = f
	var signals := {}
	for s in c.signals:
		signals[s.name] = s
	var consts := {}
	for k in c.consts:
		consts[k.name] = k
	_classes[c.name] = {"name": c.name, "file": c.file, "line": c.line, "base": base, "fields": fields,
		"local_fields": local_fields, "signals": signals, "funcs": c.funcs, "consts": consts, "parent": parent,
		"chain": chain, "overridden": {}, "copies": {}}
	# What it writes again of its ancestors': their function runs for every entity of theirs but this class's
	for f in c.funcs:
		f["cls"] = c.name
		if f.read:
			_overrides(chain, f.name)
	# `var cap := TOP_SPEED * 2`: a field (or const) of the type its first value works out to. A problem in the value
	# is said where the component is written
	for f in c.consts + c.fields:
		if f.type == "" and f.value != null and (f.get("inferred", false) or f in c.consts):
			var quiet := errors.size()
			var ctx := PurrLowerCtx.new(self, {}, "const")
			ctx.const_class = c.name
			var t: String = ctx.expr(f.value)[1]
			errors.resize(quiet)
			if TYPES.has(t):
				f.type = t


# The last class of `chain` has its own `name` (written, or copied): each ancestor's that has one runs without it
func _overrides(chain: Array, name: String) -> void:
	var cls: String = chain[chain.size() - 1]
	for a in chain.slice(0, chain.size() - 1):
		for g in _classes[a].funcs:
			if g.name == name and g.read:
				var by: Array = _classes[a].overridden.get(name, [])
				if not by.has(cls):
					by.append(cls)
				_classes[a].overridden[name] = by


# A helper a child writes again (`heal`): each function of an ancestor's that reaches it, through its helpers, is
# copied as the child's (Enemy's `_tick` as `Minion_Tick`, `mend` as `Minion_mend`), lowered with the child's chain,
# where `heal` is the child's; the ancestor's own runs `without` the child. Provisional: a copy a class, chosen as
# the build lowers, costs nothing at run time where a check of the entity's class in each call would
func _plan_copies(parsed: Array) -> void:
	# The helpers each function calls, by name
	var calls := {}
	for c in parsed:
		if not _classes.has(c.name):
			continue
		for f in c.funcs:
			if not f.read:
				continue
			var quiet := errors.size()
			var ctx := _new_ctx(_classes[c.name], f, "helper")
			ctx.planning = true
			ctx.run(f.body)
			errors.resize(quiet)
			calls["%s.%s" % [c.name, f.name]] = ctx.called
	for c in parsed:
		if not _classes.has(c.name) or _classes[c.name].chain.size() < 2:
			continue
		var info: Dictionary = _classes[c.name]
		var chain: Array = info.chain
		var changed := true
		while changed:
			changed = false
			for i in chain.size() - 1:
				for f in _classes[chain[i]].funcs:
					if not f.read or info.copies.has(f.name) or _nearest(chain, f.name).get("cls", "") != chain[i]:
						continue
					for h in calls.get("%s.%s" % [chain[i], f.name], {}):
						if not _own_after(chain, i, h) and not info.copies.has(h):
							continue
						if f.get("rpc", false):
							var w: Dictionary = _nearest(chain, h)
							if w.cls == c.name:
								_file = c.file
								_error(w.line, 1, "PGD0080", "`%s` is %s's too, and %s's command `%s` calls it, which isn't copied for %s: give this one its own name, or call it from a `_tick` or a handler." % [h, chain[i], chain[i], f.name, c.name])
							break
						info.copies[f.name] = f
						_overrides(chain, f.name)
						changed = true
						break
	_file = ""


# The function `name` a node of `chain`'s last class runs: the nearest class's that writes it
func _nearest(chain: Array, name: String) -> Dictionary:
	for i in range(chain.size() - 1, -1, -1):
		for g in _classes[chain[i]].funcs:
			if g.name == name and g.read:
				return g
	return {}


# Whether a class of `chain` after the i-th writes `name`
func _own_after(chain: Array, i: int, name: String) -> bool:
	for j in range(i + 1, chain.size()):
		for g in _classes[chain[j]].funcs:
			if g.name == name and g.read:
				return true
	return false


## The class of `cls`'s chain (itself or an ancestor) whose `what` ("fields", "signals", "consts") has `name`; "" for none
func declaring(cls: String, what: String, name: String) -> String:
	if not _classes.has(cls):
		return ""
	var chain: Array = _classes[cls].chain
	for i in range(chain.size() - 1, -1, -1):
		if _classes[chain[i]][what].has(name):
			return chain[i]
	return ""


func _declare_signals(c: Dictionary) -> void:
	if not _classes.has(c.name):
		return
	for s in c.signals:
		var params := []
		for p in s.params:
			var t := _purr_type(p.type)
			if t == "":
				_error(p.line, p.col, "PGD0050", "signal `%s`'s `%s` needs a type the match has (int, float, bool, Vector3, Quaternion, a simulated class or Node3D for another node): `%s: int`." % [s.name, p.name, p.name])
				continue
			params.append({"name": p.name, "type": p.type, "purr": t})
		if _signals.has(s.name):
			var was: Dictionary = _signals[s.name]
			if _signature(was.params) != _signature(params):
				_error(s.line, s.col, "PGD0051", "signal `%s` is declared in %s with other parameters (%s): a signal of one name is one event of the match, so every script that declares it gives it the same parameters." % [s.name, was.file, _signature(was.params)])
			continue
		_signals[s.name] = {"params": params, "file": c.file, "line": s.line}


# The events autoloads' signals (scripts that extend SimulatedEvents): events of the whole match, sent with
# `Events.round_over.emit(3)` and handled by every node of a class that has `_on_round_over`. The rest of such a
# script is this machine's, as any autoload's, and isn't read.
func _declare_world_signals(declared: Dictionary) -> void:
	for s in events_scripts:
		_file = s.path
		if s.get("autoload", "") == "":
			_error(1, 1, "PGD0082", "%s extends SimulatedEvents and isn't an autoload: add it in Project Settings > Globals > Autoload, and simulated code reaches its signals by that name (`Events.round_over.emit(3)`)." % s.path.get_file())
			continue
		_autoloads[s.autoload] = true
		var c := PurrGDParser.new().parse(s.text, s.path, declared)
		for sig in c.signals:
			if _signals.has(sig.name):
				_error(sig.line, sig.col, "PGD0082", "signal `%s` is declared in %s too: an events autoload's signal is the whole match's and a node's is its entity's, so one of them takes another name." % [sig.name, _signals[sig.name].file])
				continue
			var params := []
			for p in sig.params:
				var t := _purr_type(p.type)
				if t == "":
					_error(p.line, p.col, "PGD0050", "signal `%s`'s `%s` needs a type the match has (int, float, bool, Vector3, Quaternion, a simulated class or Node3D for another node): `%s: int`." % [sig.name, p.name, p.name])
					continue
				params.append({"name": p.name, "type": p.type, "purr": t})
			_signals[sig.name] = {"params": params, "file": s.path, "line": sig.line, "world": s.autoload}


static func _signature(params: Array) -> String:
	var parts := PackedStringArray()
	for p in params:
		parts.append("%s: %s" % [p.name, p.purr])
	return ", ".join(parts)


## The Purr type of a GDScript type a field, a parameter or a signal's value has ("" for none the match holds)
func _purr_type(t: String) -> String:
	if TYPES.has(t):
		return TYPES[t]
	if t == "PackedScene":
		return "int"
	if t in NODE_TYPES or _classes.has(t):
		return "Entity"
	return ""


## The lowering's own type of a GDScript type: TYPES' names, "Entity:<Class>" or "Entity", "PackedScene"
func _ctx_type(t: String) -> String:
	if TYPES.has(t) or t == "PackedScene":
		return t
	if _classes.has(t):
		return "Entity:" + t
	if t in NODE_TYPES:
		return "Entity"
	return ""


func _signal_events() -> void:
	if _signals.is_empty():
		return
	_emit("\n// The scripts' signals: a signal emitted on a node is an event the match sends to its entity, an events autoload's\n// to the whole match\nnamespace Godot.Signals\n{", "", 0)
	for name in _signals:
		var s: Dictionary = _signals[name]
		var fields := PackedStringArray()
		for p in s.params:
			fields.append("%s %s;" % [p.purr, p.name])
		_emit("    event %s { %s }" % [name, " ".join(fields)], s.file, s.line)
	_emit("}", "", 0)


func _class(c: Dictionary) -> void:
	var info: Dictionary = _classes[c.name]
	var body := PackedStringArray()
	var from := []
	for f in c.fields:
		if f.name.begins_with("_"):
			continue
		var t := _purr_type(f.type)
		if t == "":
			if f.type == "":
				_error(f.line, f.col, "PGD0003", "`%s` has no type, and the match's state is typed: write `var %s: float = ...` (or int, bool, Vector3, Quaternion), or `var %s := <value>`." % [f.name, f.name, f.name])
			elif f.type == "String":
				_error(f.line, f.col, "PGD0004", "`%s` is a String, which a simulated field can't be yet: keep text in a node's own script (it is this machine's), or use an int." % f.name)
			else:
				_error(f.line, f.col, "PGD0005", "`%s` is a %s, which the match can't hold: a simulated field is an int, float, bool, Vector2, Vector3, Vector2i, Vector3i, Quaternion, Color, PackedScene, or another simulated node (a simulated class, Node3D)." % [f.name, f.type])
			continue
		var line := "    %s %s" % [t, f.name]
		if f.value != null:
			var v := _expr_const(f.value, f.type, c.name)
			if v != "":
				line += " = " + v
		elif f.type == "PackedScene":
			line += " = -1"
		body.append(line + ";")
		from.append(f.line)
	if not c.consts.is_empty():
		_emit("", c.file, c.line)
		_consts(c)
	_emit("\ncomponent %s\n{" % c.name, c.file, c.line)
	for i in body.size():
		_emit(body[i], c.file, from[i])
	_emit("}", c.file, c.line)
	for f in c.funcs + info.copies.values():
		if f.read:
			_function(info, f)


# One function of a class (or one of an ancestor's, copied as this class's): a system, handler, command or helper
func _function(info: Dictionary, f: Dictionary) -> void:
	var file := _file
	_file = _classes[f.cls].file if _classes.has(f.get("cls", "")) else _file
	if f.get("rpc", false):
		_command(info, f)
	elif f.name == "_tick":
		_tick(info, f)
	elif f.name == "_spawned":
		_handler(info, f, "EarlySpawned", "", [])
	elif f.name == "_player_joined" or f.name == "_player_left":
		_global(info, f, "PlayerJoined" if f.name == "_player_joined" else "PlayerLeft", [{"name": "player", "type": "PlayerID"}])
	elif f.name.begins_with("_on_") and _signals.get(f.name.substr(4), {}).has("world"):
		var params := []
		for p in _signals[f.name.substr(4)].params:
			params.append({"name": p.name, "type": _ctx_type(p.type)})
		_global(info, f, "Godot.Signals." + f.name.substr(4), params)
	elif f.name.begins_with("_on_"):
		var sig: String = f.name.substr(4)
		if sig == "body_entered" or sig == "body_exited":
			if BASES[info.base] == "":
				_error(f.line, 1, "PGD0052", "`%s` is a physics body's signal, and %s extends SimulatedIdentity: extend SimulatedArea3D, SimulatedRigidBody3D or SimulatedAnimatableBody3D (SimulatedArea2D, SimulatedRigidBody2D, SimulatedAnimatableBody2D or SimulatedCharacterBody2D in 2D) to be touched." % [f.name, info.name])
			else:
				_handler(info, f, box() + (".Touched" if sig == "body_entered" else ".Parted"), "t", ["other"])
		elif _signals.has(sig):
			var names := []
			for p in _signals[sig].params:
				names.append(p.name)
			_handler(info, f, "Godot.Signals." + sig, "e", names)
	elif not f.name.begins_with("_"):
		_helper(info, f)
	_file = file


# A field's first value: a literal or a constructor of literals, or preload() of a scene
func _expr_const(e: Dictionary, type: String, cls := "") -> String:
	var ctx := PurrLowerCtx.new(self, {}, "const")
	ctx.const_class = cls
	var r := ctx.expr(e)
	return r[0] if r[1] != "" else ""


# A script's `const NAME := value`: a constant of the game, `<Class>_<NAME>`, named in the class's code as NAME and
# elsewhere as `<Class>.NAME`
func _consts(c: Dictionary) -> void:
	for k in c.consts:
		var t: String = k.type   # inferred in _declare where it wasn't written
		if not TYPES.has(t):
			_error(k.line, k.col, "PGD0031", "`%s` needs a type the match has: `const %s: float = ...` (int, float, bool, Vector2, Vector3, Vector2i, Vector3i, Quaternion, Color)." % [k.name, k.name])
			continue
		var v := _expr_const(k.value, t, c.name)
		if v == "":
			continue
		_emit("const %s %s_%s = %s;" % [TYPES[t], c.name, k.name, v], c.file, k.line)


# ---------------------------------------------------------------------------
# The simulation's functions of a class

## The parameters for what `n` needs, of a system, an event or (`helper`) a function
func _params(info: Dictionary, n: PurrLowerCtx.Needs, ctx_kind: String) -> Array:
	var name: String = info.name
	var comp := _comp_name(name)
	var out := []
	if n.comp == 2:
		out.append("mut %s %s" % [name, comp])
	elif n.comp == 1:
		out.append("%s %s" % [name, comp])
	elif ctx_kind != "helper":
		out.append("with " + name)
	for p in n.parents:
		out.append("%s%s %s" % ["mut " if n.parents[p] == 2 else "", p, _comp_name(p)])
	if n.xf > 0:
		var xf := "%s.Body body" % box() if BASES[info.base] != "" else "Transform transform"
		out.append(("mut " if n.xf == 2 else "") + xf)
	if n.character > 0:
		out.append(("mut " if n.character == 2 else "") + "GodotCharacter2D character")
	if n.time:
		out.append("Time time")
	if n.devices:
		out.append("Devices devices")
	if n.world > 0:
		out.append(("mut " if n.world == 2 else "") + "World world")
	if n.physics:
		out.append("%s.Physics physics" % box())
	if n.view_time:
		out.append("ViewTime viewTime")
	if n.layers == 2:
		out.append("mut GodotLayers layers")
		out.append("mut %s.CollisionFilter filter" % box())
	elif n.layers == 1:
		out.append("GodotLayers layers")
	for q in n.queries:
		out.append("query (%s) every%s" % [("%s %s" % [q, _comp_name(q)]) if n.queries[q] else "with " + q, q])
	if ctx_kind == "helper" and n.me:
		out.append("Entity me")
	return out


## The arguments a call of a helper hands it, in its parameters' order
func _args(info: Dictionary, n: PurrLowerCtx.Needs, me: String) -> Array:
	var out := []
	if n.comp > 0:
		out.append(_comp_name(info.name))
	for p in n.parents:
		out.append(_comp_name(p))
	if n.xf > 0:
		out.append("body" if BASES[info.base] != "" else "transform")
	if n.character > 0:
		out.append("character")
	if n.time:
		out.append("time")
	if n.devices:
		out.append("devices")
	if n.world > 0:
		out.append("world")
	if n.physics:
		out.append("physics")
	if n.view_time:
		out.append("viewTime")
	if n.layers > 0:
		out.append("layers")
	if n.layers == 2:
		out.append("filter")
	for q in n.queries:
		out.append("every" + q)
	if n.me:
		out.append(me)
	return out


static func _comp_name(cls: String) -> String:
	return cls.substr(0, 1).to_lower() + cls.substr(1)


func _new_ctx(info: Dictionary, f: Dictionary, kind: String) -> PurrLowerCtx:
	var ctx := PurrLowerCtx.new(self, info, kind)
	ctx.fname = f.name
	ctx.fclass = f.get("cls", info.get("name", ""))
	ctx.assigned = _assigned(f.body)
	for p in f.params:
		var t := _ctx_type(p.type)
		ctx.locals[p.name] = t if t != "" else p.type
	return ctx


# The names assigned anywhere in a body: a local of one is `mut`
static func _assigned(stmts: Array) -> Dictionary:
	var out := {}
	for s in stmts:
		match s.k:
			"assign":
				var t: Dictionary = s.target
				while t.k == "attr" or t.k == "index":
					t = t.obj
				if t.k == "name":
					out[t.id] = true
			"if":
				for b in s.branches:
					out.merge(_assigned(b[1]))
				if s.else_body != null:
					out.merge(_assigned(s.else_body))
			"while", "for":
				out.merge(_assigned(s.body))
	return out


func _emit_body(ctx: PurrLowerCtx, f: Dictionary, file: String, head: String, pre: Array) -> void:
	file = _file if _file != "" else file   # an ancestor's file, for its function copied as a child's
	_emit(head + "\n{", file, f.line)
	for p in pre:
		_emit("    " + p, file, f.line)
	for l in ctx.code:
		_emit(l.text, file, l.line)
	_emit("}", file, f.line)


# func _tick(delta: float): a system, once a tick for each entity of the class
func _tick(info: Dictionary, f: Dictionary) -> void:
	if f.params.size() != 1 or (f.params[0].type != "float" and f.params[0].type != ""):
		_error(f.line, 1, "PGD0007", "`_tick` takes the tick's length: write `func _tick(delta: float) -> void:`.")
		return
	var ctx := _new_ctx(info, f, "system")
	ctx.locals[f.params[0].name] = "float"
	ctx.delta_name = f.params[0].name
	ctx.run(f.body)
	var pre := []
	if ctx.delta_used:
		ctx.needs.time = true
		pre.append("float %s = time.dt;" % f.params[0].name)
	var before := "[Before(%s.PhysicsStages.Step)]\n" % box() if physics else ""
	_emit_body(ctx, f, info.file, "\n%ssystem %s_Tick(%s)" % [before, info.name, ", ".join(_params(info, ctx.needs, "system") + _withouts(info, f.name))], pre)


# `without Boss` for each class that writes this function of `info`'s again (`extends Enemy`, its own `_tick`)
static func _withouts(info: Dictionary, name: String) -> Array:
	var out := []
	for x in info.get("overridden", {}).get(name, []):
		out.append("without " + x)
	return out


# A handler of an event sent to the entity: `_spawned`, `_on_<signal>(...)`, `_on_body_entered(body)`
func _handler(info: Dictionary, f: Dictionary, event: String, var_name: String, fields: Array) -> void:
	var ctx := _new_ctx(info, f, "event")
	if f.params.size() != fields.size():
		_error(f.line, 1, "PGD0053", "`%s` takes %d parameter%s, as its signal has: %s." % [f.name, fields.size(), "" if fields.size() == 1 else "s", ", ".join(fields) if not fields.is_empty() else "none"])
		return
	for i in fields.size():
		var p: Dictionary = f.params[i]
		var t := ctx.locals.get(p.name, "")
		if event.begins_with("Box3D.") or event.begins_with("Box2D."):
			t = "Entity"
		elif t == "" or t == p.type:
			var sp: Dictionary = _signals[f.name.substr(4)].params[i]
			t = _ctx_type(sp.type)
		ctx.locals[p.name] = t
		ctx.renamed[p.name] = "%s.%s" % [var_name, fields[i]]
	ctx.run(f.body)
	var head := "event(%s%s)" % [event, (" " + var_name) if var_name != "" else ""]
	_emit_body(ctx, f, info.file, "\n%s %s_%s(%s)" % [head, info.name, f.name, ", ".join(_params(info, ctx.needs, "event") + _withouts(info, f.name))], [])


# A handler of an event the whole match hears (PlayerJoined, PlayerLeft, an events autoload's signal): once for each
# entity of the class. `params`: the event's fields in order, [{name, type}], the handler's parameters standing for them
func _global(info: Dictionary, f: Dictionary, event: String, params_of: Array) -> void:
	if f.params.size() != params_of.size():
		if event.begins_with("Godot.Signals."):
			var sig: String = event.substr(14)
			_error(f.line, 1, "PGD0053", "`%s` takes %d parameter%s, as its signal has: %s." % [f.name, params_of.size(), "" if params_of.size() == 1 else "s", _signature(_signals[sig].params)])
		else:
			_error(f.line, 1, "PGD0053", "`%s` takes the player: write `func %s(player: int) -> void:`." % [f.name, f.name])
		return
	var ctx := _new_ctx(info, f, "helper")
	for i in params_of.size():
		ctx.locals[f.params[i].name] = params_of[i].type
		ctx.renamed[f.params[i].name] = "e." + params_of[i].name
	ctx.run(f.body)
	var n: PurrLowerCtx.Needs = ctx.needs
	if n.xf > 0 or n.character > 0 or (n.comp == 2 and n.world > 0):
		_error(f.line, 1, "PGD0054", "`%s` reads this node's place, or changes its fields while it reaches other nodes, which a handler of the whole match's event isn't lowered for yet: send the node a signal from here, and do it in that signal's handler." % f.name)
		return
	if not n.parents.is_empty():
		_error(f.line, 1, "PGD0054", "`%s` reads a field %s declares, which a handler of the whole match's event isn't lowered for yet: send the node a signal from here, and do it in that signal's handler." % [f.name, n.parents.keys()[0]])
		return
	var each := "%s_%s_Each" % [info.name, f.name]
	var params := ["%s e" % event]
	params.append_array(_params(info, n, "helper"))
	_emit_body(ctx, f, info.file, "\nvoid %s(%s)" % [each, ", ".join(params)], [])
	var outer := PurrLowerCtx.Needs.new()
	outer.merge(n)
	outer.comp = 0
	outer.me = false
	var args := ["e"]
	if n.comp == 2:
		# Each entity's component through the World, edited where the Each runs
		args.append(_comp_name(info.name))
		args.append_array(_args(info, outer, ""))
		if n.me:
			args.append("each.entity")
		outer.world = 2
		var p := ["query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
		p.append_array(_params(info, outer, "helper"))
		_emit("event(%s e) %s_%s(%s)\n{\n    foreach (var each in every)\n        world.Edit<%s>(each.entity, %s) { %s(%s); }\n}" % [
			event, info.name, f.name, ", ".join(p), info.name, _comp_name(info.name), each, ", ".join(args)], info.file, f.line)
		return
	if n.comp == 1:
		args.append("each.%s" % _comp_name(info.name))
	args.append_array(_args(info, outer, ""))
	if n.me:
		args.append("each.entity")
	var p := ["query (%s) every" % ", ".join([("%s %s" % [info.name, _comp_name(info.name)]) if n.comp == 1 else "with " + info.name] + _withouts(info, f.name))]
	p.append_array(_params(info, outer, "helper"))
	_emit("event(%s e) %s_%s(%s)\n{\n    foreach (var each in every) %s(%s);\n}" % [
		event, info.name, f.name, ", ".join(p), each, ", ".join(args)], info.file, f.line)


# @rpc func: a command, sent by a machine to the entity and run on every machine at one tick
# with what the sender passed as the command's values
func _command(info: Dictionary, f: Dictionary) -> void:
	var values := []
	for p in f.params:
		var t := _purr_type(p.type) if p.type != "" else ""
		if t == "" or p.type == "PackedScene":
			_error(p.get("line", f.line), p.get("col", 1), "PGD0055", "command `%s`'s parameter `%s` needs a type the match has, which the sender's value is sent as: `%s: float` (int, float, bool, Vector2, Vector3, Vector2i, Vector3i, Quaternion, Color, a simulated class)." % [f.name, p.name, p.name])
			return
		values.append("%s %s" % [t, p.name])
	var ctx := _new_ctx(info, f, "command")
	ctx.run(f.body)
	_emit_body(ctx, f, info.file, "\ncommand(%s) %s_%s(%s)" % [", ".join(values), info.name, f.name, ", ".join(["PlayerID sender"] + _params(info, ctx.needs, "command") + _withouts(info, f.name))], [])


# A helper (a function whose name doesn't start with `_`): a Purr function, handed what it needs by its callers
func _analyse_helpers(c: Dictionary) -> void:
	var info: Dictionary = _classes[c.name]
	for f in c.funcs + info.copies.values():
		if not f.read or f.name.begins_with("_") or f.get("rpc", false):
			continue
		var quiet := errors.size()
		var ctx := _new_ctx(info, f, "helper")
		ctx.run(f.body)
		errors.resize(quiet)   # said when the helper is written
		var key: String = "%s.%s" % [c.name, f.name]
		if not _needs.has(key):
			_needs[key] = PurrLowerCtx.Needs.new()
		_needs[key].merge(ctx.needs)


# An ancestor's `_tick`, `_on_hurt`... that a child calls with `super`: also written as a helper of that class
# (`Enemy__tick`), worked out what it needs the first time it is called
func _want_super(cls: String, f: Dictionary) -> void:
	var key: String = "%s.%s" % [cls, f.name]
	if _super_targets.has(key):
		return
	_super_targets[key] = f
	var quiet := errors.size()
	var ctx := _new_ctx(_classes[cls], f, "helper")
	ctx.run(f.body)
	errors.resize(quiet)
	_needs[key] = ctx.needs


func _helper(info: Dictionary, f: Dictionary) -> void:
	var ctx := _new_ctx(info, f, "helper")
	ctx.run(f.body)
	var params := []
	for p in f.params:
		var t := _purr_type(p.type) if p.type != "" else ""
		if t == "":
			_error(p.get("line", f.line), p.get("col", 1), "PGD0056", "`%s`'s parameter `%s` needs a type the match has: `%s: float` (int, float, bool, Vector3, Quaternion, a simulated class)." % [f.name, p.name, p.name])
			return
		params.append("%s %s" % [t, p.name])
	var n: PurrLowerCtx.Needs = _needs.get("%s.%s" % [info.name, f.name], ctx.needs)
	params.append_array(_params(info, n, "helper"))
	var ret := "void"
	if f.ret != "" and f.ret != "void":
		ret = _purr_type(f.ret)
		if ret == "":
			_error(f.line, 1, "PGD0057", "`%s` returns a %s, which the match can't hold." % [f.name, f.ret])
			return
	if ctx.awaits and ret != "void":
		_error(f.line, 1, "PGD0058", "`%s` awaits and returns a value: a simulated coroutine returns nothing." % f.name)
		return
	_emit_body(ctx, f, info.file, "\n%s%s %s_%s(%s)" % ["async " if ctx.awaits else "", ret, info.name, f.name, ", ".join(params)], [])


# ---------------------------------------------------------------------------
# The main scene: its simulated nodes and static bodies, spawned as the match begins

func _scene(scene: Array) -> void:
	var params := "with Main"
	if physics:
		params += ", mut %s.Physics physics" % box()
	if scene.any(func(n): return not n.has("joint")):
		params += ", mut GodotBuilt built"
	if physics and flat:
		# Box2D in Godot's units: a meter is PIXELS_PER_METER of them, told before every step (and here, before the
		# first), and the world's speeds Box2D's own a meter (Godot's gravity is already in pixels)
		_emit("\n// Box2D's world in Godot's 2D units: a meter is %s pixels, told before each step (a machine that joins from a\n// snapshot never had FillMain)\n[Before(Box2D.PhysicsStages.Step)]\nsystem Godot_Pixels()\n{\n    Box2D.UseLengthUnits(%s);\n}" % [_float(PIXELS_PER_METER), _float(PIXELS_PER_METER)], "", 0)
	_emit("\nevent(EarlySpawned) FillMain(%s)\n{" % params, "", 0)
	if physics and flat:
		_emit("    Box2D.UseLengthUnits(%s);" % _float(PIXELS_PER_METER), "", 0)
		_emit("    physics.gravity = %s;" % _float2(gravity_2d), "", 0)
		_emit("    physics.contactSpeed = %s;\n    physics.bounceSpeed = %s;\n    physics.hitSpeed = %s;" % [
			_float(3.0 * PIXELS_PER_METER), _float(PIXELS_PER_METER), _float(PIXELS_PER_METER)], "", 0)
	elif physics:
		_emit("    physics.gravity = float3(0.0, %s, 0.0);" % _float(-gravity), "", 0)
	var joints := []
	var joined := {}   # the paths of bodies a joint names
	for n in scene:
		if n.has("joint"):
			joints.append(n)
			joined[n.joint.a] = true
			joined[n.joint.b] = true
	var above := {}   # the paths of simulated nodes another is nested under
	for n in scene:
		if n.get("parent", "") != "":
			above[n.parent] = true
	var bodies := {}   # path: {name (its entity's variable), node}
	var spawned := {}  # path: {name, node (its index in nodes)} of a node another is nested under
	for i in scene.size():
		var n: Dictionary = scene[i]
		if n.has("joint"):
			continue
		var cls: String = n.get("class", "")
		if not _shapes_held(n):
			continue
		var parts := _place(n, _float2(n.position), _float(n.angle)) if n.get("flat", false) else _place(n, _float3(n.position), _quat(n.rotation))
		if parts.is_empty():
			continue
		if not n.get("flat", false):
			_height_fields(n)
		# A body a simulated node is nested under has a Transform too, for it to be under: where the body is after
		# each step (Godot_FollowBody)
		if above.has(n.path) and not n.get("body", {}).is_empty():
			parts.insert(1, "Transform { localPosition = %s, localRotation = %s, localScale = %s }" % [_float3(n.position), _quat(n.rotation), _float3(n.scale)])
			_carries = true
		if cls != "":
			if not _classes.has(cls):
				continue
			parts.append_array(_chain_values(cls, n.fields))
		var up: Dictionary = spawned.get(n.get("parent", ""), {})
		var id := _node_id(n.path)
		if cls != "" or n.body.type != "Static":
			# A body that moves is shown by its node, with a script or none; a nested node by its place under its parent's
			parts.append("GodotSource { node = %d }" % id)
			nodes.append(_scaled({"path": n.path, "class": cls, "parent": up.get("node", -1), "id": id}, n))
		else:
			parts.append("GodotFixed { node = %d }" % id)   # not shown: there for Godot_Refill to find
		var extra := _parts(n)
		var name := ""
		if not n.get("body", {}).is_empty() and (not extra.is_empty() or joined.has(n.path)):
			name = "body_%d" % i
			bodies[n.path] = {"name": name, "node": n}
		elif above.has(n.path) or not up.is_empty():
			name = "node_%d" % i
		if above.has(n.path):
			spawned[n.path] = {"name": name, "node": nodes.size() - 1}
		var lines := ["%sSpawn(%s); // %s" % ["var %s = " % name if name != "" else "", ", ".join(parts), n.path]]
		for p in extra:
			lines.append("Spawn(%s.Part { of = %s }, %s);" % [box(), name, ", ".join(p)])
		for l in lines:
			_emit("    " + l, "", 0)
		if not up.is_empty():
			_emit("    %s.SetParent(%s); // where it is, under %s" % [name, up.name, n.parent], "", 0)
		# One a build while the game plays adds is spawned then, where it's alone: no parent, nothing under it, no joint
		var alone: bool = up.is_empty() and not above.has(n.path) and not joined.has(n.path) and \
			not n.get("body", {}).get("shapes", []).any(func(s): return s.kind == "HeightField")
		_listed.append({"id": id, "lines": lines if alone else []})
	for j in joints:
		_joint(j, bodies)
	if params.contains("GodotBuilt"):
		_emit("    built.nodes = %d;" % _listed_hash(), "", 0)
		_emit("}", "", 0)
		_refill()
	else:
		_emit("}", "", 0)


# A node's number in GodotSource and GodotFixed, the same in every build while its path is: so a build while the game
# plays (Godot_Refill) knows which of the match's entities are nodes it still has
func _node_id(path: String) -> int:
	var id := path.hash() & 0x7fffffff
	while _ids.has(id):
		id = (id + 1) & 0x7fffffff
	_ids[id] = true
	return id


# The main scene's nodes this build has, as one number (never 0)
func _listed_hash() -> int:
	var ids := _listed.map(func(l): return l.id)
	ids.sort()
	var h := str(ids).hash() & 0x7fffffff
	return h if h != 0 else 1


# The main scene's nodes as a build while the game plays has them (the editor builds as a scene is saved, and the
# running game swaps the build in): a node added is spawned, where it's alone, and one removed destroyed
func _refill() -> void:
	var h := _listed_hash()
	_emit("\nsingleton GodotBuilt { int nodes; } // The main scene's nodes the match was filled from (a number for them all)", "", 0)
	_emit("component GodotFixed { int node; } // Which node of the main scene a body that isn't shown stands for", "", 0)
	if _listed.is_empty():
		return
	_emit("\n// The main scene's nodes as this build has them, where the match was filled from others: one added is spawned, one\n// removed destroyed\nsystem Godot_Refill(mut GodotBuilt built, query (GodotSource source) shown, query (GodotFixed fixed) still)\n{", "", 0)
	_emit("    if (built.nodes == 0 || built.nodes == %d) return;\n    built.nodes = %d;" % [h, h], "", 0)
	var cases := PackedStringArray()
	for k in _listed.size():
		var l: Dictionary = _listed[k]
		if not l.lines.is_empty():
			_emit("    mut bool seen_%d = false;" % k, "", 0)
			cases.append("            case %d: seen_%d = true; break;" % [l.id, k])
		else:
			cases.append("            case %d: break;" % l.id)
	for q in [["shown", "source"], ["still", "fixed"]]:
		_emit("    foreach (var row in %s)\n    {\n        switch (row.%s.node)\n        {\n%s\n            default: row.entity.Destroy(); break;\n        }\n    }" % [q[0], q[1], "\n".join(cases)], "", 0)
	for k in _listed.size():
		var l: Dictionary = _listed[k]
		if not l.lines.is_empty():
			_emit("    if (!seen_%d)\n    {\n%s\n    }" % [k, "\n".join(l.lines.map(func(s): return "        " + s))], "", 0)
	_emit("}", "", 0)


# A Joint3D of the main scene: an entity with Box3D.Joint and the joint of its kind, its frame in each body's (Godot's
# hinge turns about its z and its slider moves along its x, as Box3D's revolute and prismatic joints do); a joint to
# the world (a node left empty) is to a static body of its own where the joint is
#
# In a scene code instantiates (`scene` its path), `bodies` and the joint are placed in its root's frame, and what is
# spawned is under `root`, for it to go when the root does; `out` takes the lines, with `pad` before each
func _joint(j: Dictionary, bodies: Dictionary, scene := "", out: Array = [], pad := "    ") -> void:
	var d: Dictionary = j.joint
	if d.get("flat", false):
		_joint_2d(j, bodies)
		return
	var kinds := {"Pin": "SphericalJoint", "Hinge": "RevoluteJoint", "Slider": "PrismaticJoint", "ConeTwist": "SphericalJoint",
		"Generic6DOF": ""}
	_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
	if not kinds.has(d.kind):
		_error(0, 0, "PGD0075", "%s is a %s, which the match doesn't join yet: use a PinJoint3D, HingeJoint3D, SliderJoint3D, ConeTwistJoint3D or Generic6DOFJoint3D." % [j.path, d.kind])
		_file = ""
		return
	if d.kind == "Slider" and d.turn_lower < d.turn_upper:
		_error(0, 0, "PGD0075", "%s lets its bodies turn about its axis (Angular Limit Lower %s, Upper %s), which the match's slider doesn't (Box3D's holds the turn): set both to 0." % [j.path, rad_to_deg(d.turn_lower), rad_to_deg(d.turn_upper)])
		_file = ""
		return
	var ends := []
	for end in [d.a, d.b]:
		if end == "":
			ends.append({})
		elif bodies.has(end):
			ends.append(bodies[end])
		else:
			_error(0, 0, "PGD0076", "%s joins %s, which isn't a physics body of the scene: set the joint's Node A and Node B to RigidBody3D, StaticBody3D or AnimatableBody3D nodes (or leave one empty for the world)." % [j.path, end.trim_prefix("?")])
			_file = ""
			return
	_file = ""
	if ends[0].is_empty() and ends[1].is_empty():
		return
	var at: Vector3 = d.position
	var turn: Quaternion = d.rotation
	var kind: String = kinds[d.kind]
	var settings := PackedStringArray()
	match d.kind:
		"Hinge":
			if d.limit:
				settings.append("enableLimit = true, lowerAngle = %s, upperAngle = %s" % [_float(d.lower), _float(d.upper)])
			if d.motor:
				settings.append("enableMotor = true, motorSpeed = %s, maxMotorTorque = %s" % [_float(d.speed), _float(d.torque)])
		"Slider":
			if d.lower < d.upper:
				settings.append("enableLimit = true, lowerTranslation = %s, upperTranslation = %s" % [_float(d.lower), _float(d.upper)])
		"ConeTwist":
			# Godot's twist axis is the joint's x, Box3D's cone and twist are about the frames' z: the frames turn x onto z
			turn = turn * AXIS_TO_Z[0]
			settings.append("enableConeLimit = true, coneAngle = %s" % _float(d.swing))
			if d.twist < PI:
				settings.append("enableTwistLimit = true, lowerTwistAngle = %s, upperTwistAngle = %s" % [_float(-d.twist), _float(d.twist)])
		"Generic6DOF":
			_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
			var six := _six_dof(j, ends, at)
			_file = ""
			if six.is_empty():
				return
			kind = six[0]
			turn = turn * six[1]
			settings = six[2]
	var names := []
	var frames := []
	for k in 2:
		var e: Dictionary = ends[k]
		if e.is_empty():
			var name := "world_%s" % j.path.validate_node_name().replace("/", "_")
			if scene == "":
				_emit("    var %s = Spawn(Box3D.Body { type = Box3D.BodyType.Static, position = %s }); // %s's world" % [name, _float3(at), j.path], "", 0)
				frames.append("anchor%s = float3(0.0, 0.0, 0.0), rotation%s = %s" % ["AB"[k], "AB"[k], _quat(turn)])
			else:
				out.append("%svar %s = Spawn(Box3D.Body { type = Box3D.BodyType.Static, position = position + rotation * %s }, GodotPart { root = root, node = -1 }); // %s's world" % [pad, name, _float3(at), j.path])
				frames.append("anchor%s = float3(0.0, 0.0, 0.0), rotation%s = rotation * %s" % ["AB"[k], "AB"[k], _quat(turn)])
			names.append(name)
			continue
		var rot: Quaternion = e.node.rotation
		names.append(e.name)
		frames.append("anchor%s = %s, rotation%s = %s" % ["AB"[k], _float3(rot.inverse() * (at - (e.node.position as Vector3))), "AB"[k], _quat(rot.inverse() * turn)])
	var joint := "Box3D.Joint { a = %s, b = %s, %s, %s%s }" % [names[0], names[1], frames[0], frames[1], ", collideConnected = true" if d.collide else ""]
	if scene == "":
		_emit("    Spawn(%s, Box3D.%s { %s }); // %s" % [joint, kind, ", ".join(settings), j.path], "", 0)
		return
	out.append("%sSpawn(%s, Box3D.%s { %s }, GodotPart { root = root, node = -1 }); // %s" % [pad, joint, kind, ", ".join(settings), j.path])


# A Joint2D of the main scene, as Box2D's (PurrBuild2D._joint): a PinJoint2D a revolute joint where the pin is, a
# GrooveJoint2D a wheel joint (the groove along the joint's own y, from its place, as long as its Length; Body B's
# anchor Initial Offset along it; B turns freely), a DampedSpringJoint2D a distance joint with a spring (from the
# joint's place on A to Length along its y on B, at its Rest Length). A joint to the world (a node left empty) is to a
# static body of its own where the joint is. Each frame is the joint's place and turn taken into its body's, so the
# joint's angle is 0 where the scene has the bodies.
func _joint_2d(j: Dictionary, bodies: Dictionary) -> void:
	var d: Dictionary = j.joint
	var kinds := {"Pin": "RevoluteJoint", "Groove": "WheelJoint", "DampedSpring": "DistanceJoint"}
	_file = ProjectSettings.get_setting("application/run/main_scene", "")
	if not kinds.has(d.kind):
		_error(0, 0, "PGD0075", "%s is a %s, which the match doesn't join yet: use a PinJoint2D, GrooveJoint2D or DampedSpringJoint2D." % [j.path, d.kind])
		_file = ""
		return
	var ends := []
	for end in [d.a, d.b]:
		if end == "":
			ends.append({})
		elif bodies.has(end):
			ends.append(bodies[end])
		else:
			_error(0, 0, "PGD0076", "%s joins %s, which isn't a physics body of the scene: set the joint's Node A and Node B to RigidBody2D, StaticBody2D, AnimatableBody2D or CharacterBody2D nodes (or leave one empty for the world)." % [j.path, end.trim_prefix("?")])
			_file = ""
			return
	if ends[0].is_empty() and ends[1].is_empty():
		_file = ""
		return
	var at: Vector2 = d.position
	var down: Vector2 = d.down
	var turn: float = d.angle
	var anchors := [at, at]   # where on A and on B, in the scene
	var kind: String = kinds[d.kind]
	var settings := PackedStringArray()
	match d.kind:
		"Pin":
			if d.limit:
				settings.append("enableLimit = true, lowerAngle = %s, upperAngle = %s" % [_float(d.lower), _float(d.upper)])
			if d.motor:
				# Provisional: Godot's pin motor has no greatest torque; the match's is one no body here reaches
				settings.append("enableMotor = true, motorSpeed = %s, maxMotorTorque = 1e12" % _float(d.speed))
		"Groove":
			# Box2D's wheel moves along its frame's x: the frame turned so x is the joint's y
			turn = down.angle()
			anchors[1] = at + down * float(d.offset)
			settings.append("enableSpring = false, enableLimit = true, lowerTranslation = 0.0, upperTranslation = %s" % _float(d.length))
		"DampedSpring":
			anchors[1] = at + down * float(d.length)
			var rest: float = d.rest if d.rest > 0.0 else d.length
			var mass := 0.0
			var each := []
			for e in ends:
				var b: Dictionary = e.get("node", {}).get("body", {}) if not e.is_empty() else {}
				if b.get("type", "") == "Dynamic":
					each.append(float(b.get("mass", 1.0)))
			if each.size() == 1:
				mass = each[0]
			elif each.size() == 2:
				mass = each[0] * each[1] / (each[0] + each[1])
			if mass <= 0.0 or d.stiffness <= 0.0:
				_error(0, 0, "PGD0075", "%s is a spring%s: a DampedSpringJoint2D the match has joins a RigidBody2D, with a Stiffness above 0." % [j.path, " with a Stiffness of 0" if d.stiffness <= 0.0 else " between bodies that don't move"])
				_file = ""
				return
			settings.append("length = %s, enableSpring = true, hertz = %s, dampingRatio = %s" % [_float(rest),
				_float(sqrt(d.stiffness / mass) / TAU), _float(d.damping / (2.0 * sqrt(d.stiffness * mass)))])
	_file = ""
	var names := []
	var frames := []
	for k in 2:
		var e: Dictionary = ends[k]
		var p: Vector2 = anchors[k]
		if e.is_empty():
			var name := "world_%s" % j.path.validate_node_name().replace("/", "_")
			_emit("    var %s = Spawn(Box2D.Body { type = Box2D.BodyType.Static, position = %s }); // %s's world" % [name, _float2(p), j.path], "", 0)
			frames.append("anchor%s = float2(0.0, 0.0), angle%s = %s" % ["AB"[k], "AB"[k], _float(turn)])
			names.append(name)
			continue
		var place: Vector2 = e.node.position
		var angle: float = e.node.angle
		names.append(e.name)
		frames.append("anchor%s = %s, angle%s = %s" % ["AB"[k], _float2((p - place).rotated(-angle)), "AB"[k], _float(wrapf(turn - angle, -PI, PI))])
	var joint := "Box2D.Joint { a = %s, b = %s, %s, %s%s }" % [names[0], names[1], frames[0], frames[1], ", collideConnected = true" if d.collide else ""]
	_emit("    Spawn(%s, Box2D.%s { %s }); // %s" % [joint, kind, ", ".join(settings), j.path], "", 0)


## A shown node's entry in godot.json, with a body's scale where it has one: the runner places the node with it, as
## Godot's physics writes a RigidBody3D's transform back with none
static func _scaled(entry: Dictionary, n: Dictionary) -> Dictionary:
	if n.get("flat", false):
		var f: Vector2 = n.get("scale", Vector2.ONE)
		if not n.get("body", {}).is_empty() and not f.is_equal_approx(Vector2.ONE):
			entry["scale"] = [f.x, f.y]
		return entry
	var s: Vector3 = n.get("scale", Vector3.ONE)
	if not n.get("body", {}).is_empty() and not s.is_equal_approx(Vector3.ONE):
		entry["scale"] = [s.x, s.y, s.z]
	return entry


# Turns that put a joint's own x, y or z on its frame's z (Box3D's revolute and spherical axis), and on its x (the
# prismatic's)
static var AXIS_TO_Z := [Quaternion(Vector3.UP, PI / 2.0), Quaternion(Vector3.RIGHT, -PI / 2.0), Quaternion.IDENTITY]
static var AXIS_TO_X := [Quaternion.IDENTITY, Quaternion(Vector3.BACK, PI / 2.0), Quaternion(Vector3.UP, -PI / 2.0)]


# A Generic6DOFJoint3D as the Box3D joint its free axes make: [kind, the frame's turn, settings], or [] (said).
# None free: Weld; one turning: Revolute about it; one moving: Prismatic along it; all three turning, unlimited:
# Spherical. An axis is held where its limit is on with lower >= upper (Godot's first values); a spring, a motor and a
# limit of the free axis are the joint's. A spring's stiffness and damping become hertz and dampingRatio over the
# bodies' mass along it (moving) or their inertia about it (turning), as Box3D's soft constraint has them.
func _six_dof(j: Dictionary, ends: Array, at: Vector3) -> Array:
	var d: Dictionary = j.joint
	var moving := []
	var turning := []
	for axis in 3:
		for way in [["linear", moving], ["angular", turning]]:
			var a: Dictionary = d[way[0]][axis]
			if not (a.limit and a.lower >= a.upper):
				way[1].append(axis)
	var settings := PackedStringArray()
	if moving.is_empty() and turning.is_empty():
		return ["WeldJoint", Quaternion.IDENTITY, settings]
	if moving.is_empty() and turning.size() == 3:
		for axis in 3:
			var a: Dictionary = d.angular[axis]
			if a.limit or a.spring or a.motor:
				_error(0, 0, "PGD0075", "%s turns freely on all three axes with a limit, spring or motor on its %s: the match's ball joint takes none of them, so join the bodies with a ConeTwistJoint3D for a cone and twist limit, or free one axis alone for a hinge." % [j.path, "xyz"[axis]])
				return []
		return ["SphericalJoint", Quaternion.IDENTITY, settings]
	var lin := turning.is_empty() and moving.size() == 1
	if not (lin or (moving.is_empty() and turning.size() == 1)):
		_error(0, 0, "PGD0075", "%s moves along %s and turns about %s: the match joins two bodies with all axes held (a weld), one turning (a hinge), one moving (a slider) or all three turning (a ball): hold the others (their limits on, lower and upper 0)." % [j.path, _axes(moving), _axes(turning)])
		return []
	var axis: int = moving[0] if lin else turning[0]
	var a: Dictionary = d.linear[axis] if lin else d.angular[axis]
	if a.limit:
		settings.append(("enableLimit = true, lowerTranslation = %s, upperTranslation = %s" if lin else "enableLimit = true, lowerAngle = %s, upperAngle = %s") % [_float(a.lower), _float(a.upper)])
	if a.spring and a.stiffness > 0.0:
		var mass := _joint_mass(ends, at, (d.rotation as Quaternion) * ([Vector3.RIGHT, Vector3.UP, Vector3.BACK][axis] as Vector3), lin)
		if mass <= 0.0:
			_error(0, 0, "PGD0075", "%s has a spring between bodies that don't move: a spring is on a joint with a RigidBody3D." % j.path)
			return []
		settings.append("enableSpring = true, hertz = %s, dampingRatio = %s, %s = %s" % [_float(sqrt(a.stiffness / mass) / TAU),
			_float(a.damping / (2.0 * sqrt(a.stiffness * mass))), "targetTranslation" if lin else "targetAngle", _float(a.rest)])
	if a.motor:
		settings.append("enableMotor = true, motorSpeed = %s, %s = %s" % [_float(a.speed), "maxMotorForce" if lin else "maxMotorTorque", _float(a.force)])
	return ["PrismaticJoint" if lin else "RevoluteJoint", (AXIS_TO_X if lin else AXIS_TO_Z)[axis], settings]


static func _axes(list: Array) -> String:
	if list.is_empty():
		return "none"
	return ", ".join(list.map(func(i): return "xyz"[i]))


# What a joint's spring moves: the bodies' mass, both's reduced where both move (`lin`); else their inertia about the
# axis through `at`, each its shapes' about its centre (a box's and a sphere's; another shape as a ball of half a
# metre: Provisional) and its mass times its distance from the axis squared. 0 where neither moves.
static func _joint_mass(ends: Array, at: Vector3, axis: Vector3, lin: bool) -> float:
	var each := []
	for e in ends:
		var b: Dictionary = e.get("node", {}).get("body", {}) if not e.is_empty() else {}
		if b.get("type", "") != "Dynamic":
			continue
		var m: float = b.mass
		if lin:
			each.append(m)
			continue
		var off: Vector3 = (e.node.position as Vector3) - at
		var r2 := (off - axis * off.dot(axis)).length_squared()
		var own := 0.0
		for s in b.get("shapes", []):
			match s.get("kind", ""):
				"Sphere":
					own = maxf(own, 0.4 * m * s.radius * s.radius)
				"Box":
					var v: Vector3 = s.size
					var across := Vector3(v.y * v.y + v.z * v.z, v.x * v.x + v.z * v.z, v.x * v.x + v.y * v.y)
					own = maxf(own, m / 12.0 * absf(across.dot(axis.abs())))
				_:
					own = maxf(own, 0.1 * m)
		each.append(own + m * r2)
	if each.is_empty():
		return 0.0
	if each.size() == 1:
		return each[0]
	return each[0] * each[1] / (each[0] + each[1])


## The components that place a node: its body and shapes, or its Transform; [] for a node that's neither
func _place(n: Dictionary, position: String, rotation: String) -> Array:
	var body: Dictionary = n.get("body", {})
	if n.get("flat", false):
		return _place_2d(n, position, rotation)
	if body.is_empty():
		if n.get("class", "") == "":
			return []
		return ["Transform { localPosition = %s, localRotation = %s, localScale = %s }" % [position, rotation, _float3(n.scale)]]
	var type: String = "Kinematic" if body.type == "Area" else body.type
	var b := PackedStringArray(["type = Box3D.BodyType." + type, "position = " + position, "rotation = " + rotation])
	if type == "Dynamic":
		b.append("mass = " + _float(body.get("mass", 1.0)))
		if body.get("gravity_scale", 1.0) != 1.0:
			b.append("gravityScale = " + _float(body.gravity_scale))
		if body.get("linear_damp", 0.0) != 0.0:
			b.append("linearDamping = " + _float(body.linear_damp))
		if body.get("angular_damp", 0.0) != 0.0:
			b.append("angularDamping = " + _float(body.angular_damp))
	if body.get("rewind", false):
		b.append("rewind = true")
	var out := ["Box3D.Body { %s }" % ", ".join(b)]
	var locks: Array = body.get("locks", [])
	if not locks.is_empty():
		var l := PackedStringArray()
		for k in locks:
			l.append("%s = true" % k)
		out.append("Box3D.BodySettings { %s }" % ", ".join(l))
	out.append(_filter_mark(body))
	var shapes := _shapes(n)
	if not shapes.is_empty():
		out.append_array(shapes[0])   # the first shape of each kind is the body's own; _parts gives the rest
	return out


## A 2D node's components (PurrBuild2D's description): its Box2D.Body at `position` and `angle` with Godot's settings,
## its filter's mark, its first shape of each kind (_shapes_2d), and a CharacterBody2D's GodotCharacter2D
func _place_2d(n: Dictionary, position: String, angle: String) -> Array:
	var body: Dictionary = n.get("body", {})
	if body.is_empty():
		return []
	var type: String = {"Character": "Kinematic", "Area": "Kinematic"}.get(body.type, body.type)
	var b := PackedStringArray(["type = Box2D.BodyType." + type, "position = " + position])
	if angle != "0.0":
		b.append("angle = " + angle)
	if body.type == "Dynamic":
		if body.get("gravity_scale", 1.0) != 1.0:
			b.append("gravityScale = " + _float(body.gravity_scale))
		if body.get("linear_damp", 0.0) != 0.0:
			b.append("linearDamping = " + _float(body.linear_damp))
		if body.get("angular_damp", 0.0) != 0.0:
			b.append("angularDamping = " + _float(body.angular_damp))
		b.append("sleepSpeed = " + _float(body.get("sleep_speed", 2.0) if body.get("can_sleep", true) else 0.0))
		if body.get("lock_rotation", false):
			b.append("fixedRotation = true")
		if body.get("continuous", false):
			b.append("bullet = true")
		if body.get("sleeping", false):
			b.append("asleep = true")
	if body.get("rewind", false):
		b.append("rewind = true")
	var out := ["Box2D.Body { %s }" % ", ".join(b), _filter_mark(body)]
	var shapes := _shapes(n)
	if not shapes.is_empty():
		out.append_array(shapes[0])   # the first shape of each kind is the body's own; _parts gives the rest
	if body.type == "Character" and n.get("class", "") != "":
		out.append(_character(n))
	return out


# A simulated CharacterBody2D's GodotCharacter2D: its velocity and Godot's settings of move_and_slide as the scene has
# them, and the one shape it moves by (_shapes_held said where it hasn't one Box2D casts)
func _character(n: Dictionary) -> String:
	var c: Dictionary = n.body.character
	var f := PackedStringArray()
	if c.velocity != Vector2.ZERO:
		f.append("velocity = " + _float2(c.velocity))
	f.append_array(["up = " + _float2(c.up), "floorMaxAngle = " + _float(c.floor_max_angle), "snap = " + _float(c.snap),
		"margin = " + _float(c.margin), "slides = %d" % c.slides])
	if not c.stop_on_slope:
		f.append("stopOnSlope = false")
	var shapes: Array = n.body.get("shapes", [])
	var s: Dictionary = shapes[0] if shapes.size() == 1 else {}
	_characters[n["class"]] = s
	match s.get("kind", ""):
		"Box": f.append_array(["shape = 0", "size = " + _float2(s.size), "offset = " + _float2(s.offset)])
		"Circle": f.append_array(["shape = 1", "radius = " + _float(s.radius), "offset = " + _float2(s.offset)])
		"Capsule": f.append_array(["shape = 2", "a = " + _float2(s.a), "b = " + _float2(s.b), "radius = " + _float(s.radius)])
	return "GodotCharacter2D { %s }" % ", ".join(f)


# A 2D body's shapes as Box2D's, grouped as _shapes' are: each solid one weighing the body's mass over its area (Box2D
# weighs a shape by its density and area, Godot spreads a body's mass over its shapes by their areas)
func _shapes_2d(n: Dictionary) -> Array:
	var body: Dictionary = n.get("body", {})
	var area := 0.0
	for s in body.get("shapes", []):
		area += float(s.get("area", 0.0))
	var density := float(body.get("mass", 1.0)) / area if body.get("type", "") == "Dynamic" and area > 0.0 else 1.0
	var own := []
	var extra := []
	var kinds := {}
	for s in body.get("shapes", []):
		if s.kind == "Unsupported" or s.has("one_way"):
			continue   # _shapes_held said it
		var f := PackedStringArray()
		match s.kind:
			"Box":
				f.append("size = " + _float2(s.size))
				if s.offset != Vector2.ZERO:
					f.append("offset = " + _float2(s.offset))
			"Circle":
				f.append("radius = " + _float(s.radius))
				if s.offset != Vector2.ZERO:
					f.append("offset = " + _float2(s.offset))
			"Capsule":
				f.append_array(["a = " + _float2(s.a), "b = " + _float2(s.b), "radius = " + _float(s.radius)])
			"Polygon":
				f.append("points = [%s]" % ", ".join(s.points.map(func(p): return _float2(p))))
			"Segment":
				f.append_array(["a = " + _float2(s.a), "b = " + _float2(s.b)])
		if s.kind != "Segment" and density != 1.0:
			f.append("density = " + _float(density))
		f.append("friction = " + _float(s.get("friction", 1.0)))
		if s.get("bounce", 0.0) != 0.0:
			f.append("bounce = " + _float(s.bounce))
		if body.get("type", "") == "Area":
			f.append("sensor = true")
		var text := "Box2D.%s { %s }" % [s.kind, ", ".join(f)]
		if kinds.has(s.kind):
			extra.append([text, _filter_mark(body)])
		else:
			kinds[s.kind] = true
			own.append(text)
	if own.is_empty():
		return []
	return [own] + extra


# Whether the match holds each shape and setting of a 2D body: a shape Box2D has no kind for (a WorldBoundaryShape2D,
# a SeparationRayShape2D), a one-way shape, a body's own center of mass or inertia, a floating character and a
# character with no one shape to move by are said
func _shapes_held_2d(n: Dictionary, scene := "") -> bool:
	var body: Dictionary = n.get("body", {})
	var path: String = n.get("path", scene)
	var problems := []
	for s in body.get("shapes", []):
		if s.has("one_way"):
			problems.append(["PGD0092", "%s's %s collides one way, which the match doesn't carry yet: turn One Way Collision off (a platform the match lets through from below is not built)." % [path, s.one_way]])
		elif s.kind == "Unsupported":
			problems.append(["PGD0087", "%s's %s is a %s, which the match doesn't have: use a rectangle, circle, capsule, segment, convex or concave polygon shape, or a CollisionPolygon2D (a floor as wide as the level for a WorldBoundaryShape2D)." % [path, s.path, s["class"]]])
	if body.get("custom_center", false):
		problems.append(["PGD0092", "%s has its own center of mass, which the match doesn't carry yet: set Center of Mass Mode to Auto." % path])
	if body.get("inertia", 0.0) > 0.0:
		problems.append(["PGD0092", "%s has an inertia of its own (%s), which the match doesn't carry yet: set Inertia to 0, its shapes', or Lock Rotation where it shouldn't turn." % [path, body.inertia]])
	if body.get("type", "") == "Character" and n.get("class", "") != "":
		var shapes: Array = body.get("shapes", [])
		if body.character.floating:
			problems.append(["PGD0093", "%s moves in Floating mode, which the match's move_and_slide doesn't yet: set Motion Mode to Grounded." % path])
		elif shapes.size() != 1 or not shapes[0].kind in ["Box", "Circle", "Capsule"]:
			problems.append(["PGD0093", "%s has %s, and the match's move_and_slide moves a character by one rectangle, circle or capsule: give it one CollisionShape2D of those." % [path, "no shape" if shapes.is_empty() else "%d shapes" % shapes.size() if shapes.size() > 1 else "a %s" % shapes[0].kind.to_lower()]])
	if not problems.is_empty():
		_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
		for p in problems:
			_error(0, 0, p[0], p[1])
		_file = ""
	return problems.is_empty()


# Whether the match holds each shape of a main-scene node's body: a shape Box3D has no kind for, and a triangle mesh
# or a height field on a body that moves, are said (Box3D's are static, as Godot's are meant to be)
func _shapes_held(n: Dictionary, scene := "") -> bool:
	if n.get("flat", false):
		return _shapes_held_2d(n, scene)
	var body: Dictionary = n.get("body", {})
	var held := true
	var path: String = n.get("path", scene)
	for s in body.get("shapes", []):
		var problem := ""
		var code := "PGD0087"
		if s.kind == "Unsupported":
			problem = "%s's %s is a %s, which the match doesn't have: use a box, sphere, capsule, cylinder, convex polygon, concave polygon or height map shape." % [path, s.path, s["class"]]
		elif s.kind in ["Mesh", "HeightField"] and body.type != "Static":
			code = "PGD0088"
			problem = "%s has a %s, which the match keeps on a StaticBody3D alone: give a body that moves a ConvexPolygonShape3D (or boxes, spheres, capsules)." % [path, "ConcavePolygonShape3D" if s.kind == "Mesh" else "HeightMapShape3D"]
		elif s.kind == "HeightField" and scene != "":
			code = "PGD0088"
			problem = "%s, a scene code instantiates, has a HeightMapShape3D, which the match keeps in the main scene alone: put the terrain in the main scene." % scene
		if problem != "":
			_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
			_error(0, 0, code, problem)
			_file = ""
			held = false
	return held


# A HeightMapShape3D: a static body of its own, as Box3D's height field has no offset and starts at its body's origin
# where Godot's is centered on its node: the body is put at the grid's corner (one unit a cell, as Godot's)
func _height_fields(n: Dictionary) -> void:
	var scale: Vector3 = n.get("scale", Vector3.ONE)
	var at: Vector3 = n.position
	var turn: Quaternion = n.rotation
	for s in n.get("body", {}).get("shapes", []):
		if s.kind != "HeightField":
			continue
		var k: Vector3 = scale * (s.get("scale", Vector3.ONE) as Vector3)
		var corner := Vector3(-(s.columns - 1) / 2.0, 0.0, -(s.rows - 1) / 2.0) * k
		var place: Vector3 = at + turn * ((s.offset as Vector3) * scale + (s.rotation as Quaternion) * corner)
		var heights: Array = s.heights
		var low: float = heights.min() if not heights.is_empty() else 0.0
		var high: float = heights.max() if not heights.is_empty() else 1.0
		if high <= low:
			high = low + 1.0
		var f := PackedStringArray(["heights = [%s]" % ", ".join(heights.map(func(h): return _float(h))),
			"columns = %d" % s.columns, "rows = %d" % s.rows, "minimumHeight = " + _float(low), "maximumHeight = " + _float(high)])
		if not k.is_equal_approx(Vector3.ONE):
			f.append("scale = " + _float3(k))
		if s.has("friction"):
			f.append("friction = " + _float(s.friction))
		if s.get("bounce", 0.0) != 0.0:
			f.append("bounce = " + _float(s.bounce))
		_emit("    Spawn(Box3D.Body { type = Box3D.BodyType.Static, position = %s, rotation = %s }, %s, Box3D.HeightFieldCollider { %s }); // %s's height map" % [
			_float3(place), _quat(turn * (s.rotation as Quaternion)), _filter_mark(n.body), ", ".join(f), n.path], "", 0)


## The shapes of a node's body past its first of a kind, each the components of a Box3D.Part's entity but its `Part`
func _parts(n: Dictionary) -> Array:
	return _shapes(n).slice(1)


# A body's shapes, scaled as the node and the CollisionShape3D are, grouped so that the first group holds one of each
# kind (the body's own: Box3D takes one of each a body) and each group after it one shape (a part)
func _shapes(n: Dictionary) -> Array:
	if n.get("flat", false):
		return _shapes_2d(n)
	var body: Dictionary = n.get("body", {})
	var scale: Vector3 = n.get("scale", Vector3.ONE)
	var own := []
	var extra := []
	var kinds := {}
	for s in body.get("shapes", []):
		if s.kind in ["HeightField", "Unsupported"]:
			continue   # a height field is a static body of its own (_height_fields); what isn't held, _scene says
		var k: Vector3 = scale * (s.get("scale", Vector3.ONE) as Vector3)
		var f := PackedStringArray()
		match s.kind:
			"Hull":
				f.append("vertices = [%s]" % ", ".join(s.points.map(func(p): return _float3(p))))
				if not k.is_equal_approx(Vector3.ONE):
					f.append("scale = " + _float3(k))
			"Mesh":
				# Godot's faces are clockwise from the front, Box3D's counterclockwise: each triangle turned over
				var corners := []
				var indices := []
				var faces: Array = s.faces
				for t in range(0, faces.size() - 2, 3):
					for v in [faces[t], faces[t + 2], faces[t + 1]]:
						indices.append(str(corners.size()))
						corners.append(_float3(v))
				f.append("vertices = [%s]" % ", ".join(corners))
				f.append("indices = [%s]" % ", ".join(indices))
				if not k.is_equal_approx(Vector3.ONE):
					f.append("scale = " + _float3(k))
			"Box": f.append("size = " + _float3((s.size as Vector3) * k))
			"Sphere": f.append("radius = " + _float(s.radius * maxf(k.x, maxf(k.y, k.z))))
			"Capsule":
				f.append("radius = " + _float(s.radius * maxf(k.x, k.z)))
				f.append("height = " + _float(s.height * k.y))
		var offset: Vector3 = (s.offset as Vector3) * scale
		if offset != Vector3.ZERO:
			f.append("offset = " + _float3(offset))
		if s.kind != "Sphere" and not s.rotation.is_equal_approx(Quaternion.IDENTITY):
			f.append("rotation = " + _quat(s.rotation))
		if s.has("friction"):
			f.append("friction = " + _float(s.friction))
		if s.get("bounce", 0.0) != 0.0:
			f.append("bounce = " + _float(s.bounce))
		if (body.type == "Area" or s.get("sensor", false)) and s.kind != "Mesh":
			f.append("sensor = true")
		var text := "Box3D.%s { %s }" % [{"Hull": "HullCollider", "Mesh": "MeshCollider"}.get(s.kind, s.kind), ", ".join(f)]
		if kinds.has(s.kind):
			extra.append([text, _filter_mark(body)])   # a part's shapes are on its layer too
		else:
			kinds[s.kind] = true
			own.append(text)
	if own.is_empty():
		return []
	return [own] + extra


# Collision layers and masks. Godot's bodies meet where either one's mask has the other's layer (an Area3D, where its
# mask has the other's); Box3D's shapes where each one's mask has the other's category. Each (layer, mask, area) the
# build meets is a category bit of its own, and its mask the bits of those it meets by Godot's rule, so Box3D's test
# says what Godot's does: worked out as the build ends, when every body is known (`_resolve_filters`), so a body's
# components hold a mark till then. Bit 62 is a ray's: every mask has it and no category, so a ray's own mask decides
# what it meets, as in Godot. Nothing is written where every body is on layer 1 with mask 1, as Godot's are at first.
const RAY_BIT := 62


func _filter_mark(body: Dictionary) -> String:
	var key := "%d:%d:%d" % [body.get("layer", 1), body.get("mask", 1), 1 if body.get("type", "") == "Area" else 0]
	if not _filters.has(key):
		_filters[key] = _filters.size()
	return "@@filter:%s@@" % key


## A ray's QueryFilter where its mask is `mask` (Godot's layers), as a mark the build ends by replacing
static func ray_mark(mask: int) -> String:
	return ", @@ray:%d@@" % mask


## What code does to a body's layer or mask, as a key's after it ("" where it doesn't apply to that key)
static func _layer_op(key: String, op: Dictionary) -> String:
	var p: PackedStringArray = key.split(":")
	if (p[2] == "1") != op.area:
		return ""
	var i := 0 if op.field == "layer" else 1
	var v := int(p[i])
	match op.op:
		"set": v = op.value
		"on": v |= op.value
		"off": v &= ~op.value
	p[i] = str(v)
	return ":".join(p)


func _resolve_filters(s: String) -> String:
	# A layer or mask code sets: every (layer, mask) it can reach from a body's, each a category of its own too
	var grown := true
	while grown and _filters.size() <= RAY_BIT:
		grown = false
		for k in _filters.keys():
			for op in _layer_ops:
				var to := _layer_op(k, op)
				if to != "" and not _filters.has(to):
					_filters[to] = _filters.size()
					grown = true
	var keys := _filters.keys()
	var active := not _layer_ops.is_empty() or _helpers_used.has("Layers")
	for k in keys:
		active = active or not k.begins_with("1:1:")
	if keys.size() > RAY_BIT:
		_error(0, 0, "PGD0084", "the game's bodies have %d different collision layers and masks (with an Area's apart%s), and the match tells %d apart: give bodies that meet the same things the same layer and mask." % [keys.size(), ", and those code sets them to" if not _layer_ops.is_empty() else "", RAY_BIT])
		return s
	var lookup := PackedStringArray()
	var layers := []
	var masks := []
	var areas := []
	for k in keys:
		var p: PackedStringArray = k.split(":")
		layers.append(int(p[0]))
		masks.append(int(p[1]))
		areas.append(p[2] == "1")
	for i in keys.size():
		var met := 1 << RAY_BIT
		for j in keys.size():
			var meets := false
			if areas[i] and areas[j]:
				meets = false
			elif areas[i]:
				meets = (masks[i] & layers[j]) != 0
			elif areas[j]:
				meets = (masks[j] & layers[i]) != 0
			else:
				meets = (layers[i] & masks[j]) != 0 or (layers[j] & masks[i]) != 0
			if meets:
				met |= 1 << j
		var filter := "%s.CollisionFilter { category = 0x%x, mask = 0x%x }" % [box(), 1 << i, met]
		var text := (", " + filter) if active else ""
		if _helpers_used.has("Layers"):
			text += ", GodotLayers { layer = %d, mask = %d }" % [layers[i], masks[i]]
		s = s.replace(", @@filter:%s@@" % keys[i], text)
		lookup.append("        if (layer == %d && mask == %d && area == %s) return %s;" % [layers[i], masks[i], "true" if areas[i] else "false", filter])
	# A body's filter where code sets its layer or mask: each one it can have, worked out above
	s = s.replace("@@layer-filters@@", "    %s.CollisionFilter Filter(long layer, long mask, bool area)\n    {\n%s\n        return %s.CollisionFilter { category = 0, mask = 0 };\n    }" % [box(), "\n".join(lookup), box()])
	# A ray: what its mask has of each body's layer; nothing to write where it has every body's
	var re := RegEx.create_from_string(", @@ray:(-?\\d+)@@")
	for m in re.search_all(s):
		var ray := int(m.get_string(1))
		var bits := 0
		var all := true
		for i in keys.size():
			if (ray & layers[i]) != 0:
				bits |= 1 << i
			else:
				all = false
		# Where no body has a filter, a ray that meets layer 1 meets them all, as it does with none of its own
		var text := ""
		if active or (ray & 1) == 0:
			text = ", %s.QueryFilter { category = 0x%x, mask = %s }" % [box(), 1 << RAY_BIT, "-1" if all and active else "0x%x" % bits]
		s = s.replace(m.get_string(0), text)
	return s


## The components of a node of `cls`, each of its chain's with the node's values of that class's fields: `Enemy { hp
## = 3 }, Boss { rage = 1.0 }`
func _chain_values(cls: String, values: Dictionary) -> Array:
	var out := []
	for c in _classes[cls].chain:
		out.append("%s { %s }" % [c, ", ".join(_field_values(c, values))])
	return out


func _field_values(cls: String, values: Dictionary) -> Array:
	var out := []
	var info: Dictionary = _classes[cls]
	for name in values:
		if not info.fields.has(name):
			continue
		var t: String = info.fields[name].type
		var v := ""
		if t == "PackedScene":
			var res = values[name]
			if res is PackedScene and res.resource_path != "":
				v = str(scene_of(res.resource_path))
		elif TYPES.has(t):
			v = _value(values[name])
		if v != "":
			out.append("%s = %s" % [name, v])
	return out


## The index of a scene code can instantiate, read the first time it's named
func scene_of(path: String) -> int:
	if _scene_index.has(path):
		return _scene_index[path]
	var i := scenes.size()
	_scene_index[path] = i
	var info: Dictionary = scene_reader.call(path) if scene_reader.is_valid() else {}
	scenes.append({"path": path, "class": info.get("class", "")})
	_scene_info.append(info)
	if info.get("body", {}).size() > 0:
		physics = true
	# Its own scene fields name scenes too
	if _classes.has(info.get("class", "")):
		_field_values(info.class, info.get("fields", {}))
	return i


# For each class code instantiates: its scenes' values, and the Spawn of each (Godot.Scenes)
func _scenes_code() -> void:
	if _spawned.is_empty():
		return
	_emit("\n// The scenes code instantiates: each one's root as the scene has it, spawned where the code puts it\nnamespace Godot.Scenes\n{", "", 0)
	for cls in _spawned:
		var values := PackedStringArray()
		var spawns := PackedStringArray()
		var nests := PackedStringArray()
		for i in scenes.size():
			var info: Dictionary = _scene_info[i]
			if info.get("class", "") != cls:
				continue
			values.append("        if (scene == %d) return %s { %s };" % [i, cls, ", ".join(_field_values(cls, info.get("fields", {})))])
			if not _shapes_held(info, scenes[i].path):
				continue
			if info.get("flat", false) and not info.get("nested", []).is_empty():
				_file = scenes[i].path
				_error(0, 0, "PGD0095", "%s has nodes under its root (%s), and a 2D scene code instantiates is its root alone in the match yet: make the root the scene's one physics body, its CollisionShape2D children its shapes, and anything else of the scene this machine's (not simulated)." % [scenes[i].path, info.nested[0].path])
				_file = ""
				continue
			var parts := _place(info, "position", "rotation")
			parts.append_array(_chain_values(cls, info.get("fields", {})).slice(0, -1))   # its ancestors', as the scene has them
			parts.append("value")
			var owned := parts.duplicate()
			owned.append("Owner { player = owner }")
			owned.append("GodotScene { scene = %d }" % i)
			parts.append("GodotScene { scene = %d }" % i)
			var nest := _nest(i, info)
			if not nest.is_empty():
				nests.append("    void Nest%d(Entity root, float3 position, quaternion rotation, bool owned, PlayerID owner)\n    {\n%s\n    }" % [i, "\n".join(nest)])
				if not info.get("body", {}).is_empty() and info.nested.any(func(n): return n.get("parent", "") == "."):
					# A body a simulated node is nested under: its Transform follows it (Godot_FollowBody)
					parts.insert(1, "Transform { localPosition = position, localRotation = rotation, localScale = %s }" % _float3(info.scale))
					owned.insert(1, parts[1])
					_carries = true
			var extra := _parts(info)
			if extra.is_empty() and nest.is_empty():
				spawns.append("        if (scene == %d)\n        {\n            if (owned) { Spawn(%s); return; }\n            Spawn(%s);\n            return;\n        }" % [i, ", ".join(owned), ", ".join(parts)])
				continue
			# A body of several shapes of a kind: its parts, each an entity of its own
			var mine := PackedStringArray()
			var theirs := PackedStringArray()
			for p in extra:
				mine.append("                Spawn(Box3D.Part { of = ownedBody }, %s);" % ", ".join(p))
				theirs.append("            Spawn(Box3D.Part { of = body }, %s);" % ", ".join(p))
			if not nest.is_empty():
				mine.append("                Nest%d(ownedBody, position, rotation, owned, owner);" % i)
				theirs.append("            Nest%d(body, position, rotation, owned, owner);" % i)
			spawns.append("        if (scene == %d)\n        {\n            if (owned)\n            {\n                var ownedBody = Spawn(%s);\n%s\n                return;\n            }\n            var body = Spawn(%s);\n%s\n            return;\n        }" % [
				i, ", ".join(owned), "\n".join(mine), ", ".join(parts), "\n".join(theirs)])
		if spawns.is_empty():
			var site: Dictionary = _spawned[cls]
			_file = site.file
			_error(site.line, site.col, "PGD0063", "this instantiates a %s, and no scene the build found has a %s at its root: set the PackedScene field in the Inspector of a node of the main scene, or preload(\"res://<scene>.tscn\") the scene here." % [cls, cls])
			_file = ""
			continue
		_emit("    %s %s(int scene)\n    {\n%s\n        return %s { };\n    }" % [cls, cls, "\n".join(values), cls], "", 0)
		for nest in nests:
			_emit(nest, "", 0)
		var place := "float2 position, float rotation" if _classes[cls].base in FLAT_BASES else "float3 position, quaternion rotation"
		_emit("    void Spawn%s(int scene, %s, %s value, bool owned, PlayerID owner)\n    {\n%s\n        Debug.Log($\"Purr: no scene with a %s at its root is number {scene}: set the PackedScene in the Inspector\");\n    }" % [
			cls, place, cls, "\n".join(spawns), cls], "", 0)
	_emit("}", "", 0)


# The nodes under the root of a scene code instantiates (scene `i`), as the lines of Godot.Scenes.Nest<i>: each put
# where the root is put, under the root (or the simulated node it's nested under) so that it goes when the root does,
# and its joints; [] for a scene that has none. The runner finds the ones it shows by GodotPart, in the root's node.
func _nest(i: int, info: Dictionary) -> Array:
	var nested: Array = info.get("nested", [])
	if nested.is_empty():
		return []
	var path: String = scenes[i].path
	var pad := "        "
	var out := []
	var shown := []   # the runner's, by GodotPart.node: {path, class, parent (its index here, -1 for the root)}
	var joints := []
	var joined := {}
	var above := {}
	for n in nested:
		if n.has("joint"):
			joints.append(n)
			joined[n.joint.a] = true
			joined[n.joint.b] = true
		elif n.get("parent", "") != "":
			above[n.parent] = true
	var bodies := {}   # path: {name, node}, in the root's frame
	if not info.get("body", {}).is_empty():
		bodies["."] = {"name": "root", "node": {"position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}}
	var names := {".": "root"}
	var index := {}
	for k in nested.size():
		var n: Dictionary = nested[k]
		if n.has("joint") or not _shapes_held(n, path):
			continue
		var cls: String = n.get("class", "")
		var at := "position + rotation * %s" % _float3(n.position)
		var turn := "rotation * %s" % _quat(n.rotation)
		var parts := _place(n, at, turn)
		if parts.is_empty():
			continue
		if above.has(n.path) and not n.get("body", {}).is_empty():
			parts.insert(1, "Transform { localPosition = %s, localRotation = %s, localScale = %s }" % [at, turn, _float3(n.scale)])
			_carries = true
		if cls != "":
			if not _classes.has(cls):
				continue
			parts.append_array(_chain_values(cls, n.fields))
		var up: String = n.get("parent", "")
		if cls != "" or n.body.type != "Static":
			parts.append("GodotPart { root = root, node = %d }" % shown.size())
			index[n.path] = shown.size()
			shown.append(_scaled({"path": n.path, "class": cls, "parent": index.get(up, -1)}, n))
		else:
			parts.append("GodotPart { root = root, node = -1 }")   # not shown; it goes with the root (Godot_PartsGo)
		var name := "part_%d" % k
		names[n.path] = name
		if not n.get("body", {}).is_empty() and (not _parts(n).is_empty() or joined.has(n.path)):
			bodies[n.path] = {"name": name, "node": n}
		out.append("%svar %s = Spawn(%s); // %s" % [pad, name, ", ".join(parts), n.path])
		if parts.any(func(p): return p.begins_with("Transform ")):
			# Placed under its parent, the root or the simulated node it's nested under (a body is placed in the world)
			out.append("%s%s.SetParent(%s);" % [pad, name, names.get(up, "root")])
		if cls != "":
			out.append("%sif (owned) %s.Add(Owner { player = owner });" % [pad, name])
		for p in _parts(n):
			out.append("%sSpawn(Box3D.Part { of = %s }, %s, GodotPart { root = root, node = -1 });" % [pad, name, ", ".join(p)])
	for j in joints:
		_joint(j, bodies, path, out, pad)
	scenes[i]["parts"] = shown
	if not out.is_empty():
		_parted = true
	return out


# What the runner hears of Purr's own events, as predicted and as verified, for this machine's code: players joining
# and leaving (Simulated.player_joined / player_left) and a simulated node's entity made and destroyed (its spawned /
# destroyed). An entity's own as predicted is the match's where it has a `with` filter, the local world's without:
# one each for the main scene's nodes and the scenes code instantiates, where the game has them.
func _heard_taps() -> void:
	_emit("\n// What this machine's code hears of Purr's own events (the runner's signals)", "", 0)
	for e in ["PlayerJoined", "PlayerLeft", "Spawned", "Destroyed", "Shown", "Hidden"]:
		if e in ["Spawned", "Destroyed", "Shown", "Hidden"]:
			if not nodes.is_empty():
				_emit("[Embed] local event(%s heard) PurrEmbed_%s_GodotSource(with GodotSource) { }" % [e, e], "", 0)
			if not _spawned.is_empty():
				_emit("[Embed] local event(%s heard) PurrEmbed_%s_GodotScene(with GodotScene) { }" % [e, e], "", 0)
			if _parted:
				_emit("[Embed] local event(%s heard) PurrEmbed_%s_GodotPart(with GodotPart) { }" % [e, e], "", 0)
		else:
			_emit("[Embed] local event(%s heard) PurrEmbed_%s() { }" % [e, e], "", 0)
		_emit("[Embed] local event(verified %s heard) PurrEmbed_%s_Verified() { }" % [e, e], "", 0)


# A CharacterBody2D's state and Godot's move_and_slide, as the match has them (notes/godot/physics2d.md, Characters):
# its shape cast along its velocity by the tick's length, stopped where it meets something its mask has, slid along
# that, up to `slides` times, each hit a floor, a wall or a ceiling by floor_max_angle against up_direction; kept on
# the floor it stood on (floor_snap_length) while it doesn't go up. Box2D's cast stops a slop short of what it meets
# (0.005 m) and says nothing of which way out where it starts that close, so a character is kept two slops away
# (Provisional: Godot's keeps safe_margin, 0.08 pixels). The body is Box2D's kinematic one, given the speed that takes
# it where the casts said over the step, so it pushes what it walks into; still after the step (Godot_CharacterStill).
func _character_code() -> void:
	var slop := 0.005 * PIXELS_PER_METER
	_emit("""
// A CharacterBody2D's velocity, Godot's move_and_slide settings, the shape it's cast as and what its last move met
component GodotCharacter2D
{
    float2 velocity;
    float2 up = float2(0.0, -1.0);
    float floorMaxAngle = 0.785398;
    float snap = 1.0;
    float margin = 0.08;
    int slides = 4;
    bool stopOnSlope = true;
    int shape; // 0 a rectangle (size, offset), 1 a circle (radius, offset), 2 a capsule (a, b, radius)
    float2 size;
    float2 offset;
    float radius;
    float2 a;
    float2 b;
    bool onFloor;
    bool onWall;
    bool onCeiling;
    float2 floorNormal;
    float2 wallNormal;
}

// A character moves only by move_and_slide, in the tick it's called
[After(Box2D.PhysicsStages.Step)]
system Godot_CharacterStill(mut Box2D.Body body, with GodotCharacter2D)
{
    body.velocity = float2(0.0, 0.0);
}

namespace Godot.Characters
{
    bool CastCharacter(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 from, float2 motion, out Box2D.RayHit hit, Box2D.QueryFilter filter)
    {
        if (c.shape == 1) return physics.Cast(Box2D.Circle { radius = c.radius, offset = c.offset }, from, body.angle, from + motion, out hit, body, false, filter);
        if (c.shape == 2) return physics.Cast(Box2D.Capsule { a = c.a, b = c.b, radius = c.radius }, from, body.angle, from + motion, out hit, body, false, filter);
        return physics.Cast(Box2D.Box { size = c.size, offset = c.offset }, from, body.angle, from + motion, out hit, body, false, filter);
    }

    bool MoveAndSlide(Box2D.Physics physics, mut Box2D.Body body, mut GodotCharacter2D c, float dt, Box2D.QueryFilter filter = default)
    {
        float slop = %s;
        float gap = %s;
        float floor = Math.Cos(c.floorMaxAngle) - 0.0001;
        bool was = c.onFloor;
        c.onFloor = false;
        c.onWall = false;
        c.onCeiling = false;
        mut bool collided = false;
        mut float2 at = body.position;
        mut float2 motion = c.velocity * dt;
        for (mut int i = 0; i < c.slides; i++)
        {
            if (Math.LengthSq(motion) < 0.000001) break;
            bool met = CastCharacter(physics, body, c, at, motion, out var hit, filter);
            if (!met)
            {
                at += motion;
                break;
            }
            collided = true;
            if (Math.LengthSq(hit.normal) < 0.5)
            {
                // It starts as close as a slop to something (placed touching it): out along up, and on
                at += c.up * gap;
                continue;
            }
            float2 n = hit.normal;
            at += motion * hit.fraction + n * (gap - slop);
            mut float2 rest = motion * (1.0 - hit.fraction);
            float up = Math.Dot(n, c.up);
            if (up >= floor)
            {
                c.onFloor = true;
                c.floorNormal = n;
                // What pulls it down doesn't slide it down a floor
                if (c.stopOnSlope && Math.Dot(rest, c.up) < 0.0) rest -= c.up * Math.Dot(rest, c.up);
            }
            else if (-up >= floor)
            {
                c.onCeiling = true;
            }
            else
            {
                c.onWall = true;
                c.wallNormal = n;
            }
            motion = rest - n * Math.Dot(rest, n);
            float into = Math.Dot(c.velocity, n);
            if (into < 0.0) c.velocity -= n * into;
        }
        // On the floor it stood on, while it doesn't go up: down to it by as much as floor_snap_length
        if (!c.onFloor && was && Math.Dot(c.velocity, c.up) <= 0.0)
        {
            float2 down = c.up * -(c.snap + gap);
            bool met = CastCharacter(physics, body, c, at, down, out var under, filter);
            if (met && Math.Dot(under.normal, c.up) >= floor)
            {
                at += down * under.fraction + under.normal * (gap - slop);
                c.onFloor = true;
                c.floorNormal = under.normal;
            }
        }
        body.velocity = (at - body.position) / dt;
        return collided;
    }
}""".replace("\r", "") % [_float(slop), _float(2.0 * slop)], "", 0)   # (a checkout's line ends aren't the text's)


func _godot_helpers() -> void:
	if _helpers_used.is_empty():
		return
	_emit("\n// What the scripts call of Godot's nodes, on another entity\nnamespace Godot\n{", "", 0)
	if _helpers_used.has("AuthorityOf"):
		_emit("    PlayerID AuthorityOf(World world, Entity e)\n    {\n        if (world.TryGet<Owner>(e, out var o)) return o.player;\n        return default;\n    }", "", 0)
	if _helpers_used.has("IsDynamic"):
		_emit("    bool IsDynamic(World world, Entity e)\n    {\n        return world.TryGet<%s.Body>(e, out var b) && b.type == %s.BodyType.Dynamic;\n    }" % [box(), box()], "", 0)
	# Another 2D node's place and turn: its body's, in the world (zero once it's gone)
	if _helpers_used.has("PositionOf2D"):
		_emit("    float2 PositionOf2D(World world, Entity e)\n    {\n        if (world.TryGet<Box2D.Body>(e, out var b)) return b.position;\n        return default;\n    }", "", 0)
	if _helpers_used.has("AngleOf2D"):
		_emit("    float AngleOf2D(World world, Entity e)\n    {\n        if (world.TryGet<Box2D.Body>(e, out var b)) return b.angle;\n        return 0.0;\n    }", "", 0)
	# Another node's place: a body's is its body's (in the world), any other's its Transform's, the world's through
	# LocalToWorld (its parents' too)
	var places := {"PositionOf": ["float3", "position", "if (world.Has<Transform>(e)) return world.LocalToWorld(e).c3.xyz;"],
		"LocalPositionOf": ["float3", "position", "if (world.TryGet<Transform>(e, out var t)) return t.localPosition;"],
		"RotationOf": ["quaternion", "rotation", "if (world.TryGet<Transform>(e, out var t)) return t.localRotation;"]}
	for name in places:
		if _helpers_used.has(name):
			var p: Array = places[name]
			var body := ("        if (world.TryGet<Box3D.Body>(e, out var b)) return b.%s;\n" % p[1]) if physics else ""
			_emit("    %s %s(World world, Entity e)\n    {\n%s        %s\n        return %s;\n    }" % [
				p[0], name, body, p[2], "quaternion.identity" if p[0] == "quaternion" else "default"], "", 0)
	# Another node's place set: its body's (a body is in the world, under nothing), or its Transform's
	var sets := {"SetPositionOf": ["float3", "position", "position"], "SetLocalPositionOf": ["float3", "position", "localPosition"],
		"SetRotationOf": ["quaternion", "rotation", "localRotation"]}
	for name in sets:
		if _helpers_used.has(name):
			var p: Array = sets[name]
			var body := ("        if (world.Has<Box3D.Body>(e))\n        {\n            world.Edit<Box3D.Body>(e, b) { b.%s = v; }\n            return;\n        }\n" % p[1]) if physics else ""
			_emit("    void %s(mut World world, Entity e, %s v)\n    {\n%s        world.Edit<Transform>(e, t) { t.%s = v; }\n    }" % [name, p[0], body, p[2]], "", 0)
	for key in _calls:
		_emit(_calls[key], "", 0)
	if _helpers_used.has("Impulse"):
		_emit("    void Impulse(mut World world, Entity e, %s impulse)\n    {\n        if (world.Has<%s.Body>(e)) world.Edit<%s.Body>(e, b) { b.impulse += impulse; }\n    }" % ["float2" if flat else "float3", box(), box()], "", 0)
	if not _layer_ops.is_empty():
		_emit("@@layer-filters@@", "", 0)   # Filter(layer, mask, area), written when every layer is known (_resolve_filters)
	_emit("}", "", 0)


## A Godot value as a Purr literal
static func _value(v) -> String:
	match typeof(v):
		TYPE_BOOL: return "true" if v else "false"
		TYPE_INT: return str(v)
		TYPE_FLOAT: return _float(v)
		TYPE_VECTOR2: return "float2(%s, %s)" % [_float(v.x), _float(v.y)]
		TYPE_VECTOR3: return _float3(v)
		TYPE_VECTOR2I: return "int2(%d, %d)" % [v.x, v.y]
		TYPE_VECTOR3I: return "int3(%d, %d, %d)" % [v.x, v.y, v.z]
		TYPE_QUATERNION: return _quat(v)
		TYPE_COLOR: return "Color(%s, %s, %s, %s)" % [_float(v.r), _float(v.g), _float(v.b), _float(v.a)]
	return ""


static func _float2(v: Vector2) -> String:
	return "float2(%s, %s)" % [_float(v.x), _float(v.y)]


static func _float3(v: Vector3) -> String:
	return "float3(%s, %s, %s)" % [_float(v.x), _float(v.y), _float(v.z)]


static func _quat(q: Quaternion) -> String:
	return "quaternion(%s, %s, %s, %s)" % [_float(q.x), _float(q.y), _float(q.z), _float(q.w)]


## A float as Purr reads it back to the same 32-bit value
## (GDScript's float is 64-bit: it's rounded to the 32-bit value the match holds, and written as the shortest text
## that reads back to it)
static func _float(f: float) -> String:
	var s := var_to_str(PackedFloat32Array([f])[0])
	if not ("." in s or "e" in s or "inf" in s or "nan" in s):
		s += ".0"
	return s


# ---------------------------------------------------------------------------
# Godot's InputMap: an action the code reads is a function of the devices

const KEYS := {
	KEY_SPACE: "space", KEY_ENTER: "enter", KEY_KP_ENTER: "numpadEnter", KEY_ESCAPE: "escape", KEY_TAB: "tab",
	KEY_BACKSPACE: "backspace", KEY_INSERT: "insert", KEY_DELETE: "delete", KEY_HOME: "home", KEY_END: "end",
	KEY_PAGEUP: "pageUp", KEY_PAGEDOWN: "pageDown", KEY_UP: "upArrow", KEY_DOWN: "downArrow", KEY_LEFT: "leftArrow",
	KEY_RIGHT: "rightArrow", KEY_SHIFT: "leftShift", KEY_CTRL: "leftCtrl", KEY_ALT: "leftAlt", KEY_CAPSLOCK: "capsLock",
	KEY_MINUS: "minus", KEY_EQUAL: "equals", KEY_BRACKETLEFT: "leftBracket", KEY_BRACKETRIGHT: "rightBracket",
	KEY_BACKSLASH: "backslash", KEY_SEMICOLON: "semicolon", KEY_APOSTROPHE: "quote", KEY_COMMA: "comma",
	KEY_PERIOD: "period", KEY_SLASH: "slash", KEY_QUOTELEFT: "backquote",
	KEY_KP_ADD: "numpadPlus", KEY_KP_SUBTRACT: "numpadMinus", KEY_KP_MULTIPLY: "numpadMultiply",
	KEY_KP_DIVIDE: "numpadDivide", KEY_KP_PERIOD: "numpadPeriod",
}
const JOY_BUTTONS := {JOY_BUTTON_A: "buttonSouth", JOY_BUTTON_B: "buttonEast", JOY_BUTTON_X: "buttonWest",
	JOY_BUTTON_Y: "buttonNorth", JOY_BUTTON_LEFT_SHOULDER: "leftShoulder", JOY_BUTTON_RIGHT_SHOULDER: "rightShoulder",
	JOY_BUTTON_LEFT_STICK: "leftStickButton", JOY_BUTTON_RIGHT_STICK: "rightStickButton", JOY_BUTTON_START: "start",
	JOY_BUTTON_BACK: "select", JOY_BUTTON_DPAD_UP: "dpad.up", JOY_BUTTON_DPAD_DOWN: "dpad.down",
	JOY_BUTTON_DPAD_LEFT: "dpad.left", JOY_BUTTON_DPAD_RIGHT: "dpad.right"}
const MOUSE_BUTTONS := {MOUSE_BUTTON_LEFT: "left", MOUSE_BUTTON_RIGHT: "right", MOUSE_BUTTON_MIDDLE: "middle",
	MOUSE_BUTTON_XBUTTON1: "back", MOUSE_BUTTON_XBUTTON2: "forward"}


## Purr's name of a Godot key (purr/devices.h, PURR_KEYBOARD_KEYS), "" for one it hasn't
static func key_name(key: int) -> String:
	if key >= KEY_A and key <= KEY_Z:
		return char(key + 32)
	if key >= KEY_0 and key <= KEY_9:
		return "digit%d" % (key - KEY_0)
	if key >= KEY_F1 and key <= KEY_F12:
		return "f%d" % (key - KEY_F1 + 1)
	if key >= KEY_KP_0 and key <= KEY_KP_9:
		return "numpad%d" % (key - KEY_KP_0)
	return KEYS.get(key, "")


## The Purr name of an action's functions
func use_action(name: String) -> String:
	_input_used[name] = true
	return "Godot.Actions." + _ident(name)


static func _ident(name: String) -> String:
	var out := ""
	for ch in name:
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" \
			else "__%04X" % ch.unicode_at(0)
	return out if out != "" and not (out[0] >= "0" and out[0] <= "9") else "_" + out


## An action's deadzone as the InputMap has it (Godot's default, 0.5, for one that says none)
func action_deadzone(name: String) -> float:
	var action = _action_map.get(name, [])
	return float(action.get("deadzone", 0.5)) if action is Dictionary else 0.5


func _actions(actions: Dictionary) -> void:
	if _vector_used:
		_emit("\n// Input.get_vector's, as Godot's: nothing inside the deadzone's circle, the stick's length from there to the\n// end, and as long as a stick's at the most\nnamespace Godot\n{", "", 0)
		_emit("    float2 Vector(float2 v, float deadzone)\n    {\n        float length = Math.Length(v);\n        if (length <= deadzone) return float2(0.0, 0.0);\n        if (length > 1.0) return v / length;\n        return v * ((length - deadzone) / (1.0 - deadzone) / length);\n    }\n}", "", 0)
	var axes_used := false
	for name in _input_used:
		var held := PackedStringArray()
		var down := PackedStringArray()
		var up := PackedStringArray()
		var axes := PackedStringArray()   # each stick or trigger direction's raw value, 0 to 1 that way
		# An action is {deadzone, events} as Project Settings keeps it, or its events alone
		var action = actions.get(name, [])
		var events: Array = action.get("events", []) if action is Dictionary else action
		var deadzone := _float_text(minf(float(action.get("deadzone", 0.5)) if action is Dictionary else 0.5, 0.99))
		for ev in events:
			if ev is InputEventJoypadMotion and JOY_AXES.has(ev.axis) and ev.axis_value != 0.0:
				var a: Array = JOY_AXES[ev.axis]
				# Godot's stick y is down and Purr's up; a trigger is pulled one way
				var sign: float = (1.0 if ev.axis_value > 0.0 else -1.0) * a[1]
				if a[2] and sign < 0.0:
					continue
				axes.append("%sdevices.gamepad.%s" % ["-" if sign < 0.0 else "", a[0]])
				continue
			var path := ""
			if ev is InputEventKey:
				var k: String = key_name(ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode)
				if k != "":
					path = "devices.keyboard." + k
			elif ev is InputEventMouseButton and MOUSE_BUTTONS.has(ev.button_index):
				path = "devices.mouse." + MOUSE_BUTTONS[ev.button_index]
			elif ev is InputEventJoypadButton and JOY_BUTTONS.has(ev.button_index):
				path = "devices.gamepad." + JOY_BUTTONS[ev.button_index]
			if path != "":
				held.append(path + ".pressed")
				down.append(path + ".down")
				up.append(path + ".up")
		var buttons := " || ".join(held) if not held.is_empty() else "false"
		var all_held := held.duplicate()
		var strength := "Held(devices) ? 1.0 : 0.0"
		var raw_strength := "%s ? 1.0 : 0.0" % buttons   # Godot's raw strength: no deadzone, for get_vector's own
		if not axes.is_empty():
			axes_used = true
			strength = "%s ? 1.0 : 0.0" % buttons
			for raw in axes:
				all_held.append("Godot.AxisHeld(%s, %s)" % [raw, deadzone])
				strength = "Math.Max(%s, Godot.Axis(%s, %s))" % [strength, raw, deadzone]
				raw_strength = "Math.Max(%s, Math.Clamp(%s, 0.0, 1.0))" % [raw_strength, raw]
		_emit("\n// The project's InputMap action \"%s\", as Godot's Input reads it\nnamespace Godot.Actions.%s\n{" % [name, _ident(name)], "", 0)
		_emit("    bool Held(Devices devices) { return %s; }" % (" || ".join(all_held) if not all_held.is_empty() else "false"), "", 0)
		_emit("    bool Down(Devices devices) { return %s; }" % (" || ".join(down) if not down.is_empty() else "false"), "", 0)
		_emit("    bool Up(Devices devices) { return %s; }" % (" || ".join(up) if not up.is_empty() else "false"), "", 0)
		_emit("    float Strength(Devices devices) { return %s; }" % strength, "", 0)
		_emit("    float Raw(Devices devices) { return %s; }\n}" % raw_strength, "", 0)
	if axes_used:
		_emit("\n// A stick's or a trigger's direction of an action, as Godot's Input reads it: held past the action's deadzone, and\n// its strength from there to the end\nnamespace Godot\n{", "", 0)
		_emit("    bool AxisHeld(float raw, float deadzone) { return raw > 0.0 && raw >= deadzone; }", "", 0)
		_emit("    float Axis(float raw, float deadzone) { return AxisHeld(raw, deadzone) ? Math.Clamp((raw - deadzone) / (1.0 - deadzone), 0.0, 1.0) : 0.0; }\n}", "", 0)


## Godot's JoyAxis: [Purr's gamepad value, 1 or -1 to turn Godot's way into Purr's, a trigger (pulled one way)]
const JOY_AXES := {JOY_AXIS_LEFT_X: ["leftStick.x", 1.0, false], JOY_AXIS_LEFT_Y: ["leftStick.y", -1.0, false],
	JOY_AXIS_RIGHT_X: ["rightStick.x", 1.0, false], JOY_AXIS_RIGHT_Y: ["rightStick.y", -1.0, false],
	JOY_AXIS_TRIGGER_LEFT: ["leftTrigger", 1.0, true], JOY_AXIS_TRIGGER_RIGHT: ["rightTrigger", 1.0, true]}


## A float as Purr writes one: 0.2, 1.0
static func _float_text(v: float) -> String:
	var s := str(snappedf(v, 0.0001))
	return s if "." in s else s + ".0"
