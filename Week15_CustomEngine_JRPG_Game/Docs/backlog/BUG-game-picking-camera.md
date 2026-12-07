---
id: BUG-game-picking-camera
title: Game Mouse Picking Uses a Different Camera Than the Rendered View
status: In Progress
assignee: 박석원
branch: fix/bug-game-picking-camera
area: BUG
depends_on: []
created: 2026-12-05
---

# BUG-game-picking-camera - Game Mouse Picking Uses a Different Camera Than the Rendered View

## Scope & Completion Criteria

Engine C++ (`Source/`), owned by Role B; fixed by Role A at the user's request, so B should review. Found by code reading only; not yet reproduced in PIE.

### Changes made (C++ build passed, PIE not checked)

- `FGameViewportClient::StoreLastView` keeps the rendered `FSceneView` as `LastViewProjection` + `LastViewContext` (`GetLastViewContext()`). `ScreenToWorldRay` deprojects with the inverse of that view-projection (origin = camera position for perspective, near point for ortho) and falls back to `CameraComponent->DeProjection` only before the first draw.
- `UBillboardComponent::GetWorldTransformedMatrix` uses the game viewport's last rendered view first (`FindTraceView`), then the old camera fallback.
- `UWorld::LineTraceSingle` checks `IsShown(IsGameWorld())` for both proxy and component paths (also respects hidden attach parents, matching rendering).
- `RayIntersectsTriangleEdges` uses a relative parallel test (`det^2 <= 1e-12 * |d|^2 |e1|^2 |e2|^2`).
- Not changed: editor billboard picking still has no per-view resolver (item 3, second bullet).

### 1. Ray camera differs from the render camera (main bug)

- Render: `FGameViewportClient::CalcSceneView` (`Source/Runtime/Engine/GameViewportClient.cpp`) uses `APlayerCameraManager::GetCameraCachePOV()` when the camera cache exists. That POV includes `SetViewTarget` targets and blends, `ApplyTopDownView`, and camera modifiers (shake).
- Ray: `FGameViewportClient::ScreenToWorldRay` calls `CameraComponent->DeProjection(...)`. `CameraComponent` is the pawn camera from `FindPlayerCamera()` (or the main camera), with none of the POV changes above.
- Aspect: `CameraComponent->SetAspectRatio(Aspect)` runs only in the fallback branch (no camera manager cache), so in the normal path the component keeps a stale aspect ratio.
- Symptom: the clicked point does not match the object under the cursor when the view target is a separate camera (e.g. a battle camera), in the top-down evolution view, during camera blends or shake, and after the window aspect changes.
- Affected callers: Lua `ScreenToWorldRay` (`Source/Runtime/Script/LuaBindingsInput.cpp`), `ATopDownPlayerController` right-click move (`Source/Runtime/GameFramework/TopDownPlayerController.cpp`), and billboard trace facing (`FindTraceCamera` in `Source/Runtime/Components/BillboardComponent.cpp`).
- Suggested fix: build the ray from the same view the frame was rendered with, e.g. invert the stored `LastViewProjection` (near/far points in NDC), or deproject from `CameraCachePOV` (`CalculateViewMatrix` / `CalculateProjectionMatrix` with the viewport aspect). Billboard trace facing should use the same view.

### 2. `UWorld::LineTraceSingle` hits meshes hidden in game

- In `Source/Runtime/Engine/World.cpp`, the static mesh path checks `Proxy->IsVisible()`, which returns `bVisible` only and ignores `bHiddenInGame`. Lua `Raycast` therefore hits meshes hidden with `SetHiddenInGame`.
- Suggested fix: in game worlds, check `Proxy->IsShown(true)` (and `Component->IsShown(true)` in the non-mesh path).

### 3. Minor

- `RayIntersectsTriangleEdges` (`Source/Runtime/Collision/Ray.cpp`) rejects hits with an absolute `fabs(det) < 1e-5f`. `det` scales with triangle area and local ray length, so tiny triangles on scaled-up meshes can be missed. A relative threshold would avoid this.
- Editor picking calls `LineTraceSingle` without a billboard resolver, so billboard hit planes face the main camera rather than the editor view camera.

### Done when

- In PIE, a test scene where the player camera manager views a separate camera actor (and the top-down view) returns the object under the cursor from Lua `ScreenToWorldRay` + `Raycast`, including after resizing the window.
- A static mesh with `SetHiddenInGame(true)` is not hit by Lua `Raycast` in game.
- `Tools/Agent/code-rules-check.ps1` and the C++ build pass.
