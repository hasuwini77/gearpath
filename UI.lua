local _, ns = ...
local L = ns.L
local Data = ns.Data

-- The window: three specs, three lists, and the to-do of the one picked,
-- grouped by where the pieces come from, easiest group first.
local UI = {}
ns.UI = UI

local WIDTH, PAD = 360, 12
local INNER = WIDTH - 2 * PAD
local BUTTON_HEIGHT, BUTTON_GAP = 22, 4
local TOP = 36                               -- from the top edge down to the spec buttons
local HEADER_HEIGHT, ROW_HEIGHT = 24, 36
local LIST_CAP = 396                         -- the list scrolls past this height
local LIST_MIN = 180                         -- and keeps this much under a tall block
local FOOTER = 26
local ICON, CHECK = 26, 16
local PIECE_GAP = 6
local NEXT_PAD = 8
local NEXT_HEIGHT = NEXT_PAD + 12 + 4 + 14 + 6 + ICON + NEXT_PAD    -- label, title, pieces
local TEXT_LEFT = CHECK + 6 + ICON + 8
local RIGHT_WIDTH = 64
local WHEEL_STEP = 2
local MAX_STEPS = 4                          -- of a trip: the rest is counted
local RENDER_DELAY = 0.2

local ICON_UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"
local CHECK_DONE = "Interface\\RaidFrame\\ReadyCheck-Ready"
local CHECK_TODO = "Interface\\Buttons\\UI-CheckBox-Up"

local GOLD = { 1, 0.82, 0 }
local WHITE = { 1, 1, 1 }
local GREY = { 0.6, 0.6, 0.6 }
local GREEN = { 0.35, 0.9, 0.45 }
local RED = { 1, 0.4, 0.35 }

local frame
local rows, headers = {}, {}
local specButtons, listButtons, modeButtons = {}, {}, {}
local pieces = {}
local offset, shownKey = 0, nil
local lineCount, renderPending = 0, false

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------

-- Name, quality and link as the client knows them. Asks the client to load
-- an item it has not seen yet: GET_ITEM_INFO_RECEIVED redraws the list.
local requested = {}    -- asked once: an item the client lacks is not asked for again

local function ItemInfo(id)
    local name, link, quality = ns.Try(C_Item and C_Item.GetItemInfo, id)
    if not name then name, link, quality = ns.Try(GetItemInfo, id) end
    if type(name) ~= "string" or ns.Secret(name) then
        if not requested[id] then
            requested[id] = true
            ns.Try(C_Item and C_Item.RequestLoadItemDataByID, id)
        end
        return nil
    end
    return name, link, type(quality) == "number" and not ns.Secret(quality) and quality or nil
end

local function ItemIcon(id)
    local icon = ns.Try(C_Item and C_Item.GetItemIconByID, id) or ns.Try(GetItemIcon, id)
    if icon == nil or ns.Secret(icon) then return ICON_UNKNOWN end
    return icon
end

local function QualityColor(quality)
    local color = quality and type(ITEM_QUALITY_COLORS) == "table" and ITEM_QUALITY_COLORS[quality]
    if type(color) == "table" and type(color.r) == "number" then return color.r, color.g, color.b end
    return 1, 1, 1
end

local function LinkInChat(id)
    local _, link = ItemInfo(id)
    if not link then return end
    if not ns.Try(ChatEdit_InsertLink, link) then
        ns.Try(ChatFrameUtil and ChatFrameUtil.InsertLink, link)
    end
end

---------------------------------------------------------------------------
-- Construction
---------------------------------------------------------------------------

local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if type(left) == "number" and type(top) == "number" and type(GearPathDB) == "table" then
        GearPathDB.pos = { left, top }
    end
end

-- The window hangs by its top-left corner, so it grows downwards and the
-- buttons stay under the pointer.
local function RestorePosition()
    frame:ClearAllPoints()
    local pos = type(GearPathDB) == "table" and GearPathDB.pos
    if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1], pos[2])
    else
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 60, -120)
    end
end

local function HideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

-- The pieces of a slot, best first, with Wowhead's word for each.
local function LadderLines(ladder, aimed)
    for index, rung in ipairs(ladder) do
        local color = ns.Owned.Has(rung[1]) and GREEN or rung == aimed and WHITE or GREY
        local name = ns.ItemName(rung)
        if rung.grade then name = ("%s (%s)"):format(name, L["GRADE_" .. rung.grade]) end
        local line = ("%d. %s - %s"):format(index, name, Data.SourceText(rung))
        GameTooltip:AddLine(line, color[1], color[2], color[3], true)
    end
end

local function RowTooltip(row)
    local step = row.step
    if not step or not GameTooltip then return end
    local item = step.item
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    -- The game's own tooltip of the item when the client gives it.
    local shown = pcall(GameTooltip.SetItemByID, GameTooltip, item[1])
    if not shown then shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. item[1]) end
    if not shown then GameTooltip:AddLine(ns.ItemName(item), 1, 1, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(Data.SourceText(item), GOLD[1], GOLD[2], GOLD[3], true)
    if item.boe then GameTooltip:AddLine(L.BOE, GREY[1], GREY[2], GREY[3], true) end
    if item.needs then
        GameTooltip:AddLine(L.TIP_NEEDS:format(L["PROF_" .. item.needs]), RED[1], RED[2], RED[3], true)
    end
    if #step.ladder > 1 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.TIP_LADDER, GREY[1], GREY[2], GREY[3])
        LadderLines(step.ladder, item)
    end
    if step.twoHand then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.TIP_TWOHAND, GREY[1], GREY[2], GREY[3])
        LadderLines(step.twoHand, item)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.TIP_CLICK, GREY[1], GREY[2], GREY[3], true)
    GameTooltip:Show()
end

local function RowClick(self)
    local step = self.step
    if not step then return end
    HideTooltip()
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        LinkInChat(step.item[1])
    elseif not step.done then
        ns.FocusOn(step.item[1])
    end
end

-- The box at the left of a row, for a piece the bags do not show.
local function BoxClick(self)
    local step = self.row.step
    if not step then return end
    -- A piece that was found needs no tick: one left there would still count
    -- it once it is sold.
    local where = ns.Owned.Where(step.item[1])
    if where and where ~= "ticked" then return end
    HideTooltip()
    ns.Tick(step.item[1])
end

local function BoxTooltip(self)
    local step = self.row.step
    if not step or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local where = ns.Owned.Where(step.item[1])
    GameTooltip:AddLine(where == "ticked" and L.UNTICK or where and L.TICK_OWNED or L.TICK, 1, 1, 1, true)
    GameTooltip:Show()
end

local function NewRow()
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(INNER, ROW_HEIGHT)

    row.hover = row:CreateTexture(nil, "HIGHLIGHT")
    row.hover:SetPoint("TOPLEFT", row, "TOPLEFT", -4, 0)
    row.hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 4, 0)
    row.hover:SetColorTexture(1, 1, 1, 0.06)

    -- Marks the piece in focus.
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetPoint("TOPLEFT", row, "TOPLEFT", -4, 0)
    row.fill:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 4, 0)
    row.fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)

    row.check = row:CreateTexture(nil, "ARTWORK")
    row.check:SetSize(CHECK, CHECK)
    row.check:SetPoint("LEFT", row, "LEFT", 0, 0)

    -- As tall as the row: easier to hit than the drawn box.
    row.box = CreateFrame("Button", nil, row)
    row.box.row = row
    row.box:SetSize(CHECK + 6, ROW_HEIGHT)
    row.box:SetPoint("LEFT", row, "LEFT", -4, 0)
    row.box.hover = row.box:CreateTexture(nil, "HIGHLIGHT")
    row.box.hover:SetAllPoints(row.box)
    row.box.hover:SetColorTexture(1, 1, 1, 0.12)
    row.box:SetScript("OnEnter", BoxTooltip)
    row.box:SetScript("OnLeave", HideTooltip)
    row.box:SetScript("OnClick", BoxClick)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("LEFT", row.check, "RIGHT", 6, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -6)
    row.right:SetWidth(RIGHT_WIDTH)
    row.right:SetJustifyH("RIGHT")
    row.right:SetWordWrap(false)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", TEXT_LEFT, -4)
    row.title:SetWidth(INNER - TEXT_LEFT - RIGHT_WIDTH - 4)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)

    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", TEXT_LEFT, 5)
    row.sub:SetWidth(INNER - TEXT_LEFT)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)

    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", HideTooltip)
    row:SetScript("OnClick", RowClick)
    return row
end

-- A piece of the next step: its icon, with the row's tooltip and clicks.
local function NewPiece()
    local piece = CreateFrame("Button", nil, frame.next)
    piece:SetSize(ICON, ICON)
    piece.piece = true
    piece.icon = piece:CreateTexture(nil, "ARTWORK")
    piece.icon:SetAllPoints(piece)
    piece.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    piece.hover = piece:CreateTexture(nil, "HIGHLIGHT")
    piece.hover:SetAllPoints(piece)
    piece.hover:SetColorTexture(1, 1, 1, 0.18)
    piece:SetScript("OnEnter", RowTooltip)
    piece:SetScript("OnLeave", HideTooltip)
    piece:SetScript("OnClick", RowClick)
    return piece
end

local function NewHeader()
    local header = CreateFrame("Frame", nil, frame)
    header:SetSize(INNER, HEADER_HEIGHT)
    header.line = header:CreateTexture(nil, "BACKGROUND")
    header.line:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 2)
    header.line:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 2)
    header.line:SetHeight(1)
    header.line:SetColorTexture(1, 1, 1, 0.1)
    header.title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header.title:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 6)
    header.title:SetJustifyH("LEFT")
    header.right = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header.right:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 6)
    header.right:SetJustifyH("RIGHT")
    return header
end

-- A flat text button; Select paints the one that is on.
local function TextButton(width, onClick, tip)
    local button = CreateFrame("Button", nil, frame)
    button:SetSize(width, BUTTON_HEIGHT)
    button.fill = button:CreateTexture(nil, "BACKGROUND")
    button.fill:SetAllPoints(button)
    button.fill:SetColorTexture(1, 1, 1, 0.06)
    button.hover = button:CreateTexture(nil, "HIGHLIGHT")
    button.hover:SetAllPoints(button)
    button.hover:SetColorTexture(1, 1, 1, 0.08)
    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.label:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetScript("OnClick", function()
        HideTooltip()
        onClick()
    end)
    if tip then
        button:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", HideTooltip)
    end
    return button
end

local function Select(button, on)
    button.fill:SetColorTexture(1, on and 0.82 or 1, on and 0 or 1, on and 0.22 or 0.06)
    local color = on and GOLD or WHITE
    button.label:SetTextColor(color[1], color[2], color[3])
end

-- The block of the piece in focus: where to go, what to do there, the way.
local function BuildFocus()
    local block = CreateFrame("Frame", nil, frame)
    frame.focus = block
    block:SetWidth(INNER)
    block.fill = block:CreateTexture(nil, "BACKGROUND")
    block.fill:SetAllPoints(block)
    block.fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
    block.edge = block:CreateTexture(nil, "BORDER")
    block.edge:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
    block.edge:SetPoint("BOTTOMLEFT", block, "BOTTOMLEFT", 0, 0)
    block.edge:SetWidth(2)
    block.edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)

    local function Text(font, color, width)
        local text = block:CreateFontString(nil, "OVERLAY", font)
        text:SetJustifyH("LEFT")
        text:SetJustifyV("TOP")
        text:SetWidth(width)
        if color then text:SetTextColor(color[1], color[2], color[3]) end
        return text
    end
    local width = INNER - 2 * NEXT_PAD - 2
    block.label = Text("GameFontHighlightSmall", GREY, width)
    block.label:SetText(L.FOCUS)
    block.title = Text("GameFontNormalLarge", nil, width)
    block.where = Text("GameFontHighlightSmall", GREY, width)
    block.act = Text("GameFontHighlight", nil, width)
    block.after = Text("GameFontHighlightSmall", GREY, width)
    block.way = Text("GameFontHighlightSmall", nil, width)
    for _, text in ipairs({ block.title, block.act, block.after, block.way }) do text:SetWordWrap(true) end

    -- The piece, with the tooltip of its row.
    block.item = CreateFrame("Button", nil, block)
    block.item:SetSize(width, ICON)
    block.item.icon = block.item:CreateTexture(nil, "ARTWORK")
    block.item.icon:SetSize(ICON, ICON)
    block.item.icon:SetPoint("LEFT", block.item, "LEFT", 0, 0)
    block.item.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    block.item.name = block.item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    block.item.name:SetPoint("LEFT", block.item.icon, "RIGHT", 8, 0)
    block.item.name:SetWidth(width - ICON - 8)
    block.item.name:SetJustifyH("LEFT")
    block.item.name:SetWordWrap(false)
    block.item:SetScript("OnEnter", function(self)
        if not GameTooltip or not self.id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not pcall(GameTooltip.SetItemByID, GameTooltip, self.id) then
            pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.id)
        end
        GameTooltip:Show()
    end)
    block.item:SetScript("OnLeave", HideTooltip)
    block.item:SetScript("OnClick", function(self)
        if self.id and ns.Try(IsShiftKeyDown) then LinkInChat(self.id) end
    end)

    local third = (width - 2 * BUTTON_GAP) / 3
    block.map = TextButton(third, function()
        if block.mapId and not ns.Nav.OpenMap(block.mapId) then ns.Print(L.NO_MAP) end
    end, L.TIP_MAP)
    block.map.label:SetText(L.BUTTON_MAP)
    block.resume = TextButton(third, function() ns.FocusOn(block.item.id) end, L.TIP_RESUME)
    block.resume.label:SetText(L.BUTTON_RESUME)
    block.stop = TextButton(third, function() ns.FocusOn(nil) end, L.TIP_STOP)
    block.stop.label:SetText(L.BUTTON_STOP)
    for _, button in ipairs({ block.map, block.resume, block.stop }) do button:SetParent(block) end
    block:Hide()
end

-- Builds the window into `frame`. UI.Show keeps it only when all of it was built.
local function Build()
    frame = CreateFrame("Frame", "GearPathFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, 200)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
        RestorePosition()
    end)
    frame:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * WHEEL_STEP
        ns.Refresh()
    end)
    frame:EnableMouseWheel(true)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0.04, 0.04, 0.05, 0.94)
        frame:SetBackdropBorderColor(0.4, 0.4, 0.42, 1)
    end
    -- Escape closes it, like the game's own panels.
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "GearPathFrame") end

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -PAD)
    frame.title:SetText(L.TITLE)

    frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
    frame.close:SetScript("OnClick", function() frame:Hide() end)

    -- Progress of the list on screen, then the two ways to read a slot.
    frame.progress = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.progress:SetJustifyH("LEFT")
    frame.track = frame:CreateTexture(nil, "BACKGROUND")
    frame.track:SetHeight(4)
    frame.track:SetColorTexture(1, 1, 1, 0.08)
    frame.bar = frame:CreateTexture(nil, "ARTWORK")
    frame.bar:SetHeight(4)
    frame.bar:SetColorTexture(GREEN[1], GREEN[2], GREEN[3], 0.9)

    local modeWidth = 64
    for index, mode in ipairs({ "best", "fast" }) do
        local button = TextButton(modeWidth, function() ns.Choose("mode", mode) end,
            mode == "best" and L.TIP_MODE_BEST or L.TIP_MODE_FAST)
        button.label:SetText(mode == "best" and L.MODE_BEST or L.MODE_FAST)
        button.mode = mode
        modeButtons[index] = button
    end

    frame.notes = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.notes:SetWidth(INNER)
    frame.notes:SetJustifyH("LEFT")
    frame.notes:SetJustifyV("TOP")
    frame.notes:SetWordWrap(true)
    frame.notes:SetTextColor(GREY[1], GREY[2], GREY[3])

    -- The next step: what to do now, and the pieces it gives.
    local nextUp = CreateFrame("Frame", nil, frame)
    frame.next = nextUp
    nextUp:SetWidth(INNER)
    nextUp.fill = nextUp:CreateTexture(nil, "BACKGROUND")
    nextUp.fill:SetAllPoints(nextUp)
    nextUp.fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.08)
    nextUp.edge = nextUp:CreateTexture(nil, "BORDER")
    nextUp.edge:SetPoint("TOPLEFT", nextUp, "TOPLEFT", 0, 0)
    nextUp.edge:SetPoint("BOTTOMLEFT", nextUp, "BOTTOMLEFT", 0, 0)
    nextUp.edge:SetWidth(2)
    nextUp.edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.9)
    nextUp.label = nextUp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nextUp.label:SetPoint("TOPLEFT", nextUp, "TOPLEFT", NEXT_PAD + 2, -NEXT_PAD)
    nextUp.label:SetJustifyH("LEFT")
    nextUp.label:SetTextColor(GREY[1], GREY[2], GREY[3])
    nextUp.label:SetText(L.NEXT)
    nextUp.count = nextUp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nextUp.count:SetPoint("TOPRIGHT", nextUp, "TOPRIGHT", -NEXT_PAD, -NEXT_PAD)
    nextUp.count:SetJustifyH("RIGHT")
    nextUp.count:SetTextColor(GREY[1], GREY[2], GREY[3])
    nextUp.title = nextUp:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    nextUp.title:SetPoint("TOPLEFT", nextUp, "TOPLEFT", NEXT_PAD + 2, -(NEXT_PAD + 16))
    nextUp.title:SetWidth(INNER - 2 * NEXT_PAD - 2)
    nextUp.title:SetJustifyH("LEFT")
    nextUp.title:SetJustifyV("TOP")
    nextUp:Hide()
    BuildFocus()

    frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.empty:SetWidth(INNER)
    frame.empty:SetJustifyH("LEFT")
    frame.empty:SetWordWrap(true)

    frame.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, PAD - 2)
    frame.footer:SetJustifyH("LEFT")
    frame.more = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.more:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD - 2)
    frame.more:SetJustifyH("RIGHT")

    RestorePosition()
    frame:Hide()
end

-- One button per spec of the class and per list: made once the class is known.
local function BuildChoices(class)
    if #specButtons > 0 then return end
    local width = (INNER - (#class.specs - 1) * BUTTON_GAP) / #class.specs
    for index, spec in ipairs(class.specs) do
        local button = TextButton(width, function() ns.Choose("spec", spec.key) end)
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + (index - 1) * (width + BUTTON_GAP), -TOP)
        button.label:SetText(L["SPEC_" .. spec.key])
        button.key = spec.key
        specButtons[index] = button
    end
    width = (INNER - (#Data.LISTS - 1) * BUTTON_GAP) / #Data.LISTS
    for index, listKey in ipairs(Data.LISTS) do
        local button = TextButton(width, function() ns.Choose("list", listKey) end)
        button:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + (index - 1) * (width + BUTTON_GAP),
            -(TOP + BUTTON_HEIGHT + BUTTON_GAP))
        button.key = listKey
        listButtons[index] = button
    end
end

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------

local function Lines(plan)
    local lines = {}
    for _, group in ipairs(plan.groups) do
        lines[#lines + 1] = { group = group, height = HEADER_HEIGHT }
        for _, step in ipairs(group.steps) do
            lines[#lines + 1] = { step = step, height = ROW_HEIGHT }
        end
    end
    return lines
end

-- The furthest the list may scroll: the last page is a full one.
local function MaxOffset(lines, cap)
    local height = 0
    for index = #lines, 1, -1 do
        height = height + lines[index].height
        if height > cap then return index end
    end
    return 0
end

-- The line that says what points the way.
local function WayText(stop)
    if not stop or not ns.Focus.Started() then return "" end
    local trip = ns.Nav.Trip()
    if trip then
        local lines = { L.VIA_DROPOFF:format(trip.time or "") }
        local steps = trip.steps or {}
        for index = 1, math.min(#steps, MAX_STEPS) do
            local step = steps[index]
            lines[#lines + 1] = ("%s%d. %s|r"):format(index == (trip.current or 1) and "|cffffd100" or "|cffffffff",
                index, step)
        end
        if #steps > MAX_STEPS then lines[#lines + 1] = L.STEPS_MORE:format(#steps - MAX_STEPS) end
        return table.concat(lines, "\n")
    end
    if ns.Nav.Released() then return L.VIA_RELEASED end
    local via = ns.Nav.Via()
    return via == "tomtom" and L.VIA_TOMTOM or via == "native" and L.VIA_NATIVE or L.VIA_NONE
end

-- Draws the piece in focus at y and returns its height; 0 without one.
local function DrawFocus(y)
    local block = frame.focus
    local item, place, stop, index
    if ns.Focus then item, place, stop, index = ns.Focus.Get() end
    if not item then
        block.item.id, block.mapId = nil, nil
        block:Hide()
        return 0
    end
    local used = NEXT_PAD
    local function Put(widget, height, gap)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", block, "TOPLEFT", NEXT_PAD + 2, -used)
        widget:Show()
        used = used + height + gap
    end
    local function PutText(text, words, gap)
        text:SetText(words)
        if words == "" then return text:Hide() end
        local height = text:GetStringHeight()
        Put(text, type(height) == "number" and height > 0 and height or 14, gap)
    end

    Put(block.label, 12, 4)
    PutText(block.title, stop and L.GO_TO:format(stop.name) or L.NO_PLACE, 3)
    local zone = stop and (ns.Places.ZoneName(stop.mapId) or "?")
    PutText(block.where, stop and L.WHERE:format(zone, stop.x * 100, stop.y * 100) or "", 6)
    local name, _, quality = ItemInfo(item[1])
    block.item.id = item[1]
    block.item.icon:SetTexture(ItemIcon(item[1]))
    block.item.name:SetText(name or item[2])
    block.item.name:SetTextColor(QualityColor(quality))
    Put(block.item, ICON, 6)
    PutText(block.act, stop and stop.act or place.act, 4)
    local after = {}
    local later = stop and place.stops[index + 1]
    if later then after[1] = L.THEN:format(later.name) end
    after[#after + 1] = place.note
    PutText(block.after, table.concat(after, "\n"), 4)
    PutText(block.way, WayText(stop), 4)

    -- The buttons, side by side; the map and the way back only when they help.
    used = used + 2
    local x = NEXT_PAD + 2
    block.mapId = stop and stop.mapId or nil
    for _, entry in ipairs({ { block.map, stop }, { block.resume, stop and ns.Nav.Released() }, { block.stop, true } }) do
        local button, wanted = entry[1], entry[2]
        button:ClearAllPoints()
        if wanted then
            button:SetPoint("TOPLEFT", block, "TOPLEFT", x, -used)
            button:Show()
            x = x + button:GetWidth() + BUTTON_GAP
        else
            button:Hide()
        end
    end
    used = used + BUTTON_HEIGHT + NEXT_PAD

    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
    block:SetHeight(used)
    block:Show()
    return used + 6
end

local function HideNext()
    for _, piece in ipairs(pieces) do
        piece.step = nil
        piece:Hide()
    end
    frame.next:Hide()
end

-- Draws the next step at y and returns its height; 0 when the list is done.
local function DrawNext(plan, y)
    local block = frame.next
    HideNext()
    local nextUp = ns.Route.Next(plan)
    if not nextUp then
        return 0
    end
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
    local height
    if #nextUp.steps == 0 then
        -- Everything left asks for more levels.
        block.title:SetWordWrap(true)
        block.title:SetText(L.NEXT_LEVEL:format(nextUp.level, nextUp.group.title))
        block.count:SetText("")
        -- As tall as the sentence: a long zone name wraps to a third line.
        local text = block.title:GetStringHeight()
        height = NEXT_PAD + 16 + (type(text) == "number" and text > 0 and text or 28) + NEXT_PAD
    else
        block.title:SetWordWrap(false)
        block.title:SetText(ns.NextTitle(nextUp))
        block.count:SetText(L.NEXT_COUNT:format(#nextUp.steps))
        local fit = math.floor((INNER - 2 * NEXT_PAD - 2 + PIECE_GAP) / (ICON + PIECE_GAP))
        for index = 1, math.min(#nextUp.steps, fit) do
            pieces[index] = pieces[index] or NewPiece()
            local piece = pieces[index]
            piece.step = nextUp.steps[index]
            piece.icon:SetTexture(ItemIcon(piece.step.item[1]))
            piece:ClearAllPoints()
            piece:SetPoint("TOPLEFT", block, "TOPLEFT",
                NEXT_PAD + 2 + (index - 1) * (ICON + PIECE_GAP), -(NEXT_PAD + 36))
            piece:Show()
        end
        height = NEXT_HEIGHT
    end
    block:SetHeight(height)
    block:Show()
    return height + 6
end

local function DrawHeader(header, group, level)
    local done = group.todo == 0
    local color = done and GREY or GOLD
    header.title:SetText(L.GROUP_COUNT:format(group.title, #group.steps))
    header.title:SetTextColor(color[1], color[2], color[3])
    if group.level and not done then
        local locked = level and level < group.level
        header.right:SetText(L.LEVELS_FROM:format(group.level))
        header.right:SetTextColor(unpack(locked and RED or GREY))
    else
        header.right:SetText("")
    end
end

local function DrawRow(row, step)
    local item = step.item
    row.step = step
    local name, _, quality = ItemInfo(item[1])
    row.icon:SetTexture(ItemIcon(item[1]))
    row.check:SetTexture(step.done and CHECK_DONE or CHECK_TODO)
    row.title:SetText(name or item[2])
    row.title:SetTextColor(QualityColor(quality))

    local sub = L["SLOT_" .. step.slot] .. " · " .. Data.SourceText(item, true)
    if step.have then sub = L["SLOT_" .. step.slot] .. " · " .. L.HAVE_OTHER:format(ns.ItemName(step.have)) end
    row.sub:SetText(sub)
    row.sub:SetTextColor(unpack(step.have and GREEN or GREY))

    if step.done then
        local where = ns.Owned.Where(item[1])
        row.right:SetText(where == "ticked" and L.TICKED or L.OWNED)
        row.right:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
    elseif step.standin then
        row.right:SetText(L.STANDIN)
        row.right:SetTextColor(GREY[1], GREY[2], GREY[3])
    elseif step.locked then
        row.right:SetText(L.LEVEL_NEED:format(item.lvl))
        row.right:SetTextColor(RED[1], RED[2], RED[3])
    else
        row.right:SetText("")
    end
    row:SetAlpha(step.done and 0.55 or 1)
    if ns.Focus and ns.Focus.Is(item[1]) then row.fill:Show() else row.fill:Hide() end
end

local function PlaceChoices(spec, listKey, mode, counts)
    for _, button in ipairs(specButtons) do Select(button, button.key == spec.key) end
    for _, button in ipairs(listButtons) do
        local count = counts[button.key]
        local label = L["LIST_" .. button.key]
        if count and count.total > 0 then label = ("%s %d/%d"):format(label, count.done, count.total) end
        button.label:SetText(label)
        Select(button, button.key == listKey)
    end
    for _, button in ipairs(modeButtons) do Select(button, button.mode == mode) end
end

function UI.Render()
    if not frame then return end
    for _, row in ipairs(rows) do row:Hide() end
    for _, header in ipairs(headers) do header:Hide() end
    frame.empty:Hide()

    local class, spec, listKey, mode = ns.Choice()
    if not class then
        -- A class without a list: say so, and nothing else.
        for _, button in ipairs(modeButtons) do button:Hide() end
        frame.progress:Hide()
        frame.track:Hide()
        frame.bar:Hide()
        frame.notes:Hide()
        frame.next:Hide()
        frame.focus:Hide()
        frame.footer:SetText("")
        frame.more:SetText("")
        frame.empty:ClearAllPoints()
        frame.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -TOP)
        frame.empty:SetText(L.NO_CLASS)
        frame.empty:Show()
        frame:SetHeight(TOP + 60)
        lineCount = 0
        return
    end

    BuildChoices(class)
    local level = ns.PlayerLevel()
    local plan = ns.Route.Build(spec, listKey, mode, ns.Owned.Has, level)
    PlaceChoices(spec, listKey, mode, ns.Route.Counts(spec, mode, ns.Owned.Has))

    -- Progress line, under the two rows of buttons.
    local y = TOP + 2 * (BUTTON_HEIGHT + BUTTON_GAP) + 6
    frame.progress:ClearAllPoints()
    frame.progress:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
    frame.progress:SetText(L.PROGRESS:format(plan.done, plan.total))
    frame.progress:Show()
    local barWidth = INNER - 2 * 64 - BUTTON_GAP - 12
    frame.track:ClearAllPoints()
    frame.track:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(y + 16))
    frame.track:SetWidth(barWidth)
    frame.track:Show()
    local share = plan.total > 0 and plan.done / plan.total or 0
    frame.bar:ClearAllPoints()
    frame.bar:SetPoint("TOPLEFT", frame.track, "TOPLEFT", 0, 0)
    frame.bar:SetWidth(math.max(1, barWidth * share))
    if share > 0 then frame.bar:Show() else frame.bar:Hide() end
    for index, button in ipairs(modeButtons) do
        button:ClearAllPoints()
        button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD - (2 - index) * (64 + BUTTON_GAP), -y)
        button:Show()
    end
    y = y + BUTTON_HEIGHT + 8

    -- What to know about this list, above it.
    local notes = {}
    for _, note in ipairs(plan.notes or {}) do notes[#notes + 1] = Data.Text(note) end
    if #notes > 0 then
        frame.notes:ClearAllPoints()
        frame.notes:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
        frame.notes:SetText(table.concat(notes, "\n"))
        frame.notes:Show()
        local height = frame.notes:GetStringHeight()
        y = y + (type(height) == "number" and height or 14 * #notes) + 8
    else
        frame.notes:Hide()
    end

    -- The piece in focus, else the next step. The block takes its height from
    -- the list's, so the window keeps its size.
    local blockHeight = DrawFocus(y)
    if blockHeight > 0 then HideNext() else blockHeight = DrawNext(plan, y) end
    y = y + blockHeight
    local cap = math.max(LIST_MIN, LIST_CAP - blockHeight)

    -- A change of spec, list or mode starts again from the top.
    local key = spec.key .. listKey .. mode
    if key ~= shownKey then shownKey, offset = key, 0 end

    local lines = Lines(plan)
    lineCount = #lines
    offset = math.max(0, math.min(offset, MaxOffset(lines, cap)))
    local used, drawn, rowIndex, headerIndex = 0, 0, 0, 0
    for index = offset + 1, #lines do
        local line = lines[index]
        if used + line.height > cap then break end
        local widget
        if line.group then
            headerIndex = headerIndex + 1
            headers[headerIndex] = headers[headerIndex] or NewHeader()
            widget = headers[headerIndex]
            DrawHeader(widget, line.group, level)
        else
            rowIndex = rowIndex + 1
            rows[rowIndex] = rows[rowIndex] or NewRow()
            widget = rows[rowIndex]
            DrawRow(widget, line.step)
        end
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(y + used))
        widget:Show()
        used = used + line.height
        drawn = drawn + 1
    end

    if #lines == 0 then
        frame.empty:ClearAllPoints()
        frame.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
        frame.empty:SetText(L.EMPTY_LIST)
        frame.empty:Show()
        used = 24
    elseif plan.total > 0 and plan.done == plan.total and offset == 0 then
        frame.empty:ClearAllPoints()
        frame.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(y + used + 4))
        frame.empty:SetText(L.ALL_DONE)
        frame.empty:Show()
        used = used + 24
    end

    local below = #lines - offset - drawn
    frame.more:SetText(below > 0 and L.MORE_BELOW:format(below) or "")
    frame.footer:SetText(plan.updated and L.UPDATED:format(plan.updated) or L.CHECKED:format(class.checked))
    frame:SetHeight(y + used + FOOTER)
end

-- Several item answers in a row make one redraw.
function UI.QueueRender()
    if renderPending then return end
    renderPending = true
    local function run()
        renderPending = false
        ns.Refresh()
    end
    if C_Timer and C_Timer.After then C_Timer.After(RENDER_DELAY, run) else run() end
end

---------------------------------------------------------------------------
-- Visibility
---------------------------------------------------------------------------

function UI.IsShown()
    return frame ~= nil and frame:IsShown() and true or false
end

function UI.Show()
    if not frame then
        local ok, err = pcall(Build)
        if not ok then
            -- Half a window is worse than none: the next try starts over.
            if frame then pcall(frame.Hide, frame) end
            frame = nil
            error(err, 0)
        end
    end
    frame:Show()
end

function UI.Hide()
    if frame then frame:Hide() end
end

-- For the debug snapshot.
function UI.State()
    return {
        made = frame ~= nil,
        shown = UI.IsShown(),
        lines = lineCount,
        offset = offset,
        rows = #rows,
        headers = #headers,
        focus = frame ~= nil and frame.focus:IsShown() and frame.focus.title:GetText() or nil,
        next = frame ~= nil and frame.next:IsShown() and frame.next.title:GetText() or nil,
    }
end
