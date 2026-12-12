// Endless worlds & chunk streaming in Godot C# simulated code: lowers to packages/chunks.
// notes/chunks.md, notes/csharp-surface.md (ah).

using System;
using Godot;

namespace PurrNet.Simulation
{
    public static class Chunks
    {
        public struct Loading : IEvent { }
        public struct Unloading : IEvent { }

        public static float Size
        {
            get => throw new InvalidOperationException("Chunks.Size is simulated only.");
            set => throw new InvalidOperationException("Chunks.Size is simulated only.");
        }

        public static int Linger
        {
            get => throw new InvalidOperationException("Chunks.Linger is simulated only.");
            set => throw new InvalidOperationException("Chunks.Linger is simulated only.");
        }

        public static Vector3I ChunkAt(Vector3 position, float size) => throw new InvalidOperationException("Chunks.ChunkAt is simulated only.");

        /// <summary>Scopes <paramref name="target"/>'s network visibility to <paramref name="chunk"/>'s audience.</summary>
        public static void Attach(Node target, Chunk chunk) => throw new InvalidOperationException("Chunks.Attach is simulated only.");

        /// <summary>Scopes <paramref name="target"/>'s network visibility to <paramref name="chunk"/>'s audience.</summary>
        public static void Attach(Entity target, Chunk chunk) => throw new InvalidOperationException("Chunks.Attach is simulated only.");
    }

    public struct Chunk
    {
        public Vector3I At;
        public int Dimension;
        public VisibilityGroup Group;
        public Audience Audience;
        public int Seen;
        public bool Unloading;

        public Vector3 Center => throw new InvalidOperationException("Chunk.Center is simulated only.");
        public string Key => throw new InvalidOperationException("Chunk.Key is simulated only.");
    }
}
