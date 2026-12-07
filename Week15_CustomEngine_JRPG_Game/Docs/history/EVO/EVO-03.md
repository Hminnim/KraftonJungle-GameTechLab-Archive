# EVO-03 | 2026-12-05 | Evolution - Reveal Sequence Framework and 9 Feature Cinematics

> Purpose: Completion log for `feature/evo-03`. | Parent: [history/README](../README.md) | Related: [Evolution](../../design/Evolution.md), [Scripts](../../codemap/Scripts.md)

### 2026-12-05: EVO-03 - Evolution Reveal Sequence, Victory Camera & Field Input Locks

- Owner: `김종곤` (Role B). The first draft was written with Gemini, then reviewed and fixed with Claude Code.
- **Reveal Framework** (`jrpg_evo_cutscene.lua`):
  - Seven steps: slow-motion, freeze/flash, unlock banner, feature reveal, result summary (`EvoCut.ShowResultSummary`: boss name, feature, rounds/parry/dodge; `Space`/`Enter`/`Tab`/click), field return, hidden-path camera.
  - `Present.BeginEvolutionReveal` / `EndEvolutionReveal` hide the HUD and defer the duplicate banner and the `evolve_<n>` story until the reveal ends. `UI.ApplyUIEvolution(stage)` runs when the stage is applied.
  - `ctx.OnCleanup(fn)` restore handlers run in reverse order on finish or a `Tab` skip (time scale, fade, 3D blend, lights, sun, terrain, scale, tint).
  - `EvoCut.Play` returns `true` only when it starts. Steps 1-7 run inside `pcall`; on error it restores the unlocked state, calls `OnField` once, restores the HUD and clears `Playing`. Steps 5 and 7 time out after `EvoCut.StepTimeout` (30s).
  - New options: `ApplyStage(stage)` (Role A passes `S.SetEvoStage(stage, true)` so `Run.evoStage` stays in sync) and `ReturnTarget` (the battle camera during a boss reveal). Hero join notices fire after the reveal via `S.NotifyHeroJoinsForStage`, so they do not overlap the evolution banner.
  - Jump and mouse look stay locked during the reveal and for `EvoCut.JumpGraceTime` (0.3s) after it (`EvoCut.IsJumpBlocked`), so the `Space` that closes the summary never jumps.
- **9 Feature Cinematics** (`jrpg_evo_turnon.lua`, `jrpg_evo_look.lua`):
  - New: Texture (distance-ordered sweep via `Look.SetForceTexture`), Audio (silence, gate fade-in, three pulse shakes), StaticMesh (mesh swap + elastic hero scale pop), Animation (distance-ordered wake wave), Particle (scene particles + chained `VFX.PlayEvolution` on heroes).
  - Existing 3D, Light, Shadow and Terrain gained cleanup handlers.
  - Tints are restored to their pre-reveal values (`Look.GetTint`), not reset to white. When Role D's evolution listener is attached, the Audio reveal skips its own `evolve` SFX and the Particle reveal skips the player burst, so neither plays twice.
- **Ending Panorama** (`jrpg_evo_path.lua`): `Path.StartEndingPanorama` / `StopEndingPanorama` fly through `EvoEndingCam_<N>` waypoints or orbit `EvoEndingFocus` / the player. Camera priority: `EvoEndingCam` -> `TitleCamera` -> `EvoPathCam`. It starts in `EnterEndingCutscene` and stops in `EnterResultScreen` / `EnterTitle`; the result screen blends back to `TitleCamera`. Scene names are listed in `HitoriProject/Content/Evo/README.md`.
- **Boss Flow** (`jrpg_battle.lua`, `jrpg_main.lua`): a boss win with `unlockFeature` calls `PlayBossEvolution`, which plays `EvoCut` and leaves the battle in `EVO_REVEAL` until `OnField`. Already-unlocked features skip the reveal. Director debug keys: `Insert` (play the next reveal), `Delete` (toggle the ending panorama); other stage keys are ignored while a reveal plays.
- **Victory Camera & Motion** (`jrpg_battle_camera.lua`, `jrpg_evo_animset.lua`, `jrpg_battle.lua`):
  - `BattleCam.VictoryShot(heroes)` moves in front of the surviving party and turns back to frame all three. Distance fits the party width (+`Margin`) in `HalfFovDeg`, clamped to 5-11m, and rises when it passes the enemy line (`BattleCam.VictoryShotPose`). In 2D it zooms the top view onto the party.
  - The victory state records its entry time (`OnEnter`) and clip length. The battle returns to the field after at least `VictoryMinWait` (1.75s), once every surviving hero has played the victory clip once, capped at `VictoryMaxWait` (7s). Before the Animation feature (T-pose) it does not wait.
- **Field Camera & Input** (C++ `TopDownPlayerController`, `LuaBindingsInput.cpp`, `jrpg_evo_view.lua`, `jrpg_field.lua`, `jrpg_main.lua`):
  - Cause of the dead mouse look: `IMC_ClickMove` maps `IA_CameraRotate` to the mouse axes with `ConsumeInput`, so the pawn's `IA_Look` never fired and only middle-button drag rotated. With click-move disabled and the cursor hidden (3D shoulder view), `OnCameraRotate` now rotates yaw without a button.
  - `ATopDownPlayerController::bCameraLookEnabled` + `SetCameraLookEnabled(bool)`; `SetControlYaw(yaw)`. `jrpg_main` enables jump and mouse look only while `S.State == "FIELD"`, help is closed and no reveal is blocking. NPC and evolution story dialogues (`NPC_DIALOGUE`) lock the camera.
  - Talking to the instructor, Rina or Bram turns the shoulder view toward that NPC (`View.FaceFieldCameraTo`).
- **Cross-Role Changes (Approved by User)**: `jrpg_main.lua`, `jrpg_battle.lua`, `jrpg_session.lua` (Role A); `jrpg_field.lua` (Role C).
- **Verified**:
  - `Tools/Agent/build-verify.ps1 -Mode auto`: `CODE_RULES=PASSED` (`VIOLATIONS=0`), `CPP_BUILD=PASSED (Debug|x64)`.
  - User PIE checks: result summary `Space` jump block, victory party framing (distance retuned once). The full 9-reveal `Tab` skip pass and a real boss-win reveal are still pending.
- **Follow-up / Handoff**:
  - `jrpg_data_enemy.lua` bosses have no `unlockFeature` yet, so the in-game boss reveal only runs in `Test_C_Stage01.scene` (with `doorReveal` off) until Role C adds the keys.
  - After dialogue the camera keeps facing the NPC; it is not restored to the previous yaw.
  - `EvoReveal_<Id>`, `EvoPath_<Id>` and `EvoEndingCam_<N>` actors still need to be placed in stage scenes (Role C).
