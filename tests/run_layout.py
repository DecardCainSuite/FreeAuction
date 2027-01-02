"""Lays out the real Free Auction pages in the fake widget layer (tests/fake_ui.lua) and checks them.

Usage (from the repository folder):  python tests/run_layout.py
Needs: pip install lupa
"""
import os
import sys

from lupa.lua51 import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

LIBS = ["Libs/LibStub/LibStub.lua", "Libs/LibFreeMedia-1.0/LibFreeMedia-1.0.lua",
        "Libs/LibFreeProfiles-1.0/LibFreeProfiles-1.0.lua", "Libs/LibFreeUI-1.0/LibFreeUI-1.0.lua",
        "Libs/LibAHTab-1-0/LibAHTab.lua"]
# the addon files, in the order of FreeAuction.toc (the ones with an interface)
SOURCES = ["Logic.lua", "Core.lua", "Api.lua", "Prices.lua", "Scan.lua", "Sales.lua", "Guard.lua", "Sell.lua",
           "Shopping.lua", "Undercut.lua", "Tooltip.lua", "AHView.lua", "UI.lua", "BuyFilters.lua", "BuyImport.lua", "BuyPage.lua",
           "SellPage.lua", "MinePage.lua", "SalesPage.lua", "ScanPage.lua", "AHTab.lua", "TabBar.lua"]

rt = LuaRuntime(unpack_returned_tuples=True)
lua = rt.globals()
rt.execute("date = os.date; time = os.time")
for name in ["fake_client.lua", "fake_ui.lua"]:
    rt.execute(open(os.path.join(HERE, name), encoding="utf-8").read())

ns = rt.table()
loader = rt.eval("function(path, ns) local f = assert(loadfile(path)); f('FreeAuction', ns) end")
for name in LIBS + SOURCES:
    loader(os.path.join(ROOT, name).replace("\\", "/"), ns)

lua.ns = ns
try:
    rt.eval("function(s) assert(xpcall(assert(loadstring(s, \"@test_layout.lua\")), function(e) return tostring(e) .. \" at line \" .. tostring(debug.traceback():match(\"test_layout.lua:(%d+): in main\")) end)) end")(open(os.path.join(HERE, "test_layout.lua"), encoding="utf-8").read())
    rt.execute(open(os.path.join(HERE, "test_tabbar.lua"), encoding="utf-8").read())
    print("test_tabbar.lua: all checks passed")
    print("test_layout.lua: all checks passed")
except Exception as exc:
    print("test_layout.lua: FAILED")
    print(str(exc).splitlines()[0] if str(exc) else repr(exc))
    sys.exit(1)
