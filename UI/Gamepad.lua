-- Controller support for Forever's Gamepad UI. No overrides or saved bindings.
local _, ns = ...
local Pad = {}
ns.Gamepad = Pad
function Pad.Enabled()
    if InputUtil and InputUtil.IsGamepadUIEnabled then return InputUtil.IsGamepadUIEnabled() end
    return C_CVar and C_CVar.GetCVar and C_CVar.GetCVar("InputDeviceInterfaceStyle") == "1"
end

local A, B = GAMEPAD_FACE_BOTTOM or "PAD1", GAMEPAD_FACE_RIGHT or "PAD2"
local X, Y = GAMEPAD_FACE_LEFT or "PAD3", GAMEPAD_FACE_TOP or "PAD4"
local directions = {PADDUP={0,1}, PADDDOWN={0,-1}, PADDLEFT={-1,0}, PADDRIGHT={1,0}}
local function visible(f)
    return f and not (f.IsForbidden and f:IsForbidden()) and f:IsVisible()
end
local function available(f)
    return visible(f) and not (f.IsProtected and f:IsProtected()) and
        (not f.IsEnabled or f:IsEnabled()) and (not f.GetAlpha or f:GetAlpha() > 0)
end

-- Compare screen-space rectangles, including windows with a custom UI scale.
local function rect(f)
    local x,y = f:GetCenter()
    if not x or not y then return end
    local s = f:GetEffectiveScale()
    return x*s, y*s, f:GetWidth()*s/2, f:GetHeight()*s/2
end
local function collect(f, list, clip)
    if not visible(f) or f:GetAlpha() == 0 then return end
    local kind = f:GetObjectType()
    if kind == "ScrollFrame" then clip = f end
    local control = kind == "EditBox" or kind == "Slider" or
        (f:IsObjectType("Button") and (f:GetScript("OnClick") or f:GetScript("OnEnter"))) or
        (kind == "Frame" and f:GetScript("OnMouseUp") and f:GetScript("OnEnter"))
    if control and available(f) and (not f.IsMouseEnabled or f:IsMouseEnabled()) then
        local x,y,w,h = rect(f)
        local inside = x and w > 0 and h > 0
        if inside and clip then
            local cx,cy,cw,ch = rect(clip)
            inside = cx and math.abs(y-cy) <= ch and math.abs(x-cx) <= cw
        end
        if inside then list[#list+1] = {f=f,x=x,y=y,w=w,h=h} end
    end
    if kind ~= "Slider" and kind ~= "EditBox" then
        for _, child in ipairs({f:GetChildren()}) do collect(child,list,clip) end
    end
end

function Pad.Nearest(list, current, dx, dy)
    local here, best, score
    for _, v in ipairs(list) do if v.f == current then here = v; break end end
    for _, v in ipairs(list) do
        local cost
        if not here then
            cost = -math.floor(v.y / 8) * 100000 + v.x
        else
            local x,y = v.x-here.x, v.y-here.y
            local ahead, side = x*dx+y*dy, math.abs(x*dy-y*dx)
            if ahead > 2 then
                local gap = math.max(0,side - (dx == 0 and v.w or v.h))
                cost = ahead + gap*3 + side*0.25
            end
        end
        if cost and (not score or cost < score) then best,score = v.f,cost end
    end
    return best
end

local listener, outline, hint, anchor, keyboard
local root, focus, adjusting, held, delay, editing
local stack, shown, last, marked = {}, {}, {}, {}
local function own(f)
    if f and not marked[f] and SmartNavigation_MarkFrameIgnored and not InCombatLockdown() then
        marked[f]=pcall(SmartNavigation_MarkFrameIgnored,f)
    end
end
local function script(f, name, ...)
    local fn = f and f:GetScript(name)
    if fn then ns.SafeCall("gamepad "..name, fn, f, ...) end
end
local function selectControl(f)
    if focus then script(focus,"OnLeave") end
    focus,adjusting = f,nil
    outline:Hide()
    if not f then return end
    last[root] = f
    outline:ClearAllPoints()
    outline:SetPoint("TOPLEFT",f,"TOPLEFT",-3,3)
    outline:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",3,-3)
    outline:Show()
    script(f,"OnEnter")
end
local function controls()
    local list = {}
    collect(root,list)
    if root == GoldCraftForeverAHPages then
        local t = ns.AHTabs
        for _, tab in pairs(t.tabs) do collect(tab,list) end
        for _, extra in pairs({t.goldSwitch,t.mainButton,t.timingButton}) do collect(extra,list) end
    end
    return list
end
local function first()
    local list = controls()
    for _, v in ipairs(list) do
        if v.f == last[root] then return selectControl(v.f) end
    end
    selectControl(Pad.Nearest(list))
end

local function scroll(delta)
    local f = focus
    while f and f~=UIParent do
        if f:GetScript("OnMouseWheel") then
            script(f,"OnMouseWheel",delta)
            if available(focus) then selectControl(focus) else first() end
            return
        end
        if f:GetObjectType()=="ScrollFrame" then
            f:SetVerticalScroll(math.max(0,math.min(f:GetVerticalScrollRange(),f:GetVerticalScroll()-delta*72)))
            first()
            return
        end
        if f == root or f == AuctionHouseFrame then break end
        f=f:GetParent()
    end
    -- A page can consist entirely of read-only scrolling text.
    local function find(parent)
        for _, c in ipairs({parent:GetChildren()}) do
            if visible(c) then
                if c:GetObjectType()=="ScrollFrame" and c:GetVerticalScrollRange()>0 then return c end
                local nested=find(c)
                if nested then return nested end
            end
        end
    end
    local sf=find(root)
    if sf then
        sf:SetVerticalScroll(math.max(0,math.min(sf:GetVerticalScrollRange(),sf:GetVerticalScroll()-delta*72)))
        first()
    end
end

local function push(f)
    if not visible(f) then return end
    for i=#stack,1,-1 do if stack[i]==f then table.remove(stack,i) end end
    stack[#stack+1]=f
    shown[f]=true
    own(f)
end
local function openMenu()
    local items={}
    local function add(label,fn) items[#items+1]={text=label,func=fn} end
    local function page(title,key)
        add(title,function() ns.UI:Show(key);push(ns.UI.frame) end)
    end
    page("Steamwheedle Market","home")
    page("Recipes","recipes")
    page("Market","market")
    page("Bags","bags")
    add("Sales timing",function() ns.SalesTimingWindow.Show();push(ns.SalesTimingWindow.frame) end)
    add("Shopping lists",function() ns.AuctionTools.Lists.Toggle() end)
    add("Shopping run",function() ns.ShoppingRun.Show();push(GoldCraftForeverShoppingRun) end)
    add("Export for AI",function() ns.ExportWindow.Show() end)
    if visible(GoldCraftForeverSendToCrafter) then add("Send to crafter",function() push(GoldCraftForeverSendToCrafter) end) end
    if available(ns.Gamepad.mailButton) then add(ns.Gamepad.mailButton:GetText(),function() ns.Gamepad.mailButton:Click() end) end
    add("Cooldown timers",function() ns.CooldownTimers.Show();push(SteamwheedleCooldowns) end)
    add("Today's plan",function() ns.LoginPlan.Show();push(GoldCraftForeverTodayPlan) end)
    add("Mini mode",function() ns.UI:Hide();ns.Mini.Show();push(GoldCraftForeverMini) end)
    add("Trade chat deals",function() ns.TradeChat.Toggle() end)
    add("Settings",function() ns.SettingsPanel.Open();push(GoldCraftForeverSettings) end)
    if ns.AHTabs.Active() then
        for _,def in ipairs(ns.AHTabs.padPages) do
            local key=def.key
            add("AH - "..ns.Tr(def.label),function() ns.AHTabs.Open(key);push(ns.AHTabs.host) end)
        end
    end
    if visible(ProfessionsFrame) then
        add("Recipe filters",function() ns.ProfTags.OpenSortMenu() end)
        if visible(ns.ProfTags.padList) then add("Profession list",function() push(ns.ProfTags.padList) end) end
        if visible(ns.ProfCard.f) then add("Recipe details",function() push(ns.ProfCard.f) end) end
    end
    if ns.Actions.AtVendor() then add("Sell junk",ns.Actions.SellJunk) end
    if visible(GoldCraftForeverMenu) then GoldCraftForeverMenu:Hide() end
    ns.Widgets.PopupMenu(anchor,items)
    local menu=GoldCraftForeverMenu
    menu:ClearAllPoints()
    menu:SetPoint("CENTER",UIParent,"CENTER")
    last[menu]=nil
    push(menu)
    if root==menu then first() end
end

-- Controller text entry for filters, dates, prices and quantities. Only Done
-- commits; Back leaves the original field and its change handlers alone.
local function edit(box)
    if box:IsMultiLine() then return end
    if not keyboard then
        local k=CreateFrame("Frame",nil,UIParent,"BackdropTemplate")
        keyboard=k
        k:SetSize(464,242)
        k:SetFrameStrata("FULLSCREEN_DIALOG")
        k:SetPoint("CENTER")
        k:EnableMouse(true)
        k:SetBackdrop(ns.Widgets.BACKDROP)
        k:SetBackdropColor(0.06,0.05,0.04,1)
        k.line=ns.Widgets.FS(k,"GameFontHighlightLarge")
        k.line:SetPoint("TOPLEFT",16,-14)
        k.line:SetWidth(430)
        k.line:SetWordWrap(false)
        local function key(label,x,y,w,fn)
            local b=ns.Widgets.Button(k,w,label,fn)
            b:SetPoint("TOPLEFT",x,-y)
            return b
        end
        local letters={}
        for row,chars in ipairs({"1234567890","qwertyuiop","asdfghjkl'","zxcvbnm.-:"}) do
            for i=1,#chars do
                local ch=chars:sub(i,i)
                local b=key(ch,14+(i-1)*44,48+(row-1)*31,40,function(self)
                    k.line:SetText((k.line:GetText() or "")..self:GetText())
                end)
                letters[b]=ch
            end
        end
        key("Shift",14,175,76,function()
            k.caps=not k.caps
            for b,ch in pairs(letters) do b:SetText(k.caps and ch:upper() or ch) end
        end)
        key("Space",94,175,96,function() k.line:SetText((k.line:GetText() or "").." ") end)
        key("Delete",194,175,82,function() k.line:SetText(((k.line:GetText() or ""):gsub("[\1-\127\194-\244][\128-\191]*$",""))) end)
        key("Clear",280,175,72,function() k.line:SetText("") end)
        key("Done",356,175,92,function()
            local dest=editing
            k:Hide()
            if available(dest) then
                dest:SetText(k.line:GetText() or "")
                script(dest,"OnEnterPressed")
            end
        end)
        key("Cancel",180,206,100,function() k:Hide() end)
    end
    editing=box
    keyboard.line:SetText(box:GetText() or "")
    last[keyboard]=nil
    keyboard:Show()
    push(keyboard)
end

-- Persistent HUD widgets are only controlled on request. Normal dialogs
-- follow opening order, restoring the previous window's control on Back.
local names={
    "GoldCraftForeverFrame","GoldCraftForeverAHPages","GoldCraftForeverSettings",
    "GoldCraftForeverTodayPlan","GoldCraftForeverWhatsNew","GoldCraftForeverTrade",
    "GoldCraftForeverShoppingLists","GoldCraftForeverAuctions","GoldCraftForeverSellPanel",
    "GoldCraftForeverBargains","SteamwheedleSalesTiming","GoldCraftForeverPriceHistory",
    "GoldCraftForeverGoal","GoldCraftForeverExport","GoldCraftForeverCopy",
    "GoldCraftForeverAlert","GoldCraftForeverLockPopup","GoldCraftForeverTutorial",
    "GoldCraftForeverMenu",
}
local function paused()
    if InCombatLockdown() or visible(GameMenuFrame) or visible(SettingsPanel) or
        (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()) then return true end
    for i=1,4 do if visible(_G["StaticPopup"..i]) then return true end end
end
local function sync()
    for _, name in ipairs(names) do
        local f=_G[name]
        if f then
            if not visible(f) then shown[f]=nil
            elseif not shown[f] then push(f) end
        end
    end
    for i=#stack,1,-1 do
        if not visible(stack[i]) then
            shown[stack[i]]=nil
            table.remove(stack,i)
        end
    end
    if visible(keyboard) and not visible(editing) then keyboard:Hide() end
    local nextRoot=stack[#stack]
    if nextRoot and (not visible(nextRoot) or paused()) then nextRoot=nil end
    if nextRoot~=root then
        held=nil
        selectControl(nil)
        root=nextRoot
        listener:EnableGamePadButton(root~=nil)
        hint:SetShown(root~=nil)
        if root then first() end
    elseif root and focus and not available(focus) then first() end
    if root then
        own(root)
        hint:SetText(adjusting and "Left / Right   Adjust     A / B   Finish" or
            "D-pad   Move     A   Select     X   Right-click     LB / RB   Scroll     Y   Menu     B   Back")
    end
end
local function back()
    if root==GoldCraftForeverAHPages or root==ns.ProfTags.padList or root==ns.ProfCard.f
        or root==GoldCraftForeverMini or root==SteamwheedleCooldowns or root==GoldCraftForeverShoppingRun
        or root==GoldCraftForeverSendToCrafter then
        table.remove(stack) -- release input to the native UI or persistent widget
    elseif root==GoldCraftForeverTutorial then ns.Tutorial.Stop()
    elseif available(root.close) then root.close:Click()
    else root:Hide() end
end
local function press(key)
    if not root or paused() or not visible(root) then held=nil;return end
    local dir=directions[key]
    if adjusting then
        if dir and available(adjusting) then
            local step=adjusting:GetValueStep()
            adjusting:SetValue(adjusting:GetValue()+(dir[1]+dir[2])*(step>0 and step or 1))
        elseif key==A or key==B then adjusting=nil end
    elseif dir then
        local f=Pad.Nearest(controls(),focus,dir[1],dir[2])
        if f then selectControl(f) elseif dir[2]~=0 then scroll(dir[2]) end
    elseif key=="PADLSHOULDER" or key=="PADRSHOULDER" then
        scroll(key=="PADLSHOULDER" and 1 or -1)
    elseif key==B then back()
    elseif key==Y and root~=keyboard then openMenu()
    elseif (key==A or key==X) and available(focus) then
        local kind=focus:GetObjectType()
        if kind=="Slider" then adjusting=focus
        elseif kind=="EditBox" then edit(focus)
        elseif focus:IsObjectType("Button") then
            if key==A or focus.padRight then focus:Click(key==X and "RightButton" or "LeftButton") end
        elseif focus.gkey then script(focus,"OnMouseUp","RightButton") end
    end
    sync()
end

local function release()
    held,root,focus,adjusting=nil,nil,nil,nil
    listener:EnableGamePadButton(false)
    outline:Hide()
    hint:Hide()
end
local function run(fn,...)
    local ok=ns.SafeCall("gamepad",fn,...)
    if not ok then
        release()
        wipe(stack)
    end
end
local function init()
    if listener or not Pad.Enabled() then return end
    listener=CreateFrame("Frame",nil,UIParent)
    if not listener.EnableGamePadButton then listener=nil;return end
    anchor=CreateFrame("Frame",nil,UIParent)
    anchor:SetSize(1,1)
    anchor:SetPoint("CENTER")
    outline=CreateFrame("Frame",nil,UIParent,"BackdropTemplate")
    outline:SetFrameStrata("TOOLTIP")
    outline:SetBackdrop({edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=2})
    outline:SetBackdropBorderColor(1,0.8,0.1,1)
    hint=listener:CreateFontString(nil,"OVERLAY","GameFontNormal")
    hint:SetPoint("BOTTOM",UIParent,"BOTTOM",0,28)
    hint:SetShadowOffset(1,-1)
    listener:SetFrameStrata("TOOLTIP")
    own(listener)
    listener:SetScript("OnGamePadButtonDown",function(_,key)
        if directions[key] then held,delay=key,0.38 end
        run(press,key)
    end)
    listener:SetScript("OnGamePadButtonUp",function(_,key)
        if held==key then held=nil end
    end)
    release()
    listener:RegisterEvent("PLAYER_REGEN_DISABLED")
    listener:SetScript("OnEvent",function() run(sync) end)
    local wait=0
    listener:SetScript("OnUpdate",function(_,dt)
        wait=wait-dt
        if wait<=0 then wait=0.1;run(sync) end
        if held then
            delay=delay-dt
            if delay<=0 then delay=0.12;run(press,held) end
        end
    end)
end
table.insert(ns.onLoad,init)
function Pad.Menu()
    if not Pad.Enabled() then return ns.UI:Toggle() end
    if InCombatLockdown() or visible(GameMenuFrame) then return end
    init()
    if listener then run(openMenu);run(sync) end
end
BINDING_NAME_STEAMWHEEDLE_MENU="Steamwheedle Market menu"
function Steamwheedle_OpenMenu() Pad.Menu() end
