-- evotest.scene 전용: PlayAction 확인 키 (B 테스트용, 게임에서는 안 씀)
--   1 공격(EvoBox 쪽)  2 피격  3 왼쪽 회피  4 오른쪽 회피  5 점프  6 숙이기
--   7 중앙 복귀  8 쓰러짐  9 일어남
--   도형(ActShape)과 마네킹(ActMannequin)에 같이 건다.
--   진화 5단계(Animation) 미만이면 둘 다 트윈, 이상이면 마네킹만 애니메이션.
--   0 효과음(Hit, 오디오 단계부터 들림)  P 예외 효과음(발소리, 무음 단계에서도 들림 = 보스 3 예외 확인)
--   BGM(Dejavu)은 시작부터 재생된다. 오디오 단계 전에는 안 들린다.
--   V 파티클 (FxNormal: 파티클 단계부터 보임, FxBoss: 보스 8 예외로 항상 보임)
--   전투 카메라 (아군 = ActShape·ActMannequin, 적 = TexProbe·TexBoss, 카메라 = BattleCamera)
--     B 전투 시작/끝  N 다음 샷  M 마네킹 쪽으로 다가감(적 공격 중)  C 판정 성공 확대(1초)
--     F 첫 3D 전투 기록 지우기 (3D 단계에서 B를 다시 누르면 탑뷰에서 내려오는 연출을 또 본다)
--   G 진화 연출 (다음 단계 기능 획득: 슬로모 → 정지 → 문구 → 켜짐 → 가짜 결과창 1초). Tab으로 넘기기
local Action = require("jrpg_action")
local BattleCam = require("jrpg_battle_camera")
local View = require("jrpg_evo_view")
local Evo = require("jrpg_evolution")
local EvoCut = require("jrpg_evo_cutscene")

local InBattle = false
local ShotNames = { "Default", "Choice", "Attack", "Rapid", "Cast", "Summon", "EnemyTurn", "EnemyRoar" }
local ShotIndex = 0
local TestFocus = FVector(2.3, -4, 5)

local function ToggleBattle()
    local cam = GetActorByName("BattleCamera")
    if not cam then
        -- 씬을 에디터에 열어 둔 채로 파일이 바뀌면 메모리의 씬에는 이 액터가 없다 → 씬을 다시 열어야 한다
        print("[BattleCamTest] BattleCamera 액터가 없다. evotest 씬을 다시 열어 주세요 (저장하지 말고)")
        return
    end
    InBattle = not InBattle
    if InBattle then
        local first = BattleCam.Enter({
            Camera = cam,
            Allies = { GetActorByName("ActShape"), GetActorByName("ActMannequin") },
            Enemies = { GetActorByName("TexProbe"), GetActorByName("TexBoss") },
        })
        BattleCam.Intro(1)
        ShotIndex = 0
        SetViewTargetWithBlend(cam, 0.5, "EaseInOut", 2.0)
        local f = BattleCam.GetFrame()
        print(string.format("[BattleCamTest] enter: yaw %.1f, top width %.1f, first 3D %s", f.Yaw, f.Width, tostring(first)))
    else
        BattleCam.Exit()
        View.SetFocus(TestFocus, nil, 16)
        local pawn = GetPlayerPawn()
        if pawn then SetViewTargetWithBlend(pawn, 0.5, "EaseInOut", 2.0) end
        print("[BattleCamTest] exit")
    end
end

local Targets = {}
local Prev = {}
-- IsKeyPressed는 PIE 뷰포트 입력을 못 받는다. 플레이어 입력(IsInputKeyDown)으로 눌린 순간만 잡는다
local function Pressed(key)
    local down = IsInputKeyDown(key)
    local edge = down and not Prev[key]
    Prev[key] = down
    return edge
end
local Keys = {
    { "1", "Attack" }, { "2", "Hit" }, { "3", "Dodge", { Dir = "Left" } }, { "4", "Dodge", { Dir = "Right" } },
    { "5", "Jump" }, { "6", "Crouch" }, { "7", "Recenter" }, { "8", "Death" }, { "9", "Revive" },
}

-- 전투 카메라 테스트 키 (Tick이 pcall로 부른다)
function BattleKeys()
    -- 눌린 순간 판정은 키마다 매 프레임 불러야 하므로 먼저 다 읽는다
    local b, n, m, c = Pressed("B"), Pressed("N"), Pressed("M"), Pressed("C")
    if b then ToggleBattle() end
    if not InBattle then
        if n or m or c then print("[BattleCamTest] 먼저 B로 전투를 시작하세요") end
        return
    end
    if n then
        ShotIndex = ShotIndex % #ShotNames + 1
        BattleCam.Shot(ShotNames[ShotIndex], GetActorByName("ActMannequin"))
        print("[BattleCamTest] shot " .. ShotNames[ShotIndex] .. (Evo.Has("3D") and "" or " (2D 탑뷰라 안 보임, 3D 단계에서 확인)"))
    end
    if m then
        BattleCam.FocusOn(GetActorByName("ActMannequin"))
        print("[BattleCamTest] focus ActMannequin" .. (Evo.Has("3D") and "" or " (2D 탑뷰라 안 보임, 3D 단계에서 확인)"))
    end
    if c then BattleCam.CloseUp(GetActorByName("ActShape"), GetActorByName("TexBoss"), 1.0) print("[BattleCamTest] close-up") end
end

function BeginPlay()
    -- 텍스처·빛 토글 보스 예외 확인: TexBoss는 0단계에서도 텍스처 + 조명 유지
    require("jrpg_evolution").SetAlwaysOn("TexBoss", "Texture", "Light", "Shadow")
    -- 3D 토글 확인: 2D 단계 탑뷰가 테스트 물체들 가운데를 보게 (폭 16m)
    View.SetFocus(TestFocus, nil, 16)
    -- 오디오 토글 확인: BGM 재생 + 발소리는 예외로 통과
    require("jrpg_evo_audio").AllowSound("Content/Sounds/Footstep_StoneL.flac")
    obj:PlayAudio()
    -- 파티클 토글 확인: FxBoss만 예외
    require("jrpg_evolution").SetAlwaysOn("FxBoss", "Particle")
    for _, n in ipairs({ "FxNormal", "FxBoss" }) do
        local fx = GetActorByName(n)
        if fx then
            fx:SetParticleTexture("Engine/SubUV/StarParticle.png")
            fx:SetSubUVSize(4, 4)
            fx:SetParticleFrameRate(24.0)
        end
    end
    for _, name in ipairs({ "ActShape", "ActMannequin" }) do
        local a = GetActorByName(name)
        if a then table.insert(Targets, a) else print("[ActionTest] missing actor " .. name) end
    end
    print("[ActionTest] keys 1 Attack 2 Hit 3/4 Dodge L/R 5 Jump 6 Crouch 7 Recenter 8 Death 9 Revive")
end

function Tick(dt)
    if Pressed("0") then PlaySound2D("Content/Sounds/Hit.wav", 0.8) print("[ActionTest] sound Hit (gate " .. GetAudioGate() .. ")") end
    if Pressed("V") then
        for _, n in ipairs({ "FxNormal", "FxBoss" }) do
            local fx = GetActorByName(n)
            if fx then fx:PlayParticle(2.0) end
        end
        print("[ActionTest] particles FxNormal + FxBoss")
    end
    -- 테스트 키 에러가 Tick 전체를 멈추지 않게 (엔진은 Tick 에러 한 번이면 그 스크립트 Tick을 끈다)
    local ok, err = pcall(BattleKeys)
    if not ok then print("[BattleCamTest] error: " .. tostring(err)) end
    if Pressed("G") and not EvoCut.IsPlaying() then
        local ok, err = pcall(EvoCut.Play, {
            OnResult = function(done)
                print("[EvoTest] (가짜 결과창 1초)")
                StartCoroutine(function() wait(1.0) done() end)
            end,
        })
        if not ok then print("[EvoTest] error: " .. tostring(err)) end
    end
    if Pressed("K") and not EvoCut.IsPlaying() then   -- 마지막으로 얻은 기능의 새 길 카메라만 다시 보기
        local f = Evo.Feature(Evo.GetStage())
        if f then
            local ok, err = pcall(EvoCut.Path.Show, f.Id, function() print("[EvoTest] path done") end)
            if not ok then print("[EvoTest] path error: " .. tostring(err)) end
        else
            print("[EvoTest] 아직 얻은 기능이 없다 (G로 먼저 진화)")
        end
    end
    if Pressed("F") then SetGameValue(BattleCam.FirstKey, 0) print("[BattleCamTest] first 3D battle flag cleared") end
    if Pressed("P") then PlaySound2D("Content/Sounds/Footstep_StoneL.flac", 1.0) print("[ActionTest] sound Footstep (allowed)") end
    for _, k in ipairs(Keys) do
        if Pressed(k[1]) then
            for _, a in ipairs(Targets) do
                local opts = { Target = GetActorByName("EvoBox") }
                if k[3] then for key, v in pairs(k[3]) do opts[key] = v end end
                local d = Action.PlayAction(a, k[2], opts)
                print(string.format("[ActionTest] %s %s -> %s (%s)", a.Name, k[2], tostring(d),
                    Action.UsesAnimation(a) and "anim" or "tween"))
            end
        end
    end
end
