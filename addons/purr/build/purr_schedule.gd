## Purr's own schedule of the game, as the last build wrote it (res://.godot/purr/schedule.txt), read into what the
## Schedule window lists: each system under its stage, named as its script has it, with the line that writes it.
## notes/godot/schedule.md.
class_name PurrSchedule
extends RefCounted

const FOLDER := "res://.godot/purr"


## The systems a tick runs, in order, each {stage, name (its script's: `Player._step`), purr (purr's name), how ("per
## entity"), package (a package's or the build's own, not the game's), path, line (res://, or "" and 0), lines}; and
## what follows them (views, event handlers, loops), each {title, lines}. {} with no build.
static func of(folder := FOLDER) -> Dictionary:
	var text := FileAccess.get_file_as_string(folder.path_join("schedule.txt"))
	if text == "":
		return {}
	var outline = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("outline.json")))
	var places := {}
	if outline is Dictionary:
		for d in outline.get("declarations", []):
			places[d.name] = {"file": d.file, "line": int(d.line), "kind": d.kind}
	return read(text, places, PurrProfile.read_map(folder.path_join("src/game.purr.map")))


static func read(text: String, places: Dictionary, map: Dictionary) -> Dictionary:
	var out := {"summary": "", "systems": [], "sections": []}
	var head := RegEx.create_from_string("^stage (\\d+)\\s+(\\S+)\\s+\\((.*)\\)$")
	var into: Array = []
	for raw in text.split("\n"):
		var line := raw.strip_edges(false, true)
		if line == "":
			continue
		var found := head.search(line)
		if found:
			var at := _place(found.get_string(2), places, map)
			into = []
			out.systems.append({"stage": int(found.get_string(1)), "name": at.name, "purr": found.get_string(2),
				"how": found.get_string(3), "package": at.path == "", "path": at.path, "line": at.line, "lines": into})
		elif line.begins_with(" "):
			into.append(line.strip_edges())
		elif out.summary == "":
			out.summary = line
		elif line.ends_with(":"):
			into = []
			out.sections.append({"title": line.trim_suffix(":"), "lines": into})
		# what's left explains the list: the window says it in its tooltip
	return out


# A system's script and line, and its name as the script has it: the lowering writes `_step` of Player as Player__step
static func _place(purr: String, places: Dictionary, map: Dictionary) -> Dictionary:
	var d: Dictionary = places.get(purr, {})
	var at := PurrProfile.place(d.get("file", ""), d.get("line", 0), map)
	if at.is_empty() or not String(at.path).begins_with("res://"):
		return {"name": purr, "path": "", "line": 0}
	var shown := purr
	var longest := 0
	for other: String in places:
		if places[other].kind == "component" and other.length() > longest and purr.begins_with(other + "_"):
			longest = other.length()
			shown = other + "." + purr.substr(longest + 1)
	return {"name": shown, "path": at.path, "line": int(at.line)}
