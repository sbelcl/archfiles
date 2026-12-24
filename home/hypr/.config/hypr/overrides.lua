-- My changes on top of /usr/share/hypr/hyprland.lua.
-- Only put things here that differ from the shipped default.

local mainMod = "SUPER"

---------------------
---- AUTOSTART ------
---------------------

hl.on("hyprland.start", function()
  hl.exec_cmd("noctalia")
end)

---------------------
---- LOOK & FEEL ----
---------------------

hl.config({
  general = {
    gaps_out    = 10,
    border_size = 1,
  },

  decoration = {
    inactive_opacity = 0.8,
  },

  scrolling = {
    column_width     = 1.0,
    focus_fit_method = 1,
  },

  misc = {
    force_default_wallpaper = 1,
    disable_hyprland_logo   = true,
  },

  input = {
    kb_layout    = "si",
    repeat_rate  = 50,
    repeat_delay = 180,
  },
})

------------------
---- BINDS -------
------------------

-- Close window: SUPER+C is too easy to hit by accident, require SHIFT.
hl.unbind(mainMod .. " + C")
hl.bind(mainMod .. " + SHIFT + C", hl.dsp.window.close())

-- Launcher: Noctalia instead of hyprlauncher on SUPER+R.
hl.unbind(mainMod .. " + R")
hl.bind(mainMod .. " + Space", hl.dsp.exec_cmd("noctalia msg panel-toggle launcher"))

-- Clipboard history (pick an entry to paste it) instead of toggling floating.
hl.unbind(mainMod .. " + V")
hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("noctalia msg panel-toggle clipboard"))

-- Region screenshot.
hl.bind("Print", hl.dsp.exec_cmd("noctalia msg screenshot-region"))

-- File manager: Folio (pkgbuilds/folio-omarchy) instead of Dolphin.
hl.unbind(mainMod .. " + E")
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("folio"))

-- Scratchpads: each app has its own special workspace. The key shows or hides
-- it over the current workspace; on first use the app is started. SUPER+S
-- (special:magic, shipped default) stays for parking any window.
local scratchpads = {
  { key = mainMod .. " + T",      name = "term",    cmd = "kitty --class scratch-term",            class = "^scratch-term$" },
  { key = mainMod .. " + O",      name = "notes",   cmd = "obsidian",                              class = "^obsidian$" },
  { key = mainMod .. " + A",      name = "chat",    cmd = "Telegram",                              class = "^org\\.telegram\\.desktop$" },
  { key = mainMod .. " + Escape", name = "monitor", cmd = "kitty --class scratch-monitor -e htop", class = "^scratch-monitor$" },
}

local scratchCmds = {}
for _, s in ipairs(scratchpads) do
  scratchCmds["special:" .. s.name] = s.cmd
  hl.window_rule({
    name      = "scratch-" .. s.name,
    match     = { class = s.class },
    workspace = "special:" .. s.name,
    float     = true,
    center    = true,
  })
  hl.window_rule({
    name  = "scratch-" .. s.name .. "-size",
    match = { class = s.class },
    size  = { "monitor_w * 0.7", "monitor_h * 0.7" },
  })
  hl.bind(s.key, hl.dsp.workspace.toggle_special(s.name))
end

-- Start the app when its scratchpad workspace is created empty (first use).
hl.on("workspace.created", function(ws)
  local cmd = ws and scratchCmds[ws.name]
  if cmd and ws.is_empty then
    hl.exec_cmd(cmd)
  end
end)

-- Calculator key (Fn + numpad Enter on the ASUS keyboard sends XF86Calculator):
-- Noctalia's launcher in calculator mode (libqalculate; Enter copies the result).
hl.bind("XF86Calculator", hl.dsp.exec_cmd("noctalia msg panel-toggle launcher '/calc '"))

-- Scrolling layout controls. These only apply on workspaces using layout = "scrolling".
hl.bind(mainMod .. " + CTRL + left", hl.dsp.layout("swapcol l"))
hl.bind(mainMod .. " + CTRL + right", hl.dsp.layout("swapcol r"))
hl.bind(mainMod .. " + bracketleft", hl.dsp.layout("colresize -conf"))
hl.bind(mainMod .. " + bracketright", hl.dsp.layout("colresize +conf"))

------------------------------
---- WINDOWS & WORKSPACES ----
------------------------------

hl.workspace_rule({
  workspace    = "3",
  default_name = "scroll",
  layout       = "scrolling",
})

-- Noctalia animates its own surfaces; Hyprland's animations on top glitch.
hl.layer_rule({
  name    = "noctalia-no-anim",
  match   = {
    namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$",
  },
  no_anim = true,
})

-- Thunderbird compose/new message window
local thunderbirdComposeMatch = {
  class         = "org.mozilla.Thunderbird",
  initial_title = "Sestavi:.*",
}

hl.window_rule({
  name        = "float-thunderbird-compose",
  match       = thunderbirdComposeMatch,
  float       = true,
  no_max_size = true,
})

hl.window_rule({
  name  = "size-thunderbird-compose",
  match = thunderbirdComposeMatch,
  size  = { "monitor_w * 0.9", "monitor_h * 0.9" },
})

hl.window_rule({
  name   = "center-thunderbird-compose",
  match  = thunderbirdComposeMatch,
  center = true,
})

-- Upscayl select-image dialog
hl.window_rule({
  name   = "float-upscayl-select-image",
  match  = {
    class         = "electron",
    initial_title = "Select Image",
  },
  float  = true,
  center = true,
})

-- Folio's Open/Save dialog (xdg-desktop-portal FileChooser, see
-- ~/.config/xdg-desktop-portal/hyprland-portals.conf). It opens at 875x600.
hl.window_rule({
  name   = "float-folio-chooser",
  match  = { class = "folio-chooser" },
  float  = true,
  center = true,
})
