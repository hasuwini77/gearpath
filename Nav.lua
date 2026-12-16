local _, ns = ...

-- Points the way to one map position: DropOff's whole trip (flights, boats,
-- the line on the map) when DropOff takes it, else TomTom's arrow, else the
-- game's own map pin. Only ever removes what it added.
local Nav = {}
ns.Nav = Nav

local OWNER = "GearPath"
local RETRY = 10    -- seconds before a place nothing could point at is tried again

-- via: "dropoff", "tomtom" or "native", what the place was given to.
local state = {}

-- DropOff's public API, when this DropOff has one.
local function DropOff()
    local api = rawget(_G, "DropOffAPI")
    if type(api) == "table" and api.major == 1 and type(api.Guide) == "function"
        and type(api.Stop) == "function" and type(api.State) == "function" then
        return api
    end
    return nil
end

local function TomTomAddon()
    local addon = rawget(_G, "TomTom")
    if type(addon) == "table" and type(addon.AddWaypoint) == "function"
        and type(addon.RemoveWaypoint) == "function" then
        return addon
    end
    return nil
end

local function NativeAvailable()
    return type(C_Map) == "table" and type(C_Map.SetUserWaypoint) == "function"
        and type(UiMapPoint) == "table" and type(UiMapPoint.CreateFromCoordinates) == "function"
end

-- What would point the way on this client.
function Nav.Mode()
    if DropOff() then return "dropoff" end
    if TomTomAddon() then return "tomtom" end
    if NativeAvailable() then return "native" end
    return "none"
end

-- Is the game's map pin still the one placed here?
local function NativePinIsOurs()
    local ours = state.native
    local point = ours and ns.Try(C_Map.GetUserWaypoint)
    if type(point) ~= "table" or point.uiMapID ~= ours.mapId or type(point.position) ~= "table" then return false end
    return math.abs((point.position.x or 0) - ours.x) < 0.002 and math.abs((point.position.y or 0) - ours.y) < 0.002
end

function Nav.Clear()
    local via = state.via
    local uid = state.uid
    local ours = via == "native" and NativePinIsOurs()
    -- Forgotten first: DropOff tells its caller about the stop.
    state = {}
    if via == "dropoff" then
        local api = DropOff()
        if api then ns.Try(api.Stop, OWNER) end
    elseif via == "tomtom" then
        local addon = TomTomAddon()
        if addon then pcall(addon.RemoveWaypoint, addon, uid) end
    elseif ours then
        ns.Try(C_Map.ClearUserWaypoint)
    end
end

local function ByDropOff(stop, title)
    local api = DropOff()
    if not api then return false end
    local ok, taken = pcall(api.Guide, {
        owner = OWNER, mapId = stop.mapId, x = stop.x, y = stop.y, name = stop.name, title = title,
        -- The trip changed, or DropOff let go of it.
        onUpdate = function() if ns.UI.IsShown() then ns.UI.QueueRender() end end,
    })
    if not ok then ns.Log("DropOff trip failed: %s", tostring(taken)) end
    return ok and taken == true
end

local function ByTomTom(stop, title)
    local addon = TomTomAddon()
    if not addon then return nil end
    local ok, uid = pcall(addon.AddWaypoint, addon, stop.mapId, stop.x, stop.y, {
        title = title,
        from = OWNER,
        persistent = false,
        minimap = true,
        world = true,
        crazy = true,
        silent = true,
        cleardistance = 0,  -- keep the arrow until the piece is owned
    })
    if ok and type(uid) == "table" then return uid end
    ns.Log("TomTom waypoint failed: %s", tostring(uid))
    return nil
end

local function ByPin(stop)
    if not NativeAvailable() then return false end
    local ok, err = pcall(function()
        if type(C_Map.CanSetUserWaypointOnMap) == "function" and not C_Map.CanSetUserWaypointOnMap(stop.mapId) then
            error("map does not accept waypoints")
        end
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(stop.mapId, stop.x, stop.y))
        if type(C_SuperTrack) == "table" and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
    end)
    if not ok then ns.Log("map pin failed: %s", tostring(err)) end
    return ok
end

-- Points at a stop of Places.lua. Asking again for the same place does
-- nothing, so a waypoint the player removed by hand stays removed until the
-- place or the piece (`id`) changes. Returns true when something points there.
function Nav.Set(stop, title, id)
    local key = ("%d:%.4f:%.4f:%d"):format(stop.mapId, stop.x, stop.y, id)
    if state.key == key then return true end
    local now = ns.Try(GetTime) or 0
    if state.failedKey == key and now - state.failedAt < RETRY then return false end
    Nav.Clear()
    if ByDropOff(stop, title) then
        state = { key = key, via = "dropoff" }
        return true
    end
    local uid = ByTomTom(stop, title)
    if uid then
        state = { key = key, via = "tomtom", uid = uid }
        return true
    end
    if ByPin(stop) then
        state = { key = key, via = "native", native = { mapId = stop.mapId, x = stop.x, y = stop.y } }
        return true
    end
    state = { failedKey = key, failedAt = now }
    return false
end

-- DropOff's trip: { steps = { "Fly to ...", ... }, current = index, time = "about 8 min" }.
-- Nil when DropOff is not the one guiding.
function Nav.Trip()
    local api = state.via == "dropoff" and DropOff()
    local trip = api and ns.Try(api.State, OWNER)
    return type(trip) == "table" and trip or nil
end

-- DropOff was asked, then let go: the player went back to a hand-in there.
function Nav.Released()
    return state.via == "dropoff" and Nav.Trip() == nil
end

function Nav.Via()
    return state.via
end

-- Opens the world map on a zone. False when the game refuses (in combat).
function Nav.OpenMap(mapId)
    local map = rawget(_G, "WorldMapFrame")
    local hasPanel = type(map) == "table" and type(map.IsShown) == "function"
    if type(C_Map) == "table" and type(C_Map.OpenWorldMap) == "function" and pcall(C_Map.OpenWorldMap, mapId) then
        if not hasPanel or map:IsShown() then return true end
    end
    if not hasPanel or type(map.SetMapID) ~= "function" then return false end
    if ns.Try(InCombatLockdown) then return false end
    local show = rawget(_G, "ShowUIPanel")
    local shown = pcall(function()
        if type(show) == "function" then show(map) else map:Show() end
    end)
    if shown then pcall(map.SetMapID, map, mapId) end
    return shown
end

-- For the debug snapshot.
function Nav.State()
    return {
        mode = Nav.Mode(),
        via = state.via,
        key = state.key,
        failedKey = state.failedKey,
        dropoff = rawget(_G, "DropOffAPI") ~= nil,
        tomtom = TomTomAddon() ~= nil,
        native = NativeAvailable(),
    }
end
