-- GoldCraftForever: how many of each item your characters have (bags, bank, warband bank).
-- Bags are read on login and whenever they change. The bank can only be read while it's open,
-- so each character's bank count is from their last bank visit. Saved account-wide.
local _, ns = ...

local function Collect(match)
    local set = {}
    local B = Enum and Enum.BagIndex
    if B then
        local keyring = B.Keyring
        for name, id in pairs(B) do
            if type(name) == "string" and type(id) == "number" and id ~= keyring and match(name) then set[id] = true end
        end
    end
    return set
end

-- Bag containers: backpack, equipped bags, reagent bag
local function BagContainers()
    local set = Collect(function(n) return n == "Backpack" or n:match("^Bag_%d+$") or n == "ReagentBag" end)
    if not next(set) then
        local ic = Constants and Constants.InventoryConstants
        local last = (NUM_BAG_SLOTS or 4) + ((ic and ic.NumReagentBagSlots) or 0)
        for b = 0, last do set[b] = true end
    end
    return set
end

-- Personal bank: classic bank + bank bags, or the newer character bank tabs
local function BankContainers()
    local set = Collect(function(n) return n == "Bank" or n:match("^BankBag_%d+$") or n:match("^CharacterBankTab_%d+$") end)
    if not next(set) then
        local ic = Constants and Constants.InventoryConstants
        if ic and ic.NumCharacterBankSlots then
            local first = (NUM_BAG_SLOTS or 4) + (ic.NumReagentBagSlots or 0) + 1
            for b = first, first + ic.NumCharacterBankSlots - 1 do set[b] = true end
        else
            set[-1] = true
            for b = 5, 11 do set[b] = true end
        end
    end
    return set
end

-- sorted lists, for the bag and bank windows
local function Sorted(set) local l = {}; for b in pairs(set) do l[#l + 1] = b end; table.sort(l); return l end
function ns.BagContainerList() return Sorted(BagContainers()) end
function ns.BankContainerList() return Sorted(BankContainers()) end

-- Warband (account) bank tabs, if this client has them
local function WarbandContainers()
    return Collect(function(n) return n:match("^AccountBankTab_%d+$") end)
end

-- Count everything in a set of containers. Returns counts and how many slots were readable.
local function Count(containers)
    local counts, slots = {}, 0
    for bag in pairs(containers) do
        local okN, n = pcall(C_Container.GetContainerNumSlots, bag)
        n = okN and n or 0
        slots = slots + n
        for slot = 1, n do
            local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
            if ok and type(info) == "table" and info.itemID and info.stackCount then
                counts[info.itemID] = (counts[info.itemID] or 0) + info.stackCount
            end
        end
    end
    return counts, slots
end

local function CharDB()
    local key = ns.CharKey()
    local c = ns.db.inventory[key]
    if not c then
        c = {}
        ns.db.inventory[key] = c
    end
    c.name = UnitName("player")
    c.faction = ns.MyFaction()
    c.class = select(2, UnitClass("player"))
    return c
end

function ns.ScanBags()
    local counts = Count(BagContainers())
    local c = CharDB()
    c.bags, c.bagsT = counts, time()
    ns.Fire("INVENTORY_UPDATED")
end

local bankOpen = false

function ns.ScanBank()
    if not bankOpen then return end
    local counts, slots = Count(BankContainers())
    if slots > 0 then -- 0 readable slots means the bank isn't really open; keep the last count
        local c = CharDB()
        c.bank, c.bankT = counts, time()
    end
    local wb = WarbandContainers()
    if next(wb) then
        local wcounts, wslots = Count(wb)
        if wslots > 0 then ns.db.warband = { counts = wcounts, t = time() } end
    end
    ns.Fire("INVENTORY_UPDATED")
end

local function Debounce(fn, delay)
    local pending = false
    return function()
        if pending then return end
        pending = true
        C_Timer.After(delay, function()
            pending = false
            fn()
        end)
    end
end

local scanBagsSoon = Debounce(ns.ScanBags, 0.5)
local scanBankSoon = Debounce(ns.ScanBank, 0.3)

ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, ns.ScanBags) end)
ns.On("BAG_UPDATE_DELAYED", function()
    scanBagsSoon()
    if bankOpen then scanBankSoon() end
end)
ns.On("PLAYERBANKSLOTS_CHANGED", scanBankSoon)

local function OpenBank()
    if bankOpen then return end
    bankOpen = true
    C_Timer.After(0.2, ns.ScanBank)
end
local function CloseBank()
    if bankOpen then ns.ScanBank() end
    bankOpen = false
end

-- The bank opens through the classic bank event and/or the newer interaction manager
local bankerTypes = {}
local PIT = Enum and Enum.PlayerInteractionType
for _, name in ipairs({ "Banker", "CharacterBanker", "AccountBanker" }) do
    if PIT and PIT[name] then bankerTypes[PIT[name]] = true end
end
ns.On("BANKFRAME_OPENED", OpenBank)
ns.On("BANKFRAME_CLOSED", CloseBank)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if bankerTypes[kind] then OpenBank() end end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if bankerTypes[kind] then CloseBank() end end)

-- What's waiting in this character's mailbox (attachments), read whenever the mailbox changes
local function ReadMailbox()
    if type(GetInboxNumItems) ~= "function" or type(GetInboxItem) ~= "function" then return end
    local c = ns.db.inventory[ns.CharKey()]
    if not c then return end
    local counts = {}
    for i = 1, GetInboxNumItems() or 0 do
        for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
            local _, id, _, count = GetInboxItem(i, j)
            if id and (count or 0) > 0 then counts[id] = (counts[id] or 0) + count end
        end
    end
    c.mail, c.mailT = counts, time()
    ns.Fire("INVENTORY_UPDATED")
end
local mailPending
ns.On("MAIL_INBOX_UPDATE", function()
    if mailPending then return end
    mailPending = true
    C_Timer.After(0.5, function() mailPending = nil; ns.SafeCall("mailbox", ReadMailbox) end)
end)

-- Totals for one item across this region's characters.
-- Returns total, rows = { {name, bags, bank, bankKnown}, ... } (only characters that have some), warband count
function ns.ItemCounts(itemID)
    local total, rows = 0, {}
    local suffix = "-" .. ns.Region()
    for key, c in pairs(ns.db.inventory) do
        if key:sub(-#suffix) == suffix then
            local bags = c.bags and c.bags[itemID] or 0
            local bank = c.bank and c.bank[itemID] or 0
            local mail = c.mail and c.mail[itemID] or 0
            if bags + bank + mail > 0 then
                -- mail counts in with the bank (it's yours, one trip away); rows say how much is mail
                rows[#rows + 1] = { name = c.name or key, bags = bags, bank = bank + mail, mail = mail, faction = c.faction, class = c.class }
                total = total + bags + bank + mail
            end
        end
    end
    table.sort(rows, function(a, b) return (a.bags + a.bank) > (b.bags + b.bank) end)
    local warband = ns.db.warband and ns.db.warband.counts and ns.db.warband.counts[itemID] or 0
    return total + warband, rows, warband
end

-- For /swm bags: which containers are read on this client
function ns.InventoryReport()
    local function Describe(set)
        local parts = {}
        for bag in pairs(set) do
            local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
            parts[#parts + 1] = bag .. "(" .. ((ok and n) or "?") .. ")"
        end
        table.sort(parts)
        return #parts > 0 and table.concat(parts, " ") or "none"
    end
    ns.Print("Containers read (id(slots)) — bank slots only show while the bank is open:")
    print("  Bags: " .. Describe(BagContainers()))
    print("  Bank: " .. Describe(BankContainers()) .. (bankOpen and "  [bank open]" or "  [bank closed]"))
    print("  Warband: " .. Describe(WarbandContainers()))
    for key, c in pairs(ns.db.inventory) do
        local nb, nk = 0, 0
        for _ in pairs(c.bags or {}) do nb = nb + 1 end
        for _ in pairs(c.bank or {}) do nk = nk + 1 end
        print(string.format("  %s: %d kinds in bags (%s), %d in bank (%s)", key, nb, ns.Age(c.bagsT), nk, c.bankT and ns.Age(c.bankT) or "bank never opened"))
    end
end
