"""Execute the shipped bounded job-queue branches with explicit engine stubs.

The small runner supports only the statements used by these methods. It is not
a Redscript compiler or a test of native playback, facial animation or quests.
"""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import _mask, evaluate, function_body

ROOT = Path(__file__).resolve().parents[2]
DEPOT = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
PARTNER = (DEPOT / 'PHEPartner.reds').read_text(encoding='utf-8-sig')
COMPANION = (DEPOT / 'PHECompanion.reds').read_text(encoding='utf-8-sig')


def statements(source, offset=0):
    source = re.sub(r'//[^\n]*', '', source)
    masked = _mask(source)
    result = []
    while offset < len(source):
        while offset < len(source) and source[offset].isspace():
            offset += 1
        if offset == len(source):
            break
        if source[offset] == '}':
            return result, offset + 1
        if source.startswith('if ', offset) or source.startswith('while ', offset):
            keyword = 'while' if source.startswith('while ', offset) else 'if'
            opening = masked.index('{', offset)
            children, offset_after = statements(source, opening + 1)
            result.append((keyword, source[offset + len(keyword):opening].strip(), children))
            offset = offset_after
        else:
            end = masked.index(';', offset)
            result.append(('statement', source[offset:end].strip()))
            offset = end + 1
    return result, offset


def run(source, method, receiver, bindings):
    """Run actual assignments, calls, conditions and returns from one method."""
    scope = dict(bindings)

    def expr(value):
        # Engine object casts are supplied by typed fixtures. Keep every
        # production condition/call intact while removing only the cast syntax.
        value = re.sub(r'\s+as\s+(?:ScriptedPuppet|PlayerPuppet|GameObject|VehicleObject)\b', '', value)
        value = re.sub(r'\bnew\s+(\w+)\(', r'\1(', value)
        return evaluate(value, receiver, scope)

    def block(nodes):
        for node in nodes:
            if node[0] == 'while':
                iterations = 0
                while expr(node[1]):
                    iterations += 1
                    if iterations > 1000: raise ValueError('Test runner loop bound exceeded')
                    returned, value = block(node[2])
                    if returned: return True, value
                continue
            if node[0] == 'if':
                if expr(node[1]):
                    returned, value = block(node[2])
                    if returned:
                        return True, value
                continue
            line = node[1]
            if line == 'return':
                return True, None
            if line.startswith('return '):
                return True, expr(line[7:])
            line = re.sub(r'^let\s+(\w+)\s*:\s*[^=]+=', r'\1 =', line)
            line = re.sub(r'^let\s+', '', line)
            line = re.sub(r'^(\w+(?:\.\w+)*)\s*\+=\s*(.+)$', r'\1 = \1 + (\2)', line)
            # A declaration such as let state: String has no initializer.
            if re.fullmatch(r'\w+\s*:\s*(?:\w+|array<\w+>)', line):
                scope[line.split(':')[0].strip()] = [] if 'array<' in line else ''
                continue
            assignment = re.match(r'^(\w+(?:\.\w+)*)\s*=(?!=)\s*(.*)$', line, re.S)
            if assignment:
                target, value = assignment.groups()
                value = expr(value)
                # Redscript arrays have value semantics; references to their
                # elements remain shallow, as in the native language.
                if isinstance(value, list): value = list(value)
                if '.' in target:
                    owner, attribute = target.rsplit('.', 1)
                    setattr(expr(owner), attribute, value)
                else:
                    scope[target] = value
            else:
                expr(line)
        return False, None

    return block(statements(function_body(source, method))[0])[1]


class Actor:
    def __init__(self, identity=101, attached=True, dead=False, defeated=False):
        self.identity, self.attached, self.dead, self.defeated = identity, attached, dead, defeated

    def GetEntityID(self): return self.identity
    def IsAttached(self): return self.attached
    def IsDead(self): return self.dead
    def GetWorldPosition(self): return self.identity


class JobQueueTests(unittest.TestCase):
    def setUp(self):
        self.now = 100.0
        self.actor = Actor()
        self.current = self.actor
        self.resolved = self.actor
        self.voice = NS(request=50, busy=False, outcomes={}, cancelled=[])
        self.voice.CurrentRequest = lambda: self.voice.request
        self.voice.OutcomeOf = lambda request: self.voice.outcomes.get(request, 0 if request == self.voice.request else -1)
        self.voice.IsBusy = lambda: self.voice.busy
        self.voice.Cancel = lambda request: self.voice.cancelled.append(request)
        self.requests = []
        self.accept = True
        self.invites = 0
        self.facts = {'phe_jobs_together': 0}
        self.relationship_rewards = 0
        self.receiver = NS(m_jobReaction=None, m_celebrateReaction=None, m_celebrateAt=0.0, m_celebrateInvited=False)
        self.receiver.Now = lambda: self.now
        self.receiver.GetGameInstance = lambda: 'game'
        self.receiver.GameMinute = lambda: 500
        self.receiver.JobReplyTakesPriority = lambda actor: False
        self.receiver.Fact = lambda name: self.facts.get(name, 0)
        self.receiver.SetFactValue = lambda name, value: self.facts.__setitem__(name, value)
        self.receiver.Log = lambda text: None
        self.receiver.InviteToCelebrate = self.invite
        companion = NS(RequestSharedJobLine=self.request)
        self.bindings = dict(
            PHEVoice=NS(Get=lambda game: self.voice),
            PHECompanion=NS(Get=lambda game: companion),
            PHEDeps=NS(FindPanam=lambda state: self.current, IsPanam=lambda actor: True),
            PHEStandaloneCompanion=NS(Get=lambda game: NS(Actor=lambda: self.current)),
            GameInstance=NS(FindEntityByID=lambda game, identity: self.resolved),
            ScriptedPuppet=NS(IsDefeated=lambda actor: actor.defeated),
            PHERelationship=NS(Get=lambda game: NS(OnJobTogether=self.reward)),
            PHESharedJobReaction=lambda: NS(speaker=None, actor=0, category='', until=0.0, retryAt=0.0, request=0),
            IntToString=str)
        for name, arguments in {
            'NewJobReaction': ('category', 'speaker', 'actor', 'until'),
            'CancelJobReaction': ('reaction', 'unconfirmedOnly'),
            'JobReactionActorValid': ('reaction',),
            'TickJobReaction': ('reaction', 'withV'),
        }.items():
            setattr(self.receiver, name, self.method(name, arguments))

    def method(self, name, arguments):
        return lambda *values: run(PARTNER, name, self.receiver,
                                  dict(dict(self.bindings, unconfirmedOnly=False), **dict(zip(arguments, values))))

    def invite(self): self.invites += 1
    def reward(self): self.relationship_rewards += 1

    def request(self, category, actor, identity):
        self.requests.append((self.now, category, actor, identity))
        if not self.accept:
            return 0
        self.voice.request += 1
        self.voice.busy = True
        return self.voice.request

    def record(self):
        return run(PARTNER, 'RecordSharedJob', self.receiver,
                   dict(self.bindings, id='earned_job', category='partner_job_ncpd', speaker=self.actor, actor=101,
                        context='Unknown'))

    def tick(self, with_v=True):
        return run(PARTNER, 'TickJobs', self.receiver, dict(self.bindings, withV=with_v))

    def test_acceptance_remains_pending_until_matching_playback_confirmation(self):
        self.record()
        self.tick()
        reaction = self.receiver.m_jobReaction
        self.assertEqual(reaction.request, 51)
        self.assertEqual(reaction.until, 220.0)
        self.now = 105.0
        self.voice.outcomes[999] = 1
        self.tick()
        self.assertIs(self.receiver.m_jobReaction, reaction)
        self.assertEqual(len(self.requests), 1)
        self.voice.outcomes[51] = 1
        self.tick()
        self.assertIsNone(self.receiver.m_jobReaction)
        self.assertEqual(self.facts['phe_jobs_together'], 1)
        self.assertEqual(self.relationship_rewards, 1)

    def test_failed_or_replaced_request_retries_only_after_backoff_with_original_deadline(self):
        for replaced in (False, True):
            with self.subTest(replaced=replaced):
                self.setUp()
                self.record(); self.tick()
                reaction = self.receiver.m_jobReaction
                if replaced:
                    self.voice.request = 999
                else:
                    self.voice.outcomes[51] = -1
                self.now = 101.0; self.tick()
                self.assertEqual(reaction.request, 0)
                self.assertEqual(reaction.retryAt, 111.0)
                self.now = 110.9; self.tick()
                self.assertEqual(len(self.requests), 1)
                self.now = 111.0; self.tick()
                self.assertEqual(len(self.requests), 2)
                self.assertEqual(reaction.until, 220.0)
                self.now = 220.01; self.tick()
                self.assertIsNone(self.receiver.m_jobReaction)
                self.assertEqual(len(self.requests), 2)

    def test_refused_request_and_provider_absence_do_not_spam_or_change_identity(self):
        self.record(); self.accept = False
        self.tick()
        for value in (100.1, 101.0, 109.9):
            self.now = value; self.tick()
        self.assertEqual(len(self.requests), 1)
        self.current = None
        self.now = 110.0; self.tick()
        self.assertIsNotNone(self.receiver.m_jobReaction)
        self.assertEqual(self.requests[-1][2:], (self.actor, 101))

    def test_replacement_reference_id_detach_death_and_resolution_drop_old_reaction(self):
        for mutation in ('replacement', 'same_id_new_object', 'reference_changed_id', 'detached', 'dead', 'defeated', 'unresolved'):
            with self.subTest(mutation=mutation):
                self.setUp(); self.record(); self.tick()
                if mutation == 'replacement': self.current = Actor(202)
                if mutation == 'same_id_new_object': self.current = Actor(101)
                if mutation == 'reference_changed_id': self.actor.identity = 202
                if mutation == 'detached': self.actor.attached = False
                if mutation == 'dead': self.actor.dead = True
                if mutation == 'defeated': self.actor.defeated = True
                if mutation == 'unresolved': self.resolved = None
                self.tick()
                self.assertIsNone(self.receiver.m_jobReaction)
                self.assertEqual(self.voice.cancelled, [51])
                self.assertEqual(len(self.requests), 1)
                self.assertEqual(self.relationship_rewards, 1)

    def test_cancellation_never_touches_newer_voice_request(self):
        self.record(); self.tick()
        self.voice.request = 999
        self.current = Actor(202)
        self.tick()
        self.assertEqual(self.voice.cancelled, [])
        self.assertIsNone(self.receiver.m_jobReaction)

    def test_new_job_preserves_confirmed_busy_audio_but_supersedes_unconfirmed_audio(self):
        for confirmed in (False, True):
            for queued in ('praise', 'celebration'):
                with self.subTest(confirmed=confirmed, queued=queued):
                    self.setUp()
                    self.record(); self.tick()
                    old = self.receiver.m_jobReaction
                    self.voice.outcomes[51] = 1 if confirmed else 0
                    if queued == 'celebration':
                        self.receiver.m_celebrateReaction = old
                        self.receiver.m_jobReaction = None
                        self.facts['phe_jobs_together'] = 5
                    self.record()
                    self.assertEqual(self.voice.cancelled, [] if confirmed else [51])
                    self.assertEqual(self.voice.outcomes[51], 1 if confirmed else 0)
                    self.assertEqual(self.facts['phe_jobs_together'], 6 if queued == 'celebration' else 2)
        # Identity invalidation remains authoritative even after confirmation.
        self.setUp(); self.record(); self.tick()
        self.voice.outcomes[51] = 1
        self.current = Actor(202)
        self.tick()
        self.assertEqual(self.voice.cancelled, [51])

    def test_request_zero_diagnostic_reports_pending_without_querying_invalid_request(self):
        self.record()
        queries = []
        self.voice.OutcomeOf = lambda request: queries.append(request) or -1
        bindings = dict(self.bindings, reaction=self.receiver.m_jobReaction,
                        EntityID=NS(ToDebugString=str), MaxF=max, FloatToStringPrec=lambda value, places: str(value))
        result = run(PARTNER, 'JobReactionState', self.receiver, bindings)
        self.assertIn('request=0,outcome=0', result)
        self.assertEqual(queries, [])

    def test_original_deadline_is_inclusive_and_missing_actor_does_not_revoke_rewards(self):
        self.record()
        self.now = 220.0
        self.tick()
        self.assertEqual(len(self.requests), 1)
        self.now = 220.01
        self.tick()
        self.assertIsNone(self.receiver.m_jobReaction)
        self.assertEqual(self.voice.cancelled, [51])
        self.setUp()
        self.actor.attached = False
        self.record()
        self.assertIsNone(self.receiver.m_jobReaction)
        self.assertEqual(self.facts['phe_jobs_together'], 1)
        self.assertEqual(self.relationship_rewards, 1)

    def test_third_job_speech_stays_with_original_while_earned_invitation_survives(self):
        self.facts['phe_jobs_together'] = 2
        self.record()
        celebration = self.receiver.m_celebrateReaction
        self.assertIs(celebration.speaker, self.actor)
        self.assertEqual(celebration.until, 250.0)
        self.current = Actor(202)
        self.tick()  # Discard praise, retaining independently earned invitation.
        self.now = 102.0; self.tick()
        self.assertEqual(self.invites, 1)
        self.assertIsNone(self.receiver.m_celebrateReaction)
        self.assertEqual(self.requests, [])
        self.assertEqual(self.relationship_rewards, 1)
        self.tick(); self.assertEqual(self.invites, 1)

    def test_celebration_also_waits_for_its_own_confirmed_request(self):
        self.facts['phe_jobs_together'] = 2
        self.record(); self.tick()
        self.voice.outcomes[51] = 1
        self.now = 101.0; self.tick()
        self.now = 103.0; self.tick()
        reaction = self.receiver.m_celebrateReaction
        self.assertEqual(reaction.request, 52)
        self.assertEqual(self.invites, 1)
        self.tick()
        self.assertIs(self.receiver.m_celebrateReaction, reaction)
        self.voice.outcomes[52] = 1
        self.tick()
        self.assertIsNone(self.receiver.m_celebrateReaction)

    def test_new_companions_new_job_cannot_rebind_the_previous_third_job_speech(self):
        self.facts['phe_jobs_together'] = 2
        self.record()
        original_celebration = self.receiver.m_celebrateReaction
        replacement = Actor(202)
        self.current = self.resolved = replacement
        self.now = 101.0
        run(PARTNER, 'RecordSharedJob', self.receiver,
            dict(self.bindings, id='next_earned_job', category='partner_job_ncpd', speaker=replacement, actor=202,
                 context='Unknown'))
        self.assertIs(self.receiver.m_celebrateReaction, original_celebration)
        self.assertIs(original_celebration.speaker, self.actor)
        self.tick()
        self.assertIs(self.requests[-1][2], replacement)
        self.voice.outcomes[self.voice.request] = 1
        self.now = 102.0; self.tick()
        self.now = 104.0; self.tick()
        self.assertEqual(self.invites, 1)
        self.assertIsNone(self.receiver.m_celebrateReaction)
        self.assertEqual([request[1] for request in self.requests], ['partner_job_ncpd'])

    def test_job_reply_defers_celebration_speech_but_never_the_earned_invitation(self):
        self.facts['phe_jobs_together'] = 2
        self.record()
        self.tick()
        request = self.receiver.m_jobReaction.request
        self.voice.outcomes[request] = 1
        self.now = 104.0
        self.tick()
        self.receiver.JobReplyTakesPriority = lambda actor: actor == 101
        self.now = 106.0
        self.tick()
        self.assertEqual(self.invites, 1)
        self.assertEqual(len(self.requests), 1)
        self.receiver.JobReplyTakesPriority = lambda actor: False
        self.tick()
        self.assertEqual([entry[1] for entry in self.requests], ['partner_job_ncpd', 'celebrate'])
        self.assertEqual(self.invites, 1)

    def test_restore_provenance_and_read_only_diagnostics(self):
        restore = function_body(PARTNER, 'OnRestored')
        for field in ('m_jobReaction', 'm_celebrateReaction'):
            self.assertIn('this.' + field + ' = null;', restore)
            self.assertRegex(PARTNER, r'private let ' + field + r':')
            self.assertNotRegex(PARTNER, r'persistent let ' + field)
        callback = function_body(PARTNER, 'OnJournalStateChanged')
        self.assertIn('this.RecordSharedJob(quest.GetId(), category, panam, panam.GetEntityID(), context);', callback)
        tick = function_body(PARTNER, 'Tick')
        self.assertIn('GameInstance.FindEntityByID(game, job.actor)', tick)
        self.assertIn('this.RecordSharedJob(job.id, job.category, speaker, job.actor, job.talkContext);', tick)
        for method in ('DebugState', 'JobReactionState'):
            self.assertNotRegex(function_body(PARTNER, method), r'SetFact|Cancel\(|CreateEntity|Teleport|this\.\w+\s*=(?!=)')


class ExactCompanionApiTests(unittest.TestCase):
    def test_current_reference_id_range_and_existing_speech_guards_remain_authoritative(self):
        for changes, expected in [({}, 77), ({'original': False}, 0), ({'player': False}, 0),
                ({'current': False}, 0), ({'same': False}, 0), ({'same_id': False}, 0),
                ({'attached': False}, 0), ({'dead': True}, 0), ({'defeated': True}, 0),
                ({'with_v': False}, 0), ({'distance': 25.01}, 0), ({'combat': 3}, 0),
                ({'end': 'combat_end'}, 0), ({'try_speak': False}, 0), ({'enabled': False}, 0)]:
            flags = dict(original=True, player=True, current=True, same=True, same_id=True, attached=True,
                         dead=False, defeated=False, with_v=True, distance=25.0, combat=2, end='', try_speak=True, enabled=True)
            flags.update(changes)
            original = Actor(101 if flags['same_id'] else 202, flags['attached'], flags['dead'], flags['defeated']) if flags['original'] else None
            current = original if flags['same'] else Actor(101)
            calls = []
            receiver = NS(Player=lambda: Actor(1) if flags['player'] else None, m_withV=flags['with_v'],
                          m_combatState=flags['combat'], m_pendingEnd=flags['end'], GetGameInstance=lambda: 'game')
            receiver.TrySpeak = lambda *args: calls.append(args) is None and flags['try_speak'] and args[1]
            bindings = dict(category='partner_job_ncpd', original=original, actor=101,
                PHEDeps=NS(FindPanam=lambda state: current if flags['current'] else None),
                PHEConfig=NS(Get=lambda game: NS(partnerJobs=flags['enabled'])),
                PHEVoice=NS(Get=lambda game: NS(CurrentRequest=lambda: 77)),
                ScriptedPuppet=NS(IsDefeated=lambda actor: actor.defeated),
                Vector4=NS(Distance=lambda a, b: flags['distance']), EnumInt=lambda value: value,
                gamePSMCombat=NS(OutOfCombat=2), IsNameValid=bool)
            with self.subTest(changes=changes):
                self.assertEqual(run(COMPANION, 'RequestSharedJobLine', receiver, bindings), expected)
                if calls:
                    self.assertEqual(calls[0][:3], ('partner_job_ncpd', flags['enabled'], 60.0))
                    self.assertIs(calls[0][3], original)
                    self.assertEqual(calls[0][2], 60.0)
        body = function_body(COMPANION, 'TrySpeak')
        for guard in ('PraiseAllowed()', 'QuietReason(player)', 'CooldownReady(category)', 'voice.IsBusy()',
                      'AmbientPresentationReady(player, panam)', 'voice.Say(panam, line, category)'):
            self.assertIn(guard, body)


if __name__ == '__main__':
    unittest.main()
