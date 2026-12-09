-- GoldCraftForever: core setup — saved data and its defaults, game events, messages between files
local ADDON, ns = ...
ns.ADDON = ADDON -- LOCAL MODIFICATION: the folder name, for checks that used to spell out "GoldCraftForever"

ns.VERSION = "0.30.0-beta.2"
ns.SCHEMA = 3
ns.HOUSES = { "Alliance", "Horde", "Neutral" }
ns.SHORT = { Alliance = "A", Horde = "H", Neutral = "N", Vendor = "V" }
-- each auction house's emblem, as inline text: the game's own faction crests, and a gold coin
-- for the goblins' neutral house
ns.HOUSE_ICON = {
    Alliance = "|TInterface\\TargetingFrame\\UI-PVP-Alliance:16:16:0:0:64:64:2:40:0:38|t",
    Horde = "|TInterface\\TargetingFrame\\UI-PVP-Horde:16:16:0:0:64:64:2:40:0:38|t",
    Neutral = "|TInterface\\Icons\\INV_Misc_Coin_01:14:14:0:0:64:64:5:59:5:59|t",
}
function ns.HouseIcon(h) return ns.HOUSE_ICON[h] and (ns.HOUSE_ICON[h] .. " ") or "" end
ns.CUT = { Alliance = 0.05, Horde = 0.05, Neutral = 0.15 }

local DEFAULTS = {
    ruleset = "Normal",       -- Normal (PvE), PvP, RP, Hardcore
    houseOverride = nil,      -- nil = auto-detect
    saleBasis = "min",        -- min = lowest buyout | depth = avg of cheapest 20% listed
    profitableOnly = false,
    onlyLearned = false,      -- recipe list: every recipe (false) or only ones this character knows
    onlyUnlearned = false,    -- recipe list: only ones this character hasn't learned yet
    craftSub = true,          -- price materials you can craft at their own cost when cheaper
    sortKey = "profitBuy",
    profession = nil,         -- last profession shown in the window
    debug = false,
    craftMargin = 0.10,       -- crafting must beat selling a material by this much to be recommended
    deMargin = 0.10,          -- disenchanting must beat selling by this much
    staleHours = 24,          -- prices older than this are marked as old
    thinQty = 5,              -- fewer listed than this = thin market warning
    depositRisk = false,      -- subtract the expected lost deposit from auction sale values
    resaleLeveling = true,    -- leveling route: count what the crafted items sell for
    chatLogin = true,         -- the "loaded" line in chat at login
    tab = "home",             -- last tab open in the window
    openOn = "smart",         -- smart = the tab that fits where you are (AH, profession, mailbox...); last = last tab used
    autoScan = true,
    look = "new",             -- "classic" = the flat look from before 0.24.0 (after a /reload)
    bags = { view = "auction", cols = 10, showValue = true, badges = true, showEmpty = true }, -- use = true/false (nil: on unless another bag addon is installed)
    autoRescan = true,        -- while the auction house stays open, scan again every 15 minutes
    planShare = 0.20,         -- today's plan: your share of a day's sales to aim for
    planCrafts = 20,          -- today's plan: most crafts of one recipe
    planRecipes = 2,          -- today's plan: recipes per plan
    planSells = true,         -- today's plan: post what you hold that's selling high
    planSteps = 12,           -- today's plan: most steps
    planAllGold = false,      -- today's plan: budget from every character's gold, not just this one          -- scan an auction house when you open it (15+ min since the last scan, or first today)
    exportDays = 7,           -- AI export: days covered
    exportFriends = true,     -- AI export: include friends' shared data (marked as theirs)
    exportReminder = false,
    alertSound = true,        -- play a sound when a price alert matches
    goalDay = nil,            -- daily gold goal (copper), nil = none
    goalTotal = nil,          -- gold you want on your account (copper), for the goal planner (/swm target)
    goalWeek = nil,           -- weekly gold goal (copper), weeks start on the Tuesday reset   -- chat reminder when the last AI export is over 7 days old
    tipCompact = true,
    trackerAtAH = true,       -- open the tracker at the auction house when it has something to get
    tradeChat = true,         -- read Trade chat for deals and customers
    tradeChatNotify = true,   -- one chat line for each deal or customer
    extPrices = true,         -- use Auctionator / TSM prices for items with no scan of our own
    useCompanion = true,      -- use prices from the GoldCraft Companion app (GoldCraftForever_Data), see Market/CompanionData.lua
    extFirst = "Auctionator", -- which of the two to ask first
    hideDupes = true,         -- with Mastercraft installed: leave its lines out of the short tooltip
    useDBIcon = false,        -- minimap button through LibDBIcon (when another addon has loaded it)
    language = "auto",        -- "auto" = the game client's language; or enUS, deDE, frFR, esES, ptBR, ruRU
    sellWhere = "home",       -- "home": your home house only; "margin": home unless another pays sellOtherMargin more; "best": the best house
    homeHouse = "auto",       -- "auto": where this character posts most (30 days); or "Alliance" / "Horde" / "Neutral"
    sellOtherMargin = 0.25,   -- another house must pay this much more (and be known to sell) to beat your home house
    useBroker = false,        -- show on broker bars / minimap collectors (LibDataBroker); off = only GoldCraftForever's own button
    patient = false,          -- only call SELL when the price is at least 10% over usual
    profCard = true,          -- card beside the profession window for the selected recipe
    breakEvenWarn = true,     -- at the auction house: warn when listing below what yours cost
    haveMats = false,
    autoBuyback = true,       -- buy locked items back if they get sold
    altClickLock = true,      -- Alt + left-click in bags locks/unlocks an item
    lockReminder = true,      -- list locked items in your bags when you open a merchant
    timeValue = nil,          -- what your time is worth per hour (copper); nil = work it out from the ledger
    budgetReserve = 0,        -- Budget tab: gold to keep (not spend), in copper
    budgetAlts = false,       -- Budget tab: also use materials on your other characters
    budgetAnyChar = false,    -- Budget tab: also recipes your other characters know
    tutorialDone = false,
    lastVersionSeen = nil,
    window = { w = 1120, h = 760, scale = 1, alpha = 1, bgAlpha = 0.92, locked = false,
               fade = false, fadeAlpha = 0.35, escClose = true, point = nil },
    mini = { shown = false, alpha = 1, bgAlpha = 0.85, scale = 1, rows = 5, locked = false, point = nil, view = nil },
    minimap = { hide = false, angle = 215 },
    sharing = { friends = {}, auto = true, shareMats = true, pushScans = true, community = true, live = false },
}

-- Fill in missing settings, including inside nested tables, without touching what the user chose
local function FillDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then target[k] = {} end
            FillDefaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
end
ns.DEFAULTS = DEFAULTS
ns.FillDefaults = FillDefaults

-- Tooltip sections (each can be turned off with /swm tip <name>)
ns.TIP_SECTIONS = {
    { key = "prices",  label = "auction and vendor prices, with age, listing count and usual price" },
    { key = "have",    label = "how many your characters have" },
    { key = "made",    label = "crafting cost and profit for items you can make" },
    { key = "usedin",  label = "recipes that use the item" },
    { key = "de",      label = "disenchant results, value and sell-or-disenchant verdict (needs an enchanter)" },
    { key = "sources", label = "where you've fished, gathered or looted it" },
}

ns.onLoad = {}
ns.badEvents = {}

---------------------------------------------------------------------------
-- Printing
---------------------------------------------------------------------------
function ns.Print(...)
    print("|cffffd100Steamwheedle Market|r:", ...) -- LOCAL MODIFICATION: was GoldCraftForever (green)
end

function ns.Debug(...)
    if ns.db and ns.db.settings.debug then
        print("|cffffd100Steamwheedle Market|r |cff999999[debug]|r", ...)
    end
end

---------------------------------------------------------------------------
-- Game events: ns.On("EVENT", fn)
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
    if not handlers[event] then
        -- LOCAL MODIFICATION (2026-12-03): every cast handler only cares about your own casts; the
        -- game sends them for everyone nearby (cities, raids) unless asked for just yours
        local unitOnly = event:sub(1, 15) == "UNIT_SPELLCAST_" and eventFrame.RegisterUnitEvent
        if unitOnly and pcall(eventFrame.RegisterUnitEvent, eventFrame, event, "player") then
            -- registered
        elseif not pcall(eventFrame.RegisterEvent, eventFrame, event) then
            table.insert(ns.badEvents, event)
            return
        end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        ns.SafeCall(event, list[i], ...)
    end
end)

---------------------------------------------------------------------------
-- Internal messages between files: ns.Listen("NAME", fn) / ns.Fire("NAME", ...)
---------------------------------------------------------------------------
local listeners = {}

function ns.Listen(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end

function ns.Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do
        ns.SafeCall(name, fn, ...)
    end
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end

    GoldCraftForeverDB = GoldCraftForeverDB or {}
    local db = GoldCraftForeverDB
    if db.schema and db.schema < ns.SCHEMA then
        -- schema 2 stored prices in a different shape; schema 3 fixes stack totals saved as unit prices
        db.prices, db.scans = {}, {}
        db.upgradedFrom = db.schema or 1
    end
    db.schema = ns.SCHEMA
    db.settings = db.settings or {}
    FillDefaults(db.settings, DEFAULTS)
    db.prices = db.prices or {}    -- [marketKey][itemID] = { min, depth, qty }
    db.variants = db.variants or {} -- [marketKey]["itemID:suffixID"] = "price:listed" (weapons and armor "of the Eagle" etc.)
    db.scans = db.scans or {}      -- [marketKey] = { t, rows, items, by }
    db.vendor = db.vendor or {}    -- [itemID] = vendor buy price per unit
    db.recipes = db.recipes or {}  -- [recipeID] = { n, p, o, q1, q2, r = { {qty, itemID, ...}, ... } }, or true when it's the same as the built-in data
    db.known = db.known or {}      -- [charKey][recipeID] = true
    db.opened = db.opened or {}    -- [profession] = true once read from an in-game profession window
    for _, rec in pairs(db.recipes) do if type(rec) == "table" and rec.p then db.opened[rec.p] = true end end
    db.settings.showUnlearned = nil
    db.inventory = db.inventory or {} -- [charKey] = { name, faction, bags = {itemID = n}, bank = {...}, bagsT, bankT }
    db.warband = db.warband or nil -- { counts = {itemID = n}, t } when the client has a warband bank
    db.sources = db.sources or {}  -- [itemID][kind][zone] = count  (kind: fish / node / mob)
    if db.settings.sortKey == "profitGather" then db.settings.sortKey = "profitFarm" end
    db.de = db.de or {}                 -- [quality:band:A|W] = { n = samples, m = { [materialID] = { c = times, q = total qty } } }
    db.enchanters = db.enchanters or {} -- [charKey] = character name (knows Disenchant)
    db.history = db.history or {}       -- [marketKey][itemID] = "day:min:qty,..." (one entry per day)
    db.deposits = db.deposits or {}     -- [house][itemID] = deposit per unit for 24h, read at the AH
    db.queue = db.queue or {}           -- { { id = recipeID, n = how many }, ... } crafting queue
    db.skills = db.skills or {}         -- [charKey][profession] = { cur, max }
    db.cooldowns = db.cooldowns or {}   -- [charKey][recipeID] = time it's ready again
    db.ledger = db.ledger or { entries = {}, seen = {} } -- auction mail: sales, purchases, expired
    db.gold = db.gold or {}             -- [charKey] = { money, t }; db.goldDays[day] = account total
    db.goldDays = db.goldDays or {}
    db.gather = db.gather or { zones = {}, mobs = {} } -- measured gathering (Characters/GatheringRates.lua)
    db.played = db.played or {}         -- [day] = seconds played (Characters/PlayTime.lua)
    db.listings = db.listings or {}     -- last scan's listings per house, crafting items only (Market/SalesRate.lua)
    db.sales = db.sales or {}           -- [market][itemID] = "time:hours:units,..." estimated sales
    db.errors = db.errors or {}         -- the last 20 errors in this addon's code (Core/Errors.lua)
    db.alerts = db.alerts or {}         -- price alerts: [itemID] = { below, under, above, house, hit } (Market/Alerts.lua)
    db.flow = db.flow or {}             -- every gold change with its cause (Characters/GoldFlow.lua)
    db.names = db.names or {}           -- [itemID] = name, so names show before the game loads them
    db.salesDaily = db.salesDaily or {} -- [market][itemID] = "day:hours:units,..." staples only, 31 days (Market/Staples.lua)
    db.exports = db.exports or {}       -- last 2 AI exports, newest first: { t, days, text, stats } (Reports/AIExport.lua)
    db.workTime = db.workTime or {}     -- [day] = { g, c, t } seconds gathering, crafting, trading (Characters/WorkTime.lua)
    db.locks = db.locks or {}           -- [itemID] = true: locked, never sell by accident (Characters/ItemLocks.lua)
    db.inbox = db.inbox or {}           -- shared scans waiting for you to import: [market] = scan, sales = { [sender] = ... }
    db.community = db.community or {}   -- [player] = sales estimates shared by other GoldCraftForever users
    db.friends = db.friends or {}       -- [friend] = data shared by that friend (see Sharing/FriendSync.lua)
    db.settings.tip = db.settings.tip or {}
    for _, sec in ipairs(ns.TIP_SECTIONS) do
        if db.settings.tip[sec.key] == nil then db.settings.tip[sec.key] = true end
    end
    ns.db = db

    for _, fn in ipairs(ns.onLoad) do
        ns.SafeCall("startup", fn, db)
    end
    if db.upgradedFrom then
        ns.Print("Updated to v" .. ns.VERSION .. ". |cffff5b4bOld scans had wrong prices (stack totals instead of per-item) and were cleared.|r Please scan each auction house again.")
        db.upgradedFrom = nil
    elseif db.settings.chatLogin then
        ns.Print("v" .. ns.VERSION .. " loaded. Type |cffffff00/swm|r to open the window, |cffffff00/swm help|r for commands.")
    end
end)

function ns.CharKey()
    return (UnitName("player") or "?") .. "-" .. ns.Region()
end

