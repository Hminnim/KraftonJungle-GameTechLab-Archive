local Checkpoint = require("jrpg_checkpoint")
local Evo = require("jrpg_evolution")
local Field = require("jrpg_field")
local Session = require("jrpg_session")
local UI = require("jrpg_ui")

function BeginPlay()
    Session.Actors.Player = GetPlayerPawn()
    Session.PlayerStartPos = GetActorByName("PlayerStart_Stage02").Location
    Session.ResetRunState()
    local restored = Checkpoint.RestoreStageTravel("Test_C_Stage02_Checkpoint")
    local run = Session.Run
    run.zoneName = "스테이지 2 인계 테스트"
    UI.CreateWidgets()
    Field.Enter(false)
    for _, name in ipairs({ "BtnBossWarp", "BtnHelp", "CheckpointText" }) do
        UI.SetChildVisible(UI.W.FieldHUD, name, false)
    end

    if restored then
        UI.ShowToast(string.format("진화 %d | 처치 %d | 1번 HP %d/%d",
            Evo.GetStage(), run.enemiesDefeated, run.party[1].hp, run.party[1].maxHp), 6.0)
    else
        UI.ShowToast("스테이지 1에서 인계한 기록이 없습니다.", 6.0)
    end
end

function Tick(dt)
    Field.Tick(dt, {})
end

function EndPlay()
    UI.DestroyWidgets()
end
