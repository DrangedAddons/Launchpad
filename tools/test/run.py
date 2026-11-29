"""Loads Launchpad against mock.lua + env.lua (stand-ins for the WoW API) and runs smoke.lua.

Usage: python tools/test/run.py [folder holding lupa]
  lupa: pip install lupa, or pip install lupa --target <folder> and pass the folder.

Exit code 1 on any failure. The mock only proves the Lua runs and the logic holds;
layout, key handling and anything the game itself does have to be checked in game.
"""
import os
import sys

if len(sys.argv) > 1:
    sys.path.insert(0, sys.argv[1])
import lupa.lua51 as lua

HERE = os.path.dirname(os.path.abspath(__file__)).replace("\\", "/")
ROOT = os.path.dirname(os.path.dirname(HERE)).replace("\\", "/")

rt = lua.LuaRuntime(unpack_returned_tuples=True)
g = rt.globals()
g.ADDON_DIR = ROOT
g.TEST_DIR = HERE
g.LOOK = "none"
g.FAILS = 0
try:
    rt.execute(
        'local ok, err = xpcall(function() dofile("%s/smoke.lua") end, debug.traceback) '
        "if not ok then Say(err) FAILS = 999 end" % HERE
    )
except Exception as e:
    print("ERROR", e)
    sys.exit(1)
print("failed:", g.FAILS)
sys.exit(1 if g.FAILS else 0)
