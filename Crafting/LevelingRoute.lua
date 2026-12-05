-- GoldCraftForever: cheapest way to raise a profession's skill
--
-- Skill-up model: 100% below yellow, then linearly decreasing to zero at gray.
-- Estimates use scanned prices and optional resale; trainer fees are unknown.
-- The overview compares the next five points, including a one-time recipe purchase.
-- Routes greedily compare up to five points ahead and charge purchase fees only once.
local _, ns = ...

local L = {}
ns.Leveling = L

local BRACKETS = { 75, 150, 225, 300 }

function L.DefaultTarget(cur, max)
    if max and max <= 0 then max = nil end
    for _, b in ipairs(BRACKETS) do if b > cur then return math.min(b, max or b) end end
    return max or 300
end

local function Chance(s, y, g)
    if not y or not g or g <= 0 or s >= g then return 0 end
    if s < y then return 1 end
    if g <= y then return 0 end
    return (g - s) / (g - y)
end

-- Build candidates for a specific character, not the character running the AH.
-- Unknown recipe-item prices are never treated as zero. Trainer fees are not
-- available in the bundled data, and estimated requirements are marked.
local function Candidates(prof, charKey, onlyKnown)
    local s = ns.db.settings
    local known = ns.db.known[charKey or ns.CharKey()] or {}
    local out, missing = {}, { known = 0, unlearned = 0 }
    for id, rec in pairs(ns.LevelingRecipes(prof)) do
        local learned = not not known[id]
        if rec.y and rec.g and rec.g > 0 and (learned or not onlyKnown) then
            local e = ns.Profit.Recipe(id)
            if e and e.buyComplete and #e.lines > 0 then
                local c = { id = id, rec = rec, learned = learned,
                    per = math.max(0, e.costBuy - ((s.resaleLeveling and e.sale) or 0)), raw = e.costBuy,
                    from = learned and 1 or (rec.l or math.max(1, rec.y - 30)),
                    guessed = not learned and not rec.l, unverified = rec.unverified }
                if not learned then
                    if rec.items and rec.items[1] then
                        local src = ns.RecipeSource(id)
                        local item = src and src.items and src.items[1]
                        c.learnCost, c.learnItem = src and src.price, item and item.id or rec.items[1]
                        c.where = src and src.where
                        if c.learnCost == nil then c.unpriced = true end
                    else
                        c.trainer = true -- source and fee not verified
                    end
                end
                out[#out + 1] = c
            else
                local key = learned and "known" or "unlearned"
                missing[key] = missing[key] + 1
            end
        end
    end
    return out, missing
end

local function Better(a, b)
    if not b then return true end
    if a.costPerPoint ~= b.costPerPoint then return a.costPerPoint < b.costPerPoint end
    if a.points ~= b.points then return a.points > b.points end
    if a.chance ~= b.chance then return a.chance > b.chance end
    return a.id < b.id
end

-- Compare the expected cost over the next five skill points (or until gray/cap).
-- For a recipe item, include its full one-time price in that interval.
function L.Recommend(prof, skill, cap, charKey)
    local result = { known = nil, unlearned = nil, unpriced = nil }
    if not skill or skill < 1 or (cap and cap > 0 and skill >= cap) then return result end
    local candidates, missing = Candidates(prof, charKey, false)
    result.missing = missing
    for _, c in ipairs(candidates) do
        local ch = Chance(skill, c.rec.y, c.rec.g)
        if c.from <= skill and ch > 0 then
            local points, crafts = 0, 0
            local stop = math.min(skill + 5, c.rec.g, (cap and cap > 0) and cap or skill + 5)
            for k = skill, stop - 1 do
                local p = Chance(k, c.rec.y, c.rec.g)
                if p <= 0 then break end
                points, crafts = points + 1, crafts + 1 / p
            end
            if points > 0 then
                local r = { id = c.id, rec = c.rec, learned = c.learned, chance = ch,
                    from = skill, to = skill + points, points = points, crafts = crafts,
                    raw = c.raw, per = c.per, learnCost = c.learnCost, learnItem = c.learnItem,
                    trainer = c.trainer, guessed = c.guessed, unverified = c.unverified,
                    where = c.where, required = c.from, unpriced = c.unpriced }
                r.total = c.per * crafts + (c.learnCost or 0)
                r.costPerPoint = r.total / points
                r.firstPoint = c.per / ch + (c.learnCost or 0)
                local key = c.learned and "known" or (c.unpriced and "unpriced" or "unlearned")
                if Better(r, result[key]) then result[key] = r end
            end
        end
    end
    return result
end

-- Route is a greedy expected-cost estimate, not a globally optimal plan.
function L.Route(prof, from, to, onlyKnown, charKey)
    local cands = Candidates(prof, charKey, onlyKnown)
    local steps, paidFor = {}, {}
    local total, crafts, stuck = 0, 0, nil
    for skill = from, to - 1 do
        local best, bestCost, guessed
        for pass = 1, 2 do
            if best then break end
            for _, c in ipairs(cands) do
                -- Prefer confirmed eligibility. Approximate trainer/recipe requirements
                -- are a fallback; never choose an unpriced recipe item in either pass.
                local eligible = c.from <= skill and (pass == 2 or not c.guessed or skill >= c.rec.y)
                if eligible and not c.unpriced then
                    local ch = Chance(skill, c.rec.y, c.rec.g)
                    if ch > 0 then
                        local n, points = 0, 0
                        for k = skill, math.min(skill + 5, to, c.rec.g) - 1 do
                            local chance = Chance(k, c.rec.y, c.rec.g)
                            if chance <= 0 then break end
                            n, points = n + 1 / chance, points + 1
                        end
                        local cost = (c.per * n + ((not paidFor[c.id] and c.learnCost) or 0)) / points
                        if not best or cost < bestCost or (cost == bestCost and c.learned and not best.learned)
                            or (cost == bestCost and c.learned == best.learned and c.id < best.id) then
                            best, bestCost, guessed = c, cost, c.guessed
                        end
                    end
                end
            end
        end
        if not best then stuck = skill; break end
        local n = 1 / Chance(skill, best.rec.y, best.rec.g)
        local last = steps[#steps]
        local fee = not paidFor[best.id] and best.learnCost or nil
        if last and last.id == best.id then
            last.to, last.crafts, last.cost = skill + 1, last.crafts + n, last.cost + best.per * n
        else
            steps[#steps + 1] = { id = best.id, name = best.rec.n, from = skill, to = skill + 1, crafts = n,
                                  cost = best.per * n, learned = best.learned,
                                  learnCost = fee, learnItem = best.learnItem, trainer = best.trainer,
                                  guessed = guessed, unverified = best.unverified }
        end
        if fee then total = total + fee end
        paidFor[best.id] = true
        total, crafts = total + best.per * n, crafts + n
    end
    for _, st in ipairs(steps) do st.crafts = math.ceil(st.crafts) end
    return steps, { cost = total, crafts = math.ceil(crafts), stuck = stuck }
end

-- Put the whole route into the crafting queue
function L.QueueRoute(steps)
    for _, st in ipairs(steps) do ns.Queue.Add(st.id, st.crafts) end
end
