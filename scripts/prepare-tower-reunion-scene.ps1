#Requires -Version 7
[CmdletBinding()]
param()

# Any failing step stops the build, so a later step can never run on stale output.
$ErrorActionPreference = 'Stop'

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$source = Join-Path $workspaceRoot 'research\vanilla_sq027_json\sq027_09_new_camp_wakeup.scene.json'
$buildDirectory = Join-Path $projectDirectory '_build\tower-scene'
$buildJson = Join-Path $buildDirectory 'tower_reunion.scene.json'
$destinationDirectory = Join-Path $projectDirectory 'source\archive\panam_happy_ending\scenes'
$destination = Join-Path $destinationDirectory 'tower_reunion.scene'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'

if (-not (Test-Path -LiteralPath $source)) {
    throw "The extracted vanilla new-camp scene is missing: $source"
}

$scene = Get-Content -LiteralPath $source -Raw | ConvertFrom-Json -Depth 100
$scene.Header.ArchiveFileName = 'panam_happy_ending\scenes\tower_reunion.scene'
$root = $scene.Data.RootChunk
$nodes = $root.sceneGraph.Data.graph

# Own the reunion actor lifecycle. Installed Panam mods can legitimately hide or
# relocate the persistent #panam spawn set, so the scene must not depend on it.
$panam = $root.actors | Where-Object { $_.actorId.id -eq 0 } | Select-Object -First 1
if (-not $panam) {
    throw 'The native scene template no longer contains Panam actor 0.'
}
$panam.acquisitionPlan = 'spawnDespawn'
$panam.specCharacterRecordId = [pscustomobject]@{
    '$type' = 'TweakDBID'
    '$storage' = 'string'
    '$value' = 'Character.Panam'
}
$panam.spawnDespawnParams.appearance.'$value' = 'default'
$panam.spawnDespawnParams.alwaysSpawned = 1
$panam.spawnDespawnParams.dynamicEntityUniqueName.'$value' = 'phe_tower_reunion_panam'
$panam.spawnDespawnParams.findInWorld = 0
$panam.spawnDespawnParams.forceMaxVisibility = 1
$panam.spawnDespawnParams.keepAlive = 0
$panam.spawnDespawnParams.prefetchAppearance = 1
$panam.spawnDespawnParams.spawnMarkerNodeRef = [pscustomobject]@{
    '$type' = 'NodeRef'
    '$storage' = 'string'
    '$value' = '#sq027_09_sm_new_camp_wakeup'
}
$panam.spawnDespawnParams.spawnMarkerType = 'Global'
$panam.spawnDespawnParams.spawnOnStart = 1
$panam.spawnDespawnParams.specRecordId = [pscustomobject]@{
    '$type' = 'TweakDBID'
    '$storage' = 'string'
    '$value' = 'Character.Panam'
}
$panam.spawnDespawnParams.validateSpawnPostion = 1
# Keep indexed actor records, but the isolated reunion performs only Panam and V.
# Unused spawn-set acquisitions would otherwise claim the camp's own residents.
$johnny = $root.actors | Where-Object { $_.actorName -eq 'Johnny' } | Select-Object -First 1
if (-not $johnny) {
    throw 'The native scene template no longer has Johnny as an actor.'
}
foreach ($actor in $root.actors | Where-Object { $_.actorId.id -ne 0 }) {
    $actor.acquisitionPlan = 'spawnDespawn'
    $actor.spawnDespawnParams.isEnabled = 0
    $actor.spawnDespawnParams.spawnOnStart = 0
    $actor.spawnDespawnParams.alwaysSpawned = 0
}
foreach ($prop in $root.props) {
    # The selected reunion never uses Mitch's cigarette or lighter.
    $prop.entityAcquisitionPlan = 'spawnDespawn'
    $prop.spawnDespawnParams.isEnabled = 0
    $prop.spawnDespawnParams.spawnOnStart = 0
    $prop.spawnDespawnParams.alwaysSpawned = 0
}

# Interrupt/return distance checks must follow the scene-owned reunion actor,
# not the unrelated persistent camp puppet selected by the vanilla template.
foreach ($scenario in $root.interruptionScenarios) {
    foreach ($condition in @($scenario.interruptConditions) + @($scenario.returnConditions)) {
        $target = $condition.Data.params.targetEntity
        if ($target -and $target.reference.'$value' -eq '#panam') {
            $target.dynamicEntityUniqueName.'$value' = 'phe_tower_reunion_panam'
            $target.reference.'$storage' = 'uint64'
            $target.reference.'$value' = '0'
            $target.names = @()
        }
    }
}

function Get-SceneNode([int] $id) {
    $node = $nodes | Where-Object { $_.Data.nodeId.id -eq $id } | Select-Object -First 1
    if (-not $node) {
        throw "Required native scene node $id was not found."
    }
    return $node.Data
}

function Set-SocketDestination($socket, [int] $targetNodeId, [int] $targetOrdinal = 0) {
    $destination = $socket.destinations | Select-Object -First 1
    if (-not $destination) {
        $destination = [pscustomobject]@{
            '$type' = 'scnInputSocketId'
            isockStamp = [pscustomobject]@{
                '$type' = 'scnInputSocketStamp'
                name = 0
                ordinal = $targetOrdinal
            }
            nodeId = [pscustomobject]@{
                '$type' = 'scnNodeId'
                id = $targetNodeId
            }
        }
    }
    $destination.nodeId.id = $targetNodeId
    $destination.isockStamp.name = 0
    $destination.isockStamp.ordinal = $targetOrdinal
    $socket.destinations = @($destination)
}

# Use one isolated entry and the original terminating node.
$root.entryPoints = @([pscustomobject]@{
    '$type' = 'scnEntryPoint'
    name = [pscustomobject]@{
        '$type' = 'CName'
        '$storage' = 'string'
        '$value' = 'phe_tower_reunion_in'
    }
    nodeId = [pscustomobject]@{
        '$type' = 'scnNodeId'
        id = 702
    }
})
$root.exitPoints = @([pscustomobject]@{
    '$type' = 'scnExitPoint'
    name = [pscustomobject]@{
        '$type' = 'CName'
        '$storage' = 'string'
        '$value' = 'phe_tower_reunion_out'
    }
    nodeId = [pscustomobject]@{
        '$type' = 'scnNodeId'
        id = 238
    }
})

$start = Get-SceneNode 702
$reconciliation = Get-SceneNode 593
$choice = Get-SceneNode 596
$kiss = Get-SceneNode 600
$noKiss = Get-SceneNode 598
$noKissExit = Get-SceneNode 1256
$cameraReset = Get-SceneNode 1495

# The Tower phone thread already explains the surgery and coma. Enter the
# native voiced reassurance section directly: Panam promises that she and the
# Aldecaldos will help V, then V can answer with a kiss or a spoken thanks.
# This section owns Panam's facial, look-at, idle, and body animation events;
# keeping it intact is what turns the encounter into a performed scene instead
# of a static interaction prompt.
Set-SocketDestination $start.outputSockets[0] 593

# Node 593 already flows into choice 596. Keep the two native, fully localized
# choices and remove the original conditional third option.
$choice.options = @($choice.options[0], $choice.options[1])
$choice.options[0].questCondition = $null
# Retain the choice node's non-option lifecycle sockets (names 1-6). Removing
# them leaves the prompts visible but prevents the interaction from accepting
# either selection. Only discard the third option's name-0 socket.
$choice.outputSockets = @($choice.outputSockets | Where-Object {
    $_.stamp.name -ne 0 -or $_.stamp.ordinal -le 1
})
# Preserve the native choice lifecycle/Tier1 callback while cutting only its
# vanilla camp cleanup fork. That fork stops six foreign workspots, reactivates
# resident spawn sets and changes the persistent #panam animation state.
$lifecycle = $choice.outputSockets | Where-Object { $_.stamp.name -eq 1 -and $_.stamp.ordinal -eq 0 } | Select-Object -First 1
if (-not $lifecycle) { throw 'The native choice lifecycle socket is missing.' }
$lifecycle.destinations = @($lifecycle.destinations | Where-Object { $_.nodeId.id -ne 2774 })
$tierReset = Get-SceneNode 2599
foreach ($socket in $tierReset.outputSockets) {
    $socket.destinations = @($socket.destinations | Where-Object { $_.nodeId.id -ne 2553 })
}
$kissChoiceOut = $choice.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 0 } | Select-Object -First 1
$noKissChoiceOut = $choice.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 1 } | Select-Object -First 1
# Keep the native kiss preparation chain: camera clipping -> staging hub ->
# synchronized Panam/V kiss section. The second option can enter its original
# non-kiss section directly.
Set-SocketDestination $kissChoiceOut 1493 1
Set-SocketDestination $noKissChoiceOut 598

# Keep the synchronized kiss section's natural completion, then restore the
# native camera clipping plane before terminating our isolated scene. Its other
# timed outputs refer to the vanilla persistent #panam quest puppet and must not
# escape into the base ending graph.
foreach ($socket in $kiss.outputSockets) {
    $socket.destinations = @()
}
$kissOut = $kiss.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 0 } | Select-Object -First 1
Set-SocketDestination $kissOut 1495 1
Set-SocketDestination $cameraReset.outputSockets[0] 238

# The short spoken thanks is followed by a native approval/turn/walk section.
# Previously the mod ended at the line itself, which left Panam frozen in her
# conversation pose. Preserve the performed exit, but disconnect its vanilla
# quest callbacks and terminate after its built-in gameplay transition.
foreach ($socket in $noKiss.outputSockets) {
    $socket.destinations = @()
}
$noKissOut = $noKiss.outputSockets | Where-Object { $_.stamp.name -eq 2 -and $_.stamp.ordinal -eq 0 } | Select-Object -First 1
Set-SocketDestination $noKissOut 1256
foreach ($socket in $noKissExit.outputSockets) {
    $socket.destinations = @()
}
Set-SocketDestination $noKissExit.outputSockets[0] 238

# Do not rewrite the native screenplay RUIDs, speakers, lipsync names, or
# embedded localization. Keeping the proven source data avoids silent/blank
# lines and gives this playable slice matching English voice and animation.

New-Item -ItemType Directory -Force -Path $buildDirectory, $destinationDirectory | Out-Null
$scene | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $buildJson -Encoding utf8
& $wkit cr2w $buildJson --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $destination)) {
    throw 'WolvenKit could not build the Tower reunion scene.'
}

Write-Output "Generated Tower reunion scene: $destination"
