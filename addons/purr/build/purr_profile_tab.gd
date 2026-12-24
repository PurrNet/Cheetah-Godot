## The debugger's Cheetah tab: where the match's time goes while the game plays, each system of a tick and each view of a
## frame, slowest first, at the script line it came from. Record turns the game's profiler on (purr_profile.gd); the
## numbers come four times a second and are shown over the last second, the last five, or since Clear. They stay while the
## game is paused, with Record off and once it ended, until another one plays.
## notes/godot/profiler.md.
@tool
class_name PurrProfileTab
extends VBoxContainer

const RECORD_SETTING := "cheetah/profiler/record"
const ROW := &"row"   # an item's meta: the system or view it shows
const PARTS := {"systems": "Systems (per tick)", "views": "Views (per frame)"}   # what a read lists, each under its heading
const EVERY := PurrProfile.SECONDS
const PAUSED := 2   # so many reads one after another with no tick are a pause
const SPANS := [1.0, 5.0, 0.0]   # seconds; 0: since Clear

var session: EditorDebuggerSession:
	set(value):
		session = value
		session.breaked.connect(func(_can_debug: bool) -> void: _hold())
		session.continued.connect(_say_state)
		session.stopped.connect(_say_state)
var _state: Label   # which numbers these are, where they aren't the game's as it runs
var _record: CheckButton
var _span: OptionButton
var _summary: Label
var _tree: Tree
var _reads: Array = []      # {at (seconds the match was measured), profile}, oldest first, as far back as the longest span
var _seen := 0.0            # when the last read came, by the editor's clock
var _ticks_read := 0        # as the last read had them, kept or not
var _still := 0             # reads one after another in which no tick ran
var _held := false          # the game was stopped in the debugger, or Record turned off, since the last read
var _cleared: Dictionary = {}   # the read Clear was pressed at: "since Clear" counts from it
var _map: Dictionary = {}


func _init() -> void:
	name = "Cheetah"
	var bar := HBoxContainer.new()
	add_child(bar)
	_record = CheckButton.new()
	_record.text = "Record"
	_record.tooltip_text = "Times each system and view while the game plays. Nothing is timed when this is off, and the numbers stay as they are."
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
		_cleared = _reads.back() if not _reads.is_empty() else {}
		_show())
	bar.add_child(clear)
	_state = Label.new()
	bar.add_child(_state)
	_summary = Label.new()
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary)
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
	_still = 0
	_held = false
	_map = PurrProfile.read_map()
	_say_state()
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
	if not _reads.is_empty() and int(read.ticks) == _ticks_read:
		_still += 1   # not kept: a pause pushes nothing out, and its time isn't the ticks'
		if _still == PAUSED and _reads.size() > 2 and not is_same(_reads.back(), _cleared):   # the read it began in has some of its time
			_reads.pop_back()
			_show()
		_say_state()
		return
	_ticks_read = int(read.ticks)
	var took := EVERY if _held or _still >= PAUSED else now - _seen
	_seen = now
	_still = 0
	_held = false
	if not _reads.is_empty() and int(read.ticks) < int(_reads.back().profile.ticks):
		_reads.clear()   # another match, from nothing
		_cleared = {}
	var at: float = _reads.back().at + took if not _reads.is_empty() else 0.0
	_reads.append({"at": at, "profile": read})
	while _reads.size() > 2 and at - float(_reads[1].at) > 5.5:
		_reads.pop_front()
	_say_state()
	if is_visible_in_tree():
		_show()


func _recording(on: bool) -> void:
	EditorInterface.get_editor_settings().set_setting(RECORD_SETTING, on)
	if session and session.is_active():
		session.toggle_profiler(PurrProfile.NAME, on)
	_hold()


# The time until the next read isn't the match's
func _hold() -> void:
	_held = true
	_say_state()


func _say_state() -> void:
	_state.text = "" if _reads.is_empty() \
		else "Last Play" if not session or not session.is_active() \
		else "Record is off" if not _record.button_pressed \
		else "Paused" if session.is_breaked() or _still >= PAUSED else ""


# The read the span starts at: the first that far back (or Clear's), so a row is the difference of two
func _base() -> Dictionary:
	var span: float = SPANS[_span.selected]
	if span == 0.0:
		return _cleared
	var now: float = _reads.back().at
	for r in _reads:
		if now - float(r.at) <= span + 0.01:
			return r
	return _reads.front()


func _show() -> void:
	if _reads.size() < 1:
		_tree.clear()
		return
	var last: Dictionary = _reads.back().profile
	var from := _base()
	var seconds: float = float(_reads.back().at) - float(from.get("at", 0.0))
	var base: Dictionary = from.get("profile", {})
	if base == last and _cleared.is_empty():   # the first read: all since the match started, whose time isn't known
		base = {}
	var ticks := int(last.ticks) - int(base.get("ticks", 0))
	var systems := float(last.systems_ms) - float(base.get("systems_ms", 0.0))
	var after := float(last.after_ms) - float(base.get("after_ms", 0.0))
	var again := int(last.get("ticks_again", 0)) - int(base.get("ticks_again", 0))
	# A client's rollbacks are among the ticks, and said apart: the rest are as many a second as the match's rate
	var count := "%.0f ticks a second" % ((ticks - again) / seconds) if seconds > 0.0 else "%d ticks" % (ticks - again)
	_summary.text = "No tick ran." if ticks == 0 else "%s, %.3f ms a tick: systems %.3f, then %.3f for adds, removes, handlers and tasks. Parallel systems can add up to more than the tick." % [
		count, (systems + after) / ticks, systems / ticks, after / ticks]
	if again > 0:
		var again_ms := float(last.get("again_ms", 0.0)) - float(base.get("again_ms", 0.0))
		_summary.text += "\nRun again after corrections: %s, %.3f ms each." % ["%.0f more ticks a second" % (again / seconds) if seconds > 0.0 else "%d ticks" % again, again_ms / again]
		if seconds > 0.0:
			_summary.text += " All ticks take %.1f ms a second." % ((systems + after) / seconds)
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
