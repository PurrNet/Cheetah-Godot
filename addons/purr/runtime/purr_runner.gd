## Runs the game's simulation, as the `Purr` autoload. It loads the built game, runs it every frame and updates each
## simulated node. Only one can run at a time.
class_name PurrRunner
extends Node

## What a frame's game said, by purr/embed.h's PURR_EMBED_LOG_*
## (PLACE: where the GAME line before it was said, `<file>:<line>`, which isn't a line of its own)
enum Log { GAME = 1, PROBLEM = 2, RELOADED = 3, STARTED_OVER = 4, NOTICE = 5, PLACE = 6 }
## purr_session_request_kind
enum Request { START = 1, JOIN = 2, CONNECT = 3, LEAVE = 4, OPEN = 5, CLOSE = 6, KICK = 7, KICK_ALL = 8, END = 9, BAN = 13, UNBAN = 14 }

## The game's command line, like `--host`, `--join <room>` or `--seed <n>`.
@export var arguments: PackedStringArray = []
## Ticks per second. 0 uses the game's own setting.
@export var tick_rate := 0
## The folder with the built game. Empty uses the project's (res://.godot/purr).
@export var build_folder := ""
## Off (the default): matches use Purr's rooms. Open gives a room code to join with.
## On: matches use Godot's own UDP. Open listens on a port, Join takes "<address>:<port>" and find_hosts finds
## matches on the LAN. A change applies to the next match opened or joined.
@export var godot_network := false:
	set(value):
		godot_network = value
		if simulation:
			_supply()
## The address Godot's UDP listens on: "*" for every address, "127.0.0.1" for this machine only.
@export var bind_address := "*":
	set(value):
		bind_address = value
		if _network:
			_network.bind_address = value
var _network: PurrUdpNetwork   # while godot_network is on: before_frame, after_frame, close

## Emitted every frame, after the match's state was read.
signal frame_shown(packet: PurrPacket)
## Emitted for each line the game logs (Debug.Log) and each message from Purr.
signal logged(kind: int, text: String)
## Emitted when this machine leaves a match, is removed from it, or can't join it. `reason` is a Session.Reason.
## Same as Session.disconnected.
signal disconnected(reason: int, message: String)
## Emitted when the game can't start. `error` says why.
signal failed(error: String)
## Emitted when find_hosts finds a match on the LAN. Join it with "<address>:<port>".
signal host_found(room: String)
## Emitted when a found match closed or left the network.
signal host_gone(room: String)

## The matches find_hosts can see now, each as "<address>:<port>".
var hosts_found: Array[String]:
	get:
		var rooms: Array[String] = []
		rooms.assign(_finder.hosts.keys())
		return rooms

var _authentication := PurrAuthentication.new()
var _disconnects := 0   # The status' count, as last heard
var _finder := PurrLanFinder.new()
var _monitors: PurrProfile._Monitors   # a debug build's Debugger > Monitors (purr_profile.gd)

var simulation: Object
var schema: PurrSchema
var packet: PurrPacket
var _joined_room := ""   # Some transports only report the code on the host
var _status_dirty := true
var _status_cache: Dictionary = {}
var status: Dictionary:
	get:
		if _status_dirty and simulation != null:
			_status_cache = simulation.status()
			if _joined_room != "":
				var state := int(_status_cache.get("state", -1))
				if state == 0 or _status_cache.get("server", false):
					_joined_room = ""
				elif state == 2 and _status_cache.get("room", "") == "":
					_status_cache.room = _joined_room
			_status_dirty = false
		return _status_cache
	set(value):
		_status_cache = value
		_status_dirty = false
## Why the game isn't running, or "" while it is.
var error := ""
## The match's clock as the game last said it (Godot.MatchTime), which Match reads: scaled is whether the game set
## Match.time_scale, and so says its times itself; `level_at`, the match's time at its last scene change
## (GodotLevelsStatics.loadedAt, where simulated code reads Match.time_since_level_load)
var clock := {"scaled": false, "time_scale": 1.0, "delta_time": 0.0, "time": 0.0, "fixed_time": 0.0, "level_at": 0.0}

const DEFAULT_FOLDER := "res://.godot/purr"
## The PurrNet project rooms on PurrLay are counted for, as Project > Tools > PurrNet > Link Free Project keeps it:
## project settings, so an exported game carries them. notes/purrlay.md.
const PROJECT_KEY_SETTING := "purrnet/project/public_key"
const PROJECT_ID_SETTING := "purrnet/project/id"
const PROJECT_NAME_SETTING := "purrnet/project/name"
## Project Settings > Cheetah > Debug > Desync Check: each tick run again in a debug run, a tick that comes out otherwise
## said as an error with the fields where it differs (notes/godot/desync.md); off in exported release builds
const DESYNC_CHECK_SETTING := "cheetah/debug/desync_check"
const TIME_TRAVEL_SETTING := "cheetah/debug/time_travel_seconds"


## The linked project's public key, or "" when none is linked.
static func project_key() -> String:
	return str(ProjectSettings.get_setting(PROJECT_KEY_SETTING, "")).strip_edges()


func _ready() -> void:
	if Engine.is_editor_hint() or Engine.get_main_loop() is PurrAuthenticatorServer:
		return   # ...or beside a dedicated server, where the project runs to check who joins, and is in no match
	if get_tree().has_meta(&"purr_initial_build") and get_parent() == get_tree().root and name == &"Purr":
		get_tree().remove_meta(&"purr_initial_build")
		# quit() in _initialize still allows ready and a final frame. Only open a match if the script continues.
		get_tree().process_frame.connect(_after_build_frame, CONNECT_ONE_SHOT)
		return
	_open_match()


func _after_build_frame() -> void:
	get_tree().process_frame.connect(_open_match, CONNECT_ONE_SHOT)


func _open_match() -> void:
	var copies := other_copies()
	if copies != "":
		push_error(copies)
	if OS.has_feature("web"):
		_reset_clock()
		simulation = PurrWebSimulation.new()
	else:
		if not ClassDB.class_exists("PurrSimulation"):
			_fail("Purr: the Cheetah extension isn't loaded, so the game can't run. Install the addon again (res://addons/purr), then restart the editor.")
			return
		_reset_clock()
		simulation = ClassDB.instantiate("PurrSimulation")
	var folder := game_folder()
	if (OS.has_feature("editor") and folder == ProjectSettings.globalize_path(DEFAULT_FOLDER)
			and not Engine.has_meta(&"purr_build_failed")
			and (OS.get_cmdline_args().has("--script") or OS.get_cmdline_args().has("-s"))):
		var changed: String = load("res://addons/purr/build/purr_build.gd").new().stale_input()
		if changed != "":
			_fail("Cheetah: stale simulation (%s). Rebuild with tests/build_game.gd as in the Testing guide before running this test." % changed)
			get_tree().quit(1)
			return
	if not simulation.open(folder, arguments, tick_rate, project_key()):
		# A script's run that built the game, failed and said why (PurrBuild.FAILED_MARK), then quits: the game that
		# isn't there is that build's, and saying so again reads as another failure
		if Engine.has_meta(&"purr_build_failed"):
			error = simulation.last_error()
			return
		_fail(simulation.last_error())
		_drain_log()
		return
	var schema_text: String = simulation.schema()
	if schema_text != "":
		schema = PurrSchema.parse(schema_text)
		if schema == null:
			_fail("Purr: can't read the game's schema. Build the game again.")
			return
	elif not OS.has_feature("web"):
		_fail("Purr: can't read the game's schema. Build the game again.")
		return
	_folder = folder
	Input.joy_connection_changed.connect(func(device: int, connected: bool) -> void: _pad_connection(device, connected))
	# The debugger's Cheetah tab times the match while it records (purr_profile.gd): only a run with the editor's debugger
	if EngineDebugger.is_active() and not EngineDebugger.has_profiler(PurrProfile.NAME):
		EngineDebugger.register_profiler(PurrProfile.NAME, PurrProfile._Profiler.new(self))
		EngineDebugger.send_message(PurrProfile.NAME + ":ready", [])   # the tab answers with its Record
	# ...and its Time Travel tab pauses, shows and records it (purr_travel.gd)
	if EngineDebugger.is_active() and not EngineDebugger.has_capture(PurrTravel.NAME):
		PurrTravel.new().follow(self)
	# The host's edits in every editor of its match (notes/shared-play.md): the editor's own Play of the project's build
	if OS.has_feature("editor") and EngineDebugger.is_active() and folder == ProjectSettings.globalize_path(DEFAULT_FOLDER):
		load("res://addons/purr/build/purr_edits_game.gd").new().follow(self)
	if OS.is_debug_build() and _monitors == null:
		_monitors = PurrProfile._Monitors.new(self)
		_monitors.add()
	if OS.is_debug_build() and bool(ProjectSettings.get_setting(DESYNC_CHECK_SETTING, false)):
		simulation.desync_check(true)
	var keep_s := float(ProjectSettings.get_setting(TIME_TRAVEL_SETTING, 0.0))
	if keep_s > 0.0:
		simulation.travel_keep(keep_s)
	_supply()
	_authentication.start(simulation)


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


## Looks for matches of this game on the LAN that use Godot's UDP. host_found and host_gone report changes, and
## hosts_found lists them all. Returns false if it can't listen. find_hosts(false) stops.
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
var _waited := 0   # frames the match ran before its main scene was there (_scene_ready)


# Whether the scene the game was built for is there to find its nodes in: the current scene, or the runner's parent
# where it isn't an autoload. A script's run (`--script`) has no current scene: a test adds the main scene under the
# root itself, which is made the current scene here, as Godot's run of the main scene would. A match that goes on
# without it is said once, with what to write.
func _scene_ready() -> bool:
	var tree := get_tree()
	if tree.current_scene != null or get_parent() != tree.root:
		return true
	var built := _built_scene()
	for child in tree.root.get_children():
		if child != self and built != "" and child.scene_file_path == built:
			tree.current_scene = child
			return true
	_waited += 1
	if _waited == 120 and built != "":
		push_warning("Purr: the match runs, but its main scene %s isn't in the tree, so none of its simulated nodes are in the match. In a test run with --script, add it: `get_tree().root.add_child(load(\"%s\").instantiate())`, or `change_scene_to_file(\"%s\")`." % [built, built, built])
	return false


var _built_scene_path: Variant = null

# The main scene the game was built for (godot.json's), "" for none
func _built_scene() -> String:
	if _built_scene_path == null:
		var path := _folder.path_join("godot.json")
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		_built_scene_path = str(data.get("scene", "")) if data is Dictionary else ""
	return _built_scene_path
## Where a match that takes only its host's edits has its build (purr_edits_game.gd), "" for the project's
var held_folder := ""


## Where the game's files are: `build_folder` where it's set; `--purr-folder <path>` after Godot's `--` on the command
## line; an exported game's `purr` folder beside its executable (PurrExport); else the editor's build of the project
func game_folder() -> String:
	if held_folder != "":
		return held_folder
	if build_folder != "":
		return ProjectSettings.globalize_path(build_folder)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--purr-folder")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	if not OS.has_feature("editor"):
		if OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web"):
			return "res://.purr-export"
		var beside := OS.get_executable_path().get_base_dir()
		if OS.get_name() == "macOS":
			beside = beside.get_base_dir().path_join("Frameworks")   # a .app's Contents/Frameworks
		var target := beside.path_join("purr")   # PurrExport.TARGET: that class is the editor's, and isn't in an export
		if DirAccess.dir_exists_absolute(target):
			return target
		if DirAccess.dir_exists_absolute("res://.purr-export") or FileAccess.file_exists("res://.purr-export/godot.json"):
			return "res://.purr-export"
		return target
	return ProjectSettings.globalize_path(DEFAULT_FOLDER)


## The main scene's simulated nodes, by GodotSource.node: what the build wrote in godot.json, found in this scene
var _nodes: Array = []
var _classes: Array[String] = []
## Each one's parent among them (a simulated node nested under another), or -1
var _parents: Array[int] = []
## Each one's place in _nodes, by its GodotSource.node (a number the build gives its path)
var _index := {}
## The scenes simulated code instantiates, by GodotScene.scene: {path, class, packed, parts (the nodes under its root
## the match has, by GodotPart.node: {path, class, parent}), components ([{path, class, part_node}])}
var _scenes: Array = []
## Main scene SimulatedComponent children, keyed by parent _nodes index: [{node: Node, class: String}]
var _node_components := {}
## Every entity's node this frame and the last, by "<birth>:<lineage>"
var _by_entity := {}
## The nodes of entities gone this frame, hidden or being freed, keyed by slot, which their `destroyed` is still emitted on
var _leaving := {}
var _leaving_by_entity := {}
## ...and their SimulatedComponent children, by slot, which a C# one's handlers of those events are still run on
var _leaving_comps := {}
# Static systems bind once per slot, after its component nodes are available.
var _system_views := []
var _frame_views := {}
var _system_signals := {}
## Compiled view lambdas from godot.json (`Simulated.view` / `Simulated.view_verified`)
var _views_meta := {}
var _views_script: GDScript
## The C# Views' events with a line no node played, each said once
var _shown_unplayed := {}
## Extra event names from godot.json (e.g. C# [On<T>, Local] events) that view_want should deliver
var _extra_events: Array = []
## What the simulation's code asks of the player's camera and screen (godot.json's `screen`, notes/godot/screen.md):
## the sampler worked out each frame, the local singleton it fills, its numbers, and whether the missing camera was said
var _screen_script: GDScript
var _screen_singleton := ""
var _screen_numbers := PackedFloat32Array()
var _screen_said := 0
## Simulated scripts by class name (for syncing static simulated vars from `<Class>Statics` singletons)
var _class_scripts := {}
## Per-slot tables indexed by C's compact entity slot (O(1) per changed row, zero string keys per frame)
var _slot_node: Array = []
var _slot_components: Array = []   # Dictionary (StringName class -> Node) or null
var _slot_comp_nodes: Array = []   # Array of unique SimulatedComponent child Nodes, or null
var _slot_key := PackedStringArray()
var _slot_is_scene_node := PackedByteArray()
var _slot_source_at := PackedInt32Array()
var _slot_scene_id := PackedInt32Array()
var _slot_part_node := PackedInt32Array()
var _slot_part_parent: Array = []
var _slot_scale3: Array = []
var _slot_scale2: Array = []
var _slot_has_entity := PackedByteArray()
var _slot_is_3d := PackedByteArray()
var _slot_is_2d := PackedByteArray()
var _slot_home_parent: Array = []
var _slot_sim_parent := PackedInt32Array()
var _slot_strayed := PackedByteArray()
var _owner_of := {}      # slot: player id
var _last_me := -1
var _slot_under := PackedByteArray()   # a body's node is under another node of the match
var _nested_local := {}  # _nodes index: [slot, its Transform3D or 2D, parent _nodes index (-1: it's in the world)]
var _part_local := {}    # slot: [GodotPart.node, slot, its Transform3D or 2D, parent Node] (and true: it's in the world)
var _watched_set := {}   # script class names watched for changed fields
var _want_all_last := true
## Each script's properties that hold an Object (another node, a PackedScene), which the match's values don't go into
## as they are
var _object_props := {}
var _scene_root: Node
## The scenes simulated code changes to (godot.json's `levels`, notes/godot/scene-loads.md): how many, the one shown by
## its number in Godot.Levels (0: the main scene), and the entity of the match's copy shown ("" before the first)
var _levels: Array = []
var _level := 0
var _level_key := ""
## The match's scenes changed to by this machine's own code (get_tree().change_scene_to_file outside the match), each
## said once
var _hand_changed := {}

const CORE_WANTED := ["GodotSource", "GodotScene", "GodotPart", "Transform", "Owner", "Box3D.Body", "Box2D.Body",
	"PlayerJoined", "PlayerLeft", "Spawned", "Destroyed", "Shown", "Hidden",
	"Box3D.Touched", "Box3D.Parted", "Box3D.JointBroke", "Box2D.Touched", "Box2D.Parted"]


func _find_nodes(folder: String) -> void:
	var path := folder.path_join("godot.json")
	if not FileAccess.file_exists(path):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Purr: can't read %s. Build the game again (Project > Tools > Cheetah: Build)." % path)
		return
	var scene := get_tree().current_scene if get_tree().current_scene else get_parent()
	var built: String = data.get("scene", "")
	_levels = data.get("levels", [])
	if _level >= _levels.size():
		_level = 0
	if not _levels.is_empty():
		# A level of the match is shown: its nodes, as the main scene's are listed
		var shown: Dictionary = _levels[_level]
		built = shown.get("path", built)
		data["nodes"] = shown.get("nodes", [])
		data["components"] = shown.get("components", [])
	if scene and built != "" and scene.scene_file_path != "" and scene.scene_file_path != built:
		push_warning("Purr: the game was built for the main scene %s, but this is %s. Run the main scene, or make this one the main scene and build again." % [built, scene.scene_file_path])
		return
	_scene_root = scene
	_nodes.clear()
	_classes.clear()
	_parents.clear()
	_index.clear()
	_scenes.clear()
	_node_components.clear()
	_views_meta.clear()
	_views_script = null
	for ev in data.get("events", []):
		if not _extra_events.has(ev):
			_extra_events.append(ev)
	for n in data.get("nodes", []):
		_index[int(n.get("id", _nodes.size()))] = _nodes.size()
		var node := scene.get_node_or_null(NodePath(n.path)) if scene else null
		_keep_scale(node, n)
		if node == null:
			push_warning("Purr: this scene has no simulated node at %s. Build the game again after changing the scene." % n.path)
		elif node is RigidBody3D or node is RigidBody2D:
			# The match moves it, not Godot's physics (a SimulatedRigidBody3D does this itself; one with no script doesn't)
			_freeze(node)
		if node != null:
			_stop_local_animators(node)
		_nodes.append(node)
		_classes.append(n["class"])
		_parents.append(int(n.get("parent", -1)))
	for c in data.get("components", []):
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var owner_id := int(c.get("owner_id", -1))
		if not _index.has(owner_id):
			continue
		var owner_idx: int = _index[owner_id]
		var cpath: String = str(c.get("path", ""))
		var ccls: String = str(c.get("class", ""))
		var cnode: Node = scene.get_node_or_null(NodePath(cpath)) if scene and cpath != "" else null
		if cnode == null:
			push_warning("Purr: this scene has no simulated component at %s. Build the game again after changing the scene." % cpath)
			continue
		if not _node_components.has(owner_idx):
			_node_components[owner_idx] = []
		(_node_components[owner_idx] as Array).append({"node": cnode, "class": ccls})
	for s in data.get("scenes", []):
		var packed := load(s.path) as PackedScene if ResourceLoader.exists(s.path) else null
		if packed == null:
			push_error("Purr: can't load %s. Build the game again after moving or renaming a scene." % s.path)
		_scenes.append({
			"path": s.path,
			"class": s["class"],
			"packed": packed,
			"parts": s.get("parts", []),
			"components": s.get("components", []),
		})
	_system_views.clear()
	_frame_views.clear()
	_system_signals.clear()
	for plan in data.get("system_views", []):
		var script := load(plan.path) as GDScript
		if script == null or not script.can_instantiate():
			push_error("Purr: fix the script errors in %s to run %s." % [plan.path, plan.fn])
			continue
		plan.callable = Callable(script, plan.fn)
		if plan.signal.begins_with("Changed<") and not _extra_events.has(plan.signal):
			_extra_events.append(plan.signal)
		if plan.world and plan.types.is_empty():
			if not _system_signals.has(plan.signal):
				_system_signals[plan.signal] = {}
			if not _system_signals[plan.signal].has(-1):
				_system_signals[plan.signal][-1] = []
			_system_signals[plan.signal][-1].append([plan.callable, plan.verified, plan.count])
		else:
			_system_views.append(plan)
	_load_views(data.get("views", {}))
	_load_screen(data.get("screen", {}))
	_collect_watched_classes()


# Resolve a static view once when the slot is filled. Bound arguments follow the event's own.
func _bind_system_views(slot: int, node: Node, cls: String) -> void:
	var chain := _chain_of(node, cls)
	var components = _slot_components[slot]
	for plan in _system_views:
		if plan.filter != "" and plan.filter not in chain and (components == null or not components.has(plan.filter)):
			continue
		var args := []
		for type in plan.types:
			if type in chain:
				args.append(node)
			elif components != null and components.has(type):
				args.append(components[type])
			elif type == "PurrAnimator":
				for child in node.get_children():
					if child is PurrAnimator:
						args.append(child)
						break
		if args.size() != plan.types.size():
			continue
		var fn: Callable = plan.callable.bindv(args)
		if plan.signal == "":
			if not _frame_views.has(slot):
				_frame_views[slot] = []
			_frame_views[slot].append([fn, plan.delta])
		else:
			if not _system_signals.has(plan.signal):
				_system_signals[plan.signal] = {}
			var key = slot if plan.world else node
			if not _system_signals[plan.signal].has(key):
				_system_signals[plan.signal][key] = []
			_system_signals[plan.signal][key].append([fn, plan.verified, plan.count])


func _load_views(views: Dictionary) -> void:
	_views_meta = views
	_views_script = null
	if views.is_empty():
		return
	var src := PackedStringArray(["extends Object"])
	for ename in views:
		var info: Dictionary = views[ename]
		var fn_name: String = info.get("fn", "")
		var params: Array = info.get("params", [])
		var body: String = info.get("body", "pass")
		if fn_name == "":
			continue
		var sig := PackedStringArray(["_self"])
		for p in params:
			sig.append(str(p))
		src.append("static func %s(%s) -> void:" % [fn_name, ", ".join(sig)])
		for line in body.split("\n"):
			src.append("\t" + line)
	var gd := GDScript.new()
	gd.source_code = "\n".join(src) + "\n"
	if gd.reload() == OK:
		_views_script = gd
	else:
		push_error("Purr: can't compile the view lambdas in godot.json. Build the game again.")


func _load_screen(screen: Dictionary) -> void:
	_screen_script = null
	_screen_singleton = ""
	if screen.is_empty():
		return
	var gd := GDScript.new()
	gd.source_code = str(screen.get("source", ""))
	if gd.reload() != OK:
		push_error("Purr: can't compile the camera's sampler in godot.json. Build the game again.")
		return
	_screen_script = gd
	_screen_singleton = str(screen.get("singleton", ""))
	_screen_numbers.resize(int(screen.get("numbers", 0)))


# Each frame before the match's, on every machine with a player: what the code asks of this machine's camera and
# screen, as Godot works it out with the pointer the match is handed, into the game's local singleton, which the
# player's input copies. A scene with no current camera sends zeros, said once a run
func _sample_screen(viewport: Viewport, mouse: Vector2) -> void:
	var missing: int = _screen_script.sample(viewport, mouse, _screen_numbers)
	if missing != 0 and (_screen_said & missing) == 0:
		_screen_said |= missing
		push_warning("Purr: the simulation's code asks the %s camera (`get_viewport().get_camera_%s()`), and the scene has no current Camera%s, so what it asks is zero until there is one. Make the camera that shows the player's view current." % ["3D" if missing == 1 else "2D", "3d" if missing == 1 else "2d", "3D" if missing == 1 else "2D"])
	if simulation.has_method("local_singleton"):
		simulation.local_singleton(_screen_singleton, _screen_numbers)


func _collect_watched_classes() -> void:
	_watched_set.clear()
	for i in _nodes.size():
		var node = _nodes[i]
		var cls := _classes[i]
		if node != null and is_instance_valid(node):
			for c: String in _chain_of(node, cls):
				if c != "":
					_watched_set[c] = true
		elif cls != "":
			_watched_set[cls] = true
	for entries in _node_components.values():
		for entry in entries:
			var cnode = entry.get("node")
			var ccls: String = str(entry.get("class", ""))
			if cnode != null and is_instance_valid(cnode):
				for c: String in _chain_of(cnode as Node, ccls):
					if c != "" and c != "SimulatedComponent":
						_watched_set[c] = true
			elif ccls != "":
				_watched_set[ccls] = true
	for s in _scenes:
		var cls: String = s.get("class", "")
		if cls != "":
			_watched_set[cls] = true
		for pt in s.get("parts", []):
			var pcls: String = pt.get("class", "")
			if pcls != "":
				_watched_set[pcls] = true
		for comp in s.get("components", []):
			if typeof(comp) == TYPE_DICTIONARY:
				var ccls: String = str(comp.get("class", ""))
				if ccls != "":
					_watched_set[ccls] = true
		var packed: PackedScene = s.get("packed")
		if packed != null:
			var st := packed.get_state()
			for ni in st.get_node_count():
				for pi in st.get_node_property_count(ni):
					if st.get_node_property_name(ni, pi) == &"script":
						var sc = st.get_node_property_value(ni, pi)
						if sc is Script:
							_add_script_chain(sc as Script)


func _add_script_chain(script: Script) -> void:
	var s := script
	while s != null:
		var cname := s.get_global_name()
		if cname == "" and s.resource_path != "":
			cname = s.resource_path.get_file().get_basename().to_pascal_case()
		if cname != "":
			_watched_set[cname] = true
			_class_scripts[cname] = s
		s = s.get_base_script()


func want_event(event_name: String) -> void:
	if event_name == "":
		return
	if not _extra_events.has(event_name):
		_extra_events.append(event_name)
	_sync_view_want()


func _sync_view_want() -> void:
	if simulation == null or not simulation.is_running():
		return
	var want_all := (_nodes.is_empty() and _scenes.is_empty()) or frame_shown.get_connections().size() > 0
	_want_all_last = want_all
	var wanted := PackedStringArray(CORE_WANTED)
	var wanted_seen := {}
	for wname: String in CORE_WANTED:
		wanted_seen[wname] = true
	for vname: String in _views_meta:
		if not wanted_seen.has(vname):
			wanted_seen[vname] = true
			wanted.append(vname)
	for ename in _extra_events:
		var es := str(ename)
		if es != "" and not wanted_seen.has(es):
			wanted_seen[es] = true
			wanted.append(es)
	if schema != null:
		for t in schema.types:
			var tname: String = t.get("name", "")
			if (tname == "Animator.Animated" or tname.begins_with(VIEWS) or tname.begins_with("PurrShown_") or tname.begins_with("PurrShownVerified_") or tname.begins_with("Changed<")) and not wanted_seen.has(tname):
				wanted_seen[tname] = true
				wanted.append(tname)
			else:
				for ename in _extra_events:
					var es := str(ename)
					if es != "" and (tname == es or tname.ends_with("." + es)) and not wanted_seen.has(tname):
						wanted_seen[tname] = true
						wanted.append(tname)
	var watched := PackedStringArray()
	for c: String in _watched_set:
		watched.append(c)
	simulation.configure_view(wanted, watched, want_all)


func _ensure_slot(s: int) -> void:
	var need := s + 1
	if need <= _slot_node.size():
		return
	var old := _slot_node.size()
	_slot_node.resize(need)
	_slot_components.resize(need)
	_slot_comp_nodes.resize(need)
	_slot_key.resize(need)
	_slot_is_scene_node.resize(need)
	_slot_source_at.resize(need)
	_slot_scene_id.resize(need)
	_slot_part_node.resize(need)
	_slot_part_parent.resize(need)
	_slot_scale3.resize(need)
	_slot_scale2.resize(need)
	_slot_has_entity.resize(need)
	_slot_is_3d.resize(need)
	_slot_is_2d.resize(need)
	_slot_home_parent.resize(need)
	_slot_sim_parent.resize(need)
	_slot_strayed.resize(need)
	_slot_under.resize(need)
	for i in range(old, need):
		_slot_source_at[i] = -1
		_slot_scene_id[i] = -1
		_slot_part_node[i] = -1
		_slot_sim_parent[i] = -1
		_slot_strayed[i] = 0


func _bind_slot_components(s: int, comp_entries: Array, birth: int, lineage: int, owner_player: int, me: int) -> bool:
	var comp_map := {}
	var comp_nodes := []
	var seen_nodes := {}
	var need_sync := false
	for entry in comp_entries:
		var cnode_raw = entry.get("node")
		if cnode_raw == null or not is_instance_valid(cnode_raw):
			continue
		var cnode: Node = cnode_raw
		var ccls: String = str(entry.get("class", ""))
		var nid := cnode.get_instance_id()
		if not seen_nodes.has(nid):
			seen_nodes[nid] = true
			comp_nodes.append(cnode)
			if cnode.has_method(&"_PurrSetEntity"):   # a C# SimulatedComponent (csharp/Api/SimulatedComponent.cs)
				cnode.call(&"_PurrSetEntity", birth, lineage, true, owner_player, owner_player > 0 and owner_player == me)
			elif "entity" in cnode:
				cnode.entity = {"birth": birth, "lineage": lineage}
			if "alive" in cnode:
				cnode.alive = true
			if "owner_id" in cnode:
				cnode.owner_id = owner_player
			if "is_owner" in cnode:
				cnode.is_owner = owner_player > 0 and owner_player == me
		for c: String in _chain_of(cnode, ccls):
			if c == "" or c == "SimulatedComponent":
				continue
			comp_map[StringName(c)] = cnode
			if not _watched_set.has(c):
				_watched_set[c] = true
				need_sync = true
	_slot_components[s] = comp_map if not comp_map.is_empty() else null
	_slot_comp_nodes[s] = comp_nodes if not comp_nodes.is_empty() else null
	return need_sync


# Applies only what changed this frame from C's purr_view_diff (view_step): gone/spawned entities, moving bodies and
# transforms, ownership changes, changed script component fields, and heard events.
func _apply_step(step: Array) -> void:
	_leaving.clear()
	_leaving_by_entity.clear()
	_leaving_comps.clear()
	var me: int = int(step[6])
	var has_scene := not (_nodes.is_empty() and _scenes.is_empty())
	var any_moved := false

	var gone_slots = step[8]
	if gone_slots != null:
		for s: int in gone_slots:
			if s >= 0 and s < _slot_node.size():
				var was = _slot_node[s]   # untyped: a freed node can't be assigned to a Node
				_slot_node[s] = null
				_frame_views.erase(s)
				for sig in _system_signals:
					_system_signals[sig].erase(s)
				_slot_skeleton.erase(s)
				_slot_bone_map.erase(s)
				var gone_comps = _slot_comp_nodes[s]
				_slot_components[s] = null
				_slot_comp_nodes[s] = null
				if gone_comps != null:
					_leaving_comps[s] = gone_comps
					for comp in gone_comps:
						if comp != null and is_instance_valid(comp):
							if comp.has_method(&"_PurrSetEntity"):
								comp.call(&"_PurrSetEntity", 0, 0, false, 0, false)
							if "alive" in comp:
								comp.alive = false
							if "owner_id" in comp:
								comp.owner_id = 0
							if "is_owner" in comp:
								comp.is_owner = false
				var key := _slot_key[s]
				if key != "":
					_by_entity.erase(key)
					_slot_key[s] = ""
				_owner_of.erase(s)
				_part_local.erase(s)
				var src_at := _slot_source_at[s]
				if src_at >= 0:
					_nested_local.erase(src_at)
				_slot_source_at[s] = -1
				_slot_scene_id[s] = -1
				_slot_part_node[s] = -1
				_slot_part_parent[s] = null
				_slot_scale3[s] = null
				_slot_scale2[s] = null
				var was_home = _slot_home_parent[s]
				var was_strayed := _slot_strayed[s]
				_slot_home_parent[s] = null
				_slot_sim_parent[s] = -1
				_slot_strayed[s] = 0
				if was != null and is_instance_valid(was):
					var gone: Node = was
					_leaving[s] = gone
					if key != "":
						_leaving_by_entity[key] = gone
					if _slot_is_scene_node[s] != 0:
						if was_strayed != 0:
							var home: Node = was_home as Node if was_home != null and is_instance_valid(was_home) and was_home is Node else _scene_root
							_reparent_node(gone, home)
						if gone.has_method(&"_PurrSetEntity"):
							gone.call(&"_PurrSetEntity", 0, 0, false, 0, false)
						elif _slot_has_entity[s] != 0:
							gone.alive = false
						gone.visible = false
					else:
						if gone.has_method(&"_PurrSetEntity"):
							gone.call(&"_PurrSetEntity", 0, 0, false, 0, false)
						gone.queue_free()
				_slot_is_scene_node[s] = 0
				_slot_has_entity[s] = 0
				_slot_is_3d[s] = 0
				_slot_is_2d[s] = 0

	var spawned = step[9]
	# A scene's own entity, of a level simulated code changes to, comes first: its nodes are the ones the rest are found in
	if spawned != null and _levels.size() > 1:
		var ls: PackedInt64Array = spawned
		var j := 0
		while j + 7 < ls.size():
			if int(ls[j + 3]) <= -2:
				_show_level(-2 - int(ls[j + 3]), "%d:%d" % [ls[j + 1], ls[j + 2]])
			j += 8
		has_scene = true
	if spawned != null and has_scene:
		any_moved = true
		var sc: PackedInt64Array = spawned
		var i := 0
		var n := sc.size()
		while i < n:
			var s := int(sc[i])
			var birth := sc[i + 1]
			var lineage := sc[i + 2]
			var source_node := int(sc[i + 3])
			var scene_id := int(sc[i + 4])
			var part_node := int(sc[i + 5])
			var part_root_slot := int(sc[i + 6])
			var owner_player := int(sc[i + 7])
			i += 8
			_ensure_slot(s)
			var key := "%d:%d" % [birth, lineage]
			var node: Node = null
			var cls := ""
			var is_scene_node := 0
			var src_at := -1
			var part_parent: Node = null
			var part_root: Node = null
			var part_root_scene := -1
			if part_node >= 0:
				var root_raw = _slot_node[part_root_slot] if part_root_slot >= 0 and part_root_slot < _slot_node.size() else null
				part_root = root_raw if root_raw != null and is_instance_valid(root_raw) else null
				part_root_scene = _slot_scene_id[part_root_slot] if part_root_slot >= 0 and part_root_slot < _slot_scene_id.size() else -1
				var parts: Array = _scenes[part_root_scene].get("parts", []) if part_root_scene >= 0 and part_root_scene < _scenes.size() else []
				if part_root != null and part_node < parts.size():
					var at_d: Dictionary = parts[part_node]
					var up: int = int(at_d.get("parent", -1))
					part_parent = part_root if up < 0 or up >= parts.size() else part_root.get_node_or_null(NodePath(parts[up].path))
					node = part_root.get_node_or_null(NodePath(at_d.path))
					cls = at_d["class"]
					if node != null and not node.has_meta(&"purr_scale"):
						_keep_scale(node, at_d)
			elif source_node >= 0 and _index.has(source_node):
				src_at = _index[source_node]
				var found = _nodes[src_at]
				node = found if is_instance_valid(found) else null
				cls = _classes[src_at]
				is_scene_node = 1
			elif scene_id >= 0 and scene_id < _scenes.size():
				cls = _scenes[scene_id]["class"]
				var existing = _slot_node[s]
				if existing != null and is_instance_valid(existing):
					node = existing
				elif _scenes[scene_id].packed != null and _scene_root != null:
					node = _scenes[scene_id].packed.instantiate()
					_freeze_bodies(node)
					_scene_root.add_child(node)
			if node == null:
				continue
			_slot_node[s] = node
			_slot_home_parent[s] = node.get_parent()
			_slot_sim_parent[s] = -1
			_slot_strayed[s] = 0
			_slot_key[s] = key
			_by_entity[key] = node
			_slot_is_scene_node[s] = is_scene_node
			_slot_source_at[s] = src_at
			_slot_scene_id[s] = scene_id
			_slot_part_node[s] = part_node
			_slot_part_parent[s] = part_parent
			_slot_under[s] = 1 if part_node >= 0 or src_at >= 0 and _under_shown(node) else 0
			var is3d := 1 if node is Node3D else 0
			var is2d := 1 if node is Node2D else 0
			_slot_is_3d[s] = is3d
			_slot_is_2d[s] = is2d
			_slot_scale3[s] = Basis.from_scale(node.get_meta(&"purr_scale")) if is3d != 0 and node.has_meta(&"purr_scale") else null
			_slot_scale2[s] = node.get_meta(&"purr_scale") if is2d != 0 and node.has_meta(&"purr_scale") else null
			var has_ent := 1 if ("entity" in node or node.has_method(&"_PurrSetEntity")) else 0
			_slot_has_entity[s] = has_ent
			if node.has_method(&"_PurrSetEntity"):
				node.call(&"_PurrSetEntity", birth, lineage, true, owner_player, owner_player > 0 and owner_player == me)
			elif has_ent != 0:
				node.entity = {"birth": birth, "lineage": lineage}
				node.alive = true
				node.is_owner = owner_player > 0 and owner_player == me
				node.owner_id = owner_player
			if owner_player > 0:
				_owner_of[s] = owner_player
			else:
				_owner_of.erase(s)
			if is3d != 0 or node is CanvasItem:
				node.visible = true
			var comp_entries := []
			if src_at >= 0:
				comp_entries = _node_components.get(src_at, [])
			elif part_node >= 0 and part_root != null and part_root_scene >= 0 and part_root_scene < _scenes.size():
				for comp_d in _scenes[part_root_scene].get("components", []):
					if typeof(comp_d) == TYPE_DICTIONARY and int(comp_d.get("part_node", -1)) == part_node:
						var cpath: String = str(comp_d.get("path", ""))
						if cpath == "":
							continue
						var cnode := part_root.get_node_or_null(NodePath(cpath))
						if cnode == null:
							cnode = node.get_node_or_null(NodePath(cpath))
						if cnode != null:
							comp_entries.append({"node": cnode, "class": str(comp_d.get("class", ""))})
			elif scene_id >= 0 and scene_id < _scenes.size():
				for comp_d in _scenes[scene_id].get("components", []):
					if typeof(comp_d) == TYPE_DICTIONARY and int(comp_d.get("part_node", -1)) < 0:
						var cpath: String = str(comp_d.get("path", ""))
						if cpath == "":
							continue
						var cnode := node.get_node_or_null(NodePath(cpath))
						if cnode != null:
							comp_entries.append({"node": cnode, "class": str(comp_d.get("class", ""))})
			var need_sync := _bind_slot_components(s, comp_entries, birth, lineage, owner_player, me)
			if not _system_views.is_empty():
				_bind_system_views(s, node, cls)
			for c: String in _chain_of(node, cls):
				if c != "" and not _watched_set.has(c):
					_watched_set[c] = true
					need_sync = true
			if need_sync:
				_sync_view_want()

	var parent_changes = step[22] if step.size() > 22 else null
	if parent_changes != null:
		_apply_parents(parent_changes as PackedInt32Array)

	var b3_slots = step[10]
	if b3_slots != null:
		any_moved = true
		var slots: PackedInt32Array = b3_slots
		var vals: PackedFloat32Array = step[11]
		var j := 0
		for idx in slots.size():
			var s := slots[idx]
			if s < _slot_node.size() and _slot_is_3d[s] != 0:
				var raw = _slot_node[s]
				if raw != null and is_instance_valid(raw):
					var n3 := raw as Node3D
					var basis := Basis(Quaternion(vals[j + 3], vals[j + 4], vals[j + 5], vals[j + 6]))
					var sb = _slot_scale3[s]
					if sb != null:
						basis = basis * (sb as Basis)
					else:
						basis = basis * Basis.from_scale(n3.global_transform.basis.get_scale())
					var place3 := Transform3D(basis, Vector3(vals[j], vals[j + 1], vals[j + 2]))
					if _slot_under[s] != 0:
						_place_under(s, place3)
					else:
						n3.global_transform = place3
			j += 7

	var b2_slots = step[12]
	if b2_slots != null:
		any_moved = true
		var slots: PackedInt32Array = b2_slots
		var vals: PackedFloat32Array = step[13]
		var j := 0
		for idx in slots.size():
			var s := slots[idx]
			if s < _slot_node.size() and _slot_is_2d[s] != 0:
				var raw = _slot_node[s]
				if raw != null and is_instance_valid(raw):
					var n2 := raw as Node2D
					var sc2 = _slot_scale2[s]
					var scale: Vector2 = sc2 as Vector2 if sc2 != null else n2.global_scale
					var place2 := Transform2D(vals[j + 2], scale, 0.0, Vector2(vals[j], vals[j + 1]))
					if _slot_under[s] != 0:
						_place_under(s, place2)
					else:
						n2.global_transform = place2
			j += 3

	var tr_slots = step[14]
	if tr_slots != null:
		any_moved = true
		var slots: PackedInt32Array = tr_slots
		var vals: PackedFloat32Array = step[15]
		var j := 0
		for idx in slots.size():
			var s := slots[idx]
			if s < _slot_node.size() and _slot_is_3d[s] != 0:
				var raw = _slot_node[s]
				if raw != null and is_instance_valid(raw):
					var local := Transform3D(
						Basis(Quaternion(vals[j + 3], vals[j + 4], vals[j + 5], vals[j + 6]))
						* Basis.from_scale(Vector3(vals[j + 7], vals[j + 8], vals[j + 9])),
						Vector3(vals[j], vals[j + 1], vals[j + 2]))
					var sim_parent := _slot_sim_parent[s]
					if _slot_strayed[s] == 0:
						var pnode := _slot_part_node[s]
						if pnode >= 0:
							_part_local[s] = [pnode, s, local, _slot_part_parent[s]]
						else:
							var at := _slot_source_at[s]
							var up := _parents[at] if at >= 0 and at < _parents.size() else -1
							if up >= 0:
								_nested_local[at] = [s, local, up]
							elif sim_parent >= 0:
								_apply_dynamic_transform_3d(raw as Node3D, sim_parent, local)
							else:
								(raw as Node3D).global_transform = local
					elif sim_parent >= 0:
						_apply_dynamic_transform_3d(raw as Node3D, sim_parent, local)
					else:
						(raw as Node3D).global_transform = local
			elif s < _slot_node.size() and _slot_is_2d[s] != 0:
				var raw = _slot_node[s]
				if raw != null and is_instance_valid(raw):
					var n2 := raw as Node2D
					var q := Quaternion(vals[j + 3], vals[j + 4], vals[j + 5], vals[j + 6])
					var ang := 2.0 * atan2(q.z, q.w)
					var sx := vals[j + 7]
					var sy := vals[j + 8]
					var scale := Vector2(sx if sx != 0.0 else 1.0, sy if sy != 0.0 else 1.0)
					var local2 := Transform2D(ang, scale, 0.0, Vector2(vals[j], vals[j + 1]))
					var sim_parent := _slot_sim_parent[s]
					var pnode := _slot_part_node[s]
					var at := _slot_source_at[s]
					var up := _parents[at] if at >= 0 and at < _parents.size() else -1
					if _slot_strayed[s] == 0 and pnode >= 0:
						_part_local[s] = [pnode, s, local2, _slot_part_parent[s]]
					elif _slot_strayed[s] == 0 and up >= 0:
						_nested_local[at] = [s, local2, up]
					elif sim_parent >= 0:
						_apply_dynamic_transform_2d(n2, sim_parent, local2)
					else:
						n2.global_transform = local2
			j += 10

	# Those under another, each after what it's under (the scene's order): moving that one moved its node
	if any_moved:
		if not _part_local.is_empty():
			var placed := _part_local.values()
			placed.sort_custom(func(a, b): return a[0] < b[0])
			for item in placed:
				_put_under(_slot_node[item[1]], item[3], item[2], item.size() > 4)
		if not _nested_local.is_empty():
			var order := _nested_local.keys()
			order.sort()
			for at_i in order:
				var item: Array = _nested_local[at_i]
				if item[2] < 0:
					_put_under(_slot_node[item[0]], null, item[1], true)
				elif item[2] < _nodes.size():
					_put_under(_slot_node[item[0]], _nodes[item[2]], item[1])

	var own_changes = step[16]
	if own_changes != null:
		var oc: PackedInt32Array = own_changes
		var i := 0
		var n := oc.size()
		while i < n:
			var s := oc[i]
			var pid := oc[i + 1]
			i += 2
			if pid > 0:
				_owner_of[s] = pid
			else:
				_owner_of.erase(s)
			if s >= 0 and s < _slot_node.size():
				var is_mine: bool = pid > 0 and pid == me
				if _slot_has_entity[s] != 0:
					var raw = _slot_node[s]
					if raw != null and is_instance_valid(raw):
						if raw.has_method(&"_PurrSetEntity"):
							var parts := _slot_key[s].split(":")
							var b_id := int(parts[0]) if parts.size() == 2 else 0
							var l_id := int(parts[1]) if parts.size() == 2 else 0
							raw.call(&"_PurrSetEntity", b_id, l_id, true, pid, is_mine)
						else:
							raw.is_owner = is_mine
							raw.owner_id = pid
				var comps = _slot_comp_nodes[s]
				if comps != null:
					for comp in comps:
						if comp != null and is_instance_valid(comp):
							if comp.has_method(&"_PurrSetEntity"):
								_set_csharp_comp(comp, s, pid, is_mine)
							if "owner_id" in comp:
								comp.owner_id = pid
							if "is_owner" in comp:
								comp.is_owner = is_mine

	if me != _last_me:
		_last_me = me
		for s: int in _owner_of:
			if s < _slot_node.size():
				var is_mine: bool = _owner_of[s] == me
				if _slot_has_entity[s] != 0:
					var raw = _slot_node[s]
					if raw != null and is_instance_valid(raw):
						if raw.has_method(&"_PurrSetEntity"):
							var parts := _slot_key[s].split(":")
							var b_id := int(parts[0]) if parts.size() == 2 else 0
							var l_id := int(parts[1]) if parts.size() == 2 else 0
							raw.call(&"_PurrSetEntity", b_id, l_id, true, int(_owner_of[s]), is_mine)
						else:
							raw.is_owner = is_mine
				var comps = _slot_comp_nodes[s]
				if comps != null:
					for comp in comps:
						if comp != null and is_instance_valid(comp):
							if comp.has_method(&"_PurrSetEntity"):
								_set_csharp_comp(comp, s, int(_owner_of[s]), is_mine)
							elif "is_owner" in comp:
								comp.is_owner = is_mine

	var field_changes = step[17]
	if field_changes != null:
		var fc: Array = field_changes
		var i := 0
		var n := fc.size()
		while i < n:
			var s: int = fc[i]
			var comp_name: StringName = fc[i + 1]
			var fname: StringName = fc[i + 2]
			var val = fc[i + 3]
			i += 4
			if s >= 0 and s < _slot_node.size():
				var comp_map = _slot_components[s]
				if comp_map != null and (comp_map as Dictionary).has(comp_name):
					var cnode = (comp_map as Dictionary)[comp_name]
					if cnode != null and is_instance_valid(cnode):
						_write_field(cnode as Node, fname, val)
				else:
					var raw = _slot_node[s]
					if raw != null and is_instance_valid(raw):
						_write_field(raw as Node, fname, val)

	var singleton_changes = step[20] if step.size() > 20 else null
	if singleton_changes != null:
		var sc_arr: Array = singleton_changes
		var si := 0
		var sn := sc_arr.size()
		var csharp_singletons := {}
		while si < sn:
			var tname: String = sc_arr[si]
			var fname: StringName = sc_arr[si + 1]
			var val = sc_arr[si + 2]
			si += 3
			if tname == "Godot.MatchTime" or tname == "UnityEngine.MatchTime":
				clock.scaled = true
				match fname:
					&"timeScale": clock.time_scale = float(val)
					&"deltaTime": clock.delta_time = float(val)
					&"time": clock.time = float(val)
					&"fixedTime": clock.fixed_time = float(val)
			elif tname.ends_with("Statics"):
				if tname == "GodotLevelsStatics" and fname == &"loadedAt":
					clock.level_at = float(val)
				var cls_name := tname.substr(0, tname.length() - 7)
				var sc: Script = _class_scripts.get(cls_name)
				if sc is GDScript:
					_write_script_static(sc, fname, val)
				var sdict: Dictionary = csharp_singletons.get(tname, {})
				sdict[String(fname)] = _convert_val(val)
				csharp_singletons[tname] = sdict
		if not csharp_singletons.is_empty():
			_sync_csharp_statics(csharp_singletons)

	var events = step[18]
	if events != null:
		_raise_step(events as Array)
	# Keep exiting nodes bound through the frame's Destroyed and Hidden events.
	if not _system_signals.is_empty():
		for slot in _leaving:
			for sig in _system_signals:
				_system_signals[sig].erase(_leaving[slot])
	# Dispatch C# [View] methods on active simulated C# nodes once per frame after state sync
	if step.size() > 21 and step[21] != null:
		_apply_animator_poses(step[21])

	var first_view := true
	for s in _slot_node.size():
		var raw = _slot_node[s]
		if raw != null and is_instance_valid(raw) and raw.has_method(&"_PurrDispatchViews"):
			raw.call(&"_PurrDispatchViews", first_view)
			first_view = false
		# A C# SimulatedComponent child's own [View] methods, its node's or a plain node's whose entity it is on
		# (PurrGodotBridge.DispatchNodeViews: the static ones run once for the entity)
		var comps = _slot_comp_nodes[s]
		if comps != null and raw != null and is_instance_valid(raw):
			for comp in comps:
				if comp != null and is_instance_valid(comp) and comp.has_method(&"_PurrDispatchViews"):
					comp.call(&"_PurrDispatchViews", first_view)
					first_view = false


# A C# SimulatedComponent child's entity, owner and ownership, which are its node's
func _set_csharp_comp(comp: Node, s: int, owner_player: int, mine: bool) -> void:
	var parts := _slot_key[s].split(":")
	comp.call(&"_PurrSetEntity", int(parts[0]) if parts.size() == 2 else 0, int(parts[1]) if parts.size() == 2 else 0, true, owner_player, mine)


func _baked_parent_of(s: int) -> Node:
	if _slot_part_node[s] >= 0:
		var pp = _slot_part_parent[s]
		return pp as Node if pp != null and is_instance_valid(pp) else null
	var at := _slot_source_at[s]
	if at >= 0 and at < _parents.size():
		var up := _parents[at]
		if up >= 0 and up < _nodes.size():
			var pn = _nodes[up]
			return pn as Node if pn != null and is_instance_valid(pn) else null
	return null


func _reparent_node(node: Node, target: Node) -> void:
	if target == null or not is_instance_valid(target):
		return
	if node == target or node.is_ancestor_of(target):
		return
	var cur := node.get_parent()
	if cur == target:
		return
	var prev_owner := node.owner
	if cur != null:
		cur.remove_child(node)
	target.add_child(node)
	if prev_owner != null and is_instance_valid(prev_owner) and prev_owner.is_ancestor_of(node):
		node.owner = prev_owner


func _apply_parents(changes: PackedInt32Array) -> void:
	var i := 0
	var n := changes.size()
	while i + 1 < n:
		var s := changes[i]
		var p_slot := changes[i + 1]
		i += 2
		if s < 0 or s >= _slot_node.size():
			continue
		_slot_sim_parent[s] = p_slot
		var raw = _slot_node[s]
		if raw == null or not is_instance_valid(raw) or not (raw is Node):
			continue
		var node: Node = raw
		var baked_parent := _baked_parent_of(s)
		if p_slot >= 0:
			var p_raw = _slot_node[p_slot] if p_slot < _slot_node.size() else null
			var target: Node = p_raw as Node if p_raw != null and is_instance_valid(p_raw) and p_raw is Node else null
			if target == null:
				continue
			if baked_parent != null and target == baked_parent:
				if _slot_strayed[s] != 0:
					var home_raw = _slot_home_parent[s]
					var home: Node = home_raw as Node if home_raw != null and is_instance_valid(home_raw) and home_raw is Node else target
					_reparent_node(node, home)
					_slot_strayed[s] = 0
				continue
			_part_local.erase(s)
			var src_at := _slot_source_at[s]
			if src_at >= 0:
				_nested_local.erase(src_at)
			_slot_strayed[s] = 1
			_reparent_node(node, target)
		else:
			_part_local.erase(s)
			var src_at := _slot_source_at[s]
			if src_at >= 0:
				_nested_local.erase(src_at)
			var home_raw = _slot_home_parent[s]
			var home: Node = home_raw as Node if home_raw != null and is_instance_valid(home_raw) and home_raw is Node else null
			if baked_parent != null:
				_slot_strayed[s] = 1
				_reparent_node(node, _scene_root)
			else:
				_slot_strayed[s] = 0
				_reparent_node(node, home if home != null else _scene_root)


func _under_shown(node: Node) -> bool:
	var up := node.get_parent()
	while up != null and up != _scene_root:
		if _nodes.has(up):
			return true
		up = up.get_parent()
	return false


# A body under another node of the match: where it is in the world, set once that one's node has moved
func _place_under(s: int, place: Variant) -> void:
	if _slot_part_node[s] >= 0:
		_part_local[s] = [_slot_part_node[s], s, place, null, true]
	else:
		_nested_local[_slot_source_at[s]] = [s, place, -1]


# `local` under `parent`'s node, or in the world
func _put_under(child: Variant, parent: Variant, local: Variant, in_world := false) -> void:
	if child == null or not is_instance_valid(child) or not in_world and (parent == null or not is_instance_valid(parent)):
		return
	if child is Node3D and local is Transform3D:
		if in_world:
			(child as Node3D).global_transform = local
		elif parent is Node3D:
			(child as Node3D).global_transform = (parent as Node3D).global_transform * (local as Transform3D)
	elif child is Node2D and local is Transform2D:
		if in_world:
			(child as Node2D).global_transform = local
		elif parent is Node2D:
			(child as Node2D).global_transform = (parent as Node2D).global_transform * (local as Transform2D)


func _apply_dynamic_transform_3d(node: Node3D, parent_slot: int, local: Transform3D) -> void:
	var p_raw = _slot_node[parent_slot] if parent_slot >= 0 and parent_slot < _slot_node.size() else null
	if p_raw != null and is_instance_valid(p_raw) and node.get_parent() == p_raw:
		node.transform = local
	elif p_raw != null and is_instance_valid(p_raw) and p_raw is Node3D:
		node.global_transform = (p_raw as Node3D).global_transform * local
	else:
		node.global_transform = local


func _apply_dynamic_transform_2d(node: Node2D, parent_slot: int, local: Transform2D) -> void:
	var p_raw = _slot_node[parent_slot] if parent_slot >= 0 and parent_slot < _slot_node.size() else null
	if p_raw != null and is_instance_valid(p_raw) and node.get_parent() == p_raw:
		node.transform = local
	elif p_raw != null and is_instance_valid(p_raw) and p_raw is Node2D:
		node.global_transform = (p_raw as Node2D).global_transform * local
	else:
		node.global_transform = local


# The match has a scene it didn't (get_tree().change_scene_to_file of simulated code, a reload, or a rollback past
# one): a fresh copy of that level comes into Godot's tree, the old one goes, and a node of the old one that still stands
# for an entity (one made in no scene's code) is kept, moved out from under it. The first copy is the scene Godot
# started in.
func _show_level(level: int, key: String) -> void:
	if key == _level_key or level < 0 or level >= _levels.size():
		return
	var first := _level_key == ""
	_level_key = key
	if first and level == _level:
		return
	var path: String = _levels[level].get("path", "")
	var packed := load(path) as PackedScene if ResourceLoader.exists(path) else null
	if packed == null:
		push_error("Purr: can't load %s, the scene the match changed to. Build the game again after moving or renaming a scene." % path)
		return
	var tree := get_tree()
	var old := _scene_root
	if old != null and is_instance_valid(old):
		for s in _slot_node.size():
			var raw = _slot_node[s]
			if raw != null and is_instance_valid(raw) and raw is Node and old.is_ancestor_of(raw):
				_reparent_node(raw, tree.root)
				_slot_home_parent[s] = tree.root
	var fresh := packed.instantiate()
	tree.root.add_child(fresh)
	tree.current_scene = fresh
	if old != null and is_instance_valid(old) and old != fresh:
		old.queue_free()
	_level = level
	_nested_local.clear()
	_find_nodes(game_folder())
	_sync_view_want()


# This machine's code changed Godot's scene (get_tree().change_scene_to_file outside simulated code): a scene of the
# match changed to so is this machine's copy and shows nothing of it, said once a scene; any other is the game's own
# (a menu)
func _scene_changed_by_hand() -> void:
	var now := get_tree().current_scene
	if now == null or now == _scene_root or _scene_root == null:
		return
	var path := now.scene_file_path
	_scene_root = now
	var ours := false
	for l in _levels:
		ours = ours or l.get("path", "") == path
	if not ours or _hand_changed.has(path):
		return
	_hand_changed[path] = true
	push_warning("Purr: %s was changed to by this machine's code, and it is one of the match's scenes: this copy is this machine's and shows nothing of the match. To change the scene in the match, call get_tree().change_scene_to_file in simulated code, or send a command whose function does." % path)


func _restore_authored_nodes() -> void:
	for s in _slot_node.size():
		if _slot_is_scene_node[s] == 0 or _slot_strayed[s] == 0:
			continue
		var raw = _slot_node[s]
		var home_raw = _slot_home_parent[s]
		if raw != null and is_instance_valid(raw) and raw is Node \
				and home_raw != null and is_instance_valid(home_raw) and home_raw is Node:
			var node: Node = raw
			var home: Node = home_raw
			if node.is_inside_tree() and home.is_inside_tree():
				_reparent_node(node, home)
		_slot_strayed[s] = 0


var _slot_skeleton := {}   # slot -> Skeleton3D (or null when searched and absent)
var _slot_bone_map := {}   # slot -> PackedInt32Array (controller bone i -> Skeleton3D bone idx)


func _find_slot_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_slot_skeleton(child)
		if found != null:
			return found
	return null


func _apply_animator_poses(poses: Array) -> void:
	var i := 0
	var n := poses.size()
	while i + 2 < n:
		var s := int(poses[i])
		var bnames = poses[i + 1]
		var floats: PackedFloat32Array = poses[i + 2]
		i += 3
		if s < 0 or s >= _slot_node.size():
			continue
		var raw = _slot_node[s]
		if raw == null or not is_instance_valid(raw) or not (raw is Node):
			continue
		var skel: Skeleton3D = null
		if _slot_skeleton.has(s):
			var cached = _slot_skeleton[s]
			if cached != null and is_instance_valid(cached):
				skel = cached as Skeleton3D
			elif cached == null:
				continue
		if skel == null:
			skel = _find_slot_skeleton(raw as Node)
			_slot_skeleton[s] = skel
			_slot_bone_map.erase(s)
		if skel == null:
			continue
		var bcount := floats.size() / 10
		var bmap: PackedInt32Array = _slot_bone_map.get(s, PackedInt32Array())
		if bmap.size() != bcount and bnames is Array:
			bmap = PackedInt32Array()
			bmap.resize(bcount)
			for bi in bcount:
				bmap[bi] = skel.find_bone(str(bnames[bi])) if bi < bnames.size() else -1
			_slot_bone_map[s] = bmap
		for bi in bcount:
			var si := bmap[bi] if bi < bmap.size() else -1
			if si < 0:
				continue
			var o := bi * 10
			skel.set_bone_pose_position(si, Vector3(floats[o], floats[o + 1], floats[o + 2]))
			skel.set_bone_pose_rotation(si, Quaternion(floats[o + 3], floats[o + 4], floats[o + 5], floats[o + 6]))
			skel.set_bone_pose_scale(si, Vector3(floats[o + 7], floats[o + 8], floats[o + 9]))


func _stop_local_animators(node: Node) -> void:
	var has_purr_anim := false
	for child in node.get_children():
		if child is PurrAnimator:
			has_purr_anim = true
			break
		var sc := child.get_script() as Script
		if sc != null and (sc.resource_path.ends_with("/purr_animator.gd") or sc.resource_path.ends_with("/PurrAnimator.cs")):
			has_purr_anim = true
			break
	if has_purr_anim:
		for child in node.get_children():
			if child is AnimationTree:
				(child as AnimationTree).active = false
			elif child is AnimationPlayer:
				(child as AnimationPlayer).stop()


# The RigidBody3Ds and RigidBody2Ds of a scene instantiated for the match: the match moves them, not Godot's physics.
# Also stops any AnimationTree/AnimationPlayer paired with a PurrAnimator so local playback doesn't fight the match.
func _freeze_bodies(node: Node) -> void:
	if node is RigidBody3D or node is RigidBody2D:
		_freeze(node)
	_stop_local_animators(node)
	for child in node.get_children():
		_freeze_bodies(child)


# A RigidBody3D or RigidBody2D the match moves
func _freeze(body: Node) -> void:
	if body is RigidBody2D:
		(body as RigidBody2D).freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
		(body as RigidBody2D).freeze = true
		return
	var r := body as RigidBody3D
	r.axis_lock_linear_x = false
	r.axis_lock_linear_y = false
	r.axis_lock_linear_z = false
	r.axis_lock_angular_x = false
	r.axis_lock_angular_y = false
	r.axis_lock_angular_z = false
	r.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	r.freeze = true


# A body's scale as the scene has it (godot.json's `scale`), which the node is placed with: Godot's physics writes a
# RigidBody3D's transform back with no scale now and then, so the node's own can't be read back (a 2D body's too)
static func _keep_scale(node: Node, entry: Dictionary) -> void:
	var s: Array = entry.get("scale", [])
	if node != null and s.size() == 3:
		node.set_meta(&"purr_scale", Vector3(s[0], s[1], s[2]))
	elif node != null and s.size() == 2:
		node.set_meta(&"purr_scale", Vector2(s[0], s[1]))


## The match's events that Godot's signals stand for: a script's own signal (Godot.Signals.<name>), and a body's
const SIGNALS := "Godot.Signals."
const VIEWS := "Godot.Views."
const BODY_SIGNALS := {"Box3D.Touched": "body_entered", "Box3D.Parted": "body_exited", "Box3D.JointBroke": "joint_broke",
	"Box2D.Touched": "body_entered", "Box2D.Parted": "body_exited"}
const WORLD_SIGNALS := {"PlayerJoined": "player_joined", "PlayerLeft": "player_left"}   # Simulated's
const ENTITY_SIGNALS := {"Spawned": "spawned", "Destroyed": "destroyed", "Shown": "shown", "Hidden": "hidden"}   # the simulated bases'


func _raise_step(events: Array) -> void:
	var i := 0
	var n := events.size()
	while i < n:
		var ename: String = events[i]
		var flags: int = events[i + 1]
		var birth: int = events[i + 3]
		var lineage: int = events[i + 4]
		var target_slot: int = events[i + 5]
		var fields: Dictionary = events[i + 6]
		i += 7
		var predicted: bool = (flags & PurrPacket.HEARD_PREDICTED) != 0
		var verified: bool = (flags & PurrPacket.HEARD_VERIFIED) != 0
		if ename.begins_with(VIEWS):
			_run_view(ename, fields, predicted, verified)
			continue
		if ename.begins_with("PurrShown_") or ename.begins_with("PurrShownVerified_"):
			var want_ver := ename.begins_with("PurrShownVerified_")
			if (want_ver and verified) or (not want_ver and predicted):
				var shown_self = fields.get("self", {})
				var target_node := _node_of(shown_self)
				var pargs := []
				var ai := 0
				while fields.has("a%d" % ai):
					pargs.append(_convert_val(fields["a%d" % ai]))
					ai += 1
				if target_node != null:
					var played := false
					if target_node.has_method(&"_PurrPlayOnce"):
						played = bool(target_node.call(&"_PurrPlayOnce", int(fields.get("line", 0)), pargs))
					# A View(() => ...) of a C# SimulatedComponent child's, whose `self` is its node's entity (a plain
					# node's too): the one whose class has the line plays it
					for child in target_node.get_children():
						if not (child is Node3D or child is Node2D) and child.has_method(&"_PurrPlayOnce"):
							if bool(child.call(&"_PurrPlayOnce", int(fields.get("line", 0)), pargs)):
								played = true
					# The game was built from other scripts than the assembly Godot loaded: said once for each event
					if not played and not _shown_unplayed.has(ename):
						_shown_unplayed[ename] = true
						push_error("Purr: the game sent line %d of %s for %s, which has no such View. The C# scripts changed since the game or the C# solution was built. Build the solution (Build, at the editor's top right, or `dotnet build`), then run again." % [int(fields.get("line", 0)), ename, target_node.name])
				elif typeof(shown_self) == TYPE_DICTIONARY and int(shown_self.get("birth", 0)) == 0 and int(shown_self.get("lineage", 0)) == 0:
					# A static [ViewCall]'s names no entity: C#'s bridge finds the class that plays its number
					_dispatch_csharp_global(ename, {"line": int(fields.get("line", 0)), "args": pargs}, predicted, verified)
			continue
		if ename.begins_with("Changed<") and _system_signals.has(ename):
			var target = _slot_node[target_slot] if target_slot >= 0 and target_slot < _slot_node.size() else null
			_hear_systems(ename, target, [_convert_val(fields.get("old")), _convert_val(fields.get("value"))], predicted, verified)
		if WORLD_SIGNALS.has(ename):
			if birth == 0 and lineage == 0:
				_emit_heard(Simulated._World.hub(), WORLD_SIGNALS[ename], [int(fields.get("player", 0))], predicted, verified)
				_dispatch_csharp_global(ename, fields, predicted, verified)
			continue
		if birth == 0 and lineage == 0:
			if ename.begins_with("Changed<") and ename.ends_with(">"):
				var inner_g := ename.substr(8, ename.length() - 9)
				var gdot := inner_g.rfind(".")
				var gfield := inner_g.substr(gdot + 1) if gdot >= 0 else inner_g
				var gowner := inner_g.substr(0, gdot) if gdot >= 0 else ""
				var gns := gowner.rfind(".")
				if gns >= 0:
					gowner = gowner.substr(gns + 1)
				if gowner.ends_with("Statics"):
					gowner = gowner.substr(0, gowner.length() - 7)
				for raw in _slot_node:
					if raw != null and is_instance_valid(raw):
						_dispatch_gd_changed(raw, gfield, fields, predicted, verified, gowner)
			elif ename.begins_with(SIGNALS):
				var world_sig: String = ename.substr(SIGNALS.length())
				for bus in get_tree().root.get_children():
					if bus is SimulatedEvents and bus.has_signal(world_sig):
						_emit_heard(bus, world_sig, _signal_args_dict(fields), predicted, verified)
			_dispatch_csharp_global(ename, fields, predicted, verified)
			continue
		var heard = null
		if target_slot >= 0:
			if target_slot < _slot_node.size() and _slot_node[target_slot] != null:
				heard = _slot_node[target_slot]
			elif _leaving.has(target_slot):
				heard = _leaving[target_slot]
		if heard == null or not is_instance_valid(heard):
			continue
		var node: Node = heard
		if node.has_method(&"_PurrDispatchEvent"):
			node.call(&"_PurrDispatchEvent", ename, fields, predicted, verified)
		# ...and on its C# SimulatedComponent children, whose entity it is
		var comps = _slot_comp_nodes[target_slot] if target_slot < _slot_comp_nodes.size() and _slot_comp_nodes[target_slot] != null else _leaving_comps.get(target_slot)
		if comps != null:
			for comp in comps:
				if comp != null and is_instance_valid(comp) and comp.has_method(&"_PurrDispatchEvent"):
					comp.call(&"_PurrDispatchEvent", ename, fields, predicted, verified)
		if ename.begins_with("Changed<") and ename.ends_with(">"):
			var inner_c := ename.substr(8, ename.length() - 9)
			var cdot := inner_c.rfind(".")
			var cfield := inner_c.substr(cdot + 1) if cdot >= 0 else inner_c
			var cowner := inner_c.substr(0, cdot) if cdot >= 0 else ""
			var cns := cowner.rfind(".")
			if cns >= 0:
				cowner = cowner.substr(cns + 1)
			_dispatch_gd_changed(node, cfield, fields, predicted, verified, cowner)
			continue
		var sig := ""
		var args := []
		if ENTITY_SIGNALS.has(ename):
			sig = ENTITY_SIGNALS[ename]
		elif ename.begins_with(SIGNALS):
			sig = ename.substr(SIGNALS.length())
			args = _signal_args_dict(fields)
		elif BODY_SIGNALS.has(ename):
			sig = BODY_SIGNALS[ename]
			var other := _node_of(fields.get("other", {}))
			if ename == "Box3D.JointBroke":
				args = [other, _convert_val(fields.get("force", Vector3.ZERO)), _convert_val(fields.get("torque", Vector3.ZERO))]
			else:
				if other == null:
					continue
				args = [other]
		if sig == "":
			continue
		if node.has_signal(sig):
			_emit_heard(node, sig, args, predicted, verified)
		elif _system_signals.has(sig):
			# A child component can declare the signal. The event targets its parent entity.
			_hear_systems(sig, node, args, predicted, verified)


func _dispatch_gd_changed(node: Node, field_name: String, fields: Dictionary, predicted: bool, verified: bool, owner_class: String = "") -> void:
	if not node.has_meta(&"_purr_changed"):
		return
	if owner_class != "":
		var chain := _chain_of(node, "")
		if not (owner_class in chain):
			return
	var handlers: Array = node.get_meta(&"_purr_changed")
	for h in handlers:
		if h.field != field_name:
			continue
		if h.verified and not verified:
			continue
		if not h.verified and not predicted:
			continue
		var fn: Callable = h.fn
		if not fn.is_valid():
			continue
		var argc := fn.get_argument_count()
		if argc == 0:
			fn.call()
		elif argc == 1:
			fn.call(_convert_val(fields.get("value")))
		else:
			fn.call(_convert_val(fields.get("old")), _convert_val(fields.get("value")))


## The game's C# that is no node's: its handlers of events no entity is named in, its static [ViewCall]s and the
## statics the match keeps. Asked through one object of the game's own assembly (csharp/PurrCSharpGlobals.cs), found
## once, so none of it waits on a simulated C# node being alive; null where the game has no C#.
const CSHARP_GLOBALS := "res://addons/purr/csharp/PurrCSharpGlobals.cs"
var _csharp_globals: Object
var _csharp_globals_found := false


func _csharp() -> Object:
	if not _csharp_globals_found:
		_csharp_globals_found = true
		if ClassDB.class_exists(&"CSharpScript") and ResourceLoader.exists(CSHARP_GLOBALS):
			var script := load(CSHARP_GLOBALS) as Script
			if script != null and script.can_instantiate():
				_csharp_globals = script.new()
	return _csharp_globals


func _dispatch_csharp_global(ename: String, fields: Dictionary, predicted: bool, verified: bool) -> void:
	var csharp := _csharp()
	if csharp != null:
		csharp.call(&"_PurrDispatchGlobalEvent", ename, fields, predicted, verified)


func _sync_csharp_statics(singletons: Dictionary) -> void:
	var csharp := _csharp()
	if csharp != null:
		csharp.call(&"_PurrSyncStatics", singletons)


func _run_view(ename: String, fields: Dictionary, predicted: bool, verified: bool) -> void:
	if _views_script == null or not _views_meta.has(ename):
		return
	var info: Dictionary = _views_meta[ename]
	var want_verified: bool = bool(info.get("verified", false))
	if want_verified and not verified:
		return
	if not want_verified and not predicted:
		return
	var self_ent = fields.get("self", {})
	var has_self: bool = typeof(self_ent) == TYPE_DICTIONARY and (int(self_ent.get("birth", 0)) != 0 or int(self_ent.get("lineage", 0)) != 0)
	var node := _node_of(self_ent) if has_self else null
	if has_self and node == null:
		return
	var args := [node]
	for p: String in info.get("params", []):
		args.append(_convert_val(fields.get(p)))
	_views_script.callv(info.fn, args)


func _convert_val(v):
	if typeof(v) == TYPE_DICTIONARY and v.size() == 2 and v.has("birth") and v.has("lineage"):
		return _node_of(v)
	if v is Array:
		var out := []
		out.resize(v.size())
		for idx in v.size():
			out[idx] = _convert_val(v[idx])
		return out
	if v is Dictionary:
		var out_d := {}
		for k in v:
			out_d[_convert_val(k)] = _convert_val(v[k])
		return out_d
	return v


func _signal_args_dict(fields: Dictionary) -> Array:
	var args := []
	for v in fields.values():
		args.append(_convert_val(v))
	return args


# An event's copies, as heard: the predicted one on `on`'s signal, the verified one on its verified copy, if asked for
func _hear_systems(sig: String, on: Object, args: Array, predicted: bool, verified: bool) -> void:
	var slots: Dictionary = _system_signals[sig]
	if on != null:
		if slots.has(on):
			_call_systems(slots[on], args, predicted, verified)
	else:
		for slot in slots:
			if slot is int:
				_call_systems(slots[slot], args, predicted, verified)


func _call_systems(handlers: Array, args: Array, predicted: bool, verified: bool) -> void:
	for handler in handlers:
		if (verified if handler[1] else predicted):
			handler[0].callv(args if handler[2] == args.size() else args.slice(args.size() - int(handler[2])))


func _emit_heard(on: Object, sig: String, args: Array, predicted: bool, verified: bool) -> void:
	if _system_signals.has(sig):
		_hear_systems(sig, on if on is Node and not on is SimulatedEvents else null, args, predicted, verified)
	if predicted:
		on.callv("emit_signal", [sig] + args)
	if verified:
		var copies := Simulated._World.verified_if_any(on)
		if copies != null and copies.has_user_signal(sig):
			copies.callv("emit_signal", [sig] + args)


func _node_of(e) -> Node:
	if typeof(e) != TYPE_DICTIONARY or not e.has("birth"):
		return null
	var key := "%d:%d" % [e.birth, e.lineage]
	var node = _by_entity.get(key)
	if node == null:
		node = _leaving_by_entity.get(key)
	return node if node != null and is_instance_valid(node) else null


var _chains := {}   # a script: the class names of it and its ancestors


# The classes a node's components are named for: its script's and those it extends
func _chain_of(node: Node, cls: String) -> Array:
	var script := node.get_script() as Script
	if script == null:
		return [cls] if cls != "" else []
	if not _chains.has(script):
		var names := []
		var s := script
		while s:
			var name := s.get_global_name()
			var cname := name if name != "" else s.resource_path.get_file().get_basename().to_pascal_case()
			if cname != "" and not (cname in names):
				names.append(cname)
			if cname != "":
				_class_scripts[cname] = s
			s = s.get_base_script()
		if cls != "" and not (cls in names):
			names.insert(0, cls)
		_chains[script] = names
	return _chains[script]


func _object_props_of(script: Script) -> Dictionary:
	if not _object_props.has(script):
		var objects := {}
		if script:
			for p in script.get_script_property_list():
				if p.type == TYPE_OBJECT:
					objects[StringName(p.name)] = true
					objects[p.name] = true
		_object_props[script] = objects
	return _object_props[script]


func _write_field(node: Node, fname: StringName, v) -> void:
	if node.has_method(&"_PurrSetField"):
		if typeof(v) == TYPE_DICTIONARY and v.size() == 2 and v.has("birth") and v.has("lineage"):
			node.call(&"_PurrSetEntityField", String(fname), int(v.birth), int(v.lineage), _node_of(v))
		else:
			node.call(&"_PurrSetField", String(fname), _convert_val(v))
		return
	var objects := _object_props_of(node.get_script())
	if objects.has(fname):
		if typeof(v) == TYPE_DICTIONARY and v.has("birth"):
			node.set(fname, _by_entity.get("%d:%d" % [v.birth, v.lineage]))
		return
	if v is Array:
		var cur = node.get(fname)
		if cur is Array:
			cur.assign(_convert_val(v))
			return
	if v is Dictionary:
		var cur_d = node.get(fname)
		if cur_d is Dictionary:
			cur_d.assign(_convert_val(v))
			return
	node.set(fname, v)


func _write_script_static(script: Script, fname: StringName, v) -> void:
	if v is Array:
		var cur = script.get(fname)
		if cur is Array:
			cur.assign(_convert_val(v))
			return
	if v is Dictionary:
		var cur_d = script.get(fname)
		if cur_d is Dictionary:
			cur_d.assign(_convert_val(v))
			return
	script.set(fname, _convert_val(v))


## Sends a pre-resolved command by its Purr name and entity identity (used by C# PurrGodotBridge)
func command_raw(cmd_name: String, birth: int, lineage: int, values: Array = []) -> bool:
	if simulation == null or schema == null:
		push_error("Purr: can't send `%s`. The game isn't running: %s" % [cmd_name, error if error != "" else "it hasn't started yet"])
		return false
	if not simulation.send_command(cmd_name, birth, lineage, values):
		push_error(simulation.last_error())
		return false
	return true


## Sends a simulated command to a node, with `values` as its parameters in order. Prefer `Simulated.send_command`.
func command(node: Node, method: StringName, values: Array = []) -> bool:
	if simulation == null or schema == null:
		push_error("Purr: can't send `%s`. The game isn't running: %s" % [method, error if error != "" else "it hasn't started yet"])
		return false
	if not ("entity" in node) or node.entity.is_empty():
		push_error("Purr: can't send %s's `%s`. The node isn't in the match yet." % [node.name, method])
		return false
	# The script's own command, or the nearest one it inherits (`extends Enemy`)
	var script := node.get_script() as Script
	var cls: String = script.get_global_name() if script else ""
	var cmd_name := ""
	while script and cmd_name == "":
		var cname := script.get_global_name()
		if cname == "":
			cname = script.resource_path.get_file().get_basename().to_pascal_case()
		var candidate := "%s_%s" % [cname, method]
		var type := schema.type_named(candidate)
		if type >= 0 and schema.type_at(type).get("kind", "") == "command":
			cmd_name = candidate
		script = script.get_base_script()
	if cmd_name == "":
		push_error("Purr: %s has no command `%s`. Declare it in `_ready` with `Simulated.command(%s).with_sender()` or `.with_ownership()`, then build again." % [cls, method, method])
		return false
	var encoded_values := []
	encoded_values.resize(values.size())
	for i in values.size():
		var v = values[i]
		var enc = _encode_cmd_val(v, cls, method)
		if enc is Dictionary and enc.has("_purr_err"):
			return false
		encoded_values[i] = enc
	if not simulation.send_command(cmd_name, node.entity.birth, node.entity.lineage, encoded_values):
		push_error(simulation.last_error())
		return false
	return true


func _encode_cmd_val(v, cls: String, method: StringName):
	if v is Node:
		if "entity" in v and v.alive:
			return v.entity
		push_error("Purr: can't send %s's `%s` with %s. That node isn't in the match." % [cls, method, v.name])
		return {"_purr_err": true}
	if v is Array:
		var out := []
		out.resize(v.size())
		for j in v.size():
			var item = _encode_cmd_val(v[j], cls, method)
			if item is Dictionary and item.has("_purr_err"):
				return item
			out[j] = item
		return out
	return v


func _reset_clock() -> void:
	clock = {"scaled": false, "time_scale": 1.0, "delta_time": 0.0, "time": 0.0, "fixed_time": 0.0, "level_at": 0.0}


# What to delete when the project holds the addon's extension more than once (a copy unpacked into
# res://addons/purr/purr/, say): Godot loads both and refuses the second's classes, with an error for each. "" for one.
static func other_copies() -> String:
	var listed := FileAccess.get_file_as_string("res://.godot/extension_list.cfg").split("\n", false)
	var others := PackedStringArray()
	for path in listed:
		path = path.strip_edges()
		# (by its folder: a dedicated server's build brings every file a reached script names whole)
		if path.get_file() == "purr.gdextension" and path.get_base_dir() != "res://addons/purr":
			others.append(path.get_base_dir())
	if others.is_empty():
		return ""
	return ("Purr: the project holds the Cheetah addon more than once, so Godot loads its extension twice (the errors that " +
		"try to register PurrSimulation and its methods again). Keep res://addons/purr and delete %s, " +
		"then restart the editor.") % ", ".join(others)


# ---------------------------------------------------------------------------
# Workers: the game's `[Embed] local worker`s, long work on its worker threads that this machine's code waits for.
# GDScript's `Simulated.worker` and `Simulated.start_worker` (runtime/simulated_task.gd) and C#'s `[Worker]` methods
# start one here (notes/godot/workers.md).

var _work_done := {}       # a work's number: what to call when it stops being pending (work_start)
var _worker_places := {}   # a worker's name: its number in the running game, until another build of it is loaded


## Whether the running game has the worker `worker` (the name its code has in the game: `<Class>_<function>`).
func has_worker(worker: String) -> bool:
	return _worker_place(worker) >= 0


func _worker_place(worker: String) -> int:
	if simulation == null or not simulation.is_running():
		return -1
	var place: int = _worker_places.get(worker, -1)
	if place < 0:
		place = simulation.worker(worker)
		if place >= 0:
			_worker_places[worker] = place
	return place


## Starts the worker `worker` at `priority` (0 normal, 1 urgent, 2 background) with `values`, one for each of its
## parameters in their order: the work's number, or 0 where the game has no such worker, or didn't take the values
## (an error says which and why). `done.call(state, value)` is called once, in the frame the work stops being pending, after
## that frame's ticks and before its views and handlers: 2 with what the worker returned, 3 for values the game's build
## refused, 4 for work the game dropped (it stopped, or another build of it was loaded). The work is ended by then.
func work_start(worker: String, priority: int, values: Array, done: Callable) -> int:
	var place := _worker_place(worker)
	if place < 0:
		return 0
	var work: int = simulation.work(place, priority, values)
	if work != 0:
		_work_done[work] = done
	else:
		push_error(simulation.last_error())
	return work


## Abandons `work`: its `done` is never called, and its worker's result is thrown away.
func work_end(work: int) -> void:
	if _work_done.erase(work) and simulation != null:
		simulation.work_end(work)


## Another priority (0 normal, 1 urgent, 2 background) for `work` while it waits for a thread.
func work_priority(work: int, priority: int) -> void:
	if _work_done.has(work) and simulation != null:
		simulation.work_priority(work, priority)


# Each work that stopped being pending since the last frame, said to what waits for it. Only called while something
# does: a frame with no work asks the game nothing.
func _finish_work() -> void:
	while simulation != null and not _work_done.is_empty():
		var work: int = simulation.work_next()
		if work == 0:
			return
		var result: Array = simulation.work_result(work)
		simulation.work_end(work)
		var done = _work_done.get(work)
		if done == null:
			continue
		_work_done.erase(work)
		var state := int(result[0])
		if (done as Callable).is_valid():   # what waited may be gone with its node
			(done as Callable).call(state if state == 2 or state == 3 else 4, result[1] if state == 2 else null)


# The game stopped: what still waits hears that its work was dropped
func _drop_work() -> void:
	_worker_places.clear()
	var waiting := _work_done
	_work_done = {}
	for work in waiting:
		var done: Callable = waiting[work]
		if done.is_valid():
			done.call(4, null)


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
	# On Web, WASM compiles asynchronously after open(); parse the schema once Purr.exports() becomes ready
	if schema == null:
		var late_schema: String = simulation.schema()
		if late_schema != "":
			schema = PurrSchema.parse(late_schema)
			if schema != null:
				_sync_view_want()
	# An autoload is ready before the main scene is there: find nodes and configure view_want before the first frame
	if _folder != "" and _scene_ready():
		_find_nodes(_folder)
		_folder = ""
		_sync_view_want()
	var want_all := (_nodes.is_empty() and _scenes.is_empty()) or frame_shown.get_connections().size() > 0
	if want_all != _want_all_last:
		_sync_view_want()
	if _levels.size() > 1:
		_scene_changed_by_hand()
	var viewport := get_viewport()
	var size := viewport.get_visible_rect().size
	var mouse := viewport.get_mouse_position()
	if _console and _console.opened:
		simulation.input_mouse(0, 0, 0, false)
		simulation.input_gamepad(false, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0)
	else:
		simulation.input_mouse(mouse.x, mouse.y, Input.get_mouse_button_mask(), Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
		if _screen_script != null:
			_sample_screen(viewport, mouse)
		_send_gamepad()
	if _network:
		_network.before_frame(simulation)
	simulation.frame(delta, size.x, size.y)
	if _network:
		_network.after_frame(simulation)
	_authentication.frame()
	_status_dirty = true
	var step: Array = simulation.view_step()
	if step.is_empty() or not bool(step[0]):
		_fail(simulation.last_error())
		simulation.close()
		_drop_work()
		return
	if step[19] != null:
		_drain_log_records(step[19])
	if not _work_done.is_empty():
		_finish_work()
	if packet == null:
		packet = PurrPacket.new()
	packet._set_header(simulation, schema, int(step[2]), int(step[3]), float(step[4]), bool(step[5]))
	if bool(step[1]):
		_apply_step(step)
	if int(step[23]) != _disconnects:
		_hear_disconnects(int(step[23]))
	for slot in _frame_views:
		for view in _frame_views[slot]:
			if view[1]:
				view[0].call(delta)
			else:
				view[0].call()
	if frame_shown.get_connections().size() > 0:
		frame_shown.emit(packet)
	if bool(step[7]):
		get_tree().quit()


# Each match gone from since the last frame (one left for another it started or joined isn't counted). One that
# ended in a frame where another began (a leave, then a start) is heard as left
func _hear_disconnects(count: int) -> void:
	for left in count - _disconnects - 1:
		disconnected.emit(Session.Reason.LEFT, "")
	_disconnects = count
	if count > 0:
		var now := status
		var out: bool = int(now.get("state", 0)) == 0
		disconnected.emit(int(now.get("reason", 0)) if out else int(Session.Reason.LEFT), str(now.get("message", "")) if out else "")


# The gamepad the match has: the first device Godot's joypad events came from, its axes raw (an action's deadzone is
# the match's to apply, as Godot's Input does) and its buttons as Godot numbers them. Taken from the events, as keys
# are, so a pad Godot's Input is handed (parse_input_event) counts as one plugged in
var _pad := -1
var _pad_axes := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var _pad_buttons := 0
var _pad_sent := false
# The keys the match was told are down: Godot sends no release for a key let go in another window
var _keys_down := {}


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


## The keys the match holds down, as [physical keycode, location] pairs.
func held_keys() -> Array:
	return _keys_down.keys()


var _console: Variant


func _input(event: InputEvent) -> void:
	if simulation == null:
		return
	if OS.is_debug_build() and event is InputEventKey:
		var stroke := event as InputEventKey
		var toggle := stroke.physical_keycode == KEY_QUOTELEFT and stroke.pressed and not stroke.echo
		var shortcut := stroke.physical_keycode >= KEY_F1 and stroke.physical_keycode <= KEY_F12 and stroke.pressed
		if not _console and (toggle or (shortcut and FileAccess.file_exists("user://cheetah-console-v1.txt"))):
			_console = load("res://addons/purr/runtime/dev_console.gd").new()
			add_child(_console)
			_console.setup(simulation)
		if shortcut and _console and not _console.opened and _console.shortcut(stroke):
			get_viewport().set_input_as_handled()
			return
		if toggle:
			_console.toggle()
			for held: Array in _keys_down:
				simulation.input_key(held[0], held[1], false)
			_keys_down.clear()
			get_viewport().set_input_as_handled()
			return
	if _console and _console.opened:
		if _console.call("capture", event):
			get_viewport().set_input_as_handled()
		return
	if _joypad(event):
		return
	var key := event as InputEventKey
	if key:
		if not key.echo and simulation.input_key(key.physical_keycode, key.location, key.pressed):
			if key.pressed:
				_keys_down[[key.physical_keycode, key.location]] = true
			else:
				_keys_down.erase([key.physical_keycode, key.location])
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
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# A key let go in another window never sends its release here: let go of every key the match holds
		if simulation != null:
			for key: Array in _keys_down:
				simulation.input_key(key[0], key[1], false)
		_keys_down.clear()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_RESUMED:
		if simulation != null:
			simulation.background(what == NOTIFICATION_APPLICATION_PAUSED)
	elif what == NOTIFICATION_PREDELETE:
		_restore_authored_nodes()
		if EngineDebugger.has_profiler(PurrProfile.NAME):
			EngineDebugger.unregister_profiler(PurrProfile.NAME)
		if _monitors:
			_monitors.remove()
		_finder.stop()
		if _network:
			_network.close()
		_work_done.clear()   # the game is going with the runner: nothing that waits for a worker is run again
		if simulation != null:
			simulation.close()
			simulation.free()
			simulation = null
		_reset_clock()


## Reads the live match clock for Godot C# plain code (`PurrGodotBridge`).
func match_clock_value(which: String) -> Variant:
	match which:
		"time_scale": return Match.time_scale
		"delta_time": return Match.delta_time
		"fixed_delta_time", "unscaled_delta_time", "dt": return Match.fixed_delta_time
		"time": return Match.time
		"fixed_time": return Match.fixed_time
		"unscaled_time", "t": return Match.unscaled_time
		"time_since_level_load": return Match.time_since_level_load
		"tick": return Match.tick
	return 0.0


## A request of local code's Session: start, join a room, open the match to others, leave
func request(kind: Request, text := "", number := 0) -> bool:
	if simulation == null or not simulation.request(kind, text, number):
		push_error(simulation.last_error() if simulation else "Purr: the game isn't running")
		return false
	if kind == Request.JOIN:
		_joined_room = text
	elif kind == Request.START or kind == Request.CONNECT or kind == Request.LEAVE or kind == Request.END:
		_joined_room = ""
	return true


## Turns the desync check on or off.
func set_desync_check(on: bool) -> void:
	if simulation != null:
		simulation.desync_check(on)


## Saves the match in memory and returns its bytes, or nothing if it can't.
func save_checkpoint() -> PackedByteArray:
	return simulation.save_checkpoint() if simulation != null else PackedByteArray()


## Restores the match from the bytes of `save_checkpoint()`. Works after code changes too.
func load_checkpoint(bytes: PackedByteArray) -> bool:
	return simulation != null and not bytes.is_empty() and simulation.load_checkpoint(bytes)


## Keeps the last `seconds` of ticks for time travel and recording. 0 turns it off.
func set_time_travel(seconds: float) -> void:
	if simulation != null:
		simulation.travel_keep(seconds)


## Pauses the match or recording, to look at earlier ticks.
func pause() -> bool:
	return simulation != null and simulation.pause(true)


## Resumes the match from its latest tick, or the recording.
func resume() -> bool:
	return simulation != null and simulation.pause(false)


## While paused, moves one tick forward.
func step() -> bool:
	return simulation != null and simulation.step_tick()


## While paused or replaying, shows the world after `tick` ticks.
func show_tick(tick: int) -> bool:
	return simulation != null and simulation.show_tick(tick)


## While paused on an earlier tick, continues the match from there.
func continue_from_here() -> bool:
	return simulation != null and simulation.continue_from_here()


## Returns the match recording (`.purrrec`), or nothing if there is none.
func recording() -> PackedByteArray:
	return simulation.recording() if simulation != null else PackedByteArray()


## Saves the match recording to `path` (e.g. `user://match.purrrec`).
func save_recording(path: String) -> bool:
	var bytes := recording()
	if bytes.is_empty():
		return false
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	return true


## Replays a `.purrrec` recording from its first tick, paused.
func replay(bytes: PackedByteArray) -> bool:
	return simulation != null and simulation.replay(bytes)


## Stops the replay and returns to the match.
func end_replay() -> void:
	if simulation != null:
		simulation.replay_end()


## The time travel state: `{ state, first, kept, last, shown, tick_rate, paused, replaying, playing, hash, ... }`.
func travel() -> Dictionary:
	return simulation.travel_status() if simulation != null else {}


## The full state at the shown tick, for debuggers and inspectors.
func inspect_packet() -> PackedByteArray:
	return simulation.inspect_packet() if simulation != null else PackedByteArray()


func _drain_log() -> void:
	_drain_log_records(simulation.take_log())


func _drain_log_records(records: Array) -> void:
	for record in records:
		var kind: int = record.kind
		var text: String = record.text
		if kind == Log.PLACE:
			continue
		match kind:
			Log.GAME: print(text)
			Log.PROBLEM: push_error("Purr: " + text)
			Log.NOTICE: push_warning("Purr: " + text)
			_: pass   # a reload, or a match started over by one: nothing to fix, so nothing said
		if kind == Log.RELOADED or kind == Log.STARTED_OVER:
			_reset_clock()
			_worker_places.clear()   # another build numbers its workers anew
			Simulated._forget_workers()
			# A newer build swapped in while the game runs (a save in the editor builds it): its types may be laid out anew
			var again := PurrSchema.parse(simulation.schema())
			if again != null:
				schema = again
			# ...and its list of the main scene's nodes, which a save of the scene changes (Godot_Refill spawns the nodes
			# added, and destroys those removed)
			if _scene_root != null:
				_find_nodes(game_folder())
			_sync_view_want()
		logged.emit(kind, text)
