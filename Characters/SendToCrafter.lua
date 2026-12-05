-- GoldCraftForever: send to your crafter. At a mailbox, if recipes in your crafting queue are
-- known only by another of your characters, a small panel by the mail window offers to fill a
-- mail to that character with the materials you're carrying that they still need. You check it
-- and press Send. Whole stacks are attached (up to the 12 attachment slots).
local _, ns = ...
local W = ns.Widgets

local SC = {}
ns.SendToCrafter = SC

local MAX_ATTACH = ATTACHMENTS_MAX_SEND or 12

local function SameRegion(key)
    local suffix = "-" .. ns.Region()
    return key:sub(-#suffix) == suffix
end

-- { { key, name, items = { { id, n } }, recipes = n } }, newest needs first
function SC.Needs()
    local me = ns.CharKey()
    local myFaction = ns.MyFaction()
    local myKnown = ns.db.known[me] or {}
    local per = {}
    for _, q in ipairs(ns.db.queue or {}) do
        if not myKnown[q.id] then
            -- the first of your characters (same faction first) that knows it
            local pick
            for key, set in pairs(ns.db.known) do
                if key ~= me and set[q.id] and SameRegion(key) then
                    local inv = ns.db.inventory[key]
                    local sameFaction = inv and inv.faction == myFaction
                    if not pick or (sameFaction and not pick.same) then pick = { key = key, same = sameFaction } end
                end
            end
            local e = pick and ns.Profit.Recipe(q.id)
            if e then
                local c = per[pick.key] or { key = pick.key, need = {}, recipes = 0 }
                per[pick.key] = c
                c.recipes = c.recipes + 1
                for _, line in ipairs(e.lines) do
                    local id = line.m and line.m.itemID
                    if id then c.need[id] = (c.need[id] or 0) + line.qty * q.n end
                end
            end
        end
    end
    local out = {}
    for key, c in pairs(per) do
        local inv = ns.db.inventory[key] or {}
        local items = {}
        for id, n in pairs(c.need) do
            local theirs = (inv.bags and inv.bags[id] or 0) + (inv.bank and inv.bank[id] or 0) + (inv.mail and inv.mail[id] or 0)
            local mine = C_Item.GetItemCount and C_Item.GetItemCount(id, false) or 0
            local send = math.min(n - theirs, mine)
            if send > 0 then items[#items + 1] = { id = id, n = send } end
        end
        table.sort(items, function(a, b) return ns.ItemName(a.id) < ns.ItemName(b.id) end)
        if #items > 0 then
            out[#out + 1] = { key = key, name = inv.name or key:gsub("%-.*", ""), items = items, recipes = c.recipes,
                              otherFaction = inv.faction and myFaction and inv.faction ~= myFaction }
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Fill the game's Send Mail page: recipient, subject and the stacks (you press Send)
function SC.Fill(c)
    if not (SendMailFrame and MailFrame and MailFrame:IsShown()) then return end
    if not SendMailFrame:IsShown() and MailFrameTab2 then pcall(MailFrameTab2.Click, MailFrameTab2) end
    pcall(function()
        SendMailNameEditBox:SetText(c.name)
        if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(ns.Tr("Crafting materials")) end
    end)
    local slot = 1
    local function NextFree()
        while slot <= MAX_ATTACH and HasSendMailItem and HasSendMailItem(slot) do slot = slot + 1 end
        return slot <= MAX_ATTACH and slot or nil
    end
    local attached, left = 0, false
    for _, it in ipairs(c.items) do
        local want = it.n
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            for s = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                if want <= 0 then break end
                local info = C_Container.GetContainerItemInfo(bag, s)
                if info and info.itemID == it.id and not info.isLocked then
                    local free = NextFree()
                    if not free then left = true; break end
                    C_Container.PickupContainerItem(bag, s)
                    ClickSendMailItemButton(free)
                    if CursorHasItem and CursorHasItem() then ClearCursor() end
                    want = want - (info.stackCount or 1)
                    attached = attached + 1
                end
            end
        end
    end
    ns.Print(string.format(ns.Tr("Mail to %s filled with %d stacks of crafting materials: check it and press Send."), c.name, attached)
        .. (left and ns.Tr(" (More didn't fit: send this one, then fill another.)") or ""))
end

---------------------------------------------------------------------------
-- The panel by the mail window
---------------------------------------------------------------------------
local panel
local function Build()
    panel = CreateFrame("Frame", "GoldCraftForeverSendToCrafter", MailFrame, "BackdropTemplate")
    panel:SetSize(230, 60)
    panel:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, -34)
    if panel.SetBackdrop then
        panel:SetBackdrop(W.BACKDROP)
        panel:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
        panel:SetBackdropBorderColor(0.75, 0.62, 0.25, 1)
    end
    panel.title = W.FS(panel, "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 8, -8)
    panel.title:SetText(ns.Tr("Send to your crafter"))
    panel.rows = {}
end

local function Row(i)
    local r = panel.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, panel)
    r:SetSize(214, 44)
    r:SetPoint("TOPLEFT", 8, -26 - (i - 1) * 48)
    r.text = W.FS(r, "GameFontHighlightSmall")
    r.text:SetPoint("TOPLEFT", 0, 0)
    r.text:SetPoint("RIGHT", 0, 0)
    r.btn = W.Button(r, 150, "", function(b) if b.c then SC.Fill(b.c) end end)
    r.btn:SetPoint("BOTTOMLEFT", 0, 0)
    r.btn:SetScript("OnEnter", function(b)
        if not b.c then return end
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:AddLine(string.format(ns.Tr("For %s's crafting queue"), b.c.name))
        for _, it in ipairs(b.c.items) do GameTooltip:AddDoubleLine(ns.ItemName(it.id), it.n, 1, 1, 1, 1, 1, 1) end
        if b.c.otherFaction then GameTooltip:AddLine(ns.Tr("Other faction: the mail may not be allowed."), 1, 0.5, 0.2, true) end
        GameTooltip:Show()
    end)
    r.btn:SetScript("OnLeave", GameTooltip_Hide)
    panel.rows[i] = r
    return r
end

function SC.Draw()
    if not (MailFrame and MailFrame:IsShown()) then return end
    local list = SC.Needs()
    if #list == 0 then if panel then panel:Hide() end; return end
    if not panel then Build() end
    for i, c in ipairs(list) do
        local r = Row(i)
        local n = 0
        for _, it in ipairs(c.items) do n = n + it.n end
        r.text:SetText(string.format(ns.Tr("%s needs %d materials you carry"), c.name, n))
        r.btn:SetText(string.format(ns.Tr("Fill mail to %s"), c.name))
        r.btn.c = c
        r:Show()
    end
    for i = #list + 1, #panel.rows do panel.rows[i]:Hide() end
    panel:SetHeight(32 + #list * 48)
    panel:Show()
end

ns.On("MAIL_SHOW", function() C_Timer.After(0.3, function() ns.SafeCall("send to crafter", SC.Draw) end) end)
ns.On("MAIL_SEND_SUCCESS", function() C_Timer.After(0.5, function() ns.SafeCall("send to crafter", SC.Draw) end) end)
ns.On("MAIL_CLOSED", function() if panel then panel:Hide() end end)
