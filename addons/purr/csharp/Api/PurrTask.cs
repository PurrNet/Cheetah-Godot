// PurrTask: what an `async` method of the game's returns, and what a [Worker] gives. In simulated code Purr runs the
// task, and what is here is only what the C# compiler needs to accept it. In plain C# (a [View] or an [On<T>, Local]
// that waits, any node's own code) it is run by what is here: until its first `await` as it is called, and on from
// there on Godot's main thread. A [Worker]'s call is routed to Workers.Start by an interceptor the generator writes
// (Generator.GodotWorkers.cs), which starts the game's native worker through the Purr autoload, and its task is done
// in the frame the result comes back in. notes/godot-csharp/workers.md.
//
// Everything of a task happens on Godot's main thread, so nothing here is locked.

using System;
using System.ComponentModel;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Runtime.ExceptionServices;
using Godot;

namespace PurrNet.Cheetah
{
    /// <summary>The order in which waiting worker calls get a free thread.</summary>
    public enum WorkerPriority
    {
        Normal = 0,
        Urgent = 1,
        Background = 2,
    }

    /// <summary>
    /// Marks a static method that does long work on a worker thread, such as building a chunk's mesh:
    /// <c>[Worker] static PurrTask&lt;ChunkMesh&gt; BuildMesh(ChunkInput input)</c>. Its call starts it, and
    /// <c>await BuildMesh(input)</c> in a <c>[View]</c> or an <c>[On&lt;T&gt;, Local]</c> method gives its result. It gets
    /// its own copy of what it is passed and has nothing else: no nodes, nothing of the match.
    /// </summary>
    [AttributeUsage(AttributeTargets.Method)]
    public sealed class WorkerAttribute : Attribute
    {
        /// <summary>The priority of its calls that say none.</summary>
        public WorkerPriority Priority { get; }
        public WorkerAttribute() { }
        /// <summary>Its calls start before, or after, other waiting calls, unless one says its own with <c>.With(...)</c>.</summary>
        public WorkerAttribute(WorkerPriority priority) => Priority = priority;
    }

    /// <summary>What an <c>async</c> method returns when it gives no value.</summary>
    [AsyncMethodBuilder(typeof(PurrTaskBuilder))]
    public readonly struct PurrTask
    {
        internal readonly TaskState state;
        internal PurrTask(TaskState state) => this.state = state;

        [EditorBrowsable(EditorBrowsableState.Never)]
        public PurrTaskAwaiter GetAwaiter() => new PurrTaskAwaiter(state);

        /// <summary>Stops it: the method doesn't go on after the <c>await</c> it waits at, and what awaits it never goes on.</summary>
        public void Cancel() => state?.Abandon();
    }

    /// <summary>What an <c>async</c> method returns when it gives a value, and what a <c>[Worker]</c> method returns.</summary>
    [AsyncMethodBuilder(typeof(PurrTaskBuilder<>))]
    public readonly struct PurrTask<T>
    {
        internal readonly TaskState<T> state; // None: done, with `value`
        internal readonly T value;
        internal PurrTask(TaskState<T> state)
        {
            this.state = state;
            value = default;
        }
        PurrTask(T value)
        {
            state = null;
            this.value = value;
        }

        /// <summary>A task that is done, with its value: what a <c>[Worker]</c> method's <c>return mesh;</c> gives.</summary>
        public static implicit operator PurrTask<T>(T value) => new PurrTask<T>(value);

        [EditorBrowsable(EditorBrowsableState.Never)]
        public PurrTaskAwaiter<T> GetAwaiter() => new PurrTaskAwaiter<T>(state, value);

        /// <summary>
        /// Gives a worker's call another priority than its <c>[Worker(...)]</c> says: <c>BuildMesh(input).With(WorkerPriority.Urgent)</c>.
        /// One that waits for a thread joins the end of that priority's queue.
        /// </summary>
        public PurrTask<T> With(WorkerPriority priority)
        {
            if (state != null && state.work != 0 && !state.done && !state.gone)
                PurrGodotBridge.WorkPriority(state.work, (int)priority);
            return this;
        }

        /// <summary>
        /// Stops it. A worker that waits for a thread never starts, and one that runs stops at its next safe point; what
        /// awaits the task never goes on.
        /// </summary>
        public void Cancel() => state?.Abandon();
    }

    // Where a task is: none in a `default` one, which is done.
    internal class TaskState
    {
        internal bool done;
        internal bool gone;   // Cancelled, or what it waited for was: it is never done
        internal ExceptionDispatchInfo error;
        internal Action next; // What awaits it
        internal Action run;  // What goes on with the async method whose task it is
        internal long work;   // A worker's task: the runner's number of its work
        // A [View]'s that waits: the node it was run for and the entity that node showed then (PurrGodotBridge). A static
        // view has no `this`, so this is what says its node is gone.
        internal GodotObject owner;
        internal Entity began;

        internal bool Waits => !done && !gone;

        // Whether the node it was run for is still there and still shows the entity it began for
        internal bool Owned => owner == null || GodotObject.IsInstanceValid(owner) && (!(owner is ISimulatedNode node) || node.Entity == began);

        internal void Finish()
        {
            if (gone)
                return;
            done = true;
            var waiting = next;
            next = null;
            waiting?.Invoke();
        }

        // An async method threw. With nothing awaiting it nobody would hear of it, so Godot's Debugger says it.
        internal void Fail(Exception exception)
        {
            if (gone)
                return;
            error = ExceptionDispatchInfo.Capture(exception);
            if (next == null)
                GD.PushError(exception.ToString());
            Finish();
        }

        // It will never be done. Its worker is ended; the methods that await it are abandoned with it, so a [View]
        // that waited in one is run again; and what its own method waits for is abandoned too where nothing else
        // awaits that, so a freed node's queued work never starts.
        internal void Abandon()
        {
            if (done || gone)
                return;
            gone = true;
            if (work != 0)
                PurrGodotBridge.WorkEnd(work);
            if (run?.Target is AsyncMethod own && own.awaits is TaskState inner)
            {
                own.awaits = null;
                inner.next -= run;
                if (inner.next == null)
                    inner.Abandon();
            }
            var waiting = next;
            next = null;
            if (waiting == null)
                return;
            foreach (var one in waiting.GetInvocationList())
                (one.Target as AsyncMethod)?.state.Abandon();
        }
    }

    internal sealed class TaskState<T> : TaskState
    {
        internal T value;
    }

    [EditorBrowsable(EditorBrowsableState.Never)]
    public readonly struct PurrTaskAwaiter : INotifyCompletion
    {
        readonly TaskState state;
        internal PurrTaskAwaiter(TaskState state) => this.state = state;
        public bool IsCompleted => state == null || state.done;
        public void GetResult() => state?.error?.Throw();
        public void OnCompleted(Action continuation) => Tasks.After(state, continuation);
    }

    [EditorBrowsable(EditorBrowsableState.Never)]
    public readonly struct PurrTaskAwaiter<T> : INotifyCompletion
    {
        readonly TaskState<T> state;
        readonly T value;
        internal PurrTaskAwaiter(TaskState<T> state, T value)
        {
            this.state = state;
            this.value = value;
        }
        public bool IsCompleted => state == null || state.done;
        public T GetResult()
        {
            if (state == null)
                return value;
            state.error?.Throw();
            return state.value;
        }
        public void OnCompleted(Action continuation) => Tasks.After(state, continuation);
    }

    // What the C# compiler writes an `async PurrTask` method with. A call that returns before it waits for anything
    // (a [View] with nothing to do this frame) makes no task: its `default` one is done.
    [EditorBrowsable(EditorBrowsableState.Never)]
    public struct PurrTaskBuilder
    {
        TaskState state;
        public static PurrTaskBuilder Create() => default;
        public PurrTask Task => new PurrTask(state);
        public void Start<TStateMachine>(ref TStateMachine stateMachine) where TStateMachine : IAsyncStateMachine => stateMachine.MoveNext();
        public void SetStateMachine(IAsyncStateMachine stateMachine) { }
        public void SetResult() => state?.Finish();
        public void SetException(Exception exception) => (state ??= new TaskState()).Fail(exception);
        public void AwaitOnCompleted<TAwaiter, TStateMachine>(ref TAwaiter awaiter, ref TStateMachine stateMachine)
            where TAwaiter : INotifyCompletion where TStateMachine : IAsyncStateMachine => awaiter.OnCompleted(AsyncMethod<TStateMachine>.Next(state ??= new TaskState(), ref stateMachine));
        public void AwaitUnsafeOnCompleted<TAwaiter, TStateMachine>(ref TAwaiter awaiter, ref TStateMachine stateMachine)
            where TAwaiter : ICriticalNotifyCompletion where TStateMachine : IAsyncStateMachine => awaiter.UnsafeOnCompleted(AsyncMethod<TStateMachine>.Next(state ??= new TaskState(), ref stateMachine));
    }

    [EditorBrowsable(EditorBrowsableState.Never)]
    public struct PurrTaskBuilder<T>
    {
        TaskState<T> state;
        T result; // Of a call that returned before it waited for anything
        public static PurrTaskBuilder<T> Create() => default;
        public PurrTask<T> Task => state != null ? new PurrTask<T>(state) : result;
        public void Start<TStateMachine>(ref TStateMachine stateMachine) where TStateMachine : IAsyncStateMachine => stateMachine.MoveNext();
        public void SetStateMachine(IAsyncStateMachine stateMachine) { }
        public void SetResult(T result)
        {
            if (state == null)
            {
                this.result = result;
                return;
            }
            state.value = result;
            state.Finish();
        }
        public void SetException(Exception exception) => (state ??= new TaskState<T>()).Fail(exception);
        public void AwaitOnCompleted<TAwaiter, TStateMachine>(ref TAwaiter awaiter, ref TStateMachine stateMachine)
            where TAwaiter : INotifyCompletion where TStateMachine : IAsyncStateMachine => awaiter.OnCompleted(AsyncMethod<TStateMachine>.Next(state ??= new TaskState<T>(), ref stateMachine));
        public void AwaitUnsafeOnCompleted<TAwaiter, TStateMachine>(ref TAwaiter awaiter, ref TStateMachine stateMachine)
            where TAwaiter : ICriticalNotifyCompletion where TStateMachine : IAsyncStateMachine => awaiter.UnsafeOnCompleted(AsyncMethod<TStateMachine>.Next(state ??= new TaskState<T>(), ref stateMachine));
    }

    // An async method that waits, and the task it is: what a task that is abandoned finds of the methods awaiting it
    internal abstract class AsyncMethod
    {
        internal TaskState state;
        internal TaskState awaits; // The task it waits for now, where that is one of these
    }

    // ...with its locals, kept between one `await` and the next, and the node it is of. A method that began on a node
    // doesn't go on once the node is freed or, a simulated one, shows another entity or none: its task is abandoned,
    // and so is what awaits it.
    internal sealed class AsyncMethod<TStateMachine> : AsyncMethod where TStateMachine : IAsyncStateMachine
    {
        // `this` of the method, as the C# compiler keeps it: none for a static one
        static readonly FieldInfo Of = typeof(TStateMachine).GetField("<>4__this", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);

        TStateMachine stateMachine;
        GodotObject of;
        ISimulatedNode node;
        Entity entity;

        internal static Action Next(TaskState state, ref TStateMachine stateMachine)
        {
            if (state.run != null)
                return state.run;
            var kept = new AsyncMethod<TStateMachine> { state = state, of = Of?.GetValue(stateMachine) as GodotObject };
            kept.node = kept.of as ISimulatedNode;
            if (kept.node != null)
                kept.entity = kept.node.Entity;
            state.run = kept.GoOn; // (before the copy below, though its builder holds `state` itself)
            kept.stateMachine = stateMachine;
            return state.run;
        }

        void GoOn()
        {
            awaits = null;
            if (state.gone)
                return;
            if (of != null && (!GodotObject.IsInstanceValid(of) || node != null && node.Entity != entity) || !state.Owned)
            {
                state.Abandon();
                return;
            }
            stateMachine.MoveNext();
        }
    }

    internal static class Tasks
    {
        internal static void After(TaskState state, Action continuation)
        {
            if (state == null || state.done)
                continuation();
            else if (state.gone)
                (continuation.Target as AsyncMethod)?.state.Abandon(); // What it waits for will never come
            else
            {
                if (continuation.Target is AsyncMethod waiting)
                    waiting.awaits = state;
                state.next += continuation;
            }
        }
    }

    /// <summary>What a <c>[Worker]</c> method's call is routed to (the game's build writes that): not for a game's own code.</summary>
    [EditorBrowsable(EditorBrowsableState.Never)]
    public static class Workers
    {
        /// <summary>
        /// Starts the running game's worker <paramref name="worker"/> with <paramref name="values"/>, one for each of its
        /// parameters. False where no game runs that has it, or one can't be given: the caller runs the method's own C#.
        /// </summary>
        public static bool Start<T>(string worker, string method, int priority, object[] values, out PurrTask<T> task) =>
            PurrGodotBridge.WorkStart(worker, method, priority, values, out task);
    }
}
