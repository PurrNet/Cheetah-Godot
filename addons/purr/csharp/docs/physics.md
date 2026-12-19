<!-- Written by the framework's docs tool from its shared page physics.md: edit that page and write it again, not this file. -->

# Physics

The match has a 3D physics of its own (the Box3D package): bodies that fall, collide, slide and are held by joints,
the same on every machine, rolled back and replayed with the match, and checked every tick. You make its bodies and
colliders with your engine's own tools, and your simulated code pushes them, asks the world what is where, and hears
what touched what. 2D games have [2D physics](physics2d.md).

You make the bodies with Godot's nodes: extend a simulated body ([which one](scripts.md)), add `CollisionShape3D`
children, and set the Inspector as usual. Plain `StaticBody3D` nodes of your main scene are in the match by
themselves, and so are `RigidBody3D` and `AnimatableBody3D` nodes with no script. Godot's own physics never moves a
simulated body. The runner freezes rigid bodies and updates the nodes' transforms from the match.

**Reading physics from a HUD.** In plain code, including a view, the node's floor query and rigid body velocity
belong to Godot. A character can report false while standing on a platform and a moving ball can report zero speed.
Save the value in a simulated field and read that field from the HUD once the frame is shown.
In both 2D and 3D, the build flags plain reads of character contacts, character velocity and rigid body velocities
when it can identify the simulated body (PGD0115 in GDScript, PGC0010 in C#). Give HUD parameters the simulated
script's type. A dynamic lookup such as `get_node("Player").is_on_floor()` can still return Godot's local result
without a diagnostic.

- On a character, declare `var grounded := false` and set `grounded = is_on_floor()` immediately after
  `move_and_slide()` in the simulated tick. In C# use `public bool Grounded;` and `Grounded = IsOnFloor();`
  after `MoveAndSlide();`. The HUD reads `player.grounded` or `player.Grounded`.
- On a rigid body, declare `var shot_speed := 0.0` and set `shot_speed = linear_velocity.length()` in the
  simulated tick. In C# use `public float ShotSpeed;` and `ShotSpeed = LinearVelocity.Length();`. The HUD reads
  `ball.shot_speed` or `ball.ShotSpeed`. This samples speed at that line. A later impulse or collision can change it.

## Bodies and colliders

A body is **dynamic** (gravity and pushes move it), **kinematic** (only your code moves it, and it pushes what is in
its way) or **static** (scenery: never moves). Its colliders (boxes, spheres, capsules, convex hulls, and for scenery
triangle meshes and height maps) give it its shape and, from their volume, how it turns. A collider can be a
**trigger**: bodies pass through it and it hears what comes in and goes out. Simulated code pushes a body by an
impulse, a force or a torque, or sets its speed.

```csharp
public partial class Crate : SimulatedRigidBody3D
{
    public bool WantsToJump;

    [Simulate]
    void Jump()
    {
        if (WantsToJump)
            ApplyCentralImpulse(Vector3.Up * 5f);
    }
}
```

A body's speed and place are the match's like any field: a snapshot, a rollback and a player who joins later have them.
Move a body by its own members (its place, its speed, a push), not by the object's transform, which the physics writes
from the body after each step.

In simulated C# code, `Position` and `GlobalPosition` on a physics body both read and write world coordinates.
For a child body at local X = 2 under a parent translated by 10 along X, both read 12. Use `GlobalPosition`
to make that explicit. On a node without a body, `Position` is parent-relative. Ordinary Godot view code
also uses parent-relative `Position` on a body.

### What the match takes of Godot's nodes

| In Godot | In the match |
|---|---|
| `RigidBody3D`, `AnimatableBody3D`, `StaticBody3D` (a simulated script or none) | A dynamic, kinematic or static body. One that moves is shown by its node |
| A `CharacterBody3D` that extends `SimulatedCharacterBody3D` | A character, moved by its own code (A character, below) |
| The body's mass, Gravity Scale, Linear and Angular Damp, locked axes | The same |
| `CollisionShape3D` children: `BoxShape3D`, `SphereShape3D`, `CapsuleShape3D` | A box, a sphere, a capsule |
| `ConvexPolygonShape3D`; `CylinderShape3D` | A convex hull; a cylinder as a hull of its two rims, 16 points each |
| `ConcavePolygonShape3D`, `HeightMapShape3D` on a `StaticBody3D` | A triangle mesh; a height field |
| A second shape of a kind | One more part of the body |
| The node's scale and the shape's | Baked into the shape: a box's size by each axis, a sphere's radius by the largest, a capsule's radius by x and z and its height by y |
| Collision Layer and Collision Mask | The same, met by Godot's rule: two meet where either one's mask has the other's layer (Layers, below) |
| Bodies and joints under the root of a scene your code instantiates | The same, placed where the code puts the root |

**Refused, each with what to do:** a shape of another class, `WorldBoundaryShape3D` or `SeparationRayShape3D`
(PGD0087: a wide flat box does a floor's work); a `ConcavePolygonShape3D` or `HeightMapShape3D` on a body that moves,
or a height map in a scene code instantiates (PGD0088: use a convex shape on what moves); more than 62 different
collision layers and masks among the game's bodies, an `Area3D`'s counted apart (PGD0084). A game has 2D physics or 3D,
not both (PGD0091 in GDScript, PGC0002 in C#).

A body's place is its body's: `Reparent` or `AddChild` that moves a physics body node, or puts a node under one, is
refused (PGC0007).

## Joints

A joint holds two bodies to each other, or a body to the world: a weld, a hinge, a slider, a ball joint, a spring, a
rope. Its anchors are where the scene has them as the game starts, and its angles count from there, and it says
whether the two bodies it joins touch each other. A joint can **break** past
a force or a torque: the step it breaks in holds, the next holds nothing, and the joined body hears it, on every
machine, in the tick it breaks.

```csharp
public partial class Chain : SimulatedRigidBody3D
{
    public bool Snapped;
    public float Held;

    [On<Events.JointBroke>]
    void OnJointBroke(Events.JointBroke e)
    {
        Snapped = true;
        Held = e.Force.Length();
    }
}
```

Add Godot's joints to your scene as usual. Node A and Node B are the two bodies (one left empty joins the other to the
world), and the joint's place and turn are its anchor, so its angle is 0 where the scene has the bodies. **Exclude
Nodes From Collision** off lets the two touch each other:

| Joint | In the match |
|---|---|
| `PinJoint3D` | A ball joint |
| `HingeJoint3D` | A hinge about the joint's z, as Godot's, with **Use Limit** (Lower and Upper) and its **Motor** |
| `SliderJoint3D` | A slider along the joint's x, within its linear limits; its angular limits (0 and 0) hold its turn |
| `ConeTwistJoint3D` | A ball joint swinging as far as its **Swing Span**, and twisting within its **Twist Span** where that's under 180 degrees |
| `Generic6DOFJoint3D` | By the axes it leaves free (an axis is held where its limit is on and Lower is at least Upper): none, a weld; one turning, a hinge; one moving, a slider; all three turning with nothing on them, a ball joint. The free axis's limit, spring (Stiffness, Damping, Equilibrium Point) and motor are read |

For a joint that breaks, or that welds two bodies, add a `PurrJoint3D` child to the joint and set its **Break Force**
(newtons), **Break Torque** (newton meters) or **Fixed** (the joint made fully rigid). Both joined bodies hear the
break, in GDScript by `Simulated.on(joint_broke, fn)` (`fn(other, force, torque)`, on a `SimulatedRigidBody3D` or
`SimulatedAnimatableBody3D`), in C# by `[On<Events.JointBroke>]` (`e.Joint`, `e.Other`, `e.Force`, `e.Torque`).

**Refused:** a joint of another class, a slider whose angular limits let it turn, a `Generic6DOFJoint3D` free on axes
that make none of a weld, hinge, slider and ball (one moving and one turning), or turning on all three with a limit,
spring or motor on one, and a spring between bodies none of which moves (PGD0075); a joint whose Node A or Node B isn't
a body of the scene the match has (PGD0076).

## Queries

Simulated code asks the match's physics what is where: a ray, a cast of a shape along a way, an overlap of a shape at
a place. A query answers from the world as the last physics step left it, the same on every machine. Ask in simulated
code: what a plain script asks is this machine's own.

```csharp
public partial class Stomper : SimulatedRigidBody3D
{
    public bool Grounded;

    [Simulate]
    void Look()
    {
        var space = GetWorld3D().DirectSpaceState;
        var query = PhysicsRayQueryParameters3D.Create(Position, Position + Vector3.Down * 1.1f);
        var hit = space.IntersectRay(query);
        Grounded = hit.Count > 0;
    }
}
```

A ray is Godot's: `PhysicsRayQueryParameters3D.create(from, to[, mask])` cast by the world's
`direct_space_state.intersect_ray`, in the function that casts it. Its hit reads `position`, `normal` and `collider` (as
a key, `hit["position"]`, or an attribute), and is empty where it met nothing. Set on the query `exclude = [self]` to
pass this body, `collide_with_areas = true` to meet areas, and `hit_from_inside = true` to meet what it starts in,
there, with a normal of zero. A concave shape's and a height map's faces are met from both sides, as Godot's
`hit_back_faces` default has it.

In C# the same is `GetWorld3D().DirectSpaceState`, `PhysicsRayQueryParameters3D.Create`, `IntersectRay` (a
dictionary: `hit.Count > 0` where it met something), and for a whole shape `IntersectShape` (what it overlaps: an array
whose items' `["collider"]` is the node) and, with a `Motion`, `CastMotion` (how far along it the shape goes, `[0]`).
Make the shape (`BoxShape3D`, `SphereShape3D` or `CapsuleShape3D`) and the `PhysicsShapeQueryParameters3D` in the
method, with a `Transform` of `GlobalTransform` or `new Transform3D(Basis.Identity, at)`. Each takes a
`CollisionMask`, and `Exclude = new Godot.Collections.Array<Rid> { GetRid() }` to pass this body.

```csharp
public partial class Sensor : SimulatedRigidBody3D
{
    public int Near;
    public float Drop;

    [Simulate]
    void Probe()
    {
        var space = GetWorld3D().DirectSpaceState;
        var around = new PhysicsShapeQueryParameters3D
        {
            Shape = new SphereShape3D { Radius = 2f },
            Transform = GlobalTransform,
            CollisionMask = 4,
            Exclude = new Godot.Collections.Array<Rid> { GetRid() },
        };
        var crowd = space.IntersectShape(around);
        Near = crowd.Count;
        var fall = new PhysicsShapeQueryParameters3D
        {
            Shape = new BoxShape3D(),
            Transform = new Transform3D(Basis.Identity, Position),
            Motion = Vector3.Down * 4f,
            Exclude = new Godot.Collections.Array<Rid> { GetRid() },
        };
        var moved = space.CastMotion(fall);
        Drop = moved[0] * 4f;
    }
}
```

**Refused, each with what to write:** a ray or shape query cast on anything but the world's space state, or with its
query made elsewhere (PGD0077, PGD0089: make the query in the function that casts it); a mask that isn't a number
written there, an `exclude` of another node, `collide_with_bodies = false`, `hit_back_faces = false`, another query
property (PGD0078); a hit's key other than `position`, `normal`, `collider`, or a hit written (PGD0079); a shape query
whose shape isn't a box, sphere or capsule made in the function, `cast_motion` with no `motion`, another transform, or
a result used for anything but `size()`, `is_empty()`, `if` and `for` (PGD0089). In C#, a query of another form is
refused with PGC0003.

## Layers

Each collider is on a layer and meets the layers it is set to meet; a query meets the layers its mask has. Your code
can move a body to another layer as the game runs.

```csharp
public partial class Ghost : SimulatedRigidBody3D
{
    public int Health = 3;

    [Simulate]
    void Die()
    {
        if (Health <= 0)
        {
            CollisionLayer = 2;
            SetCollisionMaskValue(1, false);   // falls through what is on layer 1
        }
    }
}
```

A body is on its **Collision Layer** and meets by its **Collision Mask**, as in Godot: two bodies meet where either
one's mask has the other's layer; an area by its own mask. A body's own code reads and sets its layers:
`collision_layer` and `collision_mask` (`=` or `|=` a number written there), `set_collision_layer_value(n, on)` and
`set_collision_mask_value(n, on)` with `n` and `on` written there, and `get_collision_layer_value(n)` (in C#
`CollisionLayer`, `CollisionMask`, `SetCollisionLayerValue` and the others). The change is in the next step. Another
way of setting them is refused (PGD0090).

## Touches

The match's physics says, on every machine, when two colliders start touching, when they stop, and when two bodies
meet fast. A trigger's touch is the same event as a solid one's, marked as a trigger's. A touch is heard in simulated
code, which may change the match; a method marked `[On<T>, Local]` hears it on this machine, for a sound or a spark.

```csharp
public partial class Coin : SimulatedArea3D
{
    public bool Taken;

    [On<Events.Touched>]
    void OnTouched(Events.Touched t)
    {
        if (Taken) return;
        if (t.Other is Crate crate)
            crate.ApplyCentralImpulse(Vector3.Up * 5f);
        Taken = true;
        QueueFree();
    }
}
```

A body or an area hears `[On<Events.Touched>]` and `[On<Events.Parted>]`: `t.Other` is the node it touched (a
`Node3D`), `t.Trigger` whether an area's. `[On<Events.Touched>, Local]` hears it on this machine
([Views and local code](views.md)). An `Area3D` meets a body where its own mask has the body's layer; its
**Monitorable** isn't read, and an `Area3D` with no script isn't in the match (nothing would hear it).

## A character

A character is a capsule your code walks: it climbs ground up to a slope limit and steps up to a step height, slides
along what it meets, and says whether it stands on the ground. Nothing pushes it; it stops what comes at it.

```csharp
public partial class Hero : SimulatedCharacterBody3D
{
    public float Speed = 5f;
    public float JumpSpeed = 6f;
    public bool WantsToJump;

    [Simulate]
    void Step()
    {
        var vel = Velocity;
        vel.X = Speed;
        if (IsOnFloor())
        {
            if (WantsToJump) vel.Y = JumpSpeed;
        }
        else
        {
            vel.Y -= 9.8f * Match.DeltaTime;
        }
        Velocity = vel;
        MoveAndSlide();
    }
}
```

Extend `SimulatedCharacterBody3D`, set `velocity` and call `move_and_slide()` (in C# `Velocity`, `MoveAndSlide()`), as
in Godot. Its one shape (a box, sphere or capsule) is cast along `velocity * delta`, stopped where it meets what its
mask has, and slid along what it met, up to **Max Slides** times; what it met is a floor, a wall or a ceiling by **Floor
Max Angle** against **Up Direction**. A floor doesn't slide it down (**Stop On Slope**), and while it stood on a floor
and isn't going up, it's put back down on it within **Floor Snap Length**. It pushes the bodies it walks into.

- `is_on_floor()`, `is_on_wall()`, `is_on_ceiling()` and their `_only` forms, `get_floor_normal()`, `get_wall_normal()`
  read what its last move left.
- What it stands on takes it along (a body code moves or turns, or one with a speed), and it keeps that speed as it
  jumps or walks off; `get_platform_velocity()` is it.
- `get_slide_collision_count()`, `get_slide_collision(i)` and `get_last_slide_collision()` give what its move met, a
  `KinematicCollision3D` with `get_normal()`, `get_position()`, `get_collider()`, `get_travel()`, `get_remainder()` and
  `get_angle(up)`; `get_real_velocity()` and `get_last_motion()` too.
- `move_and_collide(motion)` moves it once along `motion` and gives what stopped it, or `null`.
- In **Floating** motion mode all it meets is a wall: nothing is a floor or a ceiling, snaps it or takes it along, and
  it doesn't slide along what it meets more squarely than **Wall Min Slide Angle**.

`move_and_slide()` and the others on another class, or a character whose shape isn't one box, sphere or capsule, are
refused (PGD0093; PGC0003 in C#).

### Moving platforms and pushing crates

A platform is a `SimulatedAnimatableBody3D` (or `2D`) that its own tick moves. A character standing on it rides
along, and its `get_platform_velocity()` is the platform's speed:

```csharp
public partial class Platform : SimulatedAnimatableBody3D
{
    [Export] public float Speed = 2f;
    [Export] public float Distance = 6f;
    public float Travelled;
    public float Direction = 1f;

    [Simulate]
    void Move()
    {
        Position += new Vector3(Direction * Speed * Match.DeltaTime, 0f, 0f);
        Travelled += Speed * Match.DeltaTime;
        if (Travelled >= Distance)
        {
            Travelled = 0f;
            Direction = -Direction;
        }
    }
}
```

A crate is a rigid body with a collision shape (the `Crate` above; one with no script is in the match too). A
character pushes the bodies it walks into, as hard as it moves: a heavier crate gives way less. For a stronger shove,
push what it slid into:

```csharp
public partial class Pusher : SimulatedCharacterBody3D
{
    [Export] public float Speed = 5f;
    [Export] public float Shove = 3f;

    [Simulate, With(typeof(Owner))]
    void Walk()
    {
        Vector2 input = Input.GetVector("ui_left", "ui_right", "ui_up", "ui_down");
        var vel = Velocity;
        vel.X = input.X * Speed;
        vel.Z = input.Y * Speed;
        if (!IsOnFloor()) vel.Y -= 9.8f * Match.DeltaTime;
        Velocity = vel;
        MoveAndSlide();
        for (int i = 0; i < GetSlideCollisionCount(); i++)
        {
            var hit = GetSlideCollision(i);
            if (hit.GetCollider() is Crate crate)
                crate.ApplyCentralImpulse(-hit.GetNormal() * Shove);
        }
    }
}
```

## Hitting what a player saw

A player aims at where the others were a moment ago, because of the network's delay. To check a shot against that
moment, keep a history of the bodies that can be shot, and cast the shot in the world as its owner saw it. Bodies with
no history (walls, the floor) stay solid, so a shot can't pass through them.

1. Set how far back the history goes, in seconds (below).
2. Mark the bodies that can be shot as rewound.
3. In the shooter's simulated code, ask for the world at its owner's view time and cast there. It is none where that
   is longer ago than the history keeps.

```csharp
[assembly: Settings(maxRewind = 0.5f)]

public partial class Marksman : SimulatedRigidBody3D
{
    public bool HitAny;

    [Simulate]
    void Fire()
    {
        var space = Simulated.Rewind3D();
        var shot = space.IntersectRay(PhysicsRayQueryParameters3D.Create(Position, Position + Vector3.Forward * 50f));
        HitAny = shot.Count > 0;
    }
}
```

`[assembly: Settings(maxRewind = 0.5f)]` keeps half a second. Tick **Rewind** in the Inspector of each body that can be
shot (or set `Rewind = true` in its code). `Simulated.Rewind3D()` gives a space that casts `IntersectRay`,
`IntersectShape` and `CastMotion` at the owner's view time; where that is too long ago, they meet nothing.

## Where it behaves differently from Godot

- **Godot's own physics doesn't move a simulated body.** The runner freezes each `RigidBody3D` it shows and sets its
  place from the match, with the scale the scene gives it.
- **A cylinder is a hull of 32 points**: its sides are flat between them.
- **Only a static body has a concave shape or a height map**, as Box3D's are static only.
- **A slider doesn't turn about its axis**, and a `Generic6DOFJoint3D` doesn't both move and turn on its free axes:
  Box3D has no such joint.
- **A cone-twist's Bias, Softness and Relaxation, and a 6DOF's ERP, restitution and damping of its limits, aren't
  read**: the match's joints have their own softness. A hinge motor's **Max Impulse** is used as the most torque it
  gives.
- **A body scaled unevenly with a turned shape** is scaled along the body's axes, not the shape's.
- **`intersect_shape`'s `max_results` isn't applied**: it gives every body met. Its result's `shape`, `rid` and
  `collider_id`, `collide_shape`, `get_rest_info` and a query's `margin` aren't carried.
- **`cast_motion`'s two fractions are one**, where the shape first touches; Godot's safe one is a little short of it.
- **A query's fields are read where it is cast**, so one set after a cast counts for the next.
- **A layer read is a 32-bit `int`**: layer 32 doesn't fit. A body's second shapes keep the scene's layer when code
  changes the body's.
- **A character's casts meet the mask its scene gives it**, not one code sets since.
- **A character isn't pushed out of what it is inside**: its move takes that for a wall ahead. A match's first tick has
  no bodies to cast against, so one that moves into something in that tick ends inside it: start it clear of the floor
  by what it falls in a tick.
