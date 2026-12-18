## Where the match's time goes: what the embed measured (purr/embed.h, purr_embed_profile_of), read, and the profiler
## Godot's debugger turns on and off while the game plays (the Cheetah tab, purr_profile_tab.gd). notes/godot/profiler.md.
class_name PurrProfile
extends RefCounted

## The debugger's name for it: EngineDebugger's profiler, and the messages it sends ("purr:profile")
const NAME := "purr"
const SECONDS := 0.25   # how often the numbers go to the editor while it records
## Debugger > Monitors: what a tick took and its systems, while the profiler records (0 when it doesn't)
const TICK_MONITOR := "Purr/Tick (ms)"
const SYSTEMS_MONITOR := "Purr/Systems (ms)"
## ...and the milliseconds a second spent running ticks again after a correction (a client's rollbacks)
const AGAIN_MONITOR := "Purr/Rerun (ms a second)"
const Monitors = _Monitors   # inner classes start with _ so no project class_name can clash with one
const Profiler = _Profiler


## The measurement as a Dictionary, or {} for none or bytes that aren't one: ticks, systems_ms, after_ms (structural
## changes, handlers and tasks after a tick's systems), and systems and views, each an Array of rows {name, file,
## line, column, revision, runs, ms (all runs together), last}. Every number adds up from the match's start.
static func read(bytes: PackedByteArray) -> Dictionary:
	return _Reader.read(bytes)


# read's work, in a class of its own as Monitors can't name PurrProfile: an inner class naming its outer one ties the
# script to itself, and leaks it at exit
class _Reader:
	static func read(bytes: PackedByteArray) -> Dictionary:
		if bytes.size() < 32 or bytes.decode_u32(0) != 1:
			return {}
		var out := {"ticks": bytes.decode_u32(4), "systems_ms": bytes.decode_double(8), "after_ms": bytes.decode_double(16)}
		var counts := [bytes.decode_u32(24), bytes.decode_u32(28)]
		var at := 32
		for part in 2:
			var rows := []
			for i in counts[part]:
				if at + 44 > bytes.size():
					return {}
				var row := {"revision": bytes.decode_u64(at), "runs": bytes.decode_u64(at + 8),
					"ms": bytes.decode_double(at + 16), "last": bytes.decode_double(at + 24),
					"line": bytes.decode_u32(at + 32), "column": bytes.decode_u32(at + 36)}
				at += 40
				var n := bytes.decode_u16(at)
				if at + 2 + n + 2 > bytes.size():
					return {}
				row.name = bytes.slice(at + 2, at + 2 + n).get_string_from_utf8()
				at += 2 + n
				n = bytes.decode_u16(at)
				if at + 2 + n > bytes.size():
					return {}
				row.file = bytes.slice(at + 2, at + 2 + n).get_string_from_utf8()
				at += 2 + n
				rows.append(row)
			out["systems" if part == 0 else "views"] = rows
		# The ticks among them run again after a correction (a client's rollback), and what they took
		out.ticks_again = bytes.decode_u32(at) if at + 12 <= bytes.size() else 0
		out.again_ms = bytes.decode_double(at + 4) if at + 12 <= bytes.size() else 0.0
		return out


## Where a row's line of game.purr came from in the scripts (its game.purr.map, purr_build.gd): {path, line} with a
## res:// path, or {} for a line the lowering made on its own or a file that isn't the lowered game
static func place(file: String, line: int, map: Dictionary) -> Dictionary:
	if not file.replace("\\", "/").ends_with("/game.purr") or not map.has(line):
		return {}
	return map[line]


## game.purr.map, as `place` reads it: game.purr's line to {path, line}, the path res:// where it's the project's
static func read_map(path := "res://.godot/purr/src/game.purr.map") -> Dictionary:
	var out := {}
	var project := ProjectSettings.globalize_path("res://").replace("\\", "/")
	for text in FileAccess.get_file_as_string(path).split("\n", false):
		var parts := text.split("\t")
		if parts.size() < 3 or parts[1] == "" or not parts[0].is_valid_int():   # a `name` line names, it places nothing
			continue
		var at: String = parts[1]
		if at.begins_with(project):
			at = "res://" + at.substr(project.length())
		out[int(parts[0])] = {"path": at, "line": int(parts[2])}
	return out


## Debugger > Monitors (Performance.add_custom_monitor), for a debug build: what a tick took and its systems since the
## last look, while the profiler records (0 when it doesn't: nothing here turns timing on), and the match's own counts
## from its status, which read no clock: ticks ahead of the server's, ping, resyncs, repairs, bytes a second.
class _Monitors extends RefCounted:
	const AGAIN := 0.25   # a look sooner than this gives the last one's numbers: Godot asks for each monitor apart
	var _runner: Node
	var _ids: Array[String] = []   # the monitors this runner added
	var _last := {}                # the profile as last read
	var _sent := 0
	var _received := 0
	var _at := -1.0
	var _values := {}

	func _init(runner: Node) -> void:
		_runner = runner

	func add() -> void:
		var bytes := Performance.MONITOR_TYPE_MEMORY
		var quantity := Performance.MONITOR_TYPE_QUANTITY
		for entry in [[TICK_MONITOR, quantity], [SYSTEMS_MONITOR, quantity], [AGAIN_MONITOR, quantity],
				["Purr/Ticks ahead", quantity],
				["Purr/Ping (ms)", quantity], ["Purr/Resyncs", quantity], ["Purr/Repairs", quantity],
				["Purr/Sent a second", bytes], ["Purr/Received a second", bytes]]:
			var id: String = entry[0]
			if Performance.has_custom_monitor(id):   # another runner's
				continue
			Performance.add_custom_monitor(id, value.bind(id), [], entry[1])
			_ids.append(id)

	func remove() -> void:
		for id in _ids:
			if Performance.has_custom_monitor(id):
				Performance.remove_custom_monitor(id)
		_ids.clear()

	func value(id: String) -> float:
		_look()
		return float(_values.get(id, 0.0))

	func _look() -> void:
		var now := Time.get_ticks_usec() / 1000000.0
		if _at >= 0.0 and now - _at < AGAIN:
			return
		var simulation: Object = _runner.get("simulation") if is_instance_valid(_runner) else null
		if simulation == null:
			_values = {}
			return
		var read := _Reader.read(simulation.profile_of())
		var status: Dictionary = simulation.status()
		var ticks := int(read.get("ticks", 0)) - int(_last.get("ticks", 0))
		var tick_ms := 0.0
		var systems_ms := 0.0
		if ticks > 0:   # fewer than last time: a match started again, nothing to say yet
			systems_ms = (float(read.systems_ms) - float(_last.get("systems_ms", 0.0))) / ticks
			tick_ms = systems_ms + (float(read.after_ms) - float(_last.get("after_ms", 0.0))) / ticks
		var sent := int(status.get("sent_bytes", 0))
		var received := int(status.get("received_bytes", 0))
		var seconds := now - _at if _at >= 0.0 else 0.0
		_values = {
			TICK_MONITOR: tick_ms,
			SYSTEMS_MONITOR: systems_ms,
			AGAIN_MONITOR: max(float(read.get("again_ms", 0.0)) - float(_last.get("again_ms", 0.0)), 0.0) / seconds
				if seconds > 0.0 else 0.0,
			"Purr/Ticks ahead": int(status.get("predicted_tick", 0)) - int(status.get("verified_tick", 0)),
			"Purr/Ping (ms)": int(status.get("ping_ms", 0)),
			"Purr/Resyncs": int(status.get("resyncs", 0)),
			"Purr/Repairs": int(status.get("repairs", 0)),
			"Purr/Sent a second": (sent - _sent) / seconds if seconds > 0.0 else 0.0,
			"Purr/Received a second": (received - _received) / seconds if seconds > 0.0 else 0.0,
		}
		_last = read
		_sent = sent
		_received = received
		_at = now


## The profiler Godot's debugger toggles (EngineDebugger.register_profiler): on, the embed times each system and view,
## and four times a second what it measured goes to the editor. Off, nothing reads the clock.
class _Profiler extends EngineProfiler:
	var _runner: Node
	var _on := false
	var _since := 0.0

	func _init(runner: Node) -> void:
		_runner = runner

	func _toggle(enable: bool, _options: Array) -> void:
		_on = enable
		_since = 0.0
		var simulation: Object = _runner.get("simulation") if is_instance_valid(_runner) else null
		if simulation:
			simulation.profile(enable)

	func _tick(frame_time: float, _process_time: float, _physics_time: float, _physics_frame_time: float) -> void:
		if not _on:
			return
		_since += frame_time
		if _since < SECONDS:
			return
		_since = 0.0
		var simulation: Object = _runner.get("simulation") if is_instance_valid(_runner) else null
		if simulation:
			simulation.profile(true)   # a match started again (another simulation) is timed too
			EngineDebugger.send_message(NAME + ":profile", [simulation.profile_of()])
