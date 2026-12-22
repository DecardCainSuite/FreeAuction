-- Free Auction - selling, my auctions, cancelling and the mailbox (v0.2).
-- Nothing here posts, cancels or takes an item by itself: each action starts from a click in the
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
    claiming = nil,         -- a mailbox item taken, waiting for the game's answer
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

-- Values proposed for an item: one copper under the lowest scanned price, 8 hours, the whole stack.
function ns.DefaultDraft(row)
    local lowest = ns.LookupPrice(ns.RealmRecord(), row.itemID, time())
    return {
        itemID = row.itemID,
        price = lowest and ns.Undercut(lowest) or nil,
        qty = row.commodity and row.count or 1,
        hours = 8,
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

-- A posting is confirmed: its draft leaves the window and done(true, ...) is called once.
local function ConfirmPosting(w, auctionID)
    ns.sell.waiting = nil
    Log(("posting confirmed: %s x%d, auction %s"):format(w.row.name, w.qty, tostring(auctionID)))
    ns.drafts[w.row.itemID] = nil
    w.done(true, ("%s x%d posted at %s."):format(w.row.name, w.qty, ns.Money(w.price)), auctionID)
    ns.RefreshOwned()
    Changed()
end

-- Posts one draft. done(ok, message) is called once: when the game answers, or after TIMEOUT seconds.
function ns.PostDraft(draft, done)
    done = done or function() end
    if ns.sell.waiting then return done(false, "A posting is already waiting for the game's answer.") end
    if ns.API.Throttled() then return ns.API.Defer(function() return ns.PostDraft(draft, done) end, done) end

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
    if qty > row.count then
        -- a commodity is posted from one stack of the bag: the game cannot post more than that stack
        return done(false, ("Quantity too large: this slot holds only %d unit(s)."):format(row.count))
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
    if not w then return end
    ns.sell.waiting = nil
    Log(("posting confirmed: %s x%d, auction %s"):format(w.row.name, w.qty, tostring(auctionID)))
    -- a draft of an item posted in full leaves the window: the next time it starts from the scan again
    ns.drafts[w.row.itemID] = nil
    w.done(true, ("%s x%d posted at %s."):format(w.row.name, w.qty, ns.Money(w.price)), auctionID)
    ns.RefreshOwned()
    Changed()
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

-- Asks the game for my auctions (the answer is OWNED_AUCTIONS_UPDATED). Retries while the game is busy.
-- The wait for OWNED_AUCTIONS_UPDATED is bounded: after OWNED_TIMEOUT seconds the read is reported
-- as failed, so the button never stays busy.
local OWNED_TIMEOUT = 10
function ns.RefreshOwned(attempt)
    attempt = attempt or 1
    if ns.API.Throttled() then
        if attempt < 6 then C_Timer.After(1, function() ns.RefreshOwned(attempt + 1) end)
        else Fail("QueryOwned", "the auction house stayed busy; try Read my auctions again.") end
        return
    end
    local ok, err = ns.API.QueryOwned()
    if not ok then Fail("QueryOwned", err); return end
    local token = {}
    ns.sell.ownedWaiting = token
    C_Timer.After(OWNED_TIMEOUT, function()
        if ns.sell.ownedWaiting == token then
            ns.sell.ownedWaiting = nil
            Fail("QueryOwned", "no answer from the game to Read my auctions.")
            Changed()
        end
    end)
end

local function OwnedRecord(state, auctionID)
    for _, a in ipairs(state.owned or {}) do
        if a.auctionID == auctionID then return a end
    end
    return nil
end

-- Cancels one of my auctions. The item goes to the mailbox. done(ok, message) when the game answers.
function ns.CancelOwned(auctionID, done)
    done = done or function() end
    local state = ns.CharState()
    if ns.sell.cancelling then return done(false, "A cancel is already running.") end
    local rec = OwnedRecord(state, auctionID)
    if not rec then return done(false, "Auction not found: refresh My auctions.") end
    if ns.API.Throttled() then return ns.API.Defer(function() return ns.CancelOwned(auctionID, done) end, done) end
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

-- An auction left the auction house (cancelled or expired): its item is in the mailbox now.
-- Sell.lua is the only place that removes a running auction when it leaves (cancelled or expired),
-- so the posting record is read before it goes. The same auction can be announced twice (event and
-- notification): the second one is ignored.
local function OnGone(auctionID, reason)
    local state = ns.CharState()
    if not auctionID then return end
    for _, r in ipairs(state.returns or {}) do
        if r.auctionID == auctionID and r.reason == reason then return end
    end
    local info = OwnedRecord(state, auctionID)
    local posted = state.auctions and state.auctions[tostring(auctionID)]
    local src = info or posted
    ns.OnAuctionGone(state, auctionID)
    if src then
        ns.AddReturn(state, { auctionID = auctionID, itemID = src.itemID, name = src.name or ("Item " .. tostring(src.itemID)),
                              quantity = src.quantity or src.qty or 1, reason = reason, time = time() })
        Log(("%s: %s goes back to the mailbox"):format(reason, src.name or tostring(src.itemID)))
    else
        Log(("%s: auction %s unknown, nothing added to the mailbox"):format(reason, tostring(auctionID)))
    end
    if state.owned then
        for i = #state.owned, 1, -1 do
            if state.owned[i].auctionID == auctionID then table.remove(state.owned, i) end
        end
    end
    if ns.sell.cancelling and ns.sell.cancelling.auctionID == auctionID then
        local c = ns.sell.cancelling
        ns.sell.cancelling = nil
        c.done(true, "Auction cancelled. The item is in the mailbox.")
    end
    Changed()
end

-- ------------------------------------------------------------ mailbox

-- Takes a returned item out of the mailbox (the mailbox must be open). done(ok, message) at once:
-- the record leaves the list when the game confirms the take (MAIL_SUCCESS).
function ns.ClaimReturn(key, done)
    done = done or function() end
    local state = ns.CharState()
    local rec
    for _, r in ipairs(state.returns or {}) do if r.key == key then rec = r end end
    if not rec then return done(false, "Item not found in the mailbox.") end
    if not GetInboxNumItems or not TakeInboxItem then return done(false, "Mailbox not available on this client.") end
    local n = GetInboxNumItems() or 0
    if n == 0 then return done(false, "Open the auction house mailbox to take the item.") end
    for i = 1, n do
        for a = 1, (ATTACHMENTS_MAX_RECEIVE or 12) do
            local link = GetInboxItemLink and GetInboxItemLink(i, a)
            if link and select(1, C_Item.GetItemInfoInstant(link)) == rec.itemID then
                ns.sell.claiming = { key = key, done = done }
                local ok, err = pcall(TakeInboxItem, i, a)
                if not ok then
                    ns.sell.claiming = nil
                    return done(false, "The game refused to take the item: " .. tostring(err))
                end
                Log(("take sent: %s"):format(rec.name))
                return
            end
        end
    end
    done(false, "This item is not in the open mailbox. Open the mailbox tabs.")
end

-- Forgets a returned item that the player took by hand in the mailbox.
function ns.ForgetReturn(key)
    local state = ns.CharState()
    ns.TakeReturn(state, key)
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
        elseif event == "OWNED_AUCTIONS_UPDATED" then
            ns.sell.ownedWaiting = nil          -- the answer arrived: cancel the timeout
            state.owned = ns.API.OwnedList()
            state.ownedAt = time()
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
        elseif event == "MAIL_SUCCESS" then
            local c = ns.sell.claiming
            if c then
                ns.sell.claiming = nil
                ns.TakeReturn(state, c.key)
                c.done(true, "Item taken: it is in the bag.")
                Changed()
            end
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
    "OWNED_AUCTIONS_UPDATED", "MAIL_SUCCESS",
}) do
    pcall(frame.RegisterEvent, frame, ev)
end
