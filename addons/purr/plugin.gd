## The editor's side of Purr: builds the game before Play (a problem stops Play, and is listed at its script's line),
## checks the simulated scripts as each is saved, and runs the game through an autoload, PurrRunner, so a scene needs
## nothing added. notes/godot/editor.md.
@tool
extends EditorPlugin

const AUTOLOAD := "Purr"
const SETTING := "purr/purr_path"

var _dock: PurrDock
var _checking := false


func _enter_tree() -> void:
	var settings := EditorInterface.get_editor_settings()
	if not settings.has_setting(SETTING):
		settings.set_setting(SETTING, "")
	settings.set_initial_value(SETTING, "", false)
	settings.add_property_info({"name": SETTING, "type": TYPE_STRING, "hint": PROPERTY_HINT_GLOBAL_FILE,
		"hint_string": "*.exe" if OS.get_name() == "Windows" else ""})
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD):
		add_autoload_singleton(AUTOLOAD, "res://addons/purr/runtime/purr_runner.gd")
	_dock = PurrDock.new()
	_dock.name = "Purr"
	add_control_to_bottom_panel(_dock, "Purr")
	add_tool_menu_item("Purr: Build", _build_now)
	add_tool_menu_item("Purr: Check", _check_now)
	resource_saved.connect(_saved)
	_actions = _input_map()
	ProjectSettings.settings_changed.connect(_settings_changed)
	EditorInterface.get_script_editor().editor_script_changed.connect(_highlight)
	_export = PurrExport.new()
	add_export_plugin(_export)


var _export: PurrExport


func _exit_tree() -> void:
	resource_saved.disconnect(_saved)
	ProjectSettings.settings_changed.disconnect(_settings_changed)
	EditorInterface.get_script_editor().editor_script_changed.disconnect(_highlight)
	if _export:
		remove_export_plugin(_export)
		_export = null
	remove_tool_menu_item("Purr: Build")
	remove_tool_menu_item("Purr: Check")
	if _dock:
		remove_control_from_bottom_panel(_dock)
		_dock.queue_free()
		_dock = null


func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/" + AUTOLOAD):
		remove_autoload_singleton(AUTOLOAD)


## Before Play: the game is built, or Play doesn't start and the dock says why
func _build() -> bool:
	return _run(true)


func _build_now() -> void:
	_run(true)


func _check_now() -> void:
	_run(false)


# A saved simulated script is checked (purr schedule: no native build), and the dock shows what's wrong at once; while
# the game plays it's built, and the running game swaps the new build in (hot reload). A saved scene is checked too,
# as the match is baked from the main scene and the scenes code instantiates.
func _saved(resource: Resource) -> void:
	if _checking:
		return
	if resource is GDScript:
		var source: String = (resource as GDScript).source_code
		if not RegEx.create_from_string(PurrBuild.SIMULATED_SCRIPT).search(source) and not PurrBuild.is_simulated(resource as GDScript):
			return
	elif not (resource is PackedScene):
		return
	_run(EditorInterface.is_playing_scene())


# The InputMap changed (Project Settings > Input Map): the actions the match reads are written from it, so check again
func _settings_changed() -> void:
	var actions := _input_map()
	if actions == _actions or _checking:
		return
	_actions = actions
	_run(false)


var _actions := ""
var _diagnostics: Array = []
var _marked: Array = []   # [CodeEdit, line] given a background: cleared at the next check
const ERROR_LINE := Color(0.9, 0.2, 0.2, 0.25)
const WARNING_LINE := Color(0.9, 0.7, 0.1, 0.2)


## Each problem's line in the scripts open in the script editor, tinted (an error red, a warning amber), until the next
## check; a script opened later is tinted as it opens
func _highlight(_script = null) -> void:
	for m in _marked:
		if is_instance_valid(m[0]) and m[1] < (m[0] as CodeEdit).get_line_count():
			(m[0] as CodeEdit).set_line_background_color(m[1], Color(0, 0, 0, 0))
	_marked.clear()
	var editor := EditorInterface.get_script_editor()
	var scripts := editor.get_open_scripts()
	var views := editor.get_open_script_editors()
	for i in mini(scripts.size(), views.size()):
		var code := views[i].get_base_editor() as CodeEdit
		if code == null:
			continue
		for d in _diagnostics:
			var line: int = d.line - 1
			if d.file == scripts[i].resource_path and line >= 0 and line < code.get_line_count():
				code.set_line_background_color(line, ERROR_LINE if d.severity == "error" else WARNING_LINE)
				_marked.append([code, line])

static func _input_map() -> String:
	var out := PackedStringArray()
	for p in ProjectSettings.get_property_list():
		if str(p.name).begins_with("input/"):
			out.append("%s=%s" % [p.name, var_to_str(ProjectSettings.get_setting(p.name))])
	return "\n".join(out)


func _run(full: bool) -> bool:
	_checking = true
	var build := PurrBuild.new()
	var ok := build.run(full)
	_checking = false
	_dock.show_result(build, full)
	_diagnostics = build.diagnostics
	_highlight()
	var errors := 0
	for d in build.diagnostics:
		if d.severity == "error":
			errors += 1
			printerr(PurrDock.line_of(d))
	if not ok:
		var first: Dictionary = build.diagnostics[0] if not build.diagnostics.is_empty() else {"message": "the build failed"}
		EditorInterface.get_editor_toaster().push_toast("Purr: %d problem%s: %s" % [errors, "" if errors == 1 else "s", first.message],
			EditorToaster.SEVERITY_ERROR)
		make_bottom_panel_item_visible(_dock)
	elif full:
		print("Purr: built the game")
	return ok
