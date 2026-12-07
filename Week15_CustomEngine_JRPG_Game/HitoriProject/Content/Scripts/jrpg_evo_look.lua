-- ============================================================================
-- jrpg_evo_look.lua — 머티리얼 겉모습 (담당: B)
-- ============================================================================
-- 진화 1단계 "텍스처", 6단계 "빛" 토글 + 동작 표현용 색(깜빡임·회색)을 한 곳에서 칠한다.
-- 모두 같은 메시 머티리얼 인스턴스를 건드리므로 따로 쓰면 서로 덮어쓴다. 그래서 여기서 합쳐서 쓴다.
--
--   빛 꺼짐 (Light 기능 전, 보스 6 예외 제외): 머티리얼을 Unlit으로 → 조명·노멀 맵 없이 색 그대로 보인다.
--     빛을 얻으면 원래 머티리얼 설정(대부분 Lit)으로 돌아간다. 노멀 맵은 Lit에서만 쓰이므로 같이 켜진다.
--
--   텍스처 꺼짐 (Texture 기능 전, 보스 예외 제외):
--     BaseColor 텍스처를 흰 텍스처로 바꾸고, 원래 색 × 텍스처 평균색으로 칠한다 → 같은 물체가 평균색 단색으로 보인다.
--   최종 색 = (텍스처 켜짐 ? 원래 색 : 원래 색 × 평균색) × Tint     (Gray면 회색 단색)
--
--   Look.InitScene()              씬 시작 때 한 번 (디렉터가 부른다). 레벨의 메시를 찾고 지금 단계로 칠한다
--   Look.Refresh(actor)           이 액터만 다시 칠한다 (런타임에 만든 액터도 처음 부르면 자동으로 찾는다)
--   Look.SetTint(actor, r, g, b)  색에 곱할 값. 1,1,1이 원래. 1보다 크면 밝게 (피격 깜빡임)
--   Look.SetGray(actor, on)       쓰러짐 회색
--   Look.RefreshAll()             전부 다시 칠한다 (단계가 바뀌면 자동)
--   Look.AddComponent(actor, comp)        실행 중에 붙인 컴포넌트도 칠하기 대상에 넣는다
--   Look.SetColor(actor, comp, r, g, b)   그 컴포넌트의 원래 색을 바꾼다 (직업 색)
--   Look.RescanComponent(actor, comp)     메시를 바꾼 컴포넌트의 슬롯을 새로 읽는다
--   Look.RescanActor(actor)               액터 전체를 새로 읽는다 (컴포넌트를 한꺼번에 붙인 뒤)
-- ============================================================================

local Evo = require("jrpg_evolution")

local Look = {}

Look.GrayColor = { 0.42, 0.42, 0.42 }
local White = "WhiteTexture"
local TexParam, ColorParam = "BaseColorTexture", "BaseColor"

local Actors = {}   -- UUID → { Actor, Slots = { { Comp, Slot, Tex, Color, Avg, Written } }, Tint, Gray }

local function ScanComponent(comp, slots)
    for slot = 0, comp:GetNumMaterials() - 1 do
        local tex = comp:GetMaterialTexture(slot, TexParam)
        if tex == nil or tex == "" then
            -- 씬에 인스턴스로 적힌 머티리얼(프로토타입 씬)은 색 텍스처 칸이 비어 있어 셰이더가 검정으로 읽는다 → 흰 텍스처로 채운다
            pcall(comp.SetMaterialTexture, comp, slot, TexParam, White)
            tex = nil
        end
        if tex == White then tex = nil end
        local r, g, b, a = comp:GetMaterialVector(slot, ColorParam)
        local avg = tex and GetTextureAverageColor(tex) or nil
        table.insert(slots, {
            Comp = comp, Slot = slot, Tex = tex,
            Color = { r, g, b, a },
            Avg = avg or { 1, 1, 1, 1 },
        })
    end
end

local function ScanActor(actor)
    local slots = {}
    for _, name in ipairs(actor:GetComponentNames()) do
        local comp = actor:GetComponent(name)
        if comp then ScanComponent(comp, slots) end
    end
    return slots
end

local function Entry(actor)
    local key = actor.UUID
    local e = Actors[key]
    if not e or not e.Actor:IsValid() then
        e = { Actor = actor, Slots = ScanActor(actor), Tint = { 1, 1, 1 }, Gray = false }
        Actors[key] = e
    end
    return e
end

local function Paint(e)
    if not e.Actor:IsValid() then return end
    local texOn = (Evo.HasFor(e.Actor, "Texture") or e.ForceTex == true) and not e.Gray
    local lit = Evo.HasFor(e.Actor, "Light")
    local t = e.Tint
    for _, s in ipairs(e.Slots) do
        if s.Comp:IsValid() then
            local tex = s.Tex and (texOn and s.Tex or White) or nil
            local c = s.Color
            local r, g, b
            if e.Gray then
                r, g, b = Look.GrayColor[1], Look.GrayColor[2], Look.GrayColor[3]
            elseif texOn or not s.Tex then
                r, g, b = c[1], c[2], c[3]
            else
                r, g, b = c[1] * s.Avg[1], c[2] * s.Avg[2], c[3] * s.Avg[3]
            end
            r, g, b = r * t[1], g * t[2], b * t[3]
            -- 바뀐 것만 쓴다 (안 바뀐 슬롯은 머티리얼 인스턴스를 만들지 않는다)
            local key = string.format("%s|%.4f|%.4f|%.4f|%s", tostring(tex), r, g, b, tostring(lit))
            local original = string.format("%s|%.4f|%.4f|%.4f|true", tostring(s.Tex), c[1], c[2], c[3])
            if key ~= (s.Written or original) then
                if tex then s.Comp:SetMaterialTexture(s.Slot, TexParam, tex) end
                s.Comp:SetMaterialVector(s.Slot, ColorParam, r, g, b, c[4])
                -- true = Unlit 강제, nil = 원래 머티리얼 설정
                s.Comp:SetMaterialUnlit(s.Slot, (not lit) or nil)
                s.Written = key
            end
        end
    end
end

function Look.Refresh(actor)
    if actor and actor:IsValid() then Paint(Entry(actor)) end
end

function Look.RefreshAll()
    for _, e in pairs(Actors) do Paint(e) end
end

function Look.SetTint(actor, r, g, b)
    if not (actor and actor:IsValid()) then return end
    local e = Entry(actor)
    e.Tint = { r or 1, g or r or 1, b or r or 1 }
    Paint(e)
end

-- 지금 색조 (등록 안 된 액터는 1,1,1)
function Look.GetTint(actor)
    local e = actor and actor:IsValid() and Actors[actor.UUID]
    if not e then return 1, 1, 1 end
    return e.Tint[1], e.Tint[2], e.Tint[3]
end

function Look.SetGray(actor, on)
    if not (actor and actor:IsValid()) then return end
    local e = Entry(actor)
    e.Gray = on and true or false
    Paint(e)
end

-- 진화 1단계(Texture) 스윕 연출용: 전역 단계를 올리기 전에 액터별로 텍스처를 먼저 켠다
function Look.SetForceTexture(actor, on)
    if not (actor and actor:IsValid()) then return end
    local e = Entry(actor)
    e.ForceTex = on and true or nil
    Paint(e)
end

function Look.ClearForceTexture()
    for _, e in pairs(Actors) do
        if e.ForceTex then
            e.ForceTex = nil
            Paint(e)
        end
    end
end

-- 실행 중에 붙인 컴포넌트(AddStaticMeshComponent)를 이 액터 칠하기 대상에 넣는다. 이미 있으면 그대로
function Look.AddComponent(actor, comp)
    if not (actor and actor:IsValid() and comp and comp:IsValid()) then return end
    local e = Entry(actor)
    for _, s in ipairs(e.Slots) do
        if s.Comp:IsValid() and s.Comp.Name == comp.Name then return end
    end
    ScanComponent(comp, e.Slots)
    Paint(e)
end

-- 이 액터를 처음부터 다시 읽고 칠한다 (실행 중에 컴포넌트를 한꺼번에 많이 붙인 뒤 한 번만. EVO-09 아레나)
function Look.RescanActor(actor)
    if not (actor and actor:IsValid()) then return end
    Actors[actor.UUID] = nil
    Paint(Entry(actor))
end

-- 메시를 바꾼 컴포넌트(SkeletalMesh 교체)의 슬롯을 지우고 새 메시로 다시 읽는다. 슬롯 수·텍스처가 달라지기 때문
function Look.RescanComponent(actor, comp)
    if not (actor and actor:IsValid() and comp and comp:IsValid()) then return end
    local e = Entry(actor)
    for i = #e.Slots, 1, -1 do
        local s = e.Slots[i]
        if not s.Comp:IsValid() or s.Comp.Name == comp.Name then table.remove(e.Slots, i) end
    end
    ScanComponent(comp, e.Slots)
    Paint(e)
end

-- 이 컴포넌트의 원래 색을 바꾼다 (직업 색 등). 텍스처 꺼짐·Tint·회색은 이 색 위에 그대로 얹힌다
function Look.SetColor(actor, comp, r, g, b)
    if not (actor and actor:IsValid() and comp and comp:IsValid()) then return end
    local e = Entry(actor)
    for _, s in ipairs(e.Slots) do
        if s.Comp:IsValid() and s.Comp.Name == comp.Name then
            s.Color = { r, g, b, s.Color[4] or 1 }
            s.Written = "dirty"   -- 원래 색이 바뀌었으니 다음 Paint에서 꼭 다시 쓴다
        end
    end
    Paint(e)
end

function Look.InitScene()
    local textured = 0
    for _, actor in ipairs(GetAllActors()) do
        local e = Entry(actor)
        for _, s in ipairs(e.Slots) do if s.Tex then textured = textured + 1 end end
    end
    local total = 0
    for _, e in pairs(Actors) do total = total + #e.Slots end
    print(string.format("[Evo] material slots: %d (textured %d)", total, textured))
    Look.RefreshAll()
    Evo.AddApplier(Look.RefreshAll)
end

return Look
