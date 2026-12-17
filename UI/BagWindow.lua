-- GoldCraftForever: the bag window (0.24.0)
--   Two views: Auction view (what to do with each item and what it's worth) and Category view
--   (what each item is). Items are the game's own bag buttons, so right-click uses or equips,
--   Shift-click links and dragging works as in the default bags.
--   Settings > Bags > "Use GoldCraftForever bags": B, the bag bar and vendors/mail/bank open this
--   window instead of the game's bags. Off by default when Bagnon, BagSmith, Baganator, AdiBags or
--   ArkInventory is installed. Changing it needs a /reload.
--   Safety: only post-hooks (hooksecurefunc) on the game's global bag functions; the game's bag
--   frames are moved to a hidden parent, never changed. Buttons are laid out only outside combat.
local _, ns = ...
local W = ns.Widgets
local Skin = ns.Skin

local BW = {}
ns.BagWindow = BW

-- Visibility is switched by Blizzard's secure state driver, not by addon Lua
-- after combat starts. Native bag buttons keep their own click/key handlers.
local parked, customBagParent
local function InitCombatBagParents()
    if parked then return true end
    if InCombatLockdown() then return false end
    parked = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    parked:SetAllPoints(UIParent)
    customBagParent = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    customBagParent:SetAllPoints(UIParent)
    RegisterStateDriver(parked, "visibility", "[combat] show; hide")
    RegisterStateDriver(customBagParent, "visibility", "[combat] hide; show")
    return true
end

local SIZE, GAP, VALUE_H, HEAD_H = 37, 5, 13, 24
-- resizing the window grows or shrinks the slots, within these limits (1 = normal size)
local MIN_ZOOM, MAX_ZOOM = 0.8, 1.6
local BANK_BUTTON_H = 26
local CHROME_H = 84 + 40 + 6 -- title, toolbar and footer around the items
local TOOLBAR_W = 400         -- narrowest the window gets: the toolbar still fits
-- LOCAL MODIFICATION (personal copy): Hoardwright and a few more bag replacements added. Hoardwright
-- also takes over the bag keys and the bank (it parks the game's frames like we do) and isn't on
-- the original list, so both windows opened at once, stacked over each other, and one caught the
-- clicks meant for the other's slots: the "can't click or use items in bags / bank" bug.
local OTHER_BAG_ADDONS = { "Bagnon", "BagSmith", "Baganator", "AdiBags", "ArkInventory", "Combuctor", "BetterBags", "OneBag3", "LiteBag",
    "Hoardwright", "Bagnonium", "Bagshui", "BaudBag", "Sorted", "DJBags", "Inventorian", "cargBags_Nivaya" }

local function S()
    ns.db.settings.bags = ns.db.settings.bags or {}
    return ns.db.settings.bags
end

local function Loaded(name)
    local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return f and f(name)
end
function BW.OtherBagAddon()
    for _, n in ipairs(OTHER_BAG_ADDONS) do if Loaded(n) then return n end end
end

-- on unless you've said otherwise, or another bag addon is installed
function BW.Enabled()
    local use = S().use
    if use == true or use == false then return use end
    return BW.OtherBagAddon() == nil
end

-- Right-click a group's name: move it, hide it, or bring a hidden one back.
-- Shared by the bag window, the bank window and the Bags tab.
function BW.GroupMenu(owner, view, key, title, shown)
    local BD = ns.BagData
    local mode = BD.OrderMode(view)
    local at
    for i, k in ipairs(shown) do if k == key then at = i; break end end
    local first, last = at == 1, at == #shown
    local items = {
        { text = ns.Tr("Move earlier"), disabled = first, func = function() BD.MoveGroup(mode, key, "earlier", shown) end },
        { text = ns.Tr("Move later"), disabled = last, func = function() BD.MoveGroup(mode, key, "later", shown) end },
        { text = ns.Tr("Move to start"), disabled = first, func = function() BD.MoveGroup(mode, key, "start", shown) end },
        { text = ns.Tr("Move to end"), disabled = last, func = function() BD.MoveGroup(mode, key, "end", shown) end },
        { text = ns.Tr("Hide this group"), func = function()
            BD.HideGroup(mode, key, title)
            ns.Print(string.format(ns.Tr("Hid %s. Right-click any group name to show it again."), title))
        end },
    }
    for _, h in ipairs(BD.Hidden(mode)) do
        items[#items + 1] = { text = string.format(ns.Tr("Show %s"), h.title), func = function() BD.ShowGroup(mode, h.key) end }
    end
    W.PopupMenu(owner, items)
end

-- makes a group header right-clickable (h.gkey, h.gtitle, h.gview and h.gshown are set when drawn)
function BW.MakeHeadClickable(h)
    h:EnableMouse(true)
    h:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.gkey then BW.GroupMenu(self, self.gview, self.gkey, self.gtitle, self.gshown or {}) end
    end)
    h:SetScript("OnEnter", function(self)
        if not self.gkey then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.gtitle or "", 1, 0.82, 0)
        GameTooltip:AddLine(ns.Tr("Right-click to move or hide this group."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Windows: one for your bags, one for the bank (same look, same two views)
---------------------------------------------------------------------------
local function Cols() return math.max(6, math.min(16, S().cols or 10)) end

function BW.Cleanup(bags)
    if InCombatLockdown() then return end
    BW.CombineStacks(bags, function(joined, freed)
        BW.SortBags(bags, function(moved, blocked)
            if blocked then ns.Print(ns.Tr("Clean up stopped. A bag move failed."))
            elseif joined > 0 then ns.Print(string.format(ns.Tr("Clean up: joined %d stacks (%d slots freed) and sorted your bags."), joined, freed))
            elseif moved > 0 then ns.Print(ns.Tr("Clean up: sorted your bags."))
            else ns.Print(ns.Tr("Clean up: already tidy.")) end
        end)
    end)
end

local function NewWin(cfg)
    local win = { cfg = cfg, proxies = {}, buttons = {}, heads = {}, pending = false }

    -- The game's item button carries a "new item" glow and a "store item"
    -- glow. The game's own bags switch these on and off; ours must too, or
    -- they stay lit. Show the glow only on items picked up since you last
    -- looked, and stop it once you point at the item or close the window.
    local function NewGlow(b, bag, slot, hasItem)
        local isNew = hasItem and C_NewItems and C_NewItems.IsNewItem and C_NewItems.IsNewItem(bag, slot) and S().newGlow ~= false
        local function part(k) local v = rawget(b, k); return type(v) == "table" and v or nil end
        local glow, store, flash, anim = part("NewItemTexture"), part("BattlepayItemTexture"), part("flashAnim"), part("newitemglowAnim")
        if glow then glow:SetShown(isNew and true or false) end
        if store then store:Hide() end
        if isNew then
            if flash and not flash:IsPlaying() then flash:Play() end
            if anim and not anim:IsPlaying() then anim:Play() end
        else
            if flash then flash:Stop() end
            if anim then anim:Stop() end
        end
    end

    function win:ButtonFor(bag, slot)
        self.buttons[bag] = self.buttons[bag] or {}
        local b = self.buttons[bag][slot]
        if b then return b end
        if InCombatLockdown() then return nil end
        local proxy = self.proxies[bag]
        -- LOCAL MODIFICATION: the game's item button template sets frame level 10 as a plain
        -- number, not "10 above its window" (ContainerFrame.xml). A slot made while the window's
        -- own level is at or past 10 (the game raises a window's level when it's clicked or
        -- brought forward) sits level with or under the window that holds it, and the window
        -- takes the mouse instead: no tooltip, no click. So every part gets its level from the
        -- window's, here and in win:Layer below.
        local base = (self.frame and self.frame:GetFrameLevel()) or 1
        if not proxy then
            proxy = CreateFrame("Frame", nil, self.content)
            proxy:SetID(bag)
            proxy:SetAllPoints()
            proxy:SetFrameLevel(base + 3)
            self.proxies[bag] = proxy
        end
        b = CreateFrame("ItemButton", ("%s%d_%d"):format(cfg.name, bag + 10, slot), proxy, ns.SecureBagItems.Template)
        b:SetID(slot)
        ns.SecureBagItems.Configure(b, bag, slot)
        b:SetSize(SIZE, SIZE)
        b:SetFrameLevel(base + 6)
        b.gcfValue = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.gcfValue:SetPoint("TOP", b, "BOTTOM", 0, -1)
        b.gcfBadge = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.gcfBadge:SetPoint("TOPLEFT", -2, 3)
        local bf = b.gcfBadge:GetFont()
        if bf then b.gcfBadge:SetFont(bf, 9, "OUTLINE") end
        b.gcfOurs = true
        b:HookScript("OnEnter", function(btn)
            local bg, sl = btn:GetParent():GetID(), btn:GetID()
            if C_NewItems and C_NewItems.RemoveNewItem and C_NewItems.IsNewItem and C_NewItems.IsNewItem(bg, sl) then
                C_NewItems.RemoveNewItem(bg, sl)
            end
            NewGlow(btn, bg, sl, false)
        end)
        self.buttons[bag][slot] = b
        return b
    end

    -- LOCAL MODIFICATION: one place decides what is in front of what, counted from the window's
    -- own level: window, scroll area, slots, then the title bar and buttons on top. Run on every
    -- refresh and a few times a second while the window is open, because the game moves levels
    -- about whenever a window is clicked or brought forward. Only writes what is wrong.
    function win:Layer()
        local f, sf = self.frame, self.sf
        if not (f and sf) then return end
        if InCombatLockdown() then self.layerLater = true; return end
        self.layerLater = nil
        local function Set(fr, level)
            if fr and fr.GetFrameLevel and fr:GetFrameLevel() ~= level then fr:SetFrameLevel(level) end
        end
        local base = f:GetFrameLevel() or 1
        -- levels stop at 10000; a window pushed up there has everything in it on one level
        if base > 9000 then f:SetFrameLevel(100); base = f:GetFrameLevel() or 100 end
        local bg = f.gcfGameBg
        if bg then
            Set(bg, base)
            -- the game frame's border sits 500 levels above it by default; just above our own
            -- buttons is enough, and keeps the whole window within a few dozen levels
            Set(bg.PortraitContainer, base + 43)
            Set(bg.NineSlice, base + 44)
            Set(bg.TitleContainer, base + 45)
            Set(bg.drag, base + 45)
        end
        Set(sf, base + 1)
        Set(self.content, base + 2)
        for _, p in pairs(self.proxies) do Set(p, base + 3) end
        for _, h in ipairs(self.heads) do Set(h, base + 4) end
        for _, list in pairs(self.buttons) do
            for _, b in pairs(list) do Set(b, base + 6) end
        end
        for _, w in pairs(f.gcfBar or {}) do Set(w, base + 40) end
        for _, w in pairs(f.gcfBarTop or {}) do Set(w, base + 41) end
    end

    function win:Head(i)
        local h = self.heads[i]
        if h then return h end
        h = CreateFrame("Frame", nil, self.content)
        h:SetHeight(HEAD_H)
        h:SetFrameLevel(((self.frame and self.frame:GetFrameLevel()) or 1) + 4)
        h.tag = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.tag:SetPoint("LEFT", 0, 0)
        h.title = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        h.title:SetPoint("LEFT", h.tag, "RIGHT", 6, 0)
        h.hint = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        h.total = h:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        h.total:SetPoint("LEFT", h.title, "RIGHT", 6, 0)
        h.hint:SetPoint("LEFT", h.total, "RIGHT", 8, 0)
        h.line = Skin.FadeLine(h)
        h.line:SetPoint("LEFT", h.hint, "RIGHT", 8, 0)
        h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
        BW.MakeHeadClickable(h)
        self.heads[i] = h
        return h
    end

    -- the cooldown sweep (hearthstone, potions...), same as the game's bags
    local function Cooldown(b, bag, slot)
        local cd = rawget(b, "Cooldown")
        if type(cd) ~= "table" and b.GetName and b:GetName() then cd = _G[b:GetName() .. "Cooldown"] end
        if type(cd) ~= "table" then return end
        local start, dur, enable = 0, 0, 0
        if bag and C_Container and C_Container.GetContainerItemCooldown then start, dur, enable = C_Container.GetContainerItemCooldown(bag, slot) end
        -- LOCAL MODIFICATION (2026-12-05): a tool whose crafts have the cooldown (Philosopher's Stone:
        -- the transmutes) shows this character's cooldown for them (UI/CooldownTimers.lua)
        if bag and (dur or 0) == 0 and ns.CooldownTimers and ns.CooldownTimers.ToolCooldown then
            local id = C_Container.GetContainerItemID(bag, slot)
            local ts, td   -- (not "id and f(id)": that keeps only the first value)
            if id then ts, td = ns.CooldownTimers.ToolCooldown(id) end
            if ts then start, dur, enable = ts, td, 1 end
        end
        if CooldownFrame_Set then CooldownFrame_Set(cd, start or 0, dur or 0, enable or 0)
        elseif cd.SetCooldown then if (dur or 0) > 0 then cd:SetCooldown(start, dur) else cd:Hide() end end
    end
    function win:UpdateCooldowns()
        for bag, list in pairs(self.buttons) do
            for slot, b in pairs(list) do
                if b:IsShown() then Cooldown(b, C_Container.GetContainerItemID(bag, slot) and bag or nil, slot) end
            end
        end
    end

    -- LOCAL MODIFICATION: empty slots show the game's own empty-slot art, like the default bags
    local EMPTY_SLOT = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
    local function Fill(b, it, view, inGroup)
        SetItemButtonTexture(b, it.icon)
        SetItemButtonCount(b, it.count)
        SetItemButtonDesaturated(b, it.locked)
        if SetItemButtonQuality then pcall(SetItemButtonQuality, b, it.quality, it.link) end
        local sub = view == "category" and ns.BagData.SubText(it)
        if sub then b.gcfValue:SetText(sub)
        elseif view == "auction" and (it.value or 0) > 0 and S().showValue ~= false then b.gcfValue:SetText(ns.MoneyShort(it.value))
        else b.gcfValue:SetText("") end
        local def = it.def
        -- LOCAL MODIFICATION: inside a group (Sections) the group's title already says SELL / HOLD...,
        -- so the badge isn't repeated on every icon; it stays in the plain Bags view
        if not inGroup and view == "auction" and def and def.tag and S().badges ~= false and it.group ~= "keep" then
            b.gcfBadge:SetText(def.tag)
            b.gcfBadge:SetTextColor(def.color[1], def.color[2], def.color[3])
        else
            b.gcfBadge:SetText("")
        end
        NewGlow(b, it.bag, it.slot, true)
        Cooldown(b, it.bag, it.slot)
        if ns.Locks and ns.Locks.Decorate then ns.Locks.Decorate(b, it.bag, it.slot) end
    end

    local function EmptyFill(b)
        if b.gcfLock then b.gcfLock:Hide() end
        if BabasGearMarks then ns.SafeCall("empty gear marks", BabasGearMarks.decorate, b, b:GetParent():GetID(), b:GetID()) end
        SetItemButtonTexture(b, S().style ~= "gcf" and EMPTY_SLOT or nil)
        SetItemButtonCount(b, 0)
        if SetItemButtonQuality then pcall(SetItemButtonQuality, b, nil) end
        b.gcfValue:SetText("")
        b.gcfBadge:SetText("")
        NewGlow(b, nil, nil, false)
        Cooldown(b, nil)
    end

    function win:BankButtonSpace()
        return not cfg.bank and BW.atBank and BANK_BUTTON_H or 0
    end

    function win:Refresh()
        if InCombatLockdown() then self.pending = true; return end
        local frame = self.frame
        if not frame or not frame:IsShown() then return end
        if frame.FixLevels and not InCombatLockdown() then frame.FixLevels() end
        if frame.depositReagents then
            if not InCombatLockdown() then frame.depositReagents:SetShown(BW.atBank == true) end
            frame.depositReagents:SetEnabled(not InCombatLockdown())
        end
        local s = S()
        local view = s.view == "category" and "category" or "auction"
        local bags = cfg.bags()
        local plain = s.mode ~= "sections"
        Skin.SetActive(frame.modeB, plain)
        Skin.SetActive(frame.modeS, not plain)
        if plain then
            frame.catBy:Hide()
            if frame.sellJunk then frame.sellJunk:SetShown(MerchantFrame and MerchantFrame:IsShown() or false) end
            frame.cleanup:SetEnabled(not InCombatLockdown())
            if InCombatLockdown() then self.pending = true; return self:RefreshPlain(s, bags, true) end
            self.pending = false
            return self:RefreshPlain(s, bags)
        end
        local sections, free, total, worth = ns.BagData.Build(view, false, frame.search:GetText(), bags)
        frame.free:SetText(W.GOLD .. ns.Tr("Free") .. "|r " .. free .. " / " .. total .. (cfg.bank and "" or ("      " .. ns.Money(GetMoney()))))
        -- Keep the value or slot count clear of the header buttons at minimum width.
        frame.sub:SetText(view == "auction" and ("AH  " .. ns.Money(worth))
            or string.format(ns.Tr("%d of %d slots used"), total - free, total))
        frame.catBy:Show()
        frame.catBy:SetText(view == "auction" and ns.Tr("Auction view") or (s.catBy == "profession" and ns.Tr("By profession") or ns.Tr("By kind")))
        if frame.sellJunk then frame.sellJunk:SetShown(MerchantFrame and MerchantFrame:IsShown() or false) end
        frame.cleanup:SetEnabled(not InCombatLockdown())

        if InCombatLockdown() then
            for _, sec in ipairs(sections) do
                for _, it in ipairs(sec.items) do
                    it.def = sec.def
                    local b = self.buttons[it.bag] and self.buttons[it.bag][it.slot]
                    if b then Fill(b, it, view, true) end
                end
            end
            self.pending = true
            return
        end
        self.pending = false
        if s.mode ~= "sections" then return self:RefreshPlain(s, bags) end

        local content = self.content
        -- only the width is yours to set: it decides how big the slots are. The height always
        -- fits exactly what's in the window, so nothing is hidden and there's no empty space.
        local savedW = type(s[cfg.sizeKey]) == "table" and s[cfg.sizeKey][1] or nil
        local cell = SIZE + GAP
        local rowH = SIZE + GAP + VALUE_H
        local BLOCK_GAP = 14
        -- sections flow side by side and wrap, so a few small groups don't each take a whole row
        local blocks = {}
        for _, sec in ipairs(sections) do
            if #sec.items > 0 then blocks[#blocks + 1] = { sec = sec, n = #sec.items } end
        end
        local shown = {}
        for _, bl in ipairs(blocks) do shown[#shown + 1] = bl.sec.def.key end
        if s.showEmpty ~= false and free > 0 then blocks[#blocks + 1] = { empty = true, n = 1 } end
        -- Reserve room for the profession name even for a single stack.
        local function blockCols(bl, limit)
            local minimum = bl.sec and bl.sec.def.base == "craft" and 6 or 3
            return math.min(limit, math.max(bl.n, minimum))
        end
        -- how tall the groups come out at a given width
        local function Measure(w)
            local mc = math.max(3, math.floor((w + GAP) / cell))
            local mx, my, mh = 0, 0, 0
            for _, bl in ipairs(blocks) do
                local cols = blockCols(bl, mc)
                local bw = cols * cell - GAP
                local bh = HEAD_H + math.ceil(bl.n / cols) * rowH
                if mx > 0 and mx + bw > w + 1 then mx, my, mh = 0, my + mh + 6, 0 end
                mx = mx + bw + BLOCK_GAP
                mh = math.max(mh, bh)
            end
            return my + mh
        end
        -- the layout is always your Columns setting; the window size only zooms it
        local natural = Cols() * cell - GAP
        local contentH = Measure(natural)
        local zLo, zHi, maxH = self:ZoomRange(natural, contentH)
        local zoom = savedW and ((savedW - 36) / natural) or 1
        zoom = math.max(zLo, math.min(zHi, zoom))
        local width = natural
        self:Zoom(zoom)
        local maxCols = math.max(3, math.floor((width + GAP) / cell))
        local x, y, lineH, hi = 0, 0, 0, 0
        local used = {}
        for _, bl in ipairs(blocks) do
            local cols = blockCols(bl, maxCols)
            local bw = cols * cell - GAP
            local rows = math.ceil(bl.n / cols)
            local bh = HEAD_H + rows * rowH
            if x > 0 and x + bw > width + 1 then x, y, lineH = 0, y + lineH + 6, 0 end
            hi = hi + 1
            local h = self:Head(hi)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y)
            h:SetWidth(bw)
            h:Show()
            local narrow = bw < 230
            h.hint:SetShown(false) -- LOCAL MODIFICATION: no "worth posting" / "yours to use" hints
            h.line:SetShown(false)
            if bl.empty then
                h.tag:SetText("")
                h.gkey = nil
                h.title:SetText(ns.Tr("Empty"))
                h.title:SetTextColor(Skin.Color(Skin.C.muted))
                h.hint:SetText("")
                h.total:SetText("")
                -- one empty slot stands for all of them: drop things on it (the count shows how many are free)
                for _, bag in ipairs(bags) do
                    if not bl.slot then
                        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                            if not C_Container.GetContainerItemID(bag, slot) then bl.slot = { bag, slot }; break end
                        end
                    end
                end
                local b = bl.slot and self:ButtonFor(bl.slot[1], bl.slot[2])
                if b then
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", content, "TOPLEFT", x, -y - HEAD_H)
                    EmptyFill(b)
                    b:SetAlpha(1)
                    SetItemButtonCount(b, free)
                    b.gcfValue:SetText(string.format(ns.Tr("%d free"), free))
                    b:Show()
                    used[b] = true
                end
            else
                local sec, d = bl.sec, bl.sec.def
                -- LOCAL MODIFICATION: no "[SELL]" tag in front of "Sell now"; the title takes the group's color instead
                h.tag:SetText("")
                h.title:SetText(d.prof and ns.Tr(d.prof) or ns.Tr(d.title))
                if d.tag and d.color then h.title:SetTextColor(d.color[1], d.color[2], d.color[3]) else h.title:SetTextColor(Skin.Color(Skin.C.gold)) end
                h.gkey, h.gtitle, h.gview, h.gshown = d.key, h.title:GetText(), view, shown
                h.hint:SetText(ns.Tr(d.hint or ""))
                h.total:SetText(view == "auction" and sec.total > 0 and ns.MoneyShort(sec.total) or (view == "category" and tostring(#sec.items) or ""))
                for i, it in ipairs(sec.items) do
                    it.def = d
                    local b = self:ButtonFor(it.bag, it.slot)
                    if b then
                        local r, c = math.floor((i - 1) / cols), (i - 1) % cols
                        b:ClearAllPoints()
                        b:SetPoint("TOPLEFT", content, "TOPLEFT", x + c * cell, -y - HEAD_H - r * rowH)
                        Fill(b, it, view, true)
                        b:SetAlpha(1)
                        b:Show()
                        used[b] = true
                    end
                end
            end
            x = x + bw + BLOCK_GAP
            lineH = math.max(lineH, bh)
        end
        y = y + lineH
        for i = hi + 1, #self.heads do self.heads[i]:Hide() end
        for _, list in pairs(self.buttons) do
            for _, b in pairs(list) do if not used[b] then b:Hide() end end
        end
        content:SetSize(width, math.max(10, y))
        -- remembered so a resize drag only has to rescale, never lay things out again
        self.fit = { natural = natural, contentH = y, lo = zLo, hi = zHi, maxH = maxH }
        self:Fit(zoom)
    end

    -- Bags view, like Bagnon: every slot of every bag in its real order, empty ones included,
    -- in one even grid. Badges still show what to do with each item; a search dims what doesn't match.
    function win:RefreshPlain(s, bags, combat)
        local frame, content = self.frame, self.content
        local BD = ns.BagData
        local items, free, total = BD.Read(bags)
        local at = {}
        for _, it in ipairs(items) do at[it.bag .. ":" .. it.slot] = it end
        frame.free:SetText(W.GOLD .. ns.Tr("Free") .. "|r " .. free .. " / " .. total .. (cfg.bank and "" or ("      " .. ns.Money(GetMoney()))))
        frame.sub:SetText(string.format(ns.Tr("%d of %d slots used"), total - free, total))
        local filter = frame.search:GetText()
        filter = filter and filter ~= "" and filter:lower() or nil
        local cols = Cols()
        local cell = SIZE + GAP
        local i, used = 0, {}
        for _, bag in ipairs(bags) do
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local b = combat and (self.buttons[bag] and self.buttons[bag][slot]) or self:ButtonFor(bag, slot)
                if b then
                    if not combat then
                        b:ClearAllPoints()
                        b:SetPoint("TOPLEFT", content, "TOPLEFT", (i % cols) * cell, -math.floor(i / cols) * cell)
                    end
                    local it = at[bag .. ":" .. slot]
                    if it then
                        it.def = s.badges ~= false and BD.BadgeFor(it) or nil
                        Fill(b, it, "auction", true) -- LOCAL MODIFICATION: no SELL / CRAFT badges in the Bags view either
                        b.gcfValue:SetText("")
                        local match = not filter or (it.name or ""):lower():find(filter, 1, true) or (it.def and it.def.tag and it.def.tag:lower() == filter)
                        b:SetAlpha(match and 1 or 0.25)
                    else
                        EmptyFill(b)
                        b.gcfValue:SetText("")
                        b:SetAlpha(filter and 0.25 or 1)
                    end
                    if not combat then b:Show() end
                    used[b] = true
                end
                i = i + 1
            end
        end
        if combat then return end
        for _, h in ipairs(self.heads) do h:Hide() end
        for _, list in pairs(self.buttons) do
            for _, b in pairs(list) do if not used[b] then b:Hide() end end
        end
        local natural = cols * cell - GAP
        local y = math.ceil(i / cols) * cell
        content:SetSize(natural, math.max(10, y))
        local zLo, zHi, maxH = self:ZoomRange(natural, y)
        local savedW = type(s[cfg.sizeKey]) == "table" and s[cfg.sizeKey][1] or nil
        local zoom = savedW and ((savedW - 36) / natural) or 1
        self.fit = { natural = natural, contentH = y, lo = zLo, hi = zHi, maxH = maxH }
        self:Fit(math.max(zLo, math.min(zHi, zoom)))
    end

    -- Size the window around its contents at a zoom: width from the zoom, height from what's
    -- inside. No layout work, so it's cheap enough to run every frame of a resize drag.
    function win:Fit(zoom)
        local fit, frame = self.fit, self.frame
        if not (fit and frame) then return end
        zoom = math.max(fit.lo, math.min(fit.hi, zoom))
        self:Zoom(zoom)
        frame:SetWidth(math.floor(fit.natural * zoom + 36 + 0.5))
        frame:SetHeight(math.floor(math.min(fit.maxH, fit.contentH * zoom + CHROME_H + self:BankButtonSpace()) + 0.5))
        -- the corner dims at the biggest size, so it's clear it stopped on purpose
        if frame.grip then frame.grip:SetAlpha(zoom >= fit.hi - 0.001 and 0.35 or 1) end
        self:ClickableOnlyInView()
        return zoom
    end

    -- Slots scrolled out of view still sit under the title bar and toolbar. They don't take
    -- clicks, so grabbing the bar to move the window can never pick up an item. (Not in combat:
    -- the game doesn't allow changing the slots then, and nothing moves in combat anyway.)
    -- LOCAL MODIFICATION: this used to run straight after the window was resized and the slots
    -- moved, when the positions it reads can still be the old ones, so slots that had just moved
    -- into view could stay switched off (unclickable) until the next refresh. Now: when nothing
    -- needs scrolling every slot is clickable, and the check runs again on the next frame, once
    -- the new positions are in.
    local function ApplyClickable(self)
        local sf = self.sf
        if not sf or InCombatLockdown() then return end
        local fit = self.fit
        local scrolls = fit and self.zoom and fit.contentH * self.zoom + CHROME_H + self:BankButtonSpace() > fit.maxH + 0.5
        local top, bottom = sf:GetTop(), sf:GetBottom()
        for _, list in pairs(self.buttons) do
            for _, b in pairs(list) do
                local inView = true
                if scrolls and b:IsShown() then
                    local bt, bb = b:GetTop(), b:GetBottom()
                    inView = not (top and bottom and bt and bb) or ((bt + bb) / 2 <= top and (bt + bb) / 2 >= bottom)
                end
                if b:IsMouseEnabled() ~= inView then b:EnableMouse(inView) end
            end
        end
    end
    function win:ClickableOnlyInView()
        self:Layer()
        ApplyClickable(self)
        if self.clickRecheck then return end
        self.clickRecheck = true
        C_Timer.After(0, function()
            self.clickRecheck = nil
            ns.SafeCall("bag clicks", ApplyClickable, self)
        end)
    end

    -- the item area is scaled as a whole (slots, icons, counts and group names together);
    -- its edges are re-anchored so it still fills the same space in the window
    function win:Zoom(z)
        local sf = self.sf
        if not sf or self.zoom == z then return end
        self.zoom = z
        sf:SetScale(z)
        sf:ClearAllPoints()
        sf:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 14 / z, -84 / z)
        sf:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -14 / z, (40 + self:BankButtonSpace()) / z)
    end

    -- How far the slots can zoom: never smaller than readable (or than the toolbar needs), never
    -- bigger than readable needs, and never so big the window passes most of the screen.
    -- If even the smallest zoom is taller than the screen allows (a very full bank), it scrolls.
    function win:ZoomRange(natural, contentH)
        local scale = (self.frame and self.frame:GetScale()) or 1
        local screenW = (UIParent:GetWidth() or 1600) / scale * 0.85
        local screenH = (UIParent:GetHeight() or 900) / scale * 0.85
        local lo = math.max(MIN_ZOOM, (TOOLBAR_W - 36) / natural)
        local hi = math.min(MAX_ZOOM, (screenW - 36) / natural)
        if contentH > 0 then hi = math.min(hi, (screenH - CHROME_H - self:BankButtonSpace()) / contentH) end
        if hi < lo then hi = lo end
        return lo, hi, screenH
    end
    function win:Create()
        if self.frame then return end
        if not InitCombatBagParents() then return end
        local f = CreateFrame("Frame", cfg.name, customBagParent, "BackdropTemplate")
        self.frame = f
        W.Layered(f)
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:SetSize(460, 400)
        local pos = S()[cfg.posKey]
        if pos then f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else f:SetPoint(unpack(cfg.defaultPoint)) end
        f:SetScale(S().scale or 1)
        -- LOCAL MODIFICATION: the game's own window frame (dark dialog background, stone border), like
        -- the default bags, instead of the leather and banner. Settings key bags.style = "gcf" brings the old look back.
        local blizz = S().style ~= "gcf"
        if f.SetBackdrop then
            if blizz then
                -- the game's own window frame (opaque stone, gold trim); its dialog frame as a fallback
                if not W.GameFrameBg(f) then
                    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                                    tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
                    f:SetBackdropColor(1, 1, 1, 0.95)
                    f:SetBackdropBorderColor(1, 1, 1, 1)
                end
            else
                f:SetBackdrop({ bgFile = Skin.WHITE, edgeFile = Skin.WHITE, edgeSize = 2 })
                f:SetBackdropColor(0.04, 0.03, 0.02, 0.6)
                f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1)
            end
        end
        if not blizz then Skin.Leather(f) end
        if not cfg.bank then tinsert(UISpecialFrames, cfg.name) end

        local head = CreateFrame("Frame", nil, f)
        head:SetPoint("TOPLEFT", 2, -2); head:SetPoint("TOPRIGHT", -2, -2); head:SetHeight(48)
        head:EnableMouse(true)
        head:RegisterForDrag("LeftButton")
        -- clicking the window brings it to the front, which can shuffle frame levels: put the bar
        -- back on top as soon as the mouse reaches it, so a drag here always moves the window
        head:SetScript("OnEnter", function() if f.FixLevels and not InCombatLockdown() then f.FixLevels() end end)
        head:SetScript("OnMouseDown", function() if f.FixLevels and not InCombatLockdown() then f.FixLevels() end end)
        head:SetScript("OnDragStart", function()
            if CursorHasItem and CursorHasItem() then return end
            f:StartMoving()
        end)
        head:SetScript("OnDragStop", function()
            f:StopMovingOrSizing()
            local left, top = f:GetLeft(), f:GetTop()
            if left and top then
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
                S()[cfg.posKey] = { "TOPLEFT", "BOTTOMLEFT", left, top }
            else
                local p, _, rp, x, y = f:GetPoint()
                S()[cfg.posKey] = { p, rp, x, y }
            end
        end)
        -- LOCAL MODIFICATION: the game frame's title bar above moves the window too, and saves where it went
        f.gcfSavePos = function() local s = head:GetScript("OnDragStop"); if s then s(head) end end
        if not blizz then
            local banner = head:CreateTexture(nil, "BACKGROUND")
            banner:SetAllPoints()
            banner:SetTexture(Skin.MEDIA .. "banner")
            banner:SetTexCoord(0.55, 1, 0.1, 0.9)
            local shade = head:CreateTexture(nil, "BORDER")
            shade:SetAllPoints()
            shade:SetTexture(Skin.WHITE)
            Skin.Gradient(shade, "HORIZONTAL", { 0.06, 0.04, 0.03, 0.85 }, { 0.06, 0.04, 0.03, 0.1 })
        else
            -- a thin gold line under the title, as on the game's own windows
            local rule = head:CreateTexture(nil, "BORDER")
            rule:SetPoint("BOTTOMLEFT", 8, 0); rule:SetPoint("BOTTOMRIGHT", -8, 0)
            rule:SetHeight(1)
            rule:SetColorTexture(0.8, 0.65, 0.25, 0.6)
        end
        local logo = head:CreateTexture(nil, "ARTWORK")
        logo:SetSize(blizz and 30 or 34, blizz and 30 or 34)
        logo:SetPoint("LEFT", 8, 0)
        if blizz then
            logo:SetTexture(cfg.bank and "Interface\\Icons\\INV_Misc_Bag_10_Blue" or "Interface\\Icons\\INV_Misc_Bag_08")
            if logo.SetTexCoord then logo:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
        else
            logo:SetTexture(cfg.bank and Skin.ICON.ledger or "Interface\\AddOns\\SteamwheedleMarket\\Media\\icon")
        end
        local title = head:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 8, -2)
        title:SetText(ns.Tr(cfg.title))
        if blizz then title:SetTextColor(1, 0.82, 0) else title:SetTextColor(1, 0.95, 0.84) end
        f.sub = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
        local close = CreateFrame("Button", nil, head, "UIPanelCloseButton")
        close:SetPoint("RIGHT", -2, 0)
        close:SetScript("OnClick", function() if cfg.onClose then cfg.onClose() else win:Hide() end end)
        -- LOCAL MODIFICATION: back to the game's own bags and bank with one click
        f.vanilla = W.Button(head, 84, "Vanilla UI", function() BW.UseVanilla(true) end,
            "Vanilla UI", "Switch to the game's own bags and bank. They get a \"Steamwheedle UI\" button that switches back. /swm vanilla does the same.")
        f.vanilla:SetPoint("RIGHT", close, "LEFT", -2, 0)
        f.search = W.EditBox(f, 104, ns.Tr("Search: name, sell, hold..."), function() win:Refresh() end)
        f.search:SetPoint("TOPLEFT", 12, -56)
        -- in Sections: one button steps through the three groupings
        f.catBy = W.Button(f, 110, "", function()
            local st = S()
            if st.view ~= "category" then st.view, st.catBy = "category", "kind"
            elseif st.catBy ~= "profession" then st.catBy = "profession"
            else st.view = "auction" end
            BW.RefreshAll()
        end, ns.Tr("Sections"), ns.Tr("Click to switch: Auction view (what to do with each item and what it's worth), By kind (the game's item types: Herb, Cloth, Potion...) or By profession (which of your professions uses it)."))
        f.catBy:SetPoint("LEFT", f.search, "RIGHT", 6, 0)
        -- Bags (plain, like Bagnon) or Sections (Auction / Category views)
        f.modeS = W.Button(f, 74, ns.Tr("Sections"), function() S().mode = "sections"; BW.RefreshAll() end,
            ns.Tr("Sections"), ns.Tr("Groups your items: Auction view by what to do with them, Category view by what they are."))
        f.modeB = W.Button(f, 54, ns.Tr("Bags"), function() S().mode = "bags"; BW.RefreshAll() end,
            ns.Tr("Bags"), ns.Tr("Every slot in its real place, like the game's bags or Bagnon, with badges on what to sell, hold or craft."))
        f.modeS:SetPoint("TOPRIGHT", -12, -54)
        f.modeB:SetPoint("RIGHT", f.modeS, "LEFT", -4, 0)

        local sf = CreateFrame("ScrollFrame", nil, f)
        self.sf = sf
        sf:SetPoint("TOPLEFT", 14, -84)
        sf:SetPoint("BOTTOMRIGHT", -14, 40)
        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(sfr, d)
            local max = math.max(0, (win.content:GetHeight() or 0) - (sfr:GetHeight() or 0))
            sfr:SetVerticalScroll(math.max(0, math.min(max, sfr:GetVerticalScroll() - d * 40)))
            win:ClickableOnlyInView()
        end)
        self.content = CreateFrame("Frame", nil, sf)
        self.content:SetSize(400, 10)
        sf:SetScrollChild(self.content)
    if sf.SetClipsChildren then sf:SetClipsChildren(true) end

        -- the bar and buttons sit above the item buttons, so a click on them never lands on an item
        local top = (f:GetFrameLevel() or 1) + 40
        -- re-applied on every refresh, since bringing the window to the front changes levels
        -- (LOCAL MODIFICATION: the slots and the scroll area too, see win:Layer)
        f.gcfBar = { head = head, search = f.search, catBy = f.catBy, modeB = f.modeB, modeS = f.modeS }
        f.gcfBarTop = { close = close, vanilla = f.vanilla }
        function f.FixLevels() win:Layer() end
        for _, w in pairs(f.gcfBar) do w:SetFrameLevel(top) end

        -- drag the corner to zoom the slots. Our own drag, not the game's: it stops exactly at
        -- the smallest and biggest sizes and only rescales while you drag (no layout work)
        local grip = CreateFrame("Button", nil, f)
        f.grip = grip
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -3, 3)
        grip:SetFrameLevel(top)
        f.gcfBar.grip = grip
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        grip:SetScript("OnMouseDown", function(g)
            if InCombatLockdown() or not win.fit then return end
            local scale = f:GetEffectiveScale() or 1
            local startX = (GetCursorPosition()) / scale
            local startW = f:GetWidth() or 0
            local natural = win.fit.natural
            local lastX
            g:SetScript("OnUpdate", function()
                local x = (GetCursorPosition()) / scale
                if x == lastX then return end
                lastX = x
                win:Fit((startW + (x - startX) - 36) / natural)
            end)
        end)
        grip:SetScript("OnMouseUp", function(g)
            g:SetScript("OnUpdate", nil)
            if not win.fit then return end
            S()[cfg.sizeKey] = { math.floor(f:GetWidth() + 0.5) }
            win:Refresh()
        end)
        grip:SetScript("OnHide", function(g) g:SetScript("OnUpdate", nil) end)
        W.Tip(grip, ns.Tr("Resize"), ns.Tr("Drag left or right to make the slots bigger or smaller. The window always fits exactly what's in it. Settings > Bags > Bag window columns goes back to the normal size."))

        f.free = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.free:SetPoint("BOTTOMLEFT", 14, 14)
        f.cleanup = W.Button(f, 90, ns.Tr("Clean up"), function()
            BW.Cleanup(cfg.bags())
        end, ns.Tr("Clean up"), ns.Tr("Joins part stacks of the same item (20 + 15 + 5 becomes one 40), then packs everything together by kind with the empty slots at the end. Takes a few seconds; not in combat."))
        f.cleanup:SetPoint("BOTTOMRIGHT", -22, 10)
        f.cleanup:SetFrameLevel(top)
        f.gcfBar.cleanup = f.cleanup
        if not cfg.bank then
            f.depositReagents = W.Button(f, 210, ns.Tr("Move all reagents into bank"), function()
                if not BW.atBank or InCombatLockdown() or CursorHasItem() then return end
                for _, bag in ipairs(cfg.bags()) do
                    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                        local item = C_Container.GetContainerItemInfo(bag, slot)
                        if item and item.itemID and not item.isLocked and ns.BagData.IsReagent(item.itemID) then
                            C_Container.UseContainerItem(bag, slot)
                        end
                    end
                end
            end, ns.Tr("Move all reagents into bank"), ns.Tr("Deposits reagents, trade goods and gems into your personal bank as space permits."))
            f.depositReagents:SetPoint("BOTTOM", 0, 36)
            f.depositReagents:SetFrameLevel(top)
            f.depositReagents:Hide()
            f.gcfBar.depositReagents = f.depositReagents
            f.sellJunk = W.Button(f, 90, ns.Tr("Sell junk"), function() if ns.Actions and ns.Actions.SellJunk then ns.Actions.SellJunk() end end,
                ns.Tr("Sell only gray items after confirmation. Locked and kept items are skipped."))
            f.sellJunk:SetPoint("RIGHT", f.cleanup, "LEFT", -4, 0)
            f.sellJunk:SetFrameLevel(top)
            f.gcfBar.sellJunk = f.sellJunk
        end

        -- LOCAL MODIFICATION: a few times a second while the window is open, put anything the
        -- game has re-levelled back where it belongs (cheap: it only reads unless something moved)
        local since = 0
        f:SetScript("OnUpdate", function(_, dt)
            since = since + (dt or 0)
            if since < 0.5 then return end
            since = 0
            win:Layer()
        end)
        f:SetScript("OnShow", function() win:Refresh() end)
        -- Like the game's bags: once you have seen the window, nothing in it is new.
        f:SetScript("OnHide", function()
            if not (C_NewItems and C_NewItems.RemoveNewItem) then return end
            for bag, slots in pairs(win.buttons) do
                for slot in pairs(slots) do pcall(C_NewItems.RemoveNewItem, bag, slot) end
            end
        end)
        f:Hide()
    end

    -- In combat the game may not let a window holding item buttons open or close (it counts as
    -- protected then). Rather than try and be stopped, it happens as soon as combat ends.
    local function Locked(frame)
        return InCombatLockdown() and (next(win.buttons) == nil or (frame.IsProtected and frame:IsProtected()))
    end
    function win:Show()
        if InCombatLockdown() then return end -- native bags own combat visibility
        self:Create()
        if self.frame:IsShown() then return end
        if Locked(self.frame) then
            if not self.toldCombat then ns.Print(ns.Tr("Your bags open as soon as combat ends.")) end
            self.toldCombat = true
            self.afterCombat = "show"
            return
        end
        self.frame:Show()
    end
    function win:Hide()
        if InCombatLockdown() then return end
        if not (self.frame and self.frame:IsShown()) then self.afterCombat = nil; return end
        if Locked(self.frame) then self.afterCombat = "hide"; return end
        self.frame:Hide()
    end
    function win:Toggle()
        if InCombatLockdown() then return end
        self:Create()
        if self.frame:IsShown() then self:Hide() else self:Show() end
    end
    function win:IsShown() return self.frame and self.frame:IsShown() end
    return win
end

---------------------------------------------------------------------------
-- Joining part stacks: one move at a time, waiting for the game to finish each
---------------------------------------------------------------------------
-- Keep restricted bags separate even when the reagent slot reports family zero.
-- On older clients slot 5 can be a bank bag, so only infer it for backpack lists.
local function CleanupGroups(bags)
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if not reagent then
        for _, bag in ipairs(bags) do
            if bag == 0 then reagent = (NUM_BAG_SLOTS or 4) + 1; break end
        end
    end
    local groups = {}
    for _, bag in ipairs(bags) do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        groups[bag] = (bag == reagent or (bag ~= 0 and family ~= 0)) and ("bag" .. bag) or "general"
    end
    return groups
end

local combining
local function MaxStack(id)
    local m = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
    if not m then m = select(8, C_Item.GetItemInfo(id)) end
    return m or 1
end
local function NextMove(bags, tried, groups)
    local parts = {}
    for _, bag in ipairs(bags) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                if info.isLocked then return "wait" end
                local max = MaxStack(info.itemID)
                if max > 1 and (info.stackCount or 1) < max then
                    local key = groups[bag] .. ":" .. info.itemID .. (info.isBound and ":b" or "")
                    parts[key] = parts[key] or {}
                    table.insert(parts[key], { bag = bag, slot = slot, n = info.stackCount or 1, max = max })
                end
            end
        end
    end
    for key, list in pairs(parts) do
        if #list >= 2 then
            table.sort(list, function(a, b) return a.n > b.n end)
            local dst, src = list[1], list[#list]
            local pair = src.bag .. ":" .. src.slot .. ">" .. dst.bag .. ":" .. dst.slot
            if not tried[pair] then
                tried[pair] = true
                return { src = src, dst = dst, full = src.n + dst.n <= dst.max }
            end
        end
    end
end
-- Clean up, part 2: pack everything together in Category order with the empty slots at the end.
-- The game's own sort isn't there on Forever, so this moves items itself: one swap at a time,
-- waiting for the game to finish each move. Special bags (herb, enchanting, soul...) are sorted
-- on their own so nothing ends up in a bag that can't hold it.
local sorting
function BW.SortBags(bags, done)
    if sorting or InCombatLockdown() then return end
    -- bags grouped by what they can hold
    local families, order, groups = {}, {}, CleanupGroups(bags)
    for _, bag in ipairs(bags) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        if n > 0 then
            local fam = groups[bag]
            if not families[fam] then families[fam] = {}; order[#order + 1] = fam end
            for slot = 1, n do families[fam][#families[fam] + 1] = { bag = bag, slot = slot } end
        end
    end
    local function ItemAt(p)
        local info = C_Container.GetContainerItemInfo(p.bag, p.slot)
        return info and info.itemID and info or nil
    end
    -- the order each family should end up in, worked out once
    local plans = {}
    for _, fam in ipairs(order) do
        local list = {}
        for _, p in ipairs(families[fam]) do
            local info = ItemAt(p)
            if info then
                local name, _, quality, _, _, _, _, _, _, _, _, classID, subID = C_Item.GetItemInfo(info.itemID)
                list[#list + 1] = { id = info.itemID, count = info.stackCount or 1, name = name or "", quality = info.quality or quality,
                                    classID = classID, subID = subID }
            end
        end
        table.sort(list, ns.BagData.SortLess)
        plans[#plans + 1] = { slots = families[fam], want = list }
    end
    local moves, steps = 0, 0
    local function Busy()
        for _, plan in ipairs(plans) do
            for _, p in ipairs(plan.slots) do
                local info = C_Container.GetContainerItemInfo(p.bag, p.slot)
                if info and info.isLocked then return true end
            end
        end
        return false
    end
    -- the next swap: the first slot not holding what it should, filled from further along
    local function NextSwap()
        for _, plan in ipairs(plans) do
            for i, want in ipairs(plan.want) do
                local here = ItemAt(plan.slots[i])
                if not here or here.itemID ~= want.id then
                    for j = i + 1, #plan.slots do
                        local there = ItemAt(plan.slots[j])
                        if there and there.itemID == want.id then return plan.slots[j], plan.slots[i] end
                    end
                end
            end
        end
    end
    local pending, expected, waits
    local function Finish(blocked)
        if sorting then sorting:Cancel() end
        sorting = nil
        if CursorHasItem and CursorHasItem() then ClearCursor() end
        if done then done(moves, blocked) end
    end
    sorting = C_Timer.NewTicker(0.05, function()
        steps = steps + 1
        if InCombatLockdown() or steps > 2000 or (CursorHasItem and CursorHasItem()) then return Finish() end
        if Busy() then return end
        -- Give the server time to confirm a swap. Never replay a rejected move.
        if pending then
            local item = ItemAt(pending)
            if not item or item.itemID ~= expected then
                waits = waits + 1
                if waits >= 20 then return Finish(true) end
                return
            end
            pending = nil
            moves = moves + 1
        end
        local src, dst = NextSwap()
        if not src then return Finish() end
        pending, expected, waits = dst, ItemAt(src).itemID, 0
        ClearCursor()
        C_Container.PickupContainerItem(src.bag, src.slot)
        C_Container.PickupContainerItem(dst.bag, dst.slot)
        -- a swap leaves nothing on the cursor; if something is left, put it back where it came from
        if CursorHasItem and CursorHasItem() then C_Container.PickupContainerItem(src.bag, src.slot) end
    end)
end

function BW.CombineStacks(bags, done)
    if combining or sorting or InCombatLockdown() then return end
    local groups = CleanupGroups(bags)
    local moves, freed, steps, tried = 0, 0, 0, {}
    combining = C_Timer.NewTicker(0.2, function()
        steps = steps + 1
        if InCombatLockdown() or steps > 300 or (CursorHasItem and CursorHasItem()) then
            combining:Cancel(); combining = nil
            if CursorHasItem and CursorHasItem() then ClearCursor() end
            if done then done(moves, freed) end
            return
        end
        local m = NextMove(bags, tried, groups)
        if m == "wait" then return end
        if not m then
            combining:Cancel(); combining = nil
            if done then done(moves, freed) end
            return
        end
        ClearCursor()
        C_Container.PickupContainerItem(m.src.bag, m.src.slot)
        C_Container.PickupContainerItem(m.dst.bag, m.dst.slot)
        -- anything that didn't fit goes back where it came from
        if CursorHasItem and CursorHasItem() then C_Container.PickupContainerItem(m.src.bag, m.src.slot) end
        moves = moves + 1
        if m.full then freed = freed + 1 end
    end)
end

local bagsWin = NewWin({ name = "GoldCraftForeverBags", title = "Bags", posKey = "point", sizeKey = "size",
    defaultPoint = { "BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 120 }, bags = function() return ns.BagData.BagList() end })

-- the bank window: only while you're at a banker; closing it closes the bank
local function CloseBank()
    if C_Bank and C_Bank.CloseBankFrame then C_Bank.CloseBankFrame() elseif type(CloseBankFrame) == "function" then CloseBankFrame() end
end
local bankWin = NewWin({ name = "GoldCraftForeverBank", title = "Bank", posKey = "bankPoint", sizeKey = "bankSize", bank = true, onClose = CloseBank,
    defaultPoint = { "TOPLEFT", UIParent, "TOPLEFT", 40, -120 }, bags = function() return ns.BagData.BankList() end })
BW.bags, BW.bank = bagsWin, bankWin

function BW.Show() bagsWin:Show() end
function BW.Hide() bagsWin:Hide() end
function BW.Toggle() bagsWin:Toggle() end
function BW.IsShown() return bagsWin:IsShown() end
function BW:Refresh() bagsWin:Refresh() end
function BW.RefreshAll()
    if bagsWin:IsShown() then bagsWin:Refresh() end
    if bankWin:IsShown() then bankWin:Refresh() end
end

-- the game's bank window is kept invisible (not closed: closing it would close the bank) while ours shows
local concealed
local function ConcealBankFrame()
    local bf = _G.BankFrame
    if not bf then return end
    if concealed then
        -- LOCAL MODIFICATION: a restore still waiting for combat to end: just hide it again
        if concealed.restoreLater then concealed.restoreLater = nil; bf:SetAlpha(0) end
        return
    end
    concealed = { points = {} }
    for i = 1, (bf.GetNumPoints and bf:GetNumPoints() or 0) do concealed.points[i] = { bf:GetPoint(i) } end
    bf:SetAlpha(0)
    if not InCombatLockdown() then
        bf:EnableMouse(false)
        bf:ClearAllPoints()
        bf:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 4000, -4000)
    else
        -- LOCAL MODIFICATION: in combat the invisible frame used to stay where it was, still taking
        -- the mouse, over whatever sat there. Finish moving it away as soon as combat ends.
        concealed.later = true
    end
end
local function FinishConceal()
    local bf = _G.BankFrame
    if not (bf and concealed and concealed.later) or InCombatLockdown() then return end
    concealed.later = nil
    bf:EnableMouse(false)
    bf:ClearAllPoints()
    bf:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 4000, -4000)
end
local function RestoreBankFrame()
    local bf = _G.BankFrame
    if not bf or not concealed then return end
    bf:SetAlpha(1)
    -- LOCAL MODIFICATION: in combat, finish putting it back after combat (it used to stay off-screen)
    if InCombatLockdown() then concealed.later = nil; concealed.restoreLater = true; return end
    bf:EnableMouse(true)
    bf:ClearAllPoints()
    if #concealed.points > 0 then for _, p in ipairs(concealed.points) do bf:SetPoint(unpack(p)) end
    else bf:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116) end
    concealed = nil
end
local function FinishRestore()
    if concealed and concealed.restoreLater and not InCombatLockdown() then RestoreBankFrame() end
end
-- LOCAL MODIFICATION: "Vanilla UI" (the button on both windows): the game's own bags and bank
-- instead of ours, until "Steamwheedle UI" on them switches back. Kept across logins.
local function Vanilla() return S().vanilla == true end
BW.IsVanilla = Vanilla

function BW.BankOpened()
    if not (BW.installed and BW.Enabled()) or Vanilla() then return end
    if BW.atBank then return end -- the same visit announced twice (old and new events)
    BW.atBank = true
    BW.holdUntil = GetTime() + 0.75
    ConcealBankFrame()
    BW.bagsByBank = not bagsWin:IsShown()
    bankWin:Show()
    bagsWin:Show()
    bagsWin:Refresh()
end
function BW.BankClosed()
    local wasAtBank = BW.atBank
    BW.atBank = nil
    if wasAtBank then bagsWin:Refresh() end
    -- LOCAL MODIFICATION: if our bank window never got to open (bank opened in combat), the game's
    -- bank frame was still left invisible; put it back whenever the visit ends.
    if not bankWin:IsShown() then
        if bankWin.afterCombat == "show" then bankWin.afterCombat = nil end
        RestoreBankFrame()
        return
    end
    bankWin:Hide()
    RestoreBankFrame()
    -- your bags close with the bank, unless they were open before it
    if BW.bagsByBank then bagsWin:Hide() end
    BW.bagsByBank = nil
end

---------------------------------------------------------------------------
-- Taking over from the game's bags (only when enabled)
---------------------------------------------------------------------------
local original = ContainerFrameContainer or UIParent

local function Ours(bag)
    for _, b in ipairs(ns.BagData.BagList()) do if b == bag then return true end end
    return false
end
local parkLater = false
-- LOCAL MODIFICATION: where each of the game's bag frames came from, so handing it back (Vanilla
-- UI) puts it under the right parent: the combined bag lives under UIParent, the single bags don't
local cameFrom = setmetatable({}, { __mode = "k" })
local function Park(f, bag)
    if not (f and f.GetParent) then return end
    if InCombatLockdown() then parkLater = true; return end
    if Ours(bag) and not Vanilla() then
        if f:GetParent() ~= parked then
            cameFrom[f] = f:GetParent()
            f:SetParent(parked)
        end
    elseif f:GetParent() == parked then
        f:SetParent(cameFrom[f] or (f == ContainerFrameCombinedBags and UIParent) or original)
    end
end
local function ParkAll()
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local f = _G["ContainerFrame" .. i]
        if f and f.GetID then Park(f, f:GetID()) end
    end
    if ContainerFrameCombinedBags and ContainerFrameCombinedBags.GetID then Park(ContainerFrameCombinedBags, ContainerFrameCombinedBags:GetID()) end
end

-- One key press or one vendor can run several of the game's bag functions in a row, and they call
-- each other: B runs ToggleAllBags, which runs OpenAllBags or CloseAllBags; OpenAllBags runs
-- OpenBackpack, which runs ToggleBackpack when the game thinks its backpack is closed (and it
-- always is, since our window replaces it). So we note every call in the frame and act once:
--   ToggleAllBags (your bag key)             -> toggle
--   any Open* (vendors, mail, bank, the bar) -> open (a ToggleBackpack inside it doesn't count)
--   ToggleBackpack / ToggleBag on their own  -> toggle (the backpack button, bag slots)
--   CloseAllBags / CloseBackpack             -> close
-- We never call the game's bag functions ourselves (CloseAllBags and the like): when an addon
-- runs them, the game counts what they change as the addon's, and then blocks using items from
-- the bags ("blocked an action only Blizzard can do", e.g. learning a recipe). Deciding from the
-- calls above works whatever the game thinks of its own hidden bags.
local calls = nil
BW.holdUntil = 0 -- right after a vendor, mailbox, bank or auction house opens the bags
local function Decide(c)
    if c.toggleAll then return "toggle" end
    if c.open then return "open" end
    if c.toggle then return "toggle" end
    if c.close then return "close" end
end
BW.Decide = Decide
local function Request(what)
    if Vanilla() or InCombatLockdown() then return end -- native bag controls stay in charge
    if calls then calls[what] = true; return end
    calls = { [what] = true }
    C_Timer.After(0, function()
        local w = Decide(calls)
        calls = nil
        if Vanilla() or InCombatLockdown() then return end -- combat may have started during this deferred call
        -- a vendor or the like just opened the bags: the game's own clean-up calls that follow
        -- (a close, or a toggle) must not shut them again
        if (w == "close" or w == "toggle") and GetTime() < BW.holdUntil and BW.IsShown() then w = nil end
        -- the auction house opening the bags while the sell panel shows them: not needed
        if w == "open" and GetTime() < (BW.skipOpenUntil or 0) then w = nil end
        ns.SafeCall("bags", function()
            if w == "toggle" then BW.Toggle() elseif w == "open" then BW.Show() elseif w == "close" then BW.Hide() end
        end)
    end)
end
BW.Request = Request

---------------------------------------------------------------------------
-- LOCAL MODIFICATION: Vanilla UI. The game's bags and bank instead of ours, and back.
--   Nothing of the game's is called or hooked for this: its bag frames are handed back to their
--   own parent (they were only parked under a hidden one), its bank frame is put back where it
--   was, and our hooks stand down while it's on. The "Steamwheedle UI" buttons are our own
--   frames, placed beside the game's by a light timer.
---------------------------------------------------------------------------
local function GameBagFrames()
    local t = {}
    if ContainerFrameCombinedBags then t[#t + 1] = ContainerFrameCombinedBags end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
        local f = _G["ContainerFrame" .. i]
        if f then t[#t + 1] = f end
    end
    return t
end
local function AnyGameBagOpen()
    for _, f in ipairs(GameBagFrames()) do if f:IsShown() then return true end end
    return false
end

local backBags, backBank, backTicker
local function BackButton()
    local b = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
    b:SetSize(124, 22)
    b:SetText("Steamwheedle UI")
    b:SetFrameStrata("HIGH")
    b:SetScript("OnClick", ns.Safe("bag ui", function() BW.UseVanilla(false) end))
    W.Tip(b, "Steamwheedle UI", "Back to the Steamwheedle bag and bank windows. Their \"Vanilla UI\" button brings the game's own back.")
    b:Hide()
    return b
end
local function PlaceBack(b, anchor)
    if not anchor then b:Hide(); return end
    b:ClearAllPoints()
    b:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 2)
    b:Show()
end
function BW.UpdateBackButtons()
    if not (BW.installed and Vanilla()) then
        if backBags then backBags:Hide() end
        if backBank then backBank:Hide() end
        if backTicker then backTicker:Cancel(); backTicker = nil end
        return
    end
    backBags = backBags or BackButton()
    backBank = backBank or BackButton()
    -- above the highest of the game's bag frames on screen (the rightmost, if two are level)
    local anchor, top, right
    for _, f in ipairs(GameBagFrames()) do
        if f:IsVisible() then
            local t, r = f:GetTop() or 0, f:GetRight() or 0
            if not anchor or t > top + 1 or (math.abs(t - top) <= 1 and r > right) then anchor, top, right = f, t, r end
        end
    end
    PlaceBack(backBags, anchor)
    local bf = _G.BankFrame
    PlaceBack(backBank, bf and bf:IsVisible() and bf or nil)
end
function BW.WatchVanilla()
    if backTicker then return end
    backTicker = C_Timer.NewTicker(0.3, function() ns.SafeCall("bag ui buttons", BW.UpdateBackButtons) end)
    BW.UpdateBackButtons()
end

function BW.UseVanilla(on)
    if not BW.installed then
        ns.Print("The Steamwheedle bag window is off (Settings > Bags), so the game's own bags are already in use.")
        return
    end
    if InCombatLockdown() then
        ns.Print("Not in combat: switch between the bag windows once the fight is over.")
        return
    end
    on = on and true or false
    if Vanilla() == on then return end
    if on then
        S().vanilla = true
        if ns.BagBadges then ns.BagBadges.Refresh() end
        BW.atBank, BW.bagsByBank = nil, nil
        bankWin.afterCombat, bagsWin.afterCombat = nil, nil
        if bankWin.frame then bankWin.frame:Hide() end
        if bagsWin.frame then bagsWin.frame:Hide() end
        RestoreBankFrame()
        ParkAll() -- hands the game's bag frames back
        BW.WatchVanilla()
        -- the game's bags were opened along with ours, so they are usually on screen right away
        if not AnyGameBagOpen() then ns.Print("Vanilla UI: press your bag key to open the game's bags. \"Steamwheedle UI\" on them switches back.") end
    else
        local bagsOpen = AnyGameBagOpen()
        S().vanilla = nil
        if ns.BagBadges then ns.BagBadges.Refresh() end
        ParkAll()
        BW.UpdateBackButtons()
        local bf = _G.BankFrame
        if bf and bf:IsShown() then BW.BankOpened()
        elseif bagsOpen then BW.Show() end
    end
end

-- /swm bagdebug: what is under the mouse, and how the bag windows are layered. For when a slot
-- doesn't react: point at it, type the command, and the lines say what took the mouse instead.
function BW.Debug()
    local function Describe(fr)
        if type(fr) ~= "table" or type(fr.GetObjectType) ~= "function" then return tostring(fr) end
        local okN, name = pcall(function() return (fr.GetDebugName and fr:GetDebugName()) or (fr.GetName and fr:GetName()) end)
        local okI, info = pcall(function()
            return string.format("%s, %s %s, mouse %s, shown %s", fr:GetObjectType(),
                tostring(fr.GetFrameStrata and fr:GetFrameStrata()), tostring(fr.GetFrameLevel and fr:GetFrameLevel()),
                tostring(fr.IsMouseEnabled and fr:IsMouseEnabled()), tostring(fr.IsVisible and fr:IsVisible()))
        end)
        return tostring(okN and name or "?") .. " [" .. tostring(okI and info or "?") .. "]"
    end
    local foci
    if type(GetMouseFoci) == "function" then foci = GetMouseFoci()
    elseif type(GetMouseFocus) == "function" then foci = { GetMouseFocus() } end
    foci = type(foci) == "table" and foci or {}
    ns.Print("Bag check. Under the mouse:")
    if #foci == 0 then print("   nothing (the game world)") end
    for i, fr in ipairs(foci) do print("   " .. i .. ". " .. Describe(fr)) end
    print("   bag window installed: " .. tostring(BW.installed) .. ", Vanilla UI: " .. tostring(Vanilla()) .. ", in combat: " .. tostring(InCombatLockdown()))
    for _, w in ipairs({ bagsWin, bankWin }) do
        local f = w.frame
        if f and f:IsShown() then
            local shown, mouse, lo, hi = 0, 0, nil, nil
            for _, list in pairs(w.buttons) do
                for _, b in pairs(list) do
                    if b:IsShown() then
                        shown = shown + 1
                        if b:IsMouseEnabled() then mouse = mouse + 1 end
                        local l = b:GetFrameLevel()
                        lo, hi = math.min(lo or l, l), math.max(hi or l, l)
                    end
                end
            end
            print(string.format("   %s: window %s level %d, scroll area %d, slots shown %d (taking the mouse: %d) at levels %s to %s, bar at %s",
                w.cfg.title, tostring(f:GetFrameStrata()), f:GetFrameLevel(), w.sf and w.sf:GetFrameLevel() or -1, shown, mouse,
                tostring(lo), tostring(hi), tostring(f.gcfBar and f.gcfBar.head and f.gcfBar.head:GetFrameLevel())))
        end
    end
end

function BW.Install()
    if ns.Gamepad and ns.Gamepad.Enabled() then return end
    if BW.installed or not BW.Enabled() then return end
    if not InitCombatBagParents() then BW.installPending = true; return end
    BW.installPending = nil
    BW.installed = true
    -- LOCAL MODIFICATION: two bag replacements at once stack their windows and fight over the
    -- bag keys and the bank, so say so if the setting forces ours on next to another one
    local other = BW.OtherBagAddon()
    if other then
        ns.Print(string.format("|cffff8800GoldCraftForever bags are on, and so is %s. Two bag windows will overlap and block each other's slots: turn one off (Settings > Bags > Use GoldCraftForever bags).|r", other))
    end
    local function Hook(name, fn) if type(_G[name]) == "function" then hooksecurefunc(name, fn) end end
    Hook("ContainerFrame_GenerateFrame", function(f, _, id) Park(f, id) end)
    Hook("UpdateContainerFrameAnchors", ParkAll)
    Hook("ToggleAllBags", function() Request("toggleAll") end)
    Hook("ToggleBackpack", function() Request("toggle") end)
    Hook("ToggleBag", function(id) if Ours(id) then Request("toggle") end end)
    -- a vendor, mailbox or the like closing passes itself: "close the bags if I opened them".
    -- We handle that ourselves (below), so bags you opened yourself stay open.
    Hook("CloseAllBags", function(frame) if not frame then Request("close") end end)
    Hook("CloseBackpack", function() Request("close") end)
    -- vendors, the bank, mail and the like open your bags with these
    Hook("OpenAllBags", function() Request("open") end)
    Hook("OpenBackpack", function() Request("open") end)
    Hook("OpenBag", function(id) if Ours(id) then Request("open") end end)
    ParkAll()
    if Vanilla() then BW.WatchVanilla() end -- LOCAL MODIFICATION: you left it on the game's bags
    -- vendors, mail, trade, the auction house and the bank open the bags for you
    -- they close again with it, unless they were already open
    local auto, depth = false, 0
    local function AutoShow(atAH)
        if Vanilla() or InCombatLockdown() then return end
        BW.holdUntil = GetTime() + 0.75
        depth = depth + 1
        if depth > 1 then return end -- the same visit announced twice (old and new events)
        -- at the auction house the sell panel already lists your bags (Settings > Selling)
        if atAH == true and ns.db.settings.sellPanel ~= false then
            BW.skipOpenUntil = GetTime() + 0.75
            auto = false
            return
        end
        if not BW.IsShown() then BW.Show(); auto = true else auto = false end
    end
    local function AutoHide()
        if depth == 0 then return end
        depth = 0
        BW.holdUntil = 0
        if auto then BW.Hide() end
        auto = false
    end
    for _, ev in ipairs({ "MERCHANT_SHOW", "MAIL_SHOW", "TRADE_SHOW" }) do ns.On(ev, function() AutoShow() end) end
    ns.On("AUCTION_HOUSE_SHOW", function() AutoShow(true) end)
    for _, ev in ipairs({ "MERCHANT_CLOSED", "MAIL_CLOSED", "TRADE_CLOSED", "AUCTION_HOUSE_CLOSED" }) do ns.On(ev, AutoHide) end
    -- newer clients announce vendors, mailboxes and the auction house this way instead
    local PITs = Enum and Enum.PlayerInteractionType
    if PITs then
        local kinds = {}
        for _, k in ipairs({ "Merchant", "MailInfo", "Auctioneer", "TradePartner" }) do if PITs[k] then kinds[PITs[k]] = true end end
        ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if kinds[kind] then AutoShow(kind == PITs.Auctioneer) end end)
        ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if kinds[kind] then AutoHide() end end)
    end
    -- the bank: our bank window (and bags) instead of the game's
    ns.On("BANKFRAME_OPENED", function() ns.SafeCall("bank", BW.BankOpened) end)
    ns.On("BANKFRAME_CLOSED", function() ns.SafeCall("bank", BW.BankClosed) end)
    local PIT = Enum and Enum.PlayerInteractionType
    if PIT and PIT.Banker then
        ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind) if kind == PIT.Banker then ns.SafeCall("bank", BW.BankOpened) end end)
        ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(kind) if kind == PIT.Banker then ns.SafeCall("bank", BW.BankClosed) end end)
    end
end

---------------------------------------------------------------------------
-- Keeping it up to date
---------------------------------------------------------------------------
local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.15, function()
        refreshQueued = false
        ns.SafeCall("bags refresh", BW.RefreshAll)
    end)
end
ns.On("BAG_UPDATE_DELAYED", QueueRefresh)
-- cooldowns only touch the sweeps, never the layout
ns.On("BAG_UPDATE_COOLDOWN", function()
    for _, w in ipairs({ bagsWin, bankWin }) do
        if w and w.frame and w.frame:IsShown() then ns.SafeCall("bag cooldowns", function() w:UpdateCooldowns() end) end
    end
end)
-- LOCAL MODIFICATION (2026-12-05): a transmute changes the Philosopher's Stone's sweep
ns.Listen("COOLDOWNS_UPDATED", function()
    for _, w in ipairs({ bagsWin, bankWin }) do
        if w and w.frame and w.frame:IsShown() then ns.SafeCall("bag cooldowns", function() w:UpdateCooldowns() end) end
    end
end)
ns.On("ITEM_LOCK_CHANGED", QueueRefresh)
ns.On("PLAYER_MONEY", QueueRefresh)
ns.On("MERCHANT_SHOW", QueueRefresh)
ns.On("MERCHANT_CLOSED", QueueRefresh)
ns.Listen("PRICES_UPDATED", QueueRefresh)
ns.Listen("RECIPES_UPDATED", QueueRefresh)
ns.Listen("LOCKS_UPDATED", QueueRefresh)
ns.Listen("SETTINGS_CHANGED", QueueRefresh)
ns.On("PLAYERBANKSLOTS_CHANGED", QueueRefresh)
ns.On("PLAYER_REGEN_DISABLED", function()
    -- Only bookkeeping here: protected visibility is handled by the drivers.
    BW.combatFallback = BW.installed and not Vanilla()
    bagsWin.afterCombat, bankWin.afterCombat = nil, nil
end)
ns.On("PLAYER_REGEN_ENABLED", function()
    if BW.installPending then BW.Install() end
    local syncCombatBags = BW.combatFallback
    BW.combatFallback = nil
    if syncCombatBags and not Vanilla() then
        -- Honor any open/close performed with Blizzard's bag controls in combat.
        if AnyGameBagOpen() then bagsWin:Show() else bagsWin:Hide() end
    end
    if parkLater then parkLater = false; ParkAll() end
    FinishConceal(); FinishRestore() -- LOCAL MODIFICATION (see ConcealBankFrame / RestoreBankFrame)
    for _, w in ipairs({ BW.bags, BW.bank }) do
        local todo = w.afterCombat
        w.afterCombat, w.toldCombat = nil, nil
        if todo == "show" then w:Show() elseif todo == "hide" then w:Hide() end
        if w.pending then QueueRefresh() end
    end
end)

table.insert(ns.onLoad, function()
    -- the take-over waits a moment so the game's bag frames exist
    C_Timer.After(1, function() ns.SafeCall("bags install", BW.Install) end)
end)
