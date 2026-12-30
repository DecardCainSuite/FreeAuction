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

-- The auction house gives one row per variant of an item: a piece of gear can be listed at several item levels and
-- with several suffixes ("of the Bear"). "level:suffix", "0:0" for everything else.
function ns.VariantOf(itemKey)
    return (tonumber(itemKey.itemLevel) or 0) .. ":" .. (tonumber(itemKey.itemSuffix) or 0)
end
-- The same item and variant, as one text.
function ns.KeyText(itemKey) return itemKey.itemID .. ":" .. ns.VariantOf(itemKey) end

-- A record: { scanAt, partialAt, count, items }. An item: { price, qty, t (when it was read), commodity, partial },
--   k     its variant when only one is known and it is not "0:0"
--   keys  its variants when several are known: { [variant] = { price, qty, t } }; price, qty and t are then those of
--         the cheapest one. "?" is a price kept from before the variants were told apart.
--   s, st its price and time in the last complete scan, once a later search has replaced them
--
-- Notes the lowest price the auction house has just given for one variant. The other variants keep their own price
-- and age: a search that shows only the dearest variant never raises the price of the item.
-- commodity: nil when the game has not said it yet.
function ns.ObservePrice(record, itemID, variant, price, qty, commodity, now)
    local it = record.items[itemID]
    if commodity == nil and it then commodity = it.commodity end
    if commodity then variant = "0:0" end
    if not it then
        record.items[itemID] = { price = price, qty = qty, t = now, commodity = commodity and true or false,
                                 k = variant ~= "0:0" and variant or nil, partial = variant ~= "0:0" }
        record.count = (record.count or 0) + 1
        return
    end
    if record.scanAt and it.t == record.scanAt and not it.st then it.s, it.st = it.price, it.t end
    it.commodity = commodity and true or false
    if commodity or not it.keys and (it.k or "0:0") == variant then
        it.price, it.qty, it.t, it.keys = price, qty, now, nil
        if variant == "0:0" then it.k, it.partial = nil, false end
        return
    end
    local keys = it.keys or { [it.k or "?"] = { it.price, it.qty, it.t } }
    keys[variant] = { price, qty, now }
    if keys["?"] and keys["?"][1] >= price then keys["?"] = nil end
    ns.PickVariant(it, keys)
end

-- Puts the cheapest of the variants in front.
function ns.PickVariant(it, keys)
    local low, first, n
    for v, e in pairs(keys) do
        n = (n or 0) + 1
        first = v
        if not low or e[1] < low[1] then low = e end
    end
    it.price, it.qty, it.t = low[1], low[2], low[3]
    if n == 1 and first ~= "?" then it.keys, it.k = nil, first ~= "0:0" and first or nil
    else it.keys, it.k = keys, nil end
end

-- Nobody sells this variant any more: it no longer counts in the lowest price. The only price known of an item is
-- kept, with its age.
function ns.ForgetVariant(record, itemID, variant)
    local it = record.items[itemID]
    if not it or not it.keys or not it.keys[variant] then return end
    local others = false
    for v in pairs(it.keys) do if v ~= variant then others = true end end
    if not others then return end
    it.keys[variant] = nil
    ns.PickVariant(it, it.keys)
end

-- Result of one scan (not stored yet): array of { entry = summary, commodity = bool or nil }.
-- The lowest price of each variant is kept, and the item shows the lowest of them all.
-- Every item keeps the time it was read and whether the scan was partial.
-- Returns the scan and the number of entries without a price.
function ns.BuildPriceRecord(entries, now, partial)
    local scan, noPrice, seen = { at = now, partial = partial and true or false, items = {}, count = 0 }, 0, {}
    for _, e in ipairs(entries) do
        local id, price, qty = ns.SummaryPrice(e.entry)
        if id then
            local variant = e.commodity and "0:0" or ns.VariantOf(e.entry.itemKey)
            local text = id .. ":" .. variant
            if not seen[text] or price < seen[text] then
                seen[text] = price
                ns.ObservePrice(scan, id, variant, price, qty, e.commodity, now)
            end
        else
            noPrice = noPrice + 1
        end
    end
    for _, it in pairs(scan.items) do it.partial = scan.partial end
    return scan, noPrice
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
    old.items = old.items or {}
    for id, it in pairs(scan.items) do
        local known = old.items[id] ~= nil
        for v, e in pairs(it.keys or { [it.k or "0:0"] = { it.price, it.qty, it.t } }) do
            ns.ObservePrice(old, id, v, e[1], e[2], it.commodity or nil, e[3])
        end
        if not known then old.items[id].partial = true end
    end
    old.partialAt = scan.at
    return old
end

-- Lowest known price of an item: price, age in seconds of that price, commodity flag,
-- and whether another variant may be cheaper (read in a partial scan or a search only).
-- variant: the price of this variant only; nil when it was never read.
function ns.LookupPrice(record, itemID, now, variant)
    if type(record) ~= "table" or not itemID then return nil end
    local it = record.items and record.items[itemID]
    if not it then return nil end
    if variant and not it.commodity then
        if it.keys then
            local e = it.keys[variant]
            if not e then return nil end
            return e[1], (now or 0) - e[3], false, false
        elseif it.k and it.k ~= variant then
            return nil
        end
    end
    return it.price, (now or 0) - (it.t or 0), it.commodity, it.partial
end

-- The price of an item in the last complete scan and its age, whatever was read since. nil when it was not in it.
function ns.ScanPrice(record, itemID, now)
    local it = type(record) == "table" and record.items and record.items[itemID]
    if not it then return nil end
    if it.st then return it.s, (now or 0) - it.st end
    if it.t == record.scanAt then return it.price, (now or 0) - it.t end
    return nil
end

-- "2 h ago" style age, for a number of seconds.
function ns.FormatAge(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds < 0 then return "unknown date" end
    if seconds < 60 then return "less than a minute ago" end
    if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
    if seconds < ns.DAY then return math.floor(seconds / 3600) .. " h ago" end
    return math.floor(seconds / ns.DAY) .. " d ago"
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

-- ------------------------------------------------------------ selling (v0.2)

-- Durations offered for a posting, in hours: the values Auctionator uses on Forever
-- (Auctionator/Source_Forever/Constants.lua). Other values are refused before they reach the game.
ns.DURATIONS = { 2, 8, 24 }
ns.AFTER_CUT = 0.95          -- the auction house keeps 5 % of a sale (Auctionator: AfterAHCut)
ns.UNDERCUT = 1              -- copper under the lowest price when we undercut
ns.MAX_PRICE = 99999990000   -- 9 999 999 gold, in copper

function ns.ValidDuration(hours)
    return ns.DurationIndex(hours) ~= nil
end

-- The game does not take hours: it takes the rank of the duration, 1, 2 or 3 (the values Auctionator and TSM
-- send, for the deposit and for the posting). Returns nil for a duration that is not offered.
function ns.DurationIndex(hours)
    for i, d in ipairs(ns.DURATIONS) do
        if hours == d then return i end
    end
    return nil
end

-- A price typed by the player: a whole number of copper, from 1 to MAX_PRICE.
-- Returns the price, or nil and the reason (shown to the player as is).
function ns.ParsePrice(text)
    local s = tostring(text or ""):lower():gsub("%s+", "")
    if s:find("%d[gsc]") then
        -- gold, silver and copper: "12g5s30c" (each part optional, in any order)
        local total, used = 0, 0
        for num, unit in s:gmatch("(%d+)([gsc])") do
            local mult = unit == "g" and 10000 or (unit == "s" and 100 or 1)
            total = total + tonumber(num) * mult
            used = used + #num + 1
        end
        if used == 0 or used ~= #s then return nil, "Invalid price: write for example 12g 5s 30c." end
        s = tostring(total)
    end
    local n = tonumber(s)
    if not n then return nil, "Invalid price: enter a number of copper." end
    if n ~= math.floor(n) then return nil, "Invalid price: the price is a whole number of copper." end
    if n < 1 then return nil, "Price too low: at least 1 copper." end
    if n > ns.MAX_PRICE then return nil, "Price too high for the auction house." end
    return n
end

-- A copper amount written as gold, silver and copper, for the price boxes: 120530 -> "12g 5s 30c".
function ns.PriceInput(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- Price that undercuts the lowest known price by UNDERCUT copper (never below 1).
function ns.Undercut(lowest)
    lowest = tonumber(lowest)
    if not lowest or lowest <= 1 then return lowest end
    return math.max(1, lowest - ns.UNDERCUT)
end

-- Position of one of our postings against the lowest known unit price.
-- Returns "best" (we are the lowest, or tied), "under" (someone is lower, pct = how much above),
-- or "unknown" when no scan price is known.
function ns.PositionOf(myUnit, lowest)
    myUnit, lowest = tonumber(myUnit), tonumber(lowest)
    if not myUnit or not lowest or lowest <= 0 then return "unknown", nil end
    if myUnit <= lowest then return "best", 0 end
    return "under", (myUnit - lowest) / lowest * 100
end

-- Total of an auction: a commodity sells its unit price times the quantity, an item its price.
function ns.DraftTotal(commodity, unitOrTotal, quantity)
    if commodity then return (unitOrTotal or 0) * (quantity or 1) end
    return unitOrTotal or 0
end

-- The deposit is more than what the sale would bring in (after the 5 % cut).
function ns.DepositTooHigh(deposit, total)
    if not deposit or not total then return false end
    return deposit > ns.NetProceeds(total)
end

function ns.NetProceeds(total)
    return math.floor((total or 0) * ns.AFTER_CUT)
end

-- ------------------------------------------------------------ search terms with filters

-- A search is kept as text, in the lists and the recent searches. Without filter it is the name alone. With
-- filters it is the text Auctionator writes, so its searches can be pasted here:
--   name;category;item level min;max;level min;max;crafted level min;max;price min;max (gold);rarity;tier;expansion;quantity
-- "name" in quotes is an exact name. The crafted level, tier and expansion are not used by this addon.
-- filter = { name, exact, category, minIlvl, maxIlvl, minLevel, maxLevel, minPrice, maxPrice (copper), quality, quantity }
local FIELDS = { "name", "category", "minIlvl", "maxIlvl", "minLevel", "maxLevel", false, false, "minPrice", "maxPrice",
                 "quality", false, false, "quantity" }
local FILTERS = { "category", "minIlvl", "maxIlvl", "minLevel", "maxLevel", "minPrice", "maxPrice", "quality", "quantity" }

local function Trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function ns.ParseTerm(term)
    local f, i = {}, 0
    for part in (Trim(term) .. ";"):gmatch("([^;]*);") do
        i = i + 1
        local key = FIELDS[i]
        part = Trim(part)
        if key == "name" or key == "category" then
            f[key] = part
        elseif key then
            local n = tonumber(part)
            if n and (key == "minPrice" or key == "maxPrice") then n = math.floor(n * 10000 + 0.5) end
            -- rarity 0 is Poor; a 0 anywhere else means "not set"
            if n and n >= 0 and (n > 0 or key == "quality") then f[key] = n end
        end
    end
    local quoted = f.name:match('^"(.*)"$')
    if quoted then f.name, f.exact = Trim(quoted), true end
    if f.category == "" then f.category = nil end
    if f.name == "" then f.exact = nil end
    return f
end

function ns.MakeTerm(f)
    local name = Trim((f.name or ""):gsub("[;\"]", " "))
    local parts = {}
    for i, key in ipairs(FIELDS) do
        local v = key and f[key]
        if key == "name" then v = f.exact and name ~= "" and '"' .. name .. '"' or name
        elseif v and (key == "minPrice" or key == "maxPrice") then v = ("%.4f"):format(v / 10000):gsub("0+$", ""):gsub("%.$", "") end
        parts[i] = v and tostring(v) or ""
    end
    return (table.concat(parts, ";"):gsub(";+$", ""))
end

-- How many filters are set (a minimum with its maximum counts once; the exact name counts).
function ns.FilterCount(f)
    local n = 0
    for _, on in ipairs({ f.exact or false, f.category or false, f.quality or false, f.quantity or false, f.minIlvl or f.maxIlvl or false,
                          f.minLevel or f.maxLevel or false, f.minPrice or f.maxPrice or false }) do
        if on then n = n + 1 end
    end
    return n
end

function ns.CopyFilter(f)
    local c = { name = f.name, exact = f.exact }
    for _, key in ipairs(FILTERS) do c[key] = f[key] end
    return c
end

-- The reason why a filter cannot be searched, or nil.
function ns.FilterProblem(f)
    for _, d in ipairs({ { "minLevel", "maxLevel", "Level" }, { "minIlvl", "maxIlvl", "Item level" }, { "minPrice", "maxPrice", "Price" } }) do
        if f[d[1]] and f[d[2]] and f[d[1]] > f[d[2]] then return d[3] .. ": the minimum is above the maximum." end
    end
end

local function Range(label, a, b, show)
    show = show or tostring
    if a and b then return label .. " " .. (a == b and show(a) or show(a) .. "-" .. show(b)) end
    return label .. (a and " from " .. show(a) or " up to " .. show(b))
end

-- The two texts shown for a search: its name, and its filters in words ("" without filter).
-- rarity turns a rarity number into its name (given by the interface).
local function Short(copper)          -- "5g 20s": the parts that are not 0
    local out = {}
    for _, p in ipairs({ { math.floor(copper / 10000), "g" }, { math.floor(copper % 10000 / 100), "s" }, { copper % 100, "c" } }) do
        if p[1] > 0 then out[#out + 1] = p[1] .. p[2] end
    end
    return table.concat(out, " ")
end
function ns.TermLabel(term, rarity)
    local f, out = ns.ParseTerm(term), {}
    if f.exact then out[#out + 1] = "exact name" end
    if f.category then out[#out + 1] = f.category end
    if f.quality then out[#out + 1] = rarity and rarity(f.quality) or "rarity " .. f.quality end
    if f.minLevel or f.maxLevel then out[#out + 1] = Range("level", f.minLevel, f.maxLevel) end
    if f.minIlvl or f.maxIlvl then out[#out + 1] = Range("item level", f.minIlvl, f.maxIlvl) end
    if f.minPrice or f.maxPrice then out[#out + 1] = Range("price", f.minPrice, f.maxPrice, Short) end
    if f.quantity then out[#out + 1] = "buy " .. f.quantity end
    return f.name ~= "" and f.name or "Any item", table.concat(out, ", ")
end

-- The filters the game does not apply itself: exact name, item level, price.
-- row = { fullName, ilvl, price }. Returns true, false, or nil while the game has not given the name or the
-- item level yet. A row without a price (0: the game gives none in its summary) is kept: it may match.
function ns.MatchRow(f, row)
    local price = row.price or 0
    if price > 0 and ((f.minPrice and price < f.minPrice) or (f.maxPrice and price > f.maxPrice)) then return false end
    local unknown = false
    if f.minIlvl or f.maxIlvl then
        if not row.ilvl then unknown = true
        elseif (f.minIlvl and row.ilvl < f.minIlvl) or (f.maxIlvl and row.ilvl > f.maxIlvl) then return false end
    end
    if f.exact then
        if not row.fullName then unknown = true
        elseif row.fullName:lower() ~= f.name:lower() then return false end
    end
    if unknown then return nil end
    return true
end

-- ------------------------------------------------------------ shopping lists

-- shop = { lists = { { name, open, terms = { "..." } } }, recent = { "..." } }
function ns.ShopAddList(shop, name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil, "Give the list a name." end
    for _, l in ipairs(shop.lists) do
        if l.name == name then return nil, "A list already has this name." end
    end
    local list = { name = name, open = true, terms = {} }
    table.insert(shop.lists, list)
    return list
end

function ns.ShopAddTerm(list, term)
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if term == "" then return false, "Type a name, or set a filter." end
    for _, t in ipairs(list.terms) do
        if t:lower() == term:lower() then return false, "Already in the list." end
    end
    table.insert(list.terms, term)
    return true
end

function ns.ShopRemoveTerm(list, index)
    if list.terms[index] then table.remove(list.terms, index) return true end
    return false
end

-- True when the list object is one of the lists.
function ns.InList(lists, list)
    for _, l in ipairs(lists) do if l == list then return true end end
    return false
end

-- Renames a list: the name is trimmed, and no other list may have it.
function ns.ShopRenameList(shop, list, name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return false, "Give the list a name." end
    for _, l in ipairs(shop.lists) do
        if l ~= list and l.name == name then return false, "A list already has this name." end
    end
    list.name = name
    return true
end

-- Deletes a list with its terms.
function ns.ShopDeleteList(shop, list)
    for i, l in ipairs(shop.lists) do
        if l == list then table.remove(shop.lists, i) return true end
    end
    return false
end

-- Changes the term at index: trimmed, not empty, and not a duplicate of another term of the list.
function ns.ShopEditTerm(list, index, term)
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if term == "" then return false, "Type a name, or set a filter." end
    if not list.terms[index] then return false, "No such term." end
    for i, t in ipairs(list.terms) do
        if i ~= index and t:lower() == term:lower() then return false, "Already in the list." end
    end
    list.terms[index] = term
    return true
end

-- Most recent searches first, at most ten.
function ns.ShopRemember(shop, term)
    if not term or term == "" then return end
    for i = #shop.recent, 1, -1 do
        if shop.recent[i]:lower() == term:lower() then table.remove(shop.recent, i) end
    end
    table.insert(shop.recent, 1, term)
    while #shop.recent > 10 do table.remove(shop.recent) end
end

-- ------------------------------------------------------------ action log (for /fah diag)

ns.LOG_MAX = 60

function ns.LogAction(db, text, now)
    db.actions = db.actions or {}
    table.insert(db.actions, { time = now or 0, text = tostring(text) })
    while #db.actions > ns.LOG_MAX do table.remove(db.actions, 1) end
end
