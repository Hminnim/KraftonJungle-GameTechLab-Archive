# BUG-stairs-step-up | 2026-12-07 | Engine - Characters Cannot Climb Stairs

## Problem

In `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene` the character stopped at the first step of almost every stair. This happened after [BUG-lookdev-stairs](BUG-lookdev-stairs.md) had restored the stair collision boxes.

The collision data was fine; the bug was in `UCharacterMovementComponent` (`Source/Runtime/Components/CharacterMovementComponent.cpp`, Role B, fixed at the user's request).

- PhysX capsule sweeps return the contact normal, which points from the contact toward the capsule. It does not return the surface normal.
- At a stair's front edge that normal leans back toward the character (Z about 0.6), below the walkable limit (`WalkableFloorZ` 0.71).
- `StepUp` ends with a down sweep. That sweep landed on the same edge, judged it unwalkable and reverted.
- The failed move also projected the velocity away. Later frames retried with almost no forward motion, so the character never got over the step.

## Result

- New `IsWalkableFloor(Hit)`. If the sweep normal is walkable it returns true. Otherwise it raycasts down 2 cm past the contact, on the side away from the capsule (the tread beyond the edge), and checks that surface normal instead. UE reaches the same result by using the opposing face normal.
- It is used only in floor checks:
  - the `StepUp` landing check;
  - `FindFloor` (`bWalkableFloor`);
  - the falling landing check in `PhysFalling`.
- Horizontal moves still use `IsWalkable`, so walls and steep slopes still block and still trigger the step-up attempt.

## Verification

- `Tools/Agent/build-verify.ps1 -Mode auto`: `CODE_RULES=PASSED`, `CPP_BUILD=PASSED (Debug|x64)`.
- Release `HitoriEditorCore` built.
- Not run:
  - the `HitoriEditor` executable rebuild (its project is only in the Visual Studio solution);
  - PIE stair climbing.
- Role B (`김종곤`) should review the change.

## Review in Editor

1. Build `HitoriEditor` (Release) in Visual Studio and start it.
2. Open `JRPG_JungleCampus.scene`, press `Alt+P` and choose a new game.
3. Press `PageUp` four times (stage 5). Press `Return` to clear the dialogue.
4. Walk up and down the sunken courtyard stairs and other campus stairs.
   - The character climbs every step without stopping and walks down smoothly.
   - Walls and steep slopes still block.
5. Do not use `F9` here: it warps next to the boss and the next step starts the fight.
6. Press `Shift+Esc` to stop.
