## The debugger's Cheetah tab: where the match's time goes while the game plays, each system of a tick and each view of a
## frame, slowest first, at the script line it came from. Record turns the game's profiler on (purr_profile.gd); the
## numbers come four times a second and are shown over the last second, the last five, or since Clear.
## notes/godot/profiler.md.
@tool
class_name PurrProfileTab
extends VBoxContainer

const RECORD_SETTING := "cheetah/profiler/record"
const ROW := &"row"   # an item's meta: the system or view it shows
const PARTS := {"systems": "Systems (per tick)", "views": "Views (per frame)"}   # what a read lists, each under its heading
const SPANS := [1.0, 5.0, 0.0]   # seconds; 0: since Clear

var session: EditorDebuggerSession
var _record: CheckButton
var _span: OptionButton
var _summary: Label
var _tree: Tree
var _reads: Array = []      # {at (seconds), profile}, oldest first, as far back as the longest span
var _cleared: Dictionary = {}   # the read Clear was pressed at: "since Clear" counts from it
var _map: Dictionary = {}


func _init() -> void:
	name = "Cheetah"
	var bar := HBoxContainer.new()
	add_child(bar)
	_record = CheckButton.new()
	_record.text = "Record"
	_record.tooltip_text = "Times each system and view while the game plays. Nothing is timed when this is off."
	_record.button_pressed = EditorInterface.get_editor_settings().get_setting(RECORD_SETTING) \
		if EditorInterface.get_editor_settings().has_setting(RECORD_SETTING) else true
	_record.toggled.connect(_recording)
	bar.add_child(_record)
	_span = OptionButton.new()
	for text in ["Last second", "Last 5 seconds", "Since Clear"]:
		_span.add_item(text)
	_span.item_selected.connect(func(_i: int) -> void: _show())
	bar.add_child(_span)
	var clear := Button.new()
	clear.text = "Clear"
	clear.pressed.connect(func() -> void:
		_cleared = _reads.back().profile if not _reads.is_empty() else {}
		_show())
	bar.add_child(clear)
	_summary = Label.new()
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_summary)
	_tree = Tree.new()
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.hide_root = true
	_tree.columns = 6
	for c in 6:
		_tree.set_column_title(c, ["Name", "ms a tick", "Share", "ms a run", "Last ms", "Runs a tick"][c])
		_tree.set_column_expand(c, c == 0)
		if c > 0:
			_tree.set_column_custom_minimum_width(c, 90)
	_tree.column_titles_visible = true
	_tree.item_activated.connect(_open)
	add_child(_tree)


## Record as the tab has it, said to the game again: a session that starts (another Play) records from its start
func started() -> void:
	_reads.clear()
	_cleared = {}
	_map = PurrProfile.read_map()
	_tree.clear()
	_summary.text = ""
	if session:
		session.toggle_profiler(PurrProfile.NAME, _record.button_pressed)


## What the game sent: its numbers since its match started
func take(bytes: PackedByteArray) -> void:
	var read := PurrProfile.read(bytes)
	if read.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not _reads.is_empty() and int(read.ticks) < int(_reads.back().profile.ticks):
		_reads.clear()   # another match, from nothing
		_cleared = {}
	_reads.append({"at": now, "profile": read})
	while _reads.size() > 2 and now - float(_reads[1].at) > 5.5:
		_reads.pop_front()
	if is_visible_in_tree():
		_show()


func _recording(on: bool) -> void:
	EditorInterface.get_editor_settings().set_setting(RECORD_SETTING, on)
	if session and session.is_active():
		session.toggle_profiler(PurrProfile.NAME, on)


# The read the span starts at: the first that far back (or Clear's), so a row is the difference of two
func _base() -> Dictionary:
	var span: float = SPANS[_span.selected]
	if span == 0.0:
		return _cleared
	var now: float = _reads.back().at
	for r in _reads:
		if now - float(r.at) <= span + 0.01:
			return r.profile
	return _reads.front().profile


func _show() -> void:
	if _reads.size() < 1:
		_tree.clear()
		return
	var last: Dictionary = _reads.back().profile
	var base := _base()
	if base == last:
		base = {}
	var ticks := int(last.ticks) - int(base.get("ticks", 0))
	var systems := float(last.systems_ms) - float(base.get("systems_ms", 0.0))
	var after := float(last.after_ms) - float(base.get("after_ms", 0.0))
	_summary.text = "%d ticks: %.3f ms a tick, with %.3f in systems and %.3f after them (adds, removes, handlers, tasks). Parallel systems can add up to more than the tick." % [
		ticks, (systems + after) / max(ticks, 1), systems / max(ticks, 1), after / max(ticks, 1)]
	var again := int(last.get("ticks_again", 0)) - int(base.get("ticks_again", 0))
	if again > 0:   # a client's rollbacks: ticks run again after a correction, among the ticks above
		var again_ms := float(last.get("again_ms", 0.0)) - float(base.get("again_ms", 0.0))
		_summary.text += " %d of them were rerun after a correction: %.3f ms total, %.3f a tick." % [again, again_ms, again_ms / again]
	var heads := _heads()
	for part: String in PARTS:
		var rows := _rows(last.get(part, []), base.get(part, []), ticks)
		var whole := 0.0
		for r in rows:
			whole += r.ms
		var items := _items(heads.pop_front(), rows)
		for i in rows.size():
			var r: Dictionary = rows[i]
			var item := items[i]
			var at := PurrProfile.place(r.file, r.line, _map)
			item.set_text(0, r.name + ("   " + at.path.get_file() + ":" + str(at.line) if not at.is_empty() else ""))
			item.set_metadata(0, at if not at.is_empty() else {"path": r.file, "line": r.line})
			item.set_tooltip_text(0, "%s:%d" % [at.get("path", r.file), at.get("line", r.line)])
			var per := float(max(ticks, 1)) if part == "systems" else float(max(r.runs, 1))
			item.set_text(1, "%.3f" % (r.ms / per))
			item.set_text(2, "%.0f%%" % (100.0 * r.ms / whole if whole > 0.0 else 0.0))
			item.set_text(3, "%.3f" % (r.ms / max(r.runs, 1)))
			item.set_text(4, "%.3f" % r.last)
			item.set_text(5, "%.2f" % (float(r.runs) / max(ticks, 1)) if part == "systems" else "1")
			for c in range(1, 6):
				item.set_text_alignment(c, HORIZONTAL_ALIGNMENT_RIGHT)


# The item of each of PARTS' headings, made with the first read
func _heads() -> Array[TreeItem]:
	if _tree.get_root() == null:
		var root := _tree.create_item()
		for heading: String in PARTS.values():
			_tree.create_item(root).set_text(0, heading)
	return _tree.get_root().get_children()


# An item under `head` for each row, in their order. A row keeps its item from one read to the next: a double-click
# opens the one its first click selected
func _items(head: TreeItem, rows: Array) -> Array[TreeItem]:
	var had := {}
	for item in head.get_children():
		had[item.get_meta(ROW)] = item
	var items: Array[TreeItem] = []
	for r: Dictionary in rows:
		var item: TreeItem = had.get(r.name)
		had.erase(r.name)
		if item == null:
			item = _tree.create_item(head, items.size())
			item.set_meta(ROW, r.name)
		elif item.get_index() != items.size():
			item.move_before(head.get_child(items.size()))
		items.append(item)
	for gone: TreeItem in had.values():
		gone.free()
	return items


# Each row's runs and milliseconds since the base read, slowest first; a row that's another declaration since (its
# revision, after a reload) counts from nothing
static func _rows(now: Array, before: Array, _ticks: int) -> Array:
	var had := {}
	for r in before:
		had[r.name] = r
	var out := []
	for r in now:
		var b: Dictionary = had.get(r.name, {})
		var same: bool = not b.is_empty() and b.revision == r.revision
		var runs := int(r.runs) - (int(b.runs) if same else 0)
		if runs <= 0:
			continue
		out.append({"name": r.name, "file": r.file, "line": int(r.line), "runs": runs,
			"ms": float(r.ms) - (float(b.ms) if same else 0.0), "last": float(r.last)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.ms > b.ms)
	return out


func _open() -> void:
	var item := _tree.get_selected()
	var at = item.get_metadata(0) if item else null
	if not at is Dictionary or String(at.path) == "":
		return
	var res := load(at.path) if String(at.path).begins_with("res://") else null
	if res is Script:
		EditorInterface.set_main_screen_editor("Script")
		EditorInterface.edit_script(res, max(int(at.line), 1))
