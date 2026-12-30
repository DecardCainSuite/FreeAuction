-- Free Auction - scan of the auction house, started by a button or /fah scan.
-- Nothing runs on its own: one browse query per press, then the following pages
-- one at a time, each one only when the game's throttle is ready.

local ADDON, ns = ...

-- Safety cap on the pages of one scan. Auctionator has no cap and reads until the game says the
-- results are full; a busy realm can need more than 60 pages, so the cap is high. A scan stopped by
-- the cap is partial and says so.
local MAX_PAGES = 500
local WATCHDOG = 30           -- seconds without an answer before the scan stops (partial)

ns.ahOpen = false
ns.ahOpenedAt = nil           -- when the auction house was opened
ns.scanning = false
ns.scanStatus = nil           -- text shown by the window

local scan                    -- the running scan, nil when idle
local frame = CreateFrame("Frame")

local function Status(text) ns.scanStatus = text; if ns.OnChanged then ns.OnChanged() end end

-- Progress text. The game gives no total, so the percentage is an estimate, as Auctionator does it:
-- 10 % when the request is sent, then up to 90 % by comparing the items read with the last complete
-- scan of this realm (when there is one).
-- The same figures go to ns.scanProgress for the bar of the Scan page: pct is nil without an estimate.
local function Progress()
    local n = #scan.list
    ns.scanProgress = { items = n, pages = scan.pages,
        pct = scan.prevCount and scan.prevCount > 0 and math.min(90, math.floor(10 + 80 * n / scan.prevCount)) or nil }
    if not scan.prevCount or scan.prevCount == 0 then
        return ("Scanning: %d items read, page %d (no previous complete scan, so no estimate)"):format(n, scan.pages)
    end
    local pct = n >= scan.prevCount and 90 or math.floor(10 + 80 * n / scan.prevCount)
    return ("Scanning: %d items read, page %d, about %d %% (estimate from the previous scan, %d items)"):format(n, scan.pages, pct, scan.prevCount)
end

-- commodity or not, from the item key (nil when the game has not loaded the item: the kind known before is kept)
local function IsCommodity(itemKey)
    if not (C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo) then return nil end
    local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, itemKey)
    if ok and type(info) == "table" then return info.isCommodity == true end
    local record = ns.RealmRecord()
    local it = record and record.items and record.items[itemKey.itemID]
    if it then return it.commodity end
    return nil
end
ns.IsCommodity = IsCommodity

local function SetEvents(on)
    local events = {
        "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
        "AUCTION_HOUSE_BROWSE_FAILURE", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
        "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_CLOSED",
    }
    for _, ev in ipairs(events) do
        if on then pcall(frame.RegisterEvent, frame, ev) else pcall(frame.UnregisterEvent, frame, ev) end
    end
end

-- Ends the scan: the record is stored even when partial (the window and tooltips say so).
local function Finish(partial, reason)
    if not scan then return end
    local s = scan
    scan = nil
    ns.scanning = false
    ns.scanProgress = nil
    ns.scanPartial = partial and true or false     -- how the last scan of the session ended
    SetEvents(false)

    local entries, now = {}, time()
    for _, e in ipairs(s.list) do
        entries[#entries + 1] = { entry = e, commodity = IsCommodity(e.itemKey) }
    end
    local result, noPrice = ns.BuildPriceRecord(entries, now, partial)
    ns.SetRealmRecord(s.realm, ns.MergePriceRecord(ns.RealmRecord(s.realm), result))

    local msg = ("Scan %s: %d items with a price, %d without, %d pages."):format(
        partial and "partial" or "complete", result.count, noPrice, s.pages)
    if reason then msg = msg .. " (" .. reason .. ")" end
    Status(msg)
    ns.Print(msg)
end

-- A scan the game stops answering must not stay open for ever. Started again for each page.
local function Watch()
    local s, token = scan, {}
    s.token = token
    C_Timer.After(WATCHDOG, function()
        if scan == s and s.token == token then Finish(true, "no answer from the game") end
    end)
end

local function RequestNext()
    if not scan or scan.waiting then return end
    if scan.pages >= MAX_PAGES then return Finish(true, "page limit reached") end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        -- the game will say when it is ready again (AUCTION_HOUSE_THROTTLED_SYSTEM_READY)
        return
    end
    scan.pages = scan.pages + 1
    scan.waiting = true
    Status(Progress())
    Watch()
    C_AuctionHouse.RequestMoreBrowseResults()
end

local function AfterPage()
    if not scan then return end
    if C_AuctionHouse.HasFullBrowseResults() then return Finish(false) end
    -- the next page leaves at once when the game is ready, else on AUCTION_HOUSE_THROTTLED_SYSTEM_READY
    scan.waiting = false
    RequestNext()
end

frame:SetScript("OnEvent", function(_, event, ...)
    if not scan then return end
    if event == "AUCTION_HOUSE_CLOSED" then
        ns.ahOpen = false
        return Finish(true, "auction house closed")
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        scan.list = C_AuctionHouse.GetBrowseResults() or {}
        scan.pages = math.max(scan.pages, 1)
        Status(Progress())
        AfterPage()
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        local added = ...
        for _, e in ipairs(added or {}) do scan.list[#scan.list + 1] = e end
        Status(Progress())
        AfterPage()
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
        Finish(true, "the query failed")
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        Finish(true, "query refused by the game")
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        RequestNext()
    end
end)

-- Starts a scan. Returns true when the query was sent.
function ns.StartScan()
    if scan then ns.Print("a scan is already running."); return false end
    if ns.shop and ns.shop.searching then ns.Print("a search is running, try again in a moment."); return false end
    if not ns.ahOpen then ns.Print("open the auction house to start a scan."); return false end
    if not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then
        ns.Print("the auction house API is not available on this client.")
        return false
    end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() or ns.CheckBusy() then
        ns.Print("the auction house is busy, try again in a moment.")
        return false
    end

    local previous = ns.RealmRecord()
    scan = { realm = ns.RealmName(), list = {}, pages = 1, waiting = true, started = time(),
             prevCount = previous and previous.scanAt and previous.count or nil }
    ns.scanning = true
    SetEvents(true)
    Status("Scanning...")
    Watch()
    C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
    return true
end

function ns.StopScan()
    Finish(true, "stopped")
end

-- The auction house window is open: scans are allowed.
local showFrame = CreateFrame("Frame")
showFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
showFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
showFrame:SetScript("OnEvent", function(_, event)
    ns.ahOpen = (event == "AUCTION_HOUSE_SHOW")
    if ns.ahOpen then ns.ahOpenedAt = time() end
    if ns.OnChanged then ns.OnChanged() end
end)
