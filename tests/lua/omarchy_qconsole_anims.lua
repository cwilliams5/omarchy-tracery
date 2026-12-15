-- The two animation lines of Omarchy's default/hypr/qconsole.lua (lines
-- 200-201 in Omarchy 4.6.1): the drop-down terminal and scratchpad slide.
-- The rest of that file needs a running Hyprland, so tests load only these.
hl.animation({ leaf = "specialWorkspaceIn", enabled = true, speed = 3, bezier = "easeOutQuint", style = "slide top" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 2, bezier = "easeOutQuint", style = "slide bottom" })
