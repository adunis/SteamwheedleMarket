local _, ns = ...
local P = {}
ns.InventoryPlan = P
local manifest, serial = nil, 0

function P.Tag(id)
    return ns.db and ns.db.itemTags and ns.db.itemTags[id]
end

function P.SetTag(id, text)
    local tag = text:match("^%s*(.-)%s*$")
    if #tag > 32 or tag:find("[%c|]") then return nil, "Use up to 32 bytes without control characters or pipes." end
    ns.db.itemTags = ns.db.itemTags or {}
    ns.db.itemTags[id] = tag ~= "" and tag or nil
    if ns.BagWindow then ns.BagWindow.RefreshAll() end
    return true
end

local function guid(it)
    if C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot then
        local ok, value = pcall(function()
            return C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(it.bag, it.slot))
        end)
        if ok then return value end
    end
end

-- Actions always refer to a complete stack in the exporting character's live bags.
local function allowed(it)
    if it.locked or P.Tag(it.id) or ns.Locks.IsLocked(it.id) or ns.Rules.Kept(it.id)
        or not it.link or it.name == "" or not it.classID or it.classID == 12
        or not it.quality or it.quality < 0 or it.quality >= 3 then return "KEEP" end
    if C_Container.GetContainerItemQuestInfo then
        local q = C_Container.GetContainerItemQuestInfo(it.bag, it.slot)
        if q and (q.isQuestItem or q.questID or q.isActive) then return "KEEP" end
    end
    if not it.noValue and it.vendor > 0 then return "SELL" end
    if it.noValue and it.vendor == 0 and it.quality <= 1 and it.equipLoc == "" then return "DELETE" end
    return "KEEP"
end

local function holdings(visit, section)
    ns.ScanBank()
    local key = ns.CharKey()
    local mine = ns.db.inventory[key] or {}
    local function bank(label, counts, stamp)
        section(label, stamp)
        for id, n in pairs(counts or {}) do visit(label, id, n) end
    end
    bank("Bank", mine.bank, mine.bankT)
    local shared = ns.db.warband
    if shared then bank("Shared", shared.counts, shared.t) end
    local found = false
    for _, snap in pairs((ns.db.webDashboard or {}).auctions or {}) do
        if snap.char == key then
            found = true
            section("Auctions " .. tostring(snap.market), snap.t)
            for _, r in ipairs(snap.rows) do visit("AH", r.id, r.qty, r.unit) end
        end
    end
    if not found then section("Auctions") end
end

function P.Catalog()
    local list, byID = {}, {}
    local function add(source, id, n)
        if not id then return end
        if not byID[id] then
            byID[id] = { id = id, name = ns.ItemName(id) or tostring(id) }
            list[#list+1] = byID[id]
        end
        byID[id][source] = (byID[id][source] or 0) + (n or 0)
    end
    for _, it in ipairs(ns.BagData.Read()) do add("Bags", it.id, it.count) end
    holdings(add, function() end)
    for id in pairs(ns.db.itemTags or {}) do add("Tagged", id) end
    table.sort(list, function(a,b) return a.name < b.name end)
    return list
end

function P.Export()
    serial = serial + 1
    local m = { char = ns.CharKey(), header = "SWM1 " .. time() .. "-" .. serial, rows = {} }
    local lines = {
        "Review my WoW inventory. Return plain text only, starting with this exact line:",
        m.header,
        "Then one line per recommended bag stack: SELL B# itemID count or DELETE B# itemID count.",
        "Use only the allowed action and whole quantity. Omit uncertain, useful, valuable or protected items.",
        "Prefer keeping items. DELETE is permanent. If none qualify return just the header.",
        "Bank and personal auction snapshots are context only. Prices are copper per unit.",
        "Row\tID\tCount\tName\tTag\tVendor\tMarket estimate\tAllowed\tQuality\tClass\tiLvl\tBound"
    }
    local function line(...)
        local fields = {}
        for i = 1, select("#", ...) do
            local v = select(i, ...)
            fields[i] = v ~= nil and tostring(v):gsub("[%c|]", " ") or "-"
        end
        lines[#lines+1] = table.concat(fields, "\t")
    end
    for i, it in ipairs(ns.BagData.Read()) do
        local row = "B" .. i
        it.guid, it.allowed = guid(it), allowed(it)
        m.rows[row] = it
        local price, where = ns.Profit.SellValue(it.id)
        line(row, it.id, it.count, it.name ~= "" and it.name or ns.ItemName(it.id), P.Tag(it.id),
            it.vendor, where ~= "Vendor" and price and math.floor(price) or nil, it.allowed,
            it.quality, it.classID, it.ilvl, it.bound)
    end
    holdings(function(source, id, n, unit)
        if id then line(source, id, n, ns.ItemName(id), P.Tag(id), ns.VendorSell(id), unit, "KEEP") end
    end, function(label, t)
        line(label, t and date("%Y-%m-%d %H:%M", t) or "No snapshot - visit bank or open My auctions")
    end)
    manifest = m
    return table.concat(lines, "\n")
end

local function current(entry)
    local old = entry.item
    if not manifest or manifest.char ~= ns.CharKey() or manifest.rows[entry.row] ~= old
        or old.used or old.allowed ~= entry.action then return end
    for _, it in ipairs(ns.BagData.Read({ old.bag })) do
        if it.slot == old.slot and it.id == old.id and it.count == old.count and it.link == old.link
            and it.vendor == old.vendor and guid(it) == old.guid and allowed(it) == entry.action then return it end
    end
end

function P.Review(text)
    if not manifest then return nil, "Export first. Reloading clears the export." end
    local plan, seen, first = {}, {}, true
    for raw in text:gmatch("[^\r\n]+") do
        local line = raw:match("^%s*(.-)%s*$")
        if line ~= "" then
            if first then
                if line ~= manifest.header then return nil, "Expected " .. manifest.header end
                first = false
            else
                local action, row, id, n = line:match("^(%u+)%s+(B%d+)%s+(%d+)%s+(%d+)$")
                local it = manifest.rows[row]
                if not it or seen[row] or (action ~= "SELL" and action ~= "DELETE")
                    or it.id ~= tonumber(id) or it.count ~= tonumber(n) then
                    return nil, "Invalid or duplicate action on line " .. (#plan+2)
                end
                local entry = { item = it, action = action, row = row }
                if not current(entry) then return nil, row .. " changed, protected or unavailable. Export again." end
                seen[row], plan[#plan+1] = true, entry
            end
        end
    end
    if #plan == 0 then return nil, "No actions to review." end
    return plan
end

function P.Execute(entry)
    if InCombatLockdown() or GetCursorInfo() then return nil, "Leave combat and clear the cursor." end
    local it = current(entry)
    if not it then return nil, "Stack changed or protected. Export again." end
    if entry.action == "SELL" then
        if not ns.Actions.AtVendor() or (MerchantFrame.selectedTab and MerchantFrame.selectedTab ~= 1) then
            return nil, "Open the merchant's Buy tab."
        end
        entry.item.used = true
        local ok = pcall(C_Container.UseContainerItem, it.bag, it.slot)
        if ok then return true end
    elseif entry.action == "DELETE" and DeleteCursorItem then
        entry.item.used = true
        local ok = pcall(C_Container.PickupContainerItem, it.bag, it.slot)
        local kind, id, link = GetCursorInfo()
        if ok and kind == "item" and id == it.id and link == it.link
            and not C_Container.GetContainerItemInfo(it.bag, it.slot) then
            if pcall(DeleteCursorItem) then return true end
        end
        if kind == "item" then ClearCursor() end
    end
    return nil, "Action blocked. Check your bags and export again."
end
