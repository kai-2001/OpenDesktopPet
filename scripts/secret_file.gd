class_name SecretFile
extends RefCounted

const NATIVE_CLASS := "WindowsSecretStore"

var last_error := ""
var _store


func _init() -> void:
	if ClassDB.class_exists(NATIVE_CLASS):
		_store = ClassDB.instantiate(NATIVE_CLASS)


func is_available() -> bool:
	return _store != null


func write(path: String, value: String) -> bool:
	last_error = ""
	if not is_available():
		last_error = "Windows secret storage is unavailable."
		return false
	var sealed: PackedByteArray = _store.call("protect", value.to_utf8_buffer())
	if sealed.is_empty():
		last_error = str(_store.call("get_last_error"))
		return false
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		last_error = "Could not write %s (error %d)." % [path, FileAccess.get_open_error()]
		return false
	file.store_buffer(sealed)
	file.close()
	return true


func read(path: String) -> String:
	last_error = ""
	if not is_available():
		last_error = "Windows secret storage is unavailable."
		return ""
	if not FileAccess.file_exists(path):
		last_error = "%s does not exist." % path
		return ""
	var plain: PackedByteArray = _store.call("unprotect", FileAccess.get_file_as_bytes(path))
	last_error = str(_store.call("get_last_error"))
	return plain.get_string_from_utf8()
