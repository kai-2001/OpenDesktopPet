extends Node

const PortalRulesScript = preload("res://extensions/network_login/portal_rules.gd")

const SUCCESS_MESSAGE := "網路已重新登入。"
const FAILURE_MESSAGE := "網路自動登入失敗，請到「擴充」分頁檢查設定。"
const INCOMPLETE_MESSAGE := "網路自動登入還沒設定完成：%s"
const FAILURES_BEFORE_NOTICE := 3
const REQUEST_TIMEOUT_SECONDS := 10.0
const MAX_RESPONSE_BYTES := 256 * 1024
const MAX_LOG_BYTES := 256 * 1024

var probe_url := PortalRulesScript.PROBE_URL
var first_probe_delay := 5.0
var probe_interval := 60.0
var verify_delay := 3.0
var backoff_base_seconds := 60.0
var log_path := OS.get_environment("TEMP").path_join("OpenDesktopPet-network-login.log")

var _context
var _timer: Timer
var _probe: HTTPRequest
var _login: HTTPRequest
var _failures := 0
var _verifying := false
var _warned_incomplete := false


func activate(context) -> void:
	_context = context
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.timeout.connect(_probe_now)
	add_child(_timer)
	_probe = _new_request(_on_probe_completed)
	_login = _new_request(_on_login_completed)
	_log("started")
	_schedule(first_probe_delay)


func deactivate() -> void:
	_timer.stop()
	_probe.cancel_request()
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
	var verdict: String = PortalRulesScript.classify_probe(
		result, response_code, headers, body.get_string_from_utf8(), _setting("portal_host")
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
				_log_in()
		_:
			_schedule(probe_interval)


func _log_in() -> void:
	var settings := {
		"portal_host": _setting("portal_host"),
		"login_url": _setting("login_url"),
		"form_fields": _setting("form_fields"),
		"username": _setting("username"),
		"password": _context.read_secret("password"),
	}
	var problem: String = PortalRulesScript.settings_problem(settings)
	if not problem.is_empty():
		_log("not logging in: " + problem)
		if not _warned_incomplete:
			_warned_incomplete = true
			_context.say(INCOMPLETE_MESSAGE % problem)
		_schedule(probe_interval)
		return
	var body: String = PortalRulesScript.form_body(
		String(settings.form_fields), String(settings.username), String(settings.password)
	)
	_log("logging in at " + String(settings.login_url))
	var started := _login.request(
		String(settings.login_url),
		PackedStringArray(["Content-Type: application/x-www-form-urlencoded"]),
		HTTPClient.METHOD_POST,
		body
	)
	if started != OK:
		_record_failure()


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
