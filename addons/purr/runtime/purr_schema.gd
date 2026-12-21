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
var workers: Array = []   # [{name, inputs, result}]: the types of what a worker takes and returns (-1: none)
var input := -1           # the place of the player's input, which a script may set: -1 for none
var _workers := {}        # name: the worker's place
var _index := {}   # name: the type's place
var _owners := {}  # a local-fields type's place: the name of the type whose local fields they are


static func parse(text: String) -> PurrSchema:
	var json = JSON.parse_string(text)
	if typeof(json) != TYPE_DICTIONARY:
		return null
	var s := new()
	s.game = json.get("game", "")
	s.tick_rate = int(json.get("tickRate", 0))
	s.hash = json.get("hash", "")
	s.types = json.get("types", [])
	s.prefabs = json.get("prefabs", [])
	s.commands = json.get("commands", [])
	s.workers = json.get("workers", [])
	s.input = int(json.get("input", -1))
	for i in s.workers.size():
		s._workers[s.workers[i].get("name", "")] = i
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


## The place of the worker named `name`, -1 for none
func worker_named(name: String) -> int:
	return _workers.get(name, -1)


func worker_at(place: int) -> Dictionary:
	return workers[place] if place >= 0 and place < workers.size() else {}


func local_owner(name: String) -> String:
	return _owners.get(_index.get(name, -1), name)


## A value of the type `t` at `at` in `bytes`, as {field: value}
func decode(bytes: PackedByteArray, at: int, t: Dictionary) -> Dictionary:
	return _decode(bytes, at, t, null)


# PurrPacket already references this script. Keep the reverse link free of script dependencies.
func _decode(bytes: PackedByteArray, at: int, t: Dictionary, packet: RefCounted) -> Dictionary:
	var out := {}
	for f in t.get("fields", []):
		out[f.name] = _field(bytes, at + int(f.offset), f, packet)
	return out


## Purr's names of the values a command takes, as GDScript writes them
const GODOT_TYPES := {"float2": "Vector2", "float3": "Vector3", "float4": "Vector4", "int2": "Vector2i",
	"int3": "Vector3i", "quaternion": "Quaternion", "Entity": "a node of the match"}


## A command's bytes, or a worker's values', from what this machine's code passed, in its fields' order: its declared
## defaults, then each value written over its field, then what text, lists and maps hold (how many entries, each
## one's place and size, their bytes: purr_view_cmd_finish's layout, purr/embed_view.h). "" in `error` when every
## value fit; else which and what it takes. `entity_of` turns a node into its entity ({birth, lineage}), or {} where
## it has none.
func encode(t: Dictionary, values: Array, entity_of: Callable) -> Dictionary:
	var bytes := _at_defaults(t)
	var fields: Array = t.get("fields", [])
	if values.size() != fields.size():
		var names := []
		for f in fields:
			names.append("%s: %s" % [f.name, GODOT_TYPES.get(f.type, f.type)])
		return {"error": "takes %d value%s (%s), but %d %s passed" % [fields.size(), "" if fields.size() == 1 else "s",
			", ".join(names) if not names.is_empty() else "none", values.size(), "was" if values.size() == 1 else "were"]}
	var entries: Array = []
	for i in fields.size():
		var f: Dictionary = fields[i]
		var why := _put(bytes, int(f.offset), f, values[i], entity_of, entries)
		if why != "":
			return {"error": "`%s` %s, but got %s (%s)" % [f.name, why, var_to_str(values[i]), type_string(typeof(values[i]))]}
	if not entries.is_empty():
		var table := PackedByteArray()
		table.resize(4 + entries.size() * 8)
		table.encode_u32(0, entries.size())
		var tail := PackedByteArray()
		for i in entries.size():
			while tail.size() % 8 != 0:
				tail.append(0)
			table.encode_u32(4 + i * 8, tail.size())
			table.encode_u32(8 + i * 8, entries[i].size())
			tail.append_array(entries[i])
		bytes.append_array(table)
		bytes.append_array(tail)
	return {"bytes": bytes, "error": ""}


## The bytes of a value whose fields are given by name ({field: value}), each other one at its default: {bytes, error},
## as `encode` gives them. For the player's input, which holds no text, lists or maps
func encode_named(t: Dictionary, values: Dictionary) -> Dictionary:
	var bytes := _at_defaults(t)
	for f in t.get("fields", []):
		if not values.has(f.name):
			continue
		var v = values[f.name]
		var why := _put(bytes, int(f.offset), f, v, func(e): return e if typeof(e) == TYPE_DICTIONARY else {}, [])
		if why != "":
			return {"error": "`%s` %s, but got %s (%s)" % [f.name, why, var_to_str(v), type_string(typeof(v))]}
	return {"bytes": bytes, "error": ""}


## The bytes of a value made of `numbers`, in its fields' order; none where they aren't as many as it takes
func encode_numbers(t: Dictionary, numbers: PackedFloat32Array) -> PackedByteArray:
	var bytes := _at_defaults(t)
	var next := 0
	for f in t.get("fields", []):
		for k in maxi(int(f.get("dim", 1)), 1):
			if next >= numbers.size():
				return PackedByteArray()
			var at := int(f.offset) + k * 4
			match f.get("kind", ""):
				"float": bytes.encode_float(at, numbers[next])
				"int": bytes.encode_s32(at, int(numbers[next]))
				"bool": bytes.encode_u8(int(f.offset), 1 if numbers[next] != 0.0 else 0)
				_: return PackedByteArray()
			next += 1
	return bytes if next == numbers.size() else PackedByteArray()


## A value of `t` from whole numbers, a field's parts and a struct's fields in order, what's missing zero: the player's
## camera, which a float would round (notes/player-camera.md)
func encode_ints(t: Dictionary, numbers: PackedInt32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(int(t.get("size", 0)))
	_put_ints(bytes, 0, t, numbers, [0], 0)
	return bytes


func _put_ints(bytes: PackedByteArray, base: int, t: Dictionary, numbers: PackedInt32Array, next: Array, depth: int) -> void:
	for f in t.get("fields", []):
		var at := base + int(f.offset)
		match f.get("kind", ""):
			"struct":
				var ref := int(f.get("ref", -1))
				if ref >= 0 and ref < types.size() and depth < 8:
					_put_ints(bytes, at, types[ref], numbers, next, depth + 1)
			"int", "float", "bool":
				for k in maxi(int(f.get("dim", 1)), 1):
					var v: int = numbers[next[0]] if next[0] < numbers.size() else 0
					next[0] += 1
					match f.kind:
						"int": bytes.encode_s32(at + k * 4, v)
						"float": bytes.encode_float(at + k * 4, float(v))
						"bool": bytes.encode_u8(at, 1 if v != 0 else 0)


static func _at_defaults(t: Dictionary) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(int(t.get("size", 0)))
	var defaults: String = t.get("defaults", "")
	return defaults.hex_decode() if defaults.length() == bytes.size() * 2 and not bytes.is_empty() else bytes


## The packed arrays a list takes whole
const PACKED := [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_COLOR_ARRAY]
## What a list or a map holds, by its Purr name: [kind, dim, size], as a field of it would say
const ELEMENTS := {"int": ["int", 1, 4], "float": ["float", 1, 4], "bool": ["bool", 1, 1], "long": ["long", 1, 8],
	"double": ["double", 1, 8], "byte": ["byte", 1, 1], "string": ["text", 1, 8], "float2": ["float", 2, 8],
	"float3": ["float", 3, 12], "float4": ["float", 4, 16], "int2": ["int", 2, 8], "int3": ["int", 3, 12],
	"quaternion": ["plain", 1, 16], "Color": ["plain", 1, 16], "PlayerID": ["plain", 1, 4], "Entity": ["entity", 1, 16]}


## A field for one value of the type named `type`, as a list's element or a map's key or value: {} for a type that
## isn't a plain value or text
static func element(type: String) -> Dictionary:
	var e: Array = ELEMENTS.get(type, [])
	return {"name": "", "type": type, "kind": e[0], "dim": e[1], "size": e[2], "offset": 0} if not e.is_empty() else {}


## What `List<float>` holds ("float"), given "List<": "" for a type that isn't one
static func inner(type: String, opens: String) -> String:
	var plain := type.get_slice("#", 0)   # a layout's tag (`#map-order-2`) isn't its name
	return plain.substr(opens.length(), plain.length() - opens.length() - 1).strip_edges() if plain.begins_with(opens) and plain.ends_with(">") else ""


## What `Map<int, float>` is keyed by and holds (["int", "float"]): [] for a type that isn't one
static func pair(type: String) -> Array:
	var both := inner(type, "Map<")
	var depth := 0
	for i in both.length():
		var ch := both[i]
		if ch == "<":
			depth += 1
		elif ch == ">":
			depth -= 1
		elif ch == "," and depth == 0:
			return [both.substr(0, i).strip_edges(), both.substr(i + 1).strip_edges()]
	return []


# A list's elements' bytes where a packed array has them as the game does: one copy, no walk. Empty for any other.
func _whole(v, tv: int, ef: Dictionary) -> PackedByteArray:
	var fits := false
	match tv:
		TYPE_PACKED_FLOAT32_ARRAY: fits = ef.kind == "float" and ef.dim == 1
		TYPE_PACKED_INT32_ARRAY: fits = ef.kind == "int" and ef.dim == 1
		TYPE_PACKED_BYTE_ARRAY: fits = ef.kind == "byte"
		TYPE_PACKED_VECTOR2_ARRAY: fits = ef.kind == "float" and ef.dim == 2
		TYPE_PACKED_VECTOR3_ARRAY: fits = ef.kind == "float" and ef.dim == 3
		TYPE_PACKED_COLOR_ARRAY: fits = ef.type == "Color"
	if not fits:
		return PackedByteArray()
	var body: PackedByteArray = v.to_byte_array()
	# A Godot built with double precision keeps a vector's parts as doubles: those are walked
	return body if body.size() == v.size() * int(ef.size) else PackedByteArray()


# Text's bytes, a list's elements or a map's entries, kept after the values: its place there, counted from 1 (0: none)
func _add_entry(entries: Array, body: PackedByteArray) -> int:
	if body.is_empty():
		return 0
	entries.append(body)
	return entries.size()


func _put_handle(bytes: PackedByteArray, at: int, f: Dictionary, handle: int) -> void:
	for k in int(f.get("size", 4)):
		bytes[at + k] = 0
	bytes.encode_u32(at, handle)


# One value into its field; what it takes where it doesn't fit. Text, a list and a map go in `entries`, and the field
# holds which.
func _put(bytes: PackedByteArray, at: int, f: Dictionary, v, entity_of: Callable, entries: Array) -> String:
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
					return "is a 32-bit int"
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
				return "is a byte (0 to 255)"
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
					return "is a node in the match, and this one isn't simulated or is gone"
			elif v != null:
				return "is a node in the match or null"
			bytes.encode_u64(at, e.get("birth", 0))
			bytes.encode_u64(at + 8, e.get("lineage", 0))
		"text":
			if tv != TYPE_STRING and tv != TYPE_STRING_NAME:
				return "is a String"
			_put_handle(bytes, at, f, _add_entry(entries, String(v).to_utf8_buffer()))
		"list":
			var ef := element(inner(type, "List<"))
			if ef.is_empty():
				return "is a %s, which Godot can't pass" % type
			if tv != TYPE_ARRAY and not tv in PACKED:
				return "is an Array"
			var body := _whole(v, tv, ef)
			if body.is_empty() and v.size() > 0:
				var each := int(ef.size)
				body.resize(v.size() * each)
				body.fill(0)
				for i in v.size():
					var why := _put(body, i * each, ef, v[i], entity_of, entries)
					if why != "":
						return "holds values each of which %s ([%d] isn't)" % [why, i]
			_put_handle(bytes, at, f, _add_entry(entries, body))
		"map":
			var of := pair(type)
			var kf := element(of[0]) if of.size() == 2 else {}
			var vf := element(of[1]) if of.size() == 2 else {}
			if kf.is_empty() or vf.is_empty():
				return "is a %s, which Godot can't pass" % type
			if tv != TYPE_DICTIONARY:
				return "is a Dictionary"
			# Its entries as the game reads them: how many, the keys side by side to a multiple of 8, then the values
			var keys: Array = v.keys()
			var body := PackedByteArray()
			if not keys.is_empty():
				var keys_size := (keys.size() * int(kf.size) + 7) & ~7
				body.resize(8 + keys_size + keys.size() * int(vf.size))
				body.fill(0)
				body.encode_u32(0, keys.size())
				for i in keys.size():
					var why := _put(body, 8 + i * int(kf.size), kf, keys[i], entity_of, entries)
					if why != "":
						return "has keys each of which %s (%s isn't)" % [why, var_to_str(keys[i])]
					why = _put(body, 8 + keys_size + i * int(vf.size), vf, v[keys[i]], entity_of, entries)
					if why != "":
						return "has values each of which %s ([%s] isn't)" % [why, var_to_str(keys[i])]
			_put_handle(bytes, at, f, _add_entry(entries, body))
		_:
			if kind == "plain" and type == "PlayerID" and tv == TYPE_INT and v >= 0 and v <= 0xFFFFFFFF:
				bytes.encode_u32(at, v)
				return ""
			return "is a %s, which Godot can't pass" % type
	return ""


func _field(bytes: PackedByteArray, at: int, f: Dictionary, packet: RefCounted = null):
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
		"text":
			if packet != null:
				return packet._entry(bytes, bytes.decode_u32(at)).get_string_from_utf8()
		"list":
			# Array[int] can lower to player places. Both layouts store four bytes per element.
			var type: String = f.get("type", "")
			if packet != null and (type == "List<int>" or type == "List<PlayerID>"):
				var body: PackedByteArray = packet._entry(bytes, bytes.decode_u32(at))
				return body.to_int32_array() if body.size() % 4 == 0 else PackedInt32Array()
		"struct":
			var ref := int(f.get("ref", -1))
			if ref >= 0 and ref < types.size():
				return _decode(bytes, at, types[ref], packet)
		"plain":
			match f.get("type", ""):
				"PlayerID":
					return bytes.decode_u32(at)
				"quaternion":
					return Quaternion(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
				"Color":
					if int(f.get("size", 0)) == 16:
						return Color(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
	# Without a packet handles stay raw, as do unsupported containers and plain values
	return bytes.slice(at, at + int(f.get("size", 0)))
