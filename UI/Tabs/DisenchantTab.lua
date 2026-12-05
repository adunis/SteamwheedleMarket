-- GoldCraftForever: Disenchant tab — every disenchantable item in your bags, sell or disenchant
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local D = ns.Disenchant

local T = { key = "disenchant", title = ns.Tr("Disenchant"), order = 5,
            tip = ns.Tr("Every green, blue and purple item in your bags: what it sells for, what disenchanting it gives, and which is better.") }

local VERDICT = { DISENCHANT = "|cffb048f8DISENCHANT|r", SELL = W.GREEN .. ns.Tr("SELL (AH)|r"), VENDOR = W.GOLD .. ns.Tr("SELL (vendor)|r") }
local QUALITY = { [2] = "|cff1eff00", [3] = "|cff0070dd", [4] = "|cffa335ee" }

function T:Create(p)
    self.head = W.FS(p, "GameFontHighlight")
    self.head:SetPoint("TOPLEFT", 2, -4)
    self.head:SetPoint("RIGHT", 0, 0)
    self.note = W.FS(p, "GameFontDisableSmall")
    self.note:SetPoint("TOPLEFT", 2, -22)
    self.note:SetPoint("RIGHT", 0, 0)

    self.list = W.ListView(p, {
        { key = "name", title = ns.Tr("Item"), flex = true, justify = "LEFT", asc = true, sort = function(row) return C_Item.GetItemNameByID(row.itemID) or "" end },
        { key = "level", title = ns.Tr("Item level"), width = 62, sort = function(row) return row.r.level end },
        { key = "count", title = ns.Tr("Count"), width = 44, sort = function(row) return row.count end },
        { key = "sell", title = ns.Tr("Sell for"), width = 92, tip = ns.Tr("Best of your auction houses after the cut, or a vendor. Soulbound items can only be vendored."), sort = function(row) return row.r.sell end },
        { key = "de", title = ns.Tr("Disenchant"), width = 80, tip = ns.Tr("Average value of what disenchanting gives, at your material prices."), sort = function(row) return row.r.complete and row.r.de or nil end },
        { key = "odds", title = ns.Tr("Odds from"), width = 110, justify = "LEFT", tip = ns.Tr("The standard table, or your own (and friends') disenchants once there are enough of that kind.") },
        { key = "verdict", title = ns.Tr("Do this"), width = 100, sort = function(row) return row.r.verdict end },
        { key = "gain", title = ns.Tr("Better by"), width = 70, sort = function(row) return row.r.gain end },
    }, {
        icon = function(row) return ns.ItemIcon(row.itemID) end,
        sortState = { key = "gain", desc = true },
        onEnter = function(r, row)
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            if row.link then GameTooltip:SetHyperlink(row.link) else GameTooltip:SetItemByID(row.itemID) end
            GameTooltip:Show()
        end,
        emptyText = function() return T.emptyText or "" end,
        fill = function(r, row)
            local res = row.r
            local q = select(3, C_Item.GetItemInfo(row.itemID))
            r.cols.name:SetText((QUALITY[q] or "") .. (C_Item.GetItemNameByID(row.itemID) or "?") .. "|r" .. (res.bound and W.Gray(ns.Tr("  soulbound")) or ""))
            r.cols.level:SetText(res.level or "")
            r.cols.count:SetText(row.count)
            r.cols.sell:SetText(res.sell and (ns.MoneyShort(res.sell) .. " " .. W.Gray(res.sellHow == "VENDOR" and ns.Tr("Vendor") or (res.ahHouse or "AH"))) or W.Gray("-"))
            r.cols.de:SetText(res.complete and ns.MoneyShort(res.de) or W.Color(W.ORANGE, ns.Tr("no prices")))
            r.cols.odds:SetText(res.info.learned and W.Color(W.GREEN, res.info.samples .. ns.Tr(" disenchants")) or W.Gray(ns.Tr("table (") .. res.info.samples .. "/" .. D.MIN_SAMPLES .. ")"))
            if ns.Locks.IsLocked(row.itemID) then
                r.cols.verdict:SetText("|T" .. ns.Locks.ICON .. ":12|t " .. W.Color(W.ORANGE, ns.Tr("LOCKED")))
            else
                r.cols.verdict:SetText(VERDICT[res.verdict] or W.Color(W.ORANGE, ns.Tr("no prices")))
            end
            r.cols.gain:SetText(res.gain and ns.MoneyShort(res.gain) or W.Gray("-"))
        end,
    })
    self.list:SetPoint("TOPLEFT", 0, -40)
    self.list:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Essences: combine 3 lesser into 1 greater, or split, whichever sells for more
    self.essBtn = W.Button(p, 120, ns.Tr("Essences"), function()
        T.mode = T.mode == "essences" and nil or "essences"
        T:Draw()
    end, ns.Tr("Essence conversions"), ns.Tr("3 lesser essences combine into 1 greater, and 1 greater splits into 3 lesser (right-click the essence; no profession needed). Shows which way is worth more at today's prices."))
    self.essBtn:SetPoint("TOPRIGHT", 0, 0)
    self.ess = W.ListView(p, {
        { key = "name", title = ns.Tr("Essence"), flex = true, justify = "LEFT" },
        { key = "have", title = ns.Tr("You have"), width = 84, tip = ns.Tr("Lesser / greater, in your bags and bank.") },
        { key = "lesser", title = ns.Tr("3 lesser sell for"), width = 104, tip = ns.Tr("After the auction house cut, at the house your Selling settings pick.") },
        { key = "greater", title = ns.Tr("1 greater sells for"), width = 112, tip = ns.Tr("After the auction house cut, at the house your Selling settings pick.") },
        { key = "advice", title = ns.Tr("With yours"), width = 140, justify = "LEFT", tip = ns.Tr("Whether to combine or split the essences you have, and what it gains in total.") },
        { key = "flip", title = ns.Tr("Buy, convert, sell"), width = 170, justify = "LEFT", tip = ns.Tr("Buying the cheaper side, converting and selling the other at today's prices. Check how many sell a day before buying lots.") },
    }, {
        icon = function(r) return ns.ItemIcon(r.greater) end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(r.greater)
            GameTooltip:Show()
        end,
        onClick = function(r) if ns.UI.tabs.market then ns.UI:Show("market"); ns.UI.tabs.market:Select(r.greater) end end,
        emptyText = function() return "" end,
        fill = function(row, r)
            local name = (ns.ItemName(r.greater) or "?"):gsub("^Greater ", "")
            row.cols.name:SetText(name)
            row.cols.have:SetText(r.haveL .. " / " .. r.haveG)
            local M = function(v) return v and ns.MoneyShort(v) or W.Gray(ns.Tr("no price")) end
            row.cols.lesser:SetText(r.sellL and M(3 * r.sellL) or M(nil))
            row.cols.greater:SetText(M(r.sellG))
            if r.advice == "combine" then
                row.cols.advice:SetText(W.Color(W.GREEN, ns.Tr("Combine")) .. "  " .. ns.Signed(r.adviceGain, true))
            elseif r.advice == "split" then
                row.cols.advice:SetText(W.Color(W.GREEN, ns.Tr("Split")) .. "  " .. ns.Signed(r.adviceGain, true))
            elseif r.combine then
                row.cols.advice:SetText(W.Gray(r.combine >= 0 and ns.Tr("greater sells better") or ns.Tr("lesser sells better")))
            else
                row.cols.advice:SetText(W.Gray("-"))
            end
            local f = r.flip
            if f and f.profit > 0 then
                row.cols.flip:SetText(ns.Signed(f.profit, true) .. W.Gray(" " .. (f.dir == "combine" and ns.Tr("3 lesser") or ns.Tr("1 greater")) .. " " .. ns.Tr(f.buyAt) .. " > " .. ns.Tr(f.sellAt)))
            else
                row.cols.flip:SetText(W.Gray(f and ns.Tr("no profit today") or ns.Tr("no prices")))
            end
        end,
    })
    self.ess:SetPoint("TOPLEFT", 0, -40)
    self.ess:SetPoint("BOTTOMRIGHT", 0, 0)
    self.ess:Hide()
end

function T:DrawEssences()
    self.list:Hide(); self.ess:Show()
    self.essBtn:SetText(ns.Tr("Back to items"))
    self.head:SetText(ns.Tr("Essence conversions: 3 lesser = 1 greater, either way (right-click the essence)."))
    self.note:SetText(ns.Tr("Prices after the auction house cut, at the house your Selling settings pick. Click a row for its price chart."))
    self.ess:SetItems(D.Essences())
end

function T:Draw()
    if self.mode == "essences" then return self:DrawEssences() end
    self.ess:Hide(); self.list:Show()
    self.essBtn:SetText(ns.Tr("Essences"))
    local enchanters = D.Enchanters()
    if #enchanters == 0 then
        self.head:SetText(W.ORANGE .. ns.Tr("None of your characters has Enchanting.|r"))
        self.note:SetText(ns.Tr("Disenchant advice only shows up if one of your characters can disenchant. Log in on your enchanter once so the addon sees it."))
        self.emptyText = ""
        self.list:SetItems({})
        return
    end
    local rows = D.BagItems()
    local totals = { DISENCHANT = 0, SELL = 0, VENDOR = 0 }
    for _, row in ipairs(rows) do
        local r = row.r
        if r.verdict and not ns.Locks.IsLocked(row.itemID) then totals[r.verdict] = totals[r.verdict] + (r.verdict == "DISENCHANT" and r.de or r.sell) * row.count end
    end
    self.head:SetText(string.format(ns.Tr("Following every verdict: disenchant %s, auction %s, vendor %s.   Enchanters: %s"),
        ns.MoneyShort(totals.DISENCHANT), ns.MoneyShort(totals.SELL), ns.MoneyShort(totals.VENDOR), table.concat(enchanters, ", ")))
    self.note:SetText(ns.Tr("Disenchanting is only recommended when it beats selling by ") .. math.floor(D.Margin() * 100 + 0.5)
        .. ns.Tr("% or more (Settings). Odds switch from the standard table to real results after ") .. D.MIN_SAMPLES .. ns.Tr(" disenchants of the same kind."))
    self.emptyText = ns.Tr("Nothing in your bags can be disenchanted.")
    self.list:SetItems(rows)
end

UI.RegisterTab(T)
