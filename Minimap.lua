-- Free Auction - minimap button (LibDataBroker + LibDBIcon).
-- Standard LibDBIcon button, so minimap button collectors pick it up.

local ADDON, ns = ...
local ICON_NAME = "FreeAuction"
local Icon

local function Tooltip(tt)
    tt:AddLine("Free Auction")
    tt:AddLine("|cffffffffLeft-click|r  open the window", 0.8, 0.8, 0.8)
    tt:AddLine("|cffffffffSlash|r  /fah scan, /fah sales", 0.8, 0.8, 0.8)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    Icon = LibStub and LibStub("LibDBIcon-1.0", true)
    local p = ns.P()
    if not (LDB and Icon and p) then return end

    local obj = LDB:NewDataObject(ICON_NAME, {
        type = "launcher",
        text = "Free Auction",
        icon = "Interface\\AddOns\\" .. ADDON .. "\\Media\\icon",
        OnClick = function() ns.Toggle() end,
        OnTooltipShow = Tooltip,
    })
    if obj then Icon:Register(ICON_NAME, obj, p.minimap) end
    -- Free Hub shows one button for all the Free addons
    if FreeHub and FreeHub.ManagesMinimap and FreeHub:ManagesMinimap() then Icon:Hide(ICON_NAME) end
end)

function ns.IsMinimapShown()
    local p = ns.P()
    return not (p and p.minimap and p.minimap.hide)
end

function ns.SetMinimapShown(show)
    local p = ns.P()
    if not (p and Icon) then return end
    p.minimap = p.minimap or {}
    p.minimap.hide = not show
    if show then Icon:Show(ICON_NAME) else Icon:Hide(ICON_NAME) end
end

-- Called by Free Hub: show or hide the button without changing the saved choice
function ns.ApplyMinimapVisibility(show)
    local p = ns.P()
    if not (p and Icon) then return end
    if show and not (p.minimap and p.minimap.hide) then Icon:Show(ICON_NAME) else Icon:Hide(ICON_NAME) end
end
