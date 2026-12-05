-- GoldCraftForever: measured gathering rates — how fast YOU actually get things
--
-- Nothing here is guessed: node spawns and drop chances live on the game's servers, so every
-- number comes from your own looting (and friends who share).
--
-- Every herb/ore node, fishing catch, looted corpse and skinned corpse is a "gathering event" in a zone.
-- Events of the same kind in the same zone less than GAP seconds apart form one session, and the
-- time between them is gathering time (walking between nodes included).
--
-- Only FOCUSED gathering counts toward rates, so questing and dungeons don't water them down:
--   - nothing inside a dungeon, raid or battleground counts (drop chances still do)
--   - a session only counts once it has MIN_EVENTS events; the odd herb picked up while questing
--     never reaches that, so its time is thrown away
-- Sessions are held until they end (a longer pause, zone change, logout) and then added:
--   db.gather.zones[zone][kind] = { secs, n = events, items = { [itemID] = quantity } }
--   rate per hour = quantity / secs * 3600     (trusted after MIN_SECS of gathering)
-- Looted corpses also give drop chances per creature:
--   db.gather.mobs[npcID] = { name, zone, n = corpses looted, items = { [itemID] = { hits, qty } } }
local _, ns = ...

local G = {}
ns.Gathering = G

local GAP = 180          -- seconds; longer pauses end the session
local MIN_EVENTS = 5     -- events a session needs to count as focused gathering
G.MIN_SECS = 600         -- 10 minutes of gathering before a rate is shown
G.MIN_CORPSES = 10       -- corpses before a drop chance is shown

local open = {}          -- [zone .. kind] = session in progress: { zone, kind, start, last, n, secs, items }
local looted = {}        -- corpses already looted this session: looting one again is skinning (or similar)
local lootedCount = 0

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function DB()
    ns.db.gather = ns.db.gather or { zones = {}, mobs = {} }
    return ns.db.gather
end

local function KindOf(guid, fishing)
    if fishing then return "fish" end
    if not guid or Secret(guid) then return nil end
    local t = guid:match("^(%a+)%-")
    if t == "GameObject" then return "node" end
    if t == "Creature" then return "mob" end
end

local function Record()
    local n = GetNumLootItems and GetNumLootItems() or 0
    if n == 0 then return end
    local zone = (GetRealZoneText and GetRealZoneText()) or GetZoneText()
    if not zone or zone == "" or Secret(zone) then return end
    local fishing = IsFishingLoot and IsFishingLoot() or false
    local inInstance = false
    if IsInInstance then
        local yes, kind = IsInInstance()
        inInstance = yes and kind ~= "none" and kind ~= nil
    end
    local now = GetTime and GetTime() or time()
    local db = DB()

    -- group the window's slots by source (area loot can open several corpses at once)
    local sources = {}
    for slot = 1, n do
        local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
        local kind = KindOf(guid, fishing)
        if kind == "mob" and looted[guid] then kind = "skin" end
        if kind then
            local key = fishing and "fish" or guid
            local src = sources[key] or { kind = kind, guid = guid, items = {} }
            sources[key] = src
            local link = GetLootSlotLink(slot)
            local itemID = link and tonumber(link:match("item:(%d+)"))
            if itemID then
                local _, _, qty = GetLootSlotInfo(slot)
                src.items[itemID] = (src.items[itemID] or 0) + ((type(qty) == "number" and qty > 0) and qty or 1)
            end
        end
    end

    for _, src in pairs(sources) do
        if src.kind == "mob" then
            looted[src.guid] = true
            lootedCount = lootedCount + 1
            if lootedCount > 500 then looted, lootedCount = {}, 0 end
        end
        if not inInstance then
            local key = zone .. src.kind
            local sess = open[key]
            if sess and now - sess.last > GAP then G.Close(key); sess = nil end
            if not sess then
                sess = { zone = zone, kind = src.kind, start = now, last = now, n = 0, secs = 0, items = {} }
                open[key] = sess
            else
                sess.secs = sess.secs + (now - sess.last)
                sess.last = now
            end
            sess.n = sess.n + 1
            for id, q in pairs(src.items) do sess.items[id] = (sess.items[id] or 0) + q end
        end

        if src.kind == "mob" and src.guid then
            local npcID = tonumber(src.guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
            if npcID then
                local m = db.mobs[npcID] or { n = 0, items = {}, zone = zone }
                db.mobs[npcID] = m
                m.n = m.n + 1
                if not m.name and UnitGUID and UnitGUID("target") == src.guid then m.name = UnitName("target") end
                for id, q in pairs(src.items) do
                    local it = m.items[id] or { 0, 0 }
                    it[1], it[2] = it[1] + 1, it[2] + q
                    m.items[id] = it
                end
            end
        end
    end
end

-- End a session: keep it only if it was focused gathering
function G.Close(key)
    local sess = open[key]
    open[key] = nil
    if not sess or sess.n < MIN_EVENTS or sess.secs <= 0 then return end
    local db = DB()
    local z = db.zones[sess.zone] or {}
    db.zones[sess.zone] = z
    local rec = z[sess.kind] or { secs = 0, n = 0, items = {} }
    z[sess.kind] = rec
    rec.secs, rec.n = rec.secs + sess.secs, rec.n + sess.n
    for id, q in pairs(sess.items) do rec.items[id] = (rec.items[id] or 0) + q end
    if ns.WorkTime then ns.WorkTime.Add("g", sess.secs) end -- counts as money-making time
    ns.Fire("GATHER_UPDATED")
end

function G.CloseAll()
    for key in pairs(open) do G.Close(key) end
end

-- Sessions that went quiet end on their own; zone changes and logout end them too
C_Timer.NewTicker(30, function()
    local now = GetTime and GetTime() or time()
    for key, sess in pairs(open) do if now - sess.last > GAP then G.Close(key) end end
end)
ns.On("ZONE_CHANGED_NEW_AREA", G.CloseAll)
ns.On("PLAYER_LOGOUT", G.CloseAll)

-- The session in progress (for progress messages): { zone, kind, n, secs } or nil
function G.Current()
    local best
    for _, sess in pairs(open) do if not best or sess.last > best.last then best = sess end end
    return best
end

ns.On("LOOT_OPENED", function()
    local ok, err = pcall(Record)
    if not ok then ns.Debug("gathering record failed: " .. tostring(err)) end
end)

local LABEL = { node = "gathering", fish = "fishing", mob = "killing mobs", skin = "skinning" }
G.LABEL = LABEL

-- Every measured way to get an item, fastest first:
-- { { zone, kind, perHour, secs, qty, own = bool }, ... } — your data plus friends', added together
function G.Rates(itemID)
    local pooled = {} -- [zone .. kind] = { zone, kind, secs, qty }
    local function add(zones)
        for zone, kinds in pairs(type(zones) == "table" and zones or {}) do
            for kind, rec in pairs(type(kinds) == "table" and kinds or {}) do
                if type(rec) == "table" and type(rec.secs) == "number" and rec.items then
                    local key = zone .. kind
                    local p = pooled[key] or { zone = zone, kind = kind, secs = 0, qty = 0 }
                    pooled[key] = p
                    p.secs = p.secs + rec.secs
                    p.qty = p.qty + (tonumber(rec.items[itemID]) or 0)
                end
            end
        end
    end
    add(DB().zones)
    for _, f in pairs(ns.db.friends) do add(f.gather and f.gather.zones) end
    local out = {}
    for _, p in pairs(pooled) do
        if p.qty > 0 and p.secs >= G.MIN_SECS then
            p.perHour = p.qty / p.secs * 3600
            out[#out + 1] = p
        end
    end
    table.sort(out, function(a, b) return a.perHour > b.perHour end)
    return out
end

function G.BestRate(itemID) return G.Rates(itemID)[1] end

-- Drop chances: { { name, zone, chance, perKill, corpses }, ... } best first (your own data)
function G.Drops(itemID)
    local out = {}
    for npcID, m in pairs(DB().mobs) do
        local it = m.items[itemID]
        if it and m.n >= G.MIN_CORPSES then
            out[#out + 1] = { name = m.name or ("creature " .. npcID), zone = m.zone, chance = it[1] / m.n, perKill = it[2] / m.n, corpses = m.n }
        end
    end
    table.sort(out, function(a, b) return a.perKill > b.perKill end)
    return out
end

-- How far along each zone's measurement is (for "keep gathering to learn the rate")
function G.Progress(itemID)
    local best
    for zone, kinds in pairs(DB().zones) do
        for kind, rec in pairs(kinds) do
            if (rec.items[itemID] or 0) > 0 and (not best or rec.secs > best.secs) then best = { zone = zone, kind = kind, secs = rec.secs } end
        end
    end
    return best
end
