-- GoldCraftForever: SELL / HOLD / CRAFT / PLAN badges on item icons in other bag windows (0.24.0)
--   The same labels as our own bag window's Auction view, so you see what to do with an item
--   whichever bags you use. Each bag addon is reached only the way it supports:
--     - the game's own bags and Bagnon: drawn by the item-lock code that already decorates them
--       (Characters/ItemLocks.lua calls Badges.Apply)
--     - Baganator and BagSmith: their public corner-widget interface (RegisterCornerWidget), so
--       players can move or turn off the badge in those addons' own settings
--   Any other bag addon is left alone: nothing is hooked that it doesn't offer.
--   Settings > Bags > "Badges on items" turns them all off.
local _, ns = ...

local Badges = {}
ns.BagBadges = Badges

-- Native slots may already be decorated while parked behind the custom bags.
local labels = setmetatable({}, { __mode = "k" })
local function On()
    if ns.Gamepad and ns.Gamepad.Enabled() then return false end
    local b = ns.db and ns.db.settings and ns.db.settings.bags
    return not (b and (b.badges == false or b.vanilla == true))
end

local function BadgeForItem(id, link, quality, bound, count)
    if not (id and On()) then return nil end
    local ok, d = pcall(function() return ns.BagData.BadgeFor(ns.BagData.Describe(id, link, quality, bound, count)) end)
    return ok and d or nil
end

-- a small label in the icon's top-left corner (the lock icon sits top-right)
function Badges.Apply(btn, bag, slot)
    if not btn or btn.gcfOurs then return end
    local info = bag and slot and C_Container.GetContainerItemInfo(bag, slot)
    local d = info and BadgeForItem(info.itemID, info.hyperlink, info.quality, info.isBound, info.stackCount)
    if not d then
        if btn.gcfBadge then btn.gcfBadge:SetText("") end
        return
    end
    if not btn.gcfBadge then
        btn.gcfBadge = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.gcfBadge:SetPoint("TOPLEFT", -2, 3)
        local f = btn.gcfBadge:GetFont()
        if f then btn.gcfBadge:SetFont(f, 9, "OUTLINE") end
        btn.gcfBadge:SetDrawLayer("OVERLAY", 7)
    end
    labels[btn.gcfBadge] = true
    btn.gcfBadge:SetText(d.tag)
    btn.gcfBadge:SetTextColor(d.color[1], d.color[2], d.color[3])
end

---------------------------------------------------------------------------
-- Baganator and BagSmith: corner widgets
---------------------------------------------------------------------------
local function OnInit(itemButton)
    local fs = itemButton:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local f = fs:GetFont()
    if f then fs:SetFont(f, 9, "OUTLINE") end
    labels[fs] = true
    fs.sizeFont = true
    return fs
end

-- details: the item the corner belongs to (its itemID / itemLink, quality, isBound, itemCount)
local function OnUpdate(widget, details)
    if type(details) ~= "table" then return false end
    local id = details.itemID
    if not id and details.itemLink and C_Item and C_Item.GetItemInfoInstant then id = C_Item.GetItemInfoInstant(details.itemLink) end
    if not id then return false end
    local d = BadgeForItem(id, details.itemLink, details.quality, details.isBound, details.itemCount)
    if not d then return false end
    widget:SetText(d.tag)
    widget:SetTextColor(d.color[1], d.color[2], d.color[3])
    return true
end

local registered = {}
local function Register(name, api)
    if registered[name] or type(api) ~= "table" or type(api.RegisterCornerWidget) ~= "function" then return end
    registered[name] = true
    local ok = pcall(api.RegisterCornerWidget, ns.Tr("GoldCraftForever: what to do"), "goldcraftforever_badge", OnUpdate, OnInit,
        { corner = "top_left", priority = 1 }, false)
    if not ok then registered[name] = nil end
end

local function TryRegister()
    if type(Baganator) == "table" then Register("Baganator", Baganator.API) end
    if type(BagSmith) == "table" then Register("BagSmith", BagSmith.API) end
end

-- ask them to redraw after prices or the plan change
function Badges.Refresh()
    if not On() then
        for label in pairs(labels) do label:SetText("") end
    end
    for _, api in ipairs({ type(Baganator) == "table" and Baganator.API, type(BagSmith) == "table" and BagSmith.API }) do
        if type(api) == "table" and type(api.RequestItemButtonsRefresh) == "function" then pcall(api.RequestItemButtonsRefresh) end
    end
end

table.insert(ns.onLoad, function() C_Timer.After(2, function() ns.SafeCall("badges", TryRegister) end) end)
ns.On("ADDON_LOADED", function(name) if name == "Baganator" or name == "BagSmith" then C_Timer.After(1, function() ns.SafeCall("badges", TryRegister) end) end end)
ns.Listen("PRICES_UPDATED", function() Badges.Refresh() end)
ns.Listen("RECIPES_UPDATED", function() Badges.Refresh() end)
ns.Listen("SETTINGS_CHANGED", function() Badges.Refresh() end)
