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
const BASES := {"SimulatedIdentity": "", "SimulatedIdentity2D": "", "SimulatedComponent": "", "SimulatedRigidBody3D": "Dynamic", "SimulatedVehicleBody3D": "Dynamic", "SimulatedAnimatableBody3D": "Kinematic",
	"SimulatedCharacterBody3D": "Character", "SimulatedArea3D": "Area", "SimulatedRigidBody2D": "Dynamic", "SimulatedAnimatableBody2D": "Kinematic",
	"SimulatedCharacterBody2D": "Character", "SimulatedArea2D": "Area"}
const FLAT_BASES := ["SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D"]
const RIGID_3D := ["SimulatedRigidBody3D", "SimulatedVehicleBody3D"]
## Body base types a `SimulatedSystem` static function parameter may name directly (`body: SimulatedRigidBody3D`, etc.)
const SYSTEM_BODY_BASES := {
	"SimulatedRigidBody3D": "SimulatedRigidBody3D", "RigidBody3D": "SimulatedRigidBody3D",
	"SimulatedVehicleBody3D": "SimulatedVehicleBody3D", "VehicleBody3D": "SimulatedVehicleBody3D",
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
var _called_local := {} # Class.method already diagnosed at its simulated call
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
## Whether the game has cars (`VehicleBody3D`): packages/vehicles
var uses_vehicles := false
## Whether a scene of the match has a wheel for the runner to show (GodotWheel)
var wheels_shown := false
## What a scene has that does nothing, said beside the errors and stopping nothing: [{file, line, col, code, message}]
var warnings: Array[Dictionary] = []
## Whether the game uses direct Visibility state hiding (`Visibility.*`)
var uses_visibility := false
## Whether the game uses packages/behaviortrees (`BehaviorTree`, `BehaviorStatus`)
var uses_behaviortrees := false
## Whether the game uses packages/statemachines (`StateMachine`)
var uses_statemachines := false
## Whether the game uses packages/animator (`PurrAnimator`)
var uses_animator := false
## Reads a PackedScene for the lowering: res:// path -> the node description PurrBuild makes of its root
## ({class, fields, position, rotation, scale, body}), or {} where it can't. The build sets it.
var scene_reader: Callable
## The match's nodes of a scene simulated code changes to, as the main scene's are handed to lower() (PurrBuild
## _scene_nodes), or null where there's no scene at that path
var level_reader: Callable
## Every scene of the project with a node of the match, for a change to a scene worked out as the game runs
var levels_finder: Callable
## The main scene, the match's first level (the project's run/main_scene)
var main_scene := ""
## The scenes simulated code changes to (get_tree().change_scene_to_file, change_scene_to_packed, reload_current_scene),
## by their number in Godot.Levels, the main scene first: [{path, nodes, components}], [] for a game that changes none
var levels: Array[Dictionary] = []
var levels_used := false    # simulated code changes the scene
var levels_named := false   # ...to a path worked out as the game runs
var levels_packed := false  # ...to a PackedScene worked out as the game runs
var level_time_used := false  # simulated code reads Match.time_since_level_load: GodotLevelsStatics keeps when it changed
var _level_index := {}      # res:// path: its number in levels
var _level_file := ""       # the scene whose nodes are being filled, where it isn't the main scene
var _has_built := false     # the main scene's fill keeps GodotBuilt
## The simulated classes whose code keeps their node when the scene changes (`reparent(get_tree().root)`, Scene.Keep):
## class: {file, line} of the first, for the check that such a node is at the top of its scene (_keeps_nested)
var keeps := {}
## How the language keeps a node, for _keeps_nested's words: GDScript's, or C#'s (PurrBuildCSharp.keep_problems)
var keep_call := "reparent(get_tree().root)"
## Whether the game's language has a simulated base for a body that never moves: C#'s SimulatedStaticBody3D and 2D
var static_bases := false
## Godot's 3D gravity, in meters a second squared, its way (Project Settings > Physics > 3D)
var gravity := Vector3(0.0, -9.8, 0.0)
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
## What the simulation's code asks of the player's camera and screen (screen.md): each a field of the input
## `GodotInput` and of the local singleton `GodotScreen`, {name, type (GDScript's), gd (what the runner's sampler works
## it out with), written (the script's text), file, line}, in the order met. godot.json's `screen` is made of it
var screen_fields: Array = []
## The code reads the camera every input carries (`cam.near`: PurrCameraNear(playerInput.purrCamera)), so a function
## of the match is handed the input though no field of GodotScreen is asked (notes/player-camera.md)
var camera_read := false
## The events autoloads, scripts that extend SimulatedEvents: [{path, text, autoload}], `autoload` the name Project
## Settings gives it ("" where it isn't one). Their signals are events of the whole match. The build sets it.
var events_scripts: Array = []
## Plain scripts with worker calls or possible physics reads, supplied by the build as [{path, text}].
var plain_scripts: Array = []
## The most values `Simulated.worker(fn, ...)` and `Simulated.start_worker(fn, ...)` hand on after the function
## (runtime/simulated.gd)
const WORKER_VALUES := 8

var _changed_taps: Dictionary = {} # key -> "[Embed] local event(...) ... { }"

## What each mesh's faces are as a MeshCollider's fields, and each height map as a HeightFieldCollider's, worked out once
## however many bodies have it, and the files those name, by file name: a big mesh's bytes or a height map's, which the
## build puts beside the text (PurrBuild.write_meshes)
var mesh_fields := {}
var mesh_files := {}
var _out: PackedStringArray = []
var _from: Array = []
var _file := ""
var shared_types := {}
var shared_helpers := {}
var _classes := {}       # name: {name, file, line, base, fields, local_fields, statics, local_statics, signals, funcs, consts, enums, parent, chain, overridden, copies, bindings, commands, bound_sim, bound_local, cmd_names}
var _systems := {}       # SimulatedSystem name: {name, file, line, consts, enums, signals, funcs, bindings, bound_sim, called_helpers}
var _input := {}         # the player's input, the script that extends SimulatedInput: {name, file, line, fields, funcs, consts, enums, taken (a simulated function has it as a parameter), called (its functions simulated code calls)}; {} for none
var _enums := {}         # "<Class>.<Enum>": {purr, owner, name, members: {name: int}, order: [{name, value}], file, line}
var _cur_class := ""
var _signals := {}       # name: {params, file, line}, and `world`: the events autoload's name, for one of the match's
var _after_physics := {} # Purr tick system name explicitly or transitively after Stages.PHYSICS
var _autoloads := {}     # an events autoload's name: true
var _input_used := {}    # Godot action names the code reads: their functions are written once
var _vector_used := false
var _carries := false    # a body has a simulated node nested under it
var _placing := ""       # the scene code instantiates whose nodes are being placed, "" for the match's own scenes
var _parted := false     # a spawned scene creates a GodotPart, including bodies and joints the runner doesn't show
var _ids := {}           # the main scene's nodes' numbers (_node_id) given so far
var _link_handlers := {}  # component and linked fields -> one targeted event and handler
var _listed: Array = []  # the main scene's nodes the match has: [{id, lines (its Spawn, where Godot_Refill may add it)}]
var _action_map := {}    # the InputMap as lower() was handed it: {name: {deadzone, events}}
var _helpers_used := {}  # Godot.<name> helpers the code calls
var _place_lines := {}   # class: {file, line, col} of the first line of its code that has its node's own place
var _place_asked := {}   # class: true, where code that has it runs for its nodes (_on_a_body)
var _body_tags := {}  # Native node classes requested by type tests, keyed by their empty component
var _asked := {}  # What the code reads of its characters' moves (PurrLowerCtx.COLLIDES): they keep nothing else of them
var _extra_helpers := {} # generated typed helper bodies in namespace Godot (MapKeys_*, PopBack_*, Reverse_*, ToInt, ToFloat)
var _scene_index := {}   # res:// path: its index in scenes
var _scene_info: Array = []   # scenes' root descriptions, by index
var _spawned := {}       # class: {file, line, col} of the first instantiate() of it
var _needs := {}         # "<Class>.<func>": what a helper needs from its caller (PurrLowerCtx.Needs)
var _workers := {}       # "<Class>.<func>": the call that starts it (`worker`, `start_worker`), of each worker (_find_workers)
var _super_targets := {} # "<Class>.<func>": an ancestor's handler a child calls with `super`, written as a helper too
var _filters := {}       # "<layer>:<mask>:<area>" of each body: its bit in Box3D's categories, in the order met
var _layer_ops := []     # what code does to a body's layer or mask: {field, op ("set", "on", "off"), value, area}
var _function_names := {}   # every simulated script's functions, by name (has_function)
var _written := {}       # "<first class of the chain>.<fn>": {i: true}, the parameters it changes in place (_find_written)
var _written_names := {} # the same by the function's name alone
var _calls := {}         # "<Class>.<helper>": Godot.Call_<Class>_<helper>, a helper called on another node (PurrLowerCtx._call_on)
var _player_types := {}    # "<kind>:<scope>": promoted ctx type holding PlayerID (field, static, local, param, ret, signal, view_call)
var _player_found := {}    # "<kind>:<scope>": candidate ctx type discovered in this pass
var _ctx_script: Script = load("res://addons/purr/build/purr_lower_ctx.gd")   # PurrLowerCtx (_ctx_of)
var _character_masks := {}   # distinct 2D character masks across placed nodes, packed scenes and levels
var _view_events: Array = []  # [{name, fields: [{name, purr}], file, line}] for namespace Godot.Views
var _time_scaled := false     # true when any simulated function assigns Match.time_scale
var _tick_entries: Array = [] # [{cls, fn, sys_name, early, late}] for Stages.TICK and class tick ordering
var _event_entries := {}      # purr_event: [{cls, fn, sys_name}] for event handler ordering
var _tick_anim := {}          # tick system name: 0 its animator untouched, 1 read, 2 set or played (_resolve_tick_order)
var _order_pending: Array = [] # [{sys_name, body, access, befores, afters}]: a tick's order, written once every tick's use is known
var _late_left := {}          # a `.after(Stages.TICK)` tick before a step: {tick it isn't after: true}, those after the step
var _late_ready := false      # _late_left is worked out: until then such a tick's `Stages.TICK` names nothing (_tick_order_targets)
const TICK_ORDER_MARK := "\u0001tick-order:"
var _behavior_trees := {}     # "<Class>.<field>": {cls, field, holder, param, run, build_ops, leaves, used, file, line}
var _behavior_agent_classes := {} # cls: true (classes that have a BehaviorTree and need BehaviorTrees.Agent)
var _state_machines := {}     # "<Class>.<field>": {cls, field, key, state, enum, machine, run, which, states, used, file, line}
var _animator_classes := {}       # cls: true (classes that declare a PurrAnimator field and need Animator.Animated)
var _animator_triggers := {}      # param name passed to set_trigger("...")
var _baked_animators := {}        # ctrl.purr_name -> controller desc from PurrBuildAnimator.describe
var _tokens := {}                 # each script's tokens by its text (PurrGDParser.read), while lower() runs


## The physics package's namespace: Box2D for a 2D game, Box3D for a 3D one
func box() -> String:
	return "Box2D" if flat else "Box3D"


# ---------------------------------------------------------------------------
# The whole game

## `scripts`: [{path, text}]; `scene`: the main scene's nodes the match has (PurrBuild's descriptions: simulated
## nodes with their class, static bodies with none); `actions`: Godot's InputMap, {name: {deadzone, events}}
func lower(scripts: Array, scene: Array, actions: Dictionary, title: String) -> bool:
	var given := {}   # what the caller set, for a second pass
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			given[p.name] = _kept(get(p.name))
	var ok := _lower(scripts, scene, actions, title)
	# An `int` slot (field, static, local, parameter, return, signal, or container key/value/element) that's given a
	# player holds one: the game is lowered again with it a PlayerID (or container of PlayerID), which views read as the
	# same int (index + 1, 0 for none). Owner decision (2026-12-18).
	for again in 8:
		var next := _player_types.duplicate()
		var changed := false
		for k in _player_found:
			var t: String = _player_found[k]
			if not has_player_type(t):
				continue
			var merged := merge_player_type(next.get(k, ""), t)
			if merged != "" and merged != next.get(k, ""):
				next[k] = merged
				changed = true
		if not changed:
			break
		var tokens := _tokens
		for name in given:
			set(name, _kept(given[name]))
		_tokens = tokens
		_player_types = next
		ok = _lower(scripts, scene, actions, title)
	_tokens = {}
	return ok


static func is_complete_type(t: String) -> bool:
	if t == "" or t == "?":
		return false
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		return is_complete_type(g[1])
	if g.size() == 3 and g[0] == "Dictionary":
		return is_complete_type(g[1]) and is_complete_type(g[2])
	return true


static func has_player_type(t: String) -> bool:
	if not is_complete_type(t):
		return false
	if t == "PlayerID":
		return true
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		return has_player_type(g[1])
	if g.size() == 3 and g[0] == "Dictionary":
		return has_player_type(g[1]) or has_player_type(g[2])
	return false


static func merge_player_type(cur: String, incoming: String) -> String:
	if incoming == "" or incoming == "?" or incoming == "Null" or incoming == "Failed" or incoming == "void":
		return cur
	if cur == "" or cur == "?":
		return incoming
	if cur == incoming:
		return cur
	if (cur == "int" and incoming == "PlayerID") or (cur == "PlayerID" and incoming == "int"):
		return "PlayerID"
	if (cur == "int" and incoming == "float") or (cur == "float" and incoming == "int"):
		return "float"
	var cg := parse_generic(cur)
	var ig := parse_generic(incoming)
	if cg.size() == 2 and cg[0] == "Array" and ig.size() == 2 and ig[0] == "Array":
		var elem := merge_player_type(cg[1], ig[1])
		return ("Array[%s]" % elem) if elem != "" else cur
	if cg.size() == 3 and cg[0] == "Dictionary" and ig.size() == 3 and ig[0] == "Dictionary":
		var kt := merge_player_type(cg[1], ig[1])
		var vt := merge_player_type(cg[2], ig[2])
		return ("Dictionary[%s, %s]" % [kt, vt]) if kt != "" and vt != "" else cur
	return cur


static func ctx_to_gd_type(t: String) -> String:
	if t.begins_with("Entity:"):
		return t.substr(7)
	if t == "Entity":
		return "Node"
	if t.begins_with("Enum:"):
		return t.substr(5)
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		return "Array[%s]" % ctx_to_gd_type(g[1])
	if g.size() == 3 and g[0] == "Dictionary":
		return "Dictionary[%s, %s]" % [ctx_to_gd_type(g[1]), ctx_to_gd_type(g[2])]
	return t


static func _apply_player_type(orig_gd: String, promoted_ctx: String) -> String:
	if orig_gd == "" or orig_gd == "int" or orig_gd == "Array" or orig_gd == "Dictionary":
		return ctx_to_gd_type(promoted_ctx)
	var og := parse_generic(orig_gd)
	var pg := parse_generic(promoted_ctx)
	if og.size() == 2 and og[0] == "Array" and pg.size() == 2 and pg[0] == "Array":
		return "Array[%s]" % _apply_player_type(og[1], pg[1])
	if og.size() == 3 and og[0] == "Dictionary" and pg.size() == 3 and pg[0] == "Dictionary":
		return "Dictionary[%s, %s]" % [_apply_player_type(og[1], pg[1]), _apply_player_type(og[2], pg[2])]
	return orig_gd


func note_player(key: String, cur_type: String, incoming: String) -> void:
	if key == "" or incoming == "":
		return
	var base: String = _player_found.get(key, _player_types.get(key, cur_type))
	var merged := merge_player_type(base, incoming)
	if merged != "" and merged != base:
		_player_found[key] = merged


func field_ctx_type(f: Dictionary, cls := "") -> String:
	var t := _ctx_type(f.type, cls)
	if t != "":
		return t
	if f.type == "Array" or (f.type == "" and f.value != null and f.value.k == "array"):
		return "Array[?]"
	if f.type == "Dictionary" or (f.type == "" and f.value != null and f.value.k == "dictionary"):
		return "Dictionary[?, ?]"
	return ""


func param_gd_type(cls: String, fn: String, idx: int, orig: String) -> String:
	var key := "param:%s.%s.%d" % [cls, fn, idx]
	if _player_types.has(key):
		return _apply_player_type(orig, _player_types[key])
	return orig


func param_ctx_type(cls: String, fn: String, idx: int, orig: String) -> String:
	var key := "param:%s.%s.%d" % [cls, fn, idx]
	if _player_types.has(key):
		return _player_types[key]
	if is_input(orig):
		return "Input:" + orig
	var t := _ctx_type(orig, cls)
	if t != "":
		return t
	if orig == "Array":
		return "Array[?]"
	if orig == "Dictionary":
		return "Dictionary[?, ?]"
	return orig


func ret_gd_type(cls: String, fn: String, orig: String) -> String:
	var key := "ret:%s.%s" % [cls, fn]
	if _player_types.has(key):
		return _apply_player_type(orig, _player_types[key])
	return orig


func ret_ctx_type(cls: String, fn: String, orig: String) -> String:
	var key := "ret:%s.%s" % [cls, fn]
	if _player_types.has(key):
		return _player_types[key]
	if orig == "" or orig == "void":
		return "void"
	var t := _ctx_type(orig, cls)
	if t != "":
		return t
	if orig == "Array":
		return "Array[?]"
	if orig == "Dictionary":
		return "Dictionary[?, ?]"
	return ""


# A copy of a value a pass changes in place (an Array, a Dictionary, a packed array), the value itself otherwise
static func _kept(v: Variant) -> Variant:
	if v is Array or v is Dictionary:
		return v.duplicate(true)
	if typeof(v) >= TYPE_PACKED_BYTE_ARRAY and typeof(v) < TYPE_MAX:
		return v.duplicate()
	return v


func _lower(scripts: Array, scene: Array, actions: Dictionary, title: String) -> bool:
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
		pre_bound[cname] = PurrGDParser.quick_bound_names(s.text, _tokens)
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
		var c := PurrGDParser.new().parse(s.text, s.path, inherited, _tokens)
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
		if c.extends == "SimulatedInput":
			_file = c.file
			_declare_input(c)
			waiting.erase(c)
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
	_find_written(ordered + system_scripts)
	_input_taken(ordered + system_scripts)
	_declare_world_signals()
	_discover_behavior_trees(ordered)
	_discover_state_machines(ordered)
	_find_levels(ordered + system_scripts)
	var everywhere := scene.duplicate()   # the nodes of every scene the match has: the main scene's, and its levels'
	for k in range(1, levels.size()):
		everywhere.append_array(levels[k].scene)
	for n in everywhere:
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
	_dimensions(everywhere, system_scripts)
	for c in ordered:
		_file = c.file
		_cur_class = c.name
		_validate_bindings(c)
	_cur_class = ""
	for c in system_scripts:
		_file = c.file
		_cur_class = c.name
		_validate_system_bindings(c)
	_cur_class = ""
	_find_workers(scripts, ordered, system_scripts)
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
	_emit_enums(ordered, system_scripts + ([{"name": _input.name, "file": _input.file, "enums": _input.enums_list}] if not _input.is_empty() else []))
	_signal_events()
	_plan_copies(ordered)
	_inherit_bindings(ordered)
	_check_state_bindings()
	_index_order_targets(ordered, system_scripts)
	# What each helper needs of its caller, worked out until nothing more is found (a helper calls helpers)
	var rounds := 0
	var more_spawns := false
	while rounds < 4 or (levels_used and more_spawns):
		rounds += 1
		more_spawns = false
		for c in ordered:
			if _classes.has(c.name):
				_file = c.file
				_cur_class = c.name
				if _analyse_helpers(c):
					more_spawns = true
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
	_input_functions()
	_emit_behavior_trees()
	_emit_state_machines()
	_scene(scene)
	_levels()
	_scenes_code()
	for handler in _link_handlers.values():
		_emit(handler.code, "", 0)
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
	if _helpers_used.has("Animate2D"):
		_emit(animate_2d("Godot.MatchTime" if _time_scaled else ""), "", 0)
	if _helpers_used.has("Animate3D"):
		_emit(animate_3d("Godot.MatchTime" if _time_scaled else ""), "", 0)
	_view_events_code()
	_time_scale_code()
	if wheels_shown:
		_emit(PurrLowerVehicle.SHOWN.replace("\r", ""), "", 0)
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
	_screen_types()
	_resolve_tick_order()
	for line in mesh_assets(mesh_files):
		_emit(line, "", 0)
	text = _resolve_filters("\n".join(_out) + "\n")
	lines = _from
	_check_local_methods(ordered)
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
	if flat_at != "" and deep_at != "":
		_file = _scene_file()
		_error(0, 0, "PGD0091", "Choose one physics dimension per match. Found 2D at %s and 3D at %s." % [flat_at, deep_at])


func _error(line: int, col: int, code: String, message: String) -> void:
	var e := {"file": _file, "line": line, "col": col, "code": code, "message": gd_words(message)}
	if not errors.has(e):   # an ancestor's function copied for a child is lowered twice: each problem said once
		errors.append(e)


## What purr's messages call each simulated function, as GDScript has it: the lowering names `_step` of Pusher
## `Pusher__step` (and a helper `Pusher_push`), and game.purr.map's `name` lines have purr say `Pusher._step`
## (notes/language/host-words.md)
func host_names() -> Dictionary:
	var names := {}
	for holder in [_classes, _systems]:
		for cls: String in holder:
			for f in holder[cls].funcs:
				names["%s_%s" % [cls, f.name]] = "%s.%s" % [cls, f.name]
	for f in _input.get("funcs", []):
		names["%s_%s" % [_input.name, f.name]] = "%s.%s" % [_input.name, f.name]
	return names


## A problem said in GDScript's words. The lowering's own types (`Entity:Snake`, `Query:Coin`) are what the script
## wrote; `purr`, a message of the compiler about the Purr the lowering wrote (PurrBuild._read), has Purr's names,
## said as GDScript has them: `float2` a Vector2, `Math.Distance` `distance_to`, `List<int>` an `Array[int]`.
static func gd_words(message: String, purr := false) -> String:
	var pairs := [["\\bEntity:(\\w+)", "$1"], ["\\bInstance:(\\w+)", "$1"], ["\\bRow:(\\w+)", "$1"], ["\\bInput:(\\w+)", "$1"],
		["\\bQuery:(\\w+)", "Simulated.find_all($1)"], ["\\bEnum:([\\w.]+)", "$1"], ["\\bSignal:(\\w+)", "signal $1"],
		["\\bEntity\\b", "Node"]]
	if purr:
		pairs.append_array([["\\bfloat2\\b", "Vector2"], ["\\bfloat3\\b", "Vector3"], ["\\bfloat4\\b", "Vector4"],
			["\\bint2\\b", "Vector2i"], ["\\bint3\\b", "Vector3i"], ["\\bint4\\b", "Vector4i"], ["'quaternion'", "'Quaternion'"],
			["\\bquaternion\\b(?=[,)])", "Quaternion"], ["'string'", "'String'"], ["\\bList<([^<>]+)>", "Array[$1]"],
			["\\bMap<([^<>,]+), ?([^<>]+)>", "Dictionary[$1, $2]"], ["\\bMath\\.Distance\\b", "distance_to"],
			["\\bMath\\.DistanceSquared\\b", "distance_squared_to"], ["\\bMath\\.Normalize\\b", "normalized"],
			["\\bthe swizzle '(\\w+)'", "the part '.$1' of a vector (set the whole vector, or one axis: `v.x = ...`)"],
			["\\[Simulate\\] or \\[On<T>\\]", "a `Simulated.on` handler"], ["\\[Simulate\\]", "`Simulated.on(tick, ...)`"],
			["\\[On<T>\\]", "a `Simulated.on` handler"]])
	for pair in pairs:
		message = RegEx.create_from_string(pair[0]).sub(message, pair[1], true)
	if purr:   # Purr's other math, `Math.Clamp`: GDScript's function of the same name, `clamp`
		var math := RegEx.create_from_string("\\bMath\\.([A-Z]\\w*)")
		var at := 0
		while true:
			var m := math.search(message, at)
			if m == null:
				break
			var word := m.get_string(1).to_snake_case()
			message = message.substr(0, m.get_start()) + word + message.substr(m.get_end())
			at = m.get_start() + word.length()
	return message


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
## Packed*Array types accepted as Purr List<T>, and the corresponding GDScript array types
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
	"SimulatedVehicleBody3D", "VehicleBody3D", "VehicleWheel3D",
	"SimulatedCharacterBody3D", "SimulatedArea3D", "PhysicsBody3D", "RigidBody3D", "CollisionObject3D", "Area3D", "StaticBody3D", "AnimatableBody3D", "CharacterBody3D",
	"Node2D", "SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D",
	"PhysicsBody2D", "RigidBody2D", "CollisionObject2D", "Area2D", "StaticBody2D", "AnimatableBody2D", "CharacterBody2D"]


static func _empty_packed_array(e: Dictionary) -> String:
	if e.k == "call" and e.callee.k == "name" and e.args.is_empty() and PACKED_ARRAYS.has(e.callee.id):
		return e.callee.id
	return ""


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
			var fkey := "field:%s.%s" % [c.name, f.name]
			if _player_types.has(fkey):
				f.type = _apply_player_type(f.type, _player_types[fkey])
			fields[f.name] = f
	var statics := {}
	var local_statics := {}
	for sf in c.get("statics", []):
		if sf.name.begins_with("_"):
			local_statics[sf.name] = sf
		else:
			var skey := "static:%s.%s" % [c.name, sf.name]
			if _player_types.has(skey):
				sf.type = _apply_player_type(sf.type, _player_types[skey])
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
		"bindings": [], "commands": [], "bound_sim": {}, "bound_local": {}, "cmd_names": {}, "view_calls": {}}
	# What it writes again of its ancestors': their function runs for every entity of theirs but this class's
	for f in c.funcs:
		f["cls"] = c.name
		if f.read and f.name != "_order":
			_overrides(chain, f.name)
	# `var cap := TOP_SPEED * 2`: a field, static or const of the type its first value works out to. A problem in the
	# value is said where the component or singleton is written
	for f in c.consts + c.fields + c.get("statics", []):
		if f.type == "" and f.value != null and (f.get("inferred", false) or f in c.consts):
			var packed := _empty_packed_array(f.value)
			if packed != "" and f not in c.consts:
				f.type = packed
				continue
			var quiet := errors.size()
			var ctx := _ctx_of({}, "const")
			ctx.const_class = c.name
			var t: String = ctx.expr(f.value)[1]
			errors.resize(quiet)
			if TYPES.has(t) or shared_types.has(t):
				f.type = t
			elif t.begins_with("Enum:"):
				f.type = t.substr(5)
			elif f in c.consts and t.begins_with("Array["):   # `const STEPS := [1, 2]`
				f.type = t.replace("Enum:", "")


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
	# The helpers each function calls, by name: of the classes others extend, which are the ones asked about
	var extended := {}
	for name in _classes:
		var chain: Array = _classes[name].chain
		for i in chain.size() - 1:
			extended[chain[i]] = true
	var calls := {}
	for c in parsed:
		if not _classes.has(c.name) or not extended.has(c.name):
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
		for pi in s.params.size():
			var p: Dictionary = s.params[pi]
			check_name(p)
			var skey := "signal:%s.%d" % [s.name, pi]
			var ptype: String = _apply_player_type(p.type, _player_types[skey]) if _player_types.has(skey) else p.type
			var t := _purr_type(ptype)
			if t == "":
				_type_error(p.line, p.col, "PGD0050", "Signal `%s` parameter `%s`" % [s.name, p.name], ptype, "%s: int" % p.name)
				continue
			params.append({"name": p.name, "declared": p.type, "type": ptype, "purr": t})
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
		var c := PurrGDParser.new().parse(s.text, s.path, {}, _tokens)
		for sig in c.signals:
			check_name(sig)
			if _signals.has(sig.name):
				_error(sig.line, sig.col, "PGD0082", "Rename `%s`. A global event with that name already exists in %s." % [sig.name, _signals[sig.name].file])
				continue
			var params := []
			for pi in sig.params.size():
				var p: Dictionary = sig.params[pi]
				check_name(p)
				var skey := "signal:%s.%d" % [sig.name, pi]
				var ptype: String = _apply_player_type(p.type, _player_types[skey]) if _player_types.has(skey) else p.type
				var t := _purr_type(ptype)
				if t == "":
					_type_error(p.line, p.col, "PGD0050", "Signal `%s` parameter `%s`" % [sig.name, p.name], ptype, "%s: int" % p.name)
					continue
				params.append({"name": p.name, "declared": p.type, "type": ptype, "purr": t})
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
		if is_input(cls) and _input.enums.has(t):
			return _input.enums[t]
	return ""


func is_enum_purr(pt: String) -> bool:
	for info in _enums.values():
		if info.purr == pt:
			return true
	return false


func _type_error(line: int, col: int, code: String, what: String, gd_type: String, example: String) -> void:
	if not _input.is_empty() and RegEx.create_from_string("\\b%s\\b" % _input.name).search(gd_type) != null:
		_error(line, col, "PGD0117", "%s can't be `%s`: the player's input is a tick's, so the match doesn't hold it. Take it as a parameter where you need it (`func _step(_delta: float, input: %s) -> void:`) and keep its values." % [what, gd_type, _input.name])
	elif gd_type == "Array":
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
	if t == "PlayerCamera":
		return "PurrPlayerCamera"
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
	if TYPES.has(t) or t == "PackedScene" or t == "PlayerID" or t == "Audience" or t == "VisibilityGroup" or t == "PlayerCamera":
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
	if t == "SimulatedVehicleBody3D":
		return PurrLowerVehicle.CAR
	if t in ["VehicleBody3D", "VehicleWheel3D"]:
		return "Entity:" + t   # Whose members simulated code has with no class of the game's (PurrLowerVehicle)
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
	if t == "PlayerCamera":
		return "PurrPlayerCamera"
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

## Whether any of the project's simulated scripts has a function of this name
func has_function(name: String) -> bool:
	if _function_names.is_empty():
		for owner in _classes.values() + _systems.values() + ([_input] if not _input.is_empty() else []):
			for f in owner.funcs:
				_function_names[f.name] = true
	return _function_names.has(name)


## Whether `cls`, or a class it extends, has a property `name` with a getter
func has_property(cls: String, name: String) -> bool:
	return has_function(PurrGDParser.GETTER % name) and not _find_func_any(cls, PurrGDParser.GETTER % name).is_empty()


## Whether GDScript hands a value of this type as itself, so what a function does to it the caller's has: an array, a
## dictionary, a mesh. Any other is a value, copied.
static func by_reference(t: String) -> bool:
	return t.begins_with("Array") or t.begins_with("Dictionary") or PACKED_ARRAYS.has(t) or t in ["Geometry.Mesh", "Geometry.MeshData"]


# What a function is known by in `_written`: a class's with its ancestors' and children's of the same name, since a
# call may run any of them
func _written_key(cls: String, fn: String) -> String:
	return "%s.%s" % [_classes[cls].chain[0] if _classes.has(cls) else cls, fn]


## The parameters `fn` of `cls` changes in place (`to.append(x)`, `to[0] = x`, or handed to a function that does), by
## number: `mut` in Purr
func written_params(cls: String, fn: String) -> Dictionary:
	return _written.get(_written_key(cls, fn), {})


# Which parameters are changed in place, asked again until a pass over the calls finds no more
func _find_written(classes: Array) -> void:
	_written = {}
	_written_names = {}
	var more := true
	while more:
		more = false
		for c in classes:
			for f in c.funcs:
				if not f.read:
					continue
				var key := _written_key(c.name, f.name)
				for pi in f.params.size():
					if not by_reference(f.params[pi].type) or _written.get(key, {}).has(pi):
						continue
					var at := _written_at(f.body, f.params[pi].name)
					if at < 0:
						continue
					var set_at := _set_at(f.body, f.params[pi].name)
					if set_at >= 0 and set_at <= at:   # its own by then: `list = list.duplicate()`, then changed
						continue
					if not _written.has(key):
						_written[key] = {}
					if not _written_names.has(f.name):
						_written_names[f.name] = {}
					_written[key][pi] = true
					_written_names[f.name][pi] = true
					more = true


# The first line that changes what `name` holds in place, -1 for none
func _written_at(node, name: String) -> int:
	var at := -1
	if node is Dictionary:
		if node.get("k", "") == "assign" and node.target.k in ["attr", "index"] and _place_root(node.target) == name:
			at = node.line
		elif node.get("k", "") == "call":
			if node.callee.k == "attr" and node.callee.name in MUTATING_METHODS and _place_root(node.callee.obj) == name:
				at = node.line
			elif handed_written(node).has(name):
				at = node.line
	elif not node is Array:
		return -1
	for part in (node.values() if node is Dictionary else node):
		if part is Dictionary or part is Array:
			var found := _written_at(part, name)
			if found >= 0 and (at < 0 or found < at):
				at = found
	return at


# The first line that sets `name` to something else, -1 for none
func _set_at(stmts: Array, name: String) -> int:
	for pair in _ctx_script._all_stmts(stmts):
		if pair[0].k == "assign" and pair[0].target.k == "name" and pair[0].target.id == name:
			return pair[0].line
	return -1


# The name a place starts at: `bag` of `bag.items[0]`, "" for what isn't one
static func _place_root(e: Dictionary) -> String:
	while e.k in ["attr", "index"]:
		e = e.obj
	return e.id if e.k == "name" else ""


## The names handed under `node` to a function that changes what it is handed, by the function's name alone
func handed_written(node) -> Dictionary:
	var out := {}
	if node is Dictionary:
		if node.get("k", "") == "call" and node.callee.k in ["name", "attr"]:
			var taken: Dictionary = _written_names.get(node.callee.id if node.callee.k == "name" else node.callee.name, {})
			for i in taken:
				if i < node.args.size() and _place_root(node.args[i]) != "":
					out[_place_root(node.args[i])] = true
	elif not node is Array:
		return out
	if _written_names.is_empty():
		return out
	for part in (node.values() if node is Dictionary else node):
		if part is Dictionary or part is Array:
			out.merge(handed_written(part))
	return out


# A parameter as Purr takes it: `mut` where the function changes what it was handed. One the function sets, or a value
# it changes, is a local of its own from the start, in `pre`
func _param_text(cls: String, f: Dictionary, pi: int, purr: String, pre: Array) -> String:
	var p: Dictionary = f.params[pi]
	if is_input(p.type):
		return "%s %s" % [purr, p.name]
	if written_params(cls, f.name).has(pi):
		if _set_at(f.body, p.name) >= 0:
			_error(p.get("line", f.line), p.get("col", 1), "PGD0056", "`%s` changes the `%s` it is handed, then sets `%s` to another. Give the other a name of its own: `var next_%s := ...`." % [f.name, p.name, p.name, p.name])
		return "mut %s %s" % [purr, p.name]
	# A node's fields set (`wheel.brake = 3.0`) are the node's: the parameter still names it
	var changed: bool = _set_at(f.body, p.name) >= 0 if param_ctx_type(cls, f.name, pi, p.type).begins_with("Entity") \
		else _assigned(f.body).has(p.name) or handed_written(f.body).has(p.name)
	if changed:
		pre.append("mut %s %s = %s__given;" % [purr, p.name, p.name])
		return "%s %s__given" % [purr, p.name]
	return "%s %s" % [purr, p.name]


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
	elif is_input(cls):
		for f in _input.funcs:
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
		var local_command := false
		var dev := false
		var with_ownership := false
		var secret := false
		var bad := false
		for ch in cmd.chain:
			if ch.name == "with_sender" and ch.args.is_empty():
				with_sender = true
			elif ch.name == "local":
				if not ch.args.is_empty() or not dev or local_command:
					_error(ch.line, ch.col, "PGD0097", "Write Simulated.command(%s).dev().local() for this machine's console." % fn_name)
					bad = true
				local_command = true
			elif ch.name == "dev" and ch.args.is_empty() and not dev:
				dev = true
			elif ch.name == "with_ownership" and ch.args.is_empty():
				with_ownership = true
			elif ch.name == "secret" and ch.args.is_empty() and not secret:
				secret = true
			else:
				_error(ch.line, ch.col, "PGD0097", "Use `.with_sender()` or `.with_ownership()` on `Simulated.command(%s)`, and optionally `.secret()` and `.dev()` once each. Remove `.%s(...)`." % [fn_name, ch.name])
				bad = true
		if bad:
			continue
		if local_command:
			for param in found.params:
				if param.type not in ["int", "float", "bool", "String", "Vector2", "Vector3", "Vector4", "Vector2i", "Vector3i", "Vector4i"]:
					_error(found.line, 1, "PGD0097", "Give each argument of %s a number, bool, String or vector type." % fn_name)
			if with_sender or with_ownership or secret or info.bound_sim.has(fn_name):
				_error(cmd.line, cmd.col, "PGD0097", "Use .dev().local() on a local function without a sender, ownership, .secret() or match binding.")
			info.bound_local[fn_name] = true
			continue
		if not with_sender and not with_ownership:
			_error(cmd.line, cmd.col, "PGD0097", "Add `.with_sender()` or `.with_ownership()` to `Simulated.command(%s)`." % fn_name)
			continue
		if with_sender and (found.params.is_empty() or (found.params[0].type != "" and found.params[0].type != "int")):
			_error(found.line, 1, "PGD0097", "`%s` uses `.with_sender()`, so its first parameter must be the sender: `func %s(sender: int, ...) -> void:`." % [fn_name, fn_name])
			continue
		info.cmd_names[fn_name] = true
		info.bound_sim[fn_name] = true
		info.commands.append({"fn": fn_name, "dev": dev, "secret": secret, "with_sender": with_sender, "with_ownership": with_ownership, "line": cmd.line, "col": cmd.col})
	for vc in c.get("view_calls", []):
		_bind_view_call(c, info, vc, false)
	# Refuse unbound legacy callback names (`_tick`, `_spawned`, `_player_joined`, `_player_left`, `_on_<signal>`)
	for f in c.funcs:
		if f.name == "_ready" or f.name == "_order" or f.get("rpc", false):
			continue
		if info.bound_sim.has(f.name) or info.bound_local.has(f.name) or attempted_bound.has(f.name) or _is_inherited_bound(info, f.name):
			continue
		if info.view_calls.has(f.name):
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
			or ftype in ["Geometry.Mesh", "Navigation.NavMesh", "Navigation.Path", "BehaviorTree", "StateMachine", "PurrAnimator"])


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
	found = _without_input(found)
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
			if not ok_match and f_ctx == "PlayerID" and p.type == "int":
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
	for vc in c.get("view_calls", []):
		_bind_view_call(c, sys, vc, true)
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
			# Handlers use the signal's GDScript annotation even when a sender promotes int to PlayerID.
			for arg in _signals[info.sig_name].params:
				expected.append(arg.declared)
		"body_event", "joint_broke":
			expected = ["Node2D" if _classes[info.filter_cls].base in FLAT_BASES else "Node3D"]
			if info.kind == "joint_broke":
				expected.append_array(["Vector3", "Vector3"])
	info.count = expected.size()
	for i in expected.size():
		var want: String = expected[i]
		if i >= f.params.size():
			_error(f.line, 1, "PGD0053", "In `%s`, add a `%s` argument for `%s` before any node or component parameters." % [f.name, want, info.sig_name])
			return false
		var p: Dictionary = f.params[i]
		if p.type in ["", "Variant", want] or want == "":
			continue
		if want in ["Node2D", "Node3D"] and p.type in ["Node", "Object"]:
			continue
		if _classes.has(want) and p.type in NODE_TYPES:
			continue
		_error(p.line, p.col, "PGD0053", "`%s` expects `%s` at argument %d. List signal arguments first, then the node and its components." % [info.sig_name, want, i + 1])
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
		if p.type != "" and p.type != source.type and _ctx_type(p.type, source.owner) != t and not (t == "PlayerID" and p.type == "int"):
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
		if (state and op in _ctx_script._VIEW_ASSIGN_OPS) or (op == "(" and (field.begins_with("apply_") or field in ["move_and_slide", "give_ownership", "remove_ownership"])):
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
					_error(sig_expr.line, sig_expr.col, "PGD0052", "`joint_broke` needs a 3D physics body. Extend SimulatedRigidBody3D, SimulatedVehicleBody3D or SimulatedAnimatableBody3D.")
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
	_tick_anim.clear()
	_order_pending.clear()
	_late_left.clear()
	_late_ready = false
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

	# A child can run a copied handler, an override or the nearest ancestor's system.
	# Resolve once so physics propagation and emitted attributes use the same edge.
	for info in owners:
		for b in info.bindings:
			for o in b.order:
				if o.kind != "func":
					continue
				var entries: Array = _tick_entries if b.kind == "tick" else _event_entries.get(b.purr_event, [])
				o.owner = _order_owner(info, o.target, entries)


func _order_owner(info: Dictionary, target: String, entries: Array) -> String:
	var chain: Array = info.get("chain", [info.name])
	for i in range(chain.size() - 1, -1, -1):
		for entry in entries:
			if entry.cls == chain[i] and entry.fn == target:
				return entry.cls
	return info.name


# Follow both A.before(B) and B.after(A) from the post-step roots, visiting each tick once.
func _grow_after_physics(before_of: Dictionary) -> void:
	var pending := _after_physics.keys()
	while not pending.is_empty():
		for later in before_of.get(pending.pop_back(), []):
			if not _after_physics.has(later):
				_after_physics[later] = true
				pending.append(later)


# The tick systems one `.after(...)`/`.before(...)` of a tick entry names, as _order_attrs writes them: a function of
# its script, a class's ticks, or for `Stages.TICK` every other tick but those that say the same of themselves, and
# for a late tick before a step those after it (_late_left), none until they are known
func _tick_order_targets(te: Dictionary, o: Dictionary) -> Array:
	var out := []
	var left: Dictionary = {}
	if o.kind == "stage" and o.target == "TICK" and o.dir == "after" and _late_left.has(te.sys_name):
		if not _late_ready:
			return out
		left = _late_left[te.sys_name]
	for other in _tick_entries:
		if left.has(other.sys_name):
			continue
		if other.sys_name == te.sys_name:
			continue
		var hit := false
		if o.kind == "func":
			hit = other.cls == o.owner and other.fn == o.target
		elif o.kind == "class":
			hit = other.cls == o.target
		elif o.kind == "stage" and o.target == "TICK":
			hit = not other.early if o.dir == "before" else not other.late
		if hit:
			out.append(other.sys_name)
	return out


# First follow explicit orders in both directions, withholding only the broad After(TICK)
# edges of potential pre-step ticks. Restore those edges except where they would cross
# the step, then resolve each tick against the completed graph (notes/csharp/order.md).
func _resolve_tick_order() -> void:
	if _order_pending.is_empty():
		return
	var graph := _tick_graph()
	_grow_after_physics(graph[1])
	for p in _order_pending:
		var late: String = p.sys_name
		if not _late_left.has(late):
			continue
		var pre_physics: bool = p.body and not _after_physics.has(late)
		var pre_animator: bool = p.access == 2 and not _after_animator(late, graph[0], graph[1], {})
		for t in _tick_entries:
			if t.late:
				continue
			if (pre_physics and _after_physics.has(t.sys_name)) or (pre_animator and _after_animator(t.sys_name, graph[0], graph[1], {})):
				_late_left[late][t.sys_name] = true
	_late_ready = true
	if not _late_left.is_empty():
		graph = _tick_graph()
		_grow_after_physics(graph[1])
	var after_of: Dictionary = graph[0]
	var before_of: Dictionary = graph[1]
	var out: PackedStringArray = []
	var from: Array = []
	for i in _out.size():
		var line: String = _out[i]
		if not line.begins_with(TICK_ORDER_MARK):
			out.append(line)
			from.append(_from[i])
			continue
		var p: Dictionary = _order_pending[int(line.substr(TICK_ORDER_MARK.length()))]
		var befores: Array = p.befores.duplicate()
		var afters: Array = p.afters.duplicate()
		if p.body and not _after_physics.has(p.sys_name):
			befores.append("%s.PhysicsStages.Step" % box())
		if _late_left.has(p.sys_name):
			afters = afters.filter(func(n): return not _late_left[p.sys_name].has(n))
		var seen := {}
		if p.access == 2:
			if not _after_animator(p.sys_name, after_of, before_of, seen):
				befores.append("Animator.AnimatorStages.Step")
		elif p.access == 1 and not _before_animator(p.sys_name, after_of, before_of, seen):
			afters.append("Animator.AnimatorStages.Step")
		for attr in _order_lines(befores, afters):
			out.append(attr)
			from.append(_from[i])
	_out = out
	_from = from


# Every order between the ticks, both ways: what each is after, and before.
func _tick_graph() -> Array:
	var after_of := {}
	var before_of := {}
	for te in _tick_entries:
		for o in te.order:
			for other_name in _tick_order_targets(te, o):
				var mine: Dictionary = after_of if o.dir == "after" else before_of
				var theirs: Dictionary = before_of if o.dir == "after" else after_of
				if not mine.has(te.sys_name):
					mine[te.sys_name] = []
				mine[te.sys_name].append(other_name)
				if not theirs.has(other_name):
					theirs[other_name] = []
				theirs[other_name].append(te.sys_name)
	return [after_of, before_of]


# Whether a tick runs after the animator's step: after the physics step (a tick that reads its animator is between
# them), after a tick that is, or by itself, where it only reads its animator and nothing puts it before
func _after_animator(s: String, after_of: Dictionary, before_of: Dictionary, seen: Dictionary) -> bool:
	if seen.has(s + "/after"):
		return false
	seen[s + "/after"] = true
	if _after_physics.has(s):
		return true
	for t in after_of.get(s, []):
		if _after_animator(t, after_of, before_of, seen):
			return true
	return _tick_anim.get(s, 0) == 1 and not _before_animator(s, after_of, before_of, seen)


# ...and before it: before a tick that is, or by itself, where it sets its animator and nothing puts it after
func _before_animator(s: String, after_of: Dictionary, before_of: Dictionary, seen: Dictionary) -> bool:
	if seen.has(s + "/before"):
		return false
	seen[s + "/before"] = true
	for t in before_of.get(s, []):
		if _before_animator(t, after_of, before_of, seen):
			return true
	return _tick_anim.get(s, 0) == 2 and not _after_animator(s, after_of, before_of, seen)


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
	if f.type == "PlayerID" and f.value != null and f.value.k == "unary" and f.value.op == "-":
		return line + ";"   # an int field that holds a player, first none (`var seeker := -1`)
	if f.type == "PlayerID" and f.value != null and f.value.k == "num" and not f.value.get("is_float", false):
		var number := int(f.value.text)   # an int field that holds a player: its first value, a player's number
		return line + (" = PlayerID(%d);" % (number - 1) if number > 0 else ";")
	if f.value != null:
		if (f.value.k == "array" and f.value.items.is_empty()) \
				or (PACKED_ARRAYS.has(f.type) and _empty_packed_array(f.value) == f.type):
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
		if _state_machines.has("%s.%s" % [c.name, sf.name]):
			if _state_machines["%s.%s" % [c.name, sf.name]].bad:
				continue
			# The machine's own state goes in the class's component: which state it last entered, and since when
			body.append("    StateMachines.Machine %s;" % _state_machines["%s.%s" % [c.name, sf.name]].machine)
			from.append(sf.line)
			continue
		if sf.type == "StateMachine" or _is_sm_expr(sf.value):
			continue   # refused as it was discovered, with what to write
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
		var f := _without_input(_func_for_class(info, b.fn))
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
		if is_worker(f, info.name):
			_worker(info.name, _new_ctx(info, f, "helper"), f, info.file)
		else:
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
	var ctx := _ctx_of({}, "const")
	ctx.const_class = cls
	if type == "Array[PlayerID]" and e.k == "array":
		var parts := PackedStringArray()
		for item in e.items:
			var ir: Array = ctx.expr(item)
			if ir[0] == "":
				return ""
			parts.append(ctx._as_player_id(ir))
		return "[%s]" % ", ".join(parts)
	var r: Array = ctx.expr(e)
	if r[1] == "":
		return ""
	if r[1] == "int":
		var ek := resolve_enum(type, cls)
		if ek != "":
			return "%s(%s)" % [_enums[ek].purr, r[0]]
	return r[0]


## The Purr type a constant array of the type `t` holds (`const STEPS: Array[int] = [1, 2]`), "" for one it can't: Purr
## keeps plain values in a table the match only reads, and text isn't one
func const_list_of(t: String, cls: String) -> String:
	var g := parse_generic(_ctx_type(t, cls)) if t.begins_with("Array[") or PACKED_ARRAYS.has(t) else []
	if g.size() != 2 or g[1] == "String" or not (TYPES.has(g[1]) or g[1].begins_with("Enum:")):
		return ""
	return purr_of_ctx(g[1])


# A script's `const NAME := value`: a constant of the game, `<Class>_<NAME>`, named in the class's code as NAME and
# elsewhere as `<Class>.NAME`
func _consts(c: Dictionary) -> void:
	for k in c.consts:
		var t: String = k.type   # inferred in _declare where it wasn't written
		var held := const_list_of(t, c.name)
		if held != "" and k.value != null and k.value.k == "array" and not k.value.items.is_empty():
			var list := _expr_const(k.value, t, c.name)
			if list != "":
				_emit("const List<%s> %s_%s = %s;" % [held, c.name, k.name, list], c.file, k.line)
			continue
		if not TYPES.has(t):
			if t == "Array" or t.begins_with("Array[") or (k.value != null and k.value.k == "array"):
				_error(k.line, k.col, "PGD0031", "A constant array holds numbers, bools, vectors, colors or an enum's members, all of one type: `const %s: Array[int] = [1, 2, 3]`. Keep anything else in a typed field, or a display-only array in a plain script." % k.name)
			else:
				_error(k.line, k.col, "PGD0031", "Give `%s` a supported constant type (%s)." % [k.name, ", ".join(TYPES.keys())])
			continue
		var v := _expr_const(k.value, t, c.name)
		if v == "":
			continue
		_emit("const %s %s_%s = %s;" % [TYPES[t], c.name, k.name, v], c.file, k.line)


# ---------------------------------------------------------------------------
# The simulation's functions of a class

## The parameters for what `n` needs, of a system, an event or (`helper`) a function
func _params(info: Dictionary, n: RefCounted, ctx_kind: String) -> Array:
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
		_place_asked[name] = true
	if n.character > 0:
		out.append(("mut " if n.character == 2 else "") + "GodotCharacter2D character")
	if n.character3d > 0:
		out.append(("mut " if n.character3d == 2 else "") + "GodotCharacter3D character")
	if n.vehicle > 0:
		out.append(("mut " if n.vehicle == 2 else "") + "Vehicles.Vehicle vehicle")
	if n.time:
		out.append("Time time")
	if n.match_time > 0:
		out.append("%sGodot.MatchTime matchTime" % ("mut " if n.match_time == 2 else ""))
	if n.devices:
		out.append("Devices devices")
	if n.screen or n.input:
		out.append("%s playerInput" % _input_type())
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
func _args(info: Dictionary, n: RefCounted, me: String) -> Array:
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
	if n.vehicle > 0:
		out.append("vehicle")
	if n.time:
		out.append("time")
	if n.match_time > 0:
		out.append("matchTime")
	if n.devices:
		out.append("devices")
	if n.screen or n.input:
		out.append("playerInput")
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


# A PurrLowerCtx, and its Needs, made by the script loaded here: this class doesn't name PurrLowerCtx, which names it, as
# a cycle of names leaks both scripts at exit (notes/godot/README.md, Rules)
func _ctx_of(info: Dictionary, kind: String) -> RefCounted:
	return _ctx_script.new(self, info, kind)


func _needs_new() -> RefCounted:
	return _ctx_script._Needs.new()


func _new_ctx(info: Dictionary, f: Dictionary, kind: String, declared = null) -> RefCounted:
	var ctx := _ctx_of(info, kind)
	ctx.fname = f.name
	ctx.fclass = f.get("cls", info.get("name", ""))
	var scope_cls: String = info.get("name", ctx.fclass)
	ctx.scope_class = scope_cls
	ctx.assigned = _assigned(f.body, declared)
	var is_helper_fn: bool = kind == "helper" and (info.is_empty() or not info.get("bound_sim", {}).has(f.name))
	if is_helper_fn:
		ctx.ret_type = ret_ctx_type(scope_cls, f.name, f.ret)
	for pi in f.params.size():
		var p: Dictionary = f.params[pi]
		check_name(p)
		var t: String = param_ctx_type(scope_cls, f.name, pi, p.type) if is_helper_fn else _ctx_type(p.type)
		if kind == "command":
			ctx.command_params[p.name] = true
		ctx.locals[p.name] = "Input:" + p.type if is_input(p.type) else (t if t != "" else p.type)
		if is_helper_fn:
			ctx.local_keys[p.name] = "param:%s.%s.%d" % [scope_cls, f.name, pi]
		if p.type != "":
			ctx.local_raw_types[p.name] = p.type
	_name_input(ctx, f)
	return ctx


const MUTATING_METHODS := ["append", "push_back", "push_front", "insert", "remove_at", "erase", "pop_back",
	"clear", "sort", "reverse", "resize", "add", "remove", "build", "append_array", "assign", "pop_front", "pop_at", "fill",
	"shuffle", "sort_custom", "merge", "get_or_add",
	"add_box", "add_grid", "add_sphere", "add_cylinder", "weld", "recalculate_normals", "recalculate_tangents",
	"transform", "flip_winding"]


# Handlers also collect declarations on this walk, before replacing signal arguments with event fields.
static func _event_name(preferred: String, declared: Dictionary) -> String:
	if preferred == "" or not declared.has(preferred):
		return preferred
	var name := "purrEvent"
	while declared.has(name):
		name += "_"
	return name


# The names assigned or mutated in place anywhere in a body: a local of one is `mut`
static func _assigned(stmts: Array, declared = null) -> Dictionary:
	var out := {}
	for s in stmts:
		match s.k:
			"assign":
				var t: Dictionary = s.target
				while t.k == "attr" or t.k == "index":
					t = t.obj
				if t.k == "name":
					out[t.id] = true
				if s.value != null:
					_assigned_expr(s.value, out)   # `reached = nav.find_path(a, b, corners) == ...` fills `corners`
			"expr":
				_assigned_expr(s.e, out)
			"var":
				if declared != null:
					declared[s.name] = true
				if s.value != null:
					_assigned_expr(s.value, out)
			"if":
				for b in s.branches:
					_assigned_expr(b[0], out)
					out.merge(_assigned(b[1], declared))
				if s.else_body != null:
					out.merge(_assigned(s.else_body, declared))
			"while", "for":
				if declared != null and s.k == "for":
					declared[s.name] = true
				_assigned_expr(s.cond if s.k == "while" else s.iter, out)
				out.merge(_assigned(s.body, declared))
			"return":
				if s.value != null:
					_assigned_expr(s.value, out)
			"match":
				for b in s.branches:
					out.merge(_assigned(b.body, declared))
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
	# ...wherever the call is in the expression: a comparison, an argument, a condition (a lambda's body is its own)
	if e.k == "lambda":
		return
	for key in e:
		var part = e[key]
		if part is Dictionary and part.has("k"):
			_assigned_expr(part, out)
		elif part is Array:
			for item in part:
				if item is Dictionary and item.has("k"):
					_assigned_expr(item, out)


func _emit_body(ctx: RefCounted, f: Dictionary, file: String, head: String, pre: Array) -> void:
	file = _file if _file != "" else file   # an ancestor's file, for its function copied as a child's
	_emit(head + "\n{", file, f.line)
	for p in pre:
		_emit("    " + p, file, f.line)
	for l in ctx.code:
		_emit(l.text, file, l.line)
	_emit("}", file, f.line)


static func _needs_physics_step(ctx: RefCounted) -> bool:
	var n: RefCounted = ctx.needs
	return n.physics or n.body_write or n.layers == 2 or (ctx.body_class and n.xf == 2)


func _order_attrs(info: Dictionary, binding: Dictionary, needs_match_time: bool, animator_access := 0, body := false) -> String:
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
					if te.cls == o.owner and te.fn == o.target:
						matched.append(te.sys_name)
			else:
				for ee in _event_entries.get(binding.purr_event, []):
					if ee.cls == o.owner and ee.fn == o.target:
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
	body = body and physics and not has_after_physics and not has_before_physics
	if is_tick and (body or animator_access == 2) and binding.order.any(func(o): return o.kind == "stage" and o.target == "TICK" and o.dir == "after"):
		_late_left[self_sys] = {}
	if is_tick and _time_scaled and needs_match_time:
		afters.append("Godot.MatchTimeTicks")
	if is_tick:
		_tick_anim[self_sys] = animator_access
	if is_tick and (body or animator_access > 0):
		# Both steps wait for the access facts of every tick: _resolve_tick_order
		_order_pending.append({"sys_name": self_sys, "body": body, "access": animator_access, "befores": befores, "afters": afters})
		return "%s%d\n" % [TICK_ORDER_MARK, _order_pending.size() - 1]
	var attrs := ""
	for line in _order_lines(befores, afters):
		attrs += line + "\n"
	return attrs


static func _order_lines(befores: Array, afters: Array) -> Array:
	var out := []
	var uniq_b := _uniq(befores)
	var uniq_a := _uniq(afters)
	if not uniq_b.is_empty():
		out.append("[Before(%s)]" % ", ".join(uniq_b))
	if not uniq_a.is_empty():
		out.append("[After(%s)]" % ", ".join(uniq_a))
	return out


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
	var attrs := _order_attrs(info, binding, ctx.needs.match_time > 0, ctx.needs.animator, _needs_physics_step(ctx))
	_emit_body(ctx, f, info.file, "\n%ssystem %s(%s)" % [attrs, binding.sys_name, ", ".join(_params(info, ctx.needs, "system") + _withouts(info, f.name))], pre)


# `without Boss` for each class that writes this function of `info`'s again (`extends Enemy`, its own tick/handler)
static func _withouts(info: Dictionary, name: String) -> Array:
	var out := []
	for x in info.get("overridden", {}).get(name, []):
		out.append("without " + x)
	return out


# A handler of an event sent to the entity: `early_spawned`, `spawned`, `destroyed`, a script's signal, `body_entered`
func _handler(info: Dictionary, f: Dictionary, event: String, var_name: String, fields: Array, binding: Dictionary) -> void:
	var declared := {}
	var ctx := _new_ctx(info, f, "event", declared)
	var_name = _event_name(var_name, declared)
	ctx.fixed_side = event in ["Box3D.Touched", "Box3D.Parted", "Box3D.JointBroke", "Box2D.Touched", "Box2D.Parted"]
	if f.params.size() != fields.size():
		_error(f.line, 1, "PGD0053", "`%s` must take %d parameter%s to match its signal: %s." % [f.name, fields.size(), "" if fields.size() == 1 else "s", ", ".join(fields) if not fields.is_empty() else "none"])
		return
	for i in fields.size():
		var p: Dictionary = f.params[i]
		var t: String = ctx.locals.get(p.name, "")
		if event == "Box3D.JointBroke":
			var jtypes := {"other": "Entity", "force": "Vector3", "torque": "Vector3", "joint": "Entity"}
			t = jtypes.get(fields[i], "Entity")
		elif event.begins_with("Box3D.") or event.begins_with("Box2D."):
			t = "Entity"
		elif binding.get("sig_name", "") != "" and _signals.has(binding.sig_name):
			var sp: Dictionary = _signals[binding.sig_name].params[i]
			var sp_t := _ctx_type(sp.type)
			if t == "" or t == p.type or has_player_type(sp_t):
				t = sp_t
		ctx.locals[p.name] = t
		ctx.renamed[p.name] = "%s.%s" % [var_name, fields[i]]
	ctx.run(f.body)
	if event == "EarlySpawned" and ctx.needs.wheels:
		# The scene's links are filled after it (_links), so each would be null, and what it's told nothing's
		var at: Dictionary = ctx.firsts.get("wheels", {"line": f.line, "col": 1})
		_error(at.line, at.col, "PGD0118", "A car's wheels are made after `early_spawned`, so `%s` would have none of them. Bind it with `Simulated.on(spawned, %s)`, which runs once the whole car is there, before its first tick." % [f.name, f.name])
	var attrs := _order_attrs(info, binding, false)
	var head := "%sevent(%s%s)" % ["async " if ctx.awaits else "", event, (" " + var_name) if var_name != "" else ""]
	_emit_body(ctx, f, info.file, "\n%s%s %s(%s)" % [attrs, head, binding.sys_name, ", ".join(_params(info, ctx.needs, "event") + _withouts(info, f.name))], [])


# An underscore parameter can still be read, including in a view lambda (kept as tokens).
static func _uses_change_value(node, id: String) -> bool:
	if node is Dictionary:
		if node.get("k") == "name":
			return node.id == id
		if node.get("k") == "ident":
			return node.text == id
		node = node.values()
	if node is Array:
		for child in node:
			if (child is Dictionary or child is Array) and _uses_change_value(child, id):
				return true
	return false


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
		var n: RefCounted = ctx_s.needs
		if _refuse_per_node(info, ctx_s, f, "a change of the static `%s`" % binding.get("sig_name", "field")):
			return
		var each := "%s_Each" % binding.sys_name
		var params := []
		params.append_array(val_params)
		params.append_array(_params(info, n, "helper"))
		_emit_body(ctx_s, f, info.file, "\n%svoid %s(%s)" % ["async " if ctx_s.awaits else "", each, ", ".join(params)], [])
		var attrs_s := _order_attrs(info, binding, false)
		var ev_param := " purrChange" if f.params.size() > 0 else ""
		if _through_world(n):
			var p_w := ["query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
			p_w.append_array(_params(info, _outer_through_world(n), "helper"))
			_emit("%sevent(%s%s) %s(%s)\n{\n%s\n}" % [attrs_s, binding.purr_event, ev_param, binding.sys_name, ", ".join(p_w),
				_each_through_world(info, n, val_args, each)], info.file, f.line)
			return
		var outer := _needs_new()
		outer.merge(n)
		outer.comp = 0
		outer.me = false
		var args := []
		args.append_array(val_args)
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
	for i in f.params.size():
		var id: String = f.params[i].name
		ctx.locals[id] = ctx_t
		if id.begins_with("_") and not _uses_change_value(f.body, id):
			continue
		var member := "old" if i == 0 and f.params.size() == 2 else "value"
		pre.append("%s %s = purrChange.%s;" % [purr_t, id, member])
	ctx.run(f.body)
	var attrs := _order_attrs(info, binding, false)
	var head := "%sevent(%s%s)" % ["async " if ctx.awaits else "", binding.purr_event, "" if pre.is_empty() else " purrChange"]
	_emit_body(ctx, f, info.file, "\n%s%s %s(%s)" % [attrs, head, binding.sys_name, ", ".join(_params(info, ctx.needs, "event") + _withouts(info, f.name))], pre)


# A handler of an event the whole match hears runs once for each node of its class, from a query of them. What it needs
# of the node that such a query can't hand it as it runs (its own fields written while it reads other nodes, its place,
# its character, an ancestor's fields, its layers, animator and behavior tree) is taken out through the World, handed to
# it and put back (_each_through_world).
# Provisional (2026-12-18, from the blind trial: `player_left` that checks `owner_id` and sets a field was refused,
# while the pages show such handlers as any other): node state is what a handler of the node has everywhere else.
static func _through_world(n: RefCounted) -> bool:
	return (n.comp == 2 and n.world > 0) or n.xf > 0 or n.character > 0 or n.character3d > 0 or n.vehicle > 0 or not n.parents.is_empty() \
		or n.layers > 0 or n.animator > 0 or n.behavior_agent > 0


# The handler's event, as the developer wrote it
func _heard_by(event: String) -> String:
	match event:
		"PlayerJoined":
			return "`Simulated.player_joined`"
		"PlayerLeft":
			return "`Simulated.player_left`"
	if event.begins_with("Godot.Signals."):
		return "the match-wide signal `%s`" % event.substr(14)
	if event.begins_with("Chunks."):
		return "`Chunks.%s`" % event.substr(7).to_snake_case()
	return "a match-wide event"


# What a handler of a match-wide event can't have of each node, said at the line that asks for it: true when it said so
func _refuse_per_node(_info: Dictionary, ctx: RefCounted, f: Dictionary, heard: String) -> bool:
	var n: RefCounted = ctx.needs
	if n.input:
		var at_i: Dictionary = ctx.firsts.get("input", {"line": f.line, "col": 1})
		_error(at_i.line, at_i.col, "PGD0117", "`%s` handles %s, which runs for every node at once, not for a player's node, so it has no player's input. Read it in the node's tick and keep what you need in a field." % [f.name, heard])
		return true
	if n.screen:   # As Unity's for an [On<Events.PlayerJoined>]: the camera is a player's, and this is every node's at once
		var at_s: Dictionary = ctx.firsts.get("screen", {"line": f.line, "col": 1})
		_error(at_s.line, at_s.col, "PGD0111", "`%s` handles %s, which runs for every node at once, not for a player's node, so it can't ask the camera. Ask it in the node's tick and keep what you need in a field." % [f.name, heard])
		return true
	if ctx.awaits and _through_world(n):
		var at2: Dictionary = {"line": f.line, "col": 1}
		for key in ["write", "xf", "character", "parents", "layers", "animator", "agent"]:
			if ctx.firsts.has(key):
				at2 = ctx.firsts[key]
				break
		_error(at2.line, at2.col, "PGD0054", "`%s` handles %s and waits (`await`), so it can't change this node's own state here. Emit a signal to the node and do this in that signal's handler." % [f.name, heard])
		return true
	return false


# The query's foreach for _through_world: each node's own components taken out, handed to `each_fn` after `lead`, and
# the ones it writes put back
func _each_through_world(info: Dictionary, n: RefCounted, lead: Array, each_fn: String, edit := false) -> String:
	var held := []   # [type, name, written]
	if n.comp > 0 and not edit:
		held.append([info.name, _comp_name(info.name), n.comp == 2])
	for p in n.parents:
		held.append([p, _comp_name(p), n.parents[p] == 2])
	if n.xf > 0:
		held.append(["%s.Body" % box(), "body", n.xf == 2] if BASES[info.base] != "" else ["Transform", "transform", n.xf == 2])
	if n.character > 0:
		held.append(["GodotCharacter2D", "character", n.character == 2])
	if n.character3d > 0:
		held.append(["GodotCharacter3D", "character", n.character3d == 2])
	if n.vehicle > 0:
		held.append(["Vehicles.Vehicle", "vehicle", n.vehicle == 2])
	if n.layers > 0:
		held.append(["GodotLayers", "layers", n.layers == 2])
	if n.layers == 2:
		held.append(["%s.CollisionFilter" % box(), "filter", true])
	if n.behavior_agent > 0:
		held.append(["BehaviorTrees.Agent", "purrAgent", true])
	if n.animator > 0:
		held.append(["Animator.Animated", "anim", n.animator == 2])
	var lines := []
	for h in held:
		lines.append("        %svar %s = world.Get<%s>(each.entity);" % ["mut " if h[2] else "", h[1], h[0]])
	var args := lead.duplicate()
	args.append_array(_args(info, n, "each.entity"))
	lines.append("        %s(%s);" % [each_fn, ", ".join(args)])
	for h in held:
		if h[2]:
			lines.append("        world.Set<%s>(each.entity, %s);" % [h[0], h[1]])
	if edit:
		# Its own component edited where the rest runs: what it spawns joins its scene
		return "    foreach (var each in every)\n    {\n        world.Edit<%s>(each.entity, %s)\n        {\n%s\n        }\n    }" % [
			info.name, _comp_name(info.name), "\n".join(lines.map(func(l: String) -> String: return "    " + l))]
	return "    foreach (var each in every)\n    {\n%s\n    }" % "\n".join(lines)


# What the event itself takes for _through_world: all but the node's own components, and the World, written
func _outer_through_world(n: RefCounted) -> RefCounted:
	var outer := _needs_new()
	outer.merge(n)
	outer.comp = 0
	outer.parents = {}
	outer.xf = 0
	outer.character = 0
	outer.character3d = 0
	outer.vehicle = 0
	outer.layers = 0
	outer.behavior_agent = 0
	outer.animator = 0
	outer.me = false
	outer.world = 2
	return outer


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
	var declared := {}
	var ctx := _new_ctx(info, f, "helper", declared)
	var event_name := _event_name("e", declared)
	for i in params_of.size():
		ctx.locals[f.params[i].name] = params_of[i].type
		ctx.renamed[f.params[i].name] = event_name + "." + params_of[i].name
	ctx.run(f.body)
	var n: RefCounted = ctx.needs
	if _refuse_per_node(info, ctx, f, _heard_by(event)):
		return
	var each := "%s_Each" % binding.sys_name
	# A player who joins a scene again (a scene change: Godot.Levels) is heard by that scene's nodes alone
	var skip := "        if (e.scene != default && Scene.Of(each.entity) != e.scene) continue;\n" if levels_used and event == "PlayerJoined" else ""
	# Scene filtering alone needs no Edit. Keep the node's binding for its writes, for spawns to join
	# its scene, and for a waiting task to end with the node (notes/godot/scene-loads.md).
	var owned: bool = ctx.awaits or (skip != "" and (n.comp == 2 or n.spawns))
	if owned:
		n.comp = maxi(n.comp, 1)
	var params := [event + " " + event_name]
	params.append_array(_params(info, n, "helper"))
	_emit_body(ctx, f, info.file, "\n%svoid %s(%s)" % ["async " if ctx.awaits else "", each, ", ".join(params)], [])
	var attrs := _order_attrs(info, binding, false)
	if _through_world(n):
		var p_w := ["query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
		p_w.append_array(_params(info, _outer_through_world(n), "helper"))
		_emit("%sevent(%s e) %s(%s)\n{\n%s\n}" % [attrs, event, binding.sys_name, ", ".join(p_w),
			_each_through_world(info, n, ["e"], each, owned).replace("    foreach (var each in every)\n    {\n", "    foreach (var each in every)\n    {\n" + skip)], info.file, f.line)
		return
	var outer := _needs_new()
	outer.merge(n)
	outer.comp = 0
	outer.me = false
	var args := ["e"]
	if n.comp == 2 or owned:
		# Each entity's component through the World, edited where the Each runs
		args.append(_comp_name(info.name))
		args.append_array(_args(info, outer, ""))
		if n.me:
			args.append("each.entity")
		outer.world = 2
		var p := ["query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
		p.append_array(_params(info, outer, "helper"))
		if owned:
			_emit("%sevent(%s e) %s(%s)\n{\n    foreach (var each in every)\n    {\n%s        world.Edit<%s>(each.entity, %s) { %s(%s); }\n    }\n}" % [
				attrs, event, binding.sys_name, ", ".join(p), skip, info.name, _comp_name(info.name), each, ", ".join(args)], info.file, f.line)
			return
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
	if skip != "":
		_emit("%sevent(%s e) %s(%s)\n{\n    foreach (var each in every)\n    {\n%s        %s(%s);\n    }\n}" % [
			attrs, event, binding.sys_name, ", ".join(p), skip, each, ", ".join(args)], info.file, f.line)
		return
	_emit("%sevent(%s e) %s(%s)\n{\n    foreach (var each in every) %s(%s);\n}" % [
		attrs, event, binding.sys_name, ", ".join(p), each, ", ".join(args)], info.file, f.line)


# `Simulated.command(fn).with_sender()` / `.with_ownership()`: a command sent by a machine to the entity
func _command(info: Dictionary, f: Dictionary, cmd: Dictionary) -> void:
	var start := 1 if cmd.with_sender else 0
	var values := []
	for i in range(start, f.params.size()):
		var p: Dictionary = f.params[i]
		if is_input(p.type):
			_error(p.line, p.col, "PGD0117", "`%s` is a command, which runs for what a player sent, so it has no tick's input. Take the values it needs (`yaw: float`) and send them: `Simulated.send_command(node.%s, [input.yaw])`." % [f.name, f.name])
			return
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
	_emit_body(ctx, f, info.file, "\n%s%scommand(%s) %s_%s(%s)" % ["[Secret]\n" if cmd.get("secret", false) else "", "dev " if cmd.get("dev", false) else "", ", ".join(values), info.name, f.name, ", ".join(hparams)], [])


# A helper (a function whose name doesn't start with `_` and isn't bound as a tick/handler/command/local).
# Keep propagating scene ownership as long as another helper was found to spawn.
func _analyse_helpers(c: Dictionary) -> bool:
	var info: Dictionary = _classes[c.name]
	var more_spawns := false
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
			_needs[key] = _needs_new()
		if ctx.needs.spawns and not _needs[key].spawns:
			more_spawns = true
		_needs[key].merge(ctx.needs)
	return more_spawns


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
	var pre := []
	for pi in f.params.size():
		var p: Dictionary = f.params[pi]
		var ptype := param_gd_type(info.name, f.name, pi, p.type)
		var t := _param_type(ptype, info.name)
		if t == "":
			_type_error(p.get("line", f.line), p.get("col", 1), "PGD0056", "`%s` parameter `%s`" % [f.name, p.name], ptype, "%s: float" % p.name)
			return
		params.append(_param_text(info.name, f, pi, t, pre))
	var n: RefCounted = _needs.get("%s.%s" % [info.name, f.name], ctx.needs)
	params.append_array(_params(info, n, "helper"))
	var ret := "void"
	var rtype := ret_gd_type(info.name, f.name, f.ret)
	if rtype != "" and rtype != "void":
		ret = _purr_type(rtype, info.name)
		if ret == "":
			_error(f.line, 1, "PGD0057", "`%s` can't return %s. Return a type the match supports, such as `float` or `Vector3`." % [f.name, rtype])
			return
	if ctx.awaits and _asks_input(f):
		return
	if ctx.awaits and ret != "void":
		_error(f.line, 1, "PGD0058", "`%s` can't both await and return a value. Remove the return value." % f.name)
		return
	var out_name := fn_name if fn_name != "" else "%s_%s" % [info.name, f.name]
	_emit_body(ctx, f, info.file, "\n%s%s %s(%s)" % ["async " if ctx.awaits else "", ret, out_name, ", ".join(params)], pre)


# ---------------------------------------------------------------------------
# The main scene: its simulated nodes and static bodies, spawned as the match begins

## The scene changes under `node` (a statement, an expression, or an array of them), lambdas' included: each
## `get_tree().change_scene_to_file(...)` and its kin, appended to `out`
func _scene_changes_in(node, out: Array) -> void:
	if node is Array:
		for item in node:
			_scene_changes_in(item, out)
	elif node is Dictionary:
		if node.get("k", "") == "call" and _ctx_script.scene_change_of(node) != "":
			out.append(node)
		# `get_tree().current_scene`, read: the match's scene, which Godot.Levels keeps (PurrLowerCtx._scene_read)
		elif node.get("k", "") == "attr" and node.name == "current_scene" and _ctx_script.is_get_tree(node.obj):
			levels_used = true
		# `Match.time_since_level_load`: the match's time since it last changed scene, which Godot.Levels keeps
		elif node.get("k", "") == "attr" and node.name == "time_since_level_load" and node.obj.get("k", "") == "name" and node.obj.id == "Match":
			levels_used = true
			level_time_used = true
		for key in node:
			if key != "toks":
				_scene_changes_in(node[key], out)
		# ...and in a view's lambda (`Simulated.view(func(): ...)`), whose body is kept as its tokens
		var toks = node.get("toks")
		if toks is Array:
			for i in range(toks.size() - 2):
				if toks[i].get("text", "") == "Match" and toks[i + 1].get("text", "") == "." and toks[i + 2].get("text", "") == "time_since_level_load":
					levels_used = true
					level_time_used = true


# The scenes simulated code names by a constant, read before the game is lowered: their bodies decide the physics and
# its dimensions, as the main scene's do. A change to a path or a PackedScene worked out as the game runs may load any
# of the project's scenes with a node of the match (levels_finder) or that code names (_levels)
func _find_levels(classes: Array) -> void:
	for c in classes:
		_file = c.file
		var found := []
		for f in c.funcs:
			_scene_changes_in(f.body, found)
		for e in found:
			var change: String = _ctx_script.scene_change_of(e)
			levels_used = true
			if change == "reload_current_scene" or e.args.size() != 1:
				continue
			var arg: Dictionary = e.args[0]
			if change == "change_scene_to_file":
				if arg.k == "str":
					level_of(str(arg.text), arg.line, arg.col)
				else:
					levels_named = true
			elif arg.k == "call" and arg.callee.k == "name" and arg.callee.id in ["preload", "load"] and arg.args.size() == 1 and arg.args[0].k == "str":
				level_of(str(arg.args[0].text), arg.args[0].line, arg.args[0].col)
			else:
				levels_packed = true
	_file = ""
	if levels_named and levels_finder.is_valid():
		for path in levels_finder.call():
			level_of(path)


# Local bodies are arbitrary GDScript. Check known reads and assignments without parsing their expressions
# as simulated code. At this point all scripts and inherited fields have been declared.
func _check_local_methods(classes: Array) -> void:
	for c in classes:
		if not _classes.has(c.name):
			continue
		_file = c.file
		for f in c.funcs:
			_misplaced_guess_marks(f.get("view_tokens", []))
			if not f.read and f.has("view_tokens"):
				# PGD0021 already explains how to turn this local function into a helper.
				var called: bool = _called_local.has(c.name + "." + f.name) and not _classes[c.name].bound_local.has(f.name)
				_check_view_access(c.name, f.view_tokens, called)
			for e in f.get("scene_changes", []):
				_error(e.line, e.col, "PGD0112", "`%s` in `%s` would change the scene on this machine alone, and the match would go on in the old one. Change it in simulated code (a function `Simulated.on` runs), or send a command whose function changes it: `Simulated.send_command(node.restart, [])`." % [e.name, f.name])
	for s in plain_scripts:
		if s.text.contains("Simulated.absolute") or s.text.contains("Simulated.dont_extrapolate") or s.text.contains("Simulated." + OLD_GUESS_MARK):
			_file = s.path
			var marks := PurrGDParser.new()
			_misplaced_guess_marks(marks.read(s.text, _tokens))
		if has_physics_read(s.text) and _names_a_body(s.text):
			_file = s.path
			var parser := PurrGDParser.new()
			var tokens := parser.read(s.text, _tokens)
			if parser.errors.is_empty():
				_check_view_access("", tokens)
	_file = ""


# Whether a script names a type whose velocity or contacts are the match's: a receiver is followed from its type's name
# (_check_physics_read), so one that names none has nothing to say. Most of a game's plain scripts are left at that.
func _names_a_body(source: String) -> bool:
	if source.contains("SimulatedCharacterBody") or source.contains("SimulatedRigidBody") or source.contains(PurrLowerVehicle.BASE):
		return true
	for cls: String in _classes:
		if source.contains(cls):
			return true
	return false


static func has_physics_read(source: String) -> bool:
	return RegEx.create_from_string("velocity|is_on_|_normal|engine_force|steering|brake|get_rpm|get_skidinfo|is_in_contact|get_contact_").search(source) != null


# Record parameter names even in signatures with typed containers and defaults. A local of unknown type still
# shadows a field. Return the first token after the parameter list.
func _view_parameters(tokens: Array, start: int, names: Dictionary) -> int:
	var depth := 0
	for i in range(start, tokens.size()):
		var t: Dictionary = tokens[i]
		if t.k == "op":
			if t.text in ["(", "[", "{"]:
				depth += 1
			elif t.text in [")", "]", "}"]:
				depth -= 1
				if depth == 0:
					return i + 1
		elif depth == 1 and t.k == "ident" and tokens[i - 1].text in ["(", ","]:
			names[t.text] = _view_type(tokens, i)
	return tokens.size()


func _view_type(tokens: Array, i: int) -> String:
	if i + 2 < tokens.size() and tokens[i + 1].text == ":" and tokens[i + 2].k == "ident":
		return tokens[i + 2].text
	return ""


const _CONTACT_READS := ["is_on_floor", "is_on_wall", "is_on_ceiling", "is_on_floor_only",
	"is_on_wall_only", "is_on_ceiling_only", "get_floor_normal", "get_wall_normal", "get_platform_velocity"]
const _WHEEL_READS := ["is_in_contact", "get_skidinfo", "get_rpm", "get_contact_body", "get_contact_point", "get_contact_normal"]
const _CAR_READS := ["engine_force", "steering", "brake"]


# Follow only named, typed receivers. A native CharacterBody or an unknown Variant may be ordinary Godot physics.
func _check_physics_read(cls: String, tokens: Array, at: int, names: Dictionary, inner: Dictionary) -> void:
	var t: Dictionary = tokens[at]
	var wheel: bool = t.text in _WHEEL_READS
	var contact: bool = wheel or t.text in _CONTACT_READS
	if at + 1 >= tokens.size() or (contact and tokens[at + 1].text != "("):
		return
	var end := at + 1
	while end + 1 < tokens.size() and tokens[end].text == "." and tokens[end + 1].k == "ident":
		end += 2
	if end < tokens.size() and tokens[end].text in _ctx_script._VIEW_ASSIGN_OPS:
		return
	var first := at
	while first >= 2 and tokens[first - 1].text == ".":
		first -= 2
	if first > 0 and tokens[first - 1].text in ["$", "%", "func", "var", "const", "for"]:
		return
	var root: String = tokens[first].text
	if first >= 2 and root == ")" and tokens[first - 2].text == "as":
		cls = tokens[first - 1].text
		first += 2
	elif first < at and root == "self":
		first += 2
	elif inner.has(root) or names.has(root):
		cls = inner.get(root, names.get(root, ""))
		first += 2
	var held := ""   # the simulated class whose field reaches it
	while first < at:
		var field: String = tokens[first].text
		var table := "local_fields" if field.begins_with("_") else "fields"
		var owner := declaring(cls, table, field)
		if owner == "":
			return
		held = cls
		cls = _classes[owner][table][field].type
		first += 2
	var base: String = _classes[cls].base if _classes.has(cls) else cls
	if wheel or (cls == "VehicleWheel3D" and t.text in _CAR_READS):
		if cls != "VehicleWheel3D" or held == "":   # A wheel no simulated node holds may be a plain car's
			return
		_error(t.line, t.col, "PGD0115", "`%s` asks Godot's own wheel here, which the match doesn't turn. Save the match's value in a simulated field in the tick (`sample = %s`) and read that field here." % [
			t.text, "%s.%s%s" % [tokens[at - 2].text, t.text, "()" if wheel else ""]])
		return
	if t.text in _CAR_READS:
		if base == PurrLowerVehicle.BASE:
			_error(t.line, t.col, "PGD0115", "`%s` of a simulated car is the match's, and this machine's node doesn't have it. Save it in a simulated field in the tick (`sample = %s`) and read that field here." % [t.text, t.text])
		return
	if contact or t.text == "velocity":
		if base not in ["SimulatedCharacterBody2D", "SimulatedCharacterBody3D"]:
			return
	elif base != "SimulatedRigidBody2D" and base not in RIGID_3D:
		return
	var sample := "after move_and_slide() (`sample = %s()`)" % t.text if contact else "(`sample = %s`)" % t.text
	_error(t.line, t.col, "PGD0115", "`%s` reads Godot's local physics here. Save the match value in a simulated field in the tick %s and read that field here." % [t.text, sample])


func _check_view_access(cls: String, tokens: Array, called_local := false) -> void:
	var names := {}
	var scopes := []
	var inner := {}    # loop variables and lambda parameters belong to the following block
	var i := _view_parameters(tokens, 0, names) if cls != "" else 0
	while i < tokens.size():
		var t: Dictionary = tokens[i]
		i += 1
		if t.k == "indent":
			scopes.append(names)
			names = names.duplicate()
			names.merge(inner, true)
			inner = {}
		elif t.k == "dedent" and not scopes.is_empty():
			names = scopes.pop_back()
		elif t.k == "newline" and (i == tokens.size() or tokens[i].k != "indent"):
			inner = {}
		elif t.k == "kw" and t.text in ["var", "const", "for"] and i < tokens.size() and tokens[i].k == "ident":
			var scope: Dictionary = inner if t.text == "for" else names
			scope[tokens[i].text] = _view_type(tokens, i)
			# A common HUD reference is `var player := get_node("Player") as Player`.
			if i + 1 < tokens.size() and tokens[i + 1].text == ":=":
				var stop := i + 2
				while stop < tokens.size() and tokens[stop].k != "newline" and tokens[stop].text != ";":
					stop += 1
				if stop >= i + 4 and tokens[stop - 2].text == "as" and tokens[stop - 1].k == "ident":
					scope[tokens[i].text] = tokens[stop - 1].text
		elif t.k == "kw" and t.text == "func" and i < tokens.size() and tokens[i].text == "(":
			i = _view_parameters(tokens, i, inner)
		elif cls == "" and t.k == "kw" and t.text == "func" and i + 1 < tokens.size() and tokens[i + 1].text == "(":
			i = _view_parameters(tokens, i + 1, inner)
		elif t.k == "ident" and (t.text in _CONTACT_READS or t.text in _WHEEL_READS or t.text in _CAR_READS or t.text in ["velocity", "linear_velocity", "angular_velocity"]):
			_check_physics_read(cls, tokens, i - 1, names, inner)
		elif not called_local and cls != "" and t.k == "op" and (t.text in _ctx_script._VIEW_ASSIGN_OPS or t.text == "**="):
			_check_view_target(cls, tokens, i - 2, names, inner)


# Walk back from an assignment, skipping subscripts. Require a statement boundary so a declaration, a parameter
# default or a dictionary literal such as {hp = 5} cannot be mistaken for an assignment to the node.
func _check_view_target(cls: String, tokens: Array, end: int, names: Dictionary, inner: Dictionary) -> void:
	var path := PackedStringArray()
	var i := end
	while i >= 0:
		if tokens[i].k == "op" and tokens[i].text == "]":
			var depth := 1
			i -= 1
			while i >= 0 and depth > 0:
				if tokens[i].k == "op":
					if tokens[i].text == "[":
						depth -= 1
					elif tokens[i].text == "]":
						depth += 1
				i -= 1
			continue
		if tokens[i].k != "ident" and tokens[i].text != "self":
			return
		path.append(tokens[i].text)
		i -= 1
		if i < 0 or tokens[i].text != ".":
			break
		i -= 1
	if path.is_empty() or i < 0 or not tokens[i].k in ["newline", "indent", "dedent"] and tokens[i].text != ":":
		return
	path.reverse()
	if _view_state(cls, path, names, inner):
		var at: Dictionary = tokens[i + 1]
		_error(at.line, at.col, "PGD0099", "Change `%s` in a simulated handler or send a command. Views can only read match state." % ".".join(path))


func _view_state(cls: String, path: PackedStringArray, names: Dictionary, inner: Dictionary) -> bool:
	var first := path[0]
	var start := 0
	if first == "self":
		start = 1
	elif inner.has(first) or names.has(first):
		cls = inner.get(first, names.get(first, ""))
		start = 1
	elif first == "Match":
		return path.size() > 1
	elif _classes.has(first):
		return path.size() > 1 and declaring(first, "statics", path[1]) != ""
	for j in range(start, path.size()):
		var field := path[j]
		var base: String = _classes[cls].base if _classes.has(cls) else cls
		var placed: bool = field in ["position", "global_position", "transform", "global_transform", "basis", "global_basis",
				"quaternion", "rotation", "global_rotation", "rotation_degrees", "global_rotation_degrees", "scale", "global_scale"]
		if not BASES.has(base):
			# A node of Godot's own that a simulated field holds: its place is the match's, and a wheel's settings, but not
			# how it looks
			return base in NODE_TYPES and j > start and (placed or (base == "VehicleWheel3D" and \
				[PurrLowerVehicle.SAID, PurrLowerVehicle.TAKES, PurrLowerVehicle.SETTINGS].any(func(names: Dictionary) -> bool: return names.has(field))))
		if field == "owner_id" or (base != "SimulatedComponent" and placed):
			return true
		if base == PurrLowerVehicle.BASE and PurrLowerVehicle.SAID.has(field):
			return true
		if BASES[base] != "" and field in ["linear_velocity", "angular_velocity", "velocity", "collision_layer", "collision_mask", "rewind"]:
			return true
		var kind := "local_fields" if field.begins_with("_") else "fields"
		var owner := declaring(cls, kind, field)
		if owner == "":
			return declaring(cls, "statics", field) != ""
		var type: String = _classes[owner][kind][field].type
		# A `_` field's node of Godot's own is this machine's, not the match's
		if j == path.size() - 1 or not (_classes.has(type) or BASES.has(type) or (kind == "fields" and type in NODE_TYPES)):
			return kind == "fields"
		cls = type
	return false


# The scenes simulated code changes to (notes/godot/scene-loads.md): each one's nodes, filled as the main scene's are
# when the match loads it, and the change, sent to the world and done at the end of the tick: every scene the match has
# goes, the new one comes, a fresh copy, and each player joins it again (Scene.JoinAgain), so a spawner that gave each
# player a body gives them one there. What isn't in a scene (a node code made in no scene's code) stays.
func _levels() -> void:
	if not levels_used:
		return
	_main_level()
	if levels_packed:
		for sc in scenes.duplicate():
			level_of(sc.path)
	levels[0].nodes = nodes
	levels[0].components = components
	for k in range(1, levels.size()):
		_level_file = levels[k].path
		_scene(levels[k].scene, k)
	_level_file = ""
	var packed := PackedStringArray()
	if levels_packed:
		for i in scenes.size():
			if _level_index.has(scenes[i].path):
				packed.append("        if (scene == %d) return %d;\n" % [i, _level_index[scenes[i].path]])
	var clock := PackedStringArray()
	if level_time_used:
		clock = PackedStringArray(["Godot.MatchTime matchTime", "matchTime.time"] if _time_scaled else ["Time time", "time.t"])
	_emit(levels_code(levels.map(func(l: Dictionary) -> String: return l.path), levels_named, levels_packed, packed, _has_built, clock), "", 0)


## The change itself, shared by both languages' builds (a C# game's too: PurrBuildCSharp): GodotLevels, which scene the
## match has, and Godot.Levels, which the lowered code calls. `paths`: the levels by number, the main scene first;
## `named` and `packed` whether code changes to a path or a PackedScene worked out as the game runs, `packed_cases` the
## lines of OfScene (`if (scene == <PackedScene's number>) return <level>;`); `built` whether the main scene's fill
## keeps GodotBuilt; `clock`, where code reads Match.time_since_level_load, the change's clock and its time now
## (["Time time", "time.t"], or the match's scaled clock), [] where none does
static func levels_code(paths: Array, named: bool, packed: bool, packed_cases: PackedStringArray, built: bool, clock := PackedStringArray()) -> String:
	var out := PackedStringArray()
	# Named as a class's statics are, so code that reads which scene the match has is handed it as they are
	if clock.is_empty():
		out.append("\n// The scene simulated code last changed to, by its number in Godot.Levels (0: the main scene)\nsingleton GodotLevelsStatics { int current; }")
	else:
		out.append("\n// The scene simulated code last changed to, by its number in Godot.Levels (0: the main scene), and the match's time\n// then (Match.time_since_level_load; 0, the match's start, before the first change)\nsingleton GodotLevelsStatics\n{\n    int current;\n    float loadedAt;\n}")
	out.append("\n// get_tree().change_scene_to_file, change_scene_to_packed and reload_current_scene of simulated code: the match's, at\n// the end of the tick, on every machine\nnamespace Godot.Levels\n{\n    event Change { int level; } // -1: the current one again")
	out.append("\n    void To(int level)\n    {\n        Send(Change { level = level });\n    }\n\n    void Again()\n    {\n        Send(Change { level = -1 });\n    }")
	if named:
		var lines := PackedStringArray()
		for k in paths.size():
			lines.append("        if (path == \"%s\") return %d;" % [_escape_str(paths[k]), k])
		out.append("\n    int Numbered(string path)\n    {\n%s\n        return -1;\n    }\n\n    void Named(string path)\n    {\n        var level = Numbered(path);\n        if (level < 0)\n        {\n            Debug.Log(\"Purr: can't change to \" + path + \": the build has no scene of the match there. Save the scene with a simulated node in it, or name the scene in a change_scene_to_file of simulated code, and build again\");\n            return;\n        }\n        To(level);\n    }" % "\n".join(lines))
	if packed:
		out.append("\n    int OfScene(int scene)\n    {\n%s        return -1;\n    }\n\n    void Packed(int scene)\n    {\n        var level = OfScene(scene);\n        if (level < 0)\n        {\n            Debug.Log(\"Purr: change_scene_to_packed was given no scene: set the PackedScene in the Inspector\");\n            return;\n        }\n        To(level);\n    }" % "".join(packed_cases))
	# What simulated code reads of the scene the match has: get_tree().current_scene's scene_file_path and name
	var path_lines := PackedStringArray()
	var name_lines := PackedStringArray()
	for k in paths.size():
		path_lines.append("        if (levels.current == %d) return \"%s\";" % [k, _escape_str(paths[k])])
		name_lines.append("        if (levels.current == %d) return \"%s\";" % [k, _escape_str(scene_root_name(paths[k]))])
	out.append("\n    // get_tree().current_scene.scene_file_path and .name of simulated code: the scene the match has\n    string ScenePath(GodotLevelsStatics levels)\n    {\n%s\n        return \"\";\n    }\n\n    string SceneName(GodotLevelsStatics levels)\n    {\n%s\n        return \"\";\n    }" % ["\n".join(path_lines), "\n".join(name_lines)])
	if not clock.is_empty():
		out.append("\n    // Match.time_since_level_load of simulated code: the match's time `now` less its time at the last change\n    float SinceLoaded(GodotLevelsStatics levels, float now)\n    {\n        return now - levels.loadedAt;\n    }")
	var cases := PackedStringArray()
	for k in paths.size():
		cases.append("        %sif (level == %d) scene = Scene.Switch(%s);" % ["" if k == 0 else "else ", k, "Main" if k == 0 else "GodotLevel%d" % k])
	out.append("\n    event(Change change) Changed(mut GodotLevelsStatics levels%s%s)\n    {\n        var level = change.level < 0 ? levels.current : change.level;\n        mut Entity scene = default;\n%s\n        levels.current = level;%s%s\n        Scene.JoinAgain(scene); // each player joins it, as after the main scene's first load\n    }\n}" % [
		", mut GodotBuilt built" if built else "", "" if clock.is_empty() else ", " + clock[0], "\n".join(cases),
		"" if clock.is_empty() else "\n        levels.loadedAt = %s;" % clock[1],
		"\n        if (level != 0) built.nodes = 0; // the main scene's nodes aren't there for a build while the game plays to fix" if built else ""])
	return "\n".join(out)


## The name of a scene's root node, which Godot's `current_scene.name` is: as the scene file has it, or the file's name
## in PascalCase where there's no scene there to read (Godot's own name for a new scene's root)
static func scene_root_name(path: String) -> String:
	if path != "" and ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed != null and packed.get_state().get_node_count() > 0:
			return str(packed.get_state().get_node_name(0))
	return path.get_file().get_basename().to_pascal_case()


## The scene a problem of a scene's node is in: the level being filled, or the main scene
func _scene_file() -> String:
	return _level_file if _level_file != "" else (main_scene if main_scene != "" else str(ProjectSettings.get_setting("application/run/main_scene", "")))


## The number of a scene simulated code changes to, by its res:// path (the main scene is 0), read the first time it's
## named; -1 after saying what's wrong where it's named
func level_of(path: String, line := 0, col := 1) -> int:
	levels_used = true
	_main_level()
	if _level_index.has(path):
		return _level_index[path]
	if not (path.ends_with(".tscn") or path.ends_with(".scn")):
		_error(line, col, "PGD0113", "`%s` isn't a scene: change to a scene file, `get_tree().change_scene_to_file(\"res://level_2.tscn\")`." % path)
		return -1
	var found = level_reader.call(path) if level_reader.is_valid() else []
	if found == null:
		_error(line, col, "PGD0113", "There's no scene at `%s` to change to. Save the scene there, or name a scene the project has (paths start with res:// and keep the file's case)." % path)
		return -1
	var k := levels.size()
	_level_index[path] = k
	levels.append({"path": path, "scene": found, "nodes": [], "components": []})
	return k


func _main_level() -> void:
	if not levels.is_empty():
		return
	var main := _scene_file()
	_level_index[main] = 0
	levels.append({"path": main, "scene": [], "nodes": [], "components": []})


## The class, or the ancestor, whose code keeps its node when the scene changes: its entry in keeps, {} for none
func keeper(cls: String) -> Dictionary:
	if keeps.has(cls):
		return keeps[cls]
	for anc in _classes.get(cls, {}).get("chain", []):
		if keeps.has(anc):
			return keeps[anc]
	return {}


## Keeps the first line of `cls`'s code, or of another's, that has the own place of a node of `cls`
func note_place(cls: String, at: Dictionary, file: String, asked := false) -> void:
	if not _place_lines.has(cls):
		_place_lines[cls] = {"file": _file if _file != "" else file, "line": at.get("line", 0), "col": at.get("col", 1)}
	if asked:
		_place_asked[cls] = true


# A physics body whose script is a plain node's (`extends SimulatedIdentity`) and has its place in simulated code: that
# place is a Transform's, and this node's is its body's, so the code would never run for it. An error where the code has
# it, naming the node and what to extend; and one of a simulated script on a joint or a car's wheel, which has none
func _on_a_body(n: Dictionary, scene_file: String) -> void:
	var cls: String = n.get("class", "")
	var body: Dictionary = n.get("body", {})
	if n.has("lost"):
		var here := _file
		_file = scene_file
		_error(0, 0, "PGD0120", n.lost)
		_file = here
	if not _classes.has(cls) or BASES[_classes[cls].base] != "" or body.is_empty():
		return
	for c: String in _classes[cls].chain:
		if not _place_asked.has(c):
			continue
		var at: Dictionary = _place_lines.get(c, {"file": _classes[c].file, "line": 0, "col": 0})
		var native: String = body.get("native_class", "")
		var own := "Simulated" + native
		var first: String = _classes[cls].chain[0]   # what extends the simulated base itself
		var fix := "Make %s extend %s instead of %s." % [first, own, _classes[cls].base]
		if not BASES.has(own) and not (static_bases and native.begins_with("StaticBody")):
			var moved: String = "AnimatableBody2D" if n.get("flat", false) else "AnimatableBody3D"
			fix = "Change the node to an %s and make %s extend Simulated%s." % [moved, first, moved]
		var was := _file
		_file = at.file
		_error(at.line, at.col, "PGD0120", "This is the place of a plain node, and %s in %s, which has %s, is a %s: the match keeps its place in its body, which this code never reaches. %s" % [
			"the root" if n.get("path", ".") == "." else n.path, scene_file, cls, native, fix])
		_file = was
		return


# A node of a scene whose code keeps it when the scene changes, where the scene file shows it isn't at the top: an error
# naming the node, the node at the top it's under, the line that keeps it and the fix (owner, 2026-12-18: an error, as
# Unity's DontDestroyOnLoad of an object under another is). `top`: the node it's under at its scene's top, "" for a
# scene code instantiates, whose root it is under
func _keeps_nested(n: Dictionary, scene_file: String, instanced := false) -> void:
	var cls: String = n.get("class", "")
	var k := keeper(cls)
	if k.is_empty():
		return
	var path: String = n.get("path", "")
	var was := _file
	_file = scene_file
	if path == "." and not instanced:
		_error(0, 0, "PGD0114", "%s is its scene's root, which a scene change frees with the scene, so the `%s` of %s (%s:%d) can't keep it. Keep a node at the top of the scene, a child of its root." % [path, keep_call, cls, k.file, k.line])
	elif instanced or path.contains("/"):
		var top := "this scene's root" if instanced else path.get_slice("/", 0)
		_error(0, 0, "PGD0114", "%s has %s, whose code keeps it with `%s` (%s:%d), but it isn't at the top of its scene: it is under %s. Only a node at the top of its scene is kept when the scene changes. Keep %s instead, or make %s a child of the scene's root." % [
			path, cls, keep_call, k.file, k.line, top, "the root" if instanced else top, path.get_file()])
	_file = was


func _scene(scene: Array, level := 0) -> void:
	var scene_file: String = levels[level].path if level > 0 else _scene_file()
	PurrLowerVehicle.link(self, scene, scene_file)
	for n in scene:
		_keeps_nested(n, scene_file)
		_on_a_body(n, scene_file)
		_check_unresolved_links(n, scene_file)
	var main := level == 0
	var params := "with Main" if main else "with GodotLevel%d" % level
	if physics and main:
		params += ", mut %s.Physics physics" % box()
	if main and scene.any(func(n): return not n.has("joint")):
		params += ", mut GodotBuilt built"
		_has_built = true
	if not main:
		_emit("\nscene GodotLevel%d { } // %s, which simulated code changes to" % [level, levels[level].path], "", 0)
	if physics and flat and main:
		# Box2D in Godot's units: a meter is PIXELS_PER_METER of them, told before every step (not in FillMain: a start
		# that calls C is refused a Consensus room), and the world's speeds Box2D's own a meter (Godot's gravity is
		# already in pixels)
		_emit("\n// Box2D's world in Godot's 2D units: a meter is %s pixels, told before each step (a machine that joins from a\n// snapshot never had FillMain)\n[Before(Box2D.PhysicsStages.Step)]\nsystem Godot_Pixels()\n{\n    Box2D.UseLengthUnits(%s);\n}" % [_float(PIXELS_PER_METER), _float(PIXELS_PER_METER)], "", 0)
	_emit("\nevent(EarlySpawned) %s(%s)\n{" % ["FillMain" if main else "FillGodotLevel%d" % level, params], "", 0)
	if levels_used:
		_emit("    this.Add(GodotSource { node = %d }); // the runner shows the scene this stands for" % (-2 - level), "", 0)
	if physics and flat and main:
		_emit("    physics.gravity = %s;" % _float2(gravity_2d), "", 0)
		_emit("    physics.contactSpeed = %s;\n    physics.bounceSpeed = %s;\n    physics.hitSpeed = %s;" % [
			_float(3.0 * PIXELS_PER_METER), _float(PIXELS_PER_METER), _float(PIXELS_PER_METER)], "", 0)
	elif physics and main:
		_emit("    physics.gravity = %s;" % _float3(gravity), "", 0)
	var joints := []
	var joined := {}   # the paths of bodies a joint names, or with wheels
	for n in scene:
		if n.has("joint"):
			joints.append(n)
			joined[n.joint.a] = true
			joined[n.joint.b] = true
		elif n.has("wheel"):
			joined[n.wheel.car] = true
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
		var id := _node_id(n.path if main else "%s::%s" % [levels[level].path, n.path])
		var shown: Array = nodes if main else levels[level].nodes
		var comps_shown: Array = components if main else levels[level].components
		if n.has("wheel"):
			if names.has(n.wheel.car):   # A Part of its car's body, spawned after it: the scene has a wheel under its car
				var its := PurrLowerVehicle.parts(self, n, names[n.wheel.car])
				its.append_array(_component_values(n, comps_shown, {"owner_id": id}))
				its.append("GodotSource { node = %d }" % id)
				shown.append({"path": n.path, "class": "", "parent": -1, "id": id})
				if linked.has(n.path):
					names[n.path] = "wheel_%d" % i
				_emit("    %sSpawn(%s); // %s" % ["var wheel_%d = " % i if linked.has(n.path) else "", ", ".join(its), n.path], "", 0)
				if main:
					_listed.append({"id": id, "lines": []})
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
		var node_comps: Array = n.get("components", [])
		parts.append_array(_component_values(n, comps_shown, {"owner_id": id}))
		if cls != "" or not node_comps.is_empty() or n.body.type != "Static":
			# A body that moves is shown by its node, with a script or none; a nested node by its place under its parent's
			parts.append("GodotSource { node = %d }" % id)
			shown.append(_scaled({"path": n.path, "class": cls, "parent": up.get("node", -1), "id": id}, n))
		elif main:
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
			spawned[n.path] = {"name": name, "node": shown.size() - 1}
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
		if main:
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


# The components of a node's SimulatedComponent children, which go on its entity, with the Inspector's values; each is
# listed in `shown` for the runner, with `whose` its entity is
func _component_values(n: Dictionary, shown: Array, whose: Dictionary) -> Array:
	var out := []
	for comp in n.get("components", []):
		var cls: String = comp.get("class", "")
		if _classes.has(cls):
			out.append_array(_chain_values(cls, comp.get("fields", {})))
			shown.append({"path": comp.path, "class": cls}.merged(whose))
	return out


static func unresolved_link_message(owner: String, name: String, path: String, target: String) -> String:
	return "`%s.%s` on %s has NodePath(\"%s\") but Godot loaded it as null. Reassign the node in the Inspector, or check the path and include `%s` in the node header's `node_paths`." % [owner, name, path, target, name]


func _check_unresolved_links(n: Dictionary, scene_file: String) -> void:
	for holder in [n] + n.get("components", []):
		for name in holder.get("unresolved_links", {}):
			var owner := declaring(holder.get("class", ""), "fields", name)
			if owner == "":
				continue
			var field: Dictionary = _classes[owner].fields[name]
			if not field.get("export", false) or _purr_type(field.type, owner) != "Entity":
				continue
			var was := _file
			_file = scene_file
			_error(0, 0, "PGD0106", unresolved_link_message(owner, name, holder.path, holder.unresolved_links[name]))
			_file = was


# The paths of the nodes in a node's slots, and in its components'
static func _linked(n: Dictionary) -> Array:
	var out := []
	for holder in [n] + n.get("components", []):
		for v in holder.get("links", {}).values():
			out.append_array((v if v is Array else [v]).filter(func(p): return p != ""))
	return out


# Queue links after all spawns so even cyclic references have handles. EarlySpawned has already run when these
# commands drain. Replacing the component here would undo everything its handler wrote.
func _links(n: Dictionary, names: Dictionary, scene := "") -> Array:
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
				var missing := paths.filter(func(p): return p != "" and not names.has(p))
				if not missing.is_empty():
					_file = scene if scene != "" else _scene_file()
					_error(0, 0, "PGD0106", "`%s` of %s is set to %s, which isn't in the match. Use a node with a simulated script or a physics body, or name the field `_%s` to keep it on this machine." % [name, holder.get("path", scene), missing[0], name])
					_file = ""
					continue
				var held := paths.map(func(p): return names[p] if p != "" else "default")
				given.append([name, "[%s]" % ", ".join(held) if links[name] is Array else held[0]])
			if given.is_empty():
				continue
			var event_name := _link_event(c, given)
			var fields := given.map(func(g): return "%s = %s" % g)
			out.append("%s.Send(%s { %s });" % [names[n.path], event_name, ", ".join(fields)])
	return out


# Share the handler across all instances with the same slots. Leave a slot alone when code already filled it.
func _link_event(cls: String, given: Array) -> String:
	var key := cls + ":" + ",".join(given.map(func(g): return g[0]))
	if _link_handlers.has(key):
		return _link_handlers[key].name
	var id := _link_handlers.size()
	var event_name := "Godot.Links.Set%d" % id
	var fields := PackedStringArray()
	var body := PackedStringArray()
	for g in given:
		var field: String = g[0]
		var type := _purr_type(_classes[cls].fields[field].type, cls)
		fields.append("%s %s;" % [type, field])
		var unset := "linked.%s.count == 0" % field if type == "List<Entity>" else "linked.%s == default" % field
		body.append("    if (%s) linked.%s = e.%s;" % [unset, field, field])
	var code := "\nnamespace Godot.Links { event Set%d { %s } }\nevent(%s e) Godot_Link%d(mut %s linked)\n{\n%s\n}" % [
		id, " ".join(fields), event_name, id, cls, "\n".join(body)]
	_link_handlers[key] = {"name": event_name, "code": code}
	return event_name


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
		# A scene's own entity (a level's, -2 and below: Godot.Levels) is no node
		var gone := "if (row.%s.node >= 0) row.entity.Destroy();" % q[1] if levels_used and q[0] == "shown" else "row.entity.Destroy();"
		_emit("    foreach (var row in %s)\n    {\n        switch (row.%s.node)\n        {\n%s\n            default: %s break;\n        }\n    }" % [q[0], q[1], "\n".join(cases), gone], "", 0)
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
	_file = scene if scene != "" else _scene_file()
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
			_file = scene if scene != "" else _scene_file()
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
	_parted = true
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
	_file = scene if scene != "" else _scene_file()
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
		_parted = true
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
const AXIS_TO_Z := [Quaternion(Vector3.UP, PI / 2.0), Quaternion(Vector3.RIGHT, -PI / 2.0), Quaternion.IDENTITY]
const AXIS_TO_X := [Quaternion.IDENTITY, Quaternion(Vector3.BACK, PI / 2.0), Quaternion(Vector3.UP, -PI / 2.0)]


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
	var parts := _place_2d(n, position, rotation) if n.get("flat", false) else _place_3d(n, position, rotation)
	if not _body_tags.is_empty() and not n.get("body", {}).is_empty():
		# A frozen rigid body still has its original class. Tile collisions have no native node.
		var native: String = n.body.get("native_class", "")
		for tag in _body_tags:
			if tag.begins_with("Simulated") and n.get("class", "") == "":
				continue
			if native != "" and ClassDB.is_parent_class(native, _body_tags[tag]):
				parts.append("Godot." + tag)
	return parts


func _place_3d(n: Dictionary, position: String, rotation: String) -> Array:
	var body: Dictionary = n.get("body", {})
	if body.is_empty():
		# No class of its own: a plain Node3D is an entity only where it carries components (notes/godot/components.md)
		if n.get("class", "") == "" and n.get("components", []).is_empty():
			return []
		return ["Transform { localPosition = %s, localRotation = %s, localScale = %s }" % [position, rotation, _float3(n.scale)]]
	var type: String = "Kinematic" if body.type in ["Area", "Character"] else body.type
	var b := PackedStringArray(["type = Box3D.BodyType." + type, "position = " + position, "rotation = " + rotation])
	for s in body_settings_3d(body):
		b.append("%s = %s" % s)
	if body.get("rewind", false):
		b.append("rewind = true")
	var out := ["Box3D.Body { %s }" % ", ".join(b)]
	if body.type == "Kinematic":
		_helpers_used["Animate3D"] = true
		out.append("Box3D.Target")
	var controls := body_controls_3d(body)
	if controls != "":
		out.append(controls)
	if body.has("vehicle"):
		uses_vehicles = true
		out.append("Vehicles.Vehicle")
		if body.vehicle.values().any(func(v: float) -> bool: return v != 0.0):
			_said_for_nothing(n, body.vehicle)
	out.append(_filter_mark(body))
	var shapes := _shapes(n)
	if not shapes.is_empty():
		out.append_array(shapes[0])   # the first shape of each kind is the body's own; _parts gives the rest
	if body.type == "Character":
		out.append(_character_3d(n))
	return out


# A VehicleBody3D's Engine Force, Steering and Brake as the Inspector has them reach no wheel, in Godot itself: only what
# code sets there is each wheel's
func _said_for_nothing(n: Dictionary, vehicle: Dictionary) -> void:
	var names := vehicle.keys().filter(func(name: String) -> bool: return vehicle[name] != 0.0).map(func(name: String) -> String: return name.capitalize())
	var w := {"file": _placing if _placing != "" else _scene_file(), "line": 0, "col": 0, "code": "PGD0119",
		"message": "%s's %s in the Inspector moves no wheel, as in Godot: a VehicleBody3D gives its wheels what code sets. Set it in the car's tick, or on each VehicleWheel3D in the Inspector." % [
			"The root" if n.get("path", ".") == "." else n.path, " and ".join(names)]}
	if not warnings.has(w):
		warnings.append(w)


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


static func animate_3d(clock: String) -> String:
	return """
// Let characters read the authored pose first. Then send the deck there over the step so a rigid
// body at its edge feels both the translation and the turn. New bodies start at their authored pose.
[Stage(Box3D.PhysicsStages.Step, 0)]
system Godot_Animate3D(mut Box3D.Body body, mut Box3D.Target target%s)
{
    if (body.id == 0%s) return;
    if (body.position != body.stepPosition)
    {
        target.moves = true;
        target.position = body.position;
        body.position = body.stepPosition;
    }
    if (body.rotation.value != body.stepRotation.value)
    {
        target.turns = true;
        target.rotation = body.rotation;
        body.rotation = body.stepRotation;
    }
}""".replace("\r", "") % [", " + clock + " clock" if clock != "" else "", " || !clock.fixedStep" if clock != "" else ""]


## Both frontends let characters ride the authored pose first, then move the deck through Box2D's step.
static func animate_2d(clock: String) -> String:
	return """
[Stage(Box2D.PhysicsStages.Step, 0)]
system Godot_Animate2D(mut Box2D.Body body, mut Box2D.Target target%s)
{
    if (body.id == 0%s) return;
    if (body.position != body.stepPosition)
    {
        target.moves = true;
        target.position = body.position;
        body.position = body.stepPosition;
    }
    if (body.angle != body.stepAngle)
    {
        target.turns = true;
        target.angle = body.angle;
        body.angle = body.stepAngle;
    }
}""".replace("\r", "") % [", " + clock + " clock" if clock != "" else "", " || !clock.fixedStep" if clock != "" else ""]


## A 3D body's Godot settings (PurrBuild._body) as Box3D.Body's fields, [name, value] each: those a dynamic one has from
## the start, in GDScript's games and in C#'s (PurrBuildCSharp)
static func body_settings_3d(body: Dictionary) -> Array:
	var b := []
	if body.type != "Dynamic":
		return b
	b.append(["mass", _float(body.get("mass", 1.0))])
	if body.has("center"):
		b.append_array([["automaticCenterOfMass", "false"], ["centerOfMass", _float3(body.center)]])
	if body.get("velocity", Vector3.ZERO) != Vector3.ZERO:
		b.append(["velocity", _float3(body.velocity)])
	if body.get("spin", Vector3.ZERO) != Vector3.ZERO:
		b.append(["angularVelocity", _float3(body.spin)])
	if body.get("gravity_scale", 1.0) != 1.0:
		b.append(["gravityScale", _float(body.gravity_scale)])
	if body.get("linear_damp", 0.0) != 0.0:
		b.append(["linearDamping", _float(body.linear_damp)])
	if body.get("angular_damp", 0.0) != 0.0:
		b.append(["angularDamping", _float(body.angular_damp)])
	if body.get("continuous", false):
		b.append(["bullet", "true"])
	if body.get("sleeping", false):
		b.append(["asleep", "true"])
	return b


## The Box3D.BodySettings a 3D body needs: its locked axes, and Can Sleep off. "" where it needs none
static func body_controls_3d(body: Dictionary) -> String:
	var l := PackedStringArray()
	for k in body.get("locks", []):
		l.append("%s = true" % k)
	if body.type == "Dynamic" and not body.get("can_sleep", true):
		l.append("sleeping = false")
	return "Box3D.BodySettings { %s }" % ", ".join(l) if not l.is_empty() else ""


# A rigid body's settings the match hasn't, said: an inertia of its own, and a force or torque the Inspector gives it
# for good. [code, sentence] each
static func _settings_held(body: Dictionary, path: String) -> Array:
	var problems := []
	if body.get("inertia", 0.0) > 0.0:
		problems.append(["PGD0092", "%s has custom inertia, which isn't supported. Set Inertia to 0, or lock its rotation to stop it turning." % path])
	if body.get("pushed", false):
		problems.append(["PGD0092", "%s has a Constant Force or Constant Torque, which the match doesn't apply. Set them to 0 and call `apply_central_force` or `apply_torque` in its script's tick." % path])
	return problems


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
	if body.get("animatable", false):
		_helpers_used["Animate2D"] = true
		out.append("Box2D.Target")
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
	var mask := int(n.body.get("mask", 1))
	_character_masks[mask] = true
	f.append("@@meets:%d@@" % mask)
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
	problems.append_array(_settings_held(body, path))
	if body.get("type", "") == "Character" and n.get("class", "") != "":
		var shapes: Array = body.get("shapes", [])
		if shapes.size() != 1 or not shapes[0].kind in ["Box", "Circle", "Capsule"]:
			problems.append(["PGD0093", "%s has %s. `move_and_slide` needs exactly one rectangle, circle or capsule CollisionShape2D." % [path, "no shape" if shapes.is_empty() else "%d shapes" % shapes.size() if shapes.size() > 1 else "a %s" % shapes[0].kind.to_lower()]])
	if not problems.is_empty():
		_file = scene if scene != "" else _scene_file()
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
	var path: String = n.get("path", scene)
	var problems := _settings_held(body, path)
	for s in body.get("shapes", []):
		var problem := ""
		var code := "PGD0087"
		if s.kind == "Mesh" and s.faces.size() > 3 * (1 << 20):   # MESH_MOST (packages/box3d/bridge.c)
			problem = "%s has a ConcavePolygonShape3D of %d triangles, and the match takes up to 1,048,576 in one. Split the mesh into several, each its own CollisionShape3D." % [path, s.faces.size() / 3]
		elif s.kind == "HeightField" and s.columns * s.rows > 2049 * 2049:   # HEIGHTS_MOST (packages/box3d/bridge.c)
			problem = "%s has a HeightMapShape3D of %d by %d heights, and the match takes up to 2049 by 2049 in one. Split the map into several StaticBody3Ds." % [path, s.columns, s.rows]
		elif s.kind == "Unsupported":
			problem = "%s's %s is a %s, which isn't supported. Use a box, sphere, capsule, cylinder, convex, concave polygon or height map shape." % [path, s.path, s["class"]]
		elif s.kind in ["Mesh", "HeightField"] and body.type != "Static":
			code = "PGD0088"
			problem = "%s has a %s, which only a StaticBody3D supports. Use ConvexPolygonShape3D, boxes, spheres or capsules on moving bodies." % [path, "ConcavePolygonShape3D" if s.kind == "Mesh" else "HeightMapShape3D"]
		elif s.kind == "HeightField" and scene != "":
			code = "PGD0088"
			problem = "%s can't contain a HeightMapShape3D, because code instantiates it. Put the terrain in the main scene." % scene
		if problem != "":
			problems.append([code, problem])
	for p in problems:
		_file = scene if scene != "" else _scene_file()
		_error(0, 0, p[0], p[1])
		_file = ""
	return problems.is_empty()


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
		var map := [s.columns, s.rows, s.heights]
		if not mesh_fields.has(map):
			mesh_fields[map] = _terrain_fields(s.columns, s.rows, s.heights)
		var f := PackedStringArray([mesh_fields[map]])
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


## The line of the game that names each of `files` (mesh_files)
static func mesh_assets(files: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for file: String in files:
		out.append("asset List<byte> %s = \"meshes/%s\";" % [file.get_basename(), file])
	return out


# The name of a file of the build's by its bytes, which it keeps
func _file_of(called: String, bytes: PackedByteArray, extension: String) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	var name := called + "_" + hashing.finish().hex_encode().left(32)
	mesh_files[name + extension] = bytes
	return name


# A height map as its collider has it: a file, as Unity's export writes a terrain (notes/unity/terrain-export.md), but
# saying its squares are cut Godot's way (2). A height that isn't a number is Godot's way to cut a hole: every square it's
# a corner of is one.
func _terrain_fields(columns: int, rows: int, map: PackedFloat32Array) -> String:
	var heights := map.duplicate()
	var low := INF
	var high := -INF
	var missing := PackedInt32Array()
	for i in heights.size():
		var h := heights[i]
		if is_nan(h):
			missing.append(i)
		else:
			low = minf(low, h)
			high = maxf(high, h)
	if low > high:
		low = 0.0
		high = 0.0
	if high <= low:
		high = low + 1.0
	var holes := PackedByteArray()
	if not missing.is_empty():
		holes.resize((columns - 1) * (rows - 1))
	for i in missing:
		heights[i] = low
		for z in range(maxi(i / columns - 1, 0), mini(i / columns, rows - 2) + 1):
			for x in range(maxi(i % columns - 1, 0), mini(i % columns, columns - 2) + 1):
				holes[x + z * (columns - 1)] = 1
	var bytes := "PURRTERR".to_ascii_buffer()
	bytes.append_array(PackedInt32Array([2, columns, rows, holes.size()]).to_byte_array())
	bytes.append_array(PackedFloat32Array([1, 1, 1]).to_byte_array())
	bytes.append_array(heights.to_byte_array())
	bytes.append_array(holes)
	return "baked = %s, minimumHeight = %s, maximumHeight = %s" % [_file_of("GodotTerrain", bytes, ".terrain"), _float(low), _float(high)]


# A mesh's triangles as its collider has them: written there, or a big one's file, as Unity's export writes one
# (notes/unity/mesh-export.md), which no number of is text for the compiler to read.
# Godot's faces are clockwise from the front, Box3D's counterclockwise: each triangle turned over. Godot has three points a
# triangle, and Box3D takes an edge for an inner one, which nothing catches on, by the points its two triangles share:
# each place is one point (-0.0 is 0.0's, by the sum)
func _mesh_fields(faces: PackedVector3Array) -> String:
	var places := {}
	var corners := PackedInt32Array()
	corners.resize(faces.size() - faces.size() % 3)
	for t in range(0, corners.size(), 3):
		corners[t] = places.get_or_add(faces[t] + Vector3.ZERO, places.size())
		corners[t + 1] = places.get_or_add(faces[t + 2] + Vector3.ZERO, places.size())
		corners[t + 2] = places.get_or_add(faces[t + 1] + Vector3.ZERO, places.size())
	if places.size() * 12 + corners.size() * 4 < 4096:   # As the compiler has it (KEPT_LEAST)
		return "vertices = [%s], indices = [%s]" % [", ".join(places.keys().map(func(p: Vector3) -> String: return _float3(p))),
			", ".join(Array(corners).map(func(i: int) -> String: return str(i)))]
	var points := PackedFloat32Array()   # 32-bit whatever Godot's Vector3 is
	points.resize(places.size() * 3)
	var at := 0
	for p: Vector3 in places:
		points[at] = p.x
		points[at + 1] = p.y
		points[at + 2] = p.z
		at += 3
	var bytes := "PURRMESH".to_ascii_buffer()
	bytes.append_array(PackedInt32Array([1, places.size(), corners.size(), 0]).to_byte_array())
	bytes.append_array(points.to_byte_array())
	bytes.append_array(corners.to_byte_array())
	return "baked = " + _file_of("GodotMesh", bytes, ".mesh")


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
				if not mesh_fields.has(s.faces):
					mesh_fields[s.faces] = _mesh_fields(s.faces)
				f.append(mesh_fields[s.faces])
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
const CHARACTER_FILTER_2D := ", @@character-filter@@"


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
	# Only now have we seen every packed scene. Fold a shared mask into the calls, otherwise read each node's.
	if flat:
		if _character_masks.size() > 1:
			s = s.replace(CHARACTER_FILTER_2D, ", Box2D.QueryFilter { category = 0x%x, mask = character.meets }" % (1 << RAY_BIT))
		else:
			var shared := 1 if _character_masks.is_empty() else int(_character_masks.keys()[0])
			s = s.replace(CHARACTER_FILTER_2D, ray_mark(shared))
			s = s.replace(", @@meets:%d@@" % shared, "")
	# A ray or a character's own casts meet the bodies whose layers its mask includes.
	var re := RegEx.create_from_string(", @@(ray|meets|wheel):(-?\\d+)@@")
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
			elif m.get_string(1) == "wheel":   # Box3D.Wheel's own, which are a QueryFilter's
				text = ", category = 0x%x, mask = %s" % [1 << RAY_BIT, "-1" if all and active else "0x%x" % bits]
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
		elif t == "PlayerID":
			if typeof(values[name]) == TYPE_INT:
				var pn := int(values[name])
				v = "PlayerID(%d)" % (pn - 1) if pn > 0 else "default"
		elif t == "Array[PlayerID]":
			if values[name] is Array:
				var pitems := PackedStringArray()
				for elem in values[name]:
					var pn := int(elem)
					pitems.append("PlayerID(%d)" % (pn - 1) if pn > 0 else "default")
				v = "[%s]" % ", ".join(pitems)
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
		var flat := put_flat(_classes[cls].base)
		var place := "float2 position, float rotation" if flat else "float3 position, quaternion rotation"
		var pose_out := "out float2 position, out float rotation" if flat else "out float3 position, out quaternion rotation"
		for i in scenes.size():
			var info: Dictionary = _scene_info[i]
			if info.get("class", "") != cls:
				continue
			_placing = scenes[i].path
			PurrLowerVehicle.link(self, [info] + info.get("nested", []), scenes[i].path)
			_on_a_body(info, scenes[i].path)
			_check_unresolved_links(info, scenes[i].path)
			for under in info.get("nested", []):
				_keeps_nested(under, scenes[i].path, true)
				_on_a_body(under, scenes[i].path)
				_check_unresolved_links(under, scenes[i].path)
			var at := _float2(info.get("position", Vector2.ZERO)) if flat else _float3(info.get("position", Vector3.ZERO))
			var turn := _float(info.get("angle", 0.0)) if flat else _quat(info.get("rotation", Quaternion.IDENTITY))
			values.append("        if (scene == %d)\n        {\n            position = %s;\n            rotation = %s;\n            return %s { %s };\n        }" % [
				i, at, turn, cls, ", ".join(_field_values(cls, info.get("fields", {})))])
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
		_placing = ""
		if spawns.is_empty():
			var site: Dictionary = _spawned[cls]
			_file = site.file
			_error(site.line, site.col, "PGD0063", "No scene has a %s root. Assign its PackedScene in the Inspector or preload the scene." % cls)
			_file = ""
			continue
		_emit("    %s %s(int scene, %s)\n    {\n%s\n        position = default;\n        rotation = %s;\n        return %s { };\n    }" % [
			cls, cls, pose_out, "\n".join(values), "0.0" if flat else "quaternion.identity", cls], "", 0)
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
	var linked := {}
	for n in [info] + nested:
		for l in _linked(n):
			linked[l] = true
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
		if n.has("wheel"):
			if names.has(n.wheel.car):
				var its := PurrLowerVehicle.parts(self, n, names[n.wheel.car])
				its.append_array(_component_values(n, scene_comps, {"part_node": shown.size()}))
				its.append("GodotPart { root = root, node = %d }" % shown.size())
				shown.append({"path": n.path, "class": "", "parent": -1})
				names[n.path] = "part_%d" % k
				_parted = true
				out.append("%s%sSpawn(%s); // %s" % [pad, "var part_%d = " % k if linked.has(n.path) else "", ", ".join(its), n.path])
			continue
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
		parts.append_array(_component_values(n, scene_comps, {"part_node": part_idx}))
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
		_parted = true
		out.append("%svar %s = Spawn(%s); // %s" % [pad, name, ", ".join(parts), n.path])
		if n.get("body", {}).is_empty():
			# Placed under its parent, the root or the simulated node it's nested under (a body is placed in the world)
			out.append("%s%s.SetParent(%s);" % [pad, name, names.get(up, "root")])
		if cls != "":
			out.append("%sif (owned) %s.Add(Owner { player = owner });" % [pad, name])
		for p in _parts(n):
			out.append("%sSpawn(%s.Part { of = %s }, %s, GodotPart { root = root, node = -1 });" % [pad, box(), name, ", ".join(p)])
	for l in _links(info, names, path):
		out.append(pad + l)
	for n in nested:
		if names.has(n.path):
			for l in _links(n, names, path):
				out.append(pad + l)
	for j in joints:
		_joint(j, bodies, path, out, pad)
	scenes[i]["parts"] = shown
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


## What a view call takes: values a `[Shown]` event carries and the runner hands a function as Godot's own
const VIEW_CALL_TYPES := ["int", "float", "bool", "String", "Vector2", "Vector3", "Vector4", "Vector2i", "Vector3i", "Quaternion", "Color", "Entity", "PlayerID"]


# `Simulated.view_call(_play_hit)` / `Simulated.view_call_verified(_play_death)` at the top of `_ready()`: a local
# function that simulated code calls. Its call is a `[Shown]` event of Godot.Views (PurrLowerCtx._view_call_send), and
# the runner plays the function for it as it plays a `Simulated.view` lambda (godot.json `views`).
func _bind_view_call(c: Dictionary, info: Dictionary, vc: Dictionary, is_system: bool) -> void:
	var kind: String = vc.kind
	if vc.args.size() != 1 or vc.args[0].k != "name" or not vc.chain.is_empty():
		_error(vc.line, vc.col, "PGD0108", "`Simulated.%s` takes one function of this script: `Simulated.%s(_play_hit)`." % [kind, kind])
		return
	var fn_name: String = vc.args[0].id
	var found := {}
	for f in c.funcs:
		if f.name == fn_name:
			found = f
	if found.is_empty():
		_error(vc.args[0].line, vc.args[0].col, "PGD0108", "%s has no function `%s` for `Simulated.%s`. Write `func %s(...) -> void:` in this script." % [c.name, fn_name, kind, fn_name])
		return
	if not fn_name.begins_with("_"):
		_error(found.line, 1, "PGD0108", "A view call is local code, so its name starts with `_`. Rename `%s` to `_%s`." % [fn_name, fn_name])
		return
	if info.view_calls.has(fn_name):
		_error(vc.line, vc.col, "PGD0108", "`%s` is a view call already. Keep one of `Simulated.view_call(%s)` and `Simulated.view_call_verified(%s)`." % [fn_name, fn_name, fn_name])
		return
	if not found.get("view_call", false):
		_error(vc.line, vc.col, "PGD0108", "`%s` is also bound with `Simulated.on`, `local` or `verified`. Give the view call a function of its own." % fn_name)
		return
	if is_system and not found.get("static", false):
		_error(found.line, 1, "PGD0098", "Make `%s` a `static func`. %s extends SimulatedSystem." % [fn_name, c.name])
		return
	if found.ret != "" and found.ret != "void":
		_error(found.line, 1, "PGD0108", "`%s` is a view call: it runs after the tick and returns nothing. Write `-> void`." % fn_name)
		return
	var params := []
	var ev_fields := []
	var names := PackedStringArray()
	for pi in found.params.size():
		var p: Dictionary = found.params[pi]
		var ptype: String = p.type
		var given = p.get("default")
		if ptype == "" and given != null:
			ptype = PurrGDParser._literal_type(given)
		if ptype == "":
			_error(p.line, p.col, "PGD0108", "Give `%s` a type, so the match knows what to send: `%s: int`." % [p.name, p.name])
			return
		var vckey := "view_call:%s.%s.%d" % [c.name, fn_name, pi]
		if _player_types.has(vckey):
			ptype = _apply_player_type(ptype, _player_types[vckey])
		var ctype := _ctx_type(ptype, c.name)
		var carried: bool = ctype in VIEW_CALL_TYPES or ctype.begins_with("Enum:") or ctype.begins_with("Entity:")
		var purr: String = purr_of_ctx(ctype) if carried else ""
		if purr == "":
			_error(p.line, p.col, "PGD0108", "A view call can't take `%s: %s`. Pass a number, a bool, a String, a vector, a Quaternion, a Color, an enum or a simulated node." % [p.name, ptype])
			return
		if given != null and not _view_call_default(given):
			_error(p.line, p.col, "PGD0108", "The default of `%s` must be a literal such as `1`, `0.5`, `true` or `\"hit\"`: every call sends it." % p.name)
			return
		var field := "a%d" % params.size()
		params.append({"name": p.name, "type": ctype, "preset": given})
		ev_fields.append({"name": field, "purr": purr})
		names.append(field)
	var ev_name := "%s_%s" % [c.name, fn_name]
	var is_static: bool = found.get("static", false)
	info.view_calls[fn_name] = {"cls": c.name, "fn": fn_name, "event": ev_name, "line": info.view_calls.size(), "params": params, "is_static": is_static,
		"verified": kind == "view_call_verified"}
	_view_events.append({"name": ev_name, "fields": ev_fields, "file": c.file, "line": found.line})
	var played: String = ("load(\"%s\").%s(%s)" % [c.file, fn_name, ", ".join(names)]) if is_static else ("_self.%s(%s)" % [fn_name, ", ".join(names)])
	views["Godot.Views." + ev_name] = {"fn": "c_" + ev_name, "params": Array(names), "body": played, "verified": kind == "view_call_verified"}


static func _view_call_default(e: Dictionary) -> bool:
	if e.k == "unary":
		return e.e.k == "num"
	return e.k in ["num", "bool", "str"]


## The view call `name` of `cls` (a simulated class, with the classes it extends, or a SimulatedSystem): {} for none
func view_call_of(cls: String, name: String) -> Dictionary:
	if _classes.has(cls):
		var holder := declaring(cls, "view_calls", name)
		return _classes[holder].view_calls[name] if holder != "" else {}
	if _systems.has(cls):
		return _systems[cls].view_calls.get(name, {})
	return {}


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
	if _character_masks.size() > 1:
		_asked["mask2d"] = true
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
    long meets = -1; // @mask2d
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
[Stage(Box2D.PhysicsStages.Step, -1)]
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
    if (Math.LengthSq(ride) < Godot.Characters.NoMoveSq) return;
    mut var filter = Box2D.QueryFilter { };
    if (world.TryGet<Box2D.CollisionFilter>(this, out var its)) filter = Box2D.QueryFilter { mask = its.mask };
    filter.oneWay = true;
    if (Godot.Characters.CastPast(physics, body, character, at, ride, on, out var hit, filter)) ride = ride * hit.fraction;
    body.velocity += ride / time.dt;
    character.realVelocity += ride / time.dt; // @real
}

namespace Godot.Characters
{
    const float Gap = %s; // What a character keeps between it and what it meets, in pixels
    const float Slop = %s; // How short of what it meets a cast stops, which is Box2D's, in pixels
    const float NoMoveSq = 0.000001; // A shorter move than this is none: its length squared, in pixels
    const float NoNormalSq = 0.5; // A normal is 1 long, or 0 where there is none: between the two, squared
    const float WayOutShare = 0.5; // Of the way out, in one tick: the other goes too where that's a character
    const float AlongIt = 0.0001; // A move less far than this into something goes along it, in pixels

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
        if (Math.LengthSq(motion) < NoMoveSq) return met; // @move
        if (CastCharacter(physics, body, c, from, motion, out var hit, filter)) // @move
        { // @move
            float2 n = StartsIn(hit) ? -Math.Normalize(motion) : hit.normal; // @move
            if (Math.Dot(n, motion) < 0.0) // @move
            { // @move
                travel = motion * hit.fraction + n * Slop; // @move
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

    // All of what it meets on that way, the nearest first
    bool CastAllCharacter(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 from, float2 motion, out List<Box2D.RayHit> hits, Box2D.QueryFilter filter)
    {
        if (c.shape == 1) return physics.CastAll(Box2D.Circle { radius = c.radius, offset = c.offset }, from, body.angle, from + motion, out hits, body, false, filter);
        if (c.shape == 2) return physics.CastAll(Box2D.Capsule { a = c.a, b = c.b, radius = c.radius }, from, body.angle, from + motion, out hits, body, false, filter);
        return physics.CastAll(Box2D.Box { size = c.size, offset = c.offset }, from, body.angle, from + motion, out hits, body, false, filter);
    }

    // It starts in what it met, or as close as a slop to it: no normal says which way is out
    bool StartsIn(Box2D.RayHit hit)
    {
        return Math.LengthSq(hit.normal) < NoNormalSq;
    }

    // The shortest way out of a part it starts in to the gap it keeps, a share of it: from where it is, as the last step left the part
    float2 WayOutOf(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 at, Entity part)
    {
        var apart = physics.Distance(body, at, body.angle, part);
        float2 n = apart.overlapped ? -apart.normal : apart.normal;
        // No step has had it yet, so nothing says which way is out
        if (!apart.valid || Math.LengthSq(n) < NoNormalSq) return c.up * Gap;
        return n * ((Gap - apart.distance) * WayOutShare);
    }

    float2 NormalOf(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 at, Box2D.RayHit hit)
    {
        return StartsIn(hit) ? Math.Normalize(WayOutOf(physics, body, c, at, hit.part)) : hit.normal;
    }

    // The way out of all it starts in, as far as nothing else is in the way: between two on either side of it
    float2 WayOut(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 at, float2 motion, Box2D.QueryFilter filter)
    {
        mut float2 least = float2(0.0, 0.0);
        mut float2 most = float2(0.0, 0.0);
        CastAllCharacter(physics, body, c, at, motion, out var inside, filter);
        foreach (var each in inside)
        {
            if (!StartsIn(each)) continue;
            float2 wayOut = WayOutOf(physics, body, c, at, each.part);
            least = Math.Min(least, wayOut);
            most = Math.Max(most, wayOut);
        }
        float2 way = least + most;
        if (Math.LengthSq(way) < NoMoveSq) return way;
        CastAllCharacter(physics, body, c, at, way, out var ahead, filter);
        foreach (var each in ahead)
        {
            if (!StartsIn(each)) return way * each.fraction + each.normal * (Gap - Slop);
        }
        return way;
    }

    // As CastCharacter, but on past `on`, and past what it starts in where it goes out of it
    bool CastPast(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, float2 from, float2 motion, Entity on, out Box2D.RayHit hit, Box2D.QueryFilter filter)
    {
        if (!CastCharacter(physics, body, c, from, motion, out hit, filter)) return false;
        if (hit.entity != on && !StartsIn(hit)) return true;
        CastAllCharacter(physics, body, c, from, motion, out var hits, filter);
        foreach (var each in hits)
        {
            if (each.entity == on || StartsIn(each) && Math.Dot(NormalOf(physics, body, c, from, each), motion) > -AlongIt) continue;
            hit = each;
            return true;
        }
        hit = default;
        return false;
    }

    // What the next piece of its move meets, once it's out of what it starts in
    bool Meets(Box2D.Physics physics, Box2D.Body body, GodotCharacter2D c, mut float2 at, float2 motion, mut bool freed, out Box2D.RayHit hit, Box2D.QueryFilter filter)
    {
        if (!CastCharacter(physics, body, c, at, motion, out hit, filter)) return false;
        if (!StartsIn(hit)) return true;
        if (!freed) at += WayOut(physics, body, c, at, motion, filter);
        freed = true;
        return CastPast(physics, body, c, at, motion, default, out hit, filter);
    }

    bool MoveAndSlide(Box2D.Physics physics, mut Box2D.Body body, mut GodotCharacter2D c, float dt, Box2D.QueryFilter meets = default)
    {
        mut var filter = meets;
        filter.oneWay = true; // Up through a one-way platform, and onto it
        if (c.floating) return MoveFloating(physics, body, c, dt, filter); // @float
        float floor = Math.Cos(c.floorMaxAngle) - 0.0001;
        bool was = c.onFloor;
        c.onFloor = false;
        c.onWall = false;
        c.onCeiling = false;
        mut bool collided = false;
        mut float2 at = body.position;
        mut float2 motion = c.velocity * dt;
        mut bool freed = false; // It's been moved out of what it started in
        c.slid.Clear(); // @slid
        c.lastMotion = float2(0.0, 0.0); // @last
        for (mut int i = 0; i < c.slides; i++)
        {
            if (Math.LengthSq(motion) < NoMoveSq) break;
            if (!Meets(physics, body, c, at, motion, freed, out var hit, filter))
            {
                c.lastMotion = motion; // @last
                at += motion;
                break;
            }
            collided = true;
            float2 n = NormalOf(physics, body, c, at, hit);
            float2 travel = motion * hit.fraction + hit.normal * (Gap - Slop);
            at += travel;
            mut float2 rest = motion * (1.0 - hit.fraction);
            c.lastMotion = travel; // @last
            c.slid.Add(GodotCollision2D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = travel, remainder = rest }); // @slid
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
            float2 down = c.up * -(c.snap + Gap);
            bool met = Meets(physics, body, c, at, down, freed, out var under, filter);
            float2 n = met ? NormalOf(physics, body, c, at, under) : float2(0.0, 0.0);
            if (met && Math.Dot(n, c.up) >= floor)
            {
                at += down * under.fraction + under.normal * (Gap - Slop);
                c.onFloor = true;
                c.floorNormal = n;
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
    }""" % [_float(2.0 * slop), _float(slop)]) + _floating(true) + "\n}", "", 0)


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
[Stage(Box3D.PhysicsStages.Step, -1)]
system Godot_Character3DRides(Box3D.Physics physics, mut Box3D.Body body, mut GodotCharacter3D character, World world, Time time,
    query (with Box3D.Target, Box3D.Body obstacle, Box3D.Box box, without Box3D.Off, without Far) boxes)
{
    Entity support = character.floor;
    GodotRide3D(physics, body, character, world, time);
    if (character.shape != 2 || body.rotation.value.x != 0 || body.rotation.value.z != 0) return;
    mut var filter = Box3D.QueryFilter { };
    if (character.meets != -1) filter = Box3D.QueryFilter { category = 0x4000000000000000, mask = character.meets };
    foreach (var row in boxes)
    {
        if (row.entity == support || row.obstacle.id == body.id) continue;
        float3 at = body.position + body.velocity * time.dt;
        float3 push = Box3D.IncomingCapsulePush(world, row.entity, row.obstacle, row.box,
            at + Math.Rotate(body.rotation, character.offset), character.radius, character.height, filter);
        if (Math.LengthSq(push) < 0.00000001) continue;
        float length = Math.Length(push);
        float reach = length + 0.008;
        float fraction = Godot.Characters3D.Travel(physics, body, character, at, push * (reach / length), row.entity);
        float3 speed = push * Math.Min(1.0, fraction * reach / length) / time.dt;
        body.velocity += speed;
        character.realVelocity += speed; // @real
    }
}

void GodotRide3D(Box3D.Physics physics, mut Box3D.Body body, mut GodotCharacter3D character, World world, Time time)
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
    ride *= Godot.Characters3D.Travel(physics, body, character, at, ride, on);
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
    // The old platform pose can hide a wall. Only collect more hits if the closest is the support itself.
    float Travel(Box3D.Physics physics, Box3D.Body body, GodotCharacter3D c, float3 at, float3 ride, Entity on)
    {
        if (!CastCharacter(physics, body, c, at, ride, out var hit)) return 1.0;
        float skin = Math.Max(c.margin, c.shape == 0 ? 0.002 : 0.008);
        if (hit.entity != on) return Math.Max(0.0, hit.fraction - skin / Math.Length(ride));
        mut var filter = Box3D.QueryFilter { };
        if (c.meets != -1) filter = Box3D.QueryFilter { category = 0x4000000000000000, mask = c.meets };
        mut List<Box3D.RayHit> hits = [];
        if (c.shape == 1) physics.CastAll(Box3D.Sphere { radius = c.radius, offset = c.offset }, at, body.rotation, at + ride, out hits, body, false, filter);
        else if (c.shape == 2) physics.CastAll(Box3D.Capsule { radius = c.radius, height = c.height, offset = c.offset }, at, body.rotation, at + ride, out hits, body, false, filter);
        else physics.CastAll(Box3D.Box { size = c.size, offset = c.offset }, at, body.rotation, at + ride, out hits, body, false, filter);
        foreach (var other in hits)
        {
            if (other.entity == on) continue;
            return Math.Max(0.0, other.fraction - skin / Math.Length(ride));
        }
        return 1.0;
    }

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
        // Rounded shape casts target 5 mm inside the surface, with 1.25 mm tolerance.
        float gap = Math.Max(c.margin, 0.002);
        float skin = c.shape == 0 ? gap : Math.Max(gap, 0.008);
        float floor = Math.Cos(c.floorMaxAngle) - 0.0001;
        bool was = c.onFloor;
        bool sliding = c.onWall && Math.Dot(c.wallNormal, c.up) > 0.0;
        bool jumping = Math.Dot(c.velocity, c.up) > 0.0;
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
                if (!recovered && c.snap > 0.0 && Math.Dot(motion, c.up) <= 0.0)
                {
                    mut float3 rise = c.up * Math.Min(c.snap, 0.05);
                    mut bool found = CastCharacter(physics, body, c, at + rise, -rise, out mut var support);
                    if (i == 0 && c.shape == 2 && c.radius > 0.05 && found
                        && support.entity == hit.entity && support.part == hit.part && Math.LengthSq(support.normal) < 0.5)
                    {
                        rise = c.up * Math.Min(c.radius, 0.25);
                        found = CastCharacter(physics, body, c, at + rise, -rise, out support);
                    }
                    if (found
                        && support.entity == hit.entity && support.part == hit.part
                        && Math.LengthSq(support.normal) >= 0.5 && Math.Dot(support.normal, c.up) >= floor)
                    {
                        recovered = true;
                        at += rise * (1.0 - support.fraction) + c.up * gap;
                        continue;
                    }
                }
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
                float downDist = -Math.Dot(motion, c.up) * hit.fraction - skin;
                if (downDist > 0.0) at -= c.up * downDist;
                c.lastMotion = c.up * -Math.Max(downDist, 0.0); // @last
                c.slid.Add(GodotCollision3D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = c.up * -Math.Max(downDist, 0.0), remainder = motion * (1.0 - hit.fraction) }); // @slid
                float intoF = Math.Dot(c.velocity, c.up);
                if (intoF < 0.0) c.velocity -= c.up * intoF;
                break;
            }
            at += motion * hit.fraction + n * skin;
            mut float3 rest = motion * (1.0 - hit.fraction);
            c.lastMotion = motion * hit.fraction + n * skin; // @last
            c.slid.Add(GodotCollision3D { there = true, entity = hit.entity, point = hit.point, normal = n, travel = motion * hit.fraction + n * skin, remainder = rest }); // @slid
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
            float probe = was ? (c.snap + skin) : (skin * 2.0);
            float3 down = c.up * -probe;
            mut Box3D.RayHit under = default;
            mut bool met = CastCharacter(physics, body, c, at, down, out under);
            mut float distance = under.fraction * probe;
            // A turning seam can enter the cast tolerance. Confirm the same part from above.
            if ((was || sliding) && met && Math.LengthSq(under.normal) < 0.5 && c.snap > 0.0)
            {
                float lift = Math.Min(c.snap, 0.05);
                if (CastCharacter(physics, body, c, at + c.up * lift, down - c.up * lift, out var surface)
                    && surface.entity == under.entity && surface.part == under.part)
                {
                    under = surface;
                    distance = surface.fraction * (probe + lift) - lift;
                }
            }
            // A steep edge can mask the floor. Keep the rounded shape clear of the edge and probe again.
            if (was && met && c.snap > 0.0 && c.shape != 0)
            {
                float slope = Math.Dot(under.normal, c.up);
                if (slope > 0.0 && slope < floor && distance * slope < skin)
                {
                    float3 away = under.normal * (skin - distance * slope);
                    at += away * Travel(physics, body, c, at, away, under.entity);
                    met = CastCharacter(physics, body, c, at, down, out under);
                    distance = under.fraction * probe;
                }
            }
            if (met && Math.LengthSq(under.normal) >= 0.5 && Math.Dot(under.normal, c.up) >= floor)
            {
                float drop = distance - skin;
                if (drop > 0.0) at -= c.up * drop;
                else if (was && c.snap > 0.0 && drop < -0.00001)
                {
                    float3 rise = c.up * Math.Min(-drop, c.snap);
                    at += rise * Travel(physics, body, c, at, rise, under.entity);
                }
                c.onFloor = true;
                c.floorNormal = under.normal;
                c.floor = under.entity;
            }
            else if (sliding && met && c.shape != 0 && Math.LengthSq(under.normal) >= 0.5)
            {
                // A steep facet still needs clearance when a short fall ends inside the cast tolerance.
                float slope = Math.Dot(under.normal, c.up);
                float missing = skin - distance * slope;
                if (slope > 0.0 && missing > 0.0 && (distance < 0.0 || Math.Dot(at - body.position, under.normal) < 0.0))
                {
                    float3 away = under.normal * missing;
                    at += away * Travel(physics, body, c, at, away, under.entity);
                }
            }
        }
        // Sliding uphill changes this step's displacement, not the next step's jump speed.
        if (c.onFloor && !jumping && Math.Dot(c.velocity, c.up) > 0.0) c.velocity -= c.up * Math.Dot(c.velocity, c.up);
        body.velocity = (at - body.position) / dt;
        if (was && !c.onFloor)
        {
            // It jumps or walks off with the speed of what it stood on (Platform On Leave: Add Velocity)
            c.velocity += c.floorVelocity;
            float3 inherited = c.floorVelocity * dt;
            if (Math.LengthSq(inherited) >= 0.00000001)
                body.velocity += c.floorVelocity * Travel(physics, body, c, at, inherited, default);
            else body.velocity += c.floorVelocity;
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
	if _helpers_used.is_empty() and _extra_helpers.is_empty() and _body_tags.is_empty():
		return
	_emit("\n// What the scripts call of Godot's nodes, on another entity\nnamespace Godot\n{", "", 0)
	for tag in _body_tags:
		_emit("    component %s { }" % tag, "", 0)
	if _helpers_used.has("OwnerOf"):
		_emit("    PlayerID OwnerOf(World world, Entity e)\n    {\n        if (world.TryGet<Owner>(e, out var o)) return o.player;\n        return default;\n    }", "", 0)
	if _helpers_used.has("IsPhysicsBody"):
		_emit("    bool IsPhysicsBody(World world, Entity e)\n    {\n        return world.Has<%s.Body>(e) && !world.Has<Godot.Area>(e);\n    }" % box(), "", 0)
	if _helpers_used.has("TurnBack"):
		_emit("    quaternion TurnBack(World world, Entity e) // Its parents' rotation, undone\n    {\n        var above = world.ParentToWorld(e);\n        return Math.Inverse(quaternion.LookRotation(above.c2.xyz, above.c1.xyz));\n    }", "", 0)
	# A node's axes, `basis * v`: a body's are in the world, turned and not scaled; another's are under its parents'
	if _helpers_used.has("Above"):
		_emit("    float3 Above(World world, Entity e, float3 v) // Turned and scaled by its parents\n    {\n        var above = world.ParentToWorld(e);\n        return above.c0.xyz * v.x + above.c1.xyz * v.y + above.c2.xyz * v.z;\n    }", "", 0)
	if _helpers_used.has("Within"):
		_emit("    float3 Within(World world, Entity e, Transform t, float3 p) // Node3D.to_local: p by the node's own axes\n    {\n        var above = world.ParentToWorld(e);\n        float3 x = t.localRotation * float3(t.localScale.x, 0.0, 0.0);\n        float3 y = t.localRotation * float3(0.0, t.localScale.y, 0.0);\n        float3 z = t.localRotation * float3(0.0, 0.0, t.localScale.z);\n        float3 a = above.c0.xyz * x.x + above.c1.xyz * x.y + above.c2.xyz * x.z;\n        float3 b = above.c0.xyz * y.x + above.c1.xyz * y.y + above.c2.xyz * y.z;\n        float3 c = above.c0.xyz * z.x + above.c1.xyz * z.y + above.c2.xyz * z.z;\n        float3 o = t.localPosition;\n        float3 d = p - (above.c3.xyz + above.c0.xyz * o.x + above.c1.xyz * o.y + above.c2.xyz * o.z);\n        float3 bc = Math.Cross(b, c);\n        return float3(Math.Dot(d, bc), Math.Dot(d, Math.Cross(c, a)), Math.Dot(d, Math.Cross(a, b))) / Math.Dot(a, bc);\n    }", "", 0)
	var wheels := func(helper: String) -> String: return PurrLowerVehicle.placed(helper) if uses_vehicles else ""
	if _helpers_used.has("WithinOf"):
		_emit("    float3 WithinOf(World world, Entity e, float3 p)\n    {\n%s        if (world.TryGet<Transform>(e, out var t)) return Godot.Within(world, e, t, p);\n        return default;\n    }" % (("        if (world.TryGet<Box3D.Body>(e, out var b)) return Math.Inverse(b.rotation) * (p - b.position);\n" if physics else "") + wheels.call("WithinOf")), "", 0)
	var of_body := "        if (world.TryGet<Box3D.Body>(e, out var b)) return b.rotation * v;\n" if physics else ""
	if _helpers_used.has("BasisOf"):
		_emit("    float3 BasisOf(World world, Entity e, float3 v)\n    {\n%s        if (world.TryGet<Transform>(e, out var t)) return t.localRotation * (t.localScale * v);\n        return default;\n    }" % (of_body + wheels.call("BasisOf")), "", 0)
	if _helpers_used.has("GlobalBasisOf"):
		_emit("    float3 GlobalBasisOf(World world, Entity e, float3 v)\n    {\n%s        if (!world.Has<Transform>(e)) return default;\n        var at = world.LocalToWorld(e);\n        return at.c0.xyz * v.x + at.c1.xyz * v.y + at.c2.xyz * v.z;\n    }" % (of_body + wheels.call("GlobalBasisOf")), "", 0)
	if _helpers_used.has("GlobalRotationOf"):
		_emit("    quaternion GlobalRotationOf(World world, Entity e)\n    {\n%s        if (!world.Has<Transform>(e)) return quaternion.identity;\n        var at = world.LocalToWorld(e);\n        return quaternion.LookRotation(at.c2.xyz, at.c1.xyz);\n    }" % (of_body.replace("b.rotation * v", "b.rotation") + wheels.call("GlobalRotationOf")), "", 0)
	# Another 2D node's place and angle: a body's is its body's (in the world, under nothing), any other's its
	# Transform's, the world's through LocalToWorld (zero once it's gone)
	var body_2d := "        if (world.TryGet<Box2D.Body>(e, out var b)) return b.%s;\n" if flat else ""
	var reads_2d := {"PositionOf2D": ["float2", "position", "if (world.Has<Transform>(e)) return world.LocalToWorld(e).c3.xy;", "default"],
		"LocalPositionOf2D": ["float2", "position", "if (world.TryGet<Transform>(e, out var t)) return t.localPosition.xy;", "default"],
		"AngleOf2D": ["float", "angle", "if (world.TryGet<Transform>(e, out var t)) return Math.Atan2(2.0 * (t.localRotation.value.w * t.localRotation.value.z + t.localRotation.value.x * t.localRotation.value.y), 1.0 - 2.0 * (t.localRotation.value.y * t.localRotation.value.y + t.localRotation.value.z * t.localRotation.value.z));", "0.0"],
		"GlobalAngleOf2D": ["float", "angle", "if (world.Has<Transform>(e)) { var at = world.LocalToWorld(e); return Math.Atan2(at.c0.y, at.c0.x); }", "0.0"]}
	for name in reads_2d:
		if _helpers_used.has(name):
			var r: Array = reads_2d[name]
			_emit("    %s %s(World world, Entity e)\n    {\n%s        %s\n        return %s;\n    }" % [r[0], name, body_2d % r[1] if flat else "", r[2], r[3]], "", 0)
	var set_body_2d := "        if (world.Has<Box2D.Body>(e))\n        {\n            world.Edit<Box2D.Body>(e, b) { b.%s = v; }\n            return;\n        }\n" if flat else ""
	var sets_2d := {"SetPositionOf2D": ["float2", "position", "", "t.position = float3(v.x, v.y, t.position.z);"],
		"SetLocalPositionOf2D": ["float2", "position", "", "t.localPosition = float3(v.x, v.y, t.localPosition.z);"],
		"SetAngleOf2D": ["float", "angle", "", "t.localRotation = quaternion.AxisAngle(float3(0.0, 0.0, 1.0), v);"],
		"SetGlobalAngleOf2D": ["float", "angle", "        quaternion back = Godot.TurnBack(world, e);\n", "t.localRotation = back * quaternion.AxisAngle(float3(0.0, 0.0, 1.0), v);"]}
	for name in sets_2d:
		if _helpers_used.has(name):
			var w: Array = sets_2d[name]
			_emit("    void %s(mut World world, Entity e, %s v)\n    {\n%s%s        world.Edit<Transform>(e, t) { %s }\n    }" % [
				name, w[0], set_body_2d % w[1] if flat else "", w[2], w[3]], "", 0)
	# Another node's place: a body's is its body's (in the world), any other's its Transform's, the world's through
	# LocalToWorld (its parents' too)
	var places := {"PositionOf": ["float3", "position", "if (world.Has<Transform>(e)) return world.LocalToWorld(e).c3.xyz;"],
		"LocalPositionOf": ["float3", "position", "if (world.TryGet<Transform>(e, out var t)) return t.localPosition;"],
		"RotationOf": ["quaternion", "rotation", "if (world.TryGet<Transform>(e, out var t)) return t.localRotation;"]}
	for name in places:
		if _helpers_used.has(name):
			var p: Array = places[name]
			var body: String = (("        if (world.TryGet<Box3D.Body>(e, out var b)) return b.%s;\n" % p[1]) if physics else "") + wheels.call(name)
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


# ---------------------------------------------------------------------------
# The player's camera and screen (notes/godot/screen.md): what simulated code asks of them is worked out on the
# player's machine each frame by the runner's sampler, kept in the local singleton GodotScreen and sent as a field of
# the player's input, GodotInput, which the code reads (`playerInput.screen0`): the owner's for an owned node, the
# host's for one nobody owns, as the devices are. Unity's `Camera.main` (notes/csharp/screen.md), in Godot's words.

const SCREEN_INPUT := "GodotInput"
const SCREEN_SINGLETON := "GodotScreen"
const _SCREEN_PURR := {"Vector3": "float3", "Vector2": "float2", "float": "float", "int": "int", "bool": "bool"}


## The field of the input that `gd` (the sampler's GDScript, `viewport`, `mouse`, `camera_3d` and `camera_2d` named) is:
## one a text, the first place it's written giving its comment
func screen_field(gd: String, type: String, written: String, file: String, line: int) -> String:
	for f in screen_fields:
		if f.gd == gd:
			return f.name
	var name := "screen%d" % screen_fields.size()
	screen_fields.append({"name": name, "type": type, "gd": gd, "written": written, "file": file, "line": line})
	return name


func _screen_types() -> void:
	var own: bool = _input.get("taken", false)
	if own:
		var given := _input_fields()
		if screen_fields.is_empty():
			_emit("\ninput %s\n{" % _input.name, _input.file, _input.line)
			for f in given:
				_emit(f.text, _input.file, f.line)
			_emit("}", _input.file, _input.line)
			return
	elif screen_fields.is_empty():
		if camera_read:   # the input the code reads the camera of, which every input carries (purrCamera)
			_emit("\n// The player's input, made for the camera every input carries (notes/player-camera.md).\ninput %s\n{\n}" % SCREEN_INPUT, "", 0)
		return
	var fields := PackedStringArray()
	if own:
		for f in _input_fields():
			fields.append(f.text)
	var copies := PackedStringArray()
	var kept := PackedStringArray()
	for f in screen_fields:
		var purr: String = _SCREEN_PURR[f.type]
		fields.append("    [Absolute] %s %s;" % [purr, f.name])
		copies.append("        %s = screen.%s;" % [f.name, f.name])
		kept.append("    // %s (%s line %d)\n    %s %s;" % [f.written, f.file.get_file(), f.line, purr, f.name])
	_emit("\n// The player's input, %s what the code asks of the camera and the screen: each where it is, so a guess keeps it.\ninput %s\n{\n%s\n\n    Sample(%s screen)\n    {\n%s\n    }\n}" % [
		"the game's own with" if own else "made for", _input_type(), "\n".join(fields), SCREEN_SINGLETON, "\n".join(copies)], _input.file if own else "", _input.line if own else 0)
	_emit("\n// What the simulation's code asks of the player's camera and screen, worked out on the player's machine each frame\n// (the runner's sampler, godot.json's `screen`) and sent as the player's input: the owner's for a node a player owns,\n// the host's for one nobody owns.\nlocal singleton %s\n{\n%s\n}" % [SCREEN_SINGLETON, "\n".join(kept)], "", 0)


# ---------------------------------------------------------------------------
# The player's input a plain script sets (`extends SimulatedInput`, `Purr.set_input`; notes/csharp/set-input.md)

func is_input(t: String) -> bool:
	return t != "" and t == _input.get("name", "")


# The Purr type of the input a function of the match reads: the game's own, or the one made for the camera's fields
func _input_type() -> String:
	return _input.name if _input.get("taken", false) else SCREEN_INPUT


func _declare_input(c: Dictionary) -> void:
	if not _input.is_empty() and _input.file != c.file:
		_error(c.line, 1, "PGD0117", "%s and %s (%s) both extend SimulatedInput, and a game has one input: what a player does in a tick. Move the fields into one of them." % [c.name, _input.name, _input.file.get_file()])
		return
	if c.name in RESERVED_TYPES or c.name in RESERVED_WORDS or c.name.begins_with("purr_"):
		_error(c.line, 1, "PGD0102", "`%s` is reserved for a simulation type. Rename the class, for example to `Game%s`." % [c.name, c.name])
	for b in c.bindings + c.commands + c.view_calls + c.misplaced_bindings:
		_error(b.line, b.col, "PGD0117", "%s is the player's input, which nothing is bound on. Bind it in the node's script, whose function takes the input as a parameter." % c.name)
	for s in c.signals:
		_error(s.line, s.col, "PGD0117", "%s is the player's input, which sends no signals. Declare `%s` on a simulated node and emit it in the tick that reads the input." % [c.name, s.name])
	var consts := {}
	for k in c.consts:
		consts[k.name] = k
	_input = {"name": c.name, "file": c.file, "line": c.line, "fields": {}, "funcs": c.funcs, "consts": consts, "const_list": c.consts,
		"enums_list": c.enums, "taken": false, "called": {}}
	_input.enums = _register_enums(c)
	for f in c.fields:
		if f.name.begins_with("_"):
			continue
		if f.type == "" and f.value != null:
			var quiet := errors.size()
			var ctx := _ctx_of({}, "const")
			ctx.const_class = c.name
			var t: String = ctx.expr(f.value)[1]
			errors.resize(quiet)
			if TYPES.has(t):
				f.type = t
			elif t.begins_with("Enum:"):
				f.type = t.substr(5)
		_input.fields[f.name] = f
	# What a late player's guessed input does with a field, said in `_init` (notes/language/input-prediction.md)
	for fn in c.funcs:
		for m in guess_marks(fn.get("view_tokens", fn.get("guess_tokens", []))):
			_guess_mark(c, fn, m)


# `Simulated.absolute(at)` and `Simulated.dont_extrapolate(jump)` in a function's tokens: {mark, name (the field it names,
# "" for anything but a plain name), line, col}
const GUESS_MARKS := {"absolute": "Absolute", "dont_extrapolate": "DontExtrapolate"}
const OLD_GUESS_MARK := "dont_predict" # dont_extrapolate's old name, refused with the new one


static func guess_marks(tokens: Array) -> Array:
	var out := []
	for i in range(tokens.size() - 2):
		var t: Dictionary = tokens[i]
		if t.k != "ident" or t.text != "Simulated" or tokens[i + 1].text != "." or tokens[i + 2].k != "ident" or not (GUESS_MARKS.has(tokens[i + 2].text) or tokens[i + 2].text == OLD_GUESS_MARK):
			continue
		var name := ""
		if i + 5 < tokens.size() and tokens[i + 3].text == "(" and tokens[i + 4].k == "ident" and tokens[i + 5].text == ")":
			name = tokens[i + 4].text
		out.append({"mark": tokens[i + 2].text, "name": name, "line": t.line, "col": t.col})
	return out


func _guess_mark(c: Dictionary, fn: Dictionary, m: Dictionary) -> void:
	if m.mark == OLD_GUESS_MARK:
		_renamed_guess_mark(m)
		return
	var call := "Simulated.%s" % m.mark
	if fn.name != "_init":
		_error(m.line, m.col, "PGD0117", "Say `%s(field)` in %s's `func _init() -> void:`, which is where it's read, not in `%s`." % [call, c.name, fn.name])
		return
	if m.name == "":
		_error(m.line, m.col, "PGD0117", "`%s` takes one of %s's fields by its name: `%s(%s)`." % [call, c.name, call, _input.fields.keys()[0] if not _input.fields.is_empty() else "yaw"])
		return
	if m.name.begins_with("_"):
		_error(m.line, m.col, "PGD0117", "`%s` stays on this machine, so no other machine guesses it. Remove `%s(%s)`." % [m.name, call, m.name])
		return
	if not _input.fields.has(m.name):
		_error(m.line, m.col, "PGD0117", "%s has no field `%s`. Name one of its fields: %s." % [c.name, m.name, ", ".join(_input.fields.keys().map(func(k): return "`%s`" % k))])
		return
	var f: Dictionary = _input.fields[m.name]
	if f.has("guess"):
		if f.guess == GUESS_MARKS[m.mark]:
			_error(m.line, m.col, "PGD0117", "`%s` already has `%s` on line %d. Remove this one." % [m.name, call, f.guess_line])
		else:
			_error(m.line, m.col, "PGD0117", "`%s` can't be both `Simulated.absolute` and `Simulated.dont_extrapolate`: a guess keeps an absolute field and sets a dont_extrapolate one back to its default. Keep one." % m.name)
		return
	f.guess = GUESS_MARKS[m.mark]
	f.guess_line = m.line


func _renamed_guess_mark(m: Dictionary) -> void:
	_error(m.line, m.col, "PGD0117", "`Simulated.dont_predict` is now `Simulated.dont_extrapolate`. Rename it here.")


# `Simulated.absolute` or `dont_extrapolate` anywhere but the input's `_init`, which would do nothing there
func _misplaced_guess_marks(tokens: Array) -> void:
	for m in guess_marks(tokens):
		if m.mark == OLD_GUESS_MARK:
			_renamed_guess_mark(m)
			continue
		_error(m.line, m.col, "PGD0117", "`Simulated.%s(field)` says what a late player's guessed input does with one of its fields, and goes in the `func _init() -> void:` of the script that extends SimulatedInput%s." % [
			m.mark, "" if _input.is_empty() else " (%s)" % _input.file.get_file()])


# Whether a function of the match takes the input: one nothing reads isn't sent
func _input_taken(scripts: Array) -> void:
	if _input.is_empty():
		return
	for c in scripts:
		for f in c.funcs:
			if f.read and f.params.any(func(p): return is_input(p.type)):
				_input.taken = true
	for f in _input.fields.values():
		_file = _input.file
		check_name(f)
		var kind := _purr_type(f.type, _input.name)
		if f.type == "":
			_error(f.line, f.col, "PGD0003", "Give `%s` a type or infer it with `var %s := value`." % [f.name, f.name])
		elif kind == "" or kind == "string" or kind == "Audience" or kind.contains("<") or kind.contains("."):
			_error(f.line, f.col, "PGD0117", "`%s` can't be `%s`: every tick's input is sent, so it holds only numbers, bools, vectors, a Quaternion, a Color, enums and nodes of the match. Send anything longer with `Simulated.send_command`." % [f.name, f.type])
	_file = ""


func _input_fields() -> Array:
	var out := []
	_file = _input.file
	for f in _input.fields.values():
		var line := "    %s%s %s" % ["[%s] " % f.guess if f.has("guess") else "", _purr_type(f.type, _input.name), f.name]
		if f.value != null and f.value.k != "null":
			var v := _expr_const(f.value, f.type, _input.name)
			if v != "":
				line += " = " + v
		out.append({"text": line + ";", "line": f.line})
	_file = ""
	return out


# `f` without its input, which the match hands it by its type wherever it is written; what's left is what its signal has
func _without_input(f: Dictionary) -> Dictionary:
	if _input.is_empty() or f.is_empty() or not f.params.any(func(p): return is_input(p.type)):
		return f
	var out := f.duplicate()
	out.params = f.params.filter(func(p): return not is_input(p.type))
	out.inputs = f.params.filter(func(p): return is_input(p.type))
	return out


func _name_input(ctx: RefCounted, f: Dictionary) -> void:
	for p in f.get("inputs", []):
		check_name(p)
		ctx.locals[p.name] = "Input:" + p.type
		ctx.renamed[p.name] = "playerInput"


# A helper's parameter's Purr type: the input is one only here, handed on by the function the match calls
func _param_type(t: String, cls: String) -> String:
	if is_input(t):
		return t
	return _purr_type(t, cls) if t != "" else ""


# Whether a function that waits takes the input: said
func _asks_input(f: Dictionary) -> bool:
	for p in f.params:
		if is_input(p.type):
			_error(p.line, p.col, "PGD0117", "`%s` waits (`await`), and the input is a tick's, so it can't be kept until later. Take the values it needs instead, e.g. `yaw: float`." % f.name)
			return true
	return false


# The input's own functions simulated code calls (`input.wish()`), each a function of its fields, and its constants
func _input_functions() -> void:
	if _input.is_empty():
		return
	_file = _input.file
	_cur_class = _input.name
	if not _input.const_list.is_empty():
		_emit("", _input.file, _input.line)
		_consts({"name": _input.name, "file": _input.file, "consts": _input.const_list})
	var written := {}
	while written.size() < _input.called.size():
		for name in _input.called.keys():
			if not written.has(name):
				written[name] = true
				_input_function(_find_func_any(_input.name, name))
	_cur_class = ""
	_file = ""


func _input_function(f: Dictionary) -> void:
	var ctx := _ctx_of({}, "helper")
	ctx.fname = f.name
	ctx.fclass = _input.name
	ctx.scope_class = _input.name
	ctx.const_class = _input.name
	ctx.input_self = "playerInput"
	ctx.assigned = _assigned(f.body)
	ctx.ret_type = ret_ctx_type(_input.name, f.name, f.ret)
	var params := ["%s playerInput" % _input.name]
	var pre := []
	for pi in f.params.size():
		var p: Dictionary = f.params[pi]
		check_name(p)
		var t := _param_type(param_gd_type(_input.name, f.name, pi, p.type), _input.name)
		if t == "":
			_type_error(p.line, p.col, "PGD0056", "`%s` parameter `%s`" % [f.name, p.name], p.type, "%s: float" % p.name)
			return
		ctx.locals[p.name] = param_ctx_type(_input.name, f.name, pi, p.type)
		params.append(_param_text(_input.name, f, pi, t, pre))
	ctx.run(f.body)
	if ctx.awaits or ctx.needs.key() != _needs_new().key():
		_error(f.line, 1, "PGD0117", "Simulated code calls `%s.%s`, so it may read only the input's own fields and what it is passed. Pass what else it needs as a parameter." % [_input.name, f.name])
		return
	var ret := "void"
	if f.ret != "" and f.ret != "void":
		ret = _purr_type(f.ret, _input.name)
		if ret == "":
			_error(f.line, 1, "PGD0057", "`%s` can't return %s. Return a type the match supports, such as `float` or `Vector3`." % [f.name, f.ret])
			return
	_emit_body(ctx, f, _input.file, "\n%s %s_%s(%s)" % [ret, _input.name, f.name, ", ".join(params)], pre)


## The runner's sampler of what the code asks of the camera and the screen, a GDScript compiled where the game runs:
## `sample(viewport, mouse, into)` fills `into` (as many numbers as `numbers`) and says 1 where a field asks the 3D
## camera and the viewport has none current, 2 the same of the 2D camera, 0 otherwise. {} where the code asks nothing
func screen_sampler() -> Dictionary:
	if screen_fields.is_empty():
		return {}
	var at := 0
	var asks_3d := false
	var asks_2d := false
	for f in screen_fields:
		asks_3d = asks_3d or f.gd.contains("camera_3d")
		asks_2d = asks_2d or f.gd.contains("camera_2d")
	var src := PackedStringArray(["extends Object", "", "", "static func sample(viewport: Viewport, mouse: Vector2, into: PackedFloat32Array) -> int:"])
	if asks_3d:
		src.append("\tvar camera_3d := viewport.get_camera_3d()")
		src.append("\tif camera_3d == null:\n\t\tinto.fill(0.0)\n\t\treturn 1")
	if asks_2d:
		src.append("\tvar camera_2d := viewport.get_camera_2d()")
		src.append("\tif camera_2d == null:\n\t\tinto.fill(0.0)\n\t\treturn 2")
	for f in screen_fields:
		src.append("\t# %s (%s line %d)" % [f.written, f.file.get_file(), f.line])
		src.append("\tvar %s = %s" % [f.name, f.gd])
		match f.type:
			"Vector3":
				src.append("\tinto[%d] = %s.x\n\tinto[%d] = %s.y\n\tinto[%d] = %s.z" % [at, f.name, at + 1, f.name, at + 2, f.name])
				at += 3
			"Vector2":
				src.append("\tinto[%d] = %s.x\n\tinto[%d] = %s.y" % [at, f.name, at + 1, f.name])
				at += 2
			"bool":
				src.append("\tinto[%d] = 1.0 if %s else 0.0" % [at, f.name])
				at += 1
			_:
				src.append("\tinto[%d] = float(%s)" % [at, f.name])
				at += 1
	src.append("\treturn 0")
	return {"singleton": SCREEN_SINGLETON, "numbers": at, "source": "\n".join(src) + "\n"}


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
		"funcs": c.funcs, "bindings": [], "bound_sim": {}, "called_helpers": {}, "view_calls": {}}
	for k in c.consts:
		if k.type == "" and k.value != null:
			var quiet := errors.size()
			var ctx := _ctx_of({}, "const")
			ctx.const_class = c.name
			var t: String = ctx.expr(k.value)[1]
			errors.resize(quiet)
			if TYPES.has(t):
				k.type = t
			elif t.begins_with("Array["):
				k.type = t.replace("Enum:", "")


func _system_class(c: Dictionary) -> void:
	var sys: Dictionary = _systems[c.name]
	if not c.consts.is_empty():
		_emit("", c.file, c.line)
		_consts(c)
	for b in sys.bindings:
		var f := _find_func_any(c.name, b.fn)
		if f.is_empty() or not f.read or not f.get("static", false) or f.get("rpc", false):
			continue
		f = _without_input(f)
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
	# Its workers, which this machine's code starts: a system's function that isn't called isn't written otherwise
	for wf in c.funcs:
		if wf.read and wf.get("static", false) and not wf.get("rpc", false) and not sys.bound_sim.has(wf.name) and is_worker(wf, c.name):
			_worker(c.name, _system_ctx(sys, wf), wf, sys.file)


func _bind_system_params(ctx: RefCounted, sys: Dictionary, f: Dictionary, start_idx: int) -> bool:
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


func _system_params(ctx: RefCounted, filter_cls := "", rows = null) -> Array:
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
	var n: RefCounted = ctx.needs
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
		for sp: Dictionary in ctx.sys_params.values():
			if sp.cls != "":
				note_place(sp.cls, ctx.firsts.get("xf", {}), ctx.info.get("file", _classes[sp.cls].file))
				_place_asked[sp.cls] = true
	if n.character > 0:
		parts.append(("mut " if n.character == 2 else "") + "GodotCharacter2D character")
	if n.character3d > 0:
		parts.append(("mut " if n.character3d == 2 else "") + "GodotCharacter3D character")
	if n.vehicle > 0:
		parts.append(("mut " if n.vehicle == 2 else "") + "Vehicles.Vehicle vehicle")
	elif ctx.sys_param_order.any(func(pid: String) -> bool: return ctx.sys_params[pid].kind == "body" and ctx.sys_params[pid].base == PurrLowerVehicle.BASE):
		parts.append("with Vehicles.Vehicle")   # `car: SimulatedVehicleBody3D` takes the cars alone
		uses_vehicles = true
	if n.time:
		out.append("Time time")
	if n.match_time > 0:
		out.append("%sGodot.MatchTime matchTime" % ("mut " if n.match_time == 2 else ""))
	if n.devices:
		out.append("Devices devices")
	if n.screen or n.input:
		out.append("%s playerInput" % _input_type())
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
	var ctx := _ctx_of({}, "system")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	_name_input(ctx, f)
	if not _bind_system_params(ctx, sys, f, 0):
		return
	ctx.run(f.body)
	var sys_anim_mode: int = ctx.needs.animator
	for pid in ctx.sys_param_order:
		if ctx.sys_params[pid].kind == "animator":
			sys_anim_mode = maxi(sys_anim_mode, ctx.sys_params[pid].mode)
	var attrs := _order_attrs(sys, binding, ctx.needs.match_time > 0, sys_anim_mode, _needs_physics_step(ctx))
	_emit_body(ctx, f, sys.file, "\n%ssystem %s(%s)" % [attrs, binding.sys_name, ", ".join(_system_params(ctx))], [])


func _system_handler(sys: Dictionary, f: Dictionary, event: String, var_name: String, fields: Array, event_types: Array, binding: Dictionary) -> void:
	if f.params.size() < fields.size():
		_error(f.line, 1, "PGD0053", "`%s` must start with %d parameter%s for its event (%s), then any component parameters." % [f.name, fields.size(), "" if fields.size() == 1 else "s", ", ".join(fields)])
		return
	var ctx := _ctx_of({}, "event")
	ctx.fixed_side = event in ["Box3D.Touched", "Box3D.Parted", "Box3D.JointBroke", "Box2D.Touched", "Box2D.Parted"]
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	var declared := {}
	ctx.assigned = _assigned(f.body, declared)
	for p in f.params.slice(fields.size()):
		declared[p.name] = true
	var_name = _event_name(var_name, declared)
	var filter_cls: String = binding.get("filter_cls", "")
	if filter_cls != "" and _classes.has(filter_cls) and BASES[_classes[filter_cls].base] != "":
		ctx.sys_body_base = _classes[filter_cls].base
	for i in fields.size():
		var p: Dictionary = f.params[i]
		var t: String = event_types[i]
		if not (event.begins_with("Box3D.") or event.begins_with("Box2D.")) and p.type != "":
			var pt := _ctx_type(p.type)
			if pt != "" and not has_player_type(t):
				t = pt
		ctx.locals[p.name] = t
		ctx.renamed[p.name] = "%s.%s" % [var_name, fields[i]]
	_name_input(ctx, f)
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
	if (per_row or binding.kind in ["global_event", "world_signal"]) and ctx.needs.input and _refuse_per_node(sys, ctx, f, _heard_by(event)):
		return
	var sys_anim_mode: int = ctx.needs.animator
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
func _system_global(ctx: RefCounted, sys: Dictionary, f: Dictionary, binding: Dictionary, attrs: String, head: String, event: String, var_name: String) -> void:
	var parts := []
	var shared := _system_params(ctx, "", parts)
	var taken := []
	var args := []
	if binding.kind == "changed":
		for i in binding.count:
			taken.append(purr_of_ctx(binding.field_type) + " " + f.params[i].name)
			args.append(var_name + (".old" if i == 0 and binding.count == 2 else ".value"))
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


# A context for a SimulatedSystem's static function that isn't bound: its parameters are its locals
func _system_ctx(sys: Dictionary, f: Dictionary) -> RefCounted:
	var ctx := _ctx_of({}, "helper")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	for p in f.params:
		var t := _ctx_type(p.type)
		ctx.locals[p.name] = t if t != "" else p.type
		if p.type != "":
			ctx.local_raw_types[p.name] = p.type
	return ctx


func _system_static_helper(sys: Dictionary, f: Dictionary) -> void:
	var ctx := _ctx_of({}, "helper")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.scope_class = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	ctx.ret_type = ret_ctx_type(sys.name, f.name, f.ret)
	var params := []
	var pre := []
	for pi in f.params.size():
		var p: Dictionary = f.params[pi]
		var ptype := param_gd_type(sys.name, f.name, pi, p.type)
		var t := _param_type(ptype, sys.name)
		if t == "":
			_type_error(p.get("line", f.line), p.get("col", 1), "PGD0056", "`%s` parameter `%s`" % [f.name, p.name], ptype, "%s: float" % p.name)
			return
		ctx.locals[p.name] = param_ctx_type(sys.name, f.name, pi, p.type)
		ctx.local_keys[p.name] = "param:%s.%s.%d" % [sys.name, f.name, pi]
		if p.type != "":
			ctx.local_raw_types[p.name] = p.type
		params.append(_param_text(sys.name, f, pi, t, pre))
	ctx.run(f.body)
	var ret := "void"
	var rtype := ret_gd_type(sys.name, f.name, f.ret)
	if rtype != "" and rtype != "void":
		ret = _purr_type(rtype, sys.name)
		if ret == "":
			_error(f.line, 1, "PGD0057", "`%s` can't return %s. Return a type the match supports, such as `float` or `Vector3`." % [f.name, rtype])
			return
	_emit_body(ctx, f, sys.file, "\n%s %s_%s(%s)" % [ret, sys.name, f.name, ", ".join(params)], pre)


# ---------------------------------------------------------------------------
# Workers: a function `await Simulated.worker(fn, ...)` or `Simulated.start_worker(fn, ...)` starts on a worker thread
# of this machine (notes/godot/workers.md)

## Whether `f`, a function `cls` has (its own, or an ancestor's copied for it), is a worker
func is_worker(f: Dictionary, cls: String) -> bool:
	return not _workers.is_empty() and _workers.has("%s.%s" % [f.get("cls", cls), f.name])


## The call that starts the worker `f` of `cls`, as the project writes it (`worker`, `start_worker`): what is said of
## the worker names that call
func worker_call(f: Dictionary, cls: String) -> String:
	return _workers.get("%s.%s" % [f.get("cls", cls), f.name], "worker")


## Whether a worker takes or returns a GDScript type: a value (a number, a bool, a String, a vector, a Quaternion, a
## Color, an enum), a packed array, or an Array or a Dictionary of values. A node, a scene or a mesh is the match's,
## and a worker has only what it is passed.
func is_worker_type(t: String, ctx_cls := "") -> bool:
	if TYPES.has(t) or PACKED_ARRAYS.has(t):
		return true
	if t == "" or shared_types.has(t):
		return false
	var g := parse_generic(t)
	if g.size() == 2 and g[0] == "Array":
		return TYPES.has(g[1])
	if g.size() == 3 and g[0] == "Dictionary":
		return g[1] in ["int", "String", "Vector2i", "Vector3i"] and TYPES.has(g[2])
	return g.is_empty() and resolve_enum(t, ctx_cls) != ""


# The workers: each function a `Simulated.worker(fn, ...)` or a `Simulated.start_worker(fn, ...)` names first, anywhere
# in the project. It is this machine's code that starts one (`_process`, a local handler, a plain script), which the
# lowering doesn't read: every script's text is searched for the calls. `Simulated.worker_priority(fn, ...)` names its
# function the same way, and starts nothing.
func _find_workers(scripts: Array, ordered: Array, system_scripts: Array) -> void:
	var of_file := {}   # a simulated script's path: its class
	for c in ordered + system_scripts:
		of_file[c.file] = c.name
	var unrun := {}     # a SimulatedSystem's path: the lines of its `static func _ready()`, which nothing runs
	for c in system_scripts:
		unrun[c.file] = c.get("ready_lines", [])
	var levelled := []  # each function a `Simulated.worker_priority` names: {file, line, col, owner, fn}
	for s in scripts + plain_scripts:
		for ref in PurrGDParser.worker_refs(s.text):
			_file = s.path
			var kind: String = ref.kind
			var levels := kind == "worker_priority"
			var ready: Array = unrun.get(s.path, [])
			if levels and ready.size() == 2 and ref.line >= ready[0] and ref.line <= ready[1]:
				_error(ref.line, ref.col, "PGD0110", "`Simulated.worker_priority(%s, ...)` is never run here: the build reads a SimulatedSystem's `static func _ready()` for its bindings, and nothing calls it. Set the priority in this machine's code that starts the worker (a `static func _process`, a local handler), or in a node's `_ready` as `Simulated.worker_priority(%s.%s, ...)`." % [ref.text, of_file.get(s.path, ""), ref.text])
				continue
			var cant := "`Simulated.%s` can't %s `%s`" % [kind, "set the priority of" if levels else "start", ref.text]
			var how := "Name a function of a simulated script: `Simulated.%s(build, ...)` in the script that has `build`, or `Simulated.%s(Terrain.build, ...)` for a `static func` of another script." % [kind, kind]
			var names: PackedStringArray = ref.names
			var cls := ""
			var fn := ""
			var own := names.size() == 1 or (names.size() == 2 and names[0] == "self")
			if own:
				cls = of_file.get(s.path, "")
				fn = names[names.size() - 1]
			elif names.size() == 2 and (_classes.has(names[0]) or _systems.has(names[0])):
				cls = names[0]
				fn = names[1]
			if fn == "" and names.size() >= 2:
				_error(ref.line, ref.col, "PGD0110", "%s: the build has to know which script's `%s` it is, and `%s` isn't a simulated script's class. %s" % [cant, names[names.size() - 1], ".".join(names.slice(0, names.size() - 1)), how])
				continue
			if fn == "":
				_error(ref.line, ref.col, "PGD0110", "%s: the build has to know which function it is, and this isn't a function's name. %s" % [cant, how])
				continue
			if cls == "":
				_error(ref.line, ref.col, "PGD0110", "%s: this script isn't a simulated one, so `%s` isn't a function the game has. %s" % [cant, fn, how])
				continue
			var f := _find_func_any(cls, fn)
			if f.is_empty():
				_error(ref.line, ref.col, "PGD0110", "%s: %s has no function `%s`. %s" % [cant, cls, fn, how])
				continue
			if not own and not f.get("static", false):
				_error(ref.line, ref.col, "PGD0110", "%s by its class's name, because `%s` isn't `static`. Write `static func %s(...)`, or %s it in %s's own script as `Simulated.%s(%s, ...)`." % [cant, fn, fn, "set" if levels else "start", cls, kind, fn])
				continue
			if levels:
				levelled.append({"file": s.path, "line": ref.line, "col": ref.col, "owner": f.get("cls", cls), "fn": fn})
			else:
				_want_worker(f.get("cls", cls), f, kind)
	# A priority is a worker's. Every start is in a script's text, so one of a function nothing starts is a mistake
	for l in levelled:
		var owner: String = l.owner
		var started := _workers.has("%s.%s" % [owner, l.fn])
		if not started and _classes.has(owner):
			# ...unless a class below writes the function again and starts its own: a node of that class runs the line too
			for other in _classes:
				if _classes[other].chain.has(owner) and _workers.has("%s.%s" % [other, l.fn]):
					started = true
					break
		if not started:
			_file = l.file
			_error(l.line, l.col, "PGD0110", "`Simulated.worker_priority(%s, ...)` sets the priority of a worker, and nothing starts `%s`: no `Simulated.worker(%s, ...)` or `Simulated.start_worker(%s, ...)` in the project names it. Start it in this machine's code (`_process`, a local handler, a plain script), or remove this line." % [l.fn, l.fn, l.fn, l.fn])
	_file = ""


# `f`, which `owner` writes, is a worker that `Simulated.<starter>` starts, and so is each class's below that writes it
# again: a node of that class starts its own. What can't be one for how it is named or bound is said at the function.
func _want_worker(owner: String, f: Dictionary, starter: String) -> void:
	var key := "%s.%s" % [owner, f.name]
	if _workers.has(key):
		if (_workers[key] == "native") != (starter == "native"):
			_error(f.line, 1, "PGD0109", "Use %s as either a native function or a worker. Give each a separate entry." % key)
		return
	_workers[key] = starter
	var info: Dictionary = _classes[owner] if _classes.has(owner) else _systems[owner]
	var named := _file
	_file = info.file
	if f.name.begins_with("_"):
		_error(f.line, 1, "PGD0109", "`Simulated.%s(%s, ...)` starts `%s` as a worker, and the build reads only the functions of a script whose names don't start with `_`. Rename it `%s`." % [starter, f.name, f.name, f.name.lstrip("_")])
	elif f.get("rpc", false) or info.bound_sim.has(f.name) or info.get("bound_local", {}).has(f.name) or info.get("cmd_names", {}).has(f.name):
		_error(f.line, 1, "PGD0109", "`Simulated.%s(%s, ...)` starts `%s` as a worker, and `_ready` binds it too (`Simulated.on`, `Simulated.command`, `Simulated.local`): a function is one or the other. Move what both need to a helper, and call that from both." % [starter, f.name, f.name])
	_file = named
	if not _classes.has(owner):
		return
	for other in _classes:
		if other == owner or not _classes[other].chain.has(owner):
			continue
		for g in _classes[other].funcs:
			if g.name == f.name:
				_want_worker(other, g, starter)


# A synchronous call borrows packed arrays for the duration of this function.
func _native_entry(owner: String, ctx: RefCounted, f: Dictionary, file: String) -> void:
	if not f.get("static", false) or f.params.size() > WORKER_VALUES or f.ret not in ["void", "float", "int", "bool"]:
		_error(f.line, 1, "PGD0109", "Simulated.native needs a static func with up to eight arguments returning void, float, int or bool. Add an explicit return type.")
		return
	var params := PackedStringArray()
	for p in f.params:
		var buffer: bool = p.type in ["PackedFloat32Array", "PackedInt32Array"]
		if p.get("default", false) or (not buffer and p.type not in ["float", "int", "bool"]):
			_error(f.line, 1, "PGD0109", "Pass a required float, int, bool, PackedFloat32Array or PackedInt32Array to Simulated.native.")
			return
		params.append("%s%s %s" % ["mut " if buffer else "", _purr_type(p.type, owner), p.name])
	ctx.worker = true
	ctx.worker_call = "native"
	ctx.run(f.body)
	_emit_body(ctx, f, file, "\n[Native]\n%s %s_%s(%s)" % [f.ret, owner, f.name, ", ".join(params)], [])


# A worker written: `[Embed] local worker <ret> <Class>_<fn>(<its parameters>)`, the name a helper of the class has,
# which the runner works out again from the function it is handed. `ctx` is the function's, not yet run.
func _worker(owner: String, ctx: RefCounted, f: Dictionary, file: String) -> void:
	var starter := worker_call(f, owner)
	if starter == "native":
		_native_entry(owner, ctx, f, file)
		return
	var start := "`Simulated.%s(%s, ...)` starts `%s` as a worker" % [starter, f.name, f.name]
	var takes := "a number, a bool, a String, a vector, a Quaternion, a Color, an enum, a packed array, an `Array[T]` or a `Dictionary[K, V]` of such values"
	if f.ret == "" or f.ret == "void":
		_error(f.line, 1, "PGD0109", "%s, so it has to return what it made. Give it a return type, for example `func %s(...) -> PackedFloat32Array:`." % [start, f.name])
		return
	if not is_worker_type(f.ret, owner):
		_error(f.line, 1, "PGD0109", "%s, and a worker can't return `%s`. Return %s." % [start, f.ret, takes])
		return
	if f.params.size() > WORKER_VALUES:
		_error(f.line, 1, "PGD0109", "%s, and a worker takes %d values at most (`%s` has %d parameters). Pass some of them together, in an Array or a Dictionary." % [start, WORKER_VALUES, f.name, f.params.size()])
		return
	var params := PackedStringArray()
	for p in f.params:
		if p.get("default", false):
			_error(p.get("line", f.line), p.get("col", 1), "PGD0109", "%s, and a worker is passed every value: `%s` can't have a default. Remove `= ...`, and pass it in `Simulated.%s(%s, ...)`." % [start, p.name, starter, f.name])
			return
		if not is_worker_type(p.type, owner):
			var written: String = p.name if p.type == "" else "%s: %s" % [p.name, p.type]
			_error(p.get("line", f.line), p.get("col", 1), "PGD0109", "%s, and a worker can't take `%s`. Give it %s: what a node or the match holds is passed as its values." % [start, written, takes])
			return
		params.append("%s %s" % [_purr_type(p.type, owner), p.name])
	ctx.worker = true
	ctx.worker_call = starter
	ctx.run(f.body)
	_emit_body(ctx, f, file, "\n[Embed]\nlocal worker %s %s_%s(%s)" % [_purr_type(f.ret, owner), owner, f.name, ", ".join(params)], [])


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
	var n: RefCounted = ctx.needs
	var attrs := _order_attrs(info, binding, false)
	if n.comp > 0 or n.me or n.input or _through_world(n):
		if _refuse_per_node(info, ctx, f, _heard_by(event)):
			return
		var each := "%s_Each" % binding.sys_name
		var hparams := ["Chunks.Chunk " + pname]
		hparams.append_array(_params(info, n, "helper"))
		_emit_body(ctx, f, info.file, "\n%svoid %s(%s)" % ["async " if ctx.awaits else "", each, ", ".join(hparams)], [])
		if _through_world(n):
			var p_w := ["Chunks.Chunk " + pname, "query (%s) every" % ", ".join(["with " + info.name] + _withouts(info, f.name))]
			p_w.append_array(_params(info, _outer_through_world(n), "helper"))
			_emit("%sevent(%s) %s(%s)\n{\n%s\n}" % [attrs, event, binding.sys_name, ", ".join(p_w), _each_through_world(info, n, [pname], each)], info.file, f.line)
			return
		var outer := _needs_new()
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
	var ctx := _ctx_of({}, "event")
	ctx.fname = f.name
	ctx.fclass = sys.name
	ctx.const_class = sys.name
	ctx.view_owner = sys.name
	ctx.assigned = _assigned(f.body)
	var pname: String = f.params[0].name
	ctx.locals[pname] = "Chunks.Chunk"
	ctx.is_global_sys = false
	_name_input(ctx, f)
	ctx.run(f.body)
	if ctx.needs.input and _refuse_per_node(sys, ctx, f, _heard_by(event)):
		return
	var params := ["Chunks.Chunk " + pname]
	params.append_array(_system_params(ctx))
	var sys_anim_mode: int = ctx.needs.animator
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


func _bt_leaf_union(bti: Dictionary) -> RefCounted:
	var u := _needs_new()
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
		var u_no_time := _needs_new()
		u_no_time.merge(u)
		u_no_time.time = false
		u_params.append_array(_params(info, u_no_time, "helper"))
		var cases := PackedStringArray()
		for i in bti.leaves.size():
			var leaf: String = bti.leaves[i]
			var ln: RefCounted = _needs.get("%s.%s" % [bti.cls, leaf], _needs_new())
			var call_args := _args(info, ln, "me")
			cases.append("            %d => %s_%s(%s)," % [i, bti.cls, leaf, ", ".join(call_args)])
		cases.append("            _ => BehaviorTrees.Status.Failure")
		_emit("\nBehaviorTrees.Status %s(%s)\n{\n    while (purrAgent.Next(holder.tree, time.tick, out var purrLeaf))\n    {\n        BehaviorTrees.Status purrStatus = purrLeaf switch\n        {\n%s\n        };\n        purrAgent.Report(holder.tree, purrStatus);\n    }\n    return purrAgent.last;\n}" % [
			bti.run, ", ".join(u_params), "\n".join(cases)], bti.file, bti.line)


# ---------------------------------------------------------------------------
# StateMachine declarations (notes/state-machines.md): a static var built by `StateMachine.of(func(g): return g.<field>)`
# and a `.state(value, enter, simulate, exit)` per state, each a lambda that calls a function of the class or `null`

static func _is_sm_expr(e) -> bool:
	while e is Dictionary and e.get("k", "") == "paren":
		e = e.e
	while e is Dictionary and e.get("k", "") == "call" and e.callee.get("k", "") == "attr" and e.callee.name == "state":
		e = e.callee.obj
		while e is Dictionary and e.get("k", "") == "paren":
			e = e.e
	return e is Dictionary and e.get("k", "") == "call" and e.callee.get("k", "") == "attr" and e.callee.name == "of" \
		and e.callee.obj.get("k", "") == "name" and e.callee.obj.get("id", "") == "StateMachine"


func _discover_state_machines(ordered: Array) -> void:
	for c in ordered:
		if not _classes.has(c.name):
			continue
		_file = c.file
		var info: Dictionary = _classes[c.name]
		for sf in c.get("statics", []):
			if sf.name.begins_with("_"):
				continue
			if sf.type != "StateMachine" and not _is_sm_expr(sf.value):
				continue
			info.statics.erase(sf.name)
			if sf.value == null or not _is_sm_expr(sf.value):
				_error(sf.line, sf.col, "PGD0101", "Initialize `%s` with `StateMachine.of(func(g): return g.state)` and a `.state(...)` for each state." % sf.name)
				continue
			var key := "%s.%s" % [c.name, sf.name]
			var smi := {
				"cls": c.name, "field": sf.name, "key": key, "state": "", "enum": "",
				"machine": "purrMachine_" + sf.name, "run": "%s_%s_Run" % [c.name, sf.name],
				"which": "%s_%s_Which" % [c.name, sf.name], "states": [], "used": false, "touched": false,
				"file": c.file, "line": sf.line, "col": sf.get("col", 1), "at": {}, "bad": false,
			}
			# One refused stays known, so what calls it says nothing more of it
			smi.bad = not _parse_state_machine(sf.value, smi)
			uses_statemachines = uses_statemachines or not smi.bad
			_state_machines[key] = smi


# A state's function is one only states run: a signal's handler, a command or a worker is refused (bindings are known
# after the machines are, so this comes after _inherit_bindings)
func _check_state_bindings() -> void:
	for key in _state_machines:
		var smi: Dictionary = _state_machines[key]
		if smi.bad:
			continue
		var info: Dictionary = _classes[smi.cls]
		for mname in smi.at:
			var fn := {}
			for f in info.funcs:
				if f.name == mname:
					fn = f
			if info.bound_sim.has(mname) or info.bound_local.has(mname) or fn.get("rpc", false) or (not fn.is_empty() and is_worker(fn, smi.cls)):
				var file := _file
				_file = smi.file
				_error(smi.at[mname].line, smi.at[mname].col, "PGD0101", "`%s` is bound already (a signal's handler, a command, a worker): a state's function is one only states run. Move what both need to a function of its own, and call it from both." % mname)
				_file = file
				smi.bad = true


# The chain from its last `.state(...)` back to `StateMachine.of(...)`
func _parse_state_machine(e: Dictionary, smi: Dictionary) -> bool:
	var calls := []
	while e.k == "paren":
		e = e.e
	while e.k == "call" and e.callee.k == "attr" and e.callee.name == "state":
		calls.push_front(e)
		e = e.callee.obj
		while e.k == "paren":
			e = e.e
	var cls: String = smi.cls
	var info: Dictionary = _classes[cls]
	# `StateMachine.of(func(g): return g.mode)`: the enum field that holds the state
	var field := ""
	if e.args.size() == 1 and e.args[0].k == "lambda" and e.args[0].params.size() == 1:
		var lam: Dictionary = e.args[0]
		var toks: Array = lam.toks
		var i := 1 if not toks.is_empty() and toks[0].k == "kw" and toks[0].text == "return" else 0
		if toks.size() == i + 3 and toks[i].k == "ident" and toks[i].text == lam.params[0].name \
				and toks[i + 1].k == "op" and toks[i + 1].text == "." and toks[i + 2].k == "ident":
			field = toks[i + 2].text
	if field == "":
		_error(e.line, e.col, "PGD0101", "`StateMachine.of` takes the field that holds the state: `StateMachine.of(func(g): return g.mode)`.")
		return false
	if not info.fields.has(field):
		var above := declaring(cls, "fields", field)
		if above != "" and above != cls:
			_error(e.line, e.col, "PGD0101", "`%s` is %s's: declare `%s` on %s, where `%s` is declared. Its run works for the scripts under it too." % [field, above, smi.field, above, field])
		else:
			_error(e.line, e.col, "PGD0101", "`%s` isn't a field of %s. Declare `var %s: <Enum> = ...` on %s and pass it to `StateMachine.of`." % [field, cls, field, cls])
		return false
	var enum_key := resolve_enum(str(info.fields[field].type), cls)
	if enum_key == "":
		_error(e.line, e.col, "PGD0101", "`%s` must be typed as an enum of the game's, like `var %s: Mode = Mode.IDLE`, to hold a state." % [field, field])
		return false
	smi.state = field
	smi.enum = enum_key
	if calls.is_empty():
		_error(e.line, e.col, "PGD0101", "`%s` has no states. Add `.state(%s.<VALUE>, enter, simulate, exit)` for each." % [smi.field, _enums[enum_key].name])
		return false
	var seen := {}
	for c in calls:
		var args: Array = c.args
		if args.is_empty() or args.size() > 4:
			_error(c.line, c.col, "PGD0101", "`.state` takes the state and up to three functions: `.state(%s.<VALUE>, enter, simulate, exit)`, `null` for one it hasn't." % _enums[enum_key].name)
			return false
		var member := _sm_member(args[0], enum_key)
		if member == "":
			_error(args[0].line, args[0].col, "PGD0101", "A state is a value of `%s`, like `%s.%s`." % [_enums[enum_key].name, _enums[enum_key].name, _enums[enum_key].order[0].name])
			return false
		if seen.has(member):
			_error(args[0].line, args[0].col, "PGD0101", "`%s` already has the state `%s`. Give each state one `.state(...)`." % [smi.field, member])
			return false
		seen[member] = true
		# Which state a value is goes by the value: two members of one value would be one state
		var value := int(_enums[enum_key].members[member])
		for s in smi.states:
			if s.value == value:
				_error(args[0].line, args[0].col, "PGD0101", "`%s.%s` has the value of `%s.%s`, so `%s` couldn't tell their states apart. Give each member its own value." % [_enums[enum_key].name, member, _enums[enum_key].name, s.member, smi.field])
				return false
		var methods := ["", "", ""]
		for k in range(1, args.size()):
			var m: Variant = _sm_method(args[k], smi)
			if m == null:
				return false
			methods[k - 1] = m
		smi.states.append({"member": member, "value": value,
			"enter": methods[0], "simulate": methods[1], "exit": methods[2]})
	# Its Run and Which are functions of the class's in the match: a function of that name would be written twice
	for f in info.funcs:
		if f.name in [smi.field + "_Run", smi.field + "_Which"]:
			_error(f.line, f.get("col", 1), "PGD0101", "`%s.%s` has the name of `%s`'s own function in the match. Rename the function, or the machine." % [cls, f.name, smi.field])
	# A state runs the script's own function: an override in a script under it wouldn't run, so it's refused
	var used := {}
	for s in smi.states:
		for m in [s.enter, s.simulate, s.exit]:
			if m != "":
				used[m] = true
	for under in _classes:
		var chain: Array = _classes[under].chain
		if under == cls or not chain.has(cls):
			continue
		for f in _classes[under].funcs:
			if used.has(f.name):
				var file := _file
				_file = _classes[under].file
				_error(f.line, f.get("col", 1), "PGD0101", "`%s` is a state's function of %s's `%s`, which runs %s's own: this one in %s wouldn't run there. Give it its own name." % [f.name, cls, smi.field, cls, under])
				_file = file
	return true


# `Mode.CHASE` (or `Guard.Mode.CHASE`): the member's name, or "" when it isn't one of the enum's
func _sm_member(e: Dictionary, enum_key: String) -> String:
	if e.k != "attr" or not _enums[enum_key].members.has(e.name):
		return ""
	var en: String = _enums[enum_key].name
	if e.obj.k == "name" and e.obj.id == en:
		return e.name
	if e.obj.k == "attr" and e.obj.name == en and e.obj.obj.k == "name" and e.obj.obj.id == _enums[enum_key].owner:
		return e.name
	return ""


# A state's function: `null` (""), or `func(g): g.method()` (its name); null after saying what's wrong
func _sm_method(e: Dictionary, smi: Dictionary):
	if e.k == "null":
		return ""
	if e.k == "lambda" and e.params.size() == 1:
		var toks: Array = e.toks
		var p: String = e.params[0].name
		var i := 1 if not toks.is_empty() and toks[0].k == "kw" and toks[0].text == "return" else 0
		if toks.size() == i + 5 and toks[i].k == "ident" and toks[i].text == p and toks[i + 1].k == "op" and toks[i + 1].text == "." \
				and toks[i + 2].k == "ident" and toks[i + 3].k == "op" and toks[i + 3].text == "(" \
				and toks[i + 4].k == "op" and toks[i + 4].text == ")":
			var mname: String = toks[i + 2].text
			var info: Dictionary = _classes[smi.cls]
			var fn := {}
			for f in info.funcs:
				if f.name == mname:
					fn = f
			var above := ""
			for a in info.chain:
				if fn.is_empty() and a != smi.cls and _classes[a].funcs.any(func(f): return f.name == mname):
					above = a
			if fn.is_empty() and above != "":
				_error(e.line, e.col, "PGD0101", "`%s` is %s's: declare the machine on %s, where `%s` is declared, or give %s a function of its own for the state." % [mname, above, above, mname, smi.cls])
				return null
			smi.at[mname] = {"line": e.line, "col": e.col}   # where it's named, for _check_state_bindings
			if fn.is_empty() or not fn.read or not fn.params.is_empty() or mname.begins_with("_"):
				_error(e.line, e.col, "PGD0101", "`%s.%s()` can't be a state's function. It must be a simulated function of %s with no parameters whose name doesn't start with `_`." % [smi.cls, mname, smi.cls])
				return null
			return mname
	_error(e.line, e.col, "PGD0101", "A state's function is `null` or a lambda that calls a function of %s with no arguments, like `func(g): g.chase()`." % smi.cls)
	return null


# What the run needs: what each state's functions need, and the component it writes and the tick
func _sm_union(smi: Dictionary) -> RefCounted:
	var u := _needs_new()
	for s in smi.states:
		for m in [s.enter, s.simulate, s.exit]:
			if m != "" and _needs.has("%s.%s" % [smi.cls, m]):
				u.merge(_needs["%s.%s" % [smi.cls, m]])
	u.comp = 2
	u.time = true
	return u


func _sm_call(smi: Dictionary, m: String) -> String:
	var info: Dictionary = _classes[smi.cls]
	var ln: RefCounted = _needs.get("%s.%s" % [smi.cls, m], _needs_new())
	return "%s_%s(%s)" % [smi.cls, m, ", ".join(_args(info, ln, "me"))]


func _emit_state_machines() -> void:
	for key in _state_machines:
		var smi: Dictionary = _state_machines[key]
		if smi.bad:
			continue
		if not smi.used and smi.touched:
			var file := _file
			_file = smi.file
			_error(smi.line, smi.col, "PGD0101", "`%s` is restarted or read but never run, so its states never run. Call `%s.run(self)` from %s's tick." % [smi.field, smi.field, smi.cls])
			_file = file
		if not smi.used:
			continue
		var info: Dictionary = _classes[smi.cls]
		var comp := _comp_name(smi.cls)
		var purr_enum: String = _enums[smi.enum].purr
		var which := PackedStringArray()
		for i in smi.states.size():
			which.append("    if (purrState == %s.%s) return %d;" % [purr_enum, smi.states[i].member, i])
		_emit("\nint %s(%s purrState)\n{\n%s\n    return -1;\n}" % [smi.which, purr_enum, "\n".join(which)], smi.file, smi.line)
		var has_exit := false
		for s in smi.states:
			has_exit = has_exit or s.exit != ""
		var body := PackedStringArray()
		body.append("    if (%s.%s.Change(%s(%s.%s), time.tick, %s))" % [comp, smi.machine, smi.which, comp, smi.state,
			"out var purrFrom" if has_exit else "out _"])
		body.append("    {")
		for i in smi.states.size():
			if smi.states[i].exit != "":
				body.append("        if (purrFrom == %d) %s;" % [i, _sm_call(smi, smi.states[i].exit)])
		for i in smi.states.size():
			if smi.states[i].enter != "":
				body.append("        if (%s.%s.entered == %d) %s;" % [comp, smi.machine, i, _sm_call(smi, smi.states[i].enter)])
		body.append("    }")
		for i in smi.states.size():
			if smi.states[i].simulate != "":
				body.append("    if (%s.%s.entered == %d) %s;" % [comp, smi.machine, i, _sm_call(smi, smi.states[i].simulate)])
		_emit("\nvoid %s(%s)\n{\n%s\n}" % [smi.run, ", ".join(_params(info, _sm_union(smi), "helper")), "\n".join(body)],
			smi.file, smi.line)
