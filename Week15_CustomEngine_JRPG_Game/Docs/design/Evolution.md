# Evolution System Design

> Purpose: Rules for the 9-stage engine/graphics evolution, boss exceptions, pre-animation visuals, UI evolution, and reveal cinematics (Sections 3, 11.3, 12, 13). | Parent: [design/README](README.md)

## 1. Nine Evolution Stages

Defeating Boss N unlocks Feature N, opens the hidden path to Stage N+1, and introduces Feature N's combat gimmick starting in Stage N+1. Evolution state applies to both field and battle stages and re-applies whenever a stage level loads.

| Stage | Boss Concept | Unlocked Feature | New Combat Gimmick (Next Stage+) | Field Unlock (Hidden Path) |
|---|---|---|---|---|
| 1 | Solo textured enemy | Texture | Enemy pattern stripes telegraph direction (horizontal = horizontal slash, vertical = vertical) | Monochrome wall reveals a door with texture |
| 2 | Solo 3D enemy in 2D world | 3D Perspective | Jump (`W`) / Crouch (`S`) dodge unlocked; horizontal slashes appear regularly | Flat surface reveals stairs/bridge to upper path |
| 3 | Solo audible enemy | Audio | Audio telegraph cue before hit; Barbarian rhythm beat sound | Find secret passage wall emitting sound |
| 4 | Solo real-model enemy | Static Mesh | Weapon shape telegraphs direction (long blade = horizontal, hammer = vertical) | Primitive blocks become bridge/ladder models |
| 5 | Solo animated enemy | Skeletal + Animation | Wind-up animation telegraphs timing; feint attacks | Crouch through narrow gap; moving mechanisms |
| 6 | Glowing enemy | Lighting + Normal Map | Dazzle attack (flash right before judgment); Paladin light buff | Normal map reveals wall relief hiding a door |
| 7 | Shadow mass enemy | Shadows | Aerial drop attack: ground shadow size telegraphs timing | Invisible platforms revealed only by shadows |
| 8 | Effect-wrapped enemy | Particles | Elemental attacks (e.g., Fire = dodge only, Electric = parry only) | Fire burns vines; wind guides path |
| 9 | Ground-shaping enemy | Heightfield Terrain | Combined gimmicks | Flat ground rises into mountain path to Final Boss |
| Final | `수료 심사` | Ending (Graduation) | All mechanics tested | None |

## 2. Boss Exception Rule

Boss N already possesses Feature N before the player unlocks it. Evolution toggles must support per-object overrides ("always enable Feature N on this actor/component"):
- Boss 1: Textured material in untextured world.
- Boss 2: Rotated/tilted with shaded faces inside orthographic view to read as 3D.
- Boss 3: Audible SFX inside completely muted world.
- Boss 4-9: Real model, animation, lighting, shadow, particles, or raised terrain around Boss only.

## 3. Primitive & Pre-Animation Visual Rules (Stages 1-5)

**Class Representative Colors & Primitive Shapes** (consistent across meshes, UI, and effects; **red is reserved exclusively for danger cells**):
- Barbarian (`고준원`): Orange / Large cube
- Dodge Tank (`황성민`): Blue / Wide box
- Archer (`김종곤`): Green / Thin capsule
- Mage (`박석원`): Purple / Sphere
- Priest (`백승현 코치님`): White / Cylinder
- Paladin (`임정환 코치님`): Yellow / Cone
- Normal enemies: Gray / Black tones (except Boss exceptions).
- Enemy primitive shapes (before Static Mesh; Boss 4 shows its mesh from the start via its exception):
  - Normal mob: gray X made of two crossed bars with a black center block. It lies flat in the 2D top-down view and stands facing the party from 3D onward.
  - Boss: black sphere with 4 radial spikes and a 3-horn crown (spiked mine).
  - Final Boss (`수료 심사`): same silhouette with 8 radial spikes and a deep violet core (red stays reserved for danger cells).
- Enemy models (Static Mesh onward): bosses use one model per feature, and mobs pick a random mob model per enemy type. Enemies carry no weapon meshes and attack bare-bodied; weapon assets are hero-only. The Stage 4+ weapon-shape telegraph therefore cannot rely on an enemy weapon mesh (open item for the combat owner).

**Pre-Animation Motion Fallbacks** (Battle requests only an action verb; evolution picks tween vs animation):
- Attack: lunge toward target and return (tween)
- Hit: shake + flash
- Dodge: slide to adjacent cell
- Jump / Crouch: move up / squash scale
- KO: tip over and turn gray

## 4. UI Evolution (3 Tiers Confirmed) & Audio Gate

- **Tier 0** (`Evo.Stage == 0`): Solid monochrome boxes (`TexturePath = ""`), Korean pixel font (`Galmuri11`), no portraits/decorations (class color squares), muted.
- **Tier 1** (`Evo.Stage 1..4`): Basic `T_UI_*` frames, portraits/gauges visible, pixel font maintained; UI click/focus/turn SFX unlock at `Evo.Stage >= 3`.
- **Tier 2** (`Evo.Stage 5..9`): High-res font (`Pretendard`), full ornate panels, crests, and highlights.
- **Audio Gate & 3-Tier Audio Evolution**: Complete silence during Stages 1-3 (`Evo.Stage < 3`) before unlocking Audio (Stage 3 Boss defeat), except Boss 3's exception sounds. Once unlocked (`AUDIO-05`), both BGM and standard SFX evolve across 3 tiers: **Tier 1 (`Evo.Stage 3..5`)** 8-bit chiptune -> **Tier 2 (`Evo.Stage 6..8`)** 16-bit/FM synth -> **Tier 3 (`Evo.Stage 9+` / Final Boss & Ending)** completed full arrangement (details in [Audio](Audio.md#6-three-tier-audio-evolution-audio-05)). No commercial audio; free-license or original sounds only. Coach voice cloning/real-name memes require prior consent before presentation.

## 5. Boss Evolution Reveal Sequence

Common framework + 9 feature-specific reveals (step 3-4 duration: `3-5s`; skippable with `Tab`):
1. Boss defeat slow-motion -> 2. Freeze frame -> 3. Unlock banner (`OO 기능 획득`) -> 4. Feature reveal cinematic (e.g., 3D camera tilt, lights turning on, sun moving shadows, terrain rising) -> 5. Result screen -> 6. Return to field -> 7. Camera pans to newly opened hidden path.

## 6. World Atmosphere Progression (Stages 6-9)

After the Light unlock the field environment changes gradually, and each stage shows the feature just unlocked at its best. The day winds down toward the Final Boss (`수료 심사`), and the uncanny elements grow stronger stage by stage. Elements accumulate.

| Stage | Unlocked Feature | Environment | Why it shows the feature |
|---|---|---|---|
| 6 | Lighting + Normal Map | Golden-hour haze, low warm sun | Grazing warm light shows normal map relief and glass reflections. |
| 7 | Shadows | Overcast dusk, distant lightning with thunder | A low sun casts long shadows across the courtyard; lightning flashes make the shadows jump. |
| 8 | Particles | Night under a red moon, steady rain, red tint | Rain particles read against the dark sky; the red moon is the first clearly uncanny element. |
| 9 | Heightfield Terrain | Dark slate-blue void vortex sky, violet dimensional rift, ruined boss approach with floating pillars & rocks | Rising terrain opens the boss approach framed by floating ruins, orbiting rocks, and rising void dust before the Final Boss. |

- Stages 0-5 keep the scene's original sky and light.
- On a stage change the sun, sky light, and fog blend over about 4 s; the sky panorama switches at the start of the blend.
- Battles keep their own arena atmosphere; the field atmosphere returns after the battle. One shared module (`jrpg_evo_atmosphere.lua`) owns the sun, sky, and fog for both.
