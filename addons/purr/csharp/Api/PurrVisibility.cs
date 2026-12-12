// Direct state hiding (`Visibility`, `Audience`, `VisibilityGroup`) in Godot C# simulated code.
// Lowers directly to Purr's built-in Visibility / Audience / VisibilityGroup types.

using System;
using System.Collections.Generic;

namespace PurrNet.Simulation
{
    /// <summary>
    /// A set of players permitted to receive state. <c>All</c> and <c>None</c> are values;
    /// <c>Only(player)</c> and <c>From(players)</c> select players.
    /// </summary>
    public struct Audience
    {
        /// <summary>Every player.</summary>
        public static readonly Audience All;

        /// <summary>No player.</summary>
        public static readonly Audience None;

        /// <summary>An audience containing this player.</summary>
        public static Audience Only(PlayerID player) => throw new InvalidOperationException("Audience.Only is simulated only.");

        /// <summary>An audience containing the listed players; duplicate players count once.</summary>
        public static Audience From(List<PlayerID> players) => throw new InvalidOperationException("Audience.From is simulated only.");

        /// <summary>Adds a player to this writable audience value.</summary>
        public void Add(PlayerID player) => throw new InvalidOperationException("Audience.Add is simulated only.");

        /// <summary>Removes a player from this writable audience value.</summary>
        public void Remove(PlayerID player) => throw new InvalidOperationException("Audience.Remove is simulated only.");

        /// <summary>Whether this audience includes the player.</summary>
        public bool Contains(PlayerID player) => throw new InvalidOperationException("Audience.Contains is simulated only.");
    }

    /// <summary>
    /// A shared visibility audience handle. <c>Visibility.Set(group, audience)</c> updates every member;
    /// groups don't own entities or their lifetime.
    /// </summary>
    public struct VisibilityGroup
    {
    }

    /// <summary>
    /// An entity's visibility policy. Its <c>Group</c> supplies a shared audience; component overrides
    /// (<c>Set&lt;T&gt;</c> / <c>Reset&lt;T&gt;</c>) restrict individual components or simulated nodes further.
    /// </summary>
    public struct Visibility : IComponent
    {
        public VisibilityGroup Group;

        /// <summary>Creates a match-owned shared audience.</summary>
        public static VisibilityGroup CreateGroup(Audience audience) => throw new InvalidOperationException("Visibility.CreateGroup is simulated only.");

        /// <summary>Changes the shared group's audience for every member.</summary>
        public static void Set(VisibilityGroup group, Audience audience) => throw new InvalidOperationException("Visibility.Set is simulated only.");

        /// <summary>Releases the shared group. Stale group handles remain restricted rather than becoming public.</summary>
        public static void DestroyGroup(VisibilityGroup group) => throw new InvalidOperationException("Visibility.DestroyGroup is simulated only.");

        /// <summary>Restricts component or simulated node T's audience further than the entity permits.</summary>
        public void Set<T>(Audience audience) where T : IComponent => throw new InvalidOperationException("Visibility.Set is simulated only.");

        /// <summary>Restricts component or simulated node T to the live audience of a shared group.</summary>
        public void Set<T>(VisibilityGroup group) where T : IComponent => throw new InvalidOperationException("Visibility.Set is simulated only.");

        /// <summary>Removes the component override so its audience follows the entity again.</summary>
        public void Reset<T>() where T : IComponent => throw new InvalidOperationException("Visibility.Reset is simulated only.");
    }
}
