extends SceneTree

const InstallerScript = preload("res://scripts/update_installer.gd")
const LIBRARY := "open_desktop_pet_windows.windows.template_release.x86_64.dll"

var _failures := 0
var _root := ""


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_root = ProjectSettings.globalize_path("user://update-installer-test-%d" % Time.get_ticks_usec())
	_test_successful_update()
	_test_verification()
	_test_incomplete_package()
	_test_unsafe_entry()
	_test_swap_failure_restores_files()
	_test_unsupported_build()
	_remove_tree(_root)
	if _failures > 0:
		printerr("UPDATE_INSTALLER_TEST_FAILED: %d assertion(s)" % _failures)
		quit(1)
		return
	print("UPDATE_INSTALLER_TEST_OK")
	quit(0)


func _test_successful_update() -> void:
	var installer = _prepare("success")
	_assert_true(installer.can_write_install_directory(), "a writable folder can be updated")
	_write_package(installer, {
		"OpenDesktopPet.exe": "new exe",
		LIBRARY: "new library",
		"tools\\bridge.ps1": "new bridge",
		"tools\\added.ps1": "added bridge",
	})
	_assert_true(installer.install() == InstallerScript.ERROR_NONE, "a complete package installs")
	var folder: String = installer.install_directory
	_assert_true(_read(folder.path_join("Pet.exe")) == "new exe", "the running exe keeps its own file name")
	_assert_true(_read(folder.path_join(LIBRARY)) == "new library", "the native library is replaced")
	_assert_true(_read(folder.path_join("tools/bridge.ps1")) == "new bridge", "tools are replaced")
	_assert_true(_read(folder.path_join("tools/added.ps1")) == "added bridge", "new tools arrive")
	_assert_true(_read(folder.path_join("Pet.exe.old")) == "old exe", "the old exe is kept until restart")
	installer.remove_leftovers()
	for leftover: String in ["Pet.exe.old", LIBRARY + ".old", "tools.old", ".update-staging"]:
		_assert_true(
			not FileAccess.file_exists(folder.path_join(leftover))
				and not DirAccess.dir_exists_absolute(folder.path_join(leftover)),
			"the next start removes " + leftover
		)


func _test_verification() -> void:
	var installer = _prepare("verify")
	_write_package(installer, {"OpenDesktopPet.exe": "new exe"})
	var sha := FileAccess.get_sha256(installer.package_path())
	var size := FileAccess.get_file_as_bytes(installer.package_path()).size()
	_assert_true(installer.verify_package(sha.to_upper(), size), "the published digest matches")
	_assert_true(not installer.verify_package("0".repeat(64), size), "a different digest is refused")
	_assert_true(not installer.verify_package(sha, size + 1), "a different size is refused")


func _test_incomplete_package() -> void:
	var installer = _prepare("incomplete")
	_write_package(installer, {"OpenDesktopPet.exe": "new exe", "tools/bridge.ps1": "new bridge"})
	_assert_true(installer.install() == InstallerScript.ERROR_PACKAGE, "a package without the library is refused")
	_assert_original_files(installer, "an incomplete package")


func _test_unsafe_entry() -> void:
	var installer = _prepare("unsafe")
	_write_package(installer, {
		"OpenDesktopPet.exe": "new exe",
		LIBRARY: "new library",
		"tools/bridge.ps1": "new bridge",
		"../escaped.txt": "outside",
	})
	_assert_true(installer.install() == InstallerScript.ERROR_PACKAGE, "a path leaving the folder is refused")
	_assert_true(
		not FileAccess.file_exists(installer.staging_directory().get_base_dir().get_base_dir().path_join("escaped.txt"))
			and not FileAccess.file_exists(installer.staging_directory().get_base_dir().path_join("escaped.txt")),
		"nothing is written outside the staging folder"
	)
	_assert_original_files(installer, "an unsafe package")


func _test_swap_failure_restores_files() -> void:
	var installer = _prepare("swap-failure")
	_write_package(installer, {
		"OpenDesktopPet.exe": "new exe",
		LIBRARY: "new library",
		"tools/bridge.ps1": "new bridge",
	})
	var held_open := FileAccess.open(installer.install_directory.path_join("tools/bridge.ps1"), FileAccess.READ)
	var error: String = installer.install()
	held_open.close()
	_assert_true(error == InstallerScript.ERROR_SWAP, "a folder in use stops the swap")
	_assert_original_files(installer, "a failed swap")
	_assert_true(
		not FileAccess.file_exists(installer.install_directory.path_join("Pet.exe.old")),
		"a failed swap leaves no replaced exe behind"
	)


func _test_unsupported_build() -> void:
	var installer = _prepare("unsupported")
	installer.supported_build = false
	_assert_true(not installer.can_install(), "editor and non-Windows builds never self-update")
	_assert_true(installer.install() == InstallerScript.ERROR_NOT_SUPPORTED, "install refuses in unsupported builds")


func _prepare(name: String):
	var folder := _root.path_join(name)
	DirAccess.make_dir_recursive_absolute(folder.path_join("tools"))
	_write(folder.path_join("Pet.exe"), "old exe")
	_write(folder.path_join(LIBRARY), "old library")
	_write(folder.path_join("tools/bridge.ps1"), "old bridge")
	var installer = InstallerScript.new()
	installer.install_directory = folder
	installer.executable_name = "Pet.exe"
	installer.supported_build = true
	return installer


func _write_package(installer, entries: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(installer.staging_directory())
	var packer := ZIPPacker.new()
	packer.open(installer.package_path())
	for entry: String in entries:
		packer.start_file(entry)
		packer.write_file(String(entries[entry]).to_utf8_buffer())
		packer.close_file()
	packer.close()


func _assert_original_files(installer, context: String) -> void:
	var folder: String = installer.install_directory
	_assert_true(_read(folder.path_join("Pet.exe")) == "old exe", context + " keeps the old exe")
	_assert_true(_read(folder.path_join(LIBRARY)) == "old library", context + " keeps the old library")
	_assert_true(_read(folder.path_join("tools/bridge.ps1")) == "old bridge", context + " keeps the old tools")


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for directory_name: String in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(directory_name))
	DirAccess.remove_absolute(path)


func _assert_true(value: bool, message: String) -> void:
	if not value:
		_failures += 1
		push_error("Assertion failed: " + message)
