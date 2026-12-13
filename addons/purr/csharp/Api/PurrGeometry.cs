// Procedural geometry in simulated code: lowers to packages/geometry (`Geometry.Mesh`, `Geometry.Bounds`).

using System;
using System.Collections.Generic;
using Godot;

namespace PurrNet.Simulation
{
    public static class Geometry
    {
        public struct Bounds
        {
            public Vector3 Min;
            public Vector3 Max;
            public bool Empty;

            public Vector3 Center() => throw new InvalidOperationException("Geometry.Bounds.Center only works in simulated code.");
            public Vector3 Extents() => throw new InvalidOperationException("Geometry.Bounds.Extents only works in simulated code.");
        }

        public struct Mesh
        {
            public List<Vector3> Vertices;
            public List<Vector3> Normals;
            public List<Vector4> Tangents;
            public List<Vector2> Uvs;
            public List<int> Indices;

            public int TriangleCount() => throw new InvalidOperationException("Geometry.Mesh.TriangleCount only works in simulated code.");
            public void Clear() => throw new InvalidOperationException("Geometry.Mesh.Clear only works in simulated code.");
            public Bounds GetBounds() => throw new InvalidOperationException("Geometry.Mesh.GetBounds only works in simulated code.");
            public bool Valid() => throw new InvalidOperationException("Geometry.Mesh.Valid only works in simulated code.");
            public bool AddBox(Vector3 center, Vector3 size) => throw new InvalidOperationException("Geometry.Mesh.AddBox only works in simulated code.");
            public bool AddGrid(Vector3 center, Vector2 size, Vector2I cells, List<float> heights = null) => throw new InvalidOperationException("Geometry.Mesh.AddGrid only works in simulated code.");
            public bool AddSphere(Vector3 center, float radius, int segments, int rings) => throw new InvalidOperationException("Geometry.Mesh.AddSphere only works in simulated code.");
            public bool AddCylinder(Vector3 center, float radius, float height, int segments) => throw new InvalidOperationException("Geometry.Mesh.AddCylinder only works in simulated code.");
            public void Append(Mesh other) => throw new InvalidOperationException("Geometry.Mesh.Append only works in simulated code.");
            public int Weld(float tolerance = 0f) => throw new InvalidOperationException("Geometry.Mesh.Weld only works in simulated code.");
            public void RecalculateNormals() => throw new InvalidOperationException("Geometry.Mesh.RecalculateNormals only works in simulated code.");
            public bool RecalculateTangents() => throw new InvalidOperationException("Geometry.Mesh.RecalculateTangents only works in simulated code.");
            public void Transform(Vector3 offset, Quaternion rotation, Vector3 scale) => throw new InvalidOperationException("Geometry.Mesh.Transform only works in simulated code.");
            public void FlipWinding() => throw new InvalidOperationException("Geometry.Mesh.FlipWinding only works in simulated code.");
        }
    }
}
