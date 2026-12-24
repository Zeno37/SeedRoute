"""Headless runner. Uses the installed game's LuaJIT. Run from Mods."""
import ctypes as c
import os
import sys
from pathlib import Path

_k=c.WinDLL("kernel32"); _k.GetCurrentProcess.restype=c.c_void_p; _k.SetPriorityClass.argtypes=[c.c_void_p,c.c_uint32]
_k.SetPriorityClass(_k.GetCurrentProcess(), 0x4000)  # BELOW_NORMAL, sandbox only
game = Path(os.getenv("BALATRO_DIR", r"C:\Program Files (x86)\Steam\steamapps\common\Balatro"))
dll_path = os.add_dll_directory(str(game))
api = c.CDLL(str(game / "lua51.dll"))
if sys.argv[-1].endswith("thread.lua") or sys.argv[-1].endswith("parallel.lua"):
    love = c.CDLL(str(game / "love.dll"))
def bind(name, result, *args):
    f = getattr(api, name)
    f.restype, f.argtypes = result, args
    return f
P, S, I = c.c_void_p, c.c_char_p, c.c_int
state = bind("luaL_newstate", P)()
bind("luaL_openlibs", None, P)(state)
try:
    entry = sys.argv[1] if len(sys.argv) > 1 else "SeedRoute/tests/test.lua"
    code = b'local ok,msg=xpcall(function() dofile("' + entry.encode() + b'") end,debug.traceback);if not ok then error(msg,0) end'
    if bind("luaL_loadstring", I, P, S)(state, code) or bind("lua_pcall", I, P, I, I, I)(state, 0, 0, 0):
        print(bind("lua_tolstring", S, P, I, P)(state, -1, None).decode(errors="replace"), file=sys.stderr)
        sys.exit(1)
finally:
    bind("lua_close", None, P)(state)
