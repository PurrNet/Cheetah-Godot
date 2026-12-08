## The PurrNet project's link, as Unity shows it on PurrTransport's inspector: the linked project and Unlink, or a
## warning and "Sign In & Link Free Project" (PurrNetProjectLink). At the top of the Purr panel, which every project
## with the Purr addon has, and of a PurrRunner's inspector. notes/purrlay.md.
@tool
class_name PurrNetLinkRow
extends VBoxContainer

## The link shown; the editor's shared one when none is given
var link: PurrNetProjectLink


func _enter_tree() -> void:
	if link == null:
		link = PurrNetProjectLink.shared()
	if not link.changed.is_connected(_fill):
		link.changed.connect(_fill)
	_fill()


func _exit_tree() -> void:
	if link.changed.is_connected(_fill):
		link.changed.disconnect(_fill)


func _fill() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	if PurrNetProjectLink.linked():
		var line := HBoxContainer.new()
		var name := Label.new()
		name.text = "Project: %s  (Editor & builds)" % PurrNetProjectLink.project_name()
		name.tooltip_text = "Matches on PurrLay, PurrNet's relay, belong to this PurrNet project: isolated from every other project, and shown live on its dashboard."
		name.mouse_filter = Control.MOUSE_FILTER_PASS
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name.clip_text = true
		line.add_child(name)
		var unlink := Button.new()
		unlink.text = "Unlink"
		unlink.tooltip_text = "Forget the project here; it stays on purrnet.dev"
		unlink.pressed.connect(func() -> void:
			link.problem = PurrNetProjectLink.unlink()
			link.changed.emit())
		line.add_child(unlink)
		add_child(line)
	else:
		var line := HBoxContainer.new()
		var warning := Label.new()
		warning.text = "No PurrNet project linked: matches on PurrLay go on its shared test relay, not for production. Link a free project before you ship."
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warning.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		warning.add_theme_color_override("font_color", _color("warning_color"))
		line.add_child(warning)
		var button := Button.new()
		button.text = link.label()
		button.disabled = link.busy()
		button.pressed.connect(link.start)
		line.add_child(button)
		add_child(line)
	if link.problem != "":
		var problem := Label.new()
		problem.text = link.problem
		problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		problem.add_theme_color_override("font_color", _color("error_color"))
		add_child(problem)


func _color(name: String) -> Color:
	return EditorInterface.get_editor_theme().get_color(name, "Editor") if Engine.is_editor_hint() else Color.WHITE
