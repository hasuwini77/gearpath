local _, ns = ...

-- What the character already has: worn, in the bags, or seen in the bank the
-- last time it was opened. A piece can also be ticked by hand.
local Owned = {}
ns.Owned = Owned

local LAST_WORN_SLOT = 19
local BACKPACK, LAST_BAG = 0, 4
local BANK = -1

local worn, bags = {}, {}

local function Id(value)
    if type(value) ~= "number" or ns.Secret(value) then return nil end
    return value
end

local function SlotCount(bag)
    local count = ns.Try(C_Container and C_Container.GetContainerNumSlots, bag)
        or ns.Try(GetContainerNumSlots, bag)
    return type(count) == "number" and not ns.Secret(count) and count or 0
end

local function ItemAt(bag, slot)
    local id = Id(ns.Try(C_Container and C_Container.GetContainerItemID, bag, slot))
        or Id(ns.Try(GetContainerItemID, bag, slot))
    if id then return id end
    local info = ns.Try(C_Container and C_Container.GetContainerItemInfo, bag, slot)
    return type(info) == "table" and Id(info.itemID) or nil
end

local function ScanBag(bag, into)
    for slot = 1, SlotCount(bag) do
        local id = ItemAt(bag, slot)
        if id then into[id] = true end
    end
end

-- Reads what is worn and carried.
function Owned.Scan()
    worn, bags = {}, {}
    for slot = 0, LAST_WORN_SLOT do
        local id = Id(ns.Try(GetInventoryItemID, "player", slot))
        if id then worn[id] = true end
    end
    for bag = BACKPACK, LAST_BAG do ScanBag(bag, bags) end
end

-- Reads the open bank and keeps the pieces of the lists that are in it.
function Owned.ScanBank(wanted)
    local db = GearPathCharDB
    if type(db) ~= "table" or type(wanted) ~= "table" then return end
    local seen = {}
    ScanBag(BANK, seen)
    local first = (type(NUM_BAG_SLOTS) == "number" and NUM_BAG_SLOTS or 4) + 1
    local last = first + (type(NUM_BANKBAGSLOTS) == "number" and NUM_BANKBAGSLOTS or 7) - 1
    for bag = first, last do ScanBag(bag, seen) end
    db.bank = {}
    local count = 0
    for id in pairs(seen) do
        count = count + 1
        if wanted[id] then db.bank[id] = true end
    end
    -- When the bank was last read and how many different items it held: tells
    -- a bank never opened from one without a piece of the lists.
    db.bankRead = { at = ns.Try(date, "%Y-%m-%d %H:%M:%S"), items = count }
end

-- "worn", "bags", "bank" or "ticked"; nil when the character does not have it.
function Owned.Where(id)
    if worn[id] then return "worn" end
    if bags[id] then return "bags" end
    local db = GearPathCharDB
    if type(db) ~= "table" then return nil end
    if type(db.bank) == "table" and db.bank[id] then return "bank" end
    if type(db.ticks) == "table" and db.ticks[id] then return "ticked" end
    return nil
end

function Owned.Has(id)
    return Owned.Where(id) ~= nil
end

-- A tick by hand: for a piece the addon cannot see (on an alt, in the mail).
function Owned.Toggle(id)
    local db = GearPathCharDB
    if type(db) ~= "table" then return end
    db.ticks = type(db.ticks) == "table" and db.ticks or {}
    db.ticks[id] = not db.ticks[id] or nil
end

-- For the debug snapshot: what each slot wears, in the lists or not.
function Owned.Worn()
    local out = {}
    for slot = 0, LAST_WORN_SLOT do out[slot] = Id(ns.Try(GetInventoryItemID, "player", slot)) end
    return out
end

-- For the debug snapshot: the list pieces found, and where.
function Owned.State(wanted)
    local out = {}
    for id in pairs(wanted or {}) do
        local where = Owned.Where(id)
        if where then out[id] = where end
    end
    return out
end
