-- GoldCraftForever: working with other addons (all optional; none is ever required)
--
--   Auctionator / TradeSkillMaster   their prices fill in items GoldCraftForever has no scan of
--                                    (marked "about", never used for sales rates or trends)
--   Mastercraft                      noticed, and the short tooltip leaves out the lines it already
--                                    shows (your characters' counts and the vendor price)
--   LibDataBroker                    a launcher for broker bars (Titan Panel, Bazooka, ElvUI...)
--   LibDBIcon                        optional: the minimap button through the shared library, so
--                                    minimap button collectors gather it
-- The libraries aren't bundled: when another addon has loaded them, GoldCraftForever uses them.
local _, ns = ...

local OA = {}
ns.OtherAddons = OA

local CALLER = "GoldCraftForever"

local function Loaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, l = pcall(C_AddOns.IsAddOnLoaded, name)
        return ok and l and true or false
    end
    return IsAddOnLoaded and IsAddOnLoaded(name) and true or false
end
OA.Loaded = Loaded

local function S() return ns.db.settings end

---------------------------------------------------------------------------
-- Prices from Auctionator or TSM, for items with no scan of our own
---------------------------------------------------------------------------
local function FromAuctionator(id)
    -- LOCAL MODIFICATION: Auctionator's prices are no longer used (its features are in
    -- Market/AuctionTools.lua and it's meant to be turned off). Set useAuctionator = true to read them again.
    if S().useAuctionator ~= true then return nil end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.GetAuctionPriceByItemID) then return nil end
    local ok, p = pcall(api.GetAuctionPriceByItemID, CALLER, id)
    return ok and type(p) == "number" and p > 0 and p or nil
end

local function FromTSM(id)
    if not (TSM_API and TSM_API.GetCustomPriceValue) then return nil end
    local ok, p = pcall(TSM_API.GetCustomPriceValue, "DBMinBuyout", "i:" .. id)
    return ok and type(p) == "number" and p > 0 and p or nil
end

-- price, source name ("Auctionator" / "TSM") or nil
function ns.ExtPrice(id)
    if not id or S().extPrices == false then return nil end
    local first, second = FromAuctionator, FromTSM
    local a, b = "Auctionator", "TSM"
    if S().extFirst == "TSM" then first, second, a, b = FromTSM, FromAuctionator, "TSM", "Auctionator" end
    local p = first(id)
    if p then return p, a end
    p = second(id)
    if p then return p, b end
end

---------------------------------------------------------------------------
-- Mastercraft
---------------------------------------------------------------------------
function OA.HasMastercraft() return Loaded(ns.Tr("Mastercraft")) end

-- leave out tooltip lines Mastercraft already shows?
function ns.HideDupes() return S().hideDupes ~= false and OA.HasMastercraft() end

---------------------------------------------------------------------------
-- Broker launcher and LibDBIcon
---------------------------------------------------------------------------
-- Only when asked (Settings > Other addons): otherwise minimap button collectors would show a
-- second GoldCraftForever button next to our own.
function OA.SetupBroker()
    if OA.ldbObject or not LibStub then return end
    if not (S().useBroker or S().useDBIcon) then return end
    local ldb = LibStub("LibDataBroker-1.1", true)
    if not ldb then return end
    OA.ldbObject = ldb:NewDataObject("GoldCraftForever", {
        type = "launcher", label = "GoldCraftForever", text = "GoldCraftForever",
        icon = "Interface\\Icons\\INV_Misc_Coin_02",
        OnClick = function(frame, button) ns.SafeCall("broker", ns.ButtonClick, button, frame) end,
        OnTooltipShow = function(tt) ns.SafeCall("broker", ns.ButtonTooltip, tt) end,
    })
    local icon = LibStub("LibDBIcon-1.0", true)
    if icon and OA.ldbObject then
        S().dbicon = S().dbicon or { hide = true }
        S().dbicon.hide = not S().useDBIcon
        pcall(icon.Register, icon, "GoldCraftForever", OA.ldbObject, S().dbicon)
        OA.dbicon = icon
    end
end

-- switch between our own minimap button and the LibDBIcon one
function OA.UseDBIcon(on)
    S().useDBIcon = on and true or false
    if on then OA.SetupBroker() end
    if OA.dbicon then
        S().dbicon.hide = not on
        if on then OA.dbicon:Show("GoldCraftForever") else OA.dbicon:Hide("GoldCraftForever") end
    end
    S().minimap.hide = on and true or S().minimap.hide
    if ns.MinimapButton and ns.MinimapButton.Apply then ns.MinimapButton.Apply() end
end

table.insert(ns.onLoad, function()
    -- other addons may load their libraries after us: try again once everything is in
    C_Timer.After(3, function() ns.SafeCall("broker", OA.SetupBroker) end)
    if OA.HasMastercraft() and not S().mastercraftSeen then
        S().mastercraftSeen = true
        ns.Print(ns.Tr("Mastercraft is installed too: GoldCraftForever's short tooltip leaves out the lines Mastercraft already shows (Settings > Other addons)."))
    end
end)
