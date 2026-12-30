-- Free Auction - the last known auction price in item tooltips.
-- Read only: adds lines at the end of the tooltip, never a request to the auction house.

local ADDON, ns = ...

local function ItemIDOf(tooltip, data)
    local ok, id = pcall(function()
        local v = data and data.id
        if type(v) == "number" then return v end
        local _, link = tooltip:GetItem()
        if link then return tonumber((select(1, C_Item.GetItemInfoInstant(link)))) end
        return nil
    end)
    if ok then return id end
    return nil
end

local function AddPriceLines(tooltip, data)
    local record = ns.RealmRecord()
    if not record then return end
    local id = ItemIDOf(tooltip, data)
    if not id then return end
    local price, age, commodity, partial = ns.LookupPrice(record, id, time())
    if not price then return end

    tooltip:AddLine(" ")
    local label = commodity and "Auction house (per unit)" or "Auction house (lowest)"
    tooltip:AddDoubleLine(label, ns.Money(price), 1, 0.54, 0.24, 1, 1, 1)
    local line = "Read " .. ns.FormatAge(age)
    if partial then line = line .. " · not from a complete scan" end
    tooltip:AddLine(line, 0.7, 0.71, 0.75)
end

-- Only the tooltips of items; errors are swallowed so a tooltip never breaks.
if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
        pcall(AddPriceLines, tooltip, data)
    end)
end
