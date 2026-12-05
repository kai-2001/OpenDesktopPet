$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$installerPath = Join-Path $projectRoot 'tools\install_opencode_integration.ps1'
$testRoot = Join-Path $env:TEMP (
    'OpenDesktopPet-OpenCode-Installer-Test-' + [guid]::NewGuid().ToString('N')
)
$oldUserProfile = $env:USERPROFILE

function Assert-Installer([bool]$condition, [string]$message) {
    if (-not $condition) {
        throw $message
    }
}

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    $env:USERPROFILE = $testRoot

    & $installerPath | Out-Null
    $pluginPath = Join-Path $testRoot '.config\opencode\plugins\open-desktop-pet.js'
    $bridgePath = Join-Path $testRoot '.open-desktop-pet\opencode_notify.ps1'
    $markerPath = Join-Path $testRoot '.open-desktop-pet\open_desktop_pet_opencode_installed.txt'
    Assert-Installer (Test-Path -LiteralPath $pluginPath) 'OpenCode plugin was not installed.'
    Assert-Installer (Test-Path -LiteralPath $bridgePath) 'OpenCode bridge was not installed.'
    Assert-Installer (Test-Path -LiteralPath $markerPath) 'OpenCode install marker was not written.'
    $pluginText = Get-Content -LiteralPath $pluginPath -Raw -Encoding UTF8
    Assert-Installer ($pluginText.Contains('session.idle')) 'Plugin does not listen for session.idle.'
    Assert-Installer ($pluginText.Contains('agent-turn-complete')) 'Plugin does not send completion events.'
    Assert-Installer ($pluginText.Contains('node:child_process')) `
        'OpenCode plugin must use the Node-compatible child process API.'
    Assert-Installer (-not $pluginText.Contains('Bun.spawn')) `
        'OpenCode Desktop plugin must not depend on Bun.spawn.'
    $bridgeText = Get-Content -LiteralPath $bridgePath -Raw -Encoding UTF8
    Assert-Installer ($bridgeText.Contains('schema_version = 1')) `
        'The OpenCode bridge must emit the normalized payload schema.'
    Assert-Installer ($bridgeText.Contains("target_executable = 'OpenCode.exe'")) `
        'The OpenCode bridge must identify the desktop executable target.'
    $controllerText = Get-Content -LiteralPath (
        Join-Path $projectRoot 'scripts\agent_integration_controller.gd'
    ) -Raw -Encoding UTF8
    Assert-Installer (-not $controllerText.Contains(
        'base_path.path_join("OpenCode/opencode.exe")'
    )) 'OpenCode CLI must not be auto-detected as the Desktop target.'
    Assert-Installer (-not $controllerText.Contains(
        'base_path.path_join("Programs/OpenCode/opencode.exe")'
    )) 'OpenCode CLI must not be auto-detected from the generic Programs path.'
    Assert-Installer ($bridgeText.Contains('Test-OpenCodeDesktopPath')) `
        'The OpenCode bridge must validate Desktop executable path hints.'
    Assert-Installer ($bridgeText.Contains('$candidateFileName -ceq ''OpenCode.exe''')) `
        'The OpenCode bridge must recognize the explicit Desktop executable without a saved path.'
    Assert-Installer ($bridgeText.Contains('target_app = ''vscode''')) `
        'The OpenCode bridge must keep VS Code fallback routing.'

    $sourcePluginHash = (Get-FileHash -LiteralPath (Join-Path $projectRoot 'tools\opencode_notify_plugin.js') -Algorithm SHA256).Hash
    Assert-Installer ((Get-Content -LiteralPath $markerPath -Raw).Trim() -eq $sourcePluginHash) `
        'The install record must hold the installed plugin hash.'
    & $installerPath | Out-Null
    Assert-Installer ((Get-FileHash -LiteralPath $pluginPath -Algorithm SHA256).Hash -eq $sourcePluginHash) `
        'Reinstalling the OpenCode plugin must remain idempotent.'
    Assert-Installer (@(Get-ChildItem -LiteralPath (Split-Path -Parent $pluginPath) `
        -Filter 'open-desktop-pet.js.open-desktop-pet-backup-*.js' -File).Count -eq 0) `
        'Reinstalling must recognize the recorded plugin instead of backing it up.'

    Set-Content -LiteralPath $pluginPath -Value "// OpenDesktopPet OpenCode notification plugin`nold" -Encoding UTF8
    Set-Content -LiteralPath $markerPath -Value '1' -Encoding ASCII
    & $installerPath | Out-Null
    Assert-Installer (@(Get-ChildItem -LiteralPath (Split-Path -Parent $pluginPath) `
        -Filter 'open-desktop-pet.js.open-desktop-pet-backup-*.js' -File).Count -eq 0) `
        'A plugin installed by an older build is still recognized as the pet''s own.'
    Assert-Installer ((Get-FileHash -LiteralPath $pluginPath -Algorithm SHA256).Hash -eq $sourcePluginHash) `
        'A plugin installed by an older build is replaced.'

    & $installerPath -Uninstall | Out-Null
    Assert-Installer (-not (Test-Path -LiteralPath $pluginPath)) 'OpenCode plugin was not removed.'
    Assert-Installer (-not (Test-Path -LiteralPath $markerPath)) 'OpenCode marker was not removed.'

    Assert-Installer (-not (Test-Path -LiteralPath (Split-Path -Parent $pluginPath))) `
        'OpenCode uninstall left its emptied folder behind.'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $pluginPath) | Out-Null
    Set-Content -LiteralPath $pluginPath -Value '// existing user plugin' -Encoding UTF8
    & $installerPath | Out-Null
    $backupFiles = @(Get-ChildItem -LiteralPath (Split-Path -Parent $pluginPath) `
        -Filter 'open-desktop-pet.js.open-desktop-pet-backup-*.js' -File)
    Assert-Installer ($backupFiles.Count -eq 1) 'OpenCode installer did not back up the existing plugin.'
    & $installerPath -Uninstall | Out-Null
    Assert-Installer (Test-Path -LiteralPath $pluginPath) 'OpenCode uninstall did not restore the existing plugin.'
    Assert-Installer ((Get-Content -LiteralPath $pluginPath -Raw -Encoding UTF8).Contains(
        '// existing user plugin'
    )) 'OpenCode uninstall restored incorrect plugin content.'
    Assert-Installer (-not (Test-Path -LiteralPath $backupFiles[0].FullName)) `
        'OpenCode uninstall left the restored backup behind.'
    Write-Output 'OPENCODE_INTEGRATION_INSTALLER_TEST_OK'
} finally {
    $env:USERPROFILE = $oldUserProfile
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
