-- Free Auction - reads the current price of my running auctions, for the My auctions page.
-- Up to 50 items leave in one request. An item is then asked on its own when that answer does not settle it: no row
-- for it, no price, or a lowest offer that is one of mine. One request at a time, only while the page is on screen,
-- and after whatever the player asked: a posting, a cancel, a purchase, a search or a scan.
-- The prices are noted by Prices.lua; this file only decides what to ask next.

local ADDON, ns = ...

local ANSWER = 8            -- seconds given to the game to answer
local POLL = 0.25           -- between two looks at an auction house that is busy
local GAP, GAP_PICKED = 0.1, 1.5     -- after an item asked on its own; longer when an auction is selected, so that
                                     -- Cancel stays available
local TRIES = 2             -- an item without an answer is asked twice

ns.check = {
    queue = {},             -- { key, text, since, single, tries }: what is still to read
    flight = nil,           -- the request that waits for its answer: { list, rows (true for a request of several) }
    total = 0,              -- items of this check, those read included
    failed = {},            -- KeyText -> true: the game gave no answer
    stale = {},             -- KeyText -> time: when my auctions of this item changed; an older price can be mine
    want = nil,             -- the oldest price accepted, in seconds, once my auctions are read
    stats = { rows = 0, offers = 0, silent = 0, dropped = 0 },
}
local check = ns.check
local signs                 -- KeyText -> my prices for this item, to see what changed
local noRows = false        -- the request of several items got no answer: one by one until the auction house closes
local silent = 0            -- requests in a row without an answer
local waiting = false       -- a timer will look at the queue again
local Step

local function Changed() if ns.OnChanged then ns.OnChanged() end end

-- True while the answer of a request of several items is awaited: a search or a scan would take it for its own.
function ns.CheckBusy() return check.flight ~= nil and check.flight.rows == true end

local function Unit(a) return a.buyout or a.bid or 0 end
local function Running(a) return a.status ~= 1 and a.key ~= nil end

-- Where an auction of mine stands: { low, age, pos, pct, checked, checking, failed }.
--   low, age  the lowest price known and its age in seconds
--   checked   it was read since the auction house was opened; pos ("best" or "under") and pct are given only then
function ns.OwnedPosition(a, now)
    local text = a.key and ns.KeyText(a.key)
    local record = ns.RealmRecord()
    local low, age, commodity = ns.LookupPrice(record, a.itemID, now, a.key and ns.VariantOf(a.key))
    local out = { low = low, age = age, failed = text and check.failed[text] }
    for _, e in ipairs(check.queue) do if e.text == text then out.checking = true end end
    if not low or not text or not ns.ahOpenedAt or now - age < math.max(ns.ahOpenedAt, check.stale[text] or 0) then return out end
    local unit = Unit(a)
    if low < unit then
        -- the lowest offer can be another auction of mine: only the offers of the others count
        for _, o in ipairs(ns.CharState().owned or {}) do
            if Running(o) and ns.KeyText(o.key) == text and Unit(o) == low then
                local r = ns.rivals[commodity and a.itemID .. ":0:0" or text]
                if not r or r[2] < now - age then return out end           -- not known yet
                if r[1] then low, out.low = r[1], r[1] else low = unit end
                break
            end
        end
    end
    out.checked = true
    out.pos, out.pct = ns.PositionOf(unit, low)
    return out
end

-- ------------------------------------------------------------ the queue

-- An item is settled when all my auctions of it have a position from a price read since it was asked.
local function Settled(e)
    local now = time()
    for _, a in ipairs(ns.CharState().owned or {}) do
        if Running(a) and ns.KeyText(a.key) == e.text then
            local p = ns.OwnedPosition(a, now)
            if not p.checked or now - p.age < e.since then return false end
        end
    end
    return true
end

-- Leaves in the queue what is still to read.
local function Prune()
    for i = #check.queue, 1, -1 do
        local e = check.queue[i]
        if Settled(e) then
            check.failed[e.text] = nil
            table.remove(check.queue, i)
        end
    end
end

local function GiveUp(e)
    check.failed[e.text] = true
    for i = #check.queue, 1, -1 do if check.queue[i] == e then table.remove(check.queue, i) end end
end

-- The request in flight is over: answered, or not.
local function Landed(answered)
    local f = check.flight
    check.flight = nil
    if answered then silent = 0 else silent = silent + 1 end
    Prune()
    for _, e in ipairs(f.list) do
        if f.rows then
            e.single = true
        else
            e.tries = e.tries + 1
            if e.tries >= TRIES and not Settled(e) then GiveUp(e) end
        end
    end
    if silent >= 3 then
        while check.queue[1] do GiveUp(check.queue[1]) end
        ns.LogAction(ns.Store(), "price check stopped: the auction house does not answer", time())
    end
    Changed()
end

local function Later(seconds)
    if waiting then return end
    waiting = true
    C_Timer.After(seconds, function() waiting = false; Step() end)
end

-- Something the player asked for is under way.
local function Occupied()
    local shop, sell = ns.shop, ns.sell
    return ns.scanning or shop.searching or shop.listing or shop.purchase or sell.waiting or sell.cancelling
        or sell.ownedWaiting or ns.API.Throttled()
end

local function Send(list, rows)
    local f = { list = list, rows = rows }
    check.flight = f
    local ok, err
    if rows then
        local keys = {}
        for i, e in ipairs(list) do keys[i] = e.key end
        check.stats.rows = check.stats.rows + 1
        ok, err = ns.API.SearchKeys(keys)
    else
        check.stats.offers = check.stats.offers + 1
        ok, err = ns.API.SearchItem(list[1].key)
    end
    if not ok then
        ns.LogAction(ns.Store(), "price check: " .. tostring(err), time())
        if rows then noRows = true end
        Landed(false)
        return Later(GAP)
    end
    C_Timer.After(ANSWER, function()
        if check.flight ~= f then return end
        check.stats.silent = check.stats.silent + 1
        if rows then
            noRows = true
            ns.LogAction(ns.Store(), ("price check: no answer for %d items at once, reading them one by one"):format(#list), time())
        end
        Landed(false)
        Later(GAP)
    end)
end

function Step()
    if check.flight or #check.queue == 0 then return end
    if not (ns.AHShownPage and ns.AHShownPage() == "mine") then return end      -- goes on when the page is shown again
    if Occupied() then return Later(POLL) end
    Prune()                                       -- a late answer, or a search made meanwhile
    if #check.queue == 0 then return Changed() end

    if not noRows and ns.API.Has("SearchForItemKeys") then
        local list = {}
        for _, e in ipairs(check.queue) do
            if not e.single and #list < ns.API.MAX_KEYS then list[#list + 1] = e end
        end
        if #list > 1 then return Send(list, true) end
    end
    local e = check.queue[1]
    local wait = ns.OfferSearchWait()
    if wait > 0 then return Later(wait + 0.1) end
    -- the game often ignores the search of an item it has not loaded yet; asking what it is loads it (Auctionator)
    if not ns.API.KeyInfo(e.key) and e.loading < 12 then
        e.loading = e.loading + 1
        return Later(POLL)
    end
    Send({ e })
end

-- Prices.lua has read an answer. kind "rows": search results; "offers": the offers of one item.
function ns.PriceAnswer(kind, what, commodity)
    local f = check.flight
    if not f then                                 -- the answer to a search of the player can settle items too
        local before = #check.queue
        Prune()
        if #check.queue ~= before then Changed() end
        return
    end
    if (kind == "rows") ~= (f.rows == true) then return end
    if f.rows then
        local ids = {}
        for _, e in ipairs(f.list) do ids[e.key.itemID] = true end
        for _, r in ipairs(what) do
            if not (r.itemKey and ids[r.itemKey.itemID]) then return end          -- the answer to another search
        end
    else
        local key = f.list[1].key
        if what.itemID ~= key.itemID or not commodity and ns.KeyText(what) ~= f.list[1].text then return end
    end
    Landed(true)
    if f.rows then Step() else Later(check.picked and GAP_PICKED or GAP) end
end

-- Reads the price of my running auctions again, but for those read less than maxAge seconds ago (0: all of them).
function ns.CheckPrices(maxAge)
    if not ns.ahOpen then return end
    local now, known = time(), {}
    if #check.queue == 0 then check.total, silent = 0, 0 end
    for _, e in ipairs(check.queue) do known[e.text] = true end
    for _, a in ipairs(ns.CharState().owned or {}) do
        local text = Running(a) and ns.KeyText(a.key)
        if text and not known[text] then
            local p = ns.OwnedPosition(a, now)
            local again = maxAge == math.huge and check.failed[text]      -- no answer: only asked again by the player
            if not again and (maxAge == 0 or not p.checked or p.age > maxAge) then
                known[text] = true
                check.failed[text] = nil
                check.total = check.total + 1
                check.queue[#check.queue + 1] = { key = a.key, text = text, since = now, tries = 0, loading = 0 }
            end
        end
    end
    Step()
end

-- The list of my auctions has just been read (Sell.lua).
function ns.OwnedRead()
    local now = {}
    for _, a in ipairs(ns.CharState().owned or {}) do
        if Running(a) then
            local text = ns.KeyText(a.key)
            now[text] = now[text] or {}
            table.insert(now[text], Unit(a))
        end
    end
    for text, list in pairs(now) do
        table.sort(list)
        now[text] = table.concat(list, ",")
        if signs and signs[text] ~= now[text] then check.stale[text] = time() end
    end
    signs = now
    local want = check.want
    check.want = nil
    ns.CheckPrices(want or math.huge)
end

-- Text of the check under way, or nil: "Checking prices: 12 of 30"
function ns.CheckProgress()
    if #check.queue == 0 then return nil end
    return ("Checking current prices: %d of %d"):format(check.total - #check.queue, check.total)
end

function ns.DiagnosePrices(say)
    local s = check.stats
    say(("prices read since login: %d search rows, %d offer lists"):format(ns.prices.rows, ns.prices.offers))
    say(("undercut check: %d requests of several items, %d of one item, %d without an answer, %d dropped by the game"):format(
        s.rows, s.offers, s.silent, s.dropped))
    local bad = {}
    for text in pairs(check.failed) do bad[#bad + 1] = text end
    say(("undercut check: %d left to read%s%s"):format(#check.queue, noRows and ", one by one (no answer to a request of several items)" or "",
        #bad > 0 and ", no answer for " .. table.concat(bad, " ") or ""))
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
frame:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_CLOSED" then
        check.queue, check.flight, check.total, check.failed, check.stale, check.want, check.picked = {}, nil, 0, {}, {}, nil, nil
        signs, noRows, silent = nil, false, 0
    elseif check.flight then                 -- the game refused the request: asked again a little later
        check.stats.dropped = check.stats.dropped + 1
        silent = silent + 1
        check.flight = nil
        if silent >= 3 then
            while check.queue[1] do GiveUp(check.queue[1]) end
            return Changed()
        end
        Later(1)
    end
end)
