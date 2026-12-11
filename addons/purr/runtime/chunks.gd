## Endless worlds & player-scoped chunk streaming in simulated code (`packages/chunks`).
##   Chunks.size = 16.0
##   Chunks.linger = 60
##   Chunks.set_viewer(self, owner_id, Vector3i(2, 1, 2))
##   Simulated.on(Chunks.loading, _fill)
##   Simulated.on(Chunks.unloading, _save)
class_name Chunks
extends Object


class Chunk:
	extends RefCounted
	var at: Vector3i = Vector3i.ZERO
	var dimension: int = 0
	var seen: int = 0
	var unloading: bool = false
	var center: Vector3 = Vector3.ZERO
	var key: String = ""


class _Hub:
	extends RefCounted
	@warning_ignore("unused_signal")
	signal loading(chunk: Chunk)
	@warning_ignore("unused_signal")
	signal unloading(chunk: Chunk)


static var _hub: _Hub
static var size: float = 16.0
static var linger: int = 60


static func _get_hub() -> _Hub:
	if _hub == null:
		_hub = _Hub.new()
	return _hub


static var loading: Signal:
	get:
		return Signal(_get_hub(), &"loading")

static var unloading: Signal:
	get:
		return Signal(_get_hub(), &"unloading")


static func chunk_at(pos: Vector3, chunk_size: float) -> Vector3i:
	return Vector3i(floori(pos.x / chunk_size), floori(pos.y / chunk_size), floori(pos.z / chunk_size))


static func set_viewer(_target: Node, _player: int, _radius: Vector3i = Vector3i(2, 1, 2), _dimension: int = 0) -> void:
	push_error("Purr: Chunks.set_viewer is for simulated code, not this machine's code.")


static func remove_viewer(_target: Node) -> void:
	push_error("Purr: Chunks.remove_viewer is for simulated code, not this machine's code.")


static func attach(_target: Node, _chunk: Chunk) -> void:
	push_error("Purr: Chunks.attach is for simulated code, not this machine's code.")
