class_name ExtensionContext
extends RefCounted

const SecretFileScript = preload("res://scripts/secret_file.gd")
const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

const SETTINGS_FILE := "settings.json"
const SECRETS_FOLDER := "secrets"

var extension_id := ""
var last_error := ""
var _data_directory := ""
var _speak: Callable
var _secrets = SecretFileScript.new()


func _init(id: String, data_directory: String, speak: Callable) -> void:
	extension_id = id
	_data_directory = data_directory
	_speak = speak


func say(text: String) -> void:
	_speak.call(text)


func get_setting(key: String, default_value: Variant = null) -> Variant:
	return _read_settings().get(key, default_value)


func set_setting(key: String, value: Variant) -> bool:
	var settings := _read_settings()
	settings[key] = value
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_data_directory))
	var file := FileAccess.open(_data_directory.path_join(SETTINGS_FILE), FileAccess.WRITE)
	if file == null:
		last_error = "Could not save settings for %s." % extension_id
		return false
	file.store_string(JSON.stringify(settings, "\t"))
	file.close()
	return true


func read_secret(key: String) -> String:
	if not _is_valid_key(key):
		last_error = "Invalid secret key: %s" % key
		return ""
	var value: String = _secrets.read(_secret_path(key))
	last_error = _secrets.last_error
	return value


func has_secret(key: String) -> bool:
	return _is_valid_key(key) and FileAccess.file_exists(_secret_path(key))


func write_secret(key: String, value: String) -> bool:
	if not _is_valid_key(key):
		last_error = "Invalid secret key: %s" % key
		return false
	var written: bool = _secrets.write(_secret_path(key), value)
	last_error = _secrets.last_error
	return written


func _read_settings() -> Dictionary:
	var path := _data_directory.path_join(SETTINGS_FILE)
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _secret_path(key: String) -> String:
	return _data_directory.path_join(SECRETS_FOLDER).path_join(key + ".bin")


func _is_valid_key(key: String) -> bool:
	return ExtensionManifestScript.is_valid_setting_key(key)
