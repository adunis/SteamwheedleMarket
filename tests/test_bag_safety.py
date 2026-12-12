"""Run the actual vendor and bag cleanup logic with simulated WoW containers."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class BagSafetyTests(unittest.TestCase):
    def test_only_confirmed_gray_stacks(self):
        lua = LuaRuntime()
        lua.execute("""
            locked,kept,slots,sold,timers={},{},{},{},{}
            ns={Tr=tostring,Money=tostring,VendorSell=function() return 5 end,
                Profit={ComputeUses=function() return {verdict="VENDOR"} end},
                Locks={IsLocked=function(id) return locked[id] end},
                Rules={Kept=function(id) return kept[id] end}}
            NUM_BAG_SLOTS=0
            MerchantFrame={IsShown=function() return true end}
            StaticPopupDialogs={}
            function StaticPopup_Show() end
            C_Timer={After=function(t,f) table.insert(timers,f) end}
            C_Container={
              GetContainerNumSlots=function() return #slots end,
              GetContainerItemInfo=function(b,s) return slots[s] end,
              UseContainerItem=function(b,s) table.insert(sold,s) end}
            for i=1,12 do slots[i]={itemID=i,quality=0,stackCount=2} end
            slots[8].quality=1
            slots[9].itemID=9149
            slots[9].quality=2
            slots[10].quality=nil
            slots[11].quality=4
            slots[12].hasNoValue=true
        """)
        lua.execute((ROOT/"Reports/Actions.lua").read_text("utf8"), "SWM", lua.globals().ns)
        lua.execute("""
            local list,total=ns.Actions.JunkList()
            assert(#list==7 and total==70)
            ns.Actions.SellJunk()
            StaticPopupDialogs.GOLDCRAFTFOREVER_SELLJUNK.OnAccept()
            slots[2].quality=1
            slots[3].isLocked=true
            locked[4]=true
            kept[5]=true
            slots[6].stackCount=3
            slots[7].itemID=42
            for _,f in ipairs(timers) do f() end
            assert(#sold==1 and sold[1]==1)
        """)

    def setUp(self):
        self.lua=LuaRuntime()
        source=(ROOT/"UI/BagWindow.lua").read_text("utf8")
        self.lua.execute("""
            BW={}
            ns={BagData={SortLess=function(a,b) return a.id<b.id end}}
            function InCombatLockdown() return false end
            function ClearCursor() end
            C_Timer={NewTicker=function(t,f) tick=f; return {Cancel=function() tick=nil end} end}
            C_Item={GetItemInfo=tostring,GetItemMaxStackSizeByID=function() return 20 end}
            slots={[0]={itemID=8},[1]={itemID=3},[5]={itemID=3},[2]={itemID=1}}
            calls=0
            C_Container={
              GetContainerNumSlots=function() return 1 end,
              GetContainerNumFreeSlots=function(b) return 0,b==2 and 32 or 0 end,
              GetContainerItemInfo=function(b) return slots[b] end,
              PickupContainerItem=function(b)
                assert(b==0 or b==1)
                calls=calls+1
                if rejected then return end
                if src then slots[src],slots[b]=slots[b],slots[src]; src=nil else src=b end
              end}
        """)
        self.lua.execute(source[source.index("local function CleanupGroups"):source.index("local bagsWin =")])

    def test_reagent_zero_family_and_specialty_isolation(self):
        self.lua.execute("""
            local bags={0,1,2,5}
            BW.CombineStacks(bags)
            tick()
            assert(not tick and calls==0)
            BW.SortBags(bags)
            tick()
            tick()
            assert(not tick and calls==2 and slots[0].itemID==3 and slots[1].itemID==8)
        """)

    def test_rejected_swap_never_replayed(self):
        self.lua.execute("""
            rejected=true
            BW.SortBags({0,1},function(n,blocked) stopped=blocked and n==0 end)
            for i=1,25 do if tick then tick() end end
            assert(stopped and not tick and calls==2)
        """)
