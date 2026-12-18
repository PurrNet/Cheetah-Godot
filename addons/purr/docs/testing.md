<!-- Written by the framework's docs tool from its shared page testing.md: edit that page and write it again, not this file. -->

# Testing your game

A test plays the match as a player would: it starts the match, presses keys, lets ticks run and reads what the match
did. The match runs the same way in a test as in Play, so what a test reads is what a player gets. The tests below
play [the arena shooter](shooter.md).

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
	quit(0 if ok and build.diagnostics.is_empty() else 1)
```

`PurrDock.line_of(problem)` is the line the Cheetah panel shows: the script and line, the problem's code, the message
and its notes. The build fails on a warning too, so a test runs only a game with no problem.

Four commands, in this order:

```
godot --headless --path . --import
godot --headless --path . --script res://tests/build_game.gd
godot --headless --path . --script res://tests/test_arena.gd
godot --headless --path . --quit-after 60
```

The first imports the project, the second builds the game, the third runs your test, and the last plays the main scene
for 60 frames. The first build on a machine waits while `purr` downloads.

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
  when Godot reads the test's own file.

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
	while OS.is_process_running(client) and Time.get_ticks_msec() < deadline:
		await process_frame
	var players := Simulated.find_all(Player).size()
	print("host: %d players, the client said %d" % [players, OS.get_process_exit_code(client)])
	quit(0 if OS.get_process_exit_code(client) == 0 else 1)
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
	# Joined once this machine owns a player of its own
	var deadline := Time.get_ticks_msec() + 30000
	var mine: Player = null
	while mine == null and Time.get_ticks_msec() < deadline:
		await process_frame
		for p: Player in Simulated.find_all(Player):
			if p.is_owner:
				mine = p
	print("client: %s" % ("joined" if mine != null else "didn't join: " + str(purr.status)))
	quit(0 if mine != null else 1)
```

```
godot --headless --path . --script res://tests/host.gd
```

- **`bind_address`** is the address Godot's network listens on: `"*"`, every address of the machine (the default), or
  `"127.0.0.1"`, this machine alone. On one machine set it on both, before `Session.open` and `Session.join`.
- `purr.status` says how the connection is doing (`ping_ms`, `player`, `verified_tick`...), and `reason` there is why a
  join failed: print it when a test doesn't join.
- On two computers, leave `bind_address` as it is and join the host's address on the network:
  `Session.join("192.168.1.20:47123")`.
- **Over PurrNet's relay** instead, the host's `Session.open()` gives `Session.room` a moment later, and the joiner
  `Session.join(room)` with it: pass the room on the joiner's command line, after `--`, and read it with
  `OS.get_cmdline_user_args()`.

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

The debugger's **Time Travel** tab pauses the match, steps it, drags it back and goes on from an earlier tick, and
saves or opens a recording. Its **Cheetah** tab shows where each tick's time goes, at your script's lines. A test does
the same from code:

```gdscript
Purr.set_time_travel(10.0)                   # once the match runs: keep the last ten seconds, which pausing needs
# ... play something ...
Purr.pause()
var recording := Purr.recording()            # the match from its start
var last: int = Purr.travel().last
Purr.show_tick(last)
var played: String = Purr.travel().hash      # the world after the last tick

Purr.replay(recording)
Purr.show_tick(Purr.travel().last)           # every tick up to it is made again and checked
await process_frame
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
where it is: `state`, `first`, `kept`, `last`, `shown`, `paused`, `replaying`, `hash` (the world shown, the same on
every machine for the same tick), and while replaying `checked`, `differs` (with `expected` and `got`),
`unreadable` and `other_build`. `why` says why the match can't pause, and `refused` why the last recording wasn't
taken.

With players of other machines in the match, pausing stops only what this machine shows: the match goes on behind it,
and resuming shows its latest tick.

While it does, `background` is true.

## Change a script while playing

Save a simulated script while the game runs, and the running match goes on with the new code, keeping its state. A field
you just added can be read by plain scripts after the next Play.
