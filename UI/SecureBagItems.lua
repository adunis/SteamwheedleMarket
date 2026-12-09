-- Only our own bag slots use this. Never replace a Blizzard/addon-owned OnClick.
local _, ns = ...
local B = {}
ns.SecureBagItems = B
B.Template = "ContainerFrameItemButtonTemplate,SecureActionButtonTemplate"

local function ContextOpen()
    -- Preserve the game's auction, vendor/refund, bank, mail and trade routing.
    for _, name in ipairs({"MerchantFrame", "AuctionHouseFrame", "AuctionFrame",
        "BankFrame", "GuildBankFrame", "MailFrame", "TradeFrame", "ItemUpgradeFrame",
        "ObliterumForgeFrame", "ChallengesKeystoneFrame", "AzeriteRespecFrame", "RuneforgeFrame"}) do
        local frame = _G[name]
        if frame and frame:IsShown() then return true end
    end
    return false
end

local function OrdinaryClick(self, mouse)
    if ContainerFrameItemButtonMixin and ContainerFrameItemButtonMixin.OnClick then
        ContainerFrameItemButtonMixin.OnClick(self, mouse)
    elseif IsModifiedClick and IsModifiedClick() and ContainerFrameItemButton_OnModifiedClick then
        ContainerFrameItemButton_OnModifiedClick(self, mouse)
    elseif ContainerFrameItemButton_OnClick then
        ContainerFrameItemButton_OnClick(self, mouse)
    end
end

function B.Configure(button, bag, slot)
    if InCombatLockdown() then return false end
    -- SecureActionButtonTemplate owns OnClick. Do not call UseContainerItem from Lua.
    button:SetAttribute("type2", "item")
    button:SetAttribute("item2", tostring(bag) .. " " .. tostring(slot))
    button:SetAttribute("bag", bag)
    button:SetAttribute("slot", slot)
    -- Modified right-click is inspection/linking, not consuming an item.
    for _, modifier in ipairs({"alt-","ctrl-","shift-","alt-ctrl-","alt-shift-","ctrl-shift-","alt-ctrl-shift-"}) do
        button:SetAttribute(modifier .. "type2", "")
    end
    -- Register both phases so either ActionButtonUseKeyDown preference works.
    -- The secure template chooses the action phase; ordinary UI work runs on release.
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:HookScript("PreClick", function(self, mouse)
        if InCombatLockdown() then return end
        self.gcfContextClick = mouse == "RightButton" and ContextOpen()
        self:SetAttribute("type2", self.gcfContextClick and "" or "item")
    end)
    button:HookScript("PostClick", function(self, mouse, down)
        if down then return end
        if mouse == "LeftButton" then
            OrdinaryClick(self, mouse)
        elseif mouse == "RightButton" and self.gcfContextClick and not InCombatLockdown() then
            OrdinaryClick(self, mouse)
        elseif mouse == "RightButton" and IsModifiedClick and IsModifiedClick() then
            if ContainerFrameItemButtonMixin and ContainerFrameItemButtonMixin.OnModifiedClick then
                ContainerFrameItemButtonMixin.OnModifiedClick(self, mouse)
            elseif ContainerFrameItemButton_OnModifiedClick then
                ContainerFrameItemButton_OnModifiedClick(self, mouse)
            end
        end
        if not InCombatLockdown() then
            self.gcfContextClick = nil
            self:SetAttribute("type2", "item")
        end
    end)
    return true
end
