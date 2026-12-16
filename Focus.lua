local _, ns = ...

-- The piece the player picked: the window says where to go for it and the
-- arrow leads there. It holds when the window closes and after a new login,
-- until the piece is owned, another one is picked, or the player stops it.
local Focus = {}
ns.Focus = Focus

local started = false   -- the arrow waits for TomTom and DropOff to be ready

local function Saved()
    return type(GearPathCharDB) == "table" and GearPathCharDB or nil
end

-- The piece as the lists of the class have it, whatever list is on screen:
-- looking at another spec does not lose the way.
local function Find(id)
    local class = id and ns.Class()
    for _, spec in ipairs(class and class.specs or {}) do
        for _, listKey in ipairs(ns.Data.LISTS) do
            for _, slot in ipairs(spec.lists[listKey] and spec.lists[listKey].slots or {}) do
                for _, item in ipairs(slot) do
                    if item[1] == id then return item end
                end
            end
        end
    end
    return nil
end

-- The focused piece, its place, the stop to head for and that stop's index.
-- Nil when nothing is focused.
function Focus.Get()
    local saved = Saved()
    local item = saved and Find(saved.focus)
    if not item then return nil end
    local place = ns.Places.Of(item)
    local stop, index = ns.Places.Current(place)
    return item, place, stop, index
end

function Focus.Is(id)
    local saved = Saved()
    return saved ~= nil and saved.focus == id
end

-- Follows what changed: the piece is owned, a quest was taken or finished.
function Focus.Update()
    local saved = Saved()
    if not started or not saved then return end
    if saved.focus and (not Find(saved.focus) or ns.Owned.Has(saved.focus)) then saved.focus = nil end
    local item, _, stop = Focus.Get()
    if stop then
        ns.Nav.Set(stop, ("%s: %s"):format(stop.name, ns.ItemName(item)), item[1])
    else
        ns.Nav.Clear()
    end
end

-- Focuses a piece; nil stops.
function Focus.Set(id)
    local saved = Saved()
    if not saved then return end
    started = true
    saved.focus = id
    -- Picked again, the same place is pointed at again: the way back when
    -- the arrow was removed by hand or DropOff let go.
    ns.Nav.Clear()
    Focus.Update()
end

function Focus.Started()
    return started
end

function Focus.Start()
    started = true
    Focus.Update()
end
