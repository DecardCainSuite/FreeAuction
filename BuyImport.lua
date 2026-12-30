-- Free Auction - a shopping list from a craft of Wowhead: a window over the Buy page. It shows what to select on the
-- page of the craft, takes the pasted text (Logic.lua reads it), and shows what it understood before making the list.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local W, H = 640, 396
local BLUE, PAGE = { 0.05, 0.27, 0.70, 1 }, { 0.10, 0.10, 0.10, 1 }     -- text selected in a browser, the page behind it
-- the example: the reagents of Enchant Boots - Speed (item, name, quantity)
local EXAMPLE = { { 11178, "Large Radiant Shard", 2 }, { 11176, "Dream Dust", 8 }, { 11175, "Greater Nether Essence", 2 }, { 12361, "Blue Sapphire", 1 } }

-- The "Reagents" block of a Wowhead page, drawn with its names selected.
local function Example(parent, w)
    local e = CreateFrame("Frame", nil, parent)
    e:SetSize(w, 180)
    V.Fill(e, PAGE):SetAllPoints(e)
    V.Border(e, 0.16)
    local title = V.Text(e, 15, C.text)
    title:SetPoint("TOPLEFT", e, "TOPLEFT", 12, -10)
    title:SetText("Reagents  |cff808490x1|r")
    e.icons = {}
    for i, it in ipairs(EXAMPLE) do
        local y = -36 - (i - 1) * 27
        local icon = V.Icon(e, 22)
        icon:SetPoint("TOPLEFT", e, "TOPLEFT", 12, y)
        icon.itemID = it[1]
        e.icons[i] = icon
        if it[3] > 1 then
            local n = V.Text(icon, 11, C.text)
            n:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 1)
            n:SetText(it[3])
        end
        local name = V.Text(e, 13, C.text)
        name:SetPoint("LEFT", icon, "RIGHT", 14, 0)
        name:SetText(it[2] .. (it[3] > 1 and " (" .. it[3] .. ")" or ""))
        local sel = V.Fill(e, BLUE, "BORDER")
        sel:SetPoint("TOPLEFT", name, "TOPLEFT", -2, 2)
        sel:SetPoint("BOTTOMRIGHT", name, "BOTTOMRIGHT", 2, -2)
    end
    for i, text in ipairs({ "+ Expand All", "- Collapse All" }) do
        local b = V.Text(e, 11, C.muted)
        b:SetPoint("TOPLEFT", e, "TOPLEFT", 48 + (i - 1) * 84, -153)
        b:SetText(text)
    end
    return e
end

-- parent: the Buy page. o.done(list, count) once a list is made. Returns the window: win:Open().
function ns.BuildImport(parent, o)
    local over = CreateFrame("Frame", nil, parent)       -- covers the page: nothing under it takes a click
    over:SetAllPoints(parent)
    over:SetFrameLevel(parent:GetFrameLevel() + 40)
    over:EnableMouse(true)
    over:EnableMouseWheel(true)
    V.Fill(over, { 0.03, 0.03, 0.04, 0.80 }):SetAllPoints(over)
    over:Hide()
    local win = V.Panel(over, "Shopping list from Wowhead")
    win:SetSize(W, H)
    win:SetPoint("CENTER", over, "CENTER", 0, 0)
    V.BorderColor(win, C.accent[1], C.accent[2], C.accent[3], 0.6)
    local b = win.body
    local items, bad = {}, {}
    local paste, tree, name, create, count, problem

    local function Close() paste.box:ClearFocus(); name:ClearFocus(); over:Hide() end
    V.IconButton(win.head, "close", 11, "Close", Close):SetPoint("RIGHT", win.head, "RIGHT", -5, 0)

    local function Label(x, y, text, color, size)
        local t = V.Text(b, size or 12, color or C.text)
        t:SetPoint("TOPLEFT", b, "TOPLEFT", x, y)
        t:SetText(text)
        return t
    end
    local function Paint()
        local rows = {}
        for i, line in ipairs(bad) do
            rows[#rows + 1] = { text = "Not read: " .. line, tip = line, flat = true, warn = true,
                actions = { { image = "close", danger = true, tip = "Leave this line out", fn = function() table.remove(bad, i); Paint() end } } }
        end
        for i, it in ipairs(items) do
            rows[#rows + 1] = { text = it.name, qty = it.qty, flat = true, count = it.twice and "copied twice" or nil,
                tip = it.twice and it.name .. ": this name came more than once, the first quantity is kept." or nil,
                actions = { { image = "close", danger = true, tip = "Leave this item out", fn = function() table.remove(items, i); Paint() end } } }
        end
        tree:Set(rows, { "Nothing to check yet", "The items and their quantities appear here.", "tag" })
        local text = #items == 1 and "1 item" or #items .. " items"
        if #bad > 0 then text = text .. (#bad == 1 and ", 1 line not read" or ", " .. #bad .. " lines not read") end
        count:SetText(#items + #bad > 0 and text or "")
        V.Ink(count, #bad > 0 and C.bad or C.dim)
        create:SetEnabled(#items > 0)
        problem:SetText("")
    end
    local function Create()
        if #items == 0 then return end
        local list, why = ns.ShopImport(ns.Shop(), name:GetText(), items)
        if not list then problem:SetText(why); return end
        Close()
        o.done(list, #items)
    end

    Label(12, -10, "Makes a shopping list with everything a craft needs, from its page on Wowhead.", C.dim)

    Label(12, -36, "|cffff8a3d1|r  On the page of the craft, select this, then Ctrl+C")
    local example = Example(b, 284)
    example:SetPoint("TOPLEFT", b, "TOPLEFT", 12, -56)
    local note = Label(12, -246, "Select from the first name to the last. The numbers on the icons may be copied too, they are ignored. "
        .. "Leave the list collapsed on Wowhead, or the reagents of the reagents come along.", C.muted, 11)
    note:SetWidth(284)
    note:SetWordWrap(true)

    local x, w = 316, W - 2 - 316 - 12
    Label(x, -36, "|cffff8a3d2|r  Paste it here with Ctrl+V")
    paste = V.Paste(b, w, 86, "Click here, then Ctrl+V", function(text)
        items, bad = ns.ReadReagents(text)
        Paint()
    end)
    paste:SetPoint("TOPLEFT", b, "TOPLEFT", x, -56)
    Label(x, -154, "|cffff8a3d3|r  Check the list")
    count = V.Text(b, 11, C.dim)
    count:SetPoint("TOPRIGHT", b, "TOPRIGHT", -12, -155)
    tree = V.Tree(b)
    tree:SetPoint("TOPLEFT", b, "TOPLEFT", x, -174)
    tree:SetSize(w, 138)

    problem = V.Text(b, 11, C.bad)
    problem:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 12, 17)
    problem:SetWidth(284)
    name = V.Input(b, w - 100, 26, { hint = "Name of the list", onEnter = Create })
    name:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", x, 12)
    create = V.Button(b, "Create list", 92, 26, Create, true)
    create:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 12)
    create.why = "Paste the reagents first."

    function win:Open()
        items, bad = {}, {}
        paste.box:SetText("")
        name:SetText(ns.FreeListName(ns.Shop(), "Wowhead craft"))
        for _, icon in ipairs(example.icons) do icon:SetItem(icon.itemID) end
        over:Show()
        Paint()
        paste.box:SetFocus()
    end
    return win
end
