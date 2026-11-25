# The landscape (2026-11-24)

Omarchy exposes a few of Hyprland's look settings in its menu (gaps,
corners, window opacity, animations on or off). Hyprland has far more:
spring and bezier curves for every animation, workspace and open/close
styles, gradient borders, an inner glow, coloured shadows, dimming, and
per-window rules for most of them. These are the marketplace plugins that
expose some of it, read in full (code, not just listings). The lessons are
why Tracery is built the way it is (CLAUDE.md, "Design").

| Plugin | What it does | What we learned |
|---|---|---|
| **Tricky Tiles** (`io.github.denonmaryland.tricky-tiles`) | Spring presets for window moves and workspace switches, a live preview, touchpad swipes | Careful work (Python helper, reload with rollback, many tests), but the result is three lines of native Lua. It appends a `dofile` line to `hyprland.lua`, and `omarchy plugin remove` leaves the springs running: only its own Remove backs out. Its pasted share code was read from the clipboard with no size limit. **Borrowed:** the duration + bounce to stiffness + dampening formula. |
| **Hyprforge** (`aziz.hyprforge`) | A "Hyprland studio": every option, a live model, a curve editor, palette colours, rules, profiles | The best design ideas in the field: colours as theme palette names resolved at load, only changed keys emitted, placed before the toggles, validate then reload then roll back, a curve studio, profiles. But: a Lua injection (a carriage return in a rule name ends a comment and runs the rest), likely black-on-black on Qt 6.12 (bare `Color.`), its line in `hyprland.lua` outlives an uninstall, it turns shadows on for every window, and it exposes all ~350 options, including ones that freeze a machine. Unmaintained since October. **Borrowed:** the ideas, not the code. |
| **Border FX** (`wmfeht.border-fx`) | Animated rings (comet, ripple) around windows and shell panels | A compiled compositor plugin built on the user's machine (gcc, Rust), unloaded and reloaded on every shell restart, with two reported Hyprland crashes in that path; a ring redrawn 20 to 60 times a second forever; a `require` appended to `hyprland.lua` on every start. **Lesson:** stay native; anything that animates forever is a battery cost. |
| **hyprtitles** (`dc.hyprtitles`) | Window titles in a pill on the border | Another compiled compositor plugin (hyprpm, sudo), not yet ported to Hyprland 0.57. **Lesson:** Omarchy itself ships its one compositor plugin (the titlebars) as a pacman package pinned to the Hyprland version; a marketplace plugin can't match that. |
| **Border Studio** (`zakarch.borders`) | Border palettes, gradients, colour cycling | Swaps palettes every 3 s by default (a `hyprctl eval` and two file writes each time), overrides gaps, and uses bare `Color` without importing it (likely broken on Qt 6.12). |
| **Omarchy Control Panel**, **Look & Feel Studio**, **Look'n'Feel**, settings apps | Small subsets (opacity, gaps, rounding, an animations switch) | Nothing deep on motion or decoration. |

So, as of 2026-11-24, nothing in the marketplace exposes Hyprland's
animation and decoration settings deeply, safely, natively and on top of
Omarchy rather than over it. That gap is Tracery's reason to exist.

Hyprland's `hyprfocus` (in `hyprwm/hyprland-plugins`) adds a focus flash or
shrink, but it's a compositor plugin too (built with hyprpm, not packaged by
Omarchy).
