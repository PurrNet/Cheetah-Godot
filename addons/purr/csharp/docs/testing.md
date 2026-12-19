<!-- Written by the framework's docs tool from its shared page testing.md: edit that page and write it again, not this file. -->

# Testing your game

A test plays the match as a player would: it starts the match, presses keys, lets ticks run and reads what the match
did. The match runs the same way in a test as in Play, so what a test reads is what a player gets.
The web examples use the starter's `Runner`. The other examples play [the arena shooter](shooter.md).

## Tests without a window

A test is a script Godot runs with `--script`, with no window and no editor: it opens the main scene, presses keys,
waits for ticks and reads what the match did.

The script is GDScript, as `godot --script` runs a GDScript, and it reads your C# nodes' fields with `get("Field")`.
The keys it presses reach your C# code as a player's, so a C# game is tested as a GDScript one is.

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

Use the .NET edition of Godot. Run from the project directory in a shell with `&&` (including PowerShell 7).

```
godot --headless --path . --import &&
dotnet build &&
godot --headless --path . --script res://tests/build_game.gd &&
godot --headless --path . --script res://tests/drive.gd
```

This splits `godot --headless --path . --build-solutions --quit` into two steps when Godot says only
`An EditorPlugin build callback failed`. Read the .NET compiler output first. After it succeeds, `build_game.gd`
prints the simulation diagnostics. The first simulation build waits for `purr` and `purr-cs` to download.

**Repeat the whole chain after editing simulation code, scenes or resources.** Running a test with
`--script` skips Play's build. With the default debug build, Cheetah stops the test with exit code 1 if it
detects a stale simulation. The error names the changed input or a missing build record. Rebuild once after
upgrading from a version without that record. You can edit a plain GDScript test and rerun it on its own.

### A test

A test that the host's player walks right when D is held:

```gdscript
# tests/drive.gd
extends SceneTree

var failed := false


func _initialize() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	_run.call_deferred()


func _run() -> void:
	# The main scene and the match: both are there once the match has ticked, the host's player soon after
	var deadline := Time.get_ticks_msec() + 10000
	while _players().is_empty() and Time.get_ticks_msec() < deadline:
		await process_frame
	if _players().is_empty():
		_check(false, "a player was made for the host")
		quit(1)
		return

	var me: Node3D = _players()[0]
	var from := me.position.x
	_key(KEY_D, true)               # held across ticks, as a player holds it
	await _ticks(60)                # a second of ticks
	_key(KEY_D, false)
	_check(me.position.x > from + 2.0, "D moves the player right")
	_check(me.get("Health") == 3, "nobody hit the player")    # a C# field, by its name
	quit(1 if failed else 0)


# The shooter's players: the nodes whose script is Player.cs
func _players() -> Array:
	if current_scene == null or Match.tick < 1:
		return []
	return current_scene.find_children("*", "RigidBody3D", true, false).filter(
		func(n: Node) -> bool: return n.get_script() != null and n.get_script().resource_path.ends_with("Player.cs"))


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

- **`Match.tick`** is GDScript's name of C#'s `Match.Tick`.
- **A `[Command]` is sent from C#**: a GDScript `call` runs the method's body on this machine alone. Give the scene a
  plain C# node for the test to call, whose method calls the command.

### Two machines

Two Godots on one machine play one match over Godot's own UDP (`godot_network` on `Purr`), bound to `127.0.0.1` so
nothing leaves the machine. The host opens the match and starts the second one, each a script of its own:

```gdscript
# tests/host.gd
extends SceneTree


func _initialize() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	_run.call_deferred()


func _run() -> void:
	while current_scene == null or Match.tick < 1:
		await process_frame
	var purr := root.get_node("Purr")
	purr.bind_address = "127.0.0.1"
	purr.godot_network = true
	Session.open(45871)
	# The joiner: a second Godot of the same project
	var joiner := OS.create_process(OS.get_executable_path(), ["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", "res://tests/join.gd"])
	var deadline := Time.get_ticks_msec() + 60000
	while _players() < 2 and Time.get_ticks_msec() < deadline:
		await process_frame
	OS.kill(joiner)
	if _players() < 2:
		printerr("FAIL: the second machine's player never came")
		quit(1)
		return
	print("ok: two machines, two players")
	quit(0)


func _players() -> int:
	return current_scene.find_children("*", "RigidBody3D", true, false).filter(
		func(n: Node) -> bool: return n.get_script() != null and n.get_script().resource_path.ends_with("Player.cs")).size()
```

```gdscript
# tests/join.gd: started by host.gd
extends SceneTree


func _initialize() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	_run.call_deferred()


func _run() -> void:
	while current_scene == null or Match.tick < 1:
		await process_frame
	var purr := root.get_node("Purr")
	purr.bind_address = "127.0.0.1"
	purr.godot_network = true
	Session.join("127.0.0.1:45871")
	while true:   # until the host stops it
		await process_frame
```

```
godot --headless --path . --script res://tests/host.gd
```

The host checks what both machines did; a joiner that should check something of its own writes it to a file
(`user://`) for the host to read once it's done.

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

```csharp
Session.SetDesyncCheck(true);
```

## Save and restore the match

A checkpoint is the whole match as bytes. Loading it goes back to it, on this machine.

```csharp
byte[] saved = Session.SaveCheckpoint();     // null when it can't
// ... the match goes on ...
bool restored = Session.LoadCheckpoint(saved);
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

```csharp
Session.SetTimeTravel(10f);                  // once the match runs: keep the last ten seconds, which pausing needs
// ... play something ...
if (!Session.Pause()) throw new System.InvalidOperationException("Session.Pause() failed");
byte[] recording = Session.Recording();      // the match from its start
int last = Session.Travel().Last;
if (!Session.ShowTick(last)) throw new System.InvalidOperationException("Session.ShowTick(last) failed");
string played = Session.Travel().Hash;       // the world after the last tick

if (!Session.Replay(recording)) throw new System.InvalidOperationException("Session.Replay(recording) failed");
if (!Session.ShowTick(last)) throw new System.InvalidOperationException("Session.ShowTick(last) failed");
// ... a frame later ...
var travel = Session.Travel();
if (travel.Differs != 0 || travel.Unreadable != 0 || travel.Hash != played)
    throw new System.InvalidOperationException($"Replay differs at or before tick {last}");

Session.EndReplay();                         // back to the match, paused where it was
Session.Resume();
```

`Session.SetTimeTravel(seconds)` sets how many seconds of the latest ticks are kept, 0 for none: call it once the
match runs, as pausing needs it.

| Call | What it does |
|---|---|
| `Session.Pause()`, `Session.Resume()` | stops the match at its latest tick, and lets it go on. While a recording shows: stops and plays it |
| `Session.Step()` | one tick on |
| `Session.ShowTick(tick)` | shows the world after `tick` ticks |
| `Session.ContinueFromHere()` | the match goes on from the tick shown, and the ticks after it are gone |
| `Session.Recording()`, `Session.SaveRecording(path)` | the match's recording as bytes, or written to a `.purrrec` file |
| `Session.Replay(bytes)` | shows a recording from its first tick, paused; the match waits |
| `Session.EndReplay()` | back to the match, paused where it was |

Each but `Recording()` and `EndReplay()` returns `false` when it can't be done. `Session.Travel()` (a `TravelInfo`)
says where it is: `State`, `First`, `Kept`, `Last`, `Shown`, `Paused`, `Replaying`, `Hash` (the selected snapshot), and while replaying `Checked`, `Differs` (with `Expected` and `Got`),
`Unreadable` and `OtherBuild`. `Why` says why the match can't pause, and `Refused` why the last recording wasn't
taken.

With players of other machines in the match, pausing stops only what this machine shows: the match goes on behind it,
and resuming shows its latest tick.

While it does, `Background` is true.
