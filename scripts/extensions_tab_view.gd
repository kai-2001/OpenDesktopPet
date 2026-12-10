class_name ExtensionsTabView
extends "res://scripts/details_tab_view.gd"

const SettingsToggleSwitchScript = preload("res://scripts/settings_toggle_switch.gd")
const ExtensionManifestScript = preload("res://scripts/extension_manifest.gd")

signal extension_selected(index: int)
signal extension_enabled_toggled(enabled: bool)
signal import_requested
signal archive_selected(path: String)
signal install_confirmed
signal remove_requested
signal remove_confirmed
signal settings_save_requested


func build(tabs: TabContainer, stats_window: Window) -> Dictionary:
	var scroll := ScrollContainer.new()
	scroll.name = "擴充"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var tab_index := tabs.get_tab_count()
	tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_bottom", 20)
	scroll.add_child(margin)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	var title: Label = _new_label("擴充功能", 24, _details_color("#20272b", "#f0f0f0"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)
	var hint: Label = _new_label(
		"擴充功能是程式碼，權限和桌寵相同；只安裝你信任來源的檔案。",
		13,
		_details_color("#68747a", "#9da1a6")
	)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(hint)

	var list := ItemList.new()
	list.name = "ExtensionList"
	list.custom_minimum_size = Vector2(0, 120)
	list.item_selected.connect(func(index: int) -> void: extension_selected.emit(index))
	content.add_child(list)

	var action_row := HFlowContainer.new()
	action_row.alignment = FlowContainer.ALIGNMENT_CENTER
	action_row.add_theme_constant_override("h_separation", 8)
	var enabled_row := HBoxContainer.new()
	enabled_row.add_theme_constant_override("separation", 4)
	var enabled_label: Label = _new_label("啟用", 14, _details_color("#445057", "#d4d4d4"))
	enabled_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	enabled_row.add_child(enabled_label)
	var enabled_toggle := SettingsToggleSwitchScript.new()
	enabled_toggle.name = "ExtensionEnabledToggle"
	enabled_toggle.configure(theme_mode, false)
	enabled_toggle.toggled.connect(
		func(enabled: bool) -> void: extension_enabled_toggled.emit(enabled)
	)
	enabled_row.add_child(enabled_toggle)
	action_row.add_child(enabled_row)
	var import_button := Button.new()
	import_button.name = "ExtensionImportButton"
	import_button.text = "匯入擴充功能"
	import_button.custom_minimum_size = Vector2(135, 40)
	_apply_secondary_button_style(import_button)
	import_button.pressed.connect(func() -> void: import_requested.emit())
	action_row.add_child(import_button)
	var remove_button := Button.new()
	remove_button.name = "ExtensionRemoveButton"
	remove_button.text = "移除"
	remove_button.custom_minimum_size = Vector2(90, 40)
	_apply_danger_button_style(remove_button)
	remove_button.pressed.connect(func() -> void: remove_requested.emit())
	action_row.add_child(remove_button)
	content.add_child(action_row)

	var settings_panel := VBoxContainer.new()
	settings_panel.name = "ExtensionSettings"
	settings_panel.add_theme_constant_override("separation", 8)
	var settings_title: Label = _new_label("設定", 17, _details_color("#30383c", "#f0f0f0"))
	settings_panel.add_child(settings_title)
	var fields_box := VBoxContainer.new()
	fields_box.name = "ExtensionSettingsFields"
	fields_box.add_theme_constant_override("separation", 6)
	settings_panel.add_child(fields_box)
	var save_button := Button.new()
	save_button.name = "ExtensionSettingsSaveButton"
	save_button.text = "儲存設定"
	save_button.custom_minimum_size = Vector2(120, 40)
	save_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_apply_primary_button_style(save_button)
	save_button.pressed.connect(func() -> void: settings_save_requested.emit())
	settings_panel.add_child(save_button)
	content.add_child(settings_panel)

	var feedback: Label = _new_label("", 13, _details_color("#238b9d", "#4fc1ff"))
	feedback.name = "ExtensionFeedback"
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(feedback)

	var import_dialog := FileDialog.new()
	import_dialog.name = "ExtensionImportDialog"
	import_dialog.title = "匯入擴充功能"
	import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	import_dialog.use_native_dialog = true
	import_dialog.add_filter("*.zip", "桌寵擴充功能")
	import_dialog.file_selected.connect(func(path: String) -> void: archive_selected.emit(path))
	stats_window.add_child(import_dialog)

	var install_dialog := ConfirmationDialog.new()
	install_dialog.name = "ExtensionInstallDialog"
	install_dialog.title = "安裝擴充功能"
	install_dialog.ok_button_text = "安裝"
	install_dialog.confirmed.connect(func() -> void: install_confirmed.emit())
	stats_window.add_child(install_dialog)

	var remove_dialog := ConfirmationDialog.new()
	remove_dialog.name = "ExtensionRemoveDialog"
	remove_dialog.title = "移除擴充功能"
	remove_dialog.ok_button_text = "移除"
	remove_dialog.confirmed.connect(func() -> void: remove_confirmed.emit())
	stats_window.add_child(remove_dialog)

	return {
		"extensions_tab_index": tab_index,
		"extension_list": list,
		"extension_enabled_toggle": enabled_toggle,
		"extension_import_button": import_button,
		"extension_remove_button": remove_button,
		"extension_settings_panel": settings_panel,
		"extension_settings_fields": fields_box,
		"extension_feedback": feedback,
		"extension_import_dialog": import_dialog,
		"extension_install_dialog": install_dialog,
		"extension_remove_dialog": remove_dialog,
	}


func show_settings_fields(box: VBoxContainer, fields: Array, values: Dictionary) -> Dictionary:
	for child: Node in box.get_children():
		box.remove_child(child)
		child.queue_free()
	var inputs := {}
	for field: Dictionary in fields:
		var key := String(field.key)
		box.add_child(_new_label(String(field.label), 14, _details_color("#445057", "#d4d4d4")))
		var input := LineEdit.new()
		input.name = "ExtensionSetting_" + key
		input.custom_minimum_size.y = 36
		if String(field.type) == ExtensionManifestScript.SETTING_SECRET:
			input.secret = true
			input.placeholder_text = "已儲存；留空表示不變更" if bool(values.get(key, false)) \
					else String(field.get("placeholder", ""))
		else:
			input.text = String(values.get(key, ""))
			input.placeholder_text = String(field.get("placeholder", ""))
		box.add_child(input)
		inputs[key] = input
	return inputs
