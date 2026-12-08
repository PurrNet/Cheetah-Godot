## purrnet.dev, asked from Godot: the list of Godot packages, and a version of one downloaded and put in place
## (PurrNetCatalog.install_zip). Lives in the tree, as Godot's HTTPRequest does. notes/godot/packages-window.md.
@tool
class_name PurrNetClient
extends Node

## Where downloads go before they're put in place
const DOWNLOADS := "user://purrnet-packages"
const TIMEOUT := 60.0


## Who the kept key signs in as: {user: {username, is_admin, ...}, error: String}; user is empty when signed out
func fetch_me() -> Dictionary:
	if PurrNetAuth.api_key() == "":
		return {"user": {}, "error": ""}
	var got := await _ask(PurrNetCatalog.api() + "/me")
	if got.error != "":
		return {"user": {}, "error": got.error, "refused": got.get("code", 0) == 401}
	var user = JSON.parse_string(got.text)
	if typeof(user) != TYPE_DICTIONARY or str(user.get("username", "")) == "":
		return {"user": {}, "error": "purrnet.dev didn't say who is signed in: try again in a moment"}
	return {"user": user, "error": ""}


## {packages: Array[Dictionary], error: String}
func fetch_catalog() -> Dictionary:
	var got := await _ask(PurrNetCatalog.api() + "/packages?engine=godot")
	if got.error != "":
		return {"packages": [], "error": "The packages couldn't be listed: " + got.error}
	return PurrNetCatalog.parse(got.text)


## Makes a free PurrNet project called `name` for the signed-in account, as Unity's "Link free project" does:
## {project: {id, name, publicKey, ...}, error: String}
func create_project(name: String) -> Dictionary:
	var got := await _ask(PurrNetCatalog.api() + "/projects", "", JSON.stringify({"name": name}))
	if got.error != "":
		return {"project": {}, "error": "No project was made: " + got.error}
	var answer = JSON.parse_string(got.text)
	var project = answer.get("project") if typeof(answer) == TYPE_DICTIONARY else null
	# purrnet.dev says null for a key it has none of, and str(null) is "<null>": the types are checked
	if typeof(project) != TYPE_DICTIONARY or typeof(project.get("id")) != TYPE_STRING or project.id == "" \
			or typeof(project.get("publicKey")) != TYPE_STRING or project.publicKey == "":
		return {"project": {}, "error": "purrnet.dev made the project but didn't give its key: link it again in a moment, and if it stays so, tell PurrNet"}
	return {"project": project, "error": ""}


## Downloads a version of a package and puts it in addons/<addon>. "" or why it failed, said whole.
func install(package: Dictionary, version: Dictionary, addons := PurrNetCatalog.ADDONS) -> String:
	var name := str(package.get("display_name", package.addon))
	var what := "%s v%s" % [name, version.get("version", "?")]
	var asked := await _ask("%s/packages/%s/download?versionId=%s" % [PurrNetCatalog.api(),
		str(package.get("id", "")).uri_encode(), str(version.get("id", "")).uri_encode()])
	if asked.error != "":
		return "%s wasn't installed: %s" % [what, asked.error]
	var answer = JSON.parse_string(asked.text)
	if typeof(answer) != TYPE_DICTIONARY or str(answer.get("url", "")) == "":
		return "%s wasn't installed: purrnet.dev gave no download for it; try Refresh, and if it stays so, tell PurrNet" % what
	DirAccess.make_dir_recursive_absolute(DOWNLOADS)
	var file := DOWNLOADS.path_join("%s-%s.zip" % [package.addon, str(version.get("version", "")).validate_filename()])
	var got := await _ask(str(answer.url), file)
	if got.error != "":
		DirAccess.remove_absolute(file)
		return "%s wasn't downloaded: %s" % [what, got.error]
	var why := PurrNetCatalog.install_zip(file, package.addon, addons)
	DirAccess.remove_absolute(file)
	return "%s wasn't installed: %s" % [what, why] if why != "" else ""


# {text, error}: the body (or, with `to_file`, the body written there), or a sentence saying why not. With `post`, a
# POST of that JSON
func _ask(url: String, to_file := "", post := "") -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = TIMEOUT
	request.max_redirects = 8
	if to_file != "":
		request.download_file = to_file
	add_child(request)
	var headers := PackedStringArray(["User-Agent: PurrNet-Godot", "Accept: application/json"])
	# The key goes to purrnet.dev's API alone: a download link is another host's
	var key := PurrNetAuth.api_key()
	var signed_in := key != ""
	if signed_in and url.begins_with(PurrNetCatalog.api() + "/"):
		headers.append("Authorization: Bearer " + key)
	if post != "":
		headers.append("Content-Type: application/json")
	var sent := request.request(url, headers, HTTPClient.METHOD_POST, post) if post != "" else request.request(url, headers)
	if sent != OK:
		request.queue_free()
		return {"text": "", "error": "%s couldn't be asked: check the address and that this machine is online" % url.get_slice("?", 0)}
	var r: Array = await request.request_completed
	request.queue_free()
	var result: int = r[0]
	var code: int = r[1]
	var body: PackedByteArray = r[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"text": "", "error": _result(result)}
	var text := body.get_string_from_utf8() if to_file == "" else ""
	if code >= 200 and code < 300:
		return {"text": text, "error": ""}
	var said := ""
	var error = JSON.parse_string(text) if text != "" else null
	if typeof(error) == TYPE_DICTIONARY:
		said = str(error.get("error", error.get("message", "")))
	var why := ""
	match code:
		400:
			why = "purrnet.dev says %s (400)" % [said if said != "" else "it can't do that"]
		401:
			why = ("purrnet.dev says %s (401): this sign-in is no longer good; Sign Out, then Sign In again" if signed_in
				else "purrnet.dev says %s (401): sign in with your purrnet.dev account (Sign In, at the top of this window)") % [said if said != "" else "it needs a sign-in"]
		403:
			why = "purrnet.dev says %s (403): this package needs a membership your account doesn't have; see purrnet.dev/packages" % [said if said != "" else "you can't have it"]
		404:
			why = "purrnet.dev doesn't have it (404%s): try Refresh, as the list may have changed" % (", " + said if said != "" else "")
		429:
			why = "purrnet.dev was asked too often (429): wait a minute and try again"
		_:
			why = "purrnet.dev answered %d%s: try again in a moment" % [code, " (" + said + ")" if said != "" else ""]
	return {"text": "", "error": why, "code": code}


static func _result(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "purrnet.dev couldn't be reached: check that this machine is online"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "the secure connection to purrnet.dev failed: check the machine's date and time, and any proxy"
		HTTPRequest.RESULT_TIMEOUT:
			return "purrnet.dev didn't answer in %d s: try again" % int(TIMEOUT)
		HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR:
			return "the download couldn't be written to %s: check there's room on the disk" % ProjectSettings.globalize_path(DOWNLOADS)
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "the download was redirected too many times: try again"
	return "the connection failed (HTTPRequest result %d): try again" % result
