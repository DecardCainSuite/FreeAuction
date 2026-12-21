-- Scenarios through the event handlers of Scan, Sales and Guard, with tests/fake_client.lua.
-- Run through tests/run_tests.py, after the addon files are loaded.

local passed = 0
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end

-- login: ADDON_LOADED then PLAYER_LOGIN, as the game sends them
FAKE.fire("ADDON_LOADED", "FreeAuction")
FAKE.fire("PLAYER_LOGIN")
eq("db created", type(FreeAuctionDB), "table")
eq("character record", type(ns.CharState()), "table")

-- ---------------------------------------------------------- scan: full, with a second page
FAKE.printed = {}
ns.StartScan()                                    -- refused: auction house closed
eq("no scan without the house open", #FAKE.sent, 0)
eq("refusal printed", FAKE.printed[1]:find("ouvre l'hôtel des ventes") ~= nil, true)

FAKE.fire("AUCTION_HOUSE_SHOW")
eq("house open", ns.ahOpen, true)
ns.StartScan()
eq("first query sent", #FAKE.sent, 1)
eq("query is a browse with no text", FAKE.sent[1].searchString, "")
eq("scanning", ns.scanning, true)

FAKE.ahList = {
    { itemKey = { itemID = 100 }, minPrice = 250, totalQuantity = 4 },   -- commodity
    { itemKey = { itemID = 200 }, minPrice = 0, totalQuantity = 1 },     -- no price
}
FAKE.ahFull = false
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
eq("waiting for the next page", ns.scanning, true)
eq("next page after the delay", FAKE.runTimer(0.5), true)
eq("next page requested", FAKE.more, 1)

FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { { itemKey = { itemID = 300 }, minPrice = 900, totalQuantity = 1 } })
FAKE.ahFull = true
FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {})
eq("scan finished", ns.scanning, false)
local rec = ns.RealmRecord("Test")
eq("record stored", rec ~= nil, true)
eq("record complete: scan time", rec.scanAt, FAKE.now)
eq("record complete: no partial scan", rec.partialAt, nil)
eq("priced items", rec.count, 2)
eq("item 100 price", rec.items[100].price, 250)
eq("item 100 is a commodity", rec.items[100].commodity, true)
eq("item 300 price", rec.items[300].price, 900)
eq("item without price left out", rec.items[200], nil)
eq("summary printed", FAKE.printed[#FAKE.printed]:find("terminé") ~= nil, true)

-- ---------------------------------------------------------- scan: a failed query is partial
local NOW_FULL = FAKE.now
FAKE.now = FAKE.now + 600
ns.StartScan()
FAKE.fire("AUCTION_HOUSE_BROWSE_FAILURE")
eq("failed scan stopped", ns.scanning, false)
rec = ns.RealmRecord("Test")
eq("failed scan recorded as partial", rec.partialAt, FAKE.now)
eq("failed scan keeps the complete scan time", rec.scanAt, NOW_FULL)
eq("failed scan keeps the prices it did not reach", rec.items[100].price, 250)

-- ---------------------------------------------------------- scan: no answer from the game
ns.StartScan()
eq("scanning before the watchdog", ns.scanning, true)
FAKE.runAllTimers(90)
eq("watchdog stops the scan", ns.scanning, false)
eq("watchdog recorded as partial", ns.RealmRecord("Test").partialAt, FAKE.now)

-- ---------------------------------------------------------- posting, warning, sale
FAKE.printed = {}
-- a commodity posted at 175 for one unit of item 100 (scanned lowest 250 at the earlier scan)
FAKE.now = FAKE.now + 60
C_AuctionHouse.PostCommodity({ link = "item:100" }, 1, 2, 175)
local warned = false
for _, line in ipairs(FAKE.printed) do
    if line:find("Avertissement", 1, true) then warned = true end
end
eq("low price warned", warned, true)

FAKE.printed = {}
-- a posting above the threshold is not warned
C_AuctionHouse.PostCommodity({ link = "item:100" }, 1, 2, 240)
eq("no warning above threshold", #FAKE.printed, 0)

-- the game announces the auctions (the first posting is the 175 one; the 240 one is second)
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 5001)
FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 5002)

FAKE.printed = {}
FAKE.fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", Enum.AuctionHouseNotification.AuctionSold, nil, 5001)
local sales = ns.CharState().sales
eq("one sale", #sales, 1)
eq("sale total is unit x quantity", sales[1].total, 175 * 2)
eq("sale name from the item", sales[1].name, "Item 100")
eq("sale printed", FAKE.printed[1]:find("Vente") ~= nil, true)

-- a cancelled auction leaves no sale
FAKE.fire("AUCTION_CANCELED", 5002)
FAKE.fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", Enum.AuctionHouseNotification.AuctionSold, nil, 5002)
eq("cancelled auction is not a sale", #ns.CharState().sales, 1)

-- sale of an unknown auction is ignored
FAKE.fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", Enum.AuctionHouseNotification.AuctionSold, nil, 9999)
eq("unknown auction ignored", #ns.CharState().sales, 1)

-- ---------------------------------------------------------- guard can be switched off
ns.P().guard = false
FAKE.printed = {}
C_AuctionHouse.PostCommodity({ link = "item:100" }, 1, 2, 10)
eq("guard off: no warning", #FAKE.printed, 0)
ns.P().guard = true

-- ---------------------------------------------------------- house closed
FAKE.fire("AUCTION_HOUSE_CLOSED")
eq("house closed", ns.ahOpen, false)

eq("no error logged by the event handlers", FreeAuctionDB.errors, nil)

io.write(("test_client: %d checks\n"):format(passed))
