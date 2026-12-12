// Godot 4 .NET simulated node base classes.
// Mirror Godot's node hierarchy and GDScript's simulated bases (SimulatedIdentity, SimulatedRigidBody3D, etc.)
// so every simulated C# script inherits from the exact Godot node type it represents.

using System;
using System.Collections.Generic;
using Godot;

namespace PurrNet.Simulation
{
    public abstract partial class SimulatedIdentity : Node3D, ISimulatedNode
    {
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => Match.Spawn(a, inChunk);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b, inChunk);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedIdentity2D : Node2D, ISimulatedNode
    {
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => Match.Spawn(a, inChunk);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b, inChunk);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedComponent : Node, ISimulatedNode
    {
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedRigidBody3D : RigidBody3D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public override void _EnterTree()
        {
            base._EnterTree();
            if (!Engine.IsEditorHint())
            {
                AxisLockLinearX = false;
                AxisLockLinearY = false;
                AxisLockLinearZ = false;
                AxisLockAngularX = false;
                AxisLockAngularY = false;
                AxisLockAngularZ = false;
                FreezeMode = FreezeModeEnum.Kinematic;
                Freeze = true;
            }
        }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => Match.Spawn(a, inChunk);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b, inChunk);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedAnimatableBody3D : AnimatableBody3D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedCharacterBody3D : CharacterBody3D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => Match.Spawn(a, inChunk);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b, inChunk);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedArea3D : Area3D, ISimulatedNode
    {
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedRigidBody2D : RigidBody2D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public override void _EnterTree()
        {
            base._EnterTree();
            if (!Engine.IsEditorHint())
            {
                FreezeMode = FreezeModeEnum.Kinematic;
                Freeze = true;
            }
        }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedAnimatableBody2D : AnimatableBody2D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedCharacterBody2D : CharacterBody2D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedArea2D : Area2D, ISimulatedNode
    {
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedStaticBody3D : StaticBody3D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => Match.Spawn(a, inChunk);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b, inChunk);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }

    public abstract partial class SimulatedStaticBody2D : StaticBody2D, ISimulatedNode
    {
        [Export] public bool Rewind;
        public Entity Entity { get; set; }
        public bool Alive { get; set; }
        public PlayerID OwnerId { get; set; }
        public bool IsOwner { get; set; }

        public void GiveOwnership(PlayerID player) { }
        public void RemoveOwnership() { }
        public void Send<T>(T value) where T : struct, IEvent { }
        public bool HasComponent<T>() => false;
        public T GetComponent<T>() => default;
        public bool TryGetComponent<T>(out T component) { component = default; return false; }
        public T AddComponent<T>() => default;
        public void AddComponent<T>(T component) where T : IComponent { }
        public void RemoveComponent<T>() { }
        public static void Destroy(Entity entity) { }
        protected void View(Action view) => view?.Invoke();
        protected void View(bool verified, Action view) => view?.Invoke();
        protected static Found<T> FindAll<T>() => Match.FindAll<T>();
        protected static Entity Spawn<T1>(T1 a) where T1 : IComponent => Match.Spawn(a);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b);
        protected static Entity Spawn<T1>(T1 a, Chunk inChunk) where T1 : IComponent => Match.Spawn(a, inChunk);
        protected static Entity Spawn<T1, T2>(T1 a, T2 b, Chunk inChunk) where T1 : IComponent where T2 : IComponent => Match.Spawn(a, b, inChunk);
        protected static Entity Spawn<T1, T2, T3>(T1 a, T2 b, T3 c) where T1 : IComponent where T2 : IComponent where T3 : IComponent => Match.Spawn(a, b, c);
        protected static Entity Spawn<T1, T2, T3, T4>(T1 a, T2 b, T3 c, T4 d) where T1 : IComponent where T2 : IComponent where T3 : IComponent where T4 : IComponent => Match.Spawn(a, b, c, d);
        public void Subscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action<T> handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);
        public void Subscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.SubscribeEntity<T>(this, handler, verified);
        public void Unsubscribe<T>(Action handler, bool verified = false) where T : struct, IEvent => PurrGodotBridge.UnsubscribeEntity<T>(this, handler, verified);

        public void _PurrSetEntity(long birth, long lineage, bool alive, long ownerId, bool isOwner)
        {
            Entity = new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
            Alive = alive;
            OwnerId = new PlayerID(unchecked((ulong)ownerId));
            IsOwner = isOwner;
        }
        public void _PurrSetField(string name, Variant value) => PurrGodotBridge.SetNodeField(this, name, value);
        public void _PurrSetEntityField(string name, long birth, long lineage, GodotObject target) => PurrGodotBridge.SetNodeEntityField(this, name, birth, lineage, target);
        public void _PurrDispatchViews(bool first = true) => PurrGodotBridge.DispatchNodeViews(this, first);
        public void _PurrDispatchEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchNodeEvent(this, eventName, fields, predicted, verified);
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);
        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGodotBridge.SyncStatics(singletons);
        public void _PurrPlayOnce(int line, Godot.Collections.Array args)
            => PurrGodotBridge.DispatchShownOnce(this, line, args);
    }
}
