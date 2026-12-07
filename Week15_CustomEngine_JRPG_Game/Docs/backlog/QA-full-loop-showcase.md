---
id: QA-full-loop-showcase
title: End-to-End Main Loop and Presentation Demo Route Verification
status: Waiting for Prerequisite
assignee: Unassigned
branch:
area: QA
depends_on: [COMBAT-08, EVO-03, STAGE-05, UI-03, AUDIO-01, STORY-02, Q-01, Q-02]
created: 2026-12-04
---

# QA-full-loop-showcase - End-to-End Main Loop and Presentation Demo Route Verification

## Scope & Completion Criteria

From Planning Doc Sections 16, 17, 20.

- Run `Tools/Agent/code-rules-check.ps1 -All` and `Tools/Agent/doc-finish-check.ps1 -StrictDocs` with zero violations.
- Verify the full showcase route in packaged/PIE build:
  1. Title (`New Game` & `Continue`) -> Opening cutscene (`Tab` skip works).
  2. Stage 1 combat (Tier 0 pixel UI, monochrome 2D, complete silence) -> Boss 1 Texture unlock & door reveal.
  3. Stage 2 Boss defeat -> 3D perspective transition reveal -> 3D jump/crouch dodge combat.
  4. Stage 3 Boss defeat -> Audio unlock (UI/combat SFX & BGM turn on; Priest joins) -> verify zero pre-Audio leaks.
  5. Debug warp to Stage 7 (shadow telegraph & invisible platforms) -> Stage 9 terrain rise -> Final Boss (`수료 심사`) -> Ending cutscene, world panorama, Staff Roll, cumulative Rank screen.
- Confirm zero missing glyphs (`Galmuri11` & `Pretendard`), zero legacy strings (`Team 8`, `T_E33_`, old names), and clean GameOver retry snapshot restoration.

Done when the entire showcase route completes without errors or visual regressions.
