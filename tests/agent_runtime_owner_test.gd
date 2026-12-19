extends SceneTree

const ControllerScript = preload("res://scripts/agent_integration_controller.gd")

const STALE_INSTANCE_ID := "stale-instance"
const PORT := 49382

var _test_root := ""
var _runtime_path := ""
var _failures := 0


func _init() -> void:
	_test_root = ProjectSettings.globalize_path(
		"user://agent-runtime-owner-test-" + str(Time.get_ticks_msec())
	)
	OS.set_environment("USERPROFILE", _test_root)
	OS.set_environment("CODEX_HOME", _test_root.path_join(".codex"))
	_runtime_path = _test_root.path_join(".open-desktop-pet").path_join("open_desktop_pet_runtime.json")
	DirAccess.make_dir_recursive_absolute(_runtime_path.get_base_dir())
	call_deferred("_run")


func _run() -> void:
	_assert_true(DisplayServer.get_name() != "headless", "this test runs with a display, like the app")
	_check_a_reused_pid_does_not_block_notifications()
	_check_a_taken_port_leaves_the_other_registration_alone()
	_remove_tree(_test_root)
	if _failures == 0:
		print("AGENT_RUNTIME_OWNER_TEST_OK")
		quit(0)
	else:
		quit(1)


func _check_a_reused_pid_does_not_block_notifications() -> void:
	_write_stale_registration()
	var controller = _new_controller()
	controller._refresh_runtime_registration()
	_assert_true(controller.is_running(), "a leftover registration whose PID now belongs to another program does not stop notifications")
	_assert_equal(_registered_instance(), controller._runtime_instance_id, "the running pet registers itself in place of the leftover")
	controller.shutdown()
	_assert_true(not FileAccess.file_exists(_runtime_path), "shutting down removes the pet's own registration")


func _check_a_taken_port_leaves_the_other_registration_alone() -> void:
	_write_stale_registration()
	var occupant := PacketPeerUDP.new()
	_assert_equal(occupant.bind(PORT, "127.0.0.1"), OK, "another program holds the notification port")
	var controller = _new_controller()
	controller._refresh_runtime_registration()
	_assert_true(not controller.is_running(), "a pet that cannot bind the port does not receive")
	_assert_equal(_registered_instance(), STALE_INSTANCE_ID, "a pet that cannot bind the port leaves the registration alone")
	controller.shutdown()
	_assert_equal(_registered_instance(), STALE_INSTANCE_ID, "shutting down does not remove another instance's registration")
	occupant.close()


func _new_controller():
	var controller = ControllerScript.new()
	controller.claude_app_enabled = true
	controller.port = PORT
	return controller


func _write_stale_registration() -> void:
	var file := FileAccess.open(_runtime_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({
		"schema_version": 1,
		"instance_id": STALE_INSTANCE_ID,
		"pid": OS.get_process_id(),
		"port": PORT,
		"updated_unix_time": Time.get_unix_time_from_system() - 3600.0,
		"enabled_targets": {"claude_app": true},
	}))
	file.close()


func _registered_instance() -> String:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(_runtime_path))
	return String(parsed.get("instance_id", "")) if parsed is Dictionary else ""


func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for folder: String in directory.get_directories():
		_remove_tree(path.path_join(folder))
	for file_name: String in directory.get_files():
		directory.remove(file_name)
	DirAccess.remove_absolute(path)


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _assert_equal(actual, expected, message: String) -> void:
	if actual != expected:
		_failures += 1
		push_error("%s: expected %s, got %s" % [message, str(expected), str(actual)])
