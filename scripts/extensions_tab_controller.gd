class_name ExtensionsTabController
extends RefCounted

const ExtensionHostScript = preload("res://scripts/extension_host.gd")
const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

const STATUS_TEXT := {
	ExtensionHostScript.STATUS_DISABLED: "未啟用",
	ExtensionHostScript.STATUS_RUNNING: "執行中",
	ExtensionHostScript.STATUS_FAILED: "無法執行",
	ExtensionHostScript.STATUS_RESTART_REQUIRED: "重新啟動桌寵後套用",
}
const UNAVAILABLE_TEXT := "擴充功能只在從桌寵主程式啟動時提供。"

var tab_index := -1
var entries: Array[Dictionary] = []
var _host
var _view
var _list: ItemList
var _enabled_toggle: Button
var _import_button: Button
var _remove_button: Button
var _settings_panel: Control
var _settings_fields: VBoxContainer
var _feedback: Label
var _import_dialog: FileDialog
var _install_dialog: ConfirmationDialog
var _remove_dialog: ConfirmationDialog
var _setting_inputs: Dictionary = {}
var _pending_archive := ""


func configure(host) -> void:
	_host = host


func bind(view, refs: Dictionary) -> void:
	_view = view
	tab_index = int(refs["extensions_tab_index"])
	_list = refs["extension_list"] as ItemList
	_enabled_toggle = refs["extension_enabled_toggle"] as Button
	_import_button = refs["extension_import_button"] as Button
	_remove_button = refs["extension_remove_button"] as Button
	_settings_panel = refs["extension_settings_panel"] as Control
	_settings_fields = refs["extension_settings_fields"] as VBoxContainer
	_feedback = refs["extension_feedback"] as Label
	_import_dialog = refs["extension_import_dialog"] as FileDialog
	_install_dialog = refs["extension_install_dialog"] as ConfirmationDialog
	_remove_dialog = refs["extension_remove_dialog"] as ConfirmationDialog
	_view.extension_selected.connect(func(_index: int) -> void: _show_selected())
	_view.extension_enabled_toggled.connect(_set_selected_enabled)
	_view.import_requested.connect(_open_import_dialog)
	_view.archive_selected.connect(_confirm_install)
	_view.install_confirmed.connect(_install_pending_archive)
	_view.remove_requested.connect(_confirm_remove)
	_view.remove_confirmed.connect(_remove_selected)
	_view.settings_save_requested.connect(_save_settings)
	refresh_list()


func unbind() -> void:
	_view = null
	_list = null
	_enabled_toggle = null
	_import_button = null
	_remove_button = null
	_settings_panel = null
	_settings_fields = null
	_feedback = null
	_import_dialog = null
	_install_dialog = null
	_remove_dialog = null
	_setting_inputs = {}
	_pending_archive = ""
	entries.clear()
	tab_index = -1


func on_tab_changed(selected_tab: int) -> void:
	if selected_tab == tab_index:
		refresh_list()


func refresh_list(message := "") -> void:
	if _list == null:
		return
	var selected_id := String(_selected_entry().get("id", ""))
	entries.clear()
	if _host != null:
		entries = _host.list_extensions()
	_list.clear()
	for entry: Dictionary in entries:
		_list.add_item("%s  v%s  ·  %s" % [
			String(entry.name), String(entry.version), String(STATUS_TEXT[entry.status])
		])
		if String(entry.id) == selected_id:
			_list.select(_list.item_count - 1)
	if not _list.is_anything_selected() and _list.item_count > 0:
		_list.select(0)
	_import_button.disabled = _host == null
	_feedback.text = UNAVAILABLE_TEXT if _host == null else message
	_show_selected()


func _show_selected() -> void:
	var entry := _selected_entry()
	_remove_button.disabled = entry.is_empty()
	_enabled_toggle.disabled = entry.is_empty()
	_enabled_toggle.set_pressed_no_signal(bool(entry.get("enabled", false)))
	var fields: Array = entry.get("settings", [])
	_settings_panel.visible = not fields.is_empty()
	_setting_inputs = _view.show_settings_fields(
		_settings_fields, fields, _current_values(String(entry.get("id", "")), fields)
	)
	if String(entry.get("status", "")) == ExtensionHostScript.STATUS_FAILED:
		_feedback.text = "「%s」無法執行：%s" % [String(entry.name), String(entry.error)]


func _current_values(extension_id: String, fields: Array) -> Dictionary:
	var values := {}
	if extension_id.is_empty():
		return values
	var context = _host.context_for(extension_id)
	for field: Dictionary in fields:
		var key := String(field.key)
		values[key] = context.has_secret(key) \
				if String(field.type) == ExtensionManifestScript.SETTING_SECRET \
				else context.get_setting(key, "")
	return values


func _set_selected_enabled(enabled: bool) -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		return
	_host.set_enabled(String(entry.id), enabled)
	refresh_list("已啟用「%s」。" % String(entry.name) if enabled else "已停用「%s」。" % String(entry.name))


func _open_import_dialog() -> void:
	if _host != null and is_instance_valid(_import_dialog):
		_import_dialog.popup_centered_ratio(0.75)


func _confirm_install(path: String) -> void:
	_pending_archive = path
	_install_dialog.dialog_text = (
		"要安裝「%s」嗎？\n\n擴充功能是程式碼，權限和桌寵相同，"
		+ "可以讀寫你的檔案和連上網路。\n只安裝你信任來源的檔案。"
	) % path.get_file()
	_install_dialog.popup_centered()


func _install_pending_archive() -> void:
	if _pending_archive.is_empty():
		return
	var result: Dictionary = _host.install_archive(_pending_archive)
	_pending_archive = ""
	if not bool(result.ok):
		_feedback.text = "安裝失敗：%s" % String(result.error)
		return
	var extension_id := String(result.id)
	refresh_list(
		"已安裝「%s」v%s；重新啟動桌寵後套用。" % [String(result.manifest.name), String(result.manifest.version)]
		if _host.status_of(extension_id) == ExtensionHostScript.STATUS_RESTART_REQUIRED
		else "已安裝「%s」v%s；填好設定後開啟「啟用」。" % [String(result.manifest.name), String(result.manifest.version)]
	)
	_select_id(extension_id)


func _confirm_remove() -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		return
	_remove_dialog.dialog_text = "確定要移除「%s」嗎？\n\n它的設定和儲存的密碼也會一起刪除。" % String(entry.name)
	_remove_dialog.popup_centered()


func _remove_selected() -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		return
	if _host.uninstall(String(entry.id)):
		refresh_list("已移除「%s」。" % String(entry.name))
	else:
		_feedback.text = "移除失敗，檔案可能正被其他程式使用。"


func _save_settings() -> void:
	var entry := _selected_entry()
	if entry.is_empty():
		return
	var values := {}
	for key: String in _setting_inputs:
		values[key] = (_setting_inputs[key] as LineEdit).text
	var result: Dictionary = _host.save_settings(String(entry.id), values)
	refresh_list("已儲存「%s」的設定。" % String(entry.name) if bool(result.ok) else String(result.error))


func _select_id(extension_id: String) -> void:
	for index: int in entries.size():
		if String(entries[index].id) == extension_id:
			_list.select(index)
			_show_selected()
			return


func _selected_entry() -> Dictionary:
	if _list == null or not _list.is_anything_selected():
		return {}
	var index := int(_list.get_selected_items()[0])
	return entries[index] if index < entries.size() else {}
