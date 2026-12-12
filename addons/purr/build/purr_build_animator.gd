## Bakes Godot `AnimationTree` (`AnimationNodeStateMachine`) + `AnimationPlayer` resources on a simulated
## node into `packages/animator` Purr data rows (`data Animator.Clip`, `data Animator.Controller`, and
## clip-event dispatch). Shared by both the GDScript (`PurrBuild`/`PurrLower`) and Godot C# (`PurrBuildCSharp`)
## frontends.
@tool
class_name PurrBuildAnimator
extends RefCounted


## Inspects `node` for a `PurrAnimator` child and/or an `AnimationTree` with an `AnimationNodeStateMachine`.
## Returns a controller description Dictionary, or `{}` when no state machine is attached.
static func describe(node: Node, node_key := "") -> Dictionary:
	if node == null:
		return {}
	var purr_anim := _find_purr_animator(node)
	var tree := _find_animation_tree(node, purr_anim)
	if tree == null or tree.tree_root == null:
		return {}
	var sm := _find_state_machine(tree.tree_root)
	if sm == null:
		return {}
	var player := _find_animation_player(node, tree)

	var apply_root_motion := false
	var speed := 1.0
	var explicit_triggers := {}
	var blend_params := {}
	if purr_anim != null:
		apply_root_motion = bool(_read_prop(purr_anim, "apply_root_motion", "ApplyRootMotion", _read_prop(purr_anim, "applyRootMotion", "", false)))
		speed = float(_read_prop(purr_anim, "speed", "Speed", 1.0))
		var trig_val = _read_prop(purr_anim, "triggers", "Triggers", [])
		if trig_val is PackedStringArray or trig_val is Array:
			for t in trig_val:
				var ts := str(t).strip_edges()
				if ts != "":
					explicit_triggers[ts] = true
		var bp_val = _read_prop(purr_anim, "blend_parameters", "BlendParameters", {})
		if bp_val is Dictionary:
			blend_params = bp_val
		elif bp_val is PackedStringArray or bp_val is Array:
			for entry in bp_val:
				var s := str(entry).strip_edges()
				var eq := s.find("=")
				if eq > 0:
					var state_key := s.substr(0, eq).strip_edges()
					var param_val := s.substr(eq + 1).strip_edges()
					if state_key != "" and param_val != "":
						if param_val.contains(","):
							var parts := param_val.split(",", false)
							var pair := []
							for p in parts:
								var ps := p.strip_edges()
								if ps != "":
									pair.append(ps)
							if pair.size() == 1:
								blend_params[state_key] = pair[0]
							elif pair.size() >= 2:
								blend_params[state_key] = pair
						else:
							blend_params[state_key] = param_val

	var raw_id := node_key if node_key != "" else str(node.name)
	var res_path := ""
	if tree.tree_root.resource_path != "":
		res_path = tree.tree_root.resource_path
		raw_id = res_path.get_file().get_basename()
	var ctrl_id := _sanitize_ident(raw_id) + "_" + str(_hash31(raw_id + "|" + str(node.name)))

	var state_names := _collect_state_names(sm)
	if state_names.is_empty():
		return {}

	var skel := _find_skeleton(node)
	var skel_info := _extract_skeleton(skel)
	var bones: Array = skel_info.bones
	var bone_name_to_idx: Dictionary = skel_info.by_name

	var params := []         # [{name, kind, value}]
	var param_index := {}    # name -> int
	var clips := []          # [{purr_name, name, length, loop, rate, frames, tracks, track_of, sample_bytes, events}]
	var motions := []        # [{kind, clip_idx, param_x, param_y, first_child, children}]
	var children := []       # [{motion, pos_x, pos_y, time_scale}]
	var states := []         # [{name, path, tag, machine, motion, speed, first_transition, transitions}]
	var state_index := {}    # state_name -> int
	var transitions := []    # [{destination, exit, first_cond, conds, has_exit_time, exit_time, duration, can_to_self, hash}]
	var conditions := []     # [{mode, parameter, threshold}]

	# 1. Build motions & clips for each real state
	var pending_states := []
	for sname in state_names:
		var anim_node := sm.get_node(sname)
		if anim_node == null:
			continue
		var motion_idx := _bake_motion(
			anim_node, sname, ctrl_id, player, bones, bone_name_to_idx, blend_params,
			params, param_index, clips, motions, children, explicit_triggers
		)
		var sidx := pending_states.size()
		state_index[sname] = sidx
		pending_states.append({
			"index": sidx,
			"name": sname,
			"path": "Base." + sname,
			"tag": "",
			"machine": 0,
			"motion": motion_idx,
			"speed": 1.0,
		})

	if pending_states.is_empty():
		return {}

	var default_state := 0
	var by_from := {}        # state_idx -> Array[Dictionary]
	var any_transitions := []

	# 2. Walk transitions in the state machine
	var tcount := sm.get_transition_count()
	for i in tcount:
		var from_name := str(sm.get_transition_from(i))
		var to_name := str(sm.get_transition_to(i))
		var tr := sm.get_transition(i)
		if tr == null:
			continue
		if from_name == "Start":
			if state_index.has(to_name):
				default_state = int(state_index[to_name])
			continue

		var is_any := (from_name == "Any" or from_name == "AnyState")
		if not is_any and not state_index.has(from_name):
			continue

		var dest := -1
		var is_exit := false
		if state_index.has(to_name):
			dest = int(state_index[to_name])
		elif to_name == "End" or to_name == "Exit":
			is_exit = true
		else:
			continue

		var first_cond := conditions.size()
		var adv_cond := str(tr.advance_condition).strip_edges()
		if adv_cond != "":
			var pidx := _ensure_param(params, param_index, adv_cond, "Trigger" if explicit_triggers.has(adv_cond) else "Bool", 0.0)
			conditions.append({"mode": "If", "parameter": pidx, "threshold": 0.0})

		var adv_expr := str(tr.advance_expression).strip_edges()
		if adv_expr != "":
			_parse_advance_expression(adv_expr, params, param_index, explicit_triggers, conditions)

		var cond_count := conditions.size() - first_cond
		var has_exit_time := (tr.switch_mode == AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END)
		if tr.advance_mode == AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO and cond_count == 0:
			has_exit_time = true
		var exit_time := 1.0 if has_exit_time else 0.0
		var dur := float(tr.xfade_time) if float(tr.xfade_time) > 0.0 else 0.0

		var tdesc := {
			"destination": dest,
			"exit": is_exit,
			"first_cond": first_cond,
			"conds": cond_count,
			"has_exit_time": has_exit_time,
			"exit_time": exit_time,
			"duration": dur,
			"can_to_self": not is_any,
			"hash": 0,
		}
		if is_any:
			any_transitions.append(tdesc)
		else:
			var fidx := int(state_index[from_name])
			if not by_from.has(fidx):
				by_from[fidx] = []
			by_from[fidx].append(tdesc)

	# 3. Lay out state transitions contiguously per state, then Any State transitions
	for ps in pending_states:
		var list: Array = by_from.get(ps.index, [])
		var first_tr := transitions.size()
		transitions.append_array(list)
		states.append({
			"name": ps.name,
			"path": ps.path,
			"tag": ps.tag,
			"machine": ps.machine,
			"motion": ps.motion,
			"speed": ps.speed,
			"first_transition": first_tr,
			"transitions": list.size(),
		})

	var first_any := transitions.size()
	transitions.append_array(any_transitions)

	return {
		"id": ctrl_id,
		"purr_name": "K_" + ctrl_id,
		"apply_root_motion": apply_root_motion,
		"speed": speed,
		"default_state": default_state,
		"first_any": first_any,
		"anys": any_transitions.size(),
		"explicit_triggers": explicit_triggers,
		"bones": bones,
		"parameters": params,
		"clips": clips,
		"motions": motions,
		"children": children,
		"states": states,
		"transitions": transitions,
		"conditions": conditions,
	}


## Formats the `Animator.Animated { ... }` component expression for a node with an optional baked controller.
static func component_expr(desc: Dictionary) -> String:
	if desc.is_empty():
		return "Animator.Animated"
	var parts := PackedStringArray()
	parts.append("controller = Animator.Controller.%s" % str(desc.purr_name))
	if bool(desc.get("apply_root_motion", false)):
		parts.append("applyRootMotion = true")
	var spd := float(desc.get("speed", 1.0))
	if absf(spd - 1.0) > 0.00001:
		parts.append("speed = %s" % _fmt_float(spd))
	return "Animator.Animated { %s }" % ", ".join(parts)


## Writes sampled `PURRCLIP` binary clip files (`<source_dir>/clips/<clip>.clip`) for all baked controllers.
static func write_clips(controllers: Array, source_dir: String) -> void:
	var clips_dir := source_dir.path_join("clips")
	var made_dir := false
	var written := {}
	for ctrl in controllers:
		if ctrl.is_empty():
			continue
		for clip in ctrl.get("clips", []):
			var bytes: PackedByteArray = clip.get("sample_bytes", PackedByteArray())
			if bytes.is_empty():
				continue
			var cname := str(clip.purr_name)
			if written.has(cname):
				continue
			written[cname] = true
			if not made_dir:
				DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(clips_dir))
				made_dir = true
			var f := FileAccess.open(clips_dir.path_join(cname + ".clip"), FileAccess.WRITE)
			if f != null:
				f.store_buffer(bytes)
				f.close()


## Emits Purr `data Animator.Clip`, `data Animator.Controller`, and optional clip-event dispatch system
## for all unique baked controllers.
## `event_types`: Dictionary mapping event name -> Array of {name, type} fields (or empty dict).
## `script_triggers`: Dictionary of parameter names passed to `set_trigger(...)` / `SetTrigger(...)`.
static func emit_purr(controllers: Array, event_types := {}, script_triggers := {}) -> String:
	if controllers.is_empty():
		return ""
	var out := PackedStringArray()
	var seen := {}
	var dispatched := {}  # hash -> {name, fields}

	for ctrl in controllers:
		if ctrl.is_empty():
			continue
		var cid := str(ctrl.purr_name)
		if seen.has(cid):
			continue
		seen[cid] = true

		# Emit clips
		for clip in ctrl.clips:
			var ev_items := PackedStringArray()
			var fn_items := PackedStringArray()
			var str_items := PackedStringArray()
			for ev in clip.events:
				var fname := str(ev.function)
				var h := PurrAnimator.string_to_hash(fname)
				ev_items.append("Animator.ClipEvent { time = %s, kind = %s, floatParameter = %s, intParameter = %d }" % [
					_fmt_float(ev.time), _hash_text(h), _fmt_float(ev.float_param), int(ev.int_param)
				])
				fn_items.append(_quote(fname))
				str_items.append(_quote(str(ev.string_param)))
				if event_types.has(fname) and not dispatched.has(h):
					var et = event_types[fname]
					if et is Dictionary:
						dispatched[h] = {"name": str(et.get("purr_type", fname)), "fields": et.get("fields", [])}
					else:
						dispatched[h] = {"name": fname, "fields": et}
			var sample_bytes: PackedByteArray = clip.get("sample_bytes", PackedByteArray())
			var has_samples := not sample_bytes.is_empty()
			var sample_expr := "[]"
			if has_samples:
				var asset_name := "S_" + str(clip.purr_name)
				out.append("asset List<byte> %s = \"clips/%s.clip\";" % [asset_name, str(clip.purr_name)])
				sample_expr = asset_name
			var track_of_items := PackedStringArray()
			for ti in clip.get("track_of", []):
				track_of_items.append(str(int(ti)))
			out.append("data Animator.Clip %s" % clip.purr_name)
			out.append("{")
			out.append("    length = %s, loop = %s, rate = %s, frames = %d, tracks = %d," % [
				_fmt_float(clip.length), "true" if clip.loop else "false",
				_fmt_float(float(clip.get("rate", 60.0))), int(clip.get("frames", 0)), int(clip.get("tracks", 0))
			])
			out.append("    trackOf = [%s], samples = %s, rooted = false," % [", ".join(track_of_items), sample_expr])
			out.append("    events = [%s]," % ", ".join(ev_items))
			out.append("    eventFunctions = [%s]," % ", ".join(fn_items))
			out.append("    eventStrings = [%s]," % ", ".join(str_items))
			out.append("    hash = %s" % _hash_text(PurrAnimator.string_to_hash(str(clip.name))))
			out.append("}")
			out.append("")

		# Emit controller
		var param_items := PackedStringArray()
		var param_names := PackedStringArray()
		for p in ctrl.parameters:
			var pname := str(p.name)
			var kind := str(p.kind)
			if script_triggers.has(pname) and kind == "Bool":
				kind = "Trigger"
			param_items.append("Animator.Parameter { kind = Animator.ParameterKind.%s, value = %s, hash = %s }" % [
				kind, _fmt_float(p.value), _hash_text(PurrAnimator.string_to_hash(pname))
			])
			param_names.append(_quote(pname))

		var state_items := PackedStringArray()
		var state_names := PackedStringArray()
		var state_paths := PackedStringArray()
		var state_tags := PackedStringArray()
		for s in ctrl.states:
			var tag := str(s.tag)
			state_items.append(
				"Animator.State { machine = %d, motion = %d, speed = %s, speedParameter = -1, cycleOffset = 0.0, cycleOffsetParameter = -1, mirror = false, mirrorParameter = -1, timeParameter = -1, firstTransition = %d, transitions = %d, hash = %s, pathHash = %s, tagHash = %s }" % [
					int(s.machine), int(s.motion), _fmt_float(s.speed), int(s.first_transition), int(s.transitions),
					_hash_text(PurrAnimator.string_to_hash(str(s.name))),
					_hash_text(PurrAnimator.string_to_hash(str(s.path))),
					_hash_text(PurrAnimator.string_to_hash(tag)) if tag != "" else "0"
				]
			)
			state_names.append(_quote(str(s.name)))
			state_paths.append(_quote(str(s.path)))
			state_tags.append(_quote(tag))

		var tr_items := PackedStringArray()
		for t in ctrl.transitions:
			tr_items.append(
				"Animator.Transition { destination = %d, destinationMachine = -1, exit = %s, firstCondition = %d, conditions = %d, hasExitTime = %s, exitTime = %s, fixedDuration = true, duration = %s, offset = 0.0, interruption = Animator.Interruption.None, orderedInterruption = true, canTransitionToSelf = %s, hash = %s }" % [
					int(t.destination), "true" if t.exit else "false", int(t.first_cond), int(t.conds),
					"true" if t.has_exit_time else "false", _fmt_float(t.exit_time),
					_fmt_float(t.duration), "true" if t.can_to_self else "false", _hash_text(int(t.hash))
				]
			)

		var cond_items := PackedStringArray()
		for c in ctrl.conditions:
			cond_items.append("Animator.Condition { mode = Animator.ConditionMode.%s, parameter = %d, threshold = %s }" % [
				str(c.mode), int(c.parameter), _fmt_float(c.threshold)
			])

		var motion_items := PackedStringArray()
		for m in ctrl.motions:
			if str(m.kind) == "Clip":
				var cref := str(ctrl.clips[int(m.clip_idx)].purr_name)
				motion_items.append("Animator.MotionNode { kind = Animator.MotionKind.Clip, clip = Animator.Clip.%s, parameterX = -1, parameterY = -1, firstChild = 0, children = 0, normalized = false }" % cref)
			else:
				motion_items.append("Animator.MotionNode { kind = Animator.MotionKind.%s, parameterX = %d, parameterY = %d, firstChild = %d, children = %d, normalized = false }" % [
					str(m.kind), int(m.param_x), int(m.param_y), int(m.first_child), int(m.children)
				])

		var child_items := PackedStringArray()
		for ch in ctrl.children:
			child_items.append("Animator.Child { motion = %d, position = float2(%s, %s), timeScale = %s, cycleOffset = 0.0, directParameter = -1, mirror = false }" % [
				int(ch.motion), _fmt_float(ch.pos_x), _fmt_float(ch.pos_y), _fmt_float(ch.time_scale)
			])

		var bone_items := PackedStringArray()
		var bone_names := PackedStringArray()
		for b in ctrl.get("bones", []):
			var bp: Vector3 = b.pos
			var br: Quaternion = b.rot
			var bs: Vector3 = b.scale
			bone_items.append("Animator.Bone { parent = %d, position = float3(%s, %s, %s), rotation = quaternion(%s, %s, %s, %s), scale = float3(%s, %s, %s), mirror = -1, mirrorFix = quaternion.identity }" % [
				int(b.parent),
				_fmt_float(bp.x), _fmt_float(bp.y), _fmt_float(bp.z),
				_fmt_float(br.x), _fmt_float(br.y), _fmt_float(br.z), _fmt_float(br.w),
				_fmt_float(bs.x), _fmt_float(bs.y), _fmt_float(bs.z)
			])
			bone_names.append(_quote(str(b.name)))

		out.append("data Animator.Controller %s" % cid)
		out.append("{")
		out.append("    parameters = [%s]," % ", ".join(param_items))
		out.append("    parameterNames = [%s]," % ", ".join(param_names))
		out.append("    layers = [Animator.Layer { weight = 1.0, blending = Animator.LayerBlending.Override, machine = 0, firstAny = %d, anys = %d, firstMask = -1, synced = -1, syncedTiming = false, firstSyncedMotion = 0, hash = %s }]," % [
			int(ctrl.first_any), int(ctrl.anys), _hash_text(PurrAnimator.string_to_hash("Base"))
		])
		out.append("    layerNames = [\"Base\"],")
		out.append("    machines = [Animator.Machine { parent = -1, defaultState = %d, firstEntry = 0, entries = 0, firstOut = 0, outs = 0 }]," % int(ctrl.default_state))
		out.append("    states = [%s]," % ", ".join(state_items))
		out.append("    stateNames = [%s]," % ", ".join(state_names))
		out.append("    statePaths = [%s]," % ", ".join(state_paths))
		out.append("    stateTags = [%s]," % ", ".join(state_tags))
		out.append("    transitions = [%s]," % ", ".join(tr_items))
		out.append("    conditions = [%s]," % ", ".join(cond_items))
		out.append("    motions = [%s]," % ", ".join(motion_items))
		out.append("    children = [%s]," % ", ".join(child_items))
		out.append("    syncedMotions = [],")
		out.append("    bones = [%s]," % ", ".join(bone_items))
		out.append("    boneNames = [%s]," % ", ".join(bone_names))
		out.append("    masks = [], human = []")
		out.append("}")
		out.append("")

	if not dispatched.is_empty():
		out.append("[After(Animator.AnimatorStages.Step)]")
		out.append("system Godot_SendClipEvents(Animator.Animated a)")
		out.append("{")
		out.append("    foreach (var e in a.fired)")
		out.append("    {")
		out.append("        switch (e.kind)")
		out.append("        {")
		for h in dispatched:
			var info: Dictionary = dispatched[h]
			var inits := PackedStringArray()
			for f in info.fields:
				var ft := str(f.get("type", ""))
				var fn := str(f.get("name", ""))
				if ft == "float":
					inits.append("%s = e.floatParameter" % fn)
				elif ft == "int":
					inits.append("%s = e.intParameter" % fn)
				elif ft == "string":
					inits.append("%s = e.clip.eventStrings[e.index]" % fn)
			var ctor := "%s { %s }" % [info.name, ", ".join(inits)] if not inits.is_empty() else ("%s { }" % info.name)
			out.append("            case %s: this.Send(%s); break;" % [_hash_text(int(h)), ctor])
		out.append("        }")
		out.append("    }")
		out.append("}")
		out.append("")

	return "\n".join(out)


static func _bake_motion(
	anim_node: AnimationNode, sname: String, ctrl_id: String, player: AnimationPlayer,
	bones: Array, bone_name_to_idx: Dictionary,
	blend_params: Dictionary, params: Array, param_index: Dictionary,
	clips: Array, motions: Array, children: Array, _explicit_triggers: Dictionary
) -> int:
	if anim_node is AnimationNodeBlendSpace1D:
		var bs := anim_node as AnimationNodeBlendSpace1D
		var pcount := bs.get_blend_point_count()
		if pcount > 0:
			var bp = blend_params.get(sname, sname)
			var pname := str(bp[0]) if (bp is Array and not bp.is_empty()) else str(bp).split(",")[0].strip_edges()
			if pname == "":
				pname = sname
			var px := _ensure_param(params, param_index, pname, "Float", 0.0)
			var pts := []
			for i in pcount:
				var pnode := bs.get_blend_point_node(i)
				var pos := float(bs.get_blend_point_position(i))
				var child_m := _bake_motion(pnode, "%s_%d" % [sname, i], ctrl_id, player, bones, bone_name_to_idx, blend_params, params, param_index, clips, motions, children, _explicit_triggers)
				pts.append({"pos": pos, "motion": child_m})
			pts.sort_custom(func(a, b): return a.pos < b.pos)
			var first_ch := children.size()
			for pt in pts:
				children.append({"motion": pt.motion, "pos_x": pt.pos, "pos_y": 0.0, "time_scale": 1.0})
			var midx := motions.size()
			motions.append({"kind": "Blend1D", "clip_idx": -1, "param_x": px, "param_y": -1, "first_child": first_ch, "children": pts.size()})
			return midx

	var anim_name := sname
	if anim_node is AnimationNodeAnimation:
		var an := str((anim_node as AnimationNodeAnimation).animation)
		if an != "":
			anim_name = an

	var clip_len := 1.0
	var clip_loop := false
	var clip_events := []
	var rate := 60.0
	var frames := 0
	var tracks := 0
	var track_of := []
	var sample_bytes := PackedByteArray()
	var anim_res := _lookup_animation(player, anim_name)
	if anim_res != null:
		clip_len = float(anim_res.length) if float(anim_res.length) > 0.0 else 0.001
		clip_loop = anim_res.loop_mode != Animation.LOOP_NONE
		clip_events = _extract_clip_events(anim_res)
		if not bones.is_empty():
			var sampled := _sample_clip(anim_res, clip_len, bones, bone_name_to_idx)
			rate = float(sampled.rate)
			frames = int(sampled.frames)
			tracks = int(sampled.tracks)
			track_of = sampled.track_of
			sample_bytes = sampled.bytes

	var cidx := clips.size()
	var cpurr := "C_%s_%s_%d" % [ctrl_id, _sanitize_ident(sname), cidx]
	clips.append({
		"purr_name": cpurr,
		"name": anim_name,
		"length": clip_len,
		"loop": clip_loop,
		"rate": rate,
		"frames": frames,
		"tracks": tracks,
		"track_of": track_of,
		"sample_bytes": sample_bytes,
		"events": clip_events,
	})
	var midx := motions.size()
	motions.append({"kind": "Clip", "clip_idx": cidx, "param_x": -1, "param_y": -1, "first_child": 0, "children": 0})
	return midx


static func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


static func _extract_skeleton(skel: Skeleton3D) -> Dictionary:
	var bones := []
	var by_name := {}
	if skel == null or skel.get_bone_count() <= 0:
		return {"bones": bones, "by_name": by_name}
	var count := skel.get_bone_count()
	var skel_to_ctrl := {}
	var remaining := []
	for i in count:
		remaining.append(i)
	# Parent-first topological ordering (required by packages/animator)
	var guard := count + 1
	while not remaining.is_empty() and guard > 0:
		guard -= 1
		var next_rem := []
		for si in remaining:
			var sp := skel.get_bone_parent(si)
			if sp < 0 or skel_to_ctrl.has(sp):
				var ctrl_idx := bones.size()
				skel_to_ctrl[si] = ctrl_idx
				var bname := skel.get_bone_name(si)
				var rest := skel.get_bone_rest(si)
				by_name[bname] = ctrl_idx
				bones.append({
					"parent": int(skel_to_ctrl[sp]) if sp >= 0 else -1,
					"name": bname,
					"pos": rest.origin,
					"rot": rest.basis.get_rotation_quaternion().normalized(),
					"scale": rest.basis.get_scale(),
				})
			else:
				next_rem.append(si)
		remaining = next_rem
	return {"bones": bones, "by_name": by_name}


static func _sample_clip(anim: Animation, clip_len: float, bones: Array, bone_name_to_idx: Dictionary) -> Dictionary:
	var pos_tracks := {}  # ctrl_bone -> track_idx
	var rot_tracks := {}
	var scl_tracks := {}
	for t in anim.get_track_count():
		var tt := anim.track_get_type(t)
		if tt != Animation.TYPE_POSITION_3D and tt != Animation.TYPE_ROTATION_3D and tt != Animation.TYPE_SCALE_3D:
			continue
		var np := anim.track_get_path(t)
		var bname := ""
		if np.get_subname_count() > 0:
			bname = str(np.get_subname(0))
		else:
			var s := str(np)
			if s.contains(":"):
				bname = s.get_slice(":", 1)
		if bname == "" or not bone_name_to_idx.has(bname):
			continue
		var bi := int(bone_name_to_idx[bname])
		if tt == Animation.TYPE_POSITION_3D:
			pos_tracks[bi] = t
		elif tt == Animation.TYPE_ROTATION_3D:
			rot_tracks[bi] = t
		elif tt == Animation.TYPE_SCALE_3D:
			scl_tracks[bi] = t

	var track_of := []
	var moved_bones := []
	for bi in bones.size():
		if pos_tracks.has(bi) or rot_tracks.has(bi) or scl_tracks.has(bi):
			track_of.append(moved_bones.size())
			moved_bones.append(bi)
		else:
			track_of.append(-1)

	if moved_bones.is_empty():
		return {"rate": 60.0, "frames": 0, "tracks": 0, "track_of": [], "bytes": PackedByteArray()}

	var rate := 60.0
	if float(anim.step) > 0.0001:
		rate = maxf(60.0, 1.0 / float(anim.step))
	var frames := maxi(2, int(ceil(clip_len * rate)) + 1)
	var tracks := moved_bones.size()
	var total_bytes := 24 + frames * tracks * 10 * 4
	var buf := PackedByteArray()
	buf.resize(total_bytes)
	# PURRCLIP header: "PURRCLIP" (8B), version=1 (u32), tracks (u32), frames (u32), flags=0 (u32)
	var magic := "PURRCLIP".to_ascii_buffer()
	for i in 8:
		buf[i] = magic[i]
	buf.encode_u32(8, 1)
	buf.encode_u32(12, tracks)
	buf.encode_u32(16, frames)
	buf.encode_u32(20, 0)

	var off := 24
	for f in frames:
		var tm := clip_len if f == frames - 1 else minf(float(f) / rate, clip_len)
		for bi in moved_bones:
			var rest: Dictionary = bones[bi]
			var p: Vector3 = anim.position_track_interpolate(int(pos_tracks[bi]), tm) if pos_tracks.has(bi) else rest.pos
			var r: Quaternion = anim.rotation_track_interpolate(int(rot_tracks[bi]), tm) if rot_tracks.has(bi) else rest.rot
			var s: Vector3 = anim.scale_track_interpolate(int(scl_tracks[bi]), tm) if scl_tracks.has(bi) else rest.scale
			r = r.normalized()
			buf.encode_float(off, p.x); off += 4
			buf.encode_float(off, p.y); off += 4
			buf.encode_float(off, p.z); off += 4
			buf.encode_float(off, r.x); off += 4
			buf.encode_float(off, r.y); off += 4
			buf.encode_float(off, r.z); off += 4
			buf.encode_float(off, r.w); off += 4
			buf.encode_float(off, s.x); off += 4
			buf.encode_float(off, s.y); off += 4
			buf.encode_float(off, s.z); off += 4

	return {"rate": rate, "frames": frames, "tracks": tracks, "track_of": track_of, "bytes": buf}


static func _extract_clip_events(anim: Animation) -> Array:
	var events := []
	for t in anim.get_track_count():
		if anim.track_get_type(t) != Animation.TYPE_METHOD:
			continue
		for k in anim.track_get_key_count(t):
			var tm := float(anim.track_get_key_time(t, k))
			var fn := str(anim.method_track_get_name(t, k))
			if fn == "":
				continue
			var f_val := 0.0
			var i_val := 0
			var s_val := ""
			var args := anim.method_track_get_params(t, k)
			for a in args:
				match typeof(a):
					TYPE_FLOAT: f_val = float(a)
					TYPE_INT: i_val = int(a)
					TYPE_STRING, TYPE_STRING_NAME: s_val = str(a)
			events.append({"time": tm, "function": fn, "float_param": f_val, "int_param": i_val, "string_param": s_val})
	events.sort_custom(func(a, b): return a.time < b.time)
	return events


static func _parse_advance_expression(
	expr: String, params: Array, param_index: Dictionary, explicit_triggers: Dictionary, conditions: Array
) -> void:
	var normalized := expr.replace(" and ", " && ")
	var parts := normalized.split("&&", false)
	var re_cmp := RegEx.create_from_string("^([A-Za-z_][A-Za-z0-9_]*)\\s*(>=|<=|==|!=|>|<)\\s*(.+)$")
	var re_not := RegEx.create_from_string("^(!|not\\s+)\\s*([A-Za-z_][A-Za-z0-9_]*)$")
	var re_id := RegEx.create_from_string("^([A-Za-z_][A-Za-z0-9_]*)$")

	for raw in parts:
		var clause := raw.strip_edges()
		if clause == "":
			continue
		var m_cmp := re_cmp.search(clause)
		if m_cmp != null:
			var pname := m_cmp.get_string(1)
			var op := m_cmp.get_string(2)
			var rhs := m_cmp.get_string(3).strip_edges()
			if rhs == "true" or rhs == "false":
				var bval := (rhs == "true")
				var pidx := _ensure_param(params, param_index, pname, "Bool", 0.0)
				var truthy := bval if op == "==" else (not bval)
				conditions.append({"mode": "If" if truthy else "IfNot", "parameter": pidx, "threshold": 0.0})
			elif rhs.is_valid_float() or rhs.is_valid_int():
				var is_int := rhs.is_valid_int() and not rhs.contains(".") and (op == "==" or op == "!=")
				var pkind := "Int" if is_int else "Float"
				var pidx := _ensure_param(params, param_index, pname, pkind, 0.0)
				var mode_map := {">": "Greater", ">=": "GreaterOrEqual", "<": "Less", "<=": "LessOrEqual", "==": "Equals", "!=": "NotEqual"}
				conditions.append({"mode": mode_map[op], "parameter": pidx, "threshold": float(rhs)})
			continue

		var m_not := re_not.search(clause)
		if m_not != null:
			var pname := m_not.get_string(2)
			var pidx := _ensure_param(params, param_index, pname, "Bool", 0.0)
			conditions.append({"mode": "IfNot", "parameter": pidx, "threshold": 0.0})
			continue

		var m_id := re_id.search(clause)
		if m_id != null:
			var pname := m_id.get_string(1)
			var pkind := "Trigger" if explicit_triggers.has(pname) else "Bool"
			var pidx := _ensure_param(params, param_index, pname, pkind, 0.0)
			conditions.append({"mode": "If", "parameter": pidx, "threshold": 0.0})


static func _ensure_param(params: Array, param_index: Dictionary, name: String, kind: String, default_val: float) -> int:
	if param_index.has(name):
		var idx := int(param_index[name])
		# Upgrade Bool -> Float if a numeric comparison also references this parameter
		if params[idx].kind == "Bool" and kind == "Float":
			params[idx].kind = "Float"
		return idx
	var idx := params.size()
	param_index[name] = idx
	params.append({"name": name, "kind": kind, "value": default_val})
	return idx


static func _collect_state_names(sm: AnimationNodeStateMachine) -> Array[String]:
	var names: Array[String] = []
	var seen := {}
	for prop in sm.get_property_list():
		var pn := str(prop.name)
		if pn.begins_with("states/") and pn.ends_with("/node"):
			var sname := pn.substr(7, pn.length() - 12)
			if sname != "" and sname != "Start" and sname != "End" and sname != "Any" and sname != "AnyState" and not seen.has(sname):
				seen[sname] = true
				names.append(sname)
	# Also ensure any state referenced in transitions is included even if property enumeration order differed
	for i in sm.get_transition_count():
		for candidate in [str(sm.get_transition_from(i)), str(sm.get_transition_to(i))]:
			if candidate != "" and candidate != "Start" and candidate != "End" and candidate != "Any" and candidate != "AnyState" and not seen.has(candidate):
				if sm.has_node(candidate):
					seen[candidate] = true
					names.append(candidate)
	names.sort()
	return names


static func _find_purr_animator(node: Node) -> Node:
	for child in node.get_children():
		if child is PurrAnimator:
			return child
		var sc := child.get_script() as Script
		if sc != null and (sc.resource_path.ends_with("/purr_animator.gd") or sc.resource_path.ends_with("/PurrAnimator.cs")):
			return child
	return null


static func _find_animation_tree(node: Node, purr_anim: Node) -> AnimationTree:
	if purr_anim != null:
		var path_val = _read_prop(purr_anim, "animation_tree", "AnimationTree", NodePath())
		if path_val is NodePath and not (path_val as NodePath).is_empty():
			var target := purr_anim.get_node_or_null(path_val as NodePath)
			if target is AnimationTree:
				return target as AnimationTree
		for child in purr_anim.get_children():
			if child is AnimationTree:
				return child as AnimationTree
	for child in node.get_children():
		if child is AnimationTree:
			return child as AnimationTree
	return null


static func _find_state_machine(root_node: AnimationNode) -> AnimationNodeStateMachine:
	if root_node is AnimationNodeStateMachine:
		return root_node as AnimationNodeStateMachine
	if root_node is AnimationNodeBlendTree:
		var bt := root_node as AnimationNodeBlendTree
		for prop in bt.get_property_list():
			var pn := str(prop.name)
			if pn.begins_with("nodes/") and pn.ends_with("/node"):
				var sub = bt.get(pn)
				if sub is AnimationNodeStateMachine:
					return sub as AnimationNodeStateMachine
	return null


static func _find_animation_player(node: Node, tree: AnimationTree) -> AnimationPlayer:
	if tree != null and not tree.anim_player.is_empty():
		var target := tree.get_node_or_null(tree.anim_player)
		if target is AnimationPlayer:
			return target as AnimationPlayer
	for child in node.get_children():
		if child is AnimationPlayer:
			return child as AnimationPlayer
	if tree != null:
		for child in tree.get_children():
			if child is AnimationPlayer:
				return child as AnimationPlayer
	return null


static func _lookup_animation(player: AnimationPlayer, anim_name: String) -> Animation:
	if player == null or anim_name == "":
		return null
	if player.has_animation(anim_name):
		return player.get_animation(anim_name)
	for lib_name in player.get_animation_library_list():
		var lib := player.get_animation_library(lib_name)
		if lib != null and lib.has_animation(anim_name):
			return lib.get_animation(anim_name)
	return null


static func _read_prop(obj: Object, gd_name: String, cs_name: String, fallback):
	for p in obj.get_property_list():
		var pn := str(p.name)
		if pn == gd_name:
			return obj.get(gd_name)
		if pn == cs_name:
			return obj.get(cs_name)
	return fallback


static func _sanitize_ident(raw: String) -> String:
	var re := RegEx.create_from_string("[^A-Za-z0-9_]")
	var s := re.sub(raw, "_", true)
	if s == "":
		return "Ctrl"
	if s[0] >= "0" and s[0] <= "9":
		return "_" + s
	return s


static func _hash31(text: String) -> int:
	var h: int = 2166136261
	for b in text.to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0x7FFFFFFF
	return h if h != 0 else 1


static func _hash_text(h: int) -> String:
	return "(-2147483647 - 1)" if h == -2147483648 else str(h)


static func _fmt_float(v: float) -> String:
	if is_nan(v) or is_inf(v):
		return "0.0"
	var s := str(v)
	return s if (s.contains(".") or s.contains("e") or s.contains("E")) else (s + ".0")


static func _quote(s: String) -> String:
	return "\"" + s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n").replace("\r", "\\r") + "\""
