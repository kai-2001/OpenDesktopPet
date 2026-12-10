extends RefCounted

const PROBE_URL := "http://www.msftconnecttest.com/connecttest.txt"
const PROBE_EXPECTED_BODY := "Microsoft Connect Test"
const ONLINE := "online"
const PORTAL := "portal"
const OTHER_PORTAL := "other_portal"
const OFFLINE := "offline"
const REDIRECT_CODES := [301, 302, 303, 307, 308]
const HOST_CHARACTERS := "abcdefghijklmnopqrstuvwxyz0123456789.-"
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
	return PORTAL if page_points_to_host(body, portal_host) else OTHER_PORTAL


static func url_is_on_host(url: String, portal_host: String) -> bool:
	var authority := _authority(url)
	var expected := portal_host.strip_edges().to_lower()
	if authority.is_empty() or expected.is_empty():
		return false
	return authority == expected or (not expected.contains(":") and authority.get_slice(":", 0) == expected)


static func page_points_to_host(body: String, portal_host: String) -> bool:
	var page := body.to_lower()
	var marker := "//" + portal_host.strip_edges().to_lower()
	if marker == "//":
		return false
	var position := page.find(marker)
	while position != -1:
		var after := position + marker.length()
		if after >= page.length() or not HOST_CHARACTERS.contains(page[after]):
			return true
		position = page.find(marker, after)
	return false


static func settings_problem(settings: Dictionary) -> String:
	var portal_host := String(settings.get("portal_host", "")).strip_edges().to_lower()
	var host_pattern := RegEx.new()
	host_pattern.compile("^[a-z0-9]([a-z0-9.-]*[a-z0-9])?(:[0-9]{1,5})?$")
	if host_pattern.search(portal_host) == null:
		return "登入畫面網域格式不正確。"
	var login_url := String(settings.get("login_url", "")).strip_edges()
	if not url_is_on_host(login_url, portal_host):
		return "登入表單送出網址必須在登入畫面網域上。"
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
