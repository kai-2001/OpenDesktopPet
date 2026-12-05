$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$installerPath = Join-Path $projectRoot 'tools\install_pi_integration.ps1'
$testRoot = Join-Path $env:TEMP (
    'OpenDesktopPet-Pi-Installer-Test-' + [guid]::NewGuid().ToString('N')
)
$oldUserProfile = $env:USERPROFILE
$oldPiAgentDir = $env:PI_CODING_AGENT_DIR

function Assert-Installer([bool]$condition, [string]$message) {
    if (-not $condition) {
        throw $message
    }
}

try {
    New-Item -ItemType Directory -Force -Path $testRoot | Out-Null
    $env:USERPROFILE = $testRoot
    $env:PI_CODING_AGENT_DIR = Join-Path $testRoot '.custom-pi\agent'

    & $installerPath | Out-Null
    $extensionPath = Join-Path $env:PI_CODING_AGENT_DIR 'extensions\open-desktop-pet.ts'
    $markerPath = Join-Path $testRoot '.open-desktop-pet\open_desktop_pet_pi_installed.txt'
    Assert-Installer (Test-Path -LiteralPath $extensionPath) `
        'Pi notification extension was not installed.'
    Assert-Installer (Test-Path -LiteralPath $markerPath) `
        'Pi install marker was not written.'
    $extensionText = Get-Content -LiteralPath $extensionPath -Raw -Encoding UTF8
    Assert-Installer ($extensionText.Contains('agent_settled')) `
        'Pi extension does not use agent_settled.'
    Assert-Installer ($extensionText.Contains('agent-error')) `
        'Pi extension does not translate settled errors.'
    Assert-Installer ($extensionText.Contains('model_provider')) `
        'Pi extension does not include model metadata.'
    Assert-Installer (-not $extensionText.Contains('openai-codex')) `
        'Pi extension still filters out non-Codex models.'
    Assert-Installer ($extensionText.Contains('pi_codex_terminal')) `
        'Pi extension does not use the normalized runtime target.'
    Assert-Installer ($extensionText.Contains('127.0.0.1')) `
        'Pi extension does not send to the local notification receiver.'
    Assert-Installer (-not $extensionText.Contains('last_assistant_message')) `
        'Pi extension must not forward assistant content.'

    $sourceExtensionHash = (Get-FileHash -LiteralPath (Join-Path $projectRoot 'tools\pi_agent_notify.ts') -Algorithm SHA256).Hash
    Assert-Installer ((Get-Content -LiteralPath $markerPath -Raw).Trim() -eq $sourceExtensionHash) `
        'The install record must hold the installed extension hash.'
    & $installerPath | Out-Null
    Assert-Installer ((Get-FileHash -LiteralPath $extensionPath -Algorithm SHA256).Hash -eq $sourceExtensionHash) `
        'Reinstalling the Pi extension must remain idempotent.'
    Assert-Installer (@(Get-ChildItem -LiteralPath (Split-Path -Parent $extensionPath) `
        -Filter 'open-desktop-pet.ts.open-desktop-pet-backup-*.ts' -File).Count -eq 0) `
        'Reinstalling must recognize the recorded extension instead of backing it up.'

    foreach ($legacyHeader in @('/* OpenDesktopPet Pi notification extension', '/* OpenDesktopPet Pi Codex notification extension')) {
        Set-Content -LiteralPath $extensionPath -Value "$legacyHeader */`nold" -Encoding UTF8
        Set-Content -LiteralPath $markerPath -Value 'OpenDesktopPet Pi notification extension' -Encoding ASCII
        & $installerPath | Out-Null
        Assert-Installer (@(Get-ChildItem -LiteralPath (Split-Path -Parent $extensionPath) `
            -Filter 'open-desktop-pet.ts.open-desktop-pet-backup-*.ts' -File).Count -eq 0) `
            "An extension installed by an older build ($legacyHeader) is still recognized."
        Assert-Installer ((Get-FileHash -LiteralPath $extensionPath -Algorithm SHA256).Hash -eq $sourceExtensionHash) `
            "An extension installed by an older build ($legacyHeader) is replaced."
    }

    & $installerPath -Uninstall | Out-Null
    Assert-Installer (-not (Test-Path -LiteralPath $extensionPath)) `
        'Pi notification extension was not removed.'
    Assert-Installer (-not (Test-Path -LiteralPath $markerPath)) `
        'Pi install marker was not removed.'

    Assert-Installer (-not (Test-Path -LiteralPath (Split-Path -Parent $extensionPath))) `
        'Pi uninstall left its emptied folder behind.'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $extensionPath) | Out-Null
    Set-Content -LiteralPath $extensionPath -Value '// existing user Pi extension' -Encoding UTF8
    & $installerPath | Out-Null
    $backupFiles = @(Get-ChildItem -LiteralPath (Split-Path -Parent $extensionPath) `
        -Filter 'open-desktop-pet.ts.open-desktop-pet-backup-*.ts' -File)
    Assert-Installer ($backupFiles.Count -eq 1) `
        'Pi installer did not back up the existing extension.'
    & $installerPath -Uninstall | Out-Null
    Assert-Installer (Test-Path -LiteralPath $extensionPath) `
        'Pi uninstall did not restore the existing extension.'
    Assert-Installer ((Get-Content -LiteralPath $extensionPath -Raw -Encoding UTF8).Contains(
        '// existing user Pi extension'
    )) 'Pi uninstall restored incorrect extension content.'
    Assert-Installer (-not (Test-Path -LiteralPath $backupFiles[0].FullName)) `
        'Pi uninstall left the restored backup behind.'

    Write-Output 'PI_INTEGRATION_INSTALLER_TEST_OK'
} finally {
    $env:USERPROFILE = $oldUserProfile
    $env:PI_CODING_AGENT_DIR = $oldPiAgentDir
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
