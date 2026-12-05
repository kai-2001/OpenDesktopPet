param(
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'

$integrationHome = Join-Path $env:USERPROFILE '.open-desktop-pet'
$pluginsHome = Join-Path $env:USERPROFILE '.config\opencode\plugins'
$pluginPath = Join-Path $pluginsHome 'open-desktop-pet.js'
$installedBridgePath = Join-Path $integrationHome 'opencode_notify.ps1'
$installedRuntimeHelper = Join-Path $integrationHome 'open_desktop_pet_runtime.ps1'
$sourcePluginPath = Join-Path $PSScriptRoot 'opencode_notify_plugin.js'
$sourceBridgePath = Join-Path $PSScriptRoot 'opencode_notify.ps1'
$sourceRuntimeHelper = Join-Path $PSScriptRoot 'open_desktop_pet_runtime.ps1'
$installMarker = Join-Path $integrationHome 'open_desktop_pet_opencode_installed.txt'
$legacyMarkerText = 'OpenDesktopPet OpenCode notification plugin'
$backupSearchPattern = 'open-desktop-pet.js.open-desktop-pet-backup-*.js'

function Get-OpenDesktopPetPluginBackups {
    if (-not (Test-Path -LiteralPath $pluginsHome -PathType Container)) {
        return @()
    }
    return @(Get-ChildItem -LiteralPath $pluginsHome -Filter $backupSearchPattern -File |
        Sort-Object LastWriteTimeUtc -Descending)
}

function Test-DesktopPetPlugin {
    if (-not (Test-Path -LiteralPath $pluginPath -PathType Leaf)) {
        return $false
    }
    if (Test-Path -LiteralPath $installMarker -PathType Leaf) {
        $recordedHash = (Get-Content -LiteralPath $installMarker -Raw).Trim()
        if ($recordedHash -eq (Get-FileHash -LiteralPath $pluginPath -Algorithm SHA256).Hash) {
            return $true
        }
    }
    return (Get-Content -LiteralPath $pluginPath -Raw -Encoding UTF8).Contains($legacyMarkerText)
}

if ($Uninstall) {
    $removedDesktopPetPlugin = $false
    if (Test-DesktopPetPlugin) {
        Remove-Item -LiteralPath $pluginPath -Force
        $removedDesktopPetPlugin = $true
    }
    if ($removedDesktopPetPlugin) {
        $backups = @(Get-OpenDesktopPetPluginBackups)
        if ($backups.Count -gt 0) {
            Move-Item -LiteralPath $backups[0].FullName -Destination $pluginPath -Force
            Write-Output "Restored the previous OpenCode plugin: $pluginPath"
        }
    }
    if (Test-Path -LiteralPath $installedBridgePath) {
        Remove-Item -LiteralPath $installedBridgePath -Force
    }
    if (Test-Path -LiteralPath $installMarker) {
        Remove-Item -LiteralPath $installMarker -Force
    }
    if ((Test-Path -LiteralPath $pluginsHome -PathType Container) -and
        @(Get-ChildItem -LiteralPath $pluginsHome -Force).Count -eq 0) {
        Remove-Item -LiteralPath $pluginsHome -Force
    }
    Write-Output "Removed OpenCode notification plugin: $pluginPath"
    exit 0
}

if (-not (Test-Path -LiteralPath $sourcePluginPath -PathType Leaf)) {
    throw "OpenCode plugin source not found: $sourcePluginPath"
}
if (-not (Test-Path -LiteralPath $sourceBridgePath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $sourceRuntimeHelper -PathType Leaf)) {
    throw "OpenCode bridge source not found: $sourceBridgePath"
}

New-Item -ItemType Directory -Force -Path $integrationHome | Out-Null
New-Item -ItemType Directory -Force -Path $pluginsHome | Out-Null

if ((Test-Path -LiteralPath $pluginPath) -and -not (Test-DesktopPetPlugin)) {
    $backupPath = "$pluginPath.open-desktop-pet-backup-$(Get-Date -Format 'yyyyMMddHHmmss').js"
    Move-Item -LiteralPath $pluginPath -Destination $backupPath -Force
    Write-Warning "Existing OpenCode plugin was backed up to $backupPath"
}

Copy-Item -LiteralPath $sourcePluginPath -Destination $pluginPath -Force
Copy-Item -LiteralPath $sourceBridgePath -Destination $installedBridgePath -Force
Copy-Item -LiteralPath $sourceRuntimeHelper -Destination $installedRuntimeHelper -Force
Set-Content -LiteralPath $installMarker -Value (Get-FileHash -LiteralPath $pluginPath -Algorithm SHA256).Hash -Encoding ASCII

Write-Output "OpenCode notification plugin installed: $pluginPath"
Write-Output "Notification bridge: $installedBridgePath"
Write-Output 'Restart OpenCode to load the plugin.'
