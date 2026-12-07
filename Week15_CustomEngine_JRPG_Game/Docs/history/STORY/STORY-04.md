# STORY-04 | 2026-12-07 | Story - Game Intro Opening Cutscene and Dialogue Sequence

## Result

The user confirmed the task complete. No commit names this task: the opening was delivered through the existing main loop and the text tables.

- **New Game:** `EnterIntroCutscene` in `jrpg_main.lua` sets up the opening:
  - resets the run state;
  - sets Evo stage 0 and resets the encounter tutorials;
  - enters `INTRO_CUTSCENE` and fades the camera in;
  - plays `Text.INTRO_DIALOGUE` with per-line `camPos`/`camTarget` camera shots.
- **Into Stage 1:** after the dialogue it calls `EnterField(true)`. The field shows the `FIELD_WELCOME_TOAST` guidance ([STORY-07](STORY-07.md)).
- **Skip:** `BtnSkip` and `UI.SkipDialogue` skip the dialogue in `INTRO_CUTSCENE`.
- **Text:** the opening lines live only in `INTRO_DIALOGUE` in `jrpg_text.lua`, with no duplicate table.
- **Loop:** Title -> Intro -> Field -> Battle -> Evolution -> next stage stays intact.

## Verification

- `Tools/Agent/code-rules-check.ps1`: `MISSING_GALMURI_GLYPHS=0`.
- PIE during STORY-07: New Game played the opening dialogue, and pressing `Return` entered the Stage 1 field with the welcome toast and HUD objective.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, press `Alt+P` and choose a new game.
2. The opening dialogue plays with its camera shots. Press `Return` to advance, or skip with the dialogue skip button.
3. The Stage 1 field starts with player control and the welcome toast.
