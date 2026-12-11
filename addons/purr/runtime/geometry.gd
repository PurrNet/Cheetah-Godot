## Procedural geometry built in simulated code: meshes (shapes, welding, normals, tangents, bounds).
##   var mesh := Geometry.MeshData.new()
##   mesh.add_box(Vector3.ZERO, Vector3(2, 1, 2))
##   mesh.weld(0.001)
##   mesh.recalculate_normals()
##   var bounds := mesh.get_bounds()
class_name Geometry
extends Object


class Bounds:
	extends RefCounted
	var min: Vector3 = Vector3.ZERO
	var max: Vector3 = Vector3.ZERO
	var empty: bool = true

	func center() -> Vector3:
		return Vector3.ZERO if empty else (min + max) * 0.5

	func extents() -> Vector3:
		return Vector3.ZERO if empty else (max - min) * 0.5


class MeshData:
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

	func add_sphere(_center: Vector3, _radius: float, _rings: int, _segments: int) -> void:
		pass

	func add_cylinder(_center: Vector3, _radius: float, _height: float, _segments: int) -> void:
		pass

	func append(_other: MeshData) -> void:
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

	func get_bounds() -> Bounds:
		return Bounds.new()

	func valid() -> bool:
		return true
