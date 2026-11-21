#Requires -Version 7
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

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

# Silent WEMs are Wwise Vorbis audio, not CR2W containers. Their headers and exact
# durations are validated by the presentation suite instead of the serializer.
& python -B -I (Join-Path $PSScriptRoot 'tests/test_resource_serialization.py')
if ($LASTEXITCODE -ne 0) { throw 'Resource serialization regression checks failed.' }
& (Join-Path $PSScriptRoot 'serialize-resources.ps1') -SourceDirectory $sourceArchive -OutputDirectory $validationDirectory

$scene = Get-Content -LiteralPath (Get-OnlyFile 'tower_reunion.scene.json') -Raw | ConvertFrom-Json -Depth 100
$root = $scene.Data.RootChunk

$panam = @($root.actors | Where-Object { $_.actorId.id -eq 0 })
Assert-True ($panam.Count -eq 1) 'Tower scene must contain exactly one Panam actor 0'
Assert-True ($panam[0].acquisitionPlan -eq 'spawnSet') 'Tower must acquire the existing native camp entry'
$johnnyActor = @($root.actors | Where-Object { $_.actorName -eq 'Johnny' })
Assert-True ($johnnyActor.Count -eq 1 -and $johnnyActor[0].spawnDespawnParams.spawnOnStart -eq 0 -and $johnnyActor[0].spawnDespawnParams.alwaysSpawned -eq 0) 'the Tower reunion scene must not spawn Johnny, because the Relic is gone after the Tower ending'
Assert-True ($panam[0].spawnSetParams.reference.'$value' -eq '#panam' -and $panam[0].spawnSetParams.entryName.'$value' -eq 'panam') 'Tower must use the exact native Panam spawn-set reference and entry'
Assert-True ($panam[0].spawnDespawnParams.isEnabled -eq 0 -and $panam[0].spawnDespawnParams.spawnOnStart -eq 0 -and $panam[0].spawnDespawnParams.alwaysSpawned -eq 0) 'Tower must never create a replacement Panam'

Assert-True ($root.entryPoints.Count -eq 1 -and $root.entryPoints[0].name.'$value' -eq 'phe_tower_reunion_in' -and $root.entryPoints[0].nodeId.id -eq 702) 'Tower scene entry point is invalid'
Assert-True ($root.exitPoints.Count -eq 2 -and $root.exitPoints[0].name.'$value' -eq 'phe_tower_reunion_out' -and $root.exitPoints[0].nodeId.id -eq 238 -and $root.exitPoints[1].name.'$value' -eq 'phe_tower_reunion_retry' -and $root.exitPoints[1].nodeId.id -eq 4011) 'Tower scene must separate performed completion from approach failure'

$start = Get-SceneNode $scene 702
$entryReceipt = Get-SceneNode $scene 4000
Assert-True ($start.outputSockets[0].destinations[0].nodeId.id -eq 4001) 'Tower scene must acquire its native actors before its entry receipt'
Assert-True ($entryReceipt.questNode.Data.type.Data.factName -eq 'phe_tower_scene_entered_count' -and $entryReceipt.questNode.Data.type.Data.setExactValue -eq 0 -and $entryReceipt.questNode.Data.type.Data.value -eq 1) 'Tower scene entry must increment only its own diagnostic receipt'
Assert-True ($entryReceipt.outputSockets[0].destinations[0].nodeId.id -eq 4002) 'Tower scene must stage the acquired resident before its voiced reassurance'
$stageComplete = Get-SceneNode $scene 4009
Assert-True ($stageComplete.questNode.Data.type.Data.factName -eq 'phe_tower_stage_completed_count' -and $stageComplete.questNode.Data.type.Data.setExactValue -eq 0 -and $stageComplete.outputSockets[0].destinations[0].nodeId.id -eq 593) 'Only acknowledged physical staging may enter reassurance'

$choice = Get-SceneNode $scene 596
$optionIds = @($choice.options | ForEach-Object { $_.screenplayOptionId.id })
Assert-True ($optionIds.Count -eq 2 -and $optionIds[0] -eq 1794 -and $optionIds[1] -eq 2050) 'Tower scene must expose exactly the native kiss and thanks choices'
$kissCondition = $choice.options[0].questCondition.Data
Assert-True ($kissCondition.'$type' -eq 'questFactsDBCondition' -and $kissCondition.type.Data.factName -eq 'phe_tower_kiss_space_clear' -and $kissCondition.type.Data.comparisonType -eq 'Greater' -and $kissCondition.type.Data.value -eq 0) 'Tower kiss must require current paired-space clearance'
Assert-True ($null -eq $choice.options[1].questCondition) 'Tower voiced thanks must remain available without kiss clearance'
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
$kissPlayer = @($kissAnims | Where-Object { $_.Data.performer.id -eq 2049 })[0].Data
Assert-True ($kissPlayer.animName.Data.unk1[0].'$value' -eq 'phe_kiss_player' -and $kissPlayer.cameraParallaxSpace -eq 'Trajectory') 'Tower player kiss must use the corrected trajectory camera'
$kissPlayerActor = @($root.playerActors | Where-Object { $_.actorId.id -eq 8 })
Assert-True ($kissPlayerActor.Count -eq 1) 'Tower scene must contain one player actor 8'
$kissReferences = $root.resouresReferences
$kissCameraSet = @($kissPlayerActor[0].bodyCinematicAnimSets | Where-Object {
    $kissReferences.cinematicAnimSets[$_.id].asyncAnimSet.DepotPath.'$value' -eq 'panam_happy_ending\animations\phe_kiss_player.anims' -and
    $kissReferences.cinematicAnimNames[$_.id].animationNames.'$value' -contains 'phe_kiss_player'
})
Assert-True ($kissCameraSet.Count -eq 1) 'Tower player actor must bind the corrected kiss camera asset once'
$kissOrigin = $kissPlayer.rootMotionData.originMarker
Assert-True ($kissOrigin.type -eq 'Entity' -and $kissOrigin.isMounted -eq 0 -and $kissOrigin.nodeRef.'$value' -eq '0' -and $kissOrigin.entityRef.reference.'$value' -eq '#panam' -and @($kissOrigin.entityRef.names).Count -eq 1 -and $kissOrigin.entityRef.names[0].'$value' -eq 'panam') 'Tower V kiss origin must follow the exact native resident instead of the old car marker'
Assert-True (@($kissDialogue.events | Where-Object {
    $_.Data.'$type' -eq 'scneventsVFXEvent' -and $_.Data.effectEntry.effectName.'$value' -eq 'blink_slow'
}).Count -eq 0) 'Tower kiss dialogue still blacks out at contact'
$kissDialogueLines = @($kissDialogue.events | Where-Object { $_.Data.'$type' -eq 'scnDialogLineEvent' } | ForEach-Object { $_.Data.screenplayLineId.id })
Assert-True ($kissDialogueLines.Count -eq 3 -and $kissDialogueLines[0] -eq 32001 -and $kissDialogueLines[1] -eq 32257 -and $kissDialogueLines[2] -eq 32513) 'kiss branch dialogue is incomplete'
Assert-True (@($kissDialogue.events | Where-Object { $_.Data.'$type' -match 'CameraParamsEvent' }).Count -eq 2) 'kiss branch camera events are missing'
Assert-True (@($kiss.outputSockets | Where-Object { $_.stamp.name -eq 0 -and $_.destinations.Count -eq 1 -and $_.destinations[0].nodeId.id -eq 1495 }).Count -eq 1) 'kiss branch does not enter camera cleanup'
Assert-True (@($kiss.outputSockets | Where-Object { $_.stamp.name -ne 0 -and $_.destinations.Count -gt 0 }).Count -eq 0) 'kiss branch still calls the vanilla persistent Panam cleanup'
Assert-True ($cameraReset.questNode.Data.type.Data.'$type' -eq 'questCameraClippingPlane_NodeType' -and $cameraReset.questNode.Data.type.Data.preset -eq 'Normal') 'kiss camera clipping reset is missing'
$cameraNear = Get-SceneNode $scene 1493
$armsCheck = Get-SceneNode $scene 4018
$armsCheckEnd = Get-SceneNode $scene 4019
Assert-True ($cameraNear.outputSockets[0].destinations[0].nodeId.id -eq 4018 -and $armsCheck.outputSockets[0].destinations[0].nodeId.id -eq 2422) 'the selected kiss must open its arms check before playing'
Assert-True ($cameraReset.outputSockets[0].destinations[0].nodeId.id -eq 4019 -and $armsCheckEnd.outputSockets[0].destinations[0].nodeId.id -eq 238) 'the kiss must close its arms check after the camera reset and before scene exit'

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
$arrivalCondition = (Get-QuestNode $arrival 6).condition.Data
Assert-True ($arrivalCondition.'$type' -eq 'questFactsDBCondition' -and $arrivalCondition.type.Data.factName -eq 'phe_tower_reunion_arrived' -and $arrivalCondition.type.Data.comparisonType -eq 'Greater' -and $arrivalCondition.type.Data.value -eq 0) 'native arrival gate must wait for the guarded script arrival'
# The fixed camp position bounds the area. Script arrival follows the exact
# native resident on the same floor and opens the own fact gate above.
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
Assert-True (@($lipRoot.scenePaths).Count -eq 1 -and @($lipRoot.sceneEntries).Count -eq 1 -and @($lipRoot.scenePreviewPaths).Count -eq 1) 'the lip-sync map must hold exactly the one mod scene'
$lipScenes = @(
    @{ Path = 'panam_happy_ending\scenes\tower_reunion.scene'; Set = 'sq027_09_new_camp_wakeup\\panam\.anims' }
)
foreach ($lipScene in $lipScenes) {
    $lipIndex = [array]::IndexOf(@($lipRoot.scenePaths | ForEach-Object { [string]$_ }), (Get-DepotPathHash $lipScene.Path))
    Assert-True ($lipIndex -ge 0) "the lip-sync map has no entry keyed to $($lipScene.Path)"
    Assert-True ((@($lipRoot.sceneEntries[$lipIndex].animSets.DepotPath.'$value') -join "`n") -match $lipScene.Set) "the lip-sync entry for $($lipScene.Path) has no Panam animation set"
}
Assert-True ($manifest.Contains('panam_happy_ending\localization\en-us\panam_happy_ending.lipmap')) 'the ArchiveXL manifest does not register the lip-sync map'

# The commitment happens at the fire with the Night City Allies companion. The q114 cliff scene
# was dropped on 1 November 2026 after three failed attempts in game: its marker lives in a q114
# world part that only loads during q114. Nothing of it may ship any more.
Assert-True (-not $manifest.Contains('commitment') -and -not (Get-ChildItem -LiteralPath $sourceArchive -Recurse -File | Where-Object { $_.Name -match 'commitment' })) 'the dropped cliff commitment scene or its phases still ship'

# Look-at data: WolvenKit 10 beta silently dropped every look-at part (head and eyes turning
# towards V) when it read scene exports written by WolvenKit 8.19. Each look-at request in the
# mod scenes must still carry its parts.
foreach ($sceneName in @('tower_reunion.scene.json')) {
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
Assert-True ($epilogueScript.Contains('if voice.Say(speaker, line, n"commitment") {') -and $epilogueScript.Contains('voice.OutcomeOf(this.m_lineRequest)') -and $epilogueScript.Contains('this.SetFactValue(n"phe_commitment_fire", progress);') -and $epilogueScript.Contains('QuietReason(player, presentationRequest)') -and $epilogueScript.Contains('this.m_lineStarted && voice.CurrentRequest() == this.m_lineRequest')) 'the fire commitment must wait for confirmed completed audio and external context, allowing only its own current presentation request'
Assert-True (-not ($epilogueScript -match 'SetFactValue\(n"phe_commitment_ready",\s*1\)|CliffSeat|#q114')) 'the epilogue script still drives the dropped cliff scene'
foreach ($category in @('epilogue_leave', 'epilogue_road', 'epilogue_welcome', 'commitment')) {
    Assert-True ($epilogueScript.Contains("n`"$category`"")) "the epilogue script never uses voice category $category"
}
Assert-True ((Get-QuestNode $arrival 8).type.Data.factName -eq 'phe_tower_reunion_arrived') 'arrival phase does not set the arrival fact'

# Replaced vanilla texts: only the Tower ending texts the owner approved (CHECKLIST.md item 2) may
# reuse a game key, and each must carry its new text. Every other key is in the mod's own ranges.
# The approved keys are fixed here, not read from the spec, and every key and secondary key must
# match the game's own entry as exported to research\vanilla_text\q307_panam_onscreens.json.
$approvedKeys = @('83221', '83222', '83223', '86492', '86493', '86494', '86495', '86496', '86497', '86498', '86499', '86500', '86501', '86502', '86503', '86504', '94349', '94350', '94351')
$approvedOverrides = @($epilogueSpec.vanilla_text_overrides.entries)
$vanillaTexts = (Get-Content -LiteralPath (Join-Path $workspaceRoot 'research\vanilla_text\q307_panam_onscreens.json') -Raw | ConvertFrom-Json).entries
foreach ($override in $approvedOverrides) {
    Assert-True ($approvedKeys -contains $override.primaryKey) "override $($override.primaryKey) is not one of the approved Tower ending texts"
    $vanilla = $vanillaTexts.PSObject.Properties[$override.primaryKey]
    Assert-True ($vanilla -and $vanilla.Value.secondaryKey -eq $override.secondaryKey) "override $($override.primaryKey) does not match the game's own entry $($override.secondaryKey)"
}
Assert-True (@($approvedOverrides.primaryKey | Select-Object -Unique).Count -eq $approvedOverrides.Count) 'a vanilla text is overridden twice'
$onscreenEntries = @((Get-Content -LiteralPath (Get-OnlyFile 'panam_happy_ending.json.json') -Raw | ConvertFrom-Json -Depth 50).Data.RootChunk.root.Data.entries)
foreach ($entry in $onscreenEntries) {
    $key = [decimal]$entry.primaryKey
    $own = $key -ge 4881732000000 -and $key -lt 4881733000000
    Assert-True ($own -or $approvedKeys -contains [string]$entry.primaryKey) "localization key $($entry.primaryKey) replaces a game text that is not an approved override"
}
foreach ($override in $approvedOverrides) {
    Assert-True ($override.secondaryKey -match '^Story-(base|ep1)-journal-contacts-(panam|q307_panam)-Q307_') "override $($override.primaryKey) is not one of Panam's Tower ending texts"
    $shipped = @($onscreenEntries | Where-Object { [string]$_.primaryKey -eq $override.primaryKey })
    Assert-True ($shipped.Count -eq 1 -and $shipped[0].femaleVariant -eq $override.text -and $shipped[0].maleVariant -eq $override.text) "approved override $($override.primaryKey) must appear once in the localization with its new text for female and male V"
}

# Partner layer: the evenings quest and her texts exist in the journal, and the scripts use every
# one of them and every partner voice category. Her texts are sent in one ordered thread.
$partnerScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHEPartner.reds') -Raw
$companionScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHECompanion.reds') -Raw
$partnerIds = @($epilogueSpec.partner_quest.id, $epilogueSpec.partner_quest.phase, $epilogueSpec.partner_conversation.id) + @($epilogueSpec.partner_quest.objectives.id) + @($epilogueSpec.partner_quest.objectives.mappin | Where-Object { $_ }) + @($epilogueSpec.partner_conversation.messages.id)
foreach ($id in $partnerIds) {
    Assert-True ($journalText.Contains("`"id`": `"$id`"")) "the journal has no partner entry $id"
    Assert-True ($partnerScript.Contains($id)) "the partner script never uses journal entry $id"
}
$textOrder = @([regex]::Matches($partnerScript, 'ArrayPush\(ids, "([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
Assert-True (($textOrder -join ',') -eq (@($epilogueSpec.partner_conversation.messages.id) -join ',')) 'the partner script must send her texts in the order of the conversation'
Assert-True ($partnerScript.Contains('GetFact(n"sq027_panam_lover")') -and -not ($partnerScript -match 'SetFact\(n"sq027_panam_lover"')) 'the partner layer must start from the base game romance fact and never write it'
foreach ($category in @('reunion', 'worried', 'drive_together', 'morning', 'night', 'quiet_moment', 'married', 'after_fight', 'affection')) {
    Assert-True ($companionScript.Contains("n`"$category`"")) "the companion never uses partner voice category $category"
}
Assert-True ($partnerScript.Contains('n"evening_invite"')) 'the partner script never uses the evening voice category'
# The recorded conversations the partner script plays by name must all exist in the selection.
$selectionNames = @((Get-Content -LiteralPath (Join-Path $projectDirectory 'source\voice\selection.json') -Raw | ConvertFrom-Json).categories.PSObject.Properties.Name)
foreach ($talk in @('evening_talk_1', 'evening_talk_2', 'evening_talk_3', 'morning_talk_1', 'morning_talk_2', 'affection_talk_1', 'affection_talk_2', 'affection_talk_3', 'affection_talk_4', 'affection_talk_5')) {
    Assert-True ($selectionNames -contains $talk) "the recorded conversation $talk is missing from the selection"
}
Assert-True ($partnerScript.Contains('RegisterScriptCallback(this, n"OnJournalStateChanged", gameJournalListenerType.State)') -and $partnerScript.Contains('PHEJobs.Get(game).Complete(quest, hash, player, panam, context)') -and $partnerScript.Contains('n"celebrate"') -and $partnerScript.Contains('StrBeginsWith(quest.GetId(), "phe_")')) 'jobs together must listen for finished quests, require shared participation and skip the mod''s own quests'
foreach ($context in 'quiet','fight','hurt') {
    foreach ($branch in 'open','first','second') {
        Assert-True ($selectionNames -contains "job_${context}_${branch}") "job dialogue is missing the $context $branch recording group"
    }
}

# Relationship model: her mood threads exist in the journal and are sent in their order, her cold
# lines and the make-up exchange are in the selection and used, and a cold Panam hides kiss, hug
# and hold from the Night City Allies menu.
$relationshipScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHERelationship.reds') -Raw
$moodThreads = @($epilogueSpec.mood_conversations)
Assert-True ($moodThreads.Count -eq 5) 'the epilogue source must have the five mood threads (missed evening, absence, joytoy, another romance, make-up)'
$moodOrder = @([regex]::Matches($relationshipScript, 'ArrayPush\(ids, "([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
Assert-True (($moodOrder -join ',') -eq (@($moodThreads.messages.id) -join ',')) 'the relationship model must send her mood texts in the order of their threads'
foreach ($thread in $moodThreads) {
    Assert-True ($journalText.Contains("`"id`": `"$($thread.id)`"")) "the journal has no mood thread $($thread.id)"
    Assert-True ($relationshipScript.Contains("contacts/panam/$($thread.id)")) "the relationship model never opens the mood thread $($thread.id)"
    foreach ($message in $thread.messages) {
        Assert-True ($journalText.Contains("`"id`": `"$($message.id)`"")) "the journal has no mood text $($message.id)"
    }
}
foreach ($category in @('cold', 'cold_greeting', 'makeup_talk_1')) {
    Assert-True ($selectionNames -contains $category) "her mood lines $category are missing from the selection"
    Assert-True (($relationshipScript + $partnerScript).Contains("n`"$category`"")) "her mood lines $category are never used"
}
Assert-True ($companionScript.Contains('relationship.Filter(category)')) 'her field lines do not follow her mood'
Assert-True ((Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHERomance.reds') -Raw).Contains('relationship.RefusesAffection()')) 'a cold Panam still offers kiss, hug and hold'
Assert-True (-not ($relationshipScript -match 'SetFact\(n"(sq027_panam_lover|phe_married)"')) 'the relationship model writes a story fact'

# Jealousy and anger: only the game's four joytoy payments count (never Automatic Love), the other
# romances are watched through their own facts and never Panam's, Meredith Stout's story quest is
# left out, a non-lethal takedown never counts, police count only while V is wanted, and her
# reaction lines exist.
$eventsScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHEEvents.reds') -Raw
foreach ($assignment in @('cheap_female_prostitute', 'cheap_male_prostitute', 'expensive_female_prostitute', 'expensive_male_prostitute')) {
    Assert-True ($eventsScript.Contains("t`"EconomicAssignment.$assignment`"")) "the joytoy payment $assignment is not detected"
}
Assert-True (-not ($eventsScript -match 't"DeviceContentAssignment')) 'the events treat Automatic Love as a joytoy'
$rivalFacts = @([regex]::Matches($eventsScript, 'ArrayPush\(facts, n"([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
Assert-True ($rivalFacts.Count -ge 4 -and -not ($rivalFacts | Where-Object { $_ -match 'panam|q003|stout' })) 'the other-romance facts include Panam or a story quest'
Assert-True ($eventsScript.Contains('Equals(evt.killType, gameKillType.Normal)')) 'a non-lethal takedown counts as a kill'
Assert-True ($eventsScript.Contains('GetHeatStageAsInt() > 0u')) 'police kills count without V being wanted'
Assert-True ($eventsScript.Contains('quests.UnregisterListener(')) 'the romance fact listeners are never removed'
# Everyday talk: every pool the director names exists in the selection and is used, her gifts
# are the game's own nomad items, and she gives at most one a game day.
$directorScript = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\resources\r6\scripts\PanamHappyEnding\PHEDirector.reds') -Raw
foreach ($category in @('dir_badlands', 'dir_city', 'dir_camp', 'dir_tease', 'dir_tired', 'dir_nudge', 'combat_bark', 'drive_start', 'gift')) {
    Assert-True ($selectionNames -contains $category) "her everyday lines $category are missing from the selection"
    Assert-True (($directorScript + $companionScript).Contains("n`"$category`"")) "her everyday lines $category are never used"
}
foreach ($item in @([regex]::Matches($directorScript, 't"(Items\.[A-Za-z0-9]+)"') | ForEach-Object { $_.Groups[1].Value })) {
    Assert-True ($item -match '^Items\.(PanamFood1|Nomads(Food|Drink|Alcohol)[12])$') "her gift $item is not one of the game's nomad items"
}
Assert-True ($companionScript.Contains('GetFact(n"phe_gift_day") == day + 1')) 'she can give more than one gift a game day'

# Bed/Wait distinction requires native popup tests. Matching an Apply wrapper's
# source text previously passed even when another mod bypassed that wrapper.

foreach ($category in @('jealous', 'violence')) {
    Assert-True ($selectionNames -contains $category) "her reaction lines $category are missing from the selection"
}
Assert-True ($eventsScript.Contains('n"jealous"')) 'her jealousy reaction is never requested'
# Violence is queued by the companion so existing speech cannot discard the objection.
Assert-True ($eventsScript.Contains('companion.OnWitnessedViolence();') -and $companionScript.Contains('this.m_priorityReaction = n"violence";') -and $companionScript.Contains('this.SpeakNow(this.m_priorityReaction, 30.0);')) 'her queued violence reaction is not wired to its recorded lines'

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
Assert-True (@($sceneQuestNode.sockets | Where-Object { $_.Data.name.'$value' -eq 'phe_tower_reunion_retry' }).Count -eq 1) 'scene failed-approach exit socket is missing'
Assert-True ((Get-QuestNode $scenePhase 6).type.Data.factName -eq 'phe_epilogue_active' -and (Get-QuestNode $scenePhase 6).type.Data.value -eq 0) 'scene cleanup does not clear the overlap lock'
Assert-True ((Get-QuestNode $scenePhase 8).type.Data.factName -eq 'phe_tower_reunion_scene_done') 'scene completion fact changed'
foreach ($spec in @(
    @{ Name = 'Default INT'; Node = 10; Value = 0; Receipt = 12; Fact = 'phe_tower_scene_int_count' },
    @{ Name = 'Default RET'; Node = 11; Value = 1; Receipt = 13; Fact = 'phe_tower_scene_ret_count' }
)) {
    $socket = @($sceneQuestNode.sockets | Where-Object { $_.Data.name.'$value' -eq $spec.Name })
    $lock = Get-QuestNode $scenePhase $spec.Node
    Assert-True ($socket.Count -eq 1 -and $socket[0].Data.connections.Count -eq 1) "Tower $($spec.Name) must update its overlap lock"
    $towerLockInput = $socket[0].Data.connections[0].Data.destination
    Assert-True (@($lock.sockets | Where-Object { $_.HandleRefId -eq $towerLockInput.HandleId }).Count -eq 1) "Tower $($spec.Name) is connected to the wrong node"
    Assert-True ($lock.'$type' -eq 'questFactsDBManagerNodeDefinition' -and $lock.type.Data.'$type' -eq 'questSetVar_NodeType' -and $lock.type.Data.factName -eq 'phe_epilogue_active' -and $lock.type.Data.setExactValue -eq 1 -and $lock.type.Data.value -eq $spec.Value) "Tower $($spec.Name) changes the wrong overlap lock"
    $lockOutput = @($lock.sockets | Where-Object { $_.Data.type -eq 'Output' })
    Assert-True ($lockOutput.Count -eq 1 -and $lockOutput[0].Data.name.'$value' -eq 'Out' -and $lockOutput[0].Data.connections.Count -eq 1) "Tower $($spec.Name) must flow only into its diagnostic receipt"
    $receiptInput = $lockOutput[0].Data.connections[0].Data.destination
    $receipt = Get-QuestNode $scenePhase $spec.Receipt
    Assert-True (@($receipt.sockets | Where-Object { $_.HandleRefId -eq $receiptInput.HandleId }).Count -eq 1 -and $receiptInput.Data.name.'$value' -eq 'In' -and $receiptInput.Data.type -eq 'Input') "Tower $($spec.Name) flows to the wrong diagnostic receipt"
    Assert-True ($receipt.'$type' -eq 'questFactsDBManagerNodeDefinition' -and $receipt.type.Data.'$type' -eq 'questSetVar_NodeType' -and $receipt.type.Data.factName -eq $spec.Fact -and $receipt.type.Data.setExactValue -eq 0 -and $receipt.type.Data.value -eq 1) "Tower $($spec.Name) must increment only its own diagnostic count"
    $receiptOutputs = @($receipt.sockets | Where-Object { $_.Data.type -eq 'Output' })
    Assert-True ($receiptOutputs.Count -eq 1 -and @($receiptOutputs | Where-Object { $_.Data.connections.Count -gt 0 }).Count -eq 0) "Tower $($spec.Name) receipt must be a leaf without completion or scene restart"
}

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
foreach ($name in @('PHELog.reds', 'PHEConfig.reds', 'PHEDeps.reds', 'PHEVoice.reds', 'PHECompanion.reds', 'PHEVoiceBank.reds', 'PHETowerArrival.reds', 'PHEEpilogue.reds', 'PHEPartner.reds')) {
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
foreach ($switch in @('companionVoice', 'greeting', 'combatCallouts', 'injuryCallouts', 'killReactions', 'stealthCallouts', 'subtitles', 'towerArrival', 'epilogue', 'rejoinAfterCommitment', 'partnerTalk', 'partnerTexts', 'partnerEvenings', 'partnerJobs', 'protectPanam', 'experimentalRomanceAnimations', 'faceV', 'sceneAffection', 'handHolding', 'moods', 'jealousy', 'everydayTalk', 'gifts', 'homeNights', 'packLines', 'verboseLog', 'debugNotifications')) {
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
# A field read straight off a call result (for example GetWorldPosition().Z) read garbage in game.
Assert-True (-not ($allScripts -match '\)\.[XYZW]\b')) 'a vector field is read directly from a call result, which read garbage in game'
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
# The generated bank must match the released selection, line for line and in order. build.ps1 does
# not rebuild the bank, so a selection edited without running build-voice-bank.ps1 stops here.
$packDirectory = Join-Path $projectDirectory 'source\voice\pack'
$packSpec = Get-Content -LiteralPath (Join-Path $packDirectory 'pack.json') -Raw | ConvertFrom-Json
$packIds = @($packSpec.lines.string_id)
$packRelease = @{}
foreach ($line in $packSpec.lines) {
    $release = if ($line.release_status) { [string]$line.release_status } else { 'draft' }
    Assert-True ($release -in @('established','approved','draft','rejected')) "the voice pack line $($line.string_id) has an unknown release status"
    $packRelease[$line.string_id] = $release
}
$selectionCategories = (Get-Content -LiteralPath (Join-Path $projectDirectory 'source\voice\selection.json') -Raw | ConvertFrom-Json).categories
foreach ($property in $selectionCategories.PSObject.Properties) {
    $category = $property.Name
    $block = [regex]::Match($bankTable, "(?s)if Equals\(name, n`"$([regex]::Escape($category))`"\) \{(.*?)\n    \}")
    Assert-True $block.Success "voice category $category has no lines in the bank table"
    $bankIds = @([regex]::Matches($block.Groups[1].Value, 'ArrayPush\(values, "([^"]+)"\)') | ForEach-Object { $_.Groups[1].Value })
    $selectedIds = @($property.Value | Where-Object { $packRelease[$_.string_id] -notin @('draft','rejected') } | ForEach-Object { $_.string_id })
    Assert-True (($bankIds -join ',') -eq ($selectedIds -join ',')) "voice category $category in the bank does not match selection.json. Run scripts\build-voice-bank.ps1."
}
$bankCategoryCount = ([regex]::Matches($bankTable, 'if Equals\(name, n"')).Count
Assert-True ($bankCategoryCount -eq @($selectionCategories.PSObject.Properties).Count) 'the voice bank has a category that selection.json no longer has. Run scripts\build-voice-bank.ps1.'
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

# The owner's voice pack: every pack line in the selection is in pack.json and has its audio in the
# pack folder and in the bank, gender variants have both takes, and every place that plays lines
# respects the switch.
foreach ($line in $packSpec.lines) {
    foreach ($file in @($line.file_f, $line.file_m) | Select-Object -Unique) {
        Assert-True (Test-Path -LiteralPath (Join-Path $packDirectory $file)) "the voice pack file $file is missing"
    }
    Assert-True ([bool]$line.file_differs_by_v_gender -eq ($line.file_f -ne $line.file_m)) "the voice pack line $($line.string_id) has inconsistent gender takes"
}
$selectionSpec = Get-Content -LiteralPath (Join-Path $projectDirectory 'source\voice\selection.json') -Raw | ConvertFrom-Json
foreach ($category in $selectionSpec.categories.PSObject.Properties) {
    foreach ($entry in $category.Value | Where-Object { $_.string_id -like 'phe_new_*' }) {
        Assert-True ($packIds -contains $entry.string_id) "the selection uses $($entry.string_id), which is not in the voice pack"
        $hasAudio = Test-Path -LiteralPath (Join-Path $bankDirectory "phe_vo_$($entry.string_id).ogg")
        if ($packRelease[$entry.string_id] -in @('draft','rejected')) {
            Assert-True (-not $hasAudio) "the bank still contains withheld audio for $($entry.string_id)"
        } else {
            Assert-True $hasAudio "the bank has no audio for $($entry.string_id)"
        }
    }
}
foreach ($user in @('PHECompanion.reds', 'PHEPartner.reds', 'PHEEpilogue.reds')) {
    Assert-True ($scripts[$user].Contains('PHEVoice.Usable(')) "$user plays lines without respecting the voice pack switch"
}

# Happy Ending compatibility invariants: none of these resources may be shipped or replaced.
$shipped = @(Get-ChildItem -LiteralPath $sourceArchive -Recurse -File | ForEach-Object { $_.FullName.Substring($sourceArchive.Length + 1) })
$approvedMitch='ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch.scene'
$approvedMitchFace='base\localization\en-us\lipsync\ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch\mitch.anims'
foreach ($resource in $shipped) {
    Assert-True ($resource.StartsWith('panam_happy_ending\') -or $resource -eq $approvedMitch -or $resource -eq $approvedMitchFace) "unapproved native resource replacement: $resource"
}
foreach ($forbidden in @('mq055', 'default_dialogs', 'panam_continued', 'encore', 'hotscene', 'q203_05_afterlife', 'q203_06_cosmos')) {
    Assert-True (-not ($shipped | Where-Object { $_ -match [regex]::Escape($forbidden) })) "the archive ships a protected resource matching '$forbidden'"
    Assert-True (-not $manifest.ToLowerInvariant().Contains($forbidden)) "the ArchiveXL manifest references a protected resource matching '$forbidden'"
}
# The Sun ending stays vanilla: the Sun hand-off scene and coordinator are no longer shipped.
foreach ($sunAsset in @('q203_02d_panam', 'sun_route_coordinator')) {
    Assert-True (-not ($shipped | Where-Object { $_ -match $sunAsset })) "the archive still ships the Sun asset $sunAsset"
    Assert-True (-not $manifest.Contains($sunAsset)) "the ArchiveXL manifest still references the Sun asset $sunAsset"
}

# Kiss, hug and greeting as scenes: the script needs its scene and quest phase, and the phase must
# be attached, or every request would despawn the companion for nothing.
Assert-True ([bool]($shipped | Where-Object { $_ -match 'panam_happy_ending.scenes.phe_affection\.scene$' })) 'the archive does not ship the affection scene phe_affection.scene'
Assert-True ([bool]($shipped | Where-Object { $_ -match 'panam_happy_ending.quest.phe_affection\.questphase$' })) 'the archive does not ship the affection quest phase phe_affection.questphase'
Assert-True ($manifest.Contains('phe_affection.questphase')) 'the ArchiveXL manifest does not attach the affection quest phase'

foreach ($actor in @('panam', 'player')) {
    $asset = Join-Path $sourceArchive "panam_happy_ending\animations\phe_holdhands_$actor.anims"
    $verified = Join-Path $projectDirectory "_build\handholding\compiled\phe_holdhands_$actor.anims"
    Assert-True ((Test-Path -LiteralPath $asset) -and (Test-Path -LiteralPath $verified)) "hand-holding $actor animation is missing"
    Assert-True ((Get-FileHash -LiteralPath $asset).Hash -eq (Get-FileHash -LiteralPath $verified).Hash) "hand-holding $actor animation differs from verified import"
}
$kissAsset = Join-Path $sourceArchive 'panam_happy_ending\animations\phe_kiss_player.anims'
$kissVerified = Join-Path $projectDirectory '_build\kiss-camera\compiled\phe_kiss_player.anims'
& python -B -I (Join-Path $PSScriptRoot 'tests/test_dialogue_coherence.py')
if ($LASTEXITCODE -ne 0) { throw 'Dialogue coherence regression checks failed.' }
Assert-True ((Test-Path -LiteralPath $kissAsset) -and (Test-Path -LiteralPath $kissVerified)) 'kiss camera animation is missing'
Assert-True ((Get-FileHash -LiteralPath $kissAsset).Hash -eq (Get-FileHash -LiteralPath $kissVerified).Hash) 'kiss camera animation differs from the verified import'
foreach ($suite in @('test_companion_recovery.py','test_companion_attention.py','test_companion_vehicle_lifecycle.py','test_companion_wait_home.py','test_companion_menu_home.py','test_affection_recovery.py','test_date_recovery.py','test_feature_controls.py','test_home_compatibility.py','test_partner_completion.py','test_dialogue_source_lifecycle.py','test_dialogue_variety.py','test_roadside_binding.py','test_voice_release_status.py','test_tower_generator_functions.py','test_tower_retry_phase.py','test_tower_arrival_geometry.py','test_tower_approach.py','test_tower_staging.py','test_commitment_reservation.py','test_commitment_controls.py','test_shared_job_reactions.py','test_job_conversation.py','test_private_home_lifecycle.py','test_companion_departure.py','test_tower_kiss_gate.py','test_camp_morning_resume.py')) {
    & python -B -I (Join-Path $PSScriptRoot ('tests\' + $suite))
    if ($LASTEXITCODE -ne 0) { throw "Recovery and feature checks failed: $suite" }
}

& python -I (Join-Path $PSScriptRoot 'tests\test_camp_meeting.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Camp meeting geometry and journal checks failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_shared_activities.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Shared activity journal, recording and context joins failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_tower_isolation.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Tower scene actor and quest isolation checks failed.'
}
& python -B -I (Join-Path $PSScriptRoot 'tests\test_tower_handoff.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Tower native actor lookup and companion return guards failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_affection_phase.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Affection lifecycle regression checks failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_affection_native_abort.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Affection native abort handback checks failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_affection_placement.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Affection placement regression checks failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_affection_ownership.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Affection ownership resource checks failed.'
}
& python -I (Join-Path $PSScriptRoot 'tests\test_affection_responses.py')
if ($LASTEXITCODE -ne 0) {
    throw 'Affection response recording checks failed.'
}

# Body language: her look at V is always removed again, never added in combat, and her lines come
# from the Panam closest to V. Her romance routines are changed in memory only.
$voiceScript = $scripts['PHEVoice.reds']
Assert-True ($voiceScript.Contains('LookAtRemoveEvent.QueueRemoveLookatEvent')) 'her look at V is never removed'
Assert-True ([regex]::Matches($voiceScript, 'this\.ReleaseLookAt\(\);').Count -ge 3) 'her look at V is not released before a new line, after a failed line and at the end of a line'
Assert-True ($voiceScript -match 'gamePSMCombat\.InCombat\)\s*\{\s*return;') 'she looks at V during combat'
Assert-True ($voiceScript.Contains('PHEDeps.StartLine(source,')) 'a line is not spoken by the Panam closest to V'
$romanceScript = $scripts['PHERomance.reds']
foreach ($clip in @('player_kisses_panam__01_female_average', 'player_embrancing_panam__look_at_stairs__01__panam', 'v_panam_final_goodbye_hug__01__panam')) {
    Assert-True ($romanceScript.Contains($clip)) "her romance routine clip $clip is missing"
}
Assert-True ($romanceScript.Contains('this.Restore(kiss, hold)')) 'switching her romance animations off does not restore the Night City Allies routines'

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

& python -B -I (Join-Path $PSScriptRoot 'tests/test_outings_resources.py')
if ($LASTEXITCODE -ne 0) { throw 'Independent date resource checks failed.' }

& python -B -I (Join-Path $PSScriptRoot 'tests/test_activity_deadlines.py')
if ($LASTEXITCODE -ne 0) { throw 'Partner activity deadline checks failed.' }

& python -B -I (Join-Path $PSScriptRoot 'tests/test_progression_handoffs.py')
if ($LASTEXITCODE -ne 0) { throw 'Story handoff and dialogue routing checks failed.' }

& python -I (Join-Path $PSScriptRoot 'tests\test_review_recovery.py')
if ($LASTEXITCODE -ne 0) { throw 'Dialogue and ownership recovery regression checks failed.' }

& (Join-Path $PSScriptRoot 'compile-redscript.ps1') -GameDirectory $gameDirectory
if ($LASTEXITCODE -ne 0 -and $null -ne $LASTEXITCODE) {
    throw 'Build validation failed: Redscript compilation against the installed mod set failed.'
}

Write-Output 'Build validation passed: Tower quest, close-range start, voiced dialogue, Panam performance, synchronized kiss, both exits, camera cleanup, manifest, test entry points, companion layer rules, voice bank, compatibility invariants and the installed-mod-set Redscript compile.'

