class_name AgentIntegrationController
extends RefCounted

const LocalAgentNotificationReceiverScript = preload("res://scripts/local_agent_notification_receiver.gd")
const AgentNotificationRouterScript = preload("res://scripts/agent_notification_router.gd")
const CodexHookTrustServiceScript = preload("res://scripts/codex_hook_trust_service.gd")
const AgentChannelCatalogScript = preload("res://scripts/agent_channel_catalog.gd")
const UpdateCheckServiceScript = preload("res://scripts/update_check_service.gd")
const UI_SETTINGS_PATH := "user://ui_settings.cfg"
const DEFAULT_PORT := 38571
const MIN_PORT := 1024
const MAX_PORT := 65535
const RUNTIME_FILE_NAME := "open_desktop_pet_runtime.json"
const RUNTIME_HELPER_FILE_NAME := "open_desktop_pet_runtime.ps1"
const RUNTIME_SCHEMA_VERSION := 1
const INSTALLED_VERSIONS_FILE_NAME := "installed_bridge_versions.json"
const CODEX_INSTALL_MARKER := "open_desktop_pet_codex_installed.txt"
const COPILOT_INSTALL_MARKER := "open_desktop_pet_copilot_installed.txt"
const OPENCODE_INSTALL_MARKER := "open_desktop_pet_opencode_installed.txt"
const CLAUDE_CODE_INSTALL_MARKER := "open_desktop_pet_claude_code_installed.txt"
const GEMINI_CLI_INSTALL_MARKER := "open_desktop_pet_gemini_cli_installed.txt"
const AGY_INSTALL_MARKER := "open_desktop_pet_antigravity_cli_installed.txt"
const PI_INSTALL_MARKER := "open_desktop_pet_pi_installed.txt"
const PI_EXTENSION_FILE_NAME := "open-desktop-pet.ts"
const PI_EXTENSION_MARKER := "OpenDesktopPet Pi notification extension"
const LEGACY_PI_EXTENSION_MARKER := "OpenDesktopPet Pi Codex notification extension"
const CODEX_HOOK_CONFIG_FILE_NAME := "hooks.json"
const CODEX_STOP_SCRIPT_FILE_NAME := "codex_stop_notify.ps1"
const COPILOT_NOTIFY_TOOL_FILE_NAME := "vscode_agent_notify.ps1"
const PI_EXTENSION_TOOL_FILE_NAME := "pi_agent_notify.ts"
const CODEX_HOOK_REVIEW_TOOL_FILE_NAME := "codex_hook_review.ps1"
const CODEX_SETUP_SETTINGS_SECTION := "codex_setup"
const CODEX_QUERY_RETRY_DELAY_MS := 1000
const COPILOT_HOOK_CONFIG_FILE_NAME := "open-desktop-pet.json"
const COPILOT_NOTIFY_SCRIPT_FILE_NAME := "vscode_copilot_notify.ps1"
const OPENCODE_PLUGIN_FILE_NAME := "open-desktop-pet.js"
const OPENCODE_NOTIFY_SCRIPT_FILE_NAME := "opencode_notify.ps1"
const CLAUDE_CODE_NOTIFY_SCRIPT_FILE_NAME := "claude_code_notify.ps1"
const CLAUDE_CODE_SETTINGS_FILE_NAME := "settings.json"
const GEMINI_CLI_NOTIFY_SCRIPT_FILE_NAME := "gemini_cli_notify.ps1"
const GEMINI_CLI_SETTINGS_FILE_NAME := "settings.json"
const AGY_NOTIFY_SCRIPT_FILE_NAME := "antigravity_cli_notify.ps1"
const AGY_HOOKS_FILE_NAME := "hooks.json"
const AGY_HOOK_NAME := "open-desktop-pet"
const CODEX_URI := "vscode://command/chatgpt.openSidebar"
const CLAUDE_CODE_VSCODE_URI := "vscode://anthropic.claude-code/open"
const REACTION_DONE := "agent_done"
const REACTION_WAITING := "agent_waiting"
const REACTION_ERROR := "failed"
const TARGET_VSCODE := AgentNotificationRouterScript.TARGET_VSCODE
const TARGET_CODEX_APP := AgentNotificationRouterScript.TARGET_CODEX_APP
const TARGET_TERMINAL := AgentNotificationRouterScript.TARGET_TERMINAL
const TARGET_OPENCODE_APP := AgentNotificationRouterScript.TARGET_OPENCODE_APP
const TARGET_CLAUDE_APP := AgentNotificationRouterScript.TARGET_CLAUDE_APP

signal notification_received(
	message: String, reaction_action: String, target_app: String, agent: String
)
signal state_changed
signal configuration_failed(target_name: String)
signal codex_unavailable(target_name: String, message: String)
signal codex_trust_required(target_name: String, status: String, message: String)
signal codex_trust_ready(target_name: String, target_app: String)
signal codex_trust_refresh_required(target_name: String, status: String, message: String)
signal codex_status_check_failed(target_name: String, message: String)
signal executable_path_detection_started(targets: Array)
signal executable_path_detection_finished(targets: Array)

# `enabled` and `executable_path` remain compatibility aliases for older saves.
var enabled := false
var codex_enabled := false
var codex_app_enabled := false
var terminal_codex_enabled := false
var terminal_opencode_enabled := false
var vscode_opencode_enabled := false
var opencode_app_enabled := false
var copilot_enabled := false
var claude_vscode_enabled := false
var claude_app_enabled := false
var claude_terminal_enabled := false
var gemini_terminal_enabled := false
var agy_terminal_enabled := false
var pi_codex_enabled := false
var port := DEFAULT_PORT
var executable_path := ""
var codex_app_executable_path := ""
var terminal_executable_path := ""
var opencode_app_executable_path := ""
var claude_app_executable_path := ""
var _receiver
var _last_event_id := ""
var _active_target_app := TARGET_VSCODE
var _active_agent := "codex"
var _window_activator
var _codex_hook_trust_service = CodexHookTrustServiceScript.new()
var _pending_codex_target := ""
var _pending_codex_target_name := ""
var _codex_setup_thread: Thread
var _codex_setup_mode := ""
var _codex_setup_target := ""
var _codex_setup_target_name := ""
var _runtime_instance_id := ""
var _executable_path_detection_thread: Thread
var _active_executable_path_detection_targets: Array[String] = []
var _pending_executable_path_detection_targets: Array[String] = []


func _init() -> void:
	_runtime_instance_id = "%d-%d" % [OS.get_process_id(), Time.get_ticks_msec()]
	if ClassDB.class_exists("WindowsWindowActivator"):
		_window_activator = ClassDB.instantiate("WindowsWindowActivator")


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(UI_SETTINGS_PATH) == OK:
		for channel: Dictionary in AgentChannelCatalogScript.CHANNELS:
			set(channel["property"], bool(config.get_value(
				channel["settings_section"], "enabled", false
			)))
		# VS Code Codex used to be the only Codex target and saved codex.enabled.
		codex_enabled = bool(config.get_value(
			"codex", "vscode_enabled", config.get_value("codex", "enabled", false)
		))
		_pending_codex_target = String(config.get_value(
			CODEX_SETUP_SETTINGS_SECTION, "pending_target", ""
		))
		_pending_codex_target_name = String(config.get_value(
			CODEX_SETUP_SETTINGS_SECTION, "pending_target_name", ""
		))
		if not _is_codex_notification_target(_pending_codex_target):
			_clear_pending_codex_enable()
		port = normalize_port(int(config.get_value("codex", "port", DEFAULT_PORT)))
		executable_path = _normalize_executable_path(String(config.get_value(
			"codex", "vscode_executable_path", config.get_value("codex", "executable_path", "")
		)))
		codex_app_executable_path = _normalize_executable_path(String(
			config.get_value("codex_app", "executable_path", "")
		))
		terminal_executable_path = _normalize_executable_path(String(
			config.get_value("codex_terminal", "executable_path", "")
		))
		opencode_app_executable_path = _normalize_executable_path(String(
			config.get_value("opencode_app", "executable_path", "")
		))
		claude_app_executable_path = _normalize_executable_path(String(
			config.get_value("claude_code_app", "executable_path", "")
		))
	# Older builds stored the internal Codex.exe path for the desktop app.
	# The visible ChatGPT/Codex desktop window is ChatGPT.exe, so migrate it
	# when both executables are in the same Windows App package.
	codex_app_executable_path = _migrate_codex_app_executable_path(
		codex_app_executable_path
	)
	enabled = codex_enabled
	_save_settings()
	_ensure_enabled_configurations()
	# AppX packages can be replaced by Windows Update while the saved
	# executable path still points at the previous package version. Refresh
	# enabled targets during startup so notifications never become clickable
	# only after the user toggles the integration off and on again.
	refresh_enabled_executable_paths_if_invalid()
	_refresh_runtime_registration()


func poll() -> void:
	_poll_codex_setup()
	_poll_executable_path_detection()
	if _receiver != null:
		_receiver.poll()


func shutdown() -> void:
	_stop_codex_setup()
	_stop_executable_path_detection()
	_stop_receiver()
	_remove_runtime_if_owned()


func is_channel_enabled(channel_id: String) -> bool:
	var channel := AgentChannelCatalogScript.channel(channel_id)
	return not channel.is_empty() and bool(get(channel["property"]))


func set_channel_enabled(channel_id: String, value: bool) -> void:
	var channel := AgentChannelCatalogScript.channel(channel_id)
	if channel.is_empty():
		return
	var setup := String(channel["setup"])
	var target := String(channel["target"])
	if setup == AgentChannelCatalogScript.SETUP_CODEX and value and _may_change_user_agent_setup():
		_begin_codex_enable(target, channel["setup_name"])
	else:
		if setup == AgentChannelCatalogScript.SETUP_CODEX:
			_set_codex_target_enabled(target, value)
		elif value and _may_change_user_agent_setup() \
				and not _ensure_setup_configuration(setup, channel["setup_name"]):
			set(channel["property"], false)
		else:
			set(channel["property"], value)
		_persist_agent_state()
	if value:
		var targets: Array[String] = [target]
		refresh_executable_paths_if_invalid(targets)


func get_codex_hook_trust_status() -> Dictionary:
	if not is_codex_configured():
		return {
			"status": CodexHookTrustServiceScript.STATUS_MISSING,
			"message": "尚未安裝桌寵的 Codex Stop Hook。",
			"enabled": false,
			"trust_status": "",
		}
	return _codex_hook_trust_service.query_status(
		_tool_path(CODEX_HOOK_REVIEW_TOOL_FILE_NAME),
		_codex_status_working_directory()
	)


func get_codex_availability_status() -> Dictionary:
	return _codex_hook_trust_service.query_availability(
		_tool_path(CODEX_HOOK_REVIEW_TOOL_FILE_NAME),
		_codex_status_working_directory()
	)


func open_codex_hook_review() -> bool:
	var opened := _codex_hook_trust_service.open_review(
		_tool_path(CODEX_HOOK_REVIEW_TOOL_FILE_NAME)
	)
	if opened and not _pending_codex_target.is_empty():
		state_changed.emit()
	return opened


func recheck_pending_codex_trust() -> bool:
	if _pending_codex_target.is_empty() or is_codex_setup_busy():
		return false
	return _start_codex_setup(
		"recheck", _pending_codex_target, _pending_codex_target_name
	)


func cancel_pending_codex_enable() -> void:
	_clear_pending_codex_enable()
	_persist_agent_state()


func has_pending_codex_trust() -> bool:
	return not _pending_codex_target.is_empty()


func is_codex_setup_busy() -> bool:
	return _codex_setup_thread != null


func get_settings_snapshot() -> Dictionary:
	var channels := {}
	for channel: Dictionary in AgentChannelCatalogScript.CHANNELS:
		channels[channel["id"]] = bool(get(channel["property"]))
	var executable_paths := {}
	for target: Dictionary in AgentChannelCatalogScript.TARGETS:
		executable_paths[target["target"]] = String(get(target["property"]))
	return {
		"channels": channels,
		"executable_paths": executable_paths,
		"port": port,
	}


func set_port(value: int) -> void:
	port = normalize_port(value)
	_persist_agent_state()


func set_target_executable_path(target: String, value: String) -> void:
	_set_executable_path_for_target(target, _normalize_executable_path(value))
	_save_settings()
	_publish_runtime_if_running()
	state_changed.emit()


func refresh_enabled_executable_paths_if_invalid() -> void:
	var targets: Array[String] = []
	for channel: Dictionary in AgentChannelCatalogScript.CHANNELS:
		if bool(get(channel["property"])) and not targets.has(channel["target"]):
			targets.append(channel["target"])
	refresh_executable_paths_if_invalid(targets)


func refresh_executable_paths_if_invalid(targets: Array[String]) -> void:
	var invalid_targets := _invalid_executable_path_targets(targets)
	if invalid_targets.is_empty():
		return
	if _executable_path_detection_thread != null:
		for target: String in invalid_targets:
			if not _pending_executable_path_detection_targets.has(target):
				_pending_executable_path_detection_targets.append(target)
		return
	_start_executable_path_detection(invalid_targets)


func _invalid_executable_path_targets(targets: Array[String]) -> Array[String]:
	var invalid_targets: Array[String] = []
	for target: String in targets:
		if not invalid_targets.has(target) \
				and not _has_valid_executable_path(_executable_path_for_target(target)):
			invalid_targets.append(target)
	return invalid_targets


func _start_executable_path_detection(targets: Array[String]) -> void:
	var path_snapshot := {}
	for target: String in targets:
		path_snapshot[target] = _executable_path_for_target(target)
	_active_executable_path_detection_targets = targets.duplicate()
	_executable_path_detection_thread = Thread.new()
	var start_error := _executable_path_detection_thread.start(
		Callable(self, "_detect_invalid_executable_paths").bind(path_snapshot)
	)
	if start_error != OK:
		_executable_path_detection_thread = null
		_active_executable_path_detection_targets.clear()
		return
	executable_path_detection_started.emit(
		_active_executable_path_detection_targets.duplicate()
	)


func _detect_invalid_executable_paths(path_snapshot: Dictionary) -> Dictionary:
	var detected_paths := {}
	for target: String in path_snapshot.keys():
		detected_paths[target] = _detect_executable_path(target)
	return detected_paths


func _detect_executable_path(target: String) -> String:
	match target:
		TARGET_VSCODE:
			return detect_vscode_executable()
		TARGET_CODEX_APP:
			return detect_codex_app_executable()
		TARGET_TERMINAL:
			return detect_terminal_executable()
		TARGET_OPENCODE_APP:
			return detect_opencode_app_executable()
		TARGET_CLAUDE_APP:
			return detect_claude_app_executable()
	return ""


func _poll_executable_path_detection() -> void:
	if _executable_path_detection_thread == null \
			or _executable_path_detection_thread.is_alive():
		return
	var detected_paths: Dictionary = _executable_path_detection_thread.wait_to_finish()
	_executable_path_detection_thread = null
	var finished_targets := _active_executable_path_detection_targets.duplicate()
	_active_executable_path_detection_targets.clear()
	_apply_detected_executable_paths(detected_paths, finished_targets)
	executable_path_detection_finished.emit(finished_targets)
	if not _pending_executable_path_detection_targets.is_empty():
		var next_targets := _pending_executable_path_detection_targets.duplicate()
		_pending_executable_path_detection_targets.clear()
		_start_executable_path_detection(next_targets)


func _apply_detected_executable_paths(
	detected_paths: Dictionary, targets: Array[String]
) -> void:
	var changed := false
	for target: String in targets:
		var current_path := _executable_path_for_target(target)
		if _has_valid_executable_path(current_path):
			continue
		var detected_path := _normalize_executable_path(
			String(detected_paths.get(target, ""))
		)
		if _has_valid_executable_path(detected_path):
			_set_executable_path_for_target(target, detected_path)
			changed = true
	if changed:
		_save_settings()
		_publish_runtime_if_running()
		state_changed.emit()


func _stop_executable_path_detection() -> void:
	if _executable_path_detection_thread == null:
		return
	_executable_path_detection_thread.wait_to_finish()
	_executable_path_detection_thread = null
	_active_executable_path_detection_targets.clear()
	_pending_executable_path_detection_targets.clear()


func is_any_enabled() -> bool:
	for channel: Dictionary in AgentChannelCatalogScript.CHANNELS:
		if bool(get(channel["property"])):
			return true
	return false


func is_running() -> bool:
	return _receiver != null and _receiver.is_running()


func is_codex_configured() -> bool:
	var codex_home := _codex_home_path()
	var integration_home := _integration_home_path()
	if codex_home.is_empty() or integration_home.is_empty():
		return false
	if not FileAccess.file_exists(codex_home.path_join(CODEX_INSTALL_MARKER)):
		return false
	if not _are_bridge_copies_current(integration_home, CODEX_STOP_SCRIPT_FILE_NAME, CODEX_STOP_SCRIPT_FILE_NAME):
		return false
	return _has_codex_stop_hook(
		_read_text_file(codex_home.path_join(CODEX_HOOK_CONFIG_FILE_NAME))
	)


func _has_codex_stop_hook(config_text: String) -> bool:
	var parsed: Variant = JSON.parse_string(config_text)
	if not parsed is Dictionary:
		return false
	var hooks: Variant = parsed.get("hooks", {})
	if not hooks is Dictionary:
		return false
	var stop_groups: Variant = hooks.get("Stop", [])
	if not stop_groups is Array:
		return false
	for group: Variant in stop_groups:
		if not group is Dictionary:
			continue
		var handlers: Variant = group.get("hooks", [])
		if not handlers is Array:
			continue
		for handler: Variant in handlers:
			if not handler is Dictionary:
				continue
			var command := String(handler.get("command", ""))
			var windows_command := String(handler.get("commandWindows", ""))
			if command.contains(CODEX_STOP_SCRIPT_FILE_NAME) \
					or windows_command.contains(CODEX_STOP_SCRIPT_FILE_NAME):
				return true
	return false


func is_copilot_configured() -> bool:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return false
	if not FileAccess.file_exists(integration_home.path_join(COPILOT_INSTALL_MARKER)):
		return false
	if not _are_bridge_copies_current(integration_home, COPILOT_NOTIFY_SCRIPT_FILE_NAME, COPILOT_NOTIFY_TOOL_FILE_NAME):
		return false
	var hook_config := _user_profile_path().path_join(
		".copilot/hooks/%s" % COPILOT_HOOK_CONFIG_FILE_NAME
	)
	var hook_text := _read_text_file(hook_config)
	return hook_text.contains(COPILOT_NOTIFY_SCRIPT_FILE_NAME) and hook_text.contains(
		"Stop"
	)


func is_opencode_configured() -> bool:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return false
	if not FileAccess.file_exists(integration_home.path_join(OPENCODE_INSTALL_MARKER)):
		return false
	if not _are_bridge_copies_current(integration_home, OPENCODE_NOTIFY_SCRIPT_FILE_NAME, OPENCODE_NOTIFY_SCRIPT_FILE_NAME):
		return false
	var plugin_path := _user_profile_path().path_join(
		".config/opencode/plugins/%s" % OPENCODE_PLUGIN_FILE_NAME
	)
	var plugin_text := _read_text_file(plugin_path)
	return plugin_text.contains("OpenDesktopPet OpenCode notification plugin") \
		and plugin_text.contains(OPENCODE_NOTIFY_SCRIPT_FILE_NAME) \
		and plugin_text.contains("session.idle")


func is_claude_code_configured() -> bool:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return false
	if not FileAccess.file_exists(integration_home.path_join(CLAUDE_CODE_INSTALL_MARKER)):
		return false
	if not _are_bridge_copies_current(integration_home, CLAUDE_CODE_NOTIFY_SCRIPT_FILE_NAME, CLAUDE_CODE_NOTIFY_SCRIPT_FILE_NAME):
		return false
	var settings_text := _read_text_file(
		_claude_home_path().path_join(CLAUDE_CODE_SETTINGS_FILE_NAME)
	)
	return settings_text.contains(CLAUDE_CODE_NOTIFY_SCRIPT_FILE_NAME) \
		and settings_text.contains('"Stop"')


func is_gemini_cli_configured() -> bool:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return false
	if not FileAccess.file_exists(integration_home.path_join(GEMINI_CLI_INSTALL_MARKER)):
		return false
	if not _are_bridge_copies_current(integration_home, GEMINI_CLI_NOTIFY_SCRIPT_FILE_NAME, GEMINI_CLI_NOTIFY_SCRIPT_FILE_NAME):
		return false
	var settings_text := _read_text_file(
		_gemini_home_path().path_join(GEMINI_CLI_SETTINGS_FILE_NAME)
	)
	return settings_text.contains(GEMINI_CLI_NOTIFY_SCRIPT_FILE_NAME) \
		and settings_text.contains('"AfterAgent"') \
		and settings_text.contains('"Notification"')


func is_antigravity_cli_configured() -> bool:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return false
	if not FileAccess.file_exists(integration_home.path_join(AGY_INSTALL_MARKER)):
		return false
	if not _are_bridge_copies_current(integration_home, AGY_NOTIFY_SCRIPT_FILE_NAME, AGY_NOTIFY_SCRIPT_FILE_NAME):
		return false
	var hooks_text := _read_text_file(
		_gemini_home_path().path_join("config").path_join(AGY_HOOKS_FILE_NAME)
	)
	var parsed_hooks: Variant = JSON.parse_string(hooks_text)
	if not parsed_hooks is Dictionary:
		return false
	var hook_definition: Variant = parsed_hooks.get(AGY_HOOK_NAME, {})
	if not hook_definition is Dictionary:
		return false
	var stop_handlers: Variant = hook_definition.get("Stop", [])
	if not stop_handlers is Array:
		return false
	var expected_command := _expected_antigravity_cli_hook_command()
	for handler in stop_handlers:
		if handler is Dictionary and String(handler.get("command", "")) == expected_command:
			return true
	return false


func is_pi_configured() -> bool:
	var integration_home := _integration_home_path()
	var extension_path := _pi_extension_path()
	if integration_home.is_empty() or extension_path.is_empty():
		return false
	if not FileAccess.file_exists(integration_home.path_join(PI_INSTALL_MARKER)):
		return false
	if not FileAccess.file_exists(extension_path):
		return false
	if not _is_installed_copy_current(extension_path, PI_EXTENSION_TOOL_FILE_NAME):
		return false
	var extension_text := _read_text_file(extension_path)
	return (
		extension_text.contains(PI_EXTENSION_MARKER)
		or extension_text.contains(LEGACY_PI_EXTENSION_MARKER)
	) \
		and extension_text.contains('pi.on("agent_settled"') \
		and extension_text.contains('"pi_codex_terminal"')


func _expected_antigravity_cli_hook_command() -> String:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return ""
	var bridge_path := integration_home.path_join(AGY_NOTIFY_SCRIPT_FILE_NAME).replace("/", "\\")
	var bridge_invocation := "& '%s'" % bridge_path.replace("'", "''")
	var encoded_invocation := Marshalls.raw_to_base64(bridge_invocation.to_utf16_buffer())
	return "powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand %s" % encoded_invocation


func _begin_codex_enable(target: String, target_name: String) -> bool:
	if is_codex_setup_busy():
		return false
	_pending_codex_target = target
	_pending_codex_target_name = target_name
	_set_codex_target_enabled(target, false)
	_persist_agent_state()
	if _start_codex_setup("enable", target, target_name):
		return true
	_clear_pending_codex_enable()
	_persist_agent_state()
	configuration_failed.emit(target_name)
	return false


func _start_codex_setup(mode: String, target: String, target_name: String) -> bool:
	if is_codex_setup_busy():
		return false
	_codex_setup_mode = mode
	_codex_setup_target = target
	_codex_setup_target_name = target_name
	_codex_setup_thread = Thread.new()
	var start_error := _codex_setup_thread.start(
		Callable(self, "_run_codex_setup_task").bind(mode)
	)
	if start_error != OK:
		_codex_setup_thread = null
		_codex_setup_mode = ""
		_codex_setup_target = ""
		_codex_setup_target_name = ""
		return false
	state_changed.emit()
	return true


# Each query starts a Codex app-server, which can miss its timeout while Codex
# is starting up. A failed query says nothing about trust, so retry it once.
func _run_codex_setup_task(mode: String) -> Dictionary:
	if mode == "enable":
		var availability := get_codex_availability_status()
		if _is_codex_query_error(availability):
			OS.delay_msec(CODEX_QUERY_RETRY_DELAY_MS)
			availability = get_codex_availability_status()
		if _is_codex_query_error(availability):
			return {"stage": "status", "status": availability}
		if not _codex_hook_trust_service.is_available(availability):
			return {"stage": "unavailable", "status": availability}
		if not is_codex_configured():
			if not _run_codex_configuration_tool() or not is_codex_configured():
				return {"stage": "configuration_failed"}
	var status := get_codex_hook_trust_status()
	if _is_codex_query_error(status):
		OS.delay_msec(CODEX_QUERY_RETRY_DELAY_MS)
		status = get_codex_hook_trust_status()
	return {"stage": "status", "status": status}


func _is_codex_query_error(status: Dictionary) -> bool:
	return String(status.get("status", "")) == CodexHookTrustServiceScript.STATUS_ERROR


func _poll_codex_setup() -> void:
	if _codex_setup_thread == null or _codex_setup_thread.is_alive():
		return
	var result: Dictionary = _codex_setup_thread.wait_to_finish()
	var mode := _codex_setup_mode
	var target := _codex_setup_target
	var target_name := _codex_setup_target_name
	_codex_setup_thread = null
	_codex_setup_mode = ""
	_codex_setup_target = ""
	_codex_setup_target_name = ""
	match String(result.get("stage", "")):
		"unavailable":
			var unavailable_status: Dictionary = result.get("status", {})
			_clear_pending_codex_enable()
			_persist_agent_state()
			codex_unavailable.emit(
				target_name, String(unavailable_status.get("message", ""))
			)
			state_changed.emit()
		"configuration_failed":
			_clear_pending_codex_enable()
			_persist_agent_state()
			configuration_failed.emit(target_name)
			state_changed.emit()
		"status":
			_finish_codex_status_check(
				mode, target, target_name, result.get("status", {})
			)
		_:
			_clear_pending_codex_enable()
			_persist_agent_state()
			configuration_failed.emit(target_name)
			state_changed.emit()


func _start_codex_upgrade_trust_check() -> void:
	var target := TARGET_VSCODE
	var target_name := "VS Code"
	if codex_app_enabled:
		target = TARGET_CODEX_APP
		target_name = "ChatGPT"
	elif terminal_codex_enabled and not codex_enabled:
		target = TARGET_TERMINAL
		target_name = "終端機"
	_start_codex_setup("upgrade", target, target_name)


func _finish_codex_status_check(
	mode: String, target: String, target_name: String, status: Dictionary
) -> void:
	if mode == "upgrade":
		if not _codex_hook_trust_service.is_trusted(status):
			_pending_codex_target = target
			_pending_codex_target_name = target_name
			_persist_agent_state()
			codex_trust_refresh_required.emit(
				target_name,
				String(status.get("status", "")),
				String(status.get("message", ""))
			)
		return
	if _is_codex_query_error(status):
		if mode == "enable":
			_clear_pending_codex_enable()
			_set_codex_target_enabled(target, false)
		_persist_agent_state()
		codex_status_check_failed.emit(target_name, String(status.get("message", "")))
		return
	if _codex_hook_trust_service.is_trusted(status):
		_clear_pending_codex_enable()
		_set_codex_target_enabled(target, true)
		_persist_agent_state()
		codex_trust_ready.emit(target_name, target)
		return
	_pending_codex_target = target
	_pending_codex_target_name = target_name
	_set_codex_target_enabled(target, false)
	_persist_agent_state()
	if mode == "enable" or mode == "recheck":
		codex_trust_required.emit(
			target_name,
			String(status.get("status", "")),
			String(status.get("message", ""))
		)


func _stop_codex_setup() -> void:
	if _codex_setup_thread == null:
		return
	_codex_setup_thread.wait_to_finish()
	_codex_setup_thread = null
	_codex_setup_mode = ""
	_codex_setup_target = ""
	_codex_setup_target_name = ""


func _are_bridge_copies_current(
	integration_home: String, installed_file_name: String, tool_file_name: String
) -> bool:
	return _is_installed_copy_current(
		integration_home.path_join(RUNTIME_HELPER_FILE_NAME), RUNTIME_HELPER_FILE_NAME
	) and _is_installed_copy_current(
		integration_home.path_join(installed_file_name), tool_file_name
	)


func _is_installed_copy_current(installed_path: String, tool_file_name: String) -> bool:
	var installed_text := _read_text_file(installed_path)
	if installed_text.is_empty():
		return false
	if _same_text(installed_text, _read_text_file(_tool_path(tool_file_name))):
		return true
	var installed_by := String(_installed_bridge_versions().get(tool_file_name, ""))
	return UpdateCheckServiceScript.is_newer(
		installed_by, UpdateCheckServiceScript.current_version()
	)


func _record_bridge_copies_installed_by_this_version() -> void:
	var versions := _installed_bridge_versions()
	for copy: Array in _bridge_copies():
		if _same_text(_read_text_file(copy[0]), _read_text_file(_tool_path(copy[1]))):
			versions[copy[1]] = UpdateCheckServiceScript.current_version()
	var file := FileAccess.open(_installed_versions_path(), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(versions, "\t"))


func _bridge_copies() -> Array:
	var integration_home := _integration_home_path()
	var copies: Array = [
		[integration_home.path_join(RUNTIME_HELPER_FILE_NAME), RUNTIME_HELPER_FILE_NAME],
		[integration_home.path_join(CODEX_STOP_SCRIPT_FILE_NAME), CODEX_STOP_SCRIPT_FILE_NAME],
		[integration_home.path_join(COPILOT_NOTIFY_SCRIPT_FILE_NAME), COPILOT_NOTIFY_TOOL_FILE_NAME],
		[integration_home.path_join(OPENCODE_NOTIFY_SCRIPT_FILE_NAME), OPENCODE_NOTIFY_SCRIPT_FILE_NAME],
		[integration_home.path_join(CLAUDE_CODE_NOTIFY_SCRIPT_FILE_NAME), CLAUDE_CODE_NOTIFY_SCRIPT_FILE_NAME],
		[integration_home.path_join(GEMINI_CLI_NOTIFY_SCRIPT_FILE_NAME), GEMINI_CLI_NOTIFY_SCRIPT_FILE_NAME],
		[integration_home.path_join(AGY_NOTIFY_SCRIPT_FILE_NAME), AGY_NOTIFY_SCRIPT_FILE_NAME],
	]
	var pi_extension_path := _pi_extension_path()
	if not pi_extension_path.is_empty():
		copies.append([pi_extension_path, PI_EXTENSION_TOOL_FILE_NAME])
	return copies


func _installed_bridge_versions() -> Dictionary:
	var text := _read_text_file(_installed_versions_path())
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}


func _installed_versions_path() -> String:
	return _integration_home_path().path_join(INSTALLED_VERSIONS_FILE_NAME)


static func _same_text(first: String, second: String) -> bool:
	return first.replace("\r\n", "\n") == second.replace("\r\n", "\n")


func _set_codex_target_enabled(target: String, value: bool) -> void:
	match target:
		TARGET_CODEX_APP:
			codex_app_enabled = value
		TARGET_TERMINAL:
			terminal_codex_enabled = value
		_:
			codex_enabled = value
			enabled = value


func _is_codex_notification_target(target: String) -> bool:
	return target in [TARGET_VSCODE, TARGET_CODEX_APP, TARGET_TERMINAL]


func _clear_pending_codex_enable() -> void:
	_pending_codex_target = ""
	_pending_codex_target_name = ""


func _codex_status_working_directory() -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://")
	var executable_directory := OS.get_executable_path().get_base_dir()
	if not executable_directory.is_empty():
		return executable_directory
	return _user_profile_path()


func _is_setup_configured(setup: String) -> bool:
	match setup:
		AgentChannelCatalogScript.SETUP_CODEX:
			return is_codex_configured()
		AgentChannelCatalogScript.SETUP_COPILOT:
			return is_copilot_configured()
		AgentChannelCatalogScript.SETUP_OPENCODE:
			return is_opencode_configured()
		AgentChannelCatalogScript.SETUP_CLAUDE_CODE:
			return is_claude_code_configured()
		AgentChannelCatalogScript.SETUP_GEMINI_CLI:
			return is_gemini_cli_configured()
		AgentChannelCatalogScript.SETUP_ANTIGRAVITY_CLI:
			return is_antigravity_cli_configured()
		AgentChannelCatalogScript.SETUP_PI:
			return is_pi_configured()
	return false


func _ensure_setup_configuration(setup: String, failure_name: String) -> bool:
	if _is_setup_configured(setup):
		return true
	var installer := String(AgentChannelCatalogScript.SETUPS[setup]["installer"])
	if _run_configuration_tool(installer):
		_record_bridge_copies_installed_by_this_version()
		if _is_setup_configured(setup):
			return true
	configuration_failed.emit(failure_name)
	return false


func _persist_agent_state() -> void:
	_save_settings()
	_refresh_runtime_registration()
	state_changed.emit()


func _ensure_enabled_configurations() -> void:
	if not _may_change_user_agent_setup():
		return
	var changed := false
	for setup: String in AgentChannelCatalogScript.SETUPS:
		var channels := AgentChannelCatalogScript.channels_for_setup(setup)
		var any_enabled := false
		for channel: Dictionary in channels:
			any_enabled = any_enabled or bool(get(channel["property"]))
		if not any_enabled:
			continue
		var was_configured := _is_setup_configured(setup)
		var failure_name := String(AgentChannelCatalogScript.SETUPS[setup]["failure_name"])
		if not _ensure_setup_configuration(setup, failure_name):
			for channel: Dictionary in channels:
				set(channel["property"], false)
			if setup == AgentChannelCatalogScript.SETUP_CODEX:
				enabled = false
			changed = true
		elif setup == AgentChannelCatalogScript.SETUP_CODEX and not was_configured:
			# Reinstalling rewrites hooks.json; Codex drops trust whenever a
			# hook definition changes, so confirm it before notifications fail.
			_start_codex_upgrade_trust_check()
	if changed:
		_save_settings()


func focus_vscode_interface() -> bool:
	return _focus_target(TARGET_VSCODE)


func focus_codex_interface() -> bool:
	return _focus_target(_active_target_app, _active_agent)


func focus_current_target() -> bool:
	return _focus_target(_active_target_app, _active_agent)


func focus_target(target_app: String, agent := "") -> bool:
	var normalized_target := AgentNotificationRouterScript.normalize_target_app(
		target_app.to_lower()
	)
	_active_target_app = normalized_target
	if not String(agent).is_empty():
		_active_agent = AgentNotificationRouterScript.normalize_agent(agent)
	return _focus_target(normalized_target, _active_agent)


func has_native_window_focus_support() -> bool:
	return _window_activator != null


func is_vscode_interface_foreground() -> bool:
	return _is_target_foreground(TARGET_VSCODE)


func is_codex_interface_foreground() -> bool:
	return is_current_target_foreground()


func is_current_target_foreground() -> bool:
	return _is_target_foreground(_active_target_app)


func is_target_foreground(target_app: String) -> bool:
	return _is_target_foreground(
		AgentNotificationRouterScript.normalize_target_app(target_app.to_lower())
	)


func get_active_target_app() -> String:
	return _active_target_app


func has_valid_executable_path() -> bool:
	return _has_valid_executable_path(executable_path)


func detect_vscode_executable() -> String:
	var candidates: Array[String] = []
	_append_install_candidates(
		candidates, OS.get_environment("LOCALAPPDATA"), "Programs"
	)
	_append_install_candidates(candidates, OS.get_environment("ProgramFiles"))
	_append_install_candidates(candidates, OS.get_environment("ProgramFiles(x86)"))
	for path_entry: String in OS.get_environment("PATH").split(";", false):
		var directory := path_entry.strip_edges().trim_prefix('"').trim_suffix('"')
		if directory.is_empty():
			continue
		candidates.append(directory.path_join("Code.exe"))
		candidates.append(directory.path_join("Code - Insiders.exe"))
		if directory.get_file().to_lower() == "bin":
			candidates.append(directory.get_base_dir().path_join("Code.exe"))
			candidates.append(
				directory.get_base_dir().path_join("Code - Insiders.exe")
			)
	for candidate: String in candidates:
		if FileAccess.file_exists(candidate):
			return candidate.simplify_path()
	return ""


func detect_codex_app_executable() -> String:
	var chatgpt := _detect_appx_executable("OpenAI.Codex", "ChatGPT.exe")
	if not chatgpt.is_empty():
		return chatgpt
	# Keep compatibility with package versions whose GUI executable was named
	# Codex.exe, while preferring ChatGPT.exe for current versions.
	return _detect_appx_executable("OpenAI.Codex", "Codex.exe")


func _migrate_codex_app_executable_path(path: String) -> String:
	if path.is_empty() or path.get_file().to_lower() != "codex.exe":
		return path
	var chatgpt_path := path.get_base_dir().path_join("ChatGPT.exe")
	if FileAccess.file_exists(chatgpt_path):
		return chatgpt_path.simplify_path()
	return path


func detect_terminal_executable() -> String:
	var windows_terminal := _detect_appx_executable(
		"Microsoft.WindowsTerminal", "WindowsTerminal.exe"
	)
	if not windows_terminal.is_empty():
		return windows_terminal
	var system_root := OS.get_environment("SystemRoot")
	if not system_root.is_empty():
		var powershell := system_root.path_join(
			"System32/WindowsPowerShell/v1.0/powershell.exe"
		)
		if FileAccess.file_exists(powershell):
			return powershell
	return ""


func detect_opencode_app_executable() -> String:
	var candidates: Array[String] = []
	var local_app_data := OS.get_environment("LOCALAPPDATA")
	var app_data := OS.get_environment("APPDATA")
	var program_files := OS.get_environment("ProgramFiles")
	var program_files_x86 := OS.get_environment("ProgramFiles(x86)")
	for base_path: String in [local_app_data, app_data, program_files, program_files_x86]:
		if base_path.is_empty():
			continue
		# The CLI is normally installed as `opencode.exe`. Only search that
		# filename inside an explicitly Desktop-named directory; a generic
		# OpenCode directory may belong to the CLI and must not become the
		# Desktop focus target by accident.
		candidates.append(base_path.path_join("OpenCode/OpenCode.exe"))
		candidates.append(base_path.path_join("OpenCode Desktop/OpenCode Desktop.exe"))
		candidates.append(base_path.path_join("OpenCode Desktop/OpenCode.exe"))
		candidates.append(base_path.path_join("OpenCode Desktop/opencode.exe"))
		candidates.append(base_path.path_join("opencode-desktop/OpenCode.exe"))
		candidates.append(base_path.path_join("opencode-desktop/opencode.exe"))
		candidates.append(base_path.path_join("Programs/OpenCode/OpenCode.exe"))
		candidates.append(base_path.path_join("Programs/OpenCode Desktop/OpenCode.exe"))
		candidates.append(base_path.path_join("Programs/OpenCode Desktop/opencode.exe"))
	for candidate: String in candidates:
		if FileAccess.file_exists(candidate):
			return candidate.simplify_path()
	var registry_detected := _detect_opencode_app_from_uninstall_registry()
	if not registry_detected.is_empty():
		return registry_detected
	return ""


func detect_claude_app_executable() -> String:
	var candidates: Array[String] = []
	var local_app_data := OS.get_environment("LOCALAPPDATA")
	var app_data := OS.get_environment("APPDATA")
	var program_files := OS.get_environment("ProgramFiles")
	var program_files_x86 := OS.get_environment("ProgramFiles(x86)")
	for base_path: String in [local_app_data, app_data, program_files, program_files_x86]:
		if base_path.is_empty():
			continue
		candidates.append(base_path.path_join("Claude/Claude.exe"))
		candidates.append(base_path.path_join("Anthropic/Claude/Claude.exe"))
		candidates.append(base_path.path_join("Programs/Claude/Claude.exe"))
	for path_entry: String in OS.get_environment("PATH").split(";", false):
		var directory := path_entry.strip_edges().trim_prefix('"').trim_suffix('"')
		if not directory.is_empty():
			candidates.append(directory.path_join("Claude.exe"))
	for candidate: String in candidates:
		if FileAccess.file_exists(candidate):
			return candidate.simplify_path()
	var appx_detected := _detect_claude_app_from_appx()
	if not appx_detected.is_empty():
		return appx_detected
	return ""


func _detect_claude_app_from_appx() -> String:
	if OS.get_name() != "Windows":
		return ""
	var output: Array = []
	var command := "Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue | ForEach-Object { if ([string]$_.InstallLocation) { Join-Path ([string]$_.InstallLocation) 'app\\Claude.exe'; Join-Path ([string]$_.InstallLocation) 'Claude.exe' } }"
	var exit_code := OS.execute(
		"powershell.exe",
		PackedStringArray(["-NoProfile", "-Command", command]),
		output,
		true,
		false
	)
	if exit_code != 0:
		return ""
	for value: Variant in output:
		for line: String in String(value).split("\n", false):
			var candidate := line.strip_edges().trim_prefix('"').trim_suffix('"')
			if FileAccess.file_exists(candidate):
				return candidate.simplify_path()
	return ""


func _detect_opencode_app_from_uninstall_registry() -> String:
	if OS.get_name() != "Windows":
		return ""
	var output: Array = []
	var command := "Get-ItemProperty 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\*','HKLM:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\*','HKLM:\\Software\\WOW6432Node\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\*' -ErrorAction SilentlyContinue | Where-Object { [string]$_.DisplayName -match '(?i)OpenCode' } | ForEach-Object { [string]$_.DisplayIcon; if ([string]$_.InstallLocation) { Join-Path ([string]$_.InstallLocation) 'OpenCode.exe'; Join-Path ([string]$_.InstallLocation) 'OpenCode Desktop.exe' } }"
	var exit_code := OS.execute(
		"powershell.exe",
		PackedStringArray(["-NoProfile", "-Command", command]),
		output,
		true,
		false
	)
	if exit_code != 0:
		return ""
	for value: Variant in output:
		var candidate := String(value).strip_edges().trim_prefix('"').trim_suffix('"')
		if candidate.contains(','):
			candidate = candidate.split(",", false)[0].strip_edges().trim_prefix('"').trim_suffix('"')
		if FileAccess.file_exists(candidate):
			return candidate.simplify_path()
	return ""


func normalize_port(value: int) -> int:
	return clampi(value, MIN_PORT, MAX_PORT)


func _stop_receiver() -> void:
	if _receiver != null:
		_receiver.stop()
		_receiver = null


func _handle_notification(notification: Dictionary) -> void:
	var event_type := String(notification.get("type", "")).to_lower()
	var source := String(notification.get("source", "")).to_lower()
	var agent := String(notification.get("agent", "")).to_lower()
	if agent.is_empty():
		agent = AgentNotificationRouterScript.normalize_agent(source)
	if source.is_empty():
		source = agent
	var target_app := AgentNotificationRouterScript.normalize_target_app(
		String(
			notification.get(
				"target_app", notification.get("target_platform", TARGET_VSCODE)
			)
		).to_lower()
	)
	var enabled_by_key := _runtime_enabled_targets()
	if not AgentNotificationRouterScript.is_notification_enabled(
			source, agent, target_app, enabled_by_key
	):
		return
	_active_target_app = target_app
	_active_agent = agent
	var thread_id := String(notification.get("thread_id", notification.get("thread-id", "")))
	var turn_id := String(notification.get("turn_id", notification.get("turn-id", "")))
	var session_id := String(notification.get("session_id", notification.get("session-id", "")))
	var event_id := String(notification.get("event_id", ""))
	if event_id.is_empty():
		var identity := thread_id if not thread_id.is_empty() else session_id
		event_id = "%s:%s:%s:%s" % [source, target_app, identity, turn_id]
	if not event_id.ends_with(":") and event_id == _last_event_id:
		return
	if not event_id.ends_with(":"):
		_last_event_id = event_id

	var display_name := AgentNotificationRouterScript.display_name(source, agent)
	var target_name := AgentNotificationRouterScript.target_display_name(target_app)
	match event_type:
		"agent-turn-complete", "codex_done", "completed", "done":
			notification_received.emit(
				"%s 已完成這一輪，可以切回 %s 查看結果。" % [display_name, target_name],
				REACTION_DONE, target_app, agent
			)
		"codex_waiting", "waiting", "approval-requested":
			notification_received.emit(
				"%s 正在等待你回到 %s 處理下一步。" % [display_name, target_name],
				REACTION_WAITING, target_app, agent
			)
		"agent-error", "codex_error", "failed", "error":
			notification_received.emit(
				"%s 發生錯誤，請回到 %s 查看。" % [display_name, target_name],
				REACTION_ERROR, target_app, agent
			)

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.load(UI_SETTINGS_PATH)
	for channel: Dictionary in AgentChannelCatalogScript.CHANNELS:
		config.set_value(channel["settings_section"], "enabled", get(channel["property"]))
	config.set_value("codex", "vscode_enabled", codex_enabled)
	config.set_value("codex", "port", port)
	config.set_value("codex", "executable_path", executable_path)
	config.set_value("codex", "vscode_executable_path", executable_path)
	config.set_value("codex_app", "executable_path", codex_app_executable_path)
	config.set_value("codex_terminal", "executable_path", terminal_executable_path)
	config.set_value(
		CODEX_SETUP_SETTINGS_SECTION, "pending_target", _pending_codex_target
	)
	config.set_value(
		CODEX_SETUP_SETTINGS_SECTION,
		"pending_target_name",
		_pending_codex_target_name
	)
	config.set_value("opencode_app", "executable_path", opencode_app_executable_path)
	config.set_value("claude_code_app", "executable_path", claude_app_executable_path)
	config.save(UI_SETTINGS_PATH)


func _append_install_candidates(
	candidates: Array[String], base_path: String, programs_subdir := ""
) -> void:
	var root := base_path.strip_edges()
	if root.is_empty():
		return
	if not programs_subdir.is_empty():
		root = root.path_join(programs_subdir)
	candidates.append(root.path_join("Microsoft VS Code/Code.exe"))
	candidates.append(
		root.path_join("Microsoft VS Code Insiders/Code - Insiders.exe")
	)
	candidates.append(root.path_join("VSCodium/VSCodium.exe"))


func _normalize_executable_path(value: String) -> String:
	var normalized := value.strip_edges().trim_prefix('"').trim_suffix('"')
	return normalized.simplify_path() if not normalized.is_empty() else ""


func _has_valid_executable_path(path: String) -> bool:
	return not path.is_empty() \
		and path.get_extension().to_lower() == "exe" \
		and FileAccess.file_exists(path)


func _read_text_file(path: String) -> String:
	if path.is_empty() or not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	return text


func _user_profile_path() -> String:
	return OS.get_environment("USERPROFILE").strip_edges()


func _codex_home_path() -> String:
	var configured_home := OS.get_environment("CODEX_HOME").strip_edges()
	if not configured_home.is_empty():
		return configured_home
	var user_profile := _user_profile_path()
	if user_profile.is_empty():
		return ""
	return user_profile.path_join(".codex")


func _claude_home_path() -> String:
	var user_profile := _user_profile_path()
	if user_profile.is_empty():
		return ""
	return user_profile.path_join(".claude")


func _gemini_home_path() -> String:
	var user_profile := _user_profile_path()
	if user_profile.is_empty():
		return ""
	return user_profile.path_join(".gemini")


func _pi_agent_home_path() -> String:
	var configured_home := OS.get_environment("PI_CODING_AGENT_DIR").strip_edges()
	var user_profile := _user_profile_path()
	if configured_home.is_empty():
		return "" if user_profile.is_empty() else user_profile.path_join(".pi/agent")
	if configured_home == "~":
		return user_profile
	if configured_home.begins_with("~/") or configured_home.begins_with("~\\"):
		return user_profile.path_join(configured_home.substr(2))
	return configured_home.simplify_path()


func _pi_extension_path() -> String:
	var agent_home := _pi_agent_home_path()
	if agent_home.is_empty():
		return ""
	return agent_home.path_join("extensions").path_join(PI_EXTENSION_FILE_NAME)


func _integration_home_path() -> String:
	var user_profile := _user_profile_path()
	if user_profile.is_empty():
		return ""
	return user_profile.path_join(".open-desktop-pet")


func _refresh_runtime_registration() -> void:
	if not _may_change_user_agent_setup():
		if is_any_enabled():
			_start_receiver()
		else:
			_stop_receiver()
		return
	if not is_any_enabled():
		_stop_receiver()
		_remove_runtime_if_owned()
		return
	if _start_receiver():
		_write_runtime_state()


func _start_receiver() -> bool:
	if not is_any_enabled():
		return false
	if is_running() and _receiver.get_port() == port:
		return true
	if _may_change_user_agent_setup() and _has_live_runtime_owner():
		push_warning("另一個 Open Desktop Pet 實例正在管理 Agent 通知。")
		return false
	_stop_receiver()
	_receiver = LocalAgentNotificationReceiverScript.new()
	_receiver.notification_received.connect(_handle_notification)
	if not _receiver.start(port):
		push_warning("Agent 通知接收器無法監聽通訊埠 %d。" % port)
		_receiver = null
		return false
	return true


func _has_live_runtime_owner() -> bool:
	var runtime := _read_runtime_state()
	if runtime.is_empty() or String(runtime.get("instance_id", "")) == _runtime_instance_id:
		return false
	var runtime_pid := int(runtime.get("pid", 0))
	if runtime_pid <= 0 or OS.get_name() != "Windows":
		return false
	var output: Array = []
	var command := "if (Get-Process -Id %d -ErrorAction SilentlyContinue) { exit 0 }; exit 1" % runtime_pid
	return OS.execute(
		"powershell.exe", PackedStringArray(["-NoProfile", "-Command", command]), output, true, false
	) == 0


func _write_runtime_state() -> bool:
	if not is_running():
		return false
	var integration_home := _integration_home_path()
	if integration_home.is_empty() or DirAccess.make_dir_recursive_absolute(integration_home) != OK:
		return false
	var runtime_path := integration_home.path_join(RUNTIME_FILE_NAME)
	var temporary_path := "%s.%s.tmp" % [runtime_path, _runtime_instance_id]
	var payload := {
		"schema_version": RUNTIME_SCHEMA_VERSION,
		"instance_id": _runtime_instance_id,
		"pid": OS.get_process_id(),
		"port": port,
		"updated_unix_time": Time.get_unix_time_from_system(),
		"enabled_targets": _runtime_enabled_targets(),
		"executable_paths": {
			"codex_app": codex_app_executable_path,
			"terminal": terminal_executable_path,
			"opencode_app": opencode_app_executable_path,
			"claude_app": claude_app_executable_path,
		},
	}
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(payload))
	file.close()
	if FileAccess.file_exists(runtime_path) and DirAccess.remove_absolute(runtime_path) != OK:
		DirAccess.remove_absolute(temporary_path)
		return false
	if DirAccess.rename_absolute(temporary_path, runtime_path) != OK:
		DirAccess.remove_absolute(temporary_path)
		return false
	_remove_legacy_bridge_state()
	return true


func _runtime_enabled_targets() -> Dictionary:
	var targets := {}
	for channel: Dictionary in AgentChannelCatalogScript.CHANNELS:
		targets[channel["runtime_key"]] = bool(get(channel["property"]))
	return targets


func _publish_runtime_if_running() -> void:
	if _may_change_user_agent_setup() and is_running():
		_write_runtime_state()


func _remove_runtime_if_owned() -> void:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return
	var runtime := _read_runtime_state()
	if String(runtime.get("instance_id", "")) != _runtime_instance_id:
		return
	DirAccess.remove_absolute(integration_home.path_join(RUNTIME_FILE_NAME))
	_remove_legacy_bridge_state()


func _read_runtime_state() -> Dictionary:
	var integration_home := _integration_home_path()
	if integration_home.is_empty():
		return {}
	var runtime_path := integration_home.path_join(RUNTIME_FILE_NAME)
	if not FileAccess.file_exists(runtime_path):
		return {}
	var file := FileAccess.open(runtime_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


func _remove_legacy_bridge_state() -> void:
	var file_names := PackedStringArray([
		"open_desktop_pet_notify_port.txt",
		"open_desktop_pet_notify_enabled.txt",
		"open_desktop_pet_codex_enabled.txt",
		"open_desktop_pet_vscode_codex_enabled.txt",
		"open_desktop_pet_codex_app_enabled.txt",
		"open_desktop_pet_terminal_codex_enabled.txt",
		"open_desktop_pet_copilot_enabled.txt",
		"open_desktop_pet_opencode_enabled.txt",
		"open_desktop_pet_opencode_vscode_enabled.txt",
		"open_desktop_pet_opencode_app_enabled.txt",
		"open_desktop_pet_opencode_terminal_enabled.txt",
		"open_desktop_pet_opencode_app_executable_path.txt",
		"open_desktop_pet_claude_enabled.txt",
		"open_desktop_pet_claude_vscode_enabled.txt",
		"open_desktop_pet_claude_app_enabled.txt",
		"open_desktop_pet_claude_terminal_enabled.txt",
		"open_desktop_pet_claude_app_executable_path.txt",
		"open_desktop_pet_gemini_enabled.txt",
		"open_desktop_pet_agy_enabled.txt",
	])
	for directory in [_integration_home_path(), _codex_home_path()]:
		if directory.is_empty():
			continue
		for file_name in file_names:
			var path: String = String(directory).path_join(String(file_name))
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)


func _focus_target(target_app: String, agent := "") -> bool:
	var target_path := _target_executable_path(target_app)
	# A notification can arrive while the startup path scan is still running.
	# Resolve the requested target synchronously on click so the first click is
	# enough even during the Windows logon/AppX startup race.
	if not _has_valid_executable_path(target_path):
		var detected_path := _detect_executable_path(target_app)
		if _has_valid_executable_path(detected_path):
			_set_executable_path_for_target(target_app, detected_path)
			_save_settings()
			_publish_runtime_if_running()
			state_changed.emit()
			target_path = detected_path
	if not _has_valid_executable_path(target_path) or _window_activator == null:
		return false
	if target_app == TARGET_VSCODE:
		var uri := CLAUDE_CODE_VSCODE_URI if agent == "claude" else CODEX_URI
		var process_id := OS.create_process(target_path, [
			"--reuse-window",
			"--open-url",
			uri,
		])
		if process_id == -1:
			return false
	else:
		if bool(_window_activator.call("focus_executable", target_path, 250)):
			return true
		var spawned_process_id := OS.create_process(target_path, [])
		if spawned_process_id == -1:
			return false
	return bool(_window_activator.call("focus_executable", target_path, 1000))


func _is_target_foreground(target_app: String) -> bool:
	var target_path := _target_executable_path(target_app)
	if not _has_valid_executable_path(target_path) or _window_activator == null:
		return false
	return bool(_window_activator.call(
		"is_executable_foreground", target_path
	))


func _target_executable_path(target_app: String) -> String:
	return _executable_path_for_target(target_app)


func _executable_path_for_target(target_app: String) -> String:
	match target_app:
		TARGET_CODEX_APP:
			return codex_app_executable_path
		TARGET_OPENCODE_APP:
			return opencode_app_executable_path
		TARGET_CLAUDE_APP:
			return claude_app_executable_path
		TARGET_TERMINAL:
			return terminal_executable_path
		_:
			return executable_path


func _set_executable_path_for_target(target_app: String, path: String) -> void:
	match target_app:
		TARGET_CODEX_APP:
			codex_app_executable_path = path
		TARGET_OPENCODE_APP:
			opencode_app_executable_path = path
		TARGET_CLAUDE_APP:
			claude_app_executable_path = path
		TARGET_TERMINAL:
			terminal_executable_path = path
		_:
			executable_path = path


func _detect_appx_executable(package_name: String, executable_name: String) -> String:
	if OS.get_name() != "Windows":
		return ""
	var output: Array = []
	var command := "(Get-AppxPackage -Name '%s' -ErrorAction SilentlyContinue | Select-Object -First 1).InstallLocation" % package_name
	var exit_code := OS.execute(
		"powershell.exe",
		PackedStringArray(["-NoProfile", "-Command", command]),
		output,
		true,
		false
	)
	if exit_code != 0:
		return ""
	for value: Variant in output:
		var install_location := String(value).strip_edges()
		if install_location.is_empty():
			continue
		var candidates := [
			install_location.path_join(executable_name),
			install_location.path_join("app").path_join(executable_name),
		]
		for candidate: String in candidates:
			if FileAccess.file_exists(candidate):
				return candidate.simplify_path()
	return ""


func _run_codex_configuration_tool() -> bool:
	return _run_configuration_tool("install_codex_integration.ps1")


func _run_configuration_tool(installer_file_name: String) -> bool:
	var installer_path := _tool_path(installer_file_name)
	if not FileAccess.file_exists(installer_path):
		return false
	var output: Array = []
	var exit_code := OS.execute("powershell.exe", [
		"-NoProfile",
		"-ExecutionPolicy",
		"Bypass",
		"-WindowStyle",
		"Hidden",
		"-File",
		installer_path,
	], output, true, false)
	return exit_code == 0


func _may_change_user_agent_setup() -> bool:
	return DisplayServer.get_name() != "headless"


func _tool_path(file_name: String) -> String:
	if OS.has_feature("editor"):
		return ProjectSettings.globalize_path("res://tools".path_join(file_name))
	return OS.get_executable_path().get_base_dir().path_join("tools").path_join(file_name)
