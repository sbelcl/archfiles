-- flanker: ASUS TUF Gaming A15 (asus-wmi keyboard backlight, 3 levels).

hl.bind("XF86KbdBrightnessUp", hl.dsp.exec_cmd("brightnessctl --device='asus::kbd_backlight' set 1+"),
  { locked = true, repeating = true })
hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("brightnessctl --device='asus::kbd_backlight' set 1-"),
  { locked = true, repeating = true })
