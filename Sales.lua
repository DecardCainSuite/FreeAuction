-- Free Auction - sales and purchases history. A posting is linked to its auction id when the game
-- announces it; a sold notification for that id becomes a sale (item, quantity, price, time).
-- Bids and buyouts placed on auctions are remembered; the game's purchase or won notification for
-- the same auction id becomes a purchase or a won bid. The game only announces what happens while the character is
-- online: the invoices of the auction mail give the rest, when the mailbox is opened. A commodity purchase takes the total confirmed on the Buy
-- page; one made elsewhere (the game's page, another addon) is read from the listing when it is confirmed. Nothing is bought or changed: the addon only records what the game shows.

local ADDON, ns = ...

local frame = CreateFrame("Frame")
local EVENTS = {
    "AUCTION_HOUSE_AUCTION_CREATED",               -- auctionID
    "AUCTION_CANCELED",                            -- auctionID
    "AUCTION_HOUSE_AUCTIONS_EXPIRED",              -- auctionID
    "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",   -- notification, _, auctionID
    "AUCTION_HOUSE_PURCHASE_COMPLETED",            -- auctionID (an item bought with its buyout)
    "COMMODITY_PURCHASE_SUCCEEDED",                -- no argument: the confirmed commodity purchase
    "COMMODITY_PURCHASE_FAILED",                   -- no argument: the commodity purchase did not go through
    "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE",       -- no argument
}
for _, ev in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, ev) end

local function IsNotification(value, name)
    return Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification[name] == value
end

-- Item name for a record: the game's name when it is cached, else a neutral text.
local function ItemName(itemID)
    local name = C_Item and C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(itemID))
    return name or ("Item " .. tostring(itemID or "?"))
end

local function LogError(event, err)
    if not FreeAuctionDB then return end
    FreeAuctionDB.errors = FreeAuctionDB.errors or {}
    table.insert(FreeAuctionDB.errors, { time = time(), event = event, err = tostring(err) })
    while #FreeAuctionDB.errors > 50 do table.remove(FreeAuctionDB.errors, 1) end
end

-- ------------------------------------------------------------ purchases: hooks on the game's own calls

-- The player places a bid or buys out an auction. The auction is read now, while it is still listed.
local function OnPlaceBid(auctionID, amount)
    local ok, err = pcall(function()
        local info = C_AuctionHouse.GetAuctionInfoByID(auctionID)
        if not info then return end                          -- already sold or unknown
        local itemID = info.itemKey and info.itemKey.itemID
        local bid = ns.OnBidPlaced(ns.CharState(), auctionID,
            { itemID = itemID, name = ItemName(itemID), quantity = info.quantity }, amount, time())
        if ns.OnChanged and bid then ns.OnChanged() end
    end)
    if not ok then LogError("PlaceBid", err) end
end

-- The player confirms a commodity purchase. Its cost is read from the listing now; the purchase is
-- recorded when the game reports it succeeded.
local pendingCommodity
local function OnConfirmCommodity(itemID, quantity)
    local ok, err = pcall(function()
        local rows = {}
        local n = C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
        for i = 1, n do
            local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
            if info then rows[#rows + 1] = info end
        end
        local total, bought = ns.CommodityCost(rows, quantity)
        local p = ns.shop and ns.shop.purchase
        if p and p.state == "buying" and p.itemID == itemID and p.qty == quantity then total, bought = p.total, quantity end
        pendingCommodity = { itemID = itemID, name = ItemName(itemID), quantity = quantity,
                             total = total, partial = bought < (tonumber(quantity) or 0), time = time() }
    end)
    if not ok then
        pendingCommodity = nil
        LogError("ConfirmCommoditiesPurchase", err)
    end
end

local hooked = false
local function InstallHooks()
    if hooked or not C_AuctionHouse then return end
    hooked = true
    if C_AuctionHouse.PlaceBid then hooksecurefunc(C_AuctionHouse, "PlaceBid", OnPlaceBid) end
    if C_AuctionHouse.ConfirmCommoditiesPurchase then
        hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", OnConfirmCommodity)
    end
end

-- ------------------------------------------------------------ auction mail

-- The names and ids missing from old records, when the game knows them now. The id cannot be found without the name.
function ns.HealNames(state)
    for _, list in ipairs({ state.sales or {}, state.purchases or {} }) do
        for _, r in ipairs(list) do
            if r.itemID and not ns.KnownName(r.name) then
                local name = C_Item and C_Item.GetItemInfo and (C_Item.GetItemInfo(r.itemID))
                if name then r.name = name end
            end
        end
    end
end

-- An item id from its name: the game answers for the items it has already shown.
local function ItemOf(name)
    if not name or not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, id = pcall(C_Item.GetItemInfoInstant, name)
    return ok and tonumber(id) or nil
end

local mailOpenedAt
local function ReadInbox(state, now)
    if not mailOpenedAt or not (GetInboxNumItems and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
    local mails = {}
    for i = 1, GetInboxNumItems() or 0 do
        local kind, name, who, bid, _, _, cut, _, _, _, count = GetInboxInvoiceInfo(i)
        -- "seller_temp_invoice" tells a sale whose money is still to come: its final mail follows
        if (kind == "seller" or kind == "buyer") and tonumber(bid) then
            local _, _, _, _, _, _, daysLeft = GetInboxHeaderInfo(i)
            local mail = { kind = kind == "seller" and "sold" or "bought", name = name, who = who, quantity = math.max(1, tonumber(count) or 1), total = bid,
                           at = math.floor(now + ((tonumber(daysLeft) or 30) - 30) * 86400) }
            if kind == "buyer" then
                local items = 0
                for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
                    local _, itemID, _, n = GetInboxItem(i, a)
                    if itemID then mail.itemID = itemID; items = items + (tonumber(n) or 1) end
                end
                mail.items = items > 0 and items or nil
            else
                mail.itemID = ItemOf(name)
                mail.cut = tonumber(cut)
            end
            mails[#mails + 1] = mail
        end
    end
    if #mails == 0 then return end
    ns.HealNames(state)
    local sold, bought = ns.ReadMails(state, mails, now, now - mailOpenedAt)
    local db = ns.Store()
    db.cuts = db.cuts or {}
    for _, mail in ipairs(mails) do ns.LearnCut(state, db.cuts, mail.auctionID, mail.total, mail.cut) end
    if #sold + #bought > 0 then
        ns.Print(("read from your mail: %d %s, %d %s."):format(#sold, #sold == 1 and "sale" or "sales", #bought, #bought == 1 and "purchase" or "purchases"))
    end
end

-- An auction of the list of my auctions, in the shape of a posting: the price given is the one of a unit.
local function OwnedPost(state, auctionID)
    for _, a in ipairs(state.owned or {}) do
        if a.auctionID == auctionID then
            return { itemID = a.itemID, name = a.name, quantity = a.quantity, buyout = a.buyout, bid = a.bid,
                     commodity = a.status ~= 1 and (a.quantity or 1) > 1, auctionID = auctionID }
        end
    end
    return nil
end

-- ------------------------------------------------------------ events

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    local ok, err = pcall(function()
        local state = ns.CharState()
        local now = time()
        if event == "AUCTION_HOUSE_AUCTION_CREATED" then
            ns.OnAuctionCreated(state, arg1)
            ns.KeepHouse(state, arg1, ns.API.House(), now)
        -- AUCTION_CANCELED, AUCTION_HOUSE_AUCTIONS_EXPIRED and the expired notification are read by
        -- Sell.lua, which also removes the auction (it needs the record before it goes).
        elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
            local notification, auctionID = arg1, arg3
            if IsNotification(notification, "AuctionSold") then
                local sale = ns.OnAuctionSold(state, auctionID, now, OwnedPost(state, auctionID))
                if sale then
                    ns.Print(("Sale: %s x%d for %s."):format(sale.name, sale.quantity, ns.Money(sale.total)))
                end
            elseif IsNotification(notification, "AuctionWon") then
                local won = ns.OnBidWon(state, auctionID, now)
                if won then
                    ns.Print(("Auction won: %s x%d for %s."):format(won.name, won.quantity, ns.Money(won.total)))
                end
            end
        elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
            local bought = ns.OnItemBought(state, arg1, now)
            if bought then
                ns.Print(("Purchase: %s x%d for %s."):format(bought.name, bought.quantity, ns.Money(bought.total)))
            end
        elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
            local p = pendingCommodity
            pendingCommodity = nil
            if p then
                local rec = ns.OnCommodityBought(state, p.itemID, p.name, p.quantity, p.total, p.partial, now)
                ns.Print(("Purchase: %s x%d for %s%s."):format(rec.name, rec.quantity, ns.Money(rec.total),
                    rec.partial and " (partial price)" or ""))
            end
        elseif event == "COMMODITY_PURCHASE_FAILED" then
            pendingCommodity = nil
        elseif event == "MAIL_SHOW" then
            mailOpenedAt = now
        elseif event == "MAIL_CLOSED" then
            mailOpenedAt = nil
        elseif event == "MAIL_INBOX_UPDATE" then
            ReadInbox(state, now)
        end
        if ns.OnChanged then ns.OnChanged() end
    end)
    if not ok then LogError(event, err) end
end)

-- The game loads the auction house API on login; hook it then.
local loginHook = CreateFrame("Frame")
loginHook:RegisterEvent("PLAYER_LOGIN")
loginHook:SetScript("OnEvent", function() pcall(InstallHooks) end)

ns.InstallPurchaseHooks = InstallHooks
