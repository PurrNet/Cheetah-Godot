## The debugger's side of Purr: a Purr tab in each session (purr_profile_tab.gd), which hears the game's profiler.
## notes/godot/profiler.md.
@tool
class_name PurrDebugger
extends EditorDebuggerPlugin

var _tabs := {}   # session id to its tab


func _has_capture(capture: String) -> bool:
	return capture == PurrProfile.NAME


func _capture(message: String, data: Array, session_id: int) -> bool:
	if not _tabs.has(session_id):
		return false
	if message == PurrProfile.NAME + ":ready":   # the game's profiler is there: Record said to it now
		_tabs[session_id].started()
		return true
	if message != PurrProfile.NAME + ":profile" or data.is_empty():
		return false
	_tabs[session_id].take(data[0])
	return true


func _setup_session(session_id: int) -> void:
	var tab := PurrProfileTab.new()
	var session := get_session(session_id)
	tab.session = session
	session.add_session_tab(tab)
	_tabs[session_id] = tab
