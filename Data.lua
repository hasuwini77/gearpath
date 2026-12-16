local _, ns = ...
local L = ns.L

-- The gear lists and how to read them. One file per class in Data/ calls
-- Data.Register; nothing else in the addon knows about a class.
--
-- A class:   { checked = "YYYY-MM-DD", faction = "Horde", specs = { spec, ... } }
-- A spec:    { key = "restoration", tab = 3, role = "HEAL", lists = { preraid = list, pvp = list, raid = list } }
-- A list:    { notes = { { enUS = "...", frFR = "..." }, ... }, slots = { slot, ... },
--              updated = "YYYY-MM-DD" (the date of Wowhead's guide, when the list is Wowhead's) }
-- A slot:    { slot = "HEAD", item, item, ... }   first item = the piece to aim for,
--            the others are stand-ins, best first. A list with MAINHAND,
--            OFFHAND and TWOHAND shows one side only: see Route.Slots.
-- An item:   { id, "English name", lvl = required level, boe = true,
--              grade = "BIS" | "GREAT" | "GOOD" | "OPTION" (Wowhead's word for it),
--              long = true (a long haul: the route adds an easier piece to wear meanwhile),
--              needs = "TAILOR" (only wearable with that profession), src = source }
-- A source:  { "quest", "Quest name", ZONE }      { "dungeon", ZONE, "Boss" }
--            { "vendor", "Npc", ZONE }            { "token", "Npc", ZONE, CURRENCY }
--            { "craft", PROFESSION }              { "ah" }  or  { "ah", rare = true }
--            { "chain", KEY [, turn-in number] }  { "rep", FACTION, standing 5-8 [, "Npc", ZONE] }
--            { "honor" }                          { "rank", number, seal = true }
--            { "raid", ZONE, "Boss" }             { "world", "Npc", ZONE } (a rare enemy outside)
-- A boss is a name, "several bosses" or "trash".
local Data = { classes = {} }
ns.Data = Data

Data.LISTS = { "preraid", "pvp", "raid" }

-- Dungeons, with the lowest level of their group finder range: it orders
-- them in the route. A zone missing here is a place in the open world.
Data.DUNGEONS = {
    MARA = 46,
    TEMPLE = 50,
    BRD = 52,
    DM = 54,
    BLACKMAW = 55,
    BRS = 55,
    STRAT = 58,
    SCHOLO = 58,
    SHAPERS = 58,
}

function Data.Register(token, class)
    Data.classes[token] = class
end

function Data.Class(token)
    return token and Data.classes[token] or nil
end

function Data.Spec(class, key)
    if not class then return nil end
    for _, spec in ipairs(class.specs) do
        if spec.key == key then return spec end
    end
    return nil
end

-- A note or any { enUS, frFR } pair, in the client's language.
function Data.Text(pair)
    if type(pair) ~= "table" then return pair end
    local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
    return pair[locale] or pair.enUS
end

-- Every item id of a class, as a set: what the bank scan keeps.
function Data.Ids(class)
    local ids = {}
    for _, spec in ipairs(class.specs) do
        for _, list in pairs(spec.lists) do
            for _, slot in ipairs(list.slots) do
                for _, item in ipairs(slot) do ids[item[1]] = true end
            end
        end
    end
    return ids
end

---------------------------------------------------------------------------
-- Effort: where a piece sits in the route
---------------------------------------------------------------------------

-- Lower is easier. Solo quests and vendors first, then dungeons from the
-- lowest to the highest, then what costs gold (a craft, the auction house),
-- then the long hauls. A run gives its pieces for free, so the list never
-- sends anyone to buy a piece while a dungeon still has one to give. A quest
-- that asks for a dungeon run or a long farm is a "chain", never a "quest"
-- in the world.
local function DungeonTier(zone)
    -- A dungeon missing from DUNGEONS counts as a level 60 one.
    return 30 + ((Data.DUNGEONS[zone] or 60) - 40) / 2
end

-- The group a piece is listed under: key, effort, title and, for a dungeon,
-- the level it opens at.
function Data.Group(item)
    local src = item.src
    local kind = src[1]
    if kind == "quest" then
        local zone = src[3]
        if Data.DUNGEONS[zone] then
            -- A quest reward is certain, a drop is not: it goes first.
            return "zone:" .. zone, DungeonTier(zone) - 0.25, L["ZONE_" .. zone], Data.DUNGEONS[zone]
        end
        return "quests", 10, L.GROUP_QUESTS
    elseif kind == "vendor" then
        return "vendor", 12, L.GROUP_VENDOR
    elseif kind == "ah" and src.rare then
        -- A rare world drop: on sale now and then, at a price few can pay.
        return "worlddrop", 48, L.GROUP_WORLDDROP
    elseif kind == "craft" or kind == "ah" then
        return "craft", 42, L.GROUP_CRAFT
    elseif kind == "dungeon" then
        local zone = src[2]
        return "zone:" .. zone, DungeonTier(zone), L["ZONE_" .. zone], Data.DUNGEONS[zone]
    elseif kind == "world" then
        return "world", 44, L.GROUP_WORLD
    elseif kind == "chain" then
        return "chain", 45, L.GROUP_CHAIN
    elseif kind == "token" then
        return "token", 50, L.GROUP_TOKEN
    elseif kind == "rep" then
        return "rep:" .. src[2], 55 + (src[3] or 0), L.GROUP_REP:format(L["FACTION_" .. src[2]])
    elseif kind == "honor" then
        return "honor", 65, L.GROUP_HONOR
    elseif kind == "rank" then
        return "rank:" .. src[2], 70 + src[2], L.GROUP_RANK:format(src[2])
    elseif kind == "raid" then
        return "raid:" .. src[2], 90, L["ZONE_" .. src[2]]
    end
    return "other", 99, "?"
end

function Data.Effort(item)
    local _, tier = Data.Group(item)
    return tier
end

local function Boss(name)
    if name == "several bosses" then return L.BOSS_SEVERAL end
    if name == "trash" then return L.BOSS_TRASH end
    return name
end

-- One line saying where a piece comes from. `short` leaves out what the
-- group title already says (the dungeon's name).
function Data.SourceText(item, short)
    local src = item.src
    local kind = src[1]
    if kind == "quest" then
        if short and Data.DUNGEONS[src[3]] then return L.SRC_QUEST:format(src[2]) end
        return L.SRC_QUEST:format(src[2]) .. " (" .. L["ZONE_" .. src[3]] .. ")"
    elseif kind == "vendor" then
        return L.SRC_VENDOR:format(src[2], L["ZONE_" .. src[3]])
    elseif kind == "token" then
        return L.SRC_TOKEN:format(src[2], L["ZONE_" .. src[3]], L["CUR_" .. src[4]])
    elseif kind == "craft" then
        -- A craft that binds when picked up cannot be bought from a crafter.
        return (item.boe and L.SRC_CRAFT or L.SRC_CRAFT_BOP):format(L["PROF_" .. src[2]])
    elseif kind == "ah" then
        return src.rare and L.SRC_AH_RARE or L.SRC_AH
    elseif kind == "dungeon" then
        if short then return Boss(src[3]) end
        return L["ZONE_" .. src[2]] .. ", " .. Boss(src[3])
    elseif kind == "chain" then
        if src[3] then return L["CHAIN_" .. src[2] .. "_STEP"]:format(src[3]) end
        return L["CHAIN_" .. src[2]]
    elseif kind == "rep" then
        local standing = L["STANDING_" .. (src[3] or 0)]
        if src[4] then
            return L.SRC_REP_VENDOR:format(L["FACTION_" .. src[2]], standing, src[4], L["ZONE_" .. src[5]])
        end
        return L.SRC_REP:format(L["FACTION_" .. src[2]], standing)
    elseif kind == "honor" then
        return L.SRC_HONOR
    elseif kind == "rank" then
        return (src.seal and L.SRC_RANK_SEAL or L.SRC_RANK):format(src[2])
    elseif kind == "world" then
        return L.SRC_WORLD:format(src[2], L["ZONE_" .. src[3]])
    elseif kind == "raid" then
        if short then return Boss(src[3]) end
        return L.SRC_RAID:format(L["ZONE_" .. src[2]], Boss(src[3]))
    end
    return "?"
end
