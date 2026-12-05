-- GoldCraftForever: the look (0.24.0)
--   Leather background, gold-on-bronze colours, gold-rimmed buttons, a painted banner and round
--   emblems: all our own art in Media/. Item and profession icons are the game's own.
--   Settings > Main window > "Look": New (default) or Classic (the old flat look). Takes effect
--   after a /reload, because buttons are built once.
local _, ns = ...

local Skin = {}
ns.Skin = Skin

local MEDIA = "Interface\\AddOns\\SteamwheedleMarket\\Media\\"
Skin.MEDIA = MEDIA
Skin.WHITE = "Interface\\Buttons\\WHITE8x8"

-- colours (r, g, b)
Skin.C = {
    gold   = { 0.95, 0.82, 0.50 },  -- headings, labels
    bright = { 1.00, 0.91, 0.66 },  -- active text
    text   = { 0.94, 0.90, 0.82 },  -- body text
    muted  = { 0.72, 0.67, 0.60 },
    line   = { 0.50, 0.38, 0.19 },  -- bronze lines
    rim    = { 0.79, 0.63, 0.31 },  -- button and frame rims
    dark   = { 0.07, 0.06, 0.05 },
}

-- Game icons for the sections and professions (the client's own art)
Skin.ICON = {
    home = "Interface\\Icons\\INV_Misc_Coin_02",
    professions = "Interface\\Icons\\Trade_BlackSmithing",
    market = "Interface\\Icons\\INV_Misc_Spyglass_02",
    materials = "Interface\\Icons\\INV_Misc_Herb_07",
    shopping = "Interface\\Icons\\INV_Misc_Bag_10",
    budget = "Interface\\Icons\\INV_Misc_Coin_04",
    bags = "Interface\\Icons\\INV_Misc_Bag_08",
    ledger = "Interface\\Icons\\INV_Misc_Book_09",
    friends = "Interface\\Icons\\INV_Misc_GroupNeedMore",
    leveling = "Interface\\Icons\\INV_Misc_Note_01",
    disenchant = "Interface\\Icons\\Spell_Holy_RemoveCurse",
    alerts = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    export = "Interface\\Icons\\INV_Scroll_03",
    news = "Interface\\Icons\\INV_Misc_Note_06",
    overview = "Interface\\Icons\\INV_Misc_Book_11",
}
Skin.PROFESSION_ICON = {
    Alchemy = "Interface\\Icons\\Trade_Alchemy",
    Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    Enchanting = "Interface\\Icons\\Trade_Engraving",
    Engineering = "Interface\\Icons\\Trade_Engineering",
    Leatherworking = "Interface\\Icons\\INV_Misc_ArmorKit_17",
    Tailoring = "Interface\\Icons\\Trade_Tailoring",
    Cooking = "Interface\\Icons\\INV_Misc_Food_15",
    ["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    Mining = "Interface\\Icons\\Trade_Mining",
    Herbalism = "Interface\\Icons\\Spell_Nature_NatureTouchGrow",
    Fishing = "Interface\\Icons\\Trade_Fishing",
    Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    Jewelcrafting = "Interface\\Icons\\INV_Misc_Gem_02",
}
function Skin.ProfessionIcon(prof) return Skin.PROFESSION_ICON[prof] or "Interface\\Icons\\INV_Misc_QuestionMark" end

local forceVanilla = 0
function Skin.On()
    if forceVanilla > 0 then return false end -- LOCAL MODIFICATION (see Skin.Vanilla)
    -- LOCAL MODIFICATION: the game's own look everywhere unless you pick the leather one
    -- (Settings > Window > Look); it used to be leather unless you picked "classic"
    return ns.db and ns.db.settings and ns.db.settings.look == "leather" or false
end

-- LOCAL MODIFICATION: build something in the game's own look (its red buttons, plain lists, no
-- leather), for what sits inside the game's own windows (auction house tabs, profession window).
-- fn(...) runs with the skin switched off; frames built inside keep that look.
function Skin.Vanilla(fn, ...)
    forceVanilla = forceVanilla + 1
    local res = { pcall(fn, ...) }
    forceVanilla = forceVanilla - 1
    if not res[1] then error(res[2], 0) end
    return unpack(res, 2)
end

local function Color(c, a) return c[1], c[2], c[3], a or 1 end
Skin.Color = Color

-- Tiled leather behind a frame (plus a soft dark edge)
function Skin.Leather(frame, alpha)
    local t = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetAllPoints()
    t:SetTexture(MEDIA .. "leather", "REPEAT", "REPEAT")
    if t.SetHorizTile then t:SetHorizTile(true); t:SetVertTile(true) end
    t:SetAlpha(alpha or 1)
    frame.leather = t
    -- vignette: darker edges, like a lit panel
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local v = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        v:SetTexture(Skin.WHITE)
        if side == "TOP" or side == "BOTTOM" then
            v:SetPoint(side .. "LEFT"); v:SetPoint(side .. "RIGHT"); v:SetHeight(40)
        else
            v:SetPoint("TOP" .. side); v:SetPoint("BOTTOM" .. side); v:SetWidth(40)
        end
        Skin.Gradient(v, (side == "TOP" or side == "BOTTOM") and "VERTICAL" or "HORIZONTAL",
            { 0, 0, 0, (side == "BOTTOM" or side == "LEFT") and 0.55 or 0 }, { 0, 0, 0, (side == "BOTTOM" or side == "LEFT") and 0 or 0.55 })
    end
    return t
end

-- Gradient on a texture (works on old and new clients)
function Skin.Gradient(tex, orient, from, to)
    if tex.SetGradient and CreateColor then
        local ok = pcall(tex.SetGradient, tex, orient, CreateColor(unpack(from)), CreateColor(unpack(to)))
        if ok then return end
    end
    if tex.SetGradientAlpha then pcall(tex.SetGradientAlpha, tex, orient, unpack(from), unpack(to)) end
end

-- Gold rim around a frame (BackdropTemplate frames)
Skin.RIM = { edgeFile = Skin.WHITE, edgeSize = 1 }
-- A horizontal line fading out to the right (under headings)
function Skin.FadeLine(parent, height)
    local l = parent:CreateTexture(nil, "ARTWORK")
    l:SetTexture(Skin.WHITE)
    l:SetHeight(height or 1)
    Skin.Gradient(l, "HORIZONTAL", { Skin.C.rim[1], Skin.C.rim[2], Skin.C.rim[3], 0.9 }, { Skin.C.rim[1], Skin.C.rim[2], Skin.C.rim[3], 0 })
    return l
end

-- Section heading: big gold text with a fading line after it
function Skin.Heading(parent, text)
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(22)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    h.text:SetPoint("LEFT", 0, 0)
    h.text:SetTextColor(Color(Skin.C.gold))
    h.text:SetText(ns.Tr(text))
    h.line = Skin.FadeLine(h)
    h.line:SetPoint("LEFT", h.text, "RIGHT", 10, 0)
    h.line:SetPoint("RIGHT", 0, 0)
    function h:SetText(t) self.text:SetText(t) end
    return h
end

-- A tile: dark panel with a bronze rim (for cards on Home and Professions)
function Skin.Tile(parent)
    local t = CreateFrame("Button", nil, parent, "BackdropTemplate")
    if t.SetBackdrop then
        t:SetBackdrop({ bgFile = MEDIA .. "btn", edgeFile = Skin.WHITE, edgeSize = 1 })
        t:SetBackdropColor(0.75, 0.68, 0.60, 0.95)
        t:SetBackdropBorderColor(Color(Skin.C.line, 0.95))
    end
    local hl = t:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.9, 0.66, 0.22, 0.08)
    return t
end

-- Icon with a thin dark frame (game icons look right with their edges trimmed)
function Skin.Icon(parent, size, tex)
    local i = parent:CreateTexture(nil, "ARTWORK")
    i:SetSize(size, size)
    i:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    if tex then i:SetTexture(tex) end
    local b = parent:CreateTexture(nil, "BORDER")
    b:SetPoint("TOPLEFT", i, -1, 1)
    b:SetPoint("BOTTOMRIGHT", i, 1, -1)
    b:SetColorTexture(Color(Skin.C.line, 1))
    i.border = b
    return i
end

-- Gold-rimmed button (used by Widgets.Button when the new look is on)
function Skin.StyleButton(b)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = MEDIA .. "btn", edgeFile = Skin.WHITE, edgeSize = 1 })
        b:SetBackdropColor(1, 1, 1, 1)
        b:SetBackdropBorderColor(Color(Skin.C.rim, 1))
    end
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", 4, 0)
    fs:SetPoint("RIGHT", -4, 0)
    fs:SetWordWrap(false)
    b:SetFontString(fs)
    b:SetNormalFontObject("GameFontNormal")
    b:SetHighlightFontObject("GameFontHighlight")
    b:SetDisabledFontObject("GameFontDisable")
    b:SetPushedTextOffset(1, -1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 1, -1)
    hl:SetPoint("BOTTOMRIGHT", -1, 1)
    hl:SetColorTexture(1, 0.85, 0.4, 0.14)
    b.Text = b.Text or fs
    b:HookScript("OnDisable", function(self) if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0.35, 0.33, 0.30, 1) end end)
    b:HookScript("OnEnable", function(self) Skin.SetActive(self, self.gcfActive) end)
end

-- Selected look for toggle buttons (mode pickers, view switches)
function Skin.SetActive(b, on)
    b.gcfActive = on and true or false
    if not b.SetBackdrop or not Skin.On() then return end
    b:SetBackdrop({ bgFile = MEDIA .. (on and "btn_on" or "btn"), edgeFile = Skin.WHITE, edgeSize = 1 })
    b:SetBackdropColor(1, 1, 1, 1)
    if b:IsEnabled() then b:SetBackdropBorderColor(Color(on and Skin.C.bright or Skin.C.rim, 1)) end
end
