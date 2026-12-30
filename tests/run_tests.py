"""Runs the Free Auction tests in a plain Lua 5.1 state (lupa), without the game.

Usage (from the repository folder):  python tests/run_tests.py
Needs: pip install lupa
"""
import os
import sys

from lupa.lua51 import LuaRuntime

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# Pure-logic files, loaded in this order, as the .toc would load them.
SOURCES = ["Logic.lua", "Core.lua", "Api.lua", "Prices.lua", "Scan.lua", "Sales.lua", "Guard.lua", "Sell.lua", "Shopping.lua", "Undercut.lua", "Tooltip.lua"]

rt = LuaRuntime(unpack_returned_tuples=True)
lua = rt.globals()

# Game globals the pure code may touch, then the fake game API (tests/fake_client.lua).
rt.execute("date = os.date; time = os.time")
rt.execute(open(os.path.join(HERE, "fake_client.lua"), encoding="utf-8").read())

ns = rt.table()
loader = rt.eval(
    "function(path, ns) local f = assert(loadfile(path)); f('FreeAuction', ns) end"
)
for name in SOURCES:
    loader(os.path.join(ROOT, name).replace("\\", "/"), ns)

lua.ns = ns
ok = True
for test in ["test_logic.lua", "test_client.lua", "test_v02.lua", "test_flows.lua", "test_prices.lua", "test_history.lua"]:
    path = os.path.join(HERE, test)
    with open(path, encoding="utf-8") as fh:
        code = fh.read()
    try:
        rt.execute(code)
        print(f"{test}: all checks passed")
    except Exception as exc:  # lupa raises LuaError with the failing check
        ok = False
        print(f"{test}: FAILED\n  {exc}")

sys.exit(0 if ok else 1)
