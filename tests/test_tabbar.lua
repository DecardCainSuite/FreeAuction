-- The bar of addon icons under the auction house, with the tabs of the addons seen on the client. Runs after
-- test_layout.lua, which has opened the auction house and registered the tabs "FreeAuction" and "OtherAddon".
-- TABBAR_KEEP (tests/render_tabbar.py): stops with Auctionator open, to draw the bar.
local passed = 0
local function eq(name, got, want)
    if got ~= want then error(("FAIL: %s: got %s, want %s"):format(name, tostring(got), tostring(want)), 0) end
    passed = passed + 1
end

-- pure parts
local names = { "Auctionator", "CheapUpgrades", "Cheap", "FreeAuction", "TradeSkillMaster", "WaylaidCost" }
eq("owner by prefix", ns.TabOwner("AuctionatorTabs_Shopping", names), "Auctionator")
eq("longest name wins", ns.TabOwner("CheapUpgrades_alts", names), "CheapUpgrades")
eq("TSM", ns.TabOwner("TSM_AH_TAB", names), "TradeSkillMaster")
eq("unknown", ns.TabOwner("Something", names), nil)
eq("title without colours", ns.PlainTitle("|cff00ff00TSM|r |TInterface\\X:16|t"), "TSM")

-- the game disables the tab on screen and enables the others
local function State(t, on)
    if t:IsEnabled() == on then return end
    t.enabled = on
    local fn = t.scripts[on and "OnEnable" or "OnDisable"]
    if fn then fn(t) end
end
PanelTemplates_SelectTab = function(t) State(t, false) end
PanelTemplates_DeselectTab = function(t) State(t, true) end
local function AddClick(t) t.Click = function(s) if s:IsEnabled() then s.scripts.OnClick(s) end end end

C_AddOns.GetNumAddOns = function() return #names end
C_AddOns.GetAddOnInfo = function(i) return names[i] end
C_AddOns.IsAddOnLoaded = function() return true end
C_AddOns.GetAddOnMetadata = function(a, k)
    if k == "Title" then return "|cffffffff" .. a .. "|r" end
    if k == "IconTexture" then return a == "FreeAuction" and "Interface\\AddOns\\FreeAuction\\Media\\icon" or "icon:" .. #a * 7 end
end

local lib = LibStub:GetLibrary("LibAHTab-1-0")
-- a clean start: the earlier test's tabs keep their place in the library
FAKE.fire("AUCTION_HOUSE_SHOW")
for _, t in ipairs({ { "CheapUpgrades_upgrades", "Upgrades" }, { "CheapUpgrades_alts", "Alts" }, { "AuctionatorTabs_Shopping", "Shopping" },
                     { "AuctionatorTabs_Selling", "Selling" }, { "AuctionatorTabs_Cancelling", "Cancelling" }, { "AuctionatorTabs_Auctionator", "Auctionator" },
                     { "WaylaidCost", "Waylaid" }, { "TSM_AH_TAB", "|cffffd839TSM|r" } }) do
    lib:CreateTab(t[1], CreateFrame("Frame", nil, AuctionHouseFrame), t[2])
end
for _, t in ipairs(lib.internalState.Tabs) do AddClick(t) end

local bar = FreeAuctionTabBar
local function Icons()
    local out = {}
    for _, f in ipairs({ bar:GetChildren() }) do if f:IsShown() then out[#out + 1] = f end end
    return out
end
local function Labels(f)
    local out = {}
    for _, b in ipairs(f.subs) do if b:IsShown() then out[#out + 1] = b.label.text end end
    return table.concat(out, ",")
end
local function Group(label) for _, f in ipairs(Icons()) do if Labels(f):find(label, 1, true) then return f end end end

eq("bar shown", bar:IsShown(), true)
eq("one icon per addon", #Icons(), 6)              -- the five addons and OtherAddon
eq("row of the library transparent", lib.internalState.rootFrame.alpha, 0)
eq("its tabs let the mouse through", lib:GetButton("TSM_AH_TAB").mouse, false)

local auc = Icons()[4]
eq("four tabs counted", tostring(auc.count.text), "4")
auc.scripts.OnClick(auc)
eq("a click opens the first tab", lib:GetButton("AuctionatorTabs_Shopping"):IsEnabled(), false)
eq("its tabs are listed", Labels(auc), "Shopping,Selling,Cancelling,Auctionator")
auc.subs[3].scripts.OnClick(auc.subs[3])
eq("another tab of the addon", lib:GetButton("AuctionatorTabs_Cancelling"):IsEnabled(), false)
eq("the bar follows", auc.subs[3].on and not auc.subs[1].on, true)
local right = 0
for _, f in ipairs(Icons()) do right = math.max(right, FAKEUI.Rect(f).r) end

-- an addon that replaces the OnClick of its tab keeps its own click
local tsm, opened = lib:GetButton("TSM_AH_TAB"), false
tsm:SetScript("OnClick", function() lib:SetSelected("TSM_AH_TAB"); opened = true end)
Icons()[6].scripts.OnClick(Icons()[6])
eq("TSM's own click runs", opened, true)
eq("Auctionator closed", Labels(auc), "")
auc.scripts.OnClick(auc)
eq("back to the last tab used", lib:GetButton("AuctionatorTabs_Cancelling"):IsEnabled(), false)

if TABBAR_KEEP then return end

AuctionHouseFrame:SetDisplayMode({ "buy" })
for _, f in ipairs(Icons()) do eq("all closed on a tab of the game", Labels(f), "") end

ns.AHSelect("buy")
eq("our tab opened by the slash command", Labels(Group("FreeAuction")), "FreeAuction")

ns.P().groupTabs = false
ns.OnChanged()
eq("off: bar hidden", bar:IsShown(), false)
eq("off: row visible", lib.internalState.rootFrame.alpha, 1)
eq("off: mouse back", tsm.mouse, true)
ns.P().groupTabs = true
ns.OnChanged()
eq("on again", bar:IsShown(), true)

-- an error gives the normal row back
local reported
geterrorhandler = function() return function(e) reported = e end end
tsm.GetText = function() error("boom") end
tsm.scripts.OnClick(tsm)
eq("error reported", reported ~= nil, true)
eq("error: bar hidden", bar:IsShown(), false)
eq("error: row visible", lib.internalState.rootFrame.alpha, 1)
print(("test_tabbar: %d checks, right edge with Auctionator open %d of %d"):format(passed, right - FAKEUI.Rect(AuctionHouseFrame).l, AuctionHouseFrame:GetWidth()))
