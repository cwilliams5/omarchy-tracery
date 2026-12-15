-- Motion playground: how windows and workspaces move, and a glow on the
-- focused window, picked from the Omarchy menu: Appearance > Motion.
--
-- The menu rows run ~/.local/bin/hypr-motion, which rewrites the choices in
-- motion_state.lua (next to this file) and reloads Hyprland, and this file
-- turns them into Hyprland's own animation settings. No plugin. Loaded from
-- looknfeel.lua, so it runs before Omarchy's toggles and Appearance >
-- Animations Off still turns everything off.
--
-- Spring timing: a spring that settles in T seconds with bounce b (0 = none)
-- has stiffness (2*pi/T)^2 and dampening 4*pi*(1-b)/T, mass 1 (the Tricky
-- Tiles plugin's formula). Springs run on real time, so the `speed` Hyprland
-- requires next to them is ignored.

local state = {}
do
  local ok, loaded = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/motion_state.lua")
  if ok and type(loaded) == "table" then
    state = loaded
  end
end

-- What each menu row means. A missing or unknown value falls back to the
-- first-listed default below, so a hand edit can't break the config.
local speeds = { snappy = 0.20, quick = 0.29, relaxed = 0.40, slow = 0.55 } -- seconds
local bounces = { none = 0, light = 0.15, medium = 0.25, strong = 0.40 }
local workspace_styles = {
  slide = "slide",
  slidevert = "slidevert",
  fade = "fade",
  slidefade = "slidefade 30%",
  slidefadevert = "slidefadevert 30%",
}
local open_styles = { bigpop = "popin 60%", fade = "popin 100%", slide = "slide", grow = "gnomed" }
local glows = {
  soft = { range = 4, render_power = 3, alpha = "88" },
  bold = { range = 8, render_power = 2, alpha = "cc" },
}

local function choice(key, allowed, default)
  local value = state[key]
  if value ~= nil and allowed[value] ~= nil then
    return value
  end
  return default
end

local moves = choice("moves", { spring = true, omarchy = true }, "spring")
local speed = speeds[choice("speed", speeds, "quick")]
local bounce = bounces[choice("bounce", bounces, "light")]
local workspaces = choice("workspaces", { instant = true, slide = true, slidevert = true, fade = true, slidefade = true, slidefadevert = true }, "slidefade")
local open = choice("open", { popin = true, springpop = true, bigpop = true, fade = true, slide = true, grow = true }, "popin")
local glow = choice("glow", { off = true, soft = true, bold = true }, "off")

local two_pi = 2 * math.pi
hl.curve("motionSpring", {
  type = "spring",
  mass = 1,
  stiffness = (two_pi / speed) ^ 2,
  dampening = 2 * two_pi * (1 - bounce) / speed,
})
-- The timing every animation here uses: the spring, or Omarchy's own curve
-- (its window-move timing, default/hypr/looknfeel.lua).
local function timing(anim)
  if moves == "spring" then
    anim.spring = "motionSpring"
    anim.speed = speed * 10
  else
    anim.bezier = "easeOutQuint"
    anim.speed = 3.03  -- Omarchy 4.6's windows speed (4.5: 3.79)
  end
  return anim
end

-- Window moves and resizes: tiles making room, swaps, fullscreen/maximize,
-- Sash, float <-> tile, the scrolling strip. "omarchy" leaves Omarchy's.
if moves == "spring" then
  hl.animation(timing({ leaf = "windowsMove", enabled = true }))
end

-- Workspace switches. Omarchy makes them instant. The scratchpad and the
-- drop-down terminal keep Omarchy's own slide (default/hypr/qconsole.lua).
if workspaces == "instant" then
  hl.animation({ leaf = "workspaces", enabled = false })
else
  hl.animation(timing({ leaf = "workspaces", enabled = true, style = workspace_styles[workspaces] }))
end

-- Opening and closing windows. "popin" is Omarchy's (zoom up from 87%, its
-- own timing); the others keep that timing and change only the look, except
-- "springpop", which opens on the spring (with its bounce).
if open == "springpop" then
  hl.animation({ leaf = "windowsIn", enabled = true, spring = "motionSpring", speed = speed * 10, style = "popin 87%" })
elseif open ~= "popin" then
  hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.28, bezier = "easeOutQuint", style = open_styles[open] })  -- Omarchy 4.6 (4.5: 4.1)
  hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.19, bezier = "linear", style = open_styles[open] })  -- Omarchy 4.6 (4.5: 1.49)
end

-- Focus glow: a soft glow just inside the focused window's edge, in the
-- theme's border colours, that sweeps once around the window when it gains
-- focus and then stays still. Inside the edge, so no-gaps layouts keep it.
-- Never "loop" the sweep: that redraws every window every frame for good.
if glow ~= "off" then
  local look = glows[glow]
  -- The theme sets the border before this file runs; its colours come back
  -- as "0xAARRGGBB". Keep the colour, use our own alpha.
  local colors = {}
  local angle = 45
  local ok, border = pcall(hl.get_config, "general.col.active_border")
  if ok and type(border) == "table" and type(border.colors) == "table" then
    for _, c in ipairs(border.colors) do
      local rgb = type(c) == "string" and c:match("^0[xX]%x%x(%x%x%x%x%x%x)$")
      if rgb then
        colors[#colors + 1] = "rgba(" .. rgb .. look.alpha .. ")"
      end
    end
    angle = tonumber(border.angle) or angle
  end
  if #colors == 0 then
    colors = { "rgba(ffffff" .. look.alpha .. ")" }
  end

  hl.config({
    decoration = {
      glow = {
        enabled = true,
        range = look.range,
        render_power = look.render_power,
        color = { colors = colors, angle = math.floor(angle + 0.5) },
        color_inactive = "rgba(00000000)",
      },
    },
  })
  hl.animation({ leaf = "glowangle", enabled = true, speed = 10, bezier = "easeOutQuint", style = "once" })
end
