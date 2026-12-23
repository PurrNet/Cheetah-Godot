// Runtime procedural triangle-mesh collider for Godot C# simulated code: lowers to Box3D.MeshCollider.

using System;
using System.Collections.Generic;
using Godot;

namespace PurrNet.Cheetah
{
    [Icon("res://addons/purr/icons/PurrMeshCollider.svg")]
    public partial class PurrMeshCollider : Node3D, IComponent
    {
        public void Set(Geometry.Mesh mesh) => throw new InvalidOperationException("PurrMeshCollider.Set only works in simulated code.");
        public void Set(List<Vector3> vertices, List<int> indices) => throw new InvalidOperationException("PurrMeshCollider.Set only works in simulated code.");
        public void Clear() => throw new InvalidOperationException("PurrMeshCollider.Clear only works in simulated code.");
    }
}
