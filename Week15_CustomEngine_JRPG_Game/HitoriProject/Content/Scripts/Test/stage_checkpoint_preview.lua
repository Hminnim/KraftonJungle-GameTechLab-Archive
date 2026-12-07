local Battle = require("jrpg_battle")
local Checkpoint = require("jrpg_checkpoint")
local Field = require("jrpg_field")
local Session = require("jrpg_session")
local UI = require("jrpg_ui")

local M = {}
local originalEnterGameOver, originalEnterField, originalStartBattle
local checkpointLevel, afterContinue
local defeatHeld = false
local previousState

local function ContinueCheckpoint()
    if Session.State ~= "TITLE" or Session.HelpOpen or Session.InputLock > 0 then return end
    if Field.RestoreContinueCheckpoint() then
        if afterContinue then afterContinue() end
        Battle.Flow.EnterField(false)
    end
end

local function RetryCheckpoint()
    if Session.State ~= "GAME_OVER" or Session.HelpOpen or Session.InputLock > 0 then return false end
    local encounterId = Field.RestoreCheckpoint()
    if not encounterId then return false end
    originalStartBattle(encounterId)
    return true
end

-- The game's keyboard retry calls Battle.Start for the boss and Field.Enter for other encounters.
local function StartBattleWithCheckpoint(encounterId)
    if not RetryCheckpoint() then originalStartBattle(encounterId) end
end

local function EnterFieldWithCheckpoint(showWelcomeToast)
    if not RetryCheckpoint() then originalEnterField(showWelcomeToast) end
end

local function EnterCheckpointGameOver()
    Checkpoint.SaveContinueProgress()
    originalEnterGameOver()
    UI.SetChildText(UI.W.GameOver, "LblRetryBoss", "전투 직전 상태로 재도전 [R / Enter / 클릭]")
    UI.BindButton(UI.W.GameOver, "BtnRetryBoss", function()
        if Session.State ~= "GAME_OVER" or Session.HelpOpen or Session.InputLock > 0 then return end
        if not RetryCheckpoint() then
            UI.SetChildText(UI.W.GameOver, "LblRetryBoss", "전투 직전 기록이 없습니다.")
        end
    end)
end

function M.Install(levelName, capsuleHalfHeight, onContinue)
    checkpointLevel = levelName
    afterContinue = onContinue
    Field.SetCheckpointLevel(levelName, capsuleHalfHeight)
    originalEnterGameOver = Battle.Flow.EnterGameOver
    originalEnterField = Field.Enter
    originalStartBattle = Battle.Start
    Battle.Flow.EnterGameOver = EnterCheckpointGameOver
    Field.Enter = EnterFieldWithCheckpoint
    Battle.Start = StartBattleWithCheckpoint
end

function M.Tick()
    local state = Session.State
    if state == "TITLE" then
        UI.SetChildVisible(UI.W.Title, "BtnContinue", Checkpoint.HasContinue(checkpointLevel))
        if state ~= previousState then UI.BindButton(UI.W.Title, "BtnContinue", ContinueCheckpoint) end
    elseif state == "INTRO_CUTSCENE" and state ~= previousState then
        Checkpoint.ClearForNewGame()
    end
    previousState = state

    local down = IsInputKeyDown("L")
    if down and not defeatHeld and state == "BATTLE" then
        local battle = Battle.GetBattleState()
        if battle.subState ~= "DEFEAT" and battle.subState ~= "VICTORY" then
            for _, hero in ipairs(Session.Run.party) do hero.hp = 0 end
            battle.subState = "DEFEAT"
            battle.stateTimer = 0
        end
    end
    defeatHeld = down
end

function M.Uninstall()
    Field.SetCheckpointLevel(nil)
    checkpointLevel, afterContinue = nil, nil
    previousState, defeatHeld = nil, false
    if Battle.Flow.EnterGameOver == EnterCheckpointGameOver then
        Battle.Flow.EnterGameOver = originalEnterGameOver
    end
    if Field.Enter == EnterFieldWithCheckpoint then Field.Enter = originalEnterField end
    if Battle.Start == StartBattleWithCheckpoint then Battle.Start = originalStartBattle end
end

return M
