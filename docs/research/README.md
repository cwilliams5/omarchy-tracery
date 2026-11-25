# Research

What Tracery was built from, kept so the reasons stay with the code.

## `playground/`: the prototype

Before Tracery had a name, its idea ran on the maintainer's machine as a
no-plugin "Motion playground" in the Omarchy menu (Appearance > Motion),
2026-11-24. It's the tested reference for the spring formula, the styles
and the theme-coloured glow:

- `motion.lua`: required from `~/.config/hypr/looknfeel.lua` (so it loads
  before Omarchy's toggles). Reads `motion_state.lua` and turns the choices
  into Hyprland settings: a spring from speed and bounce
  (`stiffness = (2*pi/T)^2`, `dampening = 4*pi*(1-b)/T`, mass 1) on
  `windowsMove`, workspace-switch styles, open/close styles, and an inner
  glow in the theme's active-border colours (read with
  `hl.get_config("general.col.active_border")`, which returns
  `{ colors = { "0xAARRGGBB", ... }, angle }`), swept once on focus.
- `motion_state.lua`: the choices, as a Lua table.
- `hypr-motion`: the script the menu rows run: validates a key and value,
  rewrites the state file, `hyprctl reload`, then checks
  `hyprctl configerrors` (and warns when Animations Off hides the result).
- `omarchy-menu-rows.jsonc`: the menu rows (`checked` is a `grep` of the
  state file).

Every option was loaded in Hyprland 0.56.2 with no config errors
(2026-11-24). Tracery doesn't reuse this code as is: it keeps its settings
in its own JSON file and applies them from its service, but the Lua it
generates should match what this produces.

## `landscape.md`: what exists, and the lessons

The marketplace plugins in this space, read in full on 2026-11-24, and why
Tracery is built the way it is.

## The glow and titlebars

- `glowshot.sh`: stages a screenshot in a disposable nested Hyprland (its
  own `XDG_RUNTIME_DIR`, `AQ_BACKEND=wayland`, cropped with `grim -g`).
  It's the pattern for Tracery's visual tests.
- `glow-titlebar-clear.png`: Omarchy's titlebar on a floating window. The
  border (cyan) and shadow (magenta) wrap the titlebar; the inner glow
  (yellow) stops at it.
- `glow-groupbar-clear.png`: plain Hyprland, no plugins, a window group.
  The shadow wraps the tab bar; the glow and the border don't.

Why (Hyprland 0.56.2, unchanged in 0.57.2 and on main as of 2026-11-24):
the inner glow is drawn around the window's main surface
(`CHyprInnerGlowDecoration.cpp`, `getWindowMainSurfaceBox`), the border
around its assigned box (`assignedBoxGlobal`, which includes a titlebar
that takes precedence over the border), and the shadow around the box with
decorations (`m_lastWindowBoxWithDecos`). Not reported upstream.
