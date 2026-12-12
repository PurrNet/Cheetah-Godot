## Attaches breakable-joint thresholds (and optional fixed/weld override) to any Godot [Joint3D].
## Add a [PurrJoint3D] node as a child of any [PinJoint3D], [HingeJoint3D], [SliderJoint3D],
## [ConeTwistJoint3D], or [Generic6DOFJoint3D] in your scene, or set metadata
## [code]purr_break_force[/code] / [code]purr_break_torque[/code] directly on the [Joint3D].
## When the joint's reaction force or torque exceeds the threshold, Box3D breaks the joint
## deterministically and fires [signal SimulatedRigidBody3D.joint_broke] (GDScript) or
## [code][On&lt;Events.JointBroke&gt;][/code] (Godot C#) on both joined bodies.
class_name PurrJoint3D
extends Node

## Reaction force threshold in Newtons at which this joint breaks (0 = unbreakable).
@export var break_force: float = 0.0

## Reaction torque threshold in Newton-meters at which this joint breaks (0 = unbreakable).
@export var break_torque: float = 0.0

## When true, compiles the parent Joint3D as a rigid Box3D.WeldJoint (fixed joint).
@export var fixed: bool = false
