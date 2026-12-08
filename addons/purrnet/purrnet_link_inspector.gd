## The project link at the top of a PurrRunner's inspector, as Unity shows it on PurrTransport's: the linked PurrNet
## project, or a warning and "Sign In & Link Free Project" (PurrNetProjectLink). notes/purrlay.md.
@tool
extends EditorInspectorPlugin

var link: PurrNetProjectLink


func _can_handle(object: Object) -> bool:
	return PurrNetProjectLink.shows_on(object)


func _parse_begin(_object: Object) -> void:
	var row := VBoxContainer.new()
	_fill(row)
	var refill := _fill.bind(row)
	link.changed.connect(refill)
	row.tree_exiting.connect(func() -> void:
		if link.changed.is_connected(refill):
			link.changed.disconnect(refill))
	add_custom_control(row)


func _fill(row: VBoxContainer) -> void:
	if not is_instance_valid(row):
		return
	for child in row.get_children():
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
		row.add_child(line)
	else:
		var warning := Label.new()
		warning.text = "No PurrNet project linked: matches on PurrLay go on its shared test relay, not for production. Link a free project before you ship."
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warning.add_theme_color_override("font_color", EditorInterface.get_editor_theme().get_color("warning_color", "Editor"))
		row.add_child(warning)
		var button := Button.new()
		button.text = link.label()
		button.disabled = link.busy()
		button.pressed.connect(link.start)
		row.add_child(button)
	if link.problem != "":
		var problem := Label.new()
		problem.text = link.problem
		problem.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		problem.add_theme_color_override("font_color", EditorInterface.get_editor_theme().get_color("error_color", "Editor"))
		row.add_child(problem)
