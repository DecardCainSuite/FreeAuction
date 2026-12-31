-- Opens the auction house, selects the Free Auction tab, uses every page as a player does and checks that
-- nothing leaves the panel at several window sizes, with the game's and other addons' tabs handled by LibAHTab.

local passed = 0
FAKE.ahFull = true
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

-- finding things on a page: only what is shown counts
local function Find(f, test)
    if not FAKEUI.Visible(f) then return nil end
    if test(f) then return f end
    for _, c in ipairs({ f:GetChildren() }) do
        local r = Find(c, test)
        if r then return r end
    end
    return nil
end
local function HasText(f, needle)
    return Find(f, function(x)
        if type(x.text) == "string" and x.text:find(needle, 1, true) then return true end
        for _, r in ipairs({ x:GetRegions() }) do
            if r:IsShown() and type(r.text) == "string" and r.text:find(needle, 1, true) then return true end
        end
    end) ~= nil
end
local function Button(f, label) return Find(f, function(x) return x.kind == "Button" and x.label and (x.label.text or ""):find(label, 1, true) == 1 end) end
local function Click(b, what)
    truthy(what .. " exists", b ~= nil)
    b.scripts.OnClick(b)
end
local function Press(f, label) Click(Button(f, label), "button '" .. label .. "'") end
local function PressTip(f, tip) Click(Find(f, function(x) return x.kind == "Button" and x.tip == tip end), "action '" .. tip .. "'") end
local function ClickRow(f, test) Click(Find(f, function(x) return x.data and x.data.onClick and x.data.cells and test(x.data) end), "row") end
local function Cell(f, id) return Find(f, function(x) return x.kind == "Button" and x.itemID == id and x.stateName end) end
local function Box(f, hint) return Find(f, function(x) return x.kind == "EditBox" and x.hint and x.hint.text == hint end) end
local function Money(f) return Find(f, function(x) return x.box and x.box.g end) end
-- the player types: the game calls OnTextChanged with user = true
local function Type(box, text) box.text = text; box.scripts.OnTextChanged(box, true) end
local function NoError(what) eq(what .. ": no error", #(ns.Store().errors or {}), 0) end

-- the auction house opens
FAKE.fire("ADDON_LOADED", "FreeAuction")
FAKE.fire("PLAYER_LOGIN")
FAKE.fire("AUCTION_HOUSE_SHOW")
local panel = FreeAuctionAHPanel
truthy("panel built on show", panel ~= nil)
truthy("panel hidden until selected", not panel:IsShown())

-- the tab, through LibAHTab
local lib = LibStub:GetLibrary("LibAHTab-1-0")
truthy("our tab registered with LibAHTab", lib:GetButton("FreeAuction") ~= nil)
ns.AHSelect("sell")
truthy("panel shown after selecting the tab", panel:IsShown())
local sell = ns.GetPages().sell
truthy("sell page says there is nothing to sell", HasText(sell, "Nothing to sell"))

-- ------------------------------------------------------------ sell
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = key.itemID == 2589 } end
FAKE.itemTypes = { [2589] = "Tradeskill" }
FAKE.itemIcons = { [2589] = "Interface\\Icons\\INV_Fabric_Linen_01" }
FAKE.bagItem = { link = "|Hitem:2589:0|h[Linen Cloth]|h", count = 4, commodity = true }
ns.shopIgnore, ns.drafts = nil, {}
ns.RefreshPage()
eq("icon state: to post", Cell(sell, 2589).stateName, "todo")
truthy("category title shown", HasText(sell, "TRADESKILL"))
truthy("list of the items to post shown", Button(sell, "Post the list (1)") ~= nil)
ns.CharState().owned = { { auctionID = 1, itemID = 2589, name = "Linen Cloth" } }
ns.RefreshPage()
eq("icon state: listed when one of my auctions has the item", Cell(sell, 2589).stateName, "listed")
truthy("a listed item is not in the list to post", Button(sell, "Post the list (0)") ~= nil)
ns.CharState().owned = {}
ns.RefreshPage()

-- choosing an item reads its price, then its offers
local function Choose(rows, steps)
    FAKE.ahList, FAKE.commodityRows[2589] = rows, steps or {}
    local cell = Cell(sell, 2589)
    cell.scripts.OnClick(cell)
    truthy("Post waits for the price", Button(sell, "Post").enabled == false)
    FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)      -- the offers alone are asked first...
    if not (steps and steps[1]) then                         -- ...and an empty answer is checked by a search
        FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
    end
end
Choose({ { itemKey = { itemID = 2589 }, minPrice = 11500, totalQuantity = 30 } }, { { unitPrice = 11500, quantity = 30 }, { unitPrice = 12000, quantity = 7 } })
NoError("choosing an item")
local under = ns.Undercut(11500)
eq("price one copper under the lowest", ns.drafts[2589].price, under)
eq("the three fields show it", Money(sell):Value(), under)
truthy("the message says so", HasText(panel, "one copper under"))
truthy("the offers are listed", Find(sell, function(x) return x.data and x.data.cells and x.data.cells[1] == 12000 end) ~= nil)
eq("a price check is not a recent search", #ns.Shop().recent, 0)
eq("a price check leaves the Buy results alone", #(ns.shop.results or {}), 0)
eq("Post is ready", Button(sell, "Post").enabled, true)

Choose({ { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30, containsOwnerItem = true } }, { { unitPrice = 1500, quantity = 30, numOwnerItems = 30 } })
eq("own auction is the lowest: same price", ns.drafts[2589].price, 1500)
Choose({ { itemKey = { itemID = 2589 }, minPrice = 1200, totalQuantity = 30 } })
eq("a new reading moves the price with the market", ns.drafts[2589].price, ns.Undercut(1200))
Press(sell, "Match lowest")
eq("Match lowest", Money(sell):Value(), 1200)
Press(sell, "1c under")
eq("1c under", Money(sell):Value(), 1199)
Type(Money(sell).box.g, "0"); Type(Money(sell).box.s, "9"); Type(Money(sell).box.c, "0")
eq("typing changes the planned price", ns.drafts[2589].price, 900)
Choose({ { itemKey = { itemID = 2589 }, minPrice = 1100, totalQuantity = 30 } })
eq("a typed price is kept by a new reading", ns.drafts[2589].price, 900)
eq("and stays in the fields", Money(sell):Value(), 900)

-- an answer for an item left meanwhile changes nothing
FAKE.ahList = {}
Cell(sell, 2589).scripts.OnClick(Cell(sell, 2589))
Press(sell, "All items")
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
truthy("still on the list", Button(sell, "Post the list") ~= nil)

-- Post sends what is on screen: price, quantity, duration
Choose({ { itemKey = { itemID = 2589 }, minPrice = 1100, totalQuantity = 30 } })
Type(Money(sell).box.s, "10")
local qty = Find(sell, function(x) return x.box and x.box.kind == "EditBox" end).box
-- the deposit follows the duration and the quantity (values read in game: 1c, 7c, 22c for one unit)
local function DepositShown(copper) return HasText(sell, ns.V.Coins(copper)) end
Type(qty, "1")
Press(sell, "24 h"); truthy("deposit for 24 h", DepositShown(22))
Press(sell, "2 h"); truthy("deposit for 2 h", DepositShown(1))
Press(sell, "8 h"); truthy("deposit for 8 h", DepositShown(7))
Type(qty, "3"); truthy("deposit for 3 units", DepositShown(21))
truthy("no deposit alert", not HasText(sell, "The deposit is more"))
Type(qty, "3")
Press(sell, "2 h")
FAKE.calls.postedCommodity = nil
Press(sell, "Post")
local sent = FAKE.calls.postedCommodity or {}
eq("Post sends the typed unit price", sent.unit, 1000)
eq("Post sends the duration on screen: 2 h is the first one", sent.duration, 1)
eq("Post sends the quantity on screen", sent.qty, 3)
eq("Post is off until the game answers", Button(sell, "Post").enabled, false)
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 5001)
truthy("back to the list after the posting", Button(sell, "Post the list") ~= nil)
NoError("posting")

-- the list one after the other: it opens the first item, Skip after the last one goes back to the list
ns.CharState().owned = {}
ns.RefreshPage()
Press(sell, "Post the list")
truthy("the queue is shown", HasText(sell, "Item 1 of 1"))
FAKE.commodityRows[2589] = { { unitPrice = 1100, quantity = 30 } }
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
Press(sell, "Skip")
eq("the queue is over", ns.QueueCurrent(), nil)
truthy("back to the list after the queue", Button(sell, "Post the list") ~= nil)

-- several stacks of a commodity leave in one posting; what the game refuses to sell is nowhere
FAKE.bags = { { link = "|Hitem:2589:0|h[Linen Cloth]|h", count = 20, commodity = true }, { link = "|Hitem:16884:0|h[Sturdy Junkbox]|h", count = 2, refused = true },
              { link = "|Hitem:2589:0|h[Linen Cloth]|h", count = 16, commodity = true }, { link = "|Hitem:777:0|h[Old Sword]|h", count = 1 } }
ns.drafts = {}
ns.RefreshPage()
truthy("a refused item is not in the bags", Cell(sell, 16884) == nil)
truthy("nor in the list", not HasText(sell, "Sturdy Junkbox"))
truthy("nor in the counts", HasText(sell, "2 items") and Button(sell, "Post the list (2)") ~= nil)
Press(sell, "Post the list")
eq("the list starts with the cloth", ns.QueueCurrent(), 2589)
eq("and has two items", select(3, ns.QueueCurrent()), 2)
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)      -- ends the reading left by the queue above
FAKE.runAllTimers(0.2)
FAKE.commodityRows[2589] = { { unitPrice = 1100, quantity = 30 } }; FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 1100, totalQuantity = 30 } }
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
eq("all the units proposed", qty:GetText(), "36")
Type(qty, "37")
eq("not more than the bags", Button(sell, "Post").enabled, false)
Type(qty, "5")
Press(sell, "Max")
eq("Max takes every stack", qty:GetText(), "36")
truthy("deposit for all the units", DepositShown(7 * 36))
FAKE.calls.postedCommodity = nil
local posts = FAKE.calls.PostCommodity
Press(sell, "Post")
eq("one posting", FAKE.calls.PostCommodity, posts + 1)
eq("of 36", FAKE.calls.postedCommodity.qty, 36)
table.remove(FAKE.bags, 3); table.remove(FAKE.bags, 1)      -- the bags empty before the game confirms
FAKE.fire("BAG_UPDATE_DELAYED")
truthy("the item stays until the answer", HasText(sell, "Item 1 of 2"))
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 5002)
truthy("then the list goes on", HasText(sell, "Item 2 of 2"))
FAKE.fire("OWNED_AUCTIONS_UPDATED")                         -- my auctions, read after a posting
FAKE.runAllTimers(0.2)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
Press(sell, "Stop")
NoError("posting several stacks")

-- the selling defaults: they fill the item, what the player changes wins until the item is posted
local function Bag(n, extra)
    FAKE.bags = { { link = "|Hitem:2589:0|h[Linen Cloth]|h", count = n, commodity = true }, extra }
    FAKE.fire("BAG_UPDATE_DELAYED")
end
local function Lit(label) return Button(sell, label).sel:IsShown() end
local function Open(price)
    ns.shop.searching, ns.shop.listing, ns.sell.waiting = nil, nil, nil
    Choose({ { itemKey = { itemID = 2589 }, minPrice = price, totalQuantity = 30 } }, { { unitPrice = price, quantity = 30 } })
end
ns.CharState().owned, ns.drafts = {}, {}
local P = ns.P()
eq("by default: all the units", P.sellQty, 0)
eq("8 hours", P.sellHours, 8)
Bag(12, { link = "|Hitem:777:0|h[Old Sword]|h", count = 1 })
truthy("the defaults are written on the page", HasText(sell, "All units, 8 h"))
P.sellQty, P.sellHours, P.sellPrice = 5, 24, "match"
ns.OnChanged()
truthy("and follow the options", HasText(sell, "5 per auction, 24 h"))
Open(1100)
eq("lot of 5 filled in", qty:GetText(), "5")
truthy("24 h filled in", Lit("24 h"))
eq("same price as the lowest", Money(sell):Value(), 1100)
P.sellPrice = "under"; ns.OnChanged()
eq("another way to price: followed at once", Money(sell):Value(), 1099)
P.sellQty = 10; ns.OnChanged()
eq("another quantity: followed at once", qty:GetText(), "10")
P.sellQty = 5; ns.OnChanged()
local function PostLot(n, left, id)
    FAKE.calls.postedCommodity = nil
    Press(sell, "Post")
    eq("lot sent", FAKE.calls.postedCommodity.qty, n)
    eq("for 24 h: the third duration", FAKE.calls.postedCommodity.duration, 3)
    eq("at the same price", FAKE.calls.postedCommodity.unit, 1099)
    if left > 0 then Bag(left) else FAKE.bags = {}; FAKE.fire("BAG_UPDATE_DELAYED") end
    FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", id)
end
PostLot(5, 7, 6001)
truthy("7 left: said", HasText(panel, "7 left"))
eq("the next lot is ready", qty:GetText(), "5")
eq("Post is ready for it", Button(sell, "Post").enabled, true)
PostLot(5, 2, 6002)
eq("the last units", qty:GetText(), "2")
PostLot(2, 0, 6003)
truthy("then back to the list", Button(sell, "Post the list") ~= nil)
-- changed by hand: kept whatever the options say, and posted once
Bag(12); Open(1100)
Type(qty, "3"); Press(sell, "2 h")
P.sellHours = 8; P.sellQty = 10; ns.OnChanged()
eq("quantity typed: kept", qty:GetText(), "3")
truthy("duration chosen: kept", Lit("2 h"))
Press(sell, "Post"); Bag(9)
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 6004)
truthy("a quantity typed is one posting", Button(sell, "Post the list") ~= nil)
Open(1100)
eq("the next time: the options again, 9 left", qty:GetText(), "9")
truthy("8 h again", Lit("8 h"))
-- the list one after the other stays on an item until its last lot
P.sellQty = 5; ns.CharState().owned, ns.drafts = {}, {}
Press(sell, "All items"); Bag(7, { link = "|Hitem:777:0|h[Old Sword]|h", count = 1 })
Press(sell, "Post the list")
eq("the cloth first", ns.QueueCurrent(), 2589)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
Press(sell, "Post"); Bag(2, { link = "|Hitem:777:0|h[Old Sword]|h", count = 1 })
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 6005)
eq("still the cloth", ns.QueueCurrent(), 2589)
eq("with its last units", qty:GetText(), "2")
P.sellRepeat = false
P.sellQty = 1; ns.OnChanged()
Press(sell, "Post")
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 6006)
eq("option off: one posting, then the next item", ns.QueueCurrent(), 777)
FAKE.runAllTimers(0.2)
eq("an item that does not stack: alone", qty:GetText(), "1")
Press(sell, "Stop")
P.sellRepeat = true

-- lots one after the other: nothing but the postings is sent to the auction house, and Post lights up once per posting
ns.CharState().owned, ns.drafts, P.sellQty, P.sellPrice = {}, {}, 5, "under"
ns.shop.searching, ns.shop.listing, FAKE.ready, FAKE.timers = nil, nil, nil, {}
Bag(20)
local function Requests()
    local c = FAKE.calls
    return #FAKE.sent + (c.SendSearchQuery or 0) + (c.QueryOwnedAuctions or 0) + (c.SearchForItemKeys or 0)
end
local before = Requests()
Open(1100)
eq("a commodity is read in one request", Requests() - before, 1)
before = Requests()
local button, changes, was = Button(sell, "Post"), 0, true
local set = button.SetEnabled
button.SetEnabled = function(b, on) if (on and true or false) ~= was then changes, was = changes + 1, on and true or false end; return set(b, on) end
local function Ready(on) FAKE.ready = on; if on then FAKE.fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY"); FAKE.runAllTimers(0) end end
for i = 1, 3 do
    local sentNow = FAKE.calls.PostCommodity
    Press(sell, "Post"); Ready(false)
    ns.RefreshPage()
    button.scripts.OnClick(button)
    eq("a second click posts nothing", FAKE.calls.PostCommodity, sentNow + 1)
    Bag(20 - 5 * i)
    if i == 2 then Ready(true); eq("free, but not confirmed: no posting yet", button.enabled, false) end
    FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 6100 + i)
    if i ~= 2 then
        eq("confirmed, but busy: no posting yet", button.enabled, false)
        FAKE.runTimer(0.3)
        Ready(true)
    end
    eq("ready at once for the next lot", button.enabled, true)
end
eq("off then on, once per posting", changes, 6)
eq("nothing else was asked", Requests() - before, 0)
eq("the new auctions are in my list", #ns.CharState().owned, 3)
button.SetEnabled = set
-- a price older than two minutes is read again before the next lot
Bag(8)
FAKE.now = FAKE.now + 121
Press(sell, "Post"); Bag(3)
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 6104)
eq("an old price is read again", Requests() - before, 1)
eq("and Post waits for it", Button(sell, "Post").enabled, false)
FAKE.commodityRows[2589] = { { unitPrice = 900, quantity = 3 } }
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
eq("the price follows", Money(sell):Value(), 899)
eq("Post is ready again", Button(sell, "Post").enabled, true)
-- My auctions asked several times while busy: one request
FAKE.ready = false
before = Requests()
ns.RefreshOwned(); ns.RefreshOwned(); ns.RefreshOwned()
Ready(true); FAKE.runTimer(0.5)
eq("my auctions: one request", Requests() - before, 1)
FAKE.ready = nil
Press(sell, "All items")
NoError("posting in a row")
P.sellQty, P.sellHours, P.sellPrice, P.sellRepeat = 0, 8, "under", true
FAKE.fire("OWNED_AUCTIONS_UPDATED")
NoError("selling defaults")
FAKE.bags = nil

-- ------------------------------------------------------------ buy
ns.shop.searching, ns.shop.listing = nil, nil
ns.Shop().lists, ns.Shop().recent = {}, {}
ns.AHSelect("buy")
local buy = ns.GetPages().buy
truthy("no list yet: said on the page", HasText(buy, "No shopping list yet"))
eq("Add to list is off without a list", Button(buy, "Add to list").enabled, false)
Type(Box(buy, "Name of a new list"), "Gems")
Press(buy, "New list")
eq("list created", #ns.Shop().lists, 1)
Type(Box(buy, "Search an item"), "linen")
Press(buy, "Add to list")
eq("search added to the list", ns.Shop().lists[1].terms[1], "linen")
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 1500, totalQuantity = 30 } }
PressTip(buy, "Search the whole list")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
truthy("list results shown", HasText(buy, "Item 2589"))
truthy("item icon shown", Find(buy, function(x)
    for _, r in ipairs({ x:GetRegions() }) do if r.texture == "Interface\\Icons\\INV_Fabric_Linen_01" then return true end end
end) ~= nil)
eq("recent search recorded", ns.Shop().recent[1], "linen")
local pen = Find(buy, function(x) return x.data and not x.data.cells and x.kind == "Button" and HasText(x, "linen") end)
truthy("row of the search found", pen ~= nil)
Click(Find(pen, function(x) return x.kind == "Button" and x.tip and x ~= pen and x.tip ~= "Remove from the list" end), "pen of the search")
eq("search loaded for editing", Box(buy, "Search an item"):GetText(), "linen")
Type(Box(buy, "Search an item"), "linen cloth")
Press(buy, "Save")
eq("search saved", ns.Shop().lists[1].terms[1], "linen cloth")
PressTip(buy, "Rename the list")
Type(Box(buy, "Name of a new list"), "Cloth")
Press(buy, "Rename")
eq("list renamed", ns.Shop().lists[1].name, "Cloth")
PressTip(buy, "Delete the list")
eq("first press asks, list kept", #ns.Shop().lists, 1)
Click(Find(buy, function(x) return x.kind == "Button" and x.tip and x.tip:find("again", 1, true) end)
    or Find(buy, function(x) return x.kind == "Button" and x.tip == "Delete the list" end), "second press")
eq("second press deletes the list", #ns.Shop().lists, 0)

-- the filters: set in the panel, sent, kept in a list, loaded back
local function Field(hint, n)
    local seen = 0
    return Find(buy, function(x) if x.kind == "EditBox" and x.hint and x.hint.text == hint then seen = seen + 1; return seen == (n or 1) end end)
end
local function Pick(f, label, choice)
    Press(f, label)
    Click(Find(f, function(x) return x.kind == "Button" and x.key and x.text and x.text.text and x.text.text:find(choice, 1, true) end), "choice " .. choice)
end
Type(Box(buy, "Search an item"), "")
Press(buy, "Filters")
truthy("filter panel open", HasText(buy, "Search filters"))
Pick(buy, "Any", "Armor")
Pick(buy, "Any", "Cloth")
Pick(buy, "Any", "Head")
Press(buy, "Armor")                       -- opens the list again: it must not stay open after the choice
Click(Find(buy, function(x) return x.key == "Weapons" end), "another category")
truthy("a new category clears the ones under it", HasText(buy, "Weapons") and not HasText(buy, "Cloth"))
Pick(buy, "Any", "One-Handed")
Type(Field("Min"), "20"); Type(Field("Max"), "10")
Press(buy, "Search")
truthy("a wrong range is said and the panel stays", HasText(panel, "minimum is above") and HasText(buy, "Search filters"))
Type(Field("Max"), "30")
truthy("filters counted on the button", Button(buy, "Filters (2)") ~= nil)
Type(Box(buy, "Name of a new list"), "Swords")
Press(buy, "New list")
Press(buy, "Add to list")
eq("the list keeps the filters", ns.Shop().lists[1].terms[1], ";Weapons/One-Handed;;;20;30")
FAKE.sent = {}
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 50, totalQuantity = 500 } }
Press(buy, "Search")
eq("level sent", FAKE.sent[1].minLevel, 20)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
truthy("results shown after the search", not HasText(buy, "Search filters") and HasText(buy, "Item 2589"))
truthy("the search in words", HasText(buy, "Weapons/One-Handed, level 20-30"))
PressTip(buy, "Clear the filters")
truthy("filters cleared", Button(buy, "Filters").label.text == "Filters")
Click(Find(buy, function(x) return x.kind == "Button" and x.data and not x.data.cells and x.data.text == "Any item" end), "the saved search")
truthy("a saved search brings its filters back", Button(buy, "Filters (2)") ~= nil)
eq("and sends them", FAKE.sent[2].maxLevel, 30)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
Press(buy, "Filters")
eq("fields filled", Field("Min"):GetText(), "20")
Press(buy, "Reset all")
eq("fields emptied", Field("Min"):GetText(), "")
Type(Box(buy, "Search an item"), "ore")
Type(Field("Qty"), "25")
Press(buy, "Search")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
ClickRow(buy, function(d) return d.itemID == 2589 end)
truthy("quantity to buy filled in", Find(buy, function(x) return x.kind == "EditBox" and x:GetText() == "25" end) ~= nil)
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
Press(buy, "Results")

-- a quantity per item of a list: kept, shown, filled in, capped by the offers, changed with the pen
Press(buy, "Add to list")
local kept = ns.Shop().lists[1].terms
eq("the list keeps the quantity", ns.ParseTerm(kept[#kept]).quantity, 25)
truthy("the quantity is shown in the list", HasText(buy, "x25"))
Type(Box(buy, "Search an item"), "bar")
eq("another name does not take the quantity before it", Field("Qty"):GetText(), "")
local function Saved(name) return Find(buy, function(x) return x.kind == "Button" and x.data and not x.data.cells and x.data.text == name end) end
Click(Saved("ore"), "the item of the list")
eq("its quantity is back in the field", Field("Qty"):GetText(), "25")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
FAKE.commodityRows[2589] = { { unitPrice = 50, quantity = 12 } }
ClickRow(buy, function(d) return d.itemID == 2589 end)
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
truthy("fewer for sale: said", HasText(buy, "Only 12 for sale, you want 25."))
truthy("and all of them taken", Find(buy, function(x) return x.kind == "EditBox" and x:GetText() == "12" end) ~= nil)
eq("Buy now is ready", Button(buy, "Buy now").enabled, true)
Click(Find(Saved("ore"), function(x) return x.kind == "Button" and x.tip == "Change this search or its quantity" end), "pen")
Type(Field("Qty"), "8")
Press(buy, "Save term")
eq("quantity changed in the list", ns.ParseTerm(kept[#kept]).quantity, 8)
truthy("the item opened follows", Find(buy, function(x) return x.kind == "EditBox" and x:GetText() == "8" end) ~= nil)
Press(buy, "Buy now")
eq("Buy now asks for it", FAKE.commodityStarted.qty, 8)
FAKE.fire("COMMODITY_PRICE_UPDATED", 50, 400)
Press(buy, "Cancel")
Press(buy, "Results")
NoError("filters")

-- a list from the reagents of a Wowhead page
local before = #ns.Shop().lists
Press(buy, "New list from Wowhead")
truthy("the window is open", HasText(buy, "Shopping list from Wowhead"))
local area = Find(buy, function(x) return x.kind == "EditBox" and x.multiLine end)
truthy("ready to paste", area:HasFocus())
eq("nothing to create yet", Button(buy, "Create list").enabled, false)
Type(area, "Large Radiant Shard (2)\n8\nDream Dust (8)\nTools: Rod\nBlue Sapphire")
truthy("the line not read is shown", HasText(buy, "Not read: Tools: Rod") and HasText(buy, "3 items, 1 line not read"))
PressTip(buy, "Leave this line out")
truthy("and can be left out", not HasText(buy, "Not read") and HasText(buy, "3 items"))
Type(Box(buy, "Name of the list"), "Swords")
Press(buy, "Create list")
truthy("a name already used is said", HasText(buy, "A list already has this name.") and #ns.Shop().lists == before)
Type(Box(buy, "Name of the list"), "Boots")
Press(buy, "Create list")
local boots = ns.Shop().lists[before + 1]
eq("the list is made", boots and boots.name, "Boots")
eq("with its items", boots and #boots.terms, 3)
truthy("the window is closed", not HasText(buy, "Shopping list from Wowhead"))
truthy("quantity shown", HasText(buy, "Dream Dust") and HasText(buy, "x8"))
ns.ShopDeleteList(ns.Shop(), boots)
ns.RefreshPage()
NoError("import")

-- a commodity: quantity, the final price of the game, then a second click that buys
local function Open(id)
    ClickRow(buy, function(d) return d.itemID == id end)
end
FAKE.ahList = { { itemKey = { itemID = 2589 }, minPrice = 50, totalQuantity = 500 } }
FAKE.commodityRows[2589] = { { unitPrice = 50, quantity = 500 } }
Type(Box(buy, "Search an item"), "ore")
Press(buy, "Search")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
Open(2589)
eq("Buy now waits for the offers", Button(buy, "Buy now").enabled, false)
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
Press(buy, "Buy now")
local function Tick(s) FAKE.clock = (FAKE.clock or 0) + s end
local function Enabled(label) local b = Button(buy, label); return b and b.enabled end
eq("price asked for the quantity", FAKE.commodityStarted.itemID, 2589)
eq("confirmation waits for the price", Enabled("Confirm purchase"), false)
eq("nor can it be cancelled yet", Enabled("Cancel"), false)
Press(buy, "Confirm purchase")
eq("nothing bought without a price", FAKE.confirms or 0, 0)
truthy("the form is replaced", Button(buy, "Buy now") == nil)
FAKE.fire("COMMODITY_PRICE_UPDATED", 60, 60)
truthy("a higher price is said", HasText(buy, "The price went up by"))
Press(buy, "Confirm purchase")
eq("a click at the instant of the price buys nothing", FAKE.confirms or 0, 0)
Tick(1)
FAKE.money = 59
ns.RefreshPage()
eq("not enough gold", Enabled("Confirm purchase"), false)
ns.ConfirmPurchase()
eq("not enough gold: nothing sent", FAKE.confirms or 0, 0)
FAKE.money = nil
ns.RefreshPage()
local before = #(ns.CharState().purchases or {})
Press(buy, "Confirm purchase")
eq("bought once", FAKE.confirms, 1)
eq("same item", FAKE.confirmed.itemID, 2589)
eq("same quantity", FAKE.confirmed.qty, FAKE.commodityStarted.qty)
Press(buy, "Confirm purchase")
eq("a second click does not buy again", FAKE.confirms, 1)
FAKE.fire("COMMODITY_PURCHASE_SUCCEEDED")
truthy("success said", HasText(panel, "Bought 1 for"))
eq("purchase recorded", #ns.CharState().purchases, before + 1)
eq("at the confirmed total, not the one of the list", ns.CharState().purchases[before + 1].total, 60)
local function Offers() FAKE.runAllTimers(0.2); FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589) end
Offers()
truthy("the message stays once the offers are read again", HasText(panel, "Bought 1 for"))

-- cancelled, expired, unavailable, refused, silent: nothing is bought and the form comes back
local function Quote() Press(buy, "Buy now"); FAKE.fire("COMMODITY_PRICE_UPDATED", 50, 50); Tick(1) end
Quote()
local cancels = FAKE.cancels or 0
Press(buy, "Cancel")
eq("the game is told", FAKE.cancels, cancels + 1)
truthy("cancel said", HasText(panel, "Purchase cancelled"))
eq("free to buy again", Enabled("Buy now"), true)
Quote()
FAKE.quoteLeft = 0
FAKE.runAllTimers(1)
FAKE.quoteLeft = nil
truthy("expiry said", HasText(panel, "The price expired"))
Offers()
Press(buy, "Buy now")
FAKE.fire("COMMODITY_PRICE_UNAVAILABLE")
truthy("unavailable said", HasText(panel, "no longer available"))
Offers()
Quote()
Press(buy, "Confirm purchase")
eq("confirmed", FAKE.confirms, 2)
FAKE.fire("COMMODITY_PURCHASE_FAILED")
truthy("refusal said", HasText(panel, "The game refused the purchase"))
eq("a refused purchase is not recorded", #ns.CharState().purchases, before + 1)
Offers()
Press(buy, "Buy now")
FAKE.runAllTimers(10)
truthy("silence said", HasText(panel, "The game gave no price"))
Press(buy, "Results")                    -- the fake clock also ended the reading of the offers: open it again
Open(2589)
Offers()

-- leaving before the price: its late answer is not taken for the next purchase
Press(buy, "Buy now")
Press(buy, "Results")
Open(2589)
Offers()
eq("no new purchase before the old answer", Enabled("Buy now"), false)
FAKE.fire("COMMODITY_PRICE_UPDATED", 1, 1)
eq("then free again", Enabled("Buy now"), true)
truthy("and no confirmation shown", Button(buy, "Confirm purchase") == nil)
-- another tab of the auction house: the price is given up
Quote()
cancels = FAKE.cancels
panel:Hide()
eq("leaving the tab cancels", FAKE.cancels, cancels + 1)
eq("nothing left waiting", ns.shop.purchase, nil)
ns.AHSelect("buy")
eq("never bought by itself", FAKE.confirms, 2)
ns.CharState().purchases = {}            -- the Sales page is checked empty further down
NoError("buying a commodity")

-- equipment: a changed price is refused, the price on screen is sent
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = false } end
FAKE.ahList = { { itemKey = { itemID = 777 }, minPrice = 0, totalQuantity = 1 } }
FAKE.listings = { { auctionID = 901, buyoutAmount = 4000, quantity = 1 } }
FAKE.bids = 0
Press(buy, "Results")
Press(buy, "Search")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
truthy("no summary price: said in the row", HasText(buy, "Open to see"))
Open(777)
FAKE.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 777 })
ClickRow(buy, function(d) return d.cells[1] == 4000 end)
FAKE.listings[1].buyoutAmount = 3500
Press(buy, "Buy now")
eq("no bid when the price changed", FAKE.bids, 0)
truthy("the refusal gives the new price", HasText(panel, "The price changed"))
Press(buy, "Results")
Open(777)
FAKE.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 777 })
ClickRow(buy, function(d) return d.cells[1] == 3500 end)
Press(buy, "Buy now")
eq("bid sent at the price on screen", FAKE.bids, 1)
truthy("purchase message shown", HasText(panel, "Purchase sent to the game"))

-- ------------------------------------------------------------ my auctions
ns.CharState().ownedAt = nil
ns.SetRealmRecord(ns.RealmName(), { scanAt = time(), count = 1, items = { [2589] = { price = 100, qty = 5, commodity = true, t = time() - 7200 } } })
FAKE.commodityRows[2589] = { { unitPrice = 90, quantity = 5 }, { unitPrice = 100, quantity = 20, numOwnerItems = 20 }, { unitPrice = 150, quantity = 20, numOwnerItems = 20 } }
FAKE.owned = {
    { auctionID = 11, itemKey = { itemID = 2589 }, quantity = 20, buyoutAmount = 150, timeLeftSeconds = 7200, status = 0 },
    { auctionID = 12, itemKey = { itemID = 2589 }, quantity = 20, buyoutAmount = 100, timeLeftSeconds = 600, status = 0 },
    { auctionID = 13, itemKey = { itemID = 2589 }, quantity = 20, buyoutAmount = 3400, timeLeftSeconds = 600, status = 1 },
}
ns.AHSelect("mine")
local mine = ns.GetPages().mine
truthy("read when the page is first shown", ns.sell.ownedWaiting ~= nil)
FAKE.fire("OWNED_AUCTIONS_UPDATED")
truthy("all counted", Button(mine, "All (3)") ~= nil)
truthy("an old price says nothing of the position", Button(mine, "Undercut (0)") ~= nil and HasText(mine, "Not checked"))
truthy("the check is shown on the rows", HasText(mine, "checking"))
truthy("and under the page", HasText(panel, "Checking current prices: 0 of 1"))
FAKE.commodityRows[2589][1].unitPrice = 100
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
truthy("the check is over", not HasText(mine, "checking") and HasText(mine, "now"))
truthy("only the undercut one is counted, not the sold one", Button(mine, "Undercut (1)") ~= nil)
truthy("price of one unit compared with the current price", HasText(mine, "+50 %"))
truthy("sold auction marked", HasText(mine, "Sold"))
eq("nothing to cancel yet", Button(mine, "Cancel auction").enabled, false)
ClickRow(mine, function(d) return d.cells[3] == 170 end)
eq("a sold auction cannot be cancelled", Button(mine, "Cancel auction").enabled, false)
Press(mine, "Undercut")
ClickRow(mine, function(d) return d.cells[3] == 150 end)
Press(mine, "Cancel auction")
FAKE.fire("AUCTION_CANCELED", 11)
truthy("cancelled: said on the page", HasText(panel, "comes back by mail"))
eq("the auction leaves the list", #ns.CharState().owned, 2)
Press(mine, "All")
NoError("my auctions")

-- ------------------------------------------------------------ sales
ns.CharState().sales = { { time = time(), itemID = 2589, name = "Linen Cloth", quantity = 4, unitPrice = 250, total = 1000 }, { time = time() - 20 * 86400, name = "?", quantity = 1, unitPrice = 5, total = 5 } }
ns.AHSelect("sales")
local sales = ns.GetPages().sales
truthy("sale of the period listed", Find(sales, function(x) return x.data and x.data.cells and x.data.cells[5] == 1000 end) ~= nil)
truthy("older sale not listed", not HasText(sales, "Unknown item"))
Press(sales, "30 days")
truthy("sale without a name", HasText(sales, "Unknown item"))
Press(sales, "Bought")
truthy("no purchase: said on the page", HasText(sales, "No purchase in this period"))
Press(sales, "Sold")
NoError("sales")

-- ------------------------------------------------------------ scan
ns.shop.searching, ns.shop.listing = nil, nil
ns.AHSelect("scan")
local scan = ns.GetPages().scan
truthy("bags valued at the scan", HasText(scan, "Your bags at the known prices"))
Press(scan, "Scan now")
truthy("scan running", ns.scanning)
Press(scan, "Stop")
truthy("scan stopped", not ns.scanning)
NoError("scan")

-- ------------------------------------------------------------ nothing outside the panel, at several sizes
local function Inside(f, path)
    if not FAKEUI.Visible(f) then return end
    if f ~= panel and not FAKEUI.InPanel(f, panel) then
        error(("FAIL: %s: element %s is outside the panel"):format(path, tostring(f.name or f.kind)), 0)
    end
    for i, c in ipairs({ f:GetChildren() }) do Inside(c, path .. "/" .. i) end
end
for _, w in ipairs({ 800, 900, 940, 1000 }) do
    AuctionHouseFrame:SetSize(w, 538)
    for _, key in ipairs({ "buy", "sell", "mine", "sales", "scan" }) do
        ns.AHSelect(key)
        truthy(key .. " page shown", ns.GetPages()[key]:IsShown())
        Inside(ns.GetPages()[key], key .. " at " .. w)
        eq(key .. " at " .. w .. ": texts inside too", ns.AHLayoutCheck(function() end), 0)
    end
    ns.AHSelect("sell")
    Cell(sell, 2589).scripts.OnClick(Cell(sell, 2589))
    Inside(sell, "sell, an item, at " .. w)
    eq("item form at " .. w .. ": texts inside too", ns.AHLayoutCheck(function() end), 0)
    FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
end
NoError("all sizes")
AuctionHouseFrame:SetSize(800, 538)

-- ------------------------------------------------------------ the other tabs
local other = CreateFrame("Frame", "OtherAddonPanel", AuctionHouseFrame)
other:SetAllPoints(AuctionHouseFrame)
other:Hide()
lib:CreateTab("OtherAddon", other, "Other", "Other")
lib:SetSelected("OtherAddon")
truthy("other addon panel shown", other:IsShown())
truthy("our panel hidden when another tab is selected", not panel:IsShown())
eq("no page on screen", ns.AHShownPage(), nil)
ns.AHSelect("buy")
truthy("our panel shown again", panel:IsShown())
truthy("other addon panel hidden", not other:IsShown())
AuctionHouseFrame:SetDisplayMode({ "buy" })
truthy("our panel hidden by a game tab", not panel:IsShown())

-- ------------------------------------------------------------ Free Hub
FAKE.fire("AUCTION_HOUSE_CLOSED")
ns.OpenOptions()
local win = FreeAuctionHubWindow
truthy("the options open", HasText(win, "SELLING DEFAULTS"))
local function Pick(label) local b = Find(win, function(x) return x.kind == "Button" and x.label and x.label.text == label end); b.scripts.OnClick(b) end
Pick("20"); Pick("24 h"); Pick("Match the lowest")
eq("quantity kept in the profile", ns.P().sellQty, 20)
eq("duration kept", ns.P().sellHours, 24)
eq("price kept", ns.P().sellPrice, "match")
Pick("Max"); Pick("8 h"); Pick("1c under the lowest")
eq("Max is 0", ns.P().sellQty, 0)
ns.Open("sales")
truthy("sales in the Free Hub window", HasText(FreeAuctionHubWindow, "All characters"))
local hub, ah = {}, {}
for _, t in ipairs(ns.hubKit.o.tabs) do hub[#hub + 1] = t[1] end
for _, t in ipairs(ns.PAGES) do ah[#ah + 1] = t[1] end
eq("free hub tabs", table.concat(hub, ","), "selling,options,profiles,sales")
eq("auction house tabs", table.concat(ah, ","), "buy,sell,mine,sales,scan")
eq("money in gold, silver and copper", ns.Money(28257), "2g 82s 57c")
eq("money without gold", ns.Money(93), "93c")
NoError("free hub")
print(("test_layout: %d checks"):format(passed))
