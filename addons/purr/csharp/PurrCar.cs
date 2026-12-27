// The addon's own simulated component, whose fields are the match's: purr-cs lowers this file with a game that names it
// (compiler/csharp/Cli). GDScript's is runtime/purr_car.gd.
using Godot;

namespace PurrNet.Cheetah
{
    /// <summary>
    /// Drives the <c>VehicleBody3D</c> it is a child of. In simulated code, give it the pedals each tick:
    /// <c>Car.Throttle</c>, <c>Car.Steer</c>, <c>Car.Brake</c>, <c>Car.Handbrake</c>. It tells the car's wheels the rest,
    /// so leave the car's own <c>EngineForce</c>, <c>Steering</c> and <c>Brake</c> alone. The engine drives the wheels with
    /// Use As Traction, and the ones with Use As Steering steer.
    /// </summary>
    [Icon("res://addons/purr/icons/PurrCar.svg")]
    public partial class PurrCar : SimulatedComponent
    {
        /// <summary>How fast the car goes at most, in meters a second. 40 is 144 km/h.</summary>
        [Export(PropertyHint.Range, "0,150,0.1,or_greater,suffix:m/s")] public float TopSpeed = 40;
        /// <summary>How fast the car goes backwards at most.</summary>
        [Export(PropertyHint.Range, "0,50,0.1,or_greater,suffix:m/s")] public float ReverseSpeed = 10;
        /// <summary>How quickly the car gains speed from standing. It gains less the closer it is to its top speed.</summary>
        [Export(PropertyHint.Range, "0,50,0.1,or_greater,suffix:m/s²")] public float Acceleration = 8;
        /// <summary>How quickly the brake takes speed off, as far as the tires hold.</summary>
        [Export(PropertyHint.Range, "0,50,0.1,or_greater,suffix:m/s²")] public float Braking = 12;
        /// <summary>How far the wheels steer when the car stands.</summary>
        [Export(PropertyHint.Range, "0,90,0.1,degrees")] public float SteerAngle = 35;
        /// <summary>How far the wheels steer at top speed. Less keeps a fast car from spinning.</summary>
        [Export(PropertyHint.Range, "0,90,0.1,degrees")] public float SteerAngleAtTopSpeed = 8;
        /// <summary>How quickly the wheels turn there, in degrees a second.</summary>
        [Export(PropertyHint.Range, "0,720,1,or_greater,suffix:°/s")] public float SteerSpeed = 150;
        /// <summary>How much the car resists leaning in a turn: 0 only by its springs, 1 twice as much.</summary>
        [Export(PropertyHint.Range, "0,4,0.01")] public float AntiRoll = 0.5f;
        /// <summary>What presses the car onto the road at top speed: 1 is its own weight again.</summary>
        [Export(PropertyHint.Range, "0,10,0.01")] public float Downforce;

        /// <summary>-1 to 1. Below 0 the car brakes while it still goes forward, and then goes backwards.</summary>
        public float Throttle;
        /// <summary>-1 to 1. Above 0 is to the left, as <c>VehicleBody3D</c>'s <c>Steering</c> is.</summary>
        public float Steer;
        /// <summary>0 to 1.</summary>
        public float Brake;
        /// <summary>Locks the wheels that don't steer, so the tail slides out.</summary>
        public bool Handbrake;
        /// <summary>How fast the car goes forward, in meters a second: below 0 backwards. Read it anywhere, for a dashboard or a sound.</summary>
        public float Speed;
    }
}
