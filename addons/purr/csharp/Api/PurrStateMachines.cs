// State machines in Godot C# simulated code: lowers to packages/statemachines.
// The state is an enum field of the script, set to change state; the machine names each state's methods and runs
// them from a [Simulate] method:
//   public enum State { Patrol, Chase }
//   public State state;
//   static readonly StateMachine<Guard, State> Machine = StateMachine<Guard, State>.Of(g => g.state)
//       .State(State.Patrol, simulate: g => g.Patrol())
//       .State(State.Chase, enter: g => g.Shout(), simulate: g => g.Chase(), exit: g => g.Calm());
//   [Simulate] void Think() => Machine.Run(this);
// A state set is entered at the next Run: the old state's exit, the new one's enter, then its simulate.
// See addons/purr/csharp/docs/state-machines.md.

using System;

namespace PurrNet.Cheetah
{
    public sealed class StateMachine<T, TState> where TState : struct, Enum
    {
        StateMachine() { }

        // The field that holds the state: `g => g.state`
        public static StateMachine<T, TState> Of(Func<T, TState> state) => new StateMachine<T, TState>();

        // A state's methods, each a call of a method of T with no parameters: `g => g.Chase()`
        public StateMachine<T, TState> State(TState state, Action<T> enter = null, Action<T> simulate = null, Action<T> exit = null) => this;

        // Enters the state set since the last run (its exit, then the new one's enter), then runs its simulate
        public void Run(T agent) => throw new InvalidOperationException("StateMachine.Run only works in simulated code.");

        // Enters the state again at the next Run, though it hasn't changed: its exit, then its enter
        public void Restart(T agent) => throw new InvalidOperationException("StateMachine.Restart only works in simulated code.");

        // Ticks since the state was entered: 0 at the tick it was
        public int TicksIn(T agent) => throw new InvalidOperationException("StateMachine.TicksIn only works in simulated code.");
    }
}
