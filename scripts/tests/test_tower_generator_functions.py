"""Exercise the production Tower transformations in memory, without a build.

Only named PowerShell function definitions are loaded through its parser. The
generator entry points, WolvenKit, archive writes and game are never invoked.
The full resource tests separately check generated and round-tripped graphs.
"""
import base64
import importlib.util
import json
from pathlib import Path
import shutil
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('tower_generator_helpers', ROOT / 'scripts/prepare-affection-scene.py')
a = importlib.util.module_from_spec(spec)
spec.loader.exec_module(a)


def walk(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


class TowerGeneratorFunctionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        executable = shutil.which('pwsh')
        if not executable:
            raise unittest.SkipTest('PowerShell 7 is required for generator-function tests.')
        # Paths are data for ConvertFrom-Json, never interpolated as commands.
        path_json = json.dumps(str(ROOT)).replace("'", "''")
        harness = r'''
$ErrorActionPreference = 'Stop'
$workspace = ConvertFrom-Json '__ROOT__'
$workspaceRoot = $workspace
$wanted = @('Get-SceneNode', 'Set-SocketDestination', 'New-TowerEntryReceipt',
            'Copy-TowerStagingNode', 'New-TowerStagingNodes',
            'Set-TowerSectionActorBehaviors', 'Set-TowerKissPlayerOrigin',
            'Set-TowerKissChoiceCondition', 'New-TowerInterruptionLock')
$loaded = @()
foreach ($file in @('prepare-tower-reunion-scene.ps1', 'generate-quest-assets.ps1')) {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $workspace "scripts/$file"), [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw ($errors | Out-String) }
    $definitions = $ast.FindAll({ param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
    }, $true)
    foreach ($definition in $definitions | Where-Object { $_.Name -in $wanted }) {
        Invoke-Expression $definition.Extent.Text
        $loaded += $definition.Name
    }
}
if (@($loaded | Sort-Object -Unique).Count -ne $wanted.Count) { throw 'Missing production helper.' }
$scene = Get-Content -LiteralPath (Join-Path $workspace 'research/vanilla_sq027_json/sq027_09_new_camp_wakeup.scene.json') -Raw | ConvertFrom-Json -Depth 100
$nodes = $scene.Data.RootChunk.sceneGraph.Data.graph
$nativeGraph = $nodes | ConvertTo-Json -Depth 100 -Compress
$receipt = New-TowerEntryReceipt
$staging = @(New-TowerStagingNodes)
if (($nodes | ConvertTo-Json -Depth 100 -Compress) -ne $nativeGraph) { throw 'Staging changed a native node.' }
$nativeReceipt = $nodes | Where-Object { $_.Data.nodeId.id -eq 2517 } | Select-Object -First 1
$kiss = Get-SceneNode 600
$nativeKiss = $kiss | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
Set-TowerKissPlayerOrigin $kiss
$choice = Get-SceneNode 596
$nativeChoice = $choice | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
Set-TowerKissChoiceCondition $choice
$section = $nodes | Where-Object { $_.Data.nodeId.id -eq 593 } | Select-Object -First 1
$unused = $nodes | Where-Object { $_.Data.nodeId.id -eq 598 } | Select-Object -First 1
$end = $nodes | Where-Object { $_.Data.nodeId.id -eq 238 } | Select-Object -First 1
$nativeSection = $section | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
foreach ($socket in $section.Data.outputSockets) { $socket.destinations = @() }
Set-SocketDestination $section.Data.outputSockets[0] 238
$nodes = @($section, $unused, $end)
Set-TowerSectionActorBehaviors 593
$sourceSockets = @(
    [pscustomobject]@{ HandleId='66'; Data=[pscustomobject]@{ '$type'='questSocketDefinition'; connections=@(); name=[pscustomobject]@{ '$type'='CName'; '$storage'='string'; '$value'='Default INT' }; type='Output' } },
    [pscustomobject]@{ HandleId='67'; Data=[pscustomobject]@{ '$type'='questSocketDefinition'; connections=@(); name=[pscustomobject]@{ '$type'='CName'; '$storage'='string'; '$value'='Default RET' }; type='Output' } }
)
$interruptLock = New-TowerInterruptionLock 10 4400 0 $sourceSockets[0]
$returnLock = New-TowerInterruptionLock 11 4410 1 $sourceSockets[1]
$interruptReceipt = New-TowerInterruptionLock 12 4420 1 $interruptLock.Data.sockets[1] 'phe_tower_scene_int_count' 0
$returnReceipt = New-TowerInterruptionLock 13 4430 1 $returnLock.Data.sockets[1] 'phe_tower_scene_ret_count' 0
$phase = [pscustomobject]@{ Data=[pscustomobject]@{ RootChunk=[pscustomobject]@{
    graph=[pscustomobject]@{ Data=[pscustomobject]@{ nodes=@(
        [pscustomobject]@{ HandleId='400'; Data=[pscustomobject]@{ '$type'='questSceneNodeDefinition'; id=4; sockets=$sourceSockets } },
        $interruptLock, $returnLock, $interruptReceipt, $returnReceipt
    ) } }
} } }
[pscustomobject]@{ entry=$receipt; entryTemplate=$nativeReceipt;
    staging=$staging; nativeHandles=@([regex]::Matches($nativeGraph, '"HandleId"\s*:\s*"([0-9]+)"') | ForEach-Object { $_.Groups[1].Value });
    section=$section; sectionTemplate=$nativeSection; unused=$unused; phase=$phase;
    kiss=$kiss; kissTemplate=$nativeKiss; choice=$choice; choiceTemplate=$nativeChoice } |
    ConvertTo-Json -Depth 100 -Compress
'''.replace('__ROOT__', path_json)
        encoded = base64.b64encode(harness.encode('utf-16-le')).decode('ascii')
        result = subprocess.run([executable, '-NoLogo', '-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
                                cwd=ROOT, text=True, capture_output=True, check=False, timeout=30)
        if result.returncode:
            raise AssertionError(result.stderr or result.stdout)
        cls.fixture = json.loads(result.stdout.lstrip('\ufeff'))

    def test_entry_receipt_has_fresh_handles_and_only_own_increment(self):
        node = self.fixture['entry']['Data']
        self.assertEqual((node['$type'], node['nodeId']['id'], node['questNode']['Data']['id']),
                         ('scnQuestNode', 4000, 4000))
        mutation = node['questNode']['Data']['type']['Data']
        self.assertEqual((mutation['factName'], mutation['setExactValue'], mutation['value']),
                         ('phe_tower_scene_entered_count', 0, 1))
        self.assertEqual(node['outputSockets'][0]['destinations'][0]['nodeId']['id'], 4002)
        defined = [x['HandleId'] for x in walk(self.fixture['entry']) if 'HandleId' in x]
        references = [x['HandleRefId'] for x in walk(self.fixture['entry']) if 'HandleRefId' in x]
        self.assertEqual(len(defined), len(set(defined)))
        self.assertTrue(all(int(handle) >= 900000 for handle in defined))
        self.assertTrue(set(references) <= set(defined))
        self.assertEqual(node['isockMappings'], self.fixture['entryTemplate']['Data']['isockMappings'])
        self.assertEqual(node['osockMappings'], self.fixture['entryTemplate']['Data']['osockMappings'])

    def test_only_reachable_actor_behaviors_change(self):
        section = self.fixture['section']['Data']
        native = self.fixture['sectionTemplate']['Data']
        self.assertEqual(section['actorBehaviors'],
                         [x for x in native['actorBehaviors'] if x['actorId']['id'] in (0, 8)])
        self.assertEqual(section['events'], native['events'])
        self.assertEqual([x['actorId']['id'] for x in self.fixture['unused']['Data']['actorBehaviors']],
                         [8, 0, 1, 2, 3, 4, 5, 6, 7])

    def test_interrupt_return_chains_are_disjoint_own_leaf_receipts(self):
        index, edges = a.phase_graph(self.fixture['phase'])
        self.assertEqual(edges, {(4, 'Default INT', 10, 'In'), (4, 'Default RET', 11, 'In'),
                                 (10, 'Out', 12, 'In'), (11, 'Out', 13, 'In')})
        for ident, fact, exact, value in ((10, 'phe_epilogue_active', 1, 0),
                                          (11, 'phe_epilogue_active', 1, 1),
                                          (12, 'phe_tower_scene_int_count', 0, 1),
                                          (13, 'phe_tower_scene_ret_count', 0, 1)):
            mutation = index[ident]['type']['Data']
            self.assertEqual((mutation['factName'], mutation['setExactValue'], mutation['value']),
                             (fact, exact, value))
        self.assertFalse(any(edge[0] in (12, 13) for edge in edges))

    def test_kiss_changes_only_v_origin_to_exact_panam_frame(self):
        actual = self.fixture['kiss']
        expected = self.fixture['kissTemplate']
        bodies = [e['Data'] for e in actual['events'] if e['Data']['$type'] == 'scnPlaySkAnimEvent']
        self.assertEqual({e['performer']['id'] for e in bodies}, {1, 2049})
        marker = next(e['Data']['rootMotionData']['originMarker'] for e in expected['events']
                      if e['Data']['$type'] == 'scnPlaySkAnimEvent' and e['Data']['performer']['id'] == 2049)
        marker.update({'type': 'Entity', 'isMounted': 0})
        marker['nodeRef'].update({'$storage': 'uint64', '$value': '0'})
        marker['entityRef']['reference'].update({'$storage': 'string', '$value': '#panam'})
        marker['entityRef']['names'] = [{'$type': 'CName', '$storage': 'string', '$value': 'panam'}]
        self.assertEqual(actual, expected, 'paired offsets, native tracks, camera settings or Panam changed')

    def test_only_physical_choice_requires_current_safe_space(self):
        actual = self.fixture['choice']
        expected = self.fixture['choiceTemplate']
        condition = expected['options'][0]['questCondition']['Data']['conditions'][0]
        condition['Data']['type']['Data']['factName'] = 'phe_tower_kiss_space_clear'
        expected['options'][0]['questCondition'] = condition
        expected['options'][1]['questCondition'] = None
        self.assertEqual(actual, expected)
        mutation = condition['Data']['type']['Data']
        self.assertEqual((mutation['comparisonType'], mutation['value']), ('Greater', 0))

    def stage_index(self):
        return {item['Data']['nodeId']['id']: item['Data'] for item in self.fixture['staging']}

    @staticmethod
    def targets(node, name=0):
        return {(target['nodeId']['id'], target['isockStamp']['name'], target['isockStamp']['ordinal'])
                for socket in node['outputSockets'] if socket['stamp']['name'] == name
                for target in socket['destinations']}

    def test_acquisition_barrier_has_only_native_idle_and_timed_exit(self):
        stage = self.stage_index()
        self.assertEqual(set(stage), set(range(4001, 4018)))
        section = stage[4001]
        self.assertEqual(section['sectionDuration']['stu'], 250)
        self.assertEqual({x['actorId']['id'] for x in section['actorBehaviors']}, {0, 8})
        self.assertEqual([x['Data']['$type'] for x in section['events']],
                         ['scnPlaySkAnimEvent', 'scnGameplayTransitionEvent', 'scneventsSocket'])
        body, transition, signal = [x['Data'] for x in section['events']]
        self.assertEqual((body['actorComponent']['$value'], body['performer']['id']), ('body', 1))
        self.assertEqual(body['animName']['Data']['unk1'][0]['$value'], 'stand__rh_on_hip__01')
        self.assertEqual((body['startTime'], body['duration'], body['rootMotionData']['enabled']), (0, 250, 0))
        self.assertEqual((body['convertToAdditive'], body['animData']['weight']), (0, 1))
        self.assertIsNone(body['poseBlendOutWorkspot'])
        self.assertEqual((transition['performer']['id'], transition['vehState'], transition['startTime'],
                          transition['duration']), (1, 'IdleStand', 249, 0))
        self.assertIsNone(transition['scalingData'])
        self.assertEqual((signal['startTime'], signal['osockStamp']['name'], signal['osockStamp']['ordinal']),
                         (249, 0, 0))
        self.assertEqual(self.targets(section), {(4000, 0, 1)})
        for event in section['events']:
            self.assertNotIn(event['Data']['$type'], ('scnUnmountEvent', 'scnDialogLineEvent',
                                                      'scnWorkspotEvent', 'scnCameraEvent'))

    def test_movement_is_exact_actor_native_navigation_to_local_player(self):
        stage = self.stage_index()
        command = stage[4003]['questNode']['Data']
        self.assertEqual(command['$type'], 'questMovePuppetNodeDefinition')
        reference = command['entityReference']
        self.assertEqual((reference['reference']['$value'], [x['$value'] for x in reference['names']]),
                         ('#panam', ['panam']))
        params = command['nodeParams']['Data']
        self.assertEqual(params['$type'], 'questMoveToParams')
        for key in ('movementTargetRef', 'facingTargetRef'):
            target = params[key]['Data']
            self.assertEqual((target['refLocalPlayer'], target['mainPlayerObject']), (1, 0))
            self.assertEqual(target['entityReference']['reference']['$value'], '0')
            self.assertEqual(target['entityReference']['names'], [])
        self.assertEqual((params['movementType'], params['desiredDistanceFromTarget']), ('Walk', 1.5))
        for key in ('finishWhenDestinationReached', 'useStart', 'useStop', 'rotateEntityTowardsFacingTarget'):
            self.assertEqual(params[key], 1, key)
        for key in ('ignoreNavigation', 'ignoreInCombat', 'executeWhileDespawned', 'repeatCommandOnInterrupt'):
            self.assertEqual(params[key], 0, key)
        self.assertEqual(self.targets(stage[4003]), {(4006, 0, 1)})
        self.assertFalse(any('Teleport' in x.get('$type', '') or 'Spawn' in x.get('$type', '')
                             for x in walk(self.fixture['staging'])))

    def test_early_command_return_requires_independent_ready_before_reconciliation(self):
        stage = self.stage_index()
        self.assertEqual(self.targets(stage[4002]), {(4012, 0, 1), (4004, 0, 1), (4005, 0, 1)})
        self.assertEqual(self.targets(stage[4012]), {(4013, 0, 1)})
        self.assertEqual(self.targets(stage[4013]), {(4014, 0, 1)})
        self.assertEqual(self.targets(stage[4014]), {(4007, 0, 1), (4015, 0, 1)})
        moved = stage[4006]['questNode']['Data']['type']['Data']
        self.assertEqual((moved['factName'], moved['setExactValue'], moved['value']),
                         ('phe_tower_stage_move_done', 1, 1))
        self.assertEqual(self.targets(stage[4006]), {(4007, 0, 1)})
        condition = stage[4007]['questNode']['Data']['condition']['Data']['type']['Data']
        self.assertEqual((condition['factName'], condition['comparisonType'], condition['value']),
                         ('phe_tower_stage_ready', 'Greater', 0))
        self.assertEqual(self.targets(stage[4007]), {(4008, 0, 0)})
        self.assertEqual(self.targets(stage[4008]), {(4009, 0, 1)})
        self.assertEqual(self.targets(stage[4008], 1), {(4004, 0, 0), (4005, 0, 0), (4016, 0, 0)})
        completed = stage[4009]['questNode']['Data']['type']['Data']
        self.assertEqual((completed['factName'], completed['setExactValue'], completed['value']),
                         ('phe_tower_stage_completed_count', 0, 1))
        self.assertEqual(self.targets(stage[4009]), {(593, 0, 0)})

    def test_optional_step_reports_completion_without_blocking_the_safe_reply(self):
        stage = self.stage_index()
        step = stage[4016]['questNode']['Data']
        original = stage[4003]['questNode']['Data']
        self.assertEqual(step['entityReference'], original['entityReference'])
        params = dict(step['nodeParams']['Data'])
        expected = dict(original['nodeParams']['Data'], desiredDistanceFromTarget=.85)
        for key in ('movementTargetRef', 'facingTargetRef'):
            self.assertEqual(params.pop(key)['Data'], expected.pop(key)['Data'])
        self.assertEqual(params, expected)
        self.assertEqual(self.targets(stage[4015]), {(4007, 0, 1), (4016, 0, 1), (4003, 0, 1)})
        self.assertEqual(self.targets(stage[4016]), {(4017, 0, 1)})
        self.assertEqual(self.targets(stage[4017]), set())
        self.assertEqual(stage[4017]['questNode']['Data']['type']['Data'],
                         stage[4006]['questNode']['Data']['type']['Data'])

    def test_timeout_and_abort_cancel_only_owned_staging_and_exit_without_credit(self):
        stage = self.stage_index()
        abort = stage[4004]['questNode']['Data']['condition']['Data']['type']['Data']
        self.assertEqual((abort['factName'], abort['comparisonType'], abort['value']),
                         ('phe_tower_stage_abort', 'Greater', 0))
        delay = stage[4005]['questNode']['Data']['condition']['Data']['type']['Data']
        self.assertEqual((delay['$type'], delay['hours'], delay['minutes'], delay['seconds'], delay['miliseconds']),
                         ('questRealtimeDelay_ConditionType', 0, 0, 35, 0))
        self.assertEqual(self.targets(stage[4004]), {(4010, 0, 0)})
        self.assertEqual(self.targets(stage[4005]), {(4010, 0, 0)})
        self.assertEqual(self.targets(stage[4010]), {(4011, 0, 0)})
        self.assertEqual(self.targets(stage[4010], 1), {(4003, 0, 0), (4004, 0, 0), (4005, 0, 0),
                                                       (4007, 0, 0), (4013, 0, 0), (4016, 0, 0)})
        self.assertEqual((stage[4011]['$type'], stage[4011]['type'], stage[4011]['outputSockets']),
                         ('scnEndNode', 'Terminating', []))
        # Every cut targets a native CutDestination socket, never its In socket.
        for source in (4008, 4010):
            for ident, name, ordinal in self.targets(stage[source], 1):
                self.assertEqual(stage[ident]['isockMappings'][ordinal]['$value'], 'CutDestination')

    def test_all_added_handles_and_event_ids_are_unique_and_self_contained(self):
        added = [self.fixture['entry']] + self.fixture['staging']
        defined = [x['HandleId'] for x in walk(added) if 'HandleId' in x]
        refs = [x['HandleRefId'] for x in walk(added) if 'HandleRefId' in x]
        self.assertEqual(len(defined), len(set(defined)))
        self.assertTrue(set(defined).isdisjoint(self.fixture['nativeHandles']))
        self.assertTrue(set(refs) <= set(defined))
        event_ids = [x['id'] for x in walk(added) if x.get('$type') == 'scnSceneEventId']
        self.assertEqual(len(event_ids), len(set(event_ids)))


if __name__ == '__main__':
    unittest.main()
