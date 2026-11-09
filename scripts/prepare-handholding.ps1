#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$workspace=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$inputs=Join-Path $workspace 'research\handholding'
$build=Join-Path $workspace 'panam-happy-ending\_build\handholding'
$game=& (Join-Path $PSScriptRoot 'game-directory.ps1')
$wkit=Join-Path $PSScriptRoot 'wkit.ps1'
New-Item -ItemType Directory -Force -Path $inputs,$build,(Join-Path $inputs 'extracted') | Out-Null

# The player consumes its Maya control rig after sampling a cinematic clip. Read the owning
# graph for control-space evaluation; no game graph is changed or included in the package.
$graphCache=Join-Path $workspace 'research\player-graphs'
$graphJson=Join-Path $graphCache 'json\player_interaction.animgraph.json'
if(-not(Test-Path -LiteralPath $graphJson)){
    New-Item -ItemType Directory -Force -Path $graphCache,(Join-Path $graphCache 'json') | Out-Null
    & $wkit unbundle (Join-Path $game 'archive\pc\content') --outpath $graphCache --regex 'base[\\/]gameplay[\\/]anim_graphs[\\/]player_interaction\.animgraph$' --verbosity Minimal
    if($LASTEXITCODE -ne 0){throw 'Player control graph extraction failed.'}
    $graph=Join-Path $graphCache 'base\gameplay\anim_graphs\player_interaction.animgraph'
    if(-not(Test-Path -LiteralPath $graph)){throw 'The player control graph was not extracted.'}
    & $wkit cr2w $graph --serialize --outpath (Join-Path $graphCache 'json') --verbosity Minimal
    if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $graphJson)) {throw 'Player control graph serialization failed.'}
}

# Cache untouched source resources in the excluded research directory. Only this mod's authored
# animations are copied to the package. Archive lookup uses exact source basenames.
foreach($item in @(
    @{Name='source_female';File='sts_ep1_03__female_average.anims'},
    @{Name='source_player';File='synced__q203_02d_panam__player_male.anims'})){
    $native=Join-Path $inputs ($item.Name+'.anims')
    if(-not(Test-Path -LiteralPath $native)){
        $pattern='(^|[\\/])'+[regex]::Escape($item.File)+'$'
        & $wkit unbundle (Join-Path $game 'archive\pc\content') (Join-Path $game 'archive\pc\ep1') --outpath (Join-Path $inputs 'extracted') --regex $pattern --verbosity Minimal
        if($LASTEXITCODE -ne 0){throw 'Native hand-holding resource extraction failed.'}
        # Copies kept under a versions folder are not the game's current files, and more than one
        # remaining candidate would make the source ambiguous, so both stop the build.
        $found=@(Get-ChildItem -LiteralPath (Join-Path $inputs 'extracted') -Recurse -File -Filter $item.File | Where-Object FullName -NotMatch '[\\/]versions[\\/]')
        if($found.Count -eq 0){throw "Missing source animation: $($item.File)"}
        if($found.Count -gt 1){throw "More than one source animation named $($item.File) was extracted: $($found.FullName -join ', ')"}
        # Every cache file is written under a temporary name and renamed only after success, so a
        # failed or cancelled build never leaves a partial cache that a later build would trust.
        Copy-Item -LiteralPath $found[0].FullName -Destination ($native+'.part')
        Move-Item -LiteralPath ($native+'.part') -Destination $native
    }
    if(-not(Test-Path -LiteralPath ($native+'.json'))){
        $staging=Join-Path $inputs 'staging'
        if(Test-Path -LiteralPath $staging){Remove-Item -LiteralPath $staging -Recurse -Force}
        New-Item -ItemType Directory -Force -Path $staging | Out-Null
        & $wkit cr2w $native --serialize --outpath $staging --verbosity Minimal
        $serialized=Join-Path $staging (Split-Path -Leaf ($native+'.json'))
        if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $serialized)){throw 'Native animation serialization failed.'}
        Move-Item -LiteralPath $serialized -Destination ($native+'.json')
        Remove-Item -LiteralPath $staging -Recurse -Force
    }
    $glb=Join-Path $inputs ($item.Name+'.glb')
    if(-not(Test-Path -LiteralPath $glb)){
        $staging=Join-Path $inputs 'staging'
        if(Test-Path -LiteralPath $staging){Remove-Item -LiteralPath $staging -Recurse -Force}
        New-Item -ItemType Directory -Force -Path $staging | Out-Null
        & $wkit export $native --outpath $staging --gamepath $game --verbosity Minimal
        if($LASTEXITCODE -ne 0){throw 'Native animation export failed.'}
        $exported=@(Get-ChildItem -LiteralPath $staging -Recurse -File -Filter '*.glb')
        if($exported.Count -ne 1){throw 'Native skeleton export was not produced.'}
        Move-Item -LiteralPath $exported[0].FullName -Destination $glb
        Remove-Item -LiteralPath $staging -Recurse -Force
    }
}
if(-not(Test-Path -LiteralPath (Join-Path $inputs 'source.scene.json'))){
    & $wkit unbundle (Join-Path $game 'archive\pc\ep1') --outpath (Join-Path $inputs 'extracted') --regex '(^|[\\/])sts_ep1_03_mourner\.scene$' --verbosity Minimal
    if($LASTEXITCODE -ne 0){throw 'Native hand-holding scene extraction failed.'}
    $scene=Get-ChildItem -LiteralPath (Join-Path $inputs 'extracted') -Recurse -File -Filter sts_ep1_03_mourner.scene | Where-Object FullName -NotMatch '[\\/]versions[\\/]' | Select-Object -First 1
    if(-not $scene){throw 'Native hand-holding scene was not found.'}
    $staging=Join-Path $inputs 'staging'
    if(Test-Path -LiteralPath $staging){Remove-Item -LiteralPath $staging -Recurse -Force}
    New-Item -ItemType Directory -Force -Path $staging | Out-Null
    & $wkit cr2w $scene.FullName --serialize --outpath $staging --verbosity Minimal
    $serializedScene=Join-Path $staging 'sts_ep1_03_mourner.scene.json'
    if($LASTEXITCODE -ne 0 -or -not(Test-Path -LiteralPath $serializedScene)){throw 'Native hand-holding scene serialization failed.'}
    Move-Item -LiteralPath $serializedScene -Destination (Join-Path $inputs 'source.scene.json')
    Remove-Item -LiteralPath $staging -Recurse -Force
}
& (Join-Path $PSScriptRoot 'decode-handholding-root.ps1') -InputFile (Join-Path $inputs 'source_female.anims') -OutputFile (Join-Path $inputs 'root-motion.json')
& python -B -I (Join-Path $PSScriptRoot 'handholding_animation.py') $workspace
if($LASTEXITCODE -ne 0){throw 'Hand-holding retargeting failed.'}
New-Item -ItemType Directory -Force -Path (Join-Path $build 'compiled'),(Join-Path $build 'roundtrip') | Out-Null
& $wkit cr2w (Join-Path $build 'templates') --deserialize --outpath (Join-Path $build 'compiled') --verbosity Minimal
if($LASTEXITCODE -ne 0){throw 'Target-rig animation templates could not be built.'}
& (Join-Path $PSScriptRoot 'import-handholding.ps1') -BuildDirectory $build -GameDirectory $game
foreach($name in @('panam','player')){
    if(-not(Test-Path -LiteralPath (Join-Path $build "compiled\phe_holdhands_$name.anims"))){throw "Missing compiled $name animation."}
    foreach($suffix in @('json','glb')){
        $oldOutput=Join-Path $build "roundtrip\phe_holdhands_$name.anims.$suffix"
        if(Test-Path -LiteralPath $oldOutput){Remove-Item -LiteralPath $oldOutput -Force}
    }
}
& $wkit cr2w (Join-Path $build 'compiled') --serialize --outpath (Join-Path $build 'roundtrip') --verbosity Minimal
if($LASTEXITCODE -ne 0){throw 'Hand-holding animation serialization failed.'}
& $wkit export (Join-Path $build 'compiled') --outpath (Join-Path $build 'roundtrip') --gamepath $game --verbosity Minimal
if($LASTEXITCODE -ne 0){throw 'Hand-holding verification export failed.'}
foreach($name in @('panam','player')){
    & (Join-Path $PSScriptRoot 'decode-handholding-root.ps1') -InputFile (Join-Path $build "compiled\phe_holdhands_$name.anims") -OutputFile (Join-Path $build "roundtrip\motion_$name.json") -ClipPattern 'phe_holdhands_*' -ExpectedCount 1
}
foreach($name in @('panam','player')){
    foreach($suffix in @('json','glb')){
        if(-not(Test-Path -LiteralPath (Join-Path $build "roundtrip\phe_holdhands_$name.anims.$suffix"))){throw "Missing fresh $name verification $suffix."}
    }
}
& python -B -I (Join-Path $PSScriptRoot 'tests\test_handholding.py')
if($LASTEXITCODE -ne 0){throw 'Retargeted hand-holding verification failed.'}
$destination=Join-Path $workspace 'panam-happy-ending\source\archive\panam_happy_ending\animations'
New-Item -ItemType Directory -Force -Path $destination | Out-Null
foreach($name in @('panam','player')){
    Copy-Item -LiteralPath (Join-Path $build "compiled\phe_holdhands_$name.anims") -Destination (Join-Path $destination "phe_holdhands_$name.anims") -Force
}
