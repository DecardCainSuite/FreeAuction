-- Free Auction - pure logic: prices, threshold, sales. No WoW API in this file,
-- so tests/run_tests.py can load it into a plain Lua state.

local ADDON, ns = ...

ns.DAY = 86400
ns.MAX_SALES = 3000          -- sales kept per character
ns.MAX_PENDING = 20          -- postings waiting for their auction id
ns.PENDING_TTL = 300         -- a posting not confirmed within five minutes is dropped (failed postings never get an id)

-- ------------------------------------------------------------ prices

-- One browse summary -> itemID, price, quantity. nil when the entry has no usable price
-- (no buyout, zero price, or no item key): those are counted as "no price" by the scan.
function ns.SummaryPrice(entry)
    if type(entry) ~= "table" or type(entry.itemKey) ~= "table" then return nil end
    local id = tonumber(entry.itemKey.itemID)
    local price = tonumber(entry.minPrice)
    if not id or not price or price <= 0 then return nil end
    return id, price, tonumber(entry.totalQuantity) or 0
end

-- Result of one scan (not stored yet): array of { entry = summary, commodity = bool }.
-- Several item keys can share an itemID (different level or suffix): the lowest price wins.
-- Every item keeps the time it was read and whether the scan was partial.
-- Returns the scan and the number of entries without a price.
function ns.BuildPriceRecord(entries, now, partial)
    local items, noPrice, count = {}, 0, 0
    for _, e in ipairs(entries) do
        local id, price, qty = ns.SummaryPrice(e.entry)
        if id then
            local cur = items[id]
            if not cur then count = count + 1 end
            if not cur or price < cur.price then
                items[id] = { price = price, qty = qty, commodity = e.commodity and true or false,
                              t = now, partial = partial and true or false }
            end
        else
            noPrice = noPrice + 1
        end
    end
    return { at = now, partial = partial and true or false, items = items, count = count }, noPrice
end

-- Stores a scan into the realm record (returns the new record).
-- A complete scan replaces the record: an item it does not list is gone (sold out or expired).
-- A partial scan only updates the items it reached, so an interrupted scan never erases prices.
-- record.scanAt = time of the last complete scan, record.partialAt = time of the last partial one.
function ns.MergePriceRecord(old, scan)
    if not scan.partial or type(old) ~= "table" then
        return { scanAt = (not scan.partial) and scan.at or (old and old.scanAt) or nil,
                 partialAt = scan.partial and scan.at or (old and old.partialAt) or nil,
                 items = scan.items, count = scan.count }
    end
    local items, count = {}, 0
    for id, it in pairs(old.items or {}) do items[id] = it end
    for id, it in pairs(scan.items) do items[id] = it end
    for _ in pairs(items) do count = count + 1 end
    return { scanAt = old.scanAt, partialAt = scan.at, items = items, count = count }
end

-- Lowest known price of an item: price, age in seconds of that price, commodity flag,
-- and whether the scan that read it was partial.
function ns.LookupPrice(record, itemID, now)
    if type(record) ~= "table" or not itemID then return nil end
    local it = record.items and record.items[itemID]
    if not it then return nil end
    return it.price, (now or 0) - (it.t or 0), it.commodity, it.partial
end

-- "il y a 2 h" style age, in French, for a number of seconds.
function ns.FormatAge(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds < 0 then return "date inconnue" end
    if seconds < 60 then return "il y a moins d'une minute" end
    if seconds < 3600 then return "il y a " .. math.floor(seconds / 60) .. " min" end
    if seconds < ns.DAY then return "il y a " .. math.floor(seconds / 3600) .. " h" end
    return "il y a " .. math.floor(seconds / ns.DAY) .. " j"
end

-- ------------------------------------------------------------ low-price guard

-- Unit price of a posting. A commodity is posted per unit (buyout holds the unit price).
-- A single item is compared as posted: the scan only knows the price of a whole auction,
-- so items with a stack above 1 return nil and are not checked.
function ns.PostUnitPrice(post)
    if type(post) ~= "table" then return nil end
    local price = post.buyout or post.bid
    if not price or price <= 0 then return nil end
    if post.commodity then return price end
    local qty = tonumber(post.quantity) or 1
    if qty ~= 1 then return nil end
    return price
end

-- True when the unit price is under pct percent of the reference price.
-- pct <= 0 disables the guard; a missing price never triggers it.
function ns.BelowThreshold(unitPrice, refPrice, pct)
    if not unitPrice or not refPrice or not pct or pct <= 0 then return false end
    if unitPrice <= 0 or refPrice <= 0 then return false end
    return unitPrice < refPrice * pct / 100
end

-- ------------------------------------------------------------ postings and sales

-- Remember a posting until the game gives its auction id.
function ns.AddPending(state, post, now)
    state.pending = state.pending or {}
    -- forget postings that never got an id
    for i = #state.pending, 1, -1 do
        if (now or 0) - (state.pending[i].time or 0) > ns.PENDING_TTL then table.remove(state.pending, i) end
    end
    table.insert(state.pending, post)
    while #state.pending > ns.MAX_PENDING do table.remove(state.pending, 1) end
    return post
end

-- The game announced an auction id: it belongs to the oldest posting waiting for one.
function ns.OnAuctionCreated(state, auctionID)
    if not auctionID or not state.pending or #state.pending == 0 then return nil end
    local post = table.remove(state.pending, 1)
    post.auctionID = auctionID
    state.auctions = state.auctions or {}
    state.auctions[tostring(auctionID)] = post
    return post
end

-- Removes a running auction without a sale (cancelled, expired).
function ns.OnAuctionGone(state, auctionID)
    if not state.auctions or not auctionID then return nil end
    local post = state.auctions[tostring(auctionID)]
    state.auctions[tostring(auctionID)] = nil
    return post
end

-- The auction sold: build the sale from the posting. Returns nil when the posting is unknown
-- (posted before the addon was installed, or from another character).
-- Total: a commodity sells unit price times quantity; an item sells its buyout, or its bid
-- when there is no buyout (the winning bid is at least the bid, the buyout is not known).
function ns.OnAuctionSold(state, auctionID, now)
    local post = ns.OnAuctionGone(state, auctionID)
    if not post then return nil end
    local qty = tonumber(post.quantity) or 1
    local total
    if post.commodity then
        total = (post.buyout or 0) * qty
    else
        total = post.buyout or post.bid or 0
    end
    local sale = {
        time = now or 0,
        itemID = post.itemID,
        name = post.name or "?",
        quantity = qty,
        total = total,
        unitPrice = qty > 0 and total / qty or total,
        commodity = post.commodity and true or false,
        auctionID = post.auctionID,
    }
    state.sales = state.sales or {}
    table.insert(state.sales, sale)
    while #state.sales > ns.MAX_SALES do table.remove(state.sales, 1) end
    return sale
end

-- Totals per day, most recent day first: { { day = "2026-12-21", total = n, count = n }, ... }
-- dayKeyFn turns a timestamp into a day string (date("%Y-%m-%d", t) in the game).
function ns.DayTotals(sales, dayKeyFn)
    local byDay, order = {}, {}
    for _, s in ipairs(sales or {}) do
        local key = dayKeyFn(s.time)
        local d = byDay[key]
        if not d then
            d = { day = key, total = 0, count = 0 }
            byDay[key] = d
            table.insert(order, d)
        end
        d.total = d.total + (s.total or 0)
        d.count = d.count + 1
    end
    table.sort(order, function(a, b) return a.day > b.day end)
    return order
end

-- Sum of all sales of a list, optionally from a given time on.
function ns.SalesTotal(sales, since)
    local total, count = 0, 0
    for _, s in ipairs(sales or {}) do
        if not since or (s.time or 0) >= since then
            total = total + (s.total or 0)
            count = count + 1
        end
    end
    return total, count
end

-- ------------------------------------------------------------ purchases and won bids

ns.MAX_PURCHASES = 3000      -- purchases kept per character
ns.MAX_BIDS = 200            -- bids waiting for their outcome, kept per character

-- A bid or a buyout placed on an auction, remembered until the game says it was bought or won.
-- info = { itemID, name, quantity } read from the auction; amount = the price the player offered.
function ns.OnBidPlaced(state, auctionID, info, amount, now)
    if not auctionID or type(info) ~= "table" or not amount or amount <= 0 then return nil end
    state.bids = state.bids or {}
    local bid = { auctionID = auctionID, itemID = info.itemID, name = info.name or "?",
                  quantity = tonumber(info.quantity) or 1, amount = amount, time = now or 0 }
    state.bids[tostring(auctionID)] = bid
    -- keep the most recent bids only
    local count, oldestKey, oldestTime = 0, nil, nil
    for k, b in pairs(state.bids) do
        count = count + 1
        if not oldestTime or (b.time or 0) < oldestTime then oldestKey, oldestTime = k, b.time or 0 end
    end
    if count > ns.MAX_BIDS then state.bids[oldestKey] = nil end
    return bid
end

local function TakeBid(state, auctionID)
    if not state.bids or not auctionID then return nil end
    local key = tostring(auctionID)
    local bid = state.bids[key]
    state.bids[key] = nil
    return bid
end

local function AddPurchase(state, entry)
    state.purchases = state.purchases or {}
    table.insert(state.purchases, entry)
    while #state.purchases > ns.MAX_PURCHASES do table.remove(state.purchases, 1) end
    return entry
end

local function RecordBid(state, bid, kind, now)
    local qty = bid.quantity or 1
    local total = bid.amount or 0
    return AddPurchase(state, { kind = kind, time = now or 0, itemID = bid.itemID, name = bid.name,
        quantity = qty, total = total, unitPrice = qty > 0 and total / qty or total,
        auctionID = bid.auctionID, commodity = false, partial = false })
end

-- The game confirmed the buyout of an auction the player bid on: a purchase.
function ns.OnItemBought(state, auctionID, now)
    local bid = TakeBid(state, auctionID)
    if not bid then return nil end
    return RecordBid(state, bid, "purchase", now)
end

-- The player won an auction with the bid placed on it: a won bid.
function ns.OnBidWon(state, auctionID, now)
    local bid = TakeBid(state, auctionID)
    if not bid then return nil end
    return RecordBid(state, bid, "won", now)
end

-- Cost of buying `quantity` units of a commodity from its listing (rows sorted by price, as the game
-- lists them: { unitPrice, quantity, numOwnerItems }). Units the player offers are skipped, as in the
-- game. Returns the cost of the units found and how many units were found.
function ns.CommodityCost(rows, quantity)
    local want = tonumber(quantity) or 0
    local left, total = want, 0
    for _, r in ipairs(rows or {}) do
        if left <= 0 then break end
        local avail = (tonumber(r.quantity) or 0) - (tonumber(r.numOwnerItems) or 0)
        local take = math.min(left, avail)
        if take > 0 then
            total = total + take * (tonumber(r.unitPrice) or 0)
            left = left - take
        end
    end
    return total, want - left
end

-- A commodity purchase the game confirmed. partial = the listing had fewer units than bought,
-- so the price is only the part that could be read.
function ns.OnCommodityBought(state, itemID, name, quantity, total, partial, now)
    local qty = tonumber(quantity) or 1
    total = total or 0
    return AddPurchase(state, { kind = "purchase", time = now or 0, itemID = itemID, name = name or "?",
        quantity = qty, total = total, unitPrice = qty > 0 and total / qty or total,
        commodity = true, partial = partial and true or false })
end
