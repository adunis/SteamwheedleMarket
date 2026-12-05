-- GoldCraftForever: minimap button and the addon tray entry
--   Left-click: open/close the window.  Right-click: a menu (settings, mini mode, AI export,
--   tutorial).  Shift-click: mini mode.
--   Drag it around the minimap. Hide it in Settings (the addon tray entry stays).
-- The addon tray (the button by the minimap that lists addons) calls the functions named in the
-- .toc file: GoldCraftForever_OnAddonCompartmentClick / Enter / Leave.
local _, ns = ...
local W = ns.Widgets

local MB = {}
ns.MinimapButton = MB

local function Menu(owner)
    ns.Widgets.PopupMenu(owner or UIParent, {
        { text = ns.Tr("Open the window"), func = function() ns.UI:Show() end },
        { text = ns.Tr("Mini mode"), func = function() ns.Mini.Toggle() end },
        -- LOCAL MODIFICATION (2026-12-05): cooldown timers for all characters
        { text = ns.Tr("Cooldown timers"), func = function() ns.CooldownTimers.Toggle() end },
        -- LOCAL MODIFICATION: the Tracker entry is gone (tracker window switched off)
        { text = ns.Tr("Today's plan"), func = function() ns.LoginPlan.Toggle() end },
        { text = ns.Tr("Trade chat deals"), func = function() ns.TradeChat.Toggle() end },
        { text = ns.Tr("Export for AI"), func = function() ns.ExportWindow.Show() end },
        { text = ns.Tr("Settings"), func = function() ns.SettingsPanel.Open() end },
        { text = ns.Tr("Tutorial"), func = function() ns.UI:Show(); ns.Tutorial.Start() end },
    })
end

local function Click(button, owner)
    if button == "RightButton" then Menu(owner)
    elseif IsShiftKeyDown() then ns.Mini.Toggle()
    else ns.UI:Toggle() end
end

-- Kept deliberately light: hovering works nothing out, so it can never stutter.
local function TooltipBody(tt)
    tt:AddLine(ns.Tr("GoldCraftForever ") .. W.Gray("v" .. ns.VERSION))
    tt:AddDoubleLine("|cffffd100" .. ns.Tr("Click") .. "|r", ns.Tr("Open or close the window"), 1, 1, 1, 0.9, 0.9, 0.9)
    tt:AddDoubleLine("|cffffd100" .. ns.Tr("Shift-click") .. "|r", ns.Tr("Mini mode"), 1, 1, 1, 0.9, 0.9, 0.9)
    tt:AddDoubleLine("|cffffd100" .. ns.Tr("Right-click") .. "|r", ns.Tr("Menu: tracker, trade deals, settings and more"), 1, 1, 1, 0.9, 0.9, 0.9)
end
-- the one button's tooltip and clicks, also used by the broker launcher (Market/OtherAddons.lua)
ns.ButtonTooltip, ns.ButtonClick = TooltipBody, Click

local function Place(btn)
    local angle = math.rad(ns.db.settings.minimap.angle or 215)
    local r = (Minimap:GetWidth() / 2) + 5
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function MB.Create()
    if MB.button or not Minimap then return end
    local b = CreateFrame("Button", "GoldCraftForeverMinimapButton", Minimap)
    MB.button = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture("Interface\\AddOns\\SteamwheedleMarket\\Media\\icon")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetScript("OnClick", function(self, button) Click(button, self) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        TooltipBody(GameTooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            ns.db.settings.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
            Place(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    Place(b)
    MB.Apply()
end

function MB.Apply()
    if not MB.button then return end
    local s = ns.db.settings
    -- LOCAL MODIFICATION: "through LibDBIcon" left on while no addon has loaded LibDBIcon used to
    -- leave no button at all: our own one shows then
    local viaLib = s.useDBIcon and ns.OtherAddons and ns.OtherAddons.dbicon
    local show = not s.minimap.hide
    if s.useDBIcon then show = not viaLib end
    MB.button:SetShown(show and true or false)
end

-- LOCAL MODIFICATION (2026-12-03): the button back where you can see it: shown, on top of the
-- minimap's own buttons, at its default place (/swm minimap, and once after this update)
function MB.Reset()
    local s = ns.db.settings
    s.minimap = s.minimap or {}
    s.minimap.hide = false
    s.minimap.angle = 215
    if s.useDBIcon and not (ns.OtherAddons and ns.OtherAddons.dbicon) then s.useDBIcon = false end
    if not MB.button then MB.Create() end
    if MB.button then
        MB.button:SetFrameStrata("HIGH")
        Place(MB.button)
    end
    MB.Apply()
end

table.insert(ns.onLoad, function()
    MB.Create()
    local s = ns.db.settings
    if not s.minimapShown20261203 then
        s.minimapShown20261203 = true
        MB.Reset()
    end
    if MB.button then MB.button:SetFrameStrata("HIGH") end
    -- once other addons have loaded their libraries (LibDBIcon), decide again which button shows
    C_Timer.After(4, function() ns.SafeCall("minimap button", MB.Apply) end)
end)

-- addon tray (named in GoldCraftForever.toc)
function GoldCraftForever_OnAddonCompartmentClick(_, button, frame) Click(button, frame or MB.button) end
function GoldCraftForever_OnAddonCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame or UIParent, "ANCHOR_LEFT")
    TooltipBody(GameTooltip)
    GameTooltip:Show()
end
function GoldCraftForever_OnAddonCompartmentLeave() GameTooltip:Hide() end

-- key bindings (Bindings.xml)
BINDING_HEADER_GOLDCRAFTFOREVER = "GoldCraftForever"
BINDING_NAME_GOLDCRAFTFOREVER_TOGGLE = ns.Tr("Open / close the window")
BINDING_NAME_GOLDCRAFTFOREVER_MINI = ns.Tr("Open / close mini mode")
BINDING_NAME_GOLDCRAFTFOREVER_EXPORT = ns.Tr("Export for AI")
function GoldCraftForever_Export() ns.ExportWindow.Toggle() end
function GoldCraftForever_ToggleWindow() ns.UI:Toggle() end
function GoldCraftForever_ToggleMini() ns.Mini.Toggle() end
