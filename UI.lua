-- Free Auction - window: Scan (price scan of the auction house), Sales (totals per day),
-- Options (warning threshold, sound), Profiles. One LibFreeUI window, free-standing or in Free Hub.

local ADDON, ns = ...
local UI = LibStub("LibFreeUI-1.0")
local C = UI.C
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

local kit = UI:New({ name = "FreeAuctionWindow", title = "Free Auction", sub = "Auction house prices and sales",
                     addon = ADDON, icon = MEDIA .. "icon", circle = MEDIA .. "circle", shadow = MEDIA .. "shadow",
                     w = 760, h = 560 })
kit.o.tabs = { { "scan", "Scan" }, { "sales", "Sales" }, { "options", "Options" }, { "profiles", "Profiles" } }
ns.kit = kit

local frame
local salesText, scanInfo

local function ScanInfoText()
    local record = ns.RealmRecord()
    local open = ns.ahOpen and "ouvert" or "fermé"
    local head = "Hôtel des ventes : " .. open .. "   ·   Realm : " .. ns.RealmName()
    if not record then
        return head .. "\nAucun scan enregistré pour ce royaume."
    end
    local text = head
    if record.scanAt then
        text = text .. ("\nDernier scan complet : %d objets avec prix, %s."):format(record.count or 0, ns.FormatAge(time() - record.scanAt))
    else
        text = text .. "\nAucun scan complet pour ce royaume."
    end
    if record.partialAt then
        text = text .. ("\nDernier scan partiel : %s, les prix qu'il a lus sont gardés."):format(ns.FormatAge(time() - record.partialAt))
    end
    return text
end

local function SalesText()
    local state = ns.CharState()
    local lines = {}
    local days = ns.DayTotals(state.sales, function(t) return date("%Y-%m-%d", t) end)
    local total, count = ns.SalesTotal(state.sales)
    lines[#lines + 1] = ("Total : %s en %d ventes (ce personnage)."):format(ns.Money(total), count)
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Par jour"
    if #days == 0 then lines[#lines + 1] = "Aucune vente enregistrée." end
    for i = 1, math.min(#days, 30) do
        local d = days[i]
        lines[#lines + 1] = ("%s   %s   (%d vente%s)"):format(d.day, ns.Money(d.total), d.count, d.count > 1 and "s" or "")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Dernières ventes"
    local shown = 0
    for i = #state.sales, 1, -1 do
        if shown >= 15 then break end
        local s = state.sales[i]
        lines[#lines + 1] = ("%s   %s x%d   %s"):format(date("%d/%m %H:%M", s.time), s.name, s.quantity, ns.Money(s.total))
        shown = shown + 1
    end
    -- purchases: buyouts paid and bids won, same totals per day
    local purchases = state.purchases or {}
    local pTotal, pCount = ns.SalesTotal(purchases)
    local pDays = ns.DayTotals(purchases, function(t) return date("%Y-%m-%d", t) end)
    lines[#lines + 1] = ""
    lines[#lines + 1] = ("Achats et enchères gagnées : %s en %d (ce personnage)."):format(ns.Money(pTotal), pCount)
    lines[#lines + 1] = "Par jour"
    if #pDays == 0 then lines[#lines + 1] = "Aucun achat enregistré." end
    for i = 1, math.min(#pDays, 30) do
        local d = pDays[i]
        lines[#lines + 1] = ("%s   %s   (%d achat%s)"):format(d.day, ns.Money(d.total), d.count, d.count > 1 and "s" or "")
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = "Derniers achats"
    shown = 0
    for i = #purchases, 1, -1 do
        if shown >= 15 then break end
        local p = purchases[i]
        local label = p.commodity and "" or (p.kind == "won" and " (enchère gagnée)" or "")
        lines[#lines + 1] = ("%s   %s x%d   %s%s%s"):format(date("%d/%m %H:%M", p.time), p.name, p.quantity,
            ns.Money(p.total), label, p.partial and " (prix partiel)" or "")
        shown = shown + 1
    end
    return table.concat(lines, "\n")
end

local function Build()
    local pages, footer = kit:Build()
    frame = kit.frame
    local PAD = kit.PAD

    -- ======================================================= scan
    local p = pages.scan
    local c = kit:Column(p)
    c:Section("Price scan")
    c:Hint("Open the auction house, then press Scan. One scan reads every listing once, a page at a time; nothing scans on its own. Prices are the lowest seen per item, the last scan is kept for each realm.", true)
    c:ButtonRow("Scan", {
        { "Scan the auction house", function() ns.StartScan(); kit:Refresh() end, true, 240 },
        { "Stop", function() ns.StopScan(); kit:Refresh() end, false, 110 },
    })
    c:Status("Scan", function() return ns.scanStatus or (ns.scanning and "Scan en cours..." or nil) end)
    scanInfo = kit:Text(p, 12, C.dim)
    scanInfo:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -250)
    scanInfo:SetPoint("RIGHT", p, "RIGHT", -PAD, 0)
    scanInfo:SetJustifyH("LEFT")
    scanInfo:SetWordWrap(true)

    -- ======================================================= sales
    p = pages.sales
    local sales = kit:Text(p, 12, C.text)
    sales:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -14)
    sales:SetPoint("RIGHT", p, "RIGHT", -PAD, 0)
    sales:SetJustifyH("LEFT")
    sales:SetJustifyV("TOP")
    sales:SetWordWrap(true)
    salesText = sales

    -- ======================================================= options
    p = pages.options
    c = kit:Column(p)
    local function P() return ns.P() end
    c:Section("Low-price warning")
    c:Hint("When you post an item below this share of the lowest price of the last scan, a warning is printed. It never blocks the posting.", true)
    c:Slider("Threshold (% of the lowest price)", function() return P().threshold end,
        function(v) P().threshold = math.floor(v); kit:Refresh() end,
        { lo = 50, hi = 100, step = 1, min = 1, max = 100 })
    c:Switch("Warning active", function() return P().guard end, function(v) P().guard = v; kit:Refresh() end)
    c:Switch("Sound with the warning", function() return P().sound end, function(v) P().sound = v; kit:Refresh() end)
    c:Section("Tooltips")
    c:Hint("The lowest price of the last scan appears at the end of an item tooltip, with the age of the scan. Nothing is sent to the auction house for it.", true)

    -- ======================================================= profiles
    kit:ProfilesPage(pages.profiles, { mgr = function() return ns.profiles end, title = "Free Auction" })

    kit:OnRefresh(function()
        if scanInfo then scanInfo:SetText(ScanInfoText()) end
        if salesText then salesText:SetText(SalesText()) end
    end)
    kit:Refresh()
    frame:HookScript("OnShow", function() kit:Refresh() end)
end

local function DoBuild() if not kit.frame then Build() end end

-- Pages refresh when the game reports a change (scan progress, sale, auction house open or closed)
ns.OnChanged = function() if kit.frame and kit.frame:IsShown() then kit:Refresh() end end
ns.OnProfileChanged = function() kit:Refresh() end

-- Free Hub shows one button for all the Free addons: it tells us when to show ours
local inHub = kit:RegisterHub("FreeAuction", DoBuild, function(show)
    if ns.ApplyMinimapVisibility then ns.ApplyMinimapVisibility(show) end
end)

function ns.Toggle()
    kit:Toggle("FreeAuction", DoBuild)
end

function ns.Open(tab)
    DoBuild()
    if not (kit.frame and kit.frame:IsShown()) then ns.Toggle() end
    if tab and kit.Select then kit:Select(tab) end
end
