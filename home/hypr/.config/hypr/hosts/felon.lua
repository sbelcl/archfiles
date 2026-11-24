-- felon: MacBook (HiDPI panel, Apple SMC keyboard backlight).

hl.monitor({
  output   = "",
  mode     = "preferred",
  position = "auto",
  scale    = "1.6",
})

hl.bind("XF86KbdBrightnessUp", hl.dsp.exec_cmd("brightnessctl --device='smc::kbd_backlight' set 10%+"),
  { locked = true, repeating = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("brightnessctl --device='smc::kbd_backlight' set 10%-"),
  { locked = true, repeating = true })
