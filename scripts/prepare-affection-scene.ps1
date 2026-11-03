#Requires -Version 7
[CmdletBinding()]
param()

# Builds the affection scene (kiss, hug and greeting) and its quest phase from the vanilla scene
# exports in research\scenes, turns them into game resources with WolvenKit, reads them back and
# checks that nothing changed on the way. Any failing step stops the build.
$ErrorActionPreference = 'Stop'

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$generator = Join-Path $PSScriptRoot 'prepare-affection-scene.py'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'
$buildDirectory = Join-Path $projectDirectory '_build\affection'
$roundTripDirectory = Join-Path $buildDirectory 'roundtrip'
$sceneJson = Join-Path $buildDirectory 'phe_affection.scene.json'
$phaseJson = Join-Path $buildDirectory 'phe_affection.questphase.json'
$sceneDirectory = Join-Path $projectDirectory 'source\archive\panam_happy_ending\scenes'
$phaseDirectory = Join-Path $projectDirectory 'source\archive\panam_happy_ending\quest'
$sceneDestination = Join-Path $sceneDirectory 'phe_affection.scene'
$phaseDestination = Join-Path $phaseDirectory 'phe_affection.questphase'

if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw 'Python is not available on PATH, so the affection scene cannot be generated.'
}

# Remove the previous outputs first, so a failed step can never leave stale resources behind.
foreach ($stale in @($sceneJson, $phaseJson, $sceneDestination, $phaseDestination)) {
    if (Test-Path -LiteralPath $stale) {
        Remove-Item -LiteralPath $stale -Force
    }
}
if (Test-Path -LiteralPath $roundTripDirectory) {
    Remove-Item -LiteralPath $roundTripDirectory -Recurse -Force
}

& python -I $generator build $workspaceRoot
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $sceneJson) -or -not (Test-Path -LiteralPath $phaseJson)) {
    throw 'The affection scene and quest phase JSON could not be generated.'
}

New-Item -ItemType Directory -Force -Path $sceneDirectory, $phaseDirectory, $roundTripDirectory | Out-Null
& $wkit cr2w $sceneJson --deserialize --outpath $sceneDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $sceneDestination)) {
    throw 'WolvenKit could not build the affection scene.'
}
& $wkit cr2w $phaseJson --deserialize --outpath $phaseDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $phaseDestination)) {
    throw 'WolvenKit could not build the affection quest phase.'
}

foreach ($resource in @($sceneDestination, $phaseDestination)) {
    & $wkit cr2w $resource --serialize --outpath $roundTripDirectory --verbosity Minimal
    if ($LASTEXITCODE -ne 0) {
        throw "WolvenKit could not read back $resource."
    }
}

& python -I $generator verify $workspaceRoot
if ($LASTEXITCODE -ne 0) {
    throw 'The affection scene or quest phase changed in the WolvenKit round trip.'
}

Write-Output "Generated affection scene: $sceneDestination"
Write-Output "Generated affection quest phase: $phaseDestination"
