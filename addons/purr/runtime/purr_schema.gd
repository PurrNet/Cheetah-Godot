## The game's schema (purr_embed_schema's JSON, purr/embed_game.h): its types as its C lays them out, which are the
## view packet's and the commands'. Turns a value's bytes into a Dictionary of Godot values by the field names, and
## back for a command.
class_name PurrSchema
extends RefCounted

var game := ""
var tick_rate := 0
var hash := ""
var types: Array = []:
	set(value):
		types = value
		_index_types()
var prefabs: Array = []
var commands: Array = []
var workers: Array = []   # [{name, inputs, result}]: the types of what a worker takes and returns (-1: none)
var input := -1           # the place of the player's input, which a script may set: -1 for none
var _workers := {}        # name: the worker's place
var _index := {}   # name: the type's place
var _owners := {}  # a local-fields type's place: the name of the type whose local fields they are
var _enums := {}   # name: how many bytes one is kept in
var _entries := {} # a type's name: a field of one of it (`entry`)


static func parse(text: String) -> PurrSchema:
	var json = JSON.parse_string(text)
	if typeof(json) != TYPE_DICTIONARY:
		return null
	var s := new()
	s.game = json.get("game", "")
	s.tick_rate = int(json.get("tickRate", 0))
	s.hash = json.get("hash", "")
	for e in json.get("enums", []):
		s._enums[e.get("name", "")] = int(e.get("size", 4))
	s.types = json.get("types", [])
	s.prefabs = json.get("prefabs", [])
	s.commands = json.get("commands", [])
	s.workers = json.get("workers", [])
	s.input = int(json.get("input", -1))
	for i in s.workers.size():
		s._workers[s.workers[i].get("name", "")] = i
	return s


func _index_types() -> void:
	_index = {}
	_owners = {}
	_entries = {}
	for i in types.size():
		var t: Dictionary = types[i]
		_index[t.get("name", "")] = i
		var local := int(t.get("local", -1))
		if local >= 0:
			_owners[local] = t.get("name", "")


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


## How the lists of a value are given: an Array each, or where Godot has a packed array of what one holds, that (WHOLE).
## A list of bools is an Array still, as its bytes say nothing of what they are, but for who knows (BOOLS). OWN: only
## a field that is itself a list, not one within a struct or a map, which is how a node's fields are given. As the
## extension's decode_field_variant has them (extension/purr_godot.c), whose values these are.
enum { ARRAYS = 0, WHOLE = 1, BOOLS = 2, OWN = 4 }


## A value of the type `t` at `at` in `bytes`, as {field: value}. Text, lists and maps are in the packet the value came
## in, and without it are the bytes that say where.
func decode(bytes: PackedByteArray, at: int, t: Dictionary) -> Dictionary:
	return _decode(bytes, at, t, null)


# PurrPacket already references this script. Keep the reverse link free of script dependencies.
func _decode(bytes: PackedByteArray, at: int, t: Dictionary, packet: RefCounted, lists := ARRAYS, depth := 0) -> Dictionary:
	var out := {}
	for f: Dictionary in t.get("fields", []):
		out[f.name] = _field(bytes, at + int(f.offset), f, packet, lists, depth)
	return out


## Purr's names of the values a command takes, as GDScript writes them
const GODOT_TYPES := {"float2": "Vector2", "float3": "Vector3", "float4": "Vector4", "int2": "Vector2i",
	"int3": "Vector3i", "int4": "Vector4i", "quaternion": "Quaternion", "string": "String", "Entity": "a node of the match"}


## A command's bytes, or a worker's values', from what this machine's code passed, in its fields' order: its declared
## defaults, then each value written over its field, then what text, lists and maps hold (how many entries, each
## one's place and size, their bytes: purr_view_cmd_finish's layout, purr/embed_view.h). "" in `error` when every
## value fit; else which and what it takes. A node is its entity: {birth, lineage}, or null for none.
func encode(t: Dictionary, values: Array) -> Dictionary:
	var bytes := _at_defaults(t)
	var fields: Array = t.get("fields", [])
	if values.size() != fields.size():
		var names := []
		for f in fields:
			names.append("%s: %s" % [f.name, GODOT_TYPES.get(f.type, f.type)])
		return {"error": "takes %d value%s (%s), but %d %s passed" % [fields.size(), "" if fields.size() == 1 else "s",
			", ".join(names) if not names.is_empty() else "none", values.size(), "was" if values.size() == 1 else "were"]}
	var entries: Array = []
	var command: bool = t.get("kind", "") == "command"
	for i in fields.size():
		var f: Dictionary = fields[i]
		var why := _uncommanded(f, values[i]) if command else ""
		if command and values[i] == null and _is_apart(f):
			why = "can't be null in a command"
		if why == "":
			why = _put(bytes, int(f.offset), f, values[i], entries, 0)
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
		var why := _put(bytes, int(f.offset), f, v, [], 0)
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


# What a field is read and written as. Its schema's words for it are looked at once (_code_of), as a number is compared
# faster than a word
enum { BYTES, FLOAT, FLOAT2, FLOAT3, FLOAT4, QUATERNION, COLOR, INT, INT2, INT3, INT4, LONG, DOUBLE, BYTE, SHORT, BOOL,
	PLAYER, ENTITY, TEXT, STRUCT, LIST, MAP, SET }
## Those of several numbers: [the type Godot has them as, its name, how many]
const PARTS := {FLOAT2: [TYPE_VECTOR2, "Vector2", 2], FLOAT3: [TYPE_VECTOR3, "Vector3", 3], FLOAT4: [TYPE_VECTOR4, "Vector4", 4],
	QUATERNION: [TYPE_QUATERNION, "Quaternion", 4], COLOR: [TYPE_COLOR, "Color", 4],
	INT2: [TYPE_VECTOR2I, "Vector2i", 2], INT3: [TYPE_VECTOR3I, "Vector3i", 3], INT4: [TYPE_VECTOR4I, "Vector4i", 4]}
## The packed array whose bytes are a list's of them
const PACKED_AS := {FLOAT: TYPE_PACKED_FLOAT32_ARRAY, DOUBLE: TYPE_PACKED_FLOAT64_ARRAY, INT: TYPE_PACKED_INT32_ARRAY,
	LONG: TYPE_PACKED_INT64_ARRAY, BYTE: TYPE_PACKED_BYTE_ARRAY, FLOAT2: TYPE_PACKED_VECTOR2_ARRAY,
	FLOAT3: TYPE_PACKED_VECTOR3_ARRAY, FLOAT4: TYPE_PACKED_VECTOR4_ARRAY, COLOR: TYPE_PACKED_COLOR_ARRAY}
## What a list or a map holds, by its Purr name: [kind, dim, size], as a field of it would say
const ELEMENTS := {"int": ["int", 1, 4], "float": ["float", 1, 4], "bool": ["bool", 1, 1], "long": ["long", 1, 8],
	"double": ["double", 1, 8], "byte": ["byte", 1, 1], "string": ["text", 1, 8], "float2": ["float", 2, 8],
	"float3": ["float", 3, 12], "float4": ["float", 4, 16], "int2": ["int", 2, 8], "int3": ["int", 3, 12],
	"int4": ["int", 4, 16], "quaternion": ["plain", 1, 16], "Color": ["plain", 1, 16], "PlayerID": ["plain", 1, 4],
	"Entity": ["entity", 1, 16]}
const NESTED := 16   # How deep a value within a value is read and written


## A field for one value of the type named `type`, as a list's element, a set's or a map's key or value is: {} for a type
## the schema hasn't
func entry(type: String) -> Dictionary:
	if _entries.has(type):
		return _entries[type]
	var said: Array = ELEMENTS.get(type, [])
	var ref := -1
	if not said.is_empty():
		pass
	elif type.begins_with("Entity<"):
		said = ["entity", 1, 16]
	elif type.begins_with("List<"):
		said = ["list", 1, 8]
	elif type.begins_with("Map<") or type.begins_with("Set<"):
		said = ["map", 1, 32]
	elif _enums.has(type):
		said = ["enum", 1, _enums[type]]
	elif _index.has(type):
		ref = _index[type]
		said = ["struct", 1, int(types[ref].get("size", 0))]
	var f := {}
	if not said.is_empty():
		f = {"name": "", "type": type, "kind": said[0], "dim": said[1], "size": said[2], "ref": ref, "offset": 0}
	_entries[type] = f
	return f


# What `f` is read as, kept on it, with what a list holds (`holds`), and what a map or a set is by (`by`) and holds
func _code_of(f: Dictionary) -> int:
	var type: String = f.get("type", "")
	var size := int(f.get("size", 0))
	var wide := clampi(int(f.get("dim", 1)), 1, 4) - 1
	var code := BYTES
	match f.get("kind", ""):
		"float": code = QUATERNION if type == "quaternion" else [FLOAT, FLOAT2, FLOAT3, FLOAT4][wide]
		"int": code = [INT, INT2, INT3, INT4][wide]
		"enum": code = BYTE if size == 1 else (SHORT if size == 2 else INT)
		"long": code = LONG
		"double": code = DOUBLE
		"byte": code = BYTE
		"bool": code = BOOL
		"entity": code = ENTITY
		"text": code = TEXT
		"struct":
			if int(f.get("ref", -1)) >= 0 and int(f.get("ref", -1)) < types.size():
				code = STRUCT
		"list":
			code = LIST
			var ref := int(f.get("ref", -1))
			# The list says the struct it is of, and how long one of what it holds is
			var holds: Dictionary = entry(inner(type, "List<")).duplicate() if ref < 0 or ref >= types.size() \
				else {"name": "", "type": types[ref].get("name", ""), "kind": "struct", "size": types[ref].get("size", 0), "ref": ref}
			if int(f.get("element", 0)) > 0:
				holds.size = int(f.element)
			_code_of(holds)
			f.holds = holds
		"map":
			var of := pair(type) if type.begins_with("Map<") else [inner(type, "Set<")]
			f.by = entry(of[0]) if not of.is_empty() else {}
			f.holds = entry(of[1]) if of.size() == 2 else {}
			_code_of(f.by)
			_code_of(f.holds)
			code = SET if type.begins_with("Set<") else MAP
		"plain":
			match type:
				"PlayerID": code = PLAYER
				"quaternion": code = QUATERNION
				"Color": code = COLOR if size == 16 else BYTES
	f.code = code
	return code


# Whether a value of `f` says only where in its packet what it holds is: text, a list, a map or a set, or a struct with one
func _is_apart(f: Dictionary) -> bool:
	var code: int = f.get("code", -1)
	if code < 0:
		code = _code_of(f)
	if code == STRUCT:
		return types[int(f.ref)].get("fields", []).any(_is_apart)
	return code == TEXT or code == LIST or code == MAP or code == SET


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


# Whether `f` is a list of what Godot has a packed array of, or of bools
func _is_plain_list(f: Dictionary) -> bool:
	return (f.code if f.has("code") else _code_of(f)) == LIST and (PACKED_AS.has(f.holds.code) or f.holds.code == BOOL)


## What says a value of `t` is as it was, for each field of it: [the field, its name, BY_VALUE, BY_ENTRY or BY_PARTS].
## BY_VALUE, its own bytes; BY_ENTRY, those it names in its packet (text, a list or a map of plain values); BY_PARTS,
## all that is reached through it, as its entry names others by numbers that are another packet's too. A type with none
## but the first is `whole`: the same bytes are the same value.
enum { BY_VALUE, BY_ENTRY, BY_PARTS }


func _told_by(t: Dictionary) -> Array:
	if not t.has("told_by"):
		var made := []
		for f: Dictionary in t.get("fields", []):
			var by := BY_VALUE
			if _is_apart(f):
				by = BY_PARTS if f.code == STRUCT or _is_apart(f.get("holds", {})) or _is_apart(f.get("by", {})) else BY_ENTRY
			made.append([f, StringName(f.name), by])
		t.told_by = made
		t.whole = made.all(func(told: Array) -> bool: return told[2] == BY_VALUE)
	return t.told_by


# Text's bytes, a list's elements or a map's entries, kept after the values, and its place there, counted from 1, in the
# field that names it. 0, which is how it is given, for none.
func _put_entry(bytes: PackedByteArray, at: int, f: Dictionary, entries: Array, body: PackedByteArray) -> void:
	for k in range(4, int(f.get("size", 4))):
		bytes[at + k] = 0
	if not body.is_empty():
		entries.append(body)
	bytes.encode_u32(at, entries.size() if not body.is_empty() else 0)


# What a command can't have of what a value may hold: a map or a set, and text and lists within a list. The game reads no
# such command (purr_embed_command), and "" is for a value it reads.
func _uncommanded(f: Dictionary, v) -> String:
	if not _is_apart(f):
		return ""
	if f.code == STRUCT:
		for g: Dictionary in types[int(f.ref)].fields:
			var why := _uncommanded(g, v.get(g.name)) if v is Dictionary else ""
			if why != "":
				return "has a `%s` that %s" % [g.name, why]
	elif f.code != TEXT and (f.code != LIST or _is_apart(f.holds)) and typeof(v) >= TYPE_DICTIONARY and not v.is_empty():
		return "is a %s, which a command can't send. Send lists of plain values, and text by itself" % f.type
	return ""


# One value into its field: "" or what it takes, where the value isn't that. What text, a list and a map hold goes in
# `entries`, and the field says which. The extension's nest_put (extension/purr_godot.c) takes the same values.
func _put(bytes: PackedByteArray, at: int, f: Dictionary, v, entries: Array, depth: int) -> String:
	var tv := typeof(v)
	var code: int = f.get("code", -1)
	if code < 0:
		code = _code_of(f)
	match code:
		FLOAT, DOUBLE:
			if tv != TYPE_FLOAT and tv != TYPE_INT:
				return "is a float"
			if code == FLOAT:
				bytes.encode_float(at, v)
			else:
				bytes.encode_double(at, v)
		FLOAT2, FLOAT3, FLOAT4, QUATERNION, COLOR:
			var parts: Array = PARTS[code]
			if tv != parts[0]:
				return "is a %s" % parts[1]
			for k: int in parts[2]:
				bytes.encode_float(at + k * 4, v[k])
		INT2, INT3, INT4:
			var parts: Array = PARTS[code]
			if tv != parts[0]:
				return "is a %s" % parts[1]
			for k: int in parts[2]:
				bytes.encode_s32(at + k * 4, v[k])
		INT:
			if tv != TYPE_INT:
				return "is an int"
			if v < -2147483648 or v > 2147483647:
				return "is a 32-bit int"
			bytes.encode_s32(at, v)
		LONG:
			if tv != TYPE_INT:
				return "is an int"
			bytes.encode_s64(at, v)
		BYTE:
			if tv != TYPE_INT or v < 0 or v > 255:
				return "is a byte (0 to 255)"
			bytes.encode_u8(at, v)
		SHORT:
			if tv != TYPE_INT or v < 0 or v > 65535:
				return "is an int from 0 to 65535"
			bytes.encode_u16(at, v)
		BOOL:
			if tv != TYPE_BOOL:
				return "is a bool"
			bytes.encode_u8(at, 1 if v else 0)
		PLAYER:
			if tv != TYPE_INT or v < 0 or v > 0xFFFFFFFF:
				return "is a player's number"
			bytes.encode_u32(at, v)
		ENTITY:
			if v != null and (tv != TYPE_DICTIONARY or typeof(v.get("birth")) != TYPE_INT or typeof(v.get("lineage")) != TYPE_INT):
				return "is a node in the match or null"
			bytes.encode_u64(at, v.birth if v != null else 0)
			bytes.encode_u64(at + 8, v.lineage if v != null else 0)
		TEXT:
			if v != null and tv != TYPE_STRING and tv != TYPE_STRING_NAME:
				return "is a String"
			_put_entry(bytes, at, f, entries, String(v).to_utf8_buffer() if v != null else PackedByteArray())
		STRUCT:
			return _put_struct(bytes, at, types[int(f.ref)], v, entries, depth)
		LIST, MAP, SET:
			var body := PackedByteArray()
			var why := _put_held(body, f, v, entries, depth) if v != null else ""
			if why != "":
				return why
			_put_entry(bytes, at, f, entries, body)
		_:
			return "is a %s, which Godot can't pass" % f.get("type", "")
	return ""


func _put_struct(bytes: PackedByteArray, at: int, t: Dictionary, v, entries: Array, depth: int) -> String:
	var fields: Array = t.get("fields", [])
	var name: String = t.get("name", "")
	if depth >= NESTED:
		return "is a %s within %d others, which Godot can't pass" % [name, NESTED]
	# A `T?` is kept as its value and whether it's there: null, or the value itself
	if name.ends_with("?") and fields.size() == 2 and fields[0].name == "value" and fields[1].name == "ok":
		for k in int(t.size):
			bytes[at + k] = 0
		if v == null:
			return ""
		bytes[at + int(fields[1].offset)] = 1
		return _put(bytes, at + int(fields[0].offset), fields[0], v, entries, depth + 1)
	if typeof(v) != TYPE_DICTIONARY:
		return "is a Dictionary with the fields of `%s`" % name
	for f: Dictionary in fields:
		if not v.has(f.name):
			return "is a Dictionary with each field of `%s` (`%s` is missing)" % [name, f.name]
		var why := _put(bytes, at + int(f.offset), f, v[f.name], entries, depth + 1)
		if why != "":
			return "has a `%s` that %s" % [f.name, why]
	return ""


# What a list, a map or a set holds, into `body`: its elements side by side, or its entries as the game reads them (how
# many, the keys side by side to a multiple of 8, then a map's values). Empty for none.
func _put_held(body: PackedByteArray, f: Dictionary, v, entries: Array, depth: int) -> String:
	var tv := typeof(v)
	var holds: Dictionary = f.holds
	if depth >= NESTED:
		return "is a %s, which Godot can't pass" % f.type
	if (tv != TYPE_DICTIONARY) if f.code == MAP else (tv < TYPE_ARRAY):
		return "is a Dictionary" if f.code == MAP else "is an Array"
	if v.is_empty():
		return ""
	if f.code == LIST:
		var each := int(holds.size)
		if PACKED_AS.get(holds.code) == tv:   # The same bytes: one copy, and no walk
			var whole: PackedByteArray = v if tv == TYPE_PACKED_BYTE_ARRAY else v.to_byte_array()
			if whole.size() == v.size() * each:   # A Godot of double precision keeps a vector's parts as doubles
				body.append_array(whole)
				return ""
		body.resize(v.size() * each)
		body.fill(0)
		return _put_each(body, 0, holds, v, "holds values", entries, depth)
	var keys: Array = v.keys() if f.code == MAP else Array(v)
	var keys_size := (keys.size() * int(f.by.size) + 7) & ~7
	body.resize(8 + keys_size + (keys.size() * int(holds.size) if f.code == MAP else 0))
	body.fill(0)
	body.encode_u32(0, keys.size())
	var why := _put_each(body, 8, f.by, keys, "has keys" if f.code == MAP else "holds values", entries, depth)
	return why if why != "" or f.code == SET else _put_each(body, 8 + keys_size, holds, v.values(), "has values", entries, depth)


func _put_each(body: PackedByteArray, at: int, f: Dictionary, values, said: String, entries: Array, depth: int) -> String:
	var each := int(f.size)
	for i in values.size():
		var why := _put(body, at + i * each, f, values[i], entries, depth + 1)
		if why != "":
			return "%s each of which %s ([%d] isn't)" % [said, why, i]
	return ""


# The value of `f` at `at` in `bytes`: a packet's, or what one of its lists or maps holds
func _field(bytes: PackedByteArray, at: int, f: Dictionary, packet: RefCounted = null, lists := ARRAYS, depth := 0) -> Variant:
	var code: int = f.get("code", -1)
	if code < 0:
		code = _code_of(f)
	match code:
		FLOAT:
			return bytes.decode_float(at)
		INT:
			return bytes.decode_s32(at)
		BOOL:
			return bytes.decode_u8(at) != 0
		FLOAT3:
			return Vector3(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8))
		QUATERNION:
			return Quaternion(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
		FLOAT2:
			return Vector2(bytes.decode_float(at), bytes.decode_float(at + 4))
		FLOAT4:
			return Vector4(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
		COLOR:
			return Color(bytes.decode_float(at), bytes.decode_float(at + 4), bytes.decode_float(at + 8), bytes.decode_float(at + 12))
		ENTITY:
			return {"birth": bytes.decode_u64(at), "lineage": bytes.decode_u64(at + 8)}
		PLAYER:
			return bytes.decode_u32(at)
		BYTE:
			return bytes.decode_u8(at)
		SHORT:
			return bytes.decode_u16(at)
		LONG:
			return bytes.decode_s64(at)
		DOUBLE:
			return bytes.decode_double(at)
		INT2:
			return Vector2i(bytes.decode_s32(at), bytes.decode_s32(at + 4))
		INT3:
			return Vector3i(bytes.decode_s32(at), bytes.decode_s32(at + 4), bytes.decode_s32(at + 8))
		INT4:
			return Vector4i(bytes.decode_s32(at), bytes.decode_s32(at + 4), bytes.decode_s32(at + 8), bytes.decode_s32(at + 12))
		STRUCT:
			if depth < NESTED:
				return _decode(bytes, at, types[int(f.ref)], packet, ARRAYS if lists & OWN else lists, depth + 1)
		TEXT:
			if packet != null:
				return packet._entry(bytes.decode_u32(at)).get_string_from_utf8()
		LIST, MAP, SET:
			if packet != null:
				var body: PackedByteArray = packet._entry(bytes.decode_u32(at)) if depth < NESTED else PackedByteArray()
				if code == LIST:
					return _list(body, f.holds, packet, lists & ~OWN, depth)
				return _held(body, f, packet, ARRAYS if lists & OWN else lists, depth)
	return bytes.slice(at, at + int(f.get("size", 0)))


# A list's elements, side by side in `body`
func _list(body: PackedByteArray, f: Dictionary, packet: RefCounted, lists: int, depth: int) -> Variant:
	var each := int(f.get("size", 0))
	if each <= 0 or body.size() % each != 0:
		body = PackedByteArray()
	var whole = null   # What Godot makes in one copy
	match f.code:
		FLOAT: whole = body.to_float32_array()
		INT: whole = body.to_int32_array()
		FLOAT2: whole = body.to_vector2_array()
		FLOAT3: whole = body.to_vector3_array()
		FLOAT4: whole = body.to_vector4_array()
		COLOR: whole = body.to_color_array()
		LONG: whole = body.to_int64_array()
		DOUBLE: whole = body.to_float64_array()
		BYTE: whole = body
		BOOL: whole = body if lists & BOOLS else null
	if whole != null:
		return whole if lists & WHOLE else Array(whole)
	@warning_ignore("integer_division")
	return _each(body, 0, body.size() / maxi(each, 1), f, packet, lists, depth)


# A map's entries as a Dictionary, in the order they were added, and a set's as an Array
func _held(body: PackedByteArray, f: Dictionary, packet: RefCounted, lists: int, depth: int) -> Variant:
	var by: Dictionary = f.by
	var holds: Dictionary = f.holds
	var size := int(by.get("size", 0))   # 0 for a type the schema hasn't, whose values aren't known
	var count := body.decode_u32(0) if body.size() >= 8 and size > 0 else 0
	if count == 0:
		return [] if f.code == SET else {}
	if f.code == SET:
		@warning_ignore("integer_division")
		return _each(body, 8, mini(count, (body.size() - 8) / size), by, packet, lists, depth)
	var out := {}
	var value := int(holds.get("size", 0))
	var values := 8 + ((count * size + 7) & ~7)
	if value > 0 and values <= body.size():
		@warning_ignore("integer_division")
		for i in mini(count, (body.size() - values) / value):
			out[_field(body, 8 + i * size, by, packet, lists, depth + 1)] = _field(body, values + i * value, holds, packet, lists, depth + 1)
	return out


func _each(body: PackedByteArray, at: int, count: int, f: Dictionary, packet: RefCounted, lists: int, depth: int) -> Array:
	var out := []
	out.resize(count)
	var each := int(f.get("size", 0))
	for i in count:
		out[i] = _field(body, at + i * each, f, packet, lists, depth + 1)
	return out
