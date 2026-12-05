-- GoldCraftForever: the "new scans were shared with you" strip under the main window.
-- Scans from friends and Community prices wait in an inbox (Sharing/FriendSync.lua) so nothing
-- is recalculated while you play. This strip shows them when you open the window: Import them
-- all at once, or thank whoever sent one with an automatic whisper.
local _, ns = ...
local W = ns.Widgets
local Skin = ns.Skin

local IB = {}
ns.Inbox = IB

local ROW_H = 22
local snoozed = false -- "Not now": hidden until the window is opened again

local function Create()
    if IB.f then return IB.f end
    local main = ns.UI and ns.UI.frame
    if not main then return nil end
    local f = CreateFrame("Frame", nil, main, "BackdropTemplate")
    IB.f = f
    f:SetPoint("TOPLEFT", main, "BOTTOMLEFT", 0, 2)
    f:SetPoint("TOPRIGHT", main, "BOTTOMRIGHT", 0, 2)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
        f:SetBackdropColor(0.05, 0.04, 0.02, 0.95)
        f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1)
    end
    if Skin and Skin.On() then Skin.Leather(f) end
    f:EnableMouse(true)
    f.title = W.FS(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -8)
    f.import = W.Button(f, 90, ns.Tr("Import"), function() ns.Friends.ImportInbox() end,
        ns.Tr("Import"), ns.Tr("Adds these prices to yours and updates everything once. Until then, nothing is recalculated, so your game stays smooth."))
    f.import:SetPoint("TOPRIGHT", -10, -5)
    f.later = W.Button(f, 80, ns.Tr("Not now"), function() snoozed = true; IB.Draw() end,
        ns.Tr("Not now"), ns.Tr("Keeps them waiting. They show again next time you open the window."))
    f.later:SetPoint("RIGHT", f.import, "LEFT", -6, 0)
    f.rows = {}
    f:Hide()
    return f
end

local function Row(f, i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, f)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 16, -30 - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", -10, 0)
    r.text = W.FS(r, "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 0, 0)
    r.thank = W.Button(r, 110, "", function(self) if self.market then ns.Friends.Thank(self.market) end end,
        ns.Tr("Thank them"), ns.Tr("Sends them a short whisper: thanks for the scan. Only once per person."))
    r.thank:SetPoint("RIGHT", 0, 0)
    f.rows[i] = r
    return r
end

function IB.Draw()
    local main = ns.UI and ns.UI.frame
    if not main then return end
    local list = ns.Friends and ns.Friends.InboxList and ns.Friends.InboxList() or {}
    if #list == 0 or snoozed or not main:IsShown() then
        if IB.f then IB.f:Hide() end
        return
    end
    local f = Create()
    if not f then return end
    f.title:SetText(#list == 1 and ns.Tr("Someone shared a newer auction house scan with you. Import it?")
        or ns.Tr("People shared newer auction house scans with you. Import them?"))
    for i, e in ipairs(list) do
        local r = Row(f, i)
        local from = e.anon and ns.Tr("a GoldCraftForever user") or (e.from or "?")
        r.text:SetText(ns.HouseIcon(e.house) .. W.GOLD .. ns.Tr(e.house) .. "|r  " .. W.Gray(ns.Tr("from ")) .. from
            .. W.Gray("  ·  " .. ns.Tr("scanned ") .. ns.Age(e.t) .. "  ·  " .. (e.items or 0) .. ns.Tr(" items")
            .. ((e.earlier or 0) > 0 and ("  ·  " .. string.format(ns.Tr("+%d earlier days for price history"), e.earlier)) or "")))
        local canThank = not e.anon and e.from ~= nil
        r.thank:SetShown(canThank)
        r.thank.market = e.market
        if canThank then
            r.thank:SetText(e.thanked and ns.Tr("Thanked") or ns.Tr("Thank them"))
            r.thank:SetEnabled(not e.thanked)
        end
        r:Show()
    end
    for i = #list + 1, #f.rows do f.rows[i]:Hide() end
    f:SetHeight(36 + #list * ROW_H)
    f:Show()
end

function IB.OnMainShown()
    snoozed = false
    IB.Draw()
end

ns.Listen("INBOX_UPDATED", function() ns.SafeCall("inbox", IB.Draw) end)
