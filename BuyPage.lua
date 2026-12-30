-- Free Auction - the Buy page. Left: the shopping lists and the recent searches. Right: the search bar, then
-- the results; an item opened shows its offers, the quantity, the exact cost and Buy now. For a commodity,
-- the final price of the game then takes the place of the form, with Confirm and Cancel.
-- Every search and purchase starts from a click (Shopping.lua sends them).

local ADDON, ns = ...
local V = ns.V
local C = V.C

local ui = {}
local side = "lists"             -- what the left column shows: "lists" or "recent"
local listSel                    -- the selected list
local editing                    -- { list, index }: the term being changed, { list }: the list being renamed
local deleting                   -- the list or the term whose deletion waits for a second click
local filter = {}                -- the filters of the search on screen (the name is in the search field)
local filtering                  -- the filter panel is open
local opened                     -- the result opened: { row, qty, pick, offers, wanted }
local settled                    -- the quantity on screen was searched, saved or loaded: another name typed clears it

local function Refresh() ns.RefreshPage() end
local function Say(text, kind) ns.Say("buy", text, kind) end
local function Busy() return ns.shop.searching ~= nil or ns.shop.listing ~= nil end

-- ------------------------------------------------------------ actions

local function Answer(ok, msg)
    if ok then Say(nil) else Say(msg, "bad") end
    Refresh()
end

-- Puts a saved search on screen: its name in the field, its filters in the panel.
local function LoadTerm(term)
    filter = ns.ParseTerm(term)
    ui.term:ClearFocus()
    ui.term:Put(filter.name)
    filter.name = nil
    ui.filterPanel:Fill()
    ui.want:ClearFocus()
    ui.want:Put(filter.quantity and tostring(filter.quantity) or "")
    settled = true
end

-- The search on screen as text: the name typed, with the filters. A name typed in quotes is an exact name, and
-- a text with filters pasted from a list is read as such.
local function TermOnScreen()
    local text = ui.term:GetText() or ""
    if text:find(";", 1, true) or text:find('^%s*".*"%s*$') then
        local typed = ns.ParseTerm(text)
        if text:find(";", 1, true) then filter = typed else filter.exact = typed.exact end
        ui.term:ClearFocus()
        ui.term:Put(typed.name)
        ui.want:ClearFocus()
        ui.want:Put(filter.quantity and tostring(filter.quantity) or "")
        ui.filterPanel:Fill()
        text = typed.name
    end
    local f = ns.CopyFilter(filter)
    f.name = text
    return ns.MakeTerm(f)
end

local function Search(term)
    ns.DropPurchase()
    opened, deleting = nil, nil
    Say(nil)
    ns.SearchFor(term, Answer)
    if ns.shop.searching then filtering = nil end      -- refused at once: the panel stays, to correct it
    Refresh()
end
local function SearchScreen()
    local term = TermOnScreen()
    settled = true
    Search(term)
end
local function SearchSaved(term) LoadTerm(term); Search(term) end

local function ResetFilters()
    filter = { quantity = filter.quantity }          -- not a filter: it stays in its field
    ui.filterPanel:Fill()
    Refresh()
end

-- The quantity typed next to the name.
local function WantTyped(eb)
    local n = tonumber(eb:GetText())
    filter.quantity = n and n > 0 and n or nil
    settled = nil
end

-- The name typed by hand: the quantity of the search before it is not for this one.
local function NameTyped()
    if settled and not (editing and editing.index) then
        settled, filter.quantity = nil, nil
        ui.want:Put("")
    end
end

-- The name and the filters of a search, in words, and the quantity to buy.
local function Words(term) return ns.TermLabel(term, ns.RarityName) end

local function SearchList(l)
    ns.DropPurchase()
    opened, deleting, filtering = nil, nil, nil
    Say(nil)
    ns.SearchTerms(l.name, l.terms, Answer)
    Refresh()
end

local function StopEditing()
    if editing and editing.index then LoadTerm("") else ui.name:SetText("") end
    editing = nil
end

-- "New list" or, while a list is being renamed, "Rename"
local function SaveName()
    local name = ui.name:GetText()
    if editing and not editing.index then
        local ok, why = ns.ShopRenameList(ns.Shop(), editing.list, name)
        if ok then StopEditing(); Say("List renamed.", "good") else Say(why, "bad") end
    else
        local l, why = ns.ShopAddList(ns.Shop(), name)
        if l then
            listSel = l
            ui.name:SetText("")
            Say("List \"" .. l.name .. "\" created. Type an item name, then Add to list.", "good")
        else
            Say(why, "bad")
        end
    end
    Refresh()
end

-- Fills in the quantity wanted of the item opened, as far as the offers go.
local function Prefill(o)
    o.wanted = ns.WantedOf(ns.shop.results or {}, o.row)
    o.qty = o.row.commodity and o.wanted or 1
    o.fill = true                -- until the offers are read or the player types a quantity
end

-- The quantity of a search was saved: the results and the item on screen follow.
local function Wanted(term)
    ns.SetWanted(term)
    if opened and ns.WantedOf(ns.shop.results or {}, opened.row) ~= opened.wanted then
        Prefill(opened)
    end
end

-- "Add to list" or, while a term is being changed, "Save term"
local function SaveTerm()
    local term = TermOnScreen()
    local why = ns.FilterProblem(filter)
    if why then
        Say(why, "bad")
    elseif editing and editing.index then
        local ok, why = ns.ShopEditTerm(editing.list, editing.index, term)
        if ok then StopEditing(); Wanted(term); Say("Search saved.", "good") else Say(why, "bad") end
    elseif listSel then
        local ok, why = ns.ShopAddTerm(listSel, term)
        if ok then
            listSel.open = true
            side = "lists"
            settled = true
            Wanted(term)
            Say(why == "quantity" and "Quantity changed in \"" .. listSel.name .. "\"." or "Added to \"" .. listSel.name .. "\".", "good")
        else
            Say(why, "bad")
        end
    end
    Refresh()
end

-- Reads the offers of the item opened. again: after a purchase, whose message stays on screen.
local function ReadOffers(o, again)
    local function Wanted() return opened == o end      -- false once another item is opened
    ns.WhenFree(function() ns.ListingsFor(o.row.key, function(ok, rows)
        if not Wanted() then return end
        if ok then o.offers = rows else o.offers = {}; if not again then Say(rows, "bad") end end
        Refresh()
    end, o.row.commodity) end, Wanted)
end

local function OpenRow(r)
    ns.CompleteRow(r)
    if r.commodity == nil then
        Say("The game is still reading this item. Try again in a moment.", "bad")
        return Refresh()
    end
    ns.DropPurchase()
    -- a quantity typed after the search counts too
    if filter.quantity and not ns.shop.list and ns.shop.term then
        local term = TermOnScreen()
        if ns.TermKey(term) == ns.TermKey(ns.shop.term) then ns.SetWanted(term) end
    end
    opened = { row = r }
    Prefill(opened)
    Say(nil)
    ReadOffers(opened)
    Refresh()
end

local function Close()
    ns.DropPurchase()
    opened = nil
    Say(nil)
    Refresh()
end

-- The offers of the opened commodity as Logic reads them, to price a quantity exactly.
local function CommodityTotal(o)
    if not o.offers or #o.offers == 0 then return nil, 0 end
    local steps, stock = {}, 0
    for _, l in ipairs(o.offers) do
        steps[#steps + 1] = { unitPrice = l.price, quantity = l.qty, numOwnerItems = l.own }
        stock = stock + math.max(0, l.qty - (l.own or 0))
    end
    local total, found = ns.CommodityCost(steps, o.qty)
    return found > 0 and total or nil, stock
end

-- Fewer units for sale than wanted: takes them all (the note under Buy now says so).
local function Fit(o)
    local _, stock = CommodityTotal(o)
    if o.row.commodity and o.fill and o.offers then
        o.fill = nil
        if stock > 0 and o.qty > stock then o.qty = stock end
    end
end

local function Buy()
    local o = opened
    if not o then return end
    if ns.API.Throttled() then Say(ns.API.BUSY, "bad"); return Refresh() end
    if o.row.commodity then
        Say(nil)
        ns.BuyCommodityUnits(o.row.itemID, o.qty, function(ok, msg)
            Say(msg, ok and "good" or "bad")
            if ok then o.wanted = nil end
            if opened == o then          -- bought or not, the offers on screen are out of date
                o.offers = nil
                ReadOffers(o, true)
            end
        end, (CommodityTotal(o)))
        Refresh()
    elseif o.pick then
        local pick = o.pick
        o.pick = nil
        ns.BuyListing(pick, function(ok, msg)
            Say(msg, ok and "good" or "bad")
            if ok then opened = nil end
            Refresh()
        end)
    end
end

local function CancelPurchase()
    if ns.DropPurchase() then Say("Purchase cancelled, nothing was bought.") end
    Refresh()
end

-- The purchase that waits on the item on screen, or nil.
local function Pending()
    local p = ns.shop.purchase
    return p and p.state ~= "left" and opened and opened.row.itemID == p.itemID and p or nil
end

-- ------------------------------------------------------------ drawing: the left column

local function ListRows(shop)
    local rows = {}
    for _, l in ipairs(shop.lists) do
        rows[#rows + 1] = { text = deleting == l and "Delete this list?" or l.name, count = deleting ~= l and #l.terms or nil,
            head = true, open = l.open, selected = l == listSel, warn = deleting == l,
            onClick = function()
                deleting = nil
                if listSel == l or not l.open then l.open = not l.open end
                listSel = l
                Refresh()
            end,
            actions = {
                { image = "search", tip = "Search the whole list", fn = function() listSel = l; SearchList(l) end },
                { image = "pen", tip = "Rename the list", fn = function()
                    listSel, editing, deleting = l, { list = l }, nil
                    ui.name:SetText(l.name)
                    ui.name:SetFocus()
                    Refresh()
                end },
                { image = "trash", danger = true, on = deleting == l,
                  tip = deleting == l and "Click again to delete the list and its searches" or "Delete the list", fn = function()
                    if deleting ~= l then deleting = l; return Refresh() end
                    deleting = nil
                    if editing and editing.list == l then StopEditing() end
                    ns.ShopDeleteList(shop, l)
                    if listSel == l then listSel = nil end
                    Say("List \"" .. l.name .. "\" deleted.")
                    Refresh()
                end } } }
        if l.open then
            for i, t in ipairs(l.terms) do
                local current = editing and editing.list == l and editing.index == i
                local name, words, want = Words(t)
                rows[#rows + 1] = { text = name, qty = want, count = words ~= "" and words ~= "exact name" and words or nil, tip = words ~= "" and name .. ": " .. words or nil,
                    selected = current, onClick = function() listSel = l; SearchSaved(t) end,
                    actions = {
                        { image = "pen", tip = "Change this search or its quantity", fn = function()
                            listSel, editing = l, { list = l, index = i }
                            LoadTerm(t)
                            ui.term:SetFocus()
                            Refresh()
                        end },
                        { image = "close", danger = true, tip = "Remove from the list", fn = function()
                            if editing and editing.list == l then StopEditing() end
                            ns.ShopRemoveTerm(l, i)
                            Refresh()
                        end } } }
            end
        end
    end
    return rows
end

local function RecentRows(shop)
    local rows = {}
    for _, t in ipairs(shop.recent) do
        local name, words, want = Words(t)
        rows[#rows + 1] = { text = name, qty = want, count = words ~= "" and words or nil, tip = words ~= "" and name .. ": " .. words or nil,
            flat = true, onClick = function() SearchSaved(t) end,
            actions = listSel and { { image = "plus", tip = "Add to \"" .. listSel.name .. "\"", fn = function()
                local ok, why = ns.ShopAddTerm(listSel, t)
                Say(ok and why == "quantity" and ("Quantity changed in \"" .. listSel.name .. "\".") or ok and ("Added to \"" .. listSel.name .. "\".") or why, ok and "good" or "bad")
                Refresh()
            end } } or nil }
    end
    return rows
end

-- ------------------------------------------------------------ drawing: results and offers

-- A price against the lowest price of the last scan: { text, colour }, and a number to sort by.
local function ScanGap(itemID, price)
    local low = itemID and ns.ScanPrice(ns.RealmRecord(), itemID, time())
    if not low then return nil, 1e9 end
    if not price or price <= 0 then return nil, 1e9 end
    local pct = (price - low) / low * 100
    if math.abs(pct) < 0.5 then return { "Same price", C.dim }, 0 end
    if pct < 0 then return { ("%.0f %%"):format(pct), C.good }, pct end
    return { ("+%s %%"):format(V.Group(math.floor(pct + 0.5))), C.bad }, pct
end

local function RenderResults()
    local shop, rows = ns.shop, {}
    local found, waiting = ns.ShopRows()
    for _, r in ipairs(shop.searching and {} or found) do
        local gap, order = ScanGap(r.itemID, r.price)
        local hasPrice = r.price and r.price > 0
        rows[#rows + 1] = { cells = { { name = r.fullName or r.name, keep = r.fullName ~= nil, itemID = r.itemID }, r.qty, hasPrice and r.price or "Open to see", gap },
            sort = { [3] = hasPrice and r.price or 1e12, [4] = order },
            itemID = r.itemID, onClick = function() OpenRow(r) end }
    end
    local empty
    local name, words = shop.term or "", ""
    if shop.term and not shop.list then name, words = Words(shop.term) end
    if shop.searching then
        local n = #(shop.searching.list or {})
        empty = { "Searching...", n > 0 and V.Group(n) .. " items read so far." or "The auction house is answering.", "search" }
    elseif waiting > 0 then empty = { "Reading the items...", V.Group(waiting) .. " items still to check against the filters.", "search" }
    elseif shop.term and #(shop.results or {}) > 0 then
        empty = { "No item matches the filters", V.Group(#shop.results) .. " items were found before the price, item level and exact name filters.", "search" }
    elseif shop.term then
        empty = { "Nothing found for \"" .. name .. "\"", words ~= "" and "Check the spelling, or remove a filter: " .. words .. "."
            or "Check the spelling, or try a shorter word.", "search" }
    else empty = { "Search the auction house", "Type an item name above, or click a search of your lists.", "search" } end
    ui.results:Set(rows, empty)
    ui.resultsPanel.title:SetText("Results")
    ui.resultsPanel.info:SetText(shop.searching and "Searching..."
        or shop.term and ("%s item%s%s%s%s"):format(V.Group(#rows), #rows == 1 and "" or "s",
            name ~= "Any item" and " for \"" .. name .. "\"" or "",
            shop.capped and " (first pages only)" or "", words ~= "" and ", " .. words or "") or "")
end

-- The final price of the game, in the place of the form.
local function RenderConfirm(p)
    local c = ui.confirm
    local _, quality, name = V.ItemInfo(p.itemID)
    c.icon:SetItem(p.itemID)
    c.name:SetText(name or opened.row.name)
    V.Ink(c.name, V.QualityColor(quality))
    c.qty:SetText(V.Group(p.qty))
    c.unit:SetText(p.total and V.Coins(p.unit or math.floor(p.total / p.qty + 0.5)) or "...")
    c.listed:SetText(p.listed and V.Coins(p.listed) or "-")
    c.total:SetText(p.total and V.Coins(p.total, 13) or "...")

    local more = p.total and p.listed and p.total - p.listed or 0
    local short = p.total and GetMoney() < p.total
    local note, color = "Asking the game for its final price...", C.muted
    if p.state == "buying" then note = "Buying..."
    elseif short then note, color = "You do not have enough gold.", C.bad
    elseif p.state == "ready" then
        note = p.left and ("Price held for %d s."):format(math.ceil(p.left)) or "Nothing is bought before you confirm."
        if more > 0 then note, color = "The price went up by " .. V.Coins(more) .. ". " .. note, C.bad end
    end
    c.note:SetText(note)
    V.Ink(c.note, color)
    c.buy.why = note
    c.buy:SetEnabled(p.state == "ready" and not short)
    c.cancel.why = note
    c.cancel:SetEnabled(p.state == "ready")
end

local function RenderOffers()
    local o = opened
    local r, com = o.row, o.row.commodity
    ui.icon:SetItem(r.itemID)
    local _, quality, name = V.ItemInfo(r.itemID)
    ui.name1:SetText(name or r.name)
    V.Ink(ui.name1, V.QualityColor(quality))

    local rows, cheapest = {}, nil
    for _, l in ipairs(o.offers or {}) do
        if not l.mine and not cheapest then cheapest = l end
        local gap, order = ScanGap(r.itemID, l.price)
        local picked = o.pick and o.pick.auctionID == l.auctionID
        rows[#rows + 1] = { cells = { l.price, l.qty, l.mine and { "Yours", C.accent } or gap }, sort = { [3] = order },
            selected = not com and picked, dim = l.mine and not com,
            onClick = not com and function()
                if l.mine then Say("This auction is yours.", "bad") return Refresh() end
                o.pick = { key = r.key, auctionID = l.auctionID, price = l.price }
                Say(nil)
                Refresh()
            end or nil }
    end
    ui.offers:Set(rows, not o.offers and { "Reading the offers...", nil, "search" }
        or { "No offer right now", "They may just have been sold. Go back and search again.", "tag" })

    local low, age = ns.ScanPrice(ns.RealmRecord(), r.itemID, time())
    local p = Pending()
    ui.form:SetShown(p == nil)
    ui.confirm:SetShown(p ~= nil)
    if p then return RenderConfirm(p) end

    ui.lastScan:SetText(low and V.Coins(low) or "No scan")
    V.Ink(ui.lastScan, low and C.text or C.muted)
    ui.lastAge:SetText(low and ns.FormatAge(age) or "")

    ui.qty:SetShown(com and true or false)
    ui.qtyOne:SetShown(not com)
    ui.qtyOne:SetText(o.wanted and o.wanted > 1 and "1 of " .. V.Group(o.wanted) or "1")
    local total, stock
    if com then
        Fit(o)
        total, stock = CommodityTotal(o)
        ui.qty:Set(o.qty, math.max(1, stock))
        ui.unit:SetText(total and V.Coins(math.floor(total / math.max(1, math.min(o.qty, stock)) + 0.5)) or "-")
    else
        total = o.pick and o.pick.price or nil
        ui.unit:SetText(cheapest and V.Coins(total or cheapest.price) or "-")
    end
    ui.total:SetText(total and V.Coins(total, 13) or "-")

    local why
    if not o.offers then why = "Reading the offers..."
    elseif com and ns.shop.purchase then why = "The game is still answering the last purchase."
    elseif not ns.Ready() then why = "The auction house is busy for a moment."
    elseif com and stock == 0 then why = "No offer to buy."
    elseif com and (o.qty < 1 or o.qty > stock) then why = ("Between 1 and %s units."):format(V.Group(stock))
    elseif not com and not cheapest then why = "No offer to buy."
    elseif not com and not o.pick then why = "Choose an offer in the list." end
    ui.buy.why = why
    ui.buy:SetEnabled(why == nil)
    local short = com and not why and o.wanted and o.wanted > stock and o.qty == stock
    V.Ink(ui.note, short and C.accent or C.muted)
    ui.note:SetText(why or short and ("Only %s for sale, you want %s."):format(V.Group(stock), V.Group(o.wanted)) or (com and "You confirm the final price in the next step." or "The price is checked again before buying."))
end

local function Render()
    local shop = ns.Shop()
    if not (listSel and ns.InList(shop.lists, listSel)) then listSel = shop.lists[1] end
    ui.sides:Set(side)
    if side == "lists" then
        ui.tree:Set(ListRows(shop), { "No shopping list yet", "Name one below, then add the items you often buy.", "plus" })
    else
        ui.tree:Set(RecentRows(shop), { "No recent search", nil, "search" })
    end
    local renaming, changing = editing and not editing.index, editing and editing.index
    ui.newList.label:SetText(renaming and "Rename" or "New list")
    ui.add.label:SetText(changing and "Save term" or "Add to list")
    ui.add.why = "Create a shopping list first."
    ui.add.tip = listSel and not changing and ("Add this search to \"" .. listSel.name .. "\"") or nil
    ui.add:SetEnabled(listSel ~= nil)
    ui.cancel:SetShown(editing ~= nil)
    if editing then              -- in the field being changed: the search, or the name of the list
        local field = editing.index and ui.term or ui.name
        ui.cancel:SetParent(field)
        ui.cancel:SetFrameLevel(field:GetFrameLevel() + 2)
        ui.cancel:ClearAllPoints()
        ui.cancel:SetPoint("RIGHT", field, "RIGHT", -4, 0)
    end
    local n = ns.FilterCount(filter)
    ui.filters.label:SetText(n > 0 and "Filters (" .. n .. ")" or "Filters")
    if n > 0 or filtering then V.BorderColor(ui.filters, C.accent[1], C.accent[2], C.accent[3], 0.9) else V.BorderColor(ui.filters, 1, 1, 1, 0.10) end
    ui.clear:SetShown(n > 0)
    ui.search:SetEnabled(not Busy())
    ui.search.why = "A search is running."
    ui.filterBox:SetShown(filtering and true or false)
    ui.resultsPanel:SetShown(not filtering and opened == nil)
    ui.offerPanel:SetShown(not filtering and opened ~= nil)
    if filtering then ui.filterPanel:Paint(Busy())
    elseif opened then RenderOffers() else RenderResults() end
end

-- ------------------------------------------------------------ building

local function Build(p)
    -- left: the lists
    local left = V.Panel(p, "Shopping")
    left:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
    left:SetWidth(216)
    ui.sides = V.Segmented(left.head, { { "lists", "Lists" }, { "recent", "Recent" } }, 110, 20, function(k)
        side, deleting = k, nil
        Refresh()
    end)
    ui.sides:SetPoint("RIGHT", left.head, "RIGHT", -4, 0)
    ui.tree = V.Tree(left.body)
    ui.tree:SetPoint("TOPLEFT", left.body, "TOPLEFT", 0, 0)
    ui.tree:SetPoint("BOTTOMRIGHT", left.body, "BOTTOMRIGHT", 0, 67)
    ui.name = V.Input(left.body, 132, 24, { hint = "Name of a new list", onEnter = SaveName })
    ui.name:SetPoint("BOTTOMLEFT", left.body, "BOTTOMLEFT", 6, 36)
    ui.newList = V.Button(left.body, "New list", 64, 24, SaveName)
    ui.newList:SetPoint("BOTTOMRIGHT", left.body, "BOTTOMRIGHT", -6, 36)
    local import = ns.BuildImport(p, { done = function(list, n)
        if editing then StopEditing() end
        listSel, side, deleting = list, "lists", nil
        Say(("List \"%s\" created with %d item%s. Its magnifying glass searches them all."):format(list.name, n, n == 1 and "" or "s"), "good")
        Refresh()
    end })
    ui.import = V.Button(left.body, "New list from Wowhead", 202, 24, function() import:Open() end)
    ui.import:SetPoint("BOTTOMLEFT", left.body, "BOTTOMLEFT", 6, 6)
    ui.import.tip = "Paste the reagents of a craft, get a shopping list"

    -- right: the search bar
    local bar = V.Panel(p)
    bar:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
    bar:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
    bar:SetHeight(36)
    ui.term = V.Input(bar, 100, 24, { hint = "Search an item", image = "search", onEnter = SearchScreen, onEdit = NameTyped })
    ui.term:SetPoint("LEFT", bar, "LEFT", 6, 0)
    ui.term:SetPoint("RIGHT", bar, "RIGHT", -328, 0)
    ui.cancel = V.IconButton(ui.term, "close", 10, "Stop changing", function() StopEditing(); Refresh() end)
    ui.want = V.Input(bar, 48, 24, { hint = "Qty", number = true, center = true, onEdit = WantTyped,
        tip = "How many to buy. Kept with the search in your list, and filled in when you open the item.",
        onEnter = function() if editing and editing.index then SaveTerm() else SearchScreen() end end })
    ui.want:SetMaxLetters(5)
    ui.want:SetPoint("LEFT", ui.term, "RIGHT", 6, 0)
    ui.term:SetScript("OnTabPressed", function() ui.want:SetFocus() end)
    ui.want:SetScript("OnTabPressed", function() ui.term:SetFocus() end)
    ui.filters = V.Button(bar, "Filters", 90, 24, function() filtering = not filtering or nil; Refresh() end)
    ui.filters:SetPoint("LEFT", ui.want, "RIGHT", 6, 0)
    ui.filters.tip = "Category, rarity, level, price..."
    ui.clear = V.IconButton(ui.filters, "close", 9, "Clear the filters", ResetFilters)
    ui.clear:SetPoint("RIGHT", ui.filters, "RIGHT", -1, 0)
    ui.search = V.Button(bar, "Search", 80, 24, SearchScreen, true)
    ui.search:SetPoint("LEFT", ui.filters, "RIGHT", 6, 0)
    ui.add = V.Button(bar, "Add to list", 80, 24, SaveTerm)
    ui.add:SetPoint("LEFT", ui.search, "RIGHT", 6, 0)

    -- right: the results
    local res = V.Panel(p, "Results")
    res:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    res:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    ui.resultsPanel = res
    res.info:SetPoint("LEFT", res.title, "RIGHT", 16, 0)        -- a long search is cut, not drawn over the title
    ui.results = V.List(res.body, {
        { label = "Item", flex = true, kind = "item" },
        { label = "Available", w = 62, right = true },
        { label = "Lowest price", w = 112, right = true, kind = "money" },
        { label = "vs last scan", w = 84, kind = "state", drop = true },
    })
    ui.results:SetAllPoints(res.body)

    -- right: the filters of the search, over the same area
    local box = V.Panel(p, "Search filters")
    box:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    box:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    box:Hide()
    ui.filterBox = box
    V.Back(box, "Results", function() filtering = nil; Refresh() end)
    ui.filterPanel = ns.BuildFilters(box.body, { get = function() return filter end, changed = Refresh,
        search = SearchScreen, reset = ResetFilters })

    -- right: the item opened, over the same area
    local off = V.Panel(p, "Buy")
    off:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
    off:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    off:Hide()
    ui.offerPanel = off
    V.Back(off, "Results", Close)

    local form = V.Form(off.body, 236)
    ui.form = form
    ui.icon, ui.name1 = form.icon, form.name
    form:Line(-54)
    ui.lastScan = form:Row(-64, "Last scan")
    ui.lastAge = V.Text(form, 11, C.muted)
    ui.lastAge:SetJustifyH("RIGHT")
    ui.lastAge:SetPoint("RIGHT", form, "TOPLEFT", form.right, -86)
    ui.qtyOne = form:Row(-104, "Quantity")
    ui.qtyOne:SetText("1")
    ui.qty = V.Quantity(form, function(v) if opened then opened.qty, opened.fill = v, nil; Refresh() end end)
    ui.qty:SetPoint("RIGHT", form, "TOPLEFT", form.right, -110)
    ui.unit = form:Row(-132, "Unit price")
    form:Line(-154)
    ui.total = form:Row(-166, "Total", 14)
    ui.buy = V.Button(form, "Buy now", form.right - 10, 28, Buy, true)
    ui.buy:SetPoint("TOPLEFT", form, "TOPLEFT", 10, -192)
    ui.note = V.Text(form, 11, C.muted)
    ui.note:SetPoint("TOPLEFT", form, "TOPLEFT", 10, -228)
    ui.note:SetWidth(form.right - 10)
    ui.note:SetWordWrap(true)

    -- the confirmation of a commodity: its buttons are lower than Buy now, so a double click cannot reach them
    local c = V.Form(off.body, 236)
    c:Hide()
    ui.confirm = c
    c:Line(-54)
    c.qty = c:Row(-64, "Quantity")
    c.unit = c:Row(-90, "Final unit price")
    c.listed = c:Row(-116, "Total in the list")
    c:Line(-140)
    c.total = c:Row(-152, "Final total", 14)
    c.note = V.Text(c, 11, C.muted)
    c.note:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -186)
    c.note:SetWidth(c.right - 10)
    c.note:SetWordWrap(true)
    c.buy = V.Button(c, "Confirm purchase", c.right - 10, 28, ns.ConfirmPurchase, true)
    c.buy:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -230)
    c.cancel = V.Button(c, "Cancel", c.right - 10, 24, CancelPurchase)
    c.cancel:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -264)

    ui.offers = V.List(off.body, {
        { label = "Price", flex = true, right = true, kind = "money" },
        { label = "Available", w = 62, right = true },
        { label = "vs last scan", w = 84, kind = "state" },
    })
    ui.offers:SetPoint("TOPLEFT", form, "TOPRIGHT", 1, 0)
    ui.offers:SetPoint("BOTTOMRIGHT", off.body, "BOTTOMRIGHT", 0, 0)
end

ns.AddPage("buy", { build = Build, render = Render, idle = function()
    if ns.shop.searching then return "Searching the auction house..." end
    if filtering then return "Set the filters, then Search. Add to list keeps the search with its filters." end
    local p = Pending()
    if p then
        return p.state == "quote" and "Asking the game for its final price..." or p.state == "buying" and "Buying..."
            or "Check the final total, then Confirm purchase."
    end
    if opened and not opened.offers then return "Reading the offers..." end
    if opened then return opened.row.commodity and "Set the quantity, then Buy now." or "Choose an offer, then Buy now." end
    if #ns.ShopRows() > 0 then return "Click an item to see its offers." end
    return "Search an item, or a whole shopping list."
end })
