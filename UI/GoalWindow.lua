-- GoldCraftForever: the gold-goal window (/swm target, or Goal planner on Home).
-- Type how much gold you want on your account; it shows how to get there (Reports/GoalPlan.lua).
local _, ns = ...
local W = ns.Widgets

local GW = {}
ns.GoalWindow = GW

local LINES = 10

local function Build()
    local f = W.Window("GoldCraftForeverGoal", 460, 250, ns.Tr("Gold goal"))
    GW.frame = f
    local label = W.FS(f, "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", 12, -34)
    label:SetText(ns.Tr("Gold on my account:"))
    f.box = W.EditBox(f, 90, "500g", nil, function(text)
        local c = ns.ParseMoney(text or "")
        ns.db.settings.goalTotal = (c and c > 0) and c or nil
        ns.Fire("SETTINGS_CHANGED")
        GW.Draw()
    end, "InputBoxTemplate")
    f.box:SetPoint("LEFT", label, "RIGHT", 10, 0)
    local hint = W.FS(f, "GameFontDisableSmall")
    hint:SetPoint("LEFT", f.box, "RIGHT", 8, 0)
    hint:SetText(ns.Tr("press Enter"))
    f.lines = {}
    for i = 1, LINES do
        local fs = W.FS(f, "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 12, -60 - (i - 1) * 18)
        fs:SetPoint("RIGHT", -12, 0)
        fs:SetWordWrap(false)
        f.lines[i] = fs
    end
    f.plan = W.Button(f, 120, ns.Tr("Today's plan"), function() if ns.UI then ns.UI:Show("home") end end,
        ns.Tr("Today's plan"), ns.Tr("Opens Home, where today's plan lists the steps: what to sell, buy and craft."))
    f.plan:SetPoint("BOTTOMLEFT", 10, 10)
    f:Hide()
end

function GW.Draw()
    local f = GW.frame
    if not (f and f:IsShown()) then return end
    local s = ns.db.settings
    if not f.box:HasFocus() then f.box:SetQuietly(s.goalTotal and (math.floor(s.goalTotal / 10000) .. "g") or "") end
    local ok, g = pcall(ns.GoalPlan.Build)
    local lines = ns.GoalPlan.Lines(ok and g or nil)
    for i = 1, LINES do f.lines[i]:SetText(lines[i] or "") end
end

function GW.Show()
    if not GW.frame then Build() end
    GW.frame:Show()
    GW.Draw()
end

function GW.Toggle()
    if GW.frame and GW.frame:IsShown() then GW.frame:Hide() else GW.Show() end
end

for _, msg in ipairs({ "PRICES_UPDATED", "INVENTORY_UPDATED", "GOLD_UPDATED", "SETTINGS_CHANGED" }) do
    ns.Listen(msg, function() if GW.frame and GW.frame:IsShown() then ns.SafeCall("goal", GW.Draw) end end)
end
