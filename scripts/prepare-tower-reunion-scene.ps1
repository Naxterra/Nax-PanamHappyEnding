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

# Borrow the native camp's exact Panam spawn-set entry. A separate scene puppet
# would remain visible alongside the resident supplied by the camp's own mods.
$panam = $root.actors | Where-Object { $_.actorId.id -eq 0 } | Select-Object -First 1
if (-not $panam) {
    throw 'The native scene template no longer contains Panam actor 0.'
}
if ($panam.acquisitionPlan -ne 'spawnSet' -or
    $panam.spawnSetParams.reference.'$value' -ne '#panam' -or
    $panam.spawnSetParams.entryName.'$value' -ne 'panam') {
    throw 'The native Panam spawn-set acquisition contract changed.'
}
# Keep the native entry, appearance and release contract. No fallback can create
# another Panam if that entry is hidden, busy or unavailable.
$panam.spawnDespawnParams.isEnabled = 0
$panam.spawnDespawnParams.spawnOnStart = 0
$panam.spawnDespawnParams.alwaysSpawned = 0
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

# Native interrupt/return checks already reference the same #panam entry.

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

function New-TowerEntryReceipt() {
    # Clone a native facts node, retaining its socket and scene-node schema.
    # Every handle in the clone receives a fresh identity, including references.
    $template = $nodes | Where-Object { $_.Data.nodeId.id -eq 2517 } | Select-Object -First 1
    if (-not $template) { throw 'The native scene facts-node template is missing.' }
    $handleBase = 900000
    $allHandles = [regex]::Matches(($scene | ConvertTo-Json -Depth 100), '"Handle(?:Ref)?Id"\s*:\s*"([0-9]+)"')
    if (@($allHandles | Where-Object { [int]$_.Groups[1].Value -ge $handleBase }).Count -gt 0) {
        throw 'The Tower diagnostic handle range overlaps the native scene.'
    }
    $freshHandles = @{}
    $json = [regex]::Replace(($template | ConvertTo-Json -Depth 100), '"Handle(Id|RefId)"\s*:\s*"([0-9]+)"', {
        param($match)
        $old = $match.Groups[2].Value
        if (-not $freshHandles.ContainsKey($old)) {
            $freshHandles[$old] = [string]($handleBase + $freshHandles.Count)
        }
        return '"Handle' + $match.Groups[1].Value + '": "' + $freshHandles[$old] + '"'
    })
    $receipt = $json | ConvertFrom-Json -Depth 100
    $receipt.Data.nodeId.id = 4000
    $receipt.Data.questNode.Data.id = 4000
    $mutation = $receipt.Data.questNode.Data.type.Data
    $mutation.factName = 'phe_tower_scene_entered_count'
    $mutation.setExactValue = 0
    $mutation.value = 1
    Set-SocketDestination $receipt.Data.outputSockets[0] 593
    return $receipt
}

function Set-TowerSectionActorBehaviors([int] $entry) {
    $reachable = [System.Collections.Generic.HashSet[int]]::new()
    $pending = [System.Collections.Generic.Stack[int]]::new()
    $pending.Push($entry)
    while ($pending.Count -gt 0) {
        $id = $pending.Pop()
        if (-not $reachable.Add($id)) { continue }
        $node = Get-SceneNode $id
        if ($node.'$type' -eq 'scnSectionNode') {
            $node.actorBehaviors = @($node.actorBehaviors | Where-Object { $_.actorId.id -in @(0, 8) })
        }
        foreach ($socket in $node.outputSockets) {
            foreach ($target in $socket.destinations) { $pending.Push($target.nodeId.id) }
        }
    }
}

function Set-TowerKissPlayerOrigin($kissSection) {
    $playerEvents = @($kissSection.events | Where-Object {
        $_.Data.'$type' -eq 'scnPlaySkAnimEvent' -and $_.Data.performer.id -eq 2049
    })
    if ($playerEvents.Count -ne 1) { throw 'The Tower kiss must have one synchronized V body event.' }
    $motion = $playerEvents[0].Data.rootMotionData
    $marker = $motion.originMarker
    if ($marker.type -ne 'Global' -or $marker.nodeRef.'$value' -ne '#sq027_ws_panam_newcamp_at_car') {
        throw 'The native Tower kiss player-origin contract changed.'
    }
    # Keep V's native paired offset and Panam's PlayAtActorPosition performance.
    # The exact resident supplies the frame, so V cannot jump to the old car spot.
    # Use the unmounted entity-marker form for this synchronized clip pair.
    $marker.type = 'Entity'
    $marker.isMounted = 0
    $marker.nodeRef.'$storage' = 'uint64'
    $marker.nodeRef.'$value' = '0'
    $marker.entityRef.reference.'$storage' = 'string'
    $marker.entityRef.reference.'$value' = '#panam'
    $marker.entityRef.names = @([pscustomobject]@{
        '$type' = 'CName'; '$storage' = 'string'; '$value' = 'panam'
    })
}

function Set-TowerKissChoiceCondition($choiceNode) {
    $nativeCondition = $choiceNode.options[0].questCondition.Data.conditions[0]
    if ($nativeCondition.Data.'$type' -ne 'questFactsDBCondition' -or
        $nativeCondition.Data.type.Data.factName -ne 'sq027_panam_lover') {
        throw 'The native kiss choice facts-condition template changed.'
    }
    # Romance is already earned upstream. Only the current safe paired space
    # gates this physical choice; the fully voiced thanks always remains usable.
    $nativeCondition.Data.type.Data.factName = 'phe_tower_kiss_space_clear'
    $choiceNode.options[0].questCondition = $nativeCondition
    $choiceNode.options[1].questCondition = $null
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
Set-TowerKissPlayerOrigin $kiss

# The Tower phone thread already explains the surgery and coma. Enter the
# native voiced reassurance section directly: Panam promises that she and the
# Aldecaldos will help V, then V can answer with a kiss or a spoken thanks.
# This section owns Panam's facial, look-at, idle, and body animation events;
# keeping it intact is what turns the encounter into a performed scene instead
# of a static interaction prompt.
if ($nodes | Where-Object { $_.Data.nodeId.id -eq 4000 }) {
    throw 'The Tower diagnostic node id overlaps the native scene.'
}
$entryReceipt = New-TowerEntryReceipt
$nodes += $entryReceipt
$root.sceneGraph.Data.graph = $nodes
Set-SocketDestination $start.outputSockets[0] 4000 1

# Node 593 already flows into choice 596. Keep the two native, fully localized
# choices and remove the original conditional third option.
$choice.options = @($choice.options[0], $choice.options[1])
Set-TowerKissChoiceCondition $choice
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

# Indexed actor records remain intact. Only the two performed actors participate
# in reachable sections; disabled residents must not become section requests.
Set-TowerSectionActorBehaviors 702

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
