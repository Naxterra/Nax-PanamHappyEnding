"""Execute the production retry helpers against the real phase template.

This checks serialized graph identity and fact writes in memory. It does not
invoke the generator entry point, build assets or simulate native scene exit.
"""
import base64
import json
from pathlib import Path
import shutil
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[2]


def walk(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


class TowerRetryPhaseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        executable = shutil.which('pwsh')
        if not executable:
            raise unittest.SkipTest('PowerShell 7 is required for phase helper tests.')
        harness = r'''
$ErrorActionPreference = 'Stop'
$workspace = ConvertFrom-Json '__ROOT__'
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $workspace 'scripts/generate-quest-assets.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
$definitions = $ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst]
}, $true)
$wanted = @('New-TowerInterruptionLock', 'New-TowerRetryLoop', 'Resolve-TowerHandleOrder', 'Convert-TowerPhase')
$loaded = @()
foreach ($definition in $definitions | Where-Object { $_.Name -in $wanted }) {
    Invoke-Expression $definition.Extent.Text
    $loaded += $definition.Name
}
if (@($loaded | Sort-Object -Unique).Count -ne $wanted.Count) { throw 'Missing production retry helper.' }
$phase = Get-Content -LiteralPath (Join-Path $workspace 'panam-happy-ending/source/templates/sun_route_coordinator.questphase.json') -Raw |
    ConvertFrom-Json -Depth 100
$sceneNodes = $phase.Data.RootChunk.graph.Data.nodes
$before = $sceneNodes | ConvertTo-Json -Depth 100 | ConvertFrom-Json -Depth 100
$assignments = $ast.FindAll({ param($node)
    $node -is [System.Management.Automation.Language.AssignmentStatementAst]
}, $true)
# Execute the shipped socket declaration and integration statements, rather
# than supplying a fabricated Active socket to the helper under test.
$sceneSockets = @([pscustomobject]@{}, [pscustomobject]@{}, [pscustomobject]@{},
                  [pscustomobject]@{}, [pscustomobject]@{}, [pscustomobject]@{})
$retryDeclaration = @($assignments | Where-Object {
    $_.Left.Extent.Text -eq '$sceneSockets' -and $_.Extent.Text -match "'phe_tower_reunion_retry'"
})
if ($retryDeclaration.Count -ne 1) { throw 'Missing unique production retry output declaration.' }
Invoke-Expression $retryDeclaration[0].Extent.Text
$integration = @($assignments | Where-Object {
    $_.Left.Extent.Text -in @('$phaseInput', '$arrivalInput') -or
    ($_.Left.Extent.Text -eq '$sceneNodes' -and $_.Extent.Text -match 'New-TowerRetryLoop')
} | Sort-Object { $_.Extent.StartOffset })
if ($integration.Count -ne 3) { throw 'The retry integration changed; review its exact statements.' }
foreach ($statement in $integration) { Invoke-Expression $statement.Extent.Text }
$invalidRejected = $false
try { [void](New-TowerRetryLoop $sceneSockets[6] ([pscustomobject]@{ HandleRefId='5' })) }
catch { $invalidRejected = $true }
($sceneNodes | Where-Object { $_.Data.id -eq 4 }).Data.sockets += $sceneSockets[6]
$phase.Data.RootChunk.graph.Data.nodes = $sceneNodes
$normalized = Resolve-TowerHandleOrder $phase
$danglingRejected = $false
try { [void](Resolve-TowerHandleOrder ([pscustomobject]@{ HandleRefId='999999' })) }
catch { $danglingRejected = $true }
$duplicateRejected = $false
try { [void](Resolve-TowerHandleOrder @([pscustomobject]@{ HandleId='1'; Data='a' }, [pscustomobject]@{ HandleId='1'; Data='b' })) }
catch { $duplicateRejected = $true }
$stage = Join-Path ([IO.Path]::GetTempPath()) ('tower-phase-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $destination = Join-Path $stage 'tower_reunion_scene.questphase'
    $output = Join-Path $stage 'fresh'
    New-Item -ItemType Directory -Path $output | Out-Null
    $staged = Join-Path $output 'tower_reunion_scene.questphase'
    [IO.File]::WriteAllText($destination, 'original')
    [IO.File]::WriteAllText($staged, 'stale')
    $missingRejected = $false
    try { Convert-TowerPhase 'unused.json' $output $destination { $global:LASTEXITCODE=0 } }
    catch { $missingRejected = $true }
    $preserved = [IO.File]::ReadAllText($destination)
    $cleaned = -not (Test-Path -LiteralPath $staged)
    $failedRejected = $false
    try {
        Convert-TowerPhase 'unused.json' $output $destination {
            [IO.File]::WriteAllText($staged, 'failed')
            $global:LASTEXITCODE=9
        }
    } catch { $failedRejected = $true }
    $failurePreserved = [IO.File]::ReadAllText($destination)
    Convert-TowerPhase 'unused.json' $output $destination {
        [IO.File]::WriteAllText($staged, 'fresh')
        $global:LASTEXITCODE=0
    }
    $copied = [IO.File]::ReadAllText($destination)
} finally {
    # The GUID directory above belongs only to this test invocation.
    [IO.Directory]::Delete($stage, $true)
}
[pscustomobject]@{ before=$before; nodes=$sceneNodes; retry=$sceneSockets[6];
    arrival=$arrivalInput; invalidRejected=$invalidRejected; normalized=$normalized;
    danglingRejected=$danglingRejected; duplicateRejected=$duplicateRejected;
    converter=[pscustomobject]@{ missingRejected=$missingRejected; preserved=$preserved;
        cleaned=$cleaned; failedRejected=$failedRejected; failurePreserved=$failurePreserved;
        copied=$copied } } | ConvertTo-Json -Depth 100 -Compress
'''.replace('__ROOT__', json.dumps(str(ROOT)).replace("'", "''"))
        encoded = base64.b64encode(harness.encode('utf-16-le')).decode('ascii')
        result = subprocess.run(
            [executable, '-NoLogo', '-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
            cwd=ROOT, text=True, capture_output=True, check=False, timeout=30)
        if result.returncode:
            raise AssertionError(result.stderr or result.stdout)
        cls.fixture = json.loads(result.stdout.lstrip('\ufeff'))

    def test_actual_template_active_socket_is_resolved_without_replacing_it(self):
        arrival = self.fixture['arrival']
        self.assertEqual((arrival['HandleId'], arrival['Data']['name']['$value']), ('5', 'Active'))
        self.assertEqual(arrival['Data']['type'], 'Input')
        self.assertEqual(arrival['Data']['connections'], [{'HandleRefId': '4'}, {'HandleRefId': '4500'}])
        node1 = next(n for n in self.fixture['nodes'] if n['Data']['id'] == 1)
        self.assertIn({'HandleRefId': '5'}, node1['Data']['sockets'])
        self.assertTrue(self.fixture['invalidRejected'])

    def test_retry_is_one_exact_14_through_19_chain_back_to_guarded_node1(self):
        nodes = {n['Data']['id']: n for n in self.fixture['nodes']}
        full = {x['HandleId']: x for x in walk(self.fixture['nodes']) if 'HandleId' in x}
        retry = self.fixture['retry']
        self.assertEqual((retry['HandleId'], retry['Data']['name']['$value'], retry['Data']['type']),
                         ('69', 'phe_tower_reunion_retry', 'Output'))
        full.update({x['HandleId']: x for x in walk(retry) if 'HandleId' in x})

        def resolve(value):
            return full[value['HandleRefId']] if 'HandleRefId' in value else value

        def target(output):
            connections = resolve(output)['Data']['connections']
            self.assertEqual(len(connections), 1)
            return resolve(resolve(connections[0])['Data']['destination'])['HandleId']

        previous = retry
        for identity in range(14, 20):
            node = nodes[identity]['Data']
            self.assertEqual(node['$type'], 'questFactsDBManagerNodeDefinition')
            self.assertEqual(target(previous), resolve(node['sockets'][0])['HandleId'])
            self.assertEqual(len(node['sockets']), 2)
            previous = node['sockets'][1]
        self.assertEqual(target(previous), '5')
        # The target remains the original fact gate, never a scene input.
        self.assertEqual(nodes[1]['Data']['$type'], 'questPauseConditionNodeDefinition')

    def test_only_transient_own_facts_change_and_failure_receipt_only_increments(self):
        new = [n['Data'] for n in self.fixture['nodes'] if 14 <= n['Data']['id'] <= 19]
        expected = [
            ('phe_epilogue_active', 0, 1),
            ('phe_tower_reunion_arrived', 0, 1),
            ('phe_tower_native_actor_handoff', 0, 1),
            ('phe_tower_kiss_space_clear', 0, 1),
            ('phe_tower_stage_failed_count', 1, 0),
            ('phe_tower_reunion_arrival_watch', 1, 1),
        ]
        mutations = [n['type']['Data'] for n in new]
        self.assertEqual([(m['factName'], m['value'], m['setExactValue']) for m in mutations], expected)
        self.assertTrue(all(m['$type'] == 'questSetVar_NodeType' for m in mutations))
        self.assertFalse(any('scene_done' in m['factName'] or 'completed' in m['factName'] or
                             not m['factName'].startswith('phe_') for m in mutations))
        self.assertFalse(any('Journal' in x.get('$type', '') or 'SceneNodeDefinition' == x.get('$type')
                             for x in walk(new)))

    def test_original_nodes_and_handles_are_preserved(self):
        before = self.fixture['before']
        after = self.fixture['nodes'][:len(before)]
        # Only the original guarded input gains the return connection.
        after = json.loads(json.dumps(after))
        original_input = next(x for x in walk(after) if x.get('HandleId') == '5')
        original_input['Data']['connections'] = [{'HandleRefId': '4'}]
        node4 = next(n['Data'] for n in after if n['Data']['id']==4)
        node4['sockets'] = [s for s in node4['sockets'] if s.get('HandleId') != '69']
        self.assertEqual(after, before)
        handles = [x['HandleId'] for x in walk(self.fixture['nodes']) if 'HandleId' in x]
        self.assertEqual(len(handles), len(set(handles)))

    def test_streaming_serializer_never_sees_a_forward_or_duplicate_handle(self):
        seen = set()
        for value in walk(self.fixture['normalized']):
            if 'HandleId' in value:
                self.assertNotIn(value['HandleId'], seen)
                seen.add(value['HandleId'])
            if 'HandleRefId' in value:
                self.assertIn(value['HandleRefId'], seen)
        expected = {x['HandleId'] for x in walk(self.fixture['nodes']) if 'HandleId' in x}
        self.assertEqual(seen, expected | {'0'})  # the template graph itself
        self.assertTrue(self.fixture['danglingRejected'])
        self.assertTrue(self.fixture['duplicateRejected'])

    def test_reordered_handles_preserve_every_resolved_object_and_cycle(self):
        original = {'Data': {'RootChunk': {'graph': {'HandleId':'0', 'Data': {
            '$type':'questGraphDefinition', 'nodes':self.fixture['nodes']}}}}}
        rewritten = self.fixture['normalized']
        # Compare direct property values after replacing every nested handle
        # object by its ID. Materialization location is the only difference.
        def definitions(document):
            def shallow(value, keep=False):
                if isinstance(value, dict):
                    if not keep and ('HandleId' in value or 'HandleRefId' in value):
                        return {'handle':value.get('HandleId',value.get('HandleRefId'))}
                    return {key:shallow(child) for key,child in value.items()}
                if isinstance(value,list):return [shallow(child) for child in value]
                return value
            return {x['HandleId']:shallow(x,True) for x in walk(document) if 'HandleId' in x}
        self.assertEqual(definitions(original), definitions(rewritten))

    def test_zero_exit_without_new_binary_cannot_publish_an_old_phase(self):
        result = self.fixture['converter']
        self.assertTrue(result['missingRejected'])
        self.assertTrue(result['cleaned'])
        self.assertEqual(result['preserved'],'original')
        self.assertEqual(result['copied'],'fresh')

    def test_failed_converter_cannot_publish_even_when_it_wrote_a_file(self):
        result = self.fixture['converter']
        self.assertTrue(result['failedRejected'])
        self.assertEqual(result['failurePreserved'],'original')


if __name__ == '__main__':
    unittest.main()
