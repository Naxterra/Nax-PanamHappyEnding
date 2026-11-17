"""Exercise the actual affection retry/restore predicates with native API stubs.

These source checks do not establish native phase release or slot availability
in a running game. The restore matrix specifically rejects uncertain ownership.
"""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import evaluate, function_body

ROOT = Path(__file__).resolve().parents[2]
SOURCE = (ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding/PHEAffection.reds').read_text(encoding='utf-8-sig')


def returns(name):
    return re.findall(r'\breturn\s+([^;]+);', function_body(SOURCE, name))[-1]


class AffectionRecoveryTests(unittest.TestCase):
    def automatic(self, attempts=0, now=30.0, next_at=30.0, enabled=True):
        actor = NS(m_probeAttempts=attempts, m_nextProbeAt=next_at,
                   Now=lambda: now, GetGameInstance=lambda: 'game')
        return evaluate(returns('AutomaticProbeReady'), actor,
                        {'PHEConfig': NS(Get=lambda game: NS(autoBindingCheck=enabled))})

    def test_automatic_retry_is_bounded_and_waits_for_backoff(self):
        self.assertTrue(self.automatic(attempts=0))
        self.assertTrue(self.automatic(attempts=1))
        self.assertTrue(self.automatic(attempts=2))
        self.assertFalse(self.automatic(attempts=3))
        self.assertFalse(self.automatic(attempts=4))
        self.assertFalse(self.automatic(now=29.99))
        self.assertFalse(self.automatic(enabled=False))

    def test_manual_check_keeps_busy_identity_and_context_guards(self):
        body = function_body(SOURCE, 'BorrowProbeReady')
        predicate = returns('BorrowProbeReady')
        for manual in (False, True):
            for automatic in (False, True):
                for verified in (False, True):
                    for busy in (False, True):
                        for refusal in ('', 'Panam has not arrived'):
                            with self.subTest(manual=manual, auto=automatic, verified=verified, busy=busy, refusal=refusal):
                                actor = NS(m_bindingVerified=verified,
                                           AutomaticProbeReady=lambda: automatic,
                                           GetGameInstance=lambda: 'game',
                                           Refusal=lambda kind, skip: refusal)
                                bindings = {'manual': manual, 'StrLen': len,
                                            'PHEVoice': NS(Get=lambda game: NS(IsBusy=lambda: busy))}
                                self.assertEqual(evaluate(predicate, actor, bindings),
                                                 not verified and (manual or automatic) and not busy and not refusal)
        self.assertNotIn('Request(', body, 'Readiness must not queue visible affection')

    def test_attempts_count_at_both_preflight_refusal_and_acquisition(self):
        reject = function_body(SOURCE, 'RejectBorrowProbe')
        request = function_body(SOURCE, 'Request')
        self.assertIn('this.m_probeAttempts += 1;', reject)
        self.assertIn('if kind == 5 { this.m_probeAttempts += 1; }', request)
        self.assertLess(request.index('if !this.TakeCompanion(panam)'), request.index('this.m_probeAttempts += 1;'))
        failed = function_body(SOURCE, 'ProbeFailed')
        delay = re.search(r'let delay: Float = (.*?);', failed)[1]
        condition, early, later = re.fullmatch(r'(.*?)\?\s*(.*?)\s*:\s*(.*)', delay).groups()
        for attempts, expected in ((1, 30.0), (2, 60.0), (3, 60.0)):
            actor = NS(m_probeAttempts=attempts)
            chosen = early if evaluate(condition, actor) else later
            self.assertEqual(float(chosen), expected)
        self.assertIn('this.m_nextProbeAt = this.Now() + delay;', failed)
        self.assertIn('VerifyAffection()', failed)
        self.assertNotIn('Request(', failed)

    def restore_idle(self, request=0, running=0, go=0, ready=True, scene_ids=()):
        # Evaluate each actual early-return predicate in the source. This is a
        # bounded guard harness, not an implementation of the native quest graph.
        body = function_body(SOURCE, 'RestoredPhaseIdle')
        fact_guard = re.search(r'if (.*?)\{ return false; \}', body)[1].strip()
        facts = {'phe_affection_request': request, 'phe_affection_running': running, 'phe_affection_go': go}
        actor = NS(Fact=lambda name: facts[name])
        if evaluate(fact_guard, actor):
            return False
        entities = NS(IsReady=lambda: ready)
        des_guard = re.search(r'if (!IsDefined\(entities\).*?)\{ return false; \}', body)[1].strip()
        if evaluate(des_guard, bindings={'entities': entities}):
            return False
        scene_guard = re.search(r'for id in tagged\s*\{\s*if (.*?)\{ return false; \}', body, re.S)[1].strip()
        native = NS(GetScriptInterface=lambda: NS(IsEntityInScene=lambda entity: entity in scene_ids))
        actor.GetGameInstance = lambda: 'game'
        for entity in (101, 102):
            if evaluate(scene_guard, actor, {'id': entity, 'GameInstance': NS(GetSceneSystem=lambda game: native)}):
                return False
        return True

    def test_only_native_idle_acknowledgement_permits_saved_return_cleanup(self):
        self.assertTrue(self.restore_idle())
        for field in ('request', 'running', 'go'):
            with self.subTest(field=field):
                self.assertFalse(self.restore_idle(**{field: 1}))
        self.assertFalse(self.restore_idle(ready=False))
        self.assertFalse(self.restore_idle(scene_ids=(101,)))
        self.assertFalse(self.restore_idle(scene_ids=(102,)))
        tick = function_body(SOURCE, 'Tick')
        self.assertLess(tick.index('if !this.RestoredPhaseIdle()'), tick.index('this.RestoreSavedCompanion();'))
        blocked = tick[tick.index('if !this.RestoredPhaseIdle()'):tick.index('this.RestoreSavedCompanion();')]
        self.assertIn('return;', blocked)
        self.assertNotIn('SetFactValue', blocked)
        restored = function_body(SOURCE, 'OnRestored')
        self.assertIn('this.Fact(n"phe_affection_go") > 0', restored)
        self.assertIn('this.SetFactValue(n"phe_affection_abort", 1);', restored)

    def test_refusal_reports_missing_actor_before_unverified_binding(self):
        body = function_body(SOURCE, 'Refusal')
        self.assertLess(body.index('if !IsDefined(player) || !IsDefined(panam)'),
                        body.index('if kind != 5 && !this.m_bindingVerified'))

    def test_framing_uses_animated_head_slot_without_a_height_guess(self):
        body = function_body(SOURCE, 'LogFraming')
        self.assertIn('slots.GetSlotTransform(n"Head", headTransform)', body)
        self.assertIn('WorldPosition.ToVector4(WorldTransform.GetWorldPosition(headTransform))', body)
        self.assertIn('framing unavailable', body)
        self.assertNotIn('head.Z +=', body)


if __name__ == '__main__':
    unittest.main(verbosity=2)
