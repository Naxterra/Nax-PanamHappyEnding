#Requires -Version 7
[CmdletBinding()]
param(
    [string] $GameDirectory,
    [switch]$ReplaceExisting
)

# Installs the packed build into the game. It writes only to this mod's own files and folders:
#   archive\pc\mod\zz_PanamHappyEnding_alpha.archive and .archive.xl
#   r6\scripts\PanamHappyEnding\
#   r6\audioware\PanamHappyEnding\
#   bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding\
# Everything it replaces is first copied to _backups\install-<time> in the project folder.
$ErrorActionPreference = 'Stop'
if (-not $GameDirectory) {
    $GameDirectory = & (Join-Path $PSScriptRoot 'game-directory.ps1')
}
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$packageRoot = Join-Path $workspaceRoot "panam-happy-ending\packed"
$backupRoot = Join-Path $workspaceRoot ("_backups\install-" + (Get-Date -Format 'yyyy-MM-dd-HHmmss'))

$files = @(
    @{ Source = 'archive\pc\mod\PanamHappyEnding.archive'; Target = 'archive\pc\mod\zz_PanamHappyEnding_alpha.archive' },
    @{ Source = 'archive\pc\mod\PanamHappyEnding.archive.xl'; Target = 'archive\pc\mod\zz_PanamHappyEnding_alpha.archive.xl' }
)
# Include every packaged CET module, while preserving existing logs and settings.
# Each file uses the same backup, lock preflight, and rollback as the entry point.
$cetFolder = 'bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding'
$cetPackage = Join-Path $packageRoot $cetFolder
if (-not (Test-Path -LiteralPath (Join-Path $cetPackage 'init.lua'))) {
    throw 'Packed CET entry point is missing. Run scripts\build.ps1 first.'
}
foreach ($cetFile in Get-ChildItem -LiteralPath $cetPackage -Recurse -File | Sort-Object FullName) {
    $relative = Join-Path $cetFolder ([IO.Path]::GetRelativePath($cetPackage, $cetFile.FullName))
    $files += @{ Source = $relative; Target = $relative }
}
# Folders that belong to this mod alone. They are replaced as a whole so that no stale file stays behind.
$folders = @('r6\scripts\PanamHappyEnding', 'r6\audioware\PanamHappyEnding')

if (-not (Test-Path -LiteralPath $GameDirectory)) {
    throw "Game directory was not found: $GameDirectory"
}
foreach ($item in $files) {
    if (-not (Test-Path -LiteralPath (Join-Path $packageRoot $item.Source))) {
        throw "Packed file was not found: $($item.Source). Run scripts\build.ps1 first."
    }
}
foreach ($folder in $folders) {
    if (-not (Test-Path -LiteralPath (Join-Path $packageRoot $folder))) {
        throw "Packed folder was not found: $folder. Run scripts\build.ps1 first."
    }
}

$existing = @($files | Where-Object { Test-Path -LiteralPath (Join-Path $GameDirectory $_.Target) } | ForEach-Object { $_.Target })
$existing += @($folders | Where-Object { Test-Path -LiteralPath (Join-Path $GameDirectory $_) })
if ($existing.Count -gt 0 -and -not $ReplaceExisting) {
    throw "Refusing to overwrite an existing deployment without -ReplaceExisting: $($existing -join ', ')"
}

# A running game locks the archive. Nothing is touched until every existing file can be opened for
# writing, so a locked install never leaves new scripts next to an old archive.
if (Get-Process -Name 'Cyberpunk2077' -ErrorAction SilentlyContinue) {
    throw 'Cyberpunk 2077 is running. Close the game before installing.'
}
$lockProbe = @($files | ForEach-Object { Join-Path $GameDirectory $_.Target } | Where-Object { Test-Path -LiteralPath $_ })
foreach ($folder in $folders) {
    $target = Join-Path $GameDirectory $folder
    if (Test-Path -LiteralPath $target) {
        $lockProbe += @(Get-ChildItem -LiteralPath $target -Recurse -File | ForEach-Object { $_.FullName })
    }
}
foreach ($path in $lockProbe) {
    try {
        [System.IO.File]::Open($path, 'Open', 'ReadWrite', 'None').Dispose()
    } catch {
        throw "An installed file is locked, so nothing was changed: $path"
    }
}

foreach ($relative in $existing) {
    $source = Join-Path $GameDirectory $relative
    $backup = Join-Path $backupRoot $relative
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $backup) | Out-Null
    Copy-Item -LiteralPath $source -Destination $backup -Recurse -Force
}

try {
    foreach ($folder in $folders) {
        $target = Join-Path $GameDirectory $folder
        if (Test-Path -LiteralPath $target) {
            Remove-Item -LiteralPath $target -Recurse -Force
        }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath (Join-Path $packageRoot $folder) -Destination $target -Recurse -Force
    }
    foreach ($item in $files) {
        $target = Join-Path $GameDirectory $item.Target
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath (Join-Path $packageRoot $item.Source) -Destination $target -Force
    }
} catch {
    # Put the previous deployment back as a whole, and remove what this install added. Every step
    # runs even if an earlier one fails, and the backup path is always reported.
    $failure = $_
    $rollbackErrors = [System.Collections.Generic.List[string]]::new()
    foreach ($folder in $folders) {
        $target = Join-Path $GameDirectory $folder
        try {
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
        } catch { $rollbackErrors.Add("$folder could not be removed: $_") }
    }
    foreach ($item in $files) {
        $target = Join-Path $GameDirectory $item.Target
        try {
            if (-not ($existing -contains $item.Target) -and (Test-Path -LiteralPath $target)) { Remove-Item -LiteralPath $target -Force }
        } catch { $rollbackErrors.Add("$($item.Target) could not be removed: $_") }
    }
    foreach ($relative in $existing) {
        $target = Join-Path $GameDirectory $relative
        try {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
            if (Test-Path -LiteralPath (Join-Path $backupRoot $relative) -PathType Container) {
                Copy-Item -LiteralPath (Join-Path $backupRoot $relative) -Destination (Split-Path -Parent $target) -Recurse -Force
            } else {
                Copy-Item -LiteralPath (Join-Path $backupRoot $relative) -Destination $target -Force
            }
        } catch { $rollbackErrors.Add("$relative could not be restored: $_") }
    }
    if ($rollbackErrors.Count -gt 0) {
        throw "The install failed and the rollback was incomplete. Restore the files by hand from $backupRoot. Cause: $failure. Rollback problems: $($rollbackErrors -join ' | ')"
    }
    throw "The install failed and the previous deployment was restored from $backupRoot. Cause: $failure"
}

Write-Output "Installed Panam Happy Ending into $GameDirectory."
if ($existing.Count -gt 0) {
    Write-Output "Replaced files were backed up to $backupRoot."
}
