# 에셋 폴더·이름·진화 버전 규칙 (약속 7, 담당: B)

새 에셋은 B를 거쳐 들어온다. 아래 규칙을 지키면 진화 단계 전환(`jrpg_evolution.lua`)이 자동으로 붙는다.

## 폴더

```
Content/Evo/
  Characters/<직업>/     Barbarian, Tank, Archer, Mage, Priest, Paladin
  Enemies/<적 ID>/       C의 적 데이터 ID와 같은 이름 (예: Slime, Boss_01)
  Props/<이름>/          벽, 바위, 문 같은 스테이지 오브젝트
  Effects/<이름>/        파티클 텍스처·머티리얼
  Shared/                여러 곳에서 같이 쓰는 텍스처·머티리얼
Content/Sounds/          사운드 (D에게 전달)
Content/Fonts/           폰트 (D에게 전달)
```

- 기존 `Content/Models/*`(프로토타입 에셋)은 그대로 둔다. 새로 받은 것만 `Content/Evo/` 아래에 넣는다.
- 폴더·파일 이름은 **영문 PascalCase**, 공백·한글 금지.
- 한 에셋에 딸린 파일(모델, 텍스처, 머티리얼, `.mtl`)은 같은 폴더에 둔다.

## 파일 이름

| 종류 | 이름 | 예 |
|---|---|---|
| 모델 | `<이름>.obj` / `.fbx` | `Slime.obj` |
| 색 텍스처 | `T_<이름>.png` | `T_Slime.png` |
| 노멀 맵 | `T_<이름>_N.png` | `T_Slime_N.png` |
| 머티리얼 | `M_<이름>.mat` | `M_Slime.mat` |
| 애니메이션 | 원본 이름 유지 | `UAL1_Standard_Armature_Roll.anim.bin` |

- `.obj.bin` 등 변환 결과물은 git에 올리지 않는다 (`.gitignore`가 거른다). 씬에서도 `.obj` 경로로 지정한다 (`.bin` 경로로 지정하면 다른 PC에서 Cube로 바뀐다).
- 받아 온 에셋은 `Content/Evo/CREDITS.md`에 한 줄씩 적는다: 파일, 출처 URL, 라이선스. 상업 음원 금지 (13장).

## 진화 버전 (씬에서 오브젝트 만들기)

한 액터 안에 **같은 이름 + 접미사**로 버전 컴포넌트를 형제로 둔다.

| 컴포넌트 이름 | 내용 | 보이는 단계 |
|---|---|---|
| `<이름>_Shape` | 기본 도형 (단색 큐브·구·원기둥·캡슐 등) | 0단계 ~ |
| `<이름>_Tex` | 텍스처를 입힌 도형 (없어도 됨) | Texture 이후 |
| `<이름>_Mesh` | 실제 모델 | StaticMesh 이후 |

- 없는 버전은 건너뛴다. 지금 단계에 맞는 버전 하나만 보이고 충돌한다.
- 버전끼리 부모·자식으로 두지 않는다 (숨기기가 자식까지 퍼진다).
- 씬에 `EvoDirector` 액터 + `Content/Scripts/jrpg_evolution_director.lua`가 있어야 한다.
- 캡슐 도형은 `Content/Models/Shapes/Capsule.obj` (반지름 0.5, 높이 2, 가운데 기준).

## 바닥 (지형 토글)

- 같은 자리에 바닥 두 벌: 액터 이름 끝 `_Flat`(평지, 지형 전) / `_Terrain`(랜드스케이프, 지형 후). 보이기와 충돌이 같이 바뀐다.
- 보스 9 주변만 솟은 땅: 작은 지형 액터(예: `BossMound_Terrain`) + `Evo.SetAlwaysOn("BossMound_Terrain", "Terrain")`.

## 진화 연출 배치 (기능 켜짐 연출, `jrpg_evo_turnon.lua`)

보스를 이기면 "OO 기능 획득" 연출이 나온다. 아래 이름으로 씬에 두면 그 기능 연출이 그곳을 비춘다. 없으면 지금 화면 그대로 진행한다.

| 이름 | 기능 | 내용 |
|---|---|---|
| `EvoReveal_<기능 Id>` | 모두 | 연출 동안 쓸 카메라(`ACameraActor`). 예: `EvoReveal_3D`, `EvoReveal_Light` |
| `EvoReveal_3D_Focus` | 3D | (선택) 탑뷰가 처음 내려다볼 점. 없으면 카메라 정면 10m |
| 지붕·다리 아래 통로 | 3D | 탑뷰에서는 덮개만 보이고, 기울이면 입구가 드러나게 |
| 벽에 난 통로 | 빛 | 바닥·벽을 바깥 벽과 **같은 단색**으로. Unlit에서는 평평한 벽처럼 보인다. 해 방향은 벽·바닥과 각도가 다르게 |
| `EvoLamp_1`, `EvoLamp_2` … | 빛 | 통로를 따라 놓는 램프(광원 포함). 번호 순서로 하나씩 켜진다 |
| 이름 끝 `_ShadowOnly` | 그림자 | 안 보이는 다리·발판. 그림자만 드리우고 충돌은 있다. 그림자 기능 전에는 그림자도 없다 |
| `_Flat` / `_Terrain` | 지형 | 위 "바닥" 규칙 그대로. 지형이 아래에서 솟아오른다 |

## 새로 열린 길 (연출 마지막, `jrpg_evo_path.lua`)

필드로 돌아온 뒤 카메라가 그 기능으로 열린 길을 비추고 플레이어에게 돌아온다. 보는 동안 입력은 잠기고 Tab으로 넘긴다. 비출 곳이 없으면 건너뛴다.

| 이름 | 내용 |
|---|---|
| `EvoPath_<기능 Id>` | 비출 곳 (빈 액터나 길 자체). 예: `EvoPath_Light` |
| `EvoPath_<기능 Id>_1`, `_2` … | 여러 곳이면 번호 순서로 |
| `EvoPathCam` | 3D 이후 자동 위치로 움직일 카메라(`ACameraActor`). 씬에 하나만. 2D 단계는 없어도 된다 |
| `EvoPathCam_<기능 Id>` | (선택) 첫 곳을 원하는 각도로 보여 줄 고정 카메라 |

### 엔딩 월드 파노라마 (최종 보스 격파 → 엔딩 컷신·스태프롤)

| 이름 | 내용 |
|---|---|
| `EvoEndingCam` | (선택) 파노라마를 찍을 카메라. 없으면 `TitleCamera`, 그것도 없으면 `EvoPathCam`을 쓴다 |
| `EvoEndingCam_1`, `_2` … | (선택) 경유 카메라. 2대 이상이면 번호 순서로 순회 비행, 없으면 중심점 위를 자동으로 돈다 |
| `EvoEndingFocus` | (선택) 자동 오르빗 중심점. 없으면 플레이어 위치 |

## 캐릭터 액터

- **버전이 있는 캐릭터는 액터 클래스를 `AActor`로 만든다.** `ASkeletalMeshActor`는 `USkeletalMeshComponent`라는 기본 컴포넌트에 테스트용 막대 메시를 넣어 두므로, 스켈레탈 컴포넌트 이름을 `Body_Mesh`로 바꾸면 막대가 따로 남는다.
- **루트(기준점)는 발바닥.** 숙이기가 발을 기준으로 납작해진다 (`jrpg_action.lua`).
- 로컬 X = 전방, Y = 오른쪽, Z = 위, 단위 m (약속 8).
- 도형 단계 모양·색은 기획 3.3: 바바리안 주황 정육면체, 탱커 파랑 넓은 직육면체, 활 초록 가는 캡슐, 마법사 보라 구, 사제 흰 원기둥, 성기사 노랑 원뿔.
- 빨강은 위험 칸 표시 전용. 적은 회색·검정 (보스 예외 제외).

## 보스 예외

보스 N은 자기 기능을 이미 가진다 (기획 3.2). 스테이지 씬 스크립트의 `BeginPlay`에서:

```lua
local Evo = require("jrpg_evolution")
Evo.SetAlwaysOn("Boss_06", "Light")      -- 액터 이름, 기능 Id
```

## 시연 씬
- `Scenes/Test_B_BattleSandbox.scene` — 예전 evotest·Test_B_EnemyDB·Test_B_BattleArena를 합친 B 통합 테스트 씬. 단계 키 PageUp/PageDown/Home/End, G 다음 기능 획득 연출, K 마지막 기능의 새 길 다시 보기, N/M 조우 고르기, B/V 전투 시작. 월드에 배치된 BattleArenaAnchor 포함.
- 씬에 인스턴스로 적은 머티리얼은 색 텍스처 칸이 비면 검게 나온다. `jrpg_evo_look`이 시작 때 WhiteTexture로 채운다.

## 아군 캐릭터 겉모습 (`jrpg_evo_hero.lua`, EVO-04)
- 스태틱 메시 기능 전: 직업 도형. 바바리안 주황 정육면체, 회피 탱커 파랑 넓은 상자, 활 딜러 초록 가는 캡슐, 마법사 보라 구, 사제 흰 원기둥, 성기사 노랑 원뿔. 색은 `jrpg_ui.lua`의 `CLASS_COLORS`.
- 스태틱 메시 기능 후: 마네킹(스켈레탈)에 직업 색. 무기 메시는 에셋을 구한 뒤.
- 씬은 고치지 않는다. 실행 중에 `EvoHeroShape` 컴포넌트를 붙인다 (C++ `actor:AddStaticMeshComponent(이름, 메시)`). 대상: `BattleHero_1~3`(= `Run.party[1~3]`), `Player`(= 리더).
- 도형 크기·종류는 `Hero.Shapes` 표에서 바꾼다. 기본 도형 메시: `Cube`, `Sphere`, `Cylinder`, `Cone`, `Capsule`(새로 추가, 폭 1·높이 2).
- 2D(3D 기능 전)에서는 도형 방향을 화면 축에 고정한다 (`GetTopDownYaw()`). 캐릭터가 돌아도 위에서 본 도형은 돌지 않는다.
- 캐릭터 캡슐이 게임에서 숨김(`bHiddenInGame`)이면 이 엔진은 그 아래 메시까지 안 그린다. 그래서 도형을 입힐 때 캡슐 숨김을 푼다 (`comp.HiddenInGame`).

## 아군 영웅 메시·믹사모 애니 (`jrpg_evo_hero.lua` `Hero.Meshes`, `jrpg_evo_animset.lua`, EVO-04)
- 메시: `Content/FBX/Hero_<직업>/Hero_<직업>.fbx.bin` 6종 (Barbarian, WarriorTanker, Archer, Mage, Cleric, Paladin). 모두 믹사모 리그라 공용 스켈레톤 `FBX/Hero_Archer/Hero_Archer.skeleton` 하나를 쓴다.
- 애니: `Content/FBX/Anim_<이름>/Anim_<이름>.anim.bin` 50개 (믹사모 Pro Longbow 팩 39 + 추가 11, 애니만 임포트). 스켈레톤 이동 리타깃: `mixamorig:Hips` = `AnimationScaled`, 나머지 = `Skeleton` → 키가 다른 메시도 같은 애니를 쓴다.
- 4단계(스태틱 메시)부터 전투 슬롯·필드 플레이어의 스켈레탈이 파티원 직업 메시로 바뀌고, 애니 그래프가 믹사모 세트로 다시 만들어진다. 직업 메시는 직업 색을 칠하지 않고 텍스처 색 그대로 쓴다.
- 믹사모 메시는 +X를 보고 cm 단위: 컴포넌트 Yaw 0, 크기 0.01 (UAL 마네킹은 Yaw 180). 마법사 FBX만 1/100 크기라 `MeshScale = 100`.
- 임포트 때 빠진 텍스처는 `Hero.Meshes[].Textures`가 채운다 (바바리안 색·노멀, 마법사 머리카락 색·몸 노멀).
- 추가 애니 9개(`Anim_BarbarianAttack/TankerAttack/BowAttack/MageCastShoot/MageCastLoop/PushButton/PickUp/CrouchIdle/Victory`)로 임시 칸을 채웠다. 직업별 공격은 `AnimSet.HeroOverrides` (바바리안·탱커·활·마법사·사제(`Anim_ClericAttack`), 성기사 = TankerAttack, 탱커 도발 = `Anim_TankerTaunt`(Support 칸)).
- 애니는 인플레이스로 임포트했다 (목록 넷째 칸 `inplace`: Hips 수평 이동의 처음→끝 직선 이동을 뺌, 높이·회전·흔들림은 유지). 루트 모션이 액터를 움직이지 않으므로 메시가 액터 자리에 남는다.
- 성직자·성기사·탱커 리그는 Hips 바인드 스케일이 100(자식 0.01)이다. 엔진은 리타깃 모드가 Animation이 아닌 본의 스케일을 메시 바인드 기준으로 맞춘다 (`UAnimSequence::RetargetScale`). 이게 없으면 애니가 돌 때 메시가 1/100로 줄어 사라진다.
- 다시 임포트: 에디터 명령줄 `HitoriEditor.exe "<프로젝트>\Hitori.hproject" -ImportFbx=<목록.txt>` (한 줄 `skeletal|FBX 경로|스켈레톤 경로|inplace`, 결과는 `<목록.txt>.log`). 애니는 스켈레톤 경로를 위 공용 스켈레톤으로.

## 전투·진화·무기 리본 파티클 (`jrpg_evo_vfx.lua`, EVO-04)
- 에셋 위치 (`Content/Evo/Effects/`):
  - `FireMagic/PS_FireMagic.particle` — 불속성 마법 공격 (화염 플룸 + 폭발 스파크 스트릭 + 불씨 + 연기 + 순간 점광원)
  - `Parry/PS_Parry.particle` — 타격 쳐내기 (캐릭터 정면 청백 물결 파동 링 + 방사 에너지 파편)
  - `Dodge/PS_Dodge.particle` — 회피 (캐릭터 하얀색 실루엣 잔상 + 회피 리본 + 바람결)
  - `Evolution/PS_Evolution.particle` — 진화 연출 (레벨업 스타일 황금 빛기둥 + 빛고리 + 상승 별빛)
  - `WeaponRibbon/PS_Ribbon_<Class>.particle` — 직업 6종 고유색 검기/화살 리본 (`Barbarian`, `Tank`, `Archer`, `Mage`, `Priest`, `Paladin`)
- Lua 한 줄 연결 (`local VFX = require("jrpg_evo_vfx")`):
  - `VFX.PlayFireMagic(targetActor)` / `VFX.PlayParry(defenderActor)` / `VFX.PlayDodge(actor)` / `VFX.PlayEvolution(actor)`
  - `VFX.PlayWeaponSlash(actor, heroId)` / `VFX.PlayArrowTrail(actor, "jonggon")` / `VFX.StartWeaponTrail(actor, heroId)` + `VFX.StopWeaponTrail(actor)`
  - 진화 8단계(`Particle`) 전에는 자동 숨김되며, 테스트 시 `{ force = true }`로 강제 재생 가능.
- 전용 테스트 씬: `Scenes/Test_B_Particles.scene` (PIE 실행 후 키 `1~0`, `Space`, `R`).
