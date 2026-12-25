-- Free Auction - the tab in the auction house window, and the frame around the pages: tabs at the top,
-- the page, and the message strip at the bottom. The pages are built inside this frame, at the size of the
-- game's window (800 x 538): nothing is scaled and no protected frame is touched.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local ah            -- AuctionHouseFrame
local tab           -- our tab button
local panel         -- our frame, over the content area of the auction house window
local content       -- the area of the pages
local strip         -- the message strip
local tabs = {}     -- key -> button
local libTabID      -- set when the tab is registered through LibAHTab
local current = "buy"

-- ------------------------------------------------------------ pages

function ns.GetPages()
    local out = {}
    for _, t in ipairs(ns.PAGES) do out[t[1]] = ns.PageFrame(t[1], content) end
    return out
end

-- The page on screen, or nil while the tab is closed.
function ns.AHShownPage() return panel and panel:IsShown() and current or nil end

function ns.AHPaintStrip()
    if not strip then return end
    local text, kind = ns.Message(current)
    strip.text:SetText(text)
    V.Ink(strip.text, kind == "bad" and C.bad or C.dim)
    V.Tint(strip.dot, kind == "bad" and C.bad or kind == "good" and C.good or C.muted)
    local age, n = ns.ScanAge()
    strip.scan:SetText(ns.scanning and "Scanning..." or age and ("Last scan %s, %s prices"):format(age, V.Group(n)) or "No scan yet")
end

local function ShowPage(key)
    if not tabs[key] then key = "buy" end
    current = key
    for _, t in ipairs(ns.PAGES) do
        local k = t[1]
        local frame = ns.PageFrame(k, k == key and content or nil)
        if frame then frame:SetShown(k == key) end
        tabs[k].on = k == key
        tabs[k].under:SetShown(k == key)
        V.Ink(tabs[k].label, k == key and C.text or C.dim)
    end
    ns.PageOpened(key)
    ns.RefreshPage()
end

-- ------------------------------------------------------------ frame

local function Build()
    if panel or not ah then return end
    panel = CreateFrame("Frame", "FreeAuctionAHPanel", ah)
    -- from the title bar to the money frame of the game's window; the portrait stays free at the top left
    panel:SetPoint("TOPLEFT", ah, "TOPLEFT", 5, -23)
    panel:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -6, 29)
    panel:SetFrameLevel(ah:GetFrameLevel() + 5)
    panel:SetClipsChildren(true)
    panel:EnableMouse(true)          -- no click reaches the game's page underneath
    panel:Hide()

    local bar = CreateFrame("Frame", nil, panel)
    bar:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    bar:SetHeight(34)
    V.Fill(bar, C.head):SetAllPoints(bar)
    local x = 64
    for _, t in ipairs(ns.PAGES) do
        local b = CreateFrame("Button", nil, bar)
        b.label = V.Text(b, 14, C.dim)
        b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
        b.label:SetJustifyH("CENTER")
        b.label:SetText(t[2])
        local w = math.floor((b.label:GetStringWidth() or 50) + 0.5) + 24
        b:SetSize(w, 34)
        b:SetPoint("LEFT", bar, "LEFT", x, 0)
        b.under = V.Fill(b, C.accent, "ARTWORK")
        b.under:SetHeight(2)
        b.under:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 8, 0)
        b.under:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -8, 0)
        b:SetScript("OnEnter", function(s) if not s.on then V.Ink(s.label, C.text) end end)
        b:SetScript("OnLeave", function(s) if not s.on then V.Ink(s.label, C.dim) end end)
        b:SetScript("OnClick", function() ShowPage(t[1]) end)
        tabs[t[1]] = b
        x = x + w + 4
    end

    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
    body:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
    V.Fill(body, { C.bg[1], C.bg[2], C.bg[3], 1 }):SetAllPoints(body)
    V.Line(body, 0)

    strip = CreateFrame("Frame", nil, body)
    strip:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
    strip:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    strip:SetHeight(22)
    V.Fill(strip, C.head):SetAllPoints(strip)
    V.Line(strip, 0)
    strip.dot = V.Glyph(strip, "circle", 7, C.muted)
    strip.dot:SetPoint("LEFT", strip, "LEFT", 12, 0)
    strip.scan = V.Text(strip, 11, C.muted)
    strip.scan:SetJustifyH("RIGHT")
    strip.scan:SetPoint("RIGHT", strip, "RIGHT", -12, 0)
    strip.text = V.Text(strip, 12, C.dim)
    strip.text:SetPoint("LEFT", strip.dot, "RIGHT", 7, 0)
    strip.text:SetPoint("RIGHT", strip.scan, "LEFT", -12, 0)

    content = CreateFrame("Frame", nil, body)
    content:SetPoint("TOPLEFT", body, "TOPLEFT", 8, -9)
    content:SetPoint("BOTTOMRIGHT", strip, "TOPRIGHT", -8, 8)

    panel:SetScript("OnShow", function() ShowPage(current) end)
    panel:SetScript("OnHide", function()
        ns.DropPurchase()        -- a price nobody sees any more is not left waiting
        if tab and PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tab) end
    end)

    -- LibAHTab (MIT, plusmouse) is the shared way to add a tab: it hides the panels of every other tab
    -- (the game's and other addons') when this one is selected, and the reverse. Auctionator and
    -- WaylaidCost use it too. Without it, the tab is built by hand and only the game's tabs are handled.
    local lib = LibStub and LibStub:GetLibrary("LibAHTab-1-0", true)
    if lib then
        lib:CreateTab("FreeAuction", panel, "FreeAuction", "FreeAuction")
        tab = lib:GetButton("FreeAuction")
        libTabID = "FreeAuction"
        return
    end

    -- Our tab, after the last game tab (the game's own tabs are at the bottom of the window).
    local last = ah.Tabs and ah.Tabs[#ah.Tabs]
    tab = CreateFrame("Button", "FreeAuctionAHTab", ah, "AuctionHouseFrameDisplayModeTabTemplate")
    if last then
        tab:SetPoint("LEFT", last, "RIGHT", 4, 0)
    else
        tab:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -40, 4)
    end
    tab:SetText("FreeAuction")
    PanelTemplates_TabResize(tab, 20, nil, 100)
    PanelTemplates_DeselectTab(tab)
    tab:SetScript("OnClick", function() ns.AHSelect(current) end)

    -- Any game tab hides our panel (the game calls SetDisplayMode when it switches).
    hooksecurefunc(ah, "SetDisplayMode", function()
        if panel and panel:IsShown() then panel:Hide() end
        if tab then PanelTemplates_DeselectTab(tab) end
    end)
end

-- Selects the Free Auction tab and shows the page `key` (default: the last one shown).
function ns.AHSelect(key)
    ah = AuctionHouseFrame
    if not ah or not ah.SetDisplayMode then return false end
    Build()
    if not panel then return false end
    if key then current = key end
    if panel:IsShown() then ShowPage(current); return true end
    if libTabID then
        -- LibAHTab hides the other tabs' panels, selects ours and shows the panel (its OnShow shows the page)
        LibStub:GetLibrary("LibAHTab-1-0", true):SetSelected(libTabID)
        return true
    end
    ah:SetDisplayMode({})            -- clears the game's display; the hook above hides the panel
    ah.displayMode = nil
    for _, n in ipairs(ah.Tabs or {}) do PanelTemplates_DeselectTab(n) end
    PanelTemplates_SelectTab(tab)
    if ah.SetTitle then ah:SetTitle("FreeAuction") end
    panel:Show()
    return true
end

-- Checks, in game, that nothing shown in the auction house tab leaves the panel. Prints the offenders.
-- Returns the number of offenders.
function ns.AHLayoutCheck(say)
    say = say or print
    if not panel then say("tab not built: open the auction house, then the FreeAuction tab.") return 0 end
    if not panel:IsShown() then say("tab not shown: select FreeAuction in the auction house.") return 0 end
    local L, R, B, T = panel:GetLeft(), panel:GetRight(), panel:GetBottom(), panel:GetTop()
    if not (L and R and B and T) then say("panel size unknown.") return 0 end
    local bad = {}
    local function outside(obj, label)
        local l, r, b, t = obj:GetLeft(), obj:GetRight(), obj:GetBottom(), obj:GetTop()
        if l and r and b and t and (l < L - 1 or r > R + 1 or b < B - 1 or t > T + 1) then
            bad[#bad + 1] = label
        end
    end
    local function walk(f)
        for _, child in ipairs({ f:GetChildren() }) do
            if child:IsShown() then
                outside(child, child:GetName() or child:GetObjectType())
                walk(child)
            end
        end
        for _, reg in ipairs({ f:GetRegions() }) do
            if reg:IsShown() and reg.GetText then
                local text = reg:GetText()
                if text and text ~= "" then outside(reg, '"' .. text:sub(1, 30) .. '"') end
            end
        end
    end
    walk(panel)
    say(("layout check: %d element(s) outside the panel (%d x %d)"):format(#bad, R - L + 0.5, T - B + 0.5))
    for i = 1, math.min(#bad, 15) do say("  outside: " .. bad[i]) end
    return #bad
end

-- True while the auction house window is open (set by Scan.lua on AUCTION_HOUSE_SHOW).
function ns.AHIsOpen()
    return ns.ahOpen and AuctionHouseFrame and AuctionHouseFrame:IsShown() and true or false
end

local f = CreateFrame("Frame")
f:RegisterEvent("AUCTION_HOUSE_SHOW")
f:RegisterEvent("AUCTION_HOUSE_CLOSED")
f:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_SHOW" then
        ah = AuctionHouseFrame
        Build()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        if panel and panel:IsShown() then panel:Hide() end
    end
end)
