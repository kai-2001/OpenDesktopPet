extends RefCounted

const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

const HELPER_SOURCE := """extends RefCounted


static func tag() -> String:
	return "helper-ok"
"""
const GREETER_SOURCE := """extends Node

const HelperScript = preload("res://extensions/%s/helper.gd")

var _context


func activate(context) -> void:
	_context = context
	context.set_setting("activated", HelperScript.tag())
	context.say("hello from " + context.extension_id)


func settings_changed() -> void:
	_context.set_setting("changes_seen", int(_context.get_setting("changes_seen", 0)) + 1)


func deactivate() -> void:
	_context.set_setting("deactivated", true)
"""

var build_directory := ""


func _init(directory: String) -> void:
	build_directory = directory
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(build_directory))


func manifest(extension_id: String) -> Dictionary:
	return {
		"id": extension_id,
		"name": "Test " + extension_id,
		"version": "1.0.0",
		"api_version": ExtensionManifestScript.API_VERSION,
		"min_app_version": "1.0.0",
		"entry": "res://extensions/%s/main.gd" % extension_id,
	}


func greeter_source(extension_id: String) -> String:
	return GREETER_SOURCE % extension_id


func extension_archive(extension_id: String, main_source: String, extension_manifest := {}) -> String:
	var pack := build_pack(extension_id, {
		"res://extensions/%s/main.gd" % extension_id: main_source,
		"res://extensions/%s/helper.gd" % extension_id: HELPER_SOURCE,
	})
	if extension_manifest.is_empty():
		extension_manifest = manifest(extension_id)
	return build_zip(extension_id + "-" + String(extension_manifest.version), {
		"extension.json": JSON.stringify(extension_manifest).to_utf8_buffer(),
		"extension.pck": FileAccess.get_file_as_bytes(pack),
	})


func build_pack(name: String, sources: Dictionary) -> String:
	var source_directory := build_directory.path_join(name + "-sources")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(source_directory))
	var pack_path := ProjectSettings.globalize_path(
		build_directory.path_join(name + "-" + str(Time.get_ticks_usec()) + ".pck")
	)
	var packer := PCKPacker.new()
	packer.pck_start(pack_path)
	if sources.is_empty():
		sources = {"res://extensions/%s/placeholder.txt" % name: "placeholder"}
	var index := 0
	for target: String in sources:
		var source_path := ProjectSettings.globalize_path(source_directory.path_join("%d.src" % index))
		var file := FileAccess.open(source_path, FileAccess.WRITE)
		file.store_string(sources[target])
		file.close()
		packer.add_file(target, source_path)
		index += 1
	packer.flush()
	return pack_path


func build_zip(name: String, files: Dictionary) -> String:
	var zip_path := ProjectSettings.globalize_path(build_directory.path_join(name + ".zip"))
	var packer := ZIPPacker.new()
	packer.open(zip_path)
	for file_name: String in files:
		packer.start_file(file_name)
		packer.write_file(files[file_name])
		packer.close_file()
	packer.close()
	return zip_path


static func remove_tree(absolute_path: String) -> void:
	var directory := DirAccess.open(absolute_path)
	if directory == null:
		return
	for folder_name: String in directory.get_directories():
		remove_tree(absolute_path.path_join(folder_name))
	for file_name: String in directory.get_files():
		directory.remove(file_name)
	DirAccess.remove_absolute(absolute_path)
