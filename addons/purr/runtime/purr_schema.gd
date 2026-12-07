## The game's schema (purr_embed_schema's JSON, purr/embed_game.h): its types as its C lays them out, which are the
## view packet's and the commands'. Turns a value's bytes into a Dictionary of Godot values by the field names, and
## back for a command.
class_name PurrSchema
extends RefCounted

var game := ""
var tick_rate := 0
var hash := ""
var types: Array = []
var prefabs: Array = []
var commands: Array = []
var _index := {}   # name: the type's place
var _owners := {}  # a local-fields type's place: the name of the type whose local fields they are


static func parse(text: String) -> PurrSchema:
	var json = JSON.parse_string(text)
	if typeof(json) != TYPE_DICTIONARY:
		return null
	var s := PurrSchema.new()
	s.game = json.get("game", "")
	s.tick_rate = int(json.get("tickRate", 0))
	s.hash = json.get("hash", "")
	s.types = json.get("types", [])
	s.prefabs = json.get("prefabs", [])
	s.commands = json.get("commands", [])
	for i in s.types.size():
		var t: Dictionary = s.types[i]
		s._index[t.get("name", "")] = i
		var local := int(t.get("local", -1))
		if local >= 0:
			s._owners[local] = t.get("name", "")
	return s


func type_at(place: int) -> Dictionary:
	return types[place] if place >= 0 and place < types.size() else {}


## The place of the type named `name`, -1 for none
func type_named(name: String) -> int:
	return _index.get(name, -1)


func local_owner(name: String) -> String:
	return _owners.get(_index.get(name, -1), name)


## A value of the type `t` at `at` in `bytes`, as {field: value}
func decode(bytes: PackedByteArray, at: int, t: Dictionary) -> Dictionary:
	var out := {}
	for f in t.get("fields", []):
		out[f.name] = _field(bytes, at + int(f.offset), f)
	return out


## Purr's names of the values a command takes, as GDScript writes them
const GODOT_TYPES := {"float2": "Vector2", "float3": "Vector3", "float4": "Vector4", "int2": "Vector2i",
	"int3": "Vector3i", "quaternion": "Quaternion", "Entity": "a node of the match"}


## A command's bytes from what this machine's code passed, in its fields' order: its declared defaults, then each
## value written over its field. "" in `error` when every value fit; else which and what it takes. `entity_of` turns
## a node into its entity ({birth, lineage}), or {} where it has none.
func encode(t: Dictionary, values: Array, entity_of: Callable) -> Dictionary:
	var bytes := PackedByteArray()
	bytes.resize(int(t.get("size", 0)))
	var defaults: String = t.get("defaults", "")
	if defaults.length() == bytes.size() * 2:
		bytes = defaults.hex_decode()
	var fields: Array = t.get("fields", [])
	if values.size() != fields.size():
		var names := []
		for f in fields:
			names.append("%s: %s" % [f.name, GODOT_TYPES.get(f.type, f.type)])
		return {"error": "takes %d value%s (%s), and %d %s passed" % [fields.size(), "" if fields.size() == 1 else "s",
			", ".join(names) if not names.is_empty() else "none", values.size(), "was" if values.size() == 1 else "were"]}
	for i in fields.size():
		var f: Dictionary = fields[i]
		var why := _put(bytes, int(f.offset), f, values[i], entity_of)
		if why != "":
			return {"error": "`%s` %s, and was given %s (%s)" % [f.name, why, var_to_str(values[i]), type_string(typeof(values[i]))]}
	return {"bytes": bytes, "error": ""}


# One value into its field; what it takes where it doesn't fit
func _put(bytes: PackedByteArray, at: int, f: Dictionary, v, entity_of: Callable) -> String:
	var dim := int(f.get("dim", 0))
	var kind: String = f.get("kind", "")
	var type: String = f.get("type", "")
	var tv := typeof(v)
	if kind == "float" or (kind == "plain" and (type == "quaternion" or type == "Color")):
		var parts: Array = []
		if type == "quaternion":
			if tv != TYPE_QUATERNION:
				return "is a Quaternion"
			parts = [v.x, v.y, v.z, v.w]
		elif type == "Color":
			if tv != TYPE_COLOR:
				return "is a Color"
			parts = [v.r, v.g, v.b, v.a]
		elif dim <= 1:
			if tv != TYPE_FLOAT and tv != TYPE_INT:
				return "is a float"
			parts = [float(v)]
		elif dim == 2 and tv == TYPE_VECTOR2:
			parts = [v.x, v.y]
		elif dim == 3 and tv == TYPE_VECTOR3:
			parts = [v.x, v.y, v.z]
		elif dim == 4 and tv == TYPE_VECTOR4:
			parts = [v.x, v.y, v.z, v.w]
		else:
			return "is a Vector%d" % dim
		for k in parts.size():
			bytes.encode_float(at + k * 4, parts[k])
		return ""
	match kind:
		"int", "enum":
			if dim <= 1:
				if tv != TYPE_INT:
					return "is an int"
				if v < -2147483648 or v > 2147483647:
					return "is an int of 32 bits"
				bytes.encode_s32(at, v)
			elif dim == 2 and tv == TYPE_VECTOR2I:
				bytes.encode_s32(at, v.x)
				bytes.encode_s32(at + 4, v.y)
			elif dim == 3 and tv == TYPE_VECTOR3I:
				bytes.encode_s32(at, v.x)
				bytes.encode_s32(at + 4, v.y)
				bytes.encode_s32(at + 8, v.z)
			else:
				return "is a Vector%di" % dim
		"long":
			if tv != TYPE_INT:
				return "is an int"
			bytes.encode_s64(at, v)
		"double":
			if tv != TYPE_FLOAT and tv != TYPE_INT:
				return "is a float"
			bytes.encode_double(at, float(v))
		"byte":
			if tv != TYPE_INT or v < 0 or v > 255:
				return "is a byte, 0 to 255"
			bytes.encode_u8(at, v)
		"bool":
			if tv != TYPE_BOOL:
				return "is a bool"
			bytes.encode_u8(at, 1 if v else 0)
		"entity":
			var e := {}
			if tv == TYPE_OBJECT and v != null:
				e = entity_of.call(v)
				if e.is_empty():
					return "is a node of the match, and this one has no entity (not simulated, or gone)"
			elif v != null:
				return "is a node of the match, or null"
			bytes.encode_u64(at, e.get("birth", 0))
			bytes.encode_u64(at + 8, e.get("lineage", 0))
		_:
			return "is a %s, which a command from Godot can't pass yet" % type
	return ""


func _field(bytes: PackedByteArray, at: int, f: Dictionary):
	var dim := int(f.get("dim", 0))
	match f.get("kind", ""):
		"float":
			if dim <= 1:
				return bytes.decode_float(at)
			if f.get("type", "") == "quaternion":
				return Quaternion(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
			if dim == 2:
				return Vector2(bytes.decode_float(at), bytes.decode_float(at + 4))
			if dim == 3:
				return Vector3(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8))
			return Vector4(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
		"int", "enum":
			if dim <= 1:
				return bytes.decode_s32(at)
			if dim == 2:
				return Vector2i(bytes.decode_s32(at), bytes.decode_s32(at + 4))
			return Vector3i(bytes.decode_s32(at), bytes.decode_s32(at + 4), bytes.decode_s32(at + 8))
		"long":
			return bytes.decode_s64(at)
		"double":
			return bytes.decode_double(at)
		"byte":
			return bytes.decode_u8(at)
		"bool":
			return bytes.decode_u8(at) != 0
		"entity":
			return {"birth": bytes.decode_u64(at), "lineage": bytes.decode_u64(at + 8)}
		"struct":
			var ref := int(f.get("ref", -1))
			if ref >= 0 and ref < types.size():
				return decode(bytes, at, types[ref])
		"plain":
			match f.get("type", ""):
				"PlayerID":
					return bytes.decode_u32(at)
				"quaternion":
					return Quaternion(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
				"Color":
					if int(f.get("size", 0)) == 16:
						return Color(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
	# Text, lists and Purr's own plain values (PlayerID, Color): their bytes as they are
	return bytes.slice(at, at + int(f.get("size", 0)))
