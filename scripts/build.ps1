#Requires -Version 7
[CmdletBinding()]
param()

# Any failing step stops the build, so a later step can never run on stale output.
$ErrorActionPreference = 'Stop'

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$projectDirectory = Join-Path $workspaceRoot "panam-happy-ending"
$sourceArchive = Join-Path $projectDirectory "source\archive"
$sourceResources = Join-Path $projectDirectory "source\resources"
$packedDirectory = Join-Path $projectDirectory "packed"
$archiveOutput = Join-Path $packedDirectory "archive\pc\mod"
$wkit = Join-Path $PSScriptRoot "wkit.ps1"
$generateQuestAssets = Join-Path $PSScriptRoot "generate-quest-assets.ps1"
$prepareTowerReunionScene = Join-Path $PSScriptRoot "prepare-tower-reunion-scene.ps1"
$prepareAffectionScene = Join-Path $PSScriptRoot "prepare-affection-scene.ps1"
$validateBuild = Join-Path $PSScriptRoot "validate-build.ps1"
$buildLipmap = Join-Path $PSScriptRoot "build-lipmap.ps1"

if (-not $packedDirectory.StartsWith($projectDirectory, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to clean a packed path outside the project: $packedDirectory"
}

if (Test-Path -LiteralPath $packedDirectory) {
    Remove-Item -LiteralPath $packedDirectory -Recurse -Force
}

New-Item -ItemType Directory -Force -Path $sourceArchive, $sourceResources, $archiveOutput | Out-Null

& $prepareTowerReunionScene
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

& (Join-Path $PSScriptRoot 'prepare-handholding.ps1')
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

& (Join-Path $PSScriptRoot 'prepare-kiss-camera.ps1')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $prepareAffectionScene
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

& $generateQuestAssets
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

& $buildLipmap
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

& (Join-Path $PSScriptRoot 'prepare-partner-presentation.ps1')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& (Join-Path $PSScriptRoot 'prepare-mitch-call.ps1')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

& $validateBuild
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

$archiveFiles = @(Get-ChildItem -LiteralPath $sourceArchive -Recurse -File -ErrorAction Stop)
if ($archiveFiles.Count -gt 0) {
    & $wkit pack $sourceArchive --outpath $archiveOutput --verbosity Detailed
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }

    $generatedArchive = Join-Path $archiveOutput "archive.archive"
    $namedArchive = Join-Path $archiveOutput "PanamHappyEnding.archive"
    Move-Item -LiteralPath $generatedArchive -Destination $namedArchive -Force

    # WolvenKit packs with its bundled Kraken compressor when the game's Oodle library is not next to
    # it. Extract the archive again and compare every file with its source, so a bad pack stops here.
    $roundTrip = Join-Path $projectDirectory "_build\archive-roundtrip"
    if (Test-Path -LiteralPath $roundTrip) {
        Remove-Item -LiteralPath $roundTrip -Recurse -Force
    }
    & $wkit unbundle $namedArchive --outpath $roundTrip --verbosity Minimal
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    foreach ($file in $archiveFiles) {
        $relativePath = [IO.Path]::GetRelativePath($sourceArchive, $file.FullName)
        $extracted = Join-Path $roundTrip $relativePath
        if (-not (Test-Path -LiteralPath $extracted) -or (Get-FileHash -LiteralPath $file.FullName).Hash -ne (Get-FileHash -LiteralPath $extracted).Hash) {
            throw "Packed archive check failed: $relativePath does not come back identical from the archive."
        }
    }
    Write-Output "Packed archive check passed: all $($archiveFiles.Count) files extract byte-identical."
}

$resourceFiles = @(Get-ChildItem -LiteralPath $sourceResources -Recurse -File -ErrorAction Stop)
foreach ($file in $resourceFiles) {
    if ($file.Extension -eq ".xl") {
        Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $archiveOutput $file.Name) -Force
        continue
    }

    $relativePath = [IO.Path]::GetRelativePath($sourceResources, $file.FullName)
    $destination = Join-Path $packedDirectory $relativePath
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $destination -Force
}

Write-Output "Build complete: $packedDirectory"
