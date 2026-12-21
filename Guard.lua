-- Free Auction - low-price warning when an item is posted.
-- Secure post-hooks only: the posting runs exactly as the game sent it. Nothing is blocked,
-- changed or confirmed here. The warning is a chat line (and a sound when enabled).

local ADDON, ns = ...

local function ItemOfLocation(location)
    local ok, id, name = pcall(function()
        if not (C_Item and C_Item.GetItemLink) then return nil end
        local link = C_Item.GetItemLink(location)
        if not link then return nil end
        local itemID = GetItemInfoInstant(link)
        local itemName = C_Item.GetItemInfo and select(1, C_Item.GetItemInfo(link)) or nil
        return itemID, itemName
    end)
    if ok then return id, name end
    return nil
end

local function Check(post)
    local p = ns.P()
    if not p.guard then return end
    if not post.itemID then return end
    local record = ns.RealmRecord()
    if not record then return end

    local unit = ns.PostUnitPrice(post)
    local ref, age, _, partial = ns.LookupPrice(record, post.itemID, time())
    if not ref or not ns.BelowThreshold(unit, ref, p.threshold) then return end

    local what = post.commodity and "par unité" or "pour cet objet"
    ns.Print(("|cffff8a3dAvertissement|r : %s mis en vente %s à %s, sous %d %% du prix le plus bas scanné (%s, %s%s). Rien n'a été modifié."):format(
        post.name or "objet", what, ns.Money(unit), p.threshold, ns.Money(ref),
        ns.FormatAge(age), partial and ", scan partiel" or ""))
    if p.sound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
        pcall(PlaySound, SOUNDKIT.RAID_WARNING)
    end
end

local function Record(commodity, location, quantity, buyout, bid)
    local itemID, name = ItemOfLocation(location)
    local post = {
        itemID = itemID,
        name = name,
        quantity = tonumber(quantity) or 1,
        buyout = tonumber(buyout),
        bid = tonumber(bid),
        commodity = commodity,
        time = time(),
    }
    ns.AddPending(ns.CharState(), post, post.time)
    pcall(Check, post)
end

-- Hooks run after the game has sent the posting.
if C_AuctionHouse then
    if type(C_AuctionHouse.PostItem) == "function" then
        hooksecurefunc(C_AuctionHouse, "PostItem", function(location, _duration, quantity, bid, buyout)
            Record(false, location, quantity, buyout, bid)
        end)
    end
    if type(C_AuctionHouse.PostCommodity) == "function" then
        hooksecurefunc(C_AuctionHouse, "PostCommodity", function(location, _duration, quantity, unitPrice)
            Record(true, location, quantity, unitPrice, nil)
        end)
    end
end
