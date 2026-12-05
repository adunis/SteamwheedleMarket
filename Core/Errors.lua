-- GoldCraftForever: error catcher
--
-- GoldCraftForever's own event handlers, internal messages, startup steps, slash commands and
-- button clicks run through ns.SafeCall. When one of them fails, the addon keeps running and the
-- error is kept (db.errors, the last 20 different ones) with a short trace, the version, the game
-- build, when it happened and how many times. The first error of a session prints one chat line.
-- /swm errors and the Support page show them, ready to copy into a CurseForge comment.
-- Only GoldCraftForever's own code is caught: other addons and BugSack are left alone.
local ADDON, ns = ...

local E = {}
ns.Errors = E

E.MAX = 20
local pending = {}    -- errors before the saved data is loaded
local toldThisSession = false
local busy = false    -- never report an error raised while reporting one

local function Trace(err)
    local stack = type(debugstack) == "function" and debugstack(2, 10, 2) or ""
    return { msg = tostring(err), stack = stack }
end

local function Build()
    if type(GetBuildInfo) == "function" then
        local v, b = GetBuildInfo()
        return (v or "?") .. " (" .. tostring(b or "?") .. ")"
    end
    return "?"
end
E.Build = Build

local function Store(where, info)
    local list = ns.db and ns.db.errors
    if not list then pending[#pending + 1] = { where = where, info = info, t = time() }; return end
    -- the same error in the same place counts up instead of filling the list
    local msg = info.msg:gsub("^Interface[/\\]AddOns[/\\]", "")
    for _, e in ipairs(list) do
        if e.where == where and e.msg == msg then
            e.count, e.last, e.v = (e.count or 1) + 1, time(), ns.VERSION
            return e
        end
    end
    local e = { where = where, msg = msg, stack = info.stack, v = ns.VERSION, build = Build(), first = time(), last = time(), count = 1 }
    table.insert(list, 1, e)
    while #list > E.MAX do table.remove(list) end
    return e
end

function E.Report(where, info)
    if busy then return end
    busy = true
    pcall(function()
        if type(info) ~= "table" then info = { msg = tostring(info), stack = "" } end
        Store(where, info)
        if not toldThisSession and ns.Print then
            toldThisSession = true
            ns.Print("|cffff5555Something went wrong|r (" .. tostring(where) .. "). The addon keeps running. Type |cffffff00/swm errors|r to see it and copy it for a bug report.")
        end
        if ns.Fire and ns.db then ns.Fire("ERRORS_UPDATED") end
    end)
    busy = false
end

-- Things the game stops GoldCraftForever from doing (usually in combat) and errors raised in
-- our code outside SafeCall are kept too, so they can be looked at later with /swm errors.
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_ACTION_BLOCKED")
    f:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    f:SetScript("OnEvent", function(_, event, addon, what)
        if addon ~= ADDON then return end
        E.Report(event == "ADDON_ACTION_FORBIDDEN" and "game forbade" or "game blocked",
            { msg = "the game stopped " .. tostring(what) .. (InCombatLockdown and InCombatLockdown() and " (in combat)" or ""),
              stack = (debugstack and debugstack(2, 8, 0)) or "" })
    end)
end

-- Errors in our code that the game shows (from timers, hooks and frame scripts the game runs
-- directly) are kept too, then shown as usual. The game's handler is wrapped, never replaced.
-- Checked again after login, in case something set a new handler after we loaded.
local wrapped
function E.HookErrorHandler()
    if type(geterrorhandler) ~= "function" or type(seterrorhandler) ~= "function" then return false end
    local current = geterrorhandler()
    if current == wrapped then return true end
    local original = current
    wrapped = function(msg, ...)
        if not busy and tostring(msg):find(ADDON, 1, true) then
            pcall(E.Report, "game", { msg = tostring(msg), stack = (debugstack and debugstack(3, 10, 0)) or "" })
        end
        if original then return original(msg, ...) end
    end
    seterrorhandler(wrapped)
    return true
end
E.HookErrorHandler()
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function() E.HookErrorHandler() end)
end

-- LOCAL MODIFICATION (2026-12-03): faster, and measured.
--   Every event and message runs through here, so it used to make a new function and a new table
--   on every call (lots of garbage while bags, casts and the auction house fire events). The
--   game's xpcall takes the arguments itself, so neither is needed any more.
--   E.perf[where] = { n = calls, ms = total, max = longest } for this session: /swm perf.
E.perf = {}
local clock = debugprofilestop
local function Perf(where, t0)
    local ms = clock() - t0
    local p = E.perf[where]
    if not p then p = { n = 0, ms = 0, max = 0 }; E.perf[where] = p end
    p.n, p.ms = p.n + 1, p.ms + ms
    if ms > p.max then p.max = ms end
end
local function Finish(where, t0, ok, ...)
    if t0 and type(where) == "string" then Perf(where, t0) end
    if not ok then
        E.Report(where, (...))
        return false
    end
    return true, ...
end
local XARGS = select(2, xpcall(function(a) return a end, Trace, 42)) == 42

-- Runs fn(...) and returns ok, results. A failure is reported under `where`.
function ns.SafeCall(where, fn, ...)
    local t0 = clock and clock()
    if XARGS then return Finish(where, t0, xpcall(fn, Trace, ...)) end
    local n, args = select("#", ...), { ... }
    return Finish(where, t0, xpcall(function() return fn(unpack(args, 1, n)) end, Trace))
end

-- /swm perf: where the time went this session, the most first
function E.PerfReport(reset)
    if reset then wipe(E.perf); ns.Print("Timings cleared."); return end
    local list = {}
    for where, p in pairs(E.perf) do list[#list + 1] = { where = where, n = p.n, ms = p.ms, max = p.max } end
    table.sort(list, function(a, b) return a.ms > b.ms end)
    ns.Print("Time spent this session (most first; nested parts are counted in their caller too):")
    for i = 1, math.min(15, #list) do
        local p = list[i]
        print(string.format("   %s: %.0f ms in %d calls (longest %.0f ms)", p.where, p.ms, p.n, p.max))
    end
    if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
        UpdateAddOnMemoryUsage()
        print(string.format("   memory: %.1f MB", (GetAddOnMemoryUsage(ADDON) or 0) / 1024))
    end
    print("   /swm perf reset starts over.")
end

-- Wraps a function so every call is safe (for button clicks and the like)
function ns.Safe(where, fn)
    if type(fn) ~= "function" then return fn end
    return function(...) return ns.SafeCall(where, fn, ...) end
end

function E.List() return (ns.db and ns.db.errors) or {} end
function E.Count() return #E.List() end
function E.Clear()
    if ns.db then ns.db.errors = {} end
    ns.Fire("ERRORS_UPDATED")
end

-- every kept error as plain text, newest first, for copying
function E.Text()
    local list = E.List()
    if #list == 0 then return "No errors recorded." end
    local out = {}
    for i, e in ipairs(list) do
        out[#out + 1] = string.format("#%d  %s  (x%d, last %s, v%s, game %s)", i, e.where or "?", e.count or 1,
            date("%Y-%m-%d %H:%M", e.last or e.first or 0), e.v or "?", e.build or "?")
        out[#out + 1] = "  " .. (e.msg or "?")
        for raw in tostring(e.stack or ""):gmatch("[^\n]+") do
            local line = raw:gsub("Interface[/\\]AddOns[/\\]GoldCraftForever[/\\]", "")
            out[#out + 1] = "    " .. line
        end
        out[#out + 1] = ""
    end
    return table.concat(out, "\n")
end

table.insert(ns.onLoad, function(db)
    db.errors = db.errors or {}
    for _, p in ipairs(pending) do Store(p.where, p.info) end
    pending = {}
end)
