## Only loaded for an editor Play. The export plugin removes this directory.
extends Node

var _watch: String
var _number := 1
var _next := 0

func follow(runner: PurrRunner, folder: String) -> void:
	_watch = folder
	runner.logged.connect(func(kind: int, _message: String) -> void:
		if kind == PurrRunner.Log.RELOADED:
			_number += 1
			_next = 0
		elif kind == PurrRunner.Log.STARTED_OVER:
			_number = -1)
	runner.add_child(self)


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() < _next:
		return
	_next = Time.get_ticks_msec() + 500
	var status: Dictionary = (get_parent() as PurrRunner).status
	if status.is_empty():
		return
	var temp := _watch.path_join("state.tmp")
	var f := FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"time": int(Time.get_unix_time_from_system() * 1000), "number": _number,
		"state": status.state, "server": status.server, "open": status.open, "room": status.room, "player": status.player}))
	f.close()
	DirAccess.rename_absolute(temp, _watch.path_join("state"))
