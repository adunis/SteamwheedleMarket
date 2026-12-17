-- GoldCraftForever: read recipes (materials, amounts, output) from the open profession window.
-- Recipes are saved account-wide, so the profit window works without the profession open,
-- and every character's professions show up once each has been opened once.
local _, ns = ...

ns.currentProfession = nil
local announced = {}

-- Wait for a real failure. Even full bags can accept items into partial stacks.
-- Use our own banner because UI addons can filter Blizzard's red error text.
local fullBanner, lastFullWarning
ns.On("UI_ERROR_MESSAGE", function(code, message)
    if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then return end
    if issecretvalue and (issecretvalue(code) or issecretvalue(message)) then return end
    local reason = message or code
    if not reason or (reason ~= ERR_INV_FULL and reason ~= ERR_BAG_FULL) then return end
    local now = GetTime()
    if lastFullWarning and now - lastFullWarning < 3 then return end
    lastFullWarning = now
    if not fullBanner then
        fullBanner = CreateFrame("Frame", nil, UIParent)
        fullBanner:SetFrameStrata("FULLSCREEN_DIALOG")
        fullBanner:SetSize(340, 52)
        fullBanner:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
        fullBanner:EnableMouse(false)
        local bg = fullBanner:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.12, 0.01, 0.01, 0.94)
        local label = fullBanner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        label:SetPoint("CENTER")
        label:SetTextColor(1, 0.25, 0.15)
        label:SetText(ns.Tr("FULL INVENTORY"))
    end
    fullBanner:Show()
    C_Timer.After(4, function() if lastFullWarning == now then fullBanner:Hide() end end)
    ns.Print("|cffff4433" .. ns.Tr("FULL INVENTORY") .. "|r  " .. ns.Tr("Free bag space and try again."))
end)

local function BasicReagentType()
    return Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
end

---------------------------------------------------------------------------
-- One name per profession, whatever language the game hands us. GCF keys everything (recipes,
-- skills, settings) by the English name; the window translates it for display. The game's
-- skill-line ID decides when it gives one, otherwise the name: GCF's list (ten client languages),
-- plus whatever the game itself calls each profession on this client (any language).
---------------------------------------------------------------------------
local SKILL_LINE = {
    [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [182] = "Herbalism",
    [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring", [185] = "Cooking",
    [129] = "First Aid", [356] = "Fishing", [755] = "Jewelcrafting", [773] = "Inscription",
}
local ALIASES = {
    Alchemy = { "Alchemie", "Alchimie", "Alquimia", "Алхимия", "鍊金術", "煉金術", "炼金术", "연금술", "Alchimia" },
    Blacksmithing = { "Schmiedekunst", "Forge", "Herrería", "Ferraria", "Кузнечное дело", "鍛造", "锻造", "대장기술", "Forgiatura" },
    Enchanting = { "Verzauberkunst", "Enchantement", "Encantamiento", "Encantamento", "Наложение чар", "附魔", "마법부여", "Incantamento" },
    Engineering = { "Ingenieurskunst", "Ingénierie", "Ingeniería", "Engenharia", "Инженерное дело", "工程學", "工程学", "기계공학", "Ingegneria" },
    Herbalism = { "Kräuterkunde", "Herboristerie", "Herboristería", "Herborismo", "Травничество", "草藥學", "草药学", "약초채집", "Erbalismo" },
    Leatherworking = { "Lederverarbeitung", "Travail du cuir", "Peletería", "Marroquinaria", "Couraria", "Кожевничество", "製皮", "制皮", "가죽세공", "Conciatura" },
    Mining = { "Bergbau", "Minage", "Minería", "Mineração", "Горное дело", "採礦", "采矿", "채광", "Estrazione" },
    Skinning = { "Kürschnerei", "Dépeçage", "Desuello", "Esfolamento", "Снятие шкур", "剝皮", "剥皮", "무두질", "Scuoiatura" },
    Tailoring = { "Schneiderei", "Couture", "Sastrería", "Alfaiataria", "Портняжное дело", "裁縫", "裁缝", "재봉술", "Sartoria" },
    Cooking = { "Kochkunst", "Cuisine", "Cocina", "Culinária", "Кулинария", "烹飪", "烹饪", "요리", "Cucina" },
    ["First Aid"] = { "Erste Hilfe", "Secourisme", "Primeros auxilios", "Primeiros Socorros", "Первая помощь", "急救", "응급치료", "Primo Soccorso" },
    Fishing = { "Angeln", "Pêche", "Pesca", "Рыбная ловля", "釣魚", "钓鱼", "낚시" },
    Jewelcrafting = { "Juwelierskunst", "Joaillerie", "Joyería", "Joalheria", "Ювелирное дело", "珠寶設計", "珠宝加工", "보석세공", "Oreficeria" },
    Inscription = { "Inschriftenkunde", "Calligraphie", "Inscripción", "Escrivania", "Начертание", "銘文學", "铭文", "주문각인", "Runografia" },
}
local BY_NAME = {}
for english, list in pairs(ALIASES) do
    BY_NAME[english:lower()] = english
    for _, n in ipairs(list) do BY_NAME[n:lower()] = english end
end
-- the client's own names for each profession, asked once: the skill line's display name and the
-- name of the profession's spell (Herbalism's spell is "Herb Gathering", so it only has the first)
local SPELL = { Alchemy = 2259, Blacksmithing = 2018, Enchanting = 7411, Engineering = 4036, Leatherworking = 2108,
    Mining = 2575, Skinning = 8613, Tailoring = 3908, Cooking = 2550, ["First Aid"] = 3273, Fishing = 7620,
    Jewelcrafting = 25229, Inscription = 45357 }
local clientNames
local function AddClientNames()
    clientNames = true
    local function Add(n, english)
        if type(n) == "string" and n ~= "" and not BY_NAME[n:lower()] then BY_NAME[n:lower()] = english end
    end
    for id, english in pairs(SKILL_LINE) do
        if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName then
            local ok, n = pcall(C_TradeSkillUI.GetTradeSkillDisplayName, id); if ok then Add(n, english) end
        end
        if GetSkillLineDisplayName then -- not on every client
            local ok, n = pcall(GetSkillLineDisplayName, id); if ok then Add(n, english) end
        end
    end
    for english, spell in pairs(SPELL) do
        local n
        if C_Spell and C_Spell.GetSpellName then local ok, r = pcall(C_Spell.GetSpellName, spell); if ok then n = r end end
        if not n and GetSpellInfo then local ok, r = pcall(GetSpellInfo, spell); if ok then n = r end end
        Add(n, english)
    end
end
ns.ProfessionSkillLines = SKILL_LINE
ns.RefreshProfessionNames = AddClientNames

function ns.CanonicalProfession(name, skillLine)
    if skillLine and SKILL_LINE[skillLine] then return SKILL_LINE[skillLine] end
    if type(name) ~= "string" then return name end
    local c = BY_NAME[name:lower()]
    if c then return c end
    if not clientNames then
        AddClientNames()
        c = BY_NAME[name:lower()]
        if c then return c end
    end
    -- still unknown: a child skill line ("Classic Alchemy"), matched on a known name inside it
    for n, english in pairs(BY_NAME) do
        if #n >= 4 and name:lower():find(n, 1, true) then return english end
    end
    return name
end
local Canon = ns.CanonicalProfession

local function ProfessionName(recipeID)
    if C_TradeSkillUI.GetProfessionInfoByRecipeID then
        local ok, p = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
        if ok and type(p) == "table" then
            local parent = p.parentProfessionName
            if parent and parent ~= "" then return Canon(parent, p.parentProfessionID) end
            if p.professionName and p.professionName ~= "" then return Canon(p.professionName, p.professionID) end
        end
    end
    return ns.currentProfession
end

-- defined further down (with the built-in recipe data); declared here because the reader needs it.
-- Without this the reader called a missing global and every profession window failed to read (0.24.6 to 0.26.2).
local SameAsData

-- Session cache for fixed recipe details. Never cache current craft counts,
-- difficulty, cooldowns or the filtered/visible membership of Blizzard's list.
local recipeCache = {}
local function InvalidateRecipes() recipeCache = {} end
ns.On("NEW_RECIPE_LEARNED", InvalidateRecipes)
ns.On("SKILL_LINES_CHANGED", InvalidateRecipes)
local lastScan

local function ReadRecipe(recipeID)
    local okI, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
    if not okI or type(info) ~= "table" then return nil end
    local cached = recipeCache[recipeID]
    if cached and cached.prof == ns.currentProfession and cached.rec.n == info.name
       and cached.learned == info.learned then
        return cached.rec, info.learned, true
    end
    local okS, s = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not okS or type(s) ~= "table" then return nil, info.learned end

    local basic = BasicReagentType()
    local reagents, complete = {}, true
    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
        if (basic == nil or slot.reagentType == basic) and slot.required ~= false then
            local entry = { slot.quantityRequired or 1 }
            for _, r in ipairs(slot.reagents or {}) do
                if r.itemID then entry[#entry + 1] = r.itemID end
            end
            if #entry > 1 then reagents[#reagents + 1] = entry else complete = false end
        end
    end

    local out = s.outputItemID
    if not out or out <= 0 then
        out = nil
        if C_TradeSkillUI.GetRecipeItemLink then
            local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, recipeID)
            if ok and type(link) == "string" then out = tonumber(link:match("item:(%d+)")) end
        end
    end

    local rec = {
        n = info.name or ("recipe " .. recipeID),
        p = ProfessionName(recipeID),
        o = out,                                   -- nil for enchants and other non-item results
        q1 = s.quantityMin or 1,
        q2 = s.quantityMax or s.quantityMin or 1,
        r = reagents,
    }
    if complete and info.name and rec.p and s.reagentSlotSchematics and #reagents > 0 and out then
        recipeCache[recipeID] = { rec = rec, prof = ns.currentProfession, learned = info.learned }
    end
    return rec, info.learned, false
end

-- What happened the last time a profession window was read, for Copy debug info: a window that's
-- skipped or comes back empty is recorded instead of failing silently (0.26.3).
ns.profRead = { tries = 0 }
local function Note(result, extra)
    local r = ns.profRead
    r.t, r.result = time(), result
    for k, v in pairs(extra or {}) do r[k] = v end
    if ns.db then
        ns.db.profReadByChar = ns.db.profReadByChar or {}
        local copy = {}
        for k, v in pairs(r) do copy[k] = v end
        ns.db.profReadByChar[ns.CharKey()] = copy
    end
end
-- only an explicit true counts: a newer client or another addon can hand back other values
local function Yes(fn) if type(fn) ~= "function" then return false end local ok, v = pcall(fn) return ok and v == true end

-- Read only the active skill, without rescanning all recipe schematics on each craft.
local function ReadOpenSkill()
    if not (C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo) then return end
    if Yes(C_TradeSkillUI.IsTradeSkillLinked) or Yes(C_TradeSkillUI.IsTradeSkillGuild) or Yes(C_TradeSkillUI.IsNPCCrafting) then return end
    if C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, p = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and type(p) == "table" and type(p.professionName) == "string" and p.professionName ~= "" then
            local prof = Canon(p.professionName, p.professionID)
            ns.currentProfession = prof
            ns.profRead.prof, ns.profRead.gameName = prof, p.professionName .. (p.professionID and (" #" .. p.professionID) or "")
            if p.skillLevel then ns.SetSkill(prof, p.skillLevel, p.maxSkillLevel) end
        end
    end

end

local retry = 0
local Schedule
local function ReadOpenProfession()
    if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return Note("no recipe API on this client") end
    -- not ready yet: try again in a second, and after a few tries read whatever is there anyway
    local readyOk, ready = true, true
    if C_TradeSkillUI.IsTradeSkillReady then readyOk, ready = pcall(C_TradeSkillUI.IsTradeSkillReady) end
    if not (readyOk and ready) and retry < 6 then
        retry = retry + 1
        Note("window not ready yet (try " .. retry .. ")")
        return Schedule(1)
    end
    -- only your own professions, not linked/guild/NPC views
    if Yes(C_TradeSkillUI.IsTradeSkillLinked) then return Note("skipped: someone else's profession (linked)") end
    if Yes(C_TradeSkillUI.IsTradeSkillGuild) then return Note("skipped: guild profession view") end
    if Yes(C_TradeSkillUI.IsNPCCrafting) then return Note("skipped: NPC crafting view") end

    ReadOpenSkill()

    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if not ok or type(ids) ~= "table" then return Note("recipe list unavailable: " .. tostring(ids)) end
    if #ids == 0 then
        Note("recipe list empty (try " .. retry .. ")")
        if retry < 6 then retry = retry + 1; Schedule(1) end
        return
    end
    local charKey = ns.CharKey()
    ns.db.known[charKey] = ns.db.known[charKey] or {}
    local known = ns.db.known[charKey]
    local read, learned, noFlag, profs = 0, 0, 0, {}
    local unchanged = lastScan and lastScan.prof == ns.currentProfession and lastScan.char == charKey
        and #lastScan.ids == #ids
    local snapshot = {}
    for index, id in ipairs(ids) do
        snapshot[index] = id
        local rec, isLearned, reused = ReadRecipe(id)
        if not reused or (unchanged and lastScan.ids[index] ~= id) then unchanged = false end
        if isLearned == true or isLearned == 1 then
            known[id] = true
            learned = learned + 1
        end
        if rec then
            if not reused or not ns.db.recipes[id] then
                ns.db.recipes[id] = SameAsData(id, rec) or rec
            end
            if rec.p then ns.db.opened[rec.p] = true; profs[rec.p] = (profs[rec.p] or 0) + 1 end
            read = read + 1
            if isLearned == nil then noFlag = noFlag + 1 end
        end
    end
    local names = {}
    for p, n in pairs(profs) do names[#names + 1] = p .. " " .. n end
    Note(read > 0 and "read" or "no recipe could be read", { ids = #ids, read = read, learned = learned, noFlag = noFlag, as = table.concat(names, ", ") })
    if read > 0 or learned > 0 then
        local prof = ns.currentProfession or "profession"
        if not announced[prof] then
            announced[prof] = true
            ns.Print(string.format("Read %d %s recipes (%d learned). Type /swm to see what's profitable.", read, prof, learned))
        end
        lastScan = { prof = ns.currentProfession, char = charKey, ids = snapshot }
        if not unchanged then
            ns.Fire("RECIPES_UPDATED")
        elseif ns.Cooldowns and ns.Cooldowns.ReadOpenProfession then
            ns.Cooldowns.ReadOpenProfession()
        end
    end
    if (learned == 0 or read == 0) and retry < 6 then
        retry = retry + 1
        Schedule(1)
    else
        retry = 0
    end
end

-- Read on the next frame when opening or switching professions. Coalesce
-- bursts, but let a new window supersede a slow retry from the previous one.
local pending
Schedule = function(delay)
    delay = delay or 0.10
    local due = GetTime() + delay
    if pending and pending.due <= due then return end
    local request = { due = due }
    pending = request
    C_Timer.After(delay, function()
        if pending ~= request then return end
        pending = nil
        ns.profRead.tries = (ns.profRead.tries or 0) + 1
        local ok, err = pcall(ReadOpenProfession)
        if not ok then
            ns.Debug("recipe read failed: " .. tostring(err))
            Note("error: " .. tostring(err))
        end
    end)
end

local function Opened()
    lastScan = nil
    retry = 0
    Schedule(0)
end
ns.On("TRADE_SKILL_SHOW", Opened)
ns.On("TRADE_SKILL_CLOSE", function() pending = nil end)
ns.On("TRADE_SKILL_LIST_UPDATE", function() Schedule() end)
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", Opened)
-- also when the profession window itself shows, in case another addon swallows the events
local hooked
local function HookFrame()
    if hooked or not ProfessionsFrame or not ProfessionsFrame.HookScript then return end
    hooked = true
    ProfessionsFrame:HookScript("OnShow", function(pf)
        Opened()
        if ns.ProfSize then ns.SafeCall("profession opening", ns.ProfSize.BeginOpen, pf) end
    end)
    ProfessionsFrame:HookScript("OnHide", function()
        if ns.ProfSize then ns.ProfSize.EndOpen() end
    end)
end
table.insert(ns.onLoad, HookFrame)
ns.On("TRADE_SKILL_SHOW", HookFrame)
ns.On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" then HookFrame() end end)

---------------------------------------------------------------------------
-- Button on the profession window (outside its right edge)
---------------------------------------------------------------------------
local function CreateProfessionButton()
    if ns.profButton or not ProfessionsFrame then return end
    local b = CreateFrame("Button", nil, ProfessionsFrame, "UIPanelButtonTemplate")
    b:SetSize(110, 24)
    b:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", 4, -30)
    b:SetText("Profits") -- LOCAL MODIFICATION: was "GCF Profit"
    b:SetScript("OnClick", function()
        if ns.UI then
            ns.db.settings.recipeCharacter = ns.CharKey()
            if ns.currentProfession then
                ns.db.settings.profession = ns.currentProfession
                ns.UI.tabs.recipes.profession = ns.currentProfession
            end
            ns.UI:Show("recipes")
        end
    end)
    ns.profButton = b
end

-- LOCAL MODIFICATION: the "Profits" button is no longer made. The Market section in the recipe
-- panel has "Open the Steamwheedle Market", which opens the same Recipes tab (or the selected
-- recipe's page). To bring it back, call CreateProfessionButton on TRADE_SKILL_SHOW again.

-- LOCAL MODIFICATION (2026-12-03): on the profession window's main page (the professions book,
-- the K key), where there's no recipe and so no Market section (a bank character with no
-- professions sees only this page), a "Steamwheedle Market" button opens the main window.
-- Shown only while that page is up; a light timer checks, nothing of the game's is changed.
local bookButton, bookTicker
local function BookPageShown()
    local pf = ProfessionsFrame
    if not (pf and pf:IsShown()) then return false end
    local page = pf.BookPage
    if page and page.IsShown then return page:IsShown() end
    -- no book page on this client: show it when no recipe page is up
    local craft = pf.CraftingPage
    return not (craft and craft:IsShown())
end
local function UpdateBookButton()
    local pf = ProfessionsFrame
    if not pf then return end
    if not bookButton then
        -- LOCAL MODIFICATION (2026-12-04): inside the window, top right under its title bar, on the
        -- book page itself (so it's drawn above that page)
        local parent = pf.BookPage or pf
        local b = CreateFrame("Button", "SteamwheedleMarketBookButton", parent, "UIPanelButtonTemplate")
        b:SetSize(160, 22)
        b:SetPoint("TOPRIGHT", pf, "TOPRIGHT", -14, -32)
        b:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)
        b:SetText(ns.BRAND or "Steamwheedle Market")
        b:SetScript("OnClick", ns.Safe("book button", function()
            if not ns.UI then return end
            ns.db.settings.recipeCharacter = ns.CharKey()
            ns.UI:Show()
        end))
        ns.Widgets.Tip(b, ns.BRAND or "Steamwheedle Market", ns.Tr("Open the main window: your plan, recipes, materials, budget and ledger, for all your characters."), "ANCHOR_RIGHT")
        bookButton = b
    end
    bookButton:SetShown(BookPageShown())
end
local function WatchBook()
    if bookTicker then return end
    UpdateBookButton()
    bookTicker = C_Timer.NewTicker(0.3, function()
        if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then
            bookTicker:Cancel(); bookTicker = nil
            if bookButton then bookButton:Hide() end
            return
        end
        ns.SafeCall("book button", UpdateBookButton)
    end)
end
ns.On("TRADE_SKILL_SHOW", function() ns.SafeCall("book button", WatchBook) end)
local bookHooked
local function HookBook()
    if bookHooked or not (ProfessionsFrame and ProfessionsFrame.HookScript) then return end
    bookHooked = true
    ProfessionsFrame:HookScript("OnShow", function() ns.SafeCall("book button", WatchBook) end)
    if ProfessionsFrame:IsShown() then ns.SafeCall("book button", WatchBook) end
end
ns.On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" then HookBook() end end)
table.insert(ns.onLoad, function() HookBook() end)

---------------------------------------------------------------------------
-- All recipes = the built-in game data (RecipeData.lua, every profession) merged with
-- what your profession windows reported. Once you open a profession in-game, its in-game
-- list replaces the game data for that profession (it's the exact list Forever offers).
---------------------------------------------------------------------------
local merged, levelingFallback

-- which profession each built-in recipe belongs to
local dataProf
local function DataEntry(id)
    if not dataProf then
        dataProf = {}
        for prof, list in pairs(ns.RecipeData or {}) do
            if type(list) == "table" then for rid in pairs(list) do dataProf[rid] = prof end end
        end
    end
    local prof = dataProf[id]
    return prof and ns.RecipeData[prof][id], prof
end

-- true when what the profession window reported is exactly the built-in recipe, so the saved
-- file only needs to remember that you have it (true), not the whole recipe again
function SameAsData(id, rec)
    local e, prof = DataEntry(id)
    if not e or rec.p ~= prof or rec.n ~= e[1] then return false end
    if (rec.o or 0) ~= (e[2] or 0) or rec.q1 ~= e[3] or rec.q2 ~= e[3] then return false end
    local list = e[6]
    if #rec.r * 2 ~= #list then return false end
    for i, entry in ipairs(rec.r) do
        if #entry ~= 2 or entry[1] ~= list[i * 2] or entry[2] ~= list[i * 2 - 1] then return false end
    end
    return true
end
ns.RecipeSameAsData = SameAsData

local function FromGameData(prof, e)
    local r = {}
    local list = e[6]
    for i = 1, #list, 2 do r[#r + 1] = { list[i + 1], list[i] } end
    return { n = e[1], p = prof, o = (e[2] or 0) > 0 and e[2] or nil, q1 = e[3], q2 = e[3], y = e[4], g = e[5], r = r,
             l = (e[7] or 0) > 0 and e[7] or nil,   -- skill needed to learn it (known when an item teaches it)
             items = e[8],                           -- items that teach it ("Pattern: ..."); empty = trainer or other
             cd = (e[9] or 0) > 0 and e[9] or nil,   -- cooldown in seconds
             gameData = true }
end

function ns.AllRecipes()
    if merged then return merged end
    merged = {}
    local data = ns.RecipeData or {}
    for prof, list in pairs(data) do
        if type(list) == "table" and not ns.db.opened[prof] then
            for id, e in pairs(list) do merged[id] = FromGameData(prof, e) end
        end
    end
    -- A learned recipe may have been recorded even if the schematic was temporarily unavailable.
    for _, known in pairs(ns.db.known or {}) do
        for id, learned in pairs(known) do
            if learned and not merged[id] then
                local e, prof = DataEntry(id)
                if e then merged[id] = FromGameData(prof, e) end
            end
        end
    end
    for id, rec in pairs(ns.db.recipes) do
        local e, prof = DataEntry(id)
        if rec == true then
            -- the same as the built-in recipe
            if e then merged[id] = FromGameData(prof, e) end
        elseif type(rec) == "table" then
            -- what your profession window reported, with the skill colors and recipe items from the
            -- game data (which the window doesn't give us); a copy, so the saved recipe stays small
            local r = {}
            for k, v in pairs(rec) do r[k] = v end
            if e and e and prof == rec.p then
                r.y, r.g = e[4], e[5]
                r.l = (e[7] or 0) > 0 and e[7] or nil
                r.items = e[8]
                r.cd = (e[9] or 0) > 0 and e[9] or nil
            end
            merged[id] = r
        end
    end
    return merged
end

-- Keep the scanned catalogue authoritative for normal browsing, but do not lose
-- unlearned recipes whose schematics were not returned by the client.
local function LevelingFallback(id)
    levelingFallback = levelingFallback or {}
    if levelingFallback[id] then return levelingFallback[id] end
    local e, prof = DataEntry(id)
    if not e then return nil end
    local rec = FromGameData(prof, e)
    rec.unverified = true -- not in the scanned catalogue; verify on this server
    levelingFallback[id] = rec
    return rec
end

function ns.GetRecipe(id) return ns.AllRecipes()[id] or LevelingFallback(id) end

function ns.LevelingRecipes(prof)
    local list = {}
    for id, rec in pairs(ns.AllRecipes()) do
        if rec.p == prof then list[id] = rec end
    end
    local data = ns.RecipeData and ns.RecipeData[prof]
    for id in pairs(type(data) == "table" and data or {}) do
        if not list[id] then list[id] = LevelingFallback(id) end
    end
    return list
end

ns.Listen("RECIPES_UPDATED", function() merged, levelingFallback = nil, nil end)

-- true when one of your characters has learned any recipe of this profession
function ns.HasProfession(prof, charKey)
    local sets = charKey and { ns.db.known[charKey] or {} } or ns.db.known
    for _, set in pairs(sets) do
        for id in pairs(set) do
            local rec = ns.AllRecipes()[id]
            if rec and rec.p == prof then return true end
        end
    end
    return false
end

-- true for professions that make things (they have recipes in the built-in data)
function ns.IsCraftingProfession(prof)
    local d = ns.RecipeData and ns.RecipeData[prof]
    return type(d) == "table" and next(d) ~= nil
end

-- Every profession, those this character has first
function ns.ProfessionList(charKey)
    local scope = charKey or ns.CharKey()
    local set, list = {}, {}
    for _, rec in pairs(ns.AllRecipes()) do
        if rec.p and not set[rec.p] then
            set[rec.p] = true
            list[#list + 1] = rec.p
        end
    end
    local mine = {}
    local known = ns.RecipeKnownSet(scope)
    for _, p in ipairs(list) do mine[p] = false end
    for id in pairs(known) do
        local rec = ns.GetRecipe(id)
        if rec and rec.p then mine[rec.p] = true end
    end
    table.sort(list, function(a, b)
        if mine[a] ~= mine[b] then return mine[a] end
        return a < b
    end)
    return list, mine
end

-- LOCAL: browsing scope is separate from the logged-in character and game actions.
function ns.RecipeCharacters()
    local seen, keys = {}, {}
    local suffix = "-" .. ns.Region()
    local function add(key)
        if type(key) == "string" and key:sub(-#suffix) == suffix and not seen[key] then
            seen[key] = true; keys[#keys + 1] = key
        end
    end
    add(ns.CharKey())
    for key in pairs(ns.db.known or {}) do add(key) end
    for key in pairs(ns.db.skills or {}) do add(key) end
    for key in pairs(ns.db.inventory or {}) do add(key) end
    table.sort(keys)
    return keys
end

function ns.RecipeCharacterName(key)
    if key == "*" then return ns.Tr("All characters") end
    local inv = ns.db.inventory[key]
    local suffix = "-" .. ns.Region()
    return (inv and inv.name) or (key:sub(-#suffix) == suffix and key:sub(1, -#suffix - 1) or key)
end

function ns.RecipeScope()
    local saved = ns.db.settings.recipeCharacter
    if saved == "*" then return saved end
    for _, key in ipairs(ns.RecipeCharacters()) do if key == saved then return key end end
    return "*"
end

function ns.RecipeKnownSet(scope)
    if scope ~= "*" then return ns.db.known[scope or ns.CharKey()] or {} end
    local known = {}
    for _, key in ipairs(ns.RecipeCharacters()) do
        for id, learned in pairs(ns.db.known[key] or {}) do if learned then known[id] = true end end
    end
    return known
end

function ns.RecipeCrafters(id)
    local keys = {}
    for _, key in ipairs(ns.RecipeCharacters()) do
        if (ns.db.known[key] or {})[id] then keys[#keys + 1] = key end
    end
    return keys
end

function ns.RecipeScopeMenu(btn, changed)
    local scope, me = ns.RecipeScope(), ns.CharKey()
    local items = {}
    local function add(key, label, value)
        items[#items + 1] = { text = label, checked = scope == key,
            func = function() ns.db.settings.recipeCharacter = value; changed() end }
    end
    add("*", ns.Tr("All characters"), "*")
    add(me, ns.RecipeCharacterName(me) .. " (current)", me)
    for _, key in ipairs(ns.RecipeCharacters()) do
        if key ~= me then add(key, ns.RecipeCharacterName(key), key) end
    end
    ns.Widgets.PopupMenu(btn, items)
end

function ns.RecipeScopeLabel()
    local scope = ns.RecipeScope()
    return ns.RecipeCharacterName(scope) .. (scope == ns.CharKey() and " (current)" or "") .. " " .. ns.Arrow("down")
end

---------------------------------------------------------------------------
-- Reverse lookups for tooltips: which saved recipes use / make an item.
-- Opening a profession window saves all of its recipes (learned or not),
-- so this covers every recipe of every profession your characters have opened.
---------------------------------------------------------------------------
local usedIn, madeBy

local function BuildIndex()
    usedIn, madeBy = {}, {}
    for id, rec in pairs(ns.AllRecipes()) do
        for _, slot in ipairs(rec.r or {}) do
            for i = 2, #slot do
                local list = usedIn[slot[i]] or {}
                usedIn[slot[i]] = list
                list[#list + 1] = { id = id, qty = slot[1] }
            end
        end
        if rec.o then
            local list = madeBy[rec.o] or {}
            madeBy[rec.o] = list
            list[#list + 1] = id
        end
    end
end

ns.Listen("RECIPES_UPDATED", function() usedIn, madeBy = nil, nil end)

-- { {id, qty}, ... } or nil
function ns.RecipesUsing(itemID)
    if not usedIn then BuildIndex() end
    return usedIn[itemID]
end

-- { recipeID, ... } or nil
function ns.RecipesMaking(itemID)
    if not madeBy then BuildIndex() end
    return madeBy[itemID]
end

-- true if any of your characters has learned the recipe
function ns.AnyCharKnows(recipeID)
    for _, set in pairs(ns.db.known) do
        if set[recipeID] then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Profession skill per character: db.skills[charKey][profession] = { cur, max }
-- Read from the profession window, and from the spellbook's profession list when the game has it.
---------------------------------------------------------------------------
ns.skillSkips = {}   -- what the game handed over that wasn't a profession (Copy debug info)
function ns.SetSkill(prof, cur, max)
    if not prof or not cur then return end
    prof = Canon(prof)
    -- the game sometimes hands over a nameless profession with 0/0 skill (while loading, or an
    -- empty slot): never save it, it showed up as a blank "Skill 0/0" tile
    if type(prof) ~= "string" or prof:match("^%s*$") or ((tonumber(max) or 0) <= 0 and (tonumber(cur) or 0) <= 0) then
        local n = #ns.skillSkips
        if n < 5 then ns.skillSkips[n + 1] = string.format("%q %s/%s", tostring(prof), tostring(cur), tostring(max)) end
        return
    end
    local key = ns.CharKey()
    ns.db.skills[key] = ns.db.skills[key] or {}
    local old = ns.db.skills[key][prof]
    if not old or old[1] ~= cur or old[2] ~= max then
        ns.db.skills[key][prof] = { cur, max }
        ns.Fire("SKILLS_UPDATED")
    end
end

-- { cur, max } or nil
function ns.GetSkill(prof, charKey)
    if charKey == "*" then
        local best
        for _, key in ipairs(ns.RecipeCharacters()) do
            local sk = (ns.db.skills[key] or {})[prof]
            if sk and (not best or (sk[1] or 0) > (best[1] or 0)) then best = sk end
        end
        return best
    end
    local set = ns.db.skills[charKey or ns.CharKey()]
    return set and set[prof]
end

local function ReadProfessionList()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return end
    local ok, a, b, c, d, e = pcall(GetProfessions)
    if not ok then return end
    for _, idx in pairs({ a, b, c, d, e }) do
        local okI, name, _, cur, max, _, _, skillLine = pcall(GetProfessionInfo, idx)
        if okI and type(name) == "string" and name ~= "" then ns.SetSkill(Canon(name, skillLine), cur, max) end
    end
end
table.insert(ns.onLoad, function() C_Timer.After(3, ReadProfessionList) end)

-- 0.28.5: remove nameless or 0/0 professions saved by earlier versions
table.insert(ns.onLoad, function(db)
    for _, set in pairs(db.skills or {}) do
        for prof, v in pairs(set) do
            if type(prof) ~= "string" or prof:match("^%s*$") or (type(v) == "table" and (tonumber(v[2]) or 0) <= 0 and (tonumber(v[1]) or 0) <= 0) then
                set[prof] = nil
            end
        end
    end
end)
ns.On("SKILL_LINES_CHANGED", function()
    C_Timer.After(0.5, function()
        ReadProfessionList()
        if ProfessionsFrame and ProfessionsFrame:IsShown() then ReadOpenSkill() end
    end)
end)

-- Earlier versions saved profession names in whatever language the game used (so "Cooking" and
-- "Cocina" were two professions). Merge them under the English name once at login.
table.insert(ns.onLoad, function(db)
    for _, set in pairs(db.skills or {}) do
        for name, sk in pairs(set) do
            local c = Canon(name)
            if c ~= name then
                local cur = set[c]
                if not cur or (sk[1] or 0) > (cur[1] or 0) then set[c] = sk end
                set[name] = nil
            end
        end
    end
    for name in pairs(db.opened or {}) do
        local c = Canon(name)
        if c ~= name then db.opened[c] = true; db.opened[name] = nil end
    end
    for _, rec in pairs(db.recipes or {}) do
        if type(rec) == "table" and rec.p then rec.p = Canon(rec.p) end
    end
    if db.settings and db.settings.profession then db.settings.profession = Canon(db.settings.profession) end
end)

-- Earlier versions saved the built-in skill colors and recipe items into each saved recipe, and
-- kept full copies of recipes identical to the built-in data. Shrink those once at login.
table.insert(ns.onLoad, function(db)
    for id, rec in pairs(db.recipes or {}) do
        if type(rec) == "table" then
            rec.y, rec.g, rec.l, rec.items, rec.cd, rec.gameData = nil, nil, nil, nil, nil, nil
            if type(rec.r) == "table" and SameAsData(id, rec) then db.recipes[id] = true end
        end
    end
    merged = nil
end)
