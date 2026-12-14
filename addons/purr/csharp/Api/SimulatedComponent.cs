// A simulated base is the one class of its file, so it has a script path (csharp/PurrScripts.cs).
using System;
using Godot;

namespace PurrNet.Simulation
{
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
}
