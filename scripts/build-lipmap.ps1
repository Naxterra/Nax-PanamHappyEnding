#Requires -Version 7
[CmdletBinding()]
param(
    [string] $GameDirectory
)

# Builds the lip-sync map entries for the mod's scenes (Tower reunion and commitment).
#
# The game finds a scene's mouth animations through a lip-sync map keyed by the FNV-1a 64 hash
# of the scene's depot path. The reunion scene is a copy of the vanilla new-camp scene at a new
# path, so the vanilla entry does not match it and Panam spoke without moving her lips (seen in
# game on 31 October 2026). This script copies each vanilla entry, keys it to the mod's scene path
# and writes one lipmap that ArchiveXL merges into the English lip-sync map.
$ErrorActionPreference = 'Stop'
if (-not $GameDirectory) {
    $GameDirectory = & (Join-Path $PSScriptRoot 'game-directory.ps1')
}
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$workDirectory = Join-Path $workspaceRoot '_work\lipsync'
$vanillaLipmap = Join-Path $workDirectory 'base\localization\en-us.lipmap'
$vanillaJson = "$vanillaLipmap.json"
$buildDirectory = Join-Path $projectDirectory '_build\lipmap'
$buildJson = Join-Path $buildDirectory 'panam_happy_ending.lipmap.json'
$destinationDirectory = Join-Path $projectDirectory 'source\archive\panam_happy_ending\localization\en-us'
$destination = Join-Path $destinationDirectory 'panam_happy_ending.lipmap'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'

# Each mod scene is a copy of a vanilla scene and borrows that scene's lip-sync entry.
$scenePairs = @(
    @{ Vanilla = 'base\quest\side_quests\sq027\scenes\sq027_09_new_camp_wakeup.scene'; Mod = 'panam_happy_ending\scenes\tower_reunion.scene'; PanamSet = 'sq027_09_new_camp_wakeup\\panam\.anims' },
    @{ Vanilla = 'base\quest\main_quests\part1\q114\scenes\q114_05_quiet_place.scene'; Mod = 'panam_happy_ending\scenes\commitment.scene'; PanamSet = 'q114_05_quiet_place\\panam\.anims' }
)

function Get-PathHash([string] $path) {
    [System.Numerics.BigInteger] $hash = [System.Numerics.BigInteger]::Parse('14695981039346656037')
    $prime = [System.Numerics.BigInteger]::Parse('1099511628211')
    $mask = [System.Numerics.BigInteger]::Parse('18446744073709551615')
    foreach ($byte in [System.Text.Encoding]::UTF8.GetBytes($path)) {
        $hash = (($hash -bxor $byte) * $prime) -band $mask
    }
    return $hash.ToString()
}

if (-not (Test-Path -LiteralPath $vanillaJson)) {
    New-Item -ItemType Directory -Force -Path $workDirectory | Out-Null
    $voiceArchive = Join-Path $GameDirectory 'archive\pc\content\lang_en_voice.archive'
    & $wkit unbundle $voiceArchive --outpath $workDirectory --regex '\.lipmap$' --verbosity Minimal
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $vanillaLipmap)) {
        throw "Could not extract the vanilla English lip-sync map from $voiceArchive."
    }
    & $wkit convert serialize $vanillaLipmap --verbosity Minimal
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $vanillaJson)) {
        throw 'Could not serialize the vanilla English lip-sync map.'
    }
}

$lipmap = Get-Content -LiteralPath $vanillaJson -Raw | ConvertFrom-Json -Depth 100
$root = $lipmap.Data.RootChunk
$allPaths = @($root.scenePaths)
$entries = @()
$keys = @()
$previews = @()
foreach ($pair in $scenePairs) {
    $vanillaKey = Get-PathHash $pair.Vanilla
    $index = [array]::IndexOf($allPaths, $vanillaKey)
    if ($index -lt 0) {
        throw "The vanilla lip-sync map has no entry for $($pair.Vanilla) (key $vanillaKey)."
    }
    $entry = $root.sceneEntries[$index]
    if (-not (($entry.animSets.DepotPath.'$value' -join "`n") -match $pair.PanamSet)) {
        throw "The vanilla lip-sync entry for $($pair.Vanilla) has no Panam animation set."
    }
    $entries += $entry
    $keys += (Get-PathHash $pair.Mod)
    $previews += $root.scenePreviewPaths[$index]
}

$root.sceneEntries = $entries
$root.scenePaths = $keys
$root.scenePreviewPaths = $previews
$lipmap.Header.ArchiveFileName = 'panam_happy_ending\localization\en-us\panam_happy_ending.lipmap'

New-Item -ItemType Directory -Force -Path $buildDirectory, $destinationDirectory | Out-Null
$lipmap | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $buildJson -Encoding utf8
& $wkit cr2w $buildJson --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $destination)) {
    throw 'WolvenKit could not build the lip-sync map.'
}
Write-Output "Lip-sync map written: $destination ($($keys.Count) scenes: $($scenePairs.Mod -join ', '))."
