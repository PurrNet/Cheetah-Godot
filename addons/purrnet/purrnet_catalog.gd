## What the PurrNet Packages window knows and does apart from the editor, so it runs the same in a test: the Godot
## packages purrnet.dev lists, their versions in order, what this project has, and a package's zip put in place.
## notes/godot/packages-window.md.
@tool
class_name PurrNetCatalog
extends RefCounted

## purrnet.dev's API; PURRNET_API names another (a test's server)
const API := "https://purrnet.dev/api"
## The project's addons, where a package's addons/<name>/ goes
const ADDONS := "res://addons"
## What a file that couldn't be replaced while Godot held it open is renamed to, and removed at the next start
const OLD := ".purrnet-old"

const _NAME := "^[A-Za-z0-9_][A-Za-z0-9_.-]*$"


static func api() -> String:
	var other := OS.get_environment("PURRNET_API")
	return other.trim_suffix("/") if other != "" else API


## The packages for Godot in purrnet.dev's answer to /packages?engine=godot, each as the API says it, with "addon"
## (the folder under res://addons) added. A site that doesn't say a package's engine lists none here: it would be
## Unity's. {packages: Array[Dictionary], error: String}
static func parse(text: String) -> Dictionary:
	var answer = JSON.parse_string(text)
	if typeof(answer) != TYPE_DICTIONARY or typeof(answer.get("packages")) != TYPE_ARRAY:
		return {"packages": [], "error": "purrnet.dev answered with something that isn't its list of packages; try Refresh, and if it stays so, update the PurrNet addon."}
	var packages: Array[Dictionary] = []
	for p in answer.packages:
		if typeof(p) != TYPE_DICTIONARY or p.get("engine") != "godot" or p.get("is_hidden", false):
			continue
		var addon := str(p.get("upm_package_name", ""))
		if not _addon_name(addon):
			continue
		var versions: Array = []
		for v in p.get("versions", []):
			if typeof(v) == TYPE_DICTIONARY and Semver.parse(str(v.get("version", ""))).size() > 0:
				versions.append(v)
		versions.sort_custom(func(a, b) -> bool: return Semver.compare(str(a.version), str(b.version)) > 0)
		var package: Dictionary = p.duplicate()
		package.addon = addon
		package.versions = versions
		packages.append(package)
	packages.sort_custom(func(a, b) -> bool:
		var ca := str(a.get("category", "")) if a.get("category") != null else ""
		var cb := str(b.get("category", "")) if b.get("category") != null else ""
		if ca != cb:
			return ca < cb
		if int(a.get("display_order", 0)) != int(b.get("display_order", 0)):
			return int(a.get("display_order", 0)) < int(b.get("display_order", 0))
		return str(a.get("display_name", "")) < str(b.get("display_name", "")))
	return {"packages": packages, "error": ""}


static func _addon_name(name: String) -> bool:
	return name != "" and name != "." and name != ".." and RegEx.create_from_string(_NAME).search(name) != null


## The newest version of a channel ("release" or "dev"), {} with none
static func newest(package: Dictionary, channel: String) -> Dictionary:
	for v in package.get("versions", []):
		if v.get("channel") == channel:
			return v
	return {}


## The versions of a channel, newest first
static func channel_versions(package: Dictionary, channel: String) -> Array:
	return package.get("versions", []).filter(func(v) -> bool: return v.get("channel") == channel)


## The version this project has of an addon (its plugin.cfg's), "" when it hasn't it
static func installed_version(addon: String, addons := ADDONS) -> String:
	var config := ConfigFile.new()
	if config.load(addons.path_join(addon).path_join("plugin.cfg")) != OK:
		return ""
	return str(config.get_value("plugin", "version", "0.0.0"))


## The version an installed package would update to: the newest of the channel it has (a version with a "-" is dev),
## when newer than what it has; {} otherwise
static func update_of(package: Dictionary, addons := ADDONS) -> Dictionary:
	var have := installed_version(package.addon, addons)
	if have == "":
		return {}
	var target := newest(package, "dev" if "-" in have else "release")
	if target.is_empty() and "-" in have:
		target = newest(package, "release")
	if target.is_empty() or Semver.compare(str(target.version), have) <= 0:
		return {}
	return target


## Puts a package's zip in place as addons/<addon>: every file in it is addons/<addon>/..., or the zip is refused and
## nothing changes. A file of the old version that the new one hasn't is removed. A file Godot holds open (a loaded
## GDExtension's library) is renamed aside first and removed at the next start (clean_old). "" or why it failed.
static func install_zip(zip_path: String, addon: String, addons := ADDONS) -> String:
	if not _addon_name(addon):
		return "the package's addon folder \"%s\" isn't a folder name: purrnet.dev lists it wrong; tell PurrNet" % addon
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return "the download isn't a zip Godot can open (%s): try again, and if it stays so, tell PurrNet" % zip_path.get_file()
	var prefix := "addons/%s/" % addon
	var files := PackedStringArray()
	for entry in zip.get_files():
		if entry.ends_with("/"):
			continue
		var bad := not entry.begins_with(prefix) or entry.contains("\\") or entry.begins_with("/") or ":" in entry
		for part in entry.split("/"):
			bad = bad or part == ".." or part == "."
		if bad:
			zip.close()
			return "the package's zip has \"%s\", which isn't inside addons/%s/, so nothing was installed: tell PurrNet" % [entry, addon]
		files.append(entry)
	if files.is_empty() or not files.has(prefix + "plugin.cfg"):
		zip.close()
		return "the package's zip has no addons/%s/plugin.cfg, so it isn't the addon it says; nothing was installed: tell PurrNet" % addon
	var target := addons.path_join(addon)
	var keep := {}
	for entry in files:
		var path := addons.path_join(entry.trim_prefix("addons/"))
		keep[path] = true
		var why := _write(path, zip.read_file(entry))
		if why != "":
			zip.close()
			return why
	zip.close()
	for path in _files_in(target):
		if not keep.has(path) and not path.ends_with(OLD):
			_remove_file(path)
	_remove_empty(target)
	return ""


## Removes addons/<addon>: what Godot holds open is renamed aside, and removed at the next start. "" or why.
static func remove(addon: String, addons := ADDONS) -> String:
	if not _addon_name(addon):
		return "\"%s\" isn't an addon's folder" % addon
	var target := addons.path_join(addon)
	if not DirAccess.dir_exists_absolute(target):
		return ""
	for path in _files_in(target):
		if not path.ends_with(OLD):
			_remove_file(path)
	_remove_empty(target)
	return ""


## Removes what an install or a removal renamed aside, now nothing holds it
static func clean_old(addons := ADDONS) -> void:
	for path in _files_in(addons):
		if path.ends_with(OLD):
			DirAccess.remove_absolute(path)
	for name in DirAccess.get_directories_at(addons):
		_remove_empty(addons.path_join(name))


static func _write(path: String, bytes: PackedByteArray) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		# Held open (Windows doesn't let a loaded library be written): set it aside, and write it anew
		if DirAccess.rename_absolute(path, path + OLD) != OK:
			DirAccess.remove_absolute(path + OLD)
			if DirAccess.rename_absolute(path, path + OLD) != OK:
				return "%s couldn't be replaced (%s): close what has it open (another Godot on this project?) and install again" % [path, error_string(FileAccess.get_open_error())]
		file = FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return "%s couldn't be written (%s): check the project folder can be written to, and install again" % [path, error_string(FileAccess.get_open_error())]
	file.store_buffer(bytes)
	file.close()
	return ""


static func _remove_file(path: String) -> void:
	if DirAccess.remove_absolute(path) != OK:
		DirAccess.remove_absolute(path + OLD)
		DirAccess.rename_absolute(path, path + OLD)


static func _files_in(folder: String) -> PackedStringArray:
	var found := PackedStringArray()
	if not DirAccess.dir_exists_absolute(folder):
		return found
	for name in DirAccess.get_files_at(folder):
		found.append(folder.path_join(name))
	for name in DirAccess.get_directories_at(folder):
		found.append_array(_files_in(folder.path_join(name)))
	return found


static func _remove_empty(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for name in DirAccess.get_directories_at(folder):
		_remove_empty(folder.path_join(name))
	if DirAccess.get_files_at(folder).is_empty() and DirAccess.get_directories_at(folder).is_empty():
		DirAccess.remove_absolute(folder)


## Semantic versions, as purrnet.dev and PurrNet's releases write them ("1.2.3", "1.2.3-beta.4")
class Semver:
	## [major, minor, patch, [pre-release parts]], [] when it isn't one
	static func parse(text: String) -> Array:
		var core := text.trim_prefix("v").get_slice("+", 0)
		var pre := ""
		if "-" in core:
			pre = core.substr(core.find("-") + 1)
			core = core.substr(0, core.find("-"))
		var parts := core.split(".")
		if parts.size() != 3:
			return []
		for p in parts:
			if not p.is_valid_int() or int(p) < 0:
				return []
		return [int(parts[0]), int(parts[1]), int(parts[2]), pre.split(".") if pre != "" else PackedStringArray()]

	## <0, 0 or >0 as a is older than, the same as or newer than b; one that isn't a version is the oldest
	static func compare(a: String, b: String) -> int:
		var x := parse(a)
		var y := parse(b)
		if x.is_empty() or y.is_empty():
			return int(not x.is_empty()) - int(not y.is_empty())
		for i in 3:
			if x[i] != y[i]:
				return 1 if x[i] > y[i] else -1
		var px: PackedStringArray = x[3]
		var py: PackedStringArray = y[3]
		# A release is newer than any of its pre-releases
		if px.is_empty() or py.is_empty():
			return int(px.is_empty()) - int(py.is_empty())
		for i in mini(px.size(), py.size()):
			if px[i] == py[i]:
				continue
			var nx := px[i].is_valid_int()
			var ny := py[i].is_valid_int()
			if nx and ny:
				return 1 if int(px[i]) > int(py[i]) else -1
			if nx != ny:
				return -1 if nx else 1   # numbers come before words
			return 1 if px[i] > py[i] else -1
		return px.size() - py.size()
