class_name ExtensionHost
extends Node

const ExtensionInstallerScript = preload("res://scripts/extension_installer.gd")
const ExtensionContextScript = preload("res://scripts/extension_context.gd")
const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

const STATUS_DISABLED := "disabled"
const STATUS_RUNNING := "running"
const STATUS_FAILED := "failed"
const STATUS_RESTART_REQUIRED := "restart_required"
const ENABLED_FILE := "enabled.cfg"

signal speech_requested(text: String)

var installer = ExtensionInstallerScript.new()
var _running: Dictionary = {}
var _contexts: Dictionary = {}
var _failures: Dictionary = {}
var _loaded_packs: Dictionary = {}
var _awaiting_restart: Dictionary = {}


func start() -> void:
	for entry: Dictionary in installer.list_installed():
		if is_enabled(String(entry.id)):
			_activate(entry)


func shutdown() -> void:
	for extension_id: String in _running.keys():
		_deactivate(extension_id)


func list_extensions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in installer.list_installed():
		var extension_id := String(entry.id)
		var manifest: Dictionary = entry.manifest
		result.append({
			"id": extension_id,
			"name": String(manifest.get("name", extension_id)),
			"version": String(manifest.get("version", "")),
			"enabled": is_enabled(extension_id),
			"settings": ExtensionManifestScript.settings_of(manifest),
			"status": status_of(extension_id),
			"error": String(entry.error) if not String(entry.error).is_empty()
				else String(_failures.get(extension_id, "")),
		})
	return result


func status_of(extension_id: String) -> String:
	if _awaiting_restart.has(extension_id):
		return STATUS_RESTART_REQUIRED
	if _running.has(extension_id):
		return STATUS_RUNNING
	if _failures.has(extension_id):
		return STATUS_FAILED
	return STATUS_DISABLED


func is_enabled(extension_id: String) -> bool:
	return bool(_enabled_config().get_value("enabled", extension_id, false))


func set_enabled(extension_id: String, enabled: bool) -> void:
	var config := _enabled_config()
	config.set_value("enabled", extension_id, enabled)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(installer.root))
	config.save(installer.root.path_join(ENABLED_FILE))
	if not enabled:
		_deactivate(extension_id)
		_failures.erase(extension_id)
		return
	for entry: Dictionary in installer.list_installed():
		if String(entry.id) == extension_id:
			_activate(entry)


func install_archive(archive_path: String) -> Dictionary:
	var result: Dictionary = installer.install_archive(archive_path)
	if not bool(result.ok):
		return result
	var extension_id := String(result.id)
	_failures.erase(extension_id)
	if _loaded_packs.has(extension_id):
		_deactivate(extension_id)
		_awaiting_restart[extension_id] = true
	return result


func uninstall(extension_id: String) -> bool:
	_deactivate(extension_id)
	var config := _enabled_config()
	if config.has_section_key("enabled", extension_id):
		config.erase_section_key("enabled", extension_id)
		config.save(installer.root.path_join(ENABLED_FILE))
	_failures.erase(extension_id)
	_contexts.erase(extension_id)
	return installer.uninstall(extension_id)


func save_settings(extension_id: String, values: Dictionary) -> Dictionary:
	var context = context_for(extension_id)
	for field: Dictionary in _settings_fields(extension_id):
		var key := String(field.key)
		if not values.has(key):
			continue
		var value := String(values[key])
		var saved: bool = context.set_setting(key, value) \
				if String(field.type) == ExtensionManifestScript.SETTING_TEXT \
				else value.is_empty() or context.write_secret(key, value)
		if not saved:
			return {"ok": false, "error": "無法儲存「%s」。" % String(field.label)}
	var instance: Node = _running.get(extension_id)
	if is_instance_valid(instance) and instance.has_method("settings_changed"):
		instance.call("settings_changed")
	return {"ok": true}


func context_for(extension_id: String):
	if not _contexts.has(extension_id):
		_contexts[extension_id] = ExtensionContextScript.new(
			extension_id,
			installer.data_directory(extension_id),
			func(text: String) -> void: speech_requested.emit(text)
		)
	return _contexts[extension_id]


func _settings_fields(extension_id: String) -> Array:
	for entry: Dictionary in installer.list_installed():
		if String(entry.id) == extension_id:
			return ExtensionManifestScript.settings_of(entry.manifest)
	return []


func _activate(entry: Dictionary) -> void:
	var extension_id := String(entry.id)
	if _running.has(extension_id) or _awaiting_restart.has(extension_id):
		return
	_failures.erase(extension_id)
	if not String(entry.error).is_empty():
		_failures[extension_id] = String(entry.error)
		return
	if not _loaded_packs.has(extension_id):
		var pack := ProjectSettings.globalize_path(
			installer.package_path(extension_id, ExtensionManifestScript.PACK_NAME)
		)
		if not ProjectSettings.load_resource_pack(pack, false):
			_failures[extension_id] = "無法載入 extension.pck。"
			return
		_loaded_packs[extension_id] = true
	var instance := _instantiate_entry(String(entry.manifest.entry))
	if instance == null:
		_failures[extension_id] = "擴充功能的進入點無法使用，可能和這個版本的桌寵不相容。"
		return
	instance.name = extension_id
	add_child(instance)
	_running[extension_id] = instance
	instance.call("activate", context_for(extension_id))


func _instantiate_entry(entry_path: String) -> Node:
	if not ResourceLoader.exists(entry_path):
		return null
	var script := load(entry_path) as Script
	if script == null or not script.can_instantiate():
		return null
	var instance: Object = script.new()
	if instance is Node and instance.has_method("activate"):
		return instance
	if instance is not RefCounted:
		instance.free()
	return null


func _deactivate(extension_id: String) -> void:
	var instance: Node = _running.get(extension_id)
	_running.erase(extension_id)
	if not is_instance_valid(instance):
		return
	if instance.has_method("deactivate"):
		instance.call("deactivate")
	remove_child(instance)
	instance.queue_free()


func _enabled_config() -> ConfigFile:
	var config := ConfigFile.new()
	config.load(installer.root.path_join(ENABLED_FILE))
	return config
