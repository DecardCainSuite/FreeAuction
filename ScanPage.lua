-- Free Auction - the Scan page: the scan button, its progress, and what the bags are worth at the scanned prices.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local ui = {}

local function RenderScan()
    local r, p = ns.RealmRecord(), ns.scanProgress
    ui.go.label:SetText(ns.scanning and "Stop" or "Scan now")
    ui.go:SetEnabled(ns.scanning or (ns.ahOpen and ns.Ready()) or false)
    ui.go.why = ns.ahOpen and "The auction house is busy for a moment." or "Open the auction house first."
    if ns.scanning then
        local pct = p and p.pct
        ui.bar:Set((pct or 8) / 100)
        ui.state:SetText("Scanning...")
        ui.detail:SetText(p and ("%s items read, page %d%s"):format(V.Group(p.items), p.pages, pct and ("  -  about %d %%"):format(pct) or "") or "Waiting for the first page...")
    elseif r and r.scanAt then
        local late = r.partialAt and r.partialAt > r.scanAt
        ui.bar:Set(1, late and C.accent or C.good)
        ui.state:SetText(late and "Last scan stopped early" or "Prices are ready")
        ui.detail:SetText("Complete scan " .. ns.FormatAge(time() - r.scanAt) .. (late and (", partial scan " .. ns.FormatAge(time() - r.partialAt)) or ""))
    elseif r and r.partialAt then
        ui.bar:Set(0.5)
        ui.state:SetText("Partial scan only")
        ui.detail:SetText("Stopped " .. ns.FormatAge(time() - r.partialAt) .. ". The prices it read are kept.")
    else
        ui.bar:Set(0)
        ui.state:SetText("No scan yet")
        ui.detail:SetText("The first scan gives a price to your items.")
    end
    ui.tiles[1]:Set(r and r.scanAt and ns.FormatAge(time() - r.scanAt) or "Never", not (r and r.scanAt) and C.muted or nil)
    ui.tiles[2]:Set(V.Group(r and r.count or 0))
end

local function Render()
    RenderScan()
    local rows, byID, total, without = {}, {}, 0, 0
    for _, b in ipairs(ns.API.BagItems()) do
        if b.itemID and not b.bound and not b.refused then
            local e = byID[b.itemID]
            if e then e.qty = e.qty + b.count else byID[b.itemID] = { name = b.name, qty = b.count } end
        end
    end
    for id, e in pairs(byID) do
        local low, _, _, partial = ns.LookupPrice(ns.RealmRecord(), id, time())
        if low then total = total + low * e.qty else without = without + 1 end
        rows[#rows + 1] = { cells = { { name = e.name, itemID = id }, e.qty, low or "Not seen", low and low * e.qty or "-" },
            sort = { [3] = low or -1, [4] = low and low * e.qty or -1 }, worth = low and low * e.qty or -1, itemID = id,
            tip = partial and { "Not from a complete scan: another variant may be cheaper" } or nil }
    end
    table.sort(rows, function(a, b)
        if a.worth ~= b.worth then return a.worth > b.worth end
        return a.cells[1].name < b.cells[1].name
    end)
    ui.list:Set(rows, { "Nothing to value", "No item of your bags can go to the auction house." })
    ui.worth.info:SetText(#rows > 0 and ("Total " .. V.Coins(total, 11) .. (without > 0 and ("   (%d without a price)"):format(without) or "")) or "")
end

local function Build(p)
    local card = V.Panel(p, "Auction house scan")
    card:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    card:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
    card:SetHeight(132)
    local b = card.body
    local text = V.Text(b, 12, C.dim)
    text:SetPoint("TOPLEFT", b, "TOPLEFT", 10, -10)
    text:SetPoint("TOPRIGHT", b, "TOPRIGHT", -320, -10)
    text:SetWordWrap(true)
    text:SetText("Reads the lowest price of every item, for tooltips and planned prices. Every search then keeps the prices it sees up to date. Nothing is scanned without your click.")
    ui.go = V.Button(b, "Scan now", 104, 28, function()
        if ns.scanning then ns.StopScan() else ns.StartScan() end
        ns.RefreshPage()
    end, true)
    ui.go:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 10, 10)
    ui.state = V.Text(b, 13, C.text)
    ui.state:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 126, 24)
    ui.bar = V.Progress(b, 9)
    ui.bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 126, 10)
    ui.bar:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -10, 10)
    ui.detail = V.Text(b, 11, C.muted)
    ui.detail:SetJustifyH("RIGHT")
    ui.detail:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -10, 25)
    ui.tiles = {}
    for i, l in ipairs({ "Last complete scan", "Items with a price" }) do
        local t = V.Tile(b, l)
        t:SetSize(144, 44)
        t:SetPoint("TOPRIGHT", b, "TOPRIGHT", -10 - (2 - i) * 150, -8)
        ui.tiles[i] = t
    end

    local worth = V.Panel(p, "Your bags at the known prices")
    worth:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -8)
    worth:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    ui.worth = worth
    ui.list = V.List(worth.body, {
        { label = "Item", flex = true, kind = "item" },
        { label = "Qty", w = 50, right = true },
        { label = "Lowest price", w = 120, right = true, kind = "money" },
        { label = "Total", w = 120, right = true, kind = "money" },
    })
    ui.list:SetAllPoints(worth.body)
end

ns.AddPage("scan", { build = Build, render = Render, idle = function()
    if ns.scanning then return "Scanning: keep the auction house open." end
    return ns.scanStatus or "A scan takes a few minutes. You can use the other pages once it is done."
end })
