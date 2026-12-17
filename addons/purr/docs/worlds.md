# Generated worlds

## Meshes made by code

```gdscript
var mesh := Geometry.MeshData.new()
mesh.add_grid(center, size, cells, heights)      # also add_box, add_sphere, add_cylinder
mesh.weld()
mesh.recalculate_normals()
PurrMeshCollider.set_mesh(ground, mesh)          # ground: a StaticBody3D
```

Only a `StaticBody3D` collides with a mesh. To spawn pieces of ground, make a scene with a `SimulatedIdentity` root, a
`StaticBody3D` child and a `SimulatedComponent` child, and set the mesh from a `SimulatedSystem` registered
`.before(Stages.PHYSICS)`.

## Endless worlds

`Chunks` tells you which parts of the world are near a player, so only those exist:

```gdscript
func _ready() -> void:
	Simulated.on(Chunks.loading, _on_chunk_loading)
	Simulated.on(Chunks.unloading, _on_chunk_unloading)
```

- `Chunks.size = 16.0` is a chunk's width. `Chunks.linger = 60` is how many ticks one stays after everybody has left it.
- `Chunks.set_viewer(self, owner_id, Vector3i(2, 1, 2))` keeps the chunks around a node loaded for its player, here two
  to each side and one up and down.
- `Chunks.attach(instance, chunk)` puts a spawned scene in a chunk, so only players near it receive it. Remove it
  yourself in `_on_chunk_unloading`.

In those two functions, count with `static var`s or emit a signal. The node's own fields can't be changed beside a spawn
there.

Chunks hide the world from players who are far away, so they don't go together with
[host migration](networking.md#when-the-host-leaves).
