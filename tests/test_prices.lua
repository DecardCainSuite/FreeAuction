-- Prices kept up to date by every answer of the auction house (Prices.lua), and the check of my running auctions
-- (Undercut.lua). Run through tests/run_tests.py, after the other tests.

local passed = 0
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end
local function truthy(name, v) eq(name, v and true or false, true) end

local page
ns.AHShownPage = function() return page end
local errorsBefore
-- an earlier test reads its own list
C_AuctionHouse.GetNumItemSearchResults = function() return #FAKE.listings end
C_AuctionHouse.GetItemSearchResultInfo = function(_, i) return FAKE.listings[i] end
local function Key(id, level, suffix) return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 } end
local function Own(id, itemKey, price, qty, status) return { auctionID = id, itemKey = itemKey, buyoutAmount = price, quantity = qty or 1, status = status or 0, timeLeftSeconds = 7200 } end
local function Row(itemKey, price, qty) return { itemKey = itemKey, minPrice = price, totalQuantity = qty or 1 } end
local function Offer(id, price, mine) return { auctionID = id, buyoutAmount = price, quantity = 1, containsOwnerItem = mine or false } end
local function At(id)
    for _, a in ipairs(ns.CharState().owned) do if a.auctionID == id then return ns.OwnedPosition(a, time()) end end
end
local function Calls(name) return FAKE.calls[name] or 0 end
local function Rows(list) FAKE.ahList = list; FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
local function Offers(itemKey, list) FAKE.listings = list; FAKE.fire("ITEM_SEARCH_RESULTS_UPDATED", itemKey) end

-- a new visit: an old complete scan, and these auctions of mine
local OLD = 3600
local function Visit(owned, items)
    page = nil
    FAKE.fire("AUCTION_HOUSE_CLOSED")
    for _ = 1, 300 do if not FAKE.runTimer() then break end end
    FAKE.calls, FAKE.ready, FAKE.noResults, FAKE.listingsFull, FAKE.listings = {}, true, nil, nil, {}
    FAKE.clock = (FAKE.clock or 0) + 1000
    FAKE.now = FAKE.now + 5000
    ns.shop.searching, ns.shop.listing, ns.shop.purchase, ns.sell.waiting, ns.sell.cancelling, ns.sell.ownedWaiting = nil, nil, nil, nil, nil, nil
    local t = FAKE.now - OLD
    local n = 0
    for _, it in pairs(items) do it.t = it.t or t; n = n + 1 end
    ns.SetRealmRecord(nil, { scanAt = t, count = n, items = items })
    FAKE.fire("AUCTION_HOUSE_SHOW")
    FAKE.now = FAKE.now + 10
    FAKE.owned = owned
    page = "mine"
    ns.check.want = 60
    ns.RefreshOwned()
    FAKE.fire("OWNED_AUCTIONS_UPDATED")
end
errorsBefore = #(FreeAuctionDB.errors or {})

-- ------------------------------------------------------------ several items: one request, then only what it left open
local A, B, D = Key(301), Key(302), Key(100)
Visit({ Own(1, A, 500), Own(2, B, 700), Own(3, D, 90, 20), Own(4, A, 900, 1, 1) },
    { [301] = { price = 500, qty = 1 }, [302] = { price = 100, qty = 1 }, [100] = { price = 50, qty = 9, commodity = true } })
eq("one request for all the items", Calls("SearchForItemKeys"), 1)
eq("each item once, the sold auction left out", #FAKE.calls.lastKeys, 3)
eq("no request of one item meanwhile", Calls("SendSearchQuery"), 0)
eq("the old price gives no position", At(1).pos, nil)
eq("the old price is still shown, with its age", At(1).age, OLD + 10)
truthy("the item is being checked", At(1).checking)
truthy("a search waits for this answer", ns.CheckBusy())
Rows({ Row(A, 400), Row(B, 700), Row(D, 95, 40) })
eq("undercut at the current price", At(1).pos, "under")
eq("current price shown", At(1).low, 400)
eq("cheaper than everybody now", At(3).pos, "best")
eq("the lowest offer is at my price: I am the lowest", At(2).pos, "best")
eq("the price list follows at once", ns.LookupPrice(ns.RealmRecord(), 301, time()), 400)
eq("the price of the last complete scan is kept apart", ns.ScanPrice(ns.RealmRecord(), 301, time()), 500)
eq("nothing left to ask", #ns.check.queue, 0)
eq("no request of one item needed", Calls("SendSearchQuery"), 0)

-- ------------------------------------------------------------ two auctions of mine for one item: the lowest is mine
Visit({ Own(1, A, 500), Own(2, A, 650) }, { [301] = { price = 500, qty = 1 } })
eq("a single item is asked on its own", Calls("SendSearchQuery"), 1)
eq("no request of several items", Calls("SearchForItemKeys"), 0)
Offers(A, { Offer(1, 500, true), Offer(9, 600), Offer(2, 650, true) })
eq("not undercut by my own auction", At(1).pos, "best")
eq("undercut by the first offer of another player", At(2).pos, "under")
eq("the price shown is the one of the other player", At(2).low, 600)
FAKE.now = FAKE.now + 5
-- cancelling one of them reads the item again
truthy("cancel accepted", (ns.CancelOwned(1) == nil) and ns.sell.cancelling)
eq("the cancel left at once", Calls("CancelAuction"), 1)
FAKE.fire("AUCTION_CANCELED", 1)
eq("the auction is gone", #ns.CharState().owned, 1)
eq("its price is not taken for an offer of another player", At(2).pos, nil)
truthy("and the item is read again", At(2).checking)
while #ns.check.queue > 0 and Calls("SendSearchQuery") < 2 and FAKE.runTimer() do end
eq("asked again", Calls("SendSearchQuery"), 2)
Offers(A, { Offer(9, 600), Offer(2, 650, true) })
eq("position after the cancel", At(2).pos, "under")

-- ------------------------------------------------------------ variants of an item have their own price
local V1, V2 = Key(303, 20, 5), Key(303, 20, 6)
Visit({ Own(1, V1, 1000), Own(2, V2, 1000) }, { [303] = { price = 200, qty = 2 } })
Rows({ Row(V1, 900), Row(V2, 1000), })
eq("variant undercut", At(1).pos, "under")
eq("the other variant is not", At(2).pos, "best")

-- ------------------------------------------------------------ no answer to the request of several items
Visit({ Own(1, A, 500), Own(2, B, 700) }, {})
eq("asked together", Calls("SearchForItemKeys"), 1)
FAKE.runAllTimers(8)
FAKE.runTimer(0.1)
eq("then one by one", Calls("SendSearchQuery"), 1)
truthy("searches are free again", not ns.CheckBusy())
Offers(FAKE.calls.lastSearchKey, { Offer(7, 450), Offer(1, 500, true) })
FAKE.runTimer(0.1)
eq("the next one follows", Calls("SendSearchQuery"), 2)
Offers(FAKE.calls.lastSearchKey, { Offer(2, 700, true) })
eq("first item", At(1).pos, "under")
eq("second item, nobody else sells it", At(2).pos, "best")
eq("several items are not asked together again", Calls("SearchForItemKeys"), 1)

-- ------------------------------------------------------------ an auction house that never answers
Visit({ Own(1, A, 500) }, {})
FAKE.runAllTimers(8); FAKE.runTimer(0.1); FAKE.runAllTimers(8)
eq("asked twice", Calls("SendSearchQuery"), 2)
truthy("then said on the row", At(1).failed)
eq("and never shown as checked", At(1).pos, nil)
eq("the check is over", ns.CheckProgress(), nil)

-- ------------------------------------------------------------ the player first
Visit({ Own(1, A, 500), Own(2, B, 700) }, {})
ns.shop.listing = { key = A }                  -- the player opens an item
Rows({ Row(A, 500) })                          -- no row for the second item
FAKE.runAllTimers(0.1)
local sent = Calls("SendSearchQuery")
FAKE.runTimer(0.25)
eq("no request while the player waits for one", Calls("SendSearchQuery"), sent)
ns.shop.listing = nil
FAKE.ready = false
FAKE.runTimer(0.25)
eq("no request while the auction house is busy", Calls("SendSearchQuery"), sent)
FAKE.ready = true
page = "buy"
FAKE.runTimer(0.25)
eq("no request from another page", Calls("SendSearchQuery"), sent)
C_AuctionHouse.SendBrowseQuery({ searchString = "y" })
eq("still to read", #ns.check.queue, 1)
Rows({ Row(B, 650) })
eq("a search of the player settles it too", #ns.check.queue, 0)
eq("with its position", At(2).pos, "under")
FAKE.now = FAKE.now + 5
ns.CheckPrices(0)
page = "mine"
ns.CheckPrices(60)
eq("it goes on when the page is shown again", Calls("SearchForItemKeys"), 2)

-- ------------------------------------------------------------ closing the auction house
FAKE.fire("AUCTION_HOUSE_CLOSED")
eq("the queue is emptied", #ns.check.queue, 0)
sent = Calls("SendSearchQuery") + Calls("SearchForItemKeys")
for _ = 1, 20 do FAKE.runTimer() end
eq("nothing is sent afterwards", Calls("SendSearchQuery") + Calls("SearchForItemKeys"), sent)

-- ------------------------------------------------------------ a search of the player keeps every price right
Visit({}, { [301] = { price = 500, qty = 1 }, [302] = { price = 300, qty = 1 } })
C_AuctionHouse.SendBrowseQuery({ searchString = "x" })
Rows({ Row(A, 350) })
eq("price of the item found", ns.LookupPrice(ns.RealmRecord(), 301, time()), 350)
eq("the items not found keep theirs", ns.LookupPrice(ns.RealmRecord(), 302, time()), 300)
Rows({ Row(A, 999) })                          -- a row of an old search changed: nothing was asked
eq("an old search does not come back", ns.LookupPrice(ns.RealmRecord(), 301, time()), 350)
FAKE.listingsFull = false                      -- a part of the offers, sorted by something else
C_AuctionHouse.SendSearchQuery(A, { { sortOrder = 0, reverseSort = false } }, true)
Offers(A, { Offer(8, 800) })
eq("a part of the offers in another order is not a price", ns.LookupPrice(ns.RealmRecord(), 301, time()), 350)
FAKE.commodityRows[100] = { { unitPrice = 42, quantity = 10, numOwnerItems = 0 }, { unitPrice = 60, quantity = 5, numOwnerItems = 0 } }
FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
eq("offers of a commodity", ns.LookupPrice(ns.RealmRecord(), 100, time()), 42)

-- ------------------------------------------------------------ about 100 searches a minute
FAKE.clock = FAKE.clock + 1000
eq("nothing to wait for", ns.OfferSearchWait(), 0)
for _ = 1, 90 do C_AuctionHouse.SendSearchQuery(A, {}, true) end
truthy("the check waits, the clicks do not", ns.OfferSearchWait() > 0)
FAKE.clock = FAKE.clock + 60
eq("a minute later", ns.OfferSearchWait(), 0)

local lines = {}
ns.DiagnosePrices(function(l) lines[#lines + 1] = l end)
eq("diagnostic lines", #lines, 3)
for i = errorsBefore + 1, #(FreeAuctionDB.errors or {}) do error("FAIL: " .. tostring(FreeAuctionDB.errors[i].err), 0) end
print(("test_prices: %d checks"):format(passed))
