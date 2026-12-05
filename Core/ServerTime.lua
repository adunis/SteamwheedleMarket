-- GoldCraftForever: days run on SERVER time, so you and your friends share the same day boundaries
--
-- A "day" is a number: days since 1 Jan 1970 on the server's clock. Each day starts at server
-- midnight. ns.Time.Day(t) turns a time() into that day number; ns.Time.Label(day) prints it.
-- The server's clock comes from GetGameTime() (the realm's hour and minute): only the time of
-- day is taken from the server, the date always comes from the real clock. (0.15.0-0.15.2 used
-- the in-game calendar, whose year on WoW Forever is 1998, so days were 28 years off; the data
-- saved under those days is moved back once, see Repair below.) If the server time can't be
-- read, your own computer's midnight is used instead (ns.Time.isServer is false then).
local _, ns = ...

local T = {}
ns.Time = T

local offset, checkedAt = nil, -1e9
T.isServer = false

-- days since 1970-01-01 for a calendar date (works for any year, no time zones involved)
local function DaysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
T.DaysFromCivil = DaysFromCivil

local function Wall(t) -- seconds since 1970 of a clock reading { year, month, day, hour, min, sec }
    return DaysFromCivil(t.year, t.month, t.day) * 86400 + (t.hour or 0) * 3600 + (t.min or 0) * 60 + (t.sec or 0)
end

local MAX_OFFSET = 14 * 3600 -- no time zone is further than this from UTC

local function Compute()
    local now = time()
    -- the realm's hour and minute against UTC's: the difference is the realm's time zone
    if GetGameTime then
        local ok, h, m = pcall(GetGameTime)
        if ok and type(h) == "number" and type(m) == "number" then
            local u = date("!*t", now)
            local diff = (h * 60 + m) - (u.hour * 60 + u.min) -- minutes
            if diff > 14 * 60 then diff = diff - 1440 elseif diff < -12 * 60 then diff = diff + 1440 end
            local off = math.floor(diff / 15 + 0.5) * 900 -- whole quarter hours
            if math.abs(off) <= MAX_OFFSET then
                T.isServer = true
                return off
            end
        end
    end
    T.isServer = false
    local l, u = date("*t", now), date("!*t", now)
    return Wall(l) - Wall(u)
end

-- seconds to add to time() to read the server's clock
function T.Offset()
    local now = GetTime and GetTime() or 0
    if not offset or now - checkedAt > 3600 then
        local ok, v = pcall(Compute)
        offset = ok and v or (offset or 0)
        checkedAt = now
    end
    return offset
end

function T.Day(t) return math.floor(((t or time()) + T.Offset()) / 86400) end
ns.Day = T.Day

-- time() when a server day starts
function T.DayStart(day) return (day or T.Day()) * 86400 - T.Offset() end

-- "Nov 17" (or another date() format) for a day number
function T.Label(day, fmt) return date("!" .. (fmt or "%b %d"), day * 86400) end

-- "14:05" server clock and "09:05" your clock
function T.ServerClock() return date("!%H:%M", time() + T.Offset()) end
function T.LocalClock() return date("%H:%M") end

-- seconds until the next server midnight
function T.UntilReset() return T.DayStart(T.Day() + 1) - time() end

-- "Server 14:05 · your time 09:05" (just one clock when they're the same)
function T.Clocks()
    local s, l = T.ServerClock(), T.LocalClock()
    if not T.isServer then return "Your time " .. l .. " (server time unknown)" end
    if s == l then return "Server time " .. s end
    return "Server " .. s .. " · your time " .. l
end

---------------------------------------------------------------------------
-- Repair: 0.15.0-0.15.2 filed days by the in-game calendar (year 1998 on Forever). Move that
-- data to the right days once: played time, money-making time, gold per day, price history and
-- staples' daily sales. Anything dated more than 10 years back is from that bug.
---------------------------------------------------------------------------
local function BadDayShift()
    if not (C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) then return nil end
    local ok, ct = pcall(C_DateAndTime.GetCurrentCalendarTime)
    if not (ok and type(ct) == "table" and ct.year and ct.month and ct.monthDay) then return nil end
    local calDay = DaysFromCivil(ct.year, ct.month, ct.monthDay)
    return T.Day() - calDay
end

local function Repair(db)
    if db.dayFix == 1 then return end
    local today = T.Day()
    local cutoff = today - 3650
    local shift = BadDayShift()
    local function fix(day) return (day < cutoff and shift) and (day + shift) or day end
    local function moveTable(t, merge)
        if type(t) ~= "table" then return end
        local bad = {}
        for day, v in pairs(t) do if type(day) == "number" and day < cutoff then bad[day] = v end end
        for day, v in pairs(bad) do
            t[day] = nil
            if shift then
                local nd = day + shift
                t[nd] = (t[nd] ~= nil) and merge(t[nd], v) or v
            end
        end
    end
    local function sum(a, b) return (tonumber(a) or 0) + (tonumber(b) or 0) end
    moveTable(db.played, sum)
    moveTable(db.workTime, function(a, b)
        if type(a) ~= "table" or type(b) ~= "table" then return a end
        for k, v in pairs(b) do a[k] = (a[k] or 0) + v end
        return a
    end)
    moveTable(db.goldDays, function(a, b) return b end)
    -- "day:a:b,day:a:b" strings: move bad days, one entry per day (the later one wins), sorted
    local function fixList(text, combine)
        local byDay, order = {}, {}
        for d, a, b in tostring(text or ""):gmatch("(%d+):([%d%.]+):(%d+)") do
            local nd = fix(tonumber(d))
            if nd >= cutoff then
                if not byDay[nd] then order[#order + 1] = nd; byDay[nd] = { a, b }
                else byDay[nd] = combine and combine(byDay[nd], { a, b }) or { a, b } end
            end
        end
        table.sort(order)
        local parts = {}
        for _, d in ipairs(order) do parts[#parts + 1] = d .. ":" .. byDay[d][1] .. ":" .. byDay[d][2] end
        return table.concat(parts, ",")
    end
    for _, items in pairs(db.history or {}) do
        for id, text in pairs(items) do items[id] = fixList(text) end
    end
    for _, items in pairs(db.salesDaily or {}) do
        for id, text in pairs(items) do
            items[id] = fixList(text, function(x, y)
                return { string.format("%.2f", tonumber(x[1]) + tonumber(y[1])), tostring(tonumber(x[2]) + tonumber(y[2])) }
            end)
        end
    end
    db.dayFix = 1
end
T.Repair = Repair

table.insert(ns.onLoad, function(db)
    offset = nil
    local ok, err = pcall(Repair, db)
    if not ok and ns.Debug then ns.Debug("day repair: " .. tostring(err)) end
end)
