local ADDON, ns = ...
local L = ns.L

ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "dev"
-- A copy that was not packaged still carries the packager's token.
if type(ns.version) ~= "string" or ns.version:find("@", 1, true) then ns.version = "dev" end

local LOG_MAX = 100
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

-- The talent tree with the most points, when the client tells. The points
-- are the third value on the old clients and the fifth on the newer ones.
local function TalentSpec(class)
    local best, bestPoints
    for _, spec in ipairs(class.specs) do
        local _, _, third, _, fifth = ns.Try(GetTalentTabInfo, spec.tab)
        local points = type(third) == "number" and third or type(fifth) == "number" and fifth or nil
        if points and not ns.Secret(points) and points > 0 and (not bestPoints or points > bestPoints) then
            best, bestPoints = spec.key, points
        end
    end
    return best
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
    local spec = ns.Data.Spec(class, char.spec)
    if not spec then
        spec = ns.Data.Spec(class, TalentSpec(class)) or class.specs[1]
    end
    local list = spec.lists[char.list] and char.list or ns.Data.LISTS[1]
    local mode = char.mode == "fast" and "fast" or "best"
    return class, spec, list, mode
end

function ns.Choose(field, value)
    if type(GearPathCharDB) ~= "table" then return end
    GearPathCharDB[field] = value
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
                        local plan = ns.Route.Build(spec, listKey, mode, ns.Owned.Has)
                        ns.Print(L.GOT:format(ns.ItemName(item), L["LIST_" .. listKey], plan.done, plan.total))
                    end
                end
            end
        end
    end
end

local scanPending = false

local function Rescan()
    scanPending = false
    Guarded("scan", function()
        ns.Owned.Scan()
        Announce()
    end)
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

---------------------------------------------------------------------------
-- Window, commands
---------------------------------------------------------------------------

function ns.Toggle()
    if ns.UI.IsShown() then
        ns.UI.Hide()
    else
        ns.Owned.Scan()
        if Guarded("window", ns.UI.Show) then ns.Refresh() end
    end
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
        api = {},
        lists = {},
    }
    for _, path in ipairs({
        "GetInventoryItemID", "C_Container.GetContainerNumSlots", "C_Container.GetContainerItemID",
        "GetContainerNumSlots", "GetContainerItemID", "C_Item.GetItemInfo", "GetItemInfo",
        "C_Item.GetItemIconByID", "GetItemIcon", "C_Item.RequestLoadItemDataByID", "GetTalentTabInfo",
        "ChatEdit_InsertLink", "ChatFrameUtil.InsertLink", "issecretvalue", "BackdropTemplateMixin",
    }) do
        snapshot.api[path] = Exists(path)
    end
    if class then
        snapshot.owned = ns.Owned.State(ns.Data.Ids(class))
        for _, listKey in ipairs(ns.Data.LISTS) do
            local plan = ns.Route.Build(spec, listKey, mode, ns.Owned.Has, ns.PlayerLevel())
            local groups = {}
            for _, group in ipairs(plan.groups) do
                groups[#groups + 1] = ("%s: %d steps, %d to do"):format(group.key, #group.steps, group.todo)
            end
            snapshot.lists[listKey] = { done = plan.done, total = plan.total, groups = groups }
        end
    end
    -- The bag numbering of this client, to check the bank scan against.
    if type(Enum) == "table" and type(Enum.BagIndex) == "table" then
        snapshot.bagIndex = {}
        for name, index in pairs(Enum.BagIndex) do snapshot.bagIndex[name] = index end
    end
    snapshot.bagSlots = { NUM_BAG_SLOTS, NUM_BANKBAGSLOTS }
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
    elseif command == "debug" then
        ns.Owned.Scan()
        if Guarded("debug", Snapshot) then ns.Print(L.DEBUG_DONE) end
    else
        ns.Print(L.HELP_1)
        ns.Print(L.HELP_2)
        ns.Print(L.HELP_3)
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

local handlers = {
    PLAYER_LOGIN = function()
        InitDB()
        SLASH_GEARPATH1, SLASH_GEARPATH2 = "/gearpath", "/gpath"
        SlashCmdList.GEARPATH = Slash
        Guarded("minimap", ns.MinimapButton.Refresh)
        QueueScan()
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

for event in pairs(handlers) do
    -- An event this client does not know throws: the others still register.
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if handler then handler(...) end
end)
