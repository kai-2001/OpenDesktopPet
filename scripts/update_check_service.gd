class_name UpdateCheckService
extends RefCounted


const REPOSITORY := "kai-2001/OpenDesktopPet"
const LATEST_RELEASE_URL := "https://api.github.com/repos/kai-2001/OpenDesktopPet/releases/latest"
const RELEASE_PAGE_PREFIX := "https://github.com/kai-2001/OpenDesktopPet/releases/tag/v"
const DOWNLOAD_PREFIX := "https://github.com/kai-2001/OpenDesktopPet/releases/download/v"
const PACKAGE_NAME_FORMAT := "OpenDesktopPet-v%s-windows-x64.zip"
const PACKAGE_HOST_SUFFIX := ".githubusercontent.com"
const PACKAGE_REQUEST_HEADERS := ["User-Agent: OpenDesktopPet"]
const MAX_PACKAGE_BYTES := 200 * 1024 * 1024
const PACKAGE_TIMEOUT_SECONDS := 600.0
const REQUEST_HEADERS := [
	"Accept: application/vnd.github+json",
	# GitHub rejects requests without a User-Agent, and Godot's default one
	# would reveal the engine version.
	"User-Agent: OpenDesktopPet",
]
const MAX_RESPONSE_BYTES := 512 * 1024
const REQUEST_TIMEOUT_SECONDS := 15.0

const RESULT_AVAILABLE := "available"
const RESULT_UP_TO_DATE := "up_to_date"
const RESULT_RATE_LIMITED := "rate_limited"
const RESULT_FAILED := "failed"


static func current_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "0.0.0"))


static func parse_version(text: String) -> PackedInt32Array:
	var pattern := RegEx.new()
	pattern.compile("^v?(\\d{1,4})\\.(\\d{1,4})\\.(\\d{1,4})$")
	var found := pattern.search(text.strip_edges())
	if found == null:
		return PackedInt32Array()
	return PackedInt32Array([
		int(found.get_string(1)), int(found.get_string(2)), int(found.get_string(3))
	])


static func is_newer(candidate: String, current: String) -> bool:
	var candidate_parts := parse_version(candidate)
	var current_parts := parse_version(current)
	if candidate_parts.is_empty() or current_parts.is_empty():
		return false
	for index in range(3):
		if candidate_parts[index] != current_parts[index]:
			return candidate_parts[index] > current_parts[index]
	return false


static func release_page_url(version: String) -> String:
	var parts := parse_version(version)
	if parts.is_empty():
		return ""
	return "%s%d.%d.%d" % [RELEASE_PAGE_PREFIX, parts[0], parts[1], parts[2]]


static func package_name(version: String) -> String:
	return PACKAGE_NAME_FORMAT % version


static func package_url(version: String) -> String:
	var parts := parse_version(version)
	if parts.is_empty():
		return ""
	var normalized := "%d.%d.%d" % [parts[0], parts[1], parts[2]]
	return "%s%s/%s" % [DOWNLOAD_PREFIX, normalized, package_name(normalized)]


static func is_allowed_package_redirect(url: String) -> bool:
	if not url.begins_with("https://"):
		return false
	var host := url.trim_prefix("https://").get_slice("/", 0)
	if host.contains("@") or host.contains(":") or host.contains("\\"):
		return false
	return host.ends_with(PACKAGE_HOST_SUFFIX) and host.length() > PACKAGE_HOST_SUFFIX.length()


static func next_package_step(
	result: int, response_code: int, headers: PackedStringArray
) -> Dictionary:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		return {"action": "done"}
	# With max_redirects = 0, Godot reports a redirect response as
	# RESULT_REDIRECT_LIMIT_REACHED instead of RESULT_SUCCESS.
	if result == HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED \
			and response_code in [301, 302, 303, 307, 308]:
		for header: String in headers:
			if header.to_lower().begins_with("location:"):
				var location := header.substr("location:".length()).strip_edges()
				if is_allowed_package_redirect(location):
					return {"action": "follow", "url": location}
	return {"action": "fail"}


static func _package_digest(release: Dictionary, version: String) -> Dictionary:
	var assets: Variant = release.get("assets", [])
	if not assets is Array:
		return {}
	var hex := RegEx.new()
	hex.compile("^sha256:([0-9a-fA-F]{64})$")
	for asset: Variant in assets:
		if not asset is Dictionary or String(asset.get("name", "")) != package_name(version):
			continue
		var found := hex.search(String(asset.get("digest", "")))
		var size := int(asset.get("size", 0))
		if found == null or size <= 0 or size > MAX_PACKAGE_BYTES:
			return {}
		return {"package_sha256": found.get_string(1).to_upper(), "package_size": size}
	return {}


static func evaluate_response(
	result: int, response_code: int, body: PackedByteArray, current: String
) -> Dictionary:
	if result != HTTPRequest.RESULT_SUCCESS:
		return {"status": RESULT_FAILED, "version": ""}
	if response_code == 403 or response_code == 429:
		return {"status": RESULT_RATE_LIMITED, "version": ""}
	if response_code != 200 or body.size() > MAX_RESPONSE_BYTES:
		return {"status": RESULT_FAILED, "version": ""}
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return {"status": RESULT_FAILED, "version": ""}
	var parsed: Variant = json.data
	if not parsed is Dictionary:
		return {"status": RESULT_FAILED, "version": ""}
	if bool(parsed.get("draft", false)) or bool(parsed.get("prerelease", false)):
		return {"status": RESULT_UP_TO_DATE, "version": ""}
	var parts := parse_version(String(parsed.get("tag_name", "")))
	if parts.is_empty():
		return {"status": RESULT_FAILED, "version": ""}
	var version := "%d.%d.%d" % [parts[0], parts[1], parts[2]]
	if is_newer(version, current):
		var available := {"status": RESULT_AVAILABLE, "version": version}
		available.merge(_package_digest(parsed, version))
		return available
	return {"status": RESULT_UP_TO_DATE, "version": version}
