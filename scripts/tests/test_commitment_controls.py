"""Evaluate shipped controls reservations independently of native voice/lease state."""
from pathlib import Path
import re
import sys
from types import SimpleNamespace as NS
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parent))
from redscript_guards import evaluate, function_body, guards_for

ROOT=Path(__file__).resolve().parents[2]
DEPOT=ROOT/'panam-happy-ending/source/resources/r6/scripts/PanamHappyEnding'

class CommitmentControlsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.epilogue=(DEPOT/'PHEEpilogue.reds').read_text(encoding='utf-8-sig')
        cls.menu=(DEPOT/'PHECompanionMenu.reds').read_text(encoding='utf-8-sig')
        cls.affection=(DEPOT/'PHEAffection.reds').read_text(encoding='utf-8-sig')
        cls.body=function_body(cls.epilogue,'ReservesCommitmentControls')
        cls.predicate=re.findall(r'\breturn\s+([^;]+);',cls.body)[-1]

    def reserved(self,**changes):
        flags=dict(enabled=True,stage=4,progress=1,married=0,done=0,player=True,dead=False,distance=5.0)
        flags.update(changes)
        facts=dict(phe_epilogue_stage=flags['stage'],phe_commitment_fire=flags['progress'],
                   phe_married=flags['married'],phe_shared_epilogue_done=flags['done'])
        receiver=NS(GetGameInstance=lambda:'game',Fact=lambda n:facts[n])
        player=NS(IsDead=lambda:flags['dead'],GetWorldPosition=lambda:object()) if flags['player'] else None
        bindings=dict(player=player,PHEConfig=NS(Get=lambda game:NS(epilogue=flags['enabled'])),
                      PHEPartner=NS(MeetingPosition=lambda:object()),Vector4=NS(Distance=lambda a,b:flags['distance']))
        return evaluate(self.predicate,receiver,bindings)

    def test_full_saved_moment_covers_v_replies_and_lease_gaps(self):
        for progress in (1,2,12,22,23):
            for phase in ('panam_native_lease','v_reply','between_lines','restored_progress'):
                with self.subTest(progress=progress,phase=phase):self.assertTrue(self.reserved(progress=progress))
        # No live speaker/voice/lease object is supplied by the evaluator above.
        # The reservation must survive the exact empty gaps observed in game.
        clean=re.sub(r'//[^\n]*','',self.body)
        for dependency in ('QuietReason','PHEVoice','PHEPartnerPresentation','Actor(',
                           'CurrentRequest','m_lineStarted','m_lineRequest','m_talk','m_phase'):
            self.assertNotIn(dependency,clean)

    def test_controls_release_for_completion_leaving_disabled_and_new_game(self):
        for changes in ({'stage':0,'progress':0},{'stage':3,'progress':1},{'progress':0},
                        {'stage':5,'progress':23},{'married':1},{'done':1},{'enabled':False},
                        {'player':False},{'dead':True},{'distance':8.001}):
            with self.subTest(changes=changes):self.assertFalse(self.reserved(**changes))
        self.assertTrue(self.reserved(distance=8.0))
        self.assertFalse(self.reserved(distance=9.0))
        self.assertTrue(self.reserved(distance=5.0),'returning to the saved unfinished moment rebuilds reservation')
        self.assertNotRegex(self.body,r'SetFact|SetMode|this\.\w+\s*=(?!=)|Teleport|CreateEntity')

    def test_menu_display_render_and_dispatch_recheck_the_same_reservation(self):
        focused=function_body(self.menu,'Focused')
        guard=next(c for path in guards_for(focused,'return false;') for c in path if 'ReservesCommitmentControls' in c)
        for reserved in (True,False):
            receiver=NS(GetGameInstance=lambda:'game')
            bindings=dict(player=object(),PHEEpilogue=NS(Get=lambda game:NS(ReservesCommitmentControls=lambda p:reserved)))
            self.assertEqual(evaluate(guard,receiver,bindings),reserved)
        self.assertLess(focused.index('ReservesCommitmentControls'),focused.index('provider.Actor()'))
        self.assertLess(focused.index('ReservesCommitmentControls'),focused.index('QuietReason'))
        self.assertIn('this.Focused()',function_body(self.menu,'Tick'))
        self.assertIn('!this.Focused()',function_body(self.menu,'Augment'))
        handle=function_body(self.menu,'Handle')
        for dispatch in ('provider.WaitHere()','provider.Dismiss()','provider.QueueAffection'):
            self.assertLess(handle.index('!this.Focused()'),handle.index(dispatch))

    def test_all_affection_requests_refuse_before_borrow_or_progress_mutation(self):
        body=function_body(self.affection,'Refusal')
        statement='return "Panam is sharing her commitment with V";'
        paths=guards_for(body,statement)
        self.assertEqual(len(paths),1)
        for kind in range(1,7):
            for reserved in (True,False):
                bindings=dict(game='game',kind=kind,GetPlayer=lambda game:object(),
                              PHEEpilogue=NS(Get=lambda game:NS(ReservesCommitmentControls=lambda p:reserved)))
                with self.subTest(kind=kind,reserved=reserved):
                    self.assertEqual(all(evaluate(c,bindings=bindings) for c in paths[0]),reserved)
        self.assertLess(body.index('ReservesCommitmentControls'),body.index('PHEDeps.FindPanam'))
        self.assertLess(body.index('ReservesCommitmentControls'),body.index('.CanBorrow('))
        request=function_body(self.affection,'Request')
        self.assertLess(request.index('this.Refusal(kind)'),request.index('this.TakeCompanion(panam)'))
        self.assertLess(request.index('return reason;'),request.index('this.SetFactValue('))

if __name__=='__main__':unittest.main()
