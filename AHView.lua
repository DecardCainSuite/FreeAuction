-- Free Auction - the interface elements of every page, in the look of the Free suite (graphite and ember, as
-- LibFreeUI): framed panels with a title band, lists with a header, separators and a scroll bar, coins, item
-- icons with their quality border, buttons, fields, segmented choices, dropdown, message strip.
--
-- LibFreeUI gives the colours and the font. Its own widgets are not used here: they are refreshed only with
-- its standalone window, and the pages below live in the auction house window.
-- Game textures used: Interface\Buttons\WHITE8X8 and the three coins of Interface\MoneyFrame (both used by
-- other addons on this client). Every other image is in Media\.

local ADDON, ns = ...
local UI = LibStub("LibFreeUI-1.0")
local V = {}
ns.V = V

local WHITE = "Interface\\Buttons\\WHITE8X8"
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
V.FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
V.MEDIA = MEDIA

local C = {}
for k, v in pairs(UI.C) do C[k] = v end
C.inset  = { 0.055, 0.058, 0.068, 1 }     -- lists and fields, darker than the panel around them
C.head   = { 0.125, 0.132, 0.150, 1 }     -- title band of a panel, header of a list
C.line   = { 1, 1, 1, 0.08 }
C.zebra  = { 1, 1, 1, 0.022 }
C.over   = { 1, 1, 1, 0.055 }
C.select = { 1, 0.54, 0.24, 0.15 }
V.C = C

-- ------------------------------------------------------------ drawing

function V.Fill(parent, color, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetTexture(WHITE)
    t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return t
end

local function FillAll(parent, color, layer, sub)
    local t = V.Fill(parent, color, layer, sub)
    t:SetAllPoints(parent)
    return t
end

local function Tint(t, c, a) t:SetVertexColor(c[1], c[2], c[3], a or c[4] or 1) end
V.Tint = Tint

-- A one-pixel border around a frame.
function V.Border(f, alpha)
    f.edges = {}
    for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
                         { "TOPLEFT", "BOTTOMLEFT", "v" }, { "TOPRIGHT", "BOTTOMRIGHT", "v" } }) do
        local e = V.Fill(f, { 1, 1, 1, alpha or 0.08 }, "BORDER", 1)
        e:SetPoint(p[1], f, p[1], 0, 0)
        e:SetPoint(p[2], f, p[2], 0, 0)
        if p[3] == "h" then e:SetHeight(1) else e:SetWidth(1) end
        f.edges[i] = e
    end
end
function V.BorderColor(f, r, g, b, a) for _, e in ipairs(f.edges) do e:SetVertexColor(r, g, b, a or 1) end end

-- A line of text: left aligned, cut with "..." when it is longer than its width.
function V.Text(parent, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    UI.SetFont(fs, size or 12)
    local c = color or C.text
    fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end
local function Ink(fs, c) fs:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
V.Ink = Ink

-- An image of Media\, white in the file, coloured here.
function V.Glyph(parent, name, size, color, layer)
    local t = parent:CreateTexture(nil, layer or "OVERLAY")
    t:SetTexture(MEDIA .. name)
    t:SetSize(size, size)
    Tint(t, color or C.dim)
    return t
end

local function ShowTip(owner, text)
    if not (text and GameTooltip) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(text, 1, 1, 1, true)
    GameTooltip:Show()
end
local function HideTip() if GameTooltip then GameTooltip:Hide() end end

-- ------------------------------------------------------------ money and items

local function Group(n)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    return tostring(n)
end
V.Group = Group

local function Coin(kind, size)
    return ("|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:2:0|t"):format(kind, size, size)
end

-- Money with the game's coins: "21 [gold] 05 [silver] 00 [copper]".
function V.Coins(copper, size)
    size = size or 12
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    if g > 0 then
        return ("%s%s %02d%s %02d%s"):format(Group(g), Coin("Gold", size), s, Coin("Silver", size), c, Coin("Copper", size))
    elseif s > 0 then
        return ("%d%s %02d%s"):format(s, Coin("Silver", size), c, Coin("Copper", size))
    end
    return c .. Coin("Copper", size)
end

-- The largest unit only, for the scale of the chart.
function V.CoinsShort(copper, size)
    size = size or 10
    copper = math.floor(tonumber(copper) or 0)
    if copper >= 10000 then
        local g = copper / 10000
        return (g >= 10 and Group(math.floor(g + 0.5)) or (("%.1f"):format(g):gsub("%.0$", ""))) .. Coin("Gold", size)
    elseif copper >= 100 then
        return math.floor(copper / 100 + 0.5) .. Coin("Silver", size)
    end
    return copper .. Coin("Copper", size)
end

function V.QualityColor(q)
    local c = q and q ~= 1 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return { c.r, c.g, c.b, 1 } end
    return C.text
end

-- Icon, quality and name of an item, read when it is drawn. The name is nil until the game knows it
-- (GET_ITEM_INFO_RECEIVED then draws the page again).
function V.ItemInfo(itemID)
    local icon, quality, name
    if itemID and C_Item then
        if C_Item.GetItemInfoInstant then
            local ok, _, _, _, _, ic = pcall(C_Item.GetItemInfoInstant, itemID)
            if ok then icon = ic end
        end
        if C_Item.GetItemInfo then
            local ok, n, _, q = pcall(C_Item.GetItemInfo, itemID)
            if ok then name, quality = n, tonumber(q) end
        end
    end
    return icon or V.FALLBACK_ICON, quality or 1, name
end

-- An item icon with a border in the colour of the item's quality.
function V.Icon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    FillAll(f, C.inset)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    V.Border(f, 0.2)
    function f:SetItem(itemID)
        local icon, quality = V.ItemInfo(itemID)
        self.tex:SetTexture(icon)
        if quality >= 2 then
            local c = V.QualityColor(quality)
            V.BorderColor(self, c[1], c[2], c[3], 0.9)
        else
            V.BorderColor(self, 1, 1, 1, 0.2)
        end
    end
    return f
end

-- The game's own tooltip of an item, with extra lines under it.
function V.ItemTip(owner, itemID, lines)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if itemID and GameTooltip.SetHyperlink then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. itemID) end
    for _, l in ipairs(lines or {}) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- Item data that arrives late: the open page is drawn again, once per burst of answers.
local waiting = false
local dataFrame = CreateFrame("Frame")
dataFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
pcall(dataFrame.RegisterEvent, dataFrame, "ITEM_KEY_ITEM_INFO_RECEIVED")     -- the same for a row of a search
dataFrame:SetScript("OnEvent", function()
    if waiting then return end
    waiting = true
    C_Timer.After(0.2, function() waiting = false; if ns.RefreshPage then ns.RefreshPage() end end)
end)

-- ------------------------------------------------------------ panel

-- A framed block. With a title: a band at the top with the title at the left, and p.info at the right.
-- The content goes in p.body.
function V.Panel(parent, title)
    local p = CreateFrame("Frame", nil, parent)
    FillAll(p, C.panel)
    p.body = CreateFrame("Frame", nil, p)
    if title then
        local h = CreateFrame("Frame", nil, p)
        h:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
        h:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -1)
        h:SetHeight(27)
        FillAll(h, C.head)
        local line = V.Fill(h, C.line, "BORDER")
        line:SetHeight(1)
        line:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 0, 0)
        line:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", 0, 0)
        p.title = V.Text(h, 13, C.text)
        p.title:SetPoint("LEFT", h, "LEFT", 10, 0)
        p.title:SetText(title)
        p.info = V.Text(h, 11, C.muted)
        p.info:SetPoint("RIGHT", h, "RIGHT", -10, 0)
        p.info:SetJustifyH("RIGHT")
        p.head = h
        p.body:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -28)
    else
        p.body:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
    end
    p.body:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -1, 1)
    V.Border(p, 0.09)
    return p
end

-- A thin horizontal separator, y below the top of the parent.
function V.Line(parent, y, inset)
    local t = V.Fill(parent, C.line, "BORDER")
    t:SetHeight(1)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", inset or 0, y)
    t:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -(inset or 0), y)
    return t
end

-- ------------------------------------------------------------ buttons

-- primary: orange, one per block at most. b.tip: tooltip; b.why: the reason shown while the button is disabled.
function V.Button(parent, label, w, h, fn, primary)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 24)
    b.enabled = true
    b.bg = FillAll(b, primary and C.accent or C.control)
    if not primary then V.Border(b, 0.10) end
    b.label = V.Text(b, 12, primary and C.onAccent or C.text)
    b.label:SetJustifyH("CENTER")
    b.label:SetPoint("LEFT", b, "LEFT", 4, 0)
    b.label:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.label:SetText(label or "")
    b:SetScript("OnEnter", function(s)
        if s.enabled then Tint(s.bg, primary and C.accentHi or C.hover) end
        ShowTip(s, (not s.enabled and s.why) or s.tip)
    end)
    b:SetScript("OnLeave", function(s) Tint(s.bg, primary and s.enabled and C.accent or C.control); HideTip() end)
    b:SetScript("OnClick", function(s) if s.enabled and fn then fn(s) end end)
    -- the button keeps the mouse while disabled, so that its tooltip can say why
    function b:SetEnabled(on)
        self.enabled = on and true or false
        Tint(self.bg, not self.enabled and C.control or self:IsMouseOver() and (primary and C.accentHi or C.hover) or primary and C.accent or C.control)
        Ink(self.label, not self.enabled and C.muted or primary and C.onAccent or C.text)
        self:SetAlpha(self.enabled and 1 or 0.7)
    end
    return b
end

-- A small image that acts as a button: grey, orange under the mouse (red for a deletion).
function V.IconButton(parent, image, size, tip, fn)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size + 8, size + 8)
    b.tex = V.Glyph(b, image, size, C.muted)
    b.tex:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.tip, b.fn, b.color = tip, fn, C.muted
    b:SetScript("OnEnter", function(s) Tint(s.tex, s.danger and C.bad or C.accent); ShowTip(s, s.tip) end)
    b:SetScript("OnLeave", function(s) Tint(s.tex, s.color); HideTip() end)
    b:SetScript("OnClick", function(s) if s.fn then s.fn(s) end end)
    return b
end

-- Several choices side by side, one selected. items = { { key, label } }; seg:Set(key), seg:Label(key, text).
function V.Segmented(parent, items, w, h, pick)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetSize(w, h or 24)
    FillAll(seg, C.inset)
    V.Border(seg, 0.10)
    seg.buttons = {}
    local bw = (w - 4) / #items
    for i, it in ipairs(items) do
        local b = CreateFrame("Button", nil, seg)
        b:SetSize(bw, (h or 24) - 4)
        b:SetPoint("LEFT", seg, "LEFT", 2 + (i - 1) * bw, 0)
        b.sel = FillAll(b, C.accent, "ARTWORK")
        b.sel:Hide()
        FillAll(b, C.over, "HIGHLIGHT")
        b.label = V.Text(b, 12, C.dim)
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.label:SetText(it[2])
        b:SetScript("OnClick", function() pick(it[1]) end)
        seg.buttons[it[1]] = b
    end
    function seg:Set(key)
        for k, b in pairs(self.buttons) do
            b.marked = (k == key)
            b.sel:SetShown(b.marked)
            Ink(b.label, b.marked and C.onAccent or C.dim)
        end
    end
    function seg:Label(key, text) self.buttons[key].label:SetText(text) end
    return seg
end

-- ------------------------------------------------------------ fields

-- o = { hint (grey text while empty), image (at the left), onEnter, onEdit (typed by the player), number, center }
function V.Input(parent, w, h, o)
    o = o or {}
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetSize(w, h or 24)
    UI.SetFont(eb, 12)
    Ink(eb, C.text)
    eb:SetAutoFocus(false)
    local left = o.image and 26 or o.center and 3 or 8
    eb:SetTextInsets(left, o.center and 3 or 8, 0, 0)
    if o.number then eb:SetNumeric(true) end
    eb:SetJustifyH(o.center and "CENTER" or "LEFT")
    FillAll(eb, C.inset)
    V.Border(eb, 0.16)
    if o.image then
        V.Glyph(eb, o.image, 12, C.muted):SetPoint("LEFT", eb, "LEFT", 8, 0)
    end
    local hint = V.Text(eb, 12, C.muted)
    hint:SetPoint("LEFT", eb, "LEFT", left, 0)
    hint:SetPoint("RIGHT", eb, "RIGHT", -8, 0)
    hint:SetText(o.hint or "")
    if o.center then hint:SetJustifyH("CENTER"); hint:SetPoint("RIGHT", eb, "RIGHT", -3, 0) end
    eb.hint = hint
    if o.tip then
        eb:SetScript("OnEnter", function(s) ShowTip(s, o.tip) end)
        eb:SetScript("OnLeave", HideTip)
    end
    function eb:PaintHint() self.hint:SetShown((self:GetText() or "") == "") end
    -- the game calls OnTextChanged after SetText too, with user = false
    eb:SetScript("OnTextChanged", function(s, user)
        s:PaintHint()
        if user and o.onEdit then o.onEdit(s) end
    end)
    eb:SetScript("OnEditFocusGained", function(s) V.BorderColor(s, C.accent[1], C.accent[2], C.accent[3], 0.9); s:HighlightText() end)
    eb:SetScript("OnEditFocusLost", function(s) V.BorderColor(s, 1, 1, 1, 0.16); s:HighlightText(0, 0) end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(s) s:ClearFocus(); if o.onEnter then o.onEnter(s) end end)
    -- writes a value from the code (not while the player types in the field)
    function eb:Put(text)
        if not self:HasFocus() then self:SetText(text or "") end
        self:PaintHint()
    end
    return eb
end

-- A field of several lines, for a pasted text. p.box is the edit box; onEdit(text) when the player changes it.
function V.Paste(parent, w, h, hint, onEdit)
    local p = CreateFrame("Frame", nil, parent)
    p:SetSize(w, h)
    p:EnableMouse(true)
    FillAll(p, C.inset)
    V.Border(p, 0.16)
    local scroll = CreateFrame("ScrollFrame", nil, p)
    scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -6)
    scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8, 6)
    local eb = CreateFrame("EditBox", nil, scroll)
    p.box = eb
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetSize(w - 16, h - 12)
    UI.SetFont(eb, 12)
    Ink(eb, C.text)
    eb:SetJustifyH("LEFT")
    eb:SetJustifyV("TOP")
    scroll:SetScrollChild(eb)
    p.hint = V.Text(p, 12, C.muted)
    p.hint:SetPoint("CENTER", p, "CENTER", 0, 0)
    p.hint:SetText(hint or "")
    local function Paint() p.hint:SetShown((eb:GetText() or "") == "") end
    eb:SetScript("OnTextChanged", function(s, user) Paint(); if user then onEdit(s:GetText() or "") end end)
    eb:SetScript("OnEditFocusGained", function() V.BorderColor(p, C.accent[1], C.accent[2], C.accent[3], 0.9) end)
    eb:SetScript("OnEditFocusLost", function() V.BorderColor(p, 1, 1, 1, 0.16) end)
    eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    -- the line of the cursor stays in view
    eb:SetScript("OnCursorChanged", function(_, _, y, _, lh)
        local top, high = scroll:GetVerticalScroll(), scroll:GetHeight()
        y = -(y or 0)
        if y < top then scroll:SetVerticalScroll(y) elseif y + (lh or 14) > top + high then scroll:SetVerticalScroll(y + (lh or 14) - high) end
    end)
    p:SetScript("OnMouseDown", function() eb:SetFocus() end)
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", function(_, d)
        scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll() - 28 * d)))
    end)
    return p
end

-- Gold, silver and copper fields. m:Put(copper or nil), m:Value() -> copper, or nil when the fields are empty.
function V.Money(parent, onEdit)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(170, 24)
    m.box = {}
    local x, order = 0, { { "g", 54, "Gold" }, { "s", 28, "Silver" }, { "c", 28, "Copper" } }
    for _, d in ipairs(order) do
        local eb = V.Input(m, d[2], 24, { number = true, center = true, onEdit = function() onEdit(m) end })
        eb:SetPoint("LEFT", m, "LEFT", x, 0)
        eb:SetMaxLetters(d[1] == "g" and 7 or 2)
        local coin = m:CreateTexture(nil, "ARTWORK")
        coin:SetTexture("Interface\\MoneyFrame\\UI-" .. d[3] .. "Icon")
        coin:SetSize(12, 12)
        coin:SetPoint("LEFT", eb, "RIGHT", 3, 0)
        m.box[d[1]] = eb
        x = x + d[2] + 21
    end
    m.box.g:SetScript("OnTabPressed", function() m.box.s:SetFocus() end)
    m.box.s:SetScript("OnTabPressed", function() m.box.c:SetFocus() end)
    m.box.c:SetScript("OnTabPressed", function() m.box.g:SetFocus() end)
    function m:Value()
        local g, s, c = self.box.g:GetText(), self.box.s:GetText(), self.box.c:GetText()
        if g == "" and s == "" and c == "" then return nil end
        return (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
    end
    function m:Put(copper)
        if not copper then
            for _, b in pairs(self.box) do b:Put("") end
            return
        end
        self.box.g:Put(tostring(math.floor(copper / 10000)))
        self.box.s:Put(tostring(math.floor(copper % 10000 / 100)))
        self.box.c:Put(tostring(copper % 100))
    end
    function m:Drop() for _, b in pairs(self.box) do b:ClearFocus() end end
    return m
end

-- A quantity: minus, field, plus. q:Set(value, max); change(value) when the player changes it.
function V.Quantity(parent, change)
    local q = CreateFrame("Frame", nil, parent)
    q:SetSize(104, 24)
    q.value, q.max, q.enabled = 1, 1, true
    local function To(v)
        if not q.enabled then return end
        v = math.max(1, math.min(q.max, v))
        q.box:ClearFocus()
        change(v)
    end
    q.box = V.Input(q, 50, 24, { number = true, center = true, onEdit = function(s) change(tonumber(s:GetText()) or 0) end })
    q.box:SetPoint("LEFT", q, "LEFT", 27, 0)
    local function Step(image, point, d)
        local b = V.Button(q, "", 24, 24, function() To((q.value or 0) + d) end)
        b:SetPoint(point, q, point, 0, 0)
        V.Glyph(b, image, 11, C.text):SetPoint("CENTER", b, "CENTER", 0, 0)
        return b
    end
    q.less, q.more = Step("minus", "LEFT", -1), Step("plus", "RIGHT", 1)
    function q:Set(value, max)
        self.value, self.max = value, math.max(1, max or 1)
        self.box:Put(tostring(value or 1))
    end
    function q:SetEnabled(on)
        self.enabled = on and true or false
        self:SetAlpha(on and 1 or 0.4)
        self.box:EnableMouse(self.enabled)
        if not on then self.box:ClearFocus() end
    end
    return q
end

-- A closed box that opens a list of choices. items() -> { { key, label } }.
function V.Dropdown(parent, w, items, get, set)
    local ROW, MAX = 22, 12
    local b = V.Button(parent, "", w, 24)
    b.label:SetJustifyH("LEFT")
    b.label:SetPoint("LEFT", b, "LEFT", 10, 0)
    b.label:SetPoint("RIGHT", b, "RIGHT", -26, 0)
    V.Glyph(b, "down", 12, C.dim):SetPoint("RIGHT", b, "RIGHT", -9, 0)
    local list = CreateFrame("Frame", nil, b)
    list:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
    list:EnableMouse(true)
    FillAll(list, C.head)
    V.Border(list, 0.18)
    list:Hide()
    local rows, offset = {}, 0
    local function Render()
        local its = items()
        local n = math.min(MAX, #its)
        offset = math.max(0, math.min(offset, #its - n))
        list:SetSize(w, n * ROW + 4)
        for i = 1, math.max(n, #rows) do
            local it, r = its[offset + i], rows[i]
            if i <= n and it then
                if not r then
                    r = CreateFrame("Button", nil, list)
                    r:SetSize(w - 4, ROW)
                    r:SetPoint("TOPLEFT", list, "TOPLEFT", 2, -2 - (i - 1) * ROW)
                    FillAll(r, C.over, "HIGHLIGHT")
                    r.text = V.Text(r, 12, C.text)
                    r.text:SetPoint("LEFT", r, "LEFT", 8, 0)
                    r.text:SetPoint("RIGHT", r, "RIGHT", -8, 0)
                    r:SetScript("OnClick", function(s) list:Hide(); set(s.key) end)
                    rows[i] = r
                end
                r.key = it[1]
                r.text:SetText(it[2])
                Ink(r.text, it[1] == get() and C.accent or C.text)
                r:Show()
            elseif r then
                r:Hide()
            end
        end
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, d) offset = offset - d; Render() end)
    b:SetScript("OnHide", function() list:Hide() end)
    b:SetScript("OnClick", function()
        if list:IsShown() then return list:Hide() end
        list:SetFrameStrata("FULLSCREEN_DIALOG")     -- set at each opening: Free Hub changes the strata around it
        Render()
        for _, r in ipairs(rows) do r:SetFrameLevel(list:GetFrameLevel() + 2) end     -- above the list, or it takes their clicks
        list:Show()
    end)
    local L = LibStub and LibStub("LibFreeUI-1.0", true)
    if L and L.ListMouse then L.ListMouse(list, rows) end
    b.list = list
    function b:Paint()
        for _, it in ipairs(items()) do if it[1] == get() then self.label:SetText(it[2]) end end
        if list:IsShown() then Render() end
    end
    return b
end

-- ------------------------------------------------------------ scrolling

-- A slim bar at the right of a list. bar:Paint(offset, visible, total); moved(offset) when it is dragged.
function V.ScrollBar(parent, top, moved)
    local bar = CreateFrame("Button", nil, parent)
    bar:SetWidth(10)
    bar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -2, top)
    bar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -2, 3)
    local track = V.Fill(bar, { 1, 1, 1, 0.06 })
    track:SetWidth(4)
    track:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -2, 0)
    track:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -2, 0)
    local thumb = V.Fill(bar, C.accent, "ARTWORK")
    thumb:SetWidth(4)
    local st = { offset = 0, visible = 1, total = 1 }
    function bar:Paint(offset, visible, total)
        st.offset, st.visible, st.total = offset, visible, total
        self:SetShown(total > visible)
        if total <= visible then return end
        local h = self:GetHeight() or 0
        local th = math.max(24, h * visible / total)
        thumb:SetHeight(th)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, -(h - th) * offset / (total - visible))
    end
    local function Follow()
        if not GetCursorPosition then return end
        local _, y = GetCursorPosition()
        local h, top_ = bar:GetHeight() or 0, bar:GetTop()
        if not top_ or h <= 0 then return end
        local th = math.max(24, h * st.visible / st.total)
        local frac = (top_ - y / bar:GetEffectiveScale() - th / 2) / math.max(1, h - th)
        moved(math.floor(math.max(0, math.min(1, frac)) * (st.total - st.visible) + 0.5))
    end
    bar:SetScript("OnMouseDown", function(s) s:SetScript("OnUpdate", Follow) end)
    bar:SetScript("OnMouseUp", function(s) s:SetScript("OnUpdate", nil) end)
    bar:SetScript("OnHide", function(s) s:SetScript("OnUpdate", nil) end)
    bar:Hide()
    return bar
end

-- The message of an empty list: an image, one line, and what to do under it.
function V.Empty(parent, top)
    local e = CreateFrame("Frame", nil, parent)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, top or 0)
    e:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 0)
    e.image = V.Glyph(e, "tag", 32, { 1, 1, 1, 0.10 })
    e.image:SetPoint("BOTTOM", e, "CENTER", 0, 18)
    e.title = V.Text(e, 13, C.dim)
    e.title:SetJustifyH("CENTER")
    e.title:SetPoint("CENTER", e, "CENTER", 0, 3)
    e.hint = V.Text(e, 11, C.muted)
    e.hint:SetJustifyH("CENTER")
    e.hint:SetWordWrap(true)
    e.hint:SetPoint("TOP", e, "CENTER", 0, -9)
    -- msg = text, or { title, hint, image }
    function e:Set(msg)
        if type(msg) == "string" then msg = { msg } end
        self:SetShown(msg ~= nil)
        if not msg then return end
        self.title:SetText(msg[1] or "")
        self.hint:SetWidth(math.max(80, math.min(420, self:GetWidth() or 420)))
        self.hint:SetText(msg[2] or "")
        self.image:SetTexture(MEDIA .. (msg[3] or "tag"))
    end
    return e
end

-- ------------------------------------------------------------ list

V.ROW = 24
local HEAD, PADL, PADR, GAP = 22, 10, 16, 10

-- A list with a header. The caller anchors L. cols = { { label, w, flex, right, kind, sort } }:
--   flex: takes the width left; drop: hidden when the flex column would be too narrow; kind "item" ({ name, itemID }), "money" (copper; a string is shown as it is),
--   "state" ({ text, color }: a coloured dot and its text) or plain text; sort = false: no sorting on this column.
-- L:Set(rows, empty): rows = { { cells, selected, dim, onClick, itemID, tip = { lines }, color = { [column] }, sort = { [column] } } }
function V.List(parent, cols)
    local L = CreateFrame("Frame", nil, parent)
    L.data, L.view, L.rows, L.offset = {}, {}, {}, 0
    FillAll(L, C.inset)
    local band = V.Fill(L, C.head, "BACKGROUND", 1)
    band:SetPoint("TOPLEFT", L, "TOPLEFT", 0, 0)
    band:SetPoint("TOPRIGHT", L, "TOPRIGHT", 0, 0)
    band:SetHeight(HEAD)
    V.Line(L, -HEAD)
    L:EnableMouseWheel(true)
    L.empty = V.Empty(L, -HEAD)
    L.empty:Hide()

    local Sorted
    L.heads = {}
    for i, c in ipairs(cols) do
        local h = CreateFrame("Button", nil, L)
        h:SetHeight(HEAD)
        h.text = V.Text(h, 11, C.muted)
        h.text:SetJustifyH(c.right and "RIGHT" or "LEFT")
        h.text:SetPoint("LEFT", h, "LEFT", 0, 0)
        h.text:SetPoint("RIGHT", h, "RIGHT", 0, 0)
        h.text:SetText(c.label)
        h.arrow = V.Glyph(h, "sort", 9, C.accent)
        h.arrow:Hide()
        if c.sort ~= false then
            h:SetScript("OnEnter", function() Ink(h.text, C.text) end)
            h:SetScript("OnLeave", function() Ink(h.text, L.sortCol == i and C.accent or C.muted) end)
            -- first click: ascending, second: descending, third: the order of the page
            h:SetScript("OnClick", function()
                if L.sortCol ~= i then L.sortCol, L.sortDesc = i, false
                elseif not L.sortDesc then L.sortDesc = true
                else L.sortCol, L.sortDesc = nil, false end
                L.offset = 0
                Sorted()
                L:Redraw()
            end)
        end
        L.heads[i] = h
    end

    local function Key(row, j)
        if row.sort and row.sort[j] ~= nil then return row.sort[j] end
        local v = row.cells[j]
        if type(v) == "table" then return v.name or v[1] or "" end
        return v == nil and "" or v
    end
    function Sorted()
        L.view = {}
        for i, r in ipairs(L.data) do L.view[i] = r; r.order = i end
        local j = L.sortCol
        for i, h in ipairs(L.heads) do
            Ink(h.text, i == j and C.accent or C.muted)
            h.arrow:SetShown(i == j)
            h.arrow:SetTexCoord(0, 1, L.sortDesc and 1 or 0, L.sortDesc and 0 or 1)
        end
        if not j then return end
        table.sort(L.view, function(a, b)
            local x, y = Key(a, j), Key(b, j)
            if type(x) ~= type(y) then x, y = (type(x) == "number") and 1 or 2, (type(y) == "number") and 1 or 2 end
            if type(x) == "string" then x, y = x:lower(), y:lower() end
            if x == y then return a.order < b.order end
            if L.sortDesc then return x > y end
            return x < y
        end)
    end

    -- column places, from the width of the list
    local function Place()
        local W = L:GetWidth() or 0
        if W == L.placed then return end
        L.placed = W
        local fixed, x = -GAP, PADL
        for _, c in ipairs(cols) do c.off = nil; fixed = fixed + (c.flex and 0 or c.w) + GAP end
        local free = W - PADL - PADR - fixed
        for i = #cols, 1, -1 do
            if free < 130 and cols[i].drop then cols[i].off = true; free = free + cols[i].w + GAP end
        end
        free = math.max(60, free)
        for i, c in ipairs(cols) do
            c.x, c.width = x, c.flex and free or c.w
            if not c.off then x = x + c.width + GAP end
            local h = L.heads[i]
            h:SetShown(not c.off)
            h:SetWidth(c.width)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", L, "TOPLEFT", c.x, 0)
            h.arrow:ClearAllPoints()
            -- beside the label: at its right, or at its left for a right-aligned column
            local tw = math.min(h.text:GetStringWidth() or 0, c.width)
            if c.right then h.arrow:SetPoint("RIGHT", h, "RIGHT", -tw - 4, 0) else h.arrow:SetPoint("LEFT", h, "LEFT", tw + 4, 0) end
        end
        for _, row in ipairs(L.rows) do row:Place() end
    end

    local function Make(i)
        local row = CreateFrame("Button", nil, L)
        row:SetHeight(V.ROW)
        row:SetPoint("TOPLEFT", L, "TOPLEFT", 0, -HEAD - 1 - (i - 1) * V.ROW)
        row:SetPoint("TOPRIGHT", L, "TOPRIGHT", 0, -HEAD - 1 - (i - 1) * V.ROW)
        if i % 2 == 0 then FillAll(row, C.zebra) end
        FillAll(row, C.over, "HIGHLIGHT")
        row.sel = FillAll(row, C.select, "BACKGROUND", 1)
        row.mark = V.Fill(row, C.accent, "ARTWORK")
        row.mark:SetWidth(3)
        row.mark:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        local under = V.Fill(row, { 1, 1, 1, 0.04 }, "BORDER")
        under:SetHeight(1)
        under:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        under:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        row.cells, row.lead = {}, {}
        for j, c in ipairs(cols) do
            local fs = V.Text(row, 12, C.text)
            fs:SetJustifyH(c.right and "RIGHT" or "LEFT")
            row.cells[j] = fs
            if c.kind == "item" then
                row.lead[j] = V.Icon(row, 20)
            elseif c.kind == "state" then
                row.lead[j] = V.Glyph(row, "circle", 7, C.muted)
            end
        end
        function row:Place()
            for j, c in ipairs(cols) do
                self.cells[j]:SetShown(not c.off)
                local shift = c.kind == "item" and 26 or c.kind == "state" and 12 or 0
                if self.lead[j] then
                    self.lead[j]:ClearAllPoints()
                    self.lead[j]:SetPoint("LEFT", self, "LEFT", c.x, 0)
                end
                self.cells[j]:ClearAllPoints()
                self.cells[j]:SetPoint("LEFT", self, "LEFT", c.x + shift, 0)
                self.cells[j]:SetWidth(c.width - shift)
            end
        end
        row:SetScript("OnClick", function(s) if s.data and s.data.onClick then s.data.onClick() end end)
        row:SetScript("OnEnter", function(s)
            local d = s.data
            if d and (d.itemID or d.tip) then V.ItemTip(s, d.itemID, d.tip) end
        end)
        row:SetScript("OnLeave", HideTip)
        row:Place()
        return row
    end

    local function Paint(row, d)
        row.data = d
        row.sel:SetShown(d.selected and true or false)
        row.mark:SetShown(d.selected and true or false)
        row:SetAlpha(d.dim and 0.45 or 1)
        for j, c in ipairs(cols) do
            local v, fs = d.cells[j], row.cells[j]
            local ink = d.color and d.color[j] or C.text
            if c.kind == "item" then
                v = v or {}
                local _, quality, name = V.ItemInfo(v.itemID)
                row.lead[j]:SetItem(v.itemID)
                fs:SetText((v.keep and v.name) or name or v.name or "?")
                ink = V.QualityColor(quality)
            elseif c.kind == "state" then
                fs:SetText(v and v[1] or "")
                ink = v and v[2] or C.muted
                row.lead[j]:SetShown(v ~= nil and not c.off)
                Tint(row.lead[j], ink)
            elseif type(v) == "number" and c.kind == "money" then
                fs:SetText(V.Coins(v))
            elseif type(v) == "number" then
                fs:SetText(Group(v))
            else
                fs:SetText(v or "-")
                if (v or "-") == "-" or c.kind == "money" then ink = C.muted end
            end
            Ink(fs, ink)
        end
    end

    function L:Fit() return math.max(1, math.floor(((self:GetHeight() or 0) - HEAD - 2) / V.ROW)) end
    local bar
    function L:Redraw()
        Place()
        local n = self:Fit()
        self.offset = math.max(0, math.min(self.offset, #self.view - n))
        for i = 1, math.max(n, #self.rows) do
            local row, d = self.rows[i], self.view[self.offset + i]
            if i <= n and d then
                if not row then row = Make(i); self.rows[i] = row end
                Paint(row, d)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
        self.empty:Set(#self.view == 0 and self.emptyText or nil)
        bar:Paint(self.offset, n, #self.view)
    end
    bar = V.ScrollBar(L, -HEAD - 3, function(o) L.offset = o; L:Redraw() end)
    L.bar = bar
    function L:Scroll(d) self.offset = self.offset + d; self:Redraw() end
    L:SetScript("OnMouseWheel", function(_, d) L:Scroll(-3 * d) end)
    L:SetScript("OnSizeChanged", function() L:Redraw() end)
    function L:Set(rows, empty)
        self.data, self.emptyText = rows or {}, empty
        Sorted()
        self:Redraw()
    end
    return L
end

-- ------------------------------------------------------------ side list

-- Rows of text with small actions at the right, for the shopping lists.
-- T:Set(rows, empty): rows = { { text, count (grey, after the text), tip, head, open, selected, onClick, warn, actions = { { image, tip, fn, danger } } } }
function V.Tree(parent)
    local ROW, MAXA = 23, 3
    local T = CreateFrame("Frame", nil, parent)
    T.data, T.rows, T.offset = {}, {}, 0
    FillAll(T, C.inset)
    T:EnableMouseWheel(true)
    T.empty = V.Empty(T)
    local function Make(i)
        local row = CreateFrame("Button", nil, T)
        row:SetHeight(ROW)
        row:SetPoint("TOPLEFT", T, "TOPLEFT", 0, -(i - 1) * ROW)
        row:SetPoint("TOPRIGHT", T, "TOPRIGHT", 0, -(i - 1) * ROW)
        row.band = FillAll(row, { 1, 1, 1, 0.045 })
        FillAll(row, C.over, "HIGHLIGHT")
        row.sel = FillAll(row, C.select, "BACKGROUND", 1)
        row.mark = V.Fill(row, C.accent, "ARTWORK")
        row.mark:SetWidth(3)
        row.mark:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        local under = V.Fill(row, { 1, 1, 1, 0.04 }, "BORDER")
        under:SetHeight(1)
        under:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
        under:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
        row.fold = V.Glyph(row, "right", 9, C.dim)
        row.fold:SetPoint("LEFT", row, "LEFT", 9, 0)
        row.text = V.Text(row, 12, C.text)
        row.qty = V.Text(row, 12, C.accent)         -- "x20": never cut, the name is
        row.acts = {}
        for k = 1, MAXA do
            local b = V.IconButton(row, "close", 11, nil, nil)
            b:SetPoint("RIGHT", row, "RIGHT", -10 - (MAXA - k) * 19, 0)
            row.acts[k] = b
        end
        row:SetScript("OnClick", function(s) if s.data and s.data.onClick then s.data.onClick() end end)
        row:SetScript("OnEnter", function(s) ShowTip(s, s.data and s.data.tip) end)
        row:SetScript("OnLeave", HideTip)
        return row
    end
    local function Paint(row, d)
        row.data = d
        row.band:SetShown(d.head and true or false)
        row.sel:SetShown(d.selected and true or false)
        row.mark:SetShown(d.selected and true or false)
        row.fold:SetShown(d.head and true or false)
        row.fold:SetTexture(MEDIA .. (d.open and "down" or "right"))
        row.text:SetText(d.text .. (d.count and ("  |cff808490" .. d.count .. "|r") or ""))
        Ink(row.text, d.warn and C.bad or d.head and C.text or C.dim)
        local acts = d.actions or {}
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", row, "LEFT", d.head and 24 or d.flat and 10 or 26, 0)
        row.qty:SetText(d.qty and "x" .. d.qty or "")
        row.qty:ClearAllPoints()
        row.qty:SetPoint("RIGHT", row, "RIGHT", -14 - #acts * 19, 0)
        if d.qty then row.text:SetPoint("RIGHT", row.qty, "LEFT", -6, 0)
        else row.text:SetPoint("RIGHT", row, "RIGHT", -14 - #acts * 19, 0) end
        for k, b in ipairs(row.acts) do
            local a = acts[k - MAXA + #acts]       -- packed at the right
            b:SetShown(a ~= nil)
            if a then
                b.tip, b.fn, b.danger = a.tip, a.fn, a.danger
                b.color = a.on and C.bad or C.muted
                b.tex:SetTexture(MEDIA .. a.image)
                Tint(b.tex, b.color)
            end
        end
    end
    local bar
    function T:Redraw()
        local n = math.max(1, math.floor((self:GetHeight() or 0) / ROW))
        self.offset = math.max(0, math.min(self.offset, #self.data - n))
        for i = 1, math.max(n, #self.rows) do
            local row, d = self.rows[i], self.data[self.offset + i]
            if i <= n and d then
                if not row then row = Make(i); self.rows[i] = row end
                Paint(row, d)
                row:Show()
            elseif row then
                row:Hide()
            end
        end
        self.empty:Set(#self.data == 0 and self.emptyText or nil)
        bar:Paint(self.offset, n, #self.data)
    end
    bar = V.ScrollBar(T, -3, function(o) T.offset = o; T:Redraw() end)
    T:SetScript("OnMouseWheel", function(_, d) T.offset = T.offset - 3 * d; T:Redraw() end)
    T:SetScript("OnSizeChanged", function() T:Redraw() end)
    function T:Set(rows, empty)
        self.data, self.emptyText = rows or {}, empty
        self:Redraw()
    end
    return T
end

-- ------------------------------------------------------------ item sheet

-- "Back" in the title band of a panel, before its title.
function V.Back(panel, label, fn)
    local b = V.Button(panel.head, label, 74, 20, fn)
    b:SetPoint("LEFT", panel.head, "LEFT", 4, 0)
    b.label:SetPoint("LEFT", b, "LEFT", 16, 0)
    V.Glyph(b, "left", 10, C.dim):SetPoint("LEFT", b, "LEFT", 6, 0)
    panel.title:ClearAllPoints()
    panel.title:SetPoint("LEFT", b, "RIGHT", 10, 0)
    return b
end

-- The left column of an item sheet: icon and name, then rows "label ... value", with a line at its right.
function V.Form(parent, w)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    f:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    f:SetWidth(w)
    f.right = w - 10
    f.icon = V.Icon(f, 36)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
    f.name = V.Text(f, 14, C.text)
    f.name:SetPoint("LEFT", f.icon, "RIGHT", 9, 0)
    f.name:SetSize(w - 65, 36)
    f.name:SetWordWrap(true)
    local edge = V.Fill(f, C.line, "BORDER")
    edge:SetWidth(1)
    edge:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, 0)
    edge:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 0, 0)
    function f:Line(y) return V.Line(self, y, 10) end
    function f:Label(y, text)
        local l = V.Text(self, 12, C.dim)
        l:SetPoint("LEFT", self, "TOPLEFT", 10, y)
        l:SetText(text)
        return l
    end
    function f:Row(y, text, size)
        local l = self:Label(y - 6, text)
        local v = V.Text(self, size or 12, C.text)
        v:SetJustifyH("RIGHT")
        v:SetPoint("RIGHT", self, "TOPLEFT", self.right, y - 6)
        return v, l
    end
    return f
end

-- ------------------------------------------------------------ figures and progress

-- A figure with its label, in a small frame: t:Set(value, color).
function V.Tile(parent, label)
    local t = CreateFrame("Frame", nil, parent)
    FillAll(t, C.panel)
    V.Border(t, 0.09)
    t.label = V.Text(t, 11, C.muted)
    t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 10, -7)
    t.label:SetPoint("TOPRIGHT", t, "TOPRIGHT", -8, -7)
    t.label:SetText(label)
    t.value = V.Text(t, 14, C.text)
    t.value:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 10, 6)
    t.value:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -8, 6)
    function t:Set(text, color) self.value:SetText(text); Ink(self.value, color or C.text) end
    return t
end

function V.Progress(parent, h)
    local p = CreateFrame("Frame", nil, parent)
    p:SetHeight(h or 10)
    FillAll(p, C.inset)
    p.fill = V.Fill(p, C.accent, "ARTWORK")
    p.fill:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
    p.fill:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 1, 1)
    V.Border(p, 0.12)
    p:SetScript("OnSizeChanged", function(s) s:Set(s.frac, s.color) end)
    function p:Set(frac, color)
        frac = math.max(0, math.min(1, frac or 0))
        self.frac, self.color = frac, color
        self.fill:SetShown(frac > 0)
        self.fill:SetWidth(math.max(1, ((self:GetWidth() or 2) - 2) * frac))
        Tint(self.fill, color or C.accent)
    end
    return p
end
