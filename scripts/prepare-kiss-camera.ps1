#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$workspace=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$game=& (Join-Path $PSScriptRoot 'game-directory.ps1')
$wkit=Join-Path $PSScriptRoot 'wkit.ps1'
$inputs=Join-Path $workspace 'research\kiss-camera'
$build=Join-Path $workspace 'panam-happy-ending\_build\kiss-camera'
$items=@(
    @{Name='player';File='synced__sq027_09_new_camp_wakeup__player_male.anims';Extension='anims'},
    @{Name='panam';File='synced__sq027_09_new_camp_wakeup__female_average.anims';Extension='anims'},
    @{Name='head';File='h0_001_wa_c__panam_skeleton.rig';Extension='rig'}
)
New-Item -ItemType Directory -Force -Path $inputs,$build | Out-Null
foreach($item in $items){
    $native=Join-Path $inputs ($item.Name+'.'+$item.Extension)
    if(-not(Test-Path -LiteralPath $native)){
        $extracted=Join-Path $inputs 'extracted'
        $pattern='(^|[\\/])'+[regex]::Escape($item.File)+'$'
        & $wkit unbundle (Join-Path $game 'archive\pc\content') --outpath $extracted --regex $pattern --verbosity Minimal
        if($LASTEXITCODE -ne 0){throw "Kiss camera source extraction failed: $($item.File)"}
        $found=@(Get-ChildItem -LiteralPath $extracted -Recurse -File -Filter $item.File | Where-Object FullName -NotMatch '[\\/]versions[\\/]')
        if($found.Count -ne 1){throw "Expected one current native source: $($item.File)"}
        Copy-Item -LiteralPath $found[0].FullName -Destination ($native+'.part')
        Move-Item -LiteralPath ($native+'.part') -Destination $native
    }
    $staging=Join-Path $inputs ('staging-'+$item.Name)
    New-Item -ItemType Directory -Force -Path $staging | Out-Null
    if(-not(Test-Path -LiteralPath ($native+'.json'))){
        & $wkit cr2w $native --serialize --outpath $staging --verbosity Minimal
        $json=Join-Path $staging (Split-Path -Leaf ($native+'.json'))
        if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $json)){throw 'Kiss source serialization failed.'}
        Move-Item -LiteralPath $json -Destination ($native+'.json')
    }
    if($item.Extension -eq 'anims' -and -not(Test-Path -LiteralPath (Join-Path $inputs ($item.Name+'.glb')))){
        & $wkit export $native --outpath $staging --gamepath $game --verbosity Minimal
        $glb=@(Get-ChildItem -LiteralPath $staging -Recurse -File -Filter '*.glb')
        if($LASTEXITCODE -ne 0 -or $glb.Count -ne 1){throw 'Kiss source skeleton export failed.'}
        Move-Item -LiteralPath $glb[0].FullName -Destination (Join-Path $inputs ($item.Name+'.glb'))
    }
}
foreach($name in @('player','panam')){
    & (Join-Path $PSScriptRoot 'decode-handholding-root.ps1') -InputFile (Join-Path $inputs "$name.anims") -OutputFile (Join-Path $inputs "$name-motion.json") -ClipPattern 'synced__sq027_09_new_camp_wakeup__player_kisses_panam__01*' -ExpectedCount 1
}
& python -B -I (Join-Path $PSScriptRoot 'kiss_camera_animation.py') $workspace
if($LASTEXITCODE -ne 0){throw 'Kiss camera authoring failed.'}
New-Item -ItemType Directory -Force -Path (Join-Path $build 'compiled'),(Join-Path $build 'roundtrip') | Out-Null
& $wkit cr2w (Join-Path $build 'templates') --deserialize --outpath (Join-Path $build 'compiled') --verbosity Minimal
if($LASTEXITCODE -ne 0){throw 'Kiss animation template failed.'}
$clips = @('phe_kiss_player', 'phe_tower_kiss_player')
& (Join-Path $PSScriptRoot 'import-handholding.ps1') -BuildDirectory $build -GameDirectory $game -AnimationNames $clips
foreach ($clip in $clips) {
    foreach ($suffix in @('json', 'glb')) {
        $old = Join-Path $build "roundtrip\$clip.anims.$suffix"
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
    }
}
& $wkit cr2w (Join-Path $build 'compiled') --serialize --outpath (Join-Path $build 'roundtrip') --verbosity Minimal
if ($LASTEXITCODE -ne 0) { throw 'Kiss animation serialization failed.' }
& $wkit export (Join-Path $build 'compiled') --outpath (Join-Path $build 'roundtrip') --gamepath $game --verbosity Minimal
if ($LASTEXITCODE -ne 0) { throw 'Kiss animation verification export failed.' }
foreach ($clip in $clips) {
    $motion = if ($clip -eq 'phe_kiss_player') { 'motion.json' } else { 'tower-motion.json' }
    & (Join-Path $PSScriptRoot 'decode-handholding-root.ps1') -InputFile (Join-Path $build "compiled\$clip.anims") -OutputFile (Join-Path $build "roundtrip\$motion") -ClipPattern $clip -ExpectedCount 1
}
& python -B -I (Join-Path $PSScriptRoot 'tests\test_kiss_camera.py')
if($LASTEXITCODE -ne 0){throw 'Kiss camera verification failed.'}
$destination=Join-Path $workspace 'panam-happy-ending\source\archive\panam_happy_ending\animations'
New-Item -ItemType Directory -Force -Path $destination | Out-Null
foreach ($clip in $clips) {
    Copy-Item -LiteralPath (Join-Path $build "compiled\$clip.anims") -Destination (Join-Path $destination "$clip.anims") -Force
}
