-- Steamwheedle Market: cooldown timers for all your characters
--
-- LOCAL MODIFICATION (personal copy, 2026-12-05; not part of the official GoldCraftForever).
--   A small window with every crafting cooldown (transmutes, Mooncloth, cured hides...) and item
--   cooldown (Salt Shaker) on every character, counting down live, ready ones in green.
--   It tells you in chat (with a sound) when one comes off cooldown, on any character, and lists
--   what's ready when you log in.
--   Where the times come from (Crafting/Cooldowns.lua keeps db.cooldowns):
--     * when you craft one (as before), and from the profession window (as before)
--     * NEW: at login and every few minutes, the game's own spell cooldown of each cooldown recipe
--       this character knows, so it's right without opening the profession window
--     * NEW: item cooldowns (db.itemCooldowns[charKey][itemID] = ready at), read from your bags
--   /swm cd opens or closes it; also in the minimap button's menu and with a click on a cooldown
--   line in mini mode.
local _, ns = ...
local W = ns.Widgets

local CT = {}
ns.CooldownTimers = CT

-- items with their own cooldown that make something to sell
local ITEMS = {
    [15846] = "Salt Shaker",   -- Leatherworking: Refined Salt / Cured Rugged Hide ingredient
}

local function S() return ns.db.settings end
local function Win() S().cdWin = S().cdWin or {}; return S().cdWin end

---------------------------------------------------------------------------
-- Reading cooldowns from the game
---------------------------------------------------------------------------
local function SpellCD(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, id)
        if ok and type(info) == "table" then return info.startTime, info.duration end
    end
    if GetSpellCooldown then
        local ok, start, dur = pcall(GetSpellCooldown, id)
        if ok then return start, dur end
    end
end

local function ItemCD(id)
    local f = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not f then return end
    local ok, start, dur = pcall(f, id)
    if ok then return start, dur end
end

-- the seconds left of a GetTime()-based cooldown, or nil when it's not cooling down
local function LeftOf(start, dur)
    if type(start) ~= "number" or type(dur) ~= "number" or start <= 0 or dur <= 60 then return nil end
    local left = start + dur - GetTime()
    if left > 0 then return left end
end

-- this character's recipe cooldowns, from the spell cooldowns (only ever moves a time later or
-- marks a cooldown it can see: a 0 from the game is not trusted to mean "ready")
function CT.ReadSpells()
    local key = ns.CharKey()
    local known = ns.db.known and ns.db.known[key]
    if not known then return end
    local changed = false
    ns.db.cooldowns[key] = ns.db.cooldowns[key] or {}
    local now = time()
    for id in pairs(known) do
        if ns.Cooldowns.Seconds(id) then
            local left = LeftOf(SpellCD(id))
            if left then
                local at = math.floor(now + left + 0.5)
                local old = ns.db.cooldowns[key][id] or 0
                if math.abs(old - at) > 60 then ns.db.cooldowns[key][id] = at; changed = true end
            end
        end
    end
    if changed then ns.Fire("COOLDOWNS_UPDATED") end
end

function CT.ReadItems()
    local key = ns.CharKey()
    ns.db.itemCooldowns = ns.db.itemCooldowns or {}
    local mine = ns.db.itemCooldowns[key]
    local now = time()
    for id in pairs(ITEMS) do
        local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
        if count > 0 then
            mine = mine or {}
            ns.db.itemCooldowns[key] = mine
            local left = LeftOf(ItemCD(id))
            mine[id] = left and math.floor(now + left + 0.5) or ((mine[id] and mine[id] > now) and mine[id] or 0)
        elseif mine and mine[id] and mine[id] <= now then
            mine[id] = nil   -- gone from your bags and bank, nothing pending: stop listing it
        end
    end
end

---------------------------------------------------------------------------
-- The list: every cooldown on every character
---------------------------------------------------------------------------
local function CharName(key)
    local inv = ns.db.inventory and ns.db.inventory[key]
    return (inv and inv.name) or key:gsub("%-.*", "")
end

-- { { key, char, name, readyAt, id | item, value } } sorted by character, then soonest first
--   withValues: also what one craft earns (the window; the alert check every 15s skips that work)
function CT.All(withValues)
    local out = {}
    local list = (withValues and ns.Opportunities and ns.Opportunities.Cooldowns) and ns.Opportunities.Cooldowns() or ns.Cooldowns.List()
    local keyOf = {}
    local suffix = "-" .. ns.Region()
    for key in pairs(ns.db.known or {}) do if key:sub(-#suffix) == suffix then keyOf[CharName(key)] = key end end
    for _, c in ipairs(list) do
        out[#out + 1] = { key = keyOf[c.char] or c.char, char = c.char, name = c.name, readyAt = c.readyAt or 0, id = c.id, value = c.value }
    end
    for key, set in pairs(ns.db.itemCooldowns or {}) do
        if key:sub(-#suffix) == suffix then
            for id, at in pairs(set) do
                out[#out + 1] = { key = key, char = CharName(key), name = ns.ItemName(id) or ITEMS[id] or ("item " .. id), readyAt = at, item = id }
            end
        end
    end
    return out
end

-- "12:03:44", "2d 4h", "Ready"
local function Clock(at)
    local d = math.floor((at or 0) - time())
    if d <= 0 then return W.GREEN .. ns.Tr("Ready") .. "|r" end
    if d >= 86400 then return string.format("%dd %02dh %02dm", math.floor(d / 86400), math.floor(d % 86400 / 3600), math.floor(d % 3600 / 60)) end
    return string.format("%d:%02d:%02d", math.floor(d / 3600), math.floor(d % 3600 / 60), d % 60)
end
CT.Clock = Clock

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local WIDTH, LINE_H = 300, 15

local function Create()
    if CT.frame then return end
    local f = CreateFrame("Frame", "SteamwheedleCooldowns", UIParent, "BackdropTemplate")
    CT.frame = f
    if f.SetBackdrop then
        f:SetBackdrop(W.BACKDROP)
        f:SetBackdropColor(0.04, 0.04, 0.06, 0.85)
        f:SetBackdropBorderColor(0.75, 0.62, 0.25, 0.9)
    end
    f:SetWidth(WIDTH)
    local p = Win().point
    if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("RIGHT", -220, -60) end
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() if not Win().locked then f:StartMoving() end end)
    f:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local point, _, rel, x, y = f:GetPoint()
        Win().point = { point, rel, x, y }
    end)
    local title = W.FS(f, "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText(ns.Tr("Cooldowns - all characters"))
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() CT.Hide() end)
    local menu = W.Button(f, 22, "", function(btn)
        W.PopupMenu(btn, {
            { text = ns.Tr("Only ready within 24 hours"), checked = Win().soon, func = function() Win().soon = not Win().soon or nil; CT.Rebuild() end },
            { text = ns.Tr("Chat message and sound when ready"), checked = S().cdAlerts ~= false, func = function() S().cdAlerts = (S().cdAlerts == false) and nil or false end },
            { text = ns.Tr("Lock position"), checked = Win().locked, func = function() Win().locked = not Win().locked or nil end },
        })
    end, ns.Tr("Options"))
    menu:SetSize(22, 18)
    menu:SetText(ns.Arrow("down"))
    menu:SetPoint("RIGHT", close, "LEFT", 0, 0)
    f.lines = {}
    f:SetScript("OnShow", function() CT.Rebuild() end)
    -- the clocks tick every second while it's open
    local acc = 0
    f:SetScript("OnUpdate", function(_, el)
        acc = acc + el
        if acc < 1 then return end
        acc = 0
        CT.Tick()
    end)
end

local function Line(i)
    local f = CT.frame
    local b = f.lines[i]
    if not b then
        b = CreateFrame("Frame", nil, f)
        b:SetHeight(LINE_H)
        b:SetPoint("TOPLEFT", 10, -26 - (i - 1) * LINE_H)
        b:SetPoint("RIGHT", -10, 0)
        b.left = W.FS(b, "GameFontHighlightSmall")
        b.left:SetPoint("LEFT", 0, 0)
        b.left:SetPoint("RIGHT", -96, 0)
        if b.left.SetWordWrap then b.left:SetWordWrap(false) end
        b.right = W.FS(b, "GameFontHighlightSmall", "RIGHT")
        b.right:SetPoint("RIGHT", 0, 0)
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            local e = self.entry
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if e.item then pcall(GameTooltip.SetItemByID, GameTooltip, e.item) else GameTooltip:AddLine(e.name, 1, 0.82, 0) end
            GameTooltip:AddLine(e.char, 1, 1, 1)
            if e.readyAt > time() then GameTooltip:AddLine(ns.Tr("Ready at ") .. date("%a %H:%M", e.readyAt), 0.8, 0.8, 0.8) end
            if e.value then GameTooltip:AddLine(ns.Tr("One craft earns about ") .. ns.Signed(e.value, true), 0.8, 0.8, 0.8) end
            if e.id and ns.Cooldowns.Describe(e.id) then GameTooltip:AddLine(ns.Cooldowns.Describe(e.id), 0.6, 0.6, 0.6) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.lines[i] = b
    end
    b:Show()
    return b
end

-- the list again (characters, order, values): on open and every 30 seconds
function CT.Rebuild()
    local f = CT.frame
    if not (f and f:IsShown()) then return end
    local all = CT.All(true)
    local byChar, chars = {}, {}
    local now = time()
    for _, e in ipairs(all) do
        if not (Win().soon and e.readyAt - now > 86400) then
            if not byChar[e.char] then byChar[e.char] = { name = e.char, list = {}, soonest = math.huge, me = e.key == ns.CharKey() }; chars[#chars + 1] = byChar[e.char] end
            local g = byChar[e.char]
            g.list[#g.list + 1] = e
            g.soonest = math.min(g.soonest, e.readyAt)
        end
    end
    -- this character first, then whoever has something ready soonest
    table.sort(chars, function(a, b)
        if a.me ~= b.me then return a.me end
        if a.soonest ~= b.soonest then return a.soonest < b.soonest end
        return a.name < b.name
    end)
    local i = 0
    f.rows = {}
    for _, g in ipairs(chars) do
        table.sort(g.list, function(a, b) if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end return tostring(a.name) < tostring(b.name) end)
        i = i + 1
        local h = Line(i)
        h.entry = nil
        h.left:SetText(W.GOLD .. g.name .. "|r")
        h.right:SetText("")
        for _, e in ipairs(g.list) do
            i = i + 1
            local b = Line(i)
            b.entry = e
            b.left:SetText("  " .. tostring(e.name))
            f.rows[#f.rows + 1] = b
        end
    end
    if i == 0 then
        i = 1
        local b = Line(1)
        b.entry = nil
        b.left:SetText(W.Gray(Win().soon and ns.Tr("Nothing comes off cooldown in the next 24 hours.") or ns.Tr("No cooldown recipes known yet. Open each character's professions once.")))
        b.right:SetText("")
    end
    for k = i + 1, #f.lines do f.lines[k]:Hide(); f.lines[k].entry = nil end
    f:SetHeight(32 + i * LINE_H)
    CT.Tick()
end

function CT.Tick()
    local f = CT.frame
    if not (f and f:IsShown() and f.rows) then return end
    for _, b in ipairs(f.rows) do
        if b.entry then b.right:SetText(Clock(b.entry.readyAt)) end
    end
end

function CT.Show()
    Create()
    Win().shown = true
    CT.frame:Show()
end
function CT.Hide()
    if CT.frame then CT.frame:Hide() end
    Win().shown = false
end
function CT.Toggle()
    if CT.frame and CT.frame:IsShown() then CT.Hide() else CT.Show() end
end

---------------------------------------------------------------------------
-- Alerts: in chat (and a sound) when a cooldown comes off, on any character
---------------------------------------------------------------------------
local lastCheck
local function Check()
    CT.ReadSpells() -- Refresh live evidence before testing a saved expiry.
    local now = time()
    if lastCheck and S().cdAlerts ~= false then
        local ready = {}
        for _, e in ipairs(CT.All()) do
            if e.readyAt > lastCheck and e.readyAt <= now then ready[#ready + 1] = e end
        end
        if #ready > 0 then
            for _, e in ipairs(ready) do
                ns.Print(string.format(ns.Tr("Cooldown ready: %s on %s"), W.GREEN .. tostring(e.name) .. "|r", e.char))
            end
            if UIErrorsFrame and UIErrorsFrame.AddMessage then
                UIErrorsFrame:AddMessage(string.format(ns.Tr("Cooldown ready: %s (%s)"), tostring(ready[1].name), ready[1].char), 0.3, 0.85, 0.2)
            end
            if PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.RAID_WARNING or SOUNDKIT.READY_CHECK) end
        end
    end
    lastCheck = now
end

-- at login: what's ready now, and the next one to come off
local function LoginSummary()
    if S().cdAlerts == false then return end
    local now, ready, nextOne = time(), {}, nil
    for _, e in ipairs(CT.All()) do
        if e.readyAt <= now then ready[#ready + 1] = tostring(e.name) .. W.Gray(" (" .. e.char .. ")")
        elseif not nextOne or e.readyAt < nextOne.readyAt then nextOne = e end
    end
    if #ready > 0 then
        local shown = {}
        for k = 1, math.min(6, #ready) do shown[k] = ready[k] end
        ns.Print(ns.Tr("Cooldowns ready: ") .. table.concat(shown, ", ") .. (#ready > 6 and string.format(ns.Tr(" and %d more"), #ready - 6) or "") .. W.Gray(ns.Tr("  (/swm cd)")))
    end
    if nextOne then
        ns.Print(string.format(ns.Tr("Next cooldown: %s on %s in %s"), tostring(nextOne.name), nextOne.char, Clock(nextOne.readyAt)))
    end
end


---------------------------------------------------------------------------
-- Tools whose craft has the cooldown (the Philosopher's Stone has none of its own: the transmutes
-- do). Their bag icon gets a sweep from this character's transmute cooldown, and their tooltip
-- lists the transmute cooldowns of all your characters.
---------------------------------------------------------------------------
local TOOLS = {
    [9149] = function(rec) return type(rec.n) == "string" and rec.n:find("^Transmute") ~= nil end,   -- Philosopher's Stone
}

-- { { char, name, readyAt, me } } for the cooldown recipes a tool is for, every character
local function ToolEntries(itemID)
    local match = TOOLS[itemID]
    if not match then return nil end
    local out = {}
    for _, e in ipairs(CT.All()) do
        local rec = e.id and ns.GetRecipe(e.id)
        if rec and match(rec) then e.me = e.key == ns.CharKey(); out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        if a.me ~= b.me then return a.me end
        if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

-- the sweep for a tool in your bags: start, duration (GetTime() based), or nil when one is ready
function CT.ToolCooldown(itemID)
    if not TOOLS[itemID] then return nil end
    local list = ToolEntries(itemID)
    local soonest, id
    for _, e in ipairs(list or {}) do
        if e.me and (not soonest or e.readyAt < soonest) then soonest, id = e.readyAt, e.id end
    end
    local now = time()
    if not soonest or soonest <= now then return nil end
    local dur = ns.Cooldowns.Seconds(id) or (soonest - now)
    local left = soonest - now
    return GetTime() - (dur - left), dur
end

table.insert(ns.onLoad, function()
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
        local id = data and data.id
        if not id or (issecretvalue and issecretvalue(id)) or not TOOLS[id] then return end
        ns.SafeCall("tool tooltip", function()
            local list = ToolEntries(id)
            if not list or #list == 0 then return end
            tooltip:AddLine(" ")
            tooltip:AddLine(ns.Tr("Transmute cooldowns:"), 1, 0.82, 0)
            local seen, shown = {}, 0
            for _, e in ipairs(list) do
                -- one line per character when its transmutes share one time (the usual case)
                local k = e.char .. ":" .. math.floor(e.readyAt / 60)
                if not seen[k] and shown < 8 then
                    seen[k] = true; shown = shown + 1
                    tooltip:AddDoubleLine("  " .. e.char .. W.Gray(" - " .. tostring(e.name)), Clock(e.readyAt), 1, 1, 1, 1, 1, 1)
                end
            end
            tooltip:Show()
        end)
    end)
end)

table.insert(ns.onLoad, function()
    C_Timer.After(5, function()
        ns.SafeCall("cooldowns read", CT.ReadSpells)
        ns.SafeCall("cooldowns read", CT.ReadItems)
        ns.SafeCall("cooldowns login", LoginSummary)
        Check()
        if Win().shown then CT.Show() end
    end)
end)
C_Timer.NewTicker(15, function() ns.SafeCall("cooldown alerts", Check) end)
C_Timer.NewTicker(30, function() ns.SafeCall("cooldown window", CT.Rebuild) end)
C_Timer.NewTicker(300, function()
    ns.SafeCall("cooldowns read", CT.ReadSpells)
    ns.SafeCall("cooldowns read", CT.ReadItems)
end)
ns.On("BAG_UPDATE_COOLDOWN", function()
    if CT.itemsQueued then return end
    CT.itemsQueued = true
    C_Timer.After(1, function() CT.itemsQueued = nil; ns.SafeCall("cooldowns read", CT.ReadItems); ns.SafeCall("cooldown window", CT.Rebuild) end)
end)
-- Catch cooldown changes promptly after casts, rather than waiting five minutes.
ns.On("SPELL_UPDATE_COOLDOWN", function()
    if CT.spellsQueued then return end
    CT.spellsQueued = true
    C_Timer.After(1, function()
        CT.spellsQueued = nil
        ns.SafeCall("cooldowns read", CT.ReadSpells)
    end)
end)
ns.Listen("COOLDOWNS_UPDATED", function() ns.SafeCall("cooldown window", CT.Rebuild) end)
