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

-- ------------------------------------------------------------ records kept under a full name

-- Two records of one character put together, without counting twice what both hold.
local function Joined(a, b)
    local out, seen = {}, {}
    for _, list in ipairs({ a or {}, b or {} }) do
        for _, s in ipairs(list) do
            local id = s.auctionID and "a" .. tostring(s.auctionID)
                or table.concat({ tostring(s.time), tostring(s.itemID or s.name), tostring(s.quantity), tostring(s.total) }, "|")
            if not seen[id] then seen[id] = true; out[#out + 1] = s end
        end
    end
    table.sort(out, function(x, y) return (x.time or 0) < (y.time or 0) end)
    return out
end

function ns.MergeChar(into, old)
    into.sales, into.purchases = Joined(old.sales, into.sales), Joined(old.purchases, into.purchases)
    if (old.ownedAt or 0) > (into.ownedAt or 0) then into.owned, into.ownedAt = old.owned, old.ownedAt end
    for _, part in ipairs({ "auctions", "bids", "gone" }) do
        if old[part] then
            into[part] = into[part] or {}
            for k, v in pairs(old[part]) do if into[part][k] == nil then into[part][k] = v end end
        end
    end
    into.pending = into.pending or old.pending
    return into
end

-- Records of 0.3.0 and before ("First - Realm") go under the full name of the character. profileKeys lists the full
-- names of the characters who used the addon: when a single one has this first name, the record is theirs. With none or
-- several nothing says whose it is: the record stays as it is. Returns the names moved and the ones kept.
function ns.MoveOldNames(chars, profileKeys)
    local owners, moved, kept = {}, {}, {}
    for key in pairs(profileKeys or {}) do
        local full = tostring(key):match("^(.-) %- ") or ""
        local first = full:match("^(%S+) ")
        if first then
            owners[first] = owners[first] or {}
            owners[first][full] = true
        end
    end
    local old = {}
    for key in pairs(chars) do if tostring(key):find("^.- %- ") then old[#old + 1] = key end end
    table.sort(old)
    for _, key in ipairs(old) do
        local name, target = key:match("^(.-) %- "), nil
        if name:find(" ", 1, true) then target = name
        elseif owners[name] then
            target = next(owners[name])
            if next(owners[name], target) then target = nil end
        end
        if target then
            chars[target] = chars[target] and ns.MergeChar(chars[target], chars[key]) or chars[key]
            chars[key] = nil
            moved[#moved + 1] = key
        else
            kept[#kept + 1] = key
        end
    end
    return moved, kept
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
function ns.OnAuctionSold(state, auctionID, now, owned)
    if not auctionID or ns.SaleOf(state, auctionID) then return nil end          -- already recorded
    local post = ns.OnAuctionGone(state, auctionID)
    local gone = state.gone and state.gone[tostring(auctionID)]
    if gone then state.gone[tostring(auctionID)] = nil end
    post = post or gone or owned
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
        name = post.name or owned and owned.name or "?",
        quantity = qty,
        total = total,
        unitPrice = qty > 0 and total / qty or total,
        commodity = post.commodity and true or false,
        auctionID = post.auctionID or auctionID,
    }
    if not sale.itemID and owned then sale.itemID = owned.itemID end
    state.sales = state.sales or {}
    table.insert(state.sales, sale)
    while #state.sales > ns.MAX_SALES do table.remove(state.sales, 1) end
    return sale
end

-- The sale recorded for an auction, or nil.
function ns.SaleOf(state, auctionID)
    for i = #(state.sales or {}), 1, -1 do
        if state.sales[i].auctionID == auctionID then return state.sales[i] end
    end
    return nil
end

ns.MAIL_DELAY = 3600         -- the money of a sale comes by mail one hour after it
ns.MAX_GONE = 300            -- ended auctions kept until their mail is read, per character
ns.LONGEST = 25 * 3600       -- no auction runs longer than 24 hours

-- The game's list of my auctions keeps the ones just sold until their money is sent: status 1, the price of the whole
-- stack, and the time left before the mail. Each one not recorded yet becomes a sale. Returns the new sales.
function ns.RecordOwnedSales(state, owned, now)
    local new = {}
    for _, a in ipairs(owned or {}) do
        if a.status == 1 and a.auctionID and not ns.SaleOf(state, a.auctionID) then
            local left = tonumber(a.timeLeft)
            local at = left and left > 0 and left <= ns.MAIL_DELAY and now + left - ns.MAIL_DELAY or now
            local sale = ns.OnAuctionSold(state, a.auctionID, at, a)
            if sale then new[#new + 1] = sale end
        end
    end
    if #new > 0 then table.sort(state.sales, function(x, y) return (x.time or 0) < (y.time or 0) end) end
    return new
end

-- An auction ended and nothing says yet how (sold, or expired while away): kept aside, its mail tells later.
function ns.SetAside(state, auctionID, now)
    local post = ns.OnAuctionGone(state, auctionID)
    if not post then return nil end
    state.gone = state.gone or {}
    post.goneAt = now
    state.gone[tostring(auctionID)] = post
    local count, oldest = 0, nil
    for k, p in pairs(state.gone) do
        count = count + 1
        if not oldest or (p.goneAt or 0) < (state.gone[oldest].goneAt or 0) then oldest = k end
    end
    if count > ns.MAX_GONE then state.gone[oldest] = nil end
    return post
end

-- Auctions that cannot be running any more, and the ones kept aside whose mail is gone too (30 days).
function ns.CloseOld(state, now)
    local ended = {}
    for id, post in pairs(state.auctions or {}) do
        if now - (post.time or 0) > ns.LONGEST then ended[#ended + 1] = id end
    end
    for _, id in ipairs(ended) do ns.SetAside(state, id, now) end
    for id, post in pairs(state.gone or {}) do
        if now - (post.time or 0) > 32 * 86400 then state.gone[id] = nil end
    end
end

-- ------------------------------------------------------------ auction mail

-- Mail has no id. A mail read again is known by its text and by its date of arrival, which moves with the time since
-- the mailbox was opened (the game does not count the days left again meanwhile): slack covers that.
-- mails = every auction mail of the inbox: { kind = "sold" | "bought", name, itemID, quantity (of the auction), items (attached),
-- total, who, at }. Only the ones never read before are handled. Returns the sales and purchases added.
local NEAR = 180

-- "?" and "Item 123" are what is written when the game had not sent the item's data yet.
function ns.KnownName(name) return name ~= nil and name ~= "?" and not name:find("^Item %d+$") end

local function SameItem(rec, mail)
    if rec.itemID and mail.itemID then return rec.itemID == mail.itemID end
    if not ns.KnownName(rec.name) or not mail.name then return true end          -- the price and the date decide
    return rec.name == mail.name or rec.name:sub(1, #mail.name) == mail.name or mail.name:sub(1, #rec.name) == rec.name
end

-- The record this mail belongs to. Several mails can share one: a stack sold or delivered in parts.
local function Known(list, mail, qty, anyPrice)
    local best, gap
    for _, r in ipairs(list or {}) do
        local mailed, rq = r.mailed or 0, r.quantity or 1
        local late = mailed > 0 and 3 * 86400 or 3 * 3600
        local wait = mail.at - (r.time or 0)
        if r.byMail ~= true and rq - mailed >= qty and wait >= -900 and wait <= late and SameItem(r, mail) then
            local unit = r.unitPrice or (r.total or 0) / math.max(1, rq)
            local fits = anyPrice and r.commodity or math.abs(unit - mail.total / math.max(1, mail.quantity)) < 1
            if fits and (not gap or math.abs(wait) < gap) then best, gap = r, math.abs(wait) end
        end
    end
    return best
end

-- The ended (or still listed) auction of mine that this mail pays.
local function Paid(state, mail)
    local unit, best, from = mail.total / math.max(1, mail.quantity), nil, nil
    for _, part in ipairs({ "gone", "auctions" }) do
        for id, p in pairs(state[part] or {}) do
            local price = p.commodity and (p.buyout or 0) or (p.buyout or p.bid or 0) / math.max(1, p.quantity or 1)
            if (p.time or 0) <= mail.at and mail.at - (p.time or 0) <= ns.LONGEST + 3 * 3600 and (p.quantity or 1) == mail.quantity
                and math.abs(price - unit) < 1 and SameItem(p, mail) and (not best or (p.time or 0) < (best.time or 0)) then
                best, from = p, { part, id }
            end
        end
    end
    if best then state[from[1]][from[2]] = nil end
    return best
end

function ns.ReadMails(state, mails, now, slack)
    state.mails = state.mails or {}
    local sold, bought, claimed = {}, {}, {}
    for i = #state.mails, 1, -1 do
        if now - (state.mails[i].at or 0) > 40 * 86400 then table.remove(state.mails, i) end
    end
    for _, mail in ipairs(mails) do
        local text = table.concat({ mail.kind, mail.name or "", mail.quantity, mail.total, mail.who or "" }, "|")
        local seen
        for _, m in ipairs(state.mails) do
            if not claimed[m] and m.text == text and math.abs(m.at - mail.at) <= NEAR + math.max(slack or 0, m.slack or 0) then seen = m; break end
        end
        if not seen then
            seen = { text = text, at = mail.at, slack = slack or 0 }
            state.mails[#state.mails + 1] = seen
            local sale = mail.kind == "sold"
            local qty = sale and mail.quantity or mail.items or mail.quantity
            local list = sale and "sales" or "purchases"
            state[list] = state[list] or {}
            local rec = Known(state[list], mail, qty, not sale)
            if rec then
                rec.mailed = (rec.mailed or 0) + qty
                if not ns.KnownName(rec.name) then rec.name = mail.name or rec.name end
                rec.itemID = rec.itemID or mail.itemID
                mail.auctionID = rec.auctionID
            else
                local unit = mail.total / math.max(1, mail.quantity)
                local post = sale and Paid(state, mail) or nil
                rec = { time = sale and mail.at - ns.MAIL_DELAY or mail.at, itemID = mail.itemID or post and post.itemID, name = mail.name or post and post.name or "?", quantity = qty,
                        total = math.floor(unit * qty + 0.5), unitPrice = unit, commodity = post and post.commodity or false,
                        auctionID = post and post.auctionID, byMail = true, kind = not sale and "purchase" or nil }
                table.insert(state[list], rec)
                mail.auctionID = rec.auctionID
                local out = sale and sold or bought
                out[#out + 1] = rec
            end
        end
        claimed[seen] = true
    end
    for name, max in pairs({ sales = ns.MAX_SALES, purchases = ns.MAX_PURCHASES }) do
        local list = state[name]
        if list and #sold + #bought > 0 then
            table.sort(list, function(x, y) return (x.time or 0) < (y.time or 0) end)
            while #list > max do table.remove(list, 1) end
        end
    end
    return sold, bought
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
-- What an auction house keeps of a sale. The game has no function for it: 5 % in a faction's house, 15 % in a neutral
-- one (seen on real sales), corrected by the invoices of my own sales when they say otherwise (ns.LearnCut).
ns.CUT, ns.NEUTRAL_CUT = 0.05, 0.15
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

-- The cut of a house ("Horde", "Alliance", "Neutral" or nil), with what the invoices taught.
function ns.CutOf(house, learned)
    return house and learned and tonumber(learned[house]) or house == "Neutral" and ns.NEUTRAL_CUT or ns.CUT
end

-- The house where an auction was posted, kept until its mail comes.
function ns.KeepHouse(state, auctionID, house, now)
    state.houses = state.houses or {}
    for id, h in pairs(state.houses) do if now - (h.time or 0) > 40 * 86400 then state.houses[id] = nil end end
    if house and auctionID then state.houses[tostring(auctionID)] = { house = house, time = now } end
end

-- An invoice of one of my sales: its cut is the one of the house where the auction was posted. Small sales are
-- left out, their cut is rounded to a copper.
function ns.LearnCut(state, learned, auctionID, total, cut)
    local h = state.houses and auctionID and state.houses[tostring(auctionID)]
    if not h or not cut or (total or 0) < 1000 then return nil end
    local rate = math.floor(cut / total * 200 + 0.5) / 200
    if rate < 0 or rate > 0.5 then return nil end
    learned[h.house] = rate
    return h.house, rate
end

-- The deposit is more than what the sale would bring in (after the cut).
function ns.DepositTooHigh(deposit, total, cut)
    if not deposit or not total then return false end
    return deposit > ns.NetProceeds(total, cut)
end

function ns.NetProceeds(total, cut)
    return math.floor((total or 0) * (1 - (cut or ns.CUT)) + 0.0001)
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
            if n and key == "quantity" then n = math.min(99999, math.floor(n)) end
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

-- A search without its quantity, in lower case: two searches with the same key look for the same thing.
function ns.TermKey(term)
    local f = ns.ParseTerm(term)
    f.quantity = nil
    return ns.MakeTerm(f):lower()
end

-- How many filters are set (a minimum with its maximum counts once; the exact name counts). The quantity to buy
-- filters nothing: it has its own field.
function ns.FilterCount(f)
    local n = 0
    for _, on in ipairs({ f.exact or false, f.category or false, f.quality or false, f.minIlvl or f.maxIlvl or false,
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

-- What is shown for a search: its name, its filters in words ("" without filter), and the quantity to buy or nil.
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
    return f.name ~= "" and f.name or "Any item", table.concat(out, ", "), f.quantity
end

-- How many units of an item the player wants, or nil. rows: every result of the search, r: the one opened, each
-- { itemID, key, fullName, filter }. A search by a part of a name finds other items too: when it also found the
-- item of that exact name, its quantity is for that one only. An item found by several searches of a list takes
-- the quantity of the one with its exact name, else the first quantity.
function ns.WantedOf(rows, r)
    local function Id(x) local k = x.key or {} return x.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) end
    local function Named(x) return x.filter and x.filter.name ~= "" and (x.fullName or x.name or ""):lower() == (x.filter.name or ""):lower() end
    local named = {}
    for _, x in ipairs(rows) do if Named(x) then named[x.filter] = true end end
    local id, found = Id(r), nil
    for _, x in ipairs(rows) do
        local want = x.filter and x.filter.quantity
        if want and Id(x) == id then
            if Named(x) then return want end
            if not named[x.filter] then found = found or want end
        end
    end
    return found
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

-- A search already in the list, given with another quantity, changes its quantity: true, "quantity".
function ns.ShopAddTerm(list, term)
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local key = ns.TermKey(term)
    if key == "" then return false, "Type a name, or set a filter." end
    for i, t in ipairs(list.terms) do
        if ns.TermKey(t) == key then
            local want = ns.ParseTerm(term).quantity
            if not want or want == ns.ParseTerm(t).quantity then return false, "Already in the list." end
            list.terms[i] = term
            return true, "quantity"
        end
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
    local key = ns.TermKey(term)
    if key == "" then return false, "Type a name, or set a filter." end
    if not list.terms[index] then return false, "No such term." end
    for i, t in ipairs(list.terms) do
        if i ~= index and ns.TermKey(t) == key then return false, "Already in the list." end
    end
    list.terms[index] = term
    return true
end

-- ------------------------------------------------------------ reagents copied from a Wowhead page

-- Reads the reagents of a craft as a browser copies them. The quantity is the number in brackets after the name,
-- 1 without it. The page also shows it on the icon: that number comes before the name, on its line, on a line of
-- its own, stuck to the name, or not at all, and is left out.
-- Returns items = { { name, qty, twice } } and bad = { "a line that is not an item" }. twice: the name came more
-- than once (the list of the page was expanded), the first quantity is kept.
function ns.ReadReagents(text)
    local items, bad, byName, last = {}, {}, {}, nil
    text = (text or ""):gsub("\r\n?", "\n"):gsub("\194\160", " "):gsub("\226\128\139", ""):gsub("|", "")
    text = text:gsub("%[([^%[%]\n]+)%]%([^%s%)]*%)", "%1")                 -- [name](address)
    text = text:gsub("[%+%-]?%s*Expand All", "\n"):gsub("[%+%-]?%s*Collapse All", "\n")
    text = text:gsub("(%(%s*%d[%d,%.]*%s*%))", "%1\n")                    -- a quantity ends an item, even on one line
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        local line = Trim(raw:gsub("^%s*%d+%s*\t", ""):gsub("\t", " "))
        line = Trim(line:gsub("^[Rr]eagents:?%s*x?%s*%d*", ""):gsub("^,", ""):gsub(",$", ""))
        local name, n = line:match("^(.-)%s*%(%s*(%d[%d,%.]*)%s*%)$")
        local qty = n and tonumber((n:gsub("[,%.]", ""))) or nil
        name = Trim(name or line)
        local icon, rest = name:match("^(%d+)%s*(%D.*)$")
        -- "30 Pound Catfish" is a name: a number followed by a space goes only when it is the quantity
        if icon and (tonumber(icon) == qty or name:find("^%d+[%a\128-\255]")) then name = rest end
        if name == "" and qty then
            if last and not last.sure then last.qty, last.sure = qty, true else bad[#bad + 1] = line end
        elseif name:find("^%d*$") or name:find("^x%s*%d*$") then
            -- nothing, the number of an icon, or the multiplier of the page
        elseif qty == 0 or (qty or 1) > 99999 or #name > 60 or name:find("[%(%)%[%]:;\"]") or name:find("%.$") or name:find("//", 1, true)
            or not name:find("[%a\128-\255]") then
            bad[#bad + 1] = line
            last = nil
        elseif byName[name:lower()] then
            byName[name:lower()].twice = true
            last = nil
        else
            last = { name = name, qty = qty or 1, sure = qty ~= nil }
            items[#items + 1], byName[name:lower()] = last, last
        end
    end
    return items, bad
end

-- base, or "base 2", "base 3"... when a list has that name.
function ns.FreeListName(shop, base)
    local used = {}
    for _, l in ipairs(shop.lists) do used[l.name] = true end
    if not used[base] then return base end
    local n = 2
    while used[base .. " " .. n] do n = n + 1 end
    return base .. " " .. n
end

-- A new list with these items, by their exact names. Returns the list, or nil and the reason.
function ns.ShopImport(shop, name, items)
    if #items == 0 then return nil, "No item to add." end
    local list, why = ns.ShopAddList(shop, name)
    if not list then return nil, why end
    for _, it in ipairs(items) do
        ns.ShopAddTerm(list, ns.MakeTerm({ name = it.name, exact = true, quantity = it.qty > 1 and it.qty or nil }))
    end
    return list
end

-- Most recent searches first, at most ten.
function ns.ShopRemember(shop, term)
    if not term or term == "" then return end
    local key = ns.TermKey(term)
    for i = #shop.recent, 1, -1 do
        if ns.TermKey(shop.recent[i]) == key then table.remove(shop.recent, i) end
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
