#!/usr/bin/env python3
"""Run the Lua suite with system Lua 5.4 shared library; no FiveM required."""
import ctypes
import ctypes.util
import os
import sys

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
name = ctypes.util.find_library('lua5.4')
if not name:
    sys.exit('Lua 5.4 shared library not found')
lua = ctypes.CDLL(name)
lua.luaL_newstate.restype = ctypes.c_void_p
lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
lua.luaL_loadfilex.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_longlong, ctypes.c_void_p]
lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
lua.lua_tolstring.restype = ctypes.c_char_p
lua.lua_close.argtypes = [ctypes.c_void_p]
state = lua.luaL_newstate()
lua.luaL_openlibs(state)
lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
status = lua.luaL_loadstring(state, b"local ok, err = xpcall(function() dofile('tests/radar_regression.lua'); dofile('tests/debug_regression.lua'); dofile('tests/doppler_regression.lua') end, debug.traceback); if not ok then error(err) end")
if status == 0:
    status = lua.lua_pcallk(state, 0, -1, 0, 0, None)
if status:
    print(lua.lua_tolstring(state, -1, None).decode(), file=sys.stderr)
lua.lua_close(state)
sys.exit(1 if status else 0)
