class_name ExtensionManifest
extends RefCounted

const UpdateCheckServiceScript = preload("res://scripts/update_check_service.gd")

const FILE_NAME := "extension.json"
const PACK_NAME := "extension.pck"
const API_VERSION := 1
const MAX_BYTES := 64 * 1024
const ENTRY_ROOT := "res://extensions"
const SETTING_TEXT := "text"
const SETTING_SECRET := "secret"
const MAX_SETTINGS := 20


static func is_valid_id(value: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile("^[a-z][a-z0-9_]{1,39}$")
	return pattern.search(value) != null


static func is_valid_setting_key(value: String) -> bool:
	var pattern := RegEx.new()
	pattern.compile("^[a-z][a-z0-9_]{0,39}$")
	return pattern.search(value) != null


static func settings_of(manifest: Dictionary) -> Array:
	return manifest.get("settings", [])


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
	var settings_error := _settings_error(manifest.get("settings", []))
	if not settings_error.is_empty():
		return _failure(settings_error)
	return {"ok": true, "manifest": manifest}


static func _settings_error(settings: Variant) -> String:
	if settings is not Array or settings.size() > MAX_SETTINGS:
		return "擴充功能的設定欄位必須是最多 %d 項的清單。" % MAX_SETTINGS
	var keys := {}
	for field: Variant in settings:
		if field is not Dictionary:
			return "擴充功能的設定欄位格式不正確。"
		var key := String(field.get("key", ""))
		if not is_valid_setting_key(key) or keys.has(key):
			return "擴充功能的設定欄位名稱不正確或重複：%s" % key
		keys[key] = true
		if String(field.get("label", "")).strip_edges().is_empty():
			return "擴充功能的設定欄位 %s 缺少顯示名稱。" % key
		if String(field.get("type", "")) not in [SETTING_TEXT, SETTING_SECRET]:
			return "擴充功能的設定欄位 %s 類型只能是 text 或 secret。" % key
	return ""


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
