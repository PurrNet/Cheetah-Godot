## The signals connected in Godot's editor (the Node dock) to code that changes the match.
##
## A signal the editor connects runs its function on this machine alone, as one `button.pressed.connect(refill)` connects:
## what it changed would be this machine's copy, until the next tick took it back. A script that connects one is told at
## its line (PGD0099, PCS0506); a connection a scene has is on no line of a script, so the build looks for those here and
## says each at its scene. Unity's Inspector is read the same (compiler/cli/unity_wired.inc).
@tool
extends RefCounted

static var _read := {}   # each scene's [its time, the functions its connections name], so that a build reads what changed


## What is wrong with the scenes' connections, as the build's diagnostics. `names`: the functions worth a look (a set);
## `problem`: what is wrong with one, called with (the script it is on, the function, the signal, whether the signal is that
## same node's), or "" for nothing
static func problems(scenes: Array, names: Dictionary, code: String, problem: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if names.is_empty():
		return out
	for path: String in scenes:
		if not _methods(path).any(func(method: String) -> bool: return names.has(method)):
			continue
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var state := packed.get_state()
		for i in state.get_connection_count():
			var method := str(state.get_connection_method(i))
			if not names.has(method):
				continue
			var from := state.get_connection_source(i)
			var to := state.get_connection_target(i)
			var said: String = problem.call(script_of(state, to), method, str(state.get_connection_signal(i)), from == to)
			if said != "":
				var node := _plain(from)
				out.append({"file": path, "line": 0, "col": 0, "severity": "error", "code": code, "notes": [],
					"message": "%s's signal `%s` is connected in the editor to %s" % [
						node if node != "." else str(state.get_node_name(0)), state.get_connection_signal(i), said]})
	return out


# The functions a scene's connections name. Read from its text, since loading every scene of a project is slow
static func _methods(path: String) -> Array:
	var time := FileAccess.get_modified_time(path)
	if _read.has(path) and _read[path][0] == time:
		return _read[path][1]
	var out := []
	var text := FileAccess.get_file_as_string(path)
	var at := text.find("\n[connection ")
	while at >= 0:
		var end := text.find("\n", at + 1)
		var line := text.substr(at, (end if end >= 0 else text.length()) - at)
		if line.contains(" method=\""):
			out.append(line.get_slice(" method=\"", 1).get_slice("\"", 0))
		at = text.find("\n[connection ", at + 1)
	_read[path] = [time, out]
	return out


## The script of a scene's node as the scene saves it: its own, or its scene's where it is an instance of one or in one.
## "" for none
static func script_of(state: SceneState, node: NodePath) -> String:
	var path := _plain(node)
	var holder := -1      # The nearest at or above it the scene lists...
	var holding := ""
	for i in state.get_node_count():
		var at := _plain(state.get_node_path(i))
		if at == path:
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i, p) == &"script":
					var script := state.get_node_property_value(i, p) as Script
					return script.resource_path if script != null else ""
		if state.get_node_instance(i) != null and (at == path or at == "." or path.begins_with(at + "/")) \
				and (holder < 0 or at.length() > holding.length() or holding == "."):
			holder = i
			holding = at
	if holder < 0:
		return ""
	# ...whose own scene has it
	var inside := "." if holding == path else path if holding == "." else path.substr(holding.length() + 1)
	return script_of(state.get_node_instance(holder).get_state(), NodePath(inside))


static func _plain(node: NodePath) -> String:
	return str(node).trim_prefix("./")
