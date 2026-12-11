"""Exercise combat routing; secure execution itself requires an in-game check."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime

SOURCE = (Path(__file__).resolve().parents[1] / 'UI/BagWindow.lua').read_text(encoding='utf-8')


class CombatBagTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            combat=false; created=0; drivers={}; UIParent={}
            InCombatLockdown=function()return combat end
            function CreateFrame(_,_,parent,template)
                assert(not combat); created=created+1
                return {parent=parent,template=template,SetAllPoints=function()end}
            end
            function RegisterStateDriver(frame,state,condition)
                assert(not combat and state=='visibility'); drivers[frame]=condition
            end
        ''')

    def test_native_and_custom_parents_have_opposite_combat_visibility(self):
        start = SOURCE.index('local parked, customBagParent')
        end = SOURCE.index('local SIZE,', start)
        self.lua.execute(SOURCE[start:end] + '''
            assert(InitCombatBagParents())
            assert(drivers[parked]=='[combat] show; hide')
            assert(drivers[customBagParent]=='[combat] hide; show')
            combat=true
            assert(InitCombatBagParents() and created==2)
        ''')

    def test_reload_in_combat_defers_protected_setup(self):
        start = SOURCE.index('local parked, customBagParent')
        end = SOURCE.index('local SIZE,', start)
        self.lua.execute(SOURCE[start:end] + '''
            combat=true;assert(not InitCombatBagParents() and created==0)
            combat=false;assert(InitCombatBagParents() and created==2)
        ''')

    def test_native_key_hooks_do_not_toggle_custom_bags_in_combat(self):
        self.lua.execute('''
            BW={}; manual=false; toggles=0; queued={}
            function Vanilla()return manual end
            function GetTime()return 100 end
            BW.Toggle=function()toggles=toggles+1 end
            BW.Show=BW.Toggle;BW.Hide=BW.Toggle;BW.IsShown=function()return false end
            ns={SafeCall=function(_,fn)fn()end}
            C_Timer={After=function(_,fn)table.insert(queued,fn)end}
        ''')
        start = SOURCE.index('local calls = nil')
        end = SOURCE.index('BW.Request = Request', start) + len('BW.Request = Request')
        self.lua.execute(SOURCE[start:end])
        self.lua.execute('''
            combat=true;BW.Request('toggleAll');assert(#queued==0)
            combat=false;BW.Request('toggleAll');assert(#queued==1)
            combat=true;queued[1]();assert(toggles==0)
            combat=false;BW.Request('toggleAll');queued[2]();assert(toggles==1)
            manual=true;BW.Request('toggleAll');assert(#queued==2)
        ''')
