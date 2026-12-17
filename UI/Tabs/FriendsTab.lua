-- GoldCraftForever: Friends tab — share prices and more with friends who use the addon
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local F = ns.Friends

local T = { key = "friends", title = ns.Tr("Friends"), order = 7,
            tip = ns.Tr("Share auction scans, known recipes, loot sources and disenchant results with friends who also use GoldCraftForever.") }

function T:Create(p)
    local s = ns.db.settings.sharing

    self.help = W.FS(p, "GameFontHighlightSmall")
    self.help:SetPoint("TOPLEFT", 2, -2)
    self.help:SetPoint("RIGHT", 0, 0)
    self.help:SetWordWrap(true)
    self.help:SetText(ns.Tr("Add a friend by character name (same faction) or BattleTag like Name#1234 (any faction, Battle.net friends). ")
        .. ns.Tr("You both need each other on this list. Each house's newer scan wins; recipes, loot sources and disenchant results are added to yours."))

    self.nameBox = W.EditBox(p, 200, ns.Tr("Name or BattleTag#1234"), nil, function(text) F.AddFriend(text); T.nameBox:SetQuietly("") end, "InputBoxTemplate")
    self.nameBox:SetPoint("TOPLEFT", 6, -40)
    self.addBtn = W.Button(p, 70, ns.Tr("Add"), function() F.AddFriend(T.nameBox:GetText()); T.nameBox:SetQuietly("") end)
    self.addBtn:SetPoint("LEFT", self.nameBox, "RIGHT", 8, 0)
    self.removeBtn = W.Button(p, 80, ns.Tr("Remove"), function() if T.sel then F.RemoveFriend(T.sel); T.sel = nil end end, ns.Tr("Remove the selected friend and the data they shared"))
    self.removeBtn:SetPoint("LEFT", self.addBtn, "RIGHT", 6, 0)
    self.syncBtn = W.Button(p, 90, ns.Tr("Sync"), function() if T.sel then F.Sync(T.sel) end end, ns.Tr("Sync with the selected friend"), ns.Tr("They need to be online and have you on their list too."))
    self.syncBtn:SetPoint("LEFT", self.removeBtn, "RIGHT", 16, 0)
    self.syncAllBtn = W.Button(p, 90, ns.Tr("Sync all"), function() F.SyncAll() end)
    self.syncAllBtn:SetPoint("LEFT", self.syncBtn, "RIGHT", 6, 0)
    self.chkAuto = W.Check(p, ns.Tr("Sync when I log in"), function() return s.auto end, function(v) s.auto = v end)
    self.chkAuto:SetPoint("LEFT", self.syncAllBtn, "RIGHT", 12, 0)
    self.chkMats = W.Check(p, "Share my materials", function() return s.shareMats ~= false end, function(v) s.shareMats = v end,
        ns.Tr("Share my materials"), ns.Tr("Let friends see how many crafting materials you have (all your characters together), so they know who to ask. It never counts toward what they can make."))
    self.chkMats:SetPoint("LEFT", self.chkAuto.label, "RIGHT", 12, 0)

    self.list = W.ListView(p, {
        { key = "name", title = ns.Tr("Friend"), width = 170, justify = "LEFT", asc = true, sort = function(f) return f.name end },
        { key = "how", title = ns.Tr("Through"), width = 80, justify = "LEFT", sort = function(f) return f.how end },
        { key = "status", title = ns.Tr("Status"), flex = true, justify = "LEFT" },
        { key = "chars", title = ns.Tr("Their crafters"), width = 200, justify = "LEFT" },
        { key = "when", title = ns.Tr("Last data"), width = 90, sort = function(f) return f.data and f.data.t end },
    }, {
        sortState = { key = "name", desc = false },
        isSelected = function(f) return f.name == T.sel end,
        onClick = function(f) T.sel = f.name; T.list:DrawRows() end,
        emptyText = ns.Tr("No friends added yet."),
        fill = function(r, f)
            r.cols.name:SetText(f.name)
            r.cols.how:SetText(W.Gray(f.how))
            r.cols.status:SetText(F.status[f.name] or W.Gray(ns.Tr("not synced this session")))
            local chars = {}
            for n in pairs(f.data and f.data.known or {}) do chars[#chars + 1] = n end
            table.sort(chars)
            r.cols.chars:SetText(#chars > 0 and table.concat(chars, ", ") or W.Gray("-"))
            r.cols.when:SetText(f.data and ns.Age(f.data.t) or W.Gray(ns.Tr("never")))
        end,
    })
    self.list:SetPoint("TOPLEFT", 0, -70)
    self.list:SetPoint("RIGHT", 0, 0)
    self.list:SetHeight(180)

    -- export / import
    self.exHead = W.FS(p, "GameFontNormal")
    self.exHead:SetPoint("TOPLEFT", 2, -262)
    self.exHead:SetText(ns.Tr("Export / import (backup when syncing doesn't work)"))
    self.exportBtn = W.Button(p, 90, ns.Tr("Export"), function()
        local text = F.Export()
        if not text then T.exResult:SetText(W.Color(W.RED, ns.Tr("This game client can't pack data."))) return end
        T.area.edit:SetText(text)
        T.area.edit:HighlightText()
        if not ns.Gamepad.Enabled() then T.area.edit:SetFocus() end
        T.exResult:SetText(ns.Tr("Copied into the box: press Ctrl+C, then send it to your friend (") .. math.floor(#text / 1024) .. ns.Tr(" KB)."))
    end, ns.Tr("Export"), ns.Tr("Packs your scans, known recipes, loot sources and disenchant results into one long text."))
    self.exportBtn:SetPoint("TOPLEFT", 2, -282)
    self.importBtn = W.Button(p, 90, ns.Tr("Import"), function()
        T.exResult:SetText(F.Import(T.area.edit:GetText()))
        T.area.edit:SetText("")
    end, ns.Tr("Import"), ns.Tr("Paste a friend's export into the box (Ctrl+V), then click Import."))
    self.importBtn:SetPoint("LEFT", self.exportBtn, "RIGHT", 6, 0)
    self.exResult = W.FS(p, "GameFontHighlightSmall")
    self.exResult:SetPoint("LEFT", self.importBtn, "RIGHT", 12, 0)
    self.exResult:SetPoint("RIGHT", 0, 0)

    local box = W.Panel(p, 0.4)
    box:SetPoint("TOPLEFT", 0, -310)
    box:SetPoint("BOTTOMRIGHT", 0, 0)
    self.area = W.TextArea(box)
    self.area:SetPoint("TOPLEFT", 8, -8)
    self.area:SetPoint("BOTTOMRIGHT", -28, 8)
end

function T:Draw()
    self.chkAuto:Refresh(); self.chkMats:Refresh()
    local list = {}
    for _, name in ipairs(F.List()) do
        list[#list + 1] = { name = name, how = name:find("#", 1, true) and "Battle.net" or "Whisper", data = ns.db.friends[name] }
    end
    self.list:SetItems(list)
    self.removeBtn:SetEnabled(self.sel ~= nil)
    self.syncBtn:SetEnabled(self.sel ~= nil)
    if not ns.Serializer.Available() then
        self.exResult:SetText(W.Color(W.RED, ns.Tr("This game client is missing C_EncodingUtil, so sharing can't work.")))
    end
end

UI.RegisterTab(T)
