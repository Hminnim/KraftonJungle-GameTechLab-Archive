# BUG-zfighting-seams | 2026-12-07 | Engine/Stage - Z-Fighting Where Campus Meshes Meet

## Problem

Surfaces flickered where campus meshes with different materials meet in `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene`. There were two separate causes.

- **Play, stages 0-3 (primitive campus).** Several `CampusPrim_*` cube boxes had same-facing faces on exactly the same plane, overlapping:
  - The sunken courtyard walls (`CampusPrim_Education_lower_courtyard` Street/Dorm/East/West wall) had their tops at the same height (-0.25 m) as the surrounding ground slabs.
  - The same walls had their inner faces flush with the slab side faces (`Front_foundations`, `Dormitory_grounds`, `East/West_connection` Surface).
  - Smaller cases: a stair tread against the courtyard paving, path edges, grass against road, and guard rail ends.
- **Editor viewport.** The editor shows both campus sets (`CampusPrim_*` and `CampusDetail_*`) at once, while in play `jrpg_evo_campus.lua` shows only one. Their floors fought in the viewport.
  - Hiding one set with the Outliner eye did not help. The eye changed the root component's saved `bVisible`, so after saving the set stayed hidden in the game as well.

The renderer itself was ruled out:
- the depth prepass uses the same vertex shader as the base pass;
- the depth buffer is D24 with near/far 0.1/10000 m.

## Result

- **Scene (Role C file, changed at the user's request).**
  - A scratch script computed world-space faces for every `CampusPrim_*` `Cube` component and found 19 overlapping same-plane pairs.
  - In each pair, one face was recessed 1 cm by shrinking the scale and shifting the location by half that.
  - On side faces the wall, guard or tread keeps its face and the ground slab or path steps back into it. On top faces the ground keeps its face and the structure top steps down.
  - A re-scan finds 0 pairs within 3 mm. Pairs 12-19 mm apart were left as is: paths over the connection slabs and the basketball court lines.
- **Editor-only hide (Role B files, changed at the user's request).**
  - `AActor` gains `bHiddenEdTemporary`, set with `SetIsTemporarilyHiddenInEditor` (UE `bHiddenEdTemporary`). It is not a `UPROPERTY`, so it is neither saved nor duplicated into the PIE world.
  - `UActorComponent::IsShown` (moved to the `.cpp`) also returns false when the owner has the flag.
  - In `OutlinerPanel.cpp`, the eye icon, `Hide Selected`/`Show Selected` and `Show All Actors` now toggle this flag. They no longer mark the level dirty.
  - In-game visibility is still the component `bVisible` in the Details panel.
- **Not fixed.** The user also reported flicker in building interiors where walls meet floors at Evo stage 4+ (`CampusDetail_*` merged `.obj` meshes). In PIE at the stage 6 cafeteria it could not be reproduced. Reading `.obj` files is blocked by project settings, so an overlap scan was not possible. It needs a screenshot or exact location in a follow-up task.

## Verification

- `Tools/Agent/build-verify.ps1 -Mode auto`: `CODE_RULES=PASSED`, `CPP_BUILD=PASSED (Debug|x64)`.
- Release `HitoriEditorCore` builds. The `HitoriEditor` executable was not relinked (Visual Studio solution only).
- PIE: new game, `PageUp` x3, `F9` (stage 4 boss). The courtyard wall tops, wall faces, stairs and ramps no longer flicker.
- Not run: the Outliner editor-only hide, because it needs the rebuilt `HitoriEditor`.
- Role B (`김종곤`) and Role C (`고준원`) should review their files.

## Review in Editor

1. Rebuild `HitoriEditor` (Release) in Visual Studio and open `JRPG_JungleCampus.scene`.
2. In the Outliner, turn off the eye on the `Campus/Primitive` folder.
   - The striped floor under the main building pilotis disappears.
   - The scene is not marked modified.
3. Press `Alt+P` and start a new game.
   - At stages 0-3 the primitive campus still shows.
   - After `PageUp` x4 the detailed campus shows.
4. Press `Shift+Esc`, turn the eye back on and reopen the scene. Everything is visible.
5. PIE again, then `PageUp` x3 and `F9`. Look at the sunken courtyard walls and stairs: no flicker.
