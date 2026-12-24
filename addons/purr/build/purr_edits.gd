## Edits in every editor of a match (notes/shared-play.md), its host's or in a Consensus room every player's: the
## editor's side of it, what changed since the build a match runs, joined with what others changed, another's change
## built here for a game whose person said yes, and the asking. The games the
## editor plays (purr_edits_game.gd) have the matches, and speak with this over Godot's debugger.
@tool
extends RefCounted

const CAPTURE := "purr_edits"
const FOLDER := "res://.godot/purr/play"
## There once the person answered Always: this project's on this machine, and in no commit
const ALWAYS := "res://.godot/purr/take-host-edits"
const LARGEST := 32 << 20   # what an edit may unpack to
const KEPT := 8             # builds whose files stay: a game takes the newest, or one just built for it
const ONLY := "and only the code inside methods can change while others are in the match"


## A build of the game this run of the editor made
class _Build:
	var identity := ""        # its simulation's, as hex: what a match says it runs
	var layout := ""
	var pack := ""
	var pack_file := ""       # as `library`
	var files := {}           # what it was built from, by name under its folder: bytes
	var nodes := ""           # its godot.json
	var library := ""         # the newest in the folder it was built in
	var failure := ""

	## `before`: one it may share files with; `scenes`: whose godot.json it has, as none was baked for it
	static func of(source: String, out: String, before: _Build, scenes: _Build = null) -> _Build:
		var b := new()
		b.identity = _identity(out)
		if b.identity == "":
			b.failure = "the build doesn't say its simulation's identity: use the same purr as the others in the match"
			return b
		var schema: Variant = JSON.parse_string(FileAccess.get_file_as_string(out.path_join("schema.json")))
		b.layout = str(schema.get("hash", "")) if schema is Dictionary else ""
		var pack := _newest(out, "pack-", "")
		b.pack_file = pack
		b.pack = FileAccess.get_md5(pack) if pack != "" else ""
		b.nodes = scenes.nodes if scenes != null else FileAccess.get_file_as_string(out.path_join("godot.json"))
		b.library = _newest(out, "game-", _suffix())
		b._read(source, "", before)
		return b

	func _read(root: String, under: String, before: _Build) -> void:
		for sub in DirAccess.get_directories_at(root.path_join(under)):
			if not sub.begins_with("."):
				_read(root, under + sub + "/", before)
		for name in DirAccess.get_files_at(root.path_join(under)):
			# The lowering's facts for this machine's editor (a script's path, its lines) aren't built from
			if name.begins_with(".") or name.get_extension() in ["map", "hints", "tmp"] or name.ends_with(".identities.json"):
				continue
			var bytes := FileAccess.get_file_as_bytes(root.path_join(under + name))
			var same: bool = before != null and before.files.get(under + name) == bytes
			files[under + name] = before.files[under + name] if same else bytes   # one copy, however many builds have it

	static func _identity(out: String) -> String:
		var m := RegEx.create_from_string("#define PURR_SIMULATION_ID \"([0-9a-f]{64})\"").search(
			FileAccess.get_file_as_string(out.path_join("gen/game_identity.c")))
		return m.get_string(1) if m else ""

	static func _suffix() -> String:
		return {"Windows": ".dll", "macOS": ".dylib"}.get(OS.get_name(), ".so")

	static func _newest(folder: String, prefix: String, suffix: String) -> String:
		var best := 0
		for name in DirAccess.get_files_at(folder):
			var number := name.trim_prefix(prefix).trim_suffix(suffix)
			if name.begins_with(prefix) and name.ends_with(suffix) and number.is_valid_int():
				best = maxi(best, int(number))
		return folder.path_join("%s%d%s" % [prefix, best, suffix]) if best > 0 else ""

	# What godot.json says of the nodes each machine's scenes have: its views are this machine's own
	func _scenes() -> Array:
		var of: Variant = JSON.parse_string(nodes)
		return [of.get("scene"), of.get("nodes"), of.get("scenes"), of.get("components")] if of is Dictionary else []

	## Why a match that runs `then` can't take this in, "" when it can
	func unlike(then: _Build) -> String:
		if then.files.get("purr.packages") != files.get("purr.packages"):
			return "the game's packages changed, " + ONLY
		for name in files:
			if not then.files.has(name):
				return "%s is new, %s" % [name, ONLY]
			if not name.ends_with(".purr") and then.files[name] != files[name]:
				return "%s, an asset of the simulation, changed, %s" % [name, ONLY]
		for name in then.files:
			if not files.has(name):
				return "%s is gone, %s" % [name, ONLY]
		if then._scenes() != _scenes():
			return "a scene's simulated nodes changed, " + ONLY
		if then.layout != layout:
			return "the game's data changed (a field or a type), " + ONLY
		if then.pack != pack:
			return "an asset of the simulation changed, " + ONLY
		return ""


## A match that takes only what every machine in it has
class _Match:
	var last := {}            # the project's files as they last were in it
	var looked := ""          # the build that ran and the project's that were compared last
	var offered := ""         # the project's edit that isn't in yet...
	var offers := {}          # ...and the project's files each of them was made of, by identity


var _merger: Object       # PurrSimulation, for what joins two changes to one file
var _machine := Crypto.new().generate_random_bytes(16).hex_encode()
var _debugger: EditorDebuggerPlugin
var _note: Callable   # says a line in the Cheetah panel
var _builds := {}     # this run's, by identity: what a match runs is one of them
var _newest: _Build
var _purr := ""
var _project_args := PackedStringArray()
var _kept: Array[String] = []   # identities whose files are in FOLDER
var _games := {}      # the debugger's sessions that play: their folder, by session id
var _matches := {}    # what their matches run and were offered (_Match), by session id
var _asking := {}     # those whose person is asked
var _dialog: AcceptDialog
var _jobs: Array[Dictionary] = []   # others' edits to build, and this project's joined with them; the first under way
var _thread: Thread


func _init(debugger: EditorDebuggerPlugin, note: Callable) -> void:
	_debugger = debugger
	_note = note


## The project was built for the running game
func built(purr: String, project_args: PackedStringArray) -> void:
	var build := _Build.of(ProjectSettings.globalize_path(PurrBuild.SOURCE), ProjectSettings.globalize_path(PurrBuild.OUT), _newest)
	if build.failure != "":
		return   # a match that asks for it says so
	_purr = purr
	_project_args = project_args
	_newest = build
	_builds[build.identity] = build
	if _games.is_empty():
		return
	_keep(build)
	for id in _matches:
		_matches[id].looked = ""
	for id in _games:
		_send(id, "saved", [])


func heard(message: String, data: Array, id: int) -> void:
	match message.trim_prefix(CAPTURE + ":"):
		"start":
			_start(id)
		"hold":
			var held := _Match.new()
			var runs: _Build = _builds.get(str(data[0]))
			held.last = runs.files if runs != null else {}
			_matches[id] = held
			_cancel(id)
		"runs":
			var m: _Match = _matches.get(id)
			if m == null:
				return
			m.last = m.offers.get(str(data[0]), m.last)
			m.offered = ""
			m.looked = ""
			_cancel(id)
		"drop":   # whether it was this project's, which isn't tried again before a save
			var m: _Match = _matches.get(id)
			if m == null:
				return
			if not data[0]:
				m.looked = ""
			m.offered = ""
			_cancel(id)
		"edit":   # what the project has that the match hasn't
			_edit(id, str(data[0]), data[1])
		"build":
			var identity := str(data[1])
			if _matches.has(id):
				_matches[id].offered = ""
				if not (data[2] as PackedByteArray).is_empty():
					_matches[id].looked = ""   # theirs goes in first, and then this project's as a change of that
			_cancel(id)
			if _newest != null and _newest.identity == identity:
				_keep(_newest)
			# In a room, more than code inside methods: it goes in as this project has the same, which its build says (_edit)
			if (data[2] as PackedByteArray).is_empty() and data[3] and not identity in _kept:
				return
			_jobs.append({"id": id, "running": str(data[0]), "identity": identity, "bytes": data[2]})
			_next_job()
		"ask":
			_ask(id, data[0])
		"over":   # alone, or out of the match
			_matches.erase(id)
			_cancel(id)
			_dismiss(id)
			_note.call("")
		"note":
			_note.call("Purr: " + str(data[0]))
		"warn":
			_warn(str(data[0]))


func gone(id: int) -> void:
	_dismiss(id)
	_matches.erase(id)
	_cancel(id)
	if not _games.has(id):
		return
	_remove(_games[id])
	_games.erase(id)
	_note.call("")


func poll() -> void:
	if _thread == null or _thread.is_alive():
		return
	var said: Dictionary = _thread.wait_to_finish()
	_thread = null
	_made(_jobs.pop_front(), said)
	_next_job()


func stop() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_jobs.clear()
	for id in _games.keys():
		gone(id)
	if _merger != null:
		_merger.free()
		_merger = null


# What was to be built for a match that has moved on. The one under way ends, and says nothing.
func _cancel(id: int) -> void:
	for i in range(_jobs.size() - 1, -1, -1):
		if _jobs[i].id != id:
			continue
		if i == 0 and _thread != null:
			_jobs[i].cancelled = true
		else:
			_jobs.remove_at(i)


func _send(id: int, what: String, data: Array) -> void:
	var session := _debugger.get_session(id)
	if session != null and session.is_active():
		session.send_message(CAPTURE + ":" + what, data)


func _warn(text: String) -> void:
	push_warning("Purr: " + text)
	_note.call("Purr: " + text)
	EditorInterface.get_editor_toaster().push_toast("Purr: " + text, EditorToaster.SEVERITY_WARNING)


func _start(id: int) -> void:
	gone(id)
	var folder := ProjectSettings.globalize_path(FOLDER)
	DirAccess.make_dir_recursive_absolute(folder)
	if _games.is_empty():
		_kept.clear()
		for old in DirAccess.get_directories_at(folder):
			if old != "build":   # purr's own cache in it makes the next edit quick
				_remove(folder.path_join(old))
	_games[id] = folder.path_join("game-%d-%s" % [id, Crypto.new().generate_random_bytes(4).hex_encode()])
	if DirAccess.make_dir_recursive_absolute(_games[id]) != OK:
		push_error("Purr: can't write in %s, so this game takes no edits of a match's host: check the folder's permissions and play again." % FOLDER)
		_games.erase(id)
		return
	_send(id, "start", [_machine, FileAccess.file_exists(ALWAYS), _games[id]])


func _edit(id: int, running: String, room: bool) -> void:
	var m: _Match = _matches.get(id)
	if _newest == null or m == null or m.looked == running + _newest.identity:
		return
	m.looked = running + _newest.identity
	var then: _Build = _builds.get(running)
	if _newest.identity == running:
		m.last = _newest.files
		_undo(id, m, then)
		return
	if then == null:
		_send(id, "held", ["this editor didn't build what the match runs: stop the game and play again"])
		return
	var why := _newest.unlike(then)
	if why != "":
		# It isn't sent. In a room it goes in once everyone has it by themselves
		if room:
			_offer(id, m, _newest, then, _newest, [])
		else:
			_send(id, "held", [why])
		return
	if not room or m.last.is_empty():
		m.last = then.files
	var files := then.files.duplicate()
	var last := m.last.duplicate()
	var over: Array[String] = []   # what another changed the same lines of
	for name: String in _newest.files:
		var mine: PackedByteArray = _newest.files[name]
		var theirs: PackedByteArray = then.files[name]
		var had: PackedByteArray = m.last.get(name, theirs)
		if mine == theirs:
			last[name] = mine
		elif mine != had and theirs != had:
			var merged := _merge(had, mine, theirs)
			files[name] = merged[0]
			if not merged[1]:
				over.append(name.get_file().get_basename())
		elif mine != had:
			files[name] = mine
	m.last = last
	if files == then.files:
		if m.offered != "":
			_undo(id, m, then)
		elif not room:
			_send(id, "held", ["a shared package's code changed, and only the project's own can while others are in the match"])
		return
	if files == _newest.files:
		_offer(id, m, _newest, then, _newest, over)
		return
	_jobs.append({"id": id, "running": running, "identity": "", "then": then, "files": files, "of": _newest, "over": over})
	_next_job()


# Taken back before every machine had it
func _undo(id: int, m: _Match, then: _Build) -> void:
	if m.offered != "":
		_send(id, "edit", [then.identity, _folder_of(then.identity), PackedByteArray(), then.identity, false, ""])
	m.offered = ""


# `code` to the match that runs `then`: made of the project's `of`, which may have others' changes joined with it
func _offer(id: int, m: _Match, code: _Build, then: _Build, of: _Build, over: Array) -> void:
	if not _keep(code):
		_send(id, "held", ["its files can't be copied to %s: check the folder's permissions and free space, and save again" % FOLDER])
		return
	var bytes := PackedByteArray()
	if code.unlike(then) == "":
		var changed := []
		for name: String in code.files:
			if then.files.get(name) != code.files[name]:
				changed.append([name, (code.files[name] as PackedByteArray).get_string_from_utf8()])
		bytes = JSON.stringify(changed).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
	m.offered = code.identity
	m.offers[code.identity] = of.files
	var warning := "" if over.is_empty() else "you and another player changed the same lines of %s, and the match takes yours. To have both, get their change (pull it) and save again." % " and ".join(over)
	_send(id, "edit", [code.identity, _folder_of(code.identity), bytes, then.identity, code.pack != then.pack, warning])


# [the text, whether the two changes were apart]
func _merge(base: PackedByteArray, mine: PackedByteArray, theirs: PackedByteArray) -> Array:
	if _merger == null:
		_merger = ClassDB.instantiate("PurrSimulation")
	return _merger.share_merge(base, mine, theirs)


func _folder_of(identity: String) -> String:
	return ProjectSettings.globalize_path(FOLDER).path_join(identity)


# A build's files where games take it from, whatever is built next
func _keep(build: _Build) -> bool:
	var folder := _folder_of(build.identity)
	DirAccess.make_dir_recursive_absolute(folder)
	var f := FileAccess.open(folder.path_join("godot.json"), FileAccess.WRITE)
	if f == null or not f.store_string(build.nodes):
		return false
	f.close()
	if build.identity in _kept:
		_kept.erase(build.identity)
	elif build.library == "" \
			or DirAccess.copy_absolute(build.library, folder.path_join("game" + _Build._suffix())) != OK \
			or build.pack_file != "" and DirAccess.copy_absolute(build.pack_file, folder.path_join("pack")) != OK:
		return false
	_kept.append(build.identity)
	while _kept.size() > KEPT:
		for old in _kept:
			if old != _newest.identity and old != build.identity:
				_kept.erase(old)
				_remove(_folder_of(old))
				break
	return true


# Another's edit, built here over what the build the match runs was made from, or this project's joined with others': a
# job a worker does, one at a time
func _next_job() -> void:
	while _thread == null and not _jobs.is_empty():
		var job: Dictionary = _jobs[0]
		var why := _lay(job)
		if why == "" and not job.identity in _kept:
			_thread = Thread.new()
			if _thread.start(PurrBuild.invoke_purr.bind(_purr, PackedStringArray(["unity", job.source, "-o", job.out, "--once", "--dev"]) + _project_args)) == OK:
				return
			_thread = null
			why = "this machine's editor couldn't start a build worker"
		_jobs.pop_front()
		_answer_job(job, why)


func _lay(job: Dictionary) -> String:
	if job.identity in _kept:
		return ""
	if job.has("files"):
		return _write(job, job.files)
	var then: _Build = _builds.get(job.running)
	if then == null:
		return "this machine's editor didn't build what the match runs: stop the game, play and join again"
	if (job.bytes as PackedByteArray).is_empty():
		return "the editor that built the edit isn't this game's: stop the game, play and join again"
	# What another machine sent: names, which are looked up, and their text
	var text := (job.bytes as PackedByteArray).decompress_dynamic(LARGEST, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var json := JSON.new()
	var sent: Variant = json.data if json.parse(text) == OK else null
	if not sent is Array:
		return "the edit is malformed: use the same version of the Cheetah addon on both machines"
	var files := then.files.duplicate()
	for file in sent:
		if not file is Array or file.size() != 2 or not file[0] is String or not file[1] is String:
			return "the edit is malformed: use the same version of the Cheetah addon on both machines"
		if not files.has(file[0]) or not file[0].ends_with(".purr"):
			return "the edit changes a file this project doesn't have: sync both projects and join again"
		files[file[0]] = (file[1] as String).to_utf8_buffer()
	job.then = then
	return _write(job, files)


func _write(job: Dictionary, files: Dictionary) -> String:
	# A folder named as the project's, which names the game, with purr's cache in it from edit to edit
	var build := ProjectSettings.globalize_path(FOLDER).path_join("build")
	job.source = build.path_join("src")
	job.out = build.path_join("out")
	DirAccess.make_dir_recursive_absolute(job.source)
	_clear(job.source, "", files)
	for name: String in files:
		var path: String = job.source.path_join(name)
		if FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == files[name]:
			continue
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null or not f.store_buffer(files[name]):
			return "the edit can't be written in %s: check the folder's permissions and free space" % FOLDER
	return ""


func _clear(root: String, under: String, files: Dictionary) -> void:
	for sub in DirAccess.get_directories_at(root.path_join(under)):
		if not sub.begins_with("."):
			_clear(root, under + sub + "/", files)
	for name in DirAccess.get_files_at(root.path_join(under)):
		if not name.begins_with(".") and not files.has(under + name):
			DirAccess.remove_absolute(root.path_join(under + name))


func _made(job: Dictionary, said: Dictionary) -> void:
	var why := ""
	if said.code != 0:
		why = "the edit didn't build: " + str(said.output).strip_edges().left(350)
	else:
		var build := _Build.of(job.source, job.out, job.then, job.then)   # the scenes are this project's
		if build.failure != "":
			why = build.failure
		elif job.identity != "" and build.identity != job.identity:
			why = "the edit builds another simulation here: sync both projects (a package, an asset or another purr can differ) and join again"
		else:
			why = build.unlike(job.then)
			if why == "" and not _keep(build):
				why = "the edit can't be copied to %s: check the folder's permissions and free space" % FOLDER
			_builds[build.identity] = build
			if why == "" and job.identity == "" and not job.get("cancelled", false) and _matches.has(job.id):
				_offer(job.id, _matches[job.id], build, job.then, job.of, job.over)
				return
	_answer_job(job, why)


func _answer_job(job: Dictionary, why: String) -> void:
	if job.get("cancelled", false):
		return
	if job.identity == "":
		if why != "":
			_send(job.id, "held", ["with what the other players changed, %s. Get their changes (pull them) and save again" % why])
	elif why == "":
		var of: _Build = _builds.get(job.identity)
		var runs: _Build = _builds.get(job.running)
		_send(job.id, "built", [job.identity, _folder_of(job.identity), of != null and runs != null and of.pack != runs.pack])
	else:
		_send(job.id, "failed", [why])


func _ask(id: int, room: bool) -> void:
	_asking[id] = true
	if _dialog != null:
		return
	_dialog = AcceptDialog.new()
	_dialog.title = "Player's edits" if room else "The host's edits"
	_dialog.dialog_text = ("Another player" if room else "The host") + " changed the game's code. Run their edits on this machine?\n\nOnly accept from someone you trust: this compiles and runs their code on this machine.\nYour project's files stay as they are."
	_dialog.exclusive = false   # the editor goes on being used
	_dialog.ok_button_text = "This match"
	_dialog.add_button("Always in this project", true, "always")
	_dialog.add_cancel_button("No")
	_dialog.confirmed.connect(_answer.bind(true, false))
	_dialog.custom_action.connect(func(_action: StringName) -> void: _answer(true, true))
	_dialog.canceled.connect(_answer.bind(false, false))
	EditorInterface.popup_dialog_centered(_dialog)
	DisplayServer.window_request_attention()   # the game's window is in front


func _answer(yes: bool, always: bool) -> void:
	if always:
		var f := FileAccess.open(ALWAYS, FileAccess.WRITE)
		if f != null:
			f.store_string("Written by the Cheetah addon: edits other players make in a match run here with nobody asked. Delete this file to be asked again.\n")
	for id in _asking:
		_send(id, "answer", [yes, always])
	_asking.clear()
	_close_dialog()


func _dismiss(id: int) -> void:
	if _asking.erase(id) and _asking.is_empty():
		_close_dialog()


func _close_dialog() -> void:
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null


static func _remove(folder: String) -> void:
	for sub in DirAccess.get_directories_at(folder):
		_remove(folder.path_join(sub))
	for name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
