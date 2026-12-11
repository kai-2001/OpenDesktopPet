extends Node

const PortalRulesScript = preload("res://extensions/network_login/portal_rules.gd")

const SUCCESS_MESSAGE := "網路已重新登入。"
const FAILURE_MESSAGE := "網路自動登入失敗，請到「擴充」分頁檢查設定。"
const INCOMPLETE_MESSAGE := "網路自動登入還沒設定完成：%s"
const FAILURES_BEFORE_NOTICE := 3
const REQUEST_TIMEOUT_SECONDS := 10.0
const MAX_RESPONSE_BYTES := 256 * 1024
const MAX_LOG_BYTES := 256 * 1024
const MAX_PAGE_REDIRECTS := 3

var probe_url := PortalRulesScript.PROBE_URL
var first_probe_delay := 5.0
var probe_interval := 60.0
var verify_delay := 3.0
var backoff_base_seconds := 60.0
var log_path := OS.get_environment("TEMP").path_join("OpenDesktopPet-network-login.log")

var _context
var _timer: Timer
var _probe: HTTPRequest
var _page: HTTPRequest
var _login: HTTPRequest
var _failures := 0
var _verifying := false
var _warned_incomplete := false
var _page_url := ""
var _page_redirects := 0
var _cookies := {}


func activate(context) -> void:
	_context = context
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_probe_now)
	add_child(_timer)
	_probe = _new_request(_on_probe_completed)
	_page = _new_request(_on_page_completed)
	_login = _new_request(_on_login_completed)
	_log("started")
	_schedule(first_probe_delay)


func deactivate() -> void:
	_timer.stop()
	_probe.cancel_request()
	_page.cancel_request()
	_login.cancel_request()
	_log("stopped")


func settings_changed() -> void:
	_failures = 0
	_verifying = false
	_warned_incomplete = false
	_log("settings changed")
	_schedule(0.1)


func _new_request(on_completed: Callable) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = REQUEST_TIMEOUT_SECONDS
	request.body_size_limit = MAX_RESPONSE_BYTES
	request.request_completed.connect(on_completed)
	add_child(request)
	return request


func _schedule(seconds: float) -> void:
	_timer.start(maxf(seconds, 0.05))


func _probe_now() -> void:
	_probe.cancel_request()
	if _probe.request(probe_url) != OK:
		_log("probe could not start")
		_schedule(probe_interval)


func _on_probe_completed(
	result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray
) -> void:
	var text := body.get_string_from_utf8()
	var verdict: String = PortalRulesScript.classify_probe(
		result, response_code, headers, text, _setting("portal_host")
	)
	var was_verifying := _verifying
	_verifying = false
	_log("probe %s (result=%d code=%d)" % [verdict, result, response_code])
	match verdict:
		PortalRulesScript.ONLINE:
			if was_verifying:
				_context.say(SUCCESS_MESSAGE)
			_failures = 0
			_schedule(probe_interval)
		PortalRulesScript.PORTAL:
			if was_verifying:
				_record_failure()
			else:
				_log_in(PortalRulesScript.portal_page_url(headers, text, _setting("portal_host")))
		_:
			_schedule(probe_interval)


func _log_in(portal_page_url: String) -> void:
	var problem: String = PortalRulesScript.settings_problem(_login_settings())
	if not problem.is_empty():
		_log("not logging in: " + problem)
		if not _warned_incomplete:
			_warned_incomplete = true
			_context.say(INCOMPLETE_MESSAGE % problem)
		_schedule(probe_interval)
		return
	_cookies = {}
	_page_redirects = 0
	_open_page(portal_page_url)


func _open_page(url: String) -> void:
	_page_url = url
	_log("opening the login page")
	if _page.request(url) != OK:
		_record_failure()


func _on_page_completed(
	result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray
) -> void:
	_cookies.merge(PortalRulesScript.cookies_from(headers), true)
	var portal_host := _setting("portal_host")
	var next_page: String = PortalRulesScript.redirect_location(headers, _page_url)
	if not next_page.is_empty() and _page_redirects < MAX_PAGE_REDIRECTS:
		if not PortalRulesScript.url_is_on_host(next_page, portal_host):
			_log("the login page redirected away from the portal host")
			_record_failure()
			return
		_page_redirects += 1
		_open_page(next_page)
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		_log("the login page did not open (result=%d code=%d)" % [result, response_code])
		_record_failure()
		return
	var action: String = PortalRulesScript.form_action_url(body.get_string_from_utf8(), _page_url)
	if action.is_empty():
		_log("the login page has no form")
		_record_failure()
		return
	if not PortalRulesScript.url_is_on_host(action, portal_host):
		_log("the login form posts away from the portal host")
		_record_failure()
		return
	_send_form(action)


func _send_form(action: String) -> void:
	var settings := _login_settings()
	var body: String = PortalRulesScript.form_body(
		String(settings.form_fields), String(settings.username), String(settings.password)
	)
	var headers := PackedStringArray([
		"Content-Type: application/x-www-form-urlencoded",
		"Origin: " + PortalRulesScript.origin_of(_page_url),
		"Referer: " + _page_url,
	])
	if not _cookies.is_empty():
		headers.append("Cookie: " + PortalRulesScript.cookie_header(_cookies))
	_log("sending the login form")
	if _login.request(action, headers, HTTPClient.METHOD_POST, body) != OK:
		_record_failure()


func _login_settings() -> Dictionary:
	return {
		"portal_host": _setting("portal_host"),
		"form_fields": _setting("form_fields"),
		"username": _setting("username"),
		"password": _context.read_secret("password"),
	}


func _on_login_completed(
	result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray
) -> void:
	_log("login answered (result=%d code=%d)" % [result, response_code])
	_verifying = true
	_schedule(verify_delay)


func _record_failure() -> void:
	_failures += 1
	var wait: float = PortalRulesScript.backoff_seconds(_failures, backoff_base_seconds)
	_log("login failed %d time(s); next try in %d s" % [_failures, int(wait)])
	if _failures == FAILURES_BEFORE_NOTICE:
		_context.say(FAILURE_MESSAGE)
	_schedule(wait)


func _setting(key: String) -> String:
	return String(_context.get_setting(key, "")).strip_edges()


func _log(message: String) -> void:
	if log_path.is_empty():
		return
	var file := FileAccess.open(log_path, FileAccess.READ_WRITE) if FileAccess.file_exists(log_path) else null
	if file == null or file.get_length() > MAX_LOG_BYTES:
		file = FileAccess.open(log_path, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line("%s %s" % [Time.get_datetime_string_from_system(), message])
	file.close()
