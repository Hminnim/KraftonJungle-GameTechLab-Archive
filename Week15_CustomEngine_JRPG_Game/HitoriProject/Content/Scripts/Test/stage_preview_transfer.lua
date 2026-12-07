local Evo = require("jrpg_evolution")
local PartyData = require("jrpg_data_party")
local Session = require("jrpg_session")

local M = {}
local Prefix = "StagePreview.Transfer."
local Roster = PartyData.ROSTER_TEMPLATE
local RosterIndex = {}
for index, hero in ipairs(Roster) do RosterIndex[hero.id] = index end

function M.Clear()
    SetGameValue(Prefix .. "Ready", 0)
end

function M.Save()
    M.Clear()
    local slot = 0
    Session.ForEachAllHeroes(function(hero)
        slot = slot + 1
        SetGameValue(Prefix .. "Slot." .. slot, assert(RosterIndex[hero.id]))
        SetGameValue(Prefix .. "HP." .. slot, hero.hp)
        SetGameValue(Prefix .. "MaxHP." .. slot, hero.maxHp)
    end)
    SetGameValue(Prefix .. "Leader", Session.Run.leaderIndex)
    SetGameValue(Prefix .. "Evolution", Evo.GetStage())
    SetGameValue(Prefix .. "Ready", 1)
end

function M.Restore()
    if GetGameValue(Prefix .. "Ready", 0) ~= 1 then return false end

    local byId = {}
    Session.ForEachAllHeroes(function(hero) byId[hero.id] = hero end)
    local party, reserve, seen = {}, {}, {}
    for slot = 1, #Roster do
        local template = Roster[GetGameValue(Prefix .. "Slot." .. slot, 0)]
        local hero = template and byId[template.id]
        if not hero or seen[hero.id] then
            M.Clear()
            return false
        end
        seen[hero.id] = true
        local group = slot <= 3 and party or reserve
        group[#group + 1] = hero
    end

    for slot = 1, #Roster do
        local hero = slot <= 3 and party[slot] or reserve[slot - 3]
        hero.maxHp = GetGameValue(Prefix .. "MaxHP." .. slot, hero.maxHp)
        hero.hp = GetGameValue(Prefix .. "HP." .. slot, hero.maxHp)
    end
    Session.Run.party, Session.Run.reserve = party, reserve
    Session.Run.leaderIndex = GetGameValue(Prefix .. "Leader", 1)
    Evo.SetStage(GetGameValue(Prefix .. "Evolution", 0))
    M.Clear()
    return true
end

return M
