-- Steamwheedle Market: how long YOUR auctions take to sell
--
-- LOCAL MODIFICATION (personal copy, 2026-12-05; not part of the official GoldCraftForever).
-- The sold-a-day estimate from comparing scans can't see what really sold (and on WoW Forever,
-- where the newest listing at a price sells first, everyone cancels and reposts all the time).
-- Your own auctions are certain: when you posted them (db.posts, Market/AuctionTools.lua) and
-- when they sold or came back (auction mail, db.ledger with its "sent" time,
-- Characters/AuctionLedger.lua).
--
-- Each item you post waits in a queue from the moment it's first posted. A sale takes the oldest
-- waiting units off the queue: the time each waited is its time to sell. Units that come back
-- (cancelled or expired) keep their first posting time when you post them again, so cancelling
-- and reposting doesn't reset the clock: the time to sell is from the first post to the sale,
-- which is how long your gold is tied up. Units that come back and aren't posted again within
-- 3 days, or wait more than 14 days, are dropped (sold some other way, mailed away...).
--
--   ST.Stats(itemID) = { hours = average hours to sell one, units = how many it's based on,
--                        sales = sale letters } or nil when you've sold fewer than MIN_UNITS
local _, ns = ...

local ST = {}
ns.SellTime = ST

local MIN_UNITS, MIN_SALES = 3, 2
local WINDOW = 30 * 86400
local RETURN_KEEP, WAIT_MAX = 3 * 86400, 14 * 86400

local cache, gen = {}, 0
local byName, byNameGen   -- the auction letters by item name, built once per change
local function Invalidate() gen = gen + 1 end
local function Letters(name)
    if byNameGen ~= gen then
        byName, byNameGen = {}, gen
        local cutoff = time() - WINDOW
        for _, e in ipairs((ns.db.ledger and ns.db.ledger.entries) or {}) do
            if e.item and e.sent and e.sent > cutoff and (e.kind == "sold" or e.kind == "expired") then
                local list = byName[e.item]
                if not list then list = {}; byName[e.item] = list end
                list[#list + 1] = e
            end
        end
    end
    return byName[name]
end
ns.Listen("LEDGER_UPDATED", Invalidate)
ns.Listen("POSTS_UPDATED", Invalidate)

local function Work(itemID)
    local name = ns.ItemName(itemID)
    if not name then return nil end
    local now = time()
    local events = {}
    local posts = ns.db.posts and ns.db.posts[itemID]
    for _, p in ipairs(posts or {}) do
        if p.t and p.t > now - WINDOW then events[#events + 1] = { t = p.t, kind = "post", n = p.q or 1 } end
    end
    if #events == 0 then return nil end
    local letters = Letters(name)
    if not letters then return nil end
    for _, e in ipairs(letters) do events[#events + 1] = { t = e.sent, kind = e.kind, n = e.qty or 1 } end
    -- same second: posts first
    table.sort(events, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.kind == "post" and b.kind ~= "post"
    end)
    local queue, returned = {}, {}
    local waited, units, sales = 0, 0, 0
    local function Prune(list, before) while list[1] and list[1].t < before do table.remove(list, 1) end end
    for _, ev in ipairs(events) do
        Prune(returned, ev.t - RETURN_KEEP)
        Prune(queue, ev.t - WAIT_MAX)
        local n = ev.n
        if ev.kind == "post" then
            -- units that came back are posted again first, with their first posting time
            while n > 0 and returned[1] do
                local r = returned[1]
                local k = math.min(n, r.n)
                queue[#queue + 1] = { t = r.t, n = k }
                r.n, n = r.n - k, n - k
                if r.n <= 0 then table.remove(returned, 1) end
            end
            if n > 0 then queue[#queue + 1] = { t = ev.t, n = n } end
            table.sort(queue, function(a, b) return a.t < b.t end)
        else
            local took = 0
            while n > 0 and queue[1] do
                local q = queue[1]
                local k = math.min(n, q.n)
                if ev.kind == "sold" then waited, units = waited + k * (ev.t - q.t), units + k
                else returned[#returned + 1] = { t = q.t, n = k } end
                q.n, n, took = q.n - k, n - k, took + k
                if q.n <= 0 then table.remove(queue, 1) end
            end
            if ev.kind == "sold" and took > 0 then sales = sales + 1 end
        end
    end
    if units < MIN_UNITS or sales < MIN_SALES then return nil end
    return { hours = waited / units / 3600, units = units, sales = sales }
end

function ST.Stats(itemID)
    if not itemID then return nil end
    local c = cache[itemID]
    if c and c.gen == gen and c.hour == math.floor(time() / 3600) then return c.r end
    local ok, r = pcall(Work, itemID)
    r = ok and r or nil
    cache[itemID] = { gen = gen, hour = math.floor(time() / 3600), r = r }
    return r
end
