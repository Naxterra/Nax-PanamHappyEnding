#Requires -Version 7
[CmdletBinding()]
param()

# Any failing step stops the build, so a later step can never run on stale output.
$ErrorActionPreference = 'Stop'

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$projectDirectory = Join-Path $workspaceRoot "panam-happy-ending"
$template = Join-Path $projectDirectory "source\templates\sun_route_coordinator.questphase.json"
$destinationDirectory = Join-Path $projectDirectory "source\archive\panam_happy_ending\quest"
# The Sun ending stays vanilla (decided on 2 November 2026), so the Sun coordinator is no longer
# shipped. It is still built from its template into _build, because the Tower coordinator is
# generated from the same template and this proves the template converts.
$sunBuildDirectory = Join-Path $projectDirectory "_build\sun-route"
$destination = Join-Path $sunBuildDirectory "sun_route_coordinator.questphase"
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
$epilogueSource = Join-Path $projectDirectory "source\epilogue\epilogue.json"
$epilogueGenerator = Join-Path $PSScriptRoot "build-epilogue-journal.py"
$journalMerged = Join-Path $projectDirectory "_build\journal\panam_happy_ending.journal.json"
$localizationMerged = Join-Path $projectDirectory "_build\journal\panam_happy_ending.en-us.json"
$wkit = Join-Path $PSScriptRoot "wkit.ps1"

if (-not (Test-Path -LiteralPath $template)) {
    throw "Quest template is missing: $template"
}

New-Item -ItemType Directory -Force -Path $destinationDirectory | Out-Null
New-Item -ItemType Directory -Force -Path $sunBuildDirectory | Out-Null
& $wkit cr2w $template --deserialize --outpath $sunBuildDirectory --verbosity Minimal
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
$towerJson = $towerJson.Replace('phe_route_selected', 'phe_tower_continue')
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
# Only the guarded script arrival can open this gate. A second native distance
# condition could bypass the on-foot, combat, workspot and stable-dwell checks.
$arrivalGate.condition = [pscustomobject]@{
    HandleId = '4301'
    Data = [pscustomobject]@{
        '$type' = 'questFactsDBCondition'
        type = [pscustomobject]@{
            HandleId = '4302'
            Data = [pscustomobject]@{
                '$type' = 'questVarComparison_ConditionType'
                comparisonType = 'Greater'
                factName = 'phe_tower_reunion_arrived'
                value = 0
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
$sceneSockets += [pscustomobject]@{
    HandleId = '69'
    Data = [pscustomobject]@{ '$type' = 'questSocketDefinition'; connections = @(); name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'phe_tower_reunion_retry' }; type = 'Output' }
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

# INT suspends the native scene; RET resumes the SAME scene. They must never
# launch a replacement or grant completion. Mirror only this mod's overlap lock.
function New-TowerInterruptionLock([int] $id, [int] $baseHandle, [int] $value, $socket,
                                   [string] $factName = 'phe_epilogue_active', [int] $setExactValue = 1) {
    $inputHandle = [string]($baseHandle + 1)
    $connectionHandle = [string]($baseHandle + 2)
    $socket.Data.connections = @([pscustomobject]@{
        HandleId = $connectionHandle
        Data = [pscustomobject]@{
            '$type' = 'graphGraphConnectionDefinition'
            destination = [pscustomobject]@{
                HandleId = $inputHandle
                Data = [pscustomobject]@{
                    '$type' = 'questSocketDefinition'
                    connections = @([pscustomobject]@{ HandleRefId = $connectionHandle })
                    name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'In' }
                    type = 'Input'
                }
            }
            source = [pscustomobject]@{ HandleRefId = $socket.HandleId }
        }
    })
    return [pscustomobject]@{
        HandleId = [string]$baseHandle
        Data = [pscustomobject]@{
            '$type' = 'questFactsDBManagerNodeDefinition'
            id = $id
            type = [pscustomobject]@{
                HandleId = [string]($baseHandle + 3)
                Data = [pscustomobject]@{ '$type' = 'questSetVar_NodeType'; factName = $factName; setExactValue = $setExactValue; value = $value }
            }
            sockets = @(
                [pscustomobject]@{ HandleRefId = $inputHandle },
                [pscustomobject]@{
                    HandleId = [string]($baseHandle + 4)
                    Data = [pscustomobject]@{
                        '$type' = 'questSocketDefinition'; connections = @()
                        name = [pscustomobject]@{ '$type' = 'CName'; '$storage' = 'string'; '$value' = 'Out' }; type = 'Output'
                    }
                }
            )
        }
    }
}
$interruptLock = New-TowerInterruptionLock 10 4400 0 $sceneSockets[3]
$returnLock = New-TowerInterruptionLock 11 4410 1 $sceneSockets[4]
# Cumulative receipts distinguish never-entered, interrupted and returned scenes.
# Their leaf paths neither finish nor restart the pending native scene.
$interruptReceipt = New-TowerInterruptionLock 12 4420 1 $interruptLock.Data.sockets[1] 'phe_tower_scene_int_count' 0
$returnReceipt = New-TowerInterruptionLock 13 4430 1 $returnLock.Data.sockets[1] 'phe_tower_scene_ret_count' 0
$sceneNodes += @($interruptLock, $returnLock, $interruptReceipt, $returnReceipt)

# A failed physical approach releases the acquired scene without completing the
# reunion. Only that separate scene exit can rearm the guarded arrival watcher;
# native INT/RET keep their existing suspension contract and never use this loop.
function New-TowerRetryLoop($retrySocket, $arrivalInput) {
    $specifications = @(
        @{ Fact = 'phe_epilogue_active'; Value = 0; Exact = 1 },
        @{ Fact = 'phe_tower_reunion_arrived'; Value = 0; Exact = 1 },
        @{ Fact = 'phe_tower_native_actor_handoff'; Value = 0; Exact = 1 },
        @{ Fact = 'phe_tower_kiss_space_clear'; Value = 0; Exact = 1 },
        @{ Fact = 'phe_tower_stage_failed_count'; Value = 1; Exact = 0 },
        @{ Fact = 'phe_tower_reunion_arrival_watch'; Value = 1; Exact = 1 }
    )
    if (-not $arrivalInput.HandleId -or $arrivalInput.Data.name.'$value' -ne 'Active') {
        throw 'The Tower retry requires the original guarded arrival input.'
    }
    $result = @()
    $previous = $retrySocket
    for ($i = 0; $i -lt $specifications.Count; $i++) {
        $specification = $specifications[$i]
        $node = New-TowerInterruptionLock (14 + $i) (4440 + 10 * $i) $specification.Value $previous $specification.Fact $specification.Exact
        $result += $node
        $previous = $node.Data.sockets[1]
    }
    $connectionHandle = '4500'
    $previous.Data.connections = @([pscustomobject]@{
        HandleId = $connectionHandle
        Data = [pscustomobject]@{
            '$type' = 'graphGraphConnectionDefinition'
            destination = [pscustomobject]@{ HandleRefId = $arrivalInput.HandleId }
            source = [pscustomobject]@{ HandleRefId = $previous.HandleId }
        }
    })
    $arrivalInput.Data.connections += [pscustomobject]@{ HandleRefId = $connectionHandle }
    return $result
}

# WolvenKit resolves handles as it reads the document. A valid graph can still
# be invalid JSON input when a back-edge is first written as a forward ref.
# Materialize each handle at its first encounter, including cyclic connections.
function Resolve-TowerHandleOrder($document) {
    $definitions = @{}
    function Register-HandleDefinitions($value) {
        if ($value -is [System.Array]) {
            foreach ($item in $value) { Register-HandleDefinitions $item }
        } elseif ($value -is [pscustomobject]) {
            if ($value.PSObject.Properties['HandleId']) {
                $id = [string]$value.HandleId
                if ($definitions.ContainsKey($id)) { throw "Duplicate Tower handle definition: $id" }
                $definitions[$id] = $value
            }
            foreach ($property in $value.PSObject.Properties) { Register-HandleDefinitions $property.Value }
        }
    }
    Register-HandleDefinitions $document
    $seen = [System.Collections.Generic.HashSet[string]]::new()
    function Convert-HandleValue($value) {
        if ($value -is [System.Array]) {
            $items = @()
            foreach ($item in $value) { $items += ,(Convert-HandleValue $item) }
            return ,$items
        }
        if ($value -isnot [pscustomobject]) { return $value }
        $hasDefinition = $value.PSObject.Properties['HandleId']
        $hasReference = $value.PSObject.Properties['HandleRefId']
        if ($hasDefinition -or $hasReference) {
            $id = if ($hasDefinition) { [string]$value.HandleId } else { [string]$value.HandleRefId }
            if (-not $definitions.ContainsKey($id)) { throw "Undefined Tower handle reference: $id" }
            if ($seen.Contains($id)) { return [pscustomobject]@{ HandleRefId = $id } }
            # Register before descending, so a cycle returns a backward ref.
            [void]$seen.Add($id)
            $value = $definitions[$id]
        }
        $copy = [ordered]@{}
        foreach ($property in $value.PSObject.Properties) { $copy[$property.Name] = Convert-HandleValue $property.Value }
        return [pscustomobject]$copy
    }
    return Convert-HandleValue $document
}

function Convert-TowerPhase($inputJson, $stagingDirectory, $destinationFile, $converter) {
    New-Item -ItemType Directory -Force -Path $stagingDirectory | Out-Null
    $stagedFile = Join-Path $stagingDirectory ([IO.Path]::GetFileName($destinationFile))
    if (Test-Path -LiteralPath $stagedFile) { Remove-Item -LiteralPath $stagedFile -Force }
    $global:LASTEXITCODE = 0
    & $converter cr2w $inputJson --deserialize --outpath $stagingDirectory --verbosity Minimal
    if ($global:LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $stagedFile) -or (Get-Item -LiteralPath $stagedFile).Length -eq 0) {
        throw 'WolvenKit did not produce a fresh Tower scene phase.'
    }
    Copy-Item -LiteralPath $stagedFile -Destination $destinationFile -Force
}

$phaseInput = ($sceneNodes | Where-Object { $_.Data.id -eq 0 }).Data
$arrivalInput = ($phaseInput.sockets | Where-Object { $_.Data.name.'$value' -eq 'Out' }).Data.connections[0].Data.destination
$sceneNodes += @(New-TowerRetryLoop $sceneSockets[6] $arrivalInput)
$towerScene.Data.RootChunk.graph.Data.nodes = $sceneNodes


New-Item -ItemType Directory -Force -Path (Split-Path -Parent $towerSceneTemplate) | Out-Null
$towerScene = Resolve-TowerHandleOrder $towerScene
$towerScene | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $towerSceneTemplate -Encoding utf8
Convert-TowerPhase $towerSceneTemplate (Join-Path $projectDirectory '_build\tower-scene-phase-binary') $towerSceneDestination $wkit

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
Write-Output "Generated journal asset: $journalDestination"
Write-Output "Generated localization asset: $localizationDestination"
