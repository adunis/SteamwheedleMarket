local _, ns = ...
local W, P = ns.Widgets, ns.InventoryPlan
local frame

local function create()
    local f = W.Window("SWMInventoryPlan", 600, 480, "Inventory", "DIALOG")
    frame = f
    local function place(widget, x, y)
        widget:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
        return widget
    end
    local function label(text, x, y)
        local fs = place(W.FS(f, "GameFontNormal", "LEFT"), x, y)
        fs:SetText(text)
        return fs
    end
    local status = label("", 16, 449)
    status:SetWidth(568)
    local function say(text) status:SetText(text or "") end
    local function button(text, x, y, width, fn)
        return place(W.Button(f, width, text, fn), x, y)
    end
    local search, tag, catalog, review, sell, delete, plan, items, mode
    local area = place(W.TextArea(f, false), 20, 98)
    area:SetSize(535, 288)
    local hint = label("", 16, 72)
    local function render()
        local rows = {}
        local q = search:GetText():lower()
        for _, it in ipairs(items or {}) do
            local s = it.name .. " " .. it.id .. " " .. (P.Tag(it.id) or "")
            if s:lower():find(q, 1, true) then rows[#rows+1] = it end
        end
        catalog:SetItems(rows)
    end
    local nameLabel = label("Find", 16, 107)
    search = place(W.EditBox(f, 210, "", render), 58, 103)
    local tagLabel = label("Tag", 303, 107)
    tag = place(W.EditBox(f, 220, ""), 342, 103)
    tag:SetMaxLetters(32)
    catalog = place(W.ListView(f, {
        {key="item", title="Item", flex=true, justify="LEFT"},
        {key="Bags", title="Bags", width=48}, {key="Bank", title="Bank", width=48},
        {key="Shared", title="Shared", width=60}, {key="AH", title="AH", width=40},
        {key="tag", title="Tag", width=130}
    }, {
        fill=function(row, it)
            local c = row.cols
            c.item:SetText(it.name)
            for _, k in ipairs({"Bags","Bank","Shared","AH"}) do c[k]:SetText(it[k] or "-") end
            c.tag:SetText(P.Tag(it.id) or "")
        end,
        onClick=function(it, mouse)
            local value = tag:GetText()
            if mouse == "RightButton" then value = ""
            elseif not value:find("%S") then say("Type a tag first, for example Healer.") return end
            local ok, err = P.SetTag(it.id, value)
            say(err or (it.name .. "  " .. (P.Tag(it.id) or "Tag cleared")))
            if ok then render() end
        end
    }), 16, 138)
    catalog:SetSize(568, 300)

    local function totals()
        local n, cost, d = 0, 0, 0
        for _, e in ipairs(plan or {}) do
            if not e.skip and not e.item.used then
                if e.action == "SELL" then n, cost = n+1, cost + e.item.count*e.item.vendor
                else d = d+1 end
            end
        end
        sell:SetText("Sell " .. n .. " stacks")
        sell:SetEnabled(n>0 and not f.busy)
        delete:SetText("Delete next (" .. d .. ")")
        delete:SetEnabled(d>0 and not f.busy)
        review:Refresh()
        return n, cost
    end
    review = place(W.ListView(f, {
        {key="action", title="Action", width=90, justify="LEFT"},
        {key="item", title="Item", flex=true, justify="LEFT"},
        {key="count", title="Count", width=60},
        {key="value", title="Vendor", width=124}
    }, {
        fill=function(row, e)
            local c, it = row.cols, e.item
            c.action:SetText(it.used and "Sent" or e.skip and "Skip" or e.action == "DELETE" and "|cffff5555DELETE|r" or "Sell")
            c.item:SetText(e.row .. "  " .. it.name)
            c.count:SetText(it.count)
            c.value:SetText(ns.Money(it.vendor*it.count))
        end,
        onClick=function(e)
            if not f.busy and not e.item.used then e.skip = not e.skip; totals() end
        end
    }), 16, 103)
    review:SetSize(568, 285)

    local popup = "SWM_INVENTORY_CONFIRM"
    StaticPopupDialogs[popup] = {
        text="%s", button1=ACCEPT, button2=CANCEL, timeout=0, whileDead=false, hideOnEscape=true,
        OnAccept=function(_, run) run() end,
        OnCancel=function() f.busy=false; totals() end
    }
    local function cancel()
        f.run = nil
        StaticPopup_Hide(popup)
        f.busy = false
    end
    f:HookScript("OnHide", cancel)
    local function confirm(action)
        if f.busy then return end
        local queue = {}
        for _, e in ipairs(plan) do
            if e.action == action and not e.skip and not e.item.used then
                queue[#queue+1] = e
                if action == "DELETE" then break end
            end
        end
        if not queue[1] then return end
        f.run, f.busy = queue, true
        local n, cost = totals()
        local first = queue[1].item
        local question = action == "SELL" and ("Sell " .. n .. " reviewed stacks for " .. ns.Money(cost) .. "?")
            or ("Permanently delete " .. first.count .. "x " .. first.name .. " (ID " .. first.id .. ")?")
        local function finish(message)
            f.busy, f.run = false, nil
            say(message)
            totals()
        end
        local function step(i)
            if f.run ~= queue or not f:IsShown() then return end
            local e = queue[i]
            if not e then finish("Sales submitted. Check your bags.") return end
            local ok, err = P.Execute(e)
            if not ok then finish(err) return end
            if action == "DELETE" then finish("Delete requested. Check for a game confirmation.") return end
            say("Selling " .. i .. " / " .. #queue .. "    Close to stop.")
            C_Timer.After(0.35, function()
                if f.run ~= queue then return end
                if C_Container.GetContainerItemInfo(e.item.bag, e.item.slot) then
                    finish("Sale unconfirmed. Stopped. Check your bags.")
                else step(i+1) end
            end)
        end
        if not StaticPopup_Show(popup, question, nil, function() step(1) end) then finish("Confirmation unavailable.") end
    end
    sell = button("Sell", 16, 403, 170, function() confirm("SELL") end)
    delete = button("Delete", 198, 403, 170, function() confirm("DELETE") end)
    local check
    function f:Mode(nextMode)
        cancel()
        mode = nextMode
        say()
        local tags, paste = mode=="tags", mode=="import"
        for _, widget in ipairs({nameLabel,search,tagLabel,tag,catalog}) do widget:SetShown(tags) end
        area:SetShown(paste)
        check:SetShown(paste)
        review:SetShown(mode=="review")
        sell:SetShown(mode=="review")
        delete:SetShown(mode=="review")
        if tags then
            hint:SetText("Enter a tag and click items. Right-click to clear. Tags cover all copies of an ID.")
            items = P.Catalog()
            render()
            say("Tagged items appear in Sections and are protected from cleanup sales and deletion.")
        elseif paste then
            hint:SetText("Paste the reply below. Only stacks from your latest export can be changed.")
            area.edit:SetFocus()
            say("Use the same character and session. Export again if you move items.")
        else
            hint:SetText("Click a row to skip or restore it. Selling requires a merchant. Deletion is permanent.")
            review:SetItems(plan)
            totals()
        end
    end
    check = button("Review plan", 16, 403, 154, function()
        local parsed, err = P.Review(area.edit:GetText())
        if not parsed then say(err) return end
        plan = parsed
        f:Mode("review")
    end)
    button("Item tags", 16, 35, 122, function() f:Mode("tags") end)
    button("Export for ChatGPT", 148, 35, 180, function()
        f:Mode("import")
        area.edit:SetText("")
        ns.CopyWindow.Show("Inventory export", "Ctrl+C to copy. For fresh data visit your bank and My auctions first.", P.Export())
    end)
    button("Import plan", 338, 35, 132, function() f:Mode("import") end)
end

function P.Show(mode)
    if not frame then create() end
    frame:Show()
    frame:Mode(mode or "tags")
end
