-- Free Auction - one icon per addon under the auction house window. Addons add their tabs side by side with the
-- shared library LibAHTab, and with a few of them the row leaves the window. This bar takes the place of that
-- row: the game's own tabs stay, then one icon per addon, and the tabs of an addon open when it is selected.
--
-- The tabs of the other addons are neither moved nor hidden: they become transparent and let the mouse through,
-- and a click on the bar calls their own Click(). Their code works as before (Auctionator clicks its own
-- tabs, TradeSkillMaster replaces the OnClick of its tab, WaylaidCost puts its tab back where it was).

local ADDON, ns = ...
local V = ns.V

local GENERIC = "Interface\\Icons\\INV_Misc_Coin_01"
local NAME = "LibAHFrame-1.0-"                 -- the library names a button: this, then the id of the tab
-- ids that do not begin with the name of their addon
local OWNERS = { { "TSM_", "TradeSkillMaster" } }

local GOLD, WHITE = { 1, 0.82, 0 }, { 1, 1, 1 }
local DARK, LIT = { 0.085, 0.080, 0.075, 0.96 }, { 0.20, 0.145, 0.04, 0.96 }
local SUB = { 0.56, 0.40, 0.08, 0.9 }

local lib, bar
local groups, byKey = {}, {}     -- { key, title, icon, atlas, tabs, last, frame }
local known = {}                 -- tab button of an addon -> its group
local busy, Update

local function On() return ns.P().groupTabs ~= false end
local function Selected(tab) return not tab:IsEnabled() end      -- the game disables the tab on screen

-- pure: the addon of a tab id, among the names of the loaded addons (the longest name that begins the id)
function ns.TabOwner(id, names)
    for _, o in ipairs(OWNERS) do
        if id:sub(1, #o[1]) == o[1] then return o[2] end
    end
    local low, best = id:lower(), nil
    for _, name in ipairs(names) do
        if #name >= 3 and low:sub(1, #name) == name:lower() and (not best or #name > #best) then best = name end
    end
    return best
end

-- pure: a title without its colours and images
function ns.PlainTitle(text)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
    return (text:gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function LoadedAddons()
    local names = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and C_AddOns.IsAddOnLoaded(name) then names[#names + 1] = name end
    end
    return names
end

local function Meta(addon, field)
    local v = C_AddOns.GetAddOnMetadata(addon, field)
    return v and v ~= "" and v or nil
end

local function GroupOf(tab)
    if known[tab] then return known[tab] end
    local id = tab:GetName() or ""
    if id:sub(1, #NAME) == NAME then id = id:sub(#NAME + 1) end
    local addon = ns.TabOwner(id, LoadedAddons())
    -- an addon that cannot be told apart: its tabs still go together when their ids begin the same way
    local key = addon or "?" .. (id:match("^(.-)_") or id)
    local g = byKey[key]
    if not g then
        g = { key = key, tabs = {} }
        local title = ns.PlainTitle(addon and Meta(addon, "Title") or "")
        g.title = title ~= "" and title or addon or ns.PlainTitle(tab.tabHeader or tab:GetText())
        g.icon = addon and Meta(addon, "IconTexture")
        g.atlas = addon and not g.icon and Meta(addon, "IconAtlas") or nil
        byKey[key] = g
        groups[#groups + 1] = g
    end
    g.tabs[#g.tabs + 1] = tab
    known[tab] = g
    for _, event in ipairs({ "OnEnable", "OnDisable", "OnShow", "OnHide" }) do
        tab:HookScript(event, function() Update() end)
    end
    return g
end

-- ------------------------------------------------------------ drawing

local function Label(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")     -- the font of the game's tabs
    fs:SetWordWrap(false)
    return fs
end

local function Tip(g, owner)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(g.title, 1, 1, 1)
    if g.shown and #g.shown > 1 then
        local list = {}
        for i, tab in ipairs(g.shown) do list[i] = ns.PlainTitle(tab:GetText()) end
        GameTooltip:AddLine(table.concat(list, ", "), 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end
local function HideTip() if GameTooltip then GameTooltip:Hide() end end

local function BuildGroup(g)
    local f = CreateFrame("Button", nil, bar)
    f.bg = V.Fill(f, DARK)
    f.bg:SetAllPoints(f)
    V.Border(f)
    f.edges[1]:Hide()                          -- open at the top, like the game's tabs
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(20, 20)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", 7, -5)
    if g.atlas then f.icon:SetAtlas(g.atlas) else f.icon:SetTexture(tonumber(g.icon) or g.icon or GENERIC) end
    f.count = Label(f)
    f.count:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 1)
    f.subs = {}
    f:SetScript("OnClick", function()
        if g.open then return end
        local tab = g.last and g.last:IsShown() and g.last or g.shown[1]
        HideTip()
        if tab then tab:Click() end
    end)
    f:SetScript("OnEnter", function(s)
        if not g.open then V.BorderColor(s, 1, 0.82, 0, 0.8) end
        Tip(g, s)
    end)
    f:SetScript("OnLeave", function(s)
        if not g.open then V.BorderColor(s, 1, 1, 1, 0.22) end
        HideTip()
    end)
    g.frame = f
    return f
end

local function SubButton(f, i)
    local b = f.subs[i]
    if b then return b end
    b = CreateFrame("Button", nil, f)
    b:SetHeight(22)
    b.bg = V.Fill(b, SUB)
    b.bg:SetAllPoints(b)
    b.label = Label(b)
    b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
    b:SetScript("OnEnter", function(s) V.Ink(s.label, WHITE) end)
    b:SetScript("OnLeave", function(s) V.Ink(s.label, s.on and WHITE or GOLD) end)
    b:SetScript("OnClick", function(s) if s.tab then s.tab:Click() end end)
    f.subs[i] = b
    return b
end

-- Draws one addon at x and gives its width: its icon, and the names of its tabs when one of them is on screen.
local function DrawGroup(g, x)
    local f = g.frame or BuildGroup(g)
    g.shown, g.open = {}, false
    for _, tab in ipairs(g.tabs) do
        if tab:IsShown() then
            g.shown[#g.shown + 1] = tab
            if Selected(tab) then g.open, g.last = true, tab end
        end
    end
    f:SetShown(#g.shown > 0)
    if #g.shown == 0 then return 0 end
    local w = 34
    for i = 1, math.max(#f.subs, g.open and #g.shown or 0) do
        local b, tab = SubButton(f, i), g.open and g.shown[i] or nil
        b.tab = tab
        b:SetShown(tab ~= nil)
        if tab then
            b.on = Selected(tab)
            b.label:SetText(ns.PlainTitle(tab:GetText()))
            V.Ink(b.label, b.on and WHITE or GOLD)
            b.bg:SetShown(b.on)
            local bw = math.ceil(b.label:GetStringWidth() or 40) + 14
            b:SetWidth(bw)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", w, -4)
            w = w + bw + 1
        end
    end
    if g.open then w = w + 4 end
    f:SetSize(w, 31)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", bar, "TOPLEFT", x, 0)
    V.Tint(f.bg, g.open and LIT or DARK)
    V.BorderColor(f, 1, g.open and 0.82 or 1, g.open and 0 or 1, g.open and 0.8 or 0.22)
    f.count:SetText(not g.open and #g.shown > 1 and #g.shown or "")
    return w
end

-- ------------------------------------------------------------ following the library

local function Root() return lib and lib.internalState and lib.internalState.rootFrame end

local function Originals(visible)
    Root():SetAlpha(visible and 1 or 0)
    for tab in pairs(known) do tab:EnableMouse(visible) end
end

local function Draw()
    for _, tab in ipairs(lib.internalState.Tabs) do GroupOf(tab) end
    if not On() then
        Originals(true)
        if bar then bar:Hide() end
        return
    end
    if not bar then
        bar = CreateFrame("Frame", "FreeAuctionTabBar", AuctionHouseFrame)
        bar:SetSize(10, 31)
        -- where the library puts its first tab: after the last tab of the game
        bar:SetPoint("TOPLEFT", Root(), "TOPLEFT", 3, 0)
        bar.line = V.Fill(bar, { 1, 0.82, 0, 0.35 })
        bar.line:SetSize(1, 20)
        bar.line:SetPoint("TOPLEFT", bar, "TOPLEFT", 4, -4)
    end
    local x = 9
    for _, g in ipairs(groups) do
        local w = DrawGroup(g, x)
        if w > 0 then x = x + w + 3 end
    end
    bar:SetWidth(x)
    bar:Show()
    Originals(false)                           -- last: after an error above, the row of tabs is still there
end

-- Selecting a tab changes the state of several: each change draws the bar, the last one gives the final state.
-- An error gives the normal row of tabs back and is reported once.
local failed
Update = function()
    if busy or failed or not Root() then return end
    busy = true
    local ok, err = pcall(Draw)
    busy = false
    if ok then return end
    failed = true
    if bar then bar:Hide() end
    pcall(Originals, true)
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler("FreeAuction tab bar: " .. tostring(err)) end
end
function ns.TabBarUpdate() if Update then Update() end end

local f = CreateFrame("Frame")
f:RegisterEvent("AUCTION_HOUSE_SHOW")
f:SetScript("OnEvent", function()
    if not lib then
        lib = LibStub and LibStub:GetLibrary("LibAHTab-1-0", true)
        if not lib then return end
        hooksecurefunc(lib, "CreateTab", Update)        -- an addon may add its tab later
    end
    Update()
end)
