-- flanker: ASUS TUF Gaming A15 (asus-wmi keyboard backlight, 3 levels).

hl.monitor({
  output   = "eDP-1",
  mode     = "preferred",
  position = "auto",
  scale    = "1.25",
})

hl.bind("XF86KbdBrightnessUp", hl.dsp.exec_cmd("brightnessctl --device='asus::kbd_backlight' set 1+"),
  { locked = true, repeating = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("brightnessctl --device='asus::kbd_backlight' set 1-"),
  { locked = true, repeating = true })

-- Touchpad (ELAN1203): content follows the fingers, finger-count clicks
-- instead of corner buttons, tap-and-drag, a bit slower scrolling.
hl.config({
  input = {
    touchpad = {
      natural_scroll       = true,
      clickfinger_behavior = true,  -- 2-finger click = right, 3-finger = middle
      tap_and_drag         = true,  -- double-tap and hold to drag
      scroll_factor        = 0.6,
    },
  },
})

-- 3 fingers left/right switches workspace (shipped default). Up/down toggles
-- the scratchpad (special:magic, same as SUPER+S).
hl.gesture({
  fingers        = 3,
  direction      = "vertical",
  action         = "special",
  workspace_name = "magic",
})
