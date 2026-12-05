-- GoldCraftForever: learn where materials come from, from what you actually loot.
--   Fishing        -> "Fished in <zone>"   (everything except grey junk)
--   Herb/ore/node  -> "Gathered in <zone>" (trade goods only)
--   Creatures      -> "Drops in <zone>"    (trade goods only: cloth, leather, meat...)
-- Counts are kept per item, kind and zone, account-wide, so the most common spots rise to the top.
-- Built from your own play, so it's always right for Forever's own zones.
local _, ns = ...

ns.SOURCE_LABELS = { fish = "Fished in", node = "Gathered in", mob = "Drops in" }
ns.SOURCE_ORDER = { "fish", "node", "mob" }

local TRADE_GOODS = (Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function SourceKind(slot, fishing)
    if fishing then return "fish" end
    if not GetLootSourceInfo then return nil end
    local guid = GetLootSourceInfo(slot)
    if not guid or Secret(guid) then return nil end
    local kind = guid:match("^(%a+)%-")
    if kind == "GameObject" then return "node" end
    if kind == "Creature" then return "mob" end
    return nil -- containers, items, etc.
end

local function Record()
    local n = GetNumLootItems and GetNumLootItems() or 0
    if n == 0 then return end
    local zone = (GetRealZoneText and GetRealZoneText()) or GetZoneText()
    if not zone or zone == "" or Secret(zone) then return end
    local fishing = IsFishingLoot and IsFishingLoot() or false

    for slot = 1, n do
        local link = GetLootSlotLink(slot)
        local itemID = link and tonumber(link:match("item:(%d+)"))
        local kind = itemID and SourceKind(slot, fishing)
        if kind then
            local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
            local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
            local keep
            if kind == "fish" then keep = quality ~= 0 else keep = classID == TRADE_GOODS end
            if keep then
                local _, _, qty = GetLootSlotInfo(slot)
                qty = (type(qty) == "number" and qty > 0) and qty or 1
                local item = ns.db.sources[itemID] or {}
                ns.db.sources[itemID] = item
                local byZone = item[kind] or {}
                item[kind] = byZone
                byZone[zone] = (byZone[zone] or 0) + qty
            end
        end
    end
end

ns.On("LOOT_OPENED", function()
    local ok, err = pcall(Record)
    if not ok then ns.Debug("loot record failed: " .. tostring(err)) end
end)

-- { {kind, label, zones = { {zone, count}, ... } sorted by count }, ... } or nil
function ns.ItemSources(itemID)
    -- yours plus what friends shared, counts added together
    local item
    local function add(src)
        if type(src) ~= "table" then return end
        item = item or {}
        for kind, byZone in pairs(src) do
            if type(byZone) == "table" then
                item[kind] = item[kind] or {}
                for zone, n in pairs(byZone) do
                    if type(n) == "number" then item[kind][zone] = (item[kind][zone] or 0) + n end
                end
            end
        end
    end
    add(ns.db.sources[itemID])
    for _, f in pairs(ns.db.friends) do add(f.sources and f.sources[itemID]) end
    if not item then return nil end
    local out = {}
    for _, kind in ipairs(ns.SOURCE_ORDER) do
        local byZone = item[kind]
        if byZone then
            local zones = {}
            for zone, count in pairs(byZone) do zones[#zones + 1] = { zone, count } end
            table.sort(zones, function(a, b) return a[2] > b[2] end)
            out[#out + 1] = { kind = kind, label = ns.SOURCE_LABELS[kind], zones = zones }
        end
    end
    return #out > 0 and out or nil
end
