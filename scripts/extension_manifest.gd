class_name ExtensionManifest
extends RefCounted

const UpdateCheckServiceScript = preload("res://scripts/update_check_service.gd")

const FILE_NAME := "extension.json"
const PACK_NAME := "extension.pck"
const API_VERSION := 1
const MAX_BYTES := 64 * 1024
const ENTRY_ROOT := "res://extensions"


static func is_valid_id(value: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile("^[a-z][a-z0-9_]{1,39}$")
	return pattern.search(value) != null


static func entry_folder(extension_id: String) -> String:
	return ENTRY_ROOT.path_join(extension_id) + "/"


static func parse(bytes: PackedByteArray, app_version: String) -> Dictionary:
	if bytes.size() > MAX_BYTES:
		return _failure("extension.json 太大。")
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if parsed is not Dictionary:
		return _failure("extension.json 不是有效的 JSON 物件。")
	return validate(parsed, app_version)


static func validate(manifest: Dictionary, app_version: String) -> Dictionary:
	var extension_id := String(manifest.get("id", ""))
	if not is_valid_id(extension_id):
		return _failure("擴充功能 ID 只能用小寫英文字母開頭，接小寫英文字母、數字或底線，共 2–40 字。")
	if String(manifest.get("name", "")).strip_edges().is_empty():
		return _failure("擴充功能缺少名稱。")
	if UpdateCheckServiceScript.parse_version(String(manifest.get("version", ""))).is_empty():
		return _failure("擴充功能版本號格式不正確，應為 X.Y.Z。")
	if int(manifest.get("api_version", 0)) != API_VERSION:
		return _failure("這個擴充功能需要不同版本的桌寵擴充接口。")
	var minimum_app_version := String(manifest.get("min_app_version", ""))
	if UpdateCheckServiceScript.parse_version(minimum_app_version).is_empty():
		return _failure("擴充功能的最低桌寵版本格式不正確，應為 X.Y.Z。")
	if UpdateCheckServiceScript.is_newer(minimum_app_version, app_version):
		return _failure("這個擴充功能需要桌寵 v%s 以上。" % minimum_app_version)
	var entry := String(manifest.get("entry", ""))
	if not entry.begins_with(entry_folder(extension_id)) or entry.contains("..") \
			or entry.get_extension() != "gd":
		return _failure("擴充功能的進入點必須是 %s 底下的 .gd 檔。" % entry_folder(extension_id))
	return {"ok": true, "manifest": manifest}


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
