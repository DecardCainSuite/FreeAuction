-- Free Auction - a tab in the auction house window, next to the game's own tabs (as WaylaidCost does).
-- While the tab is selected, the pages of the Free Auction window (Buy, Sell, My auctions, Mailbox,
-- Sales, Scan, Options, Profiles) are moved into the auction house window. They go back to the
-- standalone window when the auction house closes or another game tab is selected.
-- Only frames are moved and shown or hidden: no protected frame is touched.

local ADDON, ns = ...

local TABS = {
    { "buy", "Buy" }, { "sell", "Sell" }, { "mine", "My auctions" }, { "mail", "Mailbox" },
    { "sales", "Sales" }, { "scan", "Scan" }, { "options", "Options" }, { "profiles", "Profiles" },
}

local ah            -- AuctionHouseFrame
local tab           -- our tab button
local panel         -- frame covering the content area of the auction house window
local content       -- where the pages live while the tab is selected
local subButtons = {}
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

local function Build()
    if panel or not ah then return end
    panel = CreateFrame("Frame", "FreeAuctionAHPanel", ah)
    panel:SetPoint("TOPLEFT", ah, "TOPLEFT", 8, -64)
    panel:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -8, 44)
    panel:SetFrameLevel(ah:GetFrameLevel() + 5)
    panel:Hide()
    panel:SetScript("OnHide", function()
        GivePages()
        if tab and PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tab) end
    end)

    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.07, 0.074, 0.085, 0.97)

    local bar = CreateFrame("Frame", nil, panel)
    bar:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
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

    content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
    content:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)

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
    ah:SetDisplayMode({})            -- clears the game's display; the hook above hides the panel
    ah.displayMode = nil
    for _, n in ipairs(ah.Tabs or {}) do PanelTemplates_DeselectTab(n) end
    PanelTemplates_SelectTab(tab)
    if ah.SetTitle then ah:SetTitle("Free Auction") end
    TakePages()
    panel:Show()
    ShowPage(key or current)
    return true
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
