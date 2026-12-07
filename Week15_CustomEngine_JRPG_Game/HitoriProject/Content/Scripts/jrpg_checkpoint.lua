local Evo = require("jrpg_evolution")
local PartyData = require("jrpg_data_party")
local Session = require("jrpg_session")

local M = {}
local Run = Session.Run
local Checkpoint = "Checkpoint."
local Travel = "StageTravel."
local Roster = PartyData.ROSTER_TEMPLATE
local RosterIndex = {}
for index, hero in ipairs(Roster) do
    RosterIndex[hero.id] = index
end

local HeroStats = { "hp", "maxHp", "mp", "maxMp", "atk", "spd" }
local ScoreFields = { "totalTurns", "totalDamageTaken", "perfectHits", "greatHits", "parryCount", "dodgeCount", "gold" }
local RunFields = { "enemiesDefeated", "level", "potions" }

local function Write(prefix, key, value)
    SetGameValue(prefix .. key, value)
end

local function Read(prefix, key, default)
    return GetGameValue(prefix .. key, default)
end

-- The engine's GameInstance store accepts numbers. Keep identifiers as UTF-8 bytes.
local function WriteId(prefix, key, id)
    Write(prefix, key .. ".Length", #id)
    for i = 1, #id do
        Write(prefix, key .. "." .. i, id:byte(i))
    end
end

local function ReadId(prefix, key)
    local length = Read(prefix, key .. ".Length", 0)
    if length < 1 or length % 1 ~= 0 then return nil end
    local bytes = {}
    for i = 1, length do
        local byte = Read(prefix, key .. "." .. i, -1)
        if byte < 0 or byte > 255 or byte % 1 ~= 0 then return nil end
        bytes[i] = string.char(byte)
    end
    return table.concat(bytes)
end

local function WriteFlags(prefix, key, flags)
    local count = 0
    for id, enabled in pairs(flags or {}) do
        if enabled then
            count = count + 1
            WriteId(prefix, key .. "." .. count, id)
        end
    end
    Write(prefix, key .. ".Count", count)
end

local function ReadFlags(prefix, key)
    local count = Read(prefix, key .. ".Count", -1)
    if count < 0 or count % 1 ~= 0 then return nil end
    local flags = {}
    for i = 1, count do
        local id = ReadId(prefix, key .. "." .. i)
        if not id or flags[id] then return nil end
        flags[id] = true
    end
    return flags
end

local function WriteParty(prefix)
    local slot = 0
    Session.ForEachAllHeroes(function(hero)
        slot = slot + 1
        Write(prefix, "Party.Slot." .. slot, assert(RosterIndex[hero.id]))
        for _, field in ipairs(HeroStats) do
            Write(prefix, "Party." .. field .. "." .. hero.id, hero[field])
        end
        Write(prefix, "Party.JoinedOverride." .. hero.id, hero.joinedOverride and 1 or 0)
    end)
    Write(prefix, "Party.Leader", Run.leaderIndex)
end

local function ReadParty(prefix)
    local byId = {}
    Session.ForEachAllHeroes(function(hero) byId[hero.id] = hero end)
    local party, reserve, seen = {}, {}, {}
    for slot = 1, #Roster do
        local template = Roster[Read(prefix, "Party.Slot." .. slot, 0)]
        local hero = template and byId[template.id]
        if not hero or seen[hero.id] then return nil end
        seen[hero.id] = true
        local group = slot <= 3 and party or reserve
        group[#group + 1] = hero
    end
    return party, reserve
end

local function SaveRun(prefix)
    Write(prefix, "Evo.Stage", Evo.GetStage())
    Write(prefix, "Score.elapsedTime", Run.elapsedTime)
    Write(prefix, "Field.TutorialDone", Run.tutorialDone and 1 or 0)
    for _, key in ipairs(RunFields) do Write(prefix, "Run." .. key, Run[key]) end
    for _, key in ipairs(ScoreFields) do Write(prefix, "Score." .. key, Run[key]) end
    WriteFlags(prefix, "Enemy.Defeated", Run.defeated)
    WriteParty(prefix)
end

local function RestoreRun(prefix)
    local party, reserve = ReadParty(prefix)
    local defeated = ReadFlags(prefix, "Enemy.Defeated")
    local leader = Read(prefix, "Party.Leader", 0)
    if not party or not defeated or not party[leader] then return false end

    Run.party, Run.reserve = party, reserve
    Session.ForEachAllHeroes(function(hero)
        for _, field in ipairs(HeroStats) do
            hero[field] = Read(prefix, "Party." .. field .. "." .. hero.id, hero[field])
        end
        hero.joinedOverride = Read(prefix, "Party.JoinedOverride." .. hero.id, 0) == 1
    end)
    Run.leaderIndex = leader
    Run.defeated = defeated
    Run.tutorialDone = Read(prefix, "Field.TutorialDone", 0) == 1
    for _, key in ipairs(RunFields) do Run[key] = Read(prefix, "Run." .. key, Run[key]) end
    for _, key in ipairs(ScoreFields) do Run[key] = Read(prefix, "Score." .. key, Run[key]) end
    Run.elapsedTime = math.max(Run.elapsedTime, Read(prefix, "Score.elapsedTime", 0))
    Evo.SetStage(Read(prefix, "Evo.Stage", Evo.GetStage()))
    return true
end

local function SaveLiveFlags(prefix)
    WriteFlags(prefix, "Tutorial.Seen", Run.tutorialSeen)
    WriteFlags(prefix, "Story.Seen", Run.storySeen)
    WriteFlags(prefix, "Party.JoinNotified", Run.heroJoinNotified)
end

local function RestoreWithLiveFlags(prefix)
    local tutorialSeen = ReadFlags(prefix, "Tutorial.Seen")
    local storySeen = ReadFlags(prefix, "Story.Seen")
    local joinNotified = ReadFlags(prefix, "Party.JoinNotified")
    if not tutorialSeen or not storySeen or not joinNotified or not RestoreRun(prefix) then return false end

    Run.tutorialSeen = tutorialSeen
    Run.storySeen = storySeen
    Run.heroJoinNotified = joinNotified
    return true
end

function M.Save(encounterId, location, levelName)
    if type(encounterId) ~= "string" or encounterId == "" or not location or not Run.party
        or type(levelName) ~= "string" or levelName == "" then return false end

    Write(Checkpoint, "Valid", 0)
    Run.hasBattleCheckpoint = nil
    WriteId(Checkpoint, "Field.Level", levelName)
    WriteId(Checkpoint, "Battle.Encounter", encounterId)
    Write(Checkpoint, "Field.Return.X", location.x)
    Write(Checkpoint, "Field.Return.Y", location.y)
    Write(Checkpoint, "Field.Return.Z", location.z)
    SaveRun(Checkpoint)
    SaveLiveFlags(Checkpoint)

    Write(Checkpoint, "Valid", 1)
    Run.hasBattleCheckpoint = true
    return true
end

local function CheckpointPosition()
    return FVector(
        Read(Checkpoint, "Field.Return.X", 0),
        Read(Checkpoint, "Field.Return.Y", 0),
        Read(Checkpoint, "Field.Return.Z", 0))
end

function M.Restore()
    if not Run.hasBattleCheckpoint or Read(Checkpoint, "Valid", 0) ~= 1 then return nil end
    local encounterId = ReadId(Checkpoint, "Battle.Encounter")
    if not encounterId or not RestoreRun(Checkpoint) then return nil end
    Run.lastBattleId = encounterId
    return encounterId, CheckpointPosition()
end

function M.HasContinue(levelName)
    return type(levelName) == "string" and levelName ~= ""
        and Read(Checkpoint, "Valid", 0) == 1 and ReadId(Checkpoint, "Field.Level") == levelName
end

function M.SaveContinueProgress()
    if not Run.hasBattleCheckpoint or Read(Checkpoint, "Valid", 0) ~= 1 then return end
    Write(Checkpoint, "Score.elapsedTime", math.max(Run.elapsedTime, Read(Checkpoint, "Score.elapsedTime", 0)))
    SaveLiveFlags(Checkpoint)
end

function M.RestoreForContinue(levelName)
    if not M.HasContinue(levelName) then return nil end
    local encounterId = ReadId(Checkpoint, "Battle.Encounter")
    if not encounterId or not RestoreWithLiveFlags(Checkpoint) then return nil end
    Run.hasBattleCheckpoint = true
    Run.lastBattleId = encounterId
    return encounterId, CheckpointPosition()
end

function M.ClearForNewGame()
    Write(Checkpoint, "Valid", 0)
    Write(Travel, "Valid", 0)
    Run.hasBattleCheckpoint = nil
end

function M.SaveStageTravel(levelName)
    if type(levelName) ~= "string" or levelName == "" or not Run.party then return false end
    Write(Travel, "Valid", 0)
    WriteId(Travel, "Field.Level", levelName)
    SaveLiveFlags(Travel)
    SaveRun(Travel)
    Write(Travel, "Valid", 1)
    return true
end

function M.RestoreStageTravel(levelName)
    if type(levelName) ~= "string" or levelName == "" then return false end
    if Read(Travel, "Valid", 0) ~= 1 or ReadId(Travel, "Field.Level") ~= levelName then return false end

    if not RestoreWithLiveFlags(Travel) then return false end
    Write(Travel, "Valid", 0)
    return true
end

return M
