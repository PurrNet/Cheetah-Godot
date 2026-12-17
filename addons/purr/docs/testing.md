# Testing and debugging

## Change a script while playing

Save a simulated script while the game runs, and the running match goes on with the new code, keeping its state. A field
you just added can be read by plain scripts after the next Play.

## See what the match did

The debugger's **Cheetah** tab shows where each tick's time goes, at your script's lines. Its **Time Travel** tab pauses
the match, steps it, drags it back and goes on from an earlier tick. From code:

```gdscript
Purr.set_time_travel(10.0)      # Before the match starts: keep the last ten seconds
Purr.pause()
Purr.step()
Purr.show_tick(120)
Purr.continue_from_here()
```

`Purr.recording()` gives a replay as bytes, and `Purr.replay(bytes)` plays one. `Purr.end_replay()` leaves the match
paused: call `Purr.resume()`.

## Save and restore the match

`var saved := Purr.save_checkpoint()` is the whole match as a `PackedByteArray`. `Purr.load_checkpoint(saved)` goes back
to it.

## Find what doesn't agree

Two machines that disagree are corrected by the server, which a player sees as a jump. `Purr.set_desync_check(true)`
runs every tick twice and names the field that came out differently. It costs time, so turn it on to look for something.

## Tests without a window

Build the game from a script, then run your main scene:

```gdscript
# build_game.gd
extends SceneTree


func _initialize() -> void:
	var build := PurrBuild.new()
	var ok := build.run(true)
	for problem in build.diagnostics:
		printerr("%s:%d %s" % [problem.file, problem.line, problem.message])
	quit(0 if ok else 1)
```

```
godot --headless --path . --import
godot --headless --path . --script build_game.gd
godot --headless --path . --quit-after 60
```

The first build on a machine waits while `purr` downloads.

For a test of your own:

- **Start late.** `Purr` isn't ready inside `_initialize()`. Call `_run.call_deferred()`, add your main scene there and
  wait until `Match.tick > 0`.
- **Wait for ticks, not frames**, as frames come much faster without a window:
  `while Match.tick < 120: await process_frame`.
- **Press keys** with an `InputEventKey` that has `physical_keycode`, `keycode` and `pressed` set, given to
  `Input.parse_input_event(event)`.
- **Load scripts with `load(...)`** when your game has an autoload for its events: the autoload isn't there yet when
  Godot reads the test's own file.
