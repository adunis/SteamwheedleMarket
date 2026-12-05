-- GoldCraftForever: share data with friends who also use the addon
--
-- What's shared (both ways):
--   prices   whole auction house scans; for each house the newer scan wins
--   recipes  which recipes each of your characters knows ("who can craft this?")
--   sources  where you've fished, gathered and looted things (counts add up)
--   de       your disenchant results (counts add up, so odds are learned faster)
--   gather   your measured gathering time and amounts per zone (rates are pooled)
--   sales    estimated sales from comparing your scans (pooled with yours)
--   mats     how many crafting materials you have, all characters together (Friends tab checkbox;
--            shown to friends as information: "Pal has 12". It never counts as yours.)
-- Friends' data is kept per friend in db.friends[friend] and replaced on each sync,
-- so syncing twice never double-counts.
--
-- Only friends on your list (Friends tab) are sent to or accepted from. Both of you add each other.
--   Character name   same faction: addon whisper (C_ChatInfo.SendAddonMessage)
--   BattleTag#1234   any faction: Battle.net game data (C_BattleNet.SendGameData)
-- Big data is cut into numbered pieces and sent a few per second so the game doesn't drop it.
-- Backup: Export gives one long text to paste to a friend; Import reads theirs.
local _, ns = ...

local F = {}
ns.Friends = F

local PREFIX = "GCF1"
-- A piece plus OVERHEAD must fit in BURST, or it can never be sent: Battle.net pieces of 1800
-- (cost 1840 against a 1800 budget) stalled every sync to a Battle.net friend before 0.23.2.
local CHUNK_WHISPER, CHUNK_BNET = 230, 1500
-- Sending speed. The server disconnects a character that sends too much too fast, so every
-- message spends from a byte budget that refills at RATE bytes a second (BURST at most), like
-- ChatThrottleLib. Sending pauses in combat and backs off when the game reports throttling.
local RATE, BURST, OVERHEAD = 700, 1800, 40
local SEND_INTERVAL = 0.1
local PROTOCOL = 1

F.status = {} -- [friend] = text shown in the Friends tab

local function Settings() return ns.db.settings.sharing end
local function SetStatus(friend, text) F.status[friend] = text; ns.Fire("FRIENDS_STATUS") end

local function IsTag(name) return name:find("#", 1, true) ~= nil end

function F.List() return Settings().friends end

function F.AddFriend(name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return end
    for _, f in ipairs(Settings().friends) do if f:lower() == name:lower() then return end end
    table.insert(Settings().friends, name)
    ns.Fire("FRIENDS_UPDATED")
end

function F.RemoveFriend(name)
    for i, f in ipairs(Settings().friends) do
        if f == name then table.remove(Settings().friends, i) end
    end
    ns.db.friends[name] = nil
    ns.Fire("FRIENDS_UPDATED")
    ns.Fire("PRICES_UPDATED")
end

local function OnList(name)
    for _, f in ipairs(Settings().friends) do
        if f:lower() == (name or ""):lower() then return f end
    end
end

---------------------------------------------------------------------------
-- Battle.net: find a friend's online WoW game account by BattleTag
---------------------------------------------------------------------------
local function BNetAccounts()
    local map = {} -- gameAccountID -> battleTag
    if not (C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends) then return map end
    local n = BNGetNumFriends() or 0
    for i = 1, n do
        local acc = C_BattleNet.GetFriendAccountInfo(i)
        if acc and acc.battleTag then
            local games = C_BattleNet.GetFriendNumGameAccounts and C_BattleNet.GetFriendNumGameAccounts(i) or 0
            for j = 1, games do
                local g = C_BattleNet.GetFriendGameAccountInfo(i, j)
                if g and g.isOnline and g.gameAccountID and g.clientProgram == (BNET_CLIENT_WOW or "WoW") then
                    map[g.gameAccountID] = acc.battleTag
                end
            end
        end
    end
    return map
end

local function GameAccountFor(tag)
    for id, t in pairs(BNetAccounts()) do if t:lower() == tag:lower() then return id end end
end

---------------------------------------------------------------------------
-- Sending (queued, a few messages per second)
---------------------------------------------------------------------------
-- The outbox holds whole transfers, not loose pieces:
--   { friend, lane = "friend" | "community", kind, pieces = {...}, sent = 0, onDone }
-- Order: finish a transfer that has started, then hellos, then friends in turn, and only then
-- community requests. A transfer that has started is never thrown away for a newer one (that
-- restarted big syncs over and over, so they never finished).
local outbox, ticker = {}, nil
local budget, lastPump = BURST, nil

-- returns "ok", "throttled" or "failed"
local function SendRaw(friend, text)
    if IsTag(friend) then
        local id = GameAccountFor(friend)
        if not id or not C_BattleNet.SendGameData then return "failed" end
        C_BattleNet.SendGameData(id, PREFIX, text)
        return "ok"
    end
    local result = C_ChatInfo.SendAddonMessage(PREFIX, text, "WHISPER", friend)
    local R = Enum and Enum.SendAddonMessageResult
    if result == false then return "failed" end
    if R and type(result) == "number" and result ~= R.Success then
        if result == R.AddonMessageThrottle or result == R.ChannelThrottle or result == R.GeneralError then return "throttled" end
        return "failed"
    end
    return "ok"
end

local function Left(tr)
    local n = 0
    for k = tr.sent + 1, #tr.pieces do n = n + #tr.pieces[k] + OVERHEAD end
    return n
end

local lastFriend
local function NextTransfer()
    local pick
    for _, tr in ipairs(outbox) do if tr.sent > 0 and tr.lane == "friend" then return tr end end -- finish what's started
    for _, tr in ipairs(outbox) do if tr.kind == "hello" then return tr end end
    -- friends in turn, so one big sync doesn't keep everyone else waiting
    for _, tr in ipairs(outbox) do
        if tr.lane == "friend" then
            if tr.friend ~= lastFriend then return tr end
            pick = pick or tr
        end
    end
    if pick then return pick end
    -- community requests last, one at a time
    for _, tr in ipairs(outbox) do if tr.sent > 0 then return tr end end
    return outbox[1]
end

local function Remove(tr)
    for k = #outbox, 1, -1 do if outbox[k] == tr then table.remove(outbox, k) end end
end

local function Pump()
    local now = GetTime()
    budget = math.min(BURST, budget + (now - (lastPump or now)) * RATE)
    lastPump = now
    if #outbox == 0 then
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    if InCombatLockdown and InCombatLockdown() then return end -- never compete with combat traffic
    while true do
        local tr = NextTransfer()
        if not tr then return end
        local text = tr.pieces[tr.sent + 1]
        local cost = #text + OVERHEAD
        if budget < math.min(cost, BURST) then return end
        local ok, result = pcall(SendRaw, tr.friend, text)
        if ok and result == "throttled" then
            budget = -RATE * 2 -- back off for a couple of seconds, then try the same piece again
            return
        end
        budget = budget - cost
        if not ok or result == "failed" then
            -- they've gone offline: drop everything waiting for them
            for k = #outbox, 1, -1 do if outbox[k].friend == tr.friend then table.remove(outbox, k) end end
            if tr.lane == "friend" then SetStatus(tr.friend, "couldn't send (offline?)") end
        else
            tr.sent = tr.sent + 1
            lastFriend = tr.friend
            if tr.sent >= #tr.pieces then
                Remove(tr)
                if tr.onDone then pcall(tr.onDone) end
                if tr.lane == "friend" and tr.kind ~= "hello" then SetStatus(tr.friend, tr.doneText or ("sent " .. date("%H:%M"))) end
            elseif tr.lane == "friend" and tr.sent % 10 == 0 then
                SetStatus(tr.friend, string.format("sending %d/%d (about %ds left)", tr.sent, #tr.pieces, math.ceil(Left(tr) / RATE)))
            end
        end
    end
end

local function StartTicker()
    if not ticker then lastPump = GetTime(); ticker = C_Timer.NewTicker(SEND_INTERVAL, Pump) end
end

-- a one-piece message (hello)
local function Queue(friend, text)
    -- one waiting hello per friend is enough
    for _, tr in ipairs(outbox) do
        if tr.friend == friend and tr.kind == "hello" and tr.sent == 0 then tr.pieces[1] = text; return end
    end
    outbox[#outbox + 1] = { friend = friend, lane = "friend", kind = "hello", pieces = { text }, sent = 0 }
    StartTicker()
end
F.QueueSize = function()
    local n = 0
    for _, tr in ipairs(outbox) do n = n + #tr.pieces - tr.sent end
    return n
end

-- Is a transfer of this kind to this friend waiting or under way? (key narrows it, e.g. one market)
function F.Pending(friend, kind, key)
    for _, tr in ipairs(outbox) do
        if tr.friend == friend and tr.kind == kind and (key == nil or tr.key == key) then return tr end
    end
end

local transferSeq = 0
-- kind: "full" (a sync), "push" (one fresh scan) or "community". key: what a newer transfer of the
-- same kind replaces while it hasn't started (a push replaces the waiting push of the same house).
local function SendData(friend, kind, payload, key, onDone)
    local text, err = ns.Serializer.Encode(payload)
    if not text then SetStatus(friend, "can't share: " .. tostring(err)); return end
    local size = IsTag(friend) and CHUNK_BNET or CHUNK_WHISPER
    local total = math.ceil(#text / size)
    transferSeq = transferSeq + 1
    local tid = tostring(transferSeq) .. tostring(math.random(100, 999))
    local wire = kind == "community" and "community" or "data"
    for k = #outbox, 1, -1 do
        local tr = outbox[k]
        if tr.friend == friend and tr.kind == kind and tr.key == key and tr.sent == 0 then table.remove(outbox, k) end
    end
    local pieces = {}
    for i = 1, total do
        pieces[i] = table.concat({ "D", tid, wire, i, total, text:sub((i - 1) * size + 1, i * size) }, "\t")
    end
    outbox[#outbox + 1] = { friend = friend, lane = kind == "community" and "community" or "friend", kind = kind, key = key,
                            pieces = pieces, sent = 0, onDone = onDone }
    StartTicker()
    if kind ~= "community" then
        SetStatus(friend, string.format("sending %d piece%s (about %ds)...", total, total == 1 and "" or "s", math.ceil(#text / RATE)))
    end
    return outbox[#outbox]
end

---------------------------------------------------------------------------
-- What we share
---------------------------------------------------------------------------
local function Region() return ns.Region() end

-- Small hello: our scan times, so the friend only sends houses newer than ours
-- auto: sent by automatic syncing (not a click), so a friend with automatic syncing off ignores it
local function Hello(auto)
    local scans = {}
    for market, sc in pairs(ns.db.scans) do scans[market] = sc.t end
    return { v = PROTOCOL, scans = scans, auto = auto and true or nil }
end

-- Automatic syncing and sharing (Settings > Friends and Community: off by default). Off: nothing is
-- sent or asked for on its own. What others send is saved and imported with your next scan.
function F.Live() return ns.db.settings.sharing.live == true end

-- What each friend already has, so we send only what's new:
--   F.has[friend][market] = scan time they hold (from their hello, or what we finished sending them)
--   ns.db.syncState[friend].salesAt = when a full sync to them last finished (sales after that only)
F.has = {}
local function Has(friend) F.has[friend] = F.has[friend] or {}; return F.has[friend] end
local function SyncState(friend)
    ns.db.syncState = ns.db.syncState or {}
    ns.db.syncState[friend] = ns.db.syncState[friend] or {}
    return ns.db.syncState[friend]
end
local SALES_DELTA_DAYS = 7

function F.BuildPayload(theirScans, friend)
    -- sales: only days since the last finished sync to this friend (a day of overlap), unless that was long ago
    local since
    local st = friend and ns.db.syncState and ns.db.syncState[friend]
    if st and st.salesAt and time() - st.salesAt < SALES_DELTA_DAYS * 86400 then since = st.salesAt - 86400 end
    local p = { v = PROTOCOL, from = UnitName("player"), region = Region(), markets = {}, known = {}, sources = ns.db.sources, de = ns.db.de,
                gather = { zones = ns.db.gather.zones }, sales = ns.SalesRate.Compact(since), salesV = ns.SalesRate.VERSION, salesSince = since }
    if Settings().shareMats ~= false then
        local mats, seen = {}, {}
        for _, rec in pairs(ns.AllRecipes()) do
            for _, slot in ipairs(rec.r or {}) do
                for i = 2, #slot do
                    local id = slot[i]
                    if not seen[id] then
                        seen[id] = true
                        local n = ns.ItemCounts(id)
                        if n > 0 then mats[#mats + 1] = id; mats[#mats + 1] = n end
                    end
                end
            end
        end
        p.mats = mats
    end
    for market, sc in pairs(ns.db.scans) do
        if market:find("^" .. Region() .. ":") and (not theirScans or (theirScans[market] or 0) < sc.t) then
            local flat = {}
            for id, rec in pairs(ns.db.prices[market] or {}) do
                flat[#flat + 1] = id; flat[#flat + 1] = rec[1]; flat[#flat + 1] = rec[2] or rec[1]; flat[#flat + 1] = rec[3] or 0
            end
            p.markets[market] = { t = sc.t, by = sc.by, items = flat }
        end
    end
    local suffix = "-" .. Region()
    for key, set in pairs(ns.db.known) do
        if key:sub(-#suffix) == suffix then
            local inv = ns.db.inventory[key]
            local ids = {}
            for id in pairs(set) do ids[#ids + 1] = id end
            p.known[(inv and inv.name) or key:gsub("%-.*", "")] = ids
        end
    end
    return p
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function Num(v) return type(v) == "number" and v or nil end

-- Merge a payload from a friend (or an import). Returns a short summary.

---------------------------------------------------------------------------
-- Inbox: scans other people send you wait here until you import them, so data
-- arriving while you play never makes the addon recalculate everything.
---------------------------------------------------------------------------
local function Inbox()
    ns.db.inbox = ns.db.inbox or {}
    return ns.db.inbox
end
-- for a few minutes after your own scan, scans arriving for the other houses come in with it
F.importUntil = 0
local function AutoImport() return Settings().autoImport == true or time() < (F.importUntil or 0) end

-- the scan a delta builds on: one waiting in the inbox, or the one you have
local function BaseScan(market, base)
    local st = Inbox()[market]
    if st and st.t == base and st.prices then return st.prices, st.t end
    local mine = ns.db.scans[market]
    if mine and mine.t == base and ns.db.prices[market] then return ns.db.prices[market], mine.t end
end

-- newest we know of for a house, counting what's waiting
local function NewestT(market)
    local mine, st = ns.db.scans[market], Inbox()[market]
    return math.max(mine and mine.t or 0, st and st.t or 0)
end

local OLDER_DAYS = 10 -- earlier days' scans kept waiting per house, for price history

local function Stage(market, prices, n, t, info)
    local box = Inbox()
    -- a waiting scan from an earlier day isn't thrown away: it still fills in that day's history
    local prev = box[market]
    if prev and prev.t and prev.prices and ns.Day(prev.t) < ns.Day(t) then
        box.older = box.older or {}
        local o = box.older[market] or {}
        box.older[market] = o
        o[ns.Day(prev.t)] = { t = prev.t, prices = prev.prices }
        local days = {}
        for d in pairs(o) do days[#days + 1] = d end
        table.sort(days)
        for i = 1, #days - OLDER_DAYS do o[days[i]] = nil end
    end
    box[market] = { t = t, items = n, prices = prices, by = info.by, friend = info.friend, community = info.community,
                    anon = info.anon, got = time() }
    if AutoImport() then F.ImportInbox(true) else ns.Fire("INBOX_UPDATED") end
end

function F.InboxList()
    local list = {}
    for market, st in pairs(Inbox()) do
        if market ~= "sales" and type(st) == "table" and st.t then
            local earlier = 0
            for _ in pairs(type(Inbox().older) == "table" and Inbox().older[market] or {}) do earlier = earlier + 1 end
            list[#list + 1] = { market = market, house = market:match("[^:]+$"), t = st.t, from = st.friend or st.community,
                                anon = st.anon, thanked = st.thanked, items = st.items, earlier = earlier }
        end
    end
    table.sort(list, function(a, b) return a.house < b.house end)
    return list
end

function F.InboxCount() return #F.InboxList() end

-- write everything waiting into your prices, then recalculate once
function F.ImportInbox(quiet, noFire)
    local box = Inbox()
    local houses = {}
    local record = ns.RecordHistory
    -- every earlier day first, oldest first: they fill in price history (days you have no point for)
    for market, days in pairs(type(box.older) == "table" and box.older or {}) do
        local list = {}
        for _, o in pairs(days) do list[#list + 1] = o end
        table.sort(list, function(a, b) return a.t < b.t end)
        for _, o in ipairs(list) do
            if record and o.prices then record(market, o.prices, ns.Day(o.t), true) end
        end
    end
    -- then the newest of each house becomes your current prices (if it's newer than yours)
    for market, st in pairs(box) do
        if market ~= "sales" and market ~= "older" and type(st) == "table" and st.prices then
            local mine = ns.db.scans[market]
            if mine and mine.t >= st.t and record then
                -- you've scanned since: it can still fill in a day you have no point for
                record(market, st.prices, ns.Day(st.t), true)
            end
            if not mine or mine.t < st.t then
                ns.db.prices[market] = st.prices
                ns.db.scans[market] = { t = st.t, items = st.items, by = st.by, friend = st.friend, community = st.community }
                ns.Fire("SCAN_SAVED", market)
                houses[#houses + 1] = ns.Tr(market:match("[^:]+$"))
            end
        end
    end
    for sender, c in pairs(type(box.sales) == "table" and box.sales or {}) do
        ns.db.community[sender] = c
    end
    local list = {}
    for name, c in pairs(ns.db.community) do list[#list + 1] = { name, c.t or 0 } end
    local keep = F.KEEP_PEERS or 40
    if #list > keep then
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for i = keep + 1, #list do ns.db.community[list[i][1]] = nil end
    end
    ns.db.inbox = {}
    if not noFire then ns.Fire("PRICES_UPDATED") end
    ns.Fire("INBOX_UPDATED")
    if not quiet and #houses > 0 then ns.Print(ns.Tr("Imported new scans for ") .. table.concat(houses, ", ") .. ".") end
end

-- a short, automatic whisper to whoever sent a scan
function F.Thank(market)
    local st = Inbox()[market]
    local who = st and (st.friend or st.community)
    if not who or st.anon or st.thanked then return end
    local msg = string.format("Thanks for the %s auction house scan! (GoldCraftForever)", market:match("[^:]+$"))
    if IsTag(who) then
        local id
        if C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends then
            for i = 1, (BNGetNumFriends() or 0) do
                local a = C_BattleNet.GetFriendAccountInfo(i)
                if a and a.battleTag == who then id = a.bnetAccountID; break end
            end
        end
        if id and BNSendWhisper then BNSendWhisper(id, msg) else return end
    else
        SendChatMessage(msg, "WHISPER", nil, who)
    end
    -- the same person may have sent more than one house: thank them once
    for _, other in pairs(Inbox()) do
        if type(other) == "table" and (other.friend or other.community) == who then other.thanked = true end
    end
    ns.Fire("INBOX_UPDATED")
end

function F.Merge(friend, p)
    if type(p) ~= "table" or p.v ~= PROTOCOL then return "not compatible (different addon version?)" end
    if p.region and p.region ~= Region() then return "from another region; ignored" end
    local houses = {}
    for market, m in pairs(type(p.markets) == "table" and p.markets or {}) do
        if type(market) == "string" and market:find("^" .. Region() .. ":") and type(m) == "table" and Num(m.t) and type(m.items) == "table" then
            local newest = NewestT(market)
            Has(friend)[market] = math.max(Has(friend)[market] or 0, m.t) -- they have it
            local basePrices, baseT = nil, nil
            if Num(m.base) then basePrices, baseT = BaseScan(market, m.base) end
            if Num(m.base) then
                -- only what changed since their previous scan, which we must have (imported or waiting)
                if basePrices and m.t > newest and m.t <= time() + 3600 then
                    local prices = {}
                    for id, rec in pairs(basePrices) do prices[id] = rec end
                    local it = m.items
                    for i = 1, #it - 3, 4 do
                        local id, min, depth, qty = Num(it[i]), Num(it[i + 1]), Num(it[i + 2]), Num(it[i + 3])
                        if id and min then prices[id] = { min, depth or min, qty or 0 } end
                    end
                    for _, id in ipairs(type(m.gone) == "table" and m.gone or {}) do if Num(id) then prices[id] = nil end end
                    local n = 0
                    for _ in pairs(prices) do n = n + 1 end
                    Stage(market, prices, n, m.t, { by = tostring(m.by or friend), friend = friend })
                    houses[#houses + 1] = market:match("[^:]+$")
                elseif newest < m.t then
                    houses.needFull = true -- we don't have the scan it builds on: ask for the whole thing
                end
            elseif newest < m.t and m.t <= time() + 3600 then
                local prices = {}
                local it = m.items
                for i = 1, #it - 3, 4 do
                    local id, min, depth, qty = Num(it[i]), Num(it[i + 1]), Num(it[i + 2]), Num(it[i + 3])
                    if id and min then prices[id] = { min, depth or min, qty or 0 } end
                end
                local n = 0
                for _ in pairs(prices) do n = n + 1 end
                Stage(market, prices, n, m.t, { by = tostring(m.by or friend), friend = friend })
                houses[#houses + 1] = market:match("[^:]+$")
            end
        end
    end
    local f = { t = time(), known = {}, sources = {}, de = {} }
    for charName, ids in pairs(type(p.known) == "table" and p.known or {}) do
        if type(charName) == "string" and type(ids) == "table" then
            local set = {}
            for _, id in ipairs(ids) do if Num(id) then set[id] = true end end
            f.known[charName] = set
        end
    end
    if type(p.sources) == "table" then f.sources = p.sources end
    if type(p.de) == "table" then f.de = p.de end
    if type(p.gather) == "table" and type(p.gather.zones) == "table" then f.gather = { zones = p.gather.zones } end
    if type(p.sales) == "table" then
        local old = ns.db.friends[friend]
        if p.salesSince and old and old.salesV == p.salesV and type(old.sales) == "table" then
            f.sales, f.salesV = ns.SalesRate.MergeCompact(old.sales, p.sales), p.salesV -- just the newer days
        else
            f.sales, f.salesV = p.sales, p.salesV
        end
    end
    if type(p.mats) == "table" then
        f.mats = {}
        for i = 1, #p.mats - 1, 2 do
            local id, n = Num(p.mats[i]), Num(p.mats[i + 1])
            if id and n then f.mats[id] = n end
        end
    end
    if houses.needFull then
        houses.needFull = nil
        Queue(friend, "H!" .. (ns.Serializer.Encode(Hello()) or ""))
    end
    if p.scanOnly then
        -- a fresh scan pushed right after it was made: prices only (waiting in your inbox), the rest of their data stays
        return #houses > 0 and ("a fresh scan of " .. table.concat(houses, ", ")) or nil
    end
    ns.db.friends[friend] = f
    ns.Fire("FRIENDS_UPDATED")
    return #houses > 0 and ("newer prices for " .. table.concat(houses, ", ")) or "recipes, sources and disenchant results"
end

-- A full sync. One that's already under way is left to finish (the hello that asks again is
-- usually the other half of the same handshake).
function F.SendFull(friend, theirScans)
    local busy = F.Pending(friend, "full")
    if busy and busy.sent > 0 then return end
    local built = time()
    local p = F.BuildPayload(theirScans, friend)
    SendData(friend, "full", p, nil, function()
        for market, m in pairs(p.markets) do Has(friend)[market] = math.max(Has(friend)[market] or 0, m.t) end
        SyncState(friend).salesAt = built
    end)
end

local incoming = {} -- [tid] = { parts, got, total, kind }

F.seen = {} -- [friend] = last time we heard from them (so we know who's online to push to)

local function OnMessage(text, friend)
    F.seen[friend] = time()
    local kind = text:sub(1, 1)
    if kind == "H" then
        local payload = ns.Serializer.Decode(text:sub(3))
        if type(payload) ~= "table" or payload.v ~= PROTOCOL then SetStatus(friend, "different addon version"); return end
        if payload.auto and not F.Live() then return end -- their automatic sync; ours is off, so stay quiet
        for market, t in pairs(type(payload.scans) == "table" and payload.scans or {}) do
            if type(market) == "string" and Num(t) then Has(friend)[market] = t end
        end
        F.SendFull(friend, payload.scans)
        if text:sub(2, 2) == "?" then -- they asked; say hello back so they send to us too
            Queue(friend, "H!" .. (ns.Serializer.Encode(Hello()) or ""))
        end
    elseif kind == "D" then
        local _, tid, dkind, i, total, chunk = strsplit("\t", text, 6)
        i, total = tonumber(i), tonumber(total)
        if not (tid and i and total and chunk) or total > 2000 then return end
        local t = incoming[tid] or { parts = {}, got = 0, total = total }
        incoming[tid] = t
        if not t.parts[i] then t.parts[i] = chunk; t.got = t.got + 1 end
        if t.got % 20 == 0 then SetStatus(friend, string.format("receiving %d/%d", t.got, t.total)) end
        F.seen[friend] = time()
        if t.got == t.total then
            incoming[tid] = nil
            local payload, err = ns.Serializer.Decode(table.concat(t.parts))
            if not payload then SetStatus(friend, "bad data: " .. tostring(err)); return end
            local summary = F.Merge(friend, payload)
            if not summary then return end -- a pushed scan that was older than ours
            SetStatus(friend, "got " .. summary .. " " .. date("%H:%M"))
            if not payload.scanOnly or ns.db.settings.sharing.pushQuiet ~= true then
                ns.Print("From " .. friend .. ": " .. summary .. (F.InboxCount() > 0 and " (open GoldCraftForever to import the prices)" or "") .. ".")
            end
        end
    end
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX or not text then return end
    local name = (sender or ""):gsub("%-.*", "")
    local friend = OnList(name) or OnList(sender)
    -- friends get everything; anyone else only ever reaches the Community prices code
    if friend and channel ~= "CHANNEL" then OnMessage(text, friend)
    elseif F.Community then ns.SafeCall("community", F.Community, text, channel, sender) end
end)

ns.On("BN_CHAT_MSG_ADDON", function(prefix, text, _, gameAccountID)
    if prefix ~= PREFIX or not text then return end
    local tag = BNetAccounts()[gameAccountID]
    local friend = tag and OnList(tag)
    if friend then OnMessage(text, friend) end
end)

table.insert(ns.onLoad, function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    C_Timer.After(20, function() if F.Live() and Settings().auto then F.SyncAll(true, true) end end)
end)

---------------------------------------------------------------------------
-- Actions (Friends tab, /swm sync)
---------------------------------------------------------------------------
function F.Sync(friend, auto)
    if not ns.Serializer.Available() then SetStatus(friend, "this game client can't pack data"); return end
    if IsTag(friend) and not GameAccountFor(friend) then SetStatus(friend, "not online in WoW"); return end
    SetStatus(friend, "asking...")
    Queue(friend, "H?" .. (ns.Serializer.Encode(Hello(auto)) or ""))
end

-- Push a scan you just made to friends who are online, so every house stays fresh for everyone.
-- Only the prices of that house are sent (much smaller than a full sync). Online = a Battle.net
-- friend in WoW, or someone you've heard from in the last 2 hours.
local PUSH_DELAY, SEEN_WINDOW = 10, 2 * 3600
local pushPending = {}
local function Flat(prices, onlyChangedFrom)
    local flat = {}
    for id, rec in pairs(prices) do
        local o = onlyChangedFrom and onlyChangedFrom[id]
        if not (o and o[1] == rec[1] and (o[2] or o[1]) == (rec[2] or rec[1]) and (o[3] or 0) == (rec[3] or 0)) then
            flat[#flat + 1] = id; flat[#flat + 1] = rec[1]; flat[#flat + 1] = rec[2] or rec[1]; flat[#flat + 1] = rec[3] or 0
        end
    end
    return flat
end

function F.PushScan(market)
    local sc = ns.db.scans[market]
    local prices = ns.db.prices[market]
    if not (sc and prices) or sc.friend or sc.community then return 0 end -- never pass someone else's scan along
    local prev = ns.prevSnapshot and ns.prevSnapshot[market]
    local full, delta
    local sent = 0
    for _, friend in ipairs(Settings().friends) do
        local online
        if IsTag(friend) then online = GameAccountFor(friend) ~= nil
        else online = F.seen[friend] and time() - F.seen[friend] < SEEN_WINDOW end
        if online and (Has(friend)[market] or 0) < sc.t then
            local payload
            if prev and Has(friend)[market] == prev.t then
                -- they have the scan this one replaced: send only what changed
                if not delta then
                    local gone = {}
                    for id in pairs(prev.prices) do if not prices[id] then gone[#gone + 1] = id end end
                    delta = { v = PROTOCOL, from = UnitName("player"), region = Region(), scanOnly = true,
                              markets = { [market] = { t = sc.t, by = sc.by, base = prev.t, items = Flat(prices, prev.prices), gone = gone } } }
                end
                payload = delta
            else
                full = full or { v = PROTOCOL, from = UnitName("player"), region = Region(), scanOnly = true,
                                 markets = { [market] = { t = sc.t, by = sc.by, items = Flat(prices) } } }
                payload = full
            end
            local t = sc.t
            local tr = SendData(friend, "push", payload, market, function() Has(friend)[market] = math.max(Has(friend)[market] or 0, t) end)
            if tr then tr.doneText = "sent a fresh scan " .. date("%H:%M") end
            sent = sent + 1
        end
    end
    return sent
end

ns.Listen("SCAN_SAVED", function(market)
    if not F.Live() or Settings().pushScans == false or not market or pushPending[market] then return end
    local sc = ns.db.scans[market]
    if not sc or sc.friend or sc.community then return end
    pushPending[market] = true
    C_Timer.After(PUSH_DELAY, function()
        pushPending[market] = nil
        if InCombatLockdown and InCombatLockdown() then return end
        ns.SafeCall("push scan", F.PushScan, market)
    end)
end)

function F.SyncAll(quiet, auto)
    for _, friend in ipairs(Settings().friends) do F.Sync(friend, auto) end
    if not quiet and #Settings().friends == 0 then ns.Print("Add friends on the Friends tab first.") end
end

-- Friends who have some of an item: { { friend, count }, ... } most first
function ns.FriendsHave(itemID)
    local out = {}
    for name, f in pairs(ns.db.friends) do
        local n = f.mats and f.mats[itemID]
        if n and n > 0 then out[#out + 1] = { name, n } end
    end
    table.sort(out, function(a, b) return a[2] > b[2] end)
    return out
end

function F.Export()
    return ns.Serializer.Encode(F.BuildPayload(nil))
end

function F.Import(text, label)
    local payload, err = ns.Serializer.Decode(text or "")
    if not payload then return "Couldn't read that: " .. tostring(err) end
    local name = label or ("import: " .. tostring(payload.from or "?"))
    return "Imported " .. F.Merge(name, payload) .. "."
end


---------------------------------------------------------------------------
-- Community prices: auction house prices and sales estimates, shared with every GoldCraftForever
-- user (on by default; Settings > Community prices or /swm community off to stop).
--
-- ONLY what an auction house scan sees is shared: each item's price, how many are listed, and the
-- sales estimates made from comparing scans. Never bags, banks, gold, recipes, characters,
-- gathering, the ledger, alerts or anything else. Your character name is visible to the addon
-- that receives it, like the sender of any message.
--
-- How it works (small, so no one gets flooded):
--   1. After you scan, one tiny note goes out on a hidden addon channel: "I have a fresh scan of X".
--   2. Users whose own scan of X is 20+ minutes older ask you for it (a few seconds apart, at
--      random, so not everyone asks at once). You send it to at most 3 of them per scan.
--   3. A received scan replaces yours only if it's newer and looks like a real scan (complete, and
--      prices in line with what you've seen); it's marked as a community scan and never passed on.
--   Sales estimates in it pool with yours, so Sells/day fills in much faster.
---------------------------------------------------------------------------
-- A normal (not temporary) channel: WoW Forever's live servers refuse addon messages in temporary
-- channels (result 7, InvalidChannel), so 0.23.0's "GCFCommunity" (temporary) never carried anything.
-- A new name, so nobody is left sitting in the old temporary one under the same name.
local CHANNEL_NAME = "GCFPrices"
local OLD_CHANNELS = { "GCFCommunity" }
local ASK_IF_OLDER = 20 * 60      -- ask for a scan when ours is this much older
local SERVE_PER_SCAN = 3          -- send each of your scans to at most this many people
local ASK_GAP = 10 * 60           -- ask for the same house at most this often
local KEEP_PEERS = 40             -- community sales estimates kept (newest)
F.KEEP_PEERS = KEEP_PEERS
local served, asked, cincoming = {}, {}, {}

local function CSettings() return Settings() end
-- Switch to pause Community prices: nothing joins, announces, asks or answers while it's true.
local function CommunityOn() return CSettings().community ~= false end

local function ChannelIndex()
    local id = GetChannelName and GetChannelName(CHANNEL_NAME)
    return (type(id) == "number" and id > 0) and id or nil
end

-- Keep the channel out of chat with message filters (the game's own way for addons to hide chat
-- lines). Never change the chat windows themselves: removing the channel from them with
-- ChatFrame_RemoveChannel left the game's profession window empty in 0.23.0.
local function IsOurs(...)
    for k = 1, select("#", ...) do
        local v = select(k, ...)
        if type(v) == "string" and v:find(CHANNEL_NAME, 1, true) then return true end
    end
end
local function Filter(_, _, _, _, _, chan, _, _, _, _, base) return IsOurs(chan, base) end
local function HideChannel()
    if F.filtered or not ChatFrame_AddMessageEventFilter then return end
    F.filtered = true
    for _, ev in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL",
                          "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
        ChatFrame_AddMessageEventFilter(ev, Filter)
    end
end

-- what happened, for `/swm community` (and bug reports)
F.communityState = { joined = false, tries = 0, sent = 0, lastResult = nil, heard = 0 }

local function LeaveOld()
    for _, name in ipairs(OLD_CHANNELS) do
        local id = GetChannelName and GetChannelName(name)
        if type(id) == "number" and id > 0 and LeaveChannelByName then pcall(LeaveChannelByName, name) end
    end
end

local JOIN_RETRY = 60
function F.CommunityJoin()
    if not CommunityOn() then return end
    HideChannel() -- filters first, so not even the "joined" line shows
    LeaveOld()
    local st = F.communityState
    if ChannelIndex() then st.joined = true; return end
    st.tries = st.tries + 1
    if JoinChannelByName then pcall(JoinChannelByName, CHANNEL_NAME)
    elseif JoinTemporaryChannel then pcall(JoinTemporaryChannel, CHANNEL_NAME) end
    -- joining takes a moment; look again, and keep retrying every minute while it fails
    C_Timer.After(3, function()
        if ChannelIndex() then st.joined = true
        elseif st.tries < 10 and CommunityOn() then C_Timer.After(JOIN_RETRY, function() ns.SafeCall("community", F.CommunityJoin) end) end
    end)
end

function F.CommunityStatus()
    local st = F.communityState
    local ch = ChannelIndex()
    local lines = {}
    if not CommunityOn() then return ns.Tr("Community prices are off.") end
    lines[#lines + 1] = ch and string.format(ns.Tr("Channel: joined (%s)."), CHANNEL_NAME) or string.format(ns.Tr("Channel: not joined yet (%d tries)."), st.tries)
    local R = Enum and Enum.SendAddonMessageResult
    local res = st.lastResult
    local resText = res == nil and ns.Tr("nothing sent yet")
        or ((res == true or res == 0 or (R and res == R.Success)) and ns.Tr("OK")
        or string.format(ns.Tr("refused by the server (%s)"), tostring(res)))
    lines[#lines + 1] = string.format(ns.Tr("Announced %d scans; last: %s. Heard %d from other users."), st.sent, resText, st.heard)
    return table.concat(lines, " ")
end

function F.CommunityLeave()
    if ChannelIndex() and LeaveChannelByName then pcall(LeaveChannelByName, CHANNEL_NAME) end
    LeaveOld()
    F.communityState.joined = false
end

function F.SetCommunity(on)
    CSettings().community = on and true or false
    if on then F.CommunityJoin() else F.CommunityLeave() end
    ns.Print(on and ns.Tr("Community prices on: auction house prices and sales estimates are shared with other GoldCraftForever users. Nothing else.")
        or ns.Tr("Community prices off: nothing is shared with or taken from other users (friends on your list still sync)."))
end

local function Announce(market)
    local ch = ChannelIndex()
    local sc = ns.db.scans[market]
    if not (ch and sc) or sc.friend or sc.community then return end
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, table.concat({ "CA", market, sc.t, sc.items or 0 }, "\t"), "CHANNEL", ch)
    local st = F.communityState
    st.sent = st.sent + 1
    st.lastResult = ok and (res == nil and true or res) or "error"
end

local function CommunityPayload(market)
    local sc, prices = ns.db.scans[market], ns.db.prices[market]
    if not (sc and prices) then return nil end
    local flat = {}
    for id, rec in pairs(prices) do
        flat[#flat + 1] = id; flat[#flat + 1] = rec[1]; flat[#flat + 1] = rec[2] or rec[1]; flat[#flat + 1] = rec[3] or 0
    end
    -- prices of that house and the sales estimates from your own scans; nothing else
    return { v = PROTOCOL, community = true, region = Region(), anon = Settings().shareName == false or nil, markets = { [market] = { t = sc.t, items = flat } },
             sales = ns.SalesRate.Compact(nil, market), salesV = ns.SalesRate.VERSION }
end

-- does a received scan look real? complete, and prices in line with our last scan of that house
local function Plausible(market, prices, n)
    local mine = ns.db.prices[market]
    local sc = ns.db.scans[market]
    if sc and sc.items and n < sc.items * 0.7 then return false, "incomplete" end
    if not mine then return true end
    local common, wild = 0, 0
    for id, rec in pairs(prices) do
        local m = mine[id]
        if m and m[1] and m[1] > 0 and rec[1] and rec[1] > 0 then
            common = common + 1
            local r = rec[1] / m[1]
            if r > 3 or r < 1 / 3 then wild = wild + 1 end
        end
    end
    if common >= 3 and wild > common * 0.3 then return false, "prices far from yours" end
    return true
end

local function MergeCommunity(sender, p)
    if type(p) ~= "table" or not p.community or p.v ~= PROTOCOL then return end
    if p.region and p.region ~= Region() then return end
    for market, m in pairs(type(p.markets) == "table" and p.markets or {}) do
        if type(market) == "string" and market:find("^" .. Region() .. ":") and type(m) == "table" and Num(m.t) and type(m.items) == "table" then
            if NewestT(market) < m.t and m.t <= time() + 3600 then
                local prices, n = {}, 0
                local it = m.items
                for i = 1, #it - 3, 4 do
                    local id, min, depth, qty = Num(it[i]), Num(it[i + 1]), Num(it[i + 2]), Num(it[i + 3])
                    if id and min then prices[id] = { min, depth or min, qty or 0 }; n = n + 1 end
                end
                local ok = Plausible(market, prices, n)
                if ok then Stage(market, prices, n, m.t, { by = sender, community = sender, anon = p.anon and true or nil }) end
            end
        end
    end
    if type(p.sales) == "table" then
        local box = Inbox()
        box.sales = box.sales or {}
        box.sales[sender] = { t = time(), sales = p.sales, salesV = p.salesV }
        if AutoImport() then F.ImportInbox(true) end
    end
end

F.heard = {} -- [market] = { t, sender }: the newest scan of each house someone announced

-- Your own scan just finished: bring in everything waiting, and ask once for a newer scan of each
-- other house (from whoever last announced one). What arrives in the next few minutes comes in too.
function F.AfterOwnScan(market)
    F.ImportInbox(true, true)
    F.importUntil = time() + 180
    if not CommunityOn() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    for m, h in pairs(F.heard) do
        local mine = ns.db.scans[m]
        if m ~= market and m:find("^" .. Region() .. ":") and (not mine or h.t > mine.t + ASK_IF_OLDER) then
            if not (asked[m] and time() - asked[m] < ASK_GAP) then
                asked[m] = time()
                pcall(C_ChatInfo.SendAddonMessage, PREFIX, "CR\t" .. m, "WHISPER", h.sender)
            end
        end
    end
end

function F.Community(text, channel, sender)
    if not CommunityOn() or not sender then return end
    local me = UnitName("player")
    if (sender:gsub("%-.*", "")) == me then return end
    local kind = text:sub(1, 2)
    if kind == "CA" and channel == "CHANNEL" then
        F.communityState.heard = F.communityState.heard + 1
        -- someone has a fresh scan: ask for it if ours is old, after a random wait
        local _, market, t = strsplit("\t", text)
        t = tonumber(t)
        if not (market and t) or not market:find("^" .. Region() .. ":") then return end
        -- remember who has the newest of each house, so your next scan can ask them once
        local h = F.heard[market]
        if not h or t > h.t then F.heard[market] = { t = t, sender = sender } end
        if not F.Live() then return end
        local mine = ns.db.scans[market]
        if mine and mine.t >= t - ASK_IF_OLDER then return end
        if asked[market] and time() - asked[market] < ASK_GAP then return end
        asked[market] = time()
        C_Timer.After(1 + math.random() * 7, function()
            local now = ns.db.scans[market]
            if now and now.t >= t - ASK_IF_OLDER then return end -- got one meanwhile
            pcall(C_ChatInfo.SendAddonMessage, PREFIX, "CR\t" .. market, "WHISPER", sender)
        end)
    elseif kind == "CR" and channel == "WHISPER" then
        -- someone asked for our scan: send it to a few people per scan (only with automatic sharing on)
        if not F.Live() then return end
        local _, market = strsplit("\t", text)
        local sc = market and ns.db.scans[market]
        if not sc or sc.friend or sc.community then return end
        local key = market .. ":" .. sc.t
        served[key] = (served[key] or 0) + 1
        if served[key] > SERVE_PER_SCAN then return end
        local payload = CommunityPayload(market)
        if payload then SendData(sender, "community", payload) end
    elseif text:sub(1, 1) == "D" and channel == "WHISPER" then
        local _, tid, dkind, i, total, chunk = strsplit("\t", text, 6)
        if dkind ~= "community" then return end
        i, total = tonumber(i), tonumber(total)
        if not (tid and i and total and chunk) or total > 2000 then return end
        local key = sender .. tid
        local t = cincoming[key] or { parts = {}, got = 0, total = total }
        cincoming[key] = t
        if not t.parts[i] then t.parts[i] = chunk; t.got = t.got + 1 end
        if t.got == t.total then
            cincoming[key] = nil
            local payload = ns.Serializer.Decode(table.concat(t.parts))
            if payload then MergeCommunity((sender:gsub("%-.*", "")), payload) end
        end
    end
end

ns.Listen("SCAN_SAVED", function(market)
    if not CommunityOn() or not F.Live() or not market then return end
    local sc = ns.db.scans[market]
    if not sc or sc.friend or sc.community then return end
    C_Timer.After(5, function() ns.SafeCall("community", Announce, market) end)
end)

table.insert(ns.onLoad, function()
    C_Timer.After(12, function() ns.SafeCall("community", F.CommunityJoin) end)
    -- say once, plainly, what's shared and how to stop it
    if not ns.db.communityNoticed then
        ns.db.communityNoticed = true
        C_Timer.After(15, function()
            ns.Print(ns.Tr("New: Community prices. GoldCraftForever now shares auction house prices and sales estimates with other GoldCraftForever users, so everyone's Sells/day and prices fill in faster. Only what an auction house scan sees is shared: never your bags, bank, gold, recipes, characters, farming or ledger. To stop: Settings > Community prices, or /swm community off."))
        end)
    end
end)

-- Other users' sales estimates only count for 7 days (Market/SalesRate.lua), so older ones are
-- dropped at login instead of sitting in the saved file.
table.insert(ns.onLoad, function(db)
    local cutoff = time() - 7 * 86400
    for name, c in pairs(db.community or {}) do
        if type(c) ~= "table" or (c.t or 0) < cutoff then db.community[name] = nil end
    end
end)
