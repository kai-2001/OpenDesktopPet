class_name UpdateCheckCoordinator
extends Node


const UpdateCheckServiceScript = preload("res://scripts/update_check_service.gd")
const UpdateInstallerScript = preload("res://scripts/update_installer.gd")
const UI_SETTINGS_PATH := "user://ui_settings.cfg"
const SETTINGS_SECTION := "update"
const AUTO_CHECK_INTERVAL_SECONDS := 24 * 60 * 60
const STARTUP_CHECK_DELAY_SECONDS := 30.0
const SCHEDULE_TICK_SECONDS := 15.0 * 60.0
const RATE_LIMIT_RETRY_SECONDS := 60 * 60
const PROGRESS_REFRESH_SECONDS := 0.5

const STATE_IDLE := "idle"
const STATE_CHECKING := "checking"
const STATE_DOWNLOADING := "downloading"
const STATE_INSTALLING := "installing"

signal state_changed
signal update_found(version: String)
signal update_installed(version: String)

var auto_check_enabled := false
var skipped_version := ""
var notified_version := ""
var latest_version := ""
var latest_package_sha256 := ""
var latest_package_size := 0
var install_error := ""
var installer = UpdateInstallerScript.new()
var last_check_at := 0
var last_result := ""
var state := STATE_IDLE
var settings_path := UI_SETTINGS_PATH
var _request: HTTPRequest
var _package_request: HTTPRequest
var _progress_timer: Timer
var _schedule_timer: Timer
var _can_install := false
var _automatic_request := false
var _retry_after := 0


func _ready() -> void:
	load_settings()
	_request = HTTPRequest.new()
	_request.name = "GitHubReleaseRequest"
	_request.use_threads = true
	_request.max_redirects = 0
	_request.body_size_limit = UpdateCheckServiceScript.MAX_RESPONSE_BYTES
	_request.timeout = UpdateCheckServiceScript.REQUEST_TIMEOUT_SECONDS
	add_child(_request)
	_request.request_completed.connect(_on_request_completed)
	_package_request = HTTPRequest.new()
	_package_request.name = "GitHubPackageRequest"
	_package_request.use_threads = true
	_package_request.max_redirects = 0
	_package_request.body_size_limit = UpdateCheckServiceScript.MAX_PACKAGE_BYTES
	_package_request.timeout = UpdateCheckServiceScript.PACKAGE_TIMEOUT_SECONDS
	add_child(_package_request)
	_package_request.request_completed.connect(_on_package_request_completed)
	_progress_timer = Timer.new()
	_progress_timer.name = "UpdateDownloadProgress"
	_progress_timer.wait_time = PROGRESS_REFRESH_SECONDS
	add_child(_progress_timer)
	_progress_timer.timeout.connect(func() -> void: state_changed.emit())
	_can_install = installer.can_install()
	if installer.supported_build:
		installer.remove_leftovers()
	_schedule_timer = Timer.new()
	_schedule_timer.name = "UpdateCheckSchedule"
	_schedule_timer.wait_time = STARTUP_CHECK_DELAY_SECONDS
	add_child(_schedule_timer)
	_schedule_timer.timeout.connect(_run_scheduled_check)
	if _may_check_without_being_asked():
		_schedule_timer.start()


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return
	auto_check_enabled = bool(config.get_value(SETTINGS_SECTION, "auto_check", false))
	skipped_version = String(config.get_value(SETTINGS_SECTION, "skipped_version", ""))
	notified_version = String(config.get_value(SETTINGS_SECTION, "notified_version", ""))
	latest_version = String(config.get_value(SETTINGS_SECTION, "latest_version", ""))
	latest_package_sha256 = String(config.get_value(SETTINGS_SECTION, "latest_package_sha256", ""))
	latest_package_size = int(config.get_value(SETTINGS_SECTION, "latest_package_size", 0))
	last_check_at = int(config.get_value(SETTINGS_SECTION, "last_check_at", 0))
	if not UpdateCheckServiceScript.is_newer(
		latest_version, UpdateCheckServiceScript.current_version()
	):
		latest_version = ""
		latest_package_sha256 = ""
		latest_package_size = 0


func set_auto_check_enabled(value: bool) -> void:
	auto_check_enabled = value
	_save_settings()
	state_changed.emit()


func check_now(automatic := false) -> bool:
	if is_busy() or _request == null:
		return false
	if automatic and not _is_scheduled_check_due():
		return false
	var error := _request.request(
		UpdateCheckServiceScript.LATEST_RELEASE_URL,
		PackedStringArray(UpdateCheckServiceScript.REQUEST_HEADERS),
		HTTPClient.METHOD_GET
	)
	if error != OK:
		last_result = UpdateCheckServiceScript.RESULT_FAILED
		state_changed.emit()
		return false
	_automatic_request = automatic
	state = STATE_CHECKING
	state_changed.emit()
	return true


func skip_latest_version() -> void:
	if latest_version.is_empty():
		return
	skipped_version = latest_version
	_save_settings()
	state_changed.emit()


func is_busy() -> bool:
	return state != STATE_IDLE


func can_install_update() -> bool:
	return _can_install and has_update() and not latest_package_sha256.is_empty()


func install_latest() -> bool:
	if is_busy() or not can_install_update():
		return false
	install_error = ""
	if not installer.can_write_install_directory():
		_fail_install(UpdateInstallerScript.ERROR_NOT_WRITABLE)
		return false
	if not _request_package(UpdateCheckServiceScript.package_url(latest_version)):
		_fail_install(UpdateInstallerScript.ERROR_VERIFY)
		return false
	state = STATE_DOWNLOADING
	_progress_timer.start()
	state_changed.emit()
	return true


func has_update() -> bool:
	return not latest_version.is_empty() and latest_version != skipped_version


func release_page_url() -> String:
	return UpdateCheckServiceScript.release_page_url(latest_version)


func status_text() -> String:
	if state == STATE_CHECKING:
		return "正在向 GitHub 查詢最新版本…"
	if state == STATE_DOWNLOADING:
		return "正在下載 v%s…（%d%%）" % [latest_version, _download_percent()]
	if state == STATE_INSTALLING:
		return "正在安裝 v%s，完成後桌寵會自動重新開啟…" % latest_version
	match install_error:
		UpdateInstallerScript.ERROR_NOT_WRITABLE:
			return "無法寫入桌寵所在的資料夾，請按「前往下載頁」手動更新。"
		UpdateInstallerScript.ERROR_VERIFY:
			return "下載失敗或檔案驗證不符，請稍後再試或前往下載頁手動更新。"
		UpdateInstallerScript.ERROR_PACKAGE, UpdateInstallerScript.ERROR_SWAP:
			return "無法替換程式檔，已保留目前版本。請關閉其他開著這個資料夾的程式後再試，或前往下載頁手動更新。"
	if has_update():
		return "有新版本 v%s 可以下載。" % latest_version
	match last_result:
		UpdateCheckServiceScript.RESULT_UP_TO_DATE:
			return "已是最新版本。"
		UpdateCheckServiceScript.RESULT_AVAILABLE:
			return "已略過 v%s，之後有更新的版本會再提示。" % skipped_version
		UpdateCheckServiceScript.RESULT_RATE_LIMITED:
			return "GitHub 暫時限制查詢次數，請稍後再試。"
		UpdateCheckServiceScript.RESULT_FAILED:
			return "無法連線到 GitHub，請確認網路後再試。"
	if last_check_at > 0:
		return "上次檢查：%s" % Time.get_datetime_string_from_unix_time(
			last_check_at + _local_offset_seconds(), true
		)
	return "尚未檢查。"


func apply_result(evaluation: Dictionary, automatic: bool) -> void:
	state = STATE_IDLE
	last_result = String(evaluation.get("status", UpdateCheckServiceScript.RESULT_FAILED))
	if last_result == UpdateCheckServiceScript.RESULT_AVAILABLE \
			or last_result == UpdateCheckServiceScript.RESULT_UP_TO_DATE:
		last_check_at = int(Time.get_unix_time_from_system())
	if last_result == UpdateCheckServiceScript.RESULT_RATE_LIMITED:
		_retry_after = int(Time.get_unix_time_from_system()) + RATE_LIMIT_RETRY_SECONDS
	if last_result == UpdateCheckServiceScript.RESULT_AVAILABLE:
		latest_version = String(evaluation.get("version", ""))
		latest_package_sha256 = String(evaluation.get("package_sha256", ""))
		latest_package_size = int(evaluation.get("package_size", 0))
	elif last_result == UpdateCheckServiceScript.RESULT_UP_TO_DATE:
		latest_version = ""
		latest_package_sha256 = ""
		latest_package_size = 0
	var should_notify := has_update() and (
		not automatic or latest_version != notified_version
	)
	if should_notify:
		notified_version = latest_version
	_save_settings()
	state_changed.emit()
	if should_notify:
		update_found.emit(latest_version)


func _is_scheduled_check_due() -> bool:
	if not auto_check_enabled:
		return false
	var now := int(Time.get_unix_time_from_system())
	if now < _retry_after:
		return false
	return last_check_at <= 0 or now - last_check_at >= AUTO_CHECK_INTERVAL_SECONDS


func _run_scheduled_check() -> void:
	if installer.supported_build and not is_busy():
		installer.remove_leftovers()
	if _schedule_timer.wait_time != SCHEDULE_TICK_SECONDS:
		_schedule_timer.wait_time = SCHEDULE_TICK_SECONDS
		_schedule_timer.start()
	check_now(true)


func _on_request_completed(
	result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray
) -> void:
	apply_result(
		UpdateCheckServiceScript.evaluate_response(
			result, response_code, body, UpdateCheckServiceScript.current_version()
		),
		_automatic_request
	)


func _request_package(url: String) -> bool:
	if url.is_empty():
		return false
	_package_request.download_file = installer.package_path()
	return _package_request.request(
		url,
		PackedStringArray(UpdateCheckServiceScript.PACKAGE_REQUEST_HEADERS),
		HTTPClient.METHOD_GET
	) == OK


func _on_package_request_completed(
	result: int, response_code: int, headers: PackedStringArray, _body: PackedByteArray
) -> void:
	var step := UpdateCheckServiceScript.next_package_step(result, response_code, headers)
	match String(step.get("action", "fail")):
		"follow":
			if not _request_package(String(step.get("url", ""))):
				_fail_install(UpdateInstallerScript.ERROR_VERIFY)
		"done":
			_install_downloaded_package()
		_:
			_fail_install(UpdateInstallerScript.ERROR_VERIFY)


func _install_downloaded_package() -> void:
	_progress_timer.stop()
	if not installer.verify_package(latest_package_sha256, latest_package_size):
		_fail_install(UpdateInstallerScript.ERROR_VERIFY)
		return
	state = STATE_INSTALLING
	state_changed.emit()
	var error: String = installer.install()
	if error != UpdateInstallerScript.ERROR_NONE:
		_fail_install(error)
		return
	OS.create_process(installer.installed_executable_path(), [])
	update_installed.emit(latest_version)


func _fail_install(error: String) -> void:
	_progress_timer.stop()
	install_error = error
	state = STATE_IDLE
	state_changed.emit()


func _download_percent() -> int:
	if latest_package_size <= 0:
		return 0
	return clampi(
		floori(_package_request.get_downloaded_bytes() * 100.0 / latest_package_size), 0, 100
	)


func _save_settings() -> void:
	var config := ConfigFile.new()
	config.load(settings_path)
	config.set_value(SETTINGS_SECTION, "auto_check", auto_check_enabled)
	config.set_value(SETTINGS_SECTION, "skipped_version", skipped_version)
	config.set_value(SETTINGS_SECTION, "notified_version", notified_version)
	config.set_value(SETTINGS_SECTION, "latest_version", latest_version)
	config.set_value(SETTINGS_SECTION, "latest_package_sha256", latest_package_sha256)
	config.set_value(SETTINGS_SECTION, "latest_package_size", latest_package_size)
	config.set_value(SETTINGS_SECTION, "last_check_at", last_check_at)
	config.save(settings_path)


func _local_offset_seconds() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60


func _may_check_without_being_asked() -> bool:
	return DisplayServer.get_name() != "headless"
