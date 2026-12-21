-- Free Auction - shopping: searches and shopping lists (v0.2).
-- A search is one browse query with the text (the same call the scan uses). It is refused while a scan
-- runs, because both read the same answer. Buying a commodity opens the game's own confirmation; the
-- player clicks it there. Equipment is bought from the auction house window (one listing at a time is
-- not wired yet, see the notes in the window).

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

frame:SetScript("OnEvent", function(_, event)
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
