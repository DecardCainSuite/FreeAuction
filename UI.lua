-- Free Auction - window (v0.2): Buy (shopping lists), Sell (posting list with Post and Skip),
-- My auctions (with undercut check and cancel), Mailbox (returned items), Sales, Scan, Options, Profiles.
-- One LibFreeUI window, free-standing or in Free Hub. Every action starts from a click here.

local ADDON, ns = ...
local UI = LibStub("LibFreeUI-1.0")
local C = UI.C
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

-- The auction house pages (kit) and the Free Hub window (hubKit): separate windows, separate pages.
local kit = UI:New({ name = "FreeAuctionWindow", title = "Free Auction", sub = "Buy, sell and my auctions open in the auction house",
                     addon = ADDON, icon = MEDIA .. "icon", circle = MEDIA .. "circle", shadow = MEDIA .. "shadow",
                     w = 980, h = 640 })
kit.o.tabs = {
    { "buy", "Buy" }, { "sell", "Sell" }, { "mine", "My auctions" }, { "mail", "Mailbox" },
    { "sales", "Sales" }, { "scan", "Scan" },
}
local hubKit = UI:New({ name = "FreeAuctionHubWindow", title = "Free Auction", sub = "Settings, profiles and sales. Buy, sell and my auctions open in the auction house",
                        addon = ADDON, icon = MEDIA .. "icon", circle = MEDIA .. "circle", shadow = MEDIA .. "shadow",
                        w = 980, h = 640 })
hubKit.o.tabs = { { "options", "Options" }, { "profiles", "Profiles" }, { "sales", "Sales" } }
ns.hubKit = hubKit
ns.kit = kit

local frame
local pages = {}
local salesView, scanInfo, scanLine, hubPages, hubFrame, hubSalesView
local mineView = "all"
local buyQtyBox, buyFindBox, newListBox, sellPriceBox, sellQtyBox, mineStatus, sellStatus, buyStatus, mailStatus
local sellRowSel = nil

-- ------------------------------------------------------------ small table helper

-- A table of rows with fixed columns and up to two action buttons at the right of each row.
-- cols = { { label, w, right } }. Set(rows): rows = { { cells = {...}, a1 = {label, fn, enabled}, a2 = {...} } }
local GAP = 12   -- space between two columns, so that headers and values never touch

local function Table(parent, cols, left, top, actW, rowH, maxRows)
    local T = { rows = {} }
    rowH = rowH or 24
    local x = left
    for _, c in ipairs(cols) do
        local fs = kit:Text(parent, 11, C.muted)
        fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, top)
        fs:SetWidth(c.w)
        fs:SetWordWrap(false)
        fs:SetText(string.upper(c.label))
        if c.right then fs:SetJustifyH("RIGHT") end
        x = x + c.w + GAP
    end
    local width = x - GAP - left
    local headerY = top - 18
    -- shown when the table is empty: says why
    T.empty = kit:Text(parent, 12, C.dim)
    T.empty:SetPoint("TOPLEFT", parent, "TOPLEFT", left, headerY - 4)
    T.empty:SetWidth(width + actW)
    local function Make(i)
        local f = CreateFrame("Frame", nil, parent)
        f:SetSize(width + actW, rowH)
        f:SetPoint("TOPLEFT", parent, "TOPLEFT", left, headerY - (i - 1) * rowH - 4)
        local cx = 0
        f.cells = {}
        for j, c in ipairs(cols) do
            local fs = kit:Text(f, 13, C.text)
            fs:SetPoint("LEFT", f, "LEFT", cx, 0)
            fs:SetWidth(c.w - 8)
            fs:SetWordWrap(false)
            if c.right then fs:SetJustifyH("RIGHT") end
            f.cells[j] = fs
            cx = cx + c.w + GAP
        end
        f.b2 = kit:Button(f, "", math.floor(actW / 2) - 4, false, function() end)
        f.b2:SetPoint("RIGHT", f, "RIGHT", 0, 0)
        f.b1 = kit:Button(f, "", math.floor(actW / 2) - 4, false, function() end)
        f.b1:SetPoint("RIGHT", f.b2, "LEFT", -6, 0)
        return f
    end
    function T:Set(rows, emptyMsg)
        rows = rows or {}
        self.empty:SetText(#rows == 0 and (emptyMsg or "") or "")
        -- maxRows nil: as many rows as the page's height holds below the header (the list fills the page)
        local limit = maxRows or math.max(1, math.floor((parent:GetHeight() + top - 52 - (T.bottom or 0)) / rowH))
        local shown = math.min(#rows, limit)
        for i = 1, limit do
            local r = self.rows[i]
            local d = rows[i]
            if i <= shown or (i == 1 and #rows == 0) then
                if not r then r = Make(i); self.rows[i] = r end
                r:Show()
                local data = d or { cells = { "" } }
                for j, fs in ipairs(r.cells) do fs:SetText(data.cells[j] or "") ; if data.color and data.color[j] then fs:SetTextColor(unpack(data.color[j])) else fs:SetTextColor(unpack(C.text)) end end
                for _, key in ipairs({ "b1", "b2" }) do
                    local b, a = r[key], data[key == "b1" and "a1" or "a2"]
                    if a then
                        b:Show(); b.label:SetText(a.label); b:SetEnabled(a.enabled ~= false)
                        b:SetScript("OnClick", function() a.fn() end)
                    else
                        b:Hide()
                    end
                end
            elseif r then
                r:Hide()
            end
        end
        if #rows > limit then
            self.more = self.more or kit:Text(parent, 11, C.muted)
            self.more:SetPoint("TOPLEFT", parent, "TOPLEFT", left, headerY - limit * rowH - 10)
            self.more:SetText(("… %d more: narrow the search or the list."):format(#rows - limit))
        elseif self.more then
            self.more:SetText("")
        end
    end
    return T
end

local function Label(parent, text, x, y, size, color)
    local fs = kit:Text(parent, size or 13, color or C.text)
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetText(text)
    return fs
end

local function Input(parent, width, x, y, text)
    local eb = kit:InputBox(parent, width, 24)
    eb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if text then eb:SetText(tostring(text)) end
    return eb
end

local function Btn(parent, label, width, primary, x, y, fn)
    local b = kit:Button(parent, label, width, primary, fn)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    return b
end

local function Rel(hours)
    if not hours or hours <= 0 then return "expired" end
    if hours < 1 then return math.floor(hours * 60) .. " min" end
    return math.floor(hours) .. " h"
end

-- ------------------------------------------------------------ BUY (the game's look, see AHView.lua)
-- Left: the shopping lists (a list opened shows its terms), or the recent searches.
-- Right: the results of the last search; an item opened shows its listings, the price and Buy Now.
local V = ns.V
local buyLists, buyTable, buyListingTable, buyStatus, buyFindBox, buyQtyBox, buyNameBox
local buyTabLists, buyTabRecent, buyDetail, buyAddBtn, buyDeleteBtn, buyConfirmBtn, buyBackBtn
local buyDetailIcon, buyDetailName, buyDetailQty, buyDetailUnit, buyDetailTotal
local buySide = "lists"                       -- "lists" or "recent": what the left column shows
local buyListSel, buyEditing, buyDeletePending = nil, nil, nil
local buyView, buyPending = "results", nil    -- "results", or "listings" once an item is opened
-- The last message of an action stays on the status line until the next action.
local buyNote = nil
local function BuyNote(msg)
    buyNote = msg
    buyStatus:SetText(msg or "")
end

-- The gap between a price and the lowest price of the last scan: "lowest", "+12 %", or why there is none.
local function ScanGap(itemID, price)
    local low = itemID and ns.LookupPrice(ns.RealmRecord(), itemID, time())
    if not low then return "no scan" end
    if not price or price <= 0 then return "see listings" end
    if price <= low then return "lowest" end
    return ("+%.0f %%"):format((price - low) / low * 100)
end

-- Deletes the selected list: the first press asks, the second deletes.
local function DeleteSelected()
    if not buyListSel then BuyNote("Select a list first.") return kit:Refresh() end
    if buyDeletePending ~= buyListSel then
        buyDeletePending = buyListSel
        BuyNote("Press Confirm to delete the list \"" .. buyListSel.name .. "\" and its terms.")
        return kit:Refresh()
    end
    local name = buyListSel.name
    ns.ShopDeleteList(ns.Shop(), buyListSel)
    buyListSel, buyDeletePending = nil, nil
    BuyNote("List deleted: " .. name .. ".")
    kit:Refresh()
end

-- Icons of the sidebar actions. The loupe is the game's search atlas (Auctionator's list sidebar uses it on
-- Forever); the pen is the game's public-note icon: to check in game, the action has a tooltip either way.
local ICON_EDIT = "Interface\\AddOns\\FreeAuction\\Media\\pen.tga"
local ICON_FIND = "common-search-magnifyingglass"

local function SearchTerm(t)
    ns.SearchFor(t, function(ok, msg) BuyNote(msg); kit:Refresh() end)
end

local function RenderBuy()
    local shop = ns.Shop()
    local listing = buyView == "listings"
    if not (buyListSel and buyListSel.name and ns.InList(shop.lists, buyListSel)) then buyListSel = shop.lists[1] end
    buyTabLists:Mark(buySide == "lists")
    buyTabRecent:Mark(buySide == "recent")
    buyDeleteBtn.label:SetText(buyDeletePending and buyDeletePending == buyListSel and "Confirm" or "Delete")
    buyAddBtn.label:SetText(buyEditing and "Save term" or "Add To List")

    -- left column
    local rows = {}
    if buySide == "lists" then
        for _, l in ipairs(shop.lists) do
            local sel = (l == buyListSel)
            rows[#rows + 1] = { text = (l.open and "- " or "+ ") .. l.name .. "  (" .. #l.terms .. ")",
                color = sel and V.C.gold or V.C.text, selected = sel,
                onClick = function() buyListSel = l; l.open = not l.open; kit:Refresh() end,
                actions = {
                    { icon = V.ICON_DELETE, fn = function() buyListSel = l; DeleteSelected() end },
                    { icon = ICON_EDIT, tip = "Rename list", fn = function()
                        buyListSel = l
                        buyNameBox:SetText(l.name)
                        BuyNote("Type the new name, then press Rename.")
                        kit:Refresh() end },
                    { atlas = ICON_FIND, tip = "Search this list", fn = function()
                        buyListSel = l
                        ns.SearchTerms(l.name, l.terms, function(ok, msg) BuyNote(msg); kit:Refresh() end)
                    end } } }
            if l.open then
                for ti, t in ipairs(l.terms) do
                    rows[#rows + 1] = { text = "\"" .. t .. "\"", color = V.C.dim, indent = 1,
                        actions = {
                            { icon = ICON_EDIT, tip = "Edit term", fn = function()
                                buyEditing = { list = l, index = ti }
                                buyFindBox:SetText(t)
                                BuyNote("Change the term, then press Save term.")
                                kit:Refresh() end },
                            { atlas = ICON_FIND, tip = "Search this term", fn = function() SearchTerm(t) end } } }
                end
            end
        end
    else
        for _, t in ipairs(shop.recent) do
            rows[#rows + 1] = { text = "\"" .. t .. "\"", color = V.C.text,
                actions = {
                    { label = "Find", fn = function() SearchTerm(t) end },
                    { label = "Add", fn = function()
                        if not buyListSel then BuyNote("Select a list first.") return kit:Refresh() end
                        local ok, why = ns.ShopAddTerm(buyListSel, t)
                        BuyNote(ok and ("Added to " .. buyListSel.name) or why)
                        kit:Refresh() end } } }
        end
    end
    buyLists:Set(rows)

    -- right: the results of the last search, or the listings of the item opened
    if listing then
        buyDetail:Show()
        buyTable:SetShown(false)
        buyListingTable:SetShown(true)
        local key = ns.shop.listingKey
        local icon, quality = V.ItemInfo(key and key.itemID)
        buyDetailIcon:SetTexture(icon)
        buyDetailName:SetText(ns.shop.listingName or "Listing")
        buyDetailName:SetTextColor(V.QualityColor(quality))
        local res, pendingPrice, cheapest = {}, nil, nil
        for _, l in ipairs(ns.shop.listings or {}) do
            local sel = buyPending and buyPending.auctionID == l.auctionID
            if sel then pendingPrice = l.price end
            if not cheapest and not l.mine then cheapest = l.price end
            res[#res + 1] = { cells = { l.price, tostring(l.qty) }, selected = sel,
                color = l.mine and { V.C.dim, V.C.dim } or nil,
                onClick = function()
                    if l.mine then BuyNote("That is your own auction.") return kit:Refresh() end
                    buyPending = { key = ns.shop.listingKey, auctionID = l.auctionID, price = l.price }
                    BuyNote("Press Buy Now to buy this auction for " .. ns.Money(l.price) .. ".")
                    kit:Refresh()
                end }
        end
        buyListingTable:Set(res, "No single auction for this item right now.")
        local price = pendingPrice or cheapest
        buyDetailUnit:SetText(price and V.Coins(price) or "-")
        buyDetailTotal:SetText(price and V.Coins(price) or "-")
        buyDetailQty:SetText("1")
        buyConfirmBtn:SetEnabled(buyPending ~= nil)
        if not buyNote then buyStatus:SetText("Listings for " .. (ns.shop.listingName or "this item") .. ": pick one, then Buy Now.") end
        return
    end

    buyDetail:Hide()
    buyTable:SetShown(true)
    buyListingTable:SetShown(false)
    local res = {}
    for _, r in ipairs(ns.shop.results or {}) do
        local itemID = r.itemID or (r.key and r.key.itemID)
        local onClick
        if r.commodity then
            onClick = function()
                local q = tonumber(buyQtyBox:GetText()) or 1
                ns.BuyCommodityUnits(r.itemID, q, function(ok, msg) BuyNote(msg); kit:Refresh() end)
            end
        else
            onClick = function()
                ns.ListingsFor(r.key, function(ok, rowsL)
                    if not ok then BuyNote(rowsL); kit:Refresh(); return end
                    ns.shop.listings, ns.shop.listingKey, ns.shop.listingName = rowsL, r.key, r.name
                    buyView, buyPending = "listings", nil
                    if #rowsL == 0 then BuyNote("No single auction for " .. r.name .. " right now.") end
                    kit:Refresh()
                end)
            end
        end
        local price = (r.price and r.price > 0) and r.price or "see listings"
        res[#res + 1] = { cells = { price, { name = r.name, itemID = itemID }, tostring(r.qty), ScanGap(itemID, r.price) },
            onClick = onClick }
    end
    buyTable:Set(res, "Search a term, or open a list and press Search.")
    if not buyNote then
        buyStatus:SetText(ns.shop.term and (#(ns.shop.results or {}) .. " result(s) for \"" .. ns.shop.term .. "\"") or "Search a term or a list.")
    end
end

local function BuildBuy(p)
    local function At(obj, x, y)
        obj:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
        return obj
    end
    -- top row: search term, search, add to list, quantity (for stackable items)
    At(V.Text(p, 13, V.C.gold), 12, -16):SetText("Search Term:")
    buyFindBox = At(V.Input(p, 280, 24), 112, -12)
    At(V.Button(p, "Search", 96, 24, function()
        ns.SearchFor(buyFindBox:GetText(), function(ok, msg) BuyNote(msg); kit:Refresh() end) end, true), 404, -12)
    buyAddBtn = At(V.Button(p, "Add To List", 112, 24, function()
        local t = buyFindBox:GetText()
        if buyEditing then
            local ok, why = ns.ShopEditTerm(buyEditing.list, buyEditing.index, t)
            BuyNote(ok and ("Term saved in " .. buyEditing.list.name) or why)
            if ok then buyEditing = nil; buyFindBox:SetText("") end
            return kit:Refresh()
        end
        local l = buyListSel
        if not l then BuyNote("Create or select a list first.") return kit:Refresh() end
        local ok, why = ns.ShopAddTerm(l, t)
        BuyNote(ok and ("Added to " .. l.name) or why)
        kit:Refresh()
    end), 508, -12)
    At(V.Text(p, 13, V.C.dim), 640, -16):SetText("Quantity:")
    buyQtyBox = At(V.Input(p, 60, 24), 718, -12)
    buyQtyBox:SetText("1")

    -- left column: the two tabs, the tree, then the list controls at the bottom
    buyTabLists = At(V.Button(p, "Shopping Lists", 150, 24, function() buySide = "lists"; kit:Refresh() end), 12, -46)
    buyTabRecent = At(V.Button(p, "Recent Searches", 150, 24, function() buySide = "recent"; kit:Refresh() end), 166, -46)
    buyLists = V.Tree(p, 12, -76, 104, 300)
    buyNameBox = V.Input(p, 300, 24)
    buyNameBox:SetText("")
    buyNameBox:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 66)
    local newBtn = V.Button(p, "New list", 72, 24, function()
        local l, why = ns.ShopAddList(ns.Shop(), buyNameBox:GetText())
        BuyNote(l and ("List created: " .. l.name) or why)
        if l then buyNameBox:SetText(""); buyListSel = l end
        kit:Refresh()
    end)
    newBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 34)
    buyRenameBtn = V.Button(p, "Rename", 72, 24, function()
        if not buyListSel then BuyNote("Select a list first.") return kit:Refresh() end
        local ok, why = ns.ShopRenameList(ns.Shop(), buyListSel, buyNameBox:GetText())
        BuyNote(ok and ("Renamed to " .. buyListSel.name) or why)
        if ok then buyNameBox:SetText("") end
        kit:Refresh()
    end)
    buyRenameBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 88, 34)
    buyDeleteBtn = V.Button(p, "Delete", 72, 24, DeleteSelected)
    buyDeleteBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 164, 34)
    local findList = V.Button(p, "Find list", 72, 24, function()
        if not buyListSel then BuyNote("Select a list first.") return kit:Refresh() end
        ns.SearchTerms(buyListSel.name, buyListSel.terms, function(ok, msg) BuyNote(msg); kit:Refresh() end)
    end, true)
    findList:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 240, 34)

    -- right: the results table, full width of the right column
    buyTable = V.List(p, {
        { label = "Price", w = 140, right = true, kind = "money" },
        { label = "Item", w = 250, kind = "item" },
        { label = "Qty", w = 60, right = true },
        { label = "vs scan low", w = 110, right = true },
    }, 330, -46, 44)

    -- the item opened: a detail block on the left of the right column, its listings on the right
    buyDetail = CreateFrame("Frame", nil, p)
    buyDetail:SetPoint("TOPLEFT", p, "TOPLEFT", 330, -46)
    buyDetail:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, 44)
    buyDetail:Hide()
    buyListingTable = V.List(buyDetail, {
        { label = "Buyout", w = 150, right = true, kind = "money" },
        { label = "Available", w = 110, right = true },
    }, 250, 0, 0)
    buyBackBtn = V.Button(buyDetail, "Back", 110, 24, function()
        buyView, buyPending = "results", nil
        kit:Refresh()
    end)
    buyBackBtn:SetPoint("TOPLEFT", buyDetail, "TOPLEFT", 0, 0)
    buyDetailIcon = buyDetail:CreateTexture(nil, "ARTWORK")
    buyDetailIcon:SetSize(44, 44)
    buyDetailIcon:SetPoint("TOPLEFT", buyDetail, "TOPLEFT", 0, -44)
    buyDetailName = V.Text(buyDetail, 15, V.C.text)
    buyDetailName:SetPoint("TOPLEFT", buyDetail, "TOPLEFT", 54, -46)
    buyDetailName:SetWidth(180)
    local function Row(y, label, value)
        local l = V.Text(buyDetail, 13, V.C.gold)
        l:SetPoint("TOPLEFT", buyDetail, "TOPLEFT", 0, y)
        l:SetText(label)
        local v = V.Text(buyDetail, 13, V.C.text)
        v:SetPoint("TOPLEFT", buyDetail, "TOPLEFT", 110, y)
        return v
    end
    buyDetailQty = Row(-112, "Quantity", "1")
    buyDetailUnit = Row(-142, "Unit Price", "-")
    buyDetailTotal = Row(-172, "Total Price", "-")
    buyConfirmBtn = V.Button(buyDetail, "Buy Now", 170, 30, function()
        if not buyPending then BuyNote("Pick a listing first."); return kit:Refresh() end
        local pick = buyPending
        buyPending = nil
        ns.BuyListing(pick, function(ok, msg)
            BuyNote(msg)
            if ok then buyView = "results" end
            kit:Refresh()
        end)
    end, true)
    buyConfirmBtn:SetPoint("TOPLEFT", buyDetail, "TOPLEFT", 0, -214)

    -- status line along the bottom
    buyStatus = V.Text(p, 12, V.C.dim)
    buyStatus:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 12)
    buyStatus:SetWidth(900)
    buyStatus:SetJustifyH("LEFT")
end

-- ------------------------------------------------------------ SELL (the game's look, see AHView.lua)
-- Left: the bag items by category, as icons with their count. Right: the chosen item (icon, name in its
-- quality colour), quantity with Max, buyout price in gold, silver and copper, duration, deposit and Post,
-- then the current prices of the item. Logic unchanged: the competing price is searched at once and the
-- price is filled one copper under it; then Post, or Post and Skip down the posting list.
local V = ns.V
local CELL, CELL_GAP, GRID_COLS = 40, 6, 8
local RX = 440                              -- left edge of the right column
local sellPanel = { hour = {} }
local sellPage, sellEmpty
local sellCells, sellHeads = {}, {}         -- pooled icon buttons and category labels
local sellBoxes = {}                        -- gold, silver and copper boxes of the buyout price

-- The buyout price is typed in three boxes. GetText and SetText keep the text form of the draft code
-- ("12g 5s 30c"), so the price logic is the same as before.
sellPriceBox = {}
function sellPriceBox:GetText()
    local g, s, c = sellBoxes.g:GetText(), sellBoxes.s:GetText(), sellBoxes.c:GetText()
    if g == "" and s == "" and c == "" then return "" end
    return ("%dg %ds %dc"):format(tonumber(g) or 0, tonumber(s) or 0, tonumber(c) or 0)
end
function sellPriceBox:SetText(t)
    local copper = ns.ParsePrice(t or "")
    if not copper then
        sellBoxes.g:SetText(""); sellBoxes.s:SetText(""); sellBoxes.c:SetText("")
        return
    end
    sellBoxes.g:SetText(tostring(math.floor(copper / 10000)))
    sellBoxes.s:SetText(tostring(math.floor(copper % 10000 / 100)))
    sellBoxes.c:SetText(tostring(copper % 100))
end

-- The lowest price of an item among the last browse results (rows without a price left out).
-- The cheapest row of the last search for this item (price above 0), or nil.
local function CheapestResult(itemID)
    local best
    for _, r in ipairs(ns.shop and ns.shop.results or {}) do
        if r.itemID == itemID and (r.price or 0) > 0 and (not best or r.price < best.price) then best = r end
    end
    return best
end
local function CompetingPrice(itemID)
    local best = CheapestResult(itemID)
    return best and best.price or nil
end
local function LowPrice(itemID)
    return CompetingPrice(itemID) or ns.LookupPrice(ns.RealmRecord(), itemID, time())
end

-- The bag items that can be sold: one row per item. Bound items are left out; ignored items stay, dimmed.
local function SellItems()
    local seen, out = {}, {}
    for _, r in ipairs(ns.API.BagItems()) do
        if not seen[r.itemID] and not r.bound then
            seen[r.itemID] = r
            out[#out + 1] = r
        end
    end
    return out
end

-- Category and icon of an item, from the client's item info (a fallback when the client has no answer).
local function CategoryOf(r)
    local ok, _, itemType, _, _, icon = pcall(C_Item.GetItemInfoInstant, r.link)
    if not ok then return "Other", V.FALLBACK_ICON end
    return itemType or "Other", icon or V.FALLBACK_ICON
end

-- Reuses the pooled widgets: make(i) creates the i-th one the first time it is needed.
local function Pooled(pool, i, make)
    local w = pool[i]
    if not w then w = make(); pool[i] = w end
    return w
end

local SelectItem
local function NewCell(page)
    local b = CreateFrame("Button", nil, page)
    b:SetSize(CELL, CELL)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    -- the state of the item: a strip along the bottom of the icon (orange to post, green listed, grey ignored)
    b.mark = b:CreateTexture(nil, "OVERLAY")
    b.mark:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.mark:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    b.mark:SetHeight(4)
    -- the count of the stack, bottom right, as the game shows it
    b.count = V.Text(b, 12, V.C.text, "OVERLAY")
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 4)
    b:SetScript("OnClick", function(self) SelectItem(self.itemID) end)
    -- hovering shows the name, the state and the planned price
    b:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Chooses an item: its competing price is searched at once; the price is filled in when the answer comes.
function SelectItem(itemID)
    sellRowSel = itemID
    sellPriceBox.forItem = nil
    local row
    for _, r in ipairs(SellItems()) do if r.itemID == itemID then row = r break end end
    if not row then return kit:Refresh() end
    ns.SearchFor(row.name, function(ok, msg)
        -- an answer that arrives after the player chose another item must not fill this one
        if itemID ~= sellRowSel then return end
        local best = CheapestResult(itemID)
        if ok and best then
            local d = ns.GetDraft(row)
            -- the price follows the latest search, unless the player typed one; an own listing that is the
            -- lowest is matched, not undercut
            if not d.typed then d.price = best.own and best.price or ns.Undercut(best.price) end
            if best.own then
                sellStatus:SetText("Your own listing is the lowest at " .. ns.Money(best.price) .. ": same price proposed.")
            else
                sellStatus:SetText("Competing price: " .. ns.Money(best.price) .. ". Price filled in one copper under it.")
            end
        else
            sellStatus:SetText(ok and "No competing listing found: set the price yourself." or tostring(msg))
        end
        sellPriceBox.forItem = nil     -- refill the boxes from the draft
        kit:Refresh()
    end)
    kit:Refresh()
end

-- to post, listed (one of my auctions has this item), or ignored
local STATE_LABEL = { todo = "to post", listed = "listed", ignored = "ignored" }
local STATE_COLOR = { todo = { 1, 0.54, 0.24, 1 }, listed = { 0.45, 0.85, 0.50, 1 }, ignored = { 0.4, 0.4, 0.42, 1 } }
local function StateOf(r)
    if ns.shopIgnore and ns.shopIgnore[r.itemID] then return "ignored" end
    local state = ns.CharState()
    for _, a in ipairs(state.owned or {}) do
        if a.itemID == r.itemID then return "listed" end
    end
    return "todo"
end

local function SelectedRow()
    for _, r in ipairs(SellItems()) do if r.itemID == sellRowSel then return r end end
    return nil
end

local function RenderSell()
    local items = SellItems()
    sellEmpty:SetText(#items == 0 and "Nothing to sell: no item in your bags, or the bags are not scanned yet." or "")

    -- group by category, categories in alphabetical order; a cell is drawn only when it fits in the page
    local cats, byCat = {}, {}
    for _, r in ipairs(items) do
        local cat, icon = CategoryOf(r)
        r.icon = icon
        if not byCat[cat] then byCat[cat] = {}; cats[#cats + 1] = cat end
        table.insert(byCat[cat], r)
    end
    table.sort(cats)
    local H = sellPage:GetHeight()
    local y, ci, hi = -58, 0, 0
    for _, cat in ipairs(cats) do
        hi = hi + 1
        local head = Pooled(sellHeads, hi, function() return V.Text(sellPage, 11, V.C.gold) end)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", sellPage, "TOPLEFT", 12, y)
        head:SetText(string.upper(cat))
        head:Show()
        local top = y - 22
        for i, r in ipairs(byCat[cat]) do
            local rowN, colN = math.floor((i - 1) / GRID_COLS), (i - 1) % GRID_COLS
            local yy = top - rowN * (CELL + CELL_GAP)
            if yy - CELL >= -H + 8 then
                ci = ci + 1
                local cell = Pooled(sellCells, ci, function() return NewCell(sellPage) end)
                cell.itemID = r.itemID
                cell.icon:SetTexture(r.icon)
                cell.count:SetText((r.count or 1) > 1 and tostring(r.count) or "")
                local st = StateOf(r)
                local planned = ns.GetDraft(r).price
                cell.stateName = st
                cell.mark:SetColorTexture(unpack(STATE_COLOR[st]))
                cell.tip = r.name .. "  -  " .. STATE_LABEL[st] .. "  -  planned: " .. (planned and ns.Money(planned) or "not set")
                cell:SetAlpha(st == "ignored" and 0.4 or 1)
                cell:ClearAllPoints()
                cell:SetPoint("TOPLEFT", sellPage, "TOPLEFT", 12 + colN * (CELL + CELL_GAP), yy)
                cell:Show()
            end
        end
        y = top - (math.floor((#byCat[cat] - 1) / GRID_COLS) + 1) * (CELL + CELL_GAP) - 10
    end
    for i = ci + 1, #sellCells do sellCells[i]:Hide() end
    for i = hi + 1, #sellHeads do sellHeads[i]:Hide() end

    -- the draft of the chosen item, on the right
    local seen = {}
    for _, r in ipairs(items) do seen[r.itemID] = r end
    local row = sellRowSel and seen[sellRowSel]
    for _, p in pairs(sellPanel) do if p.SetShown then p:SetShown(row ~= nil) end end
    if not row then sellStatus:SetText(#items > 0 and "Choose an item from the bags." or ""); return end
    for h, b in pairs(sellPanel.hour) do b:Mark(false) end
    local d = ns.GetDraft(row)
    local low = LowPrice(row.itemID)
    local icon, quality = V.ItemInfo(row.itemID)
    sellPanel.icon:SetTexture(icon)
    sellPanel.name:SetText(row.name)
    sellPanel.name:SetTextColor(V.QualityColor(quality))
    sellPanel.ref:SetText((row.commodity and "Posted per unit" or "Single item") .. "  -  lowest price: " .. (low and ns.Money(low) or "none yet, use Search price"))
    sellPanel.ignore.label:SetText(ns.shopIgnore and ns.shopIgnore[row.itemID] and "Include item" or "Ignore item")
    -- the boxes are filled when another item is chosen; while it stays chosen, what the player typed is kept
    if sellPriceBox.forItem ~= sellRowSel then
        sellPriceBox:SetText(d.price and ns.PriceInput(d.price) or "")
        sellQtyBox:SetText(tostring(d.qty or 1))
        sellPriceBox.forItem = sellRowSel
    end
    local qty = row.commodity and math.min(tonumber(sellQtyBox:GetText()) or d.qty, row.count) or 1
    sellQtyBox:SetEnabled(row.commodity == true)
    sellPanel.max:SetEnabled(row.commodity == true)
    for h, b in pairs(sellPanel.hour) do b:Mark(d.hours == h) end
    local price = ns.ParsePrice(sellPriceBox:GetText())
    local total = price and ns.DraftTotal(row.commodity, price, qty) or nil
    sellPanel.total:SetText(total and V.Coins(total) or "enter a price")
    -- deposit as the game computes it for these values
    if price and ns.ValidDuration(d.hours) then
        local dep, why = ns.API.Deposit(row.bag, row.slot, row.commodity == true, d.hours, qty)
        sellPanel.deposit:SetText(dep and V.Coins(dep) or ("unavailable: " .. tostring(why)))
        local warn = dep and total and ns.DepositTooHigh(dep, total)
        sellPanel.warn:SetText(warn and "Warning: the deposit is more than the net proceeds of this posting." or "")
    else
        sellPanel.deposit:SetText("enter a price to read it")
        sellPanel.warn:SetText("")
    end
    local lowest = LowPrice(row.itemID)
    if price and lowest then
        local pos, pct = ns.PositionOf(price, lowest)
        sellPanel.pos:SetText(pos == "best" and "You would be the lowest price." or pos == "under" and ("Someone is lower: you would be " .. string.format("%.0f", pct) .. " % above.") or "")
    else
        sellPanel.pos:SetText("")
    end
    -- queue controls
    local cur, pos, n = ns.QueueCurrent()
    sellPanel.queue:SetText(cur and ("Posting " .. pos .. " / " .. n) or "")
    sellPanel.skip:SetShown(cur ~= nil)
    sellPanel.stop:SetShown(cur ~= nil)
    sellPanel.post.label:SetText(cur and "Post" or "Post this item")

    -- the current prices of the item: the rows of the last search for it, cheapest first
    local cheap = {}
    for _, r in ipairs(ns.shop and ns.shop.results or {}) do
        if r.itemID == row.itemID then cheap[#cheap + 1] = r end
    end
    table.sort(cheap, function(a, b) return (a.price or 0) < (b.price or 0) end)
    local rowsC = {}
    for _, r in ipairs(cheap) do
        rowsC[#rowsC + 1] = { cells = { r.price or 0, tostring(r.qty) },
            selected = false }
    end
    sellPanel.current:Set(rowsC, "Search the price to see the current listings.")
end

local function ReadDraft(row)
    local d = ns.GetDraft(row)
    local price = ns.ParsePrice(sellPriceBox:GetText())
    d.price = price or d.price
    d.qty = row.commodity and tonumber(sellQtyBox:GetText()) or 1
    return d
end

local function BuildSell(p)
    sellPage = p
    local function At(obj, x, y)
        obj:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
        return obj
    end
    -- top: the posting list, its status line
    At(V.Button(p, "Post the list", 140, 24, function()
        local ids = {}
        local seen = {}
        for _, r in ipairs(ns.API.BagItems()) do
            if not seen[r.itemID] and not r.bound and not (ns.shopIgnore and ns.shopIgnore[r.itemID]) then
                seen[r.itemID] = true; ids[#ids + 1] = r.itemID
            end
        end
        local ok, why = ns.QueueStart(ids)
        sellStatus:SetText(ok and "Posting list started: Post or Skip each item." or why)
        kit:Refresh()
    end, true), 12, -12)
    sellStatus = At(V.Text(p, 12, V.C.dim), 164, -18)
    sellStatus:SetWidth(760)
    sellEmpty = At(V.Text(p, 12, V.C.dim), 12, -58)
    sellEmpty:SetWidth(400)

    -- right column: the item
    sellPanel.icon = p:CreateTexture(nil, "ARTWORK")
    sellPanel.icon:SetSize(40, 40)
    sellPanel.icon:SetPoint("TOPLEFT", p, "TOPLEFT", RX, -12)
    sellPanel.name = At(V.Text(p, 15, V.C.text), RX + 50, -12)
    sellPanel.name:SetWidth(440)
    sellPanel.ref = At(V.Text(p, 12, V.C.dim), RX + 50, -36)
    sellPanel.ref:SetWidth(440)

    -- quantity (commodities only), with Max
    sellPanel.qtyLabel = At(V.Text(p, 13, V.C.gold), RX, -76)
    sellPanel.qtyLabel:SetText("Quantity")
    sellQtyBox = V.Input(p, 70, 24)
    sellQtyBox:SetPoint("TOPLEFT", p, "TOPLEFT", RX + 96, -72)
    sellPanel.max = At(V.Button(p, "Max", 56, 24, function()
        local row = SelectedRow()
        if not row or not row.commodity then return end
        sellQtyBox:SetText(tostring(row.count))
        kit:Refresh()
    end), RX + 176, -72)

    -- buyout price: three boxes, each with its coin
    sellPanel.priceLabel = At(V.Text(p, 13, V.C.gold), RX, -112)
    sellPanel.priceLabel:SetText("Buyout Price")
    local function PriceBox(x, width, key, coin)
        local box = V.Input(p, width, 24)
        box:SetPoint("TOPLEFT", p, "TOPLEFT", x, -108)
        box:SetText("")
        box:SetScript("OnTextChanged", function(_, user)
            local d = user and sellRowSel and ns.drafts and ns.drafts[sellRowSel]
            if d then d.typed = true end
        end)
        sellBoxes[key] = box
        local c = At(V.Text(p, 12, V.C.text), x + width + 4, -112)
        c:SetText(("|TInterface\\MoneyFrame\\UI-%sIcon:14:14:2:0|t"):format(coin))
        sellPanel[key .. "Box"] = box
        sellPanel[key .. "Coin"] = c
    end
    PriceBox(RX + 96, 80, "g", "Gold")
    PriceBox(RX + 200, 50, "s", "Silver")
    PriceBox(RX + 278, 50, "c", "Copper")
    sellPanel.search = At(V.Button(p, "Search price", 120, 24, function()
        local row
        for _, r in ipairs(SellItems()) do if r.itemID == sellRowSel then row = r break end end
        if row then SelectItem(row.itemID) end
    end), RX + 350, -108)
    sellPanel.undercut = At(V.Button(p, "1 c under", 120, 24, function()
        local low = LowPrice(sellRowSel)
        if low then sellPriceBox:SetText(ns.PriceInput(ns.Undercut(low))) end
        if sellRowSel and ns.drafts[sellRowSel] then ns.drafts[sellRowSel].typed = true end
        kit:Refresh()
    end), RX + 350, -138)

    -- duration: one choice of three
    sellPanel.durLabel = At(V.Text(p, 13, V.C.gold), RX, -150)
    sellPanel.durLabel:SetText("Duration")
    for i, h in ipairs({ 2, 8, 24 }) do
        local b = At(V.Button(p, tostring(h) .. " h", 52, 24, function()
            ns.DraftSetHours(h)
            kit:Refresh()
        end), RX + 96 + (i - 1) * 58, -146)
        sellPanel.hour[h] = b
    end

    -- deposit, total, warnings
    sellPanel.depLabel = At(V.Text(p, 13, V.C.gold), RX, -186)
    sellPanel.depLabel:SetText("Deposit")
    sellPanel.deposit = At(V.Text(p, 13, V.C.text), RX + 96, -186)
    sellPanel.totLabel = At(V.Text(p, 13, V.C.gold), RX, -210)
    sellPanel.totLabel:SetText("Total Price")
    sellPanel.total = At(V.Text(p, 13, V.C.text), RX + 96, -210)
    sellPanel.warn = At(V.Text(p, 12, V.C.bad), RX, -232)
    sellPanel.warn:SetWidth(480)
    sellPanel.pos = At(V.Text(p, 12, V.C.dim), RX, -252)
    sellPanel.pos:SetWidth(480)

    -- Post, Skip and Stop list
    sellPanel.post = At(V.Button(p, "Post", 120, 26, function()
        local row
        for _, r in ipairs(SellItems()) do if r.itemID == sellRowSel then row = r break end end
        if not row then sellStatus:SetText("Choose an item first.") return end
        local d = ReadDraft(row)
        d.qty = row.commodity and (tonumber(sellQtyBox:GetText()) or 0) or 1
        local inQueue = ns.QueueCurrent() ~= nil
        ns.PostDraft(d, function(ok, msg)
            sellStatus:SetText(msg)
            if ok and inQueue then ns.QueueAdvance() end
            kit:Refresh()
        end)
        kit:Refresh()
    end, true), RX + 300, -186)
    sellPanel.queue = At(V.Text(p, 12, V.C.gold), RX, -276)
    sellPanel.queue:SetWidth(280)
    sellPanel.skip = At(V.Button(p, "Skip", 80, 24, function() ns.QueueSkip(); kit:Refresh() end), RX + 300, -212)
    sellPanel.stop = At(V.Button(p, "Stop list", 80, 24, function() ns.QueueStop(); kit:Refresh() end), RX + 384, -212)
    sellPanel.ignore = At(V.Button(p, "Ignore item", 120, 24, function()
        if not sellRowSel then return end
        ns.shopIgnore = ns.shopIgnore or {}
        ns.shopIgnore[sellRowSel] = not ns.shopIgnore[sellRowSel] or nil
        kit:Refresh()
    end), RX + 300, -244)

    -- current prices: the listings of the last search for this item
    sellPanel.current = V.List(p, {
        { label = "Buyout", w = 150, right = true, kind = "money" },
        { label = "Available", w = 110, right = true },
    }, RX, -300, 44)
    -- the panel stays hidden until an item is chosen
    for _, f in pairs(sellPanel) do if f.SetShown then f:SetShown(false) end end
    for _, f in pairs(sellBoxes) do f:SetShown(false) end
    sellQtyBox:SetShown(false)
end

-- Sets the duration of the selected item's draft (2, 8 or 24 hours).
function ns.DraftSetHours(h)
    for _, r in ipairs(SellItems()) do
        if r.itemID == sellRowSel then ns.GetDraft(r).hours = h return end
    end
end

-- ------------------------------------------------------------ MY AUCTIONS (the game's look, see AHView.lua)
-- The list shows my auctions, or only the undercut ones. Select a row, then cancel it: the item goes to the mailbox.
local mineList, mineStatus, mineView, mineSelID = nil, nil, "all", nil
local mineTabAll, mineTabUnder, mineCancel

local function SelectedAuction(owned)
    for _, a in ipairs(owned) do
        if a.auctionID == mineSelID then return a end
    end
    return nil
end

local function RenderMine()
    local state = ns.CharState()
    local owned = state.owned or {}
    local now = time()
    local rows, under = {}, 0
    for _, a in ipairs(owned) do
        local lowest = ns.LookupPrice(ns.RealmRecord(), a.itemID, now)
        local unit = a.buyout or a.bid or 0
        local perUnit = (a.quantity or 1) > 1 and unit / a.quantity or unit
        local pos, pct = ns.PositionOf(perUnit, lowest)
        local isUnder = pos == "under"
        if isUnder then under = under + 1 end
        if mineView == "all" or isUnder then
            local posText = pos == "best" and "Best price" or pos == "under" and ("Undercut, +" .. string.format("%.0f", pct) .. " %") or "No scan"
            local id = a.auctionID
            rows[#rows + 1] = { cells = { { name = a.name, itemID = a.itemID }, tostring(a.quantity or 1), perUnit, posText, Rel((a.timeLeft or 0) / 3600) },
                                color = { nil, nil, nil, isUnder and V.C.bad or nil },
                                selected = mineSelID == id,
                                onClick = function() mineSelID = id; kit:Refresh() end }
        end
    end
    mineList:Set(rows, state.ownedAt and "You have no auction up right now." or "No auction of yours is read yet. Press Read my auctions.")
    mineTabUnder.label:SetText("Undercut (" .. under .. ")")
    mineCancel:SetEnabled(SelectedAuction(owned) ~= nil)
    mineStatus:SetText(state.ownedAt and ("Last read from the game " .. ns.FormatAge(now - state.ownedAt) .. ".") or "Read my auctions to see them here.")
end

local function BuildMine(p)
    local function At(obj, x, y)
        obj:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
        return obj
    end
    At(V.Button(p, "Read my auctions", 160, 24, function()
        ns.RefreshOwned()
        mineStatus:SetText("Reading my auctions from the game...")
    end, true), 12, -14)
    mineTabAll = At(V.Button(p, "My auctions", 120, 24, function() mineView = "all"; kit:Refresh() end), 184, -14)
    mineTabUnder = At(V.Button(p, "Undercut", 120, 24, function() mineView = "under"; kit:Refresh() end), 310, -14)
    At(V.Button(p, "Scan now", 110, 24, function() ns.Open("scan") end), 436, -14)
    mineStatus = V.Text(p, 12, V.C.dim)
    mineStatus:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -46)
    mineStatus:SetWidth(900)
    mineList = V.List(p, {
        { label = "Item", w = 260, kind = "item" },
        { label = "Qty", w = 60, right = true },
        { label = "My price (unit)", w = 160, right = true, kind = "money" },
        { label = "Position", w = 200 },
        { label = "Left", w = 90, right = true },
    }, 12, -72, 44)
    mineCancel = V.Button(p, "Cancel auction", 140, 24, function()
        local a = SelectedAuction(ns.CharState().owned or {})
        if not a then return mineStatus:SetText("Select an auction first.") end
        ns.CancelOwned(a.auctionID, function(ok, msg)
            mineSelID = nil
            mineStatus:SetText(msg)
            kit:Refresh()
        end)
    end, true)
    mineCancel:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 12)
    local hint = V.Text(p, 11, V.C.dim)
    hint:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 162, 19)
    hint:SetText("Cancelling sends the item to the mailbox. Take it there, then post it again from Sell.")
end

-- ------------------------------------------------------------ MAILBOX (the game's look, see AHView.lua)
-- Items returned by cancelled and expired auctions. Select a row, then Take (when the mailbox is open) or Forget.

local mailList, mailStatus, mailSelKey, mailTake, mailForget

local function SelectedReturn(state)
    for _, r in ipairs(state.returns or {}) do
        if r.key == mailSelKey then return r end
    end
    return nil
end

local function RenderMail()
    local state = ns.CharState()
    local rows = {}
    for _, r in ipairs(state.returns or {}) do
        local key = r.key
        rows[#rows + 1] = { cells = { { name = r.name, itemID = r.itemID }, tostring(r.quantity or 1), r.reason or "" },
                            selected = mailSelKey == key,
                            onClick = function() mailSelKey = key; kit:Refresh() end }
    end
    mailList:Set(rows, "The mailbox has no returned item.")
    local has = SelectedReturn(state) ~= nil
    mailTake:SetEnabled(has)
    mailForget:SetEnabled(has)
    mailStatus:SetText(#(state.returns or {}) > 0 and "Open the auction house mailbox to take items. Forget removes an item you took by hand."
                       or "Nothing in the mailbox: cancelled and expired auctions appear here.")
end

local function BuildMail(p)
    mailStatus = V.Text(p, 12, V.C.dim)
    mailStatus:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -14)
    mailStatus:SetWidth(900)
    mailList = V.List(p, {
        { label = "Item", w = 300, kind = "item" },
        { label = "Qty", w = 70, right = true },
        { label = "Reason", w = 220 },
    }, 12, -44, 44)
    mailTake = V.Button(p, "Take", 110, 24, function()
        local r = SelectedReturn(ns.CharState())
        if not r then return mailStatus:SetText("Select an item first.") end
        ns.ClaimReturn(r.key, function(ok, msg)
            mailSelKey = nil
            mailStatus:SetText(msg)
            kit:Refresh()
        end)
    end, true)
    mailTake:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 12, 12)
    mailForget = V.Button(p, "Forget", 110, 24, function()
        local r = SelectedReturn(ns.CharState())
        if not r then return mailStatus:SetText("Select an item first.") end
        ns.ForgetReturn(r.key)
        mailSelKey = nil
        kit:Refresh()
    end)
    mailForget:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 130, 12)
    local hint = V.Text(p, 11, V.C.dim)
    hint:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 252, 19)
    hint:SetText("Taking an item is done in the mailbox, with the mailbox open. The game then puts it in the bags.")
end

-- ------------------------------------------------------------ text pages (Sales, Scan)

function ns.ScanInfoText()
    local record = ns.RealmRecord()
    local head = "Auction house: " .. (ns.ahOpen and "open" or "closed") .. "   ·   Realm: " .. ns.RealmName()
    if not record then return head .. "\nNo scan recorded for this realm." end
    local text = head
    if record.scanAt then
        text = text .. ("\nLast complete scan: %d items with a price, %s."):format(record.count or 0, ns.FormatAge(time() - record.scanAt))
    else
        text = text .. "\nNo complete scan for this realm yet."
    end
    if record.partialAt then
        text = text .. ("\nLast partial scan: %s, the prices it read are kept."):format(ns.FormatAge(time() - record.partialAt))
    end
    return text
end

local ScopeLists   -- defined below, with the chart; declared here so the sales text can call it

function ns.SalesText()
    local sales, purchases = ScopeLists()
    local lines = { "Characters: " .. (salesChar or "all") .. "   (button above changes it)", "" }
    local function block(title, list, verb)
        local total, count = ns.SalesTotal(list)
        lines[#lines + 1] = ("%s: %s in %d %s."):format(title, ns.Money(total), count, verb)
        lines[#lines + 1] = "By day"
        local days = ns.DayTotals(list, function(t) return date("%Y-%m-%d", t) end)
        if #days == 0 then lines[#lines + 1] = "Nothing recorded." end
        for i = 1, math.min(#days, 14) do
            local d = days[i]
            lines[#lines + 1] = ("%s   %s   (%d)"):format(d.day, ns.Money(d.total), d.count)
        end
        lines[#lines + 1] = ""
    end
    block("Sold", sales, "sales")
    block("Bought and won", purchases, "purchases")
    return table.concat(lines, "\n")
end

-- ------------------------------------------------------------ build the window

-- ------------------------------------------------------------ history: character filter and days chart

local salesChar = nil            -- nil = all characters, else a "name - realm" key
local CHART_DAYS = 14
local chartKind = "sold"         -- "sold" or "bought": what the chart counts

-- Sales and purchases of the selected character, or of all characters.
function ScopeLists()
    local db = ns.Store()
    local sales, purchases = {}, {}
    local function add(c)
        for _, s in ipairs(c.sales or {}) do sales[#sales + 1] = s end
        for _, s in ipairs(c.purchases or {}) do purchases[#purchases + 1] = s end
    end
    if salesChar then
        if db.chars[salesChar] then add(db.chars[salesChar]) end
    else
        for _, c in pairs(db.chars) do add(c) end
    end
    return sales, purchases
end

-- Cycles the filter: all characters, then each character in name order.
local function CycleChar()
    local keys = {}
    for k in pairs(ns.Store().chars) do keys[#keys + 1] = k end
    table.sort(keys)
    if #keys == 0 then salesChar = nil return end
    if salesChar == nil then salesChar = keys[1] return end
    for i, k in ipairs(keys) do
        if k == salesChar then salesChar = keys[i + 1]; return end
    end
    salesChar = nil
end

-- Each Sales page (auction house, Free Hub) has its own chart: view = { bars, days, title }.
-- The choices (sold or bought, the character) are shared, so both pages show the same thing.
local function UpdateChart(view)
    local sales, purchases = ScopeLists()
    local list = chartKind == "sold" and sales or purchases
    view.title:SetText(chartKind == "sold" and "SOLD PER DAY, LAST 14 DAYS" or "BOUGHT PER DAY, LAST 14 DAYS")
    local per = {}
    for _, s in ipairs(list) do
        local k = date("%Y-%m-%d", s.time or 0)
        per[k] = (per[k] or 0) + (s.total or 0)
    end
    local now, maxv, vals = time(), 0, {}
    for i = 1, CHART_DAYS do
        local t = now - (CHART_DAYS - i) * 86400
        local val = per[date("%Y-%m-%d", t)] or 0
        vals[i] = val
        if val > maxv then maxv = val end
        view.days[i]:SetText(date("%d/%m", t))
    end
    for i = 1, CHART_DAYS do
        local h = maxv > 0 and math.max(1, vals[i] / maxv * 200) or 1
        view.bars[i]:SetHeight(h)
    end
end

local function BuildChart(p, k)
    local view = { bars = {}, days = {} }
    local area = CreateFrame("Frame", nil, p)
    area:SetPoint("TOPLEFT", p, "TOPLEFT", 470, -54)
    area:SetSize(480, 250)
    local bg = area:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.098, 0.104, 0.118, 1)
    local colW = 480 / CHART_DAYS
    for i = 1, CHART_DAYS do
        local bar = area:CreateTexture(nil, "ARTWORK")
        bar:SetColorTexture(1, 0.54, 0.24, 0.9)
        bar:SetWidth(colW - 10)
        bar:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", (i - 1) * colW + 5, 24)
        bar:SetHeight(1)
        view.bars[i] = bar
        local lbl = k:Text(area, 10, C.dim)
        lbl:SetPoint("TOP", area, "BOTTOMLEFT", (i - 1) * colW + colW / 2, -4)
        view.days[i] = lbl
    end
    view.title = k:Text(p, 11, C.muted)
    view.title:SetPoint("TOPLEFT", p, "TOPLEFT", 470, -30)
    Btn(p, "Show sold / bought", 160, false, 700, -14, function()
        chartKind = chartKind == "sold" and "bought" or "sold"
        k:Refresh()
    end)
    return view
end

-- The Sales page: the text on the left, the days chart on the right, one character or all.
local function BuildSalesPage(p, k)
    Btn(p, "Character: change", 200, false, k.PAD, -14, function()
        CycleChar(); k:Refresh()
    end)
    local text = k:Text(p, 12, C.text)
    text:SetPoint("TOPLEFT", p, "TOPLEFT", k.PAD, -54)
    text:SetWidth(420)
    text:SetJustifyV("TOP")
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    local view = BuildChart(p, k)
    view.text = text
    return view
end

-- ------------------------------------------------------------ Sales page, auction house (the game's look)
-- The same chart as the Free Hub page (UpdateChart), built from the shared elements of AHView.lua.
local function BuildSalesAH(p)
    local view = { bars = {}, days = {} }
    V.Button(p, "Character: change", 170, 24, function() CycleChar(); kit:Refresh() end):SetPoint("TOPLEFT", p, "TOPLEFT", 12, -14)
    V.Button(p, "Show sold / bought", 170, 24, function()
        chartKind = chartKind == "sold" and "bought" or "sold"
        kit:Refresh()
    end):SetPoint("TOPLEFT", p, "TOPLEFT", 196, -14)
    view.text = V.Text(p, 12, V.C.text)
    view.text:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -50)
    view.text:SetWidth(420)
    view.text:SetJustifyV("TOP")
    view.text:SetJustifyH("LEFT")
    view.text:SetWordWrap(true)
    local area = CreateFrame("Frame", nil, p)
    area:SetPoint("TOPLEFT", p, "TOPLEFT", 470, -54)
    area:SetSize(480, 250)
    local bg = area:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(V.C.inset[1], V.C.inset[2], V.C.inset[3], 1)
    local colW = 480 / CHART_DAYS
    for i = 1, CHART_DAYS do
        local bar = area:CreateTexture(nil, "ARTWORK")
        bar:SetColorTexture(V.C.gold[1], V.C.gold[2], V.C.gold[3], 0.9)
        bar:SetWidth(colW - 10)
        bar:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", (i - 1) * colW + 5, 24)
        bar:SetHeight(1)
        view.bars[i] = bar
        local lbl = V.Text(area, 10, V.C.dim)
        lbl:SetPoint("TOP", area, "BOTTOMLEFT", (i - 1) * colW + colW / 2, -4)
        view.days[i] = lbl
    end
    view.title = V.Text(p, 11, V.C.dim)
    view.title:SetPoint("TOPLEFT", p, "TOPLEFT", 470, -30)
    return view
end

-- Each page is rendered on its own: an error in one page is recorded and does not stop the others.
-- The error is shown in the chat, kept in the saved data, and passed to the game's error handler (BugJar).
local function Safe(name, fn)
    local ok, err = pcall(fn)
    if not ok then
        local db = ns.Store()
        db.errors = db.errors or {}
        table.insert(db.errors, { time = time(), event = "page " .. name, err = tostring(err) })
        if ns.LogAction then ns.LogAction(db, "page error " .. name .. ": " .. tostring(err), time()) end
        ns.Print("|cffff4040Error|r on the " .. name .. " page: " .. tostring(err))
        local handler = geterrorhandler and geterrorhandler()
        if handler then pcall(handler, "FreeAuction " .. name .. ": " .. tostring(err)) end
    end
end

-- ------------------------------------------------------------ auction house pages (AHTab.lua moves them)

local function Build()
    pages = kit:Build()
    frame = kit.frame
    BuildBuy(pages.buy)
    BuildSell(pages.sell)
    BuildMine(pages.mine)
    BuildMail(pages.mail)
    salesView = BuildSalesAH(pages.sales)

    -- Scan: one button, one scan at a time (nothing scans on its own)
    local p = pages.scan
    local title = V.Text(p, 13, V.C.gold)
    title:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -14)
    title:SetText("PRICE SCAN")
    local hint = V.Text(p, 12, V.C.dim)
    hint:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -40)
    hint:SetWidth(880)
    hint:SetWordWrap(true)
    hint:SetJustifyH("LEFT")
    hint:SetText("Open the auction house, then press Scan. One scan reads every listing once, a page at a time. Nothing scans on its own. Prices are the lowest seen per item, the last scan is kept for each realm.")
    V.Button(p, "Scan the auction house", 240, 24, function() ns.StartScan(); kit:Refresh() end, true):SetPoint("TOPLEFT", p, "TOPLEFT", 12, -92)
    V.Button(p, "Stop", 110, 24, function() ns.StopScan(); kit:Refresh() end):SetPoint("TOPLEFT", p, "TOPLEFT", 264, -92)
    scanLine = V.Text(p, 12, V.C.text)
    scanLine:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -130)
    scanLine:SetWidth(880)
    scanInfo = V.Text(p, 12, V.C.dim)
    scanInfo:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -162)
    scanInfo:SetWidth(880)
    scanInfo:SetJustifyH("LEFT")
    scanInfo:SetWordWrap(true)

    kit:OnRefresh(function()
        Safe("scan", function()
            if scanLine then scanLine:SetText(ns.scanStatus or (ns.scanning and "Scan running..." or "")) end
            if scanInfo then scanInfo:SetText(ns.ScanInfoText()) end
        end)
        Safe("sales", function() if salesView then salesView.text:SetText(ns.SalesText()) end end)
        Safe("chart", function() if salesView then UpdateChart(salesView) end end)
        if pages.buy then Safe("buy", RenderBuy) end
        if pages.sell then Safe("sell", RenderSell) end
        if pages.mine then Safe("mine", RenderMine) end
        if pages.mail then Safe("mail", RenderMail) end
    end)
    kit:Refresh()
    frame:HookScript("OnShow", function() kit:Refresh() end)
end

local function DoBuild() if not kit.frame then Build() end end

-- The pages, for the auction house tab (AHTab.lua), which moves them into the auction house window.
function ns.GetPages() DoBuild() return pages end

-- ------------------------------------------------------------ Free Hub window: Options, Profiles, Sales

-- The Hub window has its own pages: they never leave it, and the auction house pages never leave the
-- auction house. The code below uses hubKit (the local kit shadows the module one).
local function BuildHub()
    local kit = hubKit
    hubPages = kit:Build()
    hubFrame = kit.frame
    local pages = hubPages
    hubSalesView = BuildSalesPage(pages.sales, kit)

    local p = pages.options
    local c = kit:Column(p)
    local function P() return ns.P() end
    c:Section("Low-price warning")
    c:Hint("When you post an item below this share of the lowest price of the last scan, a warning is printed. It never blocks the posting.", true)
    c:Slider("Threshold (% of the lowest price)", function() return P().threshold end,
        function(v) P().threshold = math.floor(v); kit:Refresh() end,
        { lo = 50, hi = 100, step = 1, min = 1, max = 100 })
    c:Switch("Warning active", function() return P().guard end, function(v) P().guard = v; kit:Refresh() end)
    c:Switch("Sound with the warning", function() return P().sound end, function(v) P().sound = v; kit:Refresh() end)
    c:Switch("Warn when the deposit is above the net proceeds", function() return P().depWarn end, function(v) P().depWarn = v; kit:Refresh() end)
    c:Section("Tooltips")
    c:Hint("The lowest price of the last scan appears at the end of an item tooltip, with the age of the scan. Nothing is sent to the auction house for it.", true)

    kit:ProfilesPage(pages.profiles, { mgr = function() return ns.profiles end, title = "Free Auction" })

    kit:OnRefresh(function()
        Safe("sales", function() if hubSalesView then hubSalesView.text:SetText(ns.SalesText()) end end)
        Safe("chart", function() if hubSalesView then UpdateChart(hubSalesView) end end)
    end)
    kit:Refresh()
    hubFrame:HookScript("OnShow", function() kit:Refresh() end)
end

local function DoBuildHub() if not hubKit.frame then BuildHub() end end

-- The auction house window: no standalone tabs, so the tab list only names the auction house pages.
kit.o.tabShown = function() return true end

-- LibFreeUI's Kit:Refresh runs the renderers only while its own window is shown. The pages also live in
-- the auction house tab, where that window is hidden, so the renderers ran never and the pages stayed
-- empty. This instance override also runs them when the auction house tab is open (the library is shared
-- with other addons, so it is not changed).
function kit:Refresh()
    local shown = (self.frame and self.frame:IsShown()) or (ns.AHIsOpen and ns.AHIsOpen())
    if shown then for _, fn in ipairs(self.refreshers) do fn() end end
end

-- Any change refreshes the pages: they live in the auction house tab or in the Free Hub window.
ns.OnChanged = function() kit:Refresh(); hubKit:Refresh() end
ns.OnProfileChanged = function() kit:Refresh(); hubKit:Refresh() end

hubKit:RegisterHub("FreeAuction", DoBuildHub, function(show)
    if ns.ApplyMinimapVisibility then ns.ApplyMinimapVisibility(show) end
end)

function ns.Toggle()
    -- With the auction house open, its tabs are the window (AHTab.lua); otherwise the Free Hub window.
    if ns.AHIsOpen and ns.AHIsOpen() then ns.AHSelect(); return end
    hubKit:Toggle("FreeAuction", DoBuildHub)
end

function ns.Open(tab)
    if ns.AHIsOpen and ns.AHIsOpen() then ns.AHSelect(tab); return end
    DoBuildHub()
    if not (hubKit.frame and hubKit.frame:IsShown()) then ns.Toggle() end
    if tab and hubKit.Select then hubKit:Select(tab) end
end
