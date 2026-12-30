-- Free Auction - the filters of a search on the Buy page: category, rarity, level, item level, price, exact
-- name. The panel only edits the filter it is given; BuyPage.lua searches.

local ADDON, ns = ...
local V = ns.V
local C = V.C

local LABEL, FIELD, CLEAR = 12, 104, 526      -- x of the labels, of the fields, of the clear crosses
local ROW = 38

function ns.RarityName(q)
    return _G["ITEM_QUALITY" .. q .. "_DESC"] or ({ [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact" })[q] or tostring(q)
end
local function Colored(q)
    local c = V.QualityColor(q)
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5), ns.RarityName(q))
end

-- o = { get = function() -> the filter, changed = function(), search = function(), reset = function() }
-- F:Fill() writes the filter in the fields (after a load or a reset), F:Paint() draws the rest.
function ns.BuildFilters(parent, o)
    local F = CreateFrame("Frame", nil, parent)
    F:SetAllPoints(parent)
    local y, clears, chain, money = 0, {}, {}, {}

    local function Row(label, isSet, clear)
        local top = y
        y = y - ROW
        local mid = top - ROW / 2
        local l = V.Text(F, 12, C.dim)
        l:SetPoint("LEFT", F, "TOPLEFT", LABEL, mid)
        l:SetText(label)
        V.Line(F, y, 10)
        local x = V.IconButton(F, "close", 10, "Clear: " .. label:lower(), function()
            for _, b in ipairs(chain) do b:ClearFocus() end
            clear(o.get())
            F:Fill()
            o.changed()
        end)
        x:SetPoint("LEFT", F, "TOPLEFT", CLEAR, mid)
        clears[#clears + 1] = { button = x, isSet = isSet }
        return mid
    end
    local function At(w, x, mid) w:SetPoint("LEFT", F, "TOPLEFT", x, mid) return w end
    local function Word(text, x, mid)
        local t = At(V.Text(F, 12, C.muted), x, mid)
        t:SetText(text)
        return t
    end
    local function Number(key, x, mid, hint, letters)
        local eb = V.Input(F, 56, 24, { number = true, center = true, onEnter = o.search, onEdit = function(s)
            local n = tonumber(s:GetText())
            o.get()[key] = n and n > 0 and n or nil
            o.changed()
        end })
        eb.hint:SetJustifyH("CENTER")
        eb.hint:SetText(hint)
        eb:SetMaxLetters(letters)
        eb.key = key
        chain[#chain + 1] = At(eb, x, mid)
        return eb
    end

    -- category: the game's tree, one list per level
    local function Path() return ns.API.CategoryPath(o.get().category) or {} end
    local function Category(level)
        return function()
            local path, items = Path(), { { "", "Any" } }
            if level == 1 or path[level - 1] then
                for _, c in ipairs(ns.API.Categories(path[level - 1])) do items[#items + 1] = { c.name, c.name } end
            end
            return items
        end
    end
    local mid = Row("Category", function(f) return f.category end, function(f) f.category = nil end)
    F.category = {}
    for level = 1, 3 do
        local d = V.Dropdown(F, 134, Category(level), function() local c = Path()[level] return c and c.name or "" end, function(name)
            local names, path = {}, Path()
            for i = 1, level - 1 do names[i] = path[i].name end
            if name ~= "" then names[#names + 1] = name end
            o.get().category = #names > 0 and table.concat(names, "/") or nil
            o.changed()
        end)
        d.why = level == 2 and "Choose a category first." or "Nothing more to choose here."
        F.category[level] = At(d, FIELD + (level - 1) * 140, mid)
    end

    mid = Row("Rarity", function(f) return f.quality end, function(f) f.quality = nil end)
    F.rarity = At(V.Dropdown(F, 134, function()
        local items = { { "", "Any" } }
        for q = 0, 5 do items[#items + 1] = { q, Colored(q) } end
        return items
    end, function() return o.get().quality or "" end, function(q)
        o.get().quality = q ~= "" and q or nil
        o.changed()
    end), FIELD, mid)

    mid = Row("Level", function(f) return f.minLevel or f.maxLevel end, function(f) f.minLevel, f.maxLevel = nil, nil end)
    Number("minLevel", FIELD, mid, "Min", 3)
    Word("to", FIELD + 64, mid)
    Number("maxLevel", FIELD + 84, mid, "Max", 3)
    Word("Level needed to use the item", FIELD + 154, mid)

    mid = Row("Item level", function(f) return f.minIlvl or f.maxIlvl end, function(f) f.minIlvl, f.maxIlvl = nil, nil end)
    Number("minIlvl", FIELD, mid, "Min", 4)
    Word("to", FIELD + 64, mid)
    Number("maxIlvl", FIELD + 84, mid, "Max", 4)

    mid = Row("Price", function(f) return f.minPrice or f.maxPrice end, function(f) f.minPrice, f.maxPrice = nil, nil end)
    for i, key in ipairs({ "minPrice", "maxPrice" }) do
        local m = V.Money(F, function(s)
            local v = s:Value()
            o.get()[key] = v and v > 0 and v or nil
            o.changed()
        end)
        money[key] = At(m, i == 1 and FIELD or FIELD + 200, mid)
        for _, k in ipairs({ "g", "s", "c" }) do
            local b = m.box[k]
            b:SetScript("OnEnterPressed", function(s) s:ClearFocus(); o.search() end)
            chain[#chain + 1] = b
        end
    end
    Word("to", FIELD + 180, mid)

    mid = Row("Name match", function(f) return f.exact end, function(f) f.exact = nil end)
    F.exact = At(V.Segmented(F, { { "part", "Contains" }, { "exact", "Exact" } }, 140, 24, function(k)
        o.get().exact = k == "exact" or nil
        o.changed()
    end), FIELD, mid)
    Word("The name typed above, whole or in part", FIELD + 154, mid)

    -- the quantity to buy has its own field in the search bar (BuyPage.lua)
    -- mid = Row("Quantity", function(f) return f.quantity end, function(f) f.quantity = nil end)
    -- Number("quantity", FIELD, mid, "1", 5)
    -- Word("Units to buy, filled in when you open the item", FIELD + 154, mid)

    -- Tab goes from one field to the next
    for i, b in ipairs(chain) do
        b:SetScript("OnTabPressed", function() (chain[i + 1] or chain[1]):SetFocus() end)
    end

    local go = V.Button(F, "Search", 100, 26, o.search, true)
    go:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", -10, 10)
    F.go = go
    local reset = V.Button(F, "Reset all", 90, 26, function()
        for _, b in ipairs(chain) do b:ClearFocus() end
        o.reset()
    end)
    reset:SetPoint("BOTTOMLEFT", F, "BOTTOMLEFT", 10, 10)
    reset.why = "No filter is set."

    function F:Fill()
        local f = o.get()
        for _, b in ipairs(chain) do if b.key then b:Put(f[b.key] and tostring(f[b.key]) or "") end end
        for key, m in pairs(money) do m:Put(f[key]) end
    end
    function F:Paint(busy)
        local f, path = o.get(), Path()
        for level, d in ipairs(self.category) do
            d:SetEnabled(level == 1 or path[level - 1] ~= nil and #ns.API.Categories(path[level - 1]) > 0)
            d:Paint()
        end
        self.rarity:Paint()
        self.exact:Set(f.exact and "exact" or "part")
        for _, c in ipairs(clears) do c.button:SetShown(c.isSet(f) and true or false) end
        reset:SetEnabled(ns.FilterCount(f) > 0)
        go:SetEnabled(not busy)
        go.why = "A search is running."
    end
    return F
end
