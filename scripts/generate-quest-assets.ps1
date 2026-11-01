#Requires -Version 7
[CmdletBinding()]
param()

# Any failing step stops the build, so a later step can never run on stale output.
$ErrorActionPreference = 'Stop'

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$projectDirectory = Join-Path $workspaceRoot "panam-happy-ending"
$template = Join-Path $projectDirectory "source\templates\sun_route_coordinator.questphase.json"
$destinationDirectory = Join-Path $projectDirectory "source\archive\panam_happy_ending\quest"
$destination = Join-Path $destinationDirectory "sun_route_coordinator.questphase"
$towerTemplate = Join-Path $projectDirectory "_build\tower-route\tower_route_coordinator.questphase.json"
$towerDestination = Join-Path $destinationDirectory "tower_route_coordinator.questphase"
$towerReunionTemplate = Join-Path $projectDirectory "_build\tower-reunion\tower_reunion_quest.questphase.json"
$towerReunionDestination = Join-Path $destinationDirectory "tower_reunion_quest.questphase"
$towerArrivalTemplate = Join-Path $projectDirectory "_build\tower-arrival\tower_reunion_arrival.questphase.json"
$towerArrivalDestination = Join-Path $destinationDirectory "tower_reunion_arrival.questphase"
$towerSceneTemplate = Join-Path $projectDirectory "_build\tower-scene-phase\tower_reunion_scene.questphase.json"
$towerSceneDestination = Join-Path $destinationDirectory "tower_reunion_scene.questphase"
$journalTemplate = Join-Path $projectDirectory "source\templates\panam_happy_ending.journal.json"
$journalDirectory = Join-Path $projectDirectory "source\archive\panam_happy_ending\journal"
$journalDestination = Join-Path $journalDirectory "panam_happy_ending.journal"
$localizationSource = Join-Path $projectDirectory "source\templates\panam_happy_ending.en-us.json"
$localizationTemplate = Join-Path $projectDirectory "_build\localization\panam_happy_ending.json.json"
$localizationDirectory = Join-Path $projectDirectory "source\archive\panam_happy_ending\localization\en-us"
$localizationDestination = Join-Path $localizationDirectory "panam_happy_ending.json"
$commitmentSceneTemplate = Join-Path $projectDirectory "_build\commitment-scene-phase\commitment_scene.questphase.json"
$commitmentSceneDestination = Join-Path $destinationDirectory "commitment_scene.questphase"
$epilogueSource = Join-Path $projectDirectory "source\epilogue\epilogue.json"
$epilogueGenerator = Join-Path $PSScriptRoot "build-epilogue-journal.py"
$journalMerged = Join-Path $projectDirectory "_build\journal\panam_happy_ending.journal.json"
$localizationMerged = Join-Path $projectDirectory "_build\journal\panam_happy_ending.en-us.json"
$wkit = Join-Path $PSScriptRoot "wkit.ps1"

if (-not (Test-Path -LiteralPath $template)) {
    throw "Quest template is missing: $template"
}

New-Item -ItemType Directory -Force -Path $destinationDirectory | Out-Null
& $wkit cr2w $template --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $destination)) {
    throw "WolvenKit could not build the Sun route coordinator quest phase."
}

$towerJson = Get-Content -LiteralPath $template -Raw
foreach ($required in @('sun_route_coordinator', 'phe_route_selected', 'q203_done', 'phe_sun_epilogue_ready', 'phe_sun_reconciliation', 'phe_sun_message_01', 'phe_sun_message_choice', 'phe_sun_message_choice_yes', 'phe_sun_message_reply')) {
    if (-not $towerJson.Contains($required)) {
        throw "The Tower coordinator template is missing its expected token: $required"
    }
}

$towerJson = $towerJson.Replace('sun_route_coordinator', 'tower_route_coordinator')
$towerJson = $towerJson.Replace('phe_route_selected', 'q307_done')
$towerJson = $towerJson.Replace('q203_done', 'sq027_panam_lover')
$towerJson = $towerJson.Replace('phe_sun_epilogue_ready', 'phe_tower_followup_ready')
$towerJson = $towerJson.Replace('phe_sun_reconciliation', 'phe_tower_reconciliation')
$towerJson = $towerJson.Replace('phe_sun_message_01', 'phe_tower_message_01')
$towerJson = $towerJson.Replace('phe_sun_message_choice_yes', 'phe_tower_message_choice_yes')
$towerJson = $towerJson.Replace('phe_sun_message_choice', 'phe_tower_message_choice')
$towerJson = $towerJson.Replace('phe_sun_message_reply', 'phe_tower_message_reply')
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $towerTemplate) | Out-Null
Set-Content -LiteralPath $towerTemplate -Value $towerJson -NoNewline -Encoding utf8

& $wkit cr2w $towerTemplate --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $towerDestination)) {
    throw "WolvenKit could not build the Tower route coordinator quest phase."
}

$towerReunion = Get-Content -LiteralPath $template -Raw | ConvertFrom-Json -Depth 100
$towerReunion.Header.ArchiveFileName = 'panam_happy_ending\quest\tower_reunion_quest.questphase'
$reunionNodes = $towerReunion.Data.RootChunk.graph.Data.nodes

($reunionNodes | Where-Object { $_.Data.id -eq 1 }).Data.condition.Data.type.Data.factName = 'phe_panam_reconciled'
($reunionNodes | Where-Object { $_.Data.id -eq 2 }).Data.condition.Data.type.Data.factName = 'phe_tower_followup_ready'
($reunionNodes | Where-Object { $_.Data.id -eq 3 }).Data.type.Data.factName = 'phe_tower_reunion_started'

$questNode = ($reunionNodes | Where-Object { $_.Data.id -eq 4 }).Data.type.Data.path.Data
$questNode.className.'$value' = 'gameJournalQuest'
$questNode.fileEntryIndex = 3
$questNode.realPath = 'quests/main_quest/prologue/phe_tower_reunion'

$phaseNode = ($reunionNodes | Where-Object { $_.Data.id -eq 5 }).Data.type.Data.path.Data
$phaseNode.className.'$value' = 'gameJournalQuestPhase'
$phaseNode.fileEntryIndex = 3
$phaseNode.realPath = 'quests/main_quest/prologue/phe_tower_reunion/meet_panam'

$gateNode = ($reunionNodes | Where-Object { $_.Data.id -eq 6 }).Data
$gateNode.condition = [pscustomobject]@{
    HandleId = '43'
    Data = [pscustomobject]@{
        '$type' = 'questFactsDBCondition'
        type = [pscustomobject]@{
            HandleId = '44'
            Data = [pscustomobject]@{
                '$type' = 'questVarComparison_ConditionType'
                comparisonType = 'Greater'
                factName = 'phe_tower_reunion_started'
                value = 0
            }
        }
    }
}

$objectiveNode = ($reunionNodes | Where-Object { $_.Data.id -eq 7 }).Data.type.Data.path.Data
$objectiveNode.className.'$value' = 'gameJournalQuestObjective'
$objectiveNode.fileEntryIndex = 3
$objectiveNode.realPath = 'quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp'
($reunionNodes | Where-Object { $_.Data.id -eq 8 }).Data.type.Data.factName = 'phe_tower_reunion_objective_active'

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $towerReunionTemplate) | Out-Null
$towerReunion | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $towerReunionTemplate -Encoding utf8
& $wkit cr2w $towerReunionTemplate --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $towerReunionDestination)) {
    throw "WolvenKit could not build the Tower reunion quest phase."
}

$towerArrival = Get-Content -LiteralPath $template -Raw | ConvertFrom-Json -Depth 100
$towerArrival.Header.ArchiveFileName = 'panam_happy_ending\quest\tower_reunion_arrival.questphase'
$arrivalNodes = $towerArrival.Data.RootChunk.graph.Data.nodes
($arrivalNodes | Where-Object { $_.Data.id -eq 1 }).Data.condition.Data.type.Data.factName = 'phe_tower_reunion_objective_active'
# The route coordinator already enforces the romance requirement. Rechecking
# the vanilla romance fact here made mid-session activation order-dependent.
($arrivalNodes | Where-Object { $_.Data.id -eq 2 }).Data.condition.Data.type.Data.factName = 'phe_tower_reunion_started'
($arrivalNodes | Where-Object { $_.Data.id -eq 3 }).Data.type.Data.factName = 'phe_tower_reunion_arrival_watch'

$arrivalObjective = ($arrivalNodes | Where-Object { $_.Data.id -eq 4 }).Data.type.Data.path.Data
$arrivalObjective.className.'$value' = 'gameJournalQuestObjective'
$arrivalObjective.fileEntryIndex = 3
$arrivalObjective.realPath = 'quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp'

$arrivalMarker = ($arrivalNodes | Where-Object { $_.Data.id -eq 5 }).Data.type.Data.path.Data
$arrivalMarker.className.'$value' = 'gameJournalQuestMapPin'
$arrivalMarker.fileEntryIndex = 3
$arrivalMarker.realPath = 'quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp/phe_tower_camp_marker'

$arrivalGate = ($arrivalNodes | Where-Object { $_.Data.id -eq 6 }).Data
$arrivalGate.condition = [pscustomobject]@{
    HandleId = '4301'
    Data = [pscustomobject]@{
        '$type' = 'questDistanceCondition'
        type = [pscustomobject]@{
            HandleId = '4302'
            Data = [pscustomobject]@{
                '$type' = 'questDistanceComparison_ConditionType'
                comparisonType = 'LessOrEqual'
                distanceDefinition1 = [pscustomobject]@{
                    HandleId = '4303'
                    Data = [pscustomobject]@{
                        '$type' = 'questObjectDistance'
                        entityRef = [pscustomobject]@{
                            HandleId = '4304'
                            Data = [pscustomobject]@{
                                '$type' = 'questUniversalRef'
                                entityReference = [pscustomobject]@{
                                    '$type' = 'gameEntityReference'
                                    dynamicEntityUniqueName = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
                                    names = @()
                                    reference = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'uint64'; '$value' = '0' }
                                    sceneActorContextName = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
                                    slotName = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
                                    type = 'EntityRef'
                                }
                                mainPlayerObject = 0
                                refLocalPlayer = 1
                            }
                        }
                        nodeRef2 = [pscustomobject]@{
                            '$type' = 'gameEntityReference'
                            dynamicEntityUniqueName = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
                            names = @()
                            reference = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'string'; '$value' = '#sq027_09_sm_new_camp_wakeup' }
                            sceneActorContextName = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
                            slotName = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
                            type = 'EntityRef'
                        }
                    }
                }
                distanceDefinition2 = [pscustomobject]@{
                    HandleId = '4305'
                    Data = [pscustomobject]@{
                        '$type' = 'questValueDistance'
                        # Do not start the scene at the camp perimeter. At 35 m
                        # the voiced lines and Panam's opening gestures could
                        # finish before the player reached the tent, leaving
                        # only a late choice prompt or an apparently idle NPC.
                        distanceValue = 3.5
                    }
                }
            }
        }
    }
}

$arrivalMarkerOff = ($arrivalNodes | Where-Object { $_.Data.id -eq 7 }).Data.type.Data.path.Data
$arrivalMarkerOff.className.'$value' = 'gameJournalQuestMapPin'
$arrivalMarkerOff.fileEntryIndex = 3
$arrivalMarkerOff.realPath = 'quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp/phe_tower_camp_marker'
$arrivalGate.sockets | Where-Object { $_.Data.name.'$value' -eq 'Out' } | ForEach-Object {
    $_.Data.connections[0].Data.destination.Data.name.'$value' = 'Inactive'
}
($arrivalNodes | Where-Object { $_.Data.id -eq 8 }).Data.type.Data.factName = 'phe_tower_reunion_arrived'

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $towerArrivalTemplate) | Out-Null
$towerArrival | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $towerArrivalTemplate -Encoding utf8
& $wkit cr2w $towerArrivalTemplate --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $towerArrivalDestination)) {
    throw "WolvenKit could not build the Tower reunion arrival phase."
}

$towerScene = Get-Content -LiteralPath $template -Raw | ConvertFrom-Json -Depth 100
$towerScene.Header.ArchiveFileName = 'panam_happy_ending\quest\tower_reunion_scene.questphase'
$sceneNodes = $towerScene.Data.RootChunk.graph.Data.nodes
($sceneNodes | Where-Object { $_.Data.id -eq 1 }).Data.condition.Data.type.Data.factName = 'phe_tower_reunion_arrived'
# Use the mod-owned quest state here as well. Production romance eligibility is
# decided once, upstream, instead of creating a second runtime race.
($sceneNodes | Where-Object { $_.Data.id -eq 2 }).Data.condition.Data.type.Data.factName = 'phe_tower_reunion_started'
($sceneNodes | Where-Object { $_.Data.id -eq 3 }).Data.type.Data.factName = 'phe_epilogue_active'

$sceneNode = ($sceneNodes | Where-Object { $_.Data.id -eq 4 }).Data
$sceneSockets = @($sceneNode.sockets[0], $sceneNode.sockets[1], $sceneNode.sockets[3])
($sceneNodes | Where-Object { $_.Data.id -eq 3 }).Data.sockets | Where-Object { $_.Data.name.'$value' -eq 'Out' } | ForEach-Object {
    $_.Data.connections[0].Data.destination.Data.name.'$value' = 'phe_tower_reunion_in'
}
$sceneSockets[2].Data.name.'$value' = 'phe_tower_reunion_out'
$sceneSockets += [pscustomobject]@{
    HandleId = '66'
    Data = [pscustomobject]@{ '$type' = 'questSocketDefinition'; connections = @(); name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'Default INT' }; type = 'Output' }
}
$sceneSockets += [pscustomobject]@{
    HandleId = '67'
    Data = [pscustomobject]@{ '$type' = 'questSocketDefinition'; connections = @(); name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'Default RET' }; type = 'Output' }
}
$sceneSockets += [pscustomobject]@{
    HandleId = '68'
    Data = [pscustomobject]@{ '$type' = 'questSocketDefinition'; connections = @(); name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'Prefetch' }; type = 'Input' }
}
$sceneNode.PSObject.Properties.Remove('condition')
$sceneNode.PSObject.Properties.Remove('type')
$sceneNode.'$type' = 'questSceneNodeDefinition'
$sceneNode | Add-Member -NotePropertyName interruptionOperations -NotePropertyValue @() -Force
$sceneNode | Add-Member -NotePropertyName notAllowedToBeFrozen -NotePropertyValue 0 -Force
$sceneNode | Add-Member -NotePropertyName reapplyInterruptionOperationsAfterGameLoad -NotePropertyValue 0 -Force
$sceneNode | Add-Member -NotePropertyName sceneFile -NotePropertyValue ([pscustomobject]@{
    DepotPath = [pscustomobject]@{ '$type' = 'ResourcePath'; '$storage' = 'string'; '$value' = 'panam_happy_ending\scenes\tower_reunion.scene' }
    Flags = 'Soft'
}) -Force
$sceneNode | Add-Member -NotePropertyName sceneLocation -NotePropertyValue ([pscustomobject]@{
    '$type' = 'scnWorldMarker'
    nodeRef = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'string'; '$value' = '#sq027_09_sm_new_camp_wakeup' }
    tag = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'None' }
    type = 'NodeRef'
}) -Force
$sceneNode.sockets = $sceneSockets
$sceneNode | Add-Member -NotePropertyName syncToMusic -NotePropertyValue 0 -Force

$sceneObjective = ($sceneNodes | Where-Object { $_.Data.id -eq 5 }).Data.type.Data.path.Data
$sceneObjective.className.'$value' = 'gameJournalQuestObjective'
$sceneObjective.fileEntryIndex = 3
$sceneObjective.realPath = 'quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp'
$sceneSockets[2].Data.connections[0].Data.destination.Data.name.'$value' = 'Succeeded'

$cleanupNode = ($sceneNodes | Where-Object { $_.Data.id -eq 6 }).Data
$cleanupSockets = $cleanupNode.sockets
$cleanupNode.condition = $null
$cleanupNode.PSObject.Properties.Remove('condition')
$cleanupNode.'$type' = 'questFactsDBManagerNodeDefinition'
$cleanupNode | Add-Member -NotePropertyName type -NotePropertyValue ([pscustomobject]@{
    HandleId = '43'
    Data = [pscustomobject]@{ '$type' = 'questSetVar_NodeType'; factName = 'phe_epilogue_active'; setExactValue = 1; value = 0 }
}) -Force
$cleanupNode.sockets = $cleanupSockets

$sceneQuest = ($sceneNodes | Where-Object { $_.Data.id -eq 7 }).Data.type.Data.path.Data
$sceneQuest.className.'$value' = 'gameJournalQuest'
$sceneQuest.fileEntryIndex = 3
$sceneQuest.realPath = 'quests/main_quest/prologue/phe_tower_reunion'
$cleanupNode.sockets | Where-Object { $_.Data.name.'$value' -eq 'Out' } | ForEach-Object {
    $_.Data.connections[0].Data.destination.Data.name.'$value' = 'Succeeded'
}
($sceneNodes | Where-Object { $_.Data.id -eq 8 }).Data.type.Data.factName = 'phe_tower_reunion_scene_done'

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $towerSceneTemplate) | Out-Null
$towerScene | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $towerSceneTemplate -Encoding utf8
& $wkit cr2w $towerSceneTemplate --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $towerSceneDestination)) {
    throw "WolvenKit could not build the Tower reunion scene phase."
}

# The commitment scene phase is the Tower scene phase with its own gate, scene, journal entries
# and completion fact. PHEEpilogue.reds sets phe_commitment_ready when V reaches the spot.
$commitmentJson = Get-Content -LiteralPath $towerSceneTemplate -Raw
$commitmentReplacements = [ordered]@{
    'panam_happy_ending\\quest\\tower_reunion_scene.questphase' = 'panam_happy_ending\\quest\\commitment_scene.questphase'
    'panam_happy_ending\\scenes\\tower_reunion.scene' = 'panam_happy_ending\\scenes\\commitment.scene'
    'quests/main_quest/prologue/phe_tower_reunion/meet_panam/meet_panam_at_camp' = 'quests/main_quest/prologue/phe_open_road/epilogue/meet_panam_quiet'
    'quests/main_quest/prologue/phe_tower_reunion' = 'quests/main_quest/prologue/phe_open_road'
    'phe_tower_reunion_scene_done' = 'phe_commitment_scene_done'
    'phe_tower_reunion_arrived' = 'phe_commitment_ready'
    'phe_tower_reunion_started' = 'phe_commitment_ready'
    'phe_tower_reunion_in' = 'phe_commitment_in'
    'phe_tower_reunion_out' = 'phe_commitment_out'
    # The commitment scene plays at the native quiet-place marker on the cliff, where its animations belong.
    '#sq027_09_sm_new_camp_wakeup' = '#q114_05_sm_quiet_place'
}
foreach ($pair in $commitmentReplacements.GetEnumerator()) {
    if (-not $commitmentJson.Contains($pair.Key)) {
        throw "The Tower scene phase no longer contains '$($pair.Key)', so the commitment phase cannot be derived from it."
    }
    $commitmentJson = $commitmentJson.Replace($pair.Key, $pair.Value)
}
if ($commitmentJson -match 'tower_reunion') {
    throw 'The commitment scene phase still refers to the Tower reunion.'
}
# The quiet-place marker belongs to the q114 world part #q114_pr_no_01_community, which the game
# only loads while a phase that lists it in phasePrefabs runs (q114_01_main_nomad_camp in the
# original quest). Without it the marker does not exist and the scene never spawns Panam, as seen
# twice in game on 1 November 2026. So the scene runs in a nested phase that lists this world part
# and is only entered after the gate, so the q114 part is not loaded before the cliff step. One
# exception: after the manual EpilogueFallback() the entered scene stays pending, so the part stays
# loaded for the rest of that playthrough. The nested phase is the same graph: its gates pass at
# once, because phe_commitment_ready is already set when it starts, and its journal and fact steps
# repeat the parent's idempotently. Its output is NonTerminating like the original q114 party
# phase's Out1, so the parent continues through Out1 instead of the whole quest ending there.
$innerPhaseTemplate = Join-Path (Split-Path -Parent $commitmentSceneTemplate) 'commitment_quiet_place.questphase.json'
$innerPhaseDestination = Join-Path $destinationDirectory 'commitment_quiet_place.questphase'
$innerPhase = $commitmentJson | ConvertFrom-Json -Depth 100
$innerPhase.Header.ArchiveFileName = 'panam_happy_ending\quest\commitment_quiet_place.questphase'
$innerPhase.Data.RootChunk.phasePrefabs = @([pscustomobject]@{
    '$type' = 'questQuestPrefabEntry'
    prefabNodeRef = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'string'; '$value' = '#q114_pr_no_01_community' }
})
$innerOutput = ($innerPhase.Data.RootChunk.graph.Data.nodes | Where-Object { $_.Data.'$type' -eq 'questOutputNodeDefinition' }).Data
if (@($innerOutput).Count -ne 1 -or $innerOutput.socketName.'$value' -ne 'Out1') {
    throw 'The commitment phase no longer has exactly one output named Out1.'
}
$innerOutput.type = 'NonTerminating'

$outerPhase = $commitmentJson | ConvertFrom-Json -Depth 100
$phaseNode = ($outerPhase.Data.RootChunk.graph.Data.nodes | Where-Object { $_.Data.id -eq 4 }).Data
if ($phaseNode.'$type' -ne 'questSceneNodeDefinition') {
    throw 'Node 4 of the commitment phase is no longer its scene node.'
}
$phaseSockets = @($phaseNode.sockets | Where-Object { -not ($_.Data -and $_.Data.name.'$value' -in @('Default INT', 'Default RET', 'Prefetch')) })
foreach ($property in @('interruptionOperations', 'notAllowedToBeFrozen', 'reapplyInterruptionOperationsAfterGameLoad', 'sceneFile', 'sceneLocation', 'syncToMusic')) {
    $phaseNode.PSObject.Properties.Remove($property)
}
$phaseNode.'$type' = 'questPhaseNodeDefinition'
$phaseNode | Add-Member -NotePropertyName phaseGraph -NotePropertyValue $null -Force
$phaseNode | Add-Member -NotePropertyName phaseInstancePrefabs -NotePropertyValue @() -Force
$phaseNode | Add-Member -NotePropertyName phaseResource -NotePropertyValue ([pscustomobject]@{
    DepotPath = [pscustomobject]@{ '$type' = 'ResourcePath'; '$storage' = 'string'; '$value' = 'panam_happy_ending\quest\commitment_quiet_place.questphase' }
    Flags = 'Soft'
}) -Force
$phaseNode | Add-Member -NotePropertyName saveLock -NotePropertyValue 0 -Force
$phaseNode.sockets = $phaseSockets
# The nested phase already notifies when it completes the objective and the quest, so the
# parent's repeat of those journal steps stays silent.
foreach ($journalId in @(5, 7)) {
    $journalType = ($outerPhase.Data.RootChunk.graph.Data.nodes | Where-Object { $_.Data.id -eq $journalId }).Data.type.Data
    if (-not $journalType -or $null -eq $journalType.PSObject.Properties['sendNotification']) {
        throw "Journal step $journalId of the commitment phase has no notification flag."
    }
    $journalType.sendNotification = 0
}
# The phase node's sockets carry the nested phase's input and output names. Each scene socket
# name is defined exactly once in the JSON (the connections refer to it by handle), which is
# checked so the rename can never touch anything else.
$outerJson = $outerPhase | ConvertTo-Json -Depth 100
foreach ($pair in @(@('"phe_commitment_in"', '"In1"'), @('"phe_commitment_out"', '"Out1"'))) {
    if (([regex]::Matches($outerJson, [regex]::Escape($pair[0]))).Count -ne 1) {
        throw "The commitment phase must name the socket $($pair[0]) exactly once."
    }
    $outerJson = $outerJson.Replace($pair[0], $pair[1])
}

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $commitmentSceneTemplate) | Out-Null
Set-Content -LiteralPath $commitmentSceneTemplate -Value $outerJson -Encoding utf8
Set-Content -LiteralPath $innerPhaseTemplate -Value ($innerPhase | ConvertTo-Json -Depth 100) -Encoding utf8
foreach ($pair in @(@($commitmentSceneTemplate, $commitmentSceneDestination), @($innerPhaseTemplate, $innerPhaseDestination))) {
    & $wkit cr2w $pair[0] --deserialize --outpath $destinationDirectory --verbosity Minimal
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $pair[1])) {
        throw "WolvenKit could not build the commitment phase $($pair[1])."
    }
}

# The epilogue journal entries and texts are generated from source\epilogue\epilogue.json and
# merged into the journal and localization templates. Old merged files are removed first, so a
# failed or missing Python can never leave a stale journal behind for the build to pick up.
foreach ($merged in @($journalMerged, $localizationMerged)) {
    if (Test-Path -LiteralPath $merged) {
        Remove-Item -LiteralPath $merged -Force
    }
}
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw 'Python is not available on PATH, so the epilogue journal entries cannot be generated.'
}
& python -I $epilogueGenerator $journalTemplate $localizationSource $epilogueSource $journalMerged $localizationMerged
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $journalMerged) -or -not (Test-Path -LiteralPath $localizationMerged)) {
    throw 'The epilogue journal and text entries could not be generated.'
}
$journalTemplate = $journalMerged
$localizationSource = $localizationMerged

foreach ($path in @($journalTemplate, $localizationSource)) {
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Message resource template is missing: $path"
    }
}

New-Item -ItemType Directory -Force -Path $journalDirectory, $localizationDirectory, (Split-Path -Parent $localizationTemplate) | Out-Null
& $wkit cr2w $journalTemplate --deserialize --outpath $journalDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $journalDestination)) {
    throw "WolvenKit could not build the Panam Happy Ending journal resource."
}

Copy-Item -LiteralPath $localizationSource -Destination $localizationTemplate -Force
& $wkit cr2w $localizationTemplate --deserialize --outpath $localizationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $localizationDestination)) {
    throw "WolvenKit could not build the English Panam Happy Ending localization resource."
}

Write-Output "Generated quest asset: $destination"
Write-Output "Generated quest asset: $towerDestination"
Write-Output "Generated quest asset: $towerReunionDestination"
Write-Output "Generated quest asset: $towerArrivalDestination"
Write-Output "Generated quest asset: $towerSceneDestination"
Write-Output "Generated quest asset: $commitmentSceneDestination"
Write-Output "Generated journal asset: $journalDestination"
Write-Output "Generated localization asset: $localizationDestination"
