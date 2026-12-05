-- GoldCraftForever: item names/icons (loaded on demand) and money/time formatting
local _, ns = ...

---------------------------------------------------------------------------
-- Item data loading (names, vendor sell prices)
---------------------------------------------------------------------------
local requested = {}
local firePending = false

function ns.RequestItem(itemID)
    if requested[itemID] or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
    requested[itemID] = true
    pcall(C_Item.RequestLoadItemDataByID, itemID)
end

ns.On("GET_ITEM_INFO_RECEIVED", function(itemID)
    if not itemID or not requested[itemID] then return end
    requested[itemID] = nil
    if firePending then return end
    firePending = true
    C_Timer.After(0.3, function()
        firePending = false
        ns.Fire("ITEMS_LOADED")
    end)
end)

-- Names are also kept in the saved file (db.names), so they show right away next session
-- instead of "item 12345" while the game loads them.
function ns.ItemName(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    local names = ns.db and ns.db.names
    if name then
        if names and names[itemID] ~= name then names[itemID] = name end
        return name
    end
    ns.RequestItem(itemID)
    if names and names[itemID] then return names[itemID] end
    ns.missingName = true -- the window redraws once the game sends it
    return ns.Tr("item ") .. itemID
end

-- true when the game (and the saved list) doesn't know this item's name yet
function ns.HasItemName(itemID)
    if C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID) then return true end
    return ns.db and ns.db.names and ns.db.names[itemID] ~= nil or false
end

function ns.ItemIcon(itemID)
    return C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID) or 134400
end

-- LOCAL MODIFICATION: an item as the game shows it in text: its icon, then [Name] in its quality's
-- color (like an item link). name: optional text to show instead of the item's own name.
function ns.ItemRich(itemID, name)
    if not itemID then return name or "" end
    local q = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local hex = c and c.hex or "|cffffffff"
    return "|T" .. ns.ItemIcon(itemID) .. ":14:14:0:0:64:64:5:59:5:59|t " .. hex .. "[" .. (name or ns.ItemName(itemID) or "?") .. "]|r"
end

-- Most of an item that fits in one bag slot (1 for gear). nil while the item data is loading.
local stackCache = {}
function ns.MaxStack(itemID)
    if stackCache[itemID] then return stackCache[itemID] end
    local name, _, _, _, _, _, _, maxStack = C_Item.GetItemInfo(itemID)
    if name then
        stackCache[itemID] = (type(maxStack) == "number" and maxStack > 0) and maxStack or 1
        return stackCache[itemID]
    end
    ns.RequestItem(itemID)
end

-- Bag slots `count` of an item takes (nil while loading)
function ns.SlotsFor(itemID, count)
    local max = ns.MaxStack(itemID)
    if not max or count <= 0 then return max and 0 or nil end
    return math.ceil(count / max)
end

-- Free slots in your bags (not the reagent bag), counted now
function ns.FreeBagSlots()
    if not (C_Container and C_Container.GetContainerNumFreeSlots) then return nil end
    local free = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if n and (family == nil or family == 0) then free = free + n end
    end
    return free
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------
-- g / s / c as small letters in their metal's colour (0.24.0): drawn as tiny inline textures, because one
-- line of text can't mix font sizes. `plain` gives ordinary letters for copyable text (exports, edit boxes).
local MEDIA = "Interface\\AddOns\\SteamwheedleMarket\\Media\\"
-- LOCAL MODIFICATION: the game's own gold / silver / copper coin icons (were GoldCraftForever's letter images, Media\coin_*)
local G, S, C = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t", "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t", "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
ns.COIN = { g = G, s = S, c = C }

-- Full: 1g 23s 45c (plain = no colored g/s/c, for text that is already colored)
function ns.Money(copper, plain)
    if not copper then return "|cff777777-|r" end
    local g_, s_, c_ = G, S, C
    if plain then g_, s_, c_ = "g", "s", "c" end
    local neg = copper < 0
    copper = math.floor(math.abs(copper) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
    local text
    if g > 0 then text = string.format("%d%s %d%s %d%s", g, g_, s, s_, c, c_)
    elseif s > 0 then text = string.format("%d%s %d%s", s, s_, c, c_)
    else text = string.format("%d%s", c, c_) end
    return (neg and "-" or "") .. text
end

-- Short: 12.4g / 35s / 8c
function ns.MoneyShort(copper, plain)
    if not copper then return "|cff777777-|r" end
    local g_, s_, c_ = G, S, C
    if plain then g_, s_, c_ = "g", "s", "c" end
    local neg = copper < 0
    local v = math.abs(copper)
    local text
    if v >= 1000000 then
        text = string.format("%d", math.floor(v / 10000 + 0.5)) .. g_
    elseif v >= 10000 then
        text = (string.format("%.1f", v / 10000):gsub("%.0$", "")) .. g_
    elseif v >= 100 then
        text = string.format("%d", math.floor(v / 100 + 0.5)) .. s_
    else
        text = string.format("%d", math.floor(v + 0.5)) .. c_
    end
    return (neg and "-" or "") .. text
end

-- Green +x / red -x
function ns.Signed(copper, short)
    if not copper then return "|cff777777-|r" end
    local text = short and ns.MoneyShort(copper, true) or ns.Money(copper, true)
    if copper > 0 then return "|cff4cd137+" .. text .. "|r" end
    if copper < 0 then return "|cffff5b4b" .. text .. "|r" end
    return text
end

function ns.Age(t)
    if not t then return "never" end
    local d = time() - t
    if d < 60 then return ns.Tr("just now") end
    if d < 3600 then return math.floor(d / 60) .. ns.Tr("m ago") end
    if d < 86400 then return math.floor(d / 3600) .. ns.Tr("h ago") end
    return math.floor(d / 86400) .. ns.Tr("d ago")
end

-- Accepts an item link, "item:123", or a plain number
function ns.ParseItemID(text)
    if not text then return nil end
    local id = text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$")
    return id and tonumber(id)
end

-- LOCAL MODIFICATION (2026-12-04): a small arrow from the game's own art (its auction house
-- drop-downs) for drop-down buttons and sorted columns, instead of the letters "v" and "^".
-- Falls back to the letters where the client doesn't have that art.
local arrows = {}
function ns.Arrow(dir)
    dir = dir == "up" and "up" or "down"
    if arrows[dir] == nil then
        local atlas = "auctionhouse-ui-dropdown-arrow-" .. dir
        local ok, info = false, nil
        if C_Texture and C_Texture.GetAtlasInfo then ok, info = pcall(C_Texture.GetAtlasInfo, atlas) end
        arrows[dir] = (ok and info) and ("|A:" .. atlas .. ":10:12|a") or (dir == "up" and "^" or "v")
    end
    return arrows[dir]
end
