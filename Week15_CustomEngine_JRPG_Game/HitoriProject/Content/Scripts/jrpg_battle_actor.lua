-- JRPG Battle Stage Actor Animation Graph (BattleHero / BattleEnemy / BattleSummon)
-- Supports Melee Attack, Spell Cast, QTE Channeling, Rapid-Fire Shoot, Support/Summon,
-- Evade Roll, Guard, Hit, Death, Victory, and Party-Swap Run/Land motions!
-- + Dodge-grid Jump / Crouch (IsJumping / IsCrouching). 전투 쪽은 jrpg_action.lua의 PlayAction으로 부른다.
-- 상태 머신과 클립 표는 jrpg_evo_animset.lua에 있다. 메시가 마네킹(UAL)이면 UAL 클립, 아군 영웅(FBX/Hero_*)이면 믹사모 클립을 쓴다.
-- jrpg_evo_hero가 실행 중에 메시를 바꾸면 그쪽에서 같은 함수로 다시 만든다.
local AnimSet = require("jrpg_evo_animset")

function BeginPlay()
    AnimSet.BuildBattle(obj)
end

function OnReload()
    AnimSet.BuildBattle(obj)
end
