-- Free Auction - shopping: searches and shopping lists (v0.2).
-- A search is one browse query with the text (the same call the scan uses). It is refused while a scan
-- runs, because both read the same answer. Buying a commodity takes two clicks: the first asks the game for
-- its final price, the second accepts that price (the Buy page shows it). Equipment: the single auctions are listed, one is picked and confirmed in
-- the window, and the price is read again before the purchase.

local ADDON, ns = ...

local TIMEOUT = 10
local frame = CreateFrame("Frame")

ns.shop = { searching = nil, results = {}, term = nil }

-- Shopping lists and recent searches: account-wide, kept in FreeAuctionDB.shopping.
function ns.Shop()
    local db = ns.Store()
    db.shopping = db.shopping or { lists = {}, recent = {} }
    return db.shopping
end

-- A search reads its following pages too (the filters on price, item level and exact name apply to what was
-- read). A wide search stops after MAX_PAGES: ns.shop.capped says so.
local MAX_PAGES = 20
local Finish

-- Ends the search s with a message when the game stays silent for TIMEOUT seconds. Called again for each page.
local function Arm(s)
    local token = {}
    s.token = token
    C_Timer.After(TIMEOUT, function()
        if ns.shop.searching ~= s or s.token ~= token then return end
        if #s.list > 0 then return Finish(s, true) end     -- a page is missing: what was read is shown
        ns.shop.searching = nil
        local msg = "No answer from the game to the search."
        ns.Print(msg)
        s.done(false, msg)
    end)
end

-- Searches for a name, or for a term with filters (Logic.lua, ParseTerm).
-- done(ok, message) once: with the results, or after TIMEOUT seconds.
-- private: a price check of the Sell page. It is not a recent search, and its rows go to ns.shop.market, so the
-- results of the Buy page stay.
function ns.SearchFor(term, done, private)
    done = done or function() end
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if term == "" or not private and ns.TermKey(term) == "" then return done(false, "Type a name, or set a filter.") end
    -- the Sell page gives the name of an item as it is: nothing to read in it
    local filter = private and { name = term } or ns.ParseTerm(term)
    local why = ns.FilterProblem(filter)
    if why then return done(false, why) end
    if ns.scanning then return done(false, "A scan is running: the search waits for it to finish.") end
    if ns.shop.searching then return done(false, "A search is already running.") end
    if ns.API.Throttled() or ns.CheckBusy() then return ns.API.Defer(function() return ns.SearchFor(term, done, private) end, done) end
    local query, bad = ns.API.BrowseQuery(filter)
    if not query then return done(false, bad) end
    local ok, err = ns.API.Search(query)
    if not ok then
        ns.Print(err)
        return done(false, err)
    end
    if not private then ns.ShopRemember(ns.Shop(), term) end
    local s = { term = term, filter = filter, done = done, private = private, list = {}, pages = 1 }
    ns.shop.searching = s
    Arm(s)
    return true
end

-- What the game had not given yet when the row was read: its kind, its full name, its item level.
local function Complete(r)
    if r.commodity == nil or not r.fullName then
        local info = ns.API.KeyInfo(r.key)
        if info then r.commodity, r.fullName = info.isCommodity == true, info.itemName end
    end
    if not r.ilvl then r.ilvl = ns.API.KeyLevel(r.key) end
    return r
end
ns.CompleteRow = Complete

-- Results of a search: { itemID, name, fullName, ilvl, price (lowest unit for commodities), qty, commodity, filter }
-- commodity, fullName and ilvl are nil while the game loads the item.
local function BuildResults(entries, filter)
    local out = {}
    for _, e in ipairs(entries) do
        -- Every browse row is kept, as Auctionator does: equipment rows often have no summary price
        -- (minPrice 0) and are opened through their listings. Price 0 means "see listings".
        local id = type(e) == "table" and type(e.itemKey) == "table" and tonumber(e.itemKey.itemID)
        if id then
            local price = tonumber(e.minPrice) or 0
            local qty = tonumber(e.totalQuantity) or 0
            local name = (C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(id))) or ("Item " .. id)
            out[#out + 1] = Complete({ itemID = id, name = name, price = price, qty = qty, key = e.itemKey, filter = filter,
                              -- the game says whether one of my own listings is in this row (Auctionator's test)
                              own = e.containsOwnerItem and true or false })
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- The results that pass the filters of their own search, one row per item. Second value: how many rows still
-- wait for the game to give their name or item level; they appear when it does.
function ns.ShopRows()
    local out, seen, waiting = {}, {}, 0
    for _, r in ipairs(ns.shop.results or {}) do
        local key = r.key or {}
        local id = r.itemID .. ":" .. (key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0)
        if not seen[id] then
            local pass = ns.MatchRow(r.filter or {}, r)
            if pass == nil then pass = ns.MatchRow(r.filter, Complete(r)) end
            if pass then seen[id] = true; out[#out + 1] = r
            elseif pass == nil then waiting = waiting + 1 end
        end
    end
    return out, waiting
end

-- The quantity of a search changed after its results came: they follow it.
function ns.SetWanted(term)
    local key, want = ns.TermKey(term), ns.ParseTerm(term).quantity
    for _, r in ipairs(ns.shop.results or {}) do
        if r.filter and ns.TermKey(ns.MakeTerm(r.filter)) == key then r.filter.quantity = want end
    end
end

-- ------------------------------------------------------------ commodities: price, then confirmation

-- ns.shop.purchase = { itemID, qty, listed, state, unit, total, at, left, done }. One at a time. state:
--   "quote"   the game was asked for its final price
--   "ready"   the price is there and waits for the player (unit, total; at: when it came; left: seconds left)
--   "buying"  the player confirmed: the game was told to buy
--   "left"    given up before the price came: its answer is still awaited, so that it is not taken for the next one
local ANSWER = 10       -- seconds given to the game to answer
local SETTLE = 0.5      -- a click this soon after a price was aimed at something else (a double click on Buy now)

local function Changed() if ns.OnChanged then ns.OnChanged() end end
local function Log(text) ns.LogAction(ns.Store(), text, time()) end

-- The purchase p is over: done(ok, message) once.
local function Over(p, ok, msg)
    if ns.shop.purchase ~= p then return end
    ns.shop.purchase = nil
    if p.state ~= "left" then
        Log(("commodity purchase, item %d x%d: %s"):format(p.itemID, p.qty, msg))
        p.done(ok, msg)
    end
    Changed()
end

-- Ends p with a message when the game stays silent in its present state.
local function Await(p, msg)
    local token = {}
    p.token = token
    C_Timer.After(ANSWER, function()
        if p.token ~= token or ns.shop.purchase ~= p then return end
        if p.state == "quote" then ns.API.CancelCommodity() end
        Over(p, false, msg)
    end)
end

-- Once a second while a price waits for the player: the time left, and the end of the offer.
local function Countdown(p)
    if ns.shop.purchase ~= p or p.state ~= "ready" then return end
    p.left = ns.API.QuoteLeft()
    if p.left and p.left <= 0 then
        ns.API.CancelCommodity()
        return Over(p, false, "The price expired, nothing was bought. Click Buy now for a new one.")
    end
    C_Timer.After(1, function() Countdown(p) end)
    Changed()
end

-- First click: asks the final price of qty units. listed: the total on screen, to show a difference.
-- done(ok, message) is called once, when the purchase is made, refused or expired.
function ns.BuyCommodityUnits(itemID, qty, done, listed)
    done = done or function() end
    qty = tonumber(qty)
    if not qty or qty < 1 or qty ~= math.floor(qty) then return done(false, "Invalid quantity.") end
    if ns.shop.purchase then return done(false, "The game is still answering the last purchase.") end
    local p = { itemID = itemID, qty = qty, listed = listed, state = "quote", done = done }
    ns.shop.purchase = p
    local ok, err = ns.API.BuyCommodity(itemID, qty)
    if not ok then
        ns.Print(err)
        return Over(p, false, err)
    end
    Log(("commodity price requested: %d of item %d"):format(qty, itemID))
    Await(p, "The game gave no price, nothing was bought. Try again.")
end

-- Second click: buys at the price on screen. Must be called from the click itself.
function ns.ConfirmPurchase()
    local p = ns.shop.purchase
    if not p or p.state ~= "ready" or GetTime() - p.at < SETTLE then return end
    if GetMoney() < p.total then return end          -- the button says why
    local left = ns.API.QuoteLeft()
    if left and left <= 0 then return Countdown(p) end
    p.state = "buying"
    local ok, err = ns.API.ConfirmCommodity(p.itemID, p.qty)
    if not ok then
        ns.API.CancelCommodity()
        ns.Print(err)
        return Over(p, false, err)
    end
    Await(p, "No answer from the game. Check your gold and your mailbox before buying again.")
    Changed()
end

-- The player gives up, or leaves the item. A purchase already confirmed goes on. Returns true if one was given up.
function ns.DropPurchase()
    local p = ns.shop.purchase
    if not p or p.state == "buying" or p.state == "left" then return false end
    ns.API.CancelCommodity()
    Log(("commodity purchase cancelled: %d of item %d"):format(p.qty, p.itemID))
    if p.state == "quote" then p.state = "left" else ns.shop.purchase = nil end
    return true
end

local PURCHASE = {
    COMMODITY_PRICE_UPDATED = function(p, unit, total)
        if p.state == "left" then return Over(p) end
        if p.state == "buying" then return end
        unit, total = tonumber(unit), tonumber(total)
        if not total or total <= 0 then
            ns.API.CancelCommodity()
            return Over(p, false, "The game gave no price, nothing was bought. Try again.")
        end
        local first = p.state == "quote"
        p.state, p.unit, p.total, p.at = "ready", unit, total, GetTime()
        if first then Countdown(p) else Changed() end
    end,
    COMMODITY_PRICE_UNAVAILABLE = function(p)
        if p.state ~= "left" then ns.API.CancelCommodity() end
        Over(p, false, "These units are no longer available, nothing was bought.")
    end,
    COMMODITY_PURCHASE_SUCCEEDED = function(p)
        if p.state ~= "buying" then return end
        Over(p, true, ("Bought %d for %s. The items are in your mailbox."):format(p.qty, ns.Money(p.total)))
    end,
    COMMODITY_PURCHASE_FAILED = function(p)
        if p.state ~= "buying" then return end
        Over(p, false, "The game refused the purchase: the offers changed. Nothing was bought.")
    end,
    AUCTION_HOUSE_CLOSED = function(p)
        ns.DropPurchase()
        if p.state == "left" then ns.shop.purchase = nil end
    end,
}

-- ------------------------------------------------------------ equipment: single auctions

local function SameKey(a, b)
    return type(a) == "table" and type(b) == "table" and a.itemID == b.itemID
        and (a.itemLevel or 0) == (b.itemLevel or 0) and (a.itemSuffix or 0) == (b.itemSuffix or 0)
end

-- The single auctions of the last ITEM search for this key. Our own auctions are marked and cannot be bought.
function ns.ReadListings(itemKey, commodity)
    local out = {}
    if commodity then
        -- a commodity: one row per price, with the units offered at it (read as in Sales.lua and Auctionator)
        for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemKey.itemID) or 0 do
            local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemKey.itemID, i)
            if type(info) == "table" and info.unitPrice then
                local own = tonumber(info.numOwnerItems) or 0
                out[#out + 1] = { price = info.unitPrice, qty = info.quantity or 0, own = own,
                                  mine = own > 0 or (info.containsOwnerItem and true or false) }
            end
        end
        table.sort(out, function(a, b) return a.price < b.price end)
        return out
    end
    local n = C_AuctionHouse.GetNumItemSearchResults and C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
    for i = 1, n do
        local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
        if type(info) == "table" and info.auctionID and info.buyoutAmount then
            out[#out + 1] = { auctionID = info.auctionID, price = info.buyoutAmount, qty = info.quantity or 1, key = info.itemKey,
                              mine = (info.containsOwnerItem or info.containsAccountItem) and true or false }
        end
    end
    table.sort(out, function(a, b) return a.price < b.price end)
    return out
end

-- Searches every term of a list, one after the other, and shows the merged results. done(ok, message) is called once: at the end, or at the first refused or unanswered search.
function ns.SearchTerms(label, terms, done)
    done = done or function() end
    if #terms == 0 then return done(false, "This list has no term yet.") end
    local acc, capped, i = {}, false, 0
    local function step()
        i = i + 1
        if i > #terms then
            ns.shop.results, ns.shop.term, ns.shop.list, ns.shop.capped = acc, label, true, capped
            done(true, #acc .. " result(s) for the list \"" .. label .. "\"")
            if ns.OnChanged then ns.OnChanged() end
            return
        end
        ns.SearchFor(terms[i], function(ok, msg)
            if not ok then return done(false, msg) end
            for _, r in ipairs(ns.shop.results or {}) do acc[#acc + 1] = r end
            capped = capped or ns.shop.capped
            step()
        end)
    end
    step()
end

-- Lists the auctions of an item: single auctions, or the price steps of a commodity.
-- done(ok, rows | message). Refused during a scan or another search.
function ns.ListingsFor(itemKey, done, commodity)
    done = done or function() end
    if ns.scanning then return done(false, "A scan is running: wait for it to finish.") end
    if ns.shop.listing or ns.shop.searching then return done(false, "A search is already running.") end
    if ns.API.Throttled() then return ns.API.Defer(function() return ns.ListingsFor(itemKey, done, commodity) end, done) end
    local ok, err = ns.API.SearchItem(itemKey)
    if not ok then
        ns.Print(err)
        return done(false, err)
    end
    local token = {}
    ns.shop.listing = { key = itemKey, done = done, token = token, commodity = commodity and true or false }
    C_Timer.After(TIMEOUT, function()
        if ns.shop.listing and ns.shop.listing.token == token then
            ns.shop.listing = nil
            done(false, "No answer from the game to the listing search.")
        end
    end)
    return true
end

-- Buys one listing picked in the list. The listing is read again first: the purchase is refused if
-- the auction is gone, is ours, or its price changed since the player saw it.
function ns.BuyListing(pick, done)
    done = done or function() end
    if not pick or not pick.key or not pick.auctionID or not pick.price then return done(false, "No listing chosen.") end
    local found
    for _, r in ipairs(ns.ReadListings(pick.key)) do
        if r.auctionID == pick.auctionID then found = r end
    end
    if not found or found.mine then
        return done(false, "This listing no longer exists. Run the listing search again.")
    end
    if found.price ~= pick.price then
        return done(false, "The price changed (" .. ns.Money(found.price) .. "). Check the listing before buying.")
    end
    local ok, err = ns.API.PlaceBid(pick.auctionID, pick.price)
    if not ok then
        ns.Print(err)
        ns.LogAction(ns.Store(), "purchase refused: " .. err, time())
        return done(false, err)
    end
    ns.LogAction(ns.Store(), ("purchase of a listing at %s (auction %s)"):format(ns.Money(pick.price), tostring(pick.auctionID)), time())
    done(true, "Purchase sent to the game for " .. ns.Money(pick.price) .. ".")
end

-- The search s is over: capped when pages were left unread.
function Finish(s, capped)
    ns.shop.searching = nil
    local ok, res = pcall(BuildResults, s.list, s.filter)
    if not ok then return s.done(false, "Reading the results failed: " .. tostring(res)) end
    if s.private then
        ns.shop.market = res
    else
        ns.shop.results, ns.shop.term, ns.shop.list, ns.shop.capped = res, s.term, false, capped or false
    end
    s.done(true, #res .. " result(s) for \"" .. s.term .. "\"")
    if ns.OnChanged then ns.OnChanged() end
end

-- A page arrived: the next one is asked when there is one. A price check of the Sell page reads the first only.
local function PageRead(s)
    if s.private or ns.API.BrowseDone() then return Finish(s) end
    if s.pages >= MAX_PAGES then return Finish(s, true) end
    s.token = nil                    -- the wait for the game's queue has its own limit (Defer)
    if ns.OnChanged then ns.OnChanged() end
    ns.API.Defer(function()
        if ns.shop.searching ~= s then return end
        s.pages = s.pages + 1
        Arm(s)
        if not ns.API.MoreResults() then Finish(s, true) end
    end, function() if ns.shop.searching == s then Finish(s, true) end end)
end

frame:SetScript("OnEvent", function(_, event, ...)
    if PURCHASE[event] then
        local p = ns.shop.purchase
        if p then PURCHASE[event](p, ...) end
        return
    end
    if event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        local s = ns.shop.listing
        local key = ...
        if not s then return end
        if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
            if not s.commodity or key ~= s.key.itemID then return end
        elseif s.commodity or not SameKey(key, s.key) then
            return
        end
        ns.shop.listing = nil
        local ok, rows = pcall(ns.ReadListings, s.key, s.commodity)
        if not ok then return s.done(false, "Reading the listings failed: " .. tostring(rows)) end
        s.done(true, rows)
        return
    end
    local s = ns.shop.searching
    if not s then return end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        s.list = {}
        for _, e in ipairs(C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}) do s.list[#s.list + 1] = e end
        PageRead(s)
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        for _, e in ipairs((...) or {}) do s.list[#s.list + 1] = e end
        PageRead(s)
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        ns.shop.searching = nil
        s.done(false, "The auction house could not run this search.")
        if ns.OnChanged then ns.OnChanged() end
    end
end)
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_FAILURE")
pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
pcall(frame.RegisterEvent, frame, "COMMODITY_SEARCH_RESULTS_UPDATED")
for event in pairs(PURCHASE) do pcall(frame.RegisterEvent, frame, event) end
