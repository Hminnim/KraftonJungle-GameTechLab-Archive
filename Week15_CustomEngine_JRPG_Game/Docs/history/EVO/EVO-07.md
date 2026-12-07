# EVO-07 | 2026-12-05 | Evolution - Field Character Movement Polish

> Purpose: Completion log for `feature/evo-07`. | Parent: [history/README](../README.md) | Related: [Scripts](../../codemap/Scripts.md), [Evolution](../../design/Evolution.md)

### 2026-12-05: EVO-07 - Walk/Sprint, Jump, Per-Class Field Animations, Posture Fix

- Owner: `김종곤`.
- Movement design (owner's choice): the field hero turns to face its movement direction, so 8-way diagonal clips were not needed.
- Engine (Role B):
  - `AMyCharacter`:
    - Added `WalkSpeed` and `SprintSpeed`. While grounded, holding `Shift` switches `MaxWalkSpeed` to the sprint speed.
    - Lua: `actor:SetFieldMoveSpeeds(walk, sprint)`, `actor:IsSprinting()`.
  - `FAnimNode_SequencePlayer.StartTime`: playback begins at this time on state entry.
    - Lua: the `SequencePlayer{ StartTime = ... }` option.
    - Used to skip the jump wind-up and the airborne part of the landing clip.
  - `USkinnedMeshComponent::SetMaterialSlotHidden`: hides one material slot without touching the asset. The scene proxy draws a hidden slot with a null material, which is skipped.
    - Lua: `comp:SetMaterialSlotHidden(slot, hidden)`.
  - `USkeletalMeshComponent::SetBoneLean`: a component-space forward/side lean applied on top of the animated pose.
    - It rotates about the bone's own origin, and children follow.
    - Angles are in character space (X forward, Y right). They are converted through the mesh's relative rotation.
    - Lua: `comp:SetBoneLean(bone, forwardDeg, sideDeg)`, `comp:ClearBoneLeans()`.
- Lua:
  - `jrpg_evo_animset.lua`:
    - `AnimSet.FieldMove` holds the walk/sprint speeds, the jump and landing start times and rates, and the run-landing threshold.
    - The `BuildField` blend space is idle / walk / sprint.
    - Jump states: `JumpStart`, `Fall`, `Land`, `LandRun`. They are driven by `IsJumping` and `IsFalling`, with an early exit into locomotion when the hero moves on landing.
  - Shared field clips: every hero except the barbarian (`junwon`) and the archer (`jonggon`) uses `FieldIdle03`, `FieldWalk` and `ClericRun`. These two keep their own idle/walk/run overrides. The jump clips are shared by all heroes.
  - `jrpg_evo_hero.lua`:
    - Weapons are shown only in battle.
    - `Hero.MeshProps` hides the archer's bow in the field, and the arrow baked into the mesh everywhere. Arrows appear only as flight trails.
    - `Hero.LogMeshSlots` prints each mesh's slot names once.
    - `Hero.Posture`:
      - A default spine lean corrects the backward-leaning look of every hero.
      - A field-only idle layer leans the upper body further and brings the arms forward. It fades out with `GroundSpeed`.
- Assets: new Mixamo clips under `Content/FBX/` (`Anim_ArcherWalk`, `Anim_BarbarianIdle`, `Anim_BarbarianRun`, `Anim_BarbarianWalk`, `Anim_ClericRun`, `Anim_FieldIdle02`, `Anim_FieldIdle03`, `Anim_FieldWalk`, `Anim_JumpStart`).
  - All were imported in place against `Hero_Archer.skeleton`. Unused trial clips were removed.
- Verified:
  - C++ build (`HitoriHeaderTool` and `HitoriEngine`) and the code rules check.
  - The owner reviewed in the editor: jump timing, weapon hiding, the shared clips, and the posture direction. The posture values were tuned from screenshots.
- Not verified: archer material slot names. The `bow` and `arrow` patterns need confirming from the `[EvoHero] ... slots:` log line.
- Deferred: the cloth/hair simulation and the diagonal locomotion clips from the original scope. The diagonal clips are replaced by turn-to-face movement. Cloth needs a follow-up task.
- Teammates must rebuild the engine for the new bindings. The Lua checks for each function before calling it, so older builds only lose the feature.
