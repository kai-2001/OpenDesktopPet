$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

function Read-Source([string]$relativePath) {
	return Get-Content -LiteralPath (Join-Path $projectRoot $relativePath) -Encoding utf8 -Raw
}

function Assert-Architecture([bool]$condition, [string]$message) {
	if (-not $condition) {
		throw $message
	}
}

$details = @(
	'scripts/details_tab_view.gd',
	'scripts/status_tab_view.gd',
	'scripts/reminders_tab_view.gd',
	'scripts/settings_tab_view.gd',
	'scripts/agent_tab_view.gd',
	'scripts/character_tab_view.gd'
) | ForEach-Object { Read-Source $_ } | Out-String
$menu = Read-Source 'scripts/pet_menu_builder.gd'
$main = Read-Source 'scripts/main.gd'
$state = Read-Source 'scripts/pet_state.gd'
$visual = Read-Source 'scripts/pet_visual.gd'
$manager = Read-Source 'scripts/character_pack_manager.gd'
$statsCoordinator = Read-Source 'scripts/stats_window_coordinator.gd'
$agentController = Read-Source 'scripts/agent_integration_controller.gd'
$codexTrustService = Read-Source 'scripts/codex_hook_trust_service.gd'
$reminderPanel = Read-Source 'scripts/task_reminder_panel.gd'
$reminderItem = Read-Source 'scripts/task_reminder_item.gd'
$reminderCoordinator = Read-Source 'scripts/task_reminder_coordinator.gd'
$reminderPresentation = Read-Source 'scripts/task_reminder_presentation_coordinator.gd'
$reminderBadge = Read-Source 'scripts/task_reminder_badge.gd'
$windowsActivator = Read-Source 'native/windows/src/windows_window_activator.cpp'
$windowsExtension = Read-Source 'native/windows/windows_window_activator.gdextension'
$releasePreparation = Read-Source 'tools/prepare_windows_release.ps1'
$updateCoordinator = Read-Source 'scripts/update_check_coordinator.gd'
$exportPresets = Read-Source 'export_presets.cfg'
$appShell = Read-Source 'scripts/app_shell.gd'


$tabControllers = @(
	'scripts/status_tab_presenter.gd',
	'scripts/settings_tab_controller.gd',
	'scripts/character_tab_controller.gd',
	'scripts/agent_settings_panel_controller.gd'
) | ForEach-Object { Read-Source $_ } | Out-String
$detailsControls = '\b(Label|Button|CheckBox|SpinBox|OptionButton|ItemList|HSlider|LineEdit|ProgressBar|ScrollContainer|TabContainer)\.new\(\)'
Assert-Architecture ($main -notmatch $detailsControls) `
	'main.gd must leave building details-window controls to the tab views.'
Assert-Architecture ($tabControllers -notmatch $detailsControls) `
	'Tab controllers must leave building controls to the tab views.'
Assert-Architecture ($main -notmatch '"(performance|appearance|power|behavior)"') `
	'main.gd must leave the settings tab options to SettingsTabController.'
Assert-Architecture ($details -notmatch 'host\.') `
	'Details tab views must not depend on host private APIs.'
Assert-Architecture ($main -notmatch 'build_(status|settings|character)_tab\(\s*tabs,\s*self') `
	'main.gd must not pass itself as the details-window host.'
Assert-Architecture ($state -notmatch 'FileAccess|DirAccess|OS\.execute|Time\.(get_unix_time_from_system|get_date_string_from_system)') `
	'PetState must delegate persistence and system time.'
Assert-Architecture ($main -notmatch 'OS\.execute|AUTOSTART_REGISTRY_KEY|_registry_executable') `
	'main.gd must not contain Windows Registry implementation details.'
Assert-Architecture ($main -notmatch 'StatusIndicator|TCPServer|InstanceLink') `
	'main.gd must leave the tray icon and the single-instance link to AppShell, which outlives the pet.'
Assert-Architecture ($appShell -notmatch 'state\.|PetState') `
	'AppShell must not reach into gameplay state; the pet saves itself.'
Assert-Architecture ($visual -notmatch 'func _validate_action') `
	'PetVisual must not own character-pack action validation.'
Assert-Architecture ($details -notmatch 'autostart_query_requested') `
	'The settings tab must not emit autostart queries before signal wiring.'
Assert-Architecture ($statsCoordinator -notmatch 'HSlider|create_slider_grabber_texture') `
	'The shared details theme must not style the visual-size slider globally.'
Assert-Architecture ($details -notmatch 'set_texture|get_theme_texture') `
	'The details UI must not use nonexistent Godot Theme texture APIs.'
Assert-Architecture ($details -notmatch 'visual_scale_panel\.gui_input\.connect') `
	'The visual-size settings row must not capture wheel input.'
Assert-Architecture ($details -notmatch 'visual_scale_panel|visual_scale_panel_style') `
	'Visual-size controls must use the standard settings layout without a card background.'
Assert-Architecture ($details -notmatch 'focus_mode_check_box\.text = .*idle') `
	'The focus-mode label must not expose implementation wording.'
Assert-Architecture ($menu -notmatch 'SIZE_SMALLER_ITEM_ID|SIZE_LARGER_ITEM_ID') `
	'The details settings must be the only visual-size adjustment surface.'
Assert-Architecture ($state -notmatch 'PetVisualScript') `
	'Gameplay state must not depend on the visual renderer.'
Assert-Architecture ($state -notmatch 'func change_visual_size' -and $visual -notmatch 'func change_visual_size') `
	'Obsolete incremental visual-size entry points must stay removed.'
Assert-Architecture ($visual -notmatch '_keep_frame_inside_viewport|_axis_containment_shift') `
	'Frame changes must not apply a second per-frame viewport shift.'
Assert-Architecture ($visual -notmatch '_grow_window_to_fit_frame') `
	'Animation frames must not resize the native window independently.'
Assert-Architecture ($main -notmatch 'set_channel_enabled|set_target_executable_path|refresh_agent_executable_path|codex_trust_dialog') `
	'main.gd must delegate the Agent tab to AgentSettingsPanelController.'
Assert-Architecture ($details -notmatch 'signal agent_[a-z_]+_enabled_toggled|signal [a-z_]+_executable_path_changed\(path') `
	'Agent tab switches and paths must be generated from AgentChannelCatalog.'
Assert-Architecture ($main -notmatch 'CharacterPackManagerScript') `
	'main.gd must not depend directly on CharacterPackManager.'
Assert-Architecture ($main -notmatch '_agent_notification_queue') `
	'Agent notifications must replace the active bubble instead of queueing.'
Assert-Architecture ($agentController -notmatch 'func _write_bridge_files') `
	'Agent notifications must not write duplicate bridge flag files.'
Assert-Architecture ($agentController -notmatch 'CODEX_TRUST_POLL_INTERVALS_MS|_poll_codex_trust_monitor|_schedule_next_codex_trust_check') `
	'Codex Hook trust must not be checked by background polling.'
Assert-Architecture ($main -notmatch '_reopen_codex_trust_dialog') `
	'Opening Codex Hook review must not immediately reopen the blocking trust dialog.'
Assert-Architecture ($agentController -notmatch 'func _normalize_agent|func _target_display_name') `
	'Codex integration must not own cross-Agent display and normalization rules.'
Assert-Architecture ($agentController -notmatch 'SetForegroundWindow|AppActivate|WindowsForegroundAppMonitor') `
	'Codex runtime integration must not launch a PowerShell foreground helper.'
Assert-Architecture ($main -notmatch 'HTTPRequest') `
	'main.gd must delegate network requests to UpdateCheckCoordinator.'

Assert-Architecture ($manager -match 'CharacterPackValidatorScript') `
	'CharacterPackManager must use the shared action validator.'
Assert-Architecture ($statsCoordinator -match 'panel\.theme = _create_details_theme\(\)') `
	'StatsWindowCoordinator must apply the complete details-window theme.'
Assert-Architecture ($state -match 'PetVisualScaleScript' -and $visual -match 'PetVisualScaleScript') `
	'State and rendering must share the visual-size policy.'

Assert-Architecture ($reminderPanel -notmatch 'StyleBoxFlat\.new') `
	'TaskReminderPanel must delegate visual tokens and styles to TaskReminderTheme.'
Assert-Architecture ($reminderItem -notmatch '_coordinator') `
	'TaskReminderItem must communicate through signals instead of depending on the coordinator.'
Assert-Architecture ($reminderItem -notmatch 'CheckBox|in_progress|cancelled') `
	'Task reminder rows must use explicit actions and the binary pending/completed state.'
Assert-Architecture ($reminderPanel -notmatch 'ReminderStatus|OptionButton|in_progress|cancelled') `
	'Task reminder editing must not expose obsolete workflow states.'
Assert-Architecture ($reminderCoordinator -notmatch 'Control|Container|Button|Label') `
	'TaskReminderCoordinator must remain independent from presentation controls.'
Assert-Architecture ($reminderCoordinator -notmatch 'startup_notice|_display_title') `
	'TaskReminderCoordinator must not own reminder presentation text.'
Assert-Architecture ($reminderPresentation -notmatch '\b(Control|Container|Button)\b|:\s*Label\b|Label\.new') `
	'TaskReminderPresentationCoordinator must not depend on UI controls.'
Assert-Architecture ($reminderBadge -notmatch 'TaskReminderCoordinator|today_count|overdue_count') `
	'TaskReminderBadge must render a display state without reminder-domain rules.'

Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match '(?s)Start-Process.*-WindowStyle Normal') `
	'Codex Hook review must explicitly create a visible Windows console.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match 'OpenDesktopPetCodexHookReview') `
	'Codex Hook review must prevent duplicate interactive windows.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match "TERM = 'xterm-256color'") `
	'Codex Hook review must launch its TUI with an interactive terminal mode.'
Assert-Architecture ($codexTrustService -notmatch '"-NoExit"') `
	'Codex Hook review must not leave an empty PowerShell host behind.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match "method = 'hooks/list'") `
	'Codex Hook trust checks must inspect the Codex-reported status.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match "ValidateSet\('Availability', 'Status', 'Launch', 'Review'\)") `
	'Codex Hook review must provide a separate executable availability check.'
Assert-Architecture ($agentController -match '(?s)func _run_codex_setup_task.*get_codex_availability_status\(\).*_run_codex_configuration_tool.*get_codex_hook_trust_status\(\)') `
	'Codex availability must be checked before installing or validating hooks.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match "(?s)\`$reviewArguments = @\('--no-alt-screen'\).*& \`$codexExecutable @reviewArguments") `
	'Codex Hook review must launch the interactive Codex TUI.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match "\`$reviewArguments \+= '--no-daemon'") `
	'Codex Hook review must bypass the Desktop CLI background server when supported.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -notmatch "--no-alt-screen '/hooks'") `
	'Codex Hook review must not submit /hooks as an Agent prompt.'
Assert-Architecture ((Read-Source 'tools/codex_hook_review.ps1') -match [regex]::Escape('.vscode\extensions')) `
	'Codex Hook review must support the executable bundled with the VS Code extension.'

Assert-Architecture ($agentController -match '_focus_target\(TARGET_VSCODE\)') `
	'Codex focus must route VS Code notifications to the configured VS Code target.'
Assert-Architecture ($agentController -match '"--reuse-window"') `
	'Codex focus must reuse the selected VS Code window.'
Assert-Architecture ($agentController -match '_detect_claude_app_from_appx') `
	'Claude Desktop detection must support Microsoft Store Appx installations.'
Assert-Architecture ($agentController -match 'ClassDB\.instantiate\("WindowsWindowActivator"\)') `
	'Codex focus must use the in-process Windows GDExtension.'
Assert-Architecture ($agentController -match 'focus_executable') `
	'Codex focus must verify native window activation.'
Assert-Architecture ($agentController -match '(?s)func _focus_target\(.*?_detect_executable_path\(target_app\)') `
	'Agent focus must recover an invalid executable path on click.'
Assert-Architecture ($windowsActivator -match 'QueryFullProcessImageNameW') `
	'The native activator must match windows by configured executable path.'
Assert-Architecture ($windowsActivator -match 'SetForegroundWindow') `
	'The native activator must use the Win32 foreground API in-process.'
Assert-Architecture ($windowsActivator -match 'is_executable_foreground') `
	'The native activator must support a one-shot foreground check.'
Assert-Architecture ($windowsActivator -notmatch 'powershell|cmd\.exe|CreateProcess') `
	'The native activator must not launch a shell or helper process.'

Assert-Architecture ($releasePreparation -match 'codex_hook_review\.ps1') `
	'Windows releases must include the Codex Hook review helper.'
Assert-Architecture ($releasePreparation -match 'install_pi_integration\.ps1') `
	'Windows releases must include the Pi integration installer.'
Assert-Architecture ($releasePreparation -match 'pi_agent_notify\.ts') `
	'Windows releases must include the Pi notification extension.'
Assert-Architecture ($windowsExtension -match 'windows\.debug\.x86_64') `
	'The Windows GDExtension must provide an x64 debug library.'
Assert-Architecture ($windowsExtension -match 'windows\.release\.x86_64') `
	'The Windows GDExtension must provide an x64 release library.'
Assert-Architecture ($releasePreparation -match [regex]::Escape('open_desktop_pet_windows.windows.template_release.x86_64.dll')) `
	'The release package must include the native Windows GDExtension.'
Assert-Architecture ($exportPresets -match 'exclude_filter=.*tmp/\*') `
	'The public export must exclude local temporary and test artifacts.'
$appPreset = [regex]::Match($exportPresets, '(?s)\[preset\.0\]\s.*?exclude_filter="([^"]*)"')
Assert-Architecture ($appPreset.Success -and ($appPreset.Groups[1].Value -split ',' -contains 'extensions/*')) `
	'The app export must not bundle optional extensions.'
$extensionPresets = [regex]::Matches($exportPresets, '(?s)name="Extension (\w+)".*?export_files=PackedStringArray\(([^)]*)\)')
Assert-Architecture ($extensionPresets.Count -gt 0) `
	'Each optional extension needs an export preset named "Extension <id>".'
foreach ($extensionPreset in $extensionPresets) {
	$extensionFolder = 'res://extensions/' + $extensionPreset.Groups[1].Value + '/'
	$exportedFiles = [regex]::Matches($extensionPreset.Groups[2].Value, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
	Assert-Architecture ($exportedFiles.Count -gt 0 -and -not ($exportedFiles | Where-Object { -not $_.StartsWith($extensionFolder) })) `
		"The $extensionFolder pack must export only files from its own folder."
}
Assert-Architecture ((Read-Source 'tools/prepare_extension_release.ps1') -match 'check_release_privacy\.ps1') `
	'Extension packages must be checked for paths from private folders.'
Assert-Architecture ($releasePreparation -match 'check_release_privacy\.ps1') `
	'Windows releases must be checked for paths from private folders.'
Assert-Architecture ($updateCoordinator -match 'max_redirects = 0') `
	'Update checks must not follow redirects to other hosts.'

& git -C $projectRoot diff --check
if ($LASTEXITCODE -ne 0) {
	throw 'git diff --check failed.'
}

Write-Output 'ARCHITECTURE_CHECKS_OK'
