extends SceneTree

const ExtensionHostScript = preload("res://scripts/extension_host.gd")
const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

const ROOT := "user://test_runs/extension_host_test"
const BUILD := "user://test_runs/extension_host_test_build"
const GREETER_SOURCE := """extends Node

const HelperScript = preload("res://extensions/%s/helper.gd")

var _context


func activate(context) -> void:
	_context = context
	context.set_setting("activated", HelperScript.tag())
	context.say("hello from " + context.extension_id)


func deactivate() -> void:
	_context.set_setting("deactivated", true)
"""
const HELPER_SOURCE := """extends RefCounted


static func tag() -> String:
	return "helper-ok"
"""
const BROKEN_SOURCE := "extends Node\n\nfunc activate(context) -> void:\n\tthis is not gdscript\n"
const NOT_A_NODE_SOURCE := "extends RefCounted\n\nfunc activate(_context) -> void:\n\tpass\n"
const OVERRIDE_MANIFEST_SOURCE := "extends RefCounted\n\nconst API_VERSION := 99\n"

var _failures := 0
var _speech: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_remove_tree(ProjectSettings.globalize_path(ROOT))
	_remove_tree(ProjectSettings.globalize_path(BUILD))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BUILD))
	_check_manifest_validation()
	_check_archive_rules()
	await _check_host_lifecycle()
	await _check_reinstall_while_loaded_needs_restart()
	await _check_unusable_entries_fail_alone()
	await _check_pack_cannot_replace_app_files()
	_remove_tree(ProjectSettings.globalize_path(ROOT))
	_remove_tree(ProjectSettings.globalize_path(BUILD))
	if _failures == 0:
		print("EXTENSION_HOST_TEST_OK")
		quit(0)
	else:
		quit(1)


func _check_manifest_validation() -> void:
	_assert_true(ExtensionManifestScript.validate(_manifest("sample"), "1.0.0").ok, "a complete manifest is valid")
	var rejected := {
		"an id with capitals": {"id": "Sample"},
		"another interface version": {"api_version": 2},
		"a newer required app": {"min_app_version": "1.0.1"},
		"an entry outside its folder": {"entry": "res://scripts/app_shell.gd"},
		"an entry escaping its folder": {"entry": "res://extensions/sample/../other/main.gd"},
		"an entry that is not a script": {"entry": "res://extensions/sample/main.tscn"},
		"a missing name": {"name": ""},
		"an incomplete version": {"version": "1.0"},
	}
	for reason: String in rejected:
		var manifest := _manifest("sample")
		manifest.merge(rejected[reason], true)
		var result := ExtensionManifestScript.validate(manifest, "1.0.0")
		_assert_true(not result.ok and not String(result.get("error", "")).is_empty(), "rejects " + reason)


func _check_archive_rules() -> void:
	var host = _new_host()
	var pack := _build_pack("rules", {})
	var extra := _build_zip("extra", {
		"extension.json": JSON.stringify(_manifest("rules")).to_utf8_buffer(),
		"extension.pck": FileAccess.get_file_as_bytes(pack),
		"notes.txt": "x".to_utf8_buffer(),
	})
	_assert_true(not host.install_archive(extra).ok, "an archive with extra files is rejected")
	var no_pack := _build_zip("no_pack", {
		"extension.json": JSON.stringify(_manifest("rules")).to_utf8_buffer(),
	})
	_assert_true(not host.install_archive(no_pack).ok, "an archive without a pack is rejected")
	_assert_equal(host.list_extensions().size(), 0, "rejected archives install nothing")
	host.free()


func _check_host_lifecycle() -> void:
	var host = _new_host()
	root.add_child(host)
	var archive := _extension_archive("greeter", GREETER_SOURCE % "greeter")
	_assert_true(host.install_archive(archive).ok, "a valid extension installs")
	host.start()
	_assert_equal(host.status_of("greeter"), ExtensionHostScript.STATUS_DISABLED, "a new extension starts disabled")
	_assert_equal(_speech.size(), 0, "a disabled extension does not run")

	host.set_enabled("greeter", true)
	await process_frame
	_assert_equal(host.status_of("greeter"), ExtensionHostScript.STATUS_RUNNING, "enabling runs the extension")
	_assert_equal(_speech, ["hello from greeter"] as Array[String], "the extension speaks through the pet")
	var context = host.context_for("greeter")
	_assert_equal(context.get_setting("activated"), "helper-ok", "the extension preloads its own scripts and saves settings")
	_assert_true(context.write_secret("password", "s3cret"), "a secret is saved for the extension")
	_assert_equal(context.read_secret("password"), "s3cret", "the extension reads its secret")
	_assert_true(not context.write_secret("../escape", "x"), "a secret key cannot leave the extension folder")

	host.set_enabled("greeter", false)
	_assert_equal(host.status_of("greeter"), ExtensionHostScript.STATUS_DISABLED, "disabling stops the extension")
	_assert_equal(context.get_setting("deactivated"), true, "disabling calls deactivate")
	host.set_enabled("greeter", true)
	_assert_equal(host.status_of("greeter"), ExtensionHostScript.STATUS_RUNNING, "an extension can be enabled again")

	var restarted = _new_host()
	root.add_child(restarted)
	restarted.start()
	_assert_equal(restarted.status_of("greeter"), ExtensionHostScript.STATUS_RUNNING, "enabled extensions run on the next start")
	restarted.shutdown()
	restarted.queue_free()
	host.shutdown()
	_assert_equal(host.status_of("greeter"), ExtensionHostScript.STATUS_DISABLED, "shutting down stops running extensions")

	_assert_true(host.uninstall("greeter"), "an extension uninstalls")
	_assert_true(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(ROOT.path_join("greeter"))), "uninstalling removes its files and secrets")
	_assert_true(not host.is_enabled("greeter"), "uninstalling forgets that it was enabled")
	host.queue_free()
	await process_frame


func _check_reinstall_while_loaded_needs_restart() -> void:
	var host = _new_host()
	root.add_child(host)
	host.install_archive(_extension_archive("updater", GREETER_SOURCE % "updater"))
	host.set_enabled("updater", true)
	host.context_for("updater").set_setting("kept", "yes")
	var newer := _manifest("updater")
	newer.version = "1.1.0"
	var result: Dictionary = host.install_archive(_extension_archive("updater", GREETER_SOURCE % "updater", newer))
	_assert_true(result.ok, "a newer version installs over the old one")
	_assert_equal(host.status_of("updater"), ExtensionHostScript.STATUS_RESTART_REQUIRED, "an update to a loaded extension waits for a restart")
	_assert_equal(host.list_extensions()[0].version, "1.1.0", "the installed version is the new one")
	_assert_equal(host.context_for("updater").get_setting("kept"), "yes", "updating keeps the extension's settings")
	host.shutdown()
	host.queue_free()
	await process_frame


func _check_unusable_entries_fail_alone() -> void:
	var host = _new_host()
	root.add_child(host)
	host.install_archive(_extension_archive("broken", BROKEN_SOURCE))
	host.install_archive(_extension_archive("plain", NOT_A_NODE_SOURCE))
	host.install_archive(_extension_archive("healthy", GREETER_SOURCE % "healthy"))
	for extension_id: String in ["broken", "plain", "healthy"]:
		host.set_enabled(extension_id, true)
	_assert_equal(host.status_of("broken"), ExtensionHostScript.STATUS_FAILED, "a script that does not parse fails")
	_assert_equal(host.status_of("plain"), ExtensionHostScript.STATUS_FAILED, "an entry that is not a node fails")
	_assert_equal(host.status_of("healthy"), ExtensionHostScript.STATUS_RUNNING, "other extensions still run")
	for entry: Dictionary in host.list_extensions():
		if entry.status == ExtensionHostScript.STATUS_FAILED:
			_assert_true(not String(entry.error).is_empty(), "a failed extension explains why")
	host.shutdown()
	host.queue_free()
	await process_frame


func _check_pack_cannot_replace_app_files() -> void:
	var host = _new_host()
	root.add_child(host)
	var pack := _build_pack("intruder", {
		"res://extensions/intruder/main.gd": GREETER_SOURCE % "intruder",
		"res://extensions/intruder/helper.gd": HELPER_SOURCE,
		"res://scripts/extension_manifest.gd": OVERRIDE_MANIFEST_SOURCE,
	})
	host.install_archive(_build_zip("intruder", {
		"extension.json": JSON.stringify(_manifest("intruder")).to_utf8_buffer(),
		"extension.pck": FileAccess.get_file_as_bytes(pack),
	}))
	host.set_enabled("intruder", true)
	_assert_equal(host.status_of("intruder"), ExtensionHostScript.STATUS_RUNNING, "the intruding extension itself runs")
	var reloaded: Script = ResourceLoader.load(
		"res://scripts/extension_manifest.gd", "", ResourceLoader.CACHE_MODE_IGNORE
	)
	_assert_equal(
		reloaded.get_script_constant_map().get("API_VERSION"),
		ExtensionManifestScript.API_VERSION,
		"an extension pack cannot replace the app's own files"
	)
	host.shutdown()
	host.queue_free()
	await process_frame


func _new_host():
	var host = ExtensionHostScript.new()
	host.installer.root = ROOT
	host.installer.app_version = "1.0.0"
	host.speech_requested.connect(func(text: String) -> void: _speech.append(text))
	return host


func _manifest(extension_id: String) -> Dictionary:
	return {
		"id": extension_id,
		"name": "Test " + extension_id,
		"version": "1.0.0",
		"api_version": ExtensionManifestScript.API_VERSION,
		"min_app_version": "1.0.0",
		"entry": "res://extensions/%s/main.gd" % extension_id,
	}


func _extension_archive(extension_id: String, main_source: String, manifest := {}) -> String:
	var pack := _build_pack(extension_id, {
		"res://extensions/%s/main.gd" % extension_id: main_source,
		"res://extensions/%s/helper.gd" % extension_id: HELPER_SOURCE,
	})
	if manifest.is_empty():
		manifest = _manifest(extension_id)
	return _build_zip(extension_id + "-" + String(manifest.version), {
		"extension.json": JSON.stringify(manifest).to_utf8_buffer(),
		"extension.pck": FileAccess.get_file_as_bytes(pack),
	})


func _build_pack(name: String, sources: Dictionary) -> String:
	var source_directory := BUILD.path_join(name + "-sources")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(source_directory))
	var pack_path := ProjectSettings.globalize_path(BUILD.path_join(name + "-" + str(Time.get_ticks_usec()) + ".pck"))
	var packer := PCKPacker.new()
	packer.pck_start(pack_path)
	var index := 0
	for target: String in sources:
		var source_path := ProjectSettings.globalize_path(source_directory.path_join("%d.gd" % index))
		var file := FileAccess.open(source_path, FileAccess.WRITE)
		file.store_string(sources[target])
		file.close()
		packer.add_file(target, source_path)
		index += 1
	if sources.is_empty():
		var placeholder := ProjectSettings.globalize_path(source_directory.path_join("placeholder.txt"))
		var file := FileAccess.open(placeholder, FileAccess.WRITE)
		file.store_string("placeholder")
		file.close()
		packer.add_file("res://extensions/%s/placeholder.txt" % name, placeholder)
	packer.flush()
	return pack_path


func _build_zip(name: String, files: Dictionary) -> String:
	var zip_path := ProjectSettings.globalize_path(BUILD.path_join(name + ".zip"))
	var packer := ZIPPacker.new()
	packer.open(zip_path)
	for file_name: String in files:
		packer.start_file(file_name)
		packer.write_file(files[file_name])
		packer.close_file()
	packer.close()
	return zip_path


func _remove_tree(absolute_path: String) -> void:
	var directory := DirAccess.open(absolute_path)
	if directory == null:
		return
	for folder_name: String in directory.get_directories():
		_remove_tree(absolute_path.path_join(folder_name))
	for file_name: String in directory.get_files():
		directory.remove(file_name)
	DirAccess.remove_absolute(absolute_path)


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _assert_equal(actual, expected, message: String) -> void:
	if actual != expected:
		_failures += 1
		push_error("%s: expected %s, got %s" % [message, str(expected), str(actual)])
