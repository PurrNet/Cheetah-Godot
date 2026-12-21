<!-- Written by the framework's docs tool from its shared page animator.md: edit that page and write it again, not this file. -->

# Animation the match depends on

Most animation is only looks: play it from this machine's code with the engine's own animation, and nothing changes
(see [What only this machine shows](views.md)).

Use `PurrAnimator` when the match depends on the animation: a sword that hits at a certain frame, a hand bone that
holds a hitbox, a step that moves the character. `PurrAnimator` runs the state machine inside the match. It is rolled
back and replayed with the match, it follows the match's time scale, and the bones on screen follow the match's pose.

## Setting it up

1. Under your simulated node, add an `AnimationPlayer`, an `AnimationTree` and a `PurrAnimator`, all as direct
   children. Add the `Skeleton3D` there too if the bones matter. `PurrAnimator` is a node of the addon's, in the
   **Add Child Node** dialog.
2. Build the states in the `AnimationTree`, as a state machine (`AnimationNodeStateMachine`), with 1D blend spaces
   if you need them. A state named `Any` holds the transitions that can start from every state.
3. Transitions can use advance conditions, advance expressions and **Switch Mode: At End**.
4. In the `PurrAnimator`'s Inspector, **Blend Parameters** names the parameter each blend space reads
   (`{"Move": "Speed"}`: the `Move` state blends by `Speed`), and **Triggers** lists the parameters that reset once a
   transition uses them (those your code sets with a trigger call are added for you).

Godot's own playback is turned off for these nodes, and the bones follow the match.

## Driving it from simulated code

Set its parameters and read its state in the match, as you would with the engine's own animator:

```csharp
public struct SwingHit : IEvent { }

public partial class Automaton : SimulatedIdentity
{
    public float MoveSpeed;
    public bool SwingQueued;
    public bool Idle;
    public int SwingHits;

    [Command]
    public void Swing([Sender] PlayerID sender = default) => SwingQueued = true;

    [Simulate]
    void Drive(PurrAnimator anim)
    {
        anim.SetFloat("speed", MoveSpeed);
        if (SwingQueued)
        {
            anim.SetTrigger("swing");
            SwingQueued = false;
        }
        Idle = anim.GetCurrentAnimatorStateInfo(0).IsName("Idle");
    }

    // A Call Method key on the Swing animation that names SwingHit
    [On<SwingHit>]
    void OnSwingHit(SwingHit e)
    {
        SwingHits += 1;
    }
}
```

Take `PurrAnimator` as a parameter of a `[Simulate]` or `[On<T>]` method, or keep it in a field set with
`GetNode<PurrAnimator>("PurrAnimator")` when the node spawns. It has `SetFloat`, `SetBool`, `SetInteger`, `SetTrigger`,
`ResetTrigger`, `GetCurrentAnimatorStateInfo`, `GetNextAnimatorStateInfo`, `GetAnimatorTransitionInfo`,
`IsInTransition`, `Play`, `CrossFade` and layer weights.

## Clip events

A clip event runs a match event at a moment of an animation, on every machine, when the match's animation crosses it.
During forward playback the step includes its ending time. It includes its starting time only on entry.
On a looping clip, time zero and the clip's end are the same point. An event at either fires on entry at
zero and on each wrap. Put it at just one end to avoid sending it twice.

Playback carries rounding forward so a small error from adding one tick doesn't build up on each
loop. Events, poses and root motion use the same playback time. At 60 ticks per second, a marker
halfway through a one-second loop at normal speed fires on the 30th step, then every 60 steps.
Changing speed, blending or interrupting a state can change when a marker fires. For a beat that
must continue independently of the animation, schedule it by match tick.

A **Call Method** track key that names one of your `IEvent` structs sends it in the match, so its `[On<T>]` methods
run at that frame on every machine.

## Bones and time

- **Bones**: the bones of the model are placed from the match's pose every frame, so what a player sees is what the
  match's hitboxes saw, rollbacks included.
- **Time**: `PurrAnimator` advances by the match's scaled tick length, so pausing the match (a time scale of `0`)
  freezes animations and clip events on every machine (see [The match clock](time-scale.md)).
