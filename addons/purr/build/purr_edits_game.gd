## Edits in every editor of a match (notes/shared-play.md), its host's or in a Consensus room every player's: the game's
## side of it, for a game the editor plays: what the match says goes to the editor over Godot's debugger (purr_edits.gd), and what it built is put in
## when the match says so. No export has it.
extends Node

## purr/share.h's events and words
enum Said { HOLD = 1, RELEASE = 2, ASK = 3, BUILD = 4, SWAP = 5, DROP = 6, NOTE = 7, WARN = 8, RUNS = 9 }
enum Say { ACCEPT = 1, DECLINE = 2, OFFER = 3, READY = 4, FAILED = 5, APPLIED = 6 }
const CAPTURE := "purr_edits"
const IDENTITY := 64

var _runner: PurrRunner
var _machine := ""
var _always := false
var _folder := ""     # where the match takes builds from while it's held
var _held := false    # it runs only what every machine in it has
var _room := false    # ...and has no host: everyone's edits go in, at a tick the players agree on
var _running := ""    # ...which is this build
var _number := 0      # the last put in _folder
var _pack := 0        # ...and the last pack, counted on from the project's
var _coming := ""     # another's edit that isn't in yet...
var _sent := false    # ...which came with its files: this machine's go in after it
var _offered := ""    # this machine's own that isn't in yet
var _displaces := false   # ...and took another's place, whose DROP is still to come
var _swapping := ""   # the one the match is taking in
var _places := {}     # builds ready to be put in: their folders, by identity...
var _packs := {}      # ...and those whose assets aren't what runs


func follow(runner: PurrRunner) -> void:
	_runner = runner
	runner.add_child(self)


func _ready() -> void:
	_runner.logged.connect(_logged)
	EngineDebugger.register_message_capture(CAPTURE, _told)
	EngineDebugger.send_message(CAPTURE + ":start", [])


func _exit_tree() -> void:
	EngineDebugger.unregister_message_capture(CAPTURE)


func _process(_delta: float) -> void:
	if _machine == "" or not _runner.simulation.is_running():
		return
	while true:
		var said: Array = _runner.simulation.share_next()
		if said.is_empty():
			return
		_heard(said[0], said[1])


func _to_editor(what: String, data: Array) -> void:
	EngineDebugger.send_message(CAPTURE + ":" + what, data)


func _say(word: Say, bytes := PackedByteArray()) -> bool:
	return _runner.simulation.share_say(word, bytes)


func _heard(event: int, bytes: PackedByteArray) -> void:
	match event:
		Said.HOLD:
			_held = true
			_number = 0
			_pack = _newest_pack(_runner.game_folder())
			_room = bytes.size() > IDENTITY
			_running = bytes.slice(0, IDENTITY).get_string_from_ascii()
			_forget()
			_to_editor("hold", [_running, _room])
			for old in DirAccess.get_files_at(_folder):
				DirAccess.remove_absolute(_folder.path_join(old))
			_runner.simulation.reload_from(_folder)
			_offer()   # one saved before anyone came
		Said.RELEASE:
			_held = false
			_room = false
			_forget()
			_places.clear()
			_packs.clear()
			_runner.held_folder = ""
			_runner.simulation.reload_from("")   # the project's newest build, and whoever is met next is asked about anew
			_runner.simulation.share(_machine, 1 if _always else 0)
			_to_editor("over", [])
		Said.ASK:
			_to_editor("ask", [_room])
		Said.BUILD:
			_coming = bytes.slice(0, IDENTITY).get_string_from_ascii()
			_sent = bytes.size() > IDENTITY
			_offered = ""
			_to_editor("build", [_running, _coming, bytes.slice(IDENTITY), _room])
		Said.SWAP:
			_swap(bytes.get_string_from_ascii())
		Said.DROP:
			if _displaces:
				_displaces = false
				return
			_to_editor("drop", [_offered != ""])
			_forget()
			_offer()   # this machine's own, which waited for theirs
		Said.RUNS:
			_running = bytes.get_string_from_ascii()
			_to_editor("runs", [_running])
			_forget()
			_offer()   # what this machine changed and isn't in it, as a change of it
		Said.NOTE:
			_to_editor("note", [bytes.get_string_from_utf8()])
		Said.WARN:
			_to_editor("warn", [bytes.get_string_from_utf8()])


func _forget() -> void:
	_swapping = ""
	_coming = ""
	_sent = false
	_offered = ""
	_displaces = false


# A match with others in it takes its host's edits alone, and a room with no host everyone's, from every machine at once
func _offer() -> void:
	# In a room one saved while the last waits for the players to agree may take its place, which is the match's to say
	if _held and (_room or _swapping == "" and _runner.simulation.status().server) and not (_coming != "" and _sent):
		_to_editor("edit", [_running, _room])


# `bytes`: none for what the others can't be sent. False where the match runs another by now, and says so next
func _say_offer(identity: String, from: String, bytes: PackedByteArray) -> bool:
	if not _held or from != _running or not _room and _swapping != "" or not _say(Say.OFFER, (identity + from).to_ascii_buffer() + bytes):
		return false
	_displaces = _coming != "" and _coming != identity and _swapping == ""
	if _displaces:
		_coming = ""
	_offered = identity
	return true


# Of the project's packs: the match looks for the next number
func _newest_pack(folder: String) -> int:
	var best := 0
	for name in DirAccess.get_files_at(folder):
		if name.begins_with("pack-") and name.trim_prefix("pack-").is_valid_int():
			best = maxi(best, int(name.trim_prefix("pack-")))
	return best


func _place(identity: String, folder: String, new_pack: bool) -> void:
	_places[identity] = folder
	_packs.erase(identity)
	if new_pack:
		_packs[identity] = true


func _swap(identity: String) -> void:
	var from: String = _places.get(identity, "")
	_places.erase(identity)
	var suffix: String = {"Windows": ".dll", "macOS": ".dylib"}.get(OS.get_name(), ".so")
	var library := _folder.path_join("game-%d%s" % [_number + 1, suffix])
	# The match looks for the library by name, so it gets it whole, and with its scenes' nodes and its assets there
	if from != "" and _packs.erase(identity):
		_pack += 1
		var pack := _folder.path_join("pack-%d" % _pack)
		if DirAccess.copy_absolute(from.path_join("pack"), pack + ".tmp") != OK or DirAccess.rename_absolute(pack + ".tmp", pack) != OK:
			from = ""
	if from == "" or DirAccess.copy_absolute(from.path_join("godot.json"), _folder.path_join("godot.json")) != OK \
			or DirAccess.copy_absolute(from.path_join("game" + suffix), library + ".tmp") != OK \
			or DirAccess.rename_absolute(library + ".tmp", library) != OK:
		_say(Say.FAILED, "the build can't be copied to .godot/purr/play: check the folder's permissions and free space".to_utf8_buffer())
		return
	_number += 1
	_swapping = identity
	_runner.held_folder = _folder


func _logged(kind: int, text: String) -> void:
	if _swapping == "":
		return
	if kind == PurrRunner.Log.RELOADED and not _room:   # a room's players agree on its tick, and RUNS says it
		_running = _swapping
		_forget()
		_say(Say.APPLIED)
		_to_editor("runs", [_running])
		_offer()   # one saved meanwhile
	elif kind == PurrRunner.Log.STARTED_OVER:
		_swapping = ""
		_say(Say.FAILED, text.to_utf8_buffer())


# What the editor says
func _told(message: String, data: Array) -> bool:
	match message:
		"start":
			_machine = data[0]
			_always = data[1]
			_folder = data[2]
			_runner.simulation.share(_machine, 1 if _always else 0)
		"saved":
			_offer()
		"edit":
			_place(data[0], data[1], data[4])
			if _say_offer(data[0], data[3], data[2]) and data[5] != "":
				_to_editor("warn", [data[5]])
		"held":
			if _held:
				_to_editor("warn", ["your edit waits and the match plays on without it: %s. It goes in once you are alone in the match, or in the next one." % data[0]])
		"built":
			_place(data[0], data[1], data[2])
			_say(Say.READY, (data[0] as String).to_ascii_buffer())   # refused when the host has another by now
		"failed":
			_say(Say.FAILED, (data[0] as String).to_utf8_buffer())
		"answer":
			_always = _always or data[1]
			_say(Say.ACCEPT if data[0] else Say.DECLINE)
		_:
			return false
	return true
