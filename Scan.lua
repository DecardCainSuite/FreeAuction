-- Free Auction - scan of the auction house, started by a button or /fah scan.
-- Nothing runs on its own: one browse query per press, then the following pages
-- one at a time, each one only when the game's throttle is ready.

local ADDON, ns = ...

-- Safety cap on the pages of one scan. Auctionator has no cap and reads until the game says the
-- results are full; a busy realm can need more than 60 pages, so the cap is high. A scan stopped by
-- the cap is partial and says so.
local MAX_PAGES = 500
local WATCHDOG = 90           -- seconds without an answer before the scan stops (partial)
local PAGE_DELAY = 0.5        -- pause between two pages

ns.ahOpen = false
ns.scanning = false
ns.scanStatus = nil           -- text shown by the window

local scan                    -- the running scan, nil when idle
local frame = CreateFrame("Frame")

local function Status(text) ns.scanStatus = text; if ns.OnChanged then ns.OnChanged() end end

-- Progress text. The game gives no total, so the percentage is an estimate, as Auctionator does it:
-- 10 % when the request is sent, then up to 90 % by comparing the items read with the last complete
-- scan of this realm (when there is one).
local function Progress()
    local n = #scan.list
    if not scan.prevCount or scan.prevCount == 0 then
        return ("Scan en cours : %d objets lus, page %d (pas de scan complet précédent, donc pas d'estimation)"):format(n, scan.pages)
    end
    local pct = n >= scan.prevCount and 90 or math.floor(10 + 80 * n / scan.prevCount)
    return ("Scan en cours : %d objets lus, page %d, environ %d %% (estimation d'après le scan précédent, %d objets)"):format(n, scan.pages, pct, scan.prevCount)
end

-- commodity or not, from the item key (false when the game cannot tell)
local function IsCommodity(itemKey)
    if not (C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo) then return false end
    local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, itemKey)
    return ok and type(info) == "table" and info.isCommodity == true
end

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
    SetEvents(false)

    local entries, now = {}, time()
    for _, e in ipairs(s.list) do
        entries[#entries + 1] = { entry = e, commodity = IsCommodity(e.itemKey) }
    end
    local result, noPrice = ns.BuildPriceRecord(entries, now, partial)
    ns.SetRealmRecord(s.realm, ns.MergePriceRecord(ns.RealmRecord(s.realm), result))

    local msg = ("Scan %s : %d objets avec prix, %d sans prix, %d pages."):format(
        partial and "partiel" or "terminé", result.count, noPrice, s.pages)
    if reason then msg = msg .. " (" .. reason .. ")" end
    Status(msg)
    ns.Print(msg)
end

local function RequestNext()
    if not scan then return end
    if scan.pages >= MAX_PAGES then return Finish(true, "limite de pages atteinte") end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        -- the game will say when it is ready again (AUCTION_HOUSE_THROTTLED_SYSTEM_READY)
        return
    end
    scan.pages = scan.pages + 1
    scan.waiting = true
    Status(Progress())
    C_AuctionHouse.RequestMoreBrowseResults()
end

local function AfterPage()
    if not scan then return end
    if C_AuctionHouse.HasFullBrowseResults() then return Finish(false) end
    scan.waiting = false
    C_Timer.After(PAGE_DELAY, RequestNext)
end

frame:SetScript("OnEvent", function(_, event, ...)
    if not scan then return end
    if event == "AUCTION_HOUSE_CLOSED" then
        ns.ahOpen = false
        return Finish(true, "hôtel des ventes fermé")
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
        Finish(true, "la requête a échoué")
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        Finish(true, "requête refusée par le jeu")
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        if scan.waiting == false then RequestNext() end
    end
end)

-- Starts a scan. Returns true when the query was sent.
function ns.StartScan()
    if scan then ns.Print("un scan est déjà en cours."); return false end
    if not ns.ahOpen then ns.Print("ouvre l'hôtel des ventes pour lancer un scan."); return false end
    if not (C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then
        ns.Print("l'API de l'hôtel des ventes n'est pas disponible sur ce client.")
        return false
    end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        ns.Print("l'hôtel des ventes est occupé, réessaie dans un instant.")
        return false
    end

    local previous = ns.RealmRecord()
    scan = { realm = ns.RealmName(), list = {}, pages = 1, waiting = true, started = time(),
             prevCount = previous and previous.scanAt and previous.count or nil }
    ns.scanning = true
    SetEvents(true)
    Status("Scan en cours...")
    C_AuctionHouse.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })

    -- a scan that the game never answers must not stay open forever
    local id = scan
    C_Timer.After(WATCHDOG, function()
        if scan == id then Finish(true, "pas de réponse du jeu") end
    end)
    return true
end

function ns.StopScan()
    Finish(true, "arrêté")
end

-- The auction house window is open: scans are allowed.
local showFrame = CreateFrame("Frame")
showFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
showFrame:RegisterEvent("AUCTION_HOUSE_CLOSED")
showFrame:SetScript("OnEvent", function(_, event)
    ns.ahOpen = (event == "AUCTION_HOUSE_SHOW")
    if ns.OnChanged then ns.OnChanged() end
end)
