## Project Settings > Cheetah > Testing: the games that host a match or join one by themselves as they start, with no menu and
## no room code. They meet in a test room, whose code is worked out from the project and this computer. PurrRunner asks.
class_name PurrStarts
extends RefCounted

const SERVER_SETTING := "cheetah/testing/start_server_flags"
const CLIENT_SETTING := "cheetah/testing/start_client_flags"
const HINT := "Editor,Client Build,Server Build"
enum { EDITOR = 1, CLIENT_BUILD = 2, SERVER_BUILD = 4 }
## Alone (nothing asked), the host of the test room, or in it
enum Start { ALONE, HOST, JOIN }

const _LETTERS := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"   # PURR_ROOM_CODE_LETTERS
static var _asked := false
static var _hosting: TCPServer   # held while this game hosts, so that the next one on this computer joins it


## What this game does as it starts, once: a match opened later is what the game's own code asks
static func ask(arguments: PackedStringArray, consensus: bool) -> Start:
	if _asked:
		return Start.ALONE
	_asked = true
	for word in ["--host", "--join", "--connect"]:
		if word in arguments:
			return Start.ALONE
	var here := _flag()
	var serves := (int(ProjectSettings.get_setting(SERVER_SETTING, 0)) & here) != 0
	if not serves and (int(ProjectSettings.get_setting(CLIENT_SETTING, 0)) & here) == 0:
		return Start.ALONE
	if consensus:
		return Start.HOST   # No player hosts: whoever is first makes the room, and to open it is to join it
	return Start.HOST if serves and _first_here() else Start.JOIN


# The flag that names this game, 0 for a script's run: a test opens what it asks for
static func _flag() -> int:
	if OS.has_feature("editor"):
		var args := OS.get_cmdline_args()
		return 0 if args.has("--script") or args.has("-s") else EDITOR
	return SERVER_BUILD if OS.has_feature("dedicated_server") or DisplayServer.get_name() == "headless" else CLIENT_BUILD


# Whether no other game of this project hosts on this computer, whose place is then this one's until it leaves
static func _first_here() -> bool:
	if OS.has_feature("web"):
		return true
	_hosting = TCPServer.new()
	if _hosting.listen(port(), "127.0.0.1") == OK:
		return true
	_hosting = null
	var other := StreamPeerTCP.new()
	if other.connect_to_host("127.0.0.1", port()) != OK:
		return true
	for i in 20:
		other.poll()
		if other.get_status() != StreamPeerTCP.STATUS_CONNECTING:
			break
		OS.delay_msec(10)
	return other.get_status() != StreamPeerTCP.STATUS_CONNECTED   # Else the system keeps the port from everyone


## This game hosts no more
static func left() -> void:
	_hosting = null


## The test room's code
static func room() -> String:
	var bytes := _of()
	var code := ""
	for i in 6:
		code += _LETTERS[bytes[i] & 31]
	return code


## The port that games of this project meet at on this computer
static func port() -> int:
	return 20000 + _of().decode_u16(8) % 10000


static func _of() -> PackedByteArray:
	return ("%s\n%s" % [ProjectSettings.get_setting("application/config/name", ""), _device()]).sha256_buffer()


# This computer. A phone and a page make one up and keep it: an app that reads its device's own ID has to tell the stores
static func _device() -> String:
	if not OS.has_feature("web") and not OS.has_feature("mobile"):
		return OS.get_unique_id()
	const KEPT := "user://purr_device"
	if not FileAccess.file_exists(KEPT):
		var file := FileAccess.open(KEPT, FileAccess.WRITE)
		if file == null:
			return ""
		file.store_string(Crypto.new().generate_random_bytes(16).hex_encode())
		file.close()
	return FileAccess.get_file_as_string(KEPT)
