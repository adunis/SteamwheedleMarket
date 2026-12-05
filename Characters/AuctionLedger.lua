-- GoldCraftForever: auction ledger and gold across characters
--
-- Reads auction mail when you open your mailbox (you don't have to take anything):
--   sold     "Auction successful" invoice: what you received after the cut
--   bought   "Auction won" invoice: what you paid
--   expired  "Auction expired" / "Auction cancelled": the item came back (deposit lost)
-- Vendor sales and purchases are added by Characters/VendorLedger.lua (kinds "vsold", "vbought").
-- Mail has no ID, so each letter is recognised by its contents plus when it expires,
-- which stays the same every time you open the mailbox.
-- db.ledger.entries = { { t, kind, item, qty, money, char }, ... } (newest last, max 3000)
--
-- Gold: each character's money is saved when it changes; db.goldDays[day] keeps the account
-- total per day so the Ledger tab can show the change over 7 and 30 days.
local _, ns = ...

local L = {}
ns.Ledger = L

local MAX_ENTRIES = 3000

local function SubjectPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    return "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end

-- LOCAL MODIFICATION (2026-12-05): sent = when the letter was sent, i.e. when the auction sold
-- or came back (auction mail stays 30 days, so it's worked out from the days it has left).
-- Market/SellTime.lua uses it to time your own sales.
local MAIL_DAYS = 30
local function Add(kind, item, qty, money, key, sent)
    local led = ns.db.ledger
    if led.seen[key] then return false end
    led.seen[key] = time()
    led.entries[#led.entries + 1] = { t = time(), kind = kind, item = item, qty = qty or 1, money = money or 0, char = UnitName("player"), sent = sent }
    while #led.entries > MAX_ENTRIES do table.remove(led.entries, 1) end
    return true
end

local function ReadMail()
    if type(GetInboxNumItems) ~= "function" then return end
    local expired = SubjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT)
    local removed = SubjectPattern(AUCTION_REMOVED_MAIL_SUBJECT)
    local added = 0
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
        if subject and daysLeft then
            local expiresHour = math.floor((time() + daysLeft * 86400) / 3600)
            local key = (subject or "") .. "|" .. (money or 0) .. "|" .. expiresHour
            local sent = math.min(time(), math.floor(time() + (daysLeft - MAIL_DAYS) * 86400 + 0.5))
            local invoiceType, itemName, _, bid, _, _, consignment, _, _, _, count
            if type(GetInboxInvoiceInfo) == "function" then
                invoiceType, itemName, _, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(i)
            end
            if invoiceType == "seller" and itemName then
                if Add("sold", itemName, count, (bid or 0) - (consignment or 0), key, sent) then added = added + 1 end
            elseif invoiceType == "buyer" and itemName then
                if Add("bought", itemName, count, bid or 0, key, sent) then added = added + 1 end
            else
                local item = (expired and subject:match(expired)) or (removed and subject:match(removed))
                if item then
                    local qty = tonumber(item:match("%((%d+)%)$")) or 1
                    item = item:gsub("%s*%(%d+%)$", "")
                    if Add("expired", item, qty, 0, key, sent) then added = added + 1 end
                end
            end
        end
    end
    -- forget recognised letters older than 31 days (mail can't be older)
    local cutoff = time() - 31 * 86400
    for k, t in pairs(ns.db.ledger.seen) do if t < cutoff then ns.db.ledger.seen[k] = nil end end
    if added > 0 then ns.Fire("LEDGER_UPDATED") end
end
ns.On("MAIL_INBOX_UPDATE", function() C_Timer.After(0.2, ReadMail) end)

-- Per-item: { sold, expired, bought, income, spent } by item name
function L.ItemStatsByName(name)
    local st = { sold = 0, expired = 0, bought = 0, income = 0, spent = 0 }
    for _, e in ipairs(ns.db.ledger.entries) do
        if e.item == name then
            if e.kind == "sold" then st.sold, st.income = st.sold + 1, st.income + e.money
            elseif e.kind == "expired" then st.expired = st.expired + 1
            elseif e.kind == "bought" then st.bought, st.spent = st.bought + 1, st.spent + e.money end
        end
    end
    return st
end

-- Your own auction sales of one item, by day: { [day] = { units, money } }. The money is what
-- reached your mailbox (after the auction house cut), on the day you collected it.
function L.DailySales(itemID)
    local name = ns.ItemName(itemID)
    local out = {}
    if not name then return out end
    for _, e in ipairs(ns.db.ledger.entries) do
        if e.kind == "sold" and e.item == name then
            local d = ns.Day(e.t)
            local b = out[d]
            if not b then b = { units = 0, money = 0 }; out[d] = b end
            b.units, b.money = b.units + (e.qty or 1), b.money + (e.money or 0)
        end
    end
    return out
end

function L.ItemStats(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    return name and L.ItemStatsByName(name)
end

-- Totals since a time
function L.Summary(since)
    local s = { income = 0, spent = 0, sold = 0, bought = 0, expired = 0, vIncome = 0, vSpent = 0, vSold = 0, vBought = 0 }
    for _, e in ipairs(ns.db.ledger.entries) do
        if e.t >= since then
            if e.kind == "sold" then s.income, s.sold = s.income + e.money, s.sold + 1
            elseif e.kind == "bought" then s.spent, s.bought = s.spent + e.money, s.bought + 1
            elseif e.kind == "expired" then s.expired = s.expired + 1
            elseif e.kind == "vsold" then s.vIncome, s.vSold = s.vIncome + e.money, s.vSold + 1
            elseif e.kind == "vbought" then s.vSpent, s.vBought = s.vSpent + e.money, s.vBought + 1 end
        end
    end
    s.net = s.income - s.spent + s.vIncome - s.vSpent
    return s
end

-- Items you've traded most, with their sell rate: { { name, sold, expired, income, rate }, ... }
function L.TopItems()
    local by = {}
    for _, e in ipairs(ns.db.ledger.entries) do
        local st = by[e.item] or { name = e.item, sold = 0, expired = 0, bought = 0, income = 0, spent = 0 }
        if e.kind == "sold" then st.sold, st.income = st.sold + 1, st.income + e.money
        elseif e.kind == "expired" then st.expired = st.expired + 1
        elseif e.kind == "bought" then st.bought, st.spent = st.bought + 1, st.spent + e.money
        elseif e.kind == "vsold" then st.vsold, st.income = (st.vsold or 0) + e.qty, st.income + e.money
        elseif e.kind == "vbought" then st.spent = st.spent + e.money end
        by[e.item] = st
    end
    local list = {}
    for _, st in pairs(by) do
        local tries = st.sold + st.expired
        st.rate = tries > 0 and st.sold / tries or nil
        list[#list + 1] = st
    end
    table.sort(list, function(a, b) return (a.income - a.spent) > (b.income - b.spent) end)
    return list
end

---------------------------------------------------------------------------
-- Gold
---------------------------------------------------------------------------
local function SaveGold()
    if type(GetMoney) ~= "function" then return end
    local key = ns.CharKey()
    local inv = ns.db.inventory[key]
    ns.db.gold[key] = { money = GetMoney(), t = time(), name = (inv and inv.name) or UnitName("player") }
    local total = 0
    local suffix = "-" .. ns.Region()
    for k, g in pairs(ns.db.gold) do if k:sub(-#suffix) == suffix then total = total + g.money end end
    local day = ns.Day()
    ns.db.goldDays[day] = total
    for d in pairs(ns.db.goldDays) do if d < day - 60 then ns.db.goldDays[d] = nil end end
    ns.Fire("GOLD_UPDATED")
end
ns.On("PLAYER_MONEY", SaveGold)
table.insert(ns.onLoad, function() C_Timer.After(2, SaveGold) end)

-- account total now, and the change since `days` days ago (nil if no record that old)
function L.Gold(days)
    local today = ns.Day()
    local now = ns.db.goldDays[today]
    local past
    for d = today - days, today - days - 7, -1 do
        if ns.db.goldDays[d] then past = ns.db.goldDays[d]; break end
    end
    return now, (now and past) and (now - past) or nil
end

-- { { name, money, t }, ... } richest first
function L.Characters()
    local list = {}
    local suffix = "-" .. ns.Region()
    for k, g in pairs(ns.db.gold) do if k:sub(-#suffix) == suffix then list[#list + 1] = g end end
    table.sort(list, function(a, b) return a.money > b.money end)
    return list
end

---------------------------------------------------------------------------
-- What your time is worth: ledger net income (auction + vendor, sales minus purchases) per
-- MONEY-MAKING hour (gathering, crafting, trading: Characters/WorkTime.lua) over the last 7 days.
-- Dungeons, questing and AFK time don't count. Settings can override it with a fixed amount.
---------------------------------------------------------------------------
L.MIN_WORK = 2 * 3600 -- need at least two money-making hours in the window

-- copper per hour (or nil), and where it came from: "setting" / "ledger"
function L.TimeValue()
    local fixed = ns.db.settings.timeValue
    if fixed and fixed > 0 then return fixed, "setting" end
    local work = ns.WorkTime and ns.WorkTime.Seconds(7) or 0
    if work < L.MIN_WORK then
        return nil, string.format("%.1f of 2 money-making hours recorded so far", work / 3600)
    end
    local s = L.Summary(time() - 7 * 86400)
    if s.net <= 0 then return nil, "no net earnings in the last 7 days" end
    return s.net / work * 3600, "ledger"
end
