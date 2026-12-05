-- GoldCraftForever: "What's new" — the changelog (Core/Changelog.lua) in a window.
-- Opens by itself once after the addon updates. The ! button and /swm changelog open it too.
local _, ns = ...
local W = ns.Widgets

local N = {}
ns.WhatsNew = N

local function Text()
    local out = {}
    for _, v in ipairs(ns.CHANGELOG) do
        out[#out + 1] = "|cffffd100Version " .. v.version .. "|r  |cff808080" .. v.date .. "|r"
        for _, c in ipairs(v.changes) do out[#out + 1] = "  - " .. c end
        out[#out + 1] = " "
    end
    return table.concat(out, "\n")
end

function N.Show()
    if not N.frame then
        local f = CreateFrame("Frame", "GoldCraftForeverWhatsNew", UIParent, "BackdropTemplate")
        N.frame = f
        if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropColor(0.04, 0.04, 0.06, 0.97); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 1) end
        if ns.Skin and ns.Skin.On() and f.SetBackdrop then f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 }); f:SetBackdropColor(0.04, 0.03, 0.02, 0.6); f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1); ns.Skin.Leather(f) end
        f:SetSize(620, 460)
        f:SetPoint("CENTER")
        W.Layered(f)
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        local title = W.FS(f, "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText(ns.Tr("What's new in GoldCraftForever"))
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 0, 0)
        local area = W.TextArea(f, true)
        area:SetPoint("TOPLEFT", 14, -40)
        area:SetPoint("BOTTOMRIGHT", -32, 14)
        f.area = area
        tinsert(UISpecialFrames, "GoldCraftForeverWhatsNew")
    end
    N.frame.area.edit:SetText(Text())
    N.frame:Show()
end

-- once per new version (not on a first install: the tutorial covers that)
table.insert(ns.onLoad, function(db)
    local s = db.settings
    -- users of 0.7 and older had no lastVersionSeen yet: their saved scans give them away
    local previous = s.lastVersionSeen or ((next(db.scans) or next(db.recipes)) and "0.7.0")
    if previous and previous ~= ns.VERSION then
        C_Timer.After(4, function()
            ns.Print("Updated to v" .. ns.VERSION .. ". Click the ! button in the window (or /swm changelog) for what's new.")
            N.Show()
        end)
    end
    s.lastVersionSeen = ns.VERSION
end)
