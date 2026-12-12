## Session control for this machine: opening, joining, connecting, leaving, kicking and banning.
##   Session.open()                            # opens this match on Purr's rooms (Session.room holds the code)
##   Session.open(7777)                        # also listens on UDP port 7777 (or Godot's UDP when godot_network is on)
##   Session.join(code)                        # joins a room by its code (or "<address>:<port>" on Godot's UDP)
##   Session.connect_to("192.168.1.20", 7777)   # connects over native UDP to a peer host (godot_network = false)
##   Session.connect_to("192.168.1.20/0", 7777) # creates a match on a dedicated server (join with Session.room)
##   Session.leave()                           # leaves the current match
class_name Session
extends Object


## The room code (on Purr's rooms) or "<address>:<port>" (on Godot's UDP) for others to join, "" while not open.
static var room: String:
	get:
		var runner := _runner()
		return str(runner.status.get("room", "")) if runner else ""


## Starts a match on this machine (leaves any match it is in first).
static func start() -> bool:
	return _ask(PurrRunner.Request.START)


## Lets others join the match this machine runs. With `port > 0`, also listens on that UDP port.
static func open(port: int = 0) -> bool:
	return _ask(PurrRunner.Request.OPEN, "", port)


## Stops new players from joining the match this machine runs; players already in stay.
static func close() -> bool:
	return _ask(PurrRunner.Request.CLOSE)


## Joins the match in the room with `code` (its host's `Session.room`). Leaves any match it is in first.
static func join(code: String) -> bool:
	return _ask(PurrRunner.Request.JOIN, code)


## Connects directly to the match at `address` (such as "192.168.1.20" or "127.0.0.1/0") on `port`.
static func connect_to(address: String, port: int = 7777) -> bool:
	return _ask(PurrRunner.Request.CONNECT, address, port)


## Leaves the current match.
static func leave() -> bool:
	return _ask(PurrRunner.Request.LEAVE)


## Ends the match this machine runs for every player.
static func end() -> bool:
	return _ask(PurrRunner.Request.END)


## Sends a player on another machine out of the match this machine runs.
static func kick(player: int, message: String = "") -> bool:
	return _ask(PurrRunner.Request.KICK, message, player)


## Sends every player on another machine out of the match this machine runs.
static func kick_all(message: String = "") -> bool:
	return _ask(PurrRunner.Request.KICK_ALL, message)


## Kicks a player and keeps them out for the rest of this match.
static func ban(player: int, message: String = "") -> bool:
	return _ask(PurrRunner.Request.BAN, message, player)


## Lifts a ban so the player may join again while the match is open.
static func unban(player: int) -> bool:
	return _ask(PurrRunner.Request.UNBAN, "", player)


## Keeps the last `seconds` of ticks for time travel and recording (0 disables).
static func set_time_travel(seconds: float) -> void:
	var runner := _runner()
	if runner:
		runner.set_time_travel(seconds)


## Pauses the match (or recording) to inspect or scrub kept ticks.
static func pause() -> bool:
	var runner := _runner()
	return runner.pause() if runner else false


## Resumes the match from its latest tick (or resumes recording playback).
static func resume() -> bool:
	var runner := _runner()
	return runner.resume() if runner else false


## While paused, steps one tick forward.
static func step() -> bool:
	var runner := _runner()
	return runner.step() if runner else false


## While paused or replaying, shows the world after `tick` ticks.
static func show_tick(tick: int) -> bool:
	var runner := _runner()
	return runner.show_tick(tick) if runner else false


## While paused on an earlier tick, rewinds the match to that tick and continues from there.
static func continue_from_here() -> bool:
	var runner := _runner()
	return runner.continue_from_here() if runner else false


## Returns the current `.purrrec` recording bytes (empty if time travel is off).
static func recording() -> PackedByteArray:
	var runner := _runner()
	return runner.recording() if runner else PackedByteArray()


## Saves the current `.purrrec` recording to `path`.
static func save_recording(path: String) -> bool:
	var runner := _runner()
	return runner.save_recording(path) if runner else false


## Replays a `.purrrec` recording from its first tick, paused.
static func replay(bytes: PackedByteArray) -> bool:
	var runner := _runner()
	return runner.replay(bytes) if runner else false


## Ends replay mode and returns to the match.
static func end_replay() -> void:
	var runner := _runner()
	if runner:
		runner.end_replay()


## Returns the current time-travel status dictionary (`first`, `kept`, `last`, `shown`, `hash`, `paused`, ...).
static func travel() -> Dictionary:
	var runner := _runner()
	return runner.travel() if runner else {}


## Returns the full unblended inspect snapshot packet of the currently shown tick.
static func inspect_packet() -> PackedByteArray:
	var runner := _runner()
	return runner.inspect_packet() if runner else PackedByteArray()


static func _runner() -> PurrRunner:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Purr") as PurrRunner if tree else null


static func _ask(kind: PurrRunner.Request, text := "", number := 0) -> bool:
	var runner := _runner()
	if runner == null:
		push_error("Purr: Session needs the Purr autoload (the plugin adds it): turn the Purr plugin on in Project Settings > Plugins.")
		return false
	return runner.request(kind, text, number)
