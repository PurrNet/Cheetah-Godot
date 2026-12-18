<!-- Written by the framework's docs tool from its shared page input.md: edit that page and write it again, not this file. -->

# Input in a simulated game

Your simulated code reads the players' input, and you write no networking for it. Each tick every player's input is
sent, and every machine runs your code with the same input, rolled back and replayed with the match.

## Whose input it is

A method that runs for an object reads the input of **the player who owns the object**, on every machine. An object
nobody owns reads **the host's**.

```csharp
public partial class Mover : SimulatedIdentity
{
    [Export] public float Speed = 5f;

    [Simulate, With(typeof(Owner))]
    void Move()                                      // reads the owner's actions
    {
        Vector2 input = Input.GetVector("move_left", "move_right", "move_forward", "move_back");
        Position += new Vector3(input.X, 0f, input.Y) * Speed * Match.DeltaTime;
    }
}
```

In a game of one player that is the player's. In a game of several, give each player's object its owner where you
make it:

```csharp
public partial class Spawner : SimulatedIdentity
{
    [Export] public PackedScene PlayerScene;

    [On<Events.PlayerJoined>]
    void AddPlayer(Events.PlayerJoined joined)
    {
        var body = PlayerScene.Instantiate<Mover>();
        body.GiveOwnership(joined.Player);           // their input moves it
        AddSibling(body);
    }
}
```

A `[View]` method (or unmarked `_Process`) reads **this machine's** input, this frame's: it only shows.

Give the method `[With(typeof(Owner))]` so it runs for owned objects. The compiler gives a hint (PCS0935) where a
method reads input and nothing says whose.

A menu button that changes the match sends a command instead: [Commands](commands.md).

## Actions, keys and buttons

Make your actions in **Project Settings > Input Map** and read them in a tick, as usual.

```csharp
public partial class Shooter : SimulatedIdentity
{
    public int Shots;
    public float Heading;
    public bool Sprinting, Aiming;

    [Simulate, With(typeof(Owner))]
    void Aim()
    {
        float turn = Input.GetAxis("move_left", "move_right");
        Heading -= turn * 0.05f;
        if (Input.IsActionJustPressed("fire")) Shots++;
        Sprinting = Input.IsKeyPressed(Key.Shift);
        Aiming = Input.IsMouseButtonPressed(MouseButton.Right);
    }
}
```

| You write | The match reads |
|---|---|
| `Input.IsActionPressed("fire")`, `IsActionJustPressed`, `IsActionJustReleased` | the action held, going down this tick, going up this tick |
| `Input.GetActionStrength("fire")`, `GetActionRawStrength` | how far the action is pressed, `0` to `1`, past its deadzone (raw: without it) |
| `Input.GetAxis("left", "right")`, `Input.GetVector("left", "right", "up", "down")` | as Godot's: two actions' strengths as a number; four as a vector with one round deadzone, the one given or the four actions' average |
| `Input.IsKeyPressed(Key.W)`, `Input.IsPhysicalKeyPressed(Key.W)` | that key held |
| `Input.IsMouseButtonPressed(MouseButton.Left)` | that mouse button held: `Left`, `Right`, `Middle`, `Xbutton1` or `Xbutton2` |

An action the Input Map doesn't have is refused (`PGC0006`). A key, a mouse button and the deadzone of `GetVector` are
constants written there (`PCS0522`). Another `Godot.Input` method is refused, with the ones there are.

## The camera and the pointer

```csharp
public partial class Aimer : SimulatedIdentity
{
    public Vector3 AimFrom, AimAlong;
    public Vector2 Share;

    [Simulate, With(typeof(Owner))]
    void Aim()
    {
        var camera = GetViewport().GetCamera3D();
        var mouse = GetViewport().GetMousePosition();
        AimFrom = camera.ProjectRayOrigin(mouse);
        AimAlong = camera.ProjectRayNormal(mouse);
        Share = mouse / GetViewport().GetVisibleRect().Size;
    }
}
```

**In simulated code, the viewport's camera is the camera of the player who owns the node**, on that player's machine,
and the viewport's mouse position is that player's pointer. What your code asks of them (a ray through the pointer, a
place in the world under it, a fraction of the screen) is worked out on the owner's machine every frame and sent as
the owner's input. Every other machine uses what the owner's machine sent, so the node aims the same way everywhere.
A query after it is the match's own, on the match's bodies. A node nobody owns reads the host's camera.

This works for an expression made of the viewport's camera, the pointer, the screen's size, what a camera works out,
the camera's own numbers (its field of view, a 2D camera's zoom), numbers and Godot's vector math. Keep the answer in
a local and use it as you like. You add nothing to your scene for it, and it works the same in an exported game. The
same expression written twice is sent once.

Make the camera that shows the player's view current. In a scene with none the values are zero, and the Output panel
says so once.

| What you ask | Written |
|---|---|
| The camera and the pointer | `GetViewport().GetCamera3D()`, `GetViewport().GetMousePosition()` |
| The screen's size | `GetViewport().GetVisibleRect().Size`, `GetViewportRect().Size` |
| What a camera works out | `ProjectRayOrigin`, `ProjectRayNormal`, `ProjectPosition`, `UnprojectPosition`, `IsPositionBehind`, a 2D camera's `GetScreenCenterPosition` |
| The camera's numbers | `Fov`, `Zoom`, and `Mathf` over them |
| The pointer in the 2D world | `GetGlobalMousePosition()`, through the owner's `Camera2D` |

**Refused, with what to write instead:**

- **A pixel place kept in a field** (`At = GetViewport().GetMousePosition();`): another player's screen is another
  size. Keep a place in the world (`camera.ProjectPosition(mouse, 10f)`), a ray, or a fraction of the screen. A pixel
  place kept in a local is fine.
- **In a `[Command]`**: ask the camera where you call the command, and send the answer as its parameter.
- **The camera node's other members** (`camera.GlobalPosition`): the camera is the player's machine's. Use what it works
  out, or read it in a `[View]`.

In a test without a window, keys are pressed with `Input.ParseInputEvent`: see [Testing](testing.md).

## Your own input

Input of your own (where the mouse points, a stick and a button read together) is a type the player's machine fills
from its `Devices` once a tick. The match sends it and hands it to a tick method of the objects that player owns.
Each button has `pressed` (held at any time since the last tick), `down` (going down this tick) and `up` (going up
this tick).

```csharp
public struct Aim : IInput
{
    public Vector2 At;
    public bool Kick;

    public void Sample(Devices devices)
    {
        At = devices.mouse.position;
        Kick = devices.keyboard.space.down || devices.mouse.left.down;
    }
}

public partial class Kicker : SimulatedIdentity
{
    public int Kicks;
    public Vector2 AimedAt;

    [Simulate, With<Owner>]
    void Kick(in Aim aim)                                   // the owner's Aim, that tick
    {
        AimedAt = aim.At;
        if (aim.Kick) Kicks++;
    }
}
```

`Devices` has the `keyboard` (each key by its place: `w`, `space`, `upArrow`, `digit1`...) and the `mouse` (`left`,
`right`, `middle`, `position`, `delta`). `Sample` may read the Input Map too, as a tick method does
(`Input.GetVector("left", "right", "up", "down")`); one that reads only Godot's `Input` takes no parameter,
`public void Sample()`.

## Where the simulation differs

- **A tick, not a frame.** A key going down is true for one tick. A key tapped between two ticks is not lost.
- **Whose input.** In your engine, input is this machine's. In simulated code it is the owner's, on every machine.

- **One pad a machine.** A second gamepad on one machine isn't read.
