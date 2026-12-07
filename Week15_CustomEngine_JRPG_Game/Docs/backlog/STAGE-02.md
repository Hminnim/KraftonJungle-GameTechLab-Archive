---
id: STAGE-02
title: Stage Scene Template, Field Movement, Vending Machine and Stage Warp
status: Waiting
assignee: 고준원
branch:
area: STAGE
depends_on: [STAGE-01]
created: 2026-12-04
---

# STAGE-02 - Stage Scene Template, Field Movement, Vending Machine and Stage Warp

## Scope & Completion Criteria

From Planning Doc Sections 4, 8, 14, 17.2, 17.3 (Role C). Rules in [StagesAndFlow](../design/StagesAndFlow.md).

- Author a reusable stage `.scene` template from `JRPG_Prototype.scene` containing field area, embedded battle arena, boss spawn, and next-stage exit gate.
- Support 2D field movement (orthographic top-down camera following player, fixed angle, cursor visible) for Stages 1-2 and 3D spring-arm third-person (mouse rotation, cursor hidden) for Stages 3+.
- Remove treasure chests and save crystals from `jrpg_field.lua`; replace Healing Fountain with Jungle Signature Drink Vending Machine (`정글 시그니처 음료 자판기`, full heal all 6 heroes on `[F]`).
- Implement boss encounter entry (short intro camera/dialogue cue when approaching fixed boss position before entering battle) and optional mob patrol/chase AI on the field.
- Extend debug `F9` warp with direct stage-jump shortcuts for presentation demos.

Done when the stage template runs field exploration, vending machine heal, encounter entry/return, and debug stage jumps cleanly in both 2D and 3D modes.
