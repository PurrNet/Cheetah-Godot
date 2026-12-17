# Animation

Most animation is only looks. Play it from `_process` or `Simulated.view`, with Godot's nodes and no change
([Views and local code](views.md)).

Use `PurrAnimator` when the match depends on the animation: a sword that hits at a certain frame, a hand bone that
holds a hitbox.

1. Under your simulated node, add an `AnimationPlayer`, an `AnimationTree` and a `PurrAnimator`, all as direct children.
   Add the `Skeleton3D` there too if the bones matter.
2. Build the states in the `AnimationTree`, as a state machine (`AnimationNodeStateMachine`) with 1D blend spaces if you
   need them. A state named `Any` holds the transitions that can start from every state.
3. Drive it from simulated code:

```gdscript
anim.set_float("speed", linear_velocity.length())
anim.set_trigger("attack")
var now := anim.get_current_state_info()
```

Transitions can use advance conditions, advance expressions and **Switch Mode: At End**.

A **Call Method** track that names one of your script's signals emits it in the match, so `Simulated.on(sword_hits,
_on_sword_hits)` runs at that frame on every machine. Godot's own playback is turned off for these nodes, and the bones
follow the match.
