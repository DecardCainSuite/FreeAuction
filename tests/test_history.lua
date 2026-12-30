-- Names, and sales and purchases that the game did not announce: sold list, auction mail, order of the events.
local passed = 0
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 2) end
    passed = passed + 1
end
local H, D = 3600, 86400

-- ---------------------------------------------------------- old records under a first name
local function S(id, t) return { auctionID = id, time = t, quantity = 1, total = 5, itemID = 9 } end
local chars = {
    ["Cold - "] = { sales = { S(1, 10), S(2, 20) }, auctions = {}, ownedAt = 5, owned = { "x" } },
    ["Cold Exe"] = { sales = { S(2, 20), S(3, 30) }, auctions = {} },
    ["Decard - "] = { sales = { S(4, 1) } },
    ["Tip - "] = { sales = { S(5, 1) } },
    ["Aymie Exe - PvP"] = { sales = { S(6, 1) } },
}
local moved, kept = ns.MoveOldNames(chars, { ["Cold Exe - "] = "a", ["Decard Exe - "] = "a", ["Decard Cainn - "] = "a", ["Cold - "] = "a" })
eq("moved", table.concat(moved, ","), "Aymie Exe - PvP,Cold - ")
eq("two characters with this first name: kept", table.concat(kept, ","), "Decard - ,Tip - ")
eq("kept as it was", #chars["Decard - "].sales, 1)
eq("merged once each", #chars["Cold Exe"].sales, 3)
eq("oldest first", chars["Cold Exe"].sales[1].auctionID, 1)
eq("latest list of auctions", chars["Cold Exe"].owned[1], "x")
eq("old key gone", chars["Cold - "], nil)
eq("full name with a realm", #chars["Aymie Exe"].sales, 1)

-- ---------------------------------------------------------- one sale told three times, in any order
local T = 1800000000
local function Post(st, id, qty, unit, t, item)
    ns.AddPending(st, { itemID = item or 100, name = "Wool Cloth", quantity = qty, buyout = unit, commodity = true, time = t }, t)
    ns.OnAuctionCreated(st, id)
end
local function Mail(kind, qty, total, at, extra)
    local m = { kind = kind, name = "Wool Cloth", quantity = qty, total = total, who = "Bob", at = at }
    for k, v in pairs(extra or {}) do m[k] = v end
    return m
end
local st = {}
Post(st, 1, 20, 50, T)
ns.SetAside(st, 1, T + 10)                                   -- AUCTION_CANCELED came first
eq("notified after", ns.OnAuctionSold(st, 1, T + 10).total, 1000)
eq("not twice", ns.OnAuctionSold(st, 1, T + 11), nil)
eq("nor from the list", #ns.RecordOwnedSales(st, { { auctionID = 1, status = 1, quantity = 20, buyout = 1000, itemID = 100, timeLeft = 3590 } }, T + 20), 0)
local mail = Mail("sold", 20, 1000, T + 10 + H)
eq("nor from its mail", #ns.ReadMails(st, { mail }, T + 2 * H, 0), 0)
eq("one sale", #st.sales, 1)

-- sold while away: the list gives the exact time and the price of the stack
Post(st, 2, 20, 50, T + H)
local new = ns.RecordOwnedSales(st, { { auctionID = 2, status = 1, quantity = 20, buyout = 1000, itemID = 100, timeLeft = 600 }, { auctionID = 3, status = 0, quantity = 1, buyout = 9 } }, T + 5 * H)
eq("sold in the list", #new, 1)
eq("price of the stack", new[1].total, 1000)
eq("unit price", new[1].unitPrice, 50)
eq("time of the sale", new[1].time, T + 4 * H + 600)

-- sold and paid while away: only the mail tells
Post(st, 4, 20, 50, T + D)
ns.CloseOld(st, T + 3 * D)
eq("no longer running", st.auctions["4"], nil)
local first = Mail("sold", 20, 1000, T + 10 + H)
local second = Mail("sold", 20, 1000, new[1].time + H)
local third = Mail("sold", 20, 1000, T + D + 5 * H)
local sold = ns.ReadMails(st, { third, second, first }, T + 3 * D, 0)
eq("only the unknown one", #sold, 1)
eq("one hour before its mail", sold[1].time, T + D + 4 * H)
eq("linked to its auction", sold[1].auctionID, 4)
eq("three sales", #st.sales, 3)
-- the same inbox read again, later in the visit (dates moved by 10 minutes), then on another day
for _, m in ipairs({ first, second, third }) do m.at = m.at + 600 end
eq("read again", #ns.ReadMails(st, { first, second, third }, T + 3 * D + 600, 600), 0)
for _, m in ipairs({ first, second, third }) do m.at = m.at - 600 end
eq("another day", #ns.ReadMails(st, { third, first, second }, T + 9 * D, 0), 0)
-- two sales alike in the same minute are two sales, also when one was already read
local a, b = Mail("sold", 5, 10, T + 4 * D), Mail("sold", 5, 10, T + 4 * D + 20)
eq("first one", #ns.ReadMails(st, { a }, T + 5 * D, 0), 1)
eq("and the second", #ns.ReadMails(st, { a, b }, T + 5 * D, 0), 1)

-- an old sale without name nor id learns them from its mail
local old = { sales = { { time = T, name = "?", quantity = 3, unitPrice = 7, total = 21 }, { time = T, name = "Item 55", itemID = 55, quantity = 1, unitPrice = 7, total = 7 } } }
eq("known sale", #ns.ReadMails(old, { Mail("sold", 3, 21, T + H, { itemID = 77 }), Mail("sold", 1, 7, T + H, { name = "Sword" }) }, T + D, 0), 0)
eq("name learnt", old.sales[1].name .. old.sales[1].itemID .. old.sales[2].name, "Wool Cloth77Sword")

-- a commodity sold in parts, the second one the day after
local parts = { sales = { { time = T, name = "Wool Cloth", itemID = 100, quantity = 20, unitPrice = 50, total = 1000, commodity = true } } }
eq("part 1", #ns.ReadMails(parts, { Mail("sold", 8, 400, T + H) }, T + 2 * H, 0), 0)
eq("part 2", #ns.ReadMails(parts, { Mail("sold", 12, 600, T + D) }, T + 2 * D, 0), 0)

-- purchases: one of 40 delivered in two mails, then one made elsewhere, also in two
local buy = {}
ns.OnCommodityBought(buy, 100, "Wool Cloth", 40, 2000, false, T)
local p1, p2 = Mail("bought", 40, 2010, T + 5, { itemID = 100, items = 20 }), Mail("bought", 40, 2010, T + 5, { itemID = 100, items = 20 })
local _, bought = ns.ReadMails(buy, { p1, p2 }, T + 60, 0)
eq("delivery of a known purchase", #bought, 0)
local q1, q2 = Mail("bought", 40, 2010, T + D, { itemID = 100, items = 20 }), Mail("bought", 40, 2010, T + D, { itemID = 100, items = 20 })
_, bought = ns.ReadMails(buy, { p1, p2, q1, q2 }, T + D + 60, 0)
eq("purchase not seen", #bought, 2)
eq("its price in all", bought[1].total + bought[2].total, 2010)

-- ---------------------------------------------------------- through the events and the fake mailbox
UnitGUID = nil
local state = ns.CharState()
state.sales, state.purchases, state.auctions, state.gone, state.mails, state.owned = {}, {}, {}, {}, {}, {}
local INBOX = {
    { "seller", "Item 100", "Bob", 500, 10, 29.5 }, { "seller_temp_invoice", "Item 100", "Bob", 700, 1, 29.9 },
    { nil, nil, nil, nil, nil, 12 }, { "buyer", "Item 101", "Al", 900, 1, 29.9, 101, 1 },
}
GetInboxNumItems = function() return #INBOX end
GetInboxInvoiceInfo = function(i) local m = INBOX[i]; return m[1], m[2], m[3], m[4], m[4], 5, 25, 0, 0, 0, m[5] end
GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "x", 0, 0, INBOX[i][6], 0 end
GetInboxItem = function(i, n) if n == 1 and INBOX[i][7] then return "x", INBOX[i][7], nil, INBOX[i][8], 1 end end
FreeAuctionDB.errors = nil
FAKE.fire("MAIL_INBOX_UPDATE")
eq("mailbox closed: nothing read", #state.sales, 0)
FAKE.fire("MAIL_SHOW"); FAKE.fire("MAIL_INBOX_UPDATE"); FAKE.fire("MAIL_INBOX_UPDATE")
eq("sale read", #state.sales, 1)
eq("its price", state.sales[1].total, 500)
eq("purchase read", state.purchases[1].itemID, 101)
eq("once", #state.purchases, 1)
table.remove(INBOX, 1)
FAKE.fire("MAIL_INBOX_UPDATE"); FAKE.fire("MAIL_CLOSED")
eq("mail taken", #state.sales, 1)
eq("no error", FreeAuctionDB.errors and FreeAuctionDB.errors[1].err, nil)
-- the house of the auction and the cut of its invoice, through the events
do
    local side = "Neutral"
    local here, group = UnitExists, UnitFactionGroup
    UnitExists = function(u) return u == "npc" end
    UnitFactionGroup = function() return side end
    ns.ahOpen = true
    eq("neutral house", ns.API.House(), "Neutral")
    side = nil
    eq("an auctioneer with no side is neutral", ns.API.House(), "Neutral")
    side = "Horde"
    eq("faction house", ns.API.House(), "Horde")
    FreeAuctionDB.cuts = nil
    ns.AddPending(state, { itemID = 100, name = "Item 100", quantity = 1, buyout = 5000, commodity = true, time = time() - 7200 }, time())
    FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 9901)
    GetInboxInvoiceInfo = function(i) if i == 1 then return "seller", "Item 100", "Zoe", 5000, 5000, 5, 500, 0, 0, 0, 1 end end
    GetInboxHeaderInfo = function() return nil, nil, "Auction House", "x", 0, 0, 30, 0 end
    GetInboxNumItems = function() return 1 end
    FAKE.fire("MAIL_SHOW"); FAKE.fire("MAIL_INBOX_UPDATE"); FAKE.fire("MAIL_CLOSED")
    eq("the invoice gives the cut of its house", FreeAuctionDB.cuts and FreeAuctionDB.cuts.Horde, 0.1)
    eq("no error in the mail", FreeAuctionDB.errors and FreeAuctionDB.errors[1].err, nil)
    ns.ahOpen = false
    eq("closed: unknown", ns.API.House(), nil)
    UnitExists, UnitFactionGroup, FreeAuctionDB.cuts = here, group, nil
end
io.write(("test_history: %d checks\n"):format(passed))
