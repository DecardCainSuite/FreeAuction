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
-- the price is typed in three boxes: gold, silver, copper
local undercut = ns.Undercut(1500)
truthy("gold box shows it", HasBoxText(sellPage, tostring(math.floor(undercut / 10000))))
truthy("silver box shows it", HasBoxText(sellPage, tostring(math.floor(undercut % 10000 / 100))))
truthy("copper box shows it", HasBoxText(sellPage, tostring(undercut % 100)))
truthy("status names the competing price", HasText(sellPage, "Competing price"))
ns.DraftSetHours(2)
eq("duration set to 2 hours", ns.drafts[2589].hours, 2)
ns.kit:Refresh()
local function ButtonNamed(f, label)
    if f.kind == "Button" and f.label and f.label.text == label then return f end
    for _, c in ipairs({ f:GetChildren() }) do
        local r = ButtonNamed(c, label)
        if r then return r end
    end
    return nil
end
truthy("draft shows the chosen duration", ButtonNamed(sellPage, "2 h") and ButtonNamed(sellPage, "2 h").marked == true)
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
    local errorsBefore = #(ns.Store().errors or {})
    ns.AHSelect(key)
    eq(key .. " page renders without an error", #(ns.Store().errors or {}), errorsBefore)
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
local function HasIcon(f, path)
    if f.kind == "Texture" and f.texture == path then return true end
    for _, c in ipairs({ f:GetChildren() }) do if HasIcon(c, path) then return true end end
    for _, r in ipairs({ f:GetRegions() }) do if HasIcon(r, path) then return true end end
    return false
end
truthy("buy row shows the item icon", HasIcon(ns.GetPages().buy, "Interface\\Icons\\INV_Fabric_Linen_01"))
truthy("buy page still inside the panel", FAKEUI.InPanel(ns.GetPages().buy, panel))

-- Buy lists from the tab, standalone window hidden: create, search the list, edit a term, delete
local function FindButton(f, label)
    if f.kind == "Button" and f.label and f.label.text == label then return f end
    for _, c in ipairs({ f:GetChildren() }) do
        local r = FindButton(c, label)
        if r then return r end
    end
    return nil
end

-- Clicks the row of a list whose data matches pred (the rows are clicked, as in the auction house).
local function ClickRow(page, pred)
    local function walk(f)
        if f.data and f.data.onClick and pred(f.data) then return f end
        for _, c in ipairs({ f:GetChildren() }) do
            local r = walk(c)
            if r then return r end
        end
        return nil
    end
    local r = walk(page)
    truthy("row found", r ~= nil)
    r.scripts.OnClick(r)
end
-- Presses an icon action of the sidebar, found by its tooltip text.
local function PressTip(page, tip)
    local function walk(f)
        if f.tip == tip and f.kind == "Button" then return f end
        for _, c in ipairs({ f:GetChildren() }) do
            local r = walk(c)
            if r then return r end
        end
        return nil
    end
    local b = walk(page)
    truthy("icon action '" .. tip .. "' exists", b ~= nil)
    b.scripts.OnClick(b)
end
local function Press(page, label)
    local b = FindButton(page, label)
    truthy("button '" .. label .. "' exists", b ~= nil)
    b.scripts.OnClick(b)
end
local function FindBox(f, text)
    if f.kind == "EditBox" and f.text == text then return f end
    for _, c in ipairs({ f:GetChildren() }) do
        local r = FindBox(c, text)
        if r then return r end
    end
    return nil
end
ns.Shop().lists, ns.Shop().recent = {}, {}
ns.AHSelect("buy")
local buyPage = ns.GetPages().buy
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30 } }
local box = FindBox(buyPage, "") or FindBox(buyPage, nil)
-- create a list with a name box and a term
local nameBox = FindBox(buyPage, "")
truthy("list name box found", nameBox ~= nil)
nameBox:SetText("Gems")
Press(buyPage, "New list")
eq("list created", #ns.Shop().lists, 1)
local termBox = FindBox(buyPage, nil) -- the search box, never typed in yet
termBox:SetText("linen")
Press(buyPage, "Add To List")
eq("term added", ns.Shop().lists[1].terms[1], "linen")
-- search the whole list: one browse query, its rows shown
Press(buyPage, "Find list")
truthy("list search sent a query", #FAKE.sent >= 1)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ns.kit:Refresh()
truthy("list results shown", HasText(buyPage, "Item 2589"))
truthy("recent search recorded", HasText(buyPage, "Recent Searches"))
-- edit the term: the box is loaded, changed, saved
PressTip(buyPage, "Edit term")
local editBox = FindBox(buyPage, "linen")
truthy("term loaded for editing", editBox ~= nil)
editBox:SetText("linen cloth")
Press(buyPage, "Save term")
eq("term saved", ns.Shop().lists[1].terms[1], "linen cloth")
-- delete takes two presses
Press(buyPage, "Delete")
eq("first press asks, list kept", #ns.Shop().lists, 1)
Press(buyPage, "Confirm")
eq("second press deletes the list", #ns.Shop().lists, 0)
-- a commodity buy from the tab: the Buy button of a commodity row
FAKE.ahList = { { itemKey = { itemID = 100 }, minPrice = 50, totalQuantity = 500 } }
ns.SearchFor("ore", function() end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ns.kit:Refresh()
ClickRow(buyPage, function(d) return d.cells[3] == "500" end)
truthy("commodity purchase requested from the tab", HasText(buyPage, "Confirm the purchase in the game window."))
truthy("buy page still inside the panel", FAKEUI.InPanel(buyPage, panel))

-- Equipment purchase from the tab: Listings, Select, Confirm. A changed price is refused; the same price is sent.
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 0, totalQuantity = 1 } }
FAKE.listings = { { auctionID = 901, buyoutAmount = 4000, quantity = 1 } }
FAKE.bids = 0
ns.SearchFor("gear", function() end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ns.kit:Refresh()
ClickRow(buyPage, function(d) return d.cells[3] == "1" end)
FAKE.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2589 })
ns.kit:Refresh()
truthy("listing shown", HasText(buyPage, "Item 2589"))
ClickRow(buyPage, function(d) return type(d.cells[1]) == "number" and d.cells[2] == "1" end)
-- the seller changes the price after the selection: the purchase is refused, nothing is bid
FAKE.listings[1].buyoutAmount = 3500
Press(buyPage, "Buy Now")
eq("no bid when the price changed", FAKE.bids, 0)
truthy("refusal shows the new price", HasText(buyPage, "The price changed"))
-- select again at the current price: the bid is sent
Press(buyPage, "Back")
ClickRow(buyPage, function(d) return d.cells[3] == "1" end)
FAKE.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2589 })
ns.kit:Refresh()
ClickRow(buyPage, function(d) return type(d.cells[1]) == "number" and d.cells[2] == "1" end)
Press(buyPage, "Buy Now")
eq("bid sent at the current price", FAKE.bids, 1)
truthy("purchase message shown", HasText(buyPage, "Purchase sent to the game"))

-- Items of the v2: the scan gap on Buy, the state and planned price of each Sell icon, the quantity buttons
truthy("buy results show the scan gap column", HasText(ns.GetPages().buy, "VS SCAN LOW"))
truthy("buy row without a scan says so", HasText(ns.GetPages().buy, "no scan"))
ns.AHSelect("sell")
local sellNow = ns.GetPages().sell
local icon = FindCell(sellNow, 2589)
truthy("sell icon found", icon ~= nil)
eq("icon state: to post", icon.stateName, "todo")
truthy("icon tooltip gives the state and planned price", icon.tip and icon.tip:find("to post", 1, true) and icon.tip:find("planned", 1, true))
ns.CharState().owned = { { auctionID = 1, itemID = 2589, name = "Linen Cloth" } }
ns.kit:Refresh()
eq("icon state: listed when one of my auctions has the item", FindCell(sellNow, 2589).stateName, "listed")
ns.CharState().owned = {}
-- quantity: Max fills the box with the stack (4 here)
FindCell(sellNow, 2589).scripts.OnClick(FindCell(sellNow, 2589))
Press(sellNow, "Max")
truthy("quantity is the stack size", HasBoxText(sellNow, "4"))

-- The game's panel can be narrower than the pages (about 940 px): the stage shrinks to the width, so the
-- right-hand controls stay inside. The fake ignores scale, so the check maps each rectangle by hand.
eq("money in gold, silver and copper", ns.Money(28257), "2g 82s 57c")
eq("money without gold", ns.Money(93), "93c")
AuctionHouseFrame:SetSize(900, 700)
panel.scripts.OnSizeChanged(panel)
local pw = panel:GetWidth()
local k = ns.AHStageFrame():GetScale()

truthy("stage shrinks to the narrower panel", k < 1 and math.abs(k - (pw / 980)) < 0.001)
local function ScaledInside(f)
    if not FAKEUI.Visible(f) then return true end
    local r, p = FAKEUI.Rect(f), FAKEUI.Rect(panel)
    return p.l + (r.r - p.l) * k <= p.r + 0.5
end
ns.AHSelect("buy")
truthy("buy page fits the narrow panel", ScaledInside(ns.GetPages().buy))
ns.AHSelect("sell")
truthy("sell page fits the narrow panel", ScaledInside(ns.GetPages().sell))
AuctionHouseFrame:SetSize(1000, 700)
panel.scripts.OnSizeChanged(panel)
truthy("wide panel: no shrink", ns.AHStageFrame():GetScale() == 1)

-- The typed price feeds the total and the deposit (it used to be read with tonumber, so "93c" gave nothing)
-- the price box is the 150 px edit box (the quantity box is 80 px)
-- the buyout price is three boxes (gold 80 px, silver and copper 50 px), in creation order
local function PriceBoxes(f, out)
    out = out or {}
    if f.kind == "EditBox" and (f.w == 80 or f.w == 50) then out[#out + 1] = f end
    for _, c in ipairs({ f:GetChildren() }) do PriceBoxes(c, out) end
    return out
end
ns.AHSelect("sell")
local boxes = PriceBoxes(ns.GetPages().sell)
truthy("sell has the three price boxes", #boxes == 3)
if #boxes == 3 then
    ns.kit:Refresh()          -- the boxes are filled from the draft first, as in the game
    boxes[1]:SetText("0"); boxes[2]:SetText("0"); boxes[3]:SetText("93")
    boxes[3].userEdit = true
    ns.kit:Refresh()
    ns.kit:Refresh()
    truthy("total reads the typed price", HasText(ns.GetPages().sell, "Total Price") and not HasText(ns.GetPages().sell, "enter a price"))
    truthy("deposit reads the typed price", not HasText(ns.GetPages().sell, "enter a price to read it"))
end

-- The prefill follows the latest search; an own listing that is the lowest is matched, not undercut
local function Reprice(rows)
    FAKE.ahList = rows
    cell.scripts.OnClick(cell)
    FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
ns.drafts[2589] = nil
Reprice({ { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30, containsOwnerItem = true } })
eq("own listing is the lowest: same price", ns.drafts[2589].price, 1500)
truthy("status says the own listing is matched", HasText(sellPage, "Your own listing is the lowest"))
Reprice({ { itemKey = { itemID = 2589 }, minPrice = 1200, totalQuantity = 30 } })
eq("a new search moves the price with the market", ns.drafts[2589].price, ns.Undercut(1200))
ns.drafts[2589].price = 900
ns.drafts[2589].typed = true
Reprice({ { itemKey = { itemID = 2589 }, minPrice = 1100, totalQuantity = 30 } })
eq("a typed price is kept by a new search", ns.drafts[2589].price, 900)
ns.drafts[2589].typed = nil

-- At 940 px the panel is narrower than the 980 design: the stage shrinks, and the Post button, the
-- Buy row buttons stay inside. A click on Post sends the price, quantity and duration on screen.
AuctionHouseFrame:SetSize(940, 700)
panel.scripts.OnSizeChanged(panel)
local k940 = ns.AHStageFrame():GetScale()
local function InsideAt(f, k)
    if not FAKEUI.Visible(f) then return true end
    local r, p = FAKEUI.Rect(f), FAKEUI.Rect(panel)
    return p.l + (r.r - p.l) * k <= p.r + 0.5 and p.b <= r.b + 0.5
end
local function FindButton(f, text, out)
    out = out or {}
    if f.kind == "Button" and f.label and (f.label.text == text or (text == "Post" and f.label.text == "Post this item")) then out[#out + 1] = f end
    for _, c in ipairs({ f:GetChildren() }) do FindButton(c, text, out) end
    return out
end
ns.AHSelect("sell")
ns.kit:Refresh()
local postBtn = FindButton(ns.GetPages().sell, "Post")[1]
truthy("Post button exists on the sell page", postBtn ~= nil)
truthy("Post button inside the 940 px panel", postBtn and InsideAt(postBtn, k940))
local pb = PriceBoxes(ns.GetPages().sell)   -- 1000 copper: 0 gold, 10 silver, 0 copper
pb[1]:SetText("0"); pb[2]:SetText("10"); pb[3]:SetText("0")
pb[3].userEdit = true
ns.kit:Refresh()
ns.DraftSetHours(2)
ns.kit:Refresh()
local want = ns.drafts[2589]
FAKE.calls.postedCommodity = nil
if postBtn then postBtn.scripts.OnClick(postBtn) end
local sent = FAKE.calls.postedCommodity or {}
eq("Post sends the typed unit price", sent.unit, 1000)
eq("Post sends the duration on screen", sent.hours, 2)
eq("Post sends the quantity on screen", sent.qty, want.qty)

AuctionHouseFrame:SetSize(1000, 700)
panel.scripts.OnSizeChanged(panel)
-- Buy at 940 px: the row buttons of a result are inside the panel
local function AllButtons(f, out)
    if f.kind == "Button" and f.label and FAKEUI.Visible(f) then out[#out + 1] = f end
    for _, c in ipairs({ f:GetChildren() }) do AllButtons(c, out) end
    return out
end
ns.AHSelect("buy")
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30 } }
ns.SearchFor("linen", function() end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ns.kit:Refresh()
local rowButtons = AllButtons(ns.GetPages().buy, {})
truthy("buy row has buttons", #rowButtons > 0)
local allIn = true
for _, bt in ipairs(rowButtons) do if not InsideAt(bt, k940) then allIn = false end end
truthy("every visible buy button is inside the 940 px panel", allIn)

AuctionHouseFrame:SetSize(1000, 700)
panel.scripts.OnSizeChanged(panel)
-- The Free Hub window has its own tabs (Options, Profiles, Sales); the auction house window has the others
local hubKeys, ahKeys = {}, {}
for _, t in ipairs(ns.hubKit.o.tabs) do hubKeys[#hubKeys + 1] = t[1] end
for _, t in ipairs(ns.kit.o.tabs) do ahKeys[#ahKeys + 1] = t[1] end
eq("free hub tabs", table.concat(hubKeys, ","), "options,profiles,sales")
eq("auction house tabs", table.concat(ahKeys, ","), "buy,sell,mine,mail,sales,scan")
print(("test_layout: %d checks"):format(passed))
