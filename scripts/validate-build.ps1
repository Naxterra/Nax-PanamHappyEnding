#Requires -Version 7
[CmdletBinding()]
param()

$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$sourceArchive = Join-Path $projectDirectory 'source\archive'
$validationDirectory = Join-Path $projectDirectory '_build\validation'
$manifestPath = Join-Path $projectDirectory 'source\resources\PanamHappyEnding.archive.xl'
$redscriptPath = Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PanamHappyEnding.reds'
$cetPath = Join-Path $projectDirectory 'source\resources\bin\x64\plugins\cyber_engine_tweaks\mods\PanamHappyEnding\init.lua'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'
$gameDirectory = & (Join-Path $PSScriptRoot 'game-directory.ps1')

function Assert-True([bool] $condition, [string] $message) {
    if (-not $condition) {
        throw "Build validation failed: $message"
    }
}

function Get-OnlyFile([string] $name) {
    $matches = @(Get-ChildItem -LiteralPath $validationDirectory -Recurse -File -Filter $name)
    Assert-True ($matches.Count -eq 1) "expected one serialized $name, found $($matches.Count)"
    return $matches[0].FullName
}

function Get-QuestNode($json, [int] $id) {
    $matches = @($json.Data.RootChunk.graph.Data.nodes | Where-Object { $_.Data.id -eq $id })
    Assert-True ($matches.Count -eq 1) "expected one quest node with id $id"
    return $matches[0].Data
}

function Get-SceneNode($json, [int] $id) {
    $matches = @($json.Data.RootChunk.sceneGraph.Data.graph | Where-Object { $_.Data.nodeId.id -eq $id })
    Assert-True ($matches.Count -eq 1) "expected one scene node with id $id"
    return $matches[0].Data
}

if (Test-Path -LiteralPath $validationDirectory) {
    $resolvedProject = (Resolve-Path -LiteralPath $projectDirectory).Path
    $resolvedValidation = (Resolve-Path -LiteralPath $validationDirectory).Path
    Assert-True $resolvedValidation.StartsWith($resolvedProject, [StringComparison]::OrdinalIgnoreCase) 'validation directory escaped the project root'
    Remove-Item -LiteralPath $validationDirectory -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $validationDirectory | Out-Null

& $wkit cr2w $sourceArchive --serialize --outpath $validationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0) {
    throw 'WolvenKit could not serialize the generated resources for validation.'
}

$scene = Get-Content -LiteralPath (Get-OnlyFile 'tower_reunion.scene.json') -Raw | ConvertFrom-Json -Depth 100
$root = $scene.Data.RootChunk

$panam = @($root.actors | Where-Object { $_.actorId.id -eq 0 })
Assert-True ($panam.Count -eq 1) 'Tower scene must contain exactly one Panam actor 0'
Assert-True ($panam[0].acquisitionPlan -eq 'spawnDespawn') 'Panam must be owned by the scene'
Assert-True ($panam[0].specCharacterRecordId.'$value' -eq 'Character.Panam') 'Panam must use Character.Panam'
Assert-True ($panam[0].spawnDespawnParams.spawnMarkerNodeRef.'$value' -eq '#sq027_09_sm_new_camp_wakeup') 'Panam spawn marker changed'
Assert-True ($panam[0].spawnDespawnParams.spawnOnStart -eq 1) 'Panam must spawn when the scene starts'
Assert-True ($panam[0].spawnDespawnParams.alwaysSpawned -eq 1) 'Panam must stay loaded throughout the scene'
Assert-True ($panam[0].spawnDespawnParams.forceMaxVisibility -eq 1) 'Panam visibility must be forced during the scene'
Assert-True ($panam[0].spawnDespawnParams.prefetchAppearance -eq 1) 'Panam appearance must be prefetched'

Assert-True ($root.entryPoints.Count -eq 1 -and $root.entryPoints[0].name.'$value' -eq 'phe_tower_reunion_in' -and $root.entryPoints[0].nodeId.id -eq 702) 'Tower scene entry point is invalid'
Assert-True ($root.exitPoints.Count -eq 1 -and $root.exitPoints[0].name.'$value' -eq 'phe_tower_reunion_out' -and $root.exitPoints[0].nodeId.id -eq 238) 'Tower scene exit point is invalid'

$start = Get-SceneNode $scene 702
Assert-True ($start.outputSockets[0].destinations[0].nodeId.id -eq 593) 'Tower scene must enter the native voiced reassurance section'

$choice = Get-SceneNode $scene 596
$optionIds = @($choice.options | ForEach-Object { $_.screenplayOptionId.id })
Assert-True ($optionIds.Count -eq 2 -and $optionIds[0] -eq 1794 -and $optionIds[1] -eq 2050) 'Tower scene must expose exactly the native kiss and thanks choices'
$kissChoice = @($choice.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 0 })
$thanksChoice = @($choice.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 1 })
Assert-True ($kissChoice.Count -eq 1 -and $kissChoice[0].destinations[0].nodeId.id -eq 1493 -and $kissChoice[0].destinations[0].isockStamp.ordinal -eq 1) 'Kiss choice is not connected to the native staging path'
Assert-True ($thanksChoice.Count -eq 1 -and $thanksChoice[0].destinations[0].nodeId.id -eq 598) 'Non-kiss choice is not connected'
foreach ($socketName in 1..6) {
    Assert-True (@($choice.outputSockets | Where-Object { $_.stamp.name -eq $socketName }).Count -eq 1) "choice lifecycle socket $socketName is missing"
}

$kiss = Get-SceneNode $scene 600
$thanks = Get-SceneNode $scene 598
$kissDialogue = Get-SceneNode $scene 2416
$thanksExit = Get-SceneNode $scene 1256
$cameraReset = Get-SceneNode $scene 1495

$reconciliation = Get-SceneNode $scene 593
$reconciliationLines = @($reconciliation.events | Where-Object { $_.Data.'$type' -eq 'scnDialogLineEvent' } | ForEach-Object { $_.Data.screenplayLineId.id })
Assert-True ($reconciliationLines.Count -eq 2 -and $reconciliationLines[0] -eq 6657 -and $reconciliationLines[1] -eq 6913) 'reconciliation dialogue events are incomplete'
Assert-True (@($reconciliation.events | Where-Object { $_.Data.'$type' -match 'AnimEvent' }).Count -ge 8) 'reconciliation section lost Panam movement events'

$kissAnims = @($kiss.events | Where-Object { $_.Data.'$type' -eq 'scnPlaySkAnimEvent' })
Assert-True ($kissAnims.Count -eq 2) 'kiss section must retain both synchronized actor animations'
Assert-True (@($kissAnims | Where-Object { $_.Data.performer.id -eq 1 -and $_.Data.animName.Data.unk1[0].'$value' -like 'synced__sq027_09_new_camp_wakeup__player_kisses_panam*' }).Count -eq 1) 'Panam synchronized kiss animation is missing'
Assert-True (@($kissAnims | Where-Object { $_.Data.performer.id -eq 2049 -and $_.Data.animName.Data.unk1[0].'$value' -like 'synced__sq027_09_new_camp_wakeup__player_kisses_panam*' }).Count -eq 1) 'player synchronized kiss animation is missing'
$kissDialogueLines = @($kissDialogue.events | Where-Object { $_.Data.'$type' -eq 'scnDialogLineEvent' } | ForEach-Object { $_.Data.screenplayLineId.id })
Assert-True ($kissDialogueLines.Count -eq 3 -and $kissDialogueLines[0] -eq 32001 -and $kissDialogueLines[1] -eq 32257 -and $kissDialogueLines[2] -eq 32513) 'kiss branch dialogue is incomplete'
Assert-True (@($kissDialogue.events | Where-Object { $_.Data.'$type' -match 'CameraParamsEvent' }).Count -eq 2) 'kiss branch camera events are missing'
Assert-True (@($kiss.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.destinations.Count -eq 1 -and $_.destinations[0].nodeId.id -eq 1495 }).Count -eq 1) 'kiss branch does not enter camera cleanup'
Assert-True (@($kiss.outputSockets | Where-Object { $_.stamp.name -ne 0 -and $_.destinations.Count -gt 0 }).Count -eq 0) 'kiss branch still calls the vanilla persistent Panam cleanup'
Assert-True ($cameraReset.questNode.Data.type.Data.'$type' -eq 'questCameraClippingPlane_NodeType' -and $cameraReset.questNode.Data.type.Data.preset -eq 'Normal') 'kiss camera clipping reset is missing'
Assert-True ($cameraReset.outputSockets[0].destinations.Count -eq 1 -and $cameraReset.outputSockets[0].destinations[0].nodeId.id -eq 238) 'camera cleanup does not reach the scene end'

Assert-True (@($thanks.outputSockets | Where-Object { $_.stamp.name -eq 2 -and $_.destinations.Count -eq 1 -and $_.destinations[0].nodeId.id -eq 1256 }).Count -eq 1) 'non-kiss dialogue does not enter Panam exit movement'
Assert-True (@($thanksExit.events | Where-Object { $_.Data.'$type' -eq 'scnPlaySkAnimEvent' }).Count -eq 2) 'non-kiss branch lost Panam approval/turn animations'
Assert-True (@($thanksExit.events | Where-Object { $_.Data.'$type' -eq 'scnGameplayTransitionEvent' -and $_.Data.performer.id -eq 1 }).Count -eq 1) 'non-kiss branch lost Panam gameplay transition'
Assert-True ($thanksExit.outputSockets[0].destinations.Count -eq 1 -and $thanksExit.outputSockets[0].destinations[0].nodeId.id -eq 238) 'non-kiss movement does not reach the scene end'
Assert-True (@($thanksExit.outputSockets | Select-Object -Skip 1 | Where-Object { $_.destinations.Count -gt 0 }).Count -eq 0) 'non-kiss branch still calls vanilla persistent quest callbacks'

$expectedLoc = @{
    6657 = '1947553441960816640'
    6913 = '1999573728327495680'
    7169 = '1947563333673152512'
    1794 = '1947562560612593664'
    2050 = '1947562000052252676'
    32001 = '1947563407811670016'
    32257 = '1947564437865623552'
    32513 = '1947564698231238656'
}
foreach ($entry in $expectedLoc.GetEnumerator()) {
    $collection = $entry.Key -lt 3000 ? $root.screenplayStore.options : $root.screenplayStore.lines
    $item = @($collection | Where-Object { $_.itemId.id -eq $entry.Key })
    Assert-True ($item.Count -eq 1 -and [string] $item[0].locstringId.ruid -eq $entry.Value) "native screenplay localization changed for item $($entry.Key)"
    $descriptor = @($root.locStore.vdEntries | Where-Object { $_.localeId -eq 'en_us' -and [string] $_.locstringId.ruid -eq $entry.Value })
    Assert-True ($descriptor.Count -eq 1) "English scene localization descriptor is missing for item $($entry.Key)"
    $payload = $root.locStore.vpEntries[$descriptor[0].vpeIndex]
    Assert-True (-not [string]::IsNullOrWhiteSpace([string] $payload.content)) "English scene text is blank for item $($entry.Key)"
}

$arrival = Get-Content -LiteralPath (Get-OnlyFile 'tower_reunion_arrival.questphase.json') -Raw | ConvertFrom-Json -Depth 100
Assert-True ((Get-QuestNode $arrival 1).condition.Data.type.Data.factName -eq 'phe_tower_reunion_objective_active') 'arrival phase objective gate changed'
Assert-True ((Get-QuestNode $arrival 2).condition.Data.type.Data.factName -eq 'phe_tower_reunion_started') 'arrival phase contains a redundant vanilla romance gate'
$distance = (Get-QuestNode $arrival 6).condition.Data
Assert-True ($distance.'$type' -eq 'questDistanceCondition') 'arrival gate is not a distance condition'
Assert-True ($distance.type.Data.comparisonType -eq 'LessOrEqual') 'arrival distance comparison changed'
Assert-True ($distance.type.Data.distanceDefinition1.Data.entityRef.Data.refLocalPlayer -eq 1) 'arrival distance does not reference the local player'
Assert-True ($distance.type.Data.distanceDefinition1.Data.nodeRef2.reference.'$value' -eq '#sq027_09_sm_new_camp_wakeup') 'arrival target marker changed'
Assert-True ($distance.type.Data.distanceDefinition2.Data.distanceValue -eq 3.5) 'arrival radius must remain close enough for the complete scene to be visible'
# The quest condition above never fires in game, because the marker is not an entity. The
# arrival is detected by PHETowerArrival.reds, which must measure against the marker position
# read in game and set the fact the scene phase waits for.
$arrivalScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHETowerArrival.reds') -Raw
Assert-True ($arrivalScript.Contains('new Vector4(1792.9629, 2248.6345, 180.15375, 1.0)')) 'the Tower arrival check no longer uses the measured camp marker position'
Assert-True ($arrivalScript.Contains('SetFact(n"phe_tower_reunion_arrived", 1)')) 'the Tower arrival check does not set phe_tower_reunion_arrived'
Assert-True ($arrivalScript.Contains('GetFact(n"phe_tower_reunion_arrival_watch") <= 0')) 'the Tower arrival check is not gated on the arrival watcher'

# The manifest is loaded before the first check that reads it.
$manifest = Get-Content -LiteralPath $manifestPath -Raw

# Lip sync: each mod scene needs a lip-sync entry keyed to its own path, or Panam speaks without
# moving her lips. The key is the FNV-1a 64 hash of the scene's depot path.
function Get-DepotPathHash([string] $path) {
    [System.Numerics.BigInteger] $hash = [System.Numerics.BigInteger]::Parse('14695981039346656037')
    foreach ($byte in [System.Text.Encoding]::UTF8.GetBytes($path)) {
        $hash = (($hash -bxor $byte) * [System.Numerics.BigInteger]::Parse('1099511628211')) -band [System.Numerics.BigInteger]::Parse('18446744073709551615')
    }
    return $hash.ToString()
}
$lipRoot = (Get-Content -LiteralPath (Get-OnlyFile 'panam_happy_ending.lipmap.json') -Raw | ConvertFrom-Json -Depth 100).Data.RootChunk
Assert-True (@($lipRoot.scenePaths).Count -eq 2 -and @($lipRoot.sceneEntries).Count -eq 2 -and @($lipRoot.scenePreviewPaths).Count -eq 2) 'the lip-sync map must hold exactly the two mod scenes'
$lipScenes = @(
    @{ Path = 'panam_happy_ending\scenes\tower_reunion.scene'; Set = 'sq027_09_new_camp_wakeup\\panam\.anims' },
    @{ Path = 'panam_happy_ending\scenes\commitment.scene'; Set = 'q114_05_quiet_place\\panam\.anims' }
)
foreach ($lipScene in $lipScenes) {
    $lipIndex = [array]::IndexOf(@($lipRoot.scenePaths | ForEach-Object { [string]$_ }), (Get-DepotPathHash $lipScene.Path))
    Assert-True ($lipIndex -ge 0) "the lip-sync map has no entry keyed to $($lipScene.Path)"
    Assert-True ((@($lipRoot.sceneEntries[$lipIndex].animSets.DepotPath.'$value') -join "`n") -match $lipScene.Set) "the lip-sync entry for $($lipScene.Path) has no Panam animation set"
}
Assert-True ($manifest.Contains('panam_happy_ending\localization\en-us\panam_happy_ending.lipmap')) 'the ArchiveXL manifest does not register the lip-sync map'

# Commitment scene (native q114 quiet place): Panam is spawned by the scene at its marker, no
# other actor is spawned, every step that addressed the world #panam addresses her instead, and the
# path runs start -> sit -> invitation -> sit choice -> cliff choice (hug, story, head back) -> fade
# -> end. All nodes stay in the file, because the scene's tables point at them by id.
$commitment = (Get-Content -LiteralPath (Get-OnlyFile 'commitment.scene.json') -Raw | ConvertFrom-Json -Depth 200).Data.RootChunk
$commitmentPanam = $commitment.actors | Where-Object { $_.actorId.id -eq 0 }
Assert-True ($commitmentPanam.actorName -eq 'Panam' -and $commitmentPanam.acquisitionPlan -eq 'spawnDespawn' -and $commitmentPanam.spawnDespawnParams.dynamicEntityUniqueName.'$value' -eq 'phe_commitment_panam') 'the commitment scene must spawn its own Panam as actor 0'
Assert-True ($commitmentPanam.spawnDespawnParams.spawnMarkerNodeRef.'$value' -eq '#q114_05_sm_quiet_place' -and [math]::Abs($commitmentPanam.spawnDespawnParams.spawnOffset.position.Y) -lt 0.01) 'the commitment scene must spawn Panam on the quiet-place marker itself, which is valid ground'
Assert-True ($commitmentPanam.spawnDespawnParams.keepAlive -eq 0) 'the commitment scene must remove its Panam at the end, or a second Panam stays in the camp for good'
$quietSource = (Get-Content -LiteralPath (Join-Path $workspaceRoot 'research\vanilla_q114_json\q114_05_quiet_place.scene.json') -Raw | ConvertFrom-Json -Depth 200).Data.RootChunk
Assert-True (@($commitment.actors).Count -eq @($quietSource.actors).Count -and @($commitment.sceneGraph.Data.graph).Count -eq @($quietSource.sceneGraph.Data.graph).Count) 'the commitment scene must keep every native actor and node, or its id tables point nowhere'
Assert-True (-not ($commitment.actors | Where-Object { $_.actorId.id -ne 0 -and ($_.spawnDespawnParams.spawnOnStart -ne 0 -or $_.spawnDespawnParams.alwaysSpawned -ne 0) })) 'an actor other than Panam would be spawned when the commitment scene starts'
function Get-CommitmentNode([int] $id) { return ($commitment.sceneGraph.Data.graph | Where-Object { $_.Data.nodeId.id -eq $id }).Data }
function Get-NodeTargets($node) { return (@($node.outputSockets | ForEach-Object { $_.destinations } | Where-Object { $_ } | ForEach-Object { $_.nodeId.id }) -join ',') }
Assert-True ((Get-NodeTargets (Get-CommitmentNode 34)) -eq '540') 'the commitment scene must start by seating Panam on her cliff spot'
$seat = ($quietSource.workspotInstances | Where-Object { $_.workspotInstanceId.id -eq 540 }).localTransform.Position
Assert-True ($seat.Y -gt 20 -and $seat.Z -gt 10 -and (Get-CommitmentNode 540).questNode.Data.paramsV1.Data.playAtActorLocation -eq 0) 'the seating step must place Panam on the cliff relative to the scene marker, not where she stands'
Assert-True ((Get-NodeTargets (Get-CommitmentNode 540)) -eq '149' -and (@((Get-CommitmentNode 149).outputSockets | Where-Object { $_.stamp.name -eq 6 }).destinations.nodeId.id) -eq 797) 'after she sits, the sit choice must wait for V and keep her invitation as its reminder'
Assert-True ((Get-NodeTargets (Get-CommitmentNode 579)) -eq '956' -and (Get-NodeTargets (Get-CommitmentNode 956)) -eq '899') 'the end of the commitment scene must skip the native HUD hide and music silence, because gameplay continues'
$epilogueSource = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHEEpilogue.reds') -Raw
$sitBreath = (Get-CommitmentNode 924).questNode.Data.type.Data.subtype.Data.statusEffectID.'$value'
Assert-True ($sitBreath -and $epilogueSource.Contains("t`"$sitBreath`"") -and $epilogueSource.Contains('n"eyes_closing_slow"')) 'the epilogue must clear the breathing and closed-eyes effects of the commitment scene'
Assert-True ((Get-NodeTargets (Get-CommitmentNode 941)) -eq '450') 'after both sit down the scene must go straight to the cliff choice, not the raid talk'
Assert-True ((@((Get-CommitmentNode 450).outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.stamp.ordinal -eq 2 }).destinations.nodeId.id) -eq 448) 'the story option must lead straight to her story'
Assert-True ($null -eq ((Get-CommitmentNode 450).options | Where-Object { $_.screenplayOptionId.id -eq 3842 }).questCondition) 'the hug option must not depend on the q114 romance fact'
Assert-True ($commitment.entryPoints[0].name.'$value' -eq 'phe_commitment_in' -and $commitment.entryPoints[0].nodeId.id -eq 34 -and $commitment.exitPoints[0].name.'$value' -eq 'phe_commitment_out') 'the commitment scene entry or exit point changed'
# No reachable step may still address the world #panam, journal entries or map pins of q114.
$reach = [System.Collections.Generic.HashSet[int]]::new(); $pending = [System.Collections.Generic.Queue[int]]::new(); $pending.Enqueue(34)
while ($pending.Count -gt 0) {
    $nodeId = $pending.Dequeue()
    if (-not $reach.Add($nodeId)) { continue }
    foreach ($target in @((Get-NodeTargets (Get-CommitmentNode $nodeId)) -split ',' | Where-Object { $_ })) { $pending.Enqueue([int]$target) }
}
foreach ($nodeId in $reach) {
    $nodeData = Get-CommitmentNode $nodeId
    $nodeText = $nodeData | ConvertTo-Json -Depth 40 -Compress
    Assert-True (-not ($nodeText -match '"#panam"')) "commitment scene step $nodeId still addresses the world Panam"
    Assert-True (-not ($nodeData.questNode.Data.'$type' -match 'Journal|Mappin|FactsDB')) "commitment scene step $nodeId still writes q114 journal, map or fact state"
}
Assert-True ($reach.Contains(457) -and $reach.Contains(899) -and $reach.Contains(671)) 'the hug, the fade and the end must be reachable in the commitment scene'
$commitmentPhase = Get-Content -LiteralPath (Get-OnlyFile 'commitment_scene.questphase.json') -Raw
$quietPhase = Get-Content -LiteralPath (Get-OnlyFile 'commitment_quiet_place.questphase.json') -Raw
Assert-True ($commitmentPhase.Contains('phe_commitment_ready') -and $commitmentPhase.Contains('phe_commitment_scene_done') -and $commitmentPhase.Contains('panam_happy_ending\\quest\\commitment_quiet_place.questphase') -and -not $commitmentPhase.Contains('questSceneNodeDefinition')) 'the commitment phase must gate on phe_commitment_ready and only then enter the nested quiet-place phase'
$quietPhaseRoot = ($quietPhase | ConvertFrom-Json -Depth 100).Data.RootChunk
# The parent's phase node must use the nested phase's own input and output names.
$innerInput = ($quietPhaseRoot.graph.Data.nodes | Where-Object { $_.Data.'$type' -eq 'questInputNodeDefinition' }).Data
$innerOutput = ($quietPhaseRoot.graph.Data.nodes | Where-Object { $_.Data.'$type' -eq 'questOutputNodeDefinition' }).Data
Assert-True (@($innerInput).Count -eq 1 -and $innerInput.socketName.'$value' -eq 'In1' -and @($innerOutput).Count -eq 1 -and $innerOutput.socketName.'$value' -eq 'Out1' -and $innerOutput.type -eq 'NonTerminating') 'the nested commitment phase must have one input In1 and one non-terminating output Out1'
foreach ($name in @('"In1"', '"Out1"')) {
    Assert-True ($commitmentPhase.Contains($name)) "the commitment phase node has no socket $name for the nested phase"
}
Assert-True (-not $commitmentPhase.Contains('"phe_commitment_in"') -and -not $commitmentPhase.Contains('"phe_commitment_out"')) 'the commitment phase node still uses the scene socket names instead of the nested phase names'
Assert-True (@($quietPhaseRoot.phasePrefabs.prefabNodeRef.'$value') -contains '#q114_pr_no_01_community') 'the nested commitment phase must load the q114 world part that holds the quiet-place marker'
Assert-True ($quietPhase.Contains('#q114_05_sm_quiet_place') -and $quietPhase.Contains('panam_happy_ending\\scenes\\commitment.scene') -and $quietPhase.Contains('phe_commitment_scene_done') -and -not $quietPhase.Contains('#sq027_09_sm_new_camp_wakeup')) 'the nested commitment phase must play the scene at the native quiet-place marker and set its completion fact'
Assert-True (-not $commitmentPhase.Contains('tower_reunion') -and -not $quietPhase.Contains('tower_reunion')) 'the commitment phases still refer to the Tower reunion'
Assert-True ($manifest.Contains('panam_happy_ending\quest\commitment_scene.questphase')) 'the ArchiveXL manifest does not register the commitment scene phase'

# Look-at data: WolvenKit 10 beta silently dropped every look-at part (head and eyes turning
# towards V) when it read scene exports written by WolvenKit 8.19. Each look-at request in the
# mod scenes must still carry its parts.
foreach ($sceneName in @('commitment.scene.json', 'tower_reunion.scene.json')) {
    $sceneText = Get-Content -LiteralPath (Get-OnlyFile $sceneName) -Raw
    $lookAtRequests = ([regex]::Matches($sceneText, '"animLookAtRequestForPart"')).Count
    $lookAtParts = ([regex]::Matches($sceneText, '"animLookAtPartRequest"')).Count
    Assert-True ($lookAtRequests -gt 0 -and $lookAtParts -ge $lookAtRequests) "$sceneName lost its look-at parts ($lookAtParts parts for $lookAtRequests requests). Re-export the vanilla scene with the current WolvenKit."
}

# Shared epilogue: journal entries, texts and the script that drives them.
$journalText = Get-Content -LiteralPath (Get-OnlyFile 'panam_happy_ending.journal.json') -Raw
$epilogueSpec = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\epilogue\epilogue.json') -Raw | ConvertFrom-Json
$epilogueScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHEEpilogue.reds') -Raw
foreach ($id in @($epilogueSpec.quest.id, $epilogueSpec.quest.phase, $epilogueSpec.conversation.id) + @($epilogueSpec.quest.objectives.id) + @($epilogueSpec.quest.objectives.mappin | Where-Object { $_ }) + @($epilogueSpec.conversation.messages.id)) {
    Assert-True ($journalText.Contains("`"id`": `"$id`"")) "the journal has no entry $id"
}
foreach ($id in @($epilogueSpec.quest.objectives.id) + @($epilogueSpec.conversation.messages.id)) {
    Assert-True ($epilogueScript.Contains("`"$id`"")) "the epilogue script never uses journal entry $id"
}
$onscreens = Get-Content -LiteralPath (Get-OnlyFile 'panam_happy_ending.json.json') -Raw
foreach ($key in [regex]::Matches($journalText, 'LocKey#(\d+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique) {
    Assert-True ($onscreens.Contains("`"primaryKey`": `"$key`"")) "journal text LocKey#$key has no English text"
}
Assert-True ($epilogueScript.Contains('SetFactValue(n"phe_married", 1)')) 'the epilogue never sets the married state'
Assert-True ($epilogueScript.Contains('this.Now() - this.m_readySince > 25.0')) 'the commitment fallback is missing'
Assert-True (-not ($epilogueScript -match 'stuckFor > \d')) 'no automatic fallback may run while the commitment scene waits for V on the cliff'
foreach ($category in @('epilogue_leave', 'epilogue_road', 'epilogue_welcome', 'commitment')) {
    Assert-True ($epilogueScript.Contains("n`"$category`"")) "the epilogue script never uses voice category $category"
}
Assert-True ((Get-QuestNode $arrival 8).type.Data.factName -eq 'phe_tower_reunion_arrived') 'arrival phase does not set the arrival fact'

$reunion = Get-Content -LiteralPath (Get-OnlyFile 'tower_reunion_quest.questphase.json') -Raw | ConvertFrom-Json -Depth 100
Assert-True ((Get-QuestNode $reunion 1).condition.Data.type.Data.factName -eq 'phe_panam_reconciled') 'reunion quest reconciliation gate changed'
Assert-True ((Get-QuestNode $reunion 2).condition.Data.type.Data.factName -eq 'phe_tower_followup_ready') 'reunion quest Tower gate changed'
Assert-True ((Get-QuestNode $reunion 8).type.Data.factName -eq 'phe_tower_reunion_objective_active') 'reunion quest does not activate its objective fact'

$scenePhase = Get-Content -LiteralPath (Get-OnlyFile 'tower_reunion_scene.questphase.json') -Raw | ConvertFrom-Json -Depth 100
Assert-True ((Get-QuestNode $scenePhase 1).condition.Data.type.Data.factName -eq 'phe_tower_reunion_arrived') 'scene phase arrival gate changed'
Assert-True ((Get-QuestNode $scenePhase 2).condition.Data.type.Data.factName -eq 'phe_tower_reunion_started') 'scene phase contains a redundant vanilla romance gate'
$sceneQuestNode = Get-QuestNode $scenePhase 4
Assert-True ($sceneQuestNode.'$type' -eq 'questSceneNodeDefinition') 'scene phase does not contain a scene node'
Assert-True ($sceneQuestNode.sceneFile.DepotPath.'$value' -eq 'panam_happy_ending\scenes\tower_reunion.scene') 'scene phase points to the wrong scene'
$epilogueActiveNode = Get-QuestNode $scenePhase 3
$epilogueOut = @($epilogueActiveNode.sockets | Where-Object { $_.Data.name.'$value' -eq 'Out' })
Assert-True ($epilogueOut.Count -eq 1 -and $epilogueOut[0].Data.connections.Count -eq 1) 'scene entry connection is missing'
$sceneInput = $epilogueOut[0].Data.connections[0].Data.destination
Assert-True ($sceneInput.Data.name.'$value' -eq 'phe_tower_reunion_in' -and $sceneInput.Data.type -eq 'Input') 'scene entry connection uses the wrong socket name'
Assert-True (@($sceneQuestNode.sockets | Where-Object { $_.HandleRefId -eq $sceneInput.HandleId }).Count -eq 1) 'scene node does not reference its entry socket'
Assert-True (@($sceneQuestNode.sockets | Where-Object { $_.Data.name.'$value' -eq 'phe_tower_reunion_out' }).Count -eq 1) 'scene exit socket is missing'
Assert-True ((Get-QuestNode $scenePhase 6).type.Data.factName -eq 'phe_epilogue_active' -and (Get-QuestNode $scenePhase 6).type.Data.value -eq 0) 'scene cleanup does not clear the overlap lock'
Assert-True ((Get-QuestNode $scenePhase 8).type.Data.factName -eq 'phe_tower_reunion_scene_done') 'scene completion fact changed'

foreach ($resource in @(
    'tower_route_coordinator.questphase',
    'tower_reunion_quest.questphase',
    'tower_reunion_arrival.questphase',
    'tower_reunion_scene.questphase',
    'panam_happy_ending\journal\panam_happy_ending.journal',
    'panam_happy_ending\localization\en-us\panam_happy_ending.json'
)) {
    Assert-True $manifest.Contains($resource) "manifest registration is missing: $resource"
}

$redscript = Get-Content -LiteralPath $redscriptPath -Raw
Assert-True $redscript.Contains('public static exec func PHEStartTower(') 'one-command Tower test entry is missing'
Assert-True $redscript.Contains('public static exec func PHEStartTowerScene(') 'in-session Tower recovery entry is missing'

$cet = Get-Content -LiteralPath $cetPath -Raw
Assert-True $cet.Contains('function PHE.StartTower()') 'CET one-command Tower entry is missing'
Assert-True $cet.Contains('function PHE.StartTowerScene()') 'CET in-session Tower recovery is missing'
Assert-True $cet.Contains('function PHE.Status()') 'CET Tower status report is missing'
Assert-True $cet.Contains('Observe("PanamHappyEnding.PHELogSink", "Write"') 'CET helper does not write the mod log'
Assert-True $cet.Contains('function PHE.VoiceTest()') 'CET voice test is missing'
Assert-True $cet.Contains('function PHE.VoiceTestVariant()') 'CET gender variant voice test is missing'
Assert-True $cet.Contains('function PHE.VoiceStatus()') 'CET voice status is missing'

# ---------------------------------------------------------------- companion layer and voice bank

$scriptDirectory = Split-Path -Parent $redscriptPath
$scripts = @{}
foreach ($file in Get-ChildItem -LiteralPath $scriptDirectory -File -Filter '*.reds') {
    $scripts[$file.Name] = Get-Content -LiteralPath $file.FullName -Raw
    Assert-True ($scripts[$file.Name] -match '(?m)^module PanamHappyEnding\s*$') "$($file.Name) is not in the single PanamHappyEnding module"
}
foreach ($name in @('PHELog.reds', 'PHEConfig.reds', 'PHEDeps.reds', 'PHEVoice.reds', 'PHECompanion.reds', 'PHEVoiceBank.reds', 'PHETowerArrival.reds', 'PHEEpilogue.reds')) {
    Assert-True $scripts.ContainsKey($name) "script $name is missing"
}
$allScripts = ($scripts.Values -join "`n")
Assert-True (-not $allScripts.Contains('LogChannel(')) 'a script still logs outside the single mod log'

# Playback may be reported as confirmed only after Audioware reported a position above zero.
$voice = $scripts['PHEVoice.reds']
$confirmIndex = $voice.IndexOf('"CONFIRMED "')
$positionGate = $voice.IndexOf('if position > 0.0 {')
Assert-True ($positionGate -gt 0 -and $confirmIndex -gt $positionGate) 'CONFIRMED is not gated on an Audioware playback position'
Assert-True (([regex]::Matches($voice, '"CONFIRMED ')).Count -eq 2) 'CONFIRMED is logged outside the position check'
$playingLiterals = @([regex]::Matches($allScripts, '"[^"\r\n]*\bplaying\b[^"\r\n]*"', 'IgnoreCase') | ForEach-Object { $_.Value })
Assert-True ($playingLiterals.Count -eq 1 -and $playingLiterals[0] -eq '" is playing: Audioware reports position "') 'a script mentions playing outside the confirmed-playback message'

# The player state blackboard must be fetched fresh, never stored.
$companion = $scripts['PHECompanion.reds']
Assert-True (-not ($companion -match 'private let \w+\s*:\s*(wref|ref)<IBlackboard>')) 'the companion stores a player state blackboard reference'
Assert-True $companion.Contains('player.GetPlayerStateMachineBlackboard()') 'the companion does not fetch the player state on each tick'
Assert-True (-not ($companion -match 'RandF\(\)')) 'the companion uses random chance timers'

# Every feature switch exists in the one config.
$config = $scripts['PHEConfig.reds']
foreach ($switch in @('companionVoice', 'greeting', 'combatCallouts', 'injuryCallouts', 'killReactions', 'stealthCallouts', 'subtitles', 'towerArrival', 'epilogue', 'rejoinAfterCommitment', 'verboseLog', 'debugNotifications')) {
    Assert-True ($config -match "public let $switch\s*:\s*Bool") "config switch $switch is missing"
}

# Voice bank: every line has its files, no gender-resolved entries, variants are complete.
$bankDirectory = Join-Path $projectDirectory 'source\resources\r6\audioware\PanamHappyEnding'
$bankManifest = Join-Path $bankDirectory 'PanamHappyEnding.yaml'
Assert-True (Test-Path -LiteralPath $bankManifest) 'the Audioware manifest is missing'
$yaml = Get-Content -LiteralPath $bankManifest -Raw
Assert-True (-not ($yaml -match '(?m)^\s+(fem|male)\s*:')) 'the Audioware manifest uses gender-resolved entries, which Audioware cannot resolve for Panam'
$bankTable = $scripts['PHEVoiceBank.reds']
# In game, ArraySize(PHEVoiceBank.Ids()) and ArrayFindFirst(PHEVoiceBank.Ids(), ...) saw an
# empty array. Array results must be stored in a local before an array function or an index
# touches them, so neither form may appear in the mod's scripts.
Assert-True (-not ($allScripts -match 'Array\w+\(\s*[\w.]+\([^)]*\)')) 'an array function is applied directly to a call result, which saw an empty array in game'
Assert-True (-not ($allScripts -match '\w\([^()]*\)\[')) 'a call result is indexed directly, which may see an empty array in game'
function Get-BankValues([string] $name) {
    $body = [regex]::Match($bankTable, "(?s)func $name\(\) -> array<\w+> \{(.*?)return values;").Groups[1].Value
    return @([regex]::Matches($body, 'ArrayPush\(values, (.*?)\);') | ForEach-Object { $_.Groups[1].Value })
}
$ids = @(Get-BankValues 'Ids' | ForEach-Object { $_.Trim('"') })
$maleFlags = @(Get-BankValues 'HasMaleVRecording')
$textsF = @(Get-BankValues 'TextsFemaleV')
$textsM = @(Get-BankValues 'TextsMaleV')
Assert-True ($ids.Count -gt 0 -and $ids.Count -eq $maleFlags.Count -and $ids.Count -eq $textsF.Count -and $ids.Count -eq $textsM.Count) 'the voice bank table is inconsistent'
foreach ($category in (Get-Content -LiteralPath (Join-Path $projectDirectory 'source\voice\selection.json') -Raw | ConvertFrom-Json).categories.PSObject.Properties.Name) {
    Assert-True ($bankTable -match "(?s)if Equals\(name, n`"$category`"\) \{\s*ArrayPush") "voice category $category has no lines in the bank table"
}
for ($i = 0; $i -lt $ids.Count; $i++) {
    $entries = @("phe_vo_$($ids[$i])")
    if ($maleFlags[$i] -eq 'true') {
        $entries += "phe_vo_$($ids[$i])_m"
    }
    foreach ($entry in $entries) {
        Assert-True ($yaml -match "(?m)^  $([regex]::Escape($entry)):\s*$") "manifest entry $entry is missing"
        $audio = Join-Path $bankDirectory "$entry.ogg"
        Assert-True ((Test-Path -LiteralPath $audio) -and (Get-Item -LiteralPath $audio).Length -gt 2048) "audio file $entry.ogg is missing or empty"
    }
}
Assert-True (@($maleFlags | Where-Object { $_ -eq 'true' }).Count -ge 1) 'the voice bank has no line with a male V recording'
Assert-True (-not ($textsF -contains '""') -and -not ($textsM -contains '""')) 'a voice bank line has no subtitle text'
foreach ($testLine in @([regex]::Match($bankTable, ' TestLine\(\) -> String \{ return "(\d+)"; \}').Groups[1].Value, [regex]::Match($bankTable, 'VariantTestLine\(\) -> String \{ return "(\d+)"; \}').Groups[1].Value)) {
    Assert-True ($ids -contains $testLine) "test line $testLine is not in the voice bank"
}

# Happy Ending compatibility invariants: none of these resources may be shipped or replaced.
$shipped = @(Get-ChildItem -LiteralPath $sourceArchive -Recurse -File | ForEach-Object { $_.FullName.Substring($sourceArchive.Length + 1) })
foreach ($forbidden in @('mq055', 'default_dialogs', 'panam_continued', 'encore', 'hotscene', 'q203_05_afterlife', 'q203_06_cosmos')) {
    Assert-True (-not ($shipped | Where-Object { $_ -match [regex]::Escape($forbidden) })) "the archive ships a protected resource matching '$forbidden'"
    Assert-True (-not $manifest.ToLowerInvariant().Contains($forbidden)) "the ArchiveXL manifest references a protected resource matching '$forbidden'"
}
Assert-True (-not ($allScripts -match 'SetFact\(n"sq027_panam_lover"')) 'a script changes sq027_panam_lover'
Assert-True (-not ($allScripts -match 'SetFact\(n"q203_done"')) 'a script changes q203_done'
Assert-True (-not ($cet -match 'setFact\("sq027_panam_lover"')) 'the CET helper changes sq027_panam_lover'
Assert-True (-not ($allScripts -match 'SetFact(Value)?\(n"(phe_married|phe_shared_epilogue_done|phe_tower_reunion_scene_done)"\s*,\s*0\)') -and -not ($cet -match 'setFact\("(phe_married|phe_shared_epilogue_done|phe_tower_reunion_scene_done)",\s*0\)')) 'a script or the CET helper clears a completed story fact'
Assert-True (-not ($cet -match 'setFact\("q203_done"')) 'the CET helper changes q203_done'
# Quest phases may read q203_done and sq027_panam_lover, but never write them.
foreach ($json in Get-ChildItem -LiteralPath $validationDirectory -Recurse -File -Filter '*.questphase.json') {
    $text = Get-Content -LiteralPath $json.FullName -Raw
    foreach ($fact in @('q203_done', 'sq027_panam_lover')) {
        $writes = [regex]::Matches($text, '"\$type":\s*"questSetVar_NodeType"[^{}]*?"factName":\s*"' + $fact + '"')
        Assert-True ($writes.Count -eq 0) "$($json.Name) writes the protected fact $fact"
    }
}

# ---------------------------------------------------------------- Redscript against the installed mod set

& (Join-Path $PSScriptRoot 'compile-redscript.ps1') -GameDirectory $gameDirectory
if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) {
    throw 'Build validation failed: Redscript compilation against the installed mod set failed.'
}

Write-Output 'Build validation passed: Tower quest, close-range start, voiced dialogue, Panam performance, synchronized kiss, both exits, camera cleanup, manifest, test entry points, companion layer rules, voice bank, compatibility invariants and the installed-mod-set Redscript compile.'
