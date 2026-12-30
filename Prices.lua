-- Free Auction - keeps the prices up to date from every answer of the auction house: the scan and the searches of
-- this addon, those of the game's own window and of other addons. Read only: this file never sends a request.
--
-- What can be trusted, and so is noted:
--   a row of search results   the game gives the lowest price of one variant, whatever the filters or the page
--   the offers of a commodity always listed cheapest first
--   the offers of an item     when they were asked cheapest first, or are all there

local ADDON, ns = ...

ns.prices = { rows = 0, offers = 0 }     -- what was read since the login, for /fah diag
ns.rivals = {}                           -- KeyText -> { price or false, time }: the lowest offer that is not mine

local asked = false              -- a search was sent and its first page is awaited
local cheapestFirst = {}         -- KeyText -> true when the offers were last asked by price
local sent = {}                  -- times of the last offer searches: the game takes about 100 a minute
local WINDOW, ROOM = 60, 90      -- the rest is left to the clicks of the player

local function Record()
    local record = ns.RealmRecord()
    if not record then
        record = { items = {}, count = 0 }
        ns.SetRealmRecord(nil, record)
    end
    record.items = record.items or {}
    return record
end

-- ------------------------------------------------------------ requests, from any window or addon

local function OnOfferSearch(itemKey, sorts)
    sent[#sent + 1] = GetTime()
    if type(itemKey) ~= "table" or not itemKey.itemID then return end
    local s = type(sorts) == "table" and sorts[1]
    local order = Enum and Enum.AuctionHouseSortOrder or {}
    cheapestFirst[ns.KeyText(itemKey)] = s and not s.reverseSort and s.sortOrder ~= nil
        and (s.sortOrder == order.Price or s.sortOrder == order.Buyout) or false
end

for _, name in ipairs({ "SendBrowseQuery", "SearchForItemKeys", "SearchForFavorites" }) do
    if C_AuctionHouse and C_AuctionHouse[name] then hooksecurefunc(C_AuctionHouse, name, function() asked = true end) end
end
for _, name in ipairs({ "SendSearchQuery", "SendSellSearchQuery" }) do
    if C_AuctionHouse and C_AuctionHouse[name] then hooksecurefunc(C_AuctionHouse, name, OnOfferSearch) end
end

-- Seconds to wait before one more automatic offer search (0: none).
function ns.OfferSearchWait()
    local now = GetTime()
    while sent[1] and now - sent[1] >= WINDOW do table.remove(sent, 1) end
    return #sent >= ROOM and sent[#sent - ROOM + 1] + WINDOW - now or 0
end

-- ------------------------------------------------------------ answers

local function ReadRows(rows)
    if type(rows) ~= "table" then return end
    local record, now = Record(), time()
    for _, e in ipairs(rows) do
        local id, price, qty = ns.SummaryPrice(e)
        if id and qty > 0 then
            ns.ObservePrice(record, id, ns.VariantOf(e.itemKey), price, qty, ns.IsCommodity(e.itemKey), now)
            ns.prices.rows = ns.prices.rows + 1
        end
    end
end

local function ReadCommodity(itemID)
    local rows = ns.ReadListings({ itemID = itemID }, true)
    if not rows[1] then return 0 end
    local qty, rival = 0, false
    for _, r in ipairs(rows) do
        qty = qty + r.qty
        local own = r.mine and r.own == 0 and r.qty or r.own
        if not rival and r.qty > own then rival = r.price end
    end
    local now = time()
    ns.ObservePrice(Record(), itemID, "0:0", rows[1].price, qty, true, now)
    ns.rivals[itemID .. ":0:0"] = { rival, now }
    ns.prices.offers = ns.prices.offers + 1
    return #rows
end

local function ReadItem(itemKey)
    local full = C_AuctionHouse.HasFullItemSearchResults and C_AuctionHouse.HasFullItemSearchResults(itemKey)
    local rows = ns.ReadListings(itemKey)
    if not full and not cheapestFirst[ns.KeyText(itemKey)] then return #rows end
    -- the game's Sell page asks for every variant at once: each offer then says which one it is
    local all = ns.VariantOf(itemKey) == "0:0"
    local found, now, record = {}, time(), Record()
    for _, r in ipairs(rows) do                   -- cheapest first
        if r.price > 0 then
            local v = ns.VariantOf(all and r.key or itemKey)
            local f = found[v]
            if not f then f = { price = r.price, qty = 0, rival = false }; found[v] = f end
            f.qty = f.qty + r.qty
            if not f.rival and not r.mine then f.rival = r.price end
        end
    end
    for v, f in pairs(found) do
        ns.ObservePrice(record, itemKey.itemID, v, f.price, f.qty, false, now)
        ns.rivals[itemKey.itemID .. ":" .. v] = { f.rival, now }
    end
    if #rows == 0 and full and C_AuctionHouse.HasSearchResults and C_AuctionHouse.HasSearchResults(itemKey) then
        ns.ForgetVariant(record, itemKey.itemID, ns.VariantOf(itemKey))
    end
    ns.prices.offers = ns.prices.offers + 1
    return #rows
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, arg)
    local ok, err = pcall(function()
        if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
            -- also sent when one row of an old search changes: the other rows are then as old as that search
            if not asked then return end
            asked = false
            local rows = C_AuctionHouse.GetBrowseResults() or {}
            ReadRows(rows)
            ns.PriceAnswer("rows", rows)
        elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
            ReadRows(arg)
        elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" or event == "AUCTION_HOUSE_CLOSED" then
            asked = false
        elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" and arg then
            ReadCommodity(arg)
            ns.PriceAnswer("offers", { itemID = arg }, true)
        elseif event == "ITEM_SEARCH_RESULTS_UPDATED" and type(arg) == "table" and arg.itemID then
            ReadItem(arg)
            ns.PriceAnswer("offers", arg)
        end
    end)
    if not ok then
        local db = ns.Store()
        db.errors = db.errors or {}
        table.insert(db.errors, { time = time(), event = event, err = tostring(err) })
        while #db.errors > 50 do table.remove(db.errors, 1) end
    end
end)
for _, ev in ipairs({ "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "AUCTION_HOUSE_CLOSED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
    pcall(frame.RegisterEvent, frame, ev)
end
