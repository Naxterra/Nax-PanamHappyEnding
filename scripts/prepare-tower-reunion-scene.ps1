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
    Set-SocketDestination $receipt.Data.outputSockets[0] 4002
    return $receipt
}

function Copy-TowerStagingNode($template, [int] $id, [int] $handleBase) {
    $json = $template | ConvertTo-Json -Depth 100
    $defined = @([regex]::Matches($json, '"HandleId"\s*:\s*"([0-9]+)"') | ForEach-Object { $_.Groups[1].Value })
    $references = @([regex]::Matches($json, '"HandleRefId"\s*:\s*"([0-9]+)"') | ForEach-Object { $_.Groups[1].Value })
    if (@($references | Where-Object { $_ -notin $defined }).Count) {
        throw "Tower staging template $id contains a nonlocal handle reference."
    }
    $handles = @{}
    $json = [regex]::Replace($json, '"Handle(Id|RefId)"\s*:\s*"([0-9]+)"', {
        param($match)
        $old = $match.Groups[2].Value
        if (-not $handles.ContainsKey($old)) { $handles[$old] = [string]($handleBase + $handles.Count) }
        return '"Handle' + $match.Groups[1].Value + '": "' + $handles[$old] + '"'
    })
    if ($handles.Count -ge 100) { throw "Tower staging node $id exceeds its reserved handle range." }
    $copy = $json | ConvertFrom-Json -Depth 100
    $copy.Data.nodeId.id = $id
    if ($copy.Data.'$type' -eq 'scnQuestNode') { $copy.Data.questNode.Data.id = $id }
    foreach ($socket in $copy.Data.outputSockets) { $socket.destinations = @() }
    return $copy
}

function New-TowerStagingNodes() {
    # Stage only after the scene has acquired its exact native actor. The short
    # nonmoving section supplies that barrier before the entered receipt fires.
    $nativeSection = $nodes | Where-Object { $_.Data.nodeId.id -eq 593 } | Select-Object -First 1
    $section = $nativeSection | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $body = $section.Data.events | Where-Object {
        $_.Data.'$type' -eq 'scnPlaySkAnimEvent' -and $_.Data.actorComponent.'$value' -eq 'body'
    } | Select-Object -First 1
    $signal = $section.Data.events | Where-Object { $_.Data.'$type' -eq 'scneventsSocket' } | Select-Object -First 1
    $transition = (Get-SceneNode 1229).events | Where-Object {
        $_.Data.'$type' -eq 'scnGameplayTransitionEvent' -and $_.Data.performer.id -eq 1
    } | Select-Object -First 1
    if (-not $body -or -not $signal -or $body.Data.poseBlendOutWorkspot -or
        -not $transition -or $transition.Data.vehState -ne 'IdleStand') {
        throw 'The native nonmoving acquisition-event templates changed.'
    }
    # Native Panam section 1229 returns this acquired performer to gameplay
    # before its movement socket. Keep that handoff without its unrelated
    # unmount, vehicle feature, root motion or workspot actions.
    $transition = $transition | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $transition.Data.scalingData = $null
    $section.Data.events = @($body, $transition, $signal)
    $acquire = Copy-TowerStagingNode $section 4001 910100
    $acquire.Data.sectionDuration.stu = 250
    $acquire.Data.actorBehaviors = @($acquire.Data.actorBehaviors | Where-Object { $_.actorId.id -in @(0, 8) })
    $body = $acquire.Data.events[0].Data
    $body.animName.Data.unk1[0].'$value' = 'stand__rh_on_hip__01'
    $body.startTime = 0
    $body.duration = 250
    $body.animData.basic.blendIn = 0.1
    $body.animData.basic.blendOut = 0.1
    # A full idle replaces the acquired pose; the template's gesture was an
    # additive overlay and must not turn this base pose into another overlay.
    $body.convertToAdditive = 0
    $body.rootMotionData.enabled = 0
    $body.id.id = '9000000000400101'
    $transition = $acquire.Data.events[1].Data
    $transition.startTime = 249
    $transition.duration = 0
    $transition.id.id = '9000000000400103'
    $signal = $acquire.Data.events[2].Data
    $signal.startTime = 249
    $signal.osockStamp.name = 0
    $signal.osockStamp.ordinal = 0
    $signal.id.id = '9000000000400102'
    Set-SocketDestination $acquire.Data.outputSockets[0] 4000 1

    $hubTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 2422 } | Select-Object -First 1
    $hub = Copy-TowerStagingNode $hubTemplate 4002 910200
    $hub.Data.outputSockets = @($hub.Data.outputSockets[0])
    $fork = @()
    foreach ($id in @(4012, 4004, 4005)) {
        $socket = $hub.Data.outputSockets[0] | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
        Set-SocketDestination $socket $id 1
        $fork += $socket.destinations[0]
    }
    $hub.Data.outputSockets[0].destinations = $fork

    # This native MoveTo node uses universal references for both destination and
    # facing. V is a native moving target, not a fabricated world marker. Normal
    # navigation and a separate verified-arrival fact remain mandatory.
    $movementSource = Join-Path $workspaceRoot 'research\scene_candidates\sq027_08_camp_saved.scene.json'
    $movementScene = Get-Content -LiteralPath $movementSource -Raw | ConvertFrom-Json -Depth 100
    $movementTemplate = $movementScene.Data.RootChunk.sceneGraph.Data.graph |
        Where-Object { $_.Data.nodeId.id -eq 2511 } | Select-Object -First 1
    if ($movementTemplate.Data.questNode.Data.nodeParams.Data.'$type' -ne 'questMoveToParams') {
        throw 'The native camp MoveTo template changed.'
    }
    $move = Copy-TowerStagingNode $movementTemplate 4003 910300
    $command = $move.Data.questNode.Data
    $command.entityReference = (Get-SceneNode 852).questNode.Data.entityReference |
        ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $parameters = $command.nodeParams.Data
    $emptyReference = $parameters.facingTargetRef.Data.entityReference | ConvertTo-Json -Depth 100
    foreach ($reference in @($parameters.movementTargetRef.Data, $parameters.facingTargetRef.Data)) {
        $reference.entityReference = $emptyReference | ConvertFrom-Json -Depth 100
        $reference.refLocalPlayer = 1
        $reference.mainPlayerObject = 0
    }
    $parameters.desiredDistanceFromTarget = 1.5
    $parameters.finishWhenDestinationReached = 1
    $parameters.movementType = 'Walk'
    $parameters.useStart = 1
    $parameters.useStop = 1
    $parameters.rotateEntityTowardsFacingTarget = 1
    $parameters.ignoreNavigation = 0
    $parameters.ignoreInCombat = 0
    $parameters.executeWhileDespawned = 0
    $parameters.repeatCommandOnInterrupt = 0
    Set-SocketDestination $move.Data.outputSockets[0] 4006 1

    $factTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 2100 } | Select-Object -First 1
    $abort = Copy-TowerStagingNode $factTemplate 4004 910400
    $condition = $abort.Data.questNode.Data.condition.Data.type.Data
    $condition.factName = 'phe_tower_stage_abort'
    $condition.comparisonType = 'Greater'
    $condition.value = 0
    Set-SocketDestination $abort.Data.outputSockets[0] 4010
    $timerTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 2079 } | Select-Object -First 1
    $timer = Copy-TowerStagingNode $timerTemplate 4005 910500
    $timer.Data.questNode.Data.condition.Data.type.Data.seconds = 35
    Set-SocketDestination $timer.Data.outputSockets[0] 4010

    $writeTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 2517 } | Select-Object -First 1
    $moved = Copy-TowerStagingNode $writeTemplate 4006 910600
    $mutation = $moved.Data.questNode.Data.type.Data
    $mutation.factName = 'phe_tower_stage_move_done'
    $mutation.setExactValue = 1
    $mutation.value = 1
    Set-SocketDestination $moved.Data.outputSockets[0] 4007 1
    $ready = Copy-TowerStagingNode $factTemplate 4007 910700
    $condition = $ready.Data.questNode.Data.condition.Data.type.Data
    $condition.factName = 'phe_tower_stage_ready'
    $condition.comparisonType = 'Greater'
    $condition.value = 0
    Set-SocketDestination $ready.Data.outputSockets[0] 4008

    # The acquired scene requests a route once. Already-close positions skip
    # the MoveTo but still require fresh stable conversation clearance at 4007.
    $requestRoute = Copy-TowerStagingNode $writeTemplate 4012 911200
    $mutation = $requestRoute.Data.questNode.Data.type.Data
    $mutation.factName = 'phe_tower_stage_route'
    $mutation.setExactValue = 1
    $mutation.value = 1
    Set-SocketDestination $requestRoute.Data.outputSockets[0] 4013 1
    $waitRoute = Copy-TowerStagingNode $factTemplate 4013 911300
    $condition = $waitRoute.Data.questNode.Data.condition.Data.type.Data
    $condition.factName = 'phe_tower_stage_route'
    $condition.comparisonType = 'Greater'
    $condition.value = 1
    Set-SocketDestination $waitRoute.Data.outputSockets[0] 4014 1
    $routeTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 562 } | Select-Object -First 1
    $route = Copy-TowerStagingNode $routeTemplate 4014 911400
    $condition = $route.Data.questNode.Data.condition.Data.type.Data
    $condition.factName = 'phe_tower_stage_route'
    $condition.comparisonType = 'Equal'
    $condition.value = 2
    Set-SocketDestination $route.Data.outputSockets[0] 4007 1
    Set-SocketDestination $route.Data.outputSockets[1] 4015 1

    # If the current pose blocks only the kiss, offer one small native walk
    # towards V. Readiness also runs in parallel so a stalled optional move
    # can be cut and the spoken reply can still use a stable conversation pose.
    $stepRoute = Copy-TowerStagingNode $route 4015 911500
    $stepRoute.Data.questNode.Data.condition.Data.type.Data.value = 4
    $stepStart = $stepRoute.Data.outputSockets[0] | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    Set-SocketDestination $stepStart 4016 1
    Set-SocketDestination $stepRoute.Data.outputSockets[0] 4007 1
    $stepRoute.Data.outputSockets[0].destinations += $stepStart.destinations[0]
    Set-SocketDestination $stepRoute.Data.outputSockets[1] 4003 1
    $shortMove = Copy-TowerStagingNode $move 4016 911600
    # Matches PHETowerArrival.KissStepDistance.
    $shortMove.Data.questNode.Data.nodeParams.Data.desiredDistanceFromTarget = 0.85
    Set-SocketDestination $shortMove.Data.outputSockets[0] 4017 1
    $stepMoved = Copy-TowerStagingNode $moved 4017 911700

    # Cancel the losing branches before leaving staging. The CutDestination
    # input is ordinal zero in these native scnQuestNode mappings; their normal
    # In input is ordinal one. No foreign section or AI command is cancelled.
    $cutTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 2016 } | Select-Object -First 1
    $success = Copy-TowerStagingNode $cutTemplate 4008 910800
    Set-SocketDestination $success.Data.outputSockets[0] 4009 1
    $success.Data.outputSockets[1].destinations = @()
    foreach ($id in @(4004, 4005, 4016)) {
        $socket = $success.Data.outputSockets[1] | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
        Set-SocketDestination $socket $id
        $success.Data.outputSockets[1].destinations += $socket.destinations[0]
    }
    $completed = Copy-TowerStagingNode $writeTemplate 4009 910900
    $mutation = $completed.Data.questNode.Data.type.Data
    $mutation.factName = 'phe_tower_stage_completed_count'
    $mutation.setExactValue = 0
    $mutation.value = 1
    Set-SocketDestination $completed.Data.outputSockets[0] 593
    $retry = Copy-TowerStagingNode $cutTemplate 4010 911000
    Set-SocketDestination $retry.Data.outputSockets[0] 4011
    $retry.Data.outputSockets[1].destinations = @()
    foreach ($id in @(4003, 4004, 4005, 4007, 4013, 4016)) {
        $socket = $retry.Data.outputSockets[1] | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
        Set-SocketDestination $socket $id
        $retry.Data.outputSockets[1].destinations += $socket.destinations[0]
    }
    $endTemplate = $nodes | Where-Object { $_.Data.nodeId.id -eq 238 } | Select-Object -First 1
    $end = Copy-TowerStagingNode $endTemplate 4011 911100
    return @($acquire, $hub, $move, $abort, $timer, $moved, $ready, $success, $completed, $retry, $end,
             $requestRoute, $waitRoute, $route, $stepRoute, $shortMove, $stepMoved)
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

function Set-TowerKissCamera($sceneRoot, $kissSection) {
    $nativeClip = 'synced__sq027_09_new_camp_wakeup__player_kisses_panam__01_man_player_1'
    $cameraClip = 'phe_kiss_player'
    $playerEvent = @($kissSection.events | Where-Object {
        $_.Data.'$type' -eq 'scnPlaySkAnimEvent' -and $_.Data.performer.id -eq 2049 -and
        $_.Data.animName.Data.unk1[0].'$value' -eq $nativeClip
    })
    $player = @($sceneRoot.playerActors | Where-Object { $_.actorId.id -eq 8 })
    $references = $sceneRoot.resouresReferences
    $originalCount = $references.cinematicAnimSets.Count
    if ($playerEvent.Count -ne 1 -or $player.Count -ne 1 -or $originalCount -ne $references.cinematicAnimNames.Count) {
        throw 'The Tower kiss player animation contract changed.'
    }
    $original = @($player[0].bodyCinematicAnimSets | Where-Object {
        $references.cinematicAnimSets[$_.id].asyncAnimSet.DepotPath.'$value' -like '*synced__sq027_09_new_camp_wakeup__player_male.anims' -and
        $references.cinematicAnimNames[$_.id].animationNames.'$value' -contains $nativeClip
    })
    if ($original.Count -ne 1) { throw 'The native synchronized player set changed.' }

    # Use the existing corrected camera for this exact male V performance.
    # Append the reference so all other native animation indices stay intact.
    $binding = $references.cinematicAnimSets[$original[0].id] | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
    $binding.asyncAnimSet.DepotPath.'$value' = 'panam_happy_ending\animations\phe_kiss_player.anims'
    $references.cinematicAnimSets += $binding
    $references.cinematicAnimNames += [pscustomobject]@{
        '$type' = 'scnAnimSetAnimNames'
        animationNames = @([pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = $cameraClip })
    }
    $player[0].bodyCinematicAnimSets += [pscustomobject]@{ '$type' = 'scnCinematicAnimSetSRRefId'; id = $originalCount }
    $playerEvent[0].Data.animName.Data.unk1[0].'$value' = $cameraClip
    $playerEvent[0].Data.cameraParallaxSpace = 'Trajectory'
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
}, [pscustomobject]@{
    '$type' = 'scnExitPoint'
    name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'phe_tower_reunion_retry' }
    nodeId = [pscustomobject]@{ '$type' = 'scnNodeId'; id = 4011 }
})

$start = Get-SceneNode 702
$reconciliation = Get-SceneNode 593
$choice = Get-SceneNode 596
$kiss = Get-SceneNode 600
$noKiss = Get-SceneNode 598
$noKissExit = Get-SceneNode 1256
$cameraReset = Get-SceneNode 1495
Set-TowerKissPlayerOrigin $kiss
Set-TowerKissCamera $root $kiss
# The native dialogue section runs in parallel with the paired animation.
# Its slow eyelid effect blacks out the view at contact even with a clear lens.
$kissDialogue = Get-SceneNode 2416
$blink = @($kissDialogue.events | Where-Object {
    $_.Data.'$type' -eq 'scneventsVFXEvent' -and $_.Data.performerId.id -eq 2049 -and
    $_.Data.action -eq 'Play' -and $_.Data.effectEntry.effectName.'$value' -eq 'blink_slow'
})
if ($blink.Count -ne 1) { throw 'The native Tower kiss blink event changed.' }
$kissDialogue.events = @($kissDialogue.events | Where-Object { $_.Data.id.id -ne $blink[0].Data.id.id })

# The Tower phone thread already explains the surgery and coma. Enter the
# native voiced reassurance section directly: Panam promises that she and the
# Aldecaldos will help V, then V can answer with a kiss or a spoken thanks.
# This section owns Panam's facial, look-at, idle, and body animation events;
# keeping it intact is what turns the encounter into a performed scene instead
# of a static interaction prompt.
if ($nodes | Where-Object { $_.Data.nodeId.id -in 4000..4014 }) {
    throw 'The Tower staging node ids overlap the native scene.'
}
$entryReceipt = New-TowerEntryReceipt
$stagingNodes = New-TowerStagingNodes
$armsCheck = Copy-TowerStagingNode $entryReceipt 4018 911800
$armsCheck.Data.questNode.Data.type.Data.factName = 'phe_tower_kiss_arms_check'
$armsCheck.Data.questNode.Data.type.Data.setExactValue = 1
$armsCheckEnd = Copy-TowerStagingNode $armsCheck 4019 911900
$armsCheckEnd.Data.questNode.Data.type.Data.value = 0
$nodes += @($entryReceipt) + $stagingNodes + @($armsCheck, $armsCheckEnd)
$root.sceneGraph.Data.graph = $nodes
Set-SocketDestination $start.outputSockets[0] 4001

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
# Open the arms check only on the selected kiss, then run the native camera
# preparation and synchronized performance without blocking on equipment.
Set-SocketDestination $kissChoiceOut 1493 1
Set-SocketDestination (Get-SceneNode 1493).outputSockets[0] 4018 1
Set-SocketDestination $armsCheck.Data.outputSockets[0] 2422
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
Set-SocketDestination $cameraReset.outputSockets[0] 4019 1
Set-SocketDestination $armsCheckEnd.Data.outputSockets[0] 238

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
