-- 여러 모듈이 함께 쓰는 도우미 함수: 소리, VFX, 카메라, 마우스 (소유: A)

local M = {}

-- 오리지널 합성 효과음 (AUDIO-01: 임시 음원 Hit/AE86/Footstep 교체). step = 메뉴 이동, chime = 결정
M.SOUNDS = {
    hit   = "Content/Sounds/SFX/SFX_HitImpact.wav",   -- AUDIO-04: 적·아군 공용 피격음 (구 SFX_Hit.wav)
    heavy = "Content/Sounds/SFX/SFX_HitImpact.wav",   -- AUDIO-04: 호출부가 피치를 낮춰 무겁게 튼다 (구 SFX_HitHeavy.wav)
    step  = "Content/Sounds/SFX/SFX_UI_Focus.wav",
    chime = "Content/Sounds/SFX/SFX_UI_Click.wav",
    -- COMBAT-09: 전투 명령 선택음
    cmdSwish = "Content/Sounds/SFX/SFX_Dodge.wav",        -- [1] 공격 결정: 결정 클릭 + 낮은 볼륨 휘두름
    skillCue = "Content/Sounds/SFX/SFX_Evolve.wav",       -- 기술 카드에서 기술 발동: 짧은 상승 차임 (구 진화음, 지금은 미사용)
    uiBack   = "Content/Sounds/SFX/SFX_UI_Back.wav",      -- 기술 메뉴 닫기 / 뒤로
    denied   = "Content/Sounds/SFX/SFX_InputLocked.wav",  -- AP 부족 등 실행 불가
}

function M.SafePlaySound(path, vol, pitch)
    local ok, err = pcall(function() PlaySound2D(path, vol or 0.7, pitch or 1.0) end)
    if not ok then print("[JRPG] 소리 재생 실패: " .. tostring(path) .. " / " .. tostring(err)) end
end

function M.SafePlayVFX(actor, loc, scale)
    if not actor or not actor:IsValid() then return end
    if loc then actor.Location = loc end
    local ok, err = pcall(function() actor:PlayParticle(scale or 1.2) end)
    if not ok then print("[JRPG] VFX 재생 실패: " .. tostring(err)) end
end

function M.AimCamera(cam, pos, target)
    if not cam or not cam:IsValid() then return end
    cam.Location = pos
    local dir = target - pos
    if dir:Length() > 0.001 then
        local rot = FRotator(0, 0, 0)
        rot:LookDirection(dir:Normalize())
        cam.Rotation = rot
    end
end

function M.Dist2D(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

function M.FormatTime(sec)
    local s = math.max(0, math.floor(sec))
    return string.format("%02d:%02d", math.floor(s / 60), s % 60)
end

function M.SetBattleAnim(actor, boolName, val)
    if not actor or not actor:IsValid() then return end
    local g = actor:GetAnimGraph()
    if g then g:SetBool(boolName, val) end
end

function M.GetNormalizedMouse()
    local mx, my = GetMousePosition()
    local vw, vh = GetViewportSize()
    if not mx or not my or not vw or not vh or vw <= 1 or vh <= 1 then
        return nil, nil
    end
    return mx / vw, my / vh
end

function M.HitTestNormRects(rects, nx, ny)
    if not nx or not ny then return nil end
    for _, r in ipairs(rects) do
        if nx >= r.x0 and nx <= r.x1 and ny >= r.y0 and ny <= r.y1 then
            return r.idx
        end
    end
    return nil
end

return M
