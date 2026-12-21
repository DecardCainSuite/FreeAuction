-- Free Auction - shopping: searches and shopping lists (v0.2).
-- A search is one browse query with the text (the same call the scan uses). It is refused while a scan
-- runs, because both read the same answer. Buying a commodity opens the game's own confirmation; the
-- player clicks it there. Equipment: the single auctions are listed, one is picked and confirmed in
-- the window, and the price is read again before the purchase.

local ADDON, ns = ...

local TIMEOUT = 10
local frame = CreateFrame("Frame")

ns.shop = { searching = nil, results = {}, term = nil }

-- Shopping lists and recent searches: account-wide, kept in FreeAuctionDB.shopping.
function ns.Shop()
    local db = ns.Store()
    db.shopping = db.shopping or { lists = {}, recent = {} }
    return db.shopping
end

local function IsCommodityKey(itemKey)
    if not (C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo) then return false end
    local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, itemKey)
    return ok and type(info) == "table" and info.isCommodity == true
end

-- Searches for a text. done(ok, message) once: with the results, or after TIMEOUT seconds.
function ns.SearchFor(term, done)
    done = done or function() end
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if term == "" then return done(false, "Tapez un terme de recherche.") end
    if ns.scanning then return done(false, "Un scan est en cours : la recherche attendra la fin du scan.") end
    if ns.shop.searching then return done(false, "Une recherche est déjà en cours.") end
    if ns.API.Throttled() then return done(false, "L'hôtel des ventes est occupé. Réessayez dans un instant.") end
    local ok, err = ns.API.Search(term)
    if not ok then
        ns.Print(err)
        return done(false, err)
    end
    ns.ShopRemember(ns.Shop(), term)
    local token = {}
    ns.shop.searching = { token = token, term = term, done = done }
    C_Timer.After(TIMEOUT, function()
        if ns.shop.searching and ns.shop.searching.token == token then
            ns.shop.searching = nil
            local msg = "Pas de réponse du jeu à la recherche."
            ns.Print(msg)
            done(false, msg)
        end
    end)
    return true
end

-- Results of the last search: { itemID, name, price (lowest unit for commodities), qty, commodity }
local function BuildResults()
    local out = {}
    local entries = C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults() or {}
    for _, e in ipairs(entries) do
        local id, price, qty = ns.SummaryPrice(e)
        if id then
            local name = (C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(id))) or ("Objet " .. id)
            out[#out + 1] = { itemID = id, name = name, price = price, qty = qty,
                              commodity = IsCommodityKey(e.itemKey), key = e.itemKey }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Buys units of a commodity: opens the game's confirmation. Returns true, or false and the reason.
function ns.BuyCommodityUnits(itemID, qty, done)
    done = done or function() end
    qty = tonumber(qty)
    if not qty or qty < 1 or qty ~= math.floor(qty) then return done(false, "Quantité invalide.") end
    local ok, err = ns.API.BuyCommodity(itemID, qty)
    if not ok then
        ns.Print(err)
        ns.LogAction(ns.Store(), "achat refusé : " .. err, time())
        return done(false, err)
    end
    ns.LogAction(ns.Store(), ("achat commodité demandé : %d de l'objet %d"):format(qty, itemID), time())
    done(true, "Confirmez l'achat dans la fenêtre du jeu.")
end

-- ------------------------------------------------------------ equipment: single auctions

local function SameKey(a, b)
    return type(a) == "table" and type(b) == "table" and a.itemID == b.itemID
        and (a.itemLevel or 0) == (b.itemLevel or 0) and (a.itemSuffix or 0) == (b.itemSuffix or 0)
end

-- The single auctions of the last ITEM search for this key. Our own auctions are marked and cannot be bought.
local function ReadListings(itemKey)
    local out = {}
    local n = C_AuctionHouse.GetNumItemSearchResults and C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
    for i = 1, n do
        local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
        if type(info) == "table" and info.auctionID and info.buyoutAmount then
            out[#out + 1] = { auctionID = info.auctionID, price = info.buyoutAmount, qty = info.quantity or 1,
                              mine = (info.containsOwnerItem or info.containsAccountItem) and true or false }
        end
    end
    return out
end

-- Lists the single auctions of an item. done(ok, rows | message). Refused during a scan or another search.
function ns.ListingsFor(itemKey, done)
    done = done or function() end
    if ns.scanning then return done(false, "Un scan est en cours : attendez sa fin.") end
    if ns.shop.listing or ns.shop.searching then return done(false, "Une recherche est déjà en cours.") end
    if ns.API.Throttled() then return done(false, "L'hôtel des ventes est occupé. Réessayez dans un instant.") end
    local ok, err = ns.API.SearchItem(itemKey)
    if not ok then
        ns.Print(err)
        return done(false, err)
    end
    local token = {}
    ns.shop.listing = { key = itemKey, done = done, token = token }
    C_Timer.After(TIMEOUT, function()
        if ns.shop.listing and ns.shop.listing.token == token then
            ns.shop.listing = nil
            done(false, "Pas de réponse du jeu à la recherche d'annonces.")
        end
    end)
    return true
end

-- Buys one listing picked in the list. The listing is read again first: the purchase is refused if
-- the auction is gone, is ours, or its price changed since the player saw it.
function ns.BuyListing(pick, done)
    done = done or function() end
    if not pick or not pick.key or not pick.auctionID or not pick.price then return done(false, "Annonce non choisie.") end
    local found
    for _, r in ipairs(ReadListings(pick.key)) do
        if r.auctionID == pick.auctionID then found = r end
    end
    if not found or found.mine then
        return done(false, "Cette annonce n'existe plus. Relancez la recherche d'annonces.")
    end
    if found.price ~= pick.price then
        return done(false, "Le prix a changé (" .. ns.Money(found.price) .. "). Vérifiez l'annonce avant d'acheter.")
    end
    local ok, err = ns.API.PlaceBid(pick.auctionID, pick.price)
    if not ok then
        ns.Print(err)
        ns.LogAction(ns.Store(), "achat refusé : " .. err, time())
        return done(false, err)
    end
    ns.LogAction(ns.Store(), ("achat d'une annonce à %s (enchère %s)"):format(ns.Money(pick.price), tostring(pick.auctionID)), time())
    done(true, "Achat envoyé au jeu pour " .. ns.Money(pick.price) .. ".")
end

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ITEM_SEARCH_RESULTS_UPDATED" then
        local s = ns.shop.listing
        local key = ...
        if not s or not SameKey(key, s.key) then return end
        ns.shop.listing = nil
        local ok, rows = pcall(ReadListings, s.key)
        if not ok then return s.done(false, "Lecture des annonces impossible : " .. tostring(rows)) end
        s.done(true, rows)
        return
    end
    if event ~= "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then return end
    local s = ns.shop.searching
    if not s then return end
    ns.shop.searching = nil
    local ok, res = pcall(BuildResults)
    if not ok then
        s.done(false, "Lecture des résultats impossible : " .. tostring(res))
        return
    end
    ns.shop.results, ns.shop.term = res, s.term
    s.done(true, #res .. " résultat(s) pour « " .. s.term .. " »")
    if ns.OnChanged then ns.OnChanged() end
end)
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
pcall(frame.RegisterEvent, frame, "ITEM_SEARCH_RESULTS_UPDATED")
