# Week15 JRPG — 모듈 약속 공개 (3단계)

> 기준: 기획서 (제3차 게임잼 기획서), 커밋 `d8108a4` 모듈 구조(`jrpg_session`, `jrpg_util`, `M.Flow`), `origin/feat/UI` Phase 2 위젯(`c69b825`).  
> 의존성 방향은 아래로만 흐른다 (순환 `require` 금지):  
> `jrpg_main` → `jrpg_field`, `jrpg_battle` → `jrpg_ui` → `jrpg_util`, `jrpg_session`, `jrpg_battle_clock`, `jrpg_battle_judge` → `jrpg_data_*`, `jrpg_text`

---

## 1. 모듈 간 함수 목록

### 1.1 `jrpg_session.lua` (소유: A)
- 공용 상태 테이블: `State`, `HelpOpen`, `InputLock`, `Actors`, `Run`, `SavedEnemyPositions`
  - **주의:** `Actors`와 `Run`은 테이블 참조를 교체하지 않고 내부 키만 수정한다.
- 공용 함수: `GetHeroEffectiveAtk(hero)`, `GetHeroEffectiveSpd(hero)`, `ForEachAllHeroes(fn)`, `ApplyFieldLeaderVisual()`, `ResetRunState()`, `ComputeScoreBreakdown()`

### 1.2 `jrpg_battle.lua` (소유: A)
- `Battle.Flow`: `jrpg_main.lua`가 채우는 전환 콜백 (`EnterField(showWelcome)`, `EnterEndingCutscene()`, `EnterGameOver()`)
- `Battle.Start(encounterId)` — 조우 ID로 전투 시작 (AP 1 초기화, 적 1~3마리 배치, 속도순 턴 구성)
- `Battle.Tick(dt, pressed)` — 전투 상태 머신 갱신 (판정은 내부 `BattleClock`의 `GetDeltaTime()` 실시간 기준)
- `Battle.TriggerCommand(cmd, arg)` — `"ATTACK" | "SKILL" | "SKILL2" | "SWITCH"`
- `Battle.SelectTarget(enemyIdx)` — 다수 적 대상 선택 (`1..3`)
- `Battle.ConfirmReserveSwap(reserveIdx)` / `Battle.CloseReserveSwapMenu()` (교체 창은 `TriggerCommand("SWITCH")`로 연다)
- 타이밍 바 클릭은 `Battle.Tick`이 `pressed["MouseClick"]`으로 직접 받는다. `BtnTimingHit`에 함수를 연결하면 두 번 입력된다
- `Battle.Subscribe(listener)` — 판정·전투 이벤트 리스너 등록 `(eventName, payload)` (D/B가 구독)
- `Battle.DebugForceWin()` — 디버그 즉시 승리

### 1.3 `jrpg_field.lua` (소유: C)
- `Field.Flow`: `jrpg_main.lua`가 채우는 전환 콜백 (`StartBattle(encounterId)`)
- `Field.Enter(showWelcomeToast)` / `Field.Tick(dt, pressed)`
- `Field.SelectSlot(idx)` / `Field.SwapWithReserve()` / `Field.ExecuteInteraction(target)`
- `Field.SaveCheckpoint(encounterId, returnPosition?)` saves the run state and the supplied return position (defaults to the player's current position) before combat. `Field.SetCheckpointLevel(levelName, capsuleHalfHeight?)` registers the owning scene and optionally its player's world-space capsule half-height. With that dimension configured, proximity encounters project their return position outside the trigger and raycast down from the player's head height. The scene's player start is used if the direction is undefined or the ray finds no surface below its origin. `Field.RestoreCheckpoint()` restores the snapshot and returns the encounter ID on a successful in-run retry. The caller then starts that encounter. `Field.RestoreContinueCheckpoint()` restores the saved field position, run state, and defeated field actors after returning to the title. Its caller enters the normal field flow. Tutorial flags and elapsed time stay live across retries and title resumes.
- `Field.HasContinueCheckpoint()` (UI-03) returns whether a saved checkpoint can be resumed. `jrpg_main.lua` assigns it to `UI.ContinueAvailable`, and the Title Continue button calls `Field.RestoreContinueCheckpoint()` and then `EnterField(false)`. A checkpoint level must be registered (`Field.SetCheckpointLevel`) for Continue to appear. `JRPG_Prototype.scene` installs none, so Continue shows only in Role C checkpoint scenes (for example `Test_C_Stage01_Checkpoint.scene`).

### 1.4 `jrpg_ui.lua` (소유: D)
- `UI.W`: 생성된 위젯 테이블 (`Boot`, `Title`, `Dialogue`, `FieldHUD`, `Battle`, `Help`, `Credits`, `Result`, `GameOver`, `Pause`, `Notice`)
- `UI.CreateWidgets()` / `UI.DestroyWidgets()` / `UI.ShowOnlyScreen(widget, zOrder)`
- `UI.SetChildText` / `UI.SetChildVisible` / `UI.SetChildSlider` / `UI.BindButton`
- Evolution reveal HUD control (Role B): `UI.SetHudHidden(hidden)` / `UI.IsHudHidden()` — hides/restores `ActiveScreenWidget` while keeping `JRPG_Notice` visible for evolution banners.
- Dynamic field HUD helpers (Role C):
  - `UI.SetCheckpointStatus(textOrOpts)` — updates `CheckpointText` dynamically (`string`, `{ saved, name, stage, text }`, or `nil` to revert to automatic status).
  - `UI.ShowFieldPrompt(kind, labelOrOpts)` / `UI.HideFieldPrompt()` — updates `InteractLabel` and `BtnInteract` (`kind`: `"interact" | "warp" | "vending" | "npc" | "chest" | "save"`).
  - `UI.ShowHiddenPathToast(titleOrMsg, detail, duration)` — displays a hidden-path discovery toast on `ToastPanel`.
- Battle feedback helpers (Role A):
  - `UI.ShowDodgePromptFeedback(msg, isWarning)` — displays `Battle.InputLocked` / `Battle.InputBlocked2D` feedback on `DodgePromptText`.
  - `UI.RefreshBattleBuffs(buffs)` — renders `Battle.BuffChanged` payload (`{ { id, turns, slotIdx? }, ... }`) into `BattleBuffText`.
- Title and pause helpers (Role D, `UI-03`):
  - `UI.ContinueAvailable` — overridable function that decides whether the Title shows Continue. Default: `Checkpoint.Valid` game value. `jrpg_main.lua` replaces it with `Field.HasContinueCheckpoint`.
  - `UI.TITLE_CONTINUE_IDX = 5` — Title option index of `BtnContinue`.
  - `UI.GetTitleOrder()` — returns `{ 1, 5, 6, 2, 3, 4 }` when Continue is available, otherwise `{ 1, 6, 2, 3, 4 }` (`6` = `UI.TITLE_SETTINGS_IDX`, UI-13).
  - `UI.HitTestTitle(nx, ny)` — normalized-coordinate hit test for Title buttons (mouse input).
  - `UI.Title` shows the saved checkpoint evolution stage (`Checkpoint.Evo.Stage`) when a checkpoint exists.
  - `UI.IsPauseOpen()` — whether `JRPG_Pause.widget` is open.
  - `UI.PAUSE_OPTION_COUNT = 4` — Resume, Settings, Title, Quit (UI-13).
  - `UI.RefreshPauseMenu(cursor)` — highlights the pause option at `cursor` (1..`PAUSE_OPTION_COUNT`).

### 1.5 `jrpg_present.lua` (소유: D)
- 연출과 효과음의 창구다. 함수 목록은 파일 맨 위 주석에 있다
- 전투에서는 `jrpg_battle_present.lua`(소유: A)만 부른다. 3장의 이벤트를 받아 다음처럼 잇는다

| 전투에서 일어난 일 | 부르는 함수 |
|---|---|
| `Battle.Started` | `Present.OnBattleStart` |
| `Battle.TurnStarted` | `Present.OnTurnOrderChanged` |
| 타이밍 바가 열림 | `Present.OnAttackTimingStart` |
| `Battle.AttackJudge` | `Present.OnAttackTimingEnd`와 판정 팝업. MISS면 `Present.OnAttackJudge` |
| 공격이 실제로 맞음 (PERFECT, GOOD) | `Present.OnAttackJudge` |
| 적 타격 예고 | `Present.OnEnemyAttackWarning`. 앞 타격의 시각이 지난 뒤에 다음 타격으로 바꾼다 (`opts.element`가 `"fire"`/`"electric"`이면 속성 VFX 트리거) |
| `Battle.DefenseJudge` | `Present.OnDefenseJudge` |
| `Battle.InputLocked` | `Present.OnInputLocked(payload)` (또는 `Battle.Subscribe(Present.OnBattleEvent)`) |
| `Battle.InputBlocked2D` | `Present.OnInputBlocked2D(payload)` (또는 `Battle.Subscribe(Present.OnBattleEvent)`) |
| `Battle.BuffChanged` | `Present.OnBuffChanged(payload, opts)` (또는 `Battle.Subscribe(Present.OnBattleEvent)`) |
| `Battle.DamageApplied` | `Present.OnDamage` (피해 숫자는 여기서만 띄운다; `isHeal=true`면 회복음·VFX 포함) |
| 광폭 연타의 박자 | `Present.OnRhythmBeat`, `Present.OnRhythmEnd` |
| 정밀사격, 주문 캐스팅 | `UI.RefreshArcherCharge`, `UI.RefreshMageSequence` |
| 전투 화면을 떠남 | `Present.OnBattleEnd` |

- `Present.OnFieldEnter`, `Present.OnEnding`, `Present.Tick`은 `jrpg_main`이 부른다. `Present.OnHeroJoined`는 아직 부르는 곳이 없다
- Evolution reveal pacing hooks (Role B `EVO-03`):
  - `Present.BeginEvolutionReveal(stageNum, opts)` — `opts`: `{ hideHud = true, deferNotice = true, deferStory = true, playVfx = false, vfxTarget = actorOrPos }`. Hides active HUD and pauses story queue / defers `Evo.OnChanged` notice & story during cinematics.
  - `Present.EndEvolutionReveal(opts)` — `opts`: `{ restoreHud = true, flushNotice = false, flushStory = true, noticeDuration = 4.0 }`. Restores HUD and flushes deferred notice/story hooks.
  - `Present.IsEvolutionRevealActive()` — returns whether a reveal cinematic is active.
- Field discovery hook (Role C): `Present.OnHiddenPathFound(titleOrMsg, detail, opts)` — shows hidden-path toast, plays `hidden_path` SFX, and optionally triggers `evolve` VFX.
- `jrpg_fx.lua`의 히트스톱 길이는 `jrpg_data_party.lua`의 `JUDGE_CONFIG` (`perfectHitstopMs`, `goodHitstopMs`, `parryTimestopMs`, `dodgeTimestopMs`)에서 직접 읽어 동기화한다.

### 1.6 `jrpg_evolution.lua` (소유: B)
- `Evo.GetStage()` → 현재 진화 단계 (`0..9`), `Evo.SetStage(n)`, `Evo.Advance()`, `Evo.OnChanged(fn)`
- `Evo.Has(feature)` → `"Texture" | "3D" | "Audio" | "StaticMesh" | "Animation" | "Light" | "Shadow" | "Particle" | "Terrain"`
- 전투와 파티 코드는 `S.GetEvoStage()`, `S.HasEvoFeature(key)`로 묻는다. `key`는 적 데이터의 소문자 이름(`"3d"`, `"anim"` 등)이고, `jrpg_main`이 B의 이름으로 바꿔 잇는다
- 새 게임을 시작하면 `jrpg_main`이 단계를 0으로 되돌린다
- 보스를 이기고 필드로 돌아오면 `jrpg_main`이 그 적의 `unlockFeature` 단계로 올린다. 이미 얻은 기능이면 그대로 둔다. `"final_boss"`는 엔딩으로 가므로 올리지 않는다
- 전투를 시작하면 적의 `bossException`을 그 적의 전투 액터(`BattleEnemy`, `BattleEnemy_2`, `BattleEnemy_3`)에 `Evo.SetAlwaysOn`으로 건다. 다음 전투를 시작할 때 지운다
  - `"texture"`, `"static_mesh"`, `"anim"`, `"light"`, `"shadow"`, `"particle"`: 씬에 `EvoDirector`가 있으면 보스만 그 모습으로 보인다. `"particle"`은 `BattleVFX_Enemy`에도 건다
  - `"3d"`: 액터별로 켜는 기능이 없다. 보스가 입체로 보이게 하는 것은 콘텐츠로 만든다
  - `"audio"`: 소리는 액터를 구분하지 않는다. 씬에서 `FX.AllowBoss3Sounds(keys)`로 보스 소리를 허용한다
  - `"terrain"`: 보스 주변 지형 액터에 씬에서 직접 `Evo.SetAlwaysOn(이름, "Terrain")`을 건다
  - 필드에 서 있는 보스 액터는 전투가 건드리지 않는다. 씬에서 직접 건다

### 1.7 `jrpg_fx.lua` (소유: D)
- `FX.VFX` unified trigger table:
  - Keys: `perfect`, `good`, `parry`, `dodge`, `hit`, `fire`, `electric`, `heal`, `buff`, `evolve`.
  - Each entry defines `{ actor, fallback, scale, zOffset }`. If a specialized actor (`BattleVFX_Fire`, `BattleVFX_Electric`, `BattleVFX_Heal`, `BattleVFX_Buff`) is not yet in the scene, `FX.PlayVfx` falls back safely (`BattleVFX_Enemy` / `BattleVFX_Hero`) or no-ops without errors.
- `FX.PlayVfx(key, targetOrPos, opts)` — plays the mapped VFX when `Evo.Has("Particle")` is true, or `Evo.HasFor(vfxActor | target | opts.sourceActor, "Particle")` is true (Stage 8 Boss `bossException = "particle"`), or `opts.bossException` / `opts.force` is set.
- `FX.SFX` event feedback keys: `input_locked`, `input_blocked2d`, `buff_apply`, `buff_expire`, `heal`, `hidden_path` (in addition to existing combat/UI keys).
- Hitstop/timestop durations (`perfectHitstopMs`, `goodHitstopMs`, `parryTimestopMs`, `dodgeTimestopMs`) are read directly from `jrpg_data_party.lua` (`JUDGE_CONFIG`).

### 1.8 Pause menu & Escape routing (`jrpg_main.lua` Role A + engine binding Role B, `UI-03`)

- Engine global `SetEscapeHandledByGame(bool)` (`Source/Runtime/Script/LuaBindingsInput.cpp`, backed by `FGameViewportClient::SetEscapeHandledByGame` / `IsEscapeHandledByGame` / `ShouldForwardEscapeToGame`):
  - `true`: `Escape` is forwarded to the game instead of ending play. `Shift+Esc` always ends PIE or standalone play.
  - The flag resets on `SetWorld` and `Reset`.
  - `jrpg_main.lua` sets it `true` in every state except `BOOT_SPLASH` and `TITLE`, and sets it `false` on `EndPlay`.
- Pause flow (`jrpg_main.lua`):
  - `Esc` in `FIELD` or `BATTLE` opens `JRPG_Pause.widget` (Resume / Settings / Title / Quit). It is blocked during help, `InputLock`, the evolution cutscene (`EvoCut.IsPlaying`), the 2D spiral, dialogue, and transitions.
  - While open, the world is frozen by calling `StartHitStop(0.10, 0.0001)` every frame, `Battle.Tick` is skipped so the battle clock stays frozen, and the player is locked.
  - Keys: `W`/`Up` and `S`/`Down` move, `Enter`/`Space` select, `Esc` resumes. Mouse clicks go to `BtnResume`, `BtnPauseSettings`, `BtnPauseTitle`, and `BtnPauseQuit`.
  - Settings (UI-13) opens the settings overlay from the pause card. Closing pause also closes settings.
  - Title calls `EnterTitle`. Quit calls `EnterBootSplash` because no engine quit API is exposed.
  - Resume clears the hitstop with `StartHitStop(0, 1)`.

### 1.9 Settings menu & audio/look bindings (`jrpg_ui.lua` / `jrpg_main.lua` Role A + D, C++ bindings Role B, `UI-13`)

- Entry points: Title (`BtnSettings`, between Continue and How to Play) and Pause (`BtnPauseSettings`, between Resume and Title). The widget is `JRPG_Settings.widget` (viewport Z 48: above Pause 45, below Help 50).
- Engine globals (Role B, exposed via `sol2`; the Lua side wraps each call in `pcall` and skips it if the global is missing):
  - `SetUserVolume(channel, volume)` / `GetUserVolume(channel)` — `channel` is `"Master"` | `"Music"` | `"Effects"`, `volume` is `0..1`. Implemented by `FAudioDevice::SetUserVolume` / `GetUserVolume` (`Source/Runtime/Audio/AudioDevice.*`) and multiplied in `ComputeSourceParams` independently of the evolution audio gate (`Evo.Has("Audio")`). `Music` covers sounds played through an AudioComponent (BGM actors); `Effects` covers component-less `PlaySound2D` / `PlaySoundAtLocation`.
  - `SetCameraLookSensitivity(scale)` (`Source/Runtime/Script/LuaBindingsInput.cpp`) sets `ATopDownPlayerController::CameraLookSensitivity`, clamped to `0.1..3`, and multiplies mouse yaw in `OnCameraRotate`. Returns `false` for other controllers.
- `UI.SETTINGS` row table (`jrpg_ui.lua`): each row has `key`, `label`, `min`, `max`, `step`, `default`, `audio`, `fmt`, `apply`.
  - Row 1: mouse sensitivity, `x0.25..x2.50`, step `0.05`, default `1.0`.
  - Rows 2-4: master / music / effects volume, `0..100` (stored as `0..1`, step `0.05` = 5 units), default `100`, `audio = true`.
- `UI.SETTINGS_BACK_ROW` (= row 5) and `UI.SETTINGS_ROW_COUNT` (= 5) — the back button is the last row.
- Helpers:
  - `UI.GetSettingValue(row)` / `UI.SetSettingValue(row, v)` — `SetSettingValue` snaps to the row's step, stores via `SetGameValue`, and calls `apply`.
  - `UI.ApplySavedSettings()` — re-applies stored values; called by `CreateWidgets`.
  - `UI.IsSettingsOpen()` / `UI.ToggleSettings(open)` / `UI.RefreshSettingsMenu(cursor)` / `UI.AdjustSetting(row, dir)`.
  - `UI.TickSettings()` — polls slider drags and reverts locked audio rows.
  - `UI.TITLE_SETTINGS_IDX = 6`.
- Game value keys (per run, no disk save): `Settings.LookSensitivity`, `Settings.Volume.Master`, `Settings.Volume.Music`, `Settings.Volume.Effects`.
- Volume rows are locked (dimmed, value `-`, note shown in `SettingsAudioNote`) until `Evo.Has("Audio")` (Stage 3).
- Input (`jrpg_main.lua`): `OpenSettings` / `CloseSettings` / `TickSettingsMenu`. `W`/`S` moves the row, `A`/`D` adjusts, `Esc` or `Backspace` closes, and `Enter`/`Space` on the back row closes. While settings is open, title and pause input is blocked. On Title, `SetEscapeHandledByGame` is `true` while settings is open so `Esc` closes it instead of ending PIE.

### 1.10 BGM swap binding & `FX.PlayBgm` (`jrpg_fx.lua` / `jrpg_main.lua` Role D + A, C++ binding Role B, `AUDIO-01`)

- Engine method (Role B, `Source/Runtime/Script/LuaBindingsActor.cpp`): `actor:SetAudioSound(path)` stops the actor's first `AudioComponent`, swaps its sound to `path` (same path format as `PlaySound2D`), and returns `false` if the sound or the component is missing. Call `actor:PlayAudio()` afterwards.
- `FX.BGM_PATHS` (`jrpg_fx.lua`): `title`, `field`, `battle`, `boss`, `ending` mapped to `Content/Sounds/BGM/BGM_*.wav`.
- `FX.SetBgmFallbackActor(actor)`: set by `jrpg_main.lua` `BeginPlay` to the director (`JRPG_GameDirector`, `BGM_Audio` component).
- `FX.PlayBgm(key)`: if a scene actor named in `FX.BGM` exists, it plays that actor. Otherwise it swaps the fallback actor's sound to `FX.BGM_PATHS[key]` and plays it. No scene edits are required. `jrpg_main.lua` plays `title` on `EnterTitle`.
- Mute rule is unchanged: all playback still passes through the evolution audio gate (`jrpg_evo_audio.lua`). BGM uses the `Music` user-volume channel (AudioComponent), and SFX uses `Effects`.

---

## 2. 적 · 조우 패턴 형식 (`jrpg_data_enemy.lua`, 소유: C)

### 2.1 공격 칸(`cells`) & 예고(`telegraph`) & 속성(`element`)
- `cells` 프리셋 또는 칸 이름 배열(`"CENTER"`, `"LEFT"`, `"RIGHT"`, `"UP"`, `"DOWN"`):
  - `"SINGLE"` = `{ "CENTER" }` (아무 방향 회피 또는 쳐내기)
  - `"HORIZONTAL"` = `{ "LEFT", "CENTER", "RIGHT" }` (`W/S` 회피 또는 쳐내기; 2D 단계에선 쳐내기 전용)
  - `"VERTICAL"` = `{ "UP", "CENTER", "DOWN" }` (`A/D` 회피 또는 쳐내기)
  - `"ALL_CELLS"` = `{ "UP", "DOWN", "LEFT", "CENTER", "RIGHT" }` (쳐내기 전용)
- `telegraph`: `"grid"`, `"pattern"`, `"audio"`, `"weapon"`, `"windup"`, `"feint"`, `"flash"`, `"shadow"`, `"particle"`
  - 전투가 직접 보여 주는 것과 필요한 기능: `"audio"`(`audio`, 타격 220ms 전 예고음), `"feint"`(`anim`, 가짜 돌진), `"flash"`(`light`, 타격 280ms 전 번쩍임), `"shadow"`(`shadow`, 4.2m 뛰어올랐다가 타격 시각에 착지)
  - 기능을 얻지 못했고 `bossException`도 아니면 예고 없이 보통 공격으로 나온다
  - `"pattern"`(`texture`)과 `"weapon"`(`static_mesh`)은 안내 문구만 나온다. 무늬와 무기 모양은 적의 에셋으로 보여 준다
  - `"windup"`과 `"particle"`은 전투 코드가 쓰지 않는다. 낙하 공격의 바닥 그림자 크기도 전투 코드가 바꾸지 않는다
- `element`: `"none"`(기본), `"fire"`(회피만 가능), `"electric"`(쳐내기만 가능)
  - `particle`을 얻었거나 `bossException = "particle"`인 적만 속성이 적용된다. 아니면 `"none"`으로 다룬다
  - `"fire"`는 `"ALL_CELLS"`와 함께 쓰지 않는다. 회피할 칸도 없고 쳐낼 수도 없다
- `targetRule` (패턴마다): `"random"`(기본), `"lowest_hp"`, `"all_allies"`(파티 전체)
  - 도발 중이면 `"random"`과 `"lowest_hp"`는 도발한 탱커를 노린다. `"all_allies"`에는 도발이 듣지 않는다
- `patternSelect` (적마다): `"cycle"`(순서대로, 기본), `"random"`, `"hp_phase"`
  - `"hp_phase"`는 HP 비율이 패턴의 `hpMin` 초과 `hpMax` 이하일 때만 그 패턴을 쓴다. 안 쓰면 `hpMin = 0.0`, `hpMax = 1.0`. 맞는 패턴이 없으면 전체에서 고른다
- `kind`: `"mob"`, `"boss"`, `"final_boss"`
  - `"boss"`를 이기면 전원 완전 회복 후 필드로, `"final_boss"`를 이기면 엔딩으로 간다
- `patterns`가 없는 적은 프로토타입 기본 패턴을 쓴다. 프로토타입 보스의 2페이즈와 전체 메테오도 `patterns`가 없는 보스에게만 나온다

### 2.2 적 패턴 예시 (3연타 포함)
```lua
s2_boss_3d = {
    id            = "s2_boss_3d",
    name          = "입체 큐브 수호자",
    stage         = 2,
    kind          = "boss",         -- "mob" | "boss" | "final_boss"
    maxHp         = 500,
    atk           = 32,
    spd           = 11,
    scale         = 1.45,
    unlockFeature = "3d",
    bossException = "3d",
    patternSelect = "cycle",        -- "random" | "cycle" | "hp_phase"
    patterns = {
        {
            id         = "triple_test",
            name       = "삼연격 (수직 → 수평 → 전체)",
            targetRule = "random",
            warnLeadMs = 600,       -- 빨간 칸 예고 → 첫 타격 (최소 500ms)
            hits = {
                { timeMs = 600,  cells = "VERTICAL",   dmgMult = 0.85, telegraph = { "grid" }, element = "none" },
                { timeMs = 1150, cells = "HORIZONTAL", dmgMult = 0.95, telegraph = { "grid" }, element = "none" },
                { timeMs = 1700, cells = "ALL_CELLS",  dmgMult = 1.15, telegraph = { "grid" }, element = "none" },
            },
        },
    },
}
```

### 2.3 조우 테이블 (`ENCOUNTER_DB`)
```lua
s2_boss = {
    id         = "s2_boss",
    stage      = 2,
    isBoss     = true,
    enemies    = { "s2_boss_3d" },  -- 1~3마리
    tutorialId = "dodge_3d",        -- jrpg_text.lua의 TUTORIAL_LINES 키
    introMsg   = "2D 세상에서 혼자 입체로 회전하는 적이 나타났다!",
}
```

- `ENCOUNTER_DB`도 `ENEMY_DB`처럼 `jrpg_data_enemy.lua`가 반환하는 테이블에 넣는다
- `Battle.Start(id)`는 `ENCOUNTER_DB`에서 먼저 찾고, 없으면 `ENEMY_DB`의 적 하나로 시작한다
- `ENEMY_DB`에 없는 적 ID는 로그를 남기고 건너뛴다
- `tutorialId`: 전투가 시작될 때 `TUTORIAL_LINES[tutorialId]` 한 줄을 띄운다. 조우 이름이 아니라 기믹 이름(`"dodge_3d"`, `"audio_cue"`, `"shadow_cue"`, `"element"` 등)을 쓴다
  - 한 번 띄우면 `Tutorial.Seen.<tutorialId>` 게임 값을 1로 저장하고 다시 띄우지 않는다. 같은 ID를 여러 조우에 넣어도 처음 한 번만 나온다
  - 새 게임을 시작하면 `jrpg_main`이 이 값을 지운다. 체크포인트를 되돌릴 때는 이 값을 되돌리지 않아야 재도전에서 다시 나오지 않는다
  - `TUTORIAL_LINES`에 없는 ID는 로그만 남긴다

---

## 3. 판정 · 전투 이벤트 목록 (소비자: D UI/사운드, B 연출)

`side`는 `"ALLY"` 또는 `"ENEMY"`이고, `slotIdx`는 그 편의 자리 번호(1~3)다.

| 이벤트명 | 발생 시점 | Payload | 관련 위젯 |
|---|---|---|---|
| `Battle.Started` | 전투 진입 | `{ encounterId, isBoss, enemyCount, tutorialId }` | `JRPG_Battle` |
| `Battle.TurnStarted` | 턴 시작 | `{ side, slotIdx, actorId, turnQueue, round }` | `TurnOrderPanel`, `TurnQueueBg1..7` |
| `Battle.ApChanged` | 공용 AP 변동 | `{ ap, maxAp, delta, reason }` | `SharedApPanel`, `SharedApPip1..5_On` |
| `Battle.TargetChanged` | 대상 적 변경 (쓰러져서 자동으로 바뀔 때 포함) | `{ enemyIdx }` | `EnemySelected1..3` |
| `Battle.AttackJudge` | 타이밍 바 판정 (기본 공격, 광폭 연타 첫 타, 정밀사격) | `{ slotIdx, enemyIdx, action, grade, offsetMs, mult, apGain }` | `JudgePopupText` |
| `Battle.DodgeWarn` | 적 타격 예고 시작 | `{ targetSlots, hitIdx, hitTotal, cells, cellPreset, leadMs, timeMs, telegraph, element, allowVertical }` | `DodgeGridPanel` (`DodgeCell_*`) |
| `Battle.DefenseJudge` | 회피/쳐내기/피격 판정 | `{ targetSlots, hitIdx, hitTotal, result, dir, offsetMs, damage, apGain, counterDmg, element }` | `JudgePopupText`, `DodgeGridPanel` |
| `Battle.InputLocked` | 판정 창 밖 오입력 잠금 | `{ lockMs, key, offsetMs, reason }` | `DodgePromptText` |
| `Battle.InputBlocked2D` | 2D 단계에서 W/S 입력 | `{ key }` | `DodgePromptText` |
| `Battle.DamageApplied` | 피해/회복 확정 | `{ side, slotIdx, amount, isHeal, isCounter, isDead }` | `DamageNum_Enemy1..3`, `DamageNum_Ally1..3` |
| `Battle.BuffChanged` | 효과가 걸림, 라운드가 지남, 교체로 풀림 | `{ buffs }` | `BattleBuffText` |
| `Battle.Ended` | 승패 확정 | `{ outcome, encounterId, isBoss, unlockEvo, stats }` | `JRPG_Result` / `JRPG_GameOver` |

- `grade`: `"PERFECT"`, `"GOOD"`, `"MISS"`. `action`: `"ATTACK"`, `"BERSERK_COMBO"`, `"SNIPE"`
- `offsetMs`: 음수 = 빠름, 양수 = 늦음. 누르지 않고 끝난 `AttackJudge`에는 없다(`nil`)
- `result`: `"DODGE"`, `"PARRY"`, `"HIT"`. `DefenseJudge.damage`는 예정 피해이고, 실제로 깎인 값은 `DamageApplied.amount`다
- `cells`: `{ LEFT = true, CENTER = true, ... }`
- `buffs`: 지금 걸린 효과 전체 목록 `{ id, turns, slotIdx }`. `id`는 `"soft_skill"`, `"taunt"`, `"paladin"`, `"enemy_blind"`이고, `slotIdx`는 `taunt`와 `paladin`에만 있다
- `outcome`: `"VICTORY"`, `"DEFEAT"`. `unlockEvo`는 승리했을 때 적의 `unlockFeature`(없으면 `nil`)이고, 단계는 이 이벤트가 아니라 필드로 돌아온 뒤에 오른다 (1.6)
- `stats`: 이번 전투의 `{ rounds, parry, dodge, damageTaken }`

---

## 4. 전투 시계 API (`jrpg_battle_clock.lua`, 소유: A)

```lua
local BattleClock = require("jrpg_battle_clock")
local clock = BattleClock.New()

clock:Reset()                        -- 0ms 초기화, 정지·입력잠금 해제
clock:Update(realDtSec)              -- GetDeltaTime() 전달 (슬로모 무관, Pause 중 0ms 진행)
clock:NowMs()                        -- 현재 전투 시계 누적 시각 (ms)
clock:Pause(durationMs, reason)      -- 히트스톱/타임스톱 동안 시계 완전 정지
clock:SetManualPause(bool, reason)   -- 일시정지/튜토리얼 수동 정지
clock:IsPaused()                     -- 정지 여부
clock:OffsetMs(targetTimeMs)         -- NowMs() - targetTimeMs (음수=빠름, 양수=늦음)
clock:IsInWindow(targetTimeMs, halfMs) -- |offset| <= max(24, halfMs)
```

---

## 5. 미결정 항목 ([AGENTS.md](../../AGENTS.md) 5장)

- 연타 간격(350ms) 대비 판정 창 상한, 늦은 입력 피해 확정 시점, 전체 공격 쳐내기 AP, 연타 중 사망 시 중단, 기술 Perfect AP, 성기사 강화 단일 대상 배율, 마법사 AP/범위, 도발 지속 시간은 `jrpg_data_party.lua`와 `jrpg_battle_judge.lua`의 `DEFAULT_CONFIG` 설정값으로 분리해 두었으며, 확정 시 데이터 파일로 고정한다.
- 판정 창 수치는 `jrpg_data_party.lua`의 `JUDGE_CONFIG`에서 바꾼다. `DEFAULT_CONFIG`와 이름이 같으면 `JUDGE_CONFIG`가 우선한다.
