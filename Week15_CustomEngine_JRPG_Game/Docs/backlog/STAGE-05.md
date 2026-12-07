---
id: STAGE-05
title: Stages 6 to 9, Heightfield Terrain Stage and Final Boss Arena
status: Waiting
assignee: 고준원
branch:
area: STAGE
depends_on: [STAGE-04, EVO-04]
created: 2026-12-04
---

# STAGE-05 - Stages 6 to 9, Heightfield Terrain Stage and Final Boss Arena

## Scope & Completion Criteria

From Planning Doc Sections 3.4, 4, 8, 17.3 (Role C). Rules in [Evolution](../design/Evolution.md) and [StagesAndFlow](../design/StagesAndFlow.md).

- Build Stages 6-9 and Final Boss `.scene` files:
  - **Stage 6**: Wind-up/feint mobs + Boss 6 (Light + Normal Map) -> normal-map relief reveals hidden door.
  - **Stage 7**: Dazzle mobs + Boss 7 (Shadows) -> shadow-only invisible platforms.
  - **Stage 8**: Aerial shadow-drop mobs + Boss 8 (Particles) -> fire burns vines, wind guides path.
  - **Stage 9**: Elemental mobs + Boss 9 (Terrain) -> flat plane rises into heightfield mountain path (`_Flat` -> `_Terrain`).
  - **Final Stage**: Final Boss (`수료 심사`) arena -> Victory triggers Ending cutscene, world panorama camera, Staff Roll, and cumulative Result/Rank screen.

Done when Stages 6-9 and the Final Boss arena play through to the Ending and Staff Roll cleanly.
