-- Opens the auction house, selects the Free Auction tab and checks that the pages are laid out inside
-- the panel, with the game's and other addons' tabs handled by LibAHTab.

local passed = 0
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end
local function truthy(name, v) eq(name, v and true or false, true) end

-- the game's auction house: its own tabs and display modes, as the game has them
PanelTemplates_TabResize = function() end
PanelTemplates_SelectTab = function(t) t.selected = true end
PanelTemplates_DeselectTab = function(t) t.selected = false end
AuctionHouseFrame.Tabs = {}
for i = 1, 3 do
    local t = CreateFrame("Button", "AHNativeTab" .. i, AuctionHouseFrame, "AuctionHouseFrameDisplayModeTabTemplate")
    t:SetSize(100, 30)
    t:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMLEFT", 10 + (i - 1) * 105, 4)
    AuctionHouseFrame.Tabs[i] = t
end
function AuctionHouseFrame:SetDisplayMode(mode) self.displayMode = mode end
function AuctionHouseFrame:SetTitle(t) self.title = t end

-- the auction house opens
FAKE.fire("ADDON_LOADED", "FreeAuction")
FAKE.fire("PLAYER_LOGIN")
FAKE.fire("AUCTION_HOUSE_SHOW")
local panel = FreeAuctionAHPanel
truthy("panel built on show", panel ~= nil)
truthy("panel hidden until selected", not panel:IsShown())

-- Free Auction tab, through LibAHTab
local lib = LibStub:GetLibrary("LibAHTab-1-0")
truthy("our tab registered with LibAHTab", lib:GetButton("FreeAuction") ~= nil)
ns.AHSelect("sell")
truthy("panel shown after selecting the tab", panel:IsShown())
truthy("sell page inside the panel", FAKEUI.InPanel(ns.GetPages().sell, panel))

-- Regression: the pages render from the auction house tab even when the standalone window was never
-- shown (LibFreeUI's Kit:Refresh only ran the renderers while its own frame was visible, so the Sell
-- page stayed empty). The empty-state text of the Sell table is set only by RenderSell.
local function HasText(f, needle)
    if f.text and f.text:find(needle, 1, true) then return true end
    for _, c in ipairs({ f:GetChildren() }) do if HasText(c, needle) then return true end end
    for _, r in ipairs({ f:GetRegions() }) do if HasText(r, needle) then return true end end
    return false
end
truthy("standalone window is not shown", not (ns.kit.frame and ns.kit.frame:IsShown()))
ns.AHSelect("sell")
truthy("sell page renders from the auction house tab", HasText(ns.GetPages().sell, "Nothing to sell"))
truthy("sell empty message inside the panel", FAKEUI.InPanel(ns.GetPages().sell, panel))

-- Sell flow from the auction house tab, the standalone window hidden: the item is an icon in its category,
-- a click searches its competing price, the price is filled in one copper under it, the duration is set.
local function FindCell(f, id)
    if f.itemID == id and f.kind == "Button" then return f end
    for _, c in ipairs({ f:GetChildren() }) do
        local r = FindCell(c, id)
        if r then return r end
    end
    return nil
end
FAKE.itemTypes = { [2589] = "Tradeskill" }
FAKE.itemIcons = { [2589] = "Interface\\Icons\\INV_Fabric_Linen_01" }
FAKE.bagItem = { link = "|Hitem:2589:0|h[Linen Cloth]|h", count = 4, commodity = true }
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30 } }
ns.shopIgnore = nil
ns.drafts = {}
ns.AHSelect("sell")
local sellPage = ns.GetPages().sell
local cell = FindCell(sellPage, 2589)
truthy("item shown as an icon on the sell page", cell ~= nil)
truthy("icon is inside the panel", cell and FAKEUI.InPanel(cell, panel))
truthy("category header shown", HasText(sellPage, "TRADESKILL"))
cell.scripts.OnClick(cell)
truthy("competing price searched", #FAKE.sent >= 1)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("price filled in one copper under the competing price", ns.drafts[2589].price, ns.Undercut(1500))
local function HasBoxText(f, text)
    if f.kind == "EditBox" and f.text == text then return true end
    for _, c in ipairs({ f:GetChildren() }) do if HasBoxText(c, text) then return true end end
    return false
end
ns.kit:Refresh()
truthy("price box shows it", HasBoxText(sellPage, ns.PriceInput(ns.Undercut(1500))))
truthy("status names the competing price", HasText(sellPage, "Competing price"))
ns.DraftSetHours(2)
eq("duration set to 2 hours", ns.drafts[2589].hours, 2)
ns.kit:Refresh()
truthy("draft shows the chosen duration", HasText(sellPage, "Duration: 2 h"))
truthy("draft panel shows the item name", HasText(sellPage, "Linen Cloth"))

-- every page is inside the panel, at its real size; every shown element of it is too
local function ShownInside(f, panel, path)
    if not FAKEUI.Visible(f) then return end
    if f ~= panel and not FAKEUI.InPanel(f, panel) then
        error(("FAIL: %s: element %s is outside the panel"):format(path, tostring(f.name or f.kind)), 0)
    end
    for i, c in ipairs({ f:GetChildren() }) do ShownInside(c, panel, path .. "/" .. tostring(i)) end
end
for _, key in ipairs({ "buy", "sell", "mine", "mail", "sales", "scan" }) do
    ns.AHSelect(key)
    local page = ns.GetPages()[key]
    truthy(key .. " page shown", page:IsShown())
    truthy(key .. " page inside the panel", FAKEUI.InPanel(page, panel))
    ShownInside(page, panel, key)
    passed = passed + 1
end

-- another tab (an addon's, through LibAHTab) takes the window: our panel is hidden
local other = CreateFrame("Frame", "OtherAddonPanel", AuctionHouseFrame)
other:SetAllPoints(AuctionHouseFrame)
other:Hide()
lib:CreateTab("OtherAddon", other, "Other", "Other")
lib:SetSelected("OtherAddon")
truthy("other addon panel shown", other:IsShown())
truthy("our panel hidden when another tab is selected", not panel:IsShown())
truthy("our pages are given back", ns.GetPages().sell:GetParent() ~= panel)

-- and back to ours
ns.AHSelect("buy")
truthy("our panel shown again", panel:IsShown())
truthy("other addon panel hidden", not other:IsShown())

-- the game's own tab takes the window: our panel is hidden
AuctionHouseFrame:SetDisplayMode({ "buy" })
truthy("our panel hidden by a game tab", not panel:IsShown())

-- Buy from the tab, standalone window hidden: a search shows its results as rows inside the panel
ns.AHSelect("buy")
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30 } }
ns.SearchFor("linen", function() end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ns.kit:Refresh()
truthy("buy result row shown", HasText(ns.GetPages().buy, "Item 2589"))
truthy("buy page still inside the panel", FAKEUI.InPanel(ns.GetPages().buy, panel))

print(("test_layout: %d checks"):format(passed))
