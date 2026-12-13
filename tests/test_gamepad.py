"""Exercise Steamwheedle's controller scripts in Lua 5.1 with simulated frames."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "UI/Gamepad.lua").read_text(encoding="utf-8")


class GamepadTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute("""
            mode=true
            ns={onLoad={},ProfTags={},ProfCard={},Widgets={},SafeCall=function(_,f,...) f(...);return true end}
            InputUtil={IsGamepadUIEnabled=function()return mode end}
            function InCombatLockdown() return combat end
            local noop=function()end
            function CreateFrame(kind,name,parent)
                local f={kind=kind,parent=parent,visible=true,children={},scripts={},x=0,y=0,
                    SetFrameStrata=noop,SetWidth=noop,SetWordWrap=noop,SetSize=noop,SetBackdrop=noop,SetBackdropColor=noop,
                    SetBackdropBorderColor=noop,SetShadowOffset=noop,RegisterEvent=noop,
                    ClearAllPoints=noop,EnableMouse=noop}
                if parent then table.insert(parent.children,f) end
                function f:IsVisible()return self.visible and (not parent or parent:IsVisible())end
                function f:IsProtected()return self.protected end
                function f:EnableGamePadButton(v) self.enabled=v; listener=self end
                function f:GetAlpha()return 1 end
                function f:GetParent()return parent end
                function f:SetPoint(_,a,b) if type(a)=="number" then self.x=a;self.y=b end end
                function f:SetText(s)self.text=s end
                function f:GetText()return self.text end
                function f:IsMultiLine()return false end
                function f:GetObjectType()return self.kind end
                function f:IsObjectType(k)return self.kind==k end
                function f:GetCenter()return self.x,self.y end
                function f:GetEffectiveScale()return 1 end
                function f:GetWidth()return 36 end
                function f:GetHeight()return 20 end
                function f:GetChildren()return unpack(self.children) end
                function f:CreateFontString()return CreateFrame("FontString") end
                function f:SetScript(k,v)self.scripts[k]=v end
                function f:GetScript(k)return self.scripts[k] end
                function f:Hide()self.visible=false end
                function f:SetShown(v)self.visible=v end
                function f:Show()self.visible=true end
                function f:Click(k)self.scripts.OnClick(self,k)end
                return f
            end
            UIParent=CreateFrame("Frame")
            ns.Widgets.FS=function()return CreateFrame("FontString")end
            ns.Widgets.Button=function(p,w,label,fn)
                local b=CreateFrame("Button",nil,p)
                b.text=label;b:SetScript("OnClick",fn);return b
            end
            function tick()listener.scripts.OnUpdate(listener,0.2)end
            function press(key)
                assert(listener.enabled)
                listener.scripts.OnGamePadButtonDown(listener,key)
                listener.scripts.OnGamePadButtonUp(listener,key)
            end
        """)
        self.lua.execute('assert(loadstring(...))("SteamwheedleMarket",ns)', SOURCE)

    def test_isolation_and_back(self):
        self.lua.execute("""
            mode=false;ns.onLoad[1]();assert(not listener)
            mode=true;ns.onLoad[1]();tick();assert(not listener.enabled)
            local f=CreateFrame("Frame",nil,UIParent);GoldCraftForeverFrame=f
            local b=ns.Widgets.Button(f,30,"First",function()clicked=1 end)
            local bad=ns.Widgets.Button(f,30,"Protected",function()error("secure click")end)
            bad.protected=true;bad.y=-25
            local r=ns.Widgets.Button(f,30,"Row",function(_,key)clicked=key end)
            r.y=-50;r.padRight=true
            tick();press("PAD1");assert(clicked==1)
            press("PADDDOWN");press("PAD3");assert(clicked=="RightButton")
            combat=true;listener.scripts.OnEvent();assert(not listener.enabled)
            combat=false;tick();assert(listener.enabled)
            StaticPopup1=CreateFrame("Frame");tick();assert(not listener.enabled)
            StaticPopup1:Hide();tick();assert(listener.enabled)
            GoldCraftForeverSettings=CreateFrame("Frame")
            tick();press("PAD2");assert(f.visible and not GoldCraftForeverSettings.visible)
            press("PAD2");assert(not listener.enabled and not f.visible)
        """)

    def test_scroll_and_text_entry(self):
        self.lua.execute("""
            ns.onLoad[1]()
            local f=CreateFrame("Frame",nil,UIParent);SteamwheedleSalesTiming=f
            local box=CreateFrame("EditBox",nil,f);box.text="42"
            f:SetScript("OnMouseWheel",function(_,d)scroll=d end)
            box:SetScript("OnEnterPressed",function()saved=true end)
            tick();press("PADRSHOULDER");assert(scroll==-1)
            press("PAD1");press("PAD1");press("PAD2")
            assert(box.text=="42" and not saved)
            press("PAD1");press("PAD1")
            local k=UIParent.children[#UIParent.children]
            for _,key in ipairs(k.children) do if key.text=="Done" then key:Click() end end
            tick();assert(box.text=="421" and saved)
        """)

    def test_gamepad_bags_leave_saved_setting_intact(self):
        source = (ROOT/"UI/BagWindow.lua").read_text(encoding="utf-8")
        self.lua.execute("BW={};settings={use=true};function S()return settings end")
        self.lua.execute(source[source.index("function BW.Enabled()"):source.index("-- Right-click a group")])
        self.lua.execute(source[source.index("function BW.Install()"):source.index("    BW.installPending = nil")]+"end")
        self.lua.execute("BW.Install();assert(not BW.installed and settings.use);mode=false;assert(BW.Enabled())")

    def test_controller_launcher_and_auction_handoff(self):
        self.lua.execute("""
            ns.Tr=tostring
            ns.Actions={AtVendor=function()return false end}
            ns.AHTabs={Active=function()return true end,tabs={},padPages={{key="craft",label="Crafting"}}}
            function ns.AHTabs.Open(key)
                opened=key
                GoldCraftForeverAHPages=CreateFrame("Frame",nil,UIParent)
                ns.AHTabs.host=GoldCraftForeverAHPages
            end
            function ns.Widgets.PopupMenu(anchor,items)
                local m=CreateFrame("Frame",nil,UIParent)
                GoldCraftForeverMenu=m
                count=#items
                for i,item in ipairs(items) do
                    local b=ns.Widgets.Button(m,150,item.text,function()m:Hide();item.func()end)
                    b.y=-i*20
                end
            end
            Steamwheedle_OpenMenu()
            assert(listener.enabled)
            for i=2,count do press("PADDDOWN") end
            press("PAD1");assert(opened=="craft" and listener.enabled)
            press("PAD2");tick()
            assert(not listener.enabled and GoldCraftForeverAHPages.visible)
        """)
