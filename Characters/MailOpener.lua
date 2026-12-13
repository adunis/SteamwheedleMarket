-- GoldCraftForever: open all auction house mail in one click (Postal isn't on Forever).
-- Takes the money and items from auction mail only (sold, won, expired, cancelled, outbid),
-- one action at a time (the game needs a moment between takes), from the top of the inbox.
-- Player mail and anything cash-on-delivery are never touched. Stops when your bags are full
-- (money still comes out). The ledger has already read the letters when the mailbox opened.
local _, ns = ...
local W = ns.Widgets

local MO = { running = false }
ns.MailOpener = MO

local STEP = 0.35

local function Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    return "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end
local PATTERNS
local function Patterns()
    if PATTERNS then return PATTERNS end
    PATTERNS = {}
    for _, g in ipairs({ "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT",
                         "AUCTION_REMOVED_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT" }) do
        local p = Pattern(_G[g])
        if p then PATTERNS[#PATTERNS + 1] = p end
    end
    return PATTERNS
end

-- is letter i from the auction house?
function MO.IsAuctionMail(i)
    local _, _, sender, subject, money, cod = GetInboxHeaderInfo(i)
    if (cod or 0) > 0 then return false end
    if type(GetInboxInvoiceInfo) == "function" then
        local invoiceType = GetInboxInvoiceInfo(i)
        if invoiceType == "seller" or invoiceType == "buyer" or invoiceType == "seller_temp_invoice" then return true end
    end
    if subject then
        for _, p in ipairs(Patterns()) do if subject:match(p) then return true end end
    end
    return false
end

local function FreeSlots()
    local free = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n = C_Container.GetContainerNumFreeSlots and C_Container.GetContainerNumFreeSlots(bag)
        free = free + (n or 0)
    end
    return free
end

-- what's left: auction letters, money, items
function MO.Count()
    local letters, money, items = 0, 0, 0
    for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do
        if MO.IsAuctionMail(i) then
            local _, _, _, _, m, _, _, hasItem = GetInboxHeaderInfo(i)
            letters, money = letters + 1, money + (m or 0)
            if hasItem then
                for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                    if GetInboxItem(i, j) then items = items + 1 end
                end
            end
        end
    end
    return letters, money, items
end

-- one action: the first auction letter's money, else its first item
local function NextAction()
    local bagsFull = FreeSlots() == 0
    for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do
        if MO.IsAuctionMail(i) then
            local _, _, _, _, m, _, _, hasItem = GetInboxHeaderInfo(i)
            if (m or 0) > 0 then return function() TakeInboxMoney(i) end, m end
            if hasItem and not bagsFull then
                for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
                    if GetInboxItem(i, j) then return function() TakeInboxItem(i, j) end end
                end
            end
        end
    end
    return nil, nil, bagsFull
end

local taken
local function Step()
    if not MO.running then return end
    if not (MailFrame and MailFrame:IsShown()) then MO.Stop(); return end
    local act, m, bagsFull = NextAction()
    if not act then
        MO.Stop(bagsFull)
        return
    end
    if m then taken = taken + m end
    local ok, err = pcall(act)
    if not ok then ns.Debug("mail opener: " .. tostring(err)) end
    MO.Draw()
    C_Timer.After(STEP, Step)
end

function MO.Start()
    if MO.running then return end
    MO.running, taken = true, 0
    MO.Draw()
    Step()
end

function MO.Stop(bagsFull)
    if not MO.running then return end
    MO.running = false
    if taken and taken > 0 then
        ns.Print(string.format(ns.Tr("Auction mail opened: %s taken."), ns.MoneyShort(taken, true))
            .. (bagsFull and ns.Tr(" Your bags are full, so some items are still in the mail.") or ""))
    elseif bagsFull then
        ns.Print(ns.Tr("Your bags are full, so some items are still in the mail."))
    end
    MO.Draw()
end

---------------------------------------------------------------------------
-- The button beside the mailbox
---------------------------------------------------------------------------
local btn
function MO.Draw()
    if not btn then return end
    if MO.running then
        btn:SetText(ns.Tr("Stop"))
        return
    end
    local letters, money = MO.Count()
    btn:SetText(letters > 0 and string.format(ns.Tr("Open auction mail (%d)"), letters) or ns.Tr("No auction mail"))
    btn:SetEnabled(letters > 0)
    btn.money = money
end

local function Build()
    btn = W.Button(MailFrame, 200, ns.Tr("Open auction mail"), function()
        if MO.running then MO.Stop() else MO.Start() end
    end, ns.Tr("Open auction mail"), function()
        return ns.Tr("Takes the money and items from auction house mail (sold, won, expired, cancelled, outbid), one at a time. Mail from players and cash-on-delivery mail are left alone.")
            .. (btn and btn.money and btn.money > 0 and ("\n\n" .. ns.Tr("Gold waiting: ") .. ns.MoneyShort(btn.money, true)) or "")
    end)
    ns.Gamepad.mailButton = btn
    btn:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, -2)
end

ns.On("MAIL_SHOW", function()
    if ns.db.settings.mailOpener == false then return end
    if not btn then Build() end
    btn:Show()
    C_Timer.After(0.3, function() ns.SafeCall("mail opener", MO.Draw) end)
end)
ns.On("MAIL_INBOX_UPDATE", function() if btn and not MO.running then ns.SafeCall("mail opener", MO.Draw) end end)
ns.On("MAIL_CLOSED", function() MO.Stop(); if btn then btn:Hide() end end)
