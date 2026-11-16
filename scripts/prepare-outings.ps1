#Requires -Version 7
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$cache=Join-Path $root 'research/outings'
$output=Join-Path $root 'panam-happy-ending/_build/outings'
$source=Join-Path $cache 'cct_dtn_guns_01_target.ent.json'
$native='base/open_world/vendors/city_center/downtown/cct_dtn_guns_01/entities/cct_dtn_guns_01_target.ent'
$wkit=Join-Path $PSScriptRoot 'wkit.ps1'
New-Item -ItemType Directory -Force -Path $cache,$output | Out-Null
if(!(Test-Path -LiteralPath $source)) {
  $game=& (Join-Path $PSScriptRoot 'game-directory.ps1')
  & $wkit unbundle (Join-Path $game 'archive/pc/content') --outpath $cache --regex 'base[\\/]open_world[\\/]vendors[\\/]city_center[\\/]downtown[\\/]cct_dtn_guns_01[\\/]entities[\\/]cct_dtn_guns_01_target\.ent$' --verbosity Minimal
  if($LASTEXITCODE){throw 'Native practice target extraction failed'}
  & $wkit cr2w (Join-Path $cache $native) --serialize --outpath $cache --verbosity Minimal
  if($LASTEXITCODE){throw 'Native practice target export failed'}
}
& python -B -I (Join-Path $PSScriptRoot 'prepare-outings.py') $root
if($LASTEXITCODE){throw 'Practice target authoring failed'}
$destination=Join-Path $root 'panam-happy-ending/source/archive/panam_happy_ending/entities'
New-Item -ItemType Directory -Force -Path $destination | Out-Null
& $wkit cr2w (Join-Path $output 'practice_target.ent.json') --deserialize --outpath $destination --verbosity Minimal
if($LASTEXITCODE){throw 'Practice target compilation failed'}
$roundtrip=Join-Path $output 'roundtrip'
New-Item -ItemType Directory -Force -Path $roundtrip | Out-Null
& $wkit cr2w (Join-Path $destination 'practice_target.ent') --serialize --outpath $roundtrip --verbosity Minimal
if($LASTEXITCODE){throw 'Practice target round trip failed'}
