extends RefCounted

const PROBE_URL := "http://www.msftconnecttest.com/connecttest.txt"
const PROBE_EXPECTED_BODY := "Microsoft Connect Test"
const ONLINE := "online"
const PORTAL := "portal"
const OTHER_PORTAL := "other_portal"
const OFFLINE := "offline"
const REDIRECT_CODES := [301, 302, 303, 307, 308]
const MAX_BACKOFF_SECONDS := 1800.0


static func classify_probe(
	result: int, response_code: int, headers: PackedStringArray, body: String, portal_host: String
) -> String:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 \
			and body.strip_edges() == PROBE_EXPECTED_BODY:
		return ONLINE
	if result == HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED and response_code in REDIRECT_CODES:
		return PORTAL if url_is_on_host(_location(headers), portal_host) else OTHER_PORTAL
	if result != HTTPRequest.RESULT_SUCCESS:
		return OFFLINE
	return PORTAL if not portal_page_url(PackedStringArray(), body, portal_host).is_empty() else OTHER_PORTAL


static func portal_page_url(headers: PackedStringArray, body: String, portal_host: String) -> String:
	var location := _location(headers)
	if url_is_on_host(location, portal_host):
		return location
	var pattern := RegEx.new()
	pattern.compile("https?://[^\\s\"'<>]+")
	for found: RegExMatch in pattern.search_all(body):
		var url := _decode_html(found.get_string())
		if url_is_on_host(url, portal_host):
			return url
	return ""


static func redirect_location(headers: PackedStringArray, page_url: String) -> String:
	var location := _location(headers)
	return resolve_url(page_url, location) if not location.is_empty() else ""


static func form_action_url(html: String, page_url: String) -> String:
	var form := RegEx.new()
	form.compile("(?is)<form\\b[^>]*>")
	var found := form.search(html)
	if found == null:
		return ""
	var action := RegEx.new()
	action.compile("(?is)\\baction\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))")
	var action_found := action.search(found.get_string())
	if action_found == null:
		return page_url
	var value := action_found.get_string(1) + action_found.get_string(2) + action_found.get_string(3)
	return resolve_url(page_url, _decode_html(value.strip_edges()))


static func resolve_url(base_url: String, reference: String) -> String:
	var lowered := reference.to_lower()
	if lowered.begins_with("http://") or lowered.begins_with("https://"):
		return reference
	var scheme_end := base_url.find("://")
	if scheme_end == -1:
		return ""
	var path_start := base_url.find("/", scheme_end + 3)
	var origin := base_url if path_start == -1 else base_url.substr(0, path_start)
	if reference.is_empty():
		return base_url
	if reference.begins_with("//"):
		return base_url.substr(0, scheme_end + 1) + reference
	if reference.begins_with("/"):
		return origin + reference
	var base_path := "/" if path_start == -1 else base_url.substr(path_start).get_slice("?", 0)
	return origin + base_path.substr(0, base_path.rfind("/") + 1) + reference


static func cookies_from(headers: PackedStringArray) -> Dictionary:
	var cookies := {}
	for header: String in headers:
		if not header.to_lower().begins_with("set-cookie:"):
			continue
		var pair := header.substr("set-cookie:".length()).get_slice(";", 0).strip_edges()
		if pair.contains("="):
			cookies[pair.get_slice("=", 0).strip_edges()] = pair.substr(pair.find("=") + 1)
	return cookies


static func cookie_header(cookies: Dictionary) -> String:
	var pairs := PackedStringArray()
	for name: String in cookies:
		pairs.append("%s=%s" % [name, cookies[name]])
	return "; ".join(pairs)


static func origin_of(url: String) -> String:
	var authority := _authority(url)
	return "" if authority.is_empty() else url.get_slice("://", 0).to_lower() + "://" + authority


static func url_is_on_host(url: String, portal_host: String) -> bool:
	var authority := _authority(url)
	var expected := portal_host.strip_edges().to_lower()
	if authority.is_empty() or expected.is_empty():
		return false
	return authority == expected or (not expected.contains(":") and authority.get_slice(":", 0) == expected)


static func settings_problem(settings: Dictionary) -> String:
	var portal_host := String(settings.get("portal_host", "")).strip_edges().to_lower()
	var host_pattern := RegEx.new()
	host_pattern.compile("^[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?$")
	if host_pattern.search(portal_host) == null:
		return "登入畫面網域格式不正確。"
	var form_fields := String(settings.get("form_fields", ""))
	if not form_fields.contains("{username}") or not form_fields.contains("{password}"):
		return "表單欄位要包含 {username} 和 {password}。"
	if String(settings.get("username", "")).is_empty() or String(settings.get("password", "")).is_empty():
		return "還沒填帳號或密碼。"
	return ""


static func form_body(template: String, username: String, password: String) -> String:
	var pairs := PackedStringArray()
	for pair: String in template.strip_edges().split("&", false):
		var key := pair.get_slice("=", 0).uri_decode()
		var value := pair.substr(pair.find("=") + 1).uri_decode() if pair.contains("=") else ""
		value = value.replace("{username}", username).replace("{password}", password)
		pairs.append(key.uri_encode() + "=" + value.uri_encode())
	return "&".join(pairs)


static func backoff_seconds(failures: int, base_seconds: float) -> float:
	return minf(base_seconds * pow(2.0, maxi(failures - 1, 0)), MAX_BACKOFF_SECONDS)


static func _decode_html(text: String) -> String:
	return text.replace("&amp;", "&").replace("&#38;", "&").replace("&quot;", "\"").replace("&#39;", "'")


static func _location(headers: PackedStringArray) -> String:
	for header: String in headers:
		if header.to_lower().begins_with("location:"):
			return header.substr("location:".length()).strip_edges()
	return ""


static func _authority(url: String) -> String:
	var lowered := url.strip_edges().to_lower()
	for scheme: String in ["http://", "https://"]:
		if lowered.begins_with(scheme):
			var rest := lowered.substr(scheme.length())
			var end := rest.length()
			for separator: String in ["/", "?", "#"]:
				var found := rest.find(separator)
				if found != -1:
					end = mini(end, found)
			var authority := rest.substr(0, end)
			return "" if authority.contains("@") or authority.contains("\\") else authority
	return ""
