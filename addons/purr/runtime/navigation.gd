## Deterministic navigation mesh over walkable triangles (packages/navigation).
## Builds and queries paths, nearest points, and surface raycasts identically on every machine.
class_name Navigation
extends RefCounted

enum PathStatus {
	COMPLETE = 0,
	PARTIAL = 1,
	INVALID = 2,
}

## Result of [method NavMesh.raycast].
class Hit extends RefCounted:
	## True when the ray left the walkable surface before reaching the target.
	var hit: bool = false
	## Where the ray hit the walkable boundary (or the target if clear).
	var point: Vector3 = Vector3.ZERO

## Result of [method NavMesh.nearest].
class NearestPoint extends RefCounted:
	## True when a walkable triangle was found.
	var found: bool = false
	## Triangle index on the NavMesh, or -1 if none.
	var triangle: int = -1
	## Closest point on the walkable surface.
	var point: Vector3 = Vector3.ZERO

## A deterministic triangle navigation mesh (up is +Y, triangles face up).
class NavMesh extends RefCounted:
	var vertices: Array[Vector3] = []
	var indices: Array[int] = []
	var areas: Array[int] = []
	var costs: Array[float] = []
	var built: bool = false

	## Builds a ready-to-query NavMesh from a [Geometry.MeshData] surface.
	static func from_mesh(_mesh: Geometry.MeshData) -> NavMesh:
		return NavMesh.new()

	## Number of triangles in the mesh.
	func triangle_count() -> int:
		return 0

	## Builds triangle adjacency and spatial buckets. Returns false if invalid.
	func build() -> bool:
		return false

	## Nearest point on a walkable triangle matching [param mask] (default -1 = all areas).
	func nearest(_point: Vector3, _mask: int = -1) -> NearestPoint:
		return NearestPoint.new()

	## Computes the shortest funneled path from [param from] to [param to] into [param corners].
	func find_path(_from: Vector3, _to: Vector3, _corners: Array[Vector3], _mask: int = -1) -> PathStatus:
		return PathStatus.INVALID

	## Casts a ray along the walkable surface from [param from] to [param to].
	func raycast(_from: Vector3, _to: Vector3, _mask: int = -1) -> Hit:
		return Hit.new()
