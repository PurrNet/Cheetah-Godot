<!-- Written by the framework's docs tool from its shared page vr.md: edit that page and write it again, not this file. -->

# VR: a headset and hands

A headset and two hands are a player's input, like a stick or a button: the player's machine says where they are, and the
match hands them to the objects that player owns. Hold each in a `TrackedTransform`, a position and a rotation that are
sent small and that other players see move smoothly.

```csharp
public struct VrInput : IInput
{
    public TrackedTransform Head;                       // where each is in the play area, and how it's turned
    public TrackedTransform LeftHand;
    public TrackedTransform RightHand;
    public Vector2 Stick;                               // walks
    public float Turn;                                  // turns the body
}
```

## Tell the match where they are

Each frame, a script of your own reads the headset and the hands and sets the input
([Input from your own script](input.md#input-from-your-own-script)).

This one goes on the `XROrigin3D`, over its `XRCamera3D` and its two `XRController3D`:

```csharp
public partial class VrRig : XROrigin3D                 // plain Godot, every frame
{
    public static VrRig Mine;
    [Export] public XRCamera3D Head;
    [Export] public XRController3D LeftHand;
    [Export] public XRController3D RightHand;

    public override void _Ready() => Mine = this;

    public override void _Process(double delta)
    {
        Session.SetInput(new VrInput
        {
            Head = new TrackedTransform(Head.Position, Head.Quaternion),
            LeftHand = new TrackedTransform(LeftHand.Position, LeftHand.Quaternion),
            RightHand = new TrackedTransform(RightHand.Position, RightHand.Quaternion),
            Stick = LeftHand.GetVector2("primary"),
            Turn = RightHand.GetVector2("primary").X,
        });
    }
}
```

**Set where they are in the play area, not in the world.** The match knows where the player's body is, and moves it by
the stick, a teleport or a push. A hand set in the world would be where the body was when it was sent, so it would trail
behind a player who walks.

## Move the body and its hands

The avatar walks where the head looks and keeps where its head and hands are, for everyone to see:

```csharp
public partial class VrAvatar : SimulatedIdentity
{
    [Export] public float Speed = 2f;
    [Position] public Vector3 HeadAt, LeftAt, RightAt;  // the match's
    [Rotation] public Quaternion HeadTurn = Quaternion.Identity;
    [Rotation] public Quaternion LeftTurn = Quaternion.Identity;
    [Rotation] public Quaternion RightTurn = Quaternion.Identity;
    [Export] public Node3D Head;                        // three children, the models other players see
    [Export] public Node3D LeftHand;
    [Export] public Node3D RightHand;

    [Simulate]
    void Follow(in VrInput input)                       // the owner's, on every machine
    {
        Quaternion = Quaternion * new Quaternion(Vector3.Up, -input.Turn * Mathf.Pi * 0.5f * Match.DeltaTime);
        Vector3 walk = Quaternion * input.Head.Rotation * new Vector3(input.Stick.X, 0f, -input.Stick.Y);
        walk.Y = 0f;
        Position += walk * Speed * Match.DeltaTime;

        HeadAt = input.Head.Position;
        HeadTurn = input.Head.Rotation;
        LeftAt = input.LeftHand.Position;
        LeftTurn = input.LeftHand.Rotation;
        RightAt = input.RightHand.Position;
        RightTurn = input.RightHand.Rotation;
    }

    [View]
    void ShowHands()                                    // this machine, every frame
    {
        Head.Visible = !IsOwner;
        LeftHand.Visible = !IsOwner;
        RightHand.Visible = !IsOwner;
        if (IsOwner)                                    // you: only where your play area is
        {
            VrRig.Mine.GlobalPosition = GlobalPosition;
            VrRig.Mine.Quaternion = Quaternion;
            return;
        }
        Head.Position = HeadAt;
        Head.Quaternion = HeadTurn;
        LeftHand.Position = LeftAt;
        LeftHand.Quaternion = LeftTurn;
        RightHand.Position = RightAt;
        RightHand.Quaternion = RightTurn;
    }
}
```

## Draw your own hands from the headset

Your own hands are drawn from the headset, never from the match. A tick is some 16 ms and the headset draws every 8 to 14,
so hands drawn from the match would lag behind the ones you feel. Put your hand models under the rig's controllers, as
above: they move with your hands every frame, and the avatar only says where the play area is.

The match still has your hands, a tick later. What they do is decided there: what a hand grabs, hits or pushes is the
match's, tested against `leftHand` and `rightHand` in simulated code, so everyone agrees on it.

## What is sent

- **Its position is a tenth of a millimetre and its rotation about a hundredth of a degree.** The match has the rounded
  values on every machine, yours too. A headset and two hands in use take about a third of what the same values take
  as plain vectors and quaternions.
- **On a bad connection it stays where it was last known.** It never goes back to its default as other fields do, so it
  needs no absolute mark. A guess of another player's follows its motion for a moment first and then comes to rest, so a
  moving hand slows down instead of stopping dead.
- **What needn't be exact can be sent coarser**, in metres a step from 0.0001 to 0.1. Its rotation is rounded more too:

```csharp
public struct BodyInput : IInput
{
    [Precision(0.001f)] public TrackedTransform Hips;   // a millimetre
}

public partial class Body : SimulatedIdentity
{
    [Position] public Vector3 HipsAt;

    [Simulate] void Follow(in BodyInput input) => HipsAt = input.Hips.Position;
}
```

## What to know

- **A teleport or a snap turn is a press, not a stick.** Send it as a [command](commands.md), or as a bool that a guess
  lets go of at once.
- **The body turns about the middle of the play area.** A player who stands away from it swings around. To turn them where
  they stand, move the body back by as much as the turn moved the head.
- **The hands come from the player's machine**, so a cheater can put them anywhere. Where a hand reaches something that
  matters, check in the match how far it is from the head ([What a cheater can send](input.md#what-a-cheater-can-send)).
- **Anything tracked is the same**: a phone, a gun, a tracker on a foot. Give each a `TrackedTransform`.
