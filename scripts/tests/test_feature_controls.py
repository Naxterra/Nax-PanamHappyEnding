"""Evaluate the shipped menu guards against live feature-switch combinations."""
from pathlib import Path
from types import SimpleNamespace
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from redscript_guards import block_after, evaluate, function_body, guards_for
from test_shared_job_reactions import run

ROOT = Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / 'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'
MENU = (SCRIPTS / 'PHECompanionMenu.reds').read_text(encoding='utf-8-sig')
CONFIG = (SCRIPTS / 'PHEConfig.reds').read_text(encoding='utf-8-sig')


def offered(action, *, scenes=True, hands=False, cold=False, home=True, scene_gameplay=True):
    receiver = SimpleNamespace(GetGameInstance=lambda:None)
    relationship = SimpleNamespace(Get=lambda game:SimpleNamespace(RefusesAffection=lambda:cold))
    activity = SimpleNamespace(Active=lambda:False, CanHome=lambda player:home)
    bindings = {'PHERelationship':relationship, 'config':SimpleNamespace(sceneAffection=scenes, handHolding=hands),
                'activities':activity, 'GetPlayer':lambda game:None, 'sceneGameplay':scene_gameplay}
    paths = guards_for(function_body(MENU, 'Actions'), 'ArrayPush(actions, ' + str(action) + ');')
    return any(all(evaluate(condition, receiver, bindings) for condition in path) for path in paths)


class FeatureControlTests(unittest.TestCase):
    def test_scene_master_switch_hides_every_affection_row(self):
        for hands in (False, True):
            for action in (3, 4, 5, 6):
                self.assertFalse(offered(action, scenes=False, hands=hands), (action, hands))

    def test_hand_holding_requires_both_switches(self):
        self.assertFalse(offered(5))
        self.assertTrue(offered(5, hands=True))
        self.assertFalse(offered(5, scenes=False, hands=True))

    def test_other_moments_remain_available_with_experimental_holding_off(self):
        for action in (3, 4, 6): self.assertTrue(offered(action, hands=False))

    def test_cold_shoulder_still_blocks_affection_even_when_switches_enabled(self):
        for action in (3, 4, 5, 6): self.assertFalse(offered(action, hands=True, cold=True))

    def test_scene_switch_does_not_hide_unrelated_home_activity(self):
        self.assertTrue(offered(7, scenes=False))
        self.assertFalse(offered(7, scenes=False, home=False))

    def test_apply_revalidates_current_actions_before_dispatch(self):
        body = function_body(MENU, 'Handle')
        match = re.search(r'if\s+(!ArrayContains\(allowed, index\))\s*\{', body)
        self.assertIsNotNone(match)
        self.assertIn('let allowed = this.Actions();', body[:match.start()])
        blocked = 'func RejectStaleChoice() -> Bool {' + block_after(body, 'if !ArrayContains(allowed, index)') + '}'
        disabled = [action for action in (3, 4, 5, 6) if offered(action, scenes=False)]
        for action in (3, 4, 5, 6):
            args = {'allowed':disabled, 'index':action, 'ArrayContains':lambda values, item:item in values}
            self.assertTrue(evaluate(match[1], bindings=args))
            self.assertIs(run(blocked, 'RejectStaleChoice', None, args), False)
        self.assertLess(match.end(), body.index('provider.QueueAffection'))

    def test_experimental_moments_default_off_without_overwriting_saved_preferences(self):
        for name, default in (('handHolding', 'false'), ('autoBindingCheck', 'true'), ('vehicleBoarding', 'true'),
                              ('roadsideMoments', 'false')):
            matches = re.findall(r'public let ' + name + r': Bool = (true|false);', CONFIG)
            self.assertEqual(matches, [default])
        # Changing a class default supplies an unset preference; it must not be
        # followed by a startup assignment that overwrites registered settings.
        for name in ('handHolding', 'autoBindingCheck', 'vehicleBoarding', 'roadsideMoments'):
            self.assertNotRegex(CONFIG, r'this\.\w+\.' + name + r'\s*=')
        holder = CONFIG[CONFIG.index('public class PHEConfigHolder'):]
        self.assertIn('PHEDeps.RegisterSettings(this.m_config)', holder)


if __name__ == '__main__':
    unittest.main(verbosity=2)
