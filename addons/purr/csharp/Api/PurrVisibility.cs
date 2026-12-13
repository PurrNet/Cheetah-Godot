// Direct state hiding (`Visibility`, `Audience`, `VisibilityGroup`) in Godot C# simulated code.
// Lowers directly to Purr's built-in Visibility / Audience / VisibilityGroup types.

using System;
using System.Collections.Generic;

namespace PurrNet.Simulation
{
    /// <summary>
    /// A set of players who receive state. Use <c>All</c>, <c>None</c>, <c>Only(player)</c> or <c>From(players)</c>.
    /// </summary>
    public struct Audience
    {
        /// <summary>Every player.</summary>
        public static readonly Audience All;

        /// <summary>No players.</summary>
        public static readonly Audience None;

        /// <summary>Only this player.</summary>
        public static Audience Only(PlayerID player) => throw new InvalidOperationException("Audience.Only only works in simulated code.");

        /// <summary>These players.</summary>
        public static Audience From(List<PlayerID> players) => throw new InvalidOperationException("Audience.From only works in simulated code.");

        /// <summary>Adds a player.</summary>
        public void Add(PlayerID player) => throw new InvalidOperationException("Audience.Add only works in simulated code.");

        /// <summary>Removes a player.</summary>
        public void Remove(PlayerID player) => throw new InvalidOperationException("Audience.Remove only works in simulated code.");

        /// <summary>Whether this audience includes the player.</summary>
        public bool Contains(PlayerID player) => throw new InvalidOperationException("Audience.Contains only works in simulated code.");
    }

    /// <summary>
    /// A group of players that entities and components can share. <c>Visibility.Set(group, audience)</c> changes who
    /// receives them all.
    /// </summary>
    public struct VisibilityGroup
    {
    }

    /// <summary>
    /// Which players receive an entity. Set its <c>Group</c>, and use <c>Set&lt;T&gt;</c> and <c>Reset&lt;T&gt;</c> to
    /// limit single components further.
    /// </summary>
    public struct Visibility : IComponent
    {
        public VisibilityGroup Group;

        /// <summary>Creates a group with these players.</summary>
        public static VisibilityGroup CreateGroup(Audience audience) => throw new InvalidOperationException("Visibility.CreateGroup only works in simulated code.");

        /// <summary>Changes the players of a group, for everything that uses it.</summary>
        public static void Set(VisibilityGroup group, Audience audience) => throw new InvalidOperationException("Visibility.Set only works in simulated code.");

        /// <summary>Destroys a group. Entities that still use it stay hidden.</summary>
        public static void DestroyGroup(VisibilityGroup group) => throw new InvalidOperationException("Visibility.DestroyGroup only works in simulated code.");

        /// <summary>Sends component or node T only to these players, among those who receive the entity.</summary>
        public void Set<T>(Audience audience) where T : IComponent => throw new InvalidOperationException("Visibility.Set only works in simulated code.");

        /// <summary>Sends component or node T only to the players in a group.</summary>
        public void Set<T>(VisibilityGroup group) where T : IComponent => throw new InvalidOperationException("Visibility.Set only works in simulated code.");

        /// <summary>Makes component T visible again to everyone who receives the entity.</summary>
        public void Reset<T>() where T : IComponent => throw new InvalidOperationException("Visibility.Reset only works in simulated code.");
    }
}
