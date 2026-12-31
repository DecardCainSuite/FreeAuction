-- Free Auction - every call to the game's auction house, in one place.
-- The calls follow what Auctionator and TradeSkillMaster call on this client (Forever 1.60.1); the
-- sources are named next to each one. A call the client lacks is reported as such, never guessed.
-- /fah diag prints the state of all of them (ns.API.Diagnose).

local ADDON, ns = ...

ns.API = {}
local API = ns.API

-- Calls this addon makes, for the diagnostic. Source: where the same call is used in the code we read.
API.CALLS = {
    { "SendBrowseQuery",              "Scan, shopping (FreeAuction, Auctionator)" },
    { "RequestMoreBrowseResults",     "Scan (FreeAuction)" },
    { "GetBrowseResults",             "Scan, shopping (FreeAuction)" },
    { "HasFullBrowseResults",         "Scan (FreeAuction)" },
    { "IsThrottledMessageSystemReady","Throttle, all actions (FreeAuction, Auctionator, TSM)" },
    { "GetItemKeyInfo",               "Commodity test (FreeAuction, Auctionator)" },
    { "IsSellItemValid",              "Bags: can this item be sold here (TSM IsSellable, the game's Sell page)" },
    { "GetAvailablePostCount",        "Units one posting can take, all stacks (the game's Sell page)" },
    { "GetItemCommodityStatus",       "Post: item or commodity (TSM AuctionHouseWrapper.PostAuction)" },
    { "PostItem",                     "Post an item (TSM PostItem:Start)" },
    { "PostCommodity",                "Post a commodity (TSM PostCommodity:Start)" },
    { "CalculateItemDeposit",         "Deposit before posting (TSM)" },
    { "CalculateCommodityDeposit",    "Deposit before posting, commodity (TSM)" },
    { "QueryOwnedAuctions",           "My auctions (TSM QueryOwnedAuctions, Auctionator)" },
    { "GetNumOwnedAuctions",          "My auctions (TSM, Auctionator)" },
    { "GetOwnedAuctionInfo",          "My auctions (TSM, Auctionator)" },
    { "CancelAuction",                "Cancel (TSM, Auctionator: protected call)" },
    { "StartCommoditiesPurchase",     "Commodity purchase (TSM, Auctionator)" },
    { "PlaceBid",                     "Bid or buyout (TSM, FreeAuction hook)" },
    { "ConfirmCommoditiesPurchase",   "Commodity purchase, at the price confirmed by the player (TSM, the game's own dialog)" },
    { "CancelCommoditiesPurchase",    "Commodity purchase given up (the game's own dialog)" },
    { "GetQuoteDurationRemaining",    "Commodity purchase, time left on the price (TSM, the game's own dialog)" },
    { "SendSearchQuery",              "Offers of one item (Auctionator, TSM)" },
    { "SearchForItemKeys",            "Prices of up to 50 items in one request (WaylaidCost on Forever, TSM)" },
    { "GetNumItemSearchResults",      "Offers of one item (Auctionator, TSM)" },
    { "GetItemSearchResultInfo",      "Offers of one item (Auctionator, TSM)" },
    { "HasFullItemSearchResults",     "Offers listed by another window: all there or not (WaylaidCost, TSM)" },
    { "GetAuctionInfoByID",           "Bid or buyout, read before it is placed (FreeAuction)" },
    { "GetNumCommoditySearchResults", "Commodity cost (FreeAuction)" },
    { "GetCommoditySearchResultInfo", "Commodity cost (FreeAuction)" },
}

-- ------------------------------------------------------------ availability

function API.Has(name)
    return C_AuctionHouse ~= nil and type(C_AuctionHouse[name]) == "function"
end

-- Names of the calls this client does not have.
function API.Missing()
    local out = {}
    for _, c in ipairs(API.CALLS) do
        if not API.Has(c[1]) then out[#out + 1] = c[1] end
    end
    return out
end

-- Calls a game function; returns true and its results, or false and the error text.
local function Try(fn, ...)
    local res = { pcall(fn, ...) }
    if not res[1] then return false, tostring(res[2]) end
    return true, res[2], res[3], res[4]
end
API.Try = Try

-- Posting, cancelling and buying are protected: the game takes them only from the click itself, never later from a
-- timer. A refused call raises no error, so pcall says it worked: the game names the addon in an event instead, sent
-- during the call. Returns true, or false and the reason.
local blocked
local watch = CreateFrame("Frame")
pcall(watch.RegisterEvent, watch, "ADDON_ACTION_FORBIDDEN")
pcall(watch.RegisterEvent, watch, "ADDON_ACTION_BLOCKED")
watch:SetScript("OnEvent", function(_, _, addon) if addon == ADDON then blocked = true end end)
local function Protected(fn, ...)
    blocked = false
    local ok, err = Try(fn, ...)
    if ok and blocked then return false, "the action was blocked, nothing was sent. Click again." end
    return ok, err
end

API.BUSY = "The auction house is busy for a moment, nothing was sent. Click again."

function API.Throttled()
    if not API.Has("IsThrottledMessageSystemReady") then return false end
    return not C_AuctionHouse.IsThrottledMessageSystemReady()
end

-- For searches only: a protected action would be blocked here (see Protected).
-- Waits while the game is busy, then calls again(), which runs the search. After about 10 s it reports
-- done(false, message) instead. Used instead of refusing at once, which left the player to retry by hand.
local pending = {}
function API.Defer(again, done)
    local tries, over = 0, false
    local function try()
        -- a price check on its way answers with the same event as a search: it is waited for
        if over or API.Throttled() or ns.CheckBusy() then return over end
        over = true
        again()
        return true
    end
    local function step()
        if try() then return end
        tries = tries + 1
        if tries >= 20 then
            over = true
            return done(false, "The auction house stayed busy for 10 seconds. Try again.")
        end
        pending[#pending + 1] = try
        C_Timer.After(0.5, step)
    end
    step()
end

-- The game says when it takes requests again (Auctionator listens to the same event): what waits leaves at once, and the
-- buttons light up again. The timers of Defer and ns.Ready are only there in case the event does not come.
local flushing = false
local function Flush()
    flushing = false
    if API.Throttled() then return end
    local list = pending
    pending = {}
    for _, try in ipairs(list) do try() end
    ns.ReadyAgain()
end
local ready = CreateFrame("Frame")
pcall(ready.RegisterEvent, ready, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
ready:SetScript("OnEvent", function()
    if flushing then return end
    flushing = true
    C_Timer.After(0, Flush)
end)

-- ------------------------------------------------------------ bags

-- the backpack, its four bags, and the reagent bag (materials, which sell best, are often there)
local BAG_IDS = { 0, 1, 2, 3, 4, (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or 5 }

local function NameFromLink(link)
    if not link then return nil end
    return link:match("%[(.-)%]")
end

-- Every item of the bags, one row per slot.
-- Each row: { bag, slot, itemID, name, link, count, bound, commodity (true, false or nil when unknown),
--   refused (the game says it cannot be sold: a junkbox, a damaged weapon...), postable (units one posting can take) }
function API.BagItems()
    local out = {}
    if not C_Container or not C_Container.GetContainerNumSlots then return out end
    for _, bag in ipairs(BAG_IDS) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            local link = C_Container.GetContainerItemLink(bag, slot)
            if link then
                local info = C_Container.GetContainerItemInfo(bag, slot) or {}
                local itemID = select(1, C_Item.GetItemInfoInstant(link))
                local row = { bag = bag, slot = slot, itemID = itemID, link = link,
                              name = NameFromLink(link) or ("Item " .. tostring(itemID)),
                              count = info.stackCount or 1, bound = info.isBound and true or false }
                if not row.bound and API.Has("GetItemCommodityStatus") and ItemLocation then
                    local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
                    if ok and loc and loc:IsValid() then
                        if API.Has("IsSellItemValid") then
                            -- false: no error message on screen, it is only a question
                            local asked, valid = Try(C_AuctionHouse.IsSellItemValid, loc, false)
                            row.refused = asked and valid == false
                        end
                        if not row.refused and API.Has("GetAvailablePostCount") then
                            local asked, n = Try(C_AuctionHouse.GetAvailablePostCount, loc)
                            row.postable = asked and tonumber(n) or nil
                        end
                        local ok2, status = Try(C_AuctionHouse.GetItemCommodityStatus, loc)
                        if ok2 and Enum and Enum.ItemCommodityStatus then
                            if status == Enum.ItemCommodityStatus.Commodity then row.commodity = true
                            elseif status == Enum.ItemCommodityStatus.Item then row.commodity = false end
                        end
                    end
                end
                out[#out + 1] = row
            end
        end
    end
    return out
end

-- The items that can be sold, one row per item (its first stack), and the same rows by item id. Added to each row:
-- total, the units of all its stacks, and max, the most one posting can take. The game takes a commodity from all
-- the stacks in one posting; other items are posted one at a time.
function API.SellRows()
    local out, byID = {}, {}
    for _, row in ipairs(API.BagItems()) do
        if row.itemID and not row.bound and not row.refused then
            local first = byID[row.itemID]
            if first then
                first.total = first.total + row.count
            else
                row.total = row.count
                byID[row.itemID] = row
                out[#out + 1] = row
            end
        end
    end
    for _, row in ipairs(out) do
        row.max = row.commodity and ((row.postable or 0) > 0 and row.postable or row.total) or 1
    end
    return out, byID
end

-- The row of an item, read again just before posting (the bags may have changed).
function API.FindBagRow(itemID)
    local _, byID = API.SellRows()
    return byID[itemID]
end

-- ------------------------------------------------------------ posting

-- Deposit the game asks for this posting (hours: 2, 8 or 24). Returns the copper amount, or nil and the reason.
-- The house that is open: the side of its auctioneer, "Neutral" when it has none. nil when it cannot be told.
function API.House()
    if not ns.ahOpen or not (UnitExists and UnitFactionGroup) then return nil end
    local ok, there = pcall(UnitExists, "npc")
    if not ok or not there then return nil end
    local fine, side = pcall(UnitFactionGroup, "npc")
    if not fine or (issecretvalue and issecretvalue(side)) then return nil end
    return (side == "Horde" or side == "Alliance") and side or "Neutral"
end

function API.Deposit(bag, slot, commodity, hours, qty)
    local duration = ns.DurationIndex(hours)
    if not duration then return nil, "Duration refused: " .. tostring(hours) .. " h." end
    if not ItemLocation then return nil, "ItemLocation is not available on this client." end
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if not loc:IsValid() then return nil, "The item is no longer in the bag." end
    local ok, value
    if commodity then
        if not API.Has("CalculateCommodityDeposit") then return nil, "CalculateCommodityDeposit is not available on this client." end
        ok, value = Try(function() return C_AuctionHouse.CalculateCommodityDeposit(C_Item.GetItemID(loc), duration, qty) end)
    else
        if not API.Has("CalculateItemDeposit") then return nil, "CalculateItemDeposit is not available on this client." end
        ok, value = Try(C_AuctionHouse.CalculateItemDeposit, loc, duration, qty)
    end
    if not ok then return nil, "Deposit calculation refused by the game: " .. tostring(value) end
    return tonumber(value)
end

-- Posts from the bag slot. Only the game's answer (AUCTION_HOUSE_AUCTION_CREATED) says it worked:
-- the caller waits for it. Returns true, or false and the reason.
-- Price and quantity are sent exactly as given: nothing is rounded or changed here.
function API.Post(bag, slot, commodity, hours, qty, price)
    local duration = ns.DurationIndex(hours)
    if not duration then return false, "Duration refused: " .. tostring(hours) .. " h." end
    if not price or price < 1 or price ~= math.floor(price) then return false, "Price refused before sending." end
    if not qty or qty < 1 or qty ~= math.floor(qty) then return false, "Quantity refused before sending." end
    if not ItemLocation then return false, "ItemLocation is not available on this client." end
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if not loc:IsValid() then return false, "The item is no longer in the bag." end
    local ok, err
    if commodity then
        if not API.Has("PostCommodity") then return false, "PostCommodity is not available on this client." end
        ok, err = Protected(C_AuctionHouse.PostCommodity, loc, duration, qty, price)
    else
        if not API.Has("PostItem") then return false, "PostItem is not available on this client." end
        -- bid nil, buyout = price: the same shape TSM sends when it posts with a buyout only
        ok, err = Protected(C_AuctionHouse.PostItem, loc, duration, qty, nil, price)
    end
    if not ok then return false, "The game refused the posting: " .. tostring(err) end
    return true
end

-- ------------------------------------------------------------ my auctions

-- One sort only, the call Auctionator makes on Forever (Source_ModernAH/Tabs/DataProviders/Cancelling.lua).
local OWNER_SORTS = {
    { sortOrder = 1, reverseSort = false },
}

-- Asks the game for my auctions. The answer comes as OWNED_AUCTIONS_UPDATED.
function API.QueryOwned()
    if not API.Has("QueryOwnedAuctions") then return false, "QueryOwnedAuctions is not available on this client." end
    local ok, err = Try(C_AuctionHouse.QueryOwnedAuctions, OWNER_SORTS)
    if not ok then return false, "Reading my auctions refused: " .. tostring(err) end
    return true
end

-- My auctions as the game lists them now. Each: { auctionID, itemID, name, quantity, buyout, bid, timeLeft, status }
function API.OwnedList()
    local out = {}
    if not API.Has("GetNumOwnedAuctions") or not API.Has("GetOwnedAuctionInfo") then return out end
    local n = C_AuctionHouse.GetNumOwnedAuctions() or 0
    for i = 1, n do
        local info = C_AuctionHouse.GetOwnedAuctionInfo(i)
        if info and info.auctionID and info.itemKey and info.itemKey.itemID then
            local itemID = info.itemKey.itemID
            local k = info.itemKey
            out[#out + 1] = { auctionID = info.auctionID, itemID = itemID,
                              key = { itemID = itemID, itemLevel = k.itemLevel or 0, itemSuffix = k.itemSuffix or 0,
                                      battlePetSpeciesID = k.battlePetSpeciesID or 0 },
                              name = (C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(itemID))) or ("Item " .. itemID),
                              quantity = info.quantity or 1, buyout = info.buyoutAmount, bid = info.bidAmount,
                              timeLeft = info.timeLeftSeconds, status = info.status }
        end
    end
    return out
end

-- Cancels one of my auctions. The answer comes as AUCTION_CANCELED with the same id.
-- The game then sends the item back by mail, never to the bags.
function API.Cancel(auctionID)
    if not API.Has("CancelAuction") then return false, "CancelAuction is not available on this client." end
    local ok, err = Protected(C_AuctionHouse.CancelAuction, auctionID)
    if not ok then return false, "Cancel refused by the game: " .. tostring(err) end
    return true
end

-- ------------------------------------------------------------ shopping

-- The categories of the auction house, as the game's own window lists them: { { name, filters, subCategories } }.
-- Auctionator reads the same table. Entries that cannot be searched (no class filter) are left out.
function API.Categories(parent)
    local out = {}
    local list = parent and parent.subCategories or not parent and AuctionCategories or nil
    for _, c in ipairs(type(list) == "table" and list or {}) do
        if c.name and type(c.filters) == "table" and #c.filters > 0 then out[#out + 1] = c end
    end
    return out
end

-- The categories along a path ("Armor/Cloth/Head"): { Armor, Cloth, Head }, or nil when the game has no such path.
function API.CategoryPath(path)
    if not path or path == "" then return {} end
    local function Walk(parent, prefix)
        for _, c in ipairs(API.Categories(parent)) do
            local here = prefix .. c.name
            if here == path then return { c } end
            if path:sub(1, #here + 1) == here .. "/" then
                local rest = Walk(c, here .. "/")
                if rest then table.insert(rest, 1, c); return rest end
            end
        end
    end
    return Walk(nil, "")
end

local RARITY = { [0] = "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality", "ArtifactQuality" }

-- The filters the game applies itself, in the form SendBrowseQuery takes (Auctionator, DirectSearchProviderMixin).
-- Returns the query, or nil and the reason.
function API.BrowseQuery(f)
    local q = { searchString = f.name or "", sorts = {}, filters = {}, itemClassFilters = {}, minLevel = f.minLevel, maxLevel = f.maxLevel }
    if f.category then
        local path = API.CategoryPath(f.category)
        if not path or #path == 0 then return nil, "The game has no category \"" .. f.category .. "\"." end
        q.itemClassFilters = path[#path].filters
    end
    if f.quality then
        local flag = RARITY[f.quality] and Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter[RARITY[f.quality]]
        if flag == nil then return nil, "The game cannot filter on this rarity." end
        q.filters = { flag }
    end
    return q
end

-- What the game knows of a browse row: commodity or not, and its full name ("... of the Bear").
-- nil while it is still loading (ITEM_KEY_ITEM_INFO_RECEIVED comes later).
function API.KeyInfo(itemKey)
    if not API.Has("GetItemKeyInfo") then return nil end
    local ok, info = Try(C_AuctionHouse.GetItemKeyInfo, itemKey)
    return ok and type(info) == "table" and info or nil
end

-- Item level of a browse row: the row's own one, else the base level of the item. nil while it is loading.
function API.KeyLevel(itemKey)
    local level = tonumber(itemKey.itemLevel)
    if level and level > 0 then return level end
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local ok, _, _, _, base = pcall(C_Item.GetItemInfo, itemKey.itemID)
    return ok and tonumber(base) or nil
end

-- More pages of the last search. True when everything has been read.
function API.BrowseDone()
    if not (API.Has("HasFullBrowseResults") and API.Has("RequestMoreBrowseResults")) then return true end
    local ok, full = Try(C_AuctionHouse.HasFullBrowseResults)
    return not ok or full and true or false
end
function API.MoreResults() return Try(C_AuctionHouse.RequestMoreBrowseResults) end

-- Search through the browse query, the one the scan already uses. what: a name, or a query of API.BrowseQuery.
-- Answer: BROWSE_RESULTS_UPDATED.
function API.Search(what)
    local query = type(what) == "table" and what or { searchString = what or "", sorts = {}, filters = {}, itemClassFilters = {} }
    if not API.Has("SendBrowseQuery") then return false, "SendBrowseQuery is not available on this client." end
    local ok, err = Try(C_AuctionHouse.SendBrowseQuery, query)
    if not ok then return false, "Search refused by the game: " .. tostring(err) end
    return true
end

-- Lists the auctions of an item, cheapest first: the call Auctionator and TSM use. The answer comes as
-- ITEM_SEARCH_RESULTS_UPDATED with the item key, or COMMODITY_SEARCH_RESULTS_UPDATED with the item id.
function API.SearchItem(itemKey)
    if not API.Has("SendSearchQuery") then return false, "SendSearchQuery is not available on this client." end
    local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    local ok, err = Try(C_AuctionHouse.SendSearchQuery, itemKey, sorts, false)
    if not ok then return false, "Listing search refused by the game: " .. tostring(err) end
    return true
end

-- The lowest price of several items in one request (50 at most, as WaylaidCost sends on Forever). The answer comes as
-- AUCTION_HOUSE_BROWSE_RESULTS_UPDATED, one row per item, like a search.
API.MAX_KEYS = 50
function API.SearchKeys(itemKeys)
    if not API.Has("SearchForItemKeys") then return false, "SearchForItemKeys is not available on this client." end
    local ok, err = Try(C_AuctionHouse.SearchForItemKeys, itemKeys, {})
    if not ok then return false, "Price check refused by the game: " .. tostring(err) end
    return true
end

-- Buys one single auction (equipment) at its buyout price: the call Auctionator uses (PlaceBid).
function API.PlaceBid(auctionID, price)
    if not API.Has("PlaceBid") then return false, "PlaceBid is not available on this client." end
    local ok, err = Protected(C_AuctionHouse.PlaceBid, auctionID, price)
    if not ok then return false, "Purchase refused by the game: " .. tostring(err) end
    return true
end

-- Asks the price of commodity units. The game answers with COMMODITY_PRICE_UPDATED or COMMODITY_PRICE_UNAVAILABLE
-- and shows nothing: its own dialog is opened by its own Buy page, not by this call. Nothing is bought yet.
function API.BuyCommodity(itemID, quantity)
    if not API.Has("StartCommoditiesPurchase") then return false, "StartCommoditiesPurchase is not available on this client." end
    local ok, err = Protected(C_AuctionHouse.StartCommoditiesPurchase, itemID, quantity)
    if not ok then return false, "Purchase refused by the game: " .. tostring(err) end
    return true
end

-- Buys the units at the price the game has just given: this call spends the gold. Same item and quantity as in
-- BuyCommodity. The purchase is recorded by the hook in Sales.lua.
function API.ConfirmCommodity(itemID, quantity)
    if not API.Has("ConfirmCommoditiesPurchase") then return false, "ConfirmCommoditiesPurchase is not available on this client." end
    local ok, err = Protected(C_AuctionHouse.ConfirmCommoditiesPurchase, itemID, quantity)
    if not ok then return false, "Purchase refused by the game: " .. tostring(err) end
    return true
end

function API.CancelCommodity()
    if API.Has("CancelCommoditiesPurchase") then Try(C_AuctionHouse.CancelCommoditiesPurchase) end
end

-- Seconds left on the price given by the game (0: expired), or nil when the client does not say.
function API.QuoteLeft()
    if not API.Has("GetQuoteDurationRemaining") then return nil end
    local ok, left = Try(C_AuctionHouse.GetQuoteDurationRemaining)
    return ok and tonumber(left) or nil
end

-- ------------------------------------------------------------ diagnostic

-- Prints everything needed to read a failure in one paste: calls, state, last actions, last errors.
function API.Diagnose(db, say)
    say("FreeAuction diagnostic")
    local missing = API.Missing()
    say("calls missing from the client: " .. (#missing == 0 and "none" or table.concat(missing, ", ")))
    say("auction house open: " .. tostring(ns.ahOpen and true or false))
    say("game queue ready: " .. tostring(not API.Throttled()))
    local bags, refused = {}, 0
    for _, r in ipairs(API.BagItems()) do
        if r.refused then refused = refused + 1 elseif not r.bound then bags[#bags + 1] = r end
    end
    local com, eq = 0, 0
    for _, r in ipairs(bags) do if r.commodity then com = com + 1 elseif r.commodity == false then eq = eq + 1 end end
    say(("bags: %d postable items (%d commodities, %d equipment, %d unknown status), %d refused by the game"):format(#bags, com, eq, #bags - com - eq, refused))
    local state = ns.CharState()
    say(("tracked auctions: %d · sales: %d"):format(#(state.owned or {}), #(state.sales or {})))
    if ns.DiagnosePrices then ns.DiagnosePrices(say) end
    say("last actions:")
    local acts = db.actions or {}
    for i = math.max(1, #acts - 9), #acts do
        say("  " .. ns.FormatAge(time() - (acts[i].time or 0)) .. " · " .. acts[i].text)
    end
    say("last errors:")
    local errs = db.errors or {}
    if #errs == 0 then say("  none") end
    for i = math.max(1, #errs - 4), #errs do
        say(("  %s · %s"):format(errs[i].event or "?", errs[i].err or "?"))
    end
end
