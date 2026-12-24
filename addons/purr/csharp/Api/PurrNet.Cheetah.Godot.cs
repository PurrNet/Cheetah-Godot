// PurrNet.Cheetah API for Godot 4 .NET (C#).
// Compiled by Godot .NET projects via addons/purr/csharp/PurrNet.Cheetah.Godot.props and by purr-cs --host godot.
// Simulated methods lower to Purr at build time; plain C# ([View], [On<T>, Local], _Process, UI buttons) calls
// PurrGodotBridge against the /root/Purr autoload.

using System;
using System.Collections;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using Godot;

namespace PurrNet.Cheetah
{
    // ---- Marker interfaces ----
    public interface IComponent { }
    public interface ISingleton { }
    public interface IEvent { }
    public interface IInput { }
    public interface IScene { }
    public interface IRow { }

    // ---- Attributes ----

    [AttributeUsage(AttributeTargets.Assembly)]
    public sealed class SettingsAttribute : Attribute
    {
        public Type startScene;
        public float maxRewind;
        public string title;
        public int tickRate;
        public int maxPlayers;
        public string appId;
        public string version;
        public bool hostMigration;
        public Prediction prediction;
        public float predictionRange;
        public bool stats;
        public bool shards;
        public float reach;
        public bool debugViews;
        /// <summary>Checks who can join, as a <see cref="MatchAuthenticator{T}"/>. Without it, anyone can join.</summary>
        public Type authenticator;
    }

    public enum Prediction { Rollback = 0, Delay = 1 }

    [AttributeUsage(AttributeTargets.Method)] public sealed class DevAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method)] public sealed class SimulateAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method)] public sealed class ViewAttribute : Attribute { }
    /// <summary>
    /// Makes a call of this method from simulated code a view: <c>PlayHit(amount);</c> means <c>View(() =>
    /// PlayHit(amount));</c>. The arguments are worked out at the call, and the method runs once on each machine after
    /// the tick, as plain C# that can use Godot's nodes but can't change the match. Add <c>[Verified]</c> to wait until
    /// the server confirms the tick. Called on another simulated node it runs on that node; a static one runs once on
    /// each machine. From a <c>[View]</c>, an <c>[On&lt;T&gt;, Local]</c> method or plain C#, it is an ordinary call.
    /// </summary>
    [AttributeUsage(AttributeTargets.Method)] public sealed class ViewCallAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method)] public sealed class NativeAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method)] public sealed class CommandAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Parameter)] public sealed class SenderAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Parameter | AttributeTargets.Field)] public sealed class VerifiedAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Field)] public sealed class PreviousAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Struct)] public sealed class WithOwnershipAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Struct)] public sealed class WithoutOwnershipAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Struct | AttributeTargets.Field | AttributeTargets.Method | AttributeTargets.Parameter)] public sealed class LocalAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Struct)] public sealed class SparseAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Field)] public sealed class PositionAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Field)] public sealed class AbsoluteAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Field)] public sealed class DontExtrapolateAttribute : Attribute { }
    [Obsolete("[DontPredict] is now [DontExtrapolate]", true), System.ComponentModel.EditorBrowsable(System.ComponentModel.EditorBrowsableState.Never)]
    [AttributeUsage(AttributeTargets.Field)] public sealed class DontPredictAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Field)] public sealed class SnapAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Field)] public sealed class RotationAttribute : Attribute { }
    [AttributeUsage(AttributeTargets.Method)] public sealed class UnorderedAttribute : Attribute { }
    /// <summary>
    /// Keeps a [Command] on the server. No other player gets what it was called with, even one who sees its target.
    /// They get its results, of what they can see. In a game that hides nothing it changes nothing.
    /// </summary>
    [AttributeUsage(AttributeTargets.Method)] public sealed class SecretAttribute : Attribute { }

    [AttributeUsage(AttributeTargets.Method)]
    public sealed class OnAttribute<T> : Attribute where T : struct, IEvent { }

    /// <summary>
    /// Runs when a simulated field changes. The method takes (), (T newValue) or (T oldValue, T newValue).
    /// Add <see cref="LocalAttribute"/> to run it on this machine, and <see cref="VerifiedAttribute"/> to wait for the server.
    /// </summary>
    [AttributeUsage(AttributeTargets.Method)]
    public sealed class OnChangedAttribute : Attribute
    {
        public string Field { get; }
        public OnChangedAttribute(string field) => Field = field;
    }

    [AttributeUsage(AttributeTargets.Method, AllowMultiple = true)]
    public sealed class BeforeAttribute<T> : Attribute where T : class { }

    [AttributeUsage(AttributeTargets.Method, AllowMultiple = true)]
    public sealed class AfterAttribute<T> : Attribute where T : class { }

    /// <summary>Only entities that have <typeparamref name="T"/>, like <c>[With&lt;Owner&gt;]</c> for those a player owns.</summary>
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Struct | AttributeTargets.Parameter, AllowMultiple = true)]
    public sealed class WithAttribute<T> : Attribute { public bool Local; }

    /// <summary>Only entities that don't have <typeparamref name="T"/>.</summary>
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Struct | AttributeTargets.Parameter, AllowMultiple = true)]
    public sealed class WithoutAttribute<T> : Attribute { public bool Local; }

    // The typeof form still compiles, but completion offers only [With<T>] and [Without<T>]
    [System.ComponentModel.EditorBrowsable(System.ComponentModel.EditorBrowsableState.Never)]
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Struct | AttributeTargets.Parameter, AllowMultiple = true)]
    public sealed class WithAttribute : Attribute
    {
        public WithAttribute(Type component) { }
        public bool Local;
    }

    [System.ComponentModel.EditorBrowsable(System.ComponentModel.EditorBrowsableState.Never)]
    [AttributeUsage(AttributeTargets.Method | AttributeTargets.Struct | AttributeTargets.Parameter, AllowMultiple = true)]
    public sealed class WithoutAttribute : Attribute
    {
        public WithoutAttribute(Type component) { }
        public bool Local;
    }

    public enum Stages { Tick, Physics }

    [AttributeUsage(AttributeTargets.Method)]
    public sealed class StageAttribute : Attribute { public StageAttribute(object phase, int offset = 0) { } }

    [AttributeUsage(AttributeTargets.Method, AllowMultiple = true)]
    public sealed class BeforeAttribute : Attribute { public BeforeAttribute(object what) { } }

    [AttributeUsage(AttributeTargets.Method, AllowMultiple = true)]
    public sealed class AfterAttribute : Attribute { public AfterAttribute(object what) { } }

    [AttributeUsage(AttributeTargets.Field)]
    public sealed class DefaultAttribute : Attribute
    {
        public DefaultAttribute(float value) { }
        public DefaultAttribute(int value) { }
        public DefaultAttribute(bool value) { }
        public DefaultAttribute(params float[] components) { }
        public DefaultAttribute(string value) { }
        public DefaultAttribute(object member) { }
        public DefaultAttribute(int[] items) { }
        public DefaultAttribute(string[] items) { }
    }

    [AttributeUsage(AttributeTargets.Field | AttributeTargets.Parameter)]
    public sealed class ClampAttribute : Attribute { public ClampAttribute(float min, float max) { } }

    [AttributeUsage(AttributeTargets.Field | AttributeTargets.Parameter)]
    public sealed class MaxAttribute : Attribute { public MaxAttribute(float max) { } }

    [AttributeUsage(AttributeTargets.Field)]
    public sealed class LengthAttribute : Attribute { public LengthAttribute(int length) { } }

    [AttributeUsage(AttributeTargets.Method)]
    public sealed class ChannelAttribute : Attribute { public ChannelAttribute(object channel) { } }

    [AttributeUsage(AttributeTargets.Method)]
    public sealed class NativeNameAttribute : Attribute { public NativeNameAttribute(string name) { } }

    [AttributeUsage(AttributeTargets.Field)]
    public sealed class NameAttribute : Attribute { public NameAttribute(string name) { } }

    [AttributeUsage(AttributeTargets.Field)]
    public sealed class AssetAttribute : Attribute { public AssetAttribute(string path) { } }

    // ---- Core value types ----

    [Serializable]
    public readonly struct PlayerID : IEquatable<PlayerID>
    {
        readonly ulong _id;
        public ulong Id => _id;
        public PlayerID(ulong id) => _id = id;
        public bool Equals(PlayerID other) => _id == other._id;
        public override bool Equals(object obj) => obj is PlayerID other && Equals(other);
        public override int GetHashCode() => _id.GetHashCode();
        public override string ToString() => _id == 0 ? "None" : _id.ToString();
        public static bool operator ==(PlayerID a, PlayerID b) => a._id == b._id;
        public static bool operator !=(PlayerID a, PlayerID b) => a._id != b._id;
    }

    [Serializable]
    public struct Entity : IEquatable<Entity>
    {
        public readonly ulong birth;
        public readonly ulong lineage;

        public Entity(ulong birth, ulong lineage) { this.birth = birth; this.lineage = lineage; }
        public void Destroy() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public static bool operator ==(Entity a, Entity b) => a.birth == b.birth && a.lineage == b.lineage;
        public static bool operator !=(Entity a, Entity b) => !(a == b);
        public bool Equals(Entity other) => this == other;
        public override bool Equals(object other) => other is Entity e && this == e;
        public override int GetHashCode() => unchecked(birth.GetHashCode() * 397 ^ lineage.GetHashCode());
    }

    [Serializable]
    public struct LocalEntity : IEquatable<LocalEntity>
    {
        public readonly ulong birth;
        public readonly ulong lineage;

        public LocalEntity(ulong birth, ulong lineage) { this.birth = birth; this.lineage = lineage; }
        public static bool operator ==(LocalEntity a, LocalEntity b) => a.birth == b.birth && a.lineage == b.lineage;
        public static bool operator !=(LocalEntity a, LocalEntity b) => !(a == b);
        public bool Equals(LocalEntity other) => this == other;
        public override bool Equals(object other) => other is LocalEntity e && this == e;
        public override int GetHashCode() => unchecked(birth.GetHashCode() * 397 ^ lineage.GetHashCode());
    }

    public struct Owner : IComponent
    {
        public PlayerID player;
    }

    /// <summary>Why this machine is no longer in a match.</summary>
    public enum DisconnectReason
    {
        /// <summary>This machine left.</summary>
        Left = 0,
        /// <summary>The host stopped answering, or never did.</summary>
        TimedOut = 1,
        /// <summary>The host runs another build of the game. The message says what differs.</summary>
        WrongBuild = 2,
        /// <summary>The host's machine left, which ended the match.</summary>
        ServerLeft = 3,
        /// <summary>The match couldn't start or be found, like when the port is in use or the room code is wrong.</summary>
        Failed = 4,
        /// <summary>The match ended.</summary>
        Ended = 5,
        /// <summary>The host kicked this player.</summary>
        Kicked = 6,
        /// <summary>The host banned this player until the match ends.</summary>
        Banned = 7,
        /// <summary>The match is full.</summary>
        Full = 8,
        /// <summary>The host closed the match to new players.</summary>
        Closed = 9,
        /// <summary>The game's MatchAuthenticator refused this player.</summary>
        Denied = 10,
    }

    // ---- Built-in Events ----

    public static partial class Events
    {
        public struct EarlySpawned : IEvent { }
        public struct Spawned : IEvent { }
        public struct Destroyed : IEvent { }
        public struct Shown : IEvent { }
        public struct Hidden : IEvent { }
        public struct PlayerJoined : IEvent { public PlayerID Player; }
        public struct PlayerLeft : IEvent { public PlayerID Player; }

        /// <summary>This machine left a match, was removed from it, or couldn't join it. Only sent on this machine.</summary>
        public struct Disconnected : IEvent
        {
            public DisconnectReason Reason;
            /// <summary>Why, in words to show the player. "" if there is nothing to add.</summary>
            public string Message;
        }

        public struct Touched : IEvent
        {
            public Node3D Other;
            public bool Trigger;
        }

        public struct Parted : IEvent
        {
            public Node3D Other;
            public bool Trigger;
        }

        public struct Touched2D : IEvent
        {
            public Node2D Other;
            public bool Trigger;
        }

        public struct Parted2D : IEvent
        {
            public Node2D Other;
            public bool Trigger;
        }

        public struct JointBroke : IEvent
        {
            public Joint3D Joint;
            public Node3D Other;
            public Vector3 Force;
            public Vector3 Torque;
        }
    }

    namespace Builtins
    {
        public struct Transform : IComponent
        {
            public Vector3 localPosition;
            public Quaternion localRotation;
            public Vector3 localScale;
            public Vector3 position;
        }

        [AttributeUsage(AttributeTargets.Field | AttributeTargets.Parameter)]
        public sealed class MinAttribute : Attribute { public MinAttribute(float min) { } }
    }

    // ---- Match clock, world operations & Session ----

    public static class Match
    {
        public static Entity Spawn<T1>(T1 a) where T1 : IComponent => default;
        public static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => default;
        public static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => default;
        public static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => default;
        public static Entity Spawn<T1, T2, T3, T4, T5>(T1 a, T2 b, T3 c, T4 d, T5 e) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent where T5 : IComponent => default;
        public static Entity Spawn<T1, T2, T3, T4, T5, T6>(T1 a, T2 b, T3 c, T4 d, T5 e, T6 f) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent where T5 : IComponent where T6 : IComponent => default;
        public static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => default;
        public static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => default;
        public static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c, Chunk inChunk) where T1 : IComponent where T2 : IComponent where T3 : IComponent => default;
        public static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d, Chunk inChunk) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => default;
        public static void Send<T>(T value) where T : struct, IEvent { }

        /// <summary>
        /// Mark this simulation tick as the last one. The rest of the tick runs, and a prediction can still
        /// roll back. Keep the outcome in game state.
        /// </summary>
        public static void Finish() => throw new InvalidOperationException(
            "Match.Finish() needs simulated code. Call it from a [Simulate] method. To leave this machine's session, use Session.Leave().");

        public static Found<T> FindAll<T>() => PurrGodotBridge.FindAll<T>();

        /// <summary>The tick's length in seconds, scaled by <see cref="TimeScale"/>. In fixed-step code, the fixed step's full length.</summary>
        public static float DeltaTime => PurrGodotBridge.DeltaTime();
        /// <summary>The length of a tick and fixed step in seconds, without <see cref="TimeScale"/>.</summary>
        public static float FixedDeltaTime => PurrGodotBridge.FixedDeltaTime();
        /// <summary>Seconds since the match started, scaled by <see cref="TimeScale"/>.</summary>
        public static float Time => PurrGodotBridge.Time();
        /// <summary>
        /// The match's time in seconds since it last changed scene (<c>ChangeSceneToFile</c>, <c>ChangeSceneToPacked</c>,
        /// <c>ReloadCurrentScene</c> in simulated code), and since it started before the first change. Unity's
        /// <c>Time.timeSinceLevelLoad</c>, in the match's time.
        /// </summary>
        public static float TimeSinceLevelLoad => PurrGodotBridge.TimeSinceLevelLoad();
        /// <summary>The match's time at the last fixed step in seconds.</summary>
        public static float FixedTime => PurrGodotBridge.FixedTime();
        /// <summary>The tick's length in seconds, not scaled. Only in a match that sets <see cref="TimeScale"/>.</summary>
        public static float UnscaledDeltaTime => PurrGodotBridge.UnscaledDeltaTime();
        /// <summary>Seconds since the match started, not scaled. Only in a match that sets <see cref="TimeScale"/>.</summary>
        public static float UnscaledTime => PurrGodotBridge.UnscaledTime();
        /// <summary>The match's time scale: 0 pauses, 1 is full speed. Only simulated code can set it.</summary>
        public static float TimeScale
        {
            get => PurrGodotBridge.TimeScale();
            set => throw new InvalidOperationException("Match.TimeScale can only be set in simulated code ([Simulate], [On<T>] or [Command]).");
        }
        /// <summary>The current tick number, counting from 0.</summary>
        public static int Tick => PurrGodotBridge.Tick();
        /// <summary>The length of a tick in seconds.</summary>
        public static float Dt => PurrGodotBridge.Dt();
        /// <summary>Seconds since the match started.</summary>
        public static float T => PurrGodotBridge.T();
    }

    /// <summary>The state of time travel and replay (<see cref="Session.Travel"/>).</summary>
    public struct TravelInfo
    {
        public int State;
        public int First;
        public int Kept;
        public int Last;
        public int Shown;
        public int TickRate;
        public bool Paused;
        public bool Replaying;
        public bool Playing;
        public int Checked;
        public int Differs;
        public int Unreadable;
        public int OtherBuild;
        public bool Background;
        public int Followed;
        public string Hash;
        public string Expected;
        public string Got;
        public string Why;
        public string Refused;
        public int FieldsReset;
        public int EntitiesDropped;
        public int TasksDropped;
    }

    public static class Session
    {
        public static string Room => PurrGodotBridge.SessionRoom();
        public static bool Start() => PurrGodotBridge.SessionRequest(1);
        public static bool Join(string code) => PurrGodotBridge.SessionRequest(2, code);
        public static bool ConnectTo(string address, int port = 7777) => PurrGodotBridge.SessionRequest(3, address, port);
        /// <summary>Leaves this match and starts a fresh solo match.</summary>
        public static bool Leave() => PurrGodotBridge.SessionRequest(4) && Start();
        public static bool Open(int port = 0) => PurrGodotBridge.SessionRequest(5, "", port);
        public static bool Close() => PurrGodotBridge.SessionRequest(6);
        public static bool Kick(PlayerID player, string message = "") => PurrGodotBridge.SessionRequest(7, message, (int)player.Id);
        public static bool KickAll(string message = "") => PurrGodotBridge.SessionRequest(8, message);
        public static bool End() => PurrGodotBridge.SessionRequest(9);
        public static bool Ban(PlayerID player, string message = "") => PurrGodotBridge.SessionRequest(13, message, (int)player.Id);
        public static bool Unban(PlayerID player) => PurrGodotBridge.SessionRequest(14, "", (int)player.Id);

        /// <summary>
        /// Raised when this machine leaves a match, is removed from it, or can't join it. The message is "" if there is
        /// nothing to add. Use it from plain code like a menu, and remove the handler (<c>-=</c>) in <c>_ExitTree</c>.
        /// <code>Session.Disconnected += (reason, message) =&gt; { if (reason == DisconnectReason.Denied) why.Text = message; };</code>
        /// </summary>
        public static event Action<DisconnectReason, string> Disconnected
        {
            add => PurrGodotBridge.HearDisconnects(value, true);
            remove => PurrGodotBridge.HearDisconnects(value, false);
        }

        /// <summary>
        /// Sets this player's input: the struct your simulated code reads as <c>in Aim aim</c>. The last value set is what
        /// every tick sends, so set it each frame, in <c>_Process</c>. A bool that was true in any frame since the last tick
        /// is true in the next one, so a short press is never lost. Set before the match runs, it is kept and used once it
        /// starts. Returns false, with the reason in the Output panel, if <typeparamref name="T"/> isn't this game's input.
        /// </summary>
        public static bool SetInput<T>(T input) where T : struct, IInput => PurrGodotBridge.SetInput(input);

        /// <summary>
        /// How softly objects move to their right place after a wrong prediction. 1 adapts to the player's ping, 2 takes
        /// twice as long, 0 jumps at once. Changes only what this machine shows. Starts as Project Settings &gt; Cheetah
        /// &gt; Correction Smoothing.
        /// </summary>
        public static float CorrectionSmoothing
        {
            get => PurrGodotBridge.CorrectionSmoothing;
            set => PurrGodotBridge.CorrectionSmoothing = value;
        }

        public static void SetDesyncCheck(bool on) => PurrGodotBridge.SetDesyncCheck(on);
        public static byte[] SaveCheckpoint() => PurrGodotBridge.SaveCheckpoint();
        public static bool LoadCheckpoint(byte[] bytes) => PurrGodotBridge.LoadCheckpoint(bytes);
        public static void SetTimeTravel(float seconds) => PurrGodotBridge.SetTimeTravel(seconds);
        public static bool Pause() => PurrGodotBridge.Pause();
        public static bool Resume() => PurrGodotBridge.Resume();
        public static bool Step() => PurrGodotBridge.Step();
        public static bool ShowTick(int tick) => PurrGodotBridge.ShowTick(tick);
        public static bool ContinueFromHere() => PurrGodotBridge.ContinueFromHere();
        public static byte[] Recording() => PurrGodotBridge.Recording();
        public static bool SaveRecording(string path) => PurrGodotBridge.SaveRecording(path);
        public static bool Replay(byte[] bytes) => PurrGodotBridge.Replay(bytes);
        public static void EndReplay() => PurrGodotBridge.EndReplay();
        public static TravelInfo Travel() => PurrGodotBridge.Travel();
        public static byte[] InspectPacket() => PurrGodotBridge.InspectPacket();
    }

    public static class Simulated
    {
        public static PhysicsDirectSpaceState3D Rewind3D() => null;
        public static PhysicsDirectSpaceState2D Rewind2D() => null;
    }

    // ---- Deterministic Math, Random, Debug, Wait ----

    public static class Math
    {
        public const float PI = 3.1415927f;
        public static float Sin(float x) => (float)System.Math.Sin(x);
        public static float Cos(float x) => (float)System.Math.Cos(x);
        public static float Tan(float x) => (float)System.Math.Tan(x);
        public static float Asin(float x) => (float)System.Math.Asin(x);
        public static float Acos(float x) => (float)System.Math.Acos(x);
        public static float Atan(float x) => (float)System.Math.Atan(x);
        public static float Atan2(float y, float x) => (float)System.Math.Atan2(y, x);
        public static float Sqrt(float x) => (float)System.Math.Sqrt(x);
        public static float Pow(float a, float b) => (float)System.Math.Pow(a, b);
        public static float Exp(float x) => (float)System.Math.Exp(x);
        public static float Log(float x) => (float)System.Math.Log(x);
        public static float Abs(float x) => System.Math.Abs(x);
        public static int Abs(int x) => x < 0 ? unchecked(-x) : x;
        public static float Sign(float x) => x > 0f ? 1f : (x < 0f ? -1f : 0f);
        public static float Floor(float x) => (float)System.Math.Floor(x);
        public static float Ceil(float x) => (float)System.Math.Ceiling(x);
        public static float Round(float x) => (float)System.Math.Round(x);
        public static float Min(float a, float b) => a < b ? a : b;
        public static int Min(int a, int b) => a < b ? a : b;
        public static float Max(float a, float b) => a > b ? a : b;
        public static int Max(int a, int b) => a > b ? a : b;
        public static float Clamp(float x, float a, float b) => x < a ? a : (x > b ? b : x);
        public static int Clamp(int x, int a, int b) => x < a ? a : (x > b ? b : x);
        public static float Lerp(float a, float b, float t) => a + (b - a) * t;
        public static Vector2 Lerp(Vector2 a, Vector2 b, float t) => new Vector2(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t);
        public static Vector3 Lerp(Vector3 a, Vector3 b, float t) => new Vector3(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t, a.Z + (b.Z - a.Z) * t);
        public static float Length(Vector2 v) => (float)System.Math.Sqrt(v.X * v.X + v.Y * v.Y);
        public static float Length(Vector3 v) => (float)System.Math.Sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z);
        public static float LengthSq(Vector2 v) => v.X * v.X + v.Y * v.Y;
        public static float LengthSq(Vector3 v) => v.X * v.X + v.Y * v.Y + v.Z * v.Z;
        public static Vector2 Normalize(Vector2 v)
        {
            float len = Length(v);
            return len > 0f ? new Vector2(v.X / len, v.Y / len) : Vector2.Zero;
        }
        public static Vector3 Normalize(Vector3 v)
        {
            float len = Length(v);
            return len > 0f ? new Vector3(v.X / len, v.Y / len, v.Z / len) : Vector3.Zero;
        }
        public static Quaternion Normalize(Quaternion q)
        {
            float len = (float)System.Math.Sqrt(q.X * q.X + q.Y * q.Y + q.Z * q.Z + q.W * q.W);
            return len > 0f ? new Quaternion(q.X / len, q.Y / len, q.Z / len, q.W / len) : Quaternion.Identity;
        }
        public static float Dot(Vector2 a, Vector2 b) => a.X * b.X + a.Y * b.Y;
        public static float Dot(Vector3 a, Vector3 b) => a.X * b.X + a.Y * b.Y + a.Z * b.Z;
        public static Vector3 Cross(Vector3 a, Vector3 b)
            => new Vector3(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X);
        public static float Perlin(Vector2 p) => Perlin2D(p, 0);
        public static int AsInt(float x) => BitConverter.SingleToInt32Bits(x);

        const uint XxhP2 = 0x85EBCA77u;
        const uint XxhP3 = 0xC2B2AE3Du;
        const uint XxhP4 = 0x27D4EB2Fu;
        const uint XxhP5 = 0x165667B1u;

        static uint XxhRotl(uint x, int r) => (x << r) | (x >> (32 - r));
        static uint XxhWord(uint h, int word) => XxhRotl(unchecked(h + (uint)word * XxhP3), 17) * XxhP4;
        static int XxhEnd(uint h)
        {
            h ^= h >> 15;
            h *= XxhP2;
            h ^= h >> 13;
            h *= XxhP3;
            h ^= h >> 16;
            return (int)(h & 0x7FFFFFFFu);
        }
        static int Hash3(int x, int y, int seed) => XxhEnd(XxhWord(XxhWord(XxhWord(XxhP5 + 12u, x), y), seed));
        static float Fade(float t) => t * t * t * (t * (t * 6.0f - 15.0f) + 10.0f);
        static float Grad2(int h, float x, float y)
        {
            float gx = 1.0f;
            float gy = 0.0f;
            if ((h & 4) != 0)
            {
                gx = 0.70710678f;
                gy = 0.70710678f;
                if ((h & 1) != 0) gx = -0.70710678f;
                if ((h & 2) != 0) gy = -0.70710678f;
            }
            else if ((h & 2) != 0)
            {
                gx = 0.0f;
                gy = 1.0f;
                if ((h & 1) != 0) gy = -1.0f;
            }
            else if ((h & 1) != 0)
            {
                gx = -1.0f;
            }
            return gx * x + gy * y;
        }
        static float Perlin2D(Vector2 p, int seed)
        {
            float fx = Floor(p.X);
            float fy = Floor(p.Y);
            int ix = (int)fx;
            int iy = (int)fy;
            int jx = unchecked(ix + 1);
            int jy = unchecked(iy + 1);
            float x = p.X - fx;
            float y = p.Y - fy;
            float u = Fade(x);
            float v = Fade(y);
            float n00 = Grad2(Hash3(ix, iy, seed), x, y);
            float n10 = Grad2(Hash3(jx, iy, seed), x - 1.0f, y);
            float n01 = Grad2(Hash3(ix, jy, seed), x, y - 1.0f);
            float n11 = Grad2(Hash3(jx, jy, seed), x - 1.0f, y - 1.0f);
            float a = n00 + u * (n10 - n00);
            float b = n01 + u * (n11 - n01);
            return (a + v * (b - a)) * 1.41421356f;
        }
    }

    public static class Random
    {
        public static float NextFloat() => throw new InvalidOperationException("Random.NextFloat only works in simulated code ([Simulate], [On<T>] or [Command]).");
        public static int NextInt() => throw new InvalidOperationException("Random.NextInt only works in simulated code ([Simulate], [On<T>] or [Command]).");
        public static int Range(int min, int max) => throw new InvalidOperationException("Random.Range only works in simulated code ([Simulate], [On<T>] or [Command]).");
        public static float Range(float min, float max) => throw new InvalidOperationException("Random.Range only works in simulated code ([Simulate], [On<T>] or [Command]).");
    }

    public static class Debug
    {
        public static void Log(object message) => GD.Print(message);
    }

    public static class Wait
    {
        public static PurrTask Seconds(float seconds) => default;
        public static PurrTask Ticks(int ticks) => default;
        public static PurrTask NextTick() => default;
    }

    // ---- Queries, World, Devices, Tasks, Commands, Found ----

    public struct World
    {
        public T Get<T>(Entity entity) where T : struct, IComponent => default;
        public bool Has<T>(Entity entity) where T : struct, IComponent => false;
        public void Set<T>(Entity entity, T value) where T : struct, IComponent { }
    }

    public struct Devices
    {
        public MouseDevice mouse;
        public KeyboardDevice keyboard;
    }

    public struct MouseDevice
    {
        public Vector2 position;
        public Vector2 delta;
        public ButtonState left, right, middle;
    }

    public struct KeyboardDevice
    {
        public ButtonState a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t, u, v, w, x, y, z;
        public ButtonState digit0, digit1, digit2, digit3, digit4, digit5, digit6, digit7, digit8, digit9;
        public ButtonState space, enter, escape, tab, backspace, insert, delete, home, end, pageUp, pageDown;
        public ButtonState upArrow, downArrow, leftArrow, rightArrow;
        public ButtonState leftShift, rightShift, leftCtrl, rightCtrl, leftAlt, rightAlt, capsLock;
        public ButtonState f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12;
    }

    public struct ButtonState
    {
        /// <summary>True while the button is held down.</summary>
        public bool pressed;
        /// <summary>True on the tick the button went down.</summary>
        public bool down;
        /// <summary>True on the tick the button went up.</summary>
        public bool up;
    }

    public struct Query<TRow> : IEnumerable<TRow> where TRow : struct, IRow
    {
        public Query<TRow> Indexed() => this;
        public Enumerator GetEnumerator() => default;
        IEnumerator<TRow> IEnumerable<TRow>.GetEnumerator() => throw new InvalidOperationException("Queries only work in simulated code.");
        IEnumerator IEnumerable.GetEnumerator() => throw new InvalidOperationException("Queries only work in simulated code.");
        public struct Enumerator
        {
            readonly TRow[] row;
            Enumerator(TRow[] row) => this.row = row;
            public ref TRow Current => ref row[0];
            public bool MoveNext() => throw new InvalidOperationException("Queries only work in simulated code.");
        }
    }

    public readonly struct Found<T> : IEnumerable<T>
    {
        readonly T[] items; // Kept for every FindAll<T> until the match's nodes change: nothing writes to it
        readonly byte[] bytes;
        internal Found(T[] items) { this.items = items; bytes = null; }
        internal Found(byte[] bytes) { items = null; this.bytes = bytes; }
        ReadOnlySpan<T> Rows => bytes == null ? default : PurrGodotBridge.Component<T>.Cast(bytes);
        public int Count => items?.Length ?? Rows.Length;
        public T this[int i] => items != null ? items[i] : Rows[i];
        public Found<T> Indexed() => this;
        public IEnumerable<T> Parallel() => this;
        public delegate void ReadAction(ReadOnlySpan<T> rows);
        public void Read(ReadAction visit)
        {
            if (visit == null) throw new ArgumentNullException(nameof(visit));
            if (items == null) visit(Rows);
            else visit(items);
        }
        public int CopyTo(Span<T> destination)
        {
            int n = Count;
            CheckLength(destination.Length, n);
            if (items == null) Rows.CopyTo(destination);
            else for (int i = 0; i < n; i++) destination[i] = items[i];
            return n;
        }
        public int CopyTo<U>(U[] destination, Func<T, U> select) => CopyTo(destination.AsSpan(), select);
        public int CopyTo<U>(Span<U> destination, Func<T, U> select)
        {
            if (select == null) throw new ArgumentNullException(nameof(select));
            var rows = Rows;
            int n = items?.Length ?? rows.Length;
            CheckLength(destination.Length, n);
            if (items == null)
                for (int i = 0; i < n; i++) destination[i] = select(rows[i]);
            else
                for (int i = 0; i < n; i++) destination[i] = select(items[i]);
            return n;
        }
        static void CheckLength(int length, int n)
        {
            if (length < n) throw new ArgumentException($"FindAll<{typeof(T).Name}>().CopyTo needs room for {n} rows. Pass a larger destination.", "destination");
        }
        public Enumerator GetEnumerator() => new Enumerator(this);
        IEnumerator<T> IEnumerable<T>.GetEnumerator() => GetEnumerator();
        IEnumerator IEnumerable.GetEnumerator() => GetEnumerator();
        public struct Enumerator : IEnumerator<T>
        {
            readonly Found<T> found;
            int index;
            internal Enumerator(Found<T> found) { this.found = found; index = -1; }
            public bool MoveNext() => ++index < found.Count;
            public T Current => found[index];
            object IEnumerator.Current => Current;
            public void Reset() => index = -1;
            public void Dispose() { }
        }
    }

    public static class Commands
    {
        public static Action<string, Entity?, object[]> Sink;
        public static void Submit(string command, Entity? entity, object[] values)
        {
            if (Sink != null) { Sink(command, entity, values); return; }
            PurrGodotBridge.SubmitCommand(command, entity, values);
        }
    }

    public static class PurrEvents
    {
        public static void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent
            => PurrGodotBridge.SubscribeGlobal<T>(handler, verified);
        public static void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent
            => PurrGodotBridge.UnsubscribeGlobal<T>(handler, verified);
        public static void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent
            => PurrGodotBridge.SubscribeGlobal<T>(handler, verified);
        public static void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent
            => PurrGodotBridge.UnsubscribeGlobal<T>(handler, verified);
    }

    public static class Local
    {
        public static LocalEntity Spawn<T1>(T1 a) where T1 : IComponent => default;
        public static LocalEntity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => default;
    }

    public delegate void RefAction<T>(ref T value);

    public static class Parallel
    {
        public static void ForEach<TRow>(Query<TRow> rows, Action<TRow> step) where TRow : struct, IRow { }
        public static void ForEach<TRow>(Query<TRow> rows, RefAction<TRow> step) where TRow : struct, IRow { }
        public static void For<T>(List<T> items, Action<int> step, int by = 1, int offset = 0) { }
    }

    public static class ParallelLoops
    {
        public static Query<TRow> Parallel<TRow>(this Query<TRow> rows) where TRow : struct, IRow => rows;
        public static IEnumerable<int> Parallel<T>(this List<T> items, int by = 1, int offset = 0) => Array.Empty<int>();
        public static List<T> Indexed<T>(this List<T> items) => items;
    }

    public static class EntityOperations
    {
        public static void Add<T>(this Entity entity, T component) where T : IComponent { }
        public static void Remove<T>(this Entity entity) where T : IComponent { }
        public static void Add<T>(this LocalEntity entity, T component) where T : IComponent { }
        public static void Remove<T>(this LocalEntity entity) where T : IComponent { }
    }

    public static class SnapOperations
    {
        public static void Snap(this Entity entity) { }
        public static void Snap<T>(this ref T value) where T : struct { }
    }

    public static class InputEdges
    {
        public static bool Down(this bool held) => false;
        public static bool Up(this bool held) => false;
    }

    public static class Identities
    {
        public static T Previous<T>(this T identity) where T : class, ISimulatedNode => identity;
        public static T GetComponent<T>(this Entity entity) where T : IComponent => default;
        public static bool TryGetComponent<T>(this Entity entity, out T component) where T : IComponent { component = default; return false; }
        public static bool HasComponent<T>(this Entity entity) where T : IComponent => false;
    }

    // ---- Shown lines (View(() => ...)) runtime contracts ----

    [EditorBrowsable(EditorBrowsableState.Never)]
    public interface IShownOnce
    {
        bool PurrPlay(int line, ref ShownValues values);
    }

    [EditorBrowsable(EditorBrowsableState.Never)]
    public struct ShownValues
    {
        readonly object[] values;
        public ShownValues(object[] values) => this.values = values ?? Array.Empty<object>();
        object At(int i) => values != null && i >= 0 && i < values.Length ? values[i] : null;
        public int Int(int i) => At(i) is int v ? v : Convert.ToInt32(At(i) ?? 0);
        public long Long(int i) => At(i) is long v ? v : Convert.ToInt64(At(i) ?? 0L);
        public long Whole(int i) => Convert.ToInt64(At(i) ?? 0L); // An enum's value, which the generated part casts back
        public byte Byte(int i) => At(i) is byte v ? v : Convert.ToByte(At(i) ?? (byte)0);
        public float Float(int i) => At(i) is float v ? v : Convert.ToSingle(At(i) ?? 0f);
        public double Double(int i) => At(i) is double v ? v : Convert.ToDouble(At(i) ?? 0.0);
        public bool Bool(int i) => At(i) is bool v ? v : Convert.ToBoolean(At(i) ?? false);
        public char Char(int i) => At(i) is char v ? v : Convert.ToChar(At(i) ?? '\0');
        public string Text(int i) => At(i)?.ToString() ?? ""; // Text, as the line that sent it had it
        public Vector2 Vector2(int i) => At(i) is Vector2 v ? v : default;
        public Vector3 Vector3(int i) => At(i) is Vector3 v ? v : default;
        public Vector4 Vector4(int i) => At(i) is Vector4 v ? v : default;
        public Vector2I Vector2I(int i) => At(i) is Vector2I v ? v : default;
        public Vector3I Vector3I(int i) => At(i) is Vector3I v ? v : default;
        public Quaternion Quaternion(int i) => At(i) is Quaternion v ? v : Godot.Quaternion.Identity;
        public Color Color(int i) => At(i) is Color v ? v : default;
        public Entity Entity(int i) => At(i) is Entity v ? v : At(i) is ISimulatedNode sn ? sn.Entity : default;
        public PlayerID Player(int i) => At(i) is PlayerID v ? v : new PlayerID((ulong)Convert.ToInt64(At(i) ?? 0L));
        public T Identity<T>(int i) where T : class => At(i) as T;
    }

    // (Tasks, and [Worker]: PurrTask.cs)

    // ---- Results ----

    public readonly struct Failure<E> { public readonly E error; public Failure(E error) => this.error = error; }
    public static class Results { public static Failure<E> Fail<E>(E error) => new Failure<E>(error); }
    public readonly struct Result<T, E>
    {
        public static implicit operator Result<T, E>(T value) => default;
        public static implicit operator Result<T, E>(Failure<E> failure) => default;
        public T Try() => default;
        public T Or(T fallback) => fallback;
        public T OrDefault() => default;
        public bool TryGet(out T value) { value = default; return false; }
        public bool Failed(out E error) { error = default; return false; }
        public bool Is(E error) => false;
    }
    public readonly struct Result<E>
    {
        public static implicit operator Result<E>(Failure<E> failure) => default;
        public static Result<E> Ok => default;
        public void Try() { }
        public void OrDefault() { }
        public bool Succeeded() => false;
        public bool Failed(out E error) { error = default; return false; }
        public bool Is(E error) => false;
    }
}
