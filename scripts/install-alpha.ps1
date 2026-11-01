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
#   bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding\init.lua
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
    @{ Source = 'archive\pc\mod\PanamHappyEnding.archive.xl'; Target = 'archive\pc\mod\zz_PanamHappyEnding_alpha.archive.xl' },
    @{ Source = 'bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding\init.lua'; Target = 'bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding\init.lua' }
)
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
foreach ($item in $files) {
    $target = Join-Path $GameDirectory $item.Target
    if (Test-Path -LiteralPath $target) {
        try {
            [System.IO.File]::Open($target, 'Open', 'ReadWrite', 'None').Dispose()
        } catch {
            throw "The installed file is locked, so nothing was changed: $($item.Target)"
        }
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
    # Put the previous deployment back as a whole, and remove what this install added.
    $failure = $_
    foreach ($folder in $folders) {
        $target = Join-Path $GameDirectory $folder
        if (Test-Path -LiteralPath $target) {
            Remove-Item -LiteralPath $target -Recurse -Force
        }
    }
    foreach ($item in $files) {
        $target = Join-Path $GameDirectory $item.Target
        if (-not ($existing -contains $item.Target) -and (Test-Path -LiteralPath $target)) {
            Remove-Item -LiteralPath $target -Force
        }
    }
    foreach ($relative in $existing) {
        $target = Join-Path $GameDirectory $relative
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath (Join-Path $backupRoot $relative) -Destination $target -Recurse -Force
    }
    throw "The install failed and the previous deployment was restored from $backupRoot. Cause: $failure"
}

Write-Output "Installed Panam Happy Ending into $GameDirectory."
if ($existing.Count -gt 0) {
    Write-Output "Replaced files were backed up to $backupRoot."
}
