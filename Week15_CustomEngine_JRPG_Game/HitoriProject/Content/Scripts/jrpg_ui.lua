-- 화면 표시 (소유: D): 위젯 생성, 텍스트와 게이지 갱신, 대화창, 토스트
-- 규칙과 수치는 여기서 바꾸지 않는다. 버튼을 눌렀을 때 할 일은 jrpg_main.lua가 연결한다.

local S         = require("jrpg_session")
local Util      = require("jrpg_util")
local PartyData = require("jrpg_data_party")
local Text      = require("jrpg_text")

local M = { W = {} }             -- W: 이름 -> 위젯 (Boot, Title, Dialogue, FieldHUD, Battle, Pause, Notice, ...)

-- 통합 창구(jrpg_present)는 이 모듈을 require하므로, 서로 물리지 않게 처음 쓸 때 불러온다.
local PresentModule, PresentFailed = nil, false
local function Present()
    if PresentModule or PresentFailed then return PresentModule end
    local ok, P = pcall(require, "jrpg_present")
    if ok then
        PresentModule = P
    else
        PresentFailed = true   -- 매 프레임 경로에서 불리므로 실패는 한 번만 알린다
        print("[UI] jrpg_present 로드 실패: " .. tostring(P))
    end
    return PresentModule
end
local W, Actors, Run = M.W, S.Actors, S.Run
local SOUNDS = Util.SOUNDS
local TEX_DIR = "Content/UI/JRPG/Textures/"
local DESIGN_W, DESIGN_H = 1920.0, 1080.0   -- 위젯 DesignSize (화면 비율 좌표 -> 디자인 픽셀)

-- 마우스 판정 영역 (화면 비율). JRPG_Title.widget / JRPG_FieldHUD.widget 좌표와 동기화 유지.
-- 기존 jrpg_main.lua의 idx 1~4(NewGame / Help / Credits / Quit) 매핑 호환 유지.
M.TITLE_CONTINUE_IDX = 5   -- 이어하기는 기존 1~4 번호를 지키려고 5번을 쓴다 (화면 순서는 새 게임 바로 아래)
M.TITLE_SETTINGS_IDX = 6   -- 설정 (화면 순서는 이어하기 아래, 조작 방법 위)

M.TITLE_BTN_RECTS = {
    { idx = 1,                    x0 = 0.11, y0 = 0.380, x1 = 0.44, y1 = 0.442 }, -- BtnNewGame
    { idx = M.TITLE_SETTINGS_IDX, x0 = 0.11, y0 = 0.524, x1 = 0.44, y1 = 0.586 }, -- BtnSettings
    { idx = 2,                    x0 = 0.11, y0 = 0.596, x1 = 0.44, y1 = 0.658 }, -- BtnHowToPlay
    { idx = 3,                    x0 = 0.11, y0 = 0.668, x1 = 0.44, y1 = 0.730 }, -- BtnCredits
    { idx = 4,                    x0 = 0.11, y0 = 0.740, x1 = 0.44, y1 = 0.802 }, -- BtnQuit
}

M.TITLE_CONTINUE_RECT = { x0 = 0.11, y0 = 0.452, x1 = 0.44, y1 = 0.514 } -- BtnContinue

-- 이어하기를 보일지. jrpg_main이 현재 레벨 기준 판정(Field.HasContinueCheckpoint)으로 바꿔 끼운다.
M.ContinueAvailable = function() return GetGameValue("Checkpoint.Valid", 0) > 0 end

-- 키보드 위아래 이동 순서 (화면 위에서 아래로)
function M.GetTitleOrder()
    if M.ContinueAvailable() then return { 1, M.TITLE_CONTINUE_IDX, M.TITLE_SETTINGS_IDX, 2, 3, 4 } end
    return { 1, M.TITLE_SETTINGS_IDX, 2, 3, 4 }
end

-- 마우스가 올라간 타이틀 버튼 번호. 이어하기가 숨겨져 있으면 그 자리는 비어 있다.
function M.HitTestTitle(nx, ny)
    if not nx or not ny then return nil end
    local r = M.TITLE_CONTINUE_RECT
    if M.ContinueAvailable() and nx >= r.x0 and nx <= r.x1 and ny >= r.y0 and ny <= r.y1 then
        return M.TITLE_CONTINUE_IDX
    end
    return Util.HitTestNormRects(M.TITLE_BTN_RECTS, nx, ny)
end

M.FIELD_PARTY_RECTS = {
    { idx = 1, x0 = 0.028, y0 = 0.815, x1 = 0.196, y1 = 0.968 },
    { idx = 2, x0 = 0.203, y0 = 0.815, x1 = 0.371, y1 = 0.968 },
    { idx = 3, x0 = 0.378, y0 = 0.815, x1 = 0.546, y1 = 0.968 },
}

local ActiveScreenWidget = nil
local ActiveScreenZ = 15
local HudHidden = false
local CheckpointStatusText = nil
local HelpAttached = false
local PauseAttached = false
local SettingsAttached = false
local NoticeAttached = false
local ToastTimer = 0.0

local ActiveDialogue = nil
local DialogueIndex = 1
local DialogueOnFinish = nil
local DialogueSkippable = true

-- 전투 오버레이 상태 (Step 1 API)
local EnemyModeIsBoss = true        -- false면 MultiEnemyPanel 사용, 단일 보스바 숨김
local TurnOrderExternal = false     -- true면 RefreshTurnOrder가 턴 순서 바를 소유 (RefreshBattle은 건드리지 않음)
local TickTurnQueue, ResetTurnQueueAnim   -- 턴 순서 카드 이동 연출 (M.RefreshTurnOrder 근처에서 정의)
local ReplayCommandDraw                   -- 명령 메뉴 붓 등장을 다시 튼다 (TickBattleMotion 근처에서 정의)
local CmdMenuKey = nil                    -- 지금 명령 칸이 보여 주는 메뉴 (MAIN / SKILL_MENU / ITEM_MENU)
local LastEnemies = nil             -- RefreshMultiEnemies 마지막 입력 (클릭 대상 생존 확인용)
local JudgeTimer, JudgeDuration = 0.0, 0.0
local DamageTimers = {}             -- 위젯 이름 -> { t, dur }
local LastBattleRef = nil           -- RefreshBattle이 마지막으로 받은 전투 상태 (머리 위 HP 바·커맨드 위치용)
local PlaceDamageNumber             -- 피해 숫자를 머리 위로 옮기는 함수 (UI-12, 아래에서 정의)
local TutorialTimer = 0.0           -- 0 이하 = 수동으로 숨길 때까지 유지
local NoticeTimer = 0.0
local CurrentUITier = nil           -- 마지막으로 적용한 UI 진화 티어 (0/1/2)

-- ============================================================================
-- 위젯 공통
-- ============================================================================
function M.CreateWidgets()
    W.Boot     = CreateWidget("Content/UI/JRPG/JRPG_Boot.widget")
    W.Title    = CreateWidget("Content/UI/JRPG/JRPG_Title.widget")
    W.Dialogue = CreateWidget("Content/UI/JRPG/JRPG_Dialogue.widget")
    W.FieldHUD = CreateWidget("Content/UI/JRPG/JRPG_FieldHUD.widget")
    W.Battle   = CreateWidget("Content/UI/JRPG/JRPG_Battle.widget")
    W.Help     = CreateWidget("Content/UI/JRPG/JRPG_Help.widget")
    W.Credits  = CreateWidget("Content/UI/JRPG/JRPG_Credits.widget")
    W.Result   = CreateWidget("Content/UI/JRPG/JRPG_Result.widget")
    W.GameOver = CreateWidget("Content/UI/JRPG/JRPG_GameOver.widget")
    W.Pause        = CreateWidget("Content/UI/JRPG/JRPG_Pause.widget")
    W.Settings      = CreateWidget("Content/UI/JRPG/JRPG_Settings.widget")
    W.Notice        = CreateWidget("Content/UI/JRPG/JRPG_Notice.widget")
    W.Transition2D  = CreateWidget("Content/UI/JRPG/JRPG_Transition2D.widget")
    W.Battle2DStage = CreateWidget("Content/UI/JRPG/JRPG_Battle2DStage.widget")
    M.ApplyUIEvolution(GetGameValue("Evo.Stage", 0), true)
    M.ApplySavedSettings()
    -- 진화 단계가 바뀌면 UI 티어·안내 배너·효과음이 자동으로 따라가게 연결
    local P = Present()
    if P then P.AttachEvolution() end
end

function M.DestroyWidgets()
    -- 엔진 require는 package 라이브러리를 열지 않으므로 이미 불러 둔 모듈만 쓴다
    if PresentModule then PresentModule.DetachEvolution() end
    for _, w in pairs(W) do
        if w and w:IsValid() then
            w:Destroy()
        end
    end
    for k in pairs(W) do W[k] = nil end
    ActiveScreenWidget = nil
    HudHidden = false
    CheckpointStatusText = nil
    HelpAttached = false
    PauseAttached = false
    SettingsAttached = false
    NoticeAttached = false
    SpiralPlaying = false
    DiamondActive = false
    DiamondPressAnim = nil
    if M.ResetMageSequence then M.ResetMageSequence() end
    EnemyModeIsBoss = true
    TurnOrderExternal = false
    LastEnemies = nil
    JudgeTimer, JudgeDuration = 0.0, 0.0
    DamageTimers = {}
    TutorialTimer = 0.0
    NoticeTimer = 0.0
    CurrentUITier = nil
end

function M.BindButton(root, btnName, fn)
    if not root or not root:IsValid() then return end
    local btn = root:Find(btnName)
    if btn then btn:BindClick(fn) end
end

-- 폰트 아틀라스에 없는 글자는 화면에 그려지지 않는다. Galmuri11(Tier 0·1)과 Pretendard(Tier 2) 양쪽에
-- 없는 글자를 비슷한 글자로 바꾸거나 지운다. 모든 화면 텍스트가 SetChildText를 거치므로 여기 한 곳에서 처리한다.
local GLYPH_FIX = {
    ["·"] = "-", ["—"] = "-", ["▶"] = ">", ["★"] = "*", ["■"] = "-",
    ["↑"] = "+", ["→"] = "->", ["×"] = "x",
}
local function SanitizeGlyphs(s)
    if type(s) ~= "string" then s = tostring(s or "") end
    for from, to in pairs(GLYPH_FIX) do s = s:gsub(from, to) end
    s = s:gsub("[\240-\244][\128-\191][\128-\191][\128-\191]", "")  -- U+10000 이상 (이모지)
    s = s:gsub("\239\184\143", "")                                -- U+FE0F (이모지 변형 선택자)
    s = s:gsub("\226[\152-\158][\128-\191]", "")                  -- U+2600~27BF (기호·딩뱃 ✨⚡⚠ 등)
    return s
end
M.SanitizeGlyphs = SanitizeGlyphs

local function SetChildText(root, name, txt)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w:SetText(SanitizeGlyphs(txt)) end
end

local function SetChildVisible(root, name, visible)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w.Visible = visible end
end

local TIMING_TRACK_W = (780.0 - 36.0) * (0.94 - 0.06) -- TimingPanel(780, Padding 18*2) * Anchors(0.06..0.94)
-- 타이밍 판정 고리(회피·쳐내기·공격)의 상태와 상수. 이 파일은 지역 변수 200개 한도에 닿아 있어 표 하나에 모은다
local TimingBurst = {
    needleX = 0.0,                  -- 가로 타이밍 바 바늘의 X 렌더 오프셋 (공격 판정 효과 위치)
    t = nil,                        -- 재생 시간 (nil = 꺼짐)
    dx = 0.0, dy = 0.0, k = 1.0,    -- 재생 위치(위젯 앵커 0.5 / 0.48 기준 디자인 px)와 크기 배율
    PERFECT = { 1.00, 0.88, 0.32 }, -- 공격 판정 색: 판정 문구 색과 같다 (JUDGE_STYLES)
    GOOD    = { 0.45, 0.80, 1.00 },
    ringPx    = 218.3712,               -- DefenseBurstRing1 크기
    diamondDy = (0.44 - 0.5) * 300.0,   -- DiamondRingImg 중심: 패널(300px) 중심에서 위로
    -- 가로 바 바늘 중심: TimingPanel(앵커 0.76, 186px, 위아래 Padding 12) 안 0.54 높이 - 효과 앵커(0.48)
    needleDy  = (0.76 - 0.48) * DESIGN_H - 93.0 + 12.0 + 0.54 * (186.0 - 24.0),
    needleK   = 0.42,
}
local function SetChildSlider(root, name, val)
    if not root or not root:IsValid() then return end
    local v = math.max(0.0, math.min(1.0, val))
    local w = root:Find(name)
    if w then w:SetValue(v) end
    if name == "TimingSlider" then
        local needle = root:Find("TimingNeedle")
        TimingBurst.needleX = (v - 0.5) * TIMING_TRACK_W
        if needle then needle:SetRenderOffset(TimingBurst.needleX, 0.0) end
    end
end

local function SetChildPercent(root, name, val)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w:SetPercent(math.max(0.0, math.min(1.0, val))) end
end

local function SetChildColor(root, name, r, g, b, a)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w:SetColor(r, g, b, a or 1.0) end
end

local function SetChildBackground(root, name, r, g, b, a)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w:SetBackgroundColor(r, g, b, a or 1.0) end
end

local function SetChildTexture(root, name, path)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w:SetTexture(path or "") end
end

local function SetChildFont(root, name, path)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w:SetFont(path) end
end

-- 표시 전용 위젯(Visibility 3 = 클릭 통과)은 Visible 대신 Opacity로 켜고 끈다.
-- Lua의 Visible = true는 Visibility 0(클릭 가능)이 되어 아래 버튼 클릭을 가로채기 때문.
local function SetChildShown(root, name, shown)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w.Opacity = shown and 1.0 or 0.0 end
end

local function SetChildOpacity(root, name, alpha)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w then w.Opacity = math.max(0.0, math.min(1.0, alpha or 0.0)) end
end

local function SetChildRenderOffset(root, name, dx, dy)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w and w.SetRenderOffset then w:SetRenderOffset(dx or 0.0, dy or 0.0) end
end

local function SetChildRenderScale(root, name, sx, sy)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w and w.SetRenderScale then w:SetRenderScale(sx or 1.0, sy or sx or 1.0) end
end

local function ResetChildTransform(root, name)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w and w.ResetRenderTransform then w:ResetRenderTransform() end
end

-- 전투 명령 줄: "[키]  설명" 문자열의 키는 키캡 상자에, 설명은 글자 칸에 쓴다 (참고: 붓 메뉴의 키캡)
-- 명령 줄 배치 (이 파일은 지역 변수 200개 한도에 닿아 있어 표 하나에 모은다)
local CmdLayout = {
    capX = 10.0, capH = 38.0, capGap = 10.0,   -- 키캡 상자
    -- 위젯 글자 크기. 긴 설명은 줄 너비에 맞게 줄인다 (가장 작게 minFont)
    font = { Attack = 18.0, Skill = 18.0, Skill2 = 17.5, Item = 17.5, Switch = 17.5 },
    minFont = 12.0,
    rowW = 0.88 * (0.59 - 0.315) * DESIGN_W,   -- 줄 너비: 패널(위젯 앵커 0.315~0.59)의 0.88
    tailPad = 40.0,                            -- 붓 띠 오른쪽 끝은 거칠어서 글자를 두지 않는다
    order = { "Attack", "Skill", "Skill2", "Item", "Switch" },
}

-- 글자 폭 어림 (Galmuri11: 한글·기호는 1칸, ASCII는 약 0.58칸)
function CmdLayout.TextWidth(text, size)
    local w = 0.0
    for i = 1, #text do
        local b = string.byte(text, i)
        if b < 0x80 then w = w + 0.58 elseif b >= 0xC0 then w = w + 1.0 end
    end
    return w * size
end

function CmdLayout.FitLabel(lbl, sfx, text, left)
    if not (lbl and lbl.SetFontSize) then return end
    local base = CmdLayout.font[sfx] or 17.5
    local avail = CmdLayout.rowW - left - CmdLayout.tailPad
    local need = CmdLayout.TextWidth(text, base)
    local size = (need > avail) and math.max(CmdLayout.minFont, base * avail / need) or base
    pcall(function() lbl:SetFontSize(size) end)
end

-- 보이는 명령 줄을 위에서부터 고르게 놓는다. 5줄이면 간격을 좁혀 기울인 띠끼리 겹치지 않게 한다
function CmdLayout.ArrangeRows()
    if not (W.Battle and W.Battle:IsValid()) then return end
    local shown = {}
    for _, sfx in ipairs(CmdLayout.order) do
        local b = W.Battle:Find("Btn" .. sfx)
        if b and b.Visible then table.insert(shown, b) end
    end
    local many = #shown >= 5
    local y0, dy, dx = many and 0.20 or 0.24, many and 0.18 or 0.20, many and 0.03 or 0.035
    for i, b in ipairs(shown) do
        local x = dx * (i - 1)
        local y = y0 + dy * (i - 1)
        if b.SetAnchors then b:SetAnchors(x, y, x + 0.88, y) end
    end
end
local CmdCapShown = {}   -- 줄 이름 -> 키캡이 있는지 (붓 등장 연출이 투명도를 정할 때 본다)
local function SetCommandLabel(sfx, text)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local key, rest = tostring(text):match("^%[(.-)%]%s*(.*)$")
    local lbl = W.Battle:Find("Lbl" .. sfx)
    local cap = W.Battle:Find("KeyCap_" .. sfx)
    local capTxt = W.Battle:Find("KeyCapTxt_" .. sfx)
    if not (key and cap and capTxt) then
        CmdCapShown[sfx] = false
        SetChildOpacity(W.Battle, "KeyCap_" .. sfx, 0.0)
        SetChildOpacity(W.Battle, "KeyCapTxt_" .. sfx, 0.0)
        if lbl then lbl:SetOffsets(58, 0, 16, 0) end
        CmdLayout.FitLabel(lbl, sfx, tostring(text), 58)
        SetChildText(W.Battle, "Lbl" .. sfx, text)
        return
    end
    key = key:gsub("%s+", "")
    local capX, capH = CmdLayout.capX, CmdLayout.capH
    local capW = math.max(capH, 16.0 + 11.0 * #key)
    cap:SetOffsets(capX, -capH * 0.5, capW, capH)
    capTxt:SetOffsets(capX, -capH * 0.5, capW, capH)
    capTxt:SetText(SanitizeGlyphs(key))
    if not CmdCapShown[sfx] then
        CmdCapShown[sfx] = true
        cap.Opacity, capTxt.Opacity = 1.0, 1.0
    end
    local left = capX + capW + CmdLayout.capGap
    if lbl then lbl:SetOffsets(left, 0, 16, 0) end
    CmdLayout.FitLabel(lbl, sfx, rest, left)
    SetChildText(W.Battle, "Lbl" .. sfx, rest)
end

local function SetChildTrailPercent(root, name, val)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w and w.SetTrailPercent then w:SetTrailPercent(math.max(0.0, math.min(1.0, val or 0.0))) end
end

local function SetChildTrailColor(root, name, r, g, b, a)
    if not root or not root:IsValid() then return end
    local w = root:Find(name)
    if w and w.SetTrailColor then w:SetTrailColor(r, g, b, a or 0.85) end
end

M.SetChildText         = SetChildText
M.SetChildVisible      = SetChildVisible
M.SetChildSlider       = SetChildSlider
M.SetChildRenderOffset = SetChildRenderOffset
M.SetChildRenderScale  = SetChildRenderScale
M.ResetChildTransform  = ResetChildTransform
M.SetChildTrailPercent = SetChildTrailPercent
M.SetChildTrailColor   = SetChildTrailColor
M.SetChildPercent = SetChildPercent
M.SetChildColor   = SetChildColor
M.SetChildTexture = SetChildTexture
M.SetChildFont    = SetChildFont
M.SetChildShown   = SetChildShown
M.SetChildOpacity = SetChildOpacity

function M.ShowOnlyScreen(widget, zOrder)
    if ActiveScreenWidget and ActiveScreenWidget:IsValid() and ActiveScreenWidget ~= widget then
        ActiveScreenWidget:RemoveFromViewport()
    end
    ActiveScreenWidget = widget
    ActiveScreenZ = zOrder or 15
    if widget and widget:IsValid() then
        widget:AddToViewport(ActiveScreenZ)
        widget.Visible = not HudHidden
    end
end

-- 지금 떠 있는 화면 위젯과 ZOrder (스토리 장면이 끝난 뒤 되돌릴 때 쓴다)
function M.GetActiveScreen()
    return ActiveScreenWidget, ActiveScreenZ
end

-- 진화 연출 등 시네마틱 재생 중 활성 HUD(FieldHUD/Battle 등)를 숨기거나 복원한다.
-- JRPG_Notice(진화 배너)는 별도 ZOrder(40) 오버레이이므로 숨김 대상에서 제외한다.
function M.SetHudHidden(hidden)
    HudHidden = (hidden == true)
    if ActiveScreenWidget and ActiveScreenWidget:IsValid() then
        ActiveScreenWidget.Visible = not HudHidden
    end
    if HudHidden then
        SetChildVisible(W.FieldHUD, "ToastPanel", false)
    end
    return HudHidden
end

function M.IsHudHidden()
    return HudHidden
end

-- 필드 HUD 티어별 색 (진화 게이지 칸). 패널·띠·칩 색은 NON_BATTLE_SKINS에 있다
M.FieldHudStyle = {
    [0] = { pipOn = { 0.86, 0.86, 0.89, 1.0 }, pipOff = { 0.24, 0.24, 0.26, 1.0 } },
    [1] = { pipOn = { 0.40, 0.85, 1.00, 1.0 }, pipOff = { 0.12, 0.20, 0.30, 1.0 } },
    [2] = { pipOn = { 0.95, 0.78, 0.42, 1.0 }, pipOff = { 0.20, 0.22, 0.27, 1.0 } },
}
M.ToastFit = { font = 22.0, pad = 64.0, minW = 420.0, maxW = 1700.0, pixelScale = 1.12, height = 58.0 }

function M.ShowToast(msg, duration)
    ToastTimer = duration or 3.4
    SetChildText(W.FieldHUD, "ToastText", msg)
    local panel = W.FieldHUD and W.FieldHUD:IsValid() and W.FieldHUD:Find("ToastPanel")
    if panel and panel.SetOffsets then
        local f = M.ToastFit
        local scale = ((CurrentUITier or 1) < 2) and f.pixelScale or 1.0
        local width = CmdLayout.TextWidth(tostring(msg or ""), f.font) * scale + f.pad
        width = math.max(f.minW, math.min(f.maxW, width))
        panel:SetOffsets(0, 0, width, f.height)
    end
    SetChildVisible(W.FieldHUD, "ToastPanel", true)
end

function M.TickToast(dt)
    if ToastTimer > 0 then
        ToastTimer = ToastTimer - dt
        if ToastTimer <= 0 then
            SetChildVisible(W.FieldHUD, "ToastPanel", false)
        end
    end
end

function M.ToggleHelp(forceState)
    local nextOpen = (forceState ~= nil) and forceState or (not S.HelpOpen)
    S.HelpOpen = nextOpen
    if W.Help and W.Help:IsValid() then
        if S.HelpOpen and not HelpAttached then
            W.Help:AddToViewport(50)
            W.Help.Visible = true
            HelpAttached = true
        elseif not S.HelpOpen and HelpAttached then
            W.Help:RemoveFromViewport()
            HelpAttached = false
        end
    end
    S.InputLock = 0.18
    Util.SafePlaySound(SOUNDS.step, 0.35, S.HelpOpen and 1.25 or 0.9)
end

function M.TogglePause(forceState)
    local nextOpen = (forceState ~= nil) and forceState or (not PauseAttached)
    if W.Pause and W.Pause:IsValid() then
        if nextOpen and not PauseAttached then
            W.Pause:AddToViewport(45)
            W.Pause.Visible = true
            PauseAttached = true
        elseif not nextOpen and PauseAttached then
            W.Pause:RemoveFromViewport()
            PauseAttached = false
        end
    end
    return PauseAttached
end

function M.IsPauseOpen()
    return PauseAttached
end

-- 일시정지 메뉴 커서 (1 계속하기 / 2 설정 / 3 타이틀로 / 4 게임 종료)
M.PAUSE_OPTION_COUNT = 4
function M.RefreshPauseMenu(cursor)
    local labels = {
        { "LblResume",        "계속하기  [ESC]" },
        { "LblPauseSettings", "설정" },
        { "LblPauseTitle",    "타이틀로 돌아가기" },
        { "LblPauseQuit",     "게임 종료" },
    }
    for i, item in ipairs(labels) do
        local prefix = (i == cursor) and "▶  " or ""
        SetChildText(W.Pause, item[1], prefix .. item[2])
    end
end

-- ============================================================================
-- 설정 메뉴 (UI-13): 마우스 감도, 전체·배경음악·효과음 음량. 값은 이번 실행 동안 GameValue에 둔다 (디스크 저장 없음)
-- ============================================================================
local function AudioUnlocked()
    -- 진화 모듈은 처음 쓸 때 불러온다 (서로 require가 물리지 않게)
    local ok, Evo = pcall(require, "jrpg_evolution")
    if ok and Evo and Evo.Has then return Evo.Has("Audio") end
    return GetGameValue("Evo.Stage", 0) >= 3
end

-- 엔진 바인딩이 없는 빌드에서도 메뉴는 열리게 한다 (UI-13 C++ 미반영 에디터)
local function ApplyLook(v)
    if type(SetCameraLookSensitivity) == "function" then pcall(SetCameraLookSensitivity, v) end
end
local function ApplyVolume(channel, v)
    if type(SetUserVolume) == "function" then pcall(SetUserVolume, channel, v) end
end
local function FmtPercent(v) return string.format("%d", math.floor(v * 100 + 0.5)) end

M.SETTINGS = {
    { key = "Settings.LookSensitivity", label = "마우스 감도", min = 0.25, max = 2.5, step = 0.05, default = 1.0,
      fmt = function(v) return string.format("x%.2f", v) end,
      apply = ApplyLook },
    { key = "Settings.Volume.Master", label = "전체 음량", min = 0, max = 1, step = 0.05, default = 1.0, audio = true,
      fmt = FmtPercent, apply = function(v) ApplyVolume("Master", v) end },
    { key = "Settings.Volume.Music", label = "배경음악", min = 0, max = 1, step = 0.05, default = 1.0, audio = true,
      fmt = FmtPercent, apply = function(v) ApplyVolume("Music", v) end },
    { key = "Settings.Volume.Effects", label = "효과음", min = 0, max = 1, step = 0.05, default = 1.0, audio = true,
      fmt = FmtPercent, apply = function(v) ApplyVolume("Effects", v) end },
}
M.SETTINGS_BACK_ROW = #M.SETTINGS + 1      -- 마지막 줄 = 돌아가기 버튼
M.SETTINGS_ROW_COUNT = M.SETTINGS_BACK_ROW

local SettingsCursor = 1
local SettingsShown = {}                   -- 행 -> 위젯에 마지막으로 넣은 값 (마우스 드래그 감지용)

function M.GetSettingValue(row)
    local s = M.SETTINGS[row]
    if not s then return nil end
    local v = GetGameValue(s.key, s.default)
    return math.max(s.min, math.min(s.max, v))
end

-- 값을 저장하고 바로 엔진에 적용한다. 범위를 자르고 step에 맞춘다.
function M.SetSettingValue(row, v)
    local s = M.SETTINGS[row]
    if not s then return end
    if s.step and s.step > 0 then v = s.min + math.floor((v - s.min) / s.step + 0.5) * s.step end
    v = math.max(s.min, math.min(s.max, v))
    SetGameValue(s.key, v)
    s.apply(v)
end

-- 씬 시작 때 저장된 값(없으면 기본값)을 엔진에 넣는다
function M.ApplySavedSettings()
    for row, s in ipairs(M.SETTINGS) do
        s.apply(M.GetSettingValue(row))
    end
end

function M.IsSettingsOpen()
    return SettingsAttached
end

function M.RefreshSettingsMenu(cursor)
    if cursor then SettingsCursor = cursor end
    local root = W.Settings
    if not root or not root:IsValid() then return end
    local audioOk = AudioUnlocked()
    for row, s in ipairs(M.SETTINGS) do
        local v = M.GetSettingValue(row)
        local locked = s.audio and not audioOk
        local prefix = (row == SettingsCursor) and "▶  " or ""
        SetChildText(root, "LblSetting" .. row, prefix .. s.label)
        SetChildText(root, "ValSetting" .. row, locked and "-" or s.fmt(v))
        local slider = root:Find("SliderSetting" .. row)
        if slider then
            slider:SetValue(v)
            slider.Opacity = locked and 0.35 or 1.0
        end
        SettingsShown[row] = v
        SetChildOpacity(root, "LblSetting" .. row, locked and 0.45 or 1.0)
    end
    SetChildShown(root, "SettingsAudioNote", not audioOk)
    local backPrefix = (SettingsCursor == M.SETTINGS_BACK_ROW) and "▶  " or ""
    SetChildText(root, "LblSettingsBack", backPrefix .. "돌아가기  [ESC]")
end

function M.ToggleSettings(forceState)
    local nextOpen = (forceState ~= nil) and forceState or (not SettingsAttached)
    if W.Settings and W.Settings:IsValid() then
        if nextOpen and not SettingsAttached then
            W.Settings:AddToViewport(48)      -- 일시정지(45) 위, 도움말(50) 아래
            W.Settings.Visible = true
            SettingsAttached = true
            M.RefreshSettingsMenu(1)
        elseif not nextOpen and SettingsAttached then
            W.Settings:RemoveFromViewport()
            SettingsAttached = false
        end
    end
    return SettingsAttached
end

-- 키보드: dir = -1(A/왼쪽) 또는 +1(D/오른쪽). 잠긴 음량 줄은 무시한다.
function M.AdjustSetting(row, dir)
    local s = M.SETTINGS[row]
    if not s then return false end
    if s.audio and not AudioUnlocked() then return false end
    M.SetSettingValue(row, M.GetSettingValue(row) + dir * (s.step or 0.05))
    M.RefreshSettingsMenu()
    return true
end

-- 매 프레임 (설정이 열려 있을 때): 마우스로 끈 슬라이더 값을 반영한다. 잠긴 줄은 원래 값으로 되돌린다.
function M.TickSettings()
    local root = W.Settings
    if not SettingsAttached or not root or not root:IsValid() then return end
    local audioOk = AudioUnlocked()
    local changed = false
    for row, s in ipairs(M.SETTINGS) do
        local slider = root:Find("SliderSetting" .. row)
        if slider then
            local v = slider:GetValue()
            if math.abs(v - (SettingsShown[row] or v)) > 1e-4 then
                if s.audio and not audioOk then
                    slider:SetValue(SettingsShown[row])
                else
                    M.SetSettingValue(row, v)
                    SettingsCursor = row
                    changed = true
                end
            end
        end
    end
    if changed then M.RefreshSettingsMenu() end
end

function M.EnsureNoticeAttached()
    if W.Notice and W.Notice:IsValid() and not NoticeAttached then
        W.Notice:AddToViewport(40)
        W.Notice.Visible = true
        NoticeAttached = true
    end
end

-- ============================================================================
-- 2D 전투 진입 달팽이(나선) 검은 사각형 덮기 연출 (진화 2단계 3D 해금 전 전용)
-- ============================================================================
local SPIRAL_TILE_COUNT = 60
local SpiralPlaying = false

function M.Is2DSpiralPlaying()
    return SpiralPlaying
end

function M.Play2DSpiralTransition(onCovered, opts)
    opts = opts or {}
    local w = W.Transition2D
    if not (w and w:IsValid()) then
        if onCovered then onCovered() end
        return false
    end
    if SpiralPlaying then return false end
    SpiralPlaying = true

    local coverSec   = opts.coverSec   or 0.62
    local holdSec    = opts.holdSec    or 0.08
    local fadeOutSec = opts.fadeOutSec or 0.26

    -- 모든 타일 숨기고 최상단 오버레이로 부착
    for i = 1, SPIRAL_TILE_COUNT do
        SetChildVisible(w, "Tile_" .. i, false)
    end
    w.Opacity = 1.0
    w:AddToViewport(55)
    w.Visible = true

    StartCoroutine(function()
        -- 1. 바깥쪽 좌상단 -> 시계방향 안쪽 중앙으로 달팽이 나선 덮기
        local elapsed = 0.0
        local shown = 0
        while elapsed < coverSec do
            if not (w and w:IsValid()) then SpiralPlaying = false; return end
            local dt = GetDeltaTime()
            if type(dt) ~= "number" or dt <= 0 then dt = 0.016 end
            elapsed = elapsed + math.min(dt, 0.05)
            local target = math.min(SPIRAL_TILE_COUNT, math.floor((elapsed / coverSec) * SPIRAL_TILE_COUNT + 0.5))
            while shown < target do
                shown = shown + 1
                SetChildVisible(w, "Tile_" .. shown, true)
            end
            wait_frame()
        end
        while shown < SPIRAL_TILE_COUNT do
            shown = shown + 1
            SetChildVisible(w, "Tile_" .. shown, true)
        end

        -- 2. 화면이 완전히 검게 덮인 순간 전투 시작
        if onCovered then pcall(onCovered) end

        -- 3. 짧은 암전 유지 후 부드럽게 걷어냄
        local hold = 0.0
        while hold < holdSec do
            if not (w and w:IsValid()) then SpiralPlaying = false; return end
            hold = hold + math.min(GetDeltaTime(), 0.05)
            wait_frame()
        end

        local fade = 0.0
        while fade < fadeOutSec do
            if not (w and w:IsValid()) then SpiralPlaying = false; return end
            fade = fade + math.min(GetDeltaTime(), 0.05)
            w.Opacity = math.max(0.0, 1.0 - fade / math.max(0.01, fadeOutSec))
            wait_frame()
        end

        if w and w:IsValid() then
            w.Opacity = 1.0
            for i = 1, SPIRAL_TILE_COUNT do
                SetChildVisible(w, "Tile_" .. i, false)
            end
            w:RemoveFromViewport()
        end
        SpiralPlaying = false
    end)
    return true
end

-- ============================================================================
-- 타이틀, 결과, 크레딧
-- ============================================================================
function M.RefreshTitleMenu(cursor)
    local labels = {
        { 1,                    "LblNewGame",   "새 게임 시작  (New Game)" },
        { M.TITLE_SETTINGS_IDX, "LblSettings",  "설정  (Settings)" },
        { 2,                    "LblHowToPlay", "조작 방법  (How to Play · F1)" },
        { 3,                    "LblCredits",   "제작진  (Credits)" },
        { 4,                    "LblQuit",      "게임 종료  (Quit)" },
    }
    for _, item in ipairs(labels) do
        local prefix = (item[1] == cursor) and "▶  " or "   "
        SetChildText(W.Title, item[2], prefix .. item[3])
    end

    local hasCheckpoint = M.ContinueAvailable()
    SetChildVisible(W.Title, "BtnContinue", hasCheckpoint)
    if hasCheckpoint then
        local prefix = (cursor == M.TITLE_CONTINUE_IDX) and "▶  " or "   "
        SetChildText(W.Title, "LblContinue", prefix .. "이어하기  (Continue)")
        -- 체크포인트에 저장된 진화 단계 (jrpg_checkpoint가 "Checkpoint." 아래에 둔다)
        local evoStage = math.floor(GetGameValue("Checkpoint.Evo.Stage", GetGameValue("Evo.Stage", 0)))
        SetChildText(W.Title, "TitleBestScore", string.format("저장된 체크포인트: 진화 단계 %d / 9", evoStage))
    else
        local best = math.floor(GetGameValue("JRPG_BestScore", 0))
        if best > 0 then
            SetChildText(W.Title, "TitleBestScore", string.format("최고 기록:  %d pts", best))
        else
            SetChildText(W.Title, "TitleBestScore", "현재 체크포인트: 없음")
        end
    end
end

function M.RefreshCreditsPage(pageIndex, returnState)
    local page = Text.STAFF_ROLL_PAGES[pageIndex]
    if not page then return end
    SetChildText(W.Credits, "CreditsHeader", page.header)
    SetChildText(W.Credits, "CreditsPage", string.format("%d / %d", pageIndex, #Text.STAFF_ROLL_PAGES))
    for i = 1, 7 do
        SetChildText(W.Credits, "CreditLine" .. i, page.lines[i] or "")
    end
    local isLast = (pageIndex >= #Text.STAFF_ROLL_PAGES)
    local btnTxt = isLast
        and ((returnState == "RESULT_RANK") and "최종 결과 & 랭크 보기  [Space / Enter / 클릭]" or "타이틀로 돌아가기  [Space / Enter / 클릭]")
        or  "다음 페이지  [Space / Enter / 클릭]  |  [Tab] 건너뛰기"
    SetChildText(W.Credits, "LblCreditsNext", btnTxt)
end

function M.RefreshResult(s)
    local parryCount = Run.parryCount or 0
    local dodgeCount = Run.dodgeCount or 0
    local dmgTaken = Run.totalDamageTaken or 0
    local perfectHits = Run.perfectHits or 0
    local rankScore = (s and s.total) or math.max(0, parryCount * 3 + dodgeCount - math.floor(dmgTaken / 10))

    SetChildText(W.Result, "StatTime",
        string.format("클리어 시간:  %s", Util.FormatTime(Run.elapsedTime or 0)))
    SetChildText(W.Result, "StatParry",
        string.format("쳐내기 성공:  %d회", parryCount))
    SetChildText(W.Result, "StatDodge",
        string.format("회피 성공:  %d회", dodgeCount))
    SetChildText(W.Result, "StatDamage",
        string.format("받은 피해:  %d DMG", dmgTaken))
    SetChildText(W.Result, "StatPerfect",
        string.format("공격 PERFECT:  %d회", perfectHits))
    SetChildText(W.Result, "TotalScore",
        string.format("RANK SCORE :  %d pts", rankScore))
    SetChildText(W.Result, "RankLetter", (s and s.rank) or "B")
    SetChildText(W.Result, "RankTitle", (s and s.rankTitle) or "크래프톤 정글 7팀")
end

-- ============================================================================
-- 대화창
-- ============================================================================
local function ShowCurrentDialogueBeat()
    local beat = ActiveDialogue and ActiveDialogue[DialogueIndex]
    if not beat then
        if DialogueOnFinish then DialogueOnFinish() end
        return
    end
    SetChildText(W.Dialogue, "SceneBanner", beat.banner or "DIALOGUE")
    SetChildText(W.Dialogue, "SpeakerName", beat.speaker or "7팀")
    SetChildText(W.Dialogue, "DialogueLine1", beat.line1 or "")
    SetChildText(W.Dialogue, "DialogueLine2", beat.line2 or "")
    -- 프롤로그 만화 컷: 대화창 뒤에 화면 가득 그림을 깐다 (그림이 없는 대사는 숨김)
    if beat.image then SetChildTexture(W.Dialogue, "IntroComic", beat.image) end
    SetChildVisible(W.Dialogue, "IntroComic", beat.image ~= nil)
    local more = DialogueIndex < #ActiveDialogue
    SetChildText(W.Dialogue, "NextPrompt",
        more and string.format("(%d/%d) [Space / Enter / 클릭] 다음 ▶", DialogueIndex, #ActiveDialogue)
             or  string.format("(%d/%d) [Space / Enter / 클릭] 완료 ▶", DialogueIndex, #ActiveDialogue))
    if beat.camPos and beat.camTarget and Actors.CutsceneCamera then
        Util.AimCamera(Actors.CutsceneCamera, beat.camPos, beat.camTarget)
        SetViewTargetWithBlend(Actors.CutsceneCamera, 0.55, "EaseInOut", 2.0)
    end
end

function M.StartDialogue(lines, skippable, onFinish)
    ActiveDialogue = lines
    DialogueIndex = 1
    DialogueSkippable = skippable
    DialogueOnFinish = onFinish
    S.InputLock = 0.22
    M.ShowOnlyScreen(W.Dialogue, 20)
    SetChildVisible(W.Dialogue, "BtnSkip", skippable)
    ShowCurrentDialogueBeat()
end

function M.AdvanceDialogue()
    if not ActiveDialogue then return end
    Util.SafePlaySound(SOUNDS.step, 0.35, 1.35)
    DialogueIndex = DialogueIndex + 1
    if DialogueIndex > #ActiveDialogue then
        local cb = DialogueOnFinish
        ActiveDialogue = nil
        DialogueOnFinish = nil
        if cb then cb() end
    else
        ShowCurrentDialogueBeat()
        S.InputLock = 0.18
    end
end

function M.SkipDialogue()
    if not DialogueSkippable or not ActiveDialogue then return end
    local cb = DialogueOnFinish
    ActiveDialogue = nil
    DialogueOnFinish = nil
    Util.SafePlaySound(SOUNDS.chime, 0.45, 1.2)
    if cb then cb() end
end

function M.IsDialogueSkippable()
    return DialogueSkippable
end

-- ============================================================================
-- 필드 HUD
-- ============================================================================
-- 매 프레임 불리는 갱신 함수에 오버레이 타이머를 실어 보낸다 (같은 프레임 중복은 Present.Tick이 무시)
local function AutoTick()
    local P = Present()
    if P then P.Tick() end
end

local function ResolveCheckpointText(evoStage)
    if CheckpointStatusText and CheckpointStatusText ~= "" then
        return CheckpointStatusText
    end
    if Run.checkpointName and Run.checkpointName ~= "" and Run.saveActivated then
        return "체크포인트: " .. Run.checkpointName
    end
    if GetGameValue("Checkpoint.Valid", 0) > 0 then
        return string.format("체크포인트: 진화 %d단계 저장됨", evoStage or 0)
    end
    return "체크포인트: 전투 직전 자동 저장"
end

-- textOrOpts: 문자열 | { saved = bool, name = string, stage = number } | nil(기본 자동 표시 복귀)
function M.SetCheckpointStatus(textOrOpts)
    if textOrOpts == nil then
        CheckpointStatusText = nil
    elseif type(textOrOpts) == "string" then
        CheckpointStatusText = textOrOpts
    elseif type(textOrOpts) == "table" then
        if textOrOpts.text and textOrOpts.text ~= "" then
            CheckpointStatusText = textOrOpts.text
        elseif textOrOpts.name and textOrOpts.name ~= "" then
            CheckpointStatusText = textOrOpts.saved
                and ("체크포인트: " .. textOrOpts.name .. " 저장 완료")
                or  ("체크포인트: " .. textOrOpts.name)
        elseif textOrOpts.saved then
            local st = math.floor(textOrOpts.stage or GetGameValue("Evo.Stage", 0))
            CheckpointStatusText = string.format("체크포인트: 진화 %d단계 자동 저장", st)
        else
            CheckpointStatusText = "체크포인트: 전투 직전 자동 저장"
        end
    end
    local evoStage = math.floor(GetGameValue("Evo.Stage", 0))
    SetChildText(W.FieldHUD, "CheckpointText", ResolveCheckpointText(evoStage))
end

local FIELD_PROMPT_DEFAULTS = {
    interact = "[E] 상호작용",
    warp     = "[E] 다음 스테이지로 이동",
    vending  = "[E] 정글 음료 자판기 (파티 전원 회복)",
    npc      = "[E] 대화하기",
    chest    = "[E] 보물 상자 열기",
    save     = "[E] 체크포인트 기록",
}

-- kind: "interact" | "warp" | "vending" | "npc" | "chest" | "save"
-- labelOrOpts: 문자열 | { label = string, key = "E", detail = string } | nil
function M.ShowFieldPrompt(kind, labelOrOpts)
    local k = string.lower(tostring(kind or "interact"))
    local text
    if type(labelOrOpts) == "string" and labelOrOpts ~= "" then
        text = labelOrOpts
    elseif type(labelOrOpts) == "table" then
        local key = labelOrOpts.key or "E"
        local body = labelOrOpts.label or ""
        local detail = labelOrOpts.detail
        if body == "" then
            text = FIELD_PROMPT_DEFAULTS[k] or FIELD_PROMPT_DEFAULTS.interact
        elseif body:sub(1, 1) == "[" then
            text = body
        else
            text = string.format("[%s] %s", key, body)
        end
        if detail and detail ~= "" then
            text = text .. " (" .. detail .. ")"
        end
    else
        text = FIELD_PROMPT_DEFAULTS[k] or FIELD_PROMPT_DEFAULTS.interact
    end
    SetChildText(W.FieldHUD, "InteractLabel", text)
    SetChildVisible(W.FieldHUD, "BtnInteract", true)
    return text
end

function M.HideFieldPrompt()
    SetChildVisible(W.FieldHUD, "BtnInteract", false)
end

-- 숨겨진 길 발견 토스트 (C 스테이지 기믹 연동)
function M.ShowHiddenPathToast(titleOrMsg, detail, duration)
    local msg
    if titleOrMsg and titleOrMsg ~= "" and detail and detail ~= "" then
        msg = string.format("[숨겨진 길 발견] %s - %s", titleOrMsg, detail)
    elseif titleOrMsg and titleOrMsg ~= "" then
        msg = string.format("[숨겨진 길 발견] %s", titleOrMsg)
    else
        msg = "[숨겨진 길 발견] 새로운 비밀 통로가 열렸습니다!"
    end
    M.ShowToast(msg, duration or 4.2)
    return msg
end

function M.RefreshFieldHUD(pos)
    AutoTick()
    local evoStage = math.floor(GetGameValue("Evo.Stage", 0))
    local zoneName = Run.zoneName or string.format("스테이지 %d · 엔진 진화 구역", math.min(9, evoStage + 1))
    if not Run.zoneName and pos then
        if pos.x >= 17.5 then
            zoneName = string.format("스테이지 %d · 보스 구역", math.min(9, evoStage + 1))
        elseif pos.x >= -5.5 then
            zoneName = string.format("스테이지 %d · 전투 구역", math.min(9, evoStage + 1))
        end
    end

    local objective = Run.objectiveText or Text.FIELD_OBJECTIVE_DEFAULT

    local liveScore = S.ComputeScoreBreakdown and S.ComputeScoreBreakdown().total or 0
    -- "스테이지 N · 구역" 은 번호를 배지로, 나머지를 제목으로 나눠 보인다
    local stageNum, zoneRest = tostring(zoneName):match("^스테이지%s*(%d+)(.*)$")
    if zoneRest then
        zoneRest = zoneRest:gsub("^%s+", ""):gsub("^·", ""):gsub("^[%-:]", ""):gsub("^%s+", "")
    end
    stageNum = stageNum or tostring(math.min(9, evoStage + 1))
    if not zoneRest or zoneRest == "" then zoneRest = zoneName end
    SetChildText(W.FieldHUD, "ZoneBadgeNum", stageNum)
    SetChildText(W.FieldHUD, "ZoneTitle", zoneRest)
    SetChildText(W.FieldHUD, "ObjectiveText", objective)
    SetChildText(W.FieldHUD, "TimerText", Util.FormatTime(Run.elapsedTime or 0))
    SetChildText(W.FieldHUD, "ScoreText", tostring(liveScore))
    SetChildText(W.FieldHUD, "EvoKillsText", string.format("진화 %d/9", evoStage))
    SetChildText(W.FieldHUD, "KillText", string.format("처치 %d", Run.enemiesDefeated or 0))
    SetChildText(W.FieldHUD, "CheckpointText", ResolveCheckpointText(evoStage))
    local style = M.FieldHudStyle[CurrentUITier or 1] or M.FieldHudStyle[1]
    for i = 1, 9 do
        local c = (i <= evoStage) and style.pipOn or style.pipOff
        SetChildColor(W.FieldHUD, "EvoPip" .. i, c[1], c[2], c[3], c[4])
    end

    local resNames = {}
    for _, rm in ipairs(Run.reserve) do table.insert(resNames, rm.name) end
    local reserveStr = (#resNames > 0) and table.concat(resNames, ", ") or "없음"
    SetChildText(W.FieldHUD, "FieldPartyHeader",
        string.format("출전 파티 (3인)  |  대기 %d인: %s", #Run.reserve, reserveStr))
    for i = 1, 3 do
        local m = Run.party[i]
        if m then
            local prefix = (i == Run.leaderIndex) and "▶ " or string.format("[%d] ", i)
            SetChildText(W.FieldHUD, "FieldCharTitle" .. i, prefix .. m.display)
            SetChildText(W.FieldHUD, "FieldHpText" .. i, string.format("HP %d/%d", m.hp, m.maxHp))
            SetChildSlider(W.FieldHUD, "FieldHpBar" .. i, m.hp / math.max(1, m.maxHp))
            local hc = M.GetHeroColor(m.id)
            SetChildColor(W.FieldHUD, "FieldHpBar" .. i, hc[1], hc[2], hc[3], 1.0)
        end
    end
end

-- ============================================================================
-- COMBAT-09 (참고 14): [2] 기술 서브메뉴의 스킬 카드
--   명령 줄 버튼(BtnAttack/BtnSkill/BtnSkill2)을 카드 높이로 키우고, 붓 띠·글자 칸 대신
--   카드(붓 배경 · 이름 · 2~3줄 설명 · 우상단 AP 다이아)를 보인다. 키캡은 명령 줄 것을 그대로 쓴다.
--   카드 부품은 클릭을 버튼에 넘기도록 Visibility 3(클릭 통과)이고 투명도로만 켜고 끈다.
-- ============================================================================
M.PARTY_AP_CELLS = 9   -- 파티 카드 AP 칸 수 (위젯 PartyApPipOn1_1 ~ PartyApPipOn9_3)

M.SkillCard = {   -- 이 파일은 지역 변수 200개 한도에 닿아 있어 M에 둔다
    ROWS  = { "Attack", "Skill", "Skill2" },
    PARTS = { "CardBg_", "CardName_", "CardDesc_", "CardGem_", "CardGemTxt_" },
    -- 카드 모드 버튼 { 왼쪽 앵커 X, 중심 앵커 Y } (CommandPanel 기준). 아래 카드일수록 오른쪽으로 비껴 쌓는다
    LAYOUT = { { 0.000, 0.13 }, { 0.035, 0.43 }, { 0.070, 0.73 } },
    CARD_W = 1.0,      -- 카드 폭 (패널 폭 배율)
    CARD_H = 100,      -- 카드 높이 (디자인 px)
    ROW_H  = 52,       -- 일반 명령 줄 높이 (위젯 원본 Offsets)
    BACK_GAP = 0.25,   -- 마지막 카드 중심에서 [Q] 뒤로 줄까지 (패널 높이 배율)
    WRAP_UNITS = 31,   -- 설명 한 줄 폭 (한글 1칸, 영문·숫자·기호 0.55칸)
    -- 일반 명령 화면의 버튼 앵커 (위젯 원본과 같다)
    DEFAULT = {
        Attack = { 0.000, 0.24, 0.880, 0.24 },
        Skill  = { 0.035, 0.44, 0.915, 0.44 },
        Skill2 = { 0.070, 0.64, 0.950, 0.64 },
    },
    active = false,
}

-- 띄어쓰기 단위로 줄을 바꾼다 (UTextBlock은 자동 줄바꿈이 없다)
function M.SkillCard.Wrap(s, maxUnits)
    local lines, cur, curU = {}, "", 0.0
    for word in tostring(s or ""):gmatch("%S+") do
        local wu = 0.0
        for ch in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            wu = wu + ((#ch == 1) and 0.55 or 1.0)
        end
        local joined = (cur == "") and wu or (curU + 0.35 + wu)
        if cur ~= "" and joined > maxUnits then
            table.insert(lines, cur)
            cur, curU = word, wu
        else
            cur = (cur == "") and word or (cur .. " " .. word)
            curU = joined
        end
    end
    if cur ~= "" then table.insert(lines, cur) end
    return table.concat(lines, "\n")
end

-- on: 카드 모드 여부, count: 보일 카드 수 (1~3)
function M.SkillCard.SetMode(on, count)
    if not (W.Battle and W.Battle:IsValid()) then return end
    for idx, sfx in ipairs(M.SkillCard.ROWS) do
        local btn = W.Battle:Find("Btn" .. sfx)
        if btn and btn.SetAnchors then
            if on then
                local L = M.SkillCard.LAYOUT[idx]
                btn:SetAnchors(L[1], L[2], L[1] + M.SkillCard.CARD_W, L[2])
                btn:SetOffsets(0, -M.SkillCard.CARD_H * 0.5, 0, M.SkillCard.CARD_H)
            else
                local d = M.SkillCard.DEFAULT[sfx]
                btn:SetAnchors(d[1], d[2], d[3], d[4])
                btn:SetOffsets(0, -M.SkillCard.ROW_H * 0.5, 0, M.SkillCard.ROW_H)
            end
        end
        local show = on and idx <= (count or 0)
        for _, part in ipairs(M.SkillCard.PARTS) do
            SetChildOpacity(W.Battle, part .. sfx, show and 1.0 or 0.0)
        end
        SetChildVisible(W.Battle, "RibbonBg_" .. sfx, not on)
        SetChildVisible(W.Battle, "Lbl" .. sfx, not on)
    end
    M.SkillCard.active = on and true or false
end

-- 스킬 속성/역할별 카드 이름 강조 색 (영상 01:22~01:24: 화염 주황, 얼음 하늘, 전기 노랑, 치유 민트)
M.SkillCard.ACCENT = {
    ["폭발"]            = { 1.00, 0.72, 0.42 },
    ["낙뢰"]            = { 1.00, 0.92, 0.46 },
    ["얼음"]            = { 0.62, 0.90, 1.00 },
    ["상점 제출하세요"] = { 0.56, 0.96, 0.74 },
    ["소프트 스킬"]     = { 0.68, 0.95, 0.82 },
    ["강화"]            = { 1.00, 0.88, 0.48 },
    ["광폭 연타"]       = { 1.00, 0.68, 0.40 },
    ["정밀사격"]        = { 0.74, 0.96, 0.62 },
}

-- 카드 한 장 채우기. AP가 모자라면 카드를 어둡게, 다이아 숫자를 붉게 둔다
function M.SkillCard.Fill(idx, name, desc, apCost, curAp, setLabel)
    local sfx = M.SkillCard.ROWS[idx]
    setLabel(sfx, string.format("[%d]  %s", idx, name))   -- 키캡 갱신 (글자 칸은 카드 모드에서 숨어 있다)
    local ok = (curAp or 0) >= (apCost or 0)
    SetChildText(W.Battle, "CardName_" .. sfx, name)
    SetChildText(W.Battle, "CardDesc_" .. sfx, M.SkillCard.Wrap(desc, M.SkillCard.WRAP_UNITS))
    SetChildText(W.Battle, "CardGemTxt_" .. sfx, tostring(apCost or 0))
    SetChildOpacity(W.Battle, "CardBg_" .. sfx, ok and 1.0 or 0.78)
    if ok then
        local c = M.SkillCard.ACCENT[name]
        SetChildColor(W.Battle, "CardName_" .. sfx, c and c[1] or 0.98, c and c[2] or 0.95, c and c[3] or 0.90, 1.0)
        SetChildColor(W.Battle, "CardDesc_" .. sfx, 0.84, 0.86, 0.90, 0.96)
        SetChildColor(W.Battle, "CardGem_" .. sfx, 0.25, 0.54, 0.96, 0.98)
        SetChildColor(W.Battle, "CardGemTxt_" .. sfx, 1.0, 1.0, 1.0, 1.0)
    else
        SetChildColor(W.Battle, "CardName_" .. sfx, 0.60, 0.60, 0.62, 1.0)
        SetChildColor(W.Battle, "CardDesc_" .. sfx, 0.50, 0.51, 0.54, 0.90)
        SetChildColor(W.Battle, "CardGem_" .. sfx, 0.30, 0.32, 0.38, 0.95)
        SetChildColor(W.Battle, "CardGemTxt_" .. sfx, 1.0, 0.52, 0.48, 1.0)
    end
end

-- ============================================================================
-- 전투 HUD
-- ============================================================================
function M.SetTimingZoneVisual(useWide)
    SetChildVisible(W.Battle, "TimingGreatZone", not useWide)
    SetChildVisible(W.Battle, "TimingPerfectZone", not useWide)
    SetChildVisible(W.Battle, "TimingGreatZoneWide", useWide)
    SetChildVisible(W.Battle, "TimingPerfectZoneWide", useWide)
end

function M.RefreshSharedAP(ap, maxAp)
    local cap = maxAp or 9
    local cur = math.max(0, math.min(cap, math.floor(ap or 0)))
    SetChildText(W.Battle, "SharedApNum", tostring(cur))
    SetChildText(W.Battle, "SharedApMaxText", string.format("/ %d", cap))
    for p = 1, 5 do
        SetChildVisible(W.Battle, string.format("SharedApPip%d_Off", p), p <= cap)
        SetChildVisible(W.Battle, string.format("SharedApPip%d_On", p), p <= cur)
    end
    -- COMBAT-09 (참고 15): 커맨드 패널 상단 개인 AP 다이아 + 9칸 분할 바 갱신
    SetChildText(W.Battle, "CmdApNum", tostring(cur))
    for p = 1, 9 do
        SetChildVisible(W.Battle, string.format("CmdApPip%d_Off", p), p <= cap)
        SetChildVisible(W.Battle, string.format("CmdApPip%d_On", p), p <= cur)
    end
end

function M.RefreshSwapPanel(active)
    if not active then return end
    SetChildText(W.Battle, "SwapTitle", "파티원 교체 - 대기 멤버 선택 (1~3 / 클릭)")
    SetChildText(W.Battle, "SwapSubTitle",
        string.format("현재 출전 [%s] 교체 (턴 소모, 교대 멤버는 다음 라운드부터 행동)", active.display))

    for r = 1, 3 do
        local res = Run.reserve[r]
        local hasRes = (res ~= nil)
        SetChildVisible(W.Battle, "SwapCardBg" .. r, hasRes)
        SetChildVisible(W.Battle, "BtnSwapReserve" .. r, hasRes)
        SetChildVisible(W.Battle, "SwapResSkill" .. r, hasRes)
        SetChildVisible(W.Battle, "SwapResHpText" .. r, hasRes)
        SetChildVisible(W.Battle, "SwapResHpBar" .. r, hasRes)
        if res then
            local stateTag = (res.hp <= 0) and " (불능)" or " (대기)"
            SetChildText(W.Battle, "SwapResName" .. r, string.format("[%d] %s%s", r, res.display, stateTag))
            local skillSummary = res.skill3Name
                and string.format("%s / %s / %s", res.skillName, res.skill2Name or "-", res.skill3Name)
                or res.skill2Name
                and string.format("%s / %s", res.skillName, res.skill2Name)
                or  string.format("%s (%s)", res.skillName, res.skillDesc or "")
            SetChildText(W.Battle, "SwapResSkill" .. r, skillSummary)
            SetChildText(W.Battle, "SwapResHpText" .. r,
                string.format("HP %d/%d | ATK %d | SPD %d", res.hp, res.maxHp, S.GetHeroEffectiveAtk(res), S.GetHeroEffectiveSpd(res)))
            SetChildSlider(W.Battle, "SwapResHpBar" .. r, res.hp / math.max(1, res.maxHp))
            local hc = M.GetHeroColor(res.id)
            SetChildColor(W.Battle, "SwapResHpBar" .. r, hc[1], hc[2], hc[3], 1.0)
        end
    end
end

-- Battle: 전투 상태(읽기만 한다), active: 지금 행동할 직업, turnOrder: 속도순 슬롯 번호
function M.RefreshBattle(Battle, active, turnOrder)
    AutoTick()
    LastBattleRef = Battle
    local e = Battle.enemy
    if not e then return end
    local isIntro = (Battle.subState == "INTRO")
    local isEnemyTurn = (Battle.subState == "ENEMY_ACTION" or Battle.subState == "PRE_ENEMY"
        or Battle.subState == "ENEMY_EVADE_INPUT" or Battle.subState == "BOSS_PHASE2")

    local showCombatHud = not isIntro
    local hasCardApBar = W.Battle and W.Battle:IsValid() and (W.Battle:Find("PartyApGem1") ~= nil)
    SetChildVisible(W.Battle, "TurnOrderPanel", showCombatHud)
    SetChildVisible(W.Battle, "BattleLogPanel", false)
    SetChildVisible(W.Battle, "SharedApPanel", showCombatHud and (not hasCardApBar))
    SetChildVisible(W.Battle, "EnemyHpText", showCombatHud and EnemyModeIsBoss)
    SetChildVisible(W.Battle, "EnemyIntentText", showCombatHud and EnemyModeIsBoss)

    -- 현재 턴 캐릭터 개인 AP 갱신 (active.ap 우선, 없으면 Battle.ap 폴백)
    local currentAp = (active and active.ap ~= nil) and active.ap or Battle.ap
    local maxAp = (active and active.maxAp) or Battle.maxAp or 5
    if currentAp == nil then
        currentAp = 1
    end
    M.RefreshSharedAP(currentAp, maxAp)
    if active then
        SetChildText(W.Battle, "SharedApLabel", string.format("%s AP", active.name or ""))
    end

    -- Active Party Buff / Taunt Status Strip (폰트 미지원 이모지 제거)
    local buffTags = {}
    if Battle.softSkillTurns and Battle.softSkillTurns > 0 then
        table.insert(buffTags, string.format("[소프트 스킬] 판정 창 완화 (%d라운드)", Battle.softSkillTurns))
    end
    if Battle.tauntTurns and Battle.tauntTurns > 0 and Battle.tauntSlot then
        local tm = Run.party[Battle.tauntSlot]
        if tm and tm.hp > 0 then
            table.insert(buffTags, string.format("[도발] %s 집중 (%d라운드)", tm.name, Battle.tauntTurns))
        end
    end
    if Battle.paladinBuffTurns and Battle.paladinBuffTurns > 0 then
        table.insert(buffTags, string.format("[강화] 성기사 버프 (%d라운드)", Battle.paladinBuffTurns))
    elseif Battle.summonTurns and Battle.summonTurns > 0 then
        table.insert(buffTags, string.format("[강화] %d라운드", Battle.summonTurns))
    end
    if showCombatHud and #buffTags > 0 then
        SetChildText(W.Battle, "BattleBuffText", table.concat(buffTags, "   |   "))
        SetChildVisible(W.Battle, "BattleBuffText", true)
    else
        SetChildVisible(W.Battle, "BattleBuffText", false)
    end

    -- 1. Top-Left Speed-Sorted Turn Order Strip (최대 6슬롯 대응, 기본 4슬롯 표시)
    local reserveList = {}
    for _, rm in ipairs(Run.reserve) do table.insert(reserveList, rm.name) end
    if isEnemyTurn then
        SetChildText(W.Battle, "ActiveTurnTitle", "ENEMY TURN · " .. e.name)
        SetChildText(W.Battle, "TurnSwapHint", "적 행동 차례 - 회피[A/D/W/S · 패드 방향] · 쳐내기[E / RB]")
    elseif active then
        local remain = 0
        for i = 1, 3 do
            if Run.party[i].hp > 0 and not Run.party[i].acted then remain = remain + 1 end
        end
        SetChildText(W.Battle, "ActiveTurnTitle",
            string.format("CURRENT TURN · %s (%d)", active.name, remain))
        SetChildText(W.Battle, "TurnSwapHint", "[5/Q] 교체: " .. table.concat(reserveList, " · "))
    end

    -- 턴 순서 카드는 M.RefreshTurnOrder가 그린다 (전투 쪽이 RefreshBattle 직후에 부른다)

    -- 2. Top-Center Enemy / Boss HP Bar & Name
    local phaseTag = ""
    if e.isBoss and Battle.bossPhase == 2 then
        phaseTag = " · 광폭화"
    end
    SetChildText(W.Battle, "EnemyName", e.name .. phaseTag)
    SetChildText(W.Battle, "EnemyHpText", string.format("HP  %d / %d", Battle.enemyHp, e.maxHp))
    local bossHpRatio = math.max(0.0, math.min(1.0, Battle.enemyHp / math.max(1, e.maxHp)))
    SetChildSlider(W.Battle, "EnemyHpBar", bossHpRatio)
    if M._SyncBossHpTrail then M._SyncBossHpTrail(bossHpRatio, e) end

    local intentText = string.format("ROUND %d  ·  전투 태세", Battle.round)
    if Battle.enemyCharged then
        intentText = "[경고] 전체 강공격 예고 - 쳐내기[E] 준비!"
    elseif e.isBoss and Battle.bossPhase == 2 then
        intentText = string.format("ROUND %d  ·  PHASE 2", Battle.round)
    end
    SetChildText(W.Battle, "EnemyIntentText", intentText)

    -- 3. Bottom-Left Log Whisper
    SetChildText(W.Battle, "LogLine1", Battle.log1 or "")
    SetChildText(W.Battle, "LogLine2", Battle.log2 or "")

    -- 4. Bottom-Left Party Cards (현재 턴 아군 강조 + 대기 아군 미세 디밍)
    for i = 1, 3 do
        local m = Run.party[i]
        local isCurrent = (not isIntro) and (not isEnemyTurn) and (i == Battle.activeSlot) and (m.hp > 0)
        if M._SetPartyCardLiftTarget then M._SetPartyCardLiftTarget(i, isCurrent and -14.0 or 0.0) end
        local cardAlpha = (m.hp <= 0) and 0.45 or ((isCurrent or isIntro) and 1.0 or 0.78)
        SetChildOpacity(W.Battle, "PartyCardBg" .. i, cardAlpha)
        SetChildOpacity(W.Battle, "PartyName" .. i, cardAlpha)
        SetChildOpacity(W.Battle, "PartyStatus" .. i, cardAlpha)
        SetChildOpacity(W.Battle, "PartyHpText" .. i, cardAlpha)
        SetChildOpacity(W.Battle, "PartyHpBar" .. i, cardAlpha)
        SetChildOpacity(W.Battle, "PartyApGem" .. i, cardAlpha)
        SetChildOpacity(W.Battle, "PartyApNum" .. i, cardAlpha)

        SetChildText(W.Battle, "PartyName" .. i, m.name)
        local hc = M.GetHeroColor(m.id)
        SetChildColor(W.Battle, "PartyName" .. i, hc[1], hc[2], hc[3], 1.0)
        SetChildColor(W.Battle, "PartyHpBar" .. i, hc[1], hc[2], hc[3], 1.0)
        SetChildVisible(W.Battle, "PartyActiveBar" .. i, isCurrent)

        for _, hid in ipairs(PartyData.HERO_PORTRAIT_IDS) do
            local pName = "Portrait" .. i .. "_" .. hid
            SetChildVisible(W.Battle, pName, m.id == hid)
            if m.id == hid then
                SetChildOpacity(W.Battle, pName, cardAlpha)
            end
        end

        local statusStr
        if m.hp <= 0 then
            statusStr = "전투불능"
        elseif isIntro then
            statusStr = m.job
        elseif m.passive == "BERSERK" and m.hp < m.maxHp then
            local hpRatio = m.hp / math.max(1, m.maxHp)
            local bonusPct = (hpRatio <= 0.25) and 40 or ((hpRatio <= 0.50) and 20 or 0)
            statusStr = (bonusPct > 0) and string.format("벼랑 끝 +%d%%", bonusPct) or m.job
        elseif Battle.tauntTurns and Battle.tauntTurns > 0 and Battle.tauntSlot == i then
            statusStr = "도발 집중"
        elseif isCurrent then
            statusStr = "현재 턴"
        elseif m.acted then
            statusStr = "행동 완료"
        else
            statusStr = m.job
        end
        local heroAp = m.ap or 0
        local heroMaxAp = math.max(1, m.maxAp or 5)
        if hasCardApBar then
            -- COMBAT-09 (참고 15): 왼쪽 파란 마름모에 현재 AP 숫자, 오른쪽 9칸이 AP 1당 한 칸씩 찬다 (칸 수 = 최대치라 최대값은 쓰지 않는다)
            SetChildText(W.Battle, "PartyStatus" .. i, statusStr)
            SetChildText(W.Battle, "PartyApNum" .. i, tostring(heroAp))
            for p = 1, M.PARTY_AP_CELLS do
                SetChildOpacity(W.Battle, "PartyApPipOff" .. p .. "_" .. i, (p <= heroMaxAp) and cardAlpha or 0.0)
                if not (M.Combat09 and M.Combat09.IsApPipFlashing and M.Combat09.IsApPipFlashing(i, p)) then
                    SetChildOpacity(W.Battle, "PartyApPipOn" .. p .. "_" .. i, (p <= heroAp) and cardAlpha or 0.0)
                end
            end
        else
            SetChildText(W.Battle, "PartyStatus" .. i, string.format("AP %d/%d | %s", heroAp, heroMaxAp, statusStr))
        end
        SetChildText(W.Battle, "PartyHpText" .. i, hasCardApBar and string.format("%d/%d", m.hp, m.maxHp) or string.format("HP %d/%d", m.hp, m.maxHp))
        local hpRatio = m.hp / math.max(1, m.maxHp)
        if M.Combat09 and M.Combat09.SyncPartyHpTrail then
            M.Combat09.SyncPartyHpTrail(i, hpRatio, m.id)
        else
            SetChildSlider(W.Battle, "PartyHpBar" .. i, hpRatio)
        end
    end

    -- 5. Bottom-Left Command Menu (공격 / 기술 / 사제 두 번째 기술 / 교체)
    SetChildVisible(W.Battle, "CommandTitle", false)
    if active then
        local effAtk = S.GetHeroEffectiveAtk(active)
        local effSpd = S.GetHeroEffectiveSpd(active)
        if active.passive == "BERSERK" then
            SetChildText(W.Battle, "CommandTitle",
                string.format("%s (%s) · ATK %d / SPD %d", active.name, active.job, effAtk, effSpd))
        else
            SetChildText(W.Battle, "CommandTitle",
                string.format("%s (%s)  ·  COMMAND", active.name, active.job))
        end

        -- 스킬·아이템 메뉴를 열고 닫을 때는 패널이 계속 보이므로, 메뉴가 바뀐 것을 보고 붓 등장을 다시 튼다
        local menuKey = (Battle.subState == "SKILL_MENU" or Battle.subState == "ITEM_MENU") and Battle.subState or "MAIN"
        if CmdMenuKey ~= nil and menuKey ~= CmdMenuKey and ReplayCommandDraw then ReplayCommandDraw(false) end
        CmdMenuKey = menuKey

        -- 기술 메뉴를 벗어나면 명령 줄을 원래 크기·붓 띠로 되돌린다
        if M.SkillCard.active and Battle.subState ~= "SKILL_MENU" then M.SkillCard.SetMode(false) end
        SetCommandLabel("Attack", "[1]  공격  -  타이밍 타격")
        SetCommandLabel("Skill", "[2]  기술")

        local btnItem = W.Battle and W.Battle:IsValid() and W.Battle:Find("BtnItem")
        local btnSw   = W.Battle and W.Battle:IsValid() and W.Battle:Find("BtnSwitch")
        local items   = Run.items or { greentea_latte = 2, sweetpotato_latte = 2, ginger_tea = 2, hot_choco = 2 }
        local itemCatalog = {
            { id = "greentea_latte",    label = "시그니처 정글 그린티 라떼  (HP+50% · AP+2)" },
            { id = "sweetpotato_latte", label = "핫 군고구마 라떼  (전원 HP+35%)" },
            { id = "ginger_tea",        label = "핫 생강차  (HP -25%)" },
            { id = "hot_choco",         label = "핫 초코  (쓰러진 동료 부활 · HP 50%)" },
        }
        local availItems = {}
        local totalItems = 0
        for _, def in ipairs(itemCatalog) do
            local cnt = items[def.id] or 0
            if cnt > 0 then
                totalItems = totalItems + cnt
                table.insert(availItems, { label = def.label, count = cnt })
            end
        end

        if Battle.subState == "ITEM_MENU" then
            -- 0개인 아이템은 숨기고 보유 중인 아이템만 1~4번 슬롯으로 당겨서 표시
            local slots = {
                { btn = "BtnAttack", key = "Attack" },
                { btn = "BtnSkill",  key = "Skill"  },
                { btn = "BtnSkill2", key = "Skill2" },
                { btn = "BtnItem",   key = "Item"   },
            }
            for idx, s in ipairs(slots) do
                local it = availItems[idx]
                SetChildVisible(W.Battle, s.btn, it ~= nil)
                if it then
                    SetCommandLabel(s.key, string.format("[%d]  %s  x%d", idx, it.label, it.count))
                end
            end
            if btnItem and btnItem.SetAnchors then
                btnItem:SetAnchors(0.095, 0.78, 0.975, 0.78)
            end
            local swAnchors = (#availItems >= 4) and { 0.115, 0.94, 0.995, 0.94 }
                or (#availItems == 3) and { 0.105, 0.84, 0.985, 0.84 }
                or (#availItems == 2) and { 0.070, 0.64, 0.950, 0.64 }
                or { 0.045, 0.44, 0.925, 0.44 }
            if btnSw and btnSw.SetAnchors then
                btnSw:SetAnchors(swAnchors[1], swAnchors[2], swAnchors[3], swAnchors[4])
            end
            SetCommandLabel("Switch", "[Q]  뒤로")
            CmdLayout.ArrangeRows()
            return
        end

        SetChildVisible(W.Battle, "BtnAttack", true)
        SetChildVisible(W.Battle, "BtnSkill", true)

        if Battle.subState == "SKILL_MENU" then
            -- COMBAT-09 (참고 14): [2] 기술 서브메뉴 = 스킬 카드 목록 (키캡 · 이름 · 우상단 AP 다이아 · 2~3줄 설명)
            -- 카드 순서는 jrpg_battle의 SKILL_MENU_PICK과 같다: [1] skill, [2] skill2, [3] skill3. 비용 기본값도 RunCommand와 맞춘다
            local skills = { { name = active.skillName, desc = active.skillDesc, ap = active.apCost or 2 } }
            if active.skill2Name then
                table.insert(skills, { name = active.skill2Name, desc = active.skill2Desc, ap = active.skill2ApCost or 3 })
                if active.skill3Name then
                    table.insert(skills, { name = active.skill3Name, desc = active.skill3Desc, ap = active.skill3ApCost or 2 })
                end
            end
            M.SkillCard.SetMode(true, #skills)
            for idx, sk in ipairs(skills) do
                M.SkillCard.Fill(idx, sk.name or "-", sk.desc or "", sk.ap, currentAp, SetCommandLabel)
            end
            SetChildVisible(W.Battle, "BtnSkill", #skills >= 2)
            SetChildVisible(W.Battle, "BtnSkill2", #skills >= 3)
            SetChildVisible(W.Battle, "BtnItem", false)
            local backY = M.SkillCard.LAYOUT[#skills][2] + M.SkillCard.BACK_GAP
            if btnSw and btnSw.SetAnchors then btnSw:SetAnchors(0.105, backY, 0.985, backY) end
            SetCommandLabel("Switch", "[Q]  뒤로")
            CmdLayout.ArrangeRows()
            return
        end

        -- 기본 명령: [1] 공격 / [2] 기술 / [4] 아이템 / [5 / Q] 교체 (참고 15)
        SetChildVisible(W.Battle, "BtnSkill2", false)
        SetChildVisible(W.Battle, "BtnItem", true)
        SetCommandLabel("Item", string.format("[4]  아이템  (보유 %d개)", totalItems))
        if btnItem and btnItem.SetAnchors then btnItem:SetAnchors(0.070, 0.64, 0.950, 0.64) end
        if btnSw   and btnSw.SetAnchors   then btnSw:SetAnchors(0.105, 0.84, 0.985, 0.84) end

        SetCommandLabel("Switch", string.format("[5 / Q]  파티원 교체  (대기 %d인)", #Run.reserve))
        CmdLayout.ArrangeRows()
    end
end

function M.RefreshQte(Battle, active)
    local hits = Battle.qteHits or 0
    local mult = (Battle.qteHitMult and (hits * Battle.qteHitMult)) or (1.0 + hits * 0.28)
    local estDmg = active and math.floor(S.GetHeroEffectiveAtk(active) * mult) or 0
    SetChildSlider(W.Battle, "QteTimerBar", math.max(0, (Battle.qteTimer or 0) / math.max(0.1, Battle.qteDuration or 3.0)))
    SetChildText(W.Battle, "QteTimerText", string.format("%.1f초", math.max(0.0, Battle.qteTimer or 0.0)))
    if Battle.qteSequenceText then
        SetChildText(W.Battle, "QteSeqText", Battle.qteSequenceText)
    end
    SetChildText(W.Battle, "QteComboText",
        string.format("입력 성공 : %d회   |   주문 배율 : x%.2f (예상 %d DMG)", hits, mult, estDmg))
end

-- ============================================================================
-- 전투 오버레이 API (A·B·C가 데이터를 넘겨 호출하는 순수 표시 함수)
-- 빨간색은 회피 격자의 공격 칸 경고에만 쓴다.
-- ============================================================================

-- 직업 대표 색 (HP 바, 턴 순서, 이름에 공통 적용)
M.CLASS_COLORS = {
    junwon    = { 1.00, 0.58, 0.16 },  -- 바바리안 · 주황
    seongmin  = { 0.32, 0.58, 1.00 },  -- 회피 탱커 · 파랑
    jonggon   = { 0.34, 0.86, 0.44 },  -- 활 딜러 · 초록
    seokwon   = { 0.70, 0.48, 1.00 },  -- 마법사 · 보라
    seunghyun = { 0.95, 0.95, 0.95 },  -- 사제 · 흰색
    jeonghwan = { 1.00, 0.86, 0.28 },  -- 성기사 · 노랑
}
M.ENEMY_COLOR  = { 0.74, 0.72, 0.80 }  -- 적 표시용 중립 회보라 (빨강 금지)
M.DANGER_COLOR = { 0.95, 0.14, 0.14 }  -- 회피 격자 공격 칸 전용

function M.GetHeroColor(heroId)
    return M.CLASS_COLORS[heroId] or { 0.86, 0.86, 0.88 }
end

local DEFAULT_QUEUE_TXT_COLOR    = { 0.86, 0.86, 0.88, 0.94 }
local DEFAULT_QUEUE_ACTIVE_COLOR = { 0.94, 0.78, 0.34, 1.0 }

-- ---------------------------------------------------------------- 다수 적 UI
-- isBoss = true: 상단 단일 보스바 / false: MultiEnemyPanel(적 1~3 슬롯)
function M.SetEnemyMode(isBoss)
    EnemyModeIsBoss = (isBoss ~= false)
    SetChildShown(W.Battle, "BossBarFrame", EnemyModeIsBoss)
    SetChildShown(W.Battle, "EnemyHpBar", EnemyModeIsBoss)
    SetChildShown(W.Battle, "EnemyName", EnemyModeIsBoss)
    if not EnemyModeIsBoss then
        SetChildVisible(W.Battle, "EnemyHpText", false)
        SetChildVisible(W.Battle, "EnemyIntentText", false)
    end
    SetChildVisible(W.Battle, "MultiEnemyPanel", not EnemyModeIsBoss)
end

-- enemies: { { name, hp, maxHp, intent }, ... } (최대 3), selectedIdx: 현재 대상 슬롯
function M.RefreshMultiEnemies(enemies, selectedIdx)
    LastEnemies = enemies or {}
    for i = 1, 3 do
        local e = LastEnemies[i]
        SetChildVisible(W.Battle, "EnemySlot" .. i, e ~= nil)
        if e then
            local hp, maxHp = math.max(0, math.floor(e.hp or 0)), math.max(1, math.floor(e.maxHp or 1))
            local dead = hp <= 0
            SetChildText(W.Battle, "EnemyName" .. i, dead and ("[처치] " .. (e.name or "적")) or (e.name or "적"))
            SetChildPercent(W.Battle, "EnemyHpBar" .. i, hp / maxHp)
            local ec = M.ENEMY_COLOR
            SetChildColor(W.Battle, "EnemyHpBar" .. i, ec[1], ec[2], ec[3], 1.0)
            SetChildBackground(W.Battle, "EnemyHpBar" .. i, 0.12, 0.12, 0.16, 1.0)   -- 기본 배경이 붉은 계열이라 중립색으로
            SetChildText(W.Battle, "EnemyHpText" .. i, string.format("%d / %d", hp, maxHp))
            SetChildText(W.Battle, "EnemyIntentText" .. i, dead and "" or (e.intent or "대기 중"))
            SetChildShown(W.Battle, "EnemySelected" .. i, (i == selectedIdx) and not dead)
            SetChildOpacity(W.Battle, "EnemySlot" .. i, dead and 0.45 or 1.0)
        end
    end
end

-- onSelectFn(slotIdx): 살아있는 적 슬롯을 클릭했을 때만 호출
function M.BindEnemyTargetClicks(onSelectFn)
    for i = 1, 3 do
        M.BindButton(W.Battle, "BtnTargetEnemy" .. i, function()
            local e = LastEnemies and LastEnemies[i]
            if e and (e.hp or 0) > 0 and onSelectFn then onSelectFn(i) end
        end)
    end
end

-- ---------------------------------------------------------------- 턴 순서 (세로 카드 7칸)
-- entries: { { key, name, heroId?, isEnemy?, portrait?, spd? }, ... } 1번(맨 위)부터 행동 순서. 같은 유닛이 여러 번 나올 수 있다.
--   key: 유닛을 구분하는 문자열 (칸 이동 연출에 쓴다), portrait: 적 초상화 (Textures 안 파일 이름 또는 경로, 없으면 이름 카드)
-- activeIdx: 지금 행동 중인 칸 (1 또는 nil). 호출 이후에는 RefreshBattle이 턴 순서 카드를 덮어쓰지 않는다.
-- 목록이 위로 밀리면 카드가 한 칸씩 미끄러져 올라가고, 턴을 마친 카드는 왼쪽으로 빠진다.
M.TURN_QUEUE_SLOTS = 7

local TQ_PARTS     = { "TurnQueueBg", "TurnQueueActive", "TurnQueuePortrait", "TurnQueueTxt" }
local TQ_GHOST     = { "TurnQueueGhostBg", "TurnQueueGhostPortrait", "TurnQueueGhostTxt" }
local TQ_SLIDE_SEC = 0.32   -- 카드가 새 칸으로 옮겨 가는 시간
local TQ_GHOST_SEC = 0.28   -- 턴을 마친 카드가 빠지는 시간
local TQ_STAGGER   = 0.04   -- 처음 나타날 때 칸마다 늦추는 시간
local TQ_MAX_SHIFT = 3      -- 한 번에 이만큼까지 밀린 것은 미끄러지는 연출로 보여 준다

-- EaseOutCubic은 이 파일에서 더 아래에 선언되어 여기서는 보이지 않는다
local function TqEase(t)
    local u = 1.0 - math.max(0.0, math.min(1.0, t))
    return 1.0 - u * u * u
end

local TQ = {
    keys = {}, entries = {}, hasPic = {}, activeIdx = nil,
    anim = nil, ghost = nil, time = 0.0,
    slots = nil, textHome = {}, ghostHome = nil,
}

-- 카드 칸의 위치는 위젯에 적힌 값을 그대로 쓴다 (위젯을 옮기면 연출도 따라간다)
local function TurnSlotRects()
    if TQ.slots then return TQ.slots end
    if not (W.Battle and W.Battle:IsValid()) then return nil end
    local rects = {}
    for q = 1, M.TURN_QUEUE_SLOTS do
        local bg = W.Battle:Find("TurnQueueBg" .. q)
        local txt = W.Battle:Find("TurnQueueTxt" .. q)
        if not (bg and txt) then return nil end
        local x, y, w, h = bg:GetOffsets()
        rects[q] = { x = x, y = y, w = w, h = h, cx = x + w * 0.5, cy = y + h * 0.5 }
        TQ.textHome[q] = { txt:GetOffsets() }
    end
    local ghostTxt = W.Battle:Find("TurnQueueGhostTxt")
    TQ.ghostHome = ghostTxt and { ghostTxt:GetOffsets() } or nil
    TQ.slots = rects
    return rects
end

-- 칸 q의 중심. 마지막 칸보다 아래는 같은 간격으로 늘려 잡는다 (새로 들어오는 카드의 출발점)
local function SlotCenter(rects, q)
    local n = #rects
    if q <= n then return rects[q].cx, rects[q].cy end
    local last, prev = rects[n], rects[n - 1]
    return last.cx + (last.cx - prev.cx) * (q - n), last.cy + (last.cy - prev.cy) * (q - n)
end

local function TurnSlotAlpha(q)
    if q == 1 then return 1.0 end
    return math.max(0.6, 0.95 - (q - 2) * 0.06)
end

local function PortraitPath(en)
    if en.heroId then return TEX_DIR .. "T_Portrait_" .. en.heroId .. ".png" end
    if en.portrait then
        return en.portrait:find("/", 1, true) and en.portrait or (TEX_DIR .. en.portrait)
    end
    return nil
end

-- 카드 한 장의 그림과 글자를 칠한다 (투명도와 위치는 ApplyTurnQueueFrame이 정한다). 초상화가 있으면 true
local function PaintTurnCard(names, home, rect, en, isActive)
    local c = en.isEnemy and M.ENEMY_COLOR or M.GetHeroColor(en.heroId)
    local tier = CurrentUITier or 1
    if tier >= 1 then
        SetChildTexture(W.Battle, names.bg,
            TEX_DIR .. (isActive and "T_UI_TurnPillActive.png" or "T_UI_TurnPillBg.png"))
    end
    if names.strip then SetChildColor(W.Battle, names.strip, c[1], c[2], c[3], 1.0) end
    local path = PortraitPath(en)
    if path then
        if tier == 0 then
            SetChildTexture(W.Battle, names.pic, "")
            SetChildColor(W.Battle, names.pic, c[1], c[2], c[3], 1.0)
        else
            SetChildTexture(W.Battle, names.pic, path)
            SetChildColor(W.Battle, names.pic, 1.0, 1.0, 1.0, 1.0)
        end
    end
    SetChildText(W.Battle, names.txt, en.name or "")
    SetChildColor(W.Battle, names.txt, c[1], c[2], c[3], 1.0)
    -- 초상화가 없으면 이름을 카드 왼쪽부터 쓴다
    local txt = W.Battle:Find(names.txt)
    if txt and home then
        if path then
            txt:SetOffsets(home[1], home[2], home[3], home[4])
        else
            txt:SetOffsets(rect.x + 14, home[2], rect.w - 22, home[4])
        end
    end
    return path ~= nil
end

local function SlideT(anim, from)
    return TqEase((anim.t - (from.delay or 0.0)) / TQ_SLIDE_SEC)
end

-- 지금 연출 시각에 맞춰 칸마다 투명도와 위치를 놓는다
local function ApplyTurnQueueFrame(onlyArrow)
    local anim = TQ.anim
    local showActive = (TQ.activeIdx == 1) and (TQ.entries[1] ~= nil)
    local f1 = anim and anim.from[1]
    local e1 = f1 and SlideT(anim, f1) or 1.0

    local bob = math.sin(TQ.time * 5.0) * 3.0
    SetChildOpacity(W.Battle, "TurnQueueArrow", showActive and e1 or 0.0)
    SetChildRenderOffset(W.Battle, "TurnQueueArrow", bob + 18.0 * (1.0 - e1), 0.0)
    if onlyArrow then return end

    for q = 1, M.TURN_QUEUE_SLOTS do
        local used = TQ.entries[q] ~= nil
        local base = used and TurnSlotAlpha(q) or 0.0
        local dx, dy, fade = 0.0, 0.0, 1.0
        local from = anim and anim.from[q]
        if from and used then
            local e = SlideT(anim, from)
            dx, dy = from.dx * (1.0 - e), from.dy * (1.0 - e)
            if from.fade then fade = e end
        end
        for _, part in ipairs(TQ_PARTS) do
            local a = base * fade
            if part == "TurnQueuePortrait" and not TQ.hasPic[q] then a = 0.0 end
            SetChildOpacity(W.Battle, part .. q, a)
            SetChildRenderOffset(W.Battle, part .. q, dx, dy)
        end
    end

    -- 현재 턴 테두리: 새 카드가 올라오면 살짝 크게 시작해 제자리로
    local s = 1.0 + 0.08 * (1.0 - e1)
    SetChildOpacity(W.Battle, "TurnQueueFrame", showActive and e1 or 0.0)
    SetChildRenderScale(W.Battle, "TurnQueueFrame", s, s)

    local g = TQ.ghost
    if g then
        local e = TqEase(g.t / TQ_GHOST_SEC)
        for _, part in ipairs(TQ_GHOST) do
            local a = 1.0 - e
            if part == "TurnQueueGhostPortrait" and not g.hasPic then a = 0.0 end
            SetChildOpacity(W.Battle, part, a)
            SetChildRenderOffset(W.Battle, part, -80.0 * e, -6.0 * e)
        end
    end
end

local function HideTurnQueueGhost()
    for _, part in ipairs(TQ_GHOST) do
        SetChildOpacity(W.Battle, part, 0.0)
        ResetChildTransform(W.Battle, part)
    end
end

-- 새 목록이 옛 목록에서 앞의 몇 칸이 빠진 것인지 (턴이 넘어감). 맨 위가 그대로면 0, 알 수 없으면 nil
local function FindTurnShift(old, new)
    if new[1] == old[1] then return 0 end
    for k = 1, TQ_MAX_SHIFT do
        if old[1 + k] ~= nil and old[1 + k] == new[1] then return k end
    end
    return nil
end

-- 새 칸 q의 카드가 옛 목록 어디에 있었는지: shift만큼 밀린 자리를 먼저 보고, 없으면 가장 가까운 같은 유닛
local function FindTurnSource(old, used, key, q, shift)
    local want = q + shift
    if old[want] == key and not used[want] then return want end
    local best, bestDist = nil, math.huge
    for j = 1 + shift, #old do
        if old[j] == key and not used[j] and math.abs(j - want) < bestDist then
            best, bestDist = j, math.abs(j - want)
        end
    end
    return best
end

-- TickBattleOverlays가 매 프레임 부른다
TickTurnQueue = function(dt)
    if not (W.Battle and W.Battle:IsValid()) or not TQ.slots then return end
    TQ.time = TQ.time + dt
    if not TQ.anim and not TQ.ghost then
        ApplyTurnQueueFrame(true)
        return
    end
    if TQ.anim then TQ.anim.t = TQ.anim.t + dt end
    if TQ.ghost then TQ.ghost.t = TQ.ghost.t + dt end
    ApplyTurnQueueFrame(false)
    if TQ.anim and TQ.anim.t >= TQ.anim.dur then TQ.anim = nil end
    if TQ.ghost and TQ.ghost.t >= TQ_GHOST_SEC then
        TQ.ghost = nil
        HideTurnQueueGhost()
    end
end

-- 전투 시작 시: 다음 RefreshTurnOrder는 처음 나타나는 연출로 그린다
ResetTurnQueueAnim = function()
    TQ.keys, TQ.entries, TQ.hasPic, TQ.activeIdx = {}, {}, {}, nil
    TQ.anim, TQ.ghost = nil, nil
    if not (W.Battle and W.Battle:IsValid()) then return end
    HideTurnQueueGhost()
    for q = 1, M.TURN_QUEUE_SLOTS do
        for _, part in ipairs(TQ_PARTS) do ResetChildTransform(W.Battle, part .. q) end
    end
    ResetChildTransform(W.Battle, "TurnQueueFrame")
end

function M.RefreshTurnOrder(entries, activeIdx)
    TurnOrderExternal = true
    entries = entries or {}
    SetChildVisible(W.Battle, "TurnOrderPanel", true)
    local rects = TurnSlotRects()
    if not rects then return end

    local n = M.TURN_QUEUE_SLOTS
    local keys = {}
    for q = 1, n do
        local en = entries[q]
        if not en then break end
        keys[q] = en.key or tostring(en.name)
    end

    -- 목록이 바뀌었을 때만 연출을 새로 시작한다 (RefreshBattleUI마다 같은 목록으로 불린다)
    local changed = (#keys ~= #TQ.keys)
    for q = 1, #keys do
        if keys[q] ~= TQ.keys[q] then changed = true break end
    end

    if changed then
        local old = TQ.keys
        local from, maxDelay = {}, 0.0
        local shift = (#old > 0) and FindTurnShift(old, keys) or nil
        if #old == 0 then
            -- 처음 나타날 때: 위에서부터 차례로 왼쪽에서 들어온다
            for q = 1, #keys do
                local delay = (q - 1) * TQ_STAGGER
                from[q] = { dx = -40.0, dy = 0.0, fade = true, delay = delay }
                maxDelay = math.max(maxDelay, delay)
            end
        else
            -- 카드마다 옛 자리에서 새 자리로 움직인다 (턴을 마친 유닛은 다시 들어간 자리로 옮겨 가 보인다)
            -- 맨 위가 빠졌으면 (턴이 넘어감) 그 카드는 왼쪽으로 빠진다. 옛 목록에 없던 카드는 새로 나타난다.
            local k = shift or 0
            local used = {}
            for q = 1, #keys do
                local src = FindTurnSource(old, used, keys[q], q, k)
                if src then
                    used[src] = true
                    if src ~= q then
                        local sx, sy = SlotCenter(rects, src)
                        from[q] = { dx = sx - rects[q].cx, dy = sy - rects[q].cy, fade = false }
                    end
                else
                    local sx, sy = SlotCenter(rects, q + 1)
                    from[q] = { dx = sx - rects[q].cx, dy = sy - rects[q].cy, fade = true }
                end
            end
            local gone = TQ.entries[1]
            if k >= 1 and gone then
                local hasPic = PaintTurnCard(
                    { bg = "TurnQueueGhostBg", pic = "TurnQueueGhostPortrait", txt = "TurnQueueGhostTxt" },
                    TQ.ghostHome, rects[1], gone, true)
                TQ.ghost = { t = 0.0, hasPic = hasPic }
            end
        end
        TQ.anim = { t = 0.0, dur = TQ_SLIDE_SEC + maxDelay, from = from }
    end

    TQ.keys, TQ.activeIdx = keys, activeIdx
    TQ.entries = {}
    for q = 1, n do
        local en = (q <= #keys) and entries[q] or nil
        TQ.entries[q] = en
        if en then
            TQ.hasPic[q] = PaintTurnCard(
                { bg = "TurnQueueBg" .. q, strip = "TurnQueueActive" .. q, pic = "TurnQueuePortrait" .. q, txt = "TurnQueueTxt" .. q },
                TQ.textHome[q], rects[q], en, q == activeIdx)
        else
            TQ.hasPic[q] = false
        end
    end
    ApplyTurnQueueFrame(false)
end

-- ---------------------------------------------------------------- 회피 격자 (5칸)
local DODGE_CELLS = { "Center", "Up", "Down", "Left", "Right" }

-- ---------------------------------------------------------------- 방어 키 가이드 (화면 좌측 하단, UI-14)
-- 줄마다 키캡 + 행동 이름 + 아래 구분선. 2D에서는 W/S 줄을 숨기고, 속성 때문에 못 쓰는 행동은 흐리게 "불가"로 바꾼다.
local KEY_GUIDE_ROWS = {
    { id = "Parry",   label = "쳐내기",       blocked = "쳐내기 불가", keys = 1 },
    { id = "DodgeLR", label = "회피",         blocked = "회피 불가",   keys = 2 },
    { id = "DodgeUD", label = "점프 / 숙이기", blocked = "회피 불가",   keys = 2 },
}

local function SetKeyGuideRow(row, shown, blocked)
    local parts = { "KeyGuideLabel_" .. row.id, "KeyGuideLine_" .. row.id }
    for k = 1, row.keys do
        table.insert(parts, "KeyGuideCap_" .. row.id .. k)
        table.insert(parts, "KeyGuideKey_" .. row.id .. k)
    end
    for _, part in ipairs(parts) do
        SetChildOpacity(W.Battle, part, (not shown) and 0.0 or (blocked and 0.38 or 1.0))
    end
    SetChildText(W.Battle, "KeyGuideLabel_" .. row.id, blocked and row.blocked or row.label)
end

-- element: "fire"면 쳐내기 불가, "electric"이면 회피 불가 (판정 규칙은 jrpg_battle_judge)
function M.ShowDefenseKeyGuide(is3D, element)
    SetChildVisible(W.Battle, "DefenseKeyGuide", true)
    for _, row in ipairs(KEY_GUIDE_ROWS) do
        local shown = is3D or row.id ~= "DodgeUD"
        local blocked = (row.id == "Parry" and element == "fire")
            or (row.id ~= "Parry" and element == "electric")
        SetKeyGuideRow(row, shown, blocked)
    end
end

function M.HideDefenseKeyGuide()
    SetChildVisible(W.Battle, "DefenseKeyGuide", false)
end

-- attackCells: { center = true, left = true } 또는 { "center", "left" }
-- is3D == false 이면 위(W)/아래(S) 칸을 숨긴다. element = 다음 타격 속성 (키 가이드 표시용, 선택)
function M.ShowDodgeGrid(attackCells, is3D, promptText, element)
    local danger = {}
    for k, v in pairs(attackCells or {}) do
        if type(k) == "number" then danger[string.lower(v)] = true
        elseif v then danger[string.lower(k)] = true end
    end
    local el = string.lower(tostring(element or "none"))
    local dodgeOnly = (el == "fire")
    local hasSafeDir = false
    for _, dir in ipairs({ "Up", "Down", "Left", "Right" }) do
        local en = is3D or (dir ~= "Up" and dir ~= "Down")
        if en and not danger[string.lower(dir)] then hasSafeDir = true end
    end
    local parryOnly = (el == "electric") or (not hasSafeDir)

    SetChildVisible(W.Battle, "DodgeGridPanel", true)
    M.SetDodgeGridFocus(nil, nil, 0.0)
    for _, cell in ipairs(DODGE_CELLS) do
        local enabled = is3D or (cell ~= "Up" and cell ~= "Down")
        local isDanger = enabled and danger[string.lower(cell)] == true
        SetChildShown(W.Battle, "DodgeCell_" .. cell, enabled)
        SetChildShown(W.Battle, "DodgeCellLabel_" .. cell, enabled)
        if enabled then
            if cell == "Center" then
                if dodgeOnly then
                    local d = M.DANGER_COLOR
                    SetChildColor(W.Battle, "DodgeCell_Center", d[1], d[2], d[3], 0.90)
                    SetChildText(W.Battle, "DodgeCellLabel_Center", "!")
                    SetChildColor(W.Battle, "DodgeCellLabel_Center", 1.0, 1.0, 1.0, 0.95)
                elseif parryOnly then
                    -- 쳐내기 전용(전기·전체 공격·2D 수평 베기): 중앙 코어를 금빛 [E]로 강하게 강조
                    SetChildColor(W.Battle, "DodgeCell_Center", 1.00, 0.84, 0.28, 0.98)
                    SetChildText(W.Battle, "DodgeCellLabel_Center", "E")
                    SetChildColor(W.Battle, "DodgeCellLabel_Center", 0.16, 0.10, 0.02, 1.0)
                else
                    local d = M.DANGER_COLOR
                    SetChildColor(W.Battle, "DodgeCell_Center", d[1], d[2], d[3], isDanger and 0.86 or 0.35)
                    SetChildText(W.Battle, "DodgeCellLabel_Center", "E")
                    SetChildColor(W.Battle, "DodgeCellLabel_Center", 1.00, 0.92, 0.56, 0.96)
                end
            else
                if isDanger or parryOnly then
                    local d = M.DANGER_COLOR
                    SetChildColor(W.Battle, "DodgeCell_" .. cell, d[1], d[2], d[3], 0.84)
                    SetChildColor(W.Battle, "DodgeCellLabel_" .. cell, 1.0, 0.72, 0.72, 0.48)
                else
                    -- 안전한 회피 방향 쐐기는 어두운 검/회색 + 밝은 흰 글자로 차분하게 구분
                    SetChildColor(W.Battle, "DodgeCell_" .. cell, 0.22, 0.24, 0.28, 0.90)
                    SetChildColor(W.Battle, "DodgeCellLabel_" .. cell, 0.95, 0.96, 0.98, 1.0)
                end
            end
        end
    end
    SetChildText(W.Battle, "DodgePromptText", promptText or "")
    SetChildColor(W.Battle, "DodgePromptText", 0.94, 0.94, 0.96, 1.0)
    M.ShowDefenseKeyGuide(is3D, element)
end

-- Battle.InputLocked / Battle.InputBlocked2D 이벤트 피드백 표시 (DodgePromptText)
function M.ShowDodgePromptFeedback(msg, isWarning)
    SetChildText(W.Battle, "DodgePromptText", msg or "")
    if isWarning then
        SetChildColor(W.Battle, "DodgePromptText", 1.00, 0.72, 0.28, 1.0)
    else
        SetChildColor(W.Battle, "DodgePromptText", 0.94, 0.94, 0.96, 1.0)
    end
end

-- Battle.BuffChanged 이벤트용 버프 표시 갱신 (buffs: { { id, turns, slotIdx? }, ... })
function M.RefreshBattleBuffs(buffs)
    local tags = {}
    for _, b in ipairs(buffs or {}) do
        local turns = math.floor(b.turns or 0)
        if turns > 0 then
            local member = b.slotIdx and Run.party and Run.party[b.slotIdx] or nil
            local name = member and member.name or nil
            if b.id == "soft_skill" then
                table.insert(tags, string.format("[소프트 스킬] 판정 창 완화 (%d라운드)", turns))
            elseif b.id == "taunt" then
                table.insert(tags, name
                    and string.format("[도발] %s 집중 (%d라운드)", name, turns)
                    or  string.format("[도발] 집중 (%d라운드)", turns))
            elseif b.id == "paladin" then
                table.insert(tags, name
                    and string.format("[강화] %s 성기사 버프 (%d라운드)", name, turns)
                    or  string.format("[강화] 성기사 버프 (%d라운드)", turns))
            elseif b.id == "enemy_blind" then
                table.insert(tags, string.format("[실명] 적 판정 창 완화 (%d라운드)", turns))
            end
        end
    end
    if #tags > 0 then
        SetChildText(W.Battle, "BattleBuffText", table.concat(tags, "   |   "))
        SetChildVisible(W.Battle, "BattleBuffText", true)
    else
        SetChildVisible(W.Battle, "BattleBuffText", false)
    end
    return #tags
end

-- keepKeyGuide: 연타 사이처럼 적 턴이 이어질 때는 키 가이드를 남겨 깜빡이지 않게 한다
function M.HideDodgeGrid(keepKeyGuide)
    SetChildVisible(W.Battle, "DodgeGridPanel", false)
    ResetChildTransform(W.Battle, "DodgeGridPanel")
    SetChildOpacity(W.Battle, "DodgeGridPanel", 1.0)
    ResetChildTransform(W.Battle, "DodgeTimingRing")
    SetChildOpacity(W.Battle, "DodgeTimingRing", 0.0)
    if not keepKeyGuide then M.HideDefenseKeyGuide() end
end

-- 방향 쐐기 컴퍼스 + 수축 타이밍 링 (UI-14).
-- 캐릭터 위가 아닌 하단 중앙 타이밍창 위치(Y=0.70)에 고정 표시하고, 외곽 마름모 링만 타격 순간에 맞춰 수축한다.
M.DODGE_GRID = {
    baseScale  = 0.86,   -- 고정 크기 (시선 흔들림 방지)
    ringFrom   = 1.62,   -- 예고 직후 타이밍 링 배율
    ringTo     = 0.84,   -- 타격 순간 타이밍 링 배율
}

-- screenX/Y는 하위 호환용으로 받되, 위치는 하단 중앙 타이밍창 자리에 고정 유지. t: 0(예고 직후) ~ 1(타격 순간)
function M.SetDodgeGridFocus(screenX, screenY, t)
    local cfg = M.DODGE_GRID
    t = math.max(0.0, math.min(1.0, t or 0.0))
    SetChildRenderOffset(W.Battle, "DodgeGridPanel", 0.0, 0.0)
    local scale = cfg.baseScale
    if t > 0.85 then scale = scale + 0.04 * math.sin((t - 0.85) / 0.15 * math.pi) end
    SetChildRenderScale(W.Battle, "DodgeGridPanel", scale, scale)
    local fadeIn = math.min(1.0, t / 0.12)
    SetChildOpacity(W.Battle, "DodgeGridPanel", 0.35 + 0.65 * fadeIn)

    -- 외곽 마름모 링이 타격 시각(t=1)에 맞춰 컴퍼스 코어로 수축
    local ringScale = cfg.ringFrom + (cfg.ringTo - cfg.ringFrom) * t
    SetChildRenderScale(W.Battle, "DodgeTimingRing", ringScale, ringScale)
    SetChildOpacity(W.Battle, "DodgeTimingRing", 0.30 + 0.70 * t)
    if t > 0.75 then
        SetChildColor(W.Battle, "DodgeTimingRing", 1.00, 0.90, 0.38, 1.0)
    else
        SetChildColor(W.Battle, "DodgeTimingRing", 1.00, 0.46, 0.46, 0.90)
    end
end

-- 회피·쳐내기 성공 순간: 타이밍 링이 닿은 자리에서 링 두 겹과 섬광이 퍼지며 서서히 투명해진다.
-- 격자는 판정 순간 숨으므로 효과는 루트에 따로 있다 (DefenseBurstRing1/2, DefenseBurstCore: 격자와 같은 자리)
M.DEFENSE_BURST = {
    -- 위젯 크기 기준 배율. 1.0 = 타이밍 링 기본 크기, 타격 순간 링은 ringTo(0.84)
    { name = "DefenseBurstRing1", delay = 0.00, dur = 0.42, from = 0.84, to = 1.95, alpha = 1.00 },
    { name = "DefenseBurstRing2", delay = 0.06, dur = 0.52, from = 0.84, to = 1.45, alpha = 0.70 },
    { name = "DefenseBurstCore",  delay = 0.00, dur = 0.30, from = 0.60, to = 1.50, alpha = 0.55 },
}
local DEFENSE_BURST_COLOR = {
    DODGE = { 0.40, 0.95, 0.90 },   -- 판정 문구 색과 같다 (JUDGE_STYLES)
    PARRY = { 1.00, 0.74, 0.30 },
}

local function HideDefenseBurst()
    TimingBurst.t = nil
    for _, b in ipairs(M.DEFENSE_BURST) do
        SetChildOpacity(W.Battle, b.name, 0.0)
        ResetChildTransform(W.Battle, b.name)
    end
end

function TimingBurst.Play(c, dx, dy, k)
    if not (c and W.Battle and W.Battle:IsValid()) then return end
    for _, b in ipairs(M.DEFENSE_BURST) do
        SetChildColor(W.Battle, b.name, c[1], c[2], c[3], 1.0)
    end
    TimingBurst.dx, TimingBurst.dy, TimingBurst.k = dx or 0.0, dy or 0.0, k or 1.0
    TimingBurst.t = 0.0
end

-- result: "DODGE" | "PARRY" (그 밖은 무시)
function M.PlayDefenseBurst(result)
    TimingBurst.Play(DEFENSE_BURST_COLOR[result], 0.0, 0.0, 1.0)
end

local function TickDefenseBurst(dt)
    if not TimingBurst.t then return end
    TimingBurst.t = TimingBurst.t + dt
    local done = true
    for _, b in ipairs(M.DEFENSE_BURST) do
        local u = (TimingBurst.t - b.delay) / b.dur
        if u < 1.0 then done = false end
        u = math.max(0.0, math.min(1.0, u))
        local e = 1.0 - (1.0 - u) ^ 3   -- 처음에 확 퍼지고 끝으로 갈수록 느려진다
        local scale = (b.from + (b.to - b.from) * e) * TimingBurst.k
        SetChildRenderOffset(W.Battle, b.name, TimingBurst.dx, TimingBurst.dy)
        SetChildRenderScale(W.Battle, b.name, scale, scale)
        local a = (TimingBurst.t < b.delay) and 0.0 or b.alpha * (1.0 - u) ^ 1.6   -- 서서히 투명해진다
        SetChildOpacity(W.Battle, b.name, a)
    end
    if done then HideDefenseBurst() end
end

-- ---------------------------------------------------------------- 판정 팝업 · 피해 숫자
local JUDGE_STYLES = {
    PERFECT = { "PERFECT!", 1.00, 0.88, 0.32 },
    GOOD    = { "GOOD",     0.45, 0.80, 1.00 },
    MISS    = { "MISS",     0.62, 0.62, 0.68 },
    DODGE   = { "회피!",    0.40, 0.95, 0.90 },
    PARRY   = { "쳐내기!",  1.00, 0.74, 0.30 },
}

-- grade: "PERFECT" | "GOOD" | "MISS" | "DODGE" | "PARRY" (대소문자 무관)
function M.ShowJudgePopup(grade, duration)
    local st = JUDGE_STYLES[string.upper(grade or "")] or { tostring(grade), 0.95, 0.95, 0.95 }
    SetChildText(W.Battle, "JudgePopupText", st[1])
    SetChildColor(W.Battle, "JudgePopupText", st[2], st[3], st[4], 1.0)
    SetChildShown(W.Battle, "JudgePopupText", true)
    SetChildRenderOffset(W.Battle, "JudgePopupText", 0.0, 8.0)
    SetChildRenderScale(W.Battle, "JudgePopupText", 1.32, 1.32)
    JudgeDuration = duration or 0.9
    JudgeTimer = JudgeDuration
end

local ELEM_ICON_PATHS = {
    fire     = "Content/UI/JRPG/Textures/T_UI_Elem_Fire.png",
    electric = "Content/UI/JRPG/Textures/T_UI_Elem_Electric.png",
    ice      = "Content/UI/JRPG/Textures/T_UI_Elem_Ice.png",
    holy     = "Content/UI/JRPG/Textures/T_UI_Elem_Holy.png",
}

-- #17: 피해 숫자 단계별 배율·체공·위치 표 (normal / big=PERFECT·스킬 / huge=카운터·마무리 일격)
M.DAMAGE_TIERS = {
    normal = { startScale = 1.28, endScale = 1.00, extraDur = 0.00, yShift =  0.0 },
    big    = { startScale = 1.65, endScale = 1.32, extraDur = 0.20, yShift =  0.0 },
    huge   = { startScale = 2.20, endScale = 1.80, extraDur = 0.35, yShift = 30.0 },
}

-- side: "ally" | "enemy", slotIdx: 1~3, isHeal: 회복이면 초록 +숫자, element: "fire"|"electric"|"ice"|"holy"|nil
-- opts: { tier = "normal"|"big"|"huge", tag = "카운터!"|"PERFECT"|"강타!", status = nil }
function M.ShowDamageNumber(side, slotIdx, value, isHeal, duration, element, opts)
    local suffix = string.format("%s%d", (side == "ally") and "Ally" or "Enemy", slotIdx or 1)
    local name = "DamageNum_" .. suffix
    local elemName = "DamageElem_" .. suffix
    local v = math.floor(math.abs(value or 0))
    local tierKey = (not isHeal and opts and opts.tier and M.DAMAGE_TIERS[opts.tier]) and opts.tier or "normal"
    local tierCfg = M.DAMAGE_TIERS[tierKey]
    local isStrong = (tierKey == "big" or tierKey == "huge")
    local baseScale = tierCfg.startScale
    local endScale  = tierCfg.endScale
    SetChildText(W.Battle, name, (isHeal and "+" or "-") .. tostring(v))
    if isHeal then
        SetChildColor(W.Battle, name, 0.40, 0.95, 0.52, 1.0)
    elseif side == "ally" then
        SetChildColor(W.Battle, name, 1.00, 0.65, 0.25, 1.0)
    elseif isStrong then
        SetChildColor(W.Battle, name, 1.00, 0.98, 0.90, 1.0)
    else
        SetChildColor(W.Battle, name, 1.00, 0.88, 0.35, 1.0)
    end
    SetChildShown(W.Battle, name, true)
    SetChildRenderOffset(W.Battle, name, 0.0, 6.0)
    SetChildRenderScale(W.Battle, name, baseScale, baseScale)

    local iconPath = (not isHeal) and element and ELEM_ICON_PATHS[element] or nil
    local ew = W.Battle and W.Battle:IsValid() and W.Battle:Find(elemName)
    if ew then
        if iconPath then
            if ew.SetTexture then ew:SetTexture(iconPath) end
            SetChildShown(W.Battle, elemName, true)
            SetChildRenderOffset(W.Battle, elemName, 0.0, 6.0)
            SetChildRenderScale(W.Battle, elemName, baseScale, baseScale)
        else
            SetChildShown(W.Battle, elemName, false)
        end
    end

    -- P1 #7: 강타 태그 줄("카운터!" / "PERFECT" / "강타!") + 속성 텍스트 태그(아이콘 없을 때만)
    local tagBg, tagTxt, statusTxt = nil, nil, nil
    if side == "enemy" and not isHeal then
        local tagStr = opts and opts.tag
        local statusStr = opts and opts.status
        local tBgName = "DamageTagBg_" .. suffix
        local tTxtName = "DamageTagTxt_" .. suffix
        local sTxtName = "DamageStatusTxt_" .. suffix
        if tagStr and tagStr ~= "" then
            tagBg, tagTxt = tBgName, tTxtName
            SetChildText(W.Battle, tTxtName, tagStr)
            SetChildOpacity(W.Battle, tBgName, 0.92)
            SetChildOpacity(W.Battle, tTxtName, 1.0)
        else
            SetChildOpacity(W.Battle, tBgName, 0.0)
            SetChildOpacity(W.Battle, tTxtName, 0.0)
        end
        if statusStr and statusStr ~= "" then
            statusTxt = sTxtName
            SetChildText(W.Battle, sTxtName, statusStr)
            SetChildOpacity(W.Battle, sTxtName, 1.0)
        else
            SetChildOpacity(W.Battle, sTxtName, 0.0)
        end
        -- 보스 HP 바 오른쪽 끝 최근 피해 숫자 (약 1초)
        if EnemyModeIsBoss and M.Combat09 then
            M.Combat09.bossRecentT = 1.0
            SetChildText(W.Battle, "BossRecentDmgText", "-" .. tostring(v))
            SetChildOpacity(W.Battle, "BossRecentDmgText", 1.0)
        end
    end

    local dur = (duration or 0.8) + (tierCfg.extraDur or 0.0)
    DamageTimers[name] = {
        t = dur, dur = dur,
        elemName = iconPath and elemName or nil,
        baseScale = baseScale, endScale = endScale,
        yShift = tierCfg.yShift or 0.0,
        tagBg = tagBg, tagTxt = tagTxt, statusTxt = statusTxt,
    }
    PlaceDamageNumber(name, DamageTimers[name])
end

-- 남은 시간의 마지막 35% 동안 페이드아웃 (매 프레임 호출)
local function FadeAlpha(t, dur)
    return math.min(1.0, t / math.max(0.01, dur * 0.35))
end

local function EaseOutCubic(t)
    local u = 1.0 - math.max(0.0, math.min(1.0, t))
    return 1.0 - u * u * u
end

-- UI-09 키네틱 모션 상태 (커맨드 슬라이드인 / 활성 영웅 카드 리프트 / 보스 HP 칩 데미지 잔상)
-- 파티 카드는 루트 캔버스에 형제로 놓인 여러 위젯으로 이뤄진다. 배경만 올리면 글자·HP 바·클릭 영역이 제자리에 남으므로 함께 올린다
local PARTY_CARD_PARTS = { "PartyCardBg", "PartyActiveBar", "PartyTargetBorder", "PartyName", "PartyStatus", "PartyHpText", "PartyHpBar", "PartyApGem", "PartyApNum", "PartySunburst", "BtnPartySlot" }
local function SetPartyCardOffset(slotIdx, dy)
    for _, part in ipairs(PARTY_CARD_PARTS) do
        SetChildRenderOffset(W.Battle, part .. slotIdx, 0.0, dy)
    end
    -- AP 칸(PartyApPipOn{p}_{slot})과 초상화(Portrait{slot}_{id})는 이름 끝이 슬롯 번호가 아니라 따로 올린다
    for p = 1, M.PARTY_AP_CELLS do
        SetChildRenderOffset(W.Battle, "PartyApPipOff" .. p .. "_" .. slotIdx, 0.0, dy)
        SetChildRenderOffset(W.Battle, "PartyApPipOn" .. p .. "_" .. slotIdx, 0.0, dy)
    end
    for _, hid in ipairs(PartyData.HERO_PORTRAIT_IDS) do
        SetChildRenderOffset(W.Battle, "Portrait" .. slotIdx .. "_" .. hid, 0.0, dy)
    end
end
local CmdMenuWasVisible = false
local CmdSlideElapsed = 1.0
-- 커맨드 메뉴 붓 자국 등장 (참고: 붓으로 칠해지는 메뉴). 시간은 초
local CMD_ROWS = {
    { btn = "BtnAttack", ribbon = "RibbonBg_Attack", label = "LblAttack",cap = "KeyCap_Attack", capTxt = "KeyCapTxt_Attack", sfx = "Attack" },
    { btn = "BtnSkill",  ribbon = "RibbonBg_Skill",  label = "LblSkill", cap = "KeyCap_Skill", capTxt = "KeyCapTxt_Skill", sfx = "Skill" },
    { btn = "BtnSkill2", ribbon = "RibbonBg_Skill2", label = "LblSkill2",cap = "KeyCap_Skill2", capTxt = "KeyCapTxt_Skill2", sfx = "Skill2" },
    { btn = "BtnItem",   ribbon = "RibbonBg_Item",   label = "LblItem",  cap = "KeyCap_Item", capTxt = "KeyCapTxt_Item", sfx = "Item" },
    { btn = "BtnSwitch", ribbon = "RibbonBg_Switch", label = "LblSwitch",cap = "KeyCap_Switch", capTxt = "KeyCapTxt_Switch", sfx = "Switch" },
}
local CMD_STROKE_SEC = 0.26   -- 붓 띠 한 줄이 끝까지 칠해지는 시간
local CMD_ROW_DELAY  = 0.06   -- 줄마다 늦추는 시간
local CMD_LABEL_SEC  = 0.18   -- 글자가 떠오르는 시간
local CMD_SWASH_SEC  = 0.36   -- 뒤의 큰 붓 자국이 번지는 시간
local CMD_CAP_SEC    = 0.14   -- 키캡이 찍히는 시간
local CMD_RIBBON_SLANT = 16   -- 기울인 붓 띠가 버튼 아래로 내려가는 높이 (디자인 px, 위젯 RibbonBg_* Offsets.W와 같다)
-- 명령을 고르면 그 줄 뒤에서 먹물이 퍼진다 (CmdInkSplash: 루트, 패널 바로 아래 ZOrder 3이라 글자를 가리지 않고 패널이 숨어도 남는다)
local CMD_INK_BURST_SEC = 0.16   -- 먹물이 퍼지는 시간
local CMD_INK_FADE_SEC  = 0.34   -- 퍼진 뒤 사라지는 시간
local CMD_INK_W, CMD_INK_H = 380, 190
local CMD_ROW_OF = { ATTACK = 1, SKILL = 2, SKILL2 = 3, ITEM = 4, SWITCH = 5, BACK = 5 }
local CmdInk = nil               -- { t, row } 재생 중인 먹물
local CMD_DRAW_TOTAL = (#CMD_ROWS - 1) * CMD_ROW_DELAY + CMD_STROKE_SEC * 0.35 + math.max(CMD_STROKE_SEC, CMD_LABEL_SEC)
local CmdRowWidths = nil      -- 줄마다 붓 띠 너비 (디자인 px, 등장 첫 프레임에 잰다: 메뉴마다 버튼 앵커가 바뀐다)
local CmdSwashReplay = true   -- 이번 등장에서 뒤의 큰 붓 자국도 다시 번지게 할지 (메뉴 전환 때는 그대로 둔다)

ReplayCommandDraw = function(withSwash)
    CmdSlideElapsed = 0.0
    CmdRowWidths = nil
    CmdSwashReplay = withSwash and true or false
end

local function EaseOutQuart(t)
    local u = 1.0 - math.max(0.0, math.min(1.0, t))
    return 1.0 - u * u * u * u
end

-- 붓 띠 너비 = 패널 너비 × 버튼 앵커 폭 (패널은 Padding 0, 버튼 Offsets 좌우 0)
local function CommandRowWidths(panel)
    local a1, _, a3 = panel:GetAnchors()
    local panelW = (a3 - a1) * DESIGN_W
    local widths = {}
    for idx, row in ipairs(CMD_ROWS) do
        local b = W.Battle:Find(row.btn)
        local b1, _, b3 = 0.0, 0.0, 1.0
        if b then b1, _, b3 = b:GetAnchors() end
        widths[idx] = (b3 - b1) * panelW
    end
    return widths
end

-- cmd: Battle.TriggerCommand에 들어온 명령 (ATTACK / SKILL / SKILL2 / ITEM / SWITCH / BACK)
function M.PlayCommandInk(cmd)
    local idx = CMD_ROW_OF[cmd]
    if not (idx and W.Battle and W.Battle:IsValid()) then return end
    local panel = W.Battle:Find("CommandPanel")
    local row = CMD_ROWS[idx]
    local btn = W.Battle:Find(row.btn)
    if not (panel and panel.Visible and btn and btn.Visible) then return end
    -- 줄의 화면 위치 = 패널(영웅을 따라다닌다) 안에서 버튼 앵커 위치
    local p1, p2, p3, p4 = panel:GetAnchors()
    local b1, b2, b3 = btn:GetAnchors()
    local pw, ph = (p3 - p1) * DESIGN_W, (p4 - p2) * DESIGN_H
    local rowLeft = p1 * DESIGN_W + b1 * pw
    local rowW = (b3 - b1) * pw
    local x = rowLeft + rowW * 0.32
    local y = p2 * DESIGN_H + b2 * ph + CMD_RIBBON_SLANT * 0.3
    local ink = W.Battle:Find("CmdInkSplash")
    if ink then ink:SetOffsets(x, y, CMD_INK_W, CMD_INK_H) end
    if CmdInk then
        local old = CMD_ROWS[CmdInk.row]
        ResetChildTransform(W.Battle, old.cap)
        ResetChildTransform(W.Battle, old.capTxt)
    end
    CmdInk = { t = 0.0, row = idx }
end

local function TickCommandInk(dt)
    if not CmdInk then return end
    CmdInk.t = CmdInk.t + dt
    local t = CmdInk.t
    local burst = EaseOutQuart(t / CMD_INK_BURST_SEC)
    local s = 0.3 + 0.85 * burst + 0.08 * math.max(0.0, t - CMD_INK_BURST_SEC)   -- 촥 퍼진 뒤에도 조금씩 번진다
    local a = 1.0 - math.max(0.0, math.min(1.0, (t - CMD_INK_BURST_SEC) / CMD_INK_FADE_SEC))
    SetChildRenderScale(W.Battle, "CmdInkSplash", s * 1.08, s)
    SetChildOpacity(W.Battle, "CmdInkSplash", a)
    -- 고른 줄의 키캡도 한 번 크게 찍힌다
    local row = CMD_ROWS[CmdInk.row]
    local pop = 1.0 + 0.3 * (1.0 - EaseOutCubic(t / 0.22))
    SetChildRenderScale(W.Battle, row.cap, pop, pop)
    SetChildRenderScale(W.Battle, row.capTxt, pop, pop)
    if t >= CMD_INK_BURST_SEC + CMD_INK_FADE_SEC then
        SetChildOpacity(W.Battle, "CmdInkSplash", 0.0)
        ResetChildTransform(W.Battle, "CmdInkSplash")
        ResetChildTransform(W.Battle, row.cap)
        ResetChildTransform(W.Battle, row.capTxt)
        CmdInk = nil
    end
end

local function ResetCommandDraw()
    ResetChildTransform(W.Battle, "CommandPanel")
    ResetChildTransform(W.Battle, "CmdBrushSwash")
    SetChildOpacity(W.Battle, "CmdBrushSwash", 1.0)
    for _, row in ipairs(CMD_ROWS) do
        ResetChildTransform(W.Battle, row.btn)
        ResetChildTransform(W.Battle, row.ribbon)
        ResetChildTransform(W.Battle, row.label)
        SetChildOpacity(W.Battle, row.ribbon, 1.0)
        SetChildOpacity(W.Battle, row.label, 1.0)
        ResetChildTransform(W.Battle, row.cap)
        ResetChildTransform(W.Battle, row.capTxt)
        local capA = (CmdCapShown[row.sfx] ~= false) and 1.0 or 0.0
        SetChildOpacity(W.Battle, row.cap, capA)
        SetChildOpacity(W.Battle, row.capTxt, capA)
    end
end
local PartyCardTargetLift = { 0.0, 0.0, 0.0 }
local PartyCardCurLift    = { 0.0, 0.0, 0.0 }
local BossHpTrail     = 1.0
local BossHpTarget    = 1.0
local BossHpHoldTimer = 0.0
local BossHpKey       = nil   -- 지금 바가 보여 주는 적 (선택 대상이 바뀌면 잔상 없이 바로 맞춘다)

function M._SetPartyCardLiftTarget(slotIdx, targetY)
    if slotIdx >= 1 and slotIdx <= 3 then
        PartyCardTargetLift[slotIdx] = targetY or 0.0
    end
end

-- enemyKey: 바가 보여 주는 적 (Battle.enemy 테이블). 다른 적으로 바뀌었으면 피해가 아니므로 잔상을 만들지 않는다
function M._SyncBossHpTrail(hpRatio, enemyKey)
    if enemyKey ~= BossHpKey then
        BossHpKey = enemyKey
        BossHpTrail, BossHpTarget, BossHpHoldTimer = hpRatio, hpRatio, 0.0
        return
    end
    if hpRatio < BossHpTarget - 0.001 then
        BossHpHoldTimer = 0.28
    elseif hpRatio > BossHpTarget + 0.001 then
        BossHpTrail = hpRatio
        BossHpHoldTimer = 0.0
    end
    BossHpTarget = hpRatio
end

local function ResetBattleMotion()
    CmdMenuWasVisible = false
    CmdSlideElapsed = CMD_DRAW_TOTAL
    CmdMenuKey = nil
    CmdInk = nil
    SetChildOpacity(W.Battle, "CmdInkSplash", 0.0)
    ResetChildTransform(W.Battle, "CmdInkSplash")
    ResetCommandDraw()
    for i = 1, 3 do
        PartyCardTargetLift[i] = 0.0
        PartyCardCurLift[i] = 0.0
        for _, part in ipairs(PARTY_CARD_PARTS) do ResetChildTransform(W.Battle, part .. i) end
        SetPartyCardOffset(i, 0.0)   -- AP 칸·초상화 (이름 규칙이 달라 위 목록에 없다)
    end
    BossHpKey = nil
    BossHpTrail = 1.0
    BossHpTarget = 1.0
    BossHpHoldTimer = 0.0
    SetChildTrailColor(W.Battle, "EnemyHpBar", 0.96, 0.86, 0.64, 0.88)
    SetChildTrailPercent(W.Battle, "EnemyHpBar", 0.0)
end

local function TickBattleMotion(dt)
    if not (W.Battle and W.Battle:IsValid()) then return end
    TickCommandInk(dt)

    -- 1. CommandPanel 붓 자국 등장 (표시 전환 시 자동 재생)
    --    줄마다 붓 띠가 왼쪽에서 오른쪽으로 칠해지듯 늘어나고, 글자는 띠가 지나간 뒤 떠오른다. 뒤의 붓 자국은 대각선으로 번진다.
    local cmdPanel = W.Battle:Find("CommandPanel")
    local cmdVis = (cmdPanel ~= nil) and cmdPanel.Visible or false
    if cmdVis and not CmdMenuWasVisible then
        ReplayCommandDraw(true)
    end
    CmdMenuWasVisible = cmdVis
    if cmdVis and CmdSlideElapsed < CMD_DRAW_TOTAL then
        CmdSlideElapsed = CmdSlideElapsed + dt
        local t = CmdSlideElapsed
        if not CmdRowWidths then CmdRowWidths = CommandRowWidths(cmdPanel) end

        if CmdSwashReplay then
            local swashT = EaseOutCubic(t / CMD_SWASH_SEC)
            SetChildOpacity(W.Battle, "CmdBrushSwash", swashT)
            SetChildRenderScale(W.Battle, "CmdBrushSwash", 0.86 + 0.14 * swashT, 0.86 + 0.14 * swashT)
            SetChildRenderOffset(W.Battle, "CmdBrushSwash", -40.0 * (1.0 - swashT), 24.0 * (1.0 - swashT))
        end

        for idx, row in ipairs(CMD_ROWS) do
            local start = (idx - 1) * CMD_ROW_DELAY
            local strokeT = EaseOutQuart((t - start) / CMD_STROKE_SEC)
            local sx = 0.02 + 0.98 * strokeT
            local w = CmdRowWidths and CmdRowWidths[idx] or 0.0
            -- 배율은 가운데 기준이라 왼쪽 끝이 제자리에 있도록 옮긴다
            SetChildRenderScale(W.Battle, row.ribbon, sx, 1.0)
            SetChildRenderOffset(W.Battle, row.ribbon, -(1.0 - sx) * w * 0.5, 0.0)
            SetChildOpacity(W.Battle, row.ribbon, math.min(1.0, math.max(0.0, (t - start) / 0.05)))
            SetChildRenderOffset(W.Battle, row.btn, -16.0 * (1.0 - strokeT), 0.0)

            -- 키캡은 붓이 닿자마자 살짝 크게 찍힌 뒤 제자리로
            local capT = EaseOutCubic((t - start) / CMD_CAP_SEC)
            local capA = (CmdCapShown[row.sfx] ~= false) and capT or 0.0
            local capS = 1.3 - 0.3 * capT
            SetChildOpacity(W.Battle, row.cap, capA)
            SetChildOpacity(W.Battle, row.capTxt, capA)
            if not (CmdInk and CmdInk.row == idx) then   -- 고른 줄의 키캡은 먹물 연출이 크기를 정한다
                SetChildRenderScale(W.Battle, row.cap, capS, capS)
                SetChildRenderScale(W.Battle, row.capTxt, capS, capS)
            end

            local labelT = EaseOutCubic((t - start - CMD_STROKE_SEC * 0.35) / CMD_LABEL_SEC)
            SetChildOpacity(W.Battle, row.label, labelT)
            SetChildRenderOffset(W.Battle, row.label, -12.0 * (1.0 - labelT), 0.0)
        end
        -- 끝난 프레임에 한 번만 제자리로 둔다 (매 프레임 0을 쓰면 다른 코드가 준 오프셋을 덮는다)
        if CmdSlideElapsed >= CMD_DRAW_TOTAL then
            ResetCommandDraw()
        end
    end

    -- 2. 활성 영웅 카드 부드러운 수직 리프트
    local k = math.min(1.0, dt * 14.0)
    for i = 1, 3 do
        local cur = PartyCardCurLift[i]
        local tgt = PartyCardTargetLift[i]
        if math.abs(tgt - cur) > 0.05 then
            cur = cur + (tgt - cur) * k
            PartyCardCurLift[i] = cur
            SetPartyCardOffset(i, cur)
        elseif cur ~= tgt then
            PartyCardCurLift[i] = tgt
            SetPartyCardOffset(i, tgt)
        end
    end

    -- 3. 보스 HP 바 지연 칩 데미지 잔상
    if BossHpHoldTimer > 0.0 then
        BossHpHoldTimer = math.max(0.0, BossHpHoldTimer - dt)
    elseif BossHpTrail > BossHpTarget then
        local speed = math.max(0.18, (BossHpTrail - BossHpTarget) * 3.5)
        BossHpTrail = math.max(BossHpTarget, BossHpTrail - speed * dt)
    else
        BossHpTrail = BossHpTarget
    end
    SetChildTrailPercent(W.Battle, "EnemyHpBar", (BossHpTrail > BossHpTarget + 0.002) and BossHpTrail or 0.0)
end

local DiamondActive = false
local DiamondPressAnim = nil
local DiamondLastPresetIdx = 0

local DIAMOND_KEY_BASE_FONT = 28.0
local DIAMOND_KEY_MAX_SCALE = 2.35
local DIAMOND_KEY_BASE_W    = 130.0
local DIAMOND_KEY_BASE_H    = 48.0
local DIAMOND_PRESS_DUR     = 0.36
local DIAMOND_RING_FADE_DUR = 0.14

-- 캐릭터 주변으로 매번 조금씩 위치를 바꿔 띄울 기준 오프셋 (1920x1080 기준, Anchors 0.5 / 0.48 기준)
local DIAMOND_OFFSET_PRESETS = {
    { -175.0,  -95.0 },  -- 좌상단
    {  175.0,  -95.0 },  -- 우상단
    { -205.0,    5.0 },  -- 좌측
    {  205.0,    5.0 },  -- 우측
    { -145.0,   60.0 },  -- 좌하단
    {  145.0,   60.0 },  -- 우하단
    {    0.0, -120.0 },  -- 상단 중앙
}

local DIAMOND_PRESS_COLORS = {
    PERFECT = { 1.00, 0.94, 0.45 },
    GOOD    = { 0.65, 0.96, 1.00 },
    MISS    = { 1.00, 0.52, 0.52 },
}

local function ResetDiamondVisuals()
    if not (W.Battle and W.Battle:IsValid()) then return end
    local keyTxt = W.Battle:Find("DiamondKeyText")
    if keyTxt then
        pcall(function() keyTxt:SetFontSize(DIAMOND_KEY_BASE_FONT) end)
        pcall(function() keyTxt:SetOffsets(0.0, 0.0, DIAMOND_KEY_BASE_W, DIAMOND_KEY_BASE_H) end)
        pcall(function() keyTxt:SetColor(0.98, 0.99, 1.0, 1.0) end)
        keyTxt.Opacity = 1.0
    end
    SetChildOpacity(W.Battle, "DiamondRingImg", 1.0)
    SetChildOpacity(W.Battle, "DiamondCursorImg", 1.0)
    SetChildOpacity(W.Battle, "DiamondSubText", 1.0)
end

function M.RelocateDiamondTiming(slotIdx)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local panel = W.Battle:Find("DiamondTimingPanel")
    if not panel then return end
    local count = #DIAMOND_OFFSET_PRESETS
    local idx = math.random(1, count)
    if idx == DiamondLastPresetIdx and count > 1 then
        idx = (idx % count) + 1
    end
    DiamondLastPresetIdx = idx
    local base = DIAMOND_OFFSET_PRESETS[idx]
    local slotBiasX = 0.0
    if type(slotIdx) == "number" then
        slotBiasX = (slotIdx - 2) * 35.0
    end
    local ox = math.max(-260.0, math.min(260.0, base[1] + slotBiasX + math.random(-24, 24)))
    local oy = math.max(-145.0, math.min(85.0, base[2] + math.random(-18, 18)))
    pcall(function() panel:SetPosition(ox, oy) end)
end

function M.PlayDiamondKeyPressOut(grade)
    if not (W.Battle and W.Battle:IsValid()) then return end
    if not DiamondActive and not DiamondPressAnim then return end
    DiamondActive = false
    DiamondPressAnim = { elapsed = 0.0, dur = DIAMOND_PRESS_DUR }
    SetChildVisible(W.Battle, "DiamondTimingPanel", true)
    local keyTxt = W.Battle:Find("DiamondKeyText")
    if keyTxt then
        local c = DIAMOND_PRESS_COLORS[grade] or { 0.98, 0.99, 1.0 }
        pcall(function() keyTxt:SetColor(c[1], c[2], c[3], 1.0) end)
        pcall(function() keyTxt:SetFontSize(DIAMOND_KEY_BASE_FONT) end)
        pcall(function() keyTxt:SetOffsets(0.0, 0.0, DIAMOND_KEY_BASE_W, DIAMOND_KEY_BASE_H) end)
        keyTxt.Opacity = 1.0
    end
end

-- 공격 타이밍을 맞추면(PERFECT/GOOD) 회피·쳐내기와 같은 퍼지는 고리가 판정 자리에서 나온다

-- grade: "PERFECT" | "GOOD" (그 밖은 무시), onBar: 가로 타이밍 바로 판정한 공격 (정밀사격 등)
function M.PlayAttackBurst(grade, onBar)
    local c = (grade == "PERFECT" or grade == "GOOD") and TimingBurst[grade] or nil
    if not (c and W.Battle and W.Battle:IsValid()) then return end
    if DiamondActive or DiamondPressAnim then
        local panel = W.Battle:Find("DiamondTimingPanel")
        local ox, oy = 0.0, 0.0
        if panel then ox, oy = panel:GetOffsets() end
        TimingBurst.Play(c, ox, oy + TimingBurst.diamondDy, 240.0 / TimingBurst.ringPx)
    elseif onBar then
        TimingBurst.Play(c, TimingBurst.needleX, TimingBurst.needleDy, TimingBurst.needleK)
    end
end

local function TickDiamondPressAnim(dt)
    if not DiamondPressAnim then return end
    if not (W.Battle and W.Battle:IsValid()) then
        DiamondPressAnim = nil
        return
    end
    DiamondPressAnim.elapsed = DiamondPressAnim.elapsed + dt
    local elapsed = DiamondPressAnim.elapsed
    local dur = DiamondPressAnim.dur
    local t = math.min(1.0, elapsed / math.max(0.01, dur))

    -- 키 텍스트: 부드럽게 커지면서 알파 1 -> 0으로 페이드아웃
    local easeOut = 1.0 - (1.0 - t) * (1.0 - t)
    local scale = 1.0 + (DIAMOND_KEY_MAX_SCALE - 1.0) * easeOut
    local keyTxt = W.Battle:Find("DiamondKeyText")
    if keyTxt then
        pcall(function() keyTxt:SetFontSize(DIAMOND_KEY_BASE_FONT * scale) end)
        pcall(function() keyTxt:SetOffsets(0.0, 0.0, DIAMOND_KEY_BASE_W * scale, DIAMOND_KEY_BASE_H * scale) end)
        keyTxt.Opacity = math.max(0.0, 1.0 - t)
    end

    -- 링·커서·서브텍스트는 빠르게 사라져 눌린 키가 돋보이게 한다
    local ringAlpha = math.max(0.0, 1.0 - elapsed / DIAMOND_RING_FADE_DUR)
    SetChildOpacity(W.Battle, "DiamondRingImg", ringAlpha)
    SetChildOpacity(W.Battle, "DiamondCursorImg", ringAlpha)
    SetChildOpacity(W.Battle, "DiamondSubText", ringAlpha)

    if elapsed >= dur then
        DiamondPressAnim = nil
        ResetDiamondVisuals()
        SetChildVisible(W.Battle, "DiamondTimingPanel", false)
    end
end

local TickMageQte     -- 아래 마법사 키캡 구역에서 채운다 (UI-14)
local TickChargeRing  -- 아래 궁수 차징 링 구역에서 채운다 (UI-14)
-- ---------------------------------------------------------------- 머리 위 HP 바 · 피해 숫자 · 캐릭터 옆 커맨드 (UI-12)
-- 위치는 매 프레임 다시 잡는다. 3D는 액터 머리 위를 화면에 투영하고, 2D(3D 해금 전)는 사이드뷰 유닛 위젯 좌표를 읽는다.
-- 빨강은 회피 격자 전용이라 남은 HP는 진영 색(아군 직업색, 적 중립 회보라)으로, 맞은 잔상은 밝은 금빛으로 그린다.
M.OVERHEAD = {
    headZAlly   = 2.2,    -- 3D: 발밑에서 바까지 높이 (m). 액터 Scale.z를 곱하고, 적 데이터에 overheadZ가 있으면 그 값을 쓴다
    headZEnemy  = 2.4,
    headZBoss   = 3.6,
    lift2DAlly  = 100.0,  -- 2D: 유닛 중심에서 바 바닥까지 (px)
    lift2DEnemy = 80.0,
    lift2DBoss  = 104.0,
    marginX     = 0.03,   -- 머리가 화면 좌우 끝에서 이만큼 안쪽에 없으면 숨긴다 (비율)
    minY        = 0.15,   -- 바가 올라갈 수 있는 위 한계 (비율, 상단 적 HP 바·버프 줄 아래)
    follow      = 20.0,   -- 위치 따라가기 속도 (클수록 바로 붙는다)
    trailHold   = 0.28,   -- 맞은 뒤 잔상이 줄기 시작할 때까지 (초)
    trailColor  = { 1.00, 0.93, 0.70, 0.95 },
    dmgLift     = 26.0,   -- 피해 숫자를 바 위로 띄우는 거리 (px)
}
local OH_W, OH_H, OH_TEXT_RIGHT = 236.0, 30.0, 118.0   -- JRPG_Battle.widget Overhead_* 크기, 바 가운데에서 숫자 오른쪽 끝까지

-- 하단 파티 HUD (PartyCardBg1~3, SharedApPanel): 이 열(x0 오른쪽)에서는 y0 아래로 내려오지 않는다
M.HUD_SAFE = { x0 = 0.595, y0 = 0.735, bottom = 0.92 }

M.COMMAND_FOLLOW = {
    chestZ = 1.3,     -- 3D: 활성 영웅 가슴 높이 (m)
    gap3D  = 170.0,   -- 가슴에서 패널 가장자리까지 (px)
    gap2D  = 110.0,
    dy     = -30.0,   -- 패널 세로 가운데를 가슴보다 이만큼 위로 (px)
    minX   = 0.02, maxX = 0.98,
    minY   = 0.15,
    follow = 12.0,
}

local OH_KEYS = { "Ally1", "Ally2", "Ally3", "Enemy1", "Enemy2", "Enemy3" }
local Overhead = {}     -- key -> { shown, x, y, headX, headY, unit, target, trail, hold }
local DamageHome = {}   -- 피해 숫자 위젯 이름 -> 원래 Anchors/Offsets (따라갈 머리가 없을 때 되돌린다)
local CmdHome = nil     -- CommandPanel 원래 Anchors
local CmdPos = nil      -- 지금 커맨드 패널 왼쪽 위 (px). 패널이 다시 나타나면 nil로 두고 바로 붙인다

local function Is3DBattle()
    return S.HasEvoFeature ~= nil and S.HasEvoFeature("3d") == true
end

local function OverheadUnit(side, idx, Battle)
    if side == "Ally" then return Run.party[idx] end
    local list = Battle.enemies
    if list then return list[idx] end
    return (idx == 1) and Battle.enemy or nil
end

-- 3D 액터 한 점을 디자인 픽셀로. 화면 뒤면 nil
local function ProjectActor(a, z)
    if not (ProjectWorldToScreen and a and a:IsValid()) then return nil end
    local sc = a.Scale
    if sc and sc.z and sc.z > 0 then z = z * sc.z end
    local p = a.Location
    local x, y, ok = ProjectWorldToScreen(FVector(p.x, p.y, p.z + z))
    if not ok then return nil end
    return x * DESIGN_W, y * DESIGN_H
end

-- 2D 사이드뷰 유닛 가운데 (JRPG_Battle2DStage.widget Hero2D_* / Enemy2D_*의 Offsets = 가운데 좌표)
local function Stage2DUnitPos(side, idx)
    local stage = W.Battle2DStage
    if not (stage and stage:IsValid() and stage.Visible) then return nil end
    local w = stage:Find(((side == "Ally") and "Hero2D_" or "Enemy2D_") .. idx)
    if not (w and w.Visible) then return nil end
    local x, y = w:GetOffsets()
    return x, y
end

local function HeadScreenPos(side, idx, unit)
    local cfg = M.OVERHEAD
    local isBoss = unit and unit.isBoss == true
    if Is3DBattle() then
        local a
        if side == "Ally" then
            a = Actors["BattleHero_" .. idx]
        else
            a = (unit and unit.actor) or ((idx == 1) and Actors.BattleEnemy or nil)
        end
        local z = (side == "Ally") and cfg.headZAlly or (isBoss and cfg.headZBoss or cfg.headZEnemy)
        if side ~= "Ally" and unit and unit.overheadZ then z = unit.overheadZ end
        return ProjectActor(a, z)
    end
    local x, y = Stage2DUnitPos(side, idx)
    if not x then return nil end
    local lift = (side == "Ally") and cfg.lift2DAlly or (isBoss and cfg.lift2DBoss or cfg.lift2DEnemy)
    return x, y - lift
end

-- rightX (px)가 파티 HUD 열에 걸치면 HUD 위까지, 아니면 화면 아래 한계까지
local function HudBottomLimit(rightX)
    local hs = M.HUD_SAFE
    if rightX >= hs.x0 * DESIGN_W then return hs.y0 * DESIGN_H end
    return hs.bottom * DESIGN_H
end

local function OverheadAllowed(Battle)
    if not Battle or S.State ~= "BATTLE" then return false end
    if Battle.subState == "INTRO" or HudHidden then return false end
    local P = Present()
    if P and P.IsEvolutionRevealActive and P.IsEvolutionRevealActive() then return false end
    return true
end

-- 매 프레임 표시 상태를 다시 쓴다 (위젯을 새로 만들어도 어긋나지 않게).
-- Overhead_*는 Visibility 3(클릭 통과) 표시 전용이라 Visible 대신 Opacity로 켜고 끈다 (Visible = true는 클릭을 막는다)
local function SetOverheadShown(key, st, shown)
    st.shown = shown
    SetChildShown(W.Battle, "Overhead_" .. key, shown)
    if not shown then
        st.x, st.y, st.headX, st.headY, st.unit = nil, nil, nil, nil, nil
    end
end

local function TickOverheads(dt)
    local cfg = M.OVERHEAD
    local Battle = LastBattleRef
    local allowed = OverheadAllowed(Battle)
    for _, key in ipairs(OH_KEYS) do
        local st = Overhead[key]
        if not st then
            st = {}
            Overhead[key] = st
        end
        local side, idxStr = string.match(key, "^(%a+)(%d)$")
        local idx = tonumber(idxStr)
        local unit = allowed and OverheadUnit(side, idx, Battle) or nil
        local hp = unit and math.max(0, unit.hp or 0) or 0
        local maxHp = unit and math.max(1, unit.maxHp or hp) or 1
        local ratio = math.max(0.0, math.min(1.0, hp / maxHp))

        -- 같은 유닛이 막 쓰러졌으면 잔상이 다 줄 때까지 보여 준다
        local alive = hp > 0 or (st.unit == unit and st.trail ~= nil and st.trail > ratio + 0.002)
        local hx, hy
        if unit and alive then hx, hy = HeadScreenPos(side, idx, unit) end
        if hx and (hx < cfg.marginX * DESIGN_W or hx > (1.0 - cfg.marginX) * DESIGN_W) then hx = nil end

        if not hx then
            SetOverheadShown(key, st, false)
        else
            hy = math.min(hy, HudBottomLimit(hx + OH_TEXT_RIGHT))
            hy = math.max(hy, cfg.minY * DESIGN_H + OH_H)
            local fresh = (st.unit ~= unit) or (not st.x)
            if fresh then
                st.x, st.y = hx, hy
                st.unit, st.target, st.trail, st.hold = unit, ratio, ratio, 0.0
                local c = (side == "Ally") and M.GetHeroColor(unit.id) or M.ENEMY_COLOR
                local barName = "OverheadHpBar_" .. key
                SetChildColor(W.Battle, barName, c[1], c[2], c[3], 1.0)
                local tc = cfg.trailColor
                SetChildTrailColor(W.Battle, barName, tc[1], tc[2], tc[3], tc[4])
            else
                local k = 1.0 - math.exp(-cfg.follow * dt)
                st.x = st.x + (hx - st.x) * k
                st.y = st.y + (hy - st.y) * k
                if ratio < st.target - 0.001 then
                    st.hold = cfg.trailHold
                elseif ratio > st.target + 0.001 then
                    st.trail, st.hold = ratio, 0.0   -- 회복은 잔상 없이 바로
                end
                st.target = ratio
            end
            if st.hold > 0.0 then
                st.hold = math.max(0.0, st.hold - dt)
            elseif st.trail > st.target then
                local speed = math.max(0.18, (st.trail - st.target) * 3.5)
                st.trail = math.max(st.target, st.trail - speed * dt)
            else
                st.trail = st.target
            end

            local panel = W.Battle:Find("Overhead_" .. key)
            if panel then panel:SetOffsets(st.x, st.y, OH_W, OH_H) end
            st.headX, st.headY = st.x, st.y - OH_H
            SetChildPercent(W.Battle, "OverheadHpBar_" .. key, ratio)
            SetChildTrailPercent(W.Battle, "OverheadHpBar_" .. key, (st.trail > ratio + 0.002) and st.trail or 0.0)
            SetChildText(W.Battle, "OverheadHpText_" .. key, tostring(math.floor(hp)))
            SetOverheadShown(key, st, true)
        end
    end
end

-- 피해 숫자를 맞은 유닛의 머리 위 바 위에 붙인다. 머리를 잃으면 마지막 자리에 남고, 한 번도 못 찾았으면 위젯 원래 자리
PlaceDamageNumber = function(name, tm)
    local w = W.Battle and W.Battle:IsValid() and W.Battle:Find(name)
    if not w then return end
    local st = Overhead[string.sub(name, #"DamageNum_" + 1)]
    if st and st.headX then tm.x, tm.y = st.headX, st.headY end
    if not DamageHome[name] then
        local a1, a2, a3, a4 = w:GetAnchors()
        local o1, o2, o3, o4 = w:GetOffsets()
        DamageHome[name] = { a = { a1, a2, a3, a4 }, o = { o1, o2, o3, o4 }, moved = false }
    end
    local home = DamageHome[name]
    if tm.x then
        local ys = tm.yShift or 0.0
        w:SetAnchors(0.0, 0.0, 0.0, 0.0)
        w:SetOffsets(tm.x - 100.0, tm.y - M.OVERHEAD.dmgLift - 52.0 + ys, 200.0, 52.0)
        home.moved = true
        if tm.elemName then
            local ew = W.Battle:Find(tm.elemName)
            if ew then
                ew:SetAnchors(0.0, 0.0, 0.0, 0.0)
                ew:SetOffsets(tm.x + 62.0, tm.y - M.OVERHEAD.dmgLift - 26.0 + ys, 42.0, 42.0)
            end
        end
        if tm.tagBg and tm.tagTxt then
            local bg, tx = W.Battle:Find(tm.tagBg), W.Battle:Find(tm.tagTxt)
            local ty = tm.y - M.OVERHEAD.dmgLift + 10.0 + ys
            if bg then bg:SetAnchors(0.0, 0.0, 0.0, 0.0); bg:SetOffsets(tm.x, ty, 128.0, 28.0) end
            if tx then tx:SetAnchors(0.0, 0.0, 0.0, 0.0); tx:SetOffsets(tm.x, ty, 128.0, 26.0) end
        end
        if tm.statusTxt then
            local stw = W.Battle:Find(tm.statusTxt)
            if stw then
                stw:SetAnchors(0.0, 0.0, 0.0, 0.0)
                stw:SetOffsets(tm.x + 105.0, tm.y - M.OVERHEAD.dmgLift + 10.0 + ys, 90.0, 24.0)
            end
        end
    elseif home.moved then
        w:SetAnchors(home.a[1], home.a[2], home.a[3], home.a[4])
        w:SetOffsets(home.o[1], home.o[2], home.o[3], home.o[4])
        home.moved = false
    end
end

-- 커맨드 메뉴를 행동 중인 영웅 옆 (기본 오른쪽, 자리가 없으면 왼쪽)으로 옮긴다
local function TickCommandFollow(dt)
    local panel = W.Battle:Find("CommandPanel")
    if not panel then return end
    if not CmdHome then
        local a1, a2, a3, a4 = panel:GetAnchors()
        CmdHome = { a1, a2, a3, a4 }
    end
    local Battle = LastBattleRef
    -- B7: 상태별 하단 키 힌트 한 줄 통일 (M.Combat09.KEY_HINTS)
    if Battle and S.State == "BATTLE" then
        local hint = M.Combat09 and M.Combat09.KEY_HINTS and M.Combat09.KEY_HINTS[Battle.subState]
        if hint then
            SetChildText(W.Battle, "SkillMenuHint", hint)
            SetChildOpacity(W.Battle, "SkillMenuHint", 0.92)
        else
            SetChildOpacity(W.Battle, "SkillMenuHint", 0.0)
        end
        M.Combat09.ApplyTargetKeyGuide(Battle.subState)
    else
        SetChildOpacity(W.Battle, "SkillMenuHint", 0.0)
        M.Combat09.ApplyTargetKeyGuide(nil)
    end
    if not (panel.Visible and Battle and S.State == "BATTLE") then
        CmdPos = nil
        return
    end
    local cfg = M.COMMAND_FOLLOW
    local slot = Battle.activeSlot or 1
    local hx, hy, gap
    if Is3DBattle() then
        hx, hy = ProjectActor(Actors["BattleHero_" .. slot], cfg.chestZ)
        gap = cfg.gap3D
    else
        hx, hy = Stage2DUnitPos("Ally", slot)
        gap = cfg.gap2D
    end
    if not hx then return end   -- 영웅을 못 찾으면 지금 자리에 둔다

    local pw = (CmdHome[3] - CmdHome[1]) * DESIGN_W
    local ph = (CmdHome[4] - CmdHome[2]) * DESIGN_H
    local minX, maxX = cfg.minX * DESIGN_W, cfg.maxX * DESIGN_W
    -- P2 #10: 기술 메뉴를 연 동안 카드 묶음을 시전자 오른쪽 손 가까이 사선 배치 + 좌하단 조작 안내 표시
    local isSkillMenu = (Battle.subState == "SKILL_MENU")
    local effGap = isSkillMenu and (gap * 0.72) or gap
    local effDy  = isSkillMenu and (cfg.dy + 18) or cfg.dy
    local left = hx + effGap
    if left + pw > maxX then left = hx - effGap - pw end
    left = math.max(minX, math.min(maxX - pw, left))
    local top = hy + effDy - ph * 0.5
    top = math.max(cfg.minY * DESIGN_H, math.min(HudBottomLimit(left + pw) - ph, top))

    if not CmdPos then
        CmdPos = { left, top }
    else
        local k = 1.0 - math.exp(-cfg.follow * dt)
        CmdPos[1] = CmdPos[1] + (left - CmdPos[1]) * k
        CmdPos[2] = CmdPos[2] + (top - CmdPos[2]) * k
    end
    panel:SetAnchors(CmdPos[1] / DESIGN_W, CmdPos[2] / DESIGN_H,
        (CmdPos[1] + pw) / DESIGN_W, (CmdPos[2] + ph) / DESIGN_H)
end

local function ResetOverheads()
    for _, key in ipairs(OH_KEYS) do
        local st = Overhead[key] or {}
        Overhead[key] = st
        SetOverheadShown(key, st, false)
    end
    for name, home in pairs(DamageHome) do
        local w = home.moved and W.Battle and W.Battle:IsValid() and W.Battle:Find(name)
        if w then
            w:SetAnchors(home.a[1], home.a[2], home.a[3], home.a[4])
            w:SetOffsets(home.o[1], home.o[2], home.o[3], home.o[4])
        end
        home.moved = false
    end
    local panel = CmdHome and W.Battle and W.Battle:IsValid() and W.Battle:Find("CommandPanel")
    if panel then panel:SetAnchors(CmdHome[1], CmdHome[2], CmdHome[3], CmdHome[4]) end
    CmdPos = nil
    LastBattleRef = nil
    if M.Combat09 and M.Combat09.Reset then M.Combat09.Reset() end
end

function M.TickBattleOverlays(dt)
    TickDefenseBurst(dt)
    if TickTurnQueue then TickTurnQueue(dt) end
    if TickMageQte then TickMageQte(dt) end
    if TickChargeRing then TickChargeRing(dt) end
    if JudgeTimer > 0 then
        JudgeTimer = JudgeTimer - dt
        if JudgeTimer <= 0 then
            SetChildOpacity(W.Battle, "JudgePopupText", 0.0)
            ResetChildTransform(W.Battle, "JudgePopupText")
        else
            local elapsed = JudgeDuration - JudgeTimer
            local popT = EaseOutCubic(elapsed / 0.16)
            local scale = 1.32 - 0.32 * popT
            local riseT = EaseOutCubic(elapsed / math.max(0.01, JudgeDuration))
            SetChildRenderScale(W.Battle, "JudgePopupText", scale, scale)
            SetChildRenderOffset(W.Battle, "JudgePopupText", 0.0, 8.0 - 18.0 * riseT)
            SetChildOpacity(W.Battle, "JudgePopupText", FadeAlpha(JudgeTimer, JudgeDuration))
        end
    end
    if W.Battle and W.Battle:IsValid() then
        TickOverheads(dt)
        TickCommandFollow(dt)
    end
    for name, tm in pairs(DamageTimers) do
        PlaceDamageNumber(name, tm)
        tm.t = tm.t - dt
        if tm.t <= 0 then
            SetChildShown(W.Battle, name, false)
            ResetChildTransform(W.Battle, name)
            if tm.elemName then
                SetChildShown(W.Battle, tm.elemName, false)
                ResetChildTransform(W.Battle, tm.elemName)
            end
            if tm.tagBg then SetChildOpacity(W.Battle, tm.tagBg, 0.0) end
            if tm.tagTxt then SetChildOpacity(W.Battle, tm.tagTxt, 0.0) end
            if tm.statusTxt then SetChildOpacity(W.Battle, tm.statusTxt, 0.0) end
            DamageTimers[name] = nil
        else
            local elapsed = tm.dur - tm.t
            local popT = EaseOutCubic(elapsed / 0.15)
            local s0, s1 = tm.baseScale or 1.28, tm.endScale or 1.00
            local scale = s0 - (s0 - s1) * popT
            local riseT = EaseOutCubic(elapsed / math.max(0.01, tm.dur))
            local alpha = FadeAlpha(tm.t, tm.dur)
            local dy = 6.0 - 48.0 * riseT
            SetChildRenderScale(W.Battle, name, scale, scale)
            SetChildRenderOffset(W.Battle, name, 0.0, dy)
            SetChildOpacity(W.Battle, name, alpha)
            if tm.elemName then
                SetChildRenderScale(W.Battle, tm.elemName, scale, scale)
                SetChildRenderOffset(W.Battle, tm.elemName, 0.0, dy)
                SetChildOpacity(W.Battle, tm.elemName, alpha)
            end
            if tm.tagBg then SetChildRenderOffset(W.Battle, tm.tagBg, 0.0, dy); SetChildOpacity(W.Battle, tm.tagBg, alpha * 0.92) end
            if tm.tagTxt then SetChildRenderOffset(W.Battle, tm.tagTxt, 0.0, dy); SetChildOpacity(W.Battle, tm.tagTxt, alpha) end
            if tm.statusTxt then SetChildRenderOffset(W.Battle, tm.statusTxt, 0.0, dy); SetChildOpacity(W.Battle, tm.statusTxt, alpha) end
        end
    end
    if M.Combat09 and M.Combat09.Tick then M.Combat09.Tick(dt) end
    TickBattleMotion(dt)
    TickDiamondPressAnim(dt)
    -- ── 전투 오버레이 틱 완료 ──
end

-- ---------------------------------------------------------------- 직업 기술 UI
-- 바바리안 광폭 연타: count / maxCount, flashAlpha(0~1) = 박자 플래시 밝기
function M.RefreshBarbarianRhythm(active, count, maxCount, flashAlpha)
    SetChildShown(W.Battle, "RhythmCountText", active)
    if not active then
        SetChildShown(W.Battle, "RhythmBeatFlash", false)
        return
    end
    SetChildText(W.Battle, "RhythmCountText",
        string.format("광폭 연타  %d / %d", count or 0, maxCount or 5))
    SetChildOpacity(W.Battle, "RhythmBeatFlash", flashAlpha or 0.0)
end

-- ---------------------------------------------------------------- 궁수 정밀사격 차징 링 (UI-14)
-- 궁수 오른쪽에 도넛 링(ChargeRingPanel)을 띄운다. 12시부터 시계방향으로 차고, 다 차면 최대 차징.
-- 눈금 3개(4시·8시·12시)가 1·2·최대 단계 문턱이다 (차징 1.2초 기준 1/3, 2/3, 끝).
M.ARCHER_RING = {
    chestZ = 1.2,                       -- 궁수 발밑에서 링 높이를 잴 기준 (m)
    offsetX = 160.0, offsetY = -20.0,   -- 그 화면 위치에서 오른쪽으로 (1920x1080 기준 px)
    follow = 14.0,                      -- 카메라가 움직일 때 따라가는 빠르기
    minX = 0.08, maxX = 0.92, minY = 0.12, maxY = 0.78,
    popSec = 0.18, popScale = 0.14,     -- 단계가 오를 때 한 번 튀는 크기
    colors = { [0] = { 0.55, 0.72, 0.58 }, { 0.30, 0.92, 0.42 }, { 0.30, 1.00, 0.70 }, { 1.00, 0.84, 0.30 } },
    labels = { [0] = "차징", "1단계", "2단계", "MAX" },
}
local CHARGE_MULT = { [0] = 2.0, 2.5, 3.5, 5.0 }
local ChargeRing = { active = false, actor = nil, x = nil, y = nil, stage = 0, ratio = 0.0, pop = 0.0, t = 0.0 }

-- stageIdx 0~3, chargeRatio 0~1, mult = 표시 배율(생략 시 기본표), actor = 링을 붙일 궁수 (없으면 화면 가운데 오른쪽)
function M.RefreshArcherCharge(active, stageIdx, chargeRatio, mult, actor)
    local cfg = M.ARCHER_RING
    -- 예전 타이밍 바 차징 표시는 링이 대신한다
    SetChildShown(W.Battle, "ChargeStageText", false)
    SetChildShown(W.Battle, "ChargeBar", false)
    for z = 0, 3 do SetChildShown(W.Battle, "ChargeZone_" .. z, false) end
    SetChildShown(W.Battle, "TimingPrompt", false)

    if not active then
        if ChargeRing.active then
            SetChildVisible(W.Battle, "ChargeRingPanel", false)
            ResetChildTransform(W.Battle, "ChargeRingPanel")
            ResetChildTransform(W.Battle, "ChargeRingGlow")
        end
        ChargeRing.active, ChargeRing.actor, ChargeRing.x, ChargeRing.y = false, nil, nil, nil
        return
    end

    local stage = math.max(0, math.min(3, math.floor(stageIdx or 0)))
    if not ChargeRing.active then
        ChargeRing.active, ChargeRing.stage, ChargeRing.pop, ChargeRing.t = true, stage, 0.0, 0.0
        SetChildVisible(W.Battle, "ChargeRingPanel", true)
    elseif stage > ChargeRing.stage then
        ChargeRing.pop = cfg.popSec
    end
    ChargeRing.stage = stage
    ChargeRing.ratio = math.max(0.0, math.min(1.0, chargeRatio or 0.0))
    if actor then ChargeRing.actor = actor end

    local c = cfg.colors[stage]
    SetChildPercent(W.Battle, "ChargeRing", ChargeRing.ratio)
    SetChildColor(W.Battle, "ChargeRing", c[1], c[2], c[3], 1.0)
    SetChildColor(W.Battle, "ChargeRingGlow", c[1], c[2], c[3], 1.0)
    SetChildText(W.Battle, "ChargeRingMult", string.format("x%.1f", mult or CHARGE_MULT[stage]))
    SetChildText(W.Battle, "ChargeRingLabel", (ChargeRing.ratio <= 0.0) and "SPACE 홀드" or cfg.labels[stage])
    SetChildColor(W.Battle, "ChargeRingLabel", c[1], c[2], c[3], 1.0)
    SetChildColor(W.Battle, "ChargeRingMult", 1.0, stage == 3 and 0.92 or 1.0, stage == 3 and 0.62 or 1.0, 1.0)
    for i = 1, 3 do   -- 지나온 문턱 눈금은 단계 색으로 물든다
        if stage >= i then SetChildColor(W.Battle, "ChargeRingTick" .. i, c[1], c[2], c[3], 1.0)
        else SetChildColor(W.Battle, "ChargeRingTick" .. i, 0.92, 0.96, 0.92, 0.85) end
    end
end

TickChargeRing = function(dt)
    if not ChargeRing.active then return end
    local cfg = M.ARCHER_RING
    local tx, ty = cfg.offsetX, cfg.offsetY
    local a = ChargeRing.actor
    if a and a:IsValid() and ProjectWorldToScreen then
        local p = a.Location
        local x, y, ok = ProjectWorldToScreen(FVector(p.x, p.y, p.z + cfg.chestZ))
        if ok then
            tx = (x - 0.5) * DESIGN_W + cfg.offsetX
            ty = (y - 0.5) * DESIGN_H + cfg.offsetY
        end
    end
    tx = math.max((cfg.minX - 0.5) * DESIGN_W, math.min((cfg.maxX - 0.5) * DESIGN_W, tx))
    ty = math.max((cfg.minY - 0.5) * DESIGN_H, math.min((cfg.maxY - 0.5) * DESIGN_H, ty))
    if not ChargeRing.x then
        ChargeRing.x, ChargeRing.y = tx, ty
    else
        local k = 1.0 - math.exp(-cfg.follow * dt)
        ChargeRing.x = ChargeRing.x + (tx - ChargeRing.x) * k
        ChargeRing.y = ChargeRing.y + (ty - ChargeRing.y) * k
    end
    SetChildRenderOffset(W.Battle, "ChargeRingPanel", ChargeRing.x, ChargeRing.y)

    ChargeRing.t = ChargeRing.t + dt
    ChargeRing.pop = math.max(0.0, ChargeRing.pop - dt)
    local scale = 1.0 + cfg.popScale * EaseOutCubic(ChargeRing.pop / cfg.popSec)
    local glowAlpha, glowScale = 0.10 + 0.25 * ChargeRing.ratio, 1.0
    if ChargeRing.stage >= 3 then   -- 최대 차징: 링이 맥박치고 바깥 빛이 크게 숨쉰다
        local wave = math.sin(ChargeRing.t * 9.0)
        scale = scale + 0.03 * wave
        glowAlpha, glowScale = 0.60 + 0.30 * wave, 1.06 + 0.06 * wave
    end
    SetChildRenderScale(W.Battle, "ChargeRingPanel", scale, scale)
    SetChildOpacity(W.Battle, "ChargeRingGlow", glowAlpha)
    SetChildRenderScale(W.Battle, "ChargeRingGlow", glowScale, glowScale)
end

-- 마법사 주문 캐스팅: keys = { "W", "A", ... }, currentIdx = 다음에 입력할 번호 (#keys + 1 이면 완료)
-- ---------------------------------------------------------------- 마법사 주문 키캡 (UI-14)
-- 키캡 10개를 한 줄로 늘어놓는다. 눌러야 할 키캡은 위로 살짝 올라와 금빛으로, 누른 키캡은 아래로 내려가 검게.
-- 누를 때마다 그 키캡에서 작은 원(T_UI_QteRing)이 퍼진다. 위치·색 변화는 TickMageQte가 부드럽게 따라간다.
M.MAGE_QTE = {
    capCount = 10, capStep = 60,          -- JRPG_Battle.widget QteCap1..10 간격 (52px + 8px)
    lift = -12.0, liftScale = 1.16,       -- 눌러야 할 키캡
    sink = 4.0, sinkScale = 0.94,         -- 누른 키캡
    follow = 18.0,                        -- 목표 위치로 따라가는 빠르기 (클수록 즉시)
    ringSec = 0.32, ringFrom = 0.45, ringTo = 1.5,
    capPending = { 0.96, 0.96, 0.98, 1.00 }, keyPending = { 0.12, 0.13, 0.16, 1.00 },
    capCurrent = { 1.00, 0.95, 0.74, 1.00 }, keyCurrent = { 0.56, 0.34, 0.04, 1.00 },
    capDone    = { 0.15, 0.16, 0.19, 0.92 }, keyDone    = { 0.40, 0.42, 0.46, 0.85 },
}
local QteCaps = {}        -- i → { y, s, ty, ts }
local QteRings = {}       -- 1~3 → 남은 시간 (0이면 쉬는 중)
local QteRingNext = 1
local QteLastIdx, QteSignature = nil, nil
local QteGlowX, QteGlowTX = 0.0, 0.0

function M.ResetMageSequence()
    QteSignature, QteLastIdx, QteCaps = nil, nil, {}
    QteGlowX, QteGlowTX = 0.0, 0.0
    if W.Battle and W.Battle:IsValid() then
        SetChildShown(W.Battle, "QteActiveGlow", false)
        for r = 1, 3 do
            QteRings[r] = 0.0
            SetChildOpacity(W.Battle, "QteRing" .. r, 0.0)
        end
    end
end

local function SpawnQteRing(capIdx)
    local cfg = M.MAGE_QTE
    local r = QteRingNext
    QteRingNext = r % 3 + 1
    QteRings[r] = cfg.ringSec
    SetChildRenderOffset(W.Battle, "QteRing" .. r, (capIdx - 1) * cfg.capStep, 0.0)
    SetChildRenderScale(W.Battle, "QteRing" .. r, cfg.ringFrom, cfg.ringFrom)
    SetChildOpacity(W.Battle, "QteRing" .. r, 1.0)
end

function M.RefreshMageSequence(keys, currentIdx, remainSec, totalSec)
    local cfg = M.MAGE_QTE
    keys = keys or {}
    currentIdx = currentIdx or 1
    -- 예전 글자 표시는 키캡 줄이 대신한다
    SetChildShown(W.Battle, "QteSeqText", false)
    SetChildShown(W.Battle, "QteKeyBg", false)
    SetChildShown(W.Battle, "QteKeyText", false)

    local signature = table.concat(keys, ",")
    if signature ~= QteSignature then   -- 새 주문: 키캡 상태를 처음부터
        QteSignature, QteLastIdx, QteCaps = signature, currentIdx, {}
        QteGlowX, QteGlowTX = 0.0, 0.0
        for r = 1, 3 do QteRings[r] = 0.0; SetChildOpacity(W.Battle, "QteRing" .. r, 0.0) end
    elseif QteLastIdx and currentIdx > QteLastIdx then
        for k = QteLastIdx, math.min(currentIdx - 1, cfg.capCount) do SpawnQteRing(k) end
    end
    QteLastIdx = currentIdx

    local activeValid = (currentIdx >= 1 and currentIdx <= #keys and currentIdx <= cfg.capCount)
    SetChildShown(W.Battle, "QteActiveGlow", activeValid)
    if activeValid then
        QteGlowTX = (currentIdx - 1) * cfg.capStep
    end

    for i = 1, cfg.capCount do
        local key = keys[i]
        SetChildShown(W.Battle, "QteCap" .. i, key ~= nil)
        SetChildShown(W.Battle, "QteCapKey" .. i, key ~= nil)
        if key then
            SetChildText(W.Battle, "QteCapKey" .. i, key)
            local cap, txt, ty, ts
            if i < currentIdx then
                cap, txt, ty, ts = cfg.capDone, cfg.keyDone, cfg.sink, cfg.sinkScale
            elseif i == currentIdx then
                cap, txt, ty, ts = cfg.capCurrent, cfg.keyCurrent, cfg.lift, cfg.liftScale
            else
                cap, txt, ty, ts = cfg.capPending, cfg.keyPending, 0.0, 1.0
            end
            SetChildColor(W.Battle, "QteCap" .. i, cap[1], cap[2], cap[3], cap[4])
            SetChildColor(W.Battle, "QteCapKey" .. i, txt[1], txt[2], txt[3], txt[4])
            local c = QteCaps[i] or { y = 0.0, s = 1.0 }
            c.ty, c.ts = ty, ts
            QteCaps[i] = c
        end
    end

    local remain = math.max(0.0, remainSec or 0.0)
    local ratio = remain / math.max(0.1, totalSec or 3.0)
    SetChildSlider(W.Battle, "QteTimerBar", ratio)
    SetChildShown(W.Battle, "QteGaugeLeftTip", ratio > 0.015)
    SetChildText(W.Battle, "QteTimerText", string.format("%.1f초", remain))
end

-- TickBattleOverlays가 매 프레임 부른다: 키캡 오르내림과 원 이펙트
TickMageQte = function(dt)
    local cfg = M.MAGE_QTE
    local k = math.min(1.0, dt * cfg.follow)
    for i, c in pairs(QteCaps) do
        c.y = c.y + ((c.ty or 0.0) - c.y) * k
        c.s = c.s + ((c.ts or 1.0) - c.s) * k
        SetChildRenderOffset(W.Battle, "QteCap" .. i, 0.0, c.y)
        SetChildRenderScale(W.Battle, "QteCap" .. i, c.s, c.s)
        SetChildRenderOffset(W.Battle, "QteCapKey" .. i, 0.0, c.y)
        SetChildRenderScale(W.Battle, "QteCapKey" .. i, c.s, c.s)
    end
    QteGlowX = QteGlowX + (QteGlowTX - QteGlowX) * k
    local curCap = QteLastIdx and QteCaps[QteLastIdx] or nil
    SetChildRenderOffset(W.Battle, "QteActiveGlow", QteGlowX, (curCap and curCap.y or 0.0))
    for r = 1, 3 do
        local t = QteRings[r] or 0.0
        if t > 0.0 then
            t = math.max(0.0, t - dt)
            QteRings[r] = t
            local p = EaseOutCubic(1.0 - t / cfg.ringSec)
            local s = cfg.ringFrom + (cfg.ringTo - cfg.ringFrom) * p
            SetChildRenderScale(W.Battle, "QteRing" .. r, s, s)
            SetChildOpacity(W.Battle, "QteRing" .. r, (1.0 - p) * 0.95)
        end
    end
end

-- 클레르 옵스큐르 스타일 마름모 시계방향 타이밍 링 (UI-10: 실시간 좌표 보간)
-- progress: 0.0(위 0,-90) -> 0.25(오른쪽 +90,0) -> 0.50(아래 0,+90) -> 0.75(왼쪽 -90,0) -> 0.875(중앙 PERFECT -45,-45) -> 1.0(위)
local DIAMOND_RADIUS = 90.0
local DIAMOND_VERTS = {
    { 0.0,             -DIAMOND_RADIUS }, -- Top (0.00)
    { DIAMOND_RADIUS,  0.0             }, -- Right (0.25)
    { 0.0,             DIAMOND_RADIUS  }, -- Bottom (0.50)
    { -DIAMOND_RADIUS, 0.0             }, -- Left (0.75)
}

function M.RefreshDiamondTiming(visible, progress, keyLabel, subText, slotIdx)
    if not visible then
        M.HideDiamondTiming()
        return
    end

    if not DiamondActive then
        DiamondPressAnim = nil
        ResetDiamondVisuals()
        M.RelocateDiamondTiming(slotIdx)
        DiamondActive = true
    end
    SetChildVisible(W.Battle, "DiamondTimingPanel", true)

    local p = math.max(0.0, math.min(0.9999, progress or 0.0))
    local seg = math.min(3, math.floor(p * 4.0))
    local lt = (p * 4.0) - seg
    local v0 = DIAMOND_VERTS[seg + 1]
    local v1 = DIAMOND_VERTS[((seg + 1) % 4) + 1]
    local cx = v0[1] + (v1[1] - v0[1]) * lt
    local cy = v0[2] + (v1[2] - v0[2]) * lt

    if W.Battle and W.Battle:IsValid() then
        local cursor = W.Battle:Find("DiamondCursorImg")
        if cursor then
            pcall(function() cursor:SetPosition(cx, cy) end)
            if p >= 0.835 and p <= 0.915 then
                pcall(function() cursor:SetColor(1.0, 0.95, 0.55, 1.0) end) -- 황금 PERFECT 코어
            elseif p >= 0.76 and p <= 0.99 then
                pcall(function() cursor:SetColor(1.0, 0.48, 0.48, 1.0) end) -- 빨간 GOOD 구간
            else
                pcall(function() cursor:SetColor(0.50, 0.90, 1.0, 1.0) end)  -- 시계방향 접근 중
            end
        end
    end

    if keyLabel ~= nil then
        SetChildText(W.Battle, "DiamondKeyText", tostring(keyLabel))
    end
    if subText ~= nil then
        SetChildText(W.Battle, "DiamondSubText", tostring(subText))
    end
end

function M.HideDiamondTiming()
    DiamondActive = false
    DiamondPressAnim = nil
    ResetDiamondVisuals()
    SetChildVisible(W.Battle, "DiamondTimingPanel", false)
end

-- 전투 시작 시 1회: 오버레이 상태 초기화 (보스 모드, 턴 순서 RefreshBattle 소유로 복귀)
function M.ResetBattleOverlays()
    M.SetEnemyMode(true)
    TurnOrderExternal = false
    LastEnemies = nil
    for q = 1, M.TURN_QUEUE_SLOTS do
        local c, a = DEFAULT_QUEUE_TXT_COLOR, DEFAULT_QUEUE_ACTIVE_COLOR
        SetChildColor(W.Battle, "TurnQueueTxt" .. q, c[1], c[2], c[3], c[4])
        SetChildColor(W.Battle, "TurnQueueActive" .. q, a[1], a[2], a[3], a[4])
    end
    ResetTurnQueueAnim()
    HideDefenseBurst()
    M.HideDodgeGrid()
    M.HideDiamondTiming()
    M.ResetMageSequence()
    JudgeTimer = 0.0
    SetChildShown(W.Battle, "JudgePopupText", false)
    ResetChildTransform(W.Battle, "JudgePopupText")
    for _, side in ipairs({ "Ally", "Enemy" }) do
        for i = 1, 3 do
            local dName = "DamageNum_" .. side .. i
            SetChildShown(W.Battle, dName, false)
            ResetChildTransform(W.Battle, dName)
        end
    end
    DamageTimers = {}
    ResetOverheads()
    ResetBattleMotion()
    M.RefreshBarbarianRhythm(false)
    M.RefreshArcherCharge(false)
end

-- ============================================================================
-- 안내 오버레이 (JRPG_Notice.widget): 튜토리얼 한 줄 + 진화/합류 배너
-- 시간 제한 표시는 M.TickNotice(dt)를 매 프레임 호출해야 자동으로 닫힌다.
-- ============================================================================

-- textOrKey: Text.TUTORIAL_LINES의 키 또는 직접 문자열, duration 생략/0 = HideTutorial까지 유지
function M.ShowTutorial(textOrKey, duration)
    M.EnsureNoticeAttached()
    local line = Text.TUTORIAL_LINES[textOrKey] or tostring(textOrKey or "")
    SetChildText(W.Notice, "TutorialText", line)
    SetChildVisible(W.Notice, "TutorialPanel", true)
    TutorialTimer = duration or 0.0
end

function M.HideTutorial()
    SetChildVisible(W.Notice, "TutorialPanel", false)
    TutorialTimer = 0.0
end

local function ShowNoticeBanner(data, duration)
    if not data then return false end
    M.EnsureNoticeAttached()
    SetChildText(W.Notice, "NoticeKicker", data.kicker or "")
    SetChildText(W.Notice, "NoticeTitle", data.title or "")
    SetChildText(W.Notice, "NoticeSub", data.sub or "")
    SetChildVisible(W.Notice, "NoticeBannerPanel", true)
    NoticeTimer = duration or 4.0
    return true
end

-- stageNum 1~9 (Text.EVOLUTION_NOTICES)
function M.ShowEvolutionNotice(stageNum, duration)
    return ShowNoticeBanner(Text.EVOLUTION_NOTICES[stageNum], duration)
end

-- heroId: "seunghyun" | "jeonghwan" (Text.JOIN_NOTICES)
function M.ShowJoinNotice(heroId, duration)
    return ShowNoticeBanner(Text.JOIN_NOTICES[heroId], duration)
end

function M.HideNoticeBanner()
    SetChildVisible(W.Notice, "NoticeBannerPanel", false)
    NoticeTimer = 0.0
end

function M.TickNotice(dt)
    if TutorialTimer > 0 then
        TutorialTimer = TutorialTimer - dt
        if TutorialTimer <= 0 then M.HideTutorial() end
    end
    if NoticeTimer > 0 then
        NoticeTimer = NoticeTimer - dt
        if NoticeTimer <= 0 then M.HideNoticeBanner() end
    end
end

-- ============================================================================
-- UI 진화 (Tier 0 / 1 / 2)
--   Tier 0 (Evo.Stage 0)   : 단색 박스, Galmuri11 픽셀 폰트, 초상화 = 직업 대표 색 블록, 장식 숨김
--   Tier 1 (Evo.Stage 1~4) : 패널·초상화 텍스처 복원, 픽셀 폰트 유지, 장식 숨김
--   Tier 2 (Evo.Stage 5~9) : Pretendard + 원래 제목 폰트(CookieRun), 장식 전부 표시
-- 엔진에 Get 계열 바인딩이 없으므로 복원할 원본 텍스처·색은 아래 표에 고정해 둔다.
-- ============================================================================
local FONT_PIXEL = "Content/Fonts/Galmuri11.json"
local FONT_HD    = "Engine/Fonts/Pretendard.json"
local FONT_TITLE = "Engine/Fonts/CookieRun.json"

-- Tier 2에서 FONT_TITLE로 되돌릴 텍스트 (위젯 파일 원본 기준)
local TITLE_FONT_TEXTS = {
    Battle   = { "QteKeyText" },
    Boot     = { "BootEngineTitle" },
    Credits  = { "CreditsHeader" },
    GameOver = { "GameOverTitle" },
    Help     = { "HelpTitle" },
    Result   = { "ResultTitle", "TotalScore", "RankLetter" },
    Title    = { "TitleMain" },
}

-- JRPG_Battle.widget 텍스처 위젯: { 이름, 텍스처, 원본 색(Tier 1·2), Tier 0 단색 }
local BATTLE_SKIN = {}
local function AddSkin(name, tex, orig, flat)
    table.insert(BATTLE_SKIN, { name = name, tex = TEX_DIR .. tex, orig = orig, flat = flat })
end
AddSkin("BossBarFrame",    "T_UI_BossBarFrame.png", { 1, 1, 1, 0.96 }, { 0.08, 0.08, 0.10, 0.90 })
AddSkin("SharedApDiamond", "T_UI_ApDiamond.png",    { 1, 1, 1, 1.00 }, { 0.24, 0.26, 0.32, 1.00 })  -- 흰 숫자가 보이게 어둡게
for p = 1, 5 do
    AddSkin("SharedApPip" .. p .. "_Off", "T_UI_ApPipOff.png", { 1, 1, 1, 0.85 }, { 0.25, 0.26, 0.30, 0.90 })
    AddSkin("SharedApPip" .. p .. "_On",  "T_UI_ApPipOn.png",  { 1, 1, 1, 1.00 }, { 0.95, 0.95, 0.95, 1.00 })
end
for q = 1, M.TURN_QUEUE_SLOTS do
    AddSkin("TurnQueueBg" .. q, "T_UI_TurnPillBg.png", { 1, 1, 1, 0.88 }, { 0.10, 0.11, 0.14, 0.92 })
end
AddSkin("TurnQueueGhostBg", "T_UI_TurnPillActive.png", { 1, 1, 1, 1.00 }, { 0.10, 0.11, 0.14, 0.92 })
AddSkin("TurnQueueFrame", "T_UI_PartyCardActive.png", { 1, 1, 1, 1.00 }, { 0.94, 0.78, 0.34, 0.0 })  -- Tier 0은 숨김 (가는 금색 테두리를 단색으로 못 그린다)
    for i = 1, 3 do
        AddSkin("PartyCardBg" .. i,    "T_UI_PartyCardBg.png",     { 1, 1, 1, 0.95 }, { 0.08, 0.09, 0.12, 0.92 })
        -- 카드 전체를 덮는 강조 이미지라 Tier 0 단색은 옅게 (글자가 묻히지 않게)
        AddSkin("PartyActiveBar" .. i, "T_UI_PartyCardActive.png", { 1, 1, 1, 0.96 }, { 0.94, 0.78, 0.34, 0.22 })
        AddSkin("SwapCardBg" .. i,     "T_UI_PartyCardBg.png",     { 1, 1, 1, 0.95 }, { 0.08, 0.09, 0.12, 0.92 })
        AddSkin("EnemySlot" .. i,      "T_UI_PartyCardBg.png",     { 1, 1, 1, 0.92 }, { 0.08, 0.09, 0.12, 0.92 })
        AddSkin("EnemySelected" .. i,  "T_UI_PartyCardActive.png", { 0.95, 0.87, 0.69, 1.00 }, { 0.94, 0.78, 0.34, 0.25 })
    end
    AddSkin("RibbonBg_Attack", "T_UI_CmdBrushPlateSlant.png", { 1, 1, 1, 0.96 }, { 0.08, 0.09, 0.12, 0.92 })
    AddSkin("RibbonBg_Skill",  "T_UI_CmdBrushPlateSlant.png", { 1, 1, 1, 0.96 }, { 0.08, 0.09, 0.12, 0.92 })
    AddSkin("RibbonBg_Skill2", "T_UI_CmdBrushPlateSlant.png", { 1, 1, 1, 0.96 }, { 0.08, 0.09, 0.12, 0.92 })
    AddSkin("RibbonBg_Switch", "T_UI_CmdBrushPlateSlant.png", { 1, 1, 1, 0.96 }, { 0.08, 0.09, 0.12, 0.92 })
    -- UI-12 초록·검정 브러시 커맨드: Tier 0은 스워시를 숨긴다 (단색 상자 판만 남긴다)
    AddSkin("CmdBrushSwash",   "T_UI_CmdBrushSwash.png", { 1, 1, 1, 0.92 }, { 0, 0, 0, 0 })
    AddSkin("RibbonBg_Item",   "T_UI_CmdBrushPlateSlant.png", { 1, 1, 1, 0.96 }, { 0.08, 0.09, 0.12, 0.92 })
    AddSkin("CmdInkSplash",    "T_UI_CmdInkSplash.png", { 1, 1, 1, 1.00 }, { 0.06, 0.07, 0.08, 0.85 })
    for _, sfx in ipairs({ "Attack", "Skill", "Skill2", "Item", "Switch" }) do
        AddSkin("KeyCap_" .. sfx, "T_UI_KeycapFrame.png", { 1, 1, 1, 0.96 }, { 0.10, 0.11, 0.14, 0.86 })
    end
    -- COMBAT-09 스킬 카드 붓 배경 (Tier 0은 단색 판)
    for _, sfx in ipairs({ "Attack", "Skill", "Skill2" }) do
        AddSkin("CardBg_" .. sfx, "T_UI_SkillCard.png", { 1, 1, 1, 0.97 }, { 0.06, 0.07, 0.09, 0.92 })
    end
    -- COMBAT-09 파티 카드 AP 줄: 파란 마름모 + 9칸 (Tier 0은 단색 칸).
    -- 이 파일은 메인 청크 지역 변수 200개 한도에 닿아 있어 반복 변수를 함수 안에 가둔다
    ;(function()
        for i = 1, 3 do
            AddSkin("PartyApGem" .. i, "T_UI_ApDiamond.png", { 0.25, 0.54, 0.96, 0.98 }, { 0.18, 0.36, 0.70, 1.00 })
            for p = 1, M.PARTY_AP_CELLS do
                AddSkin("PartyApPipOff" .. p .. "_" .. i, "T_UI_ApPipOff.png", { 0.16, 0.20, 0.28, 0.85 }, { 0.16, 0.18, 0.22, 0.90 })
                AddSkin("PartyApPipOn" .. p .. "_" .. i,  "T_UI_ApPipOn.png",  { 0.36, 0.80, 1.00, 1.00 }, { 0.36, 0.80, 1.00, 1.00 })
            end
        end
    end)()
    AddSkin("QteKeyBg",        "T_UI_KeycapFrame.png",   { 1, 1, 1, 0.96 }, { 0.10, 0.11, 0.14, 0.94 })
    for _, cap in ipairs({ "Parry1", "DodgeLR1", "DodgeLR2", "DodgeUD1", "DodgeUD2" }) do
        AddSkin("KeyGuideCap_" .. cap, "T_UI_KeycapFrame.png", { 1, 1, 1, 0.96 }, { 0.10, 0.11, 0.14, 0.86 })
    end

-- Tier 2에서만 보이는 장식 (모두 Visibility 3 표시 전용이라 Opacity로 제어)
local TIER2_DECOR = { "TopLeftCrest" }

-- 비전투 화면(FieldHUD, Dialogue, Title, Pause) 티어별 스타일 테이블
-- 각 항목: { widgetKey, childName, tex = { t0, t1, t2 }, col = { [0]=..., [1]=..., [2]=... } }
-- tex 생략 시 색상만 전환한다 (UBorder/UImage/UButton/UTextBlock 공통 SetColor 지원).
local NON_BATTLE_SKINS = {
    -- JRPG_FieldHUD.widget
    { w = "FieldHUD", name = "ZonePanel",         tex = { "", "", "" },
      col = { [0] = { 0.09, 0.09, 0.10, 0.94 }, [1] = { 0.05, 0.10, 0.17, 0.90 }, [2] = { 0.04, 0.055, 0.08, 0.90 } } },
    { w = "FieldHUD", name = "StatsPanel",        tex = { "", "", "" },
      col = { [0] = { 0.09, 0.09, 0.10, 0.94 }, [1] = { 0.05, 0.10, 0.17, 0.90 }, [2] = { 0.04, 0.055, 0.08, 0.90 } } },
    -- 카드 강조색: Tier 0 흰 회색 / Tier 1 하늘색 / Tier 2 금색
    { w = "FieldHUD", name = "ZoneAccent",
      col = { [0] = { 0.86, 0.86, 0.89, 1.00 }, [1] = { 0.40, 0.85, 1.00, 1.00 }, [2] = { 0.95, 0.78, 0.42, 1.00 } } },
    { w = "FieldHUD", name = "StatsAccent",
      col = { [0] = { 0.86, 0.86, 0.89, 1.00 }, [1] = { 0.40, 0.85, 1.00, 1.00 }, [2] = { 0.95, 0.78, 0.42, 1.00 } } },
    { w = "FieldHUD", name = "ZoneBadge",
      col = { [0] = { 0.86, 0.86, 0.89, 1.00 }, [1] = { 0.40, 0.85, 1.00, 1.00 }, [2] = { 0.95, 0.78, 0.42, 1.00 } } },
    { w = "FieldHUD", name = "ZoneDivider",
      col = { [0] = { 0.86, 0.86, 0.89, 0.35 }, [1] = { 0.40, 0.85, 1.00, 0.45 }, [2] = { 0.95, 0.78, 0.42, 0.45 } } },
    { w = "FieldHUD", name = "TimeChip",
      col = { [0] = { 0.17, 0.17, 0.19, 1.00 }, [1] = { 0.08, 0.17, 0.27, 0.96 }, [2] = { 0.09, 0.11, 0.16, 0.96 } } },
    { w = "FieldHUD", name = "ScoreChip",
      col = { [0] = { 0.17, 0.17, 0.19, 1.00 }, [1] = { 0.08, 0.17, 0.27, 0.96 }, [2] = { 0.09, 0.11, 0.16, 0.96 } } },
    { w = "FieldHUD", name = "TimeLabel",
      col = { [0] = { 0.72, 0.72, 0.75, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.95, 0.78, 0.42, 1.00 } } },
    { w = "FieldHUD", name = "ScoreLabel",
      col = { [0] = { 0.72, 0.72, 0.75, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.95, 0.78, 0.42, 1.00 } } },
    { w = "FieldHUD", name = "EvoKillsText",
      col = { [0] = { 0.86, 0.86, 0.89, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.95, 0.78, 0.42, 1.00 } } },
    { w = "FieldHUD", name = "KeyCap_Help",       tex = { "", TEX_DIR .. "T_UI_KeycapFrame.png", TEX_DIR .. "T_UI_KeycapFrame.png" },
      col = { [0] = { 0.32, 0.32, 0.35, 1.00 }, [1] = { 0.75, 0.92, 1.00, 0.96 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "FieldHUD", name = "KeyCap_BossWarp",   tex = { "", TEX_DIR .. "T_UI_KeycapFrame.png", TEX_DIR .. "T_UI_KeycapFrame.png" },
      col = { [0] = { 0.32, 0.32, 0.35, 1.00 }, [1] = { 0.75, 0.92, 1.00, 0.96 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "FieldHUD", name = "ToastPanel",        tex = { "", TEX_DIR .. "T_UI_BossBarFrame.png", TEX_DIR .. "T_UI_BossBarFrame.png" },
      col = { [0] = { 0.10, 0.10, 0.11, 0.94 }, [1] = { 0.78, 0.90, 1.00, 0.92 }, [2] = { 1.00, 1.00, 1.00, 0.94 } } },
    { w = "FieldHUD", name = "FieldPartyBg",      tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.07, 0.07, 0.08, 0.92 }, [1] = { 0.78, 0.90, 1.00, 0.90 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "FieldHUD", name = "ZoneTitle",
      col = { [0] = { 0.96, 0.96, 0.97, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.95, 0.82, 0.55, 1.00 } } },
    { w = "FieldHUD", name = "FieldPartyHeader",
      col = { [0] = { 0.88, 0.88, 0.90, 1.00 }, [1] = { 0.62, 0.92, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "FieldHUD", name = "ToastText",
      col = { [0] = { 0.90, 0.90, 0.92, 1.00 }, [1] = { 0.70, 0.95, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "FieldHUD", name = "BtnFieldChar1",
      col = { [0] = { 0.15, 0.15, 0.17, 0.94 }, [1] = { 0.10, 0.16, 0.24, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "FieldHUD", name = "BtnFieldChar2",
      col = { [0] = { 0.15, 0.15, 0.17, 0.94 }, [1] = { 0.10, 0.16, 0.24, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "FieldHUD", name = "BtnFieldChar3",
      col = { [0] = { 0.15, 0.15, 0.17, 0.94 }, [1] = { 0.10, 0.16, 0.24, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "FieldHUD", name = "BtnInteract",
      col = { [0] = { 0.18, 0.18, 0.20, 0.94 }, [1] = { 0.12, 0.24, 0.34, 0.94 }, [2] = { 0.11, 0.14, 0.20, 0.92 } } },
    { w = "FieldHUD", name = "BtnHelp",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.16, 0.24, 0.90 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "FieldHUD", name = "BtnBossWarp",
      col = { [0] = { 0.18, 0.18, 0.20, 0.92 }, [1] = { 0.16, 0.18, 0.24, 0.90 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },

    -- JRPG_Dialogue.widget
    { w = "Dialogue", name = "CinemaTopBar",      tex = { "", "", "" },
      col = { [0] = { 0.06, 0.06, 0.07, 0.92 }, [1] = { 0.04, 0.08, 0.13, 0.88 }, [2] = { 0.04, 0.055, 0.08, 0.84 } } },
    { w = "Dialogue", name = "DialogueBox",       tex = { "", TEX_DIR .. "T_UI_OverlayScrim.png", TEX_DIR .. "T_UI_OverlayScrim.png" },
      col = { [0] = { 0.07, 0.07, 0.08, 0.94 }, [1] = { 0.82, 0.92, 1.00, 0.92 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Dialogue", name = "NamePlate",         tex = { "", "", "" },
      col = { [0] = { 0.12, 0.12, 0.13, 0.96 }, [1] = { 0.09, 0.16, 0.24, 0.94 }, [2] = { 0.04, 0.055, 0.08, 0.90 } } },
    { w = "Dialogue", name = "DialogueTopLine",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Dialogue", name = "SceneBanner",
      col = { [0] = { 0.88, 0.88, 0.90, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "Dialogue", name = "SpeakerName",
      col = { [0] = { 0.92, 0.92, 0.94, 1.00 }, [1] = { 0.62, 0.92, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "Dialogue", name = "NextPrompt",
      col = { [0] = { 0.82, 0.82, 0.84, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Dialogue", name = "BtnSkip",
      col = { [0] = { 0.16, 0.16, 0.18, 0.92 }, [1] = { 0.12, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },

    -- JRPG_Title.widget
    { w = "Title",    name = "TitlePanelBg",      tex = { "", TEX_DIR .. "T_UI_CommandBg.png", TEX_DIR .. "T_UI_CommandBg.png" },
      col = { [0] = { 0.07, 0.07, 0.08, 0.92 }, [1] = { 0.82, 0.92, 1.00, 0.92 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Title",    name = "TitleBadgeBg",      tex = { "", "", "" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.88 }, [1] = { 0.06, 0.12, 0.20, 0.86 }, [2] = { 0.04, 0.055, 0.08, 0.90 } } },
    { w = "Title",    name = "TitleGoldBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Title",    name = "TitleKicker",
      col = { [0] = { 0.84, 0.84, 0.86, 1.00 }, [1] = { 0.56, 0.90, 1.00, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Title",    name = "TitleSub",
      col = { [0] = { 0.78, 0.78, 0.80, 1.00 }, [1] = { 0.68, 0.92, 1.00, 1.00 }, [2] = { 0.60, 0.64, 0.70, 1.00 } } },
    { w = "Title",    name = "TitleBestScore",
      col = { [0] = { 0.84, 0.84, 0.86, 1.00 }, [1] = { 0.62, 0.92, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "Title",    name = "BtnNewGame",
      col = { [0] = { 0.18, 0.18, 0.20, 0.94 }, [1] = { 0.12, 0.24, 0.36, 0.94 }, [2] = { 0.11, 0.14, 0.20, 0.92 } } },
    { w = "Title",    name = "BtnContinue",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "Title",    name = "BtnHowToPlay",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "Title",    name = "BtnCredits",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "Title",    name = "BtnQuit",
      col = { [0] = { 0.16, 0.16, 0.18, 0.90 }, [1] = { 0.10, 0.16, 0.24, 0.90 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },

    -- JRPG_Pause.widget
    { w = "Pause",    name = "PauseCard",         tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.95 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Pause",    name = "PauseTopBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Pause",    name = "PauseTitle",
      col = { [0] = { 0.88, 0.88, 0.90, 1.00 }, [1] = { 0.60, 0.92, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "Pause",    name = "BtnResume",
      col = { [0] = { 0.18, 0.18, 0.20, 0.94 }, [1] = { 0.12, 0.24, 0.34, 0.94 }, [2] = { 0.11, 0.14, 0.20, 0.92 } } },
    { w = "Pause",    name = "BtnPauseTitle",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "Pause",    name = "BtnPauseQuit",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.16, 0.24, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "Pause",    name = "BtnPauseSettings",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },
    { w = "Title",    name = "BtnSettings",
      col = { [0] = { 0.15, 0.15, 0.17, 0.92 }, [1] = { 0.10, 0.18, 0.26, 0.92 }, [2] = { 0.08, 0.10, 0.15, 0.90 } } },

    -- JRPG_Settings.widget
    { w = "Settings", name = "SettingsCard",      tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.95 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Settings", name = "SettingsTopBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Settings", name = "SettingsTitle",
      col = { [0] = { 0.88, 0.88, 0.90, 1.00 }, [1] = { 0.60, 0.92, 1.00, 1.00 }, [2] = { 0.95, 0.87, 0.69, 1.00 } } },
    { w = "Settings", name = "BtnSettingsBack",
      col = { [0] = { 0.18, 0.18, 0.20, 0.94 }, [1] = { 0.12, 0.24, 0.34, 0.94 }, [2] = { 0.11, 0.14, 0.20, 0.92 } } },

    -- JRPG_Boot.widget
    { w = "Boot",     name = "TopAccent",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Boot",     name = "BottomAccent",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Boot",     name = "EngineLogo",        tex = { "", TEX_DIR .. "T_UI_RankCrest.png", TEX_DIR .. "T_UI_RankCrest.png" },
      col = { [0] = { 0.24, 0.24, 0.26, 0.90 }, [1] = { 0.72, 0.88, 1.00, 0.92 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },

    -- JRPG_Result.widget
    { w = "Result",   name = "ResultCard",        tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.94 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Result",   name = "ResultGoldTop",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Result",   name = "RankBox",           tex = { "", TEX_DIR .. "T_UI_RankCrest.png", TEX_DIR .. "T_UI_RankCrest.png" },
      col = { [0] = { 0.12, 0.12, 0.14, 0.94 }, [1] = { 0.76, 0.90, 1.00, 0.94 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },

    -- JRPG_GameOver.widget
    { w = "GameOver", name = "GameOverCard",      tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.94 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "GameOver", name = "GameOverBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },

    -- JRPG_Help.widget
    { w = "Help",     name = "HelpCard",          tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.94 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Help",     name = "HelpGoldBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },

    -- JRPG_Credits.widget
    { w = "Credits",  name = "CreditsCard",       tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.94 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Credits",  name = "CreditsBarTop",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Credits",  name = "CreditsBarBot",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },

    -- JRPG_Notice.widget
    { w = "Notice",   name = "TutorialTopBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
    { w = "Notice",   name = "NoticeBannerPanel", tex = { "", TEX_DIR .. "T_UI_PartyCardBg.png", TEX_DIR .. "T_UI_PartyCardBg.png" },
      col = { [0] = { 0.08, 0.08, 0.09, 0.96 }, [1] = { 0.80, 0.90, 1.00, 0.94 }, [2] = { 1.00, 1.00, 1.00, 0.96 } } },
    { w = "Notice",   name = "NoticeTopBar",
      col = { [0] = { 0.42, 0.42, 0.44, 0.90 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } },
}

-- 설정 슬라이더 채움 색 (SetColor = USlider FillColor)
for row = 1, 4 do
    table.insert(NON_BATTLE_SKINS, { w = "Settings", name = "SliderSetting" .. row,
        col = { [0] = { 0.72, 0.72, 0.76, 1.00 }, [1] = { 0.36, 0.78, 0.94, 1.00 }, [2] = { 0.85, 0.73, 0.47, 1.00 } } })
end

local function ApplyNonBattleSkins(tier)
    for _, s in ipairs(NON_BATTLE_SKINS) do
        local root = W[s.w]
        if root and root:IsValid() then
            if s.tex then
                SetChildTexture(root, s.name, s.tex[tier + 1] or "")
            end
            local c = s.col and s.col[tier]
            if c then
                SetChildColor(root, s.name, c[1], c[2], c[3], c[4])
            end
        end
    end
end

function M.StageToUITier(stage)
    stage = math.floor(stage or 0)
    if stage <= 0 then return 0 end
    if stage <= 4 then return 1 end
    return 2
end

function M.GetUITier()
    return CurrentUITier
end

local function ApplyFonts(tier)
    local font = (tier >= 2) and FONT_HD or FONT_PIXEL
    for key, w in pairs(W) do
        if w and w:IsValid() then
            w:SetFontAll(font)
            if tier >= 2 and TITLE_FONT_TEXTS[key] then
                for _, name in ipairs(TITLE_FONT_TEXTS[key]) do
                    SetChildFont(w, name, FONT_TITLE)
                end
            end
        end
    end
end

local function ApplyBattleSkin(tier)
    local root = W.Battle
    if not root or not root:IsValid() then return end
    for _, s in ipairs(BATTLE_SKIN) do
        local c = (tier == 0) and s.flat or s.orig
        SetChildTexture(root, s.name, (tier == 0) and "" or s.tex)
        SetChildColor(root, s.name, c[1], c[2], c[3], c[4])
    end
    -- 명령 띠: 기울인 붓 그림은 버튼 아래로 CMD_RIBBON_SLANT만큼 내려 그린다. Tier 0 단색 상자는 버튼 높이 그대로
    for _, sfx in ipairs({ "Attack", "Skill", "Skill2", "Item", "Switch" }) do
        local rb = root:Find("RibbonBg_" .. sfx)
        if rb then rb:SetOffsets(0, 0, 0, (tier == 0) and 0 or -CMD_RIBBON_SLANT) end
        -- 마우스를 올리면 버튼 크기의 네모가 칠해지는데, 기울인 띠 위에서는 어긋나 보여서 Tier 1+에서는 끈다
        local btn = root:Find("Btn" .. sfx)
        if btn and btn.SetHoveredColor then
            local a = (tier == 0) and 1.0 or 0.0
            btn:SetHoveredColor(0.36, 0.92, 0.52, 0.12 * a)
            btn:SetPressedColor(0.36, 0.92, 0.52, 0.22 * a)
        end
    end
    -- 초상화: Tier 0은 직업 대표 색 단색 블록, Tier 1+는 원래 그림
    for i = 1, 3 do
        for _, hid in ipairs(PartyData.HERO_PORTRAIT_IDS) do
            local name = "Portrait" .. i .. "_" .. hid
            if tier == 0 then
                local c = M.GetHeroColor(hid)
                SetChildTexture(root, name, "")
                SetChildColor(root, name, c[1], c[2], c[3], 1.0)
            else
                SetChildTexture(root, name, TEX_DIR .. "T_PortraitCard_" .. hid .. ".png")   -- 남색 배경을 뺀 카드용 초상화
                SetChildColor(root, name, 1.0, 1.0, 1.0, 1.0)
            end
        end
    end
    for _, name in ipairs(TIER2_DECOR) do
        SetChildShown(root, name, tier >= 2)
    end
end

-- stage: Evo.Stage (0~9). force = true면 같은 티어여도 다시 적용 (위젯을 새로 만든 직후 등)
function M.ApplyUIEvolution(stage, force)
    local tier = M.StageToUITier(stage)
    if tier == CurrentUITier and not force then return tier end
    CurrentUITier = tier
    ApplyFonts(tier)
    ApplyBattleSkin(tier)
    ApplyNonBattleSkins(tier)
    return tier
end

-- 매 프레임 호출해도 되는 동기화: Evo.Stage가 티어 경계를 넘을 때만 실제로 전환
function M.SyncUIEvolution()
    return M.ApplyUIEvolution(GetGameValue("Evo.Stage", 0))
end

-- ============================================================================
-- COMBAT-09 추가 연출 상태 & API (메인 청크 local 한도 보호를 위해 M.Combat09에 집약)
-- ============================================================================
M.Combat09 = {
    CFG = {
        parryDur      = 0.50,   -- P0 #3: 쳐내기 텍스트 표시 시간
        apFloatDur    = 0.70,   -- P0 #3: AP +1 다이아 상승 시간
        apFloatOffsetX = -70.0, -- #20 (영상 12초): 어깨 왼쪽 옆 시작 X 오프셋
        apFloatOffsetY =  40.0, -- #20 (영상 12초): 어깨 왼쪽 옆 시작 Y 오프셋
        apFloatRisePx = 46.0,   -- 위로 떠오르는 픽셀 (약 0.4m 체감)
        apSpendFlash  = 0.22,   -- P0 #3: AP 소모 시 파티 카드 칸 흰색 점멸 시간
        teleFlashDur  = 0.28,   -- P0 #1: 파티클 해금 전 UI 섬광 대체 연출
        splashDur     = 0.90,   -- P1 #8: 중앙 금색 붓 스플래시 시간
        sunburstDur   = 0.45,   -- P2 #12: 내 턴 시작 파티 카드 선버스트 시간
        -- B1: 파티 카드 HP 지연 트레일
        partyTrailDelay    = 0.35,
        partyTrailDur      = 0.40,
        partyTrailDmgStart = { 1.00, 0.96, 0.92, 0.95 },
        partyTrailDmgEnd   = { 0.96, 0.20, 0.16, 0.92 },
        partyTrailHeal     = { 0.24, 0.92, 0.46, 0.92 },
        -- B2: 쳐내기/PERFECT 연속 카운터
        streakDur        = 0.60,
        streakPunchScale = 1.25,
        streakColors     = {
            { 1.00, 0.92, 0.45 }, -- x2 (노랑)
            { 1.00, 0.72, 0.24 }, -- x3 (주황금)
            { 1.00, 0.42, 0.18 }, -- x4 (붉은주황)
            { 0.98, 0.22, 0.52 }, -- x5+ (선홍)
        },
        -- B3: 피격 가장자리 플래시 + 저체력 비네트
        edgeFlashAlpha = 0.55,
        edgeFlashDur   = 0.30,
        lowHpRatio     = 0.30,
        lowHpPulse     = 1.20,
        lowHpMinAlpha  = 0.15,
        lowHpMaxAlpha  = 0.35,
        -- B4: 적 공격 대상 파티 카드 빨간 테두리 맥동
        targetBorderPulse = 0.45,
        targetBorderMin   = 0.35,
        targetBorderMax   = 0.95,
        -- B8: 턴 전환 휩 컷 흰 플래시
        whipFlashAlpha = 0.12,
        whipFlashDur   = 0.15,
    },
    -- B7: 3차 #15 PLAYER_TURN_STATES와 공유하는 아군 턴 상태 목록 + 상태별 하단 한 줄 키 힌트
    PLAYER_TURN_STATES = {
        PLAYER_CHOICE = true, COMMAND = true, SKILL_MENU = true, SKILL_TARGET = true,
        ITEM_MENU = true, PALADIN_TARGET = true, PALADIN_BUFF_TARGET = true,
        SWAP_MENU = true, PLAYER_APPROACH = true, TIMING_INPUT = true,
        SNIPE_CHARGE = true, SNIPE_AIM = true, MAGE_QTE = true, BERSERK_RHYTHM = true,
        PLAYER_ACTION = true, POST_SUPPORT = true,
    },
    KEY_HINTS = {
        PLAYER_CHOICE       = "[1] 공격  [2] 기술  [4] 아이템  [5/Q] 교체  [A/D] 대상",
        SKILL_MENU          = "[1-3] 시전  [Q] 뒤로",
        ITEM_MENU           = "[1-3] 사용  [Q] 뒤로",
        SWAP_MENU           = "[1-3] 교체 선택  [Q] 취소",
        ENEMY_CHARGE        = "적 강공격 예고!  [E] 쳐내기 준비",
    },
    -- 대상 선택 상태는 한 줄 텍스트 대신 방어 키 가이드와 같은 키캡 행(TargetKeyGuide, 화면 좌측 하단)으로 보여 준다
    -- 줄마다 keys = 키캡 글자(최대 3개, 2글자 이상이면 넓은 키캡), label = 행동 이름
    KEY_GUIDES = {
        SKILL_TARGET = {
            { keys = { "A", "D" }, label = "대상 전환" },
            { keys = { "Space" },  label = "확정" },
            { keys = { "Q" },      label = "취소" },
        },
        PALADIN_TARGET = {
            { keys = { "1", "2", "3" }, label = "아군 선택" },
            { keys = { "Q" },           label = "취소" },
        },
    },
    KEY_GUIDE_LAYOUT = { capW = 40, wideCapW = 86, gap = 6, rowH = 58, labelGap = 18, lineMinW = 340, labelW = 240 },
    -- 승리 결과창 (영상 02:00 레퍼런스): 좌상단 제목 → 밑줄 → 부제 → 하단 중앙 통계 줄 → 우하단 계속 키 순서로 등장
    RESULT_ANIM = {
        shadeDur = 0.40,
        titleAt = 0.05, titleDur = 0.35, titleSlidePx = 36.0,
        ruleAt = 0.15, ruleDur = 0.40,
        subAt = 0.25, subDur = 0.30,
        rowAt = 0.35, rowStep = 0.07, rowDur = 0.30, rowRisePx = 14.0,
        contDur = 0.25, contPulse = 1.40, contMinAlpha = 0.70,
    },
    RESULT_ROWS = {
        { "MaxHit", "Time" }, { "Dealt", "Parry" }, { "Taken", "Dodge" }, { "MaxStreak" },
    },
    parryT = 0.0,
    apFloats = {},        -- slot -> { t, dur }
    apSpendFlashes = {},  -- list of { slot, pip, t, dur }
    teleT = 0.0,
    splashT = 0.0, splashDur = 0.90,
    bossRecentT = 0.0,
    sunbursts = {},       -- slot -> { t, dur }
    partyTrails = {},     -- slot -> { key, cur, target, trail, holdT, elapsed, mode }
    streak = 0,
    streakT = 0.0,
    edgeFlashT = 0.0,
    lowHpPhase = 0.0,
    enemyTargetSlots = {},
    targetBorderPhase = 0.0,
    whipFlashT = 0.0,
}

function M.ShowParryCallout(defenderActor, attackerActor)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local w = W.Battle:Find("ParryCalloutText")
    if not w then return end
    local sx, sy = DESIGN_W * 0.44, DESIGN_H * 0.46
    if ProjectWorldToScreen and defenderActor and defenderActor:IsValid() then
        local p = defenderActor.Location
        if attackerActor and attackerActor:IsValid() then
            local a = attackerActor.Location
            p = FVector((p.x + a.x) * 0.5, (p.y + a.y) * 0.5, (p.z + a.z) * 0.5 + 1.35)
        else
            p = FVector(p.x, p.y, p.z + 1.45)
        end
        local rx, ry, ok = ProjectWorldToScreen(p)
        if ok then sx, sy = rx * DESIGN_W, ry * DESIGN_H end
    end
    w:SetAnchors(0.0, 0.0, 0.0, 0.0)
    w:SetOffsets(sx, sy - 24.0, 190.0, 58.0)
    SetChildOpacity(W.Battle, "ParryCalloutText", 1.0)
    SetChildRenderScale(W.Battle, "ParryCalloutText", 1.45, 1.45)
    M.Combat09.parryT = M.Combat09.CFG.parryDur
end

function M.Combat09.IsApPipFlashing(slotIdx, pipIdx)
    for _, fl in ipairs(M.Combat09.apSpendFlashes) do
        if fl.slot == slotIdx and fl.pip == pipIdx then return true end
    end
    return false
end

function M.PlayApFloat(slotIdx, delta, prevAp, curAp)
    if not (W.Battle and W.Battle:IsValid() and slotIdx) then return end
    if delta and delta > 0 then
        local bgName = "ApFloatBg_" .. tostring(slotIdx)
        local txName = "ApFloatTxt_" .. tostring(slotIdx)
        SetChildText(W.Battle, txName, "+" .. tostring(math.floor(delta)))
        SetChildOpacity(W.Battle, bgName, 1.0)
        SetChildOpacity(W.Battle, txName, 1.0)
        M.Combat09.apFloats[slotIdx] = { t = M.Combat09.CFG.apFloatDur, dur = M.Combat09.CFG.apFloatDur }
    elseif delta and delta < 0 and prevAp and curAp then
        for p = curAp + 1, prevAp do
            if p >= 1 and p <= 9 then
                local pipName = string.format("PartyApPipOn%d_%d", p, slotIdx)
                SetChildColor(W.Battle, pipName, 1.0, 1.0, 1.0, 1.0)
                SetChildOpacity(W.Battle, pipName, 1.0)
                table.insert(M.Combat09.apSpendFlashes, { slot = slotIdx, pip = p, t = M.Combat09.CFG.apSpendFlash, dur = M.Combat09.CFG.apSpendFlash })
            end
        end
    end
end

function M.PlayEnemyTelegraphFlash(enemyActor, isHeavy)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local w = W.Battle:Find("EnemyTelegraphFlash")
    if not w then return end
    local sx, sy = DESIGN_W * 0.55, DESIGN_H * 0.36
    if ProjectWorldToScreen and enemyActor and enemyActor:IsValid() then
        local p = enemyActor.Location
        local rx, ry, ok = ProjectWorldToScreen(FVector(p.x, p.y, p.z + 2.1))
        if ok then sx, sy = rx * DESIGN_W, ry * DESIGN_H end
    end
    w:SetAnchors(0.0, 0.0, 0.0, 0.0)
    w:SetOffsets(sx, sy, 115.0, 115.0)
    if isHeavy then SetChildColor(W.Battle, "EnemyTelegraphFlash", 1.0, 0.88, 0.25, 1.0)
    else SetChildColor(W.Battle, "EnemyTelegraphFlash", 1.0, 0.24, 0.16, 1.0) end
    SetChildOpacity(W.Battle, "EnemyTelegraphFlash", 1.0)
    M.Combat09.teleT = M.Combat09.CFG.teleFlashDur
end

function M.ShowSplash(text, duration)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local dur = duration or M.Combat09.CFG.splashDur
    SetChildText(W.Battle, "SplashText", tostring(text or ""))
    SetChildOpacity(W.Battle, "SplashBg", 0.95)
    SetChildOpacity(W.Battle, "SplashText", 1.0)
    SetChildRenderScale(W.Battle, "SplashBg", 1.22, 1.0)
    SetChildRenderScale(W.Battle, "SplashText", 1.28, 1.28)
    M.Combat09.splashT = dur
    M.Combat09.splashDur = dur
end

function M.RefreshSkillTargetPanel(show, skillName, skillDesc, targetName)
    if not (W.Battle and W.Battle:IsValid()) then return end
    if not show then
        SetChildOpacity(W.Battle, "SkillTargetPanel", 0.0)
        return
    end
    SetChildText(W.Battle, "SkillTargetHeader", targetName and ("대상: " .. targetName) or "대상을 선택하세요.")
    SetChildText(W.Battle, "SkillTargetName", tostring(skillName or ""))
    SetChildText(W.Battle, "SkillTargetDesc", M.SkillCard and M.SkillCard.Wrap(skillDesc or "", 28) or tostring(skillDesc or ""))
    SetChildOpacity(W.Battle, "SkillTargetPanel", 1.0)
end

function M.PlayPartySunburst(slotIdx)
    if not (W.Battle and W.Battle:IsValid() and slotIdx and slotIdx >= 1 and slotIdx <= 3) then return end
    local name = "PartySunburst" .. tostring(slotIdx)
    SetChildOpacity(W.Battle, name, 0.92)
    SetChildRenderScale(W.Battle, name, 0.62, 0.62)
    M.Combat09.sunbursts[slotIdx] = { t = M.Combat09.CFG.sunburstDur, dur = M.Combat09.CFG.sunburstDur }
end

function M.ShowBattleResultPanel(stats, elapsedSec, isFinalBoss)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local st = stats or {}
    local sec = math.max(0, math.floor((elapsedSec or 0) + 0.5))
    local mm, ss = math.floor(sec / 60), sec % 60
    -- 라벨(ResultStat_*)은 위젯에 고정, 값(ResultVal_*)은 오른쪽 정렬 숫자. 큰 수는 영상처럼 천 단위 쉼표
    local function Num(v)
        local s = tostring(math.floor(v or 0))
        local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        return (out:gsub("^,", ""))
    end
    SetChildText(W.Battle, "ResultTitle", isFinalBoss and "최종 승리" or "승리")
    SetChildText(W.Battle, "ResultVal_MaxHit", Num(st.maxHit))
    SetChildText(W.Battle, "ResultVal_Dealt",  Num(st.dealt))
    SetChildText(W.Battle, "ResultVal_Taken",  Num(st.taken))
    SetChildText(W.Battle, "ResultVal_Parry",  Num(st.parry))
    SetChildText(W.Battle, "ResultVal_Dodge",  Num(st.dodge))
    SetChildText(W.Battle, "ResultVal_Time",   string.format("%d:%02d", mm, ss))
    SetChildText(W.Battle, "ResultVal_MaxStreak", Num(st.maxStreak))
    M.Combat09.resultT = 0.0
    M.Combat09.resultContT = -1.0
    M.Combat09.resultOn = true
    M.Combat09.ApplyResultAnim()
    SetChildOpacity(W.Battle, "ResultPanel", 1.0)
end

function M.HideBattleResultPanel()
    M.Combat09.resultOn = false
    if not (W.Battle and W.Battle:IsValid()) then return end
    SetChildOpacity(W.Battle, "ResultPanel", 0.0)
end

-- 승리 결과창 등장 연출 (RESULT_ANIM 시간표대로 페이드·슬라이드). resultContT < 0 이면 계속 키는 아직 숨김
function M.Combat09.ApplyResultAnim()
    local C = M.Combat09
    local A = C.RESULT_ANIM
    local t = C.resultT or 0.0
    local function Phase(at, dur) return EaseOutCubic((t - at) / math.max(0.01, dur)) end
    SetChildOpacity(W.Battle, "ResultShade", Phase(0.0, A.shadeDur))
    local ta = Phase(A.titleAt, A.titleDur)
    SetChildOpacity(W.Battle, "ResultTitle", ta)
    SetChildRenderOffset(W.Battle, "ResultTitle", -A.titleSlidePx * (1.0 - ta), 0.0)
    local ra = Phase(A.ruleAt, A.ruleDur)
    SetChildOpacity(W.Battle, "ResultTitleRule", ra)
    SetChildRenderScale(W.Battle, "ResultTitleRule", 0.15 + 0.85 * ra, 1.0)
    SetChildOpacity(W.Battle, "ResultSubTitle", Phase(A.subAt, A.subDur))
    for i, row in ipairs(C.RESULT_ROWS) do
        local a = Phase(A.rowAt + A.rowStep * (i - 1), A.rowDur)
        for _, key in ipairs(row) do
            for _, prefix in ipairs({ "ResultStat_", "ResultVal_" }) do
                SetChildOpacity(W.Battle, prefix .. key, a)
                SetChildRenderOffset(W.Battle, prefix .. key, 0.0, A.rowRisePx * (1.0 - a))
            end
        end
    end
    local ca, capA = 0.0, 0.0
    if (C.resultContT or -1.0) >= 0.0 then
        ca = EaseOutCubic(C.resultContT / math.max(0.01, A.contDur))
        local wave = 0.5 + 0.5 * math.cos(C.resultContT * 2.0 * math.pi / math.max(0.1, A.contPulse))
        capA = ca * (A.contMinAlpha + (1.0 - A.contMinAlpha) * wave)
    end
    SetChildOpacity(W.Battle, "ResultContinueHint", ca)
    SetChildOpacity(W.Battle, "ResultContinueCap", capA)
    SetChildOpacity(W.Battle, "ResultContinueKey", capA)
end

-- 대상 선택 키 가이드: 상태가 바뀔 때만 키캡 행을 다시 배치한다 (nil 또는 표에 없는 상태면 숨김)
function M.Combat09.ApplyTargetKeyGuide(stateKey)
    local C = M.Combat09
    local rows = stateKey and C.KEY_GUIDES[stateKey] or nil
    if C.tkGuideState == stateKey and C.tkGuideShown == (rows ~= nil) then return end
    C.tkGuideState, C.tkGuideShown = stateKey, (rows ~= nil)
    if not (W.Battle and W.Battle:IsValid()) then return end
    if not rows then
        SetChildOpacity(W.Battle, "TargetKeyGuide", 0.0)
        return
    end
    local L = C.KEY_GUIDE_LAYOUT
    for r = 1, 3 do
        local row = rows[r]
        local y = (r - 1) * L.rowH
        local x = 0
        for k = 1, 3 do
            local capName, keyName = "TKGuideCap" .. r .. "_" .. k, "TKGuideKey" .. r .. "_" .. k
            local key = row and row.keys[k]
            if key then
                local w = (#key > 1) and L.wideCapW or L.capW
                local cap, txt = W.Battle:Find(capName), W.Battle:Find(keyName)
                if cap then cap:SetOffsets(x, y, w, 40) end
                if txt then txt:SetOffsets(x, y + 6, w, 32) end
                SetChildText(W.Battle, keyName, key)
                SetChildOpacity(W.Battle, capName, 1.0)
                SetChildOpacity(W.Battle, keyName, 1.0)
                x = x + w + L.gap
            else
                SetChildOpacity(W.Battle, capName, 0.0)
                SetChildOpacity(W.Battle, keyName, 0.0)
            end
        end
        local labelName, lineName = "TKGuideLabel" .. r, "TKGuideLine" .. r
        if row then
            local lx = math.max(0, x - L.gap) + L.labelGap
            local lab, line = W.Battle:Find(labelName), W.Battle:Find(lineName)
            if lab then lab:SetOffsets(lx, y + 4, L.labelW, 40) end
            if line then line:SetOffsets(0, y + 47, math.max(L.lineMinW, lx + L.labelW * 0.6), 2) end
            SetChildText(W.Battle, labelName, row.label)
            SetChildOpacity(W.Battle, labelName, 1.0)
            SetChildOpacity(W.Battle, lineName, 1.0)
        else
            SetChildOpacity(W.Battle, labelName, 0.0)
            SetChildOpacity(W.Battle, lineName, 0.0)
        end
    end
    SetChildOpacity(W.Battle, "TargetKeyGuide", 1.0)
end

-- B1: 파티 카드 HP 지연 트레일 동기화 (피격: 흰->빨강 0.35s 대기 후 0.4s 감소 / 회복: 초록 먼저 차고 본 바 추격)
function M.Combat09.SyncPartyHpTrail(slotIdx, hpRatio, heroKey)
    if not (W.Battle and W.Battle:IsValid() and slotIdx and slotIdx >= 1 and slotIdx <= 3) then return end
    local C = M.Combat09
    local st = C.partyTrails[slotIdx]
    local barName = "PartyHpBar" .. slotIdx
    if not st or st.key ~= heroKey then
        st = { key = heroKey, cur = hpRatio, target = hpRatio, trail = hpRatio, holdT = 0.0, elapsed = 0.0, mode = "none" }
        C.partyTrails[slotIdx] = st
        SetChildSlider(W.Battle, barName, hpRatio)
        SetChildTrailPercent(W.Battle, barName, 0.0)
        return
    end
    if hpRatio < st.target - 0.001 then
        st.trail = math.max(st.trail, st.cur)
        st.cur = hpRatio
        st.target = hpRatio
        st.holdT = C.CFG.partyTrailDelay
        st.elapsed = 0.0
        st.mode = "dmg"
        local c0 = C.CFG.partyTrailDmgStart
        SetChildSlider(W.Battle, barName, hpRatio)
        SetChildTrailColor(W.Battle, barName, c0[1], c0[2], c0[3], c0[4])
        SetChildTrailPercent(W.Battle, barName, st.trail)
    elseif hpRatio > st.target + 0.001 then
        st.trail = hpRatio
        st.target = hpRatio
        st.holdT = 0.0
        st.elapsed = 0.0
        st.mode = "heal"
        local ch = C.CFG.partyTrailHeal
        SetChildTrailColor(W.Battle, barName, ch[1], ch[2], ch[3], ch[4])
        SetChildTrailPercent(W.Battle, barName, st.trail)
        SetChildSlider(W.Battle, barName, st.cur)
    elseif st.mode == "none" then
        st.cur, st.target, st.trail = hpRatio, hpRatio, hpRatio
        SetChildSlider(W.Battle, barName, hpRatio)
        SetChildTrailPercent(W.Battle, barName, 0.0)
    end
end

-- B2: 쳐내기/PERFECT 연속 카운터 갱신
function M.RecordStreak(isSuccess, battleStats)
    local C = M.Combat09
    if isSuccess then
        C.streak = (C.streak or 0) + 1
        if battleStats and C.streak > (battleStats.maxStreak or 0) then
            battleStats.maxStreak = C.streak
        end
        if C.streak >= 2 and W.Battle and W.Battle:IsValid() then
            local cols = C.CFG.streakColors
            local col = cols[math.min(#cols, C.streak - 1)] or cols[1]
            SetChildText(W.Battle, "StreakText", string.format("연속 성공 x%d", C.streak))
            SetChildColor(W.Battle, "StreakText", col[1], col[2], col[3], 1.0)
            SetChildRenderScale(W.Battle, "StreakText", C.CFG.streakPunchScale, C.CFG.streakPunchScale)
            SetChildOpacity(W.Battle, "StreakText", 1.0)
            C.streakT = C.CFG.streakDur
        end
    else
        C.streak = 0
    end
end

-- B3: 아군 피격 가장자리 빨간 플래시
function M.PlayEdgeHitFlash()
    M.Combat09.edgeFlashT = M.Combat09.CFG.edgeFlashDur
end

-- B4: 적 공격 대상 아군 슬롯 표시 (nil/빈 테이블이면 즉시 해제)
function M.SetEnemyTargetSlots(slots)
    local C = M.Combat09
    C.enemyTargetSlots = {}
    if slots then
        for _, s in ipairs(slots) do
            if s and s >= 1 and s <= 3 then C.enemyTargetSlots[s] = true end
        end
    end
    C.targetBorderPhase = 0.0
    if not (W.Battle and W.Battle:IsValid()) then return end
    for i = 1, 3 do
        SetChildOpacity(W.Battle, "PartyTargetBorder" .. i, C.enemyTargetSlots[i] and C.CFG.targetBorderMax or 0.0)
    end
end

-- B8: 턴 전환 휩 컷 짧은 흰 플래시
function M.PlayTurnWhipFlash()
    local C = M.Combat09
    C.whipFlashT = C.CFG.whipFlashDur
    if W.Battle and W.Battle:IsValid() then
        SetChildOpacity(W.Battle, "TurnWhipFlash", C.CFG.whipFlashAlpha)
    end
end

function M.Combat09.Reset()
    M.Combat09.parryT = 0.0
    M.Combat09.apFloats = {}
    M.Combat09.apSpendFlashes = {}
    M.Combat09.teleT = 0.0
    M.Combat09.splashT = 0.0
    M.Combat09.bossRecentT = 0.0
    M.Combat09.sunbursts = {}
    M.Combat09.partyTrails = {}
    M.Combat09.streak = 0
    M.Combat09.streakT = 0.0
    M.Combat09.edgeFlashT = 0.0
    M.Combat09.lowHpPhase = 0.0
    M.Combat09.enemyTargetSlots = {}
    M.Combat09.targetBorderPhase = 0.0
    M.Combat09.whipFlashT = 0.0
    M.Combat09.resultOn = false
    M.Combat09.tkGuideState, M.Combat09.tkGuideShown = nil, false
    if not (W.Battle and W.Battle:IsValid()) then return end
    SetChildOpacity(W.Battle, "TargetKeyGuide", 0.0)
    SetChildOpacity(W.Battle, "ParryCalloutText", 0.0)
    SetChildOpacity(W.Battle, "EnemyTelegraphFlash", 0.0)
    SetChildOpacity(W.Battle, "SplashBg", 0.0)
    SetChildOpacity(W.Battle, "SplashText", 0.0)
    SetChildOpacity(W.Battle, "SkillTargetPanel", 0.0)
    SetChildOpacity(W.Battle, "SkillMenuHint", 0.0)
    SetChildOpacity(W.Battle, "BossRecentDmgText", 0.0)
    SetChildOpacity(W.Battle, "ResultPanel", 0.0)
    SetChildOpacity(W.Battle, "StreakText", 0.0)
    SetChildOpacity(W.Battle, "TurnWhipFlash", 0.0)
    for _, side in ipairs({ "T", "B", "L", "R" }) do
        SetChildOpacity(W.Battle, "EdgeFlash_" .. side, 0.0)
    end
    for i = 1, 3 do
        SetChildOpacity(W.Battle, "ApFloatBg_" .. i, 0.0)
        SetChildOpacity(W.Battle, "ApFloatTxt_" .. i, 0.0)
        SetChildOpacity(W.Battle, "PartySunburst" .. i, 0.0)
        SetChildOpacity(W.Battle, "PartyTargetBorder" .. i, 0.0)
        SetChildTrailPercent(W.Battle, "PartyHpBar" .. i, 0.0)
        SetChildOpacity(W.Battle, "DamageTagBg_Enemy" .. i, 0.0)
        SetChildOpacity(W.Battle, "DamageTagTxt_Enemy" .. i, 0.0)
        SetChildOpacity(W.Battle, "DamageStatusTxt_Enemy" .. i, 0.0)
    end
end

function M.Combat09.Tick(dt)
    if not (W.Battle and W.Battle:IsValid()) then return end
    local C = M.Combat09
    -- 1) 쳐내기 텍스트 팝
    if C.parryT > 0 then
        C.parryT = C.parryT - dt
        if C.parryT <= 0 then
            SetChildOpacity(W.Battle, "ParryCalloutText", 0.0)
        else
            local u = 1.0 - C.parryT / C.CFG.parryDur
            local sc = 1.45 - 0.35 * EaseOutCubic(math.min(1.0, u / 0.25))
            SetChildRenderScale(W.Battle, "ParryCalloutText", sc, sc)
            SetChildRenderOffset(W.Battle, "ParryCalloutText", 0.0, -24.0 * u)
            SetChildOpacity(W.Battle, "ParryCalloutText", FadeAlpha(C.parryT, C.CFG.parryDur))
        end
    end
    -- 2) AP +1 다이아 플로팅
    for slot, st in pairs(C.apFloats) do
        st.t = st.t - dt
        local bgName, txName = "ApFloatBg_" .. slot, "ApFloatTxt_" .. slot
        if st.t <= 0 then
            SetChildOpacity(W.Battle, bgName, 0.0)
            SetChildOpacity(W.Battle, txName, 0.0)
            C.apFloats[slot] = nil
        else
            local oh = Overhead["Ally" .. slot]
            local sx = (oh and oh.headX) or (DESIGN_W * (0.22 + slot * 0.08))
            local sy = (oh and oh.headY) or (DESIGN_H * 0.42)
            local u = 1.0 - st.t / st.dur
            local fx = sx + (C.CFG.apFloatOffsetX or -70.0)
            local fy = sy + (C.CFG.apFloatOffsetY or 40.0) - C.CFG.apFloatRisePx * EaseOutCubic(u)
            local a = FadeAlpha(st.t, st.dur)
            local wb, wt = W.Battle:Find(bgName), W.Battle:Find(txName)
            if wb then wb:SetAnchors(0, 0, 0, 0); wb:SetOffsets(fx, fy, 38.0, 38.0) end
            if wt then wt:SetAnchors(0, 0, 0, 0); wt:SetOffsets(fx, fy, 48.0, 30.0) end
            SetChildOpacity(W.Battle, bgName, a)
            SetChildOpacity(W.Battle, txName, a)
        end
    end
    -- 3) AP 소모 시 파티 카드 칸 흰색 점멸 후 소등 (Visibility 3 유지, RenderOpacity만 조작)
    for i = #C.apSpendFlashes, 1, -1 do
        local fl = C.apSpendFlashes[i]
        fl.t = fl.t - dt
        local pipName = string.format("PartyApPipOn%d_%d", fl.pip, fl.slot)
        if fl.t <= 0 then
            SetChildColor(W.Battle, pipName, 0.36, 0.80, 1.00, 1.0)
            SetChildOpacity(W.Battle, pipName, 0.0)
            table.remove(C.apSpendFlashes, i)
        else
            SetChildOpacity(W.Battle, pipName, math.max(0.0, fl.t / fl.dur))
        end
    end
    -- 4) 파티클 미해금 시 적 공격 예고 UI 섬광
    if C.teleT > 0 then
        C.teleT = C.teleT - dt
        if C.teleT <= 0 then
            SetChildOpacity(W.Battle, "EnemyTelegraphFlash", 0.0)
        else
            local u = 1.0 - C.teleT / C.CFG.teleFlashDur
            local sc = 0.65 + 0.85 * EaseOutCubic(u)
            SetChildRenderScale(W.Battle, "EnemyTelegraphFlash", sc, sc)
            SetChildOpacity(W.Battle, "EnemyTelegraphFlash", 1.0 - u)
        end
    end
    -- 5) 중앙 금색 붓 스플래시
    if C.splashT > 0 then
        C.splashT = C.splashT - dt
        if C.splashT <= 0 then
            SetChildOpacity(W.Battle, "SplashBg", 0.0)
            SetChildOpacity(W.Battle, "SplashText", 0.0)
        else
            local u = 1.0 - C.splashT / math.max(0.01, C.splashDur)
            local pop = EaseOutCubic(math.min(1.0, u / 0.22))
            local sc = 1.28 - 0.28 * pop
            local a = FadeAlpha(C.splashT, C.splashDur)
            SetChildRenderScale(W.Battle, "SplashBg", 0.85 + 0.25 * pop, 1.0)
            SetChildRenderScale(W.Battle, "SplashText", sc, sc)
            SetChildOpacity(W.Battle, "SplashBg", a * 0.94)
            SetChildOpacity(W.Battle, "SplashText", a)
        end
    end
    -- 6) 보스 HP 바 우측 최근 피해 숫자
    if C.bossRecentT > 0 then
        C.bossRecentT = C.bossRecentT - dt
        if C.bossRecentT <= 0 then
            SetChildOpacity(W.Battle, "BossRecentDmgText", 0.0)
        else
            SetChildOpacity(W.Battle, "BossRecentDmgText", FadeAlpha(C.bossRecentT, 1.0))
        end
    end
    -- 7) 내 턴 시작 파티 카드 선버스트
    for slot, sb in pairs(C.sunbursts) do
        sb.t = sb.t - dt
        local name = "PartySunburst" .. slot
        if sb.t <= 0 then
            SetChildOpacity(W.Battle, name, 0.0)
            C.sunbursts[slot] = nil
        else
            local u = 1.0 - sb.t / sb.dur
            local sc = 0.62 + 0.68 * EaseOutCubic(u)
            SetChildRenderScale(W.Battle, name, sc, sc)
            SetChildOpacity(W.Battle, name, (1.0 - u) * 0.92)
        end
    end
    -- 8) B1: 파티 카드 HP 지연 트레일 (피격 감소 / 회복 추격)
    for slot = 1, 3 do
        local st = C.partyTrails[slot]
        if st and st.mode ~= "none" then
            local barName = "PartyHpBar" .. slot
            local dur = math.max(0.05, C.CFG.partyTrailDur)
            if st.mode == "dmg" then
                if st.holdT > 0.0 then
                    st.holdT = math.max(0.0, st.holdT - dt)
                    local u = 1.0 - st.holdT / math.max(0.01, C.CFG.partyTrailDelay)
                    local c0, c1 = C.CFG.partyTrailDmgStart, C.CFG.partyTrailDmgEnd
                    SetChildTrailColor(W.Battle, barName,
                        c0[1] + (c1[1] - c0[1]) * u,
                        c0[2] + (c1[2] - c0[2]) * u,
                        c0[3] + (c1[3] - c0[3]) * u,
                        c0[4] + (c1[4] - c0[4]) * u)
                    SetChildTrailPercent(W.Battle, barName, st.trail)
                else
                    st.elapsed = st.elapsed + dt
                    local u = math.min(1.0, st.elapsed / dur)
                    local v = st.trail + (st.target - st.trail) * EaseOutCubic(u)
                    if u >= 1.0 or v <= st.target + 0.002 then
                        st.trail = st.target
                        st.mode = "none"
                        SetChildTrailPercent(W.Battle, barName, 0.0)
                    else
                        SetChildTrailPercent(W.Battle, barName, v)
                    end
                end
            elseif st.mode == "heal" then
                st.elapsed = st.elapsed + dt
                local u = math.min(1.0, st.elapsed / dur)
                local v = st.cur + (st.target - st.cur) * EaseOutCubic(u)
                if u >= 1.0 or v >= st.target - 0.002 then
                    st.cur = st.target
                    st.trail = st.target
                    st.mode = "none"
                    SetChildSlider(W.Battle, barName, st.target)
                    SetChildTrailPercent(W.Battle, barName, 0.0)
                else
                    SetChildSlider(W.Battle, barName, v)
                    SetChildTrailPercent(W.Battle, barName, st.trail)
                end
            end
        end
    end
    -- 9) B2: 연속 쳐내기 카운터 스케일 펀치 & 페이드
    if C.streakT > 0 then
        C.streakT = C.streakT - dt
        if C.streakT <= 0 then
            SetChildOpacity(W.Battle, "StreakText", 0.0)
        else
            local u = 1.0 - C.streakT / math.max(0.01, C.CFG.streakDur)
            local sc = C.CFG.streakPunchScale - (C.CFG.streakPunchScale - 1.0) * EaseOutCubic(math.min(1.0, u / 0.30))
            SetChildRenderScale(W.Battle, "StreakText", sc, sc)
            SetChildOpacity(W.Battle, "StreakText", FadeAlpha(C.streakT, C.CFG.streakDur))
        end
    end
    -- 10) B3: 피격 화면 가장자리 플래시 + 저체력 비네트 맥동
    local hitAlpha = 0.0
    if C.edgeFlashT > 0 then
        C.edgeFlashT = math.max(0.0, C.edgeFlashT - dt)
        hitAlpha = C.CFG.edgeFlashAlpha * (C.edgeFlashT / math.max(0.01, C.CFG.edgeFlashDur))
    end
    local lowAlpha = 0.0
    local B = LastBattleRef
    if S.State == "BATTLE" and B and B.subState ~= "VICTORY" and B.subState ~= "DEFEAT" then
        local active = Run.party[B.activeSlot or 1]
        if active and active.hp > 0 and (active.hp / math.max(1, active.maxHp)) <= C.CFG.lowHpRatio then
            C.lowHpPhase = C.lowHpPhase + dt
            local wave = 0.5 + 0.5 * math.sin(C.lowHpPhase * (2.0 * math.pi / math.max(0.1, C.CFG.lowHpPulse)))
            lowAlpha = C.CFG.lowHpMinAlpha + (C.CFG.lowHpMaxAlpha - C.CFG.lowHpMinAlpha) * wave
        else
            C.lowHpPhase = 0.0
        end
    end
    local edgeAlpha = math.max(hitAlpha, lowAlpha)
    for _, side in ipairs({ "T", "B", "L", "R" }) do
        SetChildOpacity(W.Battle, "EdgeFlash_" .. side, edgeAlpha)
    end
    -- 11) B4: 적 공격 대상 아군 파티 카드 빨간 테두리 맥동
    local hasTarget = false
    for i = 1, 3 do if C.enemyTargetSlots[i] then hasTarget = true; break end end
    if hasTarget then
        C.targetBorderPhase = C.targetBorderPhase + dt
        local wave = 0.5 + 0.5 * math.sin(C.targetBorderPhase * (2.0 * math.pi / math.max(0.1, C.CFG.targetBorderPulse)))
        local ba = C.CFG.targetBorderMin + (C.CFG.targetBorderMax - C.CFG.targetBorderMin) * wave
        for i = 1, 3 do
            SetChildOpacity(W.Battle, "PartyTargetBorder" .. i, C.enemyTargetSlots[i] and ba or 0.0)
        end
    end
    -- 12) B8: 턴 전환 휩 컷 짧은 흰 플래시
    if C.whipFlashT > 0 then
        C.whipFlashT = math.max(0.0, C.whipFlashT - dt)
        local wa = C.CFG.whipFlashAlpha * (C.whipFlashT / math.max(0.01, C.CFG.whipFlashDur))
        SetChildOpacity(W.Battle, "TurnWhipFlash", wa)
    end
    -- 13) 승리 결과창 등장 + 입력 대기(VICTORY_INPUT_LOCK_SEC)가 끝나면 우하단 계속 키를 띄워 맥동
    if C.resultOn then
        C.resultT = (C.resultT or 0.0) + dt
        local B = LastBattleRef
        if (C.resultContT or -1.0) < 0.0 then
            if B and B.subState == "VICTORY" and (B.stateTimer or 0) <= 0 then C.resultContT = 0.0 end
        else
            C.resultContT = C.resultContT + dt
        end
        C.ApplyResultAnim()
    end
end

return M
