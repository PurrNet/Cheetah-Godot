// Runtime bridge between Godot C# simulated scripts / UI and the shared /root/Purr (PurrRunner) autoload.
using System;
using System.Collections.Generic;
using System.Reflection;
using Godot;

namespace PurrNet.Cheetah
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
                GD.PushError("Purr: Session needs the Purr autoload. Turn the Cheetah plugin on in Project Settings > Plugins.");
                return false;
            }
            return runner.Call("request", kind, text ?? "", number).AsBool();
        }

        static Action<DisconnectReason, string> gone;
        static Node heardFrom;   // The runner whose signal `gone` hears

        internal static void HearDisconnects(Action<DisconnectReason, string> handler, bool on)
        {
            gone = on ? gone + handler : gone - handler;
            var runner = Runner();
            if (!on || runner == heardFrom) return;
            if (runner == null)
            {
                GD.PushError("Purr: Session.Disconnected needs the Purr autoload. Turn on the Cheetah plugin in Project Settings > Plugins.");
                return;
            }
            heardFrom = runner;
            runner.Connect("disconnected", Callable.From<int, string>((reason, message) => gone?.Invoke((DisconnectReason)reason, message)));
        }

        internal static void SetDesyncCheck(bool on) => Runner()?.Call("set_desync_check", on);
        internal static byte[] SaveCheckpoint()
        {
            var bytes = Runner()?.Call("save_checkpoint").AsByteArray();
            return bytes != null && bytes.Length > 0 ? bytes : null;
        }
        internal static bool LoadCheckpoint(byte[] bytes) => bytes != null && bytes.Length > 0 && (Runner()?.Call("load_checkpoint", bytes).AsBool() ?? false);
        internal static void SetTimeTravel(float seconds) => Runner()?.Call("set_time_travel", seconds);
        internal static bool Pause() => Runner()?.Call("pause").AsBool() ?? false;
        internal static bool Resume() => Runner()?.Call("resume").AsBool() ?? false;
        internal static bool Step() => Runner()?.Call("step").AsBool() ?? false;
        internal static bool ShowTick(int tick) => Runner()?.Call("show_tick", tick).AsBool() ?? false;
        internal static bool ContinueFromHere() => Runner()?.Call("continue_from_here").AsBool() ?? false;
        internal static byte[] Recording() => Runner()?.Call("recording").AsByteArray() ?? Array.Empty<byte>();
        internal static bool SaveRecording(string path) => Runner()?.Call("save_recording", path ?? "").AsBool() ?? false;
        internal static bool Replay(byte[] bytes) => bytes != null && (Runner()?.Call("replay", bytes).AsBool() ?? false);
        internal static void EndReplay() => Runner()?.Call("end_replay");
        internal static byte[] InspectPacket() => Runner()?.Call("inspect_packet").AsByteArray() ?? Array.Empty<byte>();

        internal static TravelInfo Travel()
        {
            var runner = Runner();
            if (runner == null) return default;
            var d = runner.Call("travel").AsGodotDictionary();
            if (d == null || d.Count == 0) return default;
            int Int(string k) => d.TryGetValue(k, out var v) ? v.AsInt32() : 0;
            bool Bool(string k) => d.TryGetValue(k, out var v) && v.AsBool();
            string Str(string k) => d.TryGetValue(k, out var v) ? v.AsString() : "";
            return new TravelInfo
            {
                State = Int("state"),
                First = Int("first"),
                Kept = Int("kept"),
                Last = Int("last"),
                Shown = Int("shown"),
                TickRate = Int("tick_rate"),
                Paused = Bool("paused"),
                Replaying = Bool("replaying"),
                Playing = Bool("playing"),
                Checked = Int("checked"),
                Differs = Int("differs"),
                Unreadable = Int("unreadable"),
                OtherBuild = Int("other_build"),
                Background = Bool("background"),
                Followed = Int("followed"),
                Hash = Str("hash"),
                Expected = Str("expected"),
                Got = Str("got"),
                Why = Str("why"),
                Refused = Str("refused"),
                FieldsReset = Int("fields_reset"),
                EntitiesDropped = Int("entities_dropped"),
                TasksDropped = Int("tasks_dropped"),
            };
        }

        internal static void SubmitCommand(string command, Entity? entity, object[] values)
        {
            var runner = Runner();
            if (runner == null)
            {
                GD.PushError($"Purr: can't send command `{command}` without the Purr autoload. Turn the Cheetah plugin on in Project Settings > Plugins.");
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
            if (node == null) return;
            if (node is T match && (!(node is ISimulatedNode sim) || sim.Alive))
                list.Add(match);
            int count = node.GetChildCount();
            for (int i = 0; i < count; i++)
                Collect(node.GetChild(i), list);
        }

        // ---- Reflection-cached [View] and [On<T>, Local] dispatch for C# nodes ----

        // A plan is shared by all nodes of a script. Only nodes on the same entity
        // can supply arguments. A nested simulated body is a separate entity.
        sealed class StaticView
        {
            readonly MethodInfo method;
            readonly Type[] types;
            readonly object[] args;
            readonly List<Type> with = new List<Type>();
            readonly List<Type> without = new List<Type>();
            readonly bool? owned;

            public StaticView(MethodInfo method)
            {
                this.method = method;
                types = Array.ConvertAll(method.GetParameters(), p =>
                    p.ParameterType.IsByRef ? p.ParameterType.GetElementType() : p.ParameterType);
                args = new object[types.Length];
                foreach (var a in method.GetCustomAttributesData())
                {
                    var t = a.AttributeType;
                    if (t == typeof(WithOwnershipAttribute)) owned = true;
                    if (t == typeof(WithoutOwnershipAttribute)) owned = false;
                    if (t == typeof(WithAttribute)) with.Add((Type)a.ConstructorArguments[0].Value);
                    if (t == typeof(WithoutAttribute)) without.Add((Type)a.ConstructorArguments[0].Value);
                    if (!t.IsGenericType) continue;
                    if (t.GetGenericTypeDefinition() == typeof(WithAttribute<>)) with.Add(t.GetGenericArguments()[0]);
                    if (t.GetGenericTypeDefinition() == typeof(WithoutAttribute<>)) without.Add(t.GetGenericArguments()[0]);
                }
            }

            static bool CanBind(Type type, Type root) => type == typeof(Entity) ||
                type.IsAssignableFrom(root) || typeof(SimulatedComponent).IsAssignableFrom(type);

            public bool Matches(Type root)
            {
                foreach (var t in types) if (!CanBind(t, root)) return false;
                foreach (var t in with) if (!CanBind(t, root)) return false;
                return true;
            }

            static Node Find(Type type, Node root)
            {
                if (type.IsInstanceOfType(root)) return root;
                if (!typeof(SimulatedComponent).IsAssignableFrom(type)) return null;
                for (int i = 0, count = root.GetChildCount(); i < count; i++)
                {
                    var child = root.GetChild(i);
                    if (child is SimulatedComponent && type.IsInstanceOfType(child)) return child;
                }
                return null;
            }

            public void Invoke(Node node, bool first)
            {
                if (types.Length == 0 && with.Count == 0 && !first) return;
                var script = (ISimulatedNode)node;
                if (owned.HasValue && owned.Value != script.IsOwner) return;
                foreach (var t in with) if (Find(t, node) == null) return;
                foreach (var t in without) if (Find(t, node) != null) return;
                try
                {
                    for (int i = 0; i < types.Length; i++)
                    {
                        args[i] = types[i] == typeof(Entity) ? (object)script.Entity : Find(types[i], node);
                        if (args[i] == null) return;
                    }
                    method.Invoke(null, args);
                }
                finally { Array.Clear(args, 0, args.Length); }
            }
        }

        static readonly Dictionary<Assembly, List<StaticView>> AssemblyViews = new Dictionary<Assembly, List<StaticView>>();

        static List<StaticView> ViewsIn(Assembly assembly)
        {
            if (AssemblyViews.TryGetValue(assembly, out var views)) return views;
            views = new List<StaticView>();
            Type[] types;
            try { types = assembly.GetTypes(); }
            catch (ReflectionTypeLoadException e) { types = e.Types; }
            foreach (var type in types)
            {
                if (type == null || type.ContainsGenericParameters) continue;
                foreach (var method in type.GetMethods(BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly))
                    if (method.IsDefined(typeof(ViewAttribute), false) && !method.IsDefined(typeof(NativeAttribute), false))
                        views.Add(new StaticView(method));
            }
            AssemblyViews[assembly] = views;
            return views;
        }

        sealed class NodeDispatchInfo
        {
            public readonly List<StaticView> StaticViews = new List<StaticView>();
            public readonly List<MethodInfo> Views = new List<MethodInfo>();
            public readonly Dictionary<string, List<(MethodInfo Method, Type EventType, bool Verified)>> LocalHandlers
                = new Dictionary<string, List<(MethodInfo, Type, bool)>>(StringComparer.Ordinal);
            public readonly Dictionary<string, List<(MethodInfo Method, Type FieldType, int ParamCount, bool Verified)>> LocalChangedHandlers
                = new Dictionary<string, List<(MethodInfo, Type, int, bool)>>(StringComparer.Ordinal);
            public readonly Dictionary<string, FieldInfo> Fields = new Dictionary<string, FieldInfo>(StringComparer.Ordinal);
            public readonly Dictionary<string, PropertyInfo> Props = new Dictionary<string, PropertyInfo>(StringComparer.Ordinal);
        }

        static readonly Dictionary<Type, NodeDispatchInfo> Cache = new Dictionary<Type, NodeDispatchInfo>();

        static NodeDispatchInfo InfoFor(Type type)
        {
            if (Cache.TryGetValue(type, out var info)) return info;
            info = new NodeDispatchInfo();
            foreach (var view in ViewsIn(type.Assembly))
                if (view.Matches(type)) info.StaticViews.Add(view);
            const BindingFlags flags = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic;
            foreach (var m in type.GetMethods(flags))
            {
                if (m.GetCustomAttribute<ViewAttribute>() != null && m.GetCustomAttribute<NativeAttribute>() == null && m.GetParameters().Length == 0)
                    info.Views.Add(m);
                if (m.GetCustomAttribute<LocalAttribute>() != null)
                {
                    bool verified = m.GetCustomAttribute<VerifiedAttribute>() != null;
                    var onChanged = m.GetCustomAttribute<OnChangedAttribute>();
                    if (onChanged != null && !string.IsNullOrEmpty(onChanged.Field))
                    {
                        Type ownerType = null;
                        Type fieldType = null;
                        for (var cur = type; cur != null && cur != typeof(Node) && cur != typeof(object); cur = cur.BaseType)
                        {
                            const BindingFlags ff = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly;
                            var fi = cur.GetField(onChanged.Field, ff);
                            if (fi != null) { ownerType = cur; fieldType = fi.FieldType; break; }
                            var pi = cur.GetProperty(onChanged.Field, ff);
                            if (pi != null) { ownerType = cur; fieldType = pi.PropertyType; break; }
                        }
                        if (ownerType != null && fieldType != null)
                        {
                            string shortKey = ownerType.Name + "." + onChanged.Field;
                            if (!info.LocalChangedHandlers.TryGetValue(shortKey, out var clist))
                                info.LocalChangedHandlers[shortKey] = clist = new List<(MethodInfo, Type, int, bool)>();
                            clist.Add((m, fieldType, m.GetParameters().Length, verified));
                        }
                    }
                    foreach (var attr in m.GetCustomAttributes(false))
                    {
                        var at = attr.GetType();
                        if (!at.IsGenericType || at.GetGenericTypeDefinition() != typeof(OnAttribute<>)) continue;
                        var et = at.GetGenericArguments()[0];
                        string key = et.Name;
                        if (!info.LocalHandlers.TryGetValue(key, out var list))
                            info.LocalHandlers[key] = list = new List<(MethodInfo, Type, bool)>();
                        list.Add((m, et, verified));
                    }
                }
            }
            for (var cur = type; cur != null && cur != typeof(Node) && cur != typeof(object); cur = cur.BaseType)
            {
                const BindingFlags mflags = BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly;
                foreach (var fi in cur.GetFields(mflags))
                    if (!info.Fields.ContainsKey(fi.Name)) info.Fields[fi.Name] = fi;
                foreach (var pi in cur.GetProperties(mflags))
                    if (pi.CanWrite && pi.GetIndexParameters().Length == 0 && !info.Props.ContainsKey(pi.Name)) info.Props[pi.Name] = pi;
            }
            Cache[type] = info;
            return info;
        }

        internal static void SetNodeField(Node node, string name, Variant value)
        {
            if (node == null || string.IsNullOrEmpty(name)) return;
            var info = InfoFor(node.GetType());
            if (info.Fields.TryGetValue(name, out var fi))
            {
                if (typeof(Resource).IsAssignableFrom(fi.FieldType)) return;
                object converted = FromVariant(value, fi.FieldType);
                if (converted == null ? !fi.FieldType.IsValueType : fi.FieldType.IsInstanceOfType(converted))
                    fi.SetValue(node, converted);
                return;
            }
            if (info.Props.TryGetValue(name, out var pi))
            {
                if (typeof(Resource).IsAssignableFrom(pi.PropertyType)) return;
                object converted = FromVariant(value, pi.PropertyType);
                if (converted == null ? !pi.PropertyType.IsValueType : pi.PropertyType.IsInstanceOfType(converted))
                    pi.SetValue(node, converted);
            }
        }

        internal static void SetNodeEntityField(Node node, string name, long birth, long lineage, GodotObject target)
        {
            if (node == null || string.IsNullOrEmpty(name)) return;
            var info = InfoFor(node.GetType());
            if (info.Fields.TryGetValue(name, out var fi))
            {
                if (fi.FieldType == typeof(Entity))
                    fi.SetValue(node, new Entity(unchecked((ulong)birth), unchecked((ulong)lineage)));
                else if (typeof(GodotObject).IsAssignableFrom(fi.FieldType))
                    fi.SetValue(node, target != null && fi.FieldType.IsInstanceOfType(target) ? target : null);
                return;
            }
            if (info.Props.TryGetValue(name, out var pi))
            {
                if (pi.PropertyType == typeof(Entity))
                    pi.SetValue(node, new Entity(unchecked((ulong)birth), unchecked((ulong)lineage)));
                else if (typeof(GodotObject).IsAssignableFrom(pi.PropertyType))
                    pi.SetValue(node, target != null && pi.PropertyType.IsInstanceOfType(target) ? target : null);
            }
        }

        internal static void DispatchNodeViews(Node node, bool first)
        {
            var info = InfoFor(node.GetType());
            for (int i = 0; i < info.Views.Count; i++)
                info.Views[i].Invoke(node, null);
            foreach (var view in info.StaticViews) view.Invoke(node, first);
        }

        internal static void DispatchNodeEvent(Node node, string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
        {
            var info = InfoFor(node.GetType());
            if (eventName.StartsWith("Changed<", StringComparison.Ordinal) && eventName.EndsWith(">", StringComparison.Ordinal))
            {
                string inner = eventName.Substring(8, eventName.Length - 9);
                int lastDot = inner.LastIndexOf('.');
                int prevDot = lastDot > 0 ? inner.LastIndexOf('.', lastDot - 1) : -1;
                string shortKey = prevDot >= 0 ? inner.Substring(prevDot + 1) : inner;
                if (info.LocalChangedHandlers.TryGetValue(shortKey, out var clist))
                {
                    for (int i = 0; i < clist.Count; i++)
                    {
                        var (method, fieldType, paramCount, wantVerified) = clist[i];
                        if (wantVerified && !verified) continue;
                        if (!wantVerified && !predicted) continue;
                        if (paramCount == 0)
                            method.Invoke(node, null);
                        else if (paramCount == 1)
                        {
                            object nv = fields != null && fields.TryGetValue("value", out var v) ? FromVariant(v, fieldType) : null;
                            method.Invoke(node, new[] { nv });
                        }
                        else if (paramCount == 2)
                        {
                            object ov = fields != null && fields.TryGetValue("old", out var o) ? FromVariant(o, fieldType) : null;
                            object nv = fields != null && fields.TryGetValue("value", out var v) ? FromVariant(v, fieldType) : null;
                            method.Invoke(node, new[] { ov, nv });
                        }
                    }
                }
                return;
            }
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
            InvokeSubscriptions(EntitySubs, node, shortName, fields, predicted, verified);
        }

        internal static void DispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
        {
            int dot = eventName.LastIndexOf('.');
            string shortName = dot >= 0 ? eventName.Substring(dot + 1) : eventName;
            InvokeGlobalSubscriptions(shortName, fields, predicted, verified);
        }

        static void InvokeSubscriptions(Dictionary<(Node, Type, bool), List<Delegate>> table, Node node, string shortName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
        {
            if (table.Count == 0) return;
            List<(Type EventType, Delegate Handler)> matches = null;
            foreach (var kv in table)
            {
                if (!ReferenceEquals(kv.Key.Item1, node)) continue;
                var eventType = kv.Key.Item2;
                if (!string.Equals(eventType.Name, shortName, StringComparison.Ordinal)) continue;
                bool wantVerified = kv.Key.Item3;
                if (wantVerified && !verified) continue;
                if (!wantVerified && !predicted) continue;
                if (matches == null) matches = new List<(Type, Delegate)>();
                foreach (var d in kv.Value) matches.Add((eventType, d));
            }
            if (matches == null) return;
            for (int i = 0; i < matches.Count; i++)
                InvokeHandler(matches[i].Handler, matches[i].EventType, fields);
        }

        static void InvokeGlobalSubscriptions(string shortName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
        {
            if (GlobalSubs.Count == 0) return;
            List<(Type EventType, Delegate Handler)> matches = null;
            foreach (var kv in GlobalSubs)
            {
                var eventType = kv.Key.Item1;
                if (!string.Equals(eventType.Name, shortName, StringComparison.Ordinal)) continue;
                bool wantVerified = kv.Key.Item2;
                if (wantVerified && !verified) continue;
                if (!wantVerified && !predicted) continue;
                if (matches == null) matches = new List<(Type, Delegate)>();
                foreach (var d in kv.Value) matches.Add((eventType, d));
            }
            if (matches == null) return;
            for (int i = 0; i < matches.Count; i++)
                InvokeHandler(matches[i].Handler, matches[i].EventType, fields);
        }

        static void InvokeHandler(Delegate handler, Type eventType, Godot.Collections.Dictionary fields)
        {
            if (handler is Action action)
                action();
            else
                handler.DynamicInvoke(HydrateEvent(eventType, fields));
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
            => HydrateStruct(eventType, fields);

        sealed class StructInfo
        {
            public readonly (FieldInfo Field, string CamelName)[] Fields;
            public readonly (PropertyInfo Prop, string CamelName)[] Props;

            public StructInfo(Type type)
            {
                const BindingFlags flags = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance;
                var fs = type.GetFields(flags);
                var flist = new List<(FieldInfo, string)>(fs.Length);
                for (int i = 0; i < fs.Length; i++)
                {
                    var f = fs[i];
                    if (f.Name.Length > 0 && f.Name[0] == '<') continue;
                    string camel = f.Name.Length > 0 ? char.ToLowerInvariant(f.Name[0]) + f.Name.Substring(1) : f.Name;
                    flist.Add((f, camel));
                }
                Fields = flist.ToArray();

                var ps = type.GetProperties(flags);
                var plist = new List<(PropertyInfo, string)>();
                for (int i = 0; i < ps.Length; i++)
                {
                    var p = ps[i];
                    if (!p.CanWrite || p.GetIndexParameters().Length != 0) continue;
                    string camel = p.Name.Length > 0 ? char.ToLowerInvariant(p.Name[0]) + p.Name.Substring(1) : p.Name;
                    plist.Add((p, camel));
                }
                Props = plist.ToArray();
            }
        }

        static readonly Dictionary<Type, StructInfo> StructCache = new Dictionary<Type, StructInfo>();

        static StructInfo StructInfoFor(Type type)
        {
            if (StructCache.TryGetValue(type, out var info)) return info;
            info = new StructInfo(type);
            StructCache[type] = info;
            return info;
        }

        static object HydrateStruct(Type structType, Godot.Collections.Dictionary fields)
        {
            var inst = Activator.CreateInstance(structType);
            if (fields == null) return inst;
            var sinfo = StructInfoFor(structType);
            for (int i = 0; i < sinfo.Fields.Length; i++)
            {
                var (f, camel) = sinfo.Fields[i];
                if (!fields.TryGetValue(f.Name, out var v) && !fields.TryGetValue(camel, out v))
                    continue;
                object val = FromVariant(v, f.FieldType);
                if (val == null ? !f.FieldType.IsValueType : f.FieldType.IsInstanceOfType(val))
                    f.SetValue(inst, val);
            }
            for (int i = 0; i < sinfo.Props.Length; i++)
            {
                var (p, camel) = sinfo.Props[i];
                if (!fields.TryGetValue(p.Name, out var v) && !fields.TryGetValue(camel, out v))
                    continue;
                object val = FromVariant(v, p.PropertyType);
                if (val == null ? !p.PropertyType.IsValueType : p.PropertyType.IsInstanceOfType(val))
                    p.SetValue(inst, val);
            }
            return inst;
        }

        sealed class StaticClassInfo
        {
            public readonly Dictionary<string, FieldInfo> Fields = new Dictionary<string, FieldInfo>(StringComparer.Ordinal);
            public readonly Dictionary<string, PropertyInfo> Props = new Dictionary<string, PropertyInfo>(StringComparer.Ordinal);
        }

        static Dictionary<string, StaticClassInfo> StaticsCache;

        static Dictionary<string, StaticClassInfo> EnsureStaticsCache()
        {
            if (StaticsCache != null) return StaticsCache;
            var map = new Dictionary<string, StaticClassInfo>(StringComparer.Ordinal);
            var assemblies = AppDomain.CurrentDomain.GetAssemblies();
            for (int a = 0; a < assemblies.Length; a++)
            {
                var asm = assemblies[a];
                if (asm.IsDynamic) continue;
                var aname = asm.GetName().Name;
                if (string.IsNullOrEmpty(aname)) continue;
                if (aname.StartsWith("System", StringComparison.Ordinal)
                    || aname.StartsWith("Microsoft", StringComparison.Ordinal)
                    || aname.Equals("netstandard", StringComparison.Ordinal)
                    || aname.Equals("mscorlib", StringComparison.Ordinal)
                    || aname.StartsWith("Godot", StringComparison.Ordinal)
                    || aname.Equals("PurrNet.Cheetah.Godot.Api", StringComparison.Ordinal))
                    continue;

                Type[] types;
                try
                {
                    types = asm.GetTypes();
                }
                catch (ReflectionTypeLoadException ex)
                {
                    types = ex.Types;
                }
                catch
                {
                    continue;
                }
                if (types == null) continue;

                const BindingFlags sflags = BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly;
                for (int ti = 0; ti < types.Length; ti++)
                {
                    var t = types[ti];
                    if (t == null || t.IsGenericTypeDefinition) continue;
                    var fields = t.GetFields(sflags);
                    var props = t.GetProperties(sflags);
                    StaticClassInfo sinfo = null;
                    for (int fi = 0; fi < fields.Length; fi++)
                    {
                        var f = fields[fi];
                        if (f.IsInitOnly || f.IsLiteral) continue;
                        if (f.Name.Length > 0 && f.Name[0] == '<') continue;
                        if (sinfo == null) sinfo = new StaticClassInfo();
                        sinfo.Fields[f.Name] = f;
                    }
                    for (int pi = 0; pi < props.Length; pi++)
                    {
                        var p = props[pi];
                        if (!p.CanWrite || p.GetIndexParameters().Length != 0) continue;
                        if (sinfo == null) sinfo = new StaticClassInfo();
                        sinfo.Props[p.Name] = p;
                    }
                    if (sinfo == null) continue;
                    string shortKey = t.Name + "Statics";
                    if (!map.ContainsKey(shortKey))
                        map[shortKey] = sinfo;
                    if (!string.IsNullOrEmpty(t.FullName))
                    {
                        string fullKey = t.FullName.Replace('+', '.') + "Statics";
                        map[fullKey] = sinfo;
                    }
                }
            }
            StaticsCache = map;
            return map;
        }

        internal static void SyncStatics(Godot.Collections.Dictionary singletons)
        {
            if (singletons == null || singletons.Count == 0) return;
            var cache = EnsureStaticsCache();
            foreach (var kv in singletons)
            {
                string tname = kv.Key.AsString();
                if (string.IsNullOrEmpty(tname)) continue;
                if (!cache.TryGetValue(tname, out var sinfo))
                {
                    int dot = tname.LastIndexOf('.');
                    if (dot < 0 || !cache.TryGetValue(tname.Substring(dot + 1), out sinfo))
                        continue;
                }
                if (!(kv.Value.Obj is Godot.Collections.Dictionary fields)) continue;
                foreach (var fkv in fields)
                {
                    string fname = fkv.Key.AsString();
                    if (string.IsNullOrEmpty(fname)) continue;
                    if (sinfo.Fields.TryGetValue(fname, out var fi))
                    {
                        if (typeof(Resource).IsAssignableFrom(fi.FieldType)) continue;
                        object converted = FromVariant(fkv.Value, fi.FieldType);
                        if (converted == null ? !fi.FieldType.IsValueType : fi.FieldType.IsInstanceOfType(converted))
                            fi.SetValue(null, converted);
                    }
                    else if (sinfo.Props.TryGetValue(fname, out var pi))
                    {
                        if (typeof(Resource).IsAssignableFrom(pi.PropertyType)) continue;
                        object converted = FromVariant(fkv.Value, pi.PropertyType);
                        if (converted == null ? !pi.PropertyType.IsValueType : pi.PropertyType.IsInstanceOfType(converted))
                            pi.SetValue(null, converted);
                    }
                }
            }
        }

        static object FromVariant(Variant v, Type target)
        {
            if (target == typeof(byte)) return unchecked((byte)v.AsInt32());
            if (target == typeof(sbyte)) return unchecked((sbyte)v.AsInt32());
            if (target == typeof(short)) return unchecked((short)v.AsInt32());
            if (target == typeof(ushort)) return unchecked((ushort)v.AsInt32());
            if (target == typeof(int)) return v.AsInt32();
            if (target == typeof(uint)) return unchecked((uint)v.AsInt64());
            if (target == typeof(long)) return v.AsInt64();
            if (target == typeof(ulong)) return unchecked((ulong)v.AsInt64());
            if (target == typeof(float)) return v.AsSingle();
            if (target == typeof(double)) return v.Obj is double dv ? dv : (double)v.AsSingle();
            if (target == typeof(bool)) return v.AsBool();
            if (target == typeof(string)) return v.AsString();
            if (target == typeof(Vector2)) return v.AsVector2();
            if (target == typeof(Vector3)) return v.AsVector3();
            if (target == typeof(Vector4)) return v.As<Vector4>();
            if (target == typeof(Vector2I)) return v.As<Vector2I>();
            if (target == typeof(Vector3I)) return v.As<Vector3I>();
            if (target == typeof(Quaternion)) return v.As<Quaternion>();
            if (target == typeof(Color)) return v.As<Color>();
            if (target == typeof(PlayerID)) return new PlayerID(unchecked((ulong)v.AsInt64()));
            if (target == typeof(Entity))
            {
                if (v.Obj is Entity ent) return ent;
                if (v.Obj is ISimulatedNode sn) return sn.Entity;
                if (v.AsGodotObject() is ISimulatedNode sn2) return sn2.Entity;
                if (v.Obj is Godot.Collections.Dictionary ed)
                {
                    long birth = ed.TryGetValue("birth", out var bv) ? bv.AsInt64() : 0L;
                    long lineage = ed.TryGetValue("lineage", out var lv) ? lv.AsInt64() : 0L;
                    return new Entity(unchecked((ulong)birth), unchecked((ulong)lineage));
                }
                return default(Entity);
            }
            if (target == typeof(LocalEntity))
            {
                if (v.Obj is LocalEntity lent) return lent;
                if (v.Obj is Godot.Collections.Dictionary ed)
                {
                    long birth = ed.TryGetValue("birth", out var bv) ? bv.AsInt64() : 0L;
                    long lineage = ed.TryGetValue("lineage", out var lv) ? lv.AsInt64() : 0L;
                    return new LocalEntity(unchecked((ulong)birth), unchecked((ulong)lineage));
                }
                return default(LocalEntity);
            }
            if (target.IsEnum) return Enum.ToObject(target, v.AsInt32());
            if (target.IsArray && v.Obj is Godot.Collections.Array srcArr)
            {
                var elemType = target.GetElementType();
                var arr = Array.CreateInstance(elemType, srcArr.Count);
                for (int i = 0; i < srcArr.Count; i++)
                    arr.SetValue(FromVariant(srcArr[i], elemType), i);
                return arr;
            }
            if (target.IsGenericType)
            {
                var gen = target.GetGenericTypeDefinition();
                if (gen == typeof(List<>) && v.Obj is Godot.Collections.Array srcList)
                {
                    var elemType = target.GetGenericArguments()[0];
                    var list = (System.Collections.IList)Activator.CreateInstance(target);
                    for (int i = 0; i < srcList.Count; i++)
                        list.Add(FromVariant(srcList[i], elemType));
                    return list;
                }
                if (gen == typeof(HashSet<>) && v.Obj is Godot.Collections.Array srcSet)
                {
                    var elemType = target.GetGenericArguments()[0];
                    var set = Activator.CreateInstance(target);
                    var add = target.GetMethod("Add");
                    for (int i = 0; i < srcSet.Count; i++)
                        add?.Invoke(set, new[] { FromVariant(srcSet[i], elemType) });
                    return set;
                }
                if (gen == typeof(Dictionary<,>) && v.Obj is Godot.Collections.Dictionary srcDict)
                {
                    var args = target.GetGenericArguments();
                    var dict = (System.Collections.IDictionary)Activator.CreateInstance(target);
                    foreach (var kv in srcDict)
                        dict[FromVariant(kv.Key, args[0])] = FromVariant(kv.Value, args[1]);
                    return dict;
                }
            }
            if (typeof(GodotObject).IsAssignableFrom(target))
            {
                var o = v.AsGodotObject();
                return o != null && target.IsInstanceOfType(o) ? o : null;
            }
            if (target.IsValueType && !target.IsPrimitive && !target.IsEnum)
            {
                if (v.Obj != null && target.IsInstanceOfType(v.Obj)) return v.Obj;
                if (v.Obj is Godot.Collections.Dictionary srcStruct)
                    return HydrateStruct(target, srcStruct);
                return Activator.CreateInstance(target);
            }
            return v.Obj;
        }

        static Variant ToVariant(object v)
        {
            if (v is byte by) return (int)by;
            if (v is sbyte sby) return (int)sby;
            if (v is short sh) return (int)sh;
            if (v is ushort ush) return (int)ush;
            if (v is int i) return i;
            if (v is uint ui) return (long)ui;
            if (v is long l) return l;
            if (v is ulong ul) return unchecked((long)ul);
            if (v is float f) return f;
            if (v is double d) return d;
            if (v is bool b) return b;
            if (v is string s) return s;
            if (v is Vector2 v2) return v2;
            if (v is Vector3 v3) return v3;
            if (v is Quaternion q) return q;
            if (v is Color c) return c;
            if (v is Enum) return Convert.ToInt32(v);
            if (v is PlayerID p) return unchecked((long)p.Id);
            if (v is Entity e)
            {
                var ed = new Godot.Collections.Dictionary();
                ed["birth"] = unchecked((long)e.birth);
                ed["lineage"] = unchecked((long)e.lineage);
                return ed;
            }
            if (v is ISimulatedNode sn)
            {
                var ed = new Godot.Collections.Dictionary();
                ed["birth"] = unchecked((long)sn.Entity.birth);
                ed["lineage"] = unchecked((long)sn.Entity.lineage);
                return ed;
            }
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
            Runner()?.Call("want_event", typeof(T).FullName ?? typeof(T).Name);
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
            Runner()?.Call("want_event", typeof(T).FullName ?? typeof(T).Name);
        }

        internal static void UnsubscribeEntity<T>(Node node, Delegate handler, bool verified) where T : struct, IEvent
        {
            var key = (node, typeof(T), verified);
            if (EntitySubs.TryGetValue(key, out var list)) list.Remove(handler);
        }
    }
}
