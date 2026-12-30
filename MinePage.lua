-- Free Auction - the My auctions page: my running auctions against the current prices, and the cancel button.
-- The list is read from the game when the page is first shown, then with Refresh. The prices are read by
-- Undercut.lua: when the page is shown, for those older than RECENT seconds, and all of them with Refresh.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local ui = {}
local view = "all"               -- "all" or "under"
local selected                   -- auctionID
local fresh = false              -- read since the auction house was opened
local RECENT = 60

local function Refresh() ns.RefreshPage() end
local function Say(text, kind) ns.Say("mine", text, kind) end

local function TimeLeft(s)
    if not s then return "-" end
    if s >= 3600 then return math.floor(s / 3600) .. " h" end
    return math.max(1, math.floor(s / 60)) .. " min"
end

-- "now", "12 min", "3 h", "2 d": the age of a price
local function Age(s)
    if s < 60 then return "now" end
    if s < 3600 then return math.floor(s / 60) .. " min" end
    if s < ns.DAY then return math.floor(s / 3600) .. " h" end
    return math.floor(s / ns.DAY) .. " d"
end

-- maxAge: the oldest price kept, in seconds. The check starts when the list has arrived.
local function Read(maxAge)
    fresh = true
    ns.check.want = maxAge
    Say(nil)
    ns.RefreshOwned()
    Refresh()
end

local function Render()
    local state = ns.CharState()
    local now, rows, all, under, value, found = time(), {}, 0, 0, 0, nil
    for _, a in ipairs(state.owned or {}) do
        local at = ns.OwnedPosition(a, now)
        local low = at.low
        -- the game gives the price of one unit, also for a stack (Auctionator reads it the same way)
        local unit, qty, id = a.buyout or a.bid or 0, a.quantity or 1, a.auctionID
        local sold = a.status == 1                 -- sold, the money is on its way: the price is then the one of the stack
        if sold then unit = math.floor(unit / math.max(1, qty)) end
        local pos, pct = at.pos, at.pct            -- only from a price read since the auction house was opened
        local isUnder = not sold and pos == "under"
        all = all + 1
        if isUnder then under = under + 1 end
        if not sold then value = value + unit * qty end
        if id == selected and not sold then found = a end
        if view == "all" or isUnder then
            local mark = sold and { "Sold", C.good } or pos == "best" and { "Lowest", C.good }
                or isUnder and { ("+%s %%"):format(V.Group(math.max(1, math.floor(pct + 0.5)))), C.bad }
                or { "Not checked", C.muted }
            local when = sold and "-" or at.checking and "checking" or at.failed and "no answer" or low and Age(at.age) or "-"
            rows[#rows + 1] = { cells = { { name = a.name, itemID = a.itemID }, qty, unit, low or "-", when, mark, sold and "-" or TimeLeft(a.timeLeft) },
                sort = { [4] = low or 1e12, [5] = low and at.age or 1e12, [6] = sold and -2 or pos == "best" and -1 or isUnder and pct or 1e9, [7] = a.timeLeft or 0 },
                color = { [5] = at.checking and C.accent or at.failed and C.bad or C.muted },
                tip = not sold and low and { "Lowest price read " .. ns.FormatAge(at.age) } or nil,
                itemID = a.itemID, selected = id == selected and not sold,
                onClick = function()
                    if sold then Say("This auction is sold.", "good") else selected = id; Say(nil) end
                    Refresh()
                end }
        end
    end
    if not found then selected = nil end
    ns.check.picked = selected ~= nil
    local empty
    if ns.sell.ownedWaiting then empty = { "Reading your auctions...", nil, "search" }
    elseif view == "under" and all > 0 then empty = ns.CheckProgress() and { "Checking the prices...", "The undercut auctions appear here one after the other.", "search" }
        or { "No auction undercut", "Refresh reads the current prices again." }
    elseif state.ownedAt then empty = { "No auction running", "Post items from the Sell page." }
    else empty = { "Your auctions are not read yet", "Press Refresh." } end
    ui.list:Set(rows, empty)
    ui.views:Set(view)
    ui.views:Label("all", "All (" .. all .. ")")
    ui.views:Label("under", "Undercut (" .. under .. ")")
    ui.panel.info:SetText(all > 0 and ("Total " .. V.Coins(value, 11)) or "")
    ui.refresh:SetEnabled(ns.sell.ownedWaiting == nil)
    ui.refresh.why = "Already reading your auctions."
    ui.picked:SetText(found and ((select(3, V.ItemInfo(found.itemID)) or found.name) .. "  x" .. (found.quantity or 1)) or "No auction selected")
    V.Ink(ui.picked, found and C.text or C.muted)
    local why
    if not found then why = "Select an auction in the list."
    elseif ns.sell.cancelling then why = "Waiting for the game's answer..."
    elseif not ns.Ready() then why = "The auction house is busy for a moment." end
    ui.cancel.why = why
    ui.cancel:SetEnabled(why == nil)
end

local function Build(p)
    local panel = V.Panel(p, "My auctions")
    panel:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    panel:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 44)
    ui.panel = panel
    ui.views = V.Segmented(panel.head, { { "all", "All" }, { "under", "Undercut" } }, 200, 20, function(k) view = k; Refresh() end)
    ui.views:SetPoint("LEFT", panel.head, "LEFT", 100, 0)
    ui.refresh = V.Button(panel.head, "Refresh", 70, 20, function() Read(0) end)
    ui.refresh.tip = "Reads your auctions, and the current price of each of them"
    ui.refresh:SetPoint("RIGHT", panel.head, "RIGHT", -4, 0)
    panel.info:ClearAllPoints()
    panel.info:SetPoint("RIGHT", ui.refresh, "LEFT", -12, 0)
    ui.list = V.List(panel.body, {
        { label = "Item", flex = true, kind = "item" },
        { label = "Qty", w = 40, right = true },
        { label = "Unit price", w = 104, right = true, kind = "money" },
        { label = "Lowest price", w = 104, right = true, kind = "money", drop = true },
        { label = "Checked", w = 58, right = true },
        { label = "Position", w = 86, kind = "state" },
        { label = "Time left", w = 58, right = true },
    })
    ui.list:SetAllPoints(panel.body)

    local bar = V.Panel(p)
    bar:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    bar:SetHeight(36)
    ui.cancel = V.Button(bar, "Cancel auction", 112, 24, function()
        if not selected then return end
        ns.CancelOwned(selected, function(ok, msg)
            if ok then selected = nil end
            Say(msg, ok and "good" or "bad")
            Refresh()
        end)
        Refresh()
    end, true)
    ui.cancel:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
    ui.picked = V.Text(bar, 12, C.text)
    ui.picked:SetPoint("LEFT", bar, "LEFT", 10, 0)
    ui.picked:SetWidth(240)
    local hint = V.Text(bar, 11, C.muted)
    hint:SetJustifyH("RIGHT")
    hint:SetPoint("LEFT", ui.picked, "RIGHT", 10, 0)
    hint:SetPoint("RIGHT", ui.cancel, "LEFT", -12, 0)
    hint:SetText("A cancelled auction comes back through the game's mailbox.")
end

ns.AddPage("mine", { build = Build, render = Render, open = function() if not fresh then Read(RECENT) else ns.CheckPrices(RECENT) end end, idle = function()
    if ns.sell.cancelling then return "Cancelling: waiting for the game's answer..." end
    if ns.sell.ownedWaiting then return "Reading your auctions..." end
    if ns.CheckProgress() then return ns.CheckProgress() .. "." end
    local at = ns.CharState().ownedAt
    return at and ("Read " .. ns.FormatAge(time() - at) .. ". Select an auction to cancel it.") or "Press Refresh to read your auctions."
end })

local f = CreateFrame("Frame")
f:RegisterEvent("AUCTION_HOUSE_CLOSED")
f:SetScript("OnEvent", function() fresh, selected = false, nil end)
