## Reads a GDScript file into what the lowering needs: its class name, what it extends, its fields and its functions'
## statements and expressions, each with its line and column (1-based). Godot's own parser is never reached from an
## addon, so this reads the language itself; what it doesn't know is an error at its line, never a guess.
@tool
class_name PurrGDParser
extends RefCounted

var errors: Array[Dictionary] = []
var _file := ""
var _toks: Array = []
var _i := 0


## {file, name, extends, extends_line, line, fields: [...], funcs: [...], errors}. `project_signals`: the names of the
## signals the project's other simulated scripts declare (an ancestor's handled here)
func parse(source: String, file: String, project_signals := {}) -> Dictionary:
	_file = file
	_toks = _tokens(source)
	_i = 0
	var c := {"file": file, "name": "", "extends": "", "extends_line": 1, "line": 1, "fields": [], "funcs": [], "signals": [], "consts": [],
		"errors": errors}
	# The signals this script and the project declare, wherever: their handlers (`_on_<signal>`) are the simulation's code
	_signals = project_signals.duplicate()
	for k in _toks.size() - 1:
		if _is(_toks[k], "signal") and _toks[k + 1].k == "ident":
			_signals[_toks[k + 1].text] = true
	var exported := false
	var rpc := false
	while _peek().k != "eof" and errors.is_empty():
		var t: Dictionary = _peek()
		if t.k == "newline":
			_i += 1
		elif t.k == "annotation":
			_i += 1
			if t.text.begins_with("@export"):
				exported = true
			if t.text == "@rpc":
				rpc = true
			_skip_parens()
			if t.text == "@tool":
				_error(t, "PGD0030", "a simulated script isn't a tool script: take `@tool` off (the editor never runs the simulation's code).")
		elif _is(t, "class_name"):
			_i += 1
			c.name = _expect_ident().text
			c.line = t.line
		elif _is(t, "extends"):
			_i += 1
			var e: Dictionary = _next()
			c.extends = e.text if e.k == "ident" else e.text.get_file().get_basename()
			c.extends_path = e.text if e.k == "str" else ""   # `extends "res://enemy.gd"`: found by its file
			c.extends_line = t.line
		elif _is(t, "var"):
			var f := _var_decl()
			f["export"] = exported
			exported = false
			c.fields.append(f)
		elif _is(t, "const"):
			# `const NAME: T = value` / `const NAME := value`: a constant of the game, its value worked out as it's built
			_i += 1
			var name := _expect_ident()
			var k := {"name": name.text, "type": "", "value": null, "line": t.line, "col": name.col}
			if _accept(":="):
				k.value = _expr()
			else:
				if _accept(":"):
					k.type = _type()
				_expect("=")
				k.value = _expr()
			_end_line()
			if k.type == "":
				k.type = _literal_type(k.value)
			c.consts.append(k)
		elif _is(t, "func") or _is(t, "static"):
			if _is(t, "static"):
				_i += 1
			var f := _func(rpc)
			f["rpc"] = rpc
			rpc = false
			c.funcs.append(f)
		elif _is(t, "signal"):
			_i += 1
			var name := _expect_ident()
			var s := {"name": name.text, "params": [], "line": t.line, "col": name.col}
			if _accept("("):
				while not _is(_peek(), ")") and _peek().k != "eof":
					var p := _expect_ident()
					var param := {"name": p.text, "type": "", "line": p.line, "col": p.col}
					if _accept(":"):
						param.type = _type()
					s.params.append(param)
					if not _accept(","):
						break
				_expect(")")
			_end_line()
			c.signals.append(s)
		elif _is(t, "enum") or _is(t, "class"):
			_error(t, "PGD0032", "`%s` in a simulated script isn't lowered yet: the simulation's state is its typed fields." % t.text)
			return c
		else:
			_error(t, "PGD0033", "`%s` wasn't expected here." % t.text)
			return c
	if c.name == "":
		c.name = _pascal(file.get_file().get_basename())
	return c


static func _pascal(s: String) -> String:
	var out := ""
	for part in s.replace("-", "_").split("_", false):
		out += part.substr(0, 1).to_upper() + part.substr(1)
	return out


## The first only: what follows a line the parser couldn't read would be guesses
func _error(t: Dictionary, code: String, message: String) -> void:
	if not errors.is_empty():
		return
	errors.append({"file": _file, "line": t.get("line", 0), "col": t.get("col", 1), "code": code, "message": message})


# ---------------------------------------------------------------------------
# Tokens: an indented line's start says INDENT or DEDENT; brackets join lines

const KEYWORDS := ["var", "const", "func", "static", "class_name", "extends", "if", "elif", "else", "while", "for",
	"in", "return", "pass", "break", "continue", "and", "or", "not", "true", "false", "null", "self", "signal",
	"enum", "class", "match", "await", "is", "as"]
const OPS := ["**=", "<<=", ">>=", "**", "==", "!=", "<=", ">=", "&&", "||", "+=", "-=", "*=", "/=", "%=", "&=", "|=",
	"^=", "->", ":=", "<<", ">>", "+", "-", "*", "/", "%", "<", ">", "=", "!", "(", ")", "[", "]", "{", "}", ",",
	".", ":", "&", "|", "^", "~"]


func _tokens(s: String) -> Array:
	var out := []
	var indents := [0]
	var line := 1
	var i := 0
	var depth := 0
	var at_line_start := true
	var n := s.length()
	while i < n:
		if at_line_start and depth == 0:
			var width := 0
			var j := i
			while j < n and (s[j] == " " or s[j] == "\t"):
				width += 1
				j += 1
			if j >= n or s[j] == "\n" or s[j] == "#" or s[j] == "\r":
				# A blank or comment line says nothing of the indentation
				while j < n and s[j] != "\n":
					j += 1
				i = j + 1
				line += 1
				continue
			i = j
			at_line_start = false
			if width > indents.back():
				indents.append(width)
				out.append({"k": "indent", "text": "", "line": line, "col": 1})
			while width < indents.back():
				indents.pop_back()
				out.append({"k": "dedent", "text": "", "line": line, "col": 1})
			if width != indents.back():
				_error({"line": line, "col": width + 1}, "PGD0034", "this line's indentation matches no block above it.")
				return out + [{"k": "eof", "text": "", "line": line, "col": 1}]
		var ch := s[i]
		var col := _col(s, i)
		if ch == "\n":
			if depth == 0:
				out.append({"k": "newline", "text": "", "line": line, "col": col})
				at_line_start = true
			line += 1
			i += 1
		elif ch == " " or ch == "\t" or ch == "\r":
			i += 1
		elif ch == "\\" and i + 1 < n and s[i + 1] == "\n":
			i += 2
			line += 1
		elif ch == "#":
			while i < n and s[i] != "\n":
				i += 1
		elif ch == "\"" or ch == "'":
			var j := i + 1
			var text := ""
			while j < n and s[j] != ch and s[j] != "\n":
				if s[j] == "\\" and j + 1 < n:
					j += 1
				text += s[j]
				j += 1
			out.append({"k": "str", "text": text, "line": line, "col": col})
			i = j + 1
		elif ch == "@":
			var j := i + 1
			while j < n and (_word(s[j])):
				j += 1
			out.append({"k": "annotation", "text": s.substr(i, j - i), "line": line, "col": col})
			i = j
		elif _digit(ch) or (ch == "." and i + 1 < n and _digit(s[i + 1])):
			var j := i
			var is_float := false
			if s.substr(i, 2) == "0x" or s.substr(i, 2) == "0b":
				j += 2
				while j < n and (_word(s[j])):
					j += 1
			else:
				while j < n and (_digit(s[j]) or s[j] == "_" or s[j] == "." or s[j] == "e" or s[j] == "E" or ((s[j] == "-" or s[j] == "+") and (s[j - 1] == "e" or s[j - 1] == "E"))):
					if s[j] == "." or s[j] == "e" or s[j] == "E":
						is_float = true
					j += 1
			var text := s.substr(i, j - i).replace("_", "")
			if text.ends_with("."):
				text += "0"
			if text.begins_with("."):
				text = "0" + text
			out.append({"k": "num", "text": text, "is_float": is_float, "line": line, "col": col})
			i = j
		elif _word(ch):
			var j := i
			while j < n and _word(s[j]):
				j += 1
			var word := s.substr(i, j - i)
			out.append({"k": "kw" if word in KEYWORDS else "ident", "text": word, "line": line, "col": col})
			i = j
		else:
			var found := ""
			for op in OPS:
				if s.substr(i, op.length()) == op:
					found = op
					break
			if found == "":
				_error({"line": line, "col": col}, "PGD0035", "`%s` isn't GDScript this reads." % ch)
				return out + [{"k": "eof", "text": "", "line": line, "col": col}]
			if found in ["(", "[", "{"]:
				depth += 1
			elif found in [")", "]", "}"]:
				depth = maxi(depth - 1, 0)
			out.append({"k": "op", "text": found, "line": line, "col": col})
			i += found.length()
	out.append({"k": "newline", "text": "", "line": line, "col": 1})
	while indents.size() > 1:
		indents.pop_back()
		out.append({"k": "dedent", "text": "", "line": line, "col": 1})
	out.append({"k": "eof", "text": "", "line": line, "col": 1})
	return out


static func _col(s: String, i: int) -> int:
	var start := s.rfind("\n", i - 1) if i > 0 else -1
	return i - start


static func _digit(c: String) -> bool:
	return c >= "0" and c <= "9"


static func _word(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "_"


# ---------------------------------------------------------------------------
# Declarations

func _peek(ahead := 0) -> Dictionary:
	return _toks[mini(_i + ahead, _toks.size() - 1)]


func _next() -> Dictionary:
	var t: Dictionary = _peek()
	_i = mini(_i + 1, _toks.size() - 1)
	return t


func _is(t: Dictionary, word: String) -> bool:
	return (t.k == "kw" or t.k == "op") and t.text == word


func _accept(word: String) -> bool:
	if _is(_peek(), word):
		_i += 1
		return true
	return false


func _expect(word: String) -> Dictionary:
	var t: Dictionary = _peek()
	if not _is(t, word):
		_error(t, "PGD0036", "expected `%s` here, not `%s`." % [word, t.text if t.text != "" else t.k])
		return t
	return _next()


func _expect_ident() -> Dictionary:
	var t: Dictionary = _peek()
	if t.k != "ident":
		_error(t, "PGD0037", "expected a name here, not `%s`." % (t.text if t.text != "" else t.k))
		return {"k": "ident", "text": "", "line": t.line, "col": t.col}
	return _next()


func _skip_parens() -> void:
	if not _is(_peek(), "("):
		return
	var depth := 0
	while _peek().k != "eof":
		var t: Dictionary = _next()
		if _is(t, "("):
			depth += 1
		elif _is(t, ")"):
			depth -= 1
			if depth == 0:
				return


func _type() -> String:
	var t := _expect_ident()
	var name: String = t.text
	if _is(_peek(), "["):
		_skip_brackets()
		return name + "[]"
	return name


func _skip_brackets() -> void:
	var depth := 0
	while _peek().k != "eof":
		var t: Dictionary = _next()
		if _is(t, "[") or _is(t, "{") or _is(t, "("):
			depth += 1
		elif _is(t, "]") or _is(t, "}") or _is(t, ")"):
			depth -= 1
			if depth == 0:
				return


func _var_decl() -> Dictionary:
	var t: Dictionary = _expect("var")
	var name := _expect_ident()
	var v := {"k": "var", "name": name.text, "type": "", "value": null, "line": t.line, "col": name.col}
	if _accept(":="):
		v.value = _expr()
		v["inferred"] = true
	else:
		if _accept(":"):
			v.type = _type()
		if _accept("="):
			v.value = _expr()
	if _is(_peek(), ":") and v.value == null:
		_error(_peek(), "PGD0038", "a property's getter and setter aren't lowered in a simulated script.")
	_end_line()
	if v.type == "" and v.get("inferred", false) and v.value != null:
		v.type = _literal_type(v.value)
	return v


static func _literal_type(e: Dictionary) -> String:
	match e.k:
		"num": return "float" if e.is_float else "int"
		"bool": return "bool"
		"unary": return _literal_type(e.e)
		"call":
			if e.callee.k == "name" and e.callee.id in ["Vector2", "Vector3", "Vector2i", "Vector3i", "Quaternion", "Color", "int", "float"]:
				return e.callee.id
		"attr":
			if e.obj.k == "name" and e.obj.id in ["Vector2", "Vector3"]:
				return e.obj.id
			if e.obj.k == "name" and e.obj.id == "Quaternion":
				return "Quaternion"
	return ""


func _end_line() -> void:
	_accept(";")
	var t: Dictionary = _peek()
	if t.k == "newline":
		_i += 1
	elif t.k != "eof" and t.k != "dedent":
		_error(t, "PGD0039", "`%s` wasn't expected after this statement." % t.text)
		while _peek().k != "newline" and _peek().k != "eof":
			_i += 1


func _func(rpc: bool) -> Dictionary:
	var t: Dictionary = _expect("func")
	var name := _expect_ident()
	var f := {"name": name.text, "params": [], "ret": "", "body": [], "line": t.line, "read": false}
	if not (rpc or simulated(name.text, _signals)):
		_skip_func()
		return f
	f.read = true
	_expect("(")
	while not _is(_peek(), ")") and _peek().k != "eof":
		var p := _expect_ident()
		var param := {"name": p.text, "type": "", "line": p.line, "col": p.col}
		if _accept(":"):
			param.type = _type()
		if _accept("="):
			_expr()
		f.params.append(param)
		if not _accept(","):
			break
	_expect(")")
	if _accept("->"):
		f.ret = _type()
	_expect(":")
	f.body = _suite()
	return f


## The functions that are the simulation's code, and read: these, `_on_<signal>` of a signal the script declares or of
## a physics body's (`body_entered`, `body_exited`), an `@rpc` function, and every function whose name doesn't start
## with `_`. Any other is this machine's (Godot's callbacks, view code), which Godot compiles and the lowering never reads.
const SIMULATED := ["_tick", "_spawned", "_player_joined", "_player_left"]
const PHYSICS_SIGNALS := ["body_entered", "body_exited"]

var _signals := {}


static func simulated(name: String, signals: Dictionary) -> bool:
	if name in SIMULATED or not name.begins_with("_"):
		return true
	if name.begins_with("_on_"):
		var s := name.substr(4)
		return signals.has(s) or s in PHYSICS_SIGNALS
	return false


# A function that isn't read: its signature to the end of its line (brackets join lines), then its indented block
func _skip_func() -> void:
	while _peek().k != "newline" and _peek().k != "eof":
		_i += 1
	_accept_kind("newline")
	if _peek().k != "indent":
		return
	var depth := 0
	while _peek().k != "eof":
		var t: Dictionary = _next()
		if t.k == "indent":
			depth += 1
		elif t.k == "dedent":
			depth -= 1
			if depth == 0:
				return


func _accept_kind(kind: String) -> bool:
	if _peek().k == kind:
		_i += 1
		return true
	return false


# A block: the rest of the line, or an indented run of statements
func _suite() -> Array:
	if _peek().k != "newline":
		var one := _statement()
		return [one] if not one.is_empty() else []
	_i += 1
	if _peek().k != "indent":
		_error(_peek(), "PGD0040", "a block is indented under the line that opens it.")
		return []
	_i += 1
	var body := []
	while _peek().k != "dedent" and _peek().k != "eof" and errors.is_empty():
		if _peek().k == "newline":
			_i += 1
			continue
		var s := _statement()
		if not s.is_empty():
			body.append(s)
	if _peek().k == "dedent":
		_i += 1
	return body


# ---------------------------------------------------------------------------
# Statements

func _statement() -> Dictionary:
	var t: Dictionary = _peek()
	if _is(t, "pass") or _is(t, "break") or _is(t, "continue"):
		_i += 1
		_end_line()
		return {"k": t.text, "line": t.line, "col": t.col}
	if _is(t, "var"):
		return _var_decl()
	if _is(t, "return"):
		_i += 1
		var value = null
		if _peek().k != "newline" and _peek().k != "eof":
			value = _expr()
		_end_line()
		return {"k": "return", "value": value, "line": t.line, "col": t.col}
	if _is(t, "if"):
		_i += 1
		var s := {"k": "if", "branches": [], "else_body": null, "line": t.line, "col": t.col}
		var cond := _expr()
		_expect(":")
		s.branches.append([cond, _suite()])
		while _is(_peek(), "elif"):
			_i += 1
			var c := _expr()
			_expect(":")
			s.branches.append([c, _suite()])
		if _is(_peek(), "else"):
			var e: Dictionary = _next()
			_expect(":")
			s.else_body = _suite()
			s.line = e.line
		return s
	if _is(t, "while"):
		_i += 1
		var cond := _expr()
		_expect(":")
		return {"k": "while", "cond": cond, "body": _suite(), "line": t.line, "col": t.col}
	if _is(t, "for"):
		_i += 1
		var name := _expect_ident()
		var type := ""
		if _accept(":"):
			type = _type()
		_expect("in")
		var it := _expr()
		_expect(":")
		return {"k": "for", "name": name.text, "type": type, "iter": it, "body": _suite(), "line": t.line, "col": t.col}
	if _is(t, "await"):
		_i += 1
		var waited := _expr()
		_end_line()
		return {"k": "await", "e": waited, "line": t.line, "col": t.col}
	if _is(t, "match"):
		return _match()
	var e := _expr()
	var op: Dictionary = _peek()
	if op.k == "op" and op.text in ["=", "+=", "-=", "*=", "/=", "%=", "&=", "|=", "^=", "<<=", ">>="]:
		_i += 1
		var value := _expr()
		_end_line()
		if not (e.k in ["name", "attr", "index"]):
			_error(op, "PGD0042", "only a field, a local or a member of one is assigned.")
		return {"k": "assign", "target": e, "op": op.text, "value": value, "line": t.line, "col": t.col}
	if op.k == "op" and op.text == "**=":
		_error(op, "PGD0043", "`**=` isn't lowered: write `x = x ** y`.")
	_end_line()
	return {"k": "expr", "e": e, "line": t.line, "col": t.col}


# `match x:` and its branches, each `pattern, pattern [when guard]: body`. A pattern is a value (`1`, `"a"`, a
# constant, `-2`) or `_`; one that binds (`var n`), an array's or a dictionary's isn't read
func _match() -> Dictionary:
	var t: Dictionary = _next()
	var s := {"k": "match", "subject": _expr(), "branches": [], "line": t.line, "col": t.col}
	_expect(":")
	_accept_kind("newline")
	if not _accept_kind("indent"):
		_error(_peek(), "PGD0040", "a `match`'s branches are indented under it.")
		return {}
	while _peek().k != "dedent" and _peek().k != "eof" and errors.is_empty():
		if _accept_kind("newline"):
			continue
		var b := {"patterns": [], "guard": null, "line": _peek().line, "col": _peek().col}
		while errors.is_empty():
			var p: Dictionary = _peek()
			if _is(p, "var") or _is(p, "[") or _is(p, "{"):
				_error(p, "PGD0041", "a `match` pattern that binds a name, an array's or a dictionary's isn't lowered: match values (`1, 2:`), constants and `_`, with `when` for the rest.")
				return {}
			b.patterns.append(_expr())
			if not _accept(","):
				break
		if _peek().k == "ident" and _peek().text == "when":   # a word of `match` alone, not a keyword
			_i += 1
			b.guard = _expr()
		_expect(":")
		b["body"] = _suite()
		s.branches.append(b)
	_accept_kind("dedent")
	return s


# ---------------------------------------------------------------------------
# Expressions, by GDScript's precedence: `a if c else b`, or, and, not, comparisons, bits, shifts, + -, * / %,
# unary, **, then calls, members and subscripts

func _expr() -> Dictionary:
	var a := _or()
	if _is(_peek(), "if"):
		var t: Dictionary = _next()
		var c := _or()
		_expect("else")
		var b := _expr()
		return {"k": "ternary", "cond": c, "a": a, "b": b, "line": t.line, "col": t.col}
	return a


func _binary_left(next: Callable, ops: Array) -> Dictionary:
	var l: Dictionary = next.call()
	while (_peek().k == "op" or _peek().k == "kw") and _peek().text in ops:
		var t: Dictionary = _next()
		var r: Dictionary = next.call()
		l = {"k": "binary", "op": t.text, "l": l, "r": r, "line": t.line, "col": t.col}
	return l


func _or() -> Dictionary:
	return _binary_left(_and, ["or", "||"])


func _and() -> Dictionary:
	return _binary_left(_not, ["and", "&&"])


func _not() -> Dictionary:
	if _is(_peek(), "not") or _is(_peek(), "!"):
		var t: Dictionary = _next()
		return {"k": "unary", "op": "!", "e": _not(), "line": t.line, "col": t.col}
	return _compare()


func _compare() -> Dictionary:
	return _binary_left(_bits, ["==", "!=", "<", ">", "<=", ">=", "in", "is", "as"])


func _bits() -> Dictionary:
	return _binary_left(_shift, ["&", "|", "^"])


func _shift() -> Dictionary:
	return _binary_left(_sum, ["<<", ">>"])


func _sum() -> Dictionary:
	return _binary_left(_product, ["+", "-"])


func _product() -> Dictionary:
	return _binary_left(_unary, ["*", "/", "%"])


func _unary() -> Dictionary:
	if _is(_peek(), "-") or _is(_peek(), "+") or _is(_peek(), "~"):
		var t: Dictionary = _next()
		var e := _unary()
		if e.k == "num" and t.text == "-":
			e.text = "-" + e.text
			return e
		return {"k": "unary", "op": t.text, "e": e, "line": t.line, "col": t.col}
	return _power()


func _power() -> Dictionary:
	var base := _postfix()
	if _is(_peek(), "**"):
		var t: Dictionary = _next()
		return {"k": "binary", "op": "**", "l": base, "r": _unary(), "line": t.line, "col": t.col}
	return base


func _postfix() -> Dictionary:
	var e := _primary()
	while true:
		var t: Dictionary = _peek()
		if _is(t, "("):
			_i += 1
			var args := []
			while not _is(_peek(), ")") and _peek().k != "eof":
				args.append(_expr())
				if not _accept(","):
					break
			_expect(")")
			e = {"k": "call", "callee": e, "args": args, "line": e.line, "col": e.col}
		elif _is(t, "."):
			_i += 1
			var name := _expect_ident()
			e = {"k": "attr", "obj": e, "name": name.text, "line": name.line, "col": name.col}
		elif _is(t, "["):
			_i += 1
			var idx := _expr()
			_expect("]")
			e = {"k": "index", "obj": e, "index": idx, "line": t.line, "col": t.col}
		else:
			return e
	return e


func _primary() -> Dictionary:
	var t: Dictionary = _next()
	match t.k:
		"num":
			return {"k": "num", "text": t.text, "is_float": t.is_float, "line": t.line, "col": t.col}
		"str":
			return {"k": "str", "text": t.text, "line": t.line, "col": t.col}
		"ident":
			return {"k": "name", "id": t.text, "line": t.line, "col": t.col}
		"kw":
			if t.text == "true" or t.text == "false":
				return {"k": "bool", "value": t.text == "true", "line": t.line, "col": t.col}
			if t.text == "self":
				return {"k": "name", "id": "self", "line": t.line, "col": t.col}
			if t.text == "null":
				return {"k": "null", "line": t.line, "col": t.col}
		"op":
			if t.text == "(":
				var e := _expr()
				_expect(")")
				return {"k": "paren", "e": e, "line": t.line, "col": t.col}
			if t.text == "[" or t.text == "{":
				# Read whole, so the lowering says what a simulated script writes instead where it's met
				_i -= 1
				var from := _i
				_skip_brackets()
				var e := {"k": "array" if t.text == "[" else "dictionary", "line": t.line, "col": t.col, "text": ""}
				# Its tokens as written, which a ray's `exclude = [self]` is read by
				for i in range(from, _i):
					e.text += str(_toks[i].get("text", ""))
				return e
	_error(t, "PGD0046", "`%s` wasn't expected here." % (t.text if t.text != "" else t.k))
	return {"k": "bool", "value": false, "line": t.line, "col": t.col}
