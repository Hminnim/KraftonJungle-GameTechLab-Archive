-- 전투 시계 (소유: A)
-- 기획서 5.5 규약:
--   1. 실제 시간(GetDeltaTime()) 기준으로만 흐른다 (슬로모 영향 없음).
--   2. 히트스톱·타임스톱(Pause) 동안 완전히 멈춘다 (연타 중에도 남은 타격 시각이 어긋나지 않음).
--   3. 판정 창 한쪽 폭은 최소 ±24ms 이상으로 보장한다.

local M = {}

M.MIN_HALF_WINDOW_MS = 24.0

function M.ClampHalfWindowMs(halfMs)
    if not halfMs or halfMs < M.MIN_HALF_WINDOW_MS then
        return M.MIN_HALF_WINDOW_MS
    end
    return halfMs
end

function M.New()
    local self = {
        nowMs = 0.0,
        pauseRemainMs = 0.0,
        pauseReason = nil,
        manualPaused = false,
        manualReason = nil,
    }

    function self:Reset()
        self.nowMs = 0.0
        self.pauseRemainMs = 0.0
        self.pauseReason = nil
        self.manualPaused = false
        self.manualReason = nil
    end

    function self:Pause(durationMs, reason)
        if not durationMs or durationMs <= 0 then return end
        if durationMs > self.pauseRemainMs then
            self.pauseRemainMs = durationMs
            self.pauseReason = reason or "pause"
        end
    end

    function self:SetManualPause(paused, reason)
        self.manualPaused = paused and true or false
        self.manualReason = paused and (reason or "manual") or nil
    end

    function self:IsPaused()
        return self.manualPaused or (self.pauseRemainMs > 0.0)
    end

    function self:GetPauseReason()
        if self.manualPaused then return self.manualReason end
        if self.pauseRemainMs > 0.0 then return self.pauseReason end
        return nil
    end

    -- realDtSec: 반드시 엔진 GetDeltaTime() (시간 배율 미적용 실제 시간)을 넘긴다.
    function self:Update(realDtSec)
        if not realDtSec or realDtSec <= 0 then return 0.0 end
        -- 디버그 중단/창 전환으로 인한 프레임 스파이크 방지 (최대 100ms)
        local dtMs = math.min(realDtSec, 0.10) * 1000.0

        if self.manualPaused then
            return 0.0
        end

        if self.pauseRemainMs > 0.0 then
            if dtMs <= self.pauseRemainMs then
                self.pauseRemainMs = self.pauseRemainMs - dtMs
                if self.pauseRemainMs <= 0.0 then
                    self.pauseRemainMs = 0.0
                    self.pauseReason = nil
                end
                return 0.0
            else
                local leftover = dtMs - self.pauseRemainMs
                self.pauseRemainMs = 0.0
                self.pauseReason = nil
                self.nowMs = self.nowMs + leftover
                return leftover
            end
        end

        self.nowMs = self.nowMs + dtMs
        return dtMs
    end

    function self:NowMs()
        return self.nowMs
    end

    -- 음수 = 목표 시각보다 빠름, 양수 = 목표 시각보다 늦음
    function self:OffsetMs(targetTimeMs)
        return self.nowMs - targetTimeMs
    end

    function self:IsInWindow(targetTimeMs, halfWindowMs)
        local half = M.ClampHalfWindowMs(halfWindowMs)
        return math.abs(self.nowMs - targetTimeMs) <= half
    end

    return self
end

return M
