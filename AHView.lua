-- Free Auction - the look of the auction house pages, as the game's own auction house: dark panels,
-- gold and parchment text, the game's coin icons, item names in their quality colour, rows that light up
-- under the mouse and a selected row. Built only with the frame API (no LibFreeUI): the pages live inside
-- the auction house window, and LibFreeUI refreshes only its own standalone window.
--
-- Only the textures, fonts and templates below are used. Each is already used by an addon that runs on
-- WoW Forever (WaylaidCost, TradeSkillMaster, FreeLFG, FreeBags) or is a plain client texture:
--   Interface\Buttons\WHITE8X8                      colour fills
--   Interface\MoneyFrame\UI-GoldIcon/-SilverIcon/-CopperIcon   coins (WaylaidCost, TSM)
--   Interface\Buttons\UI-GroupLoot-Pass-Up          delete icon
--   Interface\Icons\INV_Misc_QuestionMark           fallback item icon
--   Fonts\FRIZQT__.TTF                              text font
-- Auctionator's own images (Trash_Icon.tga, Pen_Icon.tga...) and atlases are NOT used: they are not on Forever.

local ADDON, ns = ...
local V = {}
ns.V = V

V.FONT = "Fonts\\FRIZQT__.TTF"
V.WHITE = "Interface\\Buttons\\WHITE8X8"
V.FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
V.ICON_DELETE = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"

V.C = {
    panel   = { 0.165, 0.125, 0.085, 1 },   -- the page background, dark wood
    inset   = { 0.085, 0.064, 0.044, 1 },   -- list and field background
    row     = { 0.120, 0.092, 0.064, 0.95 },
    rowAlt  = { 0.145, 0.112, 0.078, 0.95 },
    select  = { 0.480, 0.345, 0.110, 0.75 },
    hover   = { 1, 0.92, 0.7, 0.14 },
    btn     = { 0.420, 0.075, 0.055, 1 },   -- the red buttons
    btnHi   = { 0.560, 0.110, 0.080, 1 },
    btnOff  = { 0.230, 0.200, 0.170, 1 },
    gold    = { 1, 0.82, 0.10, 1 },         -- titles and selected tabs
    head    = { 0.80, 0.72, 0.55, 1 },      -- column headers, parchment
    text    = { 0.95, 0.93, 0.88, 1 },
    dim     = { 0.66, 0.60, 0.50, 1 },
    bad     = { 1, 0.40, 0.35, 1 },
}

-- A solid colour over the whole frame, on the given layer.
local function Fill(f, layer, rgba)
    local t = f:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints(f)
    t:SetColorTexture(rgba[1], rgba[2], rgba[3], rgba[4] or 1)
    return t
end
V.Fill = Fill

-- A font string in the page font.
function V.Text(parent, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(V.FONT, size or 12, "")
    local c = color or V.C.text
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    return fs
end

local function Group(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    return tostring(n)
end

-- Money as the game shows it: "21 <gold> 0 <silver> 0 <copper>". Silver and copper are shown with gold,
-- and copper alone when there is no gold or silver.
function V.Coins(copper, size)
    size = size or 12
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper % 10000 / 100)
    local c = copper % 100
    local function icon(kind)
        return ("|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:2:0|t"):format(kind, size, size)
    end
    if g > 0 then
        return Group(g) .. icon("Gold") .. " " .. s .. icon("Silver") .. " " .. c .. icon("Copper")
    elseif s > 0 then
        return s .. icon("Silver") .. " " .. c .. icon("Copper")
    end
    return c .. icon("Copper")
end

-- Item data that arrives late (the game caches items on demand): the open pages are drawn again.
local dataFrame = CreateFrame("Frame")
dataFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
dataFrame:SetScript("OnEvent", function()
    if ns.OnChanged and ns.AHIsOpen and ns.AHIsOpen() then ns.OnChanged() end
end)

-- RGB of an item quality (white when the game does not know the colour yet).
function V.QualityColor(q)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- Icon and quality of an item, read at draw time (only the rows on screen ask the game).
function V.ItemInfo(itemID)
    local icon, quality
    if itemID then
        if C_Item and C_Item.GetItemInfoInstant then
            local ok, _, _, _, _, ic = pcall(C_Item.GetItemInfoInstant, itemID)
            if ok then icon = ic end
        end
        if GetItemInfo then
            local ok, _, _, q = pcall(GetItemInfo, itemID)
            if ok then quality = q end
        end
    end
    return icon or V.FALLBACK_ICON, quality or 1
end

-- A button: a red panel with gold text. Mark(true) shows it as the selected tab.
function V.Button(parent, label, w, h, fn, primary)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 24)
    b.bg = Fill(b, "BACKGROUND", primary and V.C.btnHi or V.C.btn)
    Fill(b, "HIGHLIGHT", { 1, 1, 1, 0.10 })
    b.label = V.Text(b, 12, V.C.gold)
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.label:SetText(label or "")
    b.enabled = true
    b:SetScript("OnClick", function(self)
        if self.enabled and fn then fn(self) end
    end)
    function b:SetEnabled(on)
        self.enabled = on and true or false
        self:SetAlpha(self.enabled and 1 or 0.45)
    end
    function b:Mark(on)
        self.marked = on and true or false
        local c = on and V.C.btnHi or V.C.btnOff
        self.bg:SetColorTexture(c[1], c[2], c[3], c[4])
        self.label:SetTextColor(V.C.gold[1], V.C.gold[2], V.C.gold[3], 1)
    end
    return b
end

-- A one-line text field on a dark inset.
function V.Input(parent, w, h)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetSize(w, h or 24)
    Fill(eb, "BACKGROUND", V.C.inset)
    eb:SetFont(V.FONT, 12, "")
    eb:SetTextColor(V.C.text[1], V.C.text[2], V.C.text[3], 1)
    eb:SetTextInsets(6, 6, 0, 0)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- a disabled field keeps its text and is dimmed (the quantity of a single item)
    function eb:SetEnabled(on)
        self.enabled = on and true or false
        self:SetAlpha(self.enabled and 1 or 0.45)
        if not self.enabled then self:ClearFocus() end
    end
    return eb
end

-- Row height of every list.
local ROW_H = 26
V.ROW_H = ROW_H

-- A list with column headers and rows. cols = { { label, w, right, kind } }, kind "text" (default), "money"
-- (a copper amount, or a string shown as it is) or "item" ({ name, itemID }: icon and name in quality colour).
-- L:Set(rows, emptyText) with rows = { { cells = {...}, selected, onClick } }. The list scrolls with the wheel.
-- bottomPad: space kept free at the bottom of the parent (for the controls under the list).
function V.List(parent, cols, left, top, bottomPad)
    local L = { cols = cols, data = {}, rows = {}, offset = 0, bottomPad = bottomPad or 0, shown = true }
    local x = 6
    L.headers = {}
    for i, c in ipairs(cols) do
        local fs = V.Text(parent, 11, V.C.head)
        fs:SetPoint("TOPLEFT", parent, "TOPLEFT", left + x, top)
        fs:SetWidth(c.w)
        fs:SetJustifyH(c.right and "RIGHT" or "LEFT")
        fs:SetText(string.upper(c.label))
        L.headers[i] = fs
        c.x = x
        x = x + c.w + 8
    end
    L.width = x - 8
    L.rowTop = top - 22
    L.empty = V.Text(parent, 12, V.C.dim)
    L.empty:SetPoint("TOPLEFT", parent, "TOPLEFT", left + 6, top - 30)
    L.empty:SetWidth(L.width)

    local function Visible()
        local ph = parent:GetHeight() or 0
        return math.max(1, math.floor((ph - L.bottomPad + (top - 22)) / ROW_H))
    end
    L.Visible = Visible

    local function Make(i)
        local row = CreateFrame("Button", nil, parent)
        row:SetSize(L.width + 12, ROW_H)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", left, L.rowTop - (i - 1) * ROW_H)
        row.bg = Fill(row, "BACKGROUND", (i % 2 == 0) and V.C.rowAlt or V.C.row)
        Fill(row, "HIGHLIGHT", V.C.hover)
        row.sel = Fill(row, "ARTWORK", V.C.select)
        row.sel:Hide()
        row.cells, row.icons = {}, {}
        for j, c in ipairs(cols) do
            if c.kind == "item" then
                local ic = row:CreateTexture(nil, "OVERLAY")
                ic:SetSize(22, 22)
                ic:SetPoint("LEFT", row, "LEFT", c.x, 0)
                row.icons[j] = ic
                local fs = V.Text(row, 12, V.C.text)
                fs:SetPoint("LEFT", row, "LEFT", c.x + 28, 0)
                fs:SetWidth(c.w - 28)
                fs:SetWordWrap(false)
                row.cells[j] = fs
            else
                local fs = V.Text(row, 12, V.C.text)
                fs:SetPoint("LEFT", row, "LEFT", c.x, 0)
                fs:SetWidth(c.w)
                fs:SetWordWrap(false)
                fs:SetJustifyH(c.right and "RIGHT" or "LEFT")
                row.cells[j] = fs
            end
        end
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, d) L:Scroll(-d) end)
        row:SetScript("OnClick", function()
            if row.data and row.data.onClick then row.data.onClick() end
        end)
        return row
    end

    local function Paint(row, data)
        row.data = data
        row.sel:SetShown(data.selected and true or false)
        for j, c in ipairs(cols) do
            local v = data.cells[j]
            local fs = row.cells[j]
            if c.kind == "item" then
                local name = (type(v) == "table" and v.name) or ""
                local icon, quality = V.ItemInfo(type(v) == "table" and v.itemID or nil)
                row.icons[j]:SetTexture(icon)
                fs:SetText(name)
                fs:SetTextColor(V.QualityColor(quality))
            elseif c.kind == "money" and type(v) == "number" then
                fs:SetText(V.Coins(v))
                fs:SetTextColor(V.C.text[1], V.C.text[2], V.C.text[3], 1)
            else
                fs:SetText(v ~= nil and tostring(v) or "")
                local col = data.color and data.color[j] or V.C.text
                fs:SetTextColor(col[1], col[2], col[3], col[4] or 1)
            end
        end
    end

    function L:Redraw()
        local n = Visible()
        local maxOff = math.max(0, #self.data - n)
        if self.offset > maxOff then self.offset = maxOff end
        self.empty:SetText((#self.data == 0 and self.emptyText) or "")
        for i = 1, math.max(n, #self.rows) do
            local row = self.rows[i]
            local data = self.data[self.offset + i]
            if self.shown and i <= n and data then
                if not row then row = Make(i); self.rows[i] = row end
                Paint(row, data)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
        for _, h in ipairs(self.headers) do h:SetShown(self.shown) end
        if not self.shown then self.empty:SetText("") end
    end

    function L:Set(rows, emptyText)
        self.data = rows or {}
        self.emptyText = emptyText or ""
        self:Redraw()
    end

    function L:Scroll(step)
        self.offset = math.max(0, self.offset + step)
        self:Redraw()
    end

    function L:SetShown(on)
        self.shown = on and true or false
        self:Redraw()
    end

    return L
end

-- The sidebar tree: rows of text with up to three small actions at the right.
-- T:Set(rows) with rows = { { text, color, indent, selected, onClick, actions = { { label|icon, fn, tip } } } }
function V.Tree(parent, left, top, bottomPad, width)
    local T = { data = {}, rows = {}, offset = 0, bottomPad = bottomPad or 0 }
    local function Visible()
        local ph = parent:GetHeight() or 0
        return math.max(1, math.floor((ph - T.bottomPad + top) / ROW_H))
    end
    local function Make(i)
        local row = CreateFrame("Button", nil, parent)
        row:SetSize(width, ROW_H)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", left, top - (i - 1) * ROW_H)
        row.bg = Fill(row, "BACKGROUND", (i % 2 == 0) and V.C.rowAlt or V.C.row)
        Fill(row, "HIGHLIGHT", V.C.hover)
        row.sel = Fill(row, "ARTWORK", V.C.select)
        row.sel:Hide()
        row.caption = V.Text(row, 12, V.C.text)
        row.caption:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.caption:SetWordWrap(false)
        row.acts = {}
        for k = 1, 3 do
            local b = CreateFrame("Button", nil, row)
            b:SetSize(20, 20)
            b:SetPoint("RIGHT", row, "RIGHT", -4 - (3 - k) * 24, 0)
            b.tex = b:CreateTexture(nil, "OVERLAY")
            b.tex:SetAllPoints(b)
            b.label = V.Text(b, 11, V.C.gold)
            b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
            b:SetScript("OnClick", function()
                if b.fn then b.fn() end
            end)
            -- the tooltip names the action (set in Paint)
            b:SetScript("OnEnter", function(self)
                if self.tip and GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:AddLine(self.tip)
                    GameTooltip:Show()
                end
            end)
            b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            row.acts[k] = b
        end
        row:SetScript("OnClick", function()
            if row.data and row.data.onClick then row.data.onClick() end
        end)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, d) T:Scroll(-d) end)
        return row
    end
    local function Paint(row, data)
        row.data = data
        row.sel:SetShown(data.selected and true or false)
        row.caption:SetText(data.text or "")
        local c = data.color or V.C.text
        row.caption:SetTextColor(c[1], c[2], c[3], 1)
        row.caption:SetPoint("LEFT", row, "LEFT", 6 + (data.indent or 0) * 16, 0)
        for k, b in ipairs(row.acts) do
            local a = data.actions and data.actions[k]
            if a then
                b:Show()
                b.fn = a.fn
                if a.atlas or a.icon then
                    if a.atlas then b.tex:SetAtlas(a.atlas) else b.tex:SetTexture(a.icon) end
                    b.tex:Show(); b.label:SetText("")
                else
                    b.tex:Hide(); b.label:SetText(a.label or "")
                end
                b.tip = a.tip
            else
                b:Hide()
            end
        end
    end
    function T:Redraw()
        local n = Visible()
        local maxOff = math.max(0, #self.data - n)
        if self.offset > maxOff then self.offset = maxOff end
        for i = 1, math.max(n, #self.rows) do
            local row = self.rows[i]
            local data = self.data[self.offset + i]
            if i <= n and data then
                if not row then row = Make(i); self.rows[i] = row end
                Paint(row, data)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
    end
    function T:Set(rows)
        self.data = rows or {}
        self:Redraw()
    end
    function T:Scroll(step)
        self.offset = math.max(0, self.offset + step)
        self:Redraw()
    end
    return T
end

return V
