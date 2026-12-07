## Lowers a game's simulated GDScript to the Purr language, as the Unity package's analyzer lowers C#: a script that
## extends one of the Simulated bases (SimulatedIdentity, SimulatedRigidBody3D, SimulatedAnimatableBody3D,
## SimulatedArea3D) is a component (its typed fields) and the code that runs in the match (`_tick`, `_spawned`, the
## handlers of its signals, its helpers and `@rpc` functions); the main scene's nodes that carry one, and its static
## bodies, are the match's entities as the scene places them. What it can't lower is an error at the script's own line
## that says what to write instead. notes/godot/gdscript.md says what's taken.
@tool
class_name PurrLower
extends RefCounted

## The Simulated bases, and the physics body each node of one is: "" none (a Transform), or Box3D's
const BASES := {"SimulatedIdentity": "", "SimulatedRigidBody3D": "Dynamic", "SimulatedAnimatableBody3D": "Kinematic",
	"SimulatedArea3D": "Area"}

## [{file, line, col, code, message}]: what's wrong, at the scripts' lines (1-based)
var errors: Array[Dictionary] = []
## The Purr written, and where each of its lines came from: lines[i] (1-based i - 1) = {file, line}
var text := ""
var lines: Array = []
## The main scene's nodes the entities stand for, by GodotSource.node: [{path, class}]
var nodes: Array[Dictionary] = []
## The scenes code instantiates, by GodotScene.scene: [{path, class}]
var scenes: Array[Dictionary] = []
## Whether the game has physics bodies: its purr.packages lists box3d
var physics := false
## Reads a PackedScene for the lowering: res:// path -> the node description PurrBuild makes of its root
## ({class, fields, position, rotation, scale, body}), or {} where it can't. The build sets it.
var scene_reader: Callable
## Godot's gravity, down, in meters a second squared (Project Settings > Physics > 3D)
var gravity := 9.8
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
var _helpers_used := {}  # Godot.<name> helpers the code calls
var _scene_index := {}   # res:// path: its index in scenes
var _scene_info: Array = []   # scenes' root descriptions, by index
var _spawned := {}       # class: {file, line, col} of the first instantiate() of it
var _needs := {}         # "<Class>.<func>": what a helper needs from its caller (PurrLowerCtx.Needs)
var _super_targets := {} # "<Class>.<func>": an ancestor's `_tick`... a child calls with `super`, written as a helper too
var _filters := {}       # "<layer>:<mask>:<area>" of each body: its bit in Box3D's categories, in the order met


# ---------------------------------------------------------------------------
# The whole game

## `scripts`: [{path, text}]; `scene`: the main scene's nodes the match has (PurrBuild's descriptions: simulated
## nodes with their class, static bodies with none); `actions`: Godot's InputMap, {name: {deadzone, events}}
func lower(scripts: Array, scene: Array, actions: Dictionary, title: String) -> bool:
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
	_emit("// Generated from the project's simulated GDScript by Purr's Godot addon. Do not edit: edit the scripts.", "", 0)
	_emit("settings { title = \"%s\"; tickRate = %d; maxPlayers = 4; }" % [_escape(title), Engine.physics_ticks_per_second if Engine.physics_ticks_per_second > 0 else 30], "", 0)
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
	"SimulatedArea3D", "PhysicsBody3D", "RigidBody3D", "CollisionObject3D", "Area3D", "StaticBody3D", "AnimatableBody3D"]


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
				_error(f.line, 1, "PGD0052", "`%s` is a physics body's signal, and %s extends SimulatedIdentity: extend SimulatedArea3D, SimulatedRigidBody3D or SimulatedAnimatableBody3D to be touched." % [f.name, info.name])
			else:
				_handler(info, f, "Box3D.Touched" if sig == "body_entered" else "Box3D.Parted", "t", ["other"])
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
		var xf := "Box3D.Body body" if BASES[info.base] != "" else "Transform transform"
		out.append(("mut " if n.xf == 2 else "") + xf)
	if n.time:
		out.append("Time time")
	if n.devices:
		out.append("Devices devices")
	if n.world > 0:
		out.append(("mut " if n.world == 2 else "") + "World world")
	if n.physics:
		out.append("Box3D.Physics physics")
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
	if n.time:
		out.append("time")
	if n.devices:
		out.append("devices")
	if n.world > 0:
		out.append("world")
	if n.physics:
		out.append("physics")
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
	var before := "[Before(Box3D.PhysicsStages.Step)]\n" if physics else ""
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
		if event.begins_with("Box3D."):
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
	if n.xf > 0 or (n.comp == 2 and n.world > 0):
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
		params += ", mut Box3D.Physics physics"
	_emit("\nevent(EarlySpawned) FillMain(%s)\n{" % params, "", 0)
	if physics:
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
		var parts := _place(n, _float3(n.position), _quat(n.rotation))
		if parts.is_empty():
			continue
		if cls != "":
			if not _classes.has(cls):
				continue
			parts.append_array(_chain_values(cls, n.fields))
		var up: Dictionary = spawned.get(n.get("parent", ""), {})
		if cls != "" or n.body.type != "Static":
			# A body that moves is shown by its node, with a script or none; a nested node by its place under its parent's
			parts.append("GodotSource { node = %d }" % nodes.size())
			nodes.append({"path": n.path, "class": cls, "parent": up.get("node", -1)})
		var extra := _parts(n)
		var name := ""
		if not n.get("body", {}).is_empty() and (not extra.is_empty() or joined.has(n.path)):
			name = "body_%d" % i
			bodies[n.path] = {"name": name, "node": n}
		elif above.has(n.path) or not up.is_empty():
			name = "node_%d" % i
		if above.has(n.path):
			spawned[n.path] = {"name": name, "node": nodes.size() - 1}
		_emit("    %sSpawn(%s); // %s" % ["var %s = " % name if name != "" else "", ", ".join(parts), n.path], "", 0)
		if not up.is_empty():
			_emit("    %s.SetParent(%s); // where it is, under %s" % [name, up.name, n.parent], "", 0)
		for p in extra:
			_emit("    Spawn(Box3D.Part { of = %s }, %s);" % [name, ", ".join(p)], "", 0)
	for j in joints:
		_joint(j, bodies)
	_emit("}", "", 0)


# A Joint3D of the main scene: an entity with Box3D.Joint and the joint of its kind, its frame in each body's (Godot's
# hinge turns about its z and its slider moves along its x, as Box3D's revolute and prismatic joints do); a joint to
# the world (a node left empty) is to a static body of its own where the joint is
func _joint(j: Dictionary, bodies: Dictionary) -> void:
	var d: Dictionary = j.joint
	var kinds := {"Pin": "SphericalJoint", "Hinge": "RevoluteJoint", "Slider": "PrismaticJoint"}
	_file = ProjectSettings.get_setting("application/run/main_scene", "")
	if not kinds.has(d.kind):
		_error(0, 0, "PGD0075", "%s is a %s, which the match doesn't join yet: use a PinJoint3D, a HingeJoint3D or a SliderJoint3D." % [j.path, d.kind])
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
	var names := []
	var frames := []
	for k in 2:
		var e: Dictionary = ends[k]
		if e.is_empty():
			var name := "world_%s" % j.path.validate_node_name().replace("/", "_")
			_emit("    var %s = Spawn(Box3D.Body { type = Box3D.BodyType.Static, position = %s }); // %s's world" % [name, _float3(at), j.path], "", 0)
			names.append(name)
			frames.append("anchor%s = float3(0.0, 0.0, 0.0), rotation%s = %s" % ["AB"[k], "AB"[k], _quat(turn)])
			continue
		var rot: Quaternion = e.node.rotation
		names.append(e.name)
		frames.append("anchor%s = %s, rotation%s = %s" % ["AB"[k], _float3(rot.inverse() * (at - (e.node.position as Vector3))), "AB"[k], _quat(rot.inverse() * turn)])
	var joint := "Box3D.Joint { a = %s, b = %s, %s, %s%s }" % [names[0], names[1], frames[0], frames[1], ", collideConnected = true" if d.collide else ""]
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
	_emit("    Spawn(%s, Box3D.%s { %s }); // %s" % [joint, kinds[d.kind], ", ".join(settings), j.path], "", 0)


## The components that place a node: its body and shapes, or its Transform; [] for a node that's neither
func _place(n: Dictionary, position: String, rotation: String) -> Array:
	var body: Dictionary = n.get("body", {})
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


## The shapes of a node's body past its first of a kind, each the components of a Box3D.Part's entity but its `Part`
func _parts(n: Dictionary) -> Array:
	return _shapes(n).slice(1)


# A body's shapes, scaled as the node and the CollisionShape3D are, grouped so that the first group holds one of each
# kind (the body's own: Box3D takes one of each a body) and each group after it one shape (a part)
func _shapes(n: Dictionary) -> Array:
	var body: Dictionary = n.get("body", {})
	var scale: Vector3 = n.get("scale", Vector3.ONE)
	var own := []
	var extra := []
	var kinds := {}
	for s in body.get("shapes", []):
		var k: Vector3 = scale * (s.get("scale", Vector3.ONE) as Vector3)
		var f := PackedStringArray()
		match s.kind:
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
		if body.type == "Area" or s.get("sensor", false):
			f.append("sensor = true")
		var text := "Box3D.%s { %s }" % [s.kind, ", ".join(f)]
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


func _resolve_filters(s: String) -> String:
	var keys := _filters.keys()
	var active := false
	for k in keys:
		active = active or not k.begins_with("1:1:")
	if keys.size() > RAY_BIT:
		_error(0, 0, "PGD0084", "the game's bodies have %d different collision layers and masks (with an Area3D's apart), and the match tells %d apart: give bodies that meet the same things the same layer and mask." % [keys.size(), RAY_BIT])
		return s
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
		var text := (", Box3D.CollisionFilter { category = 0x%x, mask = 0x%x }" % [1 << i, met]) if active else ""
		s = s.replace(", @@filter:%s@@" % keys[i], text)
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
			text = ", Box3D.QueryFilter { category = 0x%x, mask = %s }" % [1 << RAY_BIT, "-1" if all and active else "0x%x" % bits]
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
		for i in scenes.size():
			var info: Dictionary = _scene_info[i]
			if info.get("class", "") != cls:
				continue
			values.append("        if (scene == %d) return %s { %s };" % [i, cls, ", ".join(_field_values(cls, info.get("fields", {})))])
			var parts := _place(info, "position", "rotation")
			parts.append_array(_chain_values(cls, info.get("fields", {})).slice(0, -1))   # its ancestors', as the scene has them
			parts.append("value")
			var owned := parts.duplicate()
			owned.append("Owner { player = owner }")
			owned.append("GodotScene { scene = %d }" % i)
			parts.append("GodotScene { scene = %d }" % i)
			var extra := _parts(info)
			if extra.is_empty():
				spawns.append("        if (scene == %d)\n        {\n            if (owned) { Spawn(%s); return; }\n            Spawn(%s);\n            return;\n        }" % [i, ", ".join(owned), ", ".join(parts)])
				continue
			# A body of several shapes of a kind: its parts, each an entity of its own
			var mine := PackedStringArray()
			var theirs := PackedStringArray()
			for p in extra:
				mine.append("                Spawn(Box3D.Part { of = ownedBody }, %s);" % ", ".join(p))
				theirs.append("            Spawn(Box3D.Part { of = body }, %s);" % ", ".join(p))
			spawns.append("        if (scene == %d)\n        {\n            if (owned)\n            {\n                var ownedBody = Spawn(%s);\n%s\n                return;\n            }\n            var body = Spawn(%s);\n%s\n            return;\n        }" % [
				i, ", ".join(owned), "\n".join(mine), ", ".join(parts), "\n".join(theirs)])
		if spawns.is_empty():
			var site: Dictionary = _spawned[cls]
			_file = site.file
			_error(site.line, site.col, "PGD0063", "this instantiates a %s, and no scene the build found has a %s at its root: set the PackedScene field in the Inspector of a node of the main scene, or preload(\"res://<scene>.tscn\") the scene here." % [cls, cls])
			_file = ""
			continue
		_emit("    %s %s(int scene)\n    {\n%s\n        return %s { };\n    }" % [cls, cls, "\n".join(values), cls], "", 0)
		_emit("    void Spawn%s(int scene, float3 position, quaternion rotation, %s value, bool owned, PlayerID owner)\n    {\n%s\n        Debug.Log($\"Purr: no scene with a %s at its root is number {scene}: set the PackedScene in the Inspector\");\n    }" % [
			cls, cls, "\n".join(spawns), cls], "", 0)
	_emit("}", "", 0)


# What the runner hears of Purr's own events, as predicted and as verified, for this machine's code: players joining
# and leaving (Simulated.player_joined / player_left) and a simulated node's entity made and destroyed (its spawned /
# destroyed). An entity's own as predicted is the match's where it has a `with` filter, the local world's without:
# one each for the main scene's nodes and the scenes code instantiates, where the game has them.
func _heard_taps() -> void:
	_emit("\n// What this machine's code hears of Purr's own events (the runner's signals)", "", 0)
	for e in ["PlayerJoined", "PlayerLeft", "Spawned", "Destroyed"]:
		if e == "Spawned" or e == "Destroyed":
			if not nodes.is_empty():
				_emit("[Embed] local event(%s heard) PurrEmbed_%s_GodotSource(with GodotSource) { }" % [e, e], "", 0)
			if not _spawned.is_empty():
				_emit("[Embed] local event(%s heard) PurrEmbed_%s_GodotScene(with GodotScene) { }" % [e, e], "", 0)
		else:
			_emit("[Embed] local event(%s heard) PurrEmbed_%s() { }" % [e, e], "", 0)
		_emit("[Embed] local event(verified %s heard) PurrEmbed_%s_Verified() { }" % [e, e], "", 0)


func _godot_helpers() -> void:
	if _helpers_used.is_empty():
		return
	_emit("\n// What the scripts call of Godot's nodes, on another entity\nnamespace Godot\n{", "", 0)
	if _helpers_used.has("AuthorityOf"):
		_emit("    PlayerID AuthorityOf(World world, Entity e)\n    {\n        if (world.TryGet<Owner>(e, out var o)) return o.player;\n        return default;\n    }", "", 0)
	if _helpers_used.has("IsDynamic"):
		_emit("    bool IsDynamic(World world, Entity e)\n    {\n        return world.TryGet<Box3D.Body>(e, out var b) && b.type == Box3D.BodyType.Dynamic;\n    }", "", 0)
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
	if _helpers_used.has("Impulse"):
		_emit("    void Impulse(mut World world, Entity e, float3 impulse)\n    {\n        if (world.Has<Box3D.Body>(e)) world.Edit<Box3D.Body>(e, b) { b.impulse += impulse; }\n    }", "", 0)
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


func _actions(actions: Dictionary) -> void:
	if _vector_used:
		_emit("\n// Input.get_vector's: as long as a stick's at the most, as Godot's\nnamespace Godot\n{\n    float2 Vector(float2 v) { return Math.LengthSq(v) > 1.0 ? Math.Normalize(v) : v; }\n}", "", 0)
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
		if not axes.is_empty():
			axes_used = true
			strength = "%s ? 1.0 : 0.0" % buttons
			for raw in axes:
				all_held.append("Godot.AxisHeld(%s, %s)" % [raw, deadzone])
				strength = "Math.Max(%s, Godot.Axis(%s, %s))" % [strength, raw, deadzone]
		_emit("\n// The project's InputMap action \"%s\", as Godot's Input reads it\nnamespace Godot.Actions.%s\n{" % [name, _ident(name)], "", 0)
		_emit("    bool Held(Devices devices) { return %s; }" % (" || ".join(all_held) if not all_held.is_empty() else "false"), "", 0)
		_emit("    bool Down(Devices devices) { return %s; }" % (" || ".join(down) if not down.is_empty() else "false"), "", 0)
		_emit("    bool Up(Devices devices) { return %s; }" % (" || ".join(up) if not up.is_empty() else "false"), "", 0)
		_emit("    float Strength(Devices devices) { return %s; }\n}" % strength, "", 0)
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
