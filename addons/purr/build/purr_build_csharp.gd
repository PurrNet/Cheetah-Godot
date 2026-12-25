## Lowers a Godot 4 .NET project's C# simulated scripts to Purr via `purr-cs --host godot`,
## bakes `main.tscn` and referenced `PackedScene`s into `scene.purr` + `godot.json`, and writes
## `game.purr` and `game.purr.map` so PurrBuild and PurrRunner work end-to-end.
@tool
class_name PurrBuildCSharp
extends RefCounted

const CS_SIMULATED := "(?m):\\s*(SimulatedIdentity|SimulatedIdentity2D|SimulatedComponent|SimulatedRigidBody3D|SimulatedVehicleBody3D|SimulatedStaticBody3D|SimulatedAnimatableBody3D|SimulatedCharacterBody3D|SimulatedArea3D|SimulatedRigidBody2D|SimulatedStaticBody2D|SimulatedAnimatableBody2D|SimulatedCharacterBody2D|SimulatedArea2D)\\b|\\[(Simulate|On<|Command|View|Native|Worker)\\b"

var diagnostics: Array[Dictionary] = []
var output := ""


## Locates the purr-cs executable or DLL: Editor Settings > Cheetah > Purr CS Path, PURR_CS env,
## beside purr_path (every purr archive has bin/purr-cs.dll), or on PATH. Returns "" when not found.
static func find_purr_cs(purr_path: String) -> String:
	if Engine.is_editor_hint() and EditorInterface.get_editor_settings().has_setting("cheetah/purr_cs_path"):
		var set: String = EditorInterface.get_editor_settings().get_setting("cheetah/purr_cs_path")
		if set != "" and FileAccess.file_exists(set):
			return set
	var env := OS.get_environment("PURR_CS")
	if env != "" and FileAccess.file_exists(env):
		return env
	var exe := "purr-cs.exe" if OS.get_name() == "Windows" else "purr-cs"
	if purr_path != "":
		var beside := purr_path.get_base_dir()
		for cand in [beside.path_join(exe), beside.path_join("purr-cs.dll")]:
			if FileAccess.file_exists(cand):
				return cand
	for dir in OS.get_environment("PATH").split(";" if OS.get_name() == "Windows" else ":", false):
		var p := dir.path_join(exe)
		if FileAccess.file_exists(p):
			return p
	return ""


## What to do when purr-cs isn't found for the purr at `purr_path`: where it's looked for, and how to get it
static func missing_purr_cs(purr_path: String) -> String:
	var where := ("beside purr in " + purr_path.get_base_dir()) if purr_path != "" else "beside purr"
	return ("Purr: purr-cs, which lowers simulated C#, isn't %s: every purr archive has it there as bin/purr-cs.dll, run with "
		+ "your .NET SDK's dotnet. A purr without it is an older one: update the addon (PurrNet Packages) so it fetches its own "
		+ "purr, or point Editor Settings > Cheetah > Purr Path at a newer purr. Or name a purr-cs.dll yourself: Editor Settings "
		+ "> Cheetah > Purr CS Path in the editor, the PURR_CS environment variable outside it.") % where


## Returns all project .cs files (outside addons/, .godot/, bin/, obj/) that contain simulated code.
static func find_scripts(dir := "res://") -> PackedStringArray:
	var out := PackedStringArray()
	var re := RegEx.create_from_string(CS_SIMULATED)
	_walk_cs(dir, re, out)
	return out


static func _walk_cs(dir: String, re: RegEx, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		if sub.begins_with(".") or sub == "bin" or sub == "obj" or (dir == "res://" and sub == "addons") or d.is_link(sub):
			continue
		_walk_cs(dir.path_join(sub), re, out)
	for file in d.get_files():
		if file.get_extension() == "cs":
			var path := dir.path_join(file)
			if re == null or re.search(FileAccess.get_file_as_string(path)):
				out.append(path)


## Locates the real GodotSharp.dll for this Godot 4 .NET project so purr-cs compiles plain Godot UI/view scripts
## against the real Godot API instead of minimal stubs.
static func _find_godot_sharp(root: String) -> String:
	var cands := [
		root.path_join(".godot/mono/temp/bin/Debug/GodotSharp.dll"),
		root.path_join(".godot/mono/temp/bin/ExportDebug/GodotSharp.dll"),
		root.path_join(".godot/mono/temp/bin/Release/GodotSharp.dll"),
		OS.get_executable_path().get_base_dir().path_join("GodotSharp/Api/Debug/GodotSharp.dll"),
		OS.get_executable_path().get_base_dir().path_join("GodotSharp/Api/Release/GodotSharp.dll"),
	]
	for p in cands:
		if FileAccess.file_exists(p):
			return p
	return ""


## The assembly Godot builds from the project's C# and loads: Project Settings > Dotnet > Project > Assembly Name,
## the project's own `.csproj` where that is empty, then the project's name (as Godot names the solution it makes)
static func assembly_name(root: String) -> String:
	var set_name := str(ProjectSettings.get_setting("dotnet/project/assembly_name", ""))
	if set_name != "":
		return set_name
	var projects := PackedStringArray()
	for file in DirAccess.get_files_at(root):
		if file.get_extension() == "csproj":
			projects.append(file.get_basename())
	if projects.size() == 1:
		# Its <AssemblyName>, which names the assembly over the file's name
		var text := FileAccess.get_file_as_string(root.path_join(projects[0] + ".csproj"))
		var named := RegEx.create_from_string("<AssemblyName>\\s*([^<]*?)\\s*</AssemblyName>").search(text)
		if named != null and named.get_string(1) != "" and not named.get_string(1).contains("$("):
			return named.get_string(1)
		return projects[0]
	return str(ProjectSettings.get_setting("application/config/name", ""))


## Locates the project's built PurrNet.Cheetah.Godot.Api.dll (compiled against the real GodotSharp.dll).
static func _find_godot_api(root: String) -> String:
	var cands := [
		root.path_join(".godot/mono/temp/bin/Debug/PurrNet.Cheetah.Godot.Api.dll"),
		root.path_join("addons/purr/csharp/bin/Debug/net8.0/PurrNet.Cheetah.Godot.Api.dll"),
		root.path_join("addons/purr/csharp/bin/Release/net8.0/PurrNet.Cheetah.Godot.Api.dll"),
	]
	for p in cands:
		if FileAccess.file_exists(p):
			return p
	return ""


# Roslyn runs on a worker on external saves. The main thread resolves editor settings first
# and reads the scene only after the subprocess has completed.
## `purr_path` is the purr it goes with, named in the message when purr-cs is missing (passed in: this script names no
## PurrBuild, which names it, so neither is kept alive by the other at exit)
func compile_scripts(purr_cs: String, purr_path: String, out_dir: String, src_dir: String) -> bool:
	diagnostics.clear()
	output = ""
	if purr_cs == "":
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": missing_purr_cs(purr_path), "notes": []})
		return false
	var root := ProjectSettings.globalize_path("res://")
	var src_abs := ProjectSettings.globalize_path(src_dir)
	var out_abs := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(src_abs)
	DirAccess.make_dir_recursive_absolute(out_abs)
	var game_purr := src_abs.path_join("game.purr")
	var line_map := src_abs.path_join("game.purr.map")
	var manifest_path := out_abs.path_join("godot_csharp.json")
	var args := PackedStringArray()
	var cmd := purr_cs
	if purr_cs.ends_with(".dll"):
		cmd = "dotnet"
		args.append(purr_cs)
	args.append_array(PackedStringArray([
		"--host", "godot",
		root,
		"-o", game_purr,
		"--line-map", line_map,
		"--godot-manifest", manifest_path,
	]))
	# The scripts are lowered as the assembly Godot loads: a [ViewCall]'s number says its assembly, its class and its
	# name, and the part the C# build writes of the class has the same only when the two are one assembly
	var assembly := assembly_name(root)
	if assembly != "":
		args.append_array(PackedStringArray(["--assembly", assembly]))
	var sharp := _find_godot_sharp(root)
	if sharp != "":
		args.append_array(PackedStringArray(["--godot-sharp", sharp]))
	var api := _find_godot_api(root)
	if api != "":
		args.append_array(PackedStringArray(["--godot-api", api]))
	var res := PurrBuild.Said.run(cmd, args)
	# The archive's purr-cs.dll is compiled ahead for its system, and a `dotnet` of another CPU (an Arm Windows' own,
	# beside an x64 purr) refuses to load it: that one runs the same as IL
	var any := purr_cs.get_base_dir().path_join("purr-cs-any/purr-cs.dll")
	if res.code != 0 and res.output.contains("Could not load file or assembly 'purr-cs") and FileAccess.file_exists(any):
		args[0] = any
		res = PurrBuild.Said.run(cmd, args)
	return _compiler_result(res, cmd)


func _compiler_result(res: Dictionary, cmd: String) -> bool:
	output = res.output
	for said in res.messages:
		diagnostics.append(PurrBuild.Said.problem(said, false))
	if res.code == -1:
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: couldn't start %s to compile C# scripts. purr-cs runs on .NET 8 or newer: install the .NET SDK (as Godot's C# needs), make sure `dotnet` is on PATH, restart Godot and build again." % cmd, "notes": []})
		return false
	if res.code != 0:
		if not diagnostics.any(func(d: Dictionary) -> bool: return d.severity == "error"):
			diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
				"message": "Purr: purr-cs failed with code %d:\n%s" % [res.code, output.strip_edges()], "notes": []})
		return false
	return true


func bake(out_dir: String, src_dir: String) -> bool:
	var game_purr := src_dir.path_join("game.purr")
	var scene_purr := src_dir.path_join("scene.purr")
	var manifest_path := out_dir.path_join("godot_csharp.json")
	# purr adds the built-in packages the match names; an older version of the addon listed them here
	if FileAccess.file_exists(src_dir.path_join("purr.packages")):
		DirAccess.remove_absolute(src_dir.path_join("purr.packages"))
	var manifest: Dictionary = {}
	if FileAccess.file_exists(manifest_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if typeof(parsed) == TYPE_DICTIONARY:
			manifest = parsed
	var game_text := FileAccess.get_file_as_string(game_purr) if FileAccess.file_exists(game_purr) else ""
	_scene_values.clear()
	_level_text = ""
	_src_dir = src_dir
	_node_ids.clear()
	_ids_taken.clear()
	var said := _errors()
	var godot_json := _bake_scenes(manifest, game_text, scene_purr)
	if _errors() > said:
		return false
	# A project containing only native methods has no simulation scene to bake.
	if (game_text.contains("[Native]") or game_text.contains("local worker ")) and not FileAccess.file_exists(scene_purr) and not RegEx.create_from_string("(?m)^scene\\s+").search(game_text):
		if not _write_out(scene_purr, "scene Main { }\n"):
			return false
	var fitted := with_scene_values(_level_text if _level_text != "" else game_text, _scene_values)
	if fitted != game_text:
		if not _write_out(game_purr, fitted):
			return false
	godot_json["physics"] = str(manifest.get("physics", "none"))
	if manifest.has("identities"):
		godot_json["identities"] = manifest["identities"]
	# What the runner works out of the player's camera and pointer each frame (Lowerer.Identity.Screen.Godot)
	if manifest.has("screen"):
		godot_json["screen"] = manifest["screen"]

	return _write_out(out_dir.path_join("godot.json"), JSON.stringify(godot_json, "  "))


func _errors() -> int:
	return diagnostics.filter(func(d: Dictionary) -> bool: return d.severity == "error").size()


# Writes one of the build's files; where it can't, says which and why (the build then stops, rather than going on with
# the last one). One whose bytes are `text`'s is left alone: purr knows an unchanged game by its files' times
func _write_out(path: String, text: String) -> bool:
	if FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == text.to_utf8_buffer():
		return true
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: couldn't write %s (%s). Close what has it open, and build again." % [path, error_string(FileAccess.get_open_error())], "notes": []})
		return false
	f.store_string(text)
	var err := f.get_error()
	f.close()
	if err != OK:
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: couldn't write all of %s (%s). Check the disk has room, and build again." % [path, error_string(err)], "notes": []})
		return false
	return true


const SCENE_MARK := " // @scene "

# What the Inspector sets on the root of each scene code makes: "<scene's index> <class>" -> its fields, as Purr
var _scene_values := {}


# Capture the local pose before the runner attaches the node to its parent.
func _scene_pose(index: int, root: Node) -> void:
	if root is Node2D or root is Node3D:
		_scene_values["%d @position" % index] = root.position
		_scene_values["%d @rotation" % index] = root.rotation if root is Node2D else root.quaternion


# A C# game's text with what each scene's root has in the Inspector where code makes one. Lowerer.Godot.Nodes.cs writes
# `Bullet GodotScene1_Bullet() { return Bullet { }; } // @scene 1 Bullet`, a line this writes whole, again and again.
static func with_scene_values(text: String, values: Dictionary) -> String:
	if not text.contains(SCENE_MARK):
		return text
	var lines := text.split("\n")
	for i in lines.size():
		var at := lines[i].find(SCENE_MARK)
		if at < 0:
			continue
		var of := lines[i].substr(at + SCENE_MARK.length()).strip_edges()
		var made := of.split(" ")
		if made.size() == 3:
			# A typed root pose helper. Keep its standalone default for an unresolved scene.
			var key := made[0] + " " + made[1]
			if values.has(key):
				lines[i] = "%s GodotScene%s__%s() { return %s; }%s%s" % [made[2], made[0], made[1].trim_prefix("@"),
					_purr_literal(values[key], -1), SCENE_MARK, of]
			continue
		lines[i] = "%s GodotScene%s_%s() { return %s; }%s%s" % [made[1], made[0], made[1].replace(".", "_"),
			_component(made[1], values.get(of, {})), SCENE_MARK, of]
	return "\n".join(lines)


static func _component(name: String, fields: Dictionary) -> String:
	var parts := PackedStringArray()
	for field in fields:
		parts.append("%s = %s" % [field, fields[field]])
	return "%s { %s }" % [name, ", ".join(parts)] if not parts.is_empty() else "%s { }" % name


# ---------------------------------------------------------------------------
# Scene-tree & PackedScene baking for Godot C# SimulatedIdentity nodes

# A simulated node's components, its class's and each it derives from (the first one first): each one's name, what the
# Inspector sets of its fields as Purr (`fields`), the nodes dragged into them (`links`: a node, or an Array), the
# PackedScenes (`scenes`: their paths), and what it requires
static func _chain_components(node: Node, ident: Dictionary, by_name: Dictionary, shapes: Array) -> Array:
	var has := {}
	for p in node.get_property_list():
		if (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 or (int(p.usage) & PROPERTY_USAGE_STORAGE) != 0:
			has[str(p.name)] = true
	var out := []
	var seen := {}
	var of := ident
	while not of.is_empty():
		var fields := {}
		var links := {}
		var empty_slots := []
		var scenes := {}
		for f in of.get("fields", []):
			if typeof(f) != TYPE_DICTIONARY or not has.has(str(f.get("name", ""))):
				continue
			var name: String = f.name
			var val = node.get(name)
			if str(f.get("kind", "")) == "unity" and val is PackedScene and val.resource_path != "":
				scenes[name] = val.resource_path
			if str(f.get("kind", "")) != "state":
				continue
			if val == null and f.get("serialized", false):
				var shape := int(f.get("shape", -1))
				if shape >= 0 and shape < shapes.size() and shapes[shape].get("form", "") == "entity":
					empty_slots.append(name)
			# An array of nodes may have empty slots: each is the null entity, so the others keep their index
			if val is Node or val is Array and val.any(func(v) -> bool: return v is Node) and val.all(func(v) -> bool: return v is Node or v == null):
				links[name] = val
				continue
			var lit := _purr_literal(val, int(f.get("shape", -1)), shapes)
			if lit != "":
				fields[name] = lit
		# The collision shapes its code finds by a path, `GetNode<CollisionShape3D>("Door")` (Lowerer.Godot.Shapes.cs)
		var lost := []
		for s: Dictionary in of.get("shapes", []):
			var found := node.get_node_or_null(NodePath(str(s.path)))
			if found is CollisionShape3D or found is CollisionShape2D or found is CollisionPolygon2D:
				links[str(s.name)] = found
			else:
				lost.append(s)
		out.push_front({"class": str(of.get("name", "")), "fields": fields, "links": links, "scenes": scenes, "requires": of.get("requires", [])})
		if not empty_slots.is_empty():
			out[0]["empty_slots"] = empty_slots
		if not lost.is_empty():
			out[0]["lost_shapes"] = lost
		var base := str(of.get("base", ""))
		if base == "" or seen.has(base):
			break
		seen[base] = true
		of = by_name.get(base, by_name.get(base.get_slice(".", base.get_slice_count(".") - 1), {}))
	return out


func _check_unresolved_links(packed: PackedScene, nodes: Array) -> void:
	var slots := {}
	for n in nodes:
		for holder in [n] + n.get("components", []):
			for comp in holder.chain_comps:
				for name in comp.get("empty_slots", []):
					if not slots.has(holder.path):
						slots[holder.path] = {}
					slots[holder.path][name] = comp["class"]
	if slots.is_empty():
		return
	for link in _build().unresolved_links(packed, slots):
		var owner: String = slots[link.path][link.field]
		diagnostics.append({"file": packed.resource_path, "line": 0, "col": 0, "severity": "error", "code": "PGD0106",
			"message": PurrLower.unresolved_link_message(owner, link.field, link.path, link.target), "notes": []})


func _bake_scenes(manifest: Dictionary, game_text: String, scene_purr_path: String) -> Dictionary:
	var main_path: String = ProjectSettings.get_setting("application/run/main_scene", "")
	var godot_json := {
		"scene": main_path,
		"host": "godot-csharp",
		"nodes": [],
		"scenes": [],
		"components": [],
		"views": {},
		"events": [],
	}
	var idents_root = manifest.get("identities", {})
	var ident_list: Array = idents_root.get("identities", []) if typeof(idents_root) == TYPE_DICTIONARY else []
	if ident_list.is_empty():
		_remove_if_exists(scene_purr_path)
		_remove_if_exists(scene_purr_path.get_base_dir().path_join(PurrBuildAnimator.FILE))
		return godot_json

	var by_path := {}   # lowercase "res://..." -> ident dict
	var by_name := {}   # class name -> ident dict
	var heard_events := []
	var heard_seen := {}
	for ident in ident_list:
		if typeof(ident) != TYPE_DICTIONARY:
			continue
		var cname: String = str(ident.get("name", ""))
		var rel: String = str(ident.get("file", "")).replace("\\", "/")
		if cname != "":
			by_name[cname] = ident
		if rel != "":
			var rpath := ("res://" + rel.trim_prefix("/")).to_lower()
			by_path[rpath] = ident
		for v in ident.get("views", []):
			if typeof(v) == TYPE_DICTIONARY and str(v.get("kind", "")) == "heard":
				var ev: String = str(v.get("event", ""))
				if ev != "" and not heard_seen.has(ev):
					heard_seen[ev] = true
					heard_events.append(ev)
	# Also expose all game-declared IEvent structs so PurrEvents.Subscribe<T>() works even without [On<T>, Local]
	for ce in idents_root.get("clipEvents", []):
		if typeof(ce) == TYPE_DICTIONARY:
			var ev_t: String = str(ce.get("type", ""))
			if ev_t != "" and not heard_seen.has(ev_t):
				heard_seen[ev_t] = true
				heard_events.append(ev_t)

	if main_path == "" or not ResourceLoader.exists(main_path):
		_remove_if_exists(scene_purr_path)
		return godot_json

	var packed := load(main_path) as PackedScene
	if packed == null:
		_remove_if_exists(scene_purr_path)
		return godot_json

	var shapes: Array = idents_root.get("shapes", []) if typeof(idents_root) == TYPE_DICTIONARY else []
	var export_scenes := {}   # field name or "Class.Field" -> res:// path
	var scene_nodes := []     # described simulated C# nodes in main.tscn
	var fixed_nodes := []     # described static scenery bodies in main.tscn
	var joint_nodes := []     # described Joint3D nodes in main.tscn
	var root := packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
	if root != null:
		_walk_cs_scene(root, root, by_path, by_name, shapes, scene_nodes, fixed_nodes, joint_nodes, export_scenes)
		_check_unresolved_links(packed, scene_nodes)
		_link_shapes(scene_nodes + fixed_nodes, main_path)
		_build().free_instance(root)

	# If main.tscn has no C# simulated nodes (e.g. pure Purr ECS project), leave scene.purr absent and godot.json empty;
	# unless simulated code changes the scene, which the scenes it changes to are declared for
	if scene_nodes.is_empty() and not _names_scenes(game_text):
		_remove_if_exists(scene_purr_path)
		# A menu with nothing of the match in it, and the match's nodes in a scene only plain code opens
		if RegEx.create_from_string("\\bscene\\s+Main\\b").search(game_text) == null:
			var outside := PurrBuild.outside_match(_level_scenes(by_path, by_name), main_path, [], CHANGE)
			if outside != "":
				diagnostics.append({"file": main_path, "line": 0, "col": 0, "severity": "error", "code": "",
					"message": "Purr: the main scene has no simulated node, so there is no match to start. " + outside, "notes": []})
		return godot_json

	# Resolve PackedScenes referenced by manifest["scenes"] in exact index order (GodotScene { scene = idx }).
	var manifest_scenes: Array = manifest.get("scenes", [])
	var resolved_scenes := []   # [{path, class, body, scale, fields, is_2d}]
	var inspected_paths := {}
	# The scenes a path worked out as the game runs may change to: any level of the project
	var level_paths := {}
	var level_scenes_read := {}
	if RegEx.create_from_string("Godot\\.Levels\\.Named\\((?!\")").search(game_text) != null:
		for path: String in _level_scenes(by_path, by_name):
			level_paths[path] = true
	# Fixed-point pass: resolving Arena.PlayerScene reveals Player.BulletScene inside player.tscn, etc.
	var progress := true
	while progress:
		progress = false
		# A level's nodes have scenes in their fields too, for a field that no node read before it has one in
		for m in LEVEL_CALLS.search_all(game_text):
			var given := m.get_string(2).c_unescape()
			level_paths[given if m.get_string(1) == "Named" else str(export_scenes.get(given, ""))] = true
		for path: String in level_paths:
			if path == "" or path == main_path or level_scenes_read.has(path) or not ResourceLoader.exists(path):
				continue
			level_scenes_read[path] = true
			progress = true
			var level := load(path) as PackedScene
			var level_root := level.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED) if level != null else null
			if level_root != null:
				var its := {}
				_collect_exports_from_node(level_root, by_path, by_name, its)
				_build().free_instance(level_root)
				for key: String in its:
					if not key.begins_with("?") and not export_scenes.has(key):
						export_scenes[key] = its[key]
						if its.has("?" + key):
							export_scenes["?" + key] = its["?" + key]
		for key_raw in manifest_scenes:
			var key := _normalize_scene_key(str(key_raw))
			var spath: String = export_scenes.get(key, "")
			if spath == "" or inspected_paths.has(spath) or not ResourceLoader.exists(spath):
				continue
			inspected_paths[spath] = true
			progress = true
			var sp := load(spath) as PackedScene
			if sp == null:
				continue
			var sroot := sp.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
			if sroot != null:
				_collect_exports_from_node(sroot, by_path, by_name, export_scenes)
				_build().free_instance(sroot)

	for i in manifest_scenes.size():
		var key := _normalize_scene_key(str(manifest_scenes[i]))
		var spath: String = export_scenes.get(key, "")
		if export_scenes.has("?" + key):
			# Nodes give the line two scenes: the match would make the one read last for them all
			var field := key.get_slice(".", key.get_slice_count(".") - 1)
			diagnostics.append({"file": main_path, "line": 0, "col": 0, "severity": "error", "code": "",
				"message": "Purr: `%s.Instantiate()` makes one scene for every node, and the %s fields hold %s. Give the fields different names (one per scene), or the same scene in each, and build again." % [
					key, field, " and ".join(export_scenes["?" + key])],
				"notes": []})
			continue
		if spath == "":
			# Code instantiates a scene no node gives it: the match would spawn something with nothing to show
			var field := key.get_slice(".", key.get_slice_count(".") - 1)
			var empty := _nodes_without(packed, field)
			var outside := PurrBuild.outside_match(_level_scenes(by_path, by_name), main_path, level_scenes_read.keys(), CHANGE) if empty.is_empty() else ""
			diagnostics.append({"file": main_path, "line": 0, "col": 0, "severity": "error", "code": "",
				"message": "Purr: `%s.Instantiate()` has no scene: %s. %s" % [key,
					("the %s field is empty on %s" % [field, ", ".join(empty)]) if not empty.is_empty() else ("no node of %s, or of the scenes it makes, has a scene in a %s field" % [main_path, field]),
					outside if outside != "" else "Drag the .tscn it makes into that field in the Inspector, and build again."],
				"notes": []})
			continue
		var sdesc := {"path": spath, "class": "", "scale": [1.0, 1.0, 1.0], "body": {}, "is_2d": false,
			"root": {}, "nodes": [], "fixed": [], "joints": []}
		if spath != "" and ResourceLoader.exists(spath):
			var sp := load(spath) as PackedScene
			if sp != null:
				var sroot := sp.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
				if sroot != null:
					var ident := _ident_of(sroot, by_path, by_name)
					sdesc["class"] = str(ident.get("name", "")) if not ident.is_empty() else sroot.name
					if sroot is Node2D:
						sdesc["is_2d"] = true
						var sc := sroot.get_script() as Script
						var sim_map := {sc.resource_path: true} if sc != null and not ident.is_empty() else {}
						var d2 := PurrBuild2D.describe(sroot, sroot as Node2D, sim_map)
						sdesc["body"] = d2.get("body", {})
						var sc2: Vector2 = (sroot as Node2D).scale
						sdesc["scale"] = [sc2.x, sc2.y]
					elif sroot is Node3D:
						sdesc["body"] = _build()._body(sroot)
						var sc3: Vector3 = (sroot as Node3D).scale
						sdesc["scale"] = [sc3.x, sc3.y, sc3.z]
					# A root whose simulated class is a body's (its script's native base is one: SimulatedStaticBody3D, or a
					# SimulatedRigidBody3D frozen Static) is spawned with its body by the code that makes it
					# (Lowerer.Godot.Nodes.cs). A plain node's (SimulatedIdentity) is spawned with a Transform, and
					# GodotCSharp_GiveSceneBodies gives it its body
					sdesc["typed_body"] = _typed_body(sroot) if not ident.is_empty() else (sdesc.body as Dictionary).get("type", "") != "Static"
					sdesc["animator_desc"] = PurrBuildAnimator.describe(sroot, spath)
					_walk_cs_scene(sroot, sroot, by_path, by_name, shapes, sdesc.nodes, sdesc.fixed, sdesc.joints, export_scenes)
					_check_unresolved_links(sp, sdesc.nodes)
					_from_root(sroot, sdesc)
					_scene_pose(i, sroot)
					_root_component_links(sroot, sdesc)
					_link_shapes([{"path": ".", "body": sdesc.body, "is_2d": sdesc.is_2d, "chain_comps": sdesc.root.get("chain_comps", []),
						"components": sdesc.root.get("components", [])}] + sdesc.nodes + sdesc.fixed, spath)
					for comp in sdesc.root.get("chain_comps", []):
						_scene_values["%d %s" % [i, comp["class"]]] = comp.fields
					_build().free_instance(sroot)
		var parts := _parts_shown(sdesc.nodes)
		_bind_contact_bodies(parts, sdesc.fixed, heard_events)
		sdesc["shape_parts"] = _shapes_shown(parts, [{"path": ".", "body": sdesc.body}] + sdesc.nodes + sdesc.fixed)
		resolved_scenes.append(sdesc)
		godot_json["scenes"].append({
			"path": sdesc.path,
			"class": sdesc["class"],
			"scale": sdesc.scale,
			"parts": parts,
			"components": _scene_components(sdesc),
		})

	# The scenes simulated code changes to (SceneLoads, notes/godot/scene-loads.md): the main scene first
	var levels := _levels_of(game_text, main_path, export_scenes, by_path, by_name, shapes)
	if levels.is_empty() and _names_scenes(game_text):
		return godot_json   # what's wrong is said

	# Build godot.json nodes list with stable hashes matching GodotSource { node = id }.
	var path_to_index := {}
	for n in scene_nodes:
		path_to_index[n.path] = godot_json["nodes"].size()
		godot_json["nodes"].append({
			"id": n.id,
			"path": n.path,
			"class": n["class"],
			"scale": n.scale,
			"parent": -1,
		})
		for c in n.components:
			godot_json["components"].append({"path": c.path, "class": c["class"], "owner_id": n.id})
	for i in scene_nodes.size():
		var ppath: String = scene_nodes[i].get("parent", "")
		if ppath != "" and path_to_index.has(ppath):
			godot_json["nodes"][i]["parent"] = path_to_index[ppath]

	_bind_contact_bodies(godot_json["nodes"], fixed_nodes, heard_events)
	_shapes_shown(godot_json["nodes"], scene_nodes + fixed_nodes, _node_id)
	godot_json["events"] = heard_events
	if not levels.is_empty():
		godot_json["levels"] = [{"path": main_path, "nodes": godot_json["nodes"], "components": []}]
		for k in range(1, levels.size()):
			var lv: Dictionary = levels[k]
			var shown := _nodes_shown(lv.nodes)
			_bind_contact_bodies(shown, lv.fixed, heard_events)
			_shapes_shown(shown, lv.nodes + lv.fixed, _level_shape_id.bind(lv.path))
			godot_json["levels"].append({"path": lv.path, "nodes": shown, "components": []})
			diagnostics.append_array(shape_problems(lv.nodes + lv.fixed, lv.path))
	diagnostics.append_array(shape_problems(scene_nodes + fixed_nodes, ""))
	# A node kept when the scene changes that its scene file shows under another (notes/godot/scene-loads.md)
	diagnostics.append_array(keep_problems(scene_nodes, main_path, by_name))
	diagnostics.append_array(place_problems(scene_nodes, main_path, by_name))
	for k in range(1, levels.size()):
		diagnostics.append_array(keep_problems(levels[k].nodes, levels[k].path, by_name))
		diagnostics.append_array(place_problems(levels[k].nodes, levels[k].path, by_name))
	for made in resolved_scenes:
		diagnostics.append_array(keep_problems(made.nodes, made.path, by_name, true))
	for made in resolved_scenes:
		var at_root := {"path": made.path, "class": made["class"], "is_2d": made.is_2d, "body": made.body}
		diagnostics.append_array(shape_problems([at_root] + made.nodes + made.fixed, made.path))
		diagnostics.append_array(place_problems([at_root.merged({"path": "."}, true)] + made.nodes, made.path, by_name))

	# Determine physics package requirement (from manifest or baked bodies).
	var phys_mode: String = str(manifest.get("physics", "none"))
	var with_nested := _with_nested(scene_nodes, resolved_scenes)
	for k in range(1, levels.size()):
		with_nested = with_nested + levels[k].nodes + levels[k].fixed
	if phys_mode == "none":
		phys_mode = _body_physics(with_nested, resolved_scenes, fixed_nodes)

	# The animators, for purr to bake with the names the scripts use of them and the events their clips can be (what
	# purr-cs found of both: Lowerer.Unity.Animator)
	var animated := []
	var players := []
	for n in with_nested + resolved_scenes:
		var ad: Dictionary = n.get("animator_desc", {})
		for fault: Array in ad.get("faults", []):
			var said := {"file": "res://" + str(ad.at) if ad.at != "" else "", "line": 0, "col": 0, "severity": "error", "code": fault[0][1],
				"message": fault[1], "notes": []}
			if not diagnostics.has(said):
				diagnostics.append(said)
		if ad.get("purr_name", "") != "":
			animated.append(ad)
			var classes := [n["class"]]
			for cc in _all_chain_comps(n) + _all_chain_comps(n.get("root", {})):
				classes.append(cc["class"])
			# (as the names' facts have a class: a nested one is Outer+Inner there)
			classes = classes.map(func(c: String) -> String: return by_name[c]["class"] if by_name.has(c) else c)
			players.append({"controller": ad.purr_name, "classes": classes})
	var problem := PurrBuildAnimator.write(animated, scene_purr_path.get_base_dir(), "godot-csharp", players, idents_root.get("animator", []), idents_root.get("clipEvents", []))
	if problem != "":
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "", "message": problem, "notes": []})

	# Emit scene.purr beside game.purr.
	var before_emit := _errors()
	var scene_purr := _emit_scene_purr(game_text, scene_nodes, fixed_nodes, joint_nodes, resolved_scenes, heard_events, phys_mode, levels)
	if _errors() == before_emit:
		var unwritten := PurrBuild.write_meshes(_mesh_files, scene_purr_path.get_base_dir())
		if unwritten == "":
			_write_out(scene_purr_path, scene_purr)
		else:
			diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "", "message": unwritten, "notes": []})
	_mesh_files.clear()
	return godot_json


# The game's text with each scene change named in the code made a level's number (SceneLoads.To), set by
# _levels_of; "" where the game changes no scene
var _level_text := ""
var _src_dir := ""
const CHANGE := "GetTree().ChangeSceneToFile"
# A scene change the lowered game's text names a scene in: a path, or a PackedScene field
static var LEVEL_CALLS := RegEx.create_from_string("Godot\\.Levels\\.(Named|FieldScene)\\(\"((?:[^\"\\\\]|\\\\.)*)\"\\)")


# Whether the lowered game changes the scene, or reads which the match has
static func _names_scenes(game_text: String) -> bool:
	return game_text.contains("Godot.Levels.") or game_text.contains("SceneLoads.")


# The scenes simulated C# changes to (notes/godot/scene-loads.md): the main scene first, then each scene a constant path
# names (`Godot.Levels.Named("res://level_2.tscn")`, from `ChangeSceneToFile` or `GD.Load<PackedScene>`), each a PackedScene
# field names (`Godot.Levels.FieldScene("NextLevel")`, its scene the Inspector's), and where a path is worked out as the
# game runs, every scene of the project with a simulated node whose root isn't one (Provisional, as GDScript's): each
# {path, nodes, fixed, joints}, the main scene's lists empty. [] for a game that changes no scene, or after saying
# what's wrong at the C# line
func _levels_of(game_text: String, main_path: String, export_scenes: Dictionary, by_path: Dictionary, by_name: Dictionary,
		shapes: Array) -> Array:
	if not _names_scenes(game_text):
		return []
	var levels := [{"path": main_path, "nodes": [], "fixed": [], "joints": []}]
	var index := {main_path: 0}
	var ok := true
	var text := game_text
	var found := LEVEL_CALLS.search_all(game_text)
	found.reverse()   # rewritten from the end, so each match's place holds
	var asked := []
	for m in found:
		var given := m.get_string(2).c_unescape()
		var path := given
		if m.get_string(1) == "FieldScene":
			path = str(export_scenes.get(given, ""))
			if path == "":
				_level_problem(game_text, m.get_start(), "`%s` has no scene to change to: set the PackedScene in the Inspector." % given)
				ok = false
				continue
		elif not index.has(path) and not ResourceLoader.exists(path):
			_level_problem(game_text, m.get_start(), "There's no scene at `%s` to change to. Save the scene there, or name a scene the project has (paths start with res:// and keep the file's case)." % path)
			ok = false
			continue
		asked.append([m, path])
	if not ok:
		return []
	asked.reverse()
	var worked_out := RegEx.create_from_string("Godot\\.Levels\\.Named\\((?!\")").search(game_text) != null
	var paths: Array = asked.map(func(a: Array) -> String: return a[1])
	if worked_out:
		paths.append_array(_level_scenes(by_path, by_name))
	for path in paths:
		if index.has(path):
			continue
		var packed := load(path) as PackedScene
		var lv := {"path": path, "nodes": [], "fixed": [], "joints": []}
		if packed != null:
			var root := packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
			if root != null:
				_walk_cs_scene(root, root, by_path, by_name, shapes, lv.nodes, lv.fixed, lv.joints, {})
				_check_unresolved_links(packed, lv.nodes)
				_link_shapes(lv.nodes + lv.fixed, lv.path)
				_build().free_instance(root)
		# A node's number is the main scene's path's hash there; a level's, its scene's and its path's
		for n in lv.nodes + lv.fixed:
			n.id = _node_id("%s::%s" % [path, n.path])
		index[path] = levels.size()
		levels.append(lv)
	asked.reverse()
	for a in asked:
		var m: RegExMatch = a[0]
		text = text.substr(0, m.get_start()) + "SceneLoads.To(%d)" % index[a[1]] + text.substr(m.get_end())
	_level_text = text
	return levels


# The project's scenes a path worked out as the game runs may name: each with a simulated node, whose root isn't one
static func _level_scenes(by_path: Dictionary, by_name: Dictionary) -> Array:
	var paths := []
	_tscn_files("res://", paths)
	var out := []
	for path in paths:
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var root := packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
		if root == null:
			continue
		var some := _ident_of(root, by_path, by_name).is_empty() and _has_ident(root, by_path, by_name)
		_build().free_instance(root)
		if some:
			out.append(path)
	return out


static func _has_ident(node: Node, by_path: Dictionary, by_name: Dictionary) -> bool:
	if not _ident_of(node, by_path, by_name).is_empty():
		return true
	for child in node.get_children():
		if _has_ident(child, by_path, by_name):
			return true
	return false


static func _tscn_files(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		if sub.begins_with(".") or (dir == "res://" and sub == "addons") or d.is_link(sub):
			continue
		_tscn_files(dir.path_join(sub), out)
	for file in d.get_files():
		if file.get_extension() == "tscn":
			out.append(dir.path_join(file))


# A problem of a scene change, said at the C# line it came from: the lowered game's line found in game.purr.map
func _level_problem(game_text: String, at: int, message: String) -> void:
	var line := game_text.substr(0, at).count("\n") + 1
	var place := PurrLineMap.read(_src_dir.path_join("game.purr.map")).at(line)
	if place.is_empty():
		place = {"file": "", "line": 0, "col": 0}
	diagnostics.append({"file": place.file, "line": place.line, "col": place.col, "severity": "error", "code": "PGC0009",
		"message": message, "notes": []})


# Keep scenery in its original spawn order. Only local contact listeners need its node
# in the runner. Append after ordinary parts so their indices and owners stay unchanged.
static func _bind_contact_bodies(shown: Array, fixed: Array, heard: Array) -> void:
	var hears := func(names: Array) -> bool: return names.any(func(n: String) -> bool: return ("PurrNet.Cheetah.Events+" + n) in heard)
	var contacts_2d: bool = hears.call(["Touched2D", "Parted2D", "Hit2D"])
	var contacts_3d: bool = hears.call(["Touched", "Parted", "Hit"])
	for n in fixed:
		if n.get("scriptless_static", false) and (contacts_2d if n.is_2d else contacts_3d):
			n["contact_node"] = shown.size()
			shown.append({"id": n.id, "path": n.path, "class": "", "scale": n.scale, "parent": -1})


# The shapes of a scene's bodies that simulated code can reach, marked (PurrLowerShape.mark), and each path of
# `GetNode<CollisionShape3D>("Door")` that finds none said at its line
func _link_shapes(nodes: Array, file: String) -> void:
	var there := PurrLowerShape.paths(nodes)
	var wanted := {}
	for n: Dictionary in nodes:
		for holder: Dictionary in [n] + n.get("components", []):
			for comp: Dictionary in holder.get("chain_comps", []):
				for held in comp.links.values():
					for path: String in held if held is Array else [held]:
						wanted[path] = true
				for s: Array in comp.get("shapes", []):
					if not there.has(s[1]):
						diagnostics.append({"file": file, "line": 0, "col": 0, "severity": "error", "code": "PGD0121",
							"message": "%s.%s holds %s, which is no shape of the match. %s" % [comp["class"], s[0], s[1], PurrLowerShape.NEEDS], "notes": []})
				for s: Dictionary in comp.get("lost_shapes", []):
					diagnostics.append({"file": "res://" + str(s.file).replace("\\", "/").trim_prefix("/"), "line": int(s.line), "col": 0, "severity": "error",
						"code": "PGD0121", "message": PurrLowerShape.not_found(there.keys(), holder.path, "GetNode(\"%s\")" % s.path, file), "notes": []})
	PurrLowerShape.mark(nodes, wanted)


# The shapes code can reach, after the nodes the runner is given: each shows the `disabled` of its Godot.CollisionShape.
# By its path, its place there; `id_of` gives a scene's its number (GodotSource)
static func _shapes_shown(shown: Array, nodes: Array, id_of := Callable()) -> Dictionary:
	var at := {}
	for n: Dictionary in nodes:
		for s: Dictionary in (n.body as Dictionary).get("shapes", []):
			if not s.has("linked"):
				continue
			var path := PurrLowerShape.path_of(n, s)
			if at.has(path):
				continue   # another piece of it
			at[path] = shown.size()
			var its := {"path": path, "class": "Godot.CollisionShape", "parent": -1}
			if id_of.is_valid():
				its["id"] = id_of.call(path)
			shown.append(its)
	return at


func _level_shape_id(path: String, level: String) -> int:
	return _node_id("%s::%s" % [level, path])


# The lines that spawn the shapes of `n` code can reach, its body there as `body` (PurrLowerShape.spawns)
static func _shape_spawns(n: Dictionary, body: String, names: Dictionary, node_of: Callable) -> Array:
	if not PurrLowerShape.any(n):
		return []
	var lower := _writer()
	lower.flat = n.is_2d
	var its := _for_lower(n)
	if not n.is_2d:
		lower._height_fields(its)   # which are static bodies of their own, `its.linked_fields`
	return PurrLowerShape.spawns(lower, its, body, names, node_of)


# A level's simulated nodes as the runner finds them (godot.json's levels), as the main scene's are listed
static func _nodes_shown(nodes: Array) -> Array:
	var index := {}
	for i in nodes.size():
		index[nodes[i].path] = i
	return nodes.map(func(n: Dictionary) -> Dictionary:
		return {"id": n.id, "path": n.path, "class": n["class"], "scale": n.scale, "parent": index.get(n.get("parent", ""), -1)})


static func _remove_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## The nodes of a scene whose script has a PackedScene field of that name left empty, as "Name (path)", or the name
## alone for a child of the scene's root
static func _nodes_without(packed: PackedScene, field: String) -> PackedStringArray:
	var out := PackedStringArray()
	var root := packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
	if root == null:
		return out
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.get_script() != null and field in node and node.get(field) == null:
			var at := str(root.get_path_to(node))
			out.append(at if at == str(node.name) else "%s (%s)" % [node.name, at])
		stack.append_array(node.get_children())
	_build().free_instance(root)
	out.sort()
	return out


static func _normalize_scene_key(raw: String) -> String:
	var k := raw.strip_edges()
	if k.begins_with("this."):
		k = k.substr(5)
	return k


static func _ident_of(node: Node, by_path: Dictionary, by_name: Dictionary) -> Dictionary:
	var sc := node.get_script() as Script
	if sc == null:
		return {}
	var rpath := sc.resource_path.to_lower()
	if by_path.has(rpath):
		return by_path[rpath]
	var base := sc.resource_path.get_file().get_basename()
	if by_name.has(base):
		return by_name[base]
	return {}


# A scene field's scene by its key (the field's name, "Class.Field"): where nodes give one key two scenes, both are
# kept under "?" + key, as the line `Key.Instantiate()` makes the one scene and the build can't say which
static func _put_scene(export_scenes: Dictionary, key: String, spath: String) -> void:
	var had: String = export_scenes.get(key, "")
	if had != "" and had != spath:
		var both: Array = export_scenes.get("?" + key, [had])
		if not both.has(spath):
			both.append(spath)
		export_scenes["?" + key] = both
	export_scenes[key] = spath


static func _collect_exports_from_node(node: Node, by_path: Dictionary, by_name: Dictionary, export_scenes: Dictionary) -> void:
	var ident := _ident_of(node, by_path, by_name)
	if not ident.is_empty():
		var cname: String = str(ident.get("name", ""))
		for f in ident.get("fields", []):
			if typeof(f) != TYPE_DICTIONARY or str(f.get("kind", "")) != "unity":
				continue
			var fname: String = str(f.get("name", ""))
			if fname == "":
				continue
			var val = node.get(fname)
			if val is PackedScene and (val as PackedScene).resource_path != "":
				var spath: String = (val as PackedScene).resource_path
				_put_scene(export_scenes, fname, spath)
				_put_scene(export_scenes, cname + "." + fname, spath)
	for child in node.get_children():
		_collect_exports_from_node(child, by_path, by_name, export_scenes)


# What a scene code makes has under its root, placed from the root's own place and turn, as code puts the root where it
# wants it; the root itself apart
static func _from_root(root: Node, sdesc: Dictionary) -> void:
	for kind in ["nodes", "fixed"]:
		for n in sdesc[kind]:
			if n.path == ".":
				sdesc["root"] = n
		sdesc[kind] = sdesc[kind].filter(func(n: Dictionary) -> bool: return n.path != "." and n.is_2d == sdesc.is_2d)
	if root is Node2D:
		var to_root := PurrBuild2D.from_root(root as Node2D)
		for n in sdesc.nodes + sdesc.fixed:
			n.position_2d = to_root * (n.position_2d as Vector2)
			n.angle_2d = float(n.angle_2d) + to_root.get_rotation()
		for j in sdesc.joints:
			PurrBuild2D.put_from(to_root, j.joint)
	elif root is Node3D:
		var turned := (root as Node3D).transform.basis.get_rotation_quaternion()
		var to_root := Transform3D(Basis(turned), (root as Node3D).position).affine_inverse()
		for n in sdesc.nodes + sdesc.fixed + sdesc.joints.map(func(j: Dictionary) -> Dictionary: return j.joint):
			n.position = to_root * (n.position as Vector3)
			n.rotation = turned.inverse() * (n.rotation as Quaternion)


# The SimulatedComponent children of a made scene's nodes, for the runner to bind each to its node's entity: the root's
# (part_node -1) and those of the nodes under it, by their GodotPart's number; paths from the scene's root
static func _scene_components(sdesc: Dictionary) -> Array:
	var out := []
	for c in sdesc.root.get("components", []):
		out.append({"path": c.path, "class": c["class"], "part_node": -1})
	for i in sdesc.nodes.size():
		for c in sdesc.nodes[i].get("components", []):
			out.append({"path": c.path, "class": c["class"], "part_node": i})
	return out


# What the runner needs of the simulated nodes under a made scene's root, each by its GodotPart's number
static func _parts_shown(nodes: Array) -> Array:
	var index := {}
	for i in nodes.size():
		index[nodes[i].path] = i
	return nodes.map(func(n: Dictionary) -> Dictionary:
		return {"path": n.path, "class": n["class"], "parent": index.get(n.parent, -1), "scale": n.scale})


# Whether a node is a SimulatedComponent's: of all the simulated bases, the one that is a plain Node (the others are
# Node3D or Node2D: Api/Simulated*.cs)
static func _is_component(node: Node, by_path: Dictionary, by_name: Dictionary) -> bool:
	return not (node is Node3D or node is Node2D) and not _ident_of(node, by_path, by_name).is_empty()


# Whether a node's script is a body's own (SimulatedRigidBody3D and the like), so code that makes it gives it its body
static func _typed_body(node: Node) -> bool:
	var script := node.get_script() as Script
	if script == null:
		return false
	var base := script.get_instance_base_type()
	return ClassDB.is_parent_class(base, &"CollisionObject3D") or ClassDB.is_parent_class(base, &"CollisionObject2D")


# Whether a node with no simulated script is an entity for the SimulatedComponent children it has, as PurrBuild.describe
# makes one of a GDScript game's: a Node3D (a body or an area too), or a Node2D the match has without them (a body, a
# TileMapLayer with tiles); never a joint
static func _carries_components(root: Node, node: Node, by_path: Dictionary, by_name: Dictionary) -> bool:
	if not (node is Node3D or node is Node2D) or node is Joint3D or node is Joint2D:
		return false
	if not node.get_children().any(func(child: Node) -> bool: return _is_component(child, by_path, by_name)):
		return false
	return node is Node3D or not PurrBuild2D.describe(root, node as Node2D, {}).is_empty()


# In _spawn_parts the root is an untyped `this`. A component on it has no separate entity to assign.
func _root_component_links(root: Node, scene: Dictionary) -> void:
	for comp in scene.root.get("chain_comps", []):
		for field: String in comp.links:
			var paths = comp.links[field]
			if not ("." in paths if paths is Array else paths == "."):
				continue
			var value = root.get(field)
			for target in (value if value is Array else [value]):
				if target is Node and target.get_parent() == root and not (target is Node2D or target is Node3D):
					var script := root.get_script() as Script
					diagnostics.append({"file": script.resource_path if script != null else scene.path,
						"line": 0, "col": 0, "severity": "error", "code": "",
						"message": "Purr: %s in %s exports %s.%s pointing to %s, a SimulatedComponent on the same entity. Clear the reference or give the child its own SimulatedIdentity and assign it again." % [
							script.resource_path if script != null else comp["class"], scene.path, comp["class"], field, target.name]})
					break


# The path of the node whose entity has what `node` is in the match: a SimulatedComponent child's parent, as its
# component is on that node's entity; any other node's own
static func _entity_path(root: Node, node: Node, by_path: Dictionary, by_name: Dictionary) -> String:
	if node != root and _is_component(node, by_path, by_name):
		return str(root.get_path_to(node.get_parent()))
	return str(root.get_path_to(node))


# A simulated node's components (or a SimulatedComponent child's), its classes', with what their fields hold: the
# PackedScenes in them put by name in `export_scenes`, the nodes by the path of the node whose entity each is, and
# what the classes require put in `reqs`
static func _read_chain(root: Node, node: Node, ident: Dictionary, by_path: Dictionary, by_name: Dictionary, shapes: Array,
		export_scenes: Dictionary, reqs: Dictionary) -> Array:
	var cname: String = str(ident.get("name", ""))
	var chain_comps := _chain_components(node, ident, by_name, shapes)
	for comp in chain_comps:
		for fname: String in comp.scenes:
			_put_scene(export_scenes, fname, comp.scenes[fname])
			_put_scene(export_scenes, comp["class"] + "." + fname, comp.scenes[fname])
			_put_scene(export_scenes, cname + "." + fname, comp.scenes[fname])
		if not comp.links.is_empty():
			comp["scene"] = root.scene_file_path
		var its_shapes := []   # The paths of the collision shapes in its fields, which _link_shapes looks up
		for fname: String in comp.links:
			var held = comp.links[fname]
			for v in held if held is Array else [held]:
				if v is CollisionShape3D or v is CollisionShape2D or v is CollisionPolygon2D:
					its_shapes.append([fname, str(root.get_path_to(v))])
			comp["shapes"] = its_shapes
			comp.links[fname] = held.map(func(v) -> String: return _entity_path(root, v, by_path, by_name) if v is Node else "") if held is Array else _entity_path(root, held, by_path, by_name)
		for r in comp.requires:
			reqs[str(r)] = true
	return chain_comps


# Whether an animator of the match is a node's (PurrBuildAnimator.describe)
static func _plays(n: Dictionary) -> bool:
	return n.get("animator_desc", {}).get("purr_name", "") != ""


# Every component a described node's entity has from its classes: its own and its SimulatedComponent children's
static func _all_chain_comps(n: Dictionary) -> Array:
	var all: Array = n.get("chain_comps", []).duplicate()
	for c in n.get("components", []):
		all.append_array(c.chain_comps)
	return all


func _walk_cs_scene(root: Node, node: Node, by_path: Dictionary, by_name: Dictionary, shapes: Array,
		scene_nodes: Array, fixed_nodes: Array, joint_nodes: Array, export_scenes: Dictionary) -> void:
	var ident := _ident_of(node, by_path, by_name)
	var npath := str(root.get_path_to(node))
	var bone := PurrBuildAnimator.on_bone(root, node)
	if not ident.is_empty() and _build().no_script(node):   # as a GDScript game's (PurrBuild.describe)
		var at := root.scene_file_path if root.scene_file_path != "" else str(ProjectSettings.get_setting("application/run/main_scene", ""))
		diagnostics.append({"file": at, "line": 0, "col": 0, "severity": "error", "code": "PGD0120",
			"message": _build().lost_script(node, npath, str(ident.get("name", ""))), "notes": []})
		ident = {}
	if not ident.is_empty() and _is_component(node, by_path, by_name):
		# A SimulatedComponent child: its component is on its parent's entity, with what the Inspector set on it. The
		# parent, walked before it, is in scene_nodes if the match has an entity for it (a simulated node, or a plain
		# Node3D or Node2D that carries components); a plain Node, a joint, another component or none has none
		var up := node.get_parent() if node != root else null
		var owner_path := str(root.get_path_to(up)) if up != null else ""
		var owner_at := -1
		if up != null:
			for i in scene_nodes.size():
				if scene_nodes[i].path == owner_path:
					owner_at = i
					break
		if owner_at < 0:
			# Worded as PurrBuild._stray_component's, a GDScript game's
			var where := root.scene_file_path if root.scene_file_path != "" else str(ProjectSettings.get_setting("application/run/main_scene", ""))
			diagnostics.append({"file": where, "line": 0, "col": 0, "severity": "error", "code": "",
				"message": "Purr: %s (%s, a SimulatedComponent) isn't right under a simulated node, whose entity its fields go on. Move it under the simulated node or body it belongs to, in %s." % [
					npath, str(ident.get("name", "")), where], "notes": []})
		else:
			var owner: Dictionary = scene_nodes[owner_at]
			var reqs := {}
			var comp_chain := _read_chain(root, node, ident, by_path, by_name, shapes, export_scenes, reqs)
			owner["components"].append({"path": npath, "class": str(ident.get("name", "")), "chain_comps": comp_chain})
			owner["animator"] = owner.animator or reqs.has("Animator.Animated")
	elif node is VehicleWheel3D:
		# An entity of its own beside its car's, with the SimulatedComponent children it has, as a GDScript game's
		# (PurrBuild._wheel). One the match has no car for is Godot's own to turn
		var its: Dictionary = _build()._wheel(root, node, {})
		if not its.is_empty() and scene_nodes.any(func(n: Dictionary) -> bool: return n.path == its.wheel.car):
			scene_nodes.append({
				"id": _node_id(npath),
				"path": npath,
				"name": str(node.name),
				"class": "",
				"chain_comps": [],
				"components": [],
				"animator": false,
				"animator_desc": {},
				"is_2d": false,
				"position": its.position,
				"rotation": its.rotation,
				"scale": [1.0, 1.0, 1.0],
				"body": {},
				"parent": "",
				"wheel": its.wheel,
			})
	elif not ident.is_empty() or _carries_components(root, node, by_path, by_name) or (node is StaticBody3D and not bone.is_empty()) \
			or ((node is RigidBody2D or node is AnimatableBody2D or node is RigidBody3D or node is AnimatableBody3D) \
				and node.get_script() == null):
		# Scriptless moving bodies need GodotSource too, so the runner binds them and freezes local physics.
		# A simulated node, or a plain Node3D or Node2D (a body too) with SimulatedComponent children: an entity of its
		# own where the node is, with no class's component, as a GDScript game's (PurrBuild.describe)
		var cname: String = str(ident.get("name", ""))
		var all_reqs := {}
		var chain_comps := _read_chain(root, node, ident, by_path, by_name, shapes, export_scenes, all_reqs) if not ident.is_empty() else []
		var is_2d := node is Node2D
		var body := {}
		var pos := Vector3.ZERO
		var rot := Quaternion.IDENTITY
		var pos2 := Vector2.ZERO
		var ang2 := 0.0
		var scale_arr := [1.0, 1.0, 1.0]
		if is_2d:
			var sc := node.get_script() as Script
			var sim_map := {sc.resource_path: true} if sc != null else {}
			var d2 := PurrBuild2D.describe(root, node as Node2D, sim_map)
			body = d2.get("body", {})
			var put := PurrBuild2D.place_of(root, node as Node2D)
			pos2 = put.position
			ang2 = put.angle
			scale_arr = [put.scale.x, put.scale.y]
			# A TileMapLayer that carries components: its first physics layer is its entity's body, the others bodies
			# of their own, as the plain one's (below)
			for extra_layer in d2.get("more", []):
				fixed_nodes.append({"id": _node_id(str(extra_layer.path)), "path": str(extra_layer.path), "name": str(node.name), "is_2d": true,
					"position_2d": extra_layer.get("position", Vector2.ZERO), "angle_2d": float(extra_layer.get("angle", 0.0)), "body": extra_layer.get("body", {})})
		elif node is Node3D:
			var t: Transform3D = _build()._world_of(root, node as Node3D)
			pos = t.origin
			rot = t.basis.get_rotation_quaternion()
			var s3 := t.basis.get_scale()
			scale_arr = [s3.x, s3.y, s3.z]
			body = _build()._body(node)
			if not bone.is_empty() and body.type == "Static":   # It moves (PurrBuild._describe)
				body.type = "Kinematic"
		var parent_path := ""   # (one that only carries components is in the world, as a GDScript game's)
		if body.is_empty() and node != root and cname != "":
			var up := node.get_parent()
			while up != null:
				if not _ident_of(up, by_path, by_name).is_empty() and not _is_component(up, by_path, by_name):
					parent_path = str(root.get_path_to(up))
					break
				if up == root:
					break
				up = up.get_parent()
		var anim_desc := PurrBuildAnimator.describe(node, npath)
		scene_nodes.append({
			"id": _node_id(npath),
			"path": npath,
			"name": str(node.name),
			"class": cname,
			"chain_comps": chain_comps,
			"components": [],   # its SimulatedComponent children: [{path, class, chain_comps}]
			"animator": all_reqs.has("Animator.Animated") or not anim_desc.is_empty(),
			"animator_desc": anim_desc,
			"is_2d": is_2d,
			"position": pos,
			"rotation": rot,
			"position_2d": pos2,
			"angle_2d": ang2,
			"scale": scale_arr,
			"body": body,
			"parent": parent_path,
			"bone": bone,
		})
	elif node is Joint3D:
		var jd: Dictionary = _build()._joint(root, node as Joint3D)
		if not jd.is_empty():
			jd["scene"] = root.scene_file_path
			joint_nodes.append(jd)
	elif node is Joint2D:
		var jd2 := PurrBuild2D._joint(root, node as Joint2D)
		if not jd2.is_empty():
			jd2["scene"] = root.scene_file_path
			joint_nodes.append(jd2)
	elif node is StaticBody3D:
		var body3: Dictionary = _build()._body(node)
		if not body3.is_empty():
			var t3: Transform3D = _build()._world_of(root, node as Node3D)
			fixed_nodes.append({
				"scriptless_static": node.get_script() == null,
				"id": _node_id(npath),
				"path": npath,
				"name": str(node.name),
				"is_2d": false,
				"position": t3.origin,
				"rotation": t3.basis.get_rotation_quaternion(),
				"scale": [t3.basis.get_scale().x, t3.basis.get_scale().y, t3.basis.get_scale().z],
				"body": body3,
			})
	elif node is StaticBody2D:
		var d2s := PurrBuild2D.describe(root, node as Node2D, {})
		if not d2s.is_empty() and not (d2s.get("body", {}) as Dictionary).is_empty():
			fixed_nodes.append({
				"scriptless_static": node.get_script() == null,
				"id": _node_id(npath),
				"path": npath,
				"name": str(node.name),
				"is_2d": true,
				"scale": [d2s.scale.x, d2s.scale.y],
				"position_2d": d2s.get("position", Vector2.ZERO),
				"angle_2d": float(d2s.get("angle", 0.0)),
				"body": d2s.get("body", {}),
			})
	elif node is TileMapLayer:
		var tm := PurrBuild2D.describe(root, node as Node2D, {})
		if not tm.is_empty() and not (tm.get("body", {}) as Dictionary).is_empty():
			var layers_list := [tm]
			for extra_layer in tm.get("more", []):
				layers_list.append(extra_layer)
			for tl in layers_list:
				var tl_path := str(tl.get("path", npath))
				fixed_nodes.append({
					"id": _node_id(tl_path),
					"path": tl_path,
					"name": str(node.name),
					"is_2d": true,
					"position_2d": tl.get("position", Vector2.ZERO),
					"angle_2d": float(tl.get("angle", 0.0)),
					"body": tl.get("body", {}),
				})

	for child in node.get_children():
		_walk_cs_scene(root, child, by_path, by_name, shapes, scene_nodes, fixed_nodes, joint_nodes, export_scenes)
	if node == root:
		# A static body without shapes can still anchor a joint. Its joint may come later in the tree.
		var anchors := {}
		for j in joint_nodes:
			if not j.joint.get("flat", false):
				anchors[j.joint.a] = true
				anchors[j.joint.b] = true
		for i in range(fixed_nodes.size() - 1, -1, -1):
			var fixed: Dictionary = fixed_nodes[i]
			if not fixed.is_2d and fixed.body.get("shapes", []).is_empty() and fixed.body.get("shapes_off", []).is_empty() and not anchors.has(fixed.path):
				fixed_nodes.remove_at(i)


func _emit_scene_purr(game_text: String, scene_nodes: Array, fixed_nodes: Array, joint_nodes: Array,
		resolved_scenes: Array, heard_events: Array, phys_mode: String, levels: Array = []) -> String:
	_mesh_fields.clear()
	_mesh_files.clear()
	_links = PurrLower.new()
	_link_types = _node_field_types(game_text)
	var has_settings := RegEx.create_from_string("(?m)^settings\\b").search(game_text) != null
	var scene_match := RegEx.create_from_string("(?m)^scene\\s+(\\w+)").search(game_text)
	var has_scene := scene_match != null
	var scene_name := scene_match.get_string(1) if has_scene else "Main"
	var has_godot_scene := game_text.contains("component GodotScene")
	var has_godot_source := game_text.contains("component GodotSource")
	var has_godot_fixed := game_text.contains("component GodotFixed")

	var out := PackedStringArray()
	out.append("// Generated from the main scene and PackedScenes by Purr's Godot C# addon. Do not edit.")
	if not has_settings:
		var title: String = str(ProjectSettings.get_setting("application/config/name", "Game")).replace("\\", "\\\\").replace("\"", "\\\"")
		var max_p := maxi(int(ProjectSettings.get_setting(_build().MAX_PLAYERS, PurrLower.DEFAULT_MAX_PLAYERS)), 1)
		var extra := ""
		if ProjectSettings.get_setting(_build().HOST_MIGRATION, false):
			extra += " hostMigration = true;"
		var rewind := float(ProjectSettings.get_setting(_build().MAX_REWIND, 0.0))
		if rewind > 0.0:
			extra += " maxRewind = %s;" % PurrLower._float(rewind)
		out.append("settings { title = \"%s\"; tickRate = %d; maxPlayers = %d;%s }" % [title, PurrLower.tick_rate(), max_p, extra])
	if not has_scene:
		out.append("scene Main { }")
	if not has_godot_source:
		out.append("component GodotSource { int node; }")
	var any_fixed := not fixed_nodes.is_empty()
	for k in range(1, levels.size()):
		any_fixed = any_fixed or not levels[k].fixed.is_empty()
	if any_fixed and not has_godot_fixed:
		out.append("component GodotFixed { int node; }")
	if not resolved_scenes.is_empty() and not has_godot_scene:
		out.append("component GodotScene { int scene; }")
	out.append("")

	var all_bodies := []
	for fx in fixed_nodes:
		if not (fx.body as Dictionary).is_empty():
			all_bodies.append(fx.body)
	for n in scene_nodes:
		if not (n.body as Dictionary).is_empty():
			all_bodies.append(n.body)
	for s in resolved_scenes:
		if not (s.body as Dictionary).is_empty():
			all_bodies.append(s.body)
		for under in s.nodes + s.fixed:
			if not (under.body as Dictionary).is_empty():
				all_bodies.append(under.body)
	for k in range(1, levels.size()):
		for under in levels[k].nodes + levels[k].fixed:
			if not (under.body as Dictionary).is_empty():
				all_bodies.append(under.body)

	var carried := false   # a body has a simulated node under it
	if not scene_nodes.is_empty() or not levels.is_empty():
		if phys_mode == "2d":
			out.append("[Before(Box2D.PhysicsStages.Step)]")
			out.append("system GodotCSharp_Pixels()")
			out.append("{")
			out.append("    Box2D.UseLengthUnits(%s);" % PurrLower._float(PurrLower.PIXELS_PER_METER))
			out.append("}")
			out.append("")
		var setup_params := "with %s" % scene_name
		if phys_mode == "2d":
			setup_params += ", mut Box2D.Physics physics"
		elif phys_mode == "3d":
			setup_params += ", mut Box3D.Physics physics"
		out.append("event(EarlySpawned) GodotCSharp_SetupScene(%s)" % setup_params)
		out.append("{")
		if phys_mode == "2d":
			var g2: Vector2 = (ProjectSettings.get_setting("physics/2d/default_gravity_vector", Vector2.DOWN) as Vector2) * \
				float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0))
			out.append("    physics.gravity = %s;" % PurrLower._float2(g2))
			out.append("    physics.contactSpeed = %s;" % PurrLower._float(3.0 * PurrLower.PIXELS_PER_METER))
			out.append("    physics.bounceSpeed = %s;" % PurrLower._float(PurrLower.PIXELS_PER_METER))
			out.append("    physics.hitSpeed = %s;" % PurrLower._float(PurrLower.PIXELS_PER_METER))
		elif phys_mode == "3d":
			out.append("    physics.gravity = %s;" % PurrLower._float3(PurrBuild.gravity_3d()))
		if not levels.is_empty():
			out.append("    this.Add(GodotSource { node = -2 }); // the runner shows the scene this stands for")
		carried = _emit_fill(out, scene_nodes, fixed_nodes, joint_nodes, phys_mode) or carried
		out.append("}")
		out.append("")
		# Each scene simulated code changes to, filled as the main scene is when the match loads it
		for k in range(1, levels.size()):
			var lv: Dictionary = levels[k]
			out.append("[SceneNumber(%d)] scene GodotLevel%d { } // %s, which simulated code changes to" % [k, k, lv.path])
			out.append("")
			out.append("event(EarlySpawned) FillGodotLevel%d(with GodotLevel%d)" % [k, k])
			out.append("{")
			out.append("    this.Add(GodotSource { node = %d }); // the runner shows the scene this stands for" % (-2 - k))
			carried = _emit_fill(out, lv.nodes, lv.fixed, lv.joints, phys_mode, lv.path) or carried
			out.append("}")
			out.append("")
		var level_paths := levels.map(func(l: Dictionary) -> String: return l.path)
		if not levels.is_empty():
			out.append(PurrLower.levels_code(level_paths, _level_text.contains("Godot.Levels.Named("), false, PackedStringArray(), false).strip_edges(false, true))
			out.append("")

	# Attach baked Box3D / Box2D shapes, settings, and body properties onto dynamically spawned PackedScene entities.
	for flat in [false, true]:
		var made := []
		for idx in resolved_scenes.size():
			if resolved_scenes[idx].is_2d == flat and not (resolved_scenes[idx].body as Dictionary).is_empty():
				made.append({"index": idx, "scene": resolved_scenes[idx]})
		var dim := "2D" if flat else "3D"
		if made.is_empty() or phys_mode != dim.to_lower():
			continue
		out.append("event(EarlySpawned) GodotCSharp_AttachSceneBodies%s(GodotScene gs, mut Box%s.Body body)" % [dim, dim])
		out.append("{")
		for entry in made:
			var b: Dictionary = entry.scene.body
			out.append("    if (gs.scene == %d)" % entry.index)
			out.append("    {")
			for given in PurrLower.body_settings_2d(b) if flat else PurrLower.body_settings_3d(b):
				# The speed the code that spawned it gave it stays
				var unset: String = {"velocity": "if (Math.LengthSq(body.velocity) == 0.0) ", "spin": "if (body.spin == 0.0) ",
					"angularVelocity": "if (Math.LengthSq(body.angularVelocity) == 0.0) "}.get(given[0], "")
				out.append("        %sbody.%s = %s;" % [unset, given[0], given[1]])
			for comp in _body_components(entry.scene).slice(1):
				if comp != "Vehicles.Vehicle":   # the code that made it gave it one
					out.append("        this.Add(%s);" % comp)
			for part in _parts_beside(entry.scene):
				out.append("        Spawn(%s);" % (part % "this"))
			out.append("    }")
		out.append("}")
		out.append("")
		out.append_array(_give_bodies(made, dim))

	# The nodes under the root of a scene code makes
	var nested := false
	for idx in resolved_scenes.size():
		var lines := _spawn_parts(idx, resolved_scenes[idx])
		if lines.is_empty():
			continue
		out.append_array(lines)
		nested = true
		carried = carried or resolved_scenes[idx].carried
	out.append_array(_links.link_handlers())
	if nested:
		out.append(PurrLower.PARTS.replace("\r", ""))
		out.append("")
	if carried:
		out.append(PurrLower.follow_body(phys_mode == "2d"))
		out.append("")

	var wheeled := func(s: Dictionary) -> bool: return s.nodes.any(func(n: Dictionary) -> bool: return n.has("wheel"))
	if wheeled.call({"nodes": scene_nodes}) or resolved_scenes.any(wheeled) or levels.any(wheeled):
		out.append(PurrLowerVehicle.SHOWN.replace("\r", "").strip_edges())
		if game_text.contains("Godot.SetFilter(") or game_text.contains("Godot.SetMask("):   # its own, or another body's
			out.append(PurrLowerVehicle.FOLLOW_MASK.replace("\r", ""))
		out.append("")

	# Embed local event hooks so Purr delivers lifecycle & [On<T>, Local] events to PurrRunner.
	var baked_animators := _with_nested(scene_nodes, resolved_scenes).any(func(n: Dictionary) -> bool: return _plays(n))
	var anim_scenes := []
	for idx in resolved_scenes.size():
		if _plays(resolved_scenes[idx]):
			anim_scenes.append({"index": idx, "desc": resolved_scenes[idx].animator_desc})
	baked_animators = baked_animators or not anim_scenes.is_empty()
	if not anim_scenes.is_empty():
		out.append("event(EarlySpawned) GodotCSharp_AttachSceneAnimators(GodotScene gs, mut Animator.Animated anim)")
		out.append("{")
		for entry in anim_scenes:
			var ad: Dictionary = entry.desc
			out.append("    if (gs.scene == %d)" % int(entry.index))
			out.append("    {")
			out.append("        anim.controller = Animator.Controller.%s;" % str(ad.purr_name))
			if bool(ad.get("apply_root_motion", false)):
				out.append("        anim.applyRootMotion = true;")
			var spd := float(ad.get("speed", 1.0))
			if absf(spd - 1.0) > 0.00001:
				out.append("        anim.speed = %s;" % PurrLower._float(spd))
			if ad.get("walks", "") != "":
				out.append("        this.Add(Animator.RootMotionWalks { %s });" % ad.walks)
			out.append("    }")
		out.append("}")
		out.append("")
	var uses_visibility := game_text.contains("Chunks.") or game_text.contains("Visibility")
	if phys_mode == "2d" and all_bodies.any(func(b: Dictionary) -> bool: return b.get("animatable", false)):
		out.append(PurrLower.animate_2d())
	if phys_mode == "3d" and all_bodies.any(func(b: Dictionary) -> bool: return b.type == "Kinematic"):
		out.append(PurrLower.animate_3d())
		out.append("")
	out.append("[Embed] local event(PlayerJoined heard) PurrEmbed_CS_PlayerJoined() { }")
	out.append("[Embed] local event(verified PlayerJoined heard) PurrEmbed_CS_PlayerJoined_Verified() { }")
	out.append("[Embed] local event(PlayerLeft heard) PurrEmbed_CS_PlayerLeft() { }")
	out.append("[Embed] local event(verified PlayerLeft heard) PurrEmbed_CS_PlayerLeft_Verified() { }")
	if not uses_visibility:
		out.append("[Embed] local event(Spawned heard) PurrEmbed_CS_Spawned_GodotSource(with GodotSource) { }")
	out.append("[Embed] local event(Destroyed heard) PurrEmbed_CS_Destroyed_GodotSource(with GodotSource) { }")
	out.append("[Embed] local event(Shown heard) PurrEmbed_CS_Shown_GodotSource(with GodotSource) { }")
	out.append("[Embed] local event(Hidden heard) PurrEmbed_CS_Hidden_GodotSource(with GodotSource) { }")
	if not resolved_scenes.is_empty() or has_godot_scene:
		if not uses_visibility:
			out.append("[Embed] local event(Spawned heard) PurrEmbed_CS_Spawned_GodotScene(with GodotScene) { }")
		out.append("[Embed] local event(Destroyed heard) PurrEmbed_CS_Destroyed_GodotScene(with GodotScene) { }")
		out.append("[Embed] local event(Shown heard) PurrEmbed_CS_Shown_GodotScene(with GodotScene) { }")
		out.append("[Embed] local event(Hidden heard) PurrEmbed_CS_Hidden_GodotScene(with GodotScene) { }")
	const PKG_PREFIXES := ["Box3D.", "Box2D.", "Chunks.", "Animator.", "Navigation.", "BehaviorTrees.", "Godot."]
	for ev in heard_events:
		var ev_s := str(ev)
		# Game-declared events (even inside C# namespaces like MyGame.MyEvent) are delivered to the embed host
		# automatically; only built-in package events (e.g. Box3D.Contact) need an [Embed] hook.
		var is_pkg := false
		for pref in PKG_PREFIXES:
			if ev_s.begins_with(pref):
				is_pkg = true
				break
		if not is_pkg:
			continue
		var safe := ev_s.replace(".", "_")
		out.append("[Embed] local event(%s heard) PurrEmbed_CS_Heard_%s() { }" % [ev_s, safe])
		out.append("[Embed] local event(verified %s heard) PurrEmbed_CS_Verified_%s() { }" % [ev_s, safe])
	out.append_array(PurrLower.mesh_assets(_mesh_files))
	_mesh_fields.clear()
	var lower := PurrLower.new()
	lower.flat = phys_mode == "2d"
	var text := PurrLowerLayers.resolve(lower, "\n".join(out) + "\n", _layers_in_code(game_text))
	for e in lower.errors:
		diagnostics.append(e.merged({"severity": "error", "notes": []}))
	return text


# What a C# game's code does of collision layers, for PurrLowerLayers.resolve: Lowerer.Godot.cs says a query's mask that may
# leave layer 1 out in a line, `// @layers masks`
static func _layers_in_code(game_text: String) -> Dictionary:
	return {"kept": game_text.contains("Godot.Layers"), "masked": game_text.contains("// @layers masks"),
		"tagged": game_text.contains("Godot.SetLayer(") or game_text.contains("Godot.SetMask(")}


# The lines that spawn a scene's nodes, in its fill (the main scene's or a level's): its static bodies, its simulated
# nodes, the nodes in their fields and its joints; whether a body has a simulated node under it
func _emit_fill(out: PackedStringArray, scene_nodes: Array, fixed_nodes: Array, joint_nodes: Array,
		phys_mode: String, level := "") -> bool:
	var carried := false
	var joined_paths := {}
	for j in joint_nodes:
		var jd: Dictionary = j.get("joint", {})
		if str(jd.get("a", "")) != "":
			joined_paths[str(jd.a)] = true
		if str(jd.get("b", "")) != "":
			joined_paths[str(jd.b)] = true
	var joint_bodies := {}
	var body_var_idx := 0
	var spawned_vars := {}
	var shape_node := func(path: String) -> String: return "" if path == "" else "GodotSource { node = %d }" % (_node_id(path) if level == "" else _level_shape_id(path, level))
	for fx in fixed_nodes:
		if not fx.is_2d:
			for field in _height_fields(fx):
				out.append("    " + field)
		if (fx.is_2d and phys_mode != "2d") or ((not fx.is_2d) and phys_mode != "3d"):
			continue
		var comps := _body_components(fx)
		var binding := "GodotSource" if fx.has("contact_node") else "GodotFixed"
		comps.append("%s { node = %d }" % [binding, fx.id])
		var fpath: String = str(fx.get("path", ""))
		var beside := _parts_beside(fx)
		if joined_paths.has(fpath) or not beside.is_empty() or PurrLowerShape.any(fx):
			body_var_idx += 1
			var bvar := "jb_%d" % body_var_idx
			if joined_paths.has(fpath):
				joint_bodies[fpath] = {"name": bvar, "node": fx}
			out.append("    var %s = Spawn(%s); // %s" % [bvar, ", ".join(comps), fx.name])
			for part in beside:
				out.append("    Spawn(%s);" % (part % bvar))
			for line in _shape_spawns(fx, bvar, spawned_vars, shape_node):
				out.append("    " + line)
		else:
			out.append("    Spawn(%s); // %s" % [", ".join(comps), fx.name])
	var parent_paths := {}
	for n in scene_nodes:
		var pp: String = str(n.get("parent", ""))
		if pp != "":
			parent_paths[pp] = true
	# The nodes with others in their fields, and those others: each by a variable, as two may hold each other
	var held_paths := {}
	for n in scene_nodes:
		for cc in _all_chain_comps(n):
			for held in cc.links.values():
				held_paths[n.path] = true
				for p in held if held is Array else [held]:
					if p != "":
						held_paths[p] = true
	var cars := {}   # the paths of those with wheels, each spawned as a part of its car's body
	for n in scene_nodes:
		if n.has("wheel"):
			cars[n.wheel.car] = true
		if not n.get("bone", {}).is_empty():
			held_paths[n.bone.animator] = true
	var parent_links := []
	for n in scene_nodes:
		var npath_s: String = str(n.get("path", ""))
		var nparent_s: String = str(n.get("parent", ""))
		var carries: bool = parent_paths.has(npath_s) and not (n.body as Dictionary).is_empty()
		carried = carried or carries
		var comps := _node_components(n, carries, spawned_vars)
		comps.append("GodotSource { node = %d }" % n.id)
		var beside := _parts_beside(n)
		var needs_var := (joined_paths.has(npath_s) and not (n.body as Dictionary).is_empty()) or parent_paths.has(npath_s) or nparent_s != "" or not beside.is_empty() or held_paths.has(npath_s) or cars.has(npath_s) or PurrLowerShape.any(n)
		if needs_var:
			body_var_idx += 1
			var bvar := "jb_%d" % body_var_idx
			if joined_paths.has(npath_s) and not (n.body as Dictionary).is_empty():
				joint_bodies[npath_s] = {"name": bvar, "node": n}
			spawned_vars[npath_s] = bvar
			out.append("    var %s = Spawn(%s); // %s" % [bvar, ", ".join(comps), n.name])
			for part in beside:
				out.append("    Spawn(%s);" % (part % bvar))
			for line in _shape_spawns(n, bvar, spawned_vars, shape_node):
				out.append("    " + line)
			if nparent_s != "":
				parent_links.append({"child": bvar, "parent": nparent_s})
		else:
			out.append("    Spawn(%s); // %s" % [", ".join(comps), n.name])
	for link in parent_links:
		if spawned_vars.has(link.parent):
			out.append("    %s.SetParent(%s);" % [link.child, spawned_vars[link.parent]])
	for n in scene_nodes:
		out.append_array(_link_lines(n, spawned_vars))
	for j in joint_nodes:
		if phys_mode == ("2d" if j.joint.get("flat", false) else "3d"):
			out.append_array(_joint_lines(j, joint_bodies))
	return carried


# A scene's joint (PurrLowerJoints), refused as a GDScript game's is; `under`: a scene code makes (_spawn_parts)
func _joint_lines(j: Dictionary, bodies: Dictionary, under := false) -> PackedStringArray:
	var lower := PurrLower.new()
	lower._file = j.get("scene", "")
	var out := PackedStringArray()
	for line in PurrLowerJoints.lines(lower, j, bodies, "this" if under else ""):
		out.append("    " + line)
	for e in lower.errors:
		diagnostics.append(e.merged({"severity": "error", "notes": []}))
	return out


# PurrLower, which writes a GDScript game's bodies: a mesh or a height map it writes to a file is the whole build's
static var _mesh_fields := {}
static var _mesh_files := {}


static func _writer() -> PurrLower:
	var lower := PurrLower.new()
	lower.mesh_fields = _mesh_fields
	lower.mesh_files = _mesh_files
	return lower


# A node as PurrLower has one
static func _for_lower(n: Dictionary) -> Dictionary:
	var s: Array = n.get("scale", [1.0, 1.0, 1.0])
	var its := {"flat": n.is_2d, "class": "C#", "path": n.get("path", "."), "body": n.body}
	if n.is_2d:
		its.merge({"position": n.get("position_2d", Vector2.ZERO), "angle": float(n.get("angle_2d", 0.0)), "scale": Vector2(s[0], s[1])})
	else:
		its.merge({"position": n.get("position", Vector3.ZERO), "rotation": n.get("rotation", Quaternion.IDENTITY), "scale": Vector3(s[0], s[1], s[2])})
	return its


# What puts a node where it is, or at its `place` and `turn` where code says them: its body and the first shape of each
# kind (the others: _parts_beside), or its Transform where it has no body
static func _body_components(n: Dictionary) -> PackedStringArray:
	var its := _for_lower(n)
	if n.is_2d:
		return PackedStringArray(_writer()._place_2d(its, n.get("place", PurrLower._float2(its.position)), n.get("turn", PurrLower._float(its.angle))))
	return PackedStringArray(_writer()._place_3d(its, n.get("place", PurrLower._float3(its.position)), n.get("turn", PurrLower._quat(its.rotation))))


# A simulated node's components but its GodotSource or GodotPart, where it's put: its body or its Transform (both for a
# body with simulated nodes under it, `carries`: Godot_FollowBody), its classes', its tree's and its animator's. A
# car's wheel is on the car's body instead, `names` the variable of each entity spawned before it, which a body on a
# bone goes with too
static func _node_components(n: Dictionary, carries: bool, names := {}) -> PackedStringArray:
	var comps := PackedStringArray()
	var has_body := not (n.body as Dictionary).is_empty()
	if has_body:
		comps.append_array(_body_components(n))
	if n.has("wheel"):
		comps.append_array(PurrLowerVehicle.parts(PurrLower.new(), n, names[n.wheel.car]))
	elif not has_body or carries:
		comps.append(_transform(n))
	for cc in _all_chain_comps(n):
		comps.append(cc["class"] if cc.fields.is_empty() else _component(cc["class"], cc.fields))
	if n.get("animator", false):
		comps.append(PurrBuildAnimator.component_expr(n.get("animator_desc", {})))
	var bone: Dictionary = n.get("bone", {})
	if not bone.is_empty() and names.has(bone.animator):   # (above it in the scene, so spawned before)
		comps.append("Animator.OnBone { animated = %s, %s }" % [names[bone.animator], bone.on])
	return comps


static func _transform(n: Dictionary) -> String:
	return _body_components(n.merged({"body": {}}, true))[0]


# The nodes dragged into a node's fields and its components', sent to them once all are spawned (PurrLower.link_line):
# each class's EarlySpawned has run by then, and what it wrote stays
func _link_lines(n: Dictionary, names: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for cc in _all_chain_comps(n):
		if not cc.links.is_empty():
			var given := _linked_fields(cc, names, true)
			out.append("    " + _links.link_line(names[n.path], cc["class"], given.keys().map(func(field: String): return [field, given[field]] + _link_type(cc, field))))
	return out


# The type of a class's field that holds nodes, [] where the game's text says none
func _link_type(cc: Dictionary, field: String) -> Array:
	var type: String = _link_types.get(cc["class"], {}).get(field, "")
	return [] if type == "" else [type]


# The fields that hold nodes in a game's Purr: {component: {field: type}}, each class by its whole name, which the text
# leaves out where it's the component's own namespace's (`List<Entity<Gun>> Pair;` in `namespace Arena`)
static func _node_field_types(game_text: String) -> Dictionary:
	var namespace_re := RegEx.create_from_string("^namespace ([\\w.]+)$")
	var component_re := RegEx.create_from_string("^\\s*component (\\w+)$")
	var field_re := RegEx.create_from_string("^\\s*(?:\\[[^\\]]*\\]\\s*)*((?:List<)?Entity(?:<([\\w.]+)>)?>?) (\\w+)(?: = .*)?;")
	var found := {}
	var held := []   # [component, field, type, the class it names]
	var space := ""
	var component := ""
	for raw in game_text.split("\n"):
		var line := raw.trim_suffix("\r")
		if line == "}":
			space = ""
		if line.strip_edges() == "}":
			component = ""
		var m := namespace_re.search(line)
		if m != null:
			space = m.get_string(1)
			continue
		m = component_re.search(line)
		if m != null:
			component = m.get_string(1) if space == "" else space + "." + m.get_string(1)
			found[component] = {}
			continue
		m = field_re.search(line) if component != "" else null
		if m != null:
			held.append([component, m.get_string(3), m.get_string(1), m.get_string(2)])
	for field in held:
		var type: String = field[2]
		var within: PackedStringArray = field[0].split(".")
		while field[3] != "" and within.size() > 1:
			within.remove_at(within.size() - 1)
			var whole: String = ".".join(within) + "." + field[3]
			if found.has(whole):
				type = type.replace("Entity<%s>" % field[3], "Entity<%s>" % whole)
				break
		found[field[0]][field[1]] = type
	return found


# A component's fields with the nodes dragged into some of them, each by the variable it's spawned in
func _linked_fields(cc: Dictionary, names: Dictionary, links_only := false) -> Dictionary:
	var given: Dictionary = {} if links_only else cc.fields.duplicate()
	for field in cc.links:
		var held = cc.links[field]
		# Said to be the field's class: a scene's root, `this`, isn't known to have it
		var type: String = _link_types.get(cc.get("class", ""), {}).get(field, "").trim_prefix("List<")
		var said := "%s" if not type.begins_with("Entity<") else type.substr(0, type.find(">") + 1) + "(%s)"
		if held is Array:
			var items := PackedStringArray()
			for i in held.size():
				items.append("default" if held[i] == "" else said % _link_name(cc, field, held[i], names, i))
			given[field] = "[%s]" % ", ".join(items)
		else:
			given[field] = said % _link_name(cc, field, held, names)
	return given


# A resolved Inspector path may point at a presentation-only node. Only the entities spawned here can be linked.
func _link_name(cc: Dictionary, field: String, path: String, names: Dictionary, index := -1) -> String:
	var binding: String = names.get(path, "")
	if binding == "" and cc.get("shapes", []).any(func(s: Array) -> bool: return s[1] == path):
		return "default"   # which _link_shapes said
	if binding == "":
		var slot := field if index < 0 else "%s[%d]" % [field, index]
		diagnostics.append({"file": cc.get("scene", ""), "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: [Export] %s.%s points to '%s', which has no simulation binding. Assign a simulated node, attach a SimulatedIdentity or SimulatedIdentity2D script to the target, or clear the reference." % [
				cc["class"], slot, path], "notes": []})
	return binding


static func _body_physics(nodes: Array, scenes: Array, fixed: Array) -> String:
	# A plain identity may cast rays against only unscripted scenery.
	for group in [nodes, scenes, fixed]:
		for n in group:
			if not (n.body as Dictionary).is_empty():
				return "2d" if n.is_2d else "3d"
	for scene in scenes:
		for n in scene.fixed:
			if not (n.body as Dictionary).is_empty():
				return "2d" if n.is_2d else "3d"
	return "none"


static func _with_nested(scene_nodes: Array, resolved_scenes: Array) -> Array:
	var all := scene_nodes.duplicate()
	for s in resolved_scenes:
		all.append_array(s.nodes)
	return all


# The nodes under the root of the scene code makes as number `idx`, spawned as its root is: each where the root was put
# (its `position` and `rotation`), with its owner, and under it (a body in the world: Godot_PartsGo), then the
# nodes in fields, and the joints. [] for a scene that has none. As PurrLower._nest does for a GDScript game.
func _spawn_parts(idx: int, s: Dictionary) -> PackedStringArray:
	var linked: Array = s.root.get("chain_comps", []).filter(func(cc: Dictionary) -> bool: return not cc.links.is_empty())
	# The root's SimulatedComponent children: their components on the root's entity, which the code that made it can't
	# set (Lowerer.Godot.Nodes.cs spawns the root with its own classes')
	var root_comps := _all_chain_comps({"components": s.root.get("components", [])})
	var shaped := {"path": ".", "body": s.body, "is_2d": s.is_2d, "scale": s.get("scale", [1.0, 1.0, 1.0]), "class": s.get("class", "")}
	if s.nodes.is_empty() and s.fixed.is_empty() and s.joints.is_empty() and linked.is_empty() and root_comps.is_empty() and not PurrLowerShape.any(shaped):
		return PackedStringArray()
	var flat: bool = s.is_2d
	var box := "Box2D" if flat else "Box3D"
	var body: bool = not (s.body as Dictionary).is_empty()
	# One whose class is a plain node's is made with a Transform (GodotCSharp_GiveSceneBodies)
	var by_body: bool = body and s.get("typed_body", s.body.get("type", "") != "Static")
	var names := {".": "this"}
	var bodies := {}
	if body:
		bodies["."] = {"name": "this", "node": {"position": Vector3.ZERO, "rotation": Quaternion.IDENTITY, "position_2d": Vector2.ZERO, "angle_2d": 0.0, "body": s.body}}
	var above := {}
	for n in s.nodes:
		above[n.parent] = true
	s["carried"] = body and above.has(".")
	var out := PackedStringArray()
	if s.carried and by_body:
		out.append("    this.Add(Transform { localPosition = %s, localRotation = %s, localScale = %s });" % [
			"float3(position.x, position.y, 0.0)" if flat else "position",
			"quaternion.AxisAngle(float3(0.0, 0.0, 1.0), rotation)" if flat else "rotation",
			"float3(%s, %s, %s)" % [PurrLower._float(s.scale[0]), PurrLower._float(s.scale[1]), "1.0" if flat else PurrLower._float(s.scale[2])]])
	var shape_node := func(path: String) -> String: return "GodotPart { root = this, node = %d }" % (s.shape_parts[path] if path != "" else -1)
	for line in _shape_spawns(shaped, "this", names, shape_node):
		out.append("    " + line)
	var all: Array = s.fixed + s.nodes
	for k in all.size():
		var n := _under_root(all[k])
		var shown := k - int(s.fixed.size())   # negative for scenery, which never inherits ownership
		var has_body := not (n.body as Dictionary).is_empty()
		var carries: bool = has_body and above.has(n.path)
		s.carried = s.carried or carries
		var comps := _body_components(n) if shown < 0 else _node_components(n, carries, names)
		comps.append("GodotPart { root = this, node = %d }" % n.get("contact_node", maxi(shown, -1)))
		var name := "part_%d" % k
		names[n.path] = name
		if has_body:
			bodies[n.path] = {"name": name, "node": n}
		out.append("    var %s = Spawn(%s); // %s" % [name, ", ".join(comps), n.path])
		for part in _parts_beside(n):
			out.append("    Spawn(%s, GodotPart { root = this, node = -1 });" % (part % name))
		for line in _shape_spawns(all[k], name, names, shape_node):
			out.append("    " + line)
		if shown >= 0:
			out.append("    if (owned) %s.Add(Owner { player = owner.player });" % name)
	for n in s.nodes:
		if (n.body as Dictionary).is_empty() and not n.has("wheel"):
			out.append("    %s.SetParent(%s);" % [names[n.path], names.get(n.parent, "this")])
		out.append_array(_link_lines(n, names))
	for cc in root_comps:
		out.append("    this.Add(%s);" % _component(cc["class"], _linked_fields(cc, names)))
	# The root's own fields, but those the code that made it set
	var params := ""
	for k in linked.size():
		params += ", mut %s held_%d" % [linked[k]["class"], k]
		var given := _linked_fields(linked[k], names, true)
		for field in given:
			var unset := "held_%d.%s.count == 0" % [k, field] if linked[k].links[field] is Array else "held_%d.%s == default" % [k, field]
			out.append("    if (%s) held_%d.%s = %s;" % [unset, k, field, given[field]])
	for j in s.joints:
		if j.joint.get("flat", false) == flat:
			out.append_array(_joint_lines(j, bodies, true))
	var place := PackedStringArray()
	if flat:
		place.append("    var position = %s;" % ("body.position" if by_body else "float2(transform.localPosition.x, transform.localPosition.y)"))
		place.append("    var rotation = %s;" % ("body.angle" if by_body else "2.0 * Math.Atan2(transform.localRotation.value.z, transform.localRotation.value.w)"))
		place.append("    var across = float2(Math.Cos(rotation), Math.Sin(rotation));")
		place.append("    var down = float2(-across.y, across.x);")
	else:
		place.append("    var position = %s;" % ("body.position" if by_body else "transform.localPosition"))
		place.append("    var rotation = %s;" % ("body.rotation" if by_body else "transform.localRotation"))
	# Only what the lines read: a car's wheels go by the car, and a component by neither
	var read := "\n".join(out)
	for k in range(place.size() - 1, -1, -1):
		if RegEx.create_from_string("\\b%s\\b(?! = )" % place[k].get_slice(" ", 5)).search(read) == null:
			place.remove_at(k)
		else:
			read += place[k].get_slice(" = ", 1)
	var holds := "%s.Body body" % box if by_body else "Transform transform"
	if place.is_empty():
		holds = "with " + holds.get_slice(" ", 0)
	if not s.nodes.is_empty():
		params += ", World world"
		place.append("    var owned = world.TryGet<Owner>(this, out var owner);")
	var head := PackedStringArray(["// What's under the root of %s, made with it" % s.path,
		"event(EarlySpawned) GodotCSharp_SpawnScene%d(GodotScene gs, %s%s)" % [idx, holds, params],
		"{", "    if (gs.scene != %d) return;" % idx])
	return head + place + out + PackedStringArray(["}", ""])


# The bodies of the scenes code makes whose root's class is a plain node's (SimulatedIdentity on a RigidBody3D, or on a
# wall): the code made each with a Transform where it put it, and the scene has its body, there. The Transform stays
# for simulated nodes under it (Godot_FollowBody)
static func _give_bodies(made: Array, dim: String) -> PackedStringArray:
	var out := PackedStringArray()
	for entry in made:
		var s: Dictionary = entry.scene
		if s.get("typed_body", s.body.get("type", "") != "Static"):
			continue
		if out.is_empty():
			out.append("event(EarlySpawned) GodotCSharp_GiveSceneBodies%s(GodotScene gs, Transform tr, without Box%s.Body)" % [dim, dim])
			out.append("{")
		var n := {"body": s.body, "is_2d": s.is_2d, "scale": s.scale,
			"place": "tr.localPosition.xy" if s.is_2d else "tr.localPosition",
			"turn": "2.0 * Math.Atan2(tr.localRotation.value.z, tr.localRotation.value.w)" if s.is_2d else "tr.localRotation"}
		out.append("    if (gs.scene == %d)" % entry.index)
		out.append("    {")
		if not s.nodes.any(func(under: Dictionary) -> bool: return under.parent == "."):
			out.append("        this.Remove(Transform);")
		for comp in _body_components(n):
			out.append("        this.Add(%s);" % comp)
		for part in _parts_beside(s):
			out.append("        Spawn(%s);" % (part % "this"))
		out.append("    }")
	if not out.is_empty():
		out.append_array(["}", ""])
	return out


# A node under a scene's root, with the text of where it goes as its root is put: GodotCSharp_SpawnScene<n>'s `position`
# and `rotation`, and in 2D the root's axes
static func _under_root(n: Dictionary) -> Dictionary:
	var put := n.duplicate()
	if n.is_2d:
		put["place"] = _under_root_2d(n.position_2d)
		put["turn"] = "rotation + " + PurrLower._float(n.angle_2d)
	else:
		put["place"] = "position + rotation * " + PurrLower._float3(n.position)
		put["turn"] = "rotation * " + PurrLower._quat(n.rotation)
	return put


static func _under_root_2d(at: Vector2) -> String:
	return "position + across * %s + down * %s" % [PurrLower._float(at.x), PurrLower._float(at.y)]


# The shapes beside a body's own, each the components of the part it is, with %s for the body
static func _parts_beside(n: Dictionary) -> Array:
	if (n.body as Dictionary).is_empty():
		return []
	return _writer()._parts(_for_lower(n)).map(func(part: Array) -> String:
		return "Box%s.Part { of = %%s }, %s" % ["2D" if n.is_2d else "3D", ", ".join(part).replace("%", "%%")])


# A body's height maps, each a static body of its own (PurrLower._height_fields)
static func _height_fields(n: Dictionary) -> PackedStringArray:
	var lower := _writer()
	lower._height_fields(_for_lower(n))
	return PackedStringArray(Array(lower._out).map(func(line: String) -> String: return line.strip_edges()))


# What the match can't hold of these nodes' bodies, as a GDScript game's are said (PurrLower._shapes_held). `scene` is
# the one code makes they are in, "" for the main scene
## A node whose C# keeps it when the scene changes (`Reparent(GetTree().Root)`, its identity's `keeps`, or a base's), where
## its scene file shows it under another node or at its scene's root: the build says so, as GDScript's does
## (PurrLower._keeps_nested). `instanced`: the nodes are under the root of a scene code instantiates
static func keep_problems(nodes: Array, scene: String, by_name: Dictionary, instanced := false) -> Array[Dictionary]:
	var lower := PurrLower.new()
	lower.keep_call = "Reparent(GetTree().Root)"
	for n in nodes:
		var cls: String = str(n.get("class", ""))
		var ident: Dictionary = by_name.get(cls, {})
		for step in 32:   # the class, then the classes it extends, by name
			var keeps = ident.get("keeps")
			if keeps is Dictionary:
				lower.keeps[cls] = {"file": str(keeps.get("file", "")), "line": int(keeps.get("line", 0))}
				break
			ident = by_name.get(str(ident.get("base", "")), {})
			if ident.is_empty():
				break
		lower._keeps_nested(n, scene, instanced)
	for e in lower.errors:
		e.merge({"severity": "error", "notes": []})
	return lower.errors


## A physics body whose class is a plain node's (SimulatedIdentity) and has its place in simulated code (its identity's
## `place`, or a base's), as a GDScript game's is said (PurrLower._on_a_body)
static func place_problems(nodes: Array, scene: String, by_name: Dictionary) -> Array[Dictionary]:
	var lower := PurrLower.new()
	lower.static_bases = true
	for n in nodes:
		var cls: String = str(n.get("class", ""))
		var ident: Dictionary = by_name.get(cls, {})
		if ident.is_empty() or (n.body as Dictionary).is_empty():
			continue
		var chain := []
		while not ident.is_empty() and not ident.name in chain:   # the class, then the classes it extends, by name
			chain.push_front(ident.name)
			var place = ident.get("place")
			if place is Dictionary:
				lower._place_asked[ident.name] = true
				lower._place_lines[ident.name] = {"file": str(place.get("file", "")), "line": int(place.get("line", 0)), "col": 0}
			ident = by_name.get(str(ident.get("base", "")), {})
		lower._classes[cls] = {"base": "SimulatedIdentity2D" if n.is_2d else "SimulatedIdentity", "chain": chain, "file": ""}
		lower._on_a_body(n, scene)
	for e in lower.errors:
		e.merge({"severity": "error", "notes": []})
	return lower.errors


## ...and what the Inspector sets on a car that moves none of its wheels, a warning (PurrLower._said_for_nothing)
static func shape_problems(nodes: Array, scene: String) -> Array[Dictionary]:
	var lower := PurrLower.new()
	lower._placing = scene
	for n in nodes:
		var asked: Dictionary = n.duplicate()
		asked["flat"] = n.is_2d
		lower._shapes_held(asked, scene)
		if (n.body as Dictionary).get("vehicle", {}).values().any(func(v: float) -> bool: return v != 0.0):
			lower._said_for_nothing(n, n.body.vehicle)
	for e in lower.errors:
		e.merge({"severity": "error", "notes": []})
	for w in lower.warnings:
		w.merge({"severity": "warning", "notes": []})
	return lower.errors + lower.warnings


static func _purr_literal(val, shape: int, shapes: Array = []) -> String:
	if typeof(val) >= TYPE_ARRAY: # ...and each packed array
		var of: Dictionary = shapes[shape] if shape >= 0 and shape < shapes.size() else {}
		if val.is_empty() or str(of.get("form", "")) != "list" and int(of.get("length", -1)) != val.size():
			return ""
		var each := PackedStringArray()
		for v in val:
			each.append(_purr_literal(v, int(of.get("element", -1)), shapes))
		return "" if each.has("") else "[%s]" % ", ".join(each)
	match typeof(val):
		TYPE_INT:
			if shape >= 0 and shape < shapes.size():
				var sd = shapes[shape]
				if sd is Dictionary and str(sd.get("form", "")) == "enum":
					var etype := str(sd.get("type", sd.get("enum", "")))
					if etype != "":
						return "%s(%d)" % [etype, int(val)]
			return str(val)
		TYPE_FLOAT:
			return _field_float(val)
		TYPE_BOOL:
			return "true" if val else "false"
		TYPE_VECTOR2:
			var v2: Vector2 = val
			return PurrLower._float2(v2)
		TYPE_VECTOR3:
			return PurrLower._float3(val as Vector3)
		TYPE_QUATERNION:
			return PurrLower._quat(val as Quaternion)
		TYPE_STRING:
			var is_string := shape == -1
			if not is_string and shape >= 0 and shape < shapes.size():
				var sd = shapes[shape]
				if sd is Dictionary and str(sd.get("form", "")) == "string":
					is_string = true
			if is_string:
				return "\"" + PurrLower._escape_str(str(val)) + "\""
	return ""


# A field's float with every digit str() has: a C# `double` holds more than PurrLower._float writes
static func _field_float(v: float) -> String:
	var s := str(v)
	if not ("." in s) and not ("e" in s) and not ("E" in s):
		s += ".0"
	return s


var _links := PurrLower.new()   # Whose link events a build's scenes send (_link_lines)
var _link_types := {}           # What the game's components hold nodes as (_node_field_types)


# A node's number in GodotSource and GodotFixed: its path's hash, the same in every build while its path is, and the
# next free one where another path of this build has it (as GDScript's _node_id), so two nodes are never one
var _node_ids := {}     # path -> id
var _ids_taken := {}    # id -> true


func _node_id(path: String) -> int:
	if _node_ids.has(path):
		return _node_ids[path]
	var id := _hash31(path)
	while _ids_taken.has(id) or id == 0:
		id = (id + 1) & 0x7fffffff
	_ids_taken[id] = true
	_node_ids[path] = id
	return id


static func _hash31(text: String) -> int:
	var h: int = 2166136261
	for b in text.to_utf8_buffer():
		h = ((h ^ int(b)) * 16777619) & 0x7fffffff
	return h


# PurrBuild, which isn't named here: it names this class, and a cycle of names leaks both scripts at exit
static func _build() -> Script:
	return load("res://addons/purr/build/purr_build.gd")
