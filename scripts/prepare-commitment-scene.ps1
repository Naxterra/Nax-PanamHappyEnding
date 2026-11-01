#Requires -Version 7
[CmdletBinding()]
param()

# Builds the commitment scene from the vanilla q114_05 "quiet place" scene: Panam and V alone on the
# cliff above the Aldecaldo camp.
#
# The first commitment scene copied Panam's part of the clan initiation (q114_04). Her movements
# and look-ats there were made for a crowd, so without the clan she looked into the air, popped in
# and jumped between sections (1 November 2026). The quiet place is a two-person scene: every
# look-at of Panam's in the sections used here points at V or at the view.
#
# Path used:
#   start -> Panam takes her seat on the cliff (workspot 540) -> choice to sit (with the native "Don't just stand there.
#   Have a seat." reminder)
#   (V sits) -> choice: "[Hug] I could sit here with you forever." (native embrace, "I think I'd like
#   that." / "You have no idea how much I needed that."), "An enny for your thoughts?" (her story
#   about her first night up there, then back to the choice) or "Time to head back?"
#   -> native fade to black -> end, without the native HUD hide and music silence.
# Left out: the talk about the next day's raid, the q114 journal and mappin nodes, and the wait for
# the q114 world workspot. Nodes stay in the file, unreachable, because the scene's tables point at
# them by id (removing nodes crashed the first initiation build).
$ErrorActionPreference = 'Stop'
$workspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$projectDirectory = Join-Path $workspaceRoot 'panam-happy-ending'
$source = Join-Path $workspaceRoot 'research\vanilla_q114_json\q114_05_quiet_place.scene.json'
$buildDirectory = Join-Path $projectDirectory '_build\commitment-scene'
$buildJson = Join-Path $buildDirectory 'commitment.scene.json'
$destinationDirectory = Join-Path $projectDirectory 'source\archive\panam_happy_ending\scenes'
$destination = Join-Path $destinationDirectory 'commitment.scene'
$wkit = Join-Path $PSScriptRoot 'wkit.ps1'

$sceneMarker = '#q114_05_sm_quiet_place'
$panamName = 'phe_commitment_panam'
$startNodeId = 34
# questUseWorkspot: Panam sits on her cliff spot. Its workspot instance is placed relative to the
# scene marker and jumps her there. The first quiet-place build used 528, which sits her wherever
# she stands, and relied on a spawn offset on the cliff. In game (1 November 2026) no Panam was
# found there, so she now spawns on the marker itself (on solid ground) and 540 seats her.
$sitNodeId = 540
$inviteNodeId = 797       # "Don't just stand there. Have a seat."
$sitChoiceId = 149
$bothSeatedNodeId = 941   # waits for V's sit animation and the chosen sit line
$mainChoiceId = 450
$storyNodeId = 448
$hugOptionId = 3842
$endNodeId = 671
$endAudioId = 579         # "q114_quiet_place_end" mix, then the fade and the HUD hide
$fadePauseId = 956
$musicSilenceId = 951     # no_exploration_music_START
$fadeId = 899             # eyes_closing_slow, then the end
$hudHideId = 998          # pause before the HUD hide (997)
# Panam spawns on the scene marker. The marker is in the garage below the cliff, so the spawn
# position is always valid ground.
$panamOffset = @{ X = 0.0; Y = 0.0; Z = 0.0 }

if (-not (Test-Path -LiteralPath $source)) {
    throw "The extracted vanilla quiet-place scene is missing: $source"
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
    return $node.Data
}

function Set-Destinations($socket, [int[]] $targets) {
    $socket.destinations = @($targets | ForEach-Object {
        [pscustomobject]@{
            '$type' = 'scnInputSocketId'
            isockStamp = [pscustomobject]@{ '$type' = 'scnInputSocketStamp'; name = 0; ordinal = 0 }
            nodeId = [pscustomobject]@{ '$type' = 'scnNodeId'; id = $_ }
        }
    })
}

function Get-Socket($node, [int] $name, [int] $ordinal) {
    $socket = $node.outputSockets | Where-Object { $_.stamp.name -eq $name -and $_.stamp.ordinal -eq $ordinal } | Select-Object -First 1
    if (-not $socket) {
        throw "Node $($node.nodeId.id) has no output socket $name.$ordinal."
    }
    return $socket
}

# Panam is spawned by the scene on her cliff spot. The persistent #panam that the vanilla scene
# used may be hidden or moved by other mods, as in the Tower scene.
$panam = $root.actors | Where-Object { $_.actorId.id -eq 0 } | Select-Object -First 1
if (-not $panam -or $panam.actorName -ne 'Panam') {
    throw 'The native quiet-place scene no longer has Panam as actor 0.'
}
$panam.acquisitionPlan = 'spawnDespawn'
$panam.specCharacterRecordId = [pscustomobject]@{ '$type' = 'TweakDBID'; '$storage' = 'string'; '$value' = 'Character.Panam' }
$params = $panam.spawnDespawnParams
$params.appearance.'$value' = 'default'
$params.alwaysSpawned = 1
$params.dynamicEntityUniqueName.'$value' = $panamName
$params.findInWorld = 0
$params.forceMaxVisibility = 1
$params.keepAlive = 0
$params.prefetchAppearance = 1
$params.spawnMarkerNodeRef = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'string'; '$value' = $sceneMarker }
$params.spawnMarkerType = 'Global'
$params.spawnOnStart = 1
$params.spawnOffset.position.X = $panamOffset.X
$params.spawnOffset.position.Y = $panamOffset.Y
$params.spawnOffset.position.Z = $panamOffset.Z
$params.specRecordId = [pscustomobject]@{ '$type' = 'TweakDBID'; '$storage' = 'string'; '$value' = 'Character.Panam' }
$params.validateSpawnPostion = 1
foreach ($actor in $root.actors | Where-Object { $_.actorId.id -ne 0 }) {
    $actor.spawnDespawnParams.spawnOnStart = 0
    $actor.spawnDespawnParams.alwaysSpawned = 0
}

# Workspot steps that addressed the persistent #panam now address the scene's own Panam.
$retargeted = 0
foreach ($node in $graph.graph) {
    $definition = $node.Data.questNode.Data
    if ($definition -and $definition.'$type' -eq 'questUseWorkspotNodeDefinition' -and $definition.entityReference.reference.'$value' -eq '#panam') {
        $definition.entityReference.reference = [pscustomobject]@{ '$type' = 'NodeRef'; '$storage' = 'uint64'; '$value' = '0' }
        $definition.entityReference.names = @()
        $definition.entityReference.dynamicEntityUniqueName.'$value' = $panamName
        $retargeted += 1
    }
}
if ($retargeted -eq 0) {
    throw 'No workspot step for Panam was found to retarget.'
}

$start = Get-SceneNode $startNodeId
$sit = Get-SceneNode $sitNodeId
$sitChoice = Get-SceneNode $sitChoiceId
$bothSeated = Get-SceneNode $bothSeatedNodeId
$mainChoice = Get-SceneNode $mainChoiceId

# start -> Panam sits -> sit choice. The sit choice waits until V comes up to her. Its native
# reminder output still plays "Don't just stand there. Have a seat." while V hesitates, so the
# invitation is heard in context, not while V is still down in the camp.
Set-Destinations (Get-Socket $start 0 0) @($sitNodeId)
foreach ($socket in $sit.outputSockets) {
    $socket.destinations = @()
}
Set-Destinations (Get-Socket $sit 0 0) @($sitChoiceId)
if ((@((Get-Socket $sitChoice 6 0).destinations).nodeId.id) -ne $inviteNodeId) {
    throw 'The sit choice no longer reminds V with the invitation.'
}

# After both are seated, go straight to the choice on the cliff instead of the raid talk.
Set-Destinations (Get-Socket $bothSeated 0 0) @($mainChoiceId)

# "An enny for your thoughts?" leads to her story directly. The pause in between checked a section
# of the original scene path and could wait for ever in the copy.
Set-Destinations (Get-Socket $mainChoice 0 2) @($storyNodeId)

# The hug option is shown without the q114 romance fact. The epilogue only runs for the romance.
$hugOption = $mainChoice.options | Where-Object { $_.screenplayOptionId.id -eq $hugOptionId }
if (-not $hugOption) {
    throw 'The hug option of the cliff choice was not found.'
}
$hugOption.questCondition = $null

# The native end leads into q114's next morning, so it hides the HUD (997) and silences the
# exploration music (951) for that cutscene. Here gameplay continues after the fade, so both are
# skipped: the end-of-scene audio (579) goes to the fade only, and the fade follows its pause
# directly. The closed-eyes effect of the fade and the breathing effect of sitting (924) are
# cleared by PHEEpilogue when the scene ends.
$endAudio = Get-SceneNode $endAudioId
$fadePause = Get-SceneNode $fadePauseId
if (@((Get-Socket $endAudio 0 0).destinations).nodeId.id -notcontains $hudHideId) {
    throw 'The end of the quiet-place scene no longer hides the HUD where expected.'
}
Set-Destinations (Get-Socket $endAudio 0 0) @($fadePauseId)
if ((@((Get-Socket $fadePause 0 0).destinations).nodeId.id) -ne $musicSilenceId) {
    throw 'The end of the quiet-place scene no longer silences the music where expected.'
}
Set-Destinations (Get-Socket $fadePause 0 0) @($fadeId)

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

# The screenplay, voice data, lipsync names and localization stay native.

New-Item -ItemType Directory -Force -Path $buildDirectory, $destinationDirectory | Out-Null
$scene | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $buildJson -Encoding utf8
& $wkit cr2w $buildJson --deserialize --outpath $destinationDirectory --verbosity Minimal
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $destination)) {
    throw 'WolvenKit could not build the commitment scene.'
}
Write-Output "Generated commitment scene (quiet place): $destination ($retargeted workspot steps retargeted to the scene's Panam)."
