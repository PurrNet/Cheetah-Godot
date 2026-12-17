# Physics

The match has physics of its own, the same on every machine. You author it with Godot's nodes: extend a simulated body
([which one](scripts.md#which-class-to-extend)), add collision shapes, and set its Inspector as usual.

## 3D

`SimulatedRigidBody3D` uses the body's mass, gravity scale, damping, locked axes, layers and masks, and every
`CollisionShape3D` child: boxes, spheres, capsules, cylinders, convex and concave shapes, and height maps. Set
`linear_velocity` in a tick to drive it, or push it with `apply_central_impulse`, `apply_impulse`, `apply_central_force`,
`apply_force`, `apply_torque` and `apply_torque_impulse`. `Simulated.on(body_entered, fn)` runs when it touches another.

```gdscript
func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		var other := body as Player
		other.apply_central_impulse(Vector3.UP * 5.0 * other.mass)
```

## 2D

The same with the 2D classes. Distances are pixels, as in Godot: 100 pixels are a meter, and gravity is 980 pixels per
second squared, downward.

## Characters

Extend `SimulatedCharacterBody3D` or `SimulatedCharacterBody2D`, set `velocity` and call `move_and_slide()`.
`is_on_floor()` and `get_floor_normal()` work as in Godot.

## Areas

Extend `SimulatedArea3D` or `SimulatedArea2D`, and register `body_entered` and `body_exited` with `Simulated.on`.

## Rays

```gdscript
var query := PhysicsRayQueryParameters3D.create(from, to)
var hit := get_world_3d().direct_space_state.intersect_ray(query)
if not hit.is_empty():
	var collider = hit.collider
	if collider is Player and collider != shooter:
		(collider as Player).hit_taken.emit(1, shooter, hit.position)
```

`PhysicsRayQueryParameters2D` works the same in 2D. For a whole shape, use `PhysicsShapeQueryParameters3D` or `2D` with
`intersect_shape` and `cast_motion`. All take a `collision_mask`.

A body's own layers can change during the match: `collision_layer`, `collision_mask`, `set_collision_layer_value(bit,
on)` and `set_collision_mask_value(bit, on)`.

## Hitting what a player saw

A player aims at where others were a moment ago, because of the network's delay. To check a shot against that moment:

1. Set **Project Settings > Cheetah > Max Rewind** to `1.0` (seconds).
2. On the bodies that can be shot, add `@export var rewind := true`.
3. In the shooter's script, cast the ray in the world as its owner saw it:

```gdscript
var space := Simulated.rewind_3d()      # or rewind_2d()
if space == null:
	return                              # Too long ago, or Max Rewind is 0
var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
```

## Joints

Add them to your scene as usual: `PinJoint3D`, `HingeJoint3D`, `SliderJoint3D`, `ConeTwistJoint3D`,
`Generic6DOFJoint3D`, and in 2D `PinJoint2D`, `DampedSpringJoint2D` and `GrooveJoint2D`.

For a joint that breaks, or that welds two bodies, add a `PurrJoint3D` child to it and set its **Break Force**,
**Break Torque** or **Fixed**. The joined body hears it with `Simulated.on(joint_broke, _on_joint_broke)`.
