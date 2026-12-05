-- GoldCraftForever: full auction house scan via C_AuctionHouse.ReplicateItems
--
-- Auto-scan (Settings, on by default): opening an auction house starts a scan by itself when
-- that house hasn't been scanned for 15 minutes or not yet today (server day). The game only
-- allows a full scan about every 15 minutes anyway. It waits 2 seconds and shows a small bar
-- by the auction house window: click it to cancel. If the game won't let an addon start a scan
-- without a click, the bar turns into a "Click to scan" button instead (and stays that way).
local _, ns = ...

local ROWS_PER_TICK = 1000
local WAIT_TIMEOUT = 60

local state = "idle"      -- idle | waiting | processing
local AUTO_GAP = 15 * 60
local AUTO_DELAY = 2
local autoToken = 0
local SetAutoBar, AutoReason
local scanToken = 0
local scanHouse, scanStarted

-- One listing. Forever returns the classic multi-value list (confirmed with /swm row):
-- [3] count, [10] buyoutPrice (for the whole listing — divide by count), [17] itemID, [18] hasAllInfo.
-- A table return is still handled in case a patch switches to the ReplicateItemInfo structure.
-- Also returns [14] owner and the time-left band, used to estimate sales (Market/SalesRate.lua).
local function ReadRow(i)
    local v = { C_AuctionHouse.GetReplicateItemInfo(i) }
    local band
    if C_AuctionHouse.GetReplicateItemTimeLeft then
        local ok, b = pcall(C_AuctionHouse.GetReplicateItemTimeLeft, i)
        if ok and type(b) == "number" then band = b end
    end
    if type(v[1]) == "table" then
        local t = v[1]
        return t.itemID, t.count or t.quantity, t.buyoutPrice or t.buyout, t.owner, band, t.itemName or t.name
    end
    return v[17], v[3], v[10], v[14], band, v[1]
end

-- The game allows one full scan about every 15 minutes for the whole account, whichever of
-- the three houses it's at (scanning Alliance and then Neutral 5 minutes later gets no data).
-- So everything counts from your last full scan anywhere.
ns.SCAN_GAP = AUTO_GAP
function ns.NextScanIn()
    local last = ns.db and ns.db.lastReplicate
    if not last then return 0 end
    return math.max(0, last + AUTO_GAP - time())
end
-- "11 min" / "40s"
function ns.NextScanText()
    local left = ns.NextScanIn()
    if left <= 0 then return nil end
    return left >= 60 and (math.ceil(left / 60) .. ns.Tr(" min")) or (left .. ns.Tr("s"))
end

local function SetButtonText()
    local b = ns.ahButton
    if not b then return end
    if state == "waiting" then b:SetText(ns.Tr("Waiting..."))
    elseif state == "processing" then b:SetText(ns.Tr("Processing..."))
    elseif ns.NextScanText() then b:SetText(ns.Tr("Scan in ") .. ns.NextScanText())
    else b:SetText(ns.Tr("Full Scan")) end -- LOCAL MODIFICATION: was "GCF Scan"
end
ns.SetScanButtonText = SetButtonText

local function Finish(itemsByID, rows, skipped, variants)
    local stats = {}
    for itemID, entries in pairs(itemsByID) do
        local price, depth, qty, cheapest, skipped, near = ns.ComputeStats(entries)
        -- { price now, depth, listed, cheapest, units stepped over, listed near the price }
        stats[itemID] = { price, depth, qty, cheapest, skipped, near }
        -- crafting items also keep their cheapest listings, so buying many is priced right
        if ns.RelevantItems()[itemID] then stats[itemID][7] = ns.BuildLadder(entries) end
    end
    -- an incomplete scan (far fewer listings than last time) would show wrong prices: keep the old ones
    local market = ns.MarketKey(scanHouse)
    local okI, incomplete = pcall(ns.SalesRate.LooksIncomplete, market)
    if okI and incomplete then
        ns.SalesRate.Begin() -- drop what was collected
        local prev = ns.db.listings[market]
        if prev then prev.rejected = (prev.rejected or 0) + 1 end
        state = "idle"
        SetButtonText()
        if SetAutoBar then SetAutoBar(nil) end
        ns.Print("|cffff9933This scan looks incomplete|r (far fewer listings than the last one), so it wasn't saved. Your last scan's prices stay. Try again in 15 minutes.")
        return
    end
    local count = ns.SaveSnapshot(market, stats, rows)
    -- gear variants, kept small: "price:listed"
    local vs = {}
    for key, entries in pairs(variants or {}) do
        local price, _, qty = ns.ComputeStats(entries)
        if price then vs[key] = string.format("%d:%d", math.floor(price + 0.5), qty or 0) end
    end
    ns.db.variants[market] = vs
    local ok, compared = pcall(ns.SalesRate.Finish, market)
    if not ok then ns.Debug("sales rate: " .. tostring(compared)) end
    state = "idle"
    SetButtonText()
    if SetAutoBar then SetAutoBar(nil) end
    ns.Print(string.format(ns.Tr("Scan done: %s — %d listings, %d items in %.1fs%s."),
        scanHouse, rows, count, GetTime() - scanStarted,
        skipped > 0 and (", " .. skipped .. ns.Tr(" rows skipped")) or ""))
    -- LOCAL MODIFICATION (2026-12-05): no coin clink unless it's switched on in Settings > Selling
    if ns.db.settings.scanSound == true then
        pcall(PlaySound, (SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 120)
    end
    -- scans others shared come in now, with yours, so everything is worked out once
    if ns.Friends and ns.Friends.AfterOwnScan then ns.SafeCall("import shared scans", ns.Friends.AfterOwnScan, market) end
    ns.Fire("PRICES_UPDATED")
end

local function Process(token)
    ns.SalesRate.Begin()
    local total = C_AuctionHouse.GetNumReplicateItems() or 0
    ns.Print(string.format(ns.Tr("Received %d listings, processing..."), total))
    local itemsByID, skipped, retry = {}, 0, {}
    local variants = {} -- ["itemID:suffix"] = { { unit, count }, ... } for weapons and armor
    local isGear = {}
    local i = 0

    local function Add(index)
        local itemID, count, buyout, owner, band, name = ReadRow(index)
        if not itemID then return false end
        -- remember names of crafting items, so reports and lists show them before the game loads them
        if type(name) == "string" and name ~= "" and ns.db.names[itemID] ~= name and ns.RelevantItems()[itemID] then
            ns.db.names[itemID] = name
        end
        -- LOCAL MODIFICATION: Waylaid Crates and Craftsman's Writs, for their auction house tabs (Market/Favor.lua)
        if ns.Favor and type(name) == "string" then ns.Favor.NoteName(itemID, name) end
        if buyout and buyout > 0 and count and count > 0 then
            ns.SalesRate.Collect(itemID, count, buyout, owner, band)
            local list = itemsByID[itemID]
            if not list then list = {}; itemsByID[itemID] = list end
            -- buyoutPrice is the price of the WHOLE listing (all `count` items), so divide.
            -- (v0.2-0.4 skipped this and showed stack totals as unit prices.)
            list[#list + 1] = { buyout / count, count }
            -- weapons and armor: also by variant ("of the Eagle"), which the item ID doesn't tell apart
            local gear = isGear[itemID]
            if gear == nil then
                local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
                gear = classID == 2 or classID == 4
                isGear[itemID] = gear
            end
            if gear and C_AuctionHouse.GetReplicateItemLink then
                local ok, link = pcall(C_AuctionHouse.GetReplicateItemLink, index)
                local key = ok and ns.VariantKey(link)
                if key then
                    local vl = variants[key]
                    if not vl then vl = {}; variants[key] = vl end
                    vl[#vl + 1] = { buyout / count, count }
                end
            end
        end
        return true
    end

    local function Step()
        if token ~= scanToken or state ~= "processing" then return end
        local stop = math.min(i + ROWS_PER_TICK, total)
        while i < stop do
            if not Add(i) then retry[#retry + 1] = i end
            i = i + 1
        end
        if i < total then
            C_Timer.After(0, Step)
        elseif #retry > 0 then
            C_Timer.After(2, function()
                if token ~= scanToken or state ~= "processing" then return end
                for _, idx in ipairs(retry) do
                    if not Add(idx) then skipped = skipped + 1 end
                end
                Finish(itemsByID, total, skipped, variants)
            end)
        else
            Finish(itemsByID, total, skipped, variants)
        end
    end
    Step()
end

function ns.StartScan(auto, force)
    if not ns.currentHouse then
        ns.Print(ns.Tr("Open an auction house first."))
        return
    end
    if state ~= "idle" then
        ns.Print(ns.Tr("A scan is already running."))
        return
    end
    -- too soon after the last full scan (at any house): say when instead of waiting 60s for nothing
    if not auto and not force and ns.NextScanText() then
        ns.Print(string.format(ns.Tr("The game allows one full scan every 15 minutes, for all three auction houses together. Next scan in %s. (Shift-click to try anyway.)"), ns.NextScanText()))
        return
    end
    scanToken = scanToken + 1
    local token = scanToken
    state, scanHouse, scanStarted = "waiting", ns.currentHouse, GetTime()
    SetButtonText()
    ns.Print(ns.Tr("Requesting the full ") .. scanHouse .. ns.Tr(" auction house") .. (auto and ns.Tr(" (auto-scan)") or "") .. ns.Tr(". This can take a little while..."))
    ns.db.lastReplicate = time()
    local ok, err = pcall(C_AuctionHouse.ReplicateItems)
    if not ok then
        state = "idle"
        SetButtonText()
        if auto then
            ns.db.settings.autoScanClick = true
            if SetAutoBar then SetAutoBar("click") end
        else
            ns.Print("|cffff5555Couldn't start the scan:|r " .. tostring(err))
        end
        return
    end
    if auto and SetAutoBar then SetAutoBar("scanning") end

    C_Timer.After(WAIT_TIMEOUT, function()
        if token == scanToken and state == "waiting" then
            state = "idle"
            SetButtonText()
            if SetAutoBar then SetAutoBar(nil) end
            ns.Print("|cffff5555No data after " .. WAIT_TIMEOUT .. ns.Tr("s.|r Full scans are limited to one every ~15 minutes for all three auction houses together. Try again later."))
        end
    end)
end

function ns.ScanState() return state end

ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
    if state ~= "waiting" then return end
    state = "processing"
    SetButtonText()
    Process(scanToken)
end)

-- cancel a scan in progress (the auto-scan bar)
function ns.CancelScan()
    if state == "idle" then return end
    state = "idle"
    scanToken = scanToken + 1
    SetButtonText()
    ns.Print(ns.Tr("Scan cancelled."))
end

ns.On("AUCTION_HOUSE_CLOSED", function()
    autoToken = autoToken + 1
    if SetAutoBar then SetAutoBar(nil) end
    if state ~= "idle" then
        state = "idle"
        scanToken = scanToken + 1
        ns.Print("|cffff5555Auction house closed — scan cancelled.|r Stay at the auctioneer until it finishes.")
    end
end)

---------------------------------------------------------------------------
-- Buttons on the auction house window, outside its edges so they never cover Blizzard's or
-- another addon's controls (see ns.LayoutAHButtons)
---------------------------------------------------------------------------
local function CreateAHButtons()
    if ns.ahButton or not AuctionHouseFrame or ns.db.settings.ahButtons == false then return end -- LOCAL MODIFICATION: Settings > Parts
    local scan = CreateFrame("Button", "GoldCraftForeverAHScan", AuctionHouseFrame, "UIPanelButtonTemplate")
    scan:SetSize(110, 24)
    scan:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, -30)
    scan:SetScript("OnClick", function() ns.StartScan(false, IsShiftKeyDown and IsShiftKeyDown()) end)
    scan:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ns.Tr("GoldCraftForever scan"))
        local house = ns.currentHouse
        local scanInfo = house and ns.db.scans[ns.MarketKey(house)]
        GameTooltip:AddLine((house or "?") .. ns.Tr(" auction house"), 1, 1, 1)
        GameTooltip:AddLine(ns.Tr("Last scan: ") .. (scanInfo and ns.Age(scanInfo.t) or ns.Tr("never")), 1, 1, 1)
        if ns.NextScanText() then GameTooltip:AddLine(string.format(ns.Tr("Next scan in %s (Shift-click to try anyway)."), ns.NextScanText()), 1, 0.6, 0.2) end
        GameTooltip:AddLine(ns.Tr("Full scans are limited to one every ~15 minutes, for all three auction houses together."), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    scan:SetScript("OnLeave", GameTooltip_Hide)
    ns.ahButton = scan

    local open = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
    open:SetSize(110, 24)
    open:SetPoint("TOPLEFT", scan, "BOTTOMLEFT", 0, -4)
    open:SetText(ns.BRAND or ns.Tr("GCF Window")) -- LOCAL MODIFICATION: was "GCF Window"
    open:SetScript("OnClick", function() if ns.UI then ns.UI:Toggle() end end)
    ns.ahOpenButton = open

    -- your auctions (undercut check) and the shopping run
    local mine = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
    mine:SetSize(110, 24)
    mine:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -4)
    mine:SetText(ns.Tr("My auctions"))
    mine:SetScript("OnClick", function() if ns.AuctionsWindow then ns.AuctionsWindow.Toggle() end end)
    local run = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
    run:SetSize(110, 24)
    run:SetPoint("TOPLEFT", mine, "BOTTOMLEFT", 0, -4)
    run:SetText(ns.Tr("Shopping run"))
    run:SetScript("OnClick", function() if ns.ShoppingRun then ns.ShoppingRun.Toggle() end end)
    local sell = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
    sell:SetSize(110, 24)
    sell:SetPoint("TOPLEFT", run, "BOTTOMLEFT", 0, -4)
    sell:SetText(ns.Tr("Sell panel"))
    sell:SetScript("OnClick", function() if ns.SellPanel then ns.SellPanel.Toggle() end end)
    open = sell
    ns.ahButtons = { scan, ns.ahOpenButton, mine, run, sell }   -- in order: placed by ns.LayoutAHButtons

    -- auto-scan bar: "Scanning in 2s... click to cancel" / "Click to scan"
    local bar = CreateFrame("Button", nil, AuctionHouseFrame, "BackdropTemplate")
    bar:SetSize(110, 38)
    bar:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -6)
    if bar.SetBackdrop then
        bar:SetBackdrop(ns.Widgets.BACKDROP)
        bar:SetBackdropColor(0.25, 0.2, 0.05, 0.9)
        bar:SetBackdropBorderColor(0.9, 0.75, 0.2, 1)
    end
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("TOPLEFT", 4, -4)
    bar.text:SetPoint("BOTTOMRIGHT", -4, 4)
    bar:SetScript("OnClick", function(self)
        if self.mode == "click" then
            SetAutoBar(nil)
            ns.StartScan()
        elseif self.mode == "pending" then
            autoToken = autoToken + 1
            SetAutoBar(nil)
            ns.Print(ns.Tr("Auto-scan skipped. Click GCF Scan when you want one."))
        elseif self.mode == "scanning" then
            ns.CancelScan()
            SetAutoBar(nil)
        elseif self.mode == "wait" then
            autoToken = autoToken + 1
            SetAutoBar(nil)
        end
    end)
    bar:Hide()
    ns.ahAutoBar = bar
    ns.LayoutAHButtons()
    SetButtonText()
end

-- Where our buttons go: a column outside the auction house's right edge, or a row under it
-- beside the tabs. "auto" uses the row when another addon docks a panel at the right edge
-- (AuctionMaster does), so our buttons never cover it. Settings > Selling > Auction house buttons.
function ns.AHButtonsBelow()
    local mode = ns.db.settings.ahButtons or "auto"
    if mode == "below" then return true end
    if mode == "right" then return false end
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return loaded and loaded("AuctionMaster") and true or false
end

function ns.LayoutAHButtons()
    local list, bar = ns.ahButtons, ns.ahAutoBar
    if not (list and AuctionHouseFrame) then return end
    local below = ns.AHButtonsBelow()
    for i, b in ipairs(list) do
        b:ClearAllPoints()
        if below then
            b:SetSize(88, 22)
            if b.SetNormalFontObject then b:SetNormalFontObject("GameFontNormalSmall"); b:SetHighlightFontObject("GameFontHighlightSmall") end
            if i == #list then b:SetPoint("TOPRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, -2)
            else b:SetPoint("RIGHT", list[i + 1], "LEFT", -3, 0) end
        else
            b:SetSize(110, 24)
            if b.SetNormalFontObject then b:SetNormalFontObject("GameFontNormal"); b:SetHighlightFontObject("GameFontHighlight") end
            if i == 1 then b:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 4, -30)
            else b:SetPoint("TOPLEFT", list[i - 1], "BOTTOMLEFT", 0, -4) end
        end
    end
    if bar then
        bar:ClearAllPoints()
        if below then bar:SetSize(130, 38); bar:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -28, 30)   -- inside the corner, only while it shows
        else bar:SetSize(110, 38); bar:SetPoint("TOPLEFT", list[#list], "BOTTOMLEFT", 0, -6) end
    end
end

-- mode: nil (hide), "pending", "scanning", "click"
SetAutoBar = function(mode)
    local bar = ns.ahAutoBar
    if not bar then return end
    bar.mode = mode
    if not mode then bar:Hide(); return end
    local house = ns.currentHouse or "?"
    if mode == "pending" then bar.text:SetText(ns.Tr("Auto-scan ") .. house .. ns.Tr(" in ") .. AUTO_DELAY .. ns.Tr("s\n|cff808080click to skip|r"))
    elseif mode == "scanning" then bar.text:SetText(ns.Tr("Scanning ") .. house .. ns.Tr("...\n|cff808080click to cancel|r"))
    elseif mode == "wait" then bar.text:SetText(ns.Tr("Next scan in ") .. (ns.NextScanText() or ns.Tr("a moment")) .. "\n|cff808080" .. ns.Tr("scans by itself then") .. "|r")
    else bar.text:SetText("|cffffd100Click to scan|r\n" .. house .. " (" .. (AutoReason(house) or ns.Tr("ready")) .. ")") end
    bar:Show()
end

-- why this house needs a scan, or nil
AutoReason = function(house)
    local sc = ns.db.scans[ns.MarketKey(house)]
    if not sc then return ns.Tr("never scanned") end
    if ns.Day(sc.t) ~= ns.Day() then return ns.Tr("first today") end
    if time() - sc.t >= AUTO_GAP then return ns.Tr("15+ min old") end
    return nil
end

local function AutoScan()
    local s = ns.db.settings
    if not s.autoScan or state ~= "idle" then return end
    local house = ns.currentHouse
    if not house then return end
    local reason = AutoReason(house)
    if not reason then return end
    -- the game allows one full scan about every 15 minutes, account-wide: show when it can
    if ns.NextScanIn() > 0 then
        if ns.ahAutoBar and ns.ahAutoBar.mode ~= nil and ns.ahAutoBar.mode ~= "wait" then return end
        SetAutoBar("wait")
        return
    end
    if s.autoScanClick then SetAutoBar("click"); return end
    autoToken = autoToken + 1
    local token = autoToken
    SetAutoBar("pending")
    C_Timer.After(AUTO_DELAY, function()
        if token ~= autoToken or not ns.currentHouse or state ~= "idle" then return end
        ns.StartScan(true)
    end)
end

ns.On("ADDON_ACTION_BLOCKED", function(addon)
    if addon == ns.ADDON and state == "waiting" then
        state = "idle"
        scanToken = scanToken + 1
        SetButtonText()
        ns.db.settings.autoScanClick = true
        SetAutoBar("click")
    end
end)

ns.On("AUCTION_HOUSE_SHOW", CreateAHButtons)
ns.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0.3, AutoScan) end)

-- Keep scanning while the auction house stays open: every 15 minutes (the game's limit) another
-- scan starts by itself, with the same skip bar. Handy while you craft or post at the auction house.
local rescanTicker
ns.On("AUCTION_HOUSE_SHOW", function()
    if rescanTicker then rescanTicker:Cancel() end
    rescanTicker = C_Timer.NewTicker(10, function()
        SetButtonText()
        if ns.db.settings.autoRescan ~= false then ns.SafeCall("auto-scan", AutoScan)
        elseif ns.ahAutoBar and ns.ahAutoBar.mode == "wait" then SetAutoBar(nil) end
    end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    if rescanTicker then rescanTicker:Cancel(); rescanTicker = nil end
end)
ns.On("ADDON_LOADED", function(name)
    if name == "Blizzard_AuctionHouseUI" then CreateAHButtons() end
end)
