extends SceneTree

const ExtensionHostScript = preload("res://scripts/extension_host.gd")
const ExtensionsTabViewScript = preload("res://scripts/extensions_tab_view.gd")
const ExtensionsTabControllerScript = preload("res://scripts/extensions_tab_controller.gd")
const ExtensionFixtureScript = preload("res://tests/extension_fixture.gd")
const StatsWindowCoordinatorScript = preload("res://scripts/stats_window_coordinator.gd")
const TaskReminderCoordinatorScript = preload("res://scripts/task_reminder_coordinator.gd")

const ROOT := "user://test_runs/extensions_tab_test"
const BUILD := "user://test_runs/extensions_tab_test_build"

var _failures := 0
var _fixture: ExtensionFixtureScript
var _host
var _window: Window
var _refs: Dictionary
var _controller


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	ExtensionFixtureScript.remove_tree(ProjectSettings.globalize_path(ROOT))
	ExtensionFixtureScript.remove_tree(ProjectSettings.globalize_path(BUILD))
	_fixture = ExtensionFixtureScript.new(BUILD)
	await _check_tab_buttons_fit_the_smallest_window()
	await _check_without_host()
	await _check_install_configure_enable_remove()
	ExtensionFixtureScript.remove_tree(ProjectSettings.globalize_path(ROOT))
	ExtensionFixtureScript.remove_tree(ProjectSettings.globalize_path(BUILD))
	if _failures == 0:
		print("EXTENSIONS_TAB_TEST_OK")
		quit(0)
	else:
		quit(1)


func _check_tab_buttons_fit_the_smallest_window() -> void:
	var owner := Node.new()
	root.add_child(owner)
	var coordinator = StatsWindowCoordinatorScript.new()
	coordinator.reminder_coordinator = TaskReminderCoordinatorScript.new()
	var refs: Dictionary = coordinator.build(owner)
	var window := refs.window as Window
	window.size = StatsWindowCoordinatorScript.MIN_WINDOW_SIZE
	window.show()
	for _frame: int in 3:
		await process_frame
	var buttons: Array[Button] = refs.tab_buttons
	var last := buttons[buttons.size() - 1]
	_assert_equal(last.text, "擴充", "the extensions tab is the last tab")
	_assert_true(
		last.get_global_rect().end.x <= window.size.x,
		"all tab buttons fit in the smallest details window"
	)
	coordinator.destroy()
	owner.queue_free()
	await process_frame


func _check_without_host() -> void:
	_open_tab(null)
	await process_frame
	_assert_true((_refs.extension_import_button as Button).disabled, "import is unavailable without the app shell")
	_assert_equal((_refs.extension_feedback as Label).text, ExtensionsTabControllerScript.UNAVAILABLE_TEXT, "the tab explains why")
	_assert_true((_refs.extension_remove_button as Button).disabled, "nothing can be removed")
	_close_tab()


func _check_install_configure_enable_remove() -> void:
	_host = ExtensionHostScript.new()
	_host.installer.root = ROOT
	_host.installer.app_version = "1.0.0"
	root.add_child(_host)
	_open_tab(_host)
	await process_frame
	_assert_equal((_refs.extension_list as ItemList).item_count, 0, "the list starts empty")
	_assert_true(not (_refs.extension_settings_panel as Control).visible, "no settings are shown without an extension")

	var broken := _fixture.build_zip("broken", {"extension.json": "{}".to_utf8_buffer()})
	(_refs.extension_import_dialog as FileDialog).file_selected.emit(broken)
	(_refs.extension_install_dialog as ConfirmationDialog).confirmed.emit()
	_assert_true((_refs.extension_feedback as Label).text.begins_with("安裝失敗"), "a bad archive reports the failure")

	var manifest := _fixture.manifest("portal")
	manifest.settings = [
		{"key": "portal_host", "label": "登入畫面網域", "type": "text", "placeholder": "login.example"},
		{"key": "password", "label": "密碼", "type": "secret"},
	]
	var archive := _fixture.extension_archive("portal", _fixture.greeter_source("portal"), manifest)
	(_refs.extension_import_dialog as FileDialog).file_selected.emit(archive)
	var install_dialog := _refs.extension_install_dialog as ConfirmationDialog
	_assert_true(install_dialog.visible, "installing asks first")
	_assert_true(install_dialog.dialog_text.contains("信任"), "the install question warns about trust")
	install_dialog.hide()
	install_dialog.confirmed.emit()
	var list := _refs.extension_list as ItemList
	_assert_equal(list.item_count, 1, "the installed extension is listed")
	_assert_equal(list.get_item_text(0), "Test portal  v1.0.0  ·  未啟用", "the list shows name, version and status")
	_assert_true((_refs.extension_settings_panel as Control).visible, "its settings are shown")

	var host_input := _input("portal_host")
	var password_input := _input("password")
	_assert_equal(host_input.placeholder_text, "login.example", "a text setting shows its placeholder")
	_assert_true(password_input.secret, "a secret setting hides what is typed")
	host_input.text = "login.hospital.test"
	password_input.text = "pa55"
	await _press(_find("ExtensionSettingsSaveButton"))
	var context = _host.context_for("portal")
	_assert_equal(context.get_setting("portal_host"), "login.hospital.test", "saving stores the text setting")
	_assert_equal(context.read_secret("password"), "pa55", "saving stores the secret encrypted")
	_assert_equal(_input("password").text, "", "a saved secret is not shown again")
	_assert_equal(_input("password").placeholder_text, "已儲存；留空表示不變更", "a saved secret says it is saved")
	_assert_equal(_input("portal_host").text, "login.hospital.test", "a saved text setting is shown again")

	await _toggle(true)
	_assert_equal(_host.status_of("portal"), ExtensionHostScript.STATUS_RUNNING, "the switch enables the extension")
	_assert_equal(list.get_item_text(0), "Test portal  v1.0.0  ·  執行中", "the list shows it running")
	await _press(_find("ExtensionSettingsSaveButton"))
	_assert_equal(context.read_secret("password"), "pa55", "saving with an empty secret keeps the old one")
	_assert_equal(int(context.get_setting("changes_seen", 0)), 1, "a running extension hears about saved settings")

	await _toggle(false)
	_assert_equal(_host.status_of("portal"), ExtensionHostScript.STATUS_DISABLED, "the switch disables the extension")

	await _press(_find("ExtensionRemoveButton"))
	var remove_dialog := _refs.extension_remove_dialog as ConfirmationDialog
	_assert_true(remove_dialog.visible and remove_dialog.dialog_text.contains("密碼"), "removing asks first and mentions the password")
	remove_dialog.hide()
	remove_dialog.confirmed.emit()
	_assert_equal(list.item_count, 0, "the removed extension leaves the list")
	_assert_true(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(ROOT.path_join("portal"))), "removing deletes its files")
	_close_tab()
	_host.shutdown()
	_host.queue_free()
	await process_frame


func _open_tab(host) -> void:
	_window = Window.new()
	_window.size = Vector2i(640, 620)
	root.add_child(_window)
	var tabs := TabContainer.new()
	tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_window.add_child(tabs)
	var view = ExtensionsTabViewScript.new()
	_refs = view.build(tabs, _window)
	_controller = ExtensionsTabControllerScript.new()
	_controller.configure(host)
	_controller.bind(view, _refs)


func _close_tab() -> void:
	_controller.unbind()
	_window.queue_free()


func _input(key: String) -> LineEdit:
	return _find("ExtensionSetting_" + key) as LineEdit


func _find(node_name: String) -> Node:
	return _window.find_child(node_name, true, false)


func _press(button: Node) -> void:
	(button as Button).pressed.emit()
	await process_frame


func _toggle(enabled: bool) -> void:
	(_refs.extension_enabled_toggle as Button).button_pressed = enabled
	await process_frame


func _assert_true(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _assert_equal(actual, expected, message: String) -> void:
	if actual != expected:
		_failures += 1
		push_error("%s: expected %s, got %s" % [message, str(expected), str(actual)])
