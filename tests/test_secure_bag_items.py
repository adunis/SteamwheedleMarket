"""Click routing regression tests; actual protected execution needs the WoW client."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime


class SecureBagTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            ns={}; combat=false; modified=false; clicks=0; modifiedClicks=0
            InCombatLockdown=function() return combat end
            IsModifiedClick=function() return modified end
            ContainerFrameItemButtonMixin={
              OnClick=function() clicks=clicks+1 end,
              OnModifiedClick=function() modifiedClicks=modifiedClicks+1 end}
            b={attrs={},hooks={}}
            function b:SetAttribute(k,v) assert(not combat); self.attrs[k]=v end
            function b:RegisterForClicks(...) self.phases={...} end
            function b:HookScript(k,v) self.hooks[k]=v end
        ''')
        source = (Path(__file__).resolve().parents[1] / 'UI/SecureBagItems.lua').read_text(encoding='utf-8')
        self.lua.execute('assert(loadstring(...))("SteamwheedleMarket", ns)', source)

    def test_secure_action_and_modifier_routing(self):
        self.lua.execute('''
            assert(ns.SecureBagItems.Configure(b, 2, 7))
            assert(b.attrs.type2=='item' and b.attrs.item2=='2 7')
            assert(b.hooks.OnClick==nil)
            assert(b.attrs['shift-type2']=='')
            b.hooks.PreClick(b,'RightButton',false)
            b.hooks.PostClick(b,'RightButton',false)
            assert(clicks==0 and modifiedClicks==0)
            modified=true
            b.hooks.PostClick(b,'RightButton',false)
            assert(modifiedClicks==1 and clicks==0)
            b.hooks.PostClick(b,'LeftButton',true)
            assert(clicks==0)
            b.hooks.PostClick(b,'LeftButton',false)
            assert(clicks==1)
        ''')

    def test_context_does_not_consume_item(self):
        self.lua.execute('''
            ns.SecureBagItems.Configure(b,0,1)
            AuctionHouseFrame={IsShown=function()return true end}
            b.hooks.PreClick(b,'RightButton',true)
            assert(b.attrs.type2=='')
            b.hooks.PostClick(b,'RightButton',true)
            assert(clicks==0)
            b.hooks.PreClick(b,'RightButton',false)
            b.hooks.PostClick(b,'RightButton',false)
            assert(clicks==1 and b.attrs.type2=='item')
            AuctionHouseFrame=nil
            b.hooks.PreClick(b,'RightButton',false)
            assert(b.attrs.type2=='item')
        ''')

    def test_combat_does_not_write_attributes(self):
        self.lua.execute('''
            combat=true
            assert(not ns.SecureBagItems.Configure(b,0,1))
            assert(next(b.attrs)==nil)
            combat=false
            ns.SecureBagItems.Configure(b,0,1)
            combat=true
            b.hooks.PreClick(b,'RightButton',false)
            b.hooks.PostClick(b,'RightButton',false)
            assert(clicks==0)
        ''')

    def test_disenchant_target_does_not_pick_up_item(self):
        self.lua.execute('''
            ns.SecureBagItems.Configure(b,0,9)
            assert(b.attrs['target-bag1']==0 and b.attrs['target-slot1']==9)
            assert(not b.attrs['target-slot2'])
            SpellCanTargetItem=function()return targeting end
            for _,onDown in ipairs({true,false}) do
                targeting=true
                b.hooks.PreClick(b,'LeftButton',true)
                if onDown then targeting=false end
                b.hooks.PostClick(b,'LeftButton',true)
                b.hooks.PreClick(b,'LeftButton',false)
                targeting=false
                b.hooks.PostClick(b,'LeftButton',false)
                assert(clicks==0)
            end
            b.hooks.PreClick(b,'LeftButton',false)
            b.hooks.PostClick(b,'LeftButton',false)
            assert(clicks==1)
        ''')
