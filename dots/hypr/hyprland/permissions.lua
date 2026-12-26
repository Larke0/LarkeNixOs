-- /etc/nixos/dots/hypr/hyprland/permissions.lua
-- Global Window Mitigations, Drag Corrections & Security Matrix

-- -----------------------------------------------------------------------------
-- 1. Core Structural Window Rules (Event Suppressions & Positioning)
-- -----------------------------------------------------------------------------

-- Prevent all applications from firing disruptive maximize requests
hl.window_rule({
  match = { class = ".*" },
  suppress_event = "maximize"
})

-- Critical XWayland Drag Correction Rule
hl.window_rule({
  match = {
    class = "^$",
    title = "^$",
    xwayland = true,
    float = true,
    fullscreen = false,
    pin = false
  },
  no_focus = true
})

-- Dynamic placement handler for the hyprland-run interface utility
hl.window_rule({
  match = { class = "hyprland-run" },
  move = "20 monitor_h-120",
  float = true
})
