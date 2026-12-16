local ADDON, ns = ...
local L = ns.L

ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
-- A copy that was not packaged still carries the packager's token.
if type(ns.version) ~= "string" or ns.version:find("@", 1, true) then ns.version = "dev" end

local LOG_MAX = 100
local FOCUS_DELAY = 3       -- after the login: TomTom and DropOff finish their own start-up first
local RESCAN_DELAY = 0.3    -- bag events come in bursts: one scan for the lot

---------------------------------------------------------------------------
-- Small helpers shared by every module
---------------------------------------------------------------------------

-- Forever runs on the Midnight engine: some API returns are "secret" and
-- cannot be compared or used in arithmetic by addons.
function ns.Secret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) or false
end

local function Results(ok, ...)
    if ok then return ... end
    return nil
end

-- Calls fn and returns its results, or nil when fn is missing or throws.
function ns.Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    return Results(pcall(fn, ...))
end

function ns.Print(text)
    local line = L.MSG_PREFIX .. tostring(text)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(line)
    else
        print(line)
    end
end

function ns.Log(fmt, ...)
    local db = GearPathDB
    if type(db) ~= "table" then return end
    db.log = type(db.log) == "table" and db.log or {}
    local ok, text = pcall(string.format, fmt, ...)
    local stamp = type(date) == "function" and date("%H:%M:%S") or ""
    db.log[#db.log + 1] = stamp .. " " .. (ok and text or tostring(fmt))
    while #db.log > LOG_MAX do table.remove(db.log, 1) end
end

local function After(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) else fn() end
end

---------------------------------------------------------------------------
-- The character
---------------------------------------------------------------------------

local function ClassToken()
    local _, token = ns.Try(UnitClass, "player")
    return type(token) == "string" and not ns.Secret(token) and token or nil
end

function ns.PlayerLevel()
    local level = ns.Try(UnitLevel, "player")
    return type(level) == "number" and not ns.Secret(level) and level or nil
end

function ns.Class()
    return ns.Data.Class(ClassToken())
end

local function Number(value)
    return type(value) == "number" and not ns.Secret(value) and value or nil
end

-- Points per talent tab, the way the older clients tell: the third value of
-- GetTalentTabInfo there, the fifth on the newer ones.
local function TabPoints(class)
    local points, any = {}, false
    for _, spec in ipairs(class.specs) do
        local _, _, third, _, fifth = ns.Try(GetTalentTabInfo, spec.tab)
        local value = Number(third) or Number(fifth)
        if value then
            points[spec.tab] = value
            any = any or value > 0
        end
    end
    return any and points or nil
end

-- The nodes of the first trait tree that has some: { x, rank } each.
local function TraitNodes(config, trees)
    for _, tree in ipairs(trees) do
        local nodes = {}
        local ids = ns.Try(C_Traits.GetTreeNodes, tree)
        for _, id in ipairs(type(ids) == "table" and ids or {}) do
            local node = ns.Try(C_Traits.GetNodeInfo, config, id)
            local x = type(node) == "table" and Number(node.posX)
            if x then
                nodes[#nodes + 1] = { x = x, rank = Number(node.ranksPurchased) or Number(node.currentRank) or 0 }
            end
        end
        if #nodes > 0 then return nodes end
    end
    return nil
end

-- Forever's talents are a trait tree: the three talent tabs of the class sit
-- side by side in it. The ranks bought are summed per third of its width.
local function TraitPoints()
    if type(C_Traits) ~= "table" then return nil end
    local config = Number(ns.Try(C_ClassTalents and C_ClassTalents.GetActiveConfigID))
    if not config then return nil end
    local info = ns.Try(C_Traits.GetConfigInfo, config)
    local trees = type(info) == "table" and info.treeIDs
    local nodes = type(trees) == "table" and TraitNodes(config, trees)
    if not nodes then return nil end
    local left, right = nodes[1].x, nodes[1].x
    for _, node in ipairs(nodes) do
        if node.x < left then left = node.x end
        if node.x > right then right = node.x end
    end
    if right <= left then return nil end
    local points, any = { 0, 0, 0 }, false
    for _, node in ipairs(nodes) do
        if node.rank > 0 then
            local tab = math.min(3, math.floor((node.x - left) / (right - left) * 3) + 1)
            points[tab] = points[tab] + node.rank
            any = true
        end
    end
    return any and points or nil
end

-- What the talents say: { spec = key or nil, source = "tabs" | "traits" | nil,
-- points = per tab }. Read once, then kept until the talents change.
local talents

function ns.Talents()
    if talents then return talents end
    local class = ns.Class()
    if not class then return {} end
    local points, source = TabPoints(class), "tabs"
    if not points then points, source = TraitPoints(), "traits" end
    -- Nothing read (talents not loaded yet at login, or no point spent) is
    -- not kept: the next call asks again.
    if not points then return {} end
    local read = { points = points, source = source }
    local most
    for _, spec in ipairs(class.specs) do
        local value = points[spec.tab]
        if value and value > 0 and (not most or value > most) then read.spec, most = spec.key, value end
    end
    talents = read
    return talents
end

-- For the debug snapshot: what the trait tree looks like on this client, to
-- check the reading by thirds against it. The distinct x positions, in order.
function ns.TraitShape()
    if type(C_Traits) ~= "table" then return nil end
    local config = Number(ns.Try(C_ClassTalents and C_ClassTalents.GetActiveConfigID))
    local info = config and ns.Try(C_Traits.GetConfigInfo, config)
    local trees = type(info) == "table" and info.treeIDs
    if type(trees) ~= "table" then return { config = config } end
    local nodes = TraitNodes(config, trees) or {}
    local seen, xs = {}, {}
    for _, node in ipairs(nodes) do
        if not seen[node.x] then
            seen[node.x] = true
            xs[#xs + 1] = node.x
        end
    end
    table.sort(xs)
    return { config = config, trees = #trees, nodes = #nodes, xs = xs }
end

function ns.ForgetTalents()
    talents = nil
end

---------------------------------------------------------------------------
-- Saved variables and choices
---------------------------------------------------------------------------

local function InitDB()
    if type(GearPathDB) ~= "table" then GearPathDB = {} end
    if type(GearPathCharDB) ~= "table" then GearPathCharDB = {} end
    GearPathDB.log = type(GearPathDB.log) == "table" and GearPathDB.log or {}
    -- The minimap icon: { hide = true, angle = degrees round the rim }.
    GearPathDB.minimap = type(GearPathDB.minimap) == "table" and GearPathDB.minimap or {}
    local char = GearPathCharDB
    char.ticks = type(char.ticks) == "table" and char.ticks or {}
    char.bank = type(char.bank) == "table" and char.bank or {}
    char.seen = type(char.seen) == "table" and char.seen or {}
end

-- The spec, list and mode on screen. A choice that no longer exists falls
-- back: the talents' spec, the first list, the best pieces.
function ns.Choice()
    local class = ns.Class()
    local char = type(GearPathCharDB) == "table" and GearPathCharDB or {}
    if not class then return nil end
    local fromTalents = ns.Talents().spec
    -- A spec picked by hand (to plan another one) holds until the talents
    -- change spec: a dual spec switch or a respec leads again.
    if char.spec and fromTalents then
        if not char.specFrom then
            -- A pick from before the talents could be read: it holds from now.
            char.specFrom = fromTalents
        elseif fromTalents ~= char.specFrom then
            char.spec, char.specFrom = nil, nil
        end
    end
    local spec = ns.Data.Spec(class, char.spec)
    if not spec then
        spec = ns.Data.Spec(class, fromTalents) or class.specs[1]
    end
    local list = spec.lists[char.list] and char.list or ns.Data.LISTS[1]
    local mode = char.mode == "fast" and "fast" or "best"
    return class, spec, list, mode
end

function ns.Choose(field, value)
    if type(GearPathCharDB) ~= "table" then return end
    GearPathCharDB[field] = value
    -- The talents' spec at the time of the pick: Choice lets go of the pick
    -- when it changes.
    if field == "spec" then GearPathCharDB.specFrom = ns.Talents().spec end
    ns.Refresh()
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local reportedError = false

local function Guarded(what, fn, ...)
    local ok, err = xpcall(fn, function(message)
        return tostring(message) .. "\n" .. (type(debugstack) == "function" and debugstack(2, 6, 0) or "")
    end, ...)
    if not ok then
        ns.Log("%s: %s", what, tostring(err))
        if not reportedError then
            reportedError = true
            ns.Print(L.ERROR:format(what))
        end
    end
    return ok
end

function ns.Refresh()
    if not ns.UI.IsShown() then return end
    Guarded("window", ns.UI.Render)
end

-- Says once when a piece of the lists has just been obtained.
local function Announce()
    local class, spec, _, mode = ns.Choice()
    local seen = type(GearPathCharDB) == "table" and GearPathCharDB.seen
    if not class or type(seen) ~= "table" then return end
    local first = not seen.started
    local news = false
    seen.started = true
    for _, listKey in ipairs(ns.Data.LISTS) do
        local list = spec.lists[listKey]
        for _, slot in ipairs(list and list.slots or {}) do
            for _, item in ipairs(slot) do
                local id = item[1]
                local where = ns.Owned.Where(id)
                if where and where ~= "ticked" and not seen[id] then
                    seen[id] = true
                    -- What was there at the first login is not news, nor is
                    -- what the bank held before it was first opened.
                    if not first and where ~= "bank" then
                        local plan = ns.Route.Build(spec, listKey, mode, ns.Owned.Has, ns.PlayerLevel())
                        ns.Print(L.GOT:format(ns.ItemName(item), L["LIST_" .. listKey], plan.done, plan.total))
                        news = true
                    end
                end
            end
        end
    end
    -- Several pieces at once (a mail, a quest) are followed by one line.
    if news then
        local _, _, listKey = ns.Choice()
        local nextUp = ns.Route.Next(ns.Route.Build(spec, listKey, mode, ns.Owned.Has, ns.PlayerLevel()))
        if nextUp and #nextUp.steps > 0 then
            ns.Print(L.NEXT_CHAT:format(ns.NextTitle(nextUp), #nextUp.steps))
        end
    end
end

-- The arrow follows the piece in focus. (Focus.lua is missing after an
-- update followed by /reload: the game reads a new file only when it is
-- started again.)
local function Follow()
    if ns.Focus then Guarded("focus", ns.Focus.Update) end
end

-- A click on a row: the way to that piece.
function ns.FocusOn(id)
    if not (ns.Focus and ns.Places and ns.Nav) then return ns.Print(L.RESTART) end
    Guarded("focus", ns.Focus.Set, id)
    ns.Refresh()
end

-- A click on a checkbox: the player says the piece is theirs, or not.
function ns.Tick(id)
    ns.Owned.Toggle(id)
    Follow()
    ns.Refresh()
end

local scanPending = false

local function Rescan()
    scanPending = false
    Guarded("scan", function()
        ns.Owned.Scan()
        Announce()
    end)
    Follow()
    ns.Refresh()
end

local function QueueScan()
    if scanPending then return end
    scanPending = true
    After(RESCAN_DELAY, Rescan)
end

-- The item's name in the client's language, or the English one of the lists
-- while the client has not loaded it.
function ns.ItemName(item)
    local name = ns.Try(C_Item and C_Item.GetItemInfo, item[1]) or ns.Try(GetItemInfo, item[1])
    if type(name) == "string" and not ns.Secret(name) and name ~= "" then return name end
    return item[2]
end

-- What the next step asks for, in a few words: "Run Stratholme" for a
-- dungeon, the name of the group for the rest.
function ns.NextTitle(nextUp)
    local group = nextUp.group
    if group.key:find("^zone:") or group.key:find("^raid:") then return L.NEXT_RUN:format(group.title) end
    return group.title
end

-- The next step in chat: what to do, then the pieces it gives.
local function SayNext()
    local _, spec, listKey, mode = ns.Choice()
    if not spec then return ns.Print(L.NO_CLASS) end
    local plan = ns.Route.Build(spec, listKey, mode, ns.Owned.Has, ns.PlayerLevel())
    local nextUp = ns.Route.Next(plan)
    if not nextUp then return ns.Print(plan.total > 0 and L.ALL_DONE or L.EMPTY_LIST) end
    if #nextUp.steps == 0 then return ns.Print(L.NEXT_LEVEL:format(nextUp.level, nextUp.group.title)) end
    ns.Print(L.NEXT_CHAT:format(ns.NextTitle(nextUp), #nextUp.steps))
    for _, step in ipairs(nextUp.steps) do
        local _, link = ns.Try(C_Item and C_Item.GetItemInfo, step.item[1])
        if type(link) ~= "string" or ns.Secret(link) then link = ns.ItemName(step.item) end
        ns.Print(L.NEXT_PIECE:format(L["SLOT_" .. step.slot], link, ns.Data.SourceText(step.item)))
    end
end

---------------------------------------------------------------------------
-- Window, commands
---------------------------------------------------------------------------

function ns.Toggle()
    if ns.UI.IsShown() then
        ns.UI.Hide()
    else
        -- Read again on opening: no talent event is counted on.
        ns.ForgetTalents()
        ns.Owned.Scan()
        if Guarded("window", ns.UI.Show) then ns.Refresh() end
    end
end

local function Copy(source)
    if type(source) ~= "table" then return nil end
    local copy = {}
    for key, value in pairs(source) do copy[key] = value end
    return copy
end

local function Exists(path)
    local value = _G
    for part in path:gmatch("[^.]+") do
        value = type(value) == "table" and value[part] or nil
    end
    return value ~= nil
end

-- Everything needed to understand a bug report, written to the saved
-- variables: read after /reload in WTF/.../SavedVariables/GearPath.lua.
local function Snapshot()
    local class, spec, list, mode = ns.Choice()
    local snapshot = {
        version = ns.version,
        when = type(date) == "function" and date("%Y-%m-%d %H:%M:%S") or nil,
        locale = type(GetLocale) == "function" and GetLocale() or nil,
        build = { ns.Try(GetBuildInfo) },
        classToken = ClassToken(),
        level = ns.PlayerLevel(),
        faction = ns.Try(UnitFactionGroup, "player"),
        spec = spec and spec.key or nil,
        list = list,
        mode = mode,
        -- Which talent events this client fired since login.
        talentEvents = Copy(ns.talentEvents),
        api = {},
        lists = {},
    }
    for _, path in ipairs({
        "GetInventoryItemID", "C_Container.GetContainerNumSlots", "C_Container.GetContainerItemID",
        "GetContainerNumSlots", "GetContainerItemID", "C_Item.GetItemInfo", "GetItemInfo",
        "C_Item.GetItemIconByID", "GetItemIcon", "C_Item.RequestLoadItemDataByID", "GetTalentTabInfo",
        "ChatEdit_InsertLink", "ChatFrameUtil.InsertLink", "issecretvalue", "BackdropTemplateMixin",
        "C_ClassTalents.GetActiveConfigID", "C_Traits.GetConfigInfo", "C_Traits.GetTreeNodes",
        "C_Traits.GetNodeInfo", "C_Map.SetUserWaypoint", "C_Map.OpenWorldMap", "C_QuestLog.IsOnQuest",
        "C_QuestLog.ReadyForTurnIn", "C_QuestLog.IsQuestFlaggedCompleted", "C_QuestLog.IsComplete",
    }) do
        snapshot.api[path] = Exists(path)
    end
    snapshot.worn = ns.Owned.Worn()
    snapshot.bankRead = Copy(type(GearPathCharDB) == "table" and GearPathCharDB.bankRead)
    if class then
        snapshot.owned = ns.Owned.State(ns.Data.Ids(class))
        for _, listKey in ipairs(ns.Data.LISTS) do
            local plan = ns.Route.Build(spec, listKey, mode, ns.Owned.Has, ns.PlayerLevel())
            local groups = {}
            for _, group in ipairs(plan.groups) do
                groups[#groups + 1] = ("%s: %d steps, %d to do"):format(group.key, #group.steps, group.todo)
            end
            local nextUp = ns.Route.Next(plan)
            snapshot.lists[listKey] = {
                done = plan.done,
                total = plan.total,
                updated = plan.updated,
                groups = groups,
                next = nextUp and ("%s: %d steps"):format(nextUp.group.key, #nextUp.steps) or nil,
            }
        end
    end
    if ns.Places and ns.Nav and ns.Focus then
        -- The zone each place is on as this client names it: a wrong map id
        -- shows as a wrong name.
        snapshot.places = {}
        for key, point in pairs(ns.Places.All()) do
            snapshot.places[key] = ("%d %s %.1f, %.1f"):format(point[1], ns.Places.ZoneName(point[1]) or "?",
                point[2], point[3])
        end
        local item, _, stop = ns.Focus.Get()
        snapshot.focus = item and { id = item[1], name = item[2], stop = stop and stop.name, phase = stop and stop.phase }
        snapshot.nav = ns.Nav.State()
        snapshot.trip = ns.Nav.Trip()
    end
    -- The bag numbering of this client, to check the bank scan against.
    if type(Enum) == "table" and type(Enum.BagIndex) == "table" then
        snapshot.bagIndex = {}
        for name, index in pairs(Enum.BagIndex) do snapshot.bagIndex[name] = index end
    end
    snapshot.bagSlots = { NUM_BAG_SLOTS, NUM_BANKBAGSLOTS }
    -- How the talents were read just now, and the points per tab.
    ns.ForgetTalents()
    local read = ns.Talents()
    snapshot.talents = { spec = read.spec, source = read.source, points = Copy(read.points) }
    snapshot.traits = ns.TraitShape()
    snapshot.window = ns.UI.State()
    snapshot.minimap = ns.MinimapButton.State()
    GearPathDB.debug = snapshot
end

local function Slash(message)
    local command = (message or ""):lower():match("^%s*(%S*)")
    if command == "" then
        ns.Toggle()
    elseif command == "minimap" then
        local db = GearPathDB.minimap
        db.hide = not db.hide or nil
        ns.MinimapButton.Refresh()
        ns.Print(db.hide and L.MINIMAP_OFF or L.MINIMAP_ON)
    elseif command == "next" then
        ns.ForgetTalents()
        ns.Owned.Scan()
        Guarded("next", SayNext)
    elseif command == "debug" then
        ns.Owned.Scan()
        if Guarded("debug", Snapshot) then ns.Print(L.DEBUG_DONE) end
    else
        ns.Print(L.HELP_1)
        ns.Print(L.HELP_2)
        ns.Print(L.HELP_3)
        ns.Print(L.HELP_4)
    end
end

function GearPath_OnAddonCompartmentClick()
    ns.Toggle()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local bankOpen = false

local function ScanBank()
    local class = ns.Class()
    if not class or not bankOpen then return end
    Guarded("bank", ns.Owned.ScanBank, ns.Data.Ids(class))
    QueueScan()
end

-- The talents changed: a point spent, a respec or a dual spec switch. Which
-- of these events a client fires is not known ahead: each is counted.
ns.talentEvents = {}
local talentsPending = false

local function TalentsChanged(event)
    ns.talentEvents[event] = (ns.talentEvents[event] or 0) + 1
    ns.ForgetTalents()
    if talentsPending then return end
    talentsPending = true
    After(RESCAN_DELAY, function()
        talentsPending = false
        ns.ForgetTalents()
        ns.Refresh()
    end)
end

local handlers = {
    PLAYER_LOGIN = function()
        InitDB()
        SLASH_GEARPATH1, SLASH_GEARPATH2 = "/gearpath", "/gpath"
        SlashCmdList.GEARPATH = Slash
        Guarded("minimap", ns.MinimapButton.Refresh)
        QueueScan()
        After(FOCUS_DELAY, function()
            if ns.Focus then Guarded("focus", ns.Focus.Start) end
            ns.Refresh()
        end)
    end,
    BAG_UPDATE_DELAYED = function()
        if bankOpen then ScanBank() else QueueScan() end
    end,
    PLAYER_EQUIPMENT_CHANGED = QueueScan,
    PLAYER_LEVEL_UP = function() After(RESCAN_DELAY, ns.Refresh) end,
    BANKFRAME_OPENED = function()
        bankOpen = true
        ScanBank()
    end,
    BANKFRAME_CLOSED = function() bankOpen = false end,
    PLAYERBANKSLOTS_CHANGED = ScanBank,
    -- A name or an icon the client had to fetch has arrived.
    -- success is false for an item this client does not have: nothing to redraw.
    GET_ITEM_INFO_RECEIVED = function(_, success)
        if success == false then return end
        if ns.UI.IsShown() then ns.UI.QueueRender() end
    end,
}

for _, event in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
    "TRAIT_CONFIG_UPDATED" }) do
    handlers[event] = function() TalentsChanged(event) end
end

-- A quest taken, finished or handed in: the next stop may be another one.
-- These come at every kill of a quest, so the bags are not read again.
local followPending = false

for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "UNIT_QUEST_LOG_CHANGED" }) do
    handlers[event] = function()
        local saved = type(GearPathCharDB) == "table" and GearPathCharDB
        if followPending or not saved or not saved.focus then return end
        followPending = true
        After(RESCAN_DELAY, function()
            followPending = false
            Follow()
            ns.Refresh()
        end)
    end
end

for event in pairs(handlers) do
    -- An event this client does not know throws: the others still register.
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if handler then handler(...) end
end)
