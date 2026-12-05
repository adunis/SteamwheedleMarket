-- GoldCraftForever: deals in Trade chat
--
-- Reads Trade chat posts that link an item:
--   WTS (selling) with a price at least 20% under the auction house price you can buy at -> a deal
--   WTB (buying) something you hold or can craft -> a customer, with your price beside theirs
-- Prices are read from the post: "15s", "1g 50s", "80c each", "2g for 20" (total / amount = each).
-- A post with several items or no clear price is still listed for WTB, but never called a deal.
--
-- Good ones print one line in chat (Settings > Trade chat). /swm trade opens the list:
-- click a line to whisper them, Shift-click to put the item link in chat.
local _, ns = ...
local W = ns.Widgets

local TC = {}
ns.TradeChat = TC

local DEAL = 0.80          -- WTS at or under 80% of the AH price
local KEEP = 40            -- posts kept in the list
local REPEAT = 15 * 60     -- the same player and item within this counts as one post

TC.posts = {}

local function S() return ns.db.settings end

-- copper from text like "1g 50s", "15s", "80c", "1.5g"
local function ParseMoney(t)
    local total, found = 0, false
    for n, unit in t:gmatch("(%d+%.?%d*)%s*([gsc])%f[%A]") do
        local v = tonumber(n)
        if v then
            found = true
            total = total + v * (unit == "g" and 10000 or unit == "s" and 100 or 1)
        end
    end
    return found and math.floor(total + 0.5) or nil
end
TC.ParseMoney = ParseMoney

-- intent, items, unit price (or nil)
function TC.Parse(msg)
    local lower = msg:lower()
    local intent
    if lower:find("wts") or lower:find("selling") or lower:find("^%s*s>") then intent = "sell" end
    if lower:find("wtb") or lower:find("buying") or lower:find("lf ") or lower:find("^%s*b>") then intent = intent and "both" or "buy" end
    local ids = {}
    for raw in msg:gmatch("|Hitem:(%d+)") do
        local id = tonumber(raw)
        local dup = false
        for _, x in ipairs(ids) do if x == id then dup = true end end
        if not dup then ids[#ids + 1] = id end
    end
    if not intent or #ids == 0 then return nil end
    local unit
    if #ids == 1 then
        -- the text without links, so numbers in item names don't count
        local plain = lower:gsub("|c%x+|h.-|h|r", " "):gsub("|h.-|h", " ")
        local price = ParseMoney(plain)
        if price then
            local each = plain:find("each") or plain:find(" ea") or plain:find("/ea") or plain:find("per ") or plain:find(" a piece")
            local qty = tonumber(plain:match("x%s*(%d+)") or plain:match("(%d+)%s*x") or plain:match("for%s+(%d+)") or plain:match("(%d+)%s*for%s"))
            unit = (not each and qty and qty > 1) and math.floor(price / qty + 0.5) or price
        end
    end
    return intent, ids, unit
end

-- cheapest price you could buy it for at a house you trade at
local function AHPrice(id)
    local best, where
    for _, h in ipairs(ns.TradeHouses()) do
        local p = ns.GetPrice(id, h)
        if p and p[1] and (not best or p[1] < best) then best, where = p[1], h end
    end
    return best, where
end

local function CanCraft(id)
    for _, rid in ipairs(ns.RecipesMaking(id) or {}) do if ns.AnyCharKnows(rid) then return rid end end
end

local function Judge(intent, id, unit)
    local ah, house = AHPrice(id)
    local p = { id = id, unit = unit, ah = ah, house = house }
    if ns.Rules.Ignored(id) then p.kind = intent == "buy" and "WTB" or "WTS"; p.note = "you ignore this item"; return p end
    if (intent == "sell" or intent == "both") and unit and ah and unit <= ah * DEAL then
        p.kind, p.good = "WTS", true
        p.note = math.floor((1 - unit / ah) * 100 + 0.5) .. ns.Tr("% under the ") .. house .. ns.Tr(" AH")
        return p
    end
    if intent == "buy" or intent == "both" then
        local held = (ns.ItemCounts(id)) or 0
        local rid = CanCraft(id)
        if held > 0 or rid then
            p.kind, p.good = "WTB", true
            local mine = ns.Cost.Get(id)
            if not mine and rid then local e = ns.Profit.Recipe(rid); mine = e and e.costBuy and e.costBuy / math.max(1, e.qty or 1) end
            p.note = (held > 0 and (ns.Tr("you have ") .. held) or ns.Tr("you can make it")) .. (mine and (ns.Tr(", yours cost about ") .. ns.MoneyShort(mine, true)) or "")
            return p
        end
    end
    if intent == "sell" or intent == "both" then
        p.kind = "WTS"
        p.note = (unit and ah) and (unit > ah and ns.Tr("above the AH") or ns.Tr("a little under the AH")) or ns.Tr("no price given")
        return p
    end
    p.kind = "WTB"
    p.note = ns.Tr("not something you have or make")
    return p
end

local function OnChat(msg, author, _, channelName, _, _, zoneChannelID, _, channelBase)
    if S().tradeChat == false or type(msg) ~= "string" then return end
    local ch = tostring(channelBase or channelName or ""):lower()
    if not (ch:find("trade") or zoneChannelID == 2) then return end
    local intent, ids, unit = TC.Parse(msg)
    if not intent then return end
    local name = Ambiguate and Ambiguate(author or "", "none") or author
    if name == UnitName("player") then return end
    for _, id in ipairs(ids) do
        local p = Judge(intent, id, #ids == 1 and unit or nil)
        p.who, p.t, p.msg = name, time(), msg
        -- the same player and item again: refresh it instead of adding a line
        local old
        for i, q in ipairs(TC.posts) do if q.who == p.who and q.id == p.id and p.t - q.t < REPEAT then old = i end end
        if old then p.times = (TC.posts[old].times or 1) + 1; table.remove(TC.posts, old) end
        table.insert(TC.posts, 1, p)
        if p.good and not old and S().tradeChatNotify ~= false then
            ns.Print("|cff66bbffTrade|r " .. p.kind .. " " .. ns.ItemName(id) .. (p.unit and (ns.Tr(" at ") .. ns.MoneyShort(p.unit, true)) or "")
                .. ns.Tr(" from ") .. name .. ": " .. p.note .. ns.Tr(". /swm trade to whisper."))
        end
    end
    while #TC.posts > KEEP do table.remove(TC.posts) end
    if TC.f and TC.f:IsShown() then TC.Draw() end
end
ns.On("CHAT_MSG_CHANNEL", function(...) ns.SafeCall("trade chat", OnChat, ...) end)

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local ROWS = 16

local function Create()
    if TC.f then return TC.f end
    local f = W.Window("GoldCraftForeverTrade", 560, 60 + ROWS * 18, ns.L["Trade chat: deals and customers"])
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.onlyGood = true
    f.filter = W.Button(f, 120, ns.Tr("Deals only"), function(b)
        f.onlyGood = not f.onlyGood
        b:SetText(ns.L[f.onlyGood and ns.Tr("Deals only") or ns.Tr("Every post")])
        TC.Draw()
    end, ns.Tr("Deals only / Every post"), ns.Tr("Deals: WTS under the auction house price and WTB for things you have or can make. Every post: all Trade posts that link an item."))
    f.filter:SetPoint("TOPRIGHT", -30, -6)
    f.rows = {}
    for i = 1, ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetHeight(18)
        b:SetPoint("TOPLEFT", 8, -32 - (i - 1) * 18)
        b:SetPoint("RIGHT", -8, 0)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.fs = W.FS(b, "GameFontHighlightSmall")
        b.fs:SetPoint("LEFT", 2, 0)
        b.fs:SetPoint("RIGHT", -2, 0)
        b:SetScript("OnClick", function(self)
            local p = self.post
            if not p then return end
            if IsShiftKeyDown() then
                local _, link = C_Item.GetItemInfo(p.id)
                if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            elseif ChatFrame_SendTell then
                ChatFrame_SendTell(p.who)
            end
        end)
        b:SetScript("OnEnter", function(self)
            if not self.post then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.post.who, 1, 0.82, 0)
            GameTooltip:AddLine(self.post.msg, 1, 1, 1, true)
            GameTooltip:AddLine(ns.Tr("Click: whisper. Shift-click: link the item in chat."), 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = b
    end
    f.empty = W.FS(f, "GameFontDisableSmall")
    f.empty:SetPoint("TOPLEFT", 10, -34)
    f.empty:SetText(ns.Tr("Nothing yet. Trade chat posts that link an item show up here while you're in a city."))
    TC.f = f
    return f
end

function TC.Draw()
    local f = TC.f
    if not f then return end
    local list = {}
    for _, p in ipairs(TC.posts) do if p.good or not f.onlyGood then list[#list + 1] = p end end
    f.empty:SetShown(#list == 0)
    for i, b in ipairs(f.rows) do
        local p = list[i]
        b.post = p
        b:SetShown(p ~= nil)
        if p then
            local ago = math.floor((time() - p.t) / 60)
            b.fs:SetText(W.Gray(date("%H:%M", p.t) .. " (" .. (ago < 1 and ns.Tr("now") or ago .. "m") .. ")  ")
                .. (p.kind == "WTS" and "|cff4cd137WTS|r " or "|cff66bbffWTB|r ") .. ns.ItemName(p.id)
                .. (p.unit and ("  " .. ns.MoneyShort(p.unit, true)) or "")
                .. (p.ah and W.Gray(ns.Tr("  AH ") .. ns.MoneyShort(p.ah, true)) or "")
                .. "  " .. (p.good and W.GOLD or "|cff999999") .. p.note .. "|r" .. W.Gray("  " .. p.who .. ((p.times or 1) > 1 and (" x" .. p.times) or "")))
        end
    end
end

function TC.Toggle()
    local f = Create()
    if f:IsShown() then f:Hide() else f:Show(); TC.Draw() end
end
