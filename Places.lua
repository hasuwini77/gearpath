local _, ns = ...
local L = ns.L
local Data = ns.Data

-- Where to go for a piece and what to do there. The lists say who gives a
-- piece; this file says where that is. Every position was read on Wowhead's
-- Forever pages (docs/sources.md), in percent of the zone's map. A position
-- that was not found is left out: the sentence then stands alone.
local Places = {}
ns.Places = Places

-- { uiMapId, x %, y %, "Npc" }: without a name, the place takes the zone's.
local DUNGEONS = {
    MARA = { 1443, 29.5, 57.8 },
    TEMPLE = { 1435, 69.6, 53.2 },
    BRD = { 1427, 35.2, 84.2 },
    BRS = { 1427, 35.2, 84.2 },
    DM = { 1444, 58.9, 41.5 },
    BLACKMAW = { 1447, 39, 33 },
    STRAT = { 1423, 30.9, 15.2, note = "NOTE_STRAT" },
    SCHOLO = { 1422, 69.8, 76 },
    SHAPERS = { 1449, 53, 7 },
    HYJAL = { 2482, 89, 32 },
    BARROW = { 2482, 70, 62, note = "NOTE_BARROW" },
    ONYXIA = { 1445, 56, 71 },
}

local THRALL = { 1454, 32, 37.8, "Thrall" }
local EVA = { 1422, 70.2, 73.8, "Eva Sarkhoff" }
local TALO = { 1444, 76, 43.8, "Talo Thornhoof" }
local BATHRAH = { 1416, 80.4, 66.8, "Bath'rah the Windwatcher" }
local KURLL = { 1447, 21.8, 52, "Kurll" }

-- By quest name. id: the quest to look for in the log, which says which stop
-- is next. giver, goal (none: the dungeon of the list), turnin.
local QUESTS = {
    ["Kirtonos the Herald"] = { id = 5384, giver = EVA, turnin = EVA },
    ["Lethtendris's Web"] = { id = 7489, giver = TALO, turnin = TALO },
    ["Da Voodoo"] = { id = 8413, giver = BATHRAH, turnin = BATHRAH },
    ["For The Horde!"] = { id = 4974, giver = THRALL, turnin = THRALL, note = "NOTE_FORTHEHORDE" },
    ["Deadliest Catch"] = { id = 91611, giver = KURLL, goal = { 1447, 82.6, 84, "Mammoth Shark" }, turnin = KURLL },
    ["Work Well Done"] = { id = 93848, giver = { 2482, 68.8, 50.4, "Tiala Whitemane" },
        goal = { 2482, 73.2, 81.8, "Ketharas" } },
    ["Job Opening: Guard Captain of Revantusk Village"] = { id = 7862, giver = { 1425, 79, 79, "Call to Arms!" },
        goal = { 1425, 62.4, 72.2, "Vilebranch" }, turnin = { 1425, 78.2, 81.2, "Primal Torntusk" } },
    -- Princess Moira gives it at the end of the dungeon: only the way back is left then.
    ["The Princess Saved?"] = { id = 4004, turnin = THRALL },
}

local CHAINS = {
    T05 = { 1454, 34.8, 38, "Mokvar" },
    FALRIN = DUNGEONS.DM,
    ISALIEN = DUNGEONS.DM,
    ONYXIA = { 1418, 5.8, 47.4, "Warlord Goretooth" },
    FORDRING = { 1423, 7.4, 43.6, "Tirion Fordring" },
    AQUEMENTAS = { 1449, 44.6, 8.2, "Linken" },
}
local CHAIN_ZONE = { FALRIN = "DM", ISALIEN = "DM" }

-- Vendors and rare enemies, by the name the lists give them.
local NPCS = {
    ["Pix Xizzix"] = { 1434, 28.4, 75.8 },
    ["The Windreaver"] = { 1451, 17, 29.4 },
    ["Scarlet High Clerist"] = { 1422, 54.2, 25.2 },
}

local QUARTERMASTERS = {
    FROSTWOLF = { 1416, 62.8, 59.4, "Jekyll Flandring" },
    DEFILERS = { 1417, 73.4, 29.8, "Rutherford Twing" },
    OUTRIDERS = { 1413, 46.6, 8.4, "Kelm Hargunth" },
    DARKSPEAR = { 1413, 65, 34.4, "Creeg Bothunk" },
}

local PVP_ARMOR = { 1454, 37, 65.6 }
local PVP_WEAPONS = { 1454, 36.6, 66.4 }

---------------------------------------------------------------------------
-- From a piece to its stops
---------------------------------------------------------------------------

-- A stop: where, its name, what to do there. x and y in 0..1, as the game's
-- map functions and TomTom take them.
local function Stop(point, name, act, phase)
    return { mapId = point[1], x = point[2] / 100, y = point[3] / 100, name = point[4] or name, act = act, phase = phase }
end

local function Kill(boss)
    if boss == "several bosses" then return L.DO_SEVERAL end
    if boss == "trash" then return L.DO_TRASH end
    return L.DO_KILL:format(boss)
end

local function QuestStops(src)
    local name, zone = src[2], src[3]
    local quest = QUESTS[name] or {}
    local stops = {}
    if quest.giver then stops[1] = Stop(quest.giver, nil, L.DO_TAKE:format(name), "giver") end
    local goal = quest.goal or DUNGEONS[zone]
    if goal then stops[#stops + 1] = Stop(goal, L["ZONE_" .. zone], L.DO_QUEST:format(name), "goal") end
    if quest.turnin then stops[#stops + 1] = Stop(quest.turnin, nil, L.DO_TURNIN:format(name), "turnin") end
    return stops, quest.id, quest.note or goal and goal.note
end

local function HandedIn(id)
    local done = id and ns.Try(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, id)
    return done ~= nil and not ns.Secret(done) and done == true
end

-- Where to go for a piece: { stops = { stop, ... }, act, quest, note }.
-- `act` is what to do when no stop is known: never empty.
function Places.Of(item)
    local src = item.src
    local kind = src[1]
    local stops, quest, note = {}, nil, nil
    local act = Data.SourceText(item)
    if kind == "quest" then
        stops, quest, note = QuestStops(src)
        -- Handed in already, for another reward: nobody gives it twice.
        if HandedIn(quest) then return { stops = {}, act = L.DO_DONE:format(src[2]) } end
    elseif kind == "dungeon" or kind == "raid" then
        act = Kill(src[3])
        local point = DUNGEONS[src[2]]
        if point then stops[1], note = Stop(point, L["ZONE_" .. src[2]], act), point.note end
    elseif kind == "world" then
        act = L.DO_RARE:format(src[2])
        if NPCS[src[2]] then stops[1] = Stop(NPCS[src[2]], src[2], act) end
    elseif kind == "token" or kind == "vendor" then
        act = kind == "token" and L.DO_TOKEN:format(L["CUR_" .. src[4]]) or L.DO_BUY
        if NPCS[src[2]] then stops[1] = Stop(NPCS[src[2]], src[2], act) end
    elseif kind == "rep" then
        act = L.DO_REP:format(L["STANDING_" .. (src[3] or 0)], L["FACTION_" .. src[2]])
        local point = QUARTERMASTERS[src[2]]
        if point then stops[1] = Stop(point, nil, act) else note = "NOTE_NO_VENDOR" end
    elseif kind == "honor" then
        act = L.DO_HONOR
        stops[1] = Stop(PVP_ARMOR, L.PVP_VENDORS, act)
    elseif kind == "rank" then
        act = (src.seal and L.DO_RANK_SEAL or L.DO_RANK):format(src[2])
        stops[1] = Stop(src[2] == 14 and PVP_WEAPONS or PVP_ARMOR, L.PVP_VENDORS, act)
    elseif kind == "chain" then
        local point = CHAINS[src[2]]
        if point then
            stops[1] = Stop(point, CHAIN_ZONE[src[2]] and L["ZONE_" .. CHAIN_ZONE[src[2]]], act)
        end
    elseif kind == "craft" then
        act = (item.boe and L.DO_CRAFT or L.DO_CRAFT_BOP):format(L["PROF_" .. src[2]])
    elseif kind == "ah" then
        act = src.rare and L.DO_AH_RARE or L.DO_AH
    end
    if item.boe and (kind == "dungeon" or kind == "world") then note = "NOTE_BOE" end
    return { stops = stops, act = act, quest = quest, note = note and L[note] or nil }
end

-- Which stop of a quest is next, as the quest log tells it. Nil when the
-- client cannot say.
local function Phase(id)
    local log = C_QuestLog
    if not id or type(log) ~= "table" or type(log.IsOnQuest) ~= "function" then return nil end
    local on = ns.Try(log.IsOnQuest, id)
    if on == nil or ns.Secret(on) then return nil end
    if not on then return "giver" end
    local ready = ns.Try(log.ReadyForTurnIn, id)
    if ready == nil then ready = ns.Try(log.IsComplete, id) end
    if ns.Secret(ready) then ready = nil end
    return ready and "turnin" or "goal"
end

-- The stop to head for now, and its index. Nil when the piece has no place.
function Places.Current(place)
    local phase = Phase(place.quest)
    if phase then
        for index, stop in ipairs(place.stops) do
            if stop.phase == phase then return stop, index end
        end
        -- A quest with no turn-in of its own ends at its last stop, one with
        -- no giver starts at its first.
        local index = phase == "turnin" and #place.stops or 1
        return place.stops[index], index
    end
    return place.stops[1], place.stops[1] and 1 or nil
end

-- The zone's name as the client says it, so it is in the game's language and
-- a wrong map id shows as a wrong name.
function Places.ZoneName(mapId)
    local info = ns.Try(C_Map and C_Map.GetMapInfo, mapId)
    local name = type(info) == "table" and info.name
    return type(name) == "string" and not ns.Secret(name) and name ~= "" and name or nil
end

-- Every position, for the tests and the debug snapshot: "key" -> point.
function Places.All()
    local all = {}
    local function Add(prefix, points)
        for key, point in pairs(points) do all[prefix .. key] = point end
    end
    Add("dungeon ", DUNGEONS)
    Add("chain ", CHAINS)
    Add("npc ", NPCS)
    Add("rep ", QUARTERMASTERS)
    Add("pvp ", { armor = PVP_ARMOR, weapons = PVP_WEAPONS })
    for name, quest in pairs(QUESTS) do
        for _, part in ipairs({ "giver", "goal", "turnin" }) do
            if quest[part] then all[("quest %s, %s"):format(name, part)] = quest[part] end
        end
    end
    return all
end
