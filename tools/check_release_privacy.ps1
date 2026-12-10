param(
    [Parameter(Mandatory = $true)]
    [string]$Path
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$privateFolders = Get-Content -LiteralPath (Join-Path $projectRoot '.gitignore') -Encoding utf8 |
    ForEach-Object { $_.Trim() } |
    Where-Object { $_ -match '^[^#!].*/$' -and $_ -ne '.godot/' }

$content = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes([IO.Path]::GetFullPath($Path)))
$leaked = @($privateFolders | Where-Object { $content.Contains('res://' + $_) })
if ($leaked.Count -gt 0) {
    throw (
        "$Path lists files from Git-ignored folders: $($leaked -join ', '). " +
        'Godot exports the path of every file it scans. Put an empty .gdignore in each folder, ' +
        'run godot --headless --path . --import, and export again.'
    )
}
Write-Output "Release privacy check passed: $Path"
