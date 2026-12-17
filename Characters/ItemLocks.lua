-- GoldCraftForever: lock items so they don't get sold by accident
--
--   Lock / unlock:  Alt + left-click an item in your bags (default bags and Bagnon), the key binding
--                   "Lock/unlock the item under the mouse", or /swm lock <item>.
--   A lock covers that item everywhere, on every character: db.locks[itemID] = true.
--   Locked items get a lock icon on their bag slot and a "Locked" line in the tooltip.
--
-- If a locked item is sold anyway (your click or another addon's junk seller), Characters/VendorLedger.lua
-- tells us, and we buy it straight back from the merchant's buyback tab, with a warning on screen and
-- in chat. If the game doesn't let an addon buy back on its own, a big "Buy it back" button appears
-- instead: one click and it's back.
local _, ns = ...

local L = {}
ns.Locks = L

local LOCK_ICON = "Interface\\PetBattles\\PetBattle-LockIcon"
L.ICON = LOCK_ICON

local function S() return ns.db.settings end

-- Dynamic gear locks are per character. Never write them to account locks.
function L.IsLocked(itemID)
    return itemID and ((ns.db.locks and ns.db.locks[itemID] == true)
        or (BabasGearMarks and BabasGearMarks.locked(itemID))) or false
end
ns.On("PLAYER_ENTERING_WORLD", function()
    if BabasGearMarks then BabasGearMarks.changed = function() ns.Fire("LOCKS_UPDATED") end end
end)

function L.Toggle(itemID)
    if not itemID then return end
    ns.db.locks = ns.db.locks or {}
    if ns.db.locks[itemID] then ns.db.locks[itemID] = nil else ns.db.locks[itemID] = true end
    local name = ns.ItemName(itemID)
    if not ns.db.locks[itemID] and BabasGearMarks and BabasGearMarks.locked(itemID) then
        ns.Print("Manual lock removed. Equip Picker still protects " .. name)
        ns.Fire("LOCKS_UPDATED")
        return
    end
    ns.Print((ns.db.locks[itemID] and ("|T" .. LOCK_ICON .. ns.Tr(":14|t Locked ") .. name .. ns.Tr(": it won't be sold by accident."))) or (ns.Tr("Unlocked ") .. name .. "."))
    ns.Fire("LOCKS_UPDATED")
end

-- key binding: the item in the tooltip under the mouse
function GoldCraftForever_ToggleLock()
    local _, link = GameTooltip:GetItem()
    local id = link and ns.ParseItemID(link)
    if id then L.Toggle(id) else ns.Print(ns.Tr("Point at an item first.")) end
end
BINDING_NAME_GOLDCRAFTFOREVER_LOCK = ns.Tr("Lock/unlock the item under the mouse")

---------------------------------------------------------------------------
-- Buying a sold locked item back
---------------------------------------------------------------------------
local function BuybackIndex(itemID)
    if type(GetNumBuybackItems) ~= "function" then return nil end
    for i = GetNumBuybackItems() or 0, 1, -1 do
        local link = GetBuybackItemLink and GetBuybackItemLink(i)
        if link and ns.ParseItemID(link) == itemID then return i end
    end
end

local popup
local function ShowPopup(itemID, qty)
    local W = ns.Widgets
    if not popup then
        popup = CreateFrame("Frame", "GoldCraftForeverLockPopup", UIParent, "BackdropTemplate")
        popup:SetSize(340, 110)
        popup:SetPoint("TOP", 0, -180)
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        if popup.SetBackdrop then
            popup:SetBackdrop(W.BACKDROP)
            popup:SetBackdropColor(0.25, 0.02, 0.02, 0.97)
            popup:SetBackdropBorderColor(1, 0.3, 0.3, 1)
        end
        popup.text = W.FS(popup, "GameFontHighlight", "CENTER")
        popup.text:SetPoint("TOP", 0, -16)
        popup.text:SetWidth(310)
        popup.text:SetWordWrap(true)
        popup.button = W.Button(popup, 160, ns.Tr("Buy it back"), function()
            local i = popup.itemID and BuybackIndex(popup.itemID)
            if i then BuybackItem(i) end
            popup:Hide()
        end)
        popup.button:SetPoint("BOTTOM", -40, 14)
        popup.close = W.Button(popup, 70, ns.Tr("Leave it"), function() popup:Hide() end)
        popup.close:SetPoint("LEFT", popup.button, "RIGHT", 8, 0)
        ns.On("MERCHANT_CLOSED", function() popup:Hide() end)
    end
    popup.itemID = itemID
    popup.text:SetText("|T" .. LOCK_ICON .. ns.Tr(":16|t |cffff5555You sold a locked item:|r ") .. ns.ItemName(itemID) .. (qty > 1 and (" x" .. qty) or "") .. ns.Tr("\nClick to buy it back."))
    popup:Show()
end

local function Warn(text)
    ns.Print("|cffff5555" .. text .. "|r")
    if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.2, 0.2, 1, 5) end
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
end

local blocked = false
ns.On("ADDON_ACTION_BLOCKED", function(addon) if addon == ns.ADDON then blocked = true end end)

-- Called by the vendor ledger when something left your bags at a merchant
function L.OnSold(itemID, qty)
    if not L.IsLocked(itemID) then return false end
    local name = ns.ItemName(itemID)
    if S().autoBuyback and not ns.db.buybackNeedsClick then
        local i = BuybackIndex(itemID)
        if i then
            blocked = false
            pcall(BuybackItem, i)
            C_Timer.After(0.6, function()
                local stillSold = BuybackIndex(itemID) ~= nil
                if blocked or stillSold then
                    if blocked then ns.db.buybackNeedsClick = true end -- don't try on our own again
                    Warn(ns.Tr("You sold a locked item: ") .. name .. ns.Tr(". Click the button to buy it back."))
                    ShowPopup(itemID, qty)
                else
                    Warn(ns.Tr("You sold a locked item: ") .. name .. ns.Tr(". It's been bought back."))
                end
            end)
            return true
        end
    end
    Warn(ns.Tr("You sold a locked item: ") .. name .. ".")
    ShowPopup(itemID, qty)
    return true
end

-- Reminder when you open a merchant
ns.On("MERCHANT_SHOW", function()
    if not S().lockReminder or not ns.db.locks or not next(ns.db.locks) then return end
    local inBags = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) + 1 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and L.IsLocked(info.itemID) then inBags[info.itemID] = (inBags[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    local parts = {}
    for id, n in pairs(inBags) do parts[#parts + 1] = ns.ItemName(id) .. (n > 1 and (" x" .. n) or "") end
    if #parts > 0 then
        table.sort(parts)
        ns.Print("|T" .. LOCK_ICON .. ns.Tr(":14|t Locked in your bags (won't be sold by accident): ") .. table.concat(parts, ", "))
    end
end)

---------------------------------------------------------------------------
-- Lock icons on bag slots (default bags and Bagnon) + Alt-click to lock
---------------------------------------------------------------------------
local seen = setmetatable({}, { __mode = "k" }) -- buttons we've decorated: button -> function() return bag, slot end

local function Decorate(btn, bag, slot)
    if not (btn and bag and slot) then return end
    if not btn.gcfLock then
        btn.gcfLock = btn:CreateTexture(nil, "OVERLAY", nil, 7)
        btn.gcfLock:SetTexture(LOCK_ICON)
        btn.gcfLock:SetSize(14, 14)
        btn.gcfLock:SetPoint("TOPRIGHT", -1, -1)
        btn:HookScript("OnClick", function(self, mouse, down)
            if down then return end -- secure bag slots register both phases; toggle once
            if mouse == "LeftButton" and IsAltKeyDown() and S().altClickLock then
                ns.SafeCall("lock", function()
                    local b, s = self.gcfWhere()
                    local info = b and C_Container.GetContainerItemInfo(b, s)
                    if info and info.itemID then L.Toggle(info.itemID) end
                end)
            end
        end)
    end
    btn.gcfWhere = function() return bag, slot end
    seen[btn] = true
    if BabasGearMarks then ns.SafeCall("gear marks", BabasGearMarks.decorate, btn, bag, slot) end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    btn.gcfLock:SetShown(info and L.IsLocked(info.itemID) or false)
    if ns.BagBadges then ns.SafeCall("badges", ns.BagBadges.Apply, btn, bag, slot) end
end
L.Decorate = Decorate

local function UpdateDefaultBags()
    local frames = {}
    if ContainerFrameCombinedBags then frames[#frames + 1] = ContainerFrameCombinedBags end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local f = _G["ContainerFrame" .. i]
        if f then frames[#frames + 1] = f end
    end
    for _, f in ipairs(frames) do
        if not f.gcfHooked then
            f.gcfHooked = true
            f:HookScript("OnShow", function() C_Timer.After(0, function() ns.SafeCall("lock icons", UpdateDefaultBags) end) end)
        end
        if f:IsShown() and f.EnumerateValidItems then
            pcall(function()
                for _, btn in f:EnumerateValidItems() do
                    if btn.GetBagID then Decorate(btn, btn:GetBagID(), btn:GetID()) end
                end
            end)
        end
    end
end

local function RefreshAll()
    for btn in pairs(seen) do
        if btn.gcfWhere then
            local bag, slot = btn.gcfWhere()
            local info = bag and C_Container.GetContainerItemInfo(bag, slot)
            if btn.gcfLock then btn.gcfLock:SetShown(info and L.IsLocked(info.itemID) or false) end
        end
    end
    UpdateDefaultBags()
end

local function HookBagnon()
    if not Bagnon or L.bagnonHooked then return end
    for _, cls in ipairs({ Bagnon.Item, Bagnon.ItemSlot }) do
        if type(cls) == "table" and type(cls.Update) == "function" then
            hooksecurefunc(cls, "Update", function(btn)
                local ok, bag = pcall(function() return (btn.GetBag and btn:GetBag()) or btn.bag end)
                if ok and type(bag) == "number" then ns.SafeCall("lock icons", Decorate, btn, bag, btn:GetID()) end
            end)
            L.bagnonHooked = true
        end
    end
end

ns.On("BAG_UPDATE_DELAYED", function() C_Timer.After(0, function() ns.SafeCall("lock icons", RefreshAll) end) end)
ns.Listen("LOCKS_UPDATED", RefreshAll)
ns.On("ADDON_LOADED", function(name) if name == "Bagnon" then HookBagnon() end end)
table.insert(ns.onLoad, function(db)
    db.locks = db.locks or {}
    HookBagnon()
end)
