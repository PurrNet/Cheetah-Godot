## Runs the game's simulation in this scene: loads what purr built for the project (its .godot/purr), runs a frame of
## it each of Godot's frames with what Godot's input said, says what the game logged where Godot's messages go, and
## shows each simulated entity through the node that stands for it. One a scene: the embed is one per process.
class_name PurrRunner
extends Node

## What a frame's game said, by purr/embed.h's PURR_EMBED_LOG_*
enum Log { GAME = 1, PROBLEM = 2, RELOADED = 3, STARTED_OVER = 4, NOTICE = 5 }
## purr_session_request_kind
enum Request { START = 1, JOIN = 2, CONNECT = 3, LEAVE = 4, OPEN = 5, CLOSE = 6, KICK = 7, KICK_ALL = 8, END = 9, BAN = 13, UNBAN = 14 }

## The game's command line, as purr run's (--host, --join <room>, --seed <n>)
@export var arguments: PackedStringArray = []
## Ticks a second over the game's own setting; 0 keeps the game's
@export var tick_rate := 0
## Where purr builds the game; empty for the project's (res://.godot/purr)
@export var build_folder := ""
## Off (the default): Purr's rooms, through PurrLay, PurrNet's relay, counted for the project linked on this
## inspector (or the relay PURR_RELAY names: a ws:// one is Purr's own, with the players on WebRTC); Open gives a
## room's code to Join by. On: the match goes on Godot's own UDP (PurrUdpNetwork): Open listens on a port, Join takes "<address>:<port>", and find_hosts finds it on the LAN. Set
## from code, it's what the next match opened or joined goes on
@export var godot_network := false:
	set(value):
		godot_network = value
		if simulation:
			_supply()
## Where Godot's network listens and binds: "*" every address, "127.0.0.1" this machine alone
@export var bind_address := "*":
	set(value):
		bind_address = value
		if _network:
			_network.bind_address = value
var _network: PurrUdpNetwork   # while godot_network is on: before_frame, after_frame, close

## Each frame, after the packet was read
signal frame_shown(packet: PurrPacket)
## What the game logged (Debug.Log) and what the host said
signal logged(kind: int, text: String)
## The game couldn't start: `error` says why and what to do
signal failed(error: String)
## While find_hosts listens: a match of this game opened on the LAN, and what to Join it by ("<address>:<port>")
signal host_found(room: String)
## ...and one not heard from for a few seconds: closed, or gone from the network
signal host_gone(room: String)

## The rooms find_hosts heard and still hears, each "<address>:<port>"
var hosts_found: Array[String]:
	get:
		var rooms: Array[String] = []
		rooms.assign(_finder.hosts.keys())
		return rooms

var _finder := PurrLanFinder.new()

var simulation: Object
var schema: PurrSchema
var packet: PurrPacket
var status: Dictionary = {}
## Why the game isn't running, "" while it is
var error := ""

const DEFAULT_FOLDER := "res://.godot/purr"
## The PurrNet project rooms on PurrLay are counted for, as Project > Tools > PurrNet > Link Free Project keeps it:
## project settings, so an exported game carries them. notes/purrlay.md.
const PROJECT_KEY_SETTING := "purrnet/project/public_key"
const PROJECT_ID_SETTING := "purrnet/project/id"
const PROJECT_NAME_SETTING := "purrnet/project/name"


## The linked project's public key, "" when none is linked (PurrLay's anonymous test relay then)
static func project_key() -> String:
	return str(ProjectSettings.get_setting(PROJECT_KEY_SETTING, "")).strip_edges()


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if not ClassDB.class_exists("PurrSimulation"):
		_fail("Purr: the Purr extension isn't loaded, so the game can't run: res://addons/purr/purr.gdextension names its library for this system (bin/purr_godot.<system>), and it isn't there or didn't load. Build it (cmake --build --preset release --target purr_godot_addon in PurrFramework-Core) or copy the addon again, then restart the editor.")
		return
	simulation = ClassDB.instantiate("PurrSimulation")
	var folder := game_folder()
	if not simulation.open(folder, arguments, tick_rate, project_key()):
		_fail(simulation.last_error())
		_drain_log()
		return
	schema = PurrSchema.parse(simulation.schema())
	if schema == null:
		_fail("Purr: the game's schema isn't JSON this addon reads: build the game again with the purr this addon came with.")
		return
	_folder = folder
	Input.joy_connection_changed.connect(func(device: int, connected: bool) -> void: _pad_connection(device, connected))
	_supply()


# What carries the next match: Godot's UDP (godot_network), or Purr's rooms
func _supply() -> void:
	if godot_network:
		if _network == null:
			_network = PurrUdpNetwork.new()
			_network.bind_address = bind_address
			_network.game = _game_name()
			simulation.network_supply(true, PurrUdpNetwork.DATAGRAM)
	elif _network != null:
		_network = null
		simulation.network_supply(false, 0)


## Listens for matches of this game opened on the LAN on Godot's UDP (each host says its room once a second):
## host_found and host_gone say what's heard, hosts_found what is now. At bind_address, as a hosted match listens.
## False, with the error pushed, when the port can't be listened on; find_hosts(false) stops.
func find_hosts(listen := true) -> bool:
	if not listen:
		_finder.stop()
		return true
	var why := _finder.start(bind_address, _game_name())
	if why != "":
		push_error(why)
		return false
	return true


# What a host announces its game as, and what a finder hears only: the project's name
func _game_name() -> String:
	var name: String = ProjectSettings.get_setting("application/config/name", "")
	return name if name != "" else "purr"


var _folder := ""


## Where the game's files are: `build_folder` where it's set; `--purr-folder <path>` after Godot's `--` on the command
## line; an exported game's `purr` folder beside its executable (PurrExport); else the editor's build of the project
func game_folder() -> String:
	if build_folder != "":
		return ProjectSettings.globalize_path(build_folder)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--purr-folder")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	if not OS.has_feature("editor"):
		var beside := OS.get_executable_path().get_base_dir()
		if OS.get_name() == "macOS":
			beside = beside.get_base_dir().path_join("Frameworks")   # a .app's Contents/Frameworks
		return beside.path_join("purr")   # PurrExport.TARGET: that class is the editor's, and isn't in an export
	return ProjectSettings.globalize_path(DEFAULT_FOLDER)


## The main scene's simulated nodes, by GodotSource.node: what the build wrote in godot.json, found in this scene
var _nodes: Array = []
var _classes: Array[String] = []
## Each one's parent among them (a simulated node nested under another), or -1
var _parents: Array[int] = []
## Each one's place in _nodes, by its GodotSource.node (a number the build gives its path)
var _index := {}
## The scenes simulated code instantiates, by GodotScene.scene: {path, class, packed, parts (the nodes under its root
## the match has, by GodotPart.node: {path, class, parent})}
var _scenes: Array = []
## Every entity's node this frame and the last, by "<birth>:<lineage>"
var _by_entity := {}
## The nodes of entities gone this frame, hidden or being freed, which their `destroyed` is still emitted on
var _leaving := {}
## Each script's properties that hold an Object (another node, a PackedScene), which the match's values don't go into
## as they are
var _object_props := {}
var _scene_root: Node


func _find_nodes(folder: String) -> void:
	var path := folder.path_join("godot.json")
	if not FileAccess.file_exists(path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Purr: %s isn't JSON: build the game again (Project > Tools > Purr: Build, or Play)." % path)
		return
	var scene := get_tree().current_scene if get_tree().current_scene else get_parent()
	var built: String = data.get("scene", "")
	if scene and built != "" and scene.scene_file_path != "" and scene.scene_file_path != built:
		push_warning("Purr: the game was built from %s, the project's main scene, and this is %s: only the main scene's simulated nodes are the match's, so this scene's won't move. Run the main scene, or make this one the main scene and build again." % [built, scene.scene_file_path])
		return
	_scene_root = scene
	_nodes.clear()
	_classes.clear()
	_parents.clear()
	_index.clear()
	_scenes.clear()
	for n in data.get("nodes", []):
		_index[int(n.get("id", _nodes.size()))] = _nodes.size()
		var node := scene.get_node_or_null(NodePath(n.path)) if scene else null
		_keep_scale(node, n)
		if node == null:
			push_warning("Purr: the build had a simulated node at %s, and this scene has none there: build the game again after changing the scene." % n.path)
		elif node is RigidBody3D or node is RigidBody2D:
			# The match moves it, not Godot's physics (a SimulatedRigidBody3D does this itself; one with no script doesn't)
			_freeze(node)
		_nodes.append(node)
		_classes.append(n["class"])
		_parents.append(int(n.get("parent", -1)))
	for s in data.get("scenes", []):
		var packed := load(s.path) as PackedScene if ResourceLoader.exists(s.path) else null
		if packed == null:
			push_error("Purr: the build instantiates %s, and it can't be loaded: build the game again after moving or renaming a scene." % s.path)
		_scenes.append({"path": s.path, "class": s["class"], "packed": packed, "parts": s.get("parts", [])})


# Each entity's node as the match has it: its place, its fields, hidden (a node of the main scene) or freed (one
# instantiated for it) once the match destroyed it
func _show(p: PurrPacket) -> void:
	_leaving = {}
	# An autoload is ready before the main scene is there: its nodes are found on the first frame that has it
	if _folder != "" and (get_tree().current_scene != null or get_parent() != get_tree().root):
		_find_nodes(_folder)
		_folder = ""
	if _nodes.is_empty() and _scenes.is_empty():
		return
	var me: int = status.get("player", 0)
	var shown := {}
	var fields_of := []
	var nested := {}   # GodotSource.node: [node, its Transform, its parent's GodotSource.node]
	var parted := []   # the entities of nodes under a scene's root (GodotPart), found once the roots are
	var made_of := {}  # an instantiated root's key: its GodotScene.scene
	var placed := []   # [GodotPart.node, node, its Transform, its parent's node] of a part placed under its parent's
	for e in p.entities:
		var node: Node = null
		var cls := ""
		var key := "%d:%d" % [e.birth, e.lineage]
		var source = e.components.get("GodotSource")
		var made = e.components.get("GodotScene")
		if e.components.get("GodotPart") != null:
			parted.append(e)
			continue
		if source != null and _index.has(source.node):
			node = _nodes[_index[source.node]]
			cls = _classes[_index[source.node]]
		elif made != null and made.scene >= 0 and made.scene < _scenes.size():
			cls = _scenes[made.scene]["class"]
			made_of[key] = made.scene
			node = _by_entity.get(key)
			if node == null and _scenes[made.scene].packed != null and _scene_root != null:
				node = _scenes[made.scene].packed.instantiate()
				_freeze_bodies(node)
				_scene_root.add_child(node)
		_show_entity(e, node, cls, key, me, shown, fields_of, nested, placed)
	for e in parted:
		var part = e.components.GodotPart
		var root_key := "%d:%d" % [part.root.birth, part.root.lineage]
		var root: Node = shown.get(root_key)
		var parts: Array = _scenes[made_of[root_key]].get("parts", []) if made_of.has(root_key) else []
		if root == null or part.node < 0 or part.node >= parts.size():
			continue
		var at: Dictionary = parts[part.node]
		var up: int = int(at.get("parent", -1))
		var parent: Node = root if up < 0 or up >= parts.size() else root.get_node_or_null(NodePath(parts[up].path))
		var node := root.get_node_or_null(NodePath(at.path))
		if node != null and not node.has_meta(&"purr_scale"):
			_keep_scale(node, at)
		_show_entity(e, node, at["class"], "%d:%d" % [e.birth, e.lineage], me, shown, fields_of, nested, placed,
			[part.node, parent])
	# A part's place under its parent's node, parents first (the build numbers them first)
	placed.sort_custom(func(a, b): return a[0] < b[0])
	for n in placed:
		if n[3] is Node3D and n[1] is Node3D:
			(n[1] as Node3D).global_transform = (n[3] as Node3D).global_transform * (n[2] as Transform3D)
	# A nested node's place is its Transform under its parent's, parents first (the build numbers them first)
	var order := nested.keys()
	order.sort()
	for i in order:
		var n: Array = nested[i]
		var parent := _nodes[n[2]] as Node3D
		if parent and n[0] is Node3D:
			(n[0] as Node3D).global_transform = parent.global_transform * (n[1] as Transform3D)
	# Fields last, so one that names another entity finds its node
	for pair in fields_of:
		_write_fields(pair[0], pair[1], shown)
	for key in _by_entity:
		if not shown.has(key):
			var gone: Node = _by_entity[key]
			if not is_instance_valid(gone):
				continue
			_leaving[key] = gone
			if gone in _nodes:
				if "alive" in gone:
					gone.alive = false
				gone.visible = false
			else:
				gone.queue_free()
	_by_entity = shown


# The RigidBody3Ds and RigidBody2Ds of a scene instantiated for the match: the match moves them, not Godot's physics
func _freeze_bodies(node: Node) -> void:
	if node is RigidBody3D or node is RigidBody2D:
		_freeze(node)
	for child in node.get_children():
		_freeze_bodies(child)


# A RigidBody3D or RigidBody2D the match moves
func _freeze(body: Node) -> void:
	if body is RigidBody2D:
		(body as RigidBody2D).freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
		(body as RigidBody2D).freeze = true
		return
	(body as RigidBody3D).freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	(body as RigidBody3D).freeze = true


# A body's scale as the scene has it (godot.json's `scale`), which the node is placed with: Godot's physics writes a
# RigidBody3D's transform back with no scale now and then, so the node's own can't be read back (a 2D body's too)
static func _keep_scale(node: Node, entry: Dictionary) -> void:
	var s: Array = entry.get("scale", [])
	if node != null and s.size() == 3:
		node.set_meta(&"purr_scale", Vector3(s[0], s[1], s[2]))
	elif node != null and s.size() == 2:
		node.set_meta(&"purr_scale", Vector2(s[0], s[1]))


# One entity's node as the match has it this tick: its place, alive and whose, and its fields for later; `part` is
# [GodotPart.node, its parent's node] for a node under a scene's root
func _show_entity(e, node: Node, cls: String, key: String, me: int, shown: Dictionary, fields_of: Array,
		nested: Dictionary, placed: Array, part: Array = []) -> void:
	if node == null:
		return
	shown[key] = node
	var body = e.components.get("Box3D.Body")
	var t = e.components.get("Transform")
	var source = e.components.get("GodotSource")
	var flat = e.components.get("Box2D.Body") if body == null else null
	if flat != null and node is Node2D:
		# A 2D body: at its place and turn, with the scale the scene gives it (the match's shapes have it already)
		var scale: Vector2 = node.get_meta(&"purr_scale") if node.has_meta(&"purr_scale") else (node as Node2D).global_scale
		(node as Node2D).global_transform = Transform2D(flat.angle, scale, 0.0, flat.position)
	elif body != null and node is Node3D:
		# The node keeps its own scale: the match's shapes have it already
		var scale: Vector3 = node.get_meta(&"purr_scale") if node.has_meta(&"purr_scale") else (node as Node3D).global_transform.basis.get_scale()
		(node as Node3D).global_transform = Transform3D(Basis(body.rotation) * Basis.from_scale(scale), body.position)
	elif t != null and node is Node3D:
		var local := Transform3D(Basis(t.localRotation) * Basis.from_scale(t.localScale), t.localPosition)
		var at: int = _index.get(source.node, -1) if source != null else -1
		var up: int = _parents[at] if at >= 0 else -1
		if not part.is_empty():
			placed.append([part[0], node, local, part[1]])   # under its parent's node, once that is placed
		elif up >= 0:
			nested[at] = [node, local, up]   # placed under its parent's node once that is placed
		else:
			(node as Node3D).global_transform = local
	if "entity" in node:
		node.entity = {"birth": e.birth, "lineage": e.lineage}
		node.alive = true
		var owner_of = e.components.get("Owner")
		node.mine = owner_of != null and owner_of.player == me
	if node is Node3D or node is CanvasItem:
		node.visible = true
	# Its class's component, and each ancestor's (`extends Enemy`: an Enemy's fields are on the Enemy component)
	for c in _chain_of(node, cls):
		var fields = e.components.get(c)
		if fields != null:
			fields_of.append([node, fields])


## The match's events that Godot's signals stand for: a script's own signal (Godot.Signals.<name>), and a body's
const SIGNALS := "Godot.Signals."
const BODY_SIGNALS := {"Box3D.Touched": "body_entered", "Box3D.Parted": "body_exited", "Box2D.Touched": "body_entered",
	"Box2D.Parted": "body_exited"}
const WORLD_SIGNALS := {"PlayerJoined": "player_joined", "PlayerLeft": "player_left"}   # Simulated's
const ENTITY_SIGNALS := {"Spawned": "spawned", "Destroyed": "destroyed", "Shown": "shown", "Hidden": "hidden"}   # the simulated bases'
var _refused := {}   # "<node id>:<signal>" said once: connected to the match's own handler


# Each event the match sent an entity, as this machine heard it run the tick: emitted on its node, after the nodes
# show the tick, so what a view connected to it hears at once (a hit's flash, a sound). The copy heard again once the
# server confirmed the tick is emitted on the node's verified copy of the signal (Simulated.verified), where a view
# asked for one. A player joining or leaving, sent to the world, is Simulated.player_joined / player_left.
func _raise(p: PurrPacket) -> void:
	for ev in p.events:
		var predicted: bool = (ev.flags & PurrPacket.HEARD_PREDICTED) != 0
		var verified: bool = (ev.flags & PurrPacket.HEARD_VERIFIED) != 0
		if WORLD_SIGNALS.has(ev.name):
			if ev.birth == 0 and ev.lineage == 0:
				_emit_heard(Simulated._World.hub(), WORLD_SIGNALS[ev.name], [int(ev.fields.get("player", 0))], predicted, verified)
			continue
		# An events autoload's signal (SimulatedEvents), sent to the whole match: emitted on the autoload
		if ev.birth == 0 and ev.lineage == 0 and ev.name.begins_with(SIGNALS):
			var world_sig: String = ev.name.substr(SIGNALS.length())
			for bus in get_tree().root.get_children():
				if bus is SimulatedEvents and bus.has_signal(world_sig):
					_emit_heard(bus, world_sig, _signal_args(ev), predicted, verified)
			continue
		var key := "%d:%d" % [ev.birth, ev.lineage]
		var node: Node = _by_entity.get(key, _leaving.get(key))
		if node == null or not is_instance_valid(node):
			continue
		var name: String = ev.name
		var sig := ""
		var args := []
		if ENTITY_SIGNALS.has(name):
			sig = ENTITY_SIGNALS[name]
		elif name.begins_with(SIGNALS):
			sig = name.substr(SIGNALS.length())
			args = _signal_args(ev)
		elif BODY_SIGNALS.has(name):
			sig = BODY_SIGNALS[name]
			var other := _node_of(ev.fields.get("other", {}))
			if other == null:
				continue
			args = [other]
		if sig == "" or not node.has_signal(sig) or not _may_raise(node, sig):
			continue
		_emit_heard(node, sig, args, predicted, verified)


# A script's signal's arguments, in order: another entity as its node, null where it has none
func _signal_args(ev: Dictionary) -> Array:
	var args := []
	for v in ev.fields.values():
		args.append(_node_of(v) if typeof(v) == TYPE_DICTIONARY and v.has("birth") else v)
	return args


# An event's copies, as heard: the predicted one on `on`'s signal, the verified one on its verified copy, if asked for
func _emit_heard(on: Object, sig: String, args: Array, predicted: bool, verified: bool) -> void:
	if predicted:
		on.callv("emit_signal", [sig] + args)
	if verified:
		var copies := Simulated._World.verified_if_any(on)
		if copies != null and copies.has_user_signal(sig):
			copies.callv("emit_signal", [sig] + args)


func _node_of(e) -> Node:
	if typeof(e) != TYPE_DICTIONARY or not e.has("birth"):
		return null
	var node = _by_entity.get("%d:%d" % [e.birth, e.lineage])
	return node if node != null and is_instance_valid(node) else null


# A signal connected to the match's own handler of it (`_on_<signal>` of the node's script) would run simulated code
# again as this machine's: it isn't emitted, and that is said once
func _may_raise(node: Node, sig: String) -> bool:
	for c in node.get_signal_connection_list(sig):
		var callable: Callable = c.callable
		if callable.get_object() == node and callable.get_method() == "_on_" + sig:
			var key := "%d:%s" % [node.get_instance_id(), sig]
			if not _refused.has(key):
				_refused[key] = true
				push_error("Purr: %s's `%s` is connected to %s, the match's handler of it, so this machine would run the simulation's code again: disconnect it (the Node dock, or the `connect` call) and connect a view's function instead, `%s.connect(_flash)`. Until then %s's `%s` isn't emitted on this machine." % [node.name, sig, "_on_" + sig, sig, node.name, sig])
			return false
	return true


var _chains := {}   # a script: the class names of it and its ancestors


# The classes a node's components are named for: its script's and those it extends
func _chain_of(node: Node, cls: String) -> Array:
	var script := node.get_script() as Script
	if script == null:
		return [cls]
	if not _chains.has(script):
		var names := []
		var s := script
		while s:
			var name := s.get_global_name()
			names.append(name if name != "" else s.resource_path.get_file().get_basename().to_pascal_case())
			s = s.get_base_script()
		_chains[script] = names
	return _chains[script]


func _write_fields(node: Node, fields: Dictionary, shown: Dictionary) -> void:
	var script: Script = node.get_script()
	if not _object_props.has(script):
		var objects := {}
		if script:
			for p in script.get_script_property_list():
				if p.type == TYPE_OBJECT:
					objects[p.name] = true
		_object_props[script] = objects
	var objects: Dictionary = _object_props[script]
	for name in fields:
		var v = fields[name]
		if objects.has(name):
			# Another node of the match, as its node; a PackedScene stays as the scene set it
			if typeof(v) == TYPE_DICTIONARY and v.has("birth"):
				node.set(name, shown.get("%d:%d" % [v.birth, v.lineage]))
			continue
		node.set(name, v)


## Sends a node's @rpc function as the match's command (Simulated.command): run on every machine at one tick, with
## `values` as its parameters, in order
func command(node: Node, method: StringName, values: Array = []) -> bool:
	if simulation == null or schema == null:
		push_error("Purr: the game isn't running, so `%s` can't be sent: %s" % [method, error if error != "" else "it hasn't started yet"])
		return false
	if not ("entity" in node) or node.entity.is_empty():
		push_error("Purr: %s isn't an entity of the match (yet), so its `%s` can't be sent: send a command to a simulated node the match has." % [node.name, method])
		return false
	# The script's own command, or the nearest one it inherits (`extends Enemy`)
	var script := node.get_script() as Script
	var cls: String = script.get_global_name() if script else ""
	var type := -1
	while script and type < 0:
		var name := script.get_global_name()
		if name == "":
			name = script.resource_path.get_file().get_basename().to_pascal_case()
		type = schema.type_named("%s_%s" % [name, method])
		script = script.get_base_script()
	var t := schema.type_at(type) if type >= 0 else {}
	if t.get("kind", "") != "command":
		push_error("Purr: %s has no command `%s`: a command is an @rpc function of a simulated script, built with the game (build again after adding one)." % [cls, method])
		return false
	var packed := schema.encode(t, values, func(n: Object) -> Dictionary:
		return n.entity if n is Node and "entity" in n and n.alive else {})
	if packed.error != "":
		push_error("Purr: %s's command `%s` %s: pass them in order, Simulated.command(node, &\"%s\", [...])." % [cls, method, packed.error, method])
		return false
	if not simulation.command(type, node.entity.birth, node.entity.lineage, packed.bytes):
		push_error(simulation.last_error())
		return false
	return true


func _fail(why: String) -> void:
	error = why
	push_error(why)
	failed.emit(why)


func _process(delta: float) -> void:
	if _finder.listening():
		var heard := _finder.poll()
		for room: String in heard[0]:
			host_found.emit(room)
		for room: String in heard[1]:
			host_gone.emit(room)
	if simulation == null or not simulation.is_running():
		return
	var viewport := get_viewport()
	var size := viewport.get_visible_rect().size
	var mouse := viewport.get_mouse_position()
	simulation.input_mouse(mouse.x, mouse.y, Input.get_mouse_button_mask(), Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
	_send_gamepad()
	if _network:
		_network.before_frame(simulation)
	simulation.frame(delta, size.x, size.y)
	if _network:
		_network.after_frame(simulation)
	_drain_log()
	status = simulation.status()
	packet = PurrPacket.read(simulation.view(), schema)
	if packet.error != "":
		_fail(packet.error)
		simulation.close()
		return
	_show(packet)
	_raise(packet)
	frame_shown.emit(packet)
	if status.get("quit", false):
		get_tree().quit()


# The gamepad the match has: the first device Godot's joypad events came from, its axes raw (an action's deadzone is
# the match's to apply, as Godot's Input does) and its buttons as Godot numbers them. Taken from the events, as keys
# are, so a pad Godot's Input is handed (parse_input_event) counts as one plugged in
var _pad := -1
var _pad_axes := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var _pad_buttons := 0
var _pad_sent := false


func _send_gamepad() -> void:
	if _pad < 0:
		if _pad_sent:
			simulation.input_gamepad(false, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0)
			_pad_sent = false
		return
	simulation.input_gamepad(true, _pad_axes[0], _pad_axes[1], _pad_axes[2], _pad_axes[3], _pad_axes[4], _pad_axes[5], _pad_buttons)
	_pad_sent = true


func _joypad(event: InputEvent) -> bool:
	var motion := event as InputEventJoypadMotion
	var button := event as InputEventJoypadButton
	if motion == null and button == null:
		return false
	if _pad < 0:
		_pad = event.device
	if event.device != _pad:
		return true
	if motion and motion.axis >= 0 and motion.axis < _pad_axes.size():
		_pad_axes[motion.axis] = motion.axis_value
	elif button and button.button_index >= 0 and button.button_index < 32:
		if button.pressed:
			_pad_buttons |= 1 << button.button_index
		else:
			_pad_buttons &= ~(1 << button.button_index)
	return true


func _pad_connection(device: int, connected: bool) -> void:
	if not connected and device == _pad:
		_pad = -1
		_pad_axes = PackedFloat32Array([0, 0, 0, 0, 0, 0])
		_pad_buttons = 0


func _input(event: InputEvent) -> void:
	if simulation == null:
		return
	if _joypad(event):
		return
	var key := event as InputEventKey
	if key:
		if not key.echo:
			simulation.input_key(key.physical_keycode, key.location, key.pressed)
		if key.pressed and key.unicode > 0:
			simulation.input_text(key.unicode)
		return
	var motion := event as InputEventMouseMotion
	if motion:
		simulation.input_motion(motion.relative.x, motion.relative.y, 0, 0)
		return
	var button := event as InputEventMouseButton
	if button and button.pressed:
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP: simulation.input_motion(0, 0, 0, button.factor if button.factor > 0 else 1.0)
			MOUSE_BUTTON_WHEEL_DOWN: simulation.input_motion(0, 0, 0, -(button.factor if button.factor > 0 else 1.0))
			MOUSE_BUTTON_WHEEL_LEFT: simulation.input_motion(0, 0, -(button.factor if button.factor > 0 else 1.0), 0)
			MOUSE_BUTTON_WHEEL_RIGHT: simulation.input_motion(0, 0, button.factor if button.factor > 0 else 1.0, 0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		if simulation != null:
			simulation.background(what == NOTIFICATION_APPLICATION_PAUSED)
	elif what == NOTIFICATION_PREDELETE:
		_finder.stop()
		if _network:
			_network.close()
		if simulation != null:
			simulation.close()
			simulation.free()
			simulation = null


## A request of local code's Session: start, join a room, open the match to others, leave
func request(kind: Request, text := "", number := 0) -> bool:
	if simulation == null or not simulation.request(kind, text, number):
		push_error(simulation.last_error() if simulation else "Purr: the game isn't running")
		return false
	return true


func _drain_log() -> void:
	for record in simulation.take_log():
		var kind: int = record.kind
		var text: String = record.text
		match kind:
			Log.GAME: print(text)
			Log.PROBLEM: push_error("Purr: " + text)
			Log.NOTICE: push_warning("Purr: " + text)
			_: pass   # a reload, or a match started over by one: nothing to fix, so nothing said
		if kind == Log.RELOADED or kind == Log.STARTED_OVER:
			# A newer build swapped in while the game runs (a save in the editor builds it): its types may be laid out anew
			var again := PurrSchema.parse(simulation.schema())
			if again != null:
				schema = again
			# ...and its list of the main scene's nodes, which a save of the scene changes (Godot_Refill spawns the nodes
			# added, and destroys those removed)
			if _scene_root != null:
				_find_nodes(game_folder())
		logged.emit(kind, text)
