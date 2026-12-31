-- Free Auction - selling, my auctions and cancelling (v0.2).
-- Nothing here posts or cancels an item by itself: each action starts from a click in the
-- window. A posting is only reported as done when the game says so (AUCTION_HOUSE_AUCTION_CREATED);
-- a refusal or a silence is reported as an error with its reason. The price and quantity sent are the
-- ones shown in the window: nothing is rounded or changed on the way.

local ADDON, ns = ...

local TIMEOUT = 10          -- seconds without an answer from the game before an action is reported as failed
local OWNED_CHECK = 12      -- after a timeout, seconds given to My auctions to answer before the posting is reported failed
local frame = CreateFrame("Frame")

ns.sell = {
    waiting = nil,          -- the posting waiting for the game's answer
    cancelling = nil,       -- the cancel waiting for the game's answer
    queue = nil,            -- { ids = { itemID... }, pos = 1 } while the batch runs
}

local function Log(text)
    ns.LogAction(ns.Store(), text, time())
end

local function Fail(event, reason)
    ns.Print(reason)
    ns.LogAction(ns.Store(), "failure " .. event .. ": " .. reason, time())
    local db = ns.Store()
    db.errors = db.errors or {}
    table.insert(db.errors, { time = time(), event = event, err = reason })
    while #db.errors > 50 do table.remove(db.errors, 1) end
end

local function Changed()
    if ns.OnChanged then ns.OnChanged() end
end

-- ------------------------------------------------------------ posting

-- Drafts: the values the window shows for each item of the bags, kept until the window closes.
ns.drafts = ns.drafts or {}

-- Values proposed for an item: the selling defaults of the options. Less than the usual quantity in the bags: all
-- the units. An item that does not stack is always posted alone.
function ns.DefaultQty(row)
    if not row.commodity then return 1 end
    local total, lot = row.total or row.count, ns.P().sellQty or 0
    local most = math.min(total, row.max or total)
    return lot > 0 and math.min(lot, most) or most
end
-- The price proposed against the lowest offer. own: that offer is mine, it is never undercut.
function ns.ProposedPrice(lowest, own)
    if own or ns.P().sellPrice == "match" then return lowest end
    return ns.Undercut(lowest)
end
function ns.DefaultDraft(row)
    local lowest = ns.LookupPrice(ns.RealmRecord(), row.itemID, time())
    return {
        itemID = row.itemID,
        price = lowest and ns.ProposedPrice(lowest) or nil,
        qty = ns.DefaultQty(row),
        hours = ns.P().sellHours,
    }
end

function ns.GetDraft(row)
    local d = ns.drafts[row.itemID]
    if not d then
        d = ns.DefaultDraft(row)
        ns.drafts[row.itemID] = d
    end
    return d
end

-- The number of my auctions for this item in the last read (the owned list).
local function CountOwned(itemID)
    local n = 0
    for _, a in ipairs(ns.CharState().owned or {}) do
        if a.itemID == itemID then n = n + 1 end
    end
    return n
end

local function OwnedRecord(state, auctionID)
    for _, a in ipairs(state.owned or {}) do
        if a.auctionID == auctionID then return a end
    end
    return nil
end

-- A posting is confirmed: its draft leaves the window and done(true, ...) is called once.
-- My auctions are not read again here: that request kept the auction house busy when the next posting was ready to leave.
-- The new auction is added to the list by hand; My auctions reads the real list each time it is opened.
local function ConfirmPosting(w, auctionID)
    local state = ns.CharState()
    if auctionID and not OwnedRecord(state, auctionID) then
        state.owned = state.owned or {}
        local id = w.row.itemID
        table.insert(state.owned, { auctionID = auctionID, itemID = id, name = w.row.name, quantity = w.qty, buyout = w.price,
            key = w.row.commodity and { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } or nil,
            timeLeft = w.draft.hours * 3600, status = 0 })
    end
    ns.sell.waiting = nil
    Log(("posting confirmed: %s x%d, auction %s"):format(w.row.name, w.qty, tostring(auctionID)))
    ns.drafts[w.row.itemID] = nil
    w.done(true, ("%s x%d posted at %s."):format(w.row.name, w.qty, ns.Money(w.price)), auctionID)
    Changed()
end

-- Posts one draft. done(ok, message) is called once: when the game answers, or after TIMEOUT seconds.
function ns.PostDraft(draft, done)
    done = done or function() end
    if ns.sell.waiting then return done(false, "A posting is already waiting for the game's answer.") end
    if ns.API.Throttled() then return done(false, ns.API.BUSY) end      -- never later: the game would block it

    local row = ns.API.FindBagRow(draft.itemID)
    if not row then return done(false, "This item is no longer in the bag, or it cannot be posted.") end
    if row.commodity == nil then
        return done(false, "Item status unknown: open the auction house and try again.")
    end

    local price, why = ns.ParsePrice(draft.price)
    if not price then return done(false, why) end
    if not ns.ValidDuration(draft.hours) then return done(false, "Duration refused: choose 2, 8 or 24 h.") end

    local qty = row.commodity and (draft.qty or 0) or 1
    if qty < 1 then return done(false, "Invalid quantity.") end
    if qty > row.max then
        return done(false, ("Quantity too large: %d unit(s) can be posted."):format(row.max))
    end

    local ok, err = ns.API.Post(row.bag, row.slot, row.commodity == true, draft.hours, qty, price)
    if not ok then
        Log("posting refused: " .. err)
        return done(false, err)
    end
    Log(("posting sent: %s x%d at %s, %d h"):format(row.name, qty, ns.Money(price), draft.hours))

    local token = {}
    ns.sell.waiting = { token = token, draft = draft, row = row, qty = qty, price = price, done = done,
                        before = CountOwned(row.itemID) }
    C_Timer.After(TIMEOUT, function()
        local w = ns.sell.waiting
        if w and w.token == token then
            -- no creation event (commodities often send none): read My auctions and look for the new listing
            w.verifying = true
            Log("no creation event for the posting: reading My auctions to check it")
            ns.RefreshOwned()
            C_Timer.After(OWNED_CHECK, function()
                if ns.sell.waiting == w then
                    ns.sell.waiting = nil
                    local msg = "No answer from the game. Check My auctions before retrying, so the item is not posted twice."
                    Fail("PostItem", msg)
                    w.done(false, msg)
                    Changed()
                end
            end)
        end
    end)
    return true
end

-- The game announced a new auction: it answers the posting waiting for it.
local function OnCreated(auctionID)
    local w = ns.sell.waiting
    if w then ConfirmPosting(w, auctionID) end
end

-- The game refused: its own message is shown as it is.
local function OnGameError(text)
    local w = ns.sell.waiting
    if not w or not text or text == "" then return end
    ns.sell.waiting = nil
    local msg = "The game refused the posting: " .. tostring(text)
    Fail("PostItem", msg)
    w.done(false, msg)
    Changed()
end

-- ------------------------------------------------------------ batch: one item after the other

-- The queue lists the items to post, in order. The window shows the current one with Post and Skip.
function ns.QueueStart(ids)
    if not ids or #ids == 0 then return false, "Nothing to post." end
    ns.sell.queue = { ids = ids, pos = 1 }
    Log(("posting queue: %d item(s)"):format(#ids))
    Changed()
    return true
end

function ns.QueueCurrent()
    local q = ns.sell.queue
    if not q or q.pos > #q.ids then return nil end
    return q.ids[q.pos], q.pos, #q.ids
end

function ns.QueueSkip()
    local q = ns.sell.queue
    if q then q.pos = q.pos + 1 end
    if q and q.pos > #q.ids then ns.sell.queue = nil end
    Changed()
end

function ns.QueueStop()
    ns.sell.queue = nil
    Changed()
end

-- Called by the window after a successful posting: the batch moves to the next item.
function ns.QueueAdvance()
    local q = ns.sell.queue
    if q then q.pos = q.pos + 1 end
    if q and q.pos > #q.ids then ns.sell.queue = nil end
    Changed()
end

-- ------------------------------------------------------------ my auctions

-- Asks the game for my auctions (the answer is OWNED_AUCTIONS_UPDATED). Waits while the game is busy, once
-- however many times it is called.
-- The wait for OWNED_AUCTIONS_UPDATED is bounded: after OWNED_TIMEOUT seconds the read is reported
-- as failed, so the button never stays busy.
local OWNED_TIMEOUT = 10
local function OwnedFailed(why)
    Fail("QueryOwned", why)
    if ns.Say then ns.Say("mine", why, "bad") end       -- on the page too
    Changed()
end
local function QueryOwned()
    ns.sell.ownedAsked = nil
    local ok, err = ns.API.QueryOwned()
    if not ok then OwnedFailed(err); return end
    local token = {}
    ns.sell.ownedWaiting = token
    C_Timer.After(OWNED_TIMEOUT, function()
        if ns.sell.ownedWaiting == token then
            ns.sell.ownedWaiting = nil
            OwnedFailed("No answer from the game: press Refresh again.")
        end
    end)
end
function ns.RefreshOwned()
    if ns.sell.ownedAsked then return end
    if not ns.API.Throttled() then return QueryOwned() end
    ns.sell.ownedAsked = true
    ns.API.Defer(QueryOwned, function()
        ns.sell.ownedAsked = nil
        OwnedFailed("The auction house stayed busy: press Refresh again.")
    end)
end

-- Cancels one of my auctions. The game sends the item back by mail. done(ok, message) when the game answers.
function ns.CancelOwned(auctionID, done)
    done = done or function() end
    local state = ns.CharState()
    if ns.sell.cancelling then return done(false, "A cancel is already running.") end
    local rec = OwnedRecord(state, auctionID)
    if not rec then return done(false, "Auction not found: refresh My auctions.") end
    if ns.API.Throttled() then return done(false, ns.API.BUSY) end
    local ok, err = ns.API.Cancel(auctionID)
    if not ok then
        Fail("CancelAuction", err)
        return done(false, err)
    end
    Log(("cancel sent: %s, auction %s"):format(rec.name, tostring(auctionID)))
    local token = {}
    ns.sell.cancelling = { token = token, auctionID = auctionID, done = done }
    C_Timer.After(TIMEOUT, function()
        if ns.sell.cancelling and ns.sell.cancelling.token == token then
            local c = ns.sell.cancelling
            ns.sell.cancelling = nil
            local msg = "No answer from the game to the cancel. Check My auctions before retrying."
            Fail("CancelAuction", msg)
            c.done(false, msg)
            Changed()
        end
    end)
end

-- An auction left the auction house (cancelled or expired): the game sends its item back by mail.
-- Sell.lua is the only place that removes a running auction when it leaves (cancelled or expired). The
-- same auction can be announced twice (event and notification): the second one finds nothing to remove.
-- The game sends AUCTION_CANCELED for an auction sold or bought too, before or after it says so: only a cancel asked
-- here or in the game's window (hook below) is one. Without it, the posting is kept aside for the sale or its mail.
local asked = {}
local function OnGone(auctionID, reason)
    local state = ns.CharState()
    if not auctionID then return end
    local src = OwnedRecord(state, auctionID) or (state.auctions and state.auctions[tostring(auctionID)])
    if reason == "Cancelled" and not asked[auctionID] then
        ns.SetAside(state, auctionID, time())
        reason = ns.SaleOf(state, auctionID) and "Sold" or "Ended"
    else
        ns.OnAuctionGone(state, auctionID)
    end
    asked[auctionID] = nil
    if src then Log(("%s: %s"):format(reason, src.name or ("item " .. tostring(src.itemID)))) end
    if state.owned then
        for i = #state.owned, 1, -1 do
            if state.owned[i].auctionID == auctionID then table.remove(state.owned, i) end
        end
        if src and not ns.sell.ownedWaiting then ns.OwnedRead() end    -- its price may have been the lowest
    end
    if ns.sell.cancelling and ns.sell.cancelling.auctionID == auctionID then
        local c = ns.sell.cancelling
        ns.sell.cancelling = nil
        c.done(true, "Auction cancelled. The item comes back by mail.")
    end
    Changed()
end

-- ------------------------------------------------------------ events

frame:SetScript("OnEvent", function(_, event, a1, a2, a3)
    local ok, err = pcall(function()
        local state = ns.CharState()
        if event == "AUCTION_HOUSE_AUCTION_CREATED" then
            OnCreated(a1)
        elseif event == "UI_ERROR_MESSAGE" then
            OnGameError(a2)
        elseif event == "AUCTION_CANCELED" then
            OnGone(a1, "Cancelled")
        elseif event == "AUCTION_HOUSE_AUCTIONS_EXPIRED" then
            OnGone(a1, "Expired")
        elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
            if Enum and Enum.AuctionHouseNotification and a1 == Enum.AuctionHouseNotification.AuctionExpired then
                OnGone(a3, "Expired")
            end
        elseif event == "PLAYER_LOGIN" then
            if C_AuctionHouse and C_AuctionHouse.CancelAuction then
                hooksecurefunc(C_AuctionHouse, "CancelAuction", function(id) if id then asked[id] = true end end)
            end
        elseif event == "OWNED_AUCTIONS_UPDATED" then
            ns.sell.ownedWaiting = nil          -- the answer arrived: cancel the timeout
            state.owned = ns.API.OwnedList()
            state.ownedAt = time()
            for _, sale in ipairs(ns.RecordOwnedSales(state, state.owned, state.ownedAt)) do
                ns.Print(("Sale: %s x%d for %s."):format(sale.name, sale.quantity, ns.Money(sale.total)))
            end
            ns.CloseOld(state, state.ownedAt)
            ns.OwnedRead()                      -- the prices of the new ones are to be checked (Undercut.lua)
            -- a posting waiting for its check: a new listing of the item confirms it
            local w = ns.sell.waiting
            if w and w.verifying and CountOwned(w.row.itemID) > w.before then
                local newest
                for _, a in ipairs(state.owned) do
                    if a.itemID == w.row.itemID then newest = a end
                end
                ConfirmPosting(w, newest and newest.auctionID)
            end
            Changed()
        end
    end)
    if not ok then
        local db = ns.Store()
        db.errors = db.errors or {}
        table.insert(db.errors, { time = time(), event = event, err = tostring(err) })
    end
end)

for _, ev in ipairs({
    "AUCTION_HOUSE_AUCTION_CREATED", "UI_ERROR_MESSAGE", "AUCTION_CANCELED",
    "AUCTION_HOUSE_AUCTIONS_EXPIRED", "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION",
    "OWNED_AUCTIONS_UPDATED", "PLAYER_LOGIN",
}) do
    pcall(frame.RegisterEvent, frame, ev)
end
