-- Offline tests for GearPath: loads the real addon files against a mocked WoW
-- API (worn items, bags, bank, item cache, frames).
-- Run: luajit tests/run.lua   (from the repo root)

local passed, failed = 0, 0
local current = "?"

local function check(condition, message)
    if condition then
        passed = passed + 1
    else
        failed = failed + 1
        print(("FAIL [%s] %s"):format(current, message or "assertion"))
    end
end

local function eq(actual, expected, message)
    check(actual == expected,
        ("%s: expected %s, got %s"):format(message or "value", tostring(expected), tostring(actual)))
end

local function test(name, fn)
    current = name
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then
        failed = failed + 1
        print(("FAIL [%s] threw: %s"):format(name, err))
    end
end

---------------------------------------------------------------------------
-- The mocked game
---------------------------------------------------------------------------

local world          -- what the character has, reset by NewGame
local chat = {}
local timers = {}

-- A frame, a texture or a font string: every method exists and does nothing,
-- except the few the tests read back.
local function Widget(kind, name)
    local self = { kind = kind, name = name, shown = true, scripts = {}, children = {}, alpha = 1 }
    local methods = {}
    function methods:Show() self.shown = true end
    function methods:Hide() self.shown = false end
    function methods:IsShown() return self.shown end
    function methods:SetText(text) self.text = text end
    function methods:GetText() return self.text end
    function methods:SetTexture(texture) self.texture = texture end
    function methods:SetHeight(height) self.height = height end
    function methods:GetHeight() return self.height end
    function methods:SetWidth(width) self.width = width end
    function methods:GetWidth() return self.width or 140 end
    function methods:SetSize(width, height) self.width, self.height = width, height end
    function methods:SetAlpha(alpha) self.alpha = alpha end
    function methods:SetScript(event, fn) self.scripts[event] = fn end
    function methods:GetScript(event) return self.scripts[event] end
    function methods:GetStringHeight() return 14 * select(2, (self.text or ""):gsub("\n", "\n")) + 14 end
    function methods:GetLeft() return 100 end
    function methods:GetTop() return 700 end
    function methods:GetCenter() return 500, 500 end
    function methods:GetEffectiveScale() return 1 end
    function methods:RegisterEvent(event)
        if event == "NOT_A_REAL_EVENT" then error("unknown event") end
        self.events = self.events or {}
        self.events[event] = true
    end
    function methods:CreateTexture() return Widget("Texture") end
    function methods:CreateFontString() return Widget("FontString") end
    function methods:AddLine(text) self.lines = self.lines or {}; self.lines[#self.lines + 1] = text end
    function methods:SetOwner() self.lines = {} end
    function methods:SetItemByID(id) self.lines[#self.lines + 1] = "item " .. id end
    return setmetatable(self, { __index = function(_, key)
        return methods[key] or function() end
    end })
end

local frames = {}

local function NewGame(options)
    options = options or {}
    world = {
        class = options.class or "SHAMAN",
        level = options.level or 60,
        locale = options.locale or "enUS",
        worn = {},              -- slot -> item id
        bags = { [0] = {}, {}, {}, {}, {} },
        bank = {},              -- bag id -> { item ids }
        known = {},             -- item id -> { name, quality }
        shift = false,
    }
    chat, timers, frames = {}, {}, {}
    _G.GearPathDB, _G.GearPathCharDB = nil, nil
    _G.SlashCmdList = {}
    _G.UISpecialFrames = {}
    _G.NUM_BAG_SLOTS, _G.NUM_BANKBAGSLOTS = 4, 7
    _G.ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.44, b = 0.87 }, [4] = { r = 0.64, g = 0.21, b = 0.93 } }
    _G.UIParent = Widget("Frame", "UIParent")
    _G.Minimap = Widget("Frame", "Minimap")
    _G.GameTooltip = Widget("GameTooltip")
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) chat[#chat + 1] = text end }
    _G.CreateFrame = function(kind, name, parent)
        local frame = Widget(kind, name)
        frame.parent = parent
        frames[#frames + 1] = frame
        if name then _G[name] = frame end
        return frame
    end
    _G.GetLocale = function() return world.locale end
    _G.UnitClass = function() return "Class", world.class end
    _G.UnitLevel = function() return world.level end
    _G.UnitFactionGroup = function() return "Horde" end
    _G.GetBuildInfo = function() return "1.60.1", "99999", "Nov 1 2026", 16001 end
    _G.GetTime = function() return 0 end
    _G.date = function() return "12:00:00" end
    _G.IsShiftKeyDown = function() return world.shift end
    _G.GetInventoryItemID = function(_, slot) return world.worn[slot] end
    _G.C_Container = {
        GetContainerNumSlots = function(bag)
            local content = bag <= 4 and world.bags[bag] or world.bank[bag]
            return content and 16 or 0
        end,
        GetContainerItemID = function(bag, slot)
            local content = bag <= 4 and bag >= 0 and world.bags[bag] or world.bank[bag]
            return content and content[slot] or nil
        end,
    }
    _G.C_Item = {
        GetItemInfo = function(id)
            local known = world.known[id]
            if not known then return nil end
            return known[1], "|Hitem:" .. id .. "|h[" .. known[1] .. "]|h", known[2]
        end,
        GetItemIconByID = function(id) return 130000 + id end,
        RequestLoadItemDataByID = function(id) world.requested = world.requested or {}; world.requested[id] = true end,
    }
    _G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    _G.C_AddOns = { GetAddOnMetadata = function() return options.version or "0.1.0" end }
    world.talents, world.traits = options.talents, options.traits
    _G.GetTalentTabInfo = options.talents and function(tab)
        return "Tree", "icon", world.talents[tab] or 0
    end or nil
    -- Trait trees, as Forever has them: options.traits = { { x, ranks bought }, ... }.
    _G.C_ClassTalents = options.traits and { GetActiveConfigID = function() return 7 end } or nil
    _G.C_Traits = options.traits and {
        GetConfigInfo = function(config) return config == 7 and { treeIDs = { 900 } } or nil end,
        GetTreeNodes = function(tree)
            local ids = {}
            if tree == 900 then for index in ipairs(world.traits) do ids[index] = index end end
            return ids
        end,
        GetNodeInfo = function(_, id)
            local node = world.traits[id]
            return node and { posX = node[1], ranksPurchased = node[2], maxRanks = 5 } or nil
        end,
    } or nil
    -- The map: zones by id, the game's own pin, the world map.
    world.zones = { [1422] = "Western Plaguelands", [1423] = "Eastern Plaguelands", [1434] = "Stranglethorn Vale",
        [1444] = "Feralas", [1454] = "Orgrimmar" }
    _G.UiMapPoint = { CreateFromCoordinates = function(mapId, x, y)
        return { uiMapID = mapId, position = { x = x, y = y } }
    end }
    _G.C_Map = {
        GetMapInfo = function(mapId) return world.zones[mapId] and { name = world.zones[mapId] } or nil end,
        CanSetUserWaypointOnMap = function(mapId) return not world.noPin end,
        SetUserWaypoint = function(point) world.pin = point end,
        GetUserWaypoint = function() return world.pin end,
        ClearUserWaypoint = function() world.pin = nil end,
        OpenWorldMap = function(mapId) world.opened = mapId end,
    }
    _G.C_SuperTrack = { SetSuperTrackedUserWaypoint = function(on) world.tracked = on end }
    -- The quest log: quest id -> "on" or "ready".
    world.quests, world.handedIn = {}, {}
    _G.C_QuestLog = {
        IsOnQuest = function(id) return world.quests[id] ~= nil end,
        ReadyForTurnIn = function(id) return world.quests[id] == "ready" end,
        IsQuestFlaggedCompleted = function(id) return world.handedIn[id] == true end,
    }
    _G.TomTom, _G.DropOffAPI = nil, nil
    _G.ChatEdit_InsertLink = function(link) world.linked = link; return true end
    _G.issecretvalue = nil
end

-- Runs what C_Timer.After was given, and what those calls queue in turn.
local function RunTimers()
    for _ = 1, 10 do
        local due = timers
        if #due == 0 then return end
        timers = {}
        for _, fn in ipairs(due) do fn() end
    end
end

local FILES = { "Locales.lua", "Data.lua", "Data/Shaman.lua", "Places.lua", "Core.lua", "Owned.lua", "Route.lua",
    "Nav.lua", "Focus.lua", "UI.lua", "MinimapButton.lua" }

-- Loads the addon as the game does, in the TOC's order, and logs in.
local function Load(options)
    NewGame(options)
    local ns = {}
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(file))
        chunk("GearPath", ns)
    end
    local events = frames[1]
    ns.Fire = function(event, ...) events.scripts.OnEvent(events, event, ...) end
    ns.Fire("PLAYER_LOGIN")
    RunTimers()
    return ns
end

local function Slash(command)
    SlashCmdList.GEARPATH(command)
    RunTimers()
end

local function Spec(ns, key)
    return ns.Data.Spec(ns.Data.Class("SHAMAN"), key)
end

-- A list of the tests' own, so that a new version of Wowhead's lists does not
-- break a test about the route.
local function Own(...)
    return { key = "own", lists = { preraid = { slots = { ... } } } }
end

local function Never() return false end

local function Having(...)
    local set = {}
    for _, id in ipairs({ ... }) do set[id] = true end
    return function(id) return set[id] == true end
end

-- The step of a slot in a plan (the nth one of that slot when asked).
local function StepOf(plan, slotName, nth)
    local found = {}
    for _, group in ipairs(plan.groups) do
        for _, step in ipairs(group.steps) do
            if step.slot == slotName and not step.standin then found[#found + 1] = { step, group } end
        end
    end
    table.sort(found, function(a, b) return a[1].order < b[1].order end)
    local hit = found[nth or 1]
    if not hit then return nil end
    return hit[1], hit[2]
end

---------------------------------------------------------------------------
-- The TOC
---------------------------------------------------------------------------

test("the TOC lists the files the tests load, in the same order", function()
    local listed = {}
    for line in io.lines("GearPath.toc") do
        if line:match("%.lua%s*$") then listed[#listed + 1] = (line:gsub("\\", "/"):gsub("%s+$", "")) end
    end
    eq(#listed, #FILES, "file count")
    for index, file in ipairs(FILES) do eq(listed[index], file, "file " .. index) end
end)

---------------------------------------------------------------------------
-- The lists
---------------------------------------------------------------------------

local KINDS = {
    quest = true, dungeon = true, vendor = true, token = true, craft = true, ah = true, chain = true,
    rep = true, honor = true, rank = true, raid = true, world = true,
}

for _, locale in ipairs({ "enUS", "frFR" }) do
    test("every piece of every list is well formed and has its words (" .. locale .. ")", function()
        local ns = Load({ locale = locale })
        local class = ns.Data.Class("SHAMAN")
        check(class.checked:match("^%d%d%d%d%-%d%d%-%d%d$"), "checked is a date")
        eq(#class.specs, 3, "specs")
        local items = 0
        for _, spec in ipairs(class.specs) do
            check(rawget(ns.L, "SPEC_" .. spec.key), "spec name " .. spec.key)
            check(type(spec.tab) == "number", "talent tab of " .. spec.key)
            for _, listKey in ipairs(ns.Data.LISTS) do
                local list = spec.lists[listKey]
                check(list, spec.key .. " has the list " .. listKey)
                check(list.updated == nil or list.updated:match("^%d%d%d%d%-%d%d%-%d%d$"), "date of " .. listKey)
                for _, note in ipairs(list.notes or {}) do
                    check(type(note) == "table" and note.enUS and note.frFR, "note in both languages")
                end
                for _, slot in ipairs(list.slots) do
                    check(rawget(ns.L, "SLOT_" .. tostring(slot.slot)), "slot name " .. tostring(slot.slot))
                    check(#slot >= 1, "slot with a piece")
                    for _, item in ipairs(slot) do
                        items = items + 1
                        local where = ("%s/%s/%s"):format(spec.key, listKey, tostring(item[2]))
                        check(type(item[1]) == "number" and item[1] > 0, "id of " .. where)
                        check(type(item[2]) == "string" and item[2] ~= "", "name of " .. where)
                        check(item.lvl == nil or (item.lvl >= 1 and item.lvl <= 60), "level of " .. where)
                        check(type(item.src) == "table" and KINDS[item.src[1]], "source kind of " .. where)
                        local key, tier, title = ns.Data.Group(item)
                        check(type(key) == "string" and type(tier) == "number" and tier < 99, "group of " .. where)
                        check(not title:match("^[A-Z]+_"), "group title of " .. where .. ": " .. title)
                        for _, short in ipairs({ false, true }) do
                            local text = ns.Data.SourceText(item, short)
                            check(type(text) == "string" and text ~= "?" and not text:match("[A-Z]+_[A-Z0-9_]+"),
                                "source text of " .. where .. ": " .. tostring(text))
                        end
                        if item.needs then check(rawget(ns.L, "PROF_" .. item.needs), "profession of " .. where) end
                        if list.updated then
                            check(item.grade or slot.slot == "ATTUNE", "Wowhead's word for " .. where)
                        end
                        if item.grade then check(rawget(ns.L, "GRADE_" .. item.grade), "grade of " .. where) end
                        if item.src[1] == "rank" then
                            check(item.src[2] >= 1 and item.src[2] <= 14, "rank of " .. where)
                        end
                    end
                end
            end
        end
        check(items > 150, "the lists hold their pieces: " .. items)
    end)
end

test("no slot lists the same piece twice", function()
    local ns = Load()
    for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
        for listKey, list in pairs(spec.lists) do
            for _, slot in ipairs(list.slots) do
                local seen = {}
                for _, item in ipairs(slot) do
                    check(not seen[item[1]], ("%s/%s/%s twice: %d"):format(spec.key, listKey, slot.slot, item[1]))
                    seen[item[1]] = true
                end
            end
        end
    end
end)

test("French words replace the English ones on a French client only", function()
    local french = Load({ locale = "frFR" })
    eq(french.L.LIST_pvp, "JcJ", "French list name")
    eq(french.L.ZONE_DM, "Hache-Tripes", "French dungeon")
    -- Read before the English game replaces this one: a note is read in the
    -- language of the client that is running.
    eq(french.Data.Text({ enUS = "a", frFR = "b" }), "b", "note in French")
    local english = Load({ locale = "enUS" })
    eq(english.L.LIST_pvp, "PvP", "English list name")
    eq(english.L.NOT_A_KEY, "NOT_A_KEY", "a missing key shows itself")
    eq(english.Data.Text({ enUS = "a", frFR = "b" }), "a", "note in English")
    eq(english.Data.Text({ enUS = "a" }), "a", "English when a language is missing")
end)

---------------------------------------------------------------------------
-- The route
---------------------------------------------------------------------------

test("best mode aims for the first piece of each slot", function()
    local ns = Load()
    for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
        local list = spec.lists.preraid
        local slots = ns.Route.Slots(list, Never)
        local plan = ns.Route.Build(spec, "preraid", "best", Never, 60)
        eq(plan.done, 0, "nothing done")
        eq(plan.total, #slots, "one step per slot")
        eq(plan.updated, list.updated, "the date of the list")
        for _, name in ipairs({ "HEAD", "WRIST", "FEET" }) do
            for _, slot in ipairs(slots) do
                if slot.slot == name then eq(StepOf(plan, name).item[1], slot[1][1], spec.key .. " " .. name) end
            end
        end
    end
    local plan = ns.Route.Build(Spec(ns, "restoration"), "preraid", "best", Never, 60)
    local _, group = StepOf(plan, "WRIST")
    eq(group.key, "zone:SCHOLO", "listed under its dungeon")
end)

test("a two-hand weapon takes the place of the main hand and the off hand", function()
    local ns = Load()
    local spec = Own(
        { slot = "MAINHAND", { 1, "Mace", src = { "dungeon", "SCHOLO", "x" } },
            { 5, "Old mace", src = { "dungeon", "SCHOLO", "x" } } },
        { slot = "OFFHAND", { 2, "Shield", src = { "dungeon", "SCHOLO", "x" } } },
        { slot = "TWOHAND", { 3, "Great staff", src = { "dungeon", "SCHOLO", "x" } },
            { 4, "Staff", src = { "dungeon", "SCHOLO", "x" } } })
    local function Plan(...) return ns.Route.Build(spec, "preraid", "best", Having(...), 60) end
    local plan = Plan()
    eq(plan.total, 2, "the pair when nothing is held")
    check(not StepOf(plan, "TWOHAND"), "without the two-hand")
    eq(StepOf(plan, "MAINHAND").twoHand, spec.lists.preraid.slots[3], "the main hand knows the other way")
    eq(StepOf(plan, "OFFHAND").twoHand, nil, "said once")
    plan = Plan(4)
    eq(plan.total, 1, "the two-hand alone for who holds one")
    eq(StepOf(plan, "TWOHAND").item[1], 3, "and the better one to aim for")
    plan = Plan(3)
    eq(plan.done, 1, "done with the best one")
    plan = Plan(4, 2)
    eq(plan.total, 2, "a better shield held: the pair")
    plan = Plan(5, 3)
    eq(plan.done, 1, "the best staff wins over an old mace")
    eq(plan.total, 1, "and fills the weapons")
    -- A list with one side only shows it.
    plan = ns.Route.Build(Own({ slot = "TWOHAND", { 3, "Staff", src = { "ah" } } }), "preraid", "best", Never, 60)
    eq(plan.total, 1, "a two-hand list")
end)

test("groups go from the easiest source to the hardest", function()
    local ns = Load()
    local plan = ns.Route.Build(Spec(ns, "restoration"), "preraid", "best", Never, 60)
    local last = 0
    for _, group in ipairs(plan.groups) do
        check(group.tier >= last, group.key .. " is not before an easier group")
        last = group.tier
    end
    plan = ns.Route.Build(Spec(ns, "enhancement"), "preraid", "best", Never, 60)
    local position = {}
    for index, group in ipairs(plan.groups) do position[group.key] = index end
    check(position["zone:BRD"] < position["zone:SCHOLO"], "Blackrock Depths before Scholomance")
    check(position["zone:SCHOLO"] < position["craft"], "dungeons before what costs gold")
    check(position["craft"] < position["chain"], "gold before the long quest lines")
    check(position["chain"] < position["token"], "long quest lines before the dungeon currency")
    check(position["token"] < position["rep:FROSTWOLF"], "reputation last")
    local fast = ns.Route.Build(Spec(ns, "restoration"), "preraid", "fast", Never, 60)
    eq(fast.groups[1].key, "quests", "quests in the world first")
    local rare = { 1, "x", src = { "world", "The Windreaver", "SILITHUS" } }
    local key, tier = ns.Data.Group(rare)
    eq(key, "world", "a rare enemy has its own group")
    check(tier > ns.Data.Effort({ 1, "x", src = { "craft", "LW" } }), "after what costs gold")
    eq(ns.Data.SourceText(rare), "The Windreaver, a rare enemy (Silithus)", "and says who and where")
end)

test("fast mode takes the easiest piece of the slot", function()
    local ns = Load()
    local spec = Own({ slot = "HANDS",
        { 1, "Far", src = { "rep", "FROSTWOLF", 8 } },
        { 2, "Bought", boe = true, src = { "craft", "LW" } },
        { 3, "Dropped", src = { "dungeon", "SCHOLO", "x" } },
        { 4, "Dropped too", src = { "dungeon", "SCHOLO", "y" } } })
    eq(StepOf(ns.Route.Build(spec, "preraid", "best", Never, 60), "HANDS").item[1], 1, "best: the first")
    eq(StepOf(ns.Route.Build(spec, "preraid", "fast", Never, 60), "HANDS").item[1], 3,
        "fast: a dungeon drop before a craft, the better one on a tie")
    for _, real in ipairs(ns.Data.Class("SHAMAN").specs) do
        for _, group in ipairs(ns.Route.Build(real, "preraid", "fast", Never, 60).groups) do
            for _, step in ipairs(group.steps) do
                for _, rung in ipairs(step.ladder) do
                    if not rung.needs then
                        check(ns.Data.Effort(step.item) <= ns.Data.Effort(rung),
                            real.key .. " " .. step.slot .. ": nothing easier is left in the slot")
                    end
                end
            end
        end
    end
end)

test("a long haul comes with something to wear meanwhile", function()
    local ns = Load()
    local spec = Own(
        { slot = "TWOHAND", { 1, "Grind", long = true, src = { "rep", "FROSTWOLF", 8 } },
            { 2, "Dropped", src = { "dungeon", "BRS", "x" } }, { 3, "Easy", src = { "dungeon", "BRD", "x" } } },
        { slot = "WRIST", { 4, "Line", src = { "chain", "T05", 1 } }, { 5, "Beast", src = { "dungeon", "BRS", "y" } } },
        { slot = "HEAD", { 6, "Bought", src = { "craft", "LW" } }, { 7, "Dropped", src = { "dungeon", "BRD", "z" } } })
    local function Standins(plan)
        local bySlot = {}
        for _, group in ipairs(plan.groups) do
            for _, step in ipairs(group.steps) do
                if step.standin then bySlot[step.slot] = step.item[1] end
            end
        end
        return bySlot
    end
    local plan = ns.Route.Build(spec, "preraid", "best", Never, 60)
    local standins = Standins(plan)
    eq(standins.TWOHAND, 3, "the easiest weapon until the reputation one")
    eq(standins.WRIST, 5, "a dungeon drop until the quest line's")
    eq(standins.HEAD, nil, "no stand-in for a piece that is not a long haul")
    eq(plan.total, 3, "not counted: the slot is still one slot")
    -- Holding one: it is no longer suggested, the target says so.
    plan = ns.Route.Build(spec, "preraid", "best", Having(2), 60)
    local step = StepOf(plan, "TWOHAND")
    eq(step.item[1], 1, "still aims for the best")
    eq(step.have[1], 2, "and says what is held")
    eq(Standins(plan).TWOHAND, nil, "no stand-in left for the weapon")
end)

test("an epic PvP piece lists the blue piece it is made from", function()
    local ns = Load()
    local plan = ns.Route.Build(Spec(ns, "restoration"), "pvp", "best", Never, 60)
    local blue, weapon
    for _, group in ipairs(plan.groups) do
        for _, step in ipairs(group.steps) do
            if step.standin and step.slot == "SHOULDER" then blue = step end
            if step.standin and step.slot == "MAINHAND" then weapon = step end
        end
    end
    eq(blue and blue.item[1], 273360, "Premier Ringmail Pauldrons under the rank 12 shoulders")
    eq(StepOf(plan, "SHOULDER").item[1], 273351, "the epic shoulders stay the aim")
    eq(weapon and weapon.item[1], 18491, "a quest weapon until rank 14")
end)

test("a quest that needs a dungeon or a long farm is never listed as an easy quest", function()
    local ns = Load()
    for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
        for listKey, list in pairs(spec.lists) do
            for _, slot in ipairs(list.slots) do
                for _, item in ipairs(slot) do
                    local where = ("%s/%s/%s"):format(spec.key, listKey, item[2])
                    local key, tier = ns.Data.Group(item)
                    if item[2]:match("The Five Thunders") then
                        eq(key, "chain", "Tier 0.5 piece " .. where)
                        check(item.src[3] and item.src[3] >= 1 and item.src[3] <= 4, "turn-in number of " .. where)
                    end
                    check(item.src[1] ~= "vendor", "no vendor sells " .. where)
                    if key == "quests" then check(tier == 10, "tier of " .. where) end
                end
            end
        end
    end
    local wrists = { 227001, "Bindings of The Five Thunders", src = { "chain", "T05", 1 } }
    eq(ns.Data.SourceText(wrists), "Tier 0.5, turn-in 1 of 4 (Mokvar, Orgrimmar)", "the turn-in is named")
    local staff = { 812, "Glowing Brightwood Staff", boe = true, src = { "ah", rare = true } }
    eq(select(1, ns.Data.Group(staff)), "worlddrop", "a rare world drop has its own group")
    check(ns.Data.Effort(staff) > ns.Data.Effort({ 1, "x", src = { "dungeon", "SCHOLO", "y" } }), "after the dungeons")
    eq(ns.Data.SourceText({ 1, "x", src = { "craft", "ENCH" } }), "Crafted: Enchanting (binds when picked up)",
        "a craft nobody can sell says so")
    eq(ns.Data.SourceText({ 1, "x", boe = true, src = { "craft", "ENCH" } }), "Crafted: Enchanting", "a craft on sale")
end)

test("a piece has the same facts wherever it is listed", function()
    local ns = Load()
    local function Facts(item)
        local src = item.src
        return table.concat({ item[2], tostring(item.lvl), tostring(item.boe), tostring(item.needs), tostring(src[1]),
            tostring(src[2]), tostring(src[3]), tostring(src[4]), tostring(src.seal), tostring(src.rare) }, "|")
    end
    local seen = {}
    for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
        for listKey, list in pairs(spec.lists) do
            for _, slot in ipairs(list.slots) do
                for _, item in ipairs(slot) do
                    local facts = Facts(item)
                    if seen[item[1]] then
                        eq(facts, seen[item[1]], ("%d in %s/%s"):format(item[1], spec.key, listKey))
                    end
                    seen[item[1]] = facts
                end
            end
        end
    end
end)

test("a piece that needs a profession is not asked of everyone", function()
    local ns = Load()
    local spec = Own({ slot = "WAIST", { 1, "Tailor's", needs = "TAILOR", src = { "craft", "TAILOR" } },
        { 2, "Anyone's", src = { "craft", "LW" } } })
    local waist = StepOf(ns.Route.Build(spec, "preraid", "best", Never, 60), "WAIST")
    eq(waist.item[1], 2, "another belt is aimed for")
    -- A tailor who wears it has the slot done.
    waist = StepOf(ns.Route.Build(spec, "preraid", "best", Having(1), 60), "WAIST")
    check(waist.done, "done for who wears it")
    eq(waist.item[1], 1, "and shows it")
end)

test("owning the piece, or a better one, finishes the slot", function()
    local ns = Load()
    local spec = Own({ slot = "LEGS", { 1, "Best", src = { "craft", "LW" } }, { 2, "Next", src = { "dungeon", "DM", "x" } } },
        { slot = "HEAD", { 3, "Head", src = { "craft", "LW" } } })
    local plan = ns.Route.Build(spec, "preraid", "best", Having(1, 3), 60)
    eq(plan.done, 2, "two slots done")
    check(StepOf(plan, "LEGS").done, "legs")
    -- A lesser piece does not finish the slot in best mode...
    plan = ns.Route.Build(spec, "preraid", "best", Having(2), 60)
    local legs = StepOf(plan, "LEGS")
    check(not legs.done, "the second one is not the best")
    eq(legs.have[1], 2, "but it is noted")
    -- ...and the best piece finishes it in fast mode too.
    plan = ns.Route.Build(spec, "preraid", "fast", Having(1), 60)
    check(StepOf(plan, "LEGS").done, "the best one counts in fast mode")
end)

test("finished groups sink, finished steps go last in their group", function()
    local ns = Load()
    local spec = Own({ slot = "HEAD", { 1, "a", src = { "dungeon", "BRD", "x" } } },
        { slot = "NECK", { 2, "b", src = { "dungeon", "SCHOLO", "x" } } },
        { slot = "FEET", { 3, "c", src = { "dungeon", "SCHOLO", "y" } } })
    local groups = ns.Route.Build(spec, "preraid", "best", Having(1, 2), 60).groups
    eq(groups[1].key, "zone:SCHOLO", "what is left comes first")
    eq(groups[#groups].todo, 0, "the finished group is last")
    eq(groups[1].steps[1].item[1], 3, "the piece to get first")
    check(groups[1].steps[2].done, "the one held after it")
end)

test("both rings and both trinkets are steps of their own", function()
    local ns = Load()
    local plan = ns.Route.Build(Spec(ns, "restoration"), "preraid", "best", Having(16058), 60)
    local first, second = StepOf(plan, "FINGER", 1), StepOf(plan, "FINGER", 2)
    check(first.done, "Fordring's Seal is the first ring")
    check(second and not second.done, "the second ring is still to get")
    check(StepOf(plan, "TRINKET", 2), "two trinkets")
end)

test("a piece above the character's level is marked", function()
    local ns = Load()
    local spec = Spec(ns, "restoration")
    local plan = ns.Route.Build(spec, "pvp", "fast", Never, 46)
    local shield = StepOf(plan, "OFFHAND")
    eq(shield.item[1], 17718, "fast: the Maraudon buckler before the crafted shield")
    check(shield.locked, "level 48 is above 46")
    plan = ns.Route.Build(spec, "pvp", "fast", Never, 60)
    check(not StepOf(plan, "OFFHAND").locked, "wearable at 60")
end)

test("the next step is the easiest source with a piece to go and get", function()
    local ns = Load()
    local spec = Spec(ns, "restoration")
    local plan = ns.Route.Build(spec, "preraid", "best", Never, 60)
    local nextUp = ns.Route.Next(plan)
    eq(nextUp.group, plan.groups[1], "the first group, at level 60 with nothing owned")
    eq(#nextUp.steps, plan.groups[1].todo, "all its pieces")
    -- Owning the pieces of the first group moves on to the second.
    local owned = {}
    for _, step in ipairs(plan.groups[1].steps) do owned[#owned + 1] = step.item[1] end
    local later = ns.Route.Build(spec, "preraid", "best", Having(unpack(owned)), 60)
    local after = ns.Route.Next(later)
    check(after.group.key ~= plan.groups[1].key, "the next group once the first is done: " .. after.group.key)
    check(after.group.todo > 0, "which has something left")
    for _, step in ipairs(after.steps) do check(not step.done, "only pieces still to get") end
    -- A dungeon above the character's level is passed over.
    for _, level in ipairs({ 40, 50, 56 }) do
        local low = ns.Route.Next(ns.Route.Build(spec, "preraid", "best", Never, level))
        check(not low.group.level or low.group.level <= level, "no closed dungeon at " .. level)
        for _, step in ipairs(low.steps) do
            check(not step.locked, "no piece above level " .. level)
        end
    end
    -- Everything owned: nothing next.
    local all = ns.Route.Build(spec, "preraid", "best", function() return true end, 60)
    eq(ns.Route.Next(all), nil, "a finished list has no next step")
end)

test("when all that is left asks for more levels, the next step says which", function()
    local ns = Load()
    local group = { key = "zone:STRAT", title = "Stratholme", level = 58, todo = 1, steps = {
        { item = { 1, "A", lvl = 57 }, done = false, locked = false },
    } }
    local other = { key = "zone:BRD", title = "Blackrock Depths", level = 52, todo = 1, steps = {
        { item = { 2, "B", lvl = 55 }, done = false, locked = true },
    } }
    local nextUp = ns.Route.Next({ level = 50, groups = { group, other } })
    eq(#nextUp.steps, 0, "no piece to get now")
    eq(nextUp.group, other, "the group that opens first")
    eq(nextUp.level, 55, "at the level of its piece")
end)

test("the PvP list goes blue with honor, then epic by rank", function()
    local ns = Load()
    local spec = Spec(ns, "restoration")
    local fast = ns.Route.Build(spec, "pvp", "fast", Never, 60)
    local best = ns.Route.Build(spec, "pvp", "best", Never, 60)
    eq(StepOf(fast, "CHEST").item[1], 273357, "fast: the blue chest")
    eq(StepOf(best, "CHEST").item[1], 273348, "best: the epic chest")
    local _, group = StepOf(best, "CHEST")
    eq(group.key, "rank:13", "under rank 13")
    local position = {}
    for index, entry in ipairs(best.groups) do position[entry.key] = index end
    check(position["rank:2"] < position["rank:8"] and position["rank:8"] < position["rank:13"]
        and position["rank:13"] < position["rank:14"], "ranks in order")
    -- The blue chest in the bank: the epic one says so.
    local plan = ns.Route.Build(spec, "pvp", "best", Having(273357), 60)
    eq(StepOf(plan, "CHEST").have[1], 273357, "blue chest noted")
end)

test("the raid list is Wowhead's, or waits for it and says so", function()
    local ns = Load()
    for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
        local plan = ns.Route.Build(spec, "raid", "best", Never, 60)
        eq(StepOf(plan, "ATTUNE").item[1], 16309, spec.key .. ": the access to Onyxia")
        if spec.lists.raid.updated then
            check(plan.total > 10, spec.key .. ": a piece per slot")
        else
            eq(plan.total, 1, spec.key .. ": only the access")
            check(plan.notes[1].enUS:match("not listed here yet") or plan.notes[1].enUS:match("none is listed"),
                "the note says the loot is missing")
        end
    end
    local drop = { 1, "x", src = { "raid", "HYJAL", "Kathris" } }
    eq(ns.Data.SourceText(drop), "Hyjal Summit: Kathris", "a raid drop names the raid and the boss")
    eq(ns.Data.SourceText(drop, true), "Kathris", "the boss alone under the raid's title")
    eq(ns.NextTitle({ group = { key = "raid:HYJAL", title = "Hyjal Summit" } }), "Run Hyjal Summit", "a raid to run")
end)

test("the counts of the three lists", function()
    local ns = Load()
    local counts = ns.Route.Counts(Spec(ns, "restoration"), "best", Having(13969, 16309))
    eq(counts.preraid.done, 1, "pre-raid done")
    eq(counts.raid.done, 1, "raid done")
    eq(counts.pvp.done, 0, "pvp done")
    check(counts.pvp.total >= 13, "pvp total")
end)

---------------------------------------------------------------------------
-- What the character has
---------------------------------------------------------------------------

test("worn, carried, banked and ticked pieces are all found", function()
    local ns = Load()
    world.worn[1] = 252561
    world.bags[2][5] = 13969
    ns.Owned.Scan()
    eq(ns.Owned.Where(252561), "worn", "worn")
    eq(ns.Owned.Where(13969), "bags", "in a bag")
    eq(ns.Owned.Where(18510), nil, "not owned")
    -- The bank is read when open and remembered after.
    world.bank[-1] = { 18510, 99999 }
    world.bank[6] = { 16058 }
    ns.Fire("BANKFRAME_OPENED")
    RunTimers()
    eq(ns.Owned.Where(18510), "bank", "in the bank")
    eq(ns.Owned.Where(16058), "bank", "in a bank bag")
    eq(GearPathCharDB.bank[99999], nil, "only list pieces are kept")
    ns.Fire("BANKFRAME_CLOSED")
    world.bank = {}
    ns.Owned.Scan()
    eq(ns.Owned.Where(18510), "bank", "remembered once closed")
    ns.Owned.Toggle(18527)
    eq(ns.Owned.Where(18527), "ticked", "ticked by hand")
    ns.Owned.Toggle(18527)
    eq(ns.Owned.Where(18527), nil, "unticked")
end)

test("the snapshot has what is worn outside the lists, and when the bank was read", function()
    local ns = Load()
    world.worn[5] = 99998
    Slash("debug")
    eq(GearPathDB.debug.worn[5], 99998, "a worn piece no list names")
    eq(GearPathDB.debug.bankRead, nil, "a bank never opened")
    world.bank[-1] = { 18510, 99999 }
    ns.Fire("BANKFRAME_OPENED")
    RunTimers()
    Slash("debug")
    eq(GearPathDB.debug.bankRead.items, 2, "read, with what it held")
    eq(#GearPathDB.log, 0, "nothing logged")
end)

test("the old container API is used when the new one is missing", function()
    local ns = Load()
    _G.C_Container = nil
    _G.GetContainerNumSlots = function() return 4 end
    _G.GetContainerItemID = function(bag, slot) return bag == 0 and slot == 1 and 13969 or nil end
    ns.Owned.Scan()
    eq(ns.Owned.Where(13969), "bags", "found through the old calls")
    _G.GetContainerNumSlots, _G.GetContainerItemID = nil, nil
    ns.Owned.Scan()
    eq(ns.Owned.Where(13969), nil, "no API, no crash")
end)

test("secret values from the client are left alone", function()
    local ns = Load()
    local secret = {}
    _G.issecretvalue = function(value) return value == secret end
    _G.GetInventoryItemID = function() return secret end
    _G.UnitLevel = function() return secret end
    ns.Owned.Scan()
    eq(ns.Owned.Where(252561), nil, "nothing read from a secret")
    eq(ns.PlayerLevel(), nil, "no level from a secret")
end)

test("a new piece is announced once, not what was there at first login", function()
    local ns = Load()
    world.worn[1] = 252561
    ns.Fire("PLAYER_EQUIPMENT_CHANGED")
    RunTimers()
    local first = #chat
    local head = Spec(ns, "elemental").lists.preraid.slots[1][1]
    world.bags[0][1] = head[1]
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#chat, first + 2, "one line for the new piece, one for what comes next")
    check(chat[first + 1]:find(head[2], 1, true), "it names the piece: " .. tostring(chat[first + 1]))
    check(chat[first + 2]:match("Next: .+ %(%d+ to get%)"), "then the next step: " .. tostring(chat[first + 2]))
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#chat, first + 2, "not said twice")
end)

test("several new pieces at once are followed by one next line", function()
    local ns = Load()
    ns.Fire("PLAYER_EQUIPMENT_CHANGED")
    RunTimers()
    local first = #chat
    local slots = Spec(ns, "elemental").lists.preraid.slots
    world.bags[0][1], world.bags[0][2] = slots[1][1][1], slots[2][1][1]
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#chat, first + 3, "two pieces, one next line")
    check(chat[first + 3]:match("Next: "), "the next line comes last: " .. tostring(chat[first + 3]))
    check(not chat[first + 2]:match("Next: "), "and only once")
end)

test("what the bank already held is not announced as new", function()
    local ns = Load()
    ns.Fire("PLAYER_EQUIPMENT_CHANGED")
    RunTimers()
    local before = #chat
    world.bank[-1] = { 18510, 16058 }
    ns.Fire("BANKFRAME_OPENED")
    RunTimers()
    eq(ns.Owned.Where(18510), "bank", "found in the bank")
    eq(#chat, before, "and nothing is said")
    -- Taken out of the bank later: still not news.
    world.bank[-1] = { 16058 }
    world.bags[0][1] = 18510
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#chat, before, "nor when it moves to the bags")
end)

test("a copy that was not packaged calls itself dev", function()
    eq(Load({ version = "@project-version@" }).version, "dev", "the packager's token")
    eq(Load({ version = "0.3.0" }).version, "0.3.0", "a packaged version")
end)

---------------------------------------------------------------------------
-- The choice of spec, list and mode
---------------------------------------------------------------------------

test("the spec comes from the talents, then from the player's pick", function()
    local ns = Load({ talents = { 5, 31, 0 } })
    local _, spec, list, mode = ns.Choice()
    eq(spec.key, "enhancement", "most points")
    eq(list, "preraid", "first list")
    eq(mode, "best", "best by default")
    ns.Choose("spec", "restoration")
    ns.Choose("list", "pvp")
    ns.Choose("mode", "fast")
    _, spec, list, mode = ns.Choice()
    eq(spec.key, "restoration", "picked spec")
    eq(list, "pvp", "picked list")
    eq(mode, "fast", "picked mode")
    GearPathCharDB.spec, GearPathCharDB.list = "gone", "gone"
    _, spec, list = ns.Choice()
    eq(spec.key, "enhancement", "a spec that no longer exists falls back")
    eq(list, "preraid", "a list that no longer exists falls back")
end)

test("Forever's trait tree gives the spec when the talent tabs say nothing", function()
    -- Three tabs side by side: x 0-200, 300-500, 600-800. Most ranks on the right.
    local traits = { { 0, 5 }, { 200, 0 }, { 300, 3 }, { 500, 2 }, { 600, 5 }, { 700, 5 }, { 800, 5 } }
    local ns = Load({ traits = traits })
    local _, spec = ns.Choice()
    eq(spec.key, "restoration", "the third with the most ranks")
    eq(ns.Talents().source, "traits", "read from the trait tree")
    eq(ns.Talents().points[3], 15, "ranks of the third tab")
    eq(ns.Talents().points[1], 5, "ranks of the first tab")
    -- Tabs that answer with zeros (a stub) do not hide the trait tree.
    ns = Load({ traits = traits, talents = { 0, 0, 0 } })
    eq(select(2, ns.Choice()).key, "restoration", "zeros from the tabs: the trait tree is read")
    -- Tabs with points win: they are the direct answer.
    ns = Load({ traits = traits, talents = { 31, 0, 0 } })
    eq(select(2, ns.Choice()).key, "elemental", "the tabs first")
    eq(ns.Talents().source, "tabs", "and the source says so")
    -- A tree without ranks, or one that throws, gives no spec.
    ns = Load({ traits = { { 0, 0 }, { 800, 0 } } })
    eq(ns.Talents().spec, nil, "no rank: no spec")
    ns = Load({ traits = traits })
    C_Traits.GetNodeInfo = function() error("no") end
    ns.ForgetTalents()
    eq(ns.Talents().spec, nil, "a throwing API: no spec")
    eq(select(2, ns.Choice()).key, "elemental", "and the first spec of the class")
    Slash("debug")
    eq(GearPathDB.debug.api["C_Traits.GetNodeInfo"], true, "the snapshot says the trait API exists")
    eq(#GearPathDB.log, 0, "nothing logged")
end)

test("a spec picked by hand holds until the talents change spec", function()
    local ns = Load({ talents = { 0, 5, 31 } })
    Slash("")
    eq(select(2, ns.Choice()).key, "restoration", "the talents' spec first")
    ns.Choose("spec", "elemental")
    eq(select(2, ns.Choice()).key, "elemental", "the pick: planning another spec")
    -- A point spent in the same spec changes nothing.
    world.talents = { 0, 6, 31 }
    ns.Fire("CHARACTER_POINTS_CHANGED")
    RunTimers()
    eq(select(2, ns.Choice()).key, "elemental", "the pick holds while the talents' spec is the same")
    -- The dual spec switch: the talents lead again.
    world.talents = { 5, 31, 0 }
    ns.Fire("ACTIVE_TALENT_GROUP_CHANGED")
    RunTimers()
    eq(select(2, ns.Choice()).key, "enhancement", "the switch lets go of the pick")
    eq(GearPathCharDB.spec, nil, "and forgets it")
    Slash("debug")
    eq(GearPathDB.debug.talentEvents.ACTIVE_TALENT_GROUP_CHANGED, 1, "the snapshot counts the talent events")
    eq(GearPathDB.debug.talents.spec, "enhancement", "and gives the spec read")
    -- Without an event, opening the window reads the talents again.
    world.talents = { 0, 0, 40 }
    Slash("")
    Slash("")
    eq(select(2, ns.Choice()).key, "restoration", "read again on opening")
end)

test("talents that are not loaded yet are asked for again", function()
    local ns = Load({ talents = { 0, 0, 0 } })
    eq(ns.Talents().spec, nil, "nothing at login")
    eq(select(2, ns.Choice()).key, "elemental", "the first spec meanwhile")
    -- The talents arrive, and no event says so.
    world.talents = { 0, 0, 31 }
    eq(select(2, ns.Choice()).key, "restoration", "read on the next ask")
end)

test("a pick from an older version lets go on the next change of spec", function()
    local ns = Load({ talents = { 0, 5, 31 } })
    GearPathCharDB.spec = "elemental"    -- 0.1.0 kept the pick alone
    eq(select(2, ns.Choice()).key, "elemental", "the old pick still shows")
    eq(GearPathCharDB.specFrom, "restoration", "and now knows the talents it was made under")
    world.talents = { 5, 31, 0 }
    ns.Fire("ACTIVE_TALENT_GROUP_CHANGED")
    RunTimers()
    eq(select(2, ns.Choice()).key, "enhancement", "the switch leads again")
end)

test("the snapshot is a copy, with the shape of the trait tree", function()
    local ns = Load({ traits = { { 0, 5 }, { 400, 1 }, { 800, 20 }, { 800, 3 } } })
    ns.Fire("PLAYER_TALENT_UPDATE")
    RunTimers()
    Slash("debug")
    local debug = GearPathDB.debug
    eq(debug.talents.spec, "restoration", "the spec read")
    eq(debug.talents.points[3], 23, "the points per tab")
    eq(debug.traits.nodes, 4, "the nodes of the tree")
    eq(table.concat(debug.traits.xs, ","), "0,400,800", "its distinct x positions, in order")
    eq(debug.talentEvents.PLAYER_TALENT_UPDATE, 1, "the events so far")
    ns.Fire("PLAYER_TALENT_UPDATE")
    eq(debug.talentEvents.PLAYER_TALENT_UPDATE, 1, "a later event does not change the snapshot")
    check(debug.talents ~= ns.Talents(), "nor is the reading the live table")
end)

test("no talent API: the first spec of the class", function()
    local ns = Load()
    local _, spec = ns.Choice()
    eq(spec.key, ns.Data.Class("SHAMAN").specs[1].key, "first spec")
end)

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- Is a frame on screen: itself and all it sits in.
local function Visible(frame)
    while frame do
        if rawget(frame, "shown") == false then return false end
        frame = rawget(frame, "parent")
    end
    return true
end

local function Texts()
    local out = {}
    local function walk(widget)
        if widget.shown == false then return end
        local text = rawget(widget, "text")
        if text and text ~= "" then out[#out + 1] = text end
    end
    for _, frame in ipairs(frames) do
        if Visible(frame) then
            for _, value in pairs(frame) do
                if type(value) == "table" and rawget(value, "kind") == "FontString" then walk(value) end
            end
        end
    end
    return table.concat(out, "\n")
end

local function Rows()
    local out = {}
    for _, frame in ipairs(frames) do
        if rawget(frame, "step") and frame.shown and not rawget(frame, "piece") then out[#out + 1] = frame end
    end
    return out
end

-- The icons of the next step.
local function Pieces()
    local out = {}
    for _, frame in ipairs(frames) do
        if rawget(frame, "piece") and frame.shown then out[#out + 1] = frame end
    end
    return out
end

test("every spec, list and mode draws, in both languages", function()
    for _, locale in ipairs({ "enUS", "frFR" }) do
        local ns = Load({ locale = locale })
        Slash("")
        check(ns.UI.IsShown(), "window open")
        for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
            for _, listKey in ipairs(ns.Data.LISTS) do
                for _, mode in ipairs({ "best", "fast" }) do
                    GearPathCharDB.spec, GearPathCharDB.list, GearPathCharDB.mode = spec.key, listKey, mode
                    ns.UI.Render()
                    local state = ns.UI.State()
                    check(state.lines > 0, ("%s/%s/%s has lines"):format(spec.key, listKey, mode))
                    check(GearPathFrame.height > 100, "the window has a height")
                end
            end
        end
        eq(#chat, 0, "no error line in chat (" .. locale .. ")")
        eq(#GearPathDB.log, 0, "nothing logged (" .. locale .. "): " .. tostring(GearPathDB.log[1]))
    end
end)

test("the window shows names, sources, counts and the date", function()
    local ns = Load({ locale = "frFR" })
    world.known[252561] = { "Couronne vivante", 4 }
    world.worn[1] = 252561
    GearPathCharDB = { spec = "restoration", list = "preraid", mode = "best" }
    Slash("")
    local text = Texts()
    -- The whole list, read page after page.
    for _ = 1, 30 do
        GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1)
        text = text .. "\n" .. Texts()
    end
    check(text:match("Couronne vivante"), "the client's name of a known item")
    check(text:match("Hide of the Wild"), "the English name while the client loads the item")
    check(world.requested[18510], "and the item is asked for")
    check(text:match("Pré%-raid 1/"), "the tab counts")
    check(text:match("1 / %d+ emplacements"), "the progress line")
    check(text:match("Artisanat ou hôtel des ventes"), "a group title")
    check(text:find("Liste de Wowhead, mise à jour le " .. Spec(ns, "restoration").lists.preraid.updated, 1, true),
        "the date of Wowhead's list")
    GearPathCharDB.list = "pvp"
    ns.UI.Render()
    check(Texts():find("Listes vérifiées le " .. ns.Data.Class("SHAMAN").checked, 1, true), "the date of the others")
    check(text:match("obtenu"), "the owned mark")
end)

test("the window opens on the next step and its pieces", function()
    local ns = Load({ locale = "frFR" })
    GearPathCharDB = { spec = "restoration", list = "preraid", mode = "best" }
    Slash("")
    local plan = ns.Route.Build(Spec(ns, "restoration"), "preraid", "best", ns.Owned.Has, 60)
    local nextUp = ns.Route.Next(plan)
    local text = Texts()
    check(text:match("Prochaine étape"), "the label")
    check(text:find(ns.NextTitle(nextUp), 1, true), "what to do: " .. ns.NextTitle(nextUp))
    check(text:match(#nextUp.steps .. " à prendre"), "how many pieces")
    eq(#Pieces(), #nextUp.steps, "one icon per piece")
    eq(Pieces()[1].step.item[1], nextUp.steps[1].item[1], "the first piece first")
    eq(ns.UI.State().next, ns.NextTitle(nextUp), "the snapshot has it")
    -- The icon has the row's tooltip and click.
    local piece = Pieces()[1]
    piece.scripts.OnEnter(piece)
    check(table.concat(GameTooltip.lines, "\n"):find("item " .. piece.step.item[1], 1, true), "the item's tooltip")
    local id = piece.step.item[1]
    piece.scripts.OnClick(piece)
    eq(ns.Owned.Where(id), nil, "a click does not tick the piece")
    check(ns.Focus.Is(id), "it shows the way to it")
    eq(#Pieces(), 0, "in place of the next step")
    ns.Tick(id)
    check(not ns.Focus.Is(id), "a piece that is mine is no longer in focus")
    check(Pieces()[1] == nil or Pieces()[1].step.item[1] ~= id, "and it leaves the next step")
    -- A dungeon reads as an order.
    local dungeon = { group = { key = "zone:STRAT", title = "Stratholme" }, steps = {} }
    eq(ns.NextTitle(dungeon), "Fais Stratholme", "a dungeon to run")
    -- A finished list has no next step.
    GearPathCharDB.ticks = setmetatable({}, { __index = function() return true end })
    ns.UI.Render()
    eq(#Pieces(), 0, "no icon when all is done")
    check(not Texts():match("Prochaine étape"), "nor the block")
    eq(ns.UI.State().next, nil, "nor in the snapshot")
    eq(#GearPathDB.log, 0, "nothing logged: " .. tostring(GearPathDB.log[1]))
end)

test("a character too low for what is left is told the level to reach", function()
    local ns = Load({ level = 20 })
    GearPathCharDB = { spec = "restoration", list = "preraid", mode = "best" }
    -- Everything without a required level is owned: only locked pieces are left.
    local owned = {}
    for _, slot in ipairs(Spec(ns, "restoration").lists.preraid.slots) do
        for _, item in ipairs(slot) do
            if not item.lvl or item.lvl <= 20 then owned[item[1]] = true end
        end
    end
    GearPathCharDB.ticks = owned
    Slash("")
    local plan = ns.Route.Build(Spec(ns, "restoration"), "preraid", "best", ns.Owned.Has, 20)
    local nextUp = ns.Route.Next(plan)
    if nextUp and #nextUp.steps == 0 then
        check(Texts():match("Reach level " .. nextUp.level), "the level to reach")
        eq(#Pieces(), 0, "no icon")
    else
        check(plan.done == plan.total or #nextUp.steps > 0, "or there is still something to get")
    end
    eq(#GearPathDB.log, 0, "nothing logged: " .. tostring(GearPathDB.log[1]))
end)

test("a dual spec switch redraws the next step", function()
    local ns = Load({ talents = { 0, 5, 31 } })
    Slash("")
    check(ns.UI.State().next ~= nil, "a next step for the first spec")
    world.talents = { 5, 31, 0 }
    ns.Fire("ACTIVE_TALENT_GROUP_CHANGED")
    RunTimers()
    local plan = ns.Route.Build(Spec(ns, "enhancement"), "preraid", "best", ns.Owned.Has, 60)
    eq(ns.UI.State().next, ns.NextTitle(ns.Route.Next(plan)), "the next step of the new spec")
end)

test("/gearpath next says the next step and its pieces in chat", function()
    local ns = Load()
    GearPathCharDB = { spec = "restoration", list = "preraid", mode = "best" }
    local plan = ns.Route.Build(Spec(ns, "restoration"), "preraid", "best", ns.Owned.Has, 60)
    local nextUp = ns.Route.Next(plan)
    world.known[nextUp.steps[1].item[1]] = { "Known Piece", 3 }
    local before = #chat
    Slash("next")
    eq(#chat, before + 1 + #nextUp.steps, "one line, then one per piece")
    check(chat[before + 1]:find(ns.NextTitle(nextUp), 1, true), "what to do")
    check(chat[before + 2]:match("|Hitem:" .. nextUp.steps[1].item[1]), "a link for a piece the client knows")
    check(not ns.UI.IsShown(), "the window stays closed")
    GearPathCharDB.ticks = setmetatable({}, { __index = function() return true end })
    Slash("next")
    check(chat[#chat]:match("Everything on this list is yours"), "a finished list says so")
    ns = Load({ class = "WARRIOR" })
    Slash("next")
    check(chat[#chat]:match("No list for your class yet"), "a class without a list says so")
    eq(#GearPathDB.log, 0, "nothing logged")
end)

test("a long list scrolls with the wheel and says what is below", function()
    local ns = Load()
    GearPathCharDB = { spec = "restoration", list = "preraid", mode = "best" }
    Slash("")
    local before = ns.UI.State()
    check(before.lines > 12, "more lines than fit")
    check(Texts():match("more below"), "says there is more")
    local firstRow = Rows()[1].step.item[1]
    GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1)
    eq(ns.UI.State().offset, 2, "two lines down")
    check(Rows()[1].step.item[1] ~= firstRow, "the rows moved")
    for _ = 1, 60 do GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1) end
    check(ns.UI.State().offset < before.lines, "stops at the end")
    check(not Texts():match("more below"), "nothing below at the end")
    for _ = 1, 60 do GearPathFrame.scripts.OnMouseWheel(GearPathFrame, 1) end
    eq(ns.UI.State().offset, 0, "back at the top")
    -- Another list starts from its top.
    GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1)
    ns.Choose("list", "pvp")
    eq(ns.UI.State().offset, 0, "a new list starts at the top")
end)

test("a click on the box ticks a piece, a shift-click on the row links it", function()
    local ns = Load()
    world.known[16309] = { "Drakefire Amulet", 4 }
    GearPathCharDB = { spec = "restoration", list = "raid", mode = "best" }
    Slash("")
    local row = Rows()[1]
    eq(row.step.item[1], 16309, "the one row of the raid list")
    row.box.scripts.OnEnter(row.box)
    check(GameTooltip.lines[1]:match("^Tick it yourself"), "the box says what it does")
    row.box.scripts.OnClick(row.box)
    eq(ns.Owned.Where(16309), "ticked", "ticked")
    check(Texts():match("ticked by you"), "and shown as such")
    check(Texts():match("Everything on this list is yours"), "the list is finished")
    world.shift = true
    row = Rows()[1]
    row.scripts.OnClick(row)
    check(world.linked and world.linked:match("item:16309"), "linked in chat")
    eq(ns.Owned.Where(16309), "ticked", "a shift-click does not untick")
    world.shift = false
    row.scripts.OnClick(row)
    eq(ns.Owned.Where(16309), "ticked", "nor does a click")
    check(not ns.Focus.Is(16309), "and a piece already mine gets no way")
    row.box.scripts.OnClick(row.box)
    eq(ns.Owned.Where(16309), nil, "the box unticks")
    -- A piece that was found is ticked by the game, not by the box.
    world.bags[0][1] = 16309
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    row = Rows()[1]
    row.box.scripts.OnEnter(row.box)
    check(GameTooltip.lines[1]:match("^Ticked on its own"), "the box says so")
    row.box.scripts.OnClick(row.box)
    eq(GearPathCharDB.ticks[16309], nil, "and leaves no tick behind")
end)

test("the tooltip gives the source and the other pieces of the slot", function()
    local ns = Load()
    GearPathCharDB = { spec = "enhancement", list = "preraid", mode = "best" }
    Slash("")
    -- The belt is further down than the window is tall: scroll to it.
    local row
    for _ = 1, 40 do
        for _, candidate in ipairs(Rows()) do
            if candidate.step.slot == "WAIST" then row = candidate end
        end
        if row then break end
        GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1)
    end
    check(row, "the belt row is reached by scrolling")
    row.scripts.OnEnter(row)
    local lines = table.concat(GameTooltip.lines, "\n")
    check(lines:match("item " .. row.step.item[1]), "the game's tooltip of the item")
    check(lines:find("1. " .. row.step.ladder[1][2] .. " (BiS) - ", 1, true), "Wowhead's best first, with its word")
    check(lines:find(row.step.ladder[2][2], 1, true), "and the piece after it")
    check(not lines:match("two%-hand"), "no weapon line on a belt")
    -- The main hand tells the two-hand weapons it stands against.
    GearPathCharDB.spec = "restoration"
    ns.UI.Render()
    row = nil
    for _ = 1, 40 do
        for _, candidate in ipairs(Rows()) do
            if candidate.step.slot == "MAINHAND" then row = candidate end
        end
        if row then break end
        GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1)
    end
    row.scripts.OnEnter(row)
    lines = table.concat(GameTooltip.lines, "\n")
    check(lines:find("Or a two-hand weapon:", 1, true), "the two-hand line")
    check(lines:find(row.step.twoHand[1][2], 1, true), "and its first piece")
    check(lines:match("Click"), "the click hint")
end)

test("an item the client does not have is asked for once and never loops", function()
    local ns = Load()
    local asked = {}
    C_Item.RequestLoadItemDataByID = function(id) asked[id] = (asked[id] or 0) + 1 end
    GearPathCharDB = { spec = "restoration", list = "raid", mode = "best" }
    Slash("")
    eq(asked[16309], 1, "asked when first drawn")
    ns.Fire("GET_ITEM_INFO_RECEIVED", 16309, false)
    eq(#timers, 0, "a failed answer redraws nothing")
    ns.Fire("GET_ITEM_INFO_RECEIVED", 16309, true)
    RunTimers()
    ns.Refresh()
    eq(asked[16309], 1, "not asked again")
end)

test("a window that failed to build is built again on the next try", function()
    local ns = Load()
    local real = CreateFrame
    local calls = 0
    _G.CreateFrame = function(...)
        calls = calls + 1
        if calls == 3 then error("no such template") end
        return real(...)
    end
    Slash("")
    check(not ns.UI.IsShown(), "no half-built window")
    eq(#chat, 1, "the error is said")
    check(GearPathDB.log[1]:match("no such template"), "and logged")
    _G.CreateFrame = real
    Slash("")
    check(ns.UI.IsShown(), "the next try builds it whole")
    check(#Rows() > 0, "with its rows")
end)

test("a class without a list gets a plain message", function()
    local ns = Load({ class = "WARRIOR" })
    Slash("")
    check(ns.UI.IsShown(), "the window still opens")
    check(Texts():match("No list for your class yet"), "and says so")
    eq(#GearPathDB.log, 0, "without an error")
    Slash("debug")
    eq(GearPathDB.debug.classToken, "WARRIOR", "the snapshot still works")
end)

---------------------------------------------------------------------------
-- The piece in focus: where to go, and the arrow
---------------------------------------------------------------------------

-- TomTom as far as the addon uses it. world.arrows: the waypoints in place.
local function WithTomTom()
    world.arrows = {}
    _G.TomTom = {
        AddWaypoint = function(_, mapId, x, y, options)
            local uid = { mapId, x, y, title = options.title }
            world.arrows[#world.arrows + 1] = uid
            world.placed = (world.placed or 0) + 1
            return uid
        end,
        RemoveWaypoint = function(_, uid)
            for index, arrow in ipairs(world.arrows) do
                if arrow == uid then return table.remove(world.arrows, index) end
            end
        end,
    }
end

local KIRTONOS = 13969    -- Loomguard Armbraces: Kirtonos the Herald, Scholomance

for _, locale in ipairs({ "enUS", "frFR" }) do
    test("every piece says where to go or what to do instead (" .. locale .. ")", function()
        local ns = Load({ locale = locale })
        local placeless = { craft = true, ah = true, chain = true, rep = true }
        for _, spec in ipairs(ns.Data.Class("SHAMAN").specs) do
            for listKey, list in pairs(spec.lists) do
                for _, slot in ipairs(list.slots) do
                    for _, item in ipairs(slot) do
                        local where = ("%s/%s/%s"):format(spec.key, listKey, item[2])
                        local place = ns.Places.Of(item)
                        local words = { place.act, place.note }
                        check(place.act ~= "" and place.act ~= "?", "what to do for " .. where)
                        check(#place.stops > 0 or placeless[item.src[1]], "a place for " .. where)
                        for _, stop in ipairs(place.stops) do
                            check(stop.x > 0 and stop.x < 1 and stop.y > 0 and stop.y < 1, "on the map: " .. where)
                            check(type(stop.mapId) == "number" and stop.mapId >= 1411, "a map for " .. where)
                            check(type(stop.name) == "string" and stop.name ~= "", "a name for the stop of " .. where)
                            words[#words + 1] = stop.name
                            words[#words + 1] = stop.act
                        end
                        for _, text in ipairs(words) do
                            check(not text:match("[A-Z]+_[A-Z0-9_]+") and not text:find("%", 1, true),
                                "words of " .. where .. ": " .. text)
                        end
                        if item.src[1] == "quest" then check(#place.stops > 0, "a quest has a place: " .. where) end
                        check(ns.Places.Current(place) == nil or #place.stops > 0, "a stop now for " .. where)
                    end
                end
            end
        end
        -- What has no place: crafts, the auction house, and three named ones.
        eq(#ns.Places.Of({ 1, "x", src = { "chain", "DMF" } }).stops, 0, "Darkmoon tickets")
        eq(#ns.Places.Of({ 1, "x", src = { "chain", "ABYSSAL" } }).stops, 0, "a summoned boss")
        eq(#ns.Places.Of({ 1, "x", src = { "rep", "WATCHERS", 8 } }).stops, 0, "a vendor nobody has placed")
    end)
end

test("a quest leads to its giver, then to the dungeon, then back", function()
    local ns = Load()
    local place = ns.Places.Of({ 15805, "Penelope's Rose", src = { "quest", "Kirtonos the Herald", "SCHOLO" } })
    local stop, index = ns.Places.Current(place)
    eq(stop.name, "Eva Sarkhoff", "the giver while the quest is not in the log")
    eq(index, 1, "the first stop")
    world.quests[5384] = "on"
    eq(ns.Places.Current(place).name, "Scholomance", "then the dungeon")
    world.quests[5384] = "ready"
    stop = ns.Places.Current(place)
    eq(stop.name, "Eva Sarkhoff", "then the giver again")
    eq(stop.act, "Hand in the quest: Kirtonos the Herald.", "to hand it in")
    -- The end of a quest with one stop after the giver.
    place = ns.Places.Of({ 1, "x", src = { "quest", "Work Well Done", "MOUNTHYJAL" } })
    world.quests[93848] = "ready"
    eq(ns.Places.Current(place).name, "Ketharas", "a quest without its own turn-in ends at its last stop")
    -- A quest given inside the dungeon.
    place = ns.Places.Of({ 1, "x", src = { "quest", "The Princess Saved?", "BRD" } })
    eq(ns.Places.Current(place).name, "Blackrock Depths", "the dungeon that gives it")
    world.quests[4004] = "ready"
    eq(ns.Places.Current(place).name, "Thrall", "then Orgrimmar")
    -- Handed in for another reward: no way back to the giver.
    world.quests, world.handedIn = {}, { [5384] = true }
    place = ns.Places.Of({ 15805, "Penelope's Rose", src = { "quest", "Kirtonos the Herald", "SCHOLO" } })
    eq(ns.Places.Current(place), nil, "no stop for a quest already handed in")
    check(place.act:match("already handed in"), "and said")
    world.handedIn = {}
    place = ns.Places.Of({ 1, "x", src = { "quest", "The Princess Saved?", "BRD" } })
    -- A client that says nothing about quests.
    _G.C_QuestLog = nil
    check(ns.Places.Current(place), "still a stop")
end)

test("a click on a row shows where to go, with TomTom's arrow", function()
    local ns = Load()
    WithTomTom()
    GearPathCharDB = { spec = "restoration", list = "preraid", mode = "best" }
    Slash("")
    ns.Focus.Start()
    eq(#world.arrows, 0, "no arrow before a piece is picked")
    local row
    for _ = 1, 40 do
        for _, candidate in ipairs(Rows()) do
            if candidate.step.item[1] == KIRTONOS then row = candidate end
        end
        if row then break end
        GearPathFrame.scripts.OnMouseWheel(GearPathFrame, -1)
    end
    row.scripts.OnClick(row)
    local text = Texts()
    check(text:find("Go to Scholomance", 1, true), "where to go")
    check(text:find("Kill Kirtonos the Herald.", 1, true), "what to do there")
    check(text:find("Western Plaguelands, 70, 76", 1, true), "the zone and the position")
    check(text:find("TomTom's arrow points there.", 1, true), "what points there")
    check(not text:match("Next step"), "in place of the next step")
    eq(ns.UI.State().focus, "Go to Scholomance", "the snapshot has it")
    eq(#world.arrows, 1, "one arrow")
    local arrow = world.arrows[1]
    eq(arrow[1], 1422, "on the right map")
    check(math.abs(arrow[2] - 0.698) < 1e-6 and math.abs(arrow[3] - 0.76) < 1e-6, "in 0..1, not in percent")
    eq(arrow.title, "Scholomance: Loomguard Armbraces", "named after the place and the piece")
    eq(world.pin, nil, "and no pin beside it")
    -- The arrow the player removed by hand does not come back on its own.
    TomTom:RemoveWaypoint(arrow)
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#world.arrows, 0, "left alone")
    ns.FocusOn(KIRTONOS)
    eq(#world.arrows, 1, "until the piece is picked again")
    -- The map button, then the way out.
    GearPathFrame.focus.map.scripts.OnClick()
    eq(world.opened, 1422, "the map opens on the zone")
    check(not GearPathFrame.focus.resume.shown, "nothing to resume")
    GearPathFrame.focus.stop.scripts.OnClick()
    eq(#world.arrows, 0, "Stop removes the arrow")
    check(Texts():match("Next step"), "and the next step is back")
    eq(#GearPathDB.log, 0, "nothing logged: " .. tostring(GearPathDB.log[1]))
end)

test("the way ends when the piece is owned, not when the window closes", function()
    local ns = Load()
    WithTomTom()
    GearPathCharDB.spec = "restoration"
    Slash("")
    ns.FocusOn(KIRTONOS)
    Slash("")
    check(not ns.UI.IsShown(), "window closed")
    eq(#world.arrows, 1, "the arrow stays: it is on the road that it helps")
    ns.Choose("spec", "elemental")
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#world.arrows, 1, "looking at another spec keeps it")
    world.bags[0][1] = KIRTONOS
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#world.arrows, 0, "the piece is in the bags: no arrow left")
    eq(GearPathCharDB.focus, nil, "nor focus")
end)

test("the way comes back after a login, and follows the quest log", function()
    local ns = Load()
    WithTomTom()
    GearPathCharDB.focus = 15805
    ns.Fire("QUEST_ACCEPTED")
    ns.Focus.Start()
    eq(world.arrows[1].title, "Eva Sarkhoff: Penelope's Rose", "the giver first")
    world.quests[5384] = "on"
    ns.Fire("QUEST_ACCEPTED")
    RunTimers()
    eq(#world.arrows, 1, "one arrow at a time")
    eq(world.arrows[1].title, "Scholomance: Penelope's Rose", "the dungeon once the quest is taken")
    world.quests[5384] = "ready"
    ns.Fire("UNIT_QUEST_LOG_CHANGED", "player")
    RunTimers()
    eq(world.arrows[1].title, "Eva Sarkhoff: Penelope's Rose", "back to the giver once it is done")
    -- A piece that left the lists.
    GearPathCharDB.focus = 999999
    ns.Focus.Update()
    eq(#world.arrows, 0, "no arrow to a piece the lists no longer have")
    eq(GearPathCharDB.focus, nil, "forgotten")
end)

test("without TomTom the game's pin points there, and only ours is removed", function()
    local ns = Load()
    Slash("")
    ns.FocusOn(KIRTONOS)
    eq(world.pin and world.pin.uiMapID, 1422, "the pin")
    check(world.tracked, "followed on screen")
    check(Texts():find("The pin on the game's map is there.", 1, true), "and said")
    world.pin = { uiMapID = 1411, position = { x = 0.5, y = 0.5 } }
    ns.FocusOn(nil)
    eq(world.pin and world.pin.uiMapID, 1411, "the player's own pin stays")
    -- Nothing can point there: the sentence stands.
    world.noPin, world.pin = true, nil
    ns.FocusOn(KIRTONOS)
    local text = Texts()
    check(text:find("Go to Scholomance", 1, true), "where to go, without an arrow")
    check(text:find("Nothing can point there", 1, true), "and said")
    eq(ns.Nav.State().via, nil, "nothing placed")
    _G.UiMapPoint, _G.C_Map = nil, nil
    ns.FocusOn(nil)
    ns.FocusOn(KIRTONOS)
    eq(ns.Nav.Mode(), "none", "no map functions at all")
    check(Texts():find("Go to Scholomance", 1, true), "still says where")
end)

test("a piece with no place says what to do instead and leaves the arrow alone", function()
    local ns = Load({ locale = "frFR" })
    WithTomTom()
    GearPathCharDB.spec = "restoration"
    Slash("")
    ns.FocusOn(KIRTONOS)
    ns.FocusOn(18510)
    eq(#world.arrows, 0, "the arrow to the last piece is gone")
    local text = Texts()
    check(text:find("Pas de lieu où aller", 1, true), "no place")
    check(text:find("Achète-la à l'hôtel des ventes, ou demande à un artisan : Travail du cuir.", 1, true),
        "what to do instead")
    check(not GearPathFrame.focus.map.shown, "no map button")
    eq(#GearPathDB.log, 0, "nothing logged: " .. tostring(GearPathDB.log[1]))
end)

test("DropOff's whole trip comes first when DropOff offers it", function()
    local ns = Load()
    WithTomTom()
    local guided, stopped
    local trip = { time = "about 8 min", current = 2, steps = { "Walk to the flight master", "Fly to Hammerfall" } }
    _G.DropOffAPI = {
        major = 1,
        Guide = function(place) guided = place; return true end,
        Stop = function(owner) stopped = owner end,
        State = function(owner) return owner == "GearPath" and trip or nil end,
    }
    Slash("")
    ns.FocusOn(KIRTONOS)
    eq(guided and guided.mapId, 1422, "given to DropOff")
    eq(guided.owner, "GearPath", "under our name")
    eq(#world.arrows, 0, "and no arrow of our own")
    local text = Texts()
    check(text:find("DropOff leads the way: about 8 min", 1, true), "the time")
    check(text:find("2. Fly to Hammerfall", 1, true), "the steps")
    -- A long trip is cut, so that the list keeps its place.
    trip.steps = { "a1", "a2", "a3", "a4", "a5", "a6" }
    guided.onUpdate()
    RunTimers()
    check(Texts():find("4. a4", 1, true) and not Texts():find("a5", 1, true), "four steps")
    check(Texts():find("+2 more", 1, true), "and how many follow")
    trip.steps = { "Walk to the flight master", "Fly to Hammerfall" }
    -- The trip moves on: DropOff says so and the window follows.
    trip.steps[2] = "Fly to Light's Hope Chapel"
    guided.onUpdate()
    RunTimers()
    check(Texts():find("Light's Hope Chapel", 1, true), "redrawn")
    -- DropOff goes back to a hand-in: nothing fights it for the arrow.
    local kept = trip
    trip = nil
    guided.onUpdate()
    ns.Fire("BAG_UPDATE_DELAYED")
    RunTimers()
    eq(#world.arrows, 0, "no arrow against DropOff's")
    check(Texts():find("DropOff went back to your quests.", 1, true), "said")
    check(GearPathFrame.focus.resume.shown, "with a way to take it back")
    trip, guided = kept, nil
    GearPathFrame.focus.resume.scripts.OnClick()
    check(guided, "asked again")
    stopped = nil
    ns.FocusOn(nil)
    eq(stopped, "GearPath", "Stop stops DropOff too")
    -- DropOff refuses, fails, or is another version: TomTom.
    for name, api in pairs({
        refuses = { major = 1, Guide = function() return false end, Stop = Never, State = Never },
        fails = { major = 1, Guide = function() error("boom") end, Stop = Never, State = Never },
        newer = { major = 2, Guide = function() return true end, Stop = Never, State = Never },
    }) do
        _G.DropOffAPI = api
        ns.FocusOn(KIRTONOS)
        eq(#world.arrows, 1, "TomTom when DropOff " .. name)
        ns.FocusOn(nil)
    end
end)

test("after an update without a restart, a click says to restart", function()
    local ns = Load()
    ns.Focus, ns.Places, ns.Nav = nil, nil, nil
    Slash("")
    local row = Rows()[1]
    row.scripts.OnClick(row)
    check(chat[#chat]:match("quit the game and start it again"), "said in chat")
    Slash("debug")
    check(GearPathDB.debug.places == nil, "the snapshot does without them")
    eq(#GearPathDB.log, 0, "nothing logged: " .. tostring(GearPathDB.log[1]))
end)

test("the snapshot names the zone of every place", function()
    local ns = Load()
    WithTomTom()
    ns.FocusOn(KIRTONOS)
    Slash("debug")
    local debug = GearPathDB.debug
    eq(debug.places["dungeon SCHOLO"], "1422 Western Plaguelands 69.8, 76.0", "the client's name")
    eq(debug.places["dungeon MARA"], "1443 ? 29.5, 57.8", "a map the client does not know")
    eq(debug.focus.name, "Loomguard Armbraces", "the piece in focus")
    eq(debug.nav.via, "tomtom", "and what points there")
end)

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------

test("the commands: open, close, minimap, debug, help", function()
    local ns = Load()
    eq(SLASH_GEARPATH1, "/gearpath", "the command")
    Slash("")
    check(ns.UI.IsShown(), "opened")
    Slash("")
    check(not ns.UI.IsShown(), "closed")
    check(ns.MinimapButton.State().shown, "the minimap icon is shown")
    Slash("minimap")
    check(not ns.MinimapButton.State().shown, "hidden")
    Slash("minimap")
    check(ns.MinimapButton.State().shown, "shown again")
    world.worn[1] = 252561
    Slash("debug")
    local debug = GearPathDB.debug
    eq(debug.classToken, "SHAMAN", "class in the snapshot")
    eq(debug.owned[252561], "worn", "owned pieces in the snapshot")
    check(debug.lists.preraid.total > 10, "the lists in the snapshot")
    eq(debug.api["C_Container.GetContainerItemID"], true, "the API that exists")
    eq(debug.api["GetContainerItemID"], false, "the API that does not")
    local lines = #chat
    Slash("what")
    eq(#chat, lines + 4, "help is four lines")
    GearPath_OnAddonCompartmentClick()
    check(ns.UI.IsShown(), "the addon menu opens it too")
end)

test("an error in the window is logged and said once", function()
    local ns = Load()
    Slash("")
    local real = ns.Route.Build
    ns.Route.Build = function() error("boom") end
    ns.Refresh()
    ns.Refresh()
    eq(#chat, 1, "said once")
    check(GearPathDB.log[1]:match("boom"), "logged")
    ns.Route.Build = real
end)

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
