-- Free Auction - the Sales page: what was sold or bought, by character and period, with a chart per day.
-- The same page is shown in the auction house and in Free Hub: ns.BuildSales builds one, and the choices
-- (character, sold or bought, period) are shared.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local char = "all"               -- "all", or a key of the saved characters
local kind = "sold"              -- "sold" or "bought"
local days = 14                  -- 7, 14 or 30

local function Characters()
    local out = {}
    for key, c in pairs(ns.Store().chars or {}) do
        if key == char or #(c.sales or {}) > 0 or #(c.purchases or {}) > 0 then out[#out + 1] = { key, ns.CharLabel(key) } end
    end
    table.sort(out, function(a, b) return a[2] < b[2] end)
    table.insert(out, 1, { "all", "All characters" })
    return out
end

-- The sales or purchases of the characters chosen, most recent first, and those of the period.
local function Records(since)
    local all, recent = {}, {}
    for key, c in pairs(ns.Store().chars or {}) do
        if char == "all" or char == key then
            for _, s in ipairs((kind == "sold" and c.sales or kind == "bought" and c.purchases) or {}) do
                all[#all + 1] = s
                if (s.time or 0) >= since then recent[#recent + 1] = s end
            end
        end
    end
    table.sort(recent, function(a, b) return (a.time or 0) > (b.time or 0) end)
    return all, recent
end

-- A round step for four lines at most: 1, 2 or 5 times a power of ten.
local function Step(max)
    local p = 1
    while true do
        for _, m in ipairs({ 1, 2, 5 }) do if max / (m * p) <= 4 then return m * p end end
        p = p * 10
    end
end

local function Chart(parent)
    local ch = CreateFrame("Frame", nil, parent)
    local plot = CreateFrame("Frame", nil, ch)
    plot:SetPoint("TOPLEFT", ch, "TOPLEFT", 48, -12)
    plot:SetPoint("BOTTOMRIGHT", ch, "BOTTOMRIGHT", -12, 20)
    ch.bars, ch.lines, ch.labels, ch.dates = {}, {}, {}, {}
    for i = 0, 4 do
        ch.lines[i] = V.Line(plot, 0)
        ch.labels[i] = V.Text(ch, 10, C.muted)
        ch.labels[i]:SetJustifyH("RIGHT")
    end
    function ch:Set(values)       -- { { time, total, count } }, oldest first
        local W, H, max = plot:GetWidth() or 0, plot:GetHeight() or 0, 0
        for _, v in ipairs(values) do max = math.max(max, v[2]) end
        local step = Step(math.max(max, 1))
        local top = max > 0 and math.ceil(max / step) * step or 1
        for i = 0, 4 do
            local on = max > 0 and i * step <= top or i == 0
            local y = i * step / top * H
            self.lines[i]:SetShown(on)
            self.labels[i]:SetShown(on and max > 0)
            if on then
                self.lines[i]:ClearAllPoints()
                self.lines[i]:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
                self.lines[i]:SetPoint("BOTTOMRIGHT", plot, "BOTTOMRIGHT", 0, y)
                self.labels[i]:ClearAllPoints()
                self.labels[i]:SetPoint("RIGHT", plot, "BOTTOMLEFT", -6, y)
                self.labels[i]:SetText(i == 0 and "0" or V.CoinsShort(i * step))
            end
        end
        local colW = W / #values
        local every = math.ceil(46 / math.max(1, colW))
        for i = 1, math.max(#values, #self.bars) do
            local v, b = values[i], self.bars[i]
            if v and not b then
                b = CreateFrame("Button", nil, plot)
                V.Fill(b, C.over, "HIGHLIGHT"):SetAllPoints(b)
                b.fill = V.Fill(b, C.accent, "ARTWORK")
                b.fill:SetPoint("BOTTOM", b, "BOTTOM", 0, 0)
                b:SetScript("OnEnter", function(s)
                    GameTooltip:SetOwner(s, "ANCHOR_TOP")
                    GameTooltip:AddLine(s.day, 1, 1, 1)
                    GameTooltip:AddLine(s.sum, 1, 1, 1)
                    GameTooltip:Show()
                end)
                b:SetScript("OnLeave", function() GameTooltip:Hide() end)
                b.date = V.Text(ch, 10, C.muted)
                b.date:SetJustifyH("CENTER")
                b.date:SetPoint("TOP", b, "BOTTOM", 0, -5)
                self.bars[i] = b
            end
            if b then
                b:SetShown(v ~= nil)
                b.date:SetShown(v ~= nil and (#values - i) % every == 0)
            end
            if v then
                b:SetSize(colW, H)
                b:ClearAllPoints()
                b:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", (i - 1) * colW, 0)
                b.fill:SetShown(v[2] > 0)
                b.fill:SetSize(math.max(3, math.min(26, colW * 0.62)), math.max(2, v[2] / top * H))
                b.date:SetText(ns.ShortDate(v[1]))
                b.day = ns.ShortDate(v[1])
                b.sum = V.Coins(v[2]) .. (v[3] > 0 and ("  (%d %s)"):format(v[3], kind == "sold" and (v[3] == 1 and "sale" or "sales") or (v[3] == 1 and "purchase" or "purchases")) or "")
            end
        end
    end
    return ch
end

-- Builds the page in `area`; refresh() draws the window again after a choice. Returns the render function.
function ns.BuildSales(area, refresh)
    local ui = {}
    ui.char = V.Dropdown(area, 180, Characters, function() return char end, function(k) char = k; refresh() end)
    ui.char:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
    ui.kind = V.Segmented(area, { { "sold", "Sold" }, { "bought", "Bought" } }, 150, 24, function(k) kind = k; refresh() end)
    ui.kind:SetPoint("LEFT", ui.char, "RIGHT", 8, 0)
    ui.days = V.Segmented(area, { { 7, "7 days" }, { 14, "14 days" }, { 30, "30 days" } }, 200, 24, function(k) days = k; refresh() end)
    ui.days:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, 0)

    ui.tiles = {}
    for i = 1, 3 do
        local t = V.Tile(area, "")
        t:SetSize(180, 44)
        t:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -32 - (i - 1) * 50)
        ui.tiles[i] = t
    end
    local card = V.Panel(area)
    card:SetPoint("TOPLEFT", area, "TOPLEFT", 188, -32)
    card:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, -32)
    card:SetHeight(144)
    ui.chart = Chart(card.body)
    ui.chart:SetAllPoints(card.body)
    ui.none = V.Text(card.body, 12, C.muted)
    ui.none:SetPoint("CENTER", card.body, "CENTER", 18, 4)

    local panel = V.Panel(area)
    panel:SetPoint("TOPLEFT", area, "TOPLEFT", 0, -184)
    panel:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)
    ui.list = V.List(panel.body, {
        { label = "Date", w = 92 },
        { label = "Item", flex = true, kind = "item" },
        { label = "Qty", w = 44, right = true },
        { label = "Unit price", w = 112, right = true, kind = "money" },
        { label = "Total", w = 112, right = true, kind = "money" },
    })
    ui.list:SetAllPoints(panel.body)

    area:SetScript("OnSizeChanged", function(s) if s:IsVisible() then refresh() end end)

    return function()
        -- the days are counted from noon, so that a change of hour never skips one
        local now = time()
        local noon = now - (tonumber(date("%H", now)) - 12) * 3600
        local values, index = {}, {}
        for i = days - 1, 0, -1 do
            local t = noon - i * 86400
            values[#values + 1] = { t, 0, 0 }
            index[date("%Y-%m-%d", t)] = values[#values]
        end
        local first = values[1][1] - 12 * 3600 - tonumber(date("%M", now)) * 60 - tonumber(date("%S", now))
        local all, recent = Records(first)
        local total, rows = 0, {}
        for key, c in pairs(ns.Store().chars or {}) do ns.HealNames(c) end
        for _, s in ipairs(recent) do
            local v = index[date("%Y-%m-%d", s.time)]
            if v then v[2], v[3] = v[2] + (s.total or 0), v[3] + 1 end
            total = total + (s.total or 0)
            local qty = s.quantity or 1
            rows[#rows + 1] = {
                cells = { ns.ShortDate(s.time, true), { itemID = s.itemID, name = ns.KnownName(s.name) and s.name or "Unknown item" }, qty,
                          math.floor(s.unitPrice or (s.total or 0) / math.max(1, qty)), s.total or 0 },
                sort = { [1] = s.time }, color = { C.dim }, itemID = s.itemID,
                tip = (s.kind == "won" and { "Won with a bid" }) or (s.partial and { "Part of the price could not be read" }) or nil }
        end
        ui.char:Paint()
        ui.kind:Set(kind)
        ui.days:Set(days)
        local sold = kind == "sold"
        ui.tiles[1].label:SetText(("%s, last %d days"):format(sold and "Sold" or "Spent", days))
        ui.tiles[1]:Set(V.Coins(total, 13))
        ui.tiles[2].label:SetText(sold and "Sales" or "Purchases")
        ui.tiles[2]:Set(#recent)
        ui.tiles[3].label:SetText(sold and "Sold since the start" or "Spent since the start")
        ui.tiles[3]:Set(V.Coins((ns.SalesTotal(all)), 13))
        ui.chart:Set(values)
        ui.none:SetText(#recent == 0 and (sold and "No sale in this period" or "No purchase in this period") or "")
        ui.list:Set(rows, sold and { "No sale in this period", "Sales are recorded as they happen, and from your mail when you open the mailbox.", "bars" }
            or { "No purchase in this period", "Purchases are recorded as you make them, and from your mail when you open the mailbox.", "bars" })
    end
end

local render
ns.AddPage("sales", { build = function(p) render = ns.BuildSales(p, ns.RefreshPage) end, render = function() render() end,
    idle = function() return "Recorded on this computer for each of your characters." end })
