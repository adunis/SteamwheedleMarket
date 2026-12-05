-- GoldCraftForever: a small line + bar chart drawn with plain textures and lines
--   chart:SetData({ days = { day, ... },                       -- x axis, oldest first
--                   lines = { { label, r, g, b, values = { [day] = number } }, ... },  -- left scale (money)
--                   bars = { [day] = number }, barLabel = "sold/day" })             -- right scale
-- A line with mine = true (your own sales) is drawn thinner with bigger dots; extra[day] adds
-- lines to that day's hover.
local _, ns = ...
local W = ns.Widgets

local PAD_L, PAD_R, PAD_T, PAD_B = 56, 56, 10, 18

function W.Chart(parent)
    local c = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if c.SetBackdrop then
        c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        c:SetBackdropColor(0, 0, 0, 0.45)
        c:SetBackdropBorderColor(0.37, 0.29, 0.16, 0.95)
    end
    c.pool = { lines = {}, tex = {}, text = {} }
    local used = { lines = 0, tex = 0, text = 0 }

    local function Line()
        used.lines = used.lines + 1
        local l = c.pool.lines[used.lines]
        if not l then
            l = c.CreateLine and c:CreateLine(nil, "ARTWORK") or nil
            c.pool.lines[used.lines] = l or false
        end
        return l or nil
    end
    local function Tex(layer)
        used.tex = used.tex + 1
        local t = c.pool.tex[used.tex]
        if not t then t = c:CreateTexture(nil, layer or "ARTWORK"); c.pool.tex[used.tex] = t end
        t:SetDrawLayer(layer or "ARTWORK")
        t:Show()
        return t
    end
    local function Text(justify)
        used.text = used.text + 1
        local fs = c.pool.text[used.text]
        if not fs then fs = W.FS(c, "GameFontDisableSmall"); c.pool.text[used.text] = fs end
        fs:SetJustifyH(justify or "LEFT")
        fs:ClearAllPoints()
        fs:Show()
        return fs
    end

    function c:Draw()
        for k in pairs(used) do used[k] = 0 end
        local data = self.data
        local w, h = (self:GetWidth() or 400) - PAD_L - PAD_R, (self:GetHeight() or 150) - PAD_T - PAD_B
        self.geo = nil
        if data and #data.days >= 1 and w > 20 and h > 20 then
            local days = data.days
            local function X(i) return PAD_L + (#days == 1 and w / 2 or (i - 1) / (#days - 1) * w) end
            self.geo = { X = X, n = #days, h = h }
            -- scales
            local lo, hi
            for _, ln in ipairs(data.lines or {}) do
                for _, v in pairs(ln.values) do lo = math.min(lo or v, v); hi = math.max(hi or v, v) end
            end
            local barMax = 0
            for _, v in pairs(data.bars or {}) do barMax = math.max(barMax, v) end
            -- bars (right scale)
            if barMax > 0 then
                local bw = math.max(3, math.min(24, w / #days * 0.6))
                for i, day in ipairs(days) do
                    local v = data.bars[day]
                    if v and v > 0 then
                        local t = Tex("BORDER")
                        t:SetColorTexture(0.37, 0.56, 0.27, 0.7)
                        t:SetSize(bw, math.max(1, v / barMax * h))
                        t:ClearAllPoints()
                        t:SetPoint("BOTTOM", self, "BOTTOMLEFT", X(i), PAD_B)
                    end
                end
                local top = Text("LEFT"); top:SetPoint("TOPLEFT", self, "TOPRIGHT", -PAD_R + 4, -PAD_T)
                top:SetText("|cff73cc59" .. math.floor(barMax + 0.5) .. "|r")
                local lbl = Text("LEFT"); lbl:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -2)
                lbl:SetText("|cff73cc59" .. (data.barLabel or "") .. "|r")
            end
            -- price lines (left scale)
            if lo and hi then
                if hi == lo then lo, hi = lo * 0.9, hi * 1.1 + 1 end
                local function Y(v) return PAD_B + (v - lo) / (hi - lo) * h end
                for _, ln in ipairs(data.lines) do
                    local prevX, prevY
                    for i, day in ipairs(days) do
                        local v = ln.values[day]
                        if v then
                            local x, y = X(i), Y(v)
                            if prevX then
                                local l = Line()
                                if l then
                                    l:SetThickness(ln.mine and 1 or 2)
                                    l:SetColorTexture(ln.r, ln.g, ln.b, 0.95)
                                    l:SetStartPoint("BOTTOMLEFT", self, prevX, prevY)
                                    l:SetEndPoint("BOTTOMLEFT", self, x, y)
                                    l:Show()
                                end
                            end
                            local dot = Tex("OVERLAY")
                            dot:SetColorTexture(ln.r, ln.g, ln.b, 1)
                            dot:SetSize(ln.mine and 8 or 5, ln.mine and 8 or 5)
                            dot:ClearAllPoints()
                            dot:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                            prevX, prevY = x, y
                        end
                    end
                end
                local top = Text("RIGHT"); top:SetPoint("TOPRIGHT", self, "TOPLEFT", PAD_L - 4, -PAD_T)
                top:SetText(ns.MoneyShort(hi, true))
                local bottom = Text("RIGHT"); bottom:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", PAD_L - 4, PAD_B)
                bottom:SetText(ns.MoneyShort(lo, true))
            end
            -- dates
            local first = Text("LEFT"); first:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", PAD_L - 10, 3)
            first:SetText(ns.Time.Label(days[1]))
            local last = Text("RIGHT"); last:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", PAD_L + w + 10, 3)
            last:SetText(ns.Time.Label(days[#days]))
        else
            local t = Text("CENTER"); t:SetPoint("CENTER")
            t:SetText(self.emptyText or ns.Tr("No history yet: scan the auction house on a few different days."))
        end
        for i = used.lines + 1, #c.pool.lines do if c.pool.lines[i] then c.pool.lines[i]:Hide() end end
        for i = used.tex + 1, #c.pool.tex do c.pool.tex[i]:Hide() end
        for i = used.text + 1, #c.pool.text do c.pool.text[i]:Hide() end
    end

    function c:SetData(data) self.data = data; self:Draw(); if self.hoverIndex then self.hoverIndex = nil; self:Hover() end end

    -- Hover: a guide line on the nearest day and a tooltip with every value for that day
    local guide = c:CreateTexture(nil, "OVERLAY")
    guide:SetColorTexture(1, 0.82, 0.3, 0.35)
    guide:SetWidth(1)
    guide:Hide()
    local function Money(v)
        if v < 0 then return "-" .. ns.Money(-v) end
        return ns.Money(v)
    end
    local function Number(v)
        if math.abs(v - math.floor(v)) < 0.05 then return tostring(math.floor(v + 0.5)) end
        return string.format("%.1f", v)
    end
    function c:Hover()
        local geo, data = self.geo, self.data
        if not geo or not data or not self:IsMouseOver() then guide:Hide(); GameTooltip:Hide(); self.hoverIndex = nil; return end
        local scale = self:GetEffectiveScale() or 1
        local cx = (GetCursorPosition()) / scale - (self:GetLeft() or 0)
        local best, bestD
        for i = 1, geo.n do
            local d = math.abs(geo.X(i) - cx)
            if not bestD or d < bestD then best, bestD = i, d end
        end
        if not best or best == self.hoverIndex then return end
        self.hoverIndex = best
        local day = data.days[best]
        guide:ClearAllPoints()
        guide:SetPoint("BOTTOM", self, "BOTTOMLEFT", geo.X(best), PAD_B)
        guide:SetHeight(geo.h)
        guide:Show()
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText(ns.Time.Label(day), 1, 0.82, 0)
        local any = false
        for _, ln in ipairs(data.lines or {}) do
            local v = ln.values[day]
            if v then
                any = true
                local fmt = data.lineFormat or Money
                GameTooltip:AddDoubleLine(ns.Tr(ln.label or ""), fmt(v), ln.r, ln.g, ln.b, 1, 1, 1)
            end
        end
        -- extra lines for this day: data.extra[day] = { { label, value, r, g, b }, ... }
        for _, x in ipairs(data.extra and data.extra[day] or {}) do
            any = true
            GameTooltip:AddDoubleLine(x[1], x[2], x[3] or 1, x[4] or 1, x[5] or 1, 1, 1, 1)
        end
        local b = data.bars and data.bars[day]
        if b then
            any = true
            local fmt = data.barFormat or Number
            GameTooltip:AddDoubleLine(ns.Tr(data.barName or data.barLabel or ""), fmt(b), 0.45, 0.8, 0.35, 1, 1, 1)
        end
        if not any then GameTooltip:AddLine(ns.Tr("No data for this day."), 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end
    c:EnableMouse(true)
    c:SetScript("OnEnter", function(self) self.hoverIndex = nil; self:SetScript("OnUpdate", self.Hover) end)
    c:SetScript("OnLeave", function(self) self:SetScript("OnUpdate", nil); self.hoverIndex = nil; guide:Hide(); GameTooltip:Hide() end)
    c:SetScript("OnSizeChanged", function() c:Draw() end)
    return c
end
