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
	var local_sites := {}   # declaration locations, checked once generated parameters are known
	var comp := 0        # the class's component: 0 none, 1 read, 2 written
	var parents := {}    # an ancestor's component (`extends Enemy`): class: 1 read, 2 written
	var statics := {}    # a class's simulated static singleton (<Class>Statics): class: 1 read, 2 written
	var xf := 0         # the Transform or the Box3D.Body, the same
	var time := false
	var match_time := 0  # Godot.MatchTime singleton (when _time_scaled): 0 none, 1 read, 2 written
	var devices := false
	var world := 0
	var physics := false # Box3D's world, read: a raycast
	var view_time := false # Owning player's engine-stamped ViewTime (Simulated.rewind_3d / rewind_2d)
	var queries := {}    # class: whether its rows' fields are read
	var me := false      # the entity itself (a helper's argument)
	var layers := 0      # its collision layer and mask (GodotLayers): 1 read, 2 set (and its CollisionFilter with them)
	var character := 0   # a 2D character's GodotCharacter2D (velocity, move_and_slide's state): 1 read, 2 written
	var character3d := 0 # a 3D character's GodotCharacter3D (velocity, move_and_slide's state): 1 read, 2 written
	var chunks_streaming := 0 # Chunks.Streaming singleton: 1 read, 2 written
	var behavior_agent := 0   # BehaviorTrees.Agent component: 2 written
	var behavior_trees := {}  # "<Class>.<field>": true (tree holder singletons read)
	var animator := 0         # Animator.Animated component: 1 read, 2 written

	func merge(o: Needs) -> bool:
		var before := key()
		comp = maxi(comp, o.comp)
		for p in o.parents:
			parents[p] = maxi(parents.get(p, 0), o.parents[p])
		for st in o.statics:
			statics[st] = maxi(statics.get(st, 0), o.statics[st])
		xf = maxi(xf, o.xf)
		time = time or o.time
		match_time = maxi(match_time, o.match_time)
		devices = devices or o.devices
		world = maxi(world, o.world)
		physics = physics or o.physics
		view_time = view_time or o.view_time
		for q in o.queries:
			queries[q] = queries.get(q, false) or o.queries[q]
		me = me or o.me
		layers = maxi(layers, o.layers)
		character = maxi(character, o.character)
		character3d = maxi(character3d, o.character3d)
		chunks_streaming = maxi(chunks_streaming, o.chunks_streaming)
		behavior_agent = maxi(behavior_agent, o.behavior_agent)
		animator = maxi(animator, o.animator)
		for bt in o.behavior_trees:
			behavior_trees[bt] = true
		return key() != before

	func key() -> String:
		return "%d%s%s%d%s%d%s%d%s%s%s%s%d%d%d%d%d%d%s" % [comp, parents, statics, xf, time, match_time, devices, world, physics, view_time, queries, me, layers, character, character3d, chunks_streaming, behavior_agent, animator, behavior_trees]


const TYPES := PurrLower.TYPES

var lower: PurrLower
var info: Dictionary
## "system", "event", "command", "helper" (a Purr function), "const" (a field's first value)
var kind := ""
var fname := ""          # the function being lowered: what a bare `super(...)` calls the ancestor's of
var fclass := ""         # the class that writes it (an ancestor's, for a function copied as a child's)
var planning := false    # a quiet run that only finds the helpers a function calls (`called`)
var analyzing := false   # a quiet run that only finds what a helper needs (`needs`)
var called := {}         # the helpers called, by name
var comp := ""
var body_class := false
var locals := {}
var local_raw_types := {}  # local/param name -> raw GDScript type annotation (for body-type diagnostics)
var renamed := {}        # a handler's parameter: the event's field it is
var assigned := {}
var _reparented_keep := {} # entity Purr expr -> true when reparented with keep_global_transform=true in this tick
var delta_name := ""
var delta_used := false
var fixed_side := false  # true in physics touch/part handlers (Box3D/Box2D Touched/Parted)
var sys_delta_direct := false   # SimulatedSystem: `delta` lowers directly to `time.dt`
var sys_params := {}     # SimulatedSystem param name: {kind ("comp"|"body"|"character"), cls, base, mode}
var sys_param_order: Array[String] = []
var sys_body_param := "" # SimulatedSystem explicit body param name, if any
var sys_body_base := ""  # SimulatedSystem body base (for 2D/3D body/character property lowering)
var is_global_sys := false
var view_owner := ""     # class or SimulatedSystem name used to name `Godot.Views.<Owner>_<N>`
var needs := Needs.new()
var code: Array = []
var awaits := false
var _spawns := {}        # local: {cls, scene, position, rotation, owner, line, col, done}
var _queries := {}       # a PhysicsRayQueryParameters3D local: {exclude (itself), areas}
var _rays := {}          # a hit's local: {line (its cast's), read (whether a field of it is)}
var _wait_counter := 0
## The class whose `const`s are named bare: the one being lowered, or the one a field's first value is of
var const_class := ""


func _emitting() -> bool:
	return not planning and not analyzing


func _ctx_cls() -> String:
	return info.get("name", fclass if fclass != "" else const_class)


func _init(l: PurrLower, class_info: Dictionary, k: String) -> void:
	lower = l
	info = class_info
	kind = k
	if not info.is_empty():
		comp = PurrLower._comp_name(info.name)
		body_class = PurrLower.BASES[info.base] != ""
		const_class = info.name
		view_owner = info.name


# A class's const by name: [its Purr name, its type], or [] where it has none
func _const(cls: String, name: String) -> Array:
	var owner_cls := lower.declaring(cls, "consts", name)   # its own, or an ancestor's
	if owner_cls != "":
		var k: Dictionary = lower._classes[owner_cls].consts[name]
		var t: String = k.type
		if t == "":
			t = expr(k.value)[1]
		return ["%s_%s" % [owner_cls, name], t]
	if lower._systems.has(cls) and lower._systems[cls].consts.has(name):
		var k: Dictionary = lower._systems[cls].consts[name]
		var t: String = k.type
		if t == "":
			t = expr(k.value)[1]
		return ["%s_%s" % [cls, name], t]
	return []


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
				lower.check_name(s)
				if _emitting():
					needs.local_sites[s.name] = s
				if _ray_var(s, pad, out) or _shape_var(s, pad, out, stmts.slice(i + 1)):
					continue
				if _container_var(s, pad, out):
					continue
				var r := expr(s.value) if s.value != null else ["", ""]
				var type: String = s.type
				if r[1].begins_with("Instance"):
					var cls: String = r[1].substr(9) if r[1].length() > 9 else type
					_spawn_start(s, cls, r[0], stmts.slice(i + 1), pad, out)
					continue
				if type == "Array" or (type == "" and r[1] == "EmptyArray"):
					err(s, "PGD0008", "`%s` is an untyped Array: write a typed array so the match knows its elements, like `var %s: Array[int] = []`." % [s.name, s.name])
					continue
				if type == "Dictionary" or (type == "" and r[1] == "EmptyDictionary"):
					err(s, "PGD0008", "`%s` is an untyped Dictionary: write a typed dictionary so the match knows its keys and values, like `var %s: Dictionary[int, int] = {}` (or `Dictionary[int, bool]` for a set)." % [s.name, s.name])
					continue
				var t: String = lower._ctx_type(type, _ctx_cls()) if type != "" else r[1]
				var purr := lower.purr_of_ctx(t)
				if t == "" or purr == "":
					if type.begins_with("Dictionary["):
						lower._type_error(s.line, s.col, "PGD0008", "`%s`" % s.name, type, "var %s: Dictionary[int, int] = {}" % s.name)
					else:
						err(s, "PGD0008", "`%s` needs a type the match has: `var %s: float = ...` (int, float, bool, String, Vector2, Vector3, Quaternion, Array[T], Dictionary[K, V], an enum, a simulated class)." % [s.name, s.name])
					continue
				locals[s.name] = t
				if type != "":
					local_raw_types[s.name] = type
				var rhs := ""
				if r[0] != "":
					if t.begins_with("Enum:") and r[1] == "int":
						rhs = " = %s(%s)" % [purr, r[0]]
					else:
						rhs = " = " + r[0]
				out.append({"text": "%s%s%s %s%s;" % [pad, "mut " if assigned.has(s.name) else "", purr, s.name, rhs], "line": s.line})
			"assign":
				if _query_assign(s) or _shape_assign(s, pad, out) or _layer_assign(s, pad, out) or _match_assign(s, pad, out):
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
				if str(t[0]).ends_with(".xy") and v[1] == "Vector2":
					var t_str: String = str(t[0])
					var base_xf: String = t_str.substr(0, t_str.length() - 3)
					var z_val := "1.0" if base_xf.ends_with("localScale") and s.op == "=" else "0.0"
					out.append({"text": "%s%s %s float3((%s).x, (%s).y, %s);" % [pad, base_xf, s.op, v[0], v[0], z_val], "line": s.line})
					continue
				if t[1].begins_with("Enum:") and v[1] == "int" and s.op == "=":
					out.append({"text": "%s%s = %s(%s);" % [pad, t[0], lower.purr_of_ctx(t[1]), v[0]], "line": s.line})
					continue
				out.append({"text": "%s%s %s %s;" % [pad, t[0], s.op, v[0]], "line": s.line})
			"expr":
				if _spawn_call(s, pad, out) or _layer_call(s, pad, out):
					continue
				var r := expr(s.e)
				if r[0] != "":
					var semi := "" if r[0].ends_with("}") else ";"
					out.append({"text": "%s%s%s" % [pad, r[0], semi], "line": s.line})
			"await":
				_reparented_keep.clear()
				if _is_physics_frame(s.e):
					awaits = true
					if lower._time_scaled:
						needs.match_time = maxi(needs.match_time, 1)
						out.append({"text": "%sawait Wait.Ticks(1);" % pad, "line": s.line})
						out.append({"text": "%swhile (!matchTime.fixedStep) await Wait.Ticks(1);" % pad, "line": s.line})
					else:
						out.append({"text": "%sawait Wait.Ticks(1);" % pad, "line": s.line})
					continue
				var t := _timer(s.e)
				if t == "":
					var awaited_call := _await_helper_call(s.e)
					if awaited_call != "":
						awaits = true
						out.append({"text": "%sawait %s;" % [pad, awaited_call], "line": s.line})
						continue
					err(s, "PGD0062", "simulated code awaits a timer (`await get_tree().create_timer(seconds).timeout`), one tick (`await get_tree().physics_frame`), or an async helper function of this script.")
					continue
				awaits = true
				if lower._time_scaled:
					needs.match_time = maxi(needs.match_time, 1)
					needs.time = true
					_wait_counter += 1
					var wn := "waitUntil_%d" % _wait_counter
					out.append({"text": "%sdouble %s = matchTime.ticks + Godot.MatchTimeWait(%s, time.dt);" % [pad, wn, t], "line": s.line})
					out.append({"text": "%swhile (matchTime.ticks < %s) await Wait.Ticks(1);" % [pad, wn], "line": s.line})
				else:
					out.append({"text": "%sawait Wait.Seconds(%s);" % [pad, t], "line": s.line})
			"if":
				var before_keep := _reparented_keep.duplicate()
				var after_keep := before_keep.duplicate()
				for b in s.branches.size():
					var br: Array = s.branches[b]
					var c := expr(br[0])
					out.append({"text": "%s%sif (%s)" % [pad, "else " if b > 0 else "", c[0]], "line": br[0].line})
					out.append({"text": pad + "{", "line": br[0].line})
					_reparented_keep = before_keep.duplicate()
					out.append_array(block(br[1], depth + 1))
					for rk in _reparented_keep:
						after_keep[rk] = true
					out.append({"text": pad + "}", "line": br[0].line})
				if s.else_body != null:
					out.append({"text": pad + "else", "line": s.line})
					out.append({"text": pad + "{", "line": s.line})
					_reparented_keep = before_keep.duplicate()
					out.append_array(block(s.else_body, depth + 1))
					for rk in _reparented_keep:
						after_keep[rk] = true
					out.append({"text": pad + "}", "line": s.line})
				_reparented_keep = after_keep
			"while":
				var c := expr(s.cond)
				out.append({"text": "%swhile (%s)" % [pad, c[0]], "line": s.line})
				out.append({"text": pad + "{", "line": s.line})
				out.append_array(block(s.body, depth + 1))
				out.append({"text": pad + "}", "line": s.line})
			"for":
				lower.check_name(s)
				if _emitting():
					needs.local_sites[s.name] = s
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
					if r[1].begins_with("Array["):
						var g := PurrLower.parse_generic(r[1])
						locals[s.name] = g[1]
						out.append({"text": "%sforeach (var %s in %s)" % [pad, s.name, r[0]], "line": s.line})
						out.append({"text": pad + "{", "line": s.line})
						out.append_array(block(s.body, depth + 1))
						out.append({"text": pad + "}", "line": s.line})
						continue
					if r[1].begins_with("Dictionary["):
						var g := PurrLower.parse_generic(r[1])
						var entry := "%s__entry" % s.name
						var had_ren := renamed.has(s.name)
						var prev_ren = renamed.get(s.name, "")
						locals[s.name] = g[1]
						renamed[s.name] = "%s.key" % entry
						out.append({"text": "%sforeach (var %s in %s)" % [pad, entry, r[0]], "line": s.line})
						out.append({"text": pad + "{", "line": s.line})
						out.append_array(block(s.body, depth + 1))
						out.append({"text": pad + "}", "line": s.line})
						if had_ren:
							renamed[s.name] = prev_ren
						else:
							renamed.erase(s.name)
						continue
					if not r[1].begins_with("Query:"):
						if r[1] != "":
							err(s, "PGD0009", "a simulated `for` counts (`for i in range(n):`), walks an `Array[T]` or `Dictionary[K, V]`, or goes through nodes (`for enemy: Enemy in Simulated.find_all(Enemy):`).")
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
	if e.k == "paren":
		return _const_int(e.e)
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
	if _emitting():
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
		if t == "" or (t != "PlayerID" and not TYPES.has(t) and not t.begins_with("Entity") and not t.begins_with("Enum:")):
			err(s.subject, "PGD0041", "`match` here takes a value the match has (an int, a float, a bool, a vector, an enum, a node): this is a %s." % (t if t != "" else "value of no known type"))
			return
		value = "matched_%d" % s.line
		out.append({"text": "%s%s %s = %s;" % [pad, lower.purr_of_ctx(t), value, subject[0]], "line": s.line})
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


# Typed container local declarations: `var hits: Array[int] = []`, `var score: Dictionary[int, int] = {1: 2}`
func _container_var(s: Dictionary, pad: String, out: Array) -> bool:
	var type: String = s.type
	if type == "" or (not type.begins_with("Array[") and not type.begins_with("Dictionary[")):
		return false
	var ct := lower._ctx_type(type, _ctx_cls())
	var purr := lower.purr_of_ctx(ct)
	if ct == "" or purr == "":
		lower._type_error(s.line, s.col, "PGD0008", "`%s`" % s.name, type, "var %s: Array[int] = []" % s.name)
		return true
	var mut_kw := "mut " if assigned.has(s.name) or (s.value != null and s.value.k == "dictionary" and not s.value.pairs.is_empty()) else ""
	locals[s.name] = ct
	if s.value == null:
		out.append({"text": "%s%s%s %s = [];" % [pad, mut_kw, purr, s.name], "line": s.line})
		return true
	if s.value.k == "array":
		var items := PackedStringArray()
		for item in s.value.items:
			var r := expr(item)
			if r[0] == "":
				return true
			items.append(r[0])
		out.append({"text": "%s%s%s %s = [%s];" % [pad, mut_kw, purr, s.name, ", ".join(items)], "line": s.line})
		return true
	if s.value.k == "dictionary":
		out.append({"text": "%s%s%s %s = [];" % [pad, mut_kw, purr, s.name], "line": s.line})
		for pair in s.value.pairs:
			var k := expr(pair[0])
			var v := expr(pair[1])
			if k[0] == "" or v[0] == "":
				return true
			out.append({"text": "%s%s[%s] = %s;" % [pad, s.name, k[0], v[0]], "line": s.line})
		return true
	var r := expr(s.value)
	if r[0] == "":
		return true
	out.append({"text": "%s%s%s %s = %s;" % [pad, mut_kw, purr, s.name, r[0]], "line": s.line})
	return true


# `Match.time_scale = v`: updates Godot.MatchTime.timeScale through Godot.MatchTimeSet
func _match_assign(s: Dictionary, pad: String, out: Array) -> bool:
	var t: Dictionary = s.target
	if t.k != "attr" or t.obj.k != "name" or t.obj.id != "Match":
		return false
	if t.name != "time_scale":
		err(t, "PGD0100", "`Match.%s` is read-only: only `Match.time_scale` can be set." % t.name)
		return true
	if s.op == "=":
		var lit := _const_float_lit(s.value)
		if lit.size() == 1:
			var val: float = lit[0]
			if val < 0.0:
				err(s.value, "PGD0100", "`Match.time_scale` can't be less than 0: 0 pauses the match, 1 is full speed, and a number between slows it.")
				return true
			if val > 1.0:
				err(s.value, "PGD0100", "`Match.time_scale` is 1 at most in the match for now: 0 pauses it, 1 is full speed, and a number between slows it.")
				return true
	var v := expr(s.value)
	if v[0] == "":
		return true
	needs.match_time = 2
	var wanted: String = v[0]
	if s.op != "=":
		wanted = "matchTime.timeScale %s (%s)" % [s.op.substr(0, s.op.length() - 1), v[0]]
	out.append({"text": "%smatchTime.timeScale = Godot.MatchTimeSet(matchTime.timeScale, %s);" % [pad, wanted], "line": s.line})
	return true


static func _const_float_lit(e: Dictionary) -> Array:
	if e.k == "num":
		return [float(e.text)]
	if e.k == "unary" and e.op == "-" and e.e.k == "num":
		return [-float(e.e.text)]
	return []


# `await get_tree().physics_frame`: true when awaiting one match tick
func _is_physics_frame(e: Dictionary) -> bool:
	if e.k != "attr" or e.name != "physics_frame" or e.obj.k != "call":
		return false
	var c: Dictionary = e.obj
	return (c.callee.k == "name" and c.callee.id == "get_tree") or \
		(c.callee.k == "attr" and c.callee.name == "get_tree" and c.callee.obj.k == "name" and c.callee.obj.id == "self")


# `await get_tree().create_timer(t).timeout`: its seconds, "" for anything else
func _timer(e: Dictionary) -> String:
	if e.k != "attr" or e.name != "timeout" or e.obj.k != "call":
		return ""
	var c: Dictionary = e.obj
	if c.callee.k != "attr" or c.callee.name != "create_timer" or c.args.is_empty():
		return ""
	return expr(c.args[0])[0]


static func _stmts_have_await(stmts: Array) -> bool:
	for st in stmts:
		if typeof(st) != TYPE_DICTIONARY:
			continue
		var k: String = st.get("k", "")
		if k == "await":
			return true
		if k == "if":
			for br in st.get("branches", []):
				if _stmts_have_await(br[1]):
					return true
		elif k in ["while", "for"]:
			if _stmts_have_await(st.get("body", [])):
				return true
		elif k == "match":
			for arm in st.get("arms", []):
				if _stmts_have_await(arm.get("body", [])):
					return true
	return false


func _await_helper_call(e: Dictionary) -> String:
	if e.k != "call" or info.is_empty():
		return ""
	var callee: Dictionary = e.callee
	var on_self: bool = callee.k == "name" or (callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "self")
	if not on_self:
		return ""
	var name: String = callee.id if callee.k == "name" else callee.name
	var chain: Array = info.get("chain", [info.name])
	var found := {}
	var cls := ""
	for i in range(chain.size() - 1, -1, -1):
		var c: String = chain[i]
		if not lower._classes.has(c):
			continue
		for f in lower._classes[c].funcs:
			if f.name == name and f.read and PurrLower._is_plain_helper(lower._classes[c], f) and _stmts_have_await(f.get("body", [])):
				found = f
				cls = c
				break
		if not found.is_empty():
			break
	if found.is_empty():
		return ""
	var called := _helper_call(e, found, cls)
	return called[0] if not called.is_empty() else ""


# ---------------------------------------------------------------------------
# A scene instantiated: `var b := scene.instantiate() as Bullet`, its fields set, then add_child(b): one Spawn

func _spawn_start(s: Dictionary, cls: String, scene: String, rest: Array, pad: String, out: Array) -> void:
	if not lower._classes.has(cls):
		err(s, "PGD0064", "`%s` is instantiated from a scene: say which simulated class its root is, `var %s := scene.instantiate() as Bullet` (or `var %s: Bullet = ...`), so its fields can be set." % [s.name, s.name, s.name])
		return
	if _emitting() and not lower._spawned.has(cls):
		lower._spawned[cls] = {"file": lower._file, "line": s.line, "col": s.col}
	# A 2D body is put at a Vector2 and turned by its rotation, a float
	var flat: bool = lower._classes[cls].base in PurrLower.FLAT_BASES
	var sp := {"cls": cls, "scene": scene, "position": "", "rotation": "", "owner": "", "has_owner": false, "fields": false,
		"chunk": "", "viewer": "", "needs_ent": false, "ent": "%s__ent" % s.name,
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
				and r.e.callee.obj.id == s.name and r.e.callee.name == "give_ownership":
			sp.owner = "%s__owner" % s.name
		elif r.k == "expr" and r.e.k == "call" and r.e.callee.k == "attr" and r.e.callee.obj.k == "name" \
				and r.e.callee.obj.id == "Chunks" and r.e.callee.name in ["attach", "set_viewer"] and r.e.args.size() >= 2 \
				and r.e.args[0].k == "name" and r.e.args[0].id == s.name:
			sp.needs_ent = true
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
		err(t, "PGD0066", "`%s` is %s's field, which %s inherits, and a field an ancestor declares isn't set before the node is spawned yet: set it in the scene's Inspector, or in `early_spawned`." % [name, lower.declaring(sp.cls, "fields", name), sp.cls])
		return true
	else:
		err(t, "PGD0066", "`%s` of a %s isn't set before it's spawned: its fields, `position`, `global_position`, `%s` and `give_ownership(player)` are." % [name, sp.cls, "rotation" if sp.flat else "quaternion"])
		return true
	out.append({"text": "%s%s %s %s;" % [pad, target, s.op, v[0]], "line": s.line})
	return true


func _spawn_call(s: Dictionary, pad: String, out: Array) -> bool:
	var e: Dictionary = s.e
	if e.k != "call" or (e.callee.k != "attr" and e.callee.k != "name"):
		return false
	var name: String = e.callee.name if e.callee.k == "attr" else e.callee.id
	if e.callee.k == "attr" and e.callee.obj.k == "name" and _spawns.has(e.callee.obj.id):
		var sp: Dictionary = _spawns[e.callee.obj.id]
		if name == "set_multiplayer_authority":
			err(e, "PGD0100", "`set_multiplayer_authority` isn't used on a simulated node: write `give_ownership(player)` (or `remove_ownership()`).")
			return true
		if name == "give_ownership":
			var pv := expr(e.args[0]) if not e.args.is_empty() else ["default", "PlayerID"]
			var pid := _as_player_id(pv)
			sp.has_owner = true
			out.append({"text": "%s%s = %s;" % [pad, sp.owner, pid], "line": s.line})
			return true
		if name == "remove_ownership":
			sp.has_owner = false
			if sp.owner != "":
				out.append({"text": "%s%s = default;" % [pad, sp.owner], "line": s.line})
			return true
	if e.callee.k == "attr" and e.callee.obj.k == "name" and e.callee.obj.id == "Visibility" and name == "set_group" \
			and e.args.size() == 2 and e.args[0].k == "name" and _spawns.has(e.args[0].id):
		var sx: String = e.args[0].id
		var spc: Dictionary = _spawns[sx]
		lower.uses_visibility = true
		var gv := expr(e.args[1])
		if spc.done:
			out.append({"text": "%s%s.Add(Visibility { group = %s });" % [pad, spc.ent, gv[0]], "line": s.line})
		else:
			spc.vis_group = gv[0]
			spc.needs_ent = true
		return true
	if e.callee.k == "attr" and e.callee.obj.k == "name" and e.callee.obj.id == "Chunks" and name == "attach" \
			and e.args.size() == 2 and e.args[0].k == "name" and _spawns.has(e.args[0].id):
		var sx: String = e.args[0].id
		var spc: Dictionary = _spawns[sx]
		lower.uses_chunks = true
		var cv := expr(e.args[1])
		if spc.done:
			out.append({"text": "%s%s.Add(Visibility { group = %s.group });" % [pad, spc.ent, cv[0]], "line": s.line})
		else:
			spc.chunk = cv[0]
			spc.needs_ent = true
		return true
	if e.callee.k == "attr" and e.callee.obj.k == "name" and e.callee.obj.id == "Chunks" and name == "set_viewer" \
			and e.args.size() >= 2 and e.args.size() <= 4 and e.args[0].k == "name" and _spawns.has(e.args[0].id):
		var sx: String = e.args[0].id
		var spc: Dictionary = _spawns[sx]
		lower.uses_chunks = true
		var parts := PackedStringArray(["player = " + _as_player_id(expr(e.args[1]))])
		if e.args.size() >= 3:
			parts.append("radius = " + expr(e.args[2])[0])
		if e.args.size() >= 4:
			parts.append("dimension = " + expr(e.args[3])[0])
		var viewer_lit := "Chunks.Viewer { %s }" % ", ".join(parts)
		if spc.done:
			out.append({"text": "%s%s.Add(%s);" % [pad, spc.ent, viewer_lit], "line": s.line})
		else:
			spc.viewer = viewer_lit
			spc.needs_ent = true
		return true
	if name in ["add_child", "add_sibling"] and e.args.size() >= 1 and e.args[0].k == "name" and _spawns.has(e.args[0].id):
		var x: String = e.args[0].id
		var sp: Dictionary = _spawns[x]
		sp.done = true
		var owned_flag := "true" if sp.has_owner else "false"
		var spawn_call := "Godot.Scenes.Spawn%s(%s, %s, %s, %s, %s, %s)" % [sp.cls, sp.scene,
			sp.position if sp.position != "" else ("float2(0.0, 0.0)" if sp.flat else "float3(0.0, 0.0, 0.0)"),
			sp.rotation if sp.rotation != "" else ("0.0" if sp.flat else "quaternion.identity"),
			x, owned_flag, sp.owner if sp.has_owner else "default"]
		if sp.needs_ent:
			out.append({"text": "%svar %s = %s;" % [pad, sp.ent, spawn_call], "line": s.line})
			if sp.chunk != "":
				out.append({"text": "%s%s.Add(Visibility { group = %s.group });" % [pad, sp.ent, sp.chunk], "line": s.line})
			if sp.get("vis_group", "") != "":
				out.append({"text": "%s%s.Add(Visibility { group = %s });" % [pad, sp.ent, sp.vis_group], "line": s.line})
			if sp.viewer != "":
				out.append({"text": "%s%s.Add(%s);" % [pad, sp.ent, sp.viewer], "line": s.line})
		else:
			out.append({"text": "%s%s;" % [pad, spawn_call], "line": s.line})
		return true
	return false


func _as_player_id(r: Array) -> String:
	if r[1] == "PlayerID" or r[0] == "default" or r[0] == "":
		return r[0]
	if r[1] == "int":
		# Godot exposes 1-based player IDs (0 = none, 1 = P1, 2 = P2), whereas Purr's PlayerID(index) takes a 0-based index.
		if r[0] == "0":
			return "default"
		if r[0].is_valid_int():
			var idx := int(r[0])
			return "default" if idx <= 0 else "PlayerID(%d)" % (idx - 1)
		lower._extra_helpers["PlayerOfInt"] = "    PlayerID PlayerOfInt(int id)\n    {\n        return id <= 0 ? default : PlayerID(id - 1);\n    }"
		return "Godot.PlayerOfInt(%s)" % r[0]
	return r[0]


# ---------------------------------------------------------------------------
# Expressions

func expr(e: Dictionary, target := false) -> Array:
	match e.k:
		"num":
			if not e.is_float and e.text.length() >= 10 and e.text.is_valid_int():
				if e.text == "-2147483648":
					return ["(-2147483647 - 1)", "int"]
				if e.text.to_int() < -2147483648 or e.text.to_int() > 2147483647:
					err(e, "PGD0103", "A simulated int is between -2147483648 and 2147483647. Use a smaller value or a float for a larger magnitude.")
			return [e.text, "float" if e.is_float else "int"]
		"bool":
			return ["true" if e.value else "false", "bool"]
		"null":
			return ["default", "Null"]
		"str":
			return ["\"%s\"" % PurrLower._escape_str(e.text), "String"]
		"paren":
			var r := expr(e.e)
			return ["(" + r[0] + ")", r[1]]
		"unary":
			var r := expr(e.e)
			var op: String = {"not": "!", "!": "!", "-": "-", "+": "+"}.get(e.op, e.op)
			if op == "+":
				return r
			if op == "-" and r[0].begins_with("-"):
				return ["-(" + r[0] + ")", r[1]]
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
			var o := expr(e.obj, target)
			var idx := expr(e.index)
			if o[0] == "" or idx[0] == "":
				return ["", ""]
			if o[1].begins_with("Array["):
				var g := PurrLower.parse_generic(o[1])
				return ["%s[%s]" % [o[0], idx[0]], g[1]]
			if o[1].begins_with("Dictionary["):
				var g := PurrLower.parse_generic(o[1])
				return ["%s[%s]" % [o[0], idx[0]], g[2]]
			if o[1] == "String":
				if target:
					err(e, "PGD0029", "a String's characters can't be assigned in place: build a new String instead.")
					return ["", ""]
				return ["%s.Substring(%s, 1)" % [o[0], idx[0]], "String"]
		"array":
			if e.items.is_empty():
				return ["[]", "EmptyArray"]
			var parts := PackedStringArray()
			var elem := ""
			for item in e.items:
				var r := expr(item)
				if r[0] == "":
					return ["", ""]
				if elem == "":
					elem = r[1]
				elif elem == "int" and r[1] == "float":
					elem = "float"
				parts.append(r[0])
			return ["[%s]" % ", ".join(parts), "Array[%s]" % elem]
		"dictionary":
			if e.pairs.is_empty():
				return ["[]", "EmptyDictionary"]
			err(e, "PGD0029", "a non-empty Dictionary literal goes in a typed local (`var d: Dictionary[int, int] = { ... }`), or assign entries with `d[k] = v`.")
			return ["", ""]
	err(e, "PGD0013", "this expression isn't lowered in simulated code: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`.")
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
		if e.l.k == "str" or e.r.k == "str":
			var str_left: bool = e.l.k == "str"
			var other := expr(e.r if str_left else e.l)
			if other[1] == "String":
				var lit := "\"%s\"" % PurrLower._escape((e.l if str_left else e.r).text)
				return ["%s %s %s" % [lit if str_left else other[0], op, other[0] if str_left else lit], "bool"]
	var l := expr(e.l)
	var r := expr(e.r)
	if l[0] == "" or r[0] == "":
		return ["", ""]
	if op == "**":
		return ["Math.Pow(%s, %s)" % [l[0], r[0]], "float"]
	if op == "in":
		if r[1].begins_with("Array["):
			return ["%s.Contains(%s)" % [r[0], l[0]], "bool"]
		if r[1].begins_with("Dictionary["):
			return ["%s.Has(%s)" % [r[0], l[0]], "bool"]
		if r[1] == "String":
			return ["%s.Contains(%s)" % [r[0], l[0]], "bool"]
		err(e, "PGD0014", "`in` checks membership in an `Array[T]`, `Dictionary[K, V]`, or `String`: this is a %s." % r[1])
		return ["", ""]
	if l[1] == "String" and r[1] == "String" and op in ["<", ">", "<=", ">="]:
		return ["(%s.CompareTo(%s) %s 0)" % [l[0], r[0], op], "bool"]
	if op in ["==", "!="]:
		if l[1] == "PlayerID" and r[1] == "int":
			return ["%s %s %s" % [l[0], op, _as_player_id(r)], "bool"]
		if r[1] == "PlayerID" and l[1] == "int":
			return ["%s %s %s" % [_as_player_id(l), op, r[0]], "bool"]
		if l[1].begins_with("Enum:") and r[1] == "int":
			return ["%s %s %s(%s)" % [l[0], op, lower.purr_of_ctx(l[1]), r[0]], "bool"]
		if r[1].begins_with("Enum:") and l[1] == "int":
			return ["%s(%s) %s %s" % [lower.purr_of_ctx(r[1]), l[0], op, r[0]], "bool"]
	var type: String = l[1]
	if op in ["==", "!=", "<", ">", "<=", ">=", "&&", "||"]:
		type = "bool"
	elif op == "+" and (l[1] == "String" or r[1] == "String"):
		type = "String"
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
	if sys_params.has(id):
		return false
	if not (renamed.has(id) or locals.has(id) or (not info.is_empty() and lower.declaring(info.name, "fields", id) != "")):
		return false
	var o := _name(t.obj, false)
	# Its place, `other.global_position = v`: its body's or its Transform's, set through the World
	var place: String = {"global_position": "PositionOf", "position": "LocalPositionOf", "quaternion": "RotationOf"}.get(t.name, "")
	if (place != "" or t.name in ["rotation", "scale"]) and o[1].begins_with("Entity") and not lower.declaring(o[1].substr(7), "fields", t.name) and o[0] != me():
		if t.name in ["position", "quaternion", "rotation", "scale"] and _reparented_keep.has(o[0]):
			err(t, "PGD0105", "`%s.%s` is local to its parent, and `%s` was reparented with `keep_global_transform = true` earlier in this function: end-of-tick reparenting will overwrite it. Pass `%s.reparent(parent, false)` when setting local coordinates right away." % [id, t.name, id, id])
			return true
		if place == "":
			return false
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
	if cls in ["CharacterBody3D", "SimulatedCharacterBody3D"]:
		return ["world.Has<GodotCharacter3D>(%s)" % l[0], "bool"]
	if cls in PurrLower.NODE_TYPES:
		return ["%s != default" % l[0], "bool"]
	err(r, "PGD0067", "`is %s`: a simulated node is asked for a simulated class, %s." % [cls, "RigidBody2D, CharacterBody2D or PhysicsBody2D" if lower.flat else "RigidBody3D or PhysicsBody3D"])
	return ["", ""]


func _name(e: Dictionary, target: bool) -> Array:
	var id: String = e.id
	if sys_params.has(id):
		var sp: Dictionary = sys_params[id]
		return ["this", "Entity:" + sp.cls if sp.cls != "" else "Entity"]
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
			if sys_delta_direct:
				if lower._time_scaled:
					needs.match_time = maxi(needs.match_time, 1)
					return ["matchTime.deltaTime", "float"]
				needs.time = true
				return ["time.dt", "float"]
		return [id, t]
	var k := _const(const_class, id)
	if not k.is_empty():
		return k
	if not info.is_empty() and info.get("animators", {}).has(id):
		lower.uses_animator = true
		return ["anim", "PurrAnimator"]
	if not info.is_empty() and info.fields.has(id):
		needs.comp = 2 if target else maxi(needs.comp, 1)
		var t := lower._ctx_type(info.fields[id].type, info.name)
		return ["%s.%s" % [comp, id], t]
	# An ancestor's field (`extends Enemy`): its component, which this entity has too
	var owner := lower.declaring(info.get("name", ""), "fields", id)
	if owner != "":
		needs.parents[owner] = 2 if target else maxi(needs.parents.get(owner, 0), 1)
		return ["%s.%s" % [PurrLower._comp_name(owner), id], lower._ctx_type(lower._classes[owner].fields[id].type, owner)]
	# Simulated `static var` on this class or an ancestor (`<Class>Statics` singleton)
	if not info.is_empty() and lower._behavior_trees.has("%s.%s" % [info.name, id]):
		return ["", "BehaviorTree:%s.%s" % [info.name, id]]
	var st_owner := lower.declaring(info.get("name", ""), "statics", id)
	if st_owner != "":
		needs.statics[st_owner] = 2 if target else maxi(needs.statics.get(st_owner, 0), 1)
		return ["%sStatics.%s" % [PurrLower._comp_name(st_owner), id], lower._ctx_type(lower._classes[st_owner].statics[id].type, st_owner)]
	if not info.is_empty() and info.local_fields.has(id):
		err(e, "PGD0074", "`%s` is this machine's field (its name starts with `_`), and the match doesn't have it: read it from `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`, or drop the `_` to make it the match's state." % id)
		return ["", ""]
	if not info.is_empty() and info.local_statics.has(id):
		err(e, "PGD0074", "`%s` is this machine's static variable (its name starts with `_`), and the match doesn't have it: read it from `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`, or drop the `_` to make it simulated." % id)
		return ["", ""]
	if not info.is_empty() and lower.declaring(info.name, "signals", id) != "":
		return [me(), "Signal:" + id]
	if id == "owner_id" and not info.is_empty():
		if target:
			err(e, "PGD0100", "`owner_id` is read-only: call `give_ownership(player)` or `remove_ownership()`.")
			return ["", ""]
		needs.world = maxi(needs.world, 1)
		lower._helpers_used["OwnerOf"] = true
		return ["Godot.OwnerOf(world, %s)" % me(), "PlayerID"]
	if id == "is_owner" and not info.is_empty():
		err(e, "PGD0100", "`is_owner` asks whether THIS machine owns the node, which differs per player: read `is_owner` in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`, or compare `owner_id` in simulated code.")
		return ["", ""]
	if id == "mine" and not info.is_empty():
		err(e, "PGD0100", "`mine` was renamed to `is_owner` (and belongs to this machine alone, in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`).")
		return ["", ""]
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
	err(e, "PGD0018", "`%s` isn't a field of this script, a local or anything simulated code reads: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % id)
	return ["", ""]


# The node's own place: its Transform, or its body's for a physics body
func _transform(id: String, e: Dictionary, target: bool) -> Array:
	var map := {}
	if info.get("base", "") in PurrLower.FLAT_BASES:
		return _transform_2d(id, e, target)
	if info.get("base", "") == "SimulatedCharacterBody3D":
		if id == "velocity":
			needs.character3d = 2 if target else maxi(needs.character3d, 1)
			return ["character.velocity", "Vector3"]
		if id in ["linear_velocity", "angular_velocity"]:
			err(e, "PGD0015", "a CharacterBody3D moves by its `velocity` and move_and_slide(): `%s` is a RigidBody3D's." % id)
			return ["", ""]
	if info.get("base", "") == "SimulatedIdentity2D":
		map = {"position": ["transform.localPosition.xy", "Vector2"], "global_position": ["transform.position.xy", "Vector2"],
			"scale": ["transform.localScale.xy", "Vector2"]}
	elif body_class:
		map = {"position": ["body.position", "Vector3"], "global_position": ["body.position", "Vector3"],
			"quaternion": ["body.rotation", "Quaternion"], "linear_velocity": ["body.velocity", "Vector3"],
			"angular_velocity": ["body.angularVelocity", "Vector3"], "rewind": ["body.rewind", "bool"]}
	else:
		map = {"position": ["transform.localPosition", "Vector3"], "global_position": ["transform.position", "Vector3"],
			"quaternion": ["transform.localRotation", "Quaternion"], "scale": ["transform.localScale", "Vector3"]}
	if map.has(id):
		if info.is_empty():
			return []
		if target and not body_class and id in ["position", "quaternion", "rotation", "scale"] and _reparented_keep.has(me()):
			err(e, "PGD0105", "`%s` is local to the parent, and this node was reparented with `keep_global_transform = true` earlier in this function: end-of-tick reparenting will overwrite it. Pass `reparent(parent, false)` when setting local coordinates right away." % id)
			return ["", ""]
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
	if obj.k == "name" and sys_params.has(obj.id):
		return _sys_param_attr(e, obj.id, name, target)
	if obj.k == "name" and obj.id == "self":
		return _name({"k": "name", "id": name, "line": e.line, "col": e.col}, target)
	# Match clock: delta_time, fixed_delta_time, time, fixed_time, unscaled_delta_time, unscaled_time, time_scale, tick, dt, t
	if obj.k == "name" and obj.id == "Match" and not locals.has("Match"):
		match name:
			"time_scale":
				if target:
					err(e, "PGD0100", "`Match.time_scale` is set directly (`Match.time_scale = 0.5`).")
					return ["", ""]
				if lower._time_scaled:
					needs.match_time = maxi(needs.match_time, 1)
					return ["matchTime.timeScale", "float"]
				return ["1.0", "float"]
			"delta_time":
				if target:
					err(e, "PGD0100", "`Match.delta_time` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				if lower._time_scaled and not fixed_side:
					needs.match_time = maxi(needs.match_time, 1)
					return ["matchTime.deltaTime", "float"]
				needs.time = true
				return ["time.dt", "float"]
			"fixed_delta_time", "dt":
				if target:
					err(e, "PGD0100", "`Match.%s` is read-only: only `Match.time_scale` can be set." % name)
					return ["", ""]
				needs.time = true
				return ["time.dt", "float"]
			"time":
				if target:
					err(e, "PGD0100", "`Match.time` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				if lower._time_scaled:
					needs.match_time = maxi(needs.match_time, 1)
					return ["matchTime.fixedTime" if fixed_side else "matchTime.time", "float"]
				needs.time = true
				return ["time.t", "float"]
			"fixed_time":
				if target:
					err(e, "PGD0100", "`Match.fixed_time` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				if lower._time_scaled:
					needs.match_time = maxi(needs.match_time, 1)
					return ["matchTime.fixedTime", "float"]
				needs.time = true
				return ["time.t", "float"]
			"t":
				if target:
					err(e, "PGD0100", "`Match.t` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				needs.time = true
				return ["time.t", "float"]
			"unscaled_delta_time":
				if target:
					err(e, "PGD0100", "`Match.unscaled_delta_time` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				if not lower._time_scaled:
					err(e, "PGD0100", "`Match.unscaled_delta_time` only differs from `Match.delta_time` in a match that sets `Match.time_scale`: write `Match.delta_time` (the same every tick, on every machine).")
					return ["", ""]
				needs.time = true
				return ["time.dt", "float"]
			"unscaled_time":
				if target:
					err(e, "PGD0100", "`Match.unscaled_time` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				if not lower._time_scaled:
					err(e, "PGD0100", "`Match.unscaled_time` only differs from `Match.time` in a match that sets `Match.time_scale`: write `Match.time` (the same every tick, on every machine).")
					return ["", ""]
				needs.time = true
				return ["time.t", "float"]
			"tick":
				if target:
					err(e, "PGD0100", "`Match.tick` is read-only: only `Match.time_scale` can be set.")
					return ["", ""]
				needs.time = true
				return ["time.tick", "int"]
			_:
				err(e, "PGD0100", "`Match` has `delta_time`, `fixed_delta_time`, `time`, `fixed_time`, `unscaled_delta_time`, `unscaled_time`, `time_scale`, `tick`, `dt` and `t`: `%s` isn't a member of `Match`." % name)
				return ["", ""]
	if obj.k == "name" and obj.id == "Session" and not locals.has("Session"):
		err(e, "PGD0100", "`Session` manages this machine's connection and isn't reached from simulated code: use `Session.%s` in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % name)
		return ["", ""]
	if obj.k == "name" and obj.id == "Audience" and not locals.has("Audience"):
		if name == "all":
			return ["Audience.All", "Audience"]
		if name == "none":
			return ["Audience.None", "Audience"]
		err(e, "PGD0022", "`Audience` has `all` and `none` constants (and `only(player)` / `from(players)` methods).")
		return ["", ""]
	if obj.k == "name" and obj.id == "Chunks" and not locals.has("Chunks"):
		if name == "size" or name == "linger":
			lower.uses_chunks = true
			needs.chunks_streaming = 2 if target else maxi(needs.chunks_streaming, 1)
			return ["chunksStreaming." + name, "float" if name == "size" else "int"]
	if obj.k == "name" and obj.id == "BehaviorStatus" and not locals.has("BehaviorStatus"):
		var bmap := {"RUNNING": "Running", "SUCCESS": "Success", "FAILURE": "Failure"}
		if bmap.has(name):
			lower.uses_behaviortrees = true
			return ["BehaviorTrees.Status." + bmap[name], "BehaviorStatus"]
	if obj.k == "attr" and obj.obj.k == "name" and obj.obj.id == "BehaviorTree" and obj.name == "Status":
		var bmap := {"RUNNING": "Running", "SUCCESS": "Success", "FAILURE": "Failure"}
		if bmap.has(name):
			lower.uses_behaviortrees = true
			return ["BehaviorTrees.Status." + bmap[name], "BehaviorStatus"]
	if obj.k == "attr" and obj.obj.k == "name" and not locals.has(obj.obj.id):
		var enum_type: String = obj.obj.id + "." + obj.name
		if lower.shared_types.has(enum_type) and name in lower.shared_types[enum_type].members:
			return [enum_type + "." + name, enum_type]
	if obj.k == "attr" and obj.obj.k == "name" and obj.obj.id == "Navigation" and obj.name == "PathStatus":
		var nmap := {"COMPLETE": "Complete", "PARTIAL": "Partial", "INVALID": "Invalid"}
		if nmap.has(name):
			lower.uses_navigation = true
			return ["Navigation.PathStatus." + nmap[name], "Navigation.PathStatus"]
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
	if obj.k == "name" and obj.id in ["Vector3", "Vector2", "Vector3i", "Vector2i"] and not locals.has(obj.id):
		var three: bool = obj.id.begins_with("Vector3")
		var is_int: bool = obj.id.ends_with("i")
		var c := {"ZERO": "0, 0, 0", "ONE": "1, 1, 1", "UP": "0, 1, 0", "DOWN": "0, -1, 0", "LEFT": "-1, 0, 0",
			"RIGHT": "1, 0, 0", "FORWARD": "0, 0, -1", "BACK": "0, 0, 1"} if three else \
			{"ZERO": "0, 0", "ONE": "1, 1", "UP": "0, -1", "DOWN": "0, 1", "LEFT": "-1, 0", "RIGHT": "1, 0"}
		if c.has(name):
			return ["%s%d(%s)" % ["int" if is_int else "float", 3 if three else 2, c[name]], obj.id]
	if obj.k == "name" and obj.id == "Quaternion" and name == "IDENTITY":
		return ["quaternion.identity", "Quaternion"]
	# GDScript enum member read: `EnumName.MEMBER` (in this class or ancestor) or `ClassName.EnumName.MEMBER`
	if obj.k == "name" and not locals.has(obj.id):
		var ek := lower.resolve_enum(obj.id, _ctx_cls())
		if ek != "":
			if target:
				err(e, "PGD0031", "`%s.%s` is an enum value: it isn't set." % [obj.id, name])
				return ["", ""]
			var einfo: Dictionary = lower._enums[ek]
			if einfo.members.has(name):
				return ["%s.%s" % [einfo.purr, name], "Enum:" + ek]
			err(e, "PGD0022", "enum `%s` has no member `%s`." % [obj.id, name])
			return ["", ""]
	if obj.k == "attr" and obj.obj.k == "name" and not locals.has(obj.obj.id):
		var qek := "%s.%s" % [obj.obj.id, obj.name]
		if lower._enums.has(qek):
			if target:
				err(e, "PGD0031", "`%s.%s` is an enum value: it isn't set." % [qek, name])
				return ["", ""]
			var einfo: Dictionary = lower._enums[qek]
			if einfo.members.has(name):
				return ["%s.%s" % [einfo.purr, name], "Enum:" + qek]
			err(e, "PGD0022", "enum `%s` has no member `%s`." % [qek, name])
			return ["", ""]
	# Another script's const or simulated static var, `Target.SWAY` / `Coin.collected`
	if obj.k == "name" and not locals.has(obj.id) and (lower._classes.has(obj.id) or lower._systems.has(obj.id)):
		var k := _const(obj.id, name)
		if not k.is_empty():
			if target:
				err(e, "PGD0031", "`%s.%s` is a constant: it isn't set." % [obj.id, name])
				return ["", ""]
			return k
		if lower._classes.has(obj.id):
			if lower._behavior_trees.has("%s.%s" % [obj.id, name]):
				return ["", "BehaviorTree:%s.%s" % [obj.id, name]]
			var st_cls := lower.declaring(obj.id, "statics", name)
			if st_cls != "":
				needs.statics[st_cls] = 2 if target else maxi(needs.statics.get(st_cls, 0), 1)
				return ["%sStatics.%s" % [PurrLower._comp_name(st_cls), name], lower._ctx_type(lower._classes[st_cls].statics[name].type, st_cls)]
			if lower._classes[obj.id].local_statics.has(name):
				err(e, "PGD0074", "`%s.%s` is this machine's static variable (its name starts with `_`), and the match doesn't have it: read it from `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`, or drop the `_` to make it simulated." % [obj.id, name])
				return ["", ""]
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
		if name == "owner_id":
			if target:
				err(e, "PGD0100", "`owner_id` is read-only: call `give_ownership(player)` or `remove_ownership()`.")
				return ["", ""]
			needs.world = maxi(needs.world, 1)
			lower._helpers_used["OwnerOf"] = true
			return ["Godot.OwnerOf(world, %s.entity)" % obj.id, "PlayerID"]
		if name == "is_owner" or name == "mine":
			err(e, "PGD0100", "`%s` is this machine's only and can't be read in simulated code: compare `owner_id`, or read `is_owner` in `Simulated.view(func(): ...)`, `Simulated.local(...)`, or `_process`." % name)
			return ["", ""]
		var row_place := _other_place(e, obj.id + ".entity", name, target)
		if not row_place.is_empty():
			return row_place
		if ci.fields.has(name):
			if target:
				err(e, "PGD0059", "`%s.%s` is another node's field: a node found by find_all is read here; change it by emitting a signal it handles." % [obj.id, name])
				return ["", ""]
			needs.queries[cls] = true
			return ["%s.%s.%s" % [obj.id, PurrLower._comp_name(cls), name], lower._ctx_type(ci.fields[name].type, cls)]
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
	if lower.shared_types.has(o[1]) and lower.shared_types[o[1]].fields.has(name):
		return [o[0] + "." + name, lower.shared_types[o[1]].fields[name]]
	if o[1] == "Geometry.Mesh":
		lower.uses_geometry = true
		var gm := {"vertices": "Array[Vector3]", "normals": "Array[Vector3]", "tangents": "Array[Vector4]",
			"uvs": "Array[Vector2]", "indices": "Array[int]"}
		if gm.has(name):
			return ["%s.%s" % [o[0], name], gm[name]]
	if o[1] == "Geometry.Bounds":
		lower.uses_geometry = true
		var gb := {"min": "Vector3", "max": "Vector3", "empty": "bool"}
		if gb.has(name):
			return ["%s.%s" % [o[0], name], gb[name]]
	if o[1] == "Navigation.NavMesh":
		lower.uses_navigation = true
		var nm := {"vertices": "Array[Vector3]", "indices": "Array[int]", "areas": "Array[int]", "costs": "Array[float]", "built": "bool"}
		if nm.has(name):
			return ["%s.%s" % [o[0], name], nm[name]]
	if o[1] == "Navigation.Hit":
		lower.uses_navigation = true
		if name == "hit":
			return ["%s.hit" % o[0], "bool"]
		if name == "point":
			return ["%s.point" % o[0], "Vector3"]
	if o[1] == "Navigation.NearestPoint":
		lower.uses_navigation = true
		if name == "found":
			return ["%s.found" % o[0], "bool"]
		if name == "triangle":
			return ["%s.triangle" % o[0], "int"]
		if name == "point":
			return ["%s.point" % o[0], "Vector3"]
	if o[1] == "PurrAnimator":
		return _animator_attr(e, o[0], name, target)
	if o[1] == "PurrAnimatorStateInfo":
		return _animator_state_attr(e, o[0], name, target)
	if o[1] == "PurrAnimatorTransitionInfo":
		return _animator_transition_attr(e, o[0], name, target)
	if o[1] == "Chunks.Chunk":
		lower.uses_chunks = true
		match name:
			"at": return ["%s.at" % o[0], "Vector3i"]
			"dimension": return ["%s.dimension" % o[0], "int"]
			"group": return ["%s.group" % o[0], "VisibilityGroup"]
			"audience": return ["%s.audience" % o[0], "Audience"]
			"seen": return ["%s.seen" % o[0], "int"]
			"unloading": return ["%s.unloading" % o[0], "bool"]
			"center":
				needs.chunks_streaming = maxi(needs.chunks_streaming, 1)
				return ["((float3(%s.at) + float3(0.5)) * chunksStreaming.size)" % o[0], "Vector3"]
			"key":
				lower._extra_helpers["ChunkKey"] = "    string ChunkKey(Chunks.Chunk c)\n    {\n        return \"chunk:\" + c.at.x + \",\" + c.at.y + \",\" + c.at.z + \":\" + c.dimension;\n    }"
				return ["Godot.ChunkKey(%s)" % o[0], "String"]
	if o[1].begins_with("Entity"):
		if name == "owner_id":
			if target:
				err(e, "PGD0100", "`owner_id` is read-only: call `give_ownership(player)` or `remove_ownership()`.")
				return ["", ""]
			needs.world = maxi(needs.world, 1)
			lower._helpers_used["OwnerOf"] = true
			return ["Godot.OwnerOf(world, %s)" % o[0], "PlayerID"]
		if name == "is_owner" or name == "mine":
			err(e, "PGD0100", "`%s` is this machine's only and can't be read in simulated code: compare `owner_id`, or read `is_owner` in `Simulated.view(func(): ...)`, `Simulated.local(...)`, or `_process`." % name)
			return ["", ""]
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
	if callee.k == "attr" and callee.obj.k == "name" and sys_params.has(callee.obj.id):
		if sys_params[callee.obj.id].kind == "animator":
			return _animator_method(e, callee.obj.id, callee.name, callee.obj.id)
		var spc := _sys_param_call(e, callee.obj.id, callee.name)
		if not spc.is_empty():
			return spc
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Simulated":
		if callee.name == "view" or callee.name == "view_verified":
			return _view_call(e, callee.name == "view_verified")
		if callee.name == "snap":
			if e.args.size() != 1:
				err(e, "PGD0100", "`Simulated.snap` takes one target: `Simulated.snap(self)`, `Simulated.snap(other)`, or `Simulated.snap(field)`.")
				return ["", ""]
			var targ: Dictionary = e.args[0]
			if targ.k == "name" and targ.id == "self":
				return ["%s.Snap()" % me(), "void"]
			var field_id := ""
			if targ.k == "name" and not locals.has(targ.id):
				field_id = targ.id
			elif targ.k == "attr" and targ.obj.k == "name" and targ.obj.id == "self":
				field_id = targ.name
			if field_id != "":
				if not info.is_empty() and info.fields.has(field_id):
					var ftype: String = info.fields[field_id].type
					if ftype == "Entity" or lower._classes.has(ftype):
						needs.comp = maxi(needs.comp, 1)
						return ["%s.%s.Snap()" % [comp, field_id], "void"]
					needs.comp = 2
					return ["%s.%s.Snap()" % [comp, field_id], "void"]
				var owner_cls := lower.declaring(info.get("name", ""), "fields", field_id)
				if owner_cls != "":
					var ftype2: String = lower._classes[owner_cls].fields[field_id].type
					if ftype2 == "Entity" or lower._classes.has(ftype2):
						needs.parents[owner_cls] = maxi(needs.parents.get(owner_cls, 0), 1)
						return ["%s.%s.Snap()" % [PurrLower._comp_name(owner_cls), field_id], "void"]
					needs.parents[owner_cls] = 2
					return ["%s.%s.Snap()" % [PurrLower._comp_name(owner_cls), field_id], "void"]
				var st_owner := lower.declaring(info.get("name", ""), "statics", field_id)
				if st_owner != "":
					needs.statics[st_owner] = 2
					return ["%sStatics.%s.Snap()" % [PurrLower._comp_name(st_owner), field_id], "void"]
			var v := expr(targ)
			if v[0] == "":
				return ["", ""]
			if v[1] == "Entity" or lower._classes.has(v[1]):
				return ["%s.Snap()" % v[0], "void"]
			err(e, "PGD0100", "`Simulated.snap(...)` snaps `self`, another simulated node, or a simulated field (got `%s`)." % v[1])
			return ["", ""]
		if callee.name in PurrGDParser.REG_KINDS:
			err(e, "PGD0097", "`Simulated.%s(...)` goes at the top of `_ready()`, outside any `if`, loop, or other function." % callee.name)
			return ["", ""]
		if callee.name == "send_command":
			err(e, "PGD0097", "`Simulated.send_command(...)` sends a command from this machine (`_process`, `Simulated.local(...)`, or `Simulated.view(func(): ...)`): simulated code emits a signal or calls a helper.")
			return ["", ""]
		if callee.name == "find_all":
			if e.args.size() != 1 or e.args[0].k != "name" or not lower._classes.has(e.args[0].id):
				err(e, "PGD0068", "`Simulated.find_all` takes a simulated class: `Simulated.find_all(Enemy)`.")
				return ["", ""]
			var cls: String = e.args[0].id
			needs.queries[cls] = needs.queries.get(cls, false)
			return ["every" + cls, "Query:" + cls]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Session" and not locals.has("Session"):
		err(e, "PGD0100", "`Session.%s(...)` manages this machine's connection and isn't called from simulated code: call it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % callee.name)
		return ["", ""]
	if callee.k == "attr" and callee.obj.k == "name" and not locals.has(callee.obj.id):
		var key: String = callee.obj.id + "." + callee.name
		if lower.shared_helpers.has(key):
			var helper: Dictionary = lower.shared_helpers[key]
			if e.args.size() != helper.count:
				return _bad_arity(e, key, helper.count)
			var values := PackedStringArray()
			for arg in e.args:
				var value := expr(arg)
				if value[0] == "":
					return ["", ""]
				values.append(value[0])
			return ["%s(%s)" % [helper.name, ", ".join(values)], helper.result]
	if callee.k == "attr" and callee.name == "new" and callee.obj.k == "attr" and callee.obj.obj.k == "name":
		var shared_type: String = callee.obj.obj.id + "." + callee.obj.name
		if lower.shared_types.has(shared_type) and lower.shared_types[shared_type].members.is_empty():
			if not e.args.is_empty():
				return _bad_arity(e, shared_type + ".new", 0)
			return [shared_type + " { }", shared_type]
	# Geometry.MeshData.new() / Geometry.Mesh.new() / Geometry.Bounds.new()
	if callee.k == "attr" and callee.name == "new" and callee.obj.k == "attr" \
			and callee.obj.obj.k == "name" and callee.obj.obj.id == "Geometry":
		if callee.obj.name == "Mesh" or callee.obj.name == "MeshData":
			lower.uses_geometry = true
			return ["Geometry.Mesh { }", "Geometry.Mesh"]
		if callee.obj.name == "Bounds":
			lower.uses_geometry = true
			return ["Geometry.Bounds { }", "Geometry.Bounds"]
	# Navigation.NavMesh.new() / Navigation.NavMesh.from_mesh(mesh)
	if callee.k == "attr" and callee.obj.k == "attr" \
			and callee.obj.obj.k == "name" and callee.obj.obj.id == "Navigation" and callee.obj.name == "NavMesh":
		if callee.name == "new":
			lower.uses_navigation = true
			return ["Navigation.NavMesh { }", "Navigation.NavMesh"]
		if callee.name == "from_mesh":
			if e.args.size() != 1:
				return _bad_arity(e, "Navigation.NavMesh.from_mesh", 1)
			var m := expr(e.args[0])
			if m[0] == "":
				return ["", ""]
			lower.uses_navigation = true
			lower.uses_geometry = true
			lower._extra_helpers["NavFromMesh"] = "    Navigation.NavMesh NavFromMesh(Geometry.Mesh mesh)\n    {\n        mut Navigation.NavMesh nav = default;\n        nav.vertices = mesh.vertices;\n        nav.indices = mesh.indices;\n        nav.Build();\n        return nav;\n    }"
			return ["Godot.NavFromMesh(%s)" % m[0], "Navigation.NavMesh"]
	# PurrAnimator.string_to_hash("...")
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "PurrAnimator" and not locals.has("PurrAnimator"):
		if callee.name == "string_to_hash":
			if e.args.size() != 1 or e.args[0].k != "str":
				err(e, "PGD0022", "`PurrAnimator.string_to_hash` takes a constant string literal (`PurrAnimator.string_to_hash(\"Punch\")`).")
				return ["", ""]
			lower.uses_animator = true
			return [_anim_hash_text(PurrLower.animator_hash(e.args[0].text)), "int"]
		err(e, "PGD0022", "`PurrAnimator.%s(...)` isn't a static method of PurrAnimator (use `PurrAnimator.string_to_hash(\"...\")`)." % callee.name)
		return ["", ""]
	# PurrMeshCollider.set_mesh / set_triangles / clear
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "PurrMeshCollider" and not locals.has("PurrMeshCollider"):
		return _mesh_collider_call(e, callee.name)
	# Chunks.chunk_at / set_viewer / remove_viewer / attach
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Chunks" and not locals.has("Chunks"):
		return _chunks_call(e, callee.name)
	# Audience.only / from
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Audience" and not locals.has("Audience"):
		return _audience_static_call(e, callee.name)
	# Visibility.create_group / update_group / destroy_group / set_group / set_component / reset_component
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Visibility" and not locals.has("Visibility"):
		return _visibility_call(e, callee.name)
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Basis" and callee.name == "looking_at":
		if e.args.is_empty():
			return ["", ""]
		var d := expr(e.args[0])
		var up: String = expr(e.args[1])[0] if e.args.size() > 1 else "float3(0, 1, 0)"
		return ["quaternion.LookRotation(-(%s), %s)" % [d[0], up], "Basis"]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "Quaternion" and not locals.has("Quaternion"):
		if callee.name == "from_euler":
			if e.args.size() != 1:
				return _bad_arity(e, "Quaternion.from_euler", 1)
			var ev := expr(e.args[0])
			if ev[0] == "":
				return ["", ""]
			return ["quaternion.Euler(%s)" % ev[0], "Quaternion"]
	if callee.k == "attr" and callee.obj.k == "name" and callee.obj.id == "multiplayer" and callee.name == "get_remote_sender_id":
		err(e, "PGD0069", "`multiplayer.get_remote_sender_id()` isn't used in simulated code: declare a command with `Simulated.command(fn).with_sender()` in `_ready()` and read its `sender: int` first parameter.")
		return ["", ""]
	if callee.k == "name" and callee.id == "str":
		return _str_call(e)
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
	if info.is_empty() and lower._systems.has(fclass) and (callee.k == "name" or (callee.obj.k == "name" and callee.obj.id == fclass)):
		var sys_info: Dictionary = lower._systems[fclass]
		var sf := lower._find_func_any(fclass, name)
		if not sf.is_empty() and sf.read and sf.get("static", false) and not sf.get("rpc", false) and not sys_info.bound_sim.has(name):
			sys_info.called_helpers[name] = true
			var sargs := PackedStringArray()
			for a in e.args:
				sargs.append(expr(a)[0])
			var sret := lower._ctx_type(sf.ret) if sf.ret != "" and sf.ret != "void" else "void"
			return ["%s_%s(%s)" % [fclass, name, ", ".join(sargs)], sret]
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
			"Vector4": return ["float4(%s)" % joined, "Vector4"]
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
		var cast_ek := lower.resolve_enum(name, _ctx_cls())
		if cast_ek != "" and args.size() == 1:
			return ["%s(%s)" % [lower._enums[cast_ek].purr, joined], "Enum:" + cast_ek]
		if name in ["floori", "ceili", "roundi"]:
			var fn: String = {"floori": "Floor", "ceili": "Ceil", "roundi": "Round"}[name]
			return ["int(Math.%s(%s))" % [fn, joined], "int"]
		if MATH.has(name):
			var type: String = args[0][1] if not args.is_empty() else "float"
			# Math functions such as sqrt always return a float, even for an integer argument.
			if type == "int" and (name.ends_with("f") or MATH[name] not in ["Abs", "Sign", "Min", "Max", "Clamp"]):
				type = "float"
			if type == "int" and MATH[name] in ["Min", "Max", "Clamp"]:
				for arg in args:
					if arg[1] == "float":
						type = "float"
						break
			if name in ["min", "max"] and args.size() != 2:
				if args.is_empty():
					err(e, "PGD0021", "`%s` needs at least one value, for example `%s(a, b)`." % [name, name])
					return ["", ""]
				var result: String = texts[0]
				for i in range(1, args.size()):
					result = "Math.%s(%s, %s)" % [MATH[name], result, texts[i]]
				return [result, type]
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
		var extra_hint := ""
		if name in ["get_node", "get_node_or_null"]:
			extra_hint = " In simulated code, reach other nodes through `@export` fields, `Simulated.find_all(Class)`, or a `SimulatedSystem` multi-component query (for `SimulatedComponent` children); use `get_node(...)` in `_ready()`, `_process()`, or `Simulated.view(...)`."
		elif name.begins_with("_") and not name in ["_ready", "_process", "_physics_process", "_input", "_unhandled_input", "_enter_tree", "_exit_tree"]:
			extra_hint = " Functions starting with `_` (not bound with `Simulated.on`/`command`) are local-only; remove the leading `_` to make it a simulated helper."
		err(e, "PGD0021", "`%s(...)` isn't a function simulated code can call: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`.%s" % [name, extra_hint])
		return ["", ""]
	var mutating_recv: bool = name in PurrLower.MUTATING_METHODS
	var o := expr(callee.obj, mutating_recv)
	if o[1] == "":
		return ["", ""]
	if o[1] == "String":
		return _string_method(e, o[0], name, args, texts)
	if o[1] == "Geometry.Mesh":
		return _geometry_mesh_method(e, o[0], name, args, texts)
	if o[1] == "Geometry.Bounds":
		return _geometry_bounds_method(e, o[0], name, args)
	if o[1] == "Navigation.NavMesh":
		return _nav_mesh_method(e, o[0], name, args)
	if o[1] == "Audience":
		return _audience_method(e, o[0], name, args)
	if o[1] == "PurrAnimator":
		return _animator_method(e, o[0], name, "")
	if o[1] == "PurrAnimatorStateInfo":
		return _animator_state_method(e, o[0], name)
	if o[1] == "PurrAnimatorTransitionInfo":
		return _animator_transition_method(e, o[0], name)
	if o[1].begins_with("BehaviorTree:"):
		return _behavior_tree_call(e, o[1].substr(13), name)
	if o[1].begins_with("Array["):
		return _array_method(e, o[0], o[1], name, args, texts)
	if o[1].begins_with("Dictionary["):
		return _dict_method(e, o[0], o[1], name, args, texts)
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
			"reparent":
				return _reparent_call(e, o[0], o[1], false, callee.obj, args)
			"get_parent":
				return _hierarchy_call(e, o[0], "get_parent", args)
			"get_child_count":
				return _hierarchy_call(e, o[0], "get_child_count", args)
			"get_child":
				return _hierarchy_call(e, o[0], "get_child", args)
			"apply_central_impulse":
				needs.world = 2
				lower._helpers_used["Impulse"] = true
				return ["Godot.Impulse(world, %s, %s)" % [o[0], joined], "void"]
			"give_ownership":
				if args.size() != 1:
					err(e, "PGD0100", "`give_ownership(player)` takes one player argument.")
					return ["", ""]
				return ["%s.Add(Owner { player = %s })" % [o[0], _as_player_id(args[0])], "void"]
			"remove_ownership":
				if not args.is_empty():
					err(e, "PGD0100", "`remove_ownership()` takes no arguments.")
					return ["", ""]
				return ["%s.Remove(Owner)" % o[0], "void"]
			"set_multiplayer_authority":
				err(e, "PGD0100", "`set_multiplayer_authority` isn't used on a simulated node: write `give_ownership(player)` (or `remove_ownership()`).")
				return ["", ""]
			"get_multiplayer_authority":
				err(e, "PGD0100", "`get_multiplayer_authority()` isn't used on a simulated node: read `owner_id`.")
				return ["", ""]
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
	if o[1] == "Quaternion":
		match name:
			"normalized":
				if not args.is_empty(): return _bad_arity(e, "Quaternion.normalized", 0)
				return ["Math.Normalize(%s)" % o[0], "Quaternion"]
			"inverse":
				if not args.is_empty(): return _bad_arity(e, "Quaternion.inverse", 0)
				return ["Math.Inverse(%s)" % o[0], "Quaternion"]
			"slerp":
				if args.size() != 2: return _bad_arity(e, "Quaternion.slerp", 2)
				return ["Math.Slerp(%s, %s, %s)" % [o[0], texts[0], texts[1]], "Quaternion"]
			"dot":
				if args.size() != 1: return _bad_arity(e, "Quaternion.dot", 1)
				return ["Math.Dot(%s, %s)" % [o[0], texts[0]], "float"]
			"get_euler":
				if args.size() > 1:
					err(e, "PGD0022", "`Quaternion.get_euler()` takes no arguments (YXZ order) in simulated code.")
					return ["", ""]
				lower._extra_helpers["QuatToEuler"] = "    float3 QuatToEuler(quaternion q)\n    {\n        float4 v = Math.Normalize(q).value;\n        float sinx = Math.Clamp(2.0 * (v.w * v.x - v.y * v.z), -1.0, 1.0);\n        float ex = Math.Asin(sinx);\n        if (Math.Abs(sinx) >= 0.99999)\n        {\n            float m00 = 1.0 - 2.0 * (v.y * v.y + v.z * v.z);\n            float m20 = 2.0 * (v.x * v.z - v.w * v.y);\n            return float3(ex, Math.Atan2(-m20, m00), 0.0);\n        }\n        float m02 = 2.0 * (v.x * v.z + v.w * v.y);\n        float m22 = 1.0 - 2.0 * (v.x * v.x + v.y * v.y);\n        float m10 = 2.0 * (v.x * v.y + v.w * v.z);\n        float m11 = 1.0 - 2.0 * (v.x * v.x + v.z * v.z);\n        return float3(ex, Math.Atan2(m02, m22), Math.Atan2(m10, m11));\n    }"
				return ["Godot.QuatToEuler(%s)" % o[0], "Vector3"]
	err(e, "PGD0022", "`%s.%s(...)` isn't lowered in simulated code: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % [o[1], name])
	return ["", ""]


# A call on this node: Godot's own methods it has in the match, and the class's helpers; [] for none of those
func _own_call(e: Dictionary, name: String) -> Array:
	if info.get("base", "") in PurrLower.FLAT_BASES:
		var flat := _own_call_2d(e, name)
		if not flat.is_empty():
			return flat
	if info.get("base", "") == "SimulatedCharacterBody3D":
		var states3d := {
			"is_on_floor": ["character.onFloor", "bool"], "is_on_wall": ["character.onWall", "bool"],
			"is_on_ceiling": ["character.onCeiling", "bool"],
			"is_on_floor_only": ["(character.onFloor && !character.onWall && !character.onCeiling)", "bool"],
			"is_on_wall_only": ["(character.onWall && !character.onFloor && !character.onCeiling)", "bool"],
			"is_on_ceiling_only": ["(character.onCeiling && !character.onFloor && !character.onWall)", "bool"],
			"get_floor_normal": ["character.floorNormal", "Vector3"], "get_wall_normal": ["character.wallNormal", "Vector3"],
		}
		if states3d.has(name):
			if not e.args.is_empty():
				err(e, "PGD0093", "`%s` takes nothing: a character moves by its `velocity`." % name)
				return ["", ""]
			needs.character3d = maxi(needs.character3d, 1)
			return states3d[name]
		if name == "move_and_slide":
			if not e.args.is_empty():
				err(e, "PGD0093", "`move_and_slide` takes nothing: a character moves by its `velocity`.")
				return ["", ""]
			needs.xf = 2
			needs.character3d = 2
			needs.time = true
			needs.physics = true
			return ["Godot.Characters3D.MoveAndSlide(physics, body, character, time.dt)", "bool"]
	match name:
		"queue_free":
			return ["%s.Destroy()" % me(), "void"]
		"reparent":
			return _reparent_call(e, me(), "Entity:" + info.get("name", ""), true)
		"get_parent":
			return _hierarchy_call(e, me(), "get_parent")
		"get_child_count":
			return _hierarchy_call(e, me(), "get_child_count")
		"get_child":
			return _hierarchy_call(e, me(), "get_child")
		"apply_central_impulse":
			if not body_class or e.args.size() != 1:
				return []
			needs.xf = 2
			return ["body.impulse += %s" % expr(e.args[0])[0], "void"]
		"give_ownership":
			if e.args.size() != 1:
				err(e, "PGD0100", "`give_ownership(player)` takes one player argument.")
				return ["", ""]
			return ["%s.Add(Owner { player = %s })" % [me(), _as_player_id(expr(e.args[0]))], "void"]
		"remove_ownership":
			if not e.args.is_empty():
				err(e, "PGD0100", "`remove_ownership()` takes no arguments.")
				return ["", ""]
			return ["%s.Remove(Owner)" % me(), "void"]
		"set_multiplayer_authority":
			err(e, "PGD0100", "`set_multiplayer_authority` isn't used on a simulated node: write `give_ownership(player)` (or `remove_ownership()`).")
			return ["", ""]
		"get_multiplayer_authority":
			err(e, "PGD0100", "`get_multiplayer_authority()` isn't used on a simulated node: read `owner_id`.")
			return ["", ""]
	# Its own functions, then those it inherits, nearest first; an ancestor's copied as a class's is that class's
	var chain: Array = info.get("chain", [info.get("name", "")])
	for i in range(chain.size() - 1, -1, -1):
		var cls: String = chain[i]
		if not lower._classes.has(cls):
			continue
		var ci: Dictionary = lower._classes[cls]
		var copy: Dictionary = ci.copies.get(name, {})
		if not copy.is_empty() and not ci.cmd_names.has(name) and not name.begins_with("_") and not ci.bound_sim.has(name):
			called[name] = true
			return _helper_call(e, copy, cls)
		for f in ci.funcs:
			if f.name == name and (ci.cmd_names.has(name) or f.get("rpc", false)):
				err(e, "PGD0072", "`%s` is a command: this machine's code sends it with `Simulated.send_command(node.%s, [...])`; simulated code calls a helper." % [name, name])
				return ["", ""]
			if f.name == name and f.read and not name.begins_with("_") and not ci.bound_sim.has(name) and not ci.bound_local.has(name):
				called[name] = true
				return _helper_call(e, f, cls)
	return []


const PHYSICS_BODY_TYPES := [
	"SimulatedRigidBody3D", "SimulatedAnimatableBody3D", "SimulatedCharacterBody3D", "SimulatedArea3D",
	"RigidBody3D", "AnimatableBody3D", "CharacterBody3D", "StaticBody3D", "Area3D", "PhysicsBody3D", "CollisionObject3D",
	"SimulatedRigidBody2D", "SimulatedAnimatableBody2D", "SimulatedCharacterBody2D", "SimulatedArea2D",
	"RigidBody2D", "AnimatableBody2D", "CharacterBody2D", "StaticBody2D", "Area2D", "PhysicsBody2D", "CollisionObject2D",
]


func _physics_body_of(node_expr: Dictionary, ctx_type: String, is_self: bool) -> String:
	if is_self:
		if not node_expr.is_empty() and node_expr.k == "name" and sys_params.has(node_expr.id):
			var sp_base: String = sys_params[node_expr.id].base
			if PurrLower.BASES.get(sp_base, "") != "":
				return sp_base
		elif body_class:
			return "%s (%s)" % [info.name, info.base]
		return ""
	if ctx_type.begins_with("Entity:"):
		var cls := ctx_type.substr(7)
		if lower._classes.has(cls) and PurrLower.BASES.get(lower._classes[cls].base, "") != "":
			return "%s (%s)" % [cls, lower._classes[cls].base]
	if node_expr.is_empty():
		return ""
	if node_expr.k == "name":
		var id: String = node_expr.id
		if id == "self" and body_class:
			return "%s (%s)" % [info.name, info.base]
		if sys_params.has(id) and PurrLower.BASES.get(sys_params[id].base, "") != "":
			return sys_params[id].base
		if local_raw_types.has(id) and str(local_raw_types[id]) in PHYSICS_BODY_TYPES:
			return str(local_raw_types[id])
		if not info.is_empty():
			var owner_cls := lower.declaring(info.name, "fields", id)
			if owner_cls != "":
				var ft: String = lower._classes[owner_cls].fields[id].type
				if ft in PHYSICS_BODY_TYPES:
					return ft
	elif node_expr.k == "attr" and node_expr.obj.k == "name" and node_expr.obj.id == "self" and not info.is_empty():
		var owner_cls := lower.declaring(info.name, "fields", node_expr.name)
		if owner_cls != "":
			var ft: String = lower._classes[owner_cls].fields[node_expr.name].type
			if ft in PHYSICS_BODY_TYPES:
				return ft
	elif node_expr.k == "binary" and node_expr.op == "as" and node_expr.r.k == "name" and str(node_expr.r.id) in PHYSICS_BODY_TYPES:
		return str(node_expr.r.id)
	return ""


func _reparent_call(e: Dictionary, target_expr: String, target_type: String, is_self: bool, target_node: Dictionary = {}, pre_args = null) -> Array:
	if e.args.size() < 1 or e.args.size() > 2:
		err(e, "PGD0104", "`reparent` takes the new parent and an optional `keep_global_transform` bool (`reparent(parent)`, `reparent(parent, false)`, or `reparent(null)` to detach).")
		return ["", ""]
	var self_body := _physics_body_of(target_node, target_type, is_self)
	if self_body != "":
		err(e, "PGD0104", "`reparent()` isn't supported on physics bodies (%s moves in physics space without a `Transform`): reparent a `SimulatedIdentity` or `SimulatedIdentity2D` node instead." % self_body)
		return ["", ""]
	var p: Array = pre_args[0] if pre_args != null else expr(e.args[0])
	if p[0] == "":
		return ["", ""]
	if p[1] != "Null" and not p[1].begins_with("Entity"):
		err(e.args[0], "PGD0104", "`reparent` expects a simulated node or `null`: this is a %s." % p[1])
		return ["", ""]
	if p[1] != "Null":
		var parent_body := _physics_body_of(e.args[0], p[1], false)
		if parent_body != "":
			err(e.args[0], "PGD0104", "`reparent()` can't target a physics body (%s doesn't carry a `Transform`): reparent under a `SimulatedIdentity` or `SimulatedIdentity2D` node instead." % parent_body)
			return ["", ""]
	var keep_arg := ""
	var keep_is_true := true
	if e.args.size() == 2:
		var k: Array = pre_args[1] if pre_args != null else expr(e.args[1])
		if k[0] == "":
			return ["", ""]
		if k[1] != "bool":
			err(e.args[1], "PGD0104", "`reparent`'s second argument (`keep_global_transform`) must be a bool: this is a %s." % k[1])
			return ["", ""]
		if e.args[1].k == "bool":
			if e.args[1].value:
				keep_is_true = true
			else:
				keep_is_true = false
				keep_arg = ", false"
		else:
			keep_is_true = false
			keep_arg = ", " + k[0]
	if keep_is_true:
		_reparented_keep[target_expr] = true
	else:
		_reparented_keep.erase(target_expr)
	return ["%s.SetParent(%s%s)" % [target_expr, p[0], keep_arg], "void"]


func _hierarchy_call(e: Dictionary, target_expr: String, name: String, pre_args = null) -> Array:
	match name:
		"get_parent":
			if not e.args.is_empty():
				err(e, "PGD0104", "`get_parent()` takes no arguments.")
				return ["", ""]
			needs.world = maxi(needs.world, 1)
			return ["world.Parent(%s)" % target_expr, "Entity"]
		"get_child_count":
			if not e.args.is_empty():
				err(e, "PGD0104", "`get_child_count()` takes no arguments.")
				return ["", ""]
			needs.world = maxi(needs.world, 1)
			return ["world.ChildCount(%s)" % target_expr, "int"]
		"get_child":
			if e.args.size() != 1:
				err(e, "PGD0104", "`get_child(idx)` takes one integer index.")
				return ["", ""]
			var idx: Array = pre_args[0] if pre_args != null else expr(e.args[0])
			if idx[0] == "":
				return ["", ""]
			if idx[1] != "int":
				err(e.args[0], "PGD0104", "`get_child(idx)` expects an int index: this is a %s." % idx[1])
				return ["", ""]
			needs.world = maxi(needs.world, 1)
			return ["world.Child(%s, %s)" % [target_expr, idx[0]], "Entity"]
	return ["", ""]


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
	if lower._classes[cls].cmd_names.has(found.name) or found.get("rpc", false):
		err(e, "PGD0072", "`%s` is a command: this machine's code sends it with `Simulated.send_command(node.%s, [...])`; simulated code calls a helper." % [name, name])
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
	mine.match_time = n.match_time
	mine.statics = n.statics.duplicate()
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
	for st in n.statics:
		args.append(PurrLower._comp_name(st) + "Statics")
	if n.xf > 0:
		args.append("world.Get<%s>(%s)" % [lower.box() + ".Body" if PurrLower.BASES[ci.base] != "" else "Transform", o])
	if n.character > 0:
		args.append("world.Get<GodotCharacter2D>(%s)" % o)
	if n.time:
		args.append("time")
	if n.match_time > 0:
		args.append("matchTime")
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
		mine.match_time = maxi(mine.match_time, n.match_time)
		for st in n.statics:
			mine.statics[st] = maxi(mine.statics.get(st, 0), n.statics[st])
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
		for c in each:
			if c[1] == 2:
				edits.append("world.Edit<%s>(e, c%d)" % [c[0], edits.size()])
				args.append("c%d" % (edits.size() - 1))
			else:
				args.append("world.Get<%s>(e)" % c[0])
		for st in n.statics:
			args.append(PurrLower._comp_name(st) + "Statics")
		var post_each := []
		if n.xf > 0:
			post_each.append([lower.box() + ".Body" if PurrLower.BASES[lower._classes[d].base] != "" else "Transform", n.xf])
		if n.character > 0:
			post_each.append(["GodotCharacter2D", n.character])
		for c in post_each:
			if c[1] == 2:
				edits.append("world.Edit<%s>(e, c%d)" % [c[0], edits.size()])
				args.append("c%d" % (edits.size() - 1))
			else:
				args.append("world.Get<%s>(e)" % c[0])
		if n.time:
			args.append("time")
		if n.match_time > 0:
			args.append("matchTime")
		if n.devices:
			args.append("devices")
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
	for st in mine.statics:
		more.append("%s%sStatics %sStatics" % ["mut " if mine.statics[st] == 2 else "", st, PurrLower._comp_name(st)])
	if mine.time:
		more.append("Time time")
	if mine.match_time > 0:
		more.append("%sGodot.MatchTime matchTime" % ("mut " if mine.match_time == 2 else ""))
	if mine.devices:
		more.append("Devices devices")
	if mine.physics:
		more.append("%s.Physics physics" % lower.box())
	for q in mine.queries:
		more.append("query (%s) every%s" % [("%s %s" % [q, PurrLower._comp_name(q)]) if mine.queries[q] else "with " + q, q])
	var fn := "Call_%s_%s" % [other, name]
	if _emitting():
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
	for st in mine.statics:
		call_args.append(PurrLower._comp_name(st) + "Statics")
	if mine.time:
		call_args.append("time")
	if mine.match_time > 0:
		call_args.append("matchTime")
	if mine.devices:
		call_args.append("devices")
	if mine.physics:
		call_args.append("physics")
	for q in mine.queries:
		call_args.append("every" + q)
	return ["Godot.%s(%s)" % [fn, ", ".join(call_args)], lower._ctx_type(base.ret) if ret != "void" else "void"]


# `super(...)` in a handler or helper (or `super.name(...)`): the nearest ancestor's `name`; a plain helper is called
# directly (`<Class>_<name>`), while a bound handler is also written as `<Class>_<name>_Super` (PurrLower._super_targets)
func _super_call(e: Dictionary, name: String) -> Array:
	var chain: Array = info.get("chain", [])
	# Above the class that writes this function: a copy of Enemy's `_tick` as a Minion's calls Enemy's ancestor's
	var from: int = chain.find(fclass) - 1 if chain.has(fclass) else chain.size() - 2
	for i in range(from, -1, -1):
		var cls: String = chain[i]
		if not lower._classes.has(cls):
			continue
		var anc: Dictionary = lower._classes[cls]
		for f in anc.funcs:
			if f.name == name and f.read:
				if PurrLower._is_plain_helper(anc, f):
					return _helper_call(e, f, cls)
				if not planning:
					lower._want_super(cls, f)
				return _helper_call(e, f, cls, "%s_%s_Super" % [cls, f.name])
	err(e, "PGD0081", "`super` here calls `%s` of an ancestor of %s, and none of its ancestors has one: call a helper by its own name, or drop the `super` line." % [name, info.get("name", "this script")])
	return ["", ""]


# A call of a helper of `cls`: this class's, or an ancestor's, whose component this one hands it as a parent's
func _helper_call(e: Dictionary, f: Dictionary, cls: String, fn_name := "") -> Array:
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
	var ret := lower._ctx_type(f.ret, cls) if f.ret != "" and f.ret != "void" else "void"
	var callee := fn_name if fn_name != "" else "%s_%s" % [cls, f.name]
	return ["%s(%s)" % [callee, ", ".join(texts)], ret]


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


# ---------------------------------------------------------------------------
# Simulated.view(func(): ...) and Simulated.view_verified(func(): ...)

const _VIEW_GLOBALS := ["str", "print", "prints", "printt", "printerr", "push_warning", "push_error",
	"abs", "absf", "absi", "sign", "signf", "signi", "min", "minf", "mini", "max", "maxf", "maxi",
	"clamp", "clampf", "clampi", "floor", "floorf", "floori", "ceil", "ceilf", "ceili", "round", "roundf", "roundi", "sqrt",
	"sin", "cos", "tan", "asin", "acos", "atan", "atan2", "pow", "exp", "log", "lerp", "lerpf",
	"deg_to_rad", "rad_to_deg", "smoothstep", "is_instance_valid", "typeof", "int", "float", "bool",
	"range", "len", "load", "preload", "randf", "randi", "randf_range", "randi_range", "weakref"]

const _VIEW_ASSIGN_OPS := ["=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]


func _is_sim_member(id: String) -> bool:
	if info.is_empty():
		return false
	if info.fields.has(id) or lower.declaring(info.name, "fields", id) != "":
		return true
	if lower.declaring(info.name, "statics", id) != "":
		return true
	if lower.declaring(info.name, "consts", id) != "":
		return true
	if id == "owner_id":
		return true
	if id in ["position", "global_position", "quaternion", "linear_velocity", "angular_velocity", "rewind"]:
		return true
	if info.get("base", "") in PurrLower.FLAT_BASES and id in ["rotation", "global_rotation", "velocity"]:
		return true
	if not body_class and id == "scale":
		return true
	return false


func _view_call(e: Dictionary, verified: bool) -> Array:
	var fn_label := "view_verified" if verified else "view"
	if not verified and e.args.size() == 2 and e.args[0].k == "lambda":
		err(e, "PGD0099", "`Simulated.view` takes only the lambda: for server-confirmed delivery, write `Simulated.view_verified(func(): ...)`.")
		return ["", ""]
	if e.args.size() != 1 or e.args[0].k != "lambda" or not e.args[0].params.is_empty():
		err(e, "PGD0099", "`Simulated.%s` takes a zero-argument lambda: `Simulated.%s(func(): ...)`." % [fn_label, fn_label])
		return ["", ""]
	var lam: Dictionary = e.args[0]
	var toks: Array = lam.toks
	var raw: String = lam.raw
	var body_start: int = lam.body_start
	# Collect lambda-local variable names (`var x`, `for x in`)
	var lam_locals := {}
	for k in toks.size():
		if toks[k].k == "kw" and toks[k].text in ["var", "for"] and k + 1 < toks.size() and toks[k + 1].k == "ident":
			lam_locals[toks[k + 1].text] = true
	var captures := []       # [{key, param, expr_text, purr}]
	var cap_by_key := {}     # key -> param
	var replacements := []   # [{start, end, text}]
	var i := 0
	var n := toks.size()
	while i < n:
		var t: Dictionary = toks[i]
		# Reject nested Simulated.view / Simulated.view_verified
		if t.k == "ident" and t.text == "Simulated" and i + 2 < n and toks[i + 1].text == "." \
				and toks[i + 2].text in ["view", "view_verified"]:
			err(t, "PGD0099", "a `Simulated.view` can't be nested inside another `Simulated.view`.")
			return ["", ""]
		if t.k != "ident" and not (t.k == "kw" and t.text == "self"):
			i += 1
			continue
		# Member after `.` is handled with its receiver
		if i > 0 and toks[i - 1].k == "op" and toks[i - 1].text == ".":
			i += 1
			continue
		# Skip declarations / type annotations
		if i > 0 and toks[i - 1].text in ["var", "for", "as", "is", "->"]:
			i += 1
			continue
		# Case A: `Match.<member>`
		if t.text == "Match" and i + 2 < n and toks[i + 1].text == "." and toks[i + 2].k == "ident":
			if i + 3 < n and toks[i + 3].k == "op" and toks[i + 3].text in _VIEW_ASSIGN_OPS:
				err(t, "PGD0099", "`Simulated.%s` runs on this machine alone and can't change `Match.%s`." % [fn_label, toks[i + 2].text])
				return ["", ""]
			var syn := {"k": "attr", "obj": {"k": "name", "id": "Match", "line": t.line, "col": t.col},
				"name": toks[i + 2].text, "line": t.line, "col": t.col}
			var r := expr(syn)
			if r[0] == "":
				return ["", ""]
			var pname := _add_view_capture(captures, cap_by_key, "match:" + toks[i + 2].text, r, t)
			if pname == "":
				return ["", ""]
			replacements.append({"start": t.pos - body_start, "end": toks[i + 2].end - body_start, "text": pname})
			i += 3
			continue
		# Case B: `<Class>.<static_or_const>`
		if t.k == "ident" and lower._classes.has(t.text) and i + 2 < n and toks[i + 1].text == "." and toks[i + 2].k == "ident":
			var mname: String = toks[i + 2].text
			if lower.declaring(t.text, "statics", mname) != "" or lower.declaring(t.text, "consts", mname) != "":
				if i + 3 < n and toks[i + 3].k == "op" and toks[i + 3].text in _VIEW_ASSIGN_OPS:
					err(t, "PGD0099", "`Simulated.%s` runs on this machine alone and can't change `%s.%s`." % [fn_label, t.text, mname])
					return ["", ""]
				var syn := {"k": "attr", "obj": {"k": "name", "id": t.text, "line": t.line, "col": t.col},
					"name": mname, "line": t.line, "col": t.col}
				var r := expr(syn)
				if r[0] == "":
					return ["", ""]
				var pname := _add_view_capture(captures, cap_by_key, "cls:%s.%s" % [t.text, mname], r, t)
				if pname == "":
					return ["", ""]
				replacements.append({"start": t.pos - body_start, "end": toks[i + 2].end - body_start, "text": pname})
				i += 3
				continue
		# Case C: `self.<sim_member>` vs `self.<other>`
		if t.text == "self":
			if i + 2 < n and toks[i + 1].text == "." and toks[i + 2].k == "ident" \
					and not (i + 3 < n and toks[i + 3].text == "(") and _is_sim_member(toks[i + 2].text):
				var mname: String = toks[i + 2].text
				if i + 3 < n and toks[i + 3].k == "op" and toks[i + 3].text in _VIEW_ASSIGN_OPS:
					err(t, "PGD0099", "`Simulated.%s` runs on this machine alone and can't change simulated state `%s`." % [fn_label, mname])
					return ["", ""]
				var r := expr({"k": "name", "id": mname, "line": t.line, "col": t.col})
				if r[0] == "":
					return ["", ""]
				var pname := _add_view_capture(captures, cap_by_key, "var:" + mname, r, t)
				if pname == "":
					return ["", ""]
				replacements.append({"start": t.pos - body_start, "end": toks[i + 2].end - body_start, "text": pname})
				i += 3
				continue
			replacements.append({"start": t.pos - body_start, "end": t.end - body_start, "text": "_self"})
			i += 1
			continue
		# Case C2: `<sys_param>.<member>` inside a `SimulatedSystem`
		if t.k == "ident" and sys_params.has(t.text):
			if i + 2 < n and toks[i + 1].text == "." and toks[i + 2].k == "ident" \
					and not (i + 3 < n and toks[i + 3].text == "("):
				var mname: String = toks[i + 2].text
				var sp: Dictionary = sys_params[t.text]
				var is_sim_m: bool = not mname.begins_with("_") and (
					(sp.kind == "comp" and (lower._classes[sp.cls].fields.has(mname) or lower.declaring(sp.cls, "fields", mname) != ""))
					or mname in ["owner_id", "position", "global_position", "quaternion", "linear_velocity", "angular_velocity", "rotation", "global_rotation", "velocity", "scale"])
				if is_sim_m:
					if i + 3 < n and toks[i + 3].k == "op" and toks[i + 3].text in _VIEW_ASSIGN_OPS:
						err(t, "PGD0099", "`Simulated.%s` runs on this machine alone and can't change simulated state `%s.%s`." % [fn_label, t.text, mname])
						return ["", ""]
					var r := _sys_param_attr({"line": t.line, "col": t.col}, t.text, mname, false)
					if r[0] == "":
						return ["", ""]
					var pname := _add_view_capture(captures, cap_by_key, "sys:%s.%s" % [t.text, mname], r, t)
					if pname == "":
						return ["", ""]
					replacements.append({"start": t.pos - body_start, "end": toks[i + 2].end - body_start, "text": pname})
					i += 3
					continue
			replacements.append({"start": t.pos - body_start, "end": t.end - body_start, "text": "_self"})
			i += 1
			continue
		# Case D: bare identifier
		var id: String = t.text
		if lam_locals.has(id):
			i += 1
			continue
		var is_call: bool = i + 1 < n and toks[i + 1].text == "("
		if is_call:
			var upper: bool = id.length() > 0 and id[0] >= "A" and id[0] <= "Z"
			if not upper and not id in _VIEW_GLOBALS:
				replacements.append({"start": t.pos - body_start, "end": t.end - body_start, "text": "_self." + id})
			i += 1
			continue
		if renamed.has(id) or locals.has(id) or _is_sim_member(id):
			if i + 1 < n and toks[i + 1].k == "op" and toks[i + 1].text in _VIEW_ASSIGN_OPS:
				err(t, "PGD0099", "`Simulated.%s` runs on this machine alone and can't change simulated state `%s`." % [fn_label, id])
				return ["", ""]
			var r := expr({"k": "name", "id": id, "line": t.line, "col": t.col})
			if r[0] == "":
				return ["", ""]
			var pname := _add_view_capture(captures, cap_by_key, "var:" + id, r, t)
			if pname == "":
				return ["", ""]
			replacements.append({"start": t.pos - body_start, "end": t.end - body_start, "text": pname})
			i += 1
			continue
		var is_upper: bool = id.length() > 0 and id[0] >= "A" and id[0] <= "Z"
		if not is_upper and not id in ["PI", "TAU", "INF", "NAN"]:
			# Node property or `_` local field (e.g. `is_owner`, `visible`, `_sprite`)
			replacements.append({"start": t.pos - body_start, "end": t.end - body_start, "text": "_self." + id})
		i += 1
	var self_expr := "default" if is_global_sys else me()
	if not _emitting():
		return ["", "void"]
	# Rewrite source from back to front so offsets stay exact
	replacements.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.start > b.start)
	var rewritten := raw
	for rep in replacements:
		if rep.start >= 0 and rep.end >= rep.start and rep.end <= rewritten.length():
			rewritten = rewritten.substr(0, rep.start) + rep.text + rewritten.substr(rep.end)
	var body := _dedent_view_body(rewritten)
	var idx := lower._view_events.size()
	var ev_name := "V%d" % idx
	var ev_fields := []
	var param_names := []
	var send_parts := PackedStringArray(["self = %s" % self_expr, "line = %d" % e.line])
	for cap in captures:
		ev_fields.append({"name": cap.param, "purr": cap.purr})
		param_names.append(cap.param)
		send_parts.append("%s = %s" % [cap.param, cap.expr_text])
	lower._view_events.append({"name": ev_name, "fields": ev_fields, "file": lower._file, "line": e.line})
	lower.views["Godot.Views." + ev_name] = {"fn": "v%d" % idx, "params": param_names, "body": body, "verified": verified}
	return ["Send(Godot.Views.%s { %s })" % [ev_name, ", ".join(send_parts)], "void"]


func _add_view_capture(captures: Array, cap_by_key: Dictionary, key: String, r: Array, tok: Dictionary) -> String:
	if cap_by_key.has(key):
		return cap_by_key[key]
	var pt := lower.purr_of_ctx(r[1])
	if pt == "":
		err(tok, "PGD0099", "can't capture `%s` (%s) in `Simulated.view`: capture a plain value, String, Array, Dictionary, or simulated node." % [tok.text, r[1]])
		return ""
	var pname := "a%d" % captures.size()
	cap_by_key[key] = pname
	captures.append({"key": key, "param": pname, "expr_text": r[0], "purr": pt})
	return pname


static func _dedent_view_body(raw: String) -> String:
	var lines := raw.replace("\r", "").split("\n")
	var start := 0
	while start < lines.size() and lines[start].strip_edges() == "":
		start += 1
	var end := lines.size() - 1
	while end >= start and lines[end].strip_edges() == "":
		end -= 1
	if start > end:
		return "pass"
	if start == end:
		return lines[start].strip_edges()
	var kept := lines.slice(start, end + 1)
	var min_indent := 1000000
	for l in kept:
		if l.strip_edges() == "":
			continue
		var w := 0
		while w < l.length() and (l[w] == " " or l[w] == "\t"):
			w += 1
		min_indent = mini(min_indent, w)
	if min_indent == 1000000:
		min_indent = 0
	var out := PackedStringArray()
	for l in kept:
		out.append(l.substr(min_indent) if l.length() >= min_indent else "")
	return "\n".join(out)


# ---------------------------------------------------------------------------
# String, Array[T], and Dictionary[K, V] operations

func _str_call(e: Dictionary) -> Array:
	if e.args.is_empty():
		return ["\"\"", "String"]
	if e.args.size() == 1 and e.args[0].k == "str":
		return ["\"%s\"" % PurrLower._escape_str(e.args[0].text), "String"]
	var parts := ""
	for a in e.args:
		if a.k == "str":
			parts += PurrLower._escape_str(a.text).replace("{", "{{").replace("}", "}}")
			continue
		var r := expr(a)
		if r[0] == "":
			return ["", ""]
		if e.args.size() == 1 and r[1] == "String":
			return [r[0], "String"]
		parts += "{" + r[0] + "}"
	return ["$\"%s\"" % parts, "String"]


func _string_method(e: Dictionary, recv: String, name: String, args: Array, texts: PackedStringArray) -> Array:
	match name:
		"length":
			return ["%s.length" % recv, "int"]
		"is_empty":
			return ["(%s.length == 0)" % recv, "bool"]
		"contains":
			return ["%s.Contains(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "String.contains", 1)
		"begins_with":
			return ["%s.StartsWith(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "String.begins_with", 1)
		"ends_with":
			return ["%s.EndsWith(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "String.ends_with", 1)
		"find":
			return ["%s.IndexOf(%s)" % [recv, texts[0]], "int"] if args.size() == 1 else _bad_arity(e, "String.find", 1)
		"substr":
			if args.size() == 1:
				return ["%s.Substring(%s)" % [recv, texts[0]], "String"]
			if args.size() == 2:
				return ["%s.Substring(%s, %s)" % [recv, texts[0], texts[1]], "String"]
			return _bad_arity(e, "String.substr", 2)
		"to_upper":
			return ["%s.ToUpper()" % recv, "String"]
		"to_lower":
			return ["%s.ToLower()" % recv, "String"]
		"strip_edges":
			return ["%s.Trim()" % recv, "String"]
		"replace":
			return ["%s.Replace(%s, %s)" % [recv, texts[0], texts[1]], "String"] if args.size() == 2 else _bad_arity(e, "String.replace", 2)
		"split":
			return ["%s.Split(%s)" % [recv, texts[0]], "Array[String]"] if args.size() == 1 else _bad_arity(e, "String.split", 1)
		"casecmp_to":
			return ["%s.CompareTo(%s)" % [recv, texts[0]], "int"] if args.size() == 1 else _bad_arity(e, "String.casecmp_to", 1)
		"nocasecmp_to":
			return ["%s.ToLower().CompareTo(%s.ToLower())" % [recv, texts[0]], "int"] if args.size() == 1 else _bad_arity(e, "String.nocasecmp_to", 1)
		"to_int":
			lower._extra_helpers["ToInt"] = "    int ToInt(string s)\n    {\n        if (int.TryParse(s.Trim(), out var n)) return n;\n        return 0;\n    }"
			return ["Godot.ToInt(%s)" % recv, "int"]
		"to_float":
			lower._extra_helpers["ToFloat"] = "    float ToFloat(string s)\n    {\n        if (float.TryParse(s.Trim(), out var f)) return f;\n        return 0.0;\n    }"
			return ["Godot.ToFloat(%s)" % recv, "float"]
	err(e, "PGD0022", "`String.%s(...)` isn't lowered in simulated code: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % name)
	return ["", ""]


func _array_method(e: Dictionary, recv: String, arr_type: String, name: String, args: Array, texts: PackedStringArray) -> Array:
	var g := PurrLower.parse_generic(arr_type)
	var elem_ctx: String = g[1]
	var elem_purr := lower.purr_of_ctx(elem_ctx)
	match name:
		"size":
			return ["%s.count" % recv, "int"]
		"is_empty":
			return ["(%s.count == 0)" % recv, "bool"]
		"append", "push_back":
			return ["%s.Add(%s)" % [recv, texts[0]], "void"] if args.size() == 1 else _bad_arity(e, "Array." + name, 1)
		"push_front":
			return ["%s.Insert(0, %s)" % [recv, texts[0]], "void"] if args.size() == 1 else _bad_arity(e, "Array.push_front", 1)
		"insert":
			return ["%s.Insert(%s, %s)" % [recv, texts[0], texts[1]], "void"] if args.size() == 2 else _bad_arity(e, "Array.insert", 2)
		"remove_at":
			return ["%s.RemoveAt(%s)" % [recv, texts[0]], "void"] if args.size() == 1 else _bad_arity(e, "Array.remove_at", 1)
		"erase":
			return ["%s.Remove(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "Array.erase", 1)
		"clear":
			return ["%s.Clear()" % recv, "void"]
		"has":
			return ["%s.Contains(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "Array.has", 1)
		"find":
			return ["%s.IndexOf(%s)" % [recv, texts[0]], "int"] if args.size() == 1 else _bad_arity(e, "Array.find", 1)
		"duplicate":
			return [recv, arr_type]
		"front":
			return ["%s[0]" % recv, elem_ctx]
		"back":
			return ["%s[%s.count - 1]" % [recv, recv], elem_ctx]
		"resize":
			return ["%s.Resize(%s)" % [recv, texts[0]], "void"] if args.size() == 1 else _bad_arity(e, "Array.resize", 1)
		"sort":
			if elem_ctx == "String":
				return ["%s.Sort(a, b) { return a.CompareTo(b) < 0; }" % recv, "void"]
			if elem_ctx in ["int", "float"]:
				return ["%s.Sort(a, b) { return a < b; }" % recv, "void"]
			err(e, "PGD0022", "`sort()` orders `Array[int]`, `Array[float]`, and `Array[String]`: this is `%s`." % arr_type)
			return ["", ""]
		"pop_back":
			var hname := "PopBack_" + _mangle_type(elem_purr)
			lower._extra_helpers[hname] = "    %s %s(mut List<%s> list)\n    {\n        if (list.count == 0) return default;\n        %s last = list[list.count - 1];\n        list.RemoveAt(list.count - 1);\n        return last;\n    }" % [elem_purr, hname, elem_purr, elem_purr]
			return ["Godot.%s(%s)" % [hname, recv], elem_ctx]
		"reverse":
			var hname := "Reverse_" + _mangle_type(elem_purr)
			lower._extra_helpers[hname] = "    void %s(mut List<%s> list)\n    {\n        mut int lo = 0;\n        mut int hi = list.count - 1;\n        while (lo < hi)\n        {\n            %s tmp = list[lo];\n            list[lo] = list[hi];\n            list[hi] = tmp;\n            lo += 1;\n            hi -= 1;\n        }\n    }" % [hname, elem_purr, elem_purr]
			return ["Godot.%s(%s)" % [hname, recv], "void"]
	err(e, "PGD0022", "`%s.%s(...)` isn't lowered in simulated code: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % [arr_type, name])
	return ["", ""]


func _dict_method(e: Dictionary, recv: String, dict_type: String, name: String, args: Array, texts: PackedStringArray) -> Array:
	var g := PurrLower.parse_generic(dict_type)
	var k_ctx: String = g[1]
	var v_ctx: String = g[2]
	var k_purr := lower.purr_of_ctx(k_ctx)
	var v_purr := lower.purr_of_ctx(v_ctx)
	match name:
		"size":
			return ["%s.count" % recv, "int"]
		"is_empty":
			return ["(%s.count == 0)" % recv, "bool"]
		"has":
			return ["%s.Has(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "Dictionary.has", 1)
		"get":
			if args.size() == 2:
				return ["(%s.Get(%s) ?? %s)" % [recv, texts[0], texts[1]], v_ctx]
			if args.size() == 1:
				return ["(%s.Get(%s)!)" % [recv, texts[0]], v_ctx]
			return _bad_arity(e, "Dictionary.get", 2)
		"erase":
			return ["%s.Remove(%s)" % [recv, texts[0]], "bool"] if args.size() == 1 else _bad_arity(e, "Dictionary.erase", 1)
		"clear":
			return ["%s.Clear()" % recv, "void"]
		"duplicate":
			return [recv, dict_type]
		"keys":
			var hname := "MapKeys_%s_%s" % [_mangle_type(k_purr), _mangle_type(v_purr)]
			lower._extra_helpers[hname] = "    List<%s> %s(Map<%s, %s> map)\n    {\n        mut List<%s> out = [];\n        foreach (var entry in map) out.Add(entry.key);\n        return out;\n    }" % [k_purr, hname, k_purr, v_purr, k_purr]
			return ["Godot.%s(%s)" % [hname, recv], "Array[%s]" % k_ctx]
		"values":
			var hname := "MapValues_%s_%s" % [_mangle_type(k_purr), _mangle_type(v_purr)]
			lower._extra_helpers[hname] = "    List<%s> %s(Map<%s, %s> map)\n    {\n        mut List<%s> out = [];\n        foreach (var entry in map) out.Add(entry.value);\n        return out;\n    }" % [v_purr, hname, k_purr, v_purr, v_purr]
			return ["Godot.%s(%s)" % [hname, recv], "Array[%s]" % v_ctx]
	err(e, "PGD0022", "`%s.%s(...)` isn't lowered in simulated code: if it belongs to this machine, put it in `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`." % [dict_type, name])
	return ["", ""]


func _bad_arity(e: Dictionary, fn: String, want: int) -> Array:
	err(e, "PGD0022", "`%s` takes %d argument%s." % [fn, want, "" if want == 1 else "s"])
	return ["", ""]


static func _mangle_type(pt: String) -> String:
	return pt.replace("<", "_").replace(">", "").replace(",", "_").replace(" ", "").replace(".", "_")


const _KEY_VALUES := {"KEY_A": KEY_A, "KEY_B": KEY_B, "KEY_C": KEY_C, "KEY_D": KEY_D, "KEY_E": KEY_E, "KEY_F": KEY_F,
	"KEY_G": KEY_G, "KEY_H": KEY_H, "KEY_I": KEY_I, "KEY_J": KEY_J, "KEY_K": KEY_K, "KEY_L": KEY_L, "KEY_M": KEY_M,
	"KEY_N": KEY_N, "KEY_O": KEY_O, "KEY_P": KEY_P, "KEY_Q": KEY_Q, "KEY_R": KEY_R, "KEY_S": KEY_S, "KEY_T": KEY_T,
	"KEY_U": KEY_U, "KEY_V": KEY_V, "KEY_W": KEY_W, "KEY_X": KEY_X, "KEY_Y": KEY_Y, "KEY_Z": KEY_Z,
	"KEY_0": KEY_0, "KEY_1": KEY_1, "KEY_2": KEY_2, "KEY_3": KEY_3, "KEY_4": KEY_4, "KEY_5": KEY_5, "KEY_6": KEY_6,
	"KEY_7": KEY_7, "KEY_8": KEY_8, "KEY_9": KEY_9, "KEY_SPACE": KEY_SPACE, "KEY_ENTER": KEY_ENTER,
	"KEY_ESCAPE": KEY_ESCAPE, "KEY_TAB": KEY_TAB, "KEY_SHIFT": KEY_SHIFT, "KEY_CTRL": KEY_CTRL, "KEY_ALT": KEY_ALT,
	"KEY_UP": KEY_UP, "KEY_DOWN": KEY_DOWN, "KEY_LEFT": KEY_LEFT, "KEY_RIGHT": KEY_RIGHT}


# ---------------------------------------------------------------------------
# SimulatedSystem parameter member access & calls: direct component / body access on `this` entity

func _sys_param_attr(e: Dictionary, pid: String, name: String, target: bool) -> Array:
	var sp: Dictionary = sys_params[pid]
	if name == "owner_id":
		if target:
			err(e, "PGD0100", "`owner_id` is read-only: call `give_ownership(player)` or `remove_ownership()`.")
			return ["", ""]
		needs.world = maxi(needs.world, 1)
		lower._helpers_used["OwnerOf"] = true
		return ["Godot.OwnerOf(world, this)", "PlayerID"]
	if name == "is_owner" or name == "mine":
		err(e, "PGD0100", "`%s` is this machine's only and can't be read in simulated code: compare `owner_id`, or read `is_owner` in `Simulated.view(func(): ...)`, `Simulated.local(...)`, or `_process`." % name)
		return ["", ""]
	if sp.kind == "comp":
		var cls: String = sp.cls
		var ci: Dictionary = lower._classes[cls]
		if ci.fields.has(name):
			sp.mode = 2 if target else maxi(sp.mode, 1)
			return ["%s.%s" % [pid, name], lower._ctx_type(ci.fields[name].type, cls)]
		var owner := lower.declaring(cls, "fields", name)
		if owner != "":
			for other_id in sys_params:
				if sys_params[other_id].kind == "comp" and sys_params[other_id].cls == owner:
					sys_params[other_id].mode = 2 if target else maxi(sys_params[other_id].mode, 1)
					return ["%s.%s" % [other_id, name], lower._ctx_type(lower._classes[owner].fields[name].type, owner)]
			needs.parents[owner] = 2 if target else maxi(needs.parents.get(owner, 0), 1)
			return ["%s.%s" % [PurrLower._comp_name(owner), name], lower._ctx_type(lower._classes[owner].fields[name].type, owner)]
		if ci.local_fields.has(name):
			err(e, "PGD0074", "`%s` is this machine's field (its name starts with `_`), and the match doesn't have it: read it from `Simulated.view(func(): ...)`, a function given to `Simulated.local(...)`, or `_process`, or drop the `_` to make it the match's state." % name)
			return ["", ""]
		if lower.declaring(cls, "signals", name) != "":
			return ["this", "Signal:" + name]
		var xf := _sys_transform(sp.base, name, e, target)
		if not xf.is_empty():
			return xf
		err(e, "PGD0060", "%s has no field `%s` the match holds: a field with `_` is that machine's own, and a node's place is read from its own script." % [cls, name])
		return ["", ""]
	var xf := _sys_transform(sp.base, name, e, target, pid)
	if not xf.is_empty():
		return xf
	err(e, "PGD0019", "`%s` of a %s isn't lowered yet." % [name, sp.base])
	return ["", ""]


func _mark_sys_body(bvar: String, base: String, target: bool) -> void:
	if sys_params.has(bvar):
		sys_params[bvar].mode = 2 if target else maxi(sys_params[bvar].mode, 1)
	else:
		needs.xf = 2 if target else maxi(needs.xf, 1)
	if sys_body_base == "":
		sys_body_base = base


func _sys_transform(base: String, id: String, e: Dictionary, target: bool, explicit_body := "") -> Array:
	var is_body: bool = PurrLower.BASES.get(base, "") != ""
	var is_flat: bool = base in PurrLower.FLAT_BASES
	if is_flat:
		var bvar: String = explicit_body if explicit_body != "" else (sys_body_param if sys_body_param != "" else "body")
		if base == "SimulatedCharacterBody2D":
			if id == "velocity":
				needs.character = 2 if target else maxi(needs.character, 1)
				return ["character.velocity", "Vector2"]
			if id in ["linear_velocity", "angular_velocity"]:
				err(e, "PGD0015", "a CharacterBody2D moves by its `velocity` and move_and_slide(): `%s` is a RigidBody2D's." % id)
				return ["", ""]
		var map := {"position": [bvar + ".position", "Vector2"], "global_position": [bvar + ".position", "Vector2"],
			"rotation": [bvar + ".angle", "float"], "global_rotation": [bvar + ".angle", "float"],
			"rewind": [bvar + ".rewind", "bool"]}
		if base != "SimulatedArea2D" and base != "SimulatedCharacterBody2D":
			map["linear_velocity"] = [bvar + ".velocity", "Vector2"]
			map["angular_velocity"] = [bvar + ".spin", "float"]
		if map.has(id):
			_mark_sys_body(bvar, base, target)
			return map[id]
		if id in ["rotation_degrees", "global_rotation_degrees", "transform", "global_transform", "scale", "global_scale", "skew"]:
			err(e, "PGD0015", "`%s` isn't lowered yet: a simulated 2D body's turn is `rotation` (radians), its place `position` or `global_position`." % id)
			return ["", ""]
		return []
	if is_body:
		var bvar: String = explicit_body if explicit_body != "" else (sys_body_param if sys_body_param != "" else "body")
		var map := {"position": [bvar + ".position", "Vector3"], "global_position": [bvar + ".position", "Vector3"],
			"quaternion": [bvar + ".rotation", "Quaternion"], "linear_velocity": [bvar + ".velocity", "Vector3"],
			"angular_velocity": [bvar + ".angularVelocity", "Vector3"], "rewind": [bvar + ".rewind", "bool"]}
		if map.has(id):
			_mark_sys_body(bvar, base, target)
			return map[id]
		if id in ["rotation", "rotation_degrees", "global_rotation", "transform", "global_transform", "basis", "scale"]:
			err(e, "PGD0015", "`%s` isn't lowered yet: a simulated node's rotation is `quaternion` (a Quaternion), its place `position` or `global_position`." % id)
			return ["", ""]
		return []
	if base != "SimulatedComponent":
		var map := {"position": ["transform.localPosition", "Vector3"], "global_position": ["transform.position", "Vector3"],
			"quaternion": ["transform.localRotation", "Quaternion"], "scale": ["transform.localScale", "Vector3"]}
		if map.has(id):
			if target and id in ["position", "quaternion", "rotation", "scale"] and _reparented_keep.has("this"):
				err(e, "PGD0105", "`%s` is local to the parent, and this node was reparented with `keep_global_transform = true` earlier in this function: end-of-tick reparenting will overwrite it. Pass `reparent(parent, false)` when setting local coordinates right away." % id)
				return ["", ""]
			needs.xf = 2 if target else maxi(needs.xf, 1)
			return map[id]
		if id in ["rotation", "rotation_degrees", "global_rotation", "transform", "global_transform", "basis"]:
			err(e, "PGD0015", "`%s` isn't lowered yet: a simulated node's rotation is `quaternion` (a Quaternion), its place `position` or `global_position`." % id)
			return ["", ""]
	return []


func _sys_param_call(e: Dictionary, pid: String, name: String) -> Array:
	var sp: Dictionary = sys_params[pid]
	match name:
		"queue_free":
			return ["this.Destroy()", "void"]
		"reparent":
			return _reparent_call(e, "this", "Entity:" + sp.cls if sp.cls != "" else "Entity", true, {"k": "name", "id": pid})
		"get_parent":
			return _hierarchy_call(e, "this", "get_parent")
		"get_child_count":
			return _hierarchy_call(e, "this", "get_child_count")
		"get_child":
			return _hierarchy_call(e, "this", "get_child")
		"give_ownership":
			if e.args.size() != 1:
				err(e, "PGD0100", "`give_ownership(player)` takes one player argument.")
				return ["", ""]
			return ["this.Add(Owner { player = %s })" % _as_player_id(expr(e.args[0])), "void"]
		"remove_ownership":
			if not e.args.is_empty():
				err(e, "PGD0100", "`remove_ownership()` takes no arguments.")
				return ["", ""]
			return ["this.Remove(Owner)", "void"]
		"set_multiplayer_authority":
			err(e, "PGD0100", "`set_multiplayer_authority` isn't used on a simulated node: write `give_ownership(player)` (or `remove_ownership()`).")
			return ["", ""]
		"get_multiplayer_authority":
			err(e, "PGD0100", "`get_multiplayer_authority()` isn't used on a simulated node: read `owner_id`.")
			return ["", ""]
	var is_body: bool = PurrLower.BASES.get(sp.base, "") != ""
	var is_flat: bool = sp.base in PurrLower.FLAT_BASES
	var bvar: String = pid if sp.kind in ["body", "character"] else (sys_body_param if sys_body_param != "" else "body")
	if is_body and not is_flat:
		if name == "apply_central_impulse" and e.args.size() == 1:
			var v := expr(e.args[0])
			if v[0] == "":
				return ["", ""]
			_mark_sys_body(bvar, sp.base, true)
			return ["%s.impulse += %s" % [bvar, v[0]], "void"]
	if is_flat:
		var rigid: bool = sp.base == "SimulatedRigidBody2D"
		var character: bool = sp.base == "SimulatedCharacterBody2D"
		var forces := {"apply_central_impulse": [1, 1, false, false], "apply_impulse": [1, 2, true, false],
			"apply_central_force": [1, 1, false, true], "apply_force": [1, 2, true, true],
			"apply_torque_impulse": [1, 1, false, false], "apply_torque": [1, 1, false, true]}
		if forces.has(name):
			if not rigid:
				err(e, "PGD0094", "`%s` is a RigidBody2D's: `%s` is %s." % [name, pid, sp.base])
				return ["", ""]
			var f: Array = forces[name]
			var n_args: int = e.args.size()
			if n_args < f[0] or n_args > f[1]:
				err(e, "PGD0094", "`%s` takes wrong number of arguments." % name)
				return ["", ""]
			var a := expr(e.args[0])
			if a[0] == "":
				return ["", ""]
			var torque := "torque" in name
			_mark_sys_body(bvar, sp.base, true)
			var amount: String = a[0]
			if f[3]:
				needs.time = true
				amount = "(%s) * time.dt" % amount
			if torque:
				return ["%s.turn += %s" % [bvar, amount], "void"]
			if n_args == 2:
				var at := expr(e.args[1])
				if at[0] == "":
					return ["", ""]
				var j := "(%s)" % amount
				return ["%s.impulse += %s; %s.turn += (%s).x * %s.y - (%s).y * %s.x" % [bvar, j, bvar, at[0], j, at[0], j], "void"]
			return ["%s.impulse += %s" % [bvar, amount], "void"]
		var states := {"is_on_floor": ["character.onFloor", "bool"], "is_on_wall": ["character.onWall", "bool"],
			"is_on_ceiling": ["character.onCeiling", "bool"], "is_on_floor_only": ["(character.onFloor && !character.onWall && !character.onCeiling)", "bool"],
			"is_on_wall_only": ["(character.onWall && !character.onFloor && !character.onCeiling)", "bool"],
			"is_on_ceiling_only": ["(character.onCeiling && !character.onFloor && !character.onWall)", "bool"],
			"get_floor_normal": ["character.floorNormal", "Vector2"], "get_wall_normal": ["character.wallNormal", "Vector2"]}
		if name == "move_and_slide" or states.has(name):
			if not character:
				err(e, "PGD0093", "`%s` is a CharacterBody2D's: `%s` is %s." % [name, pid, sp.base])
				return ["", ""]
			if states.has(name):
				needs.character = maxi(needs.character, 1)
				return states[name]
			_mark_sys_body(bvar, sp.base, true)
			needs.character = 2
			needs.time = true
			needs.physics = true
			lower.physics = true
			var mask_cls: String = sp.cls if sp.cls != "" else ""
			return ["Godot.Characters.MoveAndSlide(physics, %s, character, time.dt%s)" % [bvar, PurrLower.ray_mark(lower._class_masks.get(mask_cls, 1))], "bool"]
	if sp.kind == "comp" and not name.begins_with("_"):
		var chain: Array = lower._classes[sp.cls].get("chain", [sp.cls])
		for i in range(chain.size() - 1, -1, -1):
			var hcls: String = chain[i]
			if not lower._classes.has(hcls):
				continue
			var hci: Dictionary = lower._classes[hcls]
			var copy: Dictionary = hci.copies.get(name, {})
			if not copy.is_empty() and not hci.cmd_names.has(name) and not copy.get("rpc", false):
				return _sys_helper_call(e, pid, sp, copy, hcls)
			for f in hci.funcs:
				if f.name == name and (hci.cmd_names.has(name) or f.get("rpc", false)):
					err(e, "PGD0072", "`%s` is a command: this machine's code sends it with `Simulated.send_command(node.%s, [...])`; simulated code calls a helper." % [name, name])
					return ["", ""]
				if f.name == name and f.read and not hci.bound_sim.has(name) and not hci.bound_local.has(name):
					return _sys_helper_call(e, pid, sp, f, hcls)
	return []


func _sys_helper_call(e: Dictionary, pid: String, sp: Dictionary, f: Dictionary, hcls: String) -> Array:
	var texts := []
	for a in e.args:
		texts.append(expr(a)[0])
	var key: String = "%s.%s" % [hcls, f.name]
	var n: Needs = lower._needs.get(key, Needs.new())
	var hci: Dictionary = lower._classes[hcls]
	if n.comp > 0:
		if hcls == sp.cls:
			sp.mode = maxi(sp.mode, n.comp)
			texts.append(pid)
		else:
			var found_p := ""
			for other_id in sys_params:
				if sys_params[other_id].kind == "comp" and sys_params[other_id].cls == hcls:
					sys_params[other_id].mode = maxi(sys_params[other_id].mode, n.comp)
					found_p = other_id
					break
			if found_p != "":
				texts.append(found_p)
			else:
				needs.parents[hcls] = maxi(needs.parents.get(hcls, 0), n.comp)
				texts.append(PurrLower._comp_name(hcls))
	for p in n.parents:
		var found_p := ""
		for other_id in sys_params:
			if sys_params[other_id].kind == "comp" and sys_params[other_id].cls == p:
				sys_params[other_id].mode = maxi(sys_params[other_id].mode, n.parents[p])
				found_p = other_id
				break
		if found_p != "":
			texts.append(found_p)
		else:
			needs.parents[p] = maxi(needs.parents.get(p, 0), n.parents[p])
			texts.append(PurrLower._comp_name(p))
	for st in n.statics:
		needs.statics[st] = maxi(needs.statics.get(st, 0), n.statics[st])
		texts.append(PurrLower._comp_name(st) + "Statics")
	if n.xf > 0:
		var is_body: bool = PurrLower.BASES[hci.base] != ""
		if is_body:
			var bvar: String = sys_body_param if sys_body_param != "" else "body"
			_mark_sys_body(bvar, hci.base, n.xf == 2)
			texts.append(bvar)
		else:
			needs.xf = maxi(needs.xf, n.xf)
			texts.append("transform")
	if n.character > 0:
		needs.character = maxi(needs.character, n.character)
		texts.append("character")
	if n.time:
		needs.time = true
		texts.append("time")
	if n.match_time > 0:
		needs.match_time = maxi(needs.match_time, n.match_time)
		texts.append("matchTime")
	if n.devices:
		needs.devices = true
		texts.append("devices")
	if n.world > 0:
		needs.world = maxi(needs.world, n.world)
		texts.append("world")
	if n.physics:
		needs.physics = true
		texts.append("physics")
	if n.view_time:
		needs.view_time = true
		texts.append("viewTime")
	if n.layers > 0:
		needs.layers = maxi(needs.layers, n.layers)
		texts.append("layers")
	if n.layers == 2:
		texts.append("filter")
	for q in n.queries:
		needs.queries[q] = needs.queries.get(q, false) or n.queries[q]
		texts.append("every" + q)
	if n.me:
		texts.append("this")
	var ret := lower._ctx_type(f.ret, hcls) if f.ret != "" and f.ret != "void" else "void"
	return ["%s_%s(%s)" % [hcls, f.name, ", ".join(texts)], ret]


# ---------------------------------------------------------------------------
# Geometry, PurrMeshCollider, Chunks, BehaviorTree

func _geometry_mesh_method(e: Dictionary, recv: String, name: String, args: Array, texts: PackedStringArray) -> Array:
	lower.uses_geometry = true
	match name:
		"clear":
			return ["%s.Clear()" % recv, "void"]
		"add_box":
			return ["%s.AddBox(%s)" % [recv, ", ".join(texts)], "void"] if args.size() == 2 else _bad_arity(e, "Geometry.Mesh.add_box", 2)
		"add_grid":
			if args.size() == 3:
				return ["%s.AddGrid(%s, %s, %s, default)" % [recv, texts[0], texts[1], texts[2]], "void"]
			if args.size() == 4:
				return ["%s.AddGrid(%s)" % [recv, ", ".join(texts)], "void"]
			return _bad_arity(e, "Geometry.Mesh.add_grid", 3)
		"add_sphere":
			return ["%s.AddSphere(%s)" % [recv, ", ".join(texts)], "void"] if args.size() == 4 else _bad_arity(e, "Geometry.Mesh.add_sphere", 4)
		"add_cylinder":
			return ["%s.AddCylinder(%s)" % [recv, ", ".join(texts)], "void"] if args.size() == 4 else _bad_arity(e, "Geometry.Mesh.add_cylinder", 4)
		"append":
			return ["%s.Append(%s)" % [recv, texts[0]], "void"] if args.size() == 1 else _bad_arity(e, "Geometry.MeshData.append", 1)
		"weld":
			var tol := texts[0] if args.size() == 1 else "0.0"
			return ["%s.Weld(%s)" % [recv, tol], "void"] if args.size() <= 1 else _bad_arity(e, "Geometry.MeshData.weld", 1)
		"recalculate_normals":
			return ["%s.RecalculateNormals()" % recv, "void"]
		"recalculate_tangents":
			return ["%s.RecalculateTangents()" % recv, "void"]
		"transform":
			return ["%s.Transform(%s)" % [recv, ", ".join(texts)], "void"] if args.size() == 3 else _bad_arity(e, "Geometry.MeshData.transform", 3)
		"flip_winding":
			return ["%s.FlipWinding()" % recv, "void"]
		"triangle_count":
			return ["%s.TriangleCount()" % recv, "int"]
		"get_bounds":
			return ["%s.GetBounds()" % recv, "Geometry.Bounds"]
		"valid":
			return ["%s.Valid()" % recv, "bool"]
	err(e, "PGD0022", "`Geometry.MeshData.%s(...)` isn't a method of Geometry.MeshData." % name)
	return ["", ""]


func _geometry_bounds_method(e: Dictionary, recv: String, name: String, args: Array) -> Array:
	lower.uses_geometry = true
	if name == "center" and args.is_empty():
		return ["%s.Center()" % recv, "Vector3"]
	if name == "extents" and args.is_empty():
		return ["%s.Extents()" % recv, "Vector3"]
	err(e, "PGD0022", "`Geometry.Bounds.%s(...)` isn't a method of Geometry.Bounds (use `center()` or `extents()`)." % name)
	return ["", ""]


func _nav_mesh_method(e: Dictionary, recv: String, name: String, args: Array) -> Array:
	lower.uses_navigation = true
	match name:
		"triangle_count":
			if args.size() != 0:
				return _bad_arity(e, "Navigation.NavMesh.triangle_count", 0)
			return ["%s.TriangleCount()" % recv, "int"]
		"build":
			if args.size() != 0:
				return _bad_arity(e, "Navigation.NavMesh.build", 0)
			return ["%s.Build()" % recv, "bool"]
		"nearest":
			if args.size() < 1 or args.size() > 2:
				err(e, "PGD0022", "`Navigation.NavMesh.nearest(point[, mask])` takes 1 or 2 arguments.")
				return ["", ""]
			var mask: String = args[1][0] if args.size() == 2 else "-1"
			lower._extra_helpers["NavNearest_struct"] = "    struct NavNearest { bool found; int triangle; float3 point; }"
			lower._extra_helpers["NavNearest_fn"] = "    NavNearest NavNearestPoint(Navigation.NavMesh nav, float3 p, int mask)\n    {\n        int tri = nav.Nearest(p, mask, out var pt);\n        return NavNearest { found = tri >= 0, triangle = tri, point = pt };\n    }"
			return ["Godot.NavNearestPoint(%s, %s, %s)" % [recv, args[0][0], mask], "Navigation.NearestPoint"]
		"find_path":
			if args.size() < 3 or args.size() > 4:
				err(e, "PGD0022", "`Navigation.NavMesh.find_path(from, to, corners[, mask])` takes 3 or 4 arguments.")
				return ["", ""]
			# Mark corners argument as mutated so component/class fields gain `mut`
			var corners := expr(e.args[2], true)
			if corners[0] == "":
				return ["", ""]
			var mask: String = args[3][0] if args.size() == 4 else "-1"
			return ["%s.FindPath(%s, %s, %s, %s)" % [recv, args[0][0], args[1][0], mask, corners[0]], "Navigation.PathStatus"]
		"raycast":
			if args.size() < 2 or args.size() > 3:
				err(e, "PGD0022", "`Navigation.NavMesh.raycast(from, to[, mask])` takes 2 or 3 arguments.")
				return ["", ""]
			var mask: String = args[2][0] if args.size() == 3 else "-1"
			lower._extra_helpers["NavHit_struct"] = "    struct NavHit { bool hit; float3 point; }"
			lower._extra_helpers["NavHit_fn"] = "    NavHit NavRaycast(Navigation.NavMesh nav, float3 from, float3 to, int mask)\n    {\n        bool blocked = nav.Raycast(from, to, mask, out var pt);\n        return NavHit { hit = blocked, point = pt };\n    }"
			return ["Godot.NavRaycast(%s, %s, %s, %s)" % [recv, args[0][0], args[1][0], mask], "Navigation.Hit"]
	err(e, "PGD0022", "`Navigation.NavMesh.%s(...)` isn't a method of Navigation.NavMesh (use `triangle_count`, `build`, `nearest`, `find_path`, or `raycast`)." % name)
	return ["", ""]


func _mesh_collider_call(e: Dictionary, name: String) -> Array:
	lower.physics = true
	var args := []
	for a in e.args:
		args.append(expr(a))
	match name:
		"set_mesh":
			if args.size() != 2:
				return _bad_arity(e, "PurrMeshCollider.set_mesh", 2)
			lower.uses_geometry = true
			return ["%s.Add(Box3D.MeshCollider { vertices = %s.vertices, indices = %s.indices })" % [args[0][0], args[1][0], args[1][0]], "void"]
		"set_triangles":
			if args.size() != 3:
				return _bad_arity(e, "PurrMeshCollider.set_triangles", 3)
			return ["%s.Add(Box3D.MeshCollider { vertices = %s, indices = %s })" % [args[0][0], args[1][0], args[2][0]], "void"]
		"clear":
			if args.size() != 1:
				return _bad_arity(e, "PurrMeshCollider.clear", 1)
			return ["%s.Remove(Box3D.MeshCollider)" % args[0][0], "void"]
	err(e, "PGD0022", "`PurrMeshCollider.%s(...)` isn't a method of PurrMeshCollider (use `set_mesh`, `set_triangles`, or `clear`)." % name)
	return ["", ""]


func _chunks_call(e: Dictionary, name: String) -> Array:
	lower.uses_chunks = true
	var args := []
	for a in e.args:
		args.append(expr(a))
	match name:
		"chunk_at":
			if args.size() != 2:
				return _bad_arity(e, "Chunks.chunk_at", 2)
			return ["Chunks.ChunkAt(%s, %s)" % [args[0][0], args[1][0]], "Vector3i"]
		"set_viewer":
			if args.size() < 2 or args.size() > 4:
				err(e, "PGD0022", "`Chunks.set_viewer(target, player[, radius[, dimension]])` takes 2 to 4 arguments.")
				return ["", ""]
			var parts := PackedStringArray(["player = " + _as_player_id(args[1])])
			if args.size() >= 3:
				parts.append("radius = " + args[2][0])
			if args.size() >= 4:
				parts.append("dimension = " + args[3][0])
			return ["%s.Add(Chunks.Viewer { %s })" % [args[0][0], ", ".join(parts)], "void"]
		"remove_viewer":
			if args.size() != 1:
				return _bad_arity(e, "Chunks.remove_viewer", 1)
			return ["%s.Remove(Chunks.Viewer)" % args[0][0], "void"]
		"attach":
			if args.size() != 2:
				return _bad_arity(e, "Chunks.attach", 2)
			return ["%s.Add(Visibility { group = %s.group })" % [args[0][0], args[1][0]], "void"]
	err(e, "PGD0022", "`Chunks.%s(...)` isn't a method of Chunks (use `chunk_at`, `set_viewer`, `remove_viewer`, or `attach`)." % name)
	return ["", ""]


func _audience_static_call(e: Dictionary, name: String) -> Array:
	var args := []
	for a in e.args:
		args.append(expr(a))
	match name:
		"only":
			if args.size() != 1:
				return _bad_arity(e, "Audience.only", 1)
			return ["Audience.Only(%s)" % _as_player_id(args[0]), "Audience"]
		"from":
			if args.size() != 1:
				return _bad_arity(e, "Audience.from", 1)
			if args[0][1] == "Array[int]":
				lower._extra_helpers["AudienceFromInts"] = "    Audience AudienceFromInts(List<int> ids)\n    {\n        mut Audience a = Audience.None;\n        for (var i = 0; i < ids.count; i++)\n            if (ids[i] > 0) a.Add(PlayerID(ids[i] - 1));\n        return a;\n    }"
				return ["Godot.AudienceFromInts(%s)" % args[0][0], "Audience"]
			return ["Audience.From(%s)" % args[0][0], "Audience"]
	err(e, "PGD0022", "`Audience.%s(...)` isn't a static method of Audience (use `Audience.only(player)` or `Audience.from(players)`)." % name)
	return ["", ""]


func _audience_method(e: Dictionary, recv: String, name: String, args: Array) -> Array:
	match name:
		"add":
			if args.size() != 1:
				return _bad_arity(e, "Audience.add", 1)
			return ["%s.Add(%s)" % [recv, _as_player_id(args[0])], "void"]
		"remove":
			if args.size() != 1:
				return _bad_arity(e, "Audience.remove", 1)
			return ["%s.Remove(%s)" % [recv, _as_player_id(args[0])], "void"]
		"contains":
			if args.size() != 1:
				return _bad_arity(e, "Audience.contains", 1)
			return ["%s.Contains(%s)" % [recv, _as_player_id(args[0])], "bool"]
	err(e, "PGD0022", "`Audience.%s(...)` isn't a method of Audience (use `add`, `remove`, or `contains`)." % name)
	return ["", ""]


func _visibility_call(e: Dictionary, name: String) -> Array:
	lower.uses_visibility = true
	match name:
		"create_group":
			if e.args.size() != 1:
				return _bad_arity(e, "Visibility.create_group", 1)
			var a := expr(e.args[0])
			if a[0] == "":
				return ["", ""]
			return ["Visibility.CreateGroup(%s)" % a[0], "VisibilityGroup"]
		"update_group", "set_group_audience":
			if e.args.size() != 2:
				return _bad_arity(e, "Visibility.update_group", 2)
			var g := expr(e.args[0])
			var a := expr(e.args[1])
			if g[0] == "" or a[0] == "":
				return ["", ""]
			return ["Visibility.Set(%s, %s)" % [g[0], a[0]], "void"]
		"destroy_group":
			if e.args.size() != 1:
				return _bad_arity(e, "Visibility.destroy_group", 1)
			var g := expr(e.args[0])
			if g[0] == "":
				return ["", ""]
			return ["Visibility.DestroyGroup(%s)" % g[0], "void"]
		"set_group":
			if e.args.size() != 2:
				return _bad_arity(e, "Visibility.set_group", 2)
			var target_e := expr(e.args[0])
			var g := expr(e.args[1])
			if target_e[0] == "" or g[0] == "":
				return ["", ""]
			needs.world = 2
			lower._extra_helpers["VisSetGroup"] = "    void VisSetGroup(mut World world, Entity e, VisibilityGroup g)\n    {\n        if (world.Has<Visibility>(e))\n        {\n            world.Edit<Visibility>(e, v) { v.group = g; }\n        }\n        else\n        {\n            e.Add(Visibility { group = g });\n        }\n    }"
			return ["Godot.VisSetGroup(world, %s, %s)" % [target_e[0], g[0]], "void"]
		"set_component":
			if e.args.size() != 3:
				return _bad_arity(e, "Visibility.set_component", 3)
			var target_e := expr(e.args[0])
			if e.args[1].k != "name" or not lower._classes.has(e.args[1].id):
				err(e.args[1], "PGD0022", "`Visibility.set_component`'s second argument must be a simulated class name (for example `Visibility.set_component(self, SecretVault, Audience.only(owner_id))`).")
				return ["", ""]
			var cls: String = e.args[1].id
			var val := expr(e.args[2])
			if target_e[0] == "" or val[0] == "":
				return ["", ""]
			if val[1] != "Audience" and val[1] != "VisibilityGroup":
				err(e.args[2], "PGD0022", "`Visibility.set_component`'s third argument must be an `Audience` or `VisibilityGroup`, not `%s`." % val[1])
				return ["", ""]
			needs.world = 2
			var suffix := "Aud" if val[1] == "Audience" else "Grp"
			var hname := "VisSetComp_%s_%s" % [cls, suffix]
			lower._extra_helpers[hname] = "    void %s(mut World world, Entity e, %s val)\n    {\n        if (world.Has<Visibility>(e))\n        {\n            world.Edit<Visibility>(e, v) { v.Set<%s>(val); }\n        }\n        else\n        {\n            mut Visibility v = default;\n            v.Set<%s>(val);\n            e.Add(v);\n        }\n    }" % [hname, val[1], cls, cls]
			return ["Godot.%s(world, %s, %s)" % [hname, target_e[0], val[0]], "void"]
		"reset_component":
			if e.args.size() != 2:
				return _bad_arity(e, "Visibility.reset_component", 2)
			var target_e := expr(e.args[0])
			if e.args[1].k != "name" or not lower._classes.has(e.args[1].id):
				err(e.args[1], "PGD0022", "`Visibility.reset_component`'s second argument must be a simulated class name (for example `Visibility.reset_component(self, SecretVault)`).")
				return ["", ""]
			var cls: String = e.args[1].id
			if target_e[0] == "":
				return ["", ""]
			needs.world = 2
			var hname := "VisResetComp_%s" % cls
			lower._extra_helpers[hname] = "    void %s(mut World world, Entity e)\n    {\n        if (world.Has<Visibility>(e))\n        {\n            world.Edit<Visibility>(e, v) { v.Reset<%s>(); }\n        }\n    }" % [hname, cls]
			return ["Godot.%s(world, %s)" % [hname, target_e[0]], "void"]
	err(e, "PGD0022", "`Visibility.%s(...)` isn't a method of Visibility (use `create_group`, `update_group`, `destroy_group`, `set_group`, `set_component`, or `reset_component`)." % name)
	return ["", ""]


func _behavior_tree_call(e: Dictionary, bt_key: String, name: String) -> Array:
	if not lower._behavior_trees.has(bt_key):
		err(e, "PGD0101", "`%s` isn't a declared BehaviorTree." % bt_key)
		return ["", ""]
	var bti: Dictionary = lower._behavior_trees[bt_key]
	lower.uses_behaviortrees = true
	bti.used = true
	if name == "reset":
		needs.behavior_agent = 2
		return ["purrAgent.Reset()", "void"]
	if name == "run":
		needs.behavior_agent = 2
		needs.time = true
		needs.behavior_trees[bt_key] = true
		var u: PurrLowerCtx.Needs = lower._bt_leaf_union(bti)
		needs.merge(u)
		var u_no_time := PurrLowerCtx.Needs.new()
		u_no_time.merge(u)
		u_no_time.time = false
		var call_args := ["purrAgent", bti.param, "time"]
		call_args.append_array(lower._args(lower._classes[bti.cls], u_no_time, me()))
		return ["%s(%s)" % [bti.run, ", ".join(call_args)], "BehaviorStatus"]
	err(e, "PGD0101", "`BehaviorTree.%s(...)` isn't a method (use `run(self)` or `reset(self)`)." % name)
	return ["", ""]


# ---------------------------------------------------------------------------
# PurrAnimator (packages/animator)

static func _anim_hash_text(h: int) -> String:
	return "(-2147483647 - 1)" if h == -2147483648 else str(h)


func _mark_animator(sys_pid: String, write: bool) -> void:
	lower.uses_animator = true
	var mode := 2 if write else 1
	if sys_pid != "" and sys_params.has(sys_pid):
		sys_params[sys_pid].mode = maxi(sys_params[sys_pid].mode, mode)
	else:
		needs.animator = maxi(needs.animator, mode)


func _anim_param_expr(a: String, arg_node: Dictionary) -> String:
	if arg_node.k == "str":
		return "Animator.ParameterOfHash(%s.controller, %s)" % [a, _anim_hash_text(PurrLower.animator_hash(arg_node.text))]
	var v := expr(arg_node)
	if v[0] == "":
		return ""
	if v[1] == "int":
		return "Animator.ParameterOfHash(%s.controller, %s)" % [a, v[0]]
	return "Animator.ParameterIndex(%s.controller, %s)" % [a, v[0]]


func _anim_state_expr(a: String, arg_node: Dictionary, layer_code: String) -> String:
	if arg_node.k == "str":
		return "Animator.StateOfHash(%s.controller, %s, %s)" % [a, _anim_hash_text(PurrLower.animator_hash(arg_node.text)), layer_code]
	var v := expr(arg_node)
	if v[0] == "":
		return ""
	if v[1] == "int":
		return "Animator.StateOfHash(%s.controller, %s, %s)" % [a, v[0], layer_code]
	return "Animator.StateIndex(%s.controller, %s, %s)" % [a, v[0], layer_code]


func _animator_attr(e: Dictionary, a: String, name: String, target: bool) -> Array:
	var sys_pid := a if sys_params.has(a) and sys_params[a].kind == "animator" else ""
	match name:
		"speed":
			_mark_animator(sys_pid, target)
			return ["%s.speed" % a, "float"]
		"apply_root_motion":
			_mark_animator(sys_pid, target)
			return ["%s.applyRootMotion" % a, "bool"]
		"layer_count":
			if target:
				err(e, "PGD0022", "`PurrAnimator.layer_count` is read-only.")
				return ["", ""]
			_mark_animator(sys_pid, false)
			return ["%s.controller.layers.count" % a, "int"]
		"parameter_count":
			if target:
				err(e, "PGD0022", "`PurrAnimator.parameter_count` is read-only.")
				return ["", ""]
			_mark_animator(sys_pid, false)
			return ["%s.controller.parameters.count" % a, "int"]
		"is_initialized":
			if target:
				err(e, "PGD0022", "`PurrAnimator.is_initialized` is read-only.")
				return ["", ""]
			_mark_animator(sys_pid, false)
			return ["true", "bool"]
	err(e, "PGD0022", "`PurrAnimator.%s` isn't a simulated property of PurrAnimator." % name)
	return ["", ""]


func _animator_state_attr(e: Dictionary, s: String, name: String, target: bool) -> Array:
	if target:
		err(e, "PGD0022", "`PurrAnimatorStateInfo.%s` is read-only." % name)
		return ["", ""]
	lower.uses_animator = true
	var fmap := {
		"full_path_hash": ["fullPathHash", "int"],
		"short_name_hash": ["shortNameHash", "int"],
		"normalized_time": ["normalizedTime", "float"],
		"length": ["length", "float"],
		"speed": ["speed", "float"],
		"speed_multiplier": ["speedMultiplier", "float"],
		"tag_hash": ["tagHash", "int"],
		"loop": ["loop", "bool"],
	}
	if fmap.has(name):
		return ["%s.%s" % [s, fmap[name][0]], fmap[name][1]]
	err(e, "PGD0022", "`PurrAnimatorStateInfo` has no property `%s`." % name)
	return ["", ""]


func _animator_transition_attr(e: Dictionary, tr: String, name: String, target: bool) -> Array:
	if target:
		err(e, "PGD0022", "`PurrAnimatorTransitionInfo.%s` is read-only." % name)
		return ["", ""]
	lower.uses_animator = true
	match name:
		"user_name_hash": return ["%s.nameHash" % tr, "int"]
		"normalized_time": return ["%s.normalizedTime" % tr, "float"]
		"any_state": return ["%s.anyState" % tr, "bool"]
	err(e, "PGD0022", "`PurrAnimatorTransitionInfo` has no property `%s`." % name)
	return ["", ""]


func _animator_state_method(e: Dictionary, s: String, name: String) -> Array:
	lower.uses_animator = true
	if name in ["is_name", "is_tag"]:
		if e.args.size() != 1 or e.args[0].k != "str":
			err(e, "PGD0022", "`%s` takes a constant string literal (`state.%s(\"Jab\")`)." % [name, name])
			return ["", ""]
		var h := _anim_hash_text(PurrLower.animator_hash(e.args[0].text))
		if name == "is_name":
			return ["(%s.shortNameHash == %s || %s.fullPathHash == %s)" % [s, h, s, h], "bool"]
		return ["(%s.tagHash == %s)" % [s, h], "bool"]
	err(e, "PGD0022", "`PurrAnimatorStateInfo.%s(...)` isn't a method (use `is_name` or `is_tag`)." % name)
	return ["", ""]


func _animator_transition_method(e: Dictionary, tr: String, name: String) -> Array:
	lower.uses_animator = true
	if name == "is_user_name":
		if e.args.size() != 1 or e.args[0].k != "str":
			err(e, "PGD0022", "`is_user_name` takes a constant string literal (`tr.is_user_name(\"Dodge\")`).")
			return ["", ""]
		return ["(%s.nameHash == %s)" % [tr, _anim_hash_text(PurrLower.animator_hash(e.args[0].text))], "bool"]
	err(e, "PGD0022", "`PurrAnimatorTransitionInfo.%s(...)` isn't a method (use `is_user_name`)." % name)
	return ["", ""]


func _animator_method(e: Dictionary, a: String, name: String, sys_pid: String) -> Array:
	var n: int = e.args.size()
	match name:
		"set_trigger":
			if n != 1: return _bad_arity(e, "PurrAnimator.set_trigger", 1)
			_mark_animator(sys_pid, true)
			if e.args[0].get("k", "") == "str":
				lower._animator_triggers[str(e.args[0].text)] = true
			var p := _anim_param_expr(a, e.args[0])
			return ["Animator.SetValue(%s, %s, 1.0)" % [a, p], "void"] if p != "" else ["", ""]
		"reset_trigger":
			if n != 1: return _bad_arity(e, "PurrAnimator.reset_trigger", 1)
			_mark_animator(sys_pid, true)
			var p := _anim_param_expr(a, e.args[0])
			return ["Animator.SetValue(%s, %s, 0.0)" % [a, p], "void"] if p != "" else ["", ""]
		"set_float":
			if n != 2 and n != 4:
				err(e, "PGD0022", "`PurrAnimator.set_float` takes `(param, value)` or `(param, value, damp_time, delta_time)`.")
				return ["", ""]
			_mark_animator(sys_pid, true)
			var p := _anim_param_expr(a, e.args[0])
			var v := expr(e.args[1])
			if p == "" or v[0] == "": return ["", ""]
			if n == 4:
				var damp := expr(e.args[2])
				var dt := expr(e.args[3])
				if damp[0] == "" or dt[0] == "": return ["", ""]
				return ["Animator.SetValue(%s, %s, %s, %s, %s)" % [a, p, v[0], damp[0], dt[0]], "void"]
			return ["Animator.SetValue(%s, %s, %s)" % [a, p, v[0]], "void"]
		"set_bool":
			if n != 2: return _bad_arity(e, "PurrAnimator.set_bool", 2)
			_mark_animator(sys_pid, true)
			var p := _anim_param_expr(a, e.args[0])
			var v := expr(e.args[1])
			return ["Animator.SetValue(%s, %s, (%s) ? 1.0 : 0.0)" % [a, p, v[0]], "void"] if p != "" and v[0] != "" else ["", ""]
		"set_integer":
			if n != 2: return _bad_arity(e, "PurrAnimator.set_integer", 2)
			_mark_animator(sys_pid, true)
			var p := _anim_param_expr(a, e.args[0])
			var v := expr(e.args[1])
			return ["Animator.SetValue(%s, %s, float(%s))" % [a, p, v[0]], "void"] if p != "" and v[0] != "" else ["", ""]
		"get_float":
			if n != 1: return _bad_arity(e, "PurrAnimator.get_float", 1)
			_mark_animator(sys_pid, false)
			var p := _anim_param_expr(a, e.args[0])
			return ["Animator.Value(%s, %s)" % [a, p], "float"] if p != "" else ["", ""]
		"get_bool":
			if n != 1: return _bad_arity(e, "PurrAnimator.get_bool", 1)
			_mark_animator(sys_pid, false)
			var p := _anim_param_expr(a, e.args[0])
			return ["(Animator.Value(%s, %s) != 0.0)" % [a, p], "bool"] if p != "" else ["", ""]
		"get_integer":
			if n != 1: return _bad_arity(e, "PurrAnimator.get_integer", 1)
			_mark_animator(sys_pid, false)
			var p := _anim_param_expr(a, e.args[0])
			return ["int(Animator.Value(%s, %s))" % [a, p], "int"] if p != "" else ["", ""]
		"get_current_state_info", "get_next_state_info":
			if n > 1: return _bad_arity(e, "PurrAnimator." + name, 1)
			_mark_animator(sys_pid, false)
			var layer: String = str(expr(e.args[0])[0]) if n == 1 else "0"
			return ["Animator.Info(%s, %s, %s)" % [a, layer, "true" if name == "get_next_state_info" else "false"], "PurrAnimatorStateInfo"]
		"get_transition_info":
			if n > 1: return _bad_arity(e, "PurrAnimator.get_transition_info", 1)
			_mark_animator(sys_pid, false)
			var layer: String = str(expr(e.args[0])[0]) if n == 1 else "0"
			return ["Animator.Transitioning(%s, %s)" % [a, layer], "PurrAnimatorTransitionInfo"]
		"is_in_transition":
			if n > 1: return _bad_arity(e, "PurrAnimator.is_in_transition", 1)
			_mark_animator(sys_pid, false)
			var layer: String = str(expr(e.args[0])[0]) if n == 1 else "0"
			return ["Animator.InTransition(%s, %s)" % [a, layer], "bool"]
		"get_layer_weight":
			if n != 1: return _bad_arity(e, "PurrAnimator.get_layer_weight", 1)
			_mark_animator(sys_pid, false)
			return ["Animator.LayerWeight(%s, %s)" % [a, expr(e.args[0])[0]], "float"]
		"set_layer_weight":
			if n != 2: return _bad_arity(e, "PurrAnimator.set_layer_weight", 2)
			_mark_animator(sys_pid, true)
			return ["Animator.SetLayerWeight(%s, %s, %s)" % [a, expr(e.args[0])[0], expr(e.args[1])[0]], "void"]
		"get_layer_index":
			if n != 1: return _bad_arity(e, "PurrAnimator.get_layer_index", 1)
			_mark_animator(sys_pid, false)
			return ["Animator.LayerIndex(%s.controller, %s)" % [a, expr(e.args[0])[0]], "int"]
		"has_state":
			if n != 2: return _bad_arity(e, "PurrAnimator.has_state", 2)
			_mark_animator(sys_pid, false)
			var layer: String = str(expr(e.args[0])[0])
			var st := _anim_state_expr(a, e.args[1], layer)
			return ["(%s >= 0)" % st, "bool"] if st != "" else ["", ""]
		"play":
			if n < 1 or n > 3:
				err(e, "PGD0022", "`PurrAnimator.play` takes `(state[, layer[, normalized_time]])`.")
				return ["", ""]
			_mark_animator(sys_pid, true)
			var layer: String = str(expr(e.args[1])[0]) if n >= 2 else "-1"
			var nt: String = str(expr(e.args[2])[0]) if n >= 3 else "(0.0 / 0.0)"
			var st := _anim_state_expr(a, e.args[0], layer)
			return ["Animator.Play(%s, %s, %s, %s)" % [a, st, layer, nt], "void"] if st != "" else ["", ""]
		"cross_fade", "cross_fade_in_fixed_time":
			if n < 2 or n > 4:
				err(e, "PGD0022", "`PurrAnimator.%s` takes `(state, duration[, layer[, normalized_offset]])`." % name)
				return ["", ""]
			_mark_animator(sys_pid, true)
			var dur: String = str(expr(e.args[1])[0])
			var layer: String = str(expr(e.args[2])[0]) if n >= 3 else "-1"
			var off: String = str(expr(e.args[3])[0]) if n >= 4 else "(0.0 / 0.0)"
			var st := _anim_state_expr(a, e.args[0], layer)
			var fixed := "true" if name == "cross_fade_in_fixed_time" else "false"
			return ["Animator.CrossFade(%s, %s, %s, %s, %s, %s)" % [a, st, dur, fixed, layer, off], "void"] if st != "" else ["", ""]
		"rebind":
			if n != 0: return _bad_arity(e, "PurrAnimator.rebind", 0)
			_mark_animator(sys_pid, true)
			return ["Animator.Rebind(%s)" % a, "void"]
	err(e, "PGD0022", "`PurrAnimator.%s(...)` isn't a simulated method of PurrAnimator." % name)
	return ["", ""]
