## WebAssembly simulation bridge for Godot HTML5/Web exports: drives the `purr-game.js` WASM runtime
## (`window.Purr` + `purr_page_*` exports, built by `purr unity --web`) through `JavaScriptBridge`, matching the
## `PurrSimulation` GDExtension API that `PurrRunner` drives on desktop, Android, and iOS.
## notes/godot/export.md.
class_name PurrWebSimulation
extends Object

# <embed_api abi>
const EMBED_ABI := 59
# </embed_api>
const INPUT_BYTES := 724 # sizeof(purr_embed_input): 212 + 16 * 32
const TEXT_MAX := 32

const _JS_BRIDGE := """
(function () {
	if (window.__purrGodot) return true;
	var dec = new TextDecoder();
	var enc = new TextEncoder();
	function prog(standalone) {
		if (standalone) return window.Purr && window.Purr.workerExports;
		var p = window.Purr;
		var x = p && p.exports ? p.exports() : null;
		return x && x.purr_page_ready && x.purr_page_ready() ? x : null;
	}
	function memU8() {
		return new Uint8Array(window.Purr.memory().buffer);
	}
	function memDV() {
		return new DataView(window.Purr.memory().buffer);
	}
	function toB64(ptr, len) {
		if (!ptr || !len) return '';
		var bytes = memU8().slice(ptr, ptr + len);
		var chunks = [];
		for (var i = 0; i < bytes.length; i += 0x8000) {
			chunks.push(String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000)));
		}
		return btoa(chunks.join(''));
	}
	function fromB64(b64) {
		if (!b64) return new Uint8Array(0);
		var bin = atob(b64);
		var out = new Uint8Array(bin.length);
		for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
		return out;
	}
	function cstr(bytes, offset, cap) {
		var end = offset;
		var limit = offset + cap;
		while (end < limit && bytes[end] !== 0) end++;
		return dec.decode(bytes.slice(offset, end));
	}
	function copyIn(x, bytes) {
		if (!bytes || bytes.length === 0) return 0;
		var at = x.purr_page_buffer(bytes.length);
		if (!at) return 0;
		memU8().set(bytes, at);
		return at;
	}
	function copyStr(x, s) {
		if (!s) return 0;
		var encoded = enc.encode(s + '\\0');
		return copyIn(x, encoded);
	}
	window.__purrGodot = {
		started: false,
		nativeCall: function (id, count, input) {
			var x = window.Purr && window.Purr.nativeExports;
			if (!x || !x.purr_native_call) return null;
			var bytes = fromB64(input);
			var base = x.purr_page_buffer(bytes.length);
			if (!base) return null;
			var mem = new Uint8Array(x.memory.buffer, base, bytes.length);
			mem.set(bytes);
			var view = new DataView(mem.buffer, base, bytes.length);
			for (var i = 0; i < count; i++) {
				var offset = view.getUint32(i * 24, true);
				if (offset) view.setUint32(i * 24, base + offset, true);
			}
			if (x.purr_native_call(id, base, count) !== 1) return null;
			return mem.slice(count * 24);
		},
		start: function (argsJson, projectKey) {
			var p = window.Purr;
			if (this.started) return 'Purr: close the running Web simulation before opening another.';
			if (!p || !p.start || !p.exports) {
				return 'Purr: window.Purr is not loaded on this page: export the project with the Cheetah plugin enabled so purr-game.js is included before </head>.';
			}
			try {
				p.arguments = argsJson ? JSON.parse(argsJson) : [];
			} catch (e) {
				p.arguments = [];
			}
			if (p.reopen) p.reopen();
			p.projectKey = projectKey;
			this.started = true;
			p.start().catch(function () {});
			return '';
		},
		close: function () {
			if (this.started && window.Purr.dispose) window.Purr.dispose();
			this.started = false;
		},
		// A call of plain values (purr/embed.h's, by its name there), null while the page's program loads
		ask: function (name, values) {
			var x = prog();
			if (!x) return null;
			var answer = x['purr_page_' + name].apply(null, values);
			return answer === undefined ? 0 : answer;
		},
		ready: function () {
			return prog() !== null;
		},
		frame: function (inputB64, seconds, width, height) {
			var x = prog();
			if (!x) return 0.0;
			var inBytes = fromB64(inputB64);
			var inPtr = x.purr_page_input();
			if (inPtr && inBytes.length > 0) memU8().set(inBytes, inPtr);
			x.purr_page_frame_info(seconds, width, height);
			window.Purr.frame();
			return 0.0;
		},
		devConsole: function (line, mode) {
			var x = prog();
			if (!x || !x.purr_page_console) return '';
			var ptr = x.purr_page_console(copyStr(x, line || ' '), mode);
			return ptr ? cstr(memU8(), ptr, 16384) : '';
		},
		schema: function (standalone) {
			var x = prog(standalone);
			if (!x) return '';
			var ptr = x.purr_page_schema();
			var len = ptr ? x.purr_page_schema_size() : 0;
			if (!ptr || !len) return '';
			var bytes = memU8().slice(ptr, ptr + len);
			if (bytes.length > 0 && bytes[bytes.length - 1] === 0) bytes = bytes.subarray(0, bytes.length - 1);
			return dec.decode(bytes);
		},
		viewB64: function () {
			var x = prog();
			if (!x) return '';
			var ptr = x.purr_page_view();
			var len = ptr ? x.purr_page_view_size() : 0;
			return toB64(ptr, len);
		},
		statusJson: function () {
			var x = prog();
			if (!x) return '{}';
			var at = x.purr_page_status();
			if (!at) return '{}';
			var dv = memDV();
			var u8 = memU8();
			var sentLo = dv.getUint32(at + 40, true);
			var sentHi = dv.getUint32(at + 44, true);
			var recvLo = dv.getUint32(at + 48, true);
			var recvHi = dv.getUint32(at + 52, true);
			return JSON.stringify({
				state: dv.getUint32(at + 0, true),
				reason: dv.getUint32(at + 4, true),
				player: dv.getUint32(at + 8, true),
				ping_ms: dv.getUint32(at + 12, true),
				verified_tick: dv.getUint32(at + 16, true),
				predicted_tick: dv.getUint32(at + 20, true),
				delay_ticks: dv.getUint32(at + 24, true),
				resyncs: dv.getUint32(at + 28, true),
				world_resends: dv.getUint32(at + 32, true),
				repairs: dv.getUint32(at + 36, true),
				sent_bytes: sentHi * 4294967296 + sentLo,
				received_bytes: recvHi * 4294967296 + recvLo,
				server: u8[at + 56] !== 0,
				open: u8[at + 57] !== 0,
				consensus: u8[at + 58],
				room: cstr(u8, at + 60, 64),
				message: cstr(u8, at + 124, 256),
				quit: u8[at + 380] !== 0,
				disconnects: dv.getUint32(at + 384, true),
				again_ticks: dv.getUint32(at + 388, true)
			});
		},
		request: function (kind, text, number) {
			var x = prog();
			if (!x) return false;
			var ptr = text ? copyStr(x, text) : 0;
			if (text && !ptr) return false;
			return x.purr_page_request(kind, ptr, number) !== 0;
		},
		command: function (typeId, bLo, bHi, lLo, lHi, b64) {
			var x = prog();
			if (!x) return false;
			var bytes = fromB64(b64);
			var ptr = bytes.length ? copyIn(x, bytes) : 0;
			if (bytes.length && !ptr) return false;
			return x.purr_page_command(typeId, bLo >>> 0, bHi >>> 0, lLo >>> 0, lHi >>> 0, ptr, bytes.length) !== 0;
		},
		localValue: function (typeId, b64) {
			var x = prog();
			if (!x || !x.purr_page_local_value) return false;
			var bytes = fromB64(b64);
			var ptr = copyIn(x, bytes);
			if (!ptr && bytes.length > 0) return false;
			return x.purr_page_local_value(typeId, 0, 0, 0, 0, ptr, bytes.length) !== 0;
		},
		viewWant: function (b64, typesCount) {
			var x = prog();
			if (!x || !x.purr_page_view_want) return false;
			var bytes = fromB64(b64);
			var ptr = bytes.length ? copyIn(x, bytes) : 0;
			x.purr_page_view_want(ptr, ptr ? typesCount : 0, 0);
			return true;
		},
		authenticates: function (on) {
			var x = prog();
			if (!x) return false;
			x.purr_page_authenticates(on ? 1 : 0);
			return true;
		},
		prove: function (b64) {
			var x = prog();
			if (!x) return;
			var bytes = fromB64(b64);
			x.purr_page_prove(copyIn(x, bytes), bytes.length);
		},
		proveFailed: function (message) {
			var x = prog();
			if (x) x.purr_page_prove_failed(copyStr(x, message));
		},
		checkNext: function () {
			var x = prog();
			var id = x ? x.purr_page_check_next() : 0;
			return id ? id + ' ' + toB64(x.purr_page_check_proof(), x.purr_page_check_size()) : '';
		},
		checkAnswer: function (id, account, message) {
			var x = prog();
			if (!x) return false;
			// An account, or a message and no account: one of the two goes through the buffer
			if (!account) return x.purr_page_check_answer(id, 0, 0, copyStr(x, message)) !== 0;
			var bytes = enc.encode(account);
			return x.purr_page_check_answer(id, copyIn(x, bytes), bytes.length, 0) !== 0;
		},
		recordingB64: function () {
			var x = prog();
			if (!x || !x.purr_page_recording) return '';
			var ptr = x.purr_page_recording();
			var len = ptr ? x.purr_page_recording_size() : 0;
			return toB64(ptr, len);
		},
		replay: function (b64) {
			var x = prog();
			if (!x || !x.purr_page_replay) return false;
			var bytes = fromB64(b64);
			var ptr = bytes.length ? copyIn(x, bytes) : 0;
			return !!(ptr && x.purr_page_replay(ptr, bytes.length));
		},
		checkpointSaveB64: function () {
			var x = prog();
			if (!x || !x.purr_page_checkpoint_save) return '';
			var ptr = x.purr_page_checkpoint_save();
			var len = ptr && x.purr_page_checkpoint_size ? x.purr_page_checkpoint_size() : 0;
			return toB64(ptr, len);
		},
		checkpointLoad: function (b64) {
			var x = prog();
			if (!x || !x.purr_page_checkpoint_load) return false;
			var bytes = fromB64(b64);
			var ptr = bytes.length ? copyIn(x, bytes) : 0;
			return !!(ptr && x.purr_page_checkpoint_load(ptr, bytes.length));
		},
		travelB64: function () {
			var x = prog();
			return x ? toB64(x.purr_page_travel(), 336) : '';
		},
		inspectB64: function () {
			var x = prog();
			if (!x || !x.purr_page_inspect) return '';
			var ptr = x.purr_page_inspect();
			var len = ptr ? x.purr_page_inspect_size() : 0;
			return toB64(ptr, len);
		},
		work: function (standalone, worker, priority, b64) {
			var x = prog(standalone);
			if (!x || !x.purr_page_work) return '';
			var bytes = fromB64(b64);
			var at = bytes.length ? copyIn(x, bytes) : 0;
			if (bytes.length && !at) return '';
			var low = x.purr_page_work(worker, priority, at, bytes.length) >>> 0;
			var high = x.purr_page_work_high() >>> 0;
			return low || high ? low + ':' + high : '';
		},
		workNext: function (standalone) {
			var x = prog(standalone);
			if (!x || !x.purr_page_work_next) return '';
			var low = x.purr_page_work_next() >>> 0;
			var high = x.purr_page_work_high() >>> 0;
			return low || high ? low + ':' + high : '';
		},
		workResult: function (standalone, low, high) {
			var x = prog(standalone);
			if (!x || !x.purr_page_work_result) return '0:';
			var state = x.purr_page_work_result(low, high) >>> 0;
			var ptr = state === 2 ? x.purr_page_work_result_bytes() : 0;
			var len = ptr ? x.purr_page_work_result_size() : 0;
			return state + ':' + toB64(ptr, len);
		},
		workEnd: function (standalone, low, high) {
			var x = prog(standalone);
			if (x && x.purr_page_work_end) x.purr_page_work_end(low, high);
		},
		workPriority: function (standalone, low, high, priority) {
			var x = prog(standalone);
			if (x && x.purr_page_work_priority) x.purr_page_work_priority(low, high, priority);
		}
	};
	return true;
})();
"""

var _running := false
var _error := ""
var _folder := ""
var _bridge_ready := false
var _input := PackedByteArray()
var _schema: PurrSchema = null
var _schema_text := ""
var _watched_names := PackedStringArray()
var _wanted_names := PackedStringArray()
var _want_all := true
var _want_dirty := false
var _authenticates := false   # The program is asked to once it's there
var _authenticates_dirty := false

# Shown entity slot table for GDScript view_step diffing on web (data-only entities hold no slot).
var _slots := {}          # "birth:lineage" -> int slot
var _free_slots: Array[int] = []
var _next_slot := 0
var _live_keys := {}      # "birth:lineage" -> true (only shown entities)
var _slot_pres := {}      # slot -> [source_node, scene_id, part_node, part_root_key]
var _seen_levels := {}    # "birth:lineage" -> source_node (<= -2)
var _prev_owners := {}    # slot -> int player
var _slot_parent := {}    # slot -> int parent_slot (-1 when none)
var _prev_places := {}    # slot -> where the match last had it, as [11], [13] or [15] give it
var _prev_wheels := {}    # slot -> the bytes of its wheel's place and turn
var _prev_fields := {}    # slot -> what _push_changes keeps of its watched components
var _prev_singletons := {} # ...and of the watched singletons


func _init() -> void:
	_input.resize(INPUT_BYTES)
	_input.fill(0)


func _ensure_bridge() -> bool:
	if _bridge_ready:
		return true
	if not OS.has_feature("web"):
		_error = "Purr: PurrWebSimulation only works in a web export."
		return false
	JavaScriptBridge.eval(_JS_BRIDGE, true)
	_bridge_ready = true
	return true


# WebAssembly has its own memory. Pass one flat frame, with offsets relative to the frame's start.
func native_call(_path: String, id: int, result: int, values: Array) -> Array:
	if not _ensure_bridge() or values.size() > 8:
		return []
	var count := values.size() + 1
	var slots := count * 24
	var frame := PackedByteArray()
	frame.resize(slots + count * 4)
	frame.fill(0)
	var offsets := PackedInt32Array()
	for i in range(count):
		var value: Variant = values[i - 1] if i else null
		var kind := typeof(value) if i else result
		var offset := slots + i * 4
		var length := -1
		var shape := 0
		match kind:
			TYPE_NIL:
				if i != 0:
					return []
				continue
			TYPE_FLOAT:
				shape = 5
				if i:
					frame.encode_float(offset, value)
			TYPE_INT, TYPE_BOOL:
				shape = 1 if kind == TYPE_BOOL else 3
				if i:
					frame.encode_s32(offset, int(value))
			TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_INT32_ARRAY:
				if not i:
					return []
				shape = 5 if kind == TYPE_PACKED_FLOAT32_ARRAY else 3
				length = value.size()
				offset = frame.size()
				for j in range(i - 1):
					if is_same(values[j], value):
						offset = offsets[j] + slots
						break
				if offset == frame.size():
					if offset + length * 4 > 64 * 1024 * 1024:
						return []
					frame.append_array(value.to_byte_array())
			_:
				return []
		frame.encode_u32(i * 24, offset)
		frame.encode_s32(i * 24 + 8, length)
		frame.encode_u32(i * 24 + 12, 1 if shape == 1 else 4)
		frame.encode_u32(i * 24 + 16, shape)
		if i:
			offsets.append(offset - slots)
	var output: Variant = JavaScriptBridge.eval("window.__purrGodot.nativeCall(%d,%d,'%s')" % [id, count, Marshalls.raw_to_base64(frame)], true)
	if not output is PackedByteArray or output.size() != frame.size() - slots:
		return []
	for i in range(values.size()):
		var xs: Variant = values[i]
		if xs is PackedFloat32Array or xs is PackedInt32Array:
			var bytes: PackedByteArray = output.slice(offsets[i], offsets[i] + xs.size() * 4)
			xs.clear()
			if xs is PackedFloat32Array:
				xs.append_array(bytes.to_float32_array())
			else:
				xs.append_array(bytes.to_int32_array())
	match result:
		TYPE_FLOAT: return [output.decode_float(0)]
		TYPE_INT: return [output.decode_s32(0)]
		TYPE_BOOL: return [output[0] != 0]
	return [null]


var _standalone := false


func open_workers(_folder_path: String, _path: String) -> bool:
	if _running or not _ensure_bridge():
		return false
	_standalone = bool(JavaScriptBridge.eval("!!(window.Purr && window.Purr.workerExports && window.Purr.workerExports.purr_page_workers_create())", true))
	_running = _standalone
	return _running


func workers_frame() -> void:
	JavaScriptBridge.eval("window.Purr.workerExports.purr_page_workers_frame()", true)


func open(build_folder: String, arguments: PackedStringArray, _tick_rate: int, project_key: String) -> bool:
	if _running:
		_error = "Purr: this PurrWebSimulation is already running a game. Call close() first."
		return false
	if not _ensure_bridge():
		return false
	_folder = build_folder
	_error = ""
	var args_arr: Array = []
	for a in arguments:
		args_arr.append(a)
	var js := "window.__purrGodot.start(%s, %s)" % [JSON.stringify(JSON.stringify(args_arr)), JSON.stringify(project_key)]
	var err := str(JavaScriptBridge.eval(js, true))
	if err != "":
		_error = err
		return false
	_running = true
	_input.fill(0)
	_reset_diff()
	# Preload schema.json bundled into res://.purr-export/ when available while WASM finishes compiling
	var bundled_schema := build_folder.path_join("schema.json")
	if FileAccess.file_exists(bundled_schema):
		_schema_text = FileAccess.get_file_as_string(bundled_schema)
		_schema = PurrSchema.parse(_schema_text)
	return true


func start(build_folder := "res://.purr-export", arguments := PackedStringArray(), tick_rate := 0, project_key := "") -> bool:
	return open(build_folder, arguments, tick_rate, project_key)


func close() -> void:
	if _running and _bridge_ready:
		JavaScriptBridge.eval("window.Purr.workerExports.purr_page_workers_destroy()" if _standalone else "window.__purrGodot.close()", true)
	_standalone = false
	_running = false
	_schema = null
	_schema_text = ""
	_reset_diff()


func stop() -> void:
	close()


func is_running() -> bool:
	return _running


func exported() -> bool:
	return true


func abi() -> int:
	return EMBED_ABI


func last_error() -> String:
	return _error


func dev_console(line: String, mode: int) -> String:
	if not _running or not _bridge_ready:
		return ""
	return str(JavaScriptBridge.eval("window.__purrGodot.devConsole(%s, %d)" % [JSON.stringify(line), mode], true))


func schema() -> String:
	if _running and _bridge_ready:
		var live := str(JavaScriptBridge.eval("window.__purrGodot.schema(%s)" % _standalone, true))
		if live != "":
			if live != _schema_text:
				_schema_text = live
				_schema = PurrSchema.parse(_schema_text)
				_want_dirty = true
			return _schema_text
	return _schema_text


func frame(seconds: float, width: float, height: float) -> float:
	if not _running or not _bridge_ready:
		return 0.0
	if _want_dirty:
		_push_view_want()
	if _authenticates_dirty and bool(JavaScriptBridge.eval("window.__purrGodot.authenticates(%s)" % ("true" if _authenticates else "false"), true)):
		_authenticates_dirty = false
	for name in _kept.keys():
		if _ask(name, _kept[name]) != null:
			_kept.erase(name)
	var b64 := Marshalls.raw_to_base64(_input)
	var js := "window.__purrGodot.frame(%s, %s, %s, %s)" % [JSON.stringify(b64), str(seconds), str(width), str(height)]
	JavaScriptBridge.eval(js, true)
	# Clear one-frame deltas: wheel, mouse movement, text, touch
	_input.encode_float(24, 0.0)
	_input.encode_float(28, 0.0)
	_input.encode_float(32, 0.0)
	_input.encode_float(36, 0.0)
	_input.encode_u32(76, 0)
	_input.encode_u32(208, 0)
	return 0.0


func status() -> Dictionary:
	if not _running or not _bridge_ready:
		return {}
	var raw := str(JavaScriptBridge.eval("window.__purrGodot.statusJson()", true))
	var parsed = JSON.parse_string(raw)
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func view() -> PackedByteArray:
	if not _running or not _bridge_ready:
		return PackedByteArray()
	var b64 := str(JavaScriptBridge.eval("window.__purrGodot.viewB64()", true))
	return Marshalls.base64_to_raw(b64) if b64 != "" else PackedByteArray()


func packet() -> PackedByteArray:
	return view()


func take_log() -> Array:
	return []


func view_want(bits: PackedInt64Array) -> bool:
	if not _running or not _bridge_ready:
		return false
	if bits.is_empty():
		JavaScriptBridge.eval("window.__purrGodot.viewWant('', 0)", true)
		return true
	var bytes := PackedByteArray()
	bytes.resize(bits.size() * 8)
	for i in bits.size():
		bytes.encode_s64(i * 8, bits[i])
	var types_count := _schema.types.size() if _schema != null else bits.size() * 64
	var b64 := Marshalls.raw_to_base64(bytes)
	var js := "window.__purrGodot.viewWant(%s, %d)" % [JSON.stringify(b64), types_count]
	return bool(JavaScriptBridge.eval(js, true))


func configure_view(wanted_names: PackedStringArray, watched_names: PackedStringArray, want_all: bool) -> bool:
	_wanted_names = wanted_names
	_watched_names = watched_names
	_want_all = want_all
	_want_dirty = true
	if _running and _bridge_ready:
		_push_view_want()
	return true


func authenticates(on: bool) -> void:
	_authenticates = on
	_authenticates_dirty = true


func proof_wanted() -> bool:
	return _running and _bridge_ready and _authenticates and _ask("proof_wanted") == 1


func prove(proof: PackedByteArray) -> void:
	JavaScriptBridge.eval("window.__purrGodot.prove(%s)" % JSON.stringify(Marshalls.raw_to_base64(proof)), true)


func prove_failed(message: String) -> void:
	JavaScriptBridge.eval("window.__purrGodot.proveFailed(%s)" % JSON.stringify(message), true)


func check_next() -> Array:
	if not _running or not _bridge_ready or not _authenticates:
		return []
	var said := str(JavaScriptBridge.eval("window.__purrGodot.checkNext()", true))
	if said == "":
		return []
	var parts := said.split(" ")
	return [int(parts[0]), Marshalls.base64_to_raw(parts[1])]


func check_answer(id: int, account: String, message: String) -> bool:
	return bool(JavaScriptBridge.eval("window.__purrGodot.checkAnswer(%d, %s, %s)" % [id, JSON.stringify(account), JSON.stringify(message)], true))


func _push_view_want() -> void:
	if _schema == null:
		return
	if not bool(JavaScriptBridge.eval("window.__purrGodot.ready()", true)):
		return
	_want_dirty = false
	view_want(PackedInt64Array() if _want_all else _wanted_bits())


# A bit for each type the packet is to have, by its place
func _wanted_bits() -> PackedInt64Array:
	var type_count := _schema.types.size()
	var bits := PackedInt64Array()
	bits.resize((type_count + 63) >> 6)
	bits.fill(0)
	var names := {}
	for tname in _wanted_names + _watched_names:
		names[tname] = true
	for i in type_count:
		var t: Dictionary = _schema.types[i]
		var tname: String = t.get("name", "")
		# What the runner reads in every game: the classes' statics, the match's clock, and each signal and view sent
		if names.has(tname) or (t.kind == "singleton" and _is_watched_singleton(tname)) \
				or (t.kind == "event" and (tname.begins_with("Godot.Signals.") or tname.begins_with("Godot.Views."))):
			bits[i >> 6] |= 1 << (i & 63)
			var local := int(t.get("local", -1))
			if local >= 0:
				bits[local >> 6] |= 1 << (local & 63)
	return bits


static func _is_watched_singleton(tname: String) -> bool:
	return tname.ends_with("Statics") or tname == "Godot.MatchTime" or tname == "UnityEngine.MatchTime"


# What view_step reads of every entity shown, watched or not
const _PLACED := {"GodotSource": true, "GodotScene": true, "GodotPart": true, "Owner": true, "Box3D.Body": true,
	"Box2D.Body": true, "Transform": true, "GodotWheel": true, "Animator.Animated": true}


# The fields of the watched value at `at` that aren't what they were, each [lead..., name, value] in `out`. `was` has what
# tells them (PurrSchema._told_by) by the type's place, and the field's, and is made what it is now.
func _push_changes(raw: PackedByteArray, at: int, place: int, pkt: PurrPacket, was: Dictionary, lead: Array, out: Array) -> void:
	var t := _schema.type_at(place)
	var row := raw.slice(at, at + int(t.size))
	var told_by := _schema._told_by(t)
	var had = was.get(place)
	var stands: bool = had == row
	if stands and t.whole:
		return
	was[place] = row
	var number := place
	for told: Array in told_by:
		number += 1 << 20
		var f: Dictionary = told[0]
		var value = null
		var offset := int(f.offset)
		match told[2]:
			PurrSchema.BY_VALUE:
				var end := offset + int(f.size)
				if stands or (had != null and had.slice(offset, end) == row.slice(offset, end)):
					continue
			PurrSchema.BY_ENTRY:
				var entry := pkt._entry(row.decode_u32(offset))
				if was.get(number) == entry:
					continue
				was[number] = entry
			PurrSchema.BY_PARTS:
				value = _schema._field(row, offset, f, pkt, PurrSchema.WHOLE | PurrSchema.OWN)
				var parts := var_to_bytes(value)
				if was.get(number) == parts:
					continue
				was[number] = parts
		out.append_array(lead)
		out.append(told[1])
		out.append(value if value != null else _schema._field(row, offset, f, pkt, PurrSchema.WHOLE | PurrSchema.OWN))


func view_step() -> Array:
	var out: Array = []
	out.resize(27)
	if not _running:
		out[0] = false
		return out
	if _schema == null:
		schema()
	var st := status()
	var me := int(st.get("player", 0))
	var want_quit := bool(st.get("quit", false))
	out[23] = int(st.get("disconnects", 0))
	out[24] = int(st.get("state", 0)) != 0 and not st.get("server", false)
	var raw := view()
	if raw.is_empty() or _schema == null:
		out[0] = true
		out[1] = false
		out[2] = 0
		out[3] = 0
		out[4] = 0.0
		out[5] = false
		out[6] = me
		out[7] = want_quit
		return out
	var pkt := PurrPacket.read(raw, _schema, _PLACED)
	if pkt.error != "":
		_error = pkt.error
		out[0] = false
		return out
	out[0] = true
	out[1] = true
	out[2] = pkt.tick
	out[3] = pkt.verified_tick
	out[4] = pkt.alpha
	out[5] = pkt.in_match
	out[6] = me
	out[7] = want_quit

	var current_shown := {}   # key -> true (only entities with an active shown presentation)
	var current_levels := {}  # key -> source_node (<= -2)
	var spawned_items: Array = []  # [ent, key, pres]
	var shown_rows: Array = []     # [idx, slot, ent]
	var row_slots := PackedInt32Array()
	row_slots.resize(pkt.entities.size())
	row_slots.fill(-1)
	var gone_slots := PackedInt32Array()
	var gone_keys: Array[String] = []

	for idx in pkt.entities.size():
		var ent: Dictionary = pkt.entities[idx]
		var comps: Dictionary = ent.components
		if not (comps.has("GodotSource") or comps.has("GodotScene") or comps.has("GodotPart")):
			continue
		var pres := _presentation_of(comps)
		var shown: bool = pres[0]
		var level_marker: bool = pres[1]
		if not shown and not level_marker:
			continue
		var key := "%d:%d" % [int(ent.birth), int(ent.lineage)]
		if level_marker:
			current_levels[key] = pres[2]
			if int(_seen_levels.get(key, 0)) != pres[2]:
				spawned_items.append([ent, key, pres])
			continue
		current_shown[key] = true
		var sig := [pres[2], pres[3], pres[4], pres[5]]
		if not _live_keys.has(key):
			var slot := _alloc_slot(key)
			row_slots[idx] = slot
			_slot_pres[slot] = sig
			spawned_items.append([ent, key, pres])
			shown_rows.append([idx, slot, ent])
		else:
			var slot := int(_slots.get(key, -1))
			row_slots[idx] = slot
			if _slot_pres.get(slot) != sig:
				gone_slots.append(slot)
				_slot_pres[slot] = sig
				_slot_parent.erase(slot)
				_prev_fields.erase(slot)
				_prev_places.erase(slot)
				_prev_wheels.erase(slot)
				spawned_items.append([ent, key, pres])
			shown_rows.append([idx, slot, ent])

	for prev_key in _live_keys:
		if not current_shown.has(prev_key):
			var s := int(_slots.get(prev_key, -1))
			if s >= 0:
				gone_slots.append(s)
			gone_keys.append(str(prev_key))

	var spawned_buf := PackedInt64Array()
	for pass_idx in 2:
		for item in spawned_items:
			var ent: Dictionary = item[0]
			var key: String = item[1]
			var pres: Array = item[2]
			var level_marker: bool = pres[1]
			var part_node: int = pres[4]
			if (part_node >= 0) != (pass_idx == 1):
				continue
			var slot := -1 if level_marker else int(_slots.get(key, -1))
			if not level_marker and slot < 0:
				continue
			var source_node: int = pres[2]
			var scene_id: int = pres[3]
			var part_root_slot := -1
			if part_node >= 0:
				var root_key: String = pres[5]
				if current_shown.has(root_key):
					part_root_slot = int(_slots.get(root_key, -1))
			var comps: Dictionary = ent.components
			var owner_player := 0
			if not level_marker and comps.has("Owner"):
				owner_player = int((comps["Owner"] as Dictionary).get("player", 0))
			spawned_buf.append(slot)
			spawned_buf.append(int(ent.birth))
			spawned_buf.append(int(ent.lineage))
			spawned_buf.append(source_node)
			spawned_buf.append(scene_id)
			spawned_buf.append(part_node)
			spawned_buf.append(part_root_slot)
			spawned_buf.append(owner_player)
			if slot >= 0:
				_prev_owners[slot] = owner_player

	var b3_s := PackedInt32Array()
	var b3_v := PackedFloat32Array()
	var b2_s := PackedInt32Array()
	var b2_v := PackedFloat32Array()
	var tr_s := PackedInt32Array()
	var tr_v := PackedFloat32Array()
	var wh_s := PackedInt32Array()
	var wh_v := PackedFloat32Array()
	var own_changes := PackedInt32Array()
	var parent_changes := PackedInt32Array()
	var field_changes: Array = []
	var poses: Array = []

	for row_info in shown_rows:
		var idx: int = row_info[0]
		var slot: int = row_info[1]
		var p_row: int = int(pkt.entities[idx].parent)
		var p_slot := row_slots[p_row] if p_row != PurrPacket.NONE and p_row >= 0 and p_row < row_slots.size() else -1
		if int(_slot_parent.get(slot, -1)) != p_slot:
			_slot_parent[slot] = p_slot
			_prev_places.erase(slot) # Its place is by another node from here
			parent_changes.append(slot)
			parent_changes.append(p_slot)

	for row_info in shown_rows:
		var slot: int = row_info[1]
		var ent: Dictionary = row_info[2]
		var comps: Dictionary = ent.components
		if comps.has("Animator.Animated"):
			var animated: Dictionary = comps["Animator.Animated"]
			var pose: PackedByteArray = animated.get("pose", PackedByteArray())
			var names: PackedByteArray = animated.get("boneNames", PackedByteArray())
			if pose.size() >= 4 and names.size() >= 4:
				var tracks := pkt._entry(pose.decode_u32(0))
				var handles := pkt._entry(names.decode_u32(0))
				if not tracks.is_empty() and tracks.size() % 40 == 0 and handles.size() * 5 == tracks.size():
					var bones := []
					for offset in range(0, handles.size(), 8):
						bones.append(pkt._entry(handles.decode_u32(offset)).get_string_from_utf8())
					poses.append(slot)
					poses.append(bones)
					poses.append(tracks.to_float32_array())
		# Its place, where the match has another than it last had: one that code outside the simulation set stands till then
		if comps.has("Box3D.Body"):
			var b3: Dictionary = comps["Box3D.Body"]
			var p: Vector3 = b3.get("position", Vector3.ZERO)
			var r: Quaternion = b3.get("rotation", Quaternion.IDENTITY)
			var at := PackedFloat32Array([p.x, p.y, p.z, r.x, r.y, r.z, r.w])
			if _prev_places.get(slot) != at:
				_prev_places[slot] = at
				b3_s.append(slot)
				b3_v.append_array(at)
		elif comps.has("Box2D.Body"):
			var b2: Dictionary = comps["Box2D.Body"]
			var p2: Vector2 = b2.get("position", Vector2.ZERO)
			var at := PackedFloat32Array([p2.x, p2.y, float(b2.get("angle", 0.0))])
			if _prev_places.get(slot) != at:
				_prev_places[slot] = at
				b2_s.append(slot)
				b2_v.append_array(at)
		elif comps.has("Transform"):
			var tr: Dictionary = comps["Transform"]
			var tp: Vector3 = tr.get("localPosition", Vector3.ZERO)
			var tq: Quaternion = tr.get("localRotation", Quaternion.IDENTITY)
			var ts: Vector3 = tr.get("localScale", Vector3.ONE)
			var at := PackedFloat32Array([tp.x, tp.y, tp.z, tq.x, tq.y, tq.z, tq.w, ts.x, ts.y, ts.z])
			if _prev_places.get(slot) != at:
				_prev_places[slot] = at
				tr_s.append(slot)
				tr_v.append_array(at)

		var cur_own := int((comps["Owner"] as Dictionary).get("player", 0)) if comps.has("Owner") else 0
		if int(_prev_owners.get(slot, 0)) != cur_own:
			_prev_owners[slot] = cur_own
			own_changes.append(slot)
			own_changes.append(cur_own)

		# Each VehicleWheel3D on its body, as GodotWheel's view left it
		var wheel: Dictionary = comps.get("GodotWheel", {})
		if wheel.has("position") and wheel.has("rotation"):
			var wp: Vector3 = wheel.position
			var wr: Quaternion = wheel.rotation
			var stands := PackedFloat32Array([wp.x, wp.y, wp.z, wr.x, wr.y, wr.z, wr.w])
			if _prev_wheels.get(slot) != stands:
				_prev_wheels[slot] = stands
				wh_s.append(slot)
				wh_v.append_array(stands)

	var singleton_changes: Array = []
	var watched_map := {}
	for w in _watched_names:
		watched_map[w] = true
	for section: Array in pkt._sections:
		var place: int = section[1]
		var kind: int = section[0]
		var cname := PurrPacket._owner_name(_schema, _schema.type_at(place), kind)
		if kind == PurrPacket.SINGLETON or kind == PurrPacket.SINGLETON_LOCAL:
			if _is_watched_singleton(cname):
				_push_changes(raw, section[4], place, pkt, _prev_singletons, [cname], singleton_changes)
		elif watched_map.has(cname):
			var watched := StringName(cname)
			for r: int in section[2]:
				var row := raw.decode_u32(section[3] + r * 4)
				var slot := row_slots[row] if row < row_slots.size() else -1
				if slot >= 0:
					if not _prev_fields.has(slot):
						_prev_fields[slot] = {}
					_push_changes(raw, section[4] + r * section[5], place, pkt, _prev_fields[slot], [slot, watched], field_changes)

	var events_out: Array = []
	for ev in pkt.events:
		var ename := str(ev.name)
		var eb := int(ev.birth)
		var el := int(ev.lineage)
		var has_target := eb != 0 or el != 0
		var tslot := int(_slots.get("%d:%d" % [eb, el], -1)) if has_target else -1
		if has_target and tslot < 0 and not (ename.begins_with("Godot.Views.") or ename.begins_with("PurrShown_")
				or ename.begins_with("PurrShownVerified_") or ename.begins_with("Changed<")):
			continue
		events_out.append(ename)
		events_out.append(int(ev.flags))
		events_out.append(int(ev.tick))
		events_out.append(eb)
		events_out.append(el)
		events_out.append(tslot)
		events_out.append(ev.fields)

	# Retire gone shown entities after resolving events (so Destroyed hears its target_slot)
	for gk in gone_keys:
		var gs := int(_slots.get(gk, -1))
		_slots.erase(gk)
		_live_keys.erase(gk)
		if gs >= 0:
			_slot_pres.erase(gs)
			_prev_owners.erase(gs)
			_slot_parent.erase(gs)
			_prev_fields.erase(gs)
			_prev_places.erase(gs)
			_prev_wheels.erase(gs)
			_free_slots.append(gs)
	for ck in current_shown:
		_live_keys[ck] = true
	_seen_levels = current_levels

	if not gone_slots.is_empty():
		out[8] = gone_slots
	if not spawned_buf.is_empty():
		out[9] = spawned_buf
	if not b3_s.is_empty():
		out[10] = b3_s
		out[11] = b3_v
	if not b2_s.is_empty():
		out[12] = b2_s
		out[13] = b2_v
	if not tr_s.is_empty():
		out[14] = tr_s
		out[15] = tr_v
	if not own_changes.is_empty():
		out[16] = own_changes
	if not field_changes.is_empty():
		out[17] = field_changes
	if not events_out.is_empty():
		out[18] = events_out
	if not singleton_changes.is_empty():
		out[20] = singleton_changes
	if not poses.is_empty():
		out[21] = poses
	if not parent_changes.is_empty():
		out[22] = parent_changes
	if not wh_s.is_empty():
		out[25] = wh_s
		out[26] = wh_v
	return out


func request(kind: int, text: String, number: int) -> bool:
	if not _running or not _bridge_ready:
		_error = "Purr: request() needs a running game. Call open() first."
		return false
	var js := "window.__purrGodot.request(%d, %s, %d)" % [kind, JSON.stringify(text), number]
	var ok := bool(JavaScriptBridge.eval(js, true))
	if not ok:
		_error = "Purr: the game refused request kind %d (text \"%s\", number %d)." % [kind, text, number]
	return ok


func command(type_id: int, birth: int, lineage: int, value: PackedByteArray) -> bool:
	if not _running or not _bridge_ready:
		_error = "Purr: command() needs a running game. Call open() first."
		return false
	var b_lo := birth & 0xFFFFFFFF
	var b_hi := (birth >> 32) & 0xFFFFFFFF
	var l_lo := lineage & 0xFFFFFFFF
	var l_hi := (lineage >> 32) & 0xFFFFFFFF
	var b64 := Marshalls.raw_to_base64(value) if not value.is_empty() else ""
	var js := "window.__purrGodot.command(%d, %d, %d, %d, %d, %s)" % [type_id, b_lo, b_hi, l_lo, l_hi, JSON.stringify(b64)]
	var ok := bool(JavaScriptBridge.eval(js, true))
	if not ok:
		_error = "Purr: the game refused command type %d (%d bytes)." % [type_id, value.size()]
	return ok


func send_command(cmd_name: String, birth: int, lineage: int, values: Array) -> bool:
	if _schema == null:
		schema()
	if _schema == null:
		_error = "Purr: can't send command `%s` yet. The game is still starting." % cmd_name
		return false
	var type_id := _schema.type_named(cmd_name)
	if type_id < 0:
		_error = "Purr: unknown command `%s`." % cmd_name
		return false
	var t := _schema.type_at(type_id)
	var encoded := _schema.encode(t, values)
	if encoded.error != "":
		_error = "Purr: command `%s`: %s" % [cmd_name, encoded.error]
		return false
	return command(type_id, birth, lineage, encoded.bytes as PackedByteArray)


## The player's input a script sets, by its name and its fields, as PurrSimulation has it: 0 set, 1 the game is still
## starting, 2 refused, and last_error says why. A field `fields` hasn't keeps its default (the camera's, which the
## game's own Sample fills)
func set_input(input_name: String, fields: Dictionary) -> int:
	if _schema == null:
		schema()
	if _schema == null or not _running or not _bridge_ready:
		return 1
	var own := _schema.type_at(_schema.input) if _schema.input >= 0 else {}
	if own.get("name", "") != input_name:
		_error = ("Purr: %s isn't this game's input, so setting it did nothing. The game's input is %s: pass that, or build the game again if you just renamed it." % [input_name, own.name]) if not own.is_empty() \
			else "Purr: %s isn't in the running game as its input, so setting it did nothing. Take it as a parameter of a simulated function that runs each tick and build the game again." % input_name
		return 2
	var encoded := _schema.encode_named(own, fields)
	if encoded.error != "":
		_error = "Purr: input `%s`: %s" % [input_name, encoded.error]
		return 2
	if _local_value(_schema.input, encoded.bytes):
		return 0
	_error = "Purr: the game refused the input %s, as it is from another build. Build the game again." % input_name
	return 2


## A local singleton's numbers, in its fields' order, as PurrSimulation has it (the camera's and the screen's)
func local_singleton(singleton_name: String, numbers: PackedFloat32Array) -> bool:
	if _schema == null:
		schema()
	if _schema == null or not _running or not _bridge_ready:
		return false
	var type_id := _schema.type_named(singleton_name)
	if type_id < 0:
		return false
	var encoded := _schema.encode_numbers(_schema.type_at(type_id), numbers)
	return not encoded.is_empty() and _local_value(type_id, encoded)


## The same with whole numbers, into its fields and their structs' in order: the player's camera (notes/player-camera.md)
func local_singleton_ints(singleton_name: String, numbers: PackedInt32Array) -> bool:
	if _schema == null:
		schema()
	if _schema == null or not _running or not _bridge_ready:
		return false
	var type_id := _schema.type_named(singleton_name)
	if type_id < 0:
		return false
	var encoded := _schema.encode_ints(_schema.type_at(type_id), numbers)
	return not encoded.is_empty() and _local_value(type_id, encoded)


func _local_value(type_id: int, value: PackedByteArray) -> bool:
	return bool(JavaScriptBridge.eval("window.__purrGodot.localValue(%d, %s)" % [type_id, JSON.stringify(Marshalls.raw_to_base64(value))], true))


# ---------------------------------------------------------------------------
# Long work on the game's worker threads, as PurrSimulation has it (notes/godot/extension.md): the page's
# purr_page_work exports. A work's number is 64 bits and a page's numbers 32, so it crosses in two halves.

## The place of the game's worker named `worker_name`, -1 for none
func worker(worker_name: String) -> int:
	if _schema == null:
		schema()
	return _schema.worker_named(worker_name) if _schema != null else -1


## Starts the worker at `place` at `priority` (0 normal, 1 urgent, 2 background) with `values`, one for each of its
## parameters in their order: the work's number, or 0, said, for values that aren't its and a game that didn't take it
func work(place: int, priority: int, values: Array) -> int:
	if not _running or not _bridge_ready or _schema == null:
		_error = "Purr: work() needs a running game. Call open() first, and wait for the page's game to load."
		return 0
	var w := _schema.worker_at(place)
	if w.is_empty() or priority < 0 or priority > 2:
		_error = ("Purr: work() was asked for worker %d at priority %d, and the game has %d workers and priorities 0 to 2. Take the worker's number from worker(name)." % [place, priority, _schema.workers.size()])
		return 0
	var b64 := ""
	var inputs := int(w.get("inputs", -1))
	if inputs >= 0:
		var encoded := _schema.encode(_schema.type_at(inputs), values)
		if encoded.error != "":
			_error = ("Purr: worker `%s` %s." % [w.get("name", ""), encoded.error])
			return 0
		b64 = Marshalls.raw_to_base64(encoded.bytes as PackedByteArray)
	elif not values.is_empty():
		_error = ("Purr: worker `%s` takes no values, but %d %s passed." % [w.get("name", ""), values.size(), "was" if values.size() == 1 else "were"])
		return 0
	var number := _work_number(str(JavaScriptBridge.eval("window.__purrGodot.work(%s, %d, %d, %s)" % [_standalone, place, priority, JSON.stringify(b64)], true)))
	if number == 0:
		_error = ("Purr: the game didn't start worker `%s`. A worker starts once the game runs: wait for the runner's first frame, or build the game again if it has run." % w.get("name", ""))
	return number


## The next work that stopped being pending since this was last asked, each given once: 0 for none
func work_next() -> int:
	if not _running or not _bridge_ready:
		return 0
	return _work_number(str(JavaScriptBridge.eval("window.__purrGodot.workNext(%s)" % _standalone, true)))


## What became of `work` (1 pending, 2 a result, 3 refused, 4 dropped, 0 unknown) and, with a result, what the worker
## returned: [state, value]. `lists` is what a list it returned is given as (PurrPacket.read_result).
func work_result(work_number: int, lists := -1) -> Array:
	if not _running or not _bridge_ready:
		return [0, null]
	var said := str(JavaScriptBridge.eval("window.__purrGodot.workResult(%s, %d, %d)" % [_standalone, work_number & 0xFFFFFFFF, (work_number >> 32) & 0xFFFFFFFF], true))
	var state := int(said.get_slice(":", 0))
	if state != 2:
		return [state, null]
	if _schema == null:
		schema()
	var read := PurrPacket.read_result(Marshalls.base64_to_raw(said.get_slice(":", 1)), _schema, lists)
	return [2, read[1]] if read[0] else [3, null]   # not a packet of this build's: said by what waits for it


## Done with `work`: its result is freed, and one still pending is abandoned
func work_end(work_number: int) -> void:
	if _running and _bridge_ready:
		JavaScriptBridge.eval("window.__purrGodot.workEnd(%s, %d, %d)" % [_standalone, work_number & 0xFFFFFFFF, (work_number >> 32) & 0xFFFFFFFF], true)


## Another priority for `work` while it waits for a thread
func work_priority(work_number: int, priority: int) -> void:
	if _running and _bridge_ready and priority >= 0 and priority <= 2:
		JavaScriptBridge.eval("window.__purrGodot.workPriority(%s, %d, %d, %d)" % [_standalone, work_number & 0xFFFFFFFF, (work_number >> 32) & 0xFFFFFFFF, priority], true)


# A work's number from its halves as the page says them ("low:high"): 0 for none
static func _work_number(said: String) -> int:
	return int(said.get_slice(":", 0)) | (int(said.get_slice(":", 1)) << 32) if said != "" else 0


func profile(_on: bool) -> void:
	pass


func profile_of() -> PackedByteArray:
	return PackedByteArray()


# Settings said before the page's program was there, each by its name: it has them with the first frame it runs
var _kept := {}


func _ask(called: String, values := "") -> Variant:
	if not _running or not _bridge_ready:
		return null
	return JavaScriptBridge.eval("window.__purrGodot.ask('%s', [%s])" % [called, values], true)


func _keep(called: String, values: String) -> void:
	if _ask(called, values) == null:
		_kept[called] = values
	else:
		_kept.erase(called)


static func _number(value: float) -> String:
	return "NaN" if is_nan(value) else ("Infinity" if value > 0 else "-Infinity") if is_inf(value) else String.num(value)


# purr/embed.h's calls that take and give plain values, passed on as they are
# <embed_api calls>
func travel_keep(seconds: float) -> void:
	_keep("travel_keep", _number(seconds))


func pause(paused: bool) -> bool:
	return _ask("pause", str(int(paused))) == 1


func step_tick() -> bool:
	return _ask("step") == 1


func show_tick(tick: int) -> bool:
	return _ask("show", str(tick)) == 1


func continue_from_here() -> bool:
	return _ask("continue") == 1


func replay_end() -> void:
	_ask("replay_end")


func background(on: bool) -> void:
	_keep("background", str(int(on)))


func desync_check(on: bool) -> void:
	_keep("desync_check", str(int(on)))


func correction_smoothing(scale: float) -> void:
	_keep("correction_smoothing", _number(scale))
# </embed_api>


func set_desync_check(on: bool) -> void:
	desync_check(on)


func recording() -> PackedByteArray:
	if not _running or not _bridge_ready:
		return PackedByteArray()
	var b64 := str(JavaScriptBridge.eval("window.__purrGodot.recordingB64()", true))
	return Marshalls.base64_to_raw(b64) if b64 != "" else PackedByteArray()


func replay(bytes: PackedByteArray) -> bool:
	if not _running or not _bridge_ready or bytes.is_empty():
		return false
	var b64 := Marshalls.raw_to_base64(bytes)
	return bool(JavaScriptBridge.eval("window.__purrGodot.replay(%s)" % JSON.stringify(b64), true))


func save_checkpoint() -> PackedByteArray:
	if not _running or not _bridge_ready:
		return PackedByteArray()
	var b64 := str(JavaScriptBridge.eval("window.__purrGodot.checkpointSaveB64()", true))
	return Marshalls.base64_to_raw(b64) if b64 != "" else PackedByteArray()


func load_checkpoint(bytes: PackedByteArray) -> bool:
	if not _running or not _bridge_ready or bytes.is_empty():
		return false
	var b64 := Marshalls.raw_to_base64(bytes)
	return bool(JavaScriptBridge.eval("window.__purrGodot.checkpointLoad(%s)" % JSON.stringify(b64), true))


# purr_embed_travel (purr/embed.h), with the names purr_godot.c's m_travel_status gives its fields
func travel_status() -> Dictionary:
	if not _running or not _bridge_ready:
		return {}
	var t := Marshalls.base64_to_raw(str(JavaScriptBridge.eval("window.__purrGodot.travelB64()", true)))
	return _travel_of(t) if t.size() == 336 else {}


static func _travel_of(t: PackedByteArray) -> Dictionary:
	var state := t.decode_u32(0)
	var hex := func(at: int) -> String: return "%08x%08x" % [t.decode_u32(at + 4), t.decode_u32(at)]
	return {
		"state": state, "first": t.decode_u32(4), "kept": t.decode_u32(8), "last": t.decode_u32(12),
		"shown": t.decode_u32(16), "tick_rate": t.decode_u32(20),
		"paused": state == 3 or (state == 4 and t[36] == 0), "replaying": state == 4, "playing": t[36] != 0,
		"checked": t.decode_u32(24), "differs": t.decode_u32(28), "unreadable": t.decode_u32(32),
		"other_build": t[37], "background": t[38] != 0, "followed": t[39],
		"hash": hex.call(40), "expected": hex.call(48), "got": hex.call(56),
		"why": t.slice(64, 192).get_string_from_utf8(), "refused": t.slice(192, 320).get_string_from_utf8(),
		"fields_reset": t.decode_u32(320), "entities_dropped": t.decode_u32(324), "tasks_dropped": t.decode_u32(328),
	}


func inspect_packet() -> PackedByteArray:
	if not _running or not _bridge_ready:
		return PackedByteArray()
	var b64 := str(JavaScriptBridge.eval("window.__purrGodot.inspectB64()", true))
	return Marshalls.base64_to_raw(b64) if b64 != "" else PackedByteArray()


# Host-supplied UDP network isn't used on Web (browsers use Purr's WebRTC/PurrLay rooms)
func network_supply(_supplied: bool, _datagram: int) -> void:
	pass


func network_of() -> Dictionary:
	return {}


func network_address(_serial: int, _text: String) -> void:
	pass


func network_peer(_serial: int, _peer: int, _connected: bool) -> bool:
	return false


func network_failed(_serial: int, _reason: int, _message: String) -> bool:
	return false


func network_in(_serial: int, _batch: PackedByteArray) -> int:
	return 0


func network_out() -> PackedByteArray:
	return PackedByteArray()


# Input packing into purr_embed_input (identical mapping to godot/extension/purr_godot.c)
static func _purr_key(key: int, location: int) -> int:
	if key >= 65 and key <= 90:
		return key - 65
	if key >= 48 and key <= 57:
		return 26 + (key - 48)
	match key:
		32: return 36
		4194309: return 37
		4194305: return 38
		4194306: return 39
		4194308: return 40
		4194311: return 41
		4194312: return 42
		4194317: return 43
		4194318: return 44
		4194323: return 45
		4194324: return 46
		4194320: return 47
		4194322: return 48
		4194319: return 49
		4194321: return 50
		4194325: return 52 if location == 2 else 51
		4194326: return 54 if location == 2 else 53
		4194328: return 56 if location == 2 else 55
		4194329: return 57
		45: return 70
		61: return 71
		91: return 72
		93: return 73
		92: return 74
		59: return 75
		39: return 76
		44: return 77
		46: return 78
		47: return 79
		96: return 80
		4194310: return 91
		4194437: return 92
		4194435: return 93
		4194433: return 94
		4194434: return 95
		4194436: return 96
	if key >= 4194332 and key <= 4194343:
		return 58 + (key - 4194332)
	if key >= 4194438 and key <= 4194447:
		return 81 + (key - 4194438)
	return -1


func input_key(physical_keycode: int, location: int, held: bool) -> bool:
	var k := _purr_key(physical_keycode, location)
	if k < 0:
		return false
	var idx := k >> 3
	var bit := 1 << (k & 7)
	if held:
		_input[idx] = _input[idx] | bit
	else:
		_input[idx] = _input[idx] & (~bit & 0xFF)
	return true


func input_mouse(x: float, y: float, button_mask: int, locked: bool) -> void:
	_input.encode_float(16, x)
	_input.encode_float(20, y)
	var mask := (button_mask & 7) | (((button_mask >> 7) & 1) << 3) | (((button_mask >> 8) & 1) << 4)
	_input.encode_u32(40, mask)
	_input[44] = 1 if locked else 0


func input_motion(moved_x: float, moved_y: float, wheel_x: float, wheel_y: float) -> void:
	_input.encode_float(24, _input.decode_float(24) + wheel_x)
	_input.encode_float(28, _input.decode_float(28) + wheel_y)
	_input.encode_float(32, _input.decode_float(32) + moved_x)
	_input.encode_float(36, _input.decode_float(36) + moved_y)


func input_text(unicode: int) -> void:
	if unicode <= 0 or unicode > 0x10FFFF:
		return
	var count := _input.decode_u32(76)
	if count < TEXT_MAX:
		_input.encode_u32(80 + count * 4, unicode)
		_input.encode_u32(76, count + 1)


func input_gamepad(connected: bool, left_x: float, left_y: float, right_x: float, right_y: float,
		left_trigger: float, right_trigger: float, joy_button_mask: int) -> void:
	_input[45] = 1 if connected else 0
	_input.encode_float(48, left_x)
	_input.encode_float(52, left_y)
	_input.encode_float(56, right_x)
	_input.encode_float(60, right_y)
	_input.encode_float(64, left_trigger)
	_input.encode_float(68, right_trigger)
	const ORDER := [0, 1, 2, 3, 9, 10, 7, 8, 6, 4, 11, 12, 13, 14]
	var buttons := 0
	for i in ORDER.size():
		if (joy_button_mask >> ORDER[i]) & 1:
			buttons |= 1 << i
	_input.encode_u32(72, buttons)


func input_axes(left_x: float, left_y: float, right_x := 0.0, right_y := 0.0, left_trigger := 0.0, right_trigger := 0.0) -> void:
	input_gamepad(true, left_x, left_y, right_x, right_y, left_trigger, right_trigger, 0)


static func _presentation_of(comps: Dictionary) -> Array:
	if comps.has("GodotPart"):
		var pv: Dictionary = comps["GodotPart"]
		var part_node := int(pv.get("node", -1))
		var root_key := ""
		var root_e = pv.get("root", {})
		if typeof(root_e) == TYPE_DICTIONARY and root_e.has("birth"):
			root_key = "%d:%d" % [int(root_e.birth), int(root_e.lineage)]
		return [part_node >= 0, false, -1, -1, part_node, root_key]
	var source_node := int((comps["GodotSource"] as Dictionary).get("node", -1)) if comps.has("GodotSource") else -1
	var scene_id := int((comps["GodotScene"] as Dictionary).get("scene", -1)) if comps.has("GodotScene") else -1
	var level_marker := source_node <= -2
	var shown := source_node >= 0 or scene_id >= 0
	return [shown, level_marker, source_node, scene_id, -1, ""]


func _alloc_slot(key: String) -> int:
	if _slots.has(key):
		return int(_slots[key])
	var s: int = _free_slots.pop_back() if not _free_slots.is_empty() else _next_slot
	if s == _next_slot:
		_next_slot += 1
	_slots[key] = s
	return s


func _reset_diff() -> void:
	_slots.clear()
	_free_slots.clear()
	_next_slot = 0
	_live_keys.clear()
	_slot_pres.clear()
	_seen_levels.clear()
	_prev_owners.clear()
	_slot_parent.clear()
	_prev_places.clear()
	_prev_wheels.clear()
	_prev_fields.clear()
	_prev_singletons.clear()
