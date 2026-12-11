## Runtime procedural 3D triangle mesh collider in simulated code (Box3D.MeshCollider).
##   PurrMeshCollider.set_mesh(self, mesh)
##   PurrMeshCollider.set_triangles(self, vertices, indices)
##   PurrMeshCollider.clear(self)
class_name PurrMeshCollider
extends Object


static func set_mesh(_target: Node, _mesh: Geometry.MeshData) -> void:
	push_error("Purr: PurrMeshCollider.set_mesh is for simulated code, not this machine's code.")


static func set_triangles(_target: Node, _vertices: Array[Vector3], _indices: Array[int]) -> void:
	push_error("Purr: PurrMeshCollider.set_triangles is for simulated code, not this machine's code.")


static func clear(_target: Node) -> void:
	push_error("Purr: PurrMeshCollider.clear is for simulated code, not this machine's code.")
