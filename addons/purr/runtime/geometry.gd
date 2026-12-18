## Meshes built in simulated code.
##   var mesh := Geometry.MeshData.new()
##   mesh.add_box(Vector3.ZERO, Vector3(2, 1, 2))
##   mesh.weld(0.001)
##   mesh.recalculate_normals()
##   var bounds := mesh.get_bounds()
class_name Geometry
extends Object


const Bounds = _Bounds
# (the class itself is _Bounds: Godot refuses an inner class named like a game's own class_name)
class _Bounds:
	extends RefCounted
	var min: Vector3 = Vector3.ZERO
	var max: Vector3 = Vector3.ZERO
	var empty: bool = true

	func center() -> Vector3:
		return Vector3.ZERO if empty else (min + max) * 0.5

	func extents() -> Vector3:
		return Vector3.ZERO if empty else (max - min) * 0.5


const MeshData = _MeshData
# (the class itself is _MeshData: Godot refuses an inner class named like a game's own class_name)
class _MeshData:
	extends RefCounted
	var vertices: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var tangents: Array[Vector4] = []
	var uvs: Array[Vector2] = []
	var indices: Array[int] = []

	func clear() -> void:
		vertices.clear()
		normals.clear()
		tangents.clear()
		uvs.clear()
		indices.clear()

	func add_box(_center: Vector3, _size: Vector3) -> void:
		pass

	func add_grid(_center: Vector3, _size: Vector2, _cells: Vector2i, _heights: Array[float] = []) -> void:
		pass

	func add_sphere(_center: Vector3, _radius: float, _segments: int, _rings: int) -> void:
		pass

	func add_cylinder(_center: Vector3, _radius: float, _height: float, _segments: int) -> void:
		pass

	func append(_other: _MeshData) -> void:
		pass

	func weld(_tolerance: float = 0.0) -> void:
		pass

	func recalculate_normals() -> void:
		pass

	func recalculate_tangents() -> void:
		pass

	func transform(_offset: Vector3, _rotation: Quaternion, _scale: Vector3) -> void:
		pass

	func flip_winding() -> void:
		pass

	func triangle_count() -> int:
		return indices.size() / 3

	func get_bounds() -> _Bounds:
		return _Bounds.new()

	func valid() -> bool:
		return true
