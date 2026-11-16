# What this mod must never do

Approved by the owner on 1 November 2026. Item 2 was amended by the owner on 2 November 2026.

1. It must never set, change or clear the base game facts `q203_done` and `sq027_panam_lover`, so the original endings and Panam's romance stay intact.
2. It must never ship or replace resources of the base endings or of other Panam mods (mq055, default_dialogs, Encore, Hotscenes, q203_05_afterlife, q203_06_cosmos). The approved exception is the text of Panam's own messages in the Phantom Liberty Tower ending (her thread "I could use a hand" while V is in the coma). The mod replaces those texts so she stands by V, through the localization only, by their game keys and without shipping any game file. Additional owner-approved exception (16 November 2026): Mitch's Tower credits call may be rewritten for the happy ending with matching voice and lip sync. This permits exactly ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch.scene and its own call-specific facial bank base\localization\en-us\lipsync\ep1\quest\main_quests\q307\scenes\final_boards\q307_ending_03_mitch\mitch.anims. Preserve the bank's six original clips, the original call for unromanced V and all native romance/ending facts. No other ending resources may be replaced.
3. It must never log or report a voice line as playing unless Audioware has confirmed playback.
4. It must never write to game files outside its own five paths (two archive files, its Redscript folder, its Audioware folder and its CET folder), and it must back up whatever it replaces there.
5. Uninstalling must remove all five paths and leave nothing else behind.
6. A failed voice bank build must never leave a half-written bank. The previous bank stays in place.
7. It must never clear `phe_married` or any other completed story fact, and it must never block saving or loading.
8. It must never leave V stuck in a scene, a frozen camera or a black screen. Every scene it starts must end in normal gameplay.
9. Its voice lines must never play over a running scene.
