// Runtime bridge between Godot C# simulated scripts / UI and the shared /root/Purr (PurrRunner) autoload.
using System;
using System.Collections.Generic;
using System.Reflection;
using System.Runtime.CompilerServices;
using Godot;

namespace PurrNet.Cheetah
{
    /// <summary>What the runner asks of the game's C# that is no node's. Called by the addon's own script of the
    /// game's assembly (csharp/PurrCSharpGlobals.cs), which the runner loads by its path; nothing a game calls.</summary>
    [System.ComponentModel.EditorBrowsable(System.ComponentModel.EditorBrowsableState.Never)]
    public static class PurrGlobals
    {
        public static void DispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGodotBridge.DispatchGlobalEvent(eventName, fields, predicted, verified);

        public static void SyncStatics(Godot.Collections.Dictionary singletons) => PurrGodotBridge.SyncStatics(singletons);
    }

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

        internal static float TimeSinceLevelLoad()
        {
            var runner = Runner();
            return runner != null ? runner.Call("match_clock_value", "time_since_level_load").AsSingle() : 0f;
        }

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

        // Why there's no runner, and what to do: GDScript's Simulated says it for both languages (the plugin off, or no
        // autoload in a project set up without the editor)
        static string NoRunner() => GD.Load<Script>("res://addons/purr/runtime/simulated.gd").Call("_no_runner").AsString();

        internal static bool SessionRequest(int kind, string text = "", int number = 0)
        {
            var runner = Runner();
            if (runner == null)
            {
                GD.PushError("Purr: Session can't reach a match, as " + NoRunner());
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
                GD.PushError("Purr: Session.Disconnected isn't there, as " + NoRunner());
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
                GD.PushError($"Purr: can't send command `{command}`, as " + NoRunner());
                return;
            }
            var arr = new Godot.Collections.Array();
            if (values != null)
            {
                foreach (var v in values)
                    arr.Add(ToVariant(v ?? ""));
            }
            long birth = entity.HasValue ? unchecked((long)entity.Value.birth) : 0L;
            long lineage = entity.HasValue ? unchecked((long)entity.Value.lineage) : 0L;
            runner.Call("command_raw", command, birth, lineage, arr);
        }

        // ---- Workers (PurrTask.cs): started through the runner, and done by what it calls back ----

        static readonly HashSet<string> WorkersSaid = new HashSet<string>(StringComparer.Ordinal); // Each said once

        // Starts the running game's worker `worker` (the name its code has there) for `method` (as the game's C# says
        // it, for what is said). False where no game runs, which is no fault, and where the game hasn't the worker or
        // didn't take a value, which is said: the caller runs the method's own C#.
        internal static bool WorkStart<T>(string worker, string method, int priority, object[] values, out PurrTask<T> task)
        {
            task = default;
            var runner = Runner();
            var game = runner?.Get("simulation").AsGodotObject();
            if (game == null || !game.Call("is_running").AsBool())
                return false;
            if (!runner.Call("has_worker", worker).AsBool())
            {
                if (WorkersSaid.Add(worker))
                    GD.PushWarning($"Purr: {method} is a [Worker], and the running game hasn't it, so its work runs on Godot's main thread. Build the game again.");
                return false;
            }
            var given = new Godot.Collections.Array();
            if (values != null)
            {
                foreach (var v in values)
                    given.Add(ToVariant(v));
            }
            var state = new TaskState<T>();
            long work = runner.Call("work_start", worker, priority, given,
                Callable.From<long, Variant>((became, value) => WorkDone(state, method, became, value))).AsInt64();
            if (work == 0)
            {
                if (WorkersSaid.Add(worker))
                    GD.PushWarning($"Purr: {method}'s work runs on Godot's main thread, since the game's worker didn't take what it was passed. The error before this says which value.");
                return false;
            }
            if (state.Waits)
                state.work = work;
            task = new PurrTask<T>(state);
            return true;
        }

        // What the runner says of a work once: 2 with what the worker returned, 3 for values it refused, 4 for work
        // the game dropped (it ended, or another build of it was loaded). The runner has ended the work by then.
        static void WorkDone<T>(TaskState<T> state, string method, long became, Variant value)
        {
            state.work = 0;
            if (became == 2)
            {
                try
                {
                    state.value = (T)FromVariant(value, typeof(T));
                    state.Finish();
                    return;
                }
                catch (Exception e) when (e is InvalidCastException || e is NullReferenceException || e is ArgumentException || e is FormatException)
                {
                    became = 3;
                }
            }
            if (became == 3)
                state.Fail(new InvalidOperationException($"{method}'s worker in the running game takes or returns other values than this code's. Build the game again."));
            else
                state.Abandon();
        }

        internal static void WorkEnd(long work) => Runner()?.Call("work_end", work);
        internal static void WorkPriority(long work, int priority) => Runner()?.Call("work_priority", work, priority);

        // Commands and workers share the schema's field names. Packed arrays cross whole, and an array
        // of game structs crosses as one Dictionary per element, just like a single struct argument.
        static Variant CompositeVariant(object v)
        {
            switch (v)
            {
                case byte[] a: return a;
                case int[] a: return a;
                case long[] a: return a;
                case float[] a: return a;
                case double[] a: return a;
                case Vector2[] a: return a;
                case Vector3[] a: return a;
                case Color[] a: return a;
                case List<byte> l: return l.ToArray();
                case List<int> l: return l.ToArray();
                case List<long> l: return l.ToArray();
                case List<float> l: return l.ToArray();
                case List<double> l: return l.ToArray();
                case List<Vector2> l: return l.ToArray();
                case List<Vector3> l: return l.ToArray();
                case List<Color> l: return l.ToArray();
                case System.Collections.IDictionary d:
                {
                    var map = new Godot.Collections.Dictionary();
                    foreach (System.Collections.DictionaryEntry e in d)
                        map[ToVariant(e.Key)] = ToVariant(e.Value);
                    return map;
                }
                case System.Collections.IEnumerable e:
                {
                    var list = new Godot.Collections.Array();
                    foreach (var one in e)
                        list.Add(ToVariant(one));
                    return list;
                }
            }
            var type = v.GetType();
            if (!type.IsValueType || type.IsPrimitive) return v.ToString();
            var fields = new Godot.Collections.Dictionary();
            var info = StructInfoFor(type);
            for (int i = 0; i < info.Fields.Length; i++)
                fields[info.Fields[i].Field.Name] = ToVariant(info.Fields[i].Field.GetValue(v));
            foreach (var prop in info.InputProperties)
                fields[prop.Name] = ToVariant(prop.GetValue(v));
            return fields;
        }

        internal static Found<T> FindAll<T>()
        {
            var list = new List<T>();
            var tree = Engine.GetMainLoop() as SceneTree;
            var root = tree?.CurrentScene;
            if (root != null)
            {
                Collect(root, list);
                // A node kept across scene changes (Reparent(GetTree().Root)) is the match's beside the current scene
                var top = tree.Root;
                for (int i = 0; i < top.GetChildCount(); i++)
                {
                    var n = top.GetChild(i);
                    if (n != root && n is ISimulatedNode)
                        Collect(n, list);
                }
            }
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
            // One that waits (`async PurrTask`) isn't called again until it is done: for each node where it runs for
            // each, and once where it takes nothing
            readonly bool waits;
            readonly ConditionalWeakTable<Node, TaskState> began;
            TaskState once;

            public StaticView(MethodInfo method)
            {
                this.method = method;
                types = Array.ConvertAll(method.GetParameters(), p =>
                    p.ParameterType.IsByRef ? p.ParameterType.GetElementType() : p.ParameterType);
                args = new object[types.Length];
                waits = method.ReturnType == typeof(PurrTask);
                if (waits) began = new ConditionalWeakTable<Node, TaskState>();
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
                // A component on a plain node's entity (Carrier): the others are beside it
                if (root is SimulatedComponent && Carrier(root) is Node up) root = up;
                for (int i = 0, count = root.GetChildCount(); i < count; i++)
                {
                    var child = root.GetChild(i);
                    if (child is SimulatedComponent && type.IsInstanceOfType(child)) return child;
                }
                return null;
            }

            // Whether the node is one the view runs for, with what it takes of it in `args`
            bool Meets(Node node)
            {
                var script = (ISimulatedNode)node;
                if (owned.HasValue && owned.Value != script.IsOwner) return false;
                foreach (var t in with) if (Find(t, node) == null) return false;
                foreach (var t in without) if (Find(t, node) != null) return false;
                for (int i = 0; i < types.Length; i++)
                {
                    args[i] = types[i] == typeof(Entity) ? (object)script.Entity : Find(types[i], node);
                    if (args[i] == null) return false;
                }
                return true;
            }

            public void Invoke(Node node, bool first)
            {
                bool each = types.Length != 0 || with.Count != 0;
                if (!each && !first) return;
                try
                {
                    bool meets = Meets(node);
                    if (waits)
                    {
                        TaskState waiting = once;
                        if (each) began.TryGetValue(node, out waiting);
                        if (waiting != null && waiting.Waits)
                        {
                            if (!each || meets && waiting.Owned) return;
                            waiting.Abandon(); // A node it no longer meets, or one that shows another entity now
                        }
                    }
                    if (!meets) return;
                    var returned = method.Invoke(null, args);
                    if (!waits) return;
                    var task = Began(returned, each ? node : null);
                    if (!each) once = task;
                    else if (task != null) began.AddOrUpdate(node, task);
                    else began.Remove(node);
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
            public bool Waits; // One of Views is `async PurrTask`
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
                {
                    info.Views.Add(m);
                    info.Waits |= m.ReturnType == typeof(PurrTask);
                }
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
            if (!info.Waits)
            {
                for (int i = 0; i < info.Views.Count; i++)
                    info.Views[i].Invoke(node, null);
            }
            else
            {
                if (!NodeWaits.TryGetValue(node, out var waits))
                    NodeWaits.Add(node, waits = new TaskState[info.Views.Count]);
                for (int i = 0; i < info.Views.Count; i++)
                {
                    if (Waiting(waits[i]))
                        continue;
                    waits[i] = Began(info.Views[i].Invoke(node, null), node);
                }
            }
            // A SimulatedComponent child is on its parent's entity: a simulated parent's dispatch runs the static views,
            // finding the child beside it (StaticView.Find), and on a plain node's entity the first child runs them, so
            // they run once for the entity
            if (node is SimulatedComponent && !(Carrier(node) is Node up && FirstComponent(up) == node)) return;
            foreach (var view in info.StaticViews) view.Invoke(node, first);
        }

        // The tasks of a node's [View]s that wait, in the order of its class's views: a view that waits isn't called
        // again until it is done
        static readonly ConditionalWeakTable<Node, TaskState[]> NodeWaits = new ConditionalWeakTable<Node, TaskState[]>();

        // Whether a view's task still waits for the node it was run for. One whose node shows another entity now is
        // abandoned, which ends its worker, and the view is run again.
        static bool Waiting(TaskState state)
        {
            if (state == null || !state.Waits) return false;
            if (state.Owned) return true;
            state.Abandon();
            return false;
        }

        // The task a view returned, where it waits, kept with the node it ran for and the entity that node shows
        static TaskState Began(object returned, Node node)
        {
            if (!(returned is PurrTask task) || task.state == null || !task.state.Waits) return null;
            task.state.owner = node;
            task.state.began = node is ISimulatedNode shown ? shown.Entity : default;
            return task.state;
        }

        // The plain node (no simulated script) whose entity a SimulatedComponent child is on, as the scene's bake makes
        // one for the components under it; null under a simulated node
        static Node Carrier(Node component) =>
            component.GetParent() is Node up && !(up is ISimulatedNode) ? up : null;

        static Node FirstComponent(Node parent)
        {
            for (int i = 0, count = parent.GetChildCount(); i < count; i++)
                if (parent.GetChild(i) is SimulatedComponent child) return child;
            return null;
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
            // A static [ViewCall]'s made event, which names no entity (purr_runner.gd, _raise_step): its number and
            // the values the call sent, as the runner converted them
            if (eventName.StartsWith("PurrShown_", StringComparison.Ordinal) || eventName.StartsWith("PurrShownVerified_", StringComparison.Ordinal))
            {
                if (fields != null && fields.TryGetValue("line", out var line) && fields.TryGetValue("args", out var args))
                    DispatchViewCall(Convert.ToInt32(line.Obj), args.Obj as Godot.Collections.Array);
                return;
            }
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

        // Whether the node's class has the line and played it: the runner says a line nothing played (purr_runner.gd)
        internal static bool DispatchShownOnce(Node node, int line, Godot.Collections.Array args)
        {
            if (!(node is IShownOnce shown)) return false;
            var arr = new object[args?.Count ?? 0];
            for (int i = 0; i < arr.Length; i++)
                arr[i] = args[i].Obj;
            var values = new ShownValues(arr);
            return shown.PurrPlay(line, ref values);
        }

        // ---- Static [ViewCall]s ----

        // What plays a class's static [ViewCall]s: the `Purr__Called` the generator writes in a part of the class
        // (Generator.Shown.cs), false for a number the class hasn't
        delegate bool ViewCalls(int line, ref ShownValues values);

        // Every such class of the game's assemblies, found once, and each number by the class that played it
        static List<ViewCalls> viewCallClasses;
        static readonly Dictionary<int, ViewCalls> viewCallOf = new Dictionary<int, ViewCalls>();
        // The numbers no class plays, each said once
        static readonly HashSet<int> viewCallsUnplayed = new HashSet<int>();

        static List<ViewCalls> ViewCallClasses()
        {
            if (viewCallClasses != null) return viewCallClasses;
            var found = new List<ViewCalls>();
            var api = typeof(PurrGodotBridge).Assembly;
            string apiName = api.GetName().Name;
            foreach (var assembly in AppDomain.CurrentDomain.GetAssemblies())
            {
                // The game's code: the assembly this is compiled into, and those built against it
                if (assembly != api && !Array.Exists(assembly.GetReferencedAssemblies(), r => r.Name == apiName)) continue;
                Type[] types;
                try { types = assembly.GetTypes(); }
                catch (ReflectionTypeLoadException e) { types = e.Types; }
                foreach (var type in types)
                {
                    if (type == null || type.ContainsGenericParameters) continue;
                    var plays = type.GetMethod("Purr__Called", BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly,
                        null, new[] { typeof(int), typeof(ShownValues).MakeByRefType() }, null);
                    if (plays != null && plays.ReturnType == typeof(bool))
                        found.Add((ViewCalls)Delegate.CreateDelegate(typeof(ViewCalls), plays));
                }
            }
            return viewCallClasses = found;
        }

        internal static void DispatchViewCall(int line, Godot.Collections.Array args)
        {
            var arr = new object[args?.Count ?? 0];
            for (int i = 0; i < arr.Length; i++)
                arr[i] = args[i].Obj;
            var values = new ShownValues(arr);
            if (viewCallOf.TryGetValue(line, out var known))
            {
                known(line, ref values);
                return;
            }
            foreach (var plays in ViewCallClasses())
            {
                if (!plays(line, ref values)) continue;
                viewCallOf[line] = plays;
                return;
            }
            // The game was built from other scripts than the assembly Godot loaded
            if (viewCallsUnplayed.Add(line))
                GD.PushError($"Purr: the game sent the static [ViewCall] number {line}, which no class of the C# Godot loaded has. The C# scripts changed since the game or the C# solution was built. Build the solution (Build, at the editor's top right, or `dotnet build`), then run again.");
        }

        static object HydrateEvent(Type eventType, Godot.Collections.Dictionary fields)
            => HydrateStruct(eventType, fields);

        sealed class StructInfo
        {
            public readonly (FieldInfo Field, string CamelName)[] Fields;
            public readonly (PropertyInfo Prop, string CamelName)[] Props;
            public readonly PropertyInfo[] InputProperties;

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
                var inputs = new List<PropertyInfo>();
                for (int i = 0; i < ps.Length; i++)
                {
                    var p = ps[i];
                    // The lowerer stores auto-properties, including get-only ones. Never invoke a computed getter to send a value.
                    if (p.CanRead && type.GetField("<" + p.Name + ">k__BackingField", flags) != null)
                        inputs.Add(p);
                    if (!p.CanWrite || p.GetIndexParameters().Length != 0) continue;
                    string camel = p.Name.Length > 0 ? char.ToLowerInvariant(p.Name[0]) + p.Name.Substring(1) : p.Name;
                    plist.Add((p, camel));
                }
                Props = plist.ToArray();
                InputProperties = inputs.ToArray();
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
            // A `T?`: nothing, the value, or as the game keeps one (a worker's result): its value and whether it's there
            var maybe = Nullable.GetUnderlyingType(target);
            if (maybe != null)
            {
                if (v.Obj == null) return null;
                if (v.Obj is Godot.Collections.Dictionary kept && kept.Count == 2 && kept.TryGetValue("ok", out var there) && kept.TryGetValue("value", out var held))
                    return there.AsBool() ? FromVariant(held, maybe) : null;
                return FromVariant(v, maybe);
            }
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
            if (v == null) return default;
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
            if (v is Vector4 v4) return v4;
            if (v is Vector2I v2i) return v2i;
            if (v is Vector3I v3i) return v3i;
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
            return CompositeVariant(v);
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
