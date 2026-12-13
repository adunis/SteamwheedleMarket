-- GoldCraftForever: a small window showing text ready to copy (Ctrl+C)
-- Addons can't open a web browser or reach the clipboard, so links, debug info and error
-- reports are shown selected in a box: press Ctrl+C, then paste them where you need them.
--   ns.CopyWindow.Show(title, intro, text, extraButton)
local _, ns = ...
local W = ns.Widgets

local C = {}
ns.CopyWindow = C

local function Create()
    if C.frame then return end
    local f = CreateFrame("Frame", "GoldCraftForeverCopy", UIParent, "BackdropTemplate")
    C.frame = f
    if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropColor(0.04, 0.04, 0.06, 0.97); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 1) end
    if ns.Skin and ns.Skin.On() and f.SetBackdrop then f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 }); f:SetBackdropColor(0.04, 0.03, 0.02, 0.6); f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1); ns.Skin.Leather(f) end
    f:SetSize(560, 360)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "GoldCraftForeverCopy")
    f.title = W.FS(f, "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 14, -12)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    f.intro = W.FS(f, "GameFontHighlightSmall")
    f.intro:SetPoint("TOPLEFT", 14, -36)
    f.intro:SetPoint("RIGHT", -14, 0)
    if f.intro.SetWordWrap then f.intro:SetWordWrap(true) end
    f.area = W.TextArea(f, false)
    f.area:SetPoint("TOPLEFT", 14, -70)
    f.area:SetPoint("BOTTOMRIGHT", -34, 40)
    local eb = f.area.edit
    eb:SetScript("OnTextChanged", function(self, user)
        if user and C.text and self:GetText() ~= C.text then self:SetText(C.text); self:HighlightText() end
    end)
    eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    eb:SetScript("OnEscapePressed", function() f:Hide() end)
    local bg = W.Panel(f, 0.35)
    bg:SetPoint("TOPLEFT", f.area, "TOPLEFT", -4, 4)
    bg:SetPoint("BOTTOMRIGHT", f.area, "BOTTOMRIGHT", 26, -4)
    bg:SetFrameLevel(math.max(0, (f.area:GetFrameLevel() or 1) - 1))
    local hint = W.FS(f, "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", 14, 16)
    hint:SetText(ns.Tr("It's selected: press Ctrl+C to copy, then paste it where you need it."))
    f.extra = W.Button(f, 110, "", function() if C.extraFn then C.extraFn() end end)
    f.extra:SetPoint("BOTTOMRIGHT", -14, 10)
    f:Hide()
end

function C.Show(title, intro, text, extraLabel, extraFn)
    Create()
    local f = C.frame
    f.title:SetText(title or "")
    f.intro:SetText(intro or "")
    C.text = text or ""
    f.extra:SetShown(extraLabel ~= nil)
    if extraLabel then f.extra:SetText(extraLabel) end
    C.extraFn = extraFn
    f:SetHeight(math.min(520, math.max(220, 120 + select(2, C.text:gsub("\n", "")) * 13)))
    f:Show()
    local eb = f.area.edit
    eb:SetText(C.text)
    eb:SetCursorPosition(0)
    if not ns.Gamepad.Enabled() then eb:SetFocus() end
    eb:HighlightText()
end

-- the same text again (after Clear, say)
function C.Update(text)
    if not (C.frame and C.frame:IsShown()) then return end
    C.text = text or ""
    C.frame.area.edit:SetText(C.text)
    C.frame.area.edit:HighlightText()
end
