// What the runner's GDScript asks of the game's C# that is no node's (runtime/purr_runner.gd, _csharp_globals): an
// event of the match no entity is named in, a static [ViewCall], and the statics the match keeps. Compiled into the
// game's own assembly, as a script of its project, so the runner can load it by its path; a game with no simulated
// C# node alive hears them all the same. notes/godot-csharp/addon-and-runner.md
using Godot;

namespace PurrNet.Cheetah
{
    public partial class PurrCSharpGlobals : RefCounted
    {
        public void _PurrDispatchGlobalEvent(string eventName, Godot.Collections.Dictionary fields, bool predicted, bool verified)
            => PurrGlobals.DispatchGlobalEvent(eventName, fields, predicted, verified);

        public void _PurrSyncStatics(Godot.Collections.Dictionary singletons)
            => PurrGlobals.SyncStatics(singletons);
    }
}
