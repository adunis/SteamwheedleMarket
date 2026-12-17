local _, ns = ...
local W = ns.Widgets
local Tracker = {}
ns.WritTracker = Tracker
local frame
local tiers = {"Journeyman", "Expert", "Artisan"}
local modes = {"Completed", "Remaining", "All writs"}
local mode, tier, query = "Completed", "All", ""

-- This view uses quest history directly, without needing any auction scans.
local function Refresh()
    local f = frame
    if not f or not f:IsShown() then return end
    local rows, counts = {}, {}
    local function count(k, done)
        local c = counts[k] or {done=0, total=0}
        c.total = c.total + 1
        if done then c.done = c.done + 1 end
        counts[k] = c
    end
    for id, rec in pairs(ns.WP.Writs) do
        local done = ns.Favor.WritDone(rec.q)
        count("All", done)
        count(rec.tier, done)
        if (tier == "All" or tier == rec.tier) and (mode == "All writs" or (mode == "Completed") == done) then
            local c = ns.WP.Customers[tostring(id)] or ns.WP.Customers[rec.c]
            local npc = (c and c.npc) or rec.c or ""
            if query == "" or (rec.name .. " " .. npc):lower():find(query, 1, true) then
                rows[#rows+1] = {id=id, name=rec.name, tier=rec.tier, npc=npc, done=done, req=rec.req}
            end
        end
    end
    local all = counts.All
    f.progress:SetText(string.format("%s    |cff87ebaa%d / %d completed|r    %d remaining",
        UnitName("player") or "", all.done, all.total, all.total-all.done))
    for k,b in pairs(f.tiers) do
        local c = counts[k]
        b:SetText(string.format("%s  %d/%d", k, c.done, c.total))
        b:SetEnabled(k ~= tier)
    end
    for k,b in pairs(f.modes) do b:SetEnabled(k ~= mode) end
    f.list:SetItems(rows)
    f.footer:SetText(string.format("%d shown    /    %s    /    %s", #rows, tier, mode))
end

local function Create()
    local f = W.Window("SteamwheedleWritTracker", 596, 464, "Writ Tracker", "DIALOG")
    table.insert(UISpecialFrames, "SteamwheedleWritTracker")
    f.progress = W.FS(f, "GameFontHighlightSmall", "RIGHT")
    f.progress:SetPoint("TOPRIGHT", -34, -10)
    f.tiers, f.modes = {}, {}
    for i,k in ipairs({"All", unpack(tiers)}) do
        local b = W.Button(f, 138, k, function() tier=k; f.list.offset=0; Refresh() end)
        b:SetPoint("TOPLEFT", 13+(i-1)*144, -34)
        f.tiers[k] = b
    end
    for i,k in ipairs(modes) do
        local b = W.Button(f, 100, k, function() mode=k; f.list.offset=0; Refresh() end)
        b:SetPoint("TOPLEFT", 13+(i-1)*105, -64)
        f.modes[k] = b
    end
    local label = W.FS(f, "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 346, -69)
    label:SetText("Search")
    f.search = W.EditBox(f, 182, "", function(text)
        query = text:lower()
        if f.list then f.list.offset=0; Refresh() end
    end)
    f.search:SetPoint("TOPRIGHT", -14, -65)
    f.list = W.ListView(f, {
        {key="name", title="Writ", flex=true, justify="LEFT", asc=true, sort=function(r) return r.name end},
        {key="tier", title="Tier", width=90, justify="LEFT", asc=true, sort=function(r) return r.tier end},
        {key="npc", title="Customer", width=144, justify="LEFT", asc=true, sort=function(r) return r.npc end},
        {key="state", title="Status", width=82, sort=function(r) return r.done and 1 or 0 end},
    }, {
        rowHeight=22, sortState={key="name",desc=false},
        icon=function(r) return ns.ItemIcon(r.req) or 134400 end,
        fill=function(row,r)
            row.cols.name:SetText(r.name)
            row.cols.tier:SetText(r.tier)
            row.cols.npc:SetText(r.npc)
            row.cols.state:SetText(r.done and "|cff87ebaaCompleted|r" or "|cffffcf70Remaining|r")
        end,
        onEnter=function(row,r)
            GameTooltip:SetOwner(row,"ANCHOR_RIGHT")
            GameTooltip:SetText("Craftsman's Writ: "..r.name)
            GameTooltip:AddLine(r.tier.."  /  "..r.npc,1,1,1)
            GameTooltip:AddLine(r.done and "Completed on this character." or "Not yet turned in.",1,.82,.4)
            GameTooltip:Show()
        end,
        emptyText=function()
            if query ~= "" then return "No writs match your search." end
            return mode == "Completed" and "No completed writs here yet." or "No writs remaining in this tier."
        end,
    })
    f.list:SetPoint("TOPLEFT", 14, -98)
    f.list:SetPoint("BOTTOMRIGHT", -15, 32)
    f.footer = W.FS(f, "GameFontDisableSmall")
    f.footer:SetPoint("BOTTOMLEFT", 15, 11)
    f:HookScript("OnHide", function() f.search:ClearFocus() end)
    return f
end

function Tracker.Show()
    if not ns.db then return end
    frame = frame or Create()
    frame:Show()
    frame:Raise()
    Refresh()
end
function Tracker.Toggle()
    if frame and frame:IsShown() then frame:Hide() else Tracker.Show() end
end
ns.Listen("FAVOR_UPDATED", Refresh)
ns.On("PLAYER_ENTERING_WORLD", Refresh)
SLASH_SWM_WRITTRACKER1 = "/writtracker"
SlashCmdList.SWM_WRITTRACKER = Tracker.Toggle
