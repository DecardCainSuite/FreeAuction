-- A small fake of the game API, enough to run Core, Scan, Sales, Guard and Tooltip in plain Lua.
-- Loaded first by tests/run_tests.py. Control it through the global FAKE table.

SlashCmdList = {}
FAKE = { printed = {}, timers = {}, frames = {}, now = 1800000000, ahFull = false, ahList = {}, sent = {}, more = 0 }

function time() return FAKE.now end
function GetRealmName() return "Test" end
function UnitName() return "Tester" end
function InCombatLockdown() return false end
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    table.insert(FAKE.printed, table.concat(parts, " "))
end
function GetItemInfoInstant(link)
    return tonumber(tostring(link):match("item:(%d+)"))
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
    while FAKE.runTimer(delay) do n = n + 1 end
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
    GetItemLink = function(loc) return loc.link end,
    GetItemInfo = function(link) return "Item " .. (tostring(link):match("item:(%d+)") or tostring(link)), link end,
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
    ConfirmCommoditiesPurchase = function(itemID, qty) return true end,
    GetNumCommoditySearchResults = function(itemID) return #(FAKE.commodityRows[itemID] or {}) end,
    GetCommoditySearchResultInfo = function(itemID, i) return FAKE.commodityRows[itemID][i] end,
}
FAKE.auctionInfo = {}
FAKE.commodityRows = {}
