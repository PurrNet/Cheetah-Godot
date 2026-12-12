## One editor launch. Only the local editor helper sees the invitation, passed through its stdin.
@tool
extends RefCounted

const VARIABLE := "PURR_EDITOR_PLAY"
var invitations: Array[String] = []
var host := false
var watch := ""
var _child: Dictionary = {}
var _running := false
var _started := 0
var _last := ""
var _next_check := 0

func show(parent: Control) -> void:
	if EditorInterface.is_playing_scene():
		EditorInterface.get_editor_toaster().push_toast("Stop Play before pairing.")
		return
	var dialog := AcceptDialog.new()
	dialog.title = "Shared Play"
	dialog.get_ok_button().text = "Done"
	var box := VBoxContainer.new()
	dialog.add_child(box)
	var label := Label.new()
	label.text = "Pair for one Play. Start the host first, then join the same match.\nOnly follow someone you trust to run simulation code. Requires Node.js 24."
	box.add_child(label)
	var address := LineEdit.new()
	address.placeholder_text = "Host LAN or VPN IPv4 address and port, e.g. 192.168.1.5:7810"
	box.add_child(address)
	var invite := Button.new()
	invite.text = "Host and copy invitation"
	box.add_child(invite)
	var secret := LineEdit.new()
	secret.secret = true
	secret.placeholder_text = "Paste a private invitation"
	box.add_child(secret)
	var follow := Button.new()
	follow.text = "Follow this host for one Play"
	box.add_child(follow)
	var cancel := Button.new()
	cancel.text = "Cancel sharing"
	box.add_child(cancel)
	var message := Label.new()
	box.add_child(message)
	var refresh := func() -> void:
		var waiting := not invitations.is_empty()
		address.editable = not waiting
		invite.disabled = waiting and not host
		invite.text = "Invite another coworker" if host and waiting else "Host and copy invitation"
		follow.disabled = waiting
		cancel.disabled = not waiting
		message.text = ("Give each invitation privately to one coworker. Invited: %d" % invitations.size() if host else "Following for one Play.") if waiting else ""
		if host and waiting:
			address.text = invitations[0].get_slice("#", 0)
	invite.pressed.connect(func() -> void:
		var endpoint := address.text.strip_edges()
		if not _valid(endpoint):
			message.text = "Enter this machine's IPv4 address and a port from 1 to 65535."
			return
		host = true
		invitations.append(endpoint + "#" + Crypto.new().generate_random_bytes(32).hex_encode())
		DisplayServer.clipboard_set(invitations.back())
		refresh.call())
	follow.pressed.connect(func() -> void:
		var code := secret.text.strip_edges()
		if code.count("#") != 1 or not _valid(code.get_slice("#", 0)) or code.get_slice("#", 1).length() != 64 or not code.get_slice("#", 1).is_valid_hex_number(false):
			message.text = "Paste the complete invitation from the host."
			return
		host = false
		invitations.append(code)
		secret.clear()
		refresh.call())
	cancel.pressed.connect(func() -> void:
		invitations.clear()
		refresh.call())
	refresh.call()
	parent.add_child(dialog)
	dialog.close_requested.connect(dialog.queue_free)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.popup_centered()


func _valid(endpoint: String) -> bool:
	var port := endpoint.get_slice(":", 1)
	var ip := endpoint.get_slice(":", 0)
	return endpoint.count(":") == 1 and ip.is_valid_ip_address() and ip != "0.0.0.0" \
		and port.is_valid_int() and int(port) > 0 and int(port) <= 65535


func start() -> bool:
	if invitations.is_empty():
		return true
	var local := ProjectSettings.globalize_path(PurrBuild.OUT)
	var exe := PurrBuild.find_purr()
	var helper := exe.get_base_dir().path_join("shared-play.mjs")
	var keys := invitations.duplicate()
	invitations.clear()
	watch = local.path_join("play-" + Crypto.new().generate_random_bytes(16).hex_encode())
	if not FileAccess.file_exists(helper) or DirAccess.make_dir_absolute(watch) != OK:
		push_error("Purr: update purr in both editors and check write access to .godot/purr.")
		stop()
		return false
	var latest := {}
	for name in DirAccess.get_files_at(local):
		var target := name
		if name.begins_with("game-") and name.get_extension() in ["dll", "so", "dylib"]:
			target = "game-1." + name.get_extension()
		elif name.begins_with("pack-"):
			target = "pack-1"
		elif not name.begins_with("purr_embed.") and name not in ["godot.json", "schema.json", "made-by"]:
			continue
		if name.get_slice("-", 1).to_int() >= str(latest.get(target, "")).get_slice("-", 1).to_int():
			latest[target] = name
	for target in latest:
		if DirAccess.copy_absolute(local.path_join(latest[target]), watch.path_join(target)) != OK:
			push_error("Purr: failed to stage Shared Play. Check write access to .godot/purr.")
			stop()
			return false
	_child = OS.execute_with_pipe("node", [helper], false)
	if _child.is_empty():
		push_error("Purr: install Node.js 24 on PATH and restart the editor for Shared Play.")
		stop()
		return false
	_send(JSON.stringify({"host": host, "invitations": keys, "exe": exe, "local": local, "watch": watch}))
	OS.set_environment(VARIABLE, watch)
	_started = Time.get_ticks_msec()
	return true


func _send(line: String) -> void:
	var pipe: FileAccess = _child.stdio
	pipe.store_line(line)
	pipe.flush()


func saved() -> void:
	if host and not _child.is_empty():
		_send("save")


func poll(playing: bool, dock: PurrDock) -> void:
	if watch.is_empty():
		return
	if playing and not _running:
		_running = true
		OS.unset_environment(VARIABLE)
	elif not playing and (_running or Time.get_ticks_msec() - _started > 30000):
		stop()
		dock.show_note("")
		return
	if Time.get_ticks_msec() < _next_check or _child.is_empty():
		return
	_next_check = Time.get_ticks_msec() + 250
	var path := watch.path_join("note")
	var note := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	if not _child.is_empty() and not OS.is_process_running(_child.pid):
		_child.clear()
		if not note.begins_with("Error: "):
			note = "Error: Shared Play stopped. Check Node.js 24 and pair again."
	if note != "" and note != _last:
		_last = note
		dock.show_note(note)
		if note.begins_with("Error: "):
			push_warning("Purr: " + note.trim_prefix("Error: "))


func stop() -> void:
	if watch.is_empty():
		return
	OS.unset_environment(VARIABLE)
	if not _child.is_empty():
		_send("stop")
		_child.clear()
	_running = false
	_last = ""
	watch = ""
