-- Steamwheedle Market: a larger profession window you can resize
--
-- LOCAL MODIFICATION (personal copy, 2026-12-03; not part of the official GoldCraftForever).
-- The game's profession window has a fixed size, and its recipe list is narrow: with the cost,
-- sale price, profit and sells-a-day tag on each row there was little left for the recipe's name.
--
--   Size:    the window opens larger than the game makes it. The extra width all goes to the
--            recipe list (names and tags side by side); the extra height makes the list and the
--            recipe panel taller.
--   Resize:  drag the corner at the bottom right. Right-click it for the default large size,
--            Shift + right-click for the game's own size. Never bigger than the screen allows.
--   Off:     Settings > Selling > "Larger profession window you can resize".
--
-- Keep geometry and opening state off the game frame. The existing recipe
-- OnShow hook lets us size it before revealing the first layout.
local _, ns = ...

local PS = {}
ns.ProfSize = PS

local DEFAULT_W, DEFAULT_H = 220, 100 -- extra width and height until you resize it yourself
local TICK = 0.15
local ART = "profession-background-template2" -- the window's backdrop behind the two panels
local RIM = "common-insideframe"              -- the recipe panel's border

local function S() return ns.db.settings end
local function On() return ns.db and S().profResize ~= false end

local base          -- the game's own sizes, read once before anything is changed
local applied       -- { w = , h = } of the window while our size is on
local art, rim      -- the two textures above, once found (false = looked, not there)
local grip, ticker, opening

local function Page()
    local pf = ProfessionsFrame
    local page = pf and pf.CraftingPage
    return type(page) == "table" and page or nil
end

local function Set(region, method, getter, value)
    if not (region and region[method] and region[getter]) then return end
    if math.abs((region[getter](region) or 0) - value) > 0.5 then region[method](region, value) end
end

local function FindAtlas(owner, atlas)
    if not (owner and owner.GetRegions) then return false end
    for _, r in ipairs({ owner:GetRegions() }) do
        if type(r) == "table" and type(r.GetAtlas) == "function" then
            local ok, a = pcall(r.GetAtlas, r)
            if ok and type(a) == "string" and a:lower() == atlas then return r end
        end
    end
    return false
end

local function ReadBase()
    if base then return base end
    local pf, page = ProfessionsFrame, Page()
    local list, form = page and page.RecipeList, page and page.SchematicForm
    if not (pf and list and form and list.GetWidth and form.GetHeight) then return nil end
    local w
    if type(page.GetDesiredPageWidth) == "function" then
        local ok, v = pcall(page.GetDesiredPageWidth, page)
        w = ok and tonumber(v) or nil
    end
    w = w or pf:GetWidth()
    local h, listW, formH = pf:GetHeight(), list:GetWidth(), form:GetHeight()
    if not (w and h and listW and formH) or w < 300 or h < 300 or listW < 100 or formH < 100 then return nil end
    base = { w = w, h = h, listW = listW, formH = formH }
    art = FindAtlas(page, ART)
    if art then base.artW, base.artH = art:GetSize() end
    rim = FindAtlas(form, RIM)
    if rim then base.rimH = rim:GetHeight() end
    return base
end

local function Extra()
    local e = S().profSize
    if type(e) ~= "table" then return DEFAULT_W, DEFAULT_H end
    return math.max(0, tonumber(e[1]) or 0), math.max(0, tonumber(e[2]) or 0)
end

-- Use stable screen bounds. A centered window moves its own left edge
-- when resized, so feeding those edges back into the ticker causes drift.
local function Room(pf, b)
    local es = pf:GetEffectiveScale() or 1
    if es <= 0 then es = 1 end
    local scale = (UIParent:GetEffectiveScale() or 1) / es
    local screenW = (UIParent:GetWidth() or 1024) * scale
    local screenH = (UIParent:GetHeight() or 768) * scale
    -- Leave room for the profession tabs even when the window is centered.
    return math.max(0, screenW - 120 - b.w), math.max(0, screenH - 48 - b.h)
end

local function Minimized()
    local u = ProfessionsUtil
    if type(u) == "table" and type(u.IsCraftingMinimized) == "function" then
        local ok, v = pcall(u.IsCraftingMinimized)
        return ok and v and true or false
    end
    return false
end

local function Busy(pf)
    return InCombatLockdown() and pf.IsProtected and pf:IsProtected()
end

local function Restore()
    local pf, page, b = ProfessionsFrame, Page(), base
    if not (pf and page and b and applied) then applied = nil; return end
    if Busy(pf) then return end
    Set(pf, "SetHeight", "GetHeight", b.h)
    -- the width only if it's still the one we set: the game sets its own when you change tabs
    if math.abs((pf:GetWidth() or 0) - applied.w) < 0.5 then Set(pf, "SetWidth", "GetWidth", b.w) end
    Set(page.RecipeList, "SetWidth", "GetWidth", b.listW)
    Set(page.SchematicForm, "SetHeight", "GetHeight", b.formH)
    if art and b.artW then art:SetSize(b.artW, b.artH) end
    if rim and b.rimH then Set(rim, "SetHeight", "GetHeight", b.rimH) end
    applied = nil
    if grip then grip:Hide() end
end

-- Sets the window to the game's size plus your extra. Returns the extra it could give.
function PS.Apply()
    local pf, page = ProfessionsFrame, Page()
    if not (pf and page and pf:IsShown()) then return end
    if Busy(pf) then return end
    local b = ReadBase()
    if not b then return end
    local list, form = page.RecipeList, page.SchematicForm
    -- The recipe list can disappear briefly while a profession loads.
    -- Keep the expanded dimensions through that transition.
    if opening and On() and not page:IsShown() then return end
    local want = On() and page:IsShown() and not Minimized()
    if not want then
        if applied then Restore() end
        return
    end
    if not list:IsShown() then return end
    local dw, dh = Extra()
    local roomW, roomH = Room(pf, b)
    dw, dh = math.floor(math.min(dw, roomW) + 0.5), math.floor(math.min(dh, roomH) + 0.5)
    Set(pf, "SetWidth", "GetWidth", b.w + dw)
    Set(pf, "SetHeight", "GetHeight", b.h + dh)
    Set(list, "SetWidth", "GetWidth", b.listW + dw)
    Set(form, "SetHeight", "GetHeight", b.formH + dh)
    if art and b.artW then
        local w, h = art:GetSize()
        if math.abs((w or 0) - (b.artW + dw)) > 0.5 or math.abs((h or 0) - (b.artH + dh)) > 0.5 then art:SetSize(b.artW + dw, b.artH + dh) end
    end
    if rim and b.rimH then Set(rim, "SetHeight", "GetHeight", b.rimH + dh) end
    applied = { w = b.w + dw, h = b.h + dh }
    PS.Grip()
    return dw, dh
end

-- the corner you drag: ours, on top of the window's bottom right corner
function PS.Grip()
    local pf = ProfessionsFrame
    if not pf then return end
    if not grip then
        local g = CreateFrame("Button", nil, pf)
        g:SetSize(18, 18)
        g:SetFrameStrata("DIALOG")
        g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        g:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        g:SetScript("OnMouseDown", function(self, button)
            if button ~= "LeftButton" or not base then return end
            local es = pf:GetEffectiveScale() or 1
            if es <= 0 then es = 1 end
            local x0, y0 = GetCursorPosition()
            local dw0, dh0 = (pf:GetWidth() or base.w) - base.w, (pf:GetHeight() or base.h) - base.h
            local lastX, lastY
            self:SetScript("OnUpdate", function()
                local x, y = GetCursorPosition()
                if x == lastX and y == lastY then return end
                lastX, lastY = x, y
                S().profSize = { math.max(0, dw0 + (x - x0) / es), math.max(0, dh0 - (y - y0) / es) }
                ns.SafeCall("profession size", PS.Apply)
            end)
        end)
        g:SetScript("OnMouseUp", function(self, button)
            local wasDragging = self:GetScript("OnUpdate") ~= nil
            self:SetScript("OnUpdate", nil)
            if button == "RightButton" then
                if IsShiftKeyDown() then S().profSize = { 0, 0 } else S().profSize = nil end
            elseif not wasDragging then
                return
            end
            -- keep what it could really give (the screen may have stopped it short)
            local ok, dw, dh = ns.SafeCall("profession size", PS.Apply)
            if ok and dw and S().profSize then S().profSize = { dw, dh } end
            if ns.ProfTags and ns.ProfTags.Refresh then ns.SafeCall("profession tags", ns.ProfTags.Refresh) end
        end)
        g:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
        g:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:AddLine(ns.Tr("Resize"))
            GameTooltip:AddLine(ns.Tr("Drag to make the profession window bigger or smaller: wider gives the recipe list more room, taller shows more recipes."), 1, 1, 1, true)
            GameTooltip:AddLine(ns.Tr("Right-click: the default large size. Shift + right-click: the game's own size."), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        g:SetScript("OnLeave", GameTooltip_Hide)
        grip = g
    end
    if not grip:GetPoint(1) then grip:SetPoint("BOTTOMRIGHT", pf, "BOTTOMRIGHT", -3, 3) end
    if not grip:IsShown() then grip:Show() end
end

local function Watch()
    if ticker then return ns.SafeCall("profession size", PS.Apply) end
    ticker = C_Timer.NewTicker(TICK, function()
        local pf = ProfessionsFrame
        if not (pf and pf:IsShown()) then ticker:Cancel(); ticker = nil; return end
        ns.SafeCall("profession size", PS.Apply)
    end)
    ns.SafeCall("profession size", PS.Apply)
end

-- Only a real frame opening gets a transition. Profession changes and recipe
-- updates on an already visible window must never blank it again.
local function Reveal(request)
    if opening ~= request then return end
    opening = nil
    local pf = request.frame
    if pf:GetAlpha() == 0 then pf:SetAlpha(request.alpha) end
end

function PS.EndOpen()
    if opening then Reveal(opening) end
end

function PS.BeginOpen(pf)
    if opening or not On() or Busy(pf) or Minimized() or not Page() then return end
    local request = { frame = pf, alpha = pf:GetAlpha() }
    if request.alpha <= 0 then return end
    opening = request
    -- Fail open even if the recipe list never appears or a layout pass fails.
    C_Timer.After(0.12, function() Reveal(request) end)
    pf:SetAlpha(0)
    Watch()
    local passes = 0
    local function Settle()
        if opening ~= request then return end
        local ok, width = ns.SafeCall("profession size", PS.Apply)
        passes = passes + 1
        if not ok or not On() or not pf:IsShown() or (width and passes >= 2) then
            Reveal(request)
        else
            C_Timer.After(0, Settle)
        end
    end
    C_Timer.After(0, Settle)
end

ns.On("TRADE_SKILL_SHOW", function()
    Watch()
    -- again once the game has finished laying the window out for this profession
    C_Timer.After(0, function() ns.SafeCall("profession size", PS.Apply) end)
end)
ns.Listen("SETTINGS_CHANGED", function() if ticker then ns.SafeCall("profession size", PS.Apply) end end)
