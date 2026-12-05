-- GoldCraftForever: first-time walkthrough
-- Runs the first time the window opens. Replay any time: the ? button, Settings, or /swm tutorial.
-- Each step switches to the right tab, outlines a part of the window and explains it.
local _, ns = ...
local W = ns.Widgets

local T = { active = false, step = 1 }
ns.Tutorial = T

local function F() return ns.UI.frame end
local function Tab(key) return ns.UI.tabs[key] end

local STEPS = {
    { title = "Welcome to GoldCraftForever",
      text = "This short tour shows where everything is. Use Next and Back, or Close to stop. You can replay it any time with the ? button at the top of the window.",
      target = function() return F() end },
    { title = "1. Scan the auction houses",
      text = "Prices come from scanning. Stand at an auction house and click Scan AH here (or GCF Scan next to the auction house). Each house can only be read where you stand: your faction's, and the Neutral one in Gadgetzan, Booty Bay or Everlook. The ages here go white -> yellow -> orange -> red as they get old.",
      target = function() return F().status end, tab = "home" },
    { title = "1b. Home",
      text = "Your day at a glance: hours played, net gold and gold per hour, today vs yesterday vs your average day (days start at server midnight, so friends share the same days). Set gold goals in Settings (Selling tab) to track them here. Below: this week's chart, your best sellers, and up to 5 things to do next (crafts, flips, moves between houses, recipes you're one material away from, ready cooldowns). Click one to go there.",
      target = function() return Tab("home").tiles[1] end, tab = "home" },
    { title = "2. The sections",
      text = "Down the left side.  Home: your day and week.  Professions: what every recipe earns, the cheapest way to level, and sell or disenchant.  Market: prices, trends and farming.  Materials: what to do with what you own.  Shopping: your crafting queue and shopping list.  Budget: what to craft with the gold you have.  Bags: everything you own, with advice.  Ledger: what actually sold.  Friends: share scans.",
      target = function() return F().tabButtons[1] end, tab = "home" },
    { title = "3. Pick a profession",
      text = "Every profession is listed, yours first, so you can see whether another one would earn more. The box next to it filters recipes by name.",
      target = function() return Tab("recipes").profBtn end, tab = "recipes" },
    { title = "4. The recipe list",
      text = "Cost to buy, cost if you farm the materials yourself (farming is free), what it sells for, and the profit both ways. Click a column title to sort. Gray recipes aren't learned yet: the All recipes button switches to only learned or only not learned. Tick \"I have materials\" to see only what you can start on now. Marks after a price: ! few listed, ? far from its usual price, ~ old scan. Right-click a recipe to queue it.",
      target = function() return Tab("recipes").list end, tab = "recipes" },
    { title = "5. Recipe details",
      text = "Every material with its price at each house, where to learn the recipe and what that costs (and how many crafts until it pays for itself), who knows it, and plain answers about profit. Click a material to see what else it makes. Set how many and click Add to queue.",
      target = function() return Tab("recipes").detail end, tab = "recipes" },
    { title = "5b. Budget",
      text = "Type how much gold you want to spend (or leave it empty to use what this character has) and press Calculate. You get the most profitable crafts you can afford, using what's in your bags and bank first. Queue this plan sends it to the Shopping tab.",
      target = function() return Tab("budget").budgetBox end, tab = "budget" },
    { title = "6. Materials",
      text = "Have a stack of something? Find it here (or Shift-click it from your bags into the box). You'll see what one is worth crafted into each recipe, and a clear CRAFT or SELL answer.",
      target = function() return Tab("materials").search end, tab = "materials" },
    { title = "6b. Market",
      text = "Prices and trends for every crafting item you've scanned: the usual price, how much it changed, and how many sell per day. Click an item for a chart of its price at each house, with bars for sales. Filter to Staples for raw materials with their 30-day trend. Tick \"Farmable only\" to see which raw materials earn the most gold per hour to gather and sell. Opening an auction house scans it by itself (Settings). Alt-click an item to set a price alert: you'll be told when a scan finds it cheap enough to buy or dear enough to sell.",
      target = function() return Tab("market").list end, tab = "market" },
    { title = "7. Shopping",
      text = "Your crafting queue and everything it needs: what's in your bags, what's on your alts (mail it over), what's left to get, and whether to buy it or gather it yourself (from your measured gathering speed and what your time earns). With the auction house open, double-click a material to search for it. Crafting counts the queue down.",
      target = function() return Tab("shopping").queue end, tab = "shopping" },
    { title = "8. Leveling",
      text = "The cheapest route from your skill to a target, using the real skill-up chances. Queue the whole route with one click and the Shopping tab makes the list.",
      target = function() return Tab("leveling").list end, tab = "leveling" },
    { title = "9. Disenchant",
      text = "If one of your characters has Enchanting: every green, blue and purple item in your bags with SELL or DISENCHANT. The odds get more accurate as you disenchant.",
      target = function() return Tab("disenchant").list end, tab = "disenchant" },
    { title = "9b. Bags",
      text = "Your bags with a badge on what to sell, hold or craft and what each stack is worth. The bag window (your bag key, or this button) shows every slot in its real place like the game's bags; Sections groups them instead, and you can drag groups into the order you like or hide them. Clean up stacks and sorts your bags. The bank works the same way.",
      target = function() return Tab("bags").search end, tab = "bags" },
    { title = "10. Ledger",
      text = "Open your mailbox after selling and the ledger records what sold, what you bought and what came back, plus your gold across characters.",
      target = function() return Tab("ledger").items end, tab = "ledger" },
    { title = "11. Friends",
      text = "Add friends who also use the addon (character name, or BattleTag for cross-faction) and press Sync to share scans, so all three auction houses stay fresh. Sharing never happens on its own unless you turn it on in Settings (Sharing tab). Scans people send you wait and come in with your next auction house scan, or with Import on the strip under the window.",
      target = function() return Tab("friends").nameBox end, tab = "friends" },
    { title = "12. Window buttons",
      text = "Export: a report of your week to paste into Claude, ChatGPT or another AI for advice.   !  what's new.   _  mini mode: a small window showing a short version of the tab you're on.   gear  settings (in tabs: Window, Selling, Bags, Sharing, Tooltips, Support).   ?  this tour.  Drag the bottom-right corner to resize the window. The window opens on the tab that fits where you are: Market at an auction house, Recipes at a profession, and so on.",
      target = function() return F().exportBtn end, tab = "home", wide = true },
    { title = "All set",
      text = "The minimap button (and the addon tray by the minimap) opens the window: right-click for a menu (settings, mini mode, AI export, this tour), Shift-click for mini mode. Hover any item in the game for prices and advice. Type /swm help for commands. Good luck and good gold!",
      target = function() return F() end, tab = "home" },
}

local function Build()
    if T.box then return end
    local hl = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    hl:SetFrameStrata("FULLSCREEN_DIALOG")
    if hl.SetBackdrop then
        hl:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
        hl:SetBackdropBorderColor(1, 0.82, 0, 1)
    end
    hl:EnableMouse(false)
    T.highlight = hl

    local box = CreateFrame("Frame", "GoldCraftForeverTutorial", UIParent, "BackdropTemplate")
    box:SetFrameStrata("FULLSCREEN_DIALOG")
    box:SetSize(360, 150)
    box:SetClampedToScreen(true)
    box:EnableMouse(true)
    if box.SetBackdrop then
        box:SetBackdrop(W.BACKDROP)
        box:SetBackdropColor(0.08, 0.06, 0.02, 0.97)
        box:SetBackdropBorderColor(1, 0.82, 0, 1)
    end
    box.title = W.FS(box, "GameFontNormalLarge")
    box.title:SetPoint("TOPLEFT", 12, -10)
    box.title:SetPoint("RIGHT", -12, 0)
    box.text = W.FS(box, "GameFontHighlight")
    box.text:SetPoint("TOPLEFT", 12, -34)
    box.text:SetPoint("RIGHT", -12, 0)
    box.text:SetWordWrap(true)
    box.text:SetJustifyV("TOP")
    box.count = W.FS(box, "GameFontDisableSmall")
    box.count:SetPoint("BOTTOMLEFT", 12, 12)
    box.close = W.Button(box, 60, "Close", function() T.Stop() end)
    box.close:SetPoint("BOTTOMRIGHT", -10, 8)
    box.next = W.Button(box, 70, "Next", function() T.Go(T.step + 1) end)
    box.next:SetPoint("RIGHT", box.close, "LEFT", -6, 0)
    box.back = W.Button(box, 60, "Back", function() T.Go(T.step - 1) end)
    box.back:SetPoint("RIGHT", box.next, "LEFT", -6, 0)
    T.box = box
end

function T.Go(i)
    if i > #STEPS then return T.Stop(true) end
    if i < 1 then i = 1 end
    T.step = i
    local st = STEPS[i]
    if st.tab then ns.UI:SelectTab(st.tab) end
    local target = st.target()
    local box, hl = T.box, T.highlight
    box:SetWidth(st.wide and 460 or 380)
    box.title:SetText(ns.Tr(st.title))
    box.text:SetText(ns.Tr(st.text))
    box.count:SetText(i .. " / " .. #STEPS)
    box.back:SetEnabled(i > 1)
    box.next:SetText(ns.Tr(i == #STEPS and ns.Tr("Finish") or ns.Tr("Next")))
    local textH = box.text.GetStringHeight and box.text:GetStringHeight() or 60
    box:SetHeight(math.max(120, textH + 80))

    hl:ClearAllPoints()
    box:ClearAllPoints()
    if target and target ~= ns.UI.frame then
        hl:SetPoint("TOPLEFT", target, "TOPLEFT", -4, 4)
        hl:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 4, -4)
        hl:Show()
        local bottom = target.GetBottom and target:GetBottom() or 400
        if bottom and bottom > (box:GetHeight() or 150) + 40 then
            box:SetPoint("TOP", target, "BOTTOM", 0, -12)
        else
            box:SetPoint("BOTTOM", target, "TOP", 0, 12)
        end
    else
        hl:Hide()
        box:SetPoint("CENTER", ns.UI.frame or UIParent, "CENTER", 0, 0)
    end
    box:Show()
end

function T.Start()
    if not (ns.UI.frame and ns.UI.frame:IsShown()) then ns.UI:Show() end
    Build()
    T.active = true
    T.Go(1)
end

function T.Stop(finished)
    T.active = false
    if T.box then T.box:Hide(); T.highlight:Hide() end
    ns.db.settings.tutorialDone = true
    if finished then ns.Print("Tutorial done. Replay it any time with the ? button or /swm tutorial.") end
end
