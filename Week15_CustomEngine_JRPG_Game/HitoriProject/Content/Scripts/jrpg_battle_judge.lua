-- 실시간 연타 판정 & 5칸 회피 격자 + 쳐내기 엔진 (소유: A)
-- 기획서 5.5 / 5.6 / 5.7 규약 구현:
--   - 공격 데이터의 시간표(timeMs)와 BattleClock으로 판정 (애니메이션 시점과 독립)
--   - 회피: A(LEFT) / D(RIGHT) / W(UP, 3D~) / S(DOWN, 3D~) — 기본 ±150ms
--   - 쳐내기: E (방향 무관) — 기본 ±70ms, 성공 시 반격 + AP +1
--   - 입력 우선순위: 같은 프레임에 E와 방향키가 함께 들어오면 E(쳐내기) 우선
--   - 연타 방지: 판정 창 밖에서 회피/쳐내기를 누르면 300ms 동안 입력 잠금
--   - 2D 단계(스테이지 1~2): allowVertical=false 로 W/S 회피 차단

local BattleClock = require("jrpg_battle_clock")
local PartyData   = require("jrpg_data_party")

local M = {}

-- 판정 창·타임스톱 수치의 원본은 jrpg_data_party.lua JUDGE_CONFIG 하나다 (jrpg_fx.lua 히트스톱도 같은 표를 읽는다).
-- 여기에는 그 표에 없는 판정기 전용 값만 두고, 나머지는 표를 그대로 덮어쓴다.
M.DEFAULT_CONFIG = {
    minWarnLeadMs     = 500.0,   -- 빨간 칸 예고 최소 0.5초
    postSequenceMs    = 320.0,   -- 마지막 타격 종료 후 시퀀스 마무리 대기
}
for k, v in pairs(PartyData.JUDGE_CONFIG or {}) do M.DEFAULT_CONFIG[k] = v end

M.CELL_PRESETS = {
    SINGLE     = { CENTER = true },
    HORIZONTAL = { LEFT = true, CENTER = true, RIGHT = true },
    VERTICAL   = { UP = true, CENTER = true, DOWN = true },
    ALL_CELLS  = { UP = true, DOWN = true, LEFT = true, CENTER = true, RIGHT = true },
}

M.KEY_TO_CELL = {
    A = "LEFT",
    D = "RIGHT",
    W = "UP",
    S = "DOWN",
}

-- 프리셋 문자열 또는 칸 배열({"LEFT","CENTER"})을 룩업 셋으로 정규화
function M.NormalizeCells(cellsSpec)
    if type(cellsSpec) == "string" then
        local preset = M.CELL_PRESETS[cellsSpec]
        if preset then
            local copy = {}
            for k, v in pairs(preset) do copy[k] = v end
            return copy
        end
    elseif type(cellsSpec) == "table" then
        local set = {}
        for k, v in pairs(cellsSpec) do
            if type(k) == "number" and type(v) == "string" then
                set[v] = true
            elseif type(k) == "string" and v then
                set[k] = true
            end
        end
        return set
    end
    return { CENTER = true }
end

-- 기본 공격 1회 타이밍 판정 (ms 오프셋 기준)
function M.JudgeAttackOffset(offsetMs, windowMult, cfg)
    cfg = cfg or M.DEFAULT_CONFIG
    local mult = windowMult or 1.0
    local absOff = math.abs(offsetMs)
    local perfHalf = BattleClock.ClampHalfWindowMs(cfg.attackPerfectMs * mult)
    local goodHalf = BattleClock.ClampHalfWindowMs(cfg.attackGoodMs * mult)

    if absOff <= perfHalf then
        return "PERFECT", 1.5, 1
    elseif absOff <= goodHalf then
        return "GOOD", 1.2, 0
    end
    return "MISS", 1.0, 0
end

-- 적 패턴 시퀀스(1~N연타) 실행기 생성
-- params = {
--   pattern        = { id, name, warnLeadMs, hits = { { timeMs, cells, dmgMult, telegraph, element }, ... } },
--   enemyAtk       = number,
--   targetSlots    = { 1 } or { 1, 2, 3 },
--   allowVertical  = boolean (3D 해금 여부; 스테이지 1~2는 false),
--   allowElement   = boolean (파티클 해금 또는 보스 예외; false면 불/전기를 속성 없음으로 다룬다),
--   dodgeMult      = number (탱커 1.5 * 소프트스킬 1.3 * 실명 1.2 등),
--   parryMult      = number (소프트스킬 1.3 * 실명 1.2 등),
--   counterAtk     = number (쳐내기 반격 기준 공격력),
--   emit           = function(eventName, payload),
--   config         = table (선택, DEFAULT_CONFIG 덮어쓰기),
-- }
function M.NewSequence(params)
    local cfg = {}
    for k, v in pairs(M.DEFAULT_CONFIG) do cfg[k] = v end
    if params.config then
        for k, v in pairs(params.config) do cfg[k] = v end
    end

    local clock = BattleClock.New()
    local pattern = params.pattern or { id = "none", name = "", hits = {} }
    local warnLeadMs = math.max(cfg.minWarnLeadMs, pattern.warnLeadMs or cfg.minWarnLeadMs)
    local dodgeMult = params.dodgeMult or 1.0
    local parryMult = params.parryMult or 1.0
    local rawHits = pattern.hits or {}

    local hits = {}
    for i, h in ipairs(rawHits) do
        local hWinMult = h.windowMult or 1.0
        local dHalf = BattleClock.ClampHalfWindowMs(cfg.dodgeHalfMs * dodgeMult * hWinMult)
        local pHalf = BattleClock.ClampHalfWindowMs(cfg.parryHalfMs * parryMult * hWinMult)

        -- 5장 미결정 #1 (제안안 옵션): 인접 타격 간격의 절반 이하로 판정 창 폭 제한
        if cfg.clampWindowToHalfInterval then
            local minGap = nil
            if i > 1 then
                local g = h.timeMs - rawHits[i - 1].timeMs
                if g > 0 then minGap = g end
            end
            if i < #rawHits then
                local g = rawHits[i + 1].timeMs - h.timeMs
                if g > 0 and (not minGap or g < minGap) then minGap = g end
            end
            if minGap then
                local maxHalf = math.max(BattleClock.MIN_HALF_WINDOW_MS, minGap * 0.5)
                if dHalf > maxHalf then dHalf = maxHalf end
                if pHalf > maxHalf then pHalf = maxHalf end
            end
        end

        hits[i] = {
            index        = i,
            timeMs       = h.timeMs,
            cells        = M.NormalizeCells(h.cells),
            cellPreset   = type(h.cells) == "string" and h.cells or nil,
            dmg          = math.max(1, math.floor((params.enemyAtk or 20) * (h.dmgMult or 1.0) + 0.5)),
            telegraph    = h.telegraph or { "grid" },
            element      = params.allowElement ~= false and h.element or "none",
            targetSlots  = h.targetSlots,
            anim         = h.anim,
            animLeadMs   = h.animLeadMs,
            vfx          = h.vfx,
            dodgeHalfMs  = dHalf,
            parryHalfMs  = pHalf,
            maxHalfMs    = math.max(dHalf, pHalf),
            warned       = false,
            resolved     = false,
            result       = nil,
        }
    end

    local seq = {
        clock          = clock,
        cfg            = cfg,
        pattern        = pattern,
        warnLeadMs     = warnLeadMs,
        hits           = hits,
        targetSlots    = params.targetSlots or { 1 },
        allowVertical  = (params.allowVertical ~= false),
        counterAtk     = params.counterAtk or 20,
        emit           = params.emit or function() end,
        inputLockUntil = -1.0,
        finished       = (#hits == 0),
        finishAtMs     = nil,
        stats          = { parry = 0, dodge = 0, hit = 0, totalDamage = 0, totalCounter = 0, apGain = 0 },
    }

    local function Emit(name, payload)
        seq.emit(name, payload)
    end

    local function FindNearestUnresolvedHit(nowMs)
        local best, bestAbs = nil, nil
        for _, h in ipairs(seq.hits) do
            if not h.resolved then
                local a = math.abs(nowMs - h.timeMs)
                if not bestAbs or a < bestAbs then
                    best = h
                    bestAbs = a
                end
            end
        end
        return best, bestAbs
    end

    local function ResolveHit(h, result, dir, offsetMs)
        if h.resolved then return end
        h.resolved = true
        h.result = result

        local apGain = 0
        local counterDmg = 0
        local dmgTaken = 0

        local hitSlots = h.targetSlots or seq.targetSlots
        if result == "PARRY" then
            seq.stats.parry = seq.stats.parry + 1
            apGain = cfg.parryAoeApPerInput and 1 or #hitSlots
            counterDmg = math.max(1, math.floor(seq.counterAtk * 0.5 + 0.5)) * #hitSlots
            seq.stats.apGain = seq.stats.apGain + apGain
            seq.stats.totalCounter = seq.stats.totalCounter + counterDmg
            clock:Pause(cfg.parryTimestopMs, "timestop")
        elseif result == "DODGE" then
            seq.stats.dodge = seq.stats.dodge + 1
            clock:Pause(cfg.dodgeTimestopMs, "timestop")
        else
            seq.stats.hit = seq.stats.hit + 1
            dmgTaken = h.dmg
            seq.stats.totalDamage = seq.stats.totalDamage + dmgTaken
        end

        Emit("Battle.DefenseJudge", {
            targetSlots = hitSlots,
            hitIdx      = h.index,
            hitTotal    = #seq.hits,
            result      = result,
            dir         = dir,
            offsetMs    = offsetMs,
            damage      = dmgTaken,
            apGain      = apGain,
            counterDmg  = counterDmg,
            element     = h.element,
            vfx         = h.vfx,
            patternId   = pattern.id,
        })
    end

    -- 입력 처리: pressed = { A=bool, D=bool, W=bool, S=bool, E=bool }
    -- 같은 프레임에 E와 방향키가 함께 들어오면 E(쳐내기) 우선
    function seq:HandleInput(pressed)
        if self.finished or not pressed then return end
        local nowMs = clock:NowMs()

        local wantParry = pressed["E"] and true or false
        local dodgeKey = nil
        if not wantParry then
            if pressed["A"] then dodgeKey = "A"
            elseif pressed["D"] then dodgeKey = "D"
            elseif pressed["W"] then dodgeKey = "W"
            elseif pressed["S"] then dodgeKey = "S"
            end
        end

        if not wantParry and not dodgeKey then return end

        -- 2D 단계(스테이지 1~2)에서는 W/S 회피 차단
        if dodgeKey and (dodgeKey == "W" or dodgeKey == "S") and not self.allowVertical then
            Emit("Battle.InputBlocked2D", { key = dodgeKey })
            return
        end

        -- 연타 방지 입력 잠금 확인
        if nowMs < self.inputLockUntil then
            return
        end

        local nearest, absOff = FindNearestUnresolvedHit(nowMs)
        if not nearest then return end

        local offsetMs = nowMs - nearest.timeMs

        if wantParry then
            -- 2D 구간(W/S 잠김)에서 가로 공격 + 불 속성이 겹쳐 막을 키가 아예 없는 경우 E 쳐내기 허용
            local hasAnyDodge = false
            if nearest.element ~= "electric" then
                for k, cell in pairs(M.KEY_TO_CELL) do
                    if not nearest.cells[cell] and (self.allowVertical or (k ~= "W" and k ~= "S")) then
                        hasAnyDodge = true
                        break
                    end
                end
            end
            local canParryElement = (nearest.element ~= "fire") or (not hasAnyDodge)
            if canParryElement and absOff <= nearest.parryHalfMs then
                ResolveHit(nearest, "PARRY", "E", offsetMs)
            else
                -- 창 밖이거나 쳐내기 불가 속성 -> 300ms 입력 잠금
                self.inputLockUntil = nowMs + cfg.inputLockMs
                Emit("Battle.InputLocked", {
                    key      = "E",
                    lockMs   = cfg.inputLockMs,
                    offsetMs = offsetMs,
                    reason   = canParryElement and "out_of_window" or "element_blocked",
                })
            end
            return
        end

        -- 방향 회피 판정
        local canDodgeElement = (nearest.element ~= "electric")
        local destCell = M.KEY_TO_CELL[dodgeKey]
        local isSafeCell = destCell and (not nearest.cells[destCell])

        if canDodgeElement and absOff <= nearest.dodgeHalfMs and isSafeCell then
            ResolveHit(nearest, "DODGE", dodgeKey, offsetMs)
        else
            -- 판정 창 밖이거나 공격받는 칸으로 이동 시도 -> 300ms 입력 잠금
            self.inputLockUntil = nowMs + cfg.inputLockMs
            local reason = "out_of_window"
            if not canDodgeElement then
                reason = "element_blocked"
            elseif absOff <= nearest.dodgeHalfMs and not isSafeCell then
                reason = "unsafe_direction"
            end
            Emit("Battle.InputLocked", {
                key      = dodgeKey,
                lockMs   = cfg.inputLockMs,
                offsetMs = offsetMs,
                reason   = reason,
            })
        end
    end

    -- 매 Tick 호출: realDtSec = GetDeltaTime()
    function seq:Update(realDtSec, pressed)
        if self.finished then return true end

        clock:Update(realDtSec)
        local nowMs = clock:NowMs()

        -- 1. 빨간 칸 예고 이벤트 발행
        for _, h in ipairs(self.hits) do
            if not h.warned and nowMs >= (h.timeMs - self.warnLeadMs) then
                h.warned = true
                Emit("Battle.DodgeWarn", {
                    targetSlots   = h.targetSlots or self.targetSlots,
                    hitIdx        = h.index,
                    hitTotal      = #self.hits,
                    cells         = h.cells,
                    cellPreset    = h.cellPreset,
                    leadMs        = math.max(0, h.timeMs - nowMs),
                    timeMs        = h.timeMs,
                    telegraph     = h.telegraph,
                    element       = h.element,
                    vfx           = h.vfx,
                    patternId     = self.pattern.id,
                    isSeqAllies   = (self.pattern.targetRule == "seq_allies"),
                    allowVertical = self.allowVertical,
                })
            end
        end

        -- 2. 플레이어 입력 처리 (타임스톱 중이어도 다음 타격 창 안의 유효 입력은 씹히지 않게 허용)
        if not clock:IsPaused() then
            self:HandleInput(pressed)
        elseif pressed and (pressed.A or pressed.D or pressed.W or pressed.S or pressed.E) then
            local nearest, absOff = FindNearestUnresolvedHit(nowMs)
            if nearest and absOff and absOff <= nearest.maxHalfMs then
                self:HandleInput(pressed)
            end
        end

        -- 3. 판정 창이 닫힌 미해결 타격을 피격(HIT)으로 확정
        local allResolved = true
        for _, h in ipairs(self.hits) do
            if not h.resolved then
                local closeMs = cfg.confirmDamageAtWindowClose
                    and (h.timeMs + h.maxHalfMs)
                    or  h.timeMs
                if nowMs > closeMs then
                    ResolveHit(h, "HIT", nil, nowMs - h.timeMs)
                else
                    allResolved = false
                end
            end
        end

        -- 4. 모든 타격 완료 후 짧은 마무리 대기 뒤 종료
        if allResolved then
            if not self.finishAtMs then
                self.finishAtMs = nowMs + cfg.postSequenceMs
            elseif nowMs >= self.finishAtMs then
                self.finished = true
            end
        end

        return self.finished
    end

    function seq:GetActiveWarningHit()
        local nowMs = clock:NowMs()
        for _, h in ipairs(self.hits) do
            if h.warned and not h.resolved and nowMs <= (h.timeMs + h.maxHalfMs) then
                return h
            end
        end
        return nil
    end

    function seq:IsInputLocked()
        return clock:NowMs() < self.inputLockUntil
    end

    function seq:Abort()
        self.finished = true
    end

    return seq
end

return M
