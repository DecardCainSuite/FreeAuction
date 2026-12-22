-- Free Auction - shopping: searches and shopping lists (v0.2).
-- A search is one browse query with the text (the same call the scan uses). It is refused while a scan
-- runs, because both read the same answer. Buying a commodity opens the game's own confirmation; the
-- player clicks it there. Equipment: the single auctions are listed, one is picked and confirmed in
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

local function IsCommodityKey(itemKey)
    if not (C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo) then return false end
    local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, itemKey)
    return ok and type(info) == "table" and info.isCommodity == true
end

-- Searches for a text. done(ok, message) once: with the results, or after TIMEOUT seconds.
-- private: a price check of the Sell page. It is not a recent search, and its rows go to ns.shop.market, so the
-- results of the Buy page stay.
function ns.SearchFor(term, done, private)
    done = done or function() end
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if term == "" then return done(false, "Type a search term.") end
    if ns.scanning then return done(false, "A scan is running: the search waits for it to finish.") end
    if ns.shop.searching then return done(false, "A search is already running.") end
    if ns.API.Throttled() then return ns.API.Defer(function() return ns.SearchFor(term, done, private) end, done) end
    local ok, err = ns.API.Search(term)
    if not ok then
        ns.Print(err)
        return done(false, err)
    end
    if not private then ns.ShopRemember(ns.Shop(), term) end
    local token = {}
    ns.shop.searching = { token = token, term = term, done = done, private = private }
    C_Timer.After(TIMEOUT, function()
        if ns.shop.searching and ns.shop.searching.token == token then
            ns.shop.searching = nil
            local msg = "No answer from the game to the search."
            ns.Print(msg)
            done(false, msg)
        end
    end)
    return true
end

-- Results of the last search: { itemID, name, price (lowest unit for commodities), qty, commodity }
local function BuildResults()
    local out = {}
    local entries = C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}
    for _, e in ipairs(entries) do
        -- Every browse row is kept, as Auctionator does: equipment rows often have no summary price
        -- (minPrice 0) and are opened through their listings. Price 0 means "see listings".
        local id = type(e) == "table" and type(e.itemKey) == "table" and tonumber(e.itemKey.itemID)
        if id then
            local price = tonumber(e.minPrice) or 0
            local qty = tonumber(e.totalQuantity) or 0
            local name = (C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(id))) or ("Item " .. id)
            out[#out + 1] = { itemID = id, name = name, price = price, qty = qty,
                              commodity = IsCommodityKey(e.itemKey), key = e.itemKey,
                              -- the game says whether one of my own listings is in this row (Auctionator's test)
                              own = e.containsOwnerItem and true or false }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Buys units of a commodity: opens the game's confirmation. Returns true, or false and the reason.
function ns.BuyCommodityUnits(itemID, qty, done)
    done = done or function() end
    qty = tonumber(qty)
    if not qty or qty < 1 or qty ~= math.floor(qty) then return done(false, "Invalid quantity.") end
    local ok, err = ns.API.BuyCommodity(itemID, qty)
    if not ok then
        ns.Print(err)
        ns.LogAction(ns.Store(), "purchase refused: " .. err, time())
        return done(false, err)
    end
    ns.LogAction(ns.Store(), ("commodity purchase requested: %d of item %d"):format(qty, itemID), time())
    done(true, "Confirm the purchase in the game window.")
end

-- ------------------------------------------------------------ equipment: single auctions

local function SameKey(a, b)
    return type(a) == "table" and type(b) == "table" and a.itemID == b.itemID
        and (a.itemLevel or 0) == (b.itemLevel or 0) and (a.itemSuffix or 0) == (b.itemSuffix or 0)
end

-- The single auctions of the last ITEM search for this key. Our own auctions are marked and cannot be bought.
local function ReadListings(itemKey, commodity)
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
            out[#out + 1] = { auctionID = info.auctionID, price = info.buyoutAmount, qty = info.quantity or 1,
                              mine = (info.containsOwnerItem or info.containsAccountItem) and true or false }
        end
    end
    table.sort(out, function(a, b) return a.price < b.price end)
    return out
end

-- Searches every term of a list, one after the other, and shows the merged results (one row per item and
-- kind). done(ok, message) is called once: at the end, or at the first refused or unanswered search.
function ns.SearchTerms(label, terms, done)
    done = done or function() end
    if #terms == 0 then return done(false, "This list has no term yet.") end
    local acc, seen, i = {}, {}, 0
    local function step()
        i = i + 1
        if i > #terms then
            ns.shop.results, ns.shop.term = acc, label
            done(true, #acc .. " result(s) for the list \"" .. label .. "\"")
            if ns.OnChanged then ns.OnChanged() end
            return
        end
        ns.SearchFor(terms[i], function(ok, msg)
            if not ok then return done(false, msg) end
            for _, r in ipairs(ns.shop.results or {}) do
                local k = tostring(r.itemID) .. ":" .. tostring(r.commodity)
                if not seen[k] then seen[k] = true; acc[#acc + 1] = r end
            end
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
    for _, r in ipairs(ReadListings(pick.key)) do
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

frame:SetScript("OnEvent", function(_, event, ...)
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
        local ok, rows = pcall(ReadListings, s.key, s.commodity)
        if not ok then return s.done(false, "Reading the listings failed: " .. tostring(rows)) end
        s.done(true, rows)
        return
    end
    if event ~= "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then return end
    local s = ns.shop.searching
    if not s then return end
    ns.shop.searching = nil
    local ok, res = pcall(BuildResults)
    if not ok then
        s.done(false, "Reading the results failed: " .. tostring(res))
        return
    end
    if s.private then ns.shop.market = res else ns.shop.results, ns.shop.term = res, s.term end
    s.done(true, #res .. " result(s) for \"" .. s.term .. "\"")
    if ns.OnChanged then ns.OnChanged() end
end)
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
pcall(frame.RegisterEvent, frame, "COMMODITY_SEARCH_RESULTS_UPDATED")
