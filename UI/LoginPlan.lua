-- GoldCraftForever: "Today's plan" window at login
--
-- LOCAL MODIFICATION (personal copy, 2026-11-27; not part of the official GoldCraftForever).
-- A few seconds after you log in, a window in the game's own dialog style shows what the Home tab
-- of the Steamwheedle Market (GoldCraftForever's main window) suggests for today:
--   Today's plan   the day's ordered checklist (Reports/Plan.lua), in its three phases, ticked steps grayed
--   Ideas          up to 5 single suggestions from your data (Reports/Insights.lua: alerts, flips, bargains...)
-- Buttons: open the Steamwheedle Market on its Home tab, or close. "Show at login" turns it off
-- (also /swm today, which opens it any time). Not shown in combat; once per login.
local _, ns = ...

local LP = {}
ns.LoginPlan = LP

local GOLD, GRAY, GREEN = "|cffffd100", "|cff8c8c8c", "|cff4cd137"
local MAX_STEPS, MAX_IDEAS = 10, 5

local function S() return ns.db.settings end
local function Plain(t) return (t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end

-- What to do today, grouped by what you do (not by where the suggestion came from): today's plan
-- steps and the Ideas are merged into the same groups, the same thing never twice. Used by this
-- window and by the Home tab of the Steamwheedle Market (UI/Tabs/HomeTab.lua).
--   BEFORE YOU START   scans
--   SELL NOW           what you hold that's selling high; alerts that say sell
--   BUY FOR TODAY'S CRAFTS   the materials today's crafts need (auction house, vendor, your other characters)
--   STOCK UP           materials well under their usual price; bargains; alerts that say buy
--   BUY TO RESELL      flips: on the auction house, between houses, or to a vendor
--   CRAFT              sub-materials, crafts, cooldowns, then posting what you made; camp sessions
--   ALSO WORTH KNOWING the rest (a material that unlocks recipes...)
local GROUPS = {
    { key = "first", title = "Before you start" },
    { key = "sell", title = "Sell now" },
    { key = "buy", title = "Buy for today's crafts" },
    { key = "stock", title = "Stock up (cheap right now)" },
    { key = "resell", title = "Buy to resell" },
    { key = "craft", title = "Craft" },
    { key = "other", title = "Also worth knowing" },
}
local STEP_GROUP = { scan = "first", sell = "sell", buy = "buy", vendor = "buy", mail = "buy", stock = "stock",
                     make = "craft", craft = "craft", cooldown = "craft", post = "craft" }
local IDEA_GROUP = { scan = "first", sell = "sell", buy = "stock", flip = "resell", move = "resell", vendorflip = "resell",
                     craft = "craft", cooldown = "craft", bottleneck = "other" }
local MAX_PER_GROUP = 6
local BOX = "|TInterface\\Buttons\\UI-CheckBox-Up:16:16:0:-1|t"
local TICK = "|TInterface\\Buttons\\UI-CheckBox-Check:16:16:0:-1|t"
local BULLET = "|cffffd100\226\128\162|r "

-- { groups = { { key, title, items = { { text, index (plan step), done, go, step } } } }, summary, done, total, plan }
function LP.Grouped()
    local res = { groups = {}, done = 0, total = 0 }
    local byKey = {}
    for _, g in ipairs(GROUPS) do
        local grp = { key = g.key, title = ns.Tr(g.title), items = {} }
        res.groups[#res.groups + 1] = grp
        byKey[g.key] = grp.items
    end
    -- today's plan
    local okP, plan = pcall(ns.Plan.Get)
    local named = {} -- items the plan already mentions (so an idea about them isn't repeated)
    if okP and plan then
        res.plan = plan
        local okC, d, t = pcall(ns.Plan.Check)
        if okC then res.done, res.total = d or 0, t or 0 end
        local okS, sum = pcall(ns.Plan.Summary, plan)
        res.summary = okS and sum or nil
        for i, st in ipairs(plan.steps or {}) do
            local okT, text = pcall(ns.Plan.Text, st)
            text = okT and text or "?"
            if st.done then text = GRAY .. Plain(text) .. "|r" end
            local g = STEP_GROUP[st.k] or "other"
            if st.k == "post" and st.after ~= "craft" then g = "sell" end
            local okG, go = pcall(ns.Plan.Go, st)
            table.insert(byKey[g], { text = text, index = i, done = st.done, go = okG and go or nil, step = st })
            if st.id then local n = ns.ItemName(st.id); if n then named[n] = true end end
        end
    end
    -- the ideas, where they add something
    local okI, ideas = pcall(ns.Insights.Suggestions, 8)
    if okI and type(ideas) == "table" then
        for _, sg in ipairs(ideas) do
            local text = sg.text or ""
            local dup = false
            for n in pairs(named) do if text:find(n, 1, true) then dup = true; break end end
            if not dup then
                local g = IDEA_GROUP[sg.kind] or "other"
                if sg.kind == "alert" then g = text:find("time to sell", 1, true) and "sell" or "stock" end
                if sg.kind == "scan" and #byKey.first > 0 then g = nil end -- the plan already says to scan
                if g then table.insert(byKey[g], { text = text, go = sg.go }) end
            end
        end
    end
    -- camp sessions go with the crafting
    local okF, features = pcall(function() return ns.Camp and ns.Camp.Features() or {} end)
    if okF then
        for _, feature in ipairs(features) do
            local okL, line = pcall(ns.Camp.SessionLine, feature)
            if okL and line then
                table.insert(byKey.craft, { text = line })
                local okS, steps = pcall(ns.Camp.SessionSteps, feature)
                for i, l in ipairs(okS and steps or {}) do
                    if i > 3 then break end
                    table.insert(byKey.craft, { text = "    " .. l, indent = true })
                end
            end
        end
    end
    return res
end

local function Lines()
    local out = {}
    local res = LP.Grouped()
    out[#out + 1] = { head = ns.Tr("Today") .. (res.total > 0 and (GRAY .. "   " .. res.done .. "/" .. res.total .. " " .. ns.Tr("plan steps done") .. "|r") or "") }
    if res.summary then out[#out + 1] = { text = GRAY .. res.summary .. "|r" } end
    local any = false
    for _, g in ipairs(res.groups) do
        if #g.items > 0 then
            any = true
            out[#out + 1] = { sub = string.upper(g.title) }
            for i, it in ipairs(g.items) do
                if i > MAX_PER_GROUP then
                    out[#out + 1] = { text = GRAY .. string.format(ns.Tr("... and %d more in the Steamwheedle Market"), #g.items - MAX_PER_GROUP) .. "|r" }
                    break
                end
                local mark = it.index and ((it.done and TICK or BOX) .. " ") or (it.indent and "" or BULLET)
                out[#out + 1] = { text = mark .. it.text }
            end
        end
    end
    if not any then
        out[#out + 1] = { text = GRAY .. ns.Tr("Nothing to do yet: scan an auction house and open your professions once, and the plan fills in.") .. "|r" }
    end
    return out
end

local frame
local function Build()
    local W = ns.Widgets
    local ok, f = pcall(CreateFrame, "Frame", "GoldCraftForeverTodayPlan", UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", "GoldCraftForeverTodayPlan", UIParent, "BackdropTemplate")
        if f.SetBackdrop then
            f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                            tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
        end
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
    end
    f:SetSize(560, 300) -- LOCAL MODIFICATION: wider, for steps with item icons and names
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "GoldCraftForeverTodayPlan")

    local title = f.TitleText or f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if not f.TitleText then title:SetPoint("TOP", 0, -16) end
    title:SetText(ns.Tr("Steamwheedle Market: Today's Plan"))

    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", 18, -34)
    f.body:SetPoint("RIGHT", -18, 0)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    f.body:SetWordWrap(true)
    if f.body.SetSpacing then f.body:SetSpacing(3) end

    ns.Skin.Vanilla(function()
        f.open = W.Button(f, 210, ns.Tr("Open the Steamwheedle Market"), function()
            f:Hide()
            if ns.UI then ns.UI:Show("home") end
        end)
        f.open:SetPoint("BOTTOMRIGHT", -14, 12)
        f.ok = W.Button(f, 80, ns.Tr("Close"), function() f:Hide() end)
        f.ok:SetPoint("RIGHT", f.open, "LEFT", -6, 0)
        f.show = W.Check(f, ns.Tr("Show at login"), function() return S().loginPlan ~= false end, function(v) S().loginPlan = v end)
        f.show:SetPoint("BOTTOMLEFT", 12, 10)
    end)
    f:Hide()
    frame = f
    return f
end

-- one line of its own per heading, phase and step, so headings can be bigger and long steps wrap
-- under themselves; items show with their icon and quality-colored [name], money with coin icons
local STYLE = {
    head = { font = "GameFontNormalLarge", x = 0, gapBefore = 10, gapAfter = 4 },
    sub = { font = "GameFontNormal", x = 8, gapBefore = 6, gapAfter = 2 },
    text = { font = "GameFontHighlight", x = 16, gapBefore = 0, gapAfter = 3 },
}
function LP.Show()
    local f = frame or Build()
    f.body:Hide()
    f.lines = f.lines or {}
    local y, n = -36, 0
    local width = (f:GetWidth() or 540) - 40
    for i, l in ipairs(Lines()) do
        local kind = l.head and "head" or (l.sub and "sub" or "text")
        local st = STYLE[kind]
        n = n + 1
        local fs = f.lines[n]
        if not fs then
            fs = f:CreateFontString(nil, "OVERLAY")
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(true)
            if fs.SetSpacing then fs:SetSpacing(2) end
            f.lines[n] = fs
        end
        fs:SetFontObject(st.font)
        if i > 1 then y = y - st.gapBefore end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", 20 + st.x, y)
        fs:SetWidth(width - st.x)
        fs:SetText(l.head or l.sub or l.text or "")
        fs:Show()
        y = y - (fs:GetStringHeight() or 14) - st.gapAfter
    end
    for i = n + 1, #f.lines do f.lines[i]:Hide() end
    f.show:Refresh()
    local h = -y + 50
    f:SetHeight(math.max(160, math.min(h, (UIParent:GetHeight() or 800) * 0.85)))
    f:Show()
end

function LP.Toggle()
    if frame and frame:IsShown() then frame:Hide() else LP.Show() end
end

-- once per login, a few seconds in (once prices and recipes are loaded); never in combat
local shownThisLogin = false
local function Maybe()
    if shownThisLogin or not ns.db or S().loginPlan == false then return end
    if InCombatLockdown() then C_Timer.After(5, Maybe); return end
    shownThisLogin = true
    ns.SafeCall("today's plan", LP.Show)
end
ns.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    if isLogin or isReload then C_Timer.After(6, Maybe) end
end)
