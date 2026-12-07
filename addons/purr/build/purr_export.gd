## An export of the project brings its game: built by purr as an export has it (optimized, no DEBUG, in a folder of its
## own), staged, and put beside the exported executable in `purr/`: the embed, the game's library as `game.<ext>`, its
## pack, godot.json, schema.json and made-by. The runner of an exported game loads them where they are
## (PurrRunner.game_folder) and writes nothing there. notes/godot/export.md.
@tool
class_name PurrExport
extends EditorExportPlugin

const STAGED := "res://.godot/purr-export/staged"
## The folder beside the exported executable the game's files go in
const TARGET := "purr"


func _get_name() -> String:
	return "Purr"


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var refused := refusal(features)
	if refused != "":
		push_error(refused)
		return
	var staged := stage()
	if staged.error != "":
		push_error(staged.error)
		return
	for file in DirAccess.get_files_at(staged.folder):
		add_shared_object(staged.folder.path_join(file), PackedStringArray(), TARGET)


# The editor's side of the addon (the build, the lowering, this) extends editor classes an export doesn't have
func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if path.begins_with("res://addons/purr/build/") or path == "res://addons/purr/plugin.gd":
		skip()


## Why an export for `features` can't bring the game, "" when it can: purr builds for the system it runs on
static func refusal(features: PackedStringArray) -> String:
	var here := {"Windows": "windows", "Linux": "linux", "macOS": "macos"}.get(OS.get_name(), "")
	for other in ["web", "android", "ios"]:
		if other in features:
			return "Purr: an export for %s doesn't bring the game yet: only Windows, Linux and macOS exports do (notes/godot/export.md). The exported project would run without its match." % other
	for system in ["windows", "linux", "macos"]:
		if system in features and system != here:
			return "Purr: purr builds the game for the system it runs on, and this export is for %s from %s: export it on a %s machine (with that system's purr), or the exported project runs without its match." % [system, OS.get_name(), system]
	return ""


## Builds the export's game and stages what an exported game loads: {folder, error}
static func stage() -> Dictionary:
	var build := PurrBuild.new()
	var built := build.run(true, true)
	# An export waits for the addon's own purr where it's on its way, as it waits for the build
	while not built and build.waiting:
		while PurrToolchain.the().phase == PurrToolchain.Phase.FETCHING:
			OS.delay_msec(100)
		built = build.run(true, true)
	if not built:
		var lines := PackedStringArray()
		for d in build.diagnostics:
			lines.append(PurrDock.line_of(d))
		return {"folder": "", "error": "Purr: the export's game didn't build, so it isn't in the export:\n" + "\n".join(lines)}
	var out := ProjectSettings.globalize_path(PurrBuild.RELEASE_OUT)
	var staged := ProjectSettings.globalize_path(STAGED)
	DirAccess.make_dir_recursive_absolute(staged)
	for old in DirAccess.get_files_at(staged):
		DirAccess.remove_absolute(staged.path_join(old))
	var ext := {"Windows": "dll", "macOS": "dylib"}.get(OS.get_name(), "so")
	var embed := ("purr_embed.%s" if ext == "dll" else "libpurr_embed.%s") % ext
	var game := _newest(out, "game-", "." + ext)
	if game == "":
		return {"folder": "", "error": "Purr: purr built no game library in %s: build again, and read what it said in the Purr panel." % out}
	var copies := {embed: embed, game: "game." + ext, "schema.json": "schema.json", "made-by": "made-by"}
	var pack := _newest(out, "pack-", "")
	if pack != "":
		copies[pack] = "pack"
	for from in copies:
		var err := DirAccess.copy_absolute(out.path_join(from), staged.path_join(copies[from]))
		if err != OK:
			return {"folder": "", "error": "Purr: can't copy %s for the export (%s): build again, or check the project's folder can be written." % [out.path_join(from), error_string(err)]}
	# What the editor's build wrote of the main scene's nodes: the same lowering, so the same nodes
	var err := DirAccess.copy_absolute(ProjectSettings.globalize_path(PurrBuild.OUT.path_join("godot.json")), staged.path_join("godot.json"))
	if err != OK:
		return {"folder": "", "error": "Purr: can't copy godot.json for the export (%s): build the game again." % error_string(err)}
	return {"folder": staged, "error": ""}


# The newest of `<prefix><n><suffix>` in `folder`, by n: purr's builds count up
static func _newest(folder: String, prefix: String, suffix: String) -> String:
	var best := ""
	var best_n := -1
	for f in DirAccess.get_files_at(folder):
		if not f.begins_with(prefix) or not f.ends_with(suffix):
			continue
		var n := f.substr(prefix.length(), f.length() - prefix.length() - suffix.length())
		if n.is_valid_int() and int(n) > best_n:
			best_n = int(n)
			best = f
	return best
