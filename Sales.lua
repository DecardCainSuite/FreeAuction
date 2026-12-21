-- Free Auction - sales history. A posting is linked to its auction id when the game
-- announces it; a sold notification for that id becomes a sale (item, quantity, price, time).
-- Purchases and won bids are not recorded yet.

local ADDON, ns = ...

local frame = CreateFrame("Frame")
local EVENTS = {
    "AUCTION_HOUSE_AUCTION_CREATED",               -- auctionID
    "AUCTION_CANCELED",                            -- auctionID
    "AUCTION_HOUSE_AUCTIONS_EXPIRED",              -- auctionID
    "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",   -- notification, _, auctionID
}
for _, ev in ipairs(EVENTS) do pcall(frame.RegisterEvent, frame, ev) end

local function IsNotification(value, name)
    return Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification[name] == value
end

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    local ok, err = pcall(function()
        local state = ns.CharState()
        local now = time()
        if event == "AUCTION_HOUSE_AUCTION_CREATED" then
            ns.OnAuctionCreated(state, arg1)
        elseif event == "AUCTION_CANCELED" or event == "AUCTION_HOUSE_AUCTIONS_EXPIRED" then
            ns.OnAuctionGone(state, arg1)
        elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
            local notification, auctionID = arg1, arg3
            if IsNotification(notification, "AuctionSold") then
                local sale = ns.OnAuctionSold(state, auctionID, now)
                if sale then
                    ns.Print(("Vente : %s x%d pour %s."):format(sale.name, sale.quantity, ns.Money(sale.total)))
                end
            elseif IsNotification(notification, "AuctionExpired") then
                ns.OnAuctionGone(state, auctionID)
            end
        end
        if ns.OnChanged then ns.OnChanged() end
    end)
    if not ok and FreeAuctionDB then
        FreeAuctionDB.errors = FreeAuctionDB.errors or {}
        table.insert(FreeAuctionDB.errors, { time = time(), event = event, err = tostring(err) })
        while #FreeAuctionDB.errors > 50 do table.remove(FreeAuctionDB.errors, 1) end
    end
end)
