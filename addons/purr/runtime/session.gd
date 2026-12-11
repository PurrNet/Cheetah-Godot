## Session control for this machine: opening, joining, connecting, leaving, kicking and banning.
##   Session.open()                            # opens this match on Purr's rooms (Session.room holds the code)
##   Session.open(7777)                        # also listens on UDP port 7777 (or Godot's UDP when godot_network is on)
##   Session.join(code)                        # joins a room by its code (or "<address>:<port>" on Godot's UDP)
##   Session.connect_to("192.168.1.20", 7777)  # connects directly over UDP to a host or dedicated server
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


static func _runner() -> PurrRunner:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Purr") as PurrRunner if tree else null


static func _ask(kind: PurrRunner.Request, text := "", number := 0) -> bool:
	var runner := _runner()
	if runner == null:
		push_error("Purr: Session needs the Purr autoload (the plugin adds it): turn the Purr plugin on in Project Settings > Plugins.")
		return false
	return runner.request(kind, text, number)
