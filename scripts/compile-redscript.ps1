#Requires -Version 7
[CmdletBinding()]
param(
    [string] $GameDirectory,
    [string] $GameVersionOverride,
    [switch] $PrintPluginPathsOnly
)

# Compiles the mod's Redscript together with every script of the installed mod set, the way the
# game does at start-up, but in a copy under panam-happy-ending\_build so that nothing in the game
# folder is touched. Fails when the compiler reports any error, or any warning in this mod's files.
$ErrorActionPreference = 'Stop'
if (-not $GameDirectory) {
    $GameDirectory = & (Join-Path $PSScriptRoot 'game-directory.ps1')
}

function Get-InstalledPluginScripts([string] $Root, [string] $VersionOverride) {
    $pluginsRoot = Join-Path $Root 'red4ext\plugins'
    if (-not (Test-Path -LiteralPath $pluginsRoot -PathType Container)) {
        return @()
    }

    $excludedPrefixes = @()
    $rfGameDir = Join-Path $pluginsRoot 'RedFunctions\scripts\game'
    if (Test-Path -LiteralPath $rfGameDir -PathType Container) {
        $rfVariantDirs = @(Get-ChildItem -LiteralPath $rfGameDir -Directory -ErrorAction SilentlyContinue)
        if ($rfVariantDirs.Count -gt 0) {
            $gameVersion = $VersionOverride
            if ([string]::IsNullOrWhiteSpace($gameVersion)) {
                $exePath = Join-Path $Root 'bin\x64\Cyberpunk2077.exe'
                if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
                    throw "Required path was not found to determine RedFunctions game payload: $exePath"
                }
                $gameVersion = (Get-Item -LiteralPath $exePath).VersionInfo.ProductVersion
            }
            if ([string]::IsNullOrWhiteSpace($gameVersion) -or -not ($gameVersion.Trim() -match '^(\d+)\.(\d+)')) {
                throw "Unable to parse game version '$gameVersion' for RedFunctions script selection."
            }
            $rfActiveTag = "$($Matches[1])_$($Matches[2].PadRight(2, '0'))"
            $rfActiveDir = Join-Path $rfGameDir $rfActiveTag
            if (-not (Test-Path -LiteralPath $rfActiveDir -PathType Container)) {
                throw "Expected RedFunctions script directory for game version '$gameVersion' was not found: $rfActiveDir"
            }
            $sep = [IO.Path]::DirectorySeparatorChar
            foreach ($variantDir in $rfVariantDirs) {
                if ($variantDir.Name -ne $rfActiveTag) {
                    $excludedPrefixes += ([IO.Path]::GetFullPath($variantDir.FullName)).TrimEnd('\', '/') + $sep
                }
            }
        }
    }

    $candidates = @(Get-ChildItem -LiteralPath $pluginsRoot -Recurse -File -Filter '*.reds' -ErrorAction SilentlyContinue | Sort-Object FullName)
    $selected = @()
    foreach ($candidate in $candidates) {
        $fullPath = [IO.Path]::GetFullPath($candidate.FullName)
        $isExcluded = $false
        foreach ($prefix in $excludedPrefixes) {
            if ($fullPath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                $isExcluded = $true
                break
            }
        }
        if (-not $isExcluded) {
            $selected += $candidate.FullName
        }
    }
    return $selected
}

$pluginScripts = @(Get-InstalledPluginScripts -Root $GameDirectory -VersionOverride $GameVersionOverride)
if ($PrintPluginPathsOnly) {
    foreach ($pluginScript in $pluginScripts) {
        Write-Output $pluginScript
    }
    return
}

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$sourceScripts = Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding'
$compileRoot = Join-Path $projectDirectory '_build\redscript-full'
$r6Copy = Join-Path $compileRoot 'r6'
$scriptsCopy = Join-Path $r6Copy 'scripts'
$cacheCopy = Join-Path $r6Copy 'cache'
$pathsFile = Join-Path $compileRoot 'plugin-scripts.txt'
$compiler = Join-Path $GameDirectory 'engine\tools\scc.exe'
$vanillaCache = Join-Path $GameDirectory 'r6\cache\final.redscripts'

foreach ($path in @($compiler, $vanillaCache, (Join-Path $GameDirectory 'r6\scripts'), $sourceScripts)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Required path was not found: $path"
    }
}

$resolvedProject = [IO.Path]::GetFullPath($projectDirectory)
if (-not ([IO.Path]::GetFullPath($compileRoot)).StartsWith($resolvedProject, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'The compile folder escaped the project folder.'
}
if (Test-Path -LiteralPath $compileRoot) {
    Remove-Item -LiteralPath $compileRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $scriptsCopy, $cacheCopy | Out-Null

# Installed scripts, without any deployed copy of this mod, plus the current sources.
Get-ChildItem -LiteralPath (Join-Path $GameDirectory 'r6\scripts') -Force | Where-Object { $_.Name -ne 'PanamHappyEnding' } | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination $scriptsCopy -Recurse -Force
}
Copy-Item -LiteralPath $sourceScripts -Destination $scriptsCopy -Recurse -Force
Copy-Item -LiteralPath $vanillaCache -Destination (Join-Path $cacheCopy 'final.redscripts') -Force

# Scripts that RED4ext plugins ship next to their DLLs are compiled by the game as well.
Set-Content -LiteralPath $pathsFile -Value $pluginScripts -Encoding utf8NoBOM

$output = Join-Path $cacheCopy 'final.redscripts.modded'
$compilerOutput = & $compiler -compile $scriptsCopy -compilePathsFile $pathsFile $output 2>&1 | Out-String
$exitCode = $LASTEXITCODE
$logFile = Join-Path $r6Copy 'logs\redscript_rCURRENT.log'
$log = if (Test-Path -LiteralPath $logFile) { Get-Content -LiteralPath $logFile -Raw } else { $compilerOutput }

$errors = @($log -split "`r?`n" | Where-Object { $_ -match '^\[ERROR' })
$ownWarnings = @($log -split "`r?`n" | Where-Object { $_ -match '^\[WARN' -and $_ -match 'PanamHappyEnding' })
if ($exitCode -ne 0 -or $errors.Count -gt 0 -or -not (Test-Path -LiteralPath $output)) {
    Write-Output $log
    throw "Redscript compilation against the installed mod set failed (exit code $exitCode, $($errors.Count) error lines)."
}
if ($ownWarnings.Count -gt 0) {
    Write-Output ($ownWarnings -join "`n")
    throw "Redscript compiled, but reported warnings in this mod's files."
}

$ownFiles = @(Get-ChildItem -LiteralPath $sourceScripts -File -Filter '*.reds').Count
Write-Output "Redscript compile passed against the installed mod set: $ownFiles project files, $($pluginScripts.Count) plugin script files, no errors, no warnings in this mod. Log: $logFile"
