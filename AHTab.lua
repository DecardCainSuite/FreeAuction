-- Free Auction - a tab in the auction house window, next to the game's own tabs (as WaylaidCost does).
-- While the tab is selected, the pages of the Free Auction window (Buy, Sell, My auctions, Mailbox,
-- Sales, Scan, Options, Profiles) are moved into the auction house window. They go back to the
-- standalone window when the auction house closes or another game tab is selected.
-- Only frames are moved and shown or hidden: no protected frame is touched.

local ADDON, ns = ...

-- Options and Profiles are in FreeHub, not here.
local TABS = {
    { "buy", "Buy" }, { "sell", "Sell" }, { "mine", "My auctions" }, { "mail", "Mailbox" },
    { "sales", "Sales" }, { "scan", "Scan" },
}

-- The pages were drawn for a 980 x 640 window. The stage holds them at that size (plus the tab bar)
-- and scales it down to fit the auction house panel, so nothing leaves the panel.
local STAGE_W, PAGE_W, PAGE_H, BAR_H = 980, 980, 640, 34
local stage

local ah            -- AuctionHouseFrame
local tab           -- our tab button
local panel         -- frame covering the content area of the auction house window
local content       -- where the pages live while the tab is selected
local subButtons = {}
local libTabID      -- set when the tab is registered through LibAHTab
local current = "buy"
local saved = {}    -- page key -> { parent, points = { {point, relTo, relPoint, x, y}, ... } }

local function Pages()
    return ns.GetPages and ns.GetPages() or {}
end

-- Moves each page into the auction house panel, keeping its original parent and anchors to put it back.
local function TakePages()
    for key, page in pairs(Pages()) do
        if not saved[key] then
            local points = {}
            for i = 1, page:GetNumPoints() do
                points[i] = { page:GetPoint(i) }
            end
            saved[key] = { parent = page:GetParent(), points = points }
        end
        page:SetParent(content)
        page:ClearAllPoints()
        page:SetAllPoints(content)
    end
end

-- Puts every page back where it was in the standalone window.
local function GivePages()
    for key, page in pairs(Pages()) do
        local s = saved[key]
        if s then
            page:Hide()
            page:SetParent(s.parent)
            page:ClearAllPoints()
            for _, p in ipairs(s.points) do
                page:SetPoint(p[1], p[2], p[3], p[4], p[5])
            end
        end
    end
end

local function ShowPage(key)
    current = key
    if ns.kit then ns.kit.activeTab = key end   -- so the window's own refresh shows this page only
    for k, page in pairs(Pages()) do
        if k == key then page:Show() else page:Hide() end
    end
    for k, b in pairs(subButtons) do
        b:SetAlpha(k == key and 1 or 0.6)
    end
    if ns.OnChanged then ns.OnChanged() end
end

-- The pages are drawn for DESIGN_W x DESIGN_H. The game's panel can be narrower (about 940 px on a
-- 1920 screen), which cut the right-hand controls. The stage is scaled down only as far as needed so the
-- whole page fits; it is never enlarged.
local DESIGN_W = 980
local function Fit()
    if not (panel and stage) then return end
    local pw, ph = panel:GetWidth() or 0, panel:GetHeight() or 0
    if pw <= 0 or ph <= 0 then return end
    local k = math.min(1, pw / DESIGN_W)     -- width only: the height is handled by anchoring
    stage:SetScale(1)
    stage:ClearAllPoints()
    stage:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    stage:SetSize(pw / k, ph / k)
    stage:SetScale(k)
end

-- for the tests: the frame that holds the pages (its scale is the fit to the panel width)
function ns.AHStageFrame() return stage end

local function Build()
    if panel or not ah then return end
    panel = CreateFrame("Frame", "FreeAuctionAHPanel", ah)
    panel:SetPoint("TOPLEFT", ah, "TOPLEFT", 8, -64)
    panel:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -8, 44)
    panel:SetFrameLevel(ah:GetFrameLevel() + 5)
    panel:SetClipsChildren(true)
    panel:SetScript("OnSizeChanged", Fit)
    panel:Hide()
    stage = CreateFrame("Frame", nil, panel)
    stage:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    panel:SetScript("OnHide", function()
        GivePages()
        if tab and PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tab) end
    end)

    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.07, 0.074, 0.085, 0.97)

    local bar = CreateFrame("Frame", nil, stage)
    bar:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", stage, "TOPRIGHT", 0, 0)
    bar:SetHeight(28)
    local x = 0
    for _, t in ipairs(TABS) do
        local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        b:SetSize(112, 24)
        b:SetPoint("LEFT", bar, "LEFT", x, 0)
        b:SetText(t[2])
        b:SetScript("OnClick", function() ShowPage(t[1]) end)
        subButtons[t[1]] = b
        x = x + 116
    end

    content = CreateFrame("Frame", nil, stage)
    -- anchored to the panel's edges: the pages take the panel's full width and height below the bar
    content:SetPoint("TOPLEFT", stage, "TOPLEFT", 0, -BAR_H)
    content:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, 0)

    -- The pages are shown when the panel is shown, and put back when it is hidden.
    panel:HookScript("OnShow", function()
        TakePages()
        Fit()
        ShowPage(current)
    end)

    -- LibAHTab (MIT, plusmouse) is the shared way to add a tab: it hides the panels of every other tab
    -- (the game's and other addons') when this one is selected, and the reverse. Auctionator and
    -- WaylaidCost use it too. Without it, the tab is built by hand and only the game's tabs are handled.
    local lib = LibStub and LibStub:GetLibrary("LibAHTab-1-0", true)
    if lib then
        lib:CreateTab("FreeAuction", panel, "Free Auction", "Free Auction")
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
    tab:SetText("Free Auction")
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
    if ns.kit and ns.kit.frame and ns.kit.frame:IsShown() then ns.kit.frame:Hide() end
    if libTabID then
        -- LibAHTab hides the other tabs' panels, selects ours and shows the panel (its OnShow moves the pages)
        local lib = LibStub:GetLibrary("LibAHTab-1-0", true)
        lib:SetSelected(libTabID)
        ShowPage(key or current)
        return true
    end
    ah:SetDisplayMode({})            -- clears the game's display; the hook above hides the panel
    ah.displayMode = nil
    for _, n in ipairs(ah.Tabs or {}) do PanelTemplates_DeselectTab(n) end
    PanelTemplates_SelectTab(tab)
    if ah.SetTitle then ah:SetTitle("Free Auction") end
    TakePages()
    Fit()
    panel:Show()
    ShowPage(key or current)
    return true
end

-- Checks, in game, that nothing shown in the auction house tab leaves the panel. Prints the offenders.
-- Returns the number of offenders.
function ns.AHLayoutCheck(say)
    say = say or print
    if not panel then say("tab not built: open the auction house, then the Free Auction tab.") return 0 end
    if not panel:IsShown() then say("tab not shown: select Free Auction in the auction house.") return 0 end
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
                if text and text ~= "" then outside(reg, "« " .. text:sub(1, 30) .. " »") end
            end
        end
    end
    for _, page in pairs(Pages()) do
        if page:IsShown() then walk(page) end
    end
    say(("layout check: %d element(s) outside the panel"):format(#bad))
    for i = 1, math.min(#bad, 15) do say("  hors : " .. bad[i]) end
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
