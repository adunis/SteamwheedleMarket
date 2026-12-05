-- GoldCraftForever: languages
--
-- Text is written in English and looked up in the active language's table; anything not
-- translated stays English. Translations live in Locales/<code>.lua as ns.LOCALES.<code> = { ... }.
-- The language follows your game client (Settings > Language can pick another; it takes a /reload).
-- Russian needs a Russian game client: the other clients' fonts have no Cyrillic letters.
--
--   ns.L["Today's plan"]   the text in the active language (or the English text)
--   ns.Tr(text)            the same, and passes anything that isn't a string straight through
local _, ns = ...

ns.LOCALES = {}
local active = {}

-- LOCAL MODIFICATION: in this personal copy the addon shows itself as the "Steamwheedle Market"
-- (the goblin cartel that runs the neutral auction houses). Every text that goes through here
-- has the addon's name swapped, in every language; saved data and the addon folder keep the name.
ns.BRAND = "Steamwheedle Market"
local branded = {}
local function Brand(s)
    if type(s) ~= "string" or not (s:find("GoldCraft", 1, true) or s:find("/gcf", 1, true)) then return s end
    local b = branded[s]
    if not b then
        -- the slash command is /steamwheedlemarket (or /swm) now: translated texts still say /gcf
        b = s:gsub("GoldCraftForever's", "the Steamwheedle Market's"):gsub("GoldCraftForever", "Steamwheedle Market"):gsub("GoldCraft", "Steamwheedle"):gsub("/gcf", "/swm")
        branded[s] = b
    end
    return b
end
ns.Brand = Brand

ns.L = setmetatable({}, { __index = function(_, k) return Brand(active[k] or k) end })
function ns.Tr(s)
    if type(s) ~= "string" then return s end
    return Brand(active[s] or s)
end

ns.LANGS = {
    { code = "auto", name = "Game client" },
    { code = "enUS", name = "English" },
    { code = "deDE", name = "Deutsch" },
    { code = "frFR", name = "Français" },
    { code = "esES", name = "Español" },
    { code = "ptBR", name = "Português" },
    { code = "ruRU", name = "Русский" },
}
local ALIAS = { esMX = "esES", ptPT = "ptBR", enGB = "enUS" }

function ns.ApplyLocale()
    local want = ns.db and ns.db.settings.language or "auto"
    if want == "auto" then want = GetLocale and GetLocale() or "enUS" end
    want = ALIAS[want] or want
    active = ns.LOCALES[want] or {}
    ns.locale = ns.LOCALES[want] and want or "enUS"
end

function ns.LanguageName(code)
    for _, l in ipairs(ns.LANGS) do if l.code == code then return l.name end end
    return code
end

-- first thing once settings are loaded, before any window is built
table.insert(ns.onLoad, 1, function() ns.ApplyLocale() end)
