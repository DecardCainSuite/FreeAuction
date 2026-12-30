-- Checks for the v0.2 pure logic (prices, undercut, deposit, shopping lists, log).
-- Run through tests/run_tests.py (global `ns` is the addon table).

local passed = 0
local function check(name, cond)
    if not cond then error("FAIL: " .. name, 0) end
    passed = passed + 1
end
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end

-- ---------------------------------------------------------- durations
check("duration 2 h allowed", ns.ValidDuration(2))
check("duration 8 h allowed", ns.ValidDuration(8))
check("the game gets the rank of the duration", ns.DurationIndex(2) == 1 and ns.DurationIndex(8) == 2 and ns.DurationIndex(24) == 3)
check("other durations have no rank", ns.DurationIndex(1) == nil and ns.DurationIndex(48) == nil)
check("duration 24 h allowed", ns.ValidDuration(24))
check("duration 12 h refused on Forever", not ns.ValidDuration(12))
check("duration nil refused", not ns.ValidDuration(nil))

-- ---------------------------------------------------------- price typed by the player
eq("price: plain number", ns.ParsePrice("250"), 250)
eq("price: spaces are the caller's job, number ok", ns.ParsePrice("1000"), 1000)
local p, why = ns.ParsePrice("abc")
eq("price: text refused", p, nil)
check("price: text reason given", why ~= nil and why:find("number") ~= nil)
p, why = ns.ParsePrice("1.5")
eq("price: fraction refused", p, nil)
check("price: fraction reason", why ~= nil)
p, why = ns.ParsePrice("0")
eq("price: zero refused", p, nil)
check("price: zero reason", why ~= nil and why:find("1 copper") ~= nil)
p, why = ns.ParsePrice("99999999999")
eq("price: above max refused", p, nil)
check("price: above max reason", why ~= nil)
eq("price: max accepted", ns.ParsePrice(tostring(ns.MAX_PRICE)), ns.MAX_PRICE)
eq("price: nil refused", ns.ParsePrice(nil), nil)

-- ---------------------------------------------------------- searches with filters
local f = ns.ParseTerm("Linen Cloth")
eq("term: plain name", f.name, "Linen Cloth")
eq("term: plain name has no filter", ns.FilterCount(f), 0)
eq("term: plain name written back as it was", ns.MakeTerm(f), "Linen Cloth")
local full = { name = "Sword", exact = true, category = "Weapons/One-Handed", minIlvl = 10, maxIlvl = 20, minLevel = 5, maxLevel = 15,
               minPrice = 39, maxPrice = 12345, quality = 0, quantity = 7 }
local text = ns.MakeTerm(full)
eq("term: Auctionator's order of fields", text, '"Sword";Weapons/One-Handed;10;20;5;15;;;0.0039;1.2345;0;;;7')
local back = ns.ParseTerm(text)
for k, v in pairs(full) do eq("term: " .. k .. " read back", back[k], v) end
eq("term: six filters, the quantity is not one", ns.FilterCount(back), 6)
eq("term: a text written by Auctionator", ns.ParseTerm(";Armor;0;0;0;0;0;0;0;5;2;;;0").maxPrice, 50000)
eq("term: its zeros are not filters", ns.FilterCount(ns.ParseTerm(";Armor;0;0;0;0;0;0;0;5;2;;;0")), 3)
eq("term: nothing at all", ns.MakeTerm({}), "")
local name, words = ns.TermLabel(";Armor;;;10;20")
eq("term: label without a name", name, "Any item")
eq("term: filters in words", words, "Armor, level 10-20")
check("filter: minimum above maximum refused", ns.FilterProblem({ minLevel = 20, maxLevel = 10 }) ~= nil)
eq("filter: a normal range", ns.FilterProblem({ minLevel = 10, maxLevel = 20 }), nil)
eq("match: price under the maximum", ns.MatchRow({ maxPrice = 100 }, { price = 100 }), true)
eq("match: price above the maximum", ns.MatchRow({ maxPrice = 100 }, { price = 101 }), false)
eq("match: price under the minimum", ns.MatchRow({ minPrice = 100 }, { price = 99 }), false)
eq("match: unknown price kept", ns.MatchRow({ minPrice = 100 }, { price = 0 }), true)
eq("match: item level", ns.MatchRow({ minIlvl = 10 }, { price = 1, ilvl = 9 }), false)
eq("match: item level not known yet", ns.MatchRow({ minIlvl = 10 }, { price = 1 }), nil)
eq("match: exact name, any case", ns.MatchRow({ name = "linen cloth", exact = true }, { price = 1, fullName = "Linen Cloth" }), true)
eq("match: other name", ns.MatchRow({ name = "Linen", exact = true }, { price = 1, fullName = "Linen Cloth" }), false)
eq("match: a sure refusal wins over an unknown", ns.MatchRow({ minIlvl = 10, maxPrice = 5, exact = true, name = "a" }, { price = 6 }), false)

-- ---------------------------------------------------------- undercut
eq("undercut: one copper below", ns.Undercut(500), 499)
eq("undercut: never below 1", ns.Undercut(2), 1)
eq("undercut: lowest 1 stays 1", ns.Undercut(1), 1)
eq("undercut: no price gives nil", ns.Undercut(nil), nil)

-- ---------------------------------------------------------- position against lowest
local pos, pct = ns.PositionOf(400, 500)
eq("position: below lowest is best", pos, "best")
eq("position: below lowest pct 0", pct, 0)
pos = ns.PositionOf(500, 500)
eq("position: tie is best", pos, "best")
pos, pct = ns.PositionOf(550, 500)
eq("position: above is under", pos, "under")
eq("position: pct above", pct, 10)
pos = ns.PositionOf(550, nil)
eq("position: no scan price unknown", pos, "unknown")
pos = ns.PositionOf(nil, 500)
eq("position: no own price unknown", pos, "unknown")

-- ---------------------------------------------------------- draft total, deposit
eq("total: commodity is unit x quantity", ns.DraftTotal(true, 15, 4), 60)
eq("total: item is its price", ns.DraftTotal(false, 9000, 1), 9000)
eq("total: commodity quantity defaults to 1", ns.DraftTotal(true, 15, nil), 15)
eq("net: 5 % cut", ns.NetProceeds(1000), 950)
eq("net: 15 % in a neutral house", ns.NetProceeds(1000, ns.CutOf("Neutral")), 850)
eq("cut: faction house", ns.CutOf("Horde"), 0.05)
eq("cut: house unknown", ns.CutOf(nil, { Horde = 0.2 }), 0.05)
do
    local st, cuts = {}, {}
    ns.KeepHouse(st, 7, "Neutral", 1000)
    eq("cut learned from an invoice", select(2, ns.LearnCut(st, cuts, 7, 13009, 1301)), 0.1)
    eq("learned cut used", ns.CutOf("Neutral", cuts), 0.1)
    eq("a small sale teaches nothing", ns.LearnCut(st, cuts, 7, 30, 4), nil)
    eq("an auction of unknown house teaches nothing", ns.LearnCut(st, cuts, 8, 5000, 250), nil)
    ns.KeepHouse(st, 9, "Horde", 1000 + 41 * 86400)
    eq("old houses are forgotten", st.houses["7"], nil)
end
eq("net: floored", ns.NetProceeds(101), 95)
check("deposit above net is too high", ns.DepositTooHigh(960, 1000))
check("deposit below net is fine", not ns.DepositTooHigh(900, 1000))
check("deposit unknown is not flagged", not ns.DepositTooHigh(nil, 1000))

-- ---------------------------------------------------------- shopping lists
local shop = { lists = {}, recent = {} }
local list, err = ns.ShopAddList(shop, "  Pierres  ")
check("list created", list ~= nil and err == nil)
eq("list name trimmed", list.name, "Pierres")
eq("list open by default", list.open, true)
local dup, derr = ns.ShopAddList(shop, "Pierres")
eq("list duplicate refused", dup, nil)
check("list duplicate reason", derr ~= nil)
local empty, eerr = ns.ShopAddList(shop, "   ")
eq("list empty refused", empty, nil)
check("list empty reason", eerr ~= nil)

local ok, terr = ns.ShopAddTerm(list, "rough stone")
check("term added", ok)
ok, terr = ns.ShopAddTerm(list, "ROUGH STONE")
check("term duplicate ignored case-insensitively", not ok and terr ~= nil)
ok, terr = ns.ShopAddTerm(list, "   ")
check("term empty refused", not ok and terr ~= nil)
eq("one term kept", #list.terms, 1)
check("remove term", ns.ShopRemoveTerm(list, 1))
eq("term removed", #list.terms, 0)
check("remove missing term refused", not ns.ShopRemoveTerm(list, 3))

-- a quantity to buy, kept with the search
local ql = { name = "Q", terms = {} }
local q20 = ns.MakeTerm({ name = "Shard", quantity = 20 })
check("quantity added", ns.ShopAddTerm(ql, q20))
eq("quantity read back", select(3, ns.TermLabel(ql.terms[1])), 20)
eq("quantity not in the filters in words", select(2, ns.TermLabel(ql.terms[1])), "")
check("same item without quantity refused", not ns.ShopAddTerm(ql, "shard"))
eq("quantity kept", ql.terms[1], q20)
eq("same item with another quantity changes it", select(2, ns.ShopAddTerm(ql, ns.MakeTerm({ name = "Shard", quantity = 5 }))), "quantity")
eq("still one term", #ql.terms, 1)
eq("quantity changed", ns.ParseTerm(ql.terms[1]).quantity, 5)
check("quantity removed by the pen", ns.ShopEditTerm(ql, 1, "Shard"))
eq("plain name again", ql.terms[1], "Shard")
check("a quantity alone is refused", not ns.ShopAddTerm(ql, ns.MakeTerm({ quantity = 5 })))
local fc, fb = { name = "linen cloth", quantity = 20 }, { name = "cloth", quantity = 7 }
local lin, bolt = { itemID = 1, fullName = "Linen Cloth", filter = fc }, { itemID = 2, fullName = "Bolt of Linen Cloth", filter = fc }
eq("wanted: the item of that name", ns.WantedOf({ bolt, lin }, lin), 20)
eq("wanted: not another item found with it", ns.WantedOf({ bolt, lin }, bolt), nil)
eq("wanted: a part of a name", ns.WantedOf({ bolt }, bolt), 20)
eq("wanted: the exact name wins", ns.WantedOf({ { itemID = 1, fullName = "Linen Cloth", filter = fb }, lin }, lin), 20)
eq("wanted: nothing asked", ns.WantedOf({ { itemID = 1, filter = { name = "x" } } }, { itemID = 1 }), nil)

-- reagents copied from Wowhead: every way a browser or the game may give them
local WANT = "Large Radiant Shard=2,Dream Dust=8,Greater Nether Essence=2,Blue Sapphire=1"
local function Read(text)
    local items, bad = ns.ReadReagents(text)
    local out = {}
    for _, it in ipairs(items) do out[#out + 1] = it.name .. "=" .. it.qty end
    return table.concat(out, ","), #bad, items, bad
end
local NB = "\194\160"
for what, text in pairs({
    ["numbers on their own lines, as Wowhead gives them"] = "2\nLarge Radiant Shard" .. NB .. "(2)\n8\nDream Dust" .. NB .. "(8)\n2\nGreater Nether Essence" .. NB .. "(2)\nBlue Sapphire\n",
    ["first number missing"] = "Large Radiant Shard (2)\n8\nDream Dust (8)\n2\nGreater Nether Essence (2)\nBlue Sapphire",
    ["tabs"] = "2\tLarge Radiant Shard (2)\r\n8\tDream Dust (8)\r\n2\tGreater Nether Essence (2)\r\n\tBlue Sapphire",
    ["line then tab"] = "2\n\tLarge Radiant Shard (2)\n8\n\tDream Dust (8)\n2\n\tGreater Nether Essence (2)\n\n\tBlue Sapphire",
    ["tabs turned into spaces"] = "2 Large Radiant Shard (2)\n8    Dream Dust (8)\n2 Greater Nether Essence (2)\n Blue Sapphire",
    ["tabs removed"] = "2Large Radiant Shard (2)\n8Dream Dust (8)\n2Greater Nether Essence (2)\nBlue Sapphire",
    ["all on one line"] = "2 Large Radiant Shard (2) 8 Dream Dust (8) 2 Greater Nether Essence (2) Blue Sapphire",
    ["links"] = "2\t[Large Radiant Shard](https://www.wowhead.com/forever/item=11178/large-radiant-shard) (2)\n8\t[Dream Dust](https://www.wowhead.com/forever/item=11176/dream-dust) (8)\n2\t[Greater Nether Essence](https://x.y/z) (2)\n\t[Blue Sapphire](https://x.y/z)",
    ["the title and the buttons too"] = "Reagentsx\n2\nLarge Radiant Shard (2)\n8\nDream Dust (8)\n2\nGreater Nether Essence (2)\nBlue Sapphire\nExpand AllCollapse All",
    ["title with its number"] = "Reagents x1\nLarge Radiant Shard (2)\nDream Dust (8)\nGreater Nether Essence (2)\nBlue Sapphire\n+ Expand All - Collapse All",
    ["the tooltip"] = "Reagents:\n Large Radiant Shard (2), Dream Dust (8),\nGreater Nether Essence (2), Blue Sapphire",
    ["quantity on the next line"] = "Large Radiant Shard\n(2)\nDream Dust\n(8)\nGreater Nether Essence\n(2)\nBlue Sapphire",
}) do
    local got, nbad = Read(text)
    eq("reagents, " .. what, got, WANT)
    eq("reagents, " .. what .. ": nothing unread", nbad, 0)
end
eq("a name that starts with a number", (Read("30 Pound Catfish\n5\t30 Pound Catfish of Doom (5)")), "30 Pound Catfish=1,30 Pound Catfish of Doom=5")
eq("a large quantity", (Read("Wool Cloth (1,200)")), "Wool Cloth=1200")
local got, nbad, ritems, rbad = Read("Dream Dust (8)\nTools: Runed Truesilver Rod\n???\nWool Cloth (many)\nDream Dust (3)\nSilk Cloth (0)")
eq("only the items", got, "Dream Dust=8")
eq("the other lines are given back", nbad, 4)
eq("as they were", rbad[1], "Tools: Runed Truesilver Rod")
check("a name copied twice is said", ritems[1].twice)
eq("nothing", (Read("")), "")
local ishop = { lists = {}, recent = {} }
check("no item, no list", not ns.ShopImport(ishop, "X", {}) and #ishop.lists == 0)
local il = ns.ShopImport(ishop, "X", (ns.ReadReagents("Dream Dust (8)\nBlue Sapphire")))
eq("list by exact names", il.terms[1], '"Dream Dust";;;;;;;;;;;;;8')
eq("one unit: no quantity written", il.terms[2], '"Blue Sapphire"')
eq("a free name", ns.FreeListName(ishop, "X"), "X 2")
check("a name already used is refused", not ns.ShopImport(ishop, "X", { { name = "a", qty = 1 } }))

ns.ShopRemember(shop, "bandage")
ns.ShopRemember(shop, "Bandage")
eq("recent: no duplicate", #shop.recent, 1)
eq("recent: most recent first", shop.recent[1], "Bandage")
for i = 1, 12 do ns.ShopRemember(shop, "item" .. i) end
eq("recent: at most ten", #shop.recent, 10)
eq("recent: newest kept", shop.recent[1], "item12")
ns.ShopRemember(shop, "")
eq("recent: empty ignored", #shop.recent, 10)

-- ---------------------------------------------------------- action log
local db = {}
for i = 1, ns.LOG_MAX + 10 do ns.LogAction(db, "action " .. i, i) end
eq("log capped", #db.actions, ns.LOG_MAX)
eq("log keeps newest", db.actions[#db.actions].text, "action " .. (ns.LOG_MAX + 10))
eq("log time stored", db.actions[#db.actions].time, ns.LOG_MAX + 10)

-- ---------------------------------------------------------- equipment purchase (single auctions)
FreeAuctionDB = FreeAuctionDB or {}
local listings = {
    { auctionID = 501, buyoutAmount = 12000, quantity = 1, containsOwnerItem = false, containsAccountItem = false },
    { auctionID = 502, buyoutAmount = 15000, quantity = 1, containsOwnerItem = true, containsAccountItem = false },
}
local bids = {}
C_AuctionHouse.GetNumItemSearchResults = function() return #listings end
C_AuctionHouse.GetItemSearchResultInfo = function(_, i) return listings[i] end
C_AuctionHouse.PlaceBid = function(id, price) bids[#bids + 1] = { id, price } end
local key = { itemID = 19019, itemLevel = 0, itemSuffix = 0 }
local okBuy, msg = nil, nil
ns.BuyListing({ key = key, auctionID = 501, price = 11999 }, function(ok, m) okBuy, msg = ok, m end)
eq("buy: changed price refused", okBuy, false)
check("buy: changed price explained", msg ~= nil and msg:find("price") ~= nil)
eq("buy: no bid sent on refusal", #bids, 0)
ns.BuyListing({ key = key, auctionID = 502, price = 15000 }, function(ok, m) okBuy, msg = ok, m end)
eq("buy: own auction refused", okBuy, false)
ns.BuyListing({ key = key, auctionID = 999, price = 1 }, function(ok) okBuy = ok end)
eq("buy: gone auction refused", okBuy, false)
ns.BuyListing({ key = key, auctionID = 501, price = 12000 }, function(ok, m) okBuy, msg = ok, m end)
eq("buy: same price sent", okBuy, true)
eq("buy: bid auction id", bids[1] and bids[1][1], 501)
eq("buy: bid price", bids[1] and bids[1][2], 12000)
ns.BuyListing(nil, function(ok) okBuy = ok end)
eq("buy: no pick refused", okBuy, false)

-- ---------------------------------------------------------- gold, silver, copper
eq("gsc: all parts", ns.ParsePrice("12g5s30c"), 120530)
eq("gsc: spaces and order", ns.ParsePrice("30c 1g"), 10030)
eq("gsc: gold only", ns.ParsePrice("1g"), 10000)
eq("gsc: copper still accepted", ns.ParsePrice("150"), 150)
check("gsc: bad unit refused", ns.ParsePrice("5x") == nil)
check("gsc: mixed garbage refused", ns.ParsePrice("1g abc") == nil)
eq("gsc: display", ns.PriceInput(120530), "12g 5s 30c")
eq("gsc: display gold only", ns.PriceInput(10000), "1g")
eq("gsc: display zero", ns.PriceInput(0), "0c")

print(("test_v02: %d checks"):format(passed))
