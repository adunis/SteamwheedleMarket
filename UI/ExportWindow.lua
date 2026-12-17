-- GoldCraftForever: the AI export window
--   Pick 7 / 14 / 30 days and whether to include friends' data, then "Make report".
--   The report is selected in the box: press Ctrl+C and paste it into Claude, ChatGPT...
--   The last 4 reports are listed at the bottom (click one to see or copy it again) and are kept
--   in the saved file, which the game writes when you log out or type /reload.
local _, ns = ...
local W = ns.Widgets

local X = {}
ns.ExportWindow = X

local DAYS = { 7, 14, 30 }

local function Status(text) if X.frame then X.frame.status:SetText(text or "") end end

local function ShowText(text)
    local eb = X.frame.area.edit
    X.current = text or ""
    eb:SetText(X.current)
    eb:SetCursorPosition(0)
    if not ns.Gamepad.Enabled() then eb:SetFocus() end
    eb:HighlightText()
end

function X.DrawSaved()
    local f = X.frame
    for i = 1, ns.Export.KEEP do
        local b, e = f.saved[i], ns.db.exports[i]
        if e then
            b:SetText(date("%b %d %H:%M", e.t) .. " (" .. (e.days or "?") .. "d)")
            b:Show()
        else
            b:Hide()
        end
    end
    f.savedLabel:SetShown(ns.db.exports[1] ~= nil)
end

local function Make()
    local s = ns.db.settings
    Status(ns.Tr("Making the report... (loading item names)"))
    ns.Export.MakeWhenReady(s.exportDays, s.exportFriends, function(text)
        if not text then return end
        X.Shown(text)
    end, function(missing)
        if missing > 0 then Status(ns.Tr("Making the report... loading item names (") .. missing .. ns.Tr(" still loading)")) end
    end)
end

function X.Shown(text)
    ShowText(text)
    local lines = select(2, text:gsub("\n", "")) + 1
    Status("|cff4cd137Report ready|r (" .. lines .. ns.Tr(" lines). It's selected: press |cffffff00Ctrl+C|r, then paste into your AI chat. ")
        .. "|cff808080Saved too: /reload or log out to write it to GoldCraftForever.lua in your SavedVariables folder.|r")
    X.DrawSaved()
end

local function Create()
    if X.frame then return end
    local s = ns.db.settings
    local f = CreateFrame("Frame", "GoldCraftForeverExport", UIParent, "BackdropTemplate")
    X.frame = f
    if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropColor(0.04, 0.04, 0.06, 0.97); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 1) end
    if ns.Skin and ns.Skin.On() and f.SetBackdrop then f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 }); f:SetBackdropColor(0.04, 0.03, 0.02, 0.6); f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1); ns.Skin.Leather(f) end
    f:SetSize(720, 520)
    f:SetPoint("CENTER")
    W.Layered(f)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "GoldCraftForeverExport")

    local title = W.FS(f, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(ns.Tr("Export for AI"))
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    local intro = W.FS(f, "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", 14, -34)
    intro:SetPoint("RIGHT", -14, 0)
    intro:SetText(ns.Tr("A report of your week for an AI to analyze: earnings and hours, best recipes, market moves, staple trends, gathering rates")
        .. ns.Tr(" and friends' finds (marked as theirs). Ends with questions to ask."))

    local label = W.FS(f, "GameFontNormal")
    label:SetPoint("TOPLEFT", 14, -62)
    label:SetText(ns.Tr("Days:"))
    f.dayBtns = {}
    local prev = label
    for _, d in ipairs(DAYS) do
        local b = W.Button(f, 44, tostring(d), function() s.exportDays = d; X.Refresh() end, ns.Tr("Cover the last ") .. d .. ns.Tr(" days"))
        b:SetPoint("LEFT", prev, "RIGHT", 6, 0)
        b.days = d
        f.dayBtns[#f.dayBtns + 1] = b
        prev = b
    end
    f.friends = W.Check(f, ns.Tr("Include friends' data"), function() return s.exportFriends end, function(v) s.exportFriends = v end,
        ns.Tr("Friends' data"), ns.Tr("Recipes friends know that make money at your prices, and gathering spots faster than yours. Always marked [Friend: name] so it isn't mistaken for yours."))
    f.friends:SetPoint("LEFT", prev, "RIGHT", 16, 0)
    local make = W.Button(f, 120, ns.Tr("Make report"), Make, ns.Tr("Make a new report"), ns.Tr("Builds it from your latest data and selects it for copying."))
    make:SetPoint("TOPRIGHT", -16, -58)

    f.area = W.TextArea(f, false)
    f.area:SetPoint("TOPLEFT", 14, -88)
    f.area:SetPoint("BOTTOMRIGHT", -34, 66)
    local eb = f.area.edit
    -- copy-only: typing puts the report back and selects it again
    eb:SetScript("OnTextChanged", function(self, user)
        if user and X.current and self:GetText() ~= X.current then self:SetText(X.current); self:HighlightText() end
    end)
    eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    local bg = W.Panel(f, 0.35)
    bg:SetPoint("TOPLEFT", f.area, "TOPLEFT", -4, 4)
    bg:SetPoint("BOTTOMRIGHT", f.area, "BOTTOMRIGHT", 26, -4)
    bg:SetFrameLevel(math.max(0, (f.area:GetFrameLevel() or 1) - 1))

    f.status = W.FS(f, "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", 14, 40)
    f.status:SetPoint("RIGHT", -14, 0)
    f.savedLabel = W.FS(f, "GameFontNormalSmall")
    f.savedLabel:SetPoint("BOTTOMLEFT", 14, 16)
    f.savedLabel:SetText(ns.Tr("Saved reports:"))
    f.saved = {}
    prev = f.savedLabel
    for i = 1, ns.Export.KEEP do
        local b = W.Button(f, 130, "", function()
            local e = ns.db.exports[i]
            if e then ShowText(e.text); Status("Report from " .. date("%b %d %H:%M", e.t) .. " (" .. (e.days or "?") .. " days). Selected: Ctrl+C to copy.") end
        end, ns.Tr("Show this report again"))
        b:SetHeight(20)
        b:SetPoint("LEFT", prev, "RIGHT", 6, 0)
        f.saved[i] = b
        prev = b
    end
end

function X.Refresh()
    local f = X.frame
    if not f then return end
    for _, b in ipairs(f.dayBtns) do
        local on = b.days == ns.db.settings.exportDays
        b:SetText(on and ("|cffffd100" .. b.days .. "|r") or tostring(b.days))
    end
    f.friends:Refresh()
    X.DrawSaved()
end

-- open the window and make a fresh report (days optional)
function X.Show(days)
    Create()
    if days then ns.db.settings.exportDays = days end
    X.frame:Show()
    X.Refresh()
    Make()
end

function X.Toggle()
    if X.frame and X.frame:IsShown() then X.frame:Hide() else X.Show() end
end
