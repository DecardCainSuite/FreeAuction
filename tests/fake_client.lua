-- A small fake of the game API, enough to run Core, Scan, Sales, Guard and Tooltip in plain Lua.
-- Loaded first by tests/run_tests.py. Control it through the global FAKE table.

SlashCmdList = {}
FAKE = { printed = {}, timers = {}, frames = {}, now = 1800000000, ahFull = false, ahList = {}, sent = {}, more = 0 }

function time() return FAKE.now end
function GetTime() return FAKE.clock or 0 end
function GetMoney() return FAKE.money or 1000000 end
function GetRealmName() return "Test" end
function UnitName() return "Tester" end
function InCombatLockdown() return false end
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    table.insert(FAKE.printed, table.concat(parts, " "))
end
function hooksecurefunc(tbl, name, hook)
    local orig = tbl[name]
    tbl[name] = function(...)
        local r = { orig(...) }
        hook(...)
        return unpack(r)
    end
end

Enum = {
    AuctionHouseNotification = { AuctionSold = 1, AuctionExpired = 2, AuctionWon = 3 },
}

C_Timer = {
    After = function(delay, fn) table.insert(FAKE.timers, { delay = delay, fn = fn }) end,
}

-- runs the first queued timer with this delay (or the first one when delay is nil)
function FAKE.runTimer(delay)
    for i, t in ipairs(FAKE.timers) do
        if delay == nil or t.delay == delay then
            table.remove(FAKE.timers, i)
            t.fn()
            return true
        end
    end
    return false
end

-- runs every queued timer with this delay
function FAKE.runAllTimers(delay)
    local n = 0
    while FAKE.runTimer(delay) do n = n + 1; if n > 2000 then error('timer loop ' .. tostring(delay)) end end
    return n
end

function CreateFrame()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(ev)
        if ev == "UNKNOWN_EVENT" then error("unknown event") end
        self.events[ev] = true
    end
    function f:UnregisterEvent(ev) self.events[ev] = nil end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    function f:HookScript(name, fn) self.scripts[name] = fn end
    table.insert(FAKE.frames, f)
    return f
end

function FAKE.fire(event, ...)
    for _, f in ipairs(FAKE.frames) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end

C_Item = {
    -- itemID, itemType, subType, equipLoc, icon: types and icons come from FAKE.itemTypes / FAKE.itemIcons
    GetItemInfoInstant = function(link)
        -- the game takes an item id or an item link
        local id = tonumber(link) or tonumber(tostring(link):match("item:(%d+)"))
        local types = FAKE.itemTypes or {}
        local icons = FAKE.itemIcons or {}
        return id, types[id] or "Miscellaneous", "", "", icons[id] or "Interface\\Icons\\INV_Misc_Bag_08"
    end,
    GetItemLink = function(loc) return loc.link end,
    -- name, link, quality: FAKE.itemNames and FAKE.itemQuality give real ones to the page images
    GetItemInfo = function(link)
        local id = tonumber(link) or tonumber(tostring(link):match("item:(%d+)"))
        if FAKE.itemNames and FAKE.itemNames[id] then return FAKE.itemNames[id], link, FAKE.itemQuality[id] or 1 end
        return "Item " .. (tostring(link):match("item:(%d+)") or tostring(link)), link, 1
    end,
}

C_AuctionHouse = {
    SendBrowseQuery = function(q) table.insert(FAKE.sent, q) end,
    GetBrowseResults = function() return FAKE.ahList end,
    HasFullBrowseResults = function() return FAKE.ahFull end,
    RequestMoreBrowseResults = function() FAKE.more = FAKE.more + 1 end,
    IsThrottledMessageSystemReady = function() return FAKE.ready ~= false end,
    GetItemKeyInfo = function(key) return { isCommodity = key.itemID == 100 } end,
    PostItem = function() return true end,
    PostCommodity = function() return true end,
    -- purchases: auction info by id, commodity listing by item id (FAKE.auctionInfo, FAKE.commodityRows)
    GetAuctionInfoByID = function(id) return FAKE.auctionInfo[id] end,
    PlaceBid = function(id, amount) FAKE.bids = (FAKE.bids or 0) + 1; return true end,
    StartCommoditiesPurchase = function(itemID, qty) FAKE.commodityStarted = { itemID = itemID, qty = qty }; return true end,
    ConfirmCommoditiesPurchase = function(itemID, qty) FAKE.confirmed = { itemID = itemID, qty = qty }; FAKE.confirms = (FAKE.confirms or 0) + 1 end,
    CancelCommoditiesPurchase = function() FAKE.cancels = (FAKE.cancels or 0) + 1 end,
    GetQuoteDurationRemaining = function() return FAKE.quoteLeft or 30 end,
    GetNumCommoditySearchResults = function(itemID) return #(FAKE.commodityRows[itemID] or {}) end,
    GetCommoditySearchResultInfo = function(itemID, i) return FAKE.commodityRows[itemID][i] end,
}
FAKE.auctionInfo = {}

-- the game's own table of categories and its rarity filters (a part of them)
Enum.AuctionHouseFilter = { PoorQuality = 3, CommonQuality = 4, UncommonQuality = 5, RareQuality = 6, EpicQuality = 7, LegendaryQuality = 8, ArtifactQuality = 9 }
local function Class(name, class, subs)
    local c = { name = name, filters = { { classID = class } }, subCategories = subs }
    return c
end
AuctionCategories = {
    Class("Weapons", 2, { Class("One-Handed", 2, { Class("Swords", 2), Class("Daggers", 2) }), Class("Two-Handed", 2) }),
    Class("Armor", 4, { Class("Cloth", 4, { Class("Head", 4) }), Class("Leather", 4) }),
    Class("Consumables", 0),
    { name = "WoW Token" },          -- no class filter: cannot be searched
}
FAKE.commodityRows = {}

-- Strict part: only calls that Auctionator (Forever) makes. Anything else is nil here, as in the game,
-- so a call to a name outside this list fails the test with "attempt to call a nil value".
FAKE.calls = {}
local function Count(name, fn) return function(...) FAKE.calls[name] = (FAKE.calls[name] or 0) + 1; return fn(...) end end

-- bags: slot 1 of bag 0 holds FAKE.bagItem (nil = empty)
FAKE.bagItem = nil
FAKE.owned = {}
FAKE.cancelFails = nil
Enum.ItemCommodityStatus = { Item = 1, Commodity = 2 }
Enum.AuctionHouseSortOrder = Enum.AuctionHouseSortOrder or { Name = 0, Price = 1 }
-- bag 0: the items of FAKE.bags ({ link, count, commodity, bound }), or the single FAKE.bagItem
local function Slot(bag, slot)
    if bag ~= 0 then return nil end
    if FAKE.bags then return FAKE.bags[slot] end
    return slot == 1 and FAKE.bagItem or nil
end
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and (FAKE.bags and #FAKE.bags or 1) or 0 end,
    GetContainerItemLink = function(bag, slot) local i = Slot(bag, slot) return i and i.link end,
    GetContainerItemInfo = function(bag, slot)
        local i = Slot(bag, slot)
        return i and { stackCount = i.count, isBound = i.bound or false } or nil
    end,
}
ItemLocation = {
    CreateFromBagAndSlot = function(self, bag, slot)
        local loc = { bag = bag, slot = slot, item = Slot(bag, slot) }
        function loc:IsValid() return self.item ~= nil end
        return loc
    end,
}
C_Item.GetItemID = function(loc) return loc.item and tonumber(loc.item.link:match("item:(%d+)")) end
C_AuctionHouse.SendSearchQuery = Count("SendSearchQuery", function(key, sorts, split) FAKE.calls.lastSearchKey = key end)
FAKE.listings = {}   -- single auctions of the item being read: { auctionID, buyoutAmount, quantity, containsOwnerItem }
C_AuctionHouse.GetNumItemSearchResults = function() return #FAKE.listings end
C_AuctionHouse.GetItemSearchResultInfo = function(key, i) return FAKE.listings[i] end
C_AuctionHouse.GetItemCommodityStatus = function(loc)
    if loc.item and loc.item.commodity then return Enum.ItemCommodityStatus.Commodity end
    return Enum.ItemCommodityStatus.Item
end
-- items of the bags with refused = true cannot be sold; one posting takes the units of every stack of the item
C_AuctionHouse.IsSellItemValid = function(loc, displayError)
    assert(displayError == false, "the game would show an error message")
    return not loc.item.refused
end
C_AuctionHouse.GetAvailablePostCount = function(loc)
    if not loc.item.commodity then return 1 end
    local n = 0
    for _, i in ipairs(FAKE.bags or { FAKE.bagItem }) do if i.link == loc.item.link and not i.refused then n = n + i.count end end
    return n
end
C_AuctionHouse.QueryOwnedAuctions = Count("QueryOwnedAuctions", function(sorts) FAKE.calls.ownedSorts = sorts end)
C_AuctionHouse.GetNumOwnedAuctions = function() return #FAKE.owned end
C_AuctionHouse.GetOwnedAuctionInfo = function(i) return FAKE.owned[i] end
C_AuctionHouse.CancelAuction = Count("CancelAuction", function(id)
    if FAKE.cancelFails then error(FAKE.cancelFails, 0) end
end)
-- The game takes the rank of the duration (1, 2, 3 = 2, 8, 24 h), never hours: anything else is an error here.
local function Rank(duration)
    assert(duration == 1 or duration == 2 or duration == 3, "duration is a rank from 1 to 3, got " .. tostring(duration))
    return duration
end
C_AuctionHouse.PostItem = Count("PostItem", function(loc, duration, qty, bid, buyout)
    FAKE.calls.postedItemDuration = Rank(duration)
    FAKE.calls.postedBuyout = buyout
    return true
end)
C_AuctionHouse.PostCommodity = Count("PostCommodity", function(loc, duration, qty, unit)
    FAKE.calls.postedCommodity = { duration = Rank(duration), qty = qty, unit = unit }
    return true
end)
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = key.itemID == 100 } end
-- Deposits read in game with Auctionator for one Scroll of Minor Evocation: 1c, 7c and 22c. FAKE.deposit sets another.
local DEPOSITS = { 1, 7, 22 }
C_AuctionHouse.CalculateCommodityDeposit = function(itemID, duration, qty) return (FAKE.deposit or DEPOSITS[Rank(duration)]) * qty end
C_AuctionHouse.CalculateItemDeposit = function(loc, duration, qty) return FAKE.deposit or DEPOSITS[Rank(duration)] end
-- several items in one request (WaylaidCost on Forever); the offers read are all there, cheapest first
C_AuctionHouse.SearchForItemKeys = Count("SearchForItemKeys", function(keys, sorts)
    assert(type(sorts) == "table" and #keys <= 50, "50 keys at most, with a table of sorts")
    FAKE.calls.lastKeys = keys
end)
C_AuctionHouse.HasFullItemSearchResults = function() return FAKE.listingsFull ~= false end
C_AuctionHouse.HasSearchResults = function() return FAKE.noResults ~= true end
