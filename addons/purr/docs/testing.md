<!-- Written by the framework's docs tool from its shared page testing.md: edit that page and write it again, not this file. -->

# Testing your game

A test plays the match as a player would: it starts the match, presses keys, lets ticks run and reads what the match
did. The match runs the same way in a test as in Play, so what a test reads is what a player gets.
The web examples use the starter's `Runner`. The other examples play [the arena shooter](shooter.md).

## Tests without a window

A test is a script Godot runs with `--script`, with no window and no editor: it opens the main scene, presses keys,
waits for ticks and reads what the match did.

### Set up the project without the editor

Turning the plugin on in the editor writes two things into `project.godot`. On a machine that never opens the editor
(a CI runner, a fresh checkout), write them yourself:

```
[autoload]

Purr="*res://addons/purr/runtime/purr_runner.gd"

[editor_plugins]

enabled=PackedStringArray("res://addons/purr/plugin.cfg")
```

`Purr` is the node that runs the match on this machine. Input Map actions written by hand are `move_left={...}`, with no
quotes around the name: Godot ignores a quoted one.

### Build the game

```gdscript
# tests/build_game.gd
extends SceneTree


func _initialize() -> void:
	var build := PurrBuild.new()
	var ok := build.run(true)
	for problem in build.diagnostics:
		printerr(PurrDock.line_of(problem))
	if not ok and build.diagnostics.is_empty():
		printerr("Simulation build failed. " + build.output)
	quit(0 if ok and build.diagnostics.is_empty() else 1)
```

`PurrDock.line_of(problem)` is the line the Cheetah panel shows: the script and line, the problem's code, the message
and its notes. The build fails on a warning too, so a test runs only a game with no problem.

Run from the project directory in a shell with `&&` (including PowerShell 7). The chain stops on failure.

```
godot --headless --path . --import &&
godot --headless --path . --script res://tests/build_game.gd &&
godot --headless --path . --script res://tests/test_arena.gd &&
godot --headless --path . --quit-after 60
```

The last command plays the main scene for 60 frames. The first build waits for `purr` to download.

If every assertion passes but Godot 4.7.2 on Windows exits with `0xC0000005`, check for two scripts that extend
the same GDScript base and export typed references to each other. Loading those scripts can crash Godot at exit
even without an addon. Break the cycle where one node only needs to tell the other something. For example, keep
the game's reference to a paddle and have the paddle emit a match signal for pause or restart. The game handles
the signal with `Simulated.on`. Check the process exit code as well as the assertions.

**Repeat the whole chain after editing simulation code, scenes or resources.** Running a test with
`--script` skips Play's build. With the default debug build, Cheetah stops the test with exit code 1 if it
detects a stale simulation. The error names the changed input or a missing build record. Rebuild once after
upgrading from a version without that record. You can edit a plain GDScript test and rerun it on its own.

### A test

A test that the host's player walks right when D is held:

```gdscript
# tests/test_arena.gd
extends SceneTree

var failed := false


func _initialize() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	_run.call_deferred()


func _run() -> void:
	# The main scene and the match: both are there once the match has ticked
	while current_scene == null or Match.tick < 1:
		await process_frame
	var purr := root.get_node("Purr")
	purr.set_time_travel(10.0)      # pause() is time travel's: keep the last ten seconds first

	# The match makes the host's player as it starts: wait for it
	var me: Player = null
	var deadline := Time.get_ticks_msec() + 10000
	while me == null and Time.get_ticks_msec() < deadline:
		await process_frame
		for p: Player in Simulated.find_all(Player):
			if p.is_owner:
				me = p
	if me == null:
		_check(false, "a player was made for the host")
		quit(1)
		return

	var from := me.position.x
	_key(KEY_D, true)
	await _ticks(60)                # a second of ticks
	_key(KEY_D, false)
	_check(me.position.x > from + 2.0, "D moves the player right")

	purr.pause()
	await process_frame
	var paused_at := Match.tick
	await _ticks(10, 1.0)
	_check(Match.tick == paused_at, "a paused match doesn't tick")
	purr.resume()
	quit(1 if failed else 0)


# Waits until `count` more ticks have run, or `limit` seconds have passed
func _ticks(count: int, limit := 10.0) -> void:
	var until := Match.tick + count
	var deadline := Time.get_ticks_msec() + int(limit * 1000.0)
	while Match.tick < until and Time.get_ticks_msec() < deadline:
		await process_frame


func _key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	failed = failed or not ok
```

- **Open the main scene with `change_scene_to_file`**, and run the test from `_run.call_deferred()`: `Purr` isn't
  ready inside `_initialize()`. The match takes its nodes from the current scene. A scene you add with
  `root.add_child(...)` isn't the current scene, so the match runs without its nodes, and nobody's player is made.
- **Reach `Purr` with `root.get_node("Purr")`.** Godot reads a `--script` file before it adds the autoloads, so the name
  `Purr` isn't known there. `Match`, `Session` and `Simulated` are classes and work as they are.
- **Wait for ticks, not frames**, as frames come much faster without a window. Give every wait a time limit, so a test
  that goes wrong ends instead of hanging.
- **Press keys** with an `InputEventKey` that has `physical_keycode`, `keycode` and `pressed` set, given to
  `Input.parse_input_event(event)`. It reaches the match and Godot's `Input` alike, so an action bound in the Input Map
  reads it too, as the input of this machine's player. Release what you press.
- **What the match did** is read as a HUD reads it: the simulated nodes' fields and positions, as this frame shows
  them.

- **Load your own autoload's scripts with `load(...)`**, for the same reason as `Purr`: the autoload isn't there yet
  when Godot reads the test's own file. This includes indirect dependencies. If `ArenaManager` uses an
  autoload through another class, a type annotation, `as ArenaManager` or `preload` can pull it in too soon.
  Load the scene inside the deferred function and use a base type there.

```gdscript
extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var arena: Node = load("res://main.tscn").instantiate()
	root.add_child(arena)
	var manager: Node = arena.get_node("ArenaManager")
	print(manager.get("score"))
	quit()
```

### Two machines

Two Godots on one machine play one match over Godot's own UDP (`godot_network` on `Purr`), bound to `127.0.0.1` so
nothing leaves the machine. The host opens the match and starts the second one, each a script of its own:

```gdscript
# tests/host.gd
extends SceneTree

const PORT := 47123


func _initialize() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	_run.call_deferred()


func _run() -> void:
	while current_scene == null or Match.tick < 1:
		await process_frame
	var purr := root.get_node("Purr")
	purr.bind_address = "127.0.0.1"
	purr.godot_network = true
	Session.open(PORT)
	var client := OS.create_process(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", "res://tests/client.gd"])
	var deadline := Time.get_ticks_msec() + 60000
	if client <= 0:
		quit(1)
		return
	var saw_both := false
	while OS.is_process_running(client) and Time.get_ticks_msec() < deadline:
		saw_both = saw_both or Simulated.find_all(Player).size() == 2
		await process_frame
	if OS.is_process_running(client):
		OS.kill(client)
		quit(1)
		return
	var result := OS.get_process_exit_code(client)
	print("host saw both players: %s, client exit: %d" % [saw_both, result])
	quit(0 if saw_both and result == 0 else 1)
```

```gdscript
# tests/client.gd
extends SceneTree

const PORT := 47123


func _initialize() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	_run.call_deferred()


func _run() -> void:
	while current_scene == null or Match.tick < 1:
		await process_frame
	var purr := root.get_node("Purr")
	purr.bind_address = "127.0.0.1"
	purr.godot_network = true
	Session.join("127.0.0.1:%d" % PORT)
	# A solo player can already be owned while the connection is starting.
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if purr.status.get("state", 0) != 2 or purr.status.get("server", true):
			continue
		var players = Simulated.find_all(Player)
		if players.size() != 2:
			continue
		for p: Player in players:
			if p.is_owner:
				print("client joined as ", p.owner_id)
				quit(0)
				return
	printerr("client didn't join: ", purr.status)
	quit(1)
```

```
godot --headless --path . --script res://tests/host.gd
```

- **`bind_address`** is the address Godot's network listens on: `"*"`, every address of the machine (the default), or
  `"127.0.0.1"`, this machine alone. On one machine set it on both, before `Session.open` and `Session.join`.
- Check `purr.status.state == 2` and `not purr.status.server` before selecting the guest's owned player.
  In games with spare player nodes, count assigned owners. Capture the disconnect reason when it arrives.
- Use physical key events for tests. An `InputEventAction` alone may leave the simulated input unchanged.
  Give the guest its own log with `--log-file` when launching it from the host.
- On two computers, leave `bind_address` as it is and join the host's address on the network:
  `Session.join("192.168.1.20:47123")`.
- **Over PurrNet's relay** instead, the host's `Session.open()` gives `Session.room` a moment later, and the joiner
  `Session.join(room)` with it: pass the room on the joiner's command line, after `--`, and read it with
  `OS.get_cmdline_user_args()`.

### Compare the same tick on both machines

Once connected, call `root.get_node("Purr").set_time_travel(10.0)` on each machine. Have the host send a future
tick (for example `Match.tick + 240`) to the client through a fresh test file or a test message. After distinct
inputs, wait with a timeout until both have verified that tick and it is still in both histories. Run this
function on each side with the same number.

```gdscript
func report_tick(agreed: int) -> void:
	var purr := root.get_node("Purr") as PurrRunner
	var deadline := Time.get_ticks_msec() + 10000
	while int(purr.status.get("verified_tick", -1)) < agreed and Time.get_ticks_msec() < deadline:
		await process_frame
	if int(purr.status.get("verified_tick", -1)) < agreed:
		printerr("Tick was never verified: ", agreed)
		quit(1)
		return
	if not purr.pause():
		printerr(purr.travel().why)
		quit(1)
		return
	await process_frame
	if not purr.show_tick(agreed) or purr.travel().shown != agreed:
		printerr("Could not show tick ", agreed)
		quit(1)
		return
	print("tick ", agreed, " hash ", purr.travel().hash)
	purr.resume()
```

Capture stdout and stderr from both processes. Fail on either nonzero exit, timeout, missing report or mismatched
tick or hash when both machines simulate the full world. A matching hash checks only that snapshot.
Before reading node fields, wait with a deadline for `Match.tick == agreed` while paused. The presentation
can take several frames to catch up with `travel().shown`. Read the fields before resuming.

## Find what doesn't agree: the desync check

Two machines that disagree are corrected by the server, which a player sees as a jump. The desync check runs every
tick twice and names the field that came out otherwise. A game whose simulated code is right has none. It costs time,
so turn it on to look for something, or in a test: code that isn't the same on every machine shows up there
before it shows up between two.

```gdscript
Purr.set_desync_check(true)
```

## Save and restore the match

A checkpoint is the whole match as bytes. Loading it goes back to it, on this machine.

```gdscript
var saved := Purr.save_checkpoint()          # empty when it can't
# ... the match goes on ...
var restored := Purr.load_checkpoint(saved)
```

A checkpoint loads after the game's code has changed too: fields are matched by name.

## Recording, replaying and going back in time

On the machine that runs the match, the runner can record every tick, show an earlier one again, and replay a
recording while it checks that each tick comes out the same: the world after each replayed tick has the hash it had
when it was played.

Compare hashes across machines only for the same verified tick of the same full world. With visibility filtering,
the server holds private state and each player can have a different world. Compare the public fields that should
agree and check separately that private data stays hidden. A zero live hash is insufficient evidence of agreement.
Pause and select a tick kept by both machines before reading the hash.

The debugger's **Time Travel** tab pauses the match, steps it, drags it back and goes on from an earlier tick, and
saves or opens a recording. Its **Cheetah** tab shows where each tick's time goes, at your script's lines. A test does
the same from code:

```gdscript
Purr.set_time_travel(10.0)                   # once the match runs: keep the last ten seconds, which pausing needs
# ... play something ...
if not Purr.pause():
	get_tree().quit(1)
	return
var recording := Purr.recording()            # the match from its start
var last: int = Purr.travel().last
if not Purr.show_tick(last):
	get_tree().quit(1)
	return
var played: String = Purr.travel().hash      # the world after the last tick

if not Purr.replay(recording):
	get_tree().quit(1)
	return
if not Purr.show_tick(last):
	get_tree().quit(1)
	return
await get_tree().process_frame
var travel := Purr.travel()
assert(travel.differs == 0)                  # the first tick that came out otherwise, 0 for none
assert(travel.unreadable == 0)               # the first tick this build couldn't replay, 0 for none
assert(travel.hash == played)

Purr.end_replay()                            # back to the match, paused where it was
Purr.resume()
```

`Purr.set_time_travel(seconds)` sets how many seconds of the latest ticks are kept, 0 for none: call it once the
match runs, as pausing needs it.

| Call | What it does |
|---|---|
| `Purr.pause()`, `Purr.resume()` | stops the match at its latest tick, and lets it go on. While a recording shows: stops and plays it |
| `Purr.step()` | one tick on |
| `Purr.show_tick(tick)` | shows the world after `tick` ticks |
| `Purr.continue_from_here()` | the match goes on from the tick shown, and the ticks after it are gone |
| `Purr.recording()`, `Purr.save_recording(path)` | the match's recording as bytes, or written to a `.purrrec` file |
| `Purr.replay(bytes)` | shows a recording from its first tick, paused; the match waits |
| `Purr.end_replay()` | back to the match, paused where it was |

Each but `recording()` and `end_replay()` returns `false` when it can't be done. `Purr.travel()` is a `Dictionary` of
where it is: `state`, `first`, `kept`, `last`, `shown`, `paused`, `replaying`, `hash` (the selected snapshot), and while replaying `checked`, `differs` (with `expected` and `got`),
`unreadable` and `other_build`. `why` says why the match can't pause, and `refused` why the last recording wasn't
taken.

With players of other machines in the match, pausing stops only what this machine shows: the match goes on behind it,
and resuming shows its latest tick.

While it does, `background` is true.

## Change a script while playing

Save a simulated script while the game runs, and the running match goes on with the new code, keeping its state. A field
you just added can be read by plain scripts after the next Play.
