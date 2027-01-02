-- Free Auction - the pages and the Free Hub window.
-- Buy, Sell, My auctions, Sales and Scan live in the auction house window (AHTab.lua shows them); each has its
-- own file, which registers here. The Free Hub window (LibFreeUI) has Selling, Options, Profiles and Sales.

local ADDON, ns = ...
local UI = LibStub("LibFreeUI-1.0")
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

-- ------------------------------------------------------------ pages of the auction house

ns.PAGES = { { "buy", "Buy" }, { "sell", "Sell" }, { "mine", "My auctions" }, { "sales", "Sales" }, { "scan", "Scan" } }
local pages, messages = {}, {}

-- page = { build = function(frame), render = function(), open = function() when it is shown, idle = function() -> text of the message strip }
function ns.AddPage(key, page) pages[key] = page end

-- Each page is drawn on its own: an error in one is recorded and does not stop the others. It is shown in
-- the chat, kept in the saved data, and passed to the game's error handler (BugJar).
local function Safe(name, fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then return true end
    local db = ns.Store()
    db.errors = db.errors or {}
    table.insert(db.errors, { time = time(), event = "page " .. name, err = tostring(err) })
    while #db.errors > 50 do table.remove(db.errors, 1) end
    ns.LogAction(db, "page error " .. name .. ": " .. tostring(err), time())
    ns.Print("|cffff4040Error|r on the " .. name .. " page: " .. tostring(err))
    local handler = geterrorhandler and geterrorhandler()
    if handler then pcall(handler, "FreeAuction " .. name .. ": " .. tostring(err)) end
    return false
end

-- The frame of a page, built the first time it is shown. parent: the content area (AHTab.lua).
function ns.PageFrame(key, parent)
    local page = pages[key]
    if not page then return nil end
    if not page.frame and parent then
        page.frame = CreateFrame("Frame", nil, parent)
        page.frame:SetAllPoints(parent)
        page.frame:Hide()
        page.built = Safe(key, page.build, page.frame)
    end
    return page.frame
end

function ns.PageOpened(key)
    local page = pages[key]
    if page and page.built and page.open then Safe(key, page.open) end
end

-- The message strip at the bottom: the last message of the page, or its idle text.
-- kind: nil (information), "good" or "bad".
function ns.Say(key, text, kind)
    messages[key] = text and text ~= "" and { text, kind } or nil
end
function ns.Message(key)
    local m = messages[key]
    if m then return m[1], m[2] end
    local page = pages[key]
    return page and page.idle and page.idle() or "", nil
end

-- Draws the page on screen again. Nothing is drawn while the tab is closed.
function ns.RefreshPage()
    local key = ns.AHShownPage and ns.AHShownPage()
    local page = key and pages[key]
    if not page or not page.built then return end
    Safe(key, page.render)
    ns.AHPaintStrip()
end

-- ------------------------------------------------------------ small texts shared by the pages

-- The records are kept under the full name. An old one, "First - Realm", stays when nothing says which of the
-- characters with this first name wrote it.
function ns.CharLabel(key)
    local name = tostring(key):match("^(.-)%s+%-") or tostring(key)
    return name:find(" ", 1, true) and name or name == ns.CharKey() and name or name .. " (older data)"
end

-- True when the game takes a posting, a cancel or a purchase right now. Those calls must leave from the
-- click itself, so their buttons wait for it instead of sending the call later.
local checking, polling = false, false       -- a button waits; the timer runs
function ns.ReadyAgain()
    if not checking then return end
    checking = false
    ns.RefreshPage()
end
local function Poll()
    polling = false
    if not checking then return end
    if not ns.API.Throttled() then return ns.ReadyAgain() end
    polling = true
    C_Timer.After(0.3, Poll)
end
function ns.Ready()
    if not ns.API.Throttled() then return true end
    checking = true
    if not polling then
        polling = true
        C_Timer.After(0.3, Poll)
    end
    return false
end

-- Runs fn once the auction house has answered the search that is running (each one has a time limit).
-- wanted() is asked again before: false drops the call, when the player moved on.
function ns.WhenFree(fn, wanted)
    if not wanted() then return end
    if not (ns.shop.searching or ns.shop.listing) then return fn() end
    C_Timer.After(0.2, function() ns.WhenFree(fn, wanted) end)
end

-- Age and size of the last scan, for the strip and the Scan page.
function ns.ScanAge()
    local r = ns.RealmRecord()
    if not r or not r.scanAt then return nil end
    return ns.FormatAge(time() - r.scanAt), r.count or 0
end

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function ns.ShortDate(t, withHour)
    local text = tonumber(date("%d", t)) .. " " .. MONTHS[tonumber(date("%m", t))]
    if withHour then text = text .. "  " .. date("%H:%M", t) end
    return text
end

-- ------------------------------------------------------------ Free Hub window: Selling, Options, Profiles, Sales

local hubKit = UI:New({ name = "FreeAuctionHubWindow", title = "FreeAuction",
                        sub = "Settings, profiles and sales. Buying and selling are in the auction house",
                        addon = ADDON, icon = MEDIA .. "icon", circle = MEDIA .. "circle", shadow = MEDIA .. "shadow",
                        w = 980, h = 640 })
hubKit.o.tabs = { { "selling", "Selling" }, { "options", "Options" }, { "profiles", "Profiles" }, { "sales", "Sales" } }
ns.hubKit = hubKit

local function BuildHub()
    if hubKit.frame then return end
    local kit = hubKit
    local hubPages = kit:Build()
    local c = kit:Column(hubPages.selling)
    local function P() return ns.P() end
    -- the page of the auction house follows at once
    local function Set(key) return function(v) P()[key] = v; ns.OnChanged() end end
    local function Get(key) return function() return P()[key] end end
    c:Section("Selling defaults")
    c:Hint("Filled in when you choose an item to sell. What you change on the Sell page wins, for that item, until it is posted.", true)
    c:Choice("Quantity per auction", { { 0, "Max" }, { 1, "1" }, { 5, "5" }, { 10, "10" }, { 20, "20" } }, Get("sellQty"), Set("sellQty"))
    c:Input("Or your own quantity", function() return P().sellQty > 0 and P().sellQty or nil end,
        function(v) Set("sellQty")(math.max(0, math.min(9999, math.floor(v or 0)))) end, { numeric = true, width = 70 })
    c:Choice("Duration", { { 2, "2 h" }, { 8, "8 h" }, { 24, "24 h" } }, Get("sellHours"), Set("sellHours"))
    c:Choice("Price", { { "under", "1c under the lowest" }, { "match", "Match the lowest" } }, Get("sellPrice"), Set("sellPrice"))
    c:Switch("Stay on the item until its last units are posted", Get("sellRepeat"), Set("sellRepeat"))
    c:Hint("With fewer units than the quantity, all of them are proposed. Items that do not stack are posted one at a time.", true)

    c = kit:Column(hubPages.options)
    c:Section("Low-price warning")
    c:Hint("When you post an item below this share of the lowest price known, a warning is printed. It never blocks the posting.", true)
    c:Slider("Threshold (% of the lowest price)", function() return P().threshold end,
        function(v) P().threshold = math.floor(v); kit:Refresh() end,
        { lo = 50, hi = 100, step = 1, min = 1, max = 100 })
    c:Switch("Warning active", function() return P().guard end, function(v) P().guard = v; kit:Refresh() end)
    c:Switch("Sound with the warning", function() return P().sound end, function(v) P().sound = v; kit:Refresh() end)
    c:Switch("Warn when the deposit is above the net proceeds", function() return P().depWarn end, function(v) P().depWarn = v; kit:Refresh() end)
    c:Section("Auction house tabs")
    c:Hint("The tabs that addons add under the auction house become one icon per addon. Click an icon to open its tabs.", true)
    c:Switch("One icon per addon", Get("groupTabs"), Set("groupTabs"))
    c:Section("Tooltips")
    c:Hint("The last price read, by a scan or by a search, appears at the end of an item tooltip with its age. Nothing is sent to the auction house for it.", true)

    kit:ProfilesPage(hubPages.profiles, { mgr = function() return ns.profiles end, title = "FreeAuction" })

    -- the same page as in the auction house, inside the margins of the window
    local area = CreateFrame("Frame", nil, hubPages.sales)
    area:SetPoint("TOPLEFT", hubPages.sales, "TOPLEFT", kit.PAD, 0)
    area:SetPoint("BOTTOMRIGHT", hubPages.sales, "BOTTOMRIGHT", -kit.PAD, 10)
    local render = ns.BuildSales(area, function() kit:Refresh() end)
    kit:OnRefresh(function() if kit.activeTab == "sales" then Safe("sales", render) end end)
    kit:Refresh()
end

-- Any change draws again what is on screen: a page of the auction house, or the Free Hub window.
ns.OnChanged = function() ns.RefreshPage(); hubKit:Refresh(); if ns.TabBarUpdate then ns.TabBarUpdate() end end
ns.OnProfileChanged = ns.OnChanged

hubKit:RegisterHub("FreeAuction", BuildHub, function(show)
    if ns.ApplyMinimapVisibility then ns.ApplyMinimapVisibility(show) end
end)

-- The selling defaults, over the auction house when it is open.
function ns.OpenOptions()
    BuildHub()
    if FreeHub and FreeHub.IsRegistered and FreeHub:IsRegistered("FreeAuction") then FreeHub:Open("FreeAuction")
    else hubKit.frame:Show() end
    hubKit:Select("selling")
end

function ns.Toggle()
    -- With the auction house open, its tab is the window (AHTab.lua); otherwise the Free Hub window.
    if ns.AHIsOpen() then ns.AHSelect(); return end
    hubKit:Toggle("FreeAuction", BuildHub)
end

function ns.Open(tab)
    if ns.AHIsOpen() then ns.AHSelect(tab); return end
    BuildHub()
    if not hubKit.frame:IsShown() then ns.Toggle() end
    if tab == "sales" then hubKit:Select(tab)
    elseif tab then ns.Print("open the auction house: this page is in its FreeAuction tab.") end
end
