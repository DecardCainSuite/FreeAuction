-- Replays the three flows (buy, sell, my auctions) through the game's events, with the strict fake
-- client (tests/fake_client.lua). Every wait is checked against its timeout and its message.
-- Run through tests/run_tests.py, after the addon files are loaded.

local passed = 0
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end
local function truthy(name, v) eq(name, v and true or false, true) end

FAKE.sent = {}
FAKE.ahFull = true          -- one page unless a check says otherwise
FAKE.calls = {}
FAKE.fire("ADDON_LOADED", "FreeAuction")
FAKE.fire("PLAYER_LOGIN")
FAKE.fire("AUCTION_HOUSE_SHOW")
ns.ahOpen = true

-- ============================================================ BUY
-- a stackable item with a price, and an equipment row whose summary has no price (minPrice 0)
FAKE.ahList = {
    { itemKey = { itemID = 2589, itemLevel = 0, itemSuffix = 0 }, minPrice = 1500, totalQuantity = 200 },
    { itemKey = { itemID = 19019, itemLevel = 60, itemSuffix = 0 }, minPrice = 0, totalQuantity = 1 },
    { itemKey = { itemID = 555 }, minPrice = 4000, totalQuantity = 3 },
}
local got, gotMsg
ns.SearchFor("linen", function(ok, msg) got, gotMsg = ok, msg end)
eq("buy: one browse query sent", #FAKE.sent, 1)
eq("buy: query carries the text", FAKE.sent[1].searchString, "linen")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("buy: search answered", got, true)
eq("buy: every browse row kept", #ns.shop.results, 3)
local byID = {}
for _, r in ipairs(ns.shop.results) do byID[r.itemID] = r end
eq("buy: stackable row price", byID[2589].price, 1500)
eq("buy: stackable row quantity", byID[2589].qty, 200)
eq("buy: equipment row without price kept", byID[19019].price, 0)
eq("buy: equipment row needs listings", byID[19019].commodity, false)

-- search timeout: no answer from the game
got, gotMsg = nil, nil
FAKE.printed = {}
ns.SearchFor("nothing", function(ok, msg) got, gotMsg = ok, msg end)
FAKE.runAllTimers(10)
eq("buy: search timeout reported", got, false)
truthy("buy: timeout message is clear", gotMsg:find("No answer", 1, true) ~= nil)
-- the button is free again after a timeout
got = nil
ns.SearchFor("again", function(ok) got = ok end)
truthy("buy: a new search is accepted after a timeout", got == nil)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("buy: second search answered", got, true)

-- filters: what goes to the game, what is applied to the answer
FAKE.sent = {}
local listNow = FAKE.ahList
ns.SearchFor(";Armor/Cloth;;;10;20;;;0.01;0.2;2", function(ok) got = ok end)
local q = FAKE.sent[1]
eq("filters: empty name sent as an empty text", q.searchString, "")
eq("filters: level sent to the game", q.minLevel .. "-" .. q.maxLevel, "10-20")
eq("filters: rarity sent to the game", q.filters[1], Enum.AuctionHouseFilter.UncommonQuality)
eq("filters: category sent to the game", q.itemClassFilters, AuctionCategories[2].subCategories[1].filters)
FAKE.ahList = { { itemKey = { itemID = 1 }, minPrice = 99, totalQuantity = 1 }, { itemKey = { itemID = 2 }, minPrice = 100, totalQuantity = 1 },
                { itemKey = { itemID = 3 }, minPrice = 2001, totalQuantity = 1 } }
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("filters: price applied to the answer", #ns.ShopRows(), 1)
eq("filters: the right row stays", ns.ShopRows()[1].itemID, 2)

FAKE.sent, got, gotMsg = {}, nil, nil
ns.SearchFor(";No such thing", function(ok, msg) got, gotMsg = ok, msg end)
eq("filters: unknown category refused", got, false)
eq("filters: and nothing sent", #FAKE.sent, 0)
ns.SearchFor(";Armor;;;20;10", function(ok, msg) got, gotMsg = ok, msg end)
truthy("filters: wrong range refused", gotMsg:find("minimum", 1, true))

-- several pages: all read before the answer; the wait starts again at each page
FAKE.ahFull, FAKE.more, got = false, 0, nil
ns.SearchFor("cloth", function(ok) got = ok end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("pages: the second one is asked", FAKE.more, 1)
eq("pages: not finished yet", got, nil)
eq("pages: no scan meanwhile", ns.StartScan(), false)
FAKE.ahFull = true
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { { itemKey = { itemID = 4 }, minPrice = 5, totalQuantity = 1 } })
eq("pages: finished", got, true)
eq("pages: rows of both pages", #ns.ShopRows(), 4)
FAKE.ahFull, got = false, nil
ns.SearchFor("cloth", function(ok) got = ok end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
FAKE.runAllTimers(10)
eq("pages: a page without answer shows what was read", got and #ns.ShopRows(), 3)
eq("pages: and says it is partial", ns.shop.capped, true)
FAKE.more, got = 0, nil
ns.SearchFor("cloth", function(ok) got = ok end)
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
for i = 1, 40 do FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {}) end
eq("pages: a wide search stops", FAKE.more, 19)
FAKE.ahFull, got = true, nil

-- a name the game gives late: the row waits, then appears
local keyInfo = C_AuctionHouse.GetItemKeyInfo
C_AuctionHouse.GetItemKeyInfo = function() return nil end
ns.SearchFor('"Late Item"', function(ok) got = ok end)
eq("exact: quotes are not sent", FAKE.sent[#FAKE.sent].searchString, "Late Item")
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("exact: rows without a name wait", select(2, ns.ShopRows()), 3)
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = true, itemName = key.itemID == 2 and "Late item" or "Late Item of Fire" } end
eq("exact: only the same name is kept", #ns.ShopRows(), 1)
eq("exact: its kind is known too", ns.ShopRows()[1].commodity, true)
C_AuctionHouse.GetItemKeyInfo = keyInfo
FAKE.ahList = listNow

-- ============================================================ SELL
FAKE.bagItem = { link = "item:100", count = 5, commodity = true }
local sold, soldMsg
ns.PostDraft({ itemID = 100, hours = 2, qty = 2, price = "2s" }, function(ok, msg, id) sold, soldMsg = ok, msg end)
eq("sell: PostItem/PostCommodity called once", (FAKE.calls.PostCommodity or 0) + (FAKE.calls.PostItem or 0), 1)
eq("sell: game answer waited for", sold, nil)
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 7777)
eq("sell: posting confirmed", sold, true)
truthy("sell: confirmation names the item", soldMsg:find("posted", 1, true) ~= nil)

-- the game refuses
FAKE.bagItem = { link = "item:100", count = 5, commodity = true }
sold, soldMsg = nil, nil
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) sold, soldMsg = ok, msg end)
FAKE.fire("UI_ERROR_MESSAGE", 2, "Not enough room")
eq("sell: refusal reported", sold, false)
truthy("sell: refusal text shown", soldMsg:find("Not enough room", 1, true) ~= nil)

-- the game never answers: timeout with a warning not to post twice
sold, soldMsg = nil, nil
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) sold, soldMsg = ok, msg end)
FAKE.runAllTimers(10)
FAKE.runAllTimers(12)     -- My auctions had no answer for the check: reported
eq("sell: timeout reported", sold, false)
truthy("sell: timeout tells to check my auctions", soldMsg:find("My auctions", 1, true) ~= nil)

-- protected calls: never sent later from a timer, and a call the game blocks is said at once
local posts = FAKE.calls.PostCommodity
FAKE.ready = false
sold, soldMsg = nil, nil
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) sold, soldMsg = ok, msg end)
eq("sell: busy, refused at once", sold, false)
FAKE.ready = nil
FAKE.runAllTimers(0.5)
eq("sell: and not sent later", FAKE.calls.PostCommodity, posts)
local post = C_AuctionHouse.PostCommodity
C_AuctionHouse.PostCommodity = function() FAKE.fire("ADDON_ACTION_FORBIDDEN", "FreeAuction", "UNKNOWN()") end
sold, soldMsg = nil, nil
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) sold, soldMsg = ok, msg end)
eq("sell: blocked, said at once", sold, false)
truthy("sell: and nothing waits", soldMsg:find("blocked", 1, true) ~= nil and ns.sell.waiting == nil)
C_AuctionHouse.PostCommodity = post

-- an item that left the bag
FAKE.bagItem = nil
sold, soldMsg = nil, nil
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) sold, soldMsg = ok, msg end)
eq("sell: missing item refused", sold, false)

-- ============================================================ MY AUCTIONS
FAKE.owned = {
    { auctionID = 9001, itemKey = { itemID = 100 }, quantity = 1, buyoutAmount = 900, timeLeftSeconds = 3600 },
    { auctionID = 9002, itemKey = { itemID = 101 }, quantity = 4, buyoutAmount = 300, timeLeftSeconds = 60 },
}
local before = FAKE.calls.QueryOwnedAuctions or 0
FAKE.printed = {}
ns.RefreshOwned()
eq("mine: owned query sent", (FAKE.calls.QueryOwnedAuctions or 0) - before, 1)
eq("mine: one owner sort, as Auctionator", #FAKE.calls.ownedSorts, 1)
FAKE.fire("OWNED_AUCTIONS_UPDATED")
eq("mine: two auctions read", #ns.CharState().owned, 2)
eq("mine: buyout read", ns.CharState().owned[1].buyout, 900)

-- no answer: the timeout reports it, the wait ends
FAKE.printed = {}
ns.RefreshOwned()
FAKE.runAllTimers(10)
truthy("mine: timeout reported", FAKE.printed[#FAKE.printed] and FAKE.printed[#FAKE.printed]:find("No answer", 1, true) ~= nil)

-- cancel: the game confirms with AUCTION_CANCELED, the item comes back by mail
local cancelled, cancelMsg
ns.CancelOwned(9001, function(ok, msg) cancelled, cancelMsg = ok, msg end)
eq("cancel: CancelAuction called", FAKE.calls.CancelAuction, 1)
FAKE.fire("AUCTION_CANCELED", 9001)
eq("cancel: answered", cancelled, true)
truthy("cancel: says how the item comes back", cancelMsg:find("by mail", 1, true) ~= nil)

-- cancel refused by the game: the error is shown, nothing waits
FAKE.owned = { { auctionID = 9003, itemKey = { itemID = 102 }, quantity = 1, buyoutAmount = 50, timeLeftSeconds = 60 } }
FAKE.fire("OWNED_AUCTIONS_UPDATED")
FAKE.cancelFails = "Auction is not cancellable"
cancelled, cancelMsg = nil, nil
ns.CancelOwned(9003, function(ok, msg) cancelled, cancelMsg = ok, msg end)
eq("cancel refused: reported", cancelled, false)
truthy("cancel refused: game text shown", cancelMsg:find("not cancellable", 1, true) ~= nil)
FAKE.cancelFails = nil

-- ============================================================ no error on any page
-- the expected refusals and timeouts are logged as failures; a Lua error (a call the client lacks) is not
local luaErrors = 0
for _, e in ipairs(FreeAuctionDB.errors or {}) do
    if tostring(e.err):find("attempt to", 1, true) or tostring(e.err):find("page ", 1, true) then luaErrors = luaErrors + 1 end
end
eq("flows: no Lua error recorded", luaErrors, 0)
print(("test_flows: %d checks"):format(passed))

-- SELL, no creation event (commodities often send none): the timeout reads My auctions, and a new
-- listing of the item confirms the posting
FAKE.owned = {}
FAKE.bagItem = { link = "item:100", count = 5, commodity = true }
local seen, seenMsg
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) seen, seenMsg = ok, msg end)
FAKE.runAllTimers(10)
eq("sell: still waiting after the timeout, while My auctions is read", seen, nil)
FAKE.owned = { { auctionID = 8888, itemKey = { itemID = 100 }, quantity = 1 } }
FAKE.fire("OWNED_AUCTIONS_UPDATED")
eq("sell: confirmed by a new listing in My auctions", seen, true)
truthy("sell: confirmation names the item", seenMsg and seenMsg:find("posted", 1, true) ~= nil)

-- and without a new listing, it is reported as not confirmed
FAKE.owned = {}
seen, seenMsg = nil, nil
ns.PostDraft({ itemID = 100, hours = 2, qty = 1, price = "2s" }, function(ok, msg) seen, seenMsg = ok, msg end)
FAKE.runAllTimers(10)
FAKE.fire("OWNED_AUCTIONS_UPDATED")
FAKE.runAllTimers(12)
eq("sell: no listing, reported as failed", seen, false)
