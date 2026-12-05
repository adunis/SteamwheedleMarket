-- GoldCraftForever: time played per day (all characters), so the ledger can work out your gold per hour.
-- db.played[day] = seconds logged in. Counted in one-minute steps while you're online.
local _, ns = ...

local P = {}
ns.PlayTime = P

local STEP = 60

local function Today() return ns.Day() end

table.insert(ns.onLoad, function(db)
    db.played = db.played or {}
    db.playedBy = db.playedBy or {}
    C_Timer.NewTicker(STEP, function()
        local d = Today()
        db.played[d] = (db.played[d] or 0) + STEP
        for day in pairs(db.played) do if day < d - 60 then db.played[day] = nil end end
        -- LOCAL MODIFICATION (2026-12-03): also per character (db.playedBy[day][name]), for Home
        local name = UnitName("player") or "?"
        db.playedBy[d] = db.playedBy[d] or {}
        db.playedBy[d][name] = (db.playedBy[d][name] or 0) + STEP
        for day in pairs(db.playedBy) do if day < d - 60 then db.playedBy[day] = nil end end
    end)
end)

-- LOCAL MODIFICATION: { { name, secs }, ... } for one day, most played first
function P.ByCharacter(day)
    local out = {}
    for name, secs in pairs((ns.db.playedBy or {})[day or Today()] or {}) do out[#out + 1] = { name = name, secs = secs } end
    table.sort(out, function(a, b) return a.secs > b.secs end)
    return out
end

-- seconds played in the last `days` days (today included)
function P.Seconds(days)
    local d, total = Today(), 0
    for day, secs in pairs(ns.db.played or {}) do
        if day > d - days then total = total + secs end
    end
    return total
end
