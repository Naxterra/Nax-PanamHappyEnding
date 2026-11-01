#Requires -Version 7
[CmdletBinding()]
param()

# Builds the commitment scene from Panam's part of the vanilla Aldecaldo initiation (q114_04).
#
# Two native sections are kept, back to back:
#   838: "Saul's right, though. ... my life was in a million pieces, you broke it into a million
#        more." and "But sometimes it's only then that you can piece it together again."
#   555: Panam hands V the Aldecaldo jacket and says "Welcome to the family."
# Inside these two sections, everything that belongs to the rest of the initiation is removed: the
# other clan members' animations, Saul's look-at, Panam's opening "Go to hell." (an answer to
# Saul), the Relic sickness effect on V and every section output. The rest of the initiation stays
# in the file but can no longer be reached. Panam is spawned by the scene itself at the new-camp marker, like in the
# Tower reunion scene, so the scene never depends on a persistent Panam placed by other mods.
$ErrorActionPreference = 'Stop'
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$source = Join-Path $workspaceRoot 'research\vanilla_q114_json\q114_04_initiation.scene.json'
$buildDirectory = Join-Path $projectDirectory '_build\commitment-scene'
$buildJson = Join-Path $buildDirectory 'commitment.scene.json'
$destinationDirectory = Join-Path $projectDirectory 'source\archive\panam_happy_ending\scenes'
$destination = Join-Path $destinationDirectory 'commitment.scene'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'

$startNodeId = 299
$speechNodeId = 838
$jacketNodeId = 555
$endNodeId = 246
$panamPerformer = 1        # actor 0
$playerPerformer = 5121    # player actor 20
$playerActorId = 20
$saulOpeningLine = 17153   # "Go to hell."
# The native initiation marker at the campfire. Panam's movements in these sections are placed
# relative to it. At the Tower marker (the bed where V woke up) she stood inside the tent and the
# scene looked broken (1 November 2026).
$initiationMarker = '#q114_04_sm_initiation'

if (-not (Test-Path -LiteralPath $source)) {
    throw "The extracted vanilla initiation scene is missing: $source"
}

$scene = Get-Content -LiteralPath $source -Raw | ConvertFrom-Json -Depth 200
$scene.Header.ArchiveFileName = 'panam_happy_ending\scenes\commitment.scene'
$root = $scene.Data.RootChunk
$graph = $root.sceneGraph.Data

function Get-SceneNode([int] $id) {
    $node = $graph.graph | Where-Object { $_.Data.nodeId.id -eq $id } | Select-Object -First 1
    if (-not $node) {
        throw "Required native scene node $id was not found."
    }
    return $node
}

function Set-OnlyDestination($socket, [int] $targetNodeId) {
    $socket.destinations = @([pscustomobject]@{
        '$type' = 'scnInputSocketId'
        isockStamp = [pscustomobject]@{ '$type' = 'scnInputSocketStamp'; name = 0; ordinal = 0 }
        nodeId = [pscustomobject]@{ '$type' = 'scnNodeId'; id = $targetNodeId }
    })
}

# Panam is spawned by the scene.
$panam = $root.actors | Where-Object { $_.actorId.id -eq 0 } | Select-Object -First 1
if (-not $panam -or $panam.actorName -ne 'Panam') {
    throw 'The native initiation scene no longer has Panam as actor 0.'
}
$panam.acquisitionPlan = 'spawnDespawn'
$panam.specCharacterRecordId = [pscustomobject]@{ '$type' = 'TweakDBID'; '$storage' = 'string'; '$value' = 'Character.Panam' }
$panam.spawnDespawnParams.appearance.'$value' = 'default'
$panam.spawnDespawnParams.alwaysSpawned = 1
$panam.spawnDespawnParams.dynamicEntityUniqueName.'$value' = 'phe_commitment_panam'
$panam.spawnDespawnParams.findInWorld = 0
$panam.spawnDespawnParams.forceMaxVisibility = 1
$panam.spawnDespawnParams.keepAlive = 0
$panam.spawnDespawnParams.prefetchAppearance = 1
$panam.spawnDespawnParams.spawnMarkerNodeRef = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'string'; '$value' = $initiationMarker }
$panam.spawnDespawnParams.spawnMarkerType = 'Global'
$panam.spawnDespawnParams.spawnOnStart = 1
$panam.spawnDespawnParams.specRecordId = [pscustomobject]@{ '$type' = 'TweakDBID'; '$storage' = 'string'; '$value' = 'Character.Panam' }
$panam.spawnDespawnParams.validateSpawnPostion = 1
# The other actors and all nodes stay in the file, unreachable. The scene keeps tables that point
# at nodes and actors by id (notable points, debug symbols, workspots), and the first build, which
# removed them, crashed the game the moment the scene started (1 November 2026). The working Tower
# scene keeps them too and only rewires its path.

# The other actors keep their entries, but none of them may be spawned by this scene. The three
# crowd speakers would otherwise appear every time the scene starts. Spawn-set actors (Saul, Mitch
# and the others) only bind to clan members who are already in the world, as in the Tower scene.
foreach ($actor in $root.actors | Where-Object { $_.actorId.id -ne 0 }) {
    $actor.spawnDespawnParams.spawnOnStart = 0
    $actor.spawnDespawnParams.alwaysSpawned = 0
}

# The path runs start -> speech -> jacket -> end.
$start = Get-SceneNode $startNodeId
$speech = Get-SceneNode $speechNodeId
$jacket = Get-SceneNode $jacketNodeId
$end = Get-SceneNode $endNodeId
if ($start.Data.'$type' -ne 'scnStartNode' -or $end.Data.'$type' -ne 'scnEndNode') {
    throw 'The native start or end node changed type.'
}

# Performer ids encode the owner in the low byte: 1 for actors (id * 256 + 1) and 2 for props
# (id * 256 + 2). Prop performers such as the jacket stay; other actors go.
function Test-KeptPerformer($performer) {
    return $performer -eq $panamPerformer -or $performer -eq $playerPerformer -or (($performer -band 0xFF) -eq 2) -or $performer -ge 4294967040
}

function Test-KeptEvent($eventData) {
    $type = $eventData.'$type'
    if ($type -match 'VFXEvent') {
        return $false   # johnny_sickness_lvl2 on V: wrong after the Relic is gone.
    }
    if ($type -eq 'scneventsSocket') {
        return $false   # These only fire section outputs, which lead into the rest of q114.
    }
    if ($type -eq 'scnDialogLineEvent' -and $eventData.screenplayLineId.id -eq $saulOpeningLine) {
        return $false
    }
    $performer = $eventData.performer.id
    if ($null -eq $performer -and $eventData.basicData) {
        $performer = $eventData.basicData.basic.performerId.id
        $target = $eventData.basicData.basic.targetPerformerId.id
        if ($null -ne $target -and -not (Test-KeptPerformer $target)) {
            return $false   # A look-at towards a clan member who is no longer in the scene.
        }
    }
    if ($null -ne $performer -and -not (Test-KeptPerformer $performer)) {
        return $false
    }
    return $true
}

foreach ($section in @($speech, $jacket)) {
    $section.Data.events = @($section.Data.events | Where-Object { Test-KeptEvent $_.Data })
    $section.Data.actorBehaviors = @($section.Data.actorBehaviors | Where-Object { $_.actorId.id -eq 0 -or $_.actorId.id -eq $playerActorId })
    foreach ($socket in $section.Data.outputSockets) {
        $socket.destinations = @()
    }
}

# Look-at. In the native sections Panam only starts looking at V 4.4 seconds into the speech,
# and the jacket section switches her look-at off at its start. In game she looked up and past V
# for most of the scene (1 November 2026). Her look at V now starts with the speech and is never
# switched off. Until the native look-at at 4.4 seconds only her head and eyes turn; after it the
# native look-at also turns her chest. Her body otherwise plays the native, fixed animations.
function Test-PanamLooksAtV($eventData) {
    return $eventData.'$type' -eq 'scnLookAtEvent' -and $eventData.basicData.basic.performerId.id -eq $panamPerformer -and
        $eventData.basicData.basic.targetPerformerId.id -eq $playerPerformer -and $eventData.basicData.basic.isStart -eq 1
}
$jacket.Data.events = @($jacket.Data.events | Where-Object {
    -not ($_.Data.'$type' -eq 'scnLookAtEvent' -and $_.Data.basicData.basic.performerId.id -eq $panamPerformer -and $_.Data.basicData.basic.isStart -eq 0)
})
$nativeLook = $speech.Data.events | Where-Object { Test-PanamLooksAtV $_.Data } | Select-Object -First 1
if (-not $nativeLook) {
    throw "The speech section no longer has Panam's look-at towards V."
}
[System.Numerics.BigInteger] $maxEventId = 0
foreach ($node in $graph.graph) {
    foreach ($sceneEvent in @($node.Data.events)) {
        if ($sceneEvent -and $sceneEvent.Data.id.id) {
            $value = [System.Numerics.BigInteger]::Parse([string]$sceneEvent.Data.id.id)
            if ($value -gt $maxEventId) { $maxEventId = $value }
        }
    }
}
$earlyLook = $nativeLook | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
$earlyLook.Data.startTime = 0
# The native event also turns her chest. Before 4.4 seconds her body animation was not made for
# that, so the early copy turns only head and eyes.
foreach ($partRequest in @($earlyLook.Data.basicData.requests)) {
    $parts = $partRequest.request.additionalParts
    if ($parts -and $parts.Elements) {
        $parts.Elements = @($parts.Elements | Where-Object { $_.partName.'$value' -ne 'Chest' })
    }
}
$earlyLook.Data.basicData.requests = @($earlyLook.Data.basicData.requests | Where-Object { $_.bodyPart.'$value' -ne 'Chest' })
$earlyLook.Data.id.id = ($maxEventId + 1).ToString()
$earlyLook.HandleId = [string]([int]((@($scene | ConvertTo-Json -Depth 100 -Compress | Select-String -Pattern '"HandleId":"(\d+)"' -AllMatches).Matches | ForEach-Object { [int]$_.Groups[1].Value } | Measure-Object -Maximum).Maximum) + 1)
$speech.Data.events = @($earlyLook) + @($speech.Data.events)

# keepAlive stays 0: the scene removes its Panam at the end. Keeping her would leave a second Panam
# in the camp that nothing ever removes, next to the Night City Allies or hangout Panam.
$panam.spawnDespawnParams.keepAlive = 0

Set-OnlyDestination $start.Data.outputSockets[0] $speechNodeId
Set-OnlyDestination ($speech.Data.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 0 }) $jacketNodeId
Set-OnlyDestination ($jacket.Data.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 0 }) $endNodeId


$root.entryPoints = @([pscustomobject]@{
    '$type' = 'scnEntryPoint'
    name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'phe_commitment_in' }
    nodeId = [pscustomobject]@{ '$type' = 'scnNodeId'; id = $startNodeId }
})
$root.exitPoints = @([pscustomobject]@{
    '$type' = 'scnExitPoint'
    name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'phe_commitment_out' }
    nodeId = [pscustomobject]@{ '$type' = 'scnNodeId'; id = $endNodeId }
})

# The screenplay, voice data, lipsync names and localization stay native, as in the Tower scene.

New-Item -ItemType Directory -Force -Path $buildDirectory, $destinationDirectory | Out-Null
$scene | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $buildJson -Encoding utf8
& $wkit cr2w $buildJson --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $destination)) {
    throw 'WolvenKit could not build the commitment scene.'
}
Write-Output "Generated commitment scene: $destination"
