-- A stand-in for Hyprland 0.56.2's `hl` Lua API: the calls Tracery and the
-- playground make, checked the way Hyprland checks them
-- (src/config/lua/bindings/LuaBindingsConfigRules.cpp,
-- src/animation/AnimationManager.cpp styleValidInConfigVar), with errors
-- recorded rather than raised, as Hyprland does. Plus a resolver for the
-- animation tree (src/config/shared/animation/AnimationTree.cpp), so tests
-- compare what each leaf ends up doing, inheritance included.
local M = { errors = {}, curves = {}, leaves = {}, config = {} }

local parents = {
  global = false,
  windows = "global", layers = "global", fade = "global", border = "global",
  borderangle = "global", shadowangle = "global", glowangle = "global",
  workspaces = "global", zoomFactor = "global", monitorAdded = "global",
  layersIn = "layers", layersOut = "layers",
  windowsIn = "windows", windowsOut = "windows", windowsMove = "windows",
  fadeIn = "fade", fadeOut = "fade", fadeSwitch = "fade", fadeShadow = "fade",
  fadeGlow = "fade", fadeDim = "fade", fadeLayers = "fade",
  fadeLayersIn = "fadeLayers", fadeLayersOut = "fadeLayers",
  fadePopups = "fade", fadePopupsIn = "fadePopups", fadePopupsOut = "fadePopups",
  fadeDpms = "fade",
  workspacesIn = "workspaces", workspacesOut = "workspaces",
  specialWorkspace = "workspaces",
  specialWorkspaceIn = "specialWorkspace", specialWorkspaceOut = "specialWorkspace",
}
M.parents = parents

local function err(msg) M.errors[#M.errors + 1] = msg end

-- Hyprland's built-in curve.
M.curves.default = { type = "bezier", points = { { 0, 0.75 }, { 0.15, 1 } } }
M.leaves.global = { enabled = true, speed = 8, curve = "default", style = "" }
-- Hyprland starts the angle leaves switched off (AnimationTree.cpp:64-66).
local function initial_leaves()
  local leaves = { global = M.leaves.global }
  for _, leaf in ipairs({ "borderangle", "shadowangle", "glowangle" }) do
    leaves[leaf] = { enabled = false, speed = 1, curve = "default", style = "" }
  end
  return leaves
end
M.initial_leaves = initial_leaves
M.leaves = initial_leaves()

local function style_error(leaf, style)
  if leaf:sub(1, 6) == "window" then
    if style:sub(1, 5) == "slide" or style == "gnome" or style == "gnomed" then return nil end
    if style:sub(1, 5) == "popin" then return nil end
    return "unknown style"
  elseif leaf:sub(1, 10) == "workspaces" or leaf:sub(1, 16) == "specialWorkspace" then
    if style == "slide" or style == "slidevert" or style == "fade" or style:sub(1, 5) == "slide" then return nil end
    return "unknown style"
  elseif leaf:sub(-5) == "angle" then
    if style == "loop" or style == "once" then return nil end
    return "unknown style"
  elseif leaf:sub(1, 6) == "layers" then
    if style == "" or style == "fade" or style:sub(1, 5) == "slide" or style:sub(1, 5) == "popin" then return nil end
    return "unknown style"
  end
  return "animation has no styles"
end

local hl = {}

function hl.curve(name, spec)
  if type(name) ~= "string" then return err("hl.curve: name must be a string") end
  if type(spec) ~= "table" then return err("hl.curve: second argument must be a table") end
  if spec.type == "bezier" then
    local p = spec.points
    if type(p) ~= "table" or #p ~= 2 then return err("hl.curve(" .. name .. "): points") end
    for i = 1, 2 do
      if type(p[i]) ~= "table" or #p[i] ~= 2 then return err("hl.curve(" .. name .. "): point " .. i) end
      for j = 1, 2 do
        local v = p[i][j]
        if type(v) ~= "number" or v < -1 or v > 2 then return err("hl.curve(" .. name .. "): coordinate") end
      end
    end
    M.curves[name] = { type = "bezier", points = { { p[1][1], p[1][2] }, { p[2][1], p[2][2] } } }
  elseif spec.type == "spring" then
    for _, field in ipairs({ "stiffness", "dampening", "mass" }) do
      if type(spec[field]) ~= "number" then return err("hl.curve(" .. name .. "): " .. field .. " expects a number") end
      if spec[field] <= 0.5 then return err("hl.curve(" .. name .. "): " .. field .. " expects a number >= 0.5") end
    end
    M.curves[name] = { type = "spring", stiffness = spec.stiffness, dampening = spec.dampening, mass = spec.mass }
  else
    return err("hl.curve(" .. name .. "): unknown curve type")
  end
end

function hl.animation(t)
  if type(t) ~= "table" then return err("hl.animation: expected a table") end
  local leaf = t.leaf
  if type(leaf) ~= "string" or parents[leaf] == nil then return err("hl.animation: no such animation leaf \"" .. tostring(leaf) .. "\"") end
  local enabled = t.enabled
  if enabled == nil then enabled = true end
  if type(enabled) ~= "boolean" then return err("hl.animation(" .. leaf .. "): enabled") end
  if not enabled then
    M.leaves[leaf] = { enabled = false, speed = 1, curve = "default", style = "" }
    return
  end
  if type(t.speed) ~= "number" or t.speed <= 0 or t.speed > 100 then return err("hl.animation(" .. leaf .. "): speed") end
  local curve
  if t.bezier ~= nil then
    if not M.curves[t.bezier] or M.curves[t.bezier].type ~= "bezier" then return err("hl.animation(" .. leaf .. "): no such bezier \"" .. tostring(t.bezier) .. "\"") end
    curve = t.bezier
  elseif t.spring ~= nil then
    if not M.curves[t.spring] or M.curves[t.spring].type ~= "spring" then return err("hl.animation(" .. leaf .. "): no such spring \"" .. tostring(t.spring) .. "\"") end
    curve = t.spring
  else
    return err("hl.animation(" .. leaf .. "): bezier or spring is required")
  end
  local style = t.style or ""
  if type(style) ~= "string" then return err("hl.animation(" .. leaf .. "): style") end
  if style ~= "" then
    local e = style_error(leaf, style)
    if e then return err("hl.animation(\"" .. leaf .. "\"): " .. e) end
  end
  M.leaves[leaf] = { enabled = true, speed = t.speed, curve = curve, style = style }
end

-- Hyprland stores gradients and hands them back from get_config as
-- { colors = { "0xAARRGGBB", ... }, angle = N }.
local function to_argb(c)
  if type(c) ~= "string" then return nil end
  local rgb, a = c:match("^rgba%((%x%x%x%x%x%x)(%x%x)%)$")
  if rgb then return "0x" .. a:lower() .. rgb:lower() end
  rgb = c:match("^rgb%((%x%x%x%x%x%x)%)$")
  if rgb then return "0xff" .. rgb:lower() end
  if c:match("^0[xX]%x%x%x%x%x%x%x%x$") then return "0x" .. c:sub(3):lower() end
  return nil
end
M.to_argb = to_argb

local gradients = {
  ["general.col.active_border"] = true, ["general.col.inactive_border"] = true,
  ["decoration.glow.color"] = true, ["decoration.glow.color_inactive"] = true,
  ["decoration.shadow.color"] = true, ["decoration.shadow.color_inactive"] = true,
}

local function store(path, value)
  if gradients[path] then
    local g = { colors = {}, angle = 0 }
    if type(value) == "string" then value = { colors = { value } } end
    if type(value) ~= "table" or type(value.colors) ~= "table" then return err("hl.config: bad gradient for " .. path) end
    for _, c in ipairs(value.colors) do
      local argb = to_argb(c)
      if not argb then return err("hl.config: bad colour " .. tostring(c) .. " for " .. path) end
      g.colors[#g.colors + 1] = argb
    end
    g.angle = value.angle or 0
    M.config[path] = g
    return
  end
  M.config[path] = value
end

local function flatten(prefix, t)
  for k, v in pairs(t) do
    local path = prefix == "" and k or (prefix .. "." .. k)
    if type(v) == "table" and not gradients[path] and #v == 0 and next(v) ~= nil then
      flatten(path, v)
    else
      store(path, v)
    end
  end
end

function hl.config(t)
  if type(t) ~= "table" then return err("hl.config: expected a table") end
  flatten("", t)
end

function hl.get_config(key)
  local v = M.config[key]
  if v == nil then return nil, "unknown config key '" .. tostring(key) .. "'" end
  return v
end

M.hl = hl

-- What a leaf ends up doing: its own settings, or its nearest parent's.
function M.effective(leaf)
  local node = leaf
  while node do
    if M.leaves[node] then
      local l = M.leaves[node]
      local out = { enabled = l.enabled, from = node }
      if l.enabled then
        out.speed = l.speed
        out.style = l.style
        out.curve = M.curves[l.curve]
      end
      return out
    end
    node = parents[node]
  end
end

-- A small JSON writer for the dump.
local function json(v)
  local t = type(v)
  if t == "nil" then return "null" end
  if t == "boolean" then return tostring(v) end
  if t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    return string.format("%.6g", v)
  end
  if t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
  end
  if t == "table" then
    if #v > 0 or next(v) == nil then
      local parts = {}
      for _, x in ipairs(v) do parts[#parts + 1] = json(x) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = json(k) .. ":" .. json(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return json(tostring(v))
end
M.json = json

function M.dump(extra)
  local tree = {}
  for leaf in pairs(parents) do tree[leaf] = M.effective(leaf) end
  local out = { tree = tree, config = M.config, errors = M.errors, curves = M.curves }
  for k, v in pairs(extra or {}) do out[k] = v end
  return json(out)
end

return M
