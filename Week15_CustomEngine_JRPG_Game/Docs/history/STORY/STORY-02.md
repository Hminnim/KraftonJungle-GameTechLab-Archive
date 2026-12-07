# STORY-02 | 2026-12-07 | Story - Dialogue Polish, Ending Graduation Ceremony and Text Cleanup

## Result

The user confirmed the task complete. The scope was delivered across several tasks.

- **Dialogue polish** in `HitoriProject/Content/Scripts/jrpg_text.lua`:
  - [STORY-03](STORY-03.md): credits roles, story keys and the graduation beats (`ENDING_GRADUATION_BEATS`, `ending_graduation`).
  - [STORY-05](STORY-05.md): stage and evolution dialogue tied to scene locations.
  - [STORY-06](STORY-06.md): coach framing.
  - [STORY-07](STORY-07.md): removed the instructor NPC and tutorial battle text.
- **Ending flow:** `EnterEndingCutscene` in `jrpg_main.lua` (EVO-10, `02b521c7`) plays the completed-world panorama (building orbit), then the party group shot with `ENDING_DIALOGUE`, then the teaser, then the Staff Roll (`EnterStaffRoll`).
- **Text cleanup:** `MID_DIALOGUE` is defined once and exported once.
- **Open:** `TEAM_CREDITS.gameTitle` is still `엔진 진화 RPG (가제)`. It does not use the decided title `정글 크로니클: 제4원정대`, and the title decision `Q-02` is still pending.

## Verification

- `Tools/Agent/code-rules-check.ps1`: `MISSING_GALMURI_GLYPHS=0` in the linked tasks.
- Ending playback is checked in EVO-10. Dialogue skip uses `BtnSkip` and `UI.SkipDialogue` in `INTRO_CUTSCENE` and `ENDING_CUTSCENE`.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, press `Alt+P` and choose a new game.
2. Press `PageUp` up to stage 9 and defeat the stage 9 boss.
3. The panorama, group shot, teaser and Staff Roll play in that order. `BtnSkip` skips the dialogue.
