-- Runs config files and `hyprctl eval` chunks against the stand-in `hl`
-- (hl_stub.lua), in order, then prints one JSON line: the resolved animation
-- tree, the config, Hyprland's errors, each eval's reply, and the `tracery`
-- global.
--
--   lua run.lua dofile:<config.lua> eval:<chunk.lua> reload eval:<chunk.lua> ...
--
-- eval: is read as `hyprctl eval` does (ConfigManager::eval): "return "
-- prepended, or the text as it is if that doesn't compile; the reply is
-- "ok", or "error: ..." lines (a raised Lua error, or the errors hl.* calls
-- recorded). reload starts a fresh state, as a config reload does (the stub
-- keeps no per-state Lua globals except `tracery`, which it clears).
local here = arg[0]:match("^(.*)/[^/]*$") or "."
local stub = dofile(here .. "/hl_stub.lua")
_G.hl = stub.hl
-- The chunk runs only in a process named Hyprland (/proc/self/comm): here
-- this runner is Hyprland, unless a test says otherwise (TRACERY_TEST_COMM,
-- "lua" as in Omarchy's keybindings scan).
local real_open = io.open
local comm = os.getenv("TRACERY_TEST_COMM") or "Hyprland"
io.open = function(p, m)
  if p == "/proc/self/comm" then
    -- As the real file: its name comes back only to a read ("r"); opened
    -- any other way (append, write) a read gives nothing.
    local reading = m == nil or m == "r" or m == "rb"
    return { read = function() return reading and comm or nil end, close = function() return true end }
  end
  return real_open(p, m)
end
-- Hyprland's print goes to its log (LuaBindingsRegistration.cpp hlPrint),
-- not to stdout, which carries this runner's JSON.
_G.print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  io.stderr:write("[Lua] ", table.concat(parts, "\t"), "\n")
end

local replies = {}

local function read(path)
  local f = assert(io.open(path, "rb"))
  local text = f:read("a")
  f:close()
  return text
end

local function eval(code)
  local before = #stub.errors
  local fn = load("return " .. code, "=eval")
  if not fn then
    local e
    fn, e = load(code, "=eval")
    if not fn then return "error: " .. e end
  end
  local ok, result = pcall(fn)
  if not ok then return "error: " .. tostring(result) end
  if #stub.errors > before then
    local out = {}
    for i = before + 1, #stub.errors do out[#out + 1] = "error: " .. stub.errors[i] end
    return table.concat(out, "\n")
  end
  return "ok"
end

for _, a in ipairs(arg) do
  local kind, path = a:match("^(%w+):(.*)$")
  if kind == "dofile" then
    dofile(path)
  elseif kind == "eval" then
    replies[#replies + 1] = eval(read(path))
  elseif kind == "event" then
    -- Hyprland firing a Lua event (config.reloaded after a config load).
    for _, fn in ipairs(stub.events[path] or {}) do fn() end
  elseif kind == "config" then
    -- Something else setting options (Omarchy's floating setup):
    -- config:<lua table text>.
    local fn = assert(load("return " .. path))
    hl.config(fn())
  elseif a == "reload" then
    -- What a reload does to Tracery's view of things: a fresh Lua state.
    -- The stub's settings are reset too; the caller re-runs the config.
    _G.tracery = nil
    stub.leaves = stub.initial_leaves()
    stub.config = {}
    stub.errors = {}
    stub.rules = {}
    stub.rule_order = {}
    stub.events = {}
  else
    error("unknown argument: " .. a)
  end
end

local t = rawget(_G, "tracery")
io.write(stub.dump({ replies = replies, tracery = type(t) == "table" and { keys = t.keys, skipped = t.skipped, loaded_by = t.loaded_by, version = t.version, status = t.status } or nil }), "\n")
