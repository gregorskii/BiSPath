#!/bin/sh
# All of BiS Path's offline tests (LuaJIT or Lua 5.1).
set -e
cd "$(dirname "$0")/.."
LUA="${LUA:-luajit}"
"$LUA" tests/unit_test.lua
"$LUA" tests/smoke_test.lua > "${TMPDIR:-/tmp}/bispath-smoke.log" || { cat "${TMPDIR:-/tmp}/bispath-smoke.log"; exit 1; }
tail -1 "${TMPDIR:-/tmp}/bispath-smoke.log"
