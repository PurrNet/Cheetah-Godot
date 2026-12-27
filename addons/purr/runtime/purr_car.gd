@icon("res://addons/purr/icons/PurrCar.svg")
## Drives the VehicleBody3D it is a child of. In simulated code, give it the pedals each tick: `car.throttle`,
## `car.steer`, `car.brake`, `car.handbrake`. It tells the car's wheels the rest, so leave the car's own `engine_force`,
## `steering` and `brake` alone. The engine drives the wheels with Use As Traction, and the ones with Use As Steering steer.
class_name PurrCar
extends SimulatedComponent

## How fast the car goes at most, in meters a second. 40 is 144 km/h.
@export_range(0, 150, 0.1, "or_greater", "suffix:m/s") var top_speed := 40.0
## How fast the car goes backwards at most.
@export_range(0, 50, 0.1, "or_greater", "suffix:m/s") var reverse_speed := 10.0
## How quickly the car gains speed from standing. It gains less the closer it is to its top speed.
@export_range(0, 50, 0.1, "or_greater", "suffix:m/s²") var acceleration := 8.0
## How quickly the brake takes speed off, as far as the tires hold.
@export_range(0, 50, 0.1, "or_greater", "suffix:m/s²") var braking := 12.0
## How far the wheels steer when the car stands.
@export_range(0, 90, 0.1, "degrees") var steer_angle := 35.0
## How far the wheels steer at top speed. Less keeps a fast car from spinning.
@export_range(0, 90, 0.1, "degrees") var steer_angle_at_top_speed := 8.0
## How quickly the wheels turn there, in degrees a second.
@export_range(0, 720, 1, "or_greater", "suffix:°/s") var steer_speed := 150.0
## How much the car resists leaning in a turn: 0 only by its springs, 1 twice as much.
@export_range(0, 4, 0.01) var anti_roll := 0.5
## What presses the car onto the road at top speed: 1 is its own weight again.
@export_range(0, 10, 0.01) var downforce := 0.0

## -1 to 1. Below 0 the car brakes while it still goes forward, and then goes backwards.
var throttle := 0.0
## -1 to 1. Above 0 is to the left, as VehicleBody3D's steering is.
var steer := 0.0
## 0 to 1.
var brake := 0.0
## Locks the wheels that don't steer, so the tail slides out.
var handbrake := false
## How fast the car goes forward, in meters a second: below 0 backwards. Read it anywhere, for a dashboard or a sound.
var speed := 0.0
