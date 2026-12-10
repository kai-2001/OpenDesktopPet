class_name ExtensionInstaller
extends RefCounted

const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")
const InstanceLinkScript = preload("res://scripts/instance_link.gd")

const DEFAULT_ROOT := "user://extensions"
const PACKAGE_FOLDER := "package"
const DATA_FOLDER := "data"
const MAX_PACK_BYTES := 64 * 1024 * 1024

var root := DEFAULT_ROOT
var app_version := InstanceLinkScript.current_version()


func package_directory(extension_id: String) -> String:
	return root.path_join(extension_id).path_join(PACKAGE_FOLDER)


func package_path(extension_id: String, file_name: String) -> String:
	return package_directory(extension_id).path_join(file_name)


func data_directory(extension_id: String) -> String:
	return root.path_join(extension_id).path_join(DATA_FOLDER)


func list_installed() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var directory := DirAccess.open(root)
	if directory == null:
		return result
	for folder_name: String in directory.get_directories():
		if not ExtensionManifestScript.is_valid_id(folder_name):
			continue
		var manifest_path := package_path(folder_name, ExtensionManifestScript.FILE_NAME)
		var entry := {"id": folder_name, "manifest": {}, "error": ""}
		var validation := ExtensionManifestScript.parse(
			FileAccess.get_file_as_bytes(manifest_path), app_version
		)
		if not bool(validation.ok):
			entry.error = String(validation.error)
		elif String(validation.manifest.id) != folder_name:
			entry.error = "擴充功能資料夾與 ID 不符。"
		elif not FileAccess.file_exists(package_path(folder_name, ExtensionManifestScript.PACK_NAME)):
			entry.error = "擴充功能缺少 extension.pck。"
		else:
			entry.manifest = validation.manifest
		result.append(entry)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	return result


func install_archive(archive_path: String) -> Dictionary:
	var reader := ZIPReader.new()
	if reader.open(archive_path) != OK:
		return _failure("無法開啟擴充功能檔案，請選擇 .zip 檔。")
	var contents := _read_archive(reader)
	reader.close()
	if not bool(contents.ok):
		return contents
	var validation := ExtensionManifestScript.parse(contents.manifest_bytes, app_version)
	if not bool(validation.ok):
		return validation
	var extension_id := String(validation.manifest.id)
	if not _replace_package(extension_id, contents.manifest_bytes, contents.pack_bytes):
		return _failure("無法寫入擴充功能，檔案可能正被其他程式使用。")
	return {"ok": true, "id": extension_id, "manifest": validation.manifest}


func uninstall(extension_id: String) -> bool:
	if not ExtensionManifestScript.is_valid_id(extension_id):
		return false
	return _remove_tree(ProjectSettings.globalize_path(root.path_join(extension_id)))


func _read_archive(reader: ZIPReader) -> Dictionary:
	var expected := [ExtensionManifestScript.FILE_NAME, ExtensionManifestScript.PACK_NAME]
	var files := Array(reader.get_files())
	files.sort()
	expected.sort()
	if files != expected:
		return _failure("擴充功能檔案只能包含 extension.json 與 extension.pck。")
	var pack_bytes := reader.read_file(ExtensionManifestScript.PACK_NAME)
	if pack_bytes.is_empty() or pack_bytes.size() > MAX_PACK_BYTES:
		return _failure("extension.pck 是空的或太大。")
	return {
		"ok": true,
		"manifest_bytes": reader.read_file(ExtensionManifestScript.FILE_NAME),
		"pack_bytes": pack_bytes,
	}


func _replace_package(extension_id: String, manifest_bytes: PackedByteArray, pack_bytes: PackedByteArray) -> bool:
	var target := ProjectSettings.globalize_path(package_directory(extension_id))
	var staging := target + ".staging"
	var previous := target + ".previous"
	_remove_tree(staging)
	_remove_tree(previous)
	if DirAccess.make_dir_recursive_absolute(staging) != OK \
			or not _write(staging.path_join(ExtensionManifestScript.FILE_NAME), manifest_bytes) \
			or not _write(staging.path_join(ExtensionManifestScript.PACK_NAME), pack_bytes):
		_remove_tree(staging)
		return false
	var had_previous := DirAccess.dir_exists_absolute(target)
	if had_previous and DirAccess.rename_absolute(target, previous) != OK:
		_remove_tree(staging)
		return false
	if DirAccess.rename_absolute(staging, target) != OK:
		if had_previous:
			DirAccess.rename_absolute(previous, target)
		_remove_tree(staging)
		return false
	_remove_tree(previous)
	return true


func _write(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return true


func _remove_tree(absolute_path: String) -> bool:
	if not DirAccess.dir_exists_absolute(absolute_path):
		return true
	var directory := DirAccess.open(absolute_path)
	if directory == null:
		return false
	for folder_name: String in directory.get_directories():
		if not _remove_tree(absolute_path.path_join(folder_name)):
			return false
	for file_name: String in directory.get_files():
		if directory.remove(file_name) != OK:
			return false
	return DirAccess.remove_absolute(absolute_path) == OK


func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
