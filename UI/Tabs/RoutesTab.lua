-- GoldCraftForever: Routes tab (Professions > Routes). The best chains of steps, ranked.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local Routes = ns.Routes

local T = { key = "routes", title = ns.Tr("Routes"), order = 5.5,
            tip = ns.Tr("Chains of steps that turn gold into more gold: craft and sell, craft and disenchant, buy gear and disenchant it, convert essences, vendor flips. Ranked by gold per hour where the time is known.") }

local KINDS = { { key = "all", text = "All routes" }, { key = "craft", text = "Craft and sell" }, { key = "craftde", text = "Craft and disenchant" },
                { key = "buyde", text = "Buy and disenchant" }, { key = "essence", text = "Essence conversion" }, { key = "vendor", text = "Vendor flip" } }

function T:Create(p)
    self.head = W.FS(p, "GameFontNormal")
    self.head:SetPoint("TOPLEFT", 0, -4)
    self.head:SetPoint("RIGHT", -280, 0)
    self.kindBtn = W.Button(p, 170, "", function()
        local cur = ns.db.settings.routeKind or "all"
        for i, k in ipairs(KINDS) do
            if k.key == cur then ns.db.settings.routeKind = KINDS[i % #KINDS + 1].key; break end
        end
        T:Draw()
    end, ns.Tr("Show"), ns.Tr("Click to step through the kinds of route."))
    self.kindBtn:SetPoint("TOPRIGHT", -100, 0)
    self.runBtn = W.Button(p, 96, ns.Tr("Work out"), function() T:Run() end, ns.Tr("Work out"),
        ns.Tr("Works the routes out from your latest scans. It takes a moment, a little each frame."))
    self.runBtn:SetPoint("TOPRIGHT", 0, 0)
    self.note = W.FS(p, "GameFontDisableSmall")
    self.note:SetPoint("TOPLEFT", 0, -24)
    self.note:SetPoint("RIGHT", 0, 0)
    self.note:SetText(ns.Tr("From your last scans. Gold per hour counts crafting, gathering and cast times, not buying and posting; routes without a cast time are ranked by profit."))

    self.list = W.ListView(p, {
        { key = "kind", title = ns.Tr("Route"), width = 140, justify = "LEFT", sort = function(r) return r.kind end },
        { key = "steps", title = ns.Tr("Steps"), flex = true, justify = "LEFT" },
        { key = "profit", title = ns.Tr("Profit"), width = 90, sort = function(r) return r.profit end, tip = ns.Tr("Per craft, per item, or for the whole flip.") },
        { key = "hour", title = ns.Tr("Gold/hour"), width = 96, sort = function(r) return r.perHour or -1 end },
    }, {
        icon = function(r) return r.item and ns.ItemIcon(r.item) or 134400 end,
        sortState = { key = "hour", desc = true },
        onClick = function(r)
            if r.recipe then UI:ShowRecipe(r.recipe)
            elseif r.kind == "essence" then UI:Show("disenchant"); UI.tabs.disenchant.mode = "essences"; UI.tabs.disenchant:Draw()
            elseif r.item and UI.tabs.market then UI:Show("market"); UI.tabs.market:Select(r.item) end
        end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ns.Tr(Routes.LABEL[r.kind] or ""), 1, 0.82, 0)
            for i, s in ipairs(r.steps) do GameTooltip:AddLine(i .. ". " .. s, 1, 1, 1, true) end
            if r.capped then GameTooltip:AddLine(ns.Tr("Capped at about a day of sales."), 1, 0.6, 0.2) end
            if r.castOnly then GameTooltip:AddLine(ns.Tr("Gold per hour counts only the disenchant cast; buying takes extra time."), 0.6, 0.6, 0.6, true) end
            if r.kind == "vendor" or r.kind == "buyde" then GameTooltip:AddLine(ns.Tr("From your last scan: the cheap ones may already be gone."), 0.6, 0.6, 0.6, true) end
            GameTooltip:Show()
        end,
        emptyText = function() return T.emptyText or "" end,
        fill = function(row, r)
            row.cols.kind:SetText(ns.Tr(Routes.LABEL[r.kind] or r.kind))
            row.cols.steps:SetText(table.concat(r.steps, W.Gray("  >  ")))
            row.cols.profit:SetText(ns.Signed(r.profit, true))
            row.cols.hour:SetText(r.perHour and (ns.MoneyShort(r.perHour, true) .. (r.capped and W.Gray("*") or "")) or W.Gray("-"))
        end,
    })
    self.list:SetPoint("TOPLEFT", 0, -42)
    self.list:SetPoint("BOTTOMRIGHT", 0, 0)
    self.loader = W.Loader(p)
    self.page = p
end

function T:Run()
    self.runBtn:SetEnabled(false)
    self.loader:Start(ns.Tr("Working out routes..."))
    Routes.Run(function()
        T.loader:Stop()
        T.runBtn:SetEnabled(true)
        if T.page:IsVisible() then T:Draw() end
    end)
end

function T:Draw()
    local kind = ns.db.settings.routeKind or "all"
    for _, k in ipairs(KINDS) do if k.key == kind then self.kindBtn:SetText(ns.Tr(k.text) .. "  >") end end
    local all = Routes.Current()
    if not all then
        self.head:SetText(ns.Tr("Press Work out to find the best routes from your latest scans."))
        self.emptyText = ""
        self.list:SetItems({})
        return
    end
    local rows = {}
    for _, r in ipairs(all) do if kind == "all" or r.kind == kind then rows[#rows + 1] = r end end
    self.head:SetText(string.format(ns.Tr("%d routes"), #rows))
    self.emptyText = kind == "buyde" and #ns.Disenchant.Enchanters() == 0 and ns.Tr("Disenchant routes need one of your characters to have Enchanting.") or ns.Tr("No profitable routes in your latest scans.")
    self.list:SetItems(rows)
end

UI.RegisterTab(T)
