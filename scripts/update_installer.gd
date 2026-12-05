class_name UpdateInstaller
extends RefCounted


const STAGING_DIRECTORY_NAME := ".update-staging"
const PACKAGE_FILE_NAME := "package.zip"
const UNPACKED_DIRECTORY_NAME := "unpacked"
const PACKAGE_EXECUTABLE := "OpenDesktopPet.exe"
const PACKAGE_LIBRARY := "open_desktop_pet_windows.windows.template_release.x86_64.dll"
const PACKAGE_TOOLS := "tools"
const REPLACED_SUFFIX := ".old"

const ERROR_NONE := ""
const ERROR_NOT_SUPPORTED := "not_supported"
const ERROR_NOT_WRITABLE := "not_writable"
const ERROR_VERIFY := "verify"
const ERROR_PACKAGE := "package"
const ERROR_SWAP := "swap"

var install_directory := OS.get_executable_path().get_base_dir()
var executable_name := OS.get_executable_path().get_file()
var supported_build := OS.has_feature("template") and OS.get_name() == "Windows"


func can_install() -> bool:
	return supported_build and can_write_install_directory()


func can_write_install_directory() -> bool:
	if DirAccess.make_dir_recursive_absolute(staging_directory()) != OK:
		return false
	var probe_path := staging_directory().path_join("write-test")
	var probe := FileAccess.open(probe_path, FileAccess.WRITE)
	if probe == null:
		return false
	probe.close()
	return DirAccess.remove_absolute(probe_path) == OK


func staging_directory() -> String:
	return install_directory.path_join(STAGING_DIRECTORY_NAME)


func package_path() -> String:
	return staging_directory().path_join(PACKAGE_FILE_NAME)


func verify_package(expected_sha256: String, expected_size: int) -> bool:
	if not FileAccess.file_exists(package_path()):
		return false
	var package := FileAccess.open(package_path(), FileAccess.READ)
	if package == null or package.get_length() != expected_size:
		return false
	package.close()
	return FileAccess.get_sha256(package_path()).to_upper() == expected_sha256.to_upper()


func install() -> String:
	if not supported_build:
		return ERROR_NOT_SUPPORTED
	var unpacked := staging_directory().path_join(UNPACKED_DIRECTORY_NAME)
	_remove_path(unpacked)
	if not _unpack(package_path(), unpacked) or not _has_complete_package(unpacked):
		_remove_path(unpacked)
		return ERROR_PACKAGE
	var replacements := [
		[unpacked.path_join(PACKAGE_EXECUTABLE), install_directory.path_join(executable_name)],
		[unpacked.path_join(PACKAGE_LIBRARY), install_directory.path_join(PACKAGE_LIBRARY)],
		[unpacked.path_join(PACKAGE_TOOLS), install_directory.path_join(PACKAGE_TOOLS)],
	]
	var replaced: Array = []
	for replacement: Array in replacements:
		if not _replace(replacement[0], replacement[1]):
			_restore(replaced)
			return ERROR_SWAP
		replaced.append(replacement[1])
	return ERROR_NONE


func installed_executable_path() -> String:
	return install_directory.path_join(executable_name)


func remove_leftovers() -> void:
	for name: String in [executable_name, PACKAGE_LIBRARY, PACKAGE_TOOLS]:
		_remove_path(install_directory.path_join(name + REPLACED_SUFFIX))
	_remove_path(staging_directory())


func _unpack(zip_path: String, destination: String) -> bool:
	var reader := ZIPReader.new()
	if reader.open(zip_path) != OK:
		return false
	var unpacked := true
	for entry: String in reader.get_files():
		var relative := entry.replace("\\", "/")
		if relative.ends_with("/"):
			continue
		if not _is_safe_relative_path(relative):
			unpacked = false
			break
		var target := destination.path_join(relative)
		DirAccess.make_dir_recursive_absolute(target.get_base_dir())
		var file := FileAccess.open(target, FileAccess.WRITE)
		if file == null:
			unpacked = false
			break
		file.store_buffer(reader.read_file(entry))
		file.close()
	reader.close()
	return unpacked


func _is_safe_relative_path(relative: String) -> bool:
	if relative.is_empty() or relative.begins_with("/") or relative.contains(":"):
		return false
	for part: String in relative.split("/"):
		if part == ".." or part == ".":
			return false
	return true


func _has_complete_package(unpacked: String) -> bool:
	return FileAccess.file_exists(unpacked.path_join(PACKAGE_EXECUTABLE)) \
		and FileAccess.file_exists(unpacked.path_join(PACKAGE_LIBRARY)) \
		and DirAccess.dir_exists_absolute(unpacked.path_join(PACKAGE_TOOLS)) \
		and not DirAccess.get_files_at(unpacked.path_join(PACKAGE_TOOLS)).is_empty()


func _replace(new_path: String, target: String) -> bool:
	var replaced_path := target + REPLACED_SUFFIX
	_remove_path(replaced_path)
	if _exists(replaced_path):
		return false
	var had_target := _exists(target)
	if had_target and DirAccess.rename_absolute(target, replaced_path) != OK:
		return false
	if DirAccess.rename_absolute(new_path, target) != OK:
		if had_target:
			DirAccess.rename_absolute(replaced_path, target)
		return false
	return true


func _restore(replaced_targets: Array) -> void:
	for target: String in replaced_targets:
		_remove_path(target)
		DirAccess.rename_absolute(target + REPLACED_SUFFIX, target)


func _exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)


func _remove_path(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		for file_name: String in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(file_name))
		for directory_name: String in DirAccess.get_directories_at(path):
			_remove_path(path.path_join(directory_name))
		DirAccess.remove_absolute(path)
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
