// Runtime procedural triangle-mesh collider for Godot C# simulated code: lowers to Box3D.MeshCollider.
// notes/geometry.md, notes/csharp-surface.md (ag).

using System;
using System.Collections.Generic;
using Godot;

namespace PurrNet.Simulation
{
    public partial class PurrMeshCollider : Node3D, IComponent
    {
        public void Set(Geometry.Mesh mesh) => throw new InvalidOperationException("PurrMeshCollider.Set is simulated only.");
        public void Set(List<Vector3> vertices, List<int> indices) => throw new InvalidOperationException("PurrMeshCollider.Set is simulated only.");
        public void Clear() => throw new InvalidOperationException("PurrMeshCollider.Clear is simulated only.");
    }
}
