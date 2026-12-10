## A simulated function's body lowered to Purr (PurrLower's): its statements and expressions, typed, with what they
## need of the entity and the match gathered as parameters (Needs). Each expression lowers to [Purr text, type]: a
## GDScript value type's name (int, float, Vector3 ...), "Entity" or "Entity:<Class>" (another node of the match),
## "PlayerID", "PackedScene" (a scene's number), "Signal:<name>" (a signal of the entity the text names),
## "Row:<Class>" (a node found by Simulated.find_all), or "" where it can't be lowered and an error was said.
@tool
class_name PurrLowerCtx
extends RefCounted

## What code needs of the entity and the match: each becomes a parameter
class Needs:
	extends RefCounted
	var comp := 0        # the class's component: 0 none, 1 read, 2 written
	var parents := {}    # an ancestor's component (`extends Enemy`): class: 1 read, 2 written
	var xf := 0         # the Transform or the Box3D.Body, the same
	var time := false
	var devices := false
	var world := 0
	var physics := false # Box3D's world, read: a raycast
	var view_time := false # Owning player's engine-stamped ViewTime (Simulated.rewind_3d / rewind_2d)
	var queries := {}    # class: whether its rows' fields are read
	var me := false      # the entity itself (a helper's argument)
	var layers := 0      # its collision layer and mask (GodotLayers): 1 read, 2 set (and its CollisionFilter with them)
	var character := 0   # a 2D character's GodotCharacter2D (velocity, move_and_slide's state): 1 read, 2 written

	func merge(o: Needs) -> bool:
		var before := key()
		comp = maxi(comp, o.comp)
		for p in o.parents:
			parents[p] = maxi(parents.get(p, 0), o.parents[p])
		xf = maxi(xf, o.xf)
		time = time or o.time
		devices = devices or o.devices
		world = maxi(world, o.world)
		physics = physics or o.physics
		view_time = view_time or o.view_time
		for q in o.queries:
			queries[q] = queries.get(q, false) or o.queries[q]
		me = me or o.me
		layers = maxi(layers, o.layers)
		character = maxi(character, o.character)
		return key() != before

	func key() -> String:
		return "%d%s%d%s%s%d%s%s%s%s%d%d" % [comp, parents, xf, time, devices, world, physics, view_time, queries, me, layers, character]


const TYPES := PurrLower.TYPES

var lower: PurrLower
var info: Dictionary
## "system", "event", "command", "helper" (a Purr function), "const" (a field's first value)
var kind := ""
var fname := ""          # the function being lowered: what a bare `super(...)` calls the ancestor's of
var fclass := ""         # the class that writes it (an ancestor's, for a function copied as a child's)
var planning := false    # a quiet run that only finds the helpers a function calls (`called`)
var called := {}         # the helpers called, by name
var comp := ""
var body_class := false
var locals := {}
var renamed := {}        # a handler's parameter: the event's field it is
var assigned := {}
var delta_name := ""
var delta_used := false
var needs := Needs.new()
var code: Array = []
var awaits := false
var _spawns := {}        # local: {cls, scene, position, rotation, owner, line, col, done}
var _queries := {}       # a PhysicsRayQueryParameters3D local: {exclude (itself), areas}
var _rays := {}          # a hit's local: {line (its cast's), read (whether a field of it is)}
## The class whose `const`s are named bare: the one being lowered, or the one a field's first value is of
var const_class := ""


func _init(l: PurrLower, class_info: Dictionary, k: String) -> void:
	lower = l
	info = class_info
	kind = k
	if not info.is_empty():
		comp = PurrLower._comp_name(info.name)
		body_class = PurrLower.BASES[info.base] != ""
		const_class = info.name


# A class's const by name: [its Purr name, its type], or [] where it has none
func _const(cls: String, name: String) -> Array:
	cls = lower.declaring(cls, "consts", name)   # its own, or an ancestor's
	if cls == "":
		return []
	var k: Dictionary = lower._classes[cls].consts[name]
	var t: String = k.type
	if t == "":
		t = expr(k.value)[1]
	return ["%s_%s" % [cls, name], t]


func err(e: Dictionary, code_: String, message: String) -> void:
	lower._error(e.get("line", 0), e.get("col", 1), code_, message)


func run(stmts: Array) -> void:
	code = block(stmts, 1)
	# A hit only tested (`if hit:`) isn't kept: Purr says a local nothing reads
	for name in _rays:
		if not _rays[name].read:
			_rays[name].line.text = _rays[name].line.text.replace("out var %s" % name, "out _")
	for name in _spawns:
		var s: Dictionary = _spawns[name]
		if not s.done:
			err(s, "PGD0061", "`%s` is instantiated and never added to the scene: add it with `add_child(%s)` (or `add_sibling`, `get_parent().add_child`) after setting its fields, as Godot does." % [name, name])


func me() -> String:
	if kind == "helper":
		needs.me = true
		return "me"
	return "this"


# ---------------------------------------------------------------------------
# Statements: [{text, line}]

func block(stmts: Array, depth: int) -> Array:
	var out := []
	var pad := "    ".repeat(depth)
	for i in stmts.size():
		var s: Dictionary = stmts[i]
		match s.k:
			"pass":
				pass
			"var":
				if _ray_var(s, pad, out) or _shape_var(s, pad, out, stmts.slice(i + 1)):
					continue
				var r := expr(s.value) if s.value != null else ["", ""]
				var type: String = s.type
				if r[1].begins_with("Instance"):
					var cls: String = r[1].substr(9) if r[1].length() > 9 else type
					_spawn_start(s, cls, r[0], stmts.slice(i + 1), pad, out)
					continue
				var t: String = lower._ctx_type(type) if type != "" else r[1]
				if t == "" or (t != "PlayerID" and not TYPES.has(t) and not t.begins_with("Entity")):
					err(s, "PGD0008", "`%s` needs a type the match has: `var %s: float = ...` (int, float, bool, Vector2, Vector3, Quaternion, a simulated class)." % [s.name, s.name])
					continue
				locals[s.name] = t
				var purr: String = TYPES.get(t, "Entity" if t.begins_with("Entity") else t)
				out.append({"text": "%s%s%s %s%s;" % [pad, "mut " if assigned.has(s.name) else "", purr, s.name, (" = " + r[0]) if r[0] != "" else ""], "line": s.line})
			"assign":
				if _query_assign(s) or _shape_assign(s, pad, out) or _layer_assign(s, pad, out):
					continue
				var spawned := _spawn_assign(s, pad, out)
				if spawned:
					continue
				if _other_assign(s, pad, out):
					continue
				var t := expr(s.target, true)
				var v := expr(s.value)
				if t[0] == "" or v[0] == "":
					continue
				out.append({"text": "%s%s %s %s;" % [pad, t[0], s.op, v[0]], "line": s.line})
			"expr":
				if _spawn_call(s, pad, out) or _layer_call(s, pad, out):
					continue
				var r := expr(s.e)
				if r[0] != "":
					out.append({"text": "%s%s;" % [pad, r[0]], "line": s.line})
			"await":
				var t := _timer(s.e)
				if t == "":
					err(s, "PGD0062", "simulated code awaits a timer: `await get_tree().create_timer(seconds).timeout`, which waits as long in the match on every machine.")
					continue
				awaits = true
				out.append({"text": "%sawait Wait.Seconds(%s);" % [pad, t], "line": s.line})
			"if":
				for b in s.branches.size():
					var br: Array = s.branches[b]
					var c := expr(br[0])
					out.append({"text": "%s%sif (%s)" % [pad, "else " if b > 0 else "", c[0]], "line": br[0].line})
					out.append({"text": pad + "{", "line": br[0].line})
					out.append_array(block(br[1], depth + 1))
					out.append({"text": pad + "}", "line": br[0].line})
				if s.else_body != null:
					out.append({"text": pad + "else", "line": s.line})
					out.append({"text": pad + "{", "line": s.line})
					out.append_array(block(s.else_body, depth + 1))
					out.append({"text": pad + "}", "line": s.line})
			"while":
				var c := expr(s.cond)
				out.append({"text": "%swhile (%s)" % [pad, c[0]], "line": s.line})
				out.append({"text": pad + "{", "line": s.line})
				out.append_array(block(s.body, depth + 1))
				out.append({"text": pad + "}", "line": s.line})
			"for":
				var it: Dictionary = s.iter
				if it.k == "call" and it.callee.k == "name" and it.callee.id == "range" and it.args.size() >= 1 and it.args.size() <= 2:
					var from := "0"
					var to := ""
					if it.args.size() == 1:
						to = expr(it.args[0])[0]
					else:
						from = expr(it.args[0])[0]
						to = expr(it.args[1])[0]
					locals[s.name] = "int"
					out.append({"text": "%sfor (mut int %s = %s; %s < %s; %s++)" % [pad, s.name, from, s.name, to, s.name], "line": s.line})
				else:
					var r := expr(it)
					if it.k == "name" and locals.get(it.id, "") == "ShapeHits":
						locals[s.name] = "ShapeHit"
						out.append({"text": "%sforeach (var %s in %s)" % [pad, s.name, it.id], "line": s.line})
						out.append({"text": pad + "{", "line": s.line})
						out.append_array(block(s.body, depth + 1))
						out.append({"text": pad + "}", "line": s.line})
						continue
					if not r[1].begins_with("Query:"):
						if r[1] != "":
							err(s, "PGD0009", "a simulated `for` counts, `for i in range(n):`, or goes through nodes: `for enemy: Enemy in Simulated.find_all(Enemy):`. A loop over an array waits on the match's lists.")
						continue
					locals[s.name] = "Row:" + r[1].substr(6)
					out.append({"text": "%sforeach (var %s in %s)" % [pad, s.name, r[0]], "line": s.line})
				out.append({"text": pad + "{", "line": s.line})
				out.append_array(block(s.body, depth + 1))
				out.append({"text": pad + "}", "line": s.line})
			"return":
				if s.value != null:
					if kind != "helper":
						err(s, "PGD0010", "this function returns nothing: write `return` alone.")
						continue
					out.append({"text": "%sreturn %s;" % [pad, expr(s.value)[0]], "line": s.line})
				else:
					out.append({"text": pad + "return;", "line": s.line})
			"break", "continue":
				out.append({"text": "%s%s;" % [pad, s.k], "line": s.line})
			"match":
				_match(s, pad, depth, out)
			_:
				err(s, "PGD0011", "`%s` isn't lowered in simulated code yet." % s.k)
	return out


# ---------------------------------------------------------------------------
# Raycasts: Godot's space state and its query, as Box3D's Physics.Raycast
#
#     var space := get_world_3d().direct_space_state          (nothing: the match's physics is read where it's cast)
#     var query := PhysicsRayQueryParameters3D.create(a, b)   float3 query_from = a; float3 query_to = b;
#     query.exclude = [self]                                  (the cast passes this body)
#     var hit := space.intersect_ray(query)                   bool hit_found = physics.Raycast(query_from, query_to, out var hit, body);
#     if hit: ... hit.position, hit.normal, hit.collider      hit_found, hit.point, hit.normal, hit.entity

const RAY_FIELDS := {"position": ["point", "Vector3"], "normal": ["normal", "Vector3"], "collider": ["entity", "Entity"]}


func _ray_var(s: Dictionary, pad: String, out: Array) -> bool:
	var v = s.value
	if v == null:
		return false
	if v.k == "attr" and v.name == "direct_space_state":
		locals[s.name] = "Space"
		return true
	if v.k == "call" and v.callee.k == "attr" and v.callee.obj.k == "name" and v.callee.obj.id == "Simulated" and v.callee.name in ["rewind_3d", "rewind_2d"]:
		var want_flat: bool = v.callee.name == "rewind_2d"
		if want_flat != lower.flat:
			err(v, "PGD0077", "`Simulated.%s()` is for a %s game: use `Simulated.%s()` here." % [v.callee.name, "2D" if want_flat else "3D", "rewind_2d" if lower.flat else "rewind_3d"])
			return true
		if not v.args.is_empty():
			err(v, "PGD0077", "`Simulated.%s()` takes no arguments." % v.callee.name)
			return true
		needs.physics = true
		needs.view_time = true
		lower.physics = true
		locals[s.name] = "RewindSpace"
		out.append({"text": "%sbool %s_ok = physics.Rewind(viewTime, out var %s);" % [pad, s.name, s.name], "line": s.line})
		return true
	if _is_query(v):
		var q := _query(v)
		if not q.is_empty():
			locals[s.name] = "RayQuery"
			_queries[s.name] = {"exclude": q[2], "areas": false, "mask": q[3], "inside": false}
			var vec := "float2" if lower.flat else "float3"
			out.append({"text": "%s%s %s_from = %s;" % [pad, vec, s.name, q[0]], "line": s.line})
			out.append({"text": "%s%s %s_to = %s;" % [pad, vec, s.name, q[1]], "line": s.line})
		return true
	if not (v.k == "call" and v.callee.k == "attr" and v.callee.name == "intersect_ray"):
		return false
	var space: Dictionary = v.callee.obj
	var rewound: bool = space.k == "name" and locals.get(space.id, "") == "RewindSpace"
	if not ((space.k == "attr" and space.name == "direct_space_state") or (space.k == "name" and locals.get(space.id, "") == "Space") or rewound):
		err(v, "PGD0077", "a simulated ray is cast on the world's space state: `%s().direct_space_state.intersect_ray(query)`, or a `var space := %s().direct_space_state` (or `Simulated.%s()`) first." % [_world_fn(), _world_fn(), "rewind_2d" if lower.flat else "rewind_3d"])
		return true
	if v.args.size() != 1:
		err(v, "PGD0077", "`intersect_ray` takes its query: `intersect_ray(%s.create(from, to))`." % _ray_params())
		return true
	var a: Dictionary = v.args[0]
	var from := ""
	var to := ""
	var exclude := false
	var areas := false
	var inside := false
	var mask := ALL_LAYERS
	if _is_query(a):
		var q := _query(a)
		if q.is_empty():
			return true
		from = q[0]
		to = q[1]
		exclude = q[2]
		mask = q[3]
	elif a.k == "name" and _queries.has(a.id):
		from = a.id + "_from"
		to = a.id + "_to"
		exclude = _queries[a.id].exclude
		areas = _queries[a.id].areas
		mask = _queries[a.id].mask
		inside = _queries[a.id].inside
	else:
		err(a, "PGD0077", "a simulated ray's query is made here or in a local: `%s.create(from, to)`." % _ray_params())
		return true
	var receiver: String = space.id if rewound else "physics"
	if not rewound:
		needs.physics = true
		lower.physics = true
	var tail := ""
	if exclude and body_class:
		needs.xf = maxi(needs.xf, 1)
		tail = ", body"
	var line := {}
	locals[s.name] = "Ray"
	if inside:
		# hit_from_inside: a point cast that meets what it starts in, there, with no normal (Godot's is zero too)
		# (Box2D's cast meets what it starts in at its start, with no flag to say so)
		tail = (tail if tail != "" else ", default") + (", true" if areas else ", false") + ("" if lower.flat else ", true") + PurrLower.ray_mark(mask)
		var point := "Box2D.Circle { radius = 0.0 }, %s, 0.0" if lower.flat else "Box3D.Sphere { radius = 0.0 }, %s, quaternion.identity"
		line = {"text": "%sbool %s_found = %s.Cast(%s, %s, out var %s%s);" % [pad, s.name, receiver, point % from, to, s.name, tail], "line": s.line}
	else:
		if areas:
			tail = (tail if tail != "" else ", default") + ", true"
		tail += PurrLower.ray_mark(mask)   # its QueryFilter, worked out when every body's layer is known
		line = {"text": "%sbool %s_found = %s.Raycast(%s, %s, out var %s%s);" % [pad, s.name, receiver, from, to, s.name, tail], "line": s.line}
	_rays[s.name] = {"line": line, "read": false}
	out.append(line)
	return true


func _is_query(e: Dictionary) -> bool:
	return e.k == "call" and e.callee.k == "attr" and e.callee.obj.k == "name" \
		and e.callee.obj.id == _ray_params() and e.callee.name == "create"


# The game's ray query, space and vector: 2D's in a 2D game (PurrLower.flat), 3D's in a 3D one
func _ray_params() -> String:
	return "PhysicsRayQueryParameters2D" if lower.flat else "PhysicsRayQueryParameters3D"


func _shape_params() -> String:
	return "PhysicsShapeQueryParameters2D" if lower.flat else "PhysicsShapeQueryParameters3D"


func _world_fn() -> String:
	return "get_world_2d" if lower.flat else "get_world_3d"


func _vec() -> String:
	return "Vector2" if lower.flat else "Vector3"


# PhysicsRayQueryParameters3D.create(from, to[, mask[, exclude]]) (2D's in a 2D game): [from, to, whether it passes
# this body], or []
func _query(e: Dictionary) -> Array:
	if e.args.size() < 2 or e.args.size() > 4:
		err(e, "PGD0077", "`%s.create` takes where the ray starts and ends: `create(from, to)`." % _ray_params())
		return []
	var from := expr(e.args[0])
	var to := expr(e.args[1])
	if from[0] == "" or to[0] == "":
		return []
	if from[1] != _vec() or to[1] != _vec():
		err(e, "PGD0077", "a ray goes from one %s to another: these are a %s and a %s." % [_vec(), from[1], to[1]])
		return []
	var mask := ALL_LAYERS
	if e.args.size() >= 3:
		mask = _mask(e.args[2])
		if mask < 0:
			return []
	var exclude := false
	if e.args.size() == 4:
		var r := _exclude(e.args[3])
		if r < 0:
			return []
		exclude = r == 1
	return [from[0], to[0], exclude, mask]


const ALL_LAYERS := 0xFFFFFFFF   # a ray's mask where it has none: every layer, as Godot's is


# A ray's collision mask: a number written there (`5`, `0b101`, `1 << 2 | 1`), which the build turns into its filter.
# -1 where it isn't one, said
func _mask(e: Dictionary) -> int:
	var v := _const_int(e)
	if v < 0:
		err(e, "PGD0078", "a simulated ray's collision mask is a number written here (`4`, `0b101`, `1 << 2`): the build works out from it which bodies the ray meets.")
	return v


# An int made of literals and | & << + alone; -1 for anything else
static func _const_int(e: Dictionary) -> int:
	if e.k == "num" and not e.get("is_float", false):
		var t: String = str(e.text).replace("_", "")
		if t.begins_with("0x") or t.begins_with("0X"):
			return t.substr(2).hex_to_int()
		if t.begins_with("0b") or t.begins_with("0B"):
			return t.substr(2).bin_to_int()
		return int(t)
	if e.k == "binary" and e.op in ["|", "&", "<<", "+"]:
		var l := _const_int(e.l)
		var r := _const_int(e.r)
		if l < 0 or r < 0:
			return -1
		match e.op:
			"|": return l | r
			"&": return l & r
			"<<": return l << r if r < 32 else -1
			_: return l + r
	return -1


# `[self]` (1), `[]` (0), anything else said (-1)
func _exclude(e: Dictionary) -> int:
	var text: String = e.get("text", "").replace(" ", "")
	if e.k == "array" and text in ["[self]", "[get_rid()]", "[self.get_rid()]"]:
		return 1
	if e.k == "array" and text == "[]":
		return 0
	err(e, "PGD0078", "a simulated ray passes this body alone, `exclude = [self]`: another node's isn't lowered yet.")
	return -1


# `query.exclude = [self]`, `query.collide_with_areas = true`
func _query_assign(s: Dictionary) -> bool:
	var t: Dictionary = s.target
	if t.k != "attr" or t.obj.k != "name" or not _queries.has(t.obj.id):
		return false
	var q: Dictionary = _queries[t.obj.id]
	match t.name:
		"exclude":
			var r := _exclude(s.value)
			if r >= 0:
				q.exclude = r == 1
		"collide_with_areas":
			if s.value.k == "bool":
				q.areas = s.value.value
			else:
				err(s.value, "PGD0078", "`collide_with_areas` is set to true or false here, as written.")
		"collide_with_bodies":
			if not (s.value.k == "bool" and s.value.value):
				err(s.value, "PGD0078", "a simulated ray always hits bodies: leave `collide_with_bodies` as it is.")
		"collision_mask":
			var m := _mask(s.value)
			if m >= 0:
				q.mask = m
		"hit_from_inside":
			if s.value.k == "bool":
				q.inside = s.value.value
			else:
				err(s.value, "PGD0078", "`hit_from_inside` is set to true or false here, as written.")
		"hit_back_faces":
			# Godot's default; a concave shape's or a height map's faces are met from either side in the match
			if not (s.value.k == "bool" and s.value.value):
				err(s.value, "PGD0078", "a simulated ray meets a concave shape's and a height map's faces from both sides: leave `hit_back_faces` true, as it is.")
		_:
			err(t, "PGD0078", "a ray's `%s` isn't lowered yet: a simulated ray's query sets `exclude = [self]`, `collide_with_areas`, `collision_mask`, `hit_from_inside` and `hit_back_faces`." % t.name)
	return true


# `hit.position`, `hit["position"]`: what the ray found
func _ray_field(e: Dictionary, hit: String, name: String) -> Array:
	if not RAY_FIELDS.has(name):
		err(e, "PGD0079", "a simulated ray's hit has `position`, `normal` and `collider`: `%s` isn't lowered yet." % name)
		return ["", ""]
	if _rays.has(hit):
		_rays[hit].read = true
	var t: String = RAY_FIELDS[name][1]
	return ["%s.%s" % [hit, RAY_FIELDS[name][0]], _vec() if t == "Vector3" else t]


# ---------------------------------------------------------------------------
# Shape queries: Godot's PhysicsShapeQueryParameters3D, as Box3D's Physics.Overlap and Physics.Cast
#
#     var ball := SphereShape3D.new()            mut float ball_radius = 0.5;
#     ball.radius = 2.0                          ball_radius = 2.0;
#     var q := PhysicsShapeQueryParameters3D.new()   (nothing: what it's set to is read where it's used)
#     q.shape = ball; q.transform = global_transform; q.motion = v; q.collision_mask = 4; q.exclude = [self]
#     var near := space.intersect_shape(q)       bool near_any = physics.Overlap(Box3D.Sphere { radius = ball_radius }, ...,
#                                                    out mut var near ...); near.Remove(this);
#     for r in near: r.collider                  foreach (var r in near) ... r
#     var f := space.cast_motion(q); f[0]        bool f_hit = physics.Cast(..., at + motion, out var f_cast, body, ...);
#                                                float f_fraction = f_hit ? f_cast.fraction : 1.0; f_fraction

const SHAPE_FIELDS := {"Sphere": {"radius": ["0.5", "float"]}, "Box": {"size": ["float3(1.0, 1.0, 1.0)", "Vector3"]},
	"Capsule": {"radius": ["0.5", "float"], "height": ["2.0", "float"]},
	# 2D's, Godot's defaults: CircleShape2D, RectangleShape2D, CapsuleShape2D
	"Circle": {"radius": ["10.0", "float"]}, "Rectangle": {"size": ["float2(20.0, 20.0)", "Vector2"]},
	"Capsule2D": {"radius": ["10.0", "float"], "height": ["30.0", "float"]}}
var _shape_queries := {}   # a PhysicsShapeQueryParameters3D local: {shape, at, rot, motion, mask, exclude, areas}


# Whether `name.<attr>` is set anywhere in these statements (or what's under them)
static func _sets_attr(node, name: String, attr: String) -> bool:
	if node is Array:
		for n in node:
			if _sets_attr(n, name, attr):
				return true
	elif node is Dictionary:
		var t = node.get("target")
		if node.get("k", "") == "assign" and t is Dictionary and t.get("k", "") == "attr" and t.name == attr \
				and t.obj.get("k", "") == "name" and t.obj.id == name:
			return true
		for v in node.values():
			if (v is Array or v is Dictionary) and _sets_attr(v, name, attr):
				return true
	return false


# `SphereShape3D.new()`, `BoxShape3D.new()`, `CapsuleShape3D.new()`: the kind, or ""
static func _shape_kind(e) -> String:
	if not (e is Dictionary and e.get("k", "") == "call" and e.callee.k == "attr" and e.callee.name == "new" and e.callee.obj.k == "name"):
		return ""
	return {"SphereShape3D": "Sphere", "BoxShape3D": "Box", "CapsuleShape3D": "Capsule", "CircleShape2D": "Circle",
		"RectangleShape2D": "Rectangle", "CapsuleShape2D": "Capsule2D"}.get(e.callee.obj.id, "")


# A shape's components as Box3D has them (Box2D's for a 2D one), of a shape local or one made in place
func _shape_value(kind: String, local: String) -> String:
	var v := {}
	for field in SHAPE_FIELDS[kind]:
		v[field] = ("%s_%s" % [local, field]) if local != "" else SHAPE_FIELDS[kind][field][0]
	match kind:
		"Circle":
			return "Box2D.Circle { radius = %s }" % v.radius
		"Rectangle":
			return "Box2D.Box { size = %s }" % v.size
		"Capsule2D":
			# Godot's capsule stands along its y, its height end to end: Box2D's is its two centers and its radius
			var half := "Math.Max(%s * 0.5 - %s, 0.0)" % [v.height, v.radius]
			return "Box2D.Capsule { a = float2(0.0, -%s), b = float2(0.0, %s), radius = %s }" % [half, half, v.radius]
	var f := PackedStringArray()
	for field in v:
		f.append("%s = %s" % [field, v[field]])
	return "Box3D.%s { %s }" % [kind, ", ".join(f)]


# A shape kind's class name, as the developer wrote it
static func _shape_class(kind: String) -> String:
	return {"Sphere": "SphereShape3D", "Box": "BoxShape3D", "Capsule": "CapsuleShape3D", "Circle": "CircleShape2D",
		"Rectangle": "RectangleShape2D", "Capsule2D": "CapsuleShape2D"}[kind]


func _shape_var(s: Dictionary, pad: String, out: Array, rest: Array) -> bool:
	var v = s.value
	if v == null:
		return false
	var kind := _shape_kind(v)
	if kind != "":
		locals[s.name] = "Shape:" + kind
		for field in SHAPE_FIELDS[kind]:
			var d: Array = SHAPE_FIELDS[kind][field]
			out.append({"text": "%s%s%s %s_%s = %s;" % [pad, "mut " if _sets_attr(rest, s.name, field) else "", TYPES[d[1]], s.name, field, d[0]], "line": s.line})
		return true
	if v.k == "call" and v.callee.k == "attr" and v.callee.name == "new" and v.callee.obj.k == "name" and v.callee.obj.id == _shape_params():
		locals[s.name] = "ShapeQuery"
		_shape_queries[s.name] = {"shape": "", "at": "float2(0.0, 0.0)" if lower.flat else "float3(0.0, 0.0, 0.0)",
			"rot": "0.0" if lower.flat else "quaternion.identity", "motion": "", "mask": ALL_LAYERS, "exclude": false, "areas": false}
		return true
	if not (v.k == "call" and v.callee.k == "attr" and v.callee.name in ["intersect_shape", "cast_motion"]):
		return false
	var space: Dictionary = v.callee.obj
	var rewound: bool = space.k == "name" and locals.get(space.id, "") == "RewindSpace"
	if not ((space.k == "attr" and space.name == "direct_space_state") or (space.k == "name" and locals.get(space.id, "") == "Space") or rewound):
		err(v, "PGD0089", "a simulated shape query is made on the world's space state: `%s().direct_space_state.%s(query)`." % [_world_fn(), v.callee.name])
		return true
	if v.args.is_empty() or v.args[0].k != "name" or not _shape_queries.has(v.args[0].id):
		err(v, "PGD0089", "`%s` takes a query made in a local: `var query := %s.new()`, its shape and transform set." % [v.callee.name, _shape_params()])
		return true
	var q: Dictionary = _shape_queries[v.args[0].id]
	if q.shape == "":
		err(v, "PGD0089", "`%s`'s shape isn't set: `%s.shape = %s.new()` (%s, set in this function)." % [v.args[0].id, v.args[0].id,
			"CircleShape2D" if lower.flat else "SphereShape3D", "a rectangle, circle or capsule" if lower.flat else "a box, sphere or capsule"])
		return true
	var receiver: String = space.id if rewound else "physics"
	if not rewound:
		needs.physics = true
		lower.physics = true
	var ignore := "default"
	if q.exclude and body_class:
		needs.xf = maxi(needs.xf, 1)
		ignore = "body"
	if v.callee.name == "intersect_shape":
		# Every body the shape overlaps or touches, this one passed by where it's excluded (Provisional: max_results isn't
		# applied, every body is there)
		locals[s.name] = "ShapeHits"
		out.append({"text": "%s%s.Overlap(%s, %s, %s, out mut var %s, %s%s);" % [pad, receiver, q.shape, q.at, q.rot, s.name,
			"true" if q.areas else "false", PurrLower.ray_mark(q.mask)], "line": s.line})
		if q.exclude:
			out.append({"text": "%s%s.Remove(%s);" % [pad, s.name, me()], "line": s.line})
		return true
	if q.motion == "":
		err(v, "PGD0089", "`cast_motion` moves the shape by the query's `motion`: set `%s.motion` first." % v.args[0].id)
		return true
	# [safe, unsafe]: how far it moves before it meets something, 1 for all the way (Provisional: one fraction for both)
	locals[s.name] = "Motion"
	out.append({"text": "%sbool %s_hit = %s.Cast(%s, %s, %s, %s + %s, out var %s_cast, %s, %s%s%s);" % [pad, s.name, receiver,
		q.shape, q.at, q.rot, q.at, q.motion, s.name, ignore, "true" if q.areas else "false", "" if lower.flat else ", true",
		PurrLower.ray_mark(q.mask)], "line": s.line})
	out.append({"text": "%sfloat %s_fraction = %s_hit ? %s_cast.fraction : 1.0;" % [pad, s.name, s.name, s.name], "line": s.line})
	return true


# `ball.radius = 2.0` of a shape local; `query.shape = ball`, `.transform`, `.motion`, `.collision_mask`, `.exclude`,
# `.collide_with_areas` of a shape query
func _shape_assign(s: Dictionary, pad: String, out: Array) -> bool:
	var t: Dictionary = s.target
	if t.k != "attr" or t.obj.k != "name":
		return false
	var local: String = locals.get(t.obj.id, "")
	if local.begins_with("Shape:"):
		var kind := local.substr(6)
		if not SHAPE_FIELDS[kind].has(t.name):
			err(t, "PGD0089", "a %s in simulated code has %s: `%s` isn't lowered yet." % [_shape_class(kind), ", ".join(SHAPE_FIELDS[kind].keys()), t.name])
			return true
		var v := expr(s.value)
		if v[0] != "":
			out.append({"text": "%s%s_%s %s %s;" % [pad, t.obj.id, t.name, s.op, v[0]], "line": s.line})
		return true
	if not _shape_queries.has(t.obj.id):
		return false
	var q: Dictionary = _shape_queries[t.obj.id]
	match t.name:
		"shape":
			var kind := _shape_kind(s.value)
			if kind != "":
				q.shape = _shape_value(kind, "")
			elif s.value.k == "name" and str(locals.get(s.value.id, "")).begins_with("Shape:"):
				q.shape = _shape_value(locals[s.value.id].substr(6), s.value.id)
			else:
				err(s.value, "PGD0089", "a simulated shape query's shape is a RectangleShape2D, CircleShape2D or CapsuleShape2D made in this function: `var ball := CircleShape2D.new()`." if lower.flat else \
					"a simulated shape query's shape is a BoxShape3D, SphereShape3D or CapsuleShape3D made in this function: `var ball := SphereShape3D.new()`.")
			if q.shape != "" and q.shape.begins_with("Box2D.") != lower.flat:
				err(s.value, "PGD0089", "a %s game's shape query has a %s shape: %s." % ["2D" if lower.flat else "3D", "3D" if lower.flat else "2D",
					"RectangleShape2D, CircleShape2D or CapsuleShape2D" if lower.flat else "BoxShape3D, SphereShape3D or CapsuleShape3D"])
		"transform" when lower.flat:
			var v = s.value
			if v.k == "name" and v.id == "global_transform":
				q.at = expr({"k": "name", "id": "global_position", "line": v.line, "col": v.col})[0]
				q.rot = expr({"k": "name", "id": "rotation", "line": v.line, "col": v.col})[0]
			elif v.k == "call" and v.callee.k == "name" and v.callee.id == "Transform2D" and v.args.size() == 2:
				var turn := expr(v.args[0])
				var at := expr(v.args[1])
				if turn[1] != "float" or at[1] != "Vector2":
					err(v, "PGD0089", "a simulated 2D shape query is put at `Transform2D(angle, position)`: a float and a Vector2.")
					return true
				q.rot = turn[0]
				q.at = at[0]
			else:
				err(v, "PGD0089", "a simulated 2D shape query is put at `global_transform`, or `Transform2D(angle, position)`.")
		"transform":
			var v = s.value
			if v.k == "name" and v.id == "global_transform":
				q.at = expr({"k": "name", "id": "global_position", "line": v.line, "col": v.col})[0]
				q.rot = expr({"k": "name", "id": "quaternion", "line": v.line, "col": v.col})[0]
			elif v.k == "call" and v.callee.k == "name" and v.callee.id == "Transform3D" and v.args.size() == 2:
				var basis: Dictionary = v.args[0]
				var made: bool = basis.k == "call" and basis.callee.k == "name" and basis.callee.id == "Basis"
				if (made and basis.args.is_empty()) or (basis.k == "attr" and basis.obj.k == "name" and basis.obj.id == "Basis" and basis.name == "IDENTITY"):
					q.rot = "quaternion.identity"
				elif made and basis.args.size() == 1 and expr(basis.args[0])[1] == "Quaternion":
					q.rot = expr(basis.args[0])[0]
				else:
					err(basis, "PGD0089", "a simulated shape query is turned by `Basis()` or `Basis(quaternion)`.")
					return true
				var at := expr(v.args[1])
				if at[1] != "Vector3":
					err(v.args[1], "PGD0089", "a shape query's transform is at a Vector3.")
					return true
				q.at = at[0]
			else:
				err(v, "PGD0089", "a simulated shape query is put at `global_transform`, or `Transform3D(Basis(), position)`.")
		"motion":
			var m := expr(s.value)
			if m[1] != _vec():
				err(s.value, "PGD0089", "a shape query's motion is a %s." % _vec())
			else:
				q.motion = m[0]
		"collision_mask":
			var m := _mask(s.value)
			if m >= 0:
				q.mask = m
		"exclude":
			var r := _exclude(s.value)
			if r >= 0:
				q.exclude = r == 1
		"collide_with_areas":
			if s.value.k == "bool":
				q.areas = s.value.value
			else:
				err(s.value, "PGD0089", "`collide_with_areas` is set to true or false here, as written.")
		"collide_with_bodies":
			if not (s.value.k == "bool" and s.value.value):
				err(s.value, "PGD0089", "a simulated shape query always meets bodies: leave `collide_with_bodies` as it is.")
		_:
			err(t, "PGD0089", "a shape query's `%s` isn't lowered yet: a simulated one sets `shape`, `transform`, `motion`, `collision_mask`, `exclude = [self]` and `collide_with_areas`." % t.name)
	return true


# ---------------------------------------------------------------------------
# A body's collision layer and mask, set from code: Godot's values kept in GodotLayers, its CollisionFilter set from
# them by Godot.Filter, a lookup of every (layer, mask) the build finds code can reach from the scenes' bodies'
#
#     collision_layer = 4                   layers.layer = 4; filter = Godot.Filter(layers.layer, layers.mask, false);
#     set_collision_mask_value(3, false)    layers.mask = layers.mask & ~0x4; filter = Godot.Filter(...);
#     if get_collision_layer_value(2):      if ((layers.layer & 0x2) != 0)

const LAYER_FIELDS := {"collision_layer": "layer", "collision_mask": "mask"}


func _is_layer_name(e: Dictionary) -> String:
	if not body_class:
		return ""
	var id := ""
	if e.k == "name" and not locals.has(e.id):
		id = e.id
	elif e.k == "attr" and e.obj.k == "name" and e.obj.id == "self":
		id = e.name
	if not LAYER_FIELDS.has(id) or info.fields.has(id) or lower.declaring(info.get("name", ""), "fields", id) != "":
		return ""
	return LAYER_FIELDS[id]


func _layers_read(write: bool) -> void:
	needs.layers = maxi(needs.layers, 2 if write else 1)
	lower._helpers_used["Layers"] = true


func _layer_set(e: Dictionary, field: String, op: String, value: int, pad: String, out: Array) -> void:
	_layers_read(true)
	var area: bool = info.base in ["SimulatedArea3D", "SimulatedArea2D"]
	if not planning:
		lower._layer_ops.append({"field": field, "op": op, "value": value, "area": area})
	var v := "0x%x" % value
	var text: String = {"set": v, "on": "layers.%s | %s" % [field, v], "off": "layers.%s & ~%s" % [field, v]}[op]
	out.append({"text": "%slayers.%s = %s;" % [pad, field, text], "line": e.line})
	out.append({"text": "%sfilter = Godot.Filter(layers.layer, layers.mask, %s);" % [pad, "true" if area else "false"], "line": e.line})


# `collision_layer = 4`, `collision_mask |= 0b10`: a number written there, as the build works out every layer a body has
func _layer_assign(s: Dictionary, pad: String, out: Array) -> bool:
	var field := _is_layer_name(s.target)
	if field == "":
		return false
	var v := _const_int(s.value)
	if v < 0 or not s.op in ["=", "|="]:
		err(s, "PGD0090", "a simulated body's `collision_%s` is set to a number written there, `= 4` or `|= 0b10`, or one layer at a time with `set_collision_%s_value(3, true)`: the build works out from them every layer it can be on." % [field, field])
		return true
	_layer_set(s, field, "set" if s.op == "=" else "on", v, pad, out)
	return true


# `set_collision_layer_value(n, on)`, `set_collision_mask_value(n, on)`, on this body
func _layer_call(s: Dictionary, pad: String, out: Array) -> bool:
	var e: Dictionary = s.e
	if e.k != "call" or not body_class:
		return false
	var c: Dictionary = e.callee
	var name: String = c.id if c.k == "name" else (c.name if c.obj.k == "name" and c.obj.id == "self" else "")
	if not name in ["set_collision_layer_value", "set_collision_mask_value"]:
		return false
	var field := "layer" if name == "set_collision_layer_value" else "mask"
	var n := _const_int(e.args[0]) if e.args.size() == 2 else -1
	if n < 1 or n > 32 or e.args[1].k != "bool":
		err(e, "PGD0090", "`%s` takes a layer's number and true or false, written there (`%s(3, true)`): the build works out from them every layer the body can be on." % [name, name])
		return true
	_layer_set(e, field, "on" if e.args[1].value else "off", 1 << (n - 1), pad, out)
	return true


# `match x:` as an if/else chain on x, worked out once: the first branch whose value equals it (or whose `when` holds)
# runs, `_` is the rest. As in GDScript, no branch falls through to the next
func _match(s: Dictionary, pad: String, depth: int, out: Array) -> void:
	var subject := expr(s.subject)
	if subject[0] == "":
		return
	var value: String = subject[0]
	if s.subject.k != "name":
		var t: String = subject[1]
		if t == "" or (t != "PlayerID" and not TYPES.has(t) and not t.begins_with("Entity")):
			err(s.subject, "PGD0041", "`match` here takes a value the match has (an int, a float, a bool, a vector, a node): this is a %s." % (t if t != "" else "value of no known type"))
			return
		value = "matched_%d" % s.line
		out.append({"text": "%s%s %s = %s;" % [pad, TYPES.get(t, "Entity" if t.begins_with("Entity") else t), value, subject[0]], "line": s.line})
	var first := true
	for b in s.branches:
		var tests := []
		var rest := false
		for p in b.patterns:
			if p.k == "name" and p.id == "_":
				rest = true
				continue
			var r := expr(p)
			if r[0] == "":
				return
			tests.append("%s == %s" % [value, r[0]])
		var cond := ""
		if not rest:
			cond = " || ".join(tests) if tests.size() > 0 else "false"
			if tests.size() > 1 and b.guard != null:
				cond = "(" + cond + ")"
		if b.guard != null:
			var g := expr(b.guard)
			cond = g[0] if cond == "" else "%s && %s" % [cond, g[0]]
		if cond == "" and first:
			out.append_array(block(b.body, depth))   # `_` first: every value runs it
			break
		if cond == "":
			out.append({"text": pad + "else", "line": b.line})
		else:
			out.append({"text": "%s%sif (%s)" % [pad, "" if first else "else ", cond], "line": b.line})
		out.append({"text": pad + "{", "line": b.line})
		out.append_array(block(b.body, depth + 1))
		out.append({"text": pad + "}", "line": b.line})
		first = false
		if cond == "":
			break   # `_` with no `when`: nothing after it is reached, as in GDScript


# `await get_tree().create_timer(t).timeout`: its seconds, "" for anything else
func _timer(e: Dictionary) -> String:
	if e.k != "attr" or e.name != "timeout" or e.obj.k != "call":
		return ""
	var c: Dictionary = e.obj
	if c.callee.k != "attr" or c.callee.name != "create_timer" or c.args.is_empty():
		return ""
	return expr(c.args[0])[0]


# ---------------------------------------------------------------------------
# A scene instantiated: `var b := scene.instantiate() as Bullet`, its fields set, then add_child(b): one Spawn

func _spawn_start(s: Dictionary, cls: String, scene: String, rest: Array, pad: String, out: Array) -> void:
	if not lower._classes.has(cls):
		err(s, "PGD0064", "`%s` is instantiated from a scene: say which simulated class its root is, `var %s := scene.instantiate() as Bullet` (or `var %s: Bullet = ...`), so its fields can be set." % [s.name, s.name, s.name])
		return
	if not lower._spawned.has(cls):
		lower._spawned[cls] = {"file": lower._file, "line": s.line, "col": s.col}
	# A 2D body is put at a Vector2 and turned by its rotation, a float
	var flat: bool = lower._classes[cls].base in PurrLower.FLAT_BASES
	var sp := {"cls": cls, "scene": scene, "position": "", "rotation": "", "owner": "", "fields": false,
		"line": s.line, "col": s.col, "done": false, "flat": flat}
	# What the lines after it set, before the node is added
	for r in rest:
		if r.k == "assign" and r.target.k == "attr" and r.target.obj.k == "name" and r.target.obj.id == s.name:
			match r.target.name:
				"position", "global_position": sp.position = "%s__position" % s.name
				"quaternion" when not flat: sp.rotation = "%s__rotation" % s.name
				"rotation", "global_rotation" when flat: sp.rotation = "%s__rotation" % s.name
				_: sp.fields = true
		elif r.k == "expr" and r.e.k == "call" and r.e.callee.k == "attr" and r.e.callee.obj.k == "name" \
				and r.e.callee.obj.id == s.name and r.e.callee.name == "set_multiplayer_authority":
			sp.owner = "%s__owner" % s.name
	_spawns[s.name] = sp
	locals[s.name] = "Spawn:" + cls
	out.append({"text": "%s%s%s %s = Godot.Scenes.%s(%s);" % [pad, "mut " if sp.fields else "", cls, s.name, cls, scene], "line": s.line})
	if sp.position != "":
		out.append({"text": "%smut %s %s = %s;" % [pad, "float2" if flat else "float3", sp.position, "float2(0.0, 0.0)" if flat else "float3(0.0, 0.0, 0.0)"], "line": s.line})
	if sp.rotation != "":
		out.append({"text": "%smut %s %s = %s;" % [pad, "float" if flat else "quaternion", sp.rotation, "0.0" if flat else "quaternion.identity"], "line": s.line})
	if sp.owner != "":
		out.append({"text": "%smut PlayerID %s = default;" % [pad, sp.owner], "line": s.line})


func _spawn_assign(s: Dictionary, pad: String, out: Array) -> bool:
	var t: Dictionary = s.target
	if t.k != "attr" or t.obj.k != "name" or not _spawns.has(t.obj.id):
		return false
	var sp: Dictionary = _spawns[t.obj.id]
	if sp.done:
		err(s, "PGD0065", "`%s` was added to the scene above: set its fields before `add_child`, as the match makes it then." % t.obj.id)
		return true
	var v := expr(s.value)
	var name: String = t.name
	var target := ""
	if name == "position" or name == "global_position":
		target = sp.position
	elif (name == "quaternion" and not sp.flat) or (name in ["rotation", "global_rotation"] and sp.flat):
		target = sp.rotation
	elif lower._classes[sp.cls].fields.has(name):
		target = "%s.%s" % [t.obj.id, name]
	elif lower.declaring(sp.cls, "fields", name) != "":
		err(t, "PGD0066", "`%s` is %s's field, which %s inherits, and a field an ancestor declares isn't set before the node is spawned yet: set it in the scene's Inspector, or in `_spawned`." % [name, lower.declaring(sp.cls, "fields", name), sp.cls])
		return true
	else:
		err(t, "PGD0066", "`%s` of a %s isn't set before it's spawned: its fields, `position`, `global_position`, `%s` and `set_multiplayer_authority(player)` are." % [name, sp.cls, "rotation" if sp.flat else "quaternion"])
		return true
	out.append({"text": "%s%s %s %s;" % [pad, target, s.op, v[0]], "line": s.line})
	return true


func _spawn_call(s: Dictionary, pad: String, out: Array) -> bool:
	var e: Dictionary = s.e
	if e.k != "call" or e.callee.k != "attr" and e.callee.k != "name":
		return false
	var name: String = e.callee.name if e.callee.k == "attr" else e.callee.id
	if name == "set_multiplayer_authority" and e.callee.k == "attr" and e.callee.obj.k == "name" and _spawns.has(e.callee.obj.id):
		var sp: Dictionary = _spawns[e.callee.obj.id]
		out.append({"text": "%s%s = %s;" % [pad, sp.owner, expr(e.args[0])[0] if not e.args.is_empty() else "default"], "line": s.line})
		return true
	if name in ["add_child", "add_sibling"] and e.args.size() >= 1 and e.args[0].k == "name" and _spawns.has(e.args[0].id):
		var x: String = e.args[0].id
		var sp: Dictionary = _spawns[x]
		sp.done = true
		out.append({"text": "%sGodot.Scenes.Spawn%s(%s, %s, %s, %s, %s, %s);" % [pad, sp.cls, sp.scene,
			sp.position if sp.position != "" else ("float2(0.0, 0.0)" if sp.flat else "float3(0.0, 0.0, 0.0)"),
			sp.rotation if sp.rotation != "" else ("0.0" if sp.flat else "quaternion.identity"),
			x, "true" if sp.owner != "" else "false", sp.owner if sp.owner != "" else "default"], "line": s.line})
		return true
	return false


# ---------------------------------------------------------------------------
# Expressions

func expr(e: Dictionary, target := false) -> Array:
	match e.k:
		"num":
			return [e.text, "float" if e.is_float else "int"]
		"bool":
			return ["true" if e.value else "false", "bool"]
		"null":
			return ["default", "Null"]
		"str":
			err(e, "PGD0012", "text isn't simulated state: a String belongs to this machine's code (_process, a view).")
			return ["", ""]
		"paren":
			var r := expr(e.e)
			return ["(" + r[0] + ")", r[1]]
		"unary":
			var r := expr(e.e)
			var op: String = {"not": "!", "!": "!", "-": "-", "+": "+"}.get(e.op, e.op)
			if op == "!" and r[0].begins_with("!") and r[0].substr(1).is_valid_identifier():
				return [r[0].substr(1), "bool"]   # `not hit.is_empty()`
			return [op + r[0], "bool" if op == "!" else r[1]]
		"binary":
			return _binary(e)
		"ternary":
			var c := expr(e.cond)
			var a := expr(e.a)
			var b := expr(e.b)
			return ["(%s ? %s : %s)" % [c[0], a[0], b[0]], a[1]]
		"name":
			return _name(e, target)
		"attr":
			return _attr(e, target)
		"call":
			return _call(e)
		"index":
			if e.obj.k == "name" and locals.get(e.obj.id, "") == "Ray" and e.index.k == "str" and not target:
				return _ray_field(e, e.obj.id, e.index.text)
			# cast_motion's [safe, unsafe] fractions, one in the match
			if e.obj.k == "name" and locals.get(e.obj.id, "") == "Motion" and e.index.k == "num" and not e.index.is_float and not target:
				return ["%s_fraction" % e.obj.id, "float"]
		"array", "dictionary":
			err(e, "PGD0029", "an %s isn't the match's state yet: a simulated script holds ints, floats, bools, vectors and quaternions in its fields, and counts with `for i in range(n):`." % e.k)
			return ["", ""]
	err(e, "PGD0013", "this expression isn't lowered in simulated code yet.")
	return ["", ""]


func _binary(e: Dictionary) -> Array:
	var op: String = {"and": "&&", "or": "||", "&&": "&&", "||": "||"}.get(e.op, e.op)
	if op == "is" or op == "as":
		return _is_as(e, op)
	if op in ["==", "!="]:
		var l_rw: bool = e.l.k == "name" and locals.get(e.l.id, "") == "RewindSpace"
		var r_rw: bool = e.r.k == "name" and locals.get(e.r.id, "") == "RewindSpace"
		if (l_rw and e.r.k == "null") or (r_rw and e.l.k == "null"):
			var sid: String = e.l.id if l_rw else e.r.id
			return [("!" if op == "==" else "") + sid + "_ok", "bool"]
	var l := expr(e.l)
	var r := expr(e.r)
	if op == "**":
		return ["Math.Pow(%s, %s)" % [l[0], r[0]], "float"]
	if op == "in":
		err(e, "PGD0014", "`in` isn't lowered in simulated code yet.")
		return ["", ""]
	var type: String = l[1]
	if op in ["==", "!=", "<", ">", "<=", ">=", "&&", "||"]:
		type = "bool"
	elif l[1] == "int" and r[1] == "float":
		type = "float"
	elif l[1] in ["int", "float"] and r[1].begins_with("Vector"):
		type = r[1]
	elif l[1] == "Quaternion" and r[1] == "Vector3":
		type = "Vector3"
	return ["%s %s %s" % [l[0], op, r[0]], type]


# `other.hp -= 1` of a node held in a variable, a parameter or a field, typed with a simulated class: its component
# edited through the World where it is, `world.Edit<Target>(other, edited) { edited.hp -= 1; }`. Nothing happens
# when it's gone, as GDScript's would fail on a freed node.
func _other_assign(s: Dictionary, pad: String, out: Array) -> bool:
	var t: Dictionary = s.target
	if t.k != "attr" or t.obj.k != "name" or t.obj.id == "self":
		return false
	var id: String = t.obj.id
	if not (renamed.has(id) or locals.has(id) or (not info.is_empty() and lower.declaring(info.name, "fields", id) != "")):
		return false
	var o := _name(t.obj, false)
	# Its place, `other.global_position = v`: its body's or its Transform's, set through the World
	var place: String = {"global_position": "PositionOf", "position": "LocalPositionOf", "quaternion": "RotationOf"}.get(t.name, "")
	if place != "" and o[1].begins_with("Entity") and not lower.declaring(o[1].substr(7), "fields", t.name) and o[0] != me():
		var v := expr(s.value)
		if v[0] == "":
			return true
		var value: String = v[0]
		if s.op != "=":
			lower._helpers_used[place] = true
			value = "Godot.%s(world, %s) %s (%s)" % [place, o[0], s.op.substr(0, s.op.length() - 1), v[0]]
		lower._helpers_used["Set" + place] = true
		needs.world = 2
		out.append({"text": "%sGodot.Set%s(world, %s, %s);" % [pad, place, o[0], value], "line": s.line})
		return true
	if not o[1].begins_with("Entity:") or lower.declaring(o[1].substr(7), "fields", t.name) == "":
		return false
	if o[1].substr(7) == info.get("name", "") and o[0] == me():
		return false
	var cls: String = lower.declaring(o[1].substr(7), "fields", t.name)
	var v := expr(s.value)
	if v[0] == "":
		return true
	needs.world = 2
	out.append({"text": "%sworld.Edit<%s>(%s, edited) { edited.%s %s %s; }" % [pad, cls, o[0], t.name, s.op, v[0]], "line": s.line})
	return true


# `x is Player`: whether the entity has the class; `x as Bullet`: the same value, of that class
func _is_as(e: Dictionary, op: String) -> Array:
	var l := expr(e.l)
	var r: Dictionary = e.r
	if r.k != "name":
		err(r, "PGD0067", "`%s` takes a class's name." % op)
		return ["", ""]
	var cls: String = r.id
	if op == "as":
		if l[1] == "Instance" or l[1].begins_with("Instance:"):
			return [l[0], "Instance:" + cls]
		if l[1].begins_with("Entity"):
			return [l[0], "Entity:" + cls if lower._classes.has(cls) else "Entity"]
		return l
	if not l[1].begins_with("Entity"):
		if l[1] != "":
			err(e, "PGD0067", "`is` asks what another node is: this is a %s." % l[1])
		return ["", ""]
	needs.world = maxi(needs.world, 1)
	if lower._classes.has(cls):
		return ["world.Has<%s>(%s)" % [cls, l[0]], "bool"]
	if cls in ["RigidBody3D", "SimulatedRigidBody3D", "RigidBody2D", "SimulatedRigidBody2D"]:
		lower._helpers_used["IsDynamic"] = true
		return ["Godot.IsDynamic(world, %s)" % l[0], "bool"]
	if cls in ["PhysicsBody3D", "CollisionObject3D", "PhysicsBody2D", "CollisionObject2D"]:
		return ["world.Has<%s.Body>(%s)" % [lower.box(), l[0]], "bool"]
	if cls in ["CharacterBody2D", "SimulatedCharacterBody2D"]:
		return ["world.Has<GodotCharacter2D>(%s)" % l[0], "bool"]
	if cls in PurrLower.NODE_TYPES:
		return ["%s != default" % l[0], "bool"]
	err(r, "PGD0067", "`is %s`: a simulated node is asked for a simulated class, %s." % [cls, "RigidBody2D, CharacterBody2D or PhysicsBody2D" if lower.flat else "RigidBody3D or PhysicsBody3D"])
	return ["", ""]


func _name(e: Dictionary, target: bool) -> Array:
	var id: String = e.id
	if renamed.has(id):
		return [renamed[id], locals.get(id, "")]
	if locals.has(id):
		var t: String = locals[id]
		if t.begins_with("Row:"):
			return [id + ".entity", "Entity:" + t.substr(4)]
		if t.begins_with("Spawn:"):
			err(e, "PGD0065", "`%s` is a scene being instantiated: set its fields, then add it with add_child(%s); after that it's the match's, and reached by a signal." % [id, id])
			return ["", ""]
		if t == "Ray":
			return [id + "_found", "bool"]   # `if hit:`, as a Dictionary that isn't empty
		if t == "RewindSpace":
			return [id + "_ok", "bool"]   # `if space:` / `if not space:`
		if t == "Space" or t == "RayQuery":
			err(e, "PGD0077", "`%s` is used to cast a ray, `intersect_ray`, and nothing else in simulated code." % id)
			return ["", ""]
		if t == "ShapeQuery" or t.begins_with("Shape:") or t == "Motion":
			err(e, "PGD0089", "`%s` is used in a shape query, set and passed to `intersect_shape` or `cast_motion`%s, and nothing else in simulated code." % [id, ", its fraction read as `%s[0]`" % id if t == "Motion" else ""])
			return ["", ""]
		if t == "ShapeHits":
			return ["(%s.count > 0)" % id, "bool"]   # `if hits:`, as an Array that isn't empty
		if id == delta_name:
			delta_used = true
		return [id, t]
	var k := _const(const_class, id)
	if not k.is_empty():
		return k
	if not info.is_empty() and info.fields.has(id):
		needs.comp = 2 if target else maxi(needs.comp, 1)
		var t := lower._ctx_type(info.fields[id].type)
		return ["%s.%s" % [comp, id], t]
	# An ancestor's field (`extends Enemy`): its component, which this entity has too
	var owner := lower.declaring(info.get("name", ""), "fields", id)
	if owner != "":
		needs.parents[owner] = 2 if target else maxi(needs.parents.get(owner, 0), 1)
		return ["%s.%s" % [PurrLower._comp_name(owner), id], lower._ctx_type(lower._classes[owner].fields[id].type)]
	if not info.is_empty() and info.local_fields.has(id):
		err(e, "PGD0074", "`%s` is this machine's field (its name starts with `_`), and the match doesn't have it: read it from _process or another `_` function, or drop the `_` to make it the match's state." % id)
		return ["", ""]
	if not info.is_empty() and lower.declaring(info.name, "signals", id) != "":
		return [me(), "Signal:" + id]
	var layer := _is_layer_name(e)
	if layer != "":
		if target:
			err(e, "PGD0090", "a simulated body's `collision_%s` is set alone, `collision_%s = 4`, or with `set_collision_%s_value(3, true)`." % [layer, layer, layer])
			return ["", ""]
		_layers_read(false)
		return ["int(layers.%s)" % layer, "int"]   # Provisional: layer 32 doesn't fit a simulated int (Purr's is 32-bit)
	var xf := _transform(id, e, target)
	if not xf.is_empty():
		return xf
	match id:
		"PI", "TAU":
			return ["Math." + id, "float"]
		"INF", "NAN":
			err(e, "PGD0016", "`%s` has no place in the match: an infinity or a NaN doesn't stay the same on every machine." % id)
			return ["", ""]
		"self":
			return [me(), "Entity:" + info.get("name", "")]
		"multiplayer":
			return ["", "Multiplayer"]
	if kind == "const":
		err(e, "PGD0017", "a field's first value is a literal (`= 2.0`, `= Vector3(0, 1, 0)`): `%s` can't be worked out before the match." % id)
		return ["", ""]
	err(e, "PGD0018", "`%s` isn't a field of this script, a local or anything simulated code reads: a node of the scene is this machine's, and is reached from _process." % id)
	return ["", ""]


# The node's own place: its Transform, or its body's for a physics body
func _transform(id: String, e: Dictionary, target: bool) -> Array:
	var map := {}
	if info.get("base", "") in PurrLower.FLAT_BASES:
		return _transform_2d(id, e, target)
	if body_class:
		map = {"position": ["body.position", "Vector3"], "global_position": ["body.position", "Vector3"],
			"quaternion": ["body.rotation", "Quaternion"], "linear_velocity": ["body.velocity", "Vector3"],
			"angular_velocity": ["body.angularVelocity", "Vector3"], "rewind": ["body.rewind", "bool"]}
	else:
		map = {"position": ["transform.localPosition", "Vector3"], "global_position": ["transform.position", "Vector3"],
			"quaternion": ["transform.localRotation", "Quaternion"], "scale": ["transform.localScale", "Vector3"]}
	if map.has(id):
		if info.is_empty():
			return []
		needs.xf = 2 if target else maxi(needs.xf, 1)
		return map[id]
	if id in ["rotation", "rotation_degrees", "global_rotation", "transform", "global_transform", "basis", "scale"]:
		err(e, "PGD0015", "`%s` isn't lowered yet: a simulated node's rotation is `quaternion` (a Quaternion), its place `position` or `global_position`%s." % [id, ", and a physics body's size is its shapes'" if body_class and id == "scale" else ""])
		return ["", ""]
	return []


# A 2D body's own place, turn and speeds: its Box2D.Body's (a body is in the world, under nothing, so its position is
# its global_position), and a character's velocity its GodotCharacter2D's (what move_and_slide moves it by)
func _transform_2d(id: String, e: Dictionary, target: bool) -> Array:
	var map := {"position": ["body.position", "Vector2"], "global_position": ["body.position", "Vector2"],
		"rotation": ["body.angle", "float"], "global_rotation": ["body.angle", "float"], "rewind": ["body.rewind", "bool"]}
	if info.base == "SimulatedCharacterBody2D":
		if id == "velocity":
			needs.character = 2 if target else maxi(needs.character, 1)
			return ["character.velocity", "Vector2"]
		if id in ["linear_velocity", "angular_velocity"]:
			err(e, "PGD0015", "a CharacterBody2D moves by its `velocity` and move_and_slide(): `%s` is a RigidBody2D's." % id)
			return ["", ""]
	elif info.base != "SimulatedArea2D":
		map["linear_velocity"] = ["body.velocity", "Vector2"]
		map["angular_velocity"] = ["body.spin", "float"]
	if map.has(id):
		needs.xf = 2 if target else maxi(needs.xf, 1)
		return map[id]
	if id in ["rotation_degrees", "global_rotation_degrees", "transform", "global_transform", "scale", "global_scale", "skew"]:
		err(e, "PGD0015", "`%s` isn't lowered yet: a simulated 2D body's turn is `rotation` (radians), its place `position` or `global_position`%s." % [id, ", and its size is its shapes'" if "scale" in id else ""])
		return ["", ""]
	return []


# Another node's place, `other.global_position`, `.position`, `.quaternion`: its body's, or its Transform's, as the
# match has it now (zero once it's gone). Read, not set: it moves by its own code, or a signal it handles. [] for a
# name that isn't one of these.
func _other_place(e: Dictionary, entity: String, name: String, target: bool) -> Array:
	if lower.flat:
		# A 2D node's: its body's, in the world (Godot.PositionOf2D, AngleOf2D)
		var flat_helper: String = {"global_position": "PositionOf2D", "position": "PositionOf2D", "rotation": "AngleOf2D",
			"global_rotation": "AngleOf2D"}.get(name, "")
		if flat_helper == "":
			return []
		if target:
			err(e, "PGD0060", "another node's `%s` is read here, not set: it moves by its own code, so emit a signal it handles and set it there." % name)
			return ["", ""]
		lower._helpers_used[flat_helper] = true
		needs.world = maxi(needs.world, 1)
		return ["Godot.%s(world, %s)" % [flat_helper, entity], "float" if flat_helper == "AngleOf2D" else "Vector2"]
	var helper: String = {"global_position": "PositionOf", "position": "LocalPositionOf", "quaternion": "RotationOf"}.get(name, "")
	if helper == "":
		return []
	if target:
		err(e, "PGD0060", "another node's `%s` is read here, not set: it moves by its own code, so emit a signal it handles and set it there." % name)
		return ["", ""]
	lower._helpers_used[helper] = true
	needs.world = maxi(needs.world, 1)
	return ["Godot.%s(world, %s)" % [helper, entity], "Quaternion" if name == "quaternion" else "Vector3"]


func _attr(e: Dictionary, target: bool) -> Array:
	var obj: Dictionary = e.obj
	var name: String = e.name
	if obj.k == "name" and obj.id == "self":
		return _name({"k": "name", "id": name, "line": e.line, "col": e.col}, target)
	# An events autoload's signal (`Events.round_over`, the script extends SimulatedEvents): the whole match's
	if obj.k == "name" and not locals.has(obj.id) and lower._autoloads.has(obj.id):
		if lower._signals.get(name, {}).get("world", "") == obj.id:
			return ["", "WorldSignal:" + name]
		err(e, "PGD0083", "`%s.%s` isn't a signal %s declares: simulated code reaches an events autoload's signals, `%s.<signal>.emit(...)`, and nothing else of it." % [obj.id, name, obj.id, obj.id])
		return ["", ""]
	# basis.x/y/z: the node's own axes, as Godot's Basis columns are (scaled, for a node that isn't a body)
	if obj.k == "name" and obj.id == "basis" and not locals.has("basis") and not info.get("fields", {}).has("basis") \
			and name in ["x", "y", "z"]:
		if target:
			err(e, "PGD0028", "`basis.%s` is read in simulated code, not set: set `quaternion`." % name)
			return ["", ""]
		needs.xf = maxi(needs.xf, 1)
		var rot := "body.rotation" if body_class else "transform.localRotation"
		var axis: String
		if body_class:
			axis = {"x": "1.0, 0.0, 0.0", "y": "0.0, 1.0, 0.0", "z": "0.0, 0.0, 1.0"}[name]
		else:
			axis = {"x": "transform.localScale.x, 0, 0", "y": "0, transform.localScale.y, 0", "z": "0, 0, transform.localScale.z"}[name]
		return ["(%s * float3(%s))" % [rot, axis], "Vector3"]
	if obj.k == "name" and obj.id in ["Vector3", "Vector2"] and not locals.has(obj.id):
		var three: bool = obj.id == "Vector3"
		var c := {"ZERO": "0, 0, 0", "ONE": "1, 1, 1", "UP": "0, 1, 0", "DOWN": "0, -1, 0", "LEFT": "-1, 0, 0",
			"RIGHT": "1, 0, 0", "FORWARD": "0, 0, -1", "BACK": "0, 0, 1"} if three else \
			{"ZERO": "0, 0", "ONE": "1, 1", "UP": "0, -1", "DOWN": "0, 1", "LEFT": "-1, 0", "RIGHT": "1, 0"}
		if c.has(name):
			return ["float%d(%s)" % [3 if three else 2, c[name]], obj.id]
	if obj.k == "name" and obj.id == "Quaternion" and name == "IDENTITY":
		return ["quaternion.identity", "Quaternion"]
	# Another script's const, `Target.SWAY`
	if obj.k == "name" and not locals.has(obj.id) and lower._classes.has(obj.id):
		var k := _const(obj.id, name)
		if not k.is_empty():
			if target:
				err(e, "PGD0031", "`%s.%s` is a constant: it isn't set." % [obj.id, name])
				return ["", ""]
			return k
	if obj.k == "name" and locals.get(obj.id, "") == "Ray":
		if target:
			err(e, "PGD0079", "what a ray hit is read, not set.")
			return ["", ""]
		return _ray_field(e, obj.id, name)
	# What a shape overlapped, `for r in hits: r.collider`: the entity itself
	if obj.k == "name" and locals.get(obj.id, "") == "ShapeHit":
		if name != "collider" or target:
			err(e, "PGD0089", "a simulated shape query's result has `collider` (the body it met), read: `%s` isn't lowered yet." % name)
			return ["", ""]
		return [obj.id, "Entity"]
	# A node found by Simulated.find_all: its fields read, its signals emitted
	if obj.k == "name" and str(locals.get(obj.id, "")).begins_with("Row:"):
		var cls: String = locals[obj.id].substr(4)
		var ci: Dictionary = lower._classes[cls]
		var row_place := _other_place(e, obj.id + ".entity", name, target)
		if not row_place.is_empty():
			return row_place
		if ci.fields.has(name):
			if target:
				err(e, "PGD0059", "`%s.%s` is another node's field: a node found by find_all is read here; change it by emitting a signal it handles." % [obj.id, name])
				return ["", ""]
			needs.queries[cls] = true
			return ["%s.%s.%s" % [obj.id, PurrLower._comp_name(cls), name], lower._ctx_type(ci.fields[name].type)]
		var owner := lower.declaring(cls, "fields", name)
		if owner != "" and not target:
			# A field its class inherits: the ancestor's component, through the World
			needs.world = maxi(needs.world, 1)
			return ["world.Get<%s>(%s.entity).%s" % [owner, obj.id, name], lower._ctx_type(lower._classes[owner].fields[name].type)]
	var o := expr(obj, target)
	if o[1] == "":
		return ["", ""]
	if o[1].begins_with("Vector") and name in ["x", "y", "z", "w"]:
		return ["%s.%s" % [o[0], name], "int" if o[1].ends_with("i") else "float"]
	if o[1] == "Quaternion" and name in ["x", "y", "z", "w"]:
		return ["%s.value.%s" % [o[0], name], "float"]
	if o[1].begins_with("Entity"):
		if lower._signals.get(name, {}).has("world"):
			err(e, "PGD0083", "`%s` is %s's signal, the whole match's, not a node's: emit it as `%s.%s.emit(...)`." % [name, lower._signals[name].world, lower._signals[name].world, name])
			return ["", ""]
		if lower._signals.has(name):
			return [o[0], "Signal:" + name]
		var place := _other_place(e, o[0], name, target)
		if not place.is_empty():
			return place
		# Another node of a simulated class: its field as the match has it (its class's default when it's gone)
		var other: String = o[1].substr(7) if o[1].begins_with("Entity:") else ""
		var owner := lower.declaring(other, "fields", name)   # its class or the ancestor that declares it
		if owner != "":
			if target:
				err(e, "PGD0060", "another node's `%s` is set whole (`node.%s = ...`, `+=`), not a part of it: or change it in a signal's handler on that node." % [name, name])
				return ["", ""]
			needs.world = maxi(needs.world, 1)
			return ["world.Get<%s>(%s).%s" % [owner, o[0], name], lower._ctx_type(lower._classes[owner].fields[name].type)]
		if other == "":
			err(e, "PGD0060", "`%s` of a node whose class isn't known here: say it, `(node as Target).%s`, or type the variable (`var t: Target`)." % [name, name])
		else:
			err(e, "PGD0060", "%s has no field `%s` the match holds: a field with `_` is that machine's own, and a node's place is read from its own script." % [other, name])
		return ["", ""]
	err(e, "PGD0019", "`%s` of a %s isn't lowered yet." % [name, o[1]])
	return ["", ""]


const MATH := {"abs": "Abs", "absf": "Abs", "absi": "Abs", "sign": "Sign", "signf": "Sign", "signi": "Sign",
	"min": "Min", "minf": "Min", "mini": "Min", "max": "Max", "maxf": "Max", "maxi": "Max", "clamp": "Clamp",
	"clampf": "Clamp", "clampi": "Clamp", "floor": "Floor", "floorf": "Floor", "ceil": "Ceil", "ceilf": "Ceil",
	"round": "Round", "roundf": "Round", "sqrt": "Sqrt", "sin": "Sin", "cos": "Cos", "tan": "Tan", "asin": "Asin",
	"acos": "Acos", "atan": "Atan", "atan2": "Atan2", "pow": "Pow", "exp": "Exp", "log": "Log", "lerp": "Lerp",
	"lerpf": "Lerp", "deg_to_rad": "Radians", "rad_to_deg": "Degrees", "smoothstep": "SmoothStep"}
const VECTOR_METHODS := {"length": ["Length", "float"], "length_squared": ["LengthSq", "float"],
	"normalized": ["Normalize", ""], "dot": ["Dot", "float"], "cross": ["Cross", ""],
	"distance_to": ["Distance", "float"], "distance_squared_to": ["DistanceSq", "float"], "lerp": ["Lerp", ""],
	"abs": ["Abs", ""], "floor": ["Floor", ""], "ceil": ["Ceil", ""]}


func _call(e: Dictionary) -> Array:
	var callee: Dictionary = e.callee
	# Input's arguments are a key's constant or an action's name, read as written; print's text is kept as text
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Input" and not locals.has("Input"):
		return _input(e, callee.name)
	if callee.k == "name" and callee.id == "print":
		return _print(e)
	if (callee.k == "name" and callee.id == "super") or (callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "super"):
		return _super_call(e, fname if callee.k == "name" else callee.name)
	if callee.k == "attr" and callee.obj.k == "name" and locals.get(callee.obj.id, "") == "Ray" and callee.name == "is_empty":
		return ["!%s_found" % callee.obj.id, "bool"]
	var getter: String = callee.id if callee.k == "name" else (callee.name if callee.obj.k == "name" and callee.obj.id == "self" else "")
	if body_class and getter in ["get_collision_layer_value", "get_collision_mask_value"]:
		var n := _const_int(e.args[0]) if e.args.size() == 1 else -1
		if n < 1 or n > 32:
			err(e, "PGD0090", "`%s` takes a layer's number written there, 1 to 32: `%s(3)`." % [getter, getter])
			return ["", ""]
		_layers_read(false)
		return ["((layers.%s & 0x%x) != 0)" % ["layer" if getter.contains("layer") else "mask", 1 << (n - 1)], "bool"]
	if callee.k == "attr" and callee.obj.k == "name" and locals.get(callee.obj.id, "") == "ShapeHits":
		if callee.name == "is_empty":
			return ["(%s.count == 0)" % callee.obj.id, "bool"]
		if callee.name == "size":
			return ["%s.count" % callee.obj.id, "int"]
		err(e, "PGD0089", "what a simulated shape query found is counted, `size()` and `is_empty()`, and gone through, `for r in %s:`." % callee.obj.id)
		return ["", ""]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Simulated" and callee.name == "find_all":
		if e.args.size() != 1 or e.args[0].k != "name" or not lower._classes.has(e.args[0].id):
			err(e, "PGD0068", "`Simulated.find_all` takes a simulated class: `Simulated.find_all(Enemy)`.")
			return ["", ""]
		var cls: String = e.args[0].id
		needs.queries[cls] = needs.queries.get(cls, false)
		return ["every" + cls, "Query:" + cls]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Basis" and callee.name == "looking_at":
		if e.args.is_empty():
			return ["", ""]
		var d := expr(e.args[0])
		var up: String = expr(e.args[1])[0] if e.args.size() > 1 else "float3(0, 1, 0)"
		return ["quaternion.LookRotation(-(%s), %s)" % [d[0], up], "Basis"]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "multiplayer" and callee.name == "get_remote_sender_id":
		if kind != "command":
			err(e, "PGD0069", "`multiplayer.get_remote_sender_id()` is who sent a command: read it in an @rpc function.")
			return ["", ""]
		return ["sender", "PlayerID"]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "RandomNumberGenerator" and not locals.has("RandomNumberGenerator"):
		err(e, "PGD0020", "`RandomNumberGenerator` isn't used in simulated code (the match seeds its own deterministic random): use `randf()`, `randi()`, `randf_range()`, or `randi_range()` instead.")
		return ["", ""]
	if callee.k == "name" and callee.id in ["preload", "load"]:
		if e.args.size() != 1 or e.args[0].k != "str" or not str(e.args[0].text).ends_with(".tscn") and not str(e.args[0].text).ends_with(".scn"):
			err(e, "PGD0070", "`%s` in simulated code takes a scene's path: `preload(\"res://bullet.tscn\")`." % callee.id)
			return ["", ""]
		return [str(lower.scene_of(e.args[0].text)), "PackedScene"]
	# Calls on a node: this one (a bare name or self.) or another
	var on_self: bool = callee.k == "name" or (callee.obj.k == "name" and callee.obj.id == "self")
	var name: String = callee.id if callee.k == "name" else callee.name
	if on_self and not info.is_empty():
		var own := _own_call(e, name)
		if not own.is_empty():
			return own
	var args := []
	for a in e.args:
		args.append(expr(a))
	var texts := PackedStringArray()
	for a in args:
		texts.append(a[0])
	var joined := ", ".join(texts)
	if callee.k == "name":
		match name:
			"Vector3": return ["float3(%s)" % joined, "Vector3"]
			"Vector2": return ["float2(%s)" % joined, "Vector2"]
			"Vector3i": return ["int3(%s)" % joined, "Vector3i"]
			"Vector2i": return ["int2(%s)" % joined, "Vector2i"]
			"Color": return ["Color(%s)" % joined, "Color"]
			"Quaternion":
				if args.size() == 1 and args[0][1] == "Basis":
					return [args[0][0], "Quaternion"]
				if args.size() == 2:
					return ["quaternion.AxisAngle(%s)" % joined, "Quaternion"]
				return ["quaternion(%s)" % joined, "Quaternion"]
			"int": return ["int(%s)" % joined, "int"]
			"float": return ["float(%s)" % joined, "float"]
			"is_instance_valid":
				return ["%s != default" % joined, "bool"]
		if MATH.has(name):
			var type: String = args[0][1] if not args.is_empty() else "float"
			if name.ends_with("f"):
				type = "float"
			return ["Math.%s(%s)" % [MATH[name], joined], type]
		if name in ["randf", "randi", "randf_range", "randi_range"]:
			if kind == "const":
				err(e, "PGD0017", "a field's first value is a literal (`= 2.0`, `= Vector3(0, 1, 0)`): `%s()` can't be worked out before the match." % name)
				return ["", ""]
			match name:
				"randf":
					if args.size() != 0:
						err(e, "PGD0020", "`randf()` takes no arguments; for a range, use `randf_range(from, to)`.")
						return ["", ""]
					return ["Random.NextFloat()", "float"]
				"randi":
					if args.size() != 0:
						err(e, "PGD0020", "`randi()` takes no arguments; for a range, use `randi_range(from, to)`.")
						return ["", ""]
					return ["Random.NextInt()", "int"]
				"randf_range":
					if args.size() != 2:
						err(e, "PGD0020", "`randf_range(from, to)` takes two arguments: `randf_range(0.0, 1.0)`.")
						return ["", ""]
					if args[0][0] == "" or args[1][0] == "":
						return ["", ""]
					return ["Random.NextFloat(%s, %s)" % [args[0][0], args[1][0]], "float"]
				"randi_range":
					if args.size() != 2:
						err(e, "PGD0020", "`randi_range(from, to)` takes two arguments: `randi_range(1, 6)`.")
						return ["", ""]
					if args[0][0] == "" or args[1][0] == "":
						return ["", ""]
					# Godot's randi_range(from, to) is inclusive on both ends; Purr's Random.NextInt(min, max) excludes max
					var hi: String = "%s + 1" % args[1][0] if e.args[1].k in ["num", "name", "attr", "call"] else "(%s) + 1" % args[1][0]
					return ["Random.NextInt(%s, %s)" % [args[0][0], hi], "int"]
		if name in ["randomize", "seed", "randfn", "rand_from_seed"]:
			err(e, "PGD0020", "`%s` isn't used in simulated code (the match seeds its own deterministic random): use `randf()`, `randi()`, `randf_range()`, or `randi_range()` instead." % name)
			return ["", ""]
		err(e, "PGD0021", "`%s(...)` isn't a function simulated code can call yet." % name)
		return ["", ""]
	var o := expr(callee.obj)
	if o[1] == "":
		return ["", ""]
	if o[1].begins_with("Signal:") and name == "emit":
		return _emit_signal(e, o[0], o[1].substr(7), args)
	if o[1].begins_with("WorldSignal:") and name == "emit":
		return _emit_signal(e, "", o[1].substr(12), args)
	if o[1] == "PackedScene" and name == "instantiate":
		return [o[0], "Instance"]
	if o[1].begins_with("Row:"):
		var row := _other_call(e, o[0] + ".entity", o[1].substr(4), name, texts)
		if not row.is_empty():
			return row
	if o[1].begins_with("Entity"):
		match name:
			"queue_free":
				return ["%s.Destroy()" % o[0], "void"]
			"apply_central_impulse":
				needs.world = 2
				lower._helpers_used["Impulse"] = true
				return ["Godot.Impulse(world, %s, %s)" % [o[0], joined], "void"]
			"get_multiplayer_authority":
				needs.world = maxi(needs.world, 1)
				lower._helpers_used["AuthorityOf"] = true
				return ["Godot.AuthorityOf(world, %s)" % o[0], "PlayerID"]
		if o[1].begins_with("Entity:"):
			var call := _other_call(e, o[0], o[1].substr(7), name, texts)
			if not call.is_empty():
				return call
		elif lower._classes.values().any(func(c): return c.funcs.any(func(f): return f.name == name)):
			err(e, "PGD0071", "`%s()` of a node whose class isn't known here: say it, `(node as Target).%s()`, or type the variable (`var t: Target`)." % [name, name])
			return ["", ""]
		err(e, "PGD0071", "`%s()` of another node isn't lowered yet: emit a signal it handles." % name)
		return ["", ""]
	if o[1].begins_with("Vector") and VECTOR_METHODS.has(name):
		var m: Array = VECTOR_METHODS[name]
		var rest := [o[0]]
		rest.append_array(texts)
		return ["Math.%s(%s)" % [m[0], ", ".join(rest)], m[1] if m[1] != "" else o[1]]
	if o[1] == "Quaternion" and name in ["normalized", "inverse"]:
		return ["Math.%s(%s)" % ["Normalize" if name == "normalized" else "Inverse", o[0]], "Quaternion"]
	err(e, "PGD0022", "`%s.%s(...)` isn't lowered in simulated code yet." % [o[1], name])
	return ["", ""]


# A call on this node: Godot's own methods it has in the match, and the class's helpers; [] for none of those
func _own_call(e: Dictionary, name: String) -> Array:
	if info.get("base", "") in PurrLower.FLAT_BASES:
		var flat := _own_call_2d(e, name)
		if not flat.is_empty():
			return flat
	match name:
		"queue_free":
			return ["%s.Destroy()" % me(), "void"]
		"apply_central_impulse":
			if not body_class or e.args.size() != 1:
				return []
			needs.xf = 2
			return ["body.impulse += %s" % expr(e.args[0])[0], "void"]
		"get_multiplayer_authority":
			needs.world = maxi(needs.world, 1)
			lower._helpers_used["AuthorityOf"] = true
			return ["Godot.AuthorityOf(world, %s)" % me(), "PlayerID"]
		"set_multiplayer_authority":
			if e.args.size() != 1:
				return []
			return ["%s.Add(Owner { player = %s })" % [me(), expr(e.args[0])[0]], "void"]
	# Its own functions, then those it inherits, nearest first; an ancestor's copied as a class's is that class's
	var chain: Array = info.get("chain", [info.get("name", "")])
	for i in range(chain.size() - 1, -1, -1):
		var cls: String = chain[i]
		if not lower._classes.has(cls):
			continue
		var copy: Dictionary = lower._classes[cls].copies.get(name, {})
		if not copy.is_empty() and not copy.get("rpc", false) and not name.begins_with("_"):
			called[name] = true
			return _helper_call(e, copy, cls)
		for f in lower._classes[cls].funcs:
			if f.name == name and f.read and not name.begins_with("_") and not f.get("rpc", false):
				called[name] = true
				return _helper_call(e, f, cls)
			if f.name == name and f.get("rpc", false):
				err(e, "PGD0072", "`%s` is a command (@rpc): this machine's code sends it with Simulated.command(node, &\"%s\"); simulated code calls a helper." % [name, name])
				return ["", ""]
	return []


# Godot's own methods of a 2D body this node is: a RigidBody2D's forces and impulses (a force is the step's: its
# impulse over the tick, as Godot's apply_force lasts one physics frame), a CharacterBody2D's move_and_slide and what
# its last move met. [] for none of these
#
#     apply_central_impulse(j)          body.impulse += j
#     apply_impulse(j, at)              body.impulse += j; body.turn += at.x * j.y - at.y * j.x
#     apply_force(f, at)                ... the same, times time.dt
#     apply_torque_impulse(t)           body.turn += t
#     move_and_slide()                  Godot.Characters.MoveAndSlide(physics, body, character, time.dt, <its mask's filter>)
#     is_on_floor()                     character.onFloor
func _own_call_2d(e: Dictionary, name: String) -> Array:
	var rigid: bool = info.base == "SimulatedRigidBody2D"
	var character: bool = info.base == "SimulatedCharacterBody2D"
	var n: int = e.args.size()
	var forces := {"apply_central_impulse": [1, 1, false, false], "apply_impulse": [1, 2, true, false],
		"apply_central_force": [1, 1, false, true], "apply_force": [1, 2, true, true],
		"apply_torque_impulse": [1, 1, false, false], "apply_torque": [1, 1, false, true]}
	if forces.has(name):
		if not rigid:
			err(e, "PGD0094", "`%s` is a RigidBody2D's: %s extends %s%s." % [name, info.name, info.base, ", which moves by its velocity and move_and_slide()" if character else ""])
			return ["", ""]
		var f: Array = forces[name]
		if n < f[0] or n > f[1]:
			err(e, "PGD0094", "`%s` takes %s." % [name, "a Vector2 and where on the body, from its middle (`%s(Vector2(0, -100), Vector2(8, 0))`)" % name if f[2] else ("an amount (float)" if "torque" in name else "a Vector2")])
			return ["", ""]
		var a := expr(e.args[0])
		if a[0] == "":
			return ["", ""]
		var torque := "torque" in name
		if a[1] != ("float" if torque else "Vector2"):
			err(e.args[0], "PGD0094", "`%s` takes %s: this is a %s." % [name, "a float" if torque else "a Vector2", a[1]])
			return ["", ""]
		needs.xf = 2
		var amount: String = a[0]
		if f[3]:
			needs.time = true
			amount = "(%s) * time.dt" % amount
		if torque:
			return ["body.turn += %s" % amount, "void"]
		if n == 2:
			var at := expr(e.args[1])
			if at[0] == "":
				return ["", ""]
			if at[1] != "Vector2":
				err(e.args[1], "PGD0094", "where `%s` pushes the body is a Vector2, from its middle: this is a %s." % [name, at[1]])
				return ["", ""]
			# Its turn: where it pushes across the push (Godot's position is from the body's middle, in the world's axes)
			var j := "(%s)" % amount
			return ["body.impulse += %s; body.turn += (%s).x * %s.y - (%s).y * %s.x" % [j, at[0], j, at[0], j], "void"]
		return ["body.impulse += %s" % amount, "void"]
	var states := {"is_on_floor": ["character.onFloor", "bool"], "is_on_wall": ["character.onWall", "bool"],
		"is_on_ceiling": ["character.onCeiling", "bool"], "is_on_floor_only": ["(character.onFloor && !character.onWall && !character.onCeiling)", "bool"],
		"is_on_wall_only": ["(character.onWall && !character.onFloor && !character.onCeiling)", "bool"],
		"is_on_ceiling_only": ["(character.onCeiling && !character.onFloor && !character.onWall)", "bool"],
		"get_floor_normal": ["character.floorNormal", "Vector2"], "get_wall_normal": ["character.wallNormal", "Vector2"]}
	if name == "move_and_slide" or states.has(name):
		if not character:
			err(e, "PGD0093", "`%s` is a CharacterBody2D's: %s extends %s." % [name, info.name, info.base])
			return ["", ""]
		if n != 0:
			err(e, "PGD0093", "`%s` takes nothing: a character moves by its `velocity`." % name)
			return ["", ""]
		if states.has(name):
			needs.character = maxi(needs.character, 1)
			return states[name]
		needs.xf = 2
		needs.character = 2
		needs.time = true
		needs.physics = true
		lower.physics = true
		# Cast against what its mask has: the first node of its class the build met's (Godot's is the node's own)
		return ["Godot.Characters.MoveAndSlide(physics, body, character, time.dt%s)" % PurrLower.ray_mark(lower._class_masks.get(info.name, 1)), "bool"]
	return []


# `enemy.is_alive()`, `target.score_for(player)`: a helper of another node's class (or one it inherits), handed that
# node's component, its ancestors' and its Transform or body as the match has them. It reads them: a helper that
# changes its node is that node's to call, from a signal's handler, as its fields are set there. [] for none.
func _other_call(e: Dictionary, o: String, other: String, name: String, texts: PackedStringArray) -> Array:
	if not lower._classes.has(other) or name.begins_with("_"):
		return []
	var chain: Array = lower._classes[other].get("chain", [other])
	var found := {}
	var cls := ""
	for i in range(chain.size() - 1, -1, -1):
		var c: String = chain[i]
		if not lower._classes.has(c):
			continue
		var copy: Dictionary = lower._classes[c].copies.get(name, {})
		if not copy.is_empty():
			found = copy
		for f in lower._classes[c].funcs:
			if found.is_empty() and f.name == name and f.read:
				found = f
		if not found.is_empty():
			cls = c
			break
	if found.is_empty():
		return []
	if found.get("rpc", false):
		err(e, "PGD0072", "`%s` is a command (@rpc): this machine's code sends it with Simulated.command(node, &\"%s\"); simulated code calls a helper." % [name, name])
		return ["", ""]
	var key: String = "%s.%s" % [cls, found.name]
	var n: Needs = lower._needs.get(key, Needs.new())
	# Each class below `other` that writes it again: the node runs its own class's, as Godot's does
	var variants := [[cls, found]]
	for c in lower._classes:
		var below: Array = lower._classes[c].get("chain", [])
		if c == other or not below.has(other):
			continue
		for i in range(below.size() - 1, below.find(other), -1):
			var d: String = below[i]
			var own: Dictionary = lower._classes[d].copies.get(name, {})
			if own.is_empty():
				for f in lower._classes[d].funcs:
					if f.name == name and f.read:
						own = f
			if not own.is_empty():
				if not variants.any(func(v): return v[0] == d):
					variants.append([d, own])
				break
	if variants.size() > 1 or n.comp == 2 or n.xf == 2 or n.character == 2 or n.world == 2 or n.layers == 2 or n.parents.values().has(2):
		return _call_on(o, other, name, found, variants, texts)
	# What it reads of the world and the match is this code's to hand it
	var mine := Needs.new()
	mine.time = n.time
	mine.devices = n.devices
	mine.physics = n.physics
	mine.queries = n.queries.duplicate()
	mine.world = 1
	needs.merge(mine)
	var args := Array(texts)
	var ci: Dictionary = lower._classes[cls]
	if n.comp > 0:
		args.append("world.Get<%s>(%s)" % [cls, o])
	for p in n.parents:
		args.append("world.Get<%s>(%s)" % [p, o])
	if n.xf > 0:
		args.append("world.Get<%s>(%s)" % [lower.box() + ".Body" if PurrLower.BASES[ci.base] != "" else "Transform", o])
	if n.character > 0:
		args.append("world.Get<GodotCharacter2D>(%s)" % o)
	if n.time:
		args.append("time")
	if n.devices:
		args.append("devices")
	if n.world > 0:
		args.append("world")
	if n.physics:
		args.append("physics")
	for q in n.queries:
		args.append("every" + q)
	if n.me:
		args.append(o)
	var ret := lower._ctx_type(found.ret) if found.ret != "" and found.ret != "void" else "void"
	return ["%s_%s(%s)" % [cls, found.name, ", ".join(args)], ret]


# A helper of another node that changes it, or that a class below `other` writes again: `Godot.Call_Enemy_hurt(world,
# enemy, 2)`, a function the lowering writes once a helper, which edits through the World what the helper changes, as
# another node's field is set (`_other_assign`), and runs the version of the node's own class, the most derived first:
#
#     int Call_Enemy_hurt(mut World world, Entity e, int a0)
#     {
#         mut int r = default;
#         if (world.Has<Boss>(e))
#         {
#             world.Edit<Boss>(e, c0), world.Edit<Enemy>(e, c1) { r = Boss_hurt(a0, c0, c1); }
#         }
#         else
#         {
#             world.Edit<Enemy>(e, c0) { r = Enemy_hurt(a0, c0); }
#         }
#         return r;
#     }
#
# A node that's gone runs nothing and gives the type's default, as a field of one reads.
func _call_on(o: String, other: String, name: String, base: Dictionary, variants: Array, texts: PackedStringArray) -> Array:
	var ret := "void"
	if base.ret != "" and base.ret != "void":
		ret = lower._purr_type(base.ret)
	var params := PackedStringArray()
	var given := PackedStringArray()
	for i in base.params.size():
		params.append("%s a%d" % [lower._purr_type(base.params[i].type), i])
		given.append("a%d" % i)
	# What the versions read of the match besides the node: the caller's to hand on
	var mine := Needs.new()
	mine.world = 1
	var arms := []
	variants.sort_custom(func(a, b): return lower._classes[a[0]].get("chain", []).size() > lower._classes[b[0]].get("chain", []).size())
	for v in variants:
		var d: String = v[0]
		var n: Needs = lower._needs.get("%s.%s" % [d, v[1].name], Needs.new())
		mine.time = mine.time or n.time
		mine.devices = mine.devices or n.devices
		mine.physics = mine.physics or n.physics
		for q in n.queries:
			mine.queries[q] = mine.queries.get(q, false) or n.queries[q]
		var edits := PackedStringArray()
		var args := Array(given)
		var each := []   # [component, read (1) or edited (2)], in the helper's parameters' order (PurrLower._params)
		if n.comp > 0:
			each.append([d, n.comp])
		for p in n.parents:
			each.append([p, n.parents[p]])
		if n.xf > 0:
			each.append([lower.box() + ".Body" if PurrLower.BASES[lower._classes[d].base] != "" else "Transform", n.xf])
		if n.character > 0:
			each.append(["GodotCharacter2D", n.character])
		for c in each:
			if c[1] == 2:
				edits.append("world.Edit<%s>(e, c%d)" % [c[0], edits.size()])
				args.append("c%d" % (edits.size() - 1))
			else:
				args.append("world.Get<%s>(e)" % c[0])
		for k in [["time", n.time], ["devices", n.devices]]:
			if k[1]:
				args.append(k[0])
		if n.world > 0:
			args.append("world")
		if n.physics:
			args.append("physics")
		if n.layers == 2:
			edits.append("world.Edit<GodotLayers>(e, c%d)" % edits.size())
			args.append("c%d" % (edits.size() - 1))
			edits.append("world.Edit<%s.CollisionFilter>(e, c%d)" % [lower.box(), edits.size()])
			args.append("c%d" % (edits.size() - 1))
		elif n.layers == 1:
			args.append("world.Get<GodotLayers>(e)")
		for q in n.queries:
			args.append("every" + q)
		if n.me:
			args.append("e")
		var call := "%s_%s(%s)" % [d, v[1].name, ", ".join(args)]
		if ret != "void":
			call = "r = " + call
		if edits.is_empty():
			arms.append([d, "%s;" % call])
		else:
			arms.append([d, "%s { %s; }" % [", ".join(edits), call]])
		if edits.size() > 0 or n.world == 2:
			mine.world = 2
	needs.merge(mine)
	# The function's own parameters: what any version reads of the match, as the caller has it
	var more := PackedStringArray()
	if mine.time:
		more.append("Time time")
	if mine.devices:
		more.append("Devices devices")
	if mine.physics:
		more.append("%s.Physics physics" % lower.box())
	for q in mine.queries:
		more.append("query (%s) every%s" % [("%s %s" % [q, PurrLower._comp_name(q)]) if mine.queries[q] else "with " + q, q])
	var fn := "Call_%s_%s" % [other, name]
	if not planning:
		var body := PackedStringArray()
		if ret != "void":
			body.append("        mut %s r = default;" % ret)
		for i in arms.size():
			if arms.size() == 1:
				body.append("        " + arms[i][1])
				continue
			var last: bool = i == arms.size() - 1
			body.append("        " + ("else" if last else "%sif (world.Has<%s>(e))" % ["else " if i > 0 else "", arms[i][0]]))
			body.append("        {\n            %s\n        }" % arms[i][1])
		if ret != "void":
			body.append("        return r;")
		lower._calls["%s.%s" % [other, name]] = "    %s %s(%sWorld world, Entity e%s%s%s)\n    {\n%s\n    }" % [ret, fn,
			"mut " if mine.world == 2 else "", ", " if params.size() > 0 else "", ", ".join(params),
			(", " + ", ".join(more)) if more.size() > 0 else "", "\n".join(body)]
		lower._helpers_used["Call"] = true
	var call_args := PackedStringArray(["world", o])
	call_args.append_array(texts)
	if mine.time:
		call_args.append("time")
	if mine.devices:
		call_args.append("devices")
	if mine.physics:
		call_args.append("physics")
	for q in mine.queries:
		call_args.append("every" + q)
	return ["Godot.%s(%s)" % [fn, ", ".join(call_args)], lower._ctx_type(base.ret) if ret != "void" else "void"]


# `super(...)` in `_tick` (or `super.name(...)`): the nearest ancestor's `name`, which the lowering also writes as a
# helper of that class (PurrLower.super_targets), called as an inherited helper is
func _super_call(e: Dictionary, name: String) -> Array:
	var chain: Array = info.get("chain", [])
	# Above the class that writes this function: a copy of Enemy's `_tick` as a Minion's calls Enemy's ancestor's
	var from: int = chain.find(fclass) - 1 if chain.has(fclass) else chain.size() - 2
	for i in range(from, -1, -1):
		var cls: String = chain[i]
		if not lower._classes.has(cls):
			continue
		for f in lower._classes[cls].funcs:
			if f.name == name and f.read:
				if not planning:
					lower._want_super(cls, f)
				return _helper_call(e, f, cls)
	err(e, "PGD0081", "`super` here calls `%s` of an ancestor of %s, and none of its ancestors has one: call a helper by its own name, or drop the `super` line." % [name, info.get("name", "this script")])
	return ["", ""]


# A call of a helper of `cls`: this class's, or an ancestor's, whose component this one hands it as a parent's
func _helper_call(e: Dictionary, f: Dictionary, cls: String) -> Array:
	var texts := []
	for a in e.args:
		texts.append(expr(a)[0])
	var key: String = "%s.%s" % [cls, f.name]
	var n: Needs = lower._needs.get(key, Needs.new())
	if cls == info.name:
		needs.merge(n)
	else:
		var mine := Needs.new()
		mine.merge(n)
		mine.comp = 0
		if n.comp > 0:
			mine.parents[cls] = maxi(mine.parents.get(cls, 0), n.comp)
		needs.merge(mine)
	if n.me:
		me()
	texts.append_array(lower._args(lower._classes[cls], n, me() if n.me else ""))
	var ret := lower._ctx_type(f.ret) if f.ret != "" and f.ret != "void" else "void"
	return ["%s_%s(%s)" % [cls, f.name, ", ".join(texts)], ret]


# node.damaged.emit(1, shooter): the event sent to that node's entity; Events.round_over.emit(3), `target` "": to the
# whole match
func _emit_signal(e: Dictionary, target: String, sig: String, args: Array) -> Array:
	var s: Dictionary = lower._signals[sig]
	if args.size() != s.params.size():
		err(e, "PGD0073", "`%s` has %d parameter%s (%s): emit it with as many." % [sig, s.params.size(), "" if s.params.size() == 1 else "s", PurrLower._signature(s.params)])
		return ["", ""]
	var fields := PackedStringArray()
	for i in args.size():
		fields.append("%s = %s" % [s.params[i].name, args[i][0]])
	if target == "":
		return ["Send(Godot.Signals.%s { %s })" % [sig, ", ".join(fields)], "void"]
	return ["%s.Send(Godot.Signals.%s { %s })" % [target, sig, ", ".join(fields)], "void"]


# print(a, b, ...): Debug.Log of the values side by side, as Godot prints them; a literal String stays text
func _print(e: Dictionary) -> Array:
	var parts := ""
	for a in e.args:
		if a.k == "str":
			parts += str(a.text).replace("\\", "\\\\").replace("\"", "\\\"").replace("{", "{{").replace("}", "}}")
			continue
		var r := expr(a)
		if r[0] == "":
			return ["", ""]
		parts += "{" + r[0] + "}"
	return ["Debug.Log($\"%s\")" % parts, "void"]


# Godot's Input in simulated code: the devices of the tick of the entity's owner (its multiplayer authority), or the
# server's for one nobody owns: the same on every machine
func _input(e: Dictionary, name: String) -> Array:
	needs.devices = true
	match name:
		"is_physical_key_pressed", "is_key_pressed":
			var a: Dictionary = e.args[0] if not e.args.is_empty() else {}
			var key := _key_of(a)
			if key == "":
				err(e, "PGD0024", "`Input.%s` takes a key Purr's keyboard has, written as Godot's constant: `Input.%s(KEY_W)`." % [name, name])
				return ["", ""]
			return ["devices.keyboard.%s.pressed" % key, "bool"]
		"is_action_pressed", "is_action_just_pressed", "is_action_just_released", "get_action_strength":
			var action := _action_of(e, 0)
			if action == "":
				return ["", ""]
			var fn: String = {"is_action_pressed": "Held", "is_action_just_pressed": "Down",
				"is_action_just_released": "Up", "get_action_strength": "Strength"}[name]
			return ["%s.%s(devices)" % [action, fn], "float" if fn == "Strength" else "bool"]
		"get_axis":
			var neg := _action_of(e, 0)
			var pos := _action_of(e, 1)
			if neg == "" or pos == "":
				return ["", ""]
			return ["(%s.Strength(devices) - %s.Strength(devices))" % [pos, neg], "float"]
		"get_vector":
			var a := [_action_of(e, 0), _action_of(e, 1), _action_of(e, 2), _action_of(e, 3)]
			if "" in a:
				return ["", ""]
			# As Godot's: the actions' raw strengths, then one round deadzone for the whole stick, the one given or the
			# four actions' average
			var deadzone := 0.0
			if e.args.size() > 4:
				var d: Dictionary = e.args[4]
				if d.get("k", "") != "num":
					err(d, "PGD0086", "`Input.get_vector`'s deadzone is a number written there (`Input.get_vector(\"left\", \"right\", \"up\", \"down\", 0.2)`): the match reads it as the build finds it.")
					return ["", ""]
				deadzone = float(d.text)
			if deadzone < 0.0 or e.args.size() <= 4:
				deadzone = 0.0
				for i in 4:
					deadzone += lower.action_deadzone(e.args[i].text) * 0.25
			lower._vector_used = true
			return ["Godot.Vector(float2(%s.Raw(devices) - %s.Raw(devices), %s.Raw(devices) - %s.Raw(devices)), %s)" % [a[1], a[0], a[3], a[2], PurrLower._float_text(minf(deadzone, 0.99))], "Vector2"]
	err(e, "PGD0025", "`Input.%s` isn't read in simulated code yet: is_action_pressed, is_action_just_pressed, is_action_just_released, get_action_strength, get_axis, get_vector and is_physical_key_pressed are." % name)
	return ["", ""]


func _key_of(a: Dictionary) -> String:
	if a.get("k", "") != "name" or not str(a.get("id", "")).begins_with("KEY_"):
		return ""
	var key := _KEY_VALUES.get(a.id, -1) as int
	return PurrLower.key_name(key) if key >= 0 else ""


func _action_of(e: Dictionary, i: int) -> String:
	var a: Dictionary = e.args[i] if i < e.args.size() else {}
	if a.get("k", "") != "str":
		err(e, "PGD0026", "an action is named by a literal (`Input.is_action_pressed(\"jump\")`): the match reads the InputMap's actions as the build finds them.")
		return ""
	if not InputMap.has_action(a.text) and not ProjectSettings.has_setting("input/" + a.text):
		err(a, "PGD0027", "the InputMap has no action \"%s\": add it in Project Settings > Input Map, or name one it has." % a.text)
		return ""
	return lower.use_action(a.text)


const _KEY_VALUES := {"KEY_A": KEY_A, "KEY_B": KEY_B, "KEY_C": KEY_C, "KEY_D": KEY_D, "KEY_E": KEY_E, "KEY_F": KEY_F,
	"KEY_G": KEY_G, "KEY_H": KEY_H, "KEY_I": KEY_I, "KEY_J": KEY_J, "KEY_K": KEY_K, "KEY_L": KEY_L, "KEY_M": KEY_M,
	"KEY_N": KEY_N, "KEY_O": KEY_O, "KEY_P": KEY_P, "KEY_Q": KEY_Q, "KEY_R": KEY_R, "KEY_S": KEY_S, "KEY_T": KEY_T,
	"KEY_U": KEY_U, "KEY_V": KEY_V, "KEY_W": KEY_W, "KEY_X": KEY_X, "KEY_Y": KEY_Y, "KEY_Z": KEY_Z,
	"KEY_0": KEY_0, "KEY_1": KEY_1, "KEY_2": KEY_2, "KEY_3": KEY_3, "KEY_4": KEY_4, "KEY_5": KEY_5, "KEY_6": KEY_6,
	"KEY_7": KEY_7, "KEY_8": KEY_8, "KEY_9": KEY_9, "KEY_SPACE": KEY_SPACE, "KEY_ENTER": KEY_ENTER,
	"KEY_ESCAPE": KEY_ESCAPE, "KEY_TAB": KEY_TAB, "KEY_SHIFT": KEY_SHIFT, "KEY_CTRL": KEY_CTRL, "KEY_ALT": KEY_ALT,
	"KEY_UP": KEY_UP, "KEY_DOWN": KEY_DOWN, "KEY_LEFT": KEY_LEFT, "KEY_RIGHT": KEY_RIGHT}
