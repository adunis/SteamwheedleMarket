-- GoldCraftForever: settings
-- The same settings are built twice: once inside the game's Options > AddOns, and once as a
-- standalone window (the S button on the main window, right-click on the minimap button, /swm settings).
local _, ns = ...
local W = ns.Widgets

local SP = { built = {} }
ns.SettingsPanel = SP

local function S() return ns.db.settings end
local function Changed() ns.Fire("SETTINGS_CHANGED") end
local function ApplyLook()
    if ns.UI then ns.UI:ApplySettings() end
    if ns.Mini then ns.Mini.Apply(); ns.Mini.Draw() end
    if ns.MinimapButton then ns.MinimapButton.Apply() end
end
local function Pct(v) return math.floor(v * 100 + 0.5) .. "%" end

local RULESETS = { "Normal", "PvP", "RP", "Hardcore" }
local OVERRIDES = { false, "Alliance", "Horde", "Neutral" }

-- The tabs, in order. Each section below goes to one of them (Page).
SP.PAGES = {
    { key = "parts", title = "Parts" }, -- LOCAL MODIFICATION: switch whole parts of the addon on and off
    { key = "window", title = "Window" },
    { key = "selling", title = "Selling" },
    { key = "bags", title = "Bags" },
    { key = "sharing", title = "Sharing" },
    { key = "tooltips", title = "Tooltips" },
}

-- Builds every option into its page (pages[key] = a scroll child). Returns the widgets that need Refresh().
local function Build(pages)
    local widgets, y = {}, -8
    local COL2 = 300
    local open -- height of a left-half item still waiting for its right half
    local parent, cur
    local ys = {}
    local function Page(key)
        if open then y = y - open; open = nil end
        if cur then ys[cur] = y end
        cur, parent = key, pages[key]
        y = ys[key] or -8
    end
    Page("window")
    local function Head(text)
        if open then y = y - open; open = nil end
        y = y - 10
        local fs = W.FS(parent, "GameFontNormalLarge")
        fs:SetPoint("TOPLEFT", 12, y)
        fs:SetText(ns.Tr(text))
        y = y - 26
    end
    -- col 1 = left half, col 2 = right half (ends the row), "full" = whole width on its own row
    local function Place(w, col, h)
        -- a left half followed by anything but a right half: move down first so nothing overlaps
        if open and col ~= 2 then y = y - open end
        open = nil
        w:SetPoint("TOPLEFT", col == 2 and COL2 or 16, y)
        widgets[#widgets + 1] = w
        -- keep labels inside their half so they can't run into the next column
        if w.label and w.label.SetWidth then
            w.label:SetWidth(col == "full" and 520 or (COL2 - 16 - 34))
            w.label:SetWordWrap(col ~= "full")
        end
        if col ~= 1 then y = y - (h or 28) else open = h or 28 end
    end
    local function Check(col, label, get, set, tip)
        Place(W.Check(parent, label, get, function(v) set(v); ApplyLook(); Changed() end, label, tip), col, 26)
    end
    local function Slider(col, label, min, max, step, get, set, fmt)
        Place(W.Slider(parent, 240, label, min, max, step, get, function(v) set(v); ApplyLook() end, fmt), col, 42)
    end
    local function Button(col, w, label, onClick, tip)
        local b = W.Button(parent, w, label, function(self) onClick(self); for _, x in ipairs(widgets) do if x.Refresh then x:Refresh() end end end, label, tip)
        function b:Refresh() if self.label then self:SetText(self.label()) end end
        Place(b, col, 30)
        return b
    end

    local title = W.FS(parent, "GameFontHighlightLarge")
    title:SetPoint("TOPLEFT", 12, y)
    title:SetText(ns.Tr("GoldCraftForever ") .. W.Gray("v" .. ns.VERSION))
    y = y - 24

    -- LOCAL MODIFICATION: Parts: each part of the Steamwheedle Market can be switched off on its own.
    -- What's off doesn't show or hook anything; most changes take a /reload.
    Page("parts")
    Head(ns.Tr("Parts of the Steamwheedle Market"))
    local note = W.FS(parent, "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 16, y + 6)
    note:SetText(ns.Tr("Turn off what you don't use. Changes take a /reload."))
    y = y - 14
    local function Part(label, get, set, tip)
        Check("full", label, get, function(v) set(v); ns.Print(ns.Tr("Type /reload to apply.")) end, tip)
    end
    Part("I buy my materials (I don't gather)", function() return S().buyOnly ~= false end,
        function(v) S().buyOnly = v; ns.Fire("SETTINGS_CHANGED") end,
        "On: materials are always priced at what they cost to buy (auction house or vendor), gathering is never planned, and the \"If farmed\" and \"Profit farming\" figures are hidden. Off: if you gather, materials you have a measured gathering rate for can count as your time instead.")
    Part("Today's plan: stock up on materials while they're cheap", function() return S().planStockUp ~= false end,
        function(v) S().planStockUp = v; ns.Fire("SETTINGS_CHANGED") end,
        "When a material your profitable crafts use is 20% or more under its usual price, today's plan adds a \"Stock up\" step: a few days (3) of what you'd use, only as many as are listed near that low price, within your budget. Never vendor items. /swm stock <percent> <days> changes the 20% and the 3 days. Shows from the next plan (New plan on the Home tab).")
    Part("Bag window (replaces the game's bags and bank)", function() return ns.BagWindow.Enabled() end, function(v) S().bags.use = v end,
        "B, the bag bar and the bank open the Steamwheedle bag window. Off: the game's own bags (or your bag addon).")
    Part("Badges in other bag addons (Baganator, BagSmith, Bagnon)", function() return S().bags.badges ~= false end, function(v) S().bags.badges = v end)
    Part("Auction house tabs (Posting, Shopping, Cancelling, Crafting)", function() return S().ahTabs ~= false end, function(v) S().ahTabs = v end,
        "Off: the sell panel, My auctions and shopping lists open as windows of their own.")
    Part("Sell panel beside the auction house (when the tabs are off)", function() return S().sellPanel ~= false end, function(v) S().sellPanel = v end)
    Part("Buttons beside the auction house (Full Scan, Shopping run)", function() return S().ahButtons ~= false end, function(v) S().ahButtons = v end)
    Part("Profession window: profit tags, reagent prices, sort and filter", function() return S().profExtras ~= false end, function(v) S().profExtras = v end,
        "The tags on each recipe, the price under each reagent, and the Profit section of the game's Filter menu.")
    Part("Profession window: Market section in the recipe panel", function() return S().profCard ~= false end, function(v) S().profCard = v end)
    Part("Profession trainers: profit tags and tooltips", function() return S().trainerRowTags ~= false end, function(v) S().trainerRowTags = v; S().trainerTooltip = v end)
    Part("Item tooltips", function() return S().tipOff ~= true end, function(v) S().tipOff = not v or nil end,
        "The verdict, prices and sales on every item's tooltip.")
    Part("Today's plan at login", function() return S().loginPlan ~= false end, function(v) S().loginPlan = v end)
    Part("Trade chat deals and customers", function() return S().tradeChat ~= false end, function(v) S().tradeChat = v end)
    Part("Open auction mail button at the mailbox", function() return S().mailOpener ~= false end, function(v) S().mailOpener = v end)
    Part("Minimap button", function() return not (S().minimap and S().minimap.hide) end, function(v) S().minimap = S().minimap or {}; S().minimap.hide = not v end)

    Page("window")
    Head(ns.Tr("Language"))
    local lang = Button("full", 240, "", function()
        local i = 1
        for k, l in ipairs(ns.LANGS) do if l.code == (S().language or "auto") then i = k end end
        S().language = ns.LANGS[i % #ns.LANGS + 1].code
        local code = S().language == "auto" and (GetLocale and GetLocale()) or S().language
        ns.Print(ns.Tr("Language: ") .. ns.LanguageName(S().language) .. ns.Tr(". Type /reload to switch."))
        if code == "ruRU" and GetLocale and GetLocale() ~= "ruRU" then ns.Print("Russian needs a Russian game client: the other clients' fonts have no Cyrillic letters.") end
    end, ns.Tr("The interface, tooltips, explanations and the tutorial are translated; chat messages and the AI export stay English. Takes a /reload. Russian needs a Russian game client (other clients' fonts have no Cyrillic letters)."))
    lang.label = function() return ns.Tr("Language: ") .. ns.LanguageName(S().language or "auto") end

    Head(ns.Tr("Main window"))
    Slider(1, ns.Tr("Opacity"), 0.3, 1, 0.05, function() return S().window.alpha end, function(v) S().window.alpha = v end, Pct)
    Slider(2, ns.Tr("Background opacity"), 0, 1, 0.05, function() return S().window.bgAlpha end, function(v) S().window.bgAlpha = v end, Pct)
    Slider(1, ns.Tr("Scale"), 0.7, 1.5, 0.05, function() return S().window.scale end, function(v) S().window.scale = v end, Pct)
    Slider(2, ns.Tr("Faded opacity"), 0.1, 1, 0.05, function() return S().window.fadeAlpha end, function(v) S().window.fadeAlpha = v end, Pct)
    Check(1, ns.Tr("Fade when the mouse is away"), function() return S().window.fade end, function(v) S().window.fade = v end,
        ns.Tr("The window turns see-through (Faded opacity) until you point at it."))
    Check(2, ns.Tr("Lock position and size"), function() return S().window.locked end, function(v) S().window.locked = v end)
    Check(1, ns.Tr("Close with Escape"), function() return S().window.escClose end, function(v) S().window.escClose = v end)
    Button(2, 180, ns.Tr("Reset position and size"), function() ns.UI:ResetPosition() end)
    local look = Button("full", 240, "", function()
        -- LOCAL MODIFICATION: the game's own look (default) or the leather one
        S().look = S().look == "leather" and "game" or "leather"
        ns.Print(ns.Tr("Look: ") .. ns.Tr(S().look == "leather" and "Leather" or "The game's own") .. ns.Tr(". Type /reload to switch."))
    end, ns.Tr("The game's own: its window frames, red buttons and plain lists. Leather: leather, gold rims and a painted banner. Takes a /reload."))
    look.label = function() return ns.Tr("Look: ") .. ns.Tr(S().look == "leather" and "Leather" or "The game's own") end
    Check("full", "Open on the tab that fits where I am", function() return S().openOn ~= "last" end, function(v) S().openOn = v and "smart" or "last" end,
        ns.Tr("Market at an auction house, Recipes at a profession, Shopping at a vendor, Ledger at the mailbox, Materials at the bank, Home anywhere else. Off: the last tab you used."))

    Head(ns.Tr("Mini mode"))
    Slider(1, ns.Tr("Opacity"), 0.3, 1, 0.05, function() return S().mini.alpha end, function(v) S().mini.alpha = v end, Pct)
    Slider(2, ns.Tr("Background opacity"), 0, 1, 0.05, function() return S().mini.bgAlpha end, function(v) S().mini.bgAlpha = v end, Pct)
    Slider(1, ns.Tr("Scale"), 0.7, 1.5, 0.05, function() return S().mini.scale end, function(v) S().mini.scale = v end, Pct)
    Button(2, 180, ns.Tr("Open mini mode"), function() ns.Mini.Show() end, ns.Tr("It shows a short version of the tab you last had open; its menu button picks another."))
    Check("full", ns.Tr("Lock position"), function() return S().mini.locked end, function(v) S().mini.locked = v end)

    Head(ns.Tr("Minimap and chat"))
    Check(1, ns.Tr("Show the minimap button"), function() return not S().minimap.hide end, function(v) S().minimap.hide = not v end,
        ns.Tr("Drag it around the minimap. The entry in the addon tray by the minimap stays either way."))
    Check(2, ns.Tr("Message in chat when you log in"), function() return S().chatLogin end, function(v) S().chatLogin = v end)

    Page("selling")
    Head(ns.Tr("Auction house scans"))
    Check("full", ns.Tr("Scan by itself when I open an auction house (15+ minutes since the last scan, or first today)"),
        function() return S().autoScan end, function(v) S().autoScan = v end,
        ns.Tr("Waits 2 seconds and shows a small bar by the auction house window: click it to skip or cancel. The game allows one full scan about every 15 minutes."))
    Check("full", ns.Tr("Put GoldCraftForever's auction house buttons in a row under it, not down its right side"),
        function() return ns.AHButtonsBelow() end,
        function(v) S().ahButtons = v and "below" or "right"; ns.LayoutAHButtons() end,
        ns.Tr("Done by itself when AuctionMaster is installed, so the buttons don't cover its panel."))
    Check("full", ns.Tr("Show the sell panel beside the auction house"), function() return S().sellPanel ~= false end, function(v) S().sellPanel = v end,
        ns.Tr("Your bags with what to do with each item, the price to post at and what you'd keep. Click an item to put it in the game's sell panel."))
    Check("full", ns.Tr("Play a sound when a scan finishes"), function() return S().scanSound ~= false end, function(v) S().scanSound = v end,
        ns.Tr("A coin clink once a full scan is saved, so you can do something else while it runs."))
    Check("full", "Play a sound when a price alert matches", function() return S().alertSound ~= false end, function(v) S().alertSound = v end,
        ns.Tr("Price alerts (Alt-click an item in the Market tab) always print a chat line; this adds a sound."))
    Check("full", ns.Tr("Remind me in chat when my last AI export is over a week old"), function() return S().exportReminder end, function(v) S().exportReminder = v end,
        ns.Tr("The Export button in the window's title bar (or /swm export) makes a report of your week to paste into an AI chat."))

    Head(ns.Tr("Prices and verdicts"))
    local basis = Button(1, 240, "", function() S().saleBasis = S().saleBasis == "depth" and "min" or "depth"; Changed() end,
        ns.Tr("Lowest: the cheapest listing right now (cautious). Average: the average of the cheapest 20% listed, so one underpriced listing can't drag it down."))
    basis.label = function() return ns.Tr("Sale price: ") .. (S().saleBasis == "depth" and ns.Tr("average of cheapest 20%") or ns.Tr("lowest listing")) end
    local rules = Button(2, 200, "", function()
        local i = 1
        for k, r in ipairs(RULESETS) do if r == S().ruleset then i = k end end
        S().ruleset = RULESETS[i % #RULESETS + 1]; Changed()
    end, ns.Tr("Which Forever ruleset you play. Each ruleset has its own auction houses."))
    rules.label = function() return ns.Tr("Ruleset: ") .. S().ruleset end
    local house = Button(1, 240, "", function()
        local i = 1
        for k, o in ipairs(OVERRIDES) do if (o or nil) == S().houseOverride then i = k end end
        S().houseOverride = OVERRIDES[i % #OVERRIDES + 1] or nil
    end, ns.Tr("Normally the addon works out which auction house you're at. Override it only if it gets it wrong."))
    house.label = function() return ns.Tr("Auction house: ") .. (S().houseOverride or ns.Tr("detect automatically")) end
    Check(2, ns.Tr("Craft sub-materials when cheaper"), function() return S().craftSub end, function(v) S().craftSub = v end)
    Slider(1, ns.Tr("Craft margin"), 0, 0.5, 0.05, function() return S().craftMargin end, function(v) S().craftMargin = v; Changed() end, Pct)
    Slider(2, ns.Tr("Disenchant margin"), 0, 0.5, 0.05, function() return S().deMargin end, function(v) S().deMargin = v; Changed() end, Pct)
    Slider(1, ns.Tr("Prices count as old after (hours)"), 1, 72, 1, function() return S().staleHours end, function(v) S().staleHours = v; Changed() end)
    Slider(2, ns.Tr("Few listed warning below"), 1, 20, 1, function() return S().thinQty end, function(v) S().thinQty = v; Changed() end)
    Check("full", ns.Tr("Subtract the deposit you're likely to lose"), function() return S().depositRisk end, function(v) S().depositRisk = v end,
        ns.Tr("Listing deposits are lost when an auction doesn't sell. With this on, sale values drop by deposit x chance it won't sell (from your ledger, or 50%)."))

    local tvLabel = W.FS(parent, "GameFontHighlightSmall")
    tvLabel:SetPoint("TOPLEFT", 16, y - 4)
    tvLabel:SetText(ns.Tr("My time is worth (per hour):"))
    local tvBox = W.EditBox(parent, 90, nil, nil, function(text) S().timeValue = ns.ParseMoney(text); Changed() end, "InputBoxTemplate")
    tvBox:SetPoint("LEFT", tvLabel, "RIGHT", 10, 0)
    tvBox:HookScript("OnEditFocusLost", function(box) S().timeValue = ns.ParseMoney(box:GetText()); Changed() end)
    function tvBox:Refresh()
        if self:HasFocus() then return end
        self:SetQuietly(S().timeValue and ns.MoneyShort(S().timeValue, true) or "")
        local v, src = ns.Ledger.TimeValue()
        tvBox.note:SetText(S().timeValue and "" or (v and (ns.Tr("Empty = from your ledger: about ") .. ns.Money(v, true) .. ns.Tr("/hour")) or (ns.Tr("Empty = from your ledger (") .. tostring(src) .. ")")))
    end
    tvBox.note = W.FS(parent, "GameFontDisableSmall")
    tvBox.note:SetPoint("LEFT", tvBox, "RIGHT", 10, 0)
    W.Tip(tvBox, ns.Tr("What your time is worth"), ns.Tr("Used to decide whether to buy materials or gather them yourself. Leave it empty to use your ledger: net auction and vendor earnings per money-making hour (gathering, crafting, trading) over the last 7 days. Dungeons, questing and AFK don't count. Type an amount like 50s or 2g to set it yourself."))
    widgets[#widgets + 1] = tvBox
    y = y - 30

    -- gold goals (shown on Home)
    local function GoalBox(label, key, x, tipText)
        local l = W.FS(parent, "GameFontHighlightSmall")
        l:SetPoint("TOPLEFT", x, y - 4)
        l:SetText(label)
        local box = W.EditBox(parent, 80, nil, nil, function(text) S()[key] = ns.ParseMoney(text); Changed() end, "InputBoxTemplate")
        box:SetPoint("LEFT", l, "RIGHT", 10, 0)
        box:HookScript("OnEditFocusLost", function(b) S()[key] = ns.ParseMoney(b:GetText()); Changed() end)
        function box:Refresh()
            if self:HasFocus() then return end
            self:SetQuietly(S()[key] and ns.MoneyShort(S()[key], true) or "")
        end
        W.Tip(box, label, tipText)
        widgets[#widgets + 1] = box
    end
    GoalBox(ns.Tr("Daily gold goal:"), "goalDay", 16, ns.Tr("Net gold (sales minus purchases) to aim for each server day. Shown on Home. Empty = no goal."))
    GoalBox(ns.Tr("Weekly gold goal:"), "goalWeek", 280, ns.Tr("Net gold to aim for each week (weeks start on the Tuesday reset). Shown on Home. Empty = no goal."))
    y = y - 30
    GoalBox(ns.Tr("Spend at most per auction house visit:"), "ahSpendCap", 16, ns.Tr("Counts what you spend (buying and deposits) each time you open an auction house, and warns you at 80% and when you reach it. Empty = no limit. The game's own Buy button still works: this only warns."))
    y = y - 30

    Page("sharing")
    Head(ns.Tr("Sharing scans"))
    Check("full", "Sync and share automatically (friends and Community prices)", function() return S().sharing.live == true end, function(v) S().sharing.live = v end,
        "Off (default, smoothest): nothing is sent or asked for on its own. Scans people send you are saved and come in with your next auction house scan, which also asks once for a newer scan of the other houses. The Sync button on the Friends tab still works. On: syncs with friends when you log in, sends your new scans to friends and Community prices, and answers their requests.")
    Head(ns.Tr("Community prices"))
    Check("full", "Share and receive auction prices with other GoldCraftForever users", function() return S().sharing.community ~= false end, function(v) ns.Friends.SetCommunity(v) end,
        "Only what an auction house scan sees: item prices, how many are listed, and the sales estimates made from comparing scans. Never your bags, bank, gold, recipes, characters, farming, ledger or anything else. Everyone's Sells/day and prices fill in faster. Your character name is visible to the addon that receives it, like any message.")
    Check("full", "Show my character name on scans I share (so people can thank me)", function() return S().sharing.shareName ~= false end, function(v) S().sharing.shareName = v end,
        "Off: people who get your scans see \"a GoldCraftForever user\" instead of your name, and get no Thank button.")
    Check("full", "Import scans people share with me straight away", function() return S().sharing.autoImport == true end, function(v) S().sharing.autoImport = v end,
        "Off (best for a smooth game): scans from friends and Community prices wait for your next auction house scan, or the Import button when you open the window. On: they're added as they arrive, which recalculates prices each time.")

    Head(ns.Tr("GoldCraft Companion"))
    Check("full", "Use prices from the GoldCraft Companion app", function() return S().useCompanion ~= false end, function(v) S().useCompanion = v; ns.Fire("PRICES_UPDATED") end,
        "The Companion (a free Windows app, spawnframe.dev/goldcraft) writes a small data addon, GoldCraftForever_Data, with the freshest price anyone has for each item, a long-term usual price and sales a day. They fill in where your own scans are older or missing; your own newer scans always win. New Companion data shows after /reload or logging in.")

    Page("selling")
    Head(ns.Tr("Today's plan"))
    Slider(1, ns.Tr("Share of a day's sales to aim for"), 0.10, 0.50, 0.05, function() return S().planShare or 0.20 end, function(v) S().planShare = v end, Pct)
    Slider(2, ns.Tr("Most crafts of one recipe"), 5, 50, 5, function() return S().planCrafts or 20 end, function(v) S().planCrafts = v end)
    Slider(1, ns.Tr("Recipes per plan"), 1, 4, 1, function() return S().planRecipes or 2 end, function(v) S().planRecipes = v end)
    Slider(2, ns.Tr("Most steps"), 6, 20, 1, function() return S().planSteps or 12 end, function(v) S().planSteps = v end)
    Check(1, "Budget from all my characters' gold", function() return S().planAllGold end, function(v) S().planAllGold = v end,
        "Off: only this character's gold. Either way, \"Always keep\" from the Budget tab is left alone.")
    Check(2, "Include selling what I hold", function() return S().planSells ~= false end, function(v) S().planSells = v end,
        "Post things you hold that are selling well above usual, if the Materials tab says SELL (not HOLD, SAVE UP or KEEP).")
    Check("full", "Send my new scans to online friends right away", function() return S().sharing.pushScans ~= false end, function(v) S().sharing.pushScans = v end,
        "Right after each scan, its prices go to friends on your Friends list who are online, so every house stays fresh for everyone. Only that house's prices are sent. Needs Sync and share automatically.")
    Check("full", "Keep scanning while the auction house is open (every 15 minutes)", function() return S().autoRescan ~= false end, function(v) S().autoRescan = v end,
        "While you stay at the auction house, another scan starts by itself every 15 minutes, the game's limit. The skip bar still shows.")

    Head(ns.Tr("Crafting window and costs"))
    Check(1, "Card on top of the profession window", function() return S().profCard ~= false end, function(v) S().profCard = v; if ns.ProfCard then ns.ProfCard.Draw() end end,
        ns.Tr("For the recipe you select: materials cost, sale price, profit, gold per hour, sells per day, what you're short of, what yours cost and today's plan."))
    -- LOCAL MODIFICATION: the profession and trainer window tags (Crafting/ProfessionTags.lua)
    -- LOCAL MODIFICATION (2026-12-03): Crafting/ProfessionTags.lua, PT.ProfitTier
    Check("full", "Profit dots on recipe names at max skill (300)", function() return S().profProfitColors ~= false end, function(v) S().profProfitColors = v end,
        "Once a profession is at 300, skill-up colors don't matter: names turn white with a colored dot in front showing how profitable each recipe is. Orange best, purple great, blue good, green fine, white thin profit, grey a loss. Hover a recipe in the sorted list for its rating.")
    Check(2, "Profit tag on each recipe in the profession window", function() return S().profRowTags ~= false end, function(v) S().profRowTags = v end,
        "A tag on every recipe row: profit when you buy the materials (green), a loss (red), or ? when a price is missing. /cf tag profit | margin | both | off picks what it shows.")
    Check(1, "Reagent prices in the profession window", function() return S().profReagentPrices ~= false end, function(v) S().profReagentPrices = v end,
        "Under each reagent of the selected recipe: what it costs for one craft. Green when it's cheap today, orange when it's high, against its usual price.")
    Check(2, "Profit tags at profession trainers", function() return S().trainerRowTags ~= false end, function(v) S().trainerRowTags = v end,
        "The same tag on every recipe a profession trainer offers, so you see what's worth learning first.")
    Check(1, "Reagent tooltip: most it may cost for the open recipe", function() return S().profReagentMax ~= false end, function(v) S().profReagentMax = v end,
        "With a recipe open, a reagent's tooltip shows the highest price it can have before the craft stops making a profit.")
    Check(2, "Warn when listing below break-even", function() return S().breakEvenWarn ~= false end, function(v) S().breakEvenWarn = v end,
        ns.Tr("At the auction house, a line under the window says when the price you're about to list at won't get back what yours cost (after the cut)."))
    Check(1, "Warn when listing below vendor price", function() return S().vendorFloorWarn ~= false end, function(v) S().vendorFloorWarn = v end,
        ns.Tr("At the auction house, a line under the window says when a vendor would pay more than you'd get after the cut. GoldCraftForever's own Post and repost prices never go below it."))
    Check(2, "Open auction mail button at the mailbox", function() return S().mailOpener ~= false end, function(v) S().mailOpener = v end,
        ns.Tr("A button beside the mailbox takes the money and items from auction house mail in one go. Player mail is left alone."))
    -- LOCAL MODIFICATION: Crafting/ProfessionSize.lua
    Check("full", "Larger profession window you can resize", function() return S().profResize ~= false end,
        function(v) S().profResize = v; ns.Fire("SETTINGS_CHANGED") end,
        "The game's profession window opens larger, with the extra width given to the recipe list so names aren't cut off by the cost, sale price and profit beside them. Drag its bottom right corner to resize; right-click the corner for the default size.")

    Page("tooltips")
    Head(ns.Tr("Tracker and Trade chat"))
    Check(1, "Open the tracker at the auction house", function() return S().trackerAtAH ~= false end, function(v) S().trackerAtAH = v end,
        ns.Tr("When today's plan, your shopping list or your tracked items still need something. /swm track toggles it any time."))
    Check(2, "Watch Trade chat for deals", function() return S().tradeChat ~= false end, function(v) S().tradeChat = v end,
        ns.Tr("WTS posts under the auction house price, and WTB posts for things you have or can make. /swm trade shows them."))
    Check("full", "Tell me in chat when a Trade deal or customer shows up", function() return S().tradeChatNotify ~= false end, function(v) S().tradeChatNotify = v end)

    Page("window")
    Head(ns.Tr("Other addons"))
    Check(1, "Use Auctionator / TSM prices when I have no scan", function() return S().extPrices ~= false end, function(v) S().extPrices = v; ns.Fire("PRICES_UPDATED") end,
        ns.Tr("Only for items none of your scans (or friends') has. Marked as rough, and never used for sales rates or trends. Neither addon is needed."))
    local first = Button(2, 200, "", function() S().extFirst = S().extFirst == "TSM" and "Auctionator" or "TSM"; ns.Fire("PRICES_UPDATED") end,
        ns.Tr("When both are installed, which one to ask first."))
    first.label = function() return ns.Tr("Ask first: ") .. (S().extFirst == "TSM" and "TSM" or ns.Tr("Auctionator")) end
    Check("full", "With Mastercraft installed, keep the short tooltip to what it doesn't show", function() return S().hideDupes ~= false end, function(v) S().hideDupes = v end,
        ns.Tr("Mastercraft already shows your characters' counts and the vendor price; this leaves those out of GoldCraftForever's short tooltip."))
    Check("full", "Show on broker bars (Titan Panel, ElvUI, Bazooka...)", function() return S().useBroker end, function(v) S().useBroker = v; if v then ns.OtherAddons.SetupBroker() else ns.Print(ns.Tr("Type /reload to remove it from broker bars.")) end end,
        "Off by default so there's only one GoldCraftForever button. Turn on if you use a broker bar; minimap button collectors may show it as a second button.")
    Check("full", ns.Tr("Minimap button through LibDBIcon (for minimap button collectors)"), function() return S().useDBIcon end, function(v) ns.OtherAddons.UseDBIcon(v) end,
        ns.Tr("Only works when another addon has loaded LibDBIcon. Replaces GoldCraftForever's own minimap button."))

    Page("selling")
    Head(ns.Tr("Selling"))
    -- the house this character sells at; Auto = where it posted most in the last 30 days
    local homeBtn = Button("full", 380, "", function()
        local order = { "auto" }
        for _, h in ipairs(ns.TradeHouses()) do order[#order + 1] = h end
        local cur, nextOne = S().homeHouse or "auto", order[1]
        for i, k in ipairs(order) do if k == cur then nextOne = order[i % #order + 1] end end
        S().homeHouse = nextOne
        Changed()
    end, "Home auction house: where this character sells. Auto: the house it posted the most auctions at in the last 30 days (before it has posted, the last house it used). Or pick one.")
    homeBtn.label = function()
        local pick = S().homeHouse or "auto"
        if pick == "auto" then return ns.Tr("Home auction house: ") .. ns.Tr("Auto") .. " (" .. ns.Tr(ns.HomeHouse() or "?") .. ")" end
        return ns.Tr("Home auction house: ") .. ns.Tr(pick)
    end
    local MODES = { home = "my home auction house", margin = "home, unless another pays more", best = "all auction houses I've scanned" }
    local where = Button("full", 460, "", function()
        local m = S().sellWhere or "home"
        S().sellWhere = (m == "home" and "margin") or (m == "margin" and "best") or "home"
        Changed()
    end, "What SELL, HOLD, VENDOR and the sale prices are based on. My home auction house (default): only prices there, so the advice fits where you actually post. Home, unless another pays more: another house wins when it pays the margin below more and the item is known to sell there. All auction houses I've scanned: whichever house pays most.")
    where.label = function() return ns.Tr("Base sell advice on: ") .. ns.Tr(MODES[S().sellWhere or "home"] or MODES.home) end
    Slider(1, ns.Tr("Another house must pay this much more"), 0.10, 1.00, 0.05, function() return S().sellOtherMargin or 0.25 end, function(v) S().sellOtherMargin = v; Changed() end, Pct)
    Check("full", "Patient: only call SELL when the price is at least 10% over its usual price", function() return S().patient end, function(v) S().patient = v; ns.Fire("RULES_UPDATED") end,
        ns.Tr("Otherwise the Materials tab says HOLD. Item rules (Don't sell, Ignore) are set with the Rule button in the Market tab or /swm rule."))

    Page("bags")
    Head(ns.Tr("Bags"))
    Check("full", ns.Tr("Use GoldCraftForever bags (B and the bag buttons open them)"), function() return ns.BagWindow.Enabled() end,
        function(v) S().bags.use = v; ns.Print(ns.Tr("Bags: type /reload to switch.")) end,
        ns.Tr("Turn off to keep Bagnon, BagSmith or the game's own bags. Off by default when another bag addon is installed. The Bags tab works either way. Takes a /reload."))
    Check(1, ns.Tr("Show what each stack is worth"), function() return S().bags.showValue ~= false end, function(v) S().bags.showValue = v; Changed() end)
    Check(2, ns.Tr("Badges on items (SELL, HOLD, CRAFT, PLAN)"), function() return S().bags.badges ~= false end, function(v) S().bags.badges = v; Changed() end)
    Check(1, ns.Tr("Show empty slots"), function() return S().bags.showEmpty ~= false end, function(v) S().bags.showEmpty = v; Changed() end)
    Slider(2, ns.Tr("Bag window columns"), 6, 16, 1, function() return S().bags.cols or 10 end, function(v) S().bags.cols = v; S().bags.size, S().bags.bankSize = nil, nil; Changed() end)
    Check(1, ns.Tr("Glow on items picked up since you last looked"), function() return S().bags.newGlow ~= false end, function(v) S().bags.newGlow = v; Changed() end,
        ns.Tr("The glow stops when you point at the item or close the bags."))
    -- LOCAL MODIFICATION: the game's own window look for the bag window
    Check("full", "Bag window looks like the game's own bags (takes a /reload)", function() return S().bags.style ~= "gcf" end,
        function(v) S().bags.style = (not v) and "gcf" or nil; ns.Print(ns.Tr("Type /reload to change the bag window's look.")) end,
        "The game's dark window and stone border, its empty-slot art, and no SELL / HOLD badge repeated on every icon in Sections (the group title says it). Off: GoldCraftForever's leather look.")
    Button("full", 240, ns.Tr("Reset bag order"), function()
        ns.BagData.ResetOrder()
        ns.Print(ns.Tr("Bag groups are back in their default order, and hidden groups show again."))
    end, ns.Tr("Puts every group in the bag window, bank window and Bags tab back in its default order and shows any you hid. Your order is otherwise kept for good, across reloads and logins."))

    Head(ns.Tr("Item locks"))
    Check(1, ns.Tr("Buy locked items back if they get sold"), function() return S().autoBuyback end, function(v) S().autoBuyback = v end,
        ns.Tr("If a locked item is sold (by a misclick or a junk-selling addon), buy it straight back. If the game won't allow that, a button appears instead."))
    Check(2, ns.Tr("Alt + left-click in bags to lock"), function() return S().altClickLock end, function(v) S().altClickLock = v end,
        ns.Tr("Works in the default bags and Bagnon. There's also a key binding: Lock/unlock the item under the mouse."))
    Check("full", ns.Tr("List locked items when I open a merchant"), function() return S().lockReminder end, function(v) S().lockReminder = v end)

    Page("tooltips")
    Head(ns.Tr("Tooltips"))
    Check("full", ns.Tr("Short tooltips: auction price, vendor price and how many you have (hold Shift for everything)"),
        function() return S().tipCompact end, function(v) S().tipCompact = v end)
    Check("full", ns.Tr("At profession trainers: crafting cost, profit and sales a day of each recipe"),
        function() return S().trainerTooltip ~= false end, function(v) S().trainerTooltip = v end)
    local tipNote = W.FS(parent, "GameFontDisableSmall")
    tipNote:SetPoint("TOPLEFT", 44, y + 4)
    tipNote:SetText(ns.Tr("What holding Shift (or turning short tooltips off) shows:"))
    y = y - 16
    for _, sec in ipairs(ns.TIP_SECTIONS) do
        Check("full", sec.label:sub(1, 1):upper() .. sec.label:sub(2), function() return S().tip[sec.key] end, function(v) S().tip[sec.key] = v end)
    end

    Page("window")
    Head(ns.Tr("Help"))
    Button(1, 180, ns.Tr("Replay the tutorial"), function() ns.UI:Show(); ns.Tutorial.Start() end)
    Button(2, 180, ns.Tr("What's new"), function() ns.WhatsNew.Show() end)
    local note = W.FS(parent, "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 16, y - 4)
    note:SetWidth(540)
    note:SetWordWrap(true)
    note:SetJustifyH("LEFT")
    note:SetText(ns.Tr("Key bindings: Options > Keybindings > AddOns > GoldCraftForever.\nCommands: type /swm help in chat."))
    y = y - 40

    Page("window")
    for key, child in pairs(pages) do child:SetHeight(-(ys[key] or -8) + 10) end
    return widgets
end

-- One scroll area with a row of tabs above it; each tab shows its own page. `extra` adds tabs
-- that aren't settings pages (the standalone window's Support tab): { key, label, frame }.
local function Scrolling(host, extra)
    local sf = CreateFrame("ScrollFrame", nil, host, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 4, -34)
    sf:SetPoint("BOTTOMRIGHT", -28, 4)
    local pages = {}
    for _, pg in ipairs(SP.PAGES) do
        local child = CreateFrame("Frame", nil, sf)
        child:SetWidth(580)
        child:Hide()
        pages[pg.key] = child
    end
    local widgets = Build(pages)
    -- Fill every control with its current value. Each one on its own, so one problem can't leave
    -- the rest blank; problems are reported with /swm debug on.
    local function RefreshAll()
        for _, w in ipairs(widgets) do
            if w.Refresh then
                local ok, err = pcall(w.Refresh, w)
                if not ok then ns.Debug("settings refresh: " .. tostring(err)) end
            end
        end
    end

    local tabs, all = {}, {}
    for _, pg in ipairs(SP.PAGES) do all[#all + 1] = pg end
    for _, pg in ipairs(extra or {}) do all[#all + 1] = pg end
    function host:ShowTab(key)
        local isExtra
        for _, pg in ipairs(extra or {}) do
            pg.frame:SetShown(pg.key == key)
            if pg.key == key then isExtra = true end
        end
        if not isExtra and not pages[key] then key = "window" end
        sf:SetShown(not isExtra)
        for k, child in pairs(pages) do child:SetShown(k == key) end
        if pages[key] then
            sf:SetScrollChild(pages[key])
            sf:SetVerticalScroll(0)
            SP.tab = key
        end
        for _, b in ipairs(tabs) do
            b:SetText(b.key == key and ("|cffffd100" .. ns.Tr(b.text) .. "|r") or ns.Tr(b.text))
        end
        host.tab = key
    end
    local x = 8
    for i, pg in ipairs(all) do
        local w = math.max(70, (pg.width or 0))
        local b = W.Button(host, w, ns.Tr(pg.title), function() host:ShowTab(pg.key) end)
        b:SetPoint("TOPLEFT", x, -4)
        x = x + w + 4
        b.key, b.text = pg.key, pg.title
        tabs[i] = b
    end
    host.tabs = tabs
    host:ShowTab(SP.tab or "window")

    RefreshAll()
    host:HookScript("OnShow", RefreshAll)
    sf:HookScript("OnShow", RefreshAll)
    host.OnRefresh = RefreshAll -- the game's Options panel calls this when it opens our page
    ns.Listen("SETTINGS_CHANGED", function() if host:IsVisible() then RefreshAll() end end)
    SP.built[#SP.built + 1] = widgets
    SP.refreshers = SP.refreshers or {}
    SP.refreshers[#SP.refreshers + 1] = RefreshAll
    return sf
end

-- in the game's Options menu
table.insert(ns.onLoad, function()
    if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    local panel = CreateFrame("Frame")
    panel.name = ns.BRAND or "GoldCraftForever" -- LOCAL MODIFICATION
    Scrolling(panel)
    local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, panel, "GoldCraftForever")
    if ok and cat then
        Settings.RegisterAddOnCategory(cat)
        SP.category = cat
    end
end)

-- standalone window
function SP.Open()
    if not SP.frame then
        local f = CreateFrame("Frame", "GoldCraftForeverSettings", UIParent, "BackdropTemplate")
        SP.frame = f
        if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropColor(0.04, 0.04, 0.06, 0.96); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 1) end
        if ns.Skin and ns.Skin.On() and f.SetBackdrop then f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 }); f:SetBackdropColor(0.04, 0.03, 0.02, 0.6); f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1); ns.Skin.Leather(f) end
        f:SetSize(640, 560)
        f:SetPoint("CENTER", 0, 20)
        W.Layered(f)
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 0, 0)
        -- Support tab (its own page, next to the settings tabs)
        local support = CreateFrame("Frame", nil, f)
        support:SetPoint("TOPLEFT", 6, -58)
        support:SetPoint("BOTTOMRIGHT", -6, 6)
        support:Hide()
        f.supportPage = support
        ns.Support.Build(support)
        local inner = CreateFrame("Frame", nil, f)
        inner:SetPoint("TOPLEFT", 6, -24)
        inner:SetPoint("BOTTOMRIGHT", -6, 6)
        Scrolling(inner, { { key = "support", title = "Support", frame = support } })
        f.settingsPage = inner
        f.tabs = inner.tabs
        tinsert(UISpecialFrames, "GoldCraftForeverSettings")
        f:Hide()
    end
    if SP.frame:IsShown() and not SP.wantPage then SP.frame:Hide() else
        SP.frame:Show()
        SP.ShowPage(SP.wantPage or SP.page or "settings")
        SP.wantPage = nil
        for _, fn in ipairs(SP.refreshers or {}) do fn() end
    end
end

-- "settings" = the last settings tab you looked at; "support" or a tab key ("bags"...) = that tab
function SP.ShowPage(page)
    local f = SP.frame
    if not f then return end
    if page == "settings" then page = SP.tab or "window" end
    SP.page = page
    f.settingsPage:ShowTab(page)
end

-- /swm support: the standalone window on its Support tab
function SP.OpenSupport()
    SP.wantPage = "support"
    SP.Open()
end
