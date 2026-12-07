# EVO-02 | 2026-12-05 | Evolution - 2D/3D Battle Camera Modes, Combat Presentation and Input Fixes

> Purpose: Completion log for `feature/evo-02`. | Parent: [history/README](../README.md) | Related: [Evolution](../../design/Evolution.md), [Combat](../../design/Combat.md), [Scripts](../../codemap/Scripts.md)

### 2026-12-05: EVO-02 - Battle Camera, Hero Action Presentation & Field Input

- Owner: `김종곤` (Role B).
- **Battle Camera** (`jrpg_battle_camera.lua`):
  - 2D (Stages 1-2) top-view framing keeps the whole arena; turn, attack and impact shots shift the `View.SetFocus` center and width, then return.
  - 3D shots: per-hero shoulder shots (`BattleCam.HeroShots`: `Choice`, `Attack`, `Cast`, `Rapid`, `Summon`), `AimAt`, handheld breathing, Intro -> Choice blend, and the first-3D-battle drop-in (`Evo.First3DBattleDone`, 3s).
  - `ImpactShot` cuts to an attacker+target framing and returns to the previous shot after `0.7s`; consecutive hits keep the first restore pose.
  - Enemy-turn focus (`FocusOn(actor, attacker)`), ally hit (`HitShot`), parry and dodge (`DefenseShot`) all use a back-left diagonal over the defender (`BattleCam.HitShotPose`). The camera switches to the back-right side when another ally sits within `0.85m` of the line of sight.
- **Hero Actions** (`jrpg_evo_animset.lua`, `jrpg_action.lua`, `jrpg_battle.lua`):
  - Added `Parry` (`DoParry`) and directional dodge states (`DoEvadeLeft` / `DoEvadeRight`); a successful parry now plays `Parry` instead of `Attack`. `Anim_ParryBlock` / `Anim_HitReact` are not imported yet, so `Guard` / `StandingReactSmallFromFront` fallbacks play.
  - Per-hero hit timing (`HERO_ACTION_TIMING`); the melee lunge peaks at `hitAt`, and the archer arrow fires on the battle clock at `hitAt - 0.24s`.
  - Turn-start ready clips (`Content/FBX/Anim_ArcherReady`, `Anim_BarbarianReady`, `Anim_MageClericReady` for Mage/Priest, `Anim_TankerPaladinReady` for Tank/Paladin) play once per turn on `DoReady` and are interrupted by any action bool.
  - Turn marker cube is hidden via component visibility; ally slots widened (`SLOT_POSITIONS`) so close-ups do not overlap.
- **Combat Presentation** (`jrpg_evo_battlevfx.lua`, `jrpg_battle.lua`):
  - Hitstop ownership: judgment hitstops stay in Role D `jrpg_fx.lua`; Role B adds only the last enemy hit on an ally and the kill-finish slow-motion (delayed `0.14s` so it does not override D's dilation). Mid-combo enemy hits do not move the camera.
  - Follow-up skill input gap (`FOLLOWUP_UI_GAP_SEC = 0.2`, see [Combat](../../design/Combat.md) section 3) for Barbarian rhythm, Mage casting and Archer aim; the Barbarian first hit shows the diamond only.
  - Tank taunt voice now plays `Content/Sounds/SFX/SFX_TankerTaunt_TakeL_Cut.wav` (1.5-3.0s of the original).
  - Removed Gemini's looping Mage QTE hand charge particle (`PS_MageCastCharge`): it stayed on shared `BattleHero_N` actors after party swaps and played by default.
- **C++ / Lua Bindings**:
  - `actor:SetCameraArm(opts)` (spring arm length, offsets, pitch, lag, control rotation) for the 3D field shoulder view (`View.ShoulderArm`).
  - `SetGPUSkinningEnabled(bool)` / `IsGPUSkinningEnabled()`; the engine default stays off and `jrpg_evolution.lua` enables it for JRPG scenes.
  - `AMyCharacter::bDemoActionsEnabled` + `actor:SetDemoActionsEnabled` (LMB attack / `G` test move) and `AMyCharacter::bJumpEnabled` + `actor:SetJumpEnabled` (jump only while `S.State == "FIELD"` and help is closed).
  - `ATopDownPlayerController::bClickMoveEnabled` + `SetClickMoveEnabled(bool)`; JRPG field and evolution test scenes disable right-click navigation. Other scenes keep engine defaults.
- **Field**: 3D field hides the mouse cursor and applies the shoulder spring arm.
- **Cross-Role Changes (Approved by User)**: `jrpg_battle.lua`, `jrpg_main.lua` (Role A); `jrpg_field.lua` (Role C); new SFX file under Role D `Content/Sounds/SFX`.
- **Verified**:
  - `Tools/Agent/build-verify.ps1 -Mode all`: `CODE_RULES=PASSED` (`VIOLATIONS=0`), `CPP_BUILD=PASSED (Debug|x64)`; `HitoriEditor` Debug x64 build succeeded.
  - User PIE checks in `evotest.scene` during development (camera occlusion, combo UI overlap, right-click move, dialogue jump) drove the fixes above; final PIE pass pending.
- **Follow-up / Handoff**:
  - `JRPG_Prototype.scene` has no evolution director, so `jrpg_evo_battlevfx.lua` effects (impact cuts, slow-motion) and the field shoulder view only run in evolution test scenes until Role C adds the director.
  - Import `Anim_ParryBlock` / `Anim_HitReact` (shared `Hero_Archer.skeleton`, `inplace`).
  - Remaining Expedition-33-style ideas: letterbox/vignette/DOF Lua exposure, all-parry counter cut, turn-switch whip pan, victory orbit.
