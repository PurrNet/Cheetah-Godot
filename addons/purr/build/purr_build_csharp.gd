## Lowers a Godot 4 .NET project's C# simulated scripts to Purr via `purr-cs --host godot`,
## bakes `main.tscn` and referenced `PackedScene`s into `scene.purr` + `godot.json`, and writes
## `game.purr`, `game.purr.map`, and `purr.packages` so PurrBuild and PurrRunner work end-to-end.
@tool
class_name PurrBuildCSharp
extends RefCounted

const CS_SIMULATED := "(?m):\\s*(SimulatedIdentity|SimulatedIdentity2D|SimulatedComponent|SimulatedRigidBody3D|SimulatedStaticBody3D|SimulatedAnimatableBody3D|SimulatedCharacterBody3D|SimulatedArea3D|SimulatedRigidBody2D|SimulatedStaticBody2D|SimulatedAnimatableBody2D|SimulatedCharacterBody2D|SimulatedArea2D)\\b|\\[(Simulate|On<|Command|View)\\b"

var diagnostics: Array[Dictionary] = []
var output := ""


## Locates the purr-cs executable or DLL: Editor Settings > Purr > Purr CS Path, PURR_CS env,
## beside purr_path, or on PATH. Returns "" when not found.
static func find_purr_cs(purr_path: String) -> String:
	if Engine.is_editor_hint() and EditorInterface.get_editor_settings().has_setting("purr/purr_cs_path"):
		var set: String = EditorInterface.get_editor_settings().get_setting("purr/purr_cs_path")
		if set != "" and FileAccess.file_exists(set):
			return set
	var env := OS.get_environment("PURR_CS")
	if env != "" and FileAccess.file_exists(env):
		return env
	var exe := "purr-cs.exe" if OS.get_name() == "Windows" else "purr-cs"
	if purr_path != "":
		var beside := purr_path.get_base_dir()
		for cand in [beside.path_join(exe), beside.path_join("purr-cs.dll")]:
			if FileAccess.file_exists(cand):
				return cand
	for dir in OS.get_environment("PATH").split(";" if OS.get_name() == "Windows" else ":", false):
		var p := dir.path_join(exe)
		if FileAccess.file_exists(p):
			return p
	return ""


## Returns all project .cs files (outside addons/, .godot/, bin/, obj/) that contain simulated code.
static func find_scripts(dir := "res://") -> PackedStringArray:
	var out := PackedStringArray()
	var re := RegEx.create_from_string(CS_SIMULATED)
	_walk_cs(dir, re, out)
	return out


static func _walk_cs(dir: String, re: RegEx, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		if sub.begins_with(".") or sub == "bin" or sub == "obj" or (dir == "res://" and sub == "addons") or d.is_link(sub):
			continue
		_walk_cs(dir.path_join(sub), re, out)
	for file in d.get_files():
		if file.get_extension() == "cs":
			var path := dir.path_join(file)
			if re.search(FileAccess.get_file_as_string(path)):
				out.append(path)


## Locates the real GodotSharp.dll for this Godot 4 .NET project so purr-cs compiles plain Godot UI/view scripts
## against the real Godot API instead of minimal stubs.
static func _find_godot_sharp(root: String) -> String:
	var cands := [
		root.path_join(".godot/mono/temp/bin/Debug/GodotSharp.dll"),
		root.path_join(".godot/mono/temp/bin/ExportDebug/GodotSharp.dll"),
		root.path_join(".godot/mono/temp/bin/Release/GodotSharp.dll"),
		OS.get_executable_path().get_base_dir().path_join("GodotSharp/Api/Debug/GodotSharp.dll"),
		OS.get_executable_path().get_base_dir().path_join("GodotSharp/Api/Release/GodotSharp.dll"),
	]
	for p in cands:
		if FileAccess.file_exists(p):
			return p
	return ""


## Locates the project's built PurrNet.Simulation.Godot.Api.dll (compiled against the real GodotSharp.dll).
static func _find_godot_api(root: String) -> String:
	var cands := [
		root.path_join(".godot/mono/temp/bin/Debug/PurrNet.Simulation.Godot.Api.dll"),
		root.path_join("addons/purr/csharp/bin/Debug/net8.0/PurrNet.Simulation.Godot.Api.dll"),
		root.path_join("addons/purr/csharp/bin/Release/net8.0/PurrNet.Simulation.Godot.Api.dll"),
	]
	for p in cands:
		if FileAccess.file_exists(p):
			return p
	return ""


# Roslyn runs on a worker on external saves. The main thread resolves editor settings first
# and reads the scene only after the subprocess has completed.
func compile_scripts(purr_cs: String, out_dir: String, src_dir: String) -> bool:
	diagnostics.clear()
	output = ""
	if purr_cs == "":
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: can't find purr-cs for C# simulated scripts. Set Editor Settings > Purr > Purr CS Path or the PURR_CS environment variable to purr-cs (or purr-cs.dll).", "notes": []})
		return false
	var root := ProjectSettings.globalize_path("res://")
	var src_abs := ProjectSettings.globalize_path(src_dir)
	var out_abs := ProjectSettings.globalize_path(out_dir)
	DirAccess.make_dir_recursive_absolute(src_abs)
	DirAccess.make_dir_recursive_absolute(out_abs)
	var game_purr := src_abs.path_join("game.purr")
	var line_map := src_abs.path_join("game.purr.map")
	var packages_path := src_abs.path_join("purr.packages")
	var manifest_path := out_abs.path_join("godot_csharp.json")
	var args := PackedStringArray()
	var cmd := purr_cs
	if purr_cs.ends_with(".dll"):
		cmd = "dotnet"
		args.append(purr_cs)
	args.append_array(PackedStringArray([
		"--host", "godot",
		root,
		"-o", game_purr,
		"--line-map", line_map,
		"--packages", packages_path,
		"--godot-manifest", manifest_path,
	]))
	var sharp := _find_godot_sharp(root)
	if sharp != "":
		args.append_array(PackedStringArray(["--godot-sharp", sharp]))
	var api := _find_godot_api(root)
	if api != "":
		args.append_array(PackedStringArray(["--godot-api", api]))
	var lines := []
	var code := OS.execute(cmd, args, lines, true)
	output = "".join(lines)
	_parse_diagnostics(output, root)
	if code == -1:
		diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
			"message": "Purr: couldn't start %s to lower C# scripts." % cmd, "notes": []})
		return false
	if code != 0:
		if diagnostics.is_empty():
			diagnostics.append({"file": "", "line": 0, "col": 0, "severity": "error", "code": "",
				"message": "Purr: purr-cs failed with code %d:\n%s" % [code, output.strip_edges()], "notes": []})
		return false
	return true


func bake(out_dir: String, src_dir: String) -> bool:
	var game_purr := src_dir.path_join("game.purr")
	var scene_purr := src_dir.path_join("scene.purr")
	var packages_path := src_dir.path_join("purr.packages")
	var manifest_path := out_dir.path_join("godot_csharp.json")
	# Remove empty purr.packages if the game uses no physics (scene baking may still add box3d/box2d below)
	if FileAccess.file_exists(packages_path) and FileAccess.get_file_as_string(packages_path).strip_edges() == "":
		DirAccess.remove_absolute(packages_path)
	var manifest: Dictionary = {}
	if FileAccess.file_exists(manifest_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if typeof(parsed) == TYPE_DICTIONARY:
			manifest = parsed
	var game_text := FileAccess.get_file_as_string(game_purr) if FileAccess.file_exists(game_purr) else ""
	var godot_json := _bake_scenes(manifest, game_text, scene_purr, packages_path)
	godot_json["physics"] = str(manifest.get("physics", "none"))
	if manifest.has("identities"):
		godot_json["identities"] = manifest["identities"]

	var f := FileAccess.open(out_dir.path_join("godot.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(godot_json, "  "))
		f.close()
	return true


# ---------------------------------------------------------------------------
# Scene-tree & PackedScene baking for Godot C# SimulatedIdentity nodes

func _bake_scenes(manifest: Dictionary, game_text: String, scene_purr_path: String, packages_path: String) -> Dictionary:
	var main_path: String = ProjectSettings.get_setting("application/run/main_scene", "")
	var godot_json := {
		"scene": main_path,
		"host": "godot-csharp",
		"nodes": [],
		"scenes": [],
		"components": [],
		"views": {},
		"events": [],
	}
	var idents_root = manifest.get("identities", {})
	var ident_list: Array = idents_root.get("identities", []) if typeof(idents_root) == TYPE_DICTIONARY else []
	if ident_list.is_empty():
		_remove_if_exists(scene_purr_path)
		return godot_json

	var by_path := {}   # lowercase "res://..." -> ident dict
	var by_name := {}   # class name -> ident dict
	var heard_events := []
	var heard_seen := {}
	for ident in ident_list:
		if typeof(ident) != TYPE_DICTIONARY:
			continue
		var cname: String = str(ident.get("name", ""))
		var rel: String = str(ident.get("file", "")).replace("\\", "/")
		if cname != "":
			by_name[cname] = ident
		if rel != "":
			var rpath := ("res://" + rel.trim_prefix("/")).to_lower()
			by_path[rpath] = ident
		for v in ident.get("views", []):
			if typeof(v) == TYPE_DICTIONARY and str(v.get("kind", "")) == "heard":
				var ev: String = str(v.get("event", ""))
				if ev != "" and not heard_seen.has(ev):
					heard_seen[ev] = true
					heard_events.append(ev)
	# Also expose all game-declared IEvent structs so PurrEvents.Subscribe<T>() works even without [On<T>, Local]
	for ce in idents_root.get("clipEvents", []):
		if typeof(ce) == TYPE_DICTIONARY:
			var ev_t: String = str(ce.get("type", ""))
			if ev_t != "" and not heard_seen.has(ev_t):
				heard_seen[ev_t] = true
				heard_events.append(ev_t)

	if main_path == "" or not ResourceLoader.exists(main_path):
		_remove_if_exists(scene_purr_path)
		return godot_json

	var packed := load(main_path) as PackedScene
	if packed == null:
		_remove_if_exists(scene_purr_path)
		return godot_json

	var shapes: Array = idents_root.get("shapes", []) if typeof(idents_root) == TYPE_DICTIONARY else []
	var export_scenes := {}   # field name or "Class.Field" -> res:// path
	var scene_nodes := []     # described simulated C# nodes in main.tscn
	var fixed_nodes := []     # described static scenery bodies in main.tscn
	var joint_nodes := []     # described Joint3D nodes in main.tscn
	var root := packed.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
	if root != null:
		_walk_cs_scene(root, root, by_path, by_name, shapes, scene_nodes, fixed_nodes, joint_nodes, export_scenes)
		root.free()

	# If main.tscn has no C# simulated nodes (e.g. pure Purr ECS project), leave scene.purr absent and godot.json empty.
	if scene_nodes.is_empty():
		_remove_if_exists(scene_purr_path)
		return godot_json

	# Resolve PackedScenes referenced by manifest["scenes"] in exact index order (GodotScene { scene = idx }).
	var manifest_scenes: Array = manifest.get("scenes", [])
	var resolved_scenes := []   # [{path, class, body, scale, fields, is_2d}]
	var inspected_paths := {}
	# Fixed-point pass: resolving Arena.PlayerScene reveals Player.BulletScene inside player.tscn, etc.
	var progress := true
	while progress:
		progress = false
		for key_raw in manifest_scenes:
			var key := _normalize_scene_key(str(key_raw))
			var spath: String = export_scenes.get(key, "")
			if spath == "" or inspected_paths.has(spath) or not ResourceLoader.exists(spath):
				continue
			inspected_paths[spath] = true
			progress = true
			var sp := load(spath) as PackedScene
			if sp == null:
				continue
			var sroot := sp.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
			if sroot != null:
				_collect_exports_from_node(sroot, by_path, by_name, export_scenes)
				sroot.free()

	for i in manifest_scenes.size():
		var key := _normalize_scene_key(str(manifest_scenes[i]))
		var spath: String = export_scenes.get(key, "")
		var sdesc := {"path": spath, "class": "", "scale": [1.0, 1.0, 1.0], "body": {}, "is_2d": false}
		if spath != "" and ResourceLoader.exists(spath):
			var sp := load(spath) as PackedScene
			if sp != null:
				var sroot := sp.instantiate(PackedScene.GEN_EDIT_STATE_DISABLED)
				if sroot != null:
					var ident := _ident_of(sroot, by_path, by_name)
					sdesc["class"] = str(ident.get("name", "")) if not ident.is_empty() else sroot.name
					if sroot is Node2D:
						sdesc["is_2d"] = true
						var sc := sroot.get_script() as Script
						var sim_map := {sc.resource_path: true} if sc != null and not ident.is_empty() else {}
						var d2 := PurrBuild2D.describe(sroot, sroot as Node2D, sim_map)
						sdesc["body"] = d2.get("body", {})
						var sc2: Vector2 = (sroot as Node2D).scale
						sdesc["scale"] = [sc2.x, sc2.y]
					elif sroot is Node3D:
						sdesc["body"] = PurrBuild._body(sroot)
						var sc3: Vector3 = (sroot as Node3D).scale
						sdesc["scale"] = [sc3.x, sc3.y, sc3.z]
					sdesc["animator_desc"] = PurrBuildAnimator.describe(sroot, spath)
					sroot.free()
		resolved_scenes.append(sdesc)
		godot_json["scenes"].append({
			"path": sdesc.path,
			"class": sdesc["class"],
			"scale": sdesc.scale,
			"parts": [],
			"components": [],
		})

	# Build godot.json nodes list with stable hashes matching GodotSource { node = id }.
	var path_to_index := {}
	for n in scene_nodes:
		path_to_index[n.path] = godot_json["nodes"].size()
		godot_json["nodes"].append({
			"id": n.id,
			"path": n.path,
			"class": n["class"],
			"scale": n.scale,
			"parent": -1,
		})
	for i in scene_nodes.size():
		var ppath: String = scene_nodes[i].get("parent", "")
		if ppath != "" and path_to_index.has(ppath):
			godot_json["nodes"][i]["parent"] = path_to_index[ppath]

	godot_json["events"] = heard_events

	# Determine physics package requirement (from manifest or baked bodies).
	var phys_mode: String = str(manifest.get("physics", "none"))
	if phys_mode == "none":
		for n in scene_nodes:
			if not (n.body as Dictionary).is_empty():
				phys_mode = "2d" if n.is_2d else "3d"
				break
	if phys_mode == "none":
		for s in resolved_scenes:
			if not (s.body as Dictionary).is_empty():
				phys_mode = "2d" if s.is_2d else "3d"
				break
	var has_baked_anim := false
	for n in scene_nodes:
		if not (n.get("animator_desc", {}) as Dictionary).is_empty():
			has_baked_anim = true
			break
	if not has_baked_anim:
		for s in resolved_scenes:
			if not (s.get("animator_desc", {}) as Dictionary).is_empty():
				has_baked_anim = true
				break
	if phys_mode != "none" or has_baked_anim:
		var existing_pkgs := PackedStringArray()
		if FileAccess.file_exists(packages_path):
			for line in FileAccess.get_file_as_string(packages_path).split("\n", false):
				var trimmed := line.strip_edges()
				if trimmed != "" and not existing_pkgs.has(trimmed):
					existing_pkgs.append(trimmed)
		if phys_mode != "none":
			var phys_pkg := "box2d" if phys_mode == "2d" else "box3d"
			if not existing_pkgs.has(phys_pkg):
				existing_pkgs.append(phys_pkg)
		if has_baked_anim and not existing_pkgs.has("animator"):
			existing_pkgs.append("animator")
		var pf := FileAccess.open(packages_path, FileAccess.WRITE)
		if pf != null:
			pf.store_string("\n".join(existing_pkgs) + "\n")
			pf.close()

	# Write sampled PURRCLIP assets for any baked AnimationTree controllers.
	var all_baked_anims := []
	for n in scene_nodes:
		var ad: Dictionary = n.get("animator_desc", {})
		if not ad.is_empty():
			all_baked_anims.append(ad)
	for s in resolved_scenes:
		var sad: Dictionary = s.get("animator_desc", {})
		if not sad.is_empty():
			all_baked_anims.append(sad)
	if not all_baked_anims.is_empty():
		PurrBuildAnimator.write_clips(all_baked_anims, scene_purr_path.get_base_dir())

	# Emit scene.purr beside game.purr.
	var scene_purr := _emit_scene_purr(game_text, scene_nodes, fixed_nodes, joint_nodes, resolved_scenes, heard_events, phys_mode)
	var sf := FileAccess.open(scene_purr_path, FileAccess.WRITE)
	if sf != null:
		sf.store_string(scene_purr)
		sf.close()
	return godot_json


static func _remove_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


static func _normalize_scene_key(raw: String) -> String:
	var k := raw.strip_edges()
	if k.begins_with("this."):
		k = k.substr(5)
	return k


static func _ident_of(node: Node, by_path: Dictionary, by_name: Dictionary) -> Dictionary:
	var sc := node.get_script() as Script
	if sc == null:
		return {}
	var rpath := sc.resource_path.to_lower()
	if by_path.has(rpath):
		return by_path[rpath]
	var base := sc.resource_path.get_file().get_basename()
	if by_name.has(base):
		return by_name[base]
	return {}


static func _collect_exports_from_node(node: Node, by_path: Dictionary, by_name: Dictionary, export_scenes: Dictionary) -> void:
	var ident := _ident_of(node, by_path, by_name)
	if not ident.is_empty():
		var cname: String = str(ident.get("name", ""))
		for f in ident.get("fields", []):
			if typeof(f) != TYPE_DICTIONARY or str(f.get("kind", "")) != "unity":
				continue
			var fname: String = str(f.get("name", ""))
			if fname == "":
				continue
			var val = node.get(fname)
			if val is PackedScene and (val as PackedScene).resource_path != "":
				var spath: String = (val as PackedScene).resource_path
				export_scenes[fname] = spath
				export_scenes[cname + "." + fname] = spath
	for child in node.get_children():
		_collect_exports_from_node(child, by_path, by_name, export_scenes)


func _walk_cs_scene(root: Node, node: Node, by_path: Dictionary, by_name: Dictionary, shapes: Array,
		scene_nodes: Array, fixed_nodes: Array, joint_nodes: Array, export_scenes: Dictionary) -> void:
	var ident := _ident_of(node, by_path, by_name)
	var npath := str(root.get_path_to(node))
	if not ident.is_empty():
		var cname: String = str(ident.get("name", ""))
		var prop_names := {}
		for p in node.get_property_list():
			if (int(p.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 or (int(p.usage) & PROPERTY_USAGE_STORAGE) != 0:
				prop_names[str(p.name)] = true
		# Walk inheritance chain (root ancestor -> leaf) so scene-authored derived classes get all ancestor components.
		var chain_idents := []
		var cur_ident: Dictionary = ident
		var visited_bases := {}
		while not cur_ident.is_empty():
			chain_idents.push_front(cur_ident)
			var bname: String = str(cur_ident.get("base", ""))
			if bname == "" or visited_bases.has(bname):
				break
			visited_bases[bname] = true
			if by_name.has(bname):
				cur_ident = by_name[bname]
			else:
				var short_b := bname.get_slice(".", bname.get_slice_count(".") - 1) if "." in bname else bname
				cur_ident = by_name.get(short_b, {})
		var chain_comps := []
		var all_reqs := {}
		var fields := {}
		for ci in chain_idents:
			var ci_name: String = str(ci.get("name", ""))
			var ci_fields := {}
			for f in ci.get("fields", []):
				if typeof(f) != TYPE_DICTIONARY:
					continue
				var fname: String = str(f.get("name", ""))
				var kind: String = str(f.get("kind", ""))
				if fname == "" or not prop_names.has(fname):
					continue
				var val = node.get(fname)
				if kind == "unity":
					if val is PackedScene and (val as PackedScene).resource_path != "":
						var spath: String = (val as PackedScene).resource_path
						export_scenes[fname] = spath
						export_scenes[ci_name + "." + fname] = spath
						export_scenes[cname + "." + fname] = spath
				elif kind == "state":
					var lit := _purr_literal(val, int(f.get("shape", -1)), shapes)
					if lit != "":
						ci_fields[fname] = lit
						fields[fname] = lit
			for r in ci.get("requires", []):
				all_reqs[str(r)] = true
			chain_comps.append({"class": ci_name, "fields": ci_fields})
		var is_2d := node is Node2D
		var body := {}
		var pos := Vector3.ZERO
		var rot := Quaternion.IDENTITY
		var pos2 := Vector2.ZERO
		var ang2 := 0.0
		var scale_arr := [1.0, 1.0, 1.0]
		if is_2d:
			var sc := node.get_script() as Script
			var sim_map := {sc.resource_path: true} if sc != null else {}
			var d2 := PurrBuild2D.describe(root, node as Node2D, sim_map)
			body = d2.get("body", {})
			pos2 = d2.get("position", (node as Node2D).global_position)
			ang2 = float(d2.get("angle", (node as Node2D).global_rotation))
			var s2: Vector2 = (node as Node2D).scale
			scale_arr = [s2.x, s2.y]
		elif node is Node3D:
			var t := PurrBuild._world_of(root, node as Node3D)
			pos = t.origin
			rot = t.basis.get_rotation_quaternion()
			var s3 := t.basis.get_scale()
			scale_arr = [s3.x, s3.y, s3.z]
			body = PurrBuild._body(node)
		var parent_path := ""
		if body.is_empty() and node != root:
			var up := node.get_parent()
			while up != null:
				if not _ident_of(up, by_path, by_name).is_empty():
					parent_path = str(root.get_path_to(up))
					break
				if up == root:
					break
				up = up.get_parent()
		var anim_desc := PurrBuildAnimator.describe(node, npath)
		scene_nodes.append({
			"id": _hash31(npath),
			"path": npath,
			"name": str(node.name),
			"class": cname,
			"fields": fields,
			"chain_comps": chain_comps,
			"behavior_agent": all_reqs.has("BehaviorTrees.Agent"),
			"animator": all_reqs.has("Animator.Animated") or not anim_desc.is_empty(),
			"animator_desc": anim_desc,
			"is_2d": is_2d,
			"position": pos,
			"rotation": rot,
			"position_2d": pos2,
			"angle_2d": ang2,
			"scale": scale_arr,
			"body": body,
			"parent": parent_path,
		})
	elif node is Joint3D:
		var jd := PurrBuild._joint(root, node as Joint3D)
		if not jd.is_empty():
			joint_nodes.append(jd)
	elif node is Joint2D:
		var jd2 := PurrBuild2D._joint(root, node as Joint2D)
		if not jd2.is_empty():
			joint_nodes.append(jd2)
	elif node is StaticBody3D:
		var body3 := PurrBuild._body(node)
		if not body3.is_empty() and not (body3.get("shapes", []) as Array).is_empty():
			var t3 := PurrBuild._world_of(root, node as Node3D)
			fixed_nodes.append({
				"id": _hash31(npath),
				"path": npath,
				"name": str(node.name),
				"is_2d": false,
				"position": t3.origin,
				"rotation": t3.basis.get_rotation_quaternion(),
				"body": body3,
			})
	elif node is StaticBody2D:
		var d2s := PurrBuild2D.describe(root, node as Node2D, {})
		if not d2s.is_empty() and not (d2s.get("body", {}) as Dictionary).is_empty():
			fixed_nodes.append({
				"id": _hash31(npath),
				"path": npath,
				"name": str(node.name),
				"is_2d": true,
				"position_2d": d2s.get("position", Vector2.ZERO),
				"angle_2d": float(d2s.get("angle", 0.0)),
				"body": d2s.get("body", {}),
			})
	elif node is TileMapLayer:
		var tm := PurrBuild2D.describe(root, node as Node2D, {})
		if not tm.is_empty() and not (tm.get("body", {}) as Dictionary).is_empty():
			var layers_list := [tm]
			for extra_layer in tm.get("more", []):
				layers_list.append(extra_layer)
			for tl in layers_list:
				var tl_path := str(tl.get("path", npath))
				fixed_nodes.append({
					"id": _hash31(tl_path),
					"path": tl_path,
					"name": str(node.name),
					"is_2d": true,
					"position_2d": tl.get("position", Vector2.ZERO),
					"angle_2d": float(tl.get("angle", 0.0)),
					"body": tl.get("body", {}),
				})

	for child in node.get_children():
		_walk_cs_scene(root, child, by_path, by_name, shapes, scene_nodes, fixed_nodes, joint_nodes, export_scenes)


func _emit_scene_purr(game_text: String, scene_nodes: Array, fixed_nodes: Array, joint_nodes: Array,
		resolved_scenes: Array, heard_events: Array, phys_mode: String) -> String:
	var has_settings := RegEx.create_from_string("(?m)^settings\\b").search(game_text) != null
	var scene_match := RegEx.create_from_string("(?m)^scene\\s+(\\w+)").search(game_text)
	var has_scene := scene_match != null
	var scene_name := scene_match.get_string(1) if has_scene else "Main"
	var has_godot_scene := game_text.contains("component GodotScene")
	var has_godot_source := game_text.contains("component GodotSource")
	var has_godot_fixed := game_text.contains("component GodotFixed")
	var has_godot_layers := game_text.contains("component GodotLayers")

	var out := PackedStringArray()
	out.append("// Generated from the main scene and PackedScenes by Purr's Godot C# addon. Do not edit.")
	if not has_settings:
		var title: String = str(ProjectSettings.get_setting("application/config/name", "Game")).replace("\\", "\\\\").replace("\"", "\\\"")
		var max_p := maxi(int(ProjectSettings.get_setting(PurrBuild.MAX_PLAYERS, 4)), 1)
		var extra := ""
		if ProjectSettings.get_setting(PurrBuild.HOST_MIGRATION, false):
			extra += " hostMigration = true;"
		var rewind := float(ProjectSettings.get_setting(PurrBuild.MAX_REWIND, 0.0))
		if rewind > 0.0:
			extra += " maxRewind = %s;" % _fmt_float(rewind)
		out.append("settings { title = \"%s\"; tickRate = 60; maxPlayers = %d;%s }" % [title, max_p, extra])
	if not has_scene:
		out.append("scene Main { }")
	if not has_godot_source:
		out.append("component GodotSource { int node; }")
	if not fixed_nodes.is_empty() and not has_godot_fixed:
		out.append("component GodotFixed { int node; }")
	if not resolved_scenes.is_empty() and not has_godot_scene:
		out.append("component GodotScene { int scene; }")
	out.append("")

	# Collect all body (layer, mask) pairs so Godot's asymmetric collision/Area rules
	# ((layerA & maskB) != 0 || (layerB & maskA) != 0) map faithfully onto Box3D/Box2D's symmetric filters.
	var all_bodies := []
	for fx in fixed_nodes:
		if not (fx.body as Dictionary).is_empty():
			all_bodies.append(fx.body)
	for n in scene_nodes:
		if not (n.body as Dictionary).is_empty():
			all_bodies.append(n.body)
	for s in resolved_scenes:
		if not (s.body as Dictionary).is_empty():
			all_bodies.append(s.body)

	if not scene_nodes.is_empty():
		if phys_mode == "2d":
			out.append("[Before(Box2D.PhysicsStages.Step)]")
			out.append("system GodotCSharp_Pixels()")
			out.append("{")
			out.append("    Box2D.UseLengthUnits(%s);" % _fmt_float(PurrLower.PIXELS_PER_METER))
			out.append("}")
			out.append("")
		var setup_params := "with %s" % scene_name
		if phys_mode == "2d":
			setup_params += ", mut Box2D.Physics physics"
		elif phys_mode == "3d":
			setup_params += ", mut Box3D.Physics physics"
		out.append("event(EarlySpawned) GodotCSharp_SetupScene(%s)" % setup_params)
		out.append("{")
		if phys_mode == "2d":
			var g2: Vector2 = (ProjectSettings.get_setting("physics/2d/default_gravity_vector", Vector2.DOWN) as Vector2) * \
				float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0))
			out.append("    Box2D.UseLengthUnits(%s);" % _fmt_float(PurrLower.PIXELS_PER_METER))
			out.append("    physics.gravity = float2(%s, %s);" % [_fmt_float(g2.x), _fmt_float(g2.y)])
			out.append("    physics.contactSpeed = %s;" % _fmt_float(3.0 * PurrLower.PIXELS_PER_METER))
			out.append("    physics.bounceSpeed = %s;" % _fmt_float(PurrLower.PIXELS_PER_METER))
			out.append("    physics.hitSpeed = %s;" % _fmt_float(PurrLower.PIXELS_PER_METER))
		elif phys_mode == "3d":
			var g3 := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
			out.append("    physics.gravity = float3(0.0, %s, 0.0);" % _fmt_float(-g3))
		var joined_paths := {}
		for j in joint_nodes:
			var jd: Dictionary = j.get("joint", {})
			if str(jd.get("a", "")) != "":
				joined_paths[str(jd.a)] = true
			if str(jd.get("b", "")) != "":
				joined_paths[str(jd.b)] = true
		var joint_bodies := {}
		var body_var_idx := 0
		for fx in fixed_nodes:
			if (fx.is_2d and phys_mode != "2d") or ((not fx.is_2d) and phys_mode != "3d"):
				continue
			var comps := _body_components(fx, all_bodies, has_godot_layers)
			comps.append("GodotFixed { node = %d }" % fx.id)
			var fpath: String = str(fx.get("path", ""))
			var extra_2d: PackedStringArray = _shapes_2d_all(fx.body).extra if fx.is_2d else PackedStringArray()
			if joined_paths.has(fpath) or not extra_2d.is_empty():
				body_var_idx += 1
				var bvar := "jb_%d" % body_var_idx
				if joined_paths.has(fpath):
					joint_bodies[fpath] = {"name": bvar, "node": fx}
				out.append("    var %s = Spawn(%s); // %s" % [bvar, ", ".join(comps), fx.name])
				if not extra_2d.is_empty():
					var cf_part := _collision_filter_expr("Box2D", fx.body, all_bodies)
					for ex_s in extra_2d:
						out.append("    Spawn(Box2D.Part { of = %s }, %s, %s);" % [bvar, ex_s, cf_part])
			else:
				out.append("    Spawn(%s); // %s" % [", ".join(comps), fx.name])
		var parent_paths := {}
		for n in scene_nodes:
			var pp: String = str(n.get("parent", ""))
			if pp != "":
				parent_paths[pp] = true
		var spawned_vars := {}
		var parent_links := []
		for n in scene_nodes:
			var comps := PackedStringArray()
			var extra_n2d := PackedStringArray()
			if not (n.body as Dictionary).is_empty():
				comps.append_array(_body_components(n, all_bodies, has_godot_layers))
				if n.is_2d:
					extra_n2d = _shapes_2d_all(n.body).extra
			else:
				if n.is_2d:
					var p2: Vector2 = n.position_2d
					comps.append("Transform { localPosition = float3(%s, %s, 0.0), localRotation = quaternion.identity, localScale = float3(%s, %s, 1.0) }" % [
						_fmt_float(p2.x), _fmt_float(p2.y), _fmt_float(n.scale[0]), _fmt_float(n.scale[1])])
				else:
					comps.append("Transform { localPosition = %s, localRotation = %s, localScale = float3(%s, %s, %s) }" % [
						_fmt_v3(n.position), _fmt_q(n.rotation), _fmt_float(n.scale[0]), _fmt_float(n.scale[1]), _fmt_float(n.scale[2])])
			var chain_list: Array = n.get("chain_comps", [])
			if not chain_list.is_empty():
				for cc in chain_list:
					var cparts := PackedStringArray()
					var cfields: Dictionary = cc.get("fields", {})
					for fname in cfields:
						cparts.append("%s = %s" % [fname, cfields[fname]])
					var ccls: String = str(cc.get("class", ""))
					comps.append(ccls if cparts.is_empty() else "%s { %s }" % [ccls, ", ".join(cparts)])
			else:
				var fparts := PackedStringArray()
				for fname in n.fields:
					fparts.append("%s = %s" % [fname, n.fields[fname]])
				comps.append(n["class"] if fparts.is_empty() else "%s { %s }" % [n["class"], ", ".join(fparts)])
			if n.get("behavior_agent", false):
				comps.append("BehaviorTrees.Agent")
			if n.get("animator", false):
				comps.append(PurrBuildAnimator.component_expr(n.get("animator_desc", {})))
			comps.append("GodotSource { node = %d }" % n.id)
			var npath_s: String = str(n.get("path", ""))
			var nparent_s: String = str(n.get("parent", ""))
			var needs_var := (joined_paths.has(npath_s) and not (n.body as Dictionary).is_empty()) or parent_paths.has(npath_s) or nparent_s != "" or not extra_n2d.is_empty()
			if needs_var:
				body_var_idx += 1
				var bvar := "jb_%d" % body_var_idx
				if joined_paths.has(npath_s) and not (n.body as Dictionary).is_empty():
					joint_bodies[npath_s] = {"name": bvar, "node": n}
				spawned_vars[npath_s] = bvar
				out.append("    var %s = Spawn(%s); // %s" % [bvar, ", ".join(comps), n.name])
				if not extra_n2d.is_empty():
					var cf_npart := _collision_filter_expr("Box2D", n.body, all_bodies)
					for ex_ns in extra_n2d:
						out.append("    Spawn(Box2D.Part { of = %s }, %s, %s);" % [bvar, ex_ns, cf_npart])
				if nparent_s != "":
					parent_links.append({"child": bvar, "parent": nparent_s})
			else:
				out.append("    Spawn(%s); // %s" % [", ".join(comps), n.name])
		for link in parent_links:
			if spawned_vars.has(link.parent):
				out.append("    %s.SetParent(%s);" % [link.child, spawned_vars[link.parent]])
		if phys_mode == "3d":
			for j in joint_nodes:
				_emit_cs_joint_3d(j, joint_bodies, out)
		elif phys_mode == "2d":
			for j in joint_nodes:
				_emit_cs_joint_2d(j, joint_bodies, out)
		out.append("}")
		out.append("")

	# Attach baked Box3D / Box2D shapes, settings, and body properties onto dynamically spawned PackedScene entities.
	var body3d_scenes := []
	var body2d_scenes := []
	for idx in resolved_scenes.size():
		var s: Dictionary = resolved_scenes[idx]
		var b: Dictionary = s.body
		if b.is_empty():
			continue
		if s.is_2d:
			body2d_scenes.append({"index": idx, "scene": s})
		else:
			body3d_scenes.append({"index": idx, "scene": s})
	if not body3d_scenes.is_empty() and phys_mode == "3d":
		out.append("event(EarlySpawned) GodotCSharp_AttachSceneBodies3D(GodotScene gs, mut Box3D.Body body)")
		out.append("{")
		for entry in body3d_scenes:
			var idx: int = entry.index
			var b: Dictionary = entry.scene.body
			out.append("    if (gs.scene == %d)" % idx)
			out.append("    {")
			var btype: String = "Kinematic" if b.type in ["Character", "Area"] else b.type
			out.append("        body.type = Box3D.BodyType.%s;" % btype)
			if b.get("rewind", false):
				out.append("        body.rewind = true;")
			if b.type == "Character":
				out.append("        this.Add(%s);" % _character_3d(entry.scene))
			if btype == "Dynamic":
				out.append("        body.mass = %s;" % _fmt_float(b.get("mass", 1.0)))
				if float(b.get("gravity_scale", 1.0)) != 1.0:
					out.append("        body.gravityScale = %s;" % _fmt_float(b.gravity_scale))
				if float(b.get("linear_damp", 0.0)) != 0.0:
					out.append("        body.linearDamping = %s;" % _fmt_float(b.linear_damp))
				if float(b.get("angular_damp", 0.0)) != 0.0:
					out.append("        body.angularDamping = %s;" % _fmt_float(b.angular_damp))
			var locks: Array = b.get("locks", [])
			if not locks.is_empty():
				var lparts := PackedStringArray()
				for lk in locks:
					lparts.append("%s = true" % lk)
				out.append("        this.Add(Box3D.BodySettings { %s });" % ", ".join(lparts))
			var cf3 := _collision_filter_expr("Box3D", b, all_bodies)
			if cf3 != "":
				out.append("        this.Add(%s);" % cf3)
			if has_godot_layers:
				out.append("        this.Add(GodotLayers { layer = 0x%x, mask = 0x%x });" % [int(b.get("layer", 1)) & 0xFFFFFFFF, int(b.get("mask", 1)) & 0xFFFFFFFF])
			for shape_comp in _shapes_3d(b):
				out.append("        this.Add(%s);" % shape_comp)
			out.append("    }")
		out.append("}")
		out.append("")
		var static3d_scenes := []
		for entry in body3d_scenes:
			if str(entry.scene.body.get("type", "")) == "Static":
				static3d_scenes.append(entry)
		if not static3d_scenes.is_empty():
			out.append("event(EarlySpawned) GodotCSharp_AttachStaticSceneBodies3D(GodotScene gs, Transform tr, without Box3D.Body)")
			out.append("{")
			for entry in static3d_scenes:
				var idx: int = entry.index
				var b: Dictionary = entry.scene.body
				out.append("    if (gs.scene == %d)" % idx)
				out.append("    {")
				out.append("        this.Remove(Transform);")
				var rew := ", rewind = true" if b.get("rewind", false) else ""
				out.append("        this.Add(Box3D.Body { type = Box3D.BodyType.Static, position = tr.localPosition, rotation = tr.localRotation%s });" % rew)
				var cf3s := _collision_filter_expr("Box3D", b, all_bodies)
				if cf3s != "":
					out.append("        this.Add(%s);" % cf3s)
				if has_godot_layers:
					out.append("        this.Add(GodotLayers { layer = 0x%x, mask = 0x%x });" % [int(b.get("layer", 1)) & 0xFFFFFFFF, int(b.get("mask", 1)) & 0xFFFFFFFF])
				for shape_comp in _shapes_3d(b):
					out.append("        this.Add(%s);" % shape_comp)
				out.append("    }")
			out.append("}")
			out.append("")
	if not body2d_scenes.is_empty() and phys_mode == "2d":
		out.append("event(EarlySpawned) GodotCSharp_AttachSceneBodies2D(GodotScene gs, mut Box2D.Body body)")
		out.append("{")
		for entry in body2d_scenes:
			var idx: int = entry.index
			var b: Dictionary = entry.scene.body
			out.append("    if (gs.scene == %d)" % idx)
			out.append("    {")
			var btype: String = "Kinematic" if b.type in ["Character", "Area"] else b.type
			out.append("        body.type = Box2D.BodyType.%s;" % btype)
			if b.get("rewind", false):
				out.append("        body.rewind = true;")
			if b.type == "Dynamic":
				if float(b.get("gravity_scale", 1.0)) != 1.0:
					out.append("        body.gravityScale = %s;" % _fmt_float(b.gravity_scale))
				if float(b.get("linear_damp", 0.0)) != 0.0:
					out.append("        body.linearDamping = %s;" % _fmt_float(b.linear_damp))
				if float(b.get("angular_damp", 0.0)) != 0.0:
					out.append("        body.angularDamping = %s;" % _fmt_float(b.angular_damp))
				if b.get("lock_rotation", false):
					out.append("        body.fixedRotation = true;")
			var cf2 := _collision_filter_expr("Box2D", b, all_bodies)
			if cf2 != "":
				out.append("        this.Add(%s);" % cf2)
			if has_godot_layers:
				out.append("        this.Add(GodotLayers { layer = 0x%x, mask = 0x%x });" % [int(b.get("layer", 1)) & 0xFFFFFFFF, int(b.get("mask", 1)) & 0xFFFFFFFF])
			for shape_comp in _shapes_2d(b):
				out.append("        this.Add(%s);" % shape_comp)
			out.append("    }")
		out.append("}")
		out.append("")
		var static2d_scenes := []
		for entry in body2d_scenes:
			if str(entry.scene.body.get("type", "")) == "Static":
				static2d_scenes.append(entry)
		if not static2d_scenes.is_empty():
			out.append("event(EarlySpawned) GodotCSharp_AttachStaticSceneBodies2D(GodotScene gs, Transform tr, without Box2D.Body)")
			out.append("{")
			for entry in static2d_scenes:
				var idx: int = entry.index
				var b: Dictionary = entry.scene.body
				out.append("    if (gs.scene == %d)" % idx)
				out.append("    {")
				out.append("        this.Remove(Transform);")
				var rew2 := ", rewind = true" if b.get("rewind", false) else ""
				out.append("        this.Add(Box2D.Body { type = Box2D.BodyType.Static, position = float2(tr.localPosition.x, tr.localPosition.y)%s });" % rew2)
				var cf2s := _collision_filter_expr("Box2D", b, all_bodies)
				if cf2s != "":
					out.append("        this.Add(%s);" % cf2s)
				if has_godot_layers:
					out.append("        this.Add(GodotLayers { layer = 0x%x, mask = 0x%x });" % [int(b.get("layer", 1)) & 0xFFFFFFFF, int(b.get("mask", 1)) & 0xFFFFFFFF])
				for shape_comp in _shapes_2d(b):
					out.append("        this.Add(%s);" % shape_comp)
				out.append("    }")
			out.append("}")
			out.append("")

	# Embed local event hooks so Purr delivers lifecycle & [On<T>, Local] events to PurrRunner.
	var baked_animators := []
	var anim_scenes := []
	for n in scene_nodes:
		var ad: Dictionary = n.get("animator_desc", {})
		if not ad.is_empty():
			baked_animators.append(ad)
	for idx in resolved_scenes.size():
		var sad: Dictionary = resolved_scenes[idx].get("animator_desc", {})
		if not sad.is_empty():
			baked_animators.append(sad)
			anim_scenes.append({"index": idx, "desc": sad})
	if not baked_animators.is_empty():
		var cs_ev_types := _cs_event_types(game_text)
		var cs_triggers := _cs_triggers_in_project()
		var anim_purr := PurrBuildAnimator.emit_purr(baked_animators, cs_ev_types, cs_triggers)
		if anim_purr != "":
			out.append("// Baked AnimationTree controllers (PurrBuildAnimator)")
			out.append(anim_purr)
	if not anim_scenes.is_empty():
		out.append("event(EarlySpawned) GodotCSharp_AttachSceneAnimators(GodotScene gs, mut Animator.Animated anim)")
		out.append("{")
		for entry in anim_scenes:
			var ad: Dictionary = entry.desc
			out.append("    if (gs.scene == %d)" % int(entry.index))
			out.append("    {")
			out.append("        anim.controller = Animator.Controller.%s;" % str(ad.purr_name))
			if bool(ad.get("apply_root_motion", false)):
				out.append("        anim.applyRootMotion = true;")
			var spd := float(ad.get("speed", 1.0))
			if absf(spd - 1.0) > 0.00001:
				out.append("        anim.speed = %s;" % _fmt_float(spd))
			out.append("    }")
		out.append("}")
		out.append("")
	var uses_chunks := game_text.contains("Chunks.")
	var uses_visibility := uses_chunks or game_text.contains("Visibility")
	if (game_text.contains("Animator.") or not baked_animators.is_empty()) and game_text.contains("UnityEngine.MatchTime"):
		out.append("[After(UnityEngine.MatchTimeTicks), Before(Animator.AnimatorStages.Step)]")
		out.append("system GodotCSharp_ScaleAnimatorForTimeScale(UnityEngine.MatchTime clock, mut Animator.Clock animatorClock)")
		out.append("{")
		out.append("    animatorClock.timeScale = clock.timeScale;")
		out.append("}")
		out.append("")
	if uses_chunks and phys_mode == "3d":
		out.append("// Physics bodies carry Box3D.Body without Transform; include their Chunks.Viewer rows in Chunks.Streaming.wanted")
		out.append("[After(Chunks.Want)]")
		out.append("[Before(Chunks.Keep)]")
		out.append("system GodotCSharp_ChunksBodyViewers3D(mut Chunks.Streaming s, query (Chunks.Viewer viewer, Box3D.Body body, without Transform) viewers)")
		out.append("{")
		out.append("    foreach (var row in viewers)")
		out.append("        Chunks.WantAt(s, row.viewer, row.body.position);")
		out.append("}")
		out.append("")
	elif uses_chunks and phys_mode == "2d":
		out.append("// Physics bodies carry Box2D.Body without Transform; include their Chunks.Viewer rows in Chunks.Streaming.wanted")
		out.append("[After(Chunks.Want)]")
		out.append("[Before(Chunks.Keep)]")
		out.append("system GodotCSharp_ChunksBodyViewers2D(mut Chunks.Streaming s, query (Chunks.Viewer viewer, Box2D.Body body, without Transform) viewers)")
		out.append("{")
		out.append("    foreach (var row in viewers)")
		out.append("        Chunks.WantAt(s, row.viewer, float3(row.body.position.x, row.body.position.y, 0.0));")
		out.append("}")
		out.append("")
	out.append("[Embed] local event(PlayerJoined heard) PurrEmbed_CS_PlayerJoined() { }")
	out.append("[Embed] local event(verified PlayerJoined heard) PurrEmbed_CS_PlayerJoined_Verified() { }")
	out.append("[Embed] local event(PlayerLeft heard) PurrEmbed_CS_PlayerLeft() { }")
	out.append("[Embed] local event(verified PlayerLeft heard) PurrEmbed_CS_PlayerLeft_Verified() { }")
	if not uses_visibility:
		out.append("[Embed] local event(Spawned heard) PurrEmbed_CS_Spawned_GodotSource(with GodotSource) { }")
	out.append("[Embed] local event(Destroyed heard) PurrEmbed_CS_Destroyed_GodotSource(with GodotSource) { }")
	out.append("[Embed] local event(Shown heard) PurrEmbed_CS_Shown_GodotSource(with GodotSource) { }")
	out.append("[Embed] local event(Hidden heard) PurrEmbed_CS_Hidden_GodotSource(with GodotSource) { }")
	if not resolved_scenes.is_empty() or has_godot_scene:
		if not uses_visibility:
			out.append("[Embed] local event(Spawned heard) PurrEmbed_CS_Spawned_GodotScene(with GodotScene) { }")
		out.append("[Embed] local event(Destroyed heard) PurrEmbed_CS_Destroyed_GodotScene(with GodotScene) { }")
		out.append("[Embed] local event(Shown heard) PurrEmbed_CS_Shown_GodotScene(with GodotScene) { }")
		out.append("[Embed] local event(Hidden heard) PurrEmbed_CS_Hidden_GodotScene(with GodotScene) { }")
	const PKG_PREFIXES := ["Box3D.", "Box2D.", "Chunks.", "Animator.", "Navigation.", "BehaviorTrees.", "Godot."]
	for ev in heard_events:
		var ev_s := str(ev)
		# Game-declared events (even inside C# namespaces like MyGame.MyEvent) are delivered to the embed host
		# automatically; only built-in package events (e.g. Box3D.Contact) need an [Embed] hook.
		var is_pkg := false
		for pref in PKG_PREFIXES:
			if ev_s.begins_with(pref):
				is_pkg = true
				break
		if not is_pkg:
			continue
		var safe := ev_s.replace(".", "_")
		out.append("[Embed] local event(%s heard) PurrEmbed_CS_Heard_%s() { }" % [ev_s, safe])
		out.append("[Embed] local event(verified %s heard) PurrEmbed_CS_Verified_%s() { }" % [ev_s, safe])
	return "\n".join(out) + "\n"


static func _emit_cs_joint_3d(j: Dictionary, bodies: Dictionary, out: PackedStringArray) -> void:
	var d: Dictionary = j.get("joint", {})
	if d.is_empty() or d.get("flat", false):
		return
	var kinds := {"Pin": "SphericalJoint", "Hinge": "RevoluteJoint", "Slider": "PrismaticJoint", "ConeTwist": "SphericalJoint", "Weld": "WeldJoint"}
	if not kinds.has(str(d.get("kind", ""))):
		return
	var ends := []
	for end_key in [str(d.get("a", "")), str(d.get("b", ""))]:
		if end_key == "":
			ends.append({})
		elif bodies.has(end_key):
			ends.append(bodies[end_key])
		else:
			return
	if ends[0].is_empty() and ends[1].is_empty():
		return
	var at: Vector3 = d.position
	var turn: Quaternion = d.rotation
	var kind: String = kinds[d.kind]
	var settings := PackedStringArray()
	match d.kind:
		"Hinge":
			if d.get("limit", false):
				settings.append("enableLimit = true, lowerAngle = %s, upperAngle = %s" % [_fmt_float(d.lower), _fmt_float(d.upper)])
			if d.get("motor", false):
				settings.append("enableMotor = true, motorSpeed = %s, maxMotorTorque = %s" % [_fmt_float(d.speed), _fmt_float(d.torque)])
		"Slider":
			if float(d.get("lower", 0.0)) < float(d.get("upper", 0.0)):
				settings.append("enableLimit = true, lowerTranslation = %s, upperTranslation = %s" % [_fmt_float(d.lower), _fmt_float(d.upper)])
		"ConeTwist":
			turn = turn * Quaternion(Vector3.UP, -PI * 0.5)
			settings.append("enableConeLimit = true, coneAngle = %s" % _fmt_float(d.swing))
			if float(d.get("twist", PI)) < PI:
				settings.append("enableTwistLimit = true, lowerTwistAngle = %s, upperTwistAngle = %s" % [_fmt_float(-d.twist), _fmt_float(d.twist)])
	var names := []
	var frames := []
	for k in 2:
		var e: Dictionary = ends[k]
		if e.is_empty():
			var wname := "world_%s" % str(j.get("path", "j")).validate_node_name().replace("/", "_")
			out.append("    var %s = Spawn(Box3D.Body { type = Box3D.BodyType.Static, position = %s }); // %s's world" % [wname, _fmt_v3(at), j.get("path", "")])
			frames.append("anchor%s = float3(0.0, 0.0, 0.0), rotation%s = %s" % ["AB"[k], "AB"[k], _fmt_q(turn)])
			names.append(wname)
		else:
			var rot: Quaternion = e.node.rotation
			names.append(e.name)
			frames.append("anchor%s = %s, rotation%s = %s" % ["AB"[k], _fmt_v3(rot.inverse() * (at - (e.node.position as Vector3))), "AB"[k], _fmt_q(rot.inverse() * turn)])
	var joint := "Box3D.Joint { a = %s, b = %s, %s, %s%s }" % [names[0], names[1], frames[0], frames[1], ", collideConnected = true" if d.get("collide", false) else ""]
	var spec := ("Box3D.%s { %s }" % [kind, ", ".join(settings)]) if not settings.is_empty() else ("Box3D." + kind)
	var mparts := PackedStringArray()
	if float(d.get("break_force", 0.0)) > 0.0:
		mparts.append("breakForce = %s" % _fmt_float(float(d.break_force)))
	if float(d.get("break_torque", 0.0)) > 0.0:
		mparts.append("breakTorque = %s" % _fmt_float(float(d.break_torque)))
	var measured := (", Box3D.Measured { %s }" % ", ".join(mparts)) if not mparts.is_empty() else ""
	out.append("    Spawn(%s, %s%s); // %s" % [joint, spec, measured, j.get("path", "")])


static func _emit_cs_joint_2d(j: Dictionary, bodies: Dictionary, out: PackedStringArray) -> void:
	var d: Dictionary = j.get("joint", {})
	if d.is_empty() or not d.get("flat", false):
		return
	var kinds := {"Pin": "RevoluteJoint", "Groove": "WheelJoint", "DampedSpring": "DistanceJoint"}
	if not kinds.has(str(d.get("kind", ""))):
		return
	var ends := []
	for end_key in [str(d.get("a", "")), str(d.get("b", ""))]:
		if end_key == "":
			ends.append({})
		elif bodies.has(end_key):
			ends.append(bodies[end_key])
		else:
			return
	if ends[0].is_empty() and ends[1].is_empty():
		return
	var at: Vector2 = d.position
	var down: Vector2 = d.down
	var turn: float = float(d.angle)
	var anchors := [at, at]
	var kind: String = kinds[d.kind]
	var settings := PackedStringArray()
	match d.kind:
		"Pin":
			if d.get("limit", false):
				settings.append("enableLimit = true, lowerAngle = %s, upperAngle = %s" % [_fmt_float(d.lower), _fmt_float(d.upper)])
			if d.get("motor", false):
				settings.append("enableMotor = true, motorSpeed = %s, maxMotorTorque = 1e12" % _fmt_float(d.speed))
		"Groove":
			turn = down.angle()
			anchors[1] = at + down * float(d.offset)
			settings.append("enableSpring = false, enableLimit = true, lowerTranslation = 0.0, upperTranslation = %s" % _fmt_float(d.length))
		"DampedSpring":
			anchors[1] = at + down * float(d.length)
			var rest: float = float(d.rest) if float(d.rest) > 0.0 else float(d.length)
			var mass := 0.0
			var each := []
			for e in ends:
				var b: Dictionary = e.get("node", {}).get("body", {}) if not e.is_empty() else {}
				if str(b.get("type", "")) == "Dynamic":
					each.append(float(b.get("mass", 1.0)))
			if each.size() == 1:
				mass = each[0]
			elif each.size() == 2:
				mass = each[0] * each[1] / (each[0] + each[1])
			if mass <= 0.0 or float(d.stiffness) <= 0.0:
				return
			settings.append("length = %s, enableSpring = true, hertz = %s, dampingRatio = %s" % [
				_fmt_float(rest),
				_fmt_float(sqrt(float(d.stiffness) / mass) / TAU),
				_fmt_float(float(d.damping) / (2.0 * sqrt(float(d.stiffness) * mass)))])
	var names := []
	var frames := []
	for k in 2:
		var e: Dictionary = ends[k]
		var p: Vector2 = anchors[k]
		if e.is_empty():
			var wname := "world_%s" % str(j.get("path", "j")).validate_node_name().replace("/", "_")
			out.append("    var %s = Spawn(Box2D.Body { type = Box2D.BodyType.Static, position = float2(%s, %s) }); // %s's world" % [
				wname, _fmt_float(p.x), _fmt_float(p.y), j.get("path", "")])
			frames.append("anchor%s = float2(0.0, 0.0), angle%s = %s" % ["AB"[k], "AB"[k], _fmt_float(turn)])
			names.append(wname)
		else:
			var place: Vector2 = e.node.position_2d
			var angle: float = float(e.node.angle_2d)
			var rel: Vector2 = (p - place).rotated(-angle)
			names.append(e.name)
			frames.append("anchor%s = float2(%s, %s), angle%s = %s" % [
				"AB"[k], _fmt_float(rel.x), _fmt_float(rel.y), "AB"[k], _fmt_float(wrapf(turn - angle, -PI, PI))])
	var joint := "Box2D.Joint { a = %s, b = %s, %s, %s%s }" % [names[0], names[1], frames[0], frames[1], ", collideConnected = true" if d.get("collide", false) else ""]
	var spec := ("Box2D.%s { %s }" % [kind, ", ".join(settings)]) if not settings.is_empty() else ("Box2D." + kind)
	out.append("    Spawn(%s, %s); // %s" % [joint, spec, j.get("path", "")])


static func _character_3d(n: Dictionary) -> String:
	var c: Dictionary = n.body.get("character", {})
	var f := PackedStringArray()
	var vel: Vector3 = c.get("velocity", Vector3.ZERO)
	if vel != Vector3.ZERO:
		f.append("velocity = " + _fmt_v3(vel))
	f.append("up = " + _fmt_v3(c.get("up", Vector3.UP)))
	f.append("floorMaxAngle = " + _fmt_float(c.get("floor_max_angle", 0.785398)))
	var shapes: Array = n.body.get("shapes", [])
	if not shapes.is_empty():
		var s: Dictionary = shapes[0]
		match str(s.get("kind", "")):
			"Box":
				var sz: Vector3 = s.size
				f.append("radius = " + _fmt_float(maxf(sz.x, sz.z) * 0.5))
				f.append("height = " + _fmt_float(sz.y))
			"Sphere":
				var r: float = float(s.radius)
				f.append("radius = " + _fmt_float(r))
				f.append("height = " + _fmt_float(r * 2.0))
			"Capsule":
				f.append("radius = " + _fmt_float(s.radius))
				f.append("height = " + _fmt_float(s.height))
	return "GodotCharacter3D { %s }" % ", ".join(f)


static func _collision_filter_expr(box: String, b: Dictionary, all_bodies: Array) -> String:
	var layer := int(b.get("layer", 1)) & 0xFFFFFFFF
	var mask := int(b.get("mask", 1)) & 0xFFFFFFFF
	# Box3D/Box2D require both sides' masks to match; Godot collides (and Areas detect) when either side matches.
	for other in all_bodies:
		var olayer := int(other.get("layer", 1)) & 0xFFFFFFFF
		var omask := int(other.get("mask", 1)) & 0xFFFFFFFF
		if (layer & omask) != 0:
			mask |= olayer
	# Bit 62 lets QueryFilter { category = -1, mask = queryMask } hit any body even if its own collision_mask is 0.
	return "%s.CollisionFilter { category = 0x%x, mask = 0x%x }" % [box, layer, mask | (1 << 62)]


static func _body_components(n: Dictionary, all_bodies: Array = [], has_godot_layers: bool = false) -> PackedStringArray:
	var comps := PackedStringArray()
	var b: Dictionary = n.body
	if n.is_2d:
		var btype: String = "Kinematic" if b.type in ["Character", "Area"] else b.type
		var p2: Vector2 = n.position_2d
		var bp := PackedStringArray(["type = Box2D.BodyType." + btype, "position = float2(%s, %s)" % [_fmt_float(p2.x), _fmt_float(p2.y)]])
		if float(n.angle_2d) != 0.0:
			bp.append("angle = " + _fmt_float(n.angle_2d))
		if b.type == "Dynamic":
			if float(b.get("gravity_scale", 1.0)) != 1.0:
				bp.append("gravityScale = " + _fmt_float(b.gravity_scale))
			if float(b.get("linear_damp", 0.0)) != 0.0:
				bp.append("linearDamping = " + _fmt_float(b.linear_damp))
			if float(b.get("angular_damp", 0.0)) != 0.0:
				bp.append("angularDamping = " + _fmt_float(b.angular_damp))
			if b.get("lock_rotation", false):
				bp.append("fixedRotation = true")
		if b.get("rewind", false):
			bp.append("rewind = true")
		comps.append("Box2D.Body { %s }" % ", ".join(bp))
		comps.append(_collision_filter_expr("Box2D", b, all_bodies))
		if has_godot_layers:
			comps.append("GodotLayers { layer = 0x%x, mask = 0x%x }" % [int(b.get("layer", 1)) & 0xFFFFFFFF, int(b.get("mask", 1)) & 0xFFFFFFFF])
		for s2 in _shapes_2d(b):
			comps.append(s2)
		return comps

	var btype3: String = "Kinematic" if b.type in ["Character", "Area"] else b.type
	var bp3 := PackedStringArray(["type = Box3D.BodyType." + btype3, "position = " + _fmt_v3(n.position), "rotation = " + _fmt_q(n.rotation)])
	if b.get("rewind", false):
		bp3.append("rewind = true")
	if btype3 == "Dynamic":
		bp3.append("mass = " + _fmt_float(b.get("mass", 1.0)))
		if float(b.get("gravity_scale", 1.0)) != 1.0:
			bp3.append("gravityScale = " + _fmt_float(b.gravity_scale))
		if float(b.get("linear_damp", 0.0)) != 0.0:
			bp3.append("linearDamping = " + _fmt_float(b.linear_damp))
		if float(b.get("angular_damp", 0.0)) != 0.0:
			bp3.append("angularDamping = " + _fmt_float(b.angular_damp))
	comps.append("Box3D.Body { %s }" % ", ".join(bp3))
	if b.type == "Character":
		comps.append(_character_3d(n))
	var locks: Array = b.get("locks", [])
	if not locks.is_empty():
		var lp := PackedStringArray()
		for lk in locks:
			lp.append("%s = true" % lk)
		comps.append("Box3D.BodySettings { %s }" % ", ".join(lp))
	comps.append(_collision_filter_expr("Box3D", b, all_bodies))
	if has_godot_layers:
		comps.append("GodotLayers { layer = 0x%x, mask = 0x%x }" % [int(b.get("layer", 1)) & 0xFFFFFFFF, int(b.get("mask", 1)) & 0xFFFFFFFF])
	for s3 in _shapes_3d(b):
		comps.append(s3)
	return comps


static func _shapes_3d(b: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var seen_kind := {}
	var is_sensor := str(b.get("type", "")) == "Area"
	for s in b.get("shapes", []):
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var kind: String = str(s.get("kind", ""))
		if kind == "" or kind == "Unsupported" or seen_kind.has(kind):
			continue
		var parts := PackedStringArray()
		if kind == "Box":
			var sz: Vector3 = s.size * (s.get("scale", Vector3.ONE) as Vector3).abs()
			parts.append("size = " + _fmt_v3(sz))
		elif kind == "Sphere":
			var sc: Vector3 = (s.get("scale", Vector3.ONE) as Vector3).abs()
			parts.append("radius = " + _fmt_float(float(s.radius) * maxf(sc.x, maxf(sc.y, sc.z))))
		elif kind == "Capsule":
			var sc: Vector3 = (s.get("scale", Vector3.ONE) as Vector3).abs()
			parts.append("radius = " + _fmt_float(float(s.radius) * maxf(sc.x, sc.z)))
			parts.append("height = " + _fmt_float(float(s.height) * sc.y))
		else:
			continue
		var off: Vector3 = s.get("offset", Vector3.ZERO)
		if off != Vector3.ZERO:
			parts.append("offset = " + _fmt_v3(off))
		var q: Quaternion = s.get("rotation", Quaternion.IDENTITY)
		if not q.is_equal_approx(Quaternion.IDENTITY):
			parts.append("rotation = " + _fmt_q(q))
		if is_sensor:
			parts.append("sensor = true")
		if s.has("friction"):
			parts.append("friction = " + _fmt_float(s.friction))
		if s.has("bounce"):
			parts.append("bounce = " + _fmt_float(s.bounce))
		seen_kind[kind] = true
		out.append("Box3D.%s { %s }" % [kind, ", ".join(parts)])
	return out


static func _shapes_2d(b: Dictionary) -> PackedStringArray:
	return _shapes_2d_all(b).own


static func _shapes_2d_all(b: Dictionary) -> Dictionary:
	var own := PackedStringArray()
	var extra := PackedStringArray()
	var seen_kind := {}
	var is_sensor := str(b.get("type", "")) == "Area"
	for s in b.get("shapes", []):
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var kind: String = str(s.get("kind", ""))
		if kind == "" or kind == "Unsupported":
			continue
		var parts := PackedStringArray()
		if kind == "Box":
			var sz: Vector2 = s.size
			parts.append("size = float2(%s, %s)" % [_fmt_float(sz.x), _fmt_float(sz.y)])
		elif kind == "Circle":
			parts.append("radius = " + _fmt_float(s.radius))
		elif kind == "Capsule":
			if s.has("a") and s.has("b"):
				var va: Vector2 = s.a
				var vb: Vector2 = s.b
				parts.append("a = float2(%s, %s)" % [_fmt_float(va.x), _fmt_float(va.y)])
				parts.append("b = float2(%s, %s)" % [_fmt_float(vb.x), _fmt_float(vb.y)])
				parts.append("radius = " + _fmt_float(s.radius))
			else:
				parts.append("radius = " + _fmt_float(s.radius))
				parts.append("height = " + _fmt_float(s.height))
		elif kind == "Polygon":
			var pts := PackedStringArray()
			for p in s.get("points", []):
				var vp: Vector2 = p
				pts.append("float2(%s, %s)" % [_fmt_float(vp.x), _fmt_float(vp.y)])
			if pts.is_empty():
				continue
			parts.append("points = [%s]" % ", ".join(pts))
		elif kind == "Segment":
			var sa: Vector2 = s.a
			var sb: Vector2 = s.b
			parts.append("a = float2(%s, %s)" % [_fmt_float(sa.x), _fmt_float(sa.y)])
			parts.append("b = float2(%s, %s)" % [_fmt_float(sb.x), _fmt_float(sb.y)])
		else:
			continue
		var off: Vector2 = s.get("offset", Vector2.ZERO)
		if off != Vector2.ZERO and kind in ["Box", "Circle"]:
			parts.append("offset = float2(%s, %s)" % [_fmt_float(off.x), _fmt_float(off.y)])
		if s.has("friction"):
			parts.append("friction = " + _fmt_float(s.friction))
		if float(s.get("bounce", 0.0)) != 0.0:
			parts.append("bounce = " + _fmt_float(s.bounce))
		if is_sensor:
			parts.append("sensor = true")
		var comp_str := "Box2D.%s { %s }" % [kind, ", ".join(parts)]
		if seen_kind.has(kind):
			extra.append(comp_str)
		else:
			seen_kind[kind] = true
			own.append(comp_str)
	return {"own": own, "extra": extra}


static func _purr_literal(val, shape: int, shapes: Array = []) -> String:
	match typeof(val):
		TYPE_INT:
			if shape >= 0 and shape < shapes.size():
				var sd = shapes[shape]
				if sd is Dictionary and str(sd.get("form", "")) == "enum":
					var etype := str(sd.get("type", sd.get("enum", "")))
					if etype != "":
						return "%s(%d)" % [etype, int(val)]
			return str(val)
		TYPE_FLOAT:
			return _fmt_float(val)
		TYPE_BOOL:
			return "true" if val else "false"
		TYPE_VECTOR2:
			var v2: Vector2 = val
			return "float2(%s, %s)" % [_fmt_float(v2.x), _fmt_float(v2.y)]
		TYPE_VECTOR3:
			return _fmt_v3(val as Vector3)
		TYPE_QUATERNION:
			return _fmt_q(val as Quaternion)
		TYPE_STRING:
			var is_string := shape == -1
			if not is_string and shape >= 0 and shape < shapes.size():
				var sd = shapes[shape]
				if sd is Dictionary and str(sd.get("form", "")) == "string":
					is_string = true
			if is_string:
				return "\"" + str(val).replace("\\", "\\\\").replace("\"", "\\\"") + "\""
	return ""


static func _fmt_float(v: float) -> String:
	var s := str(v)
	if not ("." in s) and not ("e" in s) and not ("E" in s):
		s += ".0"
	return s


static func _fmt_v3(v: Vector3) -> String:
	return "float3(%s, %s, %s)" % [_fmt_float(v.x), _fmt_float(v.y), _fmt_float(v.z)]


static func _fmt_q(q: Quaternion) -> String:
	return "quaternion(%s, %s, %s, %s)" % [_fmt_float(q.x), _fmt_float(q.y), _fmt_float(q.z), _fmt_float(q.w)]


static func _hash31(text: String) -> int:
	var h: int = 2166136261
	for b in text.to_utf8_buffer():
		h = ((h ^ int(b)) * 16777619) & 0x7fffffff
	return h


func _parse_diagnostics(text: String, root: String) -> void:
	var re := RegEx.create_from_string("^(.+)\\((\\d+),(\\d+)\\):\\s+(error|warning|info)\\s+([A-Z]+\\d+):\\s+(.+)$")
	var root_norm := root.replace("\\", "/")
	if not root_norm.ends_with("/"):
		root_norm += "/"
	for line in text.split("\n", false):
		var m := re.search(line.strip_edges())
		if m == null:
			continue
		var path := m.get_string(1).replace("\\", "/")
		if path.begins_with(root_norm):
			path = "res://" + path.substr(root_norm.length())
		diagnostics.append({
			"file": path,
			"line": int(m.get_string(2)),
			"col": int(m.get_string(3)),
			"severity": m.get_string(4),
			"code": m.get_string(5),
			"message": m.get_string(6),
			"notes": [],
		})


static func _cs_event_types(game_text: String) -> Dictionary:
	var out := {}
	var re := RegEx.create_from_string("(?m)^\\s*event\\s+([A-Za-z_][A-Za-z0-9_.]*)\\s*\\{([^}]*)\\}")
	var fre := RegEx.create_from_string("(float|int|string)\\s+([A-Za-z_][A-Za-z0-9_]*)\\s*;")
	for m in re.search_all(game_text):
		var ename := m.get_string(1)
		var body := m.get_string(2)
		var flist := []
		for fm in fre.search_all(body):
			flist.append({"type": fm.get_string(1), "name": fm.get_string(2)})
		var short_name := ename.get_slice(".", ename.get_slice_count(".") - 1) if ename.contains(".") else ename
		out[ename] = {"purr_type": ename, "fields": flist}
		if short_name != ename and not out.has(short_name):
			out[short_name] = {"purr_type": ename, "fields": flist}
	return out


static func _cs_triggers_in_project() -> Dictionary:
	var out := {}
	var re := RegEx.create_from_string("SetTrigger\\s*\\(\\s*\"([^\"]+)\"\\s*\\)")
	for cs_path in find_scripts("res://"):
		var text := FileAccess.get_file_as_string(cs_path)
		for m in re.search_all(text):
			out[m.get_string(1)] = true
	return out
