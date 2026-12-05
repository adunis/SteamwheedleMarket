-- GoldCraftForever: what you spend at each auction house visit, and gold on its way by mail.
--   Spending: money that leaves while an auction house is open (buyouts and deposits), checked
--   against Settings > Selling > "Spend at most per auction house visit". It warns at 80% and at
--   the limit; it never blocks the game's own buttons.
--   Gold on its way: "A buyer has been found for your auction of X" means the gold arrives by mail
--   about an hour later. Kept in db.pendingSales until the ledger sees that sale's mail (or 3 hours).
local _, ns = ...

local SW = {}
ns.SpendWatch = SW

local MAIL_DELAY = 3600

---------------------------------------------------------------------------
-- Spending per visit
---------------------------------------------------------------------------
local visit -- { start, low, warned80, warned100 }
function SW.Spent()
    if not visit then return 0 end
    return math.max(0, visit.start - visit.low)
end
function SW.Cap() local c = ns.db.settings.ahSpendCap; return (c and c > 0) and c or nil end

local function Check()
    if not visit then return end
    local m = GetMoney()
    -- money that comes in at the auction house (rare: a cancelled bid) doesn't refill the cap
    if m < visit.low then visit.low = m end
    local cap, spent = SW.Cap(), SW.Spent()
    if not cap then return end
    if spent >= cap and not visit.warned100 then
        visit.warned100 = true
        ns.Print("|cffff5b4b" .. string.format(ns.Tr("Spending limit reached: you've spent %s of %s at this auction house visit."), ns.MoneyShort(spent, true), ns.MoneyShort(cap, true)) .. "|r")
        if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
    elseif spent >= cap * 0.8 and not visit.warned80 then
        visit.warned80 = true
        ns.Print("|cffff9933" .. string.format(ns.Tr("You've spent %s of your %s limit at this auction house visit."), ns.MoneyShort(spent, true), ns.MoneyShort(cap, true)) .. "|r")
    end
    ns.Fire("SPEND_UPDATED")
end

-- "Spent 1g 20s of 5g this visit" (nil when there's no limit)
function SW.Text()
    local cap = SW.Cap()
    if not (cap and visit) then return nil end
    local spent = SW.Spent()
    local color = spent >= cap and "|cffff5b4b" or spent >= cap * 0.8 and "|cffff9933" or "|cff4cd137"
    return color .. string.format(ns.Tr("Spent %s of %s this visit"), ns.MoneyShort(spent, true), ns.MoneyShort(cap, true)) .. "|r"
end

ns.On("AUCTION_HOUSE_SHOW", function() local m = GetMoney(); visit = { start = m, low = m } end)
ns.On("AUCTION_HOUSE_CLOSED", function() visit = nil end)
ns.On("PLAYER_MONEY", function() if visit then ns.SafeCall("spend watch", Check) end end)

---------------------------------------------------------------------------
-- Gold on its way
---------------------------------------------------------------------------
local soldPattern
local function SoldPattern()
    if not soldPattern then
        local fmt = ERR_AUCTION_SOLD_S
        if type(fmt) == "string" then soldPattern = "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$" end
    end
    return soldPattern
end

local function List()
    local key = ns.CharKey()
    ns.db.pendingSales = ns.db.pendingSales or {}
    ns.db.pendingSales[key] = ns.db.pendingSales[key] or {}
    return ns.db.pendingSales[key]
end

function SW.NoteSale(item)
    local list = List()
    list[#list + 1] = { t = time(), item = item }
    ns.Fire("PENDING_SALES_UPDATED")
end

-- { count, firstIn (seconds until the first arrives, 0 = should be there) } or nil
function SW.Pending()
    local list = List()
    local now = time()
    for i = #list, 1, -1 do if now - list[i].t > 3 * 3600 then table.remove(list, i) end end
    if #list == 0 then return nil end
    local first = math.huge
    for _, e in ipairs(list) do first = math.min(first, e.t + MAIL_DELAY - now) end
    return { count = #list, firstIn = math.max(0, first), items = list }
end

function SW.PendingText()
    local p = SW.Pending()
    if not p then return nil end
    if p.firstIn <= 0 then return string.format(ns.Tr("%d sales: gold should be in your mailbox"), p.count) end
    return string.format(ns.Tr("%d sales: first gold arrives in about %d min"), p.count, math.ceil(p.firstIn / 60))
end

ns.On("CHAT_MSG_SYSTEM", function(msg)
    -- LOCAL MODIFICATION: in combat the game can hand addons a "secret" message they may not read
    if issecretvalue and issecretvalue(msg) then return end
    local pat = SoldPattern()
    local item = pat and type(msg) == "string" and msg:match(pat)
    if item then SW.NoteSale((item:gsub("%s*%(%d+%)$", ""))) end
end)
-- the ledger has read that sale's mail: it has arrived
ns.Listen("LEDGER_UPDATED", function()
    local list = List()
    if #list == 0 then return end
    local cutoff = time() - 4 * 3600
    for _, e in ipairs(ns.db.ledger.entries) do
        if e.kind == "sold" and e.t > cutoff then
            for i = #list, 1, -1 do
                if list[i].item == e.item and e.t >= list[i].t then table.remove(list, i); break end
            end
        end
    end
    ns.Fire("PENDING_SALES_UPDATED")
end)
