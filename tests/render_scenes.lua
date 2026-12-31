-- The scenes drawn by tests/render.py: invented but plausible data, put in the fake game, then each page in
-- the states a player meets. SCENES = { { name, function } }; after each one the visible widgets are read.

FAKE.ahFull = true
PanelTemplates_TabResize = function() end
PanelTemplates_SelectTab = function() end
PanelTemplates_DeselectTab = function() end
AuctionHouseFrame.Tabs = { CreateFrame("Button", nil, AuctionHouseFrame) }
AuctionHouseFrame.Tabs[1]:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMLEFT", 0, -30)
function AuctionHouseFrame:SetDisplayMode() end
function AuctionHouseFrame:SetTitle() end
ITEM_QUALITY_COLORS = { [0] = { r = .62, g = .62, b = .62 }, { r = 1, g = 1, b = 1 }, { r = .12, g = 1, b = 0 }, { r = 0, g = .44, b = .87 }, { r = .64, g = .21, b = .93 } }
BreakUpLargeNumbers = function(n)
    local s, k = tostring(math.floor(n)), nil
    repeat s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end
GetRealmName = function() return "" end
UnitName = function() return "Decard" end

-- id, name, quality, type, commodity, count in the bags, scanned price
local ITEMS = {
    { 2589, "Linen Cloth", 1, "Tradeskill", true, 40, 385 }, { 2592, "Wool Cloth", 1, "Tradeskill", true, 27, 1240 },
    { 2770, "Copper Ore", 1, "Tradeskill", true, 60, 299 }, { 2771, "Tin Ore", 1, "Tradeskill", true, 18, 1012 },
    { 2835, "Rough Stone", 1, "Tradeskill", true, 20, 58 }, { 2836, "Coarse Stone", 1, "Tradeskill", true, 14, 214 },
    { 774, "Malachite", 2, "Gem", true, 3, 1597 }, { 818, "Tigerseye", 2, "Gem", true, 5, 2150 },
    { 1210, "Shadowgem", 2, "Gem", true, 2, 9840 }, { 2447, "Peacebloom", 1, "Tradeskill", true, 33, 122 },
    { 765, "Silverleaf", 1, "Tradeskill", true, 21, 147 }, { 2449, "Earthroot", 1, "Tradeskill", true, 12, 365 },
    { 785, "Mageroyal", 1, "Tradeskill", true, 9, 1122 }, { 2318, "Light Leather", 1, "Tradeskill", true, 45, 319 },
    { 2934, "Ruined Leather Scraps", 1, "Tradeskill", true, 6, 41 }, { 783, "Light Hide", 1, "Tradeskill", true, 4, 1480 },
    { 118, "Minor Healing Potion", 1, "Consumable", true, 12, 196 }, { 2455, "Minor Mana Potion", 1, "Consumable", true, 7, 485 },
    { 858, "Lesser Healing Potion", 1, "Consumable", true, 10, 1700 }, { 2454, "Elixir of Lion's Strength", 1, "Consumable", true, 3, 664 },
    { 7971, "Black Pearl", 2, "Tradeskill", true, 2, 1054 }, { 6256, "Fishing Pole", 1, "Weapon", false, 1, 94 },
    { 5196, "Smite's Reaver", 3, "Weapon", false, 1, 128500 }, { 9405, "Girdle of Golem Strength of the Bear", 2, "Armor", false, 1, 48211 },
    { 2264, "Mantle of Thieves", 3, "Armor", false, 1, 352000 }, { 6332, "Black Pearl Ring", 2, "Armor", false, 1, nil },
    { 3356, "Kingsblood", 1, "Tradeskill", true, 5, 2275 }, { 2450, "Briarthorn", 1, "Tradeskill", true, 8, 590 },
    { 3820, "Stranglekelp", 1, "Tradeskill", true, 4, 980 }, { 2452, "Swiftthistle", 1, "Tradeskill", true, 11, 3447 },
}
FAKE.itemNames, FAKE.itemQuality, FAKE.itemTypes, FAKE.itemIcons = {}, {}, {}, {}
local priceOf = {}
for i, t in ipairs(ITEMS) do
    FAKE.itemNames[t[1]], FAKE.itemQuality[t[1]], FAKE.itemTypes[t[1]], FAKE.itemIcons[t[1]] = t[2], t[3], t[4], "icon:" .. t[1]
    priceOf[t[1]] = t[7]
end
local function Bags(n)
    FAKE.bags = {}
    for i, t in ipairs(ITEMS) do
        if i > n then break end
        FAKE.bags[i] = { link = ("|Hitem:%d:0|h[%s]|h"):format(t[1], t[2]), count = t[6], commodity = t[5] }
    end
    if n >= 14 then         -- a second stack of Wool Cloth, and a box the game refuses to sell
        FAKE.bags[#FAKE.bags + 1] = { link = FAKE.bags[2].link, count = 9, commodity = true }
        FAKE.bags[#FAKE.bags + 1] = { link = "|Hitem:16884:0|h[Sturdy Junkbox]|h", count = 2, refused = true }
    end
    ns.drafts = {}
end
C_AuctionHouse.GetItemKeyInfo = function(key)
    for _, t in ipairs(ITEMS) do if t[1] == key.itemID then return { isCommodity = t[5], itemName = t[2] } end end
end
local function Browse(filter)
    FAKE.ahList = {}
    for i, t in ipairs(ITEMS) do
        if filter(t) then
            local k = ({ 1, 0.84, 1.32, 1, 1.07 })[i % 5 + 1]
            FAKE.ahList[#FAKE.ahList + 1] = { itemKey = { itemID = t[1] }, minPrice = t[7] and math.floor(t[7] * k) or 0, totalQuantity = t[5] and (i * 137) % 2400 + 3 or 2 }
        end
    end
end
local function Answer() FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
local function Steps(id, base)
    local rows = {}
    for i = 1, 16 do rows[i] = { unitPrice = math.floor(base * (1 + (i - 1) * 0.035)), quantity = (i * 53) % 90 + 4, numOwnerItems = i == 3 and 5 or 0 } end
    FAKE.commodityRows[id] = rows
end

local function Scan()
    local items, n = {}, 0
    for _, t in ipairs(ITEMS) do if t[7] then items[t[1]] = { price = t[7], qty = 50, commodity = t[5], t = FAKE.now - 5400 }; n = n + 1 end end
    ns.SetRealmRecord(ns.RealmName(), { scanAt = FAKE.now - 5400, items = items, count = 3412 })
end

FAKE.now = 1797978000
FAKE.fire("ADDON_LOADED", "FreeAuction")
FAKE.fire("PLAYER_LOGIN")
FAKE.fire("AUCTION_HOUSE_SHOW")

-- presses the widget with this label, tooltip or item inside the page on screen
local function Find(f, test)
    if not FAKEUI.Visible(f) then return nil end
    if test(f) then return f end
    for _, c in ipairs({ f:GetChildren() }) do local r = Find(c, test); if r then return r end end
end
local function Press(test, what)
    local b = Find(FreeAuctionAHPanel, test)
    if not b then error("scene: nothing to press for " .. what) end
    b.scripts.OnClick(b)
end
local function Label(t) Press(function(f) return f.kind == "Button" and f.label and f.label.text == t end, t) end
local function Tip(t) Press(function(f) return f.kind == "Button" and f.tip == t end, t) end
local function Row(id) Press(function(f) return f.data and f.data.itemID == id and f.data.onClick end, "row " .. id) end
local function Cell(id) Press(function(f) return f.kind == "Button" and f.itemID == id end, "cell " .. id) end

SCENES = {
    { "buy-1-empty", function() Bags(0); ns.AHSelect("buy") end },
    { "buy-2-results", function()
        Scan(); Bags(30)
        ns.Shop().lists = { { name = "Tailoring", open = true, terms = { "Linen Cloth;;;;;;;;;;;;;200", "Wool Cloth;;;;;;;;;;;;;40", "Silk Cloth" } },
                            { name = "Alchemy, the plants to buy every single week", open = true, terms = { "Peacebloom", "Silverleaf", "Earthroot", "Mageroyal and a very long search term;;;;;;;;;;;;;1500" } },
                            { name = "Twink gear", open = false, terms = { "Smite's Reaver" } } }
        ns.Shop().recent = { "Linen Cloth", "Copper Ore", "Black Pearl" }
        Browse(function(t) return true end)
        ns.AHSelect("buy"); ns.RefreshPage()
        Tip("Search the whole list")
        for i = 1, 3 do Answer() end
    end },
    { "buy-2b-import", function() Label("New list from Wowhead") end },
    { "buy-2c-pasted", function()
        local function Area(f) return f.kind == "EditBox" and f.multiLine end
        local box = Find(FreeAuctionAHPanel, Area)
        box.text = "Large Radiant Shard (2)\n8  Dream Dust (8)\n2  Greater Nether Essence (2)\nBlue Sapphire\nTools: Runed Truesilver Rod"
        box.scripts.OnTextChanged(box, true)
    end },
    { "buy-2d-created", function() Tip("Leave this line out"); Label("Create list") end },
    { "buy-3-loading", function() ns.SearchFor("Copper", function() end); ns.RefreshPage() end },
    { "buy-4-none", function() FAKE.ahList = {}; Answer() end },
    { "buy-5-commodity", function()
        Browse(function(t) return t[2]:find("Cloth") end); ns.SearchFor("Cloth", function() end); Answer()
        Row(2592); Steps(2592, 1041); FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
    end },
    { "buy-5b-asking", function() Label("Buy now") end },
    { "buy-5c-confirm", function() FAKE.quoteLeft = 28; FAKE.fire("COMMODITY_PRICE_UPDATED", 1041, 1041) end },
    { "buy-5d-price-up", function() FAKE.fire("COMMODITY_PRICE_UPDATED", 1238, 1238) end },
    { "buy-5e-bought", function()
        FAKE.clock = 5; Label("Confirm purchase"); FAKE.fire("COMMODITY_PURCHASE_SUCCEEDED")
        FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
    end },
    { "buy-5f-wanted", function()
        Label("Results"); Press(function(f) return f.data and f.data.text == "Wool Cloth" end, "item of the list")
        Browse(function(t) return t[1] == 2592 end); Answer()
        Row(2592); FAKE.commodityRows[2592] = { { unitPrice = 1310, quantity = 9 }, { unitPrice = 1350, quantity = 17 } }
        FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
        Tip("Change this search or its quantity")
    end },
    { "buy-6-equipment", function()
        Browse(function(t) return t[2]:find("Girdle") end); ns.SearchFor("Girdle", function() end); Label("Results"); Answer()
        Row(9405)
        FAKE.listings = { { auctionID = 1, buyoutAmount = 45100, quantity = 1 }, { auctionID = 2, buyoutAmount = 48211, quantity = 1, containsOwnerItem = true }, { auctionID = 3, buyoutAmount = 1250000, quantity = 1 } }
        FAKE.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9405 })
        Press(function(f) return f.data and f.data.cells and f.data.cells[1] == 45100 end, "offer")
    end },
    { "buy-7-edit", function() Label("Results"); Tip("Rename the list"); Tip("Delete the list") end },
    { "buy-8-filters", function()
        ns.Shop().lists[1].terms = { "Linen Cloth", ";Weapons/One-Handed;;;10;20;;;;5;3", '"Wool Cloth";;;;;;;;;;;;;40' }
        ns.RefreshPage(); Label("Filters")
    end },
    { "buy-9-filled", function()
        Press(function(f) return f.data and f.data.text == "Any item" end, "search with filters")
        FAKE.ahList = {}; Answer(); Label("Filters (4)")
    end },
    { "buy-10-list", function() Press(function(f) return f.label and f.label.text:find("Uncommon") or f.label and f.label.text:find("Rare") end, "rarity") end },
    { "buy-11-found", function()
        Press(function(f) return f.label and f.label.text:find("Rare") end, "rarity")
        Label("Search"); Browse(function(t) return t[4] == "Weapon" or t[4] == "Armor" end); Answer()
    end },
    { "buy-12-nomatch", function()
        ns.SearchFor(";Weapons;;;;;;;900;", function() end); Browse(function(t) return t[4] == "Weapon" and t[7] end); Answer()
    end },
    { "sell-1-empty", function() FAKE.bags = {}; ns.AHSelect("sell") end },
    { "sell-2-list", function()
        Bags(30); ns.shopIgnore = { [2934] = true }
        ns.CharState().owned = { { auctionID = 9, itemID = 2770, name = "Copper Ore" } }
        ns.AHSelect("sell")
    end },
    { "sell-3-item", function()
        Browse(function(t) return t[1] == 2592 end); Steps(2592, 1041)
        Cell(2592); Answer(); FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
    end },
    { "sell-4-loading", function() Cell(9405) end },
    { "sell-5-queue", function()
        FAKE.ahList = {}; Answer()
        Label("All items")
        Press(function(f) return f.label and (f.label.text or ""):find("Post the list", 1, true) end, "post the list")
        Browse(function(t) return t[1] == 2589 end); Answer(); Steps(2589, 323); FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
        FAKE.deposit = 900; ns.RefreshPage()
    end },
    { "sell-6-lots", function()
        ns.QueueStop(); FAKE.deposit = nil; ns.P().sellQty, ns.P().sellHours = 5, 24
        ns.sell.waiting = nil; ns.drafts = {}; Label("All items")
        Browse(function(t) return t[1] == 2592 end); Cell(2592); Answer(); FAKE.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
        Label("Post"); FAKE.fire("AUCTION_HOUSE_AUCTION_CREATED", 77)
    end },
    { "sell-7-list-lots", function() Label("All items") end },
    { "mine-1-loading", function() ns.QueueStop(); ns.CharState().owned = {}; ns.AHSelect("mine") end },
    { "mine-2-empty", function() FAKE.owned = {}; FAKE.fire("OWNED_AUCTIONS_UPDATED") end },
    { "mine-3-filled", function()
        FAKE.owned = {}
        for i, t in ipairs(ITEMS) do
            local k = ({ 1, 1.18, 0.98, 2.4 })[i % 4 + 1]
            FAKE.owned[i] = { auctionID = 100 + i, itemKey = { itemID = t[1] }, quantity = t[6], buyoutAmount = math.floor((t[7] or 5000) * k), timeLeftSeconds = i * 2900, status = i == 5 and 1 or 0 }
        end
        ns.sell.waiting = nil
        for _, it in pairs(ns.RealmRecord().items) do it.t = FAKE.now - 3600 end
        FAKE.fire("OWNED_AUCTIONS_UPDATED"); Row(818)
    end },
    { "mine-4-checked", function()
        local rows = {}
        for i, a in ipairs(FAKE.owned) do
            rows[i] = { itemKey = a.itemKey, minPrice = i % 3 == 0 and a.buyoutAmount or math.floor(a.buyoutAmount * 0.83), totalQuantity = 3 }
        end
        FAKE.ahList = rows; FAKE.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); Row(818)
    end },
    { "mine-5-undercut", function() Press(function(f) return f.label and (f.label.text or ""):find("Undercut (", 1, true) end, "undercut") end },
    { "sales-1-empty", function() ns.AHSelect("sales") end },
    { "sales-2-filled", function()
        local c = ns.CharState(); c.sales, c.purchases = {}, {}
        for i = 1, 46 do
            local t = ITEMS[(i * 7) % #ITEMS + 1]
            local p, q = t[7] or 5000, t[5] and (i * 3) % 19 + 1 or 1
            c.sales[i] = { time = FAKE.now - math.floor((46 - i) ^ 1.45 * 4200), itemID = i > 6 and t[1] or nil, name = i > 6 and t[2] or "?", quantity = q, unitPrice = p, total = p * q }
        end
        c.purchases[1] = { kind = "purchase", time = FAKE.now - 80000, itemID = 6256, name = "Fishing Pole", quantity = 1, unitPrice = 94, total = 94 }
        ns.RefreshPage()
    end },
    { "sales-3-30days", function() Label("30 days") end },
    { "sales-4-menu", function()
        FreeAuctionDB.chars["Megas Magisos - "] = { sales = { { time = FAKE.now, name = "?", total = 5 } }, purchases = {} }
        ns.RefreshPage()
        Press(function(f) return f.kind == "Button" and f.label and f.label.text == "All characters" end, "character menu")
    end },
    { "scan-1-none", function() Label("14 days"); FreeAuctionDB.realms = {}; ns.AHSelect("scan") end },
    { "scan-2-running", function()
        Scan(); ns.StartScan(); FAKE.ahList = {}
        for i = 1, 1800 do FAKE.ahList[i] = { itemKey = { itemID = i }, minPrice = 5 } end
        Answer()
    end },
    { "scan-3-done", function() ns.StopScan(); Scan(); ns.scanStatus = nil; ns.RefreshPage() end },
    -- LibFreeUI anchors its rows by TOPLEFT and RIGHT with a height: the game keeps the top
    { "hub-0-selling", function() FAKEUI.topWins = true; FAKE.fire("AUCTION_HOUSE_CLOSED"); ns.OpenOptions() end, "FreeAuctionHubWindow" },
    { "hub-0b-options", function() ns.hubKit:Select("options") end, "FreeAuctionHubWindow" },
    { "hub-1-sales", function() FAKE.fire("AUCTION_HOUSE_CLOSED"); ns.Open("sales") end, "FreeAuctionHubWindow" },
}

-- Everything visible under `root`, in drawing order: "kind|l|t|r|b|alpha|clip...|..." is read by render.py as tables.
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4 }
function DUMP(root)
    local out, order = {}, 0
    local function add(f, r, key, alpha, clip)
        order = order + 1
        local rect = FAKEUI.Rect(r)
        out[#out + 1] = { kind = r.kind, l = rect.l, t = rect.t, r = rect.r, b = rect.b, alpha = alpha * (r.alpha or 1), clip = clip,
            key = key * 1000000 + order, texture = r.texture, texcoord = r.texcoord, rotation = r.rotation, vcolor = r.vcolor, color = r.color,
            text = r.text, size = r.font and r.font[2] or 12, font = r.font and r.font[1], justify = r.justifyH or (r.kind == "EditBox" and "LEFT") or "CENTER",
            wrap = r.wordWrap ~= false, w = r.w or FAKEUI.AnchoredWidth(r), insets = r.insets, justifyV = r.justifyV }
    end
    local function walk(f, alpha, clip)
        if not f.shown then return end
        alpha = alpha * (f.alpha or 1)
        if f.clips then clip = FAKEUI.Rect(f) end
        local base = (STRATA[f:GetFrameStrata()] or 3) * 1000 + f:GetFrameLevel()
        for _, r in ipairs(f.regions or {}) do
            if r.shown and r.layer ~= "HIGHLIGHT" then add(f, r, base * 100 + (LAYER[r.layer] or 3) * 20 + (r.sub or 0), alpha, clip) end
        end
        if f.kind == "EditBox" then add(f, f, base * 100 + 99, alpha / (f.alpha or 1), clip) end
        for _, c in ipairs(f.children or {}) do walk(c, alpha, clip) end
    end
    walk(root, 1, nil)
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end
