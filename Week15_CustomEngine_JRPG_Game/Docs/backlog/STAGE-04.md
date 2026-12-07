---
id: STAGE-04
title: Stages 1 to 5 Scenes, Hidden Paths and Ally Join Events
status: Waiting
assignee: 고준원
branch:
area: STAGE
depends_on: [STAGE-02, STAGE-03, EVO-03]
created: 2026-12-04
---

# STAGE-04 - Stages 1 to 5 Scenes, Hidden Paths and Ally Join Events

## Scope & Completion Criteria

From Planning Doc Sections 3.4, 4, 5.1, 8, 17.3 (Role C). Rules in [Evolution](../design/Evolution.md) and [StagesAndFlow](../design/StagesAndFlow.md).

- Build Stages 1-5 `.scene` files (2-3 mob encounters + 1 boss + blocked exit that opens upon unlocking Feature N):
  - **Stage 1**: Basic tutorial encounters (attack, L/R dodge, parry, swap) + Boss 1 (Texture) -> monochrome wall reveals door.
  - **Stage 2**: Stripe-telegraph mobs + Boss 2 (3D) -> flat area reveals stairs/bridge.
  - **Stage 3**: 3D jump/crouch mobs + Boss 3 (Audio) -> sound-emitting secret wall + **Priest (`백승현 코치님`) join event**.
  - **Stage 4**: Audio-cue mobs + Boss 4 (Static Mesh) -> primitive blocks become bridge/ladder.
  - **Stage 5**: Weapon-telegraph mobs + Boss 5 (Skeletal + Animation) -> crouch gap / moving mechanism + **Paladin (`임정환 코치님`) join event**.

Done when a player can progress sequentially from Stage 1 through Stage 5 exit with both coach join events and all 5 hidden paths functioning.
