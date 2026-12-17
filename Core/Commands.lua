-- GoldCraftForever: slash commands (/swm, also /goldcraft and the old /fp)
local _, ns = ...

local RULESETS = { normal = "Normal", pve = "Normal", pvp = "PvP", rp = "RP", hardcore = "Hardcore" }
local HOUSES = { alliance = "Alliance", horde = "Horde", neutral = "Neutral" }

local function Help()
    ns.Print("commands:")
    print("  |cffffff00/swm writs|r or |cffffff00/writtracker|r - open or close Writ Tracker")
    print("  |cffffff00/swm pad|r - open the Steamwheedle controller menu in Gamepad UI mode")
    print("  |cffffff00/swm|r — open or close the window (|cffffff00/swm mini|r for mini mode)")
    print("  |cffffff00/swm settings|r — settings   |cffffff00/swm tutorial|r — the walkthrough   |cffffff00/swm changelog|r — what's new")
    print("  |cffffff00/swm alert <item> [below 20c | above 1s | 25%]|r — price alerts, checked on every scan; |cffffff00/swm alerts|r lists them")
    print("  |cffffff00/swm support|r — feedback link, debug info, about; |cffffff00/swm errors|r — errors to copy into a bug report")
    print("  |cffffff00/swm track [amount] [item]|r — the tracker (no item: show or hide it); |cffffff00/swm trade|r — Trade chat deals and customers")
    print("  |cffffff00/swm rule <item> keep | ignore | clear|r — item rules (|cffffff00/swm rule kind Cloth keep|r for a whole kind; no item: list them)")
    print("  |cffffff00/swm junk|r — at a vendor: sell gray items only, after a confirmation")
    print("  |cffffff00/swm lang [auto | en | de | fr | es | pt | ru]|r — the addon's language (takes a /reload)")
    print("  |cffffff00/swm community on | off|r — share auction prices and sales estimates with other GoldCraftForever users (nothing else)")
    print("  |cffffff00/swm blizz|r — Blizzard's hourly auction data (from the companion): which auction houses are yours")
    print("  |cffffff00/swmtime|r — Rome-date/hour sales filters and the Monday-Sunday selling heatmap")
    print("  |cffffff00/swm gaps|r — items that sell steadily but are short right now (from Blizzard's hourly data)")
    print("  |cffffff00/swm cd|r — cooldown timers for all your characters (transmutes, Mooncloth, Salt Shaker...)")
    print("  |cffffff00/swm plan|r — today's gold plan in chat (|cffffff00/swm plan new|r makes a fresh one)")
    print("  |cffffff00/swm target <gold>|r — gold-goal planner: how to reach that much gold on your account, and how long (/swm target off)")
    print("  |cffffff00/swm goal <daily> [weekly]|r — gold goals shown on Home, like /swm goal 2g 10g (or /swm goal off)")
    print("  |cffffff00/swm export [7 | 14 | 30]|r — a report of your week to paste into an AI chat (last 4 are saved)")
    print("  |cffffff00/swm home | recipes | budget | materials | market | shopping | leveling | disenchant | ledger | friends|r — open a tab")
    print("  |cffffff00/swm group <item> tools | pets | misc | quest | consumable | reagent | trade | gear | auto|r — move an item to another Category view group in your bags")
    print("  |cffffff00/swm lock <item>|r — lock or unlock an item so it can't be sold by accident (no item: list locks)")
    print("  |cffffff00/swm vendor|r — at a merchant: what it charges per item (to check vendor prices)")
    print("  |cffffff00/swm sync|r — share with friends now   |cffffff00/swm reset|r — put the window back in the middle")
    print("  |cffffff00/swm scan|r — full scan of the open auction house")
    print("  |cffffff00/swm auctions|r — your auctions here, what's undercut, repost prices; |cffffff00/swm run|r — shopping run at the auction house")
    print("  |cffffff00/swm price <item link or ID>|r — prices at all three houses + vendor")
    print("  |cffffff00/swm status|r — what has been scanned and when")
    print("  |cffffff00/swm house auto | alliance | horde | neutral|r — override house detection")
    print("  |cffffff00/swm ruleset normal | pvp | rp | hardcore|r — current: " .. ns.db.settings.ruleset)
    print("  |cffffff00/swm tip [section]|r — turn tooltip sections on/off (prices, have, made, usedin, de, sources)")
    print("  |cffffff00/swm use <item link, ID or name>|r — what a material is worth crafted vs sold")
    print("  |cffffff00/swm de|r — sell-or-disenchant verdict for everything in your bags")
    print("  |cffffff00/swm bags|r — which bags/bank containers are read, and what's saved per character")
    print("  |cffffff00/swm row [index]|r — dump one raw scan row (testing)")
    print("  |cffffff00/swm debug|r — toggle debug messages")
end

local function Price(arg)
    local id = ns.ParseItemID(arg)
    if not id then ns.Print("Usage: /swm price <shift-click an item or type its ID>"); return end
    ns.Print(ns.ItemName(id) .. ":")
    for _, house in ipairs(ns.HOUSES) do
        local p, scan = ns.GetPrice(id, house)
        if not scan then
            print("  " .. house .. ": not scanned")
        elseif not p then
            print("  " .. house .. ": none listed (" .. ns.Age(scan.t) .. ")")
        else
            print(string.format("  %s: lowest %s, depth %s, %d listed (%s)",
                house, ns.Money(p[1]), ns.Money(p[2]), p[3], ns.Age(scan.t)))
        end
    end
    local vendor, isVendor = ns.VendorBuy(id)
    if isVendor then print("  Vendor buy: " .. (vendor and ns.Money(vendor) or "not learned yet (visit a vendor)")) end
    local sell = ns.VendorSell(id)
    print("  Vendor sell: " .. (sell and ns.Money(sell) or "-"))
end

local function Status()
    ns.Print(string.format("v%s, region %s, ruleset %s, house override: %s",
        ns.VERSION, ns.Region(), ns.db.settings.ruleset, ns.db.settings.houseOverride or "auto"))
    local any = false
    for market, s in pairs(ns.db.scans) do
        any = true
        print(string.format("  %s — %d items, %d listings, %s by %s",
            market, s.items or 0, s.rows or 0, ns.Age(s.t), s.by or "?"))
    end
    if not any then print("  No scans yet.") end
    local recipes, vendor = 0, 0
    for _ in pairs(ns.AllRecipes()) do recipes = recipes + 1 end
    for _ in pairs(ns.db.vendor) do vendor = vendor + 1 end
    print(string.format("  %d recipes saved, %d vendor prices learned. Professions: %s",
        recipes, vendor, table.concat(ns.ProfessionList(), ", ")))
    local chars, srcItems = 0, 0
    for _ in pairs(ns.db.inventory) do chars = chars + 1 end
    for _ in pairs(ns.db.sources) do srcItems = srcItems + 1 end
    print(string.format("  Inventory saved for %d characters. Loot sources learned for %d items.", chars, srcItems))
    if #ns.badEvents > 0 then print("  Events not available: " .. table.concat(ns.badEvents, ", ")) end
end

local function Row(arg)
    if not ns.currentHouse then ns.Print("Open the auction house and run /swm scan first."); return end
    local n = C_AuctionHouse.GetNumReplicateItems() or 0
    local i = tonumber(arg) or 0
    ns.Print(string.format("Row %d of %d (0-based):", i, n))
    local v = { C_AuctionHouse.GetReplicateItemInfo(i) }
    if type(v[1]) == "table" then
        for k, val in pairs(v[1]) do print("  " .. tostring(k) .. " = " .. tostring(val)) end
    else
        for k = 1, select("#", C_AuctionHouse.GetReplicateItemInfo(i)) do
            print("  [" .. k .. "] = " .. tostring(v[k]))
        end
    end
    print("  link = " .. tostring(C_AuctionHouse.GetReplicateItemLink(i)))
end

SLASH_GOLDCRAFTFOREVER1 = "/steamwheedlemarket" -- LOCAL MODIFICATION: was /gcf, /goldcraft and /fp
SLASH_GOLDCRAFTFOREVER2 = "/swm" -- short version
SlashCmdList.GOLDCRAFTFOREVER = function(msg)
    if not ns.db then return end
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    local TABS = { home = true, budget = true, market = true, recipes = true, materials = true, shopping = true, leveling = true, disenchant = true, ledger = true, friends = true }
    if cmd == "" then
        ns.UI:Toggle()
    elseif cmd == "writs" or cmd == "writtracker" then ns.WritTracker.Toggle()
    elseif cmd == "pad" then ns.Gamepad.Menu()
    elseif TABS[cmd] ~= nil then
        ns.UI:Show(cmd)
    elseif cmd == "track" or cmd == "tracker" then
        if arg == "" then ns.Tracker.Toggle(); return end
        local qty, rest = arg:match("^(%d+)%s+(.+)$")
        local id = ns.FindItem(rest or arg)
        if not id then ns.Print("Couldn't find that item. Shift-click it into the command, or type its name."); return end
        ns.Tracker.Add(id, tonumber(qty) or 20)
        ns.Print("Tracking " .. (tonumber(qty) or 20) .. " " .. ns.ItemName(id) .. ".")
    elseif cmd == "community" then
        local a = arg:lower()
        if a == "off" then ns.Friends.SetCommunity(false)
        elseif a == "on" then ns.Friends.SetCommunity(true)
        else
            ns.Print(ns.Friends.CommunityStatus())
            ns.Print("/swm community on | off. Only auction house prices and sales estimates are shared, nothing else.")
        end
    elseif cmd == "trade" then
        ns.TradeChat.Toggle()
    elseif cmd == "rule" or cmd == "rules" then
        if arg == "" then
            local list = ns.Rules.List()
            ns.Print(#list == 0 and "No item rules. /swm rule <item> keep | ignore | clear" or ("Item rules: " .. table.concat(list, "; ")))
            return
        end
        local kind, krule = arg:match("^kind%s+(.-)%s+(%a+)$")
        if kind then ns.Rules.SetKind(kind, krule:lower()); ns.Print("Every " .. kind .. ": " .. (ns.Rules.LABEL[krule:lower()] or "no rule") .. "."); return end
        local what, rule = arg:match("^(.-)%s+(%a+)$")
        local id = what and ns.FindItem(what)
        if not id then ns.Print("Type /swm rule <item> keep | ignore | clear (Shift-click the item into the command)."); return end
        ns.Rules.Set(id, rule:lower())
        ns.Print(ns.ItemName(id) .. ": " .. (ns.Rules.LABEL[rule:lower()] or "no rule") .. ".")
    elseif cmd == "junk" then
        if ns.Actions.AtVendor() then ns.Actions.SellJunk() else ns.Print("Open a vendor first.") end
    elseif cmd == "lang" or cmd == "language" then
        local MAP = { auto = "auto", en = "enUS", de = "deDE", fr = "frFR", es = "esES", pt = "ptBR", ru = "ruRU" }
        local code = MAP[arg:lower():sub(1, 2)] or MAP[arg:lower()]
        if not code then ns.Print("Language now: " .. ns.LanguageName(ns.db.settings.language or "auto") .. ". /swm lang auto | en | de | fr | es | pt | ru"); return end
        ns.db.settings.language = code
        ns.Print("Language: " .. ns.LanguageName(code) .. ". Type /reload to switch.")
    elseif cmd == "plan" then
        local plan = arg:lower() == "new" and ns.Plan.Rebuild() or ns.Plan.Get()
        local done, total = ns.Plan.Check()
        if not plan or total == 0 then ns.Print("Nothing to plan yet: scan the auction house and learn a few recipes."); return end
        ns.Print("Today's plan: " .. done .. "/" .. total .. " done. " .. ns.Plan.Summary(plan) .. ".")
        for i, st in ipairs(plan.steps) do
            print("  " .. (st.done and "|cff4cd137[x]|r " or "[  ] ") .. i .. ". " .. ns.Plan.Text(st))
        end
        if ns.UI.tabs and ns.UI.tabs.home then ns.UI.tabs.home.mode = "plan" end
    elseif cmd == "alert" then
        if not arg or arg == "" then
            ns.Print("Type /swm alert <item> to set one up (or shift-click an item into the command), for example: /swm alert Linen Cloth below 20c, /swm alert Linen Cloth above 1s, /swm alert Linen Cloth 25%")
        else
            local id, a = ns.Alerts.Parse(arg)
            if not id then ns.Print("Couldn't find an item called \"" .. arg .. "\". Try shift-clicking it into the command.")
            elseif a then
                ns.Alerts.Set(id, a)
                ns.Print("Alert set: " .. ns.ItemName(id) .. ", " .. ns.Alerts.Describe(a) .. ". Checked on every scan.")
            else ns.AlertDialog.Show(id) end
        end
    elseif cmd == "alerts" then
        local n = 0
        for id, a in pairs(ns.Alerts.All()) do
            n = n + 1
            ns.Print(ns.ItemName(id) .. ": " .. ns.Alerts.Describe(a) .. (a.hit and ("  |cffff9933matched " .. ns.Age(a.hit.t) .. " at " .. a.hit.house .. " (" .. ns.MoneyShort(a.hit.price, true) .. ")|r") or ""))
        end
        if n == 0 then ns.Print("No price alerts. Alt-click an item in the Market tab, or type /swm alert <item>.") end
    elseif cmd == "errors" then
        ns.Support.ShowErrors()
    elseif cmd == "support" or cmd == "feedback" or cmd == "bug" then
        ns.SettingsPanel.OpenSupport()
    elseif cmd == "goal" then
        -- /swm goal 2g        daily goal;   /swm goal 2g 10g   daily and weekly;   /swm goal off
        local s = ns.db.settings
        if arg == "" or not arg then
            local text = ns.Opportunities.DescribeGoals()
            ns.Print(text or "No gold goals set. Type /swm goal 2g (daily) or /swm goal 2g 10g (daily and weekly).")
        elseif arg == "off" then
            s.goalDay, s.goalWeek = nil, nil
            ns.Print("Gold goals cleared.")
        else
            local d, w = arg:match("^(%S+)%s*(%S*)$")
            s.goalDay = ns.ParseMoney(d or "")
            if w and w ~= "" then s.goalWeek = ns.ParseMoney(w) end
            ns.Print("Goals: " .. (ns.Opportunities.DescribeGoals() or "none"))
        end
        ns.Fire("SETTINGS_CHANGED")
    elseif cmd == "target" then
        -- /swm target 500g   gold you want on your account; /swm target   opens the planner; /swm target off
        if arg == "off" then ns.db.settings.goalTotal = nil
        elseif arg and arg ~= "" then
            local c = ns.ParseMoney(arg)
            if c and c > 0 then ns.db.settings.goalTotal = c end
        end
        ns.Fire("SETTINGS_CHANGED")
        ns.GoalWindow.Show()
    elseif cmd == "export" or cmd == "ai" then
        local d = tonumber(arg)
        ns.ExportWindow.Show((d == 7 or d == 14 or d == 30) and d or nil)
    elseif cmd == "mini" then
        ns.Mini.Toggle()
    elseif cmd == "gaps" then
        ns.BlizzData.ListGaps()
    elseif cmd == "blizz" or cmd == "blizzard" then
        -- LOCAL MODIFICATION (2026-12-05): Blizzard's hourly data from the companion (Market/BlizzData.lua)
        ns.BlizzData.Command(arg)
    elseif cmd == "cd" or cmd == "cds" or cmd == "cooldowns" then
        -- LOCAL MODIFICATION (2026-12-05): cooldown timers for all characters (UI/CooldownTimers.lua)
        ns.CooldownTimers.Toggle()
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        ns.SettingsPanel.Open()
    elseif cmd == "tutorial" or cmd == "tour" then
        ns.Tutorial.Start()
    elseif cmd == "changelog" or cmd == "news" or cmd == "version" then
        ns.Print("version " .. ns.VERSION)
        ns.WhatsNew.Show()
    elseif cmd == "sync" then
        ns.Friends.SyncAll()
    elseif cmd == "reset" then
        ns.UI:ResetPosition()
        ns.Print("Window moved back to the middle.")
    elseif cmd == "lock" or cmd == "unlock" then
        local id = ns.ParseItemID(arg)
        if not id and arg ~= "" then local f = ns.Profit.FindMaterials(arg); id = f[1] and f[1].id end
        if id then ns.Locks.Toggle(id)
        else
            local names = {}
            for lid in pairs(ns.db.locks or {}) do names[#names + 1] = ns.ItemName(lid) end
            ns.Print(#names > 0 and ("Locked: " .. table.concat(names, ", ")) or "Nothing is locked. Alt + left-click an item in your bags, or /swm lock <item link>.")
        end
    elseif cmd == "group" then
        -- LOCAL MODIFICATION (2026-12-17): /swm group <item> <group>: which Category view group an item sits in
        local BD = ns.BagData
        local rest, target = arg:match("^(.-)%s*(%a+)$")
        target = target and target:lower()
        local id = ns.ParseItemID(rest or "")
        if not id and rest and rest ~= "" then
            local want = rest:lower()
            for _, bags in ipairs({ BD.BagList(), BD.BankList() }) do
                for _, it in ipairs((BD.Read(bags))) do
                    if not id and it.name:lower():find(want, 1, true) then id = it.id end
                end
            end
        end
        local okName = target == "auto"
        for _, n in ipairs(BD.GROUP_NAMES) do if n == target then okName = true end end
        if id and okName then
            BD.SetGroup(id, target ~= "auto" and target or nil)
            ns.Print(ns.ItemName(id) .. (target == "auto" and ": back to its usual group." or (": now under " .. target .. " in the Category view.")))
        else
            ns.Print("Type /swm group <item> " .. table.concat(BD.GROUP_NAMES, " | ") .. " | auto (Shift-click the item into the command).")
        end
    elseif cmd == "vendor" then
        ns.VendorReport()
    elseif cmd == "queue" then
        ns.UI:Show("shopping")
    -- LOCAL MODIFICATION: today's plan window (UI/LoginPlan.lua) and auction tools (Market/AuctionTools.lua)
    elseif cmd == "today" then
        ns.LoginPlan.Toggle()
    -- LOCAL MODIFICATION: the game's own bags and bank instead of the Steamwheedle ones, and back
    elseif cmd == "perf" then
        -- LOCAL MODIFICATION (2026-12-03): what takes time this session (Core/Errors.lua)
        ns.Errors.PerfReport(arg == "reset")
    elseif cmd == "minimap" then
        -- LOCAL MODIFICATION (2026-12-03): bring the minimap button back (shown, default place)
        if ns.MinimapButton then ns.MinimapButton.Reset() end
        ns.Print(ns.Tr("Minimap button shown at its default place. Drag it to move it; Settings hides it again."))
    elseif cmd == "vanilla" then
        if ns.BagWindow then ns.BagWindow.UseVanilla(not ns.BagWindow.IsVanilla()) end
    elseif cmd == "bagdebug" or cmd == "bagcheck" then
        if ns.BagWindow then ns.BagWindow.Debug() end
    elseif cmd == "stock" then
        -- /swm stock <percent under usual> <days>: when today's plan stocks up, and on how much
        local pct, days = arg:match("^(%d+)%%?%s*(%d*)$")
        local s = ns.db.settings
        if pct then
            s.stockDip = math.max(5, math.min(90, tonumber(pct))) / 100
            if days ~= "" then s.stockDays = math.max(1, math.min(14, tonumber(days))) end
        elseif arg == "off" then s.planStockUp = false
        elseif arg == "on" then s.planStockUp = true end
        ns.Print(string.format(ns.Tr("Stock up: %s, when %d%% or more under usual, about %d days of your crafting. Takes effect with the next plan (New plan)."),
            s.planStockUp == false and ns.Tr("off") or ns.Tr("on"), math.floor((s.stockDip or 0.20) * 100 + 0.5), s.stockDays or 3))
    elseif cmd == "lists" or cmd == "list" or cmd == "shoplists" then
        ns.AuctionTools.Lists.Toggle()
    elseif cmd == "history" then
        local id = ns.ParseItemID(arg) or tonumber(arg)
        if not id and arg ~= "" and C_Item.GetItemInfoInstant then id = C_Item.GetItemInfoInstant(arg) end
        if id then ns.AuctionTools.ShowHistory(id) else ns.Print(ns.Tr("Usage: /swm history <item link or name>")) end
    elseif cmd == "ahtabs" then
        ns.db.settings.ahTabs = ns.db.settings.ahTabs == false
        ns.Print(ns.db.settings.ahTabs ~= false and ns.Tr("GoldCraftForever's tools show as tabs in the auction house window (after a /reload).")
            or ns.Tr("GoldCraftForever's auction tools open in their own windows again (after a /reload)."))
    elseif cmd == "undercut" then
        local AT = ns.AuctionTools
        local n, pct = arg:match("^(%d+%.?%d*)(%%?)$")
        if arg == "match" then ns.db.settings.undercut = { kind = "match" }
        elseif arg == "last" then ns.db.settings.undercut = { kind = "last" }
        elseif n then ns.db.settings.undercut = { kind = pct == "%" and "percent" or "copper", amount = tonumber(n) }
        else ns.Print(ns.Tr("Usage: /swm undercut <copper> | <percent>% | match | last")) end
        ns.Print(ns.Tr("Sell rule: ") .. AT.RuleText(AT.DefaultRule()) .. ns.Tr(". Per item: right-click it in the sell panel."))
        ns.Fire("PRICES_UPDATED")
    elseif cmd == "scan" then
        ns.StartScan()
    elseif cmd == "auctions" or cmd == "mine" then
        if ns.AuctionsWindow then ns.AuctionsWindow.Toggle() end
    elseif cmd == "bargains" then
        if ns.BargainsWindow then ns.BargainsWindow.Toggle() end
    elseif cmd == "run" then
        if ns.ShoppingRun then ns.ShoppingRun.Toggle() end
    elseif cmd == "price" or cmd == "p" then
        Price(arg)
    elseif cmd == "status" then
        Status()
    elseif cmd == "house" then
        local a = arg:lower()
        if a == "auto" or a == "" then
            ns.db.settings.houseOverride = nil
            ns.Print("House detection: automatic.")
        elseif HOUSES[a] then
            ns.db.settings.houseOverride = HOUSES[a]
            if ns.currentHouse then ns.currentHouse = HOUSES[a] end
            ns.Print("House forced to " .. HOUSES[a] .. ". Use /swm house auto to undo.")
        else
            ns.Print("Usage: /swm house auto | alliance | horde | neutral")
        end
    elseif cmd == "ruleset" then
        local r = RULESETS[arg:lower()]
        if r then
            ns.db.settings.ruleset = r
            ns.Fire("SETTINGS_CHANGED")
            ns.Print("Ruleset set to " .. r .. ".")
        else
            ns.Print("Usage: /swm ruleset normal | pvp | rp | hardcore")
        end
    elseif cmd == "tip" then
        local tip = ns.db.settings.tip
        local key = arg:lower()
        if tip[key] ~= nil then
            tip[key] = not tip[key]
            ns.Print("Tooltip " .. key .. " " .. (tip[key] and "on" or "off") .. ".")
        else
            ns.Print("Tooltip sections (/swm tip <name> to toggle):")
            for _, sec in ipairs(ns.TIP_SECTIONS) do
                print(string.format("  %s %s — %s", tip[sec.key] and "|cff4cd137on |r" or "|cffff5b4boff|r", sec.key, sec.label))
            end
        end
    elseif cmd == "use" or cmd == "find" or cmd == "mat" then
        local id = ns.ParseItemID(arg)
        if not id and arg ~= "" then
            local found = ns.Profit.FindMaterials(arg)
            id = found[1] and found[1].id
        end
        if id then ns.UI:ShowUses(id)
        else
            ns.UI:Show("materials")
            if arg ~= "" then ns.UI.tabs.materials.search:SetText(arg) end
        end
    elseif cmd == "de" or cmd == "disenchant" then
        ns.Disenchant.BagReport()
    elseif cmd == "bags" then
        ns.InventoryReport()
    elseif cmd == "row" then
        Row(arg)
    elseif cmd == "debug" then
        ns.db.settings.debug = not ns.db.settings.debug
        ns.Print("Debug " .. (ns.db.settings.debug and "on" or "off") .. ".")
    else
        Help()
    end
end

-- every command runs through the error catcher
do
    local handler = SlashCmdList.GOLDCRAFTFOREVER
    SlashCmdList.GOLDCRAFTFOREVER = function(msg) ns.SafeCall("/swm " .. tostring(msg or ""), handler, msg) end
end
