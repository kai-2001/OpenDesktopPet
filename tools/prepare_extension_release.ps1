param(
    [Parameter(Mandatory = $true)]
    [string]$GodotExe,
    [string]$ExtensionId = 'network_login',
    [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $projectRoot 'build\extensions'
}
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)

$manifestPath = Join-Path $projectRoot "extensions\$ExtensionId\extension.json"
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "Extension manifest not found: $manifestPath"
}
$manifest = [IO.File]::ReadAllText($manifestPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
if ($manifest.id -ne $ExtensionId) {
    throw "extension.json id '$($manifest.id)' does not match '$ExtensionId'."
}
if ($manifest.version -notmatch '^\d{1,4}\.\d{1,4}\.\d{1,4}$') {
    throw "extension.json version '$($manifest.version)' is not X.Y.Z."
}

$staging = Join-Path $OutputDirectory "$ExtensionId-staging"
if (Test-Path -LiteralPath $staging) {
    Remove-Item -LiteralPath $staging -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $staging | Out-Null
$packPath = Join-Path $staging 'extension.pck'

$previousErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$exportOutput = & $GodotExe --headless --path $projectRoot --export-pack "Extension $ExtensionId" $packPath 2>&1
$exportExitCode = $LASTEXITCODE
$ErrorActionPreference = $previousErrorActionPreference
if ($exportExitCode -ne 0 -or -not (Test-Path -LiteralPath $packPath -PathType Leaf) -or ($exportOutput -match 'ERROR')) {
    $exportOutput | Write-Output
    throw "Exporting the $ExtensionId pack failed."
}
& (Join-Path $PSScriptRoot 'check_release_privacy.ps1') -Path $packPath
Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $staging 'extension.json')

$zipPath = Join-Path $OutputDirectory "OpenDesktopPet-extension-$ExtensionId-v$($manifest.version).zip"
if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($fileName in @('extension.json', 'extension.pck')) {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $staging $fileName), $fileName) | Out-Null
    }
} finally {
    $zip.Dispose()
}
Remove-Item -LiteralPath $staging -Recurse -Force

Write-Output "Extension prepared: $zipPath"
Write-Output "SHA-256: $((Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash)"
