param(
    [Parameter(Mandatory = $true)]
    [string]$GodotExe
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
& (Join-Path $PSScriptRoot 'run_architecture_checks.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'Architecture checks failed.'
}
& (Join-Path $PSScriptRoot 'codex_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'Codex integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'codex_notify_router_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'Codex notification router checks failed.'
}
& (Join-Path $PSScriptRoot 'copilot_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'Copilot integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'copilot_notify_bridge_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'Copilot notification bridge checks failed.'
}
& (Join-Path $PSScriptRoot 'opencode_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'OpenCode integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'opencode_notify_bridge_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'OpenCode notification bridge checks failed.'
}
& (Join-Path $PSScriptRoot 'claude_code_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'Claude Code integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'claude_code_notify_bridge_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'Claude Code notification bridge checks failed.'
}
& (Join-Path $PSScriptRoot 'gemini_cli_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'Gemini CLI integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'gemini_cli_notify_bridge_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'Gemini CLI notification bridge checks failed.'
}
& (Join-Path $PSScriptRoot 'antigravity_cli_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
    throw 'Antigravity CLI integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'antigravity_cli_notify_bridge_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'Antigravity CLI notification bridge checks failed.'
}
& (Join-Path $PSScriptRoot 'pi_integration_installer_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'Pi integration installer checks failed.'
}
& (Join-Path $PSScriptRoot 'open_desktop_pet_uninstaller_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'OpenDesktopPet uninstaller checks failed.'
}
& (Join-Path $PSScriptRoot 'open_desktop_pet_uninstaller_cleanup_test.ps1')
if ($LASTEXITCODE -ne 0) {
	throw 'OpenDesktopPet uninstaller cleanup checks failed.'
}
$isolatedAppData = Join-Path $env:TEMP (
    'OpenDesktopPet-Automated-Validation-' + [guid]::NewGuid().ToString('N')
)
$isolatedCodexHome = Join-Path $isolatedAppData 'codex-home'
$productionSave = Join-Path $env:APPDATA 'Godot\app_userdata\Open Desktop Pet\save_v2.json'
$productionHashBefore = if (Test-Path $productionSave) {
    (Get-FileHash -LiteralPath $productionSave -Algorithm SHA256).Hash
} else {
    ''
}

New-Item -ItemType Directory -Force -Path $isolatedAppData | Out-Null
$originalAppData = $env:APPDATA
$originalCodexHome = $env:CODEX_HOME
try {
    $env:APPDATA = $isolatedAppData
    $env:CODEX_HOME = $isolatedCodexHome
    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $agentConfigurationOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/agent_configuration_check_test.gd' 2>&1
    $agentConfigurationExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $agentConfigurationOutput | Write-Output
    if ($agentConfigurationExitCode -ne 0 -or -not ($agentConfigurationOutput -match 'AGENT_CONFIGURATION_CHECK_TEST_OK')) {
        throw 'Agent configuration check validation failed.'
    }

    $agentRuntimeOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/agent_runtime_state_test.gd' 2>&1
    $agentRuntimeExitCode = $LASTEXITCODE
    $agentRuntimeOutput | Write-Output
    if ($agentRuntimeExitCode -ne 0 -or -not ($agentRuntimeOutput -match 'AGENT_RUNTIME_STATE_TEST_OK')) {
        throw 'Agent runtime state validation failed.'
    }

    $agentRouterOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/agent_notification_router_test.gd' 2>&1
    $agentRouterExitCode = $LASTEXITCODE
    $agentRouterOutput | Write-Output
    if ($agentRouterExitCode -ne 0 -or -not ($agentRouterOutput -match 'AGENT_NOTIFICATION_ROUTER_TEST_OK')) {
        throw 'Agent notification router validation failed.'
    }

	$codexTrustOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/codex_hook_trust_service_test.gd' 2>&1
	$codexTrustExitCode = $LASTEXITCODE
	$codexTrustOutput | Write-Output
	if ($codexTrustExitCode -ne 0 -or -not ($codexTrustOutput -match 'CODEX_HOOK_TRUST_SERVICE_TEST_OK')) {
		throw 'Codex Hook trust service validation failed.'
	}

	$ErrorActionPreference = 'Continue'
	$codexPetOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/codex_pet_importer_test.gd' 2>&1
	$codexPetExitCode = $LASTEXITCODE
	$ErrorActionPreference = $previousErrorActionPreference
	$codexPetOutput | Write-Output
	if ($codexPetExitCode -ne 0 -or -not ($codexPetOutput -match 'CODEX_PET_IMPORTER_TEST_OK')) {
		throw 'Codex Pet importer validation failed.'
	}

	$ErrorActionPreference = 'Continue'
	$updateCheckOutput =& $GodotExe --headless --path $projectRoot --script 'res://tests/update_check_test.gd' 2>&1
	$updateCheckExitCode = $LASTEXITCODE
	$ErrorActionPreference = $previousErrorActionPreference
	$updateCheckOutput | Write-Output
	if ($updateCheckExitCode -ne 0 -or -not ($updateCheckOutput -match 'UPDATE_CHECK_TEST_OK')) {
		throw 'Update check validation failed.'
	}

	$ErrorActionPreference = 'Continue'
	$updateInstallerOutput =& $GodotExe --headless --path $projectRoot --script 'res://tests/update_installer_test.gd' 2>&1
	$updateInstallerExitCode = $LASTEXITCODE
	$ErrorActionPreference = $previousErrorActionPreference
	$updateInstallerOutput | Write-Output
	if ($updateInstallerExitCode -ne 0 -or -not ($updateInstallerOutput -match 'UPDATE_INSTALLER_TEST_OK')) {
		throw 'Update installer validation failed.'
	}

	$ErrorActionPreference = 'Continue'
	$cjkLineBreaksOutput =& $GodotExe --headless --path $projectRoot --script 'res://tests/cjk_line_breaks_test.gd' 2>&1
	$cjkLineBreaksExitCode = $LASTEXITCODE
	$ErrorActionPreference = $previousErrorActionPreference
	$cjkLineBreaksOutput | Write-Output
	if ($cjkLineBreaksExitCode -ne 0 -or -not ($cjkLineBreaksOutput -match 'CJK_LINE_BREAKS_TEST_OK')) {
		throw 'CJK line break validation failed.'
	}

    $ErrorActionPreference = 'Continue'
    $gameplayOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/gameplay_state_test.gd' 2>&1
    $gameplayExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
	$gameplayOutput | Write-Output
    if ($gameplayExitCode -ne 0 -or -not ($gameplayOutput -match 'GAMEPLAY_STATE_TEST_OK')) {
		throw 'Gameplay state validation failed.'
	}

	$ErrorActionPreference = 'Continue'
	$taskReminderLog = Join-Path $isolatedAppData 'task-reminder-test.log'
	$taskReminderOutput = & $GodotExe --headless --log-file $taskReminderLog --path $projectRoot --script 'res://tests/task_reminder_test.gd' 2>&1
	$taskReminderExitCode = $LASTEXITCODE
	$ErrorActionPreference = $previousErrorActionPreference
	$taskReminderOutput | Write-Output
	for ($attempt = 0; $attempt -lt 20 -and -not (Test-Path -LiteralPath $taskReminderLog); $attempt++) {
		Start-Sleep -Milliseconds 50
	}
	$taskReminderLogOutput = if (Test-Path -LiteralPath $taskReminderLog) {
		Get-Content -LiteralPath $taskReminderLog -Raw -Encoding UTF8
	} else {
		''
	}
	$taskReminderLogOutput | Write-Output
	if ($taskReminderExitCode -ne 0 -or -not ($taskReminderLogOutput -match 'TASK_REMINDER_TEST_OK')) {
		throw 'Task reminder validation failed.'
	}

	$taskReminderBadgeLog = Join-Path $isolatedAppData 'task-reminder-badge-test.log'
	$taskReminderBadgeOutput = & $GodotExe --headless --log-file $taskReminderBadgeLog --path $projectRoot --script 'res://tests/task_reminder_badge_test.gd' 2>&1
	$taskReminderBadgeExitCode = $LASTEXITCODE
	$taskReminderBadgeOutput | Write-Output
	for ($attempt = 0; $attempt -lt 20 -and -not (Test-Path -LiteralPath $taskReminderBadgeLog); $attempt++) {
		Start-Sleep -Milliseconds 50
	}
	$taskReminderBadgeLogOutput = if (Test-Path -LiteralPath $taskReminderBadgeLog) {
		Get-Content -LiteralPath $taskReminderBadgeLog -Raw -Encoding UTF8
	} else {
		''
	}
	$taskReminderBadgeLogOutput | Write-Output
	if ($taskReminderBadgeExitCode -ne 0 -or -not ($taskReminderBadgeLogOutput -match 'TASK_REMINDER_BADGE_TEST_OK')) {
		throw 'Task reminder badge validation failed.'
	}

    $ErrorActionPreference = 'Continue'
    $agentNotificationReceiverOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/local_agent_notification_receiver_test.gd' 2>&1
    $agentNotificationReceiverExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $agentNotificationReceiverOutput | Write-Output
    if ($agentNotificationReceiverExitCode -ne 0 -or -not ($agentNotificationReceiverOutput -match 'LOCAL_AGENT_NOTIFICATION_RECEIVER_TEST_OK')) {
        throw 'Local Agent notification receiver validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $windowsActivatorOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/windows_window_activator_test.gd' 2>&1
    $windowsActivatorExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $windowsActivatorOutput | Write-Output
    if ($windowsActivatorExitCode -ne 0 -or -not ($windowsActivatorOutput -match 'WINDOWS_WINDOW_ACTIVATOR_TEST_OK')) {
        throw 'Windows window activator validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $secretFileOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/secret_file_test.gd' 2>&1
    $secretFileExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $secretFileOutput | Write-Output
    if ($secretFileExitCode -ne 0 -or -not ($secretFileOutput -match 'SECRET_FILE_TEST_OK')) {
        throw 'Secret file validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $extensionHostOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/extension_host_test.gd' 2>&1
    $extensionHostExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $extensionHostOutput | Write-Output
    if ($extensionHostExitCode -ne 0 -or -not ($extensionHostOutput -match 'EXTENSION_HOST_TEST_OK')) {
        throw 'Extension host validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $extensionsTabOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/extensions_tab_test.gd' 2>&1
    $extensionsTabExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $extensionsTabOutput | Write-Output
    if ($extensionsTabExitCode -ne 0 -or -not ($extensionsTabOutput -match 'EXTENSIONS_TAB_TEST_OK')) {
        throw 'Extensions tab validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $networkLoginOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/network_login_extension_test.gd' 2>&1
    $networkLoginExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $networkLoginOutput | Write-Output
    if ($networkLoginExitCode -ne 0 -or -not ($networkLoginOutput -match 'NETWORK_LOGIN_EXTENSION_TEST_OK')) {
        throw 'Network login extension validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $windowsAutostartOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/windows_autostart_service_test.gd' 2>&1
    $windowsAutostartExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $windowsAutostartOutput | Write-Output
    if ($windowsAutostartExitCode -ne 0 -or -not ($windowsAutostartOutput -match 'WINDOWS_AUTOSTART_SERVICE_TEST_OK')) {
        throw 'Windows autostart service validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $agentSettingsUiOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/agent_settings_ui_test.gd' 2>&1
    $agentSettingsUiExitCode = $LASTEXITCODE
    $agentSettingsUiOutput | Write-Output
    if ($agentSettingsUiExitCode -ne 0 -or -not ($agentSettingsUiOutput -match 'AGENT_SETTINGS_UI_TEST_OK')) {
        throw 'Agent settings UI validation failed.'
    }
    $agentChannelCatalogOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/agent_channel_catalog_test.gd' 2>&1
    $agentChannelCatalogExitCode = $LASTEXITCODE
    $agentChannelCatalogOutput | Write-Output
    if ($agentChannelCatalogExitCode -ne 0 -or -not ($agentChannelCatalogOutput -match 'AGENT_CHANNEL_CATALOG_TEST_OK')) {
        throw 'Agent channel catalog validation failed.'
    }
    $agentSettingsGoldenOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/agent_settings_golden_test.gd' 2>&1
    $agentSettingsGoldenExitCode = $LASTEXITCODE
    $agentSettingsGoldenOutput | Write-Output
    if ($agentSettingsGoldenExitCode -ne 0 -or -not ($agentSettingsGoldenOutput -match 'AGENT_SETTINGS_GOLDEN_TEST_OK')) {
        throw 'Agent settings golden validation failed.'
    }
    $codexTrustCheckOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/codex_trust_check_test.gd' 2>&1
    $codexTrustCheckExitCode = $LASTEXITCODE
    $codexTrustCheckOutput | Write-Output
    if ($codexTrustCheckExitCode -ne 0 -or -not ($codexTrustCheckOutput -match 'CODEX_TRUST_CHECK_TEST_OK')) {
        throw 'Codex trust check validation failed.'
    }
    $detailsWindowGoldenOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/details_window_golden_test.gd' 2>&1
    $detailsWindowGoldenExitCode = $LASTEXITCODE
    $detailsWindowGoldenOutput | Write-Output
    if ($detailsWindowGoldenExitCode -ne 0 -or -not ($detailsWindowGoldenOutput -match 'DETAILS_WINDOW_GOLDEN_TEST_OK')) {
        throw 'Details window golden validation failed.'
    }
    $settingsTabControllerOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/settings_tab_controller_test.gd' 2>&1
    $settingsTabControllerExitCode = $LASTEXITCODE
    $settingsTabControllerOutput | Write-Output
    if ($settingsTabControllerExitCode -ne 0 -or -not ($settingsTabControllerOutput -match 'SETTINGS_TAB_CONTROLLER_TEST_OK')) {
        throw 'Settings tab controller validation failed.'
    }
    $fixedWindowCacheOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/fixed_window_cache_test.gd' 2>&1
    $fixedWindowCacheExitCode = $LASTEXITCODE
    $fixedWindowCacheOutput | Write-Output
    if ($fixedWindowCacheExitCode -ne 0 -or -not ($fixedWindowCacheOutput -match 'FIXED_WINDOW_CACHE_TEST_OK')) {
        throw 'Fixed window cache validation failed.'
    }
    $instanceLinkOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/instance_link_test.gd' 2>&1
    $instanceLinkExitCode = $LASTEXITCODE
    $instanceLinkOutput | Write-Output
    if ($instanceLinkExitCode -ne 0 -or -not ($instanceLinkOutput -match 'INSTANCE_LINK_TEST_OK')) {
        throw 'Instance link validation failed.'
    }
    $codexSleepTransitionOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/codex_sleep_transition_test.gd' 2>&1
    $codexSleepTransitionExitCode = $LASTEXITCODE
    $codexSleepTransitionOutput | Write-Output
    if ($codexSleepTransitionExitCode -ne 0 -or -not ($codexSleepTransitionOutput -match 'CODEX_SLEEP_TRANSITION_TEST_OK')) {
        throw 'Codex sleep transition validation failed.'
    }
    $petEffectControllerOutput = & $GodotExe --headless --path $projectRoot --script 'res://tests/pet_effect_controller_test.gd' 2>&1
    $petEffectControllerExitCode = $LASTEXITCODE
    $petEffectControllerOutput | Write-Output
    if ($petEffectControllerExitCode -ne 0 -or -not ($petEffectControllerOutput -match 'PET_EFFECT_CONTROLLER_TEST_OK')) {
        throw 'Pet effect controller validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $taskReminderVisualOutput = & $GodotExe --path $projectRoot --script 'res://tests/task_reminder_visual_test.gd' 2>&1
    $taskReminderVisualExitCode = $LASTEXITCODE
    $taskReminderVisualOutput | Write-Output
    if ($taskReminderVisualExitCode -ne 0 -or -not ($taskReminderVisualOutput -match 'TASK_REMINDER_VISUAL_TEST_OK')) {
        throw 'Task reminder visual validation failed.'
    }
    $imeCharRepairOutput = & $GodotExe --path $projectRoot --script 'res://tests/windows_ime_char_repair_test.gd' 2>&1
    $imeCharRepairExitCode = $LASTEXITCODE
    $imeCharRepairOutput | Write-Output
    if ($imeCharRepairExitCode -ne 0 -or -not ($imeCharRepairOutput -match 'WINDOWS_IME_CHAR_REPAIR_TEST_OK')) {
        throw 'Windows IME character repair validation failed.'
    }
    $agentRuntimeOwnerOutput = & $GodotExe --path $projectRoot --script 'res://tests/agent_runtime_owner_test.gd' 2>&1
    $agentRuntimeOwnerExitCode = $LASTEXITCODE
    $agentRuntimeOwnerOutput | Write-Output
    if ($agentRuntimeOwnerExitCode -ne 0 -or -not ($agentRuntimeOwnerOutput -match 'AGENT_RUNTIME_OWNER_TEST_OK')) {
        throw 'Agent runtime owner validation failed.'
    }
    $taskReminderBadgeVisualOutput = & $GodotExe --path $projectRoot --script 'res://tests/task_reminder_badge_visual_test.gd' 2>&1
    $taskReminderBadgeVisualExitCode = $LASTEXITCODE
    $taskReminderBadgeVisualOutput | Write-Output
    if ($taskReminderBadgeVisualExitCode -ne 0 -or -not ($taskReminderBadgeVisualOutput -match 'TASK_REMINDER_BADGE_VISUAL_TEST_OK')) {
        throw 'Task reminder badge visual validation failed.'
    }
    $ErrorActionPreference = $previousErrorActionPreference

    $ErrorActionPreference = 'Continue'
    $appShellOutput = & $GodotExe --path $projectRoot --script 'res://tests/app_shell_test.gd' 2>&1
    $appShellExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $appShellOutput | Write-Output
    if ($appShellExitCode -ne 0 -or -not ($appShellOutput -match 'APP_SHELL_TEST_OK')) {
        throw 'App shell validation failed.'
    }

    $ErrorActionPreference = 'Continue'
    $windowOutput = & $GodotExe --path $projectRoot --script 'res://tests/window_integration_test.gd' 2>&1
    $windowExitCode = $LASTEXITCODE
    $ErrorActionPreference = $previousErrorActionPreference
    $windowOutput | Write-Output
    if ($windowExitCode -ne 0 -or -not ($windowOutput -match 'WINDOW_INTEGRATION_TEST_OK')) {
        throw 'Window integration validation failed.'
    }
}
finally {
    $ErrorActionPreference = 'Stop'
    $env:APPDATA = $originalAppData
    $env:CODEX_HOME = $originalCodexHome
}

$productionHashAfter = if (Test-Path $productionSave) {
    (Get-FileHash -LiteralPath $productionSave -Algorithm SHA256).Hash
} else {
    ''
}
if ($productionHashBefore -ne $productionHashAfter) {
    throw 'Production save changed during isolated validation.'
}

Write-Output 'Not run here because they take over the desktop: run_native_click_through_test.ps1 (moves the real cursor) and windows_window_activator_focus_test.gd (needs OPEN_DESKTOP_PET_FOCUS_TEST_EXECUTABLE and steals focus).'
Write-Output 'AUTOMATED_VALIDATION_OK'
