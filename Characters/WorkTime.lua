-- GoldCraftForever: money-making time — the hours that actually earn gold
--
-- Your "time value" (what an hour of yours is worth, used to decide buy vs gather) is your net
-- earnings divided by these hours, not by all the time you played. Dungeons, questing and AFK
-- time earn no auction/vendor gold, so counting them would make your time look cheap.
--   g  gathering   focused gathering sessions (added by Characters/GatheringRates.lua)
--   c  crafting    while you're crafting (from starting a recipe until 20 s after the last one)
--   t  trading     auction house, mailbox or a merchant window open
-- db.workTime[day] = { g = seconds, c = seconds, t = seconds }
local _, ns = ...

local WT = {}
ns.WorkTime = WT

local STEP = 5
local CRAFT_TAIL = 20
local openWindows = {}   -- auction / mail / merchant -> true
local craftingUntil = 0

local function Today() return ns.Day() end

function WT.Add(kind, secs)
    if not ns.db then return end
    ns.db.workTime = ns.db.workTime or {}
    local d = Today()
    local day = ns.db.workTime[d] or { g = 0, c = 0, t = 0 }
    ns.db.workTime[d] = day
    day[kind] = (day[kind] or 0) + secs
end

local function OpenWindow(name) return function() openWindows[name] = true end end
local function CloseWindow(name) return function() openWindows[name] = nil end end
ns.On("AUCTION_HOUSE_SHOW", OpenWindow("auction"));  ns.On("AUCTION_HOUSE_CLOSED", CloseWindow("auction"))
ns.On("MAIL_SHOW", OpenWindow("mail"));              ns.On("MAIL_CLOSED", CloseWindow("mail"))
ns.On("MERCHANT_SHOW", OpenWindow("merchant"));      ns.On("MERCHANT_CLOSED", CloseWindow("merchant"))

local function Craft(unit, _, spellID)
    if unit == "player" and spellID and ns.GetRecipe(spellID) then craftingUntil = GetTime() + CRAFT_TAIL end
end
ns.On("UNIT_SPELLCAST_START", Craft)
ns.On("UNIT_SPELLCAST_SUCCEEDED", Craft)

table.insert(ns.onLoad, function(db)
    db.workTime = db.workTime or {}
    for day in pairs(db.workTime) do if day < Today() - 60 then db.workTime[day] = nil end end
    C_Timer.NewTicker(STEP, function()
        if UnitIsAFK and UnitIsAFK("player") then return end
        if next(openWindows) then WT.Add("t", STEP)
        elseif GetTime() < craftingUntil then WT.Add("c", STEP) end
    end)
end)

-- seconds in the last `days` days: total, and { g, c, t }
function WT.Seconds(days)
    local d, total, parts = Today(), 0, { g = 0, c = 0, t = 0 }
    for day, rec in pairs(ns.db.workTime or {}) do
        if day > d - days then
            for k, v in pairs(rec) do parts[k] = (parts[k] or 0) + v; total = total + v end
        end
    end
    return total, parts
end
