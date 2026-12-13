// Deterministic navigation mesh (`Navigation.NavMesh`, `Navigation.PathStatus`) in Godot C# simulated code:
// lowers to packages/navigation (`Navigation.NavMesh`, `Navigation.PathStatus`).

using System;
using System.Collections.Generic;
using Godot;

namespace PurrNet.Simulation
{
    public static class Navigation
    {
        public enum PathStatus
        {
            Complete = 0,
            Partial = 1,
            Invalid = 2,
        }

        public struct NavMesh
        {
            public List<Vector3> Vertices;
            public List<int> Indices;
            public List<int> Areas;
            public List<float> Costs;
            public bool Built;

            public int TriangleCount() => throw new InvalidOperationException("Navigation.NavMesh.TriangleCount only works in simulated code.");
            public bool Build() => throw new InvalidOperationException("Navigation.NavMesh.Build only works in simulated code.");
            public int Nearest(Vector3 p, int mask, out Vector3 point) => throw new InvalidOperationException("Navigation.NavMesh.Nearest only works in simulated code.");
            public int Nearest(Vector3 p, out Vector3 point) => throw new InvalidOperationException("Navigation.NavMesh.Nearest only works in simulated code.");
            public PathStatus FindPath(Vector3 from, Vector3 to, int mask, List<Vector3> corners) => throw new InvalidOperationException("Navigation.NavMesh.FindPath only works in simulated code.");
            public PathStatus FindPath(Vector3 from, Vector3 to, List<Vector3> corners) => throw new InvalidOperationException("Navigation.NavMesh.FindPath only works in simulated code.");
            public bool Raycast(Vector3 from, Vector3 to, int mask, out Vector3 hit) => throw new InvalidOperationException("Navigation.NavMesh.Raycast only works in simulated code.");
            public bool Raycast(Vector3 from, Vector3 to, out Vector3 hit) => throw new InvalidOperationException("Navigation.NavMesh.Raycast only works in simulated code.");
            public static NavMesh FromMesh(Geometry.Mesh mesh) => throw new InvalidOperationException("Navigation.NavMesh.FromMesh only works in simulated code.");
        }
    }
}
