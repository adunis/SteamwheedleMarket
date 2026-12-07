-- Dated companion observations. Calendar fields are exported in Europe/Rome,
-- so neither server time nor the player's computer timezone changes the view.
local _, ns = ...
local S = { days = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" } }
ns.SalesTiming = S

function S.Date(text)
    if not text or text == "" then return nil end
    local y, m, d = text:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if not y or y < 1970 or not m or m < 1 or m > 12 or not d then return nil, "Use YYYY-MM-DD dates." end
    local leap = y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)
    local lengths = {31, leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    if d < 1 or d > lengths[m] then return nil, "That calendar date does not exist." end
    return y * 10000 + m * 100 + d
end

function S.Prepare(timing, from, to)
    local slots = {}
    if not timing or timing.v ~= 1 or timing.zone ~= "Europe/Rome" then return slots end
    for i, text in ipairs(timing.slots or {}) do
        local parts = {}
        for day, weekday, hour, hours, share in text:gmatch("(%d+):(%d+):(%d+):([%d%.]+):([%d%.]+);") do
            day, weekday, hour, hours, share = tonumber(day), tonumber(weekday), tonumber(hour), tonumber(hours), tonumber(share)
            if weekday >= 1 and weekday <= 7 and hour < 24 and hours > 0 and share >= 0 and share <= 1
                and (not from or day >= from) and (not to or day <= to) then
                parts[#parts + 1] = { day=day, index=(weekday-1)*24+hour+1, hour=hour, weekday=weekday, hours=hours, share=share }
            end
        end
        slots[i] = parts
    end
    return slots
end

function S.Measure(text, slots, startHour, endHour, weekday)
    local cells, hourly = {}, {}
    for slot, units in (text or ""):gmatch("(%d+):([%d%.]+);") do
        units = tonumber(units)
        for _, p in ipairs(slots[tonumber(slot)] or {}) do
            local c = cells[p.index]
            if not c then c={hours=0,units=0,dates={}}; cells[p.index]=c end
            c.hours=c.hours+p.hours; c.units=c.units+units*p.share; c.dates[p.day]=true
            if not weekday or weekday == p.weekday then
                local h=hourly[p.hour] or {hours=0,units=0}; hourly[p.hour]=h
                h.hours=h.hours+p.hours; h.units=h.units+units*p.share
            end
        end
    end
    for _, c in pairs(cells) do
        c.rate=c.units/c.hours; c.dateCount=0
        for _ in pairs(c.dates) do c.dateCount=c.dateCount+1 end
    end
    local length=(endHour-startHour)%24
    if length==0 then length=24 end
    local covered, sum, watched=0,0,0
    for offset=0,length-1 do
        local h=hourly[(startHour+offset)%24]
        if h then
            watched=watched+h.hours
            if h.hours>=0.5 then covered=covered+1; sum=sum+h.units/h.hours end
        end
    end
    local best
    for i=1,168 do
        local hours, units, repeated, valid=0,0,true,true
        for j=0,2 do
            local c=cells[(i+j-1)%168+1]
            if not c or c.hours<1 then valid=false; break end
            hours=hours+c.hours; units=units+c.units; repeated=repeated and c.dateCount>=2
        end
        if valid and units>0 and (not best or units/hours>best.rate) then
            best={index=i,rate=units/hours,repeated=repeated}
        end
    end
    return {cells=cells,rate=covered==length and sum/length or nil,hours=watched,covered=covered,length=length,best=best}
end

function S.Peak(best)
    if not best then return "No supported 3-hour peak yet" end
    local i=best.index-1
    local finish=(i+3)%168
    return string.format("%s %02d:00 - %s %02d:00 (%.2f units/h)%s", S.days[math.floor(i/24)+1], i%24,
        S.days[math.floor(finish/24)+1],finish%24,best.rate,best.repeated and "" or " - early evidence")
end
