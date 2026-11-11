#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = Join-Path $root 'panam-happy-ending'
$output = Join-Path $project '_build/partner-presentation'
& python -I (Join-Path $PSScriptRoot 'prepare-partner-presentation.py')
if ($LASTEXITCODE -ne 0) { throw 'Partner presentation generation failed.' }
$roundtrip = Join-Path $output 'roundtrip'
New-Item -ItemType Directory -Force -Path $roundtrip | Out-Null
$facial = Join-Path $project 'source/archive/panam_happy_ending/localization/en-us/partner/panam.anims'
& (Join-Path $PSScriptRoot 'wkit.ps1') cr2w $facial --serialize --outpath $roundtrip --verbosity Minimal
if ($LASTEXITCODE -ne 0) { throw 'Could not verify the Panam facial animation bank.' }
foreach ($json in Get-ChildItem -LiteralPath $output -File -Filter '*.json') {
    $doc = Get-Content -LiteralPath $json.FullName -Raw | ConvertFrom-Json -Depth 100
    $relative = $doc.Header.ArchiveFileName
    if (-not $relative.StartsWith('panam_happy_ending\')) { throw 'Presentation resource escaped its depot.' }
    $destination = Join-Path (Join-Path $project 'source/archive') $relative
    $parent = Split-Path -Parent $destination
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    & (Join-Path $PSScriptRoot 'wkit.ps1') cr2w $json.FullName --deserialize --outpath $parent --verbosity Minimal
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $destination)) { throw "Failed to build $relative" }
    & (Join-Path $PSScriptRoot 'wkit.ps1') cr2w $destination --serialize --outpath $roundtrip --verbosity Minimal
    if ($LASTEXITCODE -ne 0) { throw "Failed to read back $relative" }
}
& python -I (Join-Path $PSScriptRoot 'tests/test_partner_presentation.py')
if ($LASTEXITCODE -ne 0) { throw 'Partner presentation validation failed.' }
