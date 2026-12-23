@icon("res://addons/purr/icons/PurrMeshCollider.svg")
## Sets a 3D triangle mesh collider from simulated code.
##   PurrMeshCollider.set_mesh(self, mesh)
##   PurrMeshCollider.set_triangles(self, vertices, indices)
##   PurrMeshCollider.clear(self)
class_name PurrMeshCollider
extends Object


static func set_mesh(_target: Node, _mesh: Geometry.MeshData) -> void:
	push_error("Purr: PurrMeshCollider.set_mesh only works in simulated code.")


static func set_triangles(_target: Node, _vertices: Array[Vector3], _indices: Array[int]) -> void:
	push_error("Purr: PurrMeshCollider.set_triangles only works in simulated code.")


static func clear(_target: Node) -> void:
	push_error("Purr: PurrMeshCollider.clear only works in simulated code.")
