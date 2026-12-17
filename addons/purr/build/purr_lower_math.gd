## GDScript's own math in the match: what Purr's has no function for, or another rule for, written in Purr as Godot's
## source has it (core/math/math_funcs.h, vector2.h, vector3.h). PurrLowerCtx asks for a call by its name; the functions
## a call needs are written once in the game's `namespace Godot`.
@tool
class_name PurrLowerMath
extends RefCounted

# How many values it takes (the last may be left out where it has one of its own), its type ("" the first value's) and
# the Purr: {0}, {1} its values, {s} the vector it's called on
const GLOBALS := {
	"round": [1, "", "Godot.Round({0})"], "roundf": [1, "float", "Godot.Round({0})"], "roundi": [1, "int", "int(Godot.Round({0}))"],
	"fmod": [2, "float", "Godot.FMod({0}, {1})"], "fposmod": [2, "float", "Godot.FPosMod({0}, {1})"],
	"posmod": [2, "int", "Godot.PosMod({0}, {1})"], "wrapf": [3, "float", "Godot.Wrap({0}, {1}, {2})"],
	"wrapi": [3, "int", "Godot.WrapInt({0}, {1}, {2})"], "pingpong": [2, "float", "Godot.PingPong({0}, {1})"],
	"snapped": [2, "", "Godot.Snapped({0}, {1})"], "snappedf": [2, "float", "Godot.Snapped({0}, {1})"],
	"snappedi": [2, "int", "int(Godot.Snapped({0}, {1}))"], "inverse_lerp": [3, "float", "Godot.InverseLerp({0}, {1}, {2})"],
	"remap": [5, "float", "Godot.Remap({0}, {1}, {2}, {3}, {4})"],
	"angle_difference": [2, "float", "Godot.AngleDifference({0}, {1})"], "lerp_angle": [3, "float", "Godot.LerpAngle({0}, {1}, {2})"],
	"rotate_toward": [3, "float", "Godot.RotateToward({0}, {1}, {2})"],
	"is_equal_approx": [2, "bool", "Godot.IsEqualApprox({0}, {1})"], "is_zero_approx": [1, "bool", "Godot.IsZeroApprox({0})"]}

const BOTH := {
	"direction_to": [1, "", "Math.Normalize({0} - {s})"], "limit_length": [1, "", "Godot.LimitLength({s}, {0})", "1.0"],
	"slide": [1, "", "Godot.Slide({s}, {0})"], "project": [1, "", "Godot.Project({s}, {0})"],
	"reflect": [1, "", "Godot.MirrorAbout({s}, {0})"], "sign": [0, "", "Math.Sign({s})"], "round": [0, "", "Godot.Round({s})"],
	"clamp": [2, "", "Math.Clamp({s}, {0}, {1})"], "clampf": [2, "", "Math.Clamp({s}, {0}, {1})"],
	"min": [1, "", "Math.Min({s}, {0})"], "max": [1, "", "Math.Max({s}, {0})"], "minf": [1, "", "Math.Min({s}, {0})"],
	"maxf": [1, "", "Math.Max({s}, {0})"], "snapped": [1, "", "Godot.Snapped({s}, {0})"], "snappedf": [1, "", "Godot.Snapped({s}, {0})"],
	"inverse": [0, "", "(1.0 / {s})"], "is_equal_approx": [1, "bool", "Godot.IsEqualApprox({s}, {0})"],
	"is_zero_approx": [0, "bool", "Godot.IsZeroApprox({s})"], "is_normalized": [0, "bool", "(Math.Abs(Math.LengthSq({s}) - 1.0) < 0.001)"]}
const FLAT := {
	"rotated": [1, "", "Godot.Rotated({s}, {0})"], "orthogonal": [0, "", "Godot.Orthogonal({s})"], "cross": [1, "float", "Godot.Cross({s}, {0})"],
	"angle": [0, "float", "Godot.Angle({s})"], "angle_to": [1, "float", "Godot.AngleTo({s}, {0})"],
	"angle_to_point": [1, "float", "Godot.Angle({0} - {s})"], "aspect": [0, "float", "Godot.Aspect({s})"]}
const SOLID := {
	"rotated": [2, "", "(quaternion.AxisAngle({0}, {1}) * {s})"], "angle_to": [1, "float", "Godot.AngleTo({s}, {0})"],
	"signed_angle_to": [2, "float", "Godot.SignedAngleTo({s}, {0}, {1})"]}

const WRITTEN := {
	"Round": """    float Round(float x) // Halves away from zero, where Purr's go to the even one
    {
        float size = Math.Abs(x);
        float whole = Math.Floor(size);
        float up = size - whole >= 0.5 ? whole + 1.0 : whole;
        return x < 0.0 ? -up : up;
    }
    float2 Round(float2 v) { return float2(Godot.Round(v.x), Godot.Round(v.y)); }
    float3 Round(float3 v) { return float3(Godot.Round(v.x), Godot.Round(v.y), Godot.Round(v.z)); }""",
	"FMod": """    float FMod(float a, float b)
    {
        double of = double(b);
        return float(double(a) - of * Math.Trunc(double(a) / of));
    }""",
	"FPosMod": """    float FPosMod(float a, float b)
    {
        float left = Godot.FMod(a, b);
        return (left < 0.0 && b > 0.0) || (left > 0.0 && b < 0.0) ? left + b : left;
    }""",
	"PosMod": """    int PosMod(int a, int b)
    {
        int left = a % b;
        return (left < 0 && b > 0) || (left > 0 && b < 0) ? left + b : left;
    }""",
	"Wrap": """    float Wrap(float x, float from, float to)
    {
        float range = to - from;
        if (Godot.IsZeroApprox(range)) return from;
        float left = x - range * Math.Floor((x - from) / range);
        return Godot.IsEqualApprox(left, to) ? from : left;
    }""",
	"WrapInt": """    int WrapInt(int x, int from, int to)
    {
        int range = to - from;
        return range == 0 ? from : from + ((x - from) % range + range) % range;
    }""",
	"PingPong": """    float PingPong(float x, float length)
    {
        if (length == 0.0) return 0.0;
        float turn = (x - length) / (length * 2.0);
        return Math.Abs((turn - Math.Floor(turn)) * length * 2.0 - length);
    }""",
	"Snapped": """    float Snapped(float x, float to) { return to == 0.0 ? x : Math.Floor(x / to + 0.5) * to; }
    float SnappedPart(float x, float to) { return to == 0.0 ? x : float(Math.Floor(double(x) / double(to) + 0.5) * double(to)); } // Godot's, whose vectors hold 32 bits and numbers 64
    float2 Snapped(float2 v, float2 to) { return float2(Godot.SnappedPart(v.x, to.x), Godot.SnappedPart(v.y, to.y)); }
    float3 Snapped(float3 v, float3 to) { return float3(Godot.SnappedPart(v.x, to.x), Godot.SnappedPart(v.y, to.y), Godot.SnappedPart(v.z, to.z)); }
    float2 Snapped(float2 v, float to) { return Godot.Snapped(v, float2(to, to)); }
    float3 Snapped(float3 v, float to) { return Godot.Snapped(v, float3(to, to, to)); }""",
	"InverseLerp": "    float InverseLerp(float from, float to, float x) { return (x - from) / (to - from); }",
	"Remap": """    float Remap(float x, float from, float to, float low, float high)
    {
        return low + (high - low) * Godot.InverseLerp(from, to, x);
    }""",
	"AngleDifference": """    float AngleDifference(float from, float to)
    {
        float apart = Godot.FMod(to - from, Math.TAU);
        return Godot.FMod(2.0 * apart, Math.TAU) - apart;
    }""",
	"LerpAngle": "    float LerpAngle(float from, float to, float by) { return from + Godot.AngleDifference(from, to) * by; }",
	"RotateToward": """    float RotateToward(float from, float to, float by)
    {
        float apart = Godot.AngleDifference(from, to);
        float size = Math.Abs(apart);
        return from + Math.Clamp(by, size - Math.PI, size) * (apart >= 0.0 ? 1.0 : -1.0);
    }""",
	"IsZeroApprox": """    bool IsZeroApprox(float x) { return Math.Abs(x) < 0.00001; }
    bool IsZeroApprox(float2 v) { return Godot.IsZeroApprox(v.x) && Godot.IsZeroApprox(v.y); }
    bool IsZeroApprox(float3 v) { return Godot.IsZeroApprox(v.x) && Godot.IsZeroApprox(v.y) && Godot.IsZeroApprox(v.z); }""",
	"IsEqualApprox": """    bool IsEqualApprox(float a, float b) { return a == b || Math.Abs(a - b) < Math.Max(0.00001 * Math.Abs(a), 0.00001); }
    bool IsEqualApprox(float2 a, float2 b) { return Godot.IsEqualApprox(a.x, b.x) && Godot.IsEqualApprox(a.y, b.y); }
    bool IsEqualApprox(float3 a, float3 b) { return Godot.IsEqualApprox(a.x, b.x) && Godot.IsEqualApprox(a.y, b.y) && Godot.IsEqualApprox(a.z, b.z); }""",
	"LimitLength": """    float2 LimitLength(float2 v, float most)
    {
        float length = Math.Length(v);
        return length > 0.0 && most < length ? v / length * most : v;
    }
    float3 LimitLength(float3 v, float most)
    {
        float length = Math.Length(v);
        return length > 0.0 && most < length ? v / length * most : v;
    }""",
	"Slide": """    float2 Slide(float2 v, float2 normal) { return v - normal * Math.Dot(v, normal); }
    float3 Slide(float3 v, float3 normal) { return v - normal * Math.Dot(v, normal); }""",
	"Project": """    float2 Project(float2 v, float2 onto) { return onto * (Math.Dot(v, onto) / Math.LengthSq(onto)); }
    float3 Project(float3 v, float3 onto) { return onto * (Math.Dot(v, onto) / Math.LengthSq(onto)); }""",
	"MirrorAbout": """    float2 MirrorAbout(float2 v, float2 line) { return line * (2.0 * Math.Dot(v, line)) - v; } // Godot's reflect: bounce's, the other way
    float3 MirrorAbout(float3 v, float3 line) { return line * (2.0 * Math.Dot(v, line)) - v; }""",
	"Rotated": """    float2 Rotated(float2 v, float angle)
    {
        float s = Math.Sin(angle);
        float c = Math.Cos(angle);
        return float2(v.x * c - v.y * s, v.x * s + v.y * c);
    }""",
	"Orthogonal": "    float2 Orthogonal(float2 v) { return float2(v.y, -v.x); }",
	"Cross": "    float Cross(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }",
	"Angle": "    float Angle(float2 v) { return Math.Atan2(v.y, v.x); }",
	"Aspect": "    float Aspect(float2 v) { return v.x / v.y; }",
	"AngleTo": """    float AngleTo(float2 a, float2 b) { return Math.Atan2(a.x * b.y - a.y * b.x, Math.Dot(a, b)); }
    float AngleTo(float3 a, float3 b) { return Math.Atan2(Math.Length(Math.Cross(a, b)), Math.Dot(a, b)); }""",
	"SignedAngleTo": """    float SignedAngleTo(float3 a, float3 b, float3 axis)
    {
        float3 across = Math.Cross(a, b);
        float angle = Math.Atan2(Math.Length(across), Math.Dot(a, b));
        return Math.Dot(across, axis) < 0.0 ? -angle : angle;
    }""",
	"FromAngle": "    float2 FromAngle(float angle) { return float2(Math.Cos(angle), Math.Sin(angle)); }"}


## What a call of this name is: [how many values, type, Purr], [] where the name isn't one of these. `on`: the type of
## the vector it's called on, "" for a global function
static func of(name: String, on := "") -> Array:
	if on == "":
		return GLOBALS.get(name, [])
	if not on in ["Vector2", "Vector3"]:
		return []
	return BOTH.get(name, (FLAT if on == "Vector2" else SOLID).get(name, []))


## The Purr of one, and the functions it needs put in `helpers`. Each value is [Purr, type]
static func written(call: Array, on: String, args: Array, helpers: Dictionary) -> String:
	var said := {"s": _whole(on)}
	for i in args.size():
		said[str(i)] = args[i][0] if not "{%d} -" % i in call[2] else _whole(args[i][0])
	if args.size() < call[0]:
		said[str(args.size())] = call[3]
	var text: String = call[2].format(said)
	need(call[2], helpers)
	return text


static func need(text: String, helpers: Dictionary) -> void:
	for part in text.split("Godot.").slice(1):
		var name := part.get_slice("(", 0)
		if WRITTEN.has(name) and not helpers.has(name):
			helpers[name] = WRITTEN[name].replace("\r", "")   # (a checkout's line ends aren't the text's)
			need(WRITTEN[name], helpers)


# One operand of what's written around it
static func _whole(text: String) -> String:
	return "(%s)" % text if " " in text and not (text.begins_with("float") and text.ends_with(")") and text.count("(") == 1) else text
