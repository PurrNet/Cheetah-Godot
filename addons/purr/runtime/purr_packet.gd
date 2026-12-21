## A frame's view packet (purr/embed_game.h), read by the game's schema: each entity with its components' values as
## Godot's (float3 a Vector3, quaternion a Quaternion), keyed by the schema's names. Read once a frame by PurrRunner.
class_name PurrPacket
extends RefCounted

const MAGIC := 0x56444954 # "TIDV"
const VERSION := 6
const HEADER := 48
const ENTITY := 32
const SECTION := 24
const NONE := 0xFFFFFFFF
const COMPONENT := 1
const SINGLETON := 2
const COMPONENT_LOCAL := 3
const SINGLETON_LOCAL := 4
const STRINGS := 5
const EVENTS := 6
const EVENT := 40               # an EVENTS record's header
const HEARD_PREDICTED := 1      # an event's flag: heard as this machine ran the tick
const HEARD_VERIFIED := 2       # ...and once the server confirmed the tick

## The tick shown and the one the server confirmed, and how far the frame is between two ticks
var tick: int
var verified_tick: int
var alpha: float
var in_match: bool
var _lazy_sim: Object = null
var _lazy_schema: PurrSchema = null
var _materialized := true
var _entities: Array[Dictionary] = []
var _singletons: Dictionary = {}
var _events: Array[Dictionary] = []
var _strings_at := -1
## [{birth, lineage, flags, prefab, parent, components: {name: {field: value}}}]
var entities: Array[Dictionary]:
	get:
		_materialize()
		return _entities
	set(value):
		_materialized = true
		_entities = value
## {name: {field: value}}
var singletons: Dictionary:
	get:
		_materialize()
		return _singletons
	set(value):
		_materialized = true
		_singletons = value
## The match's events this machine heard since the last packet, in the order heard:
## [{name, flags, tick, birth, lineage (the entity it was sent to; zeros: the world), fields: {field: value}}]
var events: Array[Dictionary]:
	get:
		_materialize()
		return _events
	set(value):
		_materialized = true
		_events = value
## Why the packet couldn't be read, "" when it was
var error := ""


## Updates header fields cheaply from the C view-step diff without decoding full entity Dictionaries until accessed.
func _set_header(sim: Object, sc: PurrSchema, p_tick: int, p_verified: int, p_alpha: float, p_in_match: bool) -> void:
	tick = p_tick
	verified_tick = p_verified
	alpha = p_alpha
	in_match = p_in_match
	error = ""
	_lazy_sim = sim
	_lazy_schema = sc
	_materialized = false


func _materialize() -> void:
	if _materialized:
		return
	_materialized = true
	_entities = []
	_singletons = {}
	_events = []
	if _lazy_sim != null and _lazy_schema != null and _lazy_sim.is_running():
		var full := read(_lazy_sim.view(), _lazy_schema)
		_entities = full._entities
		_singletons = full._singletons
		_events = full._events
		error = full.error


static func read(bytes: PackedByteArray, schema: PurrSchema) -> PurrPacket:
	var p := new()
	if bytes.is_empty():
		return p
	if bytes.size() < HEADER or bytes.decode_u32(0) != MAGIC:
		p.error = "Purr: the game sent invalid view data. Build the game again."
		return p
	if bytes.decode_u32(4) != VERSION:
		p.error = "Purr: the game sends view data version %d, and this addon reads %d. Update the addon and build the game again." % [bytes.decode_u32(4), VERSION]
		return p
	p.in_match = (bytes.decode_u32(20) & 1) != 0
	p.tick = bytes.decode_u32(24)
	p.verified_tick = bytes.decode_u32(28)
	p.alpha = bytes.decode_float(32)
	var count := bytes.decode_u32(36)
	var sections := bytes.decode_u32(40)
	if HEADER + count * ENTITY > bytes.size():
		p.error = "Purr: the view data is too short for its %d entities. Build the game again." % count
		return p
	p.entities.resize(count)
	for i in count:
		var at := HEADER + i * ENTITY
		p.entities[i] = {
			"birth": bytes.decode_u64(at), "lineage": bytes.decode_u64(at + 8), "flags": bytes.decode_u32(at + 16),
			"prefab": bytes.decode_u32(at + 20), "parent": bytes.decode_u32(at + 24), "components": {},
		}
	var at := _align8(HEADER + count * ENTITY)
	for s in sections:
		if at + SECTION > bytes.size():
			p.error = "Purr: the view data ends inside section %d. Build the game again." % s
			return p
		var kind := bytes.decode_u32(at)
		var type := bytes.decode_u32(at + 4)
		var n := bytes.decode_u32(at + 8)
		var stride := bytes.decode_u32(at + 12)
		var size := bytes.decode_u32(at + 16)
		var body := at + SECTION
		var t: Dictionary = schema.type_at(type)
		if kind == COMPONENT or kind == COMPONENT_LOCAL:
			var values := _align8(body + n * 4)
			for r in n:
				var row := bytes.decode_u32(body + r * 4)
				if row < count and not t.is_empty():
					var into: Dictionary = p.entities[row].components
					var name: String = _owner_name(schema, t, kind)
					var value := schema._decode(bytes, values + r * stride, t, p)
					if into.has(name):
						into[name].merge(value, true)
					else:
						into[name] = value
		elif (kind == SINGLETON or kind == SINGLETON_LOCAL) and not t.is_empty():
			var name: String = _owner_name(schema, t, kind)
			var value := schema._decode(bytes, body, t, p)
			if p.singletons.has(name):
				p.singletons[name].merge(value, true)
			else:
				p.singletons[name] = value
		elif kind == STRINGS:
			p._strings_at = at
		elif kind == EVENTS:
			var r := body
			for i in n:
				if r + EVENT > body + size:
					p.error = "Purr: the view data ends inside event %d. Build the game again." % i
					return p
				var record := bytes.decode_u32(r)
				var et: Dictionary = schema.type_at(bytes.decode_u32(r + 4))
				if not et.is_empty():
					p.events.append({"name": et.get("name", ""), "flags": bytes.decode_u32(r + 8),
						"tick": bytes.decode_u32(r + 12), "birth": bytes.decode_u64(r + 16),
						"lineage": bytes.decode_u64(r + 24), "fields": schema._decode(bytes, r + EVENT, et, p)})
				if record < EVENT:
					p.error = "Purr: the view data has an event of only %d bytes. Build the game again." % record
					return p
				r += record
		at = _align8(body + size)
	return p


## What a worker returned (PurrWebSimulation.work_result): its result's packet has one singleton, of the worker's
## result type, whose `value` it is. [whether it could be read, the value]: text a String, a map a Dictionary, a list
## an Array, or a packed array where Godot has one of its elements.
static func read_result(bytes: PackedByteArray, schema: PurrSchema) -> Array:
	if schema == null or bytes.size() < HEADER or bytes.decode_u32(0) != MAGIC or bytes.decode_u32(4) != VERSION:
		return [false, null]
	var p := new()
	var field := {}
	var value_at := -1
	var at := _align8(HEADER + bytes.decode_u32(36) * ENTITY)
	for s in bytes.decode_u32(40):
		if at + SECTION > bytes.size():
			return [false, null]
		var kind := bytes.decode_u32(at)
		if kind == STRINGS:
			p._strings_at = at
		elif kind == SINGLETON and value_at < 0:
			var t: Dictionary = schema.type_at(bytes.decode_u32(at + 4))
			if t.get("kind", "") == "work":
				for f in t.get("fields", []):
					if f.name == "value" and at + SECTION + int(f.offset) + int(f.size) <= bytes.size():
						field = f
						value_at = at + SECTION + int(f.offset)
		at = _align8(at + SECTION + bytes.decode_u32(at + 16))
	if value_at < 0:
		return [false, null]
	return [true, p._value(bytes, bytes, value_at, field, schema, 0)]


# A value at `at` in `from` (the packet, or an entry of its STRINGS), whole: what text, a list and a map hold is in
# the packet's STRINGS, by the handle the field has
func _value(bytes: PackedByteArray, from: PackedByteArray, at: int, f: Dictionary, schema: PurrSchema, depth: int) -> Variant:
	var kind: String = f.get("kind", "")
	if kind != "text" and kind != "list" and kind != "map":
		return schema._field(from, at, f)
	var body := _entry(bytes, from.decode_u32(at)) if depth < 16 else PackedByteArray()
	if kind == "text":
		return body.get_string_from_utf8()
	var type: String = f.get("type", "")
	if kind == "list":
		var ef := PurrSchema.element(PurrSchema.inner(type, "List<"))
		if ef.is_empty():
			return []
		# Numbers in one copy, as the packed array Godot has of them
		if ef.kind == "float" and ef.dim == 1:
			return body.to_float32_array()
		if ef.kind == "int" and ef.dim == 1:
			return body.to_int32_array()
		return _each(bytes, body, ef, schema, depth)
	var out := {}
	var of := PurrSchema.pair(type)
	var kf := PurrSchema.element(of[0]) if of.size() == 2 else {}
	var vf := PurrSchema.element(of[1]) if of.size() == 2 else {}
	if kf.is_empty() or vf.is_empty() or body.size() < 8:
		return out
	var count := body.decode_u32(0)
	var keys_size := (count * int(kf.size) + 7) & ~7
	if 8 + keys_size + count * int(vf.size) > body.size():
		return out
	for i in count:
		out[_value(bytes, body, 8 + i * int(kf.size), kf, schema, depth + 1)] = _value(bytes, body, 8 + keys_size + i * int(vf.size), vf, schema, depth + 1)
	return out


# A list's elements, one at a time
func _each(bytes: PackedByteArray, body: PackedByteArray, ef: Dictionary, schema: PurrSchema, depth: int) -> Array:
	var out := []
	var each := int(ef.size)
	@warning_ignore("integer_division")
	out.resize(body.size() / each)
	for i in out.size():
		out[i] = _value(bytes, body, i * each, ef, schema, depth + 1)
	return out


# The writer appends STRINGS after the values that reference it. Locate it once on the first
# nonzero handle, so frames without payloads need no extra section walk.
func _entry(bytes: PackedByteArray, handle: int) -> PackedByteArray:
	if handle <= 0:
		return PackedByteArray()
	if _strings_at == -1:
		_strings_at = -2 # No table unless found below.
		var at := _align8(HEADER + bytes.decode_u32(36) * ENTITY)
		for i in bytes.decode_u32(40):
			if at + SECTION > bytes.size():
				break
			if bytes.decode_u32(at) == STRINGS:
				_strings_at = at
				break
			at = _align8(at + SECTION + bytes.decode_u32(at + 16))
	if _strings_at < 0:
		return PackedByteArray()
	var count := bytes.decode_u32(_strings_at + 8)
	var size := bytes.decode_u32(_strings_at + 16)
	var body := _strings_at + SECTION
	if handle > count or count * 8 > size or body + size > bytes.size():
		return PackedByteArray()
	var at := body + (handle - 1) * 8
	var start := body + count * 8 + bytes.decode_u32(at)
	var end := start + bytes.decode_u32(at + 4)
	return bytes.slice(start, end) if end <= body + size else PackedByteArray()


## A section of local fields names the component or singleton they're of
static func _owner_name(schema: PurrSchema, t: Dictionary, kind: int) -> String:
	if kind == COMPONENT_LOCAL or kind == SINGLETON_LOCAL:
		return schema.local_owner(t.get("name", ""))
	return t.get("name", "")


static func _align8(n: int) -> int:
	return (n + 7) & ~7
