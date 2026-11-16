#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project=Join-Path $root 'panam-happy-ending'
$output=Join-Path $project '_build/mitch-call'
$scene='ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch.scene'
& python -B -I (Join-Path $PSScriptRoot 'prepare-mitch-call.py')
if ($LASTEXITCODE -ne 0) { throw 'Mitch call generation failed' }
$destination=Join-Path (Join-Path $project 'source/archive') $scene
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination),(Join-Path $output 'roundtrip') | Out-Null
& (Join-Path $PSScriptRoot 'wkit.ps1') cr2w (Join-Path $output 'q307_ending_03_mitch.scene.json') --deserialize --outpath (Split-Path -Parent $destination) --verbosity Minimal
if ($LASTEXITCODE -ne 0) { throw 'Mitch call could not be compiled' }
& (Join-Path $PSScriptRoot 'wkit.ps1') cr2w $destination --serialize --outpath (Join-Path $output 'roundtrip') --verbosity Minimal
if ($LASTEXITCODE -ne 0) { throw 'Mitch call could not be read back' }
$face=Join-Path $project 'source/archive/base/localization/en-us/lipsync/ep1/quest/main_quests/q307/scenes/final_boards/q307_ending_03_mitch/mitch.anims'
& (Join-Path $PSScriptRoot 'wkit.ps1') cr2w $face --serialize --outpath (Join-Path $output 'roundtrip') --verbosity Minimal
if ($LASTEXITCODE -ne 0) { throw 'Mitch facial bank could not be read back' }
& python -B -I (Join-Path $PSScriptRoot 'tests/test_mitch_call.py')
if ($LASTEXITCODE -ne 0) { throw 'Mitch call validation failed' }
