// Procedural geometry in simulated code: lowers to packages/geometry (`Geometry.Mesh`, `Geometry.Bounds`).
// notes/geometry.md, notes/csharp-surface.md (ag).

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

            public Vector3 Center() => throw new InvalidOperationException("Geometry.Bounds.Center is simulated only.");
            public Vector3 Extents() => throw new InvalidOperationException("Geometry.Bounds.Extents is simulated only.");
        }

        public struct Mesh
        {
            public List<Vector3> Vertices;
            public List<Vector3> Normals;
            public List<Vector4> Tangents;
            public List<Vector2> Uvs;
            public List<int> Indices;

            public int TriangleCount() => throw new InvalidOperationException("Geometry.Mesh.TriangleCount is simulated only.");
            public void Clear() => throw new InvalidOperationException("Geometry.Mesh.Clear is simulated only.");
            public Bounds GetBounds() => throw new InvalidOperationException("Geometry.Mesh.GetBounds is simulated only.");
            public bool Valid() => throw new InvalidOperationException("Geometry.Mesh.Valid is simulated only.");
            public bool AddBox(Vector3 center, Vector3 size) => throw new InvalidOperationException("Geometry.Mesh.AddBox is simulated only.");
            public bool AddGrid(Vector3 center, Vector2 size, Vector2I cells, List<float> heights = null) => throw new InvalidOperationException("Geometry.Mesh.AddGrid is simulated only.");
            public bool AddSphere(Vector3 center, float radius, int segments, int rings) => throw new InvalidOperationException("Geometry.Mesh.AddSphere is simulated only.");
            public bool AddCylinder(Vector3 center, float radius, float height, int segments) => throw new InvalidOperationException("Geometry.Mesh.AddCylinder is simulated only.");
            public void Append(Mesh other) => throw new InvalidOperationException("Geometry.Mesh.Append is simulated only.");
            public int Weld(float tolerance = 0f) => throw new InvalidOperationException("Geometry.Mesh.Weld is simulated only.");
            public void RecalculateNormals() => throw new InvalidOperationException("Geometry.Mesh.RecalculateNormals is simulated only.");
            public bool RecalculateTangents() => throw new InvalidOperationException("Geometry.Mesh.RecalculateTangents is simulated only.");
            public void Transform(Vector3 offset, Quaternion rotation, Vector3 scale) => throw new InvalidOperationException("Geometry.Mesh.Transform is simulated only.");
            public void FlipWinding() => throw new InvalidOperationException("Geometry.Mesh.FlipWinding is simulated only.");
        }
    }
}
