# STORY-07 | 2026-12-07 | Story - Remove Instructor NPC and Tutorial Battle Text

## Problem

`JRPG_JungleCampus.scene` no longer has the village instructor NPC (`NPC_Instructor`), the party NPCs (`NPC_Member1/2`) or the tutorial battle. Player-facing text still pointed to them:

- After the opening, the new-game toast told the player to talk to the instructor with `[E]` to start a tutorial battle.
- The field HUD objective waited for `Run.tutorialDone`, which only the removed tutorial battle sets. The first-battle controls objective therefore stayed on screen all game.
- `jrpg_text.lua` still held the instructor and party NPC dialogue, and `jrpg_field.lua` still held their interaction branches and `[E]` prompts.

## Result

- `jrpg_text.lua` (Role D):
  - Removed `GetInstructorDialogue`, `NPC_MEMBER1_DIALOGUE` and `NPC_MEMBER2_DIALOGUE`.
  - Added `FIELD_WELCOME_TOAST`, which points to the first enemies and the boss, plus `F1` help and `Q` swap.
  - Added `FIELD_OBJECTIVE_DEFAULT`.
- `jrpg_ui.lua` (Role D): `RefreshFieldHUD` shows `Run.objectiveText` or `Text.FIELD_OBJECTIVE_DEFAULT`. It no longer checks `Run.tutorialDone`.
- `jrpg_field.lua` (Role C, changed at the user's request):
  - The welcome toast reads `Text.FIELD_WELCOME_TOAST`.
  - Removed the `INSTRUCTOR`/`MEMBER1`/`MEMBER2` interaction candidates and branches, and the unused `jrpg_evo_view` require.
- Controls are now taught only by the first-encounter one-line tips (`TUTORIAL_LINES`) and the `F1` help.
- Left as is (Role A, unreachable in the campus scene):
  - the tutorial-win toast in `jrpg_battle.lua`;
  - the `NPC_*` actor names in the `jrpg_main.lua` actor lookup list.

## Verification

- `Tools/Agent/build-verify.ps1 -Mode auto`: `CODE_RULES=PASSED`, `MISSING_GALMURI_GLYPHS=0`, `CPP_BUILD=SKIPPED` (no C++ changes).
- A search of `jrpg_*.lua` and `*.widget` finds no `교관`, `튜토리얼 전투`, `GetInstructorDialogue` or `NPC_MEMBER`.
- PIE playback was not run.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, press `Alt+P` and choose a new game.
2. Press `Return` through the opening.
   - The toast reads `앞쪽 적부터 처치하고 보스에게서 엔진 기능을 되찾자!`.
   - The field HUD objective reads `목표: 엔진 속 적을 물리치고...`.
3. Walk around the field. No `[E]` NPC talk prompt appears.
4. Press `F1`: the help screen still opens.
5. Fight the first enemy: the one-line attack tip still appears.
6. Press `Shift+Esc` to stop.
