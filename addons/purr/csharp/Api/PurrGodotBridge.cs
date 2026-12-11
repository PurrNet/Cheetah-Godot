// Runtime bridge between Godot C# simulated scripts / UI and the shared /root/Purr (PurrRunner) autoload.
using System;
using System.Collections.Generic;
using System.Reflection;
using Godot;

namespace PurrNet.Simulation
{
    internal static class PurrGodotBridge
    {
        static Node Runner()
        {
            var tree = Engine.GetMainLoop() as SceneTree;
            return tree?.Root?.GetNodeOrNull("Purr");
        }

        static float FallbackTickDt()
        {
            int rate = Engine.PhysicsTicksPerSecond;
            return rate > 0 ? 1f / rate : 1f / 60f;
        }

        internal static float TimeScale()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "time_scale").AsSingle() : 1f;
        }

        internal static float FixedDeltaTime()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "fixed_delta_time").AsSingle() : FallbackTickDt();
        }

        internal static float DeltaTime()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "delta_time").AsSingle() : FallbackTickDt();
        }

        internal static float Time()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "time").AsSingle() : 0f;
        }

        internal static float FixedTime()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "fixed_time").AsSingle() : 0f;
        }

        internal static float UnscaledDeltaTime() => FixedDeltaTime();

        internal static float UnscaledTime()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "unscaled_time").AsSingle() : 0f;
        }

        internal static int Tick()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "tick").AsInt32() : 0;
        }

        internal static float Dt() => FixedDeltaTime();

        internal static float T() => UnscaledTime();

        internal static string SessionRoom()
        {
            var runner = Runner();
            if (runner == null) return "";
            var status = runner.Get("status").AsGodotDictionary();
            return status != null && status.TryGetValue("room", out var v) ? v.AsString() : "";
        }

        internal static bool SessionRequest(int kind, string text = "", int number = 0)
        {
            var runner = Runner();
            if (runner == null)
            {
                GD.PushError("Purr: Session needs the Purr autoload (turn the Purr plugin on in Project Settings > Plugins).");
                return false;
            }
            return runner.Call("request", kind, text ?? "", number).AsBool();
        }

        internal static void SubmitCommand(string command, Entity? entity, object[] values)
        {
            var runner = Runner();
            if (runner == null)
            {
                GD.PushError($"Purr: can't send command `{command}` without the Purr autoload.");
                return;
            }
            var arr = new Godot.Collections.Array();
            if (values != null)
            {
                foreach (var v in values)
                    arr.Add(ToVariant(v));
            }
            long birth = entity.HasValue ? unchecked((long)entity.Value.birth) : 0L;
            long lineage = entity.HasValue ? unchecked((long)entity.Value.lineage) : 0L;
            runner.Call("command_raw", command, birth, lineage, arr);
        }

        internal static Found<T> FindAll<T>()
        {
            var list = new List<T>();
            var tree = Engine.GetMainLoop() as SceneTree;
            var root = tree?.CurrentScene;
            if (root != null)
                Collect(root, list);
            return new Found<T>(list);
        }

        static void Collect<T>(Node node, List<T> list)
        {
            if (node is T match && (!(node is ISimulatedNode sim) || sim.Alive))
                list.Add(match);
            int count = node.GetChildCount();
            for (int i = 0; i < count; i++)
                Collect(node.GetChild(i), list);
        }

        // ---- Reflection-cached [View] and [On<T>, Local] dispatch for C# nodes ----

        sealed class NodeDispatchInfo
        {
            public readonly List<MethodInfo> Views = new List<MethodInfo>();
            public readonly Dictionary<string, List<(MethodInfo Method, Type EventType, bool Verified)>> LocalHandlers
                = new Dictionary<string, List<(MethodInfo, Type, bool)>>(StringComparer.Ordinal);
        }

        static readonly Dictionary<Type, NodeDispatchInfo> Cache = new Dictionary<Type, NodeDispatchInfo>();

        static NodeDispatchInfo InfoFor(Type type)
        {
            if (Cache.TryGetValue(type, out var info)) return info;
            info = new NodeDispatchInfo();
            const BindingFlags flags = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic;
            foreach (var m in type.GetMethods(flags))
            {
                if (m.GetCustomAttribute<ViewAttribute>() != null && m.GetCustomAttribute<NativeAttribute>() == null && m.GetParameters().Length == 0)
                    info.Views.Add(m);
                if (m.GetCustomAttribute<LocalAttribute>() != null)
                {
                    foreach (var attr in m.GetCustomAttributes(false))
                    {
                        var at = attr.GetType();
                        if (!at.IsGenericType || at.GetGenericTypeDefinition() != typeof(OnAttribute<>)) continue;
                        var et = at.GetGenericArguments()[0];
                        bool verified = m.GetCustomAttribute<VerifiedAttribute>() != null;
                        string key = et.Name;
                        if (!info.LocalHandlers.TryGetValue(key, out var list))
                            info.LocalHandlers[key] = list = new List<(MethodInfo, Type, bool)>();
                        list.Add((m, et, verified));
                    }
                }
            }
            Cache[type] = info;
            return info;
        }

        internal static void DispatchNodeViews(Node node)
        {
            var info = InfoFor(node.GetType());
            for (int i = 0; i < info.Views.Count; i++)
                info.Views[i].Invoke(node, null);
        }

        internal static void DispatchNodeEvent(Node node, string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
        {
            var info = InfoFor(node.GetType());
            int dot = eventName.LastIndexOf('.');
            string shortName = dot >= 0 ? eventName.Substring(dot + 1) : eventName;
            if (info.LocalHandlers.TryGetValue(shortName, out var list))
            {
                for (int i = 0; i < list.Count; i++)
                {
                    var (method, eventType, wantVerified) = list[i];
                    if (wantVerified && !verified) continue;
                    if (!wantVerified && !predicted) continue;
                    var ps = method.GetParameters();
                    if (ps.Length == 0)
                        method.Invoke(node, null);
                    else
                        method.Invoke(node, new[] { HydrateEvent(eventType, fields) });
                }
            }
            foreach (var kv in EntitySubs)
            {
                if (!ReferenceEquals(kv.Key.Item1, node)) continue;
                var et = kv.Key.Item2;
                if (!string.Equals(et.Name, shortName, StringComparison.Ordinal)) continue;
                bool wantVerified = kv.Key.Item3;
                if (wantVerified && !verified) continue;
                if (!wantVerified && !predicted) continue;
                InvokeDelegates(kv.Value, et, fields);
            }
        }

        internal static void DispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
        {
            int dot = eventName.LastIndexOf('.');
            string shortName = dot >= 0 ? eventName.Substring(dot + 1) : eventName;
            foreach (var kv in GlobalSubs)
            {
                var et = kv.Key.Item1;
                if (!string.Equals(et.Name, shortName, StringComparison.Ordinal)) continue;
                bool wantVerified = kv.Key.Item2;
                if (wantVerified && !verified) continue;
                if (!wantVerified && !predicted) continue;
                InvokeDelegates(kv.Value, et, fields);
            }
        }

        static void InvokeDelegates(List<Delegate> handlers, Type eventType, Godot.Collections.Dictionary fields)
        {
            if (handlers == null || handlers.Count == 0) return;
            var snapshot = handlers.ToArray();
            object hydrated = null;
            for (int i = 0; i < snapshot.Length; i++)
            {
                var d = snapshot[i];
                if (d == null) continue;
                var ps = d.Method.GetParameters();
                if (ps.Length == 0)
                    d.DynamicInvoke();
                else
                {
                    hydrated ??= HydrateEvent(eventType, fields);
                    d.DynamicInvoke(hydrated);
                }
            }
        }

        internal static void DispatchShownOnce(Node node, int line, Godot.Collections.Array args)
        {
            if (!(node is IShownOnce shown)) return;
            var arr = new object[args?.Count ?? 0];
            for (int i = 0; i < arr.Length; i++)
                arr[i] = args[i].Obj;
            var values = new ShownValues(arr);
            shown.PurrPlay(line, ref values);
        }

        static object HydrateEvent(Type eventType, Godot.Collections.Dictionary fields)
        {
            var inst = Activator.CreateInstance(eventType);
            if (fields == null) return inst;
            foreach (var f in eventType.GetFields(BindingFlags.Public | BindingFlags.Instance))
            {
                if (!fields.TryGetValue(f.Name, out var v) && !fields.TryGetValue(char.ToLowerInvariant(f.Name[0]) + f.Name.Substring(1), out v))
                    continue;
                object val = FromVariant(v, f.FieldType);
                if (val != null) f.SetValue(inst, val);
            }
            return inst;
        }

        static object FromVariant(Variant v, Type target)
        {
            if (target == typeof(int)) return v.AsInt32();
            if (target == typeof(long)) return v.AsInt64();
            if (target == typeof(float)) return v.AsSingle();
            if (target == typeof(bool)) return v.AsBool();
            if (target == typeof(string)) return v.AsString();
            if (target == typeof(Vector2)) return v.AsVector2();
            if (target == typeof(Vector3)) return v.AsVector3();
            if (target == typeof(PlayerID)) return new PlayerID(unchecked((ulong)v.AsInt64()));
            if (typeof(GodotObject).IsAssignableFrom(target)) return v.AsGodotObject();
            return v.Obj;
        }

        static Variant ToVariant(object v)
        {
            if (v is int i) return i;
            if (v is long l) return l;
            if (v is float f) return f;
            if (v is double d) return d;
            if (v is bool b) return b;
            if (v is string s) return s;
            if (v is Vector2 v2) return v2;
            if (v is Vector3 v3) return v3;
            if (v is Quaternion q) return q;
            if (v is Color c) return c;
            if (v is PlayerID p) return unchecked((long)p.Id);
            if (v is GodotObject o) return o;
            return v?.ToString() ?? "";
        }

        static readonly Dictionary<(Type, bool), List<Delegate>> GlobalSubs = new Dictionary<(Type, bool), List<Delegate>>();
        static readonly Dictionary<(Node, Type, bool), List<Delegate>> EntitySubs = new Dictionary<(Node, Type, bool), List<Delegate>>();

        internal static void SubscribeGlobal<T>(Delegate handler, bool verified) where T : struct, IEvent
        {
            if (handler == null) return;
            var key = (typeof(T), verified);
            if (!GlobalSubs.TryGetValue(key, out var list)) GlobalSubs[key] = list = new List<Delegate>();
            list.Add(handler);
        }

        internal static void UnsubscribeGlobal<T>(Delegate handler, bool verified) where T : struct, IEvent
        {
            var key = (typeof(T), verified);
            if (GlobalSubs.TryGetValue(key, out var list)) list.Remove(handler);
        }

        internal static void SubscribeEntity<T>(Node node, Delegate handler, bool verified) where T : struct, IEvent
        {
            if (node == null || handler == null) return;
            var key = (node, typeof(T), verified);
            if (!EntitySubs.TryGetValue(key, out var list)) EntitySubs[key] = list = new List<Delegate>();
            list.Add(handler);
        }

        internal static void UnsubscribeEntity<T>(Node node, Delegate handler, bool verified) where T : struct, IEvent
        {
            var key = (node, typeof(T), verified);
            if (EntitySubs.TryGetValue(key, out var list)) list.Remove(handler);
        }
    }
}
