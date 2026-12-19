// What the runner's GDScript asks of the game's C# that is no node's (runtime/purr_runner.gd, _csharp_globals): an
// event of the match no entity is named in, a static [ViewCall], and the statics the match keeps. Compiled into the
// game's own assembly, as a script of its project, so the runner can load it by its path; a game with no simulated
// C# node alive hears them all the same. notes/godot-csharp/addon-and-runner.md
using Godot;
using System.Reflection;

namespace PurrNet.Cheetah
{
    public partial class PurrCSharpGlobals : RefCounted
    {
#if GODOT && DEBUG
        LocalCommands console;
        public string[] _PurrLocalCommands() => (console ??= new LocalCommands()).Signatures.ToArray();
        public string _PurrInvokeLocal(string request) => console.Invoke(request);
#endif

        // Scene inspection never enters the tree. A readonly HUD field can own a control
        // that Godot doesn't list as a script property. Read fields without invoking getters.
        private Godot.Collections.Array<Node> _PurrBuildControls(Node node)
        {
            var controls = new Godot.Collections.Array<Node>();
            const BindingFlags flags = BindingFlags.Instance | BindingFlags.DeclaredOnly |
                                       BindingFlags.Public | BindingFlags.NonPublic;
            for (var type = node.GetType(); type != null && type.Assembly == typeof(PurrCSharpGlobals).Assembly;
                 type = type.BaseType)
                foreach (var field in type.GetFields(flags))
                    if (typeof(Control).IsAssignableFrom(field.FieldType) &&
                        field.GetValue(node) is Control control && GodotObject.IsInstanceValid(control))
                        controls.Add(control);
            return controls;
        }

        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGlobals.DispatchGlobalEvent(eventName, fields, predicted, verified);

        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGlobals.SyncStatics(singletons);
    }
}
