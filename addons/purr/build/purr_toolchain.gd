@tool
class_name PurrToolchain
extends RefCounted

## The addon's own purr: the one its release names (addons/purr/purr.json, written by tools/release.mjs), fetched once
## a machine, without asking, into the folder the Unity package keeps its own in (notes/godot/purr-fetch.md). Play
## waits for it, with no error.

const RELEASE := "res://addons/purr/purr.json"
const PLUGIN := "res://addons/purr/plugin.cfg"
## Where the archives are, in place of the release's `source` (a mirror, a test's server)
const SOURCE_VARIABLE := "PURR_RELEASES"
## The folder fetched purrs are kept in, in place of the user's own
const FOLDER_VARIABLE := "PURR_TOOLCHAINS"
const ATTEMPTS := 6
const TIMEOUT_MS := 30000

enum Phase { IDLE, FETCHING, READY, FAILED }

## The addon's, read from its files once: `var own: PurrToolchain = PurrToolchain.the()`. Kept by the main loop and
## untyped here: a static var holding it, or a cast to this class in its own script, would tie the script to itself and
## leak both at exit
static func the() -> Variant:
	var loop := Engine.get_main_loop()
	if loop.has_meta(&"_purr_toolchain"):
		return loop.get_meta(&"_purr_toolchain")
	var made := new()
	var config := ConfigFile.new()
	var version := ""
	if config.load(PLUGIN) == OK:
		version = str(config.get_value("plugin", "version", ""))
	made.configure(FileAccess.get_file_as_string(RELEASE) if FileAccess.file_exists(RELEASE) else "", version)
	loop.set_meta(&"_purr_toolchain", made)
	return made


var phase := Phase.IDLE
var version := ""
var host := ""
var url := ""
var folder := ""
## The archive the release names for this system ({host, name, bytes, sha256}); {} for none
var archive := {}
## Why the addon's purr can't be had on this system (none released for it, a purr.json that can't be read); "" else
var missing := ""
## Why the last fetch failed
var failure := ""
## Bytes of the archive fetched so far
var got := 0
## The first wait before asking again, in milliseconds (a test's is shorter)
var retry_ms := 2000

var _part := ""
var _unpacked := ""
var _thread: Thread
var _stop := false
var _again := false   # the failure _more said may pass if asked again


## `release`: the text of purr.json; `plugin_version`: the addon's
func configure(release: String, plugin_version: String) -> void:
	stop()
	phase = Phase.IDLE
	failure = ""
	missing = ""
	archive = {}
	version = plugin_version
	host = _host()
	if release.strip_edges() == "":
		return
	var read = JSON.parse_string(release)
	if typeof(read) != TYPE_DICTIONARY:
		missing = "can't read the addon's purr.json. Install the addon again, or set Editor Settings > Cheetah > Purr Path."
		return
	var archives: Array = read.get("archives", [])
	if archives.is_empty():
		return
	for one in archives:
		if typeof(one) == TYPE_DICTIONARY and one.get("host", "") == host:
			archive = one
	# An x64 purr runs on Windows on Arm
	if archive.is_empty() and host == "windows-arm64":
		for one in archives:
			if typeof(one) == TYPE_DICTIONARY and one.get("host", "") == "windows-x64":
				archive = one
	if archive.is_empty():
		missing = "purr %s has no release for this system (%s). Build purr from source and set Editor Settings > Cheetah > Purr Path to it." % [version, host]
		return
	var hash := str(archive.get("sha256", "")).strip_edges().to_lower()
	var name := str(archive.get("name", ""))
	if hash.length() != 64 or int(archive.get("bytes", 0)) <= 0 or name == "" or name.contains("/") or name.contains("\\"):
		missing = "the addon's purr.json has an invalid archive for %s. Install the addon again, or set Editor Settings > Cheetah > Purr Path." % host
		archive = {}
		return
	archive.sha256 = hash
	archive.bytes = int(archive.bytes)
	var source := OS.get_environment(SOURCE_VARIABLE)
	if source == "":
		source = str(read.get("source", ""))
	url = source.replace("{version}", version).replace("{name}", name) if source.contains("{name}") \
		else "%s/v%s/%s" % [source.trim_suffix("/"), version, name]
	var root := OS.get_environment(FOLDER_VARIABLE)
	if root == "":
		root = _local_data().path_join("PurrNet").path_join("Cheetah").path_join("purr")
	folder = root.simplify_path().path_join("%s-%s" % [version, hash.substr(0, 12)])
	# One editor has a project open, so what is half fetched is a project's own: two editors fetching one version
	# write two files, and the first to finish makes the folder
	var mine := ProjectSettings.globalize_path("res://").md5_text().substr(0, 8)
	_part = folder + "." + mine + ".part"
	_unpacked = folder + "." + mine + ".unpacking"
	if FileAccess.file_exists(command()):
		phase = Phase.READY


## Whether the addon names a purr of its own (a released addon); a checkout's names none and is built with a purr found
## as before
func named() -> bool:
	return not archive.is_empty() or missing != ""


## The purr it fetches: `<folder>/bin/purr`
func command() -> String:
	return folder.path_join("bin").path_join(_executable())


## Begins the fetch where it isn't there and none is going on (a fetch that failed is made again)
func begin() -> void:
	if archive.is_empty() or phase == Phase.FETCHING:
		return
	if FileAccess.file_exists(command()):
		phase = Phase.READY
		return
	if _thread != null:
		_thread.wait_to_finish()
	phase = Phase.FETCHING
	failure = ""
	got = 0
	_stop = false
	_thread = Thread.new()
	_thread.start(_run)


## Ends the fetch's thread (the editor closes, the plugin is turned off): the .part file stays, and the next goes on
## from where it ended
func stop() -> void:
	if _thread == null:
		return
	_stop = true
	_thread.wait_to_finish()
	_thread = null
	if phase == Phase.FETCHING:
		phase = Phase.IDLE


## What to do where the fetch can't be made to work: said after every failure
func otherwise() -> String:
	return "Press Play to try again. Or download %s, unpack it as the folder %s, or set Editor Settings > Cheetah > Purr Path." % [url, folder]


## How far the fetch is, 0 to 1
func progress() -> float:
	return float(got) / float(archive.get("bytes", 1)) if not archive.is_empty() else 0.0


static func _host() -> String:
	var cpu := "arm64" if Engine.get_architecture_name().begins_with("arm") else "x64"
	match OS.get_name():
		"Windows": return "windows-" + cpu
		"macOS": return "macos-" + cpu
		_: return "linux-" + cpu


static func _executable() -> String:
	return "purr.exe" if OS.get_name() == "Windows" else "purr"


# The user's local application data, as .NET's LocalApplicationData names it, so the Unity package's purr and this
# addon's are one folder
static func _local_data() -> String:
	if OS.get_name() == "Windows":
		return OS.get_environment("LOCALAPPDATA").replace("\\", "/")
	var xdg := OS.get_environment("XDG_DATA_HOME")
	if xdg != "" and OS.get_name() != "macOS":
		return xdg
	return OS.get_environment("HOME").path_join(".local").path_join("share")


# ---------------------------------------------------------------------------
# The fetch, on its own thread: nothing of the editor's is touched here

func _run() -> void:
	var said := _fetch()
	if _stop:
		phase = Phase.IDLE
	elif said == "":
		phase = Phase.READY
	else:
		failure = "couldn't download purr %s, which builds the game: %s. %s" % [version, said, otherwise()]
		phase = Phase.FAILED


func _fetch() -> String:
	if DirAccess.make_dir_recursive_absolute(folder.get_base_dir()) != OK:
		return "can't create %s" % folder.get_base_dir()
	# An archive that isn't the one named is fetched once more from its start: what was kept of an earlier fetch may
	# be of another file
	for whole in 2:
		var said := _download()
		if said != "" or _stop:
			return said
		var hash := _sha256(_part)
		if hash == archive.sha256:
			break
		DirAccess.remove_absolute(_part)
		got = 0
		if whole == 1:
			return "%s has the wrong SHA-256, %s instead of %s" % [url, hash, archive.sha256]
	var unpacked := _unpack()
	if unpacked != "" or _stop:
		return unpacked
	if not FileAccess.file_exists(_unpacked.path_join("bin").path_join(_executable())):
		_remove(_unpacked)
		return "%s has no bin/%s, so it isn't purr for this system" % [url, _executable()]
	var placed := _place()
	if placed != "":
		return placed
	DirAccess.remove_absolute(_part)
	return ""


static func _size(path: String) -> int:
	if not FileAccess.file_exists(path):
		return 0
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0


# The archive into the .part file, from where it ends
func _download() -> String:
	var failed := 0
	var bytes: int = archive.bytes
	while not _stop:
		var have := _size(_part)
		if have > bytes:
			DirAccess.remove_absolute(_part)
			have = 0
		got = have
		if have == bytes:
			return ""
		_again = false
		var said := _more(have)
		if said == "":
			failed = 0
			continue
		if not _again or _stop:
			return said
		if _size(_part) > have:
			failed = 0   # It gained something: the count is of asks that gain nothing
		else:
			failed += 1
			if failed >= ATTEMPTS:
				return "%s (tried %d times)" % [said, ATTEMPTS]
		var wait := mini(retry_ms << mini(failed, 3), 8 * retry_ms)
		var waited := 0
		while waited < wait and not _stop:
			OS.delay_msec(50)
			waited += 50
	return ""


# One ask for the archive from `have` on, written to the .part file as it comes. "" when it all came; a failure
# else, `_again` set where asking again may pass
func _more(have: int) -> String:
	var client := HTTPClient.new()
	var at := url
	var secure := url.begins_with("https://")
	var code := 0
	var headers := {}
	for hop in 9:
		if hop == 8:
			return "%s redirects too many times" % url
		if not at.begins_with("https://") and (secure or not at.begins_with("http://")):
			return "%s redirects to %s, which isn't https" % [url, at]
		var parts := _split(at)
		var opened := _open(client, parts)
		if opened != "":
			_again = true
			return opened
		var ask: PackedStringArray = ["User-Agent: PurrNet-Cheetah", "Accept-Encoding: identity"]
		if have > 0:
			ask.append("Range: bytes=%d-" % have)
		if client.request(HTTPClient.METHOD_GET, parts.path, ask) != OK:
			_again = true
			return "can't send a request to %s" % url
		var since := Time.get_ticks_msec()
		while client.get_status() == HTTPClient.STATUS_REQUESTING:
			if _stop:
				return "stopped"
			if Time.get_ticks_msec() - since > TIMEOUT_MS:
				_again = true
				return "%s didn't answer within %d seconds" % [url, TIMEOUT_MS / 1000]
			client.poll()
			OS.delay_msec(1)
		if not client.has_response():
			_again = true
			return "can't reach %s (%s)" % [url, _status(client.get_status())]
		code = client.get_response_code()
		headers = {}
		var said := client.get_response_headers_as_dictionary()
		for k in said:
			headers[str(k).to_lower()] = said[k]
		if code < 300 or code >= 400 or code == 304:
			break
		var to: String = str(headers.get("location", ""))
		client.close()
		if to == "":
			return "%s redirects (%d) without an address" % [url, code]
		at = to if to.contains("://") else "%s://%s%s" % [parts.scheme, parts.authority, to if to.begins_with("/") else "/" + to]
	if code == 416:
		DirAccess.remove_absolute(_part)   # What is kept isn't a start of the file there
		_again = true
		return "%s can't be resumed from byte %d" % [url, have]
	if code == 404:
		return "%s isn't there (404), so that release may have been removed" % url
	if code == 401 or code == 403:
		return "%s answered with HTTP %d" % [url, code]
	if code == 408 or code == 429 or code >= 500:
		_again = true
		return "%s answered with HTTP %d" % [url, code]
	if code != 200 and code != 206:
		return "%s answered with HTTP %d" % [url, code]
	# A server that sends the whole file again, whatever was asked, is taken from the start
	var append := code == 206 and have > 0 and _starts(str(headers.get("content-range", "")), have)
	if code == 206 and not append and have > 0:
		_again = true
		return "%s sent the wrong part of the file" % url
	var to_file := FileAccess.open(_part, FileAccess.READ_WRITE if append else FileAccess.WRITE)
	if to_file == null:
		return "can't write %s (%s)" % [_part, error_string(FileAccess.get_open_error())]
	var written := 0
	if append:
		to_file.seek_end()
		written = have
	else:
		got = 0
	var since := Time.get_ticks_msec()
	while client.get_status() == HTTPClient.STATUS_BODY:
		if _stop:
			return "stopped"
		client.poll()
		var chunk := client.read_response_body_chunk()
		if chunk.is_empty():
			if Time.get_ticks_msec() - since > TIMEOUT_MS:
				_again = true
				return "%s stopped answering for %d seconds" % [url, TIMEOUT_MS / 1000]
			OS.delay_msec(1)
			continue
		since = Time.get_ticks_msec()
		if written + chunk.size() > archive.bytes:
			return "%s is longer than the expected %d bytes" % [url, archive.bytes]
		to_file.store_buffer(chunk)
		written += chunk.size()
		got = written
	to_file.close()
	if written < archive.bytes:
		_again = true
		return "%s ended after %d of %d bytes" % [url, written, archive.bytes]
	return ""


# "https://host:port/path" as {scheme, host, port, authority, path}
static func _split(address: String) -> Dictionary:
	var scheme := address.get_slice("://", 0)
	var rest := address.get_slice("://", 1)
	var slash := rest.find("/")
	var authority := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var host := authority
	var port := 443 if scheme == "https" else 80
	if authority.contains(":"):
		host = authority.get_slice(":", 0)
		port = int(authority.get_slice(":", 1))
	return {"scheme": scheme, "host": host, "port": port, "authority": authority, "path": path}


func _open(client: HTTPClient, parts: Dictionary) -> String:
	var tls: TLSOptions = TLSOptions.client() if parts.scheme == "https" else null
	if client.connect_to_host(parts.host, parts.port, tls) != OK:
		return "can't reach %s" % url
	var since := Time.get_ticks_msec()
	while client.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
		if _stop:
			return "stopped"
		if Time.get_ticks_msec() - since > TIMEOUT_MS:
			return "can't reach %s within %d seconds" % [url, TIMEOUT_MS / 1000]
		client.poll()
		OS.delay_msec(1)
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		return "can't reach %s (%s)" % [url, _status(client.get_status())]
	return ""


static func _status(status: int) -> String:
	match status:
		HTTPClient.STATUS_CANT_RESOLVE: return "unknown host name"
		HTTPClient.STATUS_CANT_CONNECT: return "connection refused"
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR: return "TLS handshake failed"
		HTTPClient.STATUS_CONNECTION_ERROR: return "connection failed"
		_: return "status %d" % status


# "bytes 1000-1999/2000" starts at 1000
static func _starts(range: String, at: int) -> bool:
	var space := range.find(" ")
	var dash := range.find("-")
	return space >= 0 and dash > space and range.substr(space + 1, dash - space - 1).is_valid_int() and int(range.substr(space + 1, dash - space - 1)) == at


static func _sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var sha := HashingContext.new()
	sha.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		sha.update(f.get_buffer(64 * 1024))
	return sha.finish().hex_encode()


# The archive into the .unpacking folder, which nothing else reads. The archive's own list of its files is read once:
# Godot's ZIPReader looks for each file from the list's start, which took minutes for purr's few thousand.
func _unpack() -> String:
	_remove(_unpacked)
	DirAccess.make_dir_recursive_absolute(_unpacked)
	var zip := FileAccess.open(_part, FileAccess.READ)
	var entries := _entries(zip) if zip else []
	if entries.is_empty():
		return "%s isn't a zip archive" % url
	var made := {}   # The folders made so far
	for entry: Dictionary in entries:
		if _stop:
			return "stopped"
		var name: String = entry.name
		var parts := name.replace("\\", "/").split("/")
		if name.begins_with("/") or name.contains(":") or ".." in parts:
			_remove(_unpacked)
			return "%s has a file that would land outside its folder (%s)" % [url, name]
		var to := _unpacked.path_join(name)
		var within := to.trim_suffix("/") if name.ends_with("/") else to.get_base_dir()
		if not made.has(within):
			DirAccess.make_dir_recursive_absolute(within)
			made[within] = true
		if name.ends_with("/"):
			continue
		var bytes := _entry_bytes(zip, entry)
		if bytes.size() != int(entry.size):
			_remove(_unpacked)
			return "%s is damaged (%s can't be unpacked)" % [url, name]
		var out := FileAccess.open(to, FileAccess.WRITE)
		if out == null:
			return "can't write %s (%s)" % [to, error_string(FileAccess.get_open_error())]
		out.store_buffer(bytes)
		out.close()
		# A program stays one: everything in bin
		if OS.get_name() != "Windows" and name.begins_with("bin/"):
			FileAccess.set_unix_permissions(to, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER | FileAccess.UNIX_EXECUTE_OWNER |
				FileAccess.UNIX_READ_GROUP | FileAccess.UNIX_EXECUTE_GROUP | FileAccess.UNIX_READ_OTHER | FileAccess.UNIX_EXECUTE_OTHER)
	return ""


# The files a zip archive lists at its end (its central directory), each {name, method, crc, packed, size, at}; none
# where it isn't a zip. An archive over 4 GB or of over 65,535 files lists them another way, and purr's never is one.
static func _entries(zip: FileAccess) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var length := zip.get_length()
	var from := maxi(0, length - 65557)   # The end record is 22 bytes, then a comment of at most 65,535
	zip.seek(from)
	var last := zip.get_buffer(length - from)
	var end := last.size() - 22
	while end >= 0 and last.decode_u32(end) != 0x06054b50:
		end -= 1
	if end < 0:
		return found
	var count := last.decode_u16(end + 10)
	var bytes := last.decode_u32(end + 12)
	zip.seek(last.decode_u32(end + 16))
	var list := zip.get_buffer(bytes)
	var at := 0
	for i in count:
		if at + 46 > list.size() or list.decode_u32(at) != 0x02014b50:
			return []
		var name_bytes := list.decode_u16(at + 28)
		found.append({"method": list.decode_u16(at + 10), "crc": list.decode_u32(at + 16), "packed": list.decode_u32(at + 20),
			"size": list.decode_u32(at + 24), "at": list.decode_u32(at + 42),
			"name": list.slice(at + 46, at + 46 + name_bytes).get_string_from_utf8()})
		at += 46 + name_bytes + list.decode_u16(at + 30) + list.decode_u16(at + 32)
	return found


# One listed file's bytes; none where they can't be read. A packed one is given the header and the end of a gzip file,
# which has the same data between them and is what Godot unpacks by itself.
static func _entry_bytes(zip: FileAccess, entry: Dictionary) -> PackedByteArray:
	zip.seek(entry.at)
	var header := zip.get_buffer(30)
	if header.size() < 30 or header.decode_u32(0) != 0x04034b50:
		return PackedByteArray()
	zip.seek(int(entry.at) + 30 + header.decode_u16(26) + header.decode_u16(28))
	var packed := zip.get_buffer(entry.packed)
	if entry.method == 0 or entry.size == 0:
		return packed if entry.method == 0 else PackedByteArray()
	if entry.method != 8:
		return PackedByteArray()
	var gzip := PackedByteArray([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff])
	gzip.append_array(packed)
	var tail := PackedByteArray()
	tail.resize(8)
	tail.encode_u32(0, entry.crc)
	tail.encode_u32(4, entry.size)
	gzip.append_array(tail)
	return gzip.decompress(entry.size, FileAccess.COMPRESSION_GZIP)


# The unpacked folder becomes the purr's, in one step: a folder of that name is whole. Another editor may have made
# it meanwhile, and a virus scanner may hold a file of this one for a moment.
func _place() -> String:
	for tries in 41:
		if FileAccess.file_exists(command()):
			_remove(_unpacked)
			return ""
		# What is there without its purr is no folder this made whole: one made by hand and left half
		if DirAccess.dir_exists_absolute(folder):
			_remove(folder)
		if DirAccess.rename_absolute(_unpacked, folder) == OK:
			return ""
		OS.delay_msec(250)
	return "can't rename %s to %s" % [_unpacked, folder]


static func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_remove(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
