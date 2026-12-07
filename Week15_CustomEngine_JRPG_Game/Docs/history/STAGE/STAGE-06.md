# STAGE-06 | 2026-12-04 | Stage - Playable Stage 1 Preview

## Preview

The isolated `Test_C_Stage01.scene` uses the integrated prototype's field and arena. It places one regular encounter and a short texture boss encounter along the corridor. Boss defeat unlocks Texture, hides the wall, disables the separate physical barrier, and enables the visible `Stage02_Portal`. The portal uses the engine's `ALevelTransitionTrigger` for travel and a Lua overlap handler to save party state before the engine loads `Test_C_Stage02.scene`. The destination restores the evolution stage, active and reserve order, leader, HP, and max HP from the one-use snapshot.

The doorway mesh is excluded from NavMesh geometry. While the gate is closed, a box component blocks the pawn physically. This lets the same path through the doorway be used after the barrier is disabled. The native trigger and its scene serialization follow `TeleportTest.scene`.

The right wall segment and its marker use numeric offsets on the Y axis. The floor continues beyond the gate, with the blue portal and `STAGE 2` sign inside the corridor and the rear wall farther back. The Stage 1 HUD title remains tied to the scene through the texture unlock.

The preview uses the prototype camera and lighting. The evolution director's top-down configuration left this scene's field too dark to review during PIE. The Stage 2 arrival floor is a blocking cube static mesh with a 32 m by 24 m footprint and its top at Z=0. The player capsule and `PlayerStart_Stage02` are centered over the mesh at Z=1.1. The production camera, stage content, and retry checkpoints follow their own work items.

## Verification

- Release x64 editor build succeeded.
- The editor loaded the scene and entered the field in PIE. The field boss-warp button entered the Stage 1 boss fight. Basic attacks defeated the boss and the texture unlock banner and exit announcement appeared after returning to the field.
- Lua checks with engine stubs verified the closed exit, the exit bounds, the map request, the swapped lineup, the active leader, HP and max HP, and one-time snapshot restoration.
- The previous coordinate-trigger version loaded Stage 2 and showed evolution stage 1, the Mage in active slot 2, and HP 47/105 in a temporary PIE harness. This bypassed the movement path. The native portal and physical gate need a normal-play review.

## Review in Editor

1. Open `HitoriProject/Content/Scenes/Test_C_Stage01.scene` in Hitori Editor. Press Play, choose New Game, and click through the intro.
2. Before defeating the boss, route around it and approach the wall at the back of the room. The pawn should stop and the portal should remain inactive. For a quick boss encounter, use the field HUD boss-warp button.
3. Defeat the boss. The wall should disappear, revealing the blue portal. Optionally change the active formation. Move through the doorway and into the portal using normal movement. Stage 2 should load with the same evolution stage, lineup, and HP as at the exit.
4. Stop and restart PIE and start a new game to return to the closed exit.

## Evolution Review in the Paired Test Scenes

Open `Test_C_Stage01_TopDown.scene` from the same scenes folder and start a new game. The Stage 2 exit is on the left wall before the boss sanctuary. Before victory, the plain wall blocks entry and shows no interaction prompt. Press `F9` from the field to reach the boss approach and use `K` during battle for an optional quick victory. After the boss fight, the field appears with its HUD hidden. The first dialogue opens on the next frame. Advance with `Space`, `Enter`, or the dialogue button. The screen fades to white, holds fully white while Texture is applied to the field and arena surfaces, props, and character bodies, then clears and pans to the door for the second dialogue. Before the reveal, only the boss shows a texture. Leave the goblin encounter undefeated, then approach it after the reveal to review the textured arena and party in another battle. The preview remains orthographic and Unlit in both areas. Finish that dialogue to return to the player. Click the passage floor beyond the closed double door to confirm that it blocks movement at the same face as the original 0.8 m wall. Use `F` or the interaction button. The two visible cube meshes rotate and continue to block at their new positions. The portal trigger activates when the leaves finish opening. Step onto the blue pad to enter `Test_C_Stage02_TopDown.scene`. Stop PIE and reopen Stage 1 to reset the route.

The authored scene resolves 79 BaseColor texture slots to local PNG files. A Lua check with engine stubs ran the scene reveal through the white hold and verified the boss exception and the orthographic, Unlit result. The editor review still covers the visual appearance.

The Stage 1 character movement sweep filters out shape components. The cover and the door panels use their visible cube meshes for that sweep and stay outside the baked navigation geometry. A standalone PhysX probe using the scene transforms and the player capsule reproduced the prior pass-through, verified the plain wall and closed door block, and cleared the open center to the portal. A Lua check verified that the portal stays inactive until the leaves finish rotating.

A Lua integration check after syncing main reproduced the duplicate evolution dialogue from the shared presentation hooks. The preview defers the shared unlock notice and story at the white frame, then explicitly plays the shared `evolve_1` dialogue once after panning to the door. The field-return dialogue stays in the preview script. The integrated check covered victory, all 79 texture slots, the door, and the Stage 2 party transfer. Repeat the editor route on a current build to review the new screen shatter on battle entry and confirm that only the two preview conversations play after Boss 1.

In the same rebuilt Release x64 editor and project, new games in `evotest.scene` and `Test_C_Stage01_TopDown.scene` reached their first regular encounter at evolution level 0 through field movement. Battle actor primitives appeared in both scenes, and consecutive frames showed the attack cursor moving around the diamond. The previous Release executable reproduced both reported symptoms on the same STAGE-06 scene and content. That executable lacked `AddStaticMeshComponent`, which EVO-04 uses to create the battle actor primitives, and `UWidget.SetPosition`, which UI-10 uses to move the cursor. The turn marker and battle HUD still appeared with that build.
