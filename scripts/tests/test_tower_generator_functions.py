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
$wanted = @('Get-SceneNode', 'Set-SocketDestination', 'New-TowerEntryReceipt',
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
$receipt = New-TowerEntryReceipt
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
        self.assertEqual(node['outputSockets'][0]['destinations'][0]['nodeId']['id'], 593)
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


if __name__ == '__main__':
    unittest.main()
