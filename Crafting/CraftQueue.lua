-- GoldCraftForever: crafting queue (db.queue = { { id = recipeID, n = how many }, ... })
-- Crafting a queued recipe on any character counts it down; at 0 it leaves the queue.
local _, ns = ...

local Q = {}
ns.Queue = Q

local function Changed() ns.Fire("QUEUE_UPDATED") end

function Q.Find(id)
    for i, q in ipairs(ns.db.queue) do if q.id == id then return q, i end end
end

function Q.Add(id, n)
    n = math.max(1, math.floor(n or 1))
    local q = Q.Find(id)
    if q then q.n = q.n + n else table.insert(ns.db.queue, { id = id, n = n }) end
    Changed()
end

function Q.Set(id, n)
    local q, i = Q.Find(id)
    if not q then if n and n > 0 then Q.Add(id, n) end return end
    if not n or n <= 0 then table.remove(ns.db.queue, i) else q.n = math.floor(n) end
    Changed()
end

function Q.Remove(id) Q.Set(id, 0) end
function Q.Clear() wipe(ns.db.queue); Changed() end

function Q.Count()
    local n = 0
    for _, q in ipairs(ns.db.queue) do n = n + q.n end
    return n, #ns.db.queue
end

-- Profit of the whole queue if you buy everything
function Q.Totals()
    local cost, sale, profit, complete = 0, 0, 0, true
    for _, q in ipairs(ns.db.queue) do
        local e = ns.Profit.Recipe(q.id)
        if e and e.buyComplete then cost = cost + e.costBuy * q.n else complete = false end
        if e and e.sale then sale = sale + e.sale * q.n end
        if e and e.profitBuy then profit = profit + e.profitBuy * q.n end
    end
    return cost, sale, profit, complete
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" or not spellID then return end
    local q = Q.Find(spellID)
    if q then
        q.n = q.n - 1
        if q.n <= 0 then
            Q.Remove(spellID)
            ns.Print("Queue: finished " .. (ns.GetRecipe(spellID) and ns.GetRecipe(spellID).n or "a recipe") .. ".")
        else
            Changed()
        end
    end
end)
