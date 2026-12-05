-- GoldCraftForever: mini mode — a small window that can stay open while you play
--   It shows a short version of the tab you last had open in the big window (or pick one with
--   the menu button): Home's today numbers, Recipes' best crafts you have materials for, the
--   Market item you picked, what's left on the Shopping list, your next Leveling step...
--   Ready cooldowns and scan ages are always at the bottom. Click a line to open it in the
--   big window. Opacity, scale and lock in Settings.
local _, ns = ...
local W = ns.Widgets

local M = {}
ns.Mini = M

local WIDTH, LINE_H = 340, 15

local function MS() return ns.db.settings.mini end

-- one short view per tab (filled in below), in menu order
local VIEWS, ORDER = {}, { "home", "recipes", "budget", "materials", "market", "shopping", "leveling", "disenchant", "ledger", "friends" }
local TITLES = { home = ns.Tr("Home"), recipes = ns.Tr("Recipes"), budget = ns.Tr("Budget"), materials = ns.Tr("Materials"), market = ns.Tr("Market"), shopping = ns.Tr("Shopping"),
                 leveling = ns.Tr("Leveling"), disenchant = ns.Tr("Disenchant"), ledger = ns.Tr("Ledger"), friends = ns.Tr("Friends") }

local function SavePosition(f)
    local point, _, relPoint, x, y = f:GetPoint()
    MS().point = { point, relPoint, x, y }
end

function M.Apply()
    local f = M.frame
    if not f then return end
    local s = MS()
    f:SetScale(s.scale or 1)
    f:SetAlpha(s.alpha or 1)
    if f.SetBackdropColor then f:SetBackdropColor(0.04, 0.04, 0.06, s.bgAlpha or 0.85) end
end

local function Create()
    if M.frame then return end
    local s = MS()
    local f = CreateFrame("Frame", "GoldCraftForeverMini", UIParent, "BackdropTemplate")
    M.frame = f
    f.gcfNoLeather = true -- mini mode keeps its own background opacity setting
    if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 0.9) end
    if ns.Skin and ns.Skin.On() and f.SetBackdrop then f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 }); f:SetBackdropColor(0.04, 0.03, 0.02, 0.6); f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1); if not f.gcfNoLeather then ns.Skin.Leather(f) end end
    f:SetWidth(WIDTH)
    if s.point then f:SetPoint(s.point[1], UIParent, s.point[2], s.point[3], s.point[4]) else f:SetPoint("RIGHT", -200, 100) end
    W.Layered(f)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() if not MS().locked then f:StartMoving() end end)
    f:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePosition(f) end)

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(16, 16)
    logo:SetPoint("TOPLEFT", 8, -7)
    logo:SetTexture("Interface\\AddOns\\SteamwheedleMarket\\Media\\icon")
    local title = W.FS(f, "GameFontNormalSmall")
    title:SetPoint("LEFT", logo, "RIGHT", 4, 0)
    title:SetText(ns.Tr("GoldCraftForever"))
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() M.Hide() end)
    local big = W.Button(f, 46, ns.Tr("Open"), function() ns.UI:Show(M.View()) end, ns.Tr("Open the big window"), ns.Tr("On the tab this view comes from."))
    big:SetHeight(18)
    big:SetPoint("RIGHT", close, "LEFT", 0, 0)
    f.viewBtn = W.Button(f, 92, ns.Tr("Home"), function(btn)
        local items = {}
        for _, key in ipairs(ORDER) do
            items[#items + 1] = { text = TITLES[key], checked = M.View() == key, func = function() MS().view = key; M.Draw() end }
        end
        W.PopupMenu(btn, items)
    end, ns.Tr("What mini mode shows"), ns.Tr("Mini mode shows a short version of the tab you last had open. Pick another one here."))
    f.viewBtn:SetHeight(18)
    f.viewBtn:SetPoint("RIGHT", big, "LEFT", -2, 0)

    f.lines = {}
    f:SetScript("OnShow", function() M.Draw() end)
    M.Apply()
end

local function Line(i)
    local f = M.frame
    local b = f.lines[i]
    if not b then
        b = CreateFrame("Button", nil, f)
        b:SetHeight(LINE_H)
        b:SetPoint("TOPLEFT", 10, -26 - (i - 1) * LINE_H)
        b:SetPoint("RIGHT", -10, 0)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.left = W.FS(b, "GameFontHighlightSmall")
        b.left:SetPoint("LEFT", 0, 0)
        b.left:SetPoint("RIGHT", -80, 0)
        if b.left.SetWordWrap then b.left:SetWordWrap(false) end
        b.right = W.FS(b, "GameFontHighlightSmall", "RIGHT")
        b.right:SetPoint("RIGHT", 0, 0)
        b:SetScript("OnClick", function(self) if self.onClick then self.onClick() end end)
        f.lines[i] = b
    end
    b:Show()
    return b
end

-- Best known crafts across every profession your characters have, by profit buying
function M.BestCrafts(n)
    local out = {}
    for id in pairs(ns.AllRecipes()) do
        if ns.AnyCharKnows(id) then
            local e = ns.Profit.Recipe(id)
            if e and e.profitBuy and e.profitBuy > 0 then out[#out + 1] = e end
        end
    end
    table.sort(out, function(a, b) if a.profitBuy ~= b.profitBuy then return a.profitBuy > b.profitBuy end; return a.id < b.id end)
    while #out > n do table.remove(out) end
    return out
end

-- One short view per tab. Each returns nothing; it calls Add(left, right, onClick) for its lines.

function VIEWS.home(Add)
    local t = ns.Insights.Compare()
    Add(W.GOLD .. ns.Tr("Today|r  ") .. string.format(ns.Tr("%.1f h played"), t.played / 3600), ns.Signed(t.net, true), function() ns.UI:Show("home") end)
    Add(ns.Tr("  per hour played"), t.perPlayed and ns.MoneyShort(t.perPlayed, true) or W.Gray("-"))
    Add(ns.Tr("  per money-making hour"), t.perWork and ns.MoneyShort(t.perWork, true) or W.Gray("-"))
    local g = ns.Opportunities.Goals()
    if g.day then Add(ns.Tr("  daily goal"), math.floor(math.max(0, g.day.share) * 100 + 0.5) .. ns.Tr("% of ") .. ns.MoneyShort(g.day.goal, true)) end
    if g.week then Add(ns.Tr("  weekly goal"), math.floor(math.max(0, g.week.share) * 100 + 0.5) .. ns.Tr("% of ") .. ns.MoneyShort(g.week.goal, true)) end
    local worth = ns.Worth.Now()
    if worth then Add("  " .. ns.L["account worth"], ns.MoneyShort(worth.total, true)) end
    local plan = ns.Plan.Get()
    local done, total = ns.Plan.Check()
    if plan and total > 0 then
        Add(W.GOLD .. ns.L["Today's plan"] .. "|r", done == total and (W.GREEN .. ns.L["all done"] .. "|r") or (done .. "/" .. total), function() ns.UI:Show("home") end)
        local st = ns.Plan.Next()
        if st then Add("  " .. ns.Plan.Text(st), nil, ns.Plan.Go(st)) end
    else
        local s = ns.Insights.Suggestions(1)[1]
        if s then Add(W.GOLD .. ns.Tr("Next|r  ") .. s.text, nil, s.go) end
    end
end

function VIEWS.recipes(Add)
    Add(W.GOLD .. ns.Tr("Best per hour, materials on hand|r"))
    local n = 0
    for _, r in ipairs(ns.Insights.Ranked()) do
        if r.hasAny then
            n = n + 1
            Add("  " .. r.e.name .. ((r.canHere or 0) > 0 and W.Gray(" x" .. r.canHere) or ""),
                r.g and r.g.perHour and (ns.MoneyShort(r.g.perHour, true) .. "/h") or ns.Signed(r.profit, true), function() ns.UI:ShowRecipe(r.id) end)
            if n >= 3 then break end
        end
    end
    local b = ns.Opportunities.Bottlenecks()[1]
    if b then Add(W.GOLD .. "Almost|r  " .. b.need .. " more " .. ns.ItemName(b.id), #b.recipes .. " recipe" .. (#b.recipes == 1 and "" or "s"), function() ns.UI:ShowRecipe(b.recipes[1].id) end) end
    if n == 0 then
        for i, e in ipairs(M.BestCrafts(3)) do Add("  " .. e.name, ns.Signed(e.profitBuy, true), function() ns.UI:ShowRecipe(e.id) end) end
        if #M.BestCrafts(1) == 0 then Add(W.Gray(ns.Tr("  nothing profitable known yet"))) end
    end
end

function VIEWS.budget(Add)
    local plan, bt, res = ns.Budget.Current()
    if not res then Add(W.Gray(ns.Tr("Press Calculate on the Budget tab to plan with your gold.")), nil, function() ns.UI:Show("budget") end); return end
    if #plan == 0 then Add(W.Gray(ns.Tr("Nothing to plan with your gold right now."))); return end
    Add(W.GOLD .. ns.Tr("With ") .. ns.MoneyShort(bt.budget, true) .. "|r  " .. bt.crafts .. ns.Tr(" crafts"), ns.Signed(bt.profit, true), function() ns.UI:Show("budget") end)
    for i, p in ipairs(plan) do
        if i > 3 then break end
        local rec = ns.GetRecipe(p.id)
        Add("  " .. (p.crafts or "?") .. " x " .. (rec and rec.n or "?"), p.profit and ns.Signed(p.profit, true) or "", function() ns.UI:ShowRecipe(p.id) end)
    end
end

function VIEWS.materials(Add)
    local tab = ns.UI.tabs.materials
    local id = tab and tab.material
    if not id then Add(W.Gray(ns.Tr("Pick a material in the Materials tab and its best use shows here.")), nil, function() ns.UI:Show("materials") end); return end
    local u = ns.Profit.Uses(id)
    Add(W.GOLD .. ns.ItemName(id) .. "|r" .. (u.have > 0 and W.Gray(ns.Tr("  you have ") .. u.have) or ""), nil, function() ns.UI:ShowUses(id) end)
    Add("  " .. ns.Profit.DescribeUses(u, true))
end

function VIEWS.market(Add)
    local tab = ns.UI.tabs.market
    local id = tab and tab.selected
    if id then
        Add(W.GOLD .. ns.ItemName(id) .. "|r", nil, function() ns.UI:Show("market"); tab:Select(id) end)
        for _, h in ipairs(ns.HOUSES) do
            local p = ns.GetPrice(id, h)
            local sr = ns.SalesRate.Rate(id, h)
            if p or sr then Add("  " .. h, (p and ns.MoneyShort(p[1], true) or "-") .. (sr and W.Gray(string.format(ns.Tr("  %.0f/day"), sr.perDay)) or "")) end
        end
        return
    end
    Add(W.GOLD .. ns.Tr("Biggest staple moves|r") .. W.Gray(ns.Tr("  (7 vs 30 days)")))
    local moves = ns.Staples.Moves("medium")
    for i, m in ipairs(moves) do
        if i > 3 then break end
        local pct = math.floor(m.trend.change * 100 + 0.5)
        Add("  " .. ns.ItemName(m.id), (pct > 0 and (W.ORANGE .. "+") or W.GREEN) .. pct .. "%|r", function() ns.UI:Show("market"); ns.UI.tabs.market:Select(m.id) end)
    end
    if #moves == 0 then Add(W.Gray(ns.Tr("  scan on a few different days to see trends"))) end
end

function VIEWS.shopping(Add)
    local list, _, tot = ns.Shopping.Build()
    local left = {}
    for _, n in ipairs(list) do if n.toBuy > 0 then left[#left + 1] = n end end
    if #left == 0 then Add(W.Gray(ns.Tr("Nothing left to buy. Queue crafts to build a list.")), nil, function() ns.UI:Show("shopping") end); return end
    Add(W.GOLD .. #left .. ns.Tr(" items to get|r"), ns.MoneyShort(tot.cost, true), function() ns.UI:Show("shopping") end)
    for i, n in ipairs(left) do
        if i > 4 then break end
        local how = n.how and n.how.verdict == "GATHER" and W.GREEN .. ns.Tr("gather|r") or (n.from and W.Gray(n.from) or "")
        Add("  " .. n.toBuy .. " x " .. ns.ItemName(n.itemID), how)
    end
end

function VIEWS.leveling(Add)
    local tab = ns.UI.tabs.leveling
    local steps = tab and tab.steps
    if not (steps and steps[1]) then Add(W.Gray(ns.Tr("Plan a route in the Leveling tab and the next step shows here.")), nil, function() ns.UI:Show("leveling") end); return end
    Add(W.GOLD .. ns.Tr("Next: ") .. (tab.profession or "") .. "|r", nil, function() ns.UI:Show("leveling") end)
    for i, st in ipairs(steps) do
        if i > 2 then break end
        Add("  " .. st.crafts .. " x " .. st.name .. W.Gray(" (" .. st.from .. "-" .. st.to .. ")"), ns.MoneyShort(st.cost, true))
    end
end

function VIEWS.disenchant(Add)
    local rows = ns.Disenchant.BagItems()
    local de, sell = 0, 0
    for _, r in ipairs(rows) do
        if r.r.verdict == "DISENCHANT" then de = de + 1 elseif r.r.verdict then sell = sell + 1 end
    end
    Add(W.GOLD .. ns.Tr("In your bags|r"), nil, function() ns.UI:Show("disenchant") end)
    Add(ns.Tr("  disenchant"), tostring(de))
    Add(ns.Tr("  sell"), tostring(sell))
end

function VIEWS.ledger(Add)
    local t = ns.Insights.Compare()
    local week = ns.Insights.Sum((function() local l = {}; for _, d in pairs(ns.Insights.Days(7)) do l[#l + 1] = d end; return l end)())
    Add(W.GOLD .. ns.Tr("Net today|r"), ns.Signed(t.net, true), function() ns.UI:Show("ledger") end)
    Add(W.GOLD .. ns.Tr("Net this week|r"), ns.Signed(week.net, true))
    Add(ns.Tr("  per money-making hour"), week.perWork and ns.MoneyShort(week.perWork, true) or W.Gray("-"))
end

function VIEWS.friends(Add)
    local any = false
    for name, f in pairs(ns.db.friends) do
        any = true
        Add("  " .. name, f.t and ns.Age(f.t) or "", function() ns.UI:Show("friends") end)
    end
    if not any then Add(W.Gray(ns.Tr("No friends sharing yet.")), nil, function() ns.UI:Show("friends") end); return end
    local ff = ns.Insights.FriendFinds()
    local r = ff.recipes[1]
    if r then Add(W.BLUE .. "[" .. r.friends[1] .. "]|r " .. r.e.name, r.g and r.g.perHour and (ns.MoneyShort(r.g.perHour, true) .. "/h") or ns.Signed(r.e.profitBuy, true), function() ns.UI:ShowRecipe(r.id) end) end
end

function M.View()
    local v = MS().view or ns.db.settings.tab
    return VIEWS[v] and v or "home"
end

function M.Draw()
    local f = M.frame
    if not (f and f:IsShown()) then return end
    local view = M.View()
    f.viewBtn:SetText(ns.Tr(TITLES[view]) .. " " .. ns.Arrow("down"))
    local i = 0
    local function Add(left, right, onClick)
        i = i + 1
        local b = Line(i)
        b.left:SetText(left or "")
        b.right:SetText(right or "")
        b.onClick = onClick
        b:EnableMouse(onClick ~= nil)
    end

    local ok, err = pcall(VIEWS[view], Add)
    if not ok then Add(W.Gray(ns.Tr("couldn't draw: ") .. tostring(err))) end

    -- always: ready cooldowns and scan ages
    for _, c in ipairs(ns.Opportunities.Cooldowns()) do
        -- LOCAL MODIFICATION (2026-12-05): a click opens the cooldown timers (all characters)
        if c.ready then Add(W.GOLD .. ns.Tr("Ready|r  ") .. c.name .. W.Gray(" " .. c.char), c.value and ns.Signed(c.value, true) or "", function() ns.CooldownTimers.Toggle() end) end
    end
    local parts = {}
    for _, h in ipairs(ns.HOUSES) do
        local t = ns.FreshestScan(h)
        parts[#parts + 1] = ns.HouseIcon(h) .. ns.SHORT[h] .. " " .. (t and (ns.AgeColor(time() - t) .. ns.Age(t):gsub(" ago", "") .. "|r") or W.Color(W.RED, "-"))
    end
    Add(W.Gray(ns.Tr("Scanned  ")) .. table.concat(parts, "  "))

    for k = i + 1, #f.lines do f.lines[k]:Hide() end
    f:SetHeight(32 + i * LINE_H)
end

function M.Show()
    Create()
    MS().shown = true
    M.frame:Show()
    M.Draw()
end

function M.Hide()
    if M.frame then M.frame:Hide() end
    MS().shown = false
end

function M.Toggle()
    if M.frame and M.frame:IsShown() then M.Hide() else M.Show() end
end

table.insert(ns.onLoad, function() if MS().shown then C_Timer.After(1, M.Show) end end)
C_Timer.NewTicker(30, function() if M.frame and M.frame:IsShown() then ns.SafeCall("mini", M.Draw) end end) -- keep cooldown and scan ages fresh
ns.Listen("PLAN_UPDATED", function() if M.View() == "home" then M.Draw() end end)
