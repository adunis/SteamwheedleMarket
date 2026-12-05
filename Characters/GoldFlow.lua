-- GoldCraftForever: where your gold goes — every change in a character's gold, with its cause
--
-- Each time a character's gold changes (PLAYER_MONEY), the difference is filed under what you
-- were doing at that moment:
--   flight (route), repair, training (what you learned), postage, gold mailed to or from
--   someone, cash on delivery, auction deposits (item), looted gold (zone), quest rewards
--   (quest), trades (who, what changed hands), guild bank, barber, or "other" when nothing
--   explains it, so the totals always add up.
-- Auction sales and purchases, and vendor sales and purchases, are NOT filed here: the ledger
-- already records them per item (AuctionLedger.lua, VendorLedger.lua), and F.Summary() adds
-- them in from there, so nothing is counted twice.
-- Gold moved between your own characters (mail or trade) is kept as "transfer" and left out
-- of income and spending.
--
-- Trades and gold mailed to other players can be tagged: sale, purchase, tip / service, gift,
-- loan or loan repaid. Loans add up per person: F.Loans().
--
-- db.flow = { { t, c = character, d = gold change (copper, + in / - out), k = cause,
--               x = detail, p = other player, tag, gave = "items", got = "items" }, ... }
local _, ns = ...

local F = {}
ns.GoldFlow = F

local KEEP_DAYS, KEEP_MAX = 180, 6000
local WINDOW = 3 -- seconds a remembered action explains a gold change

F.CAUSES = {
    -- market (from the ledger)
    ahsale   = { label = "Auction sales",          market = true },
    ahbuy    = { label = "Auction purchases",      market = true },
    vsale    = { label = "Vendor sales",           market = true },
    vbuy     = { label = "Vendor purchases",       market = true },
    -- everything else (from gold changes)
    deposit  = { label = "Auction deposits" },
    flight   = { label = "Flights" },
    repair   = { label = "Repairs" },
    train    = { label = "Training" },
    postage  = { label = "Postage" },
    mailout  = { label = "Gold mailed to others",  taggable = true },
    mailin   = { label = "Gold mailed to you",     taggable = true },
    cod      = { label = "Cash on delivery" },
    loot     = { label = "Looted gold" },
    quest    = { label = "Quest rewards" },
    trade    = { label = "Trades",                 taggable = true },
    guild    = { label = "Guild bank" },
    barber   = { label = "Barber" },
    other    = { label = "Other" },
    transfer = { label = "Between your characters", transfer = true },
}
F.ORDER = { "ahsale", "ahbuy", "vsale", "vbuy", "deposit", "trade", "mailin", "mailout", "cod", "loot", "quest",
            "flight", "repair", "train", "postage", "guild", "barber", "other", "transfer" }
F.TAGS = {
    { key = "sale",     label = "Sale" },
    { key = "purchase", label = "Purchase" },
    { key = "tip",      label = "Tip / service (summon, portal, crafting)" },
    { key = "gift",     label = "Gift" },
    { key = "loan",     label = "Loan" },
    { key = "repaid",   label = "Loan repaid" },
}
F.TAG_LABEL = {}
for _, t in ipairs(F.TAGS) do F.TAG_LABEL[t.key] = t.label end

local function DB() ns.db.flow = ns.db.flow or {}; return ns.db.flow end
local function Money() return type(GetMoney) == "function" and GetMoney() or 0 end
local function Now() return GetTime and GetTime() or 0 end

-- is this name one of your own characters?
function F.IsMine(name)
    if not name or name == "" then return false end
    name = name:gsub("%-.*", "")
    for _, inv in pairs(ns.db.inventory or {}) do if inv.name == name then return true end end
    -- LOCAL MODIFICATION: characters whose gold was seen count too (db.gold)
    for _, g in pairs(ns.db.gold or {}) do if g.name == name then return true end end
    return name == UnitName("player")
end

local function Record(e)
    local list = DB()
    e.t = e.t or time()
    e.c = e.c or UnitName("player")
    list[#list + 1] = e
    while #list > KEEP_MAX do table.remove(list, 1) end
    ns.Fire("FLOW_UPDATED")
    return e
end
F.Record = Record

---------------------------------------------------------------------------
-- What you're doing right now
---------------------------------------------------------------------------
local open = {}          -- merchant, auction, mail, trainer, guild, barber, loot, taxi
local recent = nil       -- { cause, detail, partner, at, money (expected), skip }
local function Remember(r) r.at = Now(); recent = r end
local function Recent() if recent and Now() - recent.at <= WINDOW then return recent end end

local function Flag(openEv, closeEv, key)
    ns.On(openEv, function() open[key] = true end)
    ns.On(closeEv, function() open[key] = nil end)
end
Flag("MERCHANT_SHOW", "MERCHANT_CLOSED", "merchant")
Flag("AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "auction")
Flag("MAIL_SHOW", "MAIL_CLOSED", "mail")
Flag("TRAINER_SHOW", "TRAINER_CLOSED", "trainer")
Flag("GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "guild")
Flag("BARBER_SHOP_OPEN", "BARBER_SHOP_CLOSE", "barber")
Flag("LOOT_OPENED", "LOOT_CLOSED", "loot")
Flag("TAXIMAP_OPENED", "TAXIMAP_CLOSED", "taxi")
Flag("QUEST_COMPLETE", "QUEST_FINISHED", "quest")
do
    local PIT = Enum and Enum.PlayerInteractionType
    local map = {}
    if PIT then
        if PIT.GuildBanker then map[PIT.GuildBanker] = "guild" end
        if PIT.Barber then map[PIT.Barber] = "barber" end
    end
    ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if map[kind] then open[map[kind]] = true end end)
    ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if map[kind] then open[map[kind]] = nil end end)
end

local function Hook(name, fn)
    if type(_G[name]) == "function" then hooksecurefunc(name, ns.Safe("gold flow " .. name, fn)) end
end
local function HookIn(tbl, name, fn)
    if type(tbl) == "table" and type(tbl[name]) == "function" then hooksecurefunc(tbl, name, ns.Safe("gold flow " .. name, fn)) end
end

-- flights: "Stormwind to Sentinel Hill"
Hook("TakeTaxiNode", function(slot)
    local from
    for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
        if TaxiNodeGetType and TaxiNodeGetType(i) == "CURRENT" then from = TaxiNodeName(i) end
    end
    local to = TaxiNodeName and TaxiNodeName(slot)
    local short = function(n) return n and (n:gsub(",.*", "")) or "?" end
    Remember({ cause = "flight", detail = short(from) .. " to " .. short(to) })
end)

-- repairs (a guild-paid repair doesn't touch your gold, so nothing is recorded)
Hook("RepairAllItems", function() Remember({ cause = "repair", detail = "Repair all" }) end)

-- vendor purchases and buybacks are in the ledger already: just mark them so they're skipped
Hook("BuyMerchantItem", function() Remember({ cause = "vbuy", skip = true }) end)
Hook("BuybackItem", function() Remember({ cause = "vbuy", skip = true }) end)

-- training
Hook("BuyTrainerService", function(index)
    local name = GetTrainerServiceInfo and GetTrainerServiceInfo(index)
    Remember({ cause = "train", detail = name or "Training" })
end)

-- mail sent: gold attached goes to that player, the rest is postage
Hook("SendMail", function(to)
    local attached = GetSendMailMoney and GetSendMailMoney() or 0
    Remember({ cause = "mailsend", partner = to, money = attached })
end)

-- mail taken: auction mail is the ledger's; gold from players is mail in; C.O.D. is a cost
local function MailTake(index, takingItem)
    if not GetInboxHeaderInfo then return end
    local _, _, sender, subject, money, cod = GetInboxHeaderInfo(index)
    local invoice = GetInboxInvoiceInfo and GetInboxInvoiceInfo(index)
    if invoice or (sender and sender:find("Auction House")) then Remember({ cause = "ahmail", skip = true }); return end
    if takingItem and cod and cod > 0 then Remember({ cause = "cod", partner = sender, detail = subject }); return end
    if money and money > 0 then Remember({ cause = "mailin", partner = sender, detail = subject }) end
end
Hook("TakeInboxMoney", function(i) MailTake(i, false) end)
Hook("TakeInboxItem", function(i) MailTake(i, true) end)
Hook("AutoLootMailItem", function(i) MailTake(i, false) end)

-- auction house: purchases are the ledger's (they arrive by mail); posting costs a deposit
if C_AuctionHouse then
    for _, fn in ipairs({ "PlaceBid", "ConfirmCommoditiesPurchase", "StartCommoditiesPurchase" }) do
        HookIn(C_AuctionHouse, fn, function() Remember({ cause = "ahbuy", skip = true }) end)
    end
    local function Posted(location)
        local id = location and C_Item and C_Item.GetItemID and C_Item.DoesItemExist and C_Item.DoesItemExist(location) and C_Item.GetItemID(location)
        Remember({ cause = "deposit", detail = id and ns.ItemName(id) or "Listing" })
    end
    HookIn(C_AuctionHouse, "PostItem", Posted)
    HookIn(C_AuctionHouse, "PostCommodity", Posted)
end

-- quests
ns.On("QUEST_TURNED_IN", function(questID)
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
    Remember({ cause = "quest", detail = title or ("Quest " .. tostring(questID)) })
end)

-- looted gold ("You loot 12 Copper", "Your share of the loot is...")
ns.On("CHAT_MSG_MONEY", function() Remember({ cause = "loot", detail = GetRealZoneText and GetRealZoneText() or "?" }) end)

---------------------------------------------------------------------------
-- Trades: who, how much each way, and the items
---------------------------------------------------------------------------
local trade -- { partner, myMoney, theirMoney, gave = {}, got = {} }
local function ItemsText(list)
    local parts = {}
    for _, it in ipairs(list) do parts[#parts + 1] = (it.n > 1 and (it.n .. "x ") or "") .. it.name end
    return #parts > 0 and table.concat(parts, ", ") or nil
end
local function Snapshot()
    if not trade then return end
    trade.myMoney = GetPlayerTradeMoney and GetPlayerTradeMoney() or 0
    trade.theirMoney = GetTargetTradeMoney and GetTargetTradeMoney() or 0
    trade.gave, trade.got = {}, {}
    for i = 1, (MAX_TRADABLE_ITEMS or 6) do
        local name, _, n = GetTradePlayerItemInfo and GetTradePlayerItemInfo(i)
        if name then trade.gave[#trade.gave + 1] = { name = name, n = n or 1 } end
        local tname, _, tn = GetTradeTargetItemInfo and GetTradeTargetItemInfo(i)
        if tname then trade.got[#trade.got + 1] = { name = tname, n = tn or 1 } end
    end
end
ns.On("TRADE_SHOW", function()
    local who = UnitName("NPC") or (TradeFrameRecipientNameText and TradeFrameRecipientNameText:GetText()) or "?"
    trade = { partner = who, myMoney = 0, theirMoney = 0, gave = {}, got = {} }
end)
for _, ev in ipairs({ "TRADE_MONEY_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE" }) do
    ns.On(ev, Snapshot)
end
-- a finished trade: the gold change that follows is this trade
ns.On("UI_INFO_MESSAGE", function(_, msg)
    if trade and msg and ERR_TRADE_COMPLETE and msg == ERR_TRADE_COMPLETE then
        local t = trade
        local d = (t.theirMoney or 0) - (t.myMoney or 0)
        if (t.myMoney or 0) > 0 or (t.theirMoney or 0) > 0 then
            local mine = F.IsMine(t.partner)
            local tag
            if not mine then
                if d > 0 then tag = (#t.gave > 0) and "sale" or "tip" else tag = (#t.got > 0) and "purchase" or "tip" end
            end
            Record({ d = d, k = mine and "transfer" or "trade", p = t.partner, tag = tag, gave = ItemsText(t.gave), got = ItemsText(t.got),
                     x = (t.myMoney > 0 and t.theirMoney > 0) and "both sides paid" or nil })
            Remember({ cause = "trade", skip = true })
        end
        trade = nil
    end
end)
ns.On("TRADE_CLOSED", function() C_Timer.After(1, function() trade = nil end) end)

---------------------------------------------------------------------------
-- Every gold change
---------------------------------------------------------------------------
local last
local function OnMoney()
    local now = Money()
    if not last then last = now; return end
    local d = now - last
    last = now
    if d == 0 then return end
    if trade then return end -- a trade in progress is recorded when it completes
    local r = Recent()
    if r and r.skip then return end
    if r and r.cause == "mailsend" then
        local sent = math.min(r.money or 0, -d)
        if sent > 0 then
            Record({ d = -sent, k = F.IsMine(r.partner) and "transfer" or "mailout", p = r.partner, tag = (not F.IsMine(r.partner)) and "gift" or nil })
        end
        local postage = -d - sent
        if postage > 0 then Record({ d = -postage, k = "postage", p = r.partner }) end
        recent = nil
        return
    end
    if r then
        local cause = r.cause
        if cause == "mailin" and F.IsMine(r.partner) then cause = "transfer" end
        Record({ d = d, k = cause, x = r.detail, p = r.partner, tag = (cause == "mailin") and "gift" or nil })
        recent = nil
        return
    end
    -- nothing remembered: decide by what's open
    if open.merchant then
        -- gold up at a vendor is a sale, down is a purchase: both in the ledger. Down while
        -- repairing one item at a time is a repair.
        if d < 0 and InRepairMode and InRepairMode() then Record({ d = d, k = "repair", x = "Single item" }) end
        return
    end
    if open.auction then
        if d < 0 then Record({ d = d, k = "deposit", x = "Listing" }) end
        return
    end
    if open.mail then return end -- auction mail (ledger) or mail already handled
    if open.guild then Record({ d = d, k = "guild" }); return end
    if open.barber then Record({ d = d, k = "barber" }); return end
    if open.trainer and d < 0 then Record({ d = d, k = "train" }); return end
    if open.quest and d > 0 then Record({ d = d, k = "quest", x = GetTitleText and GetTitleText() or nil }); return end
    if open.loot and d > 0 then Record({ d = d, k = "loot", x = GetRealZoneText and GetRealZoneText() or nil }); return end
    if open.taxi and d < 0 then Record({ d = d, k = "flight" }); return end
    Record({ d = d, k = "other", x = GetRealZoneText and GetRealZoneText() or nil })
end
ns.On("PLAYER_MONEY", OnMoney)
-- start counting from what you have when you enter the world (never record logging in as income)
ns.On("PLAYER_ENTERING_WORLD", function() last = Money() end)

table.insert(ns.onLoad, function(db)
    db.flow = db.flow or {}
    -- forget anything older than KEEP_DAYS
    local cutoff = time() - KEEP_DAYS * 86400
    local keep = {}
    for _, e in ipairs(db.flow) do if e.t >= cutoff then keep[#keep + 1] = e end end
    db.flow = keep
    C_Timer.After(1, function() last = Money() end)
end)

---------------------------------------------------------------------------
-- Reading it back
---------------------------------------------------------------------------
local LEDGER_CAUSE = { sold = "ahsale", bought = "ahbuy", vsold = "vsale", vbought = "vbuy" }

-- days = number of days back (today included), or nil for everything kept
-- returns { [cause] = { cause, label, count, gin, gout, net, details = { [detail] = { label, count, gin, gout, entries = {} } } } },
--         totals { gin, gout, net }  (transfers left out of the totals)
function F.Summary(days)
    local since = days and ns.Time.DayStart(ns.Day() - days + 1) or 0
    local out, tot = {}, { gin = 0, gout = 0, net = 0 }
    local function Add(cause, d, detailKey, detailLabel, entry, count)
        local c = out[cause]
        if not c then
            c = { cause = cause, label = F.CAUSES[cause].label, count = 0, gin = 0, gout = 0, net = 0, details = {} }
            out[cause] = c
        end
        count = count or 1
        c.count = c.count + count
        if d >= 0 then c.gin = c.gin + d else c.gout = c.gout - d end
        c.net = c.net + d
        if detailKey then
            local x = c.details[detailKey]
            if not x then x = { label = detailLabel or detailKey, count = 0, gin = 0, gout = 0, entries = {} }; c.details[detailKey] = x end
            x.count = x.count + count
            if d >= 0 then x.gin = x.gin + d else x.gout = x.gout - d end
            if entry then x.entries[#x.entries + 1] = entry end
        end
        if not F.CAUSES[cause].transfer then
            if d >= 0 then tot.gin = tot.gin + d else tot.gout = tot.gout - d end
            tot.net = tot.net + d
        end
    end
    -- market, from the ledger
    for _, e in ipairs(ns.db.ledger.entries) do
        local cause = LEDGER_CAUSE[e.kind]
        if cause and e.t >= since then
            local d = (e.kind == "sold" or e.kind == "vsold") and e.money or -e.money
            Add(cause, d, e.item, e.item, nil, 1)
        end
    end
    -- everything else
    -- LOCAL MODIFICATION (2026-12-03): gold mailed or traded to one of your own characters counts
    -- as moved between them, also when it was sent before that character was known (a new
    -- banker): decided again here with today's list of your characters
    local mineCache = {}
    local function Mine(p)
        if not p then return false end
        if mineCache[p] == nil then mineCache[p] = F.IsMine(p) end
        return mineCache[p]
    end
    for _, e in ipairs(DB()) do
        if (e.k == "mailout" or e.k == "mailin" or e.k == "trade") and Mine(e.p) then
            e.k, e.tag = "transfer", nil
        end
        if e.t >= since and F.CAUSES[e.k] then
            local key, label
            if e.k == "trade" or e.k == "mailin" or e.k == "mailout" or e.k == "transfer" or e.k == "cod" then
                key = tostring(e) -- one row per trade or letter, so each can be tagged
                label = (e.p or "?")
            elseif e.k == "postage" then
                key, label = nil, nil
            else
                key, label = e.x or "?", e.x or "?"
            end
            Add(e.k, e.d, key, label, e)
        end
    end
    return out, tot
end

-- causes in display order, only those with something in them
function F.Ordered(summary)
    local list = {}
    for _, k in ipairs(F.ORDER) do if summary[k] then list[#list + 1] = summary[k] end end
    return list
end

-- set a trade's or letter's tag ("loan", "tip"...)
function F.SetTag(entry, tag)
    entry.tag = tag
    ns.Fire("FLOW_UPDATED")
end

-- loans per person: positive = they owe you, negative = you owe them
-- { { partner, balance, lent, borrowed, repaidToYou, repaidByYou } }
function F.Loans()
    local by = {}
    for _, e in ipairs(DB()) do
        if (e.tag == "loan" or e.tag == "repaid") and e.p then
            local p = by[e.p] or { partner = e.p, balance = 0 }
            by[e.p] = p
            p.balance = p.balance - e.d -- you paid out: they owe you more
        end
    end
    local out = {}
    for _, p in pairs(by) do if p.balance ~= 0 then out[#out + 1] = p end end
    table.sort(out, function(a, b)
        if math.abs(a.balance) ~= math.abs(b.balance) then return math.abs(a.balance) > math.abs(b.balance) end
        return a.partner < b.partner
    end)
    return out
end

-- "Outside the market: flights 62s, repairs 45s, vendor 33s" for the last `days` days
function F.OutsideMarket(days)
    local s = F.Summary(days)
    local spent, parts = 0, {}
    local list = {}
    for _, c in pairs(s) do
        local def = F.CAUSES[c.cause]
        if not def.market and not def.transfer and c.gout > 0 then list[#list + 1] = c; spent = spent + c.gout end
    end
    table.sort(list, function(a, b) if a.gout ~= b.gout then return a.gout > b.gout end; return a.label < b.label end)
    for i, c in ipairs(list) do if i <= 3 then parts[#parts + 1] = c.label:lower() .. " " .. ns.MoneyShort(c.gout, true) end end
    return spent, parts
end
