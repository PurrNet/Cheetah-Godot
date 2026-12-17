## Lowers a game's simulated GDScript to the Purr language, as the Unity package's analyzer lowers C#: a script that
## extends one of the Simulated bases (SimulatedIdentity, SimulatedRigidBody3D, SimulatedAnimatableBody3D,
## SimulatedArea3D, and their 2D counterparts) is a component (its typed fields) and the code that runs in the match
## (functions bound in `_ready` with `Simulated.on(...)` and `Simulated.command(...)`, plus its helpers); the main
## scene's nodes that carry one, and its static bodies, are the match's entities as the scene places them. What it can't
## lower is an error at the script's own line that says what to write instead. notes/godot/gdscript.md says what's taken.
@tool
class_name PurrLower
extends RefCounted

## The Simulated bases, and the physics body each node of one is: "" none (a Transform), or Box3D's (Box2D's for the
## 2D ones: FLAT_BASES)
const BASES := {"SimulatedIdentity": "", "SimulatedIdentity2D": "", "SimulatedComponent": "", "SimulatedRigidBody3D": "Dynamic", "SimulatedAnimatableBody3D": "Kinematic",
	"SimulatedCharacterBody3D": "Character", "SimulatedArea3D": "Area", "SimulatedRigidBody2D": "Dynamic", "SimulatedAnimatableBody2D": "Kinematic",
	"SimulatedCharacterBody2D": "Character", "SimulatedArea2D": "Area"}
const FLAT_BASES := ["SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D"]
## Body base types a `SimulatedSystem` static function parameter may name directly (`body: SimulatedRigidBody3D`, etc.)
const SYSTEM_BODY_BASES := {
	"SimulatedRigidBody3D": "SimulatedRigidBody3D", "RigidBody3D": "SimulatedRigidBody3D",
	"SimulatedAnimatableBody3D": "SimulatedAnimatableBody3D", "AnimatableBody3D": "SimulatedAnimatableBody3D",
	"SimulatedCharacterBody3D": "SimulatedCharacterBody3D", "CharacterBody3D": "SimulatedCharacterBody3D",
	"SimulatedArea3D": "SimulatedArea3D", "Area3D": "SimulatedArea3D",
	"SimulatedRigidBody2D": "SimulatedRigidBody2D", "RigidBody2D": "SimulatedRigidBody2D",
	"SimulatedAnimatableBody2D": "SimulatedAnimatableBody2D", "AnimatableBody2D": "SimulatedAnimatableBody2D",
	"SimulatedCharacterBody2D": "SimulatedCharacterBody2D", "CharacterBody2D": "SimulatedCharacterBody2D",
	"SimulatedArea2D": "SimulatedArea2D", "Area2D": "SimulatedArea2D",
}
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
## Direct `SimulatedComponent` child nodes of main-scene entities: [{path, class, owner_id}]
var components: Array[Dictionary] = []
## The scenes code instantiates, by GodotScene.scene: [{path, class, parts, components}], `parts` the nodes under its
## root the runner shows, by GodotPart.node: [{path, class, parent (its index there, -1 for the root)}]
var scenes: Array[Dictionary] = []
## Whether the game has physics bodies: its purr.packages lists box3d
var physics := false
## Whether the game uses packages/geometry (`Geometry.Mesh`, `Geometry.Bounds`)
var uses_geometry := false
## Whether the game uses packages/navigation (`Navigation.NavMesh`, `Navigation.PathStatus`)
var uses_navigation := false
## Whether the game uses packages/chunks (`Chunks.*`)
var uses_chunks := false
## Whether the game uses direct Visibility state hiding (`Visibility.*`)
var uses_visibility := false
## Whether the game uses packages/behaviortrees (`BehaviorTree`, `BehaviorStatus`)
var uses_behaviortrees := false
## Whether the game uses packages/animator (`PurrAnimator`)
var uses_animator := false
## Reads a PackedScene for the lowering: res:// path -> the node description PurrBuild makes of its root
## ({class, fields, position, rotation, scale, body}), or {} where it can't. The build sets it.
var scene_reader: Callable
## Godot's gravity, down, in meters a second squared (Project Settings > Physics > 3D)
var gravity := 9.8
## Godot's 2D gravity, in pixels a second squared, its way (Project Settings > Physics > 2D)
var gravity_2d := Vector2(0.0, 980.0)
## Whether the game's physics is 2D (Box2D's): its bodies are Godot's 2D ones. A game is one or the other.
var flat := false
## Whether a player takes the match over when its host leaves (Project Settings > Cheetah > Host Migration)
var host_migration := false
## Most players a match takes (Project Settings > Cheetah > Max Players; Provisional)
var max_players := 4
## Historical collider query window in seconds (Project Settings > Cheetah > Max Rewind; 0 disables history)
var max_rewind := 0.0
## Compiled view lambdas for godot.json: {"Godot.Views.V0": {fn, params, body, verified}}
var views := {}
var system_views := []
## The events autoloads, scripts that extend SimulatedEvents: [{path, text, autoload}], `autoload` the name Project
## Settings gives it ("" where it isn't one). Their signals are events of the whole match. The build sets it.
var events_scripts: Array = []

var _changed_taps: Dictionary = {} # key -> "[Embed] local event(...) ... { }"

var _out: PackedStringArray = []
var _from: Array = []
var _file := ""
var shared_types := {}
var shared_helpers := {}
var _classes := {}       # name: {name, file, line, base, fields, local_fields, statics, local_statics, signals, funcs, consts, enums, parent, chain, overridden, copies, bindings, commands, bound_sim, bound_local, cmd_names}
var _systems := {}       # SimulatedSystem name: {name, file, line, consts, enums, signals, funcs, bindings, bound_sim, called_helpers}
var _enums := {}         # "<Class>.<Enum>": {purr, owner, name, members: {name: int}, order: [{name, value}], file, line}
var _cur_class := ""
var _signals := {}       # name: {params, file, line}, and `world`: the events autoload's name, for one of the match's
var _after_physics := {} # Purr tick system name explicitly or transitively after Stages.PHYSICS
var _autoloads := {}     # an events autoload's name: true
var _input_used := {}    # Godot action names the code reads: their functions are written once
var _vector_used := false
var _carries := false    # a body has a simulated node nested under it
var _parted := false     # a scene code instantiates has nodes under its root that the runner shows (GodotPart)
var _ids := {}           # the main scene's nodes' numbers (_node_id) given so far
var _listed: Array = []  # the main scene's nodes the match has: [{id, lines (its Spawn, where Godot_Refill may add it)}]
var _action_map := {}    # the InputMap as lower() was handed it: {name: {deadzone, events}}
var _helpers_used := {}  # Godot.<name> helpers the code calls
var _asked := {}  # What the code reads of its characters' moves (PurrLowerCtx.COLLIDES): they keep nothing else of them
var _extra_helpers := {} # generated typed helper bodies in namespace Godot (MapKeys_*, PopBack_*, Reverse_*, ToInt, ToFloat)
var _scene_index := {}   # res:// path: its index in scenes
var _scene_info: Array = []   # scenes' root descriptions, by index
var _spawned := {}       # class: {file, line, col} of the first instantiate() of it
var _needs := {}         # "<Class>.<func>": what a helper needs from its caller (PurrLowerCtx.Needs)
var _super_targets := {} # "<Class>.<func>": an ancestor's handler a child calls with `super`, written as a helper too
var _filters := {}       # "<layer>:<mask>:<area>" of each body: its bit in Box3D's categories, in the order met
var _layer_ops := []     # what code does to a body's layer or mask: {field, op ("set", "on", "off"), value, area}
var _calls := {}         # "<Class>.<helper>": Godot.Call_<Class>_<helper>, a helper called on another node (PurrLowerCtx._call_on)
var _class_masks := {}   # a 2D class: the collision mask of the first node of it the build met (move_and_slide's)
var _characters := {}    # a 2D character's class: its shape for move_and_slide, {kind, ...}, or {} where it has none to cast
var _view_events: Array = []  # [{name, fields: [{name, purr}], file, line}] for namespace Godot.Views
var _time_scaled := false     # true when any simulated function assigns Match.time_scale
var _tick_entries: Array = [] # [{cls, fn, sys_name, early, late}] for Stages.TICK and class tick ordering
var _event_entries := {}      # purr_event: [{cls, fn, sys_name}] for event handler ordering
var _behavior_trees := {}     # "<Class>.<field>": {cls, field, holder, param, run, build_ops, leaves, used, file, line}
var _behavior_agent_classes := {} # cls: true (classes that have a BehaviorTree and need BehaviorTrees.Agent)
var _animator_classes := {}       # cls: true (classes that declare a PurrAnimator field and need Animator.Animated)
var _animator_triggers := {}      # param name passed to set_trigger("...")
var _baked_animators := {}        # ctrl.purr_name -> controller desc from PurrBuildAnimator.describe


## The physics package's namespace: Box2D for a 2D game, Box3D for a 3D one
func box() -> String:
	return "Box2D" if flat else "Box3D"


# ---------------------------------------------------------------------------
# The whole game

## `scripts`: [{path, text}]; `scene`: the main scene's nodes the match has (PurrBuild's descriptions: simulated
## nodes with their class, static bodies with none); `actions`: Godot's InputMap, {name: {deadzone, events}}
func lower(scripts: Array, scene: Array, actions: Dictionary, title: String) -> bool:
	_changed_taps.clear()
	_enums.clear()
	_cur_class = ""
	_action_map = actions
	var parsed := []
	# Pre-scan class names, extends and `_ready` simulated bindings so child scripts parse overridden simulated funcs
	var pre_name := {}
	var pre_ext := {}
	var pre_bound := {}
	var name_re := RegEx.create_from_string("(?m)^class_name\\s+(\\w+)")
	var ext_re := RegEx.create_from_string("(?m)^extends\\s+(?:\"([^\"]+)\"|(\\w+))")
	for s in scripts:
		var nm := name_re.search(s.text)
		var cname: String = nm.get_string(1) if nm != null else PurrGDParser._pascal(s.path.get_file().get_basename())
		pre_name[s.path] = cname
		var em := ext_re.search(s.text)
		if em != null:
			pre_ext[s.path] = em.get_string(1) if em.get_string(1) != "" else em.get_string(2)
		else:
			pre_ext[s.path] = ""
		pre_bound[cname] = PurrGDParser.quick_bound_names(s.text)
	var cname_to_parent := {}
	for s in scripts:
		var cname: String = pre_name[s.path]
		var ext: String = pre_ext[s.path]
		if pre_name.has(ext):
			ext = pre_name[ext]
		cname_to_parent[cname] = ext
	for s in scripts:
		_file = s.path
		var inherited := {}
		var cur: String = cname_to_parent.get(pre_name[s.path], "")
		var guard := 0
		while cur != "" and pre_bound.has(cur) and guard < 32:
			inherited.merge(pre_bound[cur])
			cur = cname_to_parent.get(cur, "")
			guard += 1
		var c := PurrGDParser.new().parse(s.text, s.path, inherited)
		for e in c.errors:
			errors.append(e)
		if c.errors.is_empty():
			parsed.append(c)
	# Stop before declaring/lowering if any script failed to parse, so one parse error doesn't drop a class from
	# `_classes` and cascade into misleading unknown-class errors in other scripts.
	if not errors.is_empty():
		return false
	# Parents before their children (`extends Enemy`, `extends "res://enemy.gd"`), whatever the files' order
	var by_file := {}
	for c in parsed:
		by_file[c.file] = c
	for c in parsed:
		if c.get("extends_path", "") != "" and by_file.has(c.extends_path):
			c.extends = by_file[c.extends_path].name
	var ordered := []
	var system_scripts := []
	var waiting := parsed.duplicate()
	for c in waiting.duplicate():
		if c.extends == "SimulatedSystem":
			_file = c.file
			_declare_system(c)
			system_scripts.append(c)
			waiting.erase(c)
	var declared := true
	while declared:
		declared = false
		for c in waiting.duplicate():
			if BASES.has(c.extends) or _classes.has(c.extends):
				_file = c.file
				_declare(c)
				ordered.append(c)
				waiting.erase(c)
				declared = true
	for c in ordered:
		_file = c.file
		_cur_class = c.name
		_declare_signals(c)
	_cur_class = ""
	_declare_world_signals()
	_discover_behavior_trees(ordered)
	for n in scene:
		if n.get("body", {}).size() > 0:
			physics = true
	for name in _classes:
		if BASES[_classes[name].base] != "":
			physics = true
	for c in system_scripts:
		var bound_fns := {}
		for b in c.get("bindings", []):
			if b.kind == "on" and b.args.size() >= 2:
				if b.args[1].k == "name":
					bound_fns[b.args[1].id] = true
		for f in c.funcs:
			if not f.read or not bound_fns.has(f.name):
				continue
			for p in f.params:
				if SYSTEM_BODY_BASES.has(p.type):
					physics = true
	_dimensions(scene, system_scripts)
	for c in ordered:
		_file = c.file
		_cur_class = c.name
		_validate_bindings(c)
	for c in system_scripts:
		_file = c.file
		_cur_class = c.name
		_validate_system_bindings(c)
	_cur_class = ""
	_detect_time_scale(ordered, system_scripts)
	_emit("// Generated from the project's simulated GDScript by Purr's Godot addon. Do not edit: edit the scripts.", "", 0)
	_emit("settings { title = \"%s\"; tickRate = %d; maxPlayers = %d;%s%s }" % [_escape(title),
		Engine.physics_ticks_per_second if Engine.physics_ticks_per_second > 0 else 30,
		maxi(max_players, 1),
		" hostMigration = true;" if host_migration else "",
		(" maxRewind = %s;" % _float(max_rewind)) if max_rewind > 0.0 else ""], "", 0)
	_emit("scene Main { }", "", 0)
	_emit("component GodotSource { int node; } // Which node of the main scene an entity stands for", "", 0)
	_emit("component GodotScene { int scene; } // Which scene an entity code instantiated stands for", "", 0)
	_emit_enums(ordered, system_scripts)
	_signal_events()
	_plan_copies(ordered)
	_inherit_bindings(ordered)
	_index_order_targets(ordered, system_scripts)
	# What each helper needs of its caller, worked out until nothing more is found (a helper calls helpers)
	for round in 4:
		for c in ordered:
			if _classes.has(c.name):
				_file = c.file
				_cur_class = c.name
				_analyse_helpers(c)
	for c in ordered:
		if _classes.has(c.name):
			_file = c.file
			_cur_class = c.name
			_class(c)
	for c in system_scripts:
		if _systems.has(c.name):
			_file = c.file
			_cur_class = c.name
			_system_class(c)
	_cur_class = ""
	var super_done := {}
	while super_done.size() < _super_targets.size():
		for key in _super_targets.keys():
			if super_done.has(key):
				continue
			super_done[key] = true
			var info: Dictionary = _classes[key.get_slice(".", 0)]
			var f: Dictionary = _super_targets[key]
			_file = info.file
			_cur_class = info.name
			_helper(info, f, "%s_%s_Super" % [info.name, f.name])
	_cur_class = ""
	_file = ""
	_emit_behavior_trees()
	_scene(scene)
	_scenes_code()
	_emit_baked_animators()
	if _carries:
		var follow_attrs := "[After(%s.PhysicsStages.Step)]" % box()
		if not _after_physics.is_empty():
			var after_list := PackedStringArray()
			for sname in _after_physics.keys():
				after_list.append(str(sname))
			after_list.sort()
			follow_attrs += "\n[Before(%s)]" % ", ".join(after_list)
		if flat:
			_emit("\n// A body a simulated node is nested under: its Transform, which the node's is under, where the step left it\n%s\nsystem Godot_FollowBody(Box2D.Body body, mut Transform transform)\n{\n    transform.localPosition = float3(body.position.x, body.position.y, 0.0);\n    transform.localRotation = quaternion.AxisAngle(float3(0.0, 0.0, 1.0), body.angle);\n}" % follow_attrs, "", 0)
		else:
			_emit("\n// A body a simulated node is nested under: its Transform, which the node's is under, where the step left it\n%s\nsystem Godot_FollowBody(Box3D.Body body, mut Transform transform)\n{\n    transform.localPosition = body.position;\n    transform.localRotation = body.rotation;\n}" % follow_attrs, "", 0)
	if _parted:
		_emit("component GodotPart { Entity root; int node; } // Which node under the root of a scene code instantiated an entity stands for (-1: none shown)", "", 0)
		_emit("\n// A scene's root destroyed: what was made under it goes with it (a body is placed in the world, under no parent)\nevent(Destroyed) Godot_PartsGo(with GodotScene, query (GodotPart part) parts)\n{\n    foreach (var p in parts)\n    {\n        if (p.part.root == this) p.entity.Destroy();\n    }\n}", "", 0)
	if _helpers_used.has("Layers"):
		_emit("component GodotLayers { long layer; long mask; } // A body's collision layer and mask as Godot's, which code reads or sets", "", 0)
	if _classes.values().any(func(c): return c.base == "SimulatedCharacterBody2D"):
		_character_code()
	if _classes.values().any(func(c): return c.base == "SimulatedCharacterBody3D"):
		_character_3d_code()
	_view_events_code()
	_time_scale_code()
	if uses_chunks and physics:
		if flat:
			_emit("\n// Physics bodies carry Box2D.Body without Transform; include their Chunks.Viewer rows in Chunks.Streaming.wanted\n"
				+ "[After(Chunks.Want)]\n[Before(Chunks.Keep)]\n"
				+ "system Godot_ChunksBodyViewers2D(mut Chunks.Streaming s, query (Chunks.Viewer viewer, Box2D.Body body, without Transform) viewers)\n{\n"
				+ "    foreach (var row in viewers)\n"
				+ "        Chunks.WantAt(s, row.viewer, float3(row.body.position.x, row.body.position.y, 0.0));\n}\n", "", 0)
		else:
			_emit("\n// Physics bodies carry Box3D.Body without Transform; include their Chunks.Viewer rows in Chunks.Streaming.wanted\n"
				+ "[After(Chunks.Want)]\n[Before(Chunks.Keep)]\n"
				+ "system Godot_ChunksBodyViewers3D(mut Chunks.Streaming s, query (Chunks.Viewer viewer, Box3D.Body body, without Transform) viewers)\n{\n"
				+ "    foreach (var row in viewers)\n"
				+ "        Chunks.WantAt(s, row.viewer, row.body.position);\n}\n", "", 0)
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
func _dimensions(scene: Array, system_scripts: Array = []) -> void:
	var flat_at := ""
	var deep_at := ""
	for name in _classes:
		var base: String = _classes[name].base
		if base in FLAT_BASES:
			flat_at = flat_at if flat_at != "" else "%s (extends %s)" % [name, base]
		elif BASES[base] != "":
			deep_at = deep_at if deep_at != "" else "%s (extends %s)" % [name, base]
	for c in system_scripts:
		var name: String = c.name
		var bound_fns := {}
		for b in c.get("bindings", []):
			if b.kind == "on" and b.args.size() >= 2 and b.args[1].k == "name":
				bound_fns[b.args[1].id] = true
		for f in c.funcs:
			if not f.read or not bound_fns.has(f.name):
				continue
			for p in f.params:
				var sb: String = SYSTEM_BODY_BASES.get(p.type, "")
				if sb in FLAT_BASES:
					flat_at = flat_at if flat_at != "" else "%s.%s (%s)" % [name, f.name, p.type]
				elif sb != "":
					deep_at = deep_at if deep_at != "" else "%s.%s (%s)" % [name, f.name, p.type]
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
		_error(0, 0, "PGD0091", "Choose one physics dimension per match. Found 2D at %s and 3D at %s." % [flat_at, deep_at])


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
# A simulated class: its component, its statics, its signals

const TYPES := {"int": "int", "float": "float", "bool": "bool", "String": "string", "Vector2": "float2",
	"Vector3": "float3", "Vector4": "float4", "Vector2i": "int2", "Vector3i": "int3", "Quaternion": "quaternion", "Color": "Color"}
## Packed*Array types accepted as Purr List<T> in commands (PackedStringArray is refused: Purr command lists hold plain values)
const PACKED_ARRAYS := {
	"PackedInt32Array": ["List<int>", "Array[int]"],
	"PackedFloat32Array": ["List<float>", "Array[float]"],
	"PackedVector2Array": ["List<float2>", "Array[Vector2]"],
	"PackedVector3Array": ["List<float3>", "Array[Vector3]"],
	"PackedColorArray": ["List<Color>", "Array[Color]"],
}
## Purr map key types supported deterministically
const MAP_KEY_PURR := ["int", "string", "int2", "int3", "PlayerID", "Entity"]
## A field or parameter of these types holds another node of the match: an Entity
const NODE_TYPES := ["Node", "Node3D", "SimulatedIdentity", "SimulatedIdentity2D", "SimulatedRigidBody3D", "SimulatedAnimatableBody3D",
	"SimulatedCharacterBody3D", "SimulatedArea3D", "PhysicsBody3D", "RigidBody3D", "CollisionObject3D", "Area3D", "StaticBody3D", "AnimatableBody3D", "CharacterBody3D",
	"Node2D", "SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D",
	"PhysicsBody2D", "RigidBody2D", "CollisionObject2D", "Area2D", "StaticBody2D", "AnimatableBody2D", "CharacterBody2D"]


## Splits `Array[T]` -> ["Array", "T"] or `Dictionary[K, V]` -> ["Dictionary", "K", "V"]; [] for non-generic
static func parse_generic(t: String) -> Array:
	if t.begins_with("Array[") and t.ends_with("]"):
		return ["Array", t.substr(6, t.length() - 7).strip_edges()]
	if t.begins_with("Dictionary[") and t.ends_with("]"):
		var inner := t.substr(11, t.length() - 12)
		var depth := 0
		for i in inner.length():
			var ch := inner[i]
			if ch == "[":
				depth += 1
			elif ch == "]":
				depth -= 1
			elif ch == "," and depth == 0:
				return ["Dictionary", inner.substr(0, i).strip_edges(), inner.substr(i + 1).strip_edges()]
	return []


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
	# A field or static var named with `_` is this machine's: never in the match, never read by the lowering
	var fields := {}
	var local_fields := {}
	var animators := {}
	for f in c.fields:
		if f.name.begins_with("_"):
			local_fields[f.name] = f
		elif f.type == "PurrAnimator":
			animators[f.name] = f
			uses_animator = true
			_animator_classes[c.name] = true
		else:
			fields[f.name] = f
	var statics := {}
	var local_statics := {}
	for sf in c.get("statics", []):
		if sf.name.begins_with("_"):
			local_statics[sf.name] = sf
		else:
			statics[sf.name] = sf
	var signals := {}
	for s in c.signals:
		signals[s.name] = s
	var consts := {}
	for k in c.consts:
		consts[k.name] = k
	var enums := _register_enums(c)
	_classes[c.name] = {"name": c.name, "file": c.file, "line": c.line, "base": base, "fields": fields,
		"local_fields": local_fields, "animators": animators, "statics": statics, "local_statics": local_statics, "signals": signals,
		"funcs": c.funcs, "consts": consts, "enums": enums, "parent": parent, "chain": chain, "overridden": {}, "copies": {},
		"bindings": [], "commands": [], "bound_sim": {}, "bound_local": {}, "cmd_names": {}}
	# What it writes again of its ancestors': their function runs for every entity of theirs but this class's
	for f in c.funcs:
		f["cls"] = c.name
		if f.read and f.name != "_order":
			_overrides(chain, f.name)
	# `var cap := TOP_SPEED * 2`: a field, static or const of the type its first value works out to. A problem in the
	# value is said where the component or singleton is written
	for f in c.consts + c.fields + c.get("statics", []):
		if f.type == "" and f.value != null and (f.get("inferred", false) or f in c.consts):
			var quiet := errors.size()
			var ctx := PurrLowerCtx.new(self, {}, "const")
			ctx.const_class = c.name
			var t: String = ctx.expr(f.value)[1]
			errors.resize(quiet)
			if TYPES.has(t) or shared_types.has(t):
				f.type = t
			elif t.begins_with("Enum:"):
				f.type = t.substr(5)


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
# copied as the child's, lowered with the child's chain, where `heal` is the child's; the ancestor's own runs `without`
# the child. Provisional: a copy a class, chosen as the build lowers, costs nothing at run time where a check of the
# entity's class in each call would
func _plan_copies(parsed: Array) -> void:
	# The helpers each function calls, by name
	var calls := {}
	for c in parsed:
		if not _classes.has(c.name):
			continue
		for f in c.funcs:
			if not f.read or f.name == "_order":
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
				var anc: Dictionary = _classes[chain[i]]
				for f in anc.funcs:
					if not f.read or info.copies.has(f.name) or _nearest(chain, f.name).get("cls", "") != chain[i]:
						continue
					for h in calls.get("%s.%s" % [chain[i], f.name], {}):
						if not _own_after(chain, i, h) and not info.copies.has(h):
							continue
						if anc.cmd_names.has(f.name):
							var w: Dictionary = _nearest(chain, h)
							if w.cls == c.name:
								_file = c.file
								_error(w.line, 1, "PGD0080", "Rename `%s`. The inherited command `%s` cannot call an overridden helper." % [h, f.name])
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


## The class of `cls`'s chain (itself or an ancestor) whose `what` ("fields", "statics", "signals", "consts") has `name`; "" for none
func declaring(cls: String, what: String, name: String) -> String:
	if not _classes.has(cls):
		return ""
	var chain: Array = _classes[cls].chain
	for i in range(chain.size() - 1, -1, -1):
		if _classes[chain[i]][what].has(name):
			return chain[i]
	return ""


func _declare_signals(c: Dictionary) -> void:
	if not _classes.has(c.name) and not _systems.has(c.name):
		return
	for s in c.signals:
		check_name(s)
		var params := []
		for p in s.params:
			check_name(p)
			var t := _purr_type(p.type)
			if t == "":
				_type_error(p.line, p.col, "PGD0050", "Signal `%s` parameter `%s`" % [s.name, p.name], p.type, "%s: int" % p.name)
				continue
			params.append({"name": p.name, "type": p.type, "purr": t})
		if _signals.has(s.name):
			var was: Dictionary = _signals[s.name]
			if _signature(was.params) != _signature(params):
				_error(s.line, s.col, "PGD0051", "Match signal `%s` to its declaration in %s (%s), or rename it." % [s.name, was.file, _signature(was.params)])
			continue
		_signals[s.name] = {"params": params, "file": c.file, "line": s.line}


# The events autoloads' signals (scripts that extend SimulatedEvents): events of the whole match, sent with
# `Events.round_over.emit(3)` and handled by every node that binds `Simulated.on(Events.round_over, _fn)` in `_ready`.
# The rest of such a script is this machine's, as any autoload's, and isn't read.
func _declare_world_signals() -> void:
	for s in events_scripts:
		_file = s.path
		if s.get("autoload", "") == "":
			_error(1, 1, "PGD0082", "Add %s as an autoload in Project Settings > Globals." % s.path.get_file())
			continue
		_autoloads[s.autoload] = true
		var c := PurrGDParser.new().parse(s.text, s.path)
		for sig in c.signals:
			check_name(sig)
			if _signals.has(sig.name):
				_error(sig.line, sig.col, "PGD0082", "Rename `%s`. A global event with that name already exists in %s." % [sig.name, _signals[sig.name].file])
				continue
			var params := []
			for p in sig.params:
				check_name(p)
				var t := _purr_type(p.type)
				if t == "":
					_type_error(p.line, p.col, "PGD0050", "Signal `%s` parameter `%s`" % [sig.name, p.name], p.type, "%s: int" % p.name)
					continue
				params.append({"name": p.name, "type": p.type, "purr": t})
			_signals[sig.name] = {"params": params, "file": s.path, "line": sig.line, "world": s.autoload}


func _register_enums(c: Dictionary) -> Dictionary:
	var out := {}
	for en in c.get("enums", []):
		var key := "%s.%s" % [c.name, en.name]
		var purr_name := "%s_%s" % [c.name, en.name]
		var members := {}
		for m in en.members:
			members[m.name] = int(m.value)
		_enums[key] = {
			"purr": purr_name,
			"owner": c.name,
			"name": en.name,
			"members": members,
			"order": en.members,
			"file": c.file,
			"line": en.line,
		}
		out[en.name] = key
	return out


func _emit_enums(ordered: Array, system_scripts: Array) -> void:
	var emitted := false
	for c in ordered + system_scripts:
		for en in c.get("enums", []):
			var key := "%s.%s" % [c.name, en.name]
			if not _enums.has(key):
				continue
			var info: Dictionary = _enums[key]
			var items := PackedStringArray()
			for m in info.order:
				items.append("%s = %d" % [m.name, int(m.value)])
			if not emitted:
				_emit("", c.file, en.line)
				emitted = true
			_emit("enum %s { %s }" % [info.purr, ", ".join(items)], c.file, en.line)


func resolve_enum(t: String, ctx_cls := "") -> String:
	if _enums.has(t):
		return t
	var cls := ctx_cls if ctx_cls != "" else _cur_class
	if cls != "":
		if _classes.has(cls):
			var owner := declaring(cls, "enums", t)
			if owner != "":
				return "%s.%s" % [owner, t]
		if _systems.has(cls) and _systems[cls].get("enums", {}).has(t):
			return _systems[cls].enums[t]
	return ""


func is_enum_purr(pt: String) -> bool:
	for info in _enums.values():
		if info.purr == pt:
			return true
	return false


func _type_error(line: int, col: int, code: String, what: String, gd_type: String, example: String) -> void:
	if gd_type == "Array":
		_error(line, col, code, "%s needs an element type, e.g. `Array[int]`." % what)
	elif gd_type == "Dictionary":
		_error(line, col, code, "%s needs key and value types, e.g. `Dictionary[int, int]`." % what)
	elif gd_type.begins_with("Dictionary["):
		var g := parse_generic(gd_type)
		if g.size() == 3:
			var kt := _purr_type(g[1])
			if kt != "" and not kt in MAP_KEY_PURR and not is_enum_purr(kt):
				_error(line, col, code, "%s can't use `%s` as a Dictionary key. Use int, String, Vector2i, Vector3i, an enum or a simulated node." % [what, g[1]])
				return
		_error(line, col, code, "%s can't have type `%s` in the match. Write `%s`." % [what, gd_type, example])
	else:
		_error(line, col, code, "%s needs a supported simulation type. Try `%s`." % [what, example])


static func _signature(params: Array) -> String:
	var parts := PackedStringArray()
	for p in params:
		parts.append("%s: %s" % [p.name, p.purr])
	return ", ".join(parts)


## The Purr type of a GDScript type a field, a parameter or a signal's value has ("" for none the match holds)
func _purr_type(t: String, ctx_cls := "") -> String:
	if shared_types.has(t):
		return t
	if TYPES.has(t):
		return TYPES[t]
	var ek := resolve_enum(t, ctx_cls)
	if ek != "":
		return _enums[ek].purr
	if t == "Geometry.Mesh" or t == "Geometry.MeshData":
		uses_geometry = true
		return "Geometry.Mesh"
	if t == "Geometry.Bounds":
		uses_geometry = true
		return "Geometry.Bounds"
	if t == "Navigation.NavMesh":
		uses_navigation = true
		return "Navigation.NavMesh"
	if t == "Navigation.PathStatus":
		uses_navigation = true
		return "Navigation.PathStatus"
	if t == "Navigation.Hit":
		uses_navigation = true
		return "Godot.NavHit"
	if t == "Navigation.NearestPoint":
		uses_navigation = true
		return "Godot.NavNearest"
	if t == "Chunks.Chunk":
		uses_chunks = true
		return "Chunks.Chunk"
	if t == "BehaviorTree.Status" or t == "BehaviorStatus":
		uses_behaviortrees = true
		return "BehaviorTrees.Status"
	if t == "PurrAnimatorStateInfo":
		uses_animator = true
		return "Animator.StateInfo"
	if t == "PurrAnimatorTransitionInfo":
		uses_animator = true
		return "Animator.TransitionInfo"
	if PACKED_ARRAYS.has(t):
		return PACKED_ARRAYS[t][0]
	if t == "PackedScene":
		return "int"
	if t == "PlayerID":
		return "PlayerID"
	if t == "Audience":
		return "Audience"
	if t == "VisibilityGroup":
		return "VisibilityGroup"
	if t in NODE_TYPES or _classes.has(t):
		return "Entity"
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		var elem := _purr_type(g[1], ctx_cls)
		return ("List<%s>" % elem) if elem != "" else ""
	if g.size() == 3 and g[0] == "Dictionary":
		var kt := _purr_type(g[1], ctx_cls)
		var vt := _purr_type(g[2], ctx_cls)
		if kt == "" or vt == "" or (not kt in MAP_KEY_PURR and not is_enum_purr(kt)):
			return ""
		return "Map<%s, %s>" % [kt, vt]
	return ""


## The lowering's own type of a GDScript type: TYPES' names, "Entity:<Class>" or "Entity", "PackedScene",
## "Enum:<Class>.<Enum>", "Array[<ctx>]", "Dictionary[<ctx>, <ctx>]"
func _ctx_type(t: String, ctx_cls := "") -> String:
	if shared_types.has(t):
		return t
	if TYPES.has(t) or t == "PackedScene" or t == "PlayerID" or t == "Audience" or t == "VisibilityGroup":
		return t
	var ek := resolve_enum(t, ctx_cls)
	if ek != "":
		return "Enum:" + ek
	if t == "Geometry.Mesh" or t == "Geometry.MeshData" or t == "Geometry.Bounds":
		uses_geometry = true
		return "Geometry.Mesh" if t == "Geometry.MeshData" else t
	if t == "Navigation.NavMesh" or t == "Navigation.PathStatus" or t == "Navigation.Hit" or t == "Navigation.NearestPoint":
		uses_navigation = true
		return t
	if t == "Chunks.Chunk":
		uses_chunks = true
		return t
	if t == "BehaviorTree.Status" or t == "BehaviorStatus":
		uses_behaviortrees = true
		return "BehaviorStatus"
	if t == "PurrAnimatorStateInfo" or t == "PurrAnimatorTransitionInfo":
		uses_animator = true
		return t
	if PACKED_ARRAYS.has(t):
		return PACKED_ARRAYS[t][1]
	if _classes.has(t):
		return "Entity:" + t
	if t in NODE_TYPES:
		return "Entity"
	if t == ("KinematicCollision2D" if flat else "KinematicCollision3D"):
		return "Collision"
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		var elem := _ctx_type(g[1], ctx_cls)
		return ("Array[%s]" % elem) if elem != "" else ""
	if g.size() == 3 and g[0] == "Dictionary":
		var kt := _ctx_type(g[1], ctx_cls)
		var vt := _ctx_type(g[2], ctx_cls)
		if kt == "" or vt == "" or (not kt.begins_with("Enum:") and not purr_of_ctx(kt) in MAP_KEY_PURR):
			return ""
		return "Dictionary[%s, %s]" % [kt, vt]
	return ""


## Converts an internal ctx type ("Entity:Enemy", "Array[Entity:Enemy]", "PlayerID", etc.) to a Purr type
func purr_of_ctx(t: String) -> String:
	if shared_types.has(t):
		return t
	if t == "Collision":
		return "GodotCollision2D" if flat else "GodotCollision3D"
	if TYPES.has(t):
		return TYPES[t]
	if t.begins_with("Enum:"):
		var ek := t.substr(5)
		return _enums[ek].purr if _enums.has(ek) else ""
	if t == "Geometry.Mesh" or t == "Geometry.MeshData" or t == "Geometry.Bounds":
		uses_geometry = true
		return "Geometry.Mesh" if t == "Geometry.MeshData" else t
	if t == "Navigation.NavMesh" or t == "Navigation.PathStatus":
		uses_navigation = true
		return t
	if t == "Navigation.Hit":
		uses_navigation = true
		return "Godot.NavHit"
	if t == "Navigation.NearestPoint":
		uses_navigation = true
		return "Godot.NavNearest"
	if t == "Chunks.Chunk":
		uses_chunks = true
		return t
	if t == "BehaviorStatus" or t == "BehaviorTree.Status":
		uses_behaviortrees = true
		return "BehaviorTrees.Status"
	if t == "PurrAnimatorStateInfo":
		uses_animator = true
		return "Animator.StateInfo"
	if t == "PurrAnimatorTransitionInfo":
		uses_animator = true
		return "Animator.TransitionInfo"
	if PACKED_ARRAYS.has(t):
		return PACKED_ARRAYS[t][0]
	if t == "PackedScene":
		return "int"
	if t == "PlayerID":
		return "PlayerID"
	if t == "Audience":
		return "Audience"
	if t == "VisibilityGroup":
		return "VisibilityGroup"
	if t == "Entity" or t.begins_with("Entity:"):
		return "Entity"
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		var elem := purr_of_ctx(g[1])
		return ("List<%s>" % elem) if elem != "" else ""
	if g.size() == 3 and g[0] == "Dictionary":
		var kt := purr_of_ctx(g[1])
		var vt := purr_of_ctx(g[2])
		if kt == "" or vt == "":
			return ""
		return "Map<%s, %s>" % [kt, vt]
	return ""


## Whether a GDScript type can be carried by a Purr command (plain values, String, Entity, enums, or List of plain values)
func is_command_type(t: String, ctx_cls := "") -> bool:
	if t == "PackedScene" or t == "":
		return false
	if TYPES.has(t) or PACKED_ARRAYS.has(t) or t in NODE_TYPES or _classes.has(t) or resolve_enum(t, ctx_cls) != "":
		return true
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		var elem: String = g[1]
		return elem != "String" and elem != "PackedScene" and (TYPES.has(elem) or elem in NODE_TYPES or _classes.has(elem) or resolve_enum(elem, ctx_cls) != "")
	return false


# ---------------------------------------------------------------------------
# Validating `_ready` bindings (`Simulated.on` / `local` / `verified` / `command`), ordering and time scale

func _find_func_any(cls: String, name: String) -> Dictionary:
	if _classes.has(cls):
		var chain: Array = _classes[cls].chain
		for i in range(chain.size() - 1, -1, -1):
			for f in _classes[chain[i]].funcs:
				if f.name == name:
					return f
	elif _systems.has(cls):
		for f in _systems[cls].funcs:
			if f.name == name:
				return f
	return {}


func _is_inherited_bound(info: Dictionary, fn_name: String) -> bool:
	var chain: Array = info.chain
	for i in range(chain.size() - 2, -1, -1):
		var anc: Dictionary = _classes[chain[i]]
		if anc.bound_sim.has(fn_name) or anc.bound_local.has(fn_name) or anc.cmd_names.has(fn_name):
			return true
	return false


func _mark_correction(info: Dictionary, b: Dictionary) -> void:
	var mark := "Simulated.%s" % b.kind
	if b.args.size() != 1 or b.args[0].k != "name" or not b.chain.is_empty():
		_error(b.line, b.col, "PGD0097", "Pass one field name to `%s`, for example `%s(tip)`." % [mark, mark])
		return
	var id: String = b.args[0].id
	var field: Dictionary = info.fields.get(id, info.statics.get(id, {}))
	if field.is_empty():
		_error(b.line, b.col, "PGD0097", "Use `%s` on a match field declared in this script. Check `%s` and mark inherited fields in their declaring script." % [mark, id])
		return
	if field.has("correction"):
		_error(b.line, b.col, "PGD0097", "Keep only one `Simulated.position` or `Simulated.rotation` for `%s`." % id)
		return
	var types := ["float", "Vector2", "Vector3", "Vector4"] if b.kind == "position" else ["float", "Quaternion"]
	if field.type not in types:
		_error(b.line, b.col, "PGD0097", "Change `%s` to one of %s or remove `%s`." % [id, ", ".join(types), mark])
		return
	field.correction = b.kind.capitalize()


func _validate_bindings(c: Dictionary) -> void:
	if not _classes.has(c.name):
		return
	var info: Dictionary = _classes[c.name]
	for m in c.get("misplaced_bindings", []):
		_error(m.line, m.col, "PGD0097", "Move `Simulated.%s(...)` to the top of `_ready()`, outside any branch or loop." % m.kind)
	for f in c.funcs:
		if f.name == "_order":
			_error(f.line, 1, "PGD0098", "Replace `_order()` with `.before(...)` or `.after(...)` on `Simulated.on(...)`.")
		if f.get("rpc", false):
			_error(f.get("rpc_line", f.line), f.get("rpc_col", 1), "PGD0096", "Replace `@rpc` with `Simulated.command(%s).with_sender()` or `.with_ownership()` in `_ready()`." % f.name)
	var attempted_bound := {}
	for b in c.get("bindings", []):
		var bkind: String = b.kind
		if bkind in ["position", "rotation"]:
			_mark_correction(info, b)
			continue
		if bkind in ["changed", "changed_local", "changed_verified"]:
			_validate_changed_binding(info, c, b, attempted_bound)
			continue
		if b.args.size() != 2:
			_error(b.line, b.col, "PGD0097", "`Simulated.%s` needs a signal and a function: `Simulated.%s(signal, _handler)`." % [bkind, bkind])
			continue
		var fn_expr: Dictionary = b.args[1]
		if fn_expr.k != "name":
			_error(fn_expr.line, fn_expr.col, "PGD0097", "The second argument of `Simulated.%s` must be a function of this script: `Simulated.%s(signal, _handler)`." % [bkind, bkind])
			continue
		var fn_name: String = fn_expr.id
		attempted_bound[fn_name] = true
		var found := _find_func_any(c.name, fn_name)
		if found.is_empty():
			_error(fn_expr.line, fn_expr.col, "PGD0097", "%s has no function `%s` to connect with `Simulated.%s`." % [c.name, fn_name, bkind])
			continue
		var resolved := _resolve_binding_signal(info, bkind, b.args[0])
		if resolved.is_empty():
			continue
		if bkind != "on" and not b.chain.is_empty():
			_error(b.chain[0].line, b.chain[0].col, "PGD0098", "`.%s(...)` only works on `Simulated.on`, not `Simulated.%s`." % [b.chain[0].name, bkind])
			continue
		if bkind == "on":
			if info.bound_local.has(fn_name):
				_error(b.line, b.col, "PGD0097", "`%s` handles both a match signal (`Simulated.on`) and a local one (`Simulated.local` or `verified`). Split it into two functions." % fn_name)
				continue
			var orders := _parse_order_chain(info, resolved, fn_name, b.chain)
			info.bound_sim[fn_name] = true
			info.bindings.append({"kind": resolved.kind, "purr_event": resolved.purr_event, "sig_name": resolved.sig_name,
				"fn": fn_name, "order": orders, "line": b.line, "col": b.col})
		else:
			if info.bound_sim.has(fn_name) or info.cmd_names.has(fn_name):
				_error(b.line, b.col, "PGD0097", "`%s` is used in the match (`Simulated.on` or `command`) and locally (`Simulated.%s`). Split it into two functions." % [fn_name, bkind])
				continue
			info.bound_local[fn_name] = true
	for cmd in c.get("commands", []):
		if cmd.args.size() != 1 or cmd.args[0].k != "name":
			_error(cmd.line, cmd.col, "PGD0097", "`Simulated.command` needs a function of this script: `Simulated.command(fn).with_sender()` or `.with_ownership()`.")
			continue
		var fn_name: String = cmd.args[0].id
		var found := _find_func_any(c.name, fn_name)
		if found.is_empty():
			_error(cmd.args[0].line, cmd.args[0].col, "PGD0097", "%s has no function `%s` to use as a command." % [c.name, fn_name])
			continue
		if info.bound_local.has(fn_name):
			_error(cmd.line, cmd.col, "PGD0097", "`%s` is both a command and a local handler (`Simulated.local` or `verified`). Split it into two functions." % fn_name)
			continue
		var with_sender := false
		var with_ownership := false
		var bad := false
		for ch in cmd.chain:
			if ch.name == "with_sender" and ch.args.is_empty():
				with_sender = true
			elif ch.name == "with_ownership" and ch.args.is_empty():
				with_ownership = true
			else:
				_error(ch.line, ch.col, "PGD0097", "`Simulated.command(%s)` takes `.with_sender()` or `.with_ownership()`, not `.%s(...)`." % [fn_name, ch.name])
				bad = true
		if bad:
			continue
		if not with_sender and not with_ownership:
			_error(cmd.line, cmd.col, "PGD0097", "Add `.with_sender()` or `.with_ownership()` to `Simulated.command(%s)`." % fn_name)
			continue
		if with_sender and (found.params.is_empty() or (found.params[0].type != "" and found.params[0].type != "int")):
			_error(found.line, 1, "PGD0097", "`%s` uses `.with_sender()`, so its first parameter must be the sender: `func %s(sender: int, ...) -> void:`." % [fn_name, fn_name])
			continue
		info.cmd_names[fn_name] = true
		info.bound_sim[fn_name] = true
		info.commands.append({"fn": fn_name, "with_sender": with_sender, "with_ownership": with_ownership, "line": cmd.line, "col": cmd.col})
	# Refuse unbound legacy callback names (`_tick`, `_spawned`, `_player_joined`, `_player_left`, `_on_<signal>`)
	for f in c.funcs:
		if f.name == "_ready" or f.name == "_order" or f.get("rpc", false):
			continue
		if info.bound_sim.has(f.name) or info.bound_local.has(f.name) or attempted_bound.has(f.name) or _is_inherited_bound(info, f.name):
			continue
		if f.name == "_tick":
			_error(f.line, 1, "PGD0097", "Connect `_tick` at the top of `_ready()` with `Simulated.on(tick, _tick)`.")
		elif f.name == "_spawned":
			_error(f.line, 1, "PGD0097", "Connect `_spawned` in `_ready()` with `Simulated.on(spawned, _spawned)` or use `early_spawned`.")
		elif f.name in ["_player_joined", "_player_left"]:
			_error(f.line, 1, "PGD0097", "Connect `%s` at the top of `_ready()` with `Simulated.on(Simulated.%s, %s)`." % [f.name, f.name.substr(1), f.name])
		elif f.name.begins_with("_on_"):
			var sig: String = f.name.substr(4)
			if sig in ["body_entered", "body_exited", "joint_broke"] or _signals.has(sig):
				var sig_ref: String = ("%s.%s" % [_signals[sig].world, sig]) if _signals.get(sig, {}).has("world") else sig
				_error(f.line, 1, "PGD0097", "Connect `%s` in `_ready()` with `Simulated.on(%s, %s)`." % [f.name, sig_ref, f.name])


static func _watchable(ftype: String) -> bool:
	return not (ftype == "String" or ftype.begins_with("Array") or ftype.begins_with("Dictionary") or ftype.begins_with("Packed") \
			or ftype in ["Geometry.Mesh", "Navigation.NavMesh", "Navigation.Path", "BehaviorTree", "PurrAnimator"])


func _validate_changed_binding(info: Dictionary, c: Dictionary, b: Dictionary, attempted_bound: Dictionary) -> void:
	var bkind: String = b.kind
	var mark := "Simulated.%s" % bkind
	if b.args.size() != 2:
		_error(b.line, b.col, "PGD0097", "`%s` needs a field name and a function: `%s(\"heat\", _on_heat_changed)`." % [mark, mark])
		return
	var field_expr: Dictionary = b.args[0]
	var fn_expr: Dictionary = b.args[1]
	if fn_expr.k != "name":
		_error(fn_expr.line, fn_expr.col, "PGD0097", "The second argument of `%s` must be a function of this script: `%s(\"heat\", _on_heat_changed)`." % [mark, mark])
		return
	var fn_name: String = fn_expr.id
	attempted_bound[fn_name] = true
	var field_name := ""
	if field_expr.k == "str":
		field_name = field_expr.text
	elif field_expr.k == "name":
		if bkind != "changed":
			_error(field_expr.line, field_expr.col, "PGD0097", "Quote the field name. Use `%s(\"%s\", %s)`." % [mark, field_expr.id, fn_name])
			return
		field_name = field_expr.id
	else:
		_error(field_expr.line, field_expr.col, "PGD0097", "The first argument of `%s` must be a simulated field name: `%s(\"heat\", %s)`." % [mark, mark, fn_name])
		return
	var found := _find_func_any(c.name, fn_name)
	if found.is_empty():
		_error(fn_expr.line, fn_expr.col, "PGD0097", "%s has no function `%s` to connect with `%s`." % [c.name, fn_name, mark])
		return
	var field_info := {}
	var owner_cls := ""
	var is_static := false
	if info.fields.has(field_name):
		field_info = info.fields[field_name]
		owner_cls = info.name
	else:
		var anc := declaring(info.name, "fields", field_name)
		if anc != "":
			field_info = _classes[anc].fields[field_name]
			owner_cls = anc
		else:
			var st_anc := declaring(info.name, "statics", field_name)
			if st_anc != "":
				field_info = _classes[st_anc].statics[field_name]
				owner_cls = st_anc
				is_static = true
	if field_info.is_empty():
		if info.local_fields.has(field_name) or info.local_statics.has(field_name):
			_error(field_expr.line, field_expr.col, "PGD0097", "`%s` can't watch `%s`. Fields starting with `_` are local. Remove the underscore to simulate it." % [mark, field_name])
		else:
			_error(field_expr.line, field_expr.col, "PGD0097", "`%s` can't watch `%s`: %s has no such simulated field." % [mark, field_name, info.name])
		return
	var ftype: String = field_info.type
	if not _watchable(ftype):
		_error(field_expr.line, field_expr.col, "PGD0097", "`%s` cannot watch `%s` (%s). Watch a scalar, vector, rotation or entity reference." % [mark, field_name, ftype])
		return
	if found.params.size() > 2:
		_error(found.line, 1, "PGD0097", "`%s` must take no parameters, `(new_value)` or `(old_value, new_value)` for `%s`." % [fn_name, mark])
		return
	var f_ctx := _ctx_type(ftype, owner_cls)
	for p in found.params:
		if p.type != "":
			var p_ctx := _ctx_type(p.type, info.name)
			var ok_match: bool = (p.type == ftype) or (p_ctx != "" and p_ctx == f_ctx)
			if not ok_match and bkind != "changed" and f_ctx.begins_with("Enum:") and p.type == "int":
				ok_match = true
			if not ok_match:
				_error(found.line, 1, "PGD0097", "`%s` watches `%s` (`%s`), so `%s` must be `%s`, not `%s`." % [fn_name, field_name, ftype, p.name, ftype, p.type])
				return
	if bkind != "changed" and not b.chain.is_empty():
		_error(b.chain[0].line, b.chain[0].col, "PGD0098", "`.%s(...)` only works on `Simulated.changed`, not `%s`." % [b.chain[0].name, mark])
		return
	var purr_owner := "%sStatics" % owner_cls if is_static else owner_cls
	var purr_event := "Changed<%s.%s>" % [purr_owner, field_name]
	if bkind == "changed":
		if info.bound_local.has(fn_name):
			_error(b.line, b.col, "PGD0097", "Split `%s` into separate handlers for simulated and local changes." % fn_name)
			return
		var resolved := {"kind": "changed", "purr_event": purr_event, "sig_name": field_name}
		var orders := _parse_order_chain(info, resolved, fn_name, b.chain)
		info.bound_sim[fn_name] = true
		info.bindings.append({"kind": "changed", "purr_event": purr_event, "sig_name": field_name,
			"field_type": ftype, "field_owner": owner_cls, "is_static": is_static, "fn": fn_name, "order": orders, "line": b.line, "col": b.col})
	else:
		if info.bound_sim.has(fn_name) or info.cmd_names.has(fn_name):
			_error(b.line, b.col, "PGD0097", "`%s` is used both in the match and locally (`%s`). Split it into two functions." % [fn_name, mark])
			return
		info.bound_local[fn_name] = true
		var is_ver := bkind == "changed_verified"
		var safe := "%s_%s" % [purr_owner, field_name]
		var tap_name := "PurrEmbed_Changed_%s_%s%s" % [safe, info.name, "_Verified" if is_ver else ""]
		var filter := "" if is_static else "with %s" % info.name
		_changed_taps[tap_name] = "[Embed] local event(%s%s heard) %s(%s) { }" % [
			"verified " if is_ver else "", purr_event, tap_name, filter]


func _validate_system_bindings(c: Dictionary) -> void:
	if not _systems.has(c.name):
		return
	var sys: Dictionary = _systems[c.name]
	for m in c.get("misplaced_bindings", []):
		_error(m.line, m.col, "PGD0097", "Move `Simulated.%s(...)` to the top of `static func _ready()`, outside branches and loops." % m.kind)
	if c.get("has_ready", false) and not c.get("ready_static", false):
		_error(c.line, 1, "PGD0098", "Write `_ready` on %s as `static func _ready() -> void:`. It extends SimulatedSystem." % c.name)
	for cmd in c.get("commands", []):
		_error(cmd.line, cmd.col, "PGD0098", "Move this command to a `SimulatedIdentity` or physics body script. %s is a `SimulatedSystem`." % c.name)
	for f in c.funcs:
		if f.name == "_ready":
			continue
		if f.name == "_order":
			_error(f.line, 1, "PGD0098", "Replace `_order()` with `.before(...)` or `.after(...)` on `Simulated.on(...)`.")
			continue
		if f.get("rpc", false):
			_error(f.get("rpc_line", f.line), f.get("rpc_col", 1), "PGD0096", "Move `%s` to a node script and register it with `Simulated.command` instead of `@rpc`." % f.name)
			continue
		if not f.get("static", false):
			_error(f.line, 1, "PGD0098", "Make `%s` a `static func`. %s extends SimulatedSystem." % [f.name, c.name])
		elif f.name == "_process":
			_system_view(sys, f, {}, false)
	var attempted_bound := {}
	for b in c.get("bindings", []):
		var bkind: String = b.kind
		if bkind in ["position", "rotation"]:
			_error(b.line, b.col, "PGD0097", "Put `Simulated.%s(...)` in the node script that declares the match field." % bkind)
			continue
		if bkind not in ["on", "local", "verified", "changed", "changed_local", "changed_verified"]:
			_error(b.line, b.col, "PGD0097", "Use `Simulated.on`, `local` or `verified` in a static system.")
			continue
		if b.args.size() != 2:
			_error(b.line, b.col, "PGD0097", "Pass a %s and a static function to `Simulated.%s`." % ["field name" if bkind.begins_with("changed") else "signal", bkind])
			continue
		var fn_expr: Dictionary = b.args[1]
		if fn_expr.k != "name":
			_error(fn_expr.line, fn_expr.col, "PGD0097", "Pass a static function from %s as the second argument to `Simulated.%s`." % [c.name, bkind])
			continue
		var fn_name: String = fn_expr.id
		attempted_bound[fn_name] = true
		var found := _find_func_any(c.name, fn_name)
		if found.is_empty():
			_error(fn_expr.line, fn_expr.col, "PGD0097", "Declare `static func %s` on %s or choose an existing handler." % [fn_name, c.name])
			continue
		if not found.get("static", false) or found.get("rpc", false):
			continue
		if bkind in ["changed", "changed_local", "changed_verified"]:
			_system_change(sys, b, found)
			continue
		var resolved := _resolve_system_binding_signal(bkind, b.args[0])
		if resolved.is_empty() or not _system_signal_params(found, resolved):
			continue
		if bkind != "on":
			if resolved.kind in ["tick", "chunk_event"] or resolved.purr_event == "EarlySpawned":
				_error(b.line, b.col, "PGD0097", "Use `Simulated.on` for this signal or `static func _process(...)` for a frame view.")
			else:
				_system_view(sys, found, resolved, bkind == "verified")
			continue
		var orders := _parse_order_chain(sys, resolved, fn_name, b.chain)
		sys.bound_sim[fn_name] = true
		sys.bindings.append({"kind": resolved.kind, "purr_event": resolved.purr_event, "sig_name": resolved.sig_name,
			"filter_cls": resolved.get("filter_cls", ""), "fn": fn_name, "order": orders, "line": b.line, "col": b.col})
	# Refuse removed `_on_<signal>` / `_tick` / `_spawned` / `_player_*` statics on SimulatedSystem
	for f in c.funcs:
		if f.name == "_ready" or f.name == "_order" or f.get("rpc", false) or not f.get("static", false) or sys.bound_sim.has(f.name) or attempted_bound.has(f.name):
			continue
		if f.name.begins_with("_on_") or f.name in ["_tick", "_spawned", "_player_joined", "_player_left"]:
			_error(f.line, 1, "PGD0097", "Connect `%s` with `Simulated.on(...)` in `static func _ready()` on %s." % [f.name, c.name])


# Catch a component in the signal payload before a local call or a generated query can use it.
func _system_signal_params(f: Dictionary, info: Dictionary) -> bool:
	var expected := []
	match info.kind:
		"global_event":
			expected = ["int"]
		"signal", "world_signal":
			for arg in _signals[info.sig_name].params:
				expected.append(arg.type)
		"body_event", "joint_broke":
			expected = ["Node2D" if _classes[info.filter_cls].base in FLAT_BASES else "Node3D"]
			if info.kind == "joint_broke":
				expected.append_array(["Vector3", "Vector3"])
	info.count = expected.size()
	for i in expected.size():
		var want: String = expected[i]
		if i >= f.params.size():
			_error(f.line, 1, "PGD0053", "Add a `%s` argument for `%s` before the components in `%s`." % [want, info.sig_name, f.name])
			return false
		var p: Dictionary = f.params[i]
		if p.type in ["", "Variant", want] or want == "":
			continue
		if want in ["Node2D", "Node3D"] and p.type in ["Node", "Object"]:
			continue
		if _classes.has(want) and p.type in NODE_TYPES:
			continue
		_error(p.line, p.col, "PGD0053", "`%s` expects `%s` at argument %d. Put components after the signal arguments." % [info.sig_name, want, i + 1])
		return false
	return true


# The component parameters identify which field a static changed handler observes.
func _system_change(sys: Dictionary, b: Dictionary, f: Dictionary) -> void:
	var field: Dictionary = b.args[0]
	if field.k != "str":
		_error(field.line, field.col, "PGD0097", "Quote the field name, e.g. `Simulated.changed(\"hp\", hit)`.")
		return
	var sources := {}
	var count := 0
	var components := false
	for p in f.params:
		if _classes.has(p.type):
			components = true
			for table in ["fields", "statics"]:
				var owner := declaring(p.type, table, field.text)
				if owner != "":
					var key := owner + ("Statics" if table == "statics" else "")
					sources[key] = {"type": _classes[owner][table][field.text].type, "owner": owner, "global": table == "statics"}
		elif SYSTEM_BODY_BASES.has(p.type) or p.type == "PurrAnimator":
			components = true
		elif components or count == 2:
			_error(p.line, p.col, "PGD0097", "Put at most two changed values before the component parameters.")
			return
		else:
			count += 1
	if sources.size() != 1:
		_error(field.line, field.col, "PGD0097", "Pass exactly one component that declares `%s` to `%s`." % [field.text, f.name])
		return
	var source: Dictionary = sources.values()[0]
	var t := _ctx_type(source.type, source.owner)
	if not _watchable(source.type):
		_error(field.line, field.col, "PGD0097", "Cannot watch `%s` (%s). Watch a scalar, vector, rotation or entity reference." % [field.text, source.type])
		return
	for p in f.params.slice(0, count):
		if p.type != "" and p.type != source.type and _ctx_type(p.type, source.owner) != t:
			_error(p.line, p.col, "PGD0097", "Use `%s` for `%s` to match `%s`." % [source.type, p.name, field.text])
			return
	var event := "Changed<%s.%s>" % [sources.keys()[0], field.text]
	var resolved := {"kind": "changed", "purr_event": event, "sig_name": event, "count": count,
		"field_type": t, "world": source.global, "fn": f.name, "line": b.line, "col": b.col}
	if b.kind == "changed":
		resolved.order = _parse_order_chain(sys, resolved, f.name, b.chain)
		sys.bound_sim[f.name] = true
		sys.bindings.append(resolved)
	else:
		var verified: bool = b.kind == "changed_verified"
		_system_view(sys, f, resolved, verified)
		var tap := "PurrEmbed_Changed_%s_%s_%s%s" % [sources.keys()[0], field.text, sys.name, "_Verified" if verified else ""]
		_changed_taps[tap] = "[Embed] local event(%s%s heard) %s(%s) { }" % [
			"verified " if verified else "", event, tap, "" if source.global else "with " + source.owner]


# Static local methods are Godot code. Bind the signal payload first, then the matching nodes.
func _system_view(sys: Dictionary, f: Dictionary, signal_info: Dictionary, verified: bool) -> void:
	var kind: String = signal_info.get("kind", "frame")
	var start: int = signal_info.get("count", 0)
	var delta: bool = kind == "frame" and not f.params.is_empty() and f.params[0].type == "float"
	if delta:
		start = 1
	var types := []
	var names := {}
	for p in f.params.slice(start):
		if not _classes.has(p.type) and not SYSTEM_BODY_BASES.has(p.type) and p.type != "PurrAnimator":
			_error(p.line, p.col, "PGD0098", "Use a simulated node, body or PurrAnimator for `%s`." % p.name)
			return
		var type: String = SYSTEM_BODY_BASES.get(p.type, p.type)
		if type in types:
			_error(p.line, p.col, "PGD0098", "Remove the second `%s` parameter from `%s`." % [type, f.name])
			return
		types.append(type)
		names[p.name] = type
	if types.is_empty() and kind == "frame":
		_error(f.line, 1, "PGD0098", "Add a simulated component parameter to select entities for `_process`.")
		return
	var tokens: Array = f.get("view_tokens", [])
	for i in range(tokens.size() - 3):
		var tok: Dictionary = tokens[i]
		if not names.has(tok.text) or tokens[i + 1].text != ".":
			continue
		var field: String = tokens[i + 2].text
		var op: String = tokens[i + 3].text
		if field.begins_with("_"):
			continue
		var state := field in ["position", "global_position", "rotation", "global_rotation", "linear_velocity", "angular_velocity", "velocity", "quaternion", "scale", "owner_id"]
		if _classes.has(names[tok.text]):
			state = state or declaring(names[tok.text], "fields", field) != ""
		if (state and op in PurrLowerCtx._VIEW_ASSIGN_OPS) or (op == "(" and (field.begins_with("apply_") or field in ["move_and_slide", "give_ownership", "remove_ownership"])):
			_error(tok.line, tok.col, "PGD0099", "Change `%s.%s` in a simulated handler. Views can only read match state." % [tok.text, field])
			return
	system_views.append({"path": sys.file, "fn": f.name, "types": types, "delta": delta,
		"signal": signal_info.get("sig_name", ""), "filter": signal_info.get("filter_cls", ""),
		"world": signal_info.get("world", kind in ["world_signal", "global_event"]), "verified": verified, "count": start})


# A selector describes the signal on one script. Never run it or construct a node.
func _system_selector(bkind: String, expr: Dictionary) -> Dictionary:
	if expr.params.size() != 1:
		_error(expr.line, expr.col, "PGD0097", "Use one typed parameter, e.g. `func(p: Probe): return p.poked`.")
		return {}
	var p: Dictionary = expr.params[0]
	if not _classes.has(p.type):
		_error(p.line, p.col, "PGD0097", "Give `%s` a simulated script type, e.g. `%s: Probe`." % [p.name, p.name])
		return {}
	var body: Array = expr.toks
	if (expr.ret not in ["", "Signal"] or body.size() != 4 or body[0].text != "return"
			or body[1].k != "ident" or body[1].text != p.name or body[2].text != "." or body[3].k != "ident"):
		_error(expr.line, expr.col, "PGD0097", "Return a signal directly from `%s`, e.g. `return %s.spawned`." % [p.name, p.name])
		return {}
	var member: Dictionary = body[3]
	if member.text == "tick":
		_error(member.line, member.col, "PGD0097", "Use `Simulated.on(Simulated.tick, step)` for a static tick handler.")
		return {}
	if _classes[p.type].base == "SimulatedComponent" and declaring(p.type, "signals", member.text) == "":
		_error(member.line, member.col, "PGD0097", "Select a signal declared on `%s` or use the parent node's type." % p.type)
		return {}
	var signal_ref := {"k": "name", "id": member.text, "line": member.line, "col": member.col}
	var resolved := _resolve_binding_signal(_classes[p.type], bkind, signal_ref, true)
	if not resolved.is_empty():
		resolved.filter_cls = p.type
	return resolved


func _resolve_system_binding_signal(bkind: String, sig_expr: Dictionary) -> Dictionary:
	if sig_expr.k == "lambda":
		return _system_selector(bkind, sig_expr)
	if sig_expr.k == "name" and sig_expr.id == "tick":
		_error(sig_expr.line, sig_expr.col, "PGD0097", "Use `Simulated.on(Simulated.tick, step)` for a static tick handler.")
		return {}
	if sig_expr.k == "attr" and sig_expr.obj.k == "name":
		var obj_id: String = sig_expr.obj.id
		var sig_name: String = sig_expr.name
		if obj_id == "Simulated":
			if sig_name == "tick":
				return {"kind": "tick", "purr_event": "", "sig_name": "tick", "filter_cls": ""}
			if sig_name in ["player_joined", "player_left"]:
				return {"kind": "global_event", "purr_event": "PlayerJoined" if sig_name == "player_joined" else "PlayerLeft", "sig_name": sig_name, "filter_cls": ""}
			_error(sig_expr.line, sig_expr.col, "PGD0097", "Unknown signal `Simulated.%s`. Use tick, player_joined or player_left." % sig_name)
			return {}
		if obj_id == "Chunks" and sig_name in ["loading", "unloading"]:
			uses_chunks = true
			return {"kind": "chunk_event", "purr_event": "Chunks.Loading" if sig_name == "loading" else "Chunks.Unloading", "sig_name": sig_name, "filter_cls": ""}
		if _autoloads.has(obj_id):
			if _signals.get(sig_name, {}).get("world", "") == obj_id:
				return {"kind": "world_signal", "purr_event": "Godot.Signals." + sig_name, "sig_name": sig_name, "filter_cls": ""}
			_error(sig_expr.line, sig_expr.col, "PGD0083", "`%s.%s` isn't a signal of %s. Declare `signal %s(...)` in %s." % [obj_id, sig_name, obj_id, sig_name, obj_id])
			return {}
		if _classes.has(obj_id):
			_error(sig_expr.line, sig_expr.col, "PGD0097", "`%s` belongs to an instance. Use `func(p: %s): return p.%s`." % [sig_name, obj_id, sig_name])
			return {}
	_error(sig_expr.line, sig_expr.col, "PGD0097", "Pass a match signal or a typed selector, e.g. `func(p: Probe): return p.poked`.")
	return {}


func _resolve_binding_signal(info: Dictionary, bkind: String, sig_expr: Dictionary, selector := false) -> Dictionary:
	# Bare signal name or `self.<signal>`
	var sig_name := ""
	if sig_expr.k == "name":
		sig_name = sig_expr.id
	elif sig_expr.k == "attr" and sig_expr.obj.k == "name" and sig_expr.obj.id == "self":
		sig_name = sig_expr.name
	if sig_name != "":
		match sig_name:
			"tick":
				if bkind != "on":
					_error(sig_expr.line, sig_expr.col, "PGD0097", "`tick` can't be used with `Simulated.%s`. Use `_process` to run code every frame." % bkind)
					return {}
				return {"kind": "tick", "purr_event": "", "sig_name": "tick"}
			"early_spawned":
				if bkind != "on":
					_error(sig_expr.line, sig_expr.col, "PGD0097", "`early_spawned` runs only in the match. Use `spawned` with `Simulated.%s`." % bkind)
					return {}
				return {"kind": "entity_event", "purr_event": "EarlySpawned", "sig_name": "early_spawned"}
			"spawned":
				return {"kind": "entity_event", "purr_event": "Spawned", "sig_name": "spawned"}
			"destroyed":
				return {"kind": "entity_event", "purr_event": "Destroyed", "sig_name": "destroyed"}
			"shown", "hidden":
				if bkind == "on":
					_error(sig_expr.line, sig_expr.col, "PGD0097", "Use `Simulated.local` or `Simulated.verified` for `%s`." % sig_name)
					return {}
				return {"kind": "local_only", "purr_event": "", "sig_name": sig_name}
			"body_entered", "body_exited":
				if (selector or bkind == "on") and BASES[info.base] == "":
					_error(sig_expr.line, sig_expr.col, "PGD0052", "`%s` needs a physics body. Make %s extend a simulated body or area." % [sig_name, info.name])
					return {}
				return {"kind": "body_event", "purr_event": box() + (".Touched" if sig_name == "body_entered" else ".Parted"), "sig_name": sig_name}
			"joint_broke":
				if (selector or bkind == "on") and (BASES[info.base] == "" or info.base in FLAT_BASES):
					_error(sig_expr.line, sig_expr.col, "PGD0052", "`joint_broke` needs a 3D physics body. Extend SimulatedRigidBody3D or SimulatedAnimatableBody3D.")
					return {}
				return {"kind": "joint_broke", "purr_event": "Box3D.JointBroke", "sig_name": sig_name}
		if declaring(info.name, "signals", sig_name) != "" or (not selector and _signals.has(sig_name) and not _signals[sig_name].has("world")):
			return {"kind": "signal", "purr_event": "Godot.Signals." + sig_name, "sig_name": sig_name}
		_error(sig_expr.line, sig_expr.col, "PGD0097", "Unknown signal `%s` on %s. Declare `signal %s(...)` or choose an existing signal." % [sig_name, info.name, sig_name])
		return {}
	# `Simulated.tick` / `Simulated.player_joined` / `Simulated.player_left`
	if sig_expr.k == "attr" and sig_expr.obj.k == "name" and sig_expr.obj.id == "Simulated":
		if sig_expr.name == "tick":
			if bkind != "on":
				_error(sig_expr.line, sig_expr.col, "PGD0097", "`Simulated.tick` can't be used with `Simulated.%s`. Use `_process` to run code every frame." % bkind)
				return {}
			return {"kind": "tick", "purr_event": "", "sig_name": "tick"}
		if sig_expr.name in ["player_joined", "player_left"]:
			return {"kind": "global_event", "purr_event": "PlayerJoined" if sig_expr.name == "player_joined" else "PlayerLeft", "sig_name": sig_expr.name}
	# `Chunks.loading` / `Chunks.unloading`
	if sig_expr.k == "attr" and sig_expr.obj.k == "name" and sig_expr.obj.id == "Chunks" and sig_expr.name in ["loading", "unloading"]:
		uses_chunks = true
		return {"kind": "chunk_event", "purr_event": "Chunks.Loading" if sig_expr.name == "loading" else "Chunks.Unloading", "sig_name": sig_expr.name}
	# `<Autoload>.<signal>`
	if sig_expr.k == "attr" and sig_expr.obj.k == "name" and _autoloads.has(sig_expr.obj.id):
		var wsig: String = sig_expr.name
		if _signals.get(wsig, {}).get("world", "") == sig_expr.obj.id:
			return {"kind": "world_signal", "purr_event": "Godot.Signals." + wsig, "sig_name": wsig}
		_error(sig_expr.line, sig_expr.col, "PGD0083", "`%s.%s` isn't a signal of %s. Declare `signal %s(...)` in %s." % [sig_expr.obj.id, wsig, sig_expr.obj.id, wsig, sig_expr.obj.id])
		return {}
	_error(sig_expr.line, sig_expr.col, "PGD0097", "Give `Simulated.%s` a node signal, player signal or events autoload signal." % bkind)
	return {}


func _parse_order_chain(info: Dictionary, resolved: Dictionary, fn_name: String, chain: Array) -> Array:
	var out := []
	var saw_before_tick := false
	var saw_after_tick := false
	for ch in chain:
		if not ch.name in ["after", "before"]:
			_error(ch.line, ch.col, "PGD0098", "`Simulated.on(...)` takes `.after(...)` or `.before(...)`, not `.%s(...)`." % ch.name)
			continue
		if ch.args.size() != 1:
			_error(ch.line, ch.col, "PGD0098", "`.%s(...)` needs one function of this script, simulated class, `Stages.TICK` or `Stages.PHYSICS`." % ch.name)
			continue
		var arg: Dictionary = ch.args[0]
		if arg.k == "attr" and arg.obj.k == "name" and arg.obj.id == "Stages" and arg.name in ["TICK", "PHYSICS"]:
			if resolved.kind != "tick":
				_error(arg.line, arg.col, "PGD0098", "`.%s(Stages.%s)` only orders `tick` handlers, not `%s`." % [ch.name, arg.name, resolved.sig_name])
				continue
			if arg.name == "TICK":
				if ch.name == "before":
					saw_before_tick = true
				else:
					saw_after_tick = true
				if saw_before_tick and saw_after_tick:
					_error(arg.line, arg.col, "PGD0098", "`%s` can't run both before and after `Stages.TICK`. Remove one." % fn_name)
					continue
			out.append({"dir": ch.name, "kind": "stage", "target": arg.name, "line": ch.line, "col": ch.col})
		elif arg.k == "name":
			var target: String = arg.id
			if target == info.name:
				_error(arg.line, arg.col, "PGD0098", "`.%s(%s)` orders `%s` against itself. Choose a different handler." % [ch.name, target, fn_name])
				continue
			if target == fn_name:
				_error(arg.line, arg.col, "PGD0098", "`%s` can't run %s itself. Choose a different handler." % [fn_name, ch.name])
				continue
			if _classes.has(target) or _systems.has(target):
				out.append({"dir": ch.name, "kind": "class", "target": target, "line": ch.line, "col": ch.col})
			elif not _find_func_any(info.name, target).is_empty():
				out.append({"dir": ch.name, "kind": "func", "target": target, "line": ch.line, "col": ch.col})
			else:
				_error(arg.line, arg.col, "PGD0098", "`.%s(%s)` can't find `%s`. Use a function of %s or a simulated class." % [ch.name, target, target, info.name])
		else:
			_error(arg.line, arg.col, "PGD0098", "`.%s(...)` needs a function of this script, a simulated class, `Stages.TICK` or `Stages.PHYSICS`." % ch.name)
	return out


# Propagate ancestor `Simulated.on` bindings to child classes that override (or copy) the bound function
func _inherit_bindings(ordered: Array) -> void:
	for c in ordered:
		if not _classes.has(c.name) or _classes[c.name].chain.size() < 2:
			continue
		var info: Dictionary = _classes[c.name]
		var chain: Array = info.chain
		var own_funcs := {}
		for f in c.funcs:
			if f.read:
				own_funcs[f.name] = true
		for k in info.copies:
			own_funcs[k] = true
		for i in chain.size() - 1:
			var anc: Dictionary = _classes[chain[i]]
			for b in anc.bindings:
				if not own_funcs.has(b.fn):
					continue
				if info.bindings.any(func(eb): return eb.fn == b.fn and eb.sig_name == b.sig_name):
					continue
				info.bindings.append(b.duplicate(true))
				info.bound_sim[b.fn] = true


# Assign unique Purr system/handler names and index tick/event handlers so `.after`/`.before` resolve in any file order
func _index_order_targets(ordered: Array, system_scripts: Array = []) -> void:
	_tick_entries.clear()
	_event_entries.clear()
	_after_physics.clear()
	var owners: Array = []
	for c in ordered:
		if _classes.has(c.name):
			owners.append(_classes[c.name])
	for c in system_scripts:
		if _systems.has(c.name):
			owners.append(_systems[c.name])
	for info in owners:
		var seen := {}
		for b in info.bindings:
			var base_name := "%s_%s" % [info.name, b.fn]
			var count: int = seen.get(base_name, 0)
			seen[base_name] = count + 1
			b["sys_name"] = base_name if count == 0 else "%s_%d" % [base_name, count]
			if b.kind == "tick":
				var early := false
				var late := false
				for o in b.order:
					if o.kind == "stage" and o.target == "TICK":
						if o.dir == "before":
							early = true
						else:
							late = true
					elif o.kind == "stage" and o.target == "PHYSICS" and o.dir == "after":
						_after_physics[b.sys_name] = true
				_tick_entries.append({"cls": info.name, "fn": b.fn, "sys_name": b.sys_name, "early": early, "late": late, "order": b.order})
			else:
				var ev: String = b.purr_event
				if not _event_entries.has(ev):
					_event_entries[ev] = []
				_event_entries[ev].append({"cls": info.name, "fn": b.fn, "sys_name": b.sys_name})
	# Propagate post-physics systems transitively so dependent systems don't get default [Before(PhysicsStages.Step)]
	var grown := true
	while grown:
		grown = false
		for te in _tick_entries:
			var sname: String = te.sys_name
			for o in te.order:
				if o.kind == "func" or o.kind == "class":
					for other in _tick_entries:
						var hit: bool = (o.kind == "func" and other.cls == te.cls and other.fn == o.target) \
							or (o.kind == "class" and other.cls == o.target)
						if not hit:
							continue
						if o.dir == "after" and _after_physics.has(other.sys_name) and not _after_physics.has(sname):
							_after_physics[sname] = true
							grown = true
						elif o.dir == "before" and _after_physics.has(sname) and not _after_physics.has(other.sys_name):
							_after_physics[other.sys_name] = true
							grown = true


# Detect whether any simulated function writes `Match.time_scale` so we only emit MatchTime when used
func _detect_time_scale(ordered: Array, system_scripts: Array = []) -> void:
	_time_scaled = false
	for c in ordered:
		if not _classes.has(c.name):
			continue
		var info: Dictionary = _classes[c.name]
		for f in c.funcs:
			if not f.read or info.bound_local.has(f.name) or (f.name.begins_with("_") and not info.bound_sim.has(f.name)):
				continue
			if _stmts_write_time_scale(f.body):
				_time_scaled = true
				return
	for c in system_scripts:
		if not _systems.has(c.name):
			continue
		var sys: Dictionary = _systems[c.name]
		for f in c.funcs:
			if f.read and sys.bound_sim.has(f.name) and _stmts_write_time_scale(f.body):
				_time_scaled = true
				return


static func _stmts_write_time_scale(stmts: Array) -> bool:
	for s in stmts:
		match s.k:
			"assign":
				var t: Dictionary = s.target
				if t.k == "attr" and t.name == "time_scale" and t.obj.k == "name" and t.obj.id == "Match":
					return true
			"if":
				for br in s.branches:
					if _stmts_write_time_scale(br[1]):
						return true
				if s.else_body != null and _stmts_write_time_scale(s.else_body):
					return true
			"while", "for":
				if _stmts_write_time_scale(s.body):
					return true
			"match":
				for br in s.branches:
					if _stmts_write_time_scale(br.body):
						return true
	return false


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


# These names cross the scene and event boundary unchanged. Diagnose them at the declaration.
const RESERVED_WORDS := ["component", "singleton", "system", "mut", "var", "with", "without", "if", "else",
	"return", "true", "false", "switch", "case", "default", "break", "while", "for", "foreach", "parallel",
	"indexed", "continue", "this", "fail", "try", "await", "is", "null"]


func check_name(at: Dictionary) -> void:
	if at.name in RESERVED_WORDS or at.name.begins_with("purr_"):
		_error(at.line, at.col, "PGD0102", "`%s` is reserved in simulated code. Rename it, for example to `my_%s`." % [at.name, at.name])


func _field_decl_line(c: Dictionary, f: Dictionary, is_static: bool) -> String:
	check_name(f)
	var t := _purr_type(f.type)
	if t == "":
		if f.type == "":
			if f.value != null and f.value.k == "array":
				_type_error(f.line, f.col, "PGD0005", "`%s`" % f.name, "Array", "var %s: Array[int] = []" % f.name)
			elif f.value != null and f.value.k == "dictionary":
				_type_error(f.line, f.col, "PGD0005", "`%s`" % f.name, "Dictionary", "var %s: Dictionary[int, int] = {}" % f.name)
			else:
				_error(f.line, f.col, "PGD0003", "Give `%s` a type or infer it with `%svar %s := value`." % [f.name, "static " if is_static else "", f.name])
		else:
			_type_error(f.line, f.col, "PGD0005", "`%s`" % f.name, f.type, "%svar %s: int = 0" % ["static " if is_static else "", f.name])
		return ""
	var mark := "[%s] " % f.correction if f.has("correction") else ""
	var line := "    %s%s %s" % [mark, t, f.name]
	if f.value != null:
		if f.value.k == "array" and f.value.items.is_empty():
			pass   # Purr List<T> defaults to empty
		elif f.value.k == "dictionary":
			if not f.value.pairs.is_empty():
				_error(f.line, f.col, "PGD0005", "Start `%s` empty (`= {}`) and fill it in `early_spawned` or `spawned`." % f.name)
				return ""
		else:
			var v := _expr_const(f.value, f.type, c.name)
			if v != "":
				line += " = " + v
	elif f.type == "PackedScene":
		line += " = -1"
	return line + ";"


# Component names are also the class names the runner binds to the scene.
const RESERVED_TYPES := [
	"bool", "byte", "char", "int", "long", "float", "double", "string",
	"int2", "int3", "int4", "float2", "float3", "float4", "double2", "double3",
	"double4", "double2x2", "double3x3", "double4x4", "quaternion", "float2x2", "float3x3", "float4x4",
	"Entity", "LocalEntity", "PlayerID", "Color", "Rect", "Resident", "Task", "LocalTask",
	"Math", "Devices", "Spawn", "Send", "Scene", "Frame", "File", "Directory",
	"Path", "Application", "Storage", "Web", "Json", "Action", "Debug", "Transform",
	"Visibility", "VisibilityGroup", "Audience", "Shards", "defined", "define", "World", "Time",
	"ViewTime", "Random", "Owner", "Prediction", "IOError", "Vertex", "Vertex3", "WorkerPriority",
	"SessionState", "DisconnectReason", "Session", "EarlySpawned", "Destroyed", "Shown", "Hidden", "PlayerJoined",
	"PlayerLeft", "Connected", "Disconnected", "Forgotten", "Main", "GodotSource", "GodotScene",
]


func _class(c: Dictionary) -> void:
	if c.name in RESERVED_TYPES or c.name in RESERVED_WORDS or c.name.begins_with("purr_"):
		_error(c.line, 1, "PGD0102", "`%s` is reserved for a simulation type. Rename the class, for example to `Game%s`." % [c.name, c.name])
	var info: Dictionary = _classes[c.name]
	var body := PackedStringArray()
	var from := []
	for f in c.fields:
		if f.name.begins_with("_") or f.type == "PurrAnimator":
			continue
		var line := _field_decl_line(c, f, false)
		if line != "":
			body.append(line)
			from.append(f.line)
	var static_body := PackedStringArray()
	var static_from := []
	for sf in c.get("statics", []):
		if sf.name.begins_with("_") or _behavior_trees.has("%s.%s" % [c.name, sf.name]):
			continue
		var line := _field_decl_line(c, sf, true)
		if line != "":
			static_body.append(line)
			static_from.append(sf.line)
	if not c.consts.is_empty():
		_emit("", c.file, c.line)
		_consts(c)
	_emit("\ncomponent %s\n{" % c.name, c.file, c.line)
	for i in body.size():
		_emit(body[i], c.file, from[i])
	_emit("}", c.file, c.line)
	if not static_body.is_empty():
		_emit("\nsingleton %sStatics\n{" % c.name, c.file, c.line)
		for i in static_body.size():
			_emit(static_body[i], c.file, static_from[i])
		_emit("}", c.file, c.line)
	# Emit bound systems and event handlers
	for b in info.bindings:
		var f := _func_for_class(info, b.fn)
		if f.is_empty():
			continue
		var file := _file
		_file = _classes[f.cls].file if _classes.has(f.get("cls", "")) else _file
		match b.kind:
			"tick":
				_tick(info, f, b)
			"entity_event":
				_handler(info, f, b.purr_event, "", [], b)
			"body_event":
				_handler(info, f, b.purr_event, "t", ["other"], b)
			"joint_broke":
				var jfields := ["other", "force", "torque"]
				if f.params.size() == 0:
					_handler(info, f, b.purr_event, "", [], b)
				elif f.params.size() == 1:
					_handler(info, f, b.purr_event, "jb", ["other"], b)
				else:
					_handler(info, f, b.purr_event, "jb", jfields, b)
			"signal":
				var names := []
				for p in _signals[b.sig_name].params:
					names.append(p.name)
				_handler(info, f, b.purr_event, "e", names, b)
			"changed":
				_changed_handler(info, f, b)
			"global_event":
				_global(info, f, b.purr_event, [{"name": "player", "type": "PlayerID"}], b)
			"world_signal":
				var params := []
				for p in _signals[b.sig_name].params:
					params.append({"name": p.name, "type": _ctx_type(p.type)})
				_global(info, f, b.purr_event, params, b)
			"chunk_event":
				_chunk_handler(info, f, b.purr_event, b)
		_file = file
	# Emit commands
	for cmd in info.commands:
		var f := _func_for_class(info, cmd.fn)
		if f.is_empty():
			continue
		var file := _file
		_file = _classes[f.cls].file if _classes.has(f.get("cls", "")) else _file
		_command(info, f, cmd)
		_file = file
	# Emit helper functions (non-`_` functions not bound as event/tick/command/local)
	for f in c.funcs + info.copies.values():
		if not f.read or f.name.begins_with("_") or f.get("rpc", false):
			continue
		if info.bound_sim.has(f.name) or info.bound_local.has(f.name):
			continue
		var file := _file
		_file = _classes[f.cls].file if _classes.has(f.get("cls", "")) else _file
		_helper(info, f)
		_file = file


func _func_for_class(info: Dictionary, fn_name: String) -> Dictionary:
	if info.copies.has(fn_name):
		return info.copies[fn_name]
	for f in info.funcs:
		if f.name == fn_name and f.read:
			return f
	return _nearest(info.chain, fn_name)


# A field's first value: a literal or a constructor of literals, or preload() of a scene
func _expr_const(e: Dictionary, type: String, cls := "") -> String:
	var ctx := PurrLowerCtx.new(self, {}, "const")
	ctx.const_class = cls
	var r := ctx.expr(e)
	if r[1] == "":
		return ""
	if r[1] == "int":
		var ek := resolve_enum(type, cls)
		if ek != "":
			return "%s(%s)" % [_enums[ek].purr, r[0]]
	return r[0]


# A script's `const NAME := value`: a constant of the game, `<Class>_<NAME>`, named in the class's code as NAME and
# elsewhere as `<Class>.NAME`
func _consts(c: Dictionary) -> void:
	for k in c.consts:
		var t: String = k.type   # inferred in _declare where it wasn't written
		if not TYPES.has(t):
			_error(k.line, k.col, "PGD0031", "Give `%s` a constant type, e.g. `const %s: float = 1.0`." % [k.name,k.name])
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
	for st in n.statics:
		out.append("%s%sStatics %sStatics" % ["mut " if n.statics[st] == 2 else "", st, _comp_name(st)])
	if n.xf > 0:
		var xf := "%s.Body body" % box() if BASES[info.base] != "" else "Transform transform"
		out.append(("mut " if n.xf == 2 else "") + xf)
	if n.character > 0:
		out.append(("mut " if n.character == 2 else "") + "GodotCharacter2D character")
	if n.character3d > 0:
		out.append(("mut " if n.character3d == 2 else "") + "GodotCharacter3D character")
	if n.time:
		out.append("Time time")
	if n.match_time > 0:
		out.append("%sGodot.MatchTime matchTime" % ("mut " if n.match_time == 2 else ""))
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
	if n.chunks_streaming > 0:
		out.append("%sChunks.Streaming chunksStreaming" % ("mut " if n.chunks_streaming == 2 else ""))
	if n.behavior_agent > 0:
		out.append("mut BehaviorTrees.Agent purrAgent")
	if n.animator > 0:
		out.append("%sAnimator.Animated anim" % ("mut " if n.animator == 2 else ""))
	for bt_key in n.behavior_trees:
		if _behavior_trees.has(bt_key):
			var bti: Dictionary = _behavior_trees[bt_key]
			out.append("%s %s" % [bti.holder, bti.param])
	for q in n.queries:
		out.append("query (%s) every%s" % [("%s %s" % [q, _comp_name(q)]) if n.queries[q] else "with " + q, q])
	if ctx_kind == "helper" and n.me:
		out.append("Entity me")
	if not n.local_sites.is_empty():
		for param in out:
			if param.begins_with("with ") or param.begins_with("query "):
				continue
			var key: String = param.get_slice(" ", param.get_slice_count(" ") - 1)
			if n.local_sites.has(key):
				var at: Dictionary = n.local_sites[key]
				_error(at.line, at.col, "PGD0102", "`%s` is already used by this simulated function. Rename it, for example to `my_%s`." % [key, key])
	return out


## The arguments a call of a helper hands it, in its parameters' order
func _args(info: Dictionary, n: PurrLowerCtx.Needs, me: String) -> Array:
	var out := []
	if n.comp > 0:
		out.append(_comp_name(info.name))
	for p in n.parents:
		out.append(_comp_name(p))
	for st in n.statics:
		out.append(_comp_name(st) + "Statics")
	if n.xf > 0:
		out.append("body" if BASES[info.base] != "" else "transform")
	if n.character > 0 or n.character3d > 0:
		out.append("character")
	if n.time:
		out.append("time")
	if n.match_time > 0:
		out.append("matchTime")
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
	if n.chunks_streaming > 0:
		out.append("chunksStreaming")
	if n.behavior_agent > 0:
		out.append("purrAgent")
	if n.animator > 0:
		out.append("anim")
	for bt_key in n.behavior_trees:
		if _behavior_trees.has(bt_key):
			out.append(_behavior_trees[bt_key].param)
	for q in n.queries:
		out.append("every" + q)
	if n.me:
		out.append(me)
	return out


static func animator_hash(s: String) -> int:
	var crc: int = 0xFFFFFFFF
	for b in s.to_utf8_buffer():
		crc ^= b
		for _k in 8:
			crc = ((crc >> 1) ^ 0xEDB88320) if (crc & 1) != 0 else (crc >> 1)
	var u: int = (~crc) & 0xFFFFFFFF
	return u - 0x100000000 if u >= 0x80000000 else u


static func _comp_name(cls: String) -> String:
	var name := cls.substr(0, 1).to_lower() + cls.substr(1)
	return "sim_" + name if name in RESERVED_WORDS or name.begins_with("purr_") else name


func _new_ctx(info: Dictionary, f: Dictionary, kind: String) -> PurrLowerCtx:
	var ctx := PurrLowerCtx.new(self, info, kind)
	ctx.fname = f.name
	ctx.fclass = f.get("cls", info.get("name", ""))
	ctx.assigned = _assigned(f.body)
	for p in f.params:
		check_name(p)
		var t := _ctx_type(p.type)
		ctx.locals[p.name] = t if t != "" else p.type
		if p.type != "":
			ctx.local_raw_types[p.name] = p.type
	return ctx


const MUTATING_METHODS := ["append", "push_back", "push_front", "insert", "remove_at", "erase", "pop_back",
	"clear", "sort", "reverse", "resize", "add", "remove", "build",
	"add_box", "add_grid", "add_sphere", "add_cylinder", "weld", "recalculate_normals", "recalculate_tangents",
	"transform", "flip_winding"]


# The names assigned or mutated in place anywhere in a body: a local of one is `mut`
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
			"expr":
				_assigned_expr(s.e, out)
			"var":
				if s.value != null:
					_assigned_expr(s.value, out)
			"if":
				for b in s.branches:
					out.merge(_assigned(b[1]))
				if s.else_body != null:
					out.merge(_assigned(s.else_body))
			"while", "for":
				out.merge(_assigned(s.body))
			"match":
				for b in s.branches:
					out.merge(_assigned(b.body))
	return out


static func _assigned_expr(e: Dictionary, out: Dictionary) -> void:
	if e.k == "call" and e.callee.k == "attr" and e.callee.name in MUTATING_METHODS:
		var t: Dictionary = e.callee.obj
		while t.k == "attr" or t.k == "index":
			t = t.obj
		if t.k == "name":
			out[t.id] = true
	if e.k == "call" and e.callee.k == "attr" and e.callee.name == "find_path" and e.args.size() >= 3:
		var c: Dictionary = e.args[2]
		while c.k == "attr" or c.k == "index":
			c = c.obj
		if c.k == "name":
			out[c.id] = true


func _emit_body(ctx: PurrLowerCtx, f: Dictionary, file: String, head: String, pre: Array) -> void:
	file = _file if _file != "" else file   # an ancestor's file, for its function copied as a child's
	_emit(head + "\n{", file, f.line)
	for p in pre:
		_emit("    " + p, file, f.line)
	for l in ctx.code:
		_emit(l.text, file, l.line)
	_emit("}", file, f.line)


# Resolve `.after(...)` / `.before(...)` clauses into Purr `[Before(...)]` / `[After(...)]` attribute lines
func _order_attrs(info: Dictionary, binding: Dictionary, needs_match_time: bool, animator_access := 0) -> String:
	var befores := []
	var afters := []
	var has_after_physics := false
	var has_before_physics := false
	var is_tick: bool = binding.kind == "tick"
	var self_sys: String = binding.sys_name
	for o in binding.order:
		var list := befores if o.dir == "before" else afters
		if o.kind == "stage":
			if o.target == "PHYSICS":
				if physics:
					list.append("%s.PhysicsStages.Step" % box())
				if o.dir == "after":
					has_after_physics = true
				else:
					has_before_physics = true
			elif o.target == "TICK":
				for te in _tick_entries:
					if te.sys_name == self_sys:
						continue
					if o.dir == "before" and not te.early:
						list.append(te.sys_name)
					elif o.dir == "after" and not te.late:
						list.append(te.sys_name)
		elif o.kind == "func":
			var matched := []
			if is_tick:
				for te in _tick_entries:
					if te.cls == info.name and te.fn == o.target:
						matched.append(te.sys_name)
			else:
				for ee in _event_entries.get(binding.purr_event, []):
					if ee.cls == info.name and ee.fn == o.target:
						matched.append(ee.sys_name)
			if matched.is_empty():
				_error(o.line, o.col, "PGD0098", "`.%s(%s)` needs `%s` connected to `%s` on %s." % [o.dir, o.target, o.target, binding.sig_name, info.name])
			else:
				list.append_array(matched)
		elif o.kind == "class":
			var matched := []
			if is_tick:
				for te in _tick_entries:
					if te.cls == o.target:
						matched.append(te.sys_name)
			else:
				for ee in _event_entries.get(binding.purr_event, []):
					if ee.cls == o.target:
						matched.append(ee.sys_name)
			if matched.is_empty():
				_error(o.line, o.col, "PGD0098", "`.%s(%s)` has nothing to order: %s has no `%s` handler." % [o.dir, o.target, o.target, binding.sig_name])
			else:
				list.append_array(matched)
	if is_tick and physics and not has_after_physics and not has_before_physics and not _after_physics.has(self_sys):
		befores.append("%s.PhysicsStages.Step" % box())
	if is_tick and _time_scaled and needs_match_time:
		afters.append("Godot.MatchTimeTicks")
	if is_tick and animator_access > 0 and binding.order.is_empty():
		if animator_access == 2:
			befores.append("Animator.AnimatorStages.Step")
		else:
			afters.append("Animator.AnimatorStages.Step")
	var attrs := ""
	var uniq_b := _uniq(befores)
	var uniq_a := _uniq(afters)
	if not uniq_b.is_empty():
		attrs += "[Before(%s)]\n" % ", ".join(uniq_b)
	if not uniq_a.is_empty():
		attrs += "[After(%s)]\n" % ", ".join(uniq_a)
	return attrs


static func _uniq(items: Array) -> Array:
	var out := []
	for x in items:
		if not out.has(x):
			out.append(x)
	return out


# `Simulated.on(tick, _move)`: a system, once a tick for each entity of the class
func _tick(info: Dictionary, f: Dictionary, binding: Dictionary) -> void:
	if f.params.size() != 1 or (f.params[0].type != "float" and f.params[0].type != ""):
		_error(f.line, 1, "PGD0007", "`%s` must take the tick length: `func %s(delta: float) -> void:`." % [f.name, f.name])
		return
	var ctx := _new_ctx(info, f, "system")
	ctx.locals[f.params[0].name] = "float"
	ctx.delta_name = f.params[0].name
	ctx.run(f.body)
	var pre := []
	if ctx.delta_used:
		if _time_scaled:
			ctx.needs.match_time = maxi(ctx.needs.match_time, 1)
			pre.append("float %s = matchTime.deltaTime;" % f.params[0].name)
		else:
			ctx.needs.time = true
			pre.append("float %s = time.dt;" % f.params[0].name)
	var attrs := _order_attrs(info, binding, ctx.needs.match_time > 0, ctx.needs.animator)
	_emit_body(ctx, f, info.file, "\n%ssystem %s(%s)" % [attrs, binding.sys_name, ", ".join(_params(info, ctx.needs, "system") + _withouts(info, f.name))], pre)


# `without Boss` for each class that writes this function of `info`'s again (`extends Enemy`, its own tick/handler)
static func _withouts(info: Dictionary, name: String) -> Array:
	var out := []
	for x in info.get("overridden", {}).get(name, []):
		out.append("without " + x)
	return out


# A handler of an event sent to the entity: `early_spawned`, `spawned`, `destroyed`, a script's signal, `body_entered`
func _handler(info: Dictionary, f: Dictionary, event: String, var_name: String, fields: Array, binding: Dictionary) -> void:
	var ctx := _new_ctx(info, f, "event")
	ctx.fixed_side = event in ["Box3D.Touched", "Box3D.Parted", "Box3D.JointBroke", "Box2D.Touched", "Box2D.Parted"]
	if f.params.size() != fields.size():
		_error(f.line, 1, "PGD0053", "`%s` must take %d parameter%s to match its signal: %s." % [f.name, fields.size(), "" if fields.size() == 1 else "s", ", ".join(fields) if not fields.is_empty() else "none"])
		return
	for i in fields.size():
		var p: Dictionary = f.params[i]
		var t := ctx.locals.get(p.name, "")
		if event == "Box3D.JointBroke":
			var jtypes := {"other": "Entity", "force": "Vector3", "torque": "Vector3", "joint": "Entity"}
			t = jtypes.get(fields[i], "Entity")
		elif event.begins_with("Box3D.") or event.begins_with("Box2D."):
			t = "Entity"
		elif t == "" or t == p.type:
			var sp: Dictionary = _signals[binding.sig_name].params[i]
			t = _ctx_type(sp.type)
		ctx.locals[p.name] = t
		ctx.renamed[p.name] = "%s.%s" % [var_name, fields[i]]
	ctx.run(f.body)
	var attrs := _order_attrs(info, binding, false)
	var head := "%sevent(%s%s)" % ["async " if ctx.awaits else "", event, (" " + var_name) if var_name != "" else ""]
	_emit_body(ctx, f, info.file, "\n%s%s %s(%s)" % [attrs, head, binding.sys_name, ", ".join(_params(info, ctx.needs, "event") + _withouts(info, f.name))], [])


func _changed_handler(info: Dictionary, f: Dictionary, binding: Dictionary) -> void:
	var fowner: String = binding.get("field_owner", info.name)
	var ctx_t := _ctx_type(binding.field_type, fowner)
	var purr_t := _purr_type(binding.field_type, fowner)
	if binding.get("is_static", false):
		var ctx_s := _new_ctx(info, f, "helper")
		var val_params := []
		var val_args := []
		if f.params.size() == 1:
			ctx_s.locals[f.params[0].name] = ctx_t
			val_params.append("%s %s" % [purr_t, f.params[0].name])
			val_args.append("purrChange.value")
		elif f.params.size() == 2:
			ctx_s.locals[f.params[0].name] = ctx_t
			ctx_s.locals[f.params[1].name] = ctx_t
			val_params.append("%s %s" % [purr_t, f.params[0].name])
			val_params.append("%s %s" % [purr_t, f.params[1].name])
			val_args.append("purrChange.old")
			val_args.append("purrChange.value")
		ctx_s.run(f.body)
		var n: PurrLowerCtx.Needs = ctx_s.needs
		if n.xf > 0 or n.character > 0 or (n.comp == 2 and n.world > 0):
			_error(f.line, 1, "PGD0054", "`%s` needs node state. Send the node a signal and make this change in its handler." % f.name)
			return
		if not n.parents.is_empty():
			_error(f.line, 1, "PGD0054", "`%s` reads an inherited field. Send the node a signal and read the field in %s." % [f.name, n.parents.keys()[0]])
			return
		var each := "%s_Each" % binding.sys_name
		var params := []
		params.append_array(val_params)
		params.append_array(_params(info, n, "helper"))
		_emit_body(ctx_s, f, info.file, "\n%svoid %s(%s)" % ["async " if ctx_s.awaits else "", each, ", ".join(params)], [])
		var outer := PurrLowerCtx.Needs.new()
		outer.merge(n)
		outer.comp = 0
		outer.me = false
		var args := []
		args.append_array(val_args)
		var attrs_s := _order_attrs(info, binding, false)
		var ev_param := " purrChange" if f.params.size() > 0 else ""
		if n.comp == 2:
			args.append(_comp_name(info.name))
			args.append_array(_args(info, outer, ""))
			if n.me:
				args.append("each.entity")
			outer.world = 2
			var p := ["query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
			p.append_array(_params(info, outer, "helper"))
			_emit("%sevent(%s%s) %s(%s)\n{\n    foreach (var each in every)\n        world.Edit<%s>(each.entity, %s) { %s(%s); }\n}" % [
				attrs_s, binding.purr_event, ev_param, binding.sys_name, ", ".join(p), info.name, _comp_name(info.name), each, ", ".join(args)], info.file, f.line)
			return
		if n.comp == 1:
			args.append("each.%s" % _comp_name(info.name))
		args.append_array(_args(info, outer, ""))
		if n.me:
			args.append("each.entity")
		var p := ["query (%s) every" % ", ".join([("%s %s" % [info.name, _comp_name(info.name)]) if n.comp == 1 else "with " + info.name] + _withouts(info, f.name))]
		p.append_array(_params(info, outer, "helper"))
		_emit("%sevent(%s%s) %s(%s)\n{\n    foreach (var each in every) %s(%s);\n}" % [
			attrs_s, binding.purr_event, ev_param, binding.sys_name, ", ".join(p), each, ", ".join(args)], info.file, f.line)
		return
	var ctx := _new_ctx(info, f, "event")
	var pre := []
	if f.params.size() == 1:
		ctx.locals[f.params[0].name] = ctx_t
		pre.append("%s %s = purrChange.value;" % [purr_t, f.params[0].name])
	elif f.params.size() == 2:
		ctx.locals[f.params[0].name] = ctx_t
		ctx.locals[f.params[1].name] = ctx_t
		pre.append("%s %s = purrChange.old;" % [purr_t, f.params[0].name])
		pre.append("%s %s = purrChange.value;" % [purr_t, f.params[1].name])
	ctx.run(f.body)
	var attrs := _order_attrs(info, binding, false)
	var head := "%sevent(%s%s)" % ["async " if ctx.awaits else "", binding.purr_event, " purrChange" if f.params.size() > 0 else ""]
	_emit_body(ctx, f, info.file, "\n%s%s %s(%s)" % [attrs, head, binding.sys_name, ", ".join(_params(info, ctx.needs, "event") + _withouts(info, f.name))], pre)


# A handler of an event the whole match hears (PlayerJoined, PlayerLeft, an events autoload's signal): once for each
# entity of the class. `params_of`: the event's fields in order, [{name, type}], the handler's parameters standing for them
func _global(info: Dictionary, f: Dictionary, event: String, params_of: Array, binding: Dictionary) -> void:
	if f.params.size() != params_of.size():
		if event.begins_with("Godot.Signals."):
			var sig: String = event.substr(14)
			_error(f.line, 1, "PGD0053", "`%s` must take %d parameter%s to match its signal: %s." % [f.name, params_of.size(), "" if params_of.size() == 1 else "s", _signature(_signals[sig].params)])
		else:
			_error(f.line, 1, "PGD0053", "`%s` must take the player: `func %s(player: int) -> void:`." % [f.name, f.name])
		return
	var ctx := _new_ctx(info, f, "helper")
	for i in params_of.size():
		ctx.locals[f.params[i].name] = params_of[i].type
		ctx.renamed[f.params[i].name] = "e." + params_of[i].name
	ctx.run(f.body)
	var n: PurrLowerCtx.Needs = ctx.needs
	if n.xf > 0 or n.character > 0 or (n.comp == 2 and n.world > 0):
		_error(f.line, 1, "PGD0054", "`%s` needs node state. Send the node a signal and make this change in its handler." % f.name)
		return
	if not n.parents.is_empty():
		_error(f.line, 1, "PGD0054", "`%s` reads an inherited field. Send the node a signal and read the field in %s." % [f.name, n.parents.keys()[0]])
		return
	var each := "%s_Each" % binding.sys_name
	var params := ["%s e" % event]
	params.append_array(_params(info, n, "helper"))
	_emit_body(ctx, f, info.file, "\n%svoid %s(%s)" % ["async " if ctx.awaits else "", each, ", ".join(params)], [])
	var outer := PurrLowerCtx.Needs.new()
	outer.merge(n)
	outer.comp = 0
	outer.me = false
	var args := ["e"]
	var attrs := _order_attrs(info, binding, false)
	if n.comp == 2:
		# Each entity's component through the World, edited where the Each runs
		args.append(_comp_name(info.name))
		args.append_array(_args(info, outer, ""))
		if n.me:
			args.append("each.entity")
		outer.world = 2
		var p := ["query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
		p.append_array(_params(info, outer, "helper"))
		_emit("%sevent(%s e) %s(%s)\n{\n    foreach (var each in every)\n        world.Edit<%s>(each.entity, %s) { %s(%s); }\n}" % [
			attrs, event, binding.sys_name, ", ".join(p), info.name, _comp_name(info.name), each, ", ".join(args)], info.file, f.line)
		return
	if n.comp == 1:
		args.append("each.%s" % _comp_name(info.name))
	args.append_array(_args(info, outer, ""))
	if n.me:
		args.append("each.entity")
	var p := ["query (%s) every" % ", ".join([("%s %s" % [info.name, _comp_name(info.name)]) if n.comp == 1 else "with " + info.name] + _withouts(info, f.name))]
	p.append_array(_params(info, outer, "helper"))
	_emit("%sevent(%s e) %s(%s)\n{\n    foreach (var each in every) %s(%s);\n}" % [
		attrs, event, binding.sys_name, ", ".join(p), each, ", ".join(args)], info.file, f.line)


# `Simulated.command(fn).with_sender()` / `.with_ownership()`: a command sent by a machine to the entity
func _command(info: Dictionary, f: Dictionary, cmd: Dictionary) -> void:
	var start := 1 if cmd.with_sender else 0
	var values := []
	for i in range(start, f.params.size()):
		var p: Dictionary = f.params[i]
		var t := _purr_type(p.type) if p.type != "" else ""
		if t == "" or not is_command_type(p.type):
			if p.type == "Array" or p.type == "Dictionary":
				_type_error(p.get("line", f.line), p.get("col", 1), "PGD0055", "Command `%s` parameter `%s`" % [f.name, p.name], p.type, "%s: Array[int]" % p.name)
			elif p.type.begins_with("Dictionary[") or p.type.begins_with("Array[") or p.type == "PackedStringArray":
				_error(p.get("line", f.line), p.get("col", 1), "PGD0055", "Command `%s` cannot send `%s: %s`. Use a value, string, simulated node or array of values." % [f.name, p.name, p.type])
			else:
				_error(p.get("line", f.line), p.get("col", 1), "PGD0055", "Give `%s` parameter `%s` a supported type, for example `%s: float`." % [f.name, p.name, p.name])
			return
		values.append("%s %s" % [t, p.name])
	var ctx := _new_ctx(info, f, "command")
	if cmd.with_sender:
		var sp: Dictionary = f.params[0]
		ctx.locals[sp.name] = "PlayerID"
		ctx.renamed[sp.name] = "sender"
	ctx.run(f.body)
	var hparams := []
	if cmd.with_sender:
		hparams.append("PlayerID sender")
	hparams.append_array(_params(info, ctx.needs, "command"))
	if cmd.with_ownership:
		hparams.append("with ownership")
	hparams.append_array(_withouts(info, f.name))
	_emit_body(ctx, f, info.file, "\ncommand(%s) %s_%s(%s)" % [", ".join(values), info.name, f.name, ", ".join(hparams)], [])


# A helper (a function whose name doesn't start with `_` and isn't bound as a tick/handler/command/local)
func _analyse_helpers(c: Dictionary) -> void:
	var info: Dictionary = _classes[c.name]
	for f in c.funcs + info.copies.values():
		if not f.read or f.name.begins_with("_") or f.get("rpc", false):
			continue
		if info.bound_sim.has(f.name) or info.bound_local.has(f.name):
			continue
		var quiet := errors.size()
		var ctx := _new_ctx(info, f, "helper")
		ctx.analyzing = true
		ctx.run(f.body)
		errors.resize(quiet)   # said when the helper is written
		var key: String = "%s.%s" % [c.name, f.name]
		if not _needs.has(key):
			_needs[key] = PurrLowerCtx.Needs.new()
		_needs[key].merge(ctx.needs)


static func _is_plain_helper(info: Dictionary, f: Dictionary) -> bool:
	return f.read and not f.name.begins_with("_") and not f.get("rpc", false) \
		and not info.bound_sim.has(f.name) and not info.bound_local.has(f.name)


# An ancestor's bound function that a child calls with `super`: also written as a helper of that class (`<Class>_<fn>_Super`)
func _want_super(cls: String, f: Dictionary) -> void:
	var key: String = "%s.%s" % [cls, f.name]
	if _super_targets.has(key):
		return
	_super_targets[key] = f
	var quiet := errors.size()
	var ctx := _new_ctx(_classes[cls], f, "helper")
	ctx.analyzing = true
	ctx.run(f.body)
	errors.resize(quiet)
	_needs[key] = ctx.needs


func _helper(info: Dictionary, f: Dictionary, fn_name := "") -> void:
	var ctx := _new_ctx(info, f, "helper")
	ctx.run(f.body)
	var params := []
	for p in f.params:
		var t := _purr_type(p.type) if p.type != "" else ""
		if t == "":
			_type_error(p.get("line", f.line), p.get("col", 1), "PGD0056", "`%s` parameter `%s`" % [f.name, p.name], p.type, "%s: float" % p.name)
			return
		params.append("%s %s" % [t, p.name])
	var n: PurrLowerCtx.Needs = _needs.get("%s.%s" % [info.name, f.name], ctx.needs)
	params.append_array(_params(info, n, "helper"))
	var ret := "void"
	if f.ret != "" and f.ret != "void":
		ret = _purr_type(f.ret)
		if ret == "":
			_error(f.line, 1, "PGD0057", "`%s` can't return %s. Return a type the match supports, such as `float` or `Vector3`." % [f.name, f.ret])
			return
	if ctx.awaits and ret != "void":
		_error(f.line, 1, "PGD0058", "`%s` can't both await and return a value. Remove the return value." % f.name)
		return
	var out_name := fn_name if fn_name != "" else "%s_%s" % [info.name, f.name]
	_emit_body(ctx, f, info.file, "\n%s%s %s(%s)" % ["async " if ctx.awaits else "", ret, out_name, ", ".join(params)], [])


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
	var linked := {}   # the paths of nodes in another's slot in the Inspector, or with one in a slot of theirs
	for n in scene:
		for l in _linked(n):
			linked[n.path] = true
			linked[l] = true
	var names := {}    # path: its entity's variable, of those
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
			parts.insert(1, _carried_at(n, _float2(n.position), _float(n.angle)) if n.get("flat", false) else _carried_at(n, _float3(n.position), _quat(n.rotation)))
			_carries = true
		if cls != "":
			if not _classes.has(cls):
				continue
			parts.append_array(_chain_values(cls, n.fields, n.get("animator", {})))
		var up: Dictionary = spawned.get(n.get("parent", ""), {})
		var id := _node_id(n.path)
		var node_comps: Array = n.get("components", [])
		for comp in node_comps:
			var ccls: String = comp.get("class", "")
			if _classes.has(ccls):
				parts.append_array(_chain_values(ccls, comp.get("fields", {})))
				components.append({"path": comp.path, "class": ccls, "owner_id": id})
		if cls != "" or not node_comps.is_empty() or n.body.type != "Static":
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
		elif above.has(n.path) or not up.is_empty() or linked.has(n.path):
			name = "node_%d" % i
		if name != "":
			names[n.path] = name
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
		var alone: bool = up.is_empty() and not above.has(n.path) and not joined.has(n.path) and not linked.has(n.path) and \
			not n.get("body", {}).get("shapes", []).any(func(s): return s.kind == "HeightField")
		_listed.append({"id": id, "lines": lines if alone else []})
	for n in scene:
		if names.has(n.path):
			for l in _links(n, names):
				_emit("    " + l, "", 0)
	for j in joints:
		_joint(j, bodies)
	if params.contains("GodotBuilt"):
		_emit("    built.nodes = %d;" % _listed_hash(), "", 0)
		_emit("}", "", 0)
		_refill()
	else:
		_emit("}", "", 0)


# The paths of the nodes in a node's slots, and in its components'
static func _linked(n: Dictionary) -> Array:
	var out := []
	for holder in [n] + n.get("components", []):
		for v in holder.get("links", {}).values():
			out.append_array(v if v is Array else [v])
	return out


# The nodes dragged into a node's slots in the Inspector, `names` their entities' variables by path: once all are
# spawned, as two may hold each other, the node's component is given again with them in it. `scene` is the scene's path
# where code instantiates it, and `value` the variable its root's component is in there, as code set it.
func _links(n: Dictionary, names: Dictionary, scene := "", value := "") -> Array:
	var out := []
	for holder in [n] + n.get("components", []):
		var links: Dictionary = holder.get("links", {})
		if links.is_empty() or not _classes.has(holder.get("class", "")):
			continue
		for c in _classes[holder["class"]].chain:
			var given := []
			for name in links:
				if not _classes[c].fields.has(name) or not _purr_type(_classes[c].fields[name].type, c) in ["Entity", "List<Entity>"]:
					continue
				var paths: Array = links[name] if links[name] is Array else [links[name]]
				var missing := paths.filter(func(p): return not names.has(p))
				if not missing.is_empty():
					_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
					_error(0, 0, "PGD0106", "`%s` of %s is set to %s, which isn't in the match. Use a node with a simulated script or a physics body, or name the field `_%s` to keep it on this machine." % [name, holder.get("path", scene), missing[0], name])
					_file = ""
					continue
				var held := paths.map(func(p): return names[p])
				given.append([name, "[%s]" % ", ".join(held) if links[name] is Array else held[0]])
			if given.is_empty():
				continue
			if value != "" and holder == n and c == n["class"]:
				out.append("mut %s linked = %s;" % [c, value])
				for g in given:
					out.append("linked.%s = %s;" % g)
				out.append("%s.Add(linked);" % names[n.path])
			else:
				var fields := _field_values(c, holder.fields) + given.map(func(g): return "%s = %s" % g)
				out.append("%s.Add(%s { %s });" % [names[n.path], c, ", ".join(fields)])
	return out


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
		_joint_2d(j, bodies, scene, out, pad)
		return
	var kinds := {"Pin": "SphericalJoint", "Hinge": "RevoluteJoint", "Slider": "PrismaticJoint", "ConeTwist": "SphericalJoint",
		"Generic6DOF": "", "Weld": "WeldJoint"}
	_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
	if not kinds.has(d.kind):
		_error(0, 0, "PGD0075", "%s is a %s, which isn't supported. Use a PinJoint3D, HingeJoint3D, SliderJoint3D, ConeTwistJoint3D or Generic6DOFJoint3D." % [j.path, d.kind])
		_file = ""
		return
	if d.kind == "Slider" and d.turn_lower < d.turn_upper:
		_error(0, 0, "PGD0075", "Set both angular limits on slider %s to 0. Found lower %s and upper %s." % [j.path, rad_to_deg(d.turn_lower), rad_to_deg(d.turn_upper)])
		_file = ""
		return
	var ends := []
	for end in [d.a, d.b]:
		if end == "":
			ends.append({})
		elif bodies.has(end):
			ends.append(bodies[end])
		else:
			_error(0, 0, "PGD0076", "%s cannot join %s. Set Node A and Node B to physics bodies in this scene." % [j.path, end.trim_prefix("?")])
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
	var mparts := PackedStringArray()
	if float(d.get("break_force", 0.0)) > 0.0:
		mparts.append("breakForce = %s" % _float(float(d.break_force)))
	if float(d.get("break_torque", 0.0)) > 0.0:
		mparts.append("breakTorque = %s" % _float(float(d.break_torque)))
	var measured := (", Box3D.Measured { %s }" % ", ".join(mparts)) if not mparts.is_empty() else ""
	if scene == "":
		_emit("    Spawn(%s, Box3D.%s { %s }%s); // %s" % [joint, kind, ", ".join(settings), measured, j.path], "", 0)
		return
	out.append("%sSpawn(%s, Box3D.%s { %s }%s, GodotPart { root = root, node = -1 }); // %s" % [pad, joint, kind, ", ".join(settings), measured, j.path])


# A Joint2D of the main scene, as Box2D's (PurrBuild2D._joint): a PinJoint2D a revolute joint where the pin is, a
# GrooveJoint2D a wheel joint (the groove along the joint's own y, from its place, as long as its Length; Body B's
# anchor Initial Offset along it; B turns freely), a DampedSpringJoint2D a distance joint with a spring (from the
# joint's place on A to Length along its y on B, at its Rest Length). A joint to the world (a node left empty) is to a
# static body of its own where the joint is. Each frame is the joint's place and turn taken into its body's, so the
# joint's angle is 0 where the scene has the bodies.
func _joint_2d(j: Dictionary, bodies: Dictionary, scene := "", out: Array = [], pad := "    ") -> void:
	var d: Dictionary = j.joint
	var kinds := {"Pin": "RevoluteJoint", "Groove": "WheelJoint", "DampedSpring": "DistanceJoint"}
	_file = scene if scene != "" else ProjectSettings.get_setting("application/run/main_scene", "")
	if not kinds.has(d.kind):
		_error(0, 0, "PGD0075", "%s is a %s, which isn't supported. Use a PinJoint2D, GrooveJoint2D or DampedSpringJoint2D." % [j.path, d.kind])
		_file = ""
		return
	var ends := []
	for end in [d.a, d.b]:
		if end == "":
			ends.append({})
		elif bodies.has(end):
			ends.append(bodies[end])
		else:
			_error(0, 0, "PGD0076", "%s cannot join %s. Set Node A and Node B to physics bodies in this scene." % [j.path, end.trim_prefix("?")])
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
				_error(0, 0, "PGD0075", "%s needs a RigidBody2D and spring stiffness above zero." % j.path)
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
			if scene == "":
				_emit("    var %s = Spawn(Box2D.Body { type = Box2D.BodyType.Static, position = %s }); // %s's world" % [name, _float2(p), j.path], "", 0)
			else:
				out.append("%svar %s = Spawn(Box2D.Body { type = Box2D.BodyType.Static, position = %s, angle = rotation }, GodotPart { root = root, node = -1 }); // %s's world" % [pad, name, _under_root_2d(p), j.path])
			frames.append("anchor%s = float2(0.0, 0.0), angle%s = %s" % ["AB"[k], "AB"[k], _float(turn)])
			names.append(name)
			continue
		var place: Vector2 = e.node.position
		var angle: float = e.node.angle
		names.append(e.name)
		frames.append("anchor%s = %s, angle%s = %s" % ["AB"[k], _float2((p - place).rotated(-angle)), "AB"[k], _float(wrapf(turn - angle, -PI, PI))])
	var joint := "Box2D.Joint { a = %s, b = %s, %s, %s%s }" % [names[0], names[1], frames[0], frames[1], ", collideConnected = true" if d.collide else ""]
	if scene == "":
		_emit("    Spawn(%s, Box2D.%s { %s }); // %s" % [joint, kind, ", ".join(settings), j.path], "", 0)
	else:
		out.append("%sSpawn(%s, Box2D.%s { %s }, GodotPart { root = root, node = -1 }); // %s" % [pad, joint, kind, ", ".join(settings), j.path])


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
				_error(0, 0, "PGD0075", "Remove the limit, spring or motor on %s axis %s. Use a ConeTwistJoint3D for angular limits." % [j.path, "xyz"[axis]])
				return []
		return ["SphericalJoint", Quaternion.IDENTITY, settings]
	var lin := turning.is_empty() and moving.size() == 1
	if not (lin or (moving.is_empty() and turning.size() == 1)):
		_error(0, 0, "PGD0075", "%s moves on %s and turns on %s. Lock extra axes to make a weld, hinge, slider or ball joint." % [j.path, _axes(moving), _axes(turning)])
		return []
	var axis: int = moving[0] if lin else turning[0]
	var a: Dictionary = d.linear[axis] if lin else d.angular[axis]
	if a.limit:
		settings.append(("enableLimit = true, lowerTranslation = %s, upperTranslation = %s" if lin else "enableLimit = true, lowerAngle = %s, upperAngle = %s") % [_float(a.lower), _float(a.upper)])
	if a.spring and a.stiffness > 0.0:
		var mass := _joint_mass(ends, at, (d.rotation as Quaternion) * ([Vector3.RIGHT, Vector3.UP, Vector3.BACK][axis] as Vector3), lin)
		if mass <= 0.0:
			_error(0, 0, "PGD0075", "%s has a spring but joins no moving body. Connect it to a RigidBody3D." % j.path)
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
	var type: String = "Kinematic" if body.type in ["Area", "Character"] else body.type
	var b := PackedStringArray(["type = Box3D.BodyType." + type, "position = " + position, "rotation = " + rotation])
	if type == "Dynamic":
		b.append("mass = " + _float(body.get("mass", 1.0)))
		if body.get("velocity", Vector3.ZERO) != Vector3.ZERO:
			b.append("velocity = " + _float3(body.velocity))
		if body.get("spin", Vector3.ZERO) != Vector3.ZERO:
			b.append("angularVelocity = " + _float3(body.spin))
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
	if body.type == "Character":
		out.append(_character_3d(n))
	return out


func _character_3d(n: Dictionary) -> String:
	var c: Dictionary = n.body.get("character", {})
	var f := PackedStringArray()
	var vel: Vector3 = c.get("velocity", Vector3.ZERO)
	if vel != Vector3.ZERO:
		f.append("velocity = " + _float3(vel))
	f.append_array([
		"up = " + _float3(c.get("up", Vector3.UP)),
		"floorMaxAngle = " + _float(c.get("floor_max_angle", 0.785398)),
		"snap = " + _float(c.get("snap", 0.1)),
		"margin = " + _float(c.get("margin", 0.001)),
		"slides = %d" % int(c.get("slides", 4)),
		"@@meets:%d@@" % int(n.body.get("mask", 1)),   # `meets`, as the build ends (_resolve_filters)
	])
	if not c.get("stop_on_slope", true):
		f.append("stopOnSlope = false")
	if c.get("floating", false):
		_asked["float"] = true
		f.append_array(["floating = true", "wallMinSlide = " + _float(c.get("wall_min_slide", 0.261799))])
	var shapes: Array = n.body.get("shapes", [])
	if not shapes.is_empty():
		var s: Dictionary = shapes[0]
		match s.get("kind", ""):
			"Box":
				f.append_array(["shape = 0", "size = " + _float3(s.size), "offset = " + _float3(s.offset)])
			"Sphere":
				f.append_array(["shape = 1", "radius = " + _float(s.radius), "offset = " + _float3(s.offset)])
			"Capsule":
				f.append_array(["shape = 2", "radius = " + _float(s.radius), "height = " + _float(s.height), "offset = " + _float3(s.offset)])
	return "GodotCharacter3D { %s }" % ", ".join(f)


## A 2D body's Godot settings (PurrBuild2D._body) as Box2D.Body's fields, [name, value] each, its type first: those it
## has from the start, in GDScript's games and in C#'s (PurrBuildCSharp)
static func body_settings_2d(body: Dictionary) -> Array:
	var type: String = {"Character": "Kinematic", "Area": "Kinematic"}.get(body.type, body.type)
	var b := [["type", "Box2D.BodyType." + type]]
	if body.type == "Dynamic":
		if body.get("velocity", Vector2.ZERO) != Vector2.ZERO:
			b.append(["velocity", _float2(body.velocity)])
		if body.get("spin", 0.0) != 0.0:
			b.append(["spin", _float(body.spin)])
		if body.get("gravity_scale", 1.0) != 1.0:
			b.append(["gravityScale", _float(body.gravity_scale)])
		if body.get("linear_damp", 0.0) != 0.0:
			b.append(["linearDamping", _float(body.linear_damp)])
		if body.get("angular_damp", 0.0) != 0.0:
			b.append(["angularDamping", _float(body.angular_damp)])
		b.append(["sleepSpeed", _float(body.get("sleep_speed", 2.0) if body.get("can_sleep", true) else 0.0)])
		if body.get("lock_rotation", false):
			b.append(["fixedRotation", "true"])
		if body.get("continuous", false):
			b.append(["bullet", "true"])
		if body.get("sleeping", false):
			b.append(["asleep", "true"])
	if body.get("rewind", false):
		b.append(["rewind", "true"])
	return b


## A 2D node's components (PurrBuild2D's description): its Box2D.Body at `position` and `angle` with Godot's settings,
## its filter's mark, its first shape of each kind (_shapes_2d), and a CharacterBody2D's GodotCharacter2D
func _place_2d(n: Dictionary, position: String, angle: String) -> Array:
	var body: Dictionary = n.get("body", {})
	if body.is_empty():
		if n.get("class", "") == "":
			return []
		var p2: Vector2 = n.get("position", Vector2.ZERO)
		var sc2: Vector2 = n.get("scale", Vector2.ONE)
		if position.begins_with("position"):   # a made scene's, put where code puts its root
			return [_carried_at(n, position, angle)]
		var q := Quaternion(Vector3.BACK, float(n.get("angle", 0.0)))
		return ["Transform { localPosition = float3(%s, %s, 0.0), localRotation = %s, localScale = float3(%s, %s, 1.0) }" % [
			_float(p2.x), _float(p2.y), _quat(q), _float(sc2.x), _float(sc2.y)]]
	var settings := body_settings_2d(body)
	var b := PackedStringArray(["type = " + settings[0][1], "position = " + position])
	if angle != "0.0":
		b.append("angle = " + angle)
	for s in settings.slice(1):
		b.append("%s = %s" % s)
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
	if c.get("floating", false):
		_asked["float"] = true
		f.append_array(["floating = true", "wallMinSlide = " + _float(c.get("wall_min_slide", 0.261799))])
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
	# A OneWay is its entity's shapes' alike: the body's own where all of them are solid from the same side, else each
	# one-way shape is a part of its own
	var ways := {}
	for s in body.get("shapes", []):
		ways[s.get("one_way")] = true
	for s in body.get("shapes", []):
		if s.kind == "Unsupported":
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
		# Solid all around its up but straight sideways (an arc of a half turn would stop what comes at its sides)
		var way := ["Box2D.OneWay { angle = %s, arc = 3.1 }" % _float(s.one_way)] if s.has("one_way") else []
		if kinds.has(s.kind) or (not way.is_empty() and ways.size() > 1):
			extra.append([text] + way + [_filter_mark(body)])
		else:
			if own.is_empty():
				own.append_array(way)
			kinds[s.kind] = true
			own.append(text)
	if own.is_empty() and extra.is_empty():
		return []
	return [own] + extra


# Whether the match holds each shape and setting of a 2D body: a shape Box2D has no kind for (a WorldBoundaryShape2D,
# a SeparationRayShape2D), a body's own center of mass or inertia, and a character with no one
# shape to move by are said
func _shapes_held_2d(n: Dictionary, scene := "") -> bool:
	var body: Dictionary = n.get("body", {})
	var path: String = n.get("path", scene)
	var problems := []
	for s in body.get("shapes", []):
		if s.kind == "Unsupported":
			problems.append(["PGD0087", "%s's %s is a %s, which isn't supported. Use a rectangle, circle, capsule, segment, convex or concave polygon shape." % [path, s.path, s["class"]]])
	if body.get("custom_center", false):
		problems.append(["PGD0092", "%s has a custom center of mass, which isn't supported. Set Center of Mass Mode to Auto." % path])
	if body.get("inertia", 0.0) > 0.0:
		problems.append(["PGD0092", "%s has custom inertia (%s), which isn't supported. Set Inertia to 0, or use Lock Rotation to stop it turning." % [path, body.inertia]])
	if body.get("type", "") == "Character" and n.get("class", "") != "":
		var shapes: Array = body.get("shapes", [])
		if shapes.size() != 1 or not shapes[0].kind in ["Box", "Circle", "Capsule"]:
			problems.append(["PGD0093", "%s has %s. `move_and_slide` needs exactly one rectangle, circle or capsule CollisionShape2D." % [path, "no shape" if shapes.is_empty() else "%d shapes" % shapes.size() if shapes.size() > 1 else "a %s" % shapes[0].kind.to_lower()]])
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
			problem = "%s's %s is a %s, which isn't supported. Use a box, sphere, capsule, cylinder, convex, concave polygon or height map shape." % [path, s.path, s["class"]]
		elif s.kind in ["Mesh", "HeightField"] and body.type != "Static":
			code = "PGD0088"
			problem = "%s has a %s, which only a StaticBody3D supports. Use ConvexPolygonShape3D, boxes, spheres or capsules on moving bodies." % [path, "ConcavePolygonShape3D" if s.kind == "Mesh" else "HeightMapShape3D"]
		elif s.kind == "HeightField" and scene != "":
			code = "PGD0088"
			problem = "%s can't contain a HeightMapShape3D, because code instantiates it. Put the terrain in the main scene." % scene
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
		_error(0, 0, "PGD0084", "Found %d layer and mask combinations. Reuse combinations to stay within the limit of %d." % [keys.size(), RAY_BIT])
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
	# A ray, and what a 3D character's own casts meet: what its mask has of each body's layer; nothing to write where it
	# has every body's
	var re := RegEx.create_from_string(", @@(ray|meets):(-?\\d+)@@")
	for m in re.search_all(s):
		var ray := int(m.get_string(2))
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
			if m.get_string(1) == "meets":
				text = ", meets = 0x%x" % bits
		s = s.replace(m.get_string(0), text)
	return s


## The components of a node of `cls`, each of its chain's with the node's values of that class's fields: `Enemy { hp
## = 3 }, Boss { rage = 1.0 }`
func _chain_values(cls: String, values: Dictionary, anim_desc := {}) -> Array:
	var out := []
	for c in _classes[cls].chain:
		out.append("%s { %s }" % [c, ", ".join(_field_values(c, values))])
	if _behavior_agent_classes.has(cls):
		out.append("BehaviorTrees.Agent { }")
	if _animator_classes.has(cls) or not anim_desc.is_empty():
		uses_animator = true
		if not anim_desc.is_empty():
			_baked_animators[str(anim_desc.purr_name)] = anim_desc
		out.append(PurrBuildAnimator.component_expr(anim_desc))
	return out


func _emit_baked_animators() -> void:
	if _baked_animators.is_empty():
		return
	uses_animator = true
	var ev_types := {}
	for sig_name in _signals:
		var s: Dictionary = _signals[sig_name]
		var flist := []
		for p in s.params:
			var pt := str(p.get("type", ""))
			var mapped := "float" if pt == "float" else ("int" if pt == "int" else ("string" if pt == "String" else ""))
			if mapped != "":
				flist.append({"name": str(p.name), "type": mapped})
		ev_types[sig_name] = {"purr_type": "Godot.Signals." + sig_name, "fields": flist}
	var text := PurrBuildAnimator.emit_purr(_baked_animators.values(), ev_types, _animator_triggers)
	if text != "":
		_emit("\n// Baked AnimationTree controllers (PurrBuildAnimator)\n" + text, "", 0)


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
		elif resolve_enum(t, cls) != "":
			var ek := resolve_enum(t, cls)
			if typeof(values[name]) == TYPE_INT:
				v = "%s(%d)" % [_enums[ek].purr, int(values[name])]
		elif TYPES.has(t) or t.begins_with("Array["):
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
		var place := "float2 position, float rotation" if put_flat(_classes[cls].base) else "float3 position, quaternion rotation"
		for i in scenes.size():
			var info: Dictionary = _scene_info[i]
			if info.get("class", "") != cls:
				continue
			values.append("        if (scene == %d) return %s { %s };" % [i, cls, ", ".join(_field_values(cls, info.get("fields", {})))])
			if not _shapes_held(info, scenes[i].path):
				continue
			var parts := _place(info, "position", "rotation")
			for anc in _classes[cls].chain.slice(0, -1):   # its ancestors', as the scene has them
				parts.append("%s { %s }" % [anc, ", ".join(_field_values(anc, info.get("fields", {})))])
			parts.append("value")
			if _behavior_agent_classes.has(cls):
				parts.append("BehaviorTrees.Agent { }")
			var anim_desc: Dictionary = info.get("animator", {})
			if _animator_classes.has(cls) or not anim_desc.is_empty():
				uses_animator = true
				if not anim_desc.is_empty():
					_baked_animators[str(anim_desc.purr_name)] = anim_desc
				parts.append(PurrBuildAnimator.component_expr(anim_desc))
			var scene_comps := []
			for comp in info.get("components", []):
				var ccls: String = comp.get("class", "")
				if _classes.has(ccls):
					parts.append_array(_chain_values(ccls, comp.get("fields", {})))
					scene_comps.append({"path": comp.path, "class": ccls, "part_node": -1})
			var owned := parts.duplicate()
			owned.append("Owner { player = owner }")
			owned.append("GodotScene { scene = %d }" % i)
			parts.append("GodotScene { scene = %d }" % i)
			var nest := _nest(i, info, scene_comps)
			if not scene_comps.is_empty():
				scenes[i]["components"] = scene_comps
			if not nest.is_empty():
				nests.append("    void Nest%d(Entity root, %s value, %s, bool owned, PlayerID owner)\n    {\n%s\n    }" % [i, cls,
					place, "\n".join(nest)])
				if not info.get("body", {}).is_empty() and info.nested.any(func(n): return n.get("parent", "") == "."):
					# A body a simulated node is nested under: its Transform follows it (Godot_FollowBody)
					parts.insert(1, _carried_at(info, "position", "rotation"))
					owned.insert(1, parts[1])
					_carries = true
			var extra := _parts(info)
			if extra.is_empty() and nest.is_empty():
				spawns.append("        if (scene == %d)\n        {\n            if (owned) return Spawn(%s);\n            return Spawn(%s);\n        }" % [i, ", ".join(owned), ", ".join(parts)])
				continue
			# A body of several shapes of a kind: its parts, each an entity of its own
			var mine := PackedStringArray()
			var theirs := PackedStringArray()
			for p in extra:
				mine.append("                Spawn(%s.Part { of = ownedBody }, %s);" % [box(), ", ".join(p)])
				theirs.append("            Spawn(%s.Part { of = body }, %s);" % [box(), ", ".join(p)])
			if not nest.is_empty():
				mine.append("                Nest%d(ownedBody, value, position, rotation, owned, owner);" % i)
				theirs.append("            Nest%d(body, value, position, rotation, owned, owner);" % i)
			spawns.append("        if (scene == %d)\n        {\n            if (owned)\n            {\n                var ownedBody = Spawn(%s);\n%s\n                return ownedBody;\n            }\n            var body = Spawn(%s);\n%s\n            return body;\n        }" % [
				i, ", ".join(owned), "\n".join(mine), ", ".join(parts), "\n".join(theirs)])
		if spawns.is_empty():
			var site: Dictionary = _spawned[cls]
			_file = site.file
			_error(site.line, site.col, "PGD0063", "No scene has a %s root. Assign its PackedScene in the Inspector or preload the scene." % cls)
			_file = ""
			continue
		_emit("    %s %s(int scene)\n    {\n%s\n        return %s { };\n    }" % [cls, cls, "\n".join(values), cls], "", 0)
		for nest in nests:
			_emit(nest, "", 0)
		_emit("    Entity Spawn%s(int scene, %s, %s value, bool owned, PlayerID owner)\n    {\n%s\n        Debug.Log($\"Purr: no scene with a %s at its root is number {scene}: set the PackedScene in the Inspector\");\n        return default;\n    }" % [
			cls, place, cls, "\n".join(spawns), cls], "", 0)
	_emit("}", "", 0)


# The nodes under the root of a scene code instantiates (scene `i`), as the lines of Godot.Scenes.Nest<i>: each put
# where the root is put, under the root (or the simulated node it's nested under) so that it goes when the root does,
# and its joints; [] for a scene that has none. The runner finds the ones it shows by GodotPart, in the root's node.
func _nest(i: int, info: Dictionary, scene_comps: Array = []) -> Array:
	var nested: Array = info.get("nested", [])
	if nested.is_empty() and _linked(info).is_empty():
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
	var flat: bool = info.get("flat", false)
	if not info.get("body", {}).is_empty():
		bodies["."] = {"name": "root", "node": {"position": Vector2.ZERO, "angle": 0.0, "body": info.body} if flat
			else {"position": Vector3.ZERO, "rotation": Quaternion.IDENTITY}}
	if flat and not nested.is_empty():
		out.append("%svar across = float2(Math.Cos(rotation), Math.Sin(rotation));" % pad)
		out.append("%svar down = float2(-across.y, across.x);" % pad)
	var names := {".": "root"}
	var index := {}
	for k in nested.size():
		var n: Dictionary = nested[k]
		if n.has("joint") or not _shapes_held(n, path):
			continue
		var cls: String = n.get("class", "")
		var at := _under_root_2d(n.position) if flat else "position + rotation * %s" % _float3(n.position)
		var turn := "rotation + %s" % _float(n.angle) if flat else "rotation * %s" % _quat(n.rotation)
		var parts := _place(n, at, turn)
		if parts.is_empty():
			continue
		if above.has(n.path) and not n.get("body", {}).is_empty():
			parts.insert(1, _carried_at(n, at, turn))
			_carries = true
		if cls != "":
			if not _classes.has(cls):
				continue
			parts.append_array(_chain_values(cls, n.fields, n.get("animator", {})))
		var up: String = n.get("parent", "")
		var part_idx := shown.size()
		var n_comps: Array = n.get("components", [])
		for comp in n_comps:
			var ccls: String = comp.get("class", "")
			if _classes.has(ccls):
				parts.append_array(_chain_values(ccls, comp.get("fields", {})))
				scene_comps.append({"path": comp.path, "class": ccls, "part_node": part_idx})
		if cls != "" or not n_comps.is_empty() or n.body.type != "Static":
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
		if n.get("body", {}).is_empty():
			# Placed under its parent, the root or the simulated node it's nested under (a body is placed in the world)
			out.append("%s%s.SetParent(%s);" % [pad, name, names.get(up, "root")])
		if cls != "":
			out.append("%sif (owned) %s.Add(Owner { player = owner });" % [pad, name])
		for p in _parts(n):
			out.append("%sSpawn(%s.Part { of = %s }, %s, GodotPart { root = root, node = -1 });" % [pad, box(), name, ", ".join(p)])
	for l in _links(info, names, path, "value"):
		out.append(pad + l)
	for n in nested:
		if names.has(n.path):
			for l in _links(n, names, path):
				out.append(pad + l)
	for j in joints:
		_joint(j, bodies, path, out, pad)
	scenes[i]["parts"] = shown
	if not out.is_empty():
		_parted = true
	return out


## Whether code that makes a node of this base puts it in 2D: at a float2, turned by an angle
static func put_flat(base: String) -> bool:
	return base in FLAT_BASES or base == "SimulatedIdentity2D"


# Where a 2D node under a made scene's root goes, by the axes _nest works out of where the root is put
static func _under_root_2d(at: Vector2) -> String:
	return "position + across * %s + down * %s" % [_float(at.x), _float(at.y)]


# A node's Transform where it's put, a body's too where a simulated node is nested under it (Godot_FollowBody): a 2D
# one's place is a float2 and its turn an angle
static func _carried_at(n: Dictionary, at: String, turn: String) -> String:
	if n.get("flat", false):
		return "Transform { localPosition = float3((%s).x, (%s).y, 0.0), localRotation = quaternion.AxisAngle(float3(0.0, 0.0, 1.0), %s), localScale = float3(%s, %s, 1.0) }" % [
			at, at, turn, _float(n.scale.x), _float(n.scale.y)]
	return "Transform { localPosition = %s, localRotation = %s, localScale = %s }" % [at, turn, _float3(n.scale)]


# `[Shown]` events emitted for `Simulated.view(func(): ...)` and `Simulated.view_verified(func(): ...)`
func _view_events_code() -> void:
	if _view_events.is_empty():
		return
	_emit("\n// View lambdas sent from simulated code to this machine (Simulated.view / Simulated.view_verified)\nnamespace Godot.Views\n{", "", 0)
	for ev in _view_events:
		var fields := PackedStringArray(["Entity self;", "int line;"])
		for f in ev.fields:
			fields.append("%s %s;" % [f.purr, f.name])
		_emit("    [Shown] event %s { %s }" % [ev.name, " ".join(fields)], ev.file, ev.line)
	_emit("}", "", 0)


# The match's own time scale (Match.time_scale): emitted only when simulated code writes Match.time_scale
func _time_scale_code() -> void:
	if not _time_scaled:
		return
	_emit("""
// The match's own time scale (Match.time_scale in simulated code), the same on every machine
namespace Godot
{
    singleton MatchTime
    {
        [Snap] float timeScale = 1.0;
        float deltaTime;
        float time;
        float fixedTime;
        double ticks;
        float owed;
        long steps;
        bool fixedStep;
    }

    system MatchTimeTicks(mut MatchTime clock, Time time)
    {
        clock.deltaTime = clock.timeScale * time.dt;
        clock.time = float(clock.ticks) * time.dt;
        clock.fixedTime = float(clock.steps) * time.dt;
        clock.ticks = clock.ticks + clock.timeScale;
        clock.owed = clock.owed + clock.timeScale;
        clock.fixedStep = clock.owed >= 1.0;
        if (clock.fixedStep)
        {
            clock.owed = clock.owed - 1.0;
            clock.steps = clock.steps + 1;
        }
    }

    float MatchTimeSet(float was, float wanted)
    {
        if (wanted != wanted)
        {
            Debug.Log($"Match.time_scale can't be NaN. It stays {was}.");
            return was;
        }
        if (wanted < 0.0)
        {
            Debug.Log($"Match.time_scale can't be {wanted}, below 0. It stays {was}.");
            return was;
        }
        if (wanted > 100.0)
        {
            Debug.Log($"Match.time_scale can't be {wanted}, above 100. It stays {was}.");
            return was;
        }
        if (wanted > 1.0) return 1.0;
        return wanted + 0.0;
    }

    float MatchTimeWait(float seconds, float dt)
    {
        if (!(seconds > 0.0)) return 1.0;
        float ticks = seconds / dt;
        if (!(ticks < 2147483520.0)) return 2147483520.0;
        return Math.Max(1.0, Math.Floor(ticks + 0.5));
    }""".replace("\r", ""), "", 0)
	if physics:
		var hold_fn := "b2t_hold" if flat else "b3t_hold"
		_emit("""
    [After(MatchTimeTicks), Before(%s.Simulate)]
    system HoldForTimeScale(MatchTime clock)
    {
        if (!clock.fixedStep) HoldStep();
    }

    [NativeName("%s")]
    extern void HoldStep();""".replace("\r", "") % [box(), hold_fn], "", 0)
	if uses_animator:
		_emit("""
    [After(MatchTimeTicks), Before(Animator.AnimatorStages.Step)]
    system ScaleAnimatorForTimeScale(MatchTime clock, mut Animator.Clock animatorClock)
    {
        animatorClock.timeScale = clock.timeScale;
    }""".replace("\r", ""), "", 0)
	_emit("}", "", 0)


# What the runner hears of Purr's own events, as predicted and as verified, for this machine's code: players joining
# and leaving (Simulated.player_joined / player_left) and a simulated node's entity made and destroyed (its spawned /
# destroyed). An entity's own as predicted is the match's where it has a `with` filter, the local world's without:
# one each for the main scene's nodes and the scenes code instantiates, where the game has them.
func _heard_taps() -> void:
	_emit("\n// What this machine's code hears of Purr's own events (the runner's signals)", "", 0)
	for e in ["PlayerJoined", "PlayerLeft", "Spawned", "Destroyed", "Shown", "Hidden"]:
		if e == "Spawned" and (uses_chunks or uses_visibility):
			continue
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
	var tap_keys := _changed_taps.keys()
	tap_keys.sort()
	for tk in tap_keys:
		_emit(_changed_taps[tk], "", 0)


# The lines of a character's code that are for what the scripts ask of its moves: one that ends in `// @slid` is there
# only where they read the slide collisions, and so on (_asked)
func _only_asked(text: String) -> String:
	var out := PackedStringArray()
	for line in text.replace("\r", "").split("\n"):   # (a checkout's line ends aren't the text's)
		var at := line.rfind(" // @")
		if at < 0:
			out.append(line)
		elif Array(line.substr(at + 5).split("|")).any(func(a): return _asked.has(a)):
			out.append(line.substr(0, at))
	return "\n".join(out)


# A CharacterBody2D's state and Godot's move_and_slide, as the match has them (notes/godot/physics2d.md, Characters):
# its shape cast along its velocity by the tick's length, stopped where it meets something its mask has, slid along
# that, up to `slides` times, each hit a floor, a wall or a ceiling by floor_max_angle against up_direction; kept on
# the floor it stood on (floor_snap_length) while it doesn't go up. Box2D's cast stops a slop short of what it meets
# (0.005 m) and says nothing of which way out where it starts that close, so a character is kept two slops away
# (Provisional: Godot's keeps safe_margin, 0.08 pixels). The body is Box2D's kinematic one, given the speed that takes
# it where the casts said over the step, so it pushes what it walks into; still after the step (Godot_CharacterStill).
func _character_code() -> void:
	var slop := 0.005 * PIXELS_PER_METER
	_emit(_only_asked("""
// What a move met: Godot's KinematicCollision2D // @move|slid
struct GodotCollision2D // @move|slid
{ // @move|slid
    bool there; // @move|slid
    Entity entity; // @move|slid
    float2 point; // @move|slid
    float2 normal; // @move|slid
    float2 travel; // @move|slid
    float2 remainder; // @move|slid
} // @move|slid
 // @move|slid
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
    Entity floor; // What its move in this tick left it standing on, until Godot_CharacterRides has read it
    float2 floorVelocity; // How fast that goes, which it keeps as it leaves it
    bool floating; // Motion Mode's Floating: no floor and no ceiling, all it meets is a wall // @float
    float wallMinSlide; // @float
    List<GodotCollision2D> slid; // @slid
    float2 realVelocity; // @real
    float2 lastMotion; // @last
}

// A character moves only by move_and_slide, in the tick it's called
[After(Box2D.PhysicsStages.Step)]
system Godot_CharacterStill(mut Box2D.Body body, with GodotCharacter2D)
{
    body.velocity = float2(0.0, 0.0);
}

// What moves under a character takes it along. Every script has run, so what they moved in this tick is known, whichever
// ran first. What it stands on is still where the last step left it, so only what else is in the way stops it
[Before(Box2D.PhysicsStages.Step)]
system Godot_CharacterRides(Box2D.Physics physics, mut Box2D.Body body, mut GodotCharacter2D character, World world, Time time)
{
    Entity on = character.floor;
    character.floor = default;
    if (on == default || !world.TryGet<Box2D.Body>(on, out var under) || under.type == Box2D.BodyType.Static)
    {
        character.floorVelocity = float2(0.0, 0.0);
        return;
    }
    float2 at = body.position + body.velocity * time.dt;
    float2 arm = at - under.stepPosition;
    float turned = under.angle - under.stepAngle;
    mut float2 ride = (under.velocity + float2(-arm.y, arm.x) * under.spin) * time.dt;
    if (turned != 0.0 || under.position != under.stepPosition)
    {
        float s = Math.Sin(turned);
        float c = Math.Cos(turned);
        ride = under.position + float2(arm.x * c - arm.y * s, arm.x * s + arm.y * c) - at;
    }
    character.floorVelocity = ride / time.dt;
    if (Math.LengthSq(ride) < 0.000001) return;
    mut var filter = Box2D.QueryFilter { };
    if (world.TryGet<Box2D.CollisionFilter>(this, out var its)) filter = Box2D.QueryFilter { mask = its.mask };
    filter.oneWay = true;
    bool met = Godot.Characters.CastCharacter(physics, body, character, at, ride, out var hit, filter);
    if (met && hit.entity != on && Math.Dot(hit.normal, ride) < 0.0) ride = ride * hit.fraction;
    body.velocity += ride / time.dt;
    character.realVelocity += ride / time.dt; // @real
}

namespace Godot.Characters
{
    GodotCollision2D LastSlid(GodotCharacter2D c) // @slid
    { // @slid
        if (c.slid.count == 0) return default; // @slid
        return c.slid[c.slid.count - 1]; // @slid
    } // @slid
 // @slid
    // As far along `motion` as it goes, after what moved it before in this tick, and what it met // @move
    GodotCollision2D MoveAndCollide(Box2D.Physics physics, mut Box2D.Body body, GodotCharacter2D c, float2 motion, float dt, Box2D.QueryFilter meets = default) // @move
    { // @move
        mut var filter = meets; // @move
        filter.oneWay = true; // @move
        float2 from = body.position + body.velocity * dt; // @move
        mut GodotCollision2D met = default; // @move
        mut float2 travel = motion; // @move
        if (Math.LengthSq(motion) < 0.000001) return met; // @move
        if (CastCharacter(physics, body, c, from, motion, out var hit, filter)) // @move
        { // @move
            float2 n = Math.LengthSq(hit.normal) < 0.5 ? -Math.Normalize(motion) : hit.normal; // @move
            if (Math.Dot(n, motion) < 0.0) // @move
            { // @move
                travel = motion * hit.fraction + n * %s; // @move
                met = GodotCollision2D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = travel, remainder = motion - travel }; // @move
            } // @move
        } // @move
        body.velocity += travel / dt; // @move
        return met; // @move
    } // @move
 // @move
    bool CastCharacter(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 from, float2 motion, out Box2D.RayHit hit, Box2D.QueryFilter filter)
    {
        if (c.shape == 1) return physics.Cast(Box2D.Circle { radius = c.radius, offset = c.offset }, from, body.angle, from + motion, out hit, body, false, filter);
        if (c.shape == 2) return physics.Cast(Box2D.Capsule { a = c.a, b = c.b, radius = c.radius }, from, body.angle, from + motion, out hit, body, false, filter);
        return physics.Cast(Box2D.Box { size = c.size, offset = c.offset }, from, body.angle, from + motion, out hit, body, false, filter);
    }

    bool MoveAndSlide(Box2D.Physics physics, mut Box2D.Body body, mut GodotCharacter2D c, float dt, Box2D.QueryFilter meets = default)
    {
        mut var filter = meets;
        filter.oneWay = true; // Up through a one-way platform, and onto it
        if (c.floating) return MoveFloating(physics, body, c, dt, filter); // @float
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
        c.slid.Clear(); // @slid
        c.lastMotion = float2(0.0, 0.0); // @last
        for (mut int i = 0; i < c.slides; i++)
        {
            if (Math.LengthSq(motion) < 0.000001) break;
            bool met = CastCharacter(physics, body, c, at, motion, out var hit, filter);
            if (!met)
            {
                c.lastMotion = motion; // @last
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
            c.lastMotion = motion * hit.fraction + n * (gap - slop); // @last
            c.slid.Add(GodotCollision2D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = motion * hit.fraction + n * (gap - slop), remainder = rest }); // @slid
            float up = Math.Dot(n, c.up);
            if (up >= floor)
            {
                c.onFloor = true;
                c.floorNormal = n;
                c.floor = hit.entity;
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
                c.floor = under.entity;
            }
        }
        body.velocity = (at - body.position) / dt;
        if (was && !c.onFloor)
        {
            // It jumps or walks off with the speed of what it stood on (Platform On Leave: Add Velocity)
            c.velocity += c.floorVelocity;
            body.velocity += c.floorVelocity;
        }
        c.realVelocity = body.velocity; // @real
        return collided;
    }""" % [_float(slop), _float(slop), _float(2.0 * slop)]) + _floating(true) + "\n}", "", 0)


func _character_3d_code() -> void:
	_emit(_only_asked("""
// What a move met: Godot's KinematicCollision3D // @move|slid
struct GodotCollision3D // @move|slid
{ // @move|slid
    bool there; // @move|slid
    Entity entity; // @move|slid
    float3 point; // @move|slid
    float3 normal; // @move|slid
    float3 travel; // @move|slid
    float3 remainder; // @move|slid
} // @move|slid
 // @move|slid
// A CharacterBody3D's velocity, Godot's move_and_slide settings, the shape it's cast as and what its last move met
component GodotCharacter3D
{
    float3 velocity;
    float3 up = float3(0.0, 1.0, 0.0);
    float floorMaxAngle = 0.785398;
    long meets = -1; // What its mask has, of the bodies' layers (Box3D.QueryFilter's mask), -1 for every body
    float snap = 0.1;
    float margin = 0.001;
    int slides = 4;
    bool stopOnSlope = true;
    int shape = 2; // 0 a box (size, offset), 1 a sphere (radius, offset), 2 a capsule (radius, height, offset)
    float3 size = float3(1.0, 2.0, 1.0);
    float3 offset;
    float radius = 0.5;
    float height = 2.0;
    bool onFloor;
    bool onWall;
    bool onCeiling;
    float3 floorNormal;
    float3 wallNormal;
    Entity floor; // What its move in this tick left it standing on, until Godot_Character3DRides has read it
    float3 floorVelocity; // How fast that goes, which it keeps as it leaves it
    bool floating; // Motion Mode's Floating: no floor and no ceiling, all it meets is a wall // @float
    float wallMinSlide; // @float
    List<GodotCollision3D> slid; // @slid
    float3 realVelocity; // @real
    float3 lastMotion; // @last
}

// A 3D character moves only by move_and_slide, in the tick it's called
[After(Box3D.PhysicsStages.Step)]
system Godot_Character3DStill(mut Box3D.Body body, with GodotCharacter3D)
{
    body.velocity = float3(0.0, 0.0, 0.0);
}

// What moves under a character takes it along. Every script has run, so what they moved in this tick is known, whichever
// ran first. What it stands on is still where the last step left it, so only what else is in the way stops it
[Before(Box3D.PhysicsStages.Step)]
system Godot_Character3DRides(Box3D.Physics physics, mut Box3D.Body body, mut GodotCharacter3D character, World world, Time time)
{
    Entity on = character.floor;
    character.floor = default;
    if (on == default || !world.TryGet<Box3D.Body>(on, out var under) || under.type == Box3D.BodyType.Static)
    {
        character.floorVelocity = float3(0.0, 0.0, 0.0);
        return;
    }
    float3 at = body.position + body.velocity * time.dt;
    float3 arm = at - under.stepPosition;
    mut float3 ride = (under.velocity + Math.Cross(under.angularVelocity, arm)) * time.dt;
    if (under.position != under.stepPosition || under.rotation.value != under.stepRotation.value)
    {
        ride = under.position + Math.Rotate(under.rotation, Math.Rotate(Math.Inverse(under.stepRotation), arm)) - at;
    }
    character.floorVelocity = ride / time.dt;
    if (Math.LengthSq(ride) < 0.00000001) return;
    bool met = Godot.Characters3D.CastCharacter(physics, body, character, at, ride, out var hit);
    if (met && hit.entity != on && Math.Dot(hit.normal, ride) < 0.0) ride = ride * hit.fraction;
    body.velocity += ride / time.dt;
    character.realVelocity += ride / time.dt; // @real
}

namespace Godot.Characters3D
{
    GodotCollision3D LastSlid(GodotCharacter3D c) // @slid
    { // @slid
        if (c.slid.count == 0) return default; // @slid
        return c.slid[c.slid.count - 1]; // @slid
    } // @slid
 // @slid
    // As far along `motion` as it goes, after what moved it before in this tick, and what it met // @move
    GodotCollision3D MoveAndCollide(Box3D.Physics physics, mut Box3D.Body body, GodotCharacter3D c, float3 motion, float dt) // @move
    { // @move
        float3 from = body.position + body.velocity * dt; // @move
        mut GodotCollision3D met = default; // @move
        mut float3 travel = motion; // @move
        if (Math.LengthSq(motion) < 0.0000000001) return met; // @move
        if (CastCharacter(physics, body, c, from, motion, out var hit)) // @move
        { // @move
            float3 n = Math.LengthSq(hit.normal) < 0.5 ? -Math.Normalize(motion) : hit.normal; // @move
            if (Math.Dot(n, motion) < 0.0) // @move
            { // @move
                travel = motion * hit.fraction + n * Math.Max(c.margin, 0.002); // @move
                met = GodotCollision3D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = travel, remainder = motion - travel }; // @move
            } // @move
        } // @move
        body.velocity += travel / dt; // @move
        return met; // @move
    } // @move
 // @move
    bool CastCharacter(Box3D.Physics physics, Box3D.Body body, GodotCharacter3D c, float3 from, float3 motion, out Box3D.RayHit hit)
    {
        mut var filter = Box3D.QueryFilter { };
        if (c.meets != -1) filter = Box3D.QueryFilter { category = 0x4000000000000000, mask = c.meets };
        if (c.shape == 1) return physics.Cast(Box3D.Sphere { radius = c.radius, offset = c.offset }, from, body.rotation, from + motion, out hit, body, false, true, filter);
        if (c.shape == 2) return physics.Cast(Box3D.Capsule { radius = c.radius, height = c.height, offset = c.offset }, from, body.rotation, from + motion, out hit, body, false, true, filter);
        return physics.Cast(Box3D.Box { size = c.size, offset = c.offset }, from, body.rotation, from + motion, out hit, body, false, true, filter);
    }

    bool MoveAndSlide(Box3D.Physics physics, mut Box3D.Body body, mut GodotCharacter3D c, float dt)
    {
        if (c.floating) return MoveFloating(physics, body, c, dt); // @float
        float gap = Math.Max(c.margin, 0.002);
        float floor = Math.Cos(c.floorMaxAngle) - 0.0001;
        bool was = c.onFloor;
        c.onFloor = false;
        c.onWall = false;
        c.onCeiling = false;
        mut bool collided = false;
        mut bool recovered = false;
        mut float3 at = body.position;
        mut float3 motion = c.velocity * dt;
        c.slid.Clear(); // @slid
        c.lastMotion = float3(0.0, 0.0, 0.0); // @last
        for (mut int i = 0; i < c.slides; i++)
        {
            if (Math.LengthSq(motion) < 0.000001) break;
            bool met = CastCharacter(physics, body, c, at, motion, out var hit);
            if (!met)
            {
                c.lastMotion = motion; // @last
                at += motion;
                break;
            }
            collided = true;
            if (Math.LengthSq(hit.normal) < 0.5)
            {
                float3 hMotion = motion - c.up * Math.Dot(motion, c.up);
                if (Math.LengthSq(hMotion) > 0.000001)
                {
                    float3 back = -Math.Normalize(hMotion);
                    at += back * (gap * 2.0);
                    c.lastMotion = back * (gap * 2.0); // @last
                    c.slid.Add(GodotCollision3D { there = true, entity = hit.entity, point = hit.point, normal = back, travel = back * (gap * 2.0), remainder = motion }); // @slid
                    c.onWall = true;
                    c.wallNormal = back;
                    float intoW = Math.Dot(c.velocity, back);
                    if (intoW < 0.0) c.velocity -= back * intoW;
                    motion = c.up * Math.Dot(motion, c.up);
                    continue;
                }
                if (!recovered)
                {
                    recovered = true;
                    float3 lifted = at + c.up * (gap * 2.0);
                    bool stillIn = CastCharacter(physics, body, c, lifted, motion, out var checkHit);
                    if (!stillIn || Math.LengthSq(checkHit.normal) >= 0.5)
                    {
                        at = lifted;
                        continue;
                    }
                }
                break;
            }
            float3 n = hit.normal;
            float up = Math.Dot(n, c.up);
            if (up >= floor && c.stopOnSlope && Math.LengthSq(motion - c.up * Math.Dot(motion, c.up)) < 0.000001)
            {
                c.onFloor = true;
                c.floorNormal = n;
                c.floor = hit.entity;
                float downDist = -Math.Dot(motion, c.up) * hit.fraction - gap;
                if (downDist > 0.0) at -= c.up * downDist;
                c.lastMotion = c.up * -Math.Max(downDist, 0.0); // @last
                c.slid.Add(GodotCollision3D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = c.up * -Math.Max(downDist, 0.0), remainder = motion * (1.0 - hit.fraction) }); // @slid
                float intoF = Math.Dot(c.velocity, c.up);
                if (intoF < 0.0) c.velocity -= c.up * intoF;
                break;
            }
            at += motion * hit.fraction + n * gap;
            mut float3 rest = motion * (1.0 - hit.fraction);
            c.lastMotion = motion * hit.fraction + n * gap; // @last
            c.slid.Add(GodotCollision3D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = motion * hit.fraction + n * gap, remainder = rest }); // @slid
            if (up >= floor)
            {
                c.onFloor = true;
                c.floorNormal = n;
                c.floor = hit.entity;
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
        if (!c.onFloor && Math.Dot(c.velocity, c.up) <= 0.0)
        {
            float probe = was ? (c.snap + gap) : (gap * 2.0);
            float3 down = c.up * -probe;
            bool met = CastCharacter(physics, body, c, at, down, out var under);
            if (met && Math.LengthSq(under.normal) >= 0.5 && Math.Dot(under.normal, c.up) >= floor)
            {
                float drop = under.fraction * probe - gap;
                if (drop > 0.0) at -= c.up * drop;
                c.onFloor = true;
                c.floorNormal = under.normal;
                c.floor = under.entity;
            }
        }
        body.velocity = (at - body.position) / dt;
        if (was && !c.onFloor)
        {
            // It jumps or walks off with the speed of what it stood on (Platform On Leave: Add Velocity)
            c.velocity += c.floorVelocity;
            body.velocity += c.floorVelocity;
        }
        c.realVelocity = body.velocity; // @real
        return collided;
    }""") + _floating(false) + "\n}", "", 0)


# Godot's move_and_slide in Floating motion mode, for a character in 2D or 3D, where a scene has one: stopped where it
# meets something, then along it with the length its move had left, the speed kept as the script set it; not along what
# it meets more squarely than wall_min_slide_angle
func _floating(is_flat: bool) -> String:
	if not _asked.has("float"):
		return ""
	var text := _only_asked("""

    bool MoveFloating(@Box@.Physics physics, mut @Box@.Body body, mut GodotCharacter@D@ c, float dt@takes@)
    {
        c.onFloor = false;
        c.onWall = false;
        c.onCeiling = false;
        c.floor = default;
        mut bool collided = false;
        mut @float@ at = body.position;
        mut @float@ motion = c.velocity * dt;
        c.slid.Clear(); // @slid
        c.lastMotion = default; // @last
        for (mut int i = 0; i < c.slides; i++)
        {
            float length = Math.Length(motion);
            if (length < 0.00001) break;
            if (!CastCharacter(physics, body, c, at, motion, out var hit@gives@))
            {
                c.lastMotion = motion; // @last
                at += motion;
                break;
            }
            collided = true;
            // It starts touching something: back the way it came, as nothing says which way out is
            bool touching = Math.LengthSq(hit.normal) < 0.5;
            @float@ n = touching ? motion / -length : hit.normal;
            // As far as leaves the gap it keeps, or out to it: what's left of the move is slid, so the gap costs no speed
            float gap = @gap@;
            float facing = Math.Max(-Math.Dot(n, motion), 0.00001); // How much nearer the whole move takes it
            float near = touching ? 0.0 : hit.fraction * facing;
            float went = Math.Max(near - gap, 0.0) / facing;
            @float@ travel = motion * went + n * Math.Max(gap - near, 0.0);
            @float@ rest = motion * (1.0 - went);
            at += travel;
            c.lastMotion = travel; // @last
            c.slid.Add(GodotCollision@D@ { there = true, entity = hit.entity, point = hit.point, normal = n, travel = travel, remainder = rest }); // @slid
            c.onWall = true;
            c.wallNormal = n;
            if (c.wallMinSlide > 0.0 && -Math.Dot(n, c.velocity) > Math.Cos(c.wallMinSlide + 0.01) * Math.Length(c.velocity)) break;
            @float@ along = rest - n * Math.Dot(rest, n);
            float left = Math.Length(along);
            if (left < 0.00001) break;
            motion = i == 0 ? along * (length * (1.0 - went) / left) : along;
            if (Math.Dot(motion, c.velocity) <= 0.0) break;
        }
        body.velocity = (at - body.position) / dt;
        c.realVelocity = body.velocity; // @real
        return collided;
    }""")
	var gap := _float(0.005 * PIXELS_PER_METER) if is_flat else "Math.Max(c.margin, 0.002)"
	var parts := {"@Box@": "Box2D" if is_flat else "Box3D", "@D@": "2D" if is_flat else "3D", "@float@": "float2" if is_flat else "float3", "@gap@": gap,
		"@takes@": ", Box2D.QueryFilter filter" if is_flat else "", "@gives@": ", filter" if is_flat else ""}
	for part in parts:
		text = text.replace(part, parts[part])
	return text


func _godot_helpers() -> void:
	if _helpers_used.is_empty() and _extra_helpers.is_empty():
		return
	_emit("\n// What the scripts call of Godot's nodes, on another entity\nnamespace Godot\n{", "", 0)
	if _helpers_used.has("OwnerOf"):
		_emit("    PlayerID OwnerOf(World world, Entity e)\n    {\n        if (world.TryGet<Owner>(e, out var o)) return o.player;\n        return default;\n    }", "", 0)
	if _helpers_used.has("IsDynamic"):
		_emit("    bool IsDynamic(World world, Entity e)\n    {\n        return world.TryGet<%s.Body>(e, out var b) && b.type == %s.BodyType.Dynamic;\n    }" % [box(), box()], "", 0)
	if _helpers_used.has("TurnBack"):
		_emit("    quaternion TurnBack(World world, Entity e) // Its parents' rotation, undone\n    {\n        var above = world.ParentToWorld(e);\n        return Math.Inverse(quaternion.LookRotation(above.c2.xyz, above.c1.xyz));\n    }", "", 0)
	# A node's axes, `basis * v`: a body's are in the world, turned and not scaled; another's are under its parents'
	if _helpers_used.has("Above"):
		_emit("    float3 Above(World world, Entity e, float3 v) // Turned and scaled by its parents\n    {\n        var above = world.ParentToWorld(e);\n        return above.c0.xyz * v.x + above.c1.xyz * v.y + above.c2.xyz * v.z;\n    }", "", 0)
	if _helpers_used.has("Within"):
		_emit("    float3 Within(World world, Entity e, Transform t, float3 p) // Node3D.to_local: p by the node's own axes\n    {\n        var above = world.ParentToWorld(e);\n        float3 x = t.localRotation * float3(t.localScale.x, 0.0, 0.0);\n        float3 y = t.localRotation * float3(0.0, t.localScale.y, 0.0);\n        float3 z = t.localRotation * float3(0.0, 0.0, t.localScale.z);\n        float3 a = above.c0.xyz * x.x + above.c1.xyz * x.y + above.c2.xyz * x.z;\n        float3 b = above.c0.xyz * y.x + above.c1.xyz * y.y + above.c2.xyz * y.z;\n        float3 c = above.c0.xyz * z.x + above.c1.xyz * z.y + above.c2.xyz * z.z;\n        float3 o = t.localPosition;\n        float3 d = p - (above.c3.xyz + above.c0.xyz * o.x + above.c1.xyz * o.y + above.c2.xyz * o.z);\n        float3 bc = Math.Cross(b, c);\n        return float3(Math.Dot(d, bc), Math.Dot(d, Math.Cross(c, a)), Math.Dot(d, Math.Cross(a, b))) / Math.Dot(a, bc);\n    }", "", 0)
	if _helpers_used.has("WithinOf"):
		_emit("    float3 WithinOf(World world, Entity e, float3 p)\n    {\n%s        if (world.TryGet<Transform>(e, out var t)) return Godot.Within(world, e, t, p);\n        return default;\n    }" % ("        if (world.TryGet<Box3D.Body>(e, out var b)) return Math.Inverse(b.rotation) * (p - b.position);\n" if physics else ""), "", 0)
	var of_body := "        if (world.TryGet<Box3D.Body>(e, out var b)) return b.rotation * v;\n" if physics else ""
	if _helpers_used.has("BasisOf"):
		_emit("    float3 BasisOf(World world, Entity e, float3 v)\n    {\n%s        if (world.TryGet<Transform>(e, out var t)) return t.localRotation * (t.localScale * v);\n        return default;\n    }" % of_body, "", 0)
	if _helpers_used.has("GlobalBasisOf"):
		_emit("    float3 GlobalBasisOf(World world, Entity e, float3 v)\n    {\n%s        if (!world.Has<Transform>(e)) return default;\n        var at = world.LocalToWorld(e);\n        return at.c0.xyz * v.x + at.c1.xyz * v.y + at.c2.xyz * v.z;\n    }" % of_body, "", 0)
	if _helpers_used.has("GlobalRotationOf"):
		_emit("    quaternion GlobalRotationOf(World world, Entity e)\n    {\n%s        if (!world.Has<Transform>(e)) return quaternion.identity;\n        var at = world.LocalToWorld(e);\n        return quaternion.LookRotation(at.c2.xyz, at.c1.xyz);\n    }" % of_body.replace("b.rotation * v", "b.rotation"), "", 0)
	# Another 2D node's place and turn: its body's, in the world (zero once it's gone)
	if _helpers_used.has("PositionOf2D"):
		_emit("    float2 PositionOf2D(World world, Entity e)\n    {\n        if (world.TryGet<Box2D.Body>(e, out var b)) return b.position;\n        return default;\n    }", "", 0)
	if _helpers_used.has("AngleOf2D"):
		_emit("    float AngleOf2D(World world, Entity e)\n    {\n        if (world.TryGet<Box2D.Body>(e, out var b)) return b.angle;\n        return 0.0;\n    }", "", 0)
	for name in ["SetPositionOf2D", "SetAngleOf2D"]:
		if _helpers_used.has(name):
			var turns: bool = name == "SetAngleOf2D"
			_emit("    void %s(mut World world, Entity e, %s v)\n    {\n        if (world.Has<Box2D.Body>(e)) world.Edit<Box2D.Body>(e, b) { b.%s = v; }\n    }" % [
				name, "float" if turns else "float2", "angle" if turns else "position"], "", 0)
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
		"SetRotationOf": ["quaternion", "rotation", "localRotation"],
		"SetGlobalRotationOf": ["quaternion", "rotation", "localRotation", "        quaternion own = Godot.TurnBack(world, e) * v;\n", "own"]}
	for name in sets:
		if _helpers_used.has(name):
			var p: Array = sets[name]
			var body := ("        if (world.Has<Box3D.Body>(e))\n        {\n            world.Edit<Box3D.Body>(e, b) { b.%s = v; }\n            return;\n        }\n" % p[1]) if physics else ""
			_emit("    void %s(mut World world, Entity e, %s v)\n    {\n%s%s        world.Edit<Transform>(e, t) { t.%s = %s; }\n    }" % [name, p[0], body, p[3] if p.size() > 3 else "", p[2], p[4] if p.size() > 3 else "v"], "", 0)
	for key in _calls:
		_emit(_calls[key], "", 0)
	if _helpers_used.has("Impulse"):
		_emit("    void Impulse(mut World world, Entity e, %s impulse)\n    {\n        if (world.Has<%s.Body>(e)) world.Edit<%s.Body>(e, b) { b.impulse += impulse; }\n    }" % ["float2" if flat else "float3", box(), box()], "", 0)
	for key in _extra_helpers:
		_emit(_extra_helpers[key], "", 0)
	if not _layer_ops.is_empty():
		_emit("@@layer-filters@@", "", 0)   # Filter(layer, mask, area), written when every layer is known (_resolve_filters)
	_emit("}", "", 0)


## A Godot value as a Purr literal
static func _value(v) -> String:
	match typeof(v):
		TYPE_BOOL: return "true" if v else "false"
		TYPE_INT: return str(v)
		TYPE_FLOAT: return _float(v)
		TYPE_STRING: return "\"%s\"" % _escape_str(v)
		TYPE_VECTOR2: return "float2(%s, %s)" % [_float(v.x), _float(v.y)]
		TYPE_VECTOR3: return _float3(v)
		TYPE_VECTOR2I: return "int2(%d, %d)" % [v.x, v.y]
		TYPE_VECTOR3I: return "int3(%d, %d, %d)" % [v.x, v.y, v.z]
		TYPE_QUATERNION: return _quat(v)
		TYPE_COLOR: return "Color(%s, %s, %s, %s)" % [_float(v.r), _float(v.g), _float(v.b), _float(v.a)]
		TYPE_ARRAY:
			var items := PackedStringArray()
			for x in v:
				var s := _value(x)
				if s == "":
					return ""
				items.append(s)
			return "[%s]" % ", ".join(items)
	return ""


static func _escape_str(s: String) -> String:
	return s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")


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


# ---------------------------------------------------------------------------
# External static ECS systems (`extends SimulatedSystem`)

func _declare_system(c: Dictionary) -> void:
	for f in c.fields:
		if not f.name.begins_with("_"):
			_error(f.line, f.col, "PGD0098", "Move `%s` from %s to a simulated node or component. Prefix local fields with `_`." % [f.name, c.name])
	for sf in c.get("statics", []):
		if not sf.name.begins_with("_"):
			_error(sf.line, sf.col, "PGD0098", "Move `%s` from %s to a simulated node or component. Prefix local statics with `_`." % [sf.name, c.name])
	var signals := {}
	for s in c.signals:
		signals[s.name] = s
	var consts := {}
	for k in c.consts:
		consts[k.name] = k
	var enums := _register_enums(c)
	_systems[c.name] = {"name": c.name, "file": c.file, "line": c.line, "consts": consts, "enums": enums, "signals": signals,
		"funcs": c.funcs, "bindings": [], "bound_sim": {}, "called_helpers": {}}
	for k in c.consts:
		if k.type == "" and k.value != null:
			var quiet := errors.size()
			var ctx := PurrLowerCtx.new(self, {}, "const")
			ctx.const_class = c.name
			var t: String = ctx.expr(k.value)[1]
			errors.resize(quiet)
			if TYPES.has(t):
				k.type = t


func _system_class(c: Dictionary) -> void:
	var sys: Dictionary = _systems[c.name]
	if not c.consts.is_empty():
		_emit("", c.file, c.line)
		_consts(c)
	for b in sys.bindings:
		var f := _find_func_any(c.name, b.fn)
		if f.is_empty() or not f.read or not f.get("static", false) or f.get("rpc", false):
			continue
		match b.kind:
			"changed":
				var values: Array = ["old", "value"].slice(2 - b.count)
				_system_handler(sys, f, b.purr_event, "change" if b.count else "", values, [b.field_type, b.field_type], b)
			"tick":
				_system_func(sys, f, b)
			"entity_event":
				_system_handler(sys, f, b.purr_event, "", [], [], b)
			"body_event":
				_system_handler(sys, f, b.purr_event, "t", ["other"], ["Entity"], b)
			"joint_broke":
				_system_handler(sys, f, b.purr_event, "jb", ["other", "force", "torque"], ["Entity", "Vector3", "Vector3"], b)
			"signal":
				var fields := []
				var types := []
				for p in _signals[b.sig_name].params:
					fields.append(p.name)
					types.append(_ctx_type(p.type))
				_system_handler(sys, f, b.purr_event, "e", fields, types, b)
			"global_event":
				_system_handler(sys, f, b.purr_event, "e", ["player"], ["PlayerID"], b)
			"world_signal":
				var fields := []
				var types := []
				for p in _signals[b.sig_name].params:
					fields.append(p.name)
					types.append(_ctx_type(p.type))
				_system_handler(sys, f, b.purr_event, "e", fields, types, b)
			"chunk_event":
				_chunk_system_handler(sys, f, b.purr_event, b)
	# Emit any unconnected static helpers on this SimulatedSystem that were called by connected functions
	var emitted_helpers := {}
	var more := true
	while more:
		more = false
		for hname in sys.called_helpers.keys():
			if emitted_helpers.has(hname):
				continue
			emitted_helpers[hname] = true
			var hf := _find_func_any(c.name, hname)
			if not hf.is_empty() and hf.read and hf.get("static", false) and not hf.get("rpc", false):
				_system_static_helper(sys, hf)
				more = true


func _bind_system_params(ctx: PurrLowerCtx, sys: Dictionary, f: Dictionary, start_idx: int) -> bool:
	var seen_cls := {}
	for i in range(start_idx, f.params.size()):
		var p: Dictionary = f.params[i]
		var key: String = "physics body" if SYSTEM_BODY_BASES.has(p.type) else p.type
		if seen_cls.has(key):
			_error(p.line, p.col, "PGD0098", "Remove the second `%s` parameter from `%s`." % [key, f.name])
			return false
		seen_cls[key] = true
		if p.type == "float":
			ctx.delta_name = p.name
			ctx.locals[p.name] = "float"
			ctx.sys_delta_direct = true
		elif _classes.has(p.type):
			var base: String = _classes[p.type].base
			ctx.sys_params[p.name] = {"kind": "comp", "cls": p.type, "base": base, "mode": 0}
			ctx.sys_param_order.append(p.name)
			ctx.locals[p.name] = "Entity:" + p.type
			if BASES[base] != "" and ctx.sys_body_base == "":
				ctx.sys_body_base = base
		elif SYSTEM_BODY_BASES.has(p.type):
			var base: String = SYSTEM_BODY_BASES[p.type]
			var kind := "character3d" if base == "SimulatedCharacterBody3D" else ("character" if base == "SimulatedCharacterBody2D" else "body")
			ctx.sys_params[p.name] = {"kind": kind, "cls": "", "base": base, "mode": 0}
			ctx.sys_param_order.append(p.name)
			ctx.sys_body_param = p.name
			ctx.sys_body_base = base
			ctx.locals[p.name] = "Entity"
		elif p.type == "PurrAnimator":
			uses_animator = true
			ctx.sys_params[p.name] = {"kind": "animator", "cls": "", "base": "", "mode": 0}
			ctx.sys_param_order.append(p.name)
			ctx.locals[p.name] = "PurrAnimator"
		else:
			_error(p.line, p.col, "PGD0098", "`%s` cannot take `%s`. Use a simulated component, body, `PurrAnimator` or `delta: float`." % [f.name, p.name + (": " + p.type if p.type != "" else "")])
			return false
	ctx.is_global_sys = ctx.sys_param_order.is_empty()
	return true


func _system_params(ctx: PurrLowerCtx, filter_cls := "", rows = null) -> Array:
	var out := []
	var included_cls := {}
	for pid in ctx.sys_param_order:
		var sp: Dictionary = ctx.sys_params[pid]
		if sp.kind == "comp":
			included_cls[sp.cls] = true
			if sp.mode == 2:
				out.append("mut %s %s" % [sp.cls, pid])
			elif sp.mode == 1:
				out.append("%s %s" % [sp.cls, pid])
			else:
				out.append("with " + sp.cls)
		elif sp.kind == "body":
			if sp.mode == 2:
				out.append("mut %s.Body %s" % [box(), pid])
			elif sp.mode == 1:
				out.append("%s.Body %s" % [box(), pid])
			else:
				out.append("with %s.Body" % box())
		elif sp.kind == "character":
			if sp.mode == 2:
				out.append("mut Box2D.Body %s" % pid)
			elif sp.mode == 1:
				out.append("Box2D.Body %s" % pid)
			elif ctx.needs.character == 0:
				out.append("with GodotCharacter2D")
		elif sp.kind == "character3d":
			if sp.mode == 2:
				out.append("mut Box3D.Body %s" % pid)
			elif sp.mode == 1:
				out.append("Box3D.Body %s" % pid)
			elif ctx.needs.character3d == 0:
				out.append("with GodotCharacter3D")
		elif sp.kind == "animator":
			if sp.mode == 2:
				out.append("mut Animator.Animated %s" % pid)
			elif sp.mode == 1:
				out.append("Animator.Animated %s" % pid)
			else:
				out.append("with Animator.Animated")
	if filter_cls != "" and not included_cls.has(filter_cls):
		out.push_front("with " + filter_cls)
		included_cls[filter_cls] = true
	var n: PurrLowerCtx.Needs = ctx.needs
	for p in n.parents:
		if not included_cls.has(p):
			out.append("%s%s %s" % ["mut " if n.parents[p] == 2 else "", p, _comp_name(p)])
	if rows != null:
		rows.append_array(out)
		out.clear()
	for st in n.statics:
		out.append("%s%sStatics %sStatics" % ["mut " if n.statics[st] == 2 else "", st, _comp_name(st)])
	var parts: Array = out if rows == null else rows
	if n.xf > 0 and ctx.sys_body_param == "":
		var is_body: bool = ctx.sys_body_base != "" and BASES.get(ctx.sys_body_base, "") != ""
		var xf := "%s.Body body" % box() if is_body else "Transform transform"
		parts.append(("mut " if n.xf == 2 else "") + xf)
	if n.character > 0:
		parts.append(("mut " if n.character == 2 else "") + "GodotCharacter2D character")
	if n.character3d > 0:
		parts.append(("mut " if n.character3d == 2 else "") + "GodotCharacter3D character")
	if n.time:
		out.append("Time time")
	if n.match_time > 0:
		out.append("%sGodot.MatchTime matchTime" % ("mut " if n.match_time == 2 else ""))
	if n.devices:
		out.append("Devices devices")
	if n.world > 0:
		out.append(("mut " if n.world == 2 else "") + "World world")
	if n.physics:
		out.append("%s.Physics physics" % box())
	if n.view_time:
		out.append("ViewTime viewTime")
	if n.layers == 2:
		parts.append("mut GodotLayers layers")
		parts.append("mut %s.CollisionFilter filter" % box())
	elif n.layers == 1:
		parts.append("GodotLayers layers")
	if n.chunks_streaming > 0:
		out.append("%sChunks.Streaming chunksStreaming" % ("mut " if n.chunks_streaming == 2 else ""))
	for q in n.queries:
		out.append("query (%s) every%s" % [("%s %s" % [q, _comp_name(q)]) if n.queries[q] else "with " + q, q])
	return out


func _system_func(sys: Dictionary, f: Dictionary, binding: Dictionary) -> void:
	var ctx := PurrLowerCtx.new(self, {}, "system")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	if not _bind_system_params(ctx, sys, f, 0):
		return
	ctx.run(f.body)
	var sys_anim_mode := ctx.needs.animator
	for pid in ctx.sys_param_order:
		if ctx.sys_params[pid].kind == "animator":
			sys_anim_mode = maxi(sys_anim_mode, ctx.sys_params[pid].mode)
	var attrs := _order_attrs(sys, binding, ctx.needs.match_time > 0, sys_anim_mode)
	_emit_body(ctx, f, sys.file, "\n%ssystem %s(%s)" % [attrs, binding.sys_name, ", ".join(_system_params(ctx))], [])


func _system_handler(sys: Dictionary, f: Dictionary, event: String, var_name: String, fields: Array, event_types: Array, binding: Dictionary) -> void:
	if f.params.size() < fields.size():
		_error(f.line, 1, "PGD0053", "`%s` must start with %d parameter%s for its event (%s), then any component parameters." % [f.name, fields.size(), "" if fields.size() == 1 else "s", ", ".join(fields)])
		return
	var ctx := PurrLowerCtx.new(self, {}, "event")
	ctx.fixed_side = event in ["Box3D.Touched", "Box3D.Parted", "Box3D.JointBroke", "Box2D.Touched", "Box2D.Parted"]
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	var filter_cls: String = binding.get("filter_cls", "")
	if filter_cls != "" and _classes.has(filter_cls) and BASES[_classes[filter_cls].base] != "":
		ctx.sys_body_base = _classes[filter_cls].base
	for i in fields.size():
		var p: Dictionary = f.params[i]
		var t: String = event_types[i]
		if not (event.begins_with("Box3D.") or event.begins_with("Box2D.")) and p.type != "":
			var pt := _ctx_type(p.type)
			if pt != "":
				t = pt
		ctx.locals[p.name] = t
		ctx.renamed[p.name] = "%s.%s" % [var_name, fields[i]]
	if not _bind_system_params(ctx, sys, f, fields.size()):
		return
	if filter_cls != "":
		ctx.is_global_sys = false
	var per_row: bool = (binding.kind in ["global_event", "world_signal"] or binding.get("world", false)) and not ctx.is_global_sys
	if per_row and binding.kind == "changed":
		for p in f.params.slice(0, fields.size()):
			ctx.renamed.erase(p.name)
	if per_row:
		ctx.kind = "helper"
	ctx.run(f.body)
	var sys_anim_mode := ctx.needs.animator
	for pid in ctx.sys_param_order:
		if ctx.sys_params[pid].kind == "animator":
			sys_anim_mode = maxi(sys_anim_mode, ctx.sys_params[pid].mode)
	var attrs := _order_attrs(sys, binding, ctx.needs.match_time > 0, sys_anim_mode)
	var head := "event(%s%s)" % [event, (" " + var_name) if var_name != "" else ""]
	if per_row:
		_system_global(ctx, sys, f, binding, attrs, head, event, var_name)
		return
	_emit_body(ctx, f, sys.file, "\n%s%s %s(%s)" % [attrs, head, binding.sys_name, ", ".join(_system_params(ctx, filter_cls))], [])


# Match signals have no target. Select the same rows as a tick and edit only written components.
func _system_global(ctx: PurrLowerCtx, sys: Dictionary, f: Dictionary, binding: Dictionary, attrs: String, head: String, event: String, var_name: String) -> void:
	var parts := []
	var shared := _system_params(ctx, "", parts)
	var taken := []
	var args := []
	if binding.kind == "changed":
		for i in binding.count:
			taken.append(purr_of_ctx(binding.field_type) + " " + f.params[i].name)
			args.append("change.old" if i == 0 and binding.count == 2 else "change.value")
	else:
		taken.append(event + " " + var_name)
		args.append(var_name)
	var rows := []
	var edits := []
	for part: String in parts:
		if part.begins_with("with "):
			rows.append(part)
			continue
		var words := part.split(" ")
		var id := words[-1]
		taken.append(part)
		if words[0] == "mut":
			rows.append("with " + words[1])
			edits.append("world.Edit<%s>(each.entity, %s)" % [words[1], id])
			args.append(id)
		else:
			rows.append(part)
			args.append("each." + id)
	for param: String in shared:
		taken.append(param)
		args.append(param.get_slice(" ", param.get_slice_count(" ") - 1))
	if ctx.needs.me:
		taken.append("Entity me")
		args.append("each.entity")
	if not edits.is_empty():
		if ctx.needs.world == 0:
			shared.append("mut World world")
		elif ctx.needs.world == 1:
			shared[shared.find("World world")] = "mut World world"
	var helper: String = binding.sys_name + "_Each"
	_emit_body(ctx, f, sys.file, "\nvoid %s(%s)" % [helper, ", ".join(taken)], [])
	shared.push_front("query (%s) matches" % ", ".join(rows))
	_emit("\n%s%s %s(%s)\n{\n    foreach (var each in matches)" % [attrs, head, binding.sys_name, ", ".join(shared)], sys.file, f.line)
	var indent := "        "
	for edit: String in edits:
		_emit(indent + edit + "\n" + indent + "{", sys.file, f.line)
		indent += "    "
	_emit(indent + "%s(%s);" % [helper, ", ".join(args)], sys.file, f.line)
	for _edit in edits:
		indent = indent.substr(4)
		_emit(indent + "}", sys.file, f.line)
	_emit("}", sys.file, f.line)


func _system_static_helper(sys: Dictionary, f: Dictionary) -> void:
	var ctx := PurrLowerCtx.new(self, {}, "helper")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	var params := []
	for p in f.params:
		var t := _purr_type(p.type) if p.type != "" else ""
		if t == "":
			_type_error(p.get("line", f.line), p.get("col", 1), "PGD0056", "`%s` parameter `%s`" % [f.name, p.name], p.type, "%s: float" % p.name)
			return
		ctx.locals[p.name] = _ctx_type(p.type)
		if p.type != "":
			ctx.local_raw_types[p.name] = p.type
		params.append("%s %s" % [t, p.name])
	ctx.run(f.body)
	var ret := "void"
	if f.ret != "" and f.ret != "void":
		ret = _purr_type(f.ret)
		if ret == "":
			_error(f.line, 1, "PGD0057", "`%s` can't return %s. Return a type the match supports, such as `float` or `Vector3`." % [f.name, f.ret])
			return
	_emit_body(ctx, f, sys.file, "\n%s %s_%s(%s)" % [ret, sys.name, f.name, ", ".join(params)], [])


# ---------------------------------------------------------------------------
# Chunks.Loading / Chunks.Unloading handlers & BehaviorTree declarations

func _chunk_handler(info: Dictionary, f: Dictionary, event: String, binding: Dictionary) -> void:
	if f.params.size() != 1:
		_error(f.line, 1, "PGD0053", "`%s` must take the chunk: `func %s(chunk: Chunks.Chunk) -> void:`." % [f.name, f.name])
		return
	var ctx := _new_ctx(info, f, "helper")
	var pname: String = f.params[0].name
	ctx.locals[pname] = "Chunks.Chunk"
	ctx.run(f.body)
	var n: PurrLowerCtx.Needs = ctx.needs
	var attrs := _order_attrs(info, binding, false)
	if n.comp > 0 or n.me:
		if n.xf > 0 or n.character > 0 or (n.comp == 2 and n.world > 0):
			_error(f.line, 1, "PGD0054", "`%s` needs node state. Send a signal from Chunks.%s and change the node in its handler." % [f.name, event])
			return
		var each := "%s_Each" % binding.sys_name
		var hparams := ["Chunks.Chunk " + pname]
		hparams.append_array(_params(info, n, "helper"))
		_emit_body(ctx, f, info.file, "\n%svoid %s(%s)" % ["async " if ctx.awaits else "", each, ", ".join(hparams)], [])
		var outer := PurrLowerCtx.Needs.new()
		outer.merge(n)
		outer.comp = 0
		outer.me = false
		var args := [pname]
		if n.comp == 2:
			args.append(_comp_name(info.name))
			args.append_array(_args(info, outer, ""))
			if n.me:
				args.append("each.entity")
			outer.world = 2
			var p := ["Chunks.Chunk " + pname, "query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
			p.append_array(_params(info, outer, "helper"))
			_emit("%sevent(%s) %s(%s)\n{\n    foreach (var each in every)\n        world.Edit<%s>(each.entity, %s) { %s(%s); }\n}" % [
				attrs, event, binding.sys_name, ", ".join(p), info.name, _comp_name(info.name), each, ", ".join(args)], info.file, f.line)
			return
		if n.comp == 1:
			args.append("each.%s" % _comp_name(info.name))
		args.append_array(_args(info, outer, ""))
		if n.me:
			args.append("each.entity")
		var p := ["Chunks.Chunk " + pname, "query (%s) every" % ", ".join([("%s %s" % [info.name, _comp_name(info.name)]) if n.comp == 1 else "with " + info.name] + _withouts(info, f.name))]
		p.append_array(_params(info, outer, "helper"))
		_emit("%sevent(%s) %s(%s)\n{\n    foreach (var each in every) %s(%s);\n}" % [
			attrs, event, binding.sys_name, ", ".join(p), each, ", ".join(args)], info.file, f.line)
		return
	var params := ["Chunks.Chunk " + pname]
	for st in n.statics:
		params.append("%s%sStatics %sStatics" % ["mut " if n.statics[st] == 2 else "", st, _comp_name(st)])
	if n.time:
		params.append("Time time")
	if n.match_time > 0:
		params.append("%sGodot.MatchTime matchTime" % ("mut " if n.match_time == 2 else ""))
	if n.world > 0:
		params.append(("mut " if n.world == 2 else "") + "World world")
	if n.physics:
		params.append("%s.Physics physics" % box())
	if n.chunks_streaming > 0:
		params.append("%sChunks.Streaming chunksStreaming" % ("mut " if n.chunks_streaming == 2 else ""))
	for q in n.queries:
		params.append("query (%s) every%s" % [("%s %s" % [q, _comp_name(q)]) if n.queries[q] else "with " + q, q])
	_emit_body(ctx, f, info.file, "\n%sevent(%s) %s(%s)" % [attrs, event, binding.sys_name, ", ".join(params)], [])


func _chunk_system_handler(sys: Dictionary, f: Dictionary, event: String, binding: Dictionary) -> void:
	if f.params.size() != 1:
		_error(f.line, 1, "PGD0053", "`%s` must take the chunk: `static func %s(chunk: Chunks.Chunk) -> void:`." % [f.name, f.name])
		return
	var ctx := PurrLowerCtx.new(self, {}, "event")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	var pname: String = f.params[0].name
	ctx.locals[pname] = "Chunks.Chunk"
	ctx.is_global_sys = false
	ctx.run(f.body)
	var params := ["Chunks.Chunk " + pname]
	params.append_array(_system_params(ctx))
	var sys_anim_mode := ctx.needs.animator
	for pid in ctx.sys_param_order:
		if ctx.sys_params[pid].kind == "animator":
			sys_anim_mode = maxi(sys_anim_mode, ctx.sys_params[pid].mode)
	var attrs := _order_attrs(sys, binding, ctx.needs.match_time > 0, sys_anim_mode)
	_emit_body(ctx, f, sys.file, "\n%sevent(%s) %s(%s)" % [attrs, event, binding.sys_name, ", ".join(params)], [])


static func _is_bt_expr(e) -> bool:
	return e is Dictionary and e.get("k", "") == "call" and e.callee.get("k", "") == "attr" \
		and e.callee.obj.get("k", "") == "name" and e.callee.obj.get("id", "") == "BehaviorTree"


func _discover_behavior_trees(ordered: Array) -> void:
	for c in ordered:
		if not _classes.has(c.name):
			continue
		_file = c.file
		var info: Dictionary = _classes[c.name]
		for sf in c.get("statics", []):
			if sf.name.begins_with("_"):
				continue
			if sf.type != "BehaviorTree" and not _is_bt_expr(sf.value):
				continue
			info.statics.erase(sf.name)
			if sf.value == null:
				_error(sf.line, sf.col, "PGD0101", "Initialize `%s` with `BehaviorTree.selector(...)` or `BehaviorTree.sequence(...)`." % sf.name)
				continue
			var key := "%s.%s" % [c.name, sf.name]
			var prefix := "%s_%s" % [c.name, sf.name]
			var bti := {
				"cls": c.name, "field": sf.name, "key": key,
				"holder": prefix + "_Holder", "param": "bt_" + prefix, "run": prefix + "_Run",
				"build_ops": [], "leaves": [], "used": false, "file": c.file, "line": sf.line,
			}
			if _parse_bt_node(sf.value, bti):
				uses_behaviortrees = true
				_behavior_trees[key] = bti
				_behavior_agent_classes[c.name] = true


func _parse_bt_node(e: Dictionary, bti: Dictionary) -> bool:
	if e.k == "paren":
		return _parse_bt_node(e.e, bti)
	if e.k == "lambda":
		return _parse_bt_leaf_lambda(e, bti)
	if e.k == "call" and e.callee.k == "attr" and e.callee.obj.k == "name" and e.callee.obj.id == "BehaviorTree":
		var op: String = e.callee.name
		match op:
			"selector", "sequence":
				var items: Array = e.args[0].items if (e.args.size() == 1 and e.args[0].k == "array") else e.args
				if items.is_empty():
					_error(e.line, e.col, "PGD0101", "`BehaviorTree.%s` needs at least one child node." % op)
					return false
				var purr_op := "Selector" if op == "selector" else "Sequence"
				bti.build_ops.append("holder.tree.%s();" % purr_op)
				for ch in items:
					if not _parse_bt_node(ch, bti):
						return false
				bti.build_ops.append("holder.tree.End();")
				return true
			"inverter", "succeeder":
				if e.args.size() != 1:
					_error(e.line, e.col, "PGD0101", "`BehaviorTree.%s` takes one child node." % op)
					return false
				var purr_op := "Inverter" if op == "inverter" else "Succeeder"
				bti.build_ops.append("holder.tree.%s();" % purr_op)
				if not _parse_bt_node(e.args[0], bti):
					return false
				bti.build_ops.append("holder.tree.End();")
				return true
			"repeat", "cooldown":
				if e.args.size() != 2 or e.args[0].k != "num" or e.args[0].is_float:
					_error(e.line, e.col, "PGD0101", "`BehaviorTree.%s` takes a constant integer and one child node." % op)
					return false
				var purr_op := "Repeat" if op == "repeat" else "Cooldown"
				bti.build_ops.append("holder.tree.%s(%s);" % [purr_op, str(e.args[0].text)])
				if not _parse_bt_node(e.args[1], bti):
					return false
				bti.build_ops.append("holder.tree.End();")
				return true
			"wait":
				if e.args.size() != 1 or e.args[0].k != "num" or e.args[0].is_float:
					_error(e.line, e.col, "PGD0101", "`BehaviorTree.wait` takes a constant tick count.")
					return false
				bti.build_ops.append("holder.tree.Wait(%s);" % str(e.args[0].text))
				return true
			"leaf":
				if e.args.size() != 1:
					_error(e.line, e.col, "PGD0101", "`BehaviorTree.leaf` takes a lambda such as `func(g): return g.see()`.")
					return false
				return _parse_bt_node(e.args[0], bti)
	_error(e.line, e.col, "PGD0101", "Use a BehaviorTree builder or a leaf like `func(g): return g.method()`.")
	return false


func _parse_bt_leaf_lambda(e: Dictionary, bti: Dictionary) -> bool:
	if e.params.size() != 1:
		_error(e.line, e.col, "PGD0101", "A BehaviorTree leaf takes one parameter: `func(g): return g.method()`.")
		return false
	var pname: String = e.params[0].name
	var toks: Array = e.toks
	# Accept `return <p>.<method>()` or `<p>.<method>()`
	var idx := 0
	if idx < toks.size() and toks[idx].k == "kw" and toks[idx].text == "return":
		idx += 1
	if idx + 4 < toks.size() and toks[idx].k == "ident" and toks[idx].text == pname \
			and toks[idx + 1].k == "op" and toks[idx + 1].text == "." \
			and toks[idx + 2].k == "ident" \
			and toks[idx + 3].k == "op" and toks[idx + 3].text == "(" \
			and toks[idx + 4].k == "op" and toks[idx + 4].text == ")":
		var mname: String = toks[idx + 2].text
		var fn := _find_func_any(bti.cls, mname)
		if fn.is_empty() or not fn.read or not fn.params.is_empty():
			_error(e.line, e.col, "PGD0101", "`%s.%s()` can't be a BehaviorTree leaf. It must be a simulated function on %s with no parameters that returns `BehaviorTree.Status`." % [bti.cls, mname, bti.cls])
			return false
		var leaf_idx: int = bti.leaves.find(mname)
		if leaf_idx < 0:
			leaf_idx = bti.leaves.size()
			bti.leaves.append(mname)
		bti.build_ops.append("holder.tree.Leaf(%d);" % leaf_idx)
		return true
	_error(e.line, e.col, "PGD0101", "A BehaviorTree leaf must call a method on `%s` with no arguments, e.g. `func(g): return g.attack()`." % bti.cls)
	return false


func _bt_leaf_union(bti: Dictionary) -> PurrLowerCtx.Needs:
	var u := PurrLowerCtx.Needs.new()
	for leaf in bti.leaves:
		var k := "%s.%s" % [bti.cls, leaf]
		if _needs.has(k):
			u.merge(_needs[k])
	return u


func _emit_behavior_trees() -> void:
	for key in _behavior_trees:
		var bti: Dictionary = _behavior_trees[key]
		if not bti.used:
			continue
		var info: Dictionary = _classes[bti.cls]
		var u := _bt_leaf_union(bti)
		var init_lines := "\n".join(bti.build_ops.map(func(op): return "    " + op))
		_emit("\nsingleton %s\n{\n    BehaviorTrees.Tree tree;\n}\n\nevent(EarlySpawned) %s_Init(with Main, mut %s holder)\n{\n%s\n}" % [
			bti.holder, bti.holder, bti.holder, init_lines], bti.file, bti.line)
		var u_params := ["mut BehaviorTrees.Agent purrAgent", "%s holder" % bti.holder, "Time time"]
		var u_no_time := PurrLowerCtx.Needs.new()
		u_no_time.merge(u)
		u_no_time.time = false
		u_params.append_array(_params(info, u_no_time, "helper"))
		var cases := PackedStringArray()
		for i in bti.leaves.size():
			var leaf: String = bti.leaves[i]
			var ln: PurrLowerCtx.Needs = _needs.get("%s.%s" % [bti.cls, leaf], PurrLowerCtx.Needs.new())
			var call_args := _args(info, ln, "me")
			cases.append("            %d => %s_%s(%s)," % [i, bti.cls, leaf, ", ".join(call_args)])
		cases.append("            _ => BehaviorTrees.Status.Failure")
		_emit("\nBehaviorTrees.Status %s(%s)\n{\n    while (purrAgent.Next(holder.tree, time.tick, out var purrLeaf))\n    {\n        BehaviorTrees.Status purrStatus = purrLeaf switch\n        {\n%s\n        };\n        purrAgent.Report(holder.tree, purrStatus);\n    }\n    return purrAgent.last;\n}" % [
			bti.run, ", ".join(u_params), "\n".join(cases)], bti.file, bti.line)
