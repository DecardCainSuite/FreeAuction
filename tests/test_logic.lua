-- Checks for Logic.lua. Run through tests/run_tests.py (global `ns` is the addon table).

local passed = 0
local function check(name, cond)
    if not cond then error("FAIL: " .. name, 0) end
    passed = passed + 1
end
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end

local NOW = 1800000000

-- ---------------------------------------------------------- summaries and scan record
eq("summary: ok", select(2, ns.SummaryPrice({ itemKey = { itemID = 19019 }, minPrice = 500, totalQuantity = 3 })), 500)
eq("summary: no price", ns.SummaryPrice({ itemKey = { itemID = 1 }, minPrice = 0 }), nil)
eq("summary: nil price", ns.SummaryPrice({ itemKey = { itemID = 1 } }), nil)
eq("summary: no key", ns.SummaryPrice({ minPrice = 10 }), nil)

local entries = {
    { entry = { itemKey = { itemID = 100 }, minPrice = 300, totalQuantity = 2 }, commodity = true },
    { entry = { itemKey = { itemID = 100 }, minPrice = 250, totalQuantity = 5 }, commodity = true },   -- lower price wins
    { entry = { itemKey = { itemID = 200 }, minPrice = 0, totalQuantity = 9 }, commodity = false },    -- no price
    { entry = { itemKey = { itemID = 300 }, minPrice = 9000, totalQuantity = 1 }, commodity = false },
}
local rec, noPrice = ns.BuildPriceRecord(entries, NOW, false)
eq("record: lowest price per item", rec.items[100].price, 250)
eq("record: quantity kept with lowest", rec.items[100].qty, 5)
eq("record: commodity flag", rec.items[100].commodity, true)
eq("record: item without price skipped", rec.items[200], nil)
eq("record: count of priced items", rec.count, 2)
eq("record: entries without price", noPrice, 1)
eq("record: not partial", rec.partial, false)
local partialRec = ns.BuildPriceRecord(entries, NOW, true)
eq("record: partial flag", partialRec.partial, true)
eq("record: item remembers its scan partial", partialRec.items[100].partial, true)
eq("record: item time", rec.items[100].t, NOW)

-- merge: a complete scan replaces the record, a partial one only updates what it reached
local old = ns.MergePriceRecord(nil, rec)
eq("merge: first complete scan stored", old.scanAt, NOW)
local later = ns.BuildPriceRecord({ { entry = { itemKey = { itemID = 300 }, minPrice = 800, totalQuantity = 1 } } }, NOW + 100, false)
local replaced = ns.MergePriceRecord(old, later)
eq("merge: complete scan drops unlisted items", replaced.items[100], nil)
eq("merge: complete scan updates scan time", replaced.scanAt, NOW + 100)
local interrupted = ns.BuildPriceRecord({ { entry = { itemKey = { itemID = 300 }, minPrice = 700, totalQuantity = 1 } } }, NOW + 200, true)
local merged = ns.MergePriceRecord(replaced, interrupted)
eq("merge: partial does not bring back dropped items", merged.items[100], nil)
eq("merge: partial updates reached item", merged.items[300].price, 700)
eq("merge: the price of an item reached is a current one", merged.items[300].partial, false)
eq("merge: complete scan time kept", merged.scanAt, NOW + 100)
eq("merge: partial time recorded", merged.partialAt, NOW + 200)
local empty = ns.BuildPriceRecord({}, NOW + 300, true)
local kept = ns.MergePriceRecord(merged, empty)
eq("merge: empty partial keeps prices", kept.items[300].price, 700)

-- ---------------------------------------------------------- lookup and age
local price, age, commodity, partial = ns.LookupPrice(rec, 100, NOW + 7200)
eq("lookup: price", price, 250)
eq("lookup: age seconds", age, 7200)
eq("lookup: commodity", commodity, true)
eq("lookup: unknown item", ns.LookupPrice(rec, 999, NOW), nil)
eq("lookup: nil record", ns.LookupPrice(nil, 100, NOW), nil)

eq("age: under a minute", ns.FormatAge(30), "less than a minute ago")
eq("age: minutes", ns.FormatAge(600), "10 min ago")
eq("age: two hours", ns.FormatAge(7300), "2 h ago")
eq("age: days", ns.FormatAge(3 * 86400 + 5), "3 d ago")
eq("age: unknown", ns.FormatAge(nil), "unknown date")
eq("age: negative", ns.FormatAge(-5), "unknown date")

-- ---------------------------------------------------------- low-price guard
eq("threshold: 79 under 80 %", ns.BelowThreshold(79, 100, 80), true)
eq("threshold: 80 is not under 80 %", ns.BelowThreshold(80, 100, 80), false)
eq("threshold: 120 is fine", ns.BelowThreshold(120, 100, 80), false)
eq("threshold: disabled at 0", ns.BelowThreshold(1, 100, 0), false)
eq("threshold: no reference", ns.BelowThreshold(1, nil, 80), false)
eq("threshold: no posted price", ns.BelowThreshold(0, 100, 80), false)

eq("unit: commodity posted per unit", ns.PostUnitPrice({ commodity = true, buyout = 400, quantity = 4 }), 400)
eq("unit: single item", ns.PostUnitPrice({ commodity = false, buyout = 5000, quantity = 1 }), 5000)
eq("unit: item stack not guarded", ns.PostUnitPrice({ commodity = false, buyout = 5000, quantity = 5 }), nil)
eq("unit: bid only item", ns.PostUnitPrice({ commodity = false, bid = 700, quantity = 1 }), 700)
eq("unit: no price", ns.PostUnitPrice({ commodity = true, quantity = 2 }), nil)

-- guard end to end: a commodity posted at 70 % of the scanned minimum
local guardUnit = ns.PostUnitPrice({ commodity = true, buyout = 175, quantity = 1 })
eq("guard: 175 under 80 % of 250", ns.BelowThreshold(guardUnit, price, 80), true)

-- ---------------------------------------------------------- postings and sales
local state = {}
ns.AddPending(state, { itemID = 100, name = "Test Item", quantity = 2, buyout = 600, commodity = true, time = NOW }, NOW)
ns.AddPending(state, { itemID = 300, name = "Other", quantity = 1, buyout = 9000, commodity = false, time = NOW }, NOW)
eq("pending: two waiting", #state.pending, 2)

local first = ns.OnAuctionCreated(state, 5001)
eq("created: FIFO, first posting", first.itemID, 100)
eq("created: auction id stored", first.auctionID, 5001)
eq("created: one left", #state.pending, 1)
eq("created: unknown when nothing pending", ns.OnAuctionCreated({ pending = {} }, 9) , nil)

eq("sold: unknown auction", ns.OnAuctionSold(state, 42, NOW), nil)
local sale = ns.OnAuctionSold(state, 5001, NOW + 60)
check("sold: sale recorded", sale ~= nil)
eq("sold: commodity total = unit * qty", sale.total, 600 * 2)
eq("sold: unit price", sale.unitPrice, 600)
eq("sold: name kept", sale.name, "Test Item")
eq("sold: sale stored", #state.sales, 1)
eq("sold: auction removed", state.auctions["5001"], nil)

ns.OnAuctionCreated(state, 5002)                  -- the single item posting
local itemSale = ns.OnAuctionSold(state, 5002, NOW + 120)
eq("sold: item total = buyout", itemSale.total, 9000)

ns.AddPending(state, { itemID = 7, name = "Bid only", quantity = 1, bid = 350, commodity = false, time = NOW }, NOW)
ns.OnAuctionCreated(state, 5003)
eq("sold: bid when no buyout", ns.OnAuctionSold(state, 5003, NOW).total, 350)

ns.AddPending(state, { itemID = 8, name = "Expired", quantity = 1, buyout = 10, time = NOW }, NOW)
ns.OnAuctionCreated(state, 5004)
eq("gone: cancelled removes posting", ns.OnAuctionGone(state, 5004).itemID, 8)
eq("gone: no sale recorded", #state.sales, 3)

-- stale pending postings are dropped
local stale = {}
ns.AddPending(stale, { itemID = 1, time = NOW - ns.PENDING_TTL - 10 }, NOW)
ns.AddPending(stale, { itemID = 2, time = NOW }, NOW)
eq("pending: stale dropped", #stale.pending, 1)
eq("pending: fresh kept", stale.pending[1].itemID, 2)

-- ---------------------------------------------------------- totals per day
local function dayOf(t) return os.date("!%Y-%m-%d", t) end
local sales = {
    { time = NOW, total = 100 },
    { time = NOW + 60, total = 50 },
    { time = NOW - ns.DAY, total = 20 },
}
local days = ns.DayTotals(sales, dayOf)
eq("days: two days", #days, 2)
eq("days: most recent first", days[1].day, dayOf(NOW))
eq("days: total of the day", days[1].total, 150)
eq("days: count of the day", days[1].count, 2)
eq("days: previous day", days[2].total, 20)

local total, count = ns.SalesTotal(sales)
eq("totals: all", total, 170)
eq("totals: count", count, 3)
eq("totals: since", (ns.SalesTotal(sales, NOW)), 150)

-- ---------------------------------------------------------- purchases and won bids
local pst = {}
eq("bid: nothing without info", ns.OnBidPlaced(pst, 1, nil, 100, NOW), nil)
ns.OnBidPlaced(pst, 7001, { itemID = 100, name = "Bid item", quantity = 2 }, 500, NOW)
check("bid: stored by auction", pst.bids["7001"] ~= nil)
eq("bid: won records the bid amount", ns.OnBidWon(pst, 7001, NOW + 30).total, 500)
eq("bid: won kind", pst.purchases[1].kind, "won")
eq("bid: won unit price", pst.purchases[1].unitPrice, 250)
eq("bid: taken once", ns.OnBidWon(pst, 7001, NOW + 40), nil)
eq("bid: removed after the outcome", pst.bids["7001"], nil)

ns.OnBidPlaced(pst, 7002, { itemID = 101, name = "Buyout", quantity = 1 }, 900, NOW)
local bought = ns.OnItemBought(pst, 7002, NOW + 60)
eq("buy: total is the buyout", bought.total, 900)
eq("buy: kind", bought.kind, "purchase")
eq("buy: unknown auction ignored", ns.OnItemBought(pst, 9999, NOW), nil)
eq("buy: two purchases stored", #pst.purchases, 2)

eq("commodity cost: skips own units", (ns.CommodityCost({
    { unitPrice = 50, quantity = 10, numOwnerItems = 2 },
    { unitPrice = 60, quantity = 5, numOwnerItems = 0 } }, 10)), 520)
local cost, got = ns.CommodityCost({ { unitPrice = 50, quantity = 3, numOwnerItems = 0 } }, 5)
eq("commodity cost: partial cost", cost, 150)
eq("commodity cost: partial units", got, 3)
eq("commodity cost: no rows", (ns.CommodityCost(nil, 4)), 0)

local cp = ns.OnCommodityBought(pst, 100, "Stack", 10, 520, false, NOW + 90)
eq("commodity bought: unit price", cp.unitPrice, 52)
check("commodity bought: flagged", cp.commodity == true and cp.partial == false)

local dayTotals = ns.DayTotals(pst.purchases, dayOf)
eq("purchases: totals per day", dayTotals[1].total, 1920)
eq("purchases: count per day", dayTotals[1].count, 3)

io.write(("test_logic: %d checks\n"):format(passed))
