local _, ns = ...
local Data = ns.Data

-- Turns one list of a spec into the to-do: one step per slot, grouped by
-- where the piece comes from, easiest group first.
local Route = {}
ns.Route = Route

-- A piece that asks for a profession to be worn is only for those who
-- already wear it: nobody is sent to learn Tailoring for a belt.
local function Reachable(item, has)
    return not item.needs or has(item[1])
end

-- The rung of a slot to aim for. "best": the first reachable one. "fast":
-- the reachable one that costs the least effort, the better one on a tie.
local function Target(slot, mode, has)
    local chosen, effort
    for index, item in ipairs(slot) do
        if Reachable(item, has) then
            if mode ~= "fast" then return index end
            local cost = Data.Effort(item)
            if not effort or cost < effort then chosen, effort = index, cost end
        end
    end
    return chosen or 1
end

-- A long haul: a reputation grind, a long quest line, a rare world drop or a
-- PvP rank. The route then also lists the easiest piece of the slot, to wear
-- in the meantime (for an epic PvP piece: the blue one it is made from).
local function Long(item)
    local kind = item.src[1]
    return item.long or kind == "chain" or kind == "rank" or (kind == "ah" and item.src.rare) or false
end

-- The best rung the character holds, if any.
local function Held(slot, has)
    for index, item in ipairs(slot) do
        if has(item[1]) then return index end
    end
    return nil
end

-- The best rung held among the slots named, math.huge when none is.
local function BestHeld(slots, names, has)
    local best = math.huge
    for _, slot in ipairs(slots) do
        if names[slot.slot] then best = math.min(best, Held(slot, has) or math.huge) end
    end
    return best
end

local ONE_HAND = { MAINHAND = true, OFFHAND = true }
local TWO_HAND = { TWOHAND = true }

-- The slots to fill. Nobody wears a two-hand weapon with a main hand and an
-- off hand: a list that has both shows the two-hand one to who holds a
-- two-hand piece ranked higher in its ladder than any main hand or off hand
-- piece held, and the pair to the others.
-- The second result is what was left out, for the tooltip.
function Route.Slots(list, has)
    local pair, two
    for _, slot in ipairs(list.slots) do
        pair = pair or slot.slot == "MAINHAND"
        if slot.slot == "TWOHAND" then two = slot end
    end
    if not (pair and two) then return list.slots, nil end
    local wantsTwo = BestHeld(list.slots, TWO_HAND, has) < BestHeld(list.slots, ONE_HAND, has)
    local slots = {}
    for _, slot in ipairs(list.slots) do
        local leftOut = wantsTwo and ONE_HAND[slot.slot] or not wantsTwo and TWO_HAND[slot.slot]
        if not leftOut then slots[#slots + 1] = slot end
    end
    return slots, not wantsTwo and two or nil
end

local function AddStep(groups, byKey, step)
    local key, tier, title, level = Data.Group(step.item)
    local group = byKey[key]
    if not group then
        group = { key = key, tier = tier, title = title, level = level, steps = {}, todo = 0 }
        byKey[key] = group
        groups[#groups + 1] = group
    end
    if tier < group.tier then group.tier = tier end
    group.steps[#group.steps + 1] = step
    if not step.done then group.todo = group.todo + 1 end
end

-- has(id) says whether the character holds an item; level is the character's.
-- Returns { groups, total, done, notes, level }.
function Route.Build(spec, listKey, mode, has, level)
    local list = spec and spec.lists[listKey]
    local plan = { groups = {}, total = 0, done = 0, notes = list and list.notes or nil,
        updated = list and list.updated or nil, level = level }
    if not list then return plan end
    local slots, twoHand = Route.Slots(list, has)
    local byKey = {}
    for order, slot in ipairs(slots) do
        local target = Target(slot, mode, has)
        local held = Held(slot, has)
        local done = held ~= nil and held <= target
        plan.total = plan.total + 1
        if done then plan.done = plan.done + 1 end
        local item = slot[done and held or target]
        AddStep(plan.groups, byKey, {
            order = order,
            slot = slot.slot,
            ladder = slot,
            twoHand = slot.slot == "MAINHAND" and twoHand or nil,
            item = item,
            done = done,
            -- A lesser piece of this slot the character already holds.
            have = not done and held and slot[held] or nil,
            locked = not done and item.lvl ~= nil and level ~= nil and level < item.lvl,
        })
        -- The piece to aim for is a long haul: say what to wear until then.
        if not done and Long(item) and not held then
            local easy = Target(slot, "fast", has)
            if easy ~= target then
                AddStep(plan.groups, byKey, {
                    order = order,
                    slot = slot.slot,
                    ladder = slot,
                    item = slot[easy],
                    done = false,
                    standin = true,
                    locked = slot[easy].lvl ~= nil and level ~= nil and level < slot[easy].lvl,
                })
            end
        end
    end
    for _, group in ipairs(plan.groups) do
        table.sort(group.steps, function(a, b)
            if a.done ~= b.done then return b.done end
            if a.order ~= b.order then return a.order < b.order end
            return (a.standin and 1 or 0) < (b.standin and 1 or 0)
        end)
    end
    -- Finished groups sink to the bottom; the rest go from easy to hard.
    table.sort(plan.groups, function(a, b)
        local aDone, bDone = a.todo == 0, b.todo == 0
        if aDone ~= bDone then return bDone end
        if a.tier ~= b.tier then return a.tier < b.tier end
        return a.key < b.key
    end)
    return plan
end

-- What to do now: the easiest group that still gives a piece the character
-- can go and get at its level, with those pieces. When all that is left asks
-- for more levels: the first such group, no piece, and the level to reach.
-- nil when the list is finished.
function Route.Next(plan)
    local waiting
    for _, group in ipairs(plan.groups) do
        local closed = plan.level and group.level and plan.level < group.level
        local steps, needs = {}, nil
        for _, step in ipairs(group.steps) do
            if not step.done then
                if closed or step.locked then
                    local level = math.max(closed and group.level or 0, step.locked and step.item.lvl or 0)
                    if not needs or level < needs then needs = level end
                else
                    steps[#steps + 1] = step
                end
            end
        end
        if #steps > 0 then return { group = group, steps = steps } end
        if needs and (not waiting or needs < waiting.level) then
            waiting = { group = group, steps = {}, level = needs }
        end
    end
    return waiting
end

-- Done and total of every list of a spec, for the tabs.
function Route.Counts(spec, mode, has)
    local counts = {}
    for _, listKey in ipairs(Data.LISTS) do
        local plan = Route.Build(spec, listKey, mode, has)
        counts[listKey] = { done = plan.done, total = plan.total }
    end
    return counts
end
