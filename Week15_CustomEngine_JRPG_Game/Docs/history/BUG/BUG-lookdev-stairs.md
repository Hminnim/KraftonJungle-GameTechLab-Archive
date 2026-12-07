# BUG-lookdev-stairs | 2026-12-06 | Stage - Stairs Lose Collision in the Lookdev Campus

## Problem

From stage 4 the character could not climb stairs in `HitoriProject/Content/Scenes/JRPG_JungleCampus.scene`.

[STAGE-13](../STAGE/STAGE-13.md) added `Tools/Stage/fix_lookdev_collision.py`. The script copied the `Models/CampusMerged/<name>.obj.bodysetup` boxes to `Models/CampusLookdevMerged/`, then dropped 2,596 boxes.

- **What the script assumed.** A box with no lookdev vertex inside covered a stripped low-poly tree.
- **Why that was wrong.**
  - Large boxes have their mesh vertices only on or outside their faces. Stair treads, landings and ramps are examples, so many of them were dropped.
  - The lookdev merged meshes have exactly the same vertices as the originals: all 47 were compared. Nothing was stripped from them, so no box needed to be dropped.

## Result

- `fix_lookdev_collision.py` now copies all 47 original body setups unchanged: 16,760 shapes.
- The prop rules are unchanged:
  - trees and street lamps get a trunk box;
  - bushes have no collision;
  - other props keep the whole-mesh box.
- The 47 `Models/CampusLookdevMerged/*.obj.bodysetup` files were regenerated.
- This corrects the STAGE-13 history, which reported the 2,596 dropped boxes as stripped geometry.

## Verification

- The vertex sets of all 47 `CampusLookdevMerged` and `CampusMerged` meshes are equal.
- The script reports 47 files copied.
- Not run: PIE.

## Review in Editor

1. Open `JRPG_JungleCampus.scene`, start PIE and choose a new game.
2. Press `PageUp` four times (stage 4).
3. Walk up and down the outdoor stairs and the building stairs. The character climbs every step and does not sink into treads.
4. Stop PIE to reset.
