## Lowers a Godot 4 .NET project's C# simulated scripts to Purr via `purr-cs --host godot`,
## emitting res://.godot/purr/src/game.purr, purr.packages, and res://.godot/purr/godot.json
## so the rest of PurrBuild (purr unity / purr schedule / purr build --server) and PurrRunner work unchanged.
@tool
class_name PurrBuildCSharp
extends RefCounted

const CS_SIMULATED := "(?m):\\s*(SimulatedIdentity|SimulatedIdentity2D|SimulatedComponent|SimulatedRigidBody3D|SimulatedAnimatableBody3D|SimulatedArea3D|SimulatedRigidBody2D|SimulatedAnimatableBody2D|SimulatedCharacterBody2D|SimulatedArea2D)\\b|\\[(Simulate|On<|Command|View)\\b"

var diagnostics: Array[Dictionary] = []
var output := ""


## Locates the purr-cs executable or DLL: Editor Settings > Purr > Purr CS Path, PURR_CS env,
## beside purr_path, or on PATH. Returns "" when not found.
static func find_purr_cs(purr_path: String) -> String:
	if Engine.is_editor_hint() and EditorInterface.get_editor_settings().has_setting("purr/purr_cs_path"):
		var set: String = EditorInterface.get_editor_settings().get_setting("purr/purr_cs_path")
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
		if sub.begins_with(".") or sub == "bin" or sub == "obj" or (dir == "res://" and sub == "addons"):
			continue
		_walk_cs(dir.path_join(sub), re, out)
	for file in d.get_files():
		if file.get_extension() == "cs":
			var path := dir.path_join(file)
			if re.search(FileAccess.get_file_as_string(path)):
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


## Locates the project's built PurrNet.Simulation.Godot.Api.dll (compiled against the real GodotSharp.dll).
static func _find_godot_api(root: String) -> String:
	var cands := [
		root.path_join(".godot/mono/temp/bin/Debug/PurrNet.Simulation.Godot.Api.dll"),
		root.path_join("addons/purr/csharp/bin/Debug/net8.0/PurrNet.Simulation.Godot.Api.dll"),
		root.path_join("addons/purr/csharp/bin/Release/net8.0/PurrNet.Simulation.Godot.Api.dll"),
	]
	for p in cands:
		if FileAccess.file_exists(p):
			return p
	return ""


## Runs purr-cs --host godot on the project, writing game.purr, game.purr.map, purr.packages, and godot.json.
func lower(purr_path: String, out_dir: String, src_dir: String) -> bool:
	diagnostics.clear()
	output = ""
	var purr_cs := find_purr_cs(purr_path)
	if purr_cs == "":
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: can't find purr-cs for C# simulated scripts. Set Editor Settings > Purr > Purr CS Path or the PURR_CS environment variable to purr-cs (or purr-cs.dll).", "notes": []})
		return false
	var root := ProjectSettings.globalize_path("res://")
	var src_abs := ProjectSettings.globalize_path(src_dir)
	var out_abs := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(src_abs)
	DirAccess.make_dir_recursive_absolute(out_abs)
	var game_purr := src_abs.path_join("game.purr")
	var line_map := src_abs.path_join("game.purr.map")
	var packages_path := src_abs.path_join("purr.packages")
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
		"--packages", packages_path,
		"--godot-manifest", manifest_path,
	]))
	var sharp := _find_godot_sharp(root)
	if sharp != "":
		args.append_array(PackedStringArray(["--godot-sharp", sharp]))
	var api := _find_godot_api(root)
	if api != "":
		args.append_array(PackedStringArray(["--godot-api", api]))
	var lines := []
	var code := OS.execute(cmd, args, lines, true)
	output = "".join(lines)
	_parse_diagnostics(output, root)
	if code == -1:
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: couldn't start %s to lower C# scripts." % cmd, "notes": []})
		return false
	if code != 0:
		if diagnostics.is_empty():
			diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
				"message": "Purr: purr-cs failed with code %d:\n%s" % [code, output.strip_edges()], "notes": []})
		return false
	# Remove empty purr.packages if the game uses no physics
	if FileAccess.file_exists(packages_path) and FileAccess.get_file_as_string(packages_path).strip_edges() == "":
		DirAccess.remove_absolute(packages_path)
	# Write godot.json for PurrRunner
	var godot_json := {
		"scene": ProjectSettings.get_setting("application/run/main_scene", ""),
		"host": "godot-csharp",
		"nodes": [],
		"scenes": [],
		"components": [],
		"views": {},
	}
	var f := FileAccess.open(out_dir.path_join("godot.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(godot_json, "  "))
		f.close()
	return true


func _parse_diagnostics(text: String, root: String) -> void:
	var re := RegEx.create_from_string("^(.+)\\((\\d+),(\\d+)\\):\\s+(error|warning|info)\\s+([A-Z]+\\d+):\\s+(.+)$")
	var root_norm := root.replace("\\", "/")
	if not root_norm.ends_with("/"):
		root_norm += "/"
	for line in text.split("\n", false):
		var m := re.search(line.strip_edges())
		if m == null:
			continue
		var path := m.get_string(1).replace("\\", "/")
		if path.begins_with(root_norm):
			path = "res://" + path.substr(root_norm.length())
		diagnostics.append({
			"file": path,
			"line": int(m.get_string(2)),
			"col": int(m.get_string(3)),
			"severity": m.get_string(4),
			"code": m.get_string(5),
			"message": m.get_string(6),
			"notes": [],
		})
