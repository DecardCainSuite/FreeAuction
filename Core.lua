-- Free Auction - core: saved variables, profiles (settings), characters, realms, slash command.

local ADDON, ns = ...
local LFP = LibStub and LibStub("LibFreeProfiles-1.0", true)
local PREFIX = "|cffff8a3dFree Auction|r: "

function ns.Print(msg)
    if InCombatLockdown and InCombatLockdown() then return print(PREFIX .. msg) end
    print(PREFIX .. msg)
end

-- Money text: the game's coin icons when it has them.
-- Written as gold, silver and copper ("2g 82s 57c"): the game's coin helper is not on this client.
function ns.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- ------------------------------------------------------------ saved variables

local PROFILE_DEFAULTS = { threshold = 80, sound = true, guard = false, depWarn = true }

local function PrepareProfile(p)
    for k, v in pairs(PROFILE_DEFAULTS) do
        if p[k] == nil then p[k] = v end
    end
    p.minimap = p.minimap or { hide = false }
    return p
end

-- Account data: prices per realm, sales and running auctions per character.
function ns.Store()
    FreeAuctionDB = type(FreeAuctionDB) == "table" and FreeAuctionDB or {}
    local db = FreeAuctionDB
    db.realms = db.realms or {}
    db.chars = db.chars or {}
    db.profiles = db.profiles or {}
    return db
end

function ns.RealmName()
    return GetRealmName and GetRealmName() or "?"
end

function ns.CharKey()
    local name = UnitName and UnitName("player") or "?"
    return name .. " - " .. ns.RealmName()
end

-- Price record of the realm: { scanAt, partial, items, count }
function ns.RealmRecord(realm)
    local db = ns.Store()
    return db.realms[realm or ns.RealmName()]
end

function ns.SetRealmRecord(realm, record)
    ns.Store().realms[realm or ns.RealmName()] = record
end

-- Sales, pending postings and running auctions of the current character.
function ns.CharState()
    local db = ns.Store()
    local key = ns.CharKey()
    local c = db.chars[key]
    if not c then
        c = { pending = {}, auctions = {}, sales = {}, returns = {}, owned = {} }
        db.chars[key] = c
    end
    return c
end

-- Settings of the current profile (never nil once the addon is loaded).
function ns.P()
    if ns.profiles then return ns.profiles:Data() end
    ns.fallback = ns.fallback or PrepareProfile({})
    return ns.fallback
end

-- ------------------------------------------------------------ loading

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        self:UnregisterEvent("ADDON_LOADED")
        local db = ns.Store()
        if LFP then
            ns.profiles = LFP:New("FreeAuction", db, function() if ns.OnProfileChanged then ns.OnProfileChanged() end end,
                PrepareProfile, nil, { perCharacter = true })
        else
            db.profiles.Default = PrepareProfile(db.profiles.Default or {})
            ns.fallback = db.profiles.Default
        end
    elseif event == "PLAYER_LOGIN" then
        if ns.profiles then ns.profiles:EnsureCharacter(); ns.profiles:Activate() end
        ns.CharState()   -- creates the character's record
    end
end)

-- ------------------------------------------------------------ window and command

-- Filled by UI.lua and Minimap.lua
function ns.Toggle() end

SLASH_FREEAUCTION1 = "/fah"
SlashCmdList["FREEAUCTION"] = function(msg)
    local cmd = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if cmd == "scan" then
        ns.StartScan()
    elseif cmd == "sales" then
        ns.Open("sales")
    elseif cmd == "buy" or cmd == "sell" or cmd == "mine" or cmd == "mail" then
        ns.Open(cmd)
    elseif cmd == "layout" then
        -- in the auction house tab: lists what sticks out of the panel
        ns.AHLayoutCheck(function(line) print("Free Auction: " .. line) end)
    elseif cmd == "diag" then
        -- one paste gives everything needed to read a failure: calls, state, last actions and errors
        ns.API.Diagnose(ns.Store(), function(line) print("Free Auction: " .. line) end)
    elseif cmd == "" then
        ns.Toggle()
    else
        ns.Print("commands: /fah (window), /fah scan, /fah sales, /fah buy, /fah sell, /fah mine, /fah mail, /fah diag (diagnostics), /fah layout.")
    end
end
