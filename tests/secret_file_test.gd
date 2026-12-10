extends SceneTree

const SecretFileScript = preload("res://scripts/secret_file.gd")

const TEST_DIRECTORY := "user://test_runs/secret_file_test"
const SECRET := "?恍撖Ⅳ P@ss!\"#$%"
var _failures := 0


func _initialize() -> void:
	_cleanup()
	var secrets = SecretFileScript.new()
	_assert_true(secrets.is_available(), "native secret store is loaded")
	if secrets.is_available():
		_check_round_trip(secrets)
		_check_tampered_file_is_rejected(secrets)
		_check_missing_file_is_reported(secrets)
	_cleanup()
	if _failures == 0:
		print("SECRET_FILE_TEST_OK")
		quit(0)
	else:
		quit(1)


func _check_round_trip(secrets) -> void:
	var path := TEST_DIRECTORY.path_join("password.bin")
	_assert_true(secrets.write(path, SECRET), "secret is written: " + secrets.last_error)
	_assert_equal(secrets.read(path), SECRET, "secret reads back unchanged")
	_assert_equal(secrets.last_error, "", "reading a valid secret reports no error")
	var stored := FileAccess.get_file_as_bytes(path)
	_assert_true(
		stored.hex_encode().find(SECRET.to_utf8_buffer().hex_encode()) == -1,
		"the file does not contain the plain secret"
	)
	var empty_path := TEST_DIRECTORY.path_join("empty.bin")
	_assert_true(secrets.write(empty_path, ""), "an empty secret is written: " + secrets.last_error)
	_assert_equal(secrets.read(empty_path), "", "an empty secret reads back empty")
	_assert_equal(secrets.last_error, "", "reading an empty secret reports no error")


func _check_tampered_file_is_rejected(secrets) -> void:
	var path := TEST_DIRECTORY.path_join("tampered.bin")
	secrets.write(path, SECRET)
	var stored := FileAccess.get_file_as_bytes(path)
	stored[stored.size() - 1] = stored[stored.size() - 1] ^ 0xFF
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(stored)
	file.close()
	_assert_equal(secrets.read(path), "", "a tampered secret is not returned")
	_assert_true(not secrets.last_error.is_empty(), "a tampered secret reports an error")


func _check_missing_file_is_reported(secrets) -> void:
	_assert_equal(secrets.read(TEST_DIRECTORY.path_join("missing.bin")), "", "a missing secret is empty")
	_assert_true(not secrets.last_error.is_empty(), "a missing secret reports an error")


func _cleanup() -> void:
	var directory := DirAccess.open(TEST_DIRECTORY)
	if directory == null:
		return
	for file_name: String in directory.get_files():
		directory.remove(file_name)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_DIRECTORY))


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _assert_equal(actual, expected, message: String) -> void:
	if actual != expected:
		_failures += 1
		push_error("%s: expected %s, got %s" % [message, str(expected), str(actual)])
