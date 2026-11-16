#Requires -Version 7
[CmdletBinding()]
param(
    [string] $GameDirectory,
    [switch] $PreparedSave
)

# Removes exactly the files and folders that install-alpha.ps1 writes. Everything removed is first
# copied to _backups\uninstall-<time> in the project folder. The Mod Settings values that Mod
# Settings stores for this mod are left in place; they are inert once the mod is gone.
$ErrorActionPreference = 'Stop'
if (-not $GameDirectory) {
    $GameDirectory = & (Join-Path $PSScriptRoot 'game-directory.ps1')
}
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$gameRoot = [IO.Path]::GetFullPath($GameDirectory).TrimEnd([IO.Path]::DirectorySeparatorChar)
$backupRoot = Join-Path $workspaceRoot ("_backups\uninstall-" + (Get-Date -Format 'yyyy-MM-dd-HHmmss'))
$paths = @(
    'archive\pc\mod\zz_PanamHappyEnding_alpha.archive',
    'archive\pc\mod\zz_PanamHappyEnding_alpha.archive.xl',
    'r6\scripts\PanamHappyEnding',
    'r6\audioware\PanamHappyEnding',
    'bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding'
)

if (Get-Process -Name Cyberpunk2077 -ErrorAction SilentlyContinue) {
    throw 'Close Cyberpunk before uninstalling its loaded mod files.'
}
if (-not $PreparedSave -and ($paths | Where-Object { Test-Path -LiteralPath (Join-Path $gameRoot $_) })) {
    throw 'Before removal, load each save you intend to keep using and run GetMod("PanamHappyEnding").PrepareUninstall() in CET until it confirms readiness. Save afterwards and close the game. Then run this script with -PreparedSave to confirm that step. Older unprepared saves can retain the persistent companion; removing files cannot clean those saves.'
}

$removed = 0
foreach ($relative in $paths) {
    $target = [IO.Path]::GetFullPath((Join-Path $gameRoot $relative))
    if (-not $target.StartsWith($gameRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing an uninstall target outside the game directory: $target"
    }
    if (-not (Test-Path -LiteralPath $target)) {
        continue
    }
    $backup = Join-Path $backupRoot $relative
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $backup) | Out-Null
    Copy-Item -LiteralPath $target -Destination $backup -Recurse -Force
    Remove-Item -LiteralPath $target -Recurse -Force
    $removed += 1
}

if ($removed -eq 0) {
    Write-Output 'Panam Happy Ending was not installed. Nothing was removed.'
} else {
    Write-Output "Removed $removed Panam Happy Ending paths. A copy is in $backupRoot."
}
