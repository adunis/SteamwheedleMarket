-- GoldCraftForever: the main window
--   Title bar: logo, name + version, buttons for the AI export, what's new, mini mode, settings,
--   help (tutorial) and close.
--   Opening it picks the tab that fits where you are (Settings: "Open on"): Recipes at a
--   profession, Market at an auction house, Shopping at a vendor, Ledger at the mailbox,
--   Materials at the bank, Home otherwise.
--   Tab bar: one tab per file in UI/Tabs/ (each registers itself with UI.RegisterTab).
--   Footer: when each auction house was last scanned, and the Scan button.
--   Drag the title to move, drag the bottom-right corner to resize.
--   Opacity, background opacity, scale, lock, fade and Escape-to-close come from Settings.
local _, ns = ...
local W = ns.Widgets

local UI = { tabs = {}, tabOrder = {} }
ns.UI = UI

local MIN_W, MIN_H = 1100, 640
local HEADER_H, TABS_H, FOOTER_H, SIDE_W = 64, 32, 28, 200
UI.SIDE_W = SIDE_W

-- tab = { key, title, order, tip, Create(self, parent), Draw(self), OnShow(self) }
function UI.RegisterTab(tab)
    UI.tabs[tab.key] = tab
    table.insert(UI.tabOrder, tab)
    table.sort(UI.tabOrder, function(a, b) return a.order < b.order end)
end

---------------------------------------------------------------------------
-- Sections: the tabs along the top. Some have a menu down the left side.
--   { key, title, icon, emblem, tabs = { tab keys that belong here }, side = function() -> entries }
--   entry = { label, icon, note, active = function() -> bool, click = function() } or { rule = true }
---------------------------------------------------------------------------
local function Show(key) return function() UI:SelectTab(key) end end
local function IsTab(key) return function() return UI.current and UI.current.key == key end end

-- one auction house's scan: how old, who it came from, and a nudge when it's getting stale
local HOUSE_TEX = {
    Alliance = "Interface\\Icons\\INV_BannerPVP_02", Horde = "Interface\\Icons\\INV_BannerPVP_01", Neutral = "Interface\\Icons\\INV_Misc_Coin_01",
}
local function ScanEntry(h)
    local function Sc() return ns.db.scans[ns.MarketKey(h)] end
    return {
        label = ns.Tr(h), icon = HOUSE_TEX[h],
        note = function()       -- the freshest prices you have for this house: your scan or the Companion's
            local t = ns.FreshestScan(h) or 0
            if t == 0 then return "|cffff5b4b" .. ns.Tr("never") .. "|r" end
            return ns.AgeColor(time() - t) .. ns.Age(t):gsub(" ago", "") .. "|r"
        end,
        dim = function() return Sc() == nil and not ns.Companion.Stats(ns.MarketKey(h)) end,
        tip = function()
            local sc = Sc()
            local lines = {}
            if not sc then
                lines[#lines + 1] = ns.Tr("Never scanned. Prices for this house come from friends' and other users' scans, or scan it yourself when you're there.")
            else
                local who = sc.friend and string.format(ns.Tr("from %s (a friend)"), sc.friend)
                    or sc.community and (sc.community == true and ns.Tr("from another GoldCraftForever user") or string.format(ns.Tr("from %s (Community prices)"), tostring(sc.community)))
                    or (sc.by and string.format(ns.Tr("by you (%s)"), sc.by)) or ns.Tr("by you")
                lines[#lines + 1] = string.format(ns.Tr("Last scan %s, %s."), ns.Age(sc.t), who)
                if sc.items then lines[#lines + 1] = string.format(ns.Tr("%d items priced."), sc.items) end
                local age = time() - sc.t
                local cst = ns.Companion.Stats(ns.MarketKey(h))
                local fresher = cst and cst.freshest and cst.freshest > sc.t
                if (ns.Day(sc.t) ~= ns.Day() or age > 6 * 3600) and not fresher then
                    lines[#lines + 1] = "|cffff9933" .. ns.Tr("Getting old: prices may have moved. Scan it next time you're there, or press Sync on the Friends tab.") .. "|r"
                    if not ns.Companion.Info() then
                        lines[#lines + 1] = "|cff19c8ff" .. ns.Tr("The free GoldCraft Companion shares fresher prices from other players: spawnframe.dev/goldcraft") .. "|r"
                    end
                end
            end
            local cst = ns.Companion.Stats(ns.MarketKey(h))
            if cst then
                lines[#lines + 1] = "|cff19c8ff" .. string.format(ns.Tr("GoldCraft Companion: prices from %d players today (%d this week), freshest %s."),
                    cst.today, cst.week, cst.freshest and ns.Age(cst.freshest) or ns.Tr("not yet")) .. "|r"
            elseif not sc and not ns.Companion.Info() then
                lines[#lines + 1] = "|cff19c8ff" .. ns.Tr("The free GoldCraft Companion shares fresher prices from other players: spawnframe.dev/goldcraft") .. "|r"
            end
            if h == ns.currentHouse then
                lines[#lines + 1] = ns.NextScanText() and string.format(ns.Tr("You're here. Next scan in %s."), ns.NextScanText()) or ns.Tr("You're here: you can scan now.")
            end
            return ns.HouseIcon(h) .. ns.Tr(h) .. ns.Tr(" auction house"), table.concat(lines, "\n")
        end,
        click = function() if UI.tabs.market then UI:SelectTab("market") end end,
    }
end

local function HomeSide()
    local home = UI.tabs.home
    return {
        { label = ns.Tr("Today's plan"), icon = ns.Skin.ICON.home, note = function()
            local plan = ns.db.plan
            if not (plan and plan.steps and #plan.steps > 0) then return "" end
            local d = 0
            for _, st in ipairs(plan.steps) do if st.done then d = d + 1 end end
            return d .. "/" .. #plan.steps
          end,
          active = function() return UI.current == home and home.mode ~= "ideas" end, click = function() home.mode = "plan"; UI:SelectTab("home") end },
        { label = ns.Tr("Ideas"), icon = "Interface\\Icons\\Spell_Holy_MindVision",
          active = function() return UI.current == home and home.mode == "ideas" end, click = function() home.mode = "ideas"; UI:SelectTab("home") end },
        { rule = true },
        { label = ns.Tr("Price alerts"), icon = ns.Skin.ICON.alerts, click = function() ns.db.settings.marketFilter = "alerts"; if UI.tabs.market then UI.tabs.market.cache = nil end; UI:SelectTab("market") end },
        { label = ns.Tr("Export for AI"), icon = ns.Skin.ICON.export, click = function() ns.ExportWindow.Show() end },
        { label = ns.Tr("What's new"), icon = ns.Skin.ICON.news, click = function() ns.WhatsNew.Show() end },
        { rule = true },
        ScanEntry("Alliance"), ScanEntry("Horde"), ScanEntry("Neutral"),
        { label = ns.Tr("Next scan"), icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
          note = function() return ns.NextScanText and ns.NextScanText() or ("|cff4cd137" .. ns.Tr("now") .. "|r") end,
          tip = function() return ns.Tr("Next scan"), ns.Tr("The game allows one full auction house scan every 15 minutes for your whole account, whichever house you're at. GoldCraftForever waits for it instead of trying and getting nothing.") end },
        ns.SpendWatch and ns.SpendWatch.Pending() and { label = ns.Tr("Gold on its way"), icon = "Interface\\Icons\\INV_Letter_15",
          note = function() local p = ns.SpendWatch.Pending(); return p and (p.firstIn > 0 and (math.ceil(p.firstIn / 60) .. ns.Tr(" min")) or ns.Tr("in mail")) or "" end,
          tip = function() return ns.Tr("Gold on its way"), (ns.SpendWatch.PendingText() or "") .. "\n" .. ns.Tr("Auction sales reach your mailbox about an hour after they sell.") end } or nil,  -- last: a nil here ends the list without cutting anything off
    }
end

local profSide, profSideScope
ns.Listen("RECIPES_UPDATED", function() profSide = nil end)
ns.Listen("SKILLS_UPDATED", function() profSide = nil end)
local function ProfessionsSide()
    local scope = ns.RecipeScope()
    if profSide and profSideScope == scope then return profSide end
    profSideScope = scope
    local list = { { label = ns.Tr("Overview / skill-ups"), icon = ns.Skin.ICON.overview, active = IsTab("professions"), click = Show("professions") } }
    local profs, mine = ns.ProfessionList(scope)
    for _, prof in ipairs(profs) do
        local skill = scope ~= "*" and ns.GetSkill(prof, scope)
        list[#list + 1] = { label = ns.Tr(prof), icon = ns.Skin.ProfessionIcon(prof), note = skill and skill[1] and tostring(skill[1]) or "",
            dim = not mine[prof],
            active = function() return UI.current and UI.current.key == "recipes" and UI.tabs.recipes.profession == prof end,
            click = function() ns.db.settings.profession = prof; UI.tabs.recipes.profession = prof; UI.tabs.recipes.selected = nil; UI:SelectTab("recipes") end }
    end
    list[#list + 1] = { rule = true }
    list[#list + 1] = { label = ns.Tr("Leveling"), icon = ns.Skin.ICON.leveling, active = IsTab("leveling"), click = Show("leveling") }
    if UI.tabs.disenchant then
        list[#list + 1] = { label = ns.Tr("Disenchant"), icon = ns.Skin.ICON.disenchant, active = IsTab("disenchant"), click = Show("disenchant") }
    end
    if UI.tabs.routes then
        list[#list + 1] = { label = ns.Tr("Routes"), icon = "Interface\\Icons\\INV_Misc_Map_01", active = IsTab("routes"), click = Show("routes") }
    end
    profSide = list
    return list
end

local MARKET_VIEWS = {
    { key = "all", text = "All items", icon = ns.Skin.ICON.market },
    { key = "staples", text = "Staples", icon = "Interface\\Icons\\INV_Misc_Herb_10" },
    { key = "flips", text = "Flips", icon = "Interface\\Icons\\INV_Misc_Coin_03" },
    { key = "prof", text = "My professions", icon = ns.Skin.ICON.professions },
    { key = "mine", text = "I have", icon = ns.Skin.ICON.bags },
    { key = "alerts", text = "Price alerts", icon = ns.Skin.ICON.alerts },
    { key = "bargains", text = "Bargains", icon = "Interface\\Icons\\INV_Misc_Bag_10" },
}
local function MarketSide()
    local list = {}
    for _, v in ipairs(MARKET_VIEWS) do
        list[#list + 1] = { label = ns.Tr(v.text), icon = v.icon,
            active = function() return UI.current and UI.current.key == "market" and (ns.db.settings.marketFilter or "all") == v.key end,
            click = function() ns.db.settings.marketFilter = v.key; if UI.tabs.market then UI.tabs.market.cache = nil end; UI:SelectTab("market") end }
    end
    list[#list + 1] = { rule = true }
    list[#list + 1] = { label = ns.Tr("Trade chat deals"), icon = "Interface\\Icons\\INV_Letter_15", click = function() if ns.TradeChat and ns.TradeChat.Toggle then ns.TradeChat.Toggle() end end }
    return list
end

UI.SECTIONS = {
    { key = "home", title = "Home", icon = ns.Skin.ICON.home, emblem = "emblem_home", tabs = { "home" }, side = HomeSide },
    { key = "professions", title = "Professions", icon = ns.Skin.ICON.professions, emblem = "emblem_recipes",
      tabs = { "professions", "recipes", "leveling", "disenchant", "routes" }, side = ProfessionsSide },
    { key = "market", title = "Market", icon = ns.Skin.ICON.market, emblem = "emblem_market", tabs = { "market" }, side = MarketSide },
    { key = "materials", title = "Materials", icon = ns.Skin.ICON.materials, tabs = { "materials" } },
    { key = "shopping", title = "Shopping", icon = ns.Skin.ICON.shopping, tabs = { "shopping" } },
    { key = "budget", title = "Budget", icon = ns.Skin.ICON.budget, tabs = { "budget" } },
    { key = "bags", title = "Bags", icon = ns.Skin.ICON.bags, tabs = { "bags" } },
    { key = "ledger", title = "Ledger", icon = ns.Skin.ICON.ledger, tabs = { "ledger" } },
    { key = "friends", title = "Friends", icon = ns.Skin.ICON.friends, tabs = { "friends" } },
}
function UI.SectionOf(tabKey)
    for _, sec in ipairs(UI.SECTIONS) do
        for _, k in ipairs(sec.tabs) do if k == tabKey then return sec end end
    end
end

local function WinSettings() return ns.db.settings.window end

---------------------------------------------------------------------------
-- Look and feel from Settings
---------------------------------------------------------------------------
function UI:ApplySettings()
    local f = self.frame
    if not f then return end
    local s = WinSettings()
    f:SetScale(s.scale or 1)
    if f.leather then
        f.leather:SetAlpha(s.bgAlpha or 1)
        if f.SetBackdropColor then f:SetBackdropColor(0.04, 0.03, 0.02, (s.bgAlpha or 0.92) * 0.6) end
    elseif f.SetBackdropColor then
        f:SetBackdropColor(0.04, 0.04, 0.06, s.bgAlpha or 0.92)
    end
    f:SetAlpha(s.alpha or 1)
    f.grip:SetShown(not s.locked)
    -- close with Escape: the game closes frames listed in UISpecialFrames
    local name = f:GetName()
    for i = #UISpecialFrames, 1, -1 do if UISpecialFrames[i] == name then table.remove(UISpecialFrames, i) end end
    if s.escClose then tinsert(UISpecialFrames, name) end
end

local function SavePosition(f)
    local point, _, relPoint, x, y = f:GetPoint()
    local s = WinSettings()
    s.point = { point, relPoint, x, y }
    s.w, s.h = math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5)
end

function UI:ResetPosition()
    local s = WinSettings()
    s.point, s.w, s.h, s.scale = nil, 1120, 760, 1
    if self.frame then
        self.frame:ClearAllPoints()
        self.frame:SetPoint("CENTER")
        self.frame:SetSize(s.w, s.h)
        self:ApplySettings()
    end
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local Skin = ns.Skin

-- the banner's picture keeps its proportions whatever the window's width
local function FitBanner(tex, w, h)
    if not (w and h) or w <= 0 or h <= 0 then return end
    local imgW, imgH = 2048, 128 -- banner.tga: the gold vault, 2048 x 128
    local scale = math.max(w / imgW, h / imgH)
    local cw, ch = w / scale / imgW, h / scale / imgH
    local top = (1 - ch) * 0.5
    tex:SetTexCoord(1 - cw, 1, top, top + ch) -- keep the right side (the gold)
end

local function SideButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(26)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetTexture(Skin.WHITE)
    Skin.Gradient(b.bg, "HORIZONTAL", { 0.59, 0.42, 0.16, 0.6 }, { 0.24, 0.16, 0.06, 0.1 })
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("TOPLEFT"); b.bar:SetPoint("BOTTOMLEFT"); b.bar:SetWidth(3)
    b.bar:SetColorTexture(Skin.Color(Skin.C.gold))
    b.icon = Skin.Icon(b, 20)
    b.icon:SetPoint("LEFT", 8, 0)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    b.text:SetPoint("RIGHT", -30, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b.note = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.note:SetPoint("RIGHT", -6, 0)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.85, 0.4, 0.08)
    b.rule = b:CreateTexture(nil, "ARTWORK")
    b.rule:SetPoint("LEFT", 6, 0); b.rule:SetPoint("RIGHT", -6, 0); b.rule:SetHeight(1)
    b.rule:SetTexture(Skin.WHITE)
    Skin.Gradient(b.rule, "HORIZONTAL", { 0.79, 0.63, 0.31, 0 }, { 0.79, 0.63, 0.31, 0.9 })
    -- an entry can explain itself on hover: tip = function() return title, text end
    b:HookScript("OnEnter", function(self)
        if not self.tipFn then return end
        local ok, title, text = pcall(self.tipFn)
        if not ok or not title then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 0.82, 0)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function(self) if self.tipFn then GameTooltip:Hide() end end)
    return b
end

function UI:Create()
    if self.frame then return end
    local s = WinSettings()
    local new = Skin.On()
    local f = CreateFrame("Frame", "GoldCraftForeverFrame", UIParent, "BackdropTemplate")
    self.frame = f
    if f.SetBackdrop then
        if new then
            f:SetBackdrop({ bgFile = Skin.WHITE, edgeFile = Skin.WHITE, edgeSize = 2 })
            f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1)
            Skin.Leather(f)
        else
            -- LOCAL MODIFICATION: the game's own window frame (as its profession window), or its
            -- dialog frame where that template isn't there
            if not W.GameFrameBg(f, ns.BRAND) then
                f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                                tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
                f:SetBackdropColor(1, 1, 1, 1)
            end
        end
    end
    f:SetSize(math.max(MIN_W, s.w or 1120), math.max(MIN_H, s.h or 760))
    if s.point then f:SetPoint(s.point[1], UIParent, s.point[2], s.point[3], s.point[4]) else f:SetPoint("CENTER") end
    W.Layered(f)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
    f:EnableMouse(true)
    f:Hide()

    -- header: the painted banner, logo, name and the window buttons (drag to move)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 2, -2)
    bar:SetPoint("TOPRIGHT", -2, -2)
    bar:SetHeight(HEADER_H)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() if not WinSettings().locked then f:StartMoving() end end)
    bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePosition(f) end)
    -- LOCAL MODIFICATION: the game frame's title bar above moves it too (UI/Widgets.lua, W.GameFrameBg)
    f.gcfSavePos = function() SavePosition(f) end
    f.gcfLocked = function() return WinSettings().locked end
    if new then
        local banner = bar:CreateTexture(nil, "BACKGROUND")
        banner:SetAllPoints()
        banner:SetTexture(Skin.MEDIA .. "banner")
        bar:SetScript("OnSizeChanged", function(_, w, h) FitBanner(banner, w, h) end)
        FitBanner(banner, f:GetWidth(), HEADER_H)
        local shade = bar:CreateTexture(nil, "BORDER")
        shade:SetAllPoints()
        shade:SetTexture(Skin.WHITE)
        Skin.Gradient(shade, "HORIZONTAL", { 0.06, 0.04, 0.03, 0.9 }, { 0.06, 0.04, 0.03, 0 })
        local edge = bar:CreateTexture(nil, "ARTWORK")
        edge:SetPoint("BOTTOMLEFT"); edge:SetPoint("BOTTOMRIGHT"); edge:SetHeight(1)
        edge:SetColorTexture(Skin.Color(Skin.C.line))
    else
        -- LOCAL MODIFICATION: no colored bar, just a thin gold line under the title, as on the game's windows
        local rule = bar:CreateTexture(nil, "ARTWORK")
        rule:SetPoint("BOTTOMLEFT", 12, 0); rule:SetPoint("BOTTOMRIGHT", -12, 0); rule:SetHeight(1)
        rule:SetColorTexture(0.8, 0.65, 0.25, 0.6)
    end
    local logo = bar:CreateTexture(nil, "ARTWORK")
    logo:SetSize(new and 46 or 38, new and 46 or 38)
    logo:SetPoint("LEFT", new and 12 or 16, 0)
    -- LOCAL MODIFICATION: in the game's look, a goblin coin from the game's icons
    if new then logo:SetTexture("Interface\\AddOns\\SteamwheedleMarket\\Media\\icon")
    else logo:SetTexture("Interface\\Icons\\INV_Misc_Coin_01"); logo:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, -4)
    if new then
        local font = title:GetFont()
        pcall(title.SetFont, title, "Fonts\\MORPHEUS.TTF", 24, "OUTLINE")
        if not title:GetFont() then title:SetFont(font, 22, "OUTLINE") end
        title:SetTextColor(1, 0.95, 0.84)
    end
    title:SetText(ns.BRAND or "GoldCraftForever") -- LOCAL MODIFICATION
    f.title = title
    local sub = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 1, -2)
    -- LOCAL MODIFICATION: a subtitle in the cartel's voice
    sub:SetText(ns.Tr("Trade ledgers of the three auction houses") .. "   " .. W.Gray("v" .. ns.VERSION))
    sub:SetTextColor(0.95, 0.76, 0.36)

    local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() f:Hide() end)
    local function TitleButton(text, tipTitle, tipText, onClick)
        local b = W.Button(bar, 26, text, onClick, tipTitle, tipText)
        b:SetHeight(24)
        return b
    end
    f.helpBtn = TitleButton("?", ns.Tr("Tutorial"), ns.Tr("Walk through the window step by step."), function() ns.Tutorial.Start() end)
    f.helpBtn:SetPoint("RIGHT", close, "LEFT", -4, 0)
    f.settingsBtn = TitleButton("", ns.Tr("Settings"), ns.Tr("Opacity, scale, minimap button, margins, warnings, tooltips..."), function() ns.SettingsPanel.Open() end)
    -- a gear, like most settings buttons
    local gear = f.settingsBtn:CreateTexture(nil, "OVERLAY")
    gear:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    gear:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    gear:SetPoint("TOPLEFT", 4, -4)
    gear:SetPoint("BOTTOMRIGHT", -4, 4)
    f.settingsBtn.gear = gear
    f.settingsBtn:SetPoint("RIGHT", f.helpBtn, "LEFT", -4, 0)
    f.miniBtn = TitleButton("_", ns.Tr("Mini mode"), ns.Tr("Swap to the small window: a short version of the tab you're on, plus cooldowns and scan ages."), function() UI:ToMini() end)
    f.miniBtn:SetPoint("RIGHT", f.settingsBtn, "LEFT", -4, 0)
    f.newsBtn = TitleButton("!", ns.Tr("What's new"), ns.Tr("Changes in each version."), function() ns.WhatsNew.Show() end)
    f.newsBtn:SetPoint("RIGHT", f.miniBtn, "LEFT", -4, 0)
    f.exportBtn = TitleButton(ns.Tr("Export for AI"), ns.Tr("Export for AI"), function()
        local age = ns.Export.LastAge()
        return ns.Tr("A report of your week to paste into Claude, ChatGPT or another AI for advice.\n|cff808080Last export: ") .. (age or ns.Tr("never")) .. "|r"
    end, function() ns.ExportWindow.Show() end)
    f.exportBtn:SetWidth(110)
    f.exportBtn:SetPoint("RIGHT", f.newsBtn, "LEFT", -8, 0)
    close:ClearAllPoints()
    close:SetPoint("RIGHT", bar, "RIGHT", -4, 0)

    -- section tabs, each with its game icon
    local tabBar = CreateFrame("Frame", nil, f)
    tabBar:SetPoint("TOPLEFT", 2, -2 - HEADER_H)
    tabBar:SetPoint("TOPRIGHT", -2, -2 - HEADER_H)
    tabBar:SetHeight(TABS_H + 4)
    if new then
        local tbg = tabBar:CreateTexture(nil, "BACKGROUND")
        tbg:SetAllPoints()
        tbg:SetColorTexture(0, 0, 0, 0.35)
        local tline = tabBar:CreateTexture(nil, "ARTWORK")
        tline:SetPoint("BOTTOMLEFT"); tline:SetPoint("BOTTOMRIGHT"); tline:SetHeight(1)
        tline:SetColorTexture(Skin.Color(Skin.C.line))
    end
    f.tabButtons = {}
    local prev
    for _, sec in ipairs(self.SECTIONS) do
        local b = CreateFrame("Button", nil, tabBar, "BackdropTemplate")
        b:SetHeight(TABS_H)
        b.icon = Skin.Icon(b, 18, sec.icon)
        b.icon:SetPoint("LEFT", 8, 0)
        b.text = W.FS(b, "GameFontNormal", "LEFT")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.text:SetText(ns.Tr(sec.title))
        b:SetWidth(math.max(70, (b.text.GetStringWidth and b.text:GetStringWidth() or 50) + 42))
        if prev then b:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 3, 0) else b:SetPoint("BOTTOMLEFT", 8, 0) end
        b:SetScript("OnClick", function() UI:SelectSection(sec.key) end)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.85, 0.4, 0.08)
        b.key, b.sec = sec.tabs[1], sec
        f.tabButtons[#f.tabButtons + 1] = b
        prev = b
    end
    f.tabBar = tabBar

    -- side menu (sections that have one)
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT", 2, -2 - HEADER_H - TABS_H - 4)
    side:SetPoint("BOTTOMLEFT", 2, FOOTER_H + 2)
    side:SetWidth(SIDE_W)
    if new then
        local sbg = side:CreateTexture(nil, "BACKGROUND")
        sbg:SetAllPoints()
        sbg:SetColorTexture(0, 0, 0, 0.28)
        local sline = side:CreateTexture(nil, "ARTWORK")
        sline:SetPoint("TOPRIGHT"); sline:SetPoint("BOTTOMRIGHT"); sline:SetWidth(1)
        sline:SetColorTexture(Skin.Color(Skin.C.line, 0.8))
    end
    side.emblem = side:CreateTexture(nil, "ARTWORK")
    side.emblem:SetSize(42, 42)
    side.emblem:SetPoint("TOPLEFT", 10, -10)
    side.title = side:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    side.title:SetPoint("LEFT", side.emblem, "RIGHT", 8, 0)
    side.title:SetTextColor(Skin.Color(Skin.C.gold))
    side.buttons = {}
    -- the entries scroll when there are more than fit (mouse wheel)
    local sideScroll = CreateFrame("ScrollFrame", nil, side)
    sideScroll:SetPoint("TOPLEFT", 0, -60)
    sideScroll:SetPoint("BOTTOMRIGHT", 0, 6)
    sideScroll:EnableMouseWheel(true)
    sideScroll:SetScript("OnMouseWheel", function(sf, d)
        local max = math.max(0, (side.list:GetHeight() or 0) - (sf:GetHeight() or 0))
        sf:SetVerticalScroll(math.max(0, math.min(max, sf:GetVerticalScroll() - d * 28)))
    end)
    side.list = CreateFrame("Frame", nil, sideScroll)
    side.list:SetSize(SIDE_W, 10)
    sideScroll:SetScrollChild(side.list)
    if sideScroll.SetClipsChildren then sideScroll:SetClipsChildren(true) end
    side.scroll = sideScroll
    f.side = side

    -- content area
    local content = CreateFrame("Frame", nil, f)
    f.content = content

    -- footer: scan ages + scan button
    local foot = f:CreateTexture(nil, "BORDER")
    foot:SetPoint("BOTTOMLEFT", 2, 2); foot:SetPoint("BOTTOMRIGHT", -2, 2); foot:SetHeight(FOOTER_H)
    foot:SetColorTexture(0, 0, 0, new and 0.45 or 0)
    local footLine = f:CreateTexture(nil, "ARTWORK")
    footLine:SetPoint("BOTTOMLEFT", 2, FOOTER_H + 2); footLine:SetPoint("BOTTOMRIGHT", -2, FOOTER_H + 2); footLine:SetHeight(1)
    footLine:SetColorTexture(Skin.Color(Skin.C.line, new and 1 or 0))
    f.status = W.FS(f, "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", 14, 10)
    f.status:SetPoint("RIGHT", f, "RIGHT", -150, 0)
    f.scanBtn = W.Button(f, 110, ns.Tr("Scan AH"), function()
        ns.StartScan(false, IsShiftKeyDown and IsShiftKeyDown())
        C_Timer.After(0.1, function() UI:Draw() end)
    end, ns.Tr("Scan the auction house you're standing at"), function()
        return (ns.currentHouse and (ns.currentHouse .. ns.Tr(" auction house is open.")) or ns.Tr("Open an auction house first."))
            .. ns.Tr("\n|cff808080One full scan every ~15 minutes. Friends who share with you can fill in the others.|r")
    end)
    f.scanBtn:SetPoint("BOTTOMRIGHT", -26, 5)
    local statusTip = CreateFrame("Frame", nil, f)
    statusTip:SetAllPoints(f.status)
    statusTip:EnableMouse(true)
    W.Tip(statusTip, ns.Tr("Auction house scans"), ns.Tr("Each house can only be read while you stand at it. Prices are colored by age: white fresh, yellow a few hours, orange old, red very old."))

    -- resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() if not WinSettings().locked then f:StartSizing("BOTTOMRIGHT") end end)
    grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); SavePosition(f); UI:Draw() end)
    f.grip = grip

    -- fade when the mouse is away (Settings)
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.15 then return end
        elapsed = 0
        local ws = WinSettings()
        if not ws.fade and f:GetAlpha() == (ws.alpha or 1) then return end
        local target = ws.alpha or 1
        if ws.fade and not ns.Gamepad.Enabled() and not f:IsMouseOver() and not (ns.Tutorial and ns.Tutorial.active) then target = math.min(target, ws.fadeAlpha or 0.35) end
        local a = f:GetAlpha()
        if math.abs(a - target) > 0.01 then f:SetAlpha(a + (target - a) * 0.5) end
    end)

    f:SetScript("OnShow", function()
        local key = UI.openTab or (not UI.current and UI:ContextTab()) or nil
        UI.openTab = nil
        -- reopening shows what was there; it's only worked out again if a scan came in meanwhile
        if key then UI:SelectTab(key) elseif UI.stale ~= false then UI:Draw() end
        if not ns.db.settings.tutorialDone then C_Timer.After(0.3, function() ns.Tutorial.Start() end) end
        if ns.Inbox then ns.SafeCall("inbox", ns.Inbox.OnMainShown) end
    end)
    f:SetScript("OnHide", function() if ns.Tutorial and ns.Tutorial.active then ns.Tutorial.Stop() end end)
    f:SetScript("OnSizeChanged", function() if UI.current and UI.current.OnResize then UI.current:OnResize() end end)

    self:ApplySettings()
end

---------------------------------------------------------------------------
-- Side menu
---------------------------------------------------------------------------
function UI:DrawSide()
    local f = self.frame
    local sec = self.section
    local side = f.side
    local has = sec and sec.side ~= nil
    side:SetShown(has)
    f.content:ClearAllPoints()
    f.content:SetPoint("TOPLEFT", has and (SIDE_W + 14) or 12, -HEADER_H - TABS_H - 14)
    f.content:SetPoint("BOTTOMRIGHT", -12, FOOTER_H + 10)
    if not has then return end
    side.emblem:SetTexture(sec.emblem and (Skin.MEDIA .. sec.emblem) or sec.icon)
    side.title:SetText(ns.Tr(sec.title))
    local ok, entries = pcall(sec.side)
    if not ok then entries = {} end
    local y = 0
    for i, e in ipairs(entries) do
        local b = side.buttons[i]
        if not b then b = SideButton(side.list); side.buttons[i] = b end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", side.list, "TOPLEFT", 6, y)
        b:SetWidth(SIDE_W - 12)
        b:Show()
        if e.rule then
            b:SetHeight(12)
            b.rule:Show(); b.icon:Hide(); b.icon.border:Hide(); b.text:SetText(""); b.note:SetText("")
            b.bg:Hide(); b.bar:Hide()
            b:SetScript("OnClick", nil)
            b:EnableMouse(false)
            b.tipFn = nil
            y = y - 12
        else
            b:SetHeight(26)
            b:EnableMouse(true)
            b.rule:Hide(); b.icon:Show(); b.icon.border:Show()
            b.icon:SetTexture(e.icon)
            local dim = e.dim
            if type(dim) == "function" then dim = dim() end
            b.icon:SetDesaturated(dim and true or false)
            b.text:SetText(e.label)
            local note = type(e.note) == "function" and e.note() or e.note or ""
            b.note:SetText(note)
            local on = e.active and e.active() or false
            b.bg:SetShown(on); b.bar:SetShown(on)
            if on then b.text:SetTextColor(Skin.Color(Skin.C.bright))
            elseif dim then b.text:SetTextColor(Skin.Color(Skin.C.muted))
            else b.text:SetTextColor(Skin.Color(Skin.C.text)) end
            b:SetScript("OnClick", function() if e.click then ns.SafeCall("side menu", e.click) end end)
            b.tipFn = e.tip
            y = y - 28
        end
    end
    for i = #entries + 1, #side.buttons do side.buttons[i]:Hide() end
    side.list:SetHeight(math.max(10, -y))
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------
function UI:SelectSection(key)
    for _, sec in ipairs(self.SECTIONS) do
        if sec.key == key then
            -- stay on the page you were on inside the section, if any
            local cur = self.current and self.current.key
            for _, k in ipairs(sec.tabs) do if k == cur and self.tabs[k] then return self:SelectTab(k) end end
            for _, k in ipairs(sec.tabs) do if self.tabs[k] then return self:SelectTab(k) end end
        end
    end
end

function UI:SelectTab(key)
    if not self.tabs[key] then key = self.tabOrder[1].key end
    ns.db.settings.tab = key
    ns.db.settings.mini.view = key -- mini mode follows the tab you last looked at
    local f = self.frame
    self.section = UI.SectionOf(key)
    self:DrawSide()
    for _, tab in ipairs(self.tabOrder) do
        if tab.panel then tab.panel:SetShown(tab.key == key) end
    end
    local tab = self.tabs[key]
    if not tab.panel then
        tab.panel = CreateFrame("Frame", nil, f.content)
        tab.panel:SetAllPoints()
        tab:Create(tab.panel)
    end
    tab.panel:Show()
    self.current = tab
    for _, b in ipairs(f.tabButtons) do
        local on = self.section == b.sec
        if b.SetBackdrop then
            b:SetBackdrop({ bgFile = Skin.MEDIA .. (on and "tab_on" or "tab"), edgeFile = Skin.WHITE, edgeSize = 1 })
            b:SetBackdropColor(1, 1, 1, on and 1 or 0.9)
            b:SetBackdropBorderColor(Skin.Color(on and Skin.C.rim or Skin.C.line, 1))
        end
        b.text:SetTextColor(Skin.Color(on and Skin.C.bright or Skin.C.text))
    end
    if tab.OnShow then tab:OnShow() end
    self:Draw()
end

-- the section tab a page lives under (the tutorial points at these)
function UI:Draw()
    if UI.SettleSoon then UI.SettleSoon() end
    UI.stale = false
    ns.missingName = false
    C_Timer.After(0, function() UI.drewMissing = ns.missingName end)
    local f = self.frame
    if not f or not f:IsShown() then return end
    if not self.current then return self:SelectTab(ns.db.settings.tab) end
    local parts = {}
    for _, h in ipairs(ns.HOUSES) do
        local sc = ns.db.scans[ns.MarketKey(h)]
        local t, shared = ns.FreshestScan(h)
        local text
        if t then
            text = ns.AgeColor(time() - t) .. ns.Age(t) .. "|r"
                .. (shared and W.Gray(" " .. ns.Tr("(shared)")) or (sc.friend and W.Gray(" (" .. sc.friend .. ")") or ""))
        else
            text = "|cffff5b4b" .. ns.Tr("never") .. "|r"
        end
        parts[#parts + 1] = ns.HouseIcon(h) .. ns.Tr(h) .. " " .. text
    end
    f.status:SetText(W.GOLD .. ns.Tr("Scanned|r  ") .. table.concat(parts, "   "))
    f.scanBtn:SetEnabled(ns.currentHouse ~= nil and ns.ScanState() == "idle")
    self:DrawSide()
    local ok, err = pcall(self.current.Draw, self.current)
    if not ok then ns.Print("|cffff5555Window error:|r " .. tostring(err)) end
end

---------------------------------------------------------------------------
-- Open / close / mini
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Which tab to open on: where you are decides (or the last tab, in Settings)
---------------------------------------------------------------------------
local where = {}
local function Track(open, close, key)
    ns.On(open, function() where[key] = true end)
    ns.On(close, function() where[key] = nil end)
end
Track("TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "profession")
Track("AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "auction")
Track("MERCHANT_SHOW", "MERCHANT_CLOSED", "merchant")
Track("MAIL_SHOW", "MAIL_CLOSED", "mail")
Track("BANKFRAME_OPENED", "BANKFRAME_CLOSED", "bank")
do
    local PIT = Enum and Enum.PlayerInteractionType
    local bank = {}
    for _, n in ipairs({ "Banker", "CharacterBanker", "AccountBanker" }) do if PIT and PIT[n] then bank[PIT[n]] = true end end
    ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if bank[kind] then where.bank = true end end)
    ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if bank[kind] then where.bank = nil end end)
end
UI.where = where

-- the tab that fits right now, and gets it ready (profession, house)
function UI:ContextTab()
    local s = ns.db.settings
    if s.openOn == "last" then return s.tab end
    if self.autoHouse then -- undo a house picked by an earlier auction house visit
        s.marketHouse, self.autoHouse = nil, nil
        if self.tabs.market then self.tabs.market.cache = nil end
    end
    if where.auction and ns.currentHouse then
        s.marketHouse, self.autoHouse = ns.currentHouse, true
        if self.tabs.market then self.tabs.market.cache = nil end
        return "market"
    end
    if where.profession then
        local prof = ns.currentProfession
        if prof then
            s.profession = prof
            if self.tabs.recipes then self.tabs.recipes.profession = prof; self.tabs.recipes.selected = nil end
        end
        return "recipes"
    end
    if where.merchant then return "shopping" end
    if where.mail then return "ledger" end
    if where.bank then return "materials" end
    return "home"
end

function UI:Show(tabKey)
    self:Create()
    if self.frame:IsShown() then
        if tabKey then self:SelectTab(tabKey) else self:Draw() end
    else
        self.openTab = tabKey or self:ContextTab()
        self.frame:Show()
    end
    if ns.Mini then ns.Mini.Hide() end
end

function UI:Hide() if self.frame then self.frame:Hide() end end

function UI:Toggle()
    self:Create()
    if self.frame:IsShown() then self.frame:Hide() else self:Show() end
end

function UI:ToMini()
    if self.frame then self.frame:Hide() end
    ns.Mini.Show()
end

-- Shortcuts used by other tabs, tooltips and commands
function UI:ShowRecipe(recipeID)
    local rec = ns.GetRecipe(recipeID)
    self:Show("recipes")
    if rec and ns.UI.tabs.recipes.Focus then ns.UI.tabs.recipes:Focus(recipeID) end
end

function UI:ShowUses(itemID)
    self:Show("materials")
    ns.UI.tabs.materials:ShowUses(itemID)
end

local redrawPending = false
local function Redraw()
    if redrawPending then return end
    redrawPending = true
    C_Timer.After(0.1, function()
        redrawPending = false
        if UI.frame and UI.frame:IsShown() then UI:Draw() else UI.stale = true end
        if ns.Mini then ns.Mini.Draw() end
    end)
end
UI.Redraw = Redraw

-- Once the window has loaded, it stays as it is until your next scan. Prices (your scan, or an
-- import you asked for) and what you change in the window itself redraw it; everything else that
-- happens while you play (bags, mail, gold, item info, friends' data...) waits for that scan.
-- For the first moments after the window first opens, item names and icons still arriving fill in.
UI.settled = false
local function SettleSoon()
    if UI.settleTimer then return end
    UI.settleTimer = true
    C_Timer.After(20, function() UI.settled = true end)
end
UI.SettleSoon = SettleSoon
for _, msg in ipairs({ "PRICES_UPDATED", "SETTINGS_CHANGED", "QUEUE_UPDATED", "LOCKS_UPDATED" }) do
    ns.Listen(msg, Redraw)
end
local function WhileLoading() if not UI.settled then Redraw() end end
-- item names the game sends later: redraw only if what's on screen was missing one
ns.Listen("ITEMS_LOADED", function() if not UI.settled or UI.drewMissing then Redraw() end end)
for _, msg in ipairs({ "VENDOR_UPDATED", "RECIPES_UPDATED", "INVENTORY_UPDATED", "LEDGER_UPDATED",
                       "GOLD_UPDATED", "FRIENDS_UPDATED", "COOLDOWNS_UPDATED", "SKILLS_UPDATED", "SALES_UPDATED", "GATHER_UPDATED" }) do
    ns.Listen(msg, WhileLoading)
end
for _, msg in ipairs({ "RECIPES_UPDATED", "SKILLS_UPDATED" }) do
    ns.Listen(msg, function()
        if UI.current and (UI.current.key == "recipes" or UI.current.key == "professions") then Redraw() end
    end)
end
ns.Listen("FRIENDS_STATUS", function() if UI.current and UI.current.key == "friends" then Redraw() end end)
-- the plan's Search / Post buttons depend on being at the auction house
ns.On("AUCTION_HOUSE_SHOW", Redraw)
ns.On("AUCTION_HOUSE_CLOSED", Redraw)
