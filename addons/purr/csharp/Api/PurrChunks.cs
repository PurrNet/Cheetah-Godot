// Endless worlds & chunk streaming in Godot C# simulated code: lowers to packages/chunks.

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
            get => throw new InvalidOperationException("Chunks.Size only works in simulated code.");
            set => throw new InvalidOperationException("Chunks.Size only works in simulated code.");
        }

        public static int Linger
        {
            get => throw new InvalidOperationException("Chunks.Linger only works in simulated code.");
            set => throw new InvalidOperationException("Chunks.Linger only works in simulated code.");
        }

        public static Vector3I ChunkAt(Vector3 position, float size) => throw new InvalidOperationException("Chunks.ChunkAt only works in simulated code.");

        /// <summary>Shows <paramref name="target"/> only to players who receive <paramref name="chunk"/>.</summary>
        public static void Attach(Node target, Chunk chunk) => throw new InvalidOperationException("Chunks.Attach only works in simulated code.");

        /// <summary>Shows <paramref name="target"/> only to players who receive <paramref name="chunk"/>.</summary>
        public static void Attach(Entity target, Chunk chunk) => throw new InvalidOperationException("Chunks.Attach only works in simulated code.");
    }

    public struct Chunk
    {
        public Vector3I At;
        public int Dimension;
        public VisibilityGroup Group;
        public Audience Audience;
        public int Seen;
        public bool Unloading;

        public Vector3 Center => throw new InvalidOperationException("Chunk.Center only works in simulated code.");
        public string Key => throw new InvalidOperationException("Chunk.Key only works in simulated code.");
    }
}
