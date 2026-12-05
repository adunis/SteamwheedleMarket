-- GoldCraftForever: Support page
-- In the game's Options (AddOns > GoldCraftForever > Support) and as the Support tab of the
-- standalone Settings window (/swm support):
--   feedback link (CurseForge comments), copy debug info, the error list, About and Credits.
-- Links are shown in a box to copy, since addons can't open a browser. No donation requests:
-- Blizzard's add-on policy doesn't allow them in-game.
local _, ns = ...
local W = ns.Widgets

local S = {}
ns.Support = S

S.PAGE = ns.Tr("https://www.curseforge.com/wow/addons/goldcraftforever")
S.COMMENTS = S.PAGE .. "/comments"

S.ABOUT = ns.Tr("GoldCraftForever started as a tool for me and a few friends: one place to see all three auction houses and know what's worth crafting, ")
    .. ns.Tr("selling or gathering. It's grown from there, mostly from your ideas. I read every comment, so if something's wrong or missing, tell me. — zlee")
S.CREDITS = ns.Tr("Disenchant odds table adapted from Disenchantry (MIT License, see NOTICE). Recipe data comes from WoW Forever's game files. ")
    .. ns.Tr("Thanks to everyone who tests it, shares data with friends and sends feedback.")

-- everything useful for a bug report, in one block
function S.DebugInfo()
    local s = ns.db.settings
    local out = {}
    local function P(t) out[#out + 1] = t end
    P(ns.Tr("GoldCraftForever v") .. ns.VERSION)
    P("Skill-up overview revision: " .. tostring(ns.SkillUpOverviewRevision or "not installed") .. "; calculator: " .. tostring(ns.Leveling and type(ns.Leveling.Recommend) == "function"))
    for _, err in ipairs(ns.SkillUpOverviewErrors or {}) do P(err) end
    P(ns.Tr("Game: ") .. ns.Errors.Build() .. ns.Tr(", language ") .. (GetLocale and GetLocale() or "?") .. ns.Tr(", region ") .. ns.Region() .. ns.Tr(", ruleset ") .. tostring(s.ruleset))
    local _, class = UnitClass and UnitClass("player")
    P(ns.Tr("Character: level ") .. tostring(UnitLevel and UnitLevel("player") or "?") .. " " .. tostring(class or "?") .. ns.Tr(", faction ") .. tostring(UnitFactionGroup and UnitFactionGroup("player") or "?")
        .. ns.Tr(", trades at ") .. table.concat(ns.TradeHouses(), ", "))
    P(ns.Tr("Server time ") .. (ns.Time.isServer and ns.Tr("from the game clock") or ns.Tr("unknown (using your clock)")) .. ns.Tr(", offset ") .. string.format("%+.2f", ns.Time.Offset() / 3600) .. " h")
    local scans = {}
    for _, h in ipairs(ns.HOUSES) do
        local sc = ns.db.scans[ns.MarketKey(h)]
        scans[#scans + 1] = h .. " " .. (sc and ns.Age(sc.t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or "never")
    end
    P(ns.Tr("Scans: ") .. table.concat(scans, ", "))
    local nf = 0
    for _ in pairs(ns.db.friends or {}) do nf = nf + 1 end
    P(string.format(ns.Tr("Data: %d ledger entries, %d gold changes, %d friends, %d alerts, %d errors"), #ns.db.ledger.entries, #(ns.db.flow or {}), nf,
        (function() local n = 0; for _ in pairs(ns.db.alerts or {}) do n = n + 1 end; return n end)(), ns.Errors.Count()))
    P(string.format(ns.Tr("Settings: auto-scan %s, open on %s, short tooltips %s, I have materials %s, margin %d%%, sharing %s"),
        tostring(s.autoScan), tostring(s.openOn), tostring(s.tipCompact), tostring(s.haveMats), math.floor((s.craftMargin or 0) * 100 + 0.5), tostring(s.sharing and s.sharing.auto)))
    -- professions on this character: skill and how many learned recipes GoldCraftForever has read (0.26.3)
    local me, profs = ns.CharKey(), {}
    local knownBy = {}
    for id in pairs(ns.db.known[me] or {}) do
        local rec = ns.GetRecipe(id)
        if rec and rec.p then knownBy[rec.p] = (knownBy[rec.p] or 0) + 1 end
    end
    for prof, sk in pairs(ns.db.skills[me] or {}) do
        profs[#profs + 1] = string.format("%s %d/%d (%d learned)", prof, sk[1] or 0, sk[2] or 0, knownBy[prof] or 0)
    end
    table.sort(profs)
    P(ns.Tr("Professions: ") .. (#profs > 0 and table.concat(profs, ", ") or "none read"))
    P("Recipe browser: " .. (ns.RecipeScope() == "*" and "All characters" or (ns.RecipeScope() == me and "Current character" or "Specific alt")))
    local index = 0
    for _, key in ipairs(ns.RecipeCharacters()) do
        index = index + 1
        local counts, total = {}, 0
        for id, learned in pairs(ns.db.known[key] or {}) do
            if learned then
                total = total + 1
                local rec = ns.GetRecipe(id)
                local prof = rec and rec.p or "Unknown profession"
                counts[prof] = (counts[prof] or 0) + 1
            end
        end
        for prof in pairs(ns.db.skills[key] or {}) do counts[prof] = counts[prof] or 0 end
        local summary = {}
        for prof, count in pairs(counts) do summary[#summary + 1] = prof .. "=" .. count end
        table.sort(summary)
        local read = (ns.db.profReadByChar or {})[key]
        P("Saved character " .. index .. (key == me and " (current)" or "") .. ": " .. total .. " learned; " .. table.concat(summary, ", ")
            .. (read and ("; last read: " .. tostring(read.result) .. ", learned=" .. tostring(read.learned or "?")) or ""))
    end
    local r = ns.profRead or {}
    if r.result then
        P(string.format("Last profession window: %s, %s: %s%s", tostring(r.gameName or r.prof or "?"), ns.Age(r.t), r.result,
            r.ids and string.format(" (%d recipes, %d read, %d learned, %d without a learned flag; %s)", r.ids, r.read or 0, r.learned or 0, r.noFlag or 0, r.as ~= "" and r.as or "-") or ""))
    else
        P("Last profession window: " .. ((r.tries or 0) > 0 and "events seen, not read yet" or "none opened this session"))
    end
    if ns.skillSkips and #ns.skillSkips > 0 then P("Ignored from the game (not a profession): " .. table.concat(ns.skillSkips, ", ")) end
    local ci = ns.Companion.Info()
    P("Companion data: " .. (ci and string.format("%s, made %s, %d houses, %d prices%s", tostring(ci.by or "?"), ci.made and ns.Age(ci.made) or "?",
        ci.markets, ci.items, ci.used and "" or (ci.version ~= 1 and " (unknown version, not used)" or " (turned off in Settings)")) or "not installed"))
    -- other addons loaded (conflicts are a common cause)
    local names = {}
    local GetNum = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
    local Info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    local Loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if GetNum and Info and Loaded then
        for i = 1, GetNum() do
            local name = Info(i)
            if name and name ~= "GoldCraftForever" and Loaded(i) then names[#names + 1] = name end
        end
    end
    table.sort(names)
    P(ns.Tr("Other addons loaded (") .. #names .. "): " .. (#names > 0 and table.concat(names, ", ", 1, math.min(#names, 60)) or "none") .. (#names > 60 and ", ..." or ""))
    P("")
    P(ns.Tr("Recent errors:"))
    P(ns.Errors.Text())
    return table.concat(out, "\n")
end

function S.ShowFeedback()
    ns.CopyWindow.Show("Send feedback", ns.Tr("Leave a comment on the addon's CurseForge page. Say what you did, what you expected, and what happened. ")
        .. ns.Tr("For a bug, paste your debug info too (Support > Copy debug info)."), S.COMMENTS)
end

function S.ShowDebug()
    ns.CopyWindow.Show("Debug info", ns.Tr("Paste this with your bug report. It has the addon and game versions, your key settings, the other addons you run, and recent errors. Nothing private."),
        S.DebugInfo())
end

function S.ShowErrors()
    ns.CopyWindow.Show("Errors (" .. ns.Errors.Count() .. ")", ns.Tr("Errors GoldCraftForever ran into, newest first. The addon kept running. ")
        .. ns.Tr("Copy them into a CurseForge comment so they can be fixed."), ns.Errors.Text(), ns.Tr("Clear errors"), function()
        ns.Errors.Clear()
        ns.CopyWindow.Update(ns.Errors.Text())
        ns.Print(ns.Tr("Errors cleared."))
    end)
end

-- builds the page into `parent`; returns a refresh function
function S.Build(parent)
    local y = -8
    local function Head(text)
        local fs = W.FS(parent, "GameFontNormalLarge")
        fs:SetPoint("TOPLEFT", 12, y)
        fs:SetText(text)
        y = y - 24
    end
    local function Text(text, font)
        local fs = W.FS(parent, font or "GameFontHighlight")
        fs:SetPoint("TOPLEFT", 16, y)
        fs:SetWidth(560)
        if fs.SetWordWrap then fs:SetWordWrap(true) end
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        y = y - math.max(16, (fs.GetStringHeight and fs:GetStringHeight() or 16)) - 6
        return fs
    end
    local function Buttons(defs)
        local prev
        for _, d in ipairs(defs) do
            local b = W.Button(parent, d[2], d[1], d[3], d[1], d[4])
            if prev then b:SetPoint("LEFT", prev, "RIGHT", 8, 0) else b:SetPoint("TOPLEFT", 16, y) end
            prev = b
            d.button = b
        end
        y = y - 32
        return defs
    end

    Head(ns.Tr("Feedback and bugs"))
    Text(ns.Tr("Found a bug, or have an idea? Leave a comment on the CurseForge page: say what you did, what you expected, and what happened. Every comment gets read."))
    Buttons({
        { ns.Tr("Feedback link"), 130, S.ShowFeedback, ns.Tr("The CurseForge comments page, ready to copy into your browser.") },
        { ns.Tr("Copy debug info"), 140, S.ShowDebug, ns.Tr("Versions, key settings, other addons and recent errors, to paste with a bug report.") },
    })
    local errLine = Text("")
    local errBtns = Buttons({
        { ns.Tr("See errors"), 130, S.ShowErrors, ns.Tr("Errors GoldCraftForever ran into, ready to copy.") },
        { ns.Tr("Clear errors"), 130, function() ns.Errors.Clear(); ns.Print(ns.Tr("Errors cleared.")) end, ns.Tr("Forget the errors kept so far.") },
    })
    Text("Errors from any addon: BugSack and BugGrabber (on CurseForge) catch them with full detail, which helps too.", "GameFontDisableSmall")

    Head(ns.Tr("About"))
    Text(S.ABOUT)
    local ver = Text("")
    Buttons({
        { ns.Tr("What's new"), 130, function() if ns.WhatsNew then ns.WhatsNew.Show() end end, ns.Tr("Changes in every version.") },
        { ns.Tr("Tutorial"), 130, function() ns.UI:Show(); ns.Tutorial.Start() end, ns.Tr("The guided tour of the window.") },
        { ns.Tr("Addon page"), 130, function() ns.CopyWindow.Show("Addon page", ns.Tr("GoldCraftForever on CurseForge."), S.PAGE) end, ns.Tr("The CurseForge page, ready to copy.") },
    })

    Head(ns.Tr("Credits"))
    Text(S.CREDITS)
    Text("GoldCraftForever is all rights reserved (see LICENSE): use it and change your own copy, but please don't re-upload it. Not affiliated with Blizzard Entertainment.", "GameFontDisableSmall")

    local function Refresh()
        local n = ns.Errors.Count()
        errLine:SetText(n == 0 and (W.GREEN .. ns.Tr("No errors recorded.|r")) or (W.ORANGE .. n .. ns.Tr(" error") .. (n == 1 and "" or "s") .. ns.Tr(" recorded.|r Please send them (See errors, or Copy debug info).")))
        errBtns[2].button:SetEnabled(n > 0)
        ver:SetText(ns.Tr("Version ") .. ns.VERSION .. W.Gray(ns.Tr("   ·   /swm help for commands   ·   /swm errors   ·   /swm support")))
    end
    ns.Listen("ERRORS_UPDATED", function() if parent:IsVisible() then Refresh() end end)
    parent:HookScript("OnShow", Refresh)
    Refresh()
    return Refresh
end

-- the game's Options: AddOns > GoldCraftForever > Support
table.insert(ns.onLoad, function()
    local SP = ns.SettingsPanel
    if not (Settings and Settings.RegisterCanvasLayoutSubcategory and SP and SP.category) then return end
    local panel = CreateFrame("Frame")
    panel.name = "Support"
    S.Build(panel)
    pcall(Settings.RegisterCanvasLayoutSubcategory, SP.category, panel, "Support")
end)
