-- Free Auction - the Sell page. Left: the items of the bags that can be sold, as icons by category. Right:
-- the list of what is ready to post; an item chosen shows its price, quantity, duration, deposit and the
-- current offers. Choosing an item reads its competing price; Post sends exactly what the page shows.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local ui = {}
local selected                   -- itemID of the item chosen
local reading                    -- itemID whose competing price is being read
local offers                     -- { itemID, rows }: the current offers of the item chosen
local filled                     -- itemID whose draft is in the fields
local bagOffset = 0
local turn = 0                   -- counts the readings: the answer to an older one is dropped
local PRICE_AGE = 120           -- seconds a price serves for the lots posted one after the other

local function Refresh() ns.RefreshPage() end
local function Say(text, kind) ns.Say("sell", text, kind) end

-- ------------------------------------------------------------ items

local SellItems = ns.API.SellRows

-- The draft of an item. What the player chose for it (typed, chosen, timed) stays until it is posted; the rest follows
-- the selling defaults, the market (d.market: the lowest offer read) and the bags.
local function Draft(r)
    local d = ns.GetDraft(r)
    if not d.typed then
        if d.market then d.price = ns.ProposedPrice(d.market.price, d.market.own) else d.price = ns.DefaultDraft(r).price end
    end
    if not d.chosen then d.qty = ns.DefaultQty(r) end
    if not d.timed then d.hours = ns.P().sellHours end
    return d
end

-- The cheapest row of the last price check for this item (price above 0), or nil.
local function CheapestResult(itemID)
    local best
    for _, r in ipairs(ns.shop.market or {}) do
        if r.itemID == itemID and (r.price or 0) > 0 and (not best or r.price < best.price) then best = r end
    end
    return best
end
local function LowPrice(itemID)
    -- the offers on screen are the most recent answer
    if offers and offers.itemID == itemID and offers.rows[1] then return offers.rows[1].price end
    local best = CheapestResult(itemID)
    return best and best.price or (ns.LookupPrice(ns.RealmRecord(), itemID, time()))
end

local STATES = { todo = { "To post", C.accent }, listed = { "Listed", C.good }, ignored = { "Ignored", C.muted } }
local function StateOf(itemID, listed)
    if ns.shopIgnore and ns.shopIgnore[itemID] then return "ignored" end
    return listed[itemID] and "listed" or "todo"
end
local function ListedItems()
    local t = {}
    for _, a in ipairs(ns.CharState().owned or {}) do if a.status ~= 1 then t[a.itemID] = true end end
    return t
end

-- ------------------------------------------------------------ actions

-- Chooses an item: its current offers are read at once, and Post waits for them. One request for a commodity, whose
-- offers are found by its id alone (as Auctionator does); two for the rest, whose variant is found by a search first.
local function Select(itemID)
    selected, filled, offers = itemID, nil, nil
    if ui.price then ui.price:Drop() end
    Say(nil)
    local _, byID = SellItems()
    local row = byID[itemID]
    if not row then return Refresh() end
    reading, turn = itemID, turn + 1
    local mine = turn
    local function Wanted() return turn == mine and selected == itemID end
    -- the answer is there: the price follows the market unless the player typed one; my own lowest auction is matched
    local function Done(rows, price, own, text, kind)
        if turn == mine then reading = nil end
        if not Wanted() then return Refresh() end            -- the player chose another item meanwhile
        offers = { itemID = itemID, rows = rows, at = time() }
        local d = ns.GetDraft(row)
        if price then
            if not d.typed then d.market = { price = price, own = own } end
            if own then text, kind = "Your own auction is the lowest: same price proposed.", "good"
            elseif not d.typed then
                text = ns.P().sellPrice == "match" and "Price set to the lowest offer." or "Price set one copper under the lowest offer."
            end
        end
        if text then Say(text, kind) end
        filled = nil
        Refresh()
    end
    local function Search()
        ns.SearchFor(row.name, function(ok, msg)
            if not Wanted() then return Done() end
            local best = ok and CheapestResult(itemID)
            if not best then
                return Done({}, nil, nil, ok and "Nobody sells this item right now: set the price yourself." or tostring(msg), not ok and "bad" or nil)
            end
            ns.ListingsFor(best.key, function(done, rows)
                -- the offers read one by one are more exact than the price of the search
                local first = done and rows[1]
                Done(done and rows or {}, first and first.price or best.price, first and first.mine or not first and best.own)
            end, best.commodity)
        end, true)
    end
    ns.WhenFree(function()
        local key = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
        -- the game often ignores the request for an item it has not loaded yet: the search is the safe way then
        if not row.commodity or not ns.API.KeyInfo(key) then return Search() end
        ns.ListingsFor(key, function(done, rows)
            if not Wanted() then return Done() end
            local first = done and rows[1]
            if first then return Done(rows, first.price, first.mine) end
            Search()                    -- an empty answer is sometimes wrong: the search tells
        end, true)
    end, Wanted)
    Refresh()
end

local function ShowAll()
    selected, offers = nil, nil
    Say(nil)
    Refresh()
end

-- The queue moved: its current item is chosen, or the page goes back to the list when it is over.
local function FollowQueue()
    local id = ns.QueueCurrent()
    if id then return Select(id) end
    selected, offers = nil, nil
    Refresh()
end

local function StartList()
    local listed, ids = ListedItems(), {}
    for _, r in ipairs((SellItems())) do
        if StateOf(r.itemID, listed) == "todo" then ids[#ids + 1] = r.itemID end
    end
    -- asking what an item is loads it: its offers can then be read in one request when its turn comes
    for _, id in ipairs(ids) do ns.API.KeyInfo({ itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }) end
    local ok, why = ns.QueueStart(ids)
    if not ok then Say(why, "bad"); return Refresh() end
    FollowQueue()
end

local function Post()
    local _, byID = SellItems()
    local row = byID[selected]
    if not row then Say("This item is no longer in your bags.", "bad"); return Refresh() end
    local d = ns.GetDraft(row)
    d.price = ui.price:Value()
    d.qty = row.commodity and (tonumber(ui.qty.box:GetText()) or 0) or 1
    ui.price:Drop()
    ui.qty.box:ClearFocus()
    local itemID = selected
    -- lots: with the quantity of the options, the item stays until its last units; a quantity chosen by hand is one posting
    local left = row.commodity and not d.chosen and ns.P().sellRepeat and row.total - d.qty or 0
    ns.PostDraft(d, function(ok, msg)
        local shown = selected == itemID        -- read first: moving the queue draws the page, which forgets an item gone
        if ok and left > 0 and (shown or ns.QueueCurrent() == itemID) then
            ns.drafts[itemID] = d               -- same price and duration for the next lot
            msg = ("%s %d left: Post again for the next ones."):format(msg, left)
            -- a long series: the price is read again from time to time, a posting never leaves at an old one
            if shown and not d.typed and offers and time() - offers.at > PRICE_AGE then Select(itemID) end
        elseif ok and ns.QueueCurrent() == itemID then
            ns.QueueAdvance()
            if shown then FollowQueue() end
        elseif ok and selected == itemID then
            selected, offers = nil, nil
        end
        Say(msg, ok and "good" or "bad")
        Refresh()
    end)
    Refresh()
end

-- Sets the duration of the chosen item (2, 8 or 24 hours).
function ns.DraftSetHours(h)
    local _, byID = SellItems()
    if byID[selected] then
        local d = ns.GetDraft(byID[selected])
        d.hours, d.timed = h, true
    end
end

local function SetPrice(copper)
    local _, byID = SellItems()
    if not copper or not byID[selected] then return end
    local d = ns.GetDraft(byID[selected])
    d.price, d.typed = copper, true
    ui.price:Drop()
    filled = nil
    Refresh()
end

-- ------------------------------------------------------------ drawing: the bags

local CELL, STEP, COLS, HEADH = 35, 39, 5, 20

local function NewCell()
    local b = CreateFrame("Button", nil, ui.grid)
    b:SetSize(CELL, CELL)
    b.icon = V.Icon(b, CELL)
    b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
    -- texts and marks above the icon frame
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints(b)
    top:SetFrameLevel(b.icon:GetFrameLevel() + 1)
    b.shade = V.Fill(top, { 0, 0, 0, 0.6 }, "ARTWORK")
    b.shade:SetPoint("BOTTOMLEFT", top, "BOTTOMLEFT", 1, 1)
    b.shade:SetPoint("BOTTOMRIGHT", top, "BOTTOMRIGHT", -1, 1)
    b.shade:SetHeight(13)
    b.count = V.Text(top, 11, C.text)
    b.count:SetJustifyH("RIGHT")
    b.count:SetPoint("BOTTOMRIGHT", top, "BOTTOMRIGHT", -3, 2)
    b.ring = V.Glyph(top, "circle", 11, { 0.05, 0.05, 0.06, 1 }, "ARTWORK")
    b.ring:SetPoint("TOPRIGHT", top, "TOPRIGHT", 3, 3)
    b.dot = V.Glyph(top, "circle", 7, C.accent)
    b.dot:SetPoint("CENTER", b.ring, "CENTER", 0, 0)
    V.Border(top, 1)
    b.frame = top
    V.Fill(top, C.over, "HIGHLIGHT"):SetAllPoints(top)
    b:SetScript("OnClick", function(s) Select(s.itemID) end)
    b:SetScript("OnEnter", function(s) V.ItemTip(s, s.itemID, s.tip) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function RenderBags(items, listed)
    -- lines: a category title, or up to five icons
    local cats, byCat = {}, {}
    for _, r in ipairs(items) do
        local ok, _, kind = pcall(C_Item.GetItemInfoInstant, r.link)
        kind = ok and kind ~= "" and kind or "Other"
        if not byCat[kind] then byCat[kind] = {}; cats[#cats + 1] = kind end
        table.insert(byCat[kind], r)
    end
    table.sort(cats)
    local lines = {}
    for _, cat in ipairs(cats) do
        lines[#lines + 1] = { title = cat, n = #byCat[cat], h = HEADH }
        for i = 1, #byCat[cat], COLS do
            local l = { h = STEP }
            for k = i, math.min(i + COLS - 1, #byCat[cat]) do l[#l + 1] = byCat[cat][k] end
            lines[#lines + 1] = l
        end
    end
    -- the furthest first line that still fills the height
    local H = (ui.grid:GetHeight() or 0) - 6
    local last, h = #lines, 0
    while last > 0 and h + lines[last].h <= H do h = h + lines[last].h; last = last - 1 end
    bagOffset = math.max(0, math.min(bagOffset, last))

    local y, ci, hi = -4, 0, 0
    for i = bagOffset + 1, #lines do
        local l = lines[i]
        if -y + l.h > H + 4 then break end
        if l.title then
            hi = hi + 1
            local t = ui.titles[hi]
            if not t then t = V.Text(ui.grid, 11, C.accent); ui.titles[hi] = t end
            t:ClearAllPoints()
            t:SetPoint("LEFT", ui.grid, "TOPLEFT", 8, y - HEADH / 2)
            t:SetText(l.title:upper() .. "  |cff808490" .. l.n .. "|r")
            t:Show()
        else
            for k, r in ipairs(l) do
                ci = ci + 1
                local b = ui.cells[ci]
                if not b then b = NewCell(); ui.cells[ci] = b end
                local st, price = StateOf(r.itemID, listed), Draft(r).price
                b.itemID, b.stateName = r.itemID, st
                b.icon:SetItem(r.itemID)
                b.count:SetText(r.total > 1 and tostring(r.total) or "")
                b.shade:SetShown(r.total > 1)
                V.Tint(b.dot, STATES[st][2])
                b:SetAlpha(st == "ignored" and 0.4 or 1)
                for _, e in ipairs(b.frame.edges) do e:SetShown(r.itemID == selected) end
                V.BorderColor(b.frame, C.accent[1], C.accent[2], C.accent[3], 1)
                b.tip = { " ", STATES[st][1] .. (price and ("  -  planned price " .. V.Coins(price)) or "  -  no planned price"),
                          r.total > 1 and not r.commodity and ("%d in your bags, posted one at a time"):format(r.total) or nil }
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", ui.grid, "TOPLEFT", 8 + (k - 1) * STEP, y - 1)
                b:Show()
            end
        end
        y = y - l.h
    end
    for i = ci + 1, #ui.cells do ui.cells[i]:Hide() end
    for i = hi + 1, #ui.titles do ui.titles[i]:Hide() end
    ui.gridBar:Paint(bagOffset, math.max(1, #lines - last), #lines)
    ui.gridEmpty:Set(#items == 0 and { "Nothing to sell", "No item of your bags can go to the auction house." } or nil)
    ui.bags.info:SetText(#items > 0 and (#items .. (#items == 1 and " item" or " items")) or "")
end

-- ------------------------------------------------------------ drawing: the list and the item

local function RenderList(items, listed)
    local rows, todo = {}, 0
    local order = { todo = 1, listed = 2, ignored = 3 }
    for _, r in ipairs(items) do
        local st, d = StateOf(r.itemID, listed), Draft(r)
        if st == "todo" then todo = todo + 1 end
        local low = ns.LookupPrice(ns.RealmRecord(), r.itemID, time())
        rows[#rows + 1] = { cells = { { name = r.name, itemID = r.itemID }, r.total, d.price or "-", low or "-", STATES[st] },
            sort = { [3] = d.price or 1e12, [4] = low or 1e12, [5] = order[st] }, rank = order[st],
            dim = st == "ignored", itemID = r.itemID, onClick = function() Select(r.itemID) end }
    end
    table.sort(rows, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.cells[1].name < b.cells[1].name
    end)
    ui.list:Set(rows, { "Nothing to sell", "Put items in your bags: they appear here." })
    ui.start.label:SetText("Post the list (" .. todo .. ")")
    ui.start:SetEnabled(todo > 0)
    local p = ns.P()
    ui.mode:SetText(("%s, %d h"):format(p.sellQty > 0 and p.sellQty .. " per auction" or "All units", p.sellHours))
    ui.start.why = "Nothing left to post."
end

local function RenderItem(row)
    local d = Draft(row)
    local itemID, com = row.itemID, row.commodity == true
    ui.form.icon:SetItem(itemID)
    local _, quality, name = V.ItemInfo(itemID)
    ui.form.name:SetText(name or row.name)
    V.Ink(ui.form.name, V.QualityColor(quality))
    -- filled when an item is chosen or its price is read; after that, what the player typed stays
    if filled ~= itemID then
        ui.price:Put(d.price)
        ui.qty:Set(com and (d.qty or 1) or 1, row.max)
        filled = itemID
    else        -- the options or the bags changed meanwhile
        if not d.typed and ui.price:Value() ~= d.price then ui.price:Put(d.price) end
        if com and not d.chosen and (ui.qty.value ~= d.qty or ui.qty.max ~= row.max) then ui.qty:Set(d.qty, row.max) end
    end
    ui.qty:SetEnabled(com)
    ui.max:SetEnabled(com)
    ui.max.why = "This item is sold one at a time."
    ui.hours:Set(d.hours)

    local qty = com and (tonumber(ui.qty.box:GetText()) or 0) or 1
    local price, priceWhy = ui.price:Value(), nil
    if price then price, priceWhy = ns.ParsePrice(price) end
    local total = price and qty > 0 and ns.DraftTotal(com, price, qty) or nil
    local low = LowPrice(itemID)
    ui.under:SetEnabled(low ~= nil)
    ui.match:SetEnabled(low ~= nil)

    local deposit = total and qty <= row.max and ns.API.Deposit(row.bag, row.slot, com, d.hours, qty)
    ui.total:SetText(total and V.Coins(total) or "-")
    ui.deposit:SetText(deposit and V.Coins(deposit) or "-")
    local cut = ns.CutOf(ns.API.House(), ns.Store().cuts)
    ui.net:SetText(total and V.Coins(ns.NetProceeds(total, cut)) or "-")
    ui.netLabel:SetText(("You receive (%g %% cut)"):format(cut * 100))

    local text, color = "", C.muted
    local pos, pct = ns.PositionOf(price, low)
    if reading == itemID then text = "Reading the current price..."
    elseif deposit and ns.P().depWarn and ns.DepositTooHigh(deposit, total, cut) then text, color = "The deposit is more than this sale brings in.", C.bad
    elseif price and pos == "best" then text, color = "You have the lowest price.", C.good
    elseif price and pos == "under" then text, color = ("%.0f %% above the lowest price (%s)."):format(math.max(1, pct), V.Coins(low, 10)), C.accentHi
    elseif price then text = "No price known to compare with." end
    ui.note:SetText(text)
    V.Ink(ui.note, color)

    local why
    if ns.sell.waiting then why = "Waiting for the game's answer..."
    elseif reading == itemID then why = "Reading the current price..."
    elseif row.commodity == nil then why = "The game has not read this item yet."
    elseif not price then why = priceWhy or "Type a price."
    elseif qty < 1 or qty > row.max then why = ("Between 1 and %d units."):format(row.max)
    elseif not ns.Ready() then why = "The auction house is busy for a moment." end
    ui.post.why = why
    ui.post:SetEnabled(why == nil)
    ui.ignore.label:SetText(ns.shopIgnore and ns.shopIgnore[itemID] and "Include" or "Ignore")

    local cur, at, n = ns.QueueCurrent()
    ui.queue:SetShown(cur ~= nil)
    if cur then ui.queueText:SetText(("Item %d of %d"):format(at, n)) end

    local rows = {}
    local o = offers and offers.itemID == itemID and offers.rows or nil
    for _, l in ipairs(o or {}) do
        local p = l.price
        rows[#rows + 1] = { cells = { p, l.qty, l.mine and { "Yours", C.accent } or nil }, selected = price == p,
            tip = { "Click to use this price" }, onClick = function() SetPrice(p) end }
    end
    ui.offers:Set(rows, (reading == itemID or not o) and { "Reading the offers...", nil, "search" }
        or { "No offer right now", "Nobody else sells this item." })
end

local function Render()
    local items, byID = SellItems()
    local listed = ListedItems()
    local row = selected and byID[selected]
    -- posting all the units empties the bags before the game answers: the item stays on screen until then
    local w = ns.sell.waiting
    if not row and w and w.row.itemID == selected then row = w.row end
    if not row then selected, offers = nil, nil end
    RenderBags(items, listed)
    ui.listPanel:SetShown(not row)
    ui.itemPanel:SetShown(row ~= nil and row ~= false)
    if row then RenderItem(row) else RenderList(items, listed) end
end

-- ------------------------------------------------------------ building

local function Build(p)
    -- left: the bags
    local bags = V.Panel(p, "Your bags")
    bags:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    bags:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
    bags:SetWidth(216)
    ui.bags, ui.cells, ui.titles = bags, {}, {}
    local grid = CreateFrame("Frame", nil, bags.body)
    grid:SetPoint("TOPLEFT", bags.body, "TOPLEFT", 0, 0)
    grid:SetPoint("BOTTOMRIGHT", bags.body, "BOTTOMRIGHT", 0, 24)
    V.Fill(grid, C.inset):SetAllPoints(grid)
    ui.grid = grid
    ui.gridEmpty = V.Empty(grid)
    ui.gridBar = V.ScrollBar(grid, -3, function(o) bagOffset = o; Refresh() end)
    grid:EnableMouseWheel(true)
    grid:SetScript("OnMouseWheel", function(_, d) bagOffset = bagOffset - d; Refresh() end)
    grid:SetScript("OnSizeChanged", function() if p:IsVisible() then Refresh() end end)
    local x = 10
    for _, k in ipairs({ "todo", "listed", "ignored" }) do
        local dot = V.Glyph(bags.body, "circle", 7, STATES[k][2])
        dot:SetPoint("LEFT", bags.body, "BOTTOMLEFT", x, 12)
        local t = V.Text(bags.body, 11, C.muted)
        t:SetPoint("LEFT", dot, "RIGHT", 5, 0)
        t:SetText(STATES[k][1])
        x = x + 66
    end

    -- right: everything that can be posted
    local list = V.Panel(p, "Ready to post")
    list:SetPoint("TOPLEFT", bags, "TOPRIGHT", 8, 0)
    list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    ui.listPanel = list
    ui.start = V.Button(list.head, "Post the list", 126, 20, StartList, true)
    ui.start:SetPoint("RIGHT", list.head, "RIGHT", -4, 0)
    ui.start.tip = "Goes through the items to post one after the other: check each price, then Post or Skip."
    local defaults = V.Button(list.head, "Defaults", 66, 20, ns.OpenOptions)
    defaults:SetPoint("RIGHT", ui.start, "LEFT", -5, 0)
    defaults.tip = "Quantity, duration and price proposed for every item"
    ui.mode = list.info
    ui.mode:ClearAllPoints()
    ui.mode:SetPoint("RIGHT", defaults, "LEFT", -8, 0)
    ui.list = V.List(list.body, {
        { label = "Item", flex = true, kind = "item" },
        { label = "Qty", w = 34, right = true },
        { label = "Planned price", w = 96, right = true, kind = "money" },
        { label = "Lowest price", w = 96, right = true, kind = "money", drop = true },
        { label = "State", w = 60, kind = "state" },
    })
    ui.list:SetAllPoints(list.body)

    -- right: the item chosen, over the same area
    local item = V.Panel(p, "Post an item")
    item:SetPoint("TOPLEFT", bags, "TOPRIGHT", 8, 0)
    item:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    item:Hide()
    ui.itemPanel = item
    V.Back(item, "All items", ShowAll)
    local again = V.IconButton(item.head, "refresh", 13, "Read the current price again", function() if selected then Select(selected) end end)
    again:SetPoint("RIGHT", item.head, "RIGHT", -4, 0)
    V.IconButton(item.head, "pen", 13, "Selling defaults: quantity, duration and price", ns.OpenOptions):SetPoint("RIGHT", again, "LEFT", -2, 0)

    local f = V.Form(item.body, 252)
    ui.form = f
    f:Line(-54)
    f:Label(-74, "Quantity")
    ui.max = V.Button(f, "Max", 40, 24, function()
        local _, byID = SellItems()
        local row = byID[selected]
        if not row then return end
        local d = ns.GetDraft(row)
        d.qty, d.chosen = row.max, true
        ui.qty.box:ClearFocus()
        ui.qty:Set(row.max, row.max)
        Refresh()
    end)
    ui.max:SetPoint("RIGHT", f, "TOPLEFT", f.right, -74)
    ui.qty = V.Quantity(f, function(v)
        local _, byID = SellItems()
        local row = byID[selected]
        if not row then return end
        local d = ns.GetDraft(row)
        d.qty, d.chosen = v, true
        ui.qty:Set(v, row.max)
        Refresh()
    end)
    ui.qty:SetPoint("RIGHT", ui.max, "LEFT", -5, 0)
    f:Label(-104, "Unit price")
    ui.price = V.Money(f, function(m)
        local _, byID = SellItems()
        local row = byID[selected]
        if not row then return end
        local d = ns.GetDraft(row)
        d.typed, d.price = true, m:Value()
        Refresh()
    end)
    ui.price:SetPoint("RIGHT", f, "TOPLEFT", f.right, -104)
    ui.under = V.Button(f, "1c under", 82, 20, function() SetPrice(ns.Undercut(LowPrice(selected))) end)
    ui.under:SetPoint("TOPRIGHT", ui.price, "BOTTOM", -2, -5)
    ui.under.tip = "One copper under the lowest price known"
    ui.match = V.Button(f, "Match lowest", 84, 20, function() SetPrice(LowPrice(selected)) end)
    ui.match:SetPoint("TOPLEFT", ui.price, "BOTTOM", 2, -5)
    ui.match.tip = "The lowest price known"
    ui.under.why, ui.match.why = "No price known for this item.", "No price known for this item."
    f:Label(-159, "Duration")
    ui.hours = V.Segmented(f, { { 2, "2 h" }, { 8, "8 h" }, { 24, "24 h" } }, 170, 24, function(h) ns.DraftSetHours(h); Refresh() end)
    ui.hours:SetPoint("RIGHT", f, "TOPLEFT", f.right, -159)
    f:Line(-180)
    ui.total = f:Row(-187, "Total")
    ui.deposit = f:Row(-206, "Deposit")
    ui.net, ui.netLabel = f:Row(-225, "You receive")
    f:Line(-246)
    ui.note = V.Text(f, 11, C.muted)
    ui.note:SetPoint("LEFT", f, "TOPLEFT", 10, -260)
    ui.note:SetWidth(f.right - 10)
    ui.post = V.Button(f, "Post", 158, 28, Post, true)
    ui.post:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -276)
    ui.ignore = V.Button(f, "Ignore", 68, 28, function()
        if not selected then return end
        ns.shopIgnore = ns.shopIgnore or {}
        ns.shopIgnore[selected] = not ns.shopIgnore[selected] or nil
        Refresh()
    end)
    ui.ignore:SetPoint("TOPRIGHT", f, "TOPLEFT", f.right, -276)
    ui.ignore.tip = "Leaves this item out of the list to post, until you log out"

    local q = CreateFrame("Frame", nil, f)
    q:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    q:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    q:SetHeight(32)
    V.Fill(q, C.head):SetAllPoints(q)
    V.Line(q, 0)
    ui.queue = q
    ui.queueText = V.Text(q, 12, C.accent)
    ui.queueText:SetPoint("LEFT", q, "LEFT", 10, 0)
    local stop = V.Button(q, "Stop", 54, 22, function() ns.QueueStop(); ShowAll() end)
    stop:SetPoint("RIGHT", q, "RIGHT", -10, 0)
    local skip = V.Button(q, "Skip", 54, 22, function() ns.QueueSkip(); FollowQueue() end)
    skip:SetPoint("RIGHT", stop, "LEFT", -5, 0)

    ui.offers = V.List(item.body, {
        { label = "Current price", flex = true, right = true, kind = "money" },
        { label = "Available", w = 60, right = true },
        { label = "Seller", w = 54, kind = "state", sort = false },
    })
    ui.offers:SetPoint("TOPLEFT", f, "TOPRIGHT", 1, 0)
    ui.offers:SetPoint("BOTTOMRIGHT", item.body, "BOTTOMRIGHT", 0, 0)

    local ev = CreateFrame("Frame")
    ev:RegisterEvent("BAG_UPDATE_DELAYED")
    ev:SetScript("OnEvent", function() if p:IsVisible() then Refresh() end end)
end

ns.AddPage("sell", { build = Build, render = Render, idle = function()
    if ns.sell.waiting then return "Posting: waiting for the game's answer..." end
    if reading and reading == selected then return "Reading the current price..." end
    if selected then return "Check the price, then Post." end
    return "Choose an item of your bags, or post the whole list."
end })
